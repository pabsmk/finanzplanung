import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/nebenkosten/quote.dart';
import '../../domain/zaehler/ablesart.dart';
import '../../domain/zaehler/ablesepruefung.dart';
import '../../domain/zaehler/jahresrechnung.dart';
import '../../domain/zaehler/zaehler.dart';
import '../design/tokens.dart';
import '../termine/titelhinweis.dart';
import '../widgets/datum_feld.dart';
import '../widgets/infozeichen.dart';
import 'wohnungen_anbieter.dart';

/// Pfeil der Auswahlfelder.
const auswahlpfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Menge mit Einheit, z. B. `46.585 kWh`; [ganz] rundet auf ganze Einheiten.
/// Unendlich und „keine Zahl“ erscheinen als „–“ ohne Einheit.
String mengeText(double wert, String einheit, {bool ganz = false}) => !wert.isFinite
    ? '–'
    : '${zahlKurz(ganz ? wert.roundToDouble() : wert)}${einheit.isEmpty ? '' : ' $einheit'}';

/// Betrag in den Zählerbereichen; Unendlich und „keine Zahl“ als „–“. Mit
/// [vorzeichen] steht vor einem positiven ein Plus.
String betragText(double wert, {bool vorzeichen = false}) => !wert.isFinite
    ? '–'
    : vorzeichen
        ? euroMitVorzeichen(wert)
        : euro(wert);

/// So klein ist ein Ergebnis kein Guthaben und keine Nachzahlung mehr.
bool istAusgeglichen(double ergebnis) => ergebnis.abs() < 0.005;

/// „Guthaben 45,00 €“, „Nachzahlung 11,00 €“ oder „ausgeglichen“.
String ergebnisText(double ergebnis) => !ergebnis.isFinite
    ? '–'
    : istAusgeglichen(ergebnis)
        ? 'ausgeglichen'
        : ergebnis < 0
            ? 'Nachzahlung ${euro(-ergebnis)}'
            : 'Guthaben ${euro(ergebnis)}';

/// Ein Zeitraum in einem Fließtext, der nicht am Strich umbricht.
String zeitraumText(DateTime von, DateTime bis) =>
    '${datumText(von)}\u00A0–\u2060\u00A0${datumText(bis)}';

