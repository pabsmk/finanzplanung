import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
import '../../domain/haushaltsbuch/istsummen.dart';
import '../../domain/konten/konten.dart';
import '../../domain/konten/umbuchungspaare.dart' show Fehlbuchung;
import '../../domain/kontoimport/zuordnung_konten.dart' show gegenseitenfenster;
import '../../domain/steuer/steuerbelege.dart' show Steuerbeleg;
import '../design/tokens.dart';
import '../shell/modulkuerzel.dart';
import '../steuer/beleg_aus_zahlung.dart' show Belegkennzeichen;
import '../steuer/steuer_anbieter.dart' show belegquellenProvider;
import '../widgets/datentabelle.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kontofilter.dart';
import '../widgets/listenausgabe.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import '../widgets/zeitraumwahl.dart';
import 'buchung_dialog.dart';
import 'buchungsausgabe.dart';
import 'buchungshinweise.dart';
import 'gegenbuchung_anbieter.dart';
import 'gegenbuchung_dialog.dart';
import 'gegenbuchungstexte.dart';
import 'haushaltsbuch_anbieter.dart';
import 'konten_anbieter.dart';
import 'konten_ansicht.dart';
import 'kontoimport_ansicht.dart';
import 'uebertraege_dialog.dart';

enum _Typfilter {
  alle('Alle'),
  einnahmen('Einnahmen'),
  ausgaben('Ausgaben'),
  umbuchungen('Umbuchungen');

  const _Typfilter(this.bezeichnung);
  final String bezeichnung;

  /// „Ausgaben“ zeigt alles, was in der Kennzahl „Ausgaben“ zählt – auch
  /// Erstattungen und unbekannte Typen –, „Umbuchungen“ beide Richtungen.
  bool passt(BuchungZeile b) {
    final w = buchungswirkung(b.typ);
    return switch (this) {
      _Typfilter.alle => true,
      _Typfilter.einnahmen => w == Buchungswirkung.einnahme,
      _Typfilter.ausgaben => w.zaehltInAusgaben,
      _Typfilter.umbuchungen => w == Buchungswirkung.neutral,
    };
  }
}

/// Was das Modul zeigt: die Buchungen oder eine seiner Unteransichten.
enum _Ansicht { liste, kontoimport, konten }

/// Modul Haushaltsbuch nach dem gleichnamigen Figma-Screen: Ist-Buchungen
/// eines Monats oder Jahres mit Summen, Filter, Suche, Anlegen und Bearbeiten.
/// Der Button „Kontoimport“ wechselt in die Ansicht zum Einlesen einer CSV,
/// der Button „Konten“ in die Verwaltung der Konten.
class HaushaltsbuchScreen extends ConsumerStatefulWidget {
  const HaushaltsbuchScreen({super.key, this.mitKontoimport = false, this.mitKonten = false});

  /// Öffnet das Modul gleich in der Ansicht „Kontoimport“ – für den Hinweis
  /// auf dem Dashboard.
  final bool mitKontoimport;

  /// Öffnet das Modul gleich in der Ansicht „Konten“ – für die Einstellungen.
  final bool mitKonten;

  @override
  ConsumerState<HaushaltsbuchScreen> createState() => _HaushaltsbuchScreenState();
}

class _HaushaltsbuchScreenState extends ConsumerState<HaushaltsbuchScreen> {
  final _suche = TextEditingController();
  final _suchfokus = FocusNode();

  /// Erster Tag des angezeigten Monats; im Jahresmodus zählt nur das Jahr.
  late DateTime _monat = monatsanfang(ref.read(stichtagProvider));
  bool _ganzesJahr = false;

  /// Ob der Nutzer in einen Zeitraum ohne den heutigen Tag geblättert hat.
  /// Sonst folgt nur die Ansicht nicht dem Tageswechsel – eine neue Buchung
  /// soll trotzdem den heutigen Tag vorschlagen.
  bool _geblaettert = false;
  _Typfilter _typ = _Typfilter.alle;

  /// Das im Kontofilter gewählte Konto; `null` für „Alle Konten“. Es bleibt
  /// gemerkt, auch wenn das Konto gerade fehlt – was gilt, sagt [_wirksam].
  int? _kontofilter;

