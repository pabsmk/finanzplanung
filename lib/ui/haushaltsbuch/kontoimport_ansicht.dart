import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart' show ImportlaufZeile, KontoZeile, StichwortZeile;
import '../../data/kontoimport_repository.dart' show ImportzeileFehlt;
import '../../data/kredite_repository.dart';
import '../../data/vertraege_repository.dart';
import '../../data/zahlungsziel.dart';
import '../../domain/konten/konten.dart' show gegenkontoKeines;
import '../../domain/kontoimport/kontoauszug.dart';
import '../../domain/kontoimport/kontoimport.dart';
import '../../domain/kontoimport/uebertragswahl.dart' show gegenkontoBeimUebernehmen;
import '../../domain/kontoimport/wiedererkennung.dart' show verlaufUebernommen;
import '../../domain/kontoimport/zuordnung_konten.dart'
    show Halt, Uebertragslage, anzeigetext, statuszeile, stichwortumbuchungNachKeinemGegenkonto;
import '../design/tokens.dart';
import '../widgets/datentabelle.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/kontofilter.dart';
import '../widgets/modulkopf.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import '../widgets/tabellenkopf.dart';
import '../widgets/zweizeilig.dart';
import 'buchungshinweise.dart' show Kontoseite, abgleichtextUebernahme;
import 'dateiwahl.dart';
import 'importbuchung_dialog.dart';
import 'importregel.dart';
import 'konten_anbieter.dart';
import 'kontoauszug_dialog.dart';
import 'kontoimport_anbieter.dart';
import 'stichwort_dialog.dart';
import 'uebertraege_dialog.dart' show zeigeUebertraegePruefen;
import 'uebertragslage_anbieter.dart';
import 'uebertragstexte.dart';

String _anzahl(int n, String einzahl, String mehrzahl) => n == 1 ? '1 $einzahl' : '$n $mehrzahl';

String _buchungen(int n) => _anzahl(n, 'Buchung', 'Buchungen');

/// Ob ein Wert geladen ist: ein Wert, kein Laden, kein Fehler.
bool _geladen(AsyncValue<Object?> wert) => wert.hasValue && !wert.isLoading && !wert.hasError;

/// Der Status einer eingelesenen Buchung, wie ihn der Status-Chip zeigt.
(StatusTyp, String) importstatus(ImportierteBuchung b) {
  if (b.zuordnungFehlt) return (StatusTyp.warnung, 'Zuordnung fehlt');
  return switch (b.regel.status) {
    Importstatus.bereitsErfasst => (StatusTyp.neutral, 'bereits erfasst'),
    Importstatus.kategorieFehlt => (StatusTyp.warnung, 'Kategorie fehlt'),
    Importstatus.neuHaushaltsbuch || Importstatus.neuZahlungen => (StatusTyp.info, 'neu'),
  };
}

/// Wohin eine Zahlung gebucht wird – die zweite Zeile der Spalte „Ziel“.
String _zuordnungKurz(Zahlungszuordnung z) => switch (z.zahlungsart) {
      zahlungsartVertrag => 'Vertrag „${z.name}“',
      zahlungsartSondertilgung => 'Sondertilgung „${z.name}“',
      _ => 'Kredit „${z.name}“',
    };

/// Der Satz über der Importliste. Als Übertrag zurückgehaltene Zeilen nennt er
/// nicht – sie nennt das Band dazu. Bliebe nur „Alle … bereits erfasst“, es
/// warten aber zurückgehaltene Zeilen oder solche mit gleichem Umsatz auf
/// einem anderen Konto, fehlt der Satz (null): Dann sagen deren Bänder, was zu
/// tun ist. „Alle neuen Buchungen … können übernommen werden“ steht nur, wenn
/// „N übernehmen“ auch etwas zu buchen hat – neue Zeilen mit gleichem Umsatz
/// auf einem anderen Konto übergeht es.
(StatusTyp, String)? _hinweis(Kontoimportuebersicht u) {
  final offen = u.zeilen.where((z) => !z.zurueckgehalten);
  final ohneKategorie = [
    for (final z in offen)
      if (z.regel.status == Importstatus.kategorieFehlt) z,
  ];
  if (ohneKategorie.length == 1) {
    final text = ohneKategorie.single.pruefung.umsatz.text;
    return (
      StatusTyp.warnung,
      'Eine Buchung hat noch keine Kategorie${text.isEmpty ? '' : ': $text'}.',
    );
  }
  if (ohneKategorie.isNotEmpty) {
    return (StatusTyp.warnung, '${ohneKategorie.length} Buchungen haben noch keine Kategorie.');
  }
  final ohneZuordnung = [
    for (final z in offen)
      if (z.zuordnungFehlt) z,
  ];
  if (ohneZuordnung.length == 1) {
    final text = ohneZuordnung.single.pruefung.umsatz.text;
    return (
      StatusTyp.warnung,
      'Bei einer Zahlung fehlt noch der Vertrag oder Kredit${text.isEmpty ? '' : ': $text'}.',
    );
  }
  if (ohneZuordnung.isNotEmpty) {
    return (
      StatusTyp.warnung,
      'Bei ${ohneZuordnung.length} Zahlungen fehlt noch der Vertrag oder Kredit.',
    );
  }
  if (u.neu > 0 && u.uebernehmbar.isNotEmpty) {
    return (
      StatusTyp.positiv,
      'Alle neuen Buchungen sind zugeordnet und können übernommen werden.',
    );
  }
  if (u.zeilen.any((z) => z.zurueckgehalten || z.uebertrag?.halt == Halt.gleicherUmsatz)) {
    return null;
  }
  return (
    StatusTyp.neutral,
    'Alle eingelesenen Buchungen sind bereits erfasst – es gibt nichts zu übernehmen.',
  );
}

