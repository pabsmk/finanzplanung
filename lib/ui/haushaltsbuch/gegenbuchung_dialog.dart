import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart' show nurDatum, tageZwischen;
import '../../core/format.dart';
import '../../data/buchungen_repository.dart'
    show
        buchungskategorieUmbuchung,
        buchungstypAusgabe,
        buchungstypEinnahme,
        buchungstypErstattung,
        buchungstypUmbuchungAbgang,
        buchungstypUmbuchungZugang;
import '../../data/db/datenbank.dart' show Listen;
import '../../data/uebertraege_repository.dart';
import '../../domain/konten/umbuchungspaare.dart';
import '../../domain/kontoimport/kontoimport.dart' show Importziel;
import '../../domain/kontoimport/stichwortkaestchen.dart';
import '../../domain/kontoimport/uebertragswahl.dart';
import '../../domain/kontoimport/zuordnung_konten.dart';
import '../design/tokens.dart';
import '../steuer/steuer_anbieter.dart' show Belegquellen, belegquellenProvider;
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/hinweisband.dart';
import '../widgets/status_chip.dart';
import '../zahlungen/zahlungen_anbieter.dart' show festgehaltenProvider;
import '../zahlungen/zahlungshinweise.dart' show festhaltetext;
import 'buchungshinweise.dart' show Kontoseite, abgleichsaetze;
import 'gegenbuchung_anbieter.dart';
import 'gegenbuchungstexte.dart';
import 'kaestchentexte.dart';
import 'konten_anbieter.dart';
import 'kontoimport_anbieter.dart';
import 'uebertrag_abschnitt.dart' show Kaestchenzeile;
import 'uebertragstexte.dart' show belegVerbindungText, kategorieWaehlenText;

/// Einzug eines Satzes, der bündig mit den Titeln der Wege stehen soll:
/// Optionsfeld (40) und sein Abstand (16).
const _titelEinzug = 40.0 + Mass.abstand16;

/// Wie der Dialog „Gegenbuchung fehlt“ endet; null heißt abgebrochen.
enum Gegenbuchungsergebnis { uebernommen, bearbeiten }

/// Der Dialog an einer Buchung, deren Gegenbuchung auf dem Gegenkonto fehlt:
/// Der Nutzer sagt in einem von bis zu vier Wegen, was mit dem Geld passiert
/// ist, und „Übernehmen“ schreibt diesen Weg in einer Transaktion. Alle
/// Eingaben der Wege kommen aus den Anbietern; der Dialog rechnet keine
/// selbst. Eine Sicherung legt er nicht an – jeder Weg ändert nur wenige
/// Zeilen, und die Buchung lässt sich danach von Hand bearbeiten.
class GegenbuchungFehltDialog extends ConsumerStatefulWidget {
  const GegenbuchungFehltDialog({super.key, required this.buchungId});

  final int buchungId;

  @override
  ConsumerState<GegenbuchungFehltDialog> createState() => _GegenbuchungFehltDialogState();
}

/// Eine gewählte Bewegung unter „verbinden“. Gemerkt wird sie über Art und
/// id, nicht über ihre Stelle in der Liste: Rechnet die Liste mit neuen
/// Werten neu, bleibt die Wahl an derselben Bewegung.
typedef _Bewegungswahl = ({bool zahlung, int id});

class _GegenbuchungFehltDialogState extends ConsumerState<GegenbuchungFehltDialog> {
  final _formular = GlobalKey<FormState>();
  final _datum = DatumController(art: Datumsart.vergangen);

  Gegenbuchungsweg? _weg;

  /// Kästchen „Auch für die … weiteren Buchungen“ unter „anlegen“.
  bool _weitere = false;

  /// „Was war es?“ unter „anlegen“; null, solange offen.
  bool? _sparrate;

  /// Kategorie der Sparrate unter „anlegen“.
  String? _kategorie;

  /// Die gewählte Bewegung unter „verbinden“; null ohne Wahl.
  _Bewegungswahl? _bewegung;