  /// Ob das Menü des Kontofilters offen ist; Strg+N wartet dann.
  bool _menueOffen = false;
  late _Ansicht _ansicht = widget.mitKontoimport
      ? _Ansicht.kontoimport
      : widget.mitKonten
          ? _Ansicht.konten
          : _Ansicht.liste;

  @override
  void dispose() {
    _suche.dispose();
    _suchfokus.dispose();
    super.dispose();
  }

  void _zurSuche() {
    _suchfokus.requestFocus();
    _suche.selection = TextSelection(baseOffset: 0, extentOffset: _suche.text.length);
  }

  bool _imZeitraum(DateTime datum) =>
      _ganzesJahr ? datum.year == _monat.year : imMonat(datum, _monat);

  /// Blättert einen Monat bzw. im Jahresmodus ein Jahr weiter oder zurück.
  /// Wer zurück in den Zeitraum mit dem heutigen Tag blättert, hat nichts
  /// Abweichendes mehr gewählt: Der Datumsvorschlag folgt dann wieder dem
  /// Tageswechsel.
  void _blaettern(int richtung) => setState(() {
        _monat = edate(_monat, richtung * (_ganzesJahr ? 12 : 1));
        _geblaettert = !_imZeitraum(ref.read(stichtagProvider));
      });

  /// Der Kontofilter, der gilt: mit geladener Kontenliste geprüft, solange sie
  /// lädt der gemerkte Wert, ist sie nicht lesbar „Alle Konten“.
  int? _wirksam(AsyncValue<List<KontoZeile>> konten) {
    if (konten.hasError) return null;
    if (konten.isLoading || !konten.hasValue) return _kontofilter;
    return wirksamerKontofilter(konten.requireValue, _kontofilter);
  }

  /// Das gefilterte Konto, soweit die Kontenliste es kennt.
  KontoZeile? _gefiltertesKonto(AsyncValue<List<KontoZeile>> konten) {
    final id = _wirksam(konten);
    if (id == null) return null;
    for (final k in konten.value ?? const <KontoZeile>[]) {
      if (k.id == id) return k;
    }
    return null;
  }

  void _neu() {
    if (!_menueOffen) _oeffnen();
  }

  Future<void> _oeffnen([BuchungZeile? buchung]) async {
    final stichtag = ref.read(stichtagProvider);
    // Eine neue Buchung beginnt auf dem gefilterten Konto, sofern es offen ist;
    // sonst wählt der Dialog das Hauptkonto.
    final gefiltert = buchung == null ? _gefiltertesKonto(ref.read(kontenProvider)) : null;
    final datum = await showDialog<DateTime>(
      context: context,
      builder: (_) => BuchungDialog(
        bisher: buchung,
        // Der heutige Tag – nur wer bewusst in einen anderen Monat geblättert
        // hat, bekommt den Ersten des gezeigten Monats.
        vorgabeDatum: !_geblaettert || _imZeitraum(stichtag) ? stichtag : _monat,
        vorgabeKonto: gefiltert != null && gefiltert.geschlossenAm == null ? gefiltert.id : null,
      ),
    );
    // Steht die Buchung außerhalb des gezeigten Zeitraums – etwa mit einem
    // getippten Jahr –, sähe man sie sonst still verschwinden.
    if (datum == null || _imZeitraum(datum) || !mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Die Buchung steht im ${monatLang(datum)}.')));
  }

  /// Öffnet „Gegenbuchung fehlt“ an [buchung]. Will der Nutzer die Buchung
  /// selbst bearbeiten, folgt gleich ihr Buchungsdialog; ob danach noch etwas
  /// fehlt, zeigt das Kennzeichen von selbst.
  Future<void> _gegenbuchungFehlt(BuchungZeile buchung) async {
    final ergebnis = await showDialog<Gegenbuchungsergebnis>(
      context: context,
      builder: (_) => GegenbuchungFehltDialog(buchungId: buchung.id),
    );
    if (ergebnis == Gegenbuchungsergebnis.bearbeiten && mounted) await _oeffnen(buchung);
  }

  /// „Als CSV speichern“ und „Kopieren“ geben genau die Buchungen [sichtbar]
  /// heraus. [konten] ist mit nur einem Konto null; [auswahl] sagt, ob die Liste
  /// weniger zeigt, als im Zeitraum steht.
  Widget _ausgabe(
    List<BuchungZeile> sichtbar, {
    required List<KontoZeile>? konten,
    required int? bestand,
    required bool auswahl,
  }) {
    final anzahl = sichtbar.length;
    final welche = anzahl == 1
        ? 'Die eine angezeigte Buchung'
        : 'Die ${ganzzahlText(anzahl)} angezeigten Buchungen';
    const keine = 'Keine Buchung zum Speichern oder Kopieren.';
    return Listenausgabe(
      tabelle: anzahl == 0
          ? null
          : () => buchungstabelle(
                sichtbar,
                konten: konten == null ? null : {for (final k in konten) k.id: k},
                bestandskonto: bestand,
              ),
      dateiname: buchungsdateiname(
        jahr: _monat.year,
        monat: _ganzesJahr ? null : _monat.month,
        auswahl: auswahl,
      ),
      dialogtitel: 'Buchungen speichern',
      was: (eine: 'Buchung', mehrere: 'Buchungen'),
      csvTooltip:
          anzahl == 0 ? keine : '$welche. $_ohneZahlungen Die Datei ist nicht verschlüsselt.',
      kopierenTooltip: anzahl == 0 ? keine : '$welche in die Zwischenablage. $_ohneZahlungen',
    );
  }

  @override
  Widget build(BuildContext context) {
    switch (_ansicht) {
      case _Ansicht.kontoimport:
        return KontoimportAnsicht(onZurueck: () => setState(() => _ansicht = _Ansicht.liste));
      case _Ansicht.konten:
        return KontenAnsicht(onZurueck: () => setState(() => _ansicht = _Ansicht.liste));
      case _Ansicht.liste:
        break;
    }
    return ref.watch(buchungenProvider).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (fehler, _) =>
              Center(child: Text('Buchungen konnten nicht geladen werden: $fehler')),
          data: _inhalt,
        );
  }

