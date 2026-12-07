// „Daten prüfen“: was in einem Bestand ins Leere zeigt – ohne Datenbank.
import 'package:finanzplanung/data/seed/listen.dart' as listen;
import 'package:finanzplanung/domain/datenpruefung/datenpruefung.dart';
import 'package:finanzplanung/domain/posten/zusammenfuehren.dart';
import 'package:finanzplanung/domain/szenarien/szenarien.dart' show kategorieGehalt;
import 'package:finanzplanung/domain/versicherungen/versicherungscheck.dart'
    show kategorieVersicherungen;
import 'package:finanzplanung/domain/zuschuesse/zuschuesse.dart'
    show kategorieKindergeld, kategorienNettoeinkommen;
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart' show kategorieKapitalertraege;
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// Ein Bestand mit zwei Verträgen, einem Kredit und den Listen ab Werk.
  Datenbestand bestand({
    List<String> vertraege = const ['Strom', 'Internet'],
    List<String> kredite = const ['Autokredit'],
    Set<String>? einnahmen,
    Set<String>? ausgaben,
    List<Pruefzahlung> zahlungen = const [],
    List<Kategorietraeger> traeger = const [],
    List<Pruefhandwahl> handwahlen = const [],
    List<Pruefverweis> verwaist = const [],
    List<String> dateifehler = const [],
    List<Pruefposten> posten = const [],
  }) =>
      Datenbestand(
        vertraege: vertraege,
        kredite: kredite,
        kategorienEinnahmen: einnahmen ?? listen.kategorienEinnahmen.toSet(),
        kategorienAusgaben: ausgaben ?? listen.kategorienAusgaben.toSet(),
        zahlungen: zahlungen,
        traeger: traeger,
        handwahlen: handwahlen,
        verwaist: verwaist,
        dateifehler: dateifehler,
        posten: posten,
      );

  /// Ein Glied eines früher geteilten Eintrags.
  Pruefposten glied(
    String tabelle,
    int id,
    String bezeichnung,
    double betrag,
    DateTime beginn, {
    DateTime? ende,
    String kategorie = 'Wohnen',
    int staende = 0,
  }) =>
      (
        tabelle: tabelle,
        id: id,
        bezeichnung: bezeichnung,
        kategorie: kategorie,
        kostenart: tabelle == Prueftabelle.ausgaben ? 'Fix' : null,
        intervall: 'monatlich',
        betrag: betrag,
        beginn: beginn,
        ende: ende,
        staende: staende,
        ruhend: false,
      );

  Pruefzahlung zahlung(
    int id,
    String zuordnung, {
    bool? kredit = false,
    String? zahlungsart,
    int tag = 15,
    double betrag = 49,
  }) =>
      (
        id: id,
        datum: DateTime.utc(2026, 3, tag),
        kredit: kredit,
        zahlungsart: zahlungsart ??
            switch (kredit) { false => 'Vertragszahlung', true => 'Kreditrate', null => '?' },
        zuordnung: zuordnung,
        betrag: betrag,
      );

  Kategorietraeger traeger(String tabelle, String kennung, String kategorie, bool? einnahme) => (
        tabelle: tabelle,
        kennung: kennung,
        bezeichnung: '$tabelle $kennung',
        kategorie: kategorie,
        einnahme: einnahme,
      );

  Pruefhandwahl handwahl(int id, String zuordnung, {bool kredit = false}) => (
        id: id,
        buchungstag: DateTime.utc(2026, 12, 3),
        text: 'Umsatz $id',
        betrag: -95,
        kredit: kredit,
        zuordnung: zuordnung,
      );

  /// Die Kennungen der Zeilen eines Befunds, nach ihrer Tabelle.
  List<String> kennungen(Befund b) => [for (final z in b.zeilen) '${z.tabelle} ${z.kennung}'];

  test('die festen Kategorien sind die, an deren Namen die Rechenlogik hängt', () {
    expect(festeKategorienEinnahmen, {
      kategorieGehalt,
      ...kategorienNettoeinkommen,
      kategorieKindergeld,
      kategorieKapitalertraege,
    });
    expect(
      festeKategorienEinnahmen,
      {'Gehalt', 'Nebeneinkommen', 'Rente', 'Kapitalerträge', 'Kindergeld & Zuschüsse'},
    );
    expect(festeKategorienAusgaben, {kategorieVersicherungen});
    // Ab Werk stehen alle in ihrer Liste.
    expect(listen.kategorienEinnahmen, containsAll(festeKategorienEinnahmen));
    expect(listen.kategorienAusgaben, containsAll(festeKategorienAusgaben));
  });

  test('ein stimmiger Bestand hat keinen Befund', () {
    final befunde = pruefeDaten(bestand(
      zahlungen: [
        zahlung(1, 'Strom'),
        zahlung(2, 'Autokredit', kredit: true),
        zahlung(3, 'Autokredit', kredit: true, zahlungsart: 'Sondertilgung'),
      ],
      traeger: [
        traeger(Prueftabelle.einnahmen, '1', 'Gehalt', true),
        traeger(Prueftabelle.ausgaben, '1', 'Wohnen', false),
        traeger(Prueftabelle.vertraege, '1', 'Energie', false),
        traeger(Prueftabelle.buchungen, '1', 'Sonstiges', true),
        traeger(Prueftabelle.buchungen, '2', 'Sonstiges', false),
        traeger(Prueftabelle.budgets, 'Wohnen', 'Wohnen', false),
        traeger(Prueftabelle.stichworte, '1', 'Gehalt', null),
        traeger(Prueftabelle.importzeilen, '1', 'Kinder', false),
      ],
      handwahlen: [handwahl(1, 'Strom'), handwahl(2, 'Autokredit', kredit: true)],
    ));

    expect(befunde, isEmpty);
  });

  test('Vertragszahlungen ohne Vertrag werden je Name zusammengefasst', () {
    final befunde = pruefeDaten(bestand(zahlungen: [
      zahlung(4, 'Strom alt', tag: 20, betrag: 51),
      zahlung(1, 'Strom'),
      zahlung(3, 'Strom alt', tag: 10),
      zahlung(2, 'Fitness'),
      zahlung(5, 'Strom alt', tag: 10, betrag: 47),
    ]));

    expect(befunde.map((b) => (b.art, b.bezug, b.kredit)), [
      (Befundart.zahlungOhneVertrag, 'Fitness', false),
      (Befundart.zahlungOhneVertrag, 'Strom alt', false),
    ]);
    expect(kennungen(befunde[0]), ['zahlungen 2']);
    // Die Zahlungen eines Befunds stehen nach Tag, am selben Tag nach Kennung.
    final stromAlt = befunde[1];
    expect(kennungen(stromAlt), ['zahlungen 3', 'zahlungen 5', 'zahlungen 4']);
    expect(
      stromAlt.zeilen.map((z) => (z.datum, z.betrag, z.bezeichnung)),
      [
        (DateTime.utc(2026, 3, 10), 49.0, 'Vertragszahlung'),
        (DateTime.utc(2026, 3, 10), 47.0, 'Vertragszahlung'),
        (DateTime.utc(2026, 3, 20), 51.0, 'Vertragszahlung'),
      ],
    );
    expect(stromAlt.abhilfen, {Abhilfe.zuordnen, Abhilfe.loeschen});
  });

  test('ein gleichnamiger Kredit rettet eine Vertragszahlung nicht', () {
    final befunde = pruefeDaten(bestand(zahlungen: [
      zahlung(1, 'Autokredit'),
      zahlung(2, 'Strom', kredit: true),
      // Die genaue Schreibweise zählt.
      zahlung(3, 'strom'),
    ]));

    expect(befunde.map((b) => (b.art, b.bezug, kennungen(b).single)), [
      (Befundart.zahlungOhneVertrag, 'Autokredit', 'zahlungen 1'),
      (Befundart.zahlungOhneVertrag, 'strom', 'zahlungen 3'),
      (Befundart.zahlungOhneKredit, 'Strom', 'zahlungen 2'),
    ]);
  });

  test('Kreditrate und Sondertilgung ohne Kredit', () {
    final befunde = pruefeDaten(bestand(zahlungen: [
      zahlung(1, 'Küche', kredit: true),
      zahlung(2, 'Küche', kredit: true, zahlungsart: 'Sondertilgung', tag: 16),
      zahlung(3, 'Autokredit', kredit: true),
    ]));

    final befund = befunde.single;
    expect((befund.art, befund.bezug, befund.kredit), (Befundart.zahlungOhneKredit, 'Küche', true));
    expect(befund.zeilen.map((z) => (z.kennung, z.bezeichnung)), [
      ('1', 'Kreditrate'),
      ('2', 'Sondertilgung'),
    ]);
    expect(befund.abhilfen, {Abhilfe.zuordnen, Abhilfe.loeschen});
  });

  test('unbekannte Zahlungsart', () {
    final befunde = pruefeDaten(bestand(zahlungen: [
      // Ob es das Ziel gibt, spielt dann keine Rolle.
      zahlung(1, 'Strom', kredit: null, zahlungsart: 'Überweisung'),
      zahlung(2, 'Gibt es nicht', kredit: null, zahlungsart: 'Überweisung'),
      zahlung(3, 'Strom', kredit: null, zahlungsart: ''),
    ]));

    expect(befunde.map((b) => (b.art, b.bezug, b.kredit, kennungen(b).join(', '))), [
      (Befundart.zahlungsartUnbekannt, '', null, 'zahlungen 3'),
      (Befundart.zahlungsartUnbekannt, 'Überweisung', null, 'zahlungen 1, zahlungen 2'),
    ]);
    expect(befunde.first.abhilfen, {Abhilfe.zuordnen, Abhilfe.loeschen});
  });

  test(
      'Kategorie fehlt: je Liste ein Befund, „Kreditraten“ und beide Listen bei Stichwörtern '
      'zählen als vorhanden', () {
    final befunde = pruefeDaten(bestand(traeger: [
      traeger(Prueftabelle.ausgaben, '1', 'Hobby', false),
      traeger(Prueftabelle.vertraege, '2', 'Hobby', false),
      traeger(Prueftabelle.buchungen, '3', 'Hobby', false),
      traeger(Prueftabelle.budgets, 'Hobby', 'Hobby', false),
      traeger(Prueftabelle.importzeilen, '4', 'Hobby', false),
      // Dieselbe Kategorie fehlt auch den Einnahmen – ein eigener Befund.
      traeger(Prueftabelle.buchungen, '5', 'Hobby', true),
      traeger(Prueftabelle.importzeilen, '6', 'Hobby', true),
      // Eine Kategorie der einen Liste gilt nicht für die andere.
      traeger(Prueftabelle.einnahmen, '7', 'Wohnen', true),
      traeger(Prueftabelle.ausgaben, '8', 'Gehalt', false),
      // „Kreditraten“ steht in keiner Liste und ist bei Ausgaben trotzdem wählbar.
      traeger(Prueftabelle.buchungen, '9', 'Kreditraten', false),
      traeger(Prueftabelle.budgets, 'Kreditraten', 'Kreditraten', false),
      traeger(Prueftabelle.importzeilen, '10', 'Kreditraten', false),
      traeger(Prueftabelle.stichworte, '11', 'Kreditraten', null),
      // Eine Buchung des Haushaltsbuchs darf die Kategorie der anderen Liste
      // tragen – dazu zählt bei den Ausgaben auch „Kreditraten“.
      traeger(Prueftabelle.buchungen, '12', 'Kreditraten', true),
      // Einem Stichwort genügt eine der beiden Listen.
      traeger(Prueftabelle.stichworte, '13', 'Gehalt', null),
      traeger(Prueftabelle.stichworte, '14', 'Wohnen', null),
      traeger(Prueftabelle.stichworte, '15', 'Sonstiges', null),
    ]));

    expect(befunde.map((b) => (b.art, b.bezug, b.einnahmen, kennungen(b).join(', '))), [
      (Befundart.kategorieFehlt, 'Gehalt', false, 'ausgaben 8'),
      (Befundart.kategorieFehlt, 'Hobby', true, 'buchungen 5, importzeilen 6'),
      (
        Befundart.kategorieFehlt,
        'Hobby',
        false,
        'ausgaben 1, vertraege 2, buchungen 3, budgets Hobby, importzeilen 4',
      ),
      (Befundart.kategorieFehlt, 'Wohnen', true, 'einnahmen 7'),
    ]);
    for (final befund in befunde) {
      // Löschen träfe Posten, Verträge und Buchungen.
      expect(befund.abhilfen, {Abhilfe.wiederAnlegen, Abhilfe.zuordnen});
      expect(befund.kredit, isNull);
    }
    expect(befunde[1].zeilen.first.bezeichnung, 'buchungen 5');
  });

  test(
      'eine Buchung oder ein Budget mit der Kategorie der anderen Liste ist kein Befund – '
      'andere Träger schon', () {
    final befunde = pruefeDaten(bestand(traeger: [
      // Eine Erstattung: Eingang unter einer Kategorie der Ausgaben.
      traeger(Prueftabelle.buchungen, '1', 'Lebensmittel', true),
      // Eine Rückzahlung: Abbuchung unter einer Kategorie der Einnahmen.
      traeger(Prueftabelle.buchungen, '2', 'Rente', false),
      // Das Budget zeigt auch solche Kategorien als Zeile und lässt dort ein
      // Budget setzen.
      traeger(Prueftabelle.budgets, 'Gehalt', 'Gehalt', false),
      // Posten, Verträge und die Handwahl der Importliste gehören fest zu
      // ihrer Liste.
      traeger(Prueftabelle.einnahmen, '3', 'Lebensmittel', true),
      traeger(Prueftabelle.ausgaben, '4', 'Rente', false),
      traeger(Prueftabelle.vertraege, '5', 'Gehalt', false),
      traeger(Prueftabelle.importzeilen, '6', 'Lebensmittel', true),
      // Steht die Kategorie in keiner Liste, sind auch Buchung und Budget ein
      // Befund.
      traeger(Prueftabelle.buchungen, '7', 'Hobby', true),
      traeger(Prueftabelle.budgets, 'Hobby', 'Hobby', false),
    ]));

    expect(befunde.map((b) => (b.bezug, b.einnahmen, kennungen(b).join(', '))), [
      ('Gehalt', false, 'vertraege 5'),
      ('Hobby', true, 'buchungen 7'),
      ('Hobby', false, 'budgets Hobby'),
      ('Lebensmittel', true, 'einnahmen 3, importzeilen 6'),
      ('Rente', false, 'ausgaben 4'),
    ]);
  });

  test('ein Stichwort ohne Liste zählt zu genau einem Befund: dem der Ausgaben', () {
    final befunde = pruefeDaten(bestand(traeger: [
      traeger(Prueftabelle.stichworte, '1', 'Hobby', null),
      traeger(Prueftabelle.stichworte, '2', 'Tantiemen', null),
      traeger(Prueftabelle.stichworte, '3', 'Haustier', null),
      traeger(Prueftabelle.stichworte, '4', 'Haustier', null),
      traeger(Prueftabelle.buchungen, '5', 'Hobby', true),
      traeger(Prueftabelle.buchungen, '6', 'Hobby', false),
      traeger(Prueftabelle.einnahmen, '7', 'Tantiemen', true),
    ]));

    expect(befunde.map((b) => (b.bezug, b.einnahmen, kennungen(b).join(', '))), [
      // Niemand sonst trägt die Kategorie: Sie fehlt den Ausgaben.
      ('Haustier', false, 'stichworte 3, stichworte 4'),
      // Welche Liste das Stichwort meint, steht nirgends. Es zählt zu den
      // Ausgaben, auch wenn eine Einnahme dieselbe Kategorie trägt.
      ('Hobby', true, 'buchungen 5'),
      ('Hobby', false, 'buchungen 6, stichworte 1'),
      ('Tantiemen', true, 'einnahmen 7'),
      ('Tantiemen', false, 'stichworte 2'),
    ]);
  });

  test('ein Stichwort für eine feste Kategorie der Einnahmen zählt zu den Einnahmen', () {
    // So steht es da, wenn „Gehalt“ früher umbenannt wurde: Die Stichwörter
    // ab Werk tragen den alten Namen noch.
    final befunde = pruefeDaten(bestand(
      einnahmen: {...listen.kategorienEinnahmen}
        ..remove('Gehalt')
        ..add('Lohn & Gehalt'),
      ausgaben: {...listen.kategorienAusgaben}..remove('Versicherungen'),
      traeger: [
        traeger(Prueftabelle.stichworte, '1', 'Gehalt', null),
        traeger(Prueftabelle.stichworte, '2', 'Gehalt', null),
        traeger(Prueftabelle.stichworte, '3', 'Versicherungen', null),
      ],
    ));

    expect(befunde.map((b) => (b.art, b.bezug, b.einnahmen, kennungen(b).join(', '))), [
      // „Wieder anlegen“ und „Ersetzen“ treffen so die Liste, in die der Name gehört.
      (Befundart.kategorieFehlt, 'Gehalt', true, 'stichworte 1, stichworte 2'),
      (Befundart.kategorieFehlt, 'Versicherungen', false, 'stichworte 3'),
      (Befundart.festeKategorieFehlt, 'Gehalt', true, ''),
      (Befundart.festeKategorieFehlt, 'Versicherungen', false, ''),
    ]);
  });

  test('Handwahl auf einen fehlenden Vertrag', () {
    final befunde = pruefeDaten(bestand(handwahlen: [
      handwahl(1, 'Strom alt'),
      handwahl(2, 'Strom'),
      handwahl(3, 'Strom alt'),
      // Ein gleichnamiger Kredit ist kein Vertrag – und umgekehrt.
      handwahl(4, 'Autokredit'),
      handwahl(5, 'Strom', kredit: true),
      handwahl(6, 'Autokredit', kredit: true),
      handwahl(7, 'Strom alt', kredit: true),
    ]));

    expect(befunde.map((b) => (b.art, b.bezug, b.kredit, kennungen(b).join(', '))), [
      (Befundart.handwahlOhneZiel, 'Autokredit', false, 'importzeilen 4'),
      (Befundart.handwahlOhneZiel, 'Strom', true, 'importzeilen 5'),
      (Befundart.handwahlOhneZiel, 'Strom alt', false, 'importzeilen 1, importzeilen 3'),
      (Befundart.handwahlOhneZiel, 'Strom alt', true, 'importzeilen 7'),
    ]);
    final zeile = befunde[2].zeilen.first;
    expect(
      (zeile.bezeichnung, zeile.datum, zeile.betrag),
      ('Umsatz 1', DateTime.utc(2026, 12, 3), -95.0),
    );
    // „Löschen“ heißt hier: nur die Wahl von Hand verwerfen.
    expect(befunde.first.abhilfen, {Abhilfe.loeschen});
  });

  test('Unterzeilen ohne Haupteintrag je Tabelle', () {
    final befunde = pruefeDaten(bestand(verwaist: [
      (tabelle: Prueftabelle.zaehlerstaende, id: 4, haupttabelle: Prueftabelle.zaehler),
      (tabelle: Prueftabelle.preisbestandteile, id: 9, haupttabelle: Prueftabelle.preisstaende),
      (tabelle: Prueftabelle.zaehlerstaende, id: 5, haupttabelle: Prueftabelle.zaehler),
      // Dieselbe Zeile zweimal gemeldet zählt einmal.
      (tabelle: Prueftabelle.zaehlerstaende, id: 4, haupttabelle: Prueftabelle.zaehler),
    ]));

    expect(befunde.map((b) => (b.art, b.bezug, kennungen(b).join(', '))), [
      (Befundart.unterzeileOhneHaupteintrag, 'preisbestandteile', 'preisbestandteile 9'),
      (
        Befundart.unterzeileOhneHaupteintrag,
        'zaehlerstaende',
        'zaehlerstaende 4, zaehlerstaende 5',
      ),
    ]);
    expect(befunde.map((b) => b.zeilen.first.bezeichnung), ['preisstaende', 'zaehler']);
    expect(befunde.first.abhilfen, {Abhilfe.loeschen});
  });

  test('doppelter Name wird nur gemeldet', () {
    final befunde = pruefeDaten(bestand(
      vertraege: ['Strom', 'Internet', 'Strom', 'Auto', 'Strom'],
      kredite: ['Auto', 'Küche', 'Küche'],
      // Zahlungen auf einen doppelten Namen haben ein Ziel.
      zahlungen: [zahlung(1, 'Strom'), zahlung(2, 'Küche', kredit: true)],
    ));

    expect(befunde.map((b) => (b.art, b.bezug, b.kredit, kennungen(b).join(', '))), [
      (Befundart.nameDoppelt, 'Strom', false, 'vertraege Strom, vertraege Strom, vertraege Strom'),
      (Befundart.nameDoppelt, 'Küche', true, 'kredite Küche, kredite Küche'),
    ]);
    // Ein Vertrag und ein Kredit dürfen gleich heißen.
    expect(befunde.map((b) => b.bezug), isNot(contains('Auto')));
    expect(befunde.map((b) => b.abhilfen), everyElement(isEmpty));
  });

  test('eine feste Kategorie fehlt', () {
    final befunde = pruefeDaten(bestand(
      einnahmen: {'Lohn', 'Nebeneinkommen', 'Rente', 'Kindergeld & Zuschüsse', 'Versicherungen'},
      ausgaben: {'Wohnen', 'Gehalt', 'Kapitalerträge'},
    ));

    // Die gleichnamige Kategorie der anderen Liste zählt nicht.
    expect(befunde.map((b) => (b.art, b.bezug, b.einnahmen)), [
      (Befundart.festeKategorieFehlt, 'Gehalt', true),
      (Befundart.festeKategorieFehlt, 'Kapitalerträge', true),
      (Befundart.festeKategorieFehlt, 'Versicherungen', false),
    ]);
    for (final befund in befunde) {
      expect(befund.zeilen, isEmpty);
      expect(befund.abhilfen, {Abhilfe.wiederAnlegen});
    }
  });

  test('eine beschädigte Datei steht an erster Stelle', () {
    final befunde = pruefeDaten(bestand(
      dateifehler: ['row 7 missing from index sqlite_autoindex_zaehler_1', 'wrong # of entries'],
      zahlungen: [zahlung(1, 'Fitness')],
    ));

    expect(befunde.map((b) => b.art), [Befundart.dateiBeschaedigt, Befundart.zahlungOhneVertrag]);
    expect(befunde.first.zeilen.map((z) => z.bezeichnung), [
      'row 7 missing from index sqlite_autoindex_zaehler_1',
      'wrong # of entries',
    ]);
    expect(befunde.first.abhilfen, isEmpty);
  });

  test('die Befunde kommen in fester Reihenfolge', () {
    final befunde = pruefeDaten(bestand(
      vertraege: ['Strom', 'Strom'],
      einnahmen: {...listen.kategorienEinnahmen}..remove('Rente'),
      dateifehler: ['kaputt'],
      zahlungen: [
        zahlung(1, 'x', kredit: null),
        zahlung(2, 'Küche', kredit: true),
        zahlung(3, 'Fitness'),
      ],
      traeger: [traeger(Prueftabelle.ausgaben, '1', 'Hobby', false)],
      handwahlen: [handwahl(1, 'Fitness')],
      verwaist: [(tabelle: Prueftabelle.lieferungen, id: 1, haupttabelle: Prueftabelle.zaehler)],
      posten: [
        glied(Prueftabelle.einnahmen, 1, 'Gehalt', 3000, DateTime.utc(2025),
            ende: DateTime.utc(2025, 12, 31), kategorie: 'Gehalt'),
        glied(Prueftabelle.einnahmen, 2, 'Gehalt', 3100, DateTime.utc(2026), kategorie: 'Gehalt'),
      ],
    ));

    expect(befunde.map((b) => b.art), Befundart.values);
  });

  test('früher geteilte Einträge kommen als Angebot, Einnahmen zuerst, dann nach Bezeichnung',
      () {
    final befunde = pruefeDaten(bestand(posten: [
      // Absichtlich durcheinander und mit überschneidenden ids.
      glied(Prueftabelle.ausgaben, 3, 'Warmmiete', 1127.51, DateTime.utc(2026, 11), staende: 1),
      glied(Prueftabelle.ausgaben, 1, 'Warmmiete', 1050, DateTime.utc(2024),
          ende: DateTime.utc(2025, 6, 30)),
      glied(Prueftabelle.ausgaben, 4, 'Strom', 80, DateTime.utc(2025),
          ende: DateTime.utc(2025, 12, 31), kategorie: 'Energie'),
      glied(Prueftabelle.ausgaben, 2, 'Warmmiete', 1086.86, DateTime.utc(2025, 7),
          ende: DateTime.utc(2026, 10, 31), staende: 2),
      glied(Prueftabelle.ausgaben, 5, 'Strom', 95, DateTime.utc(2026), kategorie: 'Energie'),
      glied(Prueftabelle.einnahmen, 1, 'Zinsen', 10, DateTime.utc(2025),
          ende: DateTime.utc(2025, 12, 31), kategorie: 'Kapitalerträge'),
      glied(Prueftabelle.einnahmen, 2, 'Zinsen', 12, DateTime.utc(2026),
          kategorie: 'Kapitalerträge'),
      // Ein Eintrag für sich ist nicht geteilt.
      glied(Prueftabelle.einnahmen, 3, 'Gehalt', 3000, DateTime.utc(2026), kategorie: 'Gehalt'),
    ]));

    expect(befunde.map((b) => b.art), List.filled(3, Befundart.postenGeteilt));
    expect(befunde.map((b) => (b.einnahmen, b.bezug, b.staende)), [
      (true, 'Zinsen', 1),
      (false, 'Strom', 1),
      // Zwei weitere Glieder und ihre drei eigenen Betragsänderungen.
      (false, 'Warmmiete', 5),
    ]);
    final miete = befunde.last;
    expect(miete.abhilfen, {Abhilfe.zusammenfuehren});
    expect(miete.kredit, isNull);
    expect(
      miete.zeilen.map((z) => (z.tabelle, z.kennung, z.bezeichnung, z.datum, z.betrag)),
      [
        (Prueftabelle.ausgaben, '1', 'Warmmiete', DateTime.utc(2024), 1050.0),
        (Prueftabelle.ausgaben, '2', 'Warmmiete', DateTime.utc(2025, 7), 1086.86),
        (Prueftabelle.ausgaben, '3', 'Warmmiete', DateTime.utc(2026, 11), 1127.51),
      ],
    );
    expect(befunde.first.zeilen.map((z) => (z.tabelle, z.kennung)), [
      (Prueftabelle.einnahmen, '1'),
      (Prueftabelle.einnahmen, '2'),
    ]);
  });
}
