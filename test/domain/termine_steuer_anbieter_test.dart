// Die Termine der Steuer in der Terminliste: Abgabefristen aller offenen
// Jahre, was nach dem Bescheid zu tun ist, und was davon bei Windows
// vorgemerkt wird.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart' show euro;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/erledigte_termine_repository.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart' show Belegperson;
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/ui/einstellungen/einstellungen_anbieter.dart';
import 'package:finanzplanung/ui/steuer/erklaerungen_anbieter.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../ui/steuerumgebung.dart';

/// Ein Jahr ohne einen einzigen Steuerparameter: Es lässt sich nicht rechnen.
Override _ohneParameter(int jahr) => parameterjahrProvider(jahr).overrideWithValue(
      AsyncData(Parameterjahr(
        satz: Parametersatz(jahr, const {}),
        stand: jahr,
        anzahl: 0,
        ohneStand: 0,
        vorlaeufig: 0,
      )),
    );

/// Ein Jahr, das nicht zu Ende lädt.
Override _laedt(int jahr) =>
    parameterjahrProvider(jahr).overrideWithValue(const AsyncLoading());

void main() {
  late Steuerumgebung u;

  setUp(() async {
    u = Steuerumgebung();
    await u.vorbereiten();
  });
  tearDown(() => u.schliesse());

  /// Tag und Bezeichnung der Termine der Steuer und der einmaligen Posten.
  List<(DateTime, String)> zeilen(Terminliste liste) => [
        for (final t in liste.termine)
          if (t.eintrag.quelle case Terminquelle.steuer || Terminquelle.abrechnungen)
            (t.datum, t.eintrag.bezeichnung),
      ];

  /// Dieselben am [stichtag], sobald alle Steuerjahre gerechnet sind.
  Future<List<(DateTime, String)>> am(DateTime stichtag, {List<Override> dazu = const []}) async {
    u.starte(stichtag: stichtag, dazu: dazu);
    final abo = u.container.listen(terminlisteProvider, (_, _) {});
    await u.wert(vormerktermineProvider);
    final liste = abo.read().requireValue;
    abo.close();
    return zeilen(liste);
  }

  Future<void> allein({List<int> jahre = const [2026], double lohn = 40000}) async {
    await u.einstellungForm(Steuerform.allein);
    for (final j in jahre) {
      await u.lohn(j, p1, brutto: lohn);
    }
  }

  Future<void> zuZweit() async {
    await u.namen();
    await u.einstellungForm(Steuerform.unverheiratet);
    await u.lohn(2026, p1);
    await u.lohn(2026, p2, brutto: 30000, steuer: 3000);
  }

  Future<void> pflicht(int jahr, [Belegperson? wer]) => u.erklaerung(
      jahr, wer ?? gemeinsam, const SteuererklaerungenCompanion(abgabepflicht: Value('pflicht')));

  Future<int> posten(double betrag, DateTime faelligAm, {DateTime? bezahltAm}) =>
      u.db.into(u.db.abrechnungen).insert(AbrechnungenCompanion.insert(
            name: 'Steuernachzahlung 2026',
            betrag: betrag,
            faelligAm: Value(faelligAm),
            bezahltAm: Value(bezahltAm),
          ));

  const vonHand = 'Pflichtabgabe – von dir festgelegt';

  group('Abgabefrist', () {
    test('eine Erklärung ohne Namen, der Grund der Pflicht steht dabei', () async {
      await allein();
      await pflicht(2026);
      expect(await am(tag(2027, 5, 10)), [(tag(2027, 8, 2), 'Steuererklärung 2026 ($vonHand)')]);
    });

    test('der erste Grund, den die Angaben ergeben, steht im Titel', () async {
      await allein();
      await u.steuerperson(2026, p1, const SteuerpersonenCompanion(lohnersatz: Value(500)));
      expect(await am(tag(2027, 5, 10)),
          [(tag(2027, 8, 2), 'Steuererklärung 2026 (Pflichtabgabe – Lohnersatz)')]);
    });

    test('mit steuerlicher Beratung gilt die spätere Frist', () async {
      await allein();
      await u.erklaerung(
        2026,
        gemeinsam,
        const SteuererklaerungenCompanion(
          abgabepflicht: Value('pflicht'),
          beratung: Value(true),
        ),
      );
      expect(await am(tag(2027, 5, 10)), [(tag(2028, 2, 29), 'Steuererklärung 2026 ($vonHand)')]);
    });

    test('ohne Pflicht steht „freiwillig“ da, sobald die Frist in der Vorschau liegt', () async {
      await allein();
      expect(await am(tag(2027, 5, 10)), isEmpty);
      expect(await am(tag(2029, 5, 10)),
          [(tag(2030, 12, 31), 'Steuererklärung 2026 (freiwillig)')]);
    });

    test('kann die App eine Pflicht nicht ausschließen, heißt es „Abgabepflicht möglich“',
        () async {
      // Zwei Löhne, aber keine Steuerklassen.
      await u.einstellungForm(Steuerform.zusammen);
      await u.lohn(2026, p1);
      await u.lohn(2026, p2);
      expect(await am(tag(2027, 5, 10)),
          [(tag(2027, 8, 2), 'Steuererklärung 2026 (Abgabepflicht möglich)')]);
    });

    test('zwei Erklärungen stehen mit Namen am selben Tag, Person 1 zuerst', () async {
      await zuZweit();
      await u.steuerperson(
          2026, p1, const SteuerpersonenCompanion(mehrereArbeitgeber: Value(true)));
      await pflicht(2026, p2);
      u.starte(stichtag: tag(2027, 5, 10));
      final liste = await u.wert(vormerktermineProvider);
      expect(zeilen(liste), [
        (tag(2027, 8, 2), 'Steuererklärung 2026 – Markus (Pflichtabgabe – mehrere Arbeitgeber)'),
        (tag(2027, 8, 2), 'Steuererklärung 2026 – Petra ($vonHand)'),
      ]);
      expect([for (final t in liste.termine) t.eintrag.kennung], ['2026/1', '2026/2']);

      // Gibt Markus ab, bleibt Petra allein übrig.
      await u.erklaerung(
          2026, p1, SteuererklaerungenCompanion(abgegebenAm: Value(tag(2027, 5, 10))));
      expect(await am(tag(2027, 5, 11)),
          [(tag(2027, 8, 2), 'Steuererklärung 2026 – Petra ($vonHand)')]);
    });

    test('überfällig steht sie noch dreißig Tage da', () async {
      await allein();
      await pflicht(2026);
      const titel = 'Steuererklärung 2026 ($vonHand)';
      expect(await am(tag(2027, 9, 1)), [(tag(2027, 8, 2), titel)]);
      expect(await am(tag(2027, 9, 2)), isEmpty);
    });

    test('am 1. Januar kommt das eben beendete Jahr dazu; seines stand schon im Dezember',
        () async {
      await allein(jahre: [2026, 2027]);
      await pflicht(2026);
      await pflicht(2027);
      // Das gewählte Steuerjahr spielt keine Rolle.
      await u.db.setzeEinstellung(Einstellung.steuerjahr, '2025');
      var jetzt = DateTime(2026, 12, 31, 12);
      u.starte(uhr: () => jetzt);
      final abo = u.container.listen(terminlisteProvider, (_, _) {});
      addTearDown(abo.close);
      expect(zeilen(await u.wert(vormerktermineProvider)),
          [(tag(2027, 8, 2), 'Steuererklärung 2026 ($vonHand)')]);

      jetzt = DateTime(2027, 1, 1, 12);
      u.container.invalidate(stichtagProvider);
      await u.sobald(
          terminlisteProvider, (w) => w.hasValue && zeilen(w.requireValue).length == 2);
      expect(zeilen(abo.read().requireValue), [
        (tag(2027, 8, 2), 'Steuererklärung 2026 ($vonHand)'),
        (tag(2028, 7, 31), 'Steuererklärung 2027 ($vonHand)'),
      ]);
    });

    test('vor dem ersten Steuerjahr mit Terminen steht keiner da', () async {
      await allein(jahre: [2023, 2024, 2025]);
      await pflicht(2024);
      expect(await am(tag(2024, 5, 15)), isEmpty);
    });

    test('verdeckt der frühere Haken die Erklärung nicht mehr, steht sie wieder da', () async {
      await allein();
      await pflicht(2026);
      await u.haken(2026, tag(2027, 3, 1));
      expect(await am(tag(2027, 5, 10)), isEmpty);

      // Seit eine Erklärung des Jahres einen eigenen Stand hat, gilt er nicht mehr.
      await u.erklaerung(
          2026, p1, SteuererklaerungenCompanion(abgegebenAm: Value(tag(2027, 3, 1))));
      expect(await am(tag(2027, 5, 10)), [(tag(2027, 8, 2), 'Steuererklärung 2026 ($vonHand)')]);
    });
  });

  group('Nach dem Bescheid', () {
    const pruefen = 'Steuerbescheid 2026 prüfen';
    final zahlen = 'Steuernachzahlung 2026 (${euro(450)})';
    const abrechnung = 'Abrechnung: Steuernachzahlung 2026';

    test('zu prüfen ist er bis zum Ende der Einspruchsfrist, am Folgetag nicht mehr', () async {
      await allein();
      await u.bescheid(2026, gemeinsam, 300);
      expect(await am(tag(2027, 5, 10)), [(tag(2027, 6, 10), pruefen)]);
      expect(await am(tag(2027, 6, 10)), [(tag(2027, 6, 10), pruefen)]);
      expect(await am(tag(2027, 6, 11)), isEmpty);
    });

    test('ein Bescheid zwischen den Jahren verschiebt die Frist ins nächste', () async {
      await allein();
      await u.bescheid(2026, gemeinsam, 300, vom: tag(2027, 12, 28));
      expect(await am(tag(2028, 1, 10)), contains((tag(2028, 2, 3), pruefen)));
    });

    test('eine Nachzahlung steht noch dreißig Tage nach dem Zahltag da', () async {
      await allein();
      await u.bescheid(2026, gemeinsam, -450);
      expect(await am(tag(2027, 5, 10)), [(tag(2027, 6, 10), pruefen), (tag(2027, 6, 10), zahlen)]);
      expect(await am(tag(2027, 7, 10)), [(tag(2027, 6, 10), zahlen)]);
      expect(await am(tag(2027, 7, 11)), isEmpty);
    });

    test('ein Posten, der die Nachzahlung deckt, ersetzt ihren Termin', () async {
      await allein();
      await u.bescheid(2026, gemeinsam, -450, postenId: await posten(-450, tag(2027, 6, 10)));
      expect(await am(tag(2027, 5, 10)),
          [(tag(2027, 6, 10), abrechnung), (tag(2027, 6, 10), pruefen)]);
    });

    test('ist der Posten zu spät fällig, stehen beide Zeilen da', () async {
      await allein();
      await u.bescheid(2026, gemeinsam, -450, postenId: await posten(-450, tag(2027, 6, 30)));
      expect(await am(tag(2027, 5, 10)), [
        (tag(2027, 6, 10), pruefen),
        (tag(2027, 6, 10), zahlen),
        (tag(2027, 6, 30), abrechnung),
      ]);
    });

    test('bezahlt und dann ein höherer Bescheid: Der Termin nennt den neuen Betrag', () async {
      await allein();
      final id = await posten(-450, tag(2027, 6, 10), bezahltAm: tag(2027, 5, 9));
      await u.bescheid(2026, gemeinsam, -450, postenId: id);
      expect(await am(tag(2027, 5, 10)), [(tag(2027, 6, 10), pruefen)]);

      await (u.db.update(u.db.steuererklaerungen))
          .write(const SteuererklaerungenCompanion(bescheidErgebnis: Value(-900)));
      expect(await am(tag(2027, 5, 10)), [
        (tag(2027, 6, 10), pruefen),
        (tag(2027, 6, 10), 'Steuernachzahlung 2026 (${euro(900)})'),
      ]);
    });

    test('bei zwei Erklärungen je Person, der Haken gilt nur für ihren Bescheid', () async {
      await zuZweit();
      await u.bescheid(2026, p2, -120);
      await u.bescheid(2026, p1, -450);
      final alle = [
        (tag(2027, 6, 10), '$pruefen – Markus'),
        (tag(2027, 6, 10), '$pruefen – Petra'),
        (tag(2027, 6, 10), 'Steuernachzahlung 2026 – Markus (${euro(450)})'),
        (tag(2027, 6, 10), 'Steuernachzahlung 2026 – Petra (${euro(120)})'),
      ];
      expect(await am(tag(2027, 5, 10)), alle);

      final repo = ErledigteTermineRepository(u.db);
      for (final art in [Terminart.bescheidPruefen, Terminart.steuernachzahlung]) {
        await repo.abhaken(
          schluessel: (art: art, kennung: '2026/1', anlass: '2027-05-05'),
          erledigtAm: tag(2027, 5, 10),
          bezeichnung: art.name,
          bereich: 'Steuer',
        );
      }
      expect(await am(tag(2027, 5, 10)), [alle[1], alle[3]]);

      Future<void> aendere(SteuererklaerungenCompanion daten) =>
          (u.db.update(u.db.steuererklaerungen)..where((e) => e.person.equals(p1.bezeichnung)))
              .write(daten);
      // Ein anderer Betrag bringt nichts zurück, ein neuer Bescheid beides.
      await aendere(const SteuererklaerungenCompanion(bescheidErgebnis: Value(-500)));
      expect(await am(tag(2027, 5, 10)), [alle[1], alle[3]]);
      await aendere(SteuererklaerungenCompanion(bescheidVom: Value(tag(2027, 5, 7))));
      expect(await am(tag(2027, 5, 10)), hasLength(4));
    });
  });

  group('Jahre, die noch laden oder sich nicht rechnen lassen', () {
    Future<void> daten() async {
      await allein(jahre: [2026, 2027]);
      await pflicht(2026);
      await pflicht(2027);
      await u.bescheid(2028, gemeinsam, -450, vom: tag(2027, 5, 5));
    }

    test('ein ladendes Jahr hält die Liste nicht auf, nur das Vormerken', () async {
      await daten();
      u.starte(stichtag: tag(2027, 5, 10), dazu: [_laedt(2027)]);
      final vormerken = u.container.listen(vormerktermineProvider, (_, _) {});
      addTearDown(vormerken.close);
      final liste = await u.sobald(terminlisteProvider,
          (w) => w.hasValue && zeilen(w.requireValue).length == 3);
      expect([for (final (_, name) in zeilen(liste.requireValue)) name], [
        'Steuerbescheid 2028 prüfen',
        'Steuernachzahlung 2028 (${euro(450)})',
        'Steuererklärung 2026 ($vonHand)',
      ]);
      await pumpEventQueue();
      final stand = vormerken.read();
      expect((stand.isLoading, stand.hasValue, stand.hasError), (true, false, false));
    });

    test('ein gescheitertes Jahr hält auch das Vormerken nicht auf', () async {
      await daten();
      final namen = [
        for (final (_, name) in await am(tag(2027, 5, 10), dazu: [_ohneParameter(2026)])) name,
      ];
      expect(namen, contains('Steuererklärung 2027 ($vonHand)'));
      expect(namen, contains('Steuerbescheid 2028 prüfen'));
      expect(namen, isNot(contains('Steuererklärung 2026 ($vonHand)')));
    });

    test('lassen sich die Erklärungen nicht lesen, ist das ein Fehler der Liste', () async {
      u.starte(dazu: [
        steuererklaerungenProvider.overrideWith((ref) => Stream.error(StateError('kaputt'))),
      ]);
      for (final p in [rohtermineProvider, terminlisteProvider, vormerktermineProvider]) {
        expect(await u.fehler(p), isA<StateError>(), reason: '$p');
      }
    });
  });
}
