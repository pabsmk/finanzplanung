import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/jahresabschluss/abrechnungsvorschlaege.dart';
import '../../domain/jahresplan/einmalige_posten.dart';
import '../design/tokens.dart';
import '../jahresplan/jahresplan_anbieter.dart';
import '../steuer/erklaerungen_anbieter.dart' show steuerpostenProvider;
import '../widgets/dialograhmen.dart';
import '../widgets/formularpruefung.dart';

/// Öffnet „Einmalige Posten ins Jahr [jahr] + 1 übernehmen“ und meldet danach,
/// wie viele eingetragen wurden. Gibt deren Zahl zurück; `null`, wenn nichts
/// eingetragen wurde.
Future<int?> zeigeAbrechnungenUebernehmen(BuildContext context, int jahr) async {
  final melder = ScaffoldMessenger.of(context);
  final anzahl = await showDialog<int>(
    context: context,
    builder: (_) => AbrechnungenUebernehmenDialog(jahr: jahr),
  );
  if (anzahl == null) return null;
  melder.showSnackBar(SnackBar(
    content: Text(anzahl == 1
        ? '1 einmaliger Posten für ${jahr + 1} eingetragen.'
        : '$anzahl einmalige Posten für ${jahr + 1} eingetragen.'),
  ));
  return anzahl;
}

AbrechnungVorlage _vorlage(AbrechnungZeile a) => (
      id: a.id,
      name: a.name,
      faelligAm: a.faelligAm,
      betrag: a.betrag,
      quelle: a.quelle,
      beruecksichtigen: a.beruecksichtigen,
    );

/// Was die Zeile von [a] vorbelegt; die Vorlage selbst behält den geplanten
/// Betrag, damit „schon eingetragen“ weiter den Plan zeigt.
double _vorschlagsbetrag(AbrechnungZeile a) =>
    uebernahmebetrag(betrag: a.betrag, bezahltAm: a.bezahltAm, istBetrag: a.istBetrag);

/// Ein Vorschlag im Dialog mit dem, was der Nutzer daraus macht.
class _Zeile {
  _Zeile(this.vorschlag, this.vorgeschlagen)
      : angekreuzt = vorschlag.vorausgewaehlt,
        ausIst = weichtVomPlanAb(betrag: vorschlag.vorlage.betrag, istBetrag: vorgeschlagen),
        betrag = TextEditingController(text: zahlText(vorgeschlagen.abs()));

  final Abrechnungsvorschlag vorschlag;

  /// Der vorbelegte Betrag mit Vorzeichen: der tatsächliche, wenn einer
  /// festgehalten ist, sonst der geplante. Er gibt auch die Richtung vor – ein
  /// als Nachzahlung geplanter Posten, der als Guthaben endete, kommt als
  /// Guthaben ins neue Jahr.
  final double vorgeschlagen;

  /// Der vorgeschlagene Betrag weicht vom geplanten ab, stammt also aus dem
  /// tatsächlichen – nach derselben Grenze wie die Liste der Posten.
  final bool ausIst;
  bool angekreuzt;

  /// Der Betrag ohne Vorzeichen; Guthaben oder Nachzahlung folgt [vorgeschlagen].
  final TextEditingController betrag;

  bool get eintragen => angekreuzt && !vorschlag.schonEingetragen;
}

/// Dialog „Einmalige Posten ins Jahr J + 1 übernehmen“ (Figma: „Dialog · Einmalige
/// Posten übernehmen“): schlägt die einmaligen Posten mit Fälligkeit in [jahr] mit
/// demselben Tag ein Jahr später vor, vorbelegt mit dem tatsächlichen Betrag, wenn
/// einer festgehalten ist. Posten zu einem Steuerbescheid fehlen: Sie kommen mit
/// dem nächsten Bescheid. Eingetragen wird nur, was angekreuzt ist – ohne Haken
/// und tatsächlichen Betrag; die alten bleiben stehen. Schließt mit der Zahl der
/// eingetragenen Posten.
class AbrechnungenUebernehmenDialog extends ConsumerStatefulWidget {
  const AbrechnungenUebernehmenDialog({super.key, required this.jahr});

  /// Das abgeschlossene Jahr J; die Vorschläge gelten für J + 1.
  final int jahr;

  @override
  ConsumerState<AbrechnungenUebernehmenDialog> createState() =>
      _AbrechnungenUebernehmenDialogState();
}

