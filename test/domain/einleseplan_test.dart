// Einlesen in ein Konto: Grenzen des Kontos, Zählzeile und Warnsatz zum
// Vorzeichen, die Zeilen für die Importliste und die Hinweissätze.
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/domain/kontoimport/einleseplan.dart';
import 'package:finanzplanung/domain/kontoimport/kontoimport.dart';
import 'package:finanzplanung/domain/kontoimport/wiedererkennung.dart';
import 'package:flutter_test/flutter_test.dart';

Umsatz _u(DateTime tag, String text, double betrag) =>
    Umsatz(buchungstag: tag, text: text, betrag: betrag);

/// Zahlen ohne jeden Grund für einen Satz, außer den übergebenen.
Einlesezahlen _zahlen({
  int uebersprungen = 0,
  int vorgemerkt = 0,
  int vorAnfang = 0,
  double summeVorAnfang = 0,
  int nachSchluss = 0,
  int? inListe = 0,
  int? frueher = 0,
  int frueherEntfernt = 0,
  int? vorAbgleich = 0,
  Map<int, int> inArchivjahr = const {},
}) =>
    (
      uebersprungen: uebersprungen,
      vorgemerkt: vorgemerkt,
      vorAnfang: vorAnfang,
      summeVorAnfang: summeVorAnfang,
      nachSchluss: nachSchluss,
      inListe: inListe,
      frueher: frueher,
      frueherEntfernt: frueherEntfernt,
      vorAbgleich: vorAbgleich,
      inArchivjahr: inArchivjahr,
    );

