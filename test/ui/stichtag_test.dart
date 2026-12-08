import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

/// Meldet der App, dass ihr Fenster den Fokus verliert oder wiederbekommt.
Future<void> _fenster(AppLifecycleState zustand) =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
      'flutter/lifecycle',
      const StringCodec().encodeMessage(zustand.toString()),
      (_) {},
    );

/// Das Fenster verliert den Fokus und kommt wieder nach vorn – zweimal
/// derselbe Zustand hintereinander käme bei der App nicht an.
Future<void> _wegUndWiederDa(WidgetTester tester) async {
  await _fenster(AppLifecycleState.inactive);
  await _fenster(AppLifecycleState.resumed);
  await tester.pumpAndSettle();
}

Finder _kopf(String tag) => find.text('Stichtag $tag · Planjahr 2026');

String _datumImDialog(WidgetTester tester) =>
    tester.widget<TextFormField>(find.widgetWithText(TextFormField, 'Datum')).controller!.text;

/// Eine Buchung, damit das Haushaltsbuch seine Zeitraumwahl zeigt.
Future<void> _eineBuchung(AppDatenbank db) =>
    db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 11, 5),
          beschreibung: 'Wocheneinkauf',
          kategorie: 'Lebensmittel',
          typ: buchungstypAusgabe,
          betrag: 50,
        ));

Future<void> _oeffneHaushaltsbuch(WidgetTester tester) async {
  await tester.tap(find.text('Haushaltsbuch'));
  await tester.pumpAndSettle();
}

/// Öffnet im Haushaltsbuch „Neue Buchung“, liest das vorgeschlagene Datum und
/// bricht wieder ab.
Future<String> _vorgabeNeueBuchung(WidgetTester tester) async {
  await tester.tap(find.text('Neue Buchung').first);
  await tester.pumpAndSettle();
  final datum = _datumImDialog(tester);
  await tester.tap(find.text('Abbrechen'));
  await tester.pumpAndSettle();
  return datum;
}