/// Kontoimport im Haushaltsbuch (Figma: „Haushaltsbuch · Kontoimport“): CSV
/// der Bank einlesen, per Stichwort zuordnen und ins Haushaltsbuch oder zu
/// den Zahlungen übernehmen.
class KontoimportAnsicht extends ConsumerStatefulWidget {
  const KontoimportAnsicht({super.key, required this.onZurueck});

  /// Zurück zur Liste der Buchungen.
  final VoidCallback onZurueck;

  @override
  ConsumerState<KontoimportAnsicht> createState() => _KontoimportAnsichtState();
}

class _KontoimportAnsichtState extends ConsumerState<KontoimportAnsicht> {
  bool _beschaeftigt = false;

  void _melde(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _fehler(String titel, String text) => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(titel),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Schließen'),
            ),
          ],
        ),
      );

  /// Lässt eine CSV-Datei wählen und zeigt, was darin erkannt wurde.
  Future<void> _dateiWaehlen() async {
    final Datei? datei;
    try {
      datei = await ref.read(dateiwahlProvider)();
    } on Exception catch (fehler) {
      if (mounted) await _fehler('Datei nicht lesbar', 'Die Datei ließ sich nicht öffnen: $fehler');
      return;
    }
    if (datei == null || !mounted) return;

    final Kontoauszug auszug;
    try {
      auszug = Kontoauszug.lesen(textAusBytes(datei.bytes));
    } on FormatException catch (fehler) {
      await _fehler('Kein Kontoauszug erkannt', '„${datei.name}“: ${fehler.message}');
      return;
    }
    if (!mounted) return;
    final dateiname = datei.name;
    final ergebnis = await showDialog<Einleseergebnis>(
      context: context,
      builder: (_) => KontoauszugDialog(dateiname: dateiname, auszug: auszug),
    );
    if (ergebnis == null || !mounted) return;
    _melde('${_anzahl(ergebnis.anzahl, 'Umsatz', 'Umsätze')} eingelesen.');
    // Erst die Meldung, dann der Filter: Er springt nur, wenn er auf ein
    // anderes Konto zeigt – unter „Alle Konten“ stehen die neuen Zeilen schon.
    final wirksam = _wirksamerFilter();
    if (wirksam != null && wirksam != ergebnis.kontoId) {
      ref.read(kontoimportFilterProvider.notifier).waehle(ergebnis.kontoId);
    }
  }

  /// Der Filter, der gilt: Nur mit geladener Kontenliste fällt ein Konto,
  /// das es nicht mehr gibt, auf „Alle Konten“ zurück.
  int? _wirksamerFilter() {
    final gewaehlt = ref.read(kontoimportFilterProvider);
    final konten = ref.read(kontenProvider);
    if (!konten.hasValue || konten.isLoading || konten.hasError) return gewaehlt;
    return wirksamerKontofilter(konten.requireValue, gewaehlt);
  }

  /// Die Kontostände für den Satz zum Abgleich an einer Meldung; `null`,
  /// solange sie laden oder nicht lesbar sind – dann entfällt der Satz.
  Map<int, Kontostandinfo>? _staende() {
    final staende = ref.read(kontostaendeProvider);
    if (!staende.hasValue || staende.isLoading || staende.hasError) return null;
    return staende.requireValue;
  }

  /// Der Satz zu übernommenen Zeilen im abgestimmten Zeitraum ihres Kontos,
  /// mit einem Leerzeichen davor; leer ohne Satz.
  static String _abgleichsatz(List<ImportierteBuchung> zeilen, Map<int, Kontostandinfo>? staende) {
    if (staende == null) return '';
    final satz = abgleichtextUebernahme(
      uebernommen: <Kontoseite>[
        for (final z in zeilen)
          if (z.konto case final konto?)
            (kontoId: konto.id, datum: z.zeile.buchungstag, betrag: z.zeile.betrag),
      ],
      staende: staende,
    );
    return satz == null ? '' : ' $satz';
  }

  /// Schreibt alles, was zugeordnet ist, ins Haushaltsbuch und zu den Zahlungen.
  Future<void> _uebernehmen(Kontoimportuebersicht u) async {
    // Ein zweiter Klick kann den Button treffen, bevor er sich sperrt – und
    // meldete sonst, die eben übernommenen Zeilen fehlten.
    if (_beschaeftigt) return;
    final zeilen = u.uebernehmbar;
    final zahlungen = zeilen.where((z) => z.regel.status == Importstatus.neuZahlungen).length;
    final buchungen = zeilen.length - zahlungen;
    // Die Stände vor dem Übernehmen: Danach zählen die Zeilen schon mit.
    final staende = _staende();
    setState(() => _beschaeftigt = true);
    String? fehler;
    try {
      final repo = ref.read(kontoimportRepositoryProvider);
      final uebernahmen = [for (final z in zeilen) z.uebernahme];
      final verarbeitetAm = ref.read(stichtagProvider);
      if (ref.read(mehrereKontenProvider)) {
        // Eine schon gebuchte andere Seite eines stimmigen Paars bekommt dabei
        // das Konto der Zeile als Gegenkonto.
        final lage = ref.read(uebertragslageProvider).value;
        await repo.uebernehmenMitGegenkonten(
          uebernahmen,
          [
            if (lage != null)
              for (final z in zeilen)
                if (z.uebertrag case final uebertrag?) ?gegenkontoBeimUebernehmen(lage, uebertrag),
          ],
          verarbeitetAm: verarbeitetAm,
        );
      } else {
        await repo.uebernehmen(uebernahmen, verarbeitetAm: verarbeitetAm);
      }
    } on ZahlungszielFehlt catch (ohneZiel) {
      // Der Vertrag oder Kredit ist verschwunden, seit die Liste ihn zugeordnet hat.
      fehler = '$ohneZiel Es wurde nichts übernommen. Ordne die Buchung neu zu.';
    } on ImportzeileFehlt {
      // Eine Zeile ist schon übernommen oder entfernt; die Liste zeigt gleich
      // wieder, was noch offen ist.
      fehler = 'Eine der Buchungen steht nicht mehr in der Importliste. Es wurde nichts '
          'übernommen – sieh dir die Liste noch einmal an.';
    } finally {
      if (mounted) setState(() => _beschaeftigt = false);
    }
    if (!mounted) return;
    if (fehler != null) {
      await _fehler('Übernahme nicht möglich', fehler);
      return;
    }
    _melde('${[
      if (buchungen > 0) '${_buchungen(buchungen)} ins Haushaltsbuch übernommen',
      if (zahlungen > 0) '${_anzahl(zahlungen, 'Zahlung', 'Zahlungen')} gebucht',
    ].join(' und ')}.${_abgleichsatz(zeilen, staende)}');
  }

  /// Leert die Importliste; mit [konto] nur die Zeilen dieses Kontos.
  Future<void> _listeLeeren(int anzahl, KontoZeile? konto) async {
    if (_beschaeftigt) return;
    final von = konto == null ? '' : ' von „${konto.name}“';
    final text = anzahl == 1
        ? 'Die eingelesene Buchung$von wird aus der Importliste entfernt. Haushaltsbuch und '
            'Zahlungen bleiben unverändert. Liest du die Datei noch einmal ein, kommt sie wieder.'
        : 'Alle ${konto == null ? '$anzahl' : ganzzahlText(anzahl)} eingelesenen Buchungen$von '
            'werden aus der Importliste entfernt. Haushaltsbuch und Zahlungen bleiben '
            'unverändert. Liest du die Datei noch einmal ein, kommen sie wieder.';
    final bestaetigt = await rueckfrage(
      context,
      titel: 'Importliste leeren?',
      text: text,
      bestaetigen: 'Leeren',
      kritisch: true,
    );
    if (!bestaetigt || !mounted) return;
    setState(() => _beschaeftigt = true);
    try {
      await ref.read(kontoimportRepositoryProvider).listeLeeren(kontoId: konto?.id);
    } finally {
      if (mounted) setState(() => _beschaeftigt = false);
    }
  }

  /// Merkt sich die bereits erfassten unter den [angezeigt]en Zeilen als
  /// erledigt, jede mit ihrem ersten freien Zwilling.
  Future<void> _alsErledigtMerken(List<ImportierteBuchung> angezeigt) async {
    if (_beschaeftigt) return;
    final zeilen = erledigungen(angezeigt);
    if (zeilen.isEmpty) return;
    final wer = zeilen.length == 1
        ? 'Die bereits erfasste Buchung wird'
        : '${ganzzahlText(zeilen.length)} bereits erfasste Buchungen werden';
    final bestaetigt = await rueckfrage(
      context,
      titel: 'Als erledigt merken?',
      text: '$wer aus der Importliste genommen und beim nächsten Einlesen übersprungen. '
          'Haushaltsbuch und Zahlungen bleiben unverändert.',
      bestaetigen: 'Als erledigt merken',
    );
    if (!bestaetigt || !mounted) return;
    setState(() => _beschaeftigt = true);
    int? gemerkt;
    try {
      gemerkt = await ref
          .read(kontoimportRepositoryProvider)
          .alsErledigtMerken(zeilen, verarbeitetAm: ref.read(stichtagProvider));
    } on ImportzeileFehlt {
      // Eine Zeile ist inzwischen übernommen oder entfernt; gemerkt ist nichts.
    } finally {
      if (mounted) setState(() => _beschaeftigt = false);
    }
    if (!mounted) return;
    _melde(switch (gemerkt) {
      null => 'Eine der Buchungen steht nicht mehr in der Importliste. Es wurde nichts '
          'gemerkt – sieh dir die Liste noch einmal an.',
      1 => '1 Buchung als erledigt gemerkt.',
      final n => '${ganzzahlText(n)} Buchungen als erledigt gemerkt.',
    });
  }

  /// Nimmt den Einlesevorgang [lauf] nach einer Rückfrage zurück. [offen]
  /// sind alle offenen Zeilen, [laeufe] alle Einlesevorgänge, [konten] alle
  /// Konten – jeweils ohne Filter.
  Future<void> _zuruecknehmen(
    ImportlaufZeile lauf, {
    required List<ImportierteBuchung> offen,
    required List<ImportlaufZeile> laeufe,
    required List<KontoZeile> konten,
  }) async {
    if (_beschaeftigt) return;
    final n = offen.where((z) => z.zeile.importlaufId == lauf.id).length;
    final m = (ref.read(gueltigerVerlaufProvider).value ?? const [])
        .where((e) => e.importlaufId == lauf.id && e.status == verlaufUebernommen)
        .length;
    final konto = konten.where((k) => k.id == lauf.kontoId).firstOrNull;
    final name = konto?.name ?? kontoAnzeigeZuId(lauf.kontoId, konten);
    final spaetere = [
      for (final l in laeufe)
        if (l.kontoId == lauf.kontoId &&
            l.id > lauf.id &&
            !l.von.isAfter(lauf.bis) &&
            !l.bis.isBefore(lauf.von))
          l,
    ]..sort((a, b) => a.id.compareTo(b.id));
    final absaetze = [
      if (n == 1) 'Eine offene Buchung dieses Einlesevorgangs wird aus der Importliste genommen.',
      if (n > 1)
        '${ganzzahlText(n)} offene Buchungen dieses Einlesevorgangs werden aus der Importliste '
            'genommen.',
      if (m == 1)
        'Eine schon übernommene bleibt auf „$name“ – ändere dort ihr Konto oder lösche sie.',
      if (m > 1)
        '${ganzzahlText(m)} schon übernommene bleiben auf „$name“ – ändere dort ihr Konto oder '
            'lösche sie.',
      for (final l in spaetere)
        'Der Einlesevorgang vom ${datumText(l.eingelesenAm)} überschneidet sich – lies danach '
            '${l.dateiname.isEmpty ? 'seine Datei' : 'die Datei „${l.dateiname}“'} '
            'noch einmal ein.',
    ];
    final bestaetigt = await rueckfrage(
      context,
      titel: 'Einlesevorgang zurücknehmen?',
      text: absaetze.isEmpty
          ? 'Der Einlesevorgang wird gelöscht. Haushaltsbuch und Zahlungen bleiben unverändert.'
          : absaetze.join('\n\n'),
      bestaetigen: 'Zurücknehmen',
    );
    if (!bestaetigt || !mounted) return;
    setState(() => _beschaeftigt = true);
    try {
      await ref.read(kontoimportRepositoryProvider).laufZuruecknehmen(lauf.id);
    } finally {
      if (mounted) setState(() => _beschaeftigt = false);
    }
    if (mounted) _melde('Einlesevorgang zurückgenommen.');
  }

  void _oeffne(Widget dialog) => showDialog<void>(context: context, builder: (_) => dialog);

  /// Öffnet den Dialog einer eingelesenen Buchung. Er schließt nur dann mit
  /// einem Ergebnis, wenn er die Zeile gebucht oder als erledigt gemerkt hat;
  /// nach „Kein Übertrag“, nach dem Umhängen auf einen gleichen Umsatz und
  /// nach „Speichern“ schließt er ohne – dann meldet die Ansicht nichts.
  Future<void> _oeffneBuchung(ImportierteBuchung b, Kontoimportuebersicht u) async {
    // Die Stände beim Öffnen: „Trotzdem übernehmen“ ändert sie gleich.
    final staende = _staende();
    final ergebnis = await showDialog<Importdialogergebnis>(
      context: context,
      builder: (_) => ImportbuchungDialog(
        buchung: b,
        ziele: u.ziele,
        einnahmen: u.einnahmen,
        ausgaben: u.ausgaben,
      ),
    );
    if (ergebnis == null || !mounted) return;
    if (ergebnis.erledigt) {
      _melde('1 Buchung als erledigt gemerkt.');
      return;
    }
    final gebucht = ergebnis.ziel == Importziel.zahlungen
        ? '1 Zahlung gebucht'
        : '1 Buchung ins Haushaltsbuch übernommen';
    final stichwort = ergebnis.stichwortFehlt;
    final satz = _abgleichsatz([b], staende);
    _melde(
      stichwort == null
          ? '$gebucht.$satz'
          : '$gebucht – das Stichwort „$stichwort“ konnte nicht angelegt werden.$satz',
    );
  }

  /// Die Bänder zu Überträgen über der Importliste, in dieser Reihenfolge:
  /// zurückgehaltene Zeilen (mit der Aktion „Überträge prüfen“, nur mit
  /// [pruefbar]en Werten frei) und Zeilen mit gleichem Umsatz auf einem
  /// anderen Konto; leer ohne solche Zeilen. Gezählt werden die angezeigten
  /// Zeilen, je Zeile einmal.
  List<Widget> _uebertragsbaender(Kontoimportuebersicht u, {required bool pruefbar}) {
    final zurueckgehalten = u.zeilen.where((z) => z.zurueckgehalten).length;
    final gleicherUmsatz =
        u.zeilen.where((z) => z.uebertrag?.halt == Halt.gleicherUmsatz).length;
    return [
      if (zurueckgehalten > 0)
        Hinweisband(
          typ: StatusTyp.warnung,
          text: uebertraegeBand(zurueckgehalten),
          aktion: uebertraegePruefenTitel,
          onAktion: pruefbar ? () => zeigeUebertraegePruefen(context) : null,
        ),
      if (gleicherUmsatz > 0)
        Hinweisband(typ: StatusTyp.warnung, text: gleicherUmsatzBand(gleicherUmsatz)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final uebersicht = ref.watch(kontoimportProvider);
    if (uebersicht.hasError) {
      return Center(
        child: Text('Der Kontoimport konnte nicht berechnet werden: ${uebersicht.error}'),
      );
    }
    if (!uebersicht.hasValue) return const Center(child: CircularProgressIndicator());

    final alle = uebersicht.requireValue;
    final kontenWert = ref.watch(kontenProvider);
    final konten = kontenWert.value ?? const <KontoZeile>[];
    final mehrere = ref.watch(mehrereKontenProvider);
    final gewaehlt = ref.watch(kontoimportFilterProvider);
    // Nur mit geladener Kontenliste fällt ein unbekanntes Konto auf „Alle Konten“.
    final wirksam = kontenWert.hasValue && !kontenWert.isLoading && !kontenWert.hasError
        ? wirksamerKontofilter(konten, gewaehlt)
        : gewaehlt;
    final filterKonto = konten.where((k) => k.id == wirksam).firstOrNull;
    final laeufeWert = ref.watch(importlaeufeProvider);
    final laeufe = laeufeWert.isLoading || laeufeWert.hasError
        ? null
        : laeufeWert.value ?? const <ImportlaufZeile>[];
    // Beide lesen die Aktionen: den Verlauf beim Zurücknehmen, die Stände für
    // den Satz zum Abgleich an der Meldung.
    ref.watch(gueltigerVerlaufProvider);
    ref.watch(kontostaendeProvider);
    // Mit einem Konto gibt es keine Überträge: Dann liest die Ansicht weder
    // Lage noch Einordnung und zeigt alles wie bisher.
    final lagewert = mehrere ? ref.watch(uebertragslageProvider) : null;
    final einordnungswert = mehrere ? ref.watch(einordnungProvider) : null;
    final lage = lagewert?.value;
    // Den Sammeldialog öffnet die Aktion nur mit geladenen Werten.
    final pruefbar = lagewert != null &&
        einordnungswert != null &&
        _geladen(lagewert) &&
        _geladen(einordnungswert);

    final u = alle.gefiltert(wirksam);
    final uebernehmbar = u.uebernehmbar.length;
    final erledigbar = erledigungen(u.zeilen).length;
    final hinweis = _hinweis(u);
    const abstand = SizedBox(height: Mass.abstand24);
    final baender = [
      if (hinweis case (final hinweisTyp, final hinweisText))
        // Auf schmaler Seite fehlt dem Satz neben dem Zusatz der Platz.
        LayoutBuilder(
          builder: (context, grenzen) => Hinweisband(
            typ: hinweisTyp,
            text: hinweisText,
            zusatz: grenzen.maxWidth < Hinweisband.knopfDaneben
                ? null
                : uebernehmbar == 0
                    ? 'nichts zu übernehmen'
                    : uebernehmbar == 1
                        ? '1 Buchung kann übernommen werden'
                        : '$uebernehmbar Buchungen können übernommen werden',
          ),
        ),
      ..._uebertragsbaender(u, pruefbar: pruefbar),
    ];
    final eingelesenBis = wirksam == null || laeufe == null
        ? null
        : laeufe
            .where((l) => l.kontoId == wirksam)
            .map((l) => l.bis)
            .fold<DateTime?>(null, (bis, b) => bis == null || b.isAfter(bis) ? b : bis);
    final angezeigteLaeufe = laeufe == null || laeufe.isEmpty
        ? null
        : [
            for (final l in laeufe.reversed)
              if (wirksam == null || l.kontoId == wirksam) l,
          ];

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.only(right: Mass.abstand12),
                minimumSize: const Size(0, 36),
              ),
              onPressed: widget.onZurueck,
              icon: const Icon(Icons.chevron_left, size: 20),
              label: const Text('Haushaltsbuch'),
            ),
          ),
          const SizedBox(height: Mass.abstand8),
          Modulkopf(
            titel: 'Kontoimport',
            untertitel: 'CSV der Bank einlesen, per Stichwort zuordnen und ins Haushaltsbuch oder '
                'zu den Zahlungen übernehmen.',
            aktionen: [
              FilledButton.icon(
                onPressed: () => _dateiWaehlen(),
                icon: const Icon(Icons.file_upload_outlined, size: 20),
                label: const Text('CSV-Datei wählen'),
              ),
            ],
          ),
          abstand,
          if (mehrere) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: Kontofilter(
                konten: konten,
                gewaehlt: wirksam,
                onGewaehlt: (id) => ref.read(kontoimportFilterProvider.notifier).waehle(id),
              ),
            ),
            abstand,
          ],
          Row(
            children: [
              for (final (i, (bezeichnung, wert, zusatz)) in [
                (
                  'Neue Buchungen',
                  '${u.neu}',
                  u.neu == 0
                      ? 'nichts zu übernehmen'
                      : '${u.insHaushaltsbuch} ins Haushaltsbuch · ${u.zuZahlungen} zu den '
                          'Zahlungen',
                ),
                (
                  'Ohne Kategorie',
                  '${u.ohneKategorie}',
                  u.zeilen.isEmpty
                      ? 'noch nichts eingelesen'
                      : u.ohneKategorie == 0
                          ? 'alle Buchungen sind zugeordnet'
                          : 'Zeile anklicken und Kategorie wählen',
                ),
                (
                  'Bereits erfasst',
                  '${u.bereitsErfasst}',
                  mehrere
                      ? 'gleicher Tag und gleicher Betrag auf demselben Konto'
                      : 'gleicher Tag und gleicher Betrag',
                ),
              ].indexed) ...[
                if (i > 0) const SizedBox(width: Mass.abstand16),
                Expanded(child: KpiKarte(bezeichnung: bezeichnung, wert: wert, zusatz: zusatz)),
              ],
            ],
          ),
          abstand,
          if (u.zeilen.isEmpty)
            Align(
              alignment: Alignment.topCenter,
              child: Leerzustand(
                icon: Icons.file_upload_outlined,
                aktionIcon: Icons.file_upload_outlined,
                titel: 'Noch nichts eingelesen',
                erklaerung: 'Lade im Online-Banking die Umsätze als CSV-Datei herunter und wähle '
                    'sie hier aus. Die Datei wird nur auf diesem Rechner gelesen.',
                aktion: 'CSV-Datei wählen',
                onAktion: () => _dateiWaehlen(),
              ),
            )
          else ...[
            for (final (i, band) in baender.indexed) ...[
              if (i > 0) abstand,
              band,
            ],
            if (baender.isNotEmpty) abstand,
            _Importliste(
              uebersicht: u,
              lage: lage,
              mitKonto: mehrere,
              eingelesenBis: eingelesenBis,
              onTap: (b) => _oeffneBuchung(b, u),
              // Im schmalen Fenster brechen auch die Knöpfe selbst um.
              aktion: Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: Mass.abstand8,
                children: [
                  if (erledigbar > 0)
                    TextButton(
                      onPressed: _beschaeftigt ? null : () => _alsErledigtMerken(u.zeilen),
                      child: const Text('Bereits erfasste als erledigt merken'),
                    ),
                  TextButton(
                    onPressed: _beschaeftigt
                        ? null
                        : () => _listeLeeren(u.zeilen.length, filterKonto),
                    child: const Text('Liste leeren'),
                  ),
                  FilledButton(
                    onPressed: _beschaeftigt || uebernehmbar == 0 ? null : () => _uebernehmen(u),
                    child: Text(uebernehmbar == 0 ? 'Übernehmen' : '$uebernehmbar übernehmen'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Mass.abstand16),
            Text(
              'Die Datei wird nur auf diesem Rechner gelesen. Als „bereits erfasst“ gilt eine '
              'Buchung, wenn im Haushaltsbuch oder bei den Zahlungen schon ein Eintrag mit '
              'gleichem Datum und gleichem Betrag ${mehrere ? 'auf demselben Konto ' : ''}steht. '
              'Ist es doch eine andere Buchung, öffne die Zeile und wähle „Trotzdem übernehmen“.',
              style:
                  Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer),
            ),
          ],
          abstand,
          if (angezeigteLaeufe != null) ...[
            _Einlesevorgaenge(
              laeufe: angezeigteLaeufe,
              konten: konten,
              mitKonto: mehrere && wirksam == null,
              gesperrt: _beschaeftigt,
              onZuruecknehmen: (lauf) => _zuruecknehmen(
                lauf,
                offen: alle.zeilen,
                laeufe: laeufe!,
                konten: konten,
              ),
            ),
            abstand,
          ],
          _Stichwortliste(
            uebersicht: u,
            lage: lage,
            mehrere: mehrere,
            stichtag: ref.watch(stichtagProvider),
            onNeu: () => _oeffne(StichwortDialog(anzahl: u.stichworte.length, ziele: u.ziele)),
            onTap: (i) => _oeffne(
              StichwortDialog(
                bisher: u.stichworte[i],
                anzahl: u.stichworte.length,
                ziele: u.ziele,
              ),
            ),
            onStandardliste: () => ref.read(kontoimportRepositoryProvider).standardlisteAnlegen(),
          ),
        ],
      ),
    );
  }
}

