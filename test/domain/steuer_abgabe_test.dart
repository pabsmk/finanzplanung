// Abgabepflicht je Steuererklärung und alle Fristen rund um Abgabe, Bescheid
// und Zahlung.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:finanzplanung/domain/steuer/abgabe.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/domain/steuer/steuerschaetzung.dart';
import 'package:flutter_test/flutter_test.dart';

const _keine = Personenangaben();

Personenangaben _lohn(
  double brutto, {
  String? klasse,
  double? lohnersatz,
  bool mehrere = false,
  bool freibetrag = false,
}) =>
    Personenangaben(
      bruttolohn: brutto,
      steuerklasse: klasse,
      lohnersatz: lohnersatz,
      mehrereArbeitgeber: mehrere,
      freibetrag: freibetrag,
    );

/// Eine Betriebsrente, von der nach dem Pauschbetrag von 102 € genau diese
/// [einkuenfte] im Jahr bleiben; dazu auf Wunsch Lohn.
Personenangaben _rente(double einkuenfte, {double brutto = 0}) => Personenangaben(
      bruttolohn: brutto,
      rentenbeginn: DateTime.utc(2020, 1, 1),
      betriebsrente: (einkuenfte + 102) / 12,
    );

/// Ein Rentner mit Job: Bis 24.000 € im Jahr bleibt der Lohn steuerfrei.
Personenangaben _aktivrente(
  double brutto, {
  double einkuenfteRente = 0,
  bool freibetrag = false,
}) =>
    Personenangaben(
      status: 'Rentner mit Job',
      regelaltersrenteAb: DateTime.utc(2020, 1, 1),
      rentenbeginn: einkuenfteRente > 0 ? DateTime.utc(2020, 1, 1) : null,
      betriebsrente: einkuenfteRente > 0 ? (einkuenfteRente + 102) / 12 : 0,
      bruttolohn: brutto,
      freibetrag: freibetrag,
    );

/// Die Parameter von 2026, wahlweise für ein späteres Jahr und mit anderen
/// Werten.
Parametersatz _parameter([int jahr = 2026, Map<String, double> werte = const {}]) =>
    Parametersatz(jahr, {
      for (final p in steuerparameter2026) p.schluessel: werte[p.schluessel] ?? p.wert,
    });

Steuerschaetzung _rechne(
  Steuerform form, {
  Personenangaben person1 = _keine,
  Personenangaben person2 = _keine,
  double kapitalertraege = 0,
  List<Steuerbeleg> belege = const [],
  int jahr = 2026,
  Map<String, double> werte = const {},
}) =>
    Steuerschaetzung.berechne(
      haushalt: Haushaltsangaben(steuerjahr: jahr, form: form, kapitalertraege: kapitalertraege),
      person1: person1,
      person2: person2,
      belege: belege,
      parameter: _parameter(jahr, werte),
    );

List<Pflichtergebnis> _pruefe(Steuerschaetzung s, {double? beschlossen}) => [
      for (final e in s.erklaerungen) pruefePflicht(e, grundfreibetragBeschlossen: beschlossen),
    ];

/// Die Gründe je Erklärung.
List<List<Pflichtgrund>> _gruende(
  Steuerform form,
  Personenangaben person1, [
  Personenangaben person2 = _keine,
]) =>
    [for (final p in _pruefe(_rechne(form, person1: person1, person2: person2))) p.gruende];

/// Vergleicht Lage, Gründe und Prüfgründe.
void _erwarte(
  Pflichtergebnis p,
  Pflichtlage lage, {
  List<Pflichtgrund> gruende = const [],
  List<Pruefgrund> pruefgruende = const [],
}) {
  expect(p.lage, lage);
  expect(p.gruende, gruende);
  expect(p.pruefgruende, pruefgruende);
}

/// Ein Ergebnis zum Prüfen der Texte.
Pflichtergebnis _ergebnis(
  Pflichtlage lage, {
  List<Pflichtgrund> gruende = const [],
  List<Pruefgrund> pruefgruende = const [],
  Pflichtwahl wahl = Pflichtwahl.berechnet,
}) =>
    Pflichtergebnis(
      lage: lage,
      gruende: gruende,
      pruefgruende: pruefgruende,
      wahl: wahl,
      steuerjahr: 2027,
    );

