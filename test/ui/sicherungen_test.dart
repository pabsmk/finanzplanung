import 'package:finanzplanung/app/datendateien.dart';
import 'package:finanzplanung/app/sicherung.dart';
import 'package:finanzplanung/app/sicherungslauf.dart';
import 'package:finanzplanung/app/speicherort.dart';
import 'package:finanzplanung/app/version.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/einstellungen/ordnerwahl.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/einstellungen/sicherungen_dialog.dart';
import 'package:finanzplanung/ui/einstellungen/sicherungswaechter.dart';
import 'package:finanzplanung/ui/shell/modul.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'dashboard_hilfen.dart';
import 'mappe_daten.dart';
import 'test_app.dart';

const _erklaerungenFehlen = 'Eingetragene Abgaben, Fristen und Bescheide deiner '
    'Steuererklärungen, die je Steuerjahr festgehaltenen Angaben zu Haushalt und Personen und '
    'das Festhalten der § 35a-Beträge sind nicht mehr da. Auch Vorauszahlungen, bewilligte '
    'Leistungen, die Verknüpfung von Belegen mit Zahlungen und Buchungen und die Angabe, ob '
    'jemand Kinder hat oder hatte, fehlen dann. Prüfe danach im Modul Steuer, ob die Angabe zu '
    'gemeinsamer oder eigener Erklärung noch stimmt.';

const _wohnungenFehlen = 'Weitere Wohnungen und Abrechnungen, Beträge laut Abrechnung, der '
    'Stand deiner Prüfung und abgeschlossene Zähler sind nicht mehr da.';

const _vorErklaerungen = 'Die Sicherung stammt aus einer Version vor 1.9.0. Nach dem '
    'Wiederherstellen stellt die App sie auf den heutigen Stand um. $_erklaerungenFehlen Ein '
    'Haken am Termin „Steuererklärung“ aus der Zeit davor gilt weiter als abgegeben.';

/// Hier liegt die Datenbank für den Sicherungsdienst der Tests.
const _datei = '$testDatenordner\\finanzplanung.sqlite';

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Sicherung _sicherung(
  String name,
  Dateiart art,
  DateTime zeitpunkt, {
  int groesse = 225280,
  int? stand = AppDatenbank.schema,
}) =>
    Sicherung(
      pfad: '$testDatenordner\\$name',
      art: art,
      zeitpunkt: zeitpunkt,
      groesse: groesse,
      stand: stand,
    );

/// Von heute früh, von gestern und eine Kopie vor einem Update.
List<Sicherung> _drei() => [
      _sicherung(
        'finanzplanung-sicherung-2026-12-03-071200.sqlite',
        Dateiart.sicherung,
        DateTime(2026, 12, 3, 7, 12),
      ),
      _sicherung(
        'finanzplanung-sicherung-2026-12-02-195500.sqlite',
        Dateiart.sicherung,
        DateTime(2026, 12, 2, 19, 55),
        groesse: 204800,
      ),
      _sicherung(
        'finanzplanung-vor-update-schema14-2026-11-30.sqlite',
        Dateiart.vorUpdate,
        DateTime(2026, 11, 30),
        groesse: 184320,
        stand: 14,
      ),
    ];

Future<void> _oeffneUeberEinstellungen(WidgetTester tester) async {
  await _tippe(tester, find.text('Einstellungen'));
  await _tippe(tester, find.text('Sicherungen'));
}

Finder _wiederherstellen() => find.widgetWithText(TextButton, 'Wiederherstellen …');

bool _bereit<T extends ButtonStyleButton>(WidgetTester tester, String text) =>
    tester.widget<T>(find.widgetWithText(T, text)).onPressed != null;

Iterable<Hinweisband> _baender(WidgetTester tester) =>
    tester.widgetList<Hinweisband>(find.byType(Hinweisband));

/// Ein Sicherungslauf, dem das Zurückholen gelingt.
class _Gelingt extends Sicherungslauf {
  _Gelingt(this.vorher);

  final Sicherung? vorher;
  final geholt = <String>[];

  @override
  Future<Sicherung?> stelleWiederHer(Sicherung s) async {
    geholt.add(s.name);
    return vorher;
  }
}

