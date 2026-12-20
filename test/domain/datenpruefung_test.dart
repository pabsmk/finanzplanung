// „Daten prüfen“: was in einem Bestand ins Leere zeigt – ohne Datenbank.
import 'package:finanzplanung/data/buchungen_repository.dart'
    show
        buchungskategorieUmbuchung,
        buchungstypAusgabe,
        buchungstypEinnahme,
        buchungstypErstattung,
        buchungstypUmbuchungAbgang,
        buchungstypUmbuchungZugang;
import 'package:finanzplanung/data/seed/listen.dart' as listen;
import 'package:finanzplanung/domain/datenpruefung/datenpruefung.dart';
import 'package:finanzplanung/domain/konten/konten.dart'
    show kontoartGirokonto, kontoartKreditkarte, kontoartTagesgeld;
import 'package:finanzplanung/domain/posten/zusammenfuehren.dart';
import 'package:finanzplanung/domain/szenarien/szenarien.dart' show kategorieGehalt;
import 'package:finanzplanung/domain/versicherungen/versicherungscheck.dart'
    show kategorieVersicherungen;
import 'package:finanzplanung/domain/zuschuesse/zuschuesse.dart'
    show kategorieKindergeld, kategorienNettoeinkommen;
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart' show kategorieKapitalertraege;
import 'package:flutter_test/flutter_test.dart';

