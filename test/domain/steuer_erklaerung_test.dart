// Form, Kennung, Stand und erwartetes Ergebnis der Steuererklärungen.
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/domain/steuer/steuerschaetzung.dart';
import 'package:flutter_test/flutter_test.dart';

const _p1 = Belegperson.person1;
const _p2 = Belegperson.person2;
const _gemeinsam = Belegperson.gemeinsam;

void main() {
  group('Form des Jahres', () {
    Formergebnis form({
      String? festgehalten,
      bool zusammen = false,
      String haushaltsform = '',
      bool person2 = true,
    }) =>
        steuerformFuer(
          festgehalten: festgehalten,
          zusammenveranlagung: zusammen,
          haushaltsform: haushaltsform,
          person2Benutzt: person2,
        );

    test('die festgehaltene Form geht den Einstellungen vor', () {
      for (final f in Steuerform.values) {
        expect(
          form(festgehalten: f.text, zusammen: true, haushaltsform: 'einzeln'),
          (form: f, angenommen: false),
        );
      }
      // Ein unbekannter Text zählt, als wäre nichts festgehalten.
      expect(
        form(festgehalten: 'getrennt', haushaltsform: 'einzeln'),
        (form: Steuerform.einzeln, angenommen: false),
      );
      expect(
        form(festgehalten: '', zusammen: true),
        (form: Steuerform.zusammen, angenommen: false),
      );
    });

    test('dann die Einstellungen: zusammen vor der Haushaltsform', () {
      expect(
        form(zusammen: true, haushaltsform: 'allein', person2: false),
        (form: Steuerform.zusammen, angenommen: false),
      );
      for (final f in [Steuerform.einzeln, Steuerform.unverheiratet, Steuerform.allein]) {
        expect(form(haushaltsform: f.text), (form: f, angenommen: false));
      }
    });

    test('sonst eine Annahme danach, ob es Person 2 gibt', () {
      for (final leer in ['', 'zusammen', 'irgendwas']) {
        expect(
          form(haushaltsform: leer),
          (form: Steuerform.unverheiratet, angenommen: true),
          reason: leer,
        );
        expect(
          form(haushaltsform: leer, person2: false),
          (form: Steuerform.allein, angenommen: true),
          reason: leer,
        );
      }
    });

    test('Person 2 gibt es mit Name, Geburtsdatum oder irgendeiner Angabe', () {
      bool benutzt({String name = 'Person 2', DateTime? geburtsdatum, bool angabe = false}) =>
          person2Benutzt(name: name, geburtsdatum: geburtsdatum, hatIrgendeineAngabe: angabe);
      expect(benutzt(), isFalse);
      expect(benutzt(name: '  Person 2 '), isFalse);
      expect(benutzt(name: 'Petra'), isTrue);
      expect(benutzt(name: 'person 2'), isTrue);
      expect(benutzt(geburtsdatum: DateTime.utc(1970, 5, 1)), isTrue);
      expect(benutzt(angabe: true), isTrue);
    });

    test('irgendeine Angabe: auch 0 € Kapital oder ein Beleg ohne Wirkung', () {
      bool angabe(Personenangaben a, {bool hatBeleg = false}) =>
          a.hatIrgendeineAngabe(2026, hatBeleg: hatBeleg);
      expect(angabe(const Personenangaben()), isFalse);
      expect(angabe(const Personenangaben(lohnersatz: 0)), isFalse);
      expect(angabe(const Personenangaben(arbeitstage: 200)), isFalse);
      expect(angabe(const Personenangaben(bruttolohn: 0.01)), isTrue);
      expect(angabe(const Personenangaben(lohnersatz: 0.01)), isTrue);
      expect(angabe(const Personenangaben(kapitalertraege: 0)), isTrue);
      expect(angabe(const Personenangaben(kapitalertragsteuer: 0)), isTrue);
      expect(angabe(const Personenangaben(), hatBeleg: true), isTrue);

      // Eine Rente zählt nur in den Jahren, in denen sie fließt.
      final rente = Personenangaben(
        rentenbeginn: DateTime.utc(2026, 12, 1),
        privateRente: 50,
      );
      expect(rente.rentenImJahr(2026), 50);
      expect(rente.rentenImJahr(2027), 600);
      expect(rente.hatIrgendeineAngabe(2026, hatBeleg: false), isTrue);
      expect(rente.hatIrgendeineAngabe(2025, hatBeleg: false), isFalse);
    });

    test('Lohn im Folgejahr ändert die Annahme für dieses Jahr nicht', () {
      const lohn = {2027: 32000.0};
      Steuerform annahme(int jahr) => form(
            person2: person2Benutzt(
              name: 'Person 2',
              geburtsdatum: null,
              hatIrgendeineAngabe: Personenangaben(bruttolohn: lohn[jahr] ?? 0)
                  .hatIrgendeineAngabe(jahr, hatBeleg: false),
            ),
          ).form;
      expect(annahme(2026), Steuerform.allein);
      expect(annahme(2027), Steuerform.unverheiratet);
    });
  });

  test('Erklärungen und rechnende Personen je Form', () {
    expect(Steuerform.zusammen.erklaerungspersonen, [_gemeinsam]);
    expect(Steuerform.allein.erklaerungspersonen, [_gemeinsam]);
    expect(Steuerform.zusammen.rechnendeFuer(_gemeinsam), [_p1, _p2]);
    expect(Steuerform.allein.rechnendeFuer(_gemeinsam), [_p1]);
    // Eine Erklärung, die es bei dieser Form nicht gibt, rechnet niemand.
    expect(Steuerform.zusammen.rechnendeFuer(_p1), isEmpty);
    expect(Steuerform.allein.rechnendeFuer(_p2), isEmpty);
    for (final form in [Steuerform.einzeln, Steuerform.unverheiratet]) {
      expect(form.erklaerungspersonen, [_p1, _p2]);
      expect(form.rechnendeFuer(_p1), [_p1]);
      expect(form.rechnendeFuer(_p2), [_p2]);
      expect(form.rechnendeFuer(_gemeinsam), isEmpty);
    }
    expect([for (final f in Steuerform.values) f.zweiErklaerungen], [false, true, true, false]);
    expect([for (final f in Steuerform.values) f.koepfe], [2, 1, 1, 1]);
    expect(
      [for (final f in Steuerform.values) f.text],
      ['zusammen', 'einzeln', 'unverheiratet', 'allein'],
    );
    expect(Steuerform.vonText(null), isNull);
    expect(Steuerform.vonText('Zusammen'), isNull);
  });

  group('Kennung und Titel', () {
    test('Kennung hin und zurück', () {
      const kennungen = {
        '2026': (steuerjahr: 2026, person: _gemeinsam),
        '2026/1': (steuerjahr: 2026, person: _p1),
        '2027/2': (steuerjahr: 2027, person: _p2),
      };
      for (final MapEntry(key: kennung, value: schluessel) in kennungen.entries) {
        expect(erklaerungskennung(schluessel), kennung);
        expect(erklaerungAusKennung(kennung), schluessel);
      }
    });

    test('Unlesbares ergibt null', () {
      for (final kennung in ['', '26', '2026/3', '2026/0', '2026/', '2026/12', ' 2026', '20261']) {
        expect(erklaerungAusKennung(kennung), isNull, reason: '„$kennung“');
      }
      expect(erklaerungAusKennung('2026\n'), isNull);
    });

    test('der Name steht nur bei zwei Erklärungen', () {
      List<String> titel(Steuerform form) => [
            for (final person in form.erklaerungspersonen)
              erklaerungstitel(
                (steuerjahr: 2026, person: person),
                name: person == _p2 ? 'Petra' : 'Markus',
              ),
          ];
      expect(titel(Steuerform.zusammen), ['Steuererklärung 2026']);
      expect(titel(Steuerform.allein), ['Steuererklärung 2026']);
      const zwei = ['Steuererklärung 2026 – Markus', 'Steuererklärung 2026 – Petra'];
      expect(titel(Steuerform.einzeln), zwei);
      expect(titel(Steuerform.unverheiratet), zwei);
    });

    test('Person aus einem gespeicherten Text', () {
      expect(personAusText('Person 1'), _p1);
      expect(personAusText('Person 2'), _p2);
      expect(personAusText('Gemeinsam'), _gemeinsam);
      expect(personAusText('Petra'), isNull);
      expect(personAusText(''), isNull);
    });
  });

  group('Stand', () {
    final abgabe = DateTime.utc(2027, 3, 1);
    final keine = DateTime.utc(2027, 4, 2);
    final bescheid = DateTime.utc(2027, 5, 3);
    final haken = DateTime.utc(2027, 2, 4);

    Standergebnis stand(
      Belegperson person, {
      List<Erklaerungsdaten> zeilen = const [],
      Archivsteuer? archiv,
      DateTime? alterHaken,
    }) =>
        standVon(person, zeilenDesJahres: zeilen, archiv: archiv, alterHaken: alterHaken);

    const offen = (stand: Erklaerungsstand.offen, quelle: Standquelle.keine, am: null);
    const archivBescheid = (
      stand: Erklaerungsstand.bescheid,
      quelle: Standquelle.archiv,
      am: null,
    );

    test('eigene Zeile: Bescheid vor „keine Erklärung“ vor Abgabe', () {
      Standergebnis eigen({DateTime? abgegeben, DateTime? ohne, DateTime? vom}) => stand(
            _p1,
            zeilen: [
              Erklaerungsdaten(
                person: _p1,
                abgegebenAm: abgegeben,
                keineErklaerungAm: ohne,
                bescheidVom: vom,
              ),
            ],
          );
      const quelle = Standquelle.erklaerung;
      expect(
        eigen(abgegeben: abgabe, ohne: keine, vom: bescheid),
        (stand: Erklaerungsstand.bescheid, quelle: quelle, am: bescheid),
      );
      expect(
        eigen(abgegeben: abgabe, ohne: keine),
        (stand: Erklaerungsstand.keineErklaerung, quelle: quelle, am: keine),
      );
      expect(
        eigen(abgegeben: abgabe),
        (stand: Erklaerungsstand.abgegeben, quelle: quelle, am: abgabe),
      );
      expect(eigen(), offen);
      expect(stand(_p1), offen);
    });

    test('die eigene Zeile geht Archiv und altem Häkchen vor', () {
      expect(
        stand(
          _p1,
          zeilen: [Erklaerungsdaten(person: _p1, abgegebenAm: abgabe)],
          archiv: (ergebnis: 300, vorlaeufig: false),
          alterHaken: haken,
        ),
        (stand: Erklaerungsstand.abgegeben, quelle: Standquelle.erklaerung, am: abgabe),
      );
    });

    test('Archivjahr: Betrag und Kennzeichen', () {
      Standergebnis archiv(double? ergebnis, bool? vorlaeufig) =>
          stand(_gemeinsam, archiv: (ergebnis: ergebnis, vorlaeufig: vorlaeufig));
      expect(archiv(300, null), archivBescheid);
      expect(archiv(300, false), archivBescheid);
      expect(archiv(0, false), archivBescheid);
      expect(
        archiv(null, false),
        (stand: Erklaerungsstand.keineErklaerung, quelle: Standquelle.archiv, am: null),
      );
      expect(archiv(null, null), offen);
      expect(archiv(300, true), offen);
      expect(archiv(null, true), offen);
    });

    test('ein endgültiges Archivjahr bleibt für Person 2 stehen, wenn nur Person 1 einträgt', () {
      final zeilen = [Erklaerungsdaten(person: _p1, bescheidVom: bescheid)];
      const archiv = (ergebnis: 300.0, vorlaeufig: false);
      expect(stand(_p1, zeilen: zeilen, archiv: archiv).quelle, Standquelle.erklaerung);
      expect(stand(_p2, zeilen: zeilen, archiv: archiv), archivBescheid);
    });

    test('das alte Häkchen gilt für alle, bis eine Zeile einen Stand hat', () {
      final abgegeben = (
        stand: Erklaerungsstand.abgegeben,
        quelle: Standquelle.alterHaken,
        am: haken,
      );
      for (final person in Belegperson.values) {
        expect(stand(person, alterHaken: haken), abgegeben);
      }
      // Eine Zeile nur mit Beratung oder Notiz ist kein Stand.
      const beiwerk = [Erklaerungsdaten(person: _p1)];
      expect(stand(_p1, zeilen: beiwerk, alterHaken: haken), abgegeben);
      // Ein Archivjahr, das nichts aussagt, lässt es ebenfalls gelten.
      expect(
        stand(_p1, archiv: (ergebnis: null, vorlaeufig: null), alterHaken: haken),
        abgegeben,
      );
      for (final zeile in [
        Erklaerungsdaten(person: _p1, abgegebenAm: abgabe),
        Erklaerungsdaten(person: _p1, keineErklaerungAm: keine),
        // Auch ein Stand, der zur Form nicht passt.
        Erklaerungsdaten(person: _gemeinsam, bescheidVom: bescheid),
      ]) {
        expect(stand(_p2, zeilen: [zeile], alterHaken: haken), offen);
      }
    });

    test('ein aussagekräftiges Archivjahr geht dem alten Häkchen vor', () {
      Standergebnis beides(double? ergebnis, bool? vorlaeufig) => stand(
            _p1,
            archiv: (ergebnis: ergebnis, vorlaeufig: vorlaeufig),
            alterHaken: haken,
          );
      expect(beides(300, false), archivBescheid);
      expect(
        beides(null, false),
        (stand: Erklaerungsstand.keineErklaerung, quelle: Standquelle.archiv, am: null),
      );
      // Ein vorläufiger Betrag ist kein Stand, dann gilt das Häkchen.
      expect(
        beides(300, true),
        (stand: Erklaerungsstand.abgegeben, quelle: Standquelle.alterHaken, am: haken),
      );
    });

    test('Stände, zu denen es bei der Form keine Erklärung gibt', () {
      final zeilen = [
        Erklaerungsdaten(person: _gemeinsam, abgegebenAm: abgabe),
        Erklaerungsdaten(person: _p1, bescheidVom: bescheid),
        const Erklaerungsdaten(person: _p2),
      ];
      expect(unpassendeStaende(Steuerform.einzeln, zeilen), [zeilen[0]]);
      expect(unpassendeStaende(Steuerform.unverheiratet, zeilen), [zeilen[0]]);
      expect(unpassendeStaende(Steuerform.allein, zeilen), [zeilen[1]]);
      expect(unpassendeStaende(Steuerform.zusammen, zeilen), [zeilen[1]]);
    });
  });

  test('erwartet: zählt, hat einen Stand oder eine Pflicht wirkt', () {
    bool ist({
      bool zaehlt = false,
      Erklaerungsstand stand = Erklaerungsstand.offen,
      bool pflicht = false,
    }) =>
        erscheint(zaehlt: zaehlt, stand: stand, pflichtWirkt: pflicht);
    expect(ist(), isFalse);
    expect(ist(zaehlt: true), isTrue);
    expect(ist(pflicht: true), isTrue);
    for (final stand in Erklaerungsstand.values.where((s) => s != Erklaerungsstand.offen)) {
      expect(ist(stand: stand), isTrue);
    }
  });

  test('offen: ab 2026, ohne Stand und mit einem Anlass', () {
    bool offen({
      int jahr = 2026,
      Erklaerungsstand stand = Erklaerungsstand.offen,
      bool lohn = false,
      bool pflicht = false,
      bool moeglich = false,
    }) =>
        istOffen(
          steuerjahr: jahr,
          stand: stand,
          hatLohnOderRente: lohn,
          pflichtWirkt: pflicht,
          pflichtMoeglich: moeglich,
        );
    expect(ersterSteuerjahrMitTerminen, 2026);
    expect(offen(), isFalse);
    expect(offen(lohn: true), isTrue);
    expect(offen(pflicht: true), isTrue);
    expect(offen(moeglich: true), isTrue);
    expect(offen(jahr: 2027, lohn: true), isTrue);
    expect(offen(jahr: 2025, lohn: true, pflicht: true, moeglich: true), isFalse);
    for (final stand in Erklaerungsstand.values.where((s) => s != Erklaerungsstand.offen)) {
      expect(offen(stand: stand, lohn: true, pflicht: true), isFalse);
    }
  });

  group('Erwartetes Ergebnis', () {
    double? erwartet(
      Erklaerungsstand stand, {
      Standquelle quelle = Standquelle.erklaerung,
      bool zaehlt = true,
      double? festgehalten,
      double? bescheid,
    }) =>
        erwartetesErgebnis(
          stand: (stand: stand, quelle: quelle, am: null),
          zaehlt: zaehlt,
          laufend: -97,
          festgehalten: festgehalten,
          bescheid: bescheid,
        );

    test('je Stand einer Erklärung', () {
      expect(erwartet(Erklaerungsstand.offen), -97);
      expect(erwartet(Erklaerungsstand.offen, zaehlt: false), 0);
      // Eine festgehaltene Schätzung gehört zur Abgabe.
      expect(erwartet(Erklaerungsstand.offen, festgehalten: -80), -97);
      expect(erwartet(Erklaerungsstand.abgegeben, festgehalten: -80), -80);
      expect(erwartet(Erklaerungsstand.abgegeben, festgehalten: -80, zaehlt: false), -80);
      expect(erwartet(Erklaerungsstand.abgegeben), -97);
      expect(erwartet(Erklaerungsstand.abgegeben, zaehlt: false), 0);
      expect(erwartet(Erklaerungsstand.keineErklaerung, festgehalten: -80), 0);
      expect(
        erwartet(Erklaerungsstand.bescheid, bescheid: 312.4, festgehalten: -80, zaehlt: false),
        312.4,
      );
      expect(() => erwartet(Erklaerungsstand.bescheid), throwsArgumentError);
    });

    test('ein Bescheid aus dem Archiv kennt keinen Betrag je Erklärung', () {
      expect(erwartet(Erklaerungsstand.bescheid, quelle: Standquelle.archiv), isNull);
      expect(erwartet(Erklaerungsstand.keineErklaerung, quelle: Standquelle.archiv), 0);
    });

    test('Ergebnis des Jahres', () {
      expect(jahresergebnis([312.4, -97]), 215.4);
      expect(jahresergebnis([312.4, 0]), 312.4);
      // Zwei Teile werden je auf den Cent gerundet, einer bleibt, wie er ist.
      expect(jahresergebnis([0.004, 0.004]), 0);
      expect(jahresergebnis([-155.004, -97.005]), -252.01);
      expect(jahresergebnis([1.2345]), 1.2345);
      // Der Betrag aus dem Archiv gilt allein und genau einmal.
      expect(jahresergebnis([null, null], archivbetrag: 300), 300);
      expect(jahresergebnis([200, null], archivbetrag: 300), 300);
      expect(() => jahresergebnis([200, null]), throwsArgumentError);
    });
  });
}
