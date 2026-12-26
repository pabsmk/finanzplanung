import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresabschluss_anbieter.dart';
import 'package:finanzplanung/ui/vermoegen/vermoegen_anbieter.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/zahlungen/zahlungen_anbieter.dart';
import 'package:finanzplanung/ui/zahlungen/zahlungshinweise.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

final _stichtag = DateTime.utc(2026, 12, 3);

KreditZeile _kredit(int id, String name, {DateTime? erfasstAb}) => KreditZeile(
      id: id,
      name: name,
      bank: '',
      kreditsumme: 18000,
      zinssatz: 0.049,
      laufzeitMonate: 60,
      ersteRate: DateTime.utc(2024, 4, 15),
      erfasstAb: erfasstAb,
      anteilPerson1: 1,
      verwendung: 'Konsum',
    );

/// Wie in der Mappe: Zahlungen erfasst ab dem 01.10.2026.
final _autokredit = _kredit(1, 'Autokredit', erfasstAb: DateTime.utc(2026, 10, 1));
final _kuechenkredit = _kredit(2, 'Küche', erfasstAb: DateTime.utc(2026, 10, 1));

/// Ohne „Zahlungen erfasst ab“.
final _planKredit = _kredit(3, 'Möbel');

Zahlungswerte _werte(DateTime datum, double betrag,
        {String art = zahlungsartKreditrate, KreditZeile? kredit}) =>
    (datum: datum, betrag: betrag, zahlungsart: art, kredit: kredit);

Zahlungswerte _vertragszahlung(DateTime datum, double betrag) =>
    _werte(datum, betrag, art: zahlungsartVertrag);

const Festgehalten _nichts = (jahre: <int>[], staende: <DateTime>[]);

/// Wie in der Mappe: archivierte Jahre 2022–2025, die letzten beiden Stände.
final Festgehalten _mappe = (
  jahre: const [2022, 2023, 2024, 2025],
  staende: [DateTime.utc(2026, 10, 31), DateTime.utc(2026, 11, 30)],
);

const _abhilfe =
    'Übernimm die Änderung bei Bedarf im Jahresblatt mit „Aus dem Ist neu berechnen“.';
const _abhilfeSchulden = '$_abhilfe Für die Schulden halte vorher den Stand zum 31.12. unter '
    '„Vermögen & Sparziele“ neu fest und setze beim Neuberechnen den Haken „Vermögen und '
    'Schulden aus dem Stand …“.';
const _jahr2025 =
    'Das Jahr 2025 ist schon abgeschlossen; seine archivierten Werte rechnet die App nicht neu.';

String _standsatz(String datum) => 'Festgehaltene Monatsstände ab dem $datum ändern sich '
    'dadurch nicht – halte sie unter „Vermögen & Sparziele“ neu fest, wenn ihre Schulden die '
    'Korrektur enthalten sollen.';

const _s1 = 'Als Sondertilgung senkt die Zahlung ab ihrem Datum die Restschuld zusätzlich zu '
    'den geplanten Raten und zählt im Budget nicht mehr.';
const _s2 = 'Als Rate senkt die Zahlung die Restschuld nicht mehr – ohne „Zahlungen erfasst '
    'ab“ rechnet der Kredit die Raten nach Plan –, und im Budget steht sie unter „Kreditraten“.';
const _s3 = 'Als Sondertilgung zählt die Zahlung nicht mehr als Rate – der Kredit kann dann '
    'eine fehlende Rate melden –, und im Budget zählt sie nicht mehr. Die Restschuld bleibt '
    'gleich.';
const _s4 = 'Als Rate zählt die Zahlung für die Raten statt als Sondertilgung, und im Budget '
    'steht sie unter „Kreditraten“. Die Restschuld bleibt gleich.';
String _s5(String datum) => 'Die Zahlung liegt vor „Zahlungen erfasst ab“ ($datum): Sie zählt '
    'weder für die Raten noch für die Restschuld. Die Art bestimmt nur, ob sie im Budget unter '
    '„Kreditraten“ steht.';
const _s6 = 'Die Zahlung liegt nach dem heutigen Tag: Für Raten und Restschuld zählt sie erst '
    'ab ihrem Datum. Die Art bestimmt, ob sie im Budget unter „Kreditraten“ steht.';

