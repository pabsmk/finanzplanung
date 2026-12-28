import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/zaehler/wohnungen_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_screen.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../data/erste_wohnung.dart';
import '../fixtures/finanzmappe.dart';
import 'abrechnungen_daten.dart';
import 'mappe_daten.dart';
import 'test_app.dart';

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);
Finder _chip(String text) => find.widgetWithText(AuswahlChip, text);
String _inhalt(WidgetTester tester, Finder feld) =>
    tester.widget<TextFormField>(feld).controller!.text;

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _oeffne(WidgetTester tester, [String? bereich]) async {
  await _tippe(tester, find.text('Zähler & Nebenkosten'));
  if (bereich != null) await _tippe(tester, _chip(bereich));
}

List<(String, String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte)))
        (k.bezeichnung, k.wert, k.zusatz),
    ];

int _status(WidgetTester tester, String text) => tester
    .widgetList<StatusChip>(find.byType(StatusChip))
    .where((c) => c.text == text)
    .length;

bool _gesperrt<T extends ButtonStyleButton>(WidgetTester tester, String text) =>
    tester.widget<T>(find.widgetWithText(T, text)).onPressed == null;

/// Hält das Speichern eines Zählers an, bis [frei] fertig ist.
class _LangsamesAnlegen extends ZaehlerRepository {
  _LangsamesAnlegen(super.db, this.frei);

  final Completer<void> frei;

  @override
  Future<int> speichereZaehler(ZaehlerCompanion daten, {int? id}) async {
    await frei.future;
    return super.speichereZaehler(daten, id: id);
  }
}

/// Hält das Löschen an, bis [frei] fertig ist.
class _LangsamesLoeschen extends ZaehlerRepository {
  _LangsamesLoeschen(super.db, this.frei);

  final Completer<void> frei;

  @override
  Future<void> loeschePreisstand(int id) async {
    await frei.future;
    await super.loeschePreisstand(id);
  }

  @override
  Future<void> loescheLieferung(int id) async {
    await frei.future;
    await super.loescheLieferung(id);
  }
}

