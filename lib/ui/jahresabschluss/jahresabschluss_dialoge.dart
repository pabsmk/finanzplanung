import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/jahresabschluss_repository.dart';
import '../../domain/jahresabschluss/abschlusswerte.dart';
import '../../domain/jahresabschluss/archivquelle.dart';
import '../../domain/jahresabschluss/jahresabschluss.dart';
import '../../domain/vermoegen/jahresendstand.dart';
import '../design/tokens.dart';
import '../haushaltsbuch/haushaltsbuch_anbieter.dart';
import '../vermoegen/vermoegen_anbieter.dart';
import '../vermoegen/vermoegen_dialoge.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import '../zaehler/zaehler_hilfen.dart' show auswahlpfeil;
import 'jahresabschluss_anbieter.dart';

/// Frühestes und spätestes Jahr der Mehrjahresübersicht.
const _minJahr = 1990;
const _maxJahr = 2100;

/// Ab dieser Abweichung gilt ein Betrag als von Hand geändert.
const _cent = 0.005;

/// Rundet für die Anzeige auf Cent; der Kontostand laut Plan ist eine
/// fortlaufende Summe, und ein Gleichstand soll nicht als „-0,00 €“ erscheinen.
double _aufCent(double wert) {
  final gerundet = (wert * 100).round() / 100;
  return gerundet == 0 ? 0 : gerundet;
}

/// Prüft einen Betrag; [pflicht]: darf nicht leer sein, [negativ]: darf unter
/// null liegen (Nachzahlung, überzogenes Konto).
String? _betragPruefen(String? text, {bool pflicht = true, bool negativ = false}) {
  if (!pflicht && (text ?? '').trim().isEmpty) return null;
  final zahl = zahlAusText(text ?? '');
  if (zahl == null) return 'Bitte eine Zahl angeben';
  return !negativ && zahl < 0 ? 'Der Wert darf nicht negativ sein' : null;
}

Widget _betragsfeld(
  TextEditingController controller,
  String bezeichnung, {
  bool pflicht = true,
  bool negativ = false,
  String? hilfe,
  bool gesperrt = false,
  ValueChanged<String>? onChanged,
}) =>
    TextFormField(
      controller: controller,
      enabled: !gesperrt,
      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
      decoration: InputDecoration(
        labelText: bezeichnung,
        suffixText: '€',
        helperText: hilfe,
        // Flutter kürzte längere Hilfetexte sonst auf eine Zeile mit „…“; der
        // Hinweis „vorläufig“ braucht im schmalen Feld drei Zeilen.
        helperMaxLines: 3,
      ),
      validator: gesperrt ? null : (t) => _betragPruefen(t, pflicht: pflicht, negativ: negativ),
      onChanged: onChanged,
    );

TextEditingController _betrag(double? wert) =>
    TextEditingController(text: _text(wert));

String _text(double? wert) => wert == null ? '' : zahlText(wert);

double? _freiwillig(TextEditingController c) =>
    c.text.trim().isEmpty ? null : zahlAusText(c.text);

/// Der Betrag im Feld [c] – genau [vorlage], solange dort noch ihr Text steht.
/// Das Feld zeigt nur Cent; ohne das ginge ein gerundeter Wert ins Archiv.
double? _genau(TextEditingController c, double? vorlage) =>
    vorlage != null && c.text.trim() == zahlText(vorlage) ? vorlage : _freiwillig(c);

/// Abschnittstitel in einem Dialog, mit optionalem Untertitel.
class _Abschnitt extends StatelessWidget {
  const _Abschnitt(this.titel, {this.untertitel});

  final String titel;
  final String? untertitel;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: Mass.abstand12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titel, style: text.titleSmall?.copyWith(color: AppFarben.textPrimaer)),
          if (untertitel != null) ...[
            const SizedBox(height: Mass.abstand4),
            Text(untertitel!, style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer)),
          ],
        ],
      ),
    );
  }
}

/// Erklärung in `bodySmall`, sekundär oder als Fehler.
Widget _kleintext(BuildContext context, String text, {bool fehler = false, double unten = 0}) =>
    Padding(
      padding: EdgeInsets.only(bottom: unten),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: fehler ? AppFarben.statusKritisch : AppFarben.textSekundaer,
            ),
      ),
    );

/// Die Legende unter der [Monatsleiste]: „9 Monate mit Buchungen · 3 nur mit
/// Zahlungen“ – Teile ohne Monat entfallen.
String _legende(List<Monatsdaten> monate) {
  final teile = [
    for (final (art, text) in [
      (Monatsdaten.buchungen, 'mit Buchungen'),
      (Monatsdaten.nurZahlungen, 'nur mit Zahlungen'),
      (Monatsdaten.keine, 'ohne Ist-Daten'),
    ])
      (monate.where((m) => m == art).length, text),
  ].where((t) => t.$1 > 0).toList();
  return [
    for (final (i, (zahl, text)) in teile.indexed)
      i == 0 ? '$zahl ${zahl == 1 ? 'Monat' : 'Monate'} $text' : '$zahl $text',
  ].join(' · ');
}

/// Zwölf Kästchen, Januar zuerst: welche Monate des Jahres [jahr] Buchungen,
/// nur Zahlungen oder keine Ist-Daten haben. Mit [istMaske] tragen die Monate,
/// die aus dem Ist kommen, einen Rand.
class Monatsleiste extends StatelessWidget {
  const Monatsleiste({super.key, required this.jahr, required this.monate, this.istMaske});

  final int jahr;
  final List<Monatsdaten> monate;
  final int? istMaske;

  static const _buchstaben = ['J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D'];