void main() {
  final anfang = DateTime.utc(2026, 1, 1);
  final schluss = DateTime.utc(2026, 3, 31);
  final abgestimmt = DateTime.utc(2026, 9, 30);

  List<String> hinweise(
    Einlesezahlen z, {
    bool kontoGewaehlt = true,
    bool keinKonto = false,
    bool kreditkarte = false,
    bool wiederAufnehmen = false,
    List<String> fehlendeWahl = const [],
  }) =>
      einlesehinweise(
        z,
        kontoGewaehlt: kontoGewaehlt,
        keinKonto: keinKonto,
        anfangAm: anfang,
        geschlossenAm: schluss,
        abgestimmtBis: abgestimmt,
        kreditkarte: kreditkarte,
        wiederAufnehmen: wiederAufnehmen,
        fehlendeWahl: fehlendeWahl,
      );

  test('Zählzeile unter „Vorzeichen umkehren“', () {
    final umsaetze = [
      _u(DateTime.utc(2026, 11, 2), 'Einkauf', -20.0),
      _u(DateTime.utc(2026, 11, 3), 'Gehalt', 3250.0),
      _u(DateTime.utc(2026, 11, 4), 'Tankstelle', -58.2),
    ];
    expect(vorzeichenZahl(umsaetze), (abbuchungen: 2, eingaenge: 1));
    expect(vorzeichenZahl([]), (abbuchungen: 0, eingaenge: 0));
    expect(vorzeichenzeile(1, 1), 'Eine Abbuchung, ein Eingang');
    expect(vorzeichenzeile(0, 1), '0 Abbuchungen, ein Eingang');
    expect(vorzeichenzeile(0, 2), '0 Abbuchungen, 2 Eingänge');
    expect(vorzeichenzeile(6, 1), '6 Abbuchungen, ein Eingang');
    expect(vorzeichenzeile(1204, 3), '1.204 Abbuchungen, 3 Eingänge');
  });

  test('die Grenzen des Kontos', () {
    final vorher = _u(DateTime.utc(2026, 6, 30), 'Vorher', -1.0);
    final erster = _u(DateTime.utc(2026, 7, 1), 'Erster Tag', -2.0);
    final letzter = _u(DateTime.utc(2027, 3, 31), 'Letzter Tag', -3.0);
    final danach = _u(DateTime.utc(2027, 4, 1), 'Danach', -4.0);
    final alle = [danach, letzter, vorher, erster];

    final f = umsatzfenster(
      alle,
      anfangAm: DateTime.utc(2026, 7, 1),
      geschlossenAm: DateTime.utc(2027, 3, 31),
    );
    expect(f.imFenster, [letzter, erster]);
    expect(f.vorAnfang, [vorher]);
    expect(f.nachSchluss, [danach]);

    final ohne = umsatzfenster(alle);
    expect(ohne.imFenster, alle);
    expect(ohne.vorAnfang, isEmpty);
    expect(ohne.nachSchluss, isEmpty);
  });

  test('die Hinweissätze', () {
    expect(hinweise(_zahlen()), isEmpty);

    // Einzahl und Mehrzahl der Sätze 3 bis 8.
    expect(hinweise(_zahlen(vorgemerkt: 1)), ['Ein vorgemerkter Umsatz wird übersprungen.']);
    expect(hinweise(_zahlen(vorgemerkt: 2)), ['2 vorgemerkte Umsätze werden übersprungen.']);
    expect(hinweise(_zahlen(vorAnfang: 1, summeVorAnfang: -12.30)), [
      'Ein Umsatz über ${euro(-12.30)} vor dem Anfangsstand am 01.01.2026 wird nicht '
          'eingelesen.',
    ]);
    expect(hinweise(_zahlen(vorAnfang: 3, summeVorAnfang: -72.30)), [
      '3 Umsätze vor dem Anfangsstand am 01.01.2026 werden nicht eingelesen – zusammen '
          '${euro(-72.30)}.',
    ]);
    expect(hinweise(_zahlen(vorAnfang: 3, summeVorAnfang: -72.30), kreditkarte: true), [
      '3 Umsätze vor dem Anfangsstand am 01.01.2026 werden nicht eingelesen – zusammen '
          '-72,30 €. Sie gehören in den Anfangsstand.',
    ]);
    expect(hinweise(_zahlen(vorAnfang: 1, summeVorAnfang: -12.30), kreditkarte: true), [
      'Ein Umsatz über -12,30 € vor dem Anfangsstand am 01.01.2026 wird nicht eingelesen. '
          'Er gehört in den Anfangsstand.',
    ]);
    expect(hinweise(_zahlen(nachSchluss: 1)), [
      'Ein Umsatz nach dem Schließen am 31.03.2026 wird nicht eingelesen.',
    ]);
    expect(hinweise(_zahlen(nachSchluss: 2)), [
      '2 Umsätze nach dem Schließen am 31.03.2026 werden nicht eingelesen.',
    ]);
    expect(hinweise(_zahlen(frueher: 1)), [
      'Ein Umsatz wurde schon früher verarbeitet und kommt nicht wieder.',
    ]);
    expect(hinweise(_zahlen(frueher: 1, frueherEntfernt: 1)), [
      'Ein Umsatz wurde schon früher verarbeitet und kommt nicht wieder (er war entfernt).',
    ]);
    expect(hinweise(_zahlen(frueher: 7)), [
      '7 Umsätze wurden schon früher verarbeitet und kommen nicht wieder.',
    ]);
    expect(hinweise(_zahlen(frueher: 7, frueherEntfernt: 1)), [
      '7 Umsätze wurden schon früher verarbeitet und kommen nicht wieder (davon 1 entfernt).',
    ]);
    expect(hinweise(_zahlen(vorAbgleich: 1)), [
      'Ein neuer Umsatz liegt vor „abgestimmt bis 30.09.2026“ – der Abgleich stimmt danach '
          'nicht mehr.',
    ]);
    expect(hinweise(_zahlen(vorAbgleich: 4)), [
      '4 neue Umsätze liegen vor „abgestimmt bis 30.09.2026“ – der Abgleich stimmt danach '
          'nicht mehr.',
    ]);
    expect(hinweise(_zahlen(inArchivjahr: {2025: 2, 2024: 1})), [
      'Ein neuer Umsatz fällt in das abgeschlossene Jahr 2024 – das Archiv behält seine Zahlen.',
      '2 neue Umsätze fallen in das abgeschlossene Jahr 2025 – das Archiv behält seine Zahlen.',
    ]);

    // Wieder aufnehmen: Nur die übrigen zählen, ohne Klammer.
    expect(hinweise(_zahlen(frueher: 7, frueherEntfernt: 2), wiederAufnehmen: true), [
      '5 Umsätze wurden schon früher verarbeitet und kommen nicht wieder.',
    ]);
    expect(hinweise(_zahlen(frueher: 2, frueherEntfernt: 1), wiederAufnehmen: true), [
      'Ein Umsatz wurde schon früher verarbeitet und kommt nicht wieder.',
    ]);
    expect(hinweise(_zahlen(frueher: 2, frueherEntfernt: 2), wiederAufnehmen: true), isEmpty);

    // Alle Sätze in fester Reihenfolge.
    final alle = _zahlen(
      uebersprungen: 2,
      vorgemerkt: 1,
      vorAnfang: 1,
      summeVorAnfang: -12.30,
      nachSchluss: 1,
      inListe: 3,
      frueher: 1,
      vorAbgleich: 1,
      inArchivjahr: {2025: 1},
    );
    expect(hinweise(alle, fehlendeWahl: ['Umsatzstatus']), [
      '2 Zeilen ohne Datum oder Betrag werden übersprungen.',
      '3 Umsätze stehen schon in der Importliste und kommen nicht doppelt hinein.',
      'Ein vorgemerkter Umsatz wird übersprungen.',
      'Ein Umsatz über ${euro(-12.30)} vor dem Anfangsstand am 01.01.2026 wird nicht '
          'eingelesen.',
      'Ein Umsatz nach dem Schließen am 31.03.2026 wird nicht eingelesen.',
      'Ein Umsatz wurde schon früher verarbeitet und kommt nicht wieder.',
      'Ein neuer Umsatz liegt vor „abgestimmt bis 30.09.2026“ – der Abgleich stimmt danach '
          'nicht mehr.',
      'Ein neuer Umsatz fällt in das abgeschlossene Jahr 2025 – das Archiv behält seine Zahlen.',
      'Die gemerkte Spalte „Umsatzstatus“ fehlt in dieser Datei – dafür gilt der Vorschlag.',
    ]);

    // Ohne gewähltes Konto nur die Sätze zur Datei, ohne jedes Konto dazu der Ausweg.
    final dateisaetze = [
      '2 Zeilen ohne Datum oder Betrag werden übersprungen.',
      'Ein vorgemerkter Umsatz wird übersprungen.',
    ];
    expect(hinweise(alle, kontoGewaehlt: false), dateisaetze);
    expect(hinweise(alle, kontoGewaehlt: false, keinKonto: true), [
      ...dateisaetze,
      'Es gibt kein Konto, dem die Datei gehören kann – „Daten prüfen“ legt es wieder an.',
    ]);

    // Fehlende Quellen: kein Satz 2, 6 oder 7.
    expect(
      hinweise(_zahlen(inListe: null, frueher: null, vorAbgleich: null, uebersprungen: 1)),
      ['Eine Zeile ohne Datum oder Betrag wird übersprungen.'],
    );

    // Die gemerkten Spalten mit zwei und drei Namen.
    expect(hinweise(_zahlen(), fehlendeWahl: ['Empfänger', 'Umsatzstatus']), [
      'Die gemerkten Spalten „Empfänger“ und „Umsatzstatus“ fehlen in dieser Datei – dafür '
          'gilt der Vorschlag.',
    ]);
    expect(hinweise(_zahlen(), fehlendeWahl: ['Empfänger', 'Zweck', 'Info']), [
      'Die gemerkten Spalten „Empfänger“, „Zweck“ und „Info“ fehlen in dieser Datei – dafür '
          'gilt der Vorschlag.',
    ]);

    // Ab 1000 mit Punkt – außer in den beiden Sätzen, die es schon gab.
    final viele = _zahlen(
      uebersprungen: 1204,
      inListe: 1204,
      vorgemerkt: 1204,
      nachSchluss: 1204,
      frueher: 1204,
      vorAbgleich: 1204,
      inArchivjahr: {2025: 1204},
    );
    expect(hinweise(viele), [
      '1204 Zeilen ohne Datum oder Betrag werden übersprungen.',
      '1204 Umsätze stehen schon in der Importliste und kommen nicht doppelt hinein.',
      '1.204 vorgemerkte Umsätze werden übersprungen.',
      '1.204 Umsätze nach dem Schließen am 31.03.2026 werden nicht eingelesen.',
      '1.204 Umsätze wurden schon früher verarbeitet und kommen nicht wieder.',
      '1.204 neue Umsätze liegen vor „abgestimmt bis 30.09.2026“ – der Abgleich stimmt danach '
          'nicht mehr.',
      '1.204 neue Umsätze fallen in das abgeschlossene Jahr 2025 – das Archiv behält seine '
          'Zahlen.',
    ]);
    expect(
      hinweise(_zahlen(vorAnfang: 1204, summeVorAnfang: -5000)).single,
      startsWith('1.204 Umsätze vor dem Anfangsstand'),
    );
  });

  test('Warnsatz zum Vorzeichen bei der Kreditkarte', () {
    const satz = 'Bei einer Kreditkarte sind Abbuchungen fast immer in der Überzahl. Liefert die '
        'Bank Umsätze ohne Minus, schalte „Vorzeichen umkehren“ ein.';
    expect(
      vorzeichenwarnung(kreditkarte: true, abbuchungen: 1, eingaenge: 6, umkehren: false),
      satz,
    );
    // Mit umgekehrten Vorzeichen: Die Bank liefert die Umsätze vielleicht
    // inzwischen schon mit Minus.
    const umgekehrt = 'Mit umgekehrten Vorzeichen sind die Eingänge in der Überzahl. Liefert '
        'die Bank die Umsätze schon mit Minus, schalte „Vorzeichen umkehren“ aus.';
    expect(
      vorzeichenwarnung(kreditkarte: true, abbuchungen: 1, eingaenge: 6, umkehren: true),
      umgekehrt,
    );
    for (final umkehren in [false, true]) {
      expect(
        vorzeichenwarnung(kreditkarte: true, abbuchungen: 3, eingaenge: 3, umkehren: umkehren),
        isNull,
      );
      expect(
        vorzeichenwarnung(kreditkarte: true, abbuchungen: 6, eingaenge: 1, umkehren: umkehren),
        isNull,
      );
      expect(
        vorzeichenwarnung(kreditkarte: false, abbuchungen: 1, eingaenge: 6, umkehren: umkehren),
        isNull,
      );
    }
  });

  test('Umsätze der Datei, die schon bei einem anderen Konto stehen', () {
    final tag = DateTime.utc(2026, 11, 3);
    final markt = _u(tag, 'Wochenmarkt', -23.40);
    final strom = _u(tag.add(const Duration(days: 2)), 'Stadtwerke', -80.00);
    final gehalt = _u(tag.add(const Duration(days: 4)), 'Gehalt', 2500.00);
    final datei = [markt, strom, gehalt];
    Umsatz gedreht(Umsatz u) => _u(u.buchungstag, u.text, -u.betrag);

    // Kein anderes Konto, oder keines kennt die Umsätze: nichts.
    expect(schonAufAnderemKonto(datei, {1: datei}, gewaehlt: 1), isNull);
    expect(schonAufAnderemKonto(datei, {}, gewaehlt: 1), isNull);
    expect(
      schonAufAnderemKonto(datei, {2: [_u(tag, 'Wochenmarkt', -23.41)]}, gewaehlt: 1),
      isNull,
    );
    // Gleicher Tag und Betrag, aber anderer Text: nichts.
    expect(
      schonAufAnderemKonto(datei, {2: [_u(tag, 'Wochenmarkt Nord', -23.40)]}, gewaehlt: 1),
      isNull,
    );

    // Mit gleichem Vorzeichen zählt schon ein Treffer.
    expect(
      schonAufAnderemKonto(datei, {1: datei, 2: [_u(tag, 'Wochenmarkt', -23.40)]}, gewaehlt: 1),
      (konto: 2, anzahl: 1),
    );
    // Genannt ist das Konto mit den meisten Treffern; ein Umsatz zählt nur
    // so oft, wie die Datei ihn hat.
    expect(
      schonAufAnderemKonto(datei, {
        2: [markt, markt],
        3: [markt, strom],
        4: [gehalt],
      }, gewaehlt: 1),
      (konto: 3, anzahl: 2),
    );

    // Mit umgekehrtem Vorzeichen erst ab der Hälfte der Umsätze der Datei.
    expect(schonAufAnderemKonto(datei, {2: [gedreht(markt)]}, gewaehlt: 1), isNull);
    expect(
      schonAufAnderemKonto(datei, {2: [gedreht(markt), gedreht(strom)]}, gewaehlt: 1),
      (konto: 2, anzahl: 2),
    );
    expect(
      schonAufAnderemKonto([markt, strom], {2: [gedreht(markt)]}, gewaehlt: 1),
      (konto: 2, anzahl: 1),
    );
    expect(schonAufAnderemKonto(const [], {2: [markt]}, gewaehlt: 1), isNull);

    expect(
      schonAufAnderemKontoSatz(1, 'Giro'),
      '1 Umsatz dieser Datei steht schon bei „Giro“. Stimmt das Konto der Datei?',
    );
    expect(
      schonAufAnderemKontoSatz(3, 'Giro'),
      '3 Umsätze dieser Datei stehen schon bei „Giro“. Stimmt das Konto der Datei?',
    );
    expect(ibanGehoertZu('Giro'), 'Die IBAN in der Datei gehört zu „Giro“.');
  });

  test('die Zeilen für die Importliste in Dateireihenfolge', () {
    final tag = DateTime.utc(2026, 11, 16);
    final a = _u(tag, 'A', -1.0), b = _u(tag, 'B', -2.0);
    final c = _u(tag, 'C', -3.0), d = _u(tag, 'D', -4.0);
    final Wiedererkennung w = (
      neu: [b, d],
      inListe: 1,
      frueher: 1,
      frueherEntfernt: [(umsatz: c, verlaufId: 12)],
    );
    expect(einzulesendeZeilen([a, b, c, d], w, wiederAufnehmen: false), [b, d]);
    expect(einzulesendeZeilen([a, b, c, d], w, wiederAufnehmen: true), [b, c, d]);

    // Zwei gleiche Umsätze sind zwei Objekte: nur das neue geht in die Liste.
    final erster = _u(tag, 'Bäckerei Korn', -3.50);
    final zweiter = _u(tag, 'Bäckerei Korn', -3.50);
    final Wiedererkennung nurZweiter =
        (neu: [zweiter], inListe: 0, frueher: 1, frueherEntfernt: []);
    final zeilen = einzulesendeZeilen([erster, zweiter], nurZweiter, wiederAufnehmen: false);
    expect(zeilen, hasLength(1));
    expect(identical(zeilen.single, zweiter), isTrue);
  });
}