/// Die eingelesenen Buchungen (Figma: „Tabelle · Importierte Buchungen“).
class _Importliste extends StatelessWidget {
  const _Importliste({
    required this.uebersicht,
    required this.lage,
    required this.mitKonto,
    required this.eingelesenBis,
    required this.onTap,
    required this.aktion,
  });

  final Kontoimportuebersicht uebersicht;

  /// Die Lage aller Konten für Statuszeilen und zweite Zeilen zu Überträgen;
  /// null mit einem Konto und solange sie nicht geladen ist – dann wie bisher.
  final Uebertragslage? lage;

  /// Ab zwei Konten steht unter dem Text das Konto der Zeile.
  final bool mitKonto;

  /// Bei Filter auf ein Konto mit Einlesevorgängen das späteste Ende darin.
  final DateTime? eingelesenBis;
  final ValueChanged<ImportierteBuchung> onTap;
  final Widget aktion;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final klein = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final zeilen = uebersicht.zeilen;

    final warnung = text.bodySmall?.copyWith(color: AppFarben.statusWarnung);

    Widget zweizeilig(String oben, TextStyle? stil, String? unten, {TextStyle? stilUnten}) =>
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(oben, maxLines: 1, overflow: TextOverflow.ellipsis, style: stil),
            if (unten != null)
              Text(unten, maxLines: 1, overflow: TextOverflow.ellipsis, style: stilUnten ?? klein),
          ],
        );

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 56,
      onTap: (i) => onTap(zeilen[i]),
      // Zusammenfassung und Knöpfe sind zusammen breiter als ein schmales
      // Fenster: Der Kopf bleibt stehen und bricht um, damit „übernehmen“
      // ohne Verschieben erreichbar ist.
      kopfFest: true,
      kopf: Tabellenkopf(
        'Importierte Buchungen',
        '${_buchungen(zeilen.length)} · ${datumText(zeilen.first.zeile.buchungstag)} bis '
            '${datumText(zeilen.last.zeile.buchungstag)}'
            '${eingelesenBis == null ? '' : ' · eingelesen bis ${datumText(eingelesenBis!)}'}',
        aktion: aktion,
        umbrechend: true,
      ),
      spalten: const [
        Tabellenspalte('Buchungstag', breite: 92),
        Tabellenspalte('Verwendungszweck / Empfänger'),
        Tabellenspalte('Kategorie', breite: 180),
        Tabellenspalte('Ziel', breite: 170),
        Tabellenspalte('Betrag', breite: 110, rechts: true),
        Tabellenspalte('Status', breite: 150),
      ],
      zeilen: zeilen.length,
      zellen: (context, i) {
        final b = zeilen[i];
        final u = b.pruefung.umsatz;
        final regel = b.regel;
        final (typ, status) = importstatus(b);
        final kategorie = regel.kategorie;
        final lage = this.lage;
        // Die Einordnung über alle Konten; null mit einem Konto.
        final z = lage == null ? null : b.uebertrag;
        final stichwort = b.stichwort;
        // Ein Stichwort für den ganzen Text steht ohne seine Masken da.
        final stichworttext = stichwort == null
            ? null
            : z != null && (stichwort.nurText ?? false)
                ? anzeigetext(stichwort.stichwort.trim())
                : stichwort.stichwort.trim();
        final woherBisher = u.kategorieManuell.isNotEmpty
            ? 'von Hand gewählt'
            : stichworttext == null
                ? 'kein Stichwort passt'
                : 'Stichwort „$stichworttext“';
        final woherSonst = switch (regel.grund) {
          Kategoriegrund.kreditratenStichwort ||
          Kategoriegrund.kreditratenHandwahl =>
            'Eingang, keine Kreditrate',
          Kategoriegrund.sonstigesFehlt => '„Sonstiges“ fehlt',
          Kategoriegrund.gegenseiteUnklar ||
          Kategoriegrund.stichwortWiderspricht =>
            z == null ? woherBisher : kurzgrund(z),
          // Still eingeordnet, weil das Gegenstück schon gebucht ist, ohne Stichwort.
          Kategoriegrund.keiner => z != null &&
                  u.kategorieManuell.isEmpty &&
                  z.stufe == 3 &&
                  z.stichwort == null &&
                  z.gegenkontoId != null
              ? kurzgrundUebertragMit(lage!, z)
              : woherBisher,
        };
        // „Kein Übertrag“ ist gespeichert, das Stichwort bucht die Zeile aber
        // trotzdem als Umbuchung. Das eigene Konto als gespeichertes Gegenkonto
        // liest die Einordnung wie „keines“. Ob das Stichwort bucht, sagt die
        // Einordnung selbst – gefragt wird nur an Zeilen mit dieser Wahl.
        final gespeichert = b.zeile.gegenkontoManuell;
        final trotzKeinUebertrag = z != null &&
            stichworttext != null &&
            gespeichert != null &&
            (gespeichert == gegenkontoKeines || gespeichert == b.konto?.id) &&
            stichwortumbuchungNachKeinemGegenkonto(lage!, z) != null;
        final trotztext = trotzKeinUebertrag ? kurzgrundTrotzKeinUebertrag(stichworttext) : null;
        final kategoriezelle = zweizeilig(
          kategorie ?? 'zuordnen',
          kategorie == null ? betont?.copyWith(color: AppFarben.statusWarnung) : normal,
          trotztext ?? woherSonst,
        );
        final statuszeilenwert = z == null ? null : statuszeile(z);
        final chip = statuszeilenwert == null
            ? StatusChip(typ: typ, text: status)
            : Tooltip(
                message: statuszeilentooltip(lage!, z!),
                child: StatusChip(
                  typ: StatusTyp.warnung,
                  text: statuszeilentext(statuszeilenwert),
                ),
              );
        return [
          Text(datumText(u.buchungstag), style: sekundaer),
          if (mitKonto)
            zweizeilig(u.text.isEmpty ? '–' : u.text, betont, b.konto?.name ?? 'unbekanntes Konto')
          else
            Text(
              u.text.isEmpty ? '–' : u.text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: betont,
            ),
          // Der Hinweis endet in der schmalen Spalte vor dem Namen des Stichworts;
          // ganz steht er, wenn man auf die Zelle zeigt.
          if (trotztext == null)
            kategoriezelle
          else
            Tooltip(message: trotztext, child: kategoriezelle),
          _zielzelle(b, zweizeilig, normal, warnung),
          Text(euroMitVorzeichen(u.betrag), style: normal),
          if (b.vorAnfang)
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                chip,
                Tooltip(
                  message: 'Zählt im Haushalt, aber nicht zum Kontostand von '
                      '„${b.konto!.name}“ '
                      '(Anfangsstand am ${datumText(b.konto!.anfangsstandAm!)}).',
                  child: Text(
                    'vor dem Anfangsstand',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: klein,
                  ),
                ),
              ],
            )
          else
            chip,
        ];
      },
    );
  }
}

