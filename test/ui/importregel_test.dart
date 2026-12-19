import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/domain/kontoimport/kontoimport.dart';
import 'package:finanzplanung/ui/haushaltsbuch/importregel.dart';
import 'package:flutter_test/flutter_test.dart';

const _einnahmen = ['Gehalt', 'Sonstiges'];
const _ausgaben = ['Lebensmittel', 'Energie', 'Sonstiges'];

const _hb = Importziel.haushaltsbuch;
const _z = Importziel.zahlungen;

StichwortZeile _stichwort(
  Importziel ziel,
  String kategorie, {
  String stichwort = 'Muster',
  String? zahlungsart,
  String? zuordnung,
}) =>
    StichwortZeile(
      id: 1,
      position: 1,
      stichwort: stichwort,
      kategorie: kategorie,
      ziel: ziel.bezeichnung,
      zahlungsart: zahlungsart,
      zuordnung: zuordnung,
    );

Umsatz _umsatz(
  double betrag, {
  String vonHand = '',
  Importziel? zielVonHand,
  String text = 'Muster GmbH',
  DateTime? tag,
}) =>
    Umsatz(
      buchungstag: tag ?? DateTime.utc(2026, 12, 9),
      text: text,
      betrag: betrag,
      kategorieManuell: vonHand,
      zielManuell: zielVonHand,
    );

/// Eine Abbuchung und ein Eingang derselben Höhe.
const _ab = -20.0;
const _ein = 20.0;

