import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/konten_repository.dart';
import 'package:finanzplanung/data/kredite_repository.dart' show gezahltVonGemeinsam;
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konto_dialog.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'beispielhaushalt.dart';
import 'test_app.dart';

/// Abstand vor dem Eurozeichen, wie ihn die Formatierer der App setzen.
const _e = ' €';

const _fehlt = 'Fehlt – Anfangsstand und Anfangsdatum gehören zusammen.';

Future<KontoZeile> _konto(WidgetTester tester, AppDatenbank db, int id) async =>
    (await tester.runAsync(
        () => (db.select(db.konten)..where((k) => k.id.equals(id))).getSingle()))!;

/// Öffnet [dialog] über der laufenden App.
Future<void> _oeffne(WidgetTester tester, Widget dialog) async {
  unawaited(showDialog<void>(
    context: tester.element(find.byType(Scaffold).first),
    builder: (_) => dialog,
  ));
  await tester.pumpAndSettle();
}

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

Future<void> _tippe(WidgetTester tester, String bezeichnung, String text) async {
  await tester.enterText(_feld(bezeichnung), text);
  await tester.pumpAndSettle();
}

Future<void> _speichern(WidgetTester tester) async {
  final knopf = find.widgetWithText(FilledButton, 'Speichern');
  await tester.ensureVisible(knopf);
  await tester.tap(knopf);
  await tester.pumpAndSettle();
}

Future<void> _waehle(WidgetTester tester, String bisher, String neu) async {
  await tester.tap(find.text(bisher).last);
  await tester.pumpAndSettle();
  await tester.tap(find.text(neu).last);
  await tester.pumpAndSettle();
}

CheckboxListTile _kaestchen(WidgetTester tester) =>
    tester.widget<CheckboxListTile>(find.byType(CheckboxListTile));

/// Hält das Anlegen eines Kontos an, bis [frei] fertig ist.
class _LangsameKonten extends KontenRepository {
  _LangsameKonten(super.db, this.frei);

  final Completer<void> frei;

  @override
  Future<int> anlegen({
    required String name,
    required String art,
    String inhaber = gezahltVonGemeinsam,
    double? anfangsstand,
    DateTime? anfangsstandAm,
    String kennung = '',
    String notiz = '',
    bool alsHauptkonto = false,
  }) async {
    await frei.future;
    return super.anlegen(
      name: name,
      art: art,
      inhaber: inhaber,
      anfangsstand: anfangsstand,
      anfangsstandAm: anfangsstandAm,
      kennung: kennung,
      notiz: notiz,
      alsHauptkonto: alsHauptkonto,
    );
  }
}

