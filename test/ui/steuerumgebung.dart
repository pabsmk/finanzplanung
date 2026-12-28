import 'dart:async';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart' show uhrProvider;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/data/steuer_repository.dart';
import 'package:finanzplanung/data/steuererklaerungen_repository.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;

DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

const p1 = Belegperson.person1;
const p2 = Belegperson.person2;
const gemeinsam = Belegperson.gemeinsam;

/// Reicht [echt] erst weiter, wenn [frei] fertig ist – wie eine Quelle, die
/// noch lädt. Endet [frei] mit einem Fehler, ist die Quelle nicht lesbar.
Stream<T> zurueckgehalten<T>(Stream<T> echt, Future<void> frei) =>
    Stream.fromFuture(frei).asyncExpand((_) => echt);

/// Eine leere Datenbank im Speicher mit den Anbietern der Steuer. Uhr und
/// Stichtag stehen fest; das Planjahr ist 2026.
class Steuerumgebung {
  Steuerumgebung()
      : db = AppDatenbank(NativeDatabase.memory(), uhr: () => DateTime(2026, 12, 3, 8));

  final AppDatenbank db;
  late ProviderContainer container;
  bool _offen = false;

  Future<void> vorbereiten() async {
    await db.setzeEinstellung(Einstellung.planjahr, '2026');
    await db.setzeEinstellung(Einstellung.zusammenveranlagung, 'nein');
  }

  /// Startet die Anbieter mit [stichtag] neu. Mit einer [uhr] kommt der Stichtag
  /// wie in der App von ihr und lässt sich im Lauf verstellen.
  void starte({
    DateTime? stichtag,
    DateTime Function()? uhr,
    List<Override> dazu = const [],
  }) {
    if (_offen) container.dispose();
    _offen = true;
    container = ProviderContainer(overrides: [
      datenbankProvider.overrideWithValue(db),
      if (uhr != null)
        uhrProvider.overrideWithValue(uhr)
      else
        stichtagProvider.overrideWithValue(stichtag ?? tag(2026, 12, 3)),
      ...dazu,
    ]);
  }

  Future<void> schliesse() async {
    if (_offen) container.dispose();
    await db.close();
  }

  Future<T> sobald<T>(ProviderListenable<T> anbieter, bool Function(T wert) passt) {
    final fertig = Completer<T>();
    final abo = container.listen<T>(anbieter, (_, neu) {
      if (!fertig.isCompleted && passt(neu)) fertig.complete(neu);
    }, fireImmediately: true);
    return fertig.future.timeout(const Duration(seconds: 10)).whenComplete(abo.close);
  }

  Future<T> wert<T>(ProviderListenable<AsyncValue<T>> anbieter) async =>
      (await sobald(anbieter, (AsyncValue<T> w) => !w.isLoading && (w.hasValue || w.hasError)))
          .requireValue;

  Future<Object> fehler<T>(ProviderListenable<AsyncValue<T>> anbieter) async =>
      (await sobald(anbieter, (AsyncValue<T> w) => w.hasError)).error!;

  /// Die Einstellungen, gelesen wie in der App.
  Stream<Map<String, String>> einstellungen() => db
      .select(db.einstellungen)
      .watch()
      .map((zeilen) => {for (final z in zeilen) z.schluessel: z.wert});

  // ---- Daten ----

  Future<void> einstellungForm(Steuerform form) => db.transaction(() async {
        await db.setzeEinstellung(
          Einstellung.zusammenveranlagung,
          form == Steuerform.zusammen ? 'ja' : 'nein',
        );
        await db.setzeEinstellung(
          Einstellung.haushaltsform,
          form == Steuerform.zusammen ? '' : form.text,
        );
      });

  Future<void> person(Belegperson wer, PersonenCompanion daten) =>
      (db.update(db.personen)..where((p) => p.person.equals(wer.bezeichnung))).write(daten);

  Future<void> namen() async {
    await person(p1, const PersonenCompanion(name: Value('Markus')));
    await person(p2, const PersonenCompanion(name: Value('Petra')));
  }