  @override
  Widget build(BuildContext context) {
    final stil = Theme.of(context).textTheme.labelMedium;
    final maske = istMaske;
    return Row(
      children: [
        for (var i = 0; i < 12; i++) ...[
          if (i > 0) const SizedBox(width: Mass.abstand4),
          Expanded(
            child: Builder(builder: (context) {
              final daten = i < monate.length ? monate[i] : Monatsdaten.keine;
              final (typ, text) = switch (daten) {
                Monatsdaten.buchungen => (StatusTyp.positiv, 'Buchungen'),
                Monatsdaten.nurZahlungen => (StatusTyp.warnung, 'nur Zahlungen'),
                Monatsdaten.keine => (StatusTyp.neutral, 'keine Ist-Daten'),
              };
              final ausIst = maske != null && maske & (1 << i) != 0;
              return Tooltip(
                message: '${monatLang(DateTime.utc(jahr, i + 1))}: $text',
                child: Container(
                  height: 28,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    color: typ.hintergrund,
                    borderRadius: BorderRadius.circular(Mass.radiusFeld),
                    border: ausIst ? Border.all(color: AppFarben.textPrimaer, width: 2) : null,
                  ),
                  // Schmal wird der Buchstabe kleiner, statt abgeschnitten zu werden.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(_buchstaben[i], style: stil?.copyWith(color: typ.farbe)),
                  ),
                ),
              );
            }),
          ),
        ],
      ],
    );
  }
}

/// Dialog zum Jahreswechsel (Figma: „Dialog · Jahr abschließen“): Quelle der
/// Einnahmen und Ausgaben, Werte zum Jahresende, Kontostand, Steuer und
/// Nebenkosten und der Anfangssaldo des neuen Jahres. Alles kommt aus der
/// [Abschlussvorlage]; [abschluss] nennt nur das Jahr. Schließt mit dem
/// [Abschlussergebnis].
class JahrAbschliessenDialog extends ConsumerStatefulWidget {
  const JahrAbschliessenDialog({super.key, required this.abschluss});

  final Jahresabschluss abschluss;

  @override
  ConsumerState<JahrAbschliessenDialog> createState() => _JahrAbschliessenDialogState();
}

class _JahrAbschliessenDialogState extends ConsumerState<JahrAbschliessenDialog> {
  final _formular = GlobalKey<FormState>();
  final _einnahmen = TextEditingController();
  final _ausgaben = TextEditingController();
  final _kontostand = TextEditingController();
  final _steuer = TextEditingController();
  final _nebenkosten = TextEditingController();
  final _anfangssaldo = TextEditingController();
  final _notiz = TextEditingController();

  Archivquelle _quelle = Archivquelle.plan;
  Ergebnisstand _steuerStand = Ergebnisstand.vorlaeufig;
  Ergebnisstand _nebenkostenStand = Ergebnisstand.vorlaeufig;

  /// Die zuletzt geladene Vorlage.
  Abschlussvorlage? _vorlage;

  // Felder, die der Nutzer selbst geändert hat, folgen der Vorlage nicht mehr
  // – so übernimmt der Dialog einen eben festgehaltenen Stand, ohne Eingaben
  // zu überschreiben.
  bool _werteSelbst = false;
  bool _kontostandSelbst = false;
  bool _anfangssaldoSelbst = false;
  bool _steuerSelbst = false;
  bool _nebenkostenSelbst = false;

  /// `initState` ist durch: Erst danach darf der Zuhörer neu zeichnen lassen.
  bool _bereit = false;
  bool _speichert = false;
  String? _fehler;

  int get _jahr => widget.abschluss.jahr;

  @override
  void initState() {
    super.initState();
    ref.listenManual(abschlussvorlageProvider, (_, neu) {
      final v = neu.value;
      if (v == null) return;
      _nachfuehren(v);
      if (_bereit) setState(() {});
    }, fireImmediately: true);
    _bereit = true;
  }

