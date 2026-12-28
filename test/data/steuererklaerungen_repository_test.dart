import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/jahresabschluss_repository.dart';
import 'package:finanzplanung/data/steuer_repository.dart' show halteAngabenFestIn;
import 'package:finanzplanung/data/steuerarchiv.dart';
import 'package:finanzplanung/data/steuererklaerungen_repository.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart'
    show Paragraf35a, Paragraf35aBetrag;
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/jahresangaben.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart' show Belegperson;
import 'package:finanzplanung/domain/steuer/steuerposten.dart' show vomBescheidAngelegt;
import 'package:flutter_test/flutter_test.dart';

import 'erste_wohnung.dart';
import 'steuererwartung_daten.dart';

const _gemeinsam = Belegperson.gemeinsam;
const _p1 = Belegperson.person1;
const _p2 = Belegperson.person2;

final _heute = DateTime.utc(2027, 6, 1);
final _abgabetag = DateTime.utc(2027, 3, 14);
final _bescheidtag = DateTime.utc(2027, 5, 5);
final _hakentag = DateTime.utc(2026, 12, 20);

Jahresangaben _angaben(Steuerform form, {int kinder = 1}) => Jahresangaben(
      form: form,
      kinder: kinder,
      status1: 'Arbeitnehmer',
      status2: 'Arbeitnehmer',
      kirche1: true,
      kirche2: false,
    );

const List<Paragraf35aBetrag> _paragraf35a = [(art: Paragraf35a.haushaltsnah, betrag: 96.5)];

Jahresrahmen _rahmen({
  int jahr = 2026,
  Steuerform form = Steuerform.zusammen,
  List<Belegperson>? erwartet,
  bool sicher = true,
  int kinder = 1,
}) =>
    Jahresrahmen(
      jahr: jahr,
      erwartung: Steuererwartung(
        personen: erwartet ?? form.erklaerungspersonen,
        sicher: sicher,
        personenDerForm: form.erklaerungspersonen,
      ),
      ohneZeile: _angaben(form, kinder: kinder),
      paragraf35a: const [(abrechnungId: 1, betraege: _paragraf35a)],
      am: _heute,
    );

final _einzeln = _rahmen(form: Steuerform.einzeln);

Schaetzungskern _schaetzung({double ergebnis = 820.004}) => Schaetzungskern(
      am: _heute,
      ergebnis: ergebnis,
      zve: 61234.567,
      einkommensteuer: 9876,
      soli: -0.001,
      kirchensteuer: 790.08,
      abgeltungsteuer: 12.5,
      bereitsGezahlt: 11498.58,
      vorlaeufig: true,
    );

Bescheidangaben _bescheid(
  double ergebnis, {
  DateTime? vom,
  DateTime? zahlbarBis,
  DateTime? zugangAm,
  double? zve,
}) =>
    Bescheidangaben(
      vom: vom ?? _bescheidtag,
      ergebnis: ergebnis,
      zahlbarBis: zahlbarBis,
      zugangAm: zugangAm,
      zve: zve,
    );

