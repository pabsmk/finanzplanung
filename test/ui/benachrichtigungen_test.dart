import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/einstellungen_repository.dart';
import 'package:finanzplanung/data/termine_repository.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:finanzplanung/domain/termine/erinnerungen.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/domain/termine/termingruppen.dart';
import 'package:finanzplanung/ui/einstellungen/einstellungen_anbieter.dart';
import 'package:finanzplanung/ui/jahresplan/jahresplan_anbieter.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/shell/modul.dart';
import 'package:finanzplanung/ui/termine/benachrichtigungen_anbieter.dart';
import 'package:finanzplanung/ui/termine/benachrichtigungen_dialog.dart';
import 'package:finanzplanung/ui/termine/benachrichtigungswaechter.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:finanzplanung/ui/widgets/dialograhmen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'mappe_daten.dart';
import 'test_app.dart';

/// Merkt sich, was die App bei Windows vormerkt und zeigt.
class _Protokoll implements Benachrichtigungsdienst {
  _Protokoll({this.kannZeigen = true});

  final bool kannZeigen;
  bool gestartet = false;
  void Function()? onGeoeffnet;

  /// Jeder Aufruf von [vormerken] mit dem ganzen Plan.
  final plaene = <List<Erinnerung>>[];
  final gezeigt = <(String, String)>[];

  @override
  bool get verfuegbar => gestartet && kannZeigen;

  @override
  Future<void> starten({required void Function() onGeoeffnet}) async {
    gestartet = true;
    this.onGeoeffnet = onGeoeffnet;
  }

  @override
  Future<void> vormerken(List<Erinnerung> plan) async => plaene.add(plan);

  @override
  Future<void> zeigen({required String titel, required String text}) async =>
      gezeigt.add((titel, text));
}

/// Ein Speicher, dessen Schreiben scheitert, solange [klemmt] gilt.
class _KlemmendeEinstellungen extends EinstellungenRepository {
  _KlemmendeEinstellungen(super.db);

  bool klemmt = true;

  @override
  Future<void> setzeMehrere(Map<Einstellung, String> werte) async {
    if (klemmt) throw StateError('Platte voll');
    return super.setzeMehrere(werte);
  }
}

