// Die Angaben je Steuerjahr, die Steuerübersicht daraus und die Quellen der
// Rückfrage zu früheren Jahren.
import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/data/posten_repository.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/rente/rente.dart';
import 'package:finanzplanung/domain/steuer/abgabe.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/jahresangaben.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/ui/einstellungen/einstellungen_anbieter.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresabschluss_anbieter.dart';
import 'package:finanzplanung/ui/jahresplan/jahresplan_anbieter.dart';
import 'package:finanzplanung/ui/posten/posten_anbieter.dart';
import 'package:finanzplanung/ui/steuer/erklaerungen_anbieter.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/steuer/vorauszahlungen_anbieter.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/wohnungen_anbieter.dart';
import 'package:flutter/widgets.dart' show Placeholder;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'mappe_daten.dart';
import 'steuerumgebung.dart';

/// Fragt bei jedem Lesen neu, ob der Strom [name] frei ist.
class _WechselndesSteuerRepository extends GehaltenesSteuerRepository {
  _WechselndesSteuerRepository(AppDatenbank db, String name, this._frei)
      : super(db, name, Future.value());

  final Future<void> Function() _frei;

  @override
  Future<void> get frei => _frei();
}

/// Ebenso für die Nebenkosten.
class _WechselndesNebenkostenRepository extends GehaltenesNebenkostenRepository {
  _WechselndesNebenkostenRepository(AppDatenbank db, String name, this._frei)
      : super(db, name, Future.value());

  final Future<void> Function() _frei;

  @override
  Future<void> get frei => _frei();
}

