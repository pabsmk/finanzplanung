import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/jahresabschluss_repository.dart';
import '../../data/steuerarchiv.dart' show Bescheidstand;
import '../../domain/jahresabschluss/abschlusswerte.dart';
import '../../domain/jahresabschluss/archivquelle.dart';
import '../../domain/jahresabschluss/jahresabschluss.dart';
import '../../domain/konten/kontensumme.dart' show AnfangssaldoWeichtAb;
import '../../domain/konten/kontostand.dart' show istGueltigerBetrag;
import '../../domain/nebenkosten/nebenkostensummen.dart' show Nebenkostensumme;
import '../../domain/nebenkosten/summentexte.dart' show Summenanzahl;
import '../../domain/vermoegen/jahresendstand.dart';
import '../design/tokens.dart';
import '../haushaltsbuch/haushaltsbuch_anbieter.dart';
import '../haushaltsbuch/konten_anbieter.dart' show kontenProvider, kontoabgleicheProvider;
import '../jahresplan/abrechnung_dialog.dart' show AnfangssaldoDialog;
import '../shell/app_shell.dart' show ausgewaehltesModulProvider;
import '../steuer/erklaerungen_anbieter.dart' show steuererwartungProvider;
import '../vermoegen/vermoegen_anbieter.dart';
import '../vermoegen/vermoegen_dialoge.dart';
import '../widgets/aufzaehlung.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularpruefung.dart';
import '../widgets/formularzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import '../zaehler/nebenkosten_anbieter.dart'
    show NichtLesbareAbrechnung, nebenkostenuebersichtProvider;
import '../zaehler/wohnungen_anbieter.dart' show wohnungenProvider;
import '../zaehler/zaehler_hilfen.dart' show auswahlpfeil;
import 'jahresabschluss_anbieter.dart';

/// Frühestes und spätestes Jahr der Mehrjahresübersicht.
const _minJahr = 1990;
const _maxJahr = 2100;

/// Ab dieser Abweichung gilt ein Betrag als von Hand geändert.
const _cent = 0.005;

/// Die Hilfe eines gesperrten Felds nennt den Grund der Sperre und bleibt
/// deshalb lesbar, statt mit dem Feld zu verblassen.
const _hilfeGesperrt = TextStyle(color: AppFarben.textSekundaer);

/// Hilfetext des Steuerfelds, wenn der Abschluss „keine Erklärung“ von Hand
/// festhält.
const _hilfeKeineVonHand =
    'Gilt nur für den Jahresabschluss – im Modul Steuer bleibt die Erklärung unverändert';

const _betragUngueltig = 'Der gespeicherte Betrag ist keine gültige Zahl';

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
  if (zahlZuGross(text)) return zahlZuGrossText;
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
  // Flutter kürzte längere Hilfetexte sonst auf eine Zeile mit „…“; so viele
  // braucht der längste gewöhnliche im schmalen Feld.
  int hilfezeilen = 4,
  bool gesperrt = false,
  ValueChanged<String>? onChanged,
  Key? key,
}) =>
    TextFormField(
      key: key,
      controller: controller,
      enabled: !gesperrt,
      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
      decoration: InputDecoration(
        labelText: bezeichnung,
        suffixText: '€',
        helperText: hilfe,
        helperStyle: gesperrt ? _hilfeGesperrt : null,
        helperMaxLines: hilfezeilen,
        // „Der Wert darf nicht negativ sein“ braucht im schmalen Feld zwei Zeilen.
        errorMaxLines: 2,
      ),
      validator: gesperrt ? null : (t) => _betragPruefen(t, pflicht: pflicht, negativ: negativ),
      onChanged: onChanged,
    );

TextEditingController _betrag(double? wert) =>
    TextEditingController(text: _text(wert));

String _text(double? wert) => wert == null ? '' : zahlText(wert);

