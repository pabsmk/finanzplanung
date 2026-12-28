// Kein Zahlenfeld der Zählerdialoge nimmt eine Zahl an, mit der sich nicht mehr
// rechnen lässt.
import 'dart:async';

import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/zaehler/abrechnung_dialoge.dart';
import 'package:finanzplanung/ui/zaehler/preis_dialoge.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_dialoge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';
import 'zaehler_daten.dart';

const _tabellen = [
  'zaehler', 'zaehlerstaende', 'preisstaende', 'preisbestandteile', 'zaehlergutschriften',
  'lieferungen', 'zaehlerabrechnungen',
];

void main() {
  final zuGross = '9' * 20;

  Future<List<String>> alles(WidgetTester tester, AppDatenbank db) => inDb(
        tester,
        () async => [
          for (final t in _tabellen)
            for (final z in await db.customSelect('SELECT * FROM $t ORDER BY id').get())
              '$t ${z.data}',
        ],
      );

  /// Je Dialog die Felder, die einzeln zu groß werden, mit der Eingabe, die danach
  /// gilt; der Knopf speichert.
  final faelle = <(
    String name,
    Widget Function(WidgetTester tester) dialog,
    Map<String, String> felder,
    String knopf,
  )>[
    (
      'Zähler',
      (t) => ZaehlerDialog(bisher: zaehlerMit(t, 'Strom').zeile),
      {'Stand bei Beginn': '1100'},
      'Speichern',
    ),
    (
      'Vorrat',
      (t) => ZaehlerDialog(bisher: zaehlerMit(t, 'Heizöl').zeile),
      {'Nachbestellen unter': '500', 'Bestand zu Beginn': '1500'},
      'Speichern',
    ),
    (
      'Ablesung',
      (t) => AblesungDialog(zaehler: [zaehlerMit(t, 'Strom')]),
      {'Zählerstand': '3005'},
      'Speichern',
    ),
    (
      'Preisstand',
      (t) => PreisstandDialog(zaehler: [zaehlerMit(t, 'Strom')]),
      {'Betrag': '32,5', 'Abschlag': '95'},
      'Speichern',
    ),
    (
      'Gutschrift',
      (t) => GutschriftDialog(zaehler: [zaehlerMit(t, 'Strom').zeile]),
      {'Bezeichnung': 'Bonus', 'Betrag': '25'},
      'Speichern',
    ),
    (
      'Lieferung',
      (t) => LieferungDialog(vorraete: [zaehlerMit(t, 'Heizöl').zeile]),
      {'Menge': '700', 'Betrag': '640', 'Bestand danach': '1600'},
      'Speichern',
    ),
    (
      'Jahresabrechnung',
      (t) => ZaehlerabrechnungDialog(zaehler: [zaehlerMit(t, 'Strom')]),
      {
        'Stand zu Beginn': '1000',
        'Stand am Ende': '3100',
        'Kosten laut Abrechnung': '700',
        'Gezahlte Abschläge': '960',
      },
      'Speichern',
    ),
    (
      'Abschließen',
      (t) => ZaehlerAbschlussDialog(zaehler: zaehlerMit(t, 'Strom')),
      {'Stand an diesem Tag': '3012'},
      'Abschließen',
    ),
  ];

  for (final (name, dialog, felder, knopf) in faelle) {
    testWidgets('$name: jedes Feld lehnt 20 Neunen ab', (tester) async {
      final db = await starteZaehler(tester, ladeEineWohnung);
      await oeffneModul(tester);
      unawaited(showDialog<Object?>(
        context: tester.element(find.byType(Scaffold).first),
        builder: (_) => dialog(tester),
      ));
      await tester.pumpAndSettle();
      Future<void> trageEin(String bezeichnung, String wert) =>
          tester.enterText(feld(bezeichnung).first, wert);
      for (final MapEntry(:key, :value) in felder.entries) {
        await trageEin(key, value);
      }
      final vorher = await alles(tester, db);
      for (final MapEntry(:key, :value) in felder.entries) {
        if (key == 'Bezeichnung') continue;
        await trageEin(key, zuGross);
        await tippe(tester, find.widgetWithText(FilledButton, knopf));
        expect(find.text('Die Zahl ist zu groß'), findsOneWidget, reason: key);
        expect(await alles(tester, db), vorher, reason: key);
        await trageEin(key, value);
      }
      await tippe(tester, find.widgetWithText(FilledButton, knopf));
      expect(find.byType(Dialog), findsNothing);
      expect(await alles(tester, db), isNot(vorher));
      await beendeApp(tester);
    });
  }
}