  /// Arbeitslohn mit einbehaltener Lohnsteuer.
  Future<void> lohn(
    int jahr,
    Belegperson wer, {
    double brutto = 40000,
    double steuer = 6000,
    bool? vorlaeufig,
  }) =>
      db.into(db.steuerangaben).insertOnConflictUpdate(SteuerangabenCompanion.insert(
            steuerjahr: jahr,
            person: wer.bezeichnung,
            bruttolohn: Value(brutto),
            lohnsteuer: Value(steuer),
            vorlaeufig: Value(vorlaeufig),
          ));

  Future<void> steuerperson(int jahr, Belegperson wer, SteuerpersonenCompanion daten) =>
      db.into(db.steuerpersonen).insert(daten.copyWith(
            steuerjahr: Value(jahr),
            person: Value(wer.bezeichnung),
          ));

  Future<int> beleg(
    DateTime datum,
    double betrag, {
    Belegperson wer = gemeinsam,
    String kategorie = 'Handwerkerleistungen (Arbeitskosten)',
    int? steuerjahr,
  }) =>
      db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
            datum: datum,
            beschreibung: 'Beleg',
            steuerkategorie: kategorie,
            person: Value(wer.bezeichnung),
            betrag: betrag,
            steuerjahr: Value(steuerjahr),
          ));

  Future<void> haushalt(
    int jahr,
    String form, {
    int kinder = 0,
    String status1 = 'Arbeitnehmer',
    String status2 = 'Arbeitnehmer',
    bool kirche1 = false,
    bool kirche2 = false,
  }) =>
      db.into(db.steuerhaushalte).insert(SteuerhaushalteCompanion.insert(
            steuerjahr: Value(jahr),
            form: form,
            kinder: kinder,
            status1: status1,
            status2: status2,
            kirchensteuer1: kirche1,
            kirchensteuer2: kirche2,
            herkunft: 'abgabe',
            festgehaltenAm: tag(2027, 3, 1),
          ));

  Future<void> erklaerung(int jahr, Belegperson wer, SteuererklaerungenCompanion daten) =>
      db.into(db.steuererklaerungen).insert(daten.copyWith(
            steuerjahr: Value(jahr),
            person: Value(wer.bezeichnung),
          ));

  Future<void> bescheid(
    int jahr,
    Belegperson wer,
    double ergebnis, {
    DateTime? vom,
    int? postenId,
  }) =>
      erklaerung(
        jahr,
        wer,
        SteuererklaerungenCompanion(
          bescheidVom: Value(vom ?? tag(2027, 5, 5)),
          bescheidErgebnis: Value(ergebnis),
          abrechnungId: Value(postenId),
        ),
      );

  /// Eine Vorauszahlung; ihr Steuerjahr ist ohne Angabe das der Fälligkeit.
  Future<int> rate(
    DateTime faelligAm, {
    int? steuerjahr,
    Belegperson wer = p1,
    double einkommensteuer = 250,
    double soli = 5,
    double kirchensteuer = 20,
    DateTime? bezahltAm,
    int? ausgabeId,
  }) =>
      db.into(db.steuervorauszahlungen).insert(SteuervorauszahlungenCompanion.insert(
            steuerjahr: steuerjahr ?? faelligAm.year,
            person: wer.bezeichnung,
            faelligAm: faelligAm,
            einkommensteuer: Value(einkommensteuer),
            soli: Value(soli),
            kirchensteuer: Value(kirchensteuer),
            bezahltAm: Value(bezahltAm),
            ausgabeId: Value(ausgabeId),
          ));

  Future<void> haken(int jahr, DateTime am, {String notiz = ''}) =>
      db.into(db.erledigteTermine).insert(ErledigteTermineCompanion.insert(
            art: 'steuererklaerung',
            kennung: Value('$jahr'),
            erledigtAm: am,
            notiz: Value(notiz),
            bezeichnung: 'Steuererklärung $jahr',
            bereich: 'Steuer',
          ));

  Future<void> archivjahr(
    int jahr, {
    double? steuer,
    bool? vorlaeufig,
    double? schaetzung,
  }) =>
      db.into(db.jahre).insert(JahreCompanion.insert(
            jahr: Value(jahr),
            einnahmen: 0,
            ausgaben: 0,
            gesamtvermoegen: 0,
            schulden: 0,
            steuerErgebnis: Value(steuer),
            steuerVorlaeufig: Value(vorlaeufig),
            steuerSchaetzung: Value(schaetzung),
          ));

  /// Legt eine Abrechnung über [jahr] an, mit je einer Position für haushaltsnahe
  /// Dienstleistungen und Handwerker; der eigene Anteil ist der ganze Betrag.
  /// Ergibt ihre Nummer. Jeder Aufruf legt eine weitere an.
  Future<int> abrechnung({
    double haushaltsnah = 0,
    double handwerker = 0,
    DateTime? zugang,
    int jahr = 2025,
    int? wohnungId,
  }) async {
    final repo = NebenkostenRepository(db);
    final id = await repo.legeAbrechnungAn(
      wohnungId: wohnungId ?? (await db.select(db.objekte).get()).firstOrNull?.id,
      art: Abrechnungsart.beides,
      zeitraum: (von: tag(jahr, 1, 1), bis: tag(jahr, 12, 31)),
      kostenarten: Kostenartenwahl.keine,
      am: tag(2026, 12, 3),
    );
    await repo.speichereEckdaten(id, NebenkosteneckdatenCompanion(erhaltenAm: Value(zugang)));
    for (final (art, betrag) in [
      ('Haushaltsnah', haushaltsnah),
      ('Handwerker', handwerker),
    ]) {
      if (betrag == 0) continue;
      await repo.speicherePosition(NebenkostenpositionenCompanion.insert(
        kostenart: art,
        schluessel: 'Einheiten',
        kostenHaus: Value(betrag),
        art35a: Value(art),
        anteil35a: const Value(1),
      ), eckdatenId: id);
    }
    return id;
  }
}

