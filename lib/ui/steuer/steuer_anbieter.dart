import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../app/anbieter.dart';
import '../../data/belegverweise.dart';
import '../../data/db/datenbank.dart';
import '../../data/posten_repository.dart';
import '../../data/steuer_repository.dart';
import '../../data/vorauszahlungen_repository.dart';
import '../../domain/nebenkosten/nebenkosten.dart';
import '../../domain/nebenkosten/nebenkostentexte.dart' show text35aVorbelegt;
import '../../domain/posten/monatswert.dart';
import '../../domain/rente/rente.dart';
import '../../domain/rente/rentenverlauf.dart';
import '../../domain/steuer/abgabe.dart';
import '../../domain/steuer/erklaerung.dart';
import '../../domain/steuer/erklaerungsschaetzung.dart';
import '../../domain/steuer/jahresangaben.dart';
import '../../domain/steuer/steuerbelege.dart';
import '../../domain/steuer/steuerschaetzung.dart';
import '../../domain/steuer/vorauszahlungen.dart';
import '../../domain/zuschuesse/zuschuesse.dart' show kategorieRiester, statusArbeitnehmer;
import '../einstellungen/einstellungen_anbieter.dart';
import '../haushaltsbuch/haushaltsbuch_anbieter.dart' show buchungenProvider;
import '../jahresabschluss/jahresabschluss_anbieter.dart' show archivjahreProvider;
import '../jahresplan/jahresplan_anbieter.dart' show abrechnungenProvider, postenzustaendeProvider;
import '../kredite/kredite_anbieter.dart';
import '../posten/posten_anbieter.dart';
import '../termine/termine_anbieter.dart' show erledigteTermineProvider;
import '../zaehler/nebenkosten_anbieter.dart';
import 'erklaerungen_anbieter.dart';
import 'vorauszahlungen_anbieter.dart';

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
  'P_HWQuote',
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

/// Die Steuerjahre aller gespeicherten Belege über Riester-Beiträge – daran
/// erkennt das Modul Zuschüsse einen Riester-Vertrag.
final riesterbelegjahreProvider = Provider<AsyncValue<Set<int>>>(
  (ref) => ref.watch(_belegeProvider).whenData(
        (belege) => {
          for (final b in belege)
            if (b.steuerkategorie == kategorieRiester) steuerjahrVon(b),
        },
      ),
);

final _angabenProvider = StreamProvider<List<SteuerangabenZeile>>(
  (ref) => ref.watch(steuerRepositoryProvider).beobachteAngaben(),
);

final _steuerjahreProvider = StreamProvider<List<SteuerjahrZeile>>(
  (ref) => ref.watch(steuerRepositoryProvider).beobachteSteuerjahre(),
);

final _haushalteProvider = StreamProvider<List<SteuerhaushaltZeile>>(
  (ref) => ref.watch(steuerRepositoryProvider).beobachteHaushalte(),
);