  @override
  void dispose() {
    for (final c in [
      _einnahmen, _ausgaben, _kontostand, _steuer, _nebenkosten, _anfangssaldo, _notiz,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Bringt die Felder, die der Nutzer nicht angefasst hat, auf die Vorlage [v].
  void _nachfuehren(Abschlussvorlage v) {
    if (_vorlage == null) {
      _quelle = v.vorgabe;
      _notiz.text = v.vorhandeneZeile?.notiz ?? '';
    }
    _vorlage = v;
    if (!_werteSelbst) _werteAusQuelle(v);
    if (!_kontostandSelbst) _kontostand.text = _text(v.jahresende.kontostandIst);
    if (!_anfangssaldoSelbst) _anfangssaldoFolgen(v);
    if (!_steuerSelbst) _steuer.text = _text(v.abschluss.steuerErgebnis);
    if (!_nebenkostenSelbst) {
      _nebenkosten.text = _text(v.nebenkosten.betrag);
      _nebenkostenStand = v.nebenkosten.stand;
    }
  }

  void _werteAusQuelle(Abschlussvorlage v) {
    final w = werteNachQuelle(_quelle, v.plan);
    _einnahmen.text = zahlText(w.einnahmen);
    _ausgaben.text = zahlText(w.ausgaben);
  }

  /// Der Anfangssaldo folgt dem Kontostand laut Auszug, ohne ihn dem Plan.
  void _anfangssaldoFolgen(Abschlussvorlage v) =>
      _anfangssaldo.text = zahlText(_freiwillig(_kontostand) ?? v.plan.kontostandJahresende);

  void _quelleWaehlen(Abschlussvorlage v, Archivquelle quelle) => setState(() {
        _quelle = quelle;
        _werteSelbst = false;
        _werteAusQuelle(v);
      });

  Future<void> _abschliessen() async {
    final v = _vorlage;
    if (v == null || !_formular.currentState!.validate()) return;
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    final quelle = werteNachQuelle(_quelle, v.plan);
    final eingabe = Abschlusseingabe(
      quelle: _quelle,
      einnahmen: _genau(_einnahmen, quelle.einnahmen)!,
      ausgaben: _genau(_ausgaben, quelle.ausgaben)!,
      kontostandIst: _genau(_kontostand, v.jahresende.kontostandIst),
      steuer: _steuerStand == Ergebnisstand.entfaellt
          ? null
          : _genau(_steuer, v.abschluss.steuerErgebnis),
      steuerStand: _steuerStand,
      nebenkosten: _nebenkostenStand == Ergebnisstand.entfaellt
          ? null
          : _genau(_nebenkosten, v.nebenkosten.betrag),
      nebenkostenStand: _nebenkostenStand,
      notiz: _notiz.text.trim(),
    );
    final anfangssaldo = _genau(
      _anfangssaldo,
      v.jahresende.kontostandIst ?? v.plan.kontostandJahresende,
    )!;
    try {
      final ergebnis = await ref.read(jahresabschlussRepositoryProvider).jahrAbschliessen(
            werte: abschlusszeile(v, eingabe),
            anfangssaldo: anfangssaldo,
          );
      if (mounted) Navigator.of(context).pop(ergebnis);
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = switch (fehler) {
          AbschlussGescheitert(zurueckgestellt: true, fehler: final f) =>
            'Der Jahreswechsel konnte nicht gespeichert werden – es wurde nichts geändert. '
                '(${fehlerKurz(f)})',
          AbschlussGescheitert(fehler: final f) =>
            'Der Abschluss ist nur zum Teil gespeichert: Die Zeile $_jahr steht schon in der '
                'Mehrjahresübersicht, das Planjahr ist noch $_jahr. Schließ das Jahr noch '
                'einmal ab. (${fehlerKurz(f)})',
          _ => 'Die Archivkopie konnte nicht angelegt werden – es wurde nichts geändert. '
              '(${fehlerKurz(fehler)})',
        };
      });
    }
  }

  Dialograhmen _rahmen({required List<Widget> kinder, Dialogaktion? onSpeichern}) =>
      Dialograhmen(
        titel: 'Jahr $_jahr abschließen',
        formular: _formular,
        speichernText: 'Jahr abschließen',
        onSpeichern: onSpeichern,
        breite: 608,
        // Der Abschluss legt ein Archiv an und stellt das Planjahr um.
        enterSpeichert: false,
        kinder: kinder,
      );

  @override
  Widget build(BuildContext context) {
    final vorlage = ref.watch(abschlussvorlageProvider);
    final v = vorlage.value ?? _vorlage;
    // Scheitert eine Quelle erst nach dem ersten Laden, steht der Fehler statt
    // der alten Werte da – sonst bliebe der Knopf ohne Erklärung gesperrt. Die
    // Eingaben bleiben in den Feldern, bis die Werte wieder da sind.
    if (v == null || vorlage.hasError) {
      return _rahmen(kinder: [
        if (vorlage.hasError)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Text(
              'Die Werte für den Abschluss konnten nicht geladen werden: ${vorlage.error}',
            ),
          )
        else
          const SizedBox(height: 120, child: Center(child: CircularProgressIndicator())),
      ]);
    }
    final gesperrt = _speichert || v.laedtNeu || !vorlage.hasValue;
    return _rahmen(
      onSpeichern: gesperrt ? null : _abschliessen,
      kinder: [
        Dialoghinweis(
          'Die Jahreswerte gehen in die Mehrjahresübersicht, eine Archivkopie der Datenbank '
          'wird abgelegt und das Planjahr wechselt auf ${_jahr + 1}. Es werden keine Daten '
          'gelöscht.',
        ),
        for (final w in v.warnungen)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand12),
            child: _warnband(v, w),
          ),
        if (v.warnungen.isNotEmpty) const SizedBox(height: Mass.abstand8),
        ..._einnahmenUndAusgaben(context, v),
        ..._jahresende(v),
        ..._kontostandTeil(v),
        ..._steuerUndNebenkosten(v),
        _Abschnitt('Neues Jahr ${_jahr + 1}'),
        Formularzeile(felder: [
          _betragsfeld(
            _anfangssaldo,
            'Anfangssaldo Girokonto ${_jahr + 1}',
            negativ: true,
            hilfe: _freiwillig(_kontostand) == null
                ? 'Vorbelegt mit dem Kontostand laut Plan'
                : 'Vorbelegt mit dem Kontostand laut Auszug',
            onChanged: (_) => _anfangssaldoSelbst = true,
          ),
          TextFormField(
            controller: _notiz,
            decoration: const InputDecoration(labelText: 'Notiz'),
          ),
        ]),
        if (_fehler != null) _kleintext(context, _fehler!, fehler: true, unten: Mass.abstand20),
      ],
    );
  }

  Widget _warnband(Abschlussvorlage v, Abschlusswarnung w) {
    final j = _jahr;
    switch (w) {
      case Abschlusswarnung.vorJahresende:
        return Hinweisband(
          typ: StatusTyp.warnung,
          text: v.dezemberstand == null
              ? 'Das Jahr $j ist noch nicht zu Ende. Schließt du jetzt ab, gehen Vermögen und '
                  'Schulden von heute ins Archiv, und die App hält den Stand zum 31.12. nicht '
                  'mehr von selbst fest.'
              : 'Das Jahr $j ist noch nicht zu Ende. Buchungen bis zum 31.12. ziehst du später '
                  'mit „Aus dem Ist neu berechnen“ nach.',
        );
      case Abschlusswarnung.standUngeprueft:
        final am = v.jahresende.automatischAm;
        return Hinweisband(
          typ: StatusTyp.warnung,
          text: 'Den Stand zum 31.12.$j hat die App am ${am == null ? '' : datumText(am)} '
              'selbst festgehalten. Prüfe ihn gegen deine Auszüge, bevor du abschließt.',
          aktion: 'Stand prüfen',
          onAktion: v.dezemberstand == null
              ? null
              : () => showDialog<void>(
                    context: context,
                    builder: (_) => StandDialog.bearbeiten(v.dezemberstand!),
                  ),
        );
      case Abschlusswarnung.keinStand:
        return Hinweisband(
          typ: StatusTyp.warnung,
          text: 'Für den 31.12.$j ist kein Stand festgehalten – Vermögen, liquide Mittel und '
              'Sparziele wären die von heute.',
          aktion: 'Stand zum 31.12. festhalten',
          onAktion: () => showDialog<void>(
            context: context,
            builder: (_) => StandDialog(monat: jahresende(j)),
          ),
        );
      case Abschlusswarnung.zeileVorhanden:
        final notiz = v.vorhandeneZeile?.notiz.trim() ?? '';
        return Hinweisband(
          typ: StatusTyp.info,
          text: 'Für $j gibt es schon eine Zeile in der Mehrjahresübersicht. Der Abschluss '
              'ersetzt sie.${notiz.isEmpty ? '' : ' Ihre Notiz ist übernommen.'}',
        );
      case Abschlusswarnung.nurZahlungen:
        final n = v.monate.where((m) => m == Monatsdaten.nurZahlungen).length;
        return Hinweisband(
          typ: StatusTyp.info,
          text: '${n == 1 ? '1 Monat hat' : '$n Monate haben'} nur Zahlungen und keine '
              'Buchungen – „Ist + Plan“ nimmt für sie den Plan.',
        );
    }
  }

  List<Widget> _einnahmenUndAusgaben(BuildContext context, Abschlussvorlage v) {
    final istMonate = v.abschluss.istMonate;
    final quellen = [
      Archivquelle.plan,
      if (istMonate > 0) Archivquelle.ist,
      if (v.monate.contains(Monatsdaten.buchungen)) Archivquelle.istPlusPlan,
    ];
    final quelle = werteNachQuelle(_quelle, v.plan);
    final einnahmen = zahlAusText(_einnahmen.text) ?? 0;
    final ausgaben = zahlAusText(_ausgaben.text) ?? 0;
    final vonHand = (einnahmen - quelle.einnahmen).abs() >= _cent ||
        (ausgaben - quelle.ausgaben).abs() >= _cent;
    final erklaerung = switch (_quelle) {
      Archivquelle.plan => 'Einnahmen und Ausgaben laut Plan, Abrechnungen eingerechnet.',
      Archivquelle.ist =>
        'Buchungen und Zahlungen aller zwölf Monate. Monate ohne Ist-Daten zählen mit 0 €.',
      Archivquelle.istPlusPlan => 'Monate mit Buchungen aus dem Ist, die übrigen aus dem Plan.',
    };
    final vorschlag = v.vorgabe == Archivquelle.ist
        ? 'Vorgeschlagen: Ist – alle zwölf Monate haben Ist-Daten.'
        : istMonate == 0
            ? 'Vorgeschlagen: Plan – noch kein Monat hat Ist-Daten.'
            : 'Vorgeschlagen: Plan – erst $istMonate von $istMonateVollstaendig Monaten '
                '${istMonate == 1 ? 'hat' : 'haben'} Ist-Daten.';
    void geaendert(String _) => setState(() => _werteSelbst = true);
    return [
      const _Abschnitt('Einnahmen und Ausgaben'),
      Wrap(
        spacing: Mass.abstand8,
        runSpacing: Mass.abstand8,
        children: [
          for (final q in quellen)
            AuswahlChip(
              text: q.bezeichnung,
              ausgewaehlt: q == _quelle,
              onTap: () => _quelleWaehlen(v, q),
            ),
        ],
      ),
      const SizedBox(height: Mass.abstand12),
      Monatsleiste(
        jahr: _jahr,
        monate: v.monate,
        istMaske: _quelle == Archivquelle.istPlusPlan ? quelle.istMaske : null,
      ),
      const SizedBox(height: Mass.abstand8),
      _kleintext(context, _legende(v.monate), unten: Mass.abstand4),
      _kleintext(context, '$erklaerung $vorschlag', unten: Mass.abstand16),
      Formularzeile(felder: [
        _betragsfeld(_einnahmen, 'Einnahmen', onChanged: geaendert),
        _betragsfeld(_ausgaben, 'Ausgaben', onChanged: geaendert),
      ]),
      _kleintext(
        context,
        'Saldo: ${euro(einnahmen - ausgaben)}'
        '${vonHand ? ' · von Hand geändert (laut ${_quelle.bezeichnung}: '
            '${euro(quelle.einnahmen)} / ${euro(quelle.ausgaben)})' : ''}',
        unten: Mass.abstand24,
      ),
    ];
  }

  List<Widget> _jahresende(Abschlussvorlage v) {
    final w = v.jahresende;
    final j = _jahr;
    final untertitel = switch (w.herkunft) {
      Jahresendherkunft.stand => 'Aus dem festgehaltenen Stand zum 31.12.$j.',
      Jahresendherkunft.standAutomatisch =>
        'Von der App am ${w.automatischAm == null ? '' : datumText(w.automatischAm!)} '
            'festgehalten – noch nicht geprüft.',
      Jahresendherkunft.heute => v.stichtag.year > j
          ? 'Kein Stand zum 31.12. – Vermögen, liquide Mittel und Sparziele von heute '
              '(${datumText(v.stichtag)}), Schulden zum 31.12.$j gerechnet.'
          : 'Noch kein Stand zum 31.12. – Werte und Schulden von heute '
              '(${datumText(v.stichtag)}).',
    };
    String betrag(double? wert) => wert == null ? '–' : euro(wert);
    return [
      _Abschnitt('Stand zum 31.12.$j', untertitel: untertitel),
      for (final (bezeichnung, wert) in [
        ('Gesamtvermögen', w.vermoegen),
        ('Davon liquide', w.liquide),
        ('Schulden', w.schulden),
        ('Sparziele angespart', w.sparziele),
        ('Zinskosten Kredite', v.abschluss.zinskosten),
        ('Tilgung Kredite', v.abschluss.tilgung),
      ])
        Kennzahlzeile(bezeichnung: bezeichnung, wert: betrag(wert)),
      const SizedBox(height: Mass.abstand24),
    ];
  }

  List<Widget> _kontostandTeil(Abschlussvorlage v) {
    final plan = v.plan.kontostandJahresende;
    final ist = _freiwillig(_kontostand);
    final abweichung = ist == null ? '–' : euroMitVorzeichen(_aufCent(ist - plan));
    return [
      _Abschnitt('Kontostand Girokonto 31.12.$_jahr'),
      Kennzahlzeile(bezeichnung: 'Laut Plan', wert: euro(plan)),
      const SizedBox(height: Mass.abstand16),
      Formularzeile(felder: [
        _betragsfeld(
          _kontostand,
          'Laut Auszug',
          pflicht: false,
          negativ: true,
          hilfe: v.jahresende.kontostandIst == null
              ? 'Trag den Kontostand laut Auszug vom 31.12. ein'
              : 'Aus dem Stand zum 31.12. – Summe deiner Girokonten',
          onChanged: (_) => setState(() {
            _kontostandSelbst = true;
            if (!_anfangssaldoSelbst) _anfangssaldoFolgen(v);
          }),
        ),
        TextFormField(
          // Der Schlüssel setzt den angezeigten Wert neu, sobald er sich ändert.
          key: ValueKey('abweichung $abweichung'),
          initialValue: abweichung,
          enabled: false,
          decoration: const InputDecoration(labelText: 'Abweichung'),
        ),
      ]),
    ];
  }

  List<Widget> _steuerUndNebenkosten(Abschlussvorlage v) {
    Widget ergebnis(
      Ergebnisstand stand,
      List<(Ergebnisstand, String)> auswahl,
      ValueChanged<Ergebnisstand> onChanged,
    ) =>
        DropdownButtonFormField<Ergebnisstand>(
          // Folgt die Auswahl der Vorlage, zeigt der neue Schlüssel ihren Wert.
          key: ValueKey(stand),
          isExpanded: true,
          icon: auswahlpfeil,
          initialValue: stand,
          decoration: const InputDecoration(labelText: 'Ergebnis'),
          items: [
            for (final (wert, text) in auswahl) DropdownMenuItem(value: wert, child: Text(text)),
          ],
          onChanged: (wert) {
            if (wert != null) onChanged(wert);
          },
        );

    return [
      const _Abschnitt('Steuer und Nebenkosten'),
      Formularzeile(felder: [
        _betragsfeld(
          _steuer,
          'Steuer: Erstattung (+)',
          pflicht: _steuerStand == Ergebnisstand.endgueltig,
          negativ: true,
          gesperrt: _steuerStand == Ergebnisstand.entfaellt,
          hilfe: v.abschluss.steuerErgebnis == null
              ? 'Nachzahlung mit Minus'
              : 'Schätzung aus dem Modul Steuer · Nachzahlung mit Minus',
          onChanged: (_) => _steuerSelbst = true,
        ),
        ergebnis(
          _steuerStand,
          const [
            (Ergebnisstand.vorlaeufig, 'vorläufig'),
            (Ergebnisstand.endgueltig, 'laut Bescheid'),
            (Ergebnisstand.entfaellt, 'keine Erklärung'),
          ],
          (wert) => setState(() {
            _steuerStand = wert;
            _steuerSelbst = true;
            if (wert == Ergebnisstand.entfaellt) _steuer.clear();
          }),
        ),
      ]),
      Formularzeile(felder: [
        _betragsfeld(
          _nebenkosten,
          'Nebenkosten: Guthaben (+)',
          pflicht: _nebenkostenStand == Ergebnisstand.endgueltig,
          negativ: true,
          gesperrt: _nebenkostenStand == Ergebnisstand.entfaellt,
          hilfe: v.nebenkosten.hilfe,
          onChanged: (_) => _nebenkostenSelbst = true,
        ),
        ergebnis(
          _nebenkostenStand,
          const [
            (Ergebnisstand.vorlaeufig, 'vorläufig'),
            (Ergebnisstand.endgueltig, 'laut Abrechnung'),
            (Ergebnisstand.entfaellt, 'keine Abrechnung'),
          ],
          (wert) => setState(() {
            _nebenkostenStand = wert;
            _nebenkostenSelbst = true;
            if (wert == Ergebnisstand.entfaellt) _nebenkosten.clear();
          }),
        ),
      ]),
      const SizedBox(height: Mass.abstand4),
    ];
  }
}