/// Die Spalte „Ziel“: ohne Kategorie nur das Ziel; im Haushaltsbuch darunter
/// der Typ; bei einer Zahlung der Vertrag oder Kredit und woher er kommt.
Widget _zielzelle(
  ImportierteBuchung b,
  Widget Function(String oben, TextStyle? stil, String? unten, {TextStyle? stilUnten}) zweizeilig,
  TextStyle? normal,
  TextStyle? warnung,
) {
  final regel = b.regel;
  if (regel.kategorie == null) return zweizeilig(regel.ziel.bezeichnung, normal, null);
  if (regel.ziel == Importziel.haushaltsbuch) {
    // Der Typ steht, wie er gespeichert wird.
    return zweizeilig(regel.ziel.bezeichnung, normal, regel.typ);
  }
  final zuordnung = b.zuordnung;
  if (zuordnung == null) {
    return zweizeilig(regel.ziel.bezeichnung, normal, 'Vertrag oder Kredit wählen');
  }
  final herkunft = switch (b.herkunft) {
    Zuordnungsherkunft.handwahl => 'von Hand gewählt',
    Zuordnungsherkunft.stichwort => 'vom Stichwort',
    Zuordnungsherkunft.vorschlag || null => 'vorgeschlagen',
  };
  return switch (b.mangel) {
    Stichwortmangel.beendet => zweizeilig(_zuordnungKurz(zuordnung), normal,
        'Stichwort-Vertrag beendet', stilUnten: warnung),
    Stichwortmangel.fehlt => zweizeilig(_zuordnungKurz(zuordnung), normal,
        'Stichwort zeigt ins Leere', stilUnten: warnung),
    null => zweizeilig(_zuordnungKurz(zuordnung), normal, herkunft),
  };
}

