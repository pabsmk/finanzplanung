// Wiedererkennung beim Einlesen: offene Zeilen, übernommene, erledigte und
// entfernte Umsätze, geänderte Banktexte und die Gültigkeit des Verlaufs.
import 'dart:math';

import 'package:finanzplanung/domain/kontoimport/kontoimport.dart';
import 'package:finanzplanung/domain/kontoimport/wiedererkennung.dart';
import 'package:flutter_test/flutter_test.dart';

Umsatz _u(DateTime tag, String text, double betrag) =>
    Umsatz(buchungstag: tag, text: text, betrag: betrag);

Verlaufseintrag _eintrag(
  int id,
  Umsatz u, {
  String status = verlaufUebernommen,
  int kontoId = 1,
  int? buchungId,
  int? zahlungId,
}) =>
    (
      id: id,
      kontoId: kontoId,
      importlaufId: null,
      buchungstag: u.buchungstag,
      text: u.text,
      betrag: u.betrag,
      status: status,
      buchungId: buchungId,
      zahlungId: zahlungId,
    );

/// Die Texte einer Liste von Umsätzen – zum Vergleichen.
List<String> _texte(List<Umsatz> umsaetze) => [for (final u in umsaetze) u.text];

void main() {
  DateTime tag(int t, [int monat = 11]) => DateTime.utc(2026, monat, t);

  // Datei A: drei Umsätze auf dem Girokonto.
  List<Umsatz> dateiA() => [
        _u(tag(16), 'BAECKEREI KORN', -6.80),
        _u(tag(17), 'TANKSTELLE 0815', -58.20),
        _u(tag(17), 'RUECKLASTSCHRIFT', 29.90),
      ];

  test('dieselbe Datei zweimal, dann nach Übernehmen und Entfernen', () {
    final erste = einzulesendeUmsaetze(umsaetze: dateiA(), offen: [], verlauf: []);
    expect(_texte(erste.neu), ['BAECKEREI KORN', 'TANKSTELLE 0815', 'RUECKLASTSCHRIFT']);
    expect((erste.inListe, erste.frueher), (0, 0));
    expect(erste.frueherEntfernt, isEmpty);

    final offen = dateiA();
    final zweite = einzulesendeUmsaetze(umsaetze: dateiA(), offen: offen, verlauf: []);
    expect(zweite.neu, isEmpty);
    expect((zweite.inListe, zweite.frueher), (3, 0));

    // Die Bäckerei ist übernommen, die Tankstelle entfernt, die
    // Rücklastschrift steht noch in der Liste.
    final dritte = dateiA();
    final w = einzulesendeUmsaetze(
      umsaetze: dritte,
      offen: [offen[2]],
      verlauf: [
        _eintrag(11, offen[0], buchungId: 4),
        _eintrag(12, offen[1], status: verlaufEntfernt),
      ],
    );
    expect(w.neu, isEmpty);
    expect((w.inListe, w.frueher), (1, 2));
    expect(w.frueherEntfernt, hasLength(1));
    expect(identical(w.frueherEntfernt.single.umsatz, dritte[1]), isTrue);
    expect(w.frueherEntfernt.single.verlaufId, 12);
    expect(w.inListe + w.frueher + w.neu.length, dritte.length);
  });

  test('überlappende Dateien: der März ist schon verarbeitet, der April neu', () {
    final export1 = [
      for (var t = 1; t <= 31; t++) _u(tag(t, 3), 'Umsatz März $t', -10.0 - t),
      for (var t = 1; t <= 9; t++) _u(tag(t, 3), 'Zweiter Umsatz März $t', 100.0 + t),
    ];
    expect(export1, hasLength(40));
    // 38 übernommen, 2 entfernt (der 3. und der 15. März).
    final verlauf = [
      for (final (i, u) in export1.indexed)
        _eintrag(
          i + 1,
          u,
          status: (i == 2 || i == 14) ? verlaufEntfernt : verlaufUebernommen,
          buchungId: i + 100,
        ),
    ];
    final export2 = [
      for (var t = 15; t <= 31; t++) _u(tag(t, 3), 'Umsatz März $t', -10.0 - t),
      _u(tag(1, 3), 'Zweiter Umsatz März 1', 101.0),
      for (var t = 1; t <= 12; t++) _u(tag(t, 4), 'Umsatz April $t', -20.0 - t),
    ];
    expect(export2, hasLength(30));

    final w = einzulesendeUmsaetze(umsaetze: export2, offen: [], verlauf: verlauf);
    expect(w.neu, hasLength(12));
    expect(w.neu.every((u) => u.buchungstag.month == 4), isTrue);
    expect((w.inListe, w.frueher), (0, 18));
    expect(w.frueherEntfernt, hasLength(1));
    expect(w.frueherEntfernt.single.umsatz.text, 'Umsatz März 15');
    expect(w.frueherEntfernt.single.verlaufId, 15);
    expect(w.inListe + w.frueher + w.neu.length, export2.length);
  });

  test('nur offene Zeilen mit gleichen Texten: dasselbe wie neueUmsaetze', () {
    final zufall = Random(4711);
    for (var fall = 0; fall < 200; fall++) {
      Umsatz zufaellig() => _u(
            tag(1 + zufall.nextInt(3)),
            'REWE SAGT DANKE',
            [-12.5, 3.0, -7.25][zufall.nextInt(3)],
          );
      final d = [for (var i = zufall.nextInt(12); i > 0; i--) zufaellig()];
      final o = [for (var i = zufall.nextInt(12); i > 0; i--) zufaellig()];
      final w = einzulesendeUmsaetze(umsaetze: d, offen: o, verlauf: []);
      final erwartet = neueUmsaetze(d, o);
      expect(w.neu, hasLength(erwartet.length), reason: 'Fall $fall');
      for (final (i, u) in w.neu.indexed) {
        expect(identical(u, erwartet[i]), isTrue, reason: 'Fall $fall, Umsatz $i');
      }
      expect(w.inListe, d.length - erwartet.length, reason: 'Fall $fall');
    }
  });

  test('geänderter Banktext wird über gemeinsame Wörter wiedererkannt', () {
    final rewe = _u(tag(3, 12), 'REWE SAGT DANKE 1203', -23.45);
    final geteilt = einzulesendeUmsaetze(
      umsaetze: [rewe],
      offen: [],
      verlauf: [
        _eintrag(1, _u(tag(3, 12), 'KARTENZAHLUNG REWE 1203', -23.45), buchungId: 410),
      ],
    );
    expect(geteilt.neu, isEmpty);
    expect(geteilt.frueher, 1);

    final baeckerei = _u(tag(4, 12), 'BAECKEREI MUELLER', -6.80);
    final kiosk = _u(tag(4, 12), 'KIOSK AM ECK', -6.80);
    final w = einzulesendeUmsaetze(
      umsaetze: [kiosk, baeckerei],
      offen: [_u(tag(4, 12), 'BAECKEREI MUELLER SAGT DANKE', -6.80)],
      verlauf: [],
    );
    expect(w.neu, hasLength(1));
    expect(identical(w.neu.single, kiosk), isTrue);
    expect(w.inListe, 1);
  });

  test('zwei gleiche Käufe, einer übernommen: einer bleibt neu', () {
    final kauf = _u(tag(6, 3), 'Bäckerei Korn', -3.50);
    final zweiter = _u(tag(6, 3), 'Bäckerei Korn', -3.50);
    final w = einzulesendeUmsaetze(
      umsaetze: [kauf, zweiter],
      offen: [],
      verlauf: [_eintrag(1, kauf, buchungId: 7)],
    );
    expect(w.neu, hasLength(1));
    expect(identical(w.neu.single, zweiter), isTrue);
    expect(w.frueher, 1);
  });

  test('offene Zeilen gehen entfernten Einträgen vor', () {
    final u = _u(tag(9), 'STADTWERKE ABSCHLAG', -95.0);
    final w = einzulesendeUmsaetze(
      umsaetze: [u],
      offen: [_u(tag(9), 'Lastschrift Strom', -95.0)],
      verlauf: [
        _eintrag(3, _u(tag(9), 'Abschlag Gas', -95.0), status: verlaufEntfernt),
      ],
    );
    expect((w.neu.length, w.inListe, w.frueher, w.frueherEntfernt.length), (0, 1, 0, 0));
  });

  test('bei gleicher Überdeckung der frühere Umsatz, ohne Überdeckung der erste freie', () {
    final a = _u(tag(10), 'REWE Filiale Nord', -12.0);
    final b = _u(tag(10), 'REWE Filiale Süd', -12.0);
    final gleich = einzulesendeUmsaetze(
      umsaetze: [a, b],
      offen: [_u(tag(10), 'REWE Markt', -12.0)],
      verlauf: [],
    );
    expect(identical(gleich.neu.single, b), isTrue);

    final c = _u(tag(10), 'Kino', -12.0);
    final d = _u(tag(10), 'Theater', -12.0);
    final ohne = einzulesendeUmsaetze(
      umsaetze: [c, d],
      offen: [_u(tag(10), 'Konzert', -12.0)],
      verlauf: [],
    );
    expect(identical(ohne.neu.single, d), isTrue);
  });

  test('Eingang und Abbuchung über denselben Betrag sind verschiedene Gruppen', () {
    final ab = _u(tag(12), 'Bäckerei', -6.80);
    final ein = _u(tag(12), 'Erstattung', 6.80);
    final w = einzulesendeUmsaetze(
      umsaetze: [ab],
      offen: [ein],
      verlauf: [],
    );
    expect(identical(w.neu.single, ab), isTrue);
    expect(w.inListe, 0);
  });

  test('Wörter eines Texts', () {
    expect(woerter('REWE SAGT-DANKE/1203 Müller'), {'rewe', 'sagt', 'danke', '1203', 'müller'});
    expect(woerter('  '), isEmpty);
  });

  group('gültige Einträge', () {
    final umsatz = _u(tag(16), 'BAECKEREI KORN', -6.80);

    test('entfernt, gelöscht, anderes Konto, Konto aus der Umstellung, ohne Verweis', () {
      final entfernt = _eintrag(1, umsatz, status: verlaufEntfernt);
      final geloescht = _eintrag(2, umsatz, buchungId: 99);
      final anderesKonto = _eintrag(3, umsatz, buchungId: 20);
      final ausUmstellung = _eintrag(4, umsatz, buchungId: 30);
      final ohneVerweis = _eintrag(5, umsatz);
      final unbekannt = _eintrag(6, umsatz, status: 'anders', buchungId: 10);
      final passend = _eintrag(7, umsatz, buchungId: 10);
      final buchungen = <Bewegungskonto>[
        (id: 10, kontoId: 1),
        (id: 20, kontoId: 2),
        (id: 30, kontoId: null),
      ];
      final alle = [
        entfernt,
        geloescht,
        anderesKonto,
        ausUmstellung,
        ohneVerweis,
        unbekannt,
        passend,
      ];

      expect(
        gueltigeEintraege(eintraege: alle, buchungen: buchungen, zahlungen: [], bestandId: 1)
            .map((e) => e.id),
        [1, 4, 7],
      );
      // Ohne Konto aus der Umstellung gehört eine Buchung ohne Konto zu keinem.
      expect(
        gueltigeEintraege(eintraege: alle, buchungen: buchungen, zahlungen: [], bestandId: null)
            .map((e) => e.id),
        [1, 7],
      );
    });

    test('eine gelöschte Buchung macht den Umsatz wieder neu', () {
      final eintrag = _eintrag(1, umsatz, buchungId: 4711);
      final gueltig = gueltigeEintraege(
        eintraege: [eintrag],
        buchungen: [(id: 4712, kontoId: 1)],
        zahlungen: [],
        bestandId: 1,
      );
      expect(gueltig, isEmpty);
      final datei = [_u(tag(16), 'BAECKEREI KORN', -6.80)];
      final w = einzulesendeUmsaetze(umsaetze: datei, offen: [], verlauf: gueltig);
      expect(identical(w.neu.single, datei.single), isTrue);
      expect(w.frueher, 0);
    });

    test('eine erledigte Zahlung gilt, solange sie besteht und auf dem Konto bleibt', () {
      final eintrag = _eintrag(1, umsatz, status: verlaufErledigt, kontoId: 2, zahlungId: 8);
      List<int> gueltig(List<Bewegungskonto> zahlungen) => [
            for (final e in gueltigeEintraege(
              eintraege: [eintrag],
              buchungen: [(id: 8, kontoId: 2)],
              zahlungen: zahlungen,
              bestandId: 1,
            ))
              e.id,
          ];
      expect(gueltig([(id: 8, kontoId: 2)]), [1]);
      expect(gueltig([(id: 8, kontoId: 1)]), isEmpty);
      expect(gueltig([(id: 8, kontoId: null)]), isEmpty);
      expect(gueltig([]), isEmpty);
    });
  });

  test('neue und früher entfernte Umsätze sind dieselben Objekte wie in der Datei', () {
    final d = [
      ...dateiA(),
      _u(tag(18), 'REWE SAGT DANKE 1203', -23.45),
    ];
    final w = einzulesendeUmsaetze(
      umsaetze: d,
      offen: [_u(tag(18), 'KARTENZAHLUNG REWE 1203', -23.45)],
      verlauf: [_eintrag(5, _u(tag(17), 'TANKSTELLE 0815', -58.20), status: verlaufEntfernt)],
    );
    expect(w.neu, hasLength(2));
    for (final u in w.neu) {
      expect(d.any((x) => identical(x, u)), isTrue);
    }
    expect(identical(w.neu[0], d[0]), isTrue);
    expect(identical(w.neu[1], d[2]), isTrue);
    expect(identical(w.frueherEntfernt.single.umsatz, d[1]), isTrue);
    expect((w.inListe, w.frueher), (1, 1));
  });
}
