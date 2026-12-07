import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:finanzplanung/app/aktualisierungsdienst.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/app.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart';
import 'package:finanzplanung/app/datenbankstart.dart';
import 'package:finanzplanung/app/datendateien.dart';
import 'package:finanzplanung/app/sicherung.dart';
import 'package:finanzplanung/app/sicherungslauf.dart';
import 'package:finanzplanung/app/speicherort.dart';
import 'package:finanzplanung/app/system.dart';
import 'package:finanzplanung/app/updatepruefung.dart';
import 'package:finanzplanung/app/version.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/db/umstellungsbericht.dart';
import 'package:finanzplanung/data/seed/parameterlieferungen.dart';
import 'package:finanzplanung/domain/aktualisierung/aktualisierung.dart';
import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/einstellungen/parameteruebersicht_dialog.dart';
import 'package:finanzplanung/ui/einstellungen/sicherungen_dialog.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/shell/startkarte.dart';
import 'package:finanzplanung/ui/shell/startpruefung.dart';
import 'package:finanzplanung/ui/shell/umstellung_dialog.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/aktualisierung_test.dart' show githubAntwort;
import 'test_app.dart';

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Fängt ab, was die App in die Zwischenablage legt; die Rückgabe nennt den
/// Text, der zuletzt dort gelandet ist.
String? Function() _zwischenablage(WidgetTester tester) {
  String? text;
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (aufruf) async {
      if (aufruf.method == 'Clipboard.setData') {
        text = (aufruf.arguments as Map)['text'] as String;
      }
      return null;
    },
  );
  addTearDown(() => tester.binding.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, null));
  return () => text;
}

const _ordner = r'D:\Finanzdaten';
const _kopie = 'finanzplanung-vor-update-schema14-2026-12-03.sqlite';
const _datei = '$_ordner\\finanzplanung.sqlite';

/// Der Datenordner, wie ihn der Start nach einem Fehler vorfindet.
Speicherort _ort({int? stand = 14, bool fehlt = false}) => Speicherort(
      ordner: _ordner,
      quelle: Speicherortquelle.gewaehlt,
      stand: stand,
      fehlt: fehlt,
    );

Umstellungsbericht _bericht({
  String? kopie = _kopie,
  String? ohneKopie,
  bool verglichen = true,
  bool dateiInOrdnung = true,
  List<String> abweichungen = const [],
}) =>
    Umstellungsbericht(
      von: 14,
      nach: AppDatenbank.schema,
      kopie: kopie,
      ohneKopie: ohneKopie,
      pruefung: Pruefergebnis(
        dateiInOrdnung: dateiInOrdnung,
        verglichen: verglichen,
        abweichungen: abweichungen,
      ),
    );

/// Der Start endet mit dem, was [ergebnis] liefert oder wirft.
Override _start(Startergebnis Function() ergebnis) =>
    datenbankstartProvider.overrideWith((ref) async => ergebnis());

/// Die Texte der Hinweisbänder der Art [typ], von oben nach unten.
List<String> _baender(WidgetTester tester, StatusTyp typ) => [
      for (final band in tester.widgetList<Hinweisband>(find.byType(Hinweisband)))
        if (band.typ == typ) band.text,
    ];

