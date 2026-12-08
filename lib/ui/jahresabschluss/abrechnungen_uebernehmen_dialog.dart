import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/jahresabschluss/abrechnungsvorschlaege.dart';
import '../design/tokens.dart';
import '../jahresplan/jahresplan_anbieter.dart';
import '../widgets/dialograhmen.dart';

/// Öffnet „Abrechnungen ins Jahr [jahr] + 1 übernehmen“ und meldet danach, wie
/// viele eingetragen wurden. Gibt deren Zahl zurück; `null`, wenn nichts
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
        ? '1 Abrechnung für ${jahr + 1} eingetragen.'
        : '$anzahl Abrechnungen für ${jahr + 1} eingetragen.'),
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

/// Ein Vorschlag im Dialog mit dem, was der Nutzer daraus macht.
class _Zeile {
  _Zeile(this.vorschlag)
      : angekreuzt = vorschlag.vorausgewaehlt,
        betrag = TextEditingController(text: zahlText(vorschlag.vorlage.betrag.abs()));

  final Abrechnungsvorschlag vorschlag;
  bool angekreuzt;

  /// Der Betrag ohne Vorzeichen; Guthaben oder Nachzahlung bleibt wie in der Vorlage.
  final TextEditingController betrag;

  bool get eintragen => angekreuzt && !vorschlag.schonEingetragen;
}

/// Dialog „Abrechnungen ins Jahr J + 1 übernehmen“ (Figma: „Dialog · Abrechnungen
/// übernehmen“): schlägt die Abrechnungen mit Fälligkeit in [jahr] mit demselben
/// Tag ein Jahr später vor. Eingetragen wird nur, was angekreuzt ist; die alten
/// bleiben stehen. Schließt mit der Zahl der eingetragenen Abrechnungen.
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
    if (_geprueft) _formular.currentState?.validate();
  }

  String? _betragPruefen(_Zeile zeile, String? text) {
    if (!zeile.eintragen) return null;
    final betrag = zahlAusText(text ?? '');
    if (betrag == null) return 'Betrag angeben, z. B. 180,00';
    return betrag <= 0 ? 'Betrag muss größer als 0 sein' : null;
  }

  Future<void> _uebernehmen() async {
    _geprueft = true;
    if (!_formular.currentState!.validate()) return;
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
            betrag: Value(z.vorschlag.vorlage.betrag > 0
                ? zahlAusText(z.betrag.text)!
                : -zahlAusText(z.betrag.text)!),
            quelle: Value(z.vorschlag.vorlage.quelle),
            beruecksichtigen: Value(z.vorschlag.vorlage.beruecksichtigen),
          ),
    ];
    try {
      final anzahl = await ref.read(abrechnungenRepositoryProvider).uebernehmen(neue);
      if (mounted) Navigator.of(context).pop(anzahl);
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = 'Die Abrechnungen konnten nicht eingetragen werden – es wurde nichts geändert. '
            '(${fehlerKurz(fehler)})';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sekundaer = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final jahr = widget.jahr;
    final abrechnungen = ref.watch(abrechnungenProvider);
    if (_zeilen == null && !abrechnungen.isLoading && !abrechnungen.hasError) {
      _zeilen = [
        for (final v in abrechnungsvorschlaege(abrechnungen.requireValue.map(_vorlage), jahr))
          _Zeile(v),
      ];
    }
    final zeilen = _zeilen;
    final anzahl = zeilen?.where((z) => z.eintragen).length ?? 0;

    final List<Widget> inhalt;
    if (zeilen == null) {
      inhalt = [
        if (abrechnungen.isLoading)
          const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
        else
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Text(
              'Die Abrechnungen konnten nicht gelesen werden: ${abrechnungen.error}',
              style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
            ),
          ),
      ];
    } else if (zeilen.isEmpty) {
      inhalt = [
        Dialoghinweis(
          'Für $jahr ist keine Abrechnung mit Datum „Fällig am“ erfasst – es gibt nichts zu '
          'übernehmen. Erwartete Abrechnungen trägst du im Jahresplan unter „Neue Abrechnung“ '
          'ein.',
        ),
      ];
    } else {
      inhalt = [
        Dialoghinweis(
          'Die Abrechnungen aus $jahr, je mit demselben Tag ein Jahr später. Kreuze an, was '
          '${jahr + 1} wiederkommt, und passe die Beträge an. Die Abrechnungen aus $jahr bleiben '
          'stehen.',
        ),
        if (zeilen.every((z) => z.vorschlag.schonEingetragen))
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand12),
            child: Text(
              'Alle Abrechnungen aus $jahr stehen schon für ${jahr + 1} im Jahresplan.',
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
      titel: 'Abrechnungen ins Jahr ${jahr + 1} übernehmen',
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
            a.betrag > 0 ? 'Guthaben' : 'Nachzahlung',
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
                          Text(
                            zweite,
                            maxLines: 1,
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
                      decoration: const InputDecoration(isDense: true, suffixText: '€'),
                      validator: pruefen,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
