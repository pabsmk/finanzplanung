import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/db/datenbank.dart';
import '../../data/posten_repository.dart';
import '../../data/steuer_repository.dart';
import '../../domain/nebenkosten/nebenkosten.dart';
import '../../domain/posten/monatswert.dart';
import '../../domain/rente/rente.dart';
import '../../domain/rente/rentenverlauf.dart';
import '../../domain/steuer/steuerbelege.dart';
import '../../domain/steuer/steuerschaetzung.dart';
import '../einstellungen/einstellungen_anbieter.dart';
import '../kredite/kredite_anbieter.dart';
import '../posten/posten_anbieter.dart';
import '../zaehler/nebenkosten_anbieter.dart';

/// Kategorie der Einnahmen, aus der die Kapitalerträge des Jahres stammen.
const kategorieKapitalertraege = 'Kapitalerträge';

/// Notiz der Belege, die aus der Nebenkostenabrechnung stammen.
const notizAusNebenkosten = 'automatisch aus der Nebenkostenabrechnung';

/// Parameter, mit denen die Oberfläche die Schätzung erklärt. Fehlt einer,
/// meldet das schon der Anbieter und nicht erst das Zeichnen.
const _erklaerteParameter = [
  'P_Aktivrente',
  'P_Km',
  'P_HOTag',
  'P_HOMax',
  'P_ANPausch',
  'P_WKRente',
  'P_AVHoechst',
  'P_SonstVors',
  'P_KBQuote',
  'P_KBMax',
  'P_SchulQuote',
  'P_SchulMax',
  'P_SAPausch',
  'P_SparerPB',
  'P_Abgelt',
  'P_HHQuote',
  'P_HHMax',
  'P_HWMax',
  'P_GFB',
];

/// Bezeichnung eines Bereichs für die Anzeige: „§ 35a“ mit Leerzeichen.
String bereichText(Steuerbereich bereich) => bereich.bezeichnung.replaceFirst('§35a', '§ 35a');

final steuerRepositoryProvider = Provider<SteuerRepository>(
  (ref) => SteuerRepository(ref.watch(datenbankProvider)),
);

final _belegeProvider = StreamProvider<List<SteuerbelegZeile>>(
  (ref) => ref.watch(steuerRepositoryProvider).beobachteBelege(),
);

/// Steuerkategorien aller gespeicherten Belege, über alle Jahre – daran
/// erkennt das Modul Zuschüsse einen Riester-Vertrag.
final belegkategorienProvider = Provider<AsyncValue<Set<String>>>(
  (ref) => ref.watch(_belegeProvider).whenData(
        (belege) => {for (final b in belege) b.steuerkategorie},
      ),
);

final _angabenProvider = StreamProvider<List<SteuerangabenZeile>>(
  (ref) => ref.watch(steuerRepositoryProvider).beobachteAngaben(),
);

final _steuerjahreProvider = StreamProvider<List<SteuerjahrZeile>>(
  (ref) => ref.watch(steuerRepositoryProvider).beobachteSteuerjahre(),
);

/// Die gespeicherten Renten und Annahmen zur Versorgungslücke beider Personen.
final rentenangabenProvider = StreamProvider<List<RentenangabenZeile>>(
  (ref) => ref.watch(steuerRepositoryProvider).beobachteRentenangaben(),
);

/// Die gespeicherten Rentenanpassungen beider Personen, die früheste zuerst.
final rentenanpassungenProvider = StreamProvider<List<RentenanpassungZeile>>(
  (ref) => ref.watch(steuerRepositoryProvider).beobachteRentenanpassungen(),
);

/// Die Anpassungen der Person [rolle] aus den gespeicherten [zeilen].
List<Rentenanpassung> rentenanpassungenVon(Iterable<RentenanpassungZeile> zeilen, String rolle) => [
  for (final z in zeilen)
    if (z.person == rolle)
      Rentenanpassung(
        gueltigAb: z.gueltigAb,
        betraege: Rentenbetraege(
          gesetzlich: z.gesetzlicheRente,
          betrieb: z.betriebsrente,
          privat: z.privateRente,
        ),
      ),
];

/// Die Monatsrenten der Person [rolle] im Lauf der Zeit: die gespeicherten
/// Renten ab Rentenbeginn und ihre Anpassungen.
Rentenverlauf rentenverlaufVon(
  RentenangabenZeile? rente,
  Iterable<RentenanpassungZeile> zeilen,
  String rolle,
) => Rentenverlauf(
  ausgangswerte: Rentenbetraege(
    gesetzlich: rente?.gesetzlicheRente ?? 0,
    betrieb: rente?.betriebsrente ?? 0,
    privat: rente?.privateRente ?? 0,
  ),
  anpassungen: rentenanpassungenVon(zeilen, rolle),
);