/// Dialog für ein archiviertes Jahr der Mehrjahresübersicht (Figma: „Dialog ·
/// Jahr bearbeiten“) – zum Nachtragen früherer Jahre und zum Korrigieren.
class JahrDialog extends ConsumerStatefulWidget {
  const JahrDialog({super.key, this.bisher});

  /// Die gespeicherte Zeile; `null` beim Nachtragen.
  final JahrZeile? bisher;

  @override
  ConsumerState<JahrDialog> createState() => _JahrDialogState();
}

class _JahrDialogState extends ConsumerState<JahrDialog> {
  final _formular = GlobalKey<FormState>();
  late final _jahr = TextEditingController(text: '${widget.bisher?.jahr ?? ''}');
  late final _einnahmen = _betrag(widget.bisher?.einnahmen);
  late final _ausgaben = _betrag(widget.bisher?.ausgaben);
  late final _vermoegen = _betrag(widget.bisher?.gesamtvermoegen);
  late final _schulden = _betrag(widget.bisher?.schulden);
  late final _steuer = _betrag(widget.bisher?.steuerErgebnis);
  late final _nebenkosten = _betrag(widget.bisher?.nebenkostenErgebnis);
  late final _zinsen = _betrag(widget.bisher?.zinskosten);
  late final _kontostand = _betrag(widget.bisher?.kontostandIst);
  late final _anfangssaldo = _betrag(widget.bisher?.anfangssaldo);
  late final _notiz = TextEditingController(text: widget.bisher?.notiz ?? '');
  bool _speichert = false;