void main() {
  group('Start scheitert', () {
    const erneut = 'Erneut versuchen';

    testWidgets('an der Umstellung: Der Bildschirm nennt Kopie und Meldung', (tester) async {
      const meldung = 'SqliteException(1): no such column: preis_alt, SQL logic error (code 1)';
      final geoeffnet = <String>[];
      final zwischenablage = _zwischenablage(tester);

      await starteApp(tester, ueberschreiben: [
        _start(() => throw Startfehler(
              ursache: meldung,
              ort: _ort(),
              umstellung: const Umstellungsbericht(von: 14, nach: 15, kopie: _kopie),
            )),
        ordnerOeffnenProvider.overrideWithValue((ordner) async => geoeffnet.add(ordner)),
      ]);

      expect(find.text('Die Datenbank ließ sich nicht umstellen'), findsOneWidget);
      expect(
        find.text('Diese Version braucht einen neuen Aufbau der Datenbank. Die Umstellung ist '
            'abgebrochen und wurde zurückgenommen – die Datenbank ist, wie sie vorher war.'),
        findsOneWidget,
      );
      expect(find.text('Kopie vor dem Update'), findsOneWidget);
      expect(find.text('$_ordner\\$_kopie'), findsOneWidget);
      expect(find.text('Meldung'), findsOneWidget);
      expect(find.text(meldung), findsOneWidget);
      expect(
        find.text('Die vorige Version der App öffnet die Datenbank weiterhin. Hilft ein '
            'erneuter Versuch nicht, melde den Fehler bitte mit dieser Meldung.'),
        findsOneWidget,
      );
      expect(find.byType(Hinweisband), findsNothing);
      expect(find.text('Dashboard'), findsNothing);
      expect(find.byType(AppShell), findsNothing);

      expect(find.widgetWithText(FilledButton, erneut), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Meldung kopieren'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Ordner öffnen'), findsOneWidget);
      expect(find.text('Sicherung wiederherstellen …'), findsNothing);

      await _tippe(tester, find.text('Ordner öffnen'));
      expect(geoeffnet, [_ordner]);

      await _tippe(tester, find.text('Meldung kopieren'));
      expect(
        zwischenablage(),
        '$appName $appVersion\nUmstellung der Datenbank von Stand 14 auf Stand 15\n$meldung',
      );
      expect(find.text('Die Meldung liegt in der Zwischenablage.'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('an der Umstellung ohne Kopie: Der Bildschirm sagt, warum es keine gibt',
        (tester) async {
      var grund = 'Die Kopie ließ sich nicht schreiben: FileSystemException: Zugriff verweigert';
      await starteApp(tester, ueberschreiben: [
        _start(() => throw Startfehler(
              ursache: 'gestört',
              ort: _ort(),
              umstellung: Umstellungsbericht(von: 14, nach: 15, ohneKopie: grund),
            )),
      ]);

      expect(find.text('Die Datenbank ließ sich nicht umstellen'), findsOneWidget);
      expect(find.text('Kopie vor dem Update'), findsNothing);
      expect(_baender(tester, StatusTyp.warnung), [
        'Vor der Umstellung ist keine Kopie entstanden. Die Kopie ließ sich nicht schreiben: '
            'FileSystemException: Zugriff verweigert. Deine Datenbank selbst ist unverändert.',
      ]);
      expect(find.text('gestört'), findsOneWidget);

      // Ein Grund, der schon ein ganzer Satz ist, bekommt keinen zweiten Punkt.
      grund = 'Von heute liegen schon 3 Kopien im Stand 14 vor.';
      await _tippe(tester, find.text(erneut));
      expect(_baender(tester, StatusTyp.warnung), [
        'Vor der Umstellung ist keine Kopie entstanden. Von heute liegen schon 3 Kopien im '
            'Stand 14 vor. Deine Datenbank selbst ist unverändert.',
      ]);
      await beendeApp(tester);
    });

    testWidgets('am Öffnen: Der Bildschirm nennt Datei und Meldung', (tester) async {
      const meldung = 'SqliteException(11): database disk image is malformed';
      final geoeffnet = <String>[];
      await starteApp(tester, ueberschreiben: [
        _start(() => throw Startfehler(ursache: meldung, ort: _ort(stand: 15))),
        ordnerOeffnenProvider.overrideWithValue((ordner) async => geoeffnet.add(ordner)),
      ]);

      expect(find.text('Die Datenbank ließ sich nicht öffnen'), findsOneWidget);
      expect(
        find.text('Beim Öffnen ist ein Fehler aufgetreten. An der Datei hat die App nichts '
            'verändert.'),
        findsOneWidget,
      );
      expect(find.text('Datenbank'), findsOneWidget);
      expect(find.text(_datei), findsOneWidget);
      expect(find.text('Meldung'), findsOneWidget);
      expect(find.text(meldung), findsOneWidget);
      expect(
        find.text('Hilft ein erneuter Versuch nicht, hol eine Sicherung zurück. Die jetzige '
            'Datei bleibt dabei unter anderem Namen liegen.'),
        findsOneWidget,
      );
      expect(find.text('Kopie vor dem Update'), findsNothing);
      expect(find.byType(Hinweisband), findsNothing);
      expect(find.text('Dashboard'), findsNothing);

      expect(find.widgetWithText(FilledButton, erneut), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Ordner öffnen'), findsOneWidget);
      expect(find.text('Meldung kopieren'), findsNothing);
      await _tippe(tester, find.text('Ordner öffnen'));
      expect(geoeffnet, [_ordner]);
      await beendeApp(tester);
    });

    testWidgets('nach der Umstellung: Der Bildschirm sagt, dass die Datei umgestellt ist',
        (tester) async {
      Umstellungsbericht umstellung = const Umstellungsbericht(von: 14, nach: 15, kopie: _kopie);
      final zwischenablage = _zwischenablage(tester);
      await starteApp(tester, ueberschreiben: [
        _start(() => throw Startfehler(
              ursache: 'FormatException: gestört',
              ort: _ort(stand: 15),
              umstellung: umstellung,
            )),
      ]);

      expect(find.text('Die Datenbank ließ sich nicht öffnen'), findsOneWidget);
      expect(
        find.text('Die Datenbank wurde auf den Stand dieser Version gebracht, danach ist das '
            'Öffnen gescheitert.'),
        findsOneWidget,
      );
      expect(find.text(_datei), findsOneWidget);
      expect(find.text('Kopie vor dem Update'), findsOneWidget);
      expect(find.text('$_ordner\\$_kopie'), findsOneWidget);
      expect(find.text('FormatException: gestört'), findsOneWidget);

      // Auch dieser Fehler gehört gemeldet – mit der Meldung zum Mitnehmen.
      expect(find.widgetWithText(FilledButton, erneut), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Ordner öffnen'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(OutlinedButton, 'Meldung kopieren'));
      expect(
        zwischenablage(),
        '$appName $appVersion\nUmstellung der Datenbank von Stand 14 auf Stand 15\n'
        'FormatException: gestört',
      );

      umstellung = const Umstellungsbericht(von: 14, nach: 15);
      await _tippe(tester, find.text(erneut));
      expect(find.text('Kopie vor dem Update'), findsNothing);
      expect(
        _baender(tester, StatusTyp.warnung),
        ['Vor der Umstellung ist keine Kopie entstanden.'],
      );
      await beendeApp(tester);
    });

    testWidgets('an etwas Unerwartetem: Auch das steht auf dem Bildschirm', (tester) async {
      await starteApp(tester, ueberschreiben: [_start(() => throw StateError('überraschend'))]);

      expect(find.text('Die Datenbank ließ sich nicht öffnen'), findsOneWidget);
      expect(find.text('$testDatenordner\\finanzplanung.sqlite'), findsOneWidget);
      expect(find.text('Bad state: überraschend'), findsOneWidget);
      expect(find.text('Dashboard'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('„Erneut versuchen“ öffnet die Datenbank noch einmal', (tester) async {
      var anlaeufe = 0;
      await starteApp(tester, ueberschreiben: [
        _start(() {
          anlaeufe++;
          if (anlaeufe < 3) throw Startfehler(ursache: 'Anlauf $anlaeufe', ort: _ort(stand: 15));
          return const Startergebnis();
        }),
      ]);
      // Von selbst versucht es die App kein zweites Mal.
      await tester.pump(const Duration(seconds: 5));
      expect(anlaeufe, 1);
      expect(find.text('Anlauf 1'), findsOneWidget);

      // Scheitert es wieder, steht der neue Fehler da.
      await _tippe(tester, find.text(erneut));
      expect(anlaeufe, 2);
      expect(find.text('Anlauf 2'), findsOneWidget);
      expect(find.text('Anlauf 1'), findsNothing);

      await _tippe(tester, find.text(erneut));
      expect(find.text('Die Datenbank ließ sich nicht öffnen'), findsNothing);
      expect(find.text('Dashboard'), findsWidgets);
      expect(find.byType(UmstellungDialog), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('nach einem Fehler bleibt der Inhalt weg, bis ein neuer Anlauf gelungen ist',
        (tester) async {
      // Erst ist die Datenbank offen, dann scheitert sie an einem neuen Ort –
      // etwa nach einem Wechsel des Datenordners.
      var anlaeufe = 0;
      final dritter = Completer<Startergebnis>();
      await starteApp(tester, ueberschreiben: [
        datenbankstartProvider.overrideWith((ref) async {
          anlaeufe++;
          if (anlaeufe == 1) return const Startergebnis();
          if (anlaeufe == 2) throw Startfehler(ursache: 'gestört', ort: _ort(stand: 15));
          return dritter.future;
        }),
      ]);
      expect(find.byType(AppShell), findsOneWidget);

      ProviderScope.containerOf(tester.element(find.byType(Startpruefung)))
          .invalidate(datenbankstartProvider);
      await tester.pump();
      // Solange die neue Datenbank öffnet, bleibt der Inhalt stehen.
      expect(find.byType(AppShell), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('Die Datenbank ließ sich nicht öffnen'), findsOneWidget);
      expect(find.byType(AppShell), findsNothing);

      // Der neue Anlauf läuft noch: Über einer Datenbank, die eben nicht zu
      // öffnen war, zeigt die App nichts.
      await tester.tap(find.text(erneut));
      await tester.pump();
      await tester.pump();
      expect(anlaeufe, 3);
      expect(find.text('Die Datenbank ließ sich nicht öffnen'), findsNothing);
      expect(find.byType(AppShell), findsNothing);
      expect(find.text('Dashboard'), findsNothing);

      dritter.complete(const Startergebnis());
      await tester.pumpAndSettle();
      expect(find.byType(AppShell), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('aus einer Datei, die sich nicht öffnen lässt, führen Sicherungen und andere '
        'Ordner', (tester) async {
      for (final quelle in Speicherortquelle.values) {
        await starteApp(tester, ueberschreiben: [
          _start(() => throw Startfehler(
                ursache: 'kaputt',
                ort: Speicherort(ordner: _ordner, quelle: quelle, stand: 15),
              )),
        ]);
        expect(find.text('Die Datenbank ließ sich nicht öffnen'), findsOneWidget);
        expect(find.widgetWithText(OutlinedButton, 'Sicherung wiederherstellen …'), findsOneWidget,
            reason: '$quelle');
        // Den Ordner wechseln lässt sich nur, wenn ihn keine Umgebungsvariable
        // vorgibt; zurück zum Standardordner nur aus einem gewählten.
        final fest = quelle == Speicherortquelle.umgebung;
        expect(find.widgetWithText(OutlinedButton, 'Anderen Ordner wählen …'),
            fest ? findsNothing : findsOneWidget,
            reason: '$quelle');
        expect(find.widgetWithText(TextButton, 'Standardordner verwenden'),
            quelle == Speicherortquelle.gewaehlt ? findsOneWidget : findsNothing,
            reason: '$quelle');
        expect(find.text(festVorgegeben), fest ? findsOneWidget : findsNothing, reason: '$quelle');
        await beendeApp(tester);
      }
    });

    testWidgets('„Sicherung wiederherstellen …“ zeigt nur die Liste – ohne Sichern und '
        'Einstellungen', (tester) async {
      final sicherung = TestSicherung(vorhanden: [
        Sicherung(
          pfad: '$_ordner\\finanzplanung-sicherung-2026-12-02-195500.sqlite',
          art: Dateiart.sicherung,
          zeitpunkt: DateTime(2026, 12, 2, 19, 55),
          groesse: 204800,
          stand: AppDatenbank.schema,
        ),
      ]);
      await starteApp(tester, sicherung: sicherung, ueberschreiben: [
        _start(() => throw Startfehler(ursache: 'kaputt', ort: _ort(stand: 15))),
      ]);
      await _tippe(tester, find.text('Sicherung wiederherstellen …'));

      expect(find.byType(SicherungenDialog), findsOneWidget);
      expect(find.text('Gestern, 19:55 Uhr'), findsOneWidget);
      expect(find.text('Aus Datei wiederherstellen …'), findsOneWidget);
      expect(find.text('Jetzt sichern'), findsNothing);
      expect(find.text('Aufheben'), findsNothing);
      expect(find.text('Ordner wählen …'), findsNothing);

      // Hier scheitert das Zurückholen; der Startbildschirm bleibt.
      await _tippe(tester, find.text('Wiederherstellen …'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Wiederherstellen'));
      expect(find.textContaining('Im Test wird nichts wiederhergestellt.'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      await _tippe(tester, find.text('Schließen'));
      expect(find.text('Die Datenbank ließ sich nicht öffnen'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('an einer neueren Datenbank oder einem leeren Ordner: der Bildschirm dazu',
        (tester) async {
      var ort = _ort(stand: AppDatenbank.schema + 1);
      await starteApp(tester, ueberschreiben: [
        _start(() => throw Startfehler(ursache: 'zu spät bemerkt', ort: ort)),
      ]);
      expect(find.text('Die Datenbank stammt aus einer neueren Version'), findsOneWidget);
      expect(find.text(_ordner), findsOneWidget);

      ort = _ort(stand: null, fehlt: true);
      final container = ProviderScope.containerOf(tester.element(find.byType(Startpruefung)));
      container.invalidate(datenbankstartProvider);
      await tester.pumpAndSettle();
      expect(find.text('Die Datenbank wurde nicht gefunden'), findsOneWidget);
      expect(find.text(_ordner), findsOneWidget);
      await beendeApp(tester);
    });
  });

  group('Wartebild', () {
    const titel = 'Die Datenbank wird auf den Stand dieser Version gebracht …';

    /// Zeigt die Startprüfung vor einer Datenbank im Stand [stand], solange
    /// [start] nicht fertig ist.
    Future<void> zeige(WidgetTester tester, int stand, Future<Startergebnis> start) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          speicherortProvider.overrideWith((ref) async => _ort(stand: stand)),
          datenbankstartProvider.overrideWith((ref) => start),
        ],
        child: MaterialApp(
          theme: appThema(),
          home: const Startpruefung(meldungen: [], child: Text('Inhalt')),
        ),
      ));
      await tester.pump();
    }

    testWidgets('während der Umstellung steht da, was geschieht', (tester) async {
      final start = Completer<Startergebnis>();
      await zeige(tester, AppDatenbank.schema - 1, start.future);

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text(titel), findsOneWidget);
      expect(
        find.text('Vorher legt die App eine Kopie an, danach prüft sie das Ergebnis. Bitte '
            'lass das Fenster so lange offen.'),
        findsOneWidget,
      );
      expect(find.text('Inhalt'), findsNothing);

      start.complete(const Startergebnis());
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text(titel), findsNothing);
      expect(find.text('Inhalt'), findsOneWidget);
    });

    testWidgets('ohne Umstellung bleibt die Fläche für den Augenblick leer', (tester) async {
      final start = Completer<Startergebnis>();
      await zeige(tester, AppDatenbank.schema, start.future);

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(Text), findsNothing);
      // Nichts bewegt sich: Auch ein hängendes Öffnen hält keinen Test auf.
      await tester.pumpAndSettle();

      start.complete(const Startergebnis());
      await tester.pumpAndSettle();
      expect(find.text('Inhalt'), findsOneWidget);
    });
  });

  group('Dialog nach der Umstellung', () {
    const titel = 'Die Datenbank wurde umgestellt';
    const anfang = 'Version $appVersion braucht einen neuen Aufbau der Datenbank.';

    Future<AppDatenbank> starte(
      WidgetTester tester,
      Umstellungsbericht bericht, {
      List<Override> weitere = const [],
    }) =>
        starteApp(
          tester,
          vorbereiten: (db) => db.merkeUmstellungsbericht(bericht),
          ueberschreiben: [
            _start(() => Startergebnis(ordner: _ordner, bericht: bericht)),
            ...weitere,
          ],
        );

    testWidgets('die App meldet einmal, wo die Kopie liegt', (tester) async {
      final geoeffnet = <String>[];
      final db = await starte(tester, _bericht(), weitere: [
        ordnerOeffnenProvider.overrideWithValue((ordner) async => geoeffnet.add(ordner)),
      ]);

      expect(find.byType(UmstellungDialog), findsOneWidget);
      expect(find.text(titel), findsOneWidget);
      expect(find.text('$anfang Deine Daten wurden übernommen und geprüft.'), findsOneWidget);
      expect(find.text('Kopie vom Stand davor'), findsOneWidget);
      expect(find.text('$_ordner\\$_kopie'), findsOneWidget);
      expect(
        find.text('Du findest sie auch unter Einstellungen › Sicherungen. Von diesen Kopien '
            'bleiben die letzten drei.'),
        findsOneWidget,
      );
      expect(find.byType(Hinweisband), findsNothing);
      // Der Inhalt der App steht schon darunter.
      expect(find.byType(AppShell), findsOneWidget);
      final flaeche = find.descendant(
        of: find.byType(UmstellungDialog),
        matching: find.byType(Material),
      );
      expect(tester.getSize(flaeche.first).width, 480);

      // Er schließt nur über „OK“ – nicht neben dem Dialog, nicht mit Esc und
      // nicht über „Zurück“.
      await tester.tapAt(const Offset(8, 8));
      await tester.pumpAndSettle();
      expect(find.byType(UmstellungDialog), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(UmstellungDialog), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(UmstellungDialog), findsOneWidget);

      await _tippe(tester, find.widgetWithText(TextButton, 'Ordner öffnen'));
      expect(geoeffnet, [_ordner]);
      expect(find.byType(UmstellungDialog), findsOneWidget);
      // Solange er offen ist, steht der Bericht noch in der Datenbank.
      expect(await tester.runAsync(db.umstellungsbericht), isNotNull);

      await _tippe(tester, find.widgetWithText(FilledButton, 'OK'));
      expect(find.byType(UmstellungDialog), findsNothing);
      expect(find.text('Dashboard'), findsWidgets);
      expect(await tester.runAsync(db.umstellungsbericht), isNull);
      expect(
        await tester.runAsync(() => db.einstellung(Einstellung.umstellungsbericht)),
        isEmpty,
      );
      await beendeApp(tester);
    });

    testWidgets('ohne Kopie sagt der Dialog es', (tester) async {
      const grund = 'Die Kopie ließ sich nicht schreiben: FileSystemException: Zugriff verweigert';
      await starte(tester, _bericht(kopie: null, ohneKopie: grund, verglichen: false));

      expect(find.text(titel), findsOneWidget);
      expect(find.text(anfang), findsOneWidget);
      expect(_baender(tester, StatusTyp.warnung), [
        'Eine Kopie vom Stand davor ließ sich nicht anlegen. Die Umstellung selbst ist gelungen.',
      ]);
      expect(
        find.text('Lege am besten gleich eine Sicherung an und prüfe, ob im Datenordner genug '
            'Platz frei ist.'),
        findsOneWidget,
      );
      expect(find.text('Grund: $grund'), findsOneWidget);
      expect(find.text('Kopie vom Stand davor'), findsNothing);
      // Statt „Ordner öffnen“ führt der Weg zu den Sicherungen.
      expect(find.text('Ordner öffnen'), findsNothing);
      await _tippe(tester, find.widgetWithText(TextButton, 'Sicherungen …'));
      expect(find.byType(SicherungenDialog), findsOneWidget);
      expect(find.text('Jetzt sichern'), findsOneWidget);
      await _tippe(tester, find.text('Schließen'));
      expect(find.byType(UmstellungDialog), findsOneWidget);
      await _tippe(tester, find.text('OK'));
      expect(find.byType(UmstellungDialog), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('bei Abweichungen nennt der Dialog sie', (tester) async {
      await starte(
        tester,
        _bericht(abweichungen: ['Zahlungen: 212 Einträge statt 214', 'Termine: Tabelle fehlt']),
      );

      expect(
        find.text('$anfang Beim Vergleich mit dem Stand davor ist etwas aufgefallen:'),
        findsOneWidget,
      );
      expect(
        _baender(tester, StatusTyp.warnung),
        ['Zahlungen: 212 Einträge statt 214', 'Termine: Tabelle fehlt'],
      );
      expect(find.text('Kopie vom Stand davor'), findsOneWidget);
      expect(find.text('$_ordner\\$_kopie'), findsOneWidget);
      expect(
        find.text('Sieh nach, ob dir etwas fehlt. Wenn ja, hol den Stand davor über '
            '„Sicherungen“ zurück und melde den Fehler.'),
        findsOneWidget,
      );
      expect(find.widgetWithText(TextButton, 'Sicherungen …'), findsOneWidget);
      // Gewarnt wird, gesperrt nicht: Nach „OK“ steht die App offen.
      await _tippe(tester, find.text('OK'));
      expect(find.text('Dashboard'), findsWidgets);
      await beendeApp(tester);
    });

    testWidgets('ein Schaden an der Datei steht auch ohne Kopie da', (tester) async {
      await starte(
        tester,
        _bericht(kopie: null, verglichen: false, dateiInOrdnung: false),
      );

      expect(
        find.text('$anfang Bei der Prüfung danach ist etwas aufgefallen:'),
        findsOneWidget,
      );
      expect(_baender(tester, StatusTyp.warnung), [
        'Die Datei der Datenbank ist beschädigt.',
        'Eine Kopie vom Stand davor ließ sich nicht anlegen.',
      ]);
      expect(find.text('Sieh nach, ob dir etwas fehlt, und melde den Fehler.'), findsOneWidget);
      await _tippe(tester, find.text('OK'));
      await beendeApp(tester);
    });

    testWidgets('ließ sich die Kopie nicht lesen, sagt der Dialog, was ungeprüft blieb',
        (tester) async {
      await starte(tester, _bericht(verglichen: false));

      expect(find.text('$anfang Deine Daten wurden übernommen.'), findsOneWidget);
      expect(find.text('$_ordner\\$_kopie'), findsOneWidget);
      expect(_baender(tester, StatusTyp.warnung), [
        'Die Datei ist in Ordnung. Die Kopie ließ sich nicht lesen – die Zahl der Einträge '
            'wurde nicht verglichen.',
      ]);
      await _tippe(tester, find.text('OK'));
      await beendeApp(tester);
    });

    testWidgets('der Bericht aus der Datenbank wird geprüft und genau einmal gemeldet',
        (tester) async {
      // So liegt er nach der Umstellung in der Datei: noch ohne Prüfung.
      const offen = Umstellungsbericht(von: 14, nach: AppDatenbank.schema, kopie: _kopie);
      final db = await starteApp(tester, vorbereiten: (db) => db.merkeUmstellungsbericht(offen));

      expect(find.byType(UmstellungDialog), findsOneWidget);
      final gemerkt = (await tester.runAsync(db.umstellungsbericht))!;
      expect(gemerkt.pruefung!.dateiInOrdnung, isTrue);
      // Im Arbeitsspeicher gibt es keinen Ordner und damit keine Kopie.
      expect(gemerkt.pruefung!.verglichen, isFalse);
      expect(find.text('Ordner öffnen'), findsNothing);

      await _tippe(tester, find.text('OK'));
      expect(await tester.runAsync(db.umstellungsbericht), isNull);

      // Öffnet die App die Datenbank in derselben Sitzung noch einmal, bleibt
      // der Dialog aus.
      ProviderScope.containerOf(tester.element(find.byType(AppShell)))
          .invalidate(datenbankstartProvider);
      await tester.pumpAndSettle();
      expect(find.byType(UmstellungDialog), findsNothing);
      expect(find.text('Dashboard'), findsWidgets);
      await beendeApp(tester);
    });

    testWidgets('ohne Umstellung erscheint kein Dialog', (tester) async {
      await starteApp(tester);
      expect(find.byType(UmstellungDialog), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      final container = ProviderScope.containerOf(tester.element(find.byType(AppShell)));
      expect(container.read(startmeldungenProvider), isFalse);
      await beendeApp(tester);
    });
  });

  group('Start mit einer älteren Datenbank', () {
    testWidgets('die App stellt die Datei um, nennt die Kopie und meldet es nur einmal',
        (tester) async {
      // Ohne Ersatz für den Start: eine Datei im Stand 14, wie ein Update sie
      // vorfindet.
      final ordner = Directory.systemTemp.createTempSync('finanzplanung_startpruefung');
      final datei = File('test/fixtures/schema/finanzplanung-v14.sqlite')
          .copySync('${ordner.path}${Platform.pathSeparator}$datenbankdatei');
      final geoeffnet = <AppDatenbank>[];
      addTearDown(() async {
        for (final db in geoeffnet) {
          await tester.runAsync(db.close);
        }
        ordner.deleteSync(recursive: true);
      });
      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      Future<void> starte() async {
        await tester.pumpWidget(ProviderScope(
          key: UniqueKey(),
          overrides: [
            datenbankProvider.overrideWith((ref) {
              final db = AppDatenbank(NativeDatabase(datei));
              geoeffnet.add(db);
              ref.onDispose(db.close);
              return db;
            }),
            speicherortdienstProvider.overrideWithValue(
              Speicherortdienst(standardordner: () async => ordner.path, umgebung: const {}),
            ),
            stichtagProvider.overrideWithValue(testStichtag),
            uhrProvider.overrideWithValue(() => testUhrzeit),
            aktualisierungsdienstProvider.overrideWithValue(TestAktualisierung()),
            updateablageProvider.overrideWithValue(
              Speicherablage(const Updatemerker(automatisch: false)),
            ),
            // Hier liegt die Datenbank in einer Datei – gesichert wird sie
            // im Test trotzdem nicht.
            sicherungsdienstProvider.overrideWithValue(TestSicherung()),
          ],
          child: const FinanzplanungApp(),
        ));
        await tester.pumpAndSettle();
      }

      await starte();
      expect(find.byType(UmstellungDialog), findsOneWidget);
      expect(
        find.text('Version $appVersion braucht einen neuen Aufbau der Datenbank. Deine Daten '
            'wurden übernommen und geprüft.'),
        findsOneWidget,
      );
      expect(find.byType(Hinweisband), findsNothing);
      // Der Dialog nennt die Kopie, die wirklich im Datenordner liegt.
      final kopien = [
        for (final eintrag in ordner.listSync())
          if (eintrag.path.contains('-vor-update-schema14-')) eintrag.path,
      ];
      expect(kopien, hasLength(1));
      expect(find.text(kopien.single), findsOneWidget);
      expect(AppDatenbank.standImKopf(kopien.single), 14);
      expect(AppDatenbank.standImKopf(datei.path), AppDatenbank.schema);

      await _tippe(tester, find.widgetWithText(FilledButton, 'OK'));
      expect(find.byType(UmstellungDialog), findsNothing);
      // Danach, als letzte Meldung, die Werte der neuen Lieferung.
      expect(find.text('Werte $neuestesParameterjahr eingetragen'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'OK'));
      expect(find.byType(ParameteruebersichtDialog), findsNothing);
      expect(find.byType(AppShell), findsOneWidget);
      expect(await tester.runAsync(geoeffnet.last.umstellungsbericht), isNull);
      expect(
        await tester.runAsync(
          () => geoeffnet.last.einstellung(Einstellung.parameterLieferungGemeldet),
        ),
        '${parameterlieferungen.last.nummer}',
      );
      await beendeApp(tester);

      // Beim nächsten Start ist nichts mehr zu melden; die Kopie bleibt liegen.
      await starte();
      expect(find.byType(UmstellungDialog), findsNothing);
      expect(find.byType(ParameteruebersichtDialog), findsNothing);
      expect(find.byType(AppShell), findsOneWidget);
      expect(File(kopien.single).existsSync(), isTrue);
      await beendeApp(tester);
    });
  });

  group('Reihenfolge nach dem Start', () {
    testWidgets('der Hinweis auf ein Update wartet, bis der Dialog geschlossen ist',
        (tester) async {
      const hinweis = 'Version 1.1.0 der App ist verfügbar.';
      final suche = TestAktualisierung(angebot: Veroeffentlichung.ausGithub(githubAntwort())!);
      await starteApp(
        tester,
        aktualisierung: suche,
        updateablage: Speicherablage(),
        ueberschreiben: [
          installierteVersionProvider.overrideWithValue(const Versionsnummer(1, 0, 0)),
          _start(() => Startergebnis(ordner: _ordner, bericht: _bericht())),
        ],
      );

      // Gesucht hat die App schon – gemeldet wird erst der Dialog.
      expect(suche.suchen, 1);
      expect(find.byType(UmstellungDialog), findsOneWidget);
      expect(find.text(hinweis), findsNothing);
      final container = ProviderScope.containerOf(tester.element(find.byType(AppShell)));
      expect(container.read(startmeldungenProvider), isTrue);

      await _tippe(tester, find.text('OK'));
      expect(container.read(startmeldungenProvider), isFalse);
      expect(find.text(hinweis), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('mehrere Meldungen kommen nacheinander, nie übereinander', (tester) async {
      final gezeigt = <String>[];
      Startmeldung meldung(String name) => (context, ref, start) {
            gezeigt.add(name);
            return showDialog<void>(
              context: context,
              builder: (context) => AlertDialog(
                title: Text(name),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Weiter'),
                  ),
                ],
              ),
            );
          };
      Future<void> stumm(BuildContext context, WidgetRef ref, Startergebnis start) async =>
          gezeigt.add('nichts zu melden');

      await tester.pumpWidget(ProviderScope(
        overrides: [
          speicherortProvider.overrideWith((ref) async => _ort(stand: AppDatenbank.schema)),
          _start(() => const Startergebnis()),
        ],
        child: MaterialApp(
          theme: appThema(),
          home: Startpruefung(
            meldungen: [meldung('Erste'), stumm, meldung('Zweite')],
            child: const Scaffold(body: Text('Inhalt')),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(tester.element(find.text('Inhalt')));

      expect(gezeigt, ['Erste']);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Inhalt'), findsOneWidget);
      expect(container.read(startmeldungenProvider), isTrue);

      await _tippe(tester, find.text('Weiter'));
      expect(gezeigt, ['Erste', 'nichts zu melden', 'Zweite']);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Zweite'), findsOneWidget);
      expect(container.read(startmeldungenProvider), isTrue);

      await _tippe(tester, find.text('Weiter'));
      expect(find.byType(AlertDialog), findsNothing);
      expect(container.read(startmeldungenProvider), isFalse);
    });
  });
}