/// Der Betrag im Feld [c]; `null`, solange dort nichts steht, was das Feld annimmt.
/// [negativ]: ob es einen Betrag unter null annimmt.
double? _freiwillig(TextEditingController c, {bool negativ = true}) =>
    _betragPruefen(c.text, negativ: negativ) == null ? zahlAusText(c.text) : null;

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
///
/// Gehört zum 31.12. ein Konto zur Summe der Konten, spricht der Abschnitt
/// Kontostand von allen Konten statt vom Girokonto. Ein Angebot aus den Konten
/// setzt beim Übernehmen das Feld wie eine Eingabe; ein Anfangssaldo, der nicht
/// zur Summe der Konten zum Jahresbeginn passt, steht als Warnung oben – beides
/// sperrt nichts.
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

  // Mit jeder Wahl entsteht das Auswahlfeld neu; an diesen Knoten behält es den
  // Fokus, und Tab geht von dort weiter.
  final _steuerauswahl = FocusNode();
  final _nebenkostenauswahl = FocusNode();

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

  /// Den Steuerbetrag hat der Nutzer getippt; ein Wechsel der Auswahl lässt ihn
  /// dann stehen. Ein vorbelegter gilt nur zusammen mit „vorläufig“.
  bool _steuerGetippt = false;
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
    _steuerauswahl.dispose();
    _nebenkostenauswahl.dispose();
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
    if (!_kontostandSelbst) _kontostand.text = _text(v.kontostandVorbelegung.wert);
    if (!_anfangssaldoSelbst) _anfangssaldoFolgen(v);
    // Was aus den Bescheiden kommt, geht jeder Eingabe vor.
    if (v.steuer.gesperrt || !_steuerSelbst) _steuerFolgen(v);
    if (!_nebenkostenSelbst) {
      _nebenkosten.text = _text(v.nebenkosten.betrag);
      _nebenkostenStand = v.nebenkosten.stand;
    }
  }

  void _steuerFolgen(Abschlussvorlage v) {
    _steuer.text = _text(v.steuer.betrag);
    _steuerStand = v.steuer.stand;
    _steuerSelbst = false;
    _steuerGetippt = false;
  }

  /// Die Auswahl neben dem Steuerbetrag. „laut Bescheid“ verlangt den Betrag des
  /// Bescheids, deshalb verschwindet die vorbelegte Schätzung; mit „vorläufig“
  /// kommt sie in ein leeres Feld zurück.
  void _steuerstandWaehlen(Abschlussvorlage v, Ergebnisstand stand) {
    // Auch die Wahl des Eintrags, der schon gilt, kommt hier an.
    if (stand == _steuerStand) return;
    setState(() {
      if (stand == Ergebnisstand.vorlaeufig && _steuer.text.trim().isEmpty) {
        _steuerFolgen(v);
        return;
      }
      if (stand == Ergebnisstand.entfaellt || !_steuerGetippt) {
        _steuer.clear();
        _steuerGetippt = false;
      }
      _steuerStand = stand;
      _steuerSelbst = true;
    });
  }

  /// Der Steuerbetrag, wie er gespeichert wird. Eine unveränderte Vorbelegung
  /// geht ungerundet ins Archiv, ein von Hand eingetragener Bescheid nie.
  double? _steuerbetrag(Abschlussvorlage v) => switch (_steuerStand) {
        Ergebnisstand.entfaellt => null,
        Ergebnisstand.endgueltig when !v.steuer.gesperrt => _freiwillig(_steuer),
        _ => _genau(_steuer, v.steuer.betrag),
      };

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

  /// Übernimmt die angebotene Summe der Konten wie eine Eingabe: Das Feld
  /// folgt der Vorlage danach nicht mehr, und der Anfangssaldo des neuen
  /// Jahres folgt ihm, solange er nicht selbst geändert ist.
  void _angebotUebernehmen(Abschlussvorlage v, double summe) => setState(() {
        _kontostand.text = zahlText(summe);
        _kontostandSelbst = true;
        if (!_anfangssaldoSelbst) _anfangssaldoFolgen(v);
      });

  /// Schließt den Dialog ohne Abschluss und zeigt die Konten.
  void _kontenOeffnen() {
    final modul = ref.read(ausgewaehltesModulProvider.notifier);
    Navigator.of(context).pop();
    modul.oeffneKonten();
  }

  Future<void> _abschliessen() async {
    final v = _vorlage;
    if (v == null) return;
    if (_fehler != null) setState(() => _fehler = null);
    if (!formularGueltig(_formular)) return;
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    final quelle = werteNachQuelle(_quelle, v.plan);
    final eingabe = Abschlusseingabe(
      quelle: _quelle,
      einnahmen: _genau(_einnahmen, quelle.einnahmen)!,
      ausgaben: _genau(_ausgaben, quelle.ausgaben)!,
      kontostandIst: _genau(_kontostand, v.kontostandVorbelegung.wert),
      steuer: _steuerbetrag(v),
      steuerStand: _steuerStand,
      nebenkosten: _nebenkostenStand == Ergebnisstand.entfaellt
          ? null
          : _genau(_nebenkosten, v.nebenkosten.betrag),
      nebenkostenStand: _nebenkostenStand,
      notiz: _notiz.text.trim(),
    );
    final anfangssaldo = _genau(
      _anfangssaldo,
      v.kontostandVorbelegung.wert ?? v.plan.kontostandJahresende,
    )!;
    final Abschlussergebnis ergebnis;
    try {
      ergebnis = await ref.read(jahresabschlussRepositoryProvider).jahrAbschliessen(
            werte: abschlusszeile(v, eingabe),
            anfangssaldo: anfangssaldo,
            steuerErwartung: v.steuerErwartung,
          );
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
      return;
    }
    // Erst hier: Ein Fehler beim Schließen ist kein gescheiterter Abschluss.
    if (mounted) schliesseDialog(context, ergebnis);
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
    final anfangssaldo = v.anfangssaldoAbweichung;
    final zaehlt = v.kontostandVorbelegung.zaehlt;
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
        if (anfangssaldo != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand12),
            child: _anfangssaldoband(v, anfangssaldo),
          ),
        if (v.warnungen.isNotEmpty || anfangssaldo != null) const SizedBox(height: Mass.abstand8),
        ..._einnahmenUndAusgaben(context, v),
        ..._jahresende(v),
        ..._kontostandTeil(v),
        ..._steuerUndNebenkosten(v),
        _Abschnitt('Neues Jahr ${_jahr + 1}'),
        Formularzeile(felder: [
          _betragsfeld(
            _anfangssaldo,
            zaehlt ? 'Anfangssaldo ${_jahr + 1}' : 'Anfangssaldo Girokonto ${_jahr + 1}',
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

  /// Warnt, dass der Plan mit einem anderen Anfangssaldo rechnet, als die
  /// Konten zum Jahresbeginn hatten. Gesperrt wird nichts; die Aktion öffnet
  /// den Dialog „Anfangssaldo“ mit der Summe im Feld.
  Widget _anfangssaldoband(Abschlussvorlage v, AnfangssaldoWeichtAb a) => Hinweisband(
        typ: StatusTyp.warnung,
        text: '„Laut Plan“ rechnet mit dem Anfangssaldo ${euro(v.plan.anfangssaldo)}, deine '
            'Konten standen am 01.01.$_jahr bei ${euro(a.summe)}. Passe den Anfangssaldo an, '
            'bevor du abschließt.',
        aktion: 'Anfangssaldo anpassen …',
        // Beim Neuladen ist die Summe noch die alte; ins Feld kommt erst die neue.
        // Ein Dialog darüber ginge am Ende des Abschlusses ungespeichert mit zu.
        onAktion: v.laedtNeu || _speichert
            ? null
            : () => showDialog<void>(
                  context: context,
                  builder: (_) => AnfangssaldoDialog(
                    planjahr: _jahr,
                    bisher: v.plan.anfangssaldo,
                    vorbelegung: a.summe,
                  ),
                ),
      );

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
          onAktion: v.dezemberstand == null || _speichert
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
          onAktion: _speichert
              ? null
              : () => showDialog<void>(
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
    final einnahmen = _freiwillig(_einnahmen, negativ: false) ?? 0;
    final ausgaben = _freiwillig(_ausgaben, negativ: false) ?? 0;
    final vonHand = (einnahmen - quelle.einnahmen).abs() >= _cent ||
        (ausgaben - quelle.ausgaben).abs() >= _cent;
    final erklaerung = switch (_quelle) {
      Archivquelle.plan => 'Einnahmen und Ausgaben laut Plan, einmalige Posten eingerechnet.',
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
    final abweichung = ist == null || !istGueltigerBetrag(ist - plan)
        ? '–'
        : euroMitVorzeichen(_aufCent(ist - plan));
    final k = v.kontostandVorbelegung;
    final band = _kontenband(v);
    // Steht die angebotene Summe im Feld, sagt der Hilfetext das – nach
    // derselben Regel, mit der der Abschluss die Quelle festhält, und für den
    // Betrag, der gespeichert würde. Sonst zählt nur die Vorbelegung.
    final hilfe = kontensummenart(_genau(_kontostand, k.wert), k) == Kontensummenart.angebot
        ? 'Summe deiner Konten zum 31.12.$_jahr – nicht ganz laut Bank'
        : k.herkunft == Kontostandherkunft.konten
            ? 'Summe deiner Konten laut Bank zum 31.12.$_jahr'
            : k.wert == null
                ? 'Trag den Kontostand laut Auszug vom 31.12. ein'
                : 'Aus dem Stand zum 31.12. – Summe deiner Girokonten';
    return [
      _Abschnitt(
        k.zaehlt ? 'Kontostand 31.12.$_jahr – alle Konten' : 'Kontostand Girokonto 31.12.$_jahr',
      ),
      Kennzahlzeile(bezeichnung: 'Laut Plan', wert: euro(plan)),
      const SizedBox(height: Mass.abstand16),
      if (band != null)
        Padding(padding: const EdgeInsets.only(bottom: Mass.abstand16), child: band),
      Formularzeile(felder: [
        _betragsfeld(
          _kontostand,
          'Laut Auszug',
          pflicht: false,
          negativ: true,
          hilfe: hilfe,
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

  /// Das Band zwischen „Laut Plan“ und den Feldern: die Summe der Konten zum
  /// Übernehmen, wenn sie nicht ganz laut Bank feststeht, oder die Konten,
  /// denen für die Summe der Anfangsstand fehlt; `null` ohne beides. Ob ein
  /// Konto zählt, sagt allein die Vorbelegung.
  Widget? _kontenband(Abschlussvorlage v) {
    final k = v.kontostandVorbelegung;
    if (k.angebot case final angebot?) {
      final rechnerisch = aufzaehlung([for (final konto in angebot.rechnerisch) konto.name]);
      return Hinweisband(
        typ: StatusTyp.info,
        text: 'Summe deiner Konten übernehmen: ${euro(angebot.wert)} ($rechnerisch rechnerisch, '
            'ohne Stand laut Bank zum 31.12.$_jahr)',
        aktion: 'Übernehmen',
        // Beim Neuladen ist der Betrag noch der alte – übernommen und damit
        // festgeschrieben wird erst der neue.
        onAktion: v.laedtNeu ? null : () => _angebotUebernehmen(v, angebot.wert),
      );
    }
    if (k.ohneStand.isEmpty) return null;
    return Hinweisband(
      typ: StatusTyp.info,
      text: 'Für die Summe deiner Konten zum 31.12.$_jahr fehlt noch der Anfangsstand bei: '
          '${aufzaehlung([for (final konto in k.ohneStand) konto.name])}.',
      aktion: 'Konten öffnen',
      onAktion: _speichert ? null : _kontenOeffnen,
    );
  }

  List<Widget> _steuerUndNebenkosten(Abschlussvorlage v) {
    Widget ergebnis(
      Ergebnisstand stand,
      FocusNode fokus,
      List<(Ergebnisstand, String)> auswahl,
      ValueChanged<Ergebnisstand>? onChanged,
    ) =>
        DropdownButtonFormField<Ergebnisstand>(
          // Folgt die Auswahl der Vorlage, zeigt der neue Schlüssel ihren Wert.
          key: ValueKey(stand),
          focusNode: fokus,
          isExpanded: true,
          icon: auswahlpfeil,
          initialValue: stand,
          decoration: const InputDecoration(labelText: 'Ergebnis'),
          items: [
            for (final (wert, text) in auswahl) DropdownMenuItem(value: wert, child: Text(text)),
          ],
          onChanged: onChanged == null
              ? null
              : (wert) {
                  if (wert != null) onChanged(wert);
                },
        );

    final steuer = v.steuer;
    return [
      const _Abschnitt('Steuer und Nebenkosten'),
      Formularzeile(felder: [
        _betragsfeld(
          _steuer,
          'Steuer: Erstattung (+)',
          // Mit dem Stand beginnt das Feld neu: Eine alte Fehlermeldung stünde
          // sonst dort, wo der Hilfetext den Stand erklärt.
          key: ValueKey(('Steuer', _steuerStand, steuer.gesperrt)),
          pflicht: _steuerStand == Ergebnisstand.endgueltig,
          negativ: true,
          gesperrt: steuer.gesperrt || _steuerStand == Ergebnisstand.entfaellt,
          hilfe: switch (_steuerStand) {
            Ergebnisstand.endgueltig when !steuer.gesperrt => hilfeSteuerVonHand,
            Ergebnisstand.entfaellt when !steuer.gesperrt => _hilfeKeineVonHand,
            _ => steuer.hilfe,
          },
          onChanged: (_) {
            _steuerSelbst = true;
            _steuerGetippt = true;
          },
        ),
        ergebnis(
          _steuerStand,
          _steuerauswahl,
          const [
            (Ergebnisstand.vorlaeufig, 'vorläufig'),
            (Ergebnisstand.endgueltig, 'laut Bescheid'),
            (Ergebnisstand.entfaellt, 'keine Erklärung'),
          ],
          steuer.gesperrt ? null : (wert) => _steuerstandWaehlen(v, wert),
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
          // Mehrere Gründe, warum die Summe noch vorläufig ist, stehen hintereinander.
          hilfezeilen: (v.nebenkostensumme?.gesamt ?? 0) > 1 ? 6 : 4,
          onChanged: (_) => _nebenkostenSelbst = true,
        ),
        ergebnis(
          _nebenkostenStand,
          _nebenkostenauswahl,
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
      if (v.nebenkostensumme case final summe? when summe.gesamt > 1)
        _Abrechnungsaufstellung(summe: summe, unlesbar: v.unlesbareAbrechnungen),
      const SizedBox(height: Mass.abstand4),
    ];
  }
}

/// Die Abrechnungen hinter der Summe, zunächst zugeklappt: je Abrechnung der Name
/// und ihr Ergebnis für den Haushalt.
class _Abrechnungsaufstellung extends ConsumerStatefulWidget {
  const _Abrechnungsaufstellung({required this.summe, required this.unlesbar});

  final Nebenkostensumme summe;
  final List<NichtLesbareAbrechnung> unlesbar;

  @override
  ConsumerState<_Abrechnungsaufstellung> createState() => _AbrechnungsaufstellungState();
}

class _AbrechnungsaufstellungState extends ConsumerState<_Abrechnungsaufstellung> {
  bool _offen = false;

  List<(String, String)> get _zeilen {
    final liste = ref.watch(nebenkostenuebersichtProvider).value;
    final wohnungen = ref.watch(wohnungenProvider).value ?? const [];
    String mitWohnung(String name, int? wohnungId) => [
          name,
          if (wohnungen.length > 1)
            ?wohnungen.where((w) => w.id == wohnungId).firstOrNull?.name,
        ].join(' · ');
    return [
      for (final a in widget.summe.abrechnungen)
        (
          mitWohnung(liste?.mit(a.id)?.name ?? 'Nebenkostenabrechnung', a.wohnungId),
          switch (a.ergebnis.ergebnisHaushalt) {
            null => 'Ergebnis fehlt',
            final betrag when a.eckdaten.istHausgeld && a.eckdaten.beschlussAm == null =>
              '${euroMitVorzeichen(betrag)} · vorläufig',
            final betrag => euroMitVorzeichen(betrag),
          },
        ),
      for (final u in widget.unlesbar) (mitWohnung('Abrechnung nicht lesbar', u.wohnungId), '–'),
    ];
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Mass.abstand12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextButton.icon(
              onPressed: () => setState(() => _offen = !_offen),
              iconAlignment: IconAlignment.end,
              icon: Icon(_offen ? Icons.expand_less : Icons.expand_more, size: 20),
              label: Text(_offen ? 'Abrechnungen ausblenden' : 'Abrechnungen zeigen'),
            ),
            if (_offen)
              for (final (bezeichnung, wert) in _zeilen)
                Kennzahlzeile(bezeichnung: bezeichnung, wert: wert, umbrechen: true),
          ],
        ),
      );
}

/// Dialog für ein archiviertes Jahr der Mehrjahresübersicht (Figma: „Dialog ·
/// Jahr bearbeiten“) – zum Nachtragen früherer Jahre und zum Korrigieren.
///
/// Ist für das Jahr ein Steuerbescheid eingetragen, kommt das Steuerergebnis aus
/// den Bescheiden: Das Feld ist gesperrt, und gespeichert wird es hier nicht.
/// Dasselbe gilt beim Nachtragen eines Jahres, für das im Modul Steuer „keine
/// Erklärung“ festgelegt ist.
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
  // Statt eines beschädigten Betrags ist das Feld leer.
  late final _steuer = _betrag(_steuerBeschaedigt ? null : widget.bisher?.steuerErgebnis);
  late final _nebenkosten = _betrag(widget.bisher?.nebenkostenErgebnis);
  late final _zinsen = _betrag(widget.bisher?.zinskosten);
  late final _kontostand = _betrag(widget.bisher?.kontostandIst);
  late final _anfangssaldo = _betrag(widget.bisher?.anfangssaldo);
  late final _notiz = TextEditingController(text: widget.bisher?.notiz ?? '');
  bool _speichert = false;

  /// Ob das gespeicherte Steuerergebnis keine gültige Zahl ist.
  late final bool _steuerBeschaedigt = !_gueltig(widget.bisher?.steuerErgebnis);

  static bool _gueltig(double? betrag) => betrag == null || istGueltigerBetrag(betrag);

  /// Das Jahr, das beim letzten Speichern schon vergeben war.
  int? _vergeben;
  String? _fehler;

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

  /// Das Jahr in [text]; `null`, solange dort keines der Mehrjahresübersicht steht.
  static int? _jahrAus(String? text) {
    final jahr = int.tryParse((text ?? '').trim());
    return jahr == null || jahr < _minJahr || jahr > _maxJahr ? null : jahr;
  }

  String? _jahrPruefen(String? text) {
    final jahr = _jahrAus(text);
    if (jahr == null) return 'Jahr von $_minJahr bis $_maxJahr';
    return jahr == _vergeben ? 'Für $jahr gibt es schon eine Zeile' : null;
  }

  /// Ob das Steuerergebnis für [jahr] aus dem Modul Steuer kommt. „Keine
  /// Erklärung“ übernimmt nur eine Zeile, die für das Jahr neu ist; in der
  /// vorhandenen bleibt, was der Nutzer dort einträgt.
  bool _steuerGesperrt(int jahr, Bescheidstand bescheide) =>
      bescheide.eingetragen > 0 ||
      jahr != widget.bisher?.jahr && bescheide.alleOhneErklaerung;

  /// Ohne [archivsteuer] steht im Feld kein gültiges Jahr – dann scheitert die
  /// Prüfung des Formulars.
  Future<void> _speichern(Archivsteuer? archivsteuer) async {
    if (_fehler != null) setState(() => _fehler = null);
    if (!formularGueltig(_formular) || archivsteuer == null) return;
    setState(() {
      _speichert = true;
      _fehler = null;
    });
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
              // Aus den Bescheiden setzt es das Repository; was von Hand davon
              // abweicht, bleibt. Ohne Eingabe bleibt auch ein beschädigter
              // Betrag: Leer hieße, es gäbe kein Ergebnis.
              steuerErgebnis: _steuerGesperrt(jahr, archivsteuer.bescheide) ||
                      _steuerBeschaedigt && _steuer.text.trim().isEmpty
                  ? const Value.absent()
                  : Value(_genau(_steuer, bisher?.steuerErgebnis)),
              nebenkostenErgebnis: Value(_genau(_nebenkosten, bisher?.nebenkostenErgebnis)),
              zinskosten: Value(_genau(_zinsen, bisher?.zinskosten) ?? 0),
              notiz: Value(_notiz.text.trim()),
              kontostandIst: Value(_genau(_kontostand, bisher?.kontostandIst)),
              anfangssaldo: Value(_genau(_anfangssaldo, bisher?.anfangssaldo)),
              werteVonHand: vonHand ? const Value(true) : const Value.absent(),
            ),
            bisherigesJahr: bisher?.jahr,
            steuerErwartung: archivsteuer.erwartung,
          );
    } on JahrVergeben {
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _vergeben = jahr;
      });
      // Der Dialog rollt zum Feld „Jahr“, das den Grund nennt.
      formularGueltig(_formular);
      return;
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = 'Das Jahr konnte nicht gespeichert werden. (${fehlerKurz(fehler)})';
      });
      return;
    }
    if (mounted) schliesseDialog(context);
  }

  /// Das gesperrte Steuerfeld: was heute in der Zeile steht, beim neuen Jahr die
  /// Summe der Bescheide, sobald keiner mehr fehlt.
  Widget _steuerLautBescheid(int jahr, Archivsteuer archivsteuer) {
    final bescheide = archivsteuer.bescheide;
    final bisher = widget.bisher;
    // Ein Bescheid kann dazugekommen sein, seit der Dialog offen ist.
    final zeile = ref
            .watch(archivjahreProvider)
            .value
            ?.where((z) => z.jahr == bisher?.jahr)
            .firstOrNull ??
        bisher;
    final wert = jahr != bisher?.jahr && bescheide.vollstaendig
        ? bescheide.summe
        : zeile?.steuerErgebnis;
    final gueltig = _gueltig(wert);
    final betrag = _text(gueltig ? wert : null);
    const aendern = 'ändern kannst du ihn im Modul Steuer';
    final hilfe = switch (archivsteuer.teilweise) {
      // Auch im Modul Steuer lässt sich dieses Jahr dann nicht ändern.
      _ when !gueltig => '$_betragUngueltig – hier hilft eine Sicherung',
      _ when bescheide.alleOhneErklaerung => 'Im Modul Steuer als „keine Erklärung“ festgelegt',
      (:final da, :final von) =>
        '$da von $von Bescheiden eingetragen – den zweiten trägst du im Jahresblatt ein',
      _ when bescheide.gleichtSumme(wert) => 'Laut Bescheid – $aendern',
      // Ob noch einer fehlt, lässt sich gerade nicht sagen.
      _ when !bescheide.vollstaendig =>
        'Ein Bescheid ist eingetragen – einen weiteren trägst du im Jahresblatt ein',
      // Der Betrag von Hand wurde neben den Bescheiden so gelassen.
      _ => 'Laut Bescheid ${euroMitVorzeichen(bescheide.summe!)} – $aendern',
    };
    return TextFormField(
      // Der Schlüssel setzt den angezeigten Wert neu, sobald er sich ändert.
      key: ValueKey('steuer $betrag'),
      initialValue: betrag,
      enabled: false,
      decoration: InputDecoration(
        labelText: 'Steuer: Erstattung (+)',
        suffixText: '€',
        helperText: hilfe,
        helperStyle: _hilfeGesperrt,
        helperMaxLines: 4,
      ),
    );
  }

  Future<void> _loeschen() async {
    final jahr = widget.bisher!.jahr;
    final bestaetigt = await loeschenBestaetigen(
      context,
      'Jahr $jahr löschen?',
      'Die Jahreswerte verschwinden aus der Mehrjahresübersicht.',
    );
    if (!bestaetigt || !mounted) return;
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    try {
      await ref.read(jahresabschlussRepositoryProvider).loescheJahr(jahr);
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = 'Das Jahr konnte nicht gelöscht werden. (${fehlerKurz(fehler)})';
      });
      return;
    }
    if (mounted) schliesseDialog(context);
  }

  @override
  Widget build(BuildContext context) {
    final bisher = widget.bisher;
    final neu = bisher == null;
    // Die Jahreszahl eines Abschlusses hängt am Merkwert und an der Archivkopie.
    final abgeschlossen = bisher?.abgeschlossenAm != null;
    // Trägt die gespeicherte Zeile die Summe der Konten, sind beide Werte keine
    // Girokontostände. Was gerade im Feld steht, ändert daran nichts.
    final ausKonten = bisher != null &&
        kontostandStammtAusKonten(
          quelle: bisher.kontostandQuelle,
          kontostand: bisher.kontostandIst,
        );
    const minus = 'Nachzahlung mit Minus';
    // Geschrieben wird mit den Steuerangaben des Jahres im Feld; bis sie da sind,
    // ist „Speichern“ gesperrt.
    final jahr = _jahrAus(_jahr.text);
    final gelesen = jahr == null ? null : ref.watch(archivsteuerProvider(jahr));
    final archivsteuer = gelesen?.value;
    final steuerGesperrt =
        jahr != null && archivsteuer != null && _steuerGesperrt(jahr, archivsteuer.bescheide);
    final jahrMitBescheid = bisher != null &&
        (ref.watch(archivsteuerProvider(bisher.jahr)).value?.bescheide.eingetragen ?? 0) > 0;
    final fehler = _fehler ??
        (gelesen != null && gelesen.hasError
            ? 'Die Steuererklärungen konnten nicht gelesen werden: ${gelesen.error}'
            : null);
    return Dialograhmen(
      titel: neu ? 'Jahr nachtragen' : 'Jahr bearbeiten',
      formular: _formular,
      onSpeichern: _speichert || jahr != null && archivsteuer == null
          ? null
          : () => _speichern(archivsteuer),
      onLoeschen: neu || _speichert ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          TextFormField(
            controller: _jahr,
            autofocus: neu,
            enabled: !abgeschlossen && !jahrMitBescheid,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Jahr',
              helperText: abgeschlossen
                  ? 'Ein abgeschlossenes Jahr behält seine Jahreszahl'
                  : jahrMitBescheid
                      ? 'Für dieses Jahr ist ein Steuerbescheid eingetragen'
                      : null,
              helperStyle: abgeschlossen || jahrMitBescheid ? _hilfeGesperrt : null,
              helperMaxLines: 2,
              // „Für … gibt es schon eine Zeile“ braucht im schmalen Feld zwei Zeilen.
              errorMaxLines: 2,
            ),
            validator: _jahrPruefen,
            // Zu jedem Jahr gehören eigene Bescheide.
            onChanged: (_) => setState(() {}),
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
          if (steuerGesperrt)
            _steuerLautBescheid(jahr, archivsteuer)
          else
            _betragsfeld(
              _steuer,
              'Steuer: Erstattung (+)',
              pflicht: false,
              negativ: true,
              hilfe: _steuerBeschaedigt
                  ? '$_betragUngueltig – trag ihn neu ein'
                  : bisher?.steuerVorlaeufig ?? false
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
            hilfe: ausKonten ? 'Summe der geführten Konten' : 'Girokonto',
          ),
          _betragsfeld(
            _anfangssaldo,
            'Anfangssaldo 01.01.',
            pflicht: false,
            negativ: true,
            hilfe: ausKonten ? null : 'Girokonto',
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _notiz,
            decoration: const InputDecoration(labelText: 'Notiz'),
          ),
        ]),
        if (fehler != null) _kleintext(context, fehler, fehler: true, unten: Mass.abstand20),
      ],
    );
  }
}