/// Das eine Konto nach der Umstellung: Konto aus der Umstellung und Hauptkonto.
const Pruefkonto _girokonto = (
  id: 1,
  name: 'Girokonto',
  art: kontoartGirokonto,
  bestand: true,
  hauptkonto: true,
  geschlossenAm: null,
  position: 1,
  anfangsstand: null,
  anfangsstandAm: null,
);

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
    List<Pruefbuchung> buchungen = const [],
    List<Pruefstichwort> stichwortzuordnungen = const [],
    List<Pruefkonto> konten = const [_girokonto],
    List<Pruefkontoverweis> kontoverweise = const [],
    List<Pruefbewegung> ohneKontoId = const [],
    Map<int, String> stichwortziele = const {},
    Map<int, int> zielkontenAusgaben = const {},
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
        buchungen: buchungen,
        stichwortzuordnungen: stichwortzuordnungen,
        konten: konten,
        kontoverweise: kontoverweise,
        ohneKontoId: ohneKontoId,
        stichwortziele: stichwortziele,
        zielkontenAusgaben: zielkontenAusgaben,
      );

  /// Eine Buchung, die keine Umbuchung ist; ab Werk eine Einnahme.
  Pruefbuchung buchung(
    int id,
    String kategorie, {
    String typ = buchungstypEinnahme,
    bool bekannt = true,
    bool einnahme = true,
    DateTime? datum,
    double betrag = 20,
  }) =>
      (
        id: id,
        datum: datum ?? DateTime.utc(2026, 11, 30),
        beschreibung: 'Buchung $id',
        kategorie: kategorie,
        typ: typ,
        bekannt: bekannt,
        einnahme: einnahme,
        betrag: betrag,
      );

  /// Eine Buchung mit einem Typ, den die App nicht kennt.
  Pruefbuchung unbekannt(int id, String typ, {DateTime? datum, double betrag = 15}) =>
      buchung(id, 'Lebensmittel',
          typ: typ, bekannt: false, einnahme: false, datum: datum, betrag: betrag);

  Pruefstichwort stichwort(int id, String zuordnung, Stichwortbezug bezug) =>
      (id: id, stichwort: 'Stichwort $id', bezug: bezug, zuordnung: zuordnung);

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

  Pruefkonto konto(
    int id,
    String name, {
    String art = kontoartGirokonto,
    bool bestand = false,
    bool hauptkonto = false,
    DateTime? geschlossenAm,
    int? position,
    double? anfangsstand,
    DateTime? anfangsstandAm,
  }) =>
      (
        id: id,
        name: name,
        art: art,
        bestand: bestand,
        hauptkonto: hauptkonto,
        geschlossenAm: geschlossenAm,
        position: position ?? id,
        anfangsstand: anfangsstand,
        anfangsstandAm: anfangsstandAm,
      );

  /// Eine Zeile aus [tabelle], die auf das Konto [konto] zeigt – ab Werk mit
  /// einem Verweis, mit [eigenes] über ihre eigene Kontospalte.
  Pruefkontoverweis verweis(
    String tabelle,
    int id,
    int konto, {
    bool eigenes = false,
    int? eigenesKonto,
    String? typ,
    DateTime? datum,
    double? betrag,
    String? bezeichnung,
  }) =>
      (
        tabelle: tabelle,
        id: id,
        konto: konto,
        eigenes: eigenes,
        eigenesKonto: eigenesKonto,
        bezeichnung: bezeichnung ?? '$tabelle $id',
        datum: datum,
        betrag: betrag,
        typ: typ,
        wirkung: null,
      );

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
      // Posten und Verträge gehören fest zu ihrer Liste; ein Eingang der
      // Importliste unter einer Kategorie der Ausgaben wird eine Erstattung.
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
      ('Lebensmittel', true, 'einnahmen 3'),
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

  /// Ein Bestand, in dem jede Befundart aus der Zeit vor den Konten einmal
  /// vorkommt.
  Datenbestand alleAltenArten({
    List<Pruefkonto> konten = const [_girokonto],
    List<Pruefkontoverweis> kontoverweise = const [],
  }) =>
      bestand(
        vertraege: ['Strom', 'Strom'],
        einnahmen: {...listen.kategorienEinnahmen}..remove('Rente'),
        ausgaben: {...listen.kategorienAusgaben, 'Umbuchung'},
        dateifehler: ['kaputt'],
        zahlungen: [
          zahlung(1, 'x', kredit: null),
          zahlung(2, 'Küche', kredit: true),
          zahlung(3, 'Fitness'),
        ],
        traeger: [traeger(Prueftabelle.ausgaben, '1', 'Hobby', false)],
        handwahlen: [handwahl(1, 'Fitness')],
        buchungen: [unbekannt(1, 'Bonus'), buchung(2, 'Lebensmittel')],
        stichwortzuordnungen: [stichwort(1, 'Fitness', Stichwortbezug.vertrag)],
        verwaist: [(tabelle: Prueftabelle.lieferungen, id: 1, haupttabelle: Prueftabelle.zaehler)],
        posten: [
          glied(Prueftabelle.einnahmen, 1, 'Gehalt', 3000, DateTime.utc(2025),
              ende: DateTime.utc(2025, 12, 31), kategorie: 'Gehalt'),
          glied(Prueftabelle.einnahmen, 2, 'Gehalt', 3100, DateTime.utc(2026), kategorie: 'Gehalt'),
        ],
        konten: konten,
        kontoverweise: kontoverweise,
      );

  test('die Befunde kommen in fester Reihenfolge', () {
    final befunde = pruefeDaten(alleAltenArten(
      konten: [
        // Zwei Konten aus der Umstellung, keines ist Hauptkonto.
        konto(1, 'Girokonto', bestand: true),
        konto(2, 'Giro Alltag', bestand: true),
        konto(3, 'Depot neu', anfangsstandAm: DateTime.utc(2026, 10)),
      ],
      kontoverweise: [
        verweis(Prueftabelle.buchungen, 5, 9, eigenes: true),
        verweis(Prueftabelle.stichworte, 6, 9),
        verweis(Prueftabelle.kontoabgleiche, 7, 9, eigenes: true),
        verweis(Prueftabelle.buchungen, 8, 2, typ: buchungstypAusgabe),
        // Ein Konto an zwei Vermögenspositionen, damit auch diese Befundart
        // einmal vorkommt; die Erwartung bleibt die Reihenfolge der Befundarten.
        verweis(Prueftabelle.vermoegenspositionen, 2, 1),
        verweis(Prueftabelle.vermoegenspositionen, 1, 1),
      ],
    ));

    expect(befunde.map((b) => b.art), Befundart.values);
  });

  test('ein Konto wie nach der Umstellung, dieselben Befunde', () {
    final befunde = pruefeDaten(alleAltenArten());

    expect(befunde.map((b) => (b.art, b.bezug, kennungen(b).join(', '))), [
      (Befundart.dateiBeschaedigt, '', ' '),
      (Befundart.zahlungOhneVertrag, 'Fitness', 'zahlungen 3'),
      (Befundart.zahlungOhneKredit, 'Küche', 'zahlungen 2'),
      (Befundart.zahlungsartUnbekannt, '?', 'zahlungen 1'),
      (Befundart.buchungstypUnbekannt, 'Bonus', 'buchungen 1'),
      (Befundart.kategorieFehlt, 'Hobby', 'ausgaben 1'),
      (Befundart.handwahlOhneZiel, 'Fitness', 'importzeilen 1'),
      (Befundart.stichwortOhneZiel, 'Fitness', 'stichworte 1'),
      (Befundart.unterzeileOhneHaupteintrag, 'lieferungen', 'lieferungen 1'),
      (Befundart.nameDoppelt, 'Strom', 'vertraege Strom, vertraege Strom'),
      (Befundart.festeKategorieFehlt, 'Rente', ''),
      (Befundart.kategorieUmbuchungInListe, 'Umbuchung', ''),
      (Befundart.einnahmeUnterAusgaben, 'Lebensmittel', 'buchungen 2'),
      (Befundart.postenGeteilt, 'Gehalt', 'einnahmen 1, einnahmen 2'),
    ]);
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

  test('geteilte Ausgaben bilden nur mit demselben Zielkonto eine Kette', () {
    List<String> ketten(Map<int, int> zielkonten) => [
          for (final b in pruefeDaten(bestand(
            posten: [
              glied(Prueftabelle.ausgaben, 1, 'Sparrate', 100, DateTime.utc(2025),
                  ende: DateTime.utc(2025, 12, 31)),
              glied(Prueftabelle.ausgaben, 2, 'Sparrate', 150, DateTime.utc(2026)),
            ],
            zielkontenAusgaben: zielkonten,
          )))
            '${b.art.name} ${kennungen(b).join(', ')}',
        ];

    // Verschiedene Zielkonten oder nur eines mit Zielkonto: Das Zusammenführen
    // lehnte die Kette ab, also bietet die Prüfung sie nicht an.
    expect(ketten({1: 4, 2: 5}), isEmpty);
    expect(ketten({1: 4}), isEmpty);
    expect(ketten({2: 4}), isEmpty);
    // Dasselbe Zielkonto oder keines: eine Kette.
    expect(ketten({1: 4, 2: 4}), ['postenGeteilt ausgaben 1, ausgaben 2']);
    expect(ketten(const {}), ['postenGeteilt ausgaben 1, ausgaben 2']);
  });

  test('Zielkonten zählen nur bei Ausgaben; die Ketten stehen über alle Zielkonten nach '
      'Bezeichnung', () {
    final befunde = pruefeDaten(bestand(
      posten: [
        glied(Prueftabelle.ausgaben, 7, 'Bausparen', 50, DateTime.utc(2025),
            ende: DateTime.utc(2025, 12, 31)),
        glied(Prueftabelle.ausgaben, 8, 'Bausparen', 60, DateTime.utc(2026)),
        glied(Prueftabelle.ausgaben, 1, 'Warmmiete', 1050, DateTime.utc(2025),
            ende: DateTime.utc(2025, 12, 31)),
        glied(Prueftabelle.ausgaben, 2, 'Warmmiete', 1100, DateTime.utc(2026)),
        glied(Prueftabelle.ausgaben, 3, 'Bausparen', 40, DateTime.utc(2025),
            ende: DateTime.utc(2025, 12, 31)),
        glied(Prueftabelle.ausgaben, 4, 'Bausparen', 45, DateTime.utc(2026)),
        // Dieselben ids wie die Ausgaben 1 und 2 – Einnahmen haben kein Zielkonto.
        glied(Prueftabelle.einnahmen, 1, 'Zinsen', 10, DateTime.utc(2025),
            ende: DateTime.utc(2025, 12, 31), kategorie: 'Kapitalerträge'),
        glied(Prueftabelle.einnahmen, 2, 'Zinsen', 12, DateTime.utc(2026),
            kategorie: 'Kapitalerträge'),
      ],
      zielkontenAusgaben: {7: 4, 8: 4, 3: 5, 4: 5, 1: 4},
    ));

    expect(befunde.map((b) => (b.art, b.einnahmen, b.bezug, kennungen(b).join(', '))), [
      (Befundart.postenGeteilt, true, 'Zinsen', 'einnahmen 1, einnahmen 2'),
      (Befundart.postenGeteilt, false, 'Bausparen', 'ausgaben 3, ausgaben 4'),
      (Befundart.postenGeteilt, false, 'Bausparen', 'ausgaben 7, ausgaben 8'),
    ]);
  });

  test('die feste Kategorie der Umbuchung heißt in Domäne und Datenschicht gleich', () {
    expect(kategorieUmbuchung, buchungskategorieUmbuchung);
  });

  test('Buchungen mit unbekanntem Typ: je Typ ein Befund, nach Typ sortiert', () {
    final befunde = pruefeDaten(bestand(buchungen: [
      unbekannt(4, 'Bonus', datum: DateTime.utc(2026, 11, 30)),
      buchung(1, 'Gehalt'),
      unbekannt(3, 'Bonus', datum: DateTime.utc(2026, 10, 2), betrag: 30),
      unbekannt(5, '', datum: DateTime.utc(2026, 9, 1)),
      unbekannt(2, 'Bonus', datum: DateTime.utc(2026, 11, 30)),
      unbekannt(6, 'Abgang'),
      buchung(7, 'Wohnen', typ: buchungstypAusgabe, einnahme: false),
    ]));

    expect(befunde.map((b) => (b.art, b.bezug, kennungen(b).join(', '))), [
      // Ein leerer Typ ist ein eigener Befund.
      (Befundart.buchungstypUnbekannt, '', 'buchungen 5'),
      (Befundart.buchungstypUnbekannt, 'Abgang', 'buchungen 6'),
      // Nach Tag, am selben Tag nach Kennung.
      (Befundart.buchungstypUnbekannt, 'Bonus', 'buchungen 3, buchungen 2, buchungen 4'),
    ]);
    final bonus = befunde.last;
    expect(
      bonus.zeilen.map((z) => (z.bezeichnung, z.datum, z.betrag)),
      [
        ('Buchung 3', DateTime.utc(2026, 10, 2), 30.0),
        ('Buchung 2', DateTime.utc(2026, 11, 30), 15.0),
        ('Buchung 4', DateTime.utc(2026, 11, 30), 15.0),
      ],
    );
    expect(befunde.map((b) => b.abhilfen), everyElement(isEmpty));
  });

  test('Stichwort zeigt ins Leere: je Bezug und Name ein Befund', () {
    final befunde = pruefeDaten(bestand(
      vertraege: ['Strom', 'Handy'],
      kredite: ['Autokredit', 'Handy'],
      stichwortzuordnungen: [
        // In Ordnung: Vertrag und Kredit gibt es.
        stichwort(1, 'Strom', Stichwortbezug.vertrag),
        stichwort(2, 'Autokredit', Stichwortbezug.kredit),
        // Ein gleichnamiger Kredit rettet einen Vertrag nicht – und umgekehrt.
        stichwort(3, 'Autokredit', Stichwortbezug.vertrag),
        stichwort(4, 'Strom', Stichwortbezug.kredit),
        // Ohne Art zeigt die Zuordnung immer ins Leere, auch wenn es den
        // Namen als Vertrag und als Kredit gibt.
        stichwort(5, 'Handy', Stichwortbezug.ohneArt),
        // Gleicher Name: Vertrag, Kredit, ohne Art; Zeilen wie eingegeben.
        stichwort(9, 'Alt', Stichwortbezug.ohneArt),
        stichwort(8, 'Alt', Stichwortbezug.kredit),
        stichwort(7, 'Alt', Stichwortbezug.vertrag),
        stichwort(6, 'Alt', Stichwortbezug.vertrag),
      ],
    ));

    expect(befunde.map((b) => (b.art, b.bezug, b.kredit, kennungen(b).join(', '))), [
      (Befundart.stichwortOhneZiel, 'Alt', false, 'stichworte 7, stichworte 6'),
      (Befundart.stichwortOhneZiel, 'Alt', true, 'stichworte 8'),
      (Befundart.stichwortOhneZiel, 'Alt', null, 'stichworte 9'),
      (Befundart.stichwortOhneZiel, 'Autokredit', false, 'stichworte 3'),
      (Befundart.stichwortOhneZiel, 'Handy', null, 'stichworte 5'),
      (Befundart.stichwortOhneZiel, 'Strom', true, 'stichworte 4'),
    ]);
    expect(befunde.first.zeilen.map((z) => z.bezeichnung), ['Stichwort 7', 'Stichwort 6']);
    // „Löschen“ heißt hier: nur die gemerkte Zuordnung verwerfen.
    expect(befunde.map((b) => b.abhilfen), everyElement({Abhilfe.loeschen}));
  });

  test('Kategorie „Umbuchung“ in einer Liste: je Liste ein Befund, Einnahmen zuerst', () {
    final befunde = pruefeDaten(bestand(
      einnahmen: {...listen.kategorienEinnahmen, 'Umbuchung'},
      ausgaben: {...listen.kategorienAusgaben, 'Umbuchung'},
    ));

    expect(befunde.map((b) => (b.art, b.bezug, b.einnahmen, b.zeilen.length)), [
      (Befundart.kategorieUmbuchungInListe, 'Umbuchung', true, 0),
      (Befundart.kategorieUmbuchungInListe, 'Umbuchung', false, 0),
    ]);
    expect(befunde.map((b) => b.abhilfen), everyElement(isEmpty));

    // Nur genau diese Schreibung.
    expect(
      pruefeDaten(bestand(ausgaben: {...listen.kategorienAusgaben, 'umbuchung', 'Umbuchungen'})),
      isEmpty,
    );
  });

  test('Einnahmen unter Ausgaben-Kategorien: je Kategorie ein Angebot', () {
    final befunde = pruefeDaten(bestand(
      ausgaben: {...listen.kategorienAusgaben, 'Kreditraten', 'Umbuchung'},
      buchungen: [
        buchung(3, 'Lebensmittel', datum: DateTime.utc(2026, 4, 28), betrag: 52.4),
        buchung(1, 'Gesundheit & Pflege', datum: DateTime.utc(2026, 6, 9), betrag: 120),
        buchung(2, 'Lebensmittel', datum: DateTime.utc(2025, 12, 12), betrag: 12.4),
        // Eine Erstattung oder Ausgabe wirkt nicht als Einnahme.
        buchung(4, 'Lebensmittel', typ: buchungstypErstattung, einnahme: false),
        buchung(5, 'Wohnen', typ: buchungstypAusgabe, einnahme: false),
        // Ab Werk führen beide Listen „Sonstiges“.
        buchung(6, 'Sonstiges'),
        // „Kreditraten“ und „Umbuchung“ nie, auch wenn die Ausgaben sie führen.
        buchung(7, 'Kreditraten'),
        buchung(8, 'Umbuchung'),
        // Eine Kategorie ohne Liste ist „Kategorie fehlt“ – wenn sie Träger ist.
        buchung(9, 'Hobby'),
        buchung(10, 'Gehalt'),
      ],
    ));

    // „Umbuchung“ in der Ausgabenliste ist für sich ein Befund.
    expect(befunde.map((b) => (b.art, b.bezug, kennungen(b).join(', '))), [
      (Befundart.kategorieUmbuchungInListe, 'Umbuchung', ''),
      (Befundart.einnahmeUnterAusgaben, 'Gesundheit & Pflege', 'buchungen 1'),
      (Befundart.einnahmeUnterAusgaben, 'Lebensmittel', 'buchungen 2, buchungen 3'),
    ]);
    final lebensmittel = befunde.last;
    expect(lebensmittel.zeilen.map((z) => (z.bezeichnung, z.datum, z.betrag)), [
      ('Buchung 2', DateTime.utc(2025, 12, 12), 12.4),
      ('Buchung 3', DateTime.utc(2026, 4, 28), 52.4),
    ]);
    expect(lebensmittel.abhilfen, {Abhilfe.alsErstattung});
  });

  test('eine Budgetänderung gilt wie ein Budget: mit Liste kein Befund, ohne Liste schon', () {
    final befunde = pruefeDaten(bestand(traeger: [
      traeger(Prueftabelle.budgetstaende, '1', 'Lebensmittel', false),
      // Auch die Kategorie der anderen Liste – wie beim Budget.
      traeger(Prueftabelle.budgetstaende, '2', 'Rente', false),
      traeger(Prueftabelle.budgetstaende, '3', 'Kreditraten', false),
      traeger(Prueftabelle.budgetstaende, '4', 'Urlaub', false),
      traeger(Prueftabelle.budgets, 'Urlaub', 'Urlaub', false),
      traeger(Prueftabelle.budgetstaende, '5', 'Urlaub', false),
    ]));

    expect(befunde.map((b) => (b.art, b.bezug, b.einnahmen, kennungen(b).join(', '))), [
      (
        Befundart.kategorieFehlt,
        'Urlaub',
        false,
        'budgetstaende 4, budgets Urlaub, budgetstaende 5',
      ),
    ]);
  });

  test('Stichwort und Handwahl „Umbuchung“ sind kein Befund, andere Träger schon', () {
    final befunde = pruefeDaten(bestand(traeger: [
      // Im Kontoimport meint der Name immer die Umbuchung.
      traeger(Prueftabelle.stichworte, '1', 'Umbuchung', null),
      traeger(Prueftabelle.importzeilen, '2', 'Umbuchung', false),
      traeger(Prueftabelle.importzeilen, '3', 'Umbuchung', true),
      // Eine Buchung vom Typ „Ausgabe“ unter „Umbuchung“ zählt wie jede andere.
      traeger(Prueftabelle.buchungen, '4', 'Umbuchung', false),
      traeger(Prueftabelle.budgets, 'Umbuchung', 'Umbuchung', false),
    ]));

    final befund = befunde.single;
    expect(
      (befund.art, befund.bezug, befund.einnahmen, kennungen(befund).join(', ')),
      (Befundart.kategorieFehlt, 'Umbuchung', false, 'buchungen 4, budgets Umbuchung'),
    );
    // Der Name ist fest vergeben – anlegen lässt er sich nicht wieder.
    expect(befund.abhilfen, {Abhilfe.zuordnen});

    // Führt die Liste den Namen, bleiben Stichwort und Handwahl ebenso still.
    expect(
      pruefeDaten(bestand(
        ausgaben: {...listen.kategorienAusgaben, 'Umbuchung'},
        traeger: [
          traeger(Prueftabelle.stichworte, '1', 'Umbuchung', null),
          traeger(Prueftabelle.importzeilen, '2', 'Umbuchung', true),
        ],
      )).map((b) => b.art),
      [Befundart.kategorieUmbuchungInListe],
    );
  });

  test('ein Eingang mit Handwahl „Kreditraten“ oder ohne Liste bleibt ein Befund der Einnahmen',
      () {
    final befunde = pruefeDaten(bestand(
      ausgaben: {...listen.kategorienAusgaben, 'Kreditraten'},
      traeger: [
        traeger(Prueftabelle.importzeilen, '1', 'Kreditraten', true),
        traeger(Prueftabelle.importzeilen, '2', 'Hobby', true),
        // Eine Abbuchung mit „Kreditraten“ ist in Ordnung.
        traeger(Prueftabelle.importzeilen, '3', 'Kreditraten', false),
        // Ein Eingang unter einer Kategorie nur der Ausgaben wird eine Erstattung.
        traeger(Prueftabelle.importzeilen, '4', 'Wohnen', true),
      ],
    ));

    expect(befunde.map((b) => (b.art, b.bezug, b.einnahmen, kennungen(b).join(', '))), [
      (Befundart.kategorieFehlt, 'Hobby', true, 'importzeilen 2'),
      (Befundart.kategorieFehlt, 'Kreditraten', true, 'importzeilen 1'),
    ]);
  });

  group('Konten', () {
    test('genau ein Konto aus der Umstellung – mehrere oder keines sind ein Befund', () {
      final mehrere = pruefeDaten(bestand(konten: [
        konto(4, 'Giro Alltag', bestand: true),
        konto(2, 'Tagesgeld Beispielbank', art: kontoartTagesgeld),
        konto(1, 'Girokonto', bestand: true, hauptkonto: true),
      ])).single;
      expect(
        (mehrere.art, mehrere.bezug, kennungen(mehrere).join(', ')),
        (Befundart.bestandskontoUngueltig, '', 'konten 1, konten 4'),
      );
      expect(mehrere.zeilen.map((z) => (z.bezeichnung, z.datum)), [
        ('Girokonto', null),
        ('Giro Alltag', null),
      ]);
      expect(mehrere.abhilfen, {Abhilfe.festlegen});

      // Ohne jedes Konto: ein Befund ohne Zeilen, kein Befund zum Hauptkonto.
      final keines = pruefeDaten(bestand(konten: const [])).single;
      expect(keines.art, Befundart.bestandskontoUngueltig);
      expect(keines.zeilen, isEmpty);
      expect(keines.abhilfen, {Abhilfe.festlegen});

      // Konten, aber keines aus der Umstellung: ebenso ohne Zeilen.
      final ohne = pruefeDaten(bestand(konten: [konto(3, 'Giro Alltag', hauptkonto: true)]));
      expect(ohne.map((b) => (b.art, b.zeilen.length)), [(Befundart.bestandskontoUngueltig, 0)]);

      // Ein geschlossenes Konto aus der Umstellung allein ist in Ordnung.
      expect(
        pruefeDaten(bestand(konten: [
          konto(1, 'Girokonto', bestand: true, geschlossenAm: DateTime.utc(2026, 6, 30)),
          konto(2, 'Giro Alltag', hauptkonto: true),
        ])),
        isEmpty,
      );
    });

    test('mehrere geschlossene Konten aus der Umstellung tragen ihr Schließdatum', () {
      final befund = pruefeDaten(bestand(konten: [
        konto(1, 'Girokonto', bestand: true, geschlossenAm: DateTime.utc(2026, 6, 30)),
        konto(2, 'Giro Alltag', bestand: true, hauptkonto: true),
      ])).single;
      expect(befund.zeilen.map((z) => (z.kennung, z.datum)), [
        ('1', DateTime.utc(2026, 6, 30)),
        ('2', null),
      ]);
    });

    test('genau ein offenes Hauptkonto', () {
      Befund? hauptkonto(List<Pruefkonto> konten) {
        final befunde = pruefeDaten(bestand(konten: konten));
        return befunde.isEmpty ? null : befunde.single;
      }

      // Zwei offene Hauptkonten: nach (position, id), ohne Datum.
      final zwei = hauptkonto([
        konto(1, 'Girokonto', bestand: true),
        konto(3, 'Giro Alltag', hauptkonto: true, position: 1),
        konto(2, 'Tagesgeld Beispielbank', hauptkonto: true, position: 2),
        konto(4, 'Giro alt', hauptkonto: true, geschlossenAm: DateTime.utc(2026, 6, 30)),
      ])!;
      expect(
        (zwei.art, zwei.bezug, kennungen(zwei).join(', ')),
        (Befundart.hauptkontoUngueltig, '', 'konten 3, konten 2'),
      );
      expect(zwei.zeilen.map((z) => z.datum), [null, null]);
      expect(zwei.abhilfen, {Abhilfe.festlegen});

      // Nur ein geschlossenes Hauptkonto: die Zeile trägt das Schließdatum.
      final geschlossen = hauptkonto([
        konto(1, 'Girokonto', bestand: true),
        konto(2, 'Giro alt', hauptkonto: true, geschlossenAm: DateTime.utc(2026, 6, 30)),
      ])!;
      expect(
        geschlossen.zeilen.map((z) => (z.kennung, z.bezeichnung, z.datum)),
        [('2', 'Giro alt', DateTime.utc(2026, 6, 30))],
      );

      // Ein offenes neben einem geschlossenen Hauptkonto: kein Befund.
      expect(
        hauptkonto([
          konto(1, 'Girokonto', bestand: true, hauptkonto: true),
          konto(2, 'Giro alt', hauptkonto: true, geschlossenAm: DateTime.utc(2026, 6, 30)),
        ]),
        isNull,
      );

      // Kein Hauptkonto: ein Befund ohne Zeilen.
      final keines = hauptkonto([konto(1, 'Girokonto', bestand: true)])!;
      expect(keines.art, Befundart.hauptkontoUngueltig);
      expect(keines.zeilen, isEmpty);
    });

    test('Bewegungen zu einem Konto, das es nicht gibt – je Kennung ein Befund', () {
      final befunde = pruefeDaten(bestand(kontoverweise: [
        verweis(Prueftabelle.importzeilen, 4, 7,
            eigenes: true, datum: DateTime.utc(2026, 1, 3), betrag: -12),
        verweis(Prueftabelle.zahlungen, 3, 7,
            eigenes: true, datum: DateTime.utc(2026, 1, 2), betrag: 49),
        verweis(Prueftabelle.buchungen, 2, 7,
            eigenes: true, datum: DateTime.utc(2026, 2, 1), betrag: 20),
        verweis(Prueftabelle.buchungen, 1, 7,
            eigenes: true, datum: DateTime.utc(2026, 2, 1), betrag: 30),
        verweis(Prueftabelle.buchungen, 6, 7,
            eigenes: true, datum: DateTime.utc(2026, 1, 15), betrag: 10),
        // Auch 0 ist an der eigenen Kontospalte ein Konto, das es nicht gibt.
        verweis(Prueftabelle.buchungen, 5, 0, eigenes: true, datum: DateTime.utc(2026, 3, 1)),
        // Das vorhandene Konto ist kein Befund.
        verweis(Prueftabelle.buchungen, 8, 1, eigenes: true, datum: DateTime.utc(2026, 3, 1)),
      ]));

      expect(befunde.map((b) => (b.art, b.bezug, kennungen(b).join(', '))), [
        (Befundart.bewegungOhneKonto, '0', 'buchungen 5'),
        (
          Befundart.bewegungOhneKonto,
          '7',
          'buchungen 6, buchungen 1, buchungen 2, zahlungen 3, importzeilen 4',
        ),
      ]);
      expect(befunde.last.abhilfen, {Abhilfe.zuordnen});
      final zeile = befunde.last.zeilen.first;
      expect(
        (zeile.bezeichnung, zeile.datum, zeile.betrag),
        ('buchungen 6', DateTime.utc(2026, 1, 15), 10.0),
      );
    });

    test('eine Zeile mit fehlendem eigenem Konto und fehlendem Gegenkonto steht zweimal da', () {
      final befunde = pruefeDaten(bestand(kontoverweise: [
        verweis(Prueftabelle.buchungen, 1, 7, eigenes: true, datum: DateTime.utc(2026, 2, 1)),
        verweis(Prueftabelle.buchungen, 1, 8,
            eigenesKonto: 7, typ: buchungstypAusgabe, datum: DateTime.utc(2026, 2, 1)),
      ]));

      expect(befunde.map((b) => (b.art, b.bezug, kennungen(b).join(', '))), [
        (Befundart.bewegungOhneKonto, '7', 'buchungen 1'),
        (Befundart.kontoverweisUnbekannt, '8', 'buchungen 1'),
      ]);
    });

    test('Kontoverweise, die ins Leere zeigen – je Tabelle und Kennung', () {
      final befunde = pruefeDaten(bestand(kontoverweise: [
        verweis(Prueftabelle.vermoegenspositionen, 6, 9),
        verweis(Prueftabelle.vertraege, 5, 9),
        verweis(Prueftabelle.ausgaben, 4, 9),
        verweis(Prueftabelle.importzeilen, 3, 9,
            eigenesKonto: 1, datum: DateTime.utc(2026, 12, 1), betrag: -40),
        verweis(Prueftabelle.stichworte, 2, 9),
        verweis(Prueftabelle.buchungen, 12, 9, typ: buchungstypAusgabe),
        verweis(Prueftabelle.buchungen, 1, 9, typ: buchungstypAusgabe),
        verweis(Prueftabelle.buchungen, 7, 8, typ: buchungstypAusgabe),
        // 0 heißt „kein Gegenkonto“, an der Handwahl auch ein negativer Wert.
        verweis(Prueftabelle.buchungen, 10, 0, typ: buchungstypAusgabe),
        verweis(Prueftabelle.importzeilen, 11, 0),
        verweis(Prueftabelle.importzeilen, 13, -1),
        // Ein vorhandenes Konto ist kein Befund.
        verweis(Prueftabelle.vertraege, 14, 1),
      ]));

      expect(befunde.map((b) => (b.art, b.bezug, kennungen(b).join(', '))), [
        (Befundart.kontoverweisUnbekannt, '8', 'buchungen 7'),
        (Befundart.kontoverweisUnbekannt, '9', 'buchungen 1, buchungen 12'),
        (Befundart.kontoverweisUnbekannt, '9', 'stichworte 2'),
        (Befundart.kontoverweisUnbekannt, '9', 'importzeilen 3'),
        (Befundart.kontoverweisUnbekannt, '9', 'ausgaben 4'),
        (Befundart.kontoverweisUnbekannt, '9', 'vertraege 5'),
        (Befundart.kontoverweisUnbekannt, '9', 'vermoegenspositionen 6'),
      ]);
      for (final befund in befunde) {
        expect(befund.abhilfen, {Abhilfe.zuordnen, Abhilfe.loeschen});
      }
      final zeile = befunde[3].zeilen.single;
      expect((zeile.datum, zeile.betrag), (DateTime.utc(2026, 12, 1), -40.0));
    });

    test('Abgleiche, Einlesevorgänge und Importverlauf ohne Konto – je Tabelle', () {
      final befunde = pruefeDaten(bestand(kontoverweise: [
        verweis(Prueftabelle.importverlauf, 5, 9, eigenes: true),
        verweis(Prueftabelle.importlaeufe, 4, 0, eigenes: true),
        verweis(Prueftabelle.kontoabgleiche, 3, 9,
            eigenes: true, bezeichnung: 'Auszug', datum: DateTime.utc(2026, 10, 31)),
        verweis(Prueftabelle.kontoabgleiche, 2, 8, eigenes: true),
        // Mit vorhandenem Konto kein Befund.
        verweis(Prueftabelle.kontoabgleiche, 1, 1, eigenes: true),
      ]));

      expect(befunde.map((b) => (b.art, b.bezug, kennungen(b).join(', '))), [
        (Befundart.kontozeileOhneKonto, 'kontoabgleiche', 'kontoabgleiche 2, kontoabgleiche 3'),
        (Befundart.kontozeileOhneKonto, 'importlaeufe', 'importlaeufe 4'),
        (Befundart.kontozeileOhneKonto, 'importverlauf', 'importverlauf 5'),
      ]);
      expect(befunde.first.abhilfen, {Abhilfe.loeschen});
      final zeile = befunde.first.zeilen.last;
      expect((zeile.bezeichnung, zeile.datum), ('Auszug', DateTime.utc(2026, 10, 31)));
    });

    test('ein halber Anfangsstand – je Konto nach (position, id)', () {
      final befunde = pruefeDaten(bestand(konten: [
        _girokonto,
        konto(5, 'Depot neu', position: 3, anfangsstandAm: DateTime.utc(2026, 10)),
        konto(4, 'Sparplan', position: 2, anfangsstand: 250),
        // Vollständig: auch 0,00 € mit Datum.
        konto(6, 'Giro Alltag', anfangsstand: 0, anfangsstandAm: DateTime.utc(2026)),
        konto(7, 'Tagesgeld Beispielbank', anfangsstand: 1200, anfangsstandAm: DateTime.utc(2026)),
      ]));

      expect(befunde.map((b) => (b.art, b.bezug, kennungen(b).join(', '))), [
        (Befundart.anfangsstandHalb, 'Sparplan', 'konten 4'),
        (Befundart.anfangsstandHalb, 'Depot neu', 'konten 5'),
      ]);
      expect(befunde.map((b) => (b.zeilen.single.datum, b.zeilen.single.betrag)), [
        (null, 250.0),
        (DateTime.utc(2026, 10), null),
      ]);
      expect(befunde.first.abhilfen, {Abhilfe.loeschen});
    });

    test('Buchungen mit eigenem Konto als Gegenkonto: je Gegenkonto und Typ ein Hinweis', () {
      final befunde = pruefeDaten(bestand(
        konten: [
          _girokonto,
          konto(3, 'Giro Alltag', position: 2),
          konto(2, 'Tagesgeld Beispielbank', art: kontoartTagesgeld, position: 3),
        ],
        kontoverweise: [
          verweis(Prueftabelle.buchungen, 1, 3,
              typ: buchungstypAusgabe,
              bezeichnung: 'Blumen Wochenmarkt',
              datum: DateTime.utc(2026, 9, 22),
              betrag: 27.5),
          // Eine Sparrate auf ein Sparkonto ist in Ordnung.
          verweis(Prueftabelle.buchungen, 2, 2, typ: buchungstypAusgabe),
          verweis(Prueftabelle.buchungen, 3, 2, typ: buchungstypErstattung),
          verweis(Prueftabelle.buchungen, 4, 3, typ: buchungstypEinnahme),
          verweis(Prueftabelle.buchungen, 5, 3, typ: buchungstypUmbuchungAbgang),
          verweis(Prueftabelle.buchungen, 6, 3, typ: 'Bonus'),
        ],
      ));

      expect(befunde.map((b) => (b.art, b.bezug, b.buchungstyp, kennungen(b).join(', '))), [
        (Befundart.bewegungAnEigenesKonto, 'Giro Alltag', buchungstypAusgabe, 'buchungen 1'),
        (Befundart.bewegungAnEigenesKonto, 'Giro Alltag', buchungstypEinnahme, 'buchungen 4'),
        (
          Befundart.bewegungAnEigenesKonto,
          'Tagesgeld Beispielbank',
          buchungstypErstattung,
          'buchungen 3',
        ),
      ]);
      expect(befunde.map((b) => b.abhilfen), everyElement({Abhilfe.zuordnen}));
      final zeile = befunde.first.zeilen.single;
      expect(
        (zeile.bezeichnung, zeile.datum, zeile.betrag),
        ('Blumen Wochenmarkt', DateTime.utc(2026, 9, 22), 27.5),
      );
    });

    test('eine Buchung mit ihrem eigenen Konto als Gegenkonto ist kein Hinweis', () {
      final befunde = pruefeDaten(bestand(
        konten: [_girokonto, konto(3, 'Giro Alltag', position: 2)],
        kontoverweise: [
          verweis(Prueftabelle.buchungen, 1, 3, eigenesKonto: 3, typ: buchungstypAusgabe),
          verweis(Prueftabelle.buchungen, 2, 3, eigenesKonto: 3, typ: buchungstypEinnahme),
          verweis(Prueftabelle.buchungen, 3, 3, eigenesKonto: 1, typ: buchungstypEinnahme),
        ],
      ));

      expect(befunde.map((b) => (b.art, b.buchungstyp, kennungen(b).join(', '))), [
        (Befundart.bewegungAnEigenesKonto, buchungstypEinnahme, 'buchungen 3'),
      ]);
    });

    test('eine Einnahme mit Gegenkonto ist kein Angebot als Erstattung', () {
      final befunde = pruefeDaten(bestand(
        konten: [_girokonto, konto(3, 'Giro Alltag')],
        buchungen: [
          buchung(1, 'Lebensmittel'),
          buchung(2, 'Lebensmittel'),
          buchung(3, 'Lebensmittel'),
          buchung(4, 'Lebensmittel'),
        ],
        kontoverweise: [
          verweis(Prueftabelle.buchungen, 1, 3, typ: buchungstypEinnahme),
          verweis(Prueftabelle.buchungen, 2, 9, typ: buchungstypEinnahme),
          // 0 heißt „kein Gegenkonto“: wie ohne Verweis.
          verweis(Prueftabelle.buchungen, 4, 0, typ: buchungstypEinnahme),
        ],
      ));

      expect(
        befunde
            .where((b) => b.art == Befundart.einnahmeUnterAusgaben)
            .map((b) => (b.bezug, kennungen(b).join(', '))),
        [('Lebensmittel', 'buchungen 3, buchungen 4')],
      );
      expect(befunde.map((b) => b.art), [
        Befundart.kontoverweisUnbekannt,
        Befundart.bewegungAnEigenesKonto,
        Befundart.einnahmeUnterAusgaben,
      ]);
    });

    test('eine Einnahme mit ihrem eigenen Konto als Gegenkonto ist ein Angebot als Erstattung', () {
      final befunde = pruefeDaten(bestand(
        konten: [_girokonto, konto(3, 'Giro Alltag', position: 2)],
        buchungen: [
          buchung(5, 'Lebensmittel'),
          buchung(6, 'Lebensmittel'),
          buchung(7, 'Lebensmittel'),
          buchung(8, 'Lebensmittel'),
        ],
        kontoverweise: [
          // Leere Kontospalte: das eigene Konto ist das aus der Umstellung.
          verweis(Prueftabelle.buchungen, 5, 1, eigenesKonto: 1, typ: buchungstypEinnahme),
          verweis(Prueftabelle.buchungen, 6, 3, eigenesKonto: 3, typ: buchungstypEinnahme),
          // Ein fremdes und ein unbekanntes Gegenkonto bleiben ausgenommen.
          verweis(Prueftabelle.buchungen, 7, 3, eigenesKonto: 1, typ: buchungstypEinnahme),
          verweis(Prueftabelle.buchungen, 8, 9, eigenesKonto: 1, typ: buchungstypEinnahme),
        ],
      ));

      expect(
        befunde.map((b) => (b.art, b.bezug, kennungen(b).join(', '))),
        [
          (Befundart.kontoverweisUnbekannt, '9', 'buchungen 8'),
          (Befundart.bewegungAnEigenesKonto, 'Giro Alltag', 'buchungen 7'),
          (Befundart.einnahmeUnterAusgaben, 'Lebensmittel', 'buchungen 5, buchungen 6'),
        ],
      );
      expect(
        befunde.firstWhere((b) => b.art == Befundart.einnahmeUnterAusgaben).abhilfen,
        {Abhilfe.alsErstattung},
      );
    });

    test('die Kategorie vor dem Umstellen trägt eine Kategorie wie die Buchung', () {
      final befunde = pruefeDaten(bestand(traeger: [
        traeger(Prueftabelle.buchungenVorher, '5', 'Blumen', false),
        // Steht nur in der Liste der Einnahmen – das genügt wie bei der Buchung.
        traeger(Prueftabelle.buchungenVorher, '6', 'Gehalt', false),
      ]));

      final befund = befunde.single;
      expect(
        (befund.art, befund.bezug, befund.einnahmen, kennungen(befund).join(', ')),
        (Befundart.kategorieFehlt, 'Blumen', false, '${Prueftabelle.buchungenVorher} 5'),
      );
      expect(befund.abhilfen, {Abhilfe.wiederAnlegen, Abhilfe.zuordnen});
    });

    test('ein Konto an mehreren Vermögenspositionen: je Konto ein Befund, nach (position, id) '
        'der Konten, die Positionen nach id', () {
      final befunde = pruefeDaten(bestand(
        konten: [
          _girokonto,
          konto(3, 'Tagesgeld', art: kontoartTagesgeld, position: 2),
          konto(2, 'Sparplan', art: kontoartTagesgeld, position: 3),
          konto(5, 'Tagesgeld alt',
              art: kontoartTagesgeld, geschlossenAm: DateTime.utc(2026, 6, 30)),
        ],
        kontoverweise: [
          verweis(Prueftabelle.vermoegenspositionen, 7, 3, bezeichnung: 'Tagesgeld Reserve'),
          verweis(Prueftabelle.vermoegenspositionen, 4, 3, bezeichnung: 'Tagesgeld Notgroschen'),
          verweis(Prueftabelle.vermoegenspositionen, 8, 2),
          verweis(Prueftabelle.vermoegenspositionen, 5, 2),
          verweis(Prueftabelle.vermoegenspositionen, 6, 2),
          // Auch ein geschlossenes Konto gehört zu genau einer Position.
          verweis(Prueftabelle.vermoegenspositionen, 10, 5),
          verweis(Prueftabelle.vermoegenspositionen, 9, 5),
          // Eine Position allein ist in Ordnung.
          verweis(Prueftabelle.vermoegenspositionen, 11, 1),
          // Zielkonten an Ausgaben und Verträgen zählen nicht mit.
          verweis(Prueftabelle.ausgaben, 4, 1),
          verweis(Prueftabelle.vertraege, 4, 1),
        ],
      ));

      expect(befunde.map((b) => (b.art, b.bezug, b.kontoId, kennungen(b).join(', '))), [
        (
          Befundart.kontoAnMehrerenPositionen,
          'Tagesgeld',
          3,
          'vermoegenspositionen 4, vermoegenspositionen 7',
        ),
        (
          Befundart.kontoAnMehrerenPositionen,
          'Sparplan',
          2,
          'vermoegenspositionen 5, vermoegenspositionen 6, vermoegenspositionen 8',
        ),
        (
          Befundart.kontoAnMehrerenPositionen,
          'Tagesgeld alt',
          5,
          'vermoegenspositionen 9, vermoegenspositionen 10',
        ),
      ]);
      expect(befunde.map((b) => b.abhilfen), everyElement({Abhilfe.loeschen}));
      expect(
        befunde.first.zeilen.map((z) => z.bezeichnung),
        ['Tagesgeld Notgroschen', 'Tagesgeld Reserve'],
      );
    });

    test('Positionen mit einem Konto, das es nicht gibt, stehen nur bei den Verweisen ins Leere; '
        'die Befundarten in ihrer Reihenfolge', () {
      final befunde = pruefeDaten(bestand(kontoverweise: [
        verweis(Prueftabelle.kontoabgleiche, 5, 9, eigenes: true),
        verweis(Prueftabelle.vermoegenspositionen, 4, 1),
        verweis(Prueftabelle.vermoegenspositionen, 3, 1),
        verweis(Prueftabelle.vermoegenspositionen, 2, 9),
        verweis(Prueftabelle.vermoegenspositionen, 1, 9),
      ]));

      expect(befunde.map((b) => (b.art, b.bezug, kennungen(b).join(', '))), [
        (
          Befundart.kontoverweisUnbekannt,
          '9',
          'vermoegenspositionen 1, vermoegenspositionen 2',
        ),
        (
          Befundart.kontoAnMehrerenPositionen,
          'Girokonto',
          'vermoegenspositionen 3, vermoegenspositionen 4',
        ),
        (Befundart.kontozeileOhneKonto, Prueftabelle.kontoabgleiche, 'kontoabgleiche 5'),
      ]);
    });

    group('welche Konten „Zuordnen …“ anbietet', () {
      final konten = [
        konto(1, 'Girokonto', bestand: true, hauptkonto: true),
        konto(3, 'Giro Alltag', position: 2),
        konto(2, 'Tagesgeld Beispielbank', art: kontoartTagesgeld, position: 3),
        konto(4, 'Sparplan', art: kontoartTagesgeld),
        konto(5, 'Tagesgeld alt',
            art: kontoartTagesgeld, geschlossenAm: DateTime.utc(2026, 6, 30)),
      ];

      List<int> angeboten(
        List<Pruefkontoverweis> kontoverweise, {
        Befundart art = Befundart.kontoverweisUnbekannt,
        List<Pruefkonto>? mitKonten,
        List<Kategorietraeger> traeger = const [],
        Map<int, String> stichwortziele = const {},
        Set<String>? einnahmen,
        Set<String>? ausgaben,
      }) {
        final b = bestand(
          konten: mitKonten ?? konten,
          kontoverweise: kontoverweise,
          traeger: traeger,
          stichwortziele: stichwortziele,
          einnahmen: einnahmen,
          ausgaben: ausgaben,
        );
        final befund = pruefeDaten(b).singleWhere((x) => x.art == art);
        return [for (final k in zuordenbareKonten(befund, b)) k.id];
      }

      final mai = DateTime.utc(2026, 5, 1);
      final august = DateTime.utc(2026, 8, 1);

      test('eine Bewegung: jedes Konto außer ihrem Gegenkonto', () {
        expect(
          angeboten(art: Befundart.bewegungOhneKonto, [
            verweis(Prueftabelle.buchungen, 10, 9, eigenes: true, datum: mai),
            verweis(Prueftabelle.buchungen, 10, 3,
                eigenesKonto: 9, typ: buchungstypUmbuchungAbgang, datum: mai),
            verweis(Prueftabelle.zahlungen, 11, 9, eigenes: true, datum: mai),
          ]),
          [1, 2, 4, 5],
        );
        // Liegt eine Zeile nach der Schließung, fehlt das geschlossene Konto.
        expect(
          angeboten(art: Befundart.bewegungOhneKonto, [
            verweis(Prueftabelle.zahlungen, 11, 9, eigenes: true, datum: august),
            verweis(Prueftabelle.importzeilen, 12, 9, eigenes: true, datum: mai),
          ]),
          [1, 3, 2, 4],
        );
      });

      test('Gegenkonto einer Buchung: nach ihrem Typ, mehrere Buchungen als Schnittmenge', () {
        // Einnahme und Erstattung haben nie ein Gegenkonto.
        expect(
          angeboten([
            verweis(Prueftabelle.buchungen, 1, 9,
                eigenesKonto: 3, typ: buchungstypEinnahme, datum: mai),
          ]),
          isEmpty,
        );
        // Ausgabe: nur Sparkonten außer dem eigenen.
        expect(
          angeboten([
            verweis(Prueftabelle.buchungen, 1, 9,
                eigenesKonto: 3, typ: buchungstypAusgabe, datum: mai),
          ]),
          [2, 4, 5],
        );
        expect(
          angeboten([
            verweis(Prueftabelle.buchungen, 1, 9,
                eigenesKonto: 2, typ: buchungstypAusgabe, datum: august),
          ]),
          [4],
        );
        // Umbuchung: jedes Konto außer dem eigenen.
        expect(
          angeboten([
            verweis(Prueftabelle.buchungen, 1, 9,
                eigenesKonto: 1, typ: buchungstypUmbuchungZugang, datum: mai),
          ]),
          [3, 2, 4, 5],
        );
        // Mehrere Buchungen: was für jede passt.
        expect(
          angeboten([
            verweis(Prueftabelle.buchungen, 1, 9,
                eigenesKonto: 3, typ: buchungstypAusgabe, datum: mai),
            verweis(Prueftabelle.buchungen, 2, 9,
                eigenesKonto: 2, typ: buchungstypUmbuchungAbgang, datum: mai),
          ]),
          [4, 5],
        );
        expect(
          angeboten([
            verweis(Prueftabelle.buchungen, 1, 9,
                eigenesKonto: 3, typ: buchungstypAusgabe, datum: mai),
            verweis(Prueftabelle.buchungen, 2, 9,
                eigenesKonto: 3, typ: buchungstypEinnahme, datum: mai),
          ]),
          isEmpty,
        );
      });

      test('offene Importzeile, Stichwort, Ausgabe, Vertrag und Vermögensposition: '
          'offene Konten nach der Regel des Felds', () {
        expect(
          angeboten([
            verweis(Prueftabelle.importzeilen, 1, 9, eigenesKonto: 2, datum: mai),
          ]),
          [1, 3, 4],
        );
        expect(angeboten([verweis(Prueftabelle.vermoegenspositionen, 1, 9)]), [1, 3, 2, 4]);

        // Zielkonto an Ausgabe und Vertrag: nur offene Sparkonten mit Anfangsstand.
        final mitAnfangsstand = [
          for (final k in konten)
            k.id == 4 || k.id == 5
                ? konto(k.id, k.name,
                    art: k.art,
                    geschlossenAm: k.geschlossenAm,
                    position: k.position,
                    anfangsstand: 0,
                    anfangsstandAm: DateTime.utc(2026))
                : k,
          // Ein halber Anfangsstand reicht nicht.
          konto(6, 'Sparbuch', art: kontoartTagesgeld, anfangsstand: 100),
        ];
        for (final tabelle in [Prueftabelle.ausgaben, Prueftabelle.vertraege]) {
          expect(angeboten([verweis(tabelle, 1, 9)]), isEmpty, reason: tabelle);
          expect(
            angeboten(mitKonten: mitAnfangsstand, [verweis(tabelle, 1, 9)]),
            [4],
            reason: tabelle,
          );
        }

        // Stichwort: nach Kategorie und Ziel wie das Feld im Stichwortdialog.
        List<int> stichwort(String kategorie, {String ziel = 'Haushaltsbuch'}) => angeboten(
              [verweis(Prueftabelle.stichworte, 1, 9)],
              traeger: [traeger(Prueftabelle.stichworte, '1', kategorie, null)],
              stichwortziele: {1: ziel},
              einnahmen: {'Gehalt', 'Rückzahlung'},
              ausgaben: {'Lebensmittel', 'Rückzahlung'},
            );
        expect(stichwort('Umbuchung'), [1, 3, 2, 4]);
        expect(stichwort('Lebensmittel'), [2, 4]);
        expect(stichwort('Rückzahlung'), [2, 4]);
        expect(stichwort('Gehalt'), isEmpty);
        expect(stichwort('Umbuchung', ziel: 'Zahlungen'), isEmpty);
        expect(stichwort('Lebensmittel', ziel: 'Zahlungen'), isEmpty);

        // Mehrere Stichwörter: was für jedes passt.
        expect(
          angeboten(
            [verweis(Prueftabelle.stichworte, 1, 9), verweis(Prueftabelle.stichworte, 2, 9)],
            traeger: [
              traeger(Prueftabelle.stichworte, '1', 'Umbuchung', null),
              traeger(Prueftabelle.stichworte, '2', 'Lebensmittel', null),
            ],
            stichwortziele: {1: 'Haushaltsbuch', 2: 'Haushaltsbuch'},
          ),
          [2, 4],
        );
      });

      test('ohne Konto aus der Umstellung ist kein Konto als eigenes ausgeschlossen', () {
        final ohneBestand = [
          for (final k in konten)
            konto(k.id, k.name,
                art: k.art,
                hauptkonto: k.hauptkonto,
                geschlossenAm: k.geschlossenAm,
                position: k.position),
        ];
        expect(
          angeboten(mitKonten: ohneBestand, [
            verweis(Prueftabelle.buchungen, 1, 9, typ: buchungstypUmbuchungAbgang, datum: mai),
          ]),
          [1, 3, 2, 4, 5],
        );
        expect(
          angeboten(mitKonten: ohneBestand, [
            verweis(Prueftabelle.importzeilen, 1, 9, datum: mai),
          ]),
          [1, 3, 2, 4],
        );
      });

      test('Vermögensposition: wie das Feld „Geführtes Konto“ – keine Kreditkarte, kein Konto '
          'einer anderen Position –, und nur bei genau einer Position', () {
        final mitKarte = [
          ...konten,
          konto(6, 'Visa', art: kontoartKreditkarte, position: 4),
        ];
        // Ohne Anfangsstand bleibt ein Konto wählbar; das geschlossene nicht.
        expect(
          angeboten(mitKonten: mitKarte, [verweis(Prueftabelle.vermoegenspositionen, 1, 9)]),
          [1, 3, 2, 4],
        );
        // „Giro Alltag“ hängt schon an einer anderen Position.
        expect(
          angeboten(mitKonten: mitKarte, [
            verweis(Prueftabelle.vermoegenspositionen, 1, 9),
            verweis(Prueftabelle.vermoegenspositionen, 2, 3),
          ]),
          [1, 2, 4],
        );
        // Mehrere Positionen bekämen alle dasselbe Konto: keines.
        expect(
          angeboten(mitKonten: mitKarte, [
            verweis(Prueftabelle.vermoegenspositionen, 1, 9),
            verweis(Prueftabelle.vermoegenspositionen, 2, 9),
          ]),
          isEmpty,
        );
        // Bei Ausgaben bleiben mehrere Zeilen zuordenbar.
        final sparplan = [
          for (final k in konten)
            k.id == 4
                ? konto(4, 'Sparplan',
                    art: kontoartTagesgeld, anfangsstand: 0, anfangsstandAm: DateTime.utc(2026))
                : k,
        ];
        expect(
          angeboten(mitKonten: sparplan, [
            verweis(Prueftabelle.ausgaben, 1, 9),
            verweis(Prueftabelle.ausgaben, 2, 9),
          ]),
          [4],
        );
      });

      test('andere Befunde bieten kein Konto an', () {
        final b = bestand(konten: [
          ...konten,
          konto(6, 'Depot neu', anfangsstandAm: DateTime.utc(2026, 10)),
        ]);
        expect(zuordenbareKonten(pruefeDaten(b).single, b), isEmpty);
      });
    });
  });
}
