// Die Wortlaute zu den Abrechnungen: vollständig, kurz und ohne Urteil.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/nebenkosten/kostenkatalog.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostenfristen.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostentexte.dart';
import 'package:flutter_test/flutter_test.dart';

import 'nebenkosten_beispiel.dart';

const _nb = '\u00A0';

/// Alle ganzen Sätze dieses Bereichs.
List<String> _saetze() {
  final tag = datum(2027, 5, 20);
  ErwarteteAbrechnung erwartet(int jahr) => (
        wohnungId: 1,
        art: Abrechnungsart.beides,
        von: datum(jahr, 1, 1),
        bis: datum(jahr, 12, 31),
        frist: zugangsfrist(datum(jahr, 12, 31)),
        angenommen: true,
      );
  return [
    textSchluesselUnvollstaendig,
    for (final w in Wohnform.values) ...[
      katalogText(w),
      steuerjahrText(w),
      zeitraumjahrText(w),
      for (final eintrag in gutZuWissen(Eckdaten(wohnform: w, erhaltenAm: tag))) eintrag.text,
    ],
    textKabel,
    textGlasfaser,
    textSchluesselMiete,
    textVerteilung,
    textOhneGewaehr,
    textZeitraumZuLang,
    textNutzungAusserhalb,
    textNutzungVertauscht,
    textEinAuszug,
    textArtZusammen,
    textHeizkosten,
    textPauschale,
    for (final berichtigung in [false, true])
      zugangsbandText(Zugangspruefung(
        frist: zugangsfrist(tag),
        lage: Zugangslage.nachAblauf,
        betrag: 300,
        berichtigung: berichtigung,
      )),
    textFristAbgelaufen,
    textEinwendungsfristAbgelaufen,
    textZugangsfrist,
    textEinwendungsfrist,
    textWochenende,
    textZeitraumAngenommen,
    textNachHakenZugang,
    textNachHakenPruefung,
    for (final stichtag in [tag, datum(2027, 6, 22)]) klagefristText(tag, stichtag: stichtag),
    for (final angelegt in [false, true])
      for (final auszug in [null, datum(2027, 1, 1), datum(2027, 7, 1)])
        abrechnungFehltText(
          frist: tag,
          beendetAm: auszug,
          stichtag: datum(2027, 8, 1),
          angelegt: angelegt,
        ),
    keineAbrechnungText([erwartet(2025), erwartet(2026)])!,
    textFaelligkeitMiete,
    textFaelligkeitHausgeld,
    textEinsicht,
    textBeschluss,
    textMerktermin,
    textRuecklage,
    textRuecklageFehlt,
    textQuote,
    for (final arten in [
      [Paragraf35a.haushaltsnah],
      [Paragraf35a.handwerker],
      [Paragraf35a.haushaltsnah, Paragraf35a.handwerker],
    ])
      fehlenderSatzText(arten, 2026),
    text35aHoechstbetrag,
    text35aGetragen,
    text35aVorbelegt,
    text35aNichtBewohnt,
    text35aArbeitskosten,
    text35aZuordnung,
    verschiedeneJahreText(2027),
    ersetzenText(2027),
    textNichtRechenbar,
  ];
}

/// Titel, Zusätze und Kennzeichen, die keine ganzen Sätze sind.
List<String> _kurztexte() => [
      textKeinHinweis,
      for (final a in Abrechnungsart.values) ...[
        a.bezeichnung,
        a.kurz,
        ergebnistext(-1, a),
        ergebnistext(1, a),
        zugangstitel(a, zeitraum: '2026', wohnung: 'Ferienhaus'),
        einwendungstitel(a, zeitraum: '2026'),
      ],
      titelEinwendungsfrist,
      titelBeschluss,
      beschlusstitel(zeitraum: '2026', fassung: fassungstext(berichtigt: true)),
      for (final k in Kataloghinweis.values) kataloghinweisText(k),
      for (final h in const <Positionshinweis>[
        SchluesselUnvollstaendig(),
        NichtMitgezaehlt(herausgerechnet: true),
        WeichtAb(-3),
        Gestiegen(0.2),
      ])
        positionshinweisText(h),
      for (final lage in Zugangslage.values) zugangslageText(lage),
      for (final p in Pruefstand.values) pruefstandText(p),
      for (final f in Faelligkeitsart.values)
        faelligkeitText((art: f, tag: datum(2027, 7, 15)))!.bezeichnung,
      zusatzKeineAbrechnung,
      zusatzOhneZugang,
      zusatzEinwendungErhoben,
      zusatzAngenommen(datum(2026, 9, 15), datum(2026, 12, 31)),
      zusatzKlage(datum(2027, 5, 20)),
      werktagZusatz(datum(2027, 12, 27)),
    ];

