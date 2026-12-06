import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/posten_repository.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/kennzahlkarte.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/tabellenkopf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fixtures/finanzmappe.dart';
import 'mappe_daten.dart';
import 'test_app.dart';

const _titel = 'Szenarien im Vergleich';

/// Die Spalten der Mappe in der Reihenfolge der Tabelle.
const _spalten = ['basis', 'jobverlust1', 'jobverlust2', 'rente63', 'zinsanstieg', 'eigenes'];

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
      find.descendant(of: find.byType(Seitenleiste), matching: find.text('Szenarien')),
    );

List<(String, String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte)))
        (k.bezeichnung, k.wert, k.zusatz),
    ];

Hinweisband _hinweis(WidgetTester tester) => tester.widget<Hinweisband>(find.byType(Hinweisband));

Datentabelle _tabelle(WidgetTester tester) =>
    tester.widget<Datentabelle>(find.widgetWithText(Datentabelle, _titel));

/// Die Vergleichstabelle: Position → Werte der sechs Szenarien. Die Bewertung
/// steht als Text des Status-Chips darin.
Map<String, List<String>> _vergleich(WidgetTester tester) {
  final finder = find.widgetWithText(Datentabelle, _titel);
  final tabelle = tester.widget<Datentabelle>(finder);
  final context = tester.element(finder);
  return {
    for (var i = 0; i < tabelle.zeilen; i++)
      if (tabelle.zellen(context, i) case [final Text position, ...final werte])
        position.data!: [
          for (final w in werte)
            switch (w) {
              StatusChip(:final text) => text,
              Text(:final data?) => data,
              _ => '',
            },
        ],
  };
}

/// Die Farben der Bewertungen in der letzten Zeile.
List<StatusTyp> _bewertungen(WidgetTester tester) {
  final finder = find.widgetWithText(Datentabelle, _titel);
  final tabelle = tester.widget<Datentabelle>(finder);
  final zellen = tabelle.zellen(tester.element(finder), tabelle.zeilen - 1);
  return [for (final z in zellen.skip(1)) (z as StatusChip).typ];
}

