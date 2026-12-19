// Wie oft eine Kategorie verwendet wird – auch vom Kontoimport.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/einstellungen/einstellungen_anbieter.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_app.dart';

/// Eine neue Datenbank – mit den Stichwörtern ab Werk – und dazu von jeder
/// Art, eine Kategorie zu tragen, etwas.
Future<void> _vorbereiten(AppDatenbank db) async {
  Future<void> stichwort(String stichwort, String kategorie) =>
      db.into(db.stichworte).insert(StichworteCompanion.insert(
            position: 99,
            stichwort: stichwort,
            kategorie: kategorie,
          ));
  Future<void> importzeile(double betrag, String kategorie) =>
      db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
            buchungstag: DateTime.utc(2026, 12, 1),
            verwendungszweck: 'Umsatz $betrag',
            betrag: betrag,
            kategorieManuell: Value(kategorie),
          ));
  Future<void> buchung(String typ, String kategorie) =>
      db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 11, 5),
            beschreibung: 'Buchung $typ',
            kategorie: kategorie,
            typ: typ,
            betrag: 23.5,
          ));

  await db.into(db.listenwerte).insert(ListenwerteCompanion.insert(
        liste: Listen.kategorienAusgaben,
        wert: 'Haustier',
        position: 99,
      ));
  await db.into(db.listenwerte).insert(ListenwerteCompanion.insert(
        liste: Listen.kategorienEinnahmen,
        wert: 'Energie',
        position: 99,
      ));

  // Nur der Kontoimport verwendet „Haustier“.
  await stichwort('Fressnapf', 'Haustier');
  await importzeile(-20, 'Haustier');

  // „Energie“ steht in beiden Listen; ab Werk gibt es das Stichwort „Stadtwerke“.
  await db.into(db.ausgaben).insert(AusgabenCompanion.insert(
        bezeichnung: 'Brennholz',
        kategorie: 'Energie',
        art: 'Variabel',
        betrag: 300,
        intervall: 'jährlich',
      ));
  await db.into(db.vertraege).insert(VertraegeCompanion.insert(
        name: 'Strom',
        kategorie: 'Energie',
        betrag: 95,
        intervall: 'monatlich',
      ));
  await buchung('Ausgabe', 'Energie');
  await buchung('Einnahme', 'Energie');
  await importzeile(-95, 'Energie');
  await importzeile(0, 'Energie');
  await importzeile(40, 'Energie');

  // „Gehalt“ gibt es nur bei den Einnahmen; ab Werk mit zwei Stichwörtern.
  await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
        bezeichnung: 'Lohn',
        kategorie: 'Gehalt',
        betrag: 3000,
        intervall: 'monatlich',
      ));
  await importzeile(3250, 'Gehalt');

  // „Sonstiges“ steht ab Werk in beiden Listen.
  await stichwort('Amazon', 'Sonstiges');
  // Ohne Handwahl verwendet eine Importzeile keine Kategorie.
  await importzeile(-5, '');
}

/// Einträge, Stichwörter und Importzeilen.
(int, int, int) _zahlen(Kategorieverwendung? v) =>
    (v?.eintraege ?? 0, v?.stichworte ?? 0, v?.importzeilen ?? 0);