void main() {
  late AppDatenbank db;
  late SteuererklaerungenRepository repo;

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory(), uhr: () => DateTime(2027, 6, 1));
    repo = SteuererklaerungenRepository(db);
  });
  tearDown(() => db.close());

  Future<SteuererklaerungZeile?> zeile([Belegperson person = _gemeinsam, int jahr = 2026]) =>
      (db.select(db.steuererklaerungen)
            ..where((e) => e.steuerjahr.equals(jahr) & e.person.equals(person.bezeichnung)))
          .getSingleOrNull();

  Future<SteuerhaushaltZeile?> haushalt([int jahr = 2026]) =>
      (db.select(db.steuerhaushalte)..where((h) => h.steuerjahr.equals(jahr))).getSingleOrNull();

  Future<List<ErledigterTerminZeile>> haken() => db.select(db.erledigteTermine).get();
  Future<List<AbrechnungZeile>> posten() => db.select(db.abrechnungen).get();

  Future<int> neuerPosten({
    double betrag = -300,
    DateTime? bezahltAm,
    bool beruecksichtigen = true,
  }) =>
      db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
            name: 'Steuer 2026 (geschätzt)',
            betrag: betrag,
            faelligAm: Value(DateTime.utc(2027, 7, 1)),
            quelle: const Value('Schätzung'),
            beruecksichtigen: Value(beruecksichtigen),
            bezahltAm: Value(bezahltAm),
          ));

  Future<void> alterHaken({int jahr = 2026, String notiz = ' per ELSTER '}) =>
      db.into(db.erledigteTermine).insert(ErledigteTermineCompanion.insert(
            art: 'steuererklaerung',
            kennung: Value('$jahr'),
            bezeichnung: 'Steuererklärung $jahr',
            bereich: 'Steuer',
            erledigtAm: _hakentag,
            notiz: Value(notiz),
          ));

  /// Angaben des Haushalts, wie sie neben dem früheren Haken stehen können.
  Future<void> festgehalten({int jahr = 2026, String herkunft = herkunftAbgabe}) =>
      halteAngabenFestIn(
        db,
        steuerjahr: jahr,
        auftrag: (angaben: _angaben(Steuerform.zusammen), herkunft: herkunft),
        am: _heute,
      );

  /// Alles, was ein Vorgang ändern könnte.
  Future<List<Object>> bestand() async => [
        await db.select(db.steuererklaerungen).get(),
        await db.select(db.steuerhaushalte).get(),
        await db.select(db.steuerpersonen).get(),
        await db.select(db.steuerbelege).get(),
        await db.select(db.nebenkosteneckdaten).get(),
        await posten(),
        await haken(),
        await db.select(db.jahre).get(),
      ];

  /// [vorgang] scheitert mit [fehler], und nichts hat sich geändert.
  Future<void> scheitert(Future<Object?> Function() vorgang, Matcher fehler) async {
    final vorher = await bestand();
    await expectLater(Future.sync(vorgang), throwsA(fehler));
    expect(await bestand(), vorher);
  }

  Future<void> archiviere(double? ergebnis, {bool? vorlaeufig}) =>
      db.into(db.jahre).insert(JahreCompanion.insert(
            jahr: const Value(2026),
            einnahmen: 70000,
            ausgaben: 45000,
            gesamtvermoegen: 40000,
            schulden: 5000,
            steuerErgebnis: Value(ergebnis),
            steuerVorlaeufig: Value(vorlaeufig),
            steuerSchaetzung: const Value(820),
            abgeschlossenAm: Value(DateTime.utc(2027, 1, 10)),
          ));

  Future<(double?, bool?)> archiv() async {
    final z = await db.select(db.jahre).getSingle();
    return (z.steuerErgebnis, z.steuerVorlaeufig);
  }

  Future<void> gibAb({Jahresrahmen? rahmen, Belegperson person = _gemeinsam}) =>
      repo.abgabeEintragen(
        rahmen ?? _rahmen(),
        person: person,
        am: _abgabetag,
        beratung: false,
        notiz: 'Aktenzeichen 12',
        schaetzung: _schaetzung(),
      );

  Future<void> trageEin(
    double ergebnis, {
    Jahresrahmen? rahmen,
    Belegperson person = _gemeinsam,
    Postenwunsch posten = const KeinPosten(),
    Archivwahl? archiv,
  }) =>
      repo.bescheidEintragen(
        rahmen ?? _rahmen(),
        person: person,
        bescheid: _bescheid(ergebnis),
        posten: posten,
        archiv: archiv,
      );

  Future<void> zugang35a() async => db.into(db.nebenkosteneckdaten).insert(
        NebenkosteneckdatenCompanion(
          id: const Value(1),
          objektId: Value(await ersteWohnung(db)),
          erhaltenAm: Value(DateTime.utc(2026, 9, 3)),
        ),
      );

  group('Abgabe eintragen', () {
    test('hält Tag, Schätzung, Angaben und § 35a fest', () async {
      await zugang35a();
      await repo.speichereFristangaben(2026, _gemeinsam, abgabepflicht: 'pflicht');
      await repo.keineErklaerungSetzen(_rahmen(), person: _gemeinsam, am: _heute);
      await repo.abgabeEintragen(
        _rahmen(),
        person: _gemeinsam,
        am: DateTime(2027, 3, 14, 18, 30),
        beratung: true,
        notiz: '  Aktenzeichen 12 ',
        schaetzung: _schaetzung(),
      );

      final z = (await zeile())!;
      expect((z.abgegebenAm, z.keineErklaerungAm), (_abgabetag, null));
      expect((z.beratung, z.notiz, z.abgabepflicht), (true, 'Aktenzeichen 12', 'pflicht'));
      expect(
        [
          z.schaetzungErgebnis, z.schaetzungZve, z.schaetzungEinkommensteuer, z.schaetzungSoli,
          z.schaetzungKirchensteuer, z.schaetzungAbgeltungsteuer, z.schaetzungBereitsGezahlt,
        ],
        [820, 61234.57, 9876, 0, 790.08, 12.5, 11498.58],
      );
      // Auf den Cent gerundet bleibt keine negative Null.
      expect(z.schaetzungSoli!.isNegative, isFalse);
      expect((z.schaetzungAm, z.schaetzungVorlaeufig), (_heute, true));
      expect(z.bescheidVom, isNull);

      final h = (await haushalt())!;
      expect((h.form, h.kinder, h.herkunft, h.festgehaltenAm),
          ('zusammen', 1, herkunftAbgabe, _heute));
      final beleg = await db.select(db.steuerbelege).getSingle();
      expect((beleg.betrag, beleg.steuerjahr), (96.5, 2026));
      expect(await repo.formGesperrt(2026), isTrue);
      expect(await repo.formGesperrt(2025), isFalse);
    });

    test('ohne Schätzung bleiben ihre Spalten leer, vorhandene Angaben stehen', () async {
      await repo.keineErklaerungSetzen(_rahmen(kinder: 3), person: _gemeinsam, am: _heute);
      await repo.abgabeEintragen(
        _rahmen(),
        person: _gemeinsam,
        am: _abgabetag,
        beratung: false,
        schaetzung: null,
      );
      final z = (await zeile())!;
      expect((z.schaetzungAm, z.schaetzungErgebnis, z.schaetzungVorlaeufig), (null, null, null));
      expect((await haushalt())!.kinder, 3);
    });

    test('erst ab dem 01.01. des Folgejahres und ab 2026', () async {
      Future<void> am(int jahr, DateTime tag) => repo.abgabeEintragen(
            _rahmen(jahr: jahr),
            person: _gemeinsam,
            am: tag,
            beratung: false,
            schaetzung: null,
          );
      await scheitert(() => am(2026, DateTime.utc(2026, 12, 31)), isArgumentError);
      await scheitert(() => am(2025, DateTime.utc(2026, 3, 1)), isArgumentError);
      await am(2026, DateTime.utc(2027));
      expect((await zeile())!.abgegebenAm, DateTime.utc(2027));
    });

    test('nicht doppelt, nicht nach einem Bescheid, nicht neben dem früheren Haken', () async {
      await gibAb();
      await scheitert(gibAb, isA<AbgabeVorhanden>());
      await trageEin(100);
      await scheitert(gibAb, isA<BescheidVorhanden>());
      await alterHaken(jahr: 2027);
      await scheitert(
        () => repo.abgabeEintragen(
          _rahmen(jahr: 2027),
          person: _gemeinsam,
          am: DateTime.utc(2028, 2, 1),
          beratung: false,
          schaetzung: null,
        ),
        isA<AbgabeVorhanden>(),
      );
    });

    test('eine Person, die nicht zur Form passt, lehnt jeder Vorgang ab', () async {
      final vorgaenge = <Future<Object?> Function()>[
        () => gibAb(person: _p1),
        () => repo.abgabeAendern(_rahmen(), person: _p1, am: _abgabetag, beratung: false),
        () => repo.abgabeZuruecknehmen(_rahmen(), person: _p1),
        () => repo.keineErklaerungSetzen(_rahmen(), person: _p1, am: _heute),
        () => repo.keineErklaerungZuruecknehmen(_rahmen(), person: _p1),
        () => trageEin(1, person: _p1),
        () => repo.bescheidAendern(_rahmen(), person: _p1, bescheid: _bescheid(1)),
        () => repo.bescheidEntfernen(_rahmen(), person: _p1),
      ];
      for (final vorgang in vorgaenge) {
        await scheitert(vorgang, isArgumentError);
      }
    });

    test('falsche Person und unendliche Beträge ändern nichts', () async {
      await scheitert(() => gibAb(person: _p1), isArgumentError);
      await scheitert(() => gibAb(rahmen: _rahmen(erwartet: [_p1])), isArgumentError);
      for (final wert in [double.nan, double.infinity]) {
        await scheitert(
          () => repo.abgabeEintragen(
            _rahmen(),
            person: _gemeinsam,
            am: _abgabetag,
            beratung: false,
            schaetzung: _schaetzung(ergebnis: wert),
          ),
          isArgumentError,
        );
      }
    });

    test('statt „keine Erklärung“: das Archiv ist wieder vorläufig', () async {
      await archiviere(820, vorlaeufig: true);
      await repo.keineErklaerungSetzen(_rahmen(), person: _gemeinsam, am: _heute);
      expect(await archiv(), (null, false));
      await gibAb();
      expect(await archiv(), (820, true));
    });
  });

  group('Abgabe ändern und zurücknehmen', () {
    test('ändert nur Tag, Beratung und Notiz – auch mit Bescheid', () async {
      await gibAb();
      await trageEin(100);
      final vorher = (await zeile())!;
      await repo.abgabeAendern(
        _rahmen(),
        person: _gemeinsam,
        am: DateTime.utc(2027, 4, 2),
        beratung: true,
        notiz: 'neu',
      );
      expect(
        await zeile(),
        vorher.copyWith(
          abgegebenAm: Value(DateTime.utc(2027, 4, 2)),
          beratung: const Value(true),
          notiz: 'neu',
        ),
      );
    });

    test('ohne Abgabe geht beides nicht', () async {
      Future<void> aendern(DateTime am) => repo.abgabeAendern(
            _rahmen(),
            person: _gemeinsam,
            am: am,
            beratung: true,
          );
      await scheitert(() => aendern(_abgabetag), isA<ErklaerungFehlt>());
      await scheitert(
        () => repo.abgabeZuruecknehmen(_rahmen(), person: _gemeinsam),
        isA<ErklaerungFehlt>(),
      );
      await gibAb();
      await scheitert(() => aendern(DateTime.utc(2026, 12, 31)), isArgumentError);
    });

    test('Zurücknehmen lässt Beratung, Pflicht, Frist, § 35a und Lohnersatz stehen', () async {
      await zugang35a();
      await db.into(db.steuerpersonen).insert(const SteuerpersonenCompanion(
            steuerjahr: Value(2026),
            person: Value('Person 1'),
            lohnersatz: Value(1200),
          ));
      final frist = DateTime.utc(2027, 9, 30);
      await gibAb();
      await repo.speichereFristangaben(2026, _gemeinsam,
          beratung: true, abgabepflicht: 'freiwillig', abweichendeFrist: frist);

      expect(await repo.abgabeZuruecknehmen(_rahmen(), person: _gemeinsam),
          Angabenloesung.geloest);
      final z = (await zeile())!;
      expect((z.abgegebenAm, z.notiz, z.schaetzungAm, z.schaetzungErgebnis, z.schaetzungVorlaeufig),
          (null, '', null, null, null));
      expect((z.beratung, z.abgabepflicht, z.fristAbweichend), (true, 'freiwillig', frist));
      expect(await haushalt(), isNull);
      expect(await db.select(db.steuerbelege).get(), hasLength(1));
      expect((await db.select(db.steuerpersonen).getSingle()).lohnersatz, 1200);
      expect(await repo.formGesperrt(2026), isFalse);
    });

    test('Zurücknehmen stellt auf Wunsch die Beratung von vorher her', () async {
      for (final vorher in [true, false, null]) {
        await gibAb();
        await repo.abgabeZuruecknehmen(
          _rahmen(),
          person: _gemeinsam,
          beratung: Value(vorher),
        );
        expect(((await zeile())!.beratung, (await zeile())!.abgegebenAm), (vorher, null));
      }
      await repo.speichereFristangaben(2026, _gemeinsam, beratung: true);
      await gibAb();
      await repo.abgabeZuruecknehmen(_rahmen(), person: _gemeinsam);
      expect((await zeile())!.beratung, isFalse);
    });

    test('mit Bescheid lässt sich die Abgabe nicht zurücknehmen', () async {
      await gibAb();
      await trageEin(100);
      await scheitert(
        () => repo.abgabeZuruecknehmen(_rahmen(), person: _gemeinsam),
        isA<BescheidVorhanden>(),
      );
    });

    test('die Angaben lösen sich erst mit dem letzten Stand', () async {
      await gibAb(rahmen: _einzeln, person: _p1);
      await gibAb(rahmen: _einzeln, person: _p2);
      expect(await repo.abgabeZuruecknehmen(_einzeln, person: _p1), Angabenloesung.unveraendert);
      expect(await haushalt(), isNotNull);
      expect(await repo.abgabeZuruecknehmen(_einzeln, person: _p2), Angabenloesung.geloest);
      expect(await haushalt(), isNull);
    });

    test('abweichende und bewusst festgelegte Angaben bleiben', () async {
      await gibAb();
      expect(await repo.abgabeZuruecknehmen(_rahmen(kinder: 2), person: _gemeinsam),
          Angabenloesung.behalten);
      expect((await haushalt())!.herkunft, herkunftBewusst);

      await gibAb();
      expect(await repo.abgabeZuruecknehmen(_rahmen(), person: _gemeinsam),
          Angabenloesung.unveraendert);
      expect((await haushalt())!.kinder, 1);
    });

    test('der neue Tag darf nach dem Bescheid liegen', () async {
      await gibAb();
      await trageEin(100);
      final danach = _bescheidtag.add(const Duration(days: 1));
      await repo.abgabeAendern(_rahmen(), person: _gemeinsam, am: danach, beratung: false);
      expect((await zeile())!.abgegebenAm, danach);
    });

    test('ohne die Abgabe wartet das Archiv nicht mehr auf diese Person', () async {
      final eine = _rahmen(form: Steuerform.einzeln, erwartet: [_p1]);
      await archiviere(820, vorlaeufig: true);
      await trageEin(500.1, rahmen: eine, person: _p1);
      expect(await archiv(), (500.1, false));
      await gibAb(rahmen: eine, person: _p2);
      expect(await archiv(), (820, true));
      await repo.abgabeZuruecknehmen(eine, person: _p2);
      expect(await archiv(), (500.1, false));
    });

    test('Zurücknehmen lässt einen Betrag von Hand im Archiv stehen', () async {
      final eine = _rahmen(form: Steuerform.einzeln, erwartet: [_p1]);
      await archiviere(500, vorlaeufig: false);
      await gibAb(rahmen: eine, person: _p2);
      await trageEin(300, rahmen: eine, person: _p1);
      await repo.abgabeZuruecknehmen(eine, person: _p2);
      expect(await archiv(), (500, false));
    });
  });

  group('Früherer Haken', () {
    test('gilt, solange keine Erklärung einen Stand hat', () async {
      await alterHaken();
      expect(await repo.formGesperrt(2026), isTrue);
      await repo.speichereFristangaben(2026, _p1, beratung: true);
      expect(await haken(), hasLength(1));
      expect((await zeile(_p1))!.abgegebenAm, isNull);
      expect(await repo.formGesperrt(2026), isTrue);
    });

    test('ändern: jede erwartete Erklärung bekommt Tag und Notiz', () async {
      await zugang35a();
      await alterHaken();
      await scheitert(
        () => repo.alterHakenAendern(_einzeln, am: DateTime.utc(2026, 12, 21)),
        isArgumentError,
      );
      // Der alte Tag liegt vor dem Jahresende und darf trotzdem bleiben.
      await repo.alterHakenAendern(_einzeln, am: _hakentag, notiz: ' per Post ');
      for (final person in [_p1, _p2]) {
        final z = (await zeile(person))!;
        expect((z.abgegebenAm, z.notiz, z.beratung, z.schaetzungAm),
            (_hakentag, 'per Post', null, null));
      }
      expect(await haken(), isEmpty);
      expect((await haushalt())!.herkunft, herkunftAbgabe);
      // Der umgewandelte Haken gilt wie jede Abgabe.
      expect((await db.select(db.steuerbelege).getSingle()).betrag, 96.5);
      await scheitert(
        () => repo.alterHakenAendern(_einzeln, am: _abgabetag),
        isA<ErklaerungFehlt>(),
      );
    });

    test('wer nicht erwartet wird, bekommt keine Abgabe – außer es steht nicht fest', () async {
      await alterHaken();
      await repo.alterHakenAendern(
          _rahmen(form: Steuerform.einzeln, erwartet: [_p1]), am: _abgabetag);
      expect(await zeile(_p2), isNull);

      await alterHaken(jahr: 2027);
      await repo.alterHakenAendern(
        _rahmen(jahr: 2027, form: Steuerform.einzeln, erwartet: [], sicher: false),
        am: DateTime.utc(2028, 3, 1),
      );
      expect((await zeile(_p1, 2027))!.abgegebenAm, DateTime.utc(2028, 3, 1));
      expect((await zeile(_p2, 2027))!.abgegebenAm, DateTime.utc(2028, 3, 1));
    });

    test('ändern: die Beratung je Person kommt im selben Zug dazu', () async {
      await repo.speichereFristangaben(
        2026,
        _p2,
        beratung: false,
        abgabepflicht: 'pflicht',
        abweichendeFrist: DateTime.utc(2027, 9, 30),
      );
      await alterHaken();
      await repo.alterHakenAendern(
        _einzeln,
        am: _abgabetag,
        beratung: {_p1: false, _p2: true},
      );
      expect((await zeile(_p1))!.beratung, isFalse);
      final z = (await zeile(_p2))!;
      expect((z.beratung, z.abgabepflicht, z.fristAbweichend, z.abgegebenAm),
          (true, 'pflicht', DateTime.utc(2027, 9, 30), _abgabetag));
    });

    test('ändern: ohne genannte Beratung bleibt jede, wie sie ist', () async {
      await repo.speichereFristangaben(2026, _p2, beratung: true);
      await alterHaken();
      await repo.alterHakenAendern(_einzeln, am: _abgabetag);
      expect((await zeile(_p1))!.beratung, isNull);
      expect((await zeile(_p2))!.beratung, isTrue);

      await alterHaken(jahr: 2027);
      await repo.speichereFristangaben(2027, _p2, beratung: true);
      await repo.alterHakenAendern(
        _rahmen(jahr: 2027, form: Steuerform.einzeln),
        am: DateTime.utc(2028, 3, 1),
        beratung: {_p1: true},
      );
      expect((await zeile(_p1, 2027))!.beratung, isTrue);
      expect((await zeile(_p2, 2027))!.beratung, isTrue);
    });

    test('ändern: Beratung nur für Personen, die eine eigene Erklärung haben', () async {
      await alterHaken();
      await scheitert(
        () => repo.alterHakenAendern(_einzeln, am: _abgabetag, beratung: {_gemeinsam: true}),
        isArgumentError,
      );
    });

    test('zurücknehmen löscht ihn', () async {
      await alterHaken();
      expect(await repo.alterHakenZuruecknehmen(_rahmen()), Angabenloesung.unveraendert);
      expect(await haken(), isEmpty);
      expect(await repo.formGesperrt(2026), isFalse);
      await festgehalten();
      await scheitert(() => repo.alterHakenZuruecknehmen(_rahmen()), isA<ErklaerungFehlt>());
    });

    test('zurücknehmen löst die festgehaltenen Angaben, auch vor 2026', () async {
      for (final jahr in [2024, 2026]) {
        await alterHaken(jahr: jahr);
        await festgehalten(jahr: jahr);
        // Das Jahr daneben bleibt, wie es ist.
        await alterHaken(jahr: jahr + 1);
        await festgehalten(jahr: jahr + 1);
        expect(await repo.alterHakenZuruecknehmen(_rahmen(jahr: jahr)), Angabenloesung.geloest);
        expect(await haushalt(jahr), isNull);
        expect(await repo.formGesperrt(jahr), isFalse);
        expect((await haushalt(jahr + 1))!.herkunft, herkunftAbgabe);
        expect(await repo.formGesperrt(jahr + 1), isTrue);
      }
    });

    test('zurücknehmen behält abweichende Angaben als bewusst festgelegt', () async {
      await alterHaken();
      await festgehalten();
      expect(await repo.alterHakenZuruecknehmen(_rahmen(kinder: 2)), Angabenloesung.behalten);
      final h = (await haushalt())!;
      expect((h.herkunft, h.kinder), (herkunftBewusst, 1));
      expect(await haken(), isEmpty);
    });

    test('zurücknehmen lässt bewusst festgelegte Angaben unberührt', () async {
      await alterHaken();
      await festgehalten(herkunft: herkunftBewusst);
      final vorher = await haushalt();
      expect(await repo.alterHakenZuruecknehmen(_rahmen()), Angabenloesung.unveraendert);
      expect(await haushalt(), vorher);
      expect(await haken(), isEmpty);
    });

    test('mit einem eigenen Stand gilt er nicht und lässt sich nicht zurücknehmen', () async {
      await gibAb();
      await alterHaken();
      await scheitert(() => repo.alterHakenZuruecknehmen(_rahmen()), isA<ErklaerungFehlt>());
    });

    test('eine Person ändern wandelt für beide um', () async {
      await alterHaken();
      await repo.abgabeAendern(_einzeln, person: _p1, am: _hakentag, beratung: true, notiz: 'neu');
      final eins = (await zeile(_p1))!;
      final zwei = (await zeile(_p2))!;
      expect((eins.abgegebenAm, eins.beratung, eins.notiz), (_hakentag, true, 'neu'));
      expect((zwei.abgegebenAm, zwei.beratung, zwei.notiz), (_hakentag, null, 'per ELSTER'));
      expect(await haken(), isEmpty);
    });

    test('wer nicht erwartet wird, behält beim eigenen Bescheid den Tag des Hakens', () async {
      await alterHaken();
      await trageEin(100, rahmen: _rahmen(form: Steuerform.einzeln, erwartet: [_p1]), person: _p2);
      final zwei = (await zeile(_p2))!;
      expect((zwei.abgegebenAm, zwei.notiz, zwei.bescheidErgebnis), (_hakentag, 'per ELSTER', 100));
      expect((await zeile(_p1))!.abgegebenAm, _hakentag);
      expect(await haken(), isEmpty);
    });

    test('auch wer nicht erwartet wird, kann die Abgabe aus dem Haken ändern', () async {
      await alterHaken();
      await repo.abgabeAendern(
        _rahmen(form: Steuerform.einzeln, erwartet: [_p1]),
        person: _p2,
        am: _abgabetag,
        beratung: true,
        notiz: 'neu',
      );
      final zwei = (await zeile(_p2))!;
      expect((zwei.abgegebenAm, zwei.beratung, zwei.notiz), (_abgabetag, true, 'neu'));
      final eins = (await zeile(_p1))!;
      expect((eins.abgegebenAm, eins.beratung, eins.notiz), (_hakentag, null, 'per ELSTER'));
      expect(await haken(), isEmpty);
    });

    test('eine Person zurücknehmen lässt die andere abgegeben', () async {
      await alterHaken();
      expect(await repo.abgabeZuruecknehmen(_einzeln, person: _p1), Angabenloesung.unveraendert);
      expect((await zeile(_p1))!.abgegebenAm, isNull);
      expect((await zeile(_p2))!.abgegebenAm, _hakentag);
      expect(await haken(), isEmpty);
    });

    test('„keine Erklärung“ für eine Person lässt die andere abgegeben', () async {
      await alterHaken();
      await repo.keineErklaerungSetzen(_einzeln, person: _p2, am: _heute);
      final zwei = (await zeile(_p2))!;
      expect((zwei.abgegebenAm, zwei.keineErklaerungAm, zwei.notiz), (null, _heute, ''));
      expect((await zeile(_p1))!.abgegebenAm, _hakentag);
      expect(await haken(), isEmpty);
    });

    test('der Bescheid einer Person wandelt um und hält ihre § 35a-Beträge fest', () async {
      await zugang35a();
      await alterHaken();
      await trageEin(100, rahmen: _einzeln, person: _p1);
      final eins = (await zeile(_p1))!;
      expect((eins.abgegebenAm, eins.bescheidErgebnis), (_hakentag, 100));
      expect((await zeile(_p2))!.abgegebenAm, _hakentag);
      expect(await haken(), isEmpty);
      expect(await db.select(db.steuerbelege).get(), hasLength(1));
    });
  });

  group('Früherer Haken und § 35a', () {
    final nurP1 = _rahmen(form: Steuerform.einzeln, erwartet: [_p1]);

    /// Wie viele Belege nach § 35a es nach den [schritten] gibt.
    Future<int> belegeNach(List<Future<Object?> Function()> schritte) async {
      await db.delete(db.steuerbelege).go();
      await db.delete(db.steuererklaerungen).go();
      await db.delete(db.nebenkosteneckdaten).go();
      await zugang35a();
      await alterHaken();
      for (final schritt in schritte) {
        await schritt();
      }
      expect(await haken(), isEmpty);
      return (await db.select(db.steuerbelege).get()).length;
    }

    Future<void> aendere(Jahresrahmen rahmen, Belegperson person) =>
        repo.abgabeAendern(rahmen, person: person, am: _abgabetag, beratung: false);
    Future<void> keine(Jahresrahmen rahmen, Belegperson person) =>
        repo.keineErklaerungSetzen(rahmen, person: person, am: _heute);

    test('jede Umwandlung, nach der eine Abgabe dasteht, hält die Beträge fest', () async {
      for (final vorgang in <Future<Object?> Function()>[
        () => repo.alterHakenAendern(_rahmen(), am: _abgabetag),
        () => aendere(_rahmen(), _gemeinsam),
        () => aendere(_einzeln, _p2),
        () => repo.abgabeZuruecknehmen(_einzeln, person: _p1),
        () => keine(_einzeln, _p1),
        () => keine(nurP1, _p2),
        () => trageEin(1),
        () => trageEin(1, rahmen: _einzeln, person: _p2),
      ]) {
        expect(await belegeNach([vorgang]), 1);
      }
    });

    test('bleibt keine Abgabe übrig, wird nichts festgehalten', () async {
      for (final vorgang in <Future<Object?> Function()>[
        () => repo.abgabeZuruecknehmen(_rahmen(), person: _gemeinsam),
        () => keine(_rahmen(), _gemeinsam),
        () => repo.abgabeZuruecknehmen(nurP1, person: _p1),
        () => keine(nurP1, _p1),
        () => repo.alterHakenZuruecknehmen(_rahmen()),
      ]) {
        expect(await belegeNach([vorgang]), 0);
      }
    });

    test('der Weg bis zum Bescheid ist gleich, festgehalten wird nur einmal', () async {
      Future<void> bescheid() => trageEin(1, rahmen: _einzeln, person: _p1);
      expect(await belegeNach([bescheid]), 1);
      expect(await belegeNach([() => aendere(_einzeln, _p1), bescheid]), 1);
      expect(
        await belegeNach([() => repo.alterHakenAendern(_einzeln, am: _abgabetag), bescheid]),
        1,
      );
    });

    test('nach dem Umwandeln gelöst, bringt sie der Bescheid nicht zurück', () async {
      Future<void> loese() async {
        await db.delete(db.steuerbelege).go();
        await db.update(db.nebenkosteneckdaten).write(
            const NebenkosteneckdatenCompanion(paragraf35aFestgehaltenAm: Value(null)));
      }

      expect(
        await belegeNach([
          () => aendere(_rahmen(), _gemeinsam),
          loese,
          () => aendere(_rahmen(), _gemeinsam),
          () => trageEin(1),
        ]),
        0,
      );
    });

    test('ging die Abrechnung in einem anderen Jahr zu, hält die Umwandlung nichts fest',
        () async {
      await zugang35a();
      await alterHaken(jahr: 2025);
      await repo.alterHakenAendern(_rahmen(jahr: 2025), am: _abgabetag);
      expect((await zeile(_gemeinsam, 2025))!.abgegebenAm, _abgabetag);
      expect(await db.select(db.steuerbelege).get(), isEmpty);
    });
  });

  group('Mehrere Nebenkostenabrechnungen:', () {
    Jahresrahmen mitDrei(Jahresrahmen r) => Jahresrahmen(
          jahr: r.jahr,
          erwartung: r.erwartung,
          ohneZeile: r.ohneZeile,
          paragraf35a: const [
            (abrechnungId: 1, betraege: _paragraf35a),
            (abrechnungId: 2, betraege: [(art: Paragraf35a.handwerker, betrag: 64.04)]),
            (abrechnungId: 3, betraege: [(art: Paragraf35a.handwerker, betrag: 12)]),
          ],
          am: r.am,
        );
    final zusammen = mitDrei(_rahmen());
    final einzeln = mitDrei(_einzeln);

    /// Drei Abrechnungen: Zugang und Beschluss 2026, Zugang 2027.
    Future<void> dreiAbrechnungen() async {
      final wohnung = await ersteWohnung(db);
      for (final (nr, art, zugang, beschluss) in [
        (1, 'beides', DateTime.utc(2026, 9, 3), null),
        (2, 'hausgeld', null, DateTime.utc(2026, 5, 20)),
        (3, 'heizkosten', DateTime.utc(2027, 1, 8), null),
      ]) {
        await db.into(db.nebenkosteneckdaten).insert(NebenkosteneckdatenCompanion(
              id: Value(nr),
              objektId: Value(wohnung),
              abrechnungNr: Value(nr),
              wohnform: Value(nr == 2 ? 'Eigentumswohnung' : 'Miete'),
              art: Value(art),
              erhaltenAm: Value(zugang),
              beschlussAm: Value(beschluss),
            ));
      }
    }

    Future<Object?> gibGemeinsamAb() => gibAb(rahmen: zusammen);

    final vorgaenge = <String, (bool, Future<Object?> Function())>{
      'Abgabe eintragen': (false, gibGemeinsamAb),
      'Abgabe ändern': (
        true,
        () => repo.abgabeAendern(
              zusammen,
              person: _gemeinsam,
              am: _abgabetag,
              beratung: false,
            ),
      ),
      'Abgabe einer Person zurücknehmen': (
        true,
        () => repo.abgabeZuruecknehmen(einzeln, person: _p1),
      ),
      'früheren Haken ändern': (
        true,
        () => repo.alterHakenAendern(zusammen, am: _abgabetag),
      ),
      'keine Erklärung für eine Person': (
        true,
        () => repo.keineErklaerungSetzen(einzeln, person: _p1, am: _heute),
      ),
      'Bescheid eintragen': (false, () => trageEin(1, rahmen: zusammen)),
    };

    for (final MapEntry(key: name, value: (mitHaken, vorgang)) in vorgaenge.entries) {
      test('$name hält beide des Jahres fest, die dritte bleibt offen', () async {
        await dreiAbrechnungen();
        if (mitHaken) await alterHaken();
        await vorgang();
        final belege = await db.select(db.steuerbelege).get();
        expect(
          [for (final b in belege) (b.nebenkostenNr, b.betrag, b.steuerjahr)],
          [(1, 96.5, 2026), (2, 64.04, 2026)],
        );
        final eckdaten = await db.select(db.nebenkosteneckdaten).get();
        expect(
          [for (final e in eckdaten) e.paragraf35aFestgehaltenAm],
          [_heute, _heute, null],
        );
        // Ein weiteres Speichern legt nichts doppelt an.
        if ((await zeile())?.abgegebenAm != null) {
          await repo.abgabeAendern(
            zusammen,
            person: _gemeinsam,
            am: _abgabetag,
            beratung: true,
          );
        }
        expect(await db.select(db.steuerbelege).get(), hasLength(2));
      });

      test('$name: scheitert die zweite, ist gar nichts geschrieben', () async {
        await dreiAbrechnungen();
        if (mitHaken) await alterHaken();
        await db.customStatement(
          'CREATE TRIGGER stoerung BEFORE INSERT ON steuerbelege '
          "WHEN NEW.nebenkosten_nr = 2 BEGIN SELECT RAISE(ABORT, 'Platte voll'); END",
        );
        await scheitert(
          vorgang,
          predicate((f) => '$f'.contains('Platte voll')),
        );
        expect(await db.select(db.steuerbelege).get(), isEmpty);
      });
    }

    test('ein Bescheid lässt sich ändern und hält dabei nur einmal fest', () async {
      await trageEin(100, rahmen: zusammen);
      expect(await db.select(db.steuerbelege).get(), isEmpty);
      await dreiAbrechnungen();
      for (final ergebnis in [100.0, 110.0]) {
        await repo.bescheidAendern(
          zusammen,
          person: _gemeinsam,
          bescheid: _bescheid(ergebnis),
        );
        expect(await db.select(db.steuerbelege).get(), hasLength(2));
      }
    });

    test('nicht selbst bewohnt oder ersetzt: beim Schreiben noch einmal geprüft', () async {
      await dreiAbrechnungen();
      final ferienhaus = await db.into(db.objekte).insert(ObjekteCompanion.insert(
            name: 'Ferienhaus',
            selbstBewohnt: const Value(false),
          ));
      await (db.update(db.nebenkosteneckdaten)..where((e) => e.id.equals(2)))
          .write(NebenkosteneckdatenCompanion(objektId: Value(ferienhaus)));
      await (db.update(db.nebenkosteneckdaten)..where((e) => e.id.equals(3)))
          .write(const NebenkosteneckdatenCompanion(berichtigtId: Value(1)));
      await gibGemeinsamAb();
      expect(await db.select(db.steuerbelege).get(), isEmpty);
    });
  });

  group('Keine Erklärung', () {
    test('sperrt die Form und hält die Angaben fest, nicht § 35a', () async {
      await zugang35a();
      await repo.keineErklaerungSetzen(_rahmen(jahr: 2025), person: _gemeinsam, am: _heute);
      await repo.keineErklaerungSetzen(_rahmen(), person: _gemeinsam, am: _heute);
      expect((await zeile())!.keineErklaerungAm, _heute);
      expect((await zeile(_gemeinsam, 2025))!.keineErklaerungAm, _heute);
      expect(await haushalt(), isNotNull);
      expect(await repo.formGesperrt(2026), isTrue);
      expect(await db.select(db.steuerbelege).get(), isEmpty);
    });

    test('geht nicht nach Abgabe oder Bescheid', () async {
      Future<void> setzen() =>
          repo.keineErklaerungSetzen(_rahmen(), person: _gemeinsam, am: _heute);
      await gibAb();
      await scheitert(setzen, isA<AbgabeVorhanden>());
      await trageEin(100);
      await scheitert(setzen, isA<BescheidVorhanden>());
    });

    test('Zurücknehmen löst die Angaben und stellt das Archiv zurück', () async {
      await archiviere(820, vorlaeufig: true);
      await repo.keineErklaerungSetzen(_rahmen(), person: _gemeinsam, am: _heute);
      expect(await repo.keineErklaerungZuruecknehmen(_rahmen(), person: _gemeinsam),
          Angabenloesung.geloest);
      expect((await zeile())!.keineErklaerungAm, isNull);
      expect(await haushalt(), isNull);
      expect(await archiv(), (820, true));
      await scheitert(
        () => repo.keineErklaerungZuruecknehmen(_rahmen(), person: _gemeinsam),
        isA<ErklaerungFehlt>(),
      );
    });

    test('Zurücknehmen behält abweichende Angaben', () async {
      await repo.keineErklaerungSetzen(_rahmen(), person: _gemeinsam, am: _heute);
      expect(await repo.keineErklaerungZuruecknehmen(_rahmen(kinder: 2), person: _gemeinsam),
          Angabenloesung.behalten);
      final h = (await haushalt())!;
      expect((h.herkunft, h.kinder), (herkunftBewusst, 1));
    });

    test('Zurücknehmen öffnet beide, wenn inzwischen auch eine zweite erwartet wird', () async {
      final eine = _rahmen(form: Steuerform.unverheiratet, erwartet: [_p1]);
      final beide = _rahmen(form: Steuerform.unverheiratet);
      // Statt des Zurücknehmens ebenso die Abgabe derselben Person.
      for (final zurueck in [
        () => repo.keineErklaerungZuruecknehmen(beide, person: _p1),
        () => gibAb(rahmen: beide, person: _p1),
      ]) {
        await db.delete(db.jahre).go();
        await db.delete(db.steuererklaerungen).go();
        await archiviere(820, vorlaeufig: true);
        await repo.keineErklaerungSetzen(eine, person: _p1, am: _heute);
        expect(await archiv(), (null, false));

        await zurueck();
        expect(await archiv(), (820, true));
        final stand = await liesBescheidstand(db, 2026, erwartung: beide.erwartung);
        final zeileImArchiv = await db.select(db.jahre).getSingle();
        expect(archivVonHandErledigt(zeileImArchiv, stand), isFalse);
      }
    });

    test('ohne sie zählt im Archiv wieder nur, wer sonst erwartet wird', () async {
      final eine = _rahmen(form: Steuerform.einzeln, erwartet: [_p1]);
      await archiviere(820, vorlaeufig: true);
      await trageEin(300, rahmen: eine, person: _p1);
      await repo.keineErklaerungSetzen(eine, person: _p2, am: _heute);
      expect(await archiv(), (300, false));
      await repo.keineErklaerungZuruecknehmen(eine, person: _p2);
      expect(await archiv(), (300, false));
    });

    group('Zurücknehmen mit der Spur', () {
      Future<Archivspur?> setzen([Archivwahl? wahl]) => repo.keineErklaerungSetzen(
            _rahmen(),
            person: _gemeinsam,
            am: _heute,
            archiv: wahl,
          );
      Future<void> zurueck(Archivspur? spur) => repo.keineErklaerungZuruecknehmen(
            _rahmen(),
            person: _gemeinsam,
            archiv: Archivwahl.behalten,
            spur: spur,
          );

      for (final (steuer, vorlaeufig, schaetzung, abgeschlossen)
          in <(double?, bool, double?, bool)>[
        (500, false, null, false),
        (500, true, null, false),
        (700, true, 820, true),
        (700, true, null, true),
        (null, false, null, true),
      ]) {
        test(
            'steht das Jahr wieder da wie vorher: $steuer, vorläufig $vorlaeufig, '
            'Schätzung $schaetzung, abgeschlossen $abgeschlossen', () async {
          await archiviere(steuer, vorlaeufig: vorlaeufig);
          await db.update(db.jahre).write(JahreCompanion(
                steuerSchaetzung: Value(schaetzung),
                abgeschlossenAm: Value(abgeschlossen ? DateTime.utc(2027, 1, 5) : null),
              ));
          final vorher = await db.select(db.jahre).getSingle();
          final spur = (await setzen(Archivwahl.ersetzen))!;
          expect(spur.vorher, (ergebnis: steuer, vorlaeufig: vorlaeufig));
          expect(spur.nachher, (ergebnis: null, vorlaeufig: false));
          expect(await archiv(), (null, false));

          await zurueck(spur);
          expect((await zeile())!.keineErklaerungAm, isNull);
          expect(await db.select(db.jahre).getSingle(), vorher);
        });
      }

      for (final (inzwischen, vorlaeufig) in <(double?, bool?)>[(333, false), (null, null)]) {
        test('bleibt, was inzwischen geändert ist: $inzwischen, $vorlaeufig', () async {
          await archiviere(500, vorlaeufig: true);
          final spur = await setzen();
          await db.update(db.jahre).write(JahreCompanion(
                steuerErgebnis: Value(inzwischen),
                steuerVorlaeufig: Value(vorlaeufig),
              ));
          await zurueck(spur);
          expect((await zeile())!.keineErklaerungAm, isNull);
          expect(await archiv(), (inzwischen, vorlaeufig));
        });
      }

      for (final (inzwischen, danach) in [
        (null, (412, true)),
        // Der Bescheid hat das Ergebnis seitdem geändert: Es gilt wieder die Schätzung.
        (350.0, (820, true)),
      ]) {
        test(
            'weicht die Summe des anderen Bescheids wieder; der nennt inzwischen: '
            '${inzwischen ?? 'dasselbe'}', () async {
          await archiviere(412, vorlaeufig: true);
          await trageEin(300, rahmen: _einzeln, person: _p1);
          expect(await archiv(), (412, true));
          final spur =
              (await repo.keineErklaerungSetzen(_einzeln, person: _p2, am: _heute))!;
          expect(spur.vorher, (ergebnis: 412, vorlaeufig: true));
          expect(spur.nachher, (ergebnis: 300, vorlaeufig: false));
          expect(await archiv(), (300, false));

          if (inzwischen != null) {
            await repo.bescheidAendern(
              _einzeln,
              person: _p1,
              bescheid: _bescheid(inzwischen),
            );
            expect(await archiv(), (inzwischen, false));
          }
          await repo.keineErklaerungZuruecknehmen(
            _einzeln,
            person: _p2,
            archiv: Archivwahl.behalten,
            spur: spur,
          );
          expect(await archiv(), danach);
        });
      }

      test('ist das Jahr nicht archiviert, gibt es nichts wiederherzustellen', () async {
        final spur = await setzen();
        expect(spur, isNull);
        await zurueck(spur);
        expect((await zeile())!.keineErklaerungAm, isNull);
        expect(await db.select(db.jahre).get(), isEmpty);
      });

      test('ist das Jahr inzwischen gelöscht, legt sie keines an', () async {
        await archiviere(500, vorlaeufig: true);
        final spur = await setzen();
        await db.delete(db.jahre).go();
        await zurueck(spur);
        expect(await db.select(db.jahre).get(), isEmpty);
      });
    });

    test('ein Betrag von Hand im Archiv braucht eine Wahl', () async {
      await archiviere(500);
      Future<void> setzen([Archivwahl? wahl]) => repo.keineErklaerungSetzen(
            _rahmen(),
            person: _gemeinsam,
            am: _heute,
            archiv: wahl,
          );
      await scheitert(setzen, isA<ArchivbetragWeichtAb>());
      await setzen(Archivwahl.behalten);
      expect(await archiv(), (500, null));
    });
  });

  group('Bescheid', () {
    test('auch ohne Abgabe und für frühere Jahre, mit allen Angaben', () async {
      await zugang35a();
      await repo.bescheidEintragen(
        _rahmen(jahr: 2025),
        person: _gemeinsam,
        bescheid: Bescheidangaben(
          vom: DateTime(2026, 5, 5, 9),
          ergebnis: 380.054,
          zve: 60000,
          einkommensteuer: 9500.005,
          soli: -0.001,
          kirchensteuer: 760,
        ),
      );
      final z = (await zeile(_gemeinsam, 2025))!;
      expect((z.bescheidVom, z.bescheidErgebnis, z.bescheidZve),
          (DateTime.utc(2026, 5, 5), 380.05, 60000));
      expect((z.bescheidSoli, z.bescheidSoli!.isNegative, z.bescheidKirchensteuer),
          (0, false, 760));
      expect((z.abgegebenAm, z.zugangAm, z.zahlbarBis, z.abrechnungId), (null, null, null, null));
      expect(await haushalt(2025), isNotNull);
      // Die Abrechnung ging 2026 zu, zählt also nicht für 2025.
      expect(await db.select(db.steuerbelege).get(), isEmpty);
    });

    test('darf vor dem Tag der Abgabe liegen', () async {
      final frueh = DateTime.utc(2027, 1, 2);
      await gibAb();
      await repo.bescheidEintragen(
        _rahmen(),
        person: _gemeinsam,
        bescheid: _bescheid(1, vom: frueh),
      );
      final z = (await zeile())!;
      expect((z.abgegebenAm, z.bescheidVom), (_abgabetag, frueh));
    });

    test('§ 35a wird ohne Abgabe auch beim Ändern festgehalten, aber nie doppelt', () async {
      await trageEin(100);
      expect(await db.select(db.steuerbelege).get(), isEmpty);
      // Die Abrechnung geht erst nach dem Eintragen des Bescheids ein.
      await zugang35a();
      for (final ergebnis in [100.0, 110.0]) {
        await repo.bescheidAendern(_rahmen(), person: _gemeinsam, bescheid: _bescheid(ergebnis));
        expect(await db.select(db.steuerbelege).get(), hasLength(1));
      }
    });

    test('§ 35a kommt mit dem Bescheid nach einer Abgabe nicht ungefragt zurück', () async {
      await zugang35a();
      await gibAb();
      await db.delete(db.steuerbelege).go();
      await db.update(db.nebenkosteneckdaten).write(
          const NebenkosteneckdatenCompanion(paragraf35aFestgehaltenAm: Value(null)));
      await trageEin(100);
      await repo.bescheidAendern(_rahmen(), person: _gemeinsam, bescheid: _bescheid(110));
      expect(await db.select(db.steuerbelege).get(), isEmpty);
      await repo.bescheidEntfernen(_rahmen(), person: _gemeinsam);
      await repo.abgabeZuruecknehmen(_rahmen(), person: _gemeinsam);
      await trageEin(100);
      expect(await db.select(db.steuerbelege).get(), hasLength(1));
    });

    test('Zahltag und Zugang zählen nur, wo sie etwas ändern', () async {
      Future<(DateTime?, DateTime?)> mit(double ergebnis, {DateTime? zahlbar, DateTime? zugang}) =>
          db.transaction(() async {
            await db.delete(db.steuererklaerungen).go();
            await repo.bescheidEintragen(
              _rahmen(),
              person: _gemeinsam,
              bescheid: _bescheid(ergebnis, zahlbarBis: zahlbar, zugangAm: zugang),
            );
            final z = (await zeile())!;
            return (z.zahlbarBis, z.zugangAm);
          });
      final zahltag = DateTime.utc(2027, 6, 14);
      expect(await mit(-120.05, zahlbar: zahltag), (zahltag, null));
      expect(await mit(120.05, zahlbar: zahltag), (null, null));
      expect(await mit(-0.001, zahlbar: zahltag), (null, null));
      expect(await mit(-1, zahlbar: _bescheidtag), (_bescheidtag, null));
      // Bekannt gegeben gilt er am 10.05.; erst der Tag danach zählt.
      expect(await mit(1, zugang: _bescheidtag), (null, null));
      expect(await mit(1, zugang: DateTime.utc(2027, 5, 6)), (null, null));
      expect(await mit(1, zugang: DateTime.utc(2027, 5, 10)), (null, null));
      expect(await mit(1, zugang: DateTime.utc(2027, 5, 11)), (null, DateTime.utc(2027, 5, 11)));
      expect(await mit(1, zugang: DateTime.utc(2027, 5, 20)), (null, DateTime.utc(2027, 5, 20)));
    });

    test('unmögliche Tage, Beträge und Personen ändern nichts', () async {
      final davor = DateTime.utc(2027, 5, 4);
      for (final bescheid in [
        _bescheid(1, vom: DateTime.utc(2026, 12, 31)),
        _bescheid(-1, zahlbarBis: davor),
        _bescheid(1, zugangAm: davor),
        _bescheid(double.nan),
        _bescheid(1, zve: double.infinity),
      ]) {
        await scheitert(
          () => repo.bescheidEintragen(_rahmen(), person: _gemeinsam, bescheid: bescheid),
          isArgumentError,
        );
      }
      await scheitert(() => trageEin(1, person: _p2), isArgumentError);
    });

    test('nicht doppelt eintragen, nichts Fehlendes ändern oder entfernen', () async {
      await scheitert(
        () => repo.bescheidAendern(_rahmen(), person: _gemeinsam, bescheid: _bescheid(1)),
        isA<KeinBescheid>(),
      );
      await scheitert(
        () => repo.bescheidEntfernen(_rahmen(), person: _gemeinsam),
        isA<KeinBescheid>(),
      );
      await trageEin(1);
      await scheitert(() => trageEin(1), isA<BescheidVorhanden>());
    });

    test('Ändern ersetzt alle Angaben des Bescheids und sonst nichts', () async {
      await gibAb();
      await repo.bescheidEintragen(
        _rahmen(),
        person: _gemeinsam,
        bescheid: _bescheid(-10, zve: 5, zahlbarBis: DateTime.utc(2027, 6, 14)),
      );
      final vorher = (await zeile())!;
      await repo.bescheidAendern(_rahmen(), person: _gemeinsam, bescheid: _bescheid(-20));
      expect(
        await zeile(),
        vorher.copyWith(
          bescheidErgebnis: const Value(-20),
          bescheidZve: const Value(null),
          zahlbarBis: const Value(null),
        ),
      );
    });

    test('Entfernen bringt den Stand davor zurück', () async {
      await gibAb();
      final abgegeben = await zeile();
      await trageEin(100);
      expect(await repo.bescheidEntfernen(_rahmen(), person: _gemeinsam),
          Angabenloesung.unveraendert);
      expect(await zeile(), abgegeben);

      await db.delete(db.steuererklaerungen).go();
      await trageEin(100);
      expect(await repo.bescheidEntfernen(_rahmen(), person: _gemeinsam), Angabenloesung.geloest);
      expect(await haushalt(), isNull);
    });

    test('Entfernen behält abweichende Angaben', () async {
      await trageEin(100);
      expect(await repo.bescheidEntfernen(_rahmen(kinder: 2), person: _gemeinsam),
          Angabenloesung.behalten);
      final h = (await haushalt())!;
      expect((h.herkunft, h.kinder), (herkunftBewusst, 1));
    });

    test('„keine Erklärung“ bleibt unter dem Bescheid stehen', () async {
      await archiviere(820, vorlaeufig: true);
      await repo.keineErklaerungSetzen(_rahmen(), person: _gemeinsam, am: _heute);
      await trageEin(-120.05);
      expect((await zeile())!.keineErklaerungAm, _heute);
      expect(await archiv(), (-120.05, false));
      expect(await repo.bescheidEntfernen(_rahmen(), person: _gemeinsam),
          Angabenloesung.unveraendert);
      expect((await zeile())!.keineErklaerungAm, _heute);
      expect(await archiv(), (null, false));
    });

    test('das Archiv folgt den Bescheiden beider Personen', () async {
      await archiviere(820, vorlaeufig: true);
      await trageEin(500.1, rahmen: _einzeln, person: _p1);
      expect(await archiv(), (820, true));
      await trageEin(-120.05, rahmen: _einzeln, person: _p2);
      expect(await archiv(), (380.05, false));
      await repo.bescheidAendern(_einzeln, person: _p1, bescheid: _bescheid(520.15));
      expect(await archiv(), (400.1, false));
      await repo.bescheidEntfernen(_einzeln, person: _p1);
      expect(await archiv(), (820, true));
    });

    test('auch der Bescheid einer nicht erwarteten Person zählt im Archiv', () async {
      await archiviere(820, vorlaeufig: true);
      final eine = _rahmen(form: Steuerform.einzeln, erwartet: [_p1]);
      await trageEin(500.1, rahmen: eine, person: _p1);
      expect(await archiv(), (500.1, false));
      await trageEin(-120.05, rahmen: eine, person: _p2);
      expect(await archiv(), (380.05, false));
      // Ohne ihn gilt wieder der Bescheid der anderen, nicht die Schätzung.
      await repo.bescheidEntfernen(eine, person: _p2);
      expect(await archiv(), (500.1, false));
    });

    test('lässt sich das Jahr nicht rechnen, zählen die Bescheide erst mit allen', () async {
      final unsicher = _rahmen(form: Steuerform.einzeln, erwartet: [], sicher: false);
      await archiviere(820, vorlaeufig: true);
      await trageEin(0.1, rahmen: unsicher, person: _p1);
      expect(await archiv(), (820, true));
      await trageEin(0.2, rahmen: unsicher, person: _p2);
      expect(await archiv(), (0.3, false));
      // Ob auf Person 2 noch zu warten ist, steht danach nicht fest: Die Summe
      // von beiden gilt nicht mehr.
      await repo.bescheidEntfernen(unsicher, person: _p2);
      expect(await archiv(), (820, true));
    });

    test('ein Betrag von Hand im Archiv braucht eine Wahl', () async {
      await archiviere(500, vorlaeufig: false);
      await scheitert(() => trageEin(380.05), isA<ArchivbetragWeichtAb>());
      await trageEin(380.05, archiv: Archivwahl.behalten);
      expect(await archiv(), (500, false));
      Future<void> aendern([Archivwahl? wahl]) => repo.bescheidAendern(
            _rahmen(),
            person: _gemeinsam,
            bescheid: _bescheid(400.1),
            archiv: wahl,
          );
      await scheitert(aendern, isA<ArchivbetragWeichtAb>());
      await aendern(Archivwahl.ersetzen);
      expect(await archiv(), (400.1, false));
    });
  });

  group('Das Steuerergebnis des Jahres folgt den Erklärungen:', () {
    final unsicher = _rahmen(form: Steuerform.einzeln, erwartet: [], sicher: false);
    final nurP1 = _rahmen(form: Steuerform.einzeln, erwartet: [_p1]);
    late JahresabschlussRepository abschluss;
    setUp(() async {
      abschluss = JahresabschlussRepository(db);
      await db.setzeEinstellung(Einstellung.planjahr, '2026');
    });

    final werte = JahreCompanion.insert(
      jahr: const Value(2026),
      einnahmen: 70000,
      ausgaben: 45000,
      gesamtvermoegen: 40000,
      schulden: 5000,
      steuerErgebnis: const Value(820),
      steuerVorlaeufig: const Value(true),
      steuerSchaetzung: const Value(820),
    );

    Future<void> trageNach(Jahresrahmen rahmen) =>
        abschluss.speichereJahr(werte, steuerErwartung: rahmen.erwartung);
    Future<void> schliesseAb(Jahresrahmen rahmen) => abschluss.jahrAbschliessen(
          werte: werte.copyWith(abgeschlossenAm: Value(_heute)),
          anfangssaldo: 0,
          steuerErwartung: rahmen.erwartung,
        );
    Future<void> nimmZurueck(Jahresrahmen rahmen) =>
        abschluss.abschlussZuruecknehmen(steuerErwartung: rahmen.erwartung);

    Future<bool> vonHand(Jahresrahmen rahmen) async => archivVonHandErledigt(
          await db.select(db.jahre).getSingle(),
          await liesBescheidstand(db, 2026, erwartung: rahmen.erwartung),
        );

    /// Ein neuer Anfang ohne Jahr und ohne Erklärung.
    Future<void> leere() async {
      await db.delete(db.jahre).go();
      await db.delete(db.steuererklaerungen).go();
      await db.setzeEinstellung(Einstellung.planjahr, '2026');
      await db.setzeEinstellung(Einstellung.abschlussVorher, '');
    }

    test('nach dem Zurücknehmen des Abschlusses gilt kein überholtes Ergebnis', () async {
      await trageEin(500.1, rahmen: _einzeln, person: _p1);
      await repo.keineErklaerungSetzen(_einzeln, person: _p2, am: _heute);
      await trageNach(_einzeln);
      await schliesseAb(_einzeln);
      expect(await archiv(), (500.1, false));
      await repo.keineErklaerungZuruecknehmen(_einzeln, person: _p2);
      expect(await archiv(), (820, true));
      // Person 2 ist wieder offen: Der eine Bescheid ist nicht das Ergebnis des
      // Jahres, auch wenn er es vor dem Abschluss war.
      await nimmZurueck(_einzeln);
      expect(await archiv(), (null, null));
    });

    test('die Summe der Bescheide gilt auch ohne Rechnung nicht als von Hand', () async {
      await archiviere(820, vorlaeufig: true);
      await trageEin(300, rahmen: nurP1, person: _p1);
      expect(await archiv(), (300, false));
      expect(await vonHand(unsicher), isFalse);
      await trageEin(200, rahmen: unsicher, person: _p2);
      expect(await archiv(), (500, false));
      expect(await vonHand(unsicher), isFalse);
    });

    test('auch das leere Ergebnis aus „keine Erklärung“ ist ohne Rechnung nicht von Hand',
        () async {
      await archiviere(820, vorlaeufig: true);
      await repo.keineErklaerungSetzen(nurP1, person: _p1, am: _heute);
      expect(await archiv(), (null, false));
      expect(await vonHand(unsicher), isFalse);
      // Die Abgabe von Person 2 lässt das Jahr auf ihren Bescheid warten.
      await gibAb(rahmen: unsicher, person: _p2);
      expect(await archiv(), (820, true));
      await trageEin(200, rahmen: unsicher, person: _p2);
      expect(await archiv(), (200, false));
    });

    test('ohne Rechnung bleibt ein Ergebnis nur endgültig, solange keine fehlen kann', () async {
      for (final aendere in [
        () => repo.bescheidAendern(unsicher, person: _p1, bescheid: _bescheid(350)),
        () => repo.bescheidEntfernen(unsicher, person: _p1),
        () => gibAb(rahmen: unsicher, person: _p2),
      ]) {
        await leere();
        await archiviere(820, vorlaeufig: true);
        await trageEin(300, rahmen: nurP1, person: _p1);
        expect(await archiv(), (300, false));
        await aendere();
        expect(await archiv(), (820, true));
      }
    });

    test('ein unveränderter Stand ändert auch ohne Rechnung nichts', () async {
      await archiviere(820, vorlaeufig: true);
      await trageEin(300, rahmen: nurP1, person: _p1);
      // Dieselbe Zahl mit anderem Datum.
      await repo.bescheidAendern(
        unsicher,
        person: _p1,
        bescheid: _bescheid(300, vom: DateTime.utc(2027, 5, 12)),
      );
      expect(await archiv(), (300, false));
    });

    test('ein Betrag von Hand bleibt ohne Rechnung ohne jede Rückfrage', () async {
      await archiviere(500, vorlaeufig: false);
      await trageEin(300, rahmen: unsicher, person: _p1, archiv: Archivwahl.ersetzen);
      expect(await archiv(), (500, false));
      await repo.bescheidAendern(unsicher, person: _p1, bescheid: _bescheid(310));
      expect(await archiv(), (500, false));
      expect(await vonHand(unsicher), isTrue);
      // Mit dem letzten steht fest, dass keiner fehlt: Jetzt wird gefragt.
      await scheitert(
        () => trageEin(200, rahmen: unsicher, person: _p2),
        isA<ArchivbetragWeichtAb>().having((f) => f.summe, 'summe', 510),
      );
      await trageEin(200, rahmen: unsicher, person: _p2, archiv: Archivwahl.behalten);
      expect(await archiv(), (500, false));
      // Fehlt danach wieder einer, fragt es nicht mehr.
      await repo.bescheidEntfernen(unsicher, person: _p2);
      expect(await archiv(), (500, false));
    });

    test('die Reihenfolge von Jahr und Bescheiden ist gleich, mit und ohne Rechnung', () async {
      for (final rahmen in [_einzeln, unsicher]) {
        for (final jahr in [trageNach, schliesseAb]) {
          for (final zwei in <Future<void> Function()>[
            () => trageEin(-120.05, rahmen: rahmen, person: _p2),
            () => repo.keineErklaerungSetzen(rahmen, person: _p2, am: _heute),
          ]) {
            Future<JahrZeile> lauf(List<Future<void> Function()> schritte) async {
              await leere();
              for (final schritt in schritte) {
                await schritt();
              }
              expect(await vonHand(rahmen), isFalse);
              return db.select(db.jahre).getSingle();
            }

            Future<void> eins() => trageEin(500.1, rahmen: rahmen, person: _p1);
            final zuletzt = await lauf([eins, zwei, () => jahr(rahmen)]);
            expect(zuletzt.steuerVorlaeufig, isFalse);
            expect(await lauf([() => jahr(rahmen), eins, zwei]), zuletzt);
            expect(await lauf([eins, () => jahr(rahmen), zwei]), zuletzt);
          }
        }
      }
    });

    test('die zurückgekehrte Zeile ist, als hätte es den Abschluss nicht gegeben', () async {
      Future<void> bescheid2(Jahresrahmen r) => trageEin(200, rahmen: r, person: _p2);
      Future<void> keine2(Jahresrahmen r) =>
          repo.keineErklaerungSetzen(r, person: _p2, am: _heute);
      Future<void> keine2Weg(Jahresrahmen r) =>
          repo.keineErklaerungZuruecknehmen(r, person: _p2);
      Future<void> bescheid2Weg(Jahresrahmen r) => repo.bescheidEntfernen(r, person: _p2);
      Future<void> abgabe2(Jahresrahmen r) => gibAb(rahmen: r, person: _p2);

      for (final (rahmen, vorher, danach, erwartet) in [
        // Beide erwartet: Der zweite Stand kommt dazu oder fällt weg.
        (_einzeln, null, bescheid2, (500.0, false)),
        (_einzeln, null, keine2, (300.0, false)),
        (_einzeln, bescheid2, bescheid2Weg, (null, null)),
        (_einzeln, keine2, keine2Weg, (null, null)),
        // Nur Person 1 erwartet: Erst die Abgabe lässt auf Person 2 warten.
        (nurP1, null, abgabe2, (null, null)),
        (nurP1, keine2, keine2Weg, (300.0, false)),
        // Ohne Rechnung.
        (unsicher, null, bescheid2, (500.0, false)),
        (unsicher, null, keine2, (300.0, false)),
        (unsicher, bescheid2, bescheid2Weg, (null, null)),
        (unsicher, keine2, keine2Weg, (null, null)),
      ]) {
        for (final mitAbschluss in [false, true]) {
          await leere();
          await trageEin(300, rahmen: rahmen, person: _p1);
          await vorher?.call(rahmen);
          await abschluss.speichereJahr(
            werte.copyWith(
              steuerErgebnis: const Value(null),
              steuerVorlaeufig: const Value(null),
            ),
            steuerErwartung: rahmen.erwartung,
          );
          if (mitAbschluss) await schliesseAb(rahmen);
          await danach(rahmen);
          if (mitAbschluss) await nimmZurueck(rahmen);
          expect(await archiv(), erwartet, reason: 'mit Abschluss: $mitAbschluss');
        }
      }
    });

    /// Person 1 hat 300 € laut Bescheid, und nur sie wird erwartet; danach
    /// lässt sich das Jahr nicht mehr rechnen.
    Future<void> unrechenbar({required bool mitAbschluss, bool keine = false}) async {
      await leere();
      await trageNach(nurP1);
      if (keine) {
        await repo.keineErklaerungSetzen(nurP1, person: _p1, am: _heute);
      } else {
        await trageEin(300, rahmen: nurP1, person: _p1);
      }
      expect(await archiv(), (keine ? null : 300, false));
      if (mitAbschluss) await schliesseAb(unsicher);
    }

    test('die Rücknahme bemerkt eine Abgabe auch, wenn schon vorher eine fehlen konnte',
        () async {
      for (final keine in [false, true]) {
        for (final mitAbschluss in [false, true]) {
          await unrechenbar(mitAbschluss: mitAbschluss, keine: keine);
          await gibAb(rahmen: unsicher, person: _p2);
          if (mitAbschluss) await nimmZurueck(unsicher);
          expect(await archiv(), (null, null), reason: 'mit Abschluss: $mitAbschluss');
        }
        // Ohne neuen Stand bleibt es, wie es war.
        await unrechenbar(mitAbschluss: true, keine: keine);
        await nimmZurueck(unsicher);
        expect(await archiv(), (keine ? null : 300, false));
      }
    });

    test('lässt sich das Jahr erst nach dem Abschluss nicht rechnen, gilt der Bescheid nicht',
        () async {
      await trageEin(300, rahmen: nurP1, person: _p1);
      await trageNach(nurP1);
      await schliesseAb(nurP1);
      // Beim Abschluss fehlte keine Erklärung, jetzt steht das nicht mehr fest.
      await nimmZurueck(unsicher);
      expect(await archiv(), (null, null));
    });

    test('ein Betrag von Hand, der genau den Bescheiden gleicht, folgt ihnen', () async {
      for (final rahmen in [_einzeln, unsicher]) {
        await leere();
        await archiviere(300, vorlaeufig: false);
        await trageEin(300, rahmen: rahmen, person: _p1);
        expect(await vonHand(rahmen), isFalse);
        await repo.bescheidAendern(rahmen, person: _p1, bescheid: _bescheid(310));
        expect(await archiv(), (820, true));
      }
    });

    test('eine Schätzung von vor dem Abschluss kommt mit der Rücknahme zurück', () async {
      // Was zwischen Abschluss und Rücknahme wieder rückgängig gemacht wurde, ist
      // nicht gemerkt. Ohne den Abschluss wäre die Schätzung dem Bescheid
      // gewichen und mit ihm verschwunden; endgültig ist das Ergebnis nie.
      final ergebnisse = <(double?, bool?)>[];
      for (final mitAbschluss in [false, true]) {
        await leere();
        await trageNach(_einzeln);
        if (mitAbschluss) await schliesseAb(_einzeln);
        await trageEin(300, rahmen: _einzeln, person: _p1);
        await trageEin(200, rahmen: _einzeln, person: _p2);
        await repo.bescheidEntfernen(_einzeln, person: _p2);
        if (mitAbschluss) await nimmZurueck(_einzeln);
        ergebnisse.add(await archiv());
      }
      expect(ergebnisse, [(null, null), (820, true)]);
    });
  });

  test('ohne die Form des Jahres entsteht und ändert sich keine Erklärung', () async {
    await alterHaken();
    final ohneForm = Jahresrahmen(
      jahr: 2026,
      erwartung: keineErwartung,
      ohneZeile: _angaben(Steuerform.zusammen),
      paragraf35a: const [(abrechnungId: 1, betraege: _paragraf35a)],
      am: _heute,
    );
    for (final vorgang in <Future<Object?> Function()>[
      () => gibAb(rahmen: ohneForm),
      () => repo.abgabeAendern(ohneForm, person: _gemeinsam, am: _abgabetag, beratung: false),
      () => repo.abgabeZuruecknehmen(ohneForm, person: _gemeinsam),
      () => repo.alterHakenAendern(ohneForm, am: _abgabetag),
      () => repo.keineErklaerungSetzen(ohneForm, person: _gemeinsam, am: _heute),
      () => repo.keineErklaerungZuruecknehmen(ohneForm, person: _gemeinsam),
      () => trageEin(1, rahmen: ohneForm),
      () => repo.bescheidAendern(ohneForm, person: _gemeinsam, bescheid: _bescheid(1)),
      () => repo.bescheidEntfernen(ohneForm, person: _gemeinsam),
    ]) {
      await scheitert(vorgang, isArgumentError);
    }
    // Ihn zurückzunehmen schreibt keine Erklärung und braucht die Form nicht.
    await repo.alterHakenZuruecknehmen(ohneForm);
    expect(await haken(), isEmpty);
  });

  group('Einmaliger Posten', () {
    NeuerPosten neu({DateTime? bezahltAm}) => NeuerPosten(
          name: 'Steuernachzahlung 2026',
          faelligAm: DateTime.utc(2027, 6, 14),
          bezahltAm: bezahltAm,
        );

    Future<void> aendern(double ergebnis, Postenwunsch wunsch) => repo.bescheidAendern(
          _rahmen(),
          person: _gemeinsam,
          bescheid: _bescheid(ergebnis, vom: DateTime.utc(2027, 5, 12)),
          posten: wunsch,
        );

    test('neu anlegen, auch schon bezahlt', () async {
      await trageEin(-120.05, posten: neu(bezahltAm: DateTime.utc(2027, 5, 30)));
      final p = (await posten()).single;
      expect((p.name, p.betrag, p.faelligAm),
          ('Steuernachzahlung 2026', -120.05, DateTime.utc(2027, 6, 14)));
      expect((p.quelle, p.beruecksichtigen, p.bezahltAm),
          ('Steuerbescheid vom 05.05.2027', true, DateTime.utc(2027, 5, 30)));
      expect((await zeile())!.abrechnungId, p.id);
    });

    test('ein zweiter neben dem ersten geht nicht, nach dem Löschen schon', () async {
      await trageEin(-120.05, posten: neu());
      await scheitert(() => aendern(-130, neu()), isArgumentError);
      await db.delete(db.abrechnungen).go();
      await aendern(-130, neu());
      expect((await zeile())!.abrechnungId, (await posten()).single.id);
    });

    test('einen vorhandenen verknüpfen, ohne ihn zu ändern', () async {
      final id = await neuerPosten(beruecksichtigen: false);
      final vorher = await posten();
      await trageEin(-120.05, posten: VorhandenerPosten(id));
      expect(await posten(), vorher);
      expect((await zeile())!.abrechnungId, id);
    });

    test('einen vorhandenen anpassen: Betrag, Plan und Fälligkeit', () async {
      final id = await neuerPosten(beruecksichtigen: false);
      await trageEin(-120.05, posten: VorhandenerPosten(id, anpassen: true));
      var p = (await posten()).single;
      // Ende der Einspruchsfrist, weil kein Zahltag eingetragen ist.
      expect((p.betrag, p.beruecksichtigen, p.faelligAm),
          (-120.05, true, DateTime.utc(2027, 6, 10)));
      expect((p.name, p.quelle), ('Steuer 2026 (geschätzt)', 'Schätzung'));

      // Bei einer Erstattung bleibt die Fälligkeit, bei einer Nachzahlung gilt
      // ein genannter Tag.
      for (final genannt in [null, DateTime.utc(2027, 8, 2)]) {
        await aendern(55, VorhandenerPosten(id, anpassen: true, faelligAm: genannt));
        p = (await posten()).single;
        expect((p.betrag, p.faelligAm), (55, DateTime.utc(2027, 6, 10)));
      }
      await aendern(
          -5, VorhandenerPosten(id, anpassen: true, faelligAm: DateTime.utc(2027, 8, 2)));
      expect((await posten()).single.faelligAm, DateTime.utc(2027, 8, 2));
    });

    test('fällig wird er am Zahltag oder nach dem späteren Zugang', () async {
      final id = await neuerPosten();
      final zugang = DateTime.utc(2027, 5, 20);
      final zahltag = DateTime.utc(2027, 5, 31);
      for (final (bescheid, faellig) in [
        (_bescheid(-1, zugangAm: zugang), DateTime.utc(2027, 6, 21)),
        (_bescheid(-1, zahlbarBis: zahltag, zugangAm: zugang), zahltag),
      ]) {
        await db.delete(db.steuererklaerungen).go();
        await repo.bescheidEintragen(
          _rahmen(),
          person: _gemeinsam,
          bescheid: bescheid,
          posten: VorhandenerPosten(id, anpassen: true),
        );
        expect((await posten()).single.faelligAm, faellig);
      }
    });

    test('ohne Namen geht es nicht', () async {
      await scheitert(
        () => trageEin(-1, posten: NeuerPosten(name: ' ', faelligAm: _heute)),
        isArgumentError,
      );
      await trageEin(-1, posten: neu());
      await scheitert(
        () => aendern(-2, PostenAnpassen(name: ' ', faelligAm: _heute)),
        isArgumentError,
      );
    });

    test('ein verschwundener und ein fremder Posten gehen nicht', () async {
      await scheitert(() => trageEin(-1, posten: const VorhandenerPosten(99)), isStateError);
      final id = await neuerPosten();
      await trageEin(-1, rahmen: _einzeln, person: _p1, posten: VorhandenerPosten(id));
      await scheitert(
        () => trageEin(-1, rahmen: _einzeln, person: _p2, posten: VorhandenerPosten(id)),
        isArgumentError,
      );
    });

    test('mit dem Bescheid ändern', () async {
      await trageEin(-120.05, posten: neu());
      await aendern(-130, const KeinPosten());
      expect((await posten()).single.betrag, -120.05);
      expect((await zeile())!.abrechnungId, isNotNull);

      await aendern(-130, PostenAnpassen(faelligAm: DateTime.utc(2027, 6, 21)));
      var p = (await posten()).single;
      expect((p.name, p.betrag, p.faelligAm, p.quelle), (
        'Steuernachzahlung 2026',
        -130,
        DateTime.utc(2027, 6, 21),
        'Steuerbescheid vom 12.05.2027',
      ));
      await aendern(
          40, PostenAnpassen(name: 'Steuererstattung 2026', faelligAm: DateTime.utc(2027, 6, 21)));
      p = (await posten()).single;
      expect((p.name, p.betrag, p.quelle),
          ('Steuererstattung 2026', 40, 'Steuerbescheid vom 12.05.2027'));
      expect(vomBescheidAngelegt(p.quelle), isTrue);

      await db.delete(db.abrechnungen).go();
      await scheitert(
        () => aendern(-1, PostenAnpassen(faelligAm: DateTime.utc(2027, 6, 21))),
        isStateError,
      );
    });

    test('anpassen und als bezahlt eintragen', () async {
      await trageEin(-120.05, posten: neu());
      await aendern(
        40,
        PostenAnpassen(
          name: 'Steuererstattung 2026',
          faelligAm: DateTime.utc(2027, 5, 20),
          bezahltAm: DateTime(2027, 5, 20, 9),
        ),
      );
      var p = (await posten()).single;
      expect((p.betrag, p.faelligAm, p.bezahltAm),
          (40, DateTime.utc(2027, 5, 20), DateTime.utc(2027, 5, 20)));

      // Einmal bezahlt, ändert ihn kein weiterer Wunsch.
      await aendern(
        50,
        PostenAnpassen(faelligAm: _heute, bezahltAm: _heute),
      );
      expect((await posten()).single, p);
      await aendern(0, const PostenLoeschen());
      p = (await posten()).single;
      expect((p.betrag, p.bezahltAm), (40, DateTime.utc(2027, 5, 20)));
    });

    test('ohne „bezahlt am“ bleibt der angepasste Posten offen', () async {
      await trageEin(-120.05, posten: neu());
      await aendern(40, PostenAnpassen(faelligAm: DateTime.utc(2027, 5, 20)));
      expect((await posten()).single.bezahltAm, isNull);
    });

    test('ein eigener, nur verknüpfter behält beim Anpassen Name und Quelle', () async {
      final id = await neuerPosten(beruecksichtigen: false);
      await trageEin(-120.05, posten: VorhandenerPosten(id));
      for (final (betrag, name, faellig) in [
        (-130.0, null, DateTime.utc(2027, 6, 21)),
        (40.0, 'Steuererstattung 2026', DateTime.utc(2027, 7, 5)),
      ]) {
        await aendern(betrag, PostenAnpassen(name: name, faelligAm: faellig));
        final p = (await posten()).single;
        expect((p.id, p.betrag, p.faelligAm, p.beruecksichtigen), (id, betrag, faellig, false));
        expect((p.name, p.quelle), ('Steuer 2026 (geschätzt)', 'Schätzung'));
        expect(vomBescheidAngelegt(p.quelle), isFalse);
      }
    });

    test('auch ein eigener ohne Quelle bekommt beim Anpassen keine', () async {
      final id = await neuerPosten();
      await db.update(db.abrechnungen).write(const AbrechnungenCompanion(quelle: Value('')));
      await trageEin(-120.05, posten: VorhandenerPosten(id));
      await aendern(-130, PostenAnpassen(name: 'Neu', faelligAm: DateTime.utc(2027, 6, 21)));
      final p = (await posten()).single;
      expect((p.betrag, p.name, p.quelle), (-130, 'Steuer 2026 (geschätzt)', ''));
    });

    test('bei 0 € löschen, aber nicht anlegen oder anpassen', () async {
      final id = await neuerPosten();
      for (final wunsch in [neu(), VorhandenerPosten(id, anpassen: true)]) {
        await scheitert(() => trageEin(0.001, posten: wunsch), isArgumentError);
      }
      await trageEin(-1, posten: VorhandenerPosten(id));
      await scheitert(
        () => aendern(0, PostenAnpassen(faelligAm: DateTime.utc(2027, 6, 21))),
        isArgumentError,
      );
      await aendern(0, const PostenLoeschen());
      expect(await posten(), isEmpty);
      expect((await zeile())!.abrechnungId, isNull);
    });

    test('Anpassen und Löschen gibt es nur beim Ändern', () async {
      await scheitert(() => trageEin(-1, posten: const PostenLoeschen()), isArgumentError);
      await scheitert(
        () => trageEin(-1, posten: PostenAnpassen(faelligAm: DateTime.utc(2027, 6, 21))),
        isArgumentError,
      );
    });

    test('ein bezahlter bleibt immer, wie er ist', () async {
      final id = await neuerPosten(bezahltAm: DateTime.utc(2027, 5, 30));
      final vorher = await posten();
      await trageEin(-1, posten: VorhandenerPosten(id, anpassen: true));
      await aendern(-2, PostenAnpassen(faelligAm: DateTime.utc(2027, 6, 21)));
      await aendern(0, const PostenLoeschen());
      expect((await zeile())!.abrechnungId, id);
      await repo.bescheidEntfernen(_rahmen(), person: _gemeinsam, postenLoeschen: true);
      expect(await posten(), vorher);
      expect((await zeile())!.abrechnungId, isNull);
    });

    test('beim Entfernen des Bescheids nur auf Wunsch löschen', () async {
      final id = await neuerPosten();
      await trageEin(-1, posten: VorhandenerPosten(id));
      await repo.bescheidEntfernen(_rahmen(), person: _gemeinsam);
      expect(await posten(), hasLength(1));
      await trageEin(-1, posten: VorhandenerPosten(id));
      await repo.bescheidEntfernen(_rahmen(), person: _gemeinsam, postenLoeschen: true);
      expect(await posten(), isEmpty);
    });
  });

  group('Fristangaben', () {
    test('schreiben genau drei Spalten, leer heißt keine eigene Angabe', () async {
      await gibAb();
      final vorher = (await zeile())!;
      final frist = DateTime.utc(2027, 9, 30);
      await repo.speichereFristangaben(2026, _gemeinsam,
          beratung: true, abgabepflicht: 'pflicht', abweichendeFrist: frist);
      expect(
        await zeile(),
        vorher.copyWith(
          beratung: const Value(true),
          abgabepflicht: const Value('pflicht'),
          fristAbweichend: Value(frist),
        ),
      );
      await repo.speichereFristangaben(2026, _gemeinsam, abgabepflicht: '');
      expect(await zeile(), vorher.copyWith(beratung: const Value(null)));
    });

    test('sind kein Stand; Unmögliches geht nicht', () async {
      await repo.speichereFristangaben(2026, _gemeinsam, beratung: true);
      expect(await repo.formGesperrt(2026), isFalse);
      expect(await haushalt(), isNull);
      await scheitert(
        () => repo.speichereFristangaben(2026, _gemeinsam, abgabepflicht: 'vielleicht'),
        isArgumentError,
      );
      await scheitert(
        () => repo.speichereFristangaben(2026, _gemeinsam,
            abweichendeFrist: DateTime.utc(2026, 12, 31)),
        isArgumentError,
      );
    });
  });

  test('beobachte: das neueste Jahr zuerst, darin nach Person', () async {
    await repo.speichereFristangaben(2025, _gemeinsam, beratung: true);
    await repo.speichereFristangaben(2026, _p2, beratung: true);
    await repo.speichereFristangaben(2026, _p1, beratung: true);
    expect(
      [for (final z in await repo.beobachte().first) (z.steuerjahr, z.person)],
      [(2026, 'Person 1'), (2026, 'Person 2'), (2025, 'Gemeinsam')],
    );
  });

  test('die Fehler nennen Jahr und Person', () {
    expect('${const BescheidVorhanden(2026, _gemeinsam)}',
        'Für 2026 ist schon ein Bescheid eingetragen.');
    expect('${const AbgabeVorhanden(2026, _p1)}',
        'Für 2026 ist bei Person 1 schon eine Abgabe eingetragen.');
    expect('${const KeinBescheid(2026, _p2)}',
        'Für 2026 ist bei Person 2 kein Bescheid eingetragen.');
    expect('${const ErklaerungFehlt(2026, _gemeinsam)}',
        'Für 2026 ist nichts eingetragen, was sich ändern ließe.');
  });

  group('Scheitert ein Teil, bleibt alles wie vorher:', () {
    Future<void> sperre(String vorgang, String tabelle) => db.customStatement(
          'CREATE TRIGGER sperre BEFORE $vorgang ON $tabelle '
          "BEGIN SELECT RAISE(ABORT, 'gesperrt'); END",
        );

    final gesperrt =
        isA<Object>().having((f) => '$f', 'Text', contains('gesperrt'));

    test('Abgabe eintragen', () async {
      await sperre('INSERT', 'steuerhaushalte');
      await scheitert(gibAb, gesperrt);
    });

    test('Abgabe eintragen statt „keine Erklärung“', () async {
      await archiviere(820, vorlaeufig: true);
      await repo.keineErklaerungSetzen(_rahmen(), person: _gemeinsam, am: _heute);
      await sperre('UPDATE', 'jahre');
      await scheitert(gibAb, gesperrt);
    });

    test('Abgabe ändern und zurücknehmen mit dem früheren Haken', () async {
      await alterHaken();
      await sperre('DELETE', 'erledigte_termine');
      await scheitert(
        () => repo.abgabeAendern(_rahmen(), person: _gemeinsam, am: _abgabetag, beratung: true),
        gesperrt,
      );
      await scheitert(
          () => repo.abgabeZuruecknehmen(_rahmen(), person: _gemeinsam), gesperrt);
      await scheitert(() => repo.alterHakenAendern(_rahmen(), am: _abgabetag), gesperrt);
      await scheitert(
        () => repo.alterHakenAendern(
          _rahmen(),
          am: _abgabetag,
          beratung: {_gemeinsam: true},
        ),
        gesperrt,
      );
      await scheitert(() => repo.alterHakenZuruecknehmen(_rahmen()), gesperrt);
      await scheitert(
        () => repo.keineErklaerungSetzen(_rahmen(), person: _gemeinsam, am: _heute),
        gesperrt,
      );
      await scheitert(() => trageEin(1), gesperrt);
    });

    test('den früheren Haken zurücknehmen beim Lösen der Angaben', () async {
      await alterHaken();
      await festgehalten();
      await sperre('DELETE', 'steuerhaushalte');
      await scheitert(() => repo.alterHakenZuruecknehmen(_rahmen()), gesperrt);
      expect(await haken(), hasLength(1));
    });

    test('Abgabe zurücknehmen beim Lösen der Angaben', () async {
      await gibAb();
      await sperre('DELETE', 'steuerhaushalte');
      await scheitert(
          () => repo.abgabeZuruecknehmen(_rahmen(), person: _gemeinsam), gesperrt);
    });

    test('Abgabe zurücknehmen beim Nachführen des Archivs', () async {
      final eine = _rahmen(form: Steuerform.einzeln, erwartet: [_p1]);
      await archiviere(820, vorlaeufig: true);
      await gibAb(rahmen: eine, person: _p2);
      await trageEin(500.1, rahmen: eine, person: _p1);
      await sperre('UPDATE', 'jahre');
      await scheitert(() => repo.abgabeZuruecknehmen(eine, person: _p2), gesperrt);
    });

    test('„keine Erklärung“ setzen', () async {
      await archiviere(820, vorlaeufig: true);
      await sperre('UPDATE', 'jahre');
      await scheitert(
        () => repo.keineErklaerungSetzen(_rahmen(), person: _gemeinsam, am: _heute),
        gesperrt,
      );
    });

    test('„keine Erklärung“ zurücknehmen', () async {
      await archiviere(820, vorlaeufig: true);
      await repo.keineErklaerungSetzen(_rahmen(), person: _gemeinsam, am: _heute);
      await sperre('UPDATE', 'jahre');
      await scheitert(
        () => repo.keineErklaerungZuruecknehmen(_rahmen(), person: _gemeinsam),
        gesperrt,
      );
    });

    test('„keine Erklärung“ zurücknehmen: Wiederherstellen des Archivs', () async {
      await archiviere(null, vorlaeufig: false);
      final spur = await repo.keineErklaerungSetzen(_rahmen(), person: _gemeinsam, am: _heute);
      await sperre('UPDATE', 'jahre');
      await scheitert(
        () => repo.keineErklaerungZuruecknehmen(_rahmen(), person: _gemeinsam, spur: spur),
        gesperrt,
      );
    });

    test('Bescheid eintragen, ändern und entfernen: Archiv gesperrt', () async {
      await archiviere(820, vorlaeufig: true);
      final id = await neuerPosten();
      await sperre('UPDATE', 'jahre');
      await scheitert(
          () => trageEin(-1, posten: VorhandenerPosten(id, anpassen: true)), gesperrt);
      await db.customStatement('DROP TRIGGER sperre');
      await trageEin(-1, posten: VorhandenerPosten(id));
      await sperre('UPDATE', 'jahre');
      await scheitert(
        () => repo.bescheidAendern(
          _rahmen(),
          person: _gemeinsam,
          bescheid: _bescheid(-2),
          posten: PostenAnpassen(faelligAm: _heute),
        ),
        gesperrt,
      );
      await scheitert(
        () => repo.bescheidEntfernen(_rahmen(), person: _gemeinsam, postenLoeschen: true),
        gesperrt,
      );
    });

    test('Bescheid eintragen: Posten gesperrt', () async {
      await archiviere(820, vorlaeufig: true);
      await sperre('INSERT', 'abrechnungen');
      await scheitert(
        () => trageEin(-1, posten: NeuerPosten(name: 'Steuer', faelligAm: _heute)),
        gesperrt,
      );
    });
  });
}
