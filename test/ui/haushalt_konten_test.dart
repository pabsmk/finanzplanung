// Die Haushaltszahlen mit zwei Konten: Umbuchungen zählen nicht, eine Ausgabe
// zählt auf jedem Konto, eine Sparrate bleibt Ausgabe – Budget, Jahresplan,
// Dashboard und Jahresvergleich rechnen wie mit einem Konto.
import 'dart:async';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/budget_repository.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/uebertraege_repository.dart';
import 'package:finanzplanung/domain/jahresabschluss/jahresabschluss.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/kontoimport/uebertragswahl.dart';
import 'package:finanzplanung/domain/kontoimport/zuordnung_konten.dart';
import 'package:finanzplanung/ui/budget/budget_anbieter.dart';
import 'package:finanzplanung/ui/dashboard/dashboard_anbieter.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresabschluss_anbieter.dart';
import 'package:finanzplanung/ui/jahresplan/jahresplan_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

/// Ein Haushalt im Arbeitsspeicher mit seinen Anbietern; [tagesgeld] ist null
/// beim Haushalt mit nur einem Konto.
typedef _Haushalt = ({
  AppDatenbank db,
  ProviderContainer container,
  int giro,
  int? tagesgeld,
  int sonstiges,
});

DateTime _tag(int monat, int tag) => DateTime.utc(2026, monat, tag);

final _april = _tag(4, 1);

int _cent(double betrag) => (betrag * 100).round();

/// Der Wert von [anbieter], sobald er einen hat und [passt].
Future<T> _wert<T>(
  ProviderContainer container,
  ProviderListenable<AsyncValue<T>> anbieter, {
  bool Function(T wert)? passt,
}) {
  final fertig = Completer<T>();
  final abo = container.listen<AsyncValue<T>>(anbieter, (_, neu) {
    if (neu.hasValue && !neu.isLoading && (passt?.call(neu.requireValue) ?? true)) {
      if (!fertig.isCompleted) fertig.complete(neu.requireValue);
    }
  }, fireImmediately: true);
  return fertig.future.timeout(const Duration(seconds: 10)).whenComplete(abo.close);
}

/// Gehalt, Lebensmittel, Sparrate und „Sonstiges“ im April. Mit
/// [zweiKonten] steht der Einkauf auf dem Tagesgeld, die Sparrate nennt es als
/// Gegenkonto, und dazu kommen eine Umbuchung vom Giro aufs Tagesgeld und der
/// Eingang der Sparrate; ohne steht alles auf dem Giro.
Future<_Haushalt> _haushalt({required bool zweiKonten}) async {
  final db = AppDatenbank(NativeDatabase.memory());
  addTearDown(db.close);
  await db.setzeEinstellung(Einstellung.planjahr, '2026');
  await db.setzeEinstellung(Einstellung.anfangssaldo, '2000');
  final giro = (await db.select(db.konten).getSingle()).id;
  await (db.update(db.konten)..where((k) => k.id.equals(giro))).write(KontenCompanion(
    anfangsstand: const Value(2000),
    anfangsstandAm: Value(_tag(1, 1)),
  ));
  final tagesgeld = zweiKonten
      ? await db.into(db.konten).insert(KontenCompanion.insert(
            name: 'Tagesgeld',
            art: kontoartTagesgeld,
            anfangsstand: const Value(1000),
            anfangsstandAm: Value(_tag(1, 1)),
            position: const Value(2),
          ))
      : null;
  final budget = BudgetRepository(db);
  await budget.setze('Lebensmittel', 300);
  await budget.setze('Sonstiges', 150);

  Future<int> buchung(DateTime datum, String typ, String kategorie, double betrag, int konto,
          {int? gegenkonto}) =>
      db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: datum,
            beschreibung: 'Beispiel $kategorie',
            kategorie: kategorie,
            typ: typ,
            betrag: betrag,
            kontoId: Value(konto),
            gegenkontoId: Value(gegenkonto),
          ));

  await buchung(_tag(4, 1), buchungstypEinnahme, 'Gehalt', 3000, giro);
  if (tagesgeld != null) {
    const umbuchung = buchungskategorieUmbuchung;
    await buchung(_tag(4, 3), buchungstypUmbuchungAbgang, umbuchung, 500, giro,
        gegenkonto: tagesgeld);
    await buchung(_tag(4, 4), buchungstypUmbuchungZugang, umbuchung, 500, tagesgeld,
        gegenkonto: giro);
    await buchung(_tag(4, 15), buchungstypUmbuchungZugang, umbuchung, 300, tagesgeld,
        gegenkonto: giro);
  }
  await buchung(_tag(4, 10), buchungstypAusgabe, 'Lebensmittel', 80, tagesgeld ?? giro);
  await buchung(_tag(4, 15), buchungstypAusgabe, 'Sparen & Vorsorge', 300, giro,
      gegenkonto: tagesgeld);
  final sonstiges = await buchung(_tag(4, 20), buchungstypAusgabe, 'Sonstiges', 200, giro);

  final container = ProviderContainer(overrides: [
    datenbankProvider.overrideWithValue(db),
    stichtagProvider.overrideWithValue(_tag(4, 30)),
  ]);
  addTearDown(container.dispose);
  return (
    db: db,
    container: container,
    giro: giro,
    tagesgeld: tagesgeld,
    sonstiges: sonstiges,
  );
}

