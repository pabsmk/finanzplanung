import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/konten_repository.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konto_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konto_rueckfragen.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontotexte.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/modulkopf.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/tabellenkopf.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show WidgetRef;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'beispielhaushalt.dart';
import 'test_app.dart';

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Öffnet das Haushaltsbuch und darin die Konten.
Future<void> _zuDenKonten(WidgetTester tester) async {
  await _tippe(tester, find.text('Haushaltsbuch'));
  await _tippe(tester, find.widgetWithText(OutlinedButton, 'Konten'));
}

/// Öffnet das Menü der Zeile [zeile] (von oben gezählt ab 0).
Future<void> _menue(WidgetTester tester, int zeile) =>
    _tippe(tester, find.byTooltip('Weitere Aktionen').at(zeile));

MenuItemButton _eintrag(WidgetTester tester, String text) =>
    tester.widget<MenuItemButton>(find.widgetWithText(MenuItemButton, text));

bool _frei(WidgetTester tester, String text) => _eintrag(tester, text).onPressed != null;

Future<void> _menueZu(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
}

/// Drückt [taste] mit gehaltener Strg-Taste.
Future<void> _strg(WidgetTester tester, LogicalKeyboardKey taste) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(taste);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

Color? _farbe(WidgetTester tester, Finder text) => tester.widget<Text>(text).style?.color;

Finder _chip(String text) =>
    find.byWidgetPredicate((w) => w is StatusChip && w.text == text);

Finder _imDialog(Finder f) => find.descendant(of: find.byType(Dialog), matching: f);

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

String _feldtext(WidgetTester tester, String bezeichnung) =>
    tester.widget<TextFormField>(_feld(bezeichnung)).controller!.text;

Future<T> _db<T>(WidgetTester tester, Future<T> Function() schritt) async {
  final ergebnis = (await tester.runAsync(schritt)) as T;
  await tester.pumpAndSettle();
  return ergebnis;
}

Future<KontoZeile> _konto(WidgetTester tester, AppDatenbank db, int id) => _db(
    tester, () => (db.select(db.konten)..where((k) => k.id.equals(id))).getSingle());