List<Zahlungsband> _baender(Zahlungswerte alt, Zahlungswerte neu,
        {bool kredit = true, Festgehalten festgehalten = _nichts}) =>
    zahlungsbaender(
        kredit: kredit, alt: alt, neu: neu, festgehalten: festgehalten, stichtag: _stichtag);

void main() {
  group('Kontoimport', () {
    test('ein anderer Tag oder ein anderer Cent-Betrag zeigt den Hinweis zum Kontoimport', () {
      final alt = _vertragszahlung(DateTime.utc(2026, 3, 15), 105);
      const hinweis = (typ: StatusTyp.info, text: importsatzAendern);

      expect(_baender(alt, _vertragszahlung(DateTime.utc(2026, 3, 16), 105), kredit: false),
          [hinweis]);
      expect(_baender(alt, _vertragszahlung(DateTime.utc(2026, 3, 15), 105.01), kredit: false),
          [hinweis]);
      expect(_baender(alt, _vertragszahlung(DateTime.utc(2027, 3, 15), 105), kredit: false),
          [hinweis]);

      final rate = _werte(DateTime.utc(2026, 11, 15), 338.86, kredit: _autokredit);
      expect(_baender(rate, _werte(DateTime.utc(2026, 11, 15), 300, kredit: _autokredit)).first,
          hinweis);
      expect(importsatzAendern,
          'Liest du den Kontoauszug mit dieser Zahlung noch einmal ein, erscheint die '
          'ursprüngliche Buchung wieder als neu – Datum oder Betrag stimmen dann nicht mehr '
          'überein.');
    });

    test('Bruchteile eines Cents und eine andere Uhrzeit am selben Tag zählen nicht', () {
      final alt = _vertragszahlung(DateTime.utc(2026, 3, 15), 105);

      expect(_baender(alt, _vertragszahlung(DateTime.utc(2026, 3, 15), 105.004), kredit: false),
          isEmpty);
      expect(
          _baender(alt, _vertragszahlung(DateTime.utc(2026, 3, 15, 14, 30), 105), kredit: false),
          isEmpty);
      expect(importAnders(alt, _vertragszahlung(DateTime(2026, 3, 15, 23, 59), 105)), isFalse);
    });

    test('halbe Cent: was das Feld beim Öffnen zeigt, gilt als unverändert', () {
      final tag = DateTime.utc(2026, 3, 15);
      for (final betrag in [1.045, 250.755, 12.345, 2.675]) {
        final gezeigt = zahlAusText(zahlText(betrag))!;
        bool anders(double neu) =>
            importAnders(_vertragszahlung(tag, betrag), _vertragszahlung(tag, neu));
        expect(anders(gezeigt), isFalse, reason: '$betrag');
        expect(anders(betrag), isFalse, reason: '$betrag');
        expect(anders(gezeigt - 0.02), isTrue, reason: '$betrag');
        expect(anders(gezeigt + 0.02), isTrue, reason: '$betrag');
      }
    });

    test('ein beschädigter Betrag gilt als anderer und bricht nicht ab', () {
      for (final kaputt in [
        double.infinity,
        double.negativeInfinity,
        double.nan,
        double.maxFinite,
      ]) {
        expect(betragAnders(kaputt, 85), isTrue, reason: '$kaputt');
        expect(betragAnders(85, kaputt), isTrue, reason: '$kaputt');
        expect(betragAnders(kaputt, kaputt), isTrue, reason: '$kaputt');
      }
    });

    test('steht die Zahlung im Importverlauf, entfällt der Hinweis zum Kontoimport', () {
      final alt = _vertragszahlung(DateTime.utc(2025, 3, 15), 105);
      final neu = _vertragszahlung(DateTime.utc(2025, 3, 16), 105);
      final festgehalten = (typ: StatusTyp.warnung, text: '$_jahr2025 $_abhilfe');

      expect(_baender(alt, neu, kredit: false, festgehalten: _mappe),
          [(typ: StatusTyp.info, text: importsatzAendern), festgehalten]);
      expect(
        zahlungsbaender(
          kredit: false,
          alt: alt,
          neu: neu,
          festgehalten: _mappe,
          stichtag: _stichtag,
          imVerlauf: true,
        ),
        [festgehalten],
      );
      // Ohne Änderung bleibt es leer, mit und ohne Verlauf.
      expect(
        zahlungsbaender(
          kredit: false,
          alt: alt,
          neu: alt,
          festgehalten: _mappe,
          stichtag: _stichtag,
          imVerlauf: true,
        ),
        isEmpty,
      );
    });
  });

  group('kontosatzLoeschen', () {
    KontoZeile konto(int id, String name, {double? anfangsstand, DateTime? am}) => KontoZeile(
          id: id,
          name: name,
          art: 'Girokonto',
          inhaber: 'Gemeinsam',
          anfangsstand: anfangsstand,
          anfangsstandAm: am,
          hauptkonto: id == 1,
          bestand: id == 1,
          position: id,
          kennung: '',
          notiz: '',
        );
    final giro = konto(1, 'Giro Alltag', anfangsstand: 2350, am: DateTime.utc(2026));
    final haushalt =
        konto(2, 'Haushaltskonto', anfangsstand: 1000, am: DateTime.utc(2026, 7));
    final visa = konto(3, 'Visa Beispielbank');

    var naechsteId = 0;
    ZahlungZeile zahlung(int? kontoId, DateTime datum) => ZahlungZeile(
          id: ++naechsteId,
          datum: datum,
          zahlungsart: zahlungsartVertrag,
          zuordnung: 'Strom Stadtwerke',
          betrag: 95,
          notiz: '',
          gezahltVon: 'Gemeinsam',
          kontoId: kontoId,
        );

    String? satz(List<ZahlungZeile> zahlungen, {int? bestand = 1}) => kontosatzLoeschen(
        zahlungen: zahlungen, konten: [giro, haushalt, visa], bestand: bestand);

    test('eine Zahlung, mehrere und je Konto ein Satz in der Reihenfolge der Konten', () {
      expect(satz([zahlung(1, DateTime.utc(2026, 3, 2))]),
          'Seine Zahlung verschwindet auch aus dem Kontostand von „Giro Alltag“.');
      expect(
        satz([
          zahlung(2, DateTime.utc(2026, 10, 3)),
          zahlung(1, DateTime.utc(2026, 3, 2)),
          zahlung(1, DateTime.utc(2026, 4, 2)),
        ]),
        'Seine 2 Zahlungen verschwinden auch aus dem Kontostand von „Giro Alltag“. Seine '
        'Zahlung verschwindet auch aus dem Kontostand von „Haushaltskonto“.',
      );
      expect(
        satz([for (var i = 0; i < 1874; i++) zahlung(1, DateTime.utc(2026, 5, 2))]),
        'Seine 1.874 Zahlungen verschwinden auch aus dem Kontostand von „Giro Alltag“.',
      );
    });

    test('ohne Anfangsstand oder vor dem Anfangsdatum kein Satz', () {
      expect(satz([zahlung(3, DateTime.utc(2026, 5, 2))]), isNull);
      expect(satz([zahlung(2, DateTime.utc(2026, 6, 3))]), isNull);
      // Am Anfangstag zählt sie, auch mit Uhrzeit.
      expect(satz([zahlung(2, DateTime(2026, 7, 1, 9))]),
          'Seine Zahlung verschwindet auch aus dem Kontostand von „Haushaltskonto“.');
      expect(satz(const []), isNull);
    });

    test('eine Zahlung ohne Konto zählt beim Konto aus der Umstellung, ohne es nirgends', () {
      expect(satz([zahlung(null, DateTime.utc(2026, 5, 2))]),
          'Seine Zahlung verschwindet auch aus dem Kontostand von „Giro Alltag“.');
      expect(satz([zahlung(null, DateTime.utc(2026, 5, 2))], bestand: null), isNull);
      expect(satz([zahlung(2, DateTime.utc(2026, 8, 2))], bestand: null),
          'Seine Zahlung verschwindet auch aus dem Kontostand von „Haushaltskonto“.');
    });
  });

  group('zählt für die Restschuld', () {
    test('ohne „Zahlungen erfasst ab“ zählen nur Sondertilgungen', () {
      final tag = DateTime.utc(2026, 11, 15);
      expect(zaehltFuerRestschuld(_planKredit, zahlungsartKreditrate, tag, _stichtag), isFalse);
      expect(zaehltFuerRestschuld(_planKredit, zahlungsartSondertilgung, tag, _stichtag), isTrue);
    });

    test('mit „Zahlungen erfasst ab“ zählt jede Art ab diesem Tag', () {
      for (final art in [zahlungsartKreditrate, zahlungsartSondertilgung]) {
        expect(zaehltFuerRestschuld(_autokredit, art, DateTime.utc(2026, 10, 1), _stichtag),
            isTrue);
        expect(zaehltFuerRestschuld(_autokredit, art, DateTime.utc(2026, 11, 15), _stichtag),
            isTrue);
        expect(zaehltFuerRestschuld(_autokredit, art, DateTime.utc(2026, 9, 30), _stichtag),
            isFalse);
      }
    });

    test('nach dem heutigen Tag und ohne Kredit zählt nichts', () {
      for (final kredit in [_autokredit, _planKredit]) {
        expect(
            zaehltFuerRestschuld(
                kredit, zahlungsartSondertilgung, DateTime.utc(2026, 12, 4), _stichtag),
            isFalse);
        expect(zaehltFuerRestschuld(kredit, zahlungsartSondertilgung, _stichtag, _stichtag),
            isTrue);
      }
      expect(
          zaehltFuerRestschuld(null, zahlungsartSondertilgung, DateTime.utc(2026, 11, 15),
              _stichtag),
          isFalse);
    });
  });

  group('Festgehaltenes bei Vertragszahlungen', () {
    final festgehalten = (
      jahre: const [2024, 2025],
      staende: [DateTime.utc(2026, 11, 30)],
    );

    test('ein Datum aus einem abgeschlossenen Jahr nennt das Jahr und die Abhilfe', () {
      expect(
        _baender(_vertragszahlung(DateTime.utc(2025, 3, 15), 45),
            _vertragszahlung(DateTime.utc(2026, 3, 15), 45),
            kredit: false, festgehalten: festgehalten),
        [
          (typ: StatusTyp.info, text: importsatzAendern),
          (
            typ: StatusTyp.warnung,
            text: 'Das Jahr 2025 ist schon abgeschlossen; seine archivierten Werte rechnet die '
                'App nicht neu. Übernimm die Änderung bei Bedarf im Jahresblatt mit „Aus dem '
                'Ist neu berechnen“.',
          ),
        ],
      );
    });

    test('liegen altes und neues Datum in abgeschlossenen Jahren, nennt es beide', () {
      final baender = _baender(_vertragszahlung(DateTime.utc(2024, 3, 15), 45),
          _vertragszahlung(DateTime.utc(2025, 3, 15), 45),
          kredit: false, festgehalten: festgehalten);
      expect(baender.last, (
        typ: StatusTyp.warnung,
        text: 'Die Jahre 2024 und 2025 sind schon abgeschlossen; ihre archivierten Werte '
            'rechnet die App nicht neu. $_abhilfe',
      ));
    });

    test('nur die Jahre der beiden Daten zählen, nicht die dazwischen', () {
      final baender = _baender(_vertragszahlung(DateTime.utc(2023, 3, 15), 45),
          _vertragszahlung(DateTime.utc(2026, 3, 15), 45),
          kredit: false, festgehalten: (jahre: const [2023, 2024, 2025], staende: const []));
      expect(baender.last.text,
          'Das Jahr 2023 ist schon abgeschlossen; seine archivierten Werte rechnet die App '
          'nicht neu. $_abhilfe');
    });

    test('ohne anderen Tag oder Betrag gibt es kein Band, auch im abgeschlossenen Jahr', () {
      final alt = _vertragszahlung(DateTime.utc(2025, 3, 15), 45);
      expect(_baender(alt, alt, kredit: false, festgehalten: festgehalten), isEmpty);
    });

    test('ein festgehaltener Monatsstand allein zeigt bei Verträgen nichts', () {
      expect(
        _baender(_vertragszahlung(DateTime.utc(2026, 11, 2), 45),
            _vertragszahlung(DateTime.utc(2026, 11, 3), 45),
            kredit: false, festgehalten: festgehalten),
        [(typ: StatusTyp.info, text: importsatzAendern)],
      );
      // Auch wenn die Werte einen Kredit tragen: Beim Vertrag zählt keine Restschuld.
      expect(
        _baender(_werte(DateTime.utc(2026, 11, 15), 338.86, kredit: _autokredit),
            _werte(DateTime.utc(2026, 11, 15), 300, kredit: _autokredit),
            kredit: false, festgehalten: festgehalten),
        [(typ: StatusTyp.info, text: importsatzAendern)],
      );
    });
  });

  group('Festgehaltenes bei Kreditzahlungen', () {
    test('ein anderer Betrag nennt die Monatsstände ab dem ersten betroffenen Monat', () {
      expect(
        _baender(_werte(DateTime.utc(2026, 11, 15), 338.86, kredit: _autokredit),
            _werte(DateTime.utc(2026, 11, 15), 300, kredit: _autokredit),
            festgehalten: _mappe),
        [
          (typ: StatusTyp.info, text: importsatzAendern),
          (typ: StatusTyp.warnung, text: _standsatz('30.11.2026')),
        ],
      );
    });

    test('der frühere der beiden Tage bestimmt den ersten Monatsstand', () {
      final baender = _baender(_werte(DateTime.utc(2026, 11, 15), 338.86, kredit: _autokredit),
          _werte(DateTime.utc(2026, 10, 15), 338.86, kredit: _autokredit),
          festgehalten: _mappe);
      expect(baender[1], (typ: StatusTyp.warnung, text: _standsatz('31.10.2026')));
    });

    test('Zahlungen nach dem letzten Stand nennen keinen Monatsstand', () {
      expect(
        _baender(_werte(DateTime.utc(2026, 12, 15), 338.86, kredit: _autokredit),
            _werte(DateTime.utc(2026, 12, 20), 338.86, kredit: _autokredit),
            festgehalten: _mappe),
        [(typ: StatusTyp.info, text: importsatzAendern)],
      );
    });

    test('ein abgeschlossenes Jahr mit Wirkung auf die Restschuld nennt auch die Schulden', () {
      final kredit = _kredit(4, 'Auto alt', erfasstAb: DateTime.utc(2025, 1, 1));
      expect(
        _baender(_werte(DateTime.utc(2025, 6, 15), 338.86, kredit: kredit),
            _werte(DateTime.utc(2025, 6, 15), 300, kredit: kredit),
            festgehalten: (jahre: const [2025], staende: const [])).last,
        (typ: StatusTyp.warnung, text: '$_jahr2025 $_abhilfeSchulden'),
      );
    });

    test('ein anderer Betrag ohne Wirkung auf die Restschuld nennt die kurze Abhilfe', () {
      // Ohne „Zahlungen erfasst ab“ rechnet der Kredit die Raten nach Plan.
      expect(
        _baender(_werte(DateTime.utc(2025, 6, 15), 197.71, kredit: _planKredit),
            _werte(DateTime.utc(2025, 6, 15), 190, kredit: _planKredit),
            festgehalten: _mappe),
        [
          (typ: StatusTyp.info, text: importsatzAendern),
          (typ: StatusTyp.warnung, text: '$_jahr2025 $_abhilfe'),
        ],
      );
    });

    test('nur die Art geändert, nachdem Zahlungen erfasst werden: kein Warnband', () {
      expect(
        _baender(_werte(DateTime.utc(2026, 11, 15), 338.86, kredit: _autokredit),
            _werte(DateTime.utc(2026, 11, 15), 338.86,
                art: zahlungsartSondertilgung, kredit: _autokredit),
            festgehalten: _mappe),
        [(typ: StatusTyp.info, text: _s3)],
      );
    });

    test('nur die Art geändert ohne „Zahlungen erfasst ab“: Warnband und Satz zur Art', () {
      expect(
        _baender(_werte(DateTime.utc(2026, 11, 15), 197.71, kredit: _planKredit),
            _werte(DateTime.utc(2026, 11, 15), 197.71,
                art: zahlungsartSondertilgung, kredit: _planKredit),
            festgehalten: _mappe),
        [
          (typ: StatusTyp.warnung, text: _standsatz('30.11.2026')),
          (typ: StatusTyp.info, text: _s1),
        ],
      );
    });

    test('ein anderer Kredit wirkt auf die Restschuld, auch bei gleichem Tag und Betrag', () {
      final alt = _werte(DateTime.utc(2026, 11, 15), 338.86, kredit: _autokredit);
      final neu = _werte(DateTime.utc(2026, 11, 15), 338.86, kredit: _kuechenkredit);
      expect(wirktAufRestschuld(alt, neu, _stichtag), isTrue);
      expect(_baender(alt, neu, festgehalten: _mappe),
          [(typ: StatusTyp.warnung, text: _standsatz('30.11.2026'))]);
    });

    test('ein gelöschter Kredit auf beiden Seiten wirkt nicht auf eine Restschuld', () {
      final alt = _werte(DateTime.utc(2026, 11, 15), 338.86);
      expect(wirktAufRestschuld(alt, alt, _stichtag), isFalse);
      expect(_baender(alt, alt, festgehalten: _mappe), isEmpty);
    });
  });

  group('Satz zur Art', () {
    String? satz(KreditZeile? kredit, DateTime datum, String bisher, String neu,
            {DateTime? stichtag}) =>
        artsatz(
            bisherArt: bisher,
            neu: _werte(datum, 100, art: neu, kredit: kredit),
            stichtag: stichtag ?? _stichtag);

    const rate = zahlungsartKreditrate;
    const sonder = zahlungsartSondertilgung;
    final november = DateTime.utc(2026, 11, 15);

    test('ohne „Zahlungen erfasst ab“', () {
      expect(satz(_planKredit, november, rate, sonder), _s1);
      expect(satz(_planKredit, november, sonder, rate), _s2);
    });

    test('mit „Zahlungen erfasst ab“, Datum ab diesem Tag', () {
      expect(satz(_autokredit, november, rate, sonder), _s3);
      expect(satz(_autokredit, november, sonder, rate), _s4);
      expect(satz(_autokredit, DateTime.utc(2026, 10, 1), rate, sonder), _s3);
    });

    test('ein Datum vor „Zahlungen erfasst ab“', () {
      expect(satz(_autokredit, DateTime.utc(2026, 9, 15), rate, sonder), _s5('01.10.2026'));
      expect(satz(_autokredit, DateTime.utc(2026, 9, 30), sonder, rate), _s5('01.10.2026'));
    });

    test('ein Datum nach dem heutigen Tag, mit und ohne „Zahlungen erfasst ab“', () {
      final dezember = DateTime.utc(2026, 12, 15);
      expect(satz(_autokredit, dezember, rate, sonder), _s6);
      expect(satz(_planKredit, dezember, sonder, rate), _s6);
    });

    test('liegt „Zahlungen erfasst ab“ nach dem heutigen Tag, gilt der Satz zum Erfassen', () {
      final spaeter = _kredit(5, 'Neu', erfasstAb: DateTime.utc(2027, 1, 1));
      expect(satz(spaeter, DateTime.utc(2026, 12, 15), rate, sonder), _s5('01.01.2027'));
    });

    test('gleiche Art oder kein Kredit: kein Satz; bei Verträgen nie', () {
      expect(satz(_autokredit, november, rate, rate), isNull);
      expect(satz(null, november, rate, sonder), isNull);
      expect(
        _baender(_werte(november, 45, art: zahlungsartVertrag),
            _werte(november, 45, art: zahlungsartSondertilgung, kredit: _autokredit),
            kredit: false),
        isEmpty,
      );
    });
  });

  group('Löschen', () {
    ZahlungZeile zahlung(DateTime datum, {double betrag = 338.86}) => ZahlungZeile(
          id: 7,
          datum: datum,
          zahlungsart: zahlungsartKreditrate,
          zuordnung: 'Autokredit',
          betrag: betrag,
          notiz: '',
          gezahltVon: gezahltVonGemeinsam,
        );

    test('der Text nennt die Zahlung und den Kontoimport, ohne Absätze', () {
      for (final datum in [DateTime.utc(2026, 11, 15), DateTime.utc(2025, 6, 15)]) {
        final text = loeschtext(zahlung(datum));
        expect(
            text,
            'Die Zahlung vom ${datumText(datum)} über ${euro(338.86)} auf „Autokredit“ wird '
            'gelöscht. Liest du einen Kontoauszug mit dieser Zahlung noch einmal ein, erscheint '
            'die Buchung wieder als neu.');
        expect(text, isNot(contains('\n')));
      }
      expect(loeschtext(zahlung(DateTime.utc(2026, 11, 15))),
          startsWith('Die Zahlung vom 15.11.2026 über 338,86'));
      expect(importsatzLoeschen,
          'Liest du einen Kontoauszug mit dieser Zahlung noch einmal ein, erscheint die Buchung '
          'wieder als neu.');
    });

    test('Vertrag ohne abgeschlossenes Jahr: kein Hinweis', () {
      expect(
        festhaltetext(
            daten: [DateTime.utc(2026, 3, 15)],
            restschuld: false,
            festgehalten: (jahre: const [2025], staende: [DateTime.utc(2026, 11, 30)])),
        isNull,
      );
    });

    test('Kreditzahlung, die für die Restschuld zählt, vor einem Monatsstand', () {
      final datum = DateTime.utc(2026, 11, 15);
      expect(
        festhaltetext(
            daten: [datum],
            restschuld: zaehltFuerRestschuld(_autokredit, zahlungsartKreditrate, datum, _stichtag),
            festgehalten: _mappe),
        _standsatz('30.11.2026'),
      );
    });

    test('ein abgeschlossenes Jahr: Kredit-Abhilfe nur, wenn die Zahlung zählt', () {
      final datum = DateTime.utc(2025, 6, 15);
      final archiv = (jahre: const [2025], staende: const <DateTime>[]);
      final kredit = _kredit(4, 'Auto alt', erfasstAb: DateTime.utc(2025, 1, 1));

      expect(
        festhaltetext(
            daten: [datum],
            restschuld: zaehltFuerRestschuld(kredit, zahlungsartKreditrate, datum, _stichtag),
            festgehalten: archiv),
        '$_jahr2025 $_abhilfeSchulden',
      );
      expect(
        festhaltetext(
            daten: [datum],
            restschuld: zaehltFuerRestschuld(_planKredit, zahlungsartKreditrate, datum, _stichtag),
            festgehalten: archiv),
        '$_jahr2025 $_abhilfe',
      );
    });

    test('Monatsstand und abgeschlossenes Jahr stehen mit Leerzeichen hintereinander', () {
      final datum = DateTime.utc(2025, 6, 15);
      final kredit = _kredit(4, 'Auto alt', erfasstAb: DateTime.utc(2025, 1, 1));
      final text = festhaltetext(
          daten: [datum],
          restschuld: zaehltFuerRestschuld(kredit, zahlungsartSondertilgung, datum, _stichtag),
          festgehalten: _mappe);
      expect(text, '${_standsatz('31.10.2026')} $_jahr2025 $_abhilfeSchulden');
      expect(text, isNot(contains('\n')));
    });

    test('der Hinweis gleicht dem Warnband, wenn nur der Betrag geändert wird', () {
      final festgehalten = (
        jahre: const [2025, 2026],
        staende: [DateTime.utc(2026, 11, 30)],
      );
      final datum = DateTime.utc(2026, 11, 15);
      final baender = _baender(_werte(datum, 338.86, kredit: _autokredit),
          _werte(datum, 300, kredit: _autokredit),
          festgehalten: festgehalten);
      final loeschhinweis = festhaltetext(
          daten: [datum],
          restschuld: zaehltFuerRestschuld(_autokredit, zahlungsartKreditrate, datum, _stichtag),
          festgehalten: festgehalten);

      expect(loeschhinweis, isNotNull);
      expect(baender.where((b) => b.typ == StatusTyp.warnung).single.text, loeschhinweis);
    });
  });

  group('Festgehaltenes aus der Datenbank', () {
    late AppDatenbank db;
    late ProviderContainer c;

    setUp(() async {
      db = AppDatenbank(NativeDatabase.memory());
      for (final jahr in [2025, 2023, 2024]) {
        await db.into(db.jahre).insert(JahreCompanion.insert(
            jahr: Value(jahr),
            einnahmen: 52000,
            ausgaben: 48000,
            gesamtvermoegen: 30000,
            schulden: 9000));
      }
      for (final monat in [DateTime.utc(2026, 10, 31), DateTime.utc(2026, 11, 30)]) {
        await db.into(db.vermoegensstaende).insert(
            VermoegensstaendeCompanion.insert(monat: monat, vermoegen: 31000, schulden: 7000));
      }
    });
    tearDown(() async {
      c.dispose();
      await db.close();
    });

    void starte([List<Override> overrides = const []]) => c = ProviderContainer(
        overrides: [datenbankProvider.overrideWithValue(db), ...overrides]);

    /// Der Wert von [anbieter], sobald er [passt] – die Quellen kommen als Strom.
    Future<T> sobald<T>(ProviderListenable<T> anbieter, bool Function(T wert) passt) {
      final fertig = Completer<T>();
      final abo = c.listen<T>(anbieter, (_, neu) {
        if (passt(neu) && !fertig.isCompleted) fertig.complete(neu);
      }, fireImmediately: true);
      return fertig.future.timeout(const Duration(seconds: 10)).whenComplete(abo.close);
    }

    final staende = [DateTime.utc(2026, 10, 31), DateTime.utc(2026, 11, 30)];

    test('Jahre und Monatsstände kommen aufsteigend, auch wenn die Stände neueste zuerst '
        'kommen', () async {
      starte();
      final festgehalten = await sobald(festgehaltenProvider,
          (Festgehalten f) => f.jahre.length == 3 && f.staende.length == 2);

      expect(festgehalten.jahre, [2023, 2024, 2025]);
      expect(festgehalten.staende, staende);
      expect((await c.read(vermoegensstaendeProvider.future)).first.monat,
          DateTime.utc(2026, 11, 30));
    });

    test('Monatsstände, die noch laden, zählen als leer; die Jahre bleiben', () async {
      final nie = StreamController<List<VermoegensstandZeile>>();
      // Ohne Zuhörer pausiert die Quelle; das Schließen nicht abwarten.
      addTearDown(() => unawaited(nie.close()));
      starte([vermoegensstaendeProvider.overrideWith((ref) => nie.stream)]);

      final festgehalten =
          await sobald(festgehaltenProvider, (Festgehalten f) => f.jahre.length == 3);
      expect(festgehalten.jahre, [2023, 2024, 2025]);
      expect(festgehalten.staende, isEmpty);
    });

    test('Jahre mit einem Fehler zählen als leer; die Monatsstände bleiben', () async {
      starte([archivjahreProvider.overrideWith((ref) => Stream.error('kaputt'))]);

      final festgehalten =
          await sobald(festgehaltenProvider, (Festgehalten f) => f.staende.length == 2);
      expect(festgehalten.staende, staende);
      expect(festgehalten.jahre, isEmpty);
      expect(c.read(archivjahreProvider).hasError, isTrue);
    });

    test('Monatsstände mit einem Fehler nach einem Wert zählen als leer', () async {
      final quelle = StreamController<List<VermoegensstandZeile>>();
      addTearDown(() => unawaited(quelle.close()));
      // Ohne neuen Versuch bleibt die Quelle beim Fehler stehen, statt neu zu laden.
      c = ProviderContainer(
        overrides: [
          datenbankProvider.overrideWithValue(db),
          vermoegensstaendeProvider.overrideWith((ref) => quelle.stream),
        ],
        retry: (_, _) => null,
      );
      quelle.add([
        VermoegensstandZeile(monat: DateTime.utc(2026, 11, 30), vermoegen: 31000, schulden: 7000),
      ]);
      await sobald(festgehaltenProvider,
          (Festgehalten f) => f.jahre.length == 3 && f.staende.length == 1);

      quelle.addError('kaputt');
      final festgehalten =
          await sobald(festgehaltenProvider, (Festgehalten f) => f.staende.isEmpty);

      // Der alte Wert bleibt in der Quelle stehen, zählt aber nicht.
      final stand = c.read(vermoegensstaendeProvider);
      expect(stand.hasError, isTrue);
      expect(stand.isLoading, isFalse);
      expect(stand.value?.single.monat, DateTime.utc(2026, 11, 30));
      expect(festgehalten.jahre, [2023, 2024, 2025]);
    });

    test('Monatsstände, die mit altem Wert neu laden, zählen als leer', () async {
      final quellen = [
        StreamController<List<VermoegensstandZeile>>(),
        StreamController<List<VermoegensstandZeile>>(),
      ];
      for (final q in quellen) {
        addTearDown(() => unawaited(q.close()));
      }
      var aufbau = 0;
      starte([vermoegensstaendeProvider.overrideWith((ref) => quellen[aufbau++].stream)]);
      quellen.first.add([
        VermoegensstandZeile(monat: DateTime.utc(2026, 11, 30), vermoegen: 31000, schulden: 7000),
      ]);
      await sobald(festgehaltenProvider,
          (Festgehalten f) => f.jahre.length == 3 && f.staende.length == 1);

      c.invalidate(vermoegensstaendeProvider);
      final festgehalten =
          await sobald(festgehaltenProvider, (Festgehalten f) => f.staende.isEmpty);

      final quelle = c.read(vermoegensstaendeProvider);
      expect(quelle.isLoading, isTrue);
      expect(quelle.value?.single.monat, DateTime.utc(2026, 11, 30));
      expect(festgehalten.jahre, [2023, 2024, 2025]);
      expect(aufbau, 2);
    });
  });
}
