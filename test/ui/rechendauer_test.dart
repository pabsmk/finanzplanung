// Zehn Steuerjahre mit je zwei Erklärungen: Die offenen Erklärungen, die
// Terminliste und die Startseite stehen nach einem Aufbau, und ein Schreiben
// rechnet nicht mehr neu als nötig. Gezählt werden die Rechnungen, nicht die
// Sekunden; die Zeitgrenze fängt nur grobe Ausreißer ab.
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart' show uhrProvider;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart' show Erklaerungsstand;
import 'package:finanzplanung/domain/steuer/steuerbelege.dart' show Belegperson;
import 'package:finanzplanung/domain/termine/termine.dart' show Terminart;
import 'package:finanzplanung/ui/dashboard/dashboard_anbieter.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/steuer/erklaerungen_anbieter.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'bescheid_daten.dart';
import 'dashboard_hilfen.dart';
import 'test_app.dart';

/// Der 15.01.2036: Das Steuerjahr 2035 ist gerade zu Ende.
final _uhr = DateTime(2036, 1, 15, 9);
const _jahre = [2026, 2027, 2028, 2029, 2030, 2031, 2032, 2033, 2034, 2035];

/// So lange darf ein Aufbau höchstens dauern – ein Vielfaches dessen, was er
/// braucht.
const _grenze = Duration(seconds: 20);

/// Jedes Jahr mit Daten und das laufende genau einmal.
final _jedesEinmal = {for (final jahr in [..._jahre, 2036]) jahr: 1};

const _personen = [Belegperson.person1, Belegperson.person2];

/// Markus und Petra mit Arbeitslohn, Renten und Belegen in zehn Jahren: 2026 bis
/// 2028 mit Bescheiden, 2029 bis 2031 abgegeben, danach offen.
Future<void> _zehnJahre(AppDatenbank db) async {
  for (final jahr in _jahre) {
    await zweiErklaerungen(db, jahr: jahr);
    for (final person in _personen) {
      for (var monat = 1; monat <= 6; monat++) {
        await db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
              datum: DateTime.utc(jahr, monat, 12),
              beschreibung: 'Reparatur $monat',
              steuerkategorie: 'Handwerkerleistungen (Arbeitskosten)',
              person: Value(person.bezeichnung),
              betrag: 40.0 * monat,
            ));
      }
      if (jahr <= 2028) {
        await bescheid(db, person, 100.0 + jahr, jahr: jahr, vom: DateTime.utc(jahr + 1, 5, 5));
      } else {
        await db.into(db.steuererklaerungen).insert(SteuererklaerungenCompanion.insert(
              steuerjahr: jahr,
              person: person.bezeichnung,
              abgabepflicht: const Value('pflicht'),
              abgegebenAm: Value(jahr <= 2031 ? DateTime.utc(jahr + 1, 3, 12) : null),
            ));
      }
    }
  }
  for (final person in _personen) {
    await db.into(db.rentenangaben).insertOnConflictUpdate(RentenangabenCompanion.insert(
          person: person.bezeichnung,
          rentenbeginn: Value(DateTime.utc(2030, 1, 1)),
          betriebsrente: const Value(250),
        ));
  }
  await db.setzeEinstellung(Einstellung.steuerjahr, '2035');
  await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
        bezeichnung: 'Gehalt',
        kategorie: 'Gehalt',
        betrag: 4000,
        intervall: 'monatlich',
      ));
}

/// Zählt je Jahr, wie oft die Steuerschätzung und wie oft die Erklärungen des
/// Jahres mit einem neuen Ergebnis fertig wurden.
final class _Zaehler extends ProviderObserver {
  final schaetzungen = <int, int>{};
  final erklaerungen = <int, int>{};

  void leeren() {
    schaetzungen.clear();
    erklaerungen.clear();
  }

  void _zaehle(ProviderObserverContext context, Object? wert) {
    if (wert is! AsyncValue || wert.isLoading || !wert.hasValue) return;
    final provider = context.provider;
    final zaehler = provider.from == steueruebersichtFuerProvider
        ? schaetzungen
        : provider.from == erklaerungsjahrProvider
            ? erklaerungen
            : null;
    if (zaehler == null) return;
    final jahr = provider.argument! as int;
    zaehler[jahr] = (zaehler[jahr] ?? 0) + 1;
  }