/// Die Einlesevorgänge, neueste zuerst, mit „Zurücknehmen“.
class _Einlesevorgaenge extends StatelessWidget {
  const _Einlesevorgaenge({
    required this.laeufe,
    required this.konten,
    required this.mitKonto,
    required this.gesperrt,
    required this.onZuruecknehmen,
  });

  /// Die angezeigten Einlesevorgänge in ihrer Reihenfolge.
  final List<ImportlaufZeile> laeufe;
  final List<KontoZeile> konten;

  /// Ohne Filter und ab zwei Konten steht vorn die Spalte „Konto“.
  final bool mitKonto;

  /// Eine Aktion der Ansicht läuft.
  final bool gesperrt;
  final ValueChanged<ImportlaufZeile> onZuruecknehmen;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final klein = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final n = laeufe.length;

    Widget zelle(String oben, String? unten, {bool rechts = false}) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: rechts ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Text(oben, maxLines: 1, overflow: TextOverflow.ellipsis, style: normal),
            if (unten != null)
              Text(unten, maxLines: 1, overflow: TextOverflow.ellipsis, style: klein),
          ],
        );

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 56,
      leerText: 'Noch keine Datei für dieses Konto eingelesen.',
      kopf: Tabellenkopf(
        'Einlesevorgänge',
        n == 0
            ? ''
            : n == 1
                ? '1 Einlesevorgang'
                : '${ganzzahlText(n)} Einlesevorgänge · neueste zuerst',
      ),
      spalten: [
        if (mitKonto) const Tabellenspalte('Konto', breite: 130),
        const Tabellenspalte('Datei'),
        const Tabellenspalte('Zeitraum', breite: 170),
        const Tabellenspalte('Umsätze', breite: 200),
        const Tabellenspalte('Stand laut Datei', breite: 130, rechts: true),
        const Tabellenspalte('', breite: 128),
      ],
      zeilen: n,
      zellen: (context, i) {
        final l = laeufe[i];
        final konto = kontoAnzeigeZuId(l.kontoId, konten);
        final daneben = [
          if (l.vorgemerkt > 0) '${ganzzahlText(l.vorgemerkt)} vorgemerkt',
          if (l.vorAnfang > 0) '${ganzzahlText(l.vorAnfang)} vor dem Anfangsstand',
          if (l.nachSchluss > 0) '${ganzzahlText(l.nachSchluss)} nach dem Schließen',
        ];
        final bankstand = l.bankstand;
        final bankstandAm = l.bankstandAm;
        return [
          if (mitKonto)
            Tooltip(
              message: konto,
              child: Text(konto, maxLines: 1, overflow: TextOverflow.ellipsis, style: normal),
            ),
          Zweizeilig(
            l.dateiname.isEmpty ? '–' : l.dateiname,
            'eingelesen am ${datumText(l.eingelesenAm)}',
          ),
          Text('${datumText(l.von)} – ${datumText(l.bis)}', style: normal),
          zelle(
            l.bekannt == 0
                ? '${ganzzahlText(l.neu)} neu'
                : '${ganzzahlText(l.neu)} neu · ${ganzzahlText(l.bekannt)} schon bekannt',
            daneben.isEmpty ? null : daneben.join(' · '),
          ),
          if (bankstand == null)
            Text('–', style: normal)
          else
            zelle(
              euro(bankstand),
              bankstandAm == null ? null : 'am ${datumText(bankstandAm)}',
              rechts: true,
            ),
          TextButton(
            onPressed: gesperrt ? null : () => onZuruecknehmen(l),
            child: const Text('Zurücknehmen'),
          ),
        ];
      },
    );
  }
}