void main() {
  group('Kategorie, Ziel, Typ und Status', () {
    Importregel regel(
      double betrag, {
      String vonHand = '',
      Importziel? zielVonHand,
      StichwortZeile? stichwort,
      bool bereitsErfasst = false,
      List<String> einnahmen = _einnahmen,
      List<String> ausgaben = _ausgaben,
    }) =>
        importregel(
          umsatz: _umsatz(betrag, vonHand: vonHand, zielVonHand: zielVonHand),
          stichwort: stichwort,
          bereitsErfasst: bereitsErfasst,
          einnahmen: einnahmen,
          ausgaben: ausgaben,
        );

    void pruefe(
      Importregel r, {
      required String? kategorie,
      required Importziel ziel,
      required String? typ,
      Kategoriegrund grund = Kategoriegrund.keiner,
      bool vertragspartner = false,
      required Importstatus status,
    }) {
      expect(r.kategorie, kategorie, reason: 'Kategorie');
      expect(r.ziel, ziel, reason: 'Ziel');
      expect(r.typ, typ, reason: 'Typ');
      expect(r.grund, grund, reason: 'Grund');
      expect(r.vertragspartner, vertragspartner, reason: 'Vertragspartner');
      expect(r.status, status, reason: 'Status');
      expect(r.umbuchung, kategorie == buchungskategorieUmbuchung);
    }

    void umbuchung(Importregel r, {required bool eingang}) => pruefe(
          r,
          kategorie: buchungskategorieUmbuchung,
          ziel: _hb,
          typ: eingang ? buchungstypUmbuchungZugang : buchungstypUmbuchungAbgang,
          status: Importstatus.neuHaushaltsbuch,
        );

    group('„Umbuchung“ geht vor', () {
      for (final ausgaben in [_ausgaben, [..._ausgaben, buchungskategorieUmbuchung]]) {
        final mitListe = ausgaben.contains(buchungskategorieUmbuchung)
            ? ', auch wenn die Ausgaben „Umbuchung“ führen'
            : '';
        test('Abbuchung mit „Umbuchung“ von Hand$mitListe', () {
          umbuchung(
            regel(
              _ab,
              vonHand: buchungskategorieUmbuchung,
              zielVonHand: _z,
              stichwort: _stichwort(_hb, 'Lebensmittel'),
              ausgaben: ausgaben,
            ),
            eingang: false,
          );
        });
        test('Abbuchung mit „Umbuchung“ am Stichwort$mitListe', () {
          umbuchung(
            regel(_ab, stichwort: _stichwort(_z, buchungskategorieUmbuchung), ausgaben: ausgaben),
            eingang: false,
          );
        });
        test('Eingang mit „Umbuchung“ von Hand$mitListe', () {
          umbuchung(
            regel(
              _ein,
              vonHand: buchungskategorieUmbuchung,
              zielVonHand: _z,
              stichwort: _stichwort(_z, 'Energie'),
              ausgaben: ausgaben,
            ),
            eingang: true,
          );
        });
        test('Eingang mit „Umbuchung“ am Stichwort$mitListe', () {
          umbuchung(
            regel(
              _ein,
              zielVonHand: _hb,
              stichwort: _stichwort(_z, buchungskategorieUmbuchung),
              ausgaben: ausgaben,
            ),
            eingang: true,
          );
        });
      }
    });

    group('Abbuchung', () {
      test('ohne Stichwort und ohne Wahl fehlt die Kategorie', () {
        pruefe(regel(_ab),
            kategorie: null, ziel: _hb, typ: null, status: Importstatus.kategorieFehlt);
      });
      test('ohne Stichwort mit Ziel „Haushaltsbuch“ von Hand fehlt die Kategorie', () {
        pruefe(regel(_ab, zielVonHand: _hb),
            kategorie: null, ziel: _hb, typ: null, status: Importstatus.kategorieFehlt);
      });
      test('ohne Stichwort mit Ziel „Zahlungen“ von Hand fehlt die Kategorie', () {
        pruefe(regel(_ab, zielVonHand: _z),
            kategorie: null, ziel: _z, typ: null, status: Importstatus.kategorieFehlt);
      });
      test('Stichwort „Haushaltsbuch“ wird Ausgabe – auch mit „Kreditraten“', () {
        for (final kategorie in ['Lebensmittel', buchungskategorieKreditraten]) {
          pruefe(regel(_ab, stichwort: _stichwort(_hb, kategorie)),
              kategorie: kategorie,
              ziel: _hb,
              typ: buchungstypAusgabe,
              status: Importstatus.neuHaushaltsbuch);
        }
      });
      test('Stichwort „Zahlungen“ wird Zahlung – auch mit „Kreditraten“', () {
        for (final kategorie in ['Energie', buchungskategorieKreditraten]) {
          pruefe(regel(_ab, stichwort: _stichwort(_z, kategorie)),
              kategorie: kategorie, ziel: _z, typ: null, status: Importstatus.neuZahlungen);
        }
      });
      test('Ziel „Haushaltsbuch“ von Hand überstimmt das Stichwort', () {
        for (final ziel in Importziel.values) {
          pruefe(regel(_ab, zielVonHand: _hb, stichwort: _stichwort(ziel, 'Energie')),
              kategorie: 'Energie',
              ziel: _hb,
              typ: buchungstypAusgabe,
              status: Importstatus.neuHaushaltsbuch);
        }
      });
      test('Ziel „Zahlungen“ von Hand überstimmt das Stichwort, auch „Lebensmittel“', () {
        for (final ziel in Importziel.values) {
          pruefe(regel(_ab, zielVonHand: _z, stichwort: _stichwort(ziel, 'Lebensmittel')),
              kategorie: 'Lebensmittel', ziel: _z, typ: null, status: Importstatus.neuZahlungen);
        }
      });
      test('Kategorie von Hand ohne Stichwort wird Ausgabe – auch in keiner Liste', () {
        for (final kategorie in ['Lebensmittel', 'Gehalt', 'Nirgends']) {
          pruefe(regel(_ab, vonHand: kategorie),
              kategorie: kategorie,
              ziel: _hb,
              typ: buchungstypAusgabe,
              status: Importstatus.neuHaushaltsbuch);
        }
      });
      test('„Kreditraten“ von Hand ohne Stichwort geht zu den Zahlungen', () {
        pruefe(regel(_ab, vonHand: buchungskategorieKreditraten),
            kategorie: buchungskategorieKreditraten,
            ziel: _z,
            typ: null,
            status: Importstatus.neuZahlungen);
      });
      test('Kategorie von Hand mit Stichwort „Haushaltsbuch“ wird Ausgabe', () {
        for (final kategorie in ['Lebensmittel', buchungskategorieKreditraten]) {
          pruefe(regel(_ab, vonHand: kategorie, stichwort: _stichwort(_hb, 'Energie')),
              kategorie: kategorie,
              ziel: _hb,
              typ: buchungstypAusgabe,
              status: Importstatus.neuHaushaltsbuch);
        }
      });
      test('Kategorie von Hand mit Stichwort „Zahlungen“ wird Zahlung', () {
        for (final kategorie in ['Lebensmittel', buchungskategorieKreditraten]) {
          pruefe(regel(_ab, vonHand: kategorie, stichwort: _stichwort(_z, 'Energie')),
              kategorie: kategorie, ziel: _z, typ: null, status: Importstatus.neuZahlungen);
        }
      });
      test('Kategorie und Ziel „Haushaltsbuch“ von Hand werden Ausgabe', () {
        for (final kategorie in ['Lebensmittel', buchungskategorieKreditraten]) {
          pruefe(
              regel(_ab,
                  vonHand: kategorie, zielVonHand: _hb, stichwort: _stichwort(_z, 'Energie')),
              kategorie: kategorie,
              ziel: _hb,
              typ: buchungstypAusgabe,
              status: Importstatus.neuHaushaltsbuch);
        }
      });
      test('Kategorie und Ziel „Zahlungen“ von Hand werden Zahlung', () {
        for (final kategorie in ['Lebensmittel', buchungskategorieKreditraten]) {
          pruefe(
              regel(_ab,
                  vonHand: kategorie, zielVonHand: _z, stichwort: _stichwort(_hb, 'Energie')),
              kategorie: kategorie,
              ziel: _z,
              typ: null,
              status: Importstatus.neuZahlungen);
        }
      });
    });

    group('Eingang', () {
      test('ohne Stichwort mit Ziel „Zahlungen“ von Hand fehlt die Kategorie', () {
        pruefe(regel(_ein, zielVonHand: _z),
            kategorie: null, ziel: _z, typ: null, status: Importstatus.kategorieFehlt);
      });
      test('Ziel „Zahlungen“ von Hand nimmt die Stichwort-Kategorie, auch „Kreditraten“', () {
        for (final kategorie in ['Gehalt', buchungskategorieKreditraten]) {
          pruefe(regel(_ein, zielVonHand: _z, stichwort: _stichwort(_hb, kategorie)),
              kategorie: kategorie, ziel: _z, typ: null, status: Importstatus.neuZahlungen);
        }
      });
      test('Kategorie und Ziel „Zahlungen“ von Hand bleiben eine Zahlung', () {
        for (final kategorie in ['Lebensmittel', buchungskategorieKreditraten]) {
          pruefe(
              regel(_ein,
                  vonHand: kategorie, zielVonHand: _z, stichwort: _stichwort(_hb, 'Gehalt')),
              kategorie: kategorie,
              ziel: _z,
              typ: null,
              status: Importstatus.neuZahlungen);
        }
      });
      test('„Kreditraten“ von Hand ohne Ziel „Zahlungen“ gibt keine Kategorie', () {
        for (final ziel in [null, _hb]) {
          pruefe(
              regel(_ein,
                  vonHand: buchungskategorieKreditraten,
                  zielVonHand: ziel,
                  stichwort: _stichwort(_z, 'Energie')),
              kategorie: null,
              ziel: _hb,
              typ: null,
              grund: Kategoriegrund.kreditratenHandwahl,
              status: Importstatus.kategorieFehlt);
        }
      });
      test('Kategorie der Einnahmen von Hand wird Einnahme, auch mit Stichwort „Zahlungen“', () {
        pruefe(regel(_ein, vonHand: 'Gehalt', stichwort: _stichwort(_z, 'Energie')),
            kategorie: 'Gehalt',
            ziel: _hb,
            typ: buchungstypEinnahme,
            status: Importstatus.neuHaushaltsbuch);
      });
      test('Kategorie nur der Ausgaben von Hand wird Erstattung', () {
        for (final ziel in [null, _hb]) {
          pruefe(
              regel(_ein,
                  vonHand: 'Lebensmittel', zielVonHand: ziel, stichwort: _stichwort(_z, 'Energie')),
              kategorie: 'Lebensmittel',
              ziel: _hb,
              typ: buchungstypErstattung,
              status: Importstatus.neuHaushaltsbuch);
        }
      });
      test('Kategorie von Hand in keiner Liste wird Einnahme', () {
        pruefe(regel(_ein, vonHand: 'Nirgends', stichwort: _stichwort(_z, 'Energie')),
            kategorie: 'Nirgends',
            ziel: _hb,
            typ: buchungstypEinnahme,
            status: Importstatus.neuHaushaltsbuch);
      });
      test('ohne Stichwort und ohne Wahl fehlt die Kategorie', () {
        for (final ziel in [null, _hb]) {
          pruefe(regel(_ein, zielVonHand: ziel),
              kategorie: null, ziel: _hb, typ: null, status: Importstatus.kategorieFehlt);
        }
      });
      test('Stichwort mit „Kreditraten“ gibt keine Kategorie – bei jedem Ziel des Stichworts',
          () {
        for (final ziel in Importziel.values) {
          for (final vonHand in [null, _hb]) {
            pruefe(
                regel(_ein,
                    zielVonHand: vonHand,
                    stichwort: _stichwort(ziel, buchungskategorieKreditraten)),
                kategorie: null,
                ziel: _hb,
                typ: null,
                grund: Kategoriegrund.kreditratenStichwort,
                status: Importstatus.kategorieFehlt);
          }
        }
      });
      test('Stichwort „Zahlungen“ wird Einnahme unter „Sonstiges“', () {
        pruefe(regel(_ein, stichwort: _stichwort(_z, 'Energie')),
            kategorie: kategorieSonstiges,
            ziel: _hb,
            typ: buchungstypEinnahme,
            vertragspartner: true,
            status: Importstatus.neuHaushaltsbuch);
      });
      test('Stichwort „Zahlungen“ mit Ziel „Haushaltsbuch“ von Hand wird ebenso „Sonstiges“', () {
        pruefe(regel(_ein, zielVonHand: _hb, stichwort: _stichwort(_z, 'Energie')),
            kategorie: kategorieSonstiges,
            ziel: _hb,
            typ: buchungstypEinnahme,
            vertragspartner: true,
            status: Importstatus.neuHaushaltsbuch);
      });
      test('Stichwort „Zahlungen“ ohne „Sonstiges“ in den Einnahmen gibt keine Kategorie', () {
        pruefe(
            regel(_ein, stichwort: _stichwort(_z, 'Energie'), einnahmen: const ['Gehalt']),
            kategorie: null,
            ziel: _hb,
            typ: null,
            grund: Kategoriegrund.sonstigesFehlt,
            status: Importstatus.kategorieFehlt);
      });
      test('Stichwort „Haushaltsbuch“ mit einer Kategorie der Einnahmen wird Einnahme', () {
        pruefe(regel(_ein, stichwort: _stichwort(_hb, 'Gehalt')),
            kategorie: 'Gehalt',
            ziel: _hb,
            typ: buchungstypEinnahme,
            status: Importstatus.neuHaushaltsbuch);
      });
      test('Stichwort „Haushaltsbuch“ mit einer Kategorie nur der Ausgaben wird Erstattung', () {
        pruefe(regel(_ein, stichwort: _stichwort(_hb, 'Lebensmittel')),
            kategorie: 'Lebensmittel',
            ziel: _hb,
            typ: buchungstypErstattung,
            status: Importstatus.neuHaushaltsbuch);
      });
      test('Stichwort „Haushaltsbuch“ mit einer Kategorie in keiner Liste wird Einnahme', () {
        pruefe(regel(_ein, stichwort: _stichwort(_hb, 'Nirgends')),
            kategorie: 'Nirgends',
            ziel: _hb,
            typ: buchungstypEinnahme,
            status: Importstatus.neuHaushaltsbuch);
      });
      test('eine Kategorie, die beide Listen führen, wird Einnahme', () {
        pruefe(regel(_ein, stichwort: _stichwort(_hb, 'Sonstiges')),
            kategorie: 'Sonstiges',
            ziel: _hb,
            typ: buchungstypEinnahme,
            status: Importstatus.neuHaushaltsbuch);
      });
    });

    group('bereits erfasst', () {
      test('mit Kategorie: Typ gesetzt, Status „bereits erfasst“', () {
        pruefe(
            regel(_ein, stichwort: _stichwort(_hb, 'Lebensmittel'), bereitsErfasst: true),
            kategorie: 'Lebensmittel',
            ziel: _hb,
            typ: buchungstypErstattung,
            status: Importstatus.bereitsErfasst);
      });
      test('ohne Kategorie: kein Typ, Status „bereits erfasst“', () {
        pruefe(
            regel(_ein,
                stichwort: _stichwort(_hb, buchungskategorieKreditraten), bereitsErfasst: true),
            kategorie: null,
            ziel: _hb,
            typ: null,
            grund: Kategoriegrund.kreditratenStichwort,
            status: Importstatus.bereitsErfasst);
      });
    });
  });

  group('passendesStichwort', () {
    final liste = [
      _stichwort(_hb, 'Lebensmittel', stichwort: 'REWE'),
      _stichwort(_z, 'Energie', stichwort: 'Stadt*werke'),
      _stichwort(_hb, 'Gehalt', stichwort: 'Gehalt'),
      _stichwort(_hb, 'Freizeit & Urlaub', stichwort: 'Ab?chlag'),
    ];

    test('das erste passende in der Reihenfolge der Liste zählt', () {
      expect(passendesStichwort('Stadtwerke Gehalt', liste)?.stichwort, 'Stadt*werke');
      expect(passendesStichwort('Gehalt Stadtwerke', liste)?.stichwort, 'Stadt*werke');
      expect(passendesStichwort('LOHN/GEHALT Dezember', liste)?.stichwort, 'Gehalt');
      expect(passendesStichwort('Tankstelle', liste), isNull);
    });

    test('„*“ und „?“ gelten als Platzhalter', () {
      expect(passendesStichwort('Stadt Musterwerke', liste)?.stichwort, 'Stadt*werke');
      expect(passendesStichwort('Abschlag Wasser', liste)?.stichwort, 'Ab?chlag');
      expect(passendesStichwort('Abchlag', liste), isNull);
    });

    test('ein leeres Stichwort passt nie', () {
      expect(passendesStichwort('REWE', [_stichwort(_hb, 'Lebensmittel', stichwort: '')]), isNull);
    });

    StichwortZeile nurText(String stichwort) => StichwortZeile(
          id: 2,
          position: 2,
          stichwort: stichwort,
          kategorie: 'Sonstiges',
          ziel: _hb.bezeichnung,
          nurText: true,
        );

    test('ein Stichwort für genau einen Banktext passt bis auf wechselnde Angaben', () {
      final liste = [nurText('Dauerauftrag Sparplan 4')];
      expect(passendesStichwort('Dauerauftrag Sparplan 11', liste)?.stichwort,
          'Dauerauftrag Sparplan 4');
    });

    test('ein Stichwort für genau einen Banktext passt nicht auf längere Texte', () {
      final liste = [nurText('Dauerauftrag Sparplan 4')];
      expect(passendesStichwort('Dauerauftrag Sparplan Bonus', liste), isNull);
    });

    test('„*“ ist bei einem Stichwort für genau einen Banktext kein Platzhalter', () {
      expect(passendesStichwort('x', [nurText('*')]), isNull);
    });
  });

  group('zahlungszuordnung', () {
    final tag = DateTime.utc(2026, 12, 9);
    const strom = Zahlungsziel(name: 'Strom', anbieter: 'Stadtwerke Musterstadt', kredit: false);
    final alt = Zahlungsziel(
      name: 'Alt',
      anbieter: 'Altwerke',
      kredit: false,
      endetAm: DateTime.utc(2026, 10, 31),
    );
    const auto = Zahlungsziel(name: 'Autokredit', anbieter: 'Musterbank', kredit: true);
    final ziele = [strom, alt, auto];
    const mitVorschlag = 'Stadtwerke Musterstadt Abschlag';
    const ohneVorschlag = 'Lastschrift Abschlag';

    Zuordnungsergebnis zuordnung({
      double betrag = _ab,
      String text = ohneVorschlag,
      StichwortZeile? stichwort,
      Importziel ziel = _z,
      String handwahlZahlungsart = '',
      String handwahlName = '',
      List<Zahlungsziel>? liste,
      DateTime? buchungstag,
    }) =>
        zahlungszuordnung(
          umsatz: _umsatz(betrag, text: text, tag: buchungstag ?? tag),
          stichwort: stichwort,
          ziel: ziel,
          handwahlZahlungsart: handwahlZahlungsart,
          handwahlName: handwahlName,
          ziele: liste ?? ziele,
        );

    StichwortZeile gemerkt(String? zahlungsart, String? name) =>
        _stichwort(_z, 'Energie', zahlungsart: zahlungsart, zuordnung: name);

    test('eine gültige Handwahl geht vor Stichwort und Vorschlag', () {
      final e = zuordnung(
        text: mitVorschlag,
        stichwort: gemerkt(zahlungsartKreditrate, 'Autokredit'),
        handwahlZahlungsart: zahlungsartSondertilgung,
        handwahlName: 'Autokredit',
      );
      expect(e.zuordnung, (zahlungsart: zahlungsartSondertilgung, name: 'Autokredit'));
      expect(e.herkunft, Zuordnungsherkunft.handwahl);
      expect(e.mangel, isNull);
    });

    test('ohne Handwahl gilt der gemerkte Vertrag vor dem Vorschlag', () {
      final e = zuordnung(
        text: 'Musterbank Abschlag',
        stichwort: gemerkt(zahlungsartVertrag, 'Strom'),
      );
      expect(e.zuordnung, (zahlungsart: zahlungsartVertrag, name: 'Strom'));
      expect(e.herkunft, Zuordnungsherkunft.stichwort);
      expect(e.mangel, isNull);
    });

    test('ohne Handwahl und ohne Gemerktes gilt der Vorschlag', () {
      final e = zuordnung(text: mitVorschlag, stichwort: gemerkt(null, null));
      expect(e.zuordnung, (zahlungsart: zahlungsartVertrag, name: 'Strom'));
      expect(e.herkunft, Zuordnungsherkunft.vorschlag);
      expect(e.mangel, isNull);
    });

    test('ohne alles bleibt die Zuordnung offen', () {
      final e = zuordnung(stichwort: gemerkt(zahlungsartVertrag, ''));
      expect(e, (zuordnung: null, herkunft: null, mangel: null));
    });

    test('ein beendeter gemerkter Vertrag: Vorschlag mit Mangel „beendet“', () {
      final e = zuordnung(text: mitVorschlag, stichwort: gemerkt(zahlungsartVertrag, 'Alt'));
      expect(e.zuordnung, (zahlungsart: zahlungsartVertrag, name: 'Strom'));
      expect(e.herkunft, Zuordnungsherkunft.vorschlag);
      expect(e.mangel, Stichwortmangel.beendet);
    });

    test('ein beendeter gemerkter Vertrag ohne Vorschlag: offen mit Mangel „beendet“', () {
      final e = zuordnung(stichwort: gemerkt(zahlungsartVertrag, 'Alt'));
      expect(e, (zuordnung: null, herkunft: null, mangel: Stichwortmangel.beendet));
    });

    test('ein gemerkter Vertrag, den es nicht gibt: Vorschlag mit Mangel „fehlt“', () {
      final e =
          zuordnung(text: mitVorschlag, stichwort: gemerkt(zahlungsartVertrag, 'Gibtsnicht'));
      expect(e.zuordnung, (zahlungsart: zahlungsartVertrag, name: 'Strom'));
      expect(e.herkunft, Zuordnungsherkunft.vorschlag);
      expect(e.mangel, Stichwortmangel.fehlt);
    });

    test('ein gemerkter Vertrag, den es nicht gibt, ohne Vorschlag: offen mit „fehlt“', () {
      final e = zuordnung(stichwort: gemerkt(zahlungsartVertrag, 'Gibtsnicht'));
      expect(e, (zuordnung: null, herkunft: null, mangel: Stichwortmangel.fehlt));
    });

    test('eine Handwahl auf einen umbenannten Vertrag fällt auf das Stichwort zurück', () {
      final e = zuordnung(
        text: mitVorschlag,
        stichwort: gemerkt(zahlungsartKreditrate, 'Autokredit'),
        handwahlZahlungsart: zahlungsartVertrag,
        handwahlName: 'Strom bisher',
      );
      expect(e.zuordnung, (zahlungsart: zahlungsartKreditrate, name: 'Autokredit'));
      expect(e.herkunft, Zuordnungsherkunft.stichwort);
    });

    test('eine Handwahl mit der falschen Art gilt nicht', () {
      final e = zuordnung(handwahlZahlungsart: zahlungsartKreditrate, handwahlName: 'Strom');
      expect(e.zuordnung, isNull);
    });

    test('ein Vertrag, der am Buchungstag endet, gilt noch; endet er am Vortag, nicht', () {
      Zahlungsziel endet(DateTime ende) =>
          Zahlungsziel(name: 'Strom', anbieter: 'Stadtwerke', kredit: false, endetAm: ende);
      final amTag = zuordnung(
        stichwort: gemerkt(zahlungsartVertrag, 'Strom'),
        liste: [endet(tag)],
      );
      expect(amTag.zuordnung, (zahlungsart: zahlungsartVertrag, name: 'Strom'));
      expect(amTag.herkunft, Zuordnungsherkunft.stichwort);

      final amVortag = zuordnung(
        stichwort: gemerkt(zahlungsartVertrag, 'Strom'),
        liste: [endet(DateTime.utc(2026, 12, 8))],
      );
      expect(amVortag, (zuordnung: null, herkunft: null, mangel: Stichwortmangel.beendet));
    });

    test('ohne gültige Art zeigt die gemerkte Zuordnung ins Leere', () {
      for (final art in [null, '', zahlungsartSondertilgung]) {
        final e = zuordnung(stichwort: gemerkt(art, 'Strom'));
        expect(e, (zuordnung: null, herkunft: null, mangel: Stichwortmangel.fehlt),
            reason: 'Art $art');
      }
    });

    test('Vertrag „X“ und Kredit „X“ werden nach der Art unterschieden', () {
      const vertragX = Zahlungsziel(name: 'X', kredit: false);
      const kreditX = Zahlungsziel(name: 'X', kredit: true);
      expect(
        zuordnung(stichwort: gemerkt(zahlungsartKreditrate, 'X'), liste: [vertragX, kreditX])
            .zuordnung,
        (zahlungsart: zahlungsartKreditrate, name: 'X'),
      );
      expect(
        zuordnung(stichwort: gemerkt(zahlungsartVertrag, 'X'), liste: [vertragX, kreditX])
            .zuordnung,
        (zahlungsart: zahlungsartVertrag, name: 'X'),
      );
      expect(
        zuordnung(stichwort: gemerkt(zahlungsartKreditrate, 'X'), liste: [vertragX]),
        (zuordnung: null, herkunft: null, mangel: Stichwortmangel.fehlt),
      );
      expect(
        zuordnung(stichwort: gemerkt(zahlungsartVertrag, 'X'), liste: [kreditX]),
        (zuordnung: null, herkunft: null, mangel: Stichwortmangel.fehlt),
      );
    });

    test('eine Kreditrate auf einen beendeten Vertrag gleichen Namens fehlt, statt beendet', () {
      final e = zuordnung(stichwort: gemerkt(zahlungsartKreditrate, 'Alt'));
      expect(e, (zuordnung: null, herkunft: null, mangel: Stichwortmangel.fehlt));
    });

    test('ein Eingang mit Ziel „Zahlungen“ liest das Stichwort nie', () {
      final ohne = zuordnung(betrag: _ein, stichwort: gemerkt(zahlungsartVertrag, 'Strom'));
      expect(ohne, (zuordnung: null, herkunft: null, mangel: null));
      final leer = zuordnung(betrag: _ein, stichwort: gemerkt(zahlungsartVertrag, 'Gibtsnicht'));
      expect(leer, (zuordnung: null, herkunft: null, mangel: null));
      final vorschlag = zuordnung(
        betrag: _ein,
        text: mitVorschlag,
        stichwort: gemerkt(zahlungsartKreditrate, 'Autokredit'),
      );
      expect(vorschlag.zuordnung, (zahlungsart: zahlungsartVertrag, name: 'Strom'));
      expect(vorschlag.herkunft, Zuordnungsherkunft.vorschlag);
      expect(vorschlag.mangel, isNull);
    });

    test('beim Ziel „Haushaltsbuch“ ist alles leer', () {
      final e = zuordnung(
        ziel: _hb,
        text: mitVorschlag,
        stichwort: gemerkt(zahlungsartVertrag, 'Gibtsnicht'),
        handwahlZahlungsart: zahlungsartVertrag,
        handwahlName: 'Strom',
      );
      expect(e, (zuordnung: null, herkunft: null, mangel: null));
    });
  });

  group('vorschausatz', () {
    final umsatz = _umsatz(-20, tag: DateTime.utc(2026, 11, 9));

    Importregel regel({
      String? kategorie = 'Lebensmittel',
      Importziel ziel = _hb,
      String? typ,
      bool vertragspartner = false,
    }) =>
        Importregel(
          kategorie: kategorie,
          ziel: ziel,
          typ: typ,
          grund: Kategoriegrund.keiner,
          vertragspartner: vertragspartner,
          status: Importstatus.neuHaushaltsbuch,
        );

    Importregel erfasst(Importregel r) => Importregel(
          kategorie: r.kategorie,
          ziel: r.ziel,
          typ: r.typ,
          grund: r.grund,
          vertragspartner: r.vertragspartner,
          status: Importstatus.bereitsErfasst,
        );

    final faelle = <(String, Importregel, ({String zahlungsart, String name})?, String, String)>[
      (
        'ohne Kategorie',
        regel(kategorie: null),
        null,
        'Zum Übernehmen fehlt noch die Kategorie.',
        'Zum Übernehmen fehlt noch die Kategorie.',
      ),
      (
        'Zahlungen ohne Zuordnung',
        regel(kategorie: 'Energie', ziel: _z),
        null,
        'Zum Übernehmen fehlt noch der Vertrag oder Kredit.',
        'Zum Übernehmen fehlt noch der Vertrag oder Kredit.',
      ),
      (
        'Ausgabe',
        regel(typ: buchungstypAusgabe),
        null,
        'Wird als Ausgabe unter „Lebensmittel“ ins Haushaltsbuch übernommen.',
        'Mit „Trotzdem übernehmen“ wird sie als Ausgabe unter „Lebensmittel“ ins Haushaltsbuch '
            'gebucht.',
      ),
      (
        'Einnahme',
        regel(kategorie: 'Gehalt', typ: buchungstypEinnahme),
        null,
        'Wird als Einnahme unter „Gehalt“ ins Haushaltsbuch übernommen.',
        'Mit „Trotzdem übernehmen“ wird sie als Einnahme unter „Gehalt“ ins Haushaltsbuch '
            'gebucht.',
      ),
      (
        'Einnahme vom Vertragspartner',
        regel(kategorie: 'Sonstiges', typ: buchungstypEinnahme, vertragspartner: true),
        null,
        'Wird als Einnahme unter „Sonstiges“ ins Haushaltsbuch übernommen – ein Guthaben vom '
            'Vertragspartner zählt als Einnahme.',
        'Mit „Trotzdem übernehmen“ wird sie als Einnahme unter „Sonstiges“ ins Haushaltsbuch '
            'gebucht – ein Guthaben vom Vertragspartner zählt als Einnahme.',
      ),
      (
        'Erstattung',
        regel(typ: buchungstypErstattung),
        null,
        'Wird als Erstattung unter „Lebensmittel“ ins Haushaltsbuch übernommen und mindert die '
            'Ausgaben dieser Kategorie im November 2026.',
        'Mit „Trotzdem übernehmen“ wird sie als Erstattung unter „Lebensmittel“ ins Haushaltsbuch '
            'gebucht und mindert die Ausgaben dieser Kategorie im November 2026.',
      ),
      (
        'Umbuchung (Abgang)',
        regel(kategorie: buchungskategorieUmbuchung, typ: buchungstypUmbuchungAbgang),
        null,
        'Wird als Umbuchung (Abgang) ins Haushaltsbuch übernommen und zählt weder als Einnahme '
            'noch als Ausgabe.',
        'Mit „Trotzdem übernehmen“ wird sie als Umbuchung (Abgang) ins Haushaltsbuch gebucht und '
            'zählt weder als Einnahme noch als Ausgabe.',
      ),
      (
        'Umbuchung (Zugang)',
        regel(kategorie: buchungskategorieUmbuchung, typ: buchungstypUmbuchungZugang),
        null,
        'Wird als Umbuchung (Zugang) ins Haushaltsbuch übernommen und zählt weder als Einnahme '
            'noch als Ausgabe.',
        'Mit „Trotzdem übernehmen“ wird sie als Umbuchung (Zugang) ins Haushaltsbuch gebucht und '
            'zählt weder als Einnahme noch als Ausgabe.',
      ),
      (
        'Vertrag',
        regel(kategorie: 'Energie', ziel: _z),
        (zahlungsart: zahlungsartVertrag, name: 'Strom'),
        'Wird als Zahlung auf den Vertrag „Strom“ gebucht.',
        'Mit „Trotzdem übernehmen“ wird sie als Zahlung auf den Vertrag „Strom“ gebucht.',
      ),
      (
        'Kreditrate',
        regel(kategorie: buchungskategorieKreditraten, ziel: _z),
        (zahlungsart: zahlungsartKreditrate, name: 'Autokredit'),
        'Wird als Kreditrate auf den Kredit „Autokredit“ gebucht.',
        'Mit „Trotzdem übernehmen“ wird sie als Kreditrate auf den Kredit „Autokredit“ gebucht.',
      ),
      (
        'Sondertilgung',
        regel(kategorie: buchungskategorieKreditraten, ziel: _z),
        (zahlungsart: zahlungsartSondertilgung, name: 'Autokredit'),
        'Wird als Sondertilgung auf den Kredit „Autokredit“ gebucht.',
        'Mit „Trotzdem übernehmen“ wird sie als Sondertilgung auf den Kredit „Autokredit“ '
            'gebucht.',
      ),
    ];

    for (final (name, r, zuordnung, neu, bereits) in faelle) {
      test('$name: neu', () {
        expect(vorschausatz(regel: r, umsatz: umsatz, zuordnung: zuordnung), neu);
      });
      test('$name: bereits erfasst', () {
        expect(vorschausatz(regel: erfasst(r), umsatz: umsatz, zuordnung: zuordnung), bereits);
      });
    }
  });
}
