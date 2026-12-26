// Steuerbelege eines Jahres als Tabelle zum Herausgeben: Spalten, Herkunft nach
// der Buchung oder Zahlung, die es noch gibt, Dateiname.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:finanzplanung/data/belegverweise.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart' show belegherkunftNebenkosten;
import 'package:finanzplanung/data/vertraege_repository.dart' show zahlungsartVertrag;
import 'package:finanzplanung/domain/ausgabe/tabellenausgabe.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/ui/steuer/belegausgabe.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'steuerumgebung.dart';

const _kopf = 'Steuerjahr;Datum;Beschreibung;Steuerkategorie;Bereich;Anlage;Person;Betrag;'
    'Erstattung;Absetzbar;Beleg vorhanden;Notiz;Herkunft';
const _handwerker = 'Handwerkerleistungen (Arbeitskosten)';
const _anlage35a = 'Anlage Haushaltsnahe Aufwendungen';

void main() {
  late Steuerumgebung u;

  setUp(() async {
    u = Steuerumgebung();
    await u.vorbereiten();
    await u.namen();
  });
  tearDown(() => u.schliesse());

  Future<int> beleg({
    DateTime? datum,
    String beschreibung = 'Beleg',
    String kategorie = _handwerker,
    Belegperson wer = p1,
    double betrag = 480,
    double erstattung = 0,
    bool vorhanden = true,
    String notiz = '',
    int? steuerjahr,
    String? herkunft,
    int? buchung,
    int? zahlung,
  }) =>
      u.db.into(u.db.steuerbelege).insert(SteuerbelegeCompanion.insert(
            datum: datum ?? tag(2026, 3, 12),
            beschreibung: beschreibung,
            steuerkategorie: kategorie,
            person: Value(wer.bezeichnung),
            betrag: betrag,
            erstattung: Value(erstattung),
            belegVorhanden: Value(vorhanden),
            notiz: Value(notiz),
            steuerjahr: Value(steuerjahr),
            herkunft: Value(herkunft),
            buchungId: Value(buchung),
            zahlungId: Value(zahlung),
          ));

  Future<int> buchung({String typ = buchungstypAusgabe}) =>
      u.db.into(u.db.buchungen).insert(BuchungenCompanion.insert(
            datum: tag(2026, 3, 12),
            beschreibung: 'Malerarbeiten Flur',
            kategorie: 'Wohnen',
            typ: typ,
            betrag: 480,
          ));

  Future<int> zahlung() => u.db.into(u.db.zahlungen).insert(ZahlungenCompanion.insert(
        datum: tag(2026, 4, 1),
        zahlungsart: zahlungsartVertrag,
        zuordnung: 'Hausreinigung',
        betrag: 85,
      ));

  /// Die Tabelle des Jahres; ohne [lesbar] so, als ließe sich die Verbindung zu
  /// Buchungen und Zahlungen nicht lesen.
  Future<Ausgabetabelle> tabelle({int jahr = 2026, bool lesbar = true}) async {
    u.starte();
    return belegtabelle(
      await u.wert(steueruebersichtFuerProvider(jahr)),
      lesbar ? await u.wert(belegquellenProvider) : null,
    );
  }

  /// Beschreibung → Herkunft.
  Map<String, String> herkunft(Ausgabetabelle t) => {
        for (final zeile in t.zeilen)
          (zeile[2] as Textzelle).text: (zeile.last as Textzelle).text,
      };

  /// Je Herkunft ein Beleg, dazu Verweise, die ins Leere gehen.
  Future<void> alleHerkuenfte() async {
    final b = await buchung();
    final umbuchung = await buchung(typ: buchungstypUmbuchungAbgang);
    final z = await zahlung();
    await beleg(beschreibung: 'von Hand');
    await beleg(beschreibung: 'Buchung', herkunft: belegherkunftBuchung, buchung: b);
    await beleg(beschreibung: 'Zahlung', herkunft: belegherkunftZahlung, zahlung: z);
    await beleg(beschreibung: 'Buchung ohne Spalte', buchung: b);
    await beleg(beschreibung: 'Buchung fehlt', herkunft: belegherkunftBuchung, buchung: 99);
    await beleg(beschreibung: 'Umbuchung', herkunft: belegherkunftBuchung, buchung: umbuchung);
    await beleg(beschreibung: 'festgehalten', herkunft: belegherkunftNebenkosten, buchung: b);
    await u.abrechnung(handwerker: 120, zugang: tag(2026, 5, 20));
  }

  const automatisch = 'Nebenkostenabrechnung – Handwerkerleistungen';

  test('Spalten und Zeilen wörtlich, in der Reihenfolge der Liste', () async {
    await beleg(
      datum: tag(2026, 2, 1),
      beschreibung: 'Laptop',
      kategorie: 'Arbeitsmittel',
      betrag: 1234.5,
      erstattung: 200,
      vorhanden: false,
      notiz: 'halb; privat',
    );
    await beleg(
      datum: tag(2026, 3, 12),
      beschreibung: 'Malerarbeiten Flur',
      wer: gemeinsam,
      herkunft: belegherkunftBuchung,
      buchung: await buchung(),
    );
    await beleg(
      datum: tag(2026, 1, 5),
      beschreibung: 'Kursgebühr',
      kategorie: 'Fortbildung',
      wer: p2,
      betrag: 50,
      erstattung: 80,
    );

    final t = await tabelle();
    expect(csvText(t).split('\r\n'), [
      _kopf,
      '2026;12.03.2026;Malerarbeiten Flur;$_handwerker;§ 35a Handwerker;$_anlage35a;Gemeinsam;'
          '480,00;;480,00;Ja;;Haushaltsbuch',
      '2026;01.02.2026;Laptop;Arbeitsmittel;Werbungskosten;Anlage N;Markus;'
          '1234,50;200,00;1034,50;Nein;"halb; privat";von Hand',
      // Mehr erstattet als gezahlt: Absetzbar bleibt nichts, auch nichts Negatives.
      '2026;05.01.2026;Kursgebühr;Fortbildung;Werbungskosten;Anlage N;Petra;'
          '50,00;80,00;0,00;Ja;;von Hand',
      '',
    ]);
  });

  test('nur Texte bekommen den Schutz vor Formeln', () async {
    await u.person(p1, const PersonenCompanion(name: Value('=Markus')));
    await beleg(beschreibung: '=SUMME(A1)', kategorie: '@neu', betrag: -12.5, notiz: '-5 %');

    expect(
      csvText(await tabelle()).split('\r\n')[1],
      "2026;12.03.2026;'=SUMME(A1);'@neu;;;'=Markus;-12,50;;0,00;Ja;'-5 %;von Hand",
    );
  });

  test('jede Spalte hat ihre Art, auch eine negative Erstattung bleibt eine Zahl', () async {
    await beleg(betrag: 100, erstattung: -20);

    final t = await tabelle();
    expect(t.zeilen.single, [
      isA<Ganzzahlzelle>(),
      isA<Datumszelle>(),
      for (var i = 0; i < 5; i++) isA<Textzelle>(),
      for (var i = 0; i < 3; i++) isA<Betragszelle>(),
      for (var i = 0; i < 3; i++) isA<Textzelle>(),
    ]);
    expect(csvText(t).split('\r\n')[1], contains(';Markus;100,00;-20,00;120,00;Ja;'));
  });

  test('unbekannte Kategorie: Bereich und Anlage leer, der Name bleibt', () async {
    await beleg(kategorie: 'Gibt es nicht');
    expect(
      csvText(await tabelle()).split('\r\n')[1],
      '2026;12.03.2026;Beleg;Gibt es nicht;;;Markus;480,00;;480,00;Ja;;von Hand',
    );
  });

  test('das festgelegte Steuerjahr entscheidet, nicht das Datum', () async {
    await beleg(datum: tag(2027, 1, 4), beschreibung: 'für 2026', steuerjahr: 2026);
    await beleg(datum: tag(2027, 1, 4), beschreibung: 'für 2027');

    final t = await tabelle();
    expect(csvText(t).split('\r\n')[1], startsWith('2026;04.01.2027;für 2026;'));
    expect(t.zeilen, hasLength(1));
  });

  test('Herkunft nach der Buchung oder Zahlung, die es noch gibt', () async {
    await alleHerkuenfte();
    expect(herkunft(await tabelle()), {
      'von Hand': 'von Hand',
      'Buchung': 'Haushaltsbuch',
      'Zahlung': 'Vertragszahlung',
      'Buchung ohne Spalte': 'Haushaltsbuch',
      'Buchung fehlt': 'von Hand',
      'Umbuchung': 'von Hand',
      'festgehalten': 'Nebenkostenabrechnung',
      automatisch: 'Nebenkostenabrechnung',
    });
  });

  test('Verbindung nicht lesbar: nur „Nebenkostenabrechnung“ steht da', () async {
    await alleHerkuenfte();
    expect(herkunft(await tabelle(lesbar: false)), {
      'von Hand': '',
      'Buchung': '',
      'Zahlung': '',
      'Buchung ohne Spalte': '',
      'Buchung fehlt': '',
      'Umbuchung': '',
      'festgehalten': 'Nebenkostenabrechnung',
      automatisch: 'Nebenkostenabrechnung',
    });
  });

  test('der Beleg aus der laufenden Abrechnung steht mit in der Tabelle', () async {
    await u.abrechnung(handwerker: 120, zugang: tag(2026, 5, 20));
    expect(
      csvText(await tabelle()).split('\r\n')[1],
      '2026;20.05.2026;$automatisch;$_handwerker;§ 35a Handwerker;$_anlage35a;Gemeinsam;'
      '120,00;;120,00;Ja;$notizAusNebenkosten;Nebenkostenabrechnung',
    );
  });

  test('ohne Belege im Jahr ist die Tabelle leer', () async {
    await beleg();
    expect((await tabelle(jahr: 2027)).istLeer, isTrue);
    expect((await tabelle()).istLeer, isFalse);
  });

  test('Dateiname', () => expect(belegdateiname(2027), 'Steuerbelege 2027.csv'));
}