void main() {
  testWidgets('um Mitternacht springt der Stichtag von selbst weiter', (tester) async {
    var jetzt = DateTime(2026, 12, 3, 23, 59, 30);
    await starteApp(tester, uhr: () => jetzt);
    expect(_kopf('03.12.2026'), findsOneWidget);

    jetzt = DateTime(2026, 12, 4, 0, 0, 1);
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();

    expect(_kopf('04.12.2026'), findsOneWidget);
    expect(_kopf('03.12.2026'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('nach dem Standby zieht der Stundentakt den Stichtag nach', (tester) async {
    var jetzt = DateTime(2026, 12, 3, 8);
    await starteApp(tester, uhr: () => jetzt);
    expect(_kopf('03.12.2026'), findsOneWidget);

    // Der Rechner hat geschlafen: Für die App ist erst eine Stunde vergangen,
    // der Zeitgeber bis Mitternacht also noch lange nicht abgelaufen.
    jetzt = DateTime(2026, 12, 5, 7);
    await tester.pump(const Duration(hours: 1));
    await tester.pumpAndSettle();

    expect(_kopf('05.12.2026'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('kommt das Fenster wieder nach vorn, stimmt der Stichtag sofort', (tester) async {
    var jetzt = DateTime(2026, 12, 3, 8);
    await starteApp(tester, uhr: () => jetzt);

    // Am selben Tag ändert der Wechsel des Fensters nichts.
    jetzt = DateTime(2026, 12, 3, 23, 30);
    await _wegUndWiederDa(tester);
    expect(_kopf('03.12.2026'), findsOneWidget);

    jetzt = DateTime(2026, 12, 4, 7, 30);
    await _fenster(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    // Solange das Fenster hinten liegt, prüft niemand.
    expect(_kopf('03.12.2026'), findsOneWidget);
    await _fenster(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(_kopf('04.12.2026'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('war das Fenster über Nacht minimiert, stimmt der Stichtag beim Wiederkommen',
      (tester) async {
    var jetzt = DateTime(2026, 12, 3, 22);
    await starteApp(tester, uhr: () => jetzt);

    // Minimiert zeichnet die App nichts: Was Zeitgeber und Stundentakt in der
    // Nacht anstoßen, kommt erst mit dem nächsten Bild auf den Schirm.
    await _fenster(AppLifecycleState.inactive);
    await _fenster(AppLifecycleState.hidden);
    jetzt = DateTime(2026, 12, 4, 7);
    await tester.pump(const Duration(hours: 9));

    await _fenster(AppLifecycleState.inactive);
    await _fenster(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(_kopf('04.12.2026'), findsOneWidget);
    expect(_kopf('03.12.2026'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('wird die Uhr zurückgestellt, geht der Stichtag mit zurück', (tester) async {
    var jetzt = DateTime(2026, 12, 3, 8);
    await starteApp(tester, uhr: () => jetzt);

    jetzt = DateTime(2026, 12, 2, 20);
    await _wegUndWiederDa(tester);

    expect(_kopf('02.12.2026'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('eine neue Buchung ist nach dem Tageswechsel mit dem neuen Tag vorbelegt',
      (tester) async {
    var jetzt = DateTime(2026, 12, 3, 23, 59, 30);
    await starteApp(tester, uhr: () => jetzt);

    jetzt = DateTime(2026, 12, 4, 0, 0, 1);
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buchung erfassen'));
    await tester.pumpAndSettle();

    expect(find.text('Neue Buchung'), findsOneWidget);
    expect(_datumImDialog(tester), '04.12.2026');
    await beendeApp(tester);
  });

  testWidgets('ein Dialog, der über Mitternacht offen bleibt, behält sein Datum', (tester) async {
    var jetzt = DateTime(2026, 12, 3, 23, 59, 30);
    await starteApp(tester, uhr: () => jetzt);
    await tester.tap(find.text('Buchung erfassen'));
    await tester.pumpAndSettle();
    expect(_datumImDialog(tester), '03.12.2026');

    jetzt = DateTime(2026, 12, 4, 0, 0, 1);
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();

    // Dahinter rechnet das Dashboard schon mit dem neuen Tag.
    expect(_kopf('04.12.2026'), findsOneWidget);
    expect(_datumImDialog(tester), '03.12.2026');
    await beendeApp(tester);
  });

  testWidgets('bleibt das Haushaltsbuch über den Monatswechsel offen, schlägt es den neuen Tag vor',
      (tester) async {
    var jetzt = DateTime(2026, 11, 30, 23, 59, 30);
    await starteApp(tester, vorbereiten: _eineBuchung, uhr: () => jetzt);
    await _oeffneHaushaltsbuch(tester);
    expect(await _vorgabeNeueBuchung(tester), '30.11.2026');

    jetzt = DateTime(2026, 12, 1, 0, 0, 1);
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();

    // Die Ansicht selbst bleibt beim gezeigten Monat stehen.
    expect(find.textContaining('November 2026 · Einnahmen'), findsOneWidget);
    expect(await _vorgabeNeueBuchung(tester), '01.12.2026');
    await beendeApp(tester);
  });

  testWidgets(
      'nach bewusstem Blättern schlägt das Haushaltsbuch den Ersten des Monats vor, '
      'zurück im heutigen Monat wieder den Tag', (tester) async {
    var jetzt = DateTime(2026, 11, 30, 23, 59, 30);
    await starteApp(tester, vorbereiten: _eineBuchung, uhr: () => jetzt);
    await _oeffneHaushaltsbuch(tester);
    await tester.tap(find.byTooltip('Zurück'));
    await tester.pumpAndSettle();
    expect(await _vorgabeNeueBuchung(tester), '01.10.2026');

    await tester.tap(find.byTooltip('Weiter'));
    await tester.pumpAndSettle();
    expect(await _vorgabeNeueBuchung(tester), '30.11.2026');

    jetzt = DateTime(2026, 12, 1, 0, 0, 1);
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();

    // Zurück in den Monat mit dem heutigen Tag geblättert: Die Vorgabe folgt
    // dem Tageswechsel.
    expect(await _vorgabeNeueBuchung(tester), '01.12.2026');
    await tester.tap(find.byTooltip('Weiter'));
    await tester.pumpAndSettle();
    expect(await _vorgabeNeueBuchung(tester), '01.12.2026');
    await beendeApp(tester);
  });

  testWidgets('auch im ganzen Jahr schlägt das Haushaltsbuch nach Silvester den neuen Tag vor',
      (tester) async {
    var jetzt = DateTime(2026, 12, 31, 23, 59, 30);
    await starteApp(tester, vorbereiten: _eineBuchung, uhr: () => jetzt);
    await _oeffneHaushaltsbuch(tester);
    await tester.tap(find.text('Ganzes Jahr'));
    await tester.pumpAndSettle();
    expect(await _vorgabeNeueBuchung(tester), '31.12.2026');

    jetzt = DateTime(2027, 1, 1, 0, 0, 1);
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();

    expect(find.textContaining('2026 · Einnahmen'), findsOneWidget);
    expect(await _vorgabeNeueBuchung(tester), '01.01.2027');

    // Erst wer selbst ins alte Jahr blättert, bekommt dessen Ersten.
    await tester.tap(find.byTooltip('Zurück'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2025 · Einnahmen'), findsOneWidget);
    expect(await _vorgabeNeueBuchung(tester), '01.12.2025');
    await beendeApp(tester);
  });

  testWidgets('mit festem Stichtag ändert sich nichts', (tester) async {
    await starteApp(tester);

    await tester.pump(const Duration(days: 2));
    await _wegUndWiederDa(tester);

    expect(_kopf('03.12.2026'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('mit der App endet auch der Beobachter des Fensters', (tester) async {
    // Ein vergessener Beobachter fiele sonst nicht auf: Er bliebe bei Flutter
    // angemeldet und liefe nach dem Ende der App nur ins Leere.
    final offen = <Object>{};
    void merken(ObjectEvent ereignis) {
      if (ereignis.object is! AppLifecycleListener) return;
      if (ereignis is ObjectCreated) offen.add(ereignis.object);
      if (ereignis is ObjectDisposed) offen.remove(ereignis.object);
    }

    FlutterMemoryAllocations.instance.addListener(merken);
    addTearDown(() => FlutterMemoryAllocations.instance.removeListener(merken));

    await starteApp(tester);
    expect(offen, isNotEmpty);
    await beendeApp(tester);

    expect(offen, isEmpty);
  });
}