/// Liest wie das echte Repository, hält aber den Strom [name] zurück.
class GehaltenesSteuerRepository extends SteuerRepository {
  GehaltenesSteuerRepository(super.db, this.name, this.frei);

  final String name;
  final Future<void> frei;

  Stream<T> _strom<T>(String n, Stream<T> echt) =>
      n == name ? zurueckgehalten(echt, frei) : echt;

  @override
  Stream<List<SteuerbelegZeile>> beobachteBelege() => _strom('belege', super.beobachteBelege());

  @override
  Stream<List<SteuerangabenZeile>> beobachteAngaben() => _strom('lohn', super.beobachteAngaben());

  @override
  Stream<List<SteuerpersonZeile>> beobachteSteuerpersonen() =>
      _strom('steuerpersonen', super.beobachteSteuerpersonen());

  @override
  Stream<List<SteuerjahrZeile>> beobachteSteuerjahre() =>
      _strom('steuerjahre', super.beobachteSteuerjahre());

  @override
  Stream<List<RentenangabenZeile>> beobachteRentenangaben() =>
      _strom('renten', super.beobachteRentenangaben());

  @override
  Stream<List<RentenanpassungZeile>> beobachteRentenanpassungen() =>
      _strom('anpassungen', super.beobachteRentenanpassungen());

  @override
  Stream<List<SteuerhaushaltZeile>> beobachteHaushalte() =>
      _strom('haushalte', super.beobachteHaushalte());
}

/// Ebenso für die Nebenkosten.
class GehaltenesNebenkostenRepository extends NebenkostenRepository {
  GehaltenesNebenkostenRepository(super.db, this.name, this.frei);

  final String name;
  final Future<void> frei;

  @override
  Stream<List<Eckdatenzeile>> beobachteAbrechnungen() => name == 'abrechnungen'
      ? zurueckgehalten(super.beobachteAbrechnungen(), frei)
      : super.beobachteAbrechnungen();

  @override
  Stream<List<NebenkostenpositionZeile>> beobachtePositionen() => name == 'positionen'
      ? zurueckgehalten(super.beobachtePositionen(), frei)
      : super.beobachtePositionen();

  @override
  Stream<List<SteuerbelegZeile>> beobachteFestgehaltene35a() => name == 'festgehaltene Belege'
      ? zurueckgehalten(super.beobachteFestgehaltene35a(), frei)
      : super.beobachteFestgehaltene35a();
}

/// Und für die Erklärungen.
class GehaltenesErklaerungenRepository extends SteuererklaerungenRepository {
  GehaltenesErklaerungenRepository(super.db, this.frei);

  final Future<void> frei;

  @override
  Stream<List<SteuererklaerungZeile>> beobachte() => zurueckgehalten(super.beobachte(), frei);
}