  /// Das Jahr, das beim letzten Speichern schon vergeben war.
  int? _vergeben;

  @override
  void dispose() {
    for (final c in [
      _jahr, _einnahmen, _ausgaben, _vermoegen, _schulden, _steuer, _nebenkosten, _zinsen,
      _kontostand, _anfangssaldo, _notiz,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _jahrPruefen(String? text) {
    final jahr = int.tryParse((text ?? '').trim());
    if (jahr == null || jahr < _minJahr || jahr > _maxJahr) {
      return 'Jahr von $_minJahr bis $_maxJahr';
    }
    return jahr == _vergeben ? 'Für $jahr gibt es schon eine Zeile' : null;
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    final bisher = widget.bisher;
    final jahr = int.parse(_jahr.text.trim());
    final einnahmen = _genau(_einnahmen, bisher?.einnahmen)!;
    final ausgaben = _genau(_ausgaben, bisher?.ausgaben)!;
    bool geaendert(double neu, double? alt) => alt == null || (neu - alt).abs() >= _cent;
    // Wer die Summen einer Zeile mit Quelle ändert, weicht von der Quelle ab.
    final vonHand = bisher?.quelle != null &&
        (geaendert(einnahmen, bisher!.einnahmen) || geaendert(ausgaben, bisher.ausgaben));
    try {
      // Nur die Felder des Dialogs: Schätzungen, Kennzeichen und Planwerte
      // bleiben, wie sie sind.
      await ref.read(jahresabschlussRepositoryProvider).speichereJahr(
            JahreCompanion(
              jahr: Value(jahr),
              einnahmen: Value(einnahmen),
              ausgaben: Value(ausgaben),
              gesamtvermoegen: Value(_genau(_vermoegen, bisher?.gesamtvermoegen)!),
              schulden: Value(_genau(_schulden, bisher?.schulden)!),
              steuerErgebnis: Value(_genau(_steuer, bisher?.steuerErgebnis)),
              nebenkostenErgebnis: Value(_genau(_nebenkosten, bisher?.nebenkostenErgebnis)),
              zinskosten: Value(_genau(_zinsen, bisher?.zinskosten) ?? 0),
              notiz: Value(_notiz.text.trim()),
              kontostandIst: Value(_genau(_kontostand, bisher?.kontostandIst)),
              anfangssaldo: Value(_genau(_anfangssaldo, bisher?.anfangssaldo)),
              werteVonHand: vonHand ? const Value(true) : const Value.absent(),
            ),
            bisherigesJahr: bisher?.jahr,
          );
      if (mounted) Navigator.of(context).pop();
    } on JahrVergeben {
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _vergeben = jahr;
      });
      _formular.currentState!.validate();
    }
  }

  Future<void> _loeschen() async {
    final jahr = widget.bisher!.jahr;
    final bestaetigt = await loeschenBestaetigen(
      context,
      'Jahr $jahr löschen?',
      'Die Jahreswerte verschwinden aus der Mehrjahresübersicht.',
    );
    if (!bestaetigt) return;
    await ref.read(jahresabschlussRepositoryProvider).loescheJahr(jahr);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final bisher = widget.bisher;
    final neu = bisher == null;
    // Die Jahreszahl eines Abschlusses hängt am Merkwert und an der Archivkopie.
    final abgeschlossen = bisher?.abgeschlossenAm != null;
    const minus = 'Nachzahlung mit Minus';
    return Dialograhmen(
      titel: neu ? 'Jahr nachtragen' : 'Jahr bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: neu || _speichert ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          TextFormField(
            controller: _jahr,
            autofocus: neu,
            enabled: !abgeschlossen,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Jahr',
              helperText: abgeschlossen ? 'Ein abgeschlossenes Jahr behält seine Jahreszahl' : null,
              helperMaxLines: 2,
            ),
            validator: _jahrPruefen,
          ),
          _betragsfeld(_zinsen, 'Zinskosten Kredite', pflicht: false),
        ]),
        Formularzeile(felder: [
          _betragsfeld(_einnahmen, 'Einnahmen'),
          _betragsfeld(_ausgaben, 'Ausgaben'),
        ]),
        Formularzeile(felder: [
          _betragsfeld(_vermoegen, 'Gesamtvermögen'),
          _betragsfeld(_schulden, 'Schulden'),
        ]),
        Formularzeile(felder: [
          _betragsfeld(
            _steuer,
            'Steuer: Erstattung (+)',
            pflicht: false,
            negativ: true,
            hilfe: bisher?.steuerVorlaeufig ?? false
                ? '$minus · vorläufig – den Bescheid trägst du im Jahresblatt ein'
                : minus,
          ),
          _betragsfeld(
            _nebenkosten,
            'Nebenkosten: Guthaben (+)',
            pflicht: false,
            negativ: true,
            hilfe: bisher?.nebenkostenVorlaeufig ?? false
                ? '$minus · vorläufig – die Abrechnung trägst du im Jahresblatt ein'
                : minus,
          ),
        ]),
        Formularzeile(felder: [
          _betragsfeld(
            _kontostand,
            'Kontostand 31.12. laut Auszug',
            pflicht: false,
            negativ: true,
            hilfe: 'Girokonto',
          ),
          _betragsfeld(
            _anfangssaldo,
            'Anfangssaldo 01.01.',
            pflicht: false,
            negativ: true,
            hilfe: 'Girokonto',
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _notiz,
            decoration: const InputDecoration(labelText: 'Notiz'),
          ),
        ]),
      ],
    );
  }
}