void main() {
  const zusammen = Steuerform.zusammen;
  const einzeln = Steuerform.einzeln;
  const unverheiratet = Steuerform.unverheiratet;
  const allein = Steuerform.allein;
  const vorsorglich = Pflichtgrund.einzelveranlagung;

  group('Pflichtgründe', () {
    test('getrennte Abgabe Verheirateter: für beide, auch im leeren Jahr', () {
      expect(_gruende(einzeln, _keine), [
        [vorsorglich],
        [vorsorglich],
      ]);
      for (final form in [zusammen, unverheiratet, allein]) {
        for (final p in _pruefe(_rechne(form))) {
          _erwarte(p, Pflichtlage.keinGrund);
        }
      }
    });

    test('Renteneinkünfte neben dem Lohn: erst über 410 €', () {
      const grund = Pflichtgrund.nebeneinkuenfte;
      final genau = _rechne(allein, person1: _rente(410, brutto: 30000));
      expect(genau.person1.einkuenfteRente, closeTo(410, 1e-9));
      for (final form in [allein, unverheiratet, zusammen]) {
        expect(_gruende(form, _rente(410, brutto: 30000)).first, isEmpty);
        expect(_gruende(form, _rente(410.01, brutto: 30000)).first, [grund]);
      }
      expect(_gruende(einzeln, _rente(410.01, brutto: 30000)), [
        [vorsorglich, grund],
        [vorsorglich],
      ]);

      // Lohn und Rente bei verschiedenen Personen treffen nur gemeinsam zusammen.
      expect(_gruende(zusammen, _lohn(30000), _rente(5000)), [
        [grund],
      ]);
      expect(_gruende(unverheiratet, _lohn(30000), _rente(5000)), [isEmpty, isEmpty]);
      // Gemeinsam zählen die Renten beider zusammen.
      expect(_gruende(zusammen, _rente(210, brutto: 30000), _rente(200)), [isEmpty]);
      expect(_gruende(zusammen, _rente(210, brutto: 30000), _rente(200.01)), [
        [grund],
      ]);
    });

    test('Lohnersatz neben dem Lohn: erst über 410 € und getrennt von den Renten', () {
      const grund = Pflichtgrund.lohnersatz;
      for (final form in [allein, unverheiratet, zusammen]) {
        expect(_gruende(form, _lohn(30000, lohnersatz: 410)).first, isEmpty);
        expect(_gruende(form, _lohn(30000, lohnersatz: 410.01)).first, [grund]);
        // Ohne Lohn löst er nichts aus.
        expect(_gruende(form, _lohn(0, lohnersatz: 9000)).first, isEmpty);
      }
      expect(_gruende(zusammen, _lohn(30000, lohnersatz: 210), _lohn(0, lohnersatz: 200)),
          [isEmpty]);
      expect(_gruende(zusammen, _lohn(30000, lohnersatz: 210), _lohn(0, lohnersatz: 201)), [
        [grund],
      ]);
      expect(_gruende(unverheiratet, _lohn(30000, lohnersatz: 210), _lohn(0, lohnersatz: 900)),
          [isEmpty, isEmpty]);

      Personenangaben mitRente(double lohnersatz) => Personenangaben(
            bruttolohn: 30000,
            rentenbeginn: DateTime.utc(2020, 1, 1),
            betriebsrente: (300 + 102) / 12,
            lohnersatz: lohnersatz,
          );
      expect(_gruende(allein, mitRente(300)), [isEmpty]);
      expect(_gruende(allein, mitRente(411)), [
        [grund],
      ]);
    });

    test('Steuerklassen: nur gemeinsam und mit zwei Löhnen', () {
      const grund = Pflichtgrund.steuerklassen;
      for (final (k1, k2) in [('III', 'V'), ('V', 'III'), ('IV', 'VI'), ('IV mit Faktor', null)]) {
        expect(_gruende(zusammen, _lohn(30000, klasse: k1), _lohn(20000, klasse: k2)), [
          [grund],
        ]);
      }
      expect(_gruende(zusammen, _lohn(30000, klasse: 'IV'), _lohn(20000, klasse: 'IV')),
          [isEmpty]);
      // Mit nur einem Lohn, auch wenn der zweite ganz steuerfrei ist.
      expect(_gruende(zusammen, _lohn(30000, klasse: 'V')), [isEmpty]);
      expect(_gruende(zusammen, _lohn(30000, klasse: 'V'), _aktivrente(20000)), [isEmpty]);
      expect(_gruende(unverheiratet, _lohn(30000, klasse: 'V'), _lohn(20000, klasse: 'VI')),
          [isEmpty, isEmpty]);
      expect(_gruende(allein, _lohn(30000, klasse: 'VI')), [isEmpty]);
      expect(_gruende(einzeln, _lohn(30000, klasse: 'V'), _lohn(20000, klasse: 'III')), [
        [vorsorglich],
        [vorsorglich],
      ]);
    });

    test('mehrere Arbeitgeber: ohne Betragsgrenze, nur für die eigene Erklärung', () {
      const grund = Pflichtgrund.mehrereArbeitgeber;
      final mit = _lohn(100, mehrere: true);
      expect(_gruende(allein, mit), [
        [grund],
      ]);
      expect(_gruende(zusammen, _keine, mit), [
        [grund],
      ]);
      expect(_gruende(unverheiratet, _lohn(100), mit), [
        isEmpty,
        [grund],
      ]);
      expect(_gruende(einzeln, _lohn(100), mit), [
        [vorsorglich],
        [vorsorglich, grund],
      ]);
    });

    test('Freibetrag: Lohngrenze mit einfachem oder doppeltem Grundfreibetrag', () {
      final p = _parameter();
      expect(lohngrenzeFreibetrag(unverheiratet, p), 13614);
      expect(lohngrenzeFreibetrag(allein, p), 13614);
      expect(lohngrenzeFreibetrag(zusammen, p), 25998);
      expect(lohngrenzeFreibetrag(einzeln, p), 25998);
      // Vorläufige Werte eines Jahres gelten wie beschlossene.
      final p2027 = _parameter(2027, {'P_GFB': 12564, 'P_ANPausch': 1430});
      expect(lohngrenzeFreibetrag(unverheiratet, p2027), 14030);

      const grund = Pflichtgrund.freibetrag;
      for (final form in [unverheiratet, allein]) {
        expect(_gruende(form, _lohn(13614, freibetrag: true)).first, isEmpty);
        expect(_gruende(form, _lohn(13615, freibetrag: true)).first, [grund]);
        expect(_gruende(form, _lohn(13615)).first, isEmpty);
      }
      expect(_gruende(zusammen, _lohn(25998, freibetrag: true)), [isEmpty]);
      expect(_gruende(zusammen, _lohn(25999, freibetrag: true)), [
        [grund],
      ]);
      expect(_gruende(einzeln, _lohn(25998, freibetrag: true)).first, [vorsorglich]);
      expect(_gruende(einzeln, _lohn(25999, freibetrag: true)).first, [vorsorglich, grund]);

      // Gemeinsam zählt der Lohn beider, auch wenn nur eine Person den Freibetrag hat.
      Personenangaben klasse4(double brutto, {bool freibetrag = false}) =>
          _lohn(brutto, klasse: 'IV', freibetrag: freibetrag);
      expect(_gruende(zusammen, klasse4(13000, freibetrag: true), klasse4(12998)), [isEmpty]);
      expect(_gruende(zusammen, klasse4(13000, freibetrag: true), klasse4(12999)), [
        [grund],
      ]);
      // Sonst zählt je Person ihr eigener.
      expect(_gruende(unverheiratet, _lohn(13000, freibetrag: true), _lohn(50000)),
          [isEmpty, isEmpty]);
      expect(_gruende(unverheiratet, _lohn(5000, freibetrag: true), _lohn(50000)),
          [isEmpty, isEmpty]);
    });

    test('Freibetrag: 2027 zwischen beschlossener und vorläufiger Grenze kein Prüffall', () {
      final s = _rechne(
        unverheiratet,
        person1: _lohn(14030, freibetrag: true),
        jahr: 2027,
        werte: {'P_GFB': 12564, 'P_ANPausch': 1430},
      );
      _erwarte(_pruefe(s, beschlossen: 12348).first, Pflichtlage.keinGrund);
    });

    test('Freibetrag: Der steuerfreie Lohn der Aktivrente zählt nicht zur Lohngrenze', () {
      expect(_gruende(allein, _aktivrente(24000 + 13614, freibetrag: true)), [isEmpty]);
      expect(_gruende(allein, _aktivrente(24000 + 13615, freibetrag: true)), [
        [Pflichtgrund.freibetrag],
      ]);
    });

    test('ohne Lohn: Einkünfte über dem Grundfreibetrag je Kopf', () {
      const grund = Pflichtgrund.ohneLohn;
      for (final form in [unverheiratet, allein]) {
        expect(_gruende(form, _rente(12348)).first, isEmpty);
        expect(_gruende(form, _rente(12348.01)).first, [grund]);
      }
      expect(_gruende(zusammen, _rente(24696)), [isEmpty]);
      expect(_gruende(zusammen, _rente(12348), _rente(12348.01)), [
        [grund],
      ]);
      // Unverheiratet zählt jede Person für sich.
      expect(_gruende(unverheiratet, _rente(12000), _rente(12000)), [isEmpty, isEmpty]);
      expect(_gruende(einzeln, _rente(30000)).first, [vorsorglich]);
      // Mit Lohn gilt stattdessen die Grenze für Nebeneinkünfte.
      expect(_gruende(allein, _rente(13500, brutto: 1)), [
        [Pflichtgrund.nebeneinkuenfte],
      ]);
      // Kapitalerträge zählen nicht.
      final kapital = _rechne(allein, kapitalertraege: 90000);
      expect(_pruefe(kapital).single.lage, Pflichtlage.keinGrund);
    });

    test('genau auf der Grenze entscheidet der Cent, nicht das Rauschen der Summe', () {
      Personenangaben rente(double monatlich, {double brutto = 0}) => Personenangaben(
            bruttolohn: brutto,
            rentenbeginn: DateTime.utc(2020, 1, 1),
            betriebsrente: monatlich,
          );
      // 12 × 2.075 € abzüglich 2 × 102 € sind genau 24.696 €.
      final genau = _rechne(zusammen, person1: rente(50.02), person2: rente(2024.98));
      expect(genau.erklaerungen.single.summeEinkuenfte, greaterThan(24696));
      expect(_gruende(zusammen, rente(50.02), rente(2024.98)), [isEmpty]);
      expect(_gruende(zusammen, rente(50.02), rente(2024.99)), [
        [Pflichtgrund.ohneLohn],
      ]);

      // Bruchteile unter einem halben Cent zählen auch neben dem Lohn nicht.
      expect(_gruende(allein, _rente(410.004, brutto: 30000)), [isEmpty]);
      expect(_gruende(allein, _rente(410.006, brutto: 30000)), [
        [Pflichtgrund.nebeneinkuenfte],
      ]);
    });

    test('ohne Lohn zählt die Summe der Einkünfte, nicht das zu versteuernde Einkommen', () {
      final s = _rechne(
        allein,
        person1: _rente(13500),
        belege: [
          Steuerbeleg(
            datum: DateTime.utc(2026, 5, 1),
            beschreibung: 'Spende',
            kategorie: 'Spenden & Mitgliedsbeiträge',
            person: Belegperson.person1,
            betrag: 1800,
          ),
        ],
      );
      final e = s.erklaerungen.single;
      expect(e.summeEinkuenfte, closeTo(13500, 1e-9));
      expect(e.zuVersteuerndesEinkommen, closeTo(11700, 1e-9));
      _erwarte(pruefePflicht(e), Pflichtlage.pflicht, gruende: [Pflichtgrund.ohneLohn]);
    });

    test('mehrere Gründe stehen in fester Reihenfolge', () {
      final p = pruefePflicht(
        _rechne(
          zusammen,
          person1: Personenangaben(
            bruttolohn: 30000,
            steuerklasse: 'III',
            lohnersatz: 900,
            mehrereArbeitgeber: true,
            freibetrag: true,
            rentenbeginn: DateTime.utc(2020, 1, 1),
            betriebsrente: 500,
          ),
          person2: _lohn(10000, klasse: 'V'),
        ).erklaerungen.single,
        wahl: Pflichtwahl.pflicht,
      );
      expect(p.gruende, [
        Pflichtgrund.vonHand,
        Pflichtgrund.nebeneinkuenfte,
        Pflichtgrund.lohnersatz,
        Pflichtgrund.steuerklassen,
        Pflichtgrund.mehrereArbeitgeber,
        Pflichtgrund.freibetrag,
      ]);
      expect(Pflichtgrund.values, [
        Pflichtgrund.vonHand,
        Pflichtgrund.einzelveranlagung,
        Pflichtgrund.nebeneinkuenfte,
        Pflichtgrund.lohnersatz,
        Pflichtgrund.steuerklassen,
        Pflichtgrund.mehrereArbeitgeber,
        Pflichtgrund.freibetrag,
        Pflichtgrund.ohneLohn,
      ]);
    });
  });

  group('Pflicht möglich', () {
    test('Steuerklasse fehlt: gemeinsam, zwei Löhne, mindestens eine leer', () {
      Pflichtergebnis mit(String? k1, String? k2) => _pruefe(_rechne(
            zusammen,
            person1: _lohn(30000, klasse: k1),
            person2: _lohn(20000, klasse: k2),
          )).single;
      for (final (k1, k2) in [(null, null), ('IV', null), (null, 'III'), ('IV', 'unbekannt')]) {
        _erwarte(
          mit(k1, k2),
          Pflichtlage.moeglich,
          pruefgruende: [Pruefgrund.steuerklasseFehlt],
        );
      }
      // Eine Klasse, die schon zur Pflicht führt, lässt nichts offen.
      _erwarte(mit('V', null), Pflichtlage.pflicht, gruende: [Pflichtgrund.steuerklassen]);
      expect(mit('IV', 'IV').lage, Pflichtlage.keinGrund);

      expect(_pruefe(_rechne(zusammen, person1: _lohn(30000))).single.lage, Pflichtlage.keinGrund);
      for (final form in [unverheiratet, allein, einzeln]) {
        for (final p in _pruefe(
          _rechne(form, person1: _lohn(30000), person2: _lohn(20000)),
        )) {
          expect(p.pruefgruende, isEmpty);
        }
      }
    });

    test('Lohn nur aus der Aktivrente', () {
      for (final form in [allein, unverheiratet, zusammen]) {
        final p = _pruefe(_rechne(form, person1: _aktivrente(24000))).first;
        expect(p.lage, Pflichtlage.moeglich);
        expect(p.pruefgruende, [Pruefgrund.aktivrente]);
      }
      // Ein Euro steuerpflichtiger Lohn genügt, damit die Regeln mit Lohn gelten.
      final mehr = _pruefe(_rechne(allein, person1: _aktivrente(24001))).single;
      _erwarte(mehr, Pflichtlage.keinGrund);
      final beide = _rechne(zusammen, person1: _aktivrente(24000), person2: _lohn(1));
      expect(_pruefe(beide).single.lage, Pflichtlage.keinGrund);

      // Ein erkannter Grund geht vor.
      final p = _pruefe(
        _rechne(allein, person1: _aktivrente(24000, einkuenfteRente: 20000)),
      ).single;
      _erwarte(
        p,
        Pflichtlage.pflicht,
        gruende: [Pflichtgrund.ohneLohn],
        pruefgruende: [Pruefgrund.aktivrente],
      );
      expect(p.grundtext, Pflichtgrund.ohneLohn.text);
    });

    test('Einkünfte zwischen beschlossenem und vorläufigem Grundfreibetrag', () {
      Pflichtergebnis mit(
        Steuerform form,
        double einkuenfte, {
        int jahr = 2027,
        double vorlaeufig = 12564,
        double? beschlossen = 12348,
        double brutto = 0,
      }) =>
          _pruefe(
            _rechne(
              form,
              person1: _rente(einkuenfte, brutto: brutto),
              jahr: jahr,
              werte: {'P_GFB': vorlaeufig},
            ),
            beschlossen: beschlossen,
          ).first;

      for (final form in [unverheiratet, allein]) {
        expect(mit(form, 12348).lage, Pflichtlage.keinGrund);
        for (final einkuenfte in [12348.01, 12500.0, 12564.0]) {
          final p = mit(form, einkuenfte);
          expect(p.lage, Pflichtlage.moeglich);
          expect(p.pruefgruende, [Pruefgrund.grundfreibetragVorlaeufig]);
        }
        _erwarte(
          mit(form, 12564.01),
          Pflichtlage.pflicht,
          gruende: [Pflichtgrund.ohneLohn],
        );
      }
      expect(mit(zusammen, 24696).lage, Pflichtlage.keinGrund);
      expect(mit(zusammen, 24696.01).lage, Pflichtlage.moeglich);
      expect(mit(zusammen, 25128).lage, Pflichtlage.moeglich);
      expect(mit(zusammen, 25128.01).lage, Pflichtlage.pflicht);

      // Der vorläufige Wert gilt weiter, wenn 2028 keinen eigenen Stand hat.
      expect(mit(allein, 12500, jahr: 2028).lage, Pflichtlage.moeglich);

      // Kein Prüffall ohne vorläufigen Wert, unter dem beschlossenen, mit Lohn und
      // bei getrennter Abgabe Verheirateter.
      expect(mit(allein, 12500, beschlossen: null).lage, Pflichtlage.keinGrund);
      expect(mit(allein, 12300, vorlaeufig: 12200).pruefgruende, isEmpty);
      expect(mit(allein, 12348, vorlaeufig: 12348).lage, Pflichtlage.keinGrund);
      expect(mit(allein, 12500, brutto: 1).pruefgruende, isEmpty);
      expect(mit(einzeln, 12500).pruefgruende, isEmpty);
    });
  });

  group('Wahl von Hand', () {
    test('Texte der Datenbank; Leeres und Unbekanntes heißt berechnet', () {
      expect(Pflichtwahl.vonText('pflicht'), Pflichtwahl.pflicht);
      expect(Pflichtwahl.vonText('freiwillig'), Pflichtwahl.freiwillig);
      for (final text in [null, '', 'Pflicht', 'ja']) {
        expect(Pflichtwahl.vonText(text), Pflichtwahl.berechnet);
      }
      expect([for (final w in Pflichtwahl.values) w.text], ['', 'pflicht', 'freiwillig']);
    });

    test('Pflicht steht als erster Grund da, die gerechneten folgen', () {
      final leer = pruefePflicht(
        _rechne(allein).erklaerungen.single,
        wahl: Pflichtwahl.pflicht,
      );
      _erwarte(leer, Pflichtlage.pflicht, gruende: [Pflichtgrund.vonHand]);
      expect(leer.wahl, Pflichtwahl.pflicht);
      expect(leer.steuerjahr, 2026);

      final mitGrund = pruefePflicht(
        _rechne(allein, person1: _rente(13500)).erklaerungen.single,
        wahl: Pflichtwahl.pflicht,
      );
      expect(mitGrund.gruende, [Pflichtgrund.vonHand, Pflichtgrund.ohneLohn]);
      expect(mitGrund.grundtext, 'von dir festgelegt');
    });

    test('freiwillig geht vor, die Gründe bleiben lesbar', () {
      final p = pruefePflicht(
        _rechne(allein, person1: _rente(13500)).erklaerungen.single,
        wahl: Pflichtwahl.freiwillig,
      );
      _erwarte(p, Pflichtlage.keinGrund, gruende: [Pflichtgrund.ohneLohn]);
      expect((p.kurztext, p.grundtext), ('freiwillig (von dir festgelegt)', null));

      final moeglich = pruefePflicht(
        _rechne(zusammen, person1: _lohn(30000), person2: _lohn(20000)).erklaerungen.single,
        wahl: Pflichtwahl.freiwillig,
      );
      expect(moeglich.lage, Pflichtlage.keinGrund);
      expect(moeglich.pruefgruende, [Pruefgrund.steuerklasseFehlt]);
    });
  });

  group('Texte zur Pflicht', () {
    test('Gründe für Karte und Termin', () {
      expect({for (final g in Pflichtgrund.values) g: (g.text, g.kurz)}, {
        Pflichtgrund.vonHand: ('von dir festgelegt', 'von dir festgelegt'),
        Pflichtgrund.einzelveranlagung:
            ('vorsorglich, weil ihr getrennt abgebt', 'getrennte Abgabe'),
        Pflichtgrund.nebeneinkuenfte:
            ('Renteneinkünfte über 410\u00A0€ neben dem Lohn', 'Renten neben dem Lohn'),
        Pflichtgrund.lohnersatz: ('Lohnersatz über 410\u00A0€ neben dem Lohn', 'Lohnersatz'),
        Pflichtgrund.steuerklassen: ('Steuerklasse V, VI oder IV mit Faktor', 'Steuerklassen'),
        Pflichtgrund.mehrereArbeitgeber:
            ('mehrere Arbeitgeber gleichzeitig', 'mehrere Arbeitgeber'),
        Pflichtgrund.freibetrag: ('Freibetrag beim Lohnsteuerabzug', 'Freibetrag'),
        Pflichtgrund.ohneLohn: ('Einkünfte über dem Grundfreibetrag', 'Einkünfte ohne Lohn'),
      });
      // In die Zeile eines Termins passen etwa 25 Zeichen.
      expect(Pflichtgrund.values.every((g) => g.kurz.length <= 25), isTrue);
    });

    test('jede Lage hat Kurztext, Grund und Zusatz für den Termin', () {
      for (final g in Pflichtgrund.values) {
        // Genannt wird nur der erste Grund.
        final p = _ergebnis(Pflichtlage.pflicht, gruende: [g, Pflichtgrund.ohneLohn]);
        expect((p.kurztext, p.grundtext), ('Pflichtabgabe', g.text));
        expect(abgabezusatz(p), 'Pflichtabgabe – ${g.kurz}');
      }
      for (final (g, text) in [
        (Pruefgrund.steuerklasseFehlt, 'Steuerklasse fehlt'),
        (Pruefgrund.aktivrente, 'nur steuerfreier Lohn aus der Aktivrente'),
        (
          Pruefgrund.grundfreibetragVorlaeufig,
          'Einkünfte nahe am noch vorläufigen Grundfreibetrag',
        ),
      ]) {
        expect(g.text(2027), text);
        final p = _ergebnis(Pflichtlage.moeglich, pruefgruende: [g]);
        expect((p.kurztext, p.grundtext), ('Abgabepflicht möglich – bitte prüfen', text));
        expect(abgabezusatz(p), 'Abgabepflicht möglich');
      }
      final ohne = _ergebnis(Pflichtlage.keinGrund);
      expect(ohne.kurztext, 'Kein Pflichtgrund erkannt – Abgabe freiwillig');
      expect((ohne.grundtext, abgabezusatz(ohne)), (null, 'freiwillig'));
      final vonHand = _ergebnis(
        Pflichtlage.keinGrund,
        gruende: [Pflichtgrund.lohnersatz],
        wahl: Pflichtwahl.freiwillig,
      );
      expect(vonHand.kurztext, 'freiwillig (von dir festgelegt)');
      expect((vonHand.grundtext, abgabezusatz(vonHand)), (null, 'freiwillig'));
    });

    test('Hinweise mit Betrag, Jahr oder Datum', () {
      expect(
        hinweisNebeneinkuenfte,
        'Der Altersentlastungsbetrag (ab 64 Jahren) ist nicht eingerechnet. Knapp über 410\u00A0€ '
        'kann die Pflicht deshalb im Einzelfall entfallen.',
      );
      String ohneLohn(double grenze) =>
          'Verglichen wird die Summe der Einkünfte ohne Altersentlastungsbetrag. Knapp über der '
          'Grenze von ${euroGanz(grenze)} kann die Pflicht deshalb im Einzelfall entfallen.';
      expect(hinweisOhneLohn(allein, _parameter()), ohneLohn(12348));
      expect(hinweisOhneLohn(unverheiratet, _parameter()), ohneLohn(12348));
      expect(hinweisOhneLohn(zusammen, _parameter()), ohneLohn(24696));
      expect(
        hinweisGrundfreibetrag(steuerjahr: 2027, vorlaeufig: 12564, beschlossen: 12348),
        'Der Grundfreibetrag 2027 ist noch nicht beschlossen. Die App rechnet mit '
        '${euroGanz(12564)}; bis zu einem Beschluss gelten ${euroGanz(12348)}.',
      );
      expect(
        fristhinweis(datum(2027, 8, 2)),
        'Frist: 02.08.2027. Ist an diesem Tag bei dir ein regionaler Feiertag, kann sie einen '
        'Werktag später enden.',
      );
      expect(
        abweichenderFristhinweis(datum(2027, 9, 30), berechnet: datum(2027, 8, 2)),
        'Frist: 30.09.2027 (berechnet wäre 02.08.2027)',
      );
      expect(
        zugangshinweis(datum(2027, 5, 5)),
        'leer = 10.05.2027; nur ausfüllen, wenn er später ankam',
      );
      final ende = datum(2027, 6, 10);
      expect(
        einspruchshinweis(ende, stichtag: ende),
        'Einspruch voraussichtlich bis 10.06.2027 – maßgeblich ist die Rechtsbehelfsbelehrung '
        'deines Bescheids. Der Einspruch muss an diesem Tag beim Finanzamt sein.',
      );
      expect(
        einspruchshinweis(ende, stichtag: datum(2027, 6, 11)),
        'Die Einspruchsfrist ist voraussichtlich seit dem 10.06.2027 vorbei – maßgeblich ist die '
        'Rechtsbehelfsbelehrung deines Bescheids.',
      );
    });

    test('feste Hinweise zu Pflicht und Frist im Wortlaut', () {
      for (final (hinweis, wortlaut) in [
        (
          hinweisKeinGrund,
          'Die App prüft nur die Angaben, die sie kennt. Auch ohne erkannten Grund kann eine '
              'Abgabepflicht bestehen – im Zweifel gilt, was das Finanzamt sagt.',
        ),
        (
          hinweisKeinGrundRueckfrage,
          'Die App prüft nur die Angaben, die sie kennt. Auch ohne erkannten Grund kann eine '
              'Abgabepflicht bestehen, zum Beispiel weil das Finanzamt dich zur Abgabe auffordert.',
        ),
        (
          hinweisEinzelveranlagung,
          'Gebt ihr als Ehegatten oder Lebenspartner getrennt ab, nennen die Regeln keine '
              'Freigrenze. Die App nimmt deshalb vorsichtshalber für beide eine Pflicht an.',
        ),
        (
          hinweisBetriebsrente,
          'Geht von einer Betriebsrente Lohnsteuer ab, prüf die Pflicht selbst.',
        ),
        (
          hinweisSteuerklassen,
          'Es genügt, wenn die Steuerklassen in einem einzigen Monat des Jahres so waren.',
        ),
        (
          hinweisMehrereArbeitgeber,
          'Ob ein pauschal versteuerter Minijob mitzählt, prüft die App nicht.',
        ),
        (
          hinweisAktivrente,
          'Ob ganz steuerfreier Lohn aus der Aktivrente hier mitzählt, kann die App nicht '
              'entscheiden.',
        ),
        (hinweisEingang, 'Bis dahin muss die Erklärung beim Finanzamt eingegangen sein.'),
        (
          hinweisOhneFrist,
          'Für Steuerjahre vor 2026 führt die App keine Frist. Den Bescheid kannst du nachtragen.',
        ),
        (
          hinweisBeratung,
          'Mit Beratung gilt bei Pflicht eine längere Frist – aber nur, wenn du die Beratung '
              'wirklich beauftragt hast. Das Finanzamt kann die Erklärung früher anfordern.',
        ),
        (
          hinweisAbweichendeFrist,
          'Eine abweichende Frist steht in einem Schreiben des Finanzamts. Eine Verlängerung gilt '
              'erst, wenn sie bewilligt ist.',
        ),
        (ungepruefteGruendeTitel, 'Das prüft die App nicht'),
        (
          ungepruefteGruendeSchluss,
          'Trifft etwas davon zu oder bist du unsicher, frag beim Finanzamt nach.',
        ),
      ]) {
        expect(hinweis, wortlaut);
      }
      expect(ungepruefteGruende, [
        'Das Finanzamt fordert dich zur Abgabe auf.',
        'Erstattete Kranken- oder Pflegebeiträge über 410\u00A0€',
        'Festgestellter Verlustvortrag aus einem früheren Jahr',
        'Kapitalerträge ohne Steuerabzug, zum Beispiel von einer Bank im Ausland',
        'Du hast der Bank die Auskunft über deine Kirchenzugehörigkeit gesperrt, und sie hat '
            'Kapitalertragsteuer einbehalten.',
        'Auf der Lohnsteuerbescheinigung steht der Großbuchstabe S (Einmalzahlung nach einem '
            'Arbeitgeberwechsel).',
        'Eine Einmalzahlung wurde pauschal mit 20 % versteuert, weil sie nicht vom Arbeitgeber '
            'selbst kam.',
        'Ehe im selben Jahr beendet, und eine der beiden Personen hat wieder geheiratet',
        'Wohnsitz im Ausland mit Arbeitslohn aus Deutschland, oder ein Ehegatte im EU-Ausland '
            'zählt beim Lohnsteuerabzug mit',
        'Nicht gemeinsam veranlagte Eltern teilen Freibeträge für ein Kind anders als zur Hälfte '
            'auf.',
      ]);
    });

    test('feste Hinweise zu Bescheid und Zahlung im Wortlaut', () {
      for (final (hinweis, wortlaut) in [
        (
          hinweisEinspruchsfrist,
          'Geschätzt aus dem Bescheiddatum. Maßgeblich ist die Rechtsbehelfsbelehrung im '
              'Bescheid. Ein Einspruch muss an diesem Tag beim Finanzamt sein.',
        ),
        (
          hinweisEinspruchGeschaetzt,
          'Einspruchsfrist geschätzt – maßgeblich sind die Angaben in deinem Bescheid.',
        ),
        (hinweisZugangFrueher, 'Früher als berechnet – die Frist bleibt gleich.'),
        (
          hinweisBescheidZukunft,
          'Das Datum liegt in der Zukunft. Bitte prüfe es am Bescheid.',
        ),
        (
          hinweisElektronischerBescheid,
          'Kam der Bescheid elektronisch, trag bei „Bescheid vom“ den Tag ein, an dem er '
              'bereitgestellt wurde – nicht den Tag, an dem du ihn geöffnet hast – und lass '
              '„Angekommen am“ leer.',
        ),
        (hinweisZahlungstag, 'Im Bescheid steht der genaue Zahlungstag; er geht vor.'),
        (
          hinweisZahlungTrotzEinspruch,
          'Auch wenn du Einspruch einlegst, musst du zunächst zahlen, außer das Finanzamt setzt '
              'die Zahlung auf Antrag aus.',
        ),
      ]) {
        expect(hinweis, wortlaut);
      }
    });

    test('kein Satz verneint eine Pflicht', () {
      final texte = [
        for (final g in Pflichtgrund.values) ...[g.text, g.kurz],
        for (final g in Pruefgrund.values) g.text(2027),
        for (final lage in Pflichtlage.values)
          for (final wahl in Pflichtwahl.values)
            _ergebnis(
              lage,
              gruende: [Pflichtgrund.lohnersatz],
              pruefgruende: [Pruefgrund.aktivrente],
              wahl: wahl,
            ).kurztext,
        hinweisKeinGrund,
        hinweisKeinGrundRueckfrage,
        hinweisEinzelveranlagung,
        hinweisNebeneinkuenfte,
        hinweisBetriebsrente,
        hinweisSteuerklassen,
        hinweisMehrereArbeitgeber,
        hinweisAktivrente,
        hinweisOhneLohn(allein, _parameter()),
        hinweisGrundfreibetrag(steuerjahr: 2027, vorlaeufig: 12564, beschlossen: 12348),
        fristhinweis(datum(2027, 8, 2)),
        abweichenderFristhinweis(datum(2027, 9, 30), berechnet: datum(2027, 8, 2)),
        hinweisEingang,
        hinweisOhneFrist,
        hinweisBeratung,
        hinweisAbweichendeFrist,
        ungepruefteGruendeTitel,
        ...ungepruefteGruende,
        ungepruefteGruendeSchluss,
      ];
      for (final text in texte) {
        expect(
          text.toLowerCase(),
          isNot(matches(RegExp('keine (abgabe)?pflicht|nicht verpflichtet|nicht abgeben'))),
        );
      }
    });
  });

  group('von den Angaben bis zum Termin', () {
    /// Ob die Pflicht wirkt, die Erklärung erwartet wird und offen ist.
    List<(bool, bool, bool)> lauf(
      Steuerschaetzung s, {
      Map<Belegperson, Pflichtwahl> wahl = const {},
      Erklaerungsstand stand = Erklaerungsstand.offen,
    }) =>
        [
          for (final e in s.erklaerungen)
            () {
              final p = pruefePflicht(
                e,
                wahl: wahl[e.schluessel.person] ?? Pflichtwahl.berechnet,
              );
              final wirkt = p.wirkt(jahrHatEinkuenfte: s.jahrHatEinkuenfte);
              return (
                wirkt,
                erscheint(zaehlt: e.zaehlt, stand: stand, pflichtWirkt: wirkt),
                istOffen(
                  steuerjahr: s.steuerjahr,
                  stand: stand,
                  hatLohnOderRente: e.hatLohnOderRente,
                  pflichtWirkt: wirkt,
                  pflichtMoeglich: p.lage == Pflichtlage.moeglich,
                ),
              );
            }(),
        ];

    test('wirkt: nur bei Pflicht, vorsorglich erst mit Einkünften im Jahr', () {
      bool wirkt(Pflichtlage lage, List<Pflichtgrund> gruende, {required bool einkuenfte}) =>
          _ergebnis(lage, gruende: gruende, pruefgruende: [Pruefgrund.aktivrente])
              .wirkt(jahrHatEinkuenfte: einkuenfte);
      expect(wirkt(Pflichtlage.pflicht, [vorsorglich], einkuenfte: false), isFalse);
      expect(wirkt(Pflichtlage.pflicht, [vorsorglich], einkuenfte: true), isTrue);
      for (final einkuenfte in [false, true]) {
        for (final g in Pflichtgrund.values) {
          if (g == vorsorglich) continue;
          expect(wirkt(Pflichtlage.pflicht, [g], einkuenfte: einkuenfte), isTrue);
          expect(wirkt(Pflichtlage.pflicht, [vorsorglich, g], einkuenfte: einkuenfte), isTrue);
          expect(wirkt(Pflichtlage.keinGrund, [g], einkuenfte: einkuenfte), isFalse);
        }
        expect(wirkt(Pflichtlage.moeglich, [], einkuenfte: einkuenfte), isFalse);
      }
    });

    test('verheiratet mit zwei Erklärungen: leeres Jahr, Pflicht von Hand, ein Euro Lohn', () {
      final leer = _rechne(einzeln, kapitalertraege: 1800);
      expect(lauf(leer), [(false, true, false), (false, true, false)]);
      expect(
        lauf(leer, wahl: {Belegperson.person1: Pflichtwahl.pflicht}),
        [(true, true, true), (false, true, false)],
      );
      // Lohn bei Person 1 macht auch die Erklärung von Person 2 offen, obwohl sie nicht zählt.
      final lohn = _rechne(einzeln, person1: _lohn(1));
      expect(lohn.erklaerungen.last.zaehlt, isFalse);
      expect(lauf(lohn), [(true, true, true), (true, true, true)]);
      expect(
        lauf(lohn, wahl: {Belegperson.person2: Pflichtwahl.freiwillig}),
        [(true, true, true), (false, false, false)],
      );
      expect(
        lauf(lohn, stand: Erklaerungsstand.abgegeben),
        [(true, true, false), (true, true, false)],
      );
    });

    test('nicht verheiratet: Wer nichts Eigenes hat, wird nicht erwartet', () {
      final s = _rechne(unverheiratet, person1: _lohn(48000));
      expect(lauf(s), [(false, true, true), (false, false, false)]);
      expect(
        lauf(s, wahl: {Belegperson.person2: Pflichtwahl.pflicht}),
        [(false, true, true), (true, true, true)],
      );
      // Lohnersatz allein zählt, macht aber nichts offen.
      final lohnersatz = _rechne(unverheiratet, person1: _lohn(0, lohnersatz: 900));
      expect(lauf(lohnersatz).first, (false, true, false));
    });

    test('gemeinsam mit zwei Löhnen ohne Steuerklasse: möglich mit der Frist der Pflicht', () {
      final s = _rechne(zusammen, person1: _lohn(48000), person2: _lohn(32000));
      expect(lauf(s), [(false, true, true)]);
      final p = _pruefe(s).single;
      expect(abgabezusatz(p), 'Abgabepflicht möglich');
      expect(abgabefrist(steuerjahr: 2026, lage: p.lage), datum(2027, 8, 2));
    });

    test('vor 2026 ist nichts offen, auch nicht mit Pflicht von Hand', () {
      final s = _rechne(allein, person1: _rente(20000), jahr: 2025);
      expect(lauf(s, wahl: {Belegperson.gemeinsam: Pflichtwahl.pflicht}), [(true, true, false)]);
    });
  });

  group('Feiertage und Werktage', () {
    test('Ostersonntag', () {
      for (final tag in [
        datum(2026, 4, 5),
        datum(2027, 3, 28),
        datum(2028, 4, 16),
        datum(2029, 4, 1),
        datum(2030, 4, 21),
        datum(2031, 4, 13),
        datum(2032, 3, 28),
      ]) {
        expect(ostersonntag(tag.year), tag);
      }
    });

    test('genau die neun bundesweiten Feiertage 2027', () {
      expect(bundesweiteFeiertage(2027), {
        datum(2027, 1, 1),
        datum(2027, 3, 26),
        datum(2027, 3, 29),
        datum(2027, 5, 1),
        datum(2027, 5, 6),
        datum(2027, 5, 17),
        datum(2027, 10, 3),
        datum(2027, 12, 25),
        datum(2027, 12, 26),
      });
    });

    test('nächster Werktag', () {
      for (final (tag, erwartet) in [
        (datum(2027, 3, 26), datum(2027, 3, 30)),
        (datum(2027, 5, 1), datum(2027, 5, 3)),
        (datum(2026, 12, 25), datum(2026, 12, 28)),
        (datum(2027, 1, 1), datum(2027, 1, 4)),
        // Heiligabend 2026 und Silvester 2027 sind ein Donnerstag und ein Freitag.
        (datum(2026, 12, 24), datum(2026, 12, 24)),
        (datum(2027, 12, 31), datum(2027, 12, 31)),
        (datum(2027, 8, 1), datum(2027, 8, 2)),
        // Christi Himmelfahrt ist ein Donnerstag, regionale Feiertage zählen nicht.
        (datum(2027, 5, 6), datum(2027, 5, 7)),
        (datum(2027, 5, 27), datum(2027, 5, 27)),
      ]) {
        expect(naechsterWerktag(tag), erwartet);
      }
      expect(naechsterWerktag(DateTime(2027, 5, 1, 23, 30)), datum(2027, 5, 3));
    });
  });

  group('Abgabefrist', () {
    test('Pflicht und möglich, ohne und mit Beratung', () {
      for (final lage in [Pflichtlage.pflicht, Pflichtlage.moeglich]) {
        for (final (jahr, ohne, mit) in [
          (2025, datum(2026, 7, 31), datum(2027, 3, 1)),
          (2026, datum(2027, 8, 2), datum(2028, 2, 29)),
          (2027, datum(2028, 7, 31), datum(2029, 2, 28)),
          (2028, datum(2029, 7, 31), datum(2030, 2, 28)),
        ]) {
          expect(abgabefrist(steuerjahr: jahr, lage: lage), ohne);
          expect(abgabefrist(steuerjahr: jahr, lage: lage, beratung: true), mit);
        }
        // Damals galten Sonderfristen.
        for (final beratung in [false, true]) {
          expect(abgabefrist(steuerjahr: 2024, lage: lage, beratung: beratung), isNull);
          expect(
            abgabefrist(
              steuerjahr: 2024,
              lage: lage,
              beratung: beratung,
              abweichend: datum(2025, 9, 30),
            ),
            datum(2025, 9, 30),
          );
        }
      }
    });

    test('freiwillig: vier Jahre, Beratung ändert nichts', () {
      for (final (jahr, frist) in [
        (2024, datum(2029, 1, 2)),
        (2025, datum(2029, 12, 31)),
        (2026, datum(2030, 12, 31)),
        (2027, datum(2031, 12, 31)),
        (2028, datum(2032, 12, 31)),
      ]) {
        for (final beratung in [false, true]) {
          expect(
            abgabefrist(steuerjahr: jahr, lage: Pflichtlage.keinGrund, beratung: beratung),
            frist,
          );
        }
      }
    });

    test('eine abweichende Frist gilt unverändert, auch an einem Sonntag', () {
      final sonntag = datum(2027, 9, 26);
      expect(sonntag.weekday, DateTime.sunday);
      for (final lage in Pflichtlage.values) {
        for (final beratung in [false, true]) {
          expect(
            abgabefrist(steuerjahr: 2026, lage: lage, beratung: beratung, abweichend: sonntag),
            sonntag,
          );
        }
      }
      expect(
        abgabefrist(
          steuerjahr: 2026,
          lage: Pflichtlage.pflicht,
          abweichend: DateTime(2027, 9, 26, 14),
        ),
        sonntag,
      );
    });
  });

  group('Geltende Beratung', () {
    const p1 = Belegperson.person1;
    const p2 = Belegperson.person2;
    Beratungsergebnis fuer(int jahr, List<(int, Belegperson, bool?)> angaben) =>
        geltendeBeratung((steuerjahr: jahr, person: p1), [
          for (final (j, person, beratung) in angaben)
            (schluessel: (steuerjahr: j, person: person), beratung: beratung),
        ]);
    const selbst = (beratung: false, frueher: false);

    test('die eigene Angabe geht vor, ohne jede Angabe gilt „selbst“', () {
      expect(fuer(2028, const []), selbst);
      expect(fuer(2028, [(2028, p1, null)]), selbst);
      expect(fuer(2028, [(2028, p1, false), (2027, p1, true)]), selbst);
      expect(fuer(2028, [(2027, p1, false), (2028, p1, true)]),
          (beratung: true, frueher: false));
    });

    test('sonst gilt die letzte frühere, gleich in welcher Folge sie stehen', () {
      final angaben = [(2024, p1, false), (2025, p1, true), (2026, p1, null), (2028, p1, null)];
      for (final folge in [angaben, angaben.reversed.toList()]) {
        expect(fuer(2028, folge), (beratung: true, frueher: true));
        expect(fuer(2025, folge), (beratung: true, frueher: false));
        expect(fuer(2024, folge), selbst);
      }
      final abgeloest = [...angaben, (2027, p1, false)];
      expect(fuer(2028, abgeloest), (beratung: false, frueher: true));
    });

    test('spätere Jahre und andere Personen zählen nicht', () {
      expect(
        fuer(2027, [(2028, p1, true), (2026, p2, true), (2026, Belegperson.gemeinsam, true)]),
        selbst,
      );
    });
  });

  group('Bescheid und Zahlung', () {
    test('Bekanntgabe und Ende der Einspruchsfrist', () {
      for (final (vom, k, ende) in [
        (datum(2026, 12, 28), datum(2027, 1, 4), datum(2027, 2, 4)),
        (datum(2027, 3, 22), datum(2027, 3, 30), datum(2027, 4, 30)),
        (datum(2027, 4, 27), datum(2027, 5, 3), datum(2027, 6, 3)),
        (datum(2027, 5, 5), datum(2027, 5, 10), datum(2027, 6, 10)),
        (datum(2027, 12, 27), datum(2027, 12, 31), datum(2028, 1, 31)),
        (datum(2027, 12, 28), datum(2028, 1, 3), datum(2028, 2, 3)),
        // Den 31.02. gibt es nicht – es zählt der letzte Tag im Februar.
        (datum(2028, 1, 27), datum(2028, 1, 31), datum(2028, 2, 29)),
      ]) {
        expect(bekanntgabe(vom), k);
        expect(einspruchsende(k), ende);
      }
      // Auch das Ende rückt auf den nächsten Werktag: 02.05.2027 ist ein Sonntag.
      expect(einspruchsende(datum(2027, 4, 2)), datum(2027, 5, 3));
    });

    test('ein eingetragener Zugang zählt nur, wenn er später liegt', () {
      final vom = datum(2027, 5, 5);
      DateTime mit(DateTime zugang) => bekanntgabe(vom, zugangAm: zugang);
      expect(mit(datum(2027, 5, 6)), datum(2027, 5, 10));
      expect(einspruchsende(mit(datum(2027, 5, 6))), datum(2027, 6, 10));
      expect(mit(datum(2027, 5, 10)), datum(2027, 5, 10));
      expect(mit(datum(2027, 5, 11)), datum(2027, 5, 11));
      // Ein Samstag bleibt stehen; erst das Ende der Frist rückt.
      expect(mit(datum(2027, 5, 15)), datum(2027, 5, 15));
      expect(einspruchsende(datum(2027, 5, 15)), datum(2027, 6, 15));
      expect(mit(DateTime(2027, 5, 11, 8)), datum(2027, 5, 11));
    });

    test('Zahlungsfrist nur bei einer Nachzahlung', () {
      final ende = datum(2027, 6, 10);
      final laut = datum(2027, 6, 14);
      DateTime? mit(double ergebnis, [DateTime? zahlbarBis]) =>
          zahlungsfrist(ergebnis: ergebnis, einspruchsende: ende, zahlbarBis: zahlbarBis);
      expect(mit(-0.01), ende);
      expect(mit(-450, laut), laut);
      for (final ergebnis in [0.0, -0.0, 0.01, 790.0]) {
        expect(mit(ergebnis), isNull);
        expect(mit(ergebnis, laut), isNull);
      }
    });

    test('überschritten ist eine Frist erst am Folgetag', () {
      final frist = datum(2027, 8, 2);
      expect(ueberschritten(frist, datum(2027, 8, 1)), isFalse);
      expect(ueberschritten(frist, frist), isFalse);
      expect(ueberschritten(frist, DateTime(2027, 8, 2, 23, 59)), isFalse);
      expect(ueberschritten(frist, datum(2027, 8, 3)), isTrue);
    });

    test('ein Bescheid darf höchstens sieben Tage in der Zukunft liegen', () {
      expect(bescheidHoechstensTageVoraus, 7);
      expect(fehlerBescheidZukunft, 'Das Datum liegt mehr als 7 Tage in der Zukunft');
    });
  });
}
