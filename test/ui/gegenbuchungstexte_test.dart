import 'package:finanzplanung/data/buchungen_repository.dart' show kontovorzeichen;
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/konten/umbuchungspaare.dart';
import 'package:finanzplanung/domain/kontoimport/uebertragswahl.dart';
import 'package:finanzplanung/domain/kontoimport/zuordnung_konten.dart';
import 'package:finanzplanung/ui/haushaltsbuch/gegenbuchungstexte.dart';
import 'package:flutter_test/flutter_test.dart';

// Die Formatierer setzen vor „€“ ein geschütztes Leerzeichen.
const _eur = '\u00a0€';

const _giro = 1, _visa = 2, _tagesgeld = 3;

Kontoangabe _konto(int id, String name, String art) => (
      id: id,
      bestand: id == _giro,
      name: name,
      art: art,
      hatAnfangsstand: true,
      anfangsstandAm: DateTime.utc(2026, 1, 1),
      geschlossenAm: null,
      hauptkonto: id == _giro,
      position: id,
    );

Buchungskern _buchung(int id, int konto, DateTime datum, double betrag, String typ,
        String kategorie, String text, {int? gegenkonto}) =>
    (
      id: id,
      kontoId: konto,
      datum: datum,
      cent: (betrag * 100).round(),
      typ: typ,
      vorzeichen: kontovorzeichen(typ),
      kategorie: kategorie,
      gegenkontoId: gegenkonto,
      text: text,
    );

/// Giro, Visa und Tagesgeld; die Buchung 1 auf der Visa bzw. 10 auf dem
/// Tagesgeld hat keine Gegenbuchung, die übrigen sind die Umsätze, mit denen
/// sie verbunden werden kann.
Uebertragslage _lage() {
  final april = DateTime.utc(2026, 4, 15);
  return Uebertragslage(
    konten: [
      _konto(_giro, 'Giro Alltag', kontoartGirokonto),
      _konto(_visa, 'Visa Beispielbank', kontoartKreditkarte),
      _konto(_tagesgeld, 'Tagesgeld Beispielbank', kontoartTagesgeld),
    ],
    stichworte: const [],
    vertraege: const {
      'Sparvertrag': (name: 'Sparvertrag', kategorie: 'Sparen & Vorsorge', zielkontoId: null),
    },
    buchungen: [
      _buchung(1, _visa, DateTime.utc(2026, 4, 17), 200, 'Umbuchung (Zugang)', 'Umbuchung',
          'Ausgleich Abrechnung März', gegenkonto: _giro),
      _buchung(2, _giro, april, 200, 'Ausgabe', 'Sonstiges', 'Kreditkarte Visa Abrechnung'),
      _buchung(3, _giro, april, 200, 'Umbuchung (Abgang)', 'Umbuchung', 'Übertrag Visa'),
      _buchung(10, _tagesgeld, DateTime.utc(2026, 6, 16), 300, 'Umbuchung (Zugang)',
          'Umbuchung', 'Gutschrift Sparen', gegenkonto: _giro),
      _buchung(11, _giro, DateTime.utc(2026, 6, 15), 300, 'Ausgabe', 'Sparen & Vorsorge',
          'Dauerauftrag Sparen Tagesgeld'),
      _buchung(12, _giro, DateTime.utc(2026, 6, 14), 300, 'Umbuchung (Abgang)', 'Umbuchung',
          'Übertrag Tagesgeld'),
      _buchung(20, _giro, DateTime.utc(2026, 9, 2), 1412.30, 'Umbuchung (Abgang)', 'Umbuchung',
          'Ausgleich Erstattung', gegenkonto: _visa),
      _buchung(21, _visa, DateTime.utc(2026, 9, 1), 1412.30, 'Einnahme', 'Sonstige Einnahmen',
          'Gutschrift Händler'),
      _buchung(22, _visa, DateTime.utc(2026, 9, 3), 1412.30, 'Erstattung', 'Lebensmittel',
          'Erstattung Händler'),
    ],
    zahlungen: [
      (
        id: 1,
        kontoId: _giro,
        datum: DateTime.utc(2026, 6, 1),
        cent: 30000,
        zufluss: null,
        vertrag: 'Sparvertrag',
        kreditrate: false,
        text: 'Sparvertrag Rate',
      ),
    ],
    zeilen: const [],
    belegt: const {},
    einlesezeitraeume: const [],
    einnahmen: const ['Sonstige Einnahmen'],
    ausgaben: const ['Sonstiges', 'Sparen & Vorsorge', 'Lebensmittel'],
    stichtag: DateTime.utc(2026, 11, 20),
    abgeschlosseneJahre: const {},
  );
}