void main() {
  testWidgets('die Verwendung einer Kategorie zählt Einträge, Stichwörter und Importzeilen',
      (tester) async {
    await starteApp(tester, vorbereiten: _vorbereiten);
    // Die Auswahllisten halten die Zählung beider Listen am Leben.
    await tester.tap(find.text('Einstellungen'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AuswahlChip, 'Auswahllisten'));
    await tester.pumpAndSettle();
    final anbieter = ProviderScope.containerOf(tester.element(find.byType(AppShell)));

    final ausgaben = anbieter.read(kategorieverwendungProvider(Listen.kategorienAusgaben));
    expect(_zahlen(ausgaben['Haustier']), (0, 1, 1));
    // Posten, Vertrag und Ausgabe-Buchung; eine Zeile ohne Betrag gilt wie
    // beim Buchen als Ausgabe, der Eingang gehört zu den Einnahmen.
    expect(_zahlen(ausgaben['Energie']), (3, 1, 2));
    // Führen beide Listen den Namen, zählen die Stichwörter zu den Ausgaben.
    expect(_zahlen(ausgaben['Sonstiges']), (0, 1, 0));
    expect(_zahlen(ausgaben['Wohnen']), (0, 1, 0));
    expect(_zahlen(ausgaben['Freizeit & Urlaub']), (0, 0, 0));

    final einnahmen = anbieter.read(kategorieverwendungProvider(Listen.kategorienEinnahmen));
    expect(_zahlen(einnahmen['Gehalt']), (1, 2, 1));
    expect(_zahlen(einnahmen['Energie']), (1, 0, 1));
    expect(_zahlen(einnahmen['Sonstiges']), (0, 0, 0));
    // Die feste Zusatzkategorie der Ausgaben zählt nie zu den Einnahmen.
    expect(_zahlen(einnahmen['Kreditraten']), (0, 0, 0));
    expect(_zahlen(ausgaben['Kreditraten']), (0, 2, 0));

    final haustier = ausgaben['Haustier']!;
    expect((haustier.kontoimport, haustier.gesamt, haustier.nurKontoimport), (2, 2, true));
    final energie = ausgaben['Energie']!;
    expect((energie.kontoimport, energie.gesamt, energie.nurKontoimport), (3, 6, false));
    expect(const Kategorieverwendung().nurKontoimport, isFalse);
    await beendeApp(tester);
  });

  testWidgets('eine Erstattung zählt zur Kategorie der anderen Liste, die den Namen führt',
      (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      Future<void> buchung(String kategorie, String typ) =>
          db.into(db.buchungen).insert(BuchungenCompanion.insert(
                datum: DateTime.utc(2026, 11, 5),
                beschreibung: 'Buchung $typ',
                kategorie: kategorie,
                typ: typ,
                betrag: 3.25,
              ));
      // Ein Eingang unter „Lebensmittel“, eine Abbuchung unter „Rente“.
      await buchung('Lebensmittel', 'Einnahme');
      await buchung('Rente', 'Ausgabe');
      // „Sonstiges“ führen beide Listen: Jede Buchung bleibt bei ihrem Typ.
      await buchung('Sonstiges', 'Einnahme');
    });
    await tester.tap(find.text('Einstellungen'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AuswahlChip, 'Auswahllisten'));
    await tester.pumpAndSettle();
    final anbieter = ProviderScope.containerOf(tester.element(find.byType(AppShell)));

    final ausgaben = anbieter.read(kategorieverwendungProvider(Listen.kategorienAusgaben));
    final einnahmen = anbieter.read(kategorieverwendungProvider(Listen.kategorienEinnahmen));
    // Sonst ließe sich „Lebensmittel“ löschen, und die Erstattung zeigte ins Leere.
    expect(_zahlen(ausgaben['Lebensmittel']).$1, 1);
    expect(_zahlen(einnahmen['Rente']).$1, 1);
    expect((_zahlen(einnahmen['Sonstiges']).$1, _zahlen(ausgaben['Sonstiges']).$1), (1, 0));
    await beendeApp(tester);
  });

  testWidgets('wird ein Stichwort umgehängt, zählt die Verwendung sofort neu', (tester) async {
    final db = await starteApp(tester, vorbereiten: _vorbereiten);
    await tester.tap(find.text('Einstellungen'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AuswahlChip, 'Auswahllisten'));
    await tester.pumpAndSettle();
    final anbieter = ProviderScope.containerOf(tester.element(find.byType(AppShell)));
    final repo = anbieter.read(einstellungenRepositoryProvider);

    await tester.runAsync(
      () => repo.listenwertLoeschen(Listen.kategorienAusgaben, 'Haustier', ersatz: 'Sonstiges'),
    );
    await tester.pumpAndSettle();

    final ausgaben = anbieter.read(kategorieverwendungProvider(Listen.kategorienAusgaben));
    expect(_zahlen(ausgaben['Haustier']), (0, 0, 0));
    expect(_zahlen(ausgaben['Sonstiges']), (0, 2, 1));
    expect(await tester.runAsync(() => db.listenwerteVon(Listen.kategorienAusgaben)),
        isNot(contains('Haustier')));
    await beendeApp(tester);
  });

  testWidgets('die Kategorie vor dem Umstellen zur Umbuchung zählt als Verwendung',
      (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await db.into(db.listenwerte).insert(ListenwerteCompanion.insert(
            liste: Listen.kategorienAusgaben,
            wert: 'Hobby',
            position: 99,
          ));
      Future<void> umgestellt(String vorherTyp) =>
          db.into(db.buchungen).insert(BuchungenCompanion.insert(
                datum: DateTime.utc(2026, 11, 5),
                beschreibung: 'Umgestellt aus $vorherTyp',
                kategorie: 'Umbuchung',
                typ: 'Umbuchung (Abgang)',
                betrag: 40,
                vorherTyp: Value(vorherTyp),
                vorherKategorie: const Value('Hobby'),
              ));
      await umgestellt('Ausgabe');
      // Eine Umbuchung vor dem Umstellen trug ihre Kategorie für keine Liste.
      await umgestellt('Umbuchung (Abgang)');
    });
    await tester.tap(find.text('Einstellungen'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AuswahlChip, 'Auswahllisten'));
    await tester.pumpAndSettle();
    final anbieter = ProviderScope.containerOf(tester.element(find.byType(AppShell)));

    final ausgaben = anbieter.read(kategorieverwendungProvider(Listen.kategorienAusgaben));
    final einnahmen = anbieter.read(kategorieverwendungProvider(Listen.kategorienEinnahmen));
    expect(_zahlen(ausgaben['Hobby']), (1, 0, 0));
    expect(_zahlen(einnahmen['Hobby']), (0, 0, 0));
    // Die Kategorie „Umbuchung“ der Umbuchungen selbst zählt weiter nicht.
    expect(_zahlen(ausgaben['Umbuchung']), (0, 0, 0));
    await beendeApp(tester);
  });
}