/// Das Jahr der Steuerschätzung: das gewählte, sonst das Planjahr. `null`,
/// solange die Einstellungen laden.
final steuerjahrProvider = Provider<int?>((ref) {
  final einstellungen = ref.watch(einstellungenProvider).value;
  if (einstellungen == null) return null;
  return int.tryParse(einstellungen[Einstellung.steuerjahr.schluessel] ?? '') ??
      ref.watch(planjahrProvider);
});

/// Die Steuerschätzung eines Jahres mit allem, was die Oberfläche dazu zeigt.
class Steueruebersicht {
  const Steueruebersicht({
    required this.schaetzung,
    required this.namen,
    required this.lohn,
    required this.renten,
    required this.rentenanpassungen,
    required this.regelaltersrente,
    required this.kapitalertraegeAusEinnahmen,
    required this.kapitalertraegeAnteilig,
    required this.kapitalertraegeEigene,
    required this.parameter,
  });

  final Steuerschaetzung schaetzung;

  /// Anzeigenamen von Person 1 und Person 2.
  final (String, String) namen;

  /// Die gespeicherten Lohnangaben des Steuerjahres; `null`, solange für die
  /// Person nichts erfasst ist.
  final (SteuerangabenZeile?, SteuerangabenZeile?) lohn;

  /// Die gespeicherten Renten; `null`, solange für die Person nichts erfasst ist.
  final (RentenangabenZeile?, RentenangabenZeile?) renten;

  /// Die gespeicherten Rentenanpassungen beider Personen, die früheste zuerst.
  /// Sie gelten wie die Renten für alle Steuerjahre.
  final List<RentenanpassungZeile> rentenanpassungen;

  /// Beginn der Regelaltersrente; `null` ohne Geburtsdatum.
  final (DateTime?, DateTime?) regelaltersrente;

  /// Kapitalerträge des Jahres aus den Einnahmen der Kategorie „Kapitalerträge“ –
  /// nur der Teil, der im Steuerjahr anfällt (siehe [betraegeImJahr]).
  final double kapitalertraegeAusEinnahmen;

  /// Ob bei einer Einnahme der Kategorie „Kapitalerträge“, die im Steuerjahr
  /// läuft, weniger oder mehr als ihr voller Jahreswert anfällt – dann erklärt
  /// die Oberfläche den Betrag.
  final bool kapitalertraegeAnteilig;

  /// Von Hand eingetragene Kapitalerträge; `null`: es zählen die Einnahmen.
  final double? kapitalertraegeEigene;

  /// Die Parameter des gerechneten Jahres samt ihrem Stand.
  final Parameterjahr parameter;

  int get steuerjahr => schaetzung.steuerjahr;

  /// Die Belege des Steuerjahres, neueste zuerst.
  List<Steuerbeleg> get belege => schaetzung.belege.belege;

  /// Ob es für das Jahr Arbeitslohn oder Renten gibt – ohne sie sagt die
  /// Schätzung nichts aus.
  bool get hatEinkuenfte =>
      schaetzung.summe(
        (p) => p.angaben.bruttolohn + p.gesetzlicheRente + p.betriebsrente + p.privateRente,
      ) >
      0;

  /// Anzeigename für die Person eines Belegs.
  String personenname(Belegperson person) => switch (person) {
    Belegperson.person1 => namen.$1,
    Belegperson.person2 => namen.$2,
    Belegperson.gemeinsam => Belegperson.gemeinsam.bezeichnung,
  };
}

Personenangaben _personenangaben(
  PersonZeile? person,
  SteuerangabenZeile? lohn,
  RentenangabenZeile? rente,
  List<Rentenanpassung> rentenanpassungen,
  DateTime? regelaltersrente,
) => Personenangaben(
  status: person?.status ?? 'Arbeitnehmer',
  kirchenmitglied: person?.kirchensteuer ?? false,
  regelaltersrenteAb: regelaltersrente,
  rentenbeginn: rente?.rentenbeginn ?? regelaltersrente,
  bruttolohn: lohn?.bruttolohn ?? 0,
  lohnsteuer: lohn?.lohnsteuer ?? 0,
  solidaritaetszuschlag: lohn?.solidaritaetszuschlag ?? 0,
  kirchensteuer: lohn?.kirchensteuer ?? 0,
  rvArbeitnehmer: lohn?.rvArbeitnehmer ?? 0,
  rvArbeitgeber: lohn?.rvArbeitgeber ?? 0,
  krankenversicherung: lohn?.krankenversicherung ?? 0,
  pflegeversicherung: lohn?.pflegeversicherung ?? 0,
  arbeitslosenversicherung: lohn?.arbeitslosenversicherung ?? 0,
  entfernungKm: lohn?.entfernungKm ?? 0,
  arbeitstage: lohn?.arbeitstage ?? 0,
  homeofficeTage: lohn?.homeofficeTage ?? 0,
  gesetzlicheRente: rente?.gesetzlicheRente ?? 0,
  betriebsrente: rente?.betriebsrente ?? 0,
  privateRente: rente?.privateRente ?? 0,
  rentenanpassungen: rentenanpassungen,
  rentenfreibetragBescheid: rente?.rentenfreibetrag,
  ertragsanteil: rente?.ertragsanteil ?? 0,
);

