import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fixtures/finanzmappe.dart';
import 'mappe_daten.dart';
import 'test_app.dart';

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _oeffne(WidgetTester tester) async {
  await _tippe(tester, find.text('Zähler & Nebenkosten'));
  await _tippe(tester, find.widgetWithText(AuswahlChip, 'Nebenkosten'));
}

List<(String, String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte)))
        (k.bezeichnung, k.wert, k.zusatz),
    ];

/// Die Zeilen der Karten „Abrechnung & Eckdaten“ und „Ergebnis“.
Map<String, String> _zeilen(WidgetTester tester) => {
      for (final z in tester.widgetList<Kennzahlzeile>(find.byType(Kennzahlzeile)))
        z.bezeichnung: z.wert,
    };

int _hinweise(WidgetTester tester, String text) => tester
    .widgetList<StatusChip>(find.byType(StatusChip))
    .where((c) => c.text == text)
    .length;

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('nebenkosten')['ergebnis'] as Map<String, dynamic>;
  double zahl(String name) => (soll[name] as num).toDouble();

  testWidgets('zeigt die geprüfte Abrechnung der Mappe', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    expect(_kennzahlen(tester), [
      ('Abrechenbare Kosten', euro(zahl('abrechenbar')), 'mein Anteil ohne nicht Umlagefähiges'),
      ('Vorauszahlungen', euro(zahl('vorauszahlungen')), '12 Monate × ${euro(340)}'),
      (
        'Ergebnis',
        euroMitVorzeichen(zahl('ergebnis')),
        'Nachzahlung · laut Vermieter ${euroMitVorzeichen(zahl('lautVermieter'))}',
      ),
      (
        'Empfohlene Vorauszahlung',
        euro(zahl('empfohleneVorauszahlung')),
        '${euroMitVorzeichen(zahl('anpassung'))} pro Monat',
      ),
    ]);
    // Testfall 15: 242,25 € Nachzahlung nach Abzug der nicht umlagefähigen Posten.
    expect(euroMitVorzeichen(zahl('ergebnis')), startsWith('-242,25'));

    expect(_zeilen(tester), {
      'Wohnsituation': 'Miete',
      'Abrechnungszeitraum': '01.01.2025 – 31.12.2025',
      'Abrechnung erhalten am': '15.10.2026 · fristgerecht',
      'Einwendungen möglich bis': '15.10.2027',
      'Wohnfläche': '85 m² von 640 m²',
      'Personen': '3 von 19',
      'Wohneinheiten im Haus': '8',
      'Vergleichswert pro m² und Monat': euro(zahl('vergleichswert')),
      'Kosten gesamt (mein Anteil)': euro(zahl('kostenGesamt')),
      'davon nicht umlagefähig': euro(zahl('nichtUmlagefaehig')),
      'Laut Vermieter-Abrechnung': euroMitVorzeichen(zahl('lautVermieter')),
      'Kosten pro m² und Monat': '${euro(zahl('proQmMonat'))} · über Vergleichswert',
      '§ 35a haushaltsnahe Dienstleistungen': euro(zahl('haushaltsnah')),
      '§ 35a Handwerkerleistungen': euro(zahl('handwerker')),
      'Steuerermäßigung daraus (ca.)': euro(zahl('steuerermaessigung')),
    });

    // 16 Positionen: Kabel-TV und Verwaltung sind nicht umlagefähig, die
    // Hausreinigung ist um 13 % gestiegen.
    expect(_hinweise(tester, 'Nicht umlagefähig'), 2);
    expect(_hinweise(tester, '+13 % ggü. Vorjahr'), 1);
    expect(_hinweise(tester, 'In Ordnung'), 13);
    expect(find.text('16 Positionen'), findsOneWidget);
    expect(find.text(euro(26174)), findsOneWidget);
    // Testfall 5: Grundsteuer 3.200 € bei 85 von 640 m².
    expect(find.text('§ 2 Nr. 1 · Wohnfläche'), findsOneWidget);
    expect(find.text(euro(425)), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Positionen ändern und anlegen wirkt auf das Ergebnis', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    // Der Vermieter belegt, dass der Kabelanschluss doch umlagefähig ist.
    await _tippe(tester, find.text('Kabel-TV (Sammelvertrag)'));
    expect(find.text('Kostenposition bearbeiten'), findsOneWidget);
    await _tippe(tester, find.widgetWithText(DropdownButtonFormField<bool>, 'Umlagefähig'));
    await _tippe(tester, find.text('Ja').last);
    await _tippe(tester, find.text('Speichern'));
    expect(_hinweise(tester, 'Nicht umlagefähig'), 1);
    expect(_kennzahlen(tester).first.$2, euro(zahl('abrechenbar') + 120));

    await _tippe(tester, find.text('Neue Kostenart'));
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Pflichtfeld'), findsOneWidget);
    expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
    await tester.enterText(_feld('Kostenart'), 'Aufzug');
    await tester.enterText(_feld('Kosten Haus'), '800');
    await _tippe(
      tester,
      find.widgetWithText(DropdownButtonFormField<Umlageschluessel>, 'Umlageschlüssel'),
    );
    await _tippe(tester, find.text('Einheiten').last);
    await _tippe(tester, find.text('Speichern'));

    // 800 € auf acht Wohneinheiten.
    expect(find.text('Aufzug'), findsOneWidget);
    expect(find.text(euro(100)), findsOneWidget);
    expect(find.text('17 Positionen'), findsOneWidget);
    expect(_zeilen(tester)['Kosten gesamt (mein Anteil)'], euro(zahl('kostenGesamt') + 100));

    await _tippe(tester, find.text('Aufzug'));
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Kostenposition löschen?'), findsOneWidget);
    await _tippe(tester, find.text('Löschen').last);
    expect(find.text('Aufzug'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('Eckdaten steuern Fristen und Umlage', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    await _tippe(tester, find.text('Eckdaten ändern'));
    await tester.enterText(_feld('Zeitraum bis'), '31.12.2024');
    await tester.enterText(_feld('Personen im Haus'), '0');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Liegt vor dem Beginn'), findsOneWidget);
    expect(find.text('Ganze Zahl ab 1'), findsOneWidget);

    await tester.enterText(_feld('Zeitraum bis'), '31.12.2025');
    await tester.enterText(_feld('Personen im Haus'), '19');
    // Zugang erst nach dem 31.12.2026: zu spät.
    await tester.enterText(_feld('Abrechnung erhalten am'), '15.01.2027');
    await _tippe(tester, find.text('Speichern'));
    expect(_zeilen(tester)['Abrechnung erhalten am'], '15.01.2027 · verspätet');
    expect(_zeilen(tester)['Einwendungen möglich bis'], '15.01.2028');

    // Die neue Frist steht auch bei den Terminen und führt zurück ins Modul.
    await _tippe(tester, find.text('Termine & Fristen'));
    await tester.enterText(find.byType(TextField).first, 'Einwendungsfrist');
    await tester.pumpAndSettle();
    expect(find.text('15.01.2028'), findsOneWidget);
    await _tippe(tester, find.text('Einwendungsfrist Nebenkostenabrechnung'));
    await _tippe(tester, find.widgetWithText(AuswahlChip, 'Nebenkosten'));

    // Im Eigenheim gibt es weder Fristen noch nicht umlagefähige Posten.
    await _tippe(tester, find.text('Eckdaten ändern'));
    await _tippe(tester, find.widgetWithText(DropdownButtonFormField<Wohnform>, 'Wohnsituation'));
    await _tippe(tester, find.text('Eigenheim').last);
    await _tippe(tester, find.text('Speichern'));
    final zeilen = _zeilen(tester);
    expect(zeilen['Wohnsituation'], 'Eigenheim');
    expect(zeilen.containsKey('Abrechnung erhalten am'), isFalse);
    expect(zeilen.containsKey('Laut Vermieter-Abrechnung'), isFalse);
    expect(zeilen['Kosten gesamt (mein Anteil)'], euro(26174));
    expect(_hinweise(tester, 'Nicht umlagefähig'), 0);
    await beendeApp(tester);
  });

  testWidgets('ohne Positionen bietet der Leerzustand die üblichen Kostenarten an', (tester) async {
    await starteApp(tester);
    await _oeffne(tester);

    expect(find.text('Noch keine Kostenpositionen'), findsOneWidget);
    expect(_zeilen(tester)['Abrechnung erhalten am'], 'noch offen');
    expect(_kennzahlen(tester).first.$2, euro(0));
    // Ohne Kosten und Vorauszahlungen ist das Ergebnis weder Guthaben noch Nachzahlung.
    expect(_kennzahlen(tester)[2].$3, 'ausgeglichen');

    await _tippe(tester, find.text('Übliche Kostenarten anlegen'));
    expect(find.text('Noch keine Kostenpositionen'), findsNothing);
    expect(find.text('16 Positionen'), findsOneWidget);
    expect(find.text('Grundsteuer'), findsOneWidget);
    // Ohne Vorjahreswerte gibt es nur den Hinweis auf nicht Umlagefähiges.
    expect(_hinweise(tester, 'Nicht umlagefähig'), 2);
    expect(_hinweise(tester, 'In Ordnung'), 14);
    expect(find.text('Prüftipps'), findsOneWidget);
    await beendeApp(tester);
  });
}