  /// Die Bewegung, die der Dialog beim ersten Aufbau selbst vorgewählt hat;
  /// null, sobald der Nutzer einen Umsatz gewählt hat.
  _Bewegungswahl? _vorwahl;

  /// „Was war es?“ unter „verbinden“; eigener Wert, damit ein Wegwechsel die
  /// Antwort des anderen Wegs nicht mitnimmt.
  bool? _sparrateVerbinden;

  /// Haken des Kästchens unter „verbinden“; null heißt: wie vorgewählt.
  bool? _kaestchen;

  /// Die Felder unter „anlegen“ sind einmal vorbelegt und die Vorwahl unter
  /// „verbinden“ ist einmal gesetzt; danach wählt der Dialog nie neu vor.
  bool _anlegenVorbelegt = false;

  /// Der Satz, wenn das Schreiben gescheitert ist.
  String? _fehler;

  /// „Übernehmen“ schreibt gerade. Der Rahmen sperrt dann seine eigenen
  /// Knöpfe; „Buchung bearbeiten …“ sperrt der Dialog selbst, sonst schlösse er
  /// mitten im Schreiben, und das Schließen nach dem Schreiben träfe den
  /// Buchungsdialog dahinter.
  bool _schreibt = false;

  @override
  void initState() {
    super.initState();
    _datum.addListener(_datumGeaendert);
  }

  @override
  void dispose() {
    _datum.removeListener(_datumGeaendert);
    _datum.dispose();
    super.dispose();
  }