String _wirkung(Uebertragslage lage, int buchungId, Knoten bewegung, {required bool sparrate}) =>
    verbindenWirkungstext(
      lage,
      verbindenWirkung(lage, buchungId, bewegung, sparrate: sparrate),
      buchungId: buchungId,
      bewegung: bewegung,
      sparrate: sparrate,
    );

void main() {
  group('alle Texte zu Gegenbuchung fehlt mit den Beispielen', () {
    test('Tooltip am Kennzeichen für Abbuchung und Eingang', () {
      expect(
        gegenbuchungTooltip(
            gegenkonto: 'Haushaltskonto',
            cent: 50000,
            fenster: 5,
            datum: DateTime.utc(2026, 7, 3),
            zugang: false),
        'Auf „Haushaltskonto“ fehlt ein passender Eingang über 500,00$_eur (bis 5 Tage vor oder '
        'nach dem 03.07.). Lies den Auszug von „Haushaltskonto“ ein, oder klick hier, um zu '
        'sagen, was passiert ist.',
      );
      expect(
        gegenbuchungTooltip(
            gegenkonto: 'Giro Alltag',
            cent: 9640,
            fenster: 10,
            datum: DateTime.utc(2026, 1, 12),
            zugang: true),
        'Auf „Giro Alltag“ fehlt ein passender Abgang über 96,40$_eur (bis 10 Tage vor oder '
        'nach dem 12.01.). Lies den Auszug von „Giro Alltag“ ein, oder klick hier, um zu sagen, '
        'was passiert ist.',
      );
    });

    test('Kopfzeile des Dialogs', () {
      expect(
        gegenbuchungKopfzeile(
            konto: 'Visa Beispielbank',
            datum: DateTime.utc(2026, 4, 17),
            cent: 63500,
            text: 'Ausgleich Abrechnung März'),
        'Visa Beispielbank · 17.04. · 635,00$_eur · „Ausgleich Abrechnung März“',
      );
    });

    test('Titel der vier Wege an Abbuchung und Eingang', () {
      final anfang = DateTime.utc(2026, 7, 1);
      String titel(Gegenbuchungsweg w, bool zugang) => wegTitel(w,
          gegenkonto: 'Haushaltskonto', zugang: zugang, vorAnfangsstand: anfang);
      expect(titel(Gegenbuchungsweg.anlegen, false),
          'Das Geld kam auf „Haushaltskonto“ an – Eingang dort eintragen');
      expect(titel(Gegenbuchungsweg.vorAnfangsstand, false),
          'Es kam vor dem 01.07.2026 auf „Haushaltskonto“ an – vor deinem Anfangsstand');
      expect(titel(Gegenbuchungsweg.gegenkontoLeeren, false),
          'Es kam nie an (z. B. Rücklastschrift)');
      expect(titel(Gegenbuchungsweg.verbinden, false), 'Das Geld steht schon auf „Haushaltskonto“');
      expect(titel(Gegenbuchungsweg.anlegen, true),
          'Das Geld kam von „Haushaltskonto“ – Abbuchung dort eintragen');
      expect(titel(Gegenbuchungsweg.vorAnfangsstand, true),
          'Es ging vor dem 01.07.2026 von „Haushaltskonto“ ab – vor deinem Anfangsstand');
      expect(titel(Gegenbuchungsweg.gegenkontoLeeren, true),
          'Es kam nie von dort (z. B. Rücklastschrift)');
      expect(titel(Gegenbuchungsweg.verbinden, true),
          'Die Abbuchung steht schon auf „Haushaltskonto“');
      expect(
        () => wegTitel(Gegenbuchungsweg.vorAnfangsstand, gegenkonto: 'Giro', zugang: false),
        throwsArgumentError,
      );
    });

    test('Sätze zum Weg vor dem Anfangsstand und zum Schließtag', () {
      expect(
        vorAnfangsstandHinweis(
            gegenkonto: 'Haushaltskonto', am: DateTime.utc(2026, 7, 1), zugang: false),
        'Nur wählen, wenn das Geld vor dem 01.07.2026 auf „Haushaltskonto“ ankam und deshalb '
        'schon im Anfangsstand steckt.',
      );
      expect(
        vorAnfangsstandHinweis(
            gegenkonto: 'Haushaltskonto', am: DateTime.utc(2026, 7, 1), zugang: true),
        'Nur wählen, wenn das Geld vor dem 01.07.2026 von „Haushaltskonto“ abging und deshalb '
        'im Anfangsstand schon fehlt.',
      );
      expect(
        vorAnfangsstandDatumSatz(
            gegenkonto: 'Visa Beispielbank', datum: DateTime.utc(2025, 12, 31)),
        'Die Gegenbuchung bekommt das Datum 31.12.2025, den Tag vor dem Anfangsstand. Der Stand '
        'von „Visa Beispielbank“ ändert sich dadurch nicht.',
      );
      expect(
        schliesstagSatz(gegenkonto: 'Haushaltskonto', datum: DateTime.utc(2026, 7, 20)),
        'Die Gegenbuchung bekommt das Datum 20.07.2026 – an diesem Tag hast du „Haushaltskonto“ '
        'geschlossen.',
      );
    });

    test('Fehlertexte am Datumsfeld, je Fehler einer', () {
      String? text(Datumsfehler? f) => datumsfehlerText(f,
          gegenkonto: 'Haushaltskonto',
          anfangsstandAm: DateTime.utc(2026, 7, 1),
          geschlossenAm: DateTime.utc(2026, 7, 20),
          buchung: DateTime.utc(2026, 7, 3));
      expect(text(null), isNull);
      expect(text(Datumsfehler.vorAnfangsdatum),
          'Frühestens 01.07.2026 – ab diesem Tag führst du „Haushaltskonto“ in der App.');
      expect(text(Datumsfehler.nachSchliesstag),
          'Spätestens 20.07.2026 – an diesem Tag hast du „Haushaltskonto“ geschlossen.');
      expect(text(Datumsfehler.zuWeitVonBuchung),
          'Höchstens 31 Tage vor oder nach der Buchung vom 03.07.2026.');
    });

    test('Hinweis auf den vorhandenen Umsatz, Listeneintrag und Gegenkonto leeren', () {
      expect(
        vorhandenerUmsatzHinweis(
            gegenkonto: 'Giro Alltag', cent: 63500, datum: DateTime.utc(2026, 4, 15), zugang: true),
        'Auf „Giro Alltag“ steht schon ein Umsatz über 635,00$_eur vom 15.04. Ist es dieser, '
        'wähle „Die Abbuchung steht schon auf „Giro Alltag““.',
      );
      expect(
        vorhandenerUmsatzHinweis(
            gegenkonto: 'Haushaltskonto',
            cent: 50000,
            datum: DateTime.utc(2026, 7, 4),
            zugang: false),
        'Auf „Haushaltskonto“ steht schon ein Umsatz über 500,00$_eur vom 04.07. Ist es dieser, '
        'wähle „Das Geld steht schon auf „Haushaltskonto““.',
      );
      expect(
        bewegungseintrag(
            konto: 'Giro',
            datum: DateTime.utc(2026, 4, 15),
            cent: 20000,
            text: 'Kreditkarte Visa Abrechnung',
            art: 'Ausgabe Sonstiges'),
        'Giro · 15.04. · 200,00$_eur · „Kreditkarte Visa Abrechnung“ · Ausgabe Sonstiges',
      );
      expect(
        gegenkontoLeerenSatz(typ: 'Umbuchung (Abgang)', kategorie: 'Umbuchung'),
        'Die Buchung bleibt „Umbuchung (Abgang)“ unter „Umbuchung“, nur ohne Gegenkonto. War es '
        'eine Ausgabe oder Einnahme, nimm unten „Buchung bearbeiten …“.',
      );
    });

    test('Wirkungszeile beim Anlegen als Sparrate und als Umschichten', () {
      String wirkung(bool sparrate) => anlegenWirkung(
            sparrate: sparrate,
            text: 'Gutschrift Sparen',
            gegenkonto: 'Haushaltskonto',
            kategorie: 'Sparen & Vorsorge',
            cent: 30000,
            konto: 'Tagesgeld Beispielbank',
          );
      expect(
        wirkung(true),
        'Danach steht „Gutschrift Sparen“ auf „Haushaltskonto“ als Ausgabe Sparen & Vorsorge '
        '300,00$_eur; dieser Eingang auf „Tagesgeld Beispielbank“ ist die Umbuchung dazu.',
      );
      expect(
        wirkung(false),
        'Danach steht „Gutschrift Sparen“ auf „Haushaltskonto“ als Umbuchung auf „Tagesgeld '
        'Beispielbank“ und zählt nicht als Ausgabe.',
      );
    });

    test('Wirkungszeile beim Verbinden je Art der vorhandenen Bewegung', () {
      final lage = _lage();
      const buchung = Knotenart.buchung;
      expect(
        _wirkung(lage, 1, (art: buchung, id: 2), sparrate: false),
        'Danach zählt „Kreditkarte Visa Abrechnung“ vom 15.04. nicht mehr als Ausgabe '
        '(Sonstiges im April 2026 −200,00$_eur). Kontostände bleiben.',
      );
      expect(
        _wirkung(lage, 1, (art: buchung, id: 3), sparrate: false),
        'Danach gehören „Übertrag Visa“ vom 15.04. auf „Giro Alltag“ und diese Buchung '
        'zusammen. Kontostände bleiben.',
      );
      expect(
        _wirkung(lage, 10, (art: buchung, id: 11), sparrate: true),
        'Danach bleibt „Dauerauftrag Sparen Tagesgeld“ vom 15.06. Ausgabe Sparen & Vorsorge '
        '300,00$_eur; diese Buchung ist der Eingang dazu.',
      );
      expect(
        _wirkung(lage, 10, (art: buchung, id: 12), sparrate: false),
        'Danach gehören „Übertrag Tagesgeld“ vom 14.06. auf „Giro Alltag“ und diese Buchung '
        'zusammen. Kontostände bleiben.',
      );
      expect(
        _wirkung(lage, 10, (art: Knotenart.zahlung, id: 1), sparrate: true),
        'Danach bleibt „Sparvertrag Rate“ vom 01.06. Zahlung an „Sparvertrag“ über 300,00$_eur; '
        'diese Buchung ist der Eingang dazu.',
      );
      expect(
        _wirkung(lage, 10, (art: Knotenart.zahlung, id: 1), sparrate: false),
        'Die Zahlung an „Sparvertrag“ wird zur Umbuchung auf „Tagesgeld Beispielbank“ – sie '
        'zählt nicht mehr als Ausgabe.',
      );
    });

    test('Satz unter dem Kästchen, wenn die Wahl ohne Haken nichts schreibt', () {
      expect(
        ohneHakenText,
        'Ohne den Haken ändert sich nichts: Erst das Zielkonto am Vertrag verbindet die Zahlung '
        'mit dieser Buchung.',
      );
    });

    test('Wirkungsband beim Umstellen von Ausgabe, Einnahme und Erstattung', () {
      final oktober = DateTime.utc(2026, 10, 28);
      expect(
        umstellwirkung(
          vorherTyp: 'Ausgabe',
          kategorie: 'Sonstiges',
          datum: oktober,
          betrag: 297.15,
          konto: 'Giro Alltag',
        ),
        'Danach zählt die Buchung nicht mehr als Ausgabe: Die Ausgaben unter „Sonstiges“ im '
        'Oktober 2026 sinken um 297,15$_eur, im Budget ebenso; die Sparquote ändert sich. Der '
        'Kontostand von „Giro Alltag“ bleibt gleich.',
      );
      expect(
        umstellwirkung(
          vorherTyp: 'Ausgabe',
          kategorie: 'Sparen & Vorsorge',
          datum: DateTime.utc(2026, 9, 15),
          betrag: 300,
          konto: 'Giro Alltag',
          festeAusgabe: 'Sparplan',
        ),
        'Danach zählt die Buchung nicht mehr als Ausgabe: Die Ausgaben unter „Sparen & Vorsorge“ '
        'im September 2026 sinken um 300,00$_eur, im Budget ebenso; die Sparquote ändert sich. '
        'Der Kontostand von „Giro Alltag“ bleibt gleich. Der Abgleich der festen Ausgabe '
        '„Sparplan“ findet diese Abbuchung dann nicht mehr.',
      );
      expect(
        umstellwirkung(
          vorherTyp: 'Einnahme',
          kategorie: 'Sonstige Einnahmen',
          datum: DateTime.utc(2026, 7, 4),
          betrag: 500,
          konto: 'Haushaltskonto',
        ),
        'Danach zählt die Buchung nicht mehr als Einnahme: Die Einnahmen unter „Sonstige '
        'Einnahmen“ im Juli 2026 sinken um 500,00$_eur; die Sparquote ändert sich. Der '
        'Kontostand von „Haushaltskonto“ bleibt gleich.',
      );
      expect(
        umstellwirkung(
          vorherTyp: 'Erstattung',
          kategorie: 'Lebensmittel',
          datum: DateTime.utc(2026, 11, 9),
          betrag: 12.49,
          konto: 'Haushaltskonto',
        ),
        'Danach mindert die Buchung die Ausgaben nicht mehr: Die Ausgaben unter „Lebensmittel“ '
        'im November 2026 steigen um 12,49$_eur, im Budget ebenso; die Sparquote ändert sich. '
        'Der Kontostand von „Haushaltskonto“ bleibt gleich.',
      );
      expect(
        () => umstellwirkung(
          vorherTyp: 'Umbuchung (Abgang)',
          kategorie: 'Umbuchung',
          datum: oktober,
          betrag: 1,
          konto: 'Giro Alltag',
        ),
        throwsArgumentError,
      );
    });

    test('feste Ausgabe im Abgleich: gleiche Kategorie, höchstens 25 Prozent, erste nach Name',
        () {
      const feste = [
        (name: 'Sparplan Zwei', kategorie: 'Sparen & Vorsorge', betrag: 300.0),
        (name: 'sparplan Eins', kategorie: 'Sparen & Vorsorge', betrag: 320.0),
        (name: 'Miete', kategorie: 'Wohnen', betrag: 300.0),
      ];
      expect(
        festeAusgabeImAbgleich(kategorie: 'Sparen & Vorsorge', betrag: 300, feste: feste),
        'sparplan Eins',
      );
      expect(festeAusgabeImAbgleich(kategorie: 'Wohnen', betrag: 400, feste: feste), 'Miete');
      // 25 % von 240 sind 60: 300 passt gerade noch, 320 nicht mehr.
      expect(
        festeAusgabeImAbgleich(kategorie: 'Sparen & Vorsorge', betrag: 240, feste: feste),
        'Sparplan Zwei',
      );
      expect(festeAusgabeImAbgleich(kategorie: 'Wohnen', betrag: 239.99, feste: feste), isNull);
      expect(festeAusgabeImAbgleich(kategorie: 'Kleidung', betrag: 300, feste: feste), isNull);
    });

    test('zweites Kästchen beim Kontowechsel', () {
      expect(
        stichwortMerktSich(stichwort: 'Gutschrift Sparen', neu: 'Giro Alltag'),
        'Stichwort „Gutschrift Sparen“ merkt sich künftig „Giro Alltag“',
      );
    });

    test('offene Überträge in Kontenliste, Bändern und Dashboard, Band der Kreditkarte', () {
      expect(uebertraegeOffenZeile(2), '2 Überträge offen');
      expect(
        uebertraegeOffenBand(2),
        '2 Überträge zwischen deinen Konten sind offen – Ausgaben und Kontostände stimmen erst '
        'danach.',
      );
      expect(uebertraegeChip(2), '2 Überträge');
      expect(
        kartenabrechnungText('Visa Beispielbank'),
        'Die Abbuchung der Kartenabrechnung vom Girokonto ist keine Ausgabe – die Einkäufe '
        'stehen schon einzeln auf „Visa Beispielbank“. Stell sie im Haushaltsbuch auf '
        '„Umbuchung“ mit Gegenkonto „Visa Beispielbank“; die App merkt sich das auf Wunsch für '
        'die nächsten Monate.',
      );
    });

    test('Rückfrage zur Umbuchung für Abbuchung und Eingang in drei Absätzen', () {
      expect(
        zurUmbuchungText(
          beschreibung: 'Blumen Wochenmarkt',
          datum: DateTime.utc(2026, 9, 22),
          betrag: 27.5,
          typ: 'Ausgabe',
          gegenkonto: 'Giro Alltag',
          wirkung: 'Danach zählt die Buchung nicht mehr als Ausgabe.',
        ),
        '„Blumen Wochenmarkt“ vom 22.09.2026 über 27,50$_eur wird zur Umbuchung (Abgang) auf '
        '„Giro Alltag“.\n\nDanach zählt die Buchung nicht mehr als Ausgabe.\n\nFehlt auf „Giro '
        'Alltag“ der passende Eingang, zeigt das Haushaltsbuch danach „Gegenbuchung fehlt“.',
      );
      for (final typ in ['Einnahme', 'Erstattung']) {
        expect(
          zurUmbuchungText(
            beschreibung: 'Gutschrift Jana',
            datum: DateTime.utc(2026, 7, 4),
            betrag: 500,
            typ: typ,
            gegenkonto: 'Giro Alltag',
            wirkung: 'Wirkung.',
          ),
          '„Gutschrift Jana“ vom 04.07.2026 über 500,00$_eur wird zur Umbuchung (Zugang) von '
          '„Giro Alltag“.\n\nWirkung.\n\nFehlt auf „Giro Alltag“ die passende Abbuchung, zeigt '
          'das Haushaltsbuch danach „Gegenbuchung fehlt“.',
          reason: typ,
        );
      }
    });
  });

  test('Minus als typografisches Minus', () {
    final lage = _lage();
    final ausgabe = _wirkung(lage, 1, (art: Knotenart.buchung, id: 2), sparrate: false);
    final einnahme = _wirkung(lage, 20, (art: Knotenart.buchung, id: 21), sparrate: false);
    final erstattung = _wirkung(lage, 20, (art: Knotenart.buchung, id: 22), sparrate: false);
    for (final satz in [ausgabe, einnahme]) {
      expect(satz, contains('−'));
      expect(satz, isNot(contains('-')));
    }
    expect(
      einnahme,
      'Danach zählt „Gutschrift Händler“ vom 01.09. nicht mehr als Einnahme (Sonstige '
      'Einnahmen im September 2026 −1.412,30$_eur). Kontostände bleiben.',
    );
    expect(
      erstattung,
      'Danach mindert „Erstattung Händler“ vom 03.09. die Ausgaben nicht mehr (Lebensmittel im '
      'September 2026 +1.412,30$_eur). Kontostände bleiben.',
    );
  });

  test('Einzahl und Mehrzahl', () {
    expect(
      weitereKaestchen(k: 1, gegenkonto: 'Haushaltskonto'),
      'Auch für die eine weitere Buchung mit Gegenkonto „Haushaltskonto“, der die Gegenbuchung '
      'fehlt – mit ihrem eigenen Datum',
    );
    expect(
      weitereKaestchen(k: 2, gegenkonto: 'Haushaltskonto'),
      'Auch für die 2 weiteren Buchungen mit Gegenkonto „Haushaltskonto“, denen die '
      'Gegenbuchung fehlt – jede mit ihrem eigenen Datum',
    );
    expect(
      weitereKaestchen(k: 2, gegenkonto: 'Haushaltskonto', sparrate: true),
      'Auch für die 2 weiteren Buchungen mit Gegenkonto „Haushaltskonto“, denen die '
      'Gegenbuchung fehlt – jede mit ihrem eigenen Datum, ebenfalls als „Sparrate“',
    );
    expect(
      weitereKaestchen(k: 1, gegenkonto: 'Haushaltskonto', sparrate: false),
      'Auch für die eine weitere Buchung mit Gegenkonto „Haushaltskonto“, der die Gegenbuchung '
      'fehlt – mit ihrem eigenen Datum, ebenfalls als „Umschichten“',
    );
    expect(() => weitereKaestchen(k: 0, gegenkonto: 'Haushaltskonto'), throwsArgumentError);
    final schliesstag = DateTime.utc(2026, 7, 20);
    expect(
      weitereKaestchen(k: 2, gegenkonto: 'Haushaltskonto', spaetestens: schliesstag),
      'Auch für die 2 weiteren Buchungen mit Gegenkonto „Haushaltskonto“, denen die '
      'Gegenbuchung fehlt – jede mit ihrem eigenen Datum, spätestens am 20.07.2026',
    );
    expect(
      weitereKaestchen(
          k: 1, gegenkonto: 'Haushaltskonto', sparrate: true, spaetestens: schliesstag),
      'Auch für die eine weitere Buchung mit Gegenkonto „Haushaltskonto“, der die Gegenbuchung '
      'fehlt – mit ihrem eigenen Datum, spätestens am 20.07.2026, ebenfalls als „Sparrate“',
    );
    expect(
      anlegenNachSchliesstagSatz(gegenkonto: 'Haushaltskonto', geschlossenAm: schliesstag),
      '„Haushaltskonto“ hast du am 20.07.2026 geschlossen – mehr als 31 Tage vor dieser '
      'Buchung. Eine Gegenbuchung dort würde nicht mehr zu ihr passen.',
    );
    expect(uebertraegeOffenZeile(1), '1 Übertrag offen');
    expect(uebertraegeOffenZeile(3), '3 Überträge offen');
    expect(
      uebertraegeOffenBand(1),
      '1 Übertrag zwischen deinen Konten ist offen – Ausgaben und Kontostände stimmen erst '
      'danach.',
    );
    expect(uebertraegeOffenBand(3), startsWith('3 Überträge zwischen deinen Konten sind offen'));
    expect(uebertraegeChip(1), '1 Übertrag');
    expect(uebertraegeChip(3), '3 Überträge');
  });

  test('Tausenderpunkt über euro', () {
    expect(
      gegenbuchungKopfzeile(
          konto: 'Giro Alltag', datum: DateTime.utc(2026, 6, 1), cent: 123450, text: 'Umzug'),
      'Giro Alltag · 01.06. · 1.234,50$_eur · „Umzug“',
    );
    expect(
      gegenbuchungTooltip(
          gegenkonto: 'Tagesgeld',
          cent: 250000,
          fenster: 5,
          datum: DateTime.utc(2026, 6, 1),
          zugang: false),
      startsWith('Auf „Tagesgeld“ fehlt ein passender Eingang über 2.500,00$_eur '),
    );
    expect(
      weitereKaestchen(k: 1200, gegenkonto: 'Giro'),
      startsWith('Auch für die 1.200 weiteren Buchungen'),
    );
    expect(
      umstellwirkung(
          vorherTyp: 'Ausgabe',
          kategorie: 'Wohnen',
          datum: DateTime.utc(2026, 3, 1),
          betrag: 1234.5,
          konto: 'Giro'),
      contains('im März 2026 sinken um 1.234,50$_eur,'),
    );
    expect(uebertraegeOffenZeile(1200), '1.200 Überträge offen');
    expect(uebertraegeOffenBand(1200), startsWith('1.200 Überträge zwischen deinen Konten'));
    expect(uebertraegeChip(1200), '1.200 Überträge');
    expect(
      zurUmbuchungText(
          beschreibung: 'Miete',
          datum: DateTime.utc(2026, 3, 1),
          betrag: 1234.5,
          typ: 'Ausgabe',
          gegenkonto: 'Giro',
          wirkung: ''),
      startsWith('„Miete“ vom 01.03.2026 über 1.234,50$_eur wird'),
    );
  });
}