void main() {
  testWidgets('die Liste zeigt je Konto Stand, Abgleich und Einlesestand', (tester) async {
    await starteBeispielhaushalt(tester);
    await _zuDenKonten(tester);

    expect(find.descendant(of: find.byType(Modulkopf), matching: find.text('Konten')),
        findsOneWidget);
    expect(find.text('Anfangsstand, Kontostand und Abgleich deiner Konten'), findsOneWidget);
    for (final kopf in ['Konto', 'Kontostand', 'Abgestimmt bis', 'Eingelesen bis']) {
      expect(find.text(kopf), findsOneWidget, reason: kopf);
    }

    // Giro Alltag: der Abgleich vom 31.10. weicht ab, „abgestimmt bis“ bleibt beim 31.08.
    expect(find.text('Girokonto · Gemeinsam · Hauptkonto'), findsOneWidget);
    expect(find.text(euro(3484.40)), findsOneWidget);
    expect(find.text('31.08.2026'), findsOneWidget);
    final hinweis = 'Abgleich 31.10. weicht ab (${euroMitVorzeichen(-18.50)})';
    expect(_chip(hinweis), findsOneWidget);
    // Der Hinweis steht ungekürzt da und trägt seinen Text auch als Tooltip.
    expect(tester.renderObject<RenderParagraph>(find.text(hinweis)).didExceedMaxLines, isFalse);
    expect(find.byTooltip(hinweis), findsOneWidget);
    expect(find.text('19.11.2026'), findsOneWidget);

    expect(find.text('Gemeinschaftskonto · Gemeinsam'), findsOneWidget);
    expect(find.text(euro(727.65)), findsOneWidget);
    expect(find.text('30.09.2026'), findsOneWidget);
    expect(find.text('02.07.2026'), findsOneWidget);

    // Visa: kein stimmender Abgleich, der Inhaber steht mit seinem Namen da.
    expect(find.text('Kreditkarte · Jana'), findsOneWidget);
    expect(find.text('31.12.2025 (Anfangsstand)'), findsOneWidget);
    expect(find.text('31.10.2026'), findsOneWidget);
    // Ein negativer Stand steht ohne Rot.
    expect(_farbe(tester, find.text(euro(-318.75))), AppFarben.textPrimaer);

    expect(find.text('Tagesgeld/Sparkonto · Gemeinsam'), findsOneWidget);
    expect(find.text(euro(9896.40)), findsOneWidget);
    expect(find.text('30.06.2026'), findsOneWidget);

    expect(find.text('Abgleichen …'), findsNWidgets(5));
    expect(find.text('Bearbeiten …'), findsNWidgets(5));
    // Der Name trägt den ganzen Namen als Tooltip.
    expect(find.byTooltip('Tagesgeld Beispielbank'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('weichen mehrere Abgleiche ab, nennt der Chip den frühesten und die übrigen',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _zuDenKonten(tester);

    Future<void> abgleich(DateTime tag, double stand) => _db(
        tester,
        () => db.into(db.kontoabgleiche).insert(KontoabgleicheCompanion.insert(
            kontoId: k.giro, datum: tag, kontostand: stand)));
    final frueheste = 'Abgleich 31.10. weicht ab (${euroMitVorzeichen(-18.50)})';
    await abgleich(DateTime.utc(2026, 11, 15), 3500);
    expect(_chip('$frueheste + 1 weiterer'), findsOneWidget);
    await abgleich(DateTime.utc(2026, 11, 19), 3429.31);
    expect(_chip('$frueheste + 2 weitere'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ohne Anfangsstand des Kontos aus der Umstellung steht das Einrichtungsband',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _zuDenKonten(tester);
    final band = find.text(umstellungskontoText('Giro Alltag'));
    expect(band, findsNothing);

    await _db(
        tester,
        () => (db.update(db.konten)..where((x) => x.id.equals(k.giro))).write(
            const KontenCompanion(anfangsstand: Value(null), anfangsstandAm: Value(null))));
    expect(band, findsOneWidget);
    // Ohne Anfangsstand gibt es keinen Stand und kein „abgestimmt bis“.
    expect(find.text('kein Anfangsstand'), findsOneWidget);

    await _tippe(
      tester,
      find.descendant(of: find.byType(Hinweisband), matching: find.text('Bearbeiten')),
    );
    expect(find.byType(KontoDialog), findsOneWidget);
    expect(find.text('Konto bearbeiten'), findsOneWidget);
    expect(_feldtext(tester, 'Name'), 'Giro Alltag');
    await beendeApp(tester);
  });

  testWidgets('im Menü ist ausgegraut, was am Konto nicht geht', (tester) async {
    await starteBeispielhaushalt(tester);
    await _zuDenKonten(tester);

    // Giro Alltag: erstes Konto, Hauptkonto, Konto aus der Umstellung, offen.
    await _menue(tester, 0);
    expect(_frei(tester, 'Nach oben'), isFalse);
    expect(_frei(tester, 'Nach unten'), isTrue);
    expect(_frei(tester, 'Schließen …'), isFalse);
    expect(_frei(tester, 'Wieder öffnen'), isFalse);
    expect(_frei(tester, 'Löschen …'), isFalse);
    await _menueZu(tester);

    // Haushaltskonto: alles außer „Wieder öffnen“.
    await _menue(tester, 1);
    for (final eintrag in ['Nach oben', 'Nach unten', 'Schließen …', 'Löschen …']) {
      expect(_frei(tester, eintrag), isTrue, reason: eintrag);
    }
    expect(_frei(tester, 'Wieder öffnen'), isFalse);
    await _menueZu(tester);

    // Karte alt: letztes Konto, geschlossen.
    await _menue(tester, 4);
    expect(_frei(tester, 'Nach oben'), isTrue);
    expect(_frei(tester, 'Nach unten'), isFalse);
    expect(_frei(tester, 'Schließen …'), isFalse);
    expect(_frei(tester, 'Wieder öffnen'), isTrue);
    expect(_frei(tester, 'Löschen …'), isTrue);
    await _menueZu(tester);

    // „Nach unten“ tauscht das Haushaltskonto mit Visa.
    double oben(String name) => tester.getTopLeft(find.text(name)).dy;
    expect(oben('Haushaltskonto'), lessThan(oben('Visa Beispielbank')));
    await _menue(tester, 1);
    await _tippe(tester, find.widgetWithText(MenuItemButton, 'Nach unten'));
    expect(oben('Visa Beispielbank'), lessThan(oben('Haushaltskonto')));
    await beendeApp(tester);
  });

  testWidgets('ein geschlossenes Konto steht ganz gedämpft da', (tester) async {
    await starteBeispielhaushalt(tester);
    await _zuDenKonten(tester);

    const tertiaer = AppFarben.textTertiaer;
    expect(_farbe(tester, find.text('Karte alt')), tertiaer);
    expect(_farbe(tester, find.text('Kreditkarte · Tom · geschlossen am 31.03.2026')), tertiaer);
    expect(_farbe(tester, find.text(euro(0))), tertiaer);
    expect(_farbe(tester, find.text('30.11.2025 (Anfangsstand)')), tertiaer);
    expect(_farbe(tester, find.text('–').last), tertiaer);
    for (final knopf in ['Abgleichen …', 'Bearbeiten …']) {
      final style = tester.widget<TextButton>(find.widgetWithText(TextButton, knopf).last).style;
      expect(style?.foregroundColor?.resolve({}), tertiaer, reason: knopf);
    }
    // Ein offenes Konto steht in den üblichen Farben.
    expect(_farbe(tester, find.text('Haushaltskonto')), AppFarben.textPrimaer);
    await beendeApp(tester);
  });

  testWidgets('Strg+N legt ein Konto an, solange kein Zeilenmenü offen ist', (tester) async {
    await starteBeispielhaushalt(tester);
    await _zuDenKonten(tester);

    await _strg(tester, LogicalKeyboardKey.keyN);
    expect(find.byType(KontoDialog), findsOneWidget);
    expect(_imDialog(find.text('Konto anlegen')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(KontoDialog), findsNothing);

    await _menue(tester, 1);
    await _strg(tester, LogicalKeyboardKey.keyN);
    expect(find.byType(KontoDialog), findsNothing);
    await _menueZu(tester);

    // Strg+F tut hier nichts.
    await _strg(tester, LogicalKeyboardKey.keyF);
    expect(find.byType(Dialog), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('„Löschen nicht möglich“ nennt, was auf dem Konto steht', (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _zuDenKonten(tester);

    await _menue(tester, 3);
    await _tippe(tester, find.widgetWithText(MenuItemButton, 'Löschen …'));
    expect(find.text('Löschen nicht möglich'), findsOneWidget);
    expect(
      find.text('„Tagesgeld Beispielbank“ lässt sich nicht löschen, weil noch etwas darauf '
          'steht: 4 Buchungen, 1 Abgleich. Du kannst es stattdessen schließen.'),
      findsOneWidget,
    );
    await _tippe(tester, _imDialog(find.text('Schließen …')));
    expect(find.text('Löschen nicht möglich'), findsNothing);
    expect(find.text('Konto schließen?'), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));
    expect((await _konto(tester, db, k.tagesgeld)).geschlossenAm, isNull);
    await beendeApp(tester);
  });

  testWidgets('das Hauptkonto lässt sich nicht löschen', (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _db(tester, () => KontenRepository(db).hauptkontoSetzen(k.haushalt));
    await _zuDenKonten(tester);

    await _menue(tester, 1);
    await _tippe(tester, find.widgetWithText(MenuItemButton, 'Löschen …'));
    expect(find.text('Löschen nicht möglich'), findsOneWidget);
    expect(
      find.text('„Haushaltskonto“ ist dein Hauptkonto. Mach zuerst ein anderes Konto zum '
          'Hauptkonto.'),
      findsOneWidget,
    );
    expect(_imDialog(find.byType(TextButton)), findsOneWidget);
    await _tippe(tester, _imDialog(find.text('OK')));
    expect(find.byType(Dialog), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('ein leeres Konto wird nach der Rückfrage gelöscht', (tester) async {
    final (db, _) = await starteBeispielhaushalt(tester);
    await _db(tester,
        () => KontenRepository(db).anlegen(name: 'Depot neu', art: kontoartTagesgeld));
    await _zuDenKonten(tester);
    expect(find.text('Depot neu'), findsOneWidget);

    await _menue(tester, 5);
    await _tippe(tester, find.widgetWithText(MenuItemButton, 'Löschen …'));
    expect(find.text('Konto löschen?'), findsOneWidget);
    expect(find.text('„Depot neu“ wird gelöscht.'), findsOneWidget);
    final loeschen = find.widgetWithText(TextButton, 'Löschen');
    expect(
      tester.widget<TextButton>(loeschen).style?.foregroundColor?.resolve({}),
      AppFarben.statusKritisch,
    );
    await _tippe(tester, loeschen);
    expect(find.text('Depot neu'), findsNothing);
    expect(await _db(tester, () => db.select(db.konten).get()), hasLength(5));
    await beendeApp(tester);
  });

  testWidgets('scheitert das Löschen, sagt eine Meldung es', (tester) async {
    final (db, _) = await starteBeispielhaushalt(tester);
    final id = await _db(tester,
        () => KontenRepository(db).anlegen(name: 'Depot neu', art: kontoartTagesgeld));
    await _zuDenKonten(tester);
    final konto = await _konto(tester, db, id);
    // Das Konto verschwindet, bevor „Löschen …“ zum Zug kommt.
    await _db(tester, () => KontenRepository(db).loeschen(id));

    final ref = tester.element(find.byElementPredicate((e) => e is WidgetRef).first) as WidgetRef;
    final context = tester.element(find.byType(Scaffold).first);
    await _db(tester, () => kontoLoeschen(context, ref, konto));
    expect(find.byType(Dialog), findsNothing);
    expect(find.textContaining('Das Konto konnte nicht gelöscht werden.'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('„Konto schließen?“ schlägt den Tag vor und prüft seine Grenzen', (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    // Eine Kreditkarte ohne Anfangsstand mit Eingang am 10.11. und ein Konto,
    // dessen Anfangsdatum der Tag nach dem Stichtag ist.
    final repo = KontenRepository(db);
    final karteNeu =
        await _db(tester, () => repo.anlegen(name: 'Karte neu', art: kontoartKreditkarte));
    await _db(
        tester,
        () => db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 11, 10),
              beschreibung: 'Ausgleich',
              kategorie: buchungskategorieUmbuchung,
              typ: buchungstypUmbuchungZugang,
              betrag: 50,
              kontoId: Value(karteNeu),
            )));
    await _db(
        tester,
        () => repo.anlegen(
              name: 'Ab morgen',
              art: kontoartGirokonto,
              anfangsstand: 100,
              anfangsstandAm: DateTime.utc(2026, 11, 21),
            ));
    await _zuDenKonten(tester);

    Future<void> schliessenOeffnen(int zeile) async {
      await _menue(tester, zeile);
      await _tippe(tester, find.widgetWithText(MenuItemButton, 'Schließen …'));
      expect(find.text('Konto schließen?'), findsOneWidget);
    }

    Future<void> schliessenMit(String tag) async {
      await tester.enterText(_feld('Geschlossen am'), tag);
      await tester.pumpAndSettle();
      await _tippe(tester, _imDialog(find.widgetWithText(TextButton, 'Schließen')));
    }

    // Haushaltskonto: vorgeschlagen ist der Stichtag; dort steht es bei 727,65 €.
    await schliessenOeffnen(1);
    expect(
      find.text('„Haushaltskonto“ ist danach nirgends mehr Vorgabe und steht gedämpft in der '
          'Liste. Buchungen bis zum Schließtag kannst du ihm weiter zuordnen.'),
      findsOneWidget,
    );
    expect(_feldtext(tester, 'Geschlossen am'), '20.11.2026');
    expect(find.text(schliessenWarnung(DateTime.utc(2026, 11, 20), 727.65)), findsOneWidget);
    await schliessenMit('30.06.2026');
    expect(find.text('Frühestens der 01.07.2026 – das ist das Anfangsdatum des Kontos.'),
        findsOneWidget);
    await schliessenMit('21.11.2026');
    expect(find.text('Spätestens heute, 20.11.2026.'), findsOneWidget);
    expect(find.text('Konto schließen?'), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));

    // Visa: vorgeschlagen ist der letzte Eingang, der 14.11.; Stand an dem Tag -263,69 €.
    await schliessenOeffnen(2);
    expect(_feldtext(tester, 'Geschlossen am'), '14.11.2026');
    expect(find.text(schliessenWarnung(DateTime.utc(2026, 11, 14), -263.69)), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));

    // Kreditkarte ohne Anfangsstand: der Eingang am 10.11. zählt trotzdem.
    await schliessenOeffnen(5);
    expect(_feldtext(tester, 'Geschlossen am'), '10.11.2026');
    expect(find.textContaining('Der Stand am'), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));

    // Anfangsdatum nach dem Stichtag: Kein Tag erfüllt beide Grenzen.
    await schliessenOeffnen(6);
    expect(_feldtext(tester, 'Geschlossen am'), '20.11.2026');
    await _tippe(tester, _imDialog(find.widgetWithText(TextButton, 'Schließen')));
    expect(find.text('Frühestens der 21.11.2026 – das ist das Anfangsdatum des Kontos.'),
        findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));

    // Gültig geschlossen wird das Haushaltskonto am Stichtag.
    await schliessenOeffnen(1);
    await _tippe(tester, _imDialog(find.widgetWithText(TextButton, 'Schließen')));
    expect(find.byType(Dialog), findsNothing);
    expect((await _konto(tester, db, k.haushalt)).geschlossenAm, DateTime.utc(2026, 11, 20));
    expect(find.text('Gemeinschaftskonto · Gemeinsam · geschlossen am 20.11.2026'),
        findsOneWidget);
    expect((await _konto(tester, db, karteNeu)).geschlossenAm, isNull);
    await beendeApp(tester);
  });

  testWidgets('„Wieder öffnen“ wirkt sofort, ohne Rückfrage', (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _zuDenKonten(tester);

    await _menue(tester, 4);
    await _tippe(tester, find.widgetWithText(MenuItemButton, 'Wieder öffnen'));
    expect(find.byType(Dialog), findsNothing);
    expect((await _konto(tester, db, k.karteAlt)).geschlossenAm, isNull);
    expect(find.text('Kreditkarte · Tom'), findsOneWidget);
    expect(_farbe(tester, find.text('Karte alt')), AppFarben.textPrimaer);
    await beendeApp(tester);
  });

  testWidgets('ohne Einlesevorgänge steht bei „Eingelesen bis“ überall „–“', (tester) async {
    await starteBeispielhaushalt(tester, mitEinlesevorgaengen: false);
    await _zuDenKonten(tester);

    expect(find.text('–'), findsNWidgets(5));
    expect(find.text('19.11.2026'), findsNothing);
    expect(find.byType(Tabellenkopf), findsNothing);

    final zurueck = find.widgetWithText(TextButton, 'Haushaltsbuch');
    final kopf = find.byType(Modulkopf);
    final tabelle = find.byType(Datentabelle);
    expect(tester.getTopLeft(kopf).dy - tester.getBottomLeft(zurueck).dy, 8);
    expect(tester.getTopLeft(tabelle).dy - tester.getBottomLeft(kopf).dy, 24);
    // Abgestimmt bis 280 breit, dazu 16 Abstand zur nächsten Spalte.
    expect(
      tester.getTopLeft(find.text('Eingelesen bis')).dx -
          tester.getTopLeft(find.text('Abgestimmt bis')).dx,
      296,
    );
    expect(tester.widget<Datentabelle>(tabelle).rollend, isFalse);
    expect(tester.widget<Datentabelle>(tabelle).mindestbreite, 1000);
    expect(tester.widget<Datentabelle>(tabelle).kopfFest, isFalse);

    // Zurück geht es zur Liste des Haushaltsbuchs.
    await _tippe(tester, zurueck);
    expect(find.widgetWithText(OutlinedButton, 'Konten'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein Klick auf eine Zeile öffnet die Kontoansicht', (tester) async {
    await starteBeispielhaushalt(tester);
    await _zuDenKonten(tester);
    await _tippe(tester, find.text('Visa Beispielbank'));
    expect(find.text('Alle Konten'), findsOneWidget);
    expect(find.descendant(of: find.byType(Modulkopf), matching: find.text('Visa Beispielbank')),
        findsOneWidget);
    await _tippe(tester, find.text('Alle Konten'));
    expect(find.text('Kreditkarte · Jana'), findsOneWidget);
    await beendeApp(tester);
  });
}