/// Dialog „Aus dem Ist neu berechnen“ für die archivierte Zeile [zeile]:
/// Einnahmen und Ausgaben aus Buchungen und Zahlungen, auf Wunsch Vermögen und
/// Schulden aus dem Stand zum 31.12. Fehlt der Kontostand laut Auszug und
/// steht die Summe der Konten zum 31.12. ganz laut Bank fest, kommt er aus ihr
/// und steht als eigene Zeile in der Tabelle. Schließt nach dem Übernehmen mit
/// `true`.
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

  Future<void> _uebernehmen(
    Istjahr ist,
    VermoegensstandZeile? stand,
    Kontostandvorbelegung? kontostand,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _fehler = null);
    try {
      await ref
          .read(jahresabschlussRepositoryProvider)
          .ausIstNeuBerechnenMitKonten(_jahr, ist: ist, stand: stand, kontostand: kontostand);
    } on StateError {
      if (mounted) schliesseDialog(context);
      messenger.showSnackBar(SnackBar(
        content: Text('Das Jahr $_jahr steht nicht mehr in der Mehrjahresübersicht.'),
      ));
      return;
    } catch (fehler) {
      // Die Neuberechnung läuft in einer Transaktion – gescheitert bleibt alles.
      if (mounted) {
        setState(() => _fehler =
            'Das Jahr konnte nicht neu berechnet werden – es wurde nichts geändert. '
            '(${fehlerKurz(fehler)})');
      }
      return;
    }
    if (mounted) schliesseDialog(context, true);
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
    final konten = ref.watch(kontenProvider);
    final abgleiche = ref.watch(kontoabgleicheProvider);
    final vorbelegung = ref.watch(kontostandVorbelegungFuerProvider(_jahr));
    // Auch ein Fehler der Konten steht da – sonst bliebe „Übernehmen“ ohne
    // Erklärung gesperrt.
    final fehler = [ist, staende, konten, abgleiche, vorbelegung]
        .where((q) => q.hasError)
        .firstOrNull
        ?.error;
    if (fehler != null) {
      return _rahmen([
        Padding(
          padding: const EdgeInsets.only(bottom: Mass.abstand20),
          child: Text('Das Ist für $_jahr konnte nicht berechnet werden: $fehler'),
        ),
      ]);
    }
    if (!ist.hasValue || !staende.hasValue) {
      return _rahmen([
        const SizedBox(height: 120, child: Center(child: CircularProgressIndicator())),
      ]);
    }
    // Lädt eine Quelle neu, steht noch ihr alter Wert da – übernommen wird erst
    // der neue. Die Summe der Konten rechnet beim Neuladen mit dem alten Wert
    // weiter; deshalb zählen ihre Quellen selbst.
    final laedtNeu = <AsyncValue<Object?>>[
          ref.watch(buchungenProvider),
          ref.watch(alleZahlungenProvider),
          staende,
          konten,
          abgleiche,
          vorbelegung,
        ].any((q) => q.isLoading || q.hasError) ||
        !vorbelegung.hasValue;
    final neu = ist.requireValue;
    final z = widget.zeile;
    final ende = jahresende(_jahr);
    final stand = staende.requireValue.where((s) => s.monat == ende).firstOrNull;
    final hakenMoeglich = stand != null && z.standZum != ende;
    final mitStand = hakenMoeglich && _standUebernehmen;
    // Ein fehlender Kontostand kommt aus den Konten, wenn ihre Summe ganz laut
    // Bank feststeht – unabhängig vom Haken, denn er stammt nicht aus dem Stand.
    final k = vorbelegung.value;
    final ausKonten = kontostandNachtrag(bisher: z.kontostandIst, vorbelegung: k);

    final bisherQuelle = archivquelleAus(z.quelle)?.bezeichnung;
    final unveraendert = !mitStand &&
        ausKonten == null &&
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
          : () => _uebernehmen(neu, mitStand ? stand : null, k),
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
            if (ausKonten != null) zeile('Kontostand laut Auszug', '–', euro(ausKonten)),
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