final _steuerpersonenProvider = StreamProvider<List<SteuerpersonZeile>>(
  (ref) => ref.watch(steuerRepositoryProvider).beobachteSteuerpersonen(),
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

Steuerbeleg _belegAus(SteuerbelegZeile b) => Steuerbeleg(
  id: b.id,
  datum: b.datum,
  beschreibung: b.beschreibung,
  kategorie: b.steuerkategorie,
  person: Belegperson.von(b.person),
  betrag: b.betrag,
  erstattung: b.erstattung,
  belegVorhanden: b.belegVorhanden,
  notiz: b.notiz,
  gewaehltesSteuerjahr: b.steuerjahr,
  herkunft: b.herkunft,
  buchungId: b.buchungId,
  zahlungId: b.zahlungId,
);

/// Alles, woraus sich die Angaben eines Jahres ergeben: die festgehaltenen
/// Zeilen, die Einstellungen und Personen von heute und was über Person 2
/// gespeichert ist.
class _Angabenquellen {
  _Angabenquellen({
    required this.personen,
    required this.einstellungen,
    required this.haushalte,
    required this.lohn,
    required this.steuerpersonen,
    required Iterable<SteuerbelegZeile> belege,
    required this.renten,
    required this.anpassungen,
    required Iterable<SteuervorauszahlungZeile> raten,
  }) : belege = [for (final b in belege) _belegAus(b)],
       raten = [for (final z in raten) ?vorauszahlungAus(z)];

  final List<PersonZeile> personen;
  final Map<String, String> einstellungen;
  final List<SteuerhaushaltZeile> haushalte;
  final List<SteuerangabenZeile> lohn;
  final List<SteuerpersonZeile> steuerpersonen;

  /// Die gespeicherten Belege aller Jahre, neueste zuerst.
  final List<Steuerbeleg> belege;
  final List<RentenangabenZeile> renten;
  final List<RentenanpassungZeile> anpassungen;

  /// Die Vorauszahlungen aller Jahre, ohne solche mit unbekannter Person.
  final List<Vorauszahlung> raten;

  String _einstellung(Einstellung e) => einstellungen[e.schluessel] ?? e.vorgabe!;

  static PersonZeile? _person(Iterable<PersonZeile> personen, String rolle) =>
      personen.where((p) => p.person == rolle).firstOrNull;

  PersonZeile? person(String rolle) => _person(personen, rolle);

  SteuerangabenZeile? lohnVon(int jahr, String rolle) =>
      lohn.where((a) => a.steuerjahr == jahr && a.person == rolle).firstOrNull;

  SteuerpersonZeile? steuerpersonVon(int jahr, String rolle) =>
      steuerpersonen.where((p) => p.steuerjahr == jahr && p.person == rolle).firstOrNull;

  RentenangabenZeile? renteVon(String rolle) =>
      renten.where((r) => r.person == rolle).firstOrNull;

  /// Die festgehaltene Zeile des Jahres. Ein unbekannter Text der Form zählt wie
  /// keine Zeile.
  ({SteuerhaushaltZeile zeile, Steuerform form})? festgehalten(int jahr) {
    for (final h in haushalte) {
      if (h.steuerjahr != jahr) continue;
      if (Steuerform.vonText(h.form) case final form?) return (zeile: h, form: form);
    }
    return null;
  }

  /// Was die Person im Jahr angibt; Status und Kirche sagen die Angaben des
  /// Jahres, nicht die Person von heute.
  Personenangaben personenangaben(
    int jahr,
    PersonZeile? person,
    String rolle, {
    required String status,
    required bool kirchenmitglied,
  }) {
    final l = lohnVon(jahr, rolle);
    final s = steuerpersonVon(jahr, rolle);
    final rente = renteVon(rolle);
    final regelaltersrente = regelaltersrenteVon(person);
    return Personenangaben(
      status: status,
      kirchenmitglied: kirchenmitglied,
      elterneigenschaft: person?.elterneigenschaft,
      geburtsdatum: person?.geburtsdatum,
      regelaltersrenteAb: regelaltersrente,
      rentenbeginn: rente?.rentenbeginn ?? regelaltersrente,
      bruttolohn: l?.bruttolohn ?? 0,
      lohnsteuer: l?.lohnsteuer ?? 0,
      solidaritaetszuschlag: l?.solidaritaetszuschlag ?? 0,
      kirchensteuer: l?.kirchensteuer ?? 0,
      rvArbeitnehmer: l?.rvArbeitnehmer ?? 0,
      rvArbeitgeber: l?.rvArbeitgeber ?? 0,
      krankenversicherung: l?.krankenversicherung ?? 0,
      pflegeversicherung: l?.pflegeversicherung ?? 0,
      arbeitslosenversicherung: l?.arbeitslosenversicherung ?? 0,
      entfernungKm: l?.entfernungKm ?? 0,
      arbeitstage: l?.arbeitstage ?? 0,
      homeofficeTage: l?.homeofficeTage ?? 0,
      gesetzlicheRente: rente?.gesetzlicheRente ?? 0,
      betriebsrente: rente?.betriebsrente ?? 0,
      privateRente: rente?.privateRente ?? 0,
      rentenanpassungen: rentenanpassungenVon(anpassungen, rolle),
      rentenfreibetragBescheid: rente?.rentenfreibetrag,
      ertragsanteil: rente?.ertragsanteil ?? 0,
      lohnVorlaeufig: l?.vorlaeufig ?? false,
      steuerklasse: s?.steuerklasse,
      lohnersatz: s?.lohnersatz,
      mehrereArbeitgeber: s?.mehrereArbeitgeber ?? false,
      freibetrag: s?.freibetrag ?? false,
      kapitalertraege: s?.kapitalertraege,
      kapitalertragsteuer: s?.kapitalertragsteuer,
    );
  }

  static DateTime? regelaltersrenteVon(PersonZeile? person) {
    final geburtsdatum = person?.geburtsdatum;
    return geburtsdatum == null ? null : regelaltersrenteAb(geburtsdatum);
  }

  bool person2BenutztIn(int jahr, PersonZeile? person) => person2Benutzt(
    name: person?.name ?? steuerPerson2,
    geburtsdatum: person?.geburtsdatum,
    hatIrgendeineAngabe: personenangaben(
      jahr,
      person,
      steuerPerson2,
      status: person?.status ?? statusArbeitnehmer,
      kirchenmitglied: person?.kirchensteuer ?? false,
    ).hatIrgendeineAngabe(
      jahr,
      hatBeleg: Belegauswertung(belege, jahr).hatBeleg(Belegperson.person2),
    ) ||
        // Auch eine Rate, die nicht angerechnet wird: Es gibt die Person.
        raten.any((r) => r.steuerjahr == jahr && r.person == Belegperson.person2),
  );

  /// Was ohne festgehaltene Zeile für das Jahr gilt. Mit [form], [kinder] und
  /// [person] so, als wären diese Angaben schon gespeichert.
  ({Jahresangaben angaben, bool formAngenommen}) ohneZeile(
    int jahr, {
    Steuerform? form,
    int? kinder,
    ({int id, PersonenCompanion daten})? person,
  }) {
    final dann = [
      for (final p in personen)
        person != null && p.id == person.id ? p.copyWithCompanion(person.daten) : p,
    ];
    final person1 = _person(dann, steuerPerson1);
    final person2 = _person(dann, steuerPerson2);
    final geltend = form != null
        ? (form: form, angenommen: false)
        : steuerformFuer(
            festgehalten: null,
            zusammenveranlagung:
                _einstellung(Einstellung.zusammenveranlagung) != zusammenveranlagungNein,
            haushaltsform: _einstellung(Einstellung.haushaltsform),
            person2Benutzt: person2BenutztIn(jahr, person2),
          );
    return (
      angaben: Jahresangaben(
        form: geltend.form,
        kinder: kinder ?? int.tryParse(_einstellung(Einstellung.anzahlKinder)) ?? 0,
        status1: person1?.status ?? statusArbeitnehmer,
        status2: person2?.status ?? statusArbeitnehmer,
        kirche1: person1?.kirchensteuer ?? false,
        kirche2: person2?.kirchensteuer ?? false,
      ),
      formAngenommen: geltend.angenommen,
    );
  }

  /// Die Angaben des Jahres: alle sechs Werte aus der festgehaltenen Zeile oder
  /// alle aus dem, was heute gilt – nie gemischt.
  Jahresstand stand(int jahr) {
    if (festgehalten(jahr) case (:final zeile, :final form)) {
      return (
        angaben: Jahresangaben(
          form: form,
          kinder: zeile.kinder,
          status1: zeile.status1,
          status2: zeile.status2,
          kirche1: zeile.kirchensteuer1,
          kirche2: zeile.kirchensteuer2,
        ),
        formAngenommen: false,
        herkunft: zeile.herkunft,
        festgehaltenAm: zeile.festgehaltenAm,
      );
    }
    final heute = ohneZeile(jahr);
    return (
      angaben: heute.angaben,
      formAngenommen: heute.formAngenommen,
      herkunft: null,
      festgehaltenAm: null,
    );
  }
}

/// Die Ströme hinter [_Angabenquellen].
List<AsyncValue<Object?>> _angabenstroeme(Ref ref) => [
  ref.watch(personenProvider),
  ref.watch(einstellungenProvider),
  ref.watch(_haushalteProvider),
  ref.watch(_angabenProvider),
  ref.watch(_steuerpersonenProvider),
  ref.watch(_belegeProvider),
  ref.watch(rentenangabenProvider),
  ref.watch(rentenanpassungenProvider),
  ref.watch(vorauszahlungenProvider),
];

/// Behält beim Neuladen den alten Wert, damit die Schätzung stehen bleibt.
final _angabenquellenProvider = Provider<AsyncValue<_Angabenquellen>>(
  (ref) =>
      nochNicht<_Angabenquellen>(_angabenstroeme(ref)) ??
      AsyncData(
        _Angabenquellen(
          personen: ref.watch(personenProvider).requireValue,
          einstellungen: ref.watch(einstellungenProvider).requireValue,
          haushalte: ref.watch(_haushalteProvider).requireValue,
          lohn: ref.watch(_angabenProvider).requireValue,
          steuerpersonen: ref.watch(_steuerpersonenProvider).requireValue,
          belege: ref.watch(_belegeProvider).requireValue,
          renten: ref.watch(rentenangabenProvider).requireValue,
          anpassungen: ref.watch(rentenanpassungenProvider).requireValue,
          raten: ref.watch(vorauszahlungenProvider).requireValue,
        ),
      ),
);

/// Dasselbe, lädt aber auch, solange eine Quelle neu lädt: Nach diesen Angaben
/// wird geschrieben.
final _frischeAngabenquellenProvider = Provider<AsyncValue<_Angabenquellen>>(
  (ref) =>
      nochNichtFrisch<_Angabenquellen>(_angabenstroeme(ref)) ??
      ref.watch(_angabenquellenProvider),
);

/// Die Angaben eines Steuerjahres – Art der Erklärung, Kinder, Status und
/// Kirche beider Personen: die festgehaltenen, sonst was heute gilt. Wer
/// wissen will, was in einem Jahr gilt, liest nur hier.
final jahresangabenProvider = Provider.family<AsyncValue<Jahresstand>, int>(
  (ref, jahr) => ref.watch(_frischeAngabenquellenProvider).whenData((q) => q.stand(jahr)),
);

/// Die Form eines Steuerjahres und ob sie nur angenommen ist, für Karten und
/// Termine. Behält beim Neuladen den alten Wert; was danach Angaben schreibt,
/// liest [jahresangabenProvider].
final jahresformProvider = Provider.family<AsyncValue<Formergebnis>, int>(
  (ref, jahr) => ref.watch(_angabenquellenProvider).whenData((q) {
    final stand = q.stand(jahr);
    return (form: stand.angaben.form, angenommen: stand.formAngenommen);
  }),
);

/// Was für ein Steuerjahr ohne festgehaltene Zeile gälte.
final jahresangabenOhneZeileProvider = Provider.family<AsyncValue<Jahresangaben>, int>(
  (ref, jahr) =>
      ref.watch(_frischeAngabenquellenProvider).whenData((q) => q.ohneZeile(jahr).angaben),
);

/// Eine Momentaufnahme aller Quellen, aus denen die Rückfrage zu früheren
/// Jahren entsteht: Welche Jahre änderten sich, wenn Einstellungen oder
/// Personen andere wären?
class Jahresangabenquellen {
  Jahresangabenquellen._(
    this._quellen, {
    required this.jahreMitDaten,
    required this.jahreMitStand,
  });

  final _Angabenquellen _quellen;

  /// Jahre mit Arbeitslohn, Lohnersatz, einem Beleg – auch einem automatischen –
  /// oder einem eingetragenen Kapitalbetrag, die Jahre einer Vorauszahlung und
  /// die, in denen ihre Kirchensteuer als Sonderausgabe zählt, dazu die Jahre
  /// mit einer offenen Erklärung. Ein Jahr, das sich nicht rechnen lässt, zählt
  /// vorsichtig mit: Ob dort etwas offen ist, steht nicht fest.
  final Set<int> jahreMitDaten;

  /// Jahre, in denen eine Erklärung einen eigenen Stand hat oder das frühere
  /// Häkchen gilt. Ein Stand allein aus dem Jahresabschluss zählt nicht.
  final Set<int> jahreMitStand;

  /// Jahre, für die Angaben festgehalten sind, aufsteigend.
  List<int> get festgehalteneJahre => [
    for (final h in _quellen.haushalte)
      if (_quellen.festgehalten(h.steuerjahr) != null) h.steuerjahr,
  ]..sort();

  Jahresstand stand(int jahr) => _quellen.stand(jahr);

  /// Was ohne festgehaltene Zeile gälte, auf Wunsch mit gedachten neuen Angaben.
  Jahresangaben ohneZeile(
    int jahr, {
    Steuerform? form,
    int? kinder,
    ({int id, PersonenCompanion daten})? person,
  }) => _quellen.ohneZeile(jahr, form: form, kinder: kinder, person: person).angaben;

  /// Die Jahre bis [laufendesJahr], deren Angaben sich mit den gedachten neuen
  /// verschieben würden; [ohneJahr] ist das gerade bearbeitete.
  List<BetroffenesJahr> betroffen({
    required int laufendesJahr,
    Steuerform? form,
    int? kinder,
    ({int id, PersonenCompanion daten})? person,
    int? ohneJahr,
  }) => betroffeneJahre(
    jahreMitDaten: jahreMitDaten,
    jahreMitStand: jahreMitStand,
    jahreMitZeile: festgehalteneJahre.toSet(),
    vorher: ohneZeile,
    nachher: (jahr) => ohneZeile(jahr, form: form, kinder: kinder, person: person),
    laufendesJahr: laufendesJahr,
    ohneJahr: ohneJahr,
  );
}

/// Lädt, bis jede Quelle frisch gelesen und jedes Jahr mit Terminen gerechnet
/// oder gescheitert ist. Wer hiervon abhängt, darf keine Angaben eines Jahres
/// liefern: Die offenen Erklärungen entstehen selbst daraus.
final jahresangabenquellenProvider = Provider<AsyncValue<Jahresangabenquellen>>((ref) {
  final angaben = ref.watch(_frischeAngabenquellenProvider);
  final steuerjahre = ref.watch(_steuerjahreProvider);
  final paragraf35a = ref.watch(paragraf35aStaendeProvider);
  final erklaerungen = ref.watch(steuererklaerungenProvider);
  final haken = ref.watch(erledigteTermineProvider);
  final archivjahre = ref.watch(archivjahreProvider);
  final posten = ref.watch(abrechnungenProvider);
  final zustaende = ref.watch(postenzustaendeProvider);
  final offene = ref.watch(offeneErklaerungenProvider);
  final offen = nochNichtFrisch<Jahresangabenquellen>([
    angaben,
    steuerjahre,
    paragraf35a,
    erklaerungen,
    haken,
    archivjahre,
    posten,
    zustaende,
    offene,
  ]);
  if (offen != null) return offen;
  if (!offene.requireValue.vollstaendig) return const AsyncLoading();
  // Nur ein Rechenfehler zählt vorsichtig als Jahr. Ließ sich etwas nicht lesen,
  // ist über die Jahre nichts bekannt.
  for (final jahr in offene.requireValue.fehler.keys) {
    final gelesen = nochNichtFrisch<Jahresangabenquellen>([
      ref.watch(steuerquellenProvider(jahr)),
    ]);
    if (gelesen != null) return gelesen;
  }

  final q = angaben.requireValue;
  return AsyncData(
    Jahresangabenquellen._(
      q,
      jahreMitDaten: {
        for (final l in q.lohn)
          if (l.bruttolohn > 0) l.steuerjahr,
        for (final p in q.steuerpersonen)
          if ((p.lohnersatz ?? 0) > 0 || p.kapitalertraege != null || p.kapitalertragsteuer != null)
            p.steuerjahr,
        for (final s in steuerjahre.requireValue)
          if (s.kapitalertraege != null || s.kapitalertragsteuer != 0) s.steuerjahr,
        for (final b in q.belege) b.steuerjahr,
        for (final b in _belegeAusNebenkosten(paragraf35a.requireValue)) b.steuerjahr,
        for (final r in q.raten) ...[
          r.steuerjahr,
          if (r.betraege.kirchensteuer > 0) (r.bezahltAm ?? r.zahltag).year,
        ],
        for (final e in offene.requireValue.offen) e.schluessel.steuerjahr,
        ...offene.requireValue.fehler.keys,
      },
      jahreMitStand: jahreMitStand(erklaerungen.requireValue, haken.requireValue),
    ),
  );
});

/// Alle Ströme, aus denen [jahresangabenquellenProvider] am Ende entsteht.
List<StreamProvider<Object?>> _quellstroeme() => [
  personenProvider,
  einstellungenProvider,
  _haushalteProvider,
  _angabenProvider,
  _steuerpersonenProvider,
  _belegeProvider,
  rentenangabenProvider,
  rentenanpassungenProvider,
  vorauszahlungenProvider,
  _steuerjahreProvider,
  steuererklaerungenProvider,
  erledigteTermineProvider,
  archivjahreProvider,
  abrechnungenProvider,
  postenzeilenProvider(Postenart.einnahme),
  betragsstaendeProvider(Postenart.einnahme),
  intervalleProvider,
  parameterzeilenProvider,
  ...nebenkostenstroeme,
];

/// Liest alles für die Rückfrage frisch und wartet auf den vollständigen Wert
/// von [jahresangabenquellenProvider]. Scheitert eine Quelle, endet das Future
/// mit ihrem Fehler – „nicht lesbar“ heißt nie „keine Jahre betroffen“. Der
/// nächste Aufruf liest sie neu; der alte Fehler zählt dann nicht mehr.
Future<Jahresangabenquellen> jahresangabenquellenLesen(WidgetRef ref) async {
  // Am Container und nicht am Widget: Ein Dialog hinter einem anderen Fenster
  // hört sonst nicht mehr zu, und das Future endete nie.
  final container = ProviderScope.containerOf(ref.context, listen: false);
  final abos = <ProviderSubscription<Object?>>[];

  Future<T> warte<T>(
    ProviderListenable<AsyncValue<T>> quelle,
    bool Function(AsyncValue<T> wert) fertig,
  ) {
    final ergebnis = Completer<T>();
    abos.add(
      container.listen<AsyncValue<T>>(quelle, (_, wert) {
        if (ergebnis.isCompleted || !fertig(wert)) return;
        if (wert.hasError) {
          ergebnis.completeError(wert.error!, wert.stackTrace);
        } else {
          ergebnis.complete(wert.requireValue);
        }
      }, fireImmediately: true),
    );
    return ergebnis.future;
  }

  // Ein Strom, dem niemand zuhört, steht still und lieferte zuerst seinen alten
  // Wert – ein inzwischen eingetragenes Jahr fehlte dann in der Rückfrage.
  final gescheitert = <StreamProvider<Object?>, Object>{};
  for (final strom in _quellstroeme()) {
    if (container.read(strom).error case final fehler?) gescheitert[strom] = fehler;
    container.invalidate(strom);
  }
  try {
    // Ein Strom behält beim Neuladen auch seinen alten Fehler. Erst wenn er
    // einen Wert oder einen neuen Fehler hat, sagen die Anbieter dahinter etwas.
    // An „lädt“ allein ist das nicht zu sehen: Riverpod versucht es nach einer
    // Ausnahme von selbst wieder und meldet so lange beides.
    if (gescheitert.isNotEmpty) {
      await Future.wait([
        for (final MapEntry(key: strom, value: alt) in gescheitert.entries)
          warte(strom, (wert) => !wert.isLoading || wert.hasError && !identical(wert.error, alt)),
      ]);
    }
    return await warte(
      jahresangabenquellenProvider,
      (wert) => wert.hasError || wert.hasValue && !wert.isLoading,
    );
  } finally {
    for (final abo in abos) {
      abo.close();
    }
  }
}

/// Die Steuerschätzung eines Jahres mit allem, was die Oberfläche dazu zeigt.
class Steueruebersicht {
  const Steueruebersicht({
    required this.schaetzung,
    required this.jahresstand,
    required this.person2Benutzt,
    required this.namen,
    required this.lohn,
    required this.lohnVorjahr,
    required this.steuerklassenVorjahr,
    required this.steuerpersonen,
    required this.renten,
    required this.rentenanpassungen,
    required this.regelaltersrente,
    required this.kapitalertraegeAusEinnahmen,
    required this.kapitalertraegeAnteilig,
    required this.kapitalertraegeEigene,
    required this.parameter,
  });

  final Steuerschaetzung schaetzung;

  /// Die Angaben des Jahres, mit denen gerechnet ist, und ob sie festgehalten
  /// oder angenommen sind.
  final Jahresstand jahresstand;

  /// Ob über Person 2 etwas bekannt ist: ein eigener Name, ein Geburtsdatum
  /// oder irgendeine Angabe im Steuerjahr.
  final bool person2Benutzt;

  /// Anzeigenamen von Person 1 und Person 2.
  final (String, String) namen;

  /// Die gespeicherten Lohnangaben des Steuerjahres; `null`, solange für die
  /// Person nichts erfasst ist.
  final (SteuerangabenZeile?, SteuerangabenZeile?) lohn;

  /// Dasselbe für das Jahr davor.
  final (SteuerangabenZeile?, SteuerangabenZeile?) lohnVorjahr;

  /// Die Steuerklasse des Vorjahres für den Vorschlag im Dialog „Arbeitslohn“ –
  /// aus der gespeicherten Zeile, also auch dann, wenn sich das Vorjahr nicht
  /// rechnen lässt.
  final (String?, String?) steuerklassenVorjahr;

  /// Steuerklasse, Lohnersatz, eigene Kapitalbeträge und was sonst je Person
  /// zum Steuerjahr gehört; `null`, solange für sie nichts erfasst ist.
  final (SteuerpersonZeile?, SteuerpersonZeile?) steuerpersonen;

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

  /// Wessen Angaben in diesem Jahr überhaupt eingehen können.
  bool _rechnet(Belegperson person) =>
      person == Belegperson.person1 || schaetzung.form != Steuerform.allein;

  /// Ob es für das Jahr Arbeitslohn oder Renten gibt – ohne sie sagt die
  /// Schätzung nichts aus. Gibt nur eine Person im Haushalt eine Erklärung ab,
  /// zählt allein sie.
  bool get hatEinkuenfte => [
    schaetzung.person1,
    if (_rechnet(Belegperson.person2)) schaetzung.person2,
  ].any((p) => p.angaben.bruttolohn + p.rentenImJahr > 0);

  bool get zweiErklaerungen => schaetzung.form.zweiErklaerungen;

  /// Niemand hat die Art der Erklärung gewählt; die App hat sie angenommen.
  bool get formAngenommen => jahresstand.formAngenommen;

  /// Person 2 kommt nicht vor, weil „eine Person“ gewählt oder festgehalten
  /// ist. Bei einer bloßen Annahme bleibt sie stehen – sonst ließe sich für sie
  /// nichts eintragen.
  bool get ohnePerson2 => schaetzung.form == Steuerform.allein && !formAngenommen;

  /// Gerechnet wird eine gemeinsame Erklärung, über Person 2 ist aber nichts
  /// bekannt. Die App weist darauf hin und stellt nichts um.
  bool get zusammenOhnePerson2 => schaetzung.form == Steuerform.zusammen && !person2Benutzt;

  /// Ob der Arbeitslohn von Person 1 und Person 2 noch vorläufig ist.
  (bool, bool) get lohnVorlaeufig {
    bool vorlaeufig(Belegperson person, Personenergebnis p) =>
        _rechnet(person) && p.angaben.lohnVorlaeufig && p.angaben.bruttolohn > 0;
    return (
      vorlaeufig(Belegperson.person1, schaetzung.person1),
      vorlaeufig(Belegperson.person2, schaetzung.person2),
    );
  }

  /// Ob der Arbeitslohn von Person 1 und Person 2 vermutlich noch fehlt: Kein
  /// Lohnbetrag ist eingetragen, und entweder gab es im Vorjahr Lohn, oder die
  /// Person ist Arbeitnehmer ohne Renten, und das Jahr hat sonst Einkünfte. Ist
  /// über Person 2 nichts bekannt ([zusammenOhnePerson2]), genügt der Hinweis
  /// darauf; fehlender Lohn wird für sie dann nicht gemeldet.
  (bool, bool) get lohnFehlt {
    bool fehlt(Belegperson person, Personenergebnis p, SteuerangabenZeile? vorjahr) =>
        _rechnet(person) &&
        ohneLohnbetraege(p.angaben) &&
        ((vorjahr?.bruttolohn ?? 0) > 0 ||
            p.angaben.status == statusArbeitnehmer &&
                p.rentenImJahr == 0 &&
                schaetzung.jahrHatEinkuenfte);
    return (
      fehlt(Belegperson.person1, schaetzung.person1, lohnVorjahr.$1),
      !zusammenOhnePerson2 &&
          fehlt(Belegperson.person2, schaetzung.person2, lohnVorjahr.$2),
    );
  }

  /// Ob bei einer gezeigten Person mit gesetzlicher Rente im Steuerjahr der
  /// höhere Pflegebeitrag für Kinderlose nur angenommen ist.
  bool get pflegebeitragAngenommen => [
    schaetzung.person1,
    if (!ohnePerson2) schaetzung.person2,
  ].any(
    (p) =>
        p.gesetzlicheRente > 0 && p.pflegebeitragsgrund == Pflegebeitragsgrund.kinderlosAngenommen,
  );

  /// Der zuletzt beschlossene Grundfreibetrag; `null`, wenn die Schätzung schon
  /// mit einem beschlossenen rechnet.
  double? get grundfreibetragBeschlossen => parameter.zuletztBeschlossen['P_GFB'];

  /// Anzeigename für die Person eines Belegs.
  String personenname(Belegperson person) => switch (person) {
    Belegperson.person1 => namen.$1,
    Belegperson.person2 => namen.$2,
    Belegperson.gemeinsam => Belegperson.gemeinsam.bezeichnung,
  };
}

/// Die Belege, die sich aus den Nebenkostenabrechnungen ergeben: Kosten nach
/// § 35a, datiert auf den Zugang oder den Beschluss der Abrechnung. Sobald sie
/// festgehalten sind, gibt es sie nicht mehr – auch dann nicht, wenn die
/// festgehaltenen Belege gelöscht wurden.
List<Steuerbeleg> _belegeAusNebenkosten(List<Paragraf35aStand> staende) => [
      for (final stand in staende)
        if (stand.automatisch)
          for (final (:art, :betrag) in stand.betraege)
            if (belegtexte35a(art) case (:final beschreibung, :final kategorie))
              Steuerbeleg(
                datum: stand.stichtag!,
                beschreibung: beschreibung,
                kategorie: kategorie,
                person: Belegperson.gemeinsam,
                betrag: betrag,
                notiz: notizAusNebenkosten,
                automatisch: true,
                anzeigezusatz: _anzeigezusatz(stand, staende),
                abrechnungId: stand.abrechnungId,
              ),
    ];

/// Woher die Beträge aus [stand] sind: die Wohnung und, wenn im selben Jahr noch
/// eine Abrechnung dieser Wohnung zählt, auch der Name.
String _anzeigezusatz(Paragraf35aStand stand, List<Paragraf35aStand> staende) {
  final gleiche = staende.where((s) =>
      s.automatisch && s.wohnung == stand.wohnung && s.stichtag!.year == stand.stichtag!.year);
  return [
    ?stand.wohnung,
    if (gleiche.length > 1) stand.name,
    if (stand.vorbelegtMitQuote) text35aVorbelegt,
  ].join(' · ');
}

/// Ob alles frisch gelesen ist, womit [steueruebersichtFuerProvider] ein Jahr
/// rechnet: Ein Fehler hier ist ein Lesefehler. Hat nur die Übersicht einen,
/// lässt sich das Jahr nicht rechnen, etwa weil ein Steuerparameter fehlt.
/// Anders als die Übersicht lädt dies auch beim Neuladen.
final steuerquellenProvider = Provider.family<AsyncValue<void>, int>((ref, jahr) {
  final offen = nochNichtFrisch<void>([
    ..._angabenstroeme(ref),
    ref.watch(_steuerjahreProvider),
    // Die Übersicht der Einnahmen und die Parameter des Jahres behalten beim
    // Neuladen ihren alten Wert; erst ihre Ströme sagen, wann es so weit ist.
    ref.watch(postenzeilenProvider(Postenart.einnahme)),
    ref.watch(betragsstaendeProvider(Postenart.einnahme)),
    ref.watch(intervalleProvider),
    ref.watch(parameterzeilenProvider),
    ref.watch(postenuebersichtProvider(Postenart.einnahme)),
    ref.watch(paragraf35aStaendeProvider),
    ref.watch(parameterjahrProvider(jahr)),
  ]);
  return offen ?? const AsyncData(null);
});

/// Die Steuerschätzung für ein beliebiges Jahr.
final steueruebersichtFuerProvider = Provider.family<AsyncValue<Steueruebersicht>, int>((
  ref,
  jahr,
) {
  final angaben = ref.watch(_angabenquellenProvider);
  final steuerjahre = ref.watch(_steuerjahreProvider);
  final einnahmen = ref.watch(postenuebersichtProvider(Postenart.einnahme));
  final intervalle = ref.watch(intervalleProvider);
  final nebenkosten = ref.watch(nebenkostenuebersichtProvider);
  final parameter = ref.watch(parameterjahrProvider(jahr));
  final stichtag = ref.watch(stichtagProvider);
  final offen = nochNicht<Steueruebersicht>([
    angaben,
    steuerjahre,
    einnahmen,
    intervalle,
    nebenkosten,
    parameter,
    for (final a in nebenkosten.value?.lesbare ?? const <Nebenkostenuebersicht>[]) a.paragraf35a,
  ]);
  if (offen != null) return offen;
  if (nebenkosten.requireValue.nichtLesbare.firstOrNull case final erste?) {
    return AsyncError(erste.fehler, StackTrace.current);
  }
  final paragraf35a = [
    for (final a in nebenkosten.requireValue.lesbare) a.paragraf35a.requireValue,
  ];
  final wohnungZuBeleg = {
    for (final s in paragraf35a)
      for (final b in s.belege) b.id: ?s.wohnung,
  };
  final q = angaben.requireValue;
  final stand = q.stand(jahr);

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
        posten: posten.id,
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

  // Gespeicherte Belege kommen neueste zuerst; die automatischen reihen sich
  // nach ihrem Datum ein.
  final alle =
      [
        for (final b in q.belege)
          if (wohnungZuBeleg[b.id] case final wohnung?) b.mitAnzeigezusatz(wohnung) else b,
        ..._belegeAusNebenkosten(paragraf35a),
      ].indexed.toList()..sort((a, b) {
        final nachDatum = b.$2.datum.compareTo(a.$2.datum);
        return nachDatum != 0 ? nachDatum : a.$1.compareTo(b.$1);
      });

  try {
    final satz = parameter.requireValue.satz;
    for (final schluessel in _erklaerteParameter) {
      satz.wert(schluessel);
    }
    final werte = stand.angaben;
    final schaetzung = Steuerschaetzung.berechne(
      haushalt: Haushaltsangaben(
        steuerjahr: jahr,
        form: werte.form,
        kinder: werte.kinder,
        kapitalertraege: haushalt?.kapitalertraege ?? ausEinnahmen,
        einbehalteneKapitalertragsteuer: haushalt?.kapitalertragsteuer ?? 0,
      ),
      person1: q.personenangaben(
        jahr,
        q.person(steuerPerson1),
        steuerPerson1,
        status: werte.status1,
        kirchenmitglied: werte.kirche1,
      ),
      person2: q.personenangaben(
        jahr,
        q.person(steuerPerson2),
        steuerPerson2,
        status: werte.status2,
        kirchenmitglied: werte.kirche2,
      ),
      belege: [for (final (_, b) in alle) b],
      parameter: satz,
      // Ein beschädigter Betrag scheitert hier und damit nur in diesem Jahr.
      raten: ratenlage(
        q.raten,
        jahr: jahr,
        formVon: (j) => q.stand(j).angaben.form,
        stichtag: stichtag,
      ),
    );
    // Ein leerer Text ist keine Steuerklasse und kein Vorschlag.
    String? klasseVorjahr(String rolle) {
      final klasse = q.steuerpersonVon(jahr - 1, rolle)?.steuerklasse;
      return klasse == null || klasse.isEmpty ? null : klasse;
    }

    final uebersicht = Steueruebersicht(
      schaetzung: schaetzung,
      jahresstand: stand,
      person2Benutzt: q.person2BenutztIn(jahr, q.person(steuerPerson2)),
      namen: ref.watch(personennamenProvider),
      lohn: (q.lohnVon(jahr, steuerPerson1), q.lohnVon(jahr, steuerPerson2)),
      lohnVorjahr: (q.lohnVon(jahr - 1, steuerPerson1), q.lohnVon(jahr - 1, steuerPerson2)),
      steuerklassenVorjahr: (klasseVorjahr(steuerPerson1), klasseVorjahr(steuerPerson2)),
      steuerpersonen: (
        q.steuerpersonVon(jahr, steuerPerson1),
        q.steuerpersonVon(jahr, steuerPerson2),
      ),
      renten: (q.renteVon(steuerPerson1), q.renteVon(steuerPerson2)),
      rentenanpassungen: q.anpassungen,
      regelaltersrente: (
        _Angabenquellen.regelaltersrenteVon(q.person(steuerPerson1)),
        _Angabenquellen.regelaltersrenteVon(q.person(steuerPerson2)),
      ),
      kapitalertraegeAusEinnahmen: ausEinnahmen,
      kapitalertraegeAnteilig: anteilig,
      kapitalertraegeEigene: haushalt?.kapitalertraege,
      parameter: parameter.requireValue,
    );
    // Rechnet jede Erklärung einmal ganz durch, auch eine, die nicht zählt:
    // Tarif, Solidaritätszuschlag, Abgabepflicht und Frist. Fehlt ein Parameter,
    // fällt es hier auf und nicht erst beim Zeichnen.
    for (final e in schaetzung.erklaerungen) {
      final pflicht = pruefePflicht(
        e,
        grundfreibetragBeschlossen: uebersicht.grundfreibetragBeschlossen,
      );
      final frist = abgabefrist(steuerjahr: jahr, lage: pflicht.lage);
      if (e.erstattung.isNaN || frist != null && frist.year <= jahr) {
        throw StateError('Die Steuerschätzung für $jahr ergibt keinen Wert');
      }
    }
    return AsyncData(uebersicht);
  } on StateError catch (fehler, spur) {
    // Ein Steuerparameter fehlt in den Einstellungen.
    return AsyncError(fehler, spur);
  } on UnsupportedError catch (fehler, spur) {
    // Ein gespeicherter Betrag ist unendlich und lässt sich nicht runden. Das
    // betrifft nur dieses Jahr.
    return AsyncError(fehler, spur);
  }
});

/// Die Steuerschätzung des gewählten Steuerjahres.
final steueruebersichtProvider = Provider<AsyncValue<Steueruebersicht>>((ref) {
  final jahr = ref.watch(steuerjahrProvider);
  if (jahr == null) {
    // Die Angaben hängen nicht am Jahr und laden schon, während die
    // Einstellungen noch sagen müssen, welches gemeint ist.
    ref.watch(_angabenquellenProvider);
    return const AsyncLoading();
  }
  return ref.watch(steueruebersichtFuerProvider(jahr));
});

/// Woraus ein Steuerbeleg entstanden ist: eine Buchung des Haushaltsbuchs oder
/// eine Vertragszahlung, wie sie heute gespeichert ist.
sealed class Belegquelle {
  const Belegquelle();

  int get id;
  DateTime get datum;
  double get betrag;
}

class Buchungsquelle extends Belegquelle {
  const Buchungsquelle(this.buchung);

  final BuchungZeile buchung;

  @override
  int get id => buchung.id;

  @override
  DateTime get datum => buchung.datum;

  @override
  double get betrag => buchung.betrag;
}

/// Der Name des Vertrags steht als Zuordnung an der [zahlung].
class Zahlungsquelle extends Belegquelle {
  const Zahlungsquelle(this.zahlung);

  final ZahlungZeile zahlung;

  @override
  int get id => zahlung.id;

  @override
  DateTime get datum => zahlung.datum;

  @override
  double get betrag => zahlung.betrag;
}

/// Welcher gespeicherte Steuerbeleg zu welcher Buchung oder Zahlung gehört. Ein
/// Verweis ins Leere kommt nicht vor: Der Beleg steht dann nur in [alle].
class Belegquellen {
  const Belegquellen({
    required this.quelleZuBeleg,
    required this.belegZuBuchung,
    required this.belegZuZahlung,
    required this.alle,
  });

  /// Die Quelle je Nummer eines Belegs; Belege ohne Quelle fehlen.
  final Map<int, Belegquelle> quelleZuBeleg;

  /// Der Beleg je Nummer einer Buchung und je Nummer einer Zahlung – bei
  /// mehreren der mit der kleinsten Nummer.
  final Map<int, Steuerbeleg> belegZuBuchung;
  final Map<int, Steuerbeleg> belegZuZahlung;

  /// Alle gespeicherten Belege über alle Jahre, neueste zuerst.
  final List<Steuerbeleg> alle;

  /// Wie viele Belege zu den Zahlungen mit den Nummern [ids] gehören – auch
  /// mehrere zur selben Zahlung zählen einzeln.
  int zahlZuZahlungen(Iterable<int> ids) {
    final nummern = ids.toSet();
    return quelleZuBeleg.values
        .where((q) => q is Zahlungsquelle && nummern.contains(q.id))
        .length;
  }
}

/// Die Verbindung der gespeicherten Belege zu Buchungen und Zahlungen. Lädt
/// auch, solange eine Quelle neu lädt: Nach diesen Nummern wird geschrieben.
/// Hat eine Weile niemand zugehört, kommt trotzdem zuerst der alte Stand und
/// gleich danach der neue – wer nur einmal liest, verwirft vorher die Ströme.
///
/// Die Schätzung hängt nicht daran: Sind die Buchungen oder Zahlungen nicht
/// lesbar, bleibt sie stehen. Ebenso fehlen hier die Belege aus der laufenden
/// Nebenkostenabrechnung ([automatischeBelegeProvider]) – ein Fehler dort soll
/// Haushaltsbuch und Verträge nicht berühren.
final belegquellenProvider = Provider<AsyncValue<Belegquellen>>((ref) {
  final belege = ref.watch(_belegeProvider);
  final buchungen = ref.watch(buchungenProvider);
  final zahlungen = ref.watch(alleZahlungenProvider);
  final offen = nochNichtFrisch<Belegquellen>([belege, buchungen, zahlungen]);
  if (offen != null) return offen;

  final buchungZuNummer = {for (final b in buchungen.requireValue) b.id: b};
  final zahlungZuNummer = {for (final z in zahlungen.requireValue) z.id: z};
  final quelleZuBeleg = <int, Belegquelle>{};
  final belegZuBuchung = <int, Steuerbeleg>{};
  final belegZuZahlung = <int, Steuerbeleg>{};
  final alle = <Steuerbeleg>[];
  void merke(Map<int, Steuerbeleg> ziel, int nummer, Steuerbeleg beleg) => ziel.update(
    nummer,
    (bisher) => beleg.id! < bisher.id! ? beleg : bisher,
    ifAbsent: () => beleg,
  );

  for (final zeile in belege.requireValue) {
    final beleg = _belegAus(zeile);
    alle.add(beleg);
    final buchung = buchungZuNummer[zeile.buchungId];
    final zahlung = zahlungZuNummer[zeile.zahlungId];
    switch (lebendeBelegherkunft(zeile, buchung: buchung, zahlung: zahlung)) {
      case belegherkunftBuchung:
        quelleZuBeleg[zeile.id] = Buchungsquelle(buchung!);
        merke(belegZuBuchung, buchung.id, beleg);
      case belegherkunftZahlung:
        quelleZuBeleg[zeile.id] = Zahlungsquelle(zahlung!);
        merke(belegZuZahlung, zahlung.id, beleg);
    }
  }
  return AsyncData(
    Belegquellen(
      quelleZuBeleg: quelleZuBeleg,
      belegZuBuchung: belegZuBuchung,
      belegZuZahlung: belegZuZahlung,
      alle: alle,
    ),
  );
});

/// Die Belege, die sich aus den Nebenkostenabrechnungen ergeben, unabhängig vom
/// Steuerjahr. Lädt auch, solange eine Abrechnung neu lädt.
final automatischeBelegeProvider = Provider<AsyncValue<List<Steuerbeleg>>>(
  (ref) => ref.watch(paragraf35aStaendeProvider).whenData(_belegeAusNebenkosten),
);