/// Menge pro Tag mit Einheit. Unter 0,1 mit zwei geltenden Ziffern
/// (`0,034 m³`, `0,0071 kWh`), sonst wie [mengeText] – ein sehr kleiner Schnitt
/// stünde dort als „0“, und „ein Vielfaches von 0“ läse sich wie ein
/// Rechenfehler.
String mengeProTagText(double wert, String einheit) {
  if (wert == 0 || wert.abs() >= 0.1 || !wert.isFinite) return mengeText(wert, einheit);
  // Mehr als 15 Stellen trägt ein double nicht; kleinere Reste stammen aus
  // dem Runden beim Rechnen. Das Format scheitert außerdem an sehr vielen
  // Stellen.
  final stellen = math.min(1 - (math.log(wert.abs()) / math.ln10).floor(), 15);
  final zahl = NumberFormat('#,##0.${'#' * stellen}', 'de_DE').format(wert);
  return '$zahl${einheit.isEmpty ? '' : ' $einheit'}';
}

/// Prüft ein Zahlenfeld: lesbar, nicht zu groß und nicht negativ; leer nur ohne
/// [pflicht].
String? zahlPruefen(String? text, {bool pflicht = true}) {
  if (!pflicht && (text ?? '').trim().isEmpty) return null;
  if (zahlZuGross(text)) return zahlZuGrossText;
  final zahl = zahlAusText(text ?? '');
  if (zahl == null) return 'Bitte eine Zahl angeben';
  return zahl < 0 ? 'Der Wert darf nicht negativ sein' : null;
}

/// Zahl für ein Eingabefeld; `null` bleibt leer.
String zahlFuerFeld(double? wert) => wert == null ? '' : zahlGenau(wert);

/// Controller eines Zahlenfelds, der den genauen Wert behält, solange niemand
/// etwas ändert: Das Feld zeigt höchstens sechs Nachkommastellen, und wer nur
/// eine Notiz ändert, soll keinen gerundeten Stand speichern.
class Wertcontroller extends TextEditingController {
  Wertcontroller([double? wert])
      : _wert = wert,
        _anzeige = zahlFuerFeld(wert),
        super(text: zahlFuerFeld(wert));

  double? _wert;
  String _anzeige;

  /// Ob noch dasteht, was zuletzt gesetzt wurde.
  bool get unveraendert => text == _anzeige;

  /// Der Wert im Feld; `null`, wenn es leer oder unlesbar ist.
  double? get wert => unveraendert ? _wert : zahlAusText(text);

  set wert(double? neu) {
    _wert = neu;
    _anzeige = zahlFuerFeld(neu);
    text = _anzeige;
  }
}

/// Rechtstext am Stand eines Zählers.
const standhinweisText = 'Ohne Zählerstand zum Stichtag verteilt oder schätzt die App den '
    'Verbrauch rechnerisch; dein Versorger kann andere Erfahrungswerte verwenden.';

/// Eingabefeld für eine Zahl. Mit [info] steht hinter der Bezeichnung ein
/// Infozeichen; das Feld beginnt dann [DatumFeld.infoUeberstand] über seinem
/// Rahmen, wie ein Datumsfeld auch.
class Zahlenfeld extends StatelessWidget {
  const Zahlenfeld({
    super.key,
    required this.controller,
    required this.bezeichnung,
    this.einheit,
    this.pflicht = false,
    this.autofocus = false,
    this.hilfe,
    this.info,
    this.platzhalter,
    this.gesperrt = false,
    this.pruefen,
  });

  final TextEditingController controller;
  final String bezeichnung;
  final String? einheit;
  final bool pflicht;
  final bool autofocus;

  /// Erklärung unter dem Feld.
  final String? hilfe;

  /// Text eines Infozeichens hinter der Bezeichnung.
  final String? info;

  /// Steht im leeren Feld; die Bezeichnung steht dann immer oben.
  final String? platzhalter;
  final bool gesperrt;

  /// Prüfung, die statt [pflicht] und der üblichen gilt.
  final String? Function(String text)? pruefen;

  @override
  Widget build(BuildContext context) {
    final info = this.info;
    return info == null ? _feld(null) : _MitInfozeichen(info: info, feld: _feld);
  }

  /// Das Feld; [platz] hält in der Bezeichnung die Stelle des Infozeichens frei.
  Widget _feld(Widget? platz) => TextFormField(
        controller: controller,
        autofocus: autofocus,
        enabled: !gesperrt,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: platz == null ? bezeichnung : null,
          label: platz == null
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(bezeichnung, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    platz,
                  ],
                ),
          floatingLabelBehavior:
              platz == null && platzhalter == null ? null : FloatingLabelBehavior.always,
          hintText: platzhalter,
          suffixText: (einheit ?? '').isEmpty ? null : einheit,
          helperText: hilfe,
          helperMaxLines: 3,
          errorMaxLines: 3,
        ),
        validator: (t) => switch (pruefen) {
          null => zahlPruefen(t, pflicht: pflicht),
          final pruefen => pruefen((t ?? '').trim()),
        },
      );
}

/// Legt ein Infozeichen über die Stelle, die das Feld in seiner Bezeichnung
/// frei hält: Außerhalb seines Rahmens nimmt das Feld selbst keine Klicks an.
class _MitInfozeichen extends StatefulWidget {
  const _MitInfozeichen({required this.info, required this.feld});

  final String info;
  final Widget Function(Widget platz) feld;

  @override
  State<_MitInfozeichen> createState() => _MitInfozeichenState();
}

class _MitInfozeichenState extends State<_MitInfozeichen> {
  final _stelle = LayerLink();

  /// Die Bezeichnung über dem Feld ist auf drei Viertel verkleinert; so groß muss
  /// dort sein, was am Ende seine eigene Größe hat.
  static const double _angelegt = Infozeichen.flaeche / 0.75;