/// Die Stichwörter in ihrer Prüfreihenfolge (Figma: „Tabelle · Stichwörter“).
class _Stichwortliste extends StatelessWidget {
  const _Stichwortliste({
    required this.uebersicht,
    required this.lage,
    required this.mehrere,
    required this.stichtag,
    required this.onNeu,
    required this.onTap,
    required this.onStandardliste,
  });

  final Kontoimportuebersicht uebersicht;

  /// Die Lage aller Konten für das Konto, das sich ein Stichwort merkt; null
  /// mit einem Konto und solange sie nicht geladen ist.
  final Uebertragslage? lage;

  /// Ab zwei Konten zeigt die Liste Merkmale und Gegenkonto in zweiten Zeilen;
  /// mit einem Konto steht jedes Stichwort einzeilig wie gespeichert da.
  final bool mehrere;

  /// Bis zu diesem Tag zeigt die Liste einen gemerkten Vertrag als laufend.
  final DateTime stichtag;
  final VoidCallback onNeu;
  final ValueChanged<int> onTap;
  final VoidCallback onStandardliste;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final klein = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final warnung = text.bodySmall?.copyWith(color: AppFarben.statusWarnung);
    final stichworte = uebersicht.stichworte;

    // Worauf eine Zahlung zu diesem Stichwort geht, und ob das noch stimmt.
    (String, TextStyle?) gemerkt(StichwortZeile s) {
      final name = s.zuordnung;
      if (name == null || name.isEmpty) return ('automatisch', klein);
      for (final z in uebersicht.ziele) {
        if (z.name != name) continue;
        if (s.zahlungsart == zahlungsartKreditrate && z.kredit) return ('Kredit „$name“', klein);
        if (s.zahlungsart == zahlungsartVertrag && !z.kredit) {
          return (z.endetAm?.isBefore(stichtag) ?? false)
              ? ('beendet: $name', warnung)
              : ('Vertrag „$name“', klein);
        }
      }
      return ('fehlt: $name', warnung);
    }

