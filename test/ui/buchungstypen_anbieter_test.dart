// Wie die Typen der Buchungen in den Anbietern zählen: Erstattungen mindern
// die Ausgaben, Umbuchungen zählen nirgends, ein unbekannter Typ zählt wie
// eine Ausgabe – in Budget, Jahresmatrix, Jahresplan, Ist eines Jahres,
// Mehrjahresübersicht und Einnahmenabgleich.
import 'dart:async';

import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/budget_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/domain/budget/budget.dart';
import 'package:finanzplanung/domain/jahresabschluss/archivquelle.dart';
import 'package:finanzplanung/ui/budget/budget_anbieter.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresabschluss_anbieter.dart';
import 'package:finanzplanung/ui/jahresplan/jahresplan_anbieter.dart';
import 'package:finanzplanung/ui/posten/posten_anbieter.dart';
import 'package:finanzplanung/ui/vertraege/vertraege_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatenbank db;
  ProviderContainer? container;

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory());
    await db.setzeEinstellung(Einstellung.planjahr, '2026');
    await db.setzeEinstellung(Einstellung.anfangssaldo, '2500');
  });
  tearDown(() async {
    container?.dispose();
    container = null;
    await db.close();
  });

  DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

  /// Die Anbieter mit festem Stichtag.
  ProviderContainer anbieter() => container = ProviderContainer(overrides: [
        datenbankProvider.overrideWithValue(db),
        stichtagProvider.overrideWithValue(DateTime.utc(2026, 12, 3)),
      ]);

  /// Der Wert von [anbieter], sobald er [passt] – alles kommt als Strom aus
  /// der Datenbank und damit erst nach dem Schreiben an.
  Future<T> sobald<T>(ProviderListenable<T> anbieter, bool Function(T wert) passt) {
    final fertig = Completer<T>();
    final abo = container!.listen<T>(anbieter, (_, neu) {
      if (passt(neu) && !fertig.isCompleted) fertig.complete(neu);
    }, fireImmediately: true);
    return fertig.future.timeout(const Duration(seconds: 10)).whenComplete(abo.close);
  }

  Future<T> wert<T>(ProviderListenable<AsyncValue<T>> anbieter) async =>
      (await sobald(anbieter, (AsyncValue<T> w) => w.hasValue)).requireValue;

  Future<void> buchung(
    String typ,
    double betrag,
    DateTime datum, {
    String kategorie = 'Lebensmittel',
  }) =>
      BuchungenRepository(db).speichern(BuchungenCompanion.insert(
        datum: datum,
        beschreibung: 'Beispiel $typ',
        kategorie: kategorie,
        typ: typ,
        betrag: betrag,
      ));

  Future<void> zahlung(String zahlungsart, String zuordnung, double betrag, DateTime datum) =>
      db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: datum,
            zahlungsart: zahlungsart,
            zuordnung: zuordnung,
            betrag: betrag,
          ));

  Future<void> vertrag(String name, String kategorie) =>
      db.into(db.vertraege).insert(VertraegeCompanion.insert(
            name: name,
            kategorie: kategorie,
            betrag: 80,
            intervall: 'monatlich',
          ));

  group('Zahlung → Kategorie', () {
    ZahlungZeile zeile(String zahlungsart, String zuordnung) => ZahlungZeile(
          id: 1,
          datum: tag(2026, 11, 2),
          zahlungsart: zahlungsart,
          zuordnung: zuordnung,
          betrag: 80,
          notiz: '',
          gezahltVon: 'Gemeinsam',
        );

    test('jede Zahlungsart hat ihre Kategorie im Budget', () {
      const kategorien = {'Strom': 'Energie'};
      expect(zahlungskategorie(zeile(zahlungsartVertrag, 'Strom'), kategorien), 'Energie');
      expect(zahlungskategorie(zeile(zahlungsartVertrag, 'Altvertrag'), kategorien), isNull);
      expect(zahlungskategorie(zeile(zahlungsartSondertilgung, 'Auto'), kategorien), isNull);
      expect(zahlungskategorie(zeile(zahlungsartKreditrate, 'Auto'), kategorien), 'Kreditraten');
      expect(zahlungskategorie(zeile('Sonstwas', 'Auto'), kategorien), 'Kreditraten');
    });

    test('die Kategorien der Verträge kommen aus der Vertragsübersicht', () async {
      await vertrag('Strom', 'Energie');
      anbieter();
      final vertraege = await wert(vertragsuebersichtProvider);
      expect(vertragskategorien(vertraege), {'Strom': 'Energie'});
    });

    test('das Ist des Budgets enthält nur Zahlungen mit Kategorie', () async {
      await vertrag('Strom', 'Energie');
      await zahlung(zahlungsartVertrag, 'Strom', 80, tag(2026, 11, 2));
      await zahlung(zahlungsartVertrag, 'Altvertrag', 45, tag(2026, 11, 3));
      await zahlung(zahlungsartSondertilgung, 'Auto', 1000, tag(2026, 11, 4));
      await zahlung(zahlungsartKreditrate, 'Auto', 250, tag(2026, 11, 5));
      await zahlung('Sonstwas', 'Auto', 30, tag(2026, 11, 6));
      anbieter();

      final ist = await wert(istdatenProvider);
      expect(
        [for (final a in ist.ausgaben) (a.kategorie, a.betrag)],
        unorderedEquals([('Energie', 80.0), ('Kreditraten', 250.0), ('Kreditraten', 30.0)]),
      );
      expect(ist.buchungstage, isEmpty);
    });
  });

  group('Budget', () {
    Future<Budgetvergleich> vergleich(DateTime monat) => wert(budgetvergleichProvider(monat));

    double istIn(Budgetvergleich v, String kategorie) =>
        v.zeilen.singleWhere((z) => z.kategorie == kategorie).ist;

    test('eine Erstattung mindert das Ist ihrer Kategorie', () async {
      await buchung(buchungstypAusgabe, 129.90, tag(2026, 11, 8), kategorie: 'Freizeit & Urlaub');
      await buchung(buchungstypErstattung, 59.95, tag(2026, 11, 21),
          kategorie: 'Freizeit & Urlaub');
      anbieter();

      final november = await vergleich(tag(2026, 11, 1));
      expect(istIn(november, 'Freizeit & Urlaub'), closeTo(69.95, 0.001));
    });

    test('eine Erstattung allein ergibt ein negatives Ist', () async {
      await buchung(buchungstypErstattung, 3.10, tag(2026, 10, 14));
      anbieter();

      final oktober = await vergleich(tag(2026, 10, 1));
      expect(istIn(oktober, 'Lebensmittel'), closeTo(-3.10, 0.001));
    });

    test('eine Umbuchung ergibt keine Zeile und ändert die Summe nicht', () async {
      await buchung(buchungstypAusgabe, 50, tag(2026, 11, 3));
      await buchung(buchungstypUmbuchungAbgang, 500, tag(2026, 11, 28),
          kategorie: buchungskategorieUmbuchung);
      anbieter();

      final november = await vergleich(tag(2026, 11, 1));
      expect(november.zeilen.map((z) => z.kategorie), isNot(contains('Umbuchung')));
      expect(november.summe.ist, closeTo(50, 0.001));
    });

    test('eine Umbuchung unter einer Kategorie der Liste zählt dort nicht', () async {
      await buchung(buchungstypAusgabe, 50, tag(2026, 11, 3));
      await buchung(buchungstypUmbuchungZugang, 40, tag(2026, 11, 12));
      anbieter();

      final november = await vergleich(tag(2026, 11, 1));
      expect(istIn(november, 'Lebensmittel'), closeTo(50, 0.001));
    });

    test('ein unbekannter Typ zählt wie eine Ausgabe', () async {
      await buchung('Bonus', 15, tag(2026, 11, 30), kategorie: 'Sonstiges');
      anbieter();

      final november = await vergleich(tag(2026, 11, 1));
      expect(istIn(november, 'Sonstiges'), closeTo(15, 0.001));
    });

    test('eine Ausgabe unter „Umbuchung“ zählt in der Zeile „Umbuchung“', () async {
      await buchung(buchungstypAusgabe, 20, tag(2026, 11, 9),
          kategorie: buchungskategorieUmbuchung);
      anbieter();

      final november = await vergleich(tag(2026, 11, 1));
      expect(istIn(november, 'Umbuchung'), closeTo(20, 0.001));
    });

    test('eine Erstattung bringt eine Kategorie unter ihr Budget', () async {
      await BudgetRepository(db).setze('Freizeit & Urlaub', 100);
      await buchung(buchungstypAusgabe, 129.90, tag(2026, 11, 8), kategorie: 'Freizeit & Urlaub');
      anbieter();

      final vorher = await vergleich(tag(2026, 11, 1));
      expect(vorher.ueberBudget, 1);

      await buchung(buchungstypErstattung, 59.95, tag(2026, 11, 21),
          kategorie: 'Freizeit & Urlaub');
      final nachher = await sobald(
        budgetvergleichProvider(tag(2026, 11, 1)),
        (v) => v.hasValue && istIn(v.requireValue, 'Freizeit & Urlaub') < 100,
      );
      expect(nachher.requireValue.ueberBudget, 0);
    });

    test('Buchungstage sind die Tage der Ausgabenseite', () async {
      await buchung(buchungstypAusgabe, 86.40, tag(2026, 11, 5));
      await buchung(buchungstypErstattung, 3.10, tag(2026, 11, 10));
      await buchung('Bonus', 15, tag(2026, 11, 12), kategorie: 'Sonstiges');
      await buchung(buchungstypUmbuchungAbgang, 500, tag(2026, 11, 20),
          kategorie: buchungskategorieUmbuchung);
      anbieter();

      final ist = await wert(istdatenProvider);
      expect(
        ist.buchungstage,
        unorderedEquals([tag(2026, 11, 5), tag(2026, 11, 10), tag(2026, 11, 12)]),
      );
    });
  });

  group('Jahresmatrix', () {
    Future<IstJahreszeile> lebensmittel() async {
      final matrix = await wert(istJahresmatrixProvider(2026));
      return matrix.zeilen.singleWhere((z) => z.kategorie == 'Lebensmittel');
    }

    test('ein Monat nur mit einer Umbuchung zählt im Teiler nicht', () async {
      await buchung(buchungstypAusgabe, 100, tag(2026, 10, 7));
      await buchung(buchungstypUmbuchungAbgang, 500, tag(2026, 11, 20),
          kategorie: buchungskategorieUmbuchung);
      anbieter();

      final zeile = await lebensmittel();
      expect(zeile.summe, closeTo(100, 0.001));
      expect(zeile.durchschnitt, closeTo(100, 0.001));
    });

    test('ein Monat nur mit einer Erstattung zählt im Teiler mit', () async {
      await buchung(buchungstypAusgabe, 100, tag(2026, 10, 7));
      await buchung(buchungstypErstattung, 30, tag(2026, 11, 20));
      anbieter();

      final zeile = await lebensmittel();
      expect(zeile.summe, closeTo(70, 0.001));
      expect(zeile.durchschnitt, closeTo(35, 0.001));
    });
  });

  /// Im November alle Typen und eine Vertragszahlung, im Oktober nur eine
  /// Umbuchung, im September nur eine Erstattung – alles im Jahr [jahr].
  Future<void> alleTypen(int jahr) async {
    await buchung(buchungstypEinnahme, 3850, tag(jahr, 11, 27), kategorie: 'Gehalt');
    await buchung(buchungstypAusgabe, 86.40, tag(jahr, 11, 5));
    await buchung('Bonus', 15, tag(jahr, 11, 30), kategorie: 'Sonstiges');
    await buchung(buchungstypErstattung, 59.95, tag(jahr, 11, 21),
        kategorie: 'Freizeit & Urlaub');
    await buchung(buchungstypUmbuchungAbgang, 500, tag(jahr, 11, 28),
        kategorie: buchungskategorieUmbuchung);
    await zahlung(zahlungsartVertrag, 'Strom', 80, tag(jahr, 11, 2));
    await buchung(buchungstypUmbuchungZugang, 200, tag(jahr, 10, 15),
        kategorie: buchungskategorieUmbuchung);
    await buchung(buchungstypErstattung, 3.10, tag(jahr, 9, 18));
  }

  group('Jahresplan', () {
    test('Erstattungen mindern das Ist, Umbuchungen zählen nicht', () async {
      await alleTypen(2026);
      anbieter();

      final plan = await wert(jahresplanProvider);
      final november = plan.monate[10];
      expect(november.istEinnahmen, closeTo(3850, 0.001));
      expect(november.istAusgaben, closeTo(121.45, 0.001));
    });

    test('ein Monat nur mit einer Umbuchung hat keine Buchungen, einer mit Erstattung schon',
        () async {
      await alleTypen(2026);
      anbieter();

      final plan = await wert(jahresplanProvider);
      expect(plan.monate[9].abweichungAusgaben, isNull);
      expect(plan.monate[8].abweichungAusgaben, isNotNull);
    });
  });

  group('Ist eines Jahres', () {
    test('dieselben Buchungen ein Jahr früher', () async {
      await alleTypen(2025);
      anbieter();

      final ist = await wert(istjahrProvider(2025));
      expect(ist.einnahmen, closeTo(3850, 0.001));
      expect(ist.ausgaben, closeTo(118.35, 0.001));
      expect(ist.istMonate, 1);
      expect(ist.monate[9], Monatsdaten.keine);
      // Die Erstattung allein macht den September zu einem Monat mit
      // Buchungen, aber nicht zu einem Ist-Monat: Ihr Ist ist negativ.
      expect(ist.monate[8], Monatsdaten.buchungen);
    });
  });

  group('Mehrjahresübersicht', () {
    Future<void> jedenMonatHundert() async {
      for (var m = 1; m <= 12; m++) {
        await buchung(buchungstypAusgabe, 100, tag(2026, m, 10));
      }
      await buchung(buchungstypUmbuchungAbgang, 500, tag(2026, 4, 20),
          kategorie: buchungskategorieUmbuchung);
    }

    Future<double> ausgabenLaufend() async {
      final uebersicht = await wert(mehrjahresuebersichtProvider);
      return uebersicht.jahre.singleWhere((j) => j.werte.laufend).werte.ausgaben;
    }

    test('eine Erstattung mindert die Ausgaben des laufenden Jahres', () async {
      await jedenMonatHundert();
      await buchung(buchungstypErstattung, 30, tag(2026, 3, 22));
      anbieter();

      expect(await ausgabenLaufend(), closeTo(1170, 0.001));
    });

    test('ohne Erstattung zählt die Umbuchung nicht', () async {
      await jedenMonatHundert();
      anbieter();

      expect(await ausgabenLaufend(), closeTo(1200, 0.001));
    });
  });

  group('Einnahmenabgleich', () {
    Future<int> einnahme() => db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
          bezeichnung: 'Vereinszuschuss',
          kategorie: 'Sonstiges',
          betrag: 120,
          intervall: 'monatlich',
        ));

    test('eine Erstattung gleicht keine geplante Einnahme ab', () async {
      final id = await einnahme();
      await buchung(buchungstypErstattung, 120, tag(2026, 12, 1), kategorie: 'Sonstiges');
      anbieter();

      final abgleich = await wert(einnahmenabgleichProvider);
      expect(abgleich.containsKey(id), isFalse);
    });

    test('dieselbe Buchung als Einnahme gleicht sie ab', () async {
      final id = await einnahme();
      await buchung(buchungstypEinnahme, 120, tag(2026, 12, 1), kategorie: 'Sonstiges');
      anbieter();

      final abgleich = await wert(einnahmenabgleichProvider);
      expect(abgleich.containsKey(id), isTrue);
    });
  });
}
