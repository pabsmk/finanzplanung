import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/domain/versicherungen/versicherungscheck.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/tabellenkopf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fixtures/finanzmappe.dart';
import 'mappe_daten.dart';
import 'test_app.dart';

const _titel = 'Bedarfsliste';

/// Eine Zeile der Bedarfsliste, wie die Oberfläche sie zeigt.
typedef _Zeile = ({
  String empfehlung,
  String prioritaet,
  String relevant,
  String? regel,
  String vertraege,
  String beitrag,
  String status,
  StatusTyp? typ,
});

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

String _inhalt(WidgetTester tester, String bezeichnung) =>
    tester.widget<TextFormField>(_feld(bezeichnung)).controller!.text;

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _oeffne(WidgetTester tester) => _tippe(
      tester,
      find.descendant(of: find.byType(Seitenleiste), matching: find.text('Versicherungscheck')),
    );

/// Öffnet den Dialog zu einer Zeile der Bedarfsliste.
Future<void> _oeffneZeile(WidgetTester tester, String versicherung) => _tippe(
      tester,
      find.descendant(of: find.byType(Datentabelle), matching: find.text(versicherung)),
    );

/// Wählt [wert] im Auswahlfeld [bezeichnung].
Future<void> _waehle<T>(WidgetTester tester, String bezeichnung, String wert) async {
  await _tippe(tester, find.widgetWithText(DropdownButtonFormField<T>, bezeichnung));
  await _tippe(tester, find.text(wert).last);
}

Future<void> _speichere(WidgetTester tester) => _tippe(tester, find.text('Speichern'));

List<(String, String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte)))
        (k.bezeichnung, k.wert, k.zusatz),
    ];

Hinweisband _hinweis(WidgetTester tester) => tester.widget<Hinweisband>(find.byType(Hinweisband));

String _zusammenfassung(WidgetTester tester) =>
    tester.widget<Tabellenkopf>(find.widgetWithText(Tabellenkopf, _titel)).zusammenfassung;

List<String> _texte(Widget zelle) => switch (zelle) {
      Column(:final children) => [for (final kind in children) ..._texte(kind)],
      Text(:final data?) => [data],
      StatusChip(:final text) => [text],
      _ => const [],
    };