void main() {
  test('kein Text urteilt, rät oder benutzt ein Wort der Verwaltung', () {
    const verboten = [
      'empfehl', 'du musst', 'anspruch', 'falsch', 'unzulässig', 'objekt', //
      'hauptwohnung', 'nicht umlagefähig', 'fristgerecht', 'verspätet',
    ];
    for (final text in [..._saetze(), ..._kurztexte()]) {
      for (final wort in verboten) {
        expect(text.toLowerCase(), isNot(contains(wort)), reason: text);
      }
    }
  });

  test('jeder Hinweis ist ein ganzer Satz, höchstens zwei', () {
    // Die leise Zeile über fehlende Abrechnungen und die Wahl des Steuerjahrs
    // bestehen ebenfalls aus höchstens zwei Sätzen.
    for (final text in _saetze()) {
      expect(text, endsWith('.'));
      final ohneTage = text.replaceAll(RegExp(r'\d+\.(?=\d| Juli)'), '');
      expect('.'.allMatches(ohneTage).length, lessThanOrEqualTo(2), reason: text);
    }
  });

  test('Paragraf und Betrag bleiben am Zeilenende beisammen', () {
    final titel = [
      for (final w in Wohnform.values)
        for (final eintrag in gutZuWissen(Eckdaten(wohnform: w))) eintrag.titel,
    ];
    for (final text in [..._saetze(), ..._kurztexte(), ...titel]) {
      expect(text, isNot(matches(RegExp(r'§ 35a|\d €'))));
    }
  });

  test('beim Ersetzen festgehaltener Beträge', () {
    expect(
      ersetzenText(2027),
      'Die §${_nb}35a-Beträge der ursprünglichen Abrechnung sind für 2027 festgehalten. '
      '„Ersetzen“ löscht diese Belege und hält die berichtigten Beträge fest.',
    );
  });

  test('Ergebnis', () {
    const beides = Abrechnungsart.beides;
    const hausgeld = Abrechnungsart.hausgeld;
    expect(ergebnistext(84.2, beides), 'Guthaben 84,20$_nb€');
    expect(ergebnistext(-120, beides), 'Nachzahlung 120,00$_nb€');
    expect(ergebnistext(84.2, hausgeld), 'Überdeckung 84,20$_nb€');
    expect(ergebnistext(-120, hausgeld), 'Nachschuss 120,00$_nb€');
    expect(ergebnistext(-120, Abrechnungsart.hauskosten), 'Nachzahlung 120,00$_nb€');
    for (final art in Abrechnungsart.values) {
      expect(ergebnistext(0, art), 'ausgeglichen');
      expect(ergebnistext(-0.004, art), 'ausgeglichen');
    }
  });

  test('Titel einer Abrechnung', () {
    expect(
      abrechnungstitel(Eckdaten(bis: datum(2025, 12, 31))),
      'Betriebs- und Heizkosten 2025',
    );
    expect(
      abrechnungstitel(const Eckdaten(art: 'betriebskosten')),
      'Betriebskosten ohne Zeitraum',
    );
  });

  test('Band am Ergebnis', () {
    Zugangspruefung pruefung({required bool berichtigung}) => Zugangspruefung(
          frist: zugangsfrist(datum(2026, 12, 31)),
          lage: Zugangslage.nachAblauf,
          betrag: 300,
          berichtigung: berichtigung,
        );
    const ende = ' Ob eine Nachforderung ausgeschlossen ist, hängt davon ab, ob der Vermieter '
        'die Verspätung zu vertreten hat; offene vereinbarte Vorauszahlungen und ein Guthaben '
        'sind nicht betroffen.';
    expect(
      zugangsbandText(pruefung(berichtigung: false)),
      'Die Frist ist nach dieser Rechnung abgelaufen; 300,00$_nb€ liegen über den '
      'vereinbarten Vorauszahlungen.$ende',
    );
    expect(
      zugangsbandText(pruefung(berichtigung: true)),
      'Die Frist ist nach dieser Rechnung abgelaufen; Unterschied zur ursprünglichen '
      'Abrechnung: 300,00$_nb€.$ende',
    );
  });

  test('Klagefrist vor und nach dem Klagetag', () {
    final beschluss = datum(2027, 5, 20);
    expect(
      klagefristText(beschluss, stichtag: datum(2027, 6, 21)),
      'Klage bis Montag, 21.06.2027, Begründung bis Dienstag, 20.07.2027 – gerechnet ab dem '
      'Beschluss, nicht ab dem Protokoll, und gemeint ist der Eingang bei Gericht. Ob eine '
      'Klage die Frist wahrt, beurteilt die App nicht.',
    );
    expect(
      klagefristText(beschluss, stichtag: datum(2027, 6, 22)),
      'Die Frist ist nach dieser Rechnung abgelaufen.',
    );
  });

  test('leise Zeile über erwartete Abrechnungen', () {
    ErwarteteAbrechnung erwartet(int jahr, {bool angenommen = false}) => (
          wohnungId: 1,
          art: Abrechnungsart.beides,
          von: datum(jahr, 1, 1),
          bis: datum(jahr, 12, 31),
          frist: zugangsfrist(datum(jahr, 12, 31)),
          angenommen: angenommen,
        );
    expect(keineAbrechnungText(const []), isNull);
    expect(
      keineAbrechnungText([erwartet(2026), erwartet(2026)]),
      'Für 2026 ist noch keine Abrechnung angelegt.',
    );
    expect(
      keineAbrechnungText([erwartet(2026), erwartet(2025, angenommen: true)]),
      'Für 2025 und 2026 sind noch keine Abrechnungen angelegt.',
    );
    expect(
      keineAbrechnungText([erwartet(2026, angenommen: true)]),
      'Für 2026 ist noch keine Abrechnung angelegt. '
      'Den Zeitraum hat die App ab deinem Einzug angenommen.',
    );
  });

  test('Fälligkeit und Prüfstand', () {
    expect(faelligkeitText(null), isNull);
    expect({
      for (final art in Faelligkeitsart.values)
        art: faelligkeitText((art: art, tag: datum(2027, 7, 15)))!.bezeichnung,
    }, {
      Faelligkeitsart.zuZahlenBis: 'Zu zahlen bis',
      Faelligkeitsart.anhalt: 'Offen seit (Anhalt)',
      Faelligkeitsart.guthabenSeit: 'Guthaben offen seit',
      Faelligkeitsart.lautBeschluss: 'Fällig laut Beschluss',
      Faelligkeitsart.lautVerwaltung: 'Termin der Verwaltung',
      Faelligkeitsart.bezahlt: 'Bezahlt am',
      Faelligkeitsart.gutgeschrieben: 'Gutgeschrieben am',
    });
    expect(
      faelligkeitText((art: Faelligkeitsart.bezahlt, tag: datum(2027, 7, 15)))!.wert,
      '15.07.2027',
    );
    expect(
      [for (final p in Pruefstand.values) pruefstandText(p)],
      ['offen', 'Einwendung erhoben', 'abgeschlossen'],
    );
  });

  test('Steuerjahr je Nutzung', () {
    for (final (nutzung, ende) in [
      (Wohnform.miete, 'Einmalige Leistungen rechnet die App bei Mietern im Jahr des Zugangs.'),
      (Wohnform.eigentumswohnung, 'Einmalige Leistungen zählen im Jahr des Beschlusses.'),
      (Wohnform.eigenheim, 'Du kannst das Steuerjahr am Beleg ändern.'),
    ]) {
      expect(steuerjahrText(nutzung), endsWith(ende));
      expect(zeitraumjahrText(nutzung), 'Ändere bei Bedarf das Steuerjahr am Beleg.');
    }
  });

  test('„Gut zu wissen“ je Nutzung', () {
    List<String> titel(Eckdaten e) => [for (final eintrag in gutZuWissen(e)) eintrag.titel];
    expect(titel(Eckdaten(erhaltenAm: datum(2026, 10, 15))), [
      'Einwendungen bis 15.10.2027',
      'Schlüssel',
      'Katalog der Betriebskosten',
      'Belege einsehen',
      'Heizkosten',
    ]);
    expect(titel(const Eckdaten()), hasLength(4));
    expect(titel(const Eckdaten(art: 'betriebskosten')), isNot(contains('Heizkosten')));
    expect(titel(const Eckdaten(art: 'heizkosten')), contains('Heizkosten'));
    expect(
      titel(const Eckdaten(wohnform: Wohnform.eigentumswohnung)),
      ['Beschluss', 'Fälligkeit', 'Verteilung', 'Erhaltungsrücklage'],
    );
    expect(titel(const Eckdaten(wohnform: Wohnform.eigenheim)), ['§${_nb}35a']);
  });

  test('Zusatz unter einem Termin', () {
    expect(terminzusatz(), isNull);
    expect(terminzusatz(wohnung: 'altes Haus'), 'altes Haus');
    expect(terminzusatz(texte: ['einwendung', 'b']), 'Einwendung · b');
    expect(
      terminzusatz(wohnung: 'Ferienhaus', fassung: 'berichtigte Abrechnung', texte: ['a']),
      'Ferienhaus · berichtigte Abrechnung · a',
    );
    expect(kalenderjahr(2026).bis, datum(2026, 12, 31));
  });
}
