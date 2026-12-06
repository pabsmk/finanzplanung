import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/benachrichtigungsdienst.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/termine/erinnerungen.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/shell/modul.dart';
import 'package:finanzplanung/ui/termine/benachrichtigungswaechter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

void main() {
  Future<AppDatenbank> starte(
    WidgetTester tester,
    _Protokoll dienst, {
    Future<void> Function(AppDatenbank db)? vorbereiten,
    DateTime Function()? uhr,
  }) =>
      starteApp(
        tester,
        vorbereiten: vorbereiten,
        uhr: uhr,
        ueberschreiben: [benachrichtigungsdienstProvider.overrideWithValue(dienst)],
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
}