  Widget _inhalt(List<BuchungZeile> alle) {
    final kontenWert = ref.watch(kontenProvider);
    final mehrere = ref.watch(mehrereKontenProvider);
    final bestand = ref.watch(bestandskontoProvider).value?.id;
    final konten = kontenWert.value ?? const <KontoZeile>[];
    // Mit einem Konto fehlt keine Gegenbuchung; die Lage der Überträge wird
    // dann gar nicht erst gelesen. Lädt sie oder hat sie einen Fehler, steht
    // die Liste ohne Kennzeichen da.
    final gegenbuchung = mehrere ? ref.watch(gegenbuchungslageProvider).value : null;
    // Ebenso ohne Kennzeichen, solange die Steuerbelege laden oder nicht
    // lesbar sind.
    final belegwert = ref.watch(belegquellenProvider);
    final belege = belegwert.isLoading || belegwert.hasError
        ? const <int, Steuerbeleg>{}
        : belegwert.value?.belegZuBuchung ?? const <int, Steuerbeleg>{};
    final filter = _wirksam(kontenWert);
    final gefiltert = _gefiltertesKonto(kontenWert);
    // Der Kontofilter wirkt vor allem anderen: auf Summen und Tabelle.
    bool aufKonto(BuchungZeile b) => filter == null || _kontoDerBuchung(b, bestand) == filter;
    final imZeitraum = [for (final b in alle) if (_imZeitraum(b.datum) && aufKonto(b)) b];
    // Erstattungen mindern die Ausgaben, Umbuchungen zählen nicht.
    final summe = istSumme([for (final b in imZeitraum) ?istbuchung(b)]);
    final suchtext = _suche.text.trim().toLowerCase();
    final sichtbar = [
      for (final b in imZeitraum)
        if (_typ.passt(b) &&
            (suchtext.isEmpty ||
                b.beschreibung.toLowerCase().contains(suchtext) ||
                b.kategorie.toLowerCase().contains(suchtext)))
          b,
    ];
    final zeitraum = _ganzesJahr ? '${_monat.year}' : monatLang(_monat);
    // Offene Überträge gelten für alle Konten und Monate, unabhängig von
    // Filter und Suche; beim Laden und bei einem Fehler steht kein Band.
    final offen = ref.watch(offeneUebertraegeProvider).value?.eintraege ?? 0;
    final uebertraege = [
      if (offen >= 1) ...[
        Hinweisband(
          typ: StatusTyp.warnung,
          text: uebertraegeOffenBand(offen),
          aktion: 'Überträge prüfen',
          onAktion: () => zeigeUebertraegePruefen(context),
        ),
        const SizedBox(height: Mass.abstand24),
      ],
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Modulkuerzel(
            onNeu: _neu,
            // Ohne Buchungen gibt es kein Suchfeld.
            onSuchen: alle.isEmpty ? null : _zurSuche,
            child: Modulkopf(
              titel: 'Haushaltsbuch',
              // Neben drei Knöpfen wäre der Untertitel in kleinen Fenstern
              // abgeschnitten.
              untertitelEigeneZeile: true,
              untertitel: [
                zeitraum,
                if (gefiltert != null) '${gefiltert.name} ohne Umbuchungen',
                'Einnahmen ${euro(summe.einnahmen)}',
                'Ausgaben ${euro(summe.ausgaben)}',
                'Saldo ${euro(summe.saldo)}',
              ].join(' · '),
              aktionen: [
                OutlinedButton.icon(
                  onPressed: () => setState(() => _ansicht = _Ansicht.konten),
                  icon: const Icon(Icons.account_balance_outlined, size: 20),
                  label: const Text('Konten'),
                ),
                OutlinedButton.icon(
                  onPressed: () => setState(() => _ansicht = _Ansicht.kontoimport),
                  icon: const Icon(Icons.file_upload_outlined, size: 20),
                  label: const Text('Kontoimport'),
                ),
                FilledButton.icon(
                  onPressed: _oeffnen,
                  icon: const Icon(Icons.add, size: 20),
                  label: const Text('Neue Buchung'),
                ),
              ],
            ),
          ),
          const SizedBox(height: Mass.abstand24),
          if (alle.isEmpty) ...[
            ...uebertraege,
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: Leerzustand(
                  icon: Icons.list_alt_outlined,
                  titel: 'Noch keine Buchungen',
                  erklaerung: 'Trage ein, was tatsächlich auf dem Konto passiert ist – Gehalt, '
                      'Einkäufe, Miete. Zahlungen auf Verträge und Kredite erfasst du in deren '
                      'Modulen.',
                  aktion: 'Neue Buchung',
                  onAktion: _oeffnen,
                ),
              ),
            ),
          ] else ...[
            Wrap(
              spacing: Mass.abstand8,
              runSpacing: Mass.abstand8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Zeitraumwahl(
                  text: zeitraum,
                  onZurueck: () => _blaettern(-1),
                  onWeiter: () => _blaettern(1),
                ),
                AuswahlChip(
                  text: 'Ganzes Jahr',
                  ausgewaehlt: _ganzesJahr,
                  onTap: () => setState(() => _ganzesJahr = !_ganzesJahr),
                ),
                const SizedBox(width: Mass.abstand8),
                for (final t in _Typfilter.values)
                  AuswahlChip(
                    text: t.bezeichnung,
                    ausgewaehlt: t == _typ,
                    onTap: () => setState(() => _typ = t),
                  ),
                const SizedBox(width: Mass.abstand8),
                if (mehrere && !kontenWert.isLoading && !kontenWert.hasError) ...[
                  Kontofilter(
                    konten: konten,
                    gewaehlt: filter,
                    onGewaehlt: (id) => setState(() => _kontofilter = id),
                    onOffen: (offen) => _menueOffen = offen,
                  ),
                  const SizedBox(width: Mass.abstand8),
                ],
                Suchfeld(
                  controller: _suche,
                  focusNode: _suchfokus,
                  hinweis: 'Buchung oder Kategorie suchen',
                  onChanged: (_) => setState(() {}),
                ),
                _ausgabe(
                  sichtbar,
                  konten: mehrere ? konten : null,
                  bestand: bestand,
                  auswahl: _typ != _Typfilter.alle || filter != null || suchtext.isNotEmpty,
                ),
              ],
            ),
            const SizedBox(height: Mass.abstand24),
            ...uebertraege,
            Expanded(
              child: _Buchungstabelle(
                buchungen: sichtbar,
                onTap: _oeffnen,
                onKennzeichen: _gegenbuchungFehlt,
                mitKonten: mehrere,
                konten: konten,
                bestand: bestand,
                gegenbuchung: gegenbuchung,
                belege: belege,
                // Ein Konto, auf dem noch gar nichts steht, sagt das statt
                // nur vom Zeitraum zu sprechen.
                leerText: gefiltert != null && !alle.any(aufKonto)
                    ? 'Auf „${gefiltert.name}“ gibt es noch keine Buchungen.'
                    : 'Keine Buchungen in diesem Zeitraum.',
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Das Ende der Tooltips an „Als CSV speichern“ und „Kopieren“: Wer die Liste
/// für seine Ausgaben hält, soll wissen, was ihr fehlt.
const _ohneZahlungen = 'Zahlungen auf Verträge und Kredite sind nicht dabei.';

/// Das Konto, auf dem eine Buchung steht: ohne eigenes Konto das Konto aus
/// der Umstellung; gibt es das nicht, steht sie auf keinem.
int? _kontoDerBuchung(BuchungZeile b, int? bestand) =>
    bestand == null ? b.kontoId : kontoVon(b.kontoId, bestand);

/// Die zweite Zeile unter der Kategorie: ein kurzes Kennzeichen mit Erklärung.
typedef _Kennzeichen = ({String text, Color farbe, String tooltip});

/// Das Kennzeichen einer Buchung: „Gegenbuchung fehlt“, wenn [fehlt] sie
/// nennt, sonst „umgestellt“ an einer Buchung, die früher einen anderen Typ
/// hatte. Das fehlende Gegenstück wiegt schwerer; dass sie umgestellt wurde,
/// zeigt weiter der Buchungsdialog.
_Kennzeichen? _kennzeichen(BuchungZeile b, Gegenbuchungslage? lage, Fehlbuchung? fehlt) {
  final gegenkonto = fehlt?.gegenkontoId;
  if (lage != null && fehlt != null && gegenkonto != null) {
    return (
      text: 'Gegenbuchung fehlt',
      farbe: AppFarben.statusWarnung,
      tooltip: gegenbuchungTooltip(
        gegenkonto: lage.lage.konto(gegenkonto)!.name,
        cent: fehlt.cent,
        fenster: gegenseitenfenster(lage.lage, fehlt.kontoId, gegenkonto),
        datum: fehlt.datum,
        zugang: fehlt.vorzeichen > 0,
      ),
    );
  }
  final vorherTyp = b.vorherTyp;
  if (vorherTyp == null) return null;
  return (
    text: 'umgestellt',
    farbe: AppFarben.textSekundaer,
    tooltip: umgestelltTooltip(vorherTyp: vorherTyp, vorherKategorie: b.vorherKategorie),
  );
}

/// Tabelle nach dem Figma-Baustein „Tabelle/Buchungszeile“; ab zwei Konten
/// mit der Spalte „Konto“.
class _Buchungstabelle extends StatelessWidget {
  const _Buchungstabelle({
    required this.buchungen,
    required this.onTap,
    required this.onKennzeichen,
    required this.mitKonten,
    required this.konten,
    required this.bestand,
    required this.gegenbuchung,
    required this.belege,
    required this.leerText,
  });

  final List<BuchungZeile> buchungen;
  final ValueChanged<BuchungZeile> onTap;

  /// Klick auf „Gegenbuchung fehlt“.
  final ValueChanged<BuchungZeile> onKennzeichen;
  final bool mitKonten;
  final List<KontoZeile> konten;

  /// Das Konto aus der Umstellung, falls es eines gibt.
  final int? bestand;

  /// Die Lage zu „Gegenbuchung fehlt“; null mit einem Konto, beim Laden und
  /// bei einem Fehler.
  final Gegenbuchungslage? gegenbuchung;

  /// Der Steuerbeleg je Nummer einer Buchung; leer, solange sie laden oder
  /// nicht lesbar sind.
  final Map<int, Steuerbeleg> belege;
  final String leerText;

  String _kontoname(BuchungZeile b) {
    final id = _kontoDerBuchung(b, bestand);
    if (id == null) return '–';
    for (final k in konten) {
      if (k.id == id) return k.name;
    }
    return 'unbekanntes Konto';
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final primaer = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final klein = text.bodySmall;
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final gedaempft = text.labelLarge?.copyWith(color: AppFarben.textSekundaer);

    // Ohne zweite Zeile bleibt die Zelle ein einzelner Text wie bisher.
    Widget zelle(Widget oben, Widget? unten) => unten == null
        ? oben
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [oben, unten],
          );

    final g = gegenbuchung;
    final fehlend = <int, Fehlbuchung>{
      if (g != null)
        for (final f in g.buchungen)
          if (g.fehlend.contains(f.id)) f.id: f,
    };

    Widget kategorie(BuchungZeile b) {
      final kennzeichen = _kennzeichen(b, g, fehlend[b.id]);
      final fehlt = fehlend.containsKey(b.id);
      final unten = kennzeichen == null
          ? null
          : Tooltip(
              message: kennzeichen.tooltip,
              // Nur der lange Satz zur fehlenden Gegenbuchung bricht um; der
              // Tooltip „umgestellt“ bleibt, wie er war.
              constraints: fehlt ? const BoxConstraints(maxWidth: 420) : null,
              child: Text(
                kennzeichen.text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: klein?.copyWith(color: kennzeichen.farbe),
              ),
            );
      return zelle(
        Text(b.kategorie, maxLines: 1, overflow: TextOverflow.ellipsis, style: sekundaer),
        // Der Klick auf das fehlende Gegenstück öffnet dessen Dialog, nicht
        // den Buchungsdialog der Zeile.
        unten != null && fehlt
            ? GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onKennzeichen(b),
                child: MouseRegion(cursor: SystemMouseCursors.click, child: unten),
              )
            : unten,
      );
    }

    Widget konto(BuchungZeile b) {
      final gegenseite =
          gegenkontozeile(typ: b.typ, gegenkontoId: b.gegenkontoId, konten: konten);
      return zelle(
        Text(_kontoname(b), maxLines: 1, overflow: TextOverflow.ellipsis, style: primaer),
        gegenseite == null
            ? null
            : Text(
                gegenseite,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: klein?.copyWith(color: AppFarben.textSekundaer),
              ),
      );
    }

    return Datentabelle(
      // Ab zwei Konten ist die Kontozelle zweizeilig.
      zeilenhoehe: mitKonten ? 56 : 48,
      mindestbreite: mitKonten ? 960 : 880,
      leerText: leerText,
      spalten: mitKonten
          ? const [
              Tabellenspalte('Datum', breite: 92),
              Tabellenspalte('Beschreibung'),
              Tabellenspalte('Konto', breite: 150),
              Tabellenspalte('Kategorie', breite: 180),
              Tabellenspalte('Typ', breite: 160),
              Tabellenspalte('Betrag', breite: 120, rechts: true),
            ]
          : const [
              Tabellenspalte('Datum', breite: 92),
              Tabellenspalte('Beschreibung'),
              Tabellenspalte('Kategorie', breite: 220),
              Tabellenspalte('Typ', breite: 160),
              Tabellenspalte('Betrag', breite: 120, rechts: true),
            ],
      zeilen: buchungen.length,
      onTap: (i) => onTap(buchungen[i]),
      zellen: (context, i) {
        final b = buchungen[i];
        final wirkung = buchungswirkung(b.typ);
        final chiptyp = switch (wirkung) {
          Buchungswirkung.einnahme => StatusTyp.positiv,
          Buchungswirkung.ausgabe || Buchungswirkung.neutral => StatusTyp.neutral,
          Buchungswirkung.erstattung => StatusTyp.info,
          Buchungswirkung.unbekannt => StatusTyp.warnung,
        };
        // Derselbe Betrag geht in die Datei. Eine Umbuchung zählt nirgends,
        // deshalb ist nur ihr Betrag gedämpft.
        final betrag = Text(
          euro(angezeigterBetrag(b)),
          style: wirkung == Buchungswirkung.neutral ? gedaempft : betont,
        );
        final beleg = belege[b.id];
        return [
          Text(datumText(b.datum), style: sekundaer),
          zelle(
            Text(b.beschreibung, maxLines: 1, overflow: TextOverflow.ellipsis, style: betont),
            beleg == null ? null : Belegkennzeichen(beleg),
          ),
          if (mitKonten) konto(b),
          kategorie(b),
          StatusChip(typ: chiptyp, text: b.typ),
          betrag,
        ];
      },
    );
  }
}