void main() {
  final mappe = Finanzmappe.laden();
  final zaehler = mappe.zeilen('tblZaehler');
  double zahl(Object? wert) => (wert as num).toDouble();
  double summe(String spalte) => zaehler.fold(0, (s, z) => s + zahl(z[spalte]));

  /// Anteil des Strom-Grundpreises (12,50 € im Monat) für [tage] Tage in 2026.
  double grundpreis(int tage) => 150 * tage / 365;

  testWidgets('zeigt die Zähler der Mappe mit Prognose und Status', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    expect(_kennzahlen(tester), [
      ('Abschläge im Jahr', euro(summe('Abschläge Jahr')), '3 Zähler'),
      ('Kosten laut Prognose', euro(summe('Prognose Jahreskosten')), 'Verbrauch hochgerechnet'),
      ('Erwartetes Ergebnis', euroMitVorzeichen(summe('Prognose Ergebnis')), 'Nachzahlung'),
      ('Nächste Ablesung', '05.01.2027', 'Strom Haushalt'),
    ]);
    // 2.880 € Abschläge gegen 3.066,48 € Kosten: 186,48 € Nachzahlung.
    expect(euroMitVorzeichen(summe('Prognose Ergebnis')), startsWith('-186,48'));

    final strom = zaehler.first;
    expect(find.text('Strom · 1EBZ0100123456'), findsOneWidget);
    expect(find.text('46.585 kWh'), findsOneWidget);
    expect(find.text('am 01.12.2026'), findsNWidgets(3));
    expect(find.text('2.742 kWh'), findsOneWidget);
    expect(find.text(euro(zahl(strom['Prognose Jahreskosten']))), findsOneWidget);
    expect(find.text('Abschläge ${euro(1140)}'), findsOneWidget);
    expect(find.text(euroMitVorzeichen(zahl(strom['Prognose Ergebnis']))), findsOneWidget);
    expect(_status(tester, 'Guthaben erwartet'), 1);
    expect(_status(tester, 'Nachzahlung erwartet'), 2);

    // Verbrauch je Monat mit Jahressumme und Kosten samt anteiligem Grundpreis:
    // 1.375 kWh zu 0,32 € und 183 Tage Grundpreis.
    expect(find.text('Verbrauch je Monat 2026'), findsOneWidget);
    expect(find.text('Strom Haushalt (kWh)'), findsOneWidget);
    expect(find.text('1.375'), findsOneWidget);
    expect(find.text(euroGanz(440 + grundpreis(183))), findsOneWidget);
    expect(find.text('1.050'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Ablesungen: Verbrauch seit der vorherigen, Filter und neue Ablesung',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Ablesungen');

    // Ablesung vom 01.07.: 208 kWh in 30 Tagen zu 0,32 €, dazu 30 Tage Grundpreis.
    expect(find.text('45.418 kWh'), findsOneWidget);
    expect(find.text('208 kWh'), findsOneWidget);
    expect(find.text(euro(66.56 + grundpreis(30))), findsOneWidget);
    expect(find.text('Zählerstand bei Abrechnungsbeginn'), findsWidgets);
    expect(find.textContaining('nach Tagen aufgeteilt'), findsOneWidget);

    // Nur Gas: Die anderen Namen stehen dann nur noch auf ihren Filtern.
    await _tippe(tester, _chip('Gas Heizung'));
    expect(find.text('Kaltwasser'), findsOneWidget);
    expect(find.text('16.370 m³'), findsOneWidget);
    await _tippe(tester, _chip('Alle Zähler'));

    await _tippe(tester, find.text('Neue Ablesung'));
    expect(find.text('Ablesung erfassen'), findsOneWidget);
    // Vorbelegt mit dem Stichtag und dem ersten Zähler.
    expect(_inhalt(tester, _feld('Datum')), '03.12.2026');
    // Unter dem Stand steht die vorige Ablesung.
    expect(find.text('davor: 46.585 kWh am 01.12.2026'), findsOneWidget);
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
    await tester.enterText(_feld('Zählerstand'), '46.600');
    await tester.pumpAndSettle();
    expect(
      find.text('Seit dem 01.12.2026: 15 kWh in 2 Tagen, 7,5 kWh pro Tag. '
          'Bisher im Schnitt 7,51 kWh pro Tag.'),
      findsOneWidget,
    );
    // Nichts Auffälliges: gespeichert wird ohne Rückfrage.
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Ablesung trotzdem speichern?'), findsNothing);

    // 15 kWh in zwei Tagen seit dem 01.12.
    expect(find.text('46.600 kWh'), findsOneWidget);
    expect(find.text('15 kWh'), findsOneWidget);
    expect(find.text('7,5 kWh'), findsOneWidget);
    // Die nächste Ablesung des Stromzählers rückt auf den 07.01.; früher dran ist jetzt Kaltwasser.
    expect(_kennzahlen(tester).last, ('Nächste Ablesung', '05.01.2027', 'Kaltwasser'));

    await _tippe(tester, find.text('Neue Ablesung'));
    await tester.enterText(_feld('Zählerstand'), '46.610');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Für diesen Tag gibt es schon eine Ablesung'), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));

    await _tippe(tester, find.text('46.600 kWh'));
    expect(find.text('Ablesung bearbeiten'), findsOneWidget);
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Ablesung löschen?'), findsOneWidget);
    expect(
      find.text('Die Ablesung vom 03.12.2026 für „Strom Haushalt“ (46.600 kWh) wird gelöscht.'),
      findsOneWidget,
    );
    // Abgebrochen bleibt die Ablesung.
    await _tippe(tester, find.text('Abbrechen').last);
    expect(find.text('Ablesung löschen?'), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.text('46.600 kWh'), findsOneWidget);

    await _tippe(tester, find.text('46.600 kWh'));
    await _tippe(tester, find.text('Löschen'));
    await _tippe(tester, find.text('Löschen').last);
    expect(find.text('46.600 kWh'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('Ablesung: Rückfrage bei sinkendem Stand und beim Vielfachen – speichern geht '
      'trotzdem',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Ablesungen');

    await _tippe(tester, find.text('Neue Ablesung'));
    await tester.enterText(_feld('Zählerstand'), '4.660');
    await tester.pumpAndSettle();
    // Unter dem vorigen Stand gibt es keinen Fußtext – gewarnt wird beim Speichern.
    expect(find.textContaining('Seit dem'), findsNothing);
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Ablesung trotzdem speichern?'), findsOneWidget);
    expect(
      find.text('Der Stand liegt unter dem vom 01.12.2026 (46.585 kWh). Wurde der Zähler '
          'getauscht, erfasse zuerst die Ablesung vom Tag des Wechsels.'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Abbrechen').last);
    expect(find.text('Ablesung trotzdem speichern?'), findsNothing);
    expect(find.text('Ablesung erfassen'), findsOneWidget);

    // Nachgetragen: Mitte November kann der Stand nicht über dem vom 01.12. liegen.
    await tester.enterText(_feld('Datum'), '15.11.2026');
    await tester.enterText(_feld('Zählerstand'), '46.590');
    await tester.pumpAndSettle();
    expect(find.text('davor: 46.312 kWh am 01.11.2026'), findsOneWidget);
    await _tippe(tester, find.text('Speichern'));
    expect(
      find.text('Die nächste Ablesung vom 01.12.2026 (46.585 kWh) liegt unter diesem Stand.'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Abbrechen').last);

    // Ein einzelner Tag steht in der Einzahl da.
    await tester.enterText(_feld('Datum'), '02.12.2026');
    await tester.pumpAndSettle();
    expect(
      find.text('Seit dem 01.12.2026: 5 kWh in 1 Tag, 5 kWh pro Tag. '
          'Bisher im Schnitt 7,51 kWh pro Tag.'),
      findsOneWidget,
    );

    await tester.enterText(_feld('Datum'), '03.12.2026');
    await tester.enterText(_feld('Zählerstand'), '56.600');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Ablesung trotzdem speichern?'), findsOneWidget);
    expect(
      find.text('5.007,5 kWh pro Tag seit dem 01.12.2026 – rund 666-mal so viel wie bisher '
          '(7,51 kWh pro Tag).'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Trotzdem speichern'));
    expect(find.text('Ablesung erfassen'), findsNothing);
    expect(find.text('56.600 kWh'), findsOneWidget);

    // Nur die Notiz geändert: keine neue Rückfrage.
    await _tippe(tester, find.text('56.600 kWh'));
    expect(find.text('Ablesung bearbeiten'), findsOneWidget);
    await tester.enterText(_feld('Notiz'), 'nachgesehen');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Ablesung trotzdem speichern?'), findsNothing);
    expect(find.text('Ablesung bearbeiten'), findsNothing);
    expect(find.text('nachgesehen'), findsOneWidget);

    // Verglichen wird ohne die bearbeitete Ablesung selbst; mit geändertem
    // Stand fragt die App wieder nach.
    await _tippe(tester, find.text('56.600 kWh'));
    expect(find.text('davor: 46.585 kWh am 01.12.2026'), findsOneWidget);
    expect(find.textContaining('Seit dem 01.12.2026: 10.015 kWh in 2 Tagen'), findsOneWidget);
    await tester.enterText(_feld('Zählerstand'), '4.660');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Ablesung trotzdem speichern?'), findsOneWidget);
    expect(find.textContaining('liegt unter dem vom 01.12.2026 (46.585 kWh)'), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen').last);
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.text('56.600 kWh'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Zähler anlegen – die Preise folgen gleich – und löschen; Termin zur Ablesung',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    await _tippe(tester, find.text('Neuer Zähler'));
    expect(find.text('Neuer Zähler oder Vorrat'), findsOneWidget);
    await tester.enterText(_feld('Zähler oder Vorrat'), 'Kaltwasser');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Diesen Namen gibt es schon'), findsOneWidget);

    await tester.enterText(_feld('Zähler oder Vorrat'), 'Warmwasser');
    await _tippe(tester, find.widgetWithText(DropdownButtonFormField<String>, 'Medium'));
    await _tippe(tester, find.text('Wasser').last);
    // Die Einheit folgt dem Medium.
    expect(_inhalt(tester, _feld('Einheit des Zählers')), 'm³');
    await _tippe(tester, find.text('Speichern'));

    // Ein neuer Zähler hat noch keinen Preis: Der Dialog dafür öffnet sich
    // mit den Bestandteilen, die für Wasser üblich sind.
    expect(find.text('Neuer Preisstand'), findsOneWidget);
    expect(
      [for (final f in tester.widgetList<TextFormField>(_feld('Bezeichnung'))) f.controller!.text],
      ['Trinkwasser', 'Abwasser', 'Grundpreis'],
    );
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Bitte eine Zahl angeben'), findsNWidgets(3));
    await tester.enterText(_feld('Betrag').at(0), '2,10');
    await tester.enterText(_feld('Betrag').at(1), '2,40');
    await tester.enterText(_feld('Betrag').at(2), '96');
    await tester.enterText(_feld('Abschlag'), '20');
    await tester.pumpAndSettle();
    expect(
      find.text('Entspricht 4,50 €/m³ und ${euro(96)} Grundpreis im Jahr.'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Speichern'));

    expect(find.text('Warmwasser'), findsOneWidget);
    expect(_status(tester, 'Noch keine Ablesung'), 1);
    expect(_kennzahlen(tester).first,
        ('Abschläge im Jahr', euro(summe('Abschläge Jahr') + 240), '4 Zähler'));

    await _tippe(tester, find.text('Warmwasser'));
    expect(find.text('Zähler bearbeiten'), findsOneWidget);
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Zähler löschen?'), findsOneWidget);
    expect(find.text('„Warmwasser“ wird gelöscht – mit 1 Preisstand.'), findsOneWidget);
    await _tippe(tester, find.text('Löschen').last);
    expect(find.text('Warmwasser'), findsNothing);

    await _tippe(tester, find.text('Termine & Fristen'));
    await tester.enterText(find.byType(TextField).first, 'Zählerablesung');
    await tester.pumpAndSettle();
    expect(find.text('Zählerablesung: Strom Haushalt'), findsOneWidget);
    expect(find.text('05.01.2027'), findsNWidgets(3));
    // Ein Klick auf den Termin führt zum Modul.
    await _tippe(tester, find.text('Zählerablesung: Strom Haushalt'));
    expect(find.text('Neuer Zähler'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Preise: ein neuer Preisstand gilt ab seinem Tag, die früheren bleiben stehen',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Preise');
    final verbrauch = zahl(zaehler.first['Prognose Jahresverbrauch']);

    // Der Tarif der Mappe ist je Zähler der erste Preisstand.
    expect(find.text('0,32 €/kWh'), findsOneWidget);
    expect(find.text('erster Preis'), findsNWidgets(3));
    expect(find.text(euro(12.5)), findsOneWidget);
    expect(find.text('pro Monat'), findsNWidgets(6));
    expect(_status(tester, 'Aktuell'), 3);

    await _tippe(tester, find.widgetWithText(FilledButton, 'Neuer Preisstand'));
    // Vorbelegt mit dem bisherigen Preisstand des ersten Zählers, ab dem Stichtag.
    expect(_inhalt(tester, _feld('Gültig ab')), '03.12.2026');
    expect(_inhalt(tester, _feld('Betrag').first), '0,32');
    expect(_inhalt(tester, _feld('Abschlag')), '95');
    await tester.enterText(_feld('Gültig ab'), '01.01.2027');
    await tester.enterText(_feld('Betrag').first, '0,36');
    await tester.enterText(_feld('Abschlag'), '105');
    await tester.pumpAndSettle();
    // 4 ct mehr bei 2.742 kWh im Jahr.
    expect(
      find.textContaining('rund ${euroGanz(0.04 * verbrauch)} mehr im Jahr als bisher'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Speichern'));

    // Der alte Preis gilt weiter, bis der neue beginnt.
    expect(_status(tester, 'Aktuell'), 3);
    expect(_status(tester, 'Künftig'), 1);
    expect(find.text('0,32 €/kWh'), findsOneWidget);
    expect(find.text('0,36 €/kWh'), findsOneWidget);
    expect(find.text(prozentMitVorzeichen(0.125)), findsOneWidget);
    expect(find.text(euroMitVorzeichen(0.04 * verbrauch)), findsOneWidget);
    // Fünf der zwölf Abschläge des Abrechnungsjahres ab Juni fallen ins neue Jahr.
    expect(_kennzahlen(tester).first.$2, euro(summe('Abschläge Jahr') + 5 * 10));

    // Je Zähler beginnt an einem Tag nur ein Preisstand.
    await _tippe(tester, find.widgetWithText(FilledButton, 'Neuer Preisstand'));
    expect(_inhalt(tester, _feld('Betrag').first), '0,36');
    await tester.enterText(_feld('Gültig ab'), '01.01.2027');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Für diesen Tag gibt es schon einen Preisstand'), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));

    // Die Erhöhung steht bei den Terminen: ablesen und Sonderkündigung prüfen.
    await _tippe(tester, find.text('Termine & Fristen'));
    await tester.enterText(find.byType(TextField).first, 'Strom Haushalt');
    await tester.pumpAndSettle();
    expect(find.text('Zählerstand zum Preiswechsel ablesen: Strom Haushalt'), findsOneWidget);
    expect(find.text('01.01.2027'), findsOneWidget);
    expect(find.text('Sonderkündigung wegen Preiserhöhung prüfen: Strom Haushalt'), findsOneWidget);
    // Die Kündigung ist jetzt der nächste Termin und steht auch in der Kennzahl.
    expect(find.text('31.12.2026'), findsNWidgets(2));

    // Rückwirkend: ab dem 01.09.2026 schon 0,40 €.
    await _oeffne(tester, 'Preise');
    await _tippe(tester, find.widgetWithText(FilledButton, 'Neuer Preisstand'));
    await tester.enterText(_feld('Gültig ab'), '01.09.2026');
    await tester.enterText(_feld('Betrag').first, '0,40');
    await _tippe(tester, find.text('Speichern'));
    expect(_status(tester, 'bis 31.08.2026'), 1);
    expect(find.text('0,40 €/kWh'), findsOneWidget);

    // Die Ablesungen davor kosten weiter den alten Preis, die danach den neuen.
    await _tippe(tester, _chip('Ablesungen'));
    expect(find.text(euro(66.56 + grundpreis(30))), findsOneWidget);
    expect(find.text(euro(232 * 0.40 + grundpreis(30))), findsOneWidget);

    // Einen Preisstand zu löschen lässt wieder den davor gelten.
    await _tippe(tester, _chip('Preise'));
    await _tippe(tester, find.text('0,40 €/kWh'));
    expect(find.text('Preisstand bearbeiten'), findsOneWidget);
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Preisstand löschen?'), findsOneWidget);
    await _tippe(tester, find.text('Löschen').last);
    expect(find.text('0,40 €/kWh'), findsNothing);
    expect(_status(tester, 'Aktuell'), 3);
    await beendeApp(tester);
  });

  group('ein beim Löschen geöffneter Kalender hält den Dialog nicht offen:', () {
    /// Löscht im offenen Dialog, öffnet dabei den Kalender und gibt dann frei.
    Future<void> loesche(WidgetTester tester, Completer<void> frei) async {
      await _tippe(tester, find.text('Löschen'));
      await _tippe(tester, find.text('Löschen').last);
      await _tippe(tester, find.byTooltip('Kalender öffnen').first);
      expect(find.byType(DatePickerDialog), findsOneWidget);
      frei.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(Dialog), findsNothing);
    }

    testWidgets('Preisstand', (tester) async {
      final frei = Completer<void>();
      final db = await starteApp(tester, vorbereiten: ladeMappe, ueberschreiben: [
        zaehlerRepositoryProvider
            .overrideWith((ref) => _LangsamesLoeschen(ref.watch(datenbankProvider), frei)),
      ]);
      await _oeffne(tester, 'Preise');
      await _tippe(tester, find.text('0,32 €/kWh'));
      await loesche(tester, frei);

      // Offen schriebe „Speichern“ Preisbestandteile ohne ihren Preisstand.
      expect(find.text('0,32 €/kWh'), findsNothing);
      final staende = (await tester.runAsync(() => db.select(db.preisstaende).get()))!;
      final teile = (await tester.runAsync(() => db.select(db.preisbestandteile).get()))!;
      expect(staende, hasLength(2));
      expect({for (final t in teile) t.preisstandId}, {for (final s in staende) s.id});
      await beendeApp(tester);
    });

    testWidgets('Lieferung', (tester) async {
      final frei = Completer<void>();
      final db = await starteApp(tester, vorbereiten: (db) async {
        final tank = await db.into(db.zaehler).insert(ZaehlerCompanion(
              name: const Value('Öltank'),
              medium: const Value('Heizöl'),
              zaehlernummer: const Value(''),
              istVorrat: const Value(true),
              einheit: const Value('l'),
              abrechnungseinheit: const Value(''),
              preisInCent: const Value(false),
              objektId: Value(await ersteWohnung(db)),
            ));
        await db.into(db.lieferungen).insert(LieferungenCompanion.insert(
              zaehlerId: tank,
              datum: DateTime.utc(2026, 3, 1),
              menge: 2000,
              betrag: 1800,
            ));
      }, ueberschreiben: [
        zaehlerRepositoryProvider
            .overrideWith((ref) => _LangsamesLoeschen(ref.watch(datenbankProvider), frei)),
      ]);
      await _oeffne(tester, 'Lieferungen');
      await _tippe(tester, find.text('2.000 l'));
      await tester.enterText(_feld('Bestand danach'), '2800');
      await loesche(tester, frei);

      // Offen trüge „Speichern“ den Bestand der gelöschten Lieferung noch als
      // Ablesung ein.
      expect(await tester.runAsync(() => db.select(db.lieferungen).get()), isEmpty);
      expect(await tester.runAsync(() => db.select(db.zaehlerstaende).get()), isEmpty);
      await beendeApp(tester);
    });
  });

  for (final (fall, vorrat, kalender) in [
    ('neuer Zähler, Auswahl', false, false),
    ('neuer Zähler, Kalender', false, true),
    ('neuer Vorrat, Auswahl', true, false),
  ]) {
    testWidgets('was beim Speichern aufgeht, hält den Dialog nicht offen: $fall', (tester) async {
      final frei = Completer<void>();
      final db = await starteApp(tester, vorbereiten: ladeMappe, ueberschreiben: [
        zaehlerRepositoryProvider
            .overrideWith((ref) => _LangsamesAnlegen(ref.watch(datenbankProvider), frei)),
      ]);
      await _oeffne(tester);
      await _tippe(tester, find.text('Neuer Zähler'));
      await tester.enterText(_feld('Zähler oder Vorrat'), 'Keller');
      final medium = find.widgetWithText(DropdownButtonFormField<String>, 'Medium');
      if (vorrat) {
        await _tippe(tester, medium);
        await _tippe(tester, find.text('Heizöl').last);
      }
      await _tippe(tester, find.text('Speichern'));
      await _tippe(tester, kalender ? find.byTooltip('Kalender öffnen').first : medium);
      expect(
        ModalRoute.of(tester.element(_feld('Zähler oder Vorrat')))!.isCurrent,
        isFalse,
      );

      frei.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(DatePickerDialog), findsNothing);
      expect(find.text('Neuer Zähler oder Vorrat'), findsNothing);
      expect(await tester.runAsync(() => db.select(db.zaehler).get()), hasLength(4));
      // Nach dem ersten Preis fragt die App nur bei einem Zähler.
      expect(find.text('Neuer Preisstand'), vorrat ? findsNothing : findsOneWidget);
      expect(find.byType(Dialog), vorrat ? findsNothing : findsOneWidget);
      await beendeApp(tester);
    });
  }

  testWidgets('Vorrat: Lieferungen, Bestand, Durchschnittspreis und Reichweite', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    await _tippe(tester, find.text('Neuer Zähler'));
    await tester.enterText(_feld('Zähler oder Vorrat'), 'Öltank');
    await _tippe(tester, find.widgetWithText(DropdownButtonFormField<String>, 'Medium'));
    await _tippe(tester, find.text('Heizöl').last);
    // Art und Einheit folgen dem Medium: ein Vorrat in Litern.
    expect(_feld('Zählernummer'), findsNothing);
    expect(_inhalt(tester, _feld('Einheit')), 'l');
    await tester.enterText(_feld('Nachbestellen unter'), '500');
    await tester.enterText(_feld('Auswertung ab'), '01.01.2026');
    await tester.enterText(_feld('Bestand zu Beginn'), '1000');
    await _tippe(tester, find.text('Speichern'));

    // Ein Vorrat braucht keinen Preisstand – sein Preis kommt mit den Lieferungen.
    expect(find.text('Neuer Preisstand'), findsNothing);
    expect(find.text('Heizöl · Vorrat'), findsOneWidget);
    expect(_status(tester, 'Noch keine Ablesung'), 1);
    expect(_kennzahlen(tester).first.$3, '3 Zähler · 1 Vorrat');

    await _tippe(tester, _chip('Lieferungen'));
    expect(find.text('Noch keine Lieferungen erfasst.'), findsOneWidget);
    await _tippe(tester, find.text('Neue Lieferung'));
    await tester.enterText(_feld('Datum'), '01.03.2026');
    await tester.enterText(_feld('Menge'), '2000');
    await tester.enterText(_feld('Betrag'), '1800');
    await tester.enterText(_feld('Bestand danach'), '2800');
    await tester.pumpAndSettle();
    expect(find.textContaining('Entspricht 0,90 €/l.'), findsOneWidget);
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('2.000 l'), findsOneWidget);
    expect(find.text(euro(1800)), findsOneWidget);
    expect(find.text('0,90 €/l'), findsOneWidget);

    // Der Bestand nach der Lieferung steht als Ablesung da.
    await _tippe(tester, _chip('Ablesungen'));
    expect(find.text('2.800 l'), findsOneWidget);
    expect(find.text('nach Lieferung'), findsOneWidget);
    await _tippe(tester, _chip('Öltank'));
    // Der Bestand zu Beginn zählt wie eine Ablesung:
    // 1.000 + 2.000 − 2.800 = 200 l in 59 Tagen zu 0,90 €.
    expect(find.text('200 l'), findsOneWidget);
    expect(find.text('59'), findsOneWidget);
    expect(find.text(euro(200 * 0.9)), findsOneWidget);
    await _tippe(tester, find.text('Neue Ablesung'));
    // Ein Vorrat hat einen Bestand und keinen Zählerwechsel.
    expect(find.text('Zähler wurde an diesem Tag getauscht'), findsNothing);
    await tester.enterText(_feld('Datum'), '01.12.2026');
    await tester.pumpAndSettle();
    expect(find.text('davor: 2.800 l am 01.03.2026'), findsOneWidget);
    // Mehr da, als geliefert wurde: Die App fragt nach.
    await tester.enterText(_feld('Bestand'), '3500');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Ablesung trotzdem speichern?'), findsOneWidget);
    expect(
      find.text('Es ist mehr da als am 01.03.2026 (2.800 l), ohne dass dazwischen so viel '
          'geliefert wurde. Fehlt eine Lieferung?'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Abbrechen').last);
    await tester.enterText(_feld('Bestand'), '1330');
    await tester.pumpAndSettle();
    expect(
      find.text('Seit dem 01.03.2026: 1.470 l in 275 Tagen, 5,35 l pro Tag. '
          'Bisher im Schnitt 3,39 l pro Tag.'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Ablesung trotzdem speichern?'), findsNothing);
    // 2.800 − 1.330 = 1.470 l in 275 Tagen zu 0,90 €.
    expect(find.text('1.470 l'), findsOneWidget);
    expect(find.text('275'), findsOneWidget);
    expect(find.text(euro(1470 * 0.9)), findsOneWidget);

    // Nachgetragen: Im Juni kann nicht weniger da gewesen sein als im Dezember.
    await _tippe(tester, find.text('Neue Ablesung'));
    await tester.enterText(_feld('Datum'), '01.06.2026');
    await tester.enterText(_feld('Bestand'), '1300');
    await _tippe(tester, find.text('Speichern'));
    expect(
      find.text('Am 01.12.2026 (1.330 l) ist mehr da, als nach diesem Bestand und den '
          'Lieferungen möglich ist.'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Abbrechen').last);
    await _tippe(tester, find.text('Abbrechen'));

    // 1.670 l in 334 Tagen: 5 l am Tag, 1.825 l im Jahr zu 0,90 €. Am
    // Stichtag sind noch 1.320 l da – das reicht 264 Tage.
    await _tippe(tester, _chip('Zähler'));
    expect(find.text('1.330 l'), findsOneWidget);
    expect(find.text('1.825 l'), findsOneWidget);
    expect(find.text(euro(1825 * 0.9)), findsOneWidget);
    expect(find.text('Ø 0,90 €/l'), findsOneWidget);
    expect(_status(tester, 'Reicht bis 08/2027'), 1);
    final kennzahlen = _kennzahlen(tester);
    expect(kennzahlen[1].$2, euro(summe('Prognose Jahreskosten') + 1825 * 0.9));
    // Ein Vorrat hat keine Abschläge: Das Ergebnis betrifft nur die Zähler.
    expect(kennzahlen[2].$2, euroMitVorzeichen(summe('Prognose Ergebnis')));

    // Unter 500 l soll nachbestellt werden: in 164 Tagen.
    await _tippe(tester, find.text('Termine & Fristen'));
    await tester.enterText(find.byType(TextField).first, 'Öltank');
    await tester.pumpAndSettle();
    expect(find.text('Nachbestellen: Öltank'), findsOneWidget);
    expect(find.text('16.05.2027'), findsOneWidget);
    expect(find.text('Bestand ablesen: Öltank'), findsOneWidget);

    // Eine Lieferung zu löschen lässt den mit ihr gespeicherten Bestand stehen.
    await _oeffne(tester, 'Lieferungen');
    await _tippe(tester, find.text('2.000 l'));
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Lieferung löschen?'), findsOneWidget);
    expect(
      find.text('Die Lieferung vom 01.03.2026 für „Öltank“ (2.000 l, ${euro(1800)}) wird '
          'gelöscht. Ein Bestand, der mit ihr als Ablesung gespeichert wurde, bleibt stehen.'),
      findsOneWidget,
    );
    // Abgebrochen bleibt die Lieferung.
    await _tippe(tester, find.text('Abbrechen').last);
    expect(find.text('Lieferung löschen?'), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.text('2.000 l'), findsOneWidget);

    await _tippe(tester, find.text('2.000 l'));
    await _tippe(tester, find.text('Löschen'));
    await _tippe(tester, find.text('Löschen').last);
    expect(find.text('Noch keine Lieferungen erfasst.'), findsOneWidget);
    await _tippe(tester, _chip('Ablesungen'));
    expect(find.text('2.800 l'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Abrechnung festhalten: Vergleich mit der App, der Zähler wird umgestellt',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Abrechnungen');
    expect(find.text('Noch keine Abrechnung festgehalten.'), findsOneWidget);

    await _tippe(tester, find.text('Abrechnung festhalten'));
    // Vorbelegt mit dem laufenden Abrechnungsjahr des ersten Zählers.
    expect(_inhalt(tester, _feld('Zeitraum von')), '01.06.2026');
    expect(_inhalt(tester, _feld('bis')), '31.05.2027');
    expect(_inhalt(tester, _feld('Stand zu Beginn')), '45.210');
    await tester.enterText(_feld('bis'), '30.11.2026');
    await tester.enterText(_feld('Stand am Ende'), '46585');
    await tester.pumpAndSettle();
    // 1.375 kWh zu 0,32 €, 183 Tage Grundpreis, sechs Abschläge zu 95 €.
    final lautApp = 440 + grundpreis(183);
    expect(
      find.text('Nachgerechnet: 1.375 kWh in 183 Tagen, Kosten ${euro(lautApp)}, Abschläge '
          '${euro(570)}. Danach: Guthaben ${euro(570 - lautApp)}.'),
      findsOneWidget,
    );
    await tester.enterText(_feld('Kosten laut Abrechnung'), '520');
    await tester.enterText(_feld('Gezahlte Abschläge'), '570');
    await _tippe(tester, find.text('Speichern'));

    expect(find.text('01.06.2026 – 30.11.2026'), findsOneWidget);
    expect(find.text('1.375 kWh'), findsOneWidget);
    expect(find.text('183 Tage'), findsOneWidget);
    expect(find.text('gezahlt'), findsOneWidget);
    expect(find.text(euro(520)), findsOneWidget);
    expect(find.text('nachgerechnet ${euro(lautApp)}'), findsOneWidget);
    expect(find.text(euroMitVorzeichen(50)), findsOneWidget);
    expect(_status(tester, 'Guthaben'), 1);

    // Der Endstand steht als Ablesung da …
    await _tippe(tester, _chip('Ablesungen'));
    expect(find.text('Jahresabrechnung'), findsOneWidget);
    expect(find.text('46.585 kWh'), findsNWidgets(2));
    // … und das nächste Abrechnungsjahr beginnt am Tag danach mit dem Endstand.
    await _tippe(tester, _chip('Zähler'));
    await _tippe(tester, find.text('Strom · 1EBZ0100123456'));
    expect(_inhalt(tester, _feld('Abrechnungsbeginn')), '01.12.2026');
    expect(_inhalt(tester, _feld('Stand bei Beginn')), '46.585');
    await _tippe(tester, find.text('Abbrechen'));

    // Gelöscht beginnt das Abrechnungsjahr wieder mit dem Zeitraum der Abrechnung.
    await _tippe(tester, _chip('Abrechnungen'));
    await _tippe(tester, find.text('01.06.2026 – 30.11.2026'));
    expect(find.text('Abrechnung bearbeiten'), findsOneWidget);
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Abrechnung löschen?'), findsOneWidget);
    await _tippe(tester, find.text('Löschen').last);
    expect(find.text('Noch keine Abrechnung festgehalten.'), findsOneWidget);
    await _tippe(tester, _chip('Zähler'));
    await _tippe(tester, find.text('Strom · 1EBZ0100123456'));
    expect(_inhalt(tester, _feld('Abrechnungsbeginn')), '01.06.2026');
    expect(_inhalt(tester, _feld('Stand bei Beginn')), '45.210');
    await beendeApp(tester);
  });

  testWidgets('Gutschrift mindert die Kosten; ein Zählerwechsel unterbricht den Verbrauch nicht',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Preise');

    expect(find.text('Noch keine Boni oder Gutschriften erfasst.'), findsOneWidget);
    await _tippe(tester, find.text('Gutschrift erfassen'));
    await tester.enterText(_feld('Betrag'), '50');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Pflichtfeld'), findsOneWidget);
    await tester.enterText(_feld('Bezeichnung'), 'Neukundenbonus');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Neukundenbonus'), findsOneWidget);
    // Der Bonus fällt ins Abrechnungsjahr des Stromzählers.
    expect(_kennzahlen(tester)[1].$2, euro(summe('Prognose Jahreskosten') - 50));
    expect(_kennzahlen(tester)[2].$2, euroMitVorzeichen(summe('Prognose Ergebnis') + 50));

    // Am Stichtag wird der Stromzähler getauscht: alt 46.600, neu ab 0.
    await _tippe(tester, _chip('Ablesungen'));
    await _tippe(tester, find.text('Neue Ablesung'));
    await tester.enterText(_feld('Zählerstand'), '46.600');
    await _tippe(tester, find.text('Zähler wurde an diesem Tag getauscht'));
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
    await tester.enterText(_feld('Anfangsstand des neuen Zählers'), '0');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Zählerwechsel · neu ab 0 kWh'), findsOneWidget);

    // Eine Woche später zeigt der neue Zähler 35 kWh: 5 kWh am Tag.
    await _tippe(tester, find.text('Neue Ablesung'));
    await tester.enterText(_feld('Datum'), '10.12.2026');
    await tester.pumpAndSettle();
    expect(find.text('davor: 0 kWh am 03.12.2026 (neuer Zähler)'), findsOneWidget);
    await tester.enterText(_feld('Zählerstand'), '35');
    await _tippe(tester, find.text('Speichern'));
    // Der 10.12. liegt nach dem Stichtag – die App fragt nach, sperrt aber nicht.
    expect(find.text('Ablesung trotzdem speichern?'), findsOneWidget);
    expect(find.text('Das Datum liegt in der Zukunft.'), findsOneWidget);
    await _tippe(tester, find.text('Trotzdem speichern'));
    expect(find.text('35 kWh'), findsNWidgets(2));
    expect(find.text('5 kWh'), findsOneWidget);

    // Beim Zähler steht der Stand des neuen; die Hochrechnung läuft weiter:
    // 1.425 kWh in 192 Tagen seit dem 01.06.
    await _tippe(tester, _chip('Zähler'));
    expect(find.text('35 kWh'), findsOneWidget);
    expect(find.text('am 10.12.2026'), findsOneWidget);
    expect(find.text(mengeGanz(1425 / 192 * 365)), findsOneWidget);

    // Wer die Ablesung vom Wechseltag löscht, nimmt auch den Wechsel weg.
    await _tippe(tester, _chip('Ablesungen'));
    await _tippe(tester, find.text('Zählerwechsel · neu ab 0 kWh'));
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Ablesung löschen?'), findsOneWidget);
    expect(
      find.text('Die Ablesung vom 03.12.2026 für „Strom Haushalt“ (46.600 kWh) wird gelöscht. '
          'Damit entfällt auch der Zählerwechsel an diesem Tag.'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Abbrechen').last);
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.text('Zählerwechsel · neu ab 0 kWh'), findsOneWidget);

    await _tippe(tester, _chip('Preise'));
    await _tippe(tester, find.text('Neukundenbonus'));
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Gutschrift löschen?'), findsOneWidget);
    expect(find.text('„Neukundenbonus“ vom 03.12.2026 über ${euro(50)} wird gelöscht.'),
        findsOneWidget);
    // Abgebrochen bleibt die Gutschrift.
    await _tippe(tester, find.text('Abbrechen').last);
    expect(find.text('Gutschrift löschen?'), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.text('Neukundenbonus'), findsOneWidget);

    await _tippe(tester, find.text('Neukundenbonus'));
    await _tippe(tester, find.text('Löschen'));
    await _tippe(tester, find.text('Löschen').last);
    expect(find.text('Noch keine Boni oder Gutschriften erfasst.'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ohne Zähler: Leerhinweise, nichts zu erfassen, Nebenkosten leer', (tester) async {
    await starteApp(tester);
    await _oeffne(tester);

    expect(find.text('Noch keine Zähler erfasst.'), findsOneWidget);
    expect(_kennzahlen(tester).first.$3, '0 Zähler');
    expect(_kennzahlen(tester).last, ('Nächste Ablesung', '–', 'noch keine Ablesung erfasst'));
    expect(find.textContaining('Verbrauch je Monat'), findsNothing);

    await _tippe(tester, _chip('Preise'));
    expect(find.text('Noch keine Preise erfasst.'), findsOneWidget);
    expect(_gesperrt<FilledButton>(tester, 'Neuer Preisstand'), isTrue);
    expect(_gesperrt<TextButton>(tester, 'Gutschrift erfassen'), isTrue);

    await _tippe(tester, _chip('Ablesungen'));
    expect(find.text('Noch keine Ablesungen erfasst.'), findsOneWidget);
    expect(_gesperrt<FilledButton>(tester, 'Neue Ablesung'), isTrue);

    await _tippe(tester, _chip('Lieferungen'));
    expect(find.textContaining('Lieferungen gehören zu einem Vorrat'), findsOneWidget);
    expect(_gesperrt<FilledButton>(tester, 'Neue Lieferung'), isTrue);

    await _tippe(tester, _chip('Abrechnungen'));
    expect(find.text('Noch keine Abrechnung festgehalten.'), findsOneWidget);
    expect(_gesperrt<FilledButton>(tester, 'Abrechnung festhalten'), isTrue);

    await _tippe(tester, _chip('Nebenkosten'));
    expect(find.text('Noch keine Abrechnung'), findsOneWidget);
    // Im Kopf und im Leerzustand.
    expect(find.widgetWithText(FilledButton, 'Neue Abrechnung'), findsNWidgets(2));
    expect(find.text('Neue Kostenart'), findsNothing);
    await beendeApp(tester);
  });

  group('„Neue Abrechnung“ im Kopf', () {
    /// Öffnet den Dialog über den Kopf oder mit Strg+N, liest die gewählte Wohnung
    /// und schließt ihn wieder.
    Future<String?> wohnungImDialog(WidgetTester tester, {required bool taste}) async {
      if (taste) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
      } else {
        await _tippe(tester, find.widgetWithText(FilledButton, 'Neue Abrechnung').first);
      }
      final dialog = find.byType(Dialog);
      expect(find.descendant(of: dialog, matching: find.text('Neue Abrechnung')), findsOneWidget);
      final feld = find.descendant(
        of: dialog,
        matching: find.widgetWithText(DropdownButtonFormField<int>, 'Für'),
      );
      String? name;
      if (feld.evaluate().isNotEmpty) {
        final id = tester.state<FormFieldState<int>>(feld).value;
        name = {1: 'Wohnung', 2: 'Ferienhaus'}[id];
      }
      await _tippe(tester, find.descendant(of: dialog, matching: find.text('Abbrechen')));
      expect(dialog, findsNothing);
      return name;
    }

    testWidgets('gibt wie Strg+N die gewählte Wohnung vor, bei „Alle“ keine', (tester) async {
      late Wohnungspaar w;
      await starteApp(tester, vorbereiten: (db) async => w = await ladeVierAbrechnungen(db));
      expect((w.wohnung, w.ferienhaus), (1, 2));
      await _oeffne(tester, 'Nebenkosten');
      final speicher = ProviderScope.containerOf(tester.element(find.byType(ZaehlerScreen)))
          .read(wohnungsspeicherProvider.notifier);
      for (final (gewaehlt, vorgabe) in [
        (w.ferienhaus, 'Ferienhaus'),
        (w.wohnung, 'Wohnung'),
        // Dann wählt der Dialog die Wohnung, die sonst auch vorne steht.
        (null, 'Wohnung'),
      ]) {
        speicher.zeige(gewaehlt);
        await tester.pumpAndSettle();
        for (final taste in [false, true]) {
          expect(await wohnungImDialog(tester, taste: taste), vorgabe, reason: '$gewaehlt');
        }
      }
      await beendeApp(tester);
    });

    testWidgets('steht auch über einer Abrechnung, der Liste und nach einem Bereichswechsel da',
        (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffne(tester, 'Nebenkosten');
      expect(find.text('Abrechnung & Eckdaten'), findsOneWidget);
      // Bei einer Wohnung fragt der Dialog nicht, für welche.
      expect(await wohnungImDialog(tester, taste: false), isNull);
      expect(await wohnungImDialog(tester, taste: true), isNull);
      await _tippe(tester, _chip('Zähler'));
      expect(find.text('Neue Abrechnung'), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Neuer Zähler'), findsOneWidget);
      await beendeApp(tester);
    });
  });

  testWidgets('eine gehaltene Eingabetaste öffnet „Neue Abrechnung“ nicht noch einmal',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Nebenkosten');
    final knopf = find.text('Neue Abrechnung');
    Focus.of(tester.element(knopf)).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    Focus.of(tester.element(find.text('Abbrechen'))).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(Focus.of(tester.element(knopf)).hasPrimaryFocus, isTrue);
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await beendeApp(tester);
  });

  testWidgets('Enter in der Ablesung fragt genau einmal nach, bevor gespeichert wird',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Ablesungen');

    await _tippe(tester, find.text('Neue Ablesung'));
    await tester.enterText(_feld('Zählerstand'), '4.660');
    // Zweimal Enter vor dem nächsten Bild: Die Rückfrage erscheint nur einmal.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Ablesung trotzdem speichern?'), findsOneWidget);
    expect(find.text('4.660 kWh'), findsNothing);

    // Enter in der Rückfrage bestätigt nichts.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Ablesung trotzdem speichern?'), findsOneWidget);

    await _tippe(tester, find.text('Trotzdem speichern'));
    expect(find.text('Ablesung erfassen'), findsNothing);
    expect(find.text('4.660 kWh'), findsOneWidget);
    await beendeApp(tester);
  });
}

/// Auf ganze Einheiten gerundete Menge in kWh, wie die Zählertabelle sie zeigt.
String mengeGanz(double wert) => '${zahlKurz(wert.roundToDouble())} kWh';
