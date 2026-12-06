import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/datenbankstart.dart';
import 'package:finanzplanung/app/datendateien.dart';
import 'package:finanzplanung/app/sicherung.dart';
import 'package:finanzplanung/app/sicherungslauf.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/db/umstellungsbericht.dart';
import 'package:finanzplanung/ui/einstellungen/sicherungswaechter.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/shell/umstellung_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

/// Hier liegt die Datenbank für den Sicherungsdienst der Tests.
const _datei = '$testDatenordner\\finanzplanung.sqlite';

const _hinweis = Sicherungswaechter.schadenshinweis;

String _sicherung(String zeit) => 'finanzplanung-sicherung-$zeit.sqlite';

List<String> _namen(TestSicherung sicherung) => [for (final s in sicherung.vorhanden) s.name];

void main() {
  testWidgets('einige Sekunden nach dem ersten Bild entsteht die Sicherung des Tages',
      (tester) async {
    final sicherung = TestSicherung(datei: _datei);
    await starteApp(tester, sicherung: sicherung);

    // Der Start wartet darauf nicht.
    expect(find.byType(AppShell), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(sicherung.aufrufe, isEmpty);

    await tester.pump(Sicherungswaechter.wartezeit);
    await tester.pumpAndSettle();
    expect(
      sicherung.aufrufe,
      ['prüfe gründlich', 'sichere', 'räume $testDatenordner auf, 14 bleiben'],
    );
    expect(_namen(sicherung), [_sicherung('2026-12-03-080000')]);
    // Davon meldet die App nichts.
    expect(find.byType(SnackBar), findsNothing);
    final container = ProviderScope.containerOf(tester.element(find.byType(AppShell)));
    final stand = container.read(sicherungslaufProvider);
    expect(
      (stand.laeuft, stand.beschaedigt, stand.zweit, stand.fehler, stand.lauf),
      (false, false, Zweitkopie.keinOrdner, null, 1),
    );
    await beendeApp(tester);
  });

  testWidgets('bleibt die App über Nacht offen, sichert sie am neuen Tag wieder', (tester) async {
    var jetzt = testUhrzeit;
    final sicherung = TestSicherung(datei: _datei, uhr: () => jetzt);
    await starteApp(tester, sicherung: sicherung);
    await tester.pump(Sicherungswaechter.wartezeit);
    await tester.pumpAndSettle();
    expect(_namen(sicherung), [_sicherung('2026-12-03-080000')]);

    // Stunden später am selben Tag gibt es nichts zu tun.
    jetzt = DateTime(2026, 12, 3, 23, 30);
    await tester.pump(Sicherungswaechter.takt * 3);
    await tester.pumpAndSettle();
    expect(_namen(sicherung), hasLength(1));

    jetzt = DateTime(2026, 12, 4, 0, 30);
    await tester.pump(Sicherungswaechter.takt);
    await tester.pumpAndSettle();
    expect(
      _namen(sicherung),
      [_sicherung('2026-12-04-003000'), _sicherung('2026-12-03-080000')],
    );
    await beendeApp(tester);
  });

  testWidgets('ohne Datei gibt es nichts zu sichern', (tester) async {
    final sicherung = TestSicherung();
    await starteApp(tester, sicherung: sicherung);

    await tester.pump(Sicherungswaechter.wartezeit * 2);
    await tester.pumpAndSettle();

    expect(sicherung.aufrufe, isEmpty);
    expect(sicherung.vorhanden, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('hat die Prüfung nach einem Update etwas gefunden, sichert die App nicht von selbst',
      (tester) async {
    final sicherung = TestSicherung(datei: _datei);
    await starteApp(tester, sicherung: sicherung);
    ProviderScope.containerOf(tester.element(find.byType(AppShell)))
        .read(sitzungsbefundProvider)
        .gefunden = true;

    await tester.pump(Sicherungswaechter.wartezeit);
    await tester.pumpAndSettle();

    expect(sicherung.aufrufe, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('findet die Prüfung Schäden, entsteht keine Sicherung, und die App sagt es einmal',
      (tester) async {
    final alt = Sicherung(
      pfad: '$testDatenordner\\${_sicherung('2026-12-01-081200')}',
      art: Dateiart.sicherung,
      zeitpunkt: DateTime(2026, 12, 1, 8, 12),
      groesse: 409600,
      stand: AppDatenbank.schema,
    );
    final sicherung = TestSicherung(datei: _datei, vorhanden: [alt])..heil = false;
    await starteApp(tester, sicherung: sicherung);

    await tester.pump(Sicherungswaechter.wartezeit);
    await tester.pumpAndSettle();

    expect(find.text(_hinweis), findsOneWidget);
    // Die App nennt den Weg zu den Sicherungen.
    expect(find.widgetWithText(SnackBarAction, 'Sicherungen'), findsOneWidget);
    // Nichts Neues, und nichts ist weggeräumt.
    expect(sicherung.aufrufe, ['prüfe gründlich']);
    expect(_namen(sicherung), [alt.name]);

    // Der Hinweis verschwindet von selbst und kommt in dieser Sitzung nicht
    // wieder – auch wenn die nächste Prüfung dasselbe findet.
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.text(_hinweis), findsNothing);
    await tester.pump(Sicherungswaechter.takt);
    await tester.pumpAndSettle();
    expect(sicherung.aufrufe, ['prüfe gründlich', 'prüfe gründlich']);
    expect(_namen(sicherung), [alt.name]);
    expect(find.text(_hinweis), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('der Hinweis wartet, bis die Meldungen des Starts geschlossen sind',
      (tester) async {
    const bericht = Umstellungsbericht(
      von: 14,
      nach: AppDatenbank.schema,
      kopie: 'finanzplanung-vor-update-schema14-2026-12-03.sqlite',
      pruefung: Pruefergebnis(dateiInOrdnung: true, verglichen: true, abweichungen: []),
    );
    final sicherung = TestSicherung(datei: _datei)..heil = false;
    await starteApp(
      tester,
      sicherung: sicherung,
      vorbereiten: (db) => db.merkeUmstellungsbericht(bericht),
      ueberschreiben: [
        datenbankstartProvider.overrideWith(
          (ref) async => const Startergebnis(ordner: testDatenordner, bericht: bericht),
        ),
      ],
    );
    expect(find.byType(UmstellungDialog), findsOneWidget);

    await tester.pump(Sicherungswaechter.wartezeit);
    await tester.pumpAndSettle();
    // Geprüft hat die App schon – gemeldet wird erst der Dialog.
    expect(sicherung.aufrufe, ['prüfe gründlich']);
    expect(find.text(_hinweis), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, 'OK'));
    await tester.pumpAndSettle();
    expect(find.byType(UmstellungDialog), findsNothing);
    expect(find.text(_hinweis), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('mit einem Weg zu den Sicherungen bekommt der Hinweis die Aktion dazu',
      (tester) async {
    final db = AppDatenbank(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.runAsync(() => db.customSelect('SELECT 1').get());
    final sicherung = TestSicherung(datei: _datei)..heil = false;
    final geoeffnet = <BuildContext>[];

    await tester.pumpWidget(ProviderScope(
      overrides: [
        datenbankProvider.overrideWithValue(db),
        datenbankstartProvider.overrideWith((ref) async => const Startergebnis()),
        sicherungsdienstProvider.overrideWithValue(sicherung),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Sicherungswaechter(sicherungenOeffnen: geoeffnet.add, child: const Text('Inhalt')),
        ),
      ),
    ));
    await tester.pump(Sicherungswaechter.wartezeit);
    await tester.pumpAndSettle();

    expect(find.text(_hinweis), findsOneWidget);
    await tester.tap(find.widgetWithText(SnackBarAction, 'Sicherungen'));
    await tester.pumpAndSettle();
    expect(geoeffnet, hasLength(1));

    await beendeApp(tester);
  });

  testWidgets('mit der Uhr der App: nach Mitternacht sichert der nächste Takt den neuen Stichtag',
      (tester) async {
    var jetzt = DateTime(2026, 12, 3, 23, 30);
    // Der Dienst hat keine eigene Uhr – er geht nach der der App.
    final sicherung = TestSicherung(datei: _datei);
    await starteApp(tester, uhr: () => jetzt, sicherung: sicherung);
    final container = ProviderScope.containerOf(tester.element(find.byType(AppShell)));
    await tester.pump(Sicherungswaechter.wartezeit);
    await tester.pumpAndSettle();
    expect(_namen(sicherung), [_sicherung('2026-12-03-233000')]);
    expect(container.read(stichtagProvider), DateTime.utc(2026, 12, 3));

    jetzt = DateTime(2026, 12, 4, 0, 30);
    await tester.pump(Sicherungswaechter.takt);
    await tester.pumpAndSettle();
    // Stichtag, Sicherung und Datenordner sehen denselben neuen Tag.
    expect(container.read(stichtagProvider), DateTime.utc(2026, 12, 4));
    expect(sicherung.heuteGesichert(sicherung.vorhanden), isTrue);
    expect(
      _namen(sicherung),
      [_sicherung('2026-12-04-003000'), _sicherung('2026-12-03-233000')],
    );
    expect(
      container.read(speicherortdienstProvider).ersetztName(testDatenordner),
      'finanzplanung-ersetzt-2026-12-04.sqlite',
    );
    await beendeApp(tester);
  });
}