  @override
  void didAddProvider(ProviderObserverContext context, Object? value) => _zaehle(context, value);

  @override
  void didUpdateProvider(
    ProviderObserverContext context,
    Object? previousValue,
    Object? newValue,
  ) =>
      _zaehle(context, newValue);
}

void main() {
  late AppDatenbank db;
  late ProviderContainer container;
  late _Zaehler zaehler;

  Future<void> starte() async {
    db = AppDatenbank(NativeDatabase.memory(), uhr: () => _uhr);
    await db.setzeEinstellung(Einstellung.planjahr, '2036');
    await _zehnJahre(db);
    zaehler = _Zaehler();
    container = ProviderContainer(
      observers: [zaehler],
      overrides: [
        datenbankProvider.overrideWithValue(db),
        uhrProvider.overrideWithValue(() => _uhr),
        stichtagProvider.overrideWithValue(DateTime.utc(2036, 1, 15)),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    for (final anbieter in [offeneErklaerungenProvider, terminlisteProvider, dashboardProvider]) {
      container.listen(anbieter, (_, _) {});
    }
  }

  /// Ob alles steht: jedes Jahr gerechnet, Terminliste und Startseite da.
  bool fertig() {
    final offen = container.read(offeneErklaerungenProvider);
    final termine = container.read(terminlisteProvider);
    final startseite = container.read(dashboardProvider);
    return !offen.isLoading &&
        (offen.value?.vollstaendig ?? false) &&
        !termine.isLoading &&
        termine.hasValue &&
        !startseite.isLoading &&
        startseite.hasValue;
  }

  /// Wartet, bis alles steht und sich danach nichts mehr rührt.
  Future<Duration> warte() async {
    final uhr = Stopwatch()..start();
    var gebraucht = Duration.zero;
    var ruhig = 0;
    while (ruhig < 10) {
      expect(uhr.elapsed, lessThan(_grenze));
      final vorher = '${zaehler.schaetzungen}${zaehler.erklaerungen}';
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if (fertig() && vorher == '${zaehler.schaetzungen}${zaehler.erklaerungen}') {
        ruhig++;
      } else {
        ruhig = 0;
        gebraucht = uhr.elapsed;
      }
    }
    return gebraucht;
  }

  Map<int, double> ergebnisse() => {
        for (final j in _jahre)
          j: container.read(steueruebersichtFuerProvider(j)).requireValue.schaetzung.erstattung,
      };

  test('der erste Aufbau liefert alle Jahre, Termine und Startseite', () async {
    await starte();
    final dauer = await warte();
    printOnFailure('$dauer, Schätzungen ${zaehler.schaetzungen}, '
        'Erklärungen ${zaehler.erklaerungen}');

    final offen = container.read(offeneErklaerungenProvider).requireValue;
    expect(offen.fehler, isEmpty);
    expect(
      [for (final l in offen.offen) l.schluessel.steuerjahr],
      [2032, 2032, 2033, 2033, 2034, 2034, 2035, 2035, 2036, 2036],
      reason: 'bis zum laufenden Jahr',
    );
    final termine = container.read(terminlisteProvider).requireValue;
    expect(
      [
        for (final t in termine.termine)
          if (t.eintrag.art == Terminart.steuererklaerung) t.eintrag.kennung,
      ],
      ['2035/1', '2035/2'],
    );
    final startseite = container.read(dashboardProvider).requireValue;
    expect(
      [for (final f in startseite.abgelaufeneFristen) f.steuerjahr],
      [2032, 2032, 2033, 2033, 2034, 2034],
    );
    expect(startseite.steuer!.steuerjahr, 2035);
    expect(zaehler.schaetzungen, _jedesEinmal);
    expect(zaehler.erklaerungen, _jedesEinmal);
  });

  test('ein Bescheid für ein Jahr rechnet keine Steuerschätzung neu', () async {
    await starte();
    await warte();
    final vorher = ergebnisse();
    zaehler.leeren();
    await bescheid(db, Belegperson.person1, 321.09, jahr: 2032, vom: DateTime.utc(2033, 5, 5));
    final dauer = await warte();
    printOnFailure('$dauer, Schätzungen ${zaehler.schaetzungen}, '
        'Erklärungen ${zaehler.erklaerungen}');

    final j2032 = container.read(erklaerungsjahrProvider(2032)).requireValue;
    expect(j2032.lagen.first.stand, Erklaerungsstand.bescheid);
    expect(container.read(offeneErklaerungenProvider).requireValue.offen, hasLength(9));
    expect(zaehler.schaetzungen, isEmpty);
    // Alle Jahre lesen dieselbe Tabelle; öfter als einmal wird keines neu.
    expect(zaehler.erklaerungen, _jedesEinmal);
    expect(ergebnisse(), vorher);
  });

  test('neuer Lohn für ein Jahr rechnet jedes Jahr nur einmal neu', () async {
    await starte();
    await warte();
    final vorher = ergebnisse();
    zaehler.leeren();
    await db.into(db.steuerangaben).insertOnConflictUpdate(SteuerangabenCompanion.insert(
          steuerjahr: 2033,
          person: Belegperson.person1.bezeichnung,
          bruttolohn: const Value(40000),
          lohnsteuer: const Value(6500),
        ));
    final dauer = await warte();
    printOnFailure('$dauer, Schätzungen ${zaehler.schaetzungen}, '
        'Erklärungen ${zaehler.erklaerungen}');

    // Alle Jahre rechnen aus denselben Tabellen, deshalb rechnen auch die
    // übrigen – aber nur einmal und mit demselben Ergebnis.
    expect(zaehler.schaetzungen, _jedesEinmal);
    expect(zaehler.erklaerungen, _jedesEinmal);
    expect(ergebnisse(), {...vorher, 2033: closeTo(vorher[2033]! + 500, 0.005)});
  });

  test('eine Einstellung ohne Bezug zur Steuer rechnet jedes Jahr höchstens einmal neu', () async {
    await starte();
    await warte();
    final vorher = ergebnisse();
    zaehler.leeren();
    await db.setzeEinstellung(Einstellung.warnfristTage, '45');
    await warte();
    for (final gerechnet in [zaehler.schaetzungen, zaehler.erklaerungen]) {
      expect(gerechnet.values, everyElement(1), reason: '$gerechnet');
    }
    expect(ergebnisse(), vorher);
  });

  testWidgets('Startseite und Terminliste zeigen zehn Jahre nach einem Aufbau', (tester) async {
    final uhr = Stopwatch()..start();
    await starteApp(tester, uhr: () => _uhr, vorbereiten: _zehnJahre);
    final start = uhr.elapsed;
    final container = ProviderScope.containerOf(tester.element(find.byType(AppShell)));
    expect(container.read(offeneErklaerungenProvider).requireValue.vollstaendig, isTrue);
    await klappeHinweiseAuf(tester);
    for (final jahr in [2032, 2033, 2034]) {
      for (final name in ['Markus', 'Petra']) {
        expect(find.text('Steuererklärung $jahr von $name: Frist abgelaufen'), findsOneWidget);
      }
    }
    expect(find.text('Steuer 2035: Ergebnis der Schätzung'), findsOneWidget);

    final eintrag =
        find.descendant(of: find.byType(Seitenleiste), matching: find.text('Termine & Fristen'));
    uhr.reset();
    await tester.tap(eintrag);
    // Ein einziges Bild: Die Liste steht sofort da, ohne Ladeanzeige.
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(
      find.descendant(
        of: find.byType(Datentabelle),
        matching: find.textContaining('Steuererklärung 2035 – '),
      ),
      findsNWidgets(2),
    );
    final liste = uhr.elapsed;
    printOnFailure('Start $start, Terminliste $liste');
    expect(start, lessThan(_grenze));
    expect(liste, lessThan(_grenze));
    await tester.pumpAndSettle();
    await beendeApp(tester);
  });
}
