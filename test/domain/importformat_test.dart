// Das gemerkte Format eines Kontos: als JSON schreiben und lesen, auf eine
// neue Datei anwenden und beim Wählen des Kontos die Zuordnung bestimmen.
import 'package:finanzplanung/domain/kontoimport/importformat.dart';
import 'package:finanzplanung/domain/kontoimport/kontoauszug.dart';
import 'package:flutter_test/flutter_test.dart';

const _ing = 'Umsatzanzeige;Datei erstellt am: 08.12.2026 10:15\n'
    'IBAN;DE00 0000 0000 0000 0000 00\n'
    'Buchung;Valuta;Auftraggeber/Empfänger;Buchungstext;Verwendungszweck;Saldo;Währung;'
    'Betrag;Währung\n'
    '04.12.2026;04.12.2026;EDEKA Center;Lastschrift;Einkauf;1.234,56;EUR;-112,45;EUR\n'
    '05.12.2026;05.12.2026;Familienkasse;Gutschrift;Kindergeld;1.347,01;EUR;259,00;EUR\n';

const _nurSollHaben = 'Datum;Text;Soll;Haben\n'
    '02.12.2026;Einkauf;84,37;\n'
    '03.12.2026;Gehalt;;1.850,00\n';

const _ohneKopf = '01.12.2026;Miete Dezember Hausverwaltung Kraus;DE44;-1.150,00\n'
    '02.12.2026;REWE SAGT DANKE 4711;DE55;-84,37\n';

/// Das Format, das beim Einlesen von [csv] mit dem Vorschlag entstünde.
String _gemerkt(String csv) {
  final auszug = Kontoauszug.lesen(csv);
  return Importformat.aus(auszug.vorschlag, auszug).zuJson();
}