    // Ohne zweite Zeile steht der Text allein, wie mit einem Konto.
    Widget zweizeilig(String oben, TextStyle? stil, String? unten) {
      final text = Text(oben, maxLines: 1, overflow: TextOverflow.ellipsis, style: stil);
      if (unten == null) return text;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          text,
          Text(unten, maxLines: 1, overflow: TextOverflow.ellipsis, style: klein),
        ],
      );
    }

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 56,
      mindestbreite: 880,
      leerText: 'Noch keine Stichwörter – ohne sie bekommt keine Buchung von selbst eine '
          'Kategorie.',
      onTap: onTap,
      kopf: Tabellenkopf(
        'Stichwörter',
        '${_anzahl(stichworte.length, 'Stichwort', 'Stichwörter')} · das erste passende zählt',
        aktion: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (stichworte.isEmpty) ...[
              TextButton(onPressed: onStandardliste, child: const Text('Standardliste laden')),
              const SizedBox(width: Mass.abstand8),
            ],
            OutlinedButton.icon(
              onPressed: onNeu,
              icon: const Icon(Icons.add, size: 20),
              label: const Text('Neues Stichwort'),
            ),
          ],
        ),
      ),
      spalten: const [
        Tabellenspalte('Nr.', breite: 48),
        Tabellenspalte('Stichwort'),
        Tabellenspalte('Kategorie', breite: 320),
        Tabellenspalte('Ziel', breite: 200),
      ],
      zeilen: stichworte.length,
      zellen: (context, i) {
        final s = stichworte[i];
        final (unten, stilUnten) = gemerkt(s);
        final lage = this.lage;
        final zusatz = mehrere ? stichwortzusatz(s) : null;
        final gegenkonto = mehrere && lage != null ? stichwortGegenkontoZeile(s, lage) : null;
        return [
          Text('${s.position}', style: sekundaer),
          zweizeilig(
            mehrere && (s.nurText ?? false) ? anzeigetext(s.stichwort) : s.stichwort,
            betont,
            zusatz,
          ),
          zweizeilig(s.kategorie, normal, gegenkonto),
          if (Importziel.von(s.ziel) == Importziel.zahlungen)
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.ziel, maxLines: 1, overflow: TextOverflow.ellipsis, style: normal),
                Text(unten, maxLines: 1, overflow: TextOverflow.ellipsis, style: stilUnten),
              ],
            )
          else
            Text(s.ziel, style: normal),
        ];
      },
    );
  }
}