void main() {
  testWidgets('Konto anlegen: Pflichtfeld, vergebener Name, Anfangsstand nur mit Datum',
      (tester) async {
    final (db, _) = await starteBeispielhaushalt(tester);
    await _oeffne(tester, const KontoDialog());
    expect(find.text('Konto anlegen'), findsOneWidget);
    expect(find.byType(Hinweisband), findsNothing);
    expect(_kaestchen(tester).value, isFalse);
    expect(_kaestchen(tester).onChanged, isNotNull);
    expect(find.text('Vorgabe in neuen Buchungen und Zahlungen'), findsOneWidget);
    expect(find.text('Die letzten Stellen der IBAN – daran erkennt der Kontoimport die Datei.'),
        findsOneWidget);

    await _speichern(tester);
    expect(find.text('Pflichtfeld'), findsOneWidget);

    await _tippe(tester, 'Name', ' giro alltag ');
    await _speichern(tester);
    expect(find.text('Ein Konto mit diesem Namen gibt es schon.'), findsOneWidget);
    expect(find.text('Konto anlegen'), findsOneWidget);

    await _tippe(tester, 'Name', 'Depot neu');
    await _tippe(tester, 'Anfangsstand', '640,00');
    await _speichern(tester);
    expect(find.text(_fehlt), findsOneWidget);
    expect(find.text('Ein Konto mit diesem Namen gibt es schon.'), findsNothing);

    // Nach der ersten Prüfung prüft jede Änderung neu – ohne neues Speichern.
    await _tippe(tester, 'Anfangsdatum', '01.10.2026');
    expect(find.text(_fehlt), findsNothing);
    await _tippe(tester, 'Anfangsstand', '');
    expect(find.text(_fehlt), findsOneWidget);
    await _tippe(tester, 'Anfangsdatum', '');
    expect(find.text(_fehlt), findsNothing);

    await _tippe(tester, 'Anfangsstand', '640,00');
    await _tippe(tester, 'Anfangsdatum', '22.11.2026');
    expect(find.text('Spätestens der 21.11.2026 – der Stand gilt zu Beginn dieses Tags.'),
        findsOneWidget);
    await _tippe(tester, 'Anfangsdatum', '21.11.2026');
    expect(find.text('Spätestens der 21.11.2026 – der Stand gilt zu Beginn dieses Tags.'),
        findsNothing);
    await _speichern(tester);
    expect(find.text('Konto anlegen'), findsNothing);

    final neu = await tester.runAsync(() =>
        (db.select(db.konten)..where((k) => k.name.equals('Depot neu'))).getSingle());
    expect(neu!.anfangsstand, closeTo(640, 0.001));
    expect(neu.anfangsstandAm, DateTime.utc(2026, 11, 21));
    expect(neu.inhaber, 'Gemeinsam');
    expect(neu.position, 5);
    expect(neu.hauptkonto, isFalse);
    expect(neu.bestand, isFalse);
    await beendeApp(tester);
  });

  testWidgets('eine beim Speichern geöffnete Auswahl hält „Konto anlegen“ nicht offen',
      (tester) async {
    final frei = Completer<void>();
    final (db, _) = await starteBeispielhaushalt(tester, ueberschreiben: [
      kontenRepositoryProvider
          .overrideWith((ref) => _LangsameKonten(ref.watch(datenbankProvider), frei)),
    ]);
    Future<List<String>> namen() async => [
          for (final k in (await tester.runAsync(() => db.select(db.konten).get()))!) k.name,
        ];
    final vorher = await namen();
    await _oeffne(tester, const KontoDialog());
    await _tippe(tester, 'Name', 'Depot neu');
    await _speichern(tester);
    final art = find.widgetWithText(DropdownButtonFormField<String>, 'Art');
    await tester.ensureVisible(art);
    await tester.tap(art);
    await tester.pumpAndSettle();
    expect(ModalRoute.of(tester.element(find.byType(KontoDialog)))!.isCurrent, isFalse);

    frei.complete();
    await tester.pumpAndSettle();
    // Offen legte „Speichern“ mit einem anderen Namen ein zweites Konto an.
    expect(tester.takeException(), isNull);
    expect(find.byType(KontoDialog), findsNothing);
    expect(find.byType(DropdownMenuItem<String>), findsNothing);
    expect(await namen(), [...vorher, 'Depot neu']);
    await beendeApp(tester);
  });

  testWidgets('Konto anlegen ohne Anfangsstand und als Hauptkonto', (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _oeffne(tester, const KontoDialog());
    await _tippe(tester, 'Name', 'Bargeld');
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    await _speichern(tester);
    expect(find.text('Konto anlegen'), findsNothing);

    final neu = await tester.runAsync(
        () => (db.select(db.konten)..where((k) => k.name.equals('Bargeld'))).getSingle());
    expect(neu!.anfangsstand, isNull);
    expect(neu.anfangsstandAm, isNull);
    expect(neu.hauptkonto, isTrue);
    expect((await _konto(tester, db, k.giro)).hauptkonto, isFalse);
    await beendeApp(tester);
  });

  testWidgets('Kreditkarte: Hilfetext, Bänder zum Vorzeichen, negativer Anfangsstand',
      (tester) async {
    final (db, _) = await starteBeispielhaushalt(tester);
    await _oeffne(tester, const KontoDialog());
    expect(find.text('Stand laut Kontoauszug am Ende des Tags vor dem Anfangsdatum.'),
        findsOneWidget);
    await _waehle(tester, 'Girokonto', 'Kreditkarte');
    expect(
      find.text('Offener Betrag am Ende des Vortags mit Minus – auch Umsätze, die noch nicht '
          'abgerechnet sind.'),
      findsOneWidget,
    );

    const positiv = 'Bei einer Kreditkarte ist der Stand meist negativ. Stimmt das Vorzeichen?';
    const null0 = 'Mit 0 fehlt der offene Betrag vom Vortag; jeder Abgleich weicht dann um ihn ab.';
    await _tippe(tester, 'Name', 'Karte neu');
    await _tippe(tester, 'Anfangsdatum', '01.01.2026');
    await _tippe(tester, 'Anfangsstand', '212,40');
    expect(find.text(positiv), findsOneWidget);
    expect(find.text(null0), findsNothing);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Speichern')).onPressed,
        isNotNull);
    await _tippe(tester, 'Anfangsstand', '0');
    expect(find.text(positiv), findsNothing);
    expect(find.text(null0), findsOneWidget);
    await _tippe(tester, 'Anfangsstand', '-212,40');
    expect(find.text(positiv), findsNothing);
    expect(find.text(null0), findsNothing);
    await _speichern(tester);
    expect(find.text('Konto anlegen'), findsNothing);

    final neu = await tester.runAsync(
        () => (db.select(db.konten)..where((k) => k.name.equals('Karte neu'))).getSingle());
    expect(neu!.art, 'Kreditkarte');
    expect(neu.anfangsstand, closeTo(-212.40, 0.001));
    await beendeApp(tester);
  });

  testWidgets('Kreditkarte mit Anfangsstand 0 lässt sich speichern', (tester) async {
    final (db, _) = await starteBeispielhaushalt(tester);
    await _oeffne(tester, const KontoDialog());
    await _waehle(tester, 'Girokonto', 'Kreditkarte');
    await _tippe(tester, 'Name', 'Karte null');
    await _tippe(tester, 'Anfangsstand', '0,00');
    await _tippe(tester, 'Anfangsdatum', '01.01.2026');
    await _speichern(tester);
    expect(find.text('Konto anlegen'), findsNothing);
    final neu = await tester.runAsync(
        () => (db.select(db.konten)..where((k) => k.name.equals('Karte null'))).getSingle());
    expect(neu!.anfangsstand, 0);
    await beendeApp(tester);
  });

  testWidgets('Konto aus der Umstellung: Bänder, Hauptkonto gesperrt, Hilfetext',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _oeffne(tester, KontoDialog(bisher: await _konto(tester, db, k.giro)));
    expect(find.text('Konto bearbeiten'), findsOneWidget);
    expect(
      find.text('Bei „Giro Alltag“ stehen die Buchungen und Zahlungen aus der Zeit vor den '
          'Konten.'),
      findsOneWidget,
    );
    expect(
      find.text('3 Buchungen und Zahlungen dieses Kontos liegen vor dem 01.01.2026. Sie zählen '
          'weiter im Haushalt, aber nicht zum Kontostand.'),
      findsOneWidget,
    );
    expect(_kaestchen(tester).value, isTrue);
    expect(_kaestchen(tester).onChanged, isNull);
    expect(
      find.text('Vorgabe in neuen Buchungen und Zahlungen. Um zu wechseln, mach ein anderes '
          'Konto zum Hauptkonto.'),
      findsOneWidget,
    );
    expect(find.text('Stand laut Kontoauszug am Ende des Vortags, hier am 31.12.2025.'),
        findsOneWidget);
    expect(find.textContaining('Kennzeichen'), findsNothing);

    await _tippe(tester, 'Anfangsdatum', '');
    expect(find.text('Stand laut Kontoauszug am Ende des Tags vor dem Anfangsdatum.'),
        findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('das Konto aus der Umstellung lässt sich frei bearbeiten', (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _oeffne(tester, KontoDialog(bisher: await _konto(tester, db, k.giro)));
    await _tippe(tester, 'Name', 'Giro Haupt');
    await _waehle(tester, 'Girokonto', 'Gemeinschaftskonto');
    await _waehle(tester, 'Gemeinsam', 'Jana');
    await _tippe(tester, 'Anfangsstand', '2.400,00');
    await _speichern(tester);
    expect(find.text('Konto bearbeiten'), findsNothing);

    final giro = await _konto(tester, db, k.giro);
    expect(giro.name, 'Giro Haupt');
    expect(giro.art, 'Gemeinschaftskonto');
    expect(giro.inhaber, 'Person 1');
    expect(giro.anfangsstand, closeTo(2400, 0.001));
    expect(giro.bestand, isTrue);
    expect(giro.hauptkonto, isTrue);
    await beendeApp(tester);
  });

  testWidgets('Konto aus der Umstellung ohne Anfangsstand: Band ohne Aktion', (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await tester.runAsync(() => (db.update(db.konten)..where((z) => z.id.equals(k.giro))).write(
        const KontenCompanion(anfangsstand: Value(null), anfangsstandAm: Value(null))));
    await tester.pumpAndSettle();
    await _oeffne(tester, KontoDialog(bisher: await _konto(tester, db, k.giro)));
    expect(
      find.text('Deine bisherigen Buchungen und Zahlungen stehen beim Konto „Giro Alltag“. Gib '
          'ihm den Namen deines Kontos und trag seinen Anfangsstand ein – leg dasselbe Konto '
          'nicht neu an, sonst erkennt der Kontoimport bereits erfasste Umsätze nicht wieder.'),
      findsOneWidget,
    );
    expect(find.textContaining('aus der Zeit vor den Konten'), findsNothing);
    expect(find.widgetWithText(TextButton, 'Bearbeiten'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('geänderter Anfangsstand: Band mit den Folgen für die Abgleiche',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _oeffne(tester, KontoDialog(bisher: await _konto(tester, db, k.giro)));
    expect(find.textContaining('Der rechnerische Stand ändert sich'), findsNothing);

    await _tippe(tester, 'Anfangsstand', '2.331,50');
    expect(
      find.text('Der rechnerische Stand ändert sich ab 01.01.2026 um -18,50$_e. Danach stimmen '
          '1 von 2 Abgleichen; 0 liegen vor dem Anfangsstand und zählen nicht mehr.'),
      findsOneWidget,
    );

    await _tippe(tester, 'Anfangsstand', '2.350,00');
    expect(find.textContaining('Der rechnerische Stand ändert sich'), findsNothing);
    await _tippe(tester, 'Anfangsdatum', '01.11.2026');
    expect(find.textContaining('Danach zählt kein Abgleich mehr: 2 liegen vor dem Anfangsstand.'),
        findsOneWidget);
    // Nichts ist gespeichert, solange niemand „Speichern“ drückt.
    expect((await _konto(tester, db, k.giro)).anfangsstandAm, DateTime.utc(2026));
    await beendeApp(tester);
  });

  testWidgets('ein vorgeschlagener Anfangsstand steht im Feld, gespeichert ist er nicht',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _oeffne(
      tester,
      KontoDialog(bisher: await _konto(tester, db, k.giro), anfangsstandVorschlag: 2331.50),
    );
    expect(find.widgetWithText(TextFormField, '2.331,50'), findsOneWidget);
    expect(find.textContaining('um -18,50$_e'), findsOneWidget);
    expect((await _konto(tester, db, k.giro)).anfangsstand, closeTo(2350, 0.001));
    await beendeApp(tester);
  });

  testWidgets('geschlossenes Konto: Kästchen gesperrt, Band, Anfangsdatum bis zum Schließtag',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _oeffne(tester, KontoDialog(bisher: await _konto(tester, db, k.karteAlt)));
    expect(_kaestchen(tester).value, isFalse);
    expect(_kaestchen(tester).onChanged, isNull);
    expect(find.text('Ein geschlossenes Konto kann nicht Hauptkonto sein.'), findsOneWidget);
    expect(
      find.text('Geschlossen am 31.03.2026. Über das Menü der Liste kannst du es wieder öffnen.'),
      findsOneWidget,
    );

    const spaetestens = 'Spätestens der 31.03.2026 – an dem Tag wurde das Konto geschlossen.';
    await _tippe(tester, 'Anfangsdatum', '01.04.2026');
    await _speichern(tester);
    expect(find.text(spaetestens), findsOneWidget);
    expect(find.text('Konto bearbeiten'), findsOneWidget);
    await _tippe(tester, 'Anfangsdatum', '31.03.2026');
    expect(find.text(spaetestens), findsNothing);
    await _speichern(tester);
    expect(find.text('Konto bearbeiten'), findsNothing);
    expect((await _konto(tester, db, k.karteAlt)).anfangsstandAm, DateTime.utc(2026, 3, 31));
    await beendeApp(tester);
  });

  testWidgets('ein gespeicherter Inhaber außerhalb der Auswahl bleibt stehen', (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await tester.runAsync(() => (db.update(db.konten)..where((z) => z.id.equals(k.tagesgeld)))
        .write(const KontenCompanion(inhaber: Value('Oma Ilse'))));
    await tester.pumpAndSettle();
    await _oeffne(tester, KontoDialog(bisher: await _konto(tester, db, k.tagesgeld)));
    expect(find.text('Oma Ilse'), findsOneWidget);
    await _tippe(tester, 'Notiz', 'Zinsen monatlich');
    await _speichern(tester);
    expect(find.text('Konto bearbeiten'), findsNothing);
    final tagesgeld = await _konto(tester, db, k.tagesgeld);
    expect(tagesgeld.inhaber, 'Oma Ilse');
    expect(tagesgeld.notiz, 'Zinsen monatlich');
    await beendeApp(tester);
  });
}