/// Dialog „Aus dem Ist neu berechnen“ für die archivierte Zeile [zeile]:
/// Einnahmen und Ausgaben aus Buchungen und Zahlungen, auf Wunsch Vermögen und
/// Schulden aus dem Stand zum 31.12. Schließt nach dem Übernehmen mit `true`.
class JahrNeuBerechnenDialog extends ConsumerStatefulWidget {
  const JahrNeuBerechnenDialog({super.key, required this.zeile});

  final JahrZeile zeile;

  @override
  ConsumerState<JahrNeuBerechnenDialog> createState() => _JahrNeuBerechnenDialogState();
}

class _JahrNeuBerechnenDialogState extends ConsumerState<JahrNeuBerechnenDialog> {
  final _formular = GlobalKey<FormState>();

  /// Nachgetragene Summen stammen meist aus der Finanzmappe – ihr Vermögen
  /// bleibt, solange der Nutzer nichts anderes wählt.
  late bool _standUebernehmen = widget.zeile.abgeschlossenAm != null;
  String? _fehler;

  int get _jahr => widget.zeile.jahr;

  Future<void> _uebernehmen(Istjahr ist, VermoegensstandZeile? stand) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _fehler = null);
    try {
      await ref
          .read(jahresabschlussRepositoryProvider)
          .ausIstNeuBerechnen(_jahr, ist: ist, stand: stand);
      if (mounted) Navigator.of(context).pop(true);
    } on StateError {
      if (mounted) Navigator.of(context).pop();
      messenger.showSnackBar(SnackBar(
        content: Text('Das Jahr $_jahr steht nicht mehr in der Mehrjahresübersicht.'),
      ));
    } catch (fehler) {
      // Die Neuberechnung läuft in einer Transaktion – gescheitert bleibt alles.
      if (mounted) {
        setState(() => _fehler =
            'Das Jahr konnte nicht neu berechnet werden – es wurde nichts geändert. '
            '(${fehlerKurz(fehler)})');
      }
    }
  }

  Dialograhmen _rahmen(List<Widget> kinder, {Dialogaktion? onSpeichern}) => Dialograhmen(
        titel: '$_jahr aus dem Ist neu berechnen',
        formular: _formular,
        speichernText: 'Übernehmen',
        onSpeichern: onSpeichern,
        breite: 560,
        enterSpeichert: false,
        kinder: kinder,
      );

  @override
  Widget build(BuildContext context) {
    final ist = ref.watch(istjahrProvider(_jahr));
    final staende = ref.watch(vermoegensstaendeProvider);
    if (ist.hasError || staende.hasError) {
      return _rahmen([
        Padding(
          padding: const EdgeInsets.only(bottom: Mass.abstand20),
          child: Text(
            'Das Ist für $_jahr konnte nicht berechnet werden: ${ist.error ?? staende.error}',
          ),
        ),
      ]);
    }
    if (!ist.hasValue || !staende.hasValue) {
      return _rahmen([
        const SizedBox(height: 120, child: Center(child: CircularProgressIndicator())),
      ]);
    }
    // Lädt eine Quelle neu, steht noch ihr alter Wert da – übernommen wird erst
    // der neue.
    final laedtNeu = ref.watch(buchungenProvider).isLoading ||
        ref.watch(alleZahlungenProvider).isLoading ||
        staende.isLoading;
    final neu = ist.requireValue;
    final z = widget.zeile;
    final ende = jahresende(_jahr);
    final stand = staende.requireValue.where((s) => s.monat == ende).firstOrNull;
    final hakenMoeglich = stand != null && z.standZum != ende;
    final mitStand = hakenMoeglich && _standUebernehmen;

    final bisherQuelle = archivquelleAus(z.quelle)?.bezeichnung;
    final unveraendert = !mitStand &&
        (neu.einnahmen - z.einnahmen).abs() < _cent &&
        (neu.ausgaben - z.ausgaben).abs() < _cent &&
        neu.istMonate == z.istMonate &&
        z.quelle == Archivquelle.ist.schluessel &&
        !(z.werteVonHand ?? false);
    final text = Theme.of(context).textTheme;
    final kopf = text.labelLarge?.copyWith(color: AppFarben.textSekundaer);
    final zelle = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);

    TableRow zeile(String bezeichnung, String bisher, String neu, {TextStyle? stil}) => TableRow(
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: AppFarben.rahmenStandard)),
          ),
          children: [
            for (final (i, wert) in [bezeichnung, bisher, neu].indexed)
              SizedBox(
                height: 32,
                child: Align(
                  alignment: i == 0 ? Alignment.centerLeft : Alignment.centerRight,
                  child: Text(wert, style: stil ?? zelle),
                ),
              ),
          ],
        );

    return _rahmen(
      onSpeichern: laedtNeu || neu.istMonate == 0
          ? null
          : () => _uebernehmen(neu, mitStand ? stand : null),
      [
        Dialoghinweis(
          'Einnahmen und Ausgaben kommen aus den Buchungen im Haushaltsbuch und den Zahlungen '
          'auf Verträge und Kredite des Jahres $_jahr. Die übrigen Werte bleiben.',
        ),
        Monatsleiste(jahr: _jahr, monate: neu.monate),
        const SizedBox(height: Mass.abstand8),
        _kleintext(context, _legende(neu.monate), unten: Mass.abstand16),
        if (neu.istMonate == 0)
          _band(StatusTyp.info, 'Für $_jahr gibt es keine Buchungen und keine Zahlungen.')
        else if (neu.istMonate < istMonateVollstaendig)
          _band(
            StatusTyp.warnung,
            'Nur ${neu.istMonate} von $istMonateVollstaendig Monaten '
            '${neu.istMonate == 1 ? 'hat' : 'haben'} Ist-Daten – die übrigen zählen mit 0 €.',
          ),
        if (unveraendert) _band(StatusTyp.info, 'Die Werte stimmen schon mit dem Ist überein.'),
        Table(
          columnWidths: const {0: FlexColumnWidth(1.4), 1: FlexColumnWidth(), 2: FlexColumnWidth()},
          children: [
            zeile('', 'Bisher', 'Neu', stil: kopf),
            zeile('Einnahmen', euro(z.einnahmen), euro(neu.einnahmen)),
            zeile('Ausgaben', euro(z.ausgaben), euro(neu.ausgaben)),
            zeile('Saldo', euro(z.einnahmen - z.ausgaben), euro(neu.einnahmen - neu.ausgaben)),
            zeile(
              'Quelle',
              bisherQuelle == null
                  ? '–'
                  : '$bisherQuelle${z.werteVonHand ?? false ? ' · von Hand' : ''}',
              Archivquelle.ist.bezeichnung,
            ),
            zeile('Monate mit Ist-Daten', '${z.istMonate ?? '–'}', '${neu.istMonate}'),
            if (mitStand) ...[
              zeile('Gesamtvermögen', euro(z.gesamtvermoegen), euro(stand.vermoegen)),
              zeile('Schulden', euro(z.schulden), euro(stand.schulden)),
            ],
          ],
        ),
        const SizedBox(height: Mass.abstand12),
        if (hakenMoeglich)
          CheckboxListTile(
            value: _standUebernehmen,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text('Vermögen und Schulden aus dem Stand zum 31.12.$_jahr übernehmen'),
            onChanged: (wert) => setState(() => _standUebernehmen = wert ?? false),
          ),
        const SizedBox(height: Mass.abstand16),
        if (_fehler case final fehler?)
          _kleintext(context, fehler, fehler: true, unten: Mass.abstand20),
      ],
    );
  }

  Widget _band(StatusTyp typ, String text) => Padding(
        padding: const EdgeInsets.only(bottom: Mass.abstand16),
        child: Hinweisband(typ: typ, text: text),
      );
}

