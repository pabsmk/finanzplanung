// Was der Anbieter der Zuschüsse aus den Angaben des Planjahres macht.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/seed/parameter_seed.dart';
import 'package:finanzplanung/data/seed/parameterlieferungen.dart';
import 'package:finanzplanung/data/steuer_repository.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/domain/zuschuesse/bewilligung.dart';
import 'package:finanzplanung/domain/zuschuesse/zuschuesse.dart';
import 'package:finanzplanung/ui/einstellungen/einstellungen_anbieter.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/zuschuesse/bewilligungen_anbieter.dart';
import 'package:finanzplanung/ui/zuschuesse/zuschuesse_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatenbank db;
  ProviderContainer? container;

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory(), uhr: () => DateTime(2026, 12, 3, 8));
    await db.setzeEinstellung(Einstellung.planjahr, '2026');
    await db.setzeEinstellung(Einstellung.zusammenveranlagung, zusammenveranlagungNein);
    // Nur Person 1 liegt über der Einkommensgrenze der Sparzulage.
    for (final (person, brutto) in [
      (Belegperson.person1, 90000.0),
      (Belegperson.person2, 20000.0),
    ]) {
      await db.into(db.steuerangaben).insertOnConflictUpdate(SteuerangabenCompanion.insert(
            steuerjahr: 2026,
            person: person.bezeichnung,
            bruttolohn: Value(brutto),
          ));
    }
  });
  tearDown(() async {
    container?.dispose();
    container = null;
    await db.close();
  });

  Future<void> setzeStatus(Belegperson person, String status) =>
      (db.update(db.personen)..where((p) => p.person.equals(person.bezeichnung)))
          .write(PersonenCompanion(status: Value(status)));

  /// Die Prüfung zum 03.12.2026 mit dem Stand, den die Datenbank jetzt hat.
  Future<Zuschusspruefung> pruefung() {
    container = ProviderContainer(overrides: [
      datenbankProvider.overrideWithValue(db),
      stichtagProvider.overrideWithValue(DateTime.utc(2026, 12, 3)),
    ]);
    final fertig = Completer<Zuschusspruefung>();
    final abo = container!.listen(zuschussuebersichtProvider, (_, neu) {
      if (fertig.isCompleted) return;
      if (neu.hasError) {
        fertig.completeError(neu.error!);
      } else if (neu.hasValue) {
        fertig.complete(neu.requireValue.pruefung);
      }
    }, fireImmediately: true);
    return fertig.future.timeout(const Duration(seconds: 10)).whenComplete(abo.close);
  }

  void erwarte(Zuschusspruefung p, List<int> arbeitnehmer, String sparzulage) {
    expect([for (final e in p.grundlagen.erklaerungen) e.arbeitnehmer], arbeitnehmer);
    expect(p.zeile(Leistung.sparzulage).statustext, sparzulage);
  }

  test('der Status von Person 2 zählt in ihrer eigenen Erklärung', () async {
    await setzeStatus(Belegperson.person2, 'Rentner');
    erwarte(await pruefung(), [1, 0], '✖ Einkommen zu hoch');
  });

  test('der Status von Person 1 zählt in ihrer eigenen Erklärung', () async {
    await setzeStatus(Belegperson.person1, 'Rentner');
    erwarte(await pruefung(), [0, 1], '● möglich');
  });

  test('eine fehlende Person zählt als Arbeitnehmer', () async {
    await setzeStatus(Belegperson.person1, 'Rentner');
    await (db.delete(db.personen)
          ..where((p) => p.person.equals(Belegperson.person2.bezeichnung)))
        .go();
    erwarte(await pruefung(), [0, 1], '● möglich');
  });

  test('auch ohne Zeile von Person 1 behält Person 2 ihren Status', () async {
    await setzeStatus(Belegperson.person2, 'Rentner');
    await (db.delete(db.personen)
          ..where((p) => p.person.equals(Belegperson.person1.bezeichnung)))
        .go();
    erwarte(await pruefung(), [1, 0], '✖ Einkommen zu hoch');
  });

  Future<void> halteFest(int jahr, {required String status1, required String status2}) =>
      db.into(db.steuerhaushalte).insert(SteuerhaushalteCompanion.insert(
            steuerjahr: Value(jahr),
            form: 'unverheiratet',
            kinder: 0,
            status1: status1,
            status2: status2,
            kirchensteuer1: false,
            kirchensteuer2: false,
            herkunft: 'abgabe',
            festgehaltenAm: DateTime.utc(2026, 12, 1),
          ));

  test('ein festgehaltenes Planjahr behält seinen Status', () async {
    await halteFest(2026, status1: 'Arbeitnehmer', status2: 'Rentner');
    await setzeStatus(Belegperson.person1, 'Rentner');
    erwarte(await pruefung(), [1, 0], '✖ Einkommen zu hoch');
  });

  test('ein anderes festgehaltenes Jahr zählt nicht', () async {
    await halteFest(2025, status1: 'Arbeitnehmer', status2: 'Rentner');
    await setzeStatus(Belegperson.person1, 'Rentner');
    erwarte(await pruefung(), [0, 1], '● möglich');
  });

  test('gibt nur eine Person eine Erklärung ab, zählt Person 2 nicht', () async {
    await db.setzeEinstellung(Einstellung.haushaltsform, 'allein');
    erwarte(await pruefung(), [1], '✖ Einkommen zu hoch');
    container!.dispose();
    await setzeStatus(Belegperson.person1, 'Rentner');
    erwarte(await pruefung(), [0], '–');
  });

  /// Die Übersicht zum [stichtag] mit dem Stand, den die Datenbank jetzt hat.
  Future<Zuschussuebersicht> uebersicht({
    DateTime? stichtag,
    List<Override> dazu = const [],
  }) {
    container?.dispose();
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        datenbankProvider.overrideWithValue(db),
        stichtagProvider.overrideWithValue(stichtag ?? DateTime.utc(2026, 12, 3)),
        ...dazu,
      ],
    );
    final fertig = Completer<Zuschussuebersicht>();
    final abo = container!.listen(zuschussuebersichtProvider, (_, neu) {
      if (fertig.isCompleted) return;
      if (neu.hasError) {
        fertig.completeError(neu.error!);
      } else if (neu.hasValue) {
        fertig.complete(neu.requireValue);
      }
    }, fireImmediately: true);
    return fertig.future.timeout(const Duration(seconds: 10)).whenComplete(abo.close);
  }

  Future<void> wohnung(ZuschussangabenCompanion daten) =>
      db.into(db.zuschussangaben).insertOnConflictUpdate(daten.copyWith(id: const Value(1)));

  Future<void> planjahr(int jahr) => db.setzeEinstellung(Einstellung.planjahr, '$jahr');

  group('was am Wohngeld zu prüfen ist', () {
    Wohngeldpruefung? offen({
      int jahr = 2027,
      bool angaben = true,
      String geprueftAb = '',
      double wohnkosten = 550,
      int schwerbehinderte = 0,
    }) =>
        offeneWohngeldpruefung(
          jahr: jahr,
          angabenVorhanden: angaben,
          geprueftAb: geprueftAb,
          wohnkosten: wohnkosten,
          mietenstufe: 'IV',
          schwerbehinderte: schwerbehinderte,
        );

    test('nur ab 2027, mit Angaben und Wohnkosten und ohne Bestätigung ab 2027', () {
      for (final jahr in [2026, 2027, 2028]) {
        for (final geprueftAb in ['', 'abc', '2026', '2027', '2028']) {
          for (final wohnkosten in [0.0, 0.01, 550.0]) {
            for (final schwerbehinderte in [0, 1]) {
              for (final angaben in [true, false]) {
                final erwartet = jahr >= 2027 &&
                    angaben &&
                    wohnkosten > 0 &&
                    !['2027', '2028'].contains(geprueftAb);
                expect(
                  offen(
                    jahr: jahr,
                    angaben: angaben,
                    geprueftAb: geprueftAb,
                    wohnkosten: wohnkosten,
                    schwerbehinderte: schwerbehinderte,
                  ),
                  erwartet ? (mietenstufe: 'IV', freibetrag: schwerbehinderte == 1) : null,
                  reason: '$jahr, „$geprueftAb“, $wohnkosten €, $schwerbehinderte, $angaben',
                );
              }
            }
          }
        }
      }
    });

    test('die Einstellung und das Planjahr kommen aus der Datenbank', () async {
      await wohnung(const ZuschussangabenCompanion(
        mietenstufe: Value('IV'),
        bruttokaltmiete: Value(550),
        schwerbehinderte: Value(1),
      ));
      expect((await uebersicht()).wohngeldpruefung, isNull);
      await planjahr(2027);
      expect((await uebersicht()).wohngeldpruefung, (mietenstufe: 'IV', freibetrag: true));
      await db.setzeEinstellung(Einstellung.wohngeldGeprueftAb, '2027');
      expect((await uebersicht()).wohngeldpruefung, isNull);
      await planjahr(2028);
      expect((await uebersicht()).wohngeldpruefung, isNull);
    });

    test('ohne gespeicherte Angaben gibt es nichts zu prüfen', () async {
      await planjahr(2027);
      expect((await uebersicht()).wohngeldpruefung, isNull);
    });

    test('beim Eigenheim bringt erst ein laufender Kredit die Wohnkosten', () async {
      await planjahr(2027);
      await wohnung(const ZuschussangabenCompanion(wohnform: Value('Eigenheim')));
      expect((await uebersicht()).wohngeldpruefung, isNull);
      await db.into(db.kredite).insert(KrediteCompanion.insert(
            name: 'Haus',
            kreditsumme: 200000,
            zinssatz: 0.03,
            laufzeitMonate: 240,
            ersteRate: DateTime.utc(2025, 1, 1),
            verwendung: const Value('Baufinanzierung'),
          ));
      final u = await uebersicht();
      expect(u.pruefung.wohngeld.miete, greaterThan(0));
      expect(u.wohngeldpruefung, (mietenstufe: 'I', freibetrag: false));
    });
  });

  group('Kindergeld und Riester', () {
    Future<void> einnahme(String bezeichnung, String kategorie) =>
        db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
              bezeichnung: bezeichnung,
              kategorie: kategorie,
              betrag: 259,
              intervall: 'monatlich',
            ));

    test('Kindergeld steht nur mit Kategorie und Wort unter den Einnahmen', () async {
      Future<bool> erfasst() async => (await uebersicht()).pruefung.grundlagen.kindergeldErfasst;
      expect(await erfasst(), isFalse);
      await einnahme('Wohngeld', kategorieKindergeld);
      await einnahme('Kindergeld', 'Sonstiges');
      expect(await erfasst(), isFalse);
      await einnahme('KINDERGELD erstes Kind', kategorieKindergeld);
      expect(await erfasst(), isTrue);
    });

    test('ein Riester-Beleg zählt mit seinem Steuerjahr, ein anderer gar nicht', () async {
      Future<void> beleg(DateTime datum, String kategorie, {int? steuerjahr}) =>
          db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
                datum: datum,
                beschreibung: 'Beleg',
                steuerkategorie: kategorie,
                betrag: 100,
                steuerjahr: Value(steuerjahr),
              ));
      Future<Set<int>> jahre() async => (await uebersicht()).pruefung.grundlagen.riesterjahre;
      await beleg(DateTime.utc(2025, 4, 1), 'Spenden & Mitgliedsbeiträge');
      expect(await jahre(), isEmpty);
      await beleg(DateTime.utc(2027, 1, 4), kategorieRiester, steuerjahr: 2026);
      expect(await jahre(), {2026});
    });
  });

  group('Bewilligungen', () {
    Future<void> bewilligt(Bewilligungsart art, DateTime von, DateTime bis, double betrag) =>
        db.into(db.bewilligungen).insert(BewilligungenCompanion.insert(
              art: art.text,
              von: Value(von),
              bis: Value(bis),
              betragMonat: Value(betrag),
            ));

    test('sie wirken am Stichtag und im Planjahr', () async {
      await bewilligt(
          Bewilligungsart.wohngeld, DateTime.utc(2026, 1, 1), DateTime.utc(2026, 12, 31), 180);
      var u = await uebersicht();
      expect(u.bewilligungenUnlesbar, isFalse);
      var z = u.pruefung.zeile(Leistung.wohngeld);
      expect((z.statustext, z.monat), ('✔ bewilligt bis 31.12.2026', 180));

      await planjahr(2027);
      u = await uebersicht();
      z = u.pruefung.zeile(Leistung.wohngeld);
      expect(z.bescheid!.stand, Bescheidstand.endetVorher);
      expect(z.monat, u.pruefung.wohngeld.betrag);

      await bewilligt(
          Bewilligungsart.wohngeld, DateTime.utc(2027, 1, 1), DateTime.utc(2027, 12, 31), 210);
      z = (await uebersicht()).pruefung.zeile(Leistung.wohngeld);
      expect((z.statustext, z.monat), ('✔ bewilligt ab 01.01.2027', 210));
      z = (await uebersicht(stichtag: DateTime.utc(2027, 1, 1)))
          .pruefung
          .zeile(Leistung.wohngeld);
      expect((z.statustext, z.monat), ('✔ bewilligt bis 31.12.2027', 210));
    });

    test('nicht lesbar: Die Schätzung bleibt stehen', () async {
      await bewilligt(
          Bewilligungsart.wohngeld, DateTime.utc(2026, 1, 1), DateTime.utc(2026, 12, 31), 180);
      final u = await uebersicht(dazu: [
        bewilligungenProvider.overrideWith((ref) => Stream.error(StateError('gesperrt'))),
      ]);
      expect(u.bewilligungenUnlesbar, isTrue);
      expect(u.pruefung.bescheide, isEmpty);
      expect(u.pruefung.zeilen, hasLength(14));
    });

    test('solange sie laden, lädt auch die Prüfung', () async {
      final frei = Completer<List<Bewilligung>>();
      container = ProviderContainer(overrides: [
        datenbankProvider.overrideWithValue(db),
        stichtagProvider.overrideWithValue(DateTime.utc(2026, 12, 3)),
        bewilligungenProvider.overrideWith((ref) => Stream.fromFuture(frei.future)),
      ]);
      final fertig = Completer<void>();
      container!.listen(zuschussuebersichtProvider, (_, neu) {
        if (neu.hasValue && !fertig.isCompleted) fertig.complete();
      }, fireImmediately: true);
      // Alles andere ist da.
      await container!.read(einstellungenProvider.future);
      await container!.read(zuschussangabenProvider.future);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(container!.read(zuschussuebersichtProvider).isLoading, isTrue);
      expect(container!.read(zuschussuebersichtProvider).hasValue, isFalse);
      frei.complete(const []);
      await fertig.future.timeout(const Duration(seconds: 10));
    });
  });

  group('die offene Übersicht', () {
    test('folgt Bewilligungen, Bestätigung und Tageswechsel von selbst', () async {
      await wohnung(const ZuschussangabenCompanion(
        mietenstufe: Value('IV'),
        bruttokaltmiete: Value(550),
      ));
      List<Override> am(DateTime stichtag) => [
            datenbankProvider.overrideWithValue(db),
            stichtagProvider.overrideWithValue(stichtag),
          ];
      final offen = container = ProviderContainer(overrides: am(DateTime.utc(2026, 12, 31)));
      offen.listen(zuschussuebersichtProvider, (_, _) {});

      /// Wartet, bis die Übersicht ohne neues Öffnen den Stand [erwartet] zeigt.
      Future<void> bis(Object? Function(Zuschussuebersicht) was, Object? erwartet) async {
        Object? ist;
        for (var i = 0; i < 500; i++) {
          final u = offen.read(zuschussuebersichtProvider).value;
          ist = u == null ? 'lädt' : was(u);
          if (ist == erwartet) return;
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(ist, erwartet);
      }

      Object? text(Zuschussuebersicht u) => u.pruefung.zeile(Leistung.wohngeld).bescheid?.text;
      Future<int> bewilligt() => db.into(db.bewilligungen).insert(
            BewilligungenCompanion.insert(
              art: Bewilligungsart.wohngeld.text,
              von: Value(DateTime.utc(2026, 1, 1)),
              bis: Value(DateTime.utc(2026, 12, 31)),
              betragMonat: const Value(180),
            ),
          );

      await bis(text, null);
      final id = await bewilligt();
      await bis(text, 'bewilligt bis 31.12.2026');
      await (db.delete(db.bewilligungen)..where((b) => b.id.equals(id))).go();
      await bis(text, null);
      await bewilligt();
      await bis(text, 'bewilligt bis 31.12.2026');
      offen.updateOverrides(am(DateTime.utc(2027, 1, 1)));
      await bis(text, 'abgelaufen am 31.12.2026');

      await planjahr(2027);
      await bis((u) => u.wohngeldpruefung, (mietenstufe: 'IV', freibetrag: false));
      await offen.read(zuschuesseRepositoryProvider).bestaetigeWohngeldangaben(2027);
      await bis((u) => u.wohngeldpruefung, null);
    });

    test('nicht lesbare Einstellungen sind ein Fehler, ladende zeigen keinen Wert', () async {
      await expectLater(
        uebersicht(dazu: [
          einstellungenProvider.overrideWith((ref) => Stream.error(StateError('gesperrt'))),
        ]),
        throwsStateError,
      );
      container!.dispose();
      final frei = Completer<Map<String, String>>();
      final laedt = container = ProviderContainer(overrides: [
        datenbankProvider.overrideWithValue(db),
        stichtagProvider.overrideWithValue(DateTime.utc(2026, 12, 3)),
        einstellungenProvider.overrideWith((ref) => Stream.fromFuture(frei.future)),
      ]);
      laedt.listen(zuschussuebersichtProvider, (_, _) {});
      await laedt.read(zuschussangabenProvider.future);
      await laedt.read(bewilligungenProvider.future);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final stand = laedt.read(zuschussuebersichtProvider);
      expect((stand.isLoading, stand.hasValue), (true, false));
    });
  });

  group('der Pauschbetrag beim Wohngeld', () {
    // Eigene Lieferungen, damit eine spätere Bestätigung der Werte nichts ändert.
    final lieferungen = [
      parameterlieferungen.first,
      const Parameterlieferung(nummer: 2, jahre: {
        2027: [
          GelieferterWert('P_ANPausch', 1430, 'Entwurf', vorlaeufig: true),
          GelieferterWert('P_KiG', 267, 'Entwurf', vorlaeufig: true),
        ],
      }),
    ];
    const bestaetigung = Parameterlieferung(nummer: 3, jahre: {
      2027: [GelieferterWert('P_ANPausch', 1430, 'beschlossen')],
    });

    /// Eine Person mit 18.000 € Lohn und 550 € Miete in Stufe IV.
    setUp(() async {
      await db.setzeEinstellung(Einstellung.haushaltsform, 'allein');
      await wohnung(const ZuschussangabenCompanion(
        mietenstufe: Value('IV'),
        erwachsene: Value(1),
        bruttokaltmiete: Value(550),
      ));
      for (final jahr in [2027, 2028]) {
        await db.into(db.steuerangaben).insert(SteuerangabenCompanion.insert(
              steuerjahr: jahr,
              person: Belegperson.person1.bezeichnung,
              bruttolohn: const Value(18000),
              lohnsteuer: const Value(500),
              rvArbeitnehmer: const Value(1674),
            ));
      }
    });

    Future<void> setze(double pauschbetrag) => db.customStatement(
          "UPDATE parameterwerte SET wert = ? WHERE schluessel = 'P_ANPausch' "
          'AND gueltig_ab_jahr = 2027',
          [pauschbetrag],
        );

    Future<Zuschussuebersicht> im(int jahr, [List<Parameterlieferung>? geliefert]) async {
      await planjahr(jahr);
      return uebersicht(dazu: [
        parameterlieferungenProvider.overrideWithValue(geliefert ?? lieferungen),
      ]);
    }

    (double, double?, double, double?) stand(Zuschussuebersicht u) => (
          u.pruefung.regeln.pauschbetrag,
          u.pruefung.regeln.vorlaeufigerPauschbetrag,
          u.pruefung.wohngeld.betrag,
          u.pruefung.vorlaeufigesWohngeld?.betrag,
        );
    double angesetzt(Zuschussuebersicht u) => container!
        .read(steueruebersichtFuerProvider(u.jahr))
        .requireValue
        .schaetzung
        .person1
        .werbungskostenAngesetzt;

    test('vorläufig: Das Wohngeld rechnet mit dem letzten beschlossenen, die Steuer nicht',
        () async {
      await setze(1430);
      for (final jahr in [2027, 2028]) {
        final u = await im(jahr);
        expect(stand(u), (1230, 1430, 301, 307), reason: '$jahr');
        expect(angesetzt(u), 1430, reason: '$jahr');
      }
      expect((await im(2027)).geltendesKindergeld, 259);
    });

    test('höhere Werbungskosten zählen in der Steuer, beim Wohngeld nicht', () async {
      await setze(1430);
      await db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
            datum: DateTime.utc(2027, 2, 1),
            beschreibung: 'Laptop',
            steuerkategorie: steuerkategorienliste
                .firstWhere((k) => k.bereich == Steuerbereich.werbungskosten)
                .name,
            person: Value(Belegperson.person1.bezeichnung),
            betrag: 3000,
          ));
      final u = await im(2027);
      expect(angesetzt(u), 3000);
      expect(stand(u), (1230, 1430, 301, 307));
    });

    test('ein eigener Betrag gilt, ohne Angabe daneben', () async {
      await setze(1300);
      final u = await im(2027);
      expect((u.pruefung.regeln.pauschbetrag, u.pruefung.regeln.vorlaeufigerPauschbetrag),
          (1300, null));
      expect(u.pruefung.person1.werbungskosten, 1300);
      expect(u.pruefung.vorlaeufigesWohngeld, isNull);
    });

    test('selbst eingetragen, aber gleich dem vorläufigen: Es bleibt beim geltenden', () async {
      await setze(1300);
      await setze(1430);
      expect(stand(await im(2027)), (1230, 1430, 301, 307));
    });

    test('bestätigt eine spätere Lieferung den Betrag, rechnet das Wohngeld damit', () async {
      await setze(1430);
      expect(stand(await im(2027, [...lieferungen, bestaetigung])), (1430, null, 307, null));
    });

    test('2026 bleibt es beim Pauschbetrag des Jahres', () async {
      final u = await im(2026);
      expect((u.pruefung.regeln.pauschbetrag, u.pruefung.vorlaeufigesWohngeld), (1230, null));
      expect(u.geltendesKindergeld, isNull);
    });

    test('die Aktivrente kommt aus der Steuerschätzung an', () async {
      await (db.update(db.personen)
            ..where((p) => p.person.equals(Belegperson.person1.bezeichnung)))
          .write(PersonenCompanion(
        status: const Value('Rentner mit Job'),
        geburtsdatum: Value(DateTime.utc(1950, 5, 1)),
      ));
      await (db.update(db.steuerangaben)..where((s) => s.steuerjahr.equals(2027)))
          .write(const SteuerangabenCompanion(bruttolohn: Value(30000)));
      final u = await im(2027);
      expect(u.pruefung.person1.angaben.aktivrente, 24000);
      expect((u.pruefung.person1.werbungskosten, u.pruefung.person1.summe), (1230, 28770));
    });
  });

  group('Pflegebeitrag und Grundsicherung im Alter', () {
    /// Eine Person mit 1.000 € gesetzlicher Rente; ohne Kind.
    Future<Zuschusspruefung> rentner(
      DateTime geboren, {
      bool? hatKinder,
      double heizkosten = 310,
    }) async {
      await db.setzeEinstellung(Einstellung.haushaltsform, 'allein');
      await db.setzeEinstellung(Einstellung.anzahlKinder, '0');
      await db.delete(db.steuerangaben).go();
      await (db.update(db.personen)
            ..where((p) => p.person.equals(Belegperson.person1.bezeichnung)))
          .write(PersonenCompanion(
        status: const Value('Rentner'),
        geburtsdatum: Value(geboren),
        elterneigenschaft: Value(hatKinder),
      ));
      await db.into(db.rentenangaben).insertOnConflictUpdate(RentenangabenCompanion.insert(
            person: Belegperson.person1.bezeichnung,
            gesetzlicheRente: const Value(1000),
          ));
      await wohnung(ZuschussangabenCompanion(
        erwachsene: const Value(1),
        heizkosten: Value(heizkosten),
      ));
      return (await uebersicht()).pruefung;
    }

    void erwarte(
      Zuschusspruefung p, {
      required double netto,
      required double grundsicherung,
      required String status,
      required String rundfunk,
    }) {
      expect(p.bedarfGrundsicherung, 873);
      expect(p.grundlagen.rentenNetto, closeTo(netto, 1e-9));
      final z = p.zeile(Leistung.grundsicherung);
      expect(z.monat, closeTo(grundsicherung, 1e-9));
      expect(z.text, status);
      expect(p.zeile(Leistung.rundfunkbeitrag).text, rundfunk);
    }

    test('vor 1940 geboren: kein Zuschlag, der Bedarf ist gedeckt', () async {
      erwarte(
        await rentner(DateTime.utc(1950, 7, 14)),
        netto: 870.5,
        grundsicherung: 2.5,
        status: 'prüfen – Sozialamt',
        rundfunk: 'bei Grundsicherung möglich',
      );
      for (final (geboren, hatKinder) in [
        (DateTime.utc(1939, 12, 31), null),
        (DateTime.utc(1950, 7, 14), true),
      ]) {
        final p = await rentner(geboren, hatKinder: hatKinder);
        erwarte(
          p,
          netto: 876.5,
          grundsicherung: 0,
          status: 'Bedarf gedeckt',
          rundfunk: 'nur bei Sozialleistungen',
        );
        expect((p.wohngeld.betrag, p.kinderzuschlag), (0, 0));
        expect(p.zeile(Leistung.sozialtarife).status, Zuschussstatus.entfaellt);
      }
    });

    test('mit 1940 beginnt der Zuschlag; er ändert Betrag und Summe um 6 €', () async {
      final ab1940 = await rentner(DateTime.utc(1940, 1, 1), heizkosten: 400);
      final davor = await rentner(DateTime.utc(1939, 12, 31), heizkosten: 400);
      expect(ab1940.zeile(Leistung.grundsicherung).monat, closeTo(92.5, 1e-9));
      expect(davor.zeile(Leistung.grundsicherung).monat, closeTo(86.5, 1e-9));
      expect(ab1940.zusaetzlichMoeglich - davor.zusaetzlichMoeglich, closeTo(6, 1e-9));
    });
  });
}