void main() {
  test('das Format einer Zuordnung als JSON', () {
    final ing = Kontoauszug.lesen(_ing);
    expect(
      Importformat.aus(ing.vorschlag, ing).zuJson(),
      '{"v":1,"kopf":true,"spalten":9,"datum":{"name":"Buchung","nr":1},'
      '"betrag":{"name":"Betrag","nr":1},"soll":null,"haben":null,'
      '"empfaenger":{"name":"Auftraggeber/Empfänger","nr":1},'
      '"zweck":{"name":"Verwendungszweck","nr":1},"status":null,"umkehren":false}',
    );
    // Die zweite Spalte „Währung“ ist ihr zweites Vorkommen.
    final waehrung = Importformat.aus(ing.vorschlag.mit(betrag: 8, umkehren: true), ing);
    expect(waehrung.betrag, (name: 'Währung', nr: 2));
    expect(waehrung.zuJson(), contains('"betrag":{"name":"Währung","nr":2}'));
    expect(waehrung.zuJson(), endsWith('"umkehren":true}'));

    final zwei = Kontoauszug.lesen(_nurSollHaben);
    expect(
      Importformat.aus(zwei.vorschlag, zwei).zuJson(),
      '{"v":1,"kopf":true,"spalten":4,"datum":{"name":"Datum","nr":1},"betrag":null,'
      '"soll":{"name":"Soll","nr":1},"haben":{"name":"Haben","nr":1},"empfaenger":null,'
      '"zweck":{"name":"Text","nr":1},"status":null,"umkehren":false}',
    );

    final rueckfall = Kontoauszug.lesen(_ohneKopf);
    expect(
      Importformat.aus(rueckfall.vorschlag, rueckfall).zuJson(),
      '{"v":1,"kopf":false,"spalten":4,"datum":{"name":"Spalte 1","nr":1},'
      '"betrag":{"name":"Spalte 4","nr":4},"soll":null,"haben":null,"empfaenger":null,'
      '"zweck":{"name":"Spalte 2","nr":2},"status":null,"umkehren":false}',
    );
  });

  test('ein gemerktes Format lesen', () {
    for (final csv in [_ing, _nurSollHaben, _ohneKopf]) {
      final text = _gemerkt(csv);
      expect(Importformat.ausJson(text)!.zuJson(), text);
    }

    const gueltig = '{"v":1,"kopf":true,"spalten":3,"datum":{"name":"Tag","nr":1},'
        '"betrag":{"name":"Betrag","nr":1},"umkehren":false}';
    expect(Importformat.ausJson(gueltig), isNotNull);
    expect(Importformat.ausJson(gueltig)!.empfaenger, isNull);
    for (final kaputt in [
      '',
      '{kaputt',
      '[]',
      gueltig.replaceFirst('"v":1', '"v":2'),
      gueltig.replaceFirst('"datum":{"name":"Tag","nr":1},', ''),
      gueltig.replaceFirst('"nr":1}', '"nr":0}'),
      gueltig.replaceFirst('"spalten":3', '"spalten":0'),
      gueltig.replaceFirst('"kopf":true', '"kopf":"ja"'),
      gueltig.replaceFirst(',"umkehren":false', ''),
      gueltig.replaceFirst('"betrag":{"name":"Betrag","nr":1}', '"betrag":null,'
          '"soll":{"name":"Soll","nr":1}'),
      gueltig.replaceFirst('"umkehren"', '"zweck":{"nr":2},"umkehren"'),
    ]) {
      expect(Importformat.ausJson(kaputt), isNull, reason: kaputt);
    }
    expect(Importformat.ausJson(gueltig.replaceFirst('"v":1', '"v":1,"neu":true')), isNotNull);

    // Klein geschriebene Namen, wie sie die Umstellung ablegt.
    const umstellung = '{"v":1,"kopf":true,"spalten":5,'
        '"datum":{"name":"buchungstag","nr":1},"betrag":{"name":"betrag","nr":1},'
        '"soll":null,"haben":null,"empfaenger":{"name":"empfänger","nr":1},'
        '"zweck":{"name":"verwendungszweck","nr":1},"status":null,"umkehren":false}';
    final gelesen = Importformat.ausJson(umstellung);
    expect(gelesen, isNotNull);
    expect(gelesen!.zuJson(), umstellung);
  });

  test('ein gemerktes Format auf eine Datei anwenden', () {
    const kopf = 'Buchungstag;Empfänger;Verwendungszweck;Betrag;Umsatzstatus\n';
    const zeile = '01.12.2026;Muster GmbH;Gehalt;3.250,00;Gebucht\n';
    final format = Importformat.ausJson(_gemerkt('$kopf$zeile'))!;

    final gleich = Kontoauszug.lesen('$kopf$zeile');
    final a = format.anwenden(gleich);
    expect(a.zuordnung, gleich.vorschlag);
    expect(a.fehlendePflicht, isEmpty);
    expect(a.fehlendeWahl, isEmpty);

    // Umsortiert, anders geschrieben: über den Namen gefunden.
    final umsortiert = Kontoauszug.lesen(
      'BETRAG;umsatzstatus;Verwendungszweck;Buchungstag;EMPFÄNGER\n'
      '3.250,00;Gebucht;Gehalt;01.12.2026;Muster GmbH\n',
    );
    final b = format.anwenden(umsortiert);
    expect(
      (b.zuordnung.datum, b.zuordnung.betrag, b.zuordnung.empfaenger, b.zuordnung.zweck),
      (3, 0, 4, 2),
    );
    expect(b.zuordnung.status, 1);
    expect(b.fehlendePflicht, isEmpty);
    expect(b.fehlendeWahl, isEmpty);
    final mitLeerraum = Importformat.ausJson(
      _gemerkt('$kopf$zeile').replaceFirst('"name":"Betrag"', '"name":" betrag "'),
    )!;
    expect(mitLeerraum.anwenden(umsortiert).zuordnung.betrag, 0);

    // Eine fehlende Wahlspalte bekommt den Vorschlag.
    final andererStatus = Kontoauszug.lesen(
      'Buchungstag;Empfänger;Verwendungszweck;Betrag;Status\n$zeile',
    );
    final c = format.anwenden(andererStatus);
    expect(c.fehlendeWahl, ['Umsatzstatus']);
    expect(c.fehlendePflicht, isEmpty);
    expect(c.zuordnung.status, andererStatus.vorschlag.status);
    expect(c.zuordnung.status, 4);

    // Eine fehlende Pflichtspalte.
    final ohneBuchungstag = Kontoauszug.lesen(
      'Datum;Empfänger;Verwendungszweck;Betrag;Umsatzstatus\n$zeile',
    );
    expect(format.anwenden(ohneBuchungstag).fehlendePflicht, ['Buchungstag']);

    // Eine gemerkte null bleibt null und fehlt nie.
    final ohneEmpfaenger = Kontoauszug.lesen('$kopf$zeile');
    final formatOhne = Importformat.aus(
      ohneEmpfaenger.vorschlag.mit(empfaenger: -1),
      ohneEmpfaenger,
    );
    final d = formatOhne.anwenden(ohneEmpfaenger);
    expect(d.zuordnung.empfaenger, isNull);
    expect(d.fehlendeWahl, isEmpty);

    // Ohne Kopfzeile zählt die Stelle, aber nur bei gleich vielen Spalten.
    final ohneKopf = Importformat.ausJson(_gemerkt(_ohneKopf))!;
    final gleichViele = Kontoauszug.lesen('03.12.2026;Tankstelle;DE66;-58,20\n');
    final e = ohneKopf.anwenden(gleichViele);
    expect(e.fehlendePflicht, isEmpty);
    expect((e.zuordnung.datum, e.zuordnung.betrag, e.zuordnung.zweck), (0, 3, 1));
    final mehr = Kontoauszug.lesen('03.12.2026;Tankstelle;DE66;Karte;-58,20\n');
    expect(ohneKopf.anwenden(mehr).fehlendePflicht, ['Spalte 1', 'Spalte 4']);

    // Nur eines von beiden mit Kopfzeile: jede gemerkte Spalte fehlt.
    expect(ohneKopf.anwenden(gleich).fehlendePflicht, ['Spalte 1', 'Spalte 4']);
    final f = format.anwenden(gleichViele);
    expect(f.fehlendePflicht, ['Buchungstag', 'Betrag']);
    expect(f.fehlendeWahl, ['Empfänger', 'Verwendungszweck', 'Umsatzstatus']);
  });

  test('die Formatwahl beim Wählen des Kontos', () {
    const kopf = 'Buchungstag;Valuta;Empfänger;Verwendungszweck;Betrag;Umsatzstatus\n';
    const zeilen = '01.12.2026;01.12.2026;Muster GmbH;Gehalt;3.250,00;Gebucht\n'
        '02.12.2026;02.12.2026;REWE;Einkauf;-84,37;Gebucht\n';
    final auszug = Kontoauszug.lesen('$kopf$zeilen');

    for (final nichts in [null, '', '{kaputt']) {
      final w = formatWaehlen(auszug, nichts);
      expect(w.stufe, Formatstufe.keins);
      expect(w.zuordnung, auszug.vorschlag);
      expect(w.fehlendeWahl, isEmpty);
      expect(w.fehlendePflicht, isEmpty);
      expect(w.umkehrenGemerkt, isFalse);
    }

    // Gemerkt, nur die Status-Spalte fehlt.
    final gemerkt = Importformat.aus(auszug.vorschlag.mit(umkehren: true), auszug).zuJson();
    final ohneStatus = Kontoauszug.lesen(
      '${kopf.replaceFirst(';Umsatzstatus', ';Notiz')}$zeilen',
    );
    final a = formatWaehlen(ohneStatus, gemerkt);
    expect(a.stufe, Formatstufe.gemerkt);
    expect(a.fehlendeWahl, ['Umsatzstatus']);
    expect(a.fehlendePflicht, isEmpty);
    expect(a.zuordnung.umkehren, isTrue);
    expect(a.umkehrenGemerkt, isTrue);

    // Eine bzw. zwei Pflichtspalten fehlen: neu vorgeschlagen.
    final ohneTag = Kontoauszug.lesen('${kopf.replaceFirst('Buchungstag', 'Datum')}$zeilen');
    final b = formatWaehlen(ohneTag, gemerkt);
    expect(b.stufe, Formatstufe.neuVorgeschlagen);
    expect(b.fehlendePflicht, ['Buchungstag']);
    expect(b.fehlendeWahl, isEmpty);
    expect(b.zuordnung, ohneTag.vorschlag.mit(umkehren: true));
    expect(b.umkehrenGemerkt, isTrue);
    final ohneBeide = Kontoauszug.lesen(
      '${kopf.replaceFirst('Buchungstag', 'Datum').replaceFirst('Betrag', 'Umsatz')}$zeilen',
    );
    expect(formatWaehlen(ohneBeide, gemerkt).fehlendePflicht, ['Buchungstag', 'Betrag']);

    // Gleiche Namen, aber mit der gemerkten Zuordnung wären weniger Umsätze lesbar.
    final nachValuta = Importformat.aus(auszug.vorschlag.mit(datum: 1), auszug).zuJson();
    final valutaLeer = Kontoauszug.lesen(
      '$kopf'
      '01.12.2026;;Muster GmbH;Gehalt;3.250,00;Gebucht\n'
      '02.12.2026;02.12.2026;REWE;Einkauf;-84,37;Gebucht\n',
    );
    final c = formatWaehlen(valutaLeer, nachValuta);
    expect(c.stufe, Formatstufe.neuVorgeschlagen);
    expect(c.fehlendePflicht, isEmpty);
    expect(c.zuordnung, valutaLeer.vorschlag);
    expect(c.umkehrenGemerkt, isFalse);

    // Eine gemerkte Status-Spalte mit eigenem Namen: vorgemerkte zählen mit.
    const eigenerStatus = 'Buchungstag;Verwendungszweck;Betrag;Zustand\n'
        '01.12.2026;Gehalt;3.250,00;gebucht\n'
        '02.12.2026;Einkauf;-84,37;vorgemerkt\n'
        '03.12.2026;Tankstelle;-58,20;vorgemerkt\n'
        '04.12.2026;Kiosk;-3,20;vorgemerkt\n';
    final mitZustand = Kontoauszug.lesen(eigenerStatus);
    expect(mitZustand.vorschlag.status, isNull);
    final zustand = Importformat.aus(mitZustand.vorschlag.mit(status: 3), mitZustand).zuJson();
    final d = formatWaehlen(mitZustand, zustand);
    expect(d.stufe, Formatstufe.gemerkt);
    expect(d.zuordnung.status, 3);
    expect(mitZustand.umsaetze(d.zuordnung).vorgemerkt, 3);
  });

  test('zwei Zuordnungen sind gleich, wenn alle Werte gleich sind', () {
    const basis = Spaltenzuordnung(
      datum: 0,
      betrag: 1,
      empfaenger: 2,
      zweck: 3,
      soll: 4,
      haben: 5,
      status: 6,
    );
    const gleich = Spaltenzuordnung(
      datum: 0,
      betrag: 1,
      empfaenger: 2,
      zweck: 3,
      soll: 4,
      haben: 5,
      status: 6,
    );
    expect(basis, gleich);
    expect(basis.hashCode, gleich.hashCode);
    for (final anders in [
      basis.mit(datum: 9),
      basis.mit(betrag: 9),
      basis.mit(empfaenger: 9),
      basis.mit(zweck: 9),
      basis.mit(soll: 9),
      basis.mit(haben: 9),
      basis.mit(status: 9),
      basis.mit(umkehren: true),
      basis.mit(zweiSpalten: true),
    ]) {
      expect(anders, isNot(basis));
    }
  });
}