/// Nimmt nach einer Rückfrage den letzten Abschluss zurück. [context] ist der
/// des Bildschirms – er lebt noch, wenn ein Blatt davor schon geschlossen ist.
/// Gibt an, ob zurückgenommen wurde.
Future<bool> abschlussZuruecknehmen(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  // Eine Fassung ohne Jahr: Ist nichts mehr zurückzunehmen, kennt die App keines.
  void nichtMehr() => messenger.showSnackBar(
        const SnackBar(content: Text('Der Abschluss lässt sich nicht mehr zurücknehmen.')),
      );

  final ruecknahme = ref.read(ruecknahmeProvider);
  if (ruecknahme == null) {
    nichtMehr();
    return false;
  }
  final vorher = ruecknahme.vorher;
  final j = vorher.jahr;
  final alt = double.tryParse(vorher.anfangssaldo) ?? 0;
  final jetzt = ruecknahme.anfangssaldoJetzt;
  final text = [
    'Das Planjahr wird wieder $j und der Anfangssaldo wieder ${euro(alt)}'
        '${jetzt != null && (jetzt - alt).abs() >= _cent ? ' – den Anfangssaldo ${euro(jetzt)} '
            'für ${j + 1} trägst du beim nächsten Abschluss neu ein' : ''}.',
    vorher.zeileBisher == null
        ? 'Die Zeile $j verschwindet aus der Mehrjahresübersicht, auch mit dem, was du seither '
            'dort eingetragen hast.'
        : 'Die Zeile $j bekommt wieder die Werte von vor dem Abschluss.',
    'Die Archivkopie vom ${datumText(vorher.abgeschlossenAm)} bleibt liegen.',
    'Was du seit dem Abschluss an Einnahmen, Ausgaben und Verträgen geändert hast, zählt danach '
        'im Plan $j.',
    if (ruecknahme.standFolgt)
      'Danach hält die App den Stand zum 31.12.$j mit den Werten von heute fest – prüfe ihn '
          'dann unter „Vermögen & Sparziele“.',
  ].join(' ');

  final bestaetigt = await rueckfrage(
    context,
    titel: 'Abschluss $j zurücknehmen?',
    text: text,
    bestaetigen: 'Zurücknehmen',
    kritisch: true,
  );
  if (!bestaetigt) return false;
  try {
    await ref.read(jahresabschlussRepositoryProvider).abschlussZuruecknehmen();
  } on KeineRuecknahme {
    nichtMehr();
    return false;
  } catch (fehler) {
    // Die Rücknahme läuft in einer Transaktion – gescheitert bleibt alles.
    messenger.showSnackBar(SnackBar(
      content: Text(
        'Der Abschluss konnte nicht zurückgenommen werden – es wurde nichts geändert. '
        '(${fehlerKurz(fehler)})',
      ),
    ));
    return false;
  }
  messenger.showSnackBar(SnackBar(
    duration: const Duration(seconds: 8),
    content: Text('Abschluss $j zurückgenommen – das Planjahr ist wieder $j.'),
  ));
  return true;
}