/// Die Bedarfsliste: Versicherung → Inhalt der übrigen Spalten.
Map<String, _Zeile> _liste(WidgetTester tester) {
  final finder = find.widgetWithText(Datentabelle, _titel);
  final tabelle = tester.widget<Datentabelle>(finder);
  final context = tester.element(finder);
  return {
    for (var i = 0; i < tabelle.zeilen; i++)
      if (tabelle.zellen(context, i)
          case [
            final versicherung,
            final prioritaet,
            final relevant,
            final vertraege,
            final beitrag,
            final status,
          ])
        _texte(versicherung).first: (
          empfehlung: _texte(versicherung).skip(1).join(),
          prioritaet: _texte(prioritaet).single,
          relevant: _texte(relevant).first,
          regel: _texte(relevant).skip(1).firstOrNull,
          vertraege: _texte(vertraege).single,
          beitrag: _texte(beitrag).single,
          status: _texte(status).single,
          typ: status is StatusChip ? status.typ : null,
        ),
  };
}

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('versicherungscheck') as Map<String, dynamic>;
  final sollZeilen = mappe.zeilen('tblVersicherungen');
  double zahl(Object? wert) => (wert as num).toDouble();

  testWidgets('zeigt den Check der Mappe: Kennzahlen, Hinweis und Bedarfsliste', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    final beitraege = zahl(soll['beitraegeJahr']);
    expect(_kennzahlen(tester), [
      ('Versicherungsbeiträge pro Jahr', euro(beitraege), '${euro(beitraege / 12)} pro Monat'),
      (
        'Anteil am Nettoeinkommen',
        prozent(zahl(soll['anteilAmEinkommen']), nachkommastellen: 1),
        'der geplanten Einnahmen 2026',
      ),
      ('Fehlende wichtige Versicherungen', '${soll['fehlend']}', 'Risikolebensversicherung'),
      ('Prüfhinweise', '${soll['pruefhinweise']}', 'doppelt oder evtl. unnötig'),
    ]);
    expect(_kennzahlen(tester)[0].$2, startsWith('1.723,00'));
    expect(_kennzahlen(tester)[1].$2, startsWith('2,1'));

    final hinweis = _hinweis(tester);
    expect(hinweis.typ, StatusTyp.kritisch);
    expect(hinweis.text, 'Eine wichtige Versicherung fehlt: Risikolebensversicherung.');
    expect(hinweis.zusatz, 'Zuordnung über den Suchbegriff im Vertragsnamen');

    expect(_zusammenfassung(tester), '14 Versicherungen · 5 vorhanden · 1 fehlt');
    final tabelle = tester.widget<Datentabelle>(find.widgetWithText(Datentabelle, _titel));
    expect(
      [for (final s in tabelle.spalten) s.titel],
      ['Versicherung', 'Priorität', 'Relevant', 'Verträge', 'Beitrag / Jahr', 'Status'],
    );

    // Jede Zeile wie in tblVersicherungen – der Status ohne das Symbol der Mappe.
    final liste = _liste(tester);
    expect(liste.keys, [for (final z in sollZeilen) z['Versicherung']]);
    for (final z in sollZeilen) {
      final name = z['Versicherung'] as String;
      final ist = liste[name]!;
      final beitrag = zahl(z['Beitrag / Jahr']);
      expect(ist.empfehlung, z['Empfehlung / Richtwert'], reason: name);
      expect(ist.prioritaet, z['Priorität'], reason: name);
      expect(ist.relevant, z['Relevant'], reason: name);
      expect(ist.beitrag, beitrag == 0 ? '–' : euro(beitrag), reason: name);
      expect(
        ist.status,
        (z['Status'] as String).replaceFirst(RegExp('^[⚠●✔○] '), ''),
        reason: name,
      );
      expect(ist.vertraege == '–' || ist.vertraege.startsWith('ohne'), z['Anzahl Verträge'] == 0,
          reason: name);
    }

    // Die Verträge kommen über den Suchbegriff, die Relevanz teils aus anderen Modulen.
    expect(liste['Kfz-Haftpflicht']!.vertraege, 'Kfz-Versicherung');
    expect(liste['Berufsunfähigkeit']!.vertraege, 'Berufsunfähigkeitsversicherung');
    expect(liste['Krankenversicherung']!.vertraege, 'ohne Vertrag vorhanden');
    expect(
      {
        for (final e in liste.entries)
          if (e.value.regel != null) e.key: e.value.regel,
      },
      {
        'Kfz-Haftpflicht': 'nach Auto-Ausgaben',
        'Wohngebäudeversicherung': 'nach Wohnform',
        'Berufsunfähigkeit': 'nach Personenstatus',
        'Risikolebensversicherung': 'nach Kindern, Krediten',
        'Elementarschaden': 'nach Wohnform',
      },
    );
    expect(liste['Risikolebensversicherung']!.typ, StatusTyp.kritisch);
    expect(liste['Privathaftpflicht']!.typ, StatusTyp.positiv);
    expect(liste['Pflegezusatz']!.typ, StatusTyp.info);
    expect(liste['Restschuldversicherung']!.typ, isNull);
    await beendeApp(tester);
  });

  testWidgets('der Erklärsatz nennt, welche Verträge die Beiträge zählen', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    expect(
      find.textContaining('Die Versicherungsbeiträge zählen alle Verträge der Kategorie '
          '„Versicherungen“, die am Stichtag nicht beendet sind – gekündigte nur bis zu ihrem '
          'Enddatum.'),
      findsOneWidget,
    );
    expect(find.textContaining('alle aktiven Verträge'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('„ohne Vertrag vorhanden“ schließt die Lücke', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    await _oeffneZeile(tester, 'Risikolebensversicherung');
    expect(find.text('Versicherung bearbeiten'), findsOneWidget);
    expect(_inhalt(tester, 'Versicherung'), 'Risikolebensversicherung');
    expect(_inhalt(tester, 'Suchbegriff'), 'Risikoleben');
    expect(_inhalt(tester, 'Empfehlung / Richtwert'), '3–5 × Bruttojahreseinkommen + Restschuld');
    expect(find.text('Sehr sinnvoll'), findsWidgets);
    expect(
      find.textContaining('Automatisch: bei Kindern, Krediten über 50.000'),
      findsOneWidget,
    );

    await _waehle<bool>(tester, 'Ohne Vertrag vorhanden', 'Ja');
    await _speichere(tester);

    expect(find.text('Versicherung bearbeiten'), findsNothing);
    final zeile = _liste(tester)['Risikolebensversicherung']!;
    expect((zeile.status, zeile.typ), ('vorhanden', StatusTyp.positiv));
    expect(zeile.vertraege, 'ohne Vertrag vorhanden');
    expect(_kennzahlen(tester)[2], ('Fehlende wichtige Versicherungen', '0', 'keine Lücke'));
    expect(_hinweis(tester).typ, StatusTyp.positiv);
    expect(
      _hinweis(tester).text,
      'Keine wichtige Versicherung fehlt, kein Vertrag ist doppelt oder unnötig.',
    );
    expect(_zusammenfassung(tester), '14 Versicherungen · 6 vorhanden · keine fehlt');

    final gespeichert = await tester.runAsync(() => db.select(db.versicherungen).get());
    expect(
      gespeichert!.where((v) => v.manuellVorhanden).map((v) => v.bezeichnung),
      ['Krankenversicherung', 'Risikolebensversicherung'],
    );
    await beendeApp(tester);
  });

  testWidgets('eine eigene Versicherung anlegen, ändern und löschen', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    await _tippe(tester, find.text('Neue Versicherung'));
    // Der Titel des Dialogs steht jetzt neben dem Button.
    expect(find.text('Neue Versicherung'), findsNWidgets(2));
    await _speichere(tester);
    expect(find.text('Pflichtfeld'), findsOneWidget);

    // Drei aktive Verträge tragen „versicherung“ im Namen.
    await tester.enterText(_feld('Versicherung'), 'Sammelpolice');
    await tester.enterText(_feld('Suchbegriff'), 'versicherung');
    await _speichere(tester);

    var liste = _liste(tester);
    expect(liste, hasLength(15));
    // Vorgabe „Sinnvoll“: Die neue Zeile steht am Ende dieser Gruppe.
    expect(liste.keys.toList().indexOf('Sammelpolice'), 9);
    var zeile = liste['Sammelpolice']!;
    expect((zeile.prioritaet, zeile.relevant, zeile.regel), ('Sinnvoll', 'Ja', null));
    expect(
      zeile.vertraege.split(', ').toSet(),
      {'Hausratversicherung', 'Kfz-Versicherung', 'Berufsunfähigkeitsversicherung'},
    );
    expect(zeile.beitrag, euro(98 + 540 + 1020));
    expect((zeile.status, zeile.typ), ('doppelt? prüfen', StatusTyp.warnung));
    expect(_kennzahlen(tester)[3].$2, '1');
    // Die Beiträge insgesamt ändern sich nicht: Sie zählen nach Kategorie.
    expect(_kennzahlen(tester)[0].$2, euro(1723));
    // Die fehlende Risikolebensversicherung bleibt der wichtigere Hinweis.
    expect(_hinweis(tester).typ, StatusTyp.kritisch);

    // Ein gekündigter Vertrag zählt nicht.
    await _oeffneZeile(tester, 'Sammelpolice');
    await tester.enterText(_feld('Suchbegriff'), 'Zeitschriften');
    await _speichere(tester);
    zeile = _liste(tester)['Sammelpolice']!;
    expect((zeile.vertraege, zeile.beitrag), ('–', '–'));
    expect((zeile.status, zeile.typ), ('bei Bedarf prüfen', StatusTyp.info));

    // Nicht relevant, aber ein Vertrag vorhanden.
    await _oeffneZeile(tester, 'Sammelpolice');
    await tester.enterText(_feld('Suchbegriff'), 'Hausrat');
    await _waehle<Relevanzregel>(tester, 'Relevant', 'Nein');
    await _speichere(tester);
    zeile = _liste(tester)['Sammelpolice']!;
    expect((zeile.relevant, zeile.vertraege), ('Nein', 'Hausratversicherung'));
    expect((zeile.status, zeile.typ), ('evtl. nicht nötig', StatusTyp.warnung));

    // Meist unnötig: ans Ende der Liste und „evtl. kündbar“.
    await _oeffneZeile(tester, 'Sammelpolice');
    await _waehle<Versicherungsprioritaet>(tester, 'Priorität', 'Meist unnötig');
    await _speichere(tester);
    liste = _liste(tester);
    expect(liste.keys.last, 'Sammelpolice');
    expect(liste['Sammelpolice']!.status, 'evtl. kündbar');

    await _oeffneZeile(tester, 'Sammelpolice');
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Versicherung löschen?'), findsOneWidget);
    await _tippe(tester, find.text('Löschen').last);

    liste = _liste(tester);
    expect(liste, hasLength(14));
    expect(liste.keys, isNot(contains('Sammelpolice')));
    expect(_kennzahlen(tester)[3].$2, '0');
    await beendeApp(tester);
  });

  testWidgets('ohne Verträge fehlen Privathaftpflicht und Berufsunfähigkeit', (tester) async {
    final db = await starteApp(tester);
    await _oeffne(tester);

    expect(_kennzahlen(tester), [
      ('Versicherungsbeiträge pro Jahr', euro(0), '${euro(0)} pro Monat'),
      (
        'Anteil am Nettoeinkommen',
        prozent(0, nachkommastellen: 1),
        'noch keine Einnahmen im Plan',
      ),
      (
        'Fehlende wichtige Versicherungen',
        '2',
        'Privathaftpflicht und Berufsunfähigkeit',
      ),
      ('Prüfhinweise', '0', 'doppelt oder evtl. unnötig'),
    ]);
    expect(
      _hinweis(tester).text,
      '2 wichtige Versicherungen fehlen: Privathaftpflicht und Berufsunfähigkeit.',
    );
    expect(_zusammenfassung(tester), '14 Versicherungen · 1 vorhanden · 2 fehlen');

    // Ohne Auto, Kinder und Kredite sind Kfz und Risikoleben nicht relevant.
    final liste = _liste(tester);
    expect((liste['Kfz-Haftpflicht']!.relevant, liste['Kfz-Haftpflicht']!.status), ('Nein', '–'));
    expect(liste['Risikolebensversicherung']!.relevant, 'Nein');
    expect(liste['Krankenversicherung']!.status, 'vorhanden');

    // Eine leere Liste bietet die Standardliste an.
    await tester.runAsync(() => db.delete(db.versicherungen).go());
    await tester.pumpAndSettle();
    expect(find.text('Noch keine Versicherungen'), findsOneWidget);
    expect(find.byType(Datentabelle), findsNothing);
    expect(_kennzahlen(tester)[2], ('Fehlende wichtige Versicherungen', '0', 'keine Lücke'));

    await _tippe(tester, find.text('Standardliste laden'));
    expect(find.text('Noch keine Versicherungen'), findsNothing);
    expect(_liste(tester), hasLength(14));
    await beendeApp(tester);
  });
}