void main() {
  late Steuerumgebung u;

  setUp(() async {
    u = Steuerumgebung();
    await u.vorbereiten();
  });
  tearDown(() => u.schliesse());

  Future<Jahresstand> stand([int jahr = 2026]) {
    u.starte();
    return u.wert(jahresangabenProvider(jahr));
  }

  Future<(Steuerform, bool)> form([int jahr = 2026]) async {
    final s = await stand(jahr);
    return (s.angaben.form, s.formAngenommen);
  }

  /// Alle sechs Werte zum Vergleichen.
  Object werte(Jahresangaben a) =>
      (a.form, a.kinder, a.status1, a.status2, a.kirche1, a.kirche2);

  Future<Steueruebersicht> uebersicht([int jahr = 2026]) {
    u.starte();
    return u.wert(steueruebersichtFuerProvider(jahr));
  }

  group('Angaben des Jahres', () {
    test('die festgehaltene Zeile geht vor Einstellungen und Personen', () async {
      await u.einstellungForm(Steuerform.zusammen);
      await u.db.setzeEinstellung(Einstellung.anzahlKinder, '3');
      await u.person(p1, const PersonenCompanion(kirchensteuer: Value(false)));
      await u.haushalt(2026, 'einzeln',
          kinder: 1, status1: 'Rentner', kirche1: true, kirche2: true);
      final s = await stand();
      expect(werte(s.angaben), (Steuerform.einzeln, 1, 'Rentner', 'Arbeitnehmer', true, true));
      expect((s.formAngenommen, s.herkunft, s.festgehaltenAm), (false, 'abgabe', tag(2027, 3, 1)));

      // Die Übersicht rechnet mit genau diesen Angaben, das Jahr danach nicht.
      final jahr = await uebersicht();
      expect(werte(jahr.jahresstand.angaben), werte(s.angaben));
      expect(
        (jahr.schaetzung.form, jahr.schaetzung.haushalt.kinder),
        (Steuerform.einzeln, 1),
      );
      expect(
        (jahr.schaetzung.person1.angaben.status, jahr.schaetzung.person1.angaben.kirchenmitglied),
        ('Rentner', true),
      );
      final danach = await stand(2027);
      expect((danach.angaben.form, danach.angaben.kinder), (Steuerform.zusammen, 3));
      expect((danach.herkunft, danach.angaben.kirche1), (null, false));
    });

    test('ein festgehaltenes Jahr bleibt, wie es ist, wenn sich alles andere ändert', () async {
      await u.lohn(2026, p1);
      await u.haushalt(2026, 'allein');
      final vorher = (await uebersicht()).schaetzung.erstattung;
      await u.einstellungForm(Steuerform.zusammen);
      await u.db.setzeEinstellung(Einstellung.anzahlKinder, '2');
      await u.person(
          p1, const PersonenCompanion(status: Value('Rentner'), kirchensteuer: Value(true)));
      expect((await uebersicht()).schaetzung.erstattung, vorher);
    });

    test('ein unbekannter Text der Form zählt wie keine Zeile', () async {
      await u.haushalt(2026, 'Kommune', kinder: 4, status1: 'Rentner');
      final s = await stand();
      expect((s.angaben.form, s.formAngenommen), (Steuerform.allein, true));
      expect((s.angaben.kinder, s.angaben.status1, s.herkunft), (0, 'Arbeitnehmer', null));
    });

    test('jede gewählte Form gilt ohne Annahme', () async {
      for (final f in Steuerform.values) {
        await u.einstellungForm(f);
        expect(await form(), (f, false));
      }
    });

    test('ohne Wahl und ohne eine zweite Person: allein, angenommen', () async {
      await u.lohn(2026, p1);
      expect(await form(), (Steuerform.allein, true));
    });

    final angaben = <String, Future<void> Function()>{
      'Name': () => u.person(p2, const PersonenCompanion(name: Value('Petra'))),
      'Geburtsdatum': () =>
          u.person(p2, PersonenCompanion(geburtsdatum: Value(tag(1980, 5, 1)))),
      'Arbeitslohn': () => u.lohn(2026, p2),
      'Lohnersatz': () =>
          u.steuerperson(2026, p2, const SteuerpersonenCompanion(lohnersatz: Value(500))),
      'eigenem Kapitalbetrag 0': () =>
          u.steuerperson(2026, p2, const SteuerpersonenCompanion(kapitalertraege: Value(0))),
      'Rente': () => u.db.into(u.db.rentenangaben).insert(RentenangabenCompanion.insert(
            person: p2.bezeichnung,
            rentenbeginn: Value(tag(2020, 1, 1)),
            gesetzlicheRente: const Value(900),
          )),
      'eigenem Beleg': () => u.beleg(tag(2026, 4, 1), 50, wer: p2),
    };
    for (final MapEntry(key: name, value: anlegen) in angaben.entries) {
      test('Person 2 nur mit $name: unverheiratet, angenommen', () async {
        await anlegen();
        expect(await form(), (Steuerform.unverheiratet, true));
      });
    }

    test('Angaben von Person 2 aus einem anderen Jahr zählen nicht', () async {
      await u.lohn(2025, p2);
      await u.steuerperson(2027, p2, const SteuerpersonenCompanion(lohnersatz: Value(500)));
      await u.beleg(tag(2025, 12, 31), 50, wer: p2);
      expect(await form(), (Steuerform.allein, true));
      expect(await form(2025), (Steuerform.unverheiratet, true));
      expect(await form(2027), (Steuerform.unverheiratet, true));
    });

    final quellen = <String, Override Function(Future<void> frei)>{
      for (final name in [
        'belege', 'lohn', 'steuerpersonen', 'renten', 'anpassungen', 'haushalte', //
      ])
        name: (frei) => steuerRepositoryProvider
            .overrideWithValue(GehaltenesSteuerRepository(u.db, name, frei)),
      'Einstellungen': (frei) =>
          einstellungenProvider.overrideWith((ref) => zurueckgehalten(u.einstellungen(), frei)),
      'Personen': (frei) => personenProvider
          .overrideWith((ref) => zurueckgehalten(u.db.select(u.db.personen).watch(), frei)),
    };
    for (final MapEntry(key: quelle, value: halte) in quellen.entries) {
      test('solange „$quelle“ lädt, gibt es keine vorschnelle Form', () async {
        await u.lohn(2026, p2);
        final frei = Completer<void>();
        u.starte(dazu: [halte(frei.future)]);
        final formen = <Steuerform?>[];
        u.container.listen(jahresangabenProvider(2026),
            (_, neu) => formen.add(neu.value?.angaben.form), fireImmediately: true);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(u.container.read(jahresangabenProvider(2026)).isLoading, isTrue);
        frei.complete();
        await u.wert(jahresangabenProvider(2026));
        expect(formen.whereType<Steuerform>().toSet(), {Steuerform.unverheiratet});
      });
    }

    test('ein Lesefehler ist ein Fehler, keine Annahme', () async {
      u.starte(dazu: [
        personenProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
      ]);
      expect(await u.fehler(jahresangabenProvider(2026)), isA<StateError>());
      expect(u.container.read(jahresangabenProvider(2026)).hasValue, isFalse);
    });

    test('beim Neuladen laden die Angaben, die Schätzung bleibt stehen', () async {
      final strom = StreamController<List<PersonZeile>>.broadcast();
      addTearDown(() {
        strom.close();
      });
      final personen = await u.db.select(u.db.personen).get();
      u.starte(dazu: [personenProvider.overrideWith((ref) => strom.stream)]);
      u.container.listen(jahresangabenProvider(2026), (_, _) {});
      u.container.listen(steuerquellenProvider(2026), (_, _) {});
      u.container.listen(steueruebersichtFuerProvider(2026), (_, _) {});
      strom.add(personen);
      await u.wert(steuerquellenProvider(2026));
      await u.wert(steueruebersichtFuerProvider(2026));

      u.container.invalidate(personenProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(u.container.read(jahresangabenProvider(2026)).hasValue, isFalse);
      expect(u.container.read(steuerquellenProvider(2026)).isLoading, isTrue);
      expect(u.container.read(steueruebersichtFuerProvider(2026)).hasValue, isTrue);
      strom.add(personen);
      await u.wert(jahresangabenProvider(2026));
    });

    test('beim Neuladen der Einnahmen gilt nichts aus der vorigen Datenbank', () async {
      final strom = StreamController<List<Posten>>.broadcast();
      addTearDown(() {
        strom.close();
      });
      u.starte(dazu: [
        postenzeilenProvider(Postenart.einnahme).overrideWith((ref) => strom.stream),
      ]);
      u.container.listen(steuerquellenProvider(2026), (_, _) {});
      u.container.listen(erklaerungsjahrProvider(2026), (_, _) {});
      strom.add(const []);
      await u.wert(erklaerungsjahrProvider(2026));

      // Der Betragsverlauf ist schon wieder da, die Einnahmen noch nicht.
      u.container.invalidate(postenzeilenProvider(Postenart.einnahme));
      u.container.invalidate(betragsstaendeProvider(Postenart.einnahme));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(u.container.read(steuerquellenProvider(2026)).isLoading, isTrue);
      expect(u.container.read(erklaerungsjahrProvider(2026)).hasValue, isFalse);
      strom.add(const []);
      await u.wert(erklaerungsjahrProvider(2026));
    });
  });

  group('Steuerübersicht', () {
    test('die Beispieldaten ergeben Erstattung und Pflicht der Mappe', () async {
      await ladeMappe(u.db);
      final s = await uebersicht();
      expect(s.schaetzung.erstattung, closeTo(4621.25, 0.005));
      expect(s.schaetzung.form, Steuerform.zusammen);
      expect((s.zweiErklaerungen, s.formAngenommen, s.ohnePerson2), (false, false, false));
      final pflicht = pruefePflicht(
        s.schaetzung.erklaerungen.single,
        grundfreibetragBeschlossen: s.grundfreibetragBeschlossen,
      );
      expect(pflicht.lage, Pflichtlage.pflicht);
      expect(pflicht.gruende, [Pflichtgrund.nebeneinkuenfte]);
    });

    test('Person 2 fehlt nur bei gewähltem oder festgehaltenem „allein“', () async {
      await u.lohn(2026, p1);
      var s = await uebersicht();
      expect((s.schaetzung.form, s.formAngenommen, s.ohnePerson2),
          (Steuerform.allein, true, false));
      await u.einstellungForm(Steuerform.allein);
      s = await uebersicht();
      expect((s.formAngenommen, s.ohnePerson2), (false, true));
      await u.einstellungForm(Steuerform.unverheiratet);
      s = await uebersicht();
      expect((s.ohnePerson2, s.zweiErklaerungen), (false, true));
      await u.haushalt(2026, 'allein');
      expect((await uebersicht()).ohnePerson2, isTrue);
    });

    test('eine gemeinsame Erklärung mit leerer Person 2 ist erkennbar', () async {
      await u.einstellungForm(Steuerform.zusammen);
      await u.lohn(2026, p1);
      var s = await uebersicht();
      expect((s.person2Benutzt, s.zusammenOhnePerson2), (false, true));
      // Die App stellt nichts still um.
      expect((s.schaetzung.form, s.ohnePerson2), (Steuerform.zusammen, false));
      // Auch bei festgehaltenen Angaben; bei jeder anderen Form geht es darum nicht.
      await u.haushalt(2026, 'zusammen');
      expect((await uebersicht()).zusammenOhnePerson2, isTrue);
      await u.einstellungForm(Steuerform.allein);
      s = await uebersicht(2027);
      expect((s.person2Benutzt, s.zusammenOhnePerson2), (false, false));
      // Eine einzige Angabe im Jahr genügt, und nur in diesem Jahr.
      await u.einstellungForm(Steuerform.zusammen);
      await u.lohn(2026, p2);
      s = await uebersicht();
      expect((s.person2Benutzt, s.zusammenOhnePerson2), (true, false));
      expect((await uebersicht(2027)).zusammenOhnePerson2, isTrue);
    });

    test('hatEinkuenfte zählt beide Personen, bei „allein“ nur Person 1', () async {
      await u.lohn(2026, p2);
      for (final f in Steuerform.values) {
        await u.einstellungForm(f);
        expect((await uebersicht()).hatEinkuenfte, f != Steuerform.allein, reason: f.name);
      }
      await u.lohn(2026, p1, brutto: 1);
      await u.einstellungForm(Steuerform.allein);
      expect((await uebersicht()).hatEinkuenfte, isTrue);
    });

    test('vorläufig ist nur Lohn, den es gibt und der zählt', () async {
      await u.einstellungForm(Steuerform.unverheiratet);
      await u.lohn(2026, p1, vorlaeufig: true, brutto: 0, steuer: 0);
      await u.lohn(2026, p2, vorlaeufig: true);
      expect((await uebersicht()).lohnVorlaeufig, (false, true));
      await u.einstellungForm(Steuerform.allein);
      expect((await uebersicht()).lohnVorlaeufig, (false, false));
    });

    test('Lohn fehlt nach einem Vorjahr mit Lohn, bis ein Betrag dasteht', () async {
      await u.einstellungForm(Steuerform.unverheiratet);
      await u.lohn(2025, p1);
      await u.lohn(2025, p2);
      var s = await uebersicht();
      expect(s.lohnFehlt, (true, true));
      expect((s.lohn, s.lohnVorjahr.$1?.steuerjahr), ((null, null), 2025));
      // Schon die Lohnsteuer allein ist eine Eingabe.
      await u.lohn(2026, p1, brutto: 0, steuer: 1);
      s = await uebersicht();
      expect(s.lohnFehlt, (false, true));
      await u.einstellungForm(Steuerform.allein);
      expect((await uebersicht()).lohnFehlt, (false, false));
    });

    test('ohne Vorjahr fehlt Lohn nur Arbeitnehmern in einem Jahr mit Einkünften', () async {
      await u.einstellungForm(Steuerform.unverheiratet);
      expect((await uebersicht()).lohnFehlt, (false, false));
      await u.lohn(2026, p1);
      expect((await uebersicht()).lohnFehlt, (false, true));
      await u.person(p2, const PersonenCompanion(status: Value('Rentner')));
      expect((await uebersicht()).lohnFehlt, (false, false));
      // Wer schon eine Rente bekommt, hat als Arbeitnehmer nicht zwingend Lohn.
      await u.person(p2, const PersonenCompanion(status: Value('Arbeitnehmer')));
      expect((await uebersicht()).lohnFehlt, (false, true));
      await u.db.into(u.db.rentenangaben).insert(RentenangabenCompanion.insert(
            person: p2.bezeichnung,
            rentenbeginn: Value(tag(2020, 1, 1)),
            betriebsrente: const Value(1000),
          ));
      expect((await uebersicht()).lohnFehlt, (false, false));
    });

    test('ist über Person 2 nichts bekannt, fehlt bei gemeinsamer Erklärung nur Lohn 1',
        () async {
      await u.einstellungForm(Steuerform.zusammen);
      // Ohne Vorjahr: Person 2 ist als Arbeitnehmer angelegt, das Jahr hat Lohn.
      await u.lohn(2026, p1);
      var s = await uebersicht();
      expect((s.zusammenOhnePerson2, s.lohnFehlt), (true, (false, false)));
      // Auch Lohn im Vorjahr ändert daran nichts; Person 1 wird weiter gemeldet.
      await u.lohn(2027, p1);
      await u.lohn(2027, p2);
      s = await uebersicht(2028);
      expect((s.zusammenOhnePerson2, s.lohnFehlt), (true, (true, false)));
      // Ein eigener Name genügt, und Person 2 wird wieder gemeldet.
      await u.namen();
      s = await uebersicht(2028);
      expect((s.zusammenOhnePerson2, s.lohnFehlt), (false, (true, true)));
      expect((await uebersicht()).lohnFehlt, (false, true));
    });

    test('die Angaben je Person kommen in der Rechnung an', () async {
      await u.einstellungForm(Steuerform.einzeln);
      await u.steuerperson(
        2026,
        p2,
        const SteuerpersonenCompanion(
          steuerklasse: Value('V'),
          lohnersatz: Value(1200),
          mehrereArbeitgeber: Value(true),
          freibetrag: Value(true),
          kapitalertraege: Value(300),
          kapitalertragsteuer: Value(70),
        ),
      );
      final s = await uebersicht();
      final a = s.schaetzung.person2.angaben;
      expect((a.steuerklasse, a.lohnersatz, a.mehrereArbeitgeber, a.freibetrag),
          ('V', 1200, true, true));
      expect((a.kapitalertraege, a.kapitalertragsteuer), (300, 70));
      expect((s.steuerpersonen.$1, s.steuerpersonen.$2?.steuerklasse), (null, 'V'));
    });

    test('ein Beleg zählt im gewählten Steuerjahr, sonst im Jahr seines Datums', () async {
      await u.beleg(tag(2027, 1, 5), 80, steuerjahr: 2026);
      await u.beleg(tag(2026, 6, 1), 20);
      double summe(Steueruebersicht s) =>
          s.schaetzung.belege.belege
              .where((b) => b.steuerjahr == s.schaetzung.haushalt.steuerjahr)
              .fold(0, (x, b) => x + b.betrag);
      expect(summe(await uebersicht()), 100);
      expect(summe(await uebersicht(2027)), 0);
      expect([for (final b in (await uebersicht()).belege) b.herkunft], everyElement(isNull));
    });

    test('ein unendlicher Betrag ist ein Fehler des Jahres, das Lesen nicht', () async {
      await u.lohn(2026, p1, brutto: double.infinity);
      u.starte();
      expect(await u.fehler(steueruebersichtFuerProvider(2026)), isA<UnsupportedError>());
      final gelesen = await u.sobald(steuerquellenProvider(2026), (w) => !w.isLoading);
      expect(gelesen.hasError, isFalse);
    });

    test('fehlt ein Parameter, ist die Übersicht ein Fehler, das Lesen nicht', () async {
      await (u.db.delete(u.db.parameterwerte)..where((p) => p.schluessel.equals('P_GFB'))).go();
      u.starte();
      expect(await u.fehler(steueruebersichtFuerProvider(2026)), isA<StateError>());
      final gelesen = await u.sobald(steuerquellenProvider(2026), (w) => !w.isLoading);
      expect(gelesen.hasError, isFalse);
    });

    test('fehlt ein Wert, mit dem das Modul Steuer die Schätzung erklärt, nennt der Fehler ihn',
        () async {
      for (final schluessel in [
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
      ]) {
        final auswahl = u.db.select(u.db.parameterwerte)
          ..where((p) => p.schluessel.equals(schluessel));
        final zeilen = await auswahl.get();
        expect(zeilen, isNotEmpty, reason: schluessel);
        await (u.db.delete(u.db.parameterwerte)..where((p) => p.schluessel.equals(schluessel)))
            .go();
        u.starte();
        final w = await u.sobald(steueruebersichtFuerProvider(2026), (w) => !w.isLoading);
        expect(
          w.error,
          isA<StateError>().having((e) => e.message, 'Text', contains(schluessel)),
          reason: schluessel,
        );
        await u.db.batch((b) => b.insertAll(u.db.parameterwerte, zeilen));
      }
      expect((await uebersicht()).schaetzung.haushalt.steuerjahr, 2026);
    });
  });

  group('Pflegebeitrag und Angabe zu Kindern', () {
    Future<void> rente(Belegperson wer, {double betrag = 1500, DateTime? ab}) =>
        u.db.into(u.db.rentenangaben).insertOnConflictUpdate(RentenangabenCompanion.insert(
              person: wer.bezeichnung,
              rentenbeginn: Value(ab ?? tag(2020, 1, 1)),
              gesetzlicheRente: Value(betrag),
            ));
    Future<void> angabe(Belegperson wer, bool? hatKinder) =>
        u.person(wer, PersonenCompanion(elterneigenschaft: Value(hatKinder)));

    test('Angabe und Geburtsdatum kommen in der Rechnung an', () async {
      await u.einstellungForm(Steuerform.einzeln);
      await u.person(
        p1,
        PersonenCompanion(
          geburtsdatum: Value(tag(1939, 12, 31)),
          elterneigenschaft: const Value(false),
        ),
      );
      await angabe(p2, true);
      final s = (await uebersicht()).schaetzung;
      final (a, b) = (s.person1.angaben, s.person2.angaben);
      expect((a.elterneigenschaft, a.geburtsdatum), (false, tag(1939, 12, 31)));
      expect((b.elterneigenschaft, b.geburtsdatum), (true, null));
      expect(
        (s.person1.pflegebeitragsgrund, s.person2.pflegebeitragsgrund),
        (Pflegebeitragsgrund.vor1940, Pflegebeitragsgrund.kinderAngegeben),
      );
    });

    test('ohne Angabe entscheidet die Kinderzahl des Steuerjahres', () async {
      await rente(p1);
      await u.haushalt(2026, 'allein', kinder: 1);
      Future<(Pflegebeitragsgrund, double)> person1(int jahr) async {
        final p = (await uebersicht(jahr)).schaetzung.person1;
        return (p.pflegebeitragsgrund, p.basisKvPv);
      }

      // Heute lebt kein Kind im Haushalt; 2026 ist mit einem festgehalten.
      expect(await person1(2026), (Pflegebeitragsgrund.kinderImHaushalt, 2223));
      expect((await person1(2027)).$1, Pflegebeitragsgrund.kinderlosAngenommen);
      // Die eigene Angabe gilt in jedem Jahr, auch im festgehaltenen.
      await angabe(p1, false);
      expect(await person1(2026), (Pflegebeitragsgrund.kinderlosAngegeben, 2331));
      await angabe(p1, true);
      expect(await person1(2026), (Pflegebeitragsgrund.kinderAngegeben, 2223));
      expect((await person1(2027)).$1, Pflegebeitragsgrund.kinderAngegeben);
    });

    test('die Angabe allein macht aus einer keine zwei Erklärungen', () async {
      await u.lohn(2026, p1);
      await angabe(p2, true);
      final s = await uebersicht();
      expect((s.schaetzung.form, s.person2Benutzt), (Steuerform.allein, false));
    });

    test('angenommen ist der Zuschlag nur mit gesetzlicher Rente und ohne Angabe', () async {
      Future<bool> angenommen([int jahr = 2026]) async =>
          (await uebersicht(jahr)).pflegebeitragAngenommen;
      await u.einstellungForm(Steuerform.allein);
      expect(await angenommen(), isFalse);
      // Beginnt die Rente erst 2027, zählt sie 2026 noch nicht.
      await rente(p1, ab: tag(2027, 1, 1));
      expect((await angenommen(), await angenommen(2027)), (false, true));
      await rente(p1);
      expect(await angenommen(), isTrue);
      for (final hatKinder in [true, false]) {
        await angabe(p1, hatKinder);
        expect(await angenommen(), isFalse, reason: '$hatKinder');
      }
      await angabe(p1, null);
      await u.db.setzeEinstellung(Einstellung.anzahlKinder, '1');
      expect(await angenommen(), isFalse);
      await u.db.setzeEinstellung(Einstellung.anzahlKinder, '0');
      await u.person(p1, PersonenCompanion(geburtsdatum: Value(tag(1939, 12, 31))));
      expect(await angenommen(), isFalse);
      await u.person(p1, PersonenCompanion(geburtsdatum: Value(tag(1940, 1, 1))));
      expect(await angenommen(), isTrue);
    });

    test('Person 2 zählt nur, wenn ihre Spalte dasteht', () async {
      await rente(p2);
      for (final f in Steuerform.values) {
        await u.einstellungForm(f);
        final s = await uebersicht();
        expect((s.ohnePerson2, s.pflegebeitragAngenommen),
            (f == Steuerform.allein, f != Steuerform.allein), reason: f.name);
      }
      await angabe(p2, true);
      await u.einstellungForm(Steuerform.zusammen);
      expect((await uebersicht()).pflegebeitragAngenommen, isFalse);
    });
  });

  group('Steuerklasse des Vorjahres', () {
    test('kommt aus den gespeicherten Zeilen des Vorjahres', () async {
      expect((await uebersicht()).steuerklassenVorjahr, (null, null));
      Future<void> klasse(int jahr, Belegperson wer, String? klasse) =>
          u.steuerperson(jahr, wer, SteuerpersonenCompanion(steuerklasse: Value(klasse)));
      await klasse(2024, p1, 'I');
      await klasse(2025, p1, 'III');
      await klasse(2026, p1, 'IV');
      expect((await uebersicht()).steuerklassenVorjahr, ('III', null));
      await klasse(2025, p2, null);
      expect((await uebersicht()).steuerklassenVorjahr, ('III', null));
      await klasse(2026, p2, 'V');
      expect((await uebersicht(2027)).steuerklassenVorjahr, ('IV', 'V'));
    });

    test('ein leerer Text ist kein Vorschlag', () async {
      await u.steuerperson(2025, p1, const SteuerpersonenCompanion(steuerklasse: Value('')));
      await u.steuerperson(2025, p2, const SteuerpersonenCompanion(steuerklasse: Value('V')));
      expect((await uebersicht()).steuerklassenVorjahr, (null, 'V'));
    });

    test('kommt auch, wenn sich das Vorjahr nicht rechnen lässt', () async {
      await u.lohn(2025, p1, brutto: double.infinity);
      await u.steuerperson(
          2025, p1, const SteuerpersonenCompanion(steuerklasse: Value('III')));
      await u.steuerperson(2025, p2, const SteuerpersonenCompanion(steuerklasse: Value('V')));
      final s = await uebersicht();
      expect(await u.fehler(steueruebersichtFuerProvider(2025)), isA<UnsupportedError>());
      expect(s.steuerklassenVorjahr, ('III', 'V'));
    });
  });

  group('Belege aus der Nebenkostenabrechnung', () {
    Future<double> summe35a(int jahr) async {
      final s = await uebersicht(jahr);
      return [
        for (final b in s.schaetzung.belege.belege)
          if (b.steuerjahr == jahr && b.kategorie == 'Haushaltsnahe Dienstleistungen') b.betrag,
      ].fold<double>(0, (x, b) => x + b);
    }

    Future<void> festhalten({int steuerjahr = 2026}) async {
      u.starte();
      final s = await u.wert(paragraf35aStandProvider(1));
      await NebenkostenRepository(u.db).halteParagraf35aFest(
        eckdatenId: 1,
        betraege: s.betraege,
        steuerjahr: steuerjahr,
        am: tag(2026, 12, 3),
      );
    }

    test('sie zählen im Jahr des Zugangs mit den Texten der festgehaltenen', () async {
      await u.abrechnung(haushaltsnah: 300, zugang: tag(2026, 11, 14));
      final b = (await uebersicht()).schaetzung.belege.belege.single;
      final texte = belegtexte35a(Paragraf35a.haushaltsnah);
      expect((b.automatisch, b.beschreibung, b.kategorie, b.datum),
          (true, texte.beschreibung, texte.kategorie, tag(2026, 11, 14)));
      expect((await summe35a(2026), await summe35a(2027)), (300, 0));
    });

    test('laden die Abrechnungen neu, bleibt die Schätzung stehen, die Quellen laden', () async {
      await u.abrechnung(haushaltsnah: 300, zugang: tag(2026, 11, 14));
      final zeilen = await NebenkostenRepository(u.db).beobachteAbrechnungen().first;
      final strom = StreamController<List<Eckdatenzeile>>.broadcast();
      addTearDown(() {
        strom.close();
      });
      u.starte(dazu: [abrechnungszeilenProvider.overrideWith((ref) => strom.stream)]);
      u.container.listen(steuerquellenProvider(2026), (_, _) {});
      u.container.listen(steueruebersichtFuerProvider(2026), (_, _) {});
      strom.add(zeilen);
      await u.wert(steuerquellenProvider(2026));
      await u.wert(steueruebersichtFuerProvider(2026));

      u.container.invalidate(abrechnungszeilenProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(u.container.read(steuerquellenProvider(2026)).isLoading, isTrue);
      final stand = u.container.read(steueruebersichtFuerProvider(2026));
      expect(stand.requireValue.schaetzung.belege.belege.single.betrag, 300);
      strom.add(zeilen);
      await u.wert(steuerquellenProvider(2026));
    });

    test('eine nicht lesbare neben einer lesbaren ist ein Fehler, der Abschluss geht weiter',
        () async {
      await u.lohn(2026, p1);
      await u.abrechnung(haushaltsnah: 300, zugang: tag(2026, 11, 14));
      final zweite = await u.abrechnung(jahr: 2024);
      await u.db.customStatement(
        "UPDATE nebenkosteneckdaten SET von = 'kaputt' WHERE id = $zweite",
      );
      u.starte();
      expect(await u.fehler(steueruebersichtFuerProvider(2026)), isNotNull);
      expect(await u.fehler(steuerquellenProvider(2026)), isNotNull);
      // Welche Erklärungen das Jahr braucht, steht ohne sie nicht fest.
      expect((await u.wert(steuererwartungProvider(2026))).sicher, isFalse);
    });

    test('ohne lesbare Wohnungen steht auch nicht fest, welche Erklärungen zu erwarten sind',
        () async {
      await u.lohn(2026, p1);
      await u.abrechnung(haushaltsnah: 300, zugang: tag(2026, 11, 14));
      u.starte(dazu: [
        wohnungenProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
      ]);
      expect(await u.fehler(steueruebersichtFuerProvider(2026)), isNotNull);
      expect(await u.fehler(steuererwartungProvider(2026)), isNotNull);
    });

    test('ohne Zugang gibt es keine', () async {
      await u.abrechnung(haushaltsnah: 300);
      expect(await summe35a(2026), 0);
    });

    test('nach dem Festhalten zählt der Betrag einmal, nach dem Löschen gar nicht', () async {
      await u.abrechnung(haushaltsnah: 300, zugang: tag(2026, 11, 14));
      await festhalten();
      expect(await summe35a(2026), 300);
      final b = (await uebersicht()).schaetzung.belege.belege.single;
      expect((b.automatisch, b.herkunft), (false, belegherkunftNebenkosten));
      await u.db.delete(u.db.steuerbelege).go();
      expect(await summe35a(2026), 0);
    });

    test('zwei Abrechnungen in einem Jahr zählen beide', () async {
      await u.abrechnung(haushaltsnah: 300, zugang: tag(2026, 2, 1));
      await festhalten();
      // Die nächste ist noch nicht festgehalten.
      await u.abrechnung(haushaltsnah: 320.40, zugang: tag(2026, 11, 14));
      expect(await summe35a(2026), closeTo(620.40, 1e-9));
    });

    test('eine neue Abrechnung im Folgejahr lässt das alte Jahr unverändert', () async {
      await u.abrechnung(haushaltsnah: 300, zugang: tag(2026, 11, 14));
      await festhalten();
      await u.abrechnung(jahr: 2026, zugang: tag(2027, 2, 10));
      expect((await summe35a(2026), await summe35a(2027)), (300, 0));
    });
  });

  group('Quellen der Rückfrage', () {
    Future<Jahresangabenquellen> quellen({DateTime? stichtag}) {
      u.starte(stichtag: stichtag);
      return u.wert(jahresangabenquellenProvider);
    }

    test('eine leere Datenbank hat keine Jahre', () async {
      final q = await quellen();
      expect([...q.jahreMitDaten, ...q.jahreMitStand, ...q.festgehalteneJahre], isEmpty);
    });

    test('Jahre mit Daten: Lohn, Lohnersatz, Kapitalbeträge und Belege', () async {
      await u.lohn(2019, p1, brutto: 0, steuer: 0);
      await u.lohn(2020, p1);
      await u.steuerperson(2018, p1, const SteuerpersonenCompanion(lohnersatz: Value(0)));
      await u.steuerperson(2021, p2, const SteuerpersonenCompanion(lohnersatz: Value(10)));
      await u.steuerperson(2022, p2, const SteuerpersonenCompanion(kapitalertraege: Value(0)));
      await u.db.into(u.db.steuerjahre).insert(
          SteuerjahreCompanion.insert(
              steuerjahr: const Value(2023), kapitalertraege: const Value(0)));
      await u.db
          .into(u.db.steuerjahre)
          .insert(SteuerjahreCompanion.insert(steuerjahr: const Value(2017)));
      await u.beleg(tag(2025, 1, 5), 80, steuerjahr: 2024);
      await u.abrechnung(haushaltsnah: 300, zugang: tag(2025, 11, 14));
      expect((await quellen()).jahreMitDaten, {2020, 2021, 2022, 2023, 2024, 2025});
    });

    test('eine Rate zählt in ihrem Steuerjahr und im Jahr ihrer Kirchensteuer', () async {
      Future<Set<int>> jahre({
        required DateTime faelligAm,
        int steuerjahr = 2027,
        DateTime? bezahltAm,
        double kirchensteuer = 20,
      }) async {
        await u.db.delete(u.db.steuervorauszahlungen).go();
        await u.rate(faelligAm,
            steuerjahr: steuerjahr, bezahltAm: bezahltAm, kirchensteuer: kirchensteuer);
        return (await quellen()).jahreMitDaten;
      }

      final dezember = tag(2027, 12, 10);
      final januar = tag(2028, 1, 5);
      expect(await jahre(faelligAm: dezember, bezahltAm: januar), {2027, 2028});
      expect(await jahre(faelligAm: dezember), {2027});
      expect(await jahre(faelligAm: tag(2028, 4, 15)), {2027, 2028});
      expect(await jahre(faelligAm: tag(2028, 4, 15), kirchensteuer: 0), {2027});
      expect(await jahre(faelligAm: dezember, bezahltAm: januar, kirchensteuer: 0), {2027});
      // Offen zählt der Zahltag: Silvester 2028 ist ein Sonntag.
      final silvester = tag(2028, 12, 31);
      expect(await jahre(faelligAm: silvester, steuerjahr: 2028), {2028, 2029});
      expect(await jahre(faelligAm: silvester, steuerjahr: 2028, bezahltAm: silvester), {2028});
    });

    test('ein Jahr mit offener Erklärung zählt mit, auch wenn es nur Renten hat', () async {
      await u.person(p1, const PersonenCompanion(status: Value('Rentner')));
      await u.db.into(u.db.rentenangaben).insert(RentenangabenCompanion.insert(
            person: p1.bezeichnung,
            rentenbeginn: Value(tag(2020, 1, 1)),
            gesetzlicheRente: const Value(3000),
          ));
      expect((await quellen()).jahreMitDaten, {2026});
      expect((await quellen(stichtag: tag(2027, 1, 1))).jahreMitDaten, {2026, 2027});
    });

    test('ein Jahr, das sich nicht rechnen lässt, zählt vorsichtig mit', () async {
      await (u.db.delete(u.db.parameterwerte)..where((p) => p.schluessel.equals('P_GFB'))).go();
      expect((await quellen()).jahreMitDaten, {2026});
    });

    test('Jahre mit Stand: eigene Zeile oder geltender Haken, nicht Beiwerk', () async {
      await u.erklaerung(2025, p1, const SteuererklaerungenCompanion(beratung: Value(true)));
      await u.erklaerung(
          2026, p1, SteuererklaerungenCompanion(abgegebenAm: Value(tag(2027, 3, 1))));
      await u.haken(2024, tag(2025, 5, 1));
      await u.archivjahr(2023, steuer: 100, vorlaeufig: false);
      expect((await quellen()).jahreMitStand, {2024, 2026});
    });

    test('festgehalten sind nur Zeilen mit bekannter Form, aufsteigend', () async {
      await u.haushalt(2026, 'allein');
      await u.haushalt(2024, 'einzeln');
      await u.haushalt(2025, 'Kommune');
      expect((await quellen()).festgehalteneJahre, [2024, 2026]);
    });

    test('betroffen: nur Jahre, die sich verschieben, Festgehaltenes nie', () async {
      await u.einstellungForm(Steuerform.allein);
      for (final jahr in [2023, 2024, 2025, 2026]) {
        await u.lohn(jahr, p1);
      }
      await u.haushalt(2024, 'allein');
      await u.haken(2023, tag(2024, 5, 1));
      final q = await quellen();
      expect(q.betroffen(laufendesJahr: 2026), isEmpty);
      final jahre = q.betroffen(laufendesJahr: 2026, form: Steuerform.einzeln, ohneJahr: 2026);
      expect([for (final b in jahre) (b.jahr, b.gesperrt)], [(2023, true), (2025, false)]);
      expect(jahre.first.bisher.form, Steuerform.allein);
      expect([for (final b in q.betroffen(laufendesJahr: 2025, kinder: 2)) b.jahr], [2023, 2025]);
    });

    test('eine gedachte Änderung der Person verschiebt Status und angenommene Form', () async {
      await u.lohn(2026, p1);
      final id = (await (u.db.select(u.db.personen)
                ..where((p) => p.person.equals(p2.bezeichnung)))
              .getSingle())
          .id;
      final q = await quellen();
      final dann = q.ohneZeile(2026, person: (
        id: id,
        daten: const PersonenCompanion(name: Value('Petra'), status: Value('Rentner')),
      ));
      expect((dann.form, dann.status2), (Steuerform.unverheiratet, 'Rentner'));
      expect(q.ohneZeile(2026).form, Steuerform.allein);
      expect(werte(q.stand(2026).angaben), werte(q.ohneZeile(2026)));
    });

    final gehalten = <String, Override Function(Future<void> frei)>{
      for (final name in [
        'belege', 'lohn', 'steuerpersonen', 'steuerjahre', 'renten', 'anpassungen', 'haushalte', //
      ])
        name: (frei) => steuerRepositoryProvider
            .overrideWithValue(GehaltenesSteuerRepository(u.db, name, frei)),
      for (final name in ['abrechnungen', 'positionen', 'festgehaltene Belege'])
        name: (frei) => nebenkostenRepositoryProvider
            .overrideWithValue(GehaltenesNebenkostenRepository(u.db, name, frei)),
      'Wohnungen': (frei) => wohnungenProvider.overrideWith((ref) =>
          zurueckgehalten(ref.watch(wohnungenRepositoryProvider).beobachte(), frei)),
      'Erklärungen': (frei) => steuererklaerungenRepositoryProvider
          .overrideWithValue(GehaltenesErklaerungenRepository(u.db, frei)),
      'Vorauszahlungen': (frei) => vorauszahlungenProvider.overrideWith(
          (ref) => zurueckgehalten(u.db.select(u.db.steuervorauszahlungen).watch(), frei)),
      'erledigte Termine': (frei) => erledigteTermineProvider
          .overrideWith((ref) => zurueckgehalten(u.db.select(u.db.erledigteTermine).watch(), frei)),
      'Archivjahre': (frei) => archivjahreProvider
          .overrideWith((ref) => zurueckgehalten(u.db.select(u.db.jahre).watch(), frei)),
      'einmalige Posten': (frei) => abrechnungenProvider
          .overrideWith((ref) => zurueckgehalten(u.db.select(u.db.abrechnungen).watch(), frei)),
      'Personen': (frei) => personenProvider
          .overrideWith((ref) => zurueckgehalten(u.db.select(u.db.personen).watch(), frei)),
      'Einstellungen': (frei) =>
          einstellungenProvider.overrideWith((ref) => zurueckgehalten(u.einstellungen(), frei)),
      'Einnahmen': (frei) => postenzeilenProvider(Postenart.einnahme)
          .overrideWith((ref) => zurueckgehalten(Stream.value(const []), frei)),
      'Parameter': (frei) => parameterzeilenProvider
          .overrideWith((ref) => zurueckgehalten(u.db.select(u.db.parameterwerte).watch(), frei)),
    };
    for (final MapEntry(key: name, value: halte) in gehalten.entries) {
      test('solange „$name“ lädt, gibt es keine Quellen', () async {
        await u.lohn(2024, p1);
        final frei = Completer<void>();
        u.starte(dazu: [halte(frei.future)]);
        final abo = u.container.listen(jahresangabenquellenProvider, (_, _) {});
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect((abo.read().isLoading, abo.read().hasValue), (true, false));
        frei.complete();
        expect((await u.wert(jahresangabenquellenProvider)).jahreMitDaten, {2024});
      });
    }

    for (final MapEntry(key: name, value: quelle) in <String, Override Function()>{
      'Archivjahre': () =>
          archivjahreProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
      'einmalige Posten': () =>
          abrechnungenProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
      'Vorauszahlungen': () =>
          vorauszahlungenProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
      'Intervalle': () =>
          intervalleProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
      'Einnahmen': () => postenzeilenProvider(Postenart.einnahme)
          .overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
      'Betragsverlauf': () => betragsstaendeProvider(Postenart.einnahme)
          .overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
      'Parameter': () =>
          parameterzeilenProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
      'Einstellungen': () =>
          einstellungenProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
    }.entries) {
      test('$name nicht lesbar: ein Fehler, kein Jahr mit Daten', () async {
        u.starte(dazu: [quelle()]);
        final q = await u.sobald(
            jahresangabenquellenProvider, (w) => !w.isLoading && (w.hasValue || w.hasError));
        expect(q.hasValue, isFalse);
        expect(q.error, isA<StateError>());
      });
    }

    test('ohne lesbares Planjahr gibt es einen Fehler und kein endloses Laden', () async {
      await u.db.setzeEinstellung(Einstellung.planjahr, 'abc');
      u.starte();
      final fehler = await u.fehler(jahresangabenquellenProvider);
      expect(fehler, isA<PlanjahrUnlesbar>().having((f) => f.wert, 'wert', 'abc'));
      expect(await u.fehler(steuerquellenProvider(2026)), isA<PlanjahrUnlesbar>());
    });
  });

  group('jahresangabenquellenLesen', () {
    /// Ein Widget über den Anbietern von [u]; das Lesen selbst läuft in echter
    /// Zeit, also innerhalb von runAsync.
    Future<WidgetRef> widgetRef(WidgetTester tester) async {
      late WidgetRef ref;
      await tester.pumpWidget(UncontrolledProviderScope(
        container: u.container,
        child: Consumer(builder: (context, r, _) {
          ref = r;
          return const Placeholder();
        }),
      ));
      return ref;
    }

    testWidgets('wartet, bis die letzte Quelle da ist', (tester) async {
      await tester.runAsync(() => u.lohn(2024, p1));
      // Erst in runAsync angelegt: Aus der Testzeit käme das Signal nie an.
      late Completer<void> frei;
      u.starte(dazu: [
        archivjahreProvider
            .overrideWith((ref) => zurueckgehalten(u.db.select(u.db.jahre).watch(), frei.future)),
      ]);
      final ref = await widgetRef(tester);
      await tester.runAsync(() async {
        frei = Completer<void>();
        Jahresangabenquellen? ergebnis;
        final gelesen = jahresangabenquellenLesen(ref).then((q) => ergebnis = q);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(ergebnis, isNull);
        frei.complete();
        await gelesen;
        expect(ergebnis?.jahreMitDaten, {2024});
      });
    });

    testWidgets('sieht, was sich seit dem letzten Lesen geändert hat', (tester) async {
      u.starte();
      final ref = await widgetRef(tester);
      // Zwischen den Aufrufen hört niemand zu; die Ströme stehen dann still.
      final jahre = await tester.runAsync(() async {
        final vorher = (await jahresangabenquellenLesen(ref)).jahreMitDaten;
        await u.lohn(2024, p1);
        await u.haushalt(2023, 'allein');
        await u.beleg(tag(2022, 5, 5), 50);
        await u.bescheid(2021, gemeinsam, 100);
        final nachher = await jahresangabenquellenLesen(ref);
        return [
          vorher,
          nachher.jahreMitDaten,
          nachher.festgehalteneJahre,
          nachher.jahreMitStand,
        ];
      });
      expect(jahre, [isEmpty, {2022, 2024}, [2023], {2021}]);
    });

    // Jede Quelle für sich: Bliebe eine beim Neulesen aus, hinge ihr alter
    // Fehler für immer fest.
    for (final MapEntry(key: name, value: quelle)
        in <String, Override Function(Future<void> Function() frei)>{
      for (final name in [
        'belege', 'lohn', 'steuerpersonen', 'steuerjahre', 'renten', 'anpassungen', 'haushalte', //
      ])
        name: (frei) => steuerRepositoryProvider
            .overrideWithValue(_WechselndesSteuerRepository(u.db, name, frei)),
      for (final name in ['abrechnungen', 'positionen', 'festgehaltene Belege'])
        name: (frei) => nebenkostenRepositoryProvider
            .overrideWithValue(_WechselndesNebenkostenRepository(u.db, name, frei)),
      'Wohnungen': (frei) => wohnungenProvider.overrideWith((ref) =>
          zurueckgehalten(ref.watch(wohnungenRepositoryProvider).beobachte(), frei())),
      'Erklärungen': (frei) => steuererklaerungenProvider.overrideWith(
          (ref) => zurueckgehalten(u.db.select(u.db.steuererklaerungen).watch(), frei())),
      'Vorauszahlungen': (frei) => vorauszahlungenProvider.overrideWith(
          (ref) => zurueckgehalten(u.db.select(u.db.steuervorauszahlungen).watch(), frei())),
      'Personen': (frei) => personenProvider
          .overrideWith((ref) => zurueckgehalten(u.db.select(u.db.personen).watch(), frei())),
      'Einstellungen': (frei) => einstellungenProvider
          .overrideWith((ref) => zurueckgehalten(u.einstellungen(), frei())),
      'erledigte Termine': (frei) => erledigteTermineProvider.overrideWith(
          (ref) => zurueckgehalten(u.db.select(u.db.erledigteTermine).watch(), frei())),
      'Archivjahre': (frei) => archivjahreProvider
          .overrideWith((ref) => zurueckgehalten(u.db.select(u.db.jahre).watch(), frei())),
      'einmalige Posten': (frei) => abrechnungenProvider.overrideWith(
          (ref) => zurueckgehalten(u.db.select(u.db.abrechnungen).watch(), frei())),
      'Einnahmen': (frei) => postenzeilenProvider(Postenart.einnahme)
          .overrideWith((ref) => zurueckgehalten(Stream.value(const []), frei())),
      'Betragsverlauf der Einnahmen': (frei) => betragsstaendeProvider(Postenart.einnahme)
          .overrideWith((ref) => zurueckgehalten(Stream.value(const {}), frei())),
      'Intervalle': (frei) => intervalleProvider
          .overrideWith((ref) => zurueckgehalten(Stream.value(const {}), frei())),
      'Parameter': (frei) => parameterzeilenProvider.overrideWith(
          (ref) => zurueckgehalten(u.db.select(u.db.parameterwerte).watch(), frei())),
    }.entries) {
      testWidgets('$name erst nicht lesbar, dann wieder', (tester) async {
        await tester.runAsync(() => u.lohn(2024, p1));
        var kaputt = true;
        u.starte(dazu: [
          // Dem Fehler hört erst jemand zu, wenn der Strom gelesen wird.
          quelle(() => kaputt
              ? (Future<void>.error(StateError('nicht lesbar'))..ignore())
              : Future.value()),
        ]);
        final ref = await widgetRef(tester);
        await tester.runAsync(() async {
          await expectLater(
            jahresangabenquellenLesen(ref).timeout(const Duration(seconds: 5)),
            throwsA(isA<StateError>()),
          );
          kaputt = false;
          final q = await jahresangabenquellenLesen(ref).timeout(const Duration(seconds: 5));
          expect(q.jahreMitDaten, {2024});
        });
      });
    }

    // Eine Ausnahme versucht Riverpod von selbst noch einmal, einen Error nicht.
    for (final fehler in <Object>[StateError('kaputt'), Exception('kaputt')]) {
      for (final beobachtet in [false, true]) {
        testWidgets(
            'erholt sich nach ${fehler is Error ? 'einem Error' : 'einer Ausnahme'}'
            '${beobachtet ? ', auch wenn jemand zuhört' : ''}', (tester) async {
          await tester.runAsync(() => u.lohn(2024, p1));
          var kaputt = true;
          u.starte(dazu: [
            personenProvider.overrideWith((ref) => kaputt
                ? Stream.error(fehler is Error ? StateError('kaputt') : Exception('kaputt'))
                : u.db.select(u.db.personen).watch()),
            // Auch eine Quelle, die erst über andere Anbieter hineinkommt.
            intervalleProvider.overrideWith((ref) => kaputt
                ? Stream.error(StateError('Intervalle'))
                : Stream.value(const {'monatlich': 12})),
          ]);
          final ref = await widgetRef(tester);
          await tester.runAsync(() async {
            if (beobachtet) u.container.listen(jahresangabenquellenProvider, (_, _) {});
            await expectLater(jahresangabenquellenLesen(ref), throwsA(isNotNull));
            // Solange es kaputt bleibt, scheitert auch der nächste Versuch.
            await expectLater(jahresangabenquellenLesen(ref), throwsA(isNotNull));
            kaputt = false;
            final q = await jahresangabenquellenLesen(ref).timeout(const Duration(seconds: 5));
            expect(q.jahreMitDaten, {2024});
          });
        });
      }
    }
  });

  group('jede Quelle einzeln zurückgehalten', () {
    Future<void> pruefe(List<Override> Function(Future<void> frei) dazu) async {
      await u.lohn(2026, p1);
      final frei = Completer<void>();
      u.starte(dazu: dazu(frei.future));
      final abo = u.container.listen(steueruebersichtFuerProvider(2026), (_, _) {});
      final gelesen = u.container.listen(steuerquellenProvider(2026), (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect((abo.read().isLoading, abo.read().hasValue), (true, false));
      expect(gelesen.read().isLoading, isTrue);
      frei.complete();
      expect((await u.wert(steueruebersichtFuerProvider(2026))).hatEinkuenfte, isTrue);
    }

    for (final name in [
      'belege', 'lohn', 'steuerpersonen', 'steuerjahre', 'renten', 'anpassungen', 'haushalte', //
    ]) {
      test(name, () => pruefe((frei) => [
            steuerRepositoryProvider
                .overrideWithValue(GehaltenesSteuerRepository(u.db, name, frei)),
          ]));
    }
    for (final name in ['abrechnungen', 'positionen']) {
      test(name, () => pruefe((frei) => [
            nebenkostenRepositoryProvider
                .overrideWithValue(GehaltenesNebenkostenRepository(u.db, name, frei)),
          ]));
    }
    test('Wohnungen', () => pruefe((frei) => [
          wohnungenProvider.overrideWith((ref) =>
              zurueckgehalten(ref.watch(wohnungenRepositoryProvider).beobachte(), frei)),
        ]));
    test('Vorauszahlungen', () => pruefe((frei) => [
          vorauszahlungenProvider.overrideWith(
              (ref) => zurueckgehalten(u.db.select(u.db.steuervorauszahlungen).watch(), frei)),
        ]));
    test('Personen', () => pruefe((frei) => [
          personenProvider.overrideWith(
              (ref) => zurueckgehalten(u.db.select(u.db.personen).watch(), frei)),
        ]));
    test('Intervalle', () => pruefe((frei) => [
          intervalleProvider.overrideWith((ref) => zurueckgehalten(Stream.value(const {}), frei)),
        ]));
    test('Einstellungen', () => pruefe((frei) => [
          einstellungenProvider.overrideWith((ref) => zurueckgehalten(u.einstellungen(), frei)),
        ]));
    test('Einnahmen', () => pruefe((frei) => [
          postenzeilenProvider(Postenart.einnahme)
              .overrideWith((ref) => zurueckgehalten(Stream.value(const []), frei)),
        ]));
    test('Betragsverlauf der Einnahmen', () => pruefe((frei) => [
          betragsstaendeProvider(Postenart.einnahme)
              .overrideWith((ref) => zurueckgehalten(Stream.value(const {}), frei)),
        ]));
    test('Parameter', () => pruefe((frei) => [
          parameterzeilenProvider.overrideWith(
              (ref) => zurueckgehalten(u.db.select(u.db.parameterwerte).watch(), frei)),
        ]));
  });

  test('laden die Wohnungen oder die Haken neu, behält die Schätzung ihren Wert', () async {
    await u.lohn(2026, p1);
    await u.abrechnung(haushaltsnah: 200, zugang: tag(2026, 11, 14));
    for (final neuGelesen in [wohnungenRepositoryProvider, erledigteTermineRepositoryProvider]) {
      var frei = Completer<void>()..complete();
      u.starte(dazu: [
        wohnungenProvider.overrideWith((ref) => zurueckgehalten(
            ref.watch(wohnungenRepositoryProvider).beobachte(), frei.future)),
        erledigteTermineProvider.overrideWith((ref) => zurueckgehalten(
            ref.watch(erledigteTermineRepositoryProvider).beobachte(), frei.future)),
      ]);
      final schaetzung = u.container.listen(steueruebersichtFuerProvider(2026), (_, _) {});
      final quellen = u.container.listen(steuerquellenProvider(2026), (_, _) {});
      final vorher = (await u.wert(steueruebersichtFuerProvider(2026))).schaetzung;
      await u.wert(steuerquellenProvider(2026));
      frei = Completer<void>();
      u.container.invalidate(neuGelesen);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(schaetzung.read().value?.schaetzung.erstattung, vorher.erstattung);
      // Danach wird geschrieben; an den Haken hängt keine der Quellen.
      expect(quellen.read().isLoading, neuGelesen == wohnungenRepositoryProvider);
      frei.complete();
      await u.wert(steuerquellenProvider(2026));
    }
  });

  test('ein vorläufiger Grundfreibetrag nennt den zuletzt beschlossenen', () async {
    u.starte(dazu: [
      parameterjahrProvider(2027).overrideWith((ref) => ref
          .watch(parameterjahrProvider(2026))
          .whenData((p) => Parameterjahr(
                satz: p.satz,
                stand: p.stand,
                anzahl: p.anzahl,
                ohneStand: 0,
                vorlaeufig: 1,
                zuletztBeschlossen: const {'P_GFB': 12000},
              ))),
    ]);
    expect((await u.wert(steueruebersichtFuerProvider(2027))).grundfreibetragBeschlossen, 12000);
  });
}