void main() {
  testWidgets('die Einstellungen nennen die letzte Sicherung; der Dialog listet alle auf',
      (tester) async {
    await starteApp(tester, sicherung: TestSicherung(vorhanden: _drei()));
    expect(tester.widget<Seitenleiste>(find.byType(Seitenleiste)).hinweise,
        isNot(contains(Modul.einstellungen)));
    await _tippe(tester, find.text('Einstellungen'));
    expect(find.text('Letzte Sicherung: heute, 07:12 Uhr'), findsOneWidget);
    expect(find.text('Nur Datenordner'), findsOneWidget);

    await _tippe(tester, find.text('Sicherungen'));
    expect(find.byType(SicherungenDialog), findsOneWidget);
    expect(find.text('Heute, 07:12 Uhr'), findsOneWidget);
    expect(find.text('Sicherung · 220 KB'), findsOneWidget);
    expect(find.text('Gestern, 19:55 Uhr'), findsOneWidget);
    expect(find.text('Sicherung · 200 KB'), findsOneWidget);
    // Eine Kopie vor einem Update trägt nur den Tag – und ihren älteren Stand.
    expect(find.text('30.11.2026'), findsOneWidget);
    expect(find.text('Vor Update · Stand 14 · 180 KB'), findsOneWidget);
    expect(_wiederherstellen(), findsNWidgets(3));
    expect(find.text('3 Kopien, zusammen 600 KB – die neuesten zuerst'), findsOneWidget);
    expect(find.text('Jetzt sichern'), findsOneWidget);
    expect(find.text('Aufheben'), findsOneWidget);
    expect(find.text('Noch keiner gewählt'), findsOneWidget);

    await _tippe(tester, find.text('Schließen'));
    expect(find.byType(SicherungenDialog), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('der Stand zum Jahresende steht wie ein Jahresarchiv in der Liste und lässt sich '
      'zurückholen', (tester) async {
    final jahresende = _sicherung(
      'finanzplanung-jahresende-2025.sqlite',
      Dateiart.jahresende,
      DateTime(2025, 12, 31),
      groesse: 234496,
    );
    final sicherung = TestSicherung(datei: _datei, vorhanden: [..._drei(), jahresende]);
    await starteApp(tester, sicherung: sicherung);
    await _oeffneUeberEinstellungen(tester);

    expect(
      find.text('Die App sichert deine Daten täglich beim ersten Start und hebt die letzten 14 '
          'Sicherungen auf. Beim ersten Start im neuen Jahr legt sie zusätzlich den Stand zum '
          'Jahresende ab. Hier sicherst du von Hand, legst einen zweiten Ordner fest und holst '
          'einen früheren Stand zurück.'),
      findsOneWidget,
    );
    expect(
      find.text('Ältere löscht die App. Jahresarchive und Stände zum Jahresende bleiben liegen, '
          'von den Kopien vor Updates die letzten drei.'),
      findsOneWidget,
    );
    expect(find.text('31.12.2025'), findsOneWidget);
    expect(find.text('Jahresende 2025 · 229 KB'), findsOneWidget);
    expect(_wiederherstellen(), findsNWidgets(4));
    expect(find.text('4 Kopien, zusammen 829 KB – die neuesten zuerst'), findsOneWidget);

    await _tippe(tester, _wiederherstellen().at(3));
    expect(find.text('Sicherung wiederherstellen?'), findsOneWidget);
    expect(find.text('Jahresende 2025 · 229 KB'), findsNWidgets(2));
    expect(
      find.text('Alles, was du seit dem Jahresende 2025 eingetragen hast, steht danach nicht mehr '
          'in der App.'),
      findsOneWidget,
    );
    expect(_bereit<FilledButton>(tester, 'Wiederherstellen'), isTrue);
    await _tippe(tester, find.widgetWithText(FilledButton, 'Wiederherstellen'));
    expect(sicherung.aufrufe, contains('stelle ${jahresende.name} wieder her'));
    await _tippe(tester, find.text('Abbrechen'));
    await beendeApp(tester);
  });

  testWidgets('ohne Sicherung sagt die Liste es, und „Jetzt sichern“ legt eine an',
      (tester) async {
    final sicherung = TestSicherung(datei: _datei);
    await starteApp(tester, sicherung: sicherung);
    await _tippe(tester, find.text('Einstellungen'));
    expect(find.text('Noch keine Sicherung'), findsOneWidget);
    await _tippe(tester, find.text('Sicherungen'));
    expect(find.text('Noch keine Sicherung vorhanden.'), findsOneWidget);

    await _tippe(tester, find.text('Jetzt sichern'));
    expect(sicherung.aufrufe, contains('sichere'));
    expect(find.text('Gesichert um 08:00 Uhr.'), findsOneWidget);
    expect(find.text('Heute, 08:00 Uhr'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ohne Datei gibt es nichts zu sichern – das sagt der Dialog in Rot', (tester) async {
    await starteApp(tester);
    await _oeffneUeberEinstellungen(tester);
    await _tippe(tester, find.text('Jetzt sichern'));
    final text = tester.widget<Text>(
      find.text('Die Datenbank liegt nicht in einer Datei – es gibt nichts zu sichern.'),
    );
    expect(text.style?.color, isNot(isNull));
    await beendeApp(tester);
  });

  testWidgets('ein zweiter Ordner lässt sich wählen und wieder abwählen – nicht der Datenordner',
      (tester) async {
    var gewaehlt = testDatenordner;
    final db = await starteApp(tester, ueberschreiben: [
      sicherungsordnerwahlProvider.overrideWithValue(() async => gewaehlt),
    ]);
    await _oeffneUeberEinstellungen(tester);
    expect(find.text('Nicht mehr verwenden'), findsNothing);

    await _tippe(tester, find.text('Ordner wählen …'));
    expect(find.text(Sicherungsdienst.istDatenordner), findsOneWidget);
    expect(find.text('Noch keiner gewählt'), findsOneWidget);

    gewaehlt = r'E:\Sicherung';
    await _tippe(tester, find.text('Ordner wählen …'));
    expect(find.text(Sicherungsdienst.istDatenordner), findsNothing);
    expect(find.text(r'E:\Sicherung'), findsOneWidget);
    expect(find.text('Zweiter Ordner · zuletzt gesichert noch nie'), findsOneWidget);
    expect(find.text('Im zweiten Ordner liegt noch keine Sicherung.'), findsOneWidget);
    expect(await tester.runAsync(() => db.einstellung(Einstellung.sicherungZweitordner)),
        r'E:\Sicherung');

    await _tippe(tester, find.text('Nicht mehr verwenden'));
    expect(find.text('Noch keiner gewählt'), findsOneWidget);
    expect(await tester.runAsync(() => db.einstellung(Einstellung.sicherungZweitordner)), '');
    await beendeApp(tester);
  });

  testWidgets('ein veralteter zweiter Ordner zeigt sein Alter', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await db.setzeEinstellung(Einstellung.sicherungZweitordner, r'E:\Sicherung');
      await db.setzeEinstellung(Einstellung.sicherungZweitordnerZuletzt, '2026-11-18T08:00:00');
    });
    // Die Seitenleiste markiert die Einstellungen.
    expect(tester.widget<Seitenleiste>(find.byType(Seitenleiste)).hinweise,
        contains(Modul.einstellungen));
    await _tippe(tester, find.text('Einstellungen'));
    expect(find.text('Zweiter Ordner veraltet'), findsOneWidget);
    await _tippe(tester, find.text('Sicherungen'));
    expect(find.text('Zweiter Ordner · zuletzt gesichert am 18.11.2026'), findsOneWidget);
    expect(
      find.textContaining('Die letzte Sicherung im zweiten Ordner ist 15 Tage alt.'),
      findsOneWidget,
    );
    await beendeApp(tester);
  });

  testWidgets('„Aufheben“ legt fest, wie viele Sicherungen bleiben', (tester) async {
    final db = await starteApp(tester);
    await _oeffneUeberEinstellungen(tester);
    expect(find.text('14 Sicherungen'), findsOneWidget);

    await _tippe(tester, find.text('14 Sicherungen'));
    await _tippe(tester, find.text('30 Sicherungen').last);
    expect(await tester.runAsync(() => db.einstellung(Einstellung.sicherungenAnzahl)), '30');
    expect(find.text('30 Sicherungen'), findsOneWidget);
    expect(find.textContaining('hebt die letzten 30 Sicherungen auf'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('scheitert die tägliche Sicherung, sagt es der Dialog – bis eine gelingt',
      (tester) async {
    const meldung = 'Die Sicherung ließ sich nicht anlegen. (Kein Platz)';
    // Von heute liegt noch keine – sonst gäbe es nichts zu tun.
    final sicherung = TestSicherung(datei: _datei, vorhanden: _drei().skip(1).toList())
      ..fehler = const Sicherungsfehler(meldung);
    await starteApp(tester, sicherung: sicherung);
    await tester.pump(Sicherungswaechter.wartezeit);
    await tester.pumpAndSettle();
    expect(sicherung.aufrufe, contains('sichere'));

    await _oeffneUeberEinstellungen(tester);
    expect(tester.widget<Text>(find.text(meldung)).style?.color, AppFarben.statusKritisch);
    expect(find.textContaining('Kopien, zusammen'), findsNothing);

    sicherung.fehler = null;
    await _tippe(tester, find.text('Jetzt sichern'));
    expect(find.text(meldung), findsNothing);
    expect(find.text('Gesichert um 08:00 Uhr.'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('meldet die Prüfung Schäden, führen Hinweis, Dashboard und Seitenleiste zu den '
      'Sicherungen', (tester) async {
    final sicherung = TestSicherung(datei: _datei, vorhanden: _drei().skip(1).toList())
      ..heil = false;
    await starteApp(tester, sicherung: sicherung, vorbereiten: ladeMappe);
    expect(find.text('Datenbank: Prüfung meldet Schäden'), findsNothing);
    await tester.pump(Sicherungswaechter.wartezeit);
    await tester.pumpAndSettle();

    expect(sicherung.aufrufe, ['prüfe gründlich']);
    expect(tester.widget<Seitenleiste>(find.byType(Seitenleiste)).hinweise,
        contains(Modul.einstellungen));
    expect(
      tester.widget<StatusChip>(find.widgetWithText(StatusChip, 'wiederherstellen')).typ,
      StatusTyp.kritisch,
    );
    await tester.tap(find.widgetWithText(SnackBarAction, 'Sicherungen'));
    await tester.pumpAndSettle();
    expect(find.byType(SicherungenDialog), findsOneWidget);
    expect(_baender(tester).map((b) => b.typ), [StatusTyp.kritisch]);
    expect(find.textContaining('Die Prüfung der Datenbank hat Schäden gefunden.'), findsOneWidget);
    await _tippe(tester, find.text('Schließen'));

    await _tippe(tester, find.text('Datenbank: Prüfung meldet Schäden'));
    expect(find.byType(SicherungenDialog), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ist der Datenordner fest vorgegeben, sagt der Dialog, dass der zweite Ordner ruht',
      (tester) async {
    final sicherung = TestSicherung(datei: _datei, vorhanden: _drei().skip(1).toList());
    await starteApp(
      tester,
      sicherung: sicherung,
      speicherort: Speicherortdienst(
        standardordner: () async => testDatenordner,
        umgebung: const {datenordnerVariable: testDatenordner},
        uhr: () => testUhrzeit,
      ),
      vorbereiten: (db) async {
        await db.setzeEinstellung(Einstellung.sicherungZweitordner, r'E:\Sicherung');
        await db.setzeEinstellung(Einstellung.sicherungZweitordnerZuletzt, '2026-11-18T08:00:00');
      },
    );
    await tester.pump(Sicherungswaechter.wartezeit);
    await tester.pumpAndSettle();

    // Gesichert wird im Datenordner, in den zweiten Ordner kommt nichts – und
    // nichts warnt, dass dort keine Sicherung mehr ankommt.
    expect(sicherung.aufrufe, contains('sichere'));
    expect(sicherung.aufrufe.where((a) => a.startsWith('kopiere')), isEmpty);
    expect(find.text('Sicherung im zweiten Ordner'), findsNothing);
    expect(tester.widget<Seitenleiste>(find.byType(Seitenleiste)).hinweise,
        isNot(contains(Modul.einstellungen)));
    await _tippe(tester, find.text('Einstellungen'));
    expect(find.text('Nur Datenordner'), findsOneWidget);

    await _tippe(tester, find.text('Sicherungen'));
    // Der gewählte Ordner bleibt zu sehen.
    expect(find.text(r'E:\Sicherung'), findsOneWidget);
    expect(find.text('Zweiter Ordner'), findsOneWidget);
    expect(_baender(tester).map((b) => (b.typ, b.text)), [
      (
        StatusTyp.neutral,
        'Der Datenordner ist fest vorgegeben. Der zweite Ordner wird dabei nicht benutzt.',
      ),
    ]);
    expect(find.text('Nicht mehr verwenden'), findsOneWidget);

    await _tippe(tester, find.text('Jetzt sichern'));
    expect(find.text('Gesichert um 08:00 Uhr.'), findsOneWidget);
    expect(sicherung.aufrufe.where((a) => a.startsWith('kopiere')), isEmpty);
    await beendeApp(tester);
  });

  group('Rückfrage „Sicherung wiederherstellen?“', () {
    testWidgets('warnt vor dem, was verloren geht, und bleibt bei einem Fehler stehen',
        (tester) async {
      final sicherung = TestSicherung(datei: _datei, vorhanden: _drei());
      await starteApp(tester, sicherung: sicherung);
      await _oeffneUeberEinstellungen(tester);
      await _tippe(tester, _wiederherstellen().first);

      expect(find.text('Sicherung wiederherstellen?'), findsOneWidget);
      expect(find.text('Sicherung · 220 KB'), findsNWidgets(2));
      expect(find.text('03.12.2026, 07:12 Uhr'), findsOneWidget);
      expect(
        find.text('Alles, was du seit dem 03.12.2026 eingetragen hast, steht danach nicht mehr '
            'in der App.'),
        findsOneWidget,
      );
      expect(_baender(tester).map((b) => b.typ), [StatusTyp.warnung]);

      await _tippe(tester, find.widgetWithText(FilledButton, 'Wiederherstellen'));
      expect(sicherung.aufrufe, contains('stelle ${_drei().first.name} wieder her'));
      expect(find.text('Sicherung wiederherstellen?'), findsOneWidget);
      expect(_baender(tester).last.typ, StatusTyp.kritisch);
      expect(find.textContaining('Im Test wird nichts wiederhergestellt.'), findsOneWidget);

      await _tippe(tester, find.text('Abbrechen'));
      expect(find.text('Sicherung wiederherstellen?'), findsNothing);
      expect(find.byType(SicherungenDialog), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('eine ältere Sicherung wird umgestellt, eine neuere nicht angeboten',
        (tester) async {
      final neuer = _sicherung(
        'finanzplanung-sicherung-2026-12-01-090000.sqlite',
        Dateiart.sicherung,
        DateTime(2026, 12, 1, 9),
        stand: AppDatenbank.schema + 1,
      );
      await starteApp(tester, sicherung: TestSicherung(vorhanden: [..._drei(), neuer]));
      await _oeffneUeberEinstellungen(tester);

      await _tippe(tester, _wiederherstellen().at(2));
      expect(_baender(tester).map((b) => b.typ), [StatusTyp.warnung, StatusTyp.info]);
      expect(find.textContaining('kennt keine Konten'), findsOneWidget);
      expect(_bereit<FilledButton>(tester, 'Wiederherstellen'), isTrue);
      await _tippe(tester, find.text('Abbrechen'));

      await _tippe(tester, _wiederherstellen().at(3));
      expect(_baender(tester).map((b) => b.typ), [StatusTyp.kritisch]);
      expect(find.textContaining('Version $appVersion nicht wiederherstellen'), findsOneWidget);
      expect(_bereit<FilledButton>(tester, 'Wiederherstellen'), isFalse);
      await _tippe(tester, find.text('Abbrechen'));
      await beendeApp(tester);
    });

    testWidgets('gelingt es, schließen beide Dialoge, und die App sagt, wo der Stand von eben '
        'liegt', (tester) async {
      final vorher = _sicherung(
        'finanzplanung-vor-wiederherstellung-2026-12-03-080000.sqlite',
        Dateiart.vorWiederherstellung,
        DateTime(2026, 12, 3, 8),
      );
      final lauf = _Gelingt(vorher);
      await starteApp(
        tester,
        sicherung: TestSicherung(vorhanden: _drei()),
        ueberschreiben: [sicherungslaufProvider.overrideWith(() => lauf)],
      );
      await _oeffneUeberEinstellungen(tester);
      await _tippe(tester, _wiederherstellen().at(1));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Wiederherstellen'));

      expect(lauf.geholt, [_drei()[1].name]);
      expect(find.text('Sicherung wiederherstellen?'), findsNothing);
      expect(find.byType(SicherungenDialog), findsNothing);
      expect(
        find.text('Stand vom 02.12.2026, 19:55 Uhr wiederhergestellt. Der Stand von eben steht '
            'unter „Sicherungen“ als „Vor Wiederherstellung“.'),
        findsOneWidget,
      );
      await beendeApp(tester);
    });

    testWidgets('„Aus Datei wiederherstellen …“ beginnt im Datenordner und nennt die Datei',
        (tester) async {
      const pfad = r'E:\Alt\finanzplanung-kopie.sqlite';
      final sicherung = TestSicherung(vorhanden: _drei());
      sicherung.einzeln[pfad] = Sicherung(
        pfad: pfad,
        art: Dateiart.sicherung,
        zeitpunkt: DateTime(2026, 10, 1, 12),
        groesse: 409600,
        stand: AppDatenbank.schema,
        fremd: true,
      );
      final start = <String?>[];
      await starteApp(tester, sicherung: sicherung, ueberschreiben: [
        sicherungsdateiwahlProvider.overrideWithValue((ordner) async {
          start.add(ordner);
          return start.length == 1 ? pfad : r'E:\Alt\unbekannt.sqlite';
        }),
      ]);
      await _oeffneUeberEinstellungen(tester);

      await _tippe(tester, find.text('Aus Datei wiederherstellen …'));
      expect(start, [testDatenordner]);
      expect(find.text('Sicherung wiederherstellen?'), findsOneWidget);
      expect(find.text('Datei · Sicherung · 400 KB'), findsOneWidget);
      expect(find.text(pfad), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));

      // Was der Dienst nicht beschreiben kann, nennt der Dialog.
      await _tippe(tester, find.text('Aus Datei wiederherstellen …'));
      expect(find.text('Sicherung wiederherstellen?'), findsNothing);
      expect(find.text(r'Die Datei E:\Alt\unbekannt.sqlite ließ sich nicht lesen.'),
          findsOneWidget);
      await beendeApp(tester);
    });

    test('das Info-Band nennt bei Sicherungen ohne Konten das Konto aus der Umstellung, bei '
        'Sicherungen vor den erledigten Terminen die Termine und bei Sicherungen vor den '
        'Steuererklärungen Abgaben und Bescheide, immer mit den Wohnungen', () {
      const ohneKonten = 'Die Sicherung stammt aus einer Version vor 1.7.0 und kennt keine '
          'Konten. Nach dem Wiederherstellen stellt die App sie auf den heutigen Stand um: '
          'Alle Buchungen und Zahlungen stehen dann bei einem einzigen Konto „Girokonto“. '
          'Deine Konten, Anfangsstände, Abgleiche, gemerkten Spalten und der Importverlauf '
          'sind nicht mehr da – schon Übernommenes erscheint beim nächsten Einlesen wieder '
          'als „bereits erfasst“. Zielkonten von Sparraten und Verknüpfungen von '
          'Vermögenspositionen fehlen danach.';
      const allgemein = 'Die Sicherung stammt aus einer älteren Version der App. Nach dem '
          'Wiederherstellen stellt die App sie auf den heutigen Stand um.';
      const termineFehlen = 'Haken an Terminen, Wiederholungen und Notizen eigener Termine '
          'sind nicht mehr da, und die Erinnerungen gelten wieder für alle Gruppen gleich.';
      const vorTerminen = 'Die Sicherung stammt aus einer Version vor 1.8.0. Nach dem '
          'Wiederherstellen stellt die App sie auf den heutigen Stand um. $termineFehlen';
      const vorWohnungen = 'Die Sicherung stammt aus einer Version vor 1.10.0. Nach dem '
          'Wiederherstellen stellt die App sie auf den heutigen Stand um. $_wohnungenFehlen';
      expect(umstellungsband(0), isNull);
      expect(umstellungsband(-1), isNull);
      const aeltester = '$ohneKonten $termineFehlen $_erklaerungenFehlen $_wohnungenFehlen';
      expect(umstellungsband(1), aeltester);
      expect(umstellungsband(14), aeltester);
      expect(umstellungsband(19), aeltester);
      expect(umstellungsband(20), '$vorTerminen $_erklaerungenFehlen $_wohnungenFehlen');
      expect(umstellungsband(21), '$_vorErklaerungen $_wohnungenFehlen');
      expect(umstellungsband(22), vorWohnungen);
      expect(umstellungsband(23), isNull);
      expect(umstellungsband(20, schema: 21), vorTerminen);
      expect(umstellungsband(21, schema: 21), isNull);
      expect(umstellungsband(19, schema: 21), '$ohneKonten $termineFehlen');
      expect(umstellungsband(21, schema: 22), _vorErklaerungen);
      expect(umstellungsband(20, schema: 22), '$vorTerminen $_erklaerungenFehlen');
      expect(umstellungsband(22, schema: 23), vorWohnungen);
      expect(umstellungsband(23, schema: 24), allgemein);
      expect(umstellungsband(19, schema: 20), ohneKonten);
      expect(umstellungsband(19, schema: 19), isNull);
    });

    testWidgets('das Band nennt „Girokonto“, auch wenn das Konto heute anders heißt',
        (tester) async {
      await starteApp(
        tester,
        sicherung: TestSicherung(vorhanden: _drei()),
        vorbereiten: (db) => db.customStatement(
          "UPDATE konten SET name = 'Giro Alltag' WHERE bestand = 1",
        ),
      );
      await _oeffneUeberEinstellungen(tester);

      await _tippe(tester, _wiederherstellen().at(2));
      expect(find.text('Vor Update · Stand 14 · 180 KB'), findsNWidgets(2));
      expect(_baender(tester).map((b) => b.typ), [StatusTyp.warnung, StatusTyp.info]);
      expect(_baender(tester).last.text, umstellungsband(14));
      expect(find.textContaining('einzigen Konto „Girokonto“'), findsOneWidget);
      expect(find.textContaining('Giro Alltag'), findsNothing);
      expect(_baender(tester).last.text, contains('Vorauszahlungen'));
      expect(find.textContaining('aus einer älteren Version der App'), findsNothing);
      await _tippe(tester, find.text('Abbrechen'));
      await beendeApp(tester);
    });

    testWidgets('das Band nennt bei einer Sicherung aus 1.7.x die Termine', (tester) async {
      await starteApp(
        tester,
        sicherung: TestSicherung(vorhanden: [
          _drei()[0],
          _drei()[1],
          _sicherung(
            'finanzplanung-vor-update-schema20-2026-12-20.sqlite',
            Dateiart.vorUpdate,
            DateTime(2026, 12, 20),
            groesse: 245760,
            stand: 20,
          ),
        ]),
      );
      await _oeffneUeberEinstellungen(tester);

      await _tippe(tester, _wiederherstellen().at(2));
      expect(find.text('Vor Update · Stand 20 · 240 KB'), findsNWidgets(2));
      expect(_baender(tester).map((b) => b.typ), [StatusTyp.warnung, StatusTyp.info]);
      expect(_baender(tester).last.text, umstellungsband(20));
      expect(find.textContaining('kennt keine Konten'), findsNothing);
      expect(find.textContaining('Haken an Terminen'), findsOneWidget);
      expect(find.textContaining('gemeinsamer oder eigener Erklärung'), findsOneWidget);
      expect(_baender(tester).last.text, contains('Vorauszahlungen'));
      await _tippe(tester, find.text('Abbrechen'));
      await beendeApp(tester);
    });

    testWidgets('das Band nennt bei einer Sicherung aus 1.8.x Abgaben, Bescheide und den Haken '
        'an der Steuererklärung', (tester) async {
      await starteApp(
        tester,
        sicherung: TestSicherung(vorhanden: [
          _drei()[0],
          _drei()[1],
          _sicherung(
            'finanzplanung-vor-update-schema21-2026-12-01.sqlite',
            Dateiart.vorUpdate,
            DateTime(2026, 12, 1),
            groesse: 245760,
            stand: 21,
          ),
        ]),
      );
      await _oeffneUeberEinstellungen(tester);

      await _tippe(tester, _wiederherstellen().at(2));
      expect(_baender(tester).map((b) => b.typ), [StatusTyp.warnung, StatusTyp.info]);
      expect(find.text('$_vorErklaerungen $_wohnungenFehlen'), findsOneWidget);
      expect(_baender(tester).last.text, contains('Vorauszahlungen'));
      expect(find.textContaining('Haken an Terminen'), findsNothing);
      await _tippe(tester, find.text('Abbrechen'));
      await beendeApp(tester);
    });

    testWidgets('bei 1100 × 700 passt auch das längste Band in den Dialog', (tester) async {
      await starteApp(tester, sicherung: TestSicherung(vorhanden: _drei()));
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      await _oeffneUeberEinstellungen(tester);

      await _tippe(tester, _wiederherstellen().at(2));
      final band = find.text(umstellungsband(14)!);
      expect(band, findsOneWidget);
      // Nichts ist abgeschnitten: Der Text bricht um, und der Dialog rollt bis
      // zu den Knöpfen.
      final absatz = tester.renderObject<RenderParagraph>(
          find.descendant(of: band, matching: find.byType(RichText)));
      expect(absatz.didExceedMaxLines, isFalse);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Wiederherstellen'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Wiederherstellen').hitTestable(), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      expect(find.text('Sicherung wiederherstellen?'), findsNothing);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('eine Sicherung im heutigen Stand zeigt kein Info-Band', (tester) async {
      await starteApp(tester, sicherung: TestSicherung(vorhanden: _drei()));
      await _oeffneUeberEinstellungen(tester);

      await _tippe(tester, _wiederherstellen().at(0));
      expect(_baender(tester).map((b) => b.typ), [StatusTyp.warnung]);
      expect(find.textContaining('Haken an Terminen'), findsNothing);
      expect(find.textContaining('Vorauszahlungen'), findsNothing);
      expect(find.textContaining('Weitere Wohnungen'), findsNothing);
      await _tippe(tester, find.text('Abbrechen'));
      await beendeApp(tester);
    });
  });

  group('erreichbar', () {
    testWidgets('über die Hilfe', (tester) async {
      await starteApp(tester);
      await _tippe(tester, find.text('Hilfe').first);
      await _tippe(tester, find.widgetWithText(TextButton, 'Sicherungen'));
      expect(find.byType(SicherungenDialog), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('über das Dashboard – mit dem Alter der Sicherung im zweiten Ordner',
        (tester) async {
      Future<void> mitZuletzt(String zuletzt) => starteApp(tester, vorbereiten: (db) async {
            await ladeMappe(db);
            await db.setzeEinstellung(Einstellung.sicherungZweitordner, r'E:\Sicherung');
            await db.setzeEinstellung(Einstellung.sicherungZweitordnerZuletzt, zuletzt);
          });

      await mitZuletzt('2026-11-18T08:00:00');
      expect(find.text('Sicherung im zweiten Ordner'), findsOneWidget);
      expect(find.widgetWithText(StatusChip, 'vor 15 Tagen'), findsOneWidget);
      expect(
        tester.widget<StatusChip>(find.widgetWithText(StatusChip, 'vor 15 Tagen')).typ,
        StatusTyp.warnung,
      );
      await _tippe(tester, find.text('Sicherung im zweiten Ordner'));
      expect(find.byType(SicherungenDialog), findsOneWidget);
      await beendeApp(tester);

      await mitZuletzt('2026-11-19T08:00:00');
      // Grün steht die Zeile erst aufgeklappt da.
      await klappeHinweiseAuf(tester);
      expect(
        tester.widget<StatusChip>(find.widgetWithText(StatusChip, 'vor 14 Tagen')).typ,
        StatusTyp.positiv,
      );
      await _tippe(tester, find.text('Einstellungen'));
      expect(find.text('Mit zweitem Ordner'), findsOneWidget);
      await beendeApp(tester);

      await starteApp(tester, vorbereiten: ladeMappe);
      expect(find.text('Kontoimport: Buchungen ohne Kategorie'), findsOneWidget);
      expect(find.text('Sicherung im zweiten Ordner'), findsNothing);
      await beendeApp(tester);
    });
  });
}