  void _datumGeaendert() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final quelle = ref.watch(gegenbuchungslageProvider);
    final einordnung = ref.watch(einordnungProvider);
    final ausgaben = ref.watch(listenwerteProvider(Listen.kategorienAusgaben));
    final konten = ref.watch(kontenProvider);
    // Nur für den Satz zu einem Steuerbeleg und deshalb nicht bei den Quellen:
    // Laden die Belege oder sind sie nicht lesbar, geht der Dialog trotzdem.
    final belege = ref.watch(belegquellenProvider);
    final quellen = <AsyncValue<Object?>>[quelle, einordnung, ausgaben, konten];
    for (final q in quellen) {
      if (q.hasError) {
        return _hinweisdialog(
            'Die Daten für diesen Dialog konnten nicht geladen werden: ${q.error}');
      }
    }
    if (quellen.any((q) => !q.hasValue)) {
      return const Dialog(
        child: Padding(
          padding: EdgeInsets.all(Mass.abstand32),
          child: Center(heightFactor: 1, child: CircularProgressIndicator()),
        ),
      );
    }
    final g = quelle.requireValue;
    final b = g.buchungen.where((x) => x.id == widget.buchungId).firstOrNull;
    final gegenkonto = b?.gegenkontoId;
    final gk = gegenkonto == null ? null : g.konten[gegenkonto];
    if (b == null || gegenkonto == null || gk == null || !g.fehlend.contains(b.id)) {
      return _hinweisdialog('Für diese Buchung fehlt keine Gegenbuchung mehr.');
    }
    // Neue Werte, solange einer nachlädt, schreibt der Dialog nicht.
    final laedt = quellen.any((q) => q.isLoading);
    return _inhalt(
      g: g,
      b: b,
      gk: gk,
      alle: einordnung.requireValue,
      ausgaben: ausgaben.requireValue,
      belege: belege.isLoading || belege.hasError ? null : belege.value,
      laedt: laedt,
    );
  }

  /// Ein Dialog nur mit einem Satz und „Abbrechen“.
  Widget _hinweisdialog(String satz) {
    final text = Theme.of(context).textTheme;
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 608),
        child: Padding(
          padding: const EdgeInsets.all(Mass.abstand24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Gegenbuchung fehlt',
                  style: text.headlineSmall?.copyWith(color: AppFarben.textPrimaer)),
              const SizedBox(height: Mass.abstand24),
              Text(satz, style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer)),
              const SizedBox(height: Mass.abstand24),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Abbrechen'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _inhalt({
    required Gegenbuchungslage g,
    required Fehlbuchung b,
    required Fehlkonto gk,
    required Map<int, Zuordnung> alle,
    required List<String> ausgaben,
    required Belegquellen? belege,
    required bool laedt,
  }) {
    final text = Theme.of(context).textTheme;
    final klein = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final lage = g.lage;
    final gName = lage.konto(gk.id)!.name;
    final kName = lage.konto(b.kontoId)!.name;
    final zugang = b.vorzeichen > 0;

    final angebot = wege(
      b,
      buchungen: g.buchungen,
      zahlungen: g.zahlungen,
      paare: g.paare,
      konten: g.konten,
      stichtag: lage.stichtag,
      abgeschlosseneJahre: lage.abgeschlosseneJahre,
      stichworte: [
        for (final s in lage.stichworte)
          if (s.ziel == Importziel.haushaltsbuch)
            (gegenkontoId: s.gegenkontoId, kategorie: s.kategorie),
      ],
      ausgaben: lage.ausgaben,
    );
    final bewegungen = angebot.verbindenAngeboten
        ? verbindbareBewegungen(b,
            buchungen: g.buchungen,
            zahlungen: g.zahlungen,
            paare: g.paare,
            abgeschlosseneJahre: lage.abgeschlosseneJahre)
        : const <VerbindbareBewegung>[];

    if (!_anlegenVorbelegt) {
      _anlegenVorbelegt = true;
      // Mitten im Bauen darf das Feld kein neues Bauen auslösen.
      _datum.removeListener(_datumGeaendert);
      _datum.text = datumText(angebot.anlegenDatum);
      _datum.addListener(_datumGeaendert);
      final vorbelegt = angebot.anlegenKategorieVorbelegt;
      if (vorbelegt != null && ausgaben.contains(vorbelegt)) _kategorie = vorbelegt;
      // Steht das Gegenstück schon als Umbuchung ohne Gegenkonto da, verdoppelte
      // „anlegen“ es: Dann sind „verbinden“ und diese Umbuchung vorgewählt.
      final vorwahl = verbindenVorwahl(bewegungen, buchungen: g.buchungen);
      if (vorwahl != null) {
        _weg = Gegenbuchungsweg.verbinden;
        _bewegung = _vorwahl = (zahlung: vorwahl.zahlung, id: vorwahl.id);
      }
    }

    // --- anlegen ---
    final fragt = angebot.anlegenFragtSparrate;
    final nachId = {for (final x in g.buchungen) x.id: x};
    final schliesstag = gk.geschlossenAm;
    // Bei geschlossenem Gegenkonto steht die Gegenbuchung einer späteren
    // Buchung am Schließtag; mehr als 31 Tage davor bildete sie kein Paar.
    final weitere = [
      for (final id in weitereOhneGegenbuchung(
        b,
        fehlend: g.fehlend.toList(),
        buchungen: g.buchungen,
        konten: g.konten,
        sparrate: fragt ? true : null,
      ))
        if (schliesstag == null ||
            tageZwischen(schliesstag, nachId[id]!.datum) <= weitesFensterTage)
          id,
    ];
    final weitereSpaetestens = schliesstag != null &&
            weitere.any((id) => tageZwischen(schliesstag, nachId[id]!.datum) > 0)
        ? schliesstag
        : null;
    final datum = _datum.datum(ref);
    String? datumsfehler(DateTime d) {
      // Der vorbelegte Tag gilt ohne Prüfung.
      if (tageZwischen(angebot.anlegenDatum, d) == 0) return null;
      return datumsfehlerText(
        anlegenDatumsfehler(b, gk, d),
        gegenkonto: gName,
        anfangsstandAm: gk.anfangsstandAm!,
        geschlossenAm: gk.geschlossenAm,
        buchung: b.datum,
      );
    }

    // Fragt der Weg, muss die Wahl stehen, bei „Sparrate“ mit Kategorie.
    final gefragtUndBeantwortet =
        !fragt || _sparrate == false || (_sparrate == true && _kategorie != null);
    final anlegenFrei = gefragtUndBeantwortet &&
        datum != null &&
        datumsfehler(datum) == null;

    // Warnbänder wie im Buchungsdialog: je betroffenem Abgleich des
    // Gegenkontos einer, und zum abgeschlossenen Jahr nur, wenn als Sparrate
    // eine Ausgabe entsteht. Solange die Stände laden oder einen Fehler haben,
    // entfallen nur die Bänder zum Abgleich.
    final neueSeiten = <Kontoseite>[
      if (datum != null && datumsfehler(datum) == null)
        (kontoId: gk.id, datum: datum, betrag: -b.vorzeichen * b.cent / 100),
      if (_weitere)
        for (final id in weitere)
          (
            kontoId: gk.id,
            datum: _hoechstensSchliesstag(nachId[id]!.datum, gk),
            betrag: -nachId[id]!.vorzeichen * nachId[id]!.cent / 100,
          ),
    ];
    final staendeWert = ref.watch(kontostaendeProvider);
    final staende =
        staendeWert.isLoading || staendeWert.hasError || ref.watch(kontostaendeLadenProvider)
            ? null
            : staendeWert.value;
    final festgehalten = ref.watch(festgehaltenProvider);
    final anlegenBaender = [
      if (staende != null)
        ...abgleichsaetze(
            konten: ref.watch(kontenProvider).requireValue,
            staende: staende,
            vorher: const [],
            nachher: neueSeiten),
      if (fragt && _sparrate == true)
        ?festhaltetext(
            daten: [for (final s in neueSeiten) s.datum],
            restschuld: false,
            festgehalten: festgehalten),
    ];

    // --- verbinden ---
    final gewaehlt = _gewaehlteBewegung(bewegungen);
    final n = gewaehlt == null
        ? null
        : (art: gewaehlt.zahlung ? Knotenart.zahlung : Knotenart.buchung, id: gewaehlt.id);
    final verbindung = gewaehlt == null
        ? null
        : verbindungsangebot(b, gewaehlt,
            buchungen: g.buchungen, zahlungen: g.zahlungen, konten: g.konten);
    final fragtVerbinden =
        verbindung != null && verbindung.fragtSparrate && verbindung.sparrateWaehlbar;
    final bereit = n != null && (!fragtVerbinden || _sparrateVerbinden != null);
    final s = fragtVerbinden && _sparrateVerbinden == true;
    final aenderungen =
        bereit ? verbindenWirkung(lage, b.id, n, sparrate: s) : const <Bewegungsaenderung>[];
    final belegtext = belegVerbindungText(aenderungen, belege);
    Kaestchenangebot? kaestchen;
    if (bereit) {
      final ausgabe = n.art == Knotenart.buchung &&
          lage.buchungen.firstWhere((x) => x.id == n.id).typ == buchungstypAusgabe;
      kaestchen = ausgabe && !s
          ? kaestchenUmstellenAbgang(lage, alle, seite: n, gegenkonto: b.kontoId)
          : verbindenKaestchen(lage, alle, b.id, n, sparrate: s);
    }
    final haken = kaestchen == null ? false : (_kaestchen ?? kaestchen.vorgewaehlt);
    // Ohne Änderung an der Bewegung und ohne angehaktes Kästchen schriebe
    // „Übernehmen“ nichts, und das Kennzeichen bliebe trotz „Verbunden.“ stehen.
    final verbindenSchreibt = aenderungen.isNotEmpty || haken;

    final frei = switch (_weg) {
      null => false,
      Gegenbuchungsweg.anlegen => anlegenFrei,
      Gegenbuchungsweg.vorAnfangsstand => true,
      Gegenbuchungsweg.gegenkontoLeeren => true,
      Gegenbuchungsweg.verbinden => bereit && verbindenSchreibt,
    };

    Future<void> uebernehmen() async {
      final repo = ref.read(uebertraegeRepositoryProvider);
      final String meldung;
      setState(() => _schreibt = true);
      try {
        switch (_weg!) {
          case Gegenbuchungsweg.anlegen:
            final alleX = [
              b,
              if (_weitere)
                for (final id in weitere) g.buchungen.firstWhere((x) => x.id == id),
            ];
            final sparrate = fragt && _sparrate == true;
            await repo.gegenbuchungenAnlegen([
              for (final x in alleX)
                _neue(x, gk,
                    datum: x.id == b.id ? datum! : _hoechstensSchliesstag(x.datum, gk),
                    sparrateKategorie: sparrate ? _kategorie : null),
            ]);
            meldung = alleX.length == 1
                ? 'Gegenbuchung angelegt.'
                : '${ganzzahlText(alleX.length)} Gegenbuchungen angelegt.';
          case Gegenbuchungsweg.vorAnfangsstand:
            await repo.gegenbuchungenAnlegen(
                [_neue(b, gk, datum: angebot.vorAnfangsstandDatum!, sparrateKategorie: null)]);
            meldung = 'Gegenbuchung angelegt.';
          case Gegenbuchungsweg.gegenkontoLeeren:
            await repo.gegenkontoLeeren(b.id);
            meldung = 'Gegenkonto entfernt.';
          case Gegenbuchungsweg.verbinden:
            await repo.verbinden(aenderungen,
                kaestchen: [if (kaestchen != null && haken) kaestchen]);
            meldung = 'Verbunden.';
        }
      } catch (fehler) {
        if (mounted) {
          setState(() {
            _fehler = 'Das hat nicht geklappt: $fehler';
            _schreibt = false;
          });
        }
        return;
      }
      if (!mounted) return;
      final boten = ScaffoldMessenger.of(context);
      schliesseDialog(context, Gegenbuchungsergebnis.uebernommen);
      boten.showSnackBar(SnackBar(content: Text(meldung)));
    }

    Widget eingerueckt(List<Widget> kinder) => Padding(
          padding: const EdgeInsets.only(left: Mass.abstand32),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: kinder),
        );

    Widget frage(bool? wert, ValueChanged<bool> onChanged) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: Mass.abstand8),
            Text('Was war es?', style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer)),
            RadioGroup<bool>(
              groupValue: wert,
              onChanged: (v) {
                if (v != null) onChanged(v);
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  RadioListTile<bool>(
                    value: true,
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('Sparrate – bleibt Ausgabe', style: text.bodyMedium),
                  ),
                  RadioListTile<bool>(
                    value: false,
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('Umschichten – zählt nicht als Ausgabe', style: text.bodyMedium),
                  ),
                ],
              ),
            ),
            if (wert == null) Text('Bitte wähle Sparrate oder Umschichten.', style: klein),
          ],
        );

    List<Widget> anlegenInhalt() {
      final gewaehltWirkung = fragt &&
          (_sparrate == false || (_sparrate == true && _kategorie != null));
      return [
        if (fragt) ...[
          frage(_sparrate, (v) => setState(() => _sparrate = v)),
          if (_sparrate == true) ...[
            const SizedBox(height: Mass.abstand8),
            SizedBox(
              width: 280,
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                icon: const Icon(Icons.keyboard_arrow_down, size: 20),
                initialValue: _kategorie,
                hint: const Text('Bitte wählen'),
                decoration: InputDecoration(
                  labelText: 'Kategorie der Sparrate',
                  helperText: _kategorie == null ? kategorieWaehlenText : null,
                  helperStyle: klein,
                ),
                items: [
                  for (final k in ausgaben)
                    if (k != buchungskategorieUmbuchung)
                      DropdownMenuItem(
                        value: k,
                        child: Text(k, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                ],
                onChanged: (k) => setState(() => _kategorie = k),
              ),
            ),
          ],
          if (gewaehltWirkung) ...[
            const SizedBox(height: Mass.abstand8),
            Text(
              anlegenWirkung(
                sparrate: _sparrate!,
                text: b.text,
                gegenkonto: gName,
                kategorie: _kategorie ?? '',
                cent: b.cent,
                konto: kName,
              ),
              style: klein,
            ),
          ],
        ],
        const SizedBox(height: Mass.abstand12),
        SizedBox(
          width: 280,
          // Ein eigenes Formular zeigt den Fehler schon beim Tippen.
          child: Form(
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: DatumFeld(
              controller: _datum,
              bezeichnung: 'Datum auf „$gName“',
              kalenderStart: angebot.anlegenDatum,
              pflicht: true,
              pruefen: datumsfehler,
            ),
          ),
        ),
        if (angebot.anlegenAmSchliesstag) ...[
          const SizedBox(height: Mass.abstand4),
          Text(schliesstagSatz(gegenkonto: gName, datum: angebot.anlegenDatum), style: klein),
        ],
        if (weitere.isNotEmpty && (!fragt || _sparrate != null)) ...[
          const SizedBox(height: Mass.abstand8),
          CheckboxListTile(
            value: _weitere,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            title: Text(
              weitereKaestchen(
                  k: weitere.length,
                  gegenkonto: gName,
                  sparrate: fragt ? _sparrate : null,
                  spaetestens: weitereSpaetestens),
              style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
            ),
            onChanged: (v) => setState(() => _weitere = v ?? false),
          ),
        ],
        for (final satz in anlegenBaender) ...[
          const SizedBox(height: Mass.abstand8),
          Hinweisband(typ: StatusTyp.warnung, text: satz),
        ],
      ];
    }

    List<Widget> verbindenInhalt() {
      final auswahl = gewaehlt == null ? null : bewegungen.indexOf(gewaehlt);
      return [
        const SizedBox(height: Mass.abstand8),
        Text('Welcher Umsatz auf „$gName“ ist es?',
            style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer)),
        RadioGroup<int>(
          groupValue: auswahl,
          onChanged: (i) {
            if (i == null) return;
            final v = bewegungen[i];
            final neu = (zahlung: v.zahlung, id: v.id);
            if (neu == _bewegung) return;
            setState(() {
              _bewegung = neu;
              // Ab hier hat der Nutzer gewählt, nicht mehr der Dialog.
              _vorwahl = null;
              _sparrateVerbinden = null;
              _kaestchen = null;
            });
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, v) in bewegungen.indexed)
                RadioListTile<int>(
                  value: i,
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(_eintrag(lage, v), style: text.bodyMedium),
                ),
            ],
          ),
        ),
        if (gewaehlt == null) Text('Bitte wähle den Umsatz.', style: klein),
        if (fragtVerbinden)
          frage(_sparrateVerbinden, (v) => setState(() {
                _sparrateVerbinden = v;
                _kaestchen = null;
              })),
        if (bereit) ...[
          const SizedBox(height: Mass.abstand8),
          Text(
            verbindenWirkungstext(lage, aenderungen, buchungId: b.id, bewegung: n, sparrate: s),
            style: klein,
          ),
          if (belegtext != null) ...[
            const SizedBox(height: Mass.abstand4),
            Text(belegtext, style: klein),
          ],
          if (kaestchen != null) ...[
            const SizedBox(height: Mass.abstand8),
            Kaestchenzeile(
              titel: kaestchenTitel(lage, kaestchen),
              satz: kaestchenUntertitel(lage, kaestchen, angehakt: haken),
              angehakt: haken,
              onChanged: (v) => setState(() => _kaestchen = v),
            ),
            if (!verbindenSchreibt) Text(ohneHakenText, style: klein),
          ],
        ],
      ];
    }

    Widget weg(Gegenbuchungsweg w, {Widget? untertitel, List<Widget> inhalt = const []}) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RadioListTile<Gegenbuchungsweg>(
              value: w,
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(
                wegTitel(w,
                    gegenkonto: gName,
                    zugang: zugang,
                    vorAnfangsstand: gk.anfangsstandAm),
                style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
              ),
              subtitle: untertitel,
            ),
            if (_weg == w && inhalt.isNotEmpty) eingerueckt(inhalt),
          ],
        );

    // Auch ohne Weg „anlegen“ bleibt seine Stelle: Dort steht dann, warum.
    final angeboten = [
      if (angebot.verbindenAngeboten) Gegenbuchungsweg.verbinden,
      Gegenbuchungsweg.anlegen,
      if (angebot.vorAnfangsstandAngeboten) Gegenbuchungsweg.vorAnfangsstand,
      Gegenbuchungsweg.gegenkontoLeeren,
    ];

    Widget wegMitInhalt(Gegenbuchungsweg w) => switch (w) {
          Gegenbuchungsweg.anlegen when !angebot.anlegenAngeboten => Padding(
              padding: const EdgeInsets.only(left: _titelEinzug),
              child: Text(
                anlegenNachSchliesstagSatz(gegenkonto: gName, geschlossenAm: schliesstag!),
                style: klein,
              ),
            ),
          Gegenbuchungsweg.anlegen => weg(w, inhalt: anlegenInhalt()),
          Gegenbuchungsweg.vorAnfangsstand => weg(
              w,
              untertitel: Text(
                vorAnfangsstandHinweis(
                    gegenkonto: gName, am: gk.anfangsstandAm!, zugang: zugang),
                style: klein,
              ),
              inhalt: [
                const SizedBox(height: Mass.abstand4),
                Text(
                  vorAnfangsstandDatumSatz(
                      gegenkonto: gName, datum: angebot.vorAnfangsstandDatum!),
                  style: klein,
                ),
              ],
            ),
          Gegenbuchungsweg.gegenkontoLeeren => weg(w, inhalt: [
              Text(gegenkontoLeerenSatz(typ: b.typ, kategorie: b.kategorie), style: klein),
            ]),
          Gegenbuchungsweg.verbinden => weg(w, inhalt: verbindenInhalt()),
        };

    final erste = bewegungen.isEmpty ? null : bewegungen.first;
    return Dialograhmen(
      titel: 'Gegenbuchung fehlt',
      formular: _formular,
      breite: 608,
      speichernText: 'Übernehmen',
      onSpeichern: frei && !laedt ? uebernehmen : null,
      kinder: [
        Text(
          gegenbuchungKopfzeile(konto: kName, datum: b.datum, cent: b.cent, text: b.text),
          style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
        ),
        const SizedBox(height: Mass.abstand8),
        Text('Was ist mit dem Geld passiert?',
            style: text.titleSmall?.copyWith(color: AppFarben.textPrimaer)),
        if (erste != null) ...[
          const SizedBox(height: Mass.abstand12),
          Hinweisband(
            typ: StatusTyp.warnung,
            text: vorhandenerUmsatzHinweis(
              gegenkonto: gName,
              cent: _cent(lage, erste),
              datum: _tag(lage, erste),
              zugang: zugang,
            ),
          ),
        ],
        const SizedBox(height: Mass.abstand16),
        RadioGroup<Gegenbuchungsweg>(
          groupValue: _weg,
          onChanged: (w) => setState(() {
            _weg = w;
            _fehler = null;
          }),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, w) in angeboten.indexed) ...[
                if (i > 0) const SizedBox(height: Mass.abstand16),
                wegMitInhalt(w),
              ],
            ],
          ),
        ),
        const SizedBox(height: Mass.abstand20),
        const Divider(height: 1),
        const SizedBox(height: Mass.abstand12),
        Text(
          'Falsches Konto, oder war es gar kein Übertrag? Dann bearbeite die Buchung.',
          style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: _schreibt
                ? null
                : () => Navigator.of(context).pop(Gegenbuchungsergebnis.bearbeiten),
            child: const Text('Buchung bearbeiten …'),
          ),
        ),
        if (_fehler case final fehler?) ...[
          const SizedBox(height: Mass.abstand12),
          Text(fehler, style: text.bodyMedium?.copyWith(color: AppFarben.statusKritisch)),
        ],
        const SizedBox(height: Mass.abstand16),
      ],
    );
  }

  /// Die gewählte Bewegung, soweit sie noch in [bewegungen] steht; bei genau
  /// einer Bewegung ist sie vorgewählt. Ist die Bewegung verschwunden, die der
  /// Dialog selbst vorgewählt hat, wählt er keine andere: Sonst stünden Weg und
  /// Umsatz da, ohne dass der Nutzer einen von beiden gewählt hat.
  VerbindbareBewegung? _gewaehlteBewegung(List<VerbindbareBewegung> bewegungen) {
    final wahl = _bewegung;
    if (wahl != null) {
      for (final v in bewegungen) {
        if (v.zahlung == wahl.zahlung && v.id == wahl.id) return v;
      }
      if (wahl == _vorwahl) return null;
    }
    return bewegungen.length == 1 ? bewegungen.single : null;
  }
}