List<(String, String)> _karte(WidgetTester tester, String titel) =>
    tester.widget<Kennzahlkarte>(find.widgetWithText(Kennzahlkarte, titel)).zeilen;

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('szenarien') as Map<String, dynamic>;
  final spalten = soll['spalten'] as Map<String, dynamic>;

  double zahl(Object? wert) => (wert as num).toDouble();
  Object? zelle(String spalte, String zeile) => (spalten[spalte] as Map<String, dynamic>)[zeile];

  /// Eine Zeile der Mappe über alle Szenarien, als Text der Oberfläche.
  List<String> zeile(String name, String Function(double wert) text) =>
      [for (final s in _spalten) text(zahl(zelle(s, name)))];
  String oderStrich(double wert) => wert == 0 ? '–' : euro(wert);
  String mitVorzeichen(double wert) => wert == 0 ? '–' : euroMitVorzeichen(wert);

  final saldoHeute = zahl(zelle('basis', 'saldo'));

  testWidgets('zeigt die Szenarien der Mappe: Kennzahlen, Hinweis und Vergleich', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    expect(
      find.text(
        'Was passiert mit dem monatlichen Saldo, wenn sich etwas ändert – '
        'und wie lange reichen die liquiden Reserven?',
      ),
      findsOneWidget,
    );
    final schwaechstes = zahl(soll['dashboard']);
    expect(_kennzahlen(tester), [
      ('Saldo heute', euro(saldoHeute), 'pro Monat · Ø Plan 2026'),
      (
        'Schwächstes Szenario',
        euro(schwaechstes),
        'Rente mit 63 (Markus) · ${euro(zahl(zelle('rente63', 'veraenderung')))}',
      ),
      ('Liquide Reserven', euro(32100), 'kurzfristig verfügbares Vermögen'),
      ('Kürzeste Reichweite', 'dauerhaft', 'alle Szenarien tragbar'),
    ]);
    expect(_kennzahlen(tester)[1].$2, euro(1312.05));

    final hinweis = _hinweis(tester);
    expect(hinweis.typ, StatusTyp.positiv);
    expect(
      hinweis.text,
      'Alle 6 Szenarien sind tragbar – der Saldo bleibt in jedem Fall positiv.',
    );
    expect(hinweis.zusatz, 'Stand 03.12.2026');

    // Kopf: je Szenario zwei Zeilen.
    final tabelle = _tabelle(tester);
    expect(
      tester.widget<Tabellenkopf>(find.widgetWithText(Tabellenkopf, _titel)).zusammenfassung,
      'pro Monat · Ø Plan 2026',
    );
    expect(
      [for (final s in tabelle.spalten) (s.titel, s.untertitel)],
      [
        ('Position', null),
        ('Basis', 'heute'),
        ('Jobverlust', 'Markus'),
        ('Jobverlust', 'Petra'),
        ('Rente mit 63', 'Markus'),
        ('Zinsanstieg', 'Baufinanzierung'),
        ('Eigenes', 'Szenario'),
      ],
    );

    final ist = _vergleich(tester);
    expect(ist.keys, [
      'Annahme',
      'Ø Einnahmen heute',
      '– wegfallendes Einkommen',
      '+ Ersatzeinkommen',
      'Einnahmen im Szenario',
      'Ø Ausgaben heute',
      '+ Mehr- / – Minderausgaben',
      'Ausgaben im Szenario',
      'Saldo pro Monat',
      'Veränderung ggü. heute',
      'Liquide Reserven',
      'Reserve reicht für',
      'Reserve aufgebraucht ca.',
      'Bewertung',
    ]);

    // Die Annahmen sind die der Mappe in Kurzform.
    final annahmen = [for (final a in ist['Annahme']!) a.replaceAll(' ', ' ')];
    expect(annahmen, [
      'Ø Plan 2026',
      '67 % ALG I',
      '67 % ALG I',
      'Abschlag 14,4 %',
      'nicht aktiv',
      'frei wählbar',
    ]);
    expect(zelle('jobverlust1', 'annahme'), 'statt Gehalt ${annahmen[1]}');
    expect(zelle('jobverlust2', 'annahme'), 'statt Gehalt ${annahmen[2]}');
    expect(zelle('rente63', 'annahme'), '${annahmen[3]} dauerhaft');
    expect(zelle('zinsanstieg', 'annahme'), 'keine Baufinanzierung aktiv');
    expect(zelle('eigenes', 'annahme'), annahmen[5]);

    expect(ist['Ø Einnahmen heute'], zeile('einnahmenHeute', euro));
    expect(ist['– wegfallendes Einkommen'], zeile('wegfall', oderStrich));
    expect(ist['+ Ersatzeinkommen'], zeile('ersatz', oderStrich));
    expect(ist['Einnahmen im Szenario'], zeile('einnahmen', euro));
    expect(ist['Ø Ausgaben heute'], zeile('ausgabenHeute', euro));
    expect(ist['+ Mehr- / – Minderausgaben'], zeile('mehrausgaben', mitVorzeichen));
    expect(ist['Ausgaben im Szenario'], zeile('ausgaben', euro));
    expect(ist['Saldo pro Monat'], zeile('saldo', euro));
    expect(ist['Veränderung ggü. heute'], [
      '–',
      ...zeile('veraenderung', euroMitVorzeichen).skip(1),
    ]);
    expect(ist['Liquide Reserven'], zeile('reserven', euro));
    // Testfall 14 der Spezifikation: Saldo bei Jobverlust von Person 1.
    expect(ist['Saldo pro Monat']![1], euro(1669.78));
    expect(ist['+ Mehr- / – Minderausgaben'], [
      '–',
      euro(-80),
      euro(-40),
      euro(-120),
      '–',
      '+${euro(250)}',
    ]);

    // Die Mappe schreibt „dauerhaft tragbar“, „–“ und „✔ tragbar“.
    for (final s in _spalten) {
      expect(zelle(s, 'reichweite'), 'dauerhaft tragbar');
      expect(zelle(s, 'aufgebraucht'), '–');
      expect(zelle(s, 'bewertung'), '✔ tragbar');
    }
    expect(ist['Reserve reicht für'], List.filled(6, 'dauerhaft'));
    expect(ist['Reserve aufgebraucht ca.'], List.filled(6, '–'));
    expect(ist['Bewertung'], List.filled(6, 'tragbar'));
    expect(_bewertungen(tester), List.filled(6, StatusTyp.positiv));
    // Nur der Saldo ist abgesetzt.
    expect(
      [for (var i = 0; i < tabelle.zeilen; i++) tabelle.hervorgehoben!(i)],
      [for (final position in ist.keys) position == 'Saldo pro Monat'],
    );

    expect(_karte(tester, 'Annahmen'), [
      ('Arbeitslosengeld I ohne Kind', '60 %'),
      ('Arbeitslosengeld I mit Kind', '67 %'),
      ('Rentenabschlag je Monat vorzeitig', '0,3 %'),
      ('Frühester Rentenbeginn', '63 Jahre'),
      ('Abschlag Markus bei Rente mit 63', '14,4 %'),
    ]);
    expect(_karte(tester, 'Jobverlust & Rente'), [
      ('Gehalt Markus', euro(3250)),
      ('Gehalt Petra', euro(1850)),
      ('Netto-Rente Markus vor Steuern', euro(2079.17)),
      ('Ausgaben bei Jobverlust Markus', euro(-80)),
      ('Ausgaben bei Jobverlust Petra', euro(-40)),
      ('Ausgaben bei Rente mit 63', euro(-120)),
    ]);
    expect(_karte(tester, 'Eigenes Szenario'), [
      ('Wegfallendes Einkommen', euro(0)),
      ('Ersatzeinkommen', euro(0)),
      ('Mehr- / Minderausgaben', '+${euro(250)}'),
    ]);
    expect(
      find.textContaining('„Person 1“ bzw. „Person 2“ oder den Namen der Person enthält'),
      findsOneWidget,
    );
    expect(
      find.textContaining('am Stichtag aktive Einnahmen der Kategorie „Gehalt“'),
      findsOneWidget,
    );
    expect(find.textContaining('– beendete und künftige zählen nicht.'), findsOneWidget);
    expect(find.textContaining('Orientierung, keine Beratung.'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein Defizit im eigenen Szenario zeigt Reichweite, Datum und Bewertung',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    await _tippe(tester, find.text('Szenario ändern'));
    expect(find.text('Eigenes Szenario'), findsNWidgets(2));
    expect(_inhalt(tester, 'Wegfallendes Einkommen'), '');
    expect(_inhalt(tester, 'Ersatzeinkommen'), '');
    expect(_inhalt(tester, 'Mehr- / Minderausgaben'), '250,00');

    // Einkommen kann nicht negativ wegfallen.
    await tester.enterText(_feld('Wegfallendes Einkommen'), '-5');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Der Wert darf nicht negativ sein'), findsOneWidget);

    // 5.000 € weniger: Defizit von 2.587,72 €, 32.100 € reichen 12,4 Monate.
    await tester.enterText(_feld('Wegfallendes Einkommen'), '5000');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Wegfallendes Einkommen'), findsOneWidget);

    final saldo = saldoHeute - 250 - 5000;
    var kennzahlen = _kennzahlen(tester);
    expect(
      kennzahlen[1],
      ('Schwächstes Szenario', euro(saldo), 'Eigenes Szenario · ${euro(-5250)}'),
    );
    expect(
      kennzahlen[3],
      ('Kürzeste Reichweite', '12,4 Monate', 'Eigenes Szenario · bis 12/2027'),
    );
    var hinweis = _hinweis(tester);
    expect(hinweis.typ, StatusTyp.warnung);
    expect(
      hinweis.text,
      '1 von 6 Szenarien führt ins Defizit – die Reserven reichen mindestens 12,4 Monate.',
    );
    var ist = _vergleich(tester);
    expect(ist['– wegfallendes Einkommen']!.last, euro(5000));
    expect(ist['Saldo pro Monat']!.last, euro(saldo));
    expect(ist['Veränderung ggü. heute']!.last, euro(-5250));
    expect(ist['Reserve reicht für']!.last, '12,4 Monate');
    expect(ist['Reserve aufgebraucht ca.']!.last, '12/2027');
    expect(ist['Bewertung'], [...List.filled(5, 'tragbar'), 'Defizit']);
    expect(_bewertungen(tester).last, StatusTyp.warnung);

    // 6.000 € weniger: Die Reserven reichen kein Jahr mehr.
    await _tippe(tester, find.text('Szenario ändern'));
    expect(_inhalt(tester, 'Wegfallendes Einkommen'), '5.000,00');
    await tester.enterText(_feld('Wegfallendes Einkommen'), '6.000');
    await _tippe(tester, find.text('Speichern'));

    kennzahlen = _kennzahlen(tester);
    expect(
      kennzahlen[3],
      ('Kürzeste Reichweite', '8,9 Monate', 'Eigenes Szenario · bis 08/2027'),
    );
    hinweis = _hinweis(tester);
    expect(hinweis.typ, StatusTyp.kritisch);
    expect(
      hinweis.text,
      '1 von 6 Szenarien führt ins Defizit – '
      'die Reserven reichen im schwächsten Fall nur 8,9 Monate.',
    );
    ist = _vergleich(tester);
    expect(ist['Reserve aufgebraucht ca.']!.last, '08/2027');
    expect(ist['Bewertung']!.last, 'kritisch');
    expect(_bewertungen(tester).last, StatusTyp.kritisch);

    // Gespeichert ist nur das eigene Szenario; der Rest bleibt.
    final z = await tester.runAsync(() => db.select(db.szenarioangaben).getSingle());
    expect((z!.eigenesWegfall, z.eigenesErsatz, z.eigenesMehrausgaben), (6000, 0, 250));
    expect((z.mehrausgabenJobverlust1, z.algMitKind), (-80, 0.67));
    await beendeApp(tester);
  });

  testWidgets('die Annahmen ändern Arbeitslosengeld und Rentenabschlag', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    await _tippe(tester, find.text('Annahmen ändern'));
    expect(_inhalt(tester, 'Arbeitslosengeld I ohne Kind'), '60');
    expect(_inhalt(tester, 'Arbeitslosengeld I mit Kind'), '67');
    expect(_inhalt(tester, 'Rentenabschlag je Monat'), '0,3');
    expect(_inhalt(tester, 'Frühester Rentenbeginn'), '63');

    await tester.enterText(_feld('Arbeitslosengeld I mit Kind'), '120');
    await tester.enterText(_feld('Frühester Rentenbeginn'), '40');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Prozentsatz von 0 bis 100'), findsOneWidget);
    expect(find.text('Ganze Zahl von 50 bis 75'), findsOneWidget);

    // 60 % Arbeitslosengeld und Rente erst mit 65: 24 Monate vor der Regelaltersgrenze.
    await tester.enterText(_feld('Arbeitslosengeld I mit Kind'), '60');
    await tester.enterText(_feld('Frühester Rentenbeginn'), '65');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Rentenabschlag je Monat'), findsNothing);

    final ist = _vergleich(tester);
    expect(
      [for (final a in ist['Annahme']!) a.replaceAll(' ', ' ')],
      ['Ø Plan 2026', '60 % ALG I', '60 % ALG I', 'Abschlag 7,2 %', 'nicht aktiv', 'frei wählbar'],
    );
    expect(ist['+ Ersatzeinkommen'], [
      '–',
      euro(3250 * 0.6),
      euro(1850 * 0.6),
      euro(zahl(mappe.bereich('rente')['zeilen']['renteNetto']['person1']) * (1 - 0.072)),
      '–',
      '–',
    ]);
    expect(_tabelle(tester).spalten[4].titel, 'Rente mit 65');
    expect(_karte(tester, 'Annahmen').sublist(3), [
      ('Frühester Rentenbeginn', '65 Jahre'),
      ('Abschlag Markus bei Rente mit 65', '7,2 %'),
    ]);
    expect(_karte(tester, 'Jobverlust & Rente').last, ('Ausgaben bei Rente mit 65', euro(-120)));
    // Mit weniger Arbeitslosengeld ist jetzt der Jobverlust das schwächste Szenario:
    // 40 % von 3.250 € fehlen, 80 € Ausgaben entfallen.
    expect(_kennzahlen(tester)[1].$3, 'Jobverlust Markus · ${euro(-1220)}');

    final z = await tester.runAsync(() => db.select(db.szenarioangaben).getSingle());
    expect(
      (z!.algOhneKind, z.algMitKind, z.abschlagJeMonat, z.fruehesterRentenbeginn),
      (0.6, 0.6, 0.003, 65),
    );
    await beendeApp(tester);
  });

  testWidgets('Mehr- und Minderausgaben nehmen ein Vorzeichen an', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    await _tippe(tester, find.text('Ausgaben ändern'));
    expect(find.text('Mehr- und Minderausgaben'), findsOneWidget);
    expect(_inhalt(tester, 'Jobverlust Markus'), '-80,00');
    expect(_inhalt(tester, 'Jobverlust Petra'), '-40,00');
    expect(_inhalt(tester, 'Rente mit 63 (Markus)'), '-120,00');

    await tester.enterText(_feld('Jobverlust Markus'), 'weniger');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);

    // Leer heißt keine Änderung; auch ein typografisches Minus zählt.
    await tester.enterText(_feld('Jobverlust Markus'), '');
    await tester.enterText(_feld('Jobverlust Petra'), '−50');
    await tester.enterText(_feld('Rente mit 63 (Markus)'), '30');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Mehr- und Minderausgaben'), findsNothing);

    final ist = _vergleich(tester);
    expect(ist['+ Mehr- / – Minderausgaben'], [
      '–',
      '–',
      euro(-50),
      '+${euro(30)}',
      '–',
      '+${euro(250)}',
    ]);
    expect(
      ist['Ausgaben im Szenario']![3],
      euro(zahl(zelle('rente63', 'ausgabenHeute')) + 30),
    );
    expect(_karte(tester, 'Jobverlust & Rente').sublist(3), [
      ('Ausgaben bei Jobverlust Markus', euro(0)),
      ('Ausgaben bei Jobverlust Petra', euro(-50)),
      ('Ausgaben bei Rente mit 63', '+${euro(30)}'),
    ]);

    final z = await tester.runAsync(() => db.select(db.szenarioangaben).getSingle());
    expect(
      (z!.mehrausgabenJobverlust1, z.mehrausgabenJobverlust2, z.mehrausgabenRente63),
      (0, -50, 30),
    );
    expect(z.eigenesMehrausgaben, 250);
    await beendeApp(tester);
  });

  testWidgets('eine aktive Baufinanzierung rechnet den Zinsanstieg ein', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await db.update(db.baufinanzierungen).write(
            const BaufinanzierungenCompanion(aktiv: Value(true)),
          );
    });
    await _oeffne(tester);

    final bau = mappe.bereich('baufinanzierung')['darlehen'] as Map<String, dynamic>;
    final mehr = zahl(bau['stressRate']) - zahl(bau['rate']);
    final ist = _vergleich(tester);
    expect(ist['Annahme']![4], 'Anschluss zu ${prozent(0.05, nachkommastellen: 1)}');
    expect(ist['+ Mehr- / – Minderausgaben']![4], '+${euro(mehr)}');
    expect(ist['+ Mehr- / – Minderausgaben']![4], '+${euro(242.52)}');
    expect(ist['Saldo pro Monat']![4], euro(saldoHeute - mehr));
    expect(ist['Veränderung ggü. heute']![4], euro(-mehr));
    await beendeApp(tester);
  });

  testWidgets('nach „Betrag ändern ab …“ zählt als Gehalt nur der Betrag, der am Stichtag gilt',
      (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      final repo = PostenRepository(db);
      final einnahmen = await repo.beobachte(Postenart.einnahme).first;
      await repo.betragAendern(
        einnahmen.firstWhere((p) => p.bezeichnung == 'Nettogehalt Person 1'),
        betrag: 3400,
        ab: DateTime.utc(2027),
      );
      await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
            bezeichnung: 'Nettogehalt Person 2 (alt)',
            kategorie: 'Gehalt',
            betrag: 1700,
            intervall: 'monatlich',
            ende: Value(DateTime.utc(2025, 12, 31)),
          ));
    });
    await _oeffne(tester);

    // Beide Änderungen liegen außerhalb von 2026: Der Jahresplan bleibt der der
    // Mappe. Zählte jede Zeile, stünden 6.650,00 € und 3.550,00 € als Gehalt da.
    expect(_karte(tester, 'Jobverlust & Rente').sublist(0, 2), [
      ('Gehalt Markus', euro(3250)),
      ('Gehalt Petra', euro(1850)),
    ]);
    final ist = _vergleich(tester);
    expect(ist['– wegfallendes Einkommen'], zeile('wegfall', oderStrich));
    expect(ist['Saldo pro Monat'], zeile('saldo', euro));
    await beendeApp(tester);
  });

  testWidgets('beendete Gehälter zählen nicht, künftige erst ab ihrem Beginn', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      for (final (betrag, beginn, ende) in [
        (3000.0, null, DateTime.utc(2026, 11, 30)),
        (3200.0, DateTime.utc(2026, 12), null),
        (3500.0, DateTime.utc(2027), null),
      ]) {
        await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
              bezeichnung: 'Gehalt Person 1',
              kategorie: 'Gehalt',
              betrag: betrag,
              intervall: 'monatlich',
              beginn: Value(beginn),
              ende: Value(ende),
            ));
      }
    });
    await _oeffne(tester);

    expect(_karte(tester, 'Jobverlust & Rente').sublist(0, 2), [
      ('Gehalt Person 1', euro(3200)),
      ('Gehalt Person 2', 'nicht zugeordnet'),
    ]);
    await beendeApp(tester);
  });

  testWidgets('ohne Daten: Hinweis auf den fehlenden Plan und die Vorgaben als Annahmen',
      (tester) async {
    final db = await starteApp(tester);
    await _oeffne(tester);

    final hinweis = _hinweis(tester);
    expect(hinweis.typ, StatusTyp.info);
    expect(hinweis.text, startsWith('Noch kein Plan:'));
    expect(_kennzahlen(tester), [
      ('Saldo heute', euro(0), 'pro Monat · Ø Plan 2026'),
      ('Schwächstes Szenario', euro(0), 'keines schwächer als heute'),
      ('Liquide Reserven', euro(0), 'kurzfristig verfügbares Vermögen'),
      ('Kürzeste Reichweite', 'dauerhaft', 'alle Szenarien tragbar'),
    ]);

    final tabelle = _tabelle(tester);
    expect(tabelle.spalten[1].untertitel, 'heute');
    expect(tabelle.spalten[2].untertitel, 'Person 1');
    expect(tabelle.spalten[3].untertitel, 'Person 2');
    final ist = _vergleich(tester);
    // Ohne Geburtsdatum gilt der höchste Abschlag, ohne Kind der niedrigere Satz.
    expect(
      [for (final a in ist['Annahme']!) a.replaceAll(' ', ' ')],
      ['Ø Plan 2026', '60 % ALG I', '60 % ALG I', 'Abschlag 14,4 %', 'nicht aktiv', 'frei wählbar'],
    );
    expect(ist['– wegfallendes Einkommen'], List.filled(6, '–'));
    expect(ist['Veränderung ggü. heute'], ['–', ...List.filled(5, euro(0))]);

    expect(_karte(tester, 'Jobverlust & Rente').sublist(0, 2), [
      ('Gehalt Person 1', 'nicht zugeordnet'),
      ('Gehalt Person 2', 'nicht zugeordnet'),
    ]);
    expect(find.textContaining('oder den Namen der Person'), findsNothing);
    // Solange nichts gespeichert ist, gibt es keine Zeile.
    expect(await tester.runAsync(() => db.select(db.szenarioangaben).get()), isEmpty);
    await beendeApp(tester);
  });
}