/// Die Haushaltszahlen auf den Cent (Anteile auf ein Millionstel), jede mit
/// ihrem Namen; Kategorien ohne Betrag fehlen.
Future<Map<String, Object>> _zahlen(ProviderContainer c) async {
  final ist = await _wert(c, istdatenProvider);
  final vergleich = await _wert(c, budgetvergleichProvider(_april));
  final budgetjahr = await _wert(c, budgetjahrProvider(2026));
  final plan = await _wert(c, jahresplanProvider);
  final istjahr = await _wert(c, istjahrProvider(2026));
  final kategorienjahre = await _wert(c, kategorienjahreProvider);
  final abschluss = await _wert(c, jahresabschlussProvider);
  final dashboard = await _wert(c, dashboardProvider);
  final imApril = [
    for (final a in ist.ausgaben)
      if (a.datum.year == 2026 && a.datum.month == 4) a,
  ];
  int anteil(double wert) => (wert * 1e6).round();
  return {
    'Ist im April': {for (final a in imApril) a.kategorie: _cent(a.betrag)},
    'Budget im April': {
      for (final z in vergleich.zeilen)
        if (_cent(z.ist) != 0) z.kategorie: _cent(z.ist),
    },
    'Budget seit Januar': {
      for (final z in budgetjahr.zeilen)
        if (_cent(z.istSeitJanuar) != 0) z.kategorie: _cent(z.istSeitJanuar),
    },
    'Jahresplan April': (
      einnahmen: _cent(plan.monate[3].istEinnahmen),
      ausgaben: _cent(plan.monate[3].istAusgaben),
    ),
    'Ist des Jahres': (einnahmen: _cent(istjahr.einnahmen), ausgaben: _cent(istjahr.ausgaben)),
    'Ausgaben je Kategorie und Jahr': {
      for (final z in kategorienjahre.zeilen)
        if (_cent(z.werte.last) != 0) z.name: _cent(z.werte.last),
    },
    'Sparquote Ist': anteil(abschluss.zeile(PlanIstArt.sparquote).ist!),
    'Sparquote Dashboard': anteil(dashboard.kennzahlen.sparquote),
    'Budget überschritten': dashboard.budgetUeber ?? -1,
  };
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('zwei Konten rechnen im Haushalt wie eines', () async {
    final zwei = await _haushalt(zweiKonten: true);
    final eins = await _haushalt(zweiKonten: false);
    final c = zwei.container;

    // Die Umbuchungen zählen nicht, der Einkauf auf dem Tagesgeld und die
    // Sparrate zählen als Ausgabe.
    final ist = await _wert(c, istdatenProvider);
    final imApril = [
      for (final a in ist.ausgaben)
        if (a.datum.month == 4) a,
    ];
    expect(imApril.fold<double>(0, (s, a) => s + a.betrag), closeTo(580, 0.001));
    expect(imApril.where((a) => a.kategorie == buchungskategorieUmbuchung), isEmpty);

    final vergleich = await _wert(c, budgetvergleichProvider(_april));
    double imBudget(String kategorie) =>
        vergleich.zeilen.singleWhere((z) => z.kategorie == kategorie).ist;
    expect(imBudget('Lebensmittel'), closeTo(80, 0.001));
    expect(imBudget('Sparen & Vorsorge'), closeTo(300, 0.001));
    expect(imBudget('Sonstiges'), closeTo(200, 0.001));

    final budgetjahr = await _wert(c, budgetjahrProvider(2026));
    expect(
      budgetjahr.zeilen.singleWhere((z) => z.kategorie == 'Lebensmittel').istSeitJanuar,
      closeTo(80, 0.001),
    );

    final plan = await _wert(c, jahresplanProvider);
    expect(plan.monate[3].istAusgaben, closeTo(580, 0.001));
    expect(plan.monate[3].istEinnahmen, closeTo(3000, 0.001));

    final istjahr = await _wert(c, istjahrProvider(2026));
    expect(istjahr.einnahmen, closeTo(3000, 0.001));
    expect(istjahr.ausgaben, closeTo(580, 0.001));

    final abschluss = await _wert(c, jahresabschlussProvider);
    expect(abschluss.zeile(PlanIstArt.sparquote).ist!, closeTo((3000 - 580) / 3000, 1e-9));

    final kategorienjahre = await _wert(c, kategorienjahreProvider);
    double imJahr(String name) =>
        kategorienjahre.zeilen.singleWhere((z) => z.name == name).werte.last;
    expect(imJahr('Lebensmittel'), closeTo(80, 0.001));
    expect(imJahr('Sparen & Vorsorge'), closeTo(300, 0.001));
    expect(kategorienjahre.zeilen.where((z) => z.name == buchungskategorieUmbuchung), isEmpty);

    // Dieselben Zahlen wie im Haushalt mit nur dem Giro.
    final mitZwei = await _zahlen(c);
    expect(mitZwei, await _zahlen(eins.container));
    expect(mitZwei['Budget überschritten'], 1);
  });

  test('Umstellen zur Umbuchung nimmt die Ausgabe aus dem Haushalt', () async {
    final h = await _haushalt(zweiKonten: true);
    final c = h.container;
    final vorher = await _zahlen(c);

    await UebertraegeRepository(h.db).aenderungenSchreiben([
      (
        seite: (art: Knotenart.buchung, id: h.sonstiges),
        art: Aenderungsart.umstellen,
        typ: buchungstypUmbuchungAbgang,
        kategorie: buchungskategorieUmbuchung,
        gegenkontoId: h.tagesgeld,
        vorherSchreiben: true,
      ),
    ]);

    double april(Istdaten ist) => [
          for (final a in ist.ausgaben)
            if (a.datum.month == 4) a.betrag,
        ].fold(0, (s, b) => s + b);
    final ist = await _wert(c, istdatenProvider, passt: (i) => _cent(april(i)) != 58000);
    expect(april(ist), closeTo(380, 0.001));

    final vergleich = await _wert(c, budgetvergleichProvider(_april));
    expect(vergleich.zeilen.singleWhere((z) => z.kategorie == 'Sonstiges').ist, 0);
    final nachher = await _zahlen(c);
    expect(nachher['Budget im April'], {'Lebensmittel': 8000, 'Sparen & Vorsorge': 30000});
    expect(nachher['Budget überschritten'], 0);
    expect(vorher['Budget überschritten'], 1);

    final umgestellt = await (h.db.select(h.db.buchungen)
          ..where((b) => b.id.equals(h.sonstiges)))
        .getSingle();
    expect(
      (umgestellt.typ, umgestellt.vorherTyp, umgestellt.vorherKategorie, umgestellt.kontoId),
      (buchungstypUmbuchungAbgang, buchungstypAusgabe, 'Sonstiges', h.giro),
    );
  });
}