/// Die Gegenbuchung zu [x] auf dem Gegenkonto [gk] am [datum]: mit
/// [sparrateKategorie] eine Ausgabe dieser Kategorie, sonst eine Umbuchung in
/// Gegenrichtung.
NeueGegenbuchung _neue(Fehlbuchung x, Fehlkonto gk,
        {required DateTime datum, required String? sparrateKategorie}) =>
    (
      kontoId: gk.id,
      gegenkontoId: x.kontoId,
      datum: nurDatum(datum),
      beschreibung: x.text,
      betrag: x.cent / 100,
      typ: sparrateKategorie != null
          ? buchungstypAusgabe
          : x.vorzeichen < 0
              ? buchungstypUmbuchungZugang
              : buchungstypUmbuchungAbgang,
      kategorie: sparrateKategorie ?? buchungskategorieUmbuchung,
    );

/// [datum], bei einem geschlossenen Konto höchstens dessen Schließtag.
DateTime _hoechstensSchliesstag(DateTime datum, Fehlkonto gk) {
  final schliesstag = gk.geschlossenAm;
  return schliesstag != null && tageZwischen(schliesstag, datum) > 0 ? schliesstag : datum;
}

int _cent(Uebertragslage lage, VerbindbareBewegung v) => v.zahlung
    ? lage.zahlungen.firstWhere((p) => p.id == v.id).cent
    : lage.buchungen.firstWhere((n) => n.id == v.id).cent;