/// Die Erwartung von [jahr], sobald sie frisch gelesen ist.
Future<Steuererwartung> _erwartungAbwarten(WidgetRef ref, int jahr) async {
  final fertig = Completer<Steuererwartung>();
  final abo = ref.listenManual(steuererwartungProvider(jahr), (_, neu) {
    if (neu.isLoading || fertig.isCompleted) return;
    neu.hasError
        ? fertig.completeError(neu.error!, neu.stackTrace)
        : fertig.complete(neu.requireValue);
  }, fireImmediately: true);
  try {
    return await fertig.future;
  } finally {
    abo.close();
  }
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

  final repository = ref.read(jahresabschlussRepositoryProvider);
  // Schon während der Rückfrage geladen, wartet danach niemand.
  final wach = ref.listenManual(steuererwartungProvider(j), (_, _) {});
  final bestaetigt = await rueckfrage(
    context,
    titel: 'Abschluss $j zurücknehmen?',
    text: text,
    bestaetigen: 'Zurücknehmen',
    kritisch: true,
  );
  if (!bestaetigt || !context.mounted) {
    wach.close();
    return false;
  }
  try {
    await repository.abschlussZuruecknehmen(steuerErwartung: await _erwartungAbwarten(ref, j));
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
  } finally {
    wach.close();
  }
  messenger.showSnackBar(SnackBar(
    duration: const Duration(seconds: 8),
    content: Text('Abschluss $j zurückgenommen – das Planjahr ist wieder $j.'),
  ));
  return true;
}