  /// Die Tabulatortaste geht erst ins Feld, dann auf das Zeichen.
  @override
  Widget build(BuildContext context) => FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.only(top: DatumFeld.infoUeberstand),
              child: FocusTraversalOrder(
                order: const NumericFocusOrder(1),
                child: widget.feld(CompositedTransformTarget(
                  link: _stelle,
                  child: const SizedBox.square(dimension: _angelegt),
                )),
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              child: CompositedTransformFollower(
                link: _stelle,
                showWhenUnlinked: false,
                child: SizedBox.square(
                  dimension: _angelegt,
                  child: FocusTraversalOrder(
                    order: const NumericFocusOrder(2),
                    child: FittedBox(child: Infozeichen(widget.info)),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
}

/// Eine Reihe aus zwei Feldern, deren rechtes ein Infozeichen trägt; das linke
/// rückt so weit ein, dass beide Rahmen auf einer Höhe stehen. Die Reihe davor
/// lässt um [DatumFeld.infoUeberstand] weniger Abstand.
List<Widget> mitInfoRechts(Widget links, Widget rechts) => [
      Padding(padding: const EdgeInsets.only(top: DatumFeld.infoUeberstand), child: links),
      rechts,
    ];

/// Auswahl eines Zählers oder Vorrats.
class Zaehlerauswahl extends StatelessWidget {
  const Zaehlerauswahl({
    super.key,
    required this.zaehler,
    required this.gewaehlt,
    required this.onChanged,
    this.bezeichnung = 'Zähler',
    this.wohnungsnamen = const {},
  });

  final List<ZaehlerZeile> zaehler;
  final int gewaehlt;

  /// `null`: Die Auswahl steht fest, etwa beim Bearbeiten.
  final ValueChanged<int>? onChanged;
  final String bezeichnung;

  /// Je Zähler der Name seiner Wohnung; leer bei nur einer.
  final Map<int, String> wohnungsnamen;

  /// „Strom · Ferienhaus“, außer der Name nennt die Wohnung schon.
  String _text(ZaehlerZeile z) => switch (wohnungsnamen[z.id]) {
        final wohnung? when !z.name.contains(wohnung) => '${z.name} · $wohnung',
        _ => z.name,
      };

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<int>(
        isExpanded: true,
        icon: auswahlpfeil,
        initialValue: gewaehlt,
        decoration: InputDecoration(labelText: bezeichnung),
        items: [
          for (final z in zaehler)
            DropdownMenuItem(
              value: z.id,
              child: Titelhinweis(
                titel: _text(z),
                stil: Theme.of(context).textTheme.titleMedium,
                child: Text(_text(z), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
        ],
        onChanged: onChanged == null ? null : (id) => id == null ? null : onChanged!(id),
      );
}

/// Je Zähler der Name seiner Wohnung; leer bei nur einer Wohnung oder solange
/// sich die Wohnungen nicht lesen lassen.
Map<int, String> wohnungsnamenVon(Wohnungswahl? wahl, Iterable<ZaehlerZeile> zaehler) => {
      if (wahl != null && wahl.mehrere)
        for (final z in zaehler) z.id: ?wahl.nameFuer(z.objektId),
    };

/// Was sich neu eintragen lässt, dazu beim Bearbeiten der Zähler [eigener],
/// auch wenn er abgeschlossen ist.
List<T> waehlbar<T>(Iterable<T> alle, ZaehlerZeile Function(T) zeile, {int? eigener}) => [
      for (final z in alle)
        if (zeile(z).abgeschlossenAm == null || zeile(z).id == eigener) z,
    ];

/// Schalter „Mit unserem Anteil rechnen (½)“, auf Wunsch mit einer Erklärung.
class Anteilsschalter extends StatelessWidget {
  const Anteilsschalter({
    super.key,
    required this.quote,
    required this.wert,
    required this.onChanged,
    this.hilfe,
  });

  final double quote;
  final bool wert;
  final ValueChanged<bool> onChanged;
  final String? hilfe;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: Mass.abstand20),
      child: MergeSemantics(
        child: InkWell(
          canRequestFocus: false,
          onTap: () => onChanged(!wert),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 24,
                child: FittedBox(child: Switch(value: wert, onChanged: onChanged)),
              ),
              const SizedBox(width: Mass.abstand12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Mit unserem Anteil rechnen (${quotentext(quote)})',
                        style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
                      ),
                      if (hilfe case final hilfe?)
                        Text(
                          hilfe,
                          style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Kleiner erklärender Text unter den Feldern eines Dialogs, z. B. eine
/// Zusammenfassung der Eingaben.
class Dialogfusstext extends StatelessWidget {
  const Dialogfusstext(this.text, {super.key, this.unten = Mass.abstand20});

  final String text;

  /// Abstand zu dem, was folgt; 4 zwischen zwei solchen Texten.
  final double unten;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: unten),
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer),
        ),
      );
}

/// Die vorige Ablesung als Hilfetext unter dem Stand, z. B.
/// „davor: 46.585 kWh am 01.12.2026“; `null` ohne vorige.
String? davorText(Rohablesung? vorige, ZaehlerZeile zaehler) {
  if (vorige == null) return null;
  final wechsel = vorige.neuerStand != null;
  return 'davor: ${mengeText(vorige.neuerStand ?? vorige.stand, zaehler.einheit)} '
      'am ${datumText(vorige.datum)}${wechsel ? ' (neuer Zähler)' : ''}';
}

/// Verbrauch seit der vorigen Ablesung, z. B. „Seit dem 01.12.2026: 15 kWh in
/// 2 Tagen, 7,5 kWh pro Tag.“; leer ohne vorige oder bei sinkendem Stand.
String verbrauchText(Ablesepruefung p, ZaehlerZeile zaehler) {
  final vorige = p.vorige;
  final verbrauch = p.verbrauch;
  final tage = p.tage;
  final proTag = p.proTag;
  if (vorige == null || verbrauch == null || tage == null || proTag == null || verbrauch < 0) {
    return '';
  }
  final e = zaehler.einheit;
  final bisher = p.bisherProTag;
  return 'Seit dem ${datumText(vorige.datum)}: ${mengeText(verbrauch, e)} in $tage '
      '${tage == 1 ? 'Tag' : 'Tagen'}, ${mengeProTagText(proTag, e)} pro Tag.'
      '${bisher == null ? '' : ' Bisher im Schnitt ${mengeProTagText(bisher, e)} pro Tag.'}';
}

/// Je Hinweis der [p] ein Absatz für die Rückfrage vor dem Speichern.
List<String> ablesehinweisTexte(Ablesepruefung p, ZaehlerZeile zaehler) {
  final e = zaehler.einheit;
  final vorige = p.vorige;
  final naechste = p.naechste;
  return [
    for (final h in Ablesehinweis.values)
      if (p.hinweise.contains(h))
        switch (h) {
          Ablesehinweis.zukunft => 'Das Datum liegt in der Zukunft.',
          Ablesehinweis.gesunken when zaehler.istVorrat =>
            'Es ist mehr da als am ${datumText(vorige!.datum)} '
                '(${mengeText(vorige.stand, e)}), ohne dass dazwischen so viel geliefert wurde. '
                'Fehlt eine Lieferung?',
          Ablesehinweis.gesunken =>
            'Der Stand liegt unter dem vom ${datumText(vorige!.datum)} '
                '(${mengeText(vorige.neuerStand ?? vorige.stand, e)}). Wurde der Zähler '
                'getauscht, erfasse zuerst die Ablesung vom Tag des Wechsels.',
          Ablesehinweis.ueberNachfolger when zaehler.istVorrat =>
            'Am ${datumText(naechste!.datum)} (${mengeText(naechste.stand, e)}) ist mehr da, '
                'als nach diesem Bestand und den Lieferungen möglich ist.',
          Ablesehinweis.ueberNachfolger =>
            'Die nächste Ablesung vom ${datumText(naechste!.datum)} '
                '(${mengeText(naechste.stand, e)}) liegt unter diesem Stand.',
          Ablesehinweis.vervielfacht =>
            '${mengeProTagText(p.proTag!, e)} pro Tag seit dem ${datumText(vorige!.datum)} – rund '
                '${zahlKurz((p.proTag! / p.bisherProTag!).roundToDouble())}-mal so viel wie '
                'bisher (${mengeProTagText(p.bisherProTag!, e)} pro Tag).',
        },
  ];
}

/// Mehrere [Dialogfusstext]e untereinander; leere entfallen.
class Dialogfusstexte extends StatelessWidget {
  const Dialogfusstexte(this.texte, {super.key});

  final List<String> texte;

  @override
  Widget build(BuildContext context) {
    final gezeigt = [for (final t in texte) if (t.isNotEmpty) t];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, t) in gezeigt.indexed)
          Dialogfusstext(t, unten: i < gezeigt.length - 1 ? Mass.abstand4 : Mass.abstand20),
      ],
    );
  }
}

/// Tooltip am Chip „Rechnung erwartet“ oder „Abrechnung fehlt“: der Tag und,
/// was er bedeutet.
String jahresrechnungHinweis(Jahresrechnungslage lage) {
  final fehlt = lage.stufe == Jahresrechnungsstufe.fehlt;
  return '${fehlt ? 'erwartet bis' : 'bis'} ${datumText(lage.erwartetBis)}\n\n'
      '${lage.gesetzlich ? _rechnungsfrist : _rechnungserinnerung}';
}

const _rechnungsfrist = 'Bis zu diesem Tag soll dir der Versorger die Rechnung zur Verfügung '
    'stellen. Rechnerisch ermittelt, ohne Gewähr.';

const _rechnungserinnerung = 'Das ist eine Erinnerung der App, keine gesetzliche Frist. Sie kommt '
    '90 Tage nach dem Ende des Abrechnungsjahres.';

/// Die Notizspalte einer Ablesung, z. B. „Zählerwechsel · neu ab 5 kWh ·
/// geschätzt · Notiz“; leer ohne alles. Steht die Ablesart schon als Notiz da,
/// kommt sie nicht noch einmal.
String ablesungsnotiz(ZaehlerstandZeile zeile, String einheit) {
  final art = Ablesart.aus(zeile.ablesart)?.kurz ?? '';
  final notiz = zeile.notiz.trim();
  return [
    if (zeile.neuerStand case final neu?) 'Zählerwechsel · neu ab ${mengeText(neu, einheit)}',
    if (art.isNotEmpty && art != notiz) art,
    if (notiz.isNotEmpty) notiz,
  ].join(' · ');
}

/// Fehler an einem Tag nach dem letzten des Zählers; `null`, solange er läuft
/// oder der Tag nicht danach liegt.
String? tagesgrenzeText(ZaehlerZeile zaehler, DateTime tag) => switch (zaehler.abgeschlossenAm) {
      final letzter? when tag.isAfter(letzter) =>
        'Höchstens der ${datumText(letzter)}, der letzte Tag',
      _ => null,
    };

/// Fehler zu einem Namen, den [traeger] schon trägt. Ab zwei Wohnungen nennt er
/// dessen Wohnung; gehört [traeger] zu einer anderen als [wohnungId], folgt mit
/// [mitVorschlag] ein freier Name.
String nameVergebenText(
  String name, {
  required ZaehlerZeile? traeger,
  required Iterable<String> vergebene,
  required Wohnungswahl? wahl,
  required int? wohnungId,
  bool mitVorschlag = true,
}) {
  const vergeben = 'Diesen Namen gibt es schon';
  if (traeger == null) return vergeben;
  final zusaetze = [
    ?wahl?.nameFuer(traeger.objektId),
    if (traeger.abgeschlossenAm != null) 'abgeschlossen',
  ];
  final text = zusaetze.isEmpty ? vergeben : '$vergeben (${zusaetze.join(', ')})';
  final wohnung = wahl?.nameFuer(wohnungId);
  if (!mitVorschlag || wohnung == null || traeger.objektId == wohnungId) return text;
  return '$text. Vorschlag: ${freierName(name, wohnung, vergebene)}';
}

/// „Strom – Ferienhaus“, sonst mit der nächsten freien Zahl dahinter. Endet
/// [name] schon auf die [wohnung], wird sie nicht noch einmal angehängt.
String freierName(String name, String wohnung, Iterable<String> vergebene) {
  final belegt = {name, ...vergebene};
  final zusatz = ' – $wohnung';
  final treffer = RegExp('^(.*${RegExp.escape(zusatz)})(?: (\\d+))?\$').firstMatch(name);
  final basis = treffer?.group(1) ?? '$name$zusatz';
  if (treffer == null && !belegt.contains(basis)) return basis;
  var zahl = (int.tryParse(treffer?.group(2) ?? '') ?? 1) + 1;
  while (belegt.contains('$basis $zahl')) {
    zahl++;
  }
  return '$basis $zahl';
}