DateTime _tag(Uebertragslage lage, VerbindbareBewegung v) => v.zahlung
    ? lage.zahlungen.firstWhere((p) => p.id == v.id).datum
    : lage.buchungen.firstWhere((n) => n.id == v.id).datum;

/// Der Eintrag einer Bewegung in der Liste unter „verbinden“; die Art nennt
/// bei Ausgabe, Einnahme und Erstattung die Kategorie, bei einer Zahlung den
/// Vertrag.
String _eintrag(Uebertragslage lage, VerbindbareBewegung v) {
  if (v.zahlung) {
    final p = lage.zahlungen.firstWhere((x) => x.id == v.id);
    return bewegungseintrag(
      konto: lage.konto(p.kontoId)!.name,
      datum: p.datum,
      cent: p.cent,
      text: p.text,
      art: 'Zahlung ${p.vertrag}',
    );
  }
  final n = lage.buchungen.firstWhere((x) => x.id == v.id);
  final art = switch (n.typ) {
    buchungstypAusgabe || buchungstypEinnahme || buchungstypErstattung => '${n.typ} ${n.kategorie}',
    _ => n.typ,
  };
  return bewegungseintrag(
    konto: lage.konto(n.kontoId)!.name,
    datum: n.datum,
    cent: n.cent,
    text: n.text,
    art: art,
  );
}