class _AbrechnungenUebernehmenDialogState extends ConsumerState<AbrechnungenUebernehmenDialog> {
  final _formular = GlobalKey<FormState>();

  /// Die Vorschläge entstehen einmal aus dem ersten fertigen Stand und bleiben,
  /// solange der Dialog offen ist – sonst verschwände eine Zeile unter dem
  /// Mauszeiger, sobald sie anderswo eingetragen wird.
  List<_Zeile>? _zeilen;
  bool _geprueft = false;
  bool _speichert = false;
  String? _fehler;

  @override
  void dispose() {
    for (final z in _zeilen ?? const <_Zeile>[]) {
      z.betrag.dispose();
    }
    super.dispose();
  }

  void _umschalten(_Zeile zeile, bool angekreuzt) {
    setState(() => zeile.angekreuzt = angekreuzt);
    // Eine abgewählte Zeile verliert ihren Prüftext, eine neu angekreuzte zeigt ihn.
    // Gerollt wird dabei nicht: Der Dialog spränge sonst unter dem Mauszeiger weg.
    if (_geprueft) _formular.currentState?.validate();
  }

  String? _betragPruefen(_Zeile zeile, String? text) {
    if (!zeile.eintragen) return null;
    if (zahlZuGross(text)) return zahlZuGrossText;
    final betrag = zahlAusText(text ?? '');
    if (betrag == null) return 'Betrag angeben, z. B. 180,00';
    return betrag <= 0 ? 'Betrag muss größer als 0 sein' : null;
  }

  Future<void> _uebernehmen() async {
    _geprueft = true;
    if (_fehler != null) setState(() => _fehler = null);
    if (!formularGueltig(_formular)) return;
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    final neue = [
      for (final z in _zeilen!)
        if (z.eintragen)
          AbrechnungenCompanion(
            name: Value(z.vorschlag.neuerName),
            faelligAm: Value(z.vorschlag.neuesDatum),
            betrag: Value(z.vorgeschlagen > 0
                ? zahlAusText(z.betrag.text)!
                : -zahlAusText(z.betrag.text)!),
            quelle: Value(z.vorschlag.vorlage.quelle),
            beruecksichtigen: Value(z.vorschlag.vorlage.beruecksichtigen),
          ),
    ];
    final int anzahl;
    try {
      anzahl = await ref.read(abrechnungenRepositoryProvider).uebernehmen(neue);
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = 'Die einmaligen Posten konnten nicht eingetragen werden – es wurde nichts '
            'geändert. (${fehlerKurz(fehler)})';
      });
      return;
    }
    if (mounted) schliesseDialog(context, anzahl);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sekundaer = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final jahr = widget.jahr;
    final abrechnungen = ref.watch(abrechnungenProvider);
    final steuerposten = ref.watch(steuerpostenProvider);
    final quellen = <AsyncValue<Object?>>[abrechnungen, steuerposten];
    final fehler = quellen.where((q) => q.hasError).firstOrNull?.error;
    if (_zeilen == null && fehler == null && !quellen.any((q) => q.isLoading)) {
      final nachId = {for (final a in abrechnungen.requireValue) a.id: a};
      _zeilen = [
        for (final v in abrechnungsvorschlaege(
          nachId.values.map(_vorlage),
          jahr,
          ohne: steuerposten.requireValue,
        ))
          _Zeile(v, _vorschlagsbetrag(nachId[v.vorlage.id]!)),
      ];
    }
    final zeilen = _zeilen;
    final anzahl = zeilen?.where((z) => z.eintragen).length ?? 0;

    final List<Widget> inhalt;
    if (zeilen == null) {
      inhalt = [
        if (fehler == null)
          const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
        else
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Text(
              'Die einmaligen Posten konnten nicht gelesen werden: $fehler',
              style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
            ),
          ),
      ];
    } else if (zeilen.isEmpty) {
      inhalt = [
        Dialoghinweis(
          'Für $jahr ist kein einmaliger Posten mit Datum „Fällig am“ erfasst – es gibt nichts '
          'zu übernehmen. Erwartete Posten trägst du im Jahresplan unter „Neuer einmaliger '
          'Posten“ ein.',
        ),
      ];
    } else {
      inhalt = [
        Dialoghinweis(
          'Die einmaligen Posten aus $jahr, je mit demselben Tag ein Jahr später. Kreuze an, '
          'was ${jahr + 1} wiederkommt, und passe die Beträge an – vorgeschlagen ist der '
          'tatsächliche Betrag, wenn du einen festgehalten hast. Die Posten aus $jahr bleiben '
          'stehen.',
        ),
        if (zeilen.every((z) => z.vorschlag.schonEingetragen))
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand12),
            child: Text(
              'Alle einmaligen Posten aus $jahr stehen schon für ${jahr + 1} im Jahresplan.',
              style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
            ),
          ),
        Text(
          '$anzahl von ${zeilen.length} ausgewählt',
          textAlign: TextAlign.end,
          style: sekundaer,
        ),
        const SizedBox(height: Mass.abstand8),
        const Divider(height: 1, thickness: 1, color: AppFarben.rahmenStandard),
        for (final z in zeilen)
          _Vorschlagszeile(
            zeile: z,
            folgejahr: jahr + 1,
            gesperrt: _speichert,
            onUmschalten: (angekreuzt) => _umschalten(z, angekreuzt),
            pruefen: (t) => _betragPruefen(z, t),
          ),
        const SizedBox(height: Mass.abstand20),
      ];
    }

    return Dialograhmen(
      titel: 'Einmalige Posten ins Jahr ${jahr + 1} übernehmen',
      formular: _formular,
      breite: 608,
      speichernText: 'Übernehmen',
      // Ein Enter in einem Betragsfeld soll nicht alle angekreuzten auf einmal eintragen.
      enterSpeichert: false,
      onSpeichern: anzahl == 0 || _speichert ? null : _uebernehmen,
      kinder: [
        ...inhalt,
        if (_fehler case final fehler?)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Text(fehler, style: text.bodySmall?.copyWith(color: AppFarben.statusKritisch)),
          ),
      ],
    );
  }
}