/// Die Belege, die sich aus der Nebenkostenabrechnung ergeben: Kosten nach
/// § 35a, datiert auf den Zugang der Abrechnung (Steuerbelege, letzte Zeilen).
List<Steuerbeleg> _belegeAusNebenkosten(Nebenkostenergebnis ergebnis) {
  final erhalten = ergebnis.eckdaten.erhaltenAm;
  if (erhalten == null) return const [];
  Steuerbeleg beleg(Paragraf35a art, String kategorie, String was) => Steuerbeleg(
    datum: erhalten,
    beschreibung: 'Nebenkostenabrechnung – $was',
    kategorie: kategorie,
    person: Belegperson.gemeinsam,
    betrag: ergebnis.summe35a(art),
    notiz: notizAusNebenkosten,
    automatisch: true,
  );
  return [
    beleg(
      Paragraf35a.haushaltsnah,
      'Haushaltsnahe Dienstleistungen',
      'haushaltsnahe Dienstleistungen',
    ),
    beleg(Paragraf35a.handwerker, 'Handwerkerleistungen (Arbeitskosten)', 'Handwerkerleistungen'),
  ].where((b) => b.betrag > 0).toList();
}

/// Die Steuerschätzung für ein beliebiges Jahr.
final steueruebersichtFuerProvider = Provider.family<AsyncValue<Steueruebersicht>, int>((
  ref,
  jahr,
) {
  final personen = ref.watch(personenProvider);
  final belege = ref.watch(_belegeProvider);
  final angaben = ref.watch(_angabenProvider);
  final steuerjahre = ref.watch(_steuerjahreProvider);
  final renten = ref.watch(rentenangabenProvider);
  final anpassungen = ref.watch(rentenanpassungenProvider);
  final einstellungen = ref.watch(einstellungenProvider);
  final einnahmen = ref.watch(postenuebersichtProvider(Postenart.einnahme));
  final intervalle = ref.watch(intervalleProvider);
  final nebenkosten = ref.watch(nebenkostenProvider);
  final parameter = ref.watch(parameterjahrProvider(jahr));

  for (final quelle in <AsyncValue<Object?>>[
    personen,
    belege,
    angaben,
    steuerjahre,
    renten,
    anpassungen,
    einstellungen,
    einnahmen,
    intervalle,
    nebenkosten,
    parameter,
  ]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }

  String einstellung(Einstellung e) => einstellungen.requireValue[e.schluessel] ?? e.vorgabe!;
  PersonZeile? person(String rolle) =>
      personen.requireValue.where((p) => p.person == rolle).firstOrNull;
  SteuerangabenZeile? lohn(String rolle) =>
      angaben.requireValue.where((a) => a.steuerjahr == jahr && a.person == rolle).firstOrNull;
  RentenangabenZeile? rente(String rolle) =>
      renten.requireValue.where((r) => r.person == rolle).firstOrNull;
  DateTime? regelaltersrente(String rolle) {
    final geburtsdatum = person(rolle)?.geburtsdatum;
    return geburtsdatum == null ? null : regelaltersrenteAb(geburtsdatum);
  }

  final haushalt = steuerjahre.requireValue.where((s) => s.steuerjahr == jahr).firstOrNull;
  // Jede Einnahme zählt mit dem Teil, der im Steuerjahr anfällt: monatliche und
  // solche ohne Beginn je Monat, in dem sie laufen, seltenere mit ihren ganzen
  // Zahlungen im Jahr – bei einem Betragsverlauf und bei früher geteilten
  // Einträgen im Rhythmus des ersten Glieds. Die Finanzmappe rechnet jede
  // Zeile mal zwölf (Steuer!E49).
  final kapital = [
    for (final p in einnahmen.requireValue)
      if (p.posten.kategorie == kategorieKapitalertraege) p,
  ];
  // Je Abschnitt ein Glied, in der Reihenfolge der Posten und je Posten der
  // Abschnitte: Die Abschnitte eines Postens bilden so eine Kette.
  final glieder = [
    for (final p in kapital)
      for (final a in p.abschnitte) (posten: p.posten, abschnitt: a),
  ];
  final imJahr = betraegeImJahr([
    for (final (:posten, :abschnitt) in glieder)
      (
        bezeichnung: posten.bezeichnung,
        intervall: posten.intervall,
        zahlungenProJahr: intervalle.requireValue[posten.intervall],
        betrag: abschnitt.betrag,
        beginn: abschnitt.beginn,
        ende: abschnitt.ende,
      ),
  ], jahr: jahr);
  final ausEinnahmen = imJahr.fold<double>(0, (summe, betrag) => summe + betrag);
  final anteilig = [
    for (final (i, (posten: _, :abschnitt)) in glieder.indexed)
      monateImJahr(beginn: abschnitt.beginn, ende: abschnitt.ende, jahr: jahr) > 0 &&
          (imJahr[i] - abschnitt.monatlich * 12).abs() > 0.005,
  ].any((abweichend) => abweichend);
  final nk = nebenkosten.requireValue;

  // Gespeicherte Belege kommen neueste zuerst; die automatischen reihen sich
  // nach ihrem Datum ein.
  final alle =
      [
        for (final b in belege.requireValue)
          Steuerbeleg(
            id: b.id,
            datum: b.datum,
            beschreibung: b.beschreibung,
            kategorie: b.steuerkategorie,
            person: Belegperson.von(b.person),
            betrag: b.betrag,
            erstattung: b.erstattung,
            belegVorhanden: b.belegVorhanden,
            notiz: b.notiz,
          ),
        if (nk.positionen.isNotEmpty) ..._belegeAusNebenkosten(nk.ergebnis),
      ].indexed.toList()..sort((a, b) {
        final nachDatum = b.$2.datum.compareTo(a.$2.datum);
        return nachDatum != 0 ? nachDatum : a.$1.compareTo(b.$1);
      });

  try {
    final satz = parameter.requireValue.satz;
    for (final schluessel in _erklaerteParameter) {
      satz.wert(schluessel);
    }
    final schaetzung = Steuerschaetzung.berechne(
      haushalt: Haushaltsangaben(
        steuerjahr: jahr,
        zusammenveranlagung:
            einstellung(Einstellung.zusammenveranlagung) != zusammenveranlagungNein,
        kinder: int.tryParse(einstellung(Einstellung.anzahlKinder)) ?? 0,
        kapitalertraege: haushalt?.kapitalertraege ?? ausEinnahmen,
        einbehalteneKapitalertragsteuer: haushalt?.kapitalertragsteuer ?? 0,
      ),
      person1: _personenangaben(
        person(steuerPerson1),
        lohn(steuerPerson1),
        rente(steuerPerson1),
        rentenanpassungenVon(anpassungen.requireValue, steuerPerson1),
        regelaltersrente(steuerPerson1),
      ),
      person2: _personenangaben(
        person(steuerPerson2),
        lohn(steuerPerson2),
        rente(steuerPerson2),
        rentenanpassungenVon(anpassungen.requireValue, steuerPerson2),
        regelaltersrente(steuerPerson2),
      ),
      belege: [for (final (_, b) in alle) b],
      parameter: satz,
    );
    // Rechnet alles einmal durch – auch Tarif, Solidaritätszuschlag und Abgabepflicht.
    if (schaetzung.erstattung.isNaN || schaetzung.abgabefrist.year < jahr) {
      throw StateError('Die Steuerschätzung für $jahr ergibt keinen Wert');
    }
    return AsyncData(
      Steueruebersicht(
        schaetzung: schaetzung,
        namen: ref.watch(personennamenProvider),
        lohn: (lohn(steuerPerson1), lohn(steuerPerson2)),
        renten: (rente(steuerPerson1), rente(steuerPerson2)),
        rentenanpassungen: anpassungen.requireValue,
        regelaltersrente: (regelaltersrente(steuerPerson1), regelaltersrente(steuerPerson2)),
        kapitalertraegeAusEinnahmen: ausEinnahmen,
        kapitalertraegeAnteilig: anteilig,
        kapitalertraegeEigene: haushalt?.kapitalertraege,
        parameter: parameter.requireValue,
      ),
    );
  } on StateError catch (fehler, spur) {
    // Ein Steuerparameter fehlt in den Einstellungen.
    return AsyncError(fehler, spur);
  }
});

/// Die Steuerschätzung des gewählten Steuerjahres.
final steueruebersichtProvider = Provider<AsyncValue<Steueruebersicht>>((ref) {
  final jahr = ref.watch(steuerjahrProvider);
  return jahr == null ? const AsyncLoading() : ref.watch(steueruebersichtFuerProvider(jahr));
});