void main() {
  Future<AppDatenbank> starte(
    WidgetTester tester,
    _Protokoll dienst, {
    Future<void> Function(AppDatenbank db)? vorbereiten,
    DateTime Function()? uhr,
    List<Override> dazu = const [],
  }) =>
      starteApp(
        tester,
        vorbereiten: vorbereiten,
        uhr: uhr,
        ueberschreiben: [benachrichtigungsdienstProvider.overrideWithValue(dienst), ...dazu],
      );

  /// Lässt die Wartezeit des Abgleichs verstreichen.
  Future<void> abgleichen(WidgetTester tester) async {
    await tester.pump(Benachrichtigungswaechter.wartezeit);
    await tester.pumpAndSettle();
  }

  /// Das Fenster der App verliert den Fokus und bekommt ihn wieder.
  Future<void> fensterNachVorn() async {
    for (final zustand in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
        'flutter/lifecycle',
        const StringCodec().encodeMessage('$zustand'),
        (_) {},
      );
    }
  }

  Future<void> zuTermine(WidgetTester tester) async {
    await tester.tap(find.text('Termine & Fristen'));
    await tester.pumpAndSettle();
  }

  Future<void> oeffneDialog(WidgetTester tester) async {
    await zuTermine(tester);
    await tester.tap(find.byTooltip('Benachrichtigungen'));
    await tester.pumpAndSettle();
  }

  Future<void> waehle<T>(WidgetTester tester, String feld, String wert) async {
    await tester.tap(find.widgetWithText(DropdownButtonFormField<T>, feld));
    await tester.pumpAndSettle();
    await tester.tap(find.text(wert).last);
    await tester.pumpAndSettle();
  }

  Future<String> einstellung(WidgetTester tester, AppDatenbank db, Einstellung e) async =>
      (await tester.runAsync(() => db.einstellung(e)))!;

  testWidgets('beim Start merkt die App die Erinnerungen der Mappe vor', (tester) async {
    final dienst = _Protokoll();
    await starte(tester, dienst, vorbereiten: ladeMappe);
    await abgleichen(tester);

    expect(dienst.gestartet, isTrue);
    expect(dienst.plaene, hasLength(1));
    final plan = dienst.plaene.single;
    // Jeder Termin ab morgen: sieben Tage vorher und am Tag selbst, jeweils um 9 Uhr.
    expect(plan.first.zeitpunkt.hour, 9);
    expect(plan.every((e) => e.zeitpunkt.isAfter(testUhrzeit)), isTrue);
    final silvester = plan.firstWhere((e) => e.zeitpunkt == DateTime(2026, 12, 31, 9));
    expect(silvester.titel, endsWith('Termine heute fällig'));
    expect(silvester.text, contains('Kündigungsfrist: Internet & Festnetz'));
    expect(plan.any((e) => e.zeitpunkt == DateTime(2026, 12, 24, 9)), isTrue);
    // Der überfällige Termin der Mappe bekommt keine Erinnerung mehr.
    expect(plan.any((e) => e.text.contains('Nebenkosten 2025')), isFalse);

    await beendeApp(tester);
  });

  testWidgets('ein neuer Termin wird nach kurzer Wartezeit vorgemerkt', (tester) async {
    final dienst = _Protokoll();
    final db = await starte(tester, dienst);
    await abgleichen(tester);
    expect(dienst.plaene.single, isEmpty);

    await tester.runAsync(() => db.into(db.termine).insert(TermineCompanion.insert(
          datum: DateTime.utc(2026, 12, 20),
          termin: 'Hauptuntersuchung (TÜV) Auto',
          bereich: const Value('Mobilität'),
        )));
    await tester.pumpAndSettle();
    // Noch nicht: Die App wartet, ob weitere Änderungen folgen.
    expect(dienst.plaene, hasLength(1));
    await abgleichen(tester);

    expect(dienst.plaene, hasLength(2));
    expect(
      [for (final e in dienst.plaene.last) (e.zeitpunkt, e.titel, e.text)],
      [
        (
          DateTime(2026, 12, 13, 9),
          'Hauptuntersuchung (TÜV) Auto',
          'In 7 Tagen fällig (20.12.2026) · Mobilität',
        ),
        (DateTime(2026, 12, 20, 9), 'Hauptuntersuchung (TÜV) Auto', 'Heute fällig · Mobilität'),
      ],
    );

    await beendeApp(tester);
  });

  testWidgets('nach Tagen im Standby rechnen Terminliste und Erinnerungen mit dem neuen Tag',
      (tester) async {
    var jetzt = DateTime(2026, 12, 3, 8);
    final dienst = _Protokoll();
    await starte(
      tester,
      dienst,
      uhr: () => jetzt,
      vorbereiten: (db) async {
        await db.into(db.termine).insert(TermineCompanion.insert(
              datum: DateTime.utc(2026, 12, 20),
              termin: 'Hauptuntersuchung (TÜV) Auto',
              bereich: const Value('Mobilität'),
            ));
      },
    );
    await abgleichen(tester);
    await zuTermine(tester);

    expect(
      [for (final e in dienst.plaene.single) e.zeitpunkt],
      [DateTime(2026, 12, 13, 9), DateTime(2026, 12, 20, 9)],
    );
    expect(find.text('in 17 Tagen'), findsOneWidget);

    // Zehn Tage später wacht der Rechner auf; für die App ist eine Stunde vergangen.
    jetzt = DateTime(2026, 12, 13, 10);
    await tester.pump(const Duration(hours: 1));
    await abgleichen(tester);

    expect(find.text('in 7 Tagen'), findsOneWidget);
    expect(find.text('in 17 Tagen'), findsNothing);
    expect(dienst.plaene, hasLength(2));
    // Die Erinnerung sieben Tage vorher wäre heute um 9 Uhr gekommen – vorbei.
    expect(
      [for (final e in dienst.plaene.last) (e.zeitpunkt, e.text)],
      [(DateTime(2026, 12, 20, 9), 'Heute fällig · Mobilität')],
    );

    // Bleibt der Tag derselbe, geht der unveränderte Plan nicht erneut an Windows.
    jetzt = DateTime(2026, 12, 13, 11);
    await tester.pump(const Duration(hours: 1));
    await abgleichen(tester);
    expect(dienst.plaene, hasLength(2));
    expect(find.text('in 7 Tagen'), findsOneWidget);

    await beendeApp(tester);
  });

  testWidgets('im Stundentakt fällt eine verstrichene Erinnerung aus dem Plan', (tester) async {
    var jetzt = DateTime(2026, 12, 3, 8);
    final dienst = _Protokoll();
    await starte(
      tester,
      dienst,
      uhr: () => jetzt,
      vorbereiten: (db) async {
        await db.into(db.termine).insert(TermineCompanion.insert(
              datum: DateTime.utc(2026, 12, 10),
              termin: 'Hauptuntersuchung (TÜV) Auto',
            ));
      },
    );
    await abgleichen(tester);
    expect(
      [for (final e in dienst.plaene.single) e.zeitpunkt],
      [DateTime(2026, 12, 3, 9), DateTime(2026, 12, 10, 9)],
    );

    // Derselbe Tag, aber die Erinnerung von 9 Uhr ist vorbei.
    jetzt = DateTime(2026, 12, 3, 9, 30);
    await tester.pump(const Duration(hours: 1));
    await abgleichen(tester);

    expect(dienst.plaene, hasLength(2));
    expect([for (final e in dienst.plaene.last) e.zeitpunkt], [DateTime(2026, 12, 10, 9)]);

    await beendeApp(tester);
  });

  testWidgets('kommt das Fenster nach vorn, geht nur ein geänderter Plan an Windows',
      (tester) async {
    var jetzt = DateTime(2026, 12, 3, 8);
    final dienst = _Protokoll();
    await starte(
      tester,
      dienst,
      uhr: () => jetzt,
      vorbereiten: (db) async {
        await db.into(db.termine).insert(TermineCompanion.insert(
              datum: DateTime.utc(2026, 12, 10),
              termin: 'Hauptuntersuchung (TÜV) Auto',
            ));
      },
    );
    await abgleichen(tester);
    expect(dienst.plaene, hasLength(1));

    // Vor 9 Uhr stehen noch dieselben Erinnerungen aus.
    jetzt = DateTime(2026, 12, 3, 8, 30);
    await fensterNachVorn();
    await abgleichen(tester);
    expect(dienst.plaene, hasLength(1));

    jetzt = DateTime(2026, 12, 3, 9, 30);
    await fensterNachVorn();
    await abgleichen(tester);
    expect(dienst.plaene, hasLength(2));
    expect([for (final e in dienst.plaene.last) e.zeitpunkt], [DateTime(2026, 12, 10, 9)]);

    await beendeApp(tester);
  });

  testWidgets('der Dialog zeigt den Stand und speichert Vorlauf und Uhrzeit', (tester) async {
    final dienst = _Protokoll();
    final db = await starte(tester, dienst, vorbereiten: ladeMappe);
    await abgleichen(tester);
    final vorher = dienst.plaene.single.length;

    await oeffneDialog(tester);
    expect(find.text('Benachrichtigungen'), findsWidgets);
    expect(find.text('Ein'), findsOneWidget);
    expect(find.text('7 Tage vorher'), findsOneWidget);
    expect(find.text('09:00 Uhr'), findsOneWidget);
    final naechste = dienst.plaene.single.first.zeitpunkt;
    expect(
      find.textContaining('Damit sind $vorher Erinnerungen vorgemerkt, die nächste am '),
      findsOneWidget,
    );
    expect(find.textContaining('um ${uhrzeitText(naechste.hour)}.'), findsOneWidget);

    await waehle<int>(tester, 'Vorab erinnern', 'nicht');
    await waehle<int>(tester, 'Uhrzeit', '19:00 Uhr');
    // Der Stand rechnet sofort mit der Auswahl.
    expect(find.textContaining('um 19:00 Uhr.'), findsOneWidget);
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    // Speichern gibt den neuen Plan gleich an Windows weiter.
    expect(dienst.plaene, hasLength(2));
    expect(dienst.plaene.last.every((e) => e.zeitpunkt.hour == 19), isTrue);
    await abgleichen(tester);

    expect(await einstellung(tester, db, Einstellung.benachrichtigungVorlaufTage), '0');
    expect(await einstellung(tester, db, Einstellung.benachrichtigungStunde), '19');
    expect(await einstellung(tester, db, Einstellung.benachrichtigungen), 'ja');
    final neu = dienst.plaene.last;
    expect(neu.length, lessThan(vorher));
    expect(neu.every((e) => e.zeitpunkt.hour == 19), isTrue);
    expect(neu.every((e) => e.posten.every((p) => p.tage == 0)), isTrue);

    await beendeApp(tester);
  });

  testWidgets('scheitert das Schreiben, nennt der Dialog den Fehler und lässt erneut speichern',
      (tester) async {
    final dienst = _Protokoll();
    late _KlemmendeEinstellungen repo;
    final db = await starteApp(
      tester,
      vorbereiten: ladeMappe,
      ueberschreiben: [
        benachrichtigungsdienstProvider.overrideWithValue(dienst),
        einstellungenRepositoryProvider.overrideWith(
          (ref) => repo = _KlemmendeEinstellungen(ref.watch(datenbankProvider)),
        ),
      ],
    );
    await abgleichen(tester);
    final plaene = dienst.plaene.length;

    await oeffneDialog(tester);
    await waehle<int>(tester, 'Uhrzeit', '19:00 Uhr');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      find.text('Die Einstellungen ließen sich nicht speichern. (Bad state: Platte voll)'),
      findsOneWidget,
    );
    expect(find.byType(BenachrichtigungenDialog), findsOneWidget);
    expect(tester.widget<Dialograhmen>(find.byType(Dialograhmen)).onSpeichern, isNotNull);
    expect(dienst.plaene, hasLength(plaene));
    expect(await einstellung(tester, db, Einstellung.benachrichtigungStunde), '9');

    repo.klemmt = false;
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.byType(BenachrichtigungenDialog), findsNothing);
    expect(find.textContaining('ließen sich nicht speichern'), findsNothing);
    expect(await einstellung(tester, db, Einstellung.benachrichtigungStunde), '19');

    await beendeApp(tester);
  });

  testWidgets('ausgeschaltet bleibt nichts vorgemerkt', (tester) async {
    final dienst = _Protokoll();
    final db = await starte(tester, dienst, vorbereiten: ladeMappe);
    await abgleichen(tester);
    expect(dienst.plaene.single, isNotEmpty);

    await oeffneDialog(tester);
    await waehle<bool>(tester, 'Benachrichtigungen', 'Aus');
    expect(
      find.text('Ausgeschaltet – Windows zeigt keine Erinnerungen der Finanzplanung.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    // Sofort, nicht erst nach der Wartezeit: Die App könnte gleich geschlossen werden.
    expect(dienst.plaene, hasLength(2));
    expect(dienst.plaene.last, isEmpty);
    await abgleichen(tester);

    expect(await einstellung(tester, db, Einstellung.benachrichtigungen), 'nein');
    expect(dienst.plaene.last, isEmpty);
    // Die Glocke im Terminmodul zeigt den Zustand.
    expect(
      find.descendant(
        of: find.byTooltip('Benachrichtigungen'),
        matching: find.byIcon(Icons.notifications_off_outlined),
      ),
      findsOneWidget,
    );

    await beendeApp(tester);
  });

  testWidgets('„Probe senden“ zeigt sofort eine Benachrichtigung', (tester) async {
    final dienst = _Protokoll();
    await starte(tester, dienst);
    await oeffneDialog(tester);
    expect(
      find.text('Derzeit steht kein Termin an, an den zu erinnern wäre.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Probe senden'));
    await tester.pumpAndSettle();

    expect(dienst.gezeigt.single.$1, 'Probe der Finanzplanung');
    expect(find.textContaining('Probe gesendet.'), findsOneWidget);

    await beendeApp(tester);
  });

  testWidgets('ohne Benachrichtigungen des Geräts sagt es der Dialog', (tester) async {
    final dienst = _Protokoll(kannZeigen: false);
    await starte(tester, dienst, vorbereiten: ladeMappe);
    await abgleichen(tester);
    expect(dienst.plaene, isEmpty);

    await oeffneDialog(tester);
    expect(
      find.text(
        'Auf diesem Gerät kann die Finanzplanung keine Windows-Benachrichtigungen zeigen.',
      ),
      findsOneWidget,
    );
    final probe = tester.widget<TextButton>(find.widgetWithText(TextButton, 'Probe senden'));
    expect(probe.onPressed, isNull);

    await beendeApp(tester);
  });

  testWidgets('ein Klick auf eine Benachrichtigung öffnet die Terminliste', (tester) async {
    final dienst = _Protokoll();
    await starte(tester, dienst, vorbereiten: ladeMappe);
    final shell = ProviderScope.containerOf(tester.element(find.byType(AppShell)));
    expect(shell.read(ausgewaehltesModulProvider), Modul.dashboard);

    dienst.onGeoeffnet!();
    await tester.pumpAndSettle();

    expect(shell.read(ausgewaehltesModulProvider), Modul.termine);
    expect(find.byTooltip('Benachrichtigungen'), findsOneWidget);

    await beendeApp(tester);
  });

  testWidgets('die Einstellungen zeigen Vorlauf und Uhrzeit und öffnen den Dialog',
      (tester) async {
    final dienst = _Protokoll();
    await starte(tester, dienst);
    await tester.tap(find.text('Einstellungen'));
    await tester.pumpAndSettle();

    final zeile = find.text('Benachrichtigungen');
    await tester.ensureVisible(zeile);
    await tester.pumpAndSettle();
    expect(find.text('7 Tage vorher · 09:00 Uhr'), findsOneWidget);

    await tester.tap(zeile);
    await tester.pumpAndSettle();
    await waehle<bool>(tester, 'Benachrichtigungen', 'Aus');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Aus'), findsOneWidget);
    expect(find.text('7 Tage vorher · 09:00 Uhr'), findsNothing);

    await beendeApp(tester);
  });

  group('Steuererklärungen', () {
    /// Die Erinnerungen von [plan] am [tag], als Titel und Text.
    List<(String, String)> amTag(List<Erinnerung> plan, DateTime tag) => [
          for (final e in plan)
            if (e.zeitpunkt == DateTime(tag.year, tag.month, tag.day, 9)) (e.titel, e.text),
        ];

    /// Zwei eigene Erklärungen für 2026, beide mit Abgabepflicht.
    Future<void> zuZweit(AppDatenbank db) async {
      await ladeMappe(db);
      await db.setzeEinstellung(Einstellung.zusammenveranlagung, 'nein');
      await db.setzeEinstellung(Einstellung.haushaltsform, 'unverheiratet');
      for (final person in ['Person 1', 'Person 2']) {
        await db.into(db.steuererklaerungen).insert(SteuererklaerungenCompanion.insert(
              steuerjahr: 2026,
              person: person,
              abgabepflicht: const Value('pflicht'),
            ));
      }
    }

    final frist = DateTime.utc(2027, 8, 2);

    testWidgets('zwei Erklärungen mit derselben Frist ergeben eine Erinnerung mit beiden',
        (tester) async {
      final dienst = _Protokoll();
      await starte(tester, dienst, vorbereiten: zuZweit);
      await abgleichen(tester);

      final plan = dienst.plaene.single;
      final [am, vorher] = [
        for (final tag in [frist, frist.subtract(const Duration(days: 7))])
          plan.singleWhere((e) => e.zeitpunkt == DateTime(tag.year, tag.month, tag.day, 9)),
      ];
      for (final e in [am, vorher]) {
        expect([
          for (final p in e.posten)
            if (p.termin.datum == frist) p.termin.eintrag.kennung,
        ], ['2026/1', '2026/2']);
      }
      expect(am.titel, '2 Termine heute fällig');
      expect(am.text, contains('Steuererklärung 2026 – Markus'));
      expect(am.text, contains('Steuererklärung 2026 – Petra'));
      // Windows erkennt eine Erinnerung an ihrer Nummer; keine kommt zweimal vor.
      expect({for (final e in plan) e.id}, hasLength(plan.length));
      await beendeApp(tester);
    });

    testWidgets('die Erinnerung für den 31.07.2027 weicht beim ersten Abgleich der für den '
        '02.08.2027', (tester) async {
      final dienst = _Protokoll();
      // Was eine frühere Version vorgemerkt hat; ein Abgleich ersetzt alles.
      final alt = Termineintrag.steuererklaerung(
        steuerjahr: 2026,
        kennung: '2026',
        frist: DateTime.utc(2027, 7, 31),
        zusatz: 'Pflichtabgabe',
      );
      await dienst.vormerken(erinnerungsplanFuer(
        termine: berechneTermine(
          stichtag: testStichtag,
          horizontMonate: 24,
          eintraege: [alt],
        ).termine,
        einstellungen: const Erinnerungseinstellungen(aktiv: true, vorlaufTage: 7, stunde: 9),
        jetzt: testUhrzeit,
      ));
      expect(amTag(dienst.plaene.last, DateTime.utc(2027, 7, 31)), hasLength(1));

      await starte(tester, dienst, vorbereiten: ladeMappe);
      await abgleichen(tester);
      expect(dienst.plaene, hasLength(2));
      final neu = dienst.plaene.last;
      expect(amTag(neu, DateTime.utc(2027, 7, 31)), isEmpty);
      expect(
        amTag(neu, frist).single.$1,
        'Steuererklärung 2026 (Pflichtabgabe – Renten neben dem Lohn)',
      );
      await beendeApp(tester);
    });

    testWidgets('lädt ein Steuerjahr noch, steht die Liste da, und vorgemerkt wird nichts – '
        'auch nicht aus dem Dialog', (tester) async {
      final dienst = _Protokoll();
      final db = await starte(
        tester,
        dienst,
        vorbereiten: ladeMappe,
        dazu: [parameterjahrProvider(2026).overrideWithValue(const AsyncLoading())],
      );
      await abgleichen(tester);
      expect(dienst.plaene, isEmpty);

      await zuTermine(tester);
      expect(find.text('Kündigungsfrist: Internet & Festnetz'), findsWidgets);
      await tester.tap(find.byTooltip('Benachrichtigungen'));
      await tester.pumpAndSettle();
      await waehle<int>(tester, 'Vorab erinnern', '14 Tage vorher');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      await abgleichen(tester);
      expect(await einstellung(tester, db, Einstellung.benachrichtigungVorlaufTage), '14');
      expect(dienst.plaene, isEmpty);

      // Ausschalten geht sofort: Dafür braucht es keine Termine.
      await tester.tap(find.byTooltip('Benachrichtigungen'));
      await tester.pumpAndSettle();
      await waehle<bool>(tester, 'Benachrichtigungen', 'Aus');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(dienst.plaene.single, isEmpty);
      await beendeApp(tester);
    });

    testWidgets('ein Steuerjahr, das sich nicht rechnen lässt, hält das Vormerken nicht auf',
        (tester) async {
      final dienst = _Protokoll();
      await starte(tester, dienst, vorbereiten: ladeMappe, dazu: [
        parameterjahrProvider(2026).overrideWithValue(AsyncData(Parameterjahr(
          satz: Parametersatz(2026, const {}),
          stand: 2026,
          anzahl: 0,
          ohneStand: 0,
          vorlaeufig: 0,
        ))),
      ]);
      await abgleichen(tester);
      final plan = dienst.plaene.single;
      expect(plan, isNotEmpty);
      expect(amTag(plan, frist), isEmpty);
      await beendeApp(tester);
    });
  });

  group('Erinnerungen je Gruppe', () {
    /// Zeitpunkt, Titel und Text jeder Erinnerung – zum Vergleich ganzer Pläne.
    List<(DateTime, String, String)> inhalt(List<Erinnerung> plan) =>
        [for (final e in plan) (e.zeitpunkt, e.titel, e.text)];

    /// Ob [plan] an einen Termin mit der Bezeichnung [termin] erinnert.
    bool erinnertAn(List<Erinnerung> plan, String termin) =>
        plan.any((e) => e.posten.any((p) => p.termin.eintrag.bezeichnung == termin));

    /// Die Zahl im Satz „Damit sind n Erinnerungen vorgemerkt …“.
    int vorgemerkt(WidgetTester tester) {
      final satz = tester.widget<Text>(find.textContaining('Damit sind ')).data!;
      return int.parse(RegExp(r'Damit sind (\d+) Erinnerungen').firstMatch(satz)!.group(1)!);
    }

    ProviderContainer behaelter(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(AppShell)));

    Future<void> tuev(AppDatenbank db) => db.into(db.termine).insert(TermineCompanion.insert(
          datum: DateTime.utc(2026, 12, 20),
          termin: 'Hauptuntersuchung (TÜV) Auto',
          bereich: const Value('Mobilität'),
        ));

    testWidgets('eine Gruppe auf „Nicht erinnern“ nimmt nur ihre Erinnerungen weg',
        (tester) async {
      final dienst = _Protokoll();
      final db = await starte(tester, dienst, vorbereiten: (db) async {
        await ladeMappe(db);
        await tuev(db);
      });
      await abgleichen(tester);
      expect(erinnertAn(dienst.plaene.single, 'Hauptuntersuchung (TÜV) Auto'), isTrue);

      await oeffneDialog(tester);
      await waehle<Gruppenwahl?>(tester, 'Eigene Termine', 'Nicht erinnern');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();

      // Sofort vorgemerkt: ohne den eigenen Termin, die Kündigungsfristen bleiben.
      expect(dienst.plaene, hasLength(2));
      final plan = dienst.plaene.last;
      expect(erinnertAn(plan, 'Hauptuntersuchung (TÜV) Auto'), isFalse);
      expect(erinnertAn(plan, 'Kündigungsfrist: Internet & Festnetz'), isTrue);
      expect(await einstellung(tester, db, Einstellung.benachrichtigungJeGruppe), 'eigene=aus');
      // Nur Windows schweigt: Die Terminliste zeigt den Termin weiter – neben
      // dem gleichnamigen der Mappe im März.
      expect(find.text('Hauptuntersuchung (TÜV) Auto'), findsWidgets);
      expect(
        [
          for (final t in behaelter(tester).read(terminlisteProvider).requireValue.termine)
            if (t.eintrag.bezeichnung == 'Hauptuntersuchung (TÜV) Auto') t.datum,
        ],
        [DateTime.utc(2026, 12, 20), DateTime.utc(2027, 3, 15)],
      );

      await beendeApp(tester);
    });

    testWidgets('der Stand rechnet die Wahl je Gruppe sofort mit', (tester) async {
      final dienst = _Protokoll();
      final db = await starte(tester, dienst, vorbereiten: ladeMappe);
      await abgleichen(tester);

      await oeffneDialog(tester);
      final vorher = vorgemerkt(tester);
      expect(vorher, dienst.plaene.single.length);

      await waehle<Gruppenwahl?>(tester, 'Kündigungen', 'Nicht erinnern');
      final ohneKuendigungen = vorgemerkt(tester);
      expect(ohneKuendigungen, lessThan(vorher));
      await waehle<Gruppenwahl?>(tester, 'Kündigungen', 'Wie oben');
      expect(vorgemerkt(tester), vorher);

      // Ungespeichert bleibt alles beim Alten.
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(await einstellung(tester, db, Einstellung.benachrichtigungJeGruppe), '');

      await beendeApp(tester);
    });

    testWidgets('ein kaputter Wert gilt als ohne eigene Wahl', (tester) async {
      final dienst = _Protokoll();
      final db = await starte(tester, dienst, vorbereiten: (db) async {
        await ladeMappe(db);
        await db.setzeEinstellung(
          Einstellung.benachrichtigungJeGruppe,
          'murks;=;kuendigungen=;eigene=zehn;steuer=0x1e',
        );
      });
      await abgleichen(tester);
      final kaputt = dienst.plaene.single;
      expect(kaputt, isNotEmpty);

      await oeffneDialog(tester);
      expect(find.text('Wie oben'), findsNWidgets(8));
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();

      expect(await einstellung(tester, db, Einstellung.benachrichtigungJeGruppe), '');
      // Der Plan ohne Wert ist derselbe wie mit dem kaputten.
      expect(inhalt(dienst.plaene.last), inhalt(kaputt));

      await beendeApp(tester);
    });

    testWidgets('ein erledigter Termin bekommt keine Erinnerung', (tester) async {
      final dienst = _Protokoll();
      await starte(tester, dienst, vorbereiten: tuev);
      await abgleichen(tester);
      expect(
        [for (final e in dienst.plaene.last) e.zeitpunkt],
        [DateTime(2026, 12, 13, 9), DateTime(2026, 12, 20, 9)],
      );

      final app = behaelter(tester);
      final eintrag = app
          .read(erinnerungstermineProvider)
          .requireValue
          .termine
          .singleWhere((t) => t.eintrag.bezeichnung == 'Hauptuntersuchung (TÜV) Auto')
          .eintrag;
      final repo = app.read(erledigteTermineRepositoryProvider);
      await tester.runAsync(() => repo.abhaken(
            schluessel: eintrag.schluessel!,
            erledigtAm: testStichtag,
            bezeichnung: eintrag.bezeichnung,
            bereich: eintrag.bereich,
          ));
      await tester.pumpAndSettle();
      await abgleichen(tester);
      expect(dienst.plaene, hasLength(2));
      expect(erinnertAn(dienst.plaene.last, 'Hauptuntersuchung (TÜV) Auto'), isFalse);

      await tester.runAsync(() => repo.zuruecknehmenSchluessel(eintrag.schluessel!));
      await tester.pumpAndSettle();
      await abgleichen(tester);
      expect(dienst.plaene, hasLength(3));
      expect(
        [for (final e in dienst.plaene.last) e.zeitpunkt],
        [DateTime(2026, 12, 13, 9), DateTime(2026, 12, 20, 9)],
      );

      await beendeApp(tester);
    });

    testWidgets('ein als bezahlt abgehakter einmaliger Posten bekommt keine Erinnerung',
        (tester) async {
      const termin = 'Abrechnung: Wasser 2026';
      final dienst = _Protokoll();
      late int id;
      await starte(tester, dienst, vorbereiten: (db) async {
        id = await db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
              name: 'Wasser 2026',
              faelligAm: Value(DateTime.utc(2026, 12, 20)),
              betrag: -120,
            ));
      });
      await abgleichen(tester);
      expect(
        [
          for (final e in dienst.plaene.last)
            if (erinnertAn([e], termin)) e.zeitpunkt,
        ],
        [DateTime(2026, 12, 13, 9), DateTime(2026, 12, 20, 9)],
      );

      final repo = behaelter(tester).read(abrechnungenRepositoryProvider);
      await tester.runAsync(() => repo.alsBezahltAbhaken(id, bezahltAm: testStichtag));
      await tester.pumpAndSettle();
      await abgleichen(tester);
      expect(dienst.plaene, hasLength(2));
      expect(erinnertAn(dienst.plaene.last, termin), isFalse);
      // Der Verlauf der erledigten Termine bleibt leer: Der Haken steht am Posten.
      expect(behaelter(tester).read(erledigteTermineProvider).requireValue, isEmpty);

      await tester.runAsync(() => repo.bezahltZuruecknehmen(id));
      await tester.pumpAndSettle();
      await abgleichen(tester);
      expect(dienst.plaene, hasLength(3));
      expect(erinnertAn(dienst.plaene.last, termin), isTrue);

      await beendeApp(tester);
    });

    testWidgets('ein abgehakter künftiger Termin fehlt im Plan, der Dialog nennt dieselbe Zahl',
        (tester) async {
      const termin = 'Freistellungsauftrag & Sparer-Pauschbetrag prüfen';
      final dienst = _Protokoll();
      await starte(tester, dienst, vorbereiten: ladeMappe);
      await abgleichen(tester);
      expect(erinnertAn(dienst.plaene.single, termin), isTrue);

      final app = behaelter(tester);
      final eintrag = app
          .read(erinnerungstermineProvider)
          .requireValue
          .termine
          .singleWhere((t) => t.eintrag.bezeichnung == termin)
          .eintrag;
      await tester.runAsync(() => app.read(erledigteTermineRepositoryProvider).abhaken(
            schluessel: eintrag.schluessel!,
            erledigtAm: testStichtag,
            bezeichnung: eintrag.bezeichnung,
            bereich: eintrag.bereich,
          ));
      await tester.pumpAndSettle();
      await abgleichen(tester);

      expect(dienst.plaene, hasLength(2));
      final plan = dienst.plaene.last;
      expect(erinnertAn(plan, termin), isFalse);
      expect(erinnertAn(plan, 'Kündigungsfrist: Internet & Festnetz'), isTrue);

      await oeffneDialog(tester);
      expect(vorgemerkt(tester), plan.length);

      await beendeApp(tester);
    });

    testWidgets('Vorauszahlung und Weiterantrag folgen der Wahl ihrer Gruppe', (tester) async {
      const rate = 'Steuervorauszahlung 2026 (275,00\u00a0€)';
      const antrag = 'Weiterantrag Wohngeld – bewilligt bis 28.02.2027';
      final dienst = _Protokoll();
      final db = await starte(tester, dienst, vorbereiten: (db) async {
        await db.into(db.steuervorauszahlungen).insert(SteuervorauszahlungenCompanion.insert(
              steuerjahr: 2026,
              person: 'Gemeinsam',
              faelligAm: DateTime.utc(2026, 12, 17),
              einkommensteuer: const Value(275),
            ));
        await db.into(db.bewilligungen).insert(BewilligungenCompanion.insert(
              art: 'wohngeld',
              von: Value(DateTime.utc(2026, 3, 1)),
              bis: Value(DateTime.utc(2027, 2, 28)),
            ));
      });
      await abgleichen(tester);
      List<DateTime> zeiten(String termin) => [
            for (final e in dienst.plaene.last)
              if (erinnertAn([e], termin)) e.zeitpunkt,
          ];
      final [vorher, am] = [DateTime(2026, 12, 10, 9), DateTime(2026, 12, 17, 9)];
      expect(zeiten(rate), [vorher, am]);
      // Vom Weiterantrag nur der Tag, der jetzt in der Liste steht, nicht das Ende
      // und nicht der späteste Tag.
      final erinnerung = [DateTime(2026, 12, 25, 9), DateTime(2027, 1, 1, 9)];
      expect(zeiten(antrag), erinnerung);
      expect([for (final e in dienst.plaene.last) e.zeitpunkt], [vorher, am, ...erinnerung]);

      await oeffneDialog(tester);
      await waehle<Gruppenwahl?>(tester, 'Steuer und Nebenkosten', 'Nicht erinnern');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(await einstellung(tester, db, Einstellung.benachrichtigungJeGruppe), 'steuer=aus');
      expect(zeiten(rate), isEmpty);
      expect(zeiten(antrag), erinnerung);

      await tester.tap(find.byTooltip('Benachrichtigungen'));
      await tester.pumpAndSettle();
      await waehle<Gruppenwahl?>(tester, 'Steuer und Nebenkosten', 'Wie oben');
      await waehle<Gruppenwahl?>(tester, 'Einnahmen und Ausgaben', 'Nicht erinnern');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(zeiten(rate), [vorher, am]);
      expect(zeiten(antrag), isEmpty);

      await beendeApp(tester);
    });

    testWidgets('eine Reihe wird an jedem künftigen Vorkommen erinnert', (tester) async {
      final dienst = _Protokoll();
      await starte(
        tester,
        dienst,
        vorbereiten: (db) => TermineRepository(db).speichern(TermineRepository.eintrag(
          datum: DateTime.utc(2026, 12, 20),
          termin: 'Tabletten holen',
          bereich: 'Gesundheit',
          wiederholenMonate: 1,
        )),
      );
      await abgleichen(tester);

      // Jeden Monat sieben Tage vorher und am Tag selbst, so weit die App vorausplant.
      expect(
        [for (final e in dienst.plaene.single) e.zeitpunkt],
        [
          for (var m = 0; m < 12; m++) ...[
            DateTime(2026, 12 + m, 13, 9),
            DateTime(2026, 12 + m, 20, 9),
          ],
        ],
      );
      expect(dienst.plaene.single.every((e) => e.titel == 'Tabletten holen'), isTrue);
      // Die Liste zeigt nur das nächste Vorkommen, erinnert wird an jedes.
      List<DateTime> tage(Provider<AsyncValue<Terminliste>> schicht) => [
            for (final t in behaelter(tester).read(schicht).requireValue.termine)
              if (t.eintrag.bezeichnung == 'Tabletten holen') t.datum,
          ];
      expect(tage(terminlisteProvider), [DateTime.utc(2026, 12, 20)]);
      expect(tage(erinnerungstermineProvider), hasLength(24));

      // Auch der Dialog rechnet mit jedem Vorkommen, nicht nur mit dem der Liste.
      await oeffneDialog(tester);
      expect(
        find.text('Damit sind 24 Erinnerungen vorgemerkt, die nächste am 13.12.2026 um 09:00 Uhr.'),
        findsOneWidget,
      );
      await waehle<Gruppenwahl?>(tester, 'Steuer und Nebenkosten', '14 Tage vorher');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(dienst.plaene, hasLength(2));
      expect(inhalt(dienst.plaene.last), inhalt(dienst.plaene.first));

      await beendeApp(tester);
    });

    testWidgets('ein Vorlauf außerhalb der Auswahl bleibt nach einem Wechsel wählbar',
        (tester) async {
      final dienst = _Protokoll();
      final db = await starte(
        tester,
        dienst,
        vorbereiten: (db) => db.setzeEinstellung(Einstellung.benachrichtigungJeGruppe, 'steuer=45'),
      );
      await oeffneDialog(tester);
      await waehle<Gruppenwahl?>(tester, 'Steuer und Nebenkosten', '30 Tage vorher');
      expect(find.text('45 Tage vorher'), findsNothing);

      await waehle<Gruppenwahl?>(tester, 'Steuer und Nebenkosten', '45 Tage vorher');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(await einstellung(tester, db, Einstellung.benachrichtigungJeGruppe), 'steuer=45');

      await beendeApp(tester);
    });

    testWidgets('solange die Einstellungen laden, bleibt die Wahl je Gruppe gespeichert',
        (tester) async {
      final dienst = _Protokoll();
      final db = await starteApp(
        tester,
        vorbereiten: (db) async {
          await ladeMappe(db);
          await db.setzeEinstellung(Einstellung.benachrichtigungJeGruppe, 'eigene=aus');
        },
        ueberschreiben: [
          benachrichtigungsdienstProvider.overrideWithValue(dienst),
          erinnerungseinstellungenProvider.overrideWithValue(null),
        ],
      );
      await oeffneDialog(tester);
      // Ohne geladene Wahl lässt sich keine Gruppe ändern.
      expect(
        tester
            .widgetList<DropdownButton<Gruppenwahl?>>(find.byType(DropdownButton<Gruppenwahl?>))
            .map((f) => f.onChanged),
        everyElement(isNull),
      );
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();

      expect(await einstellung(tester, db, Einstellung.benachrichtigungJeGruppe), 'eigene=aus');
      // Ein Plan ohne die gespeicherte Wahl geht nicht an Windows.
      expect(dienst.plaene, isEmpty);

      await beendeApp(tester);
    });

    testWidgets('die Einstellungen nennen abweichende Gruppen', (tester) async {
      final dienst = _Protokoll();
      final db = await starte(tester, dienst);
      await tester.tap(find.text('Einstellungen'));
      await tester.pumpAndSettle();
      final zeile = find.text('Benachrichtigungen');
      await tester.ensureVisible(zeile);
      await tester.pumpAndSettle();
      expect(find.text('Windows erinnert an Termine und Fristen'), findsOneWidget);

      await tester.tap(zeile);
      await tester.pumpAndSettle();
      await waehle<Gruppenwahl?>(tester, 'Kündigungen', '60 Tage vorher');
      await waehle<Gruppenwahl?>(tester, 'Ablesungen und Vorräte', 'Nicht erinnern');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();

      expect(
        await einstellung(tester, db, Einstellung.benachrichtigungJeGruppe),
        'kuendigungen=60;ablesungen=aus',
      );
      expect(find.text('1 Gruppe mit eigenem Vorlauf, 1 ohne Erinnerung'), findsOneWidget);
      expect(find.text('Windows erinnert an Termine und Fristen'), findsNothing);
      expect(find.text('7 Tage vorher · 09:00 Uhr'), findsOneWidget);

      await beendeApp(tester);
    });

    testWidgets('„Aus“ sperrt die Gruppen und behält ihre Wahl', (tester) async {
      final dienst = _Protokoll();
      final db = await starte(
        tester,
        dienst,
        vorbereiten: (db) => db.setzeEinstellung(
          Einstellung.benachrichtigungJeGruppe,
          'kuendigungen=45;eigene=aus',
        ),
      );
      await oeffneDialog(tester);
      final gruppenfelder = find.byType(DropdownButton<Gruppenwahl?>);
      expect(gruppenfelder, findsNWidgets(8));
      expect(
        tester.widgetList<DropdownButton<Gruppenwahl?>>(gruppenfelder).map((f) => f.onChanged),
        everyElement(isNotNull),
      );

      await waehle<bool>(tester, 'Benachrichtigungen', 'Aus');
      expect(
        tester.widgetList<DropdownButton<Gruppenwahl?>>(gruppenfelder).map((f) => f.onChanged),
        everyElement(isNull),
      );
      // Gesperrt zeigen die Felder ihre Wahl weiter – auch einen Vorlauf außerhalb der Auswahl.
      expect(find.text('45 Tage vorher'), findsOneWidget);
      expect(find.text('Nicht erinnern'), findsOneWidget);
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();

      expect(await einstellung(tester, db, Einstellung.benachrichtigungen), 'nein');
      expect(
        await einstellung(tester, db, Einstellung.benachrichtigungJeGruppe),
        'kuendigungen=45;eigene=aus',
      );

      await beendeApp(tester);
    });

    testWidgets('stehen alle Gruppen auf „Nicht erinnern“, sagt es der Stand', (tester) async {
      final dienst = _Protokoll();
      await starte(
        tester,
        dienst,
        vorbereiten: (db) async {
          await ladeMappe(db);
          await db.setzeEinstellung(
            Einstellung.benachrichtigungJeGruppe,
            [for (final g in Termingruppe.values) '${g.schluessel}=aus'].join(';'),
          );
        },
      );
      await abgleichen(tester);
      expect(dienst.plaene.single, isEmpty);

      await oeffneDialog(tester);
      expect(
        find.text(
          'Alle Gruppen stehen auf „Nicht erinnern“ – Windows zeigt keine Erinnerungen '
          'der Finanzplanung.',
        ),
        findsOneWidget,
      );
      await waehle<Gruppenwahl?>(tester, 'Eigene Termine', 'Wie oben');
      expect(find.textContaining('Alle Gruppen stehen auf'), findsNothing);
      expect(vorgemerkt(tester), greaterThan(0));

      await beendeApp(tester);
    });

    testWidgets('steht nur eine Gruppe auf „Nicht erinnern“, nennt der leere Stand keine Gruppe',
        (tester) async {
      final dienst = _Protokoll();
      await starte(
        tester,
        dienst,
        vorbereiten: (db) =>
            db.setzeEinstellung(Einstellung.benachrichtigungJeGruppe, 'eigene=aus'),
      );
      await oeffneDialog(tester);
      expect(
        find.text('Derzeit steht kein Termin an, an den zu erinnern wäre.'),
        findsOneWidget,
      );
      expect(find.textContaining('Alle Gruppen stehen auf'), findsNothing);

      await beendeApp(tester);
    });

    testWidgets('bei 1100 × 700 rollt der Dialog bis „Speichern“', (tester) async {
      final dienst = _Protokoll();
      final db = await starte(tester, dienst, vorbereiten: ladeMappe);
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      await oeffneDialog(tester);
      expect(tester.takeException(), isNull);

      await waehle<Gruppenwahl?>(tester, 'Steuer und Nebenkosten', '14 Tage vorher');
      await tester.ensureVisible(find.text('Speichern'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(await einstellung(tester, db, Einstellung.benachrichtigungJeGruppe), 'steuer=14');

      await beendeApp(tester);
    });
  });
}