/// Eine Zeile wie in der Checkliste: Kästchen, neuer Name mit Herkunft und rechts
/// der Betrag.
class _Vorschlagszeile extends StatelessWidget {
  const _Vorschlagszeile({
    required this.zeile,
    required this.folgejahr,
    required this.gesperrt,
    required this.onUmschalten,
    required this.pruefen,
  });

  final _Zeile zeile;
  final int folgejahr;
  final bool gesperrt;
  final ValueChanged<bool> onUmschalten;
  final FormFieldValidator<String> pruefen;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final v = zeile.vorschlag;
    final a = v.vorlage;
    final schon = v.schonEingetragen;
    final zweite = schon
        ? 'schon für $folgejahr eingetragen'
        : [
            if (v.neuerName != a.name) 'aus „${a.name}“',
            '${datumText(a.faelligAm!)} → ${datumText(v.neuesDatum)}',
            zeile.vorgeschlagen > 0 ? 'Guthaben' : 'Nachzahlung',
            if (zeile.ausIst) 'Betrag laut Ist',
            if (!a.beruecksichtigen) 'nicht im Plan berücksichtigt',
          ].join(' · ');
    final umschalten = schon || gesperrt ? null : () => onUmschalten(!zeile.angekreuzt);

    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppFarben.rahmenStandard)),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: umschalten,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Row(
                  children: [
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: Checkbox(
                        value: !schon && zeile.angekreuzt,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onChanged: umschalten == null ? null : (_) => umschalten(),
                      ),
                    ),
                    const SizedBox(width: Mass.abstand12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            v.neuerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodyMedium?.copyWith(
                              color: schon ? AppFarben.textSekundaer : AppFarben.textPrimaer,
                            ),
                          ),
                          // Zwei Zeilen: Mit der Herkunft eines umbenannten Postens vorn
                          // blieben Richtung und „Betrag laut Ist“ sonst unsichtbar.
                          Text(
                            zweite,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: Mass.abstand12),
          SizedBox(
            width: 140,
            child: schon
                ? Text(
                    euro(a.betrag.abs()),
                    textAlign: TextAlign.end,
                    style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                  )
                : Padding(
                    padding: const EdgeInsets.symmetric(vertical: Mass.abstand8),
                    child: TextFormField(
                      controller: zeile.betrag,
                      enabled: !gesperrt,
                      textAlign: TextAlign.end,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      // Im schmalen Feld braucht jede Meldung zwei Zeilen.
                      decoration: const InputDecoration(
                        isDense: true,
                        suffixText: '€',
                        errorMaxLines: 3,
                      ),
                      validator: pruefen,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
