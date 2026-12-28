import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/termine/termine.dart' show Dringlichkeit, Terminart;
import 'package:flutter_test/flutter_test.dart';

import 'vergleichshaushalte.dart';

/// Eine gewollte Abweichung von den gespeicherten Werten: an welcher Stelle, was
/// dort stand und was jetzt genau dort steht. Tritt sie nicht ein, scheitert der
/// Test ebenfalls.
typedef ErlaubteAbweichung = ({
  String haushalt,
  String stichtag,

  /// Bereich und Feld, wie [_felder] sie nennt.
  String feld,
  Object? alt,
  Object? neu,
});

/// Steht als alter oder neuer Wert für ein Feld, das es nicht gibt.
const _fehlt = '(fehlt)';

const _erlaubt = <ErlaubteAbweichung>[
  // Ein Zeitraum bis zum Monatsletzten: Auch die Frist läuft bis zum Monatsletzten.
  (
    haushalt: 'Ende im Februar',
    stichtag: '2026-12-03',
    feld: 'Nebenkosten › Zugang bis',
    alt: '2028-02-28',
    neu: '2028-02-29',
  ),
  (
    haushalt: 'Ende im Februar',
    stichtag: '2027-03-15',
    feld: 'Nebenkosten › Zugang bis',
    alt: '2028-02-28',
    neu: '2028-02-29',
  ),
  // Die Einwendungsfrist endet am Samstag, 01.01.2028: Der Tag bleibt, überfällig
  // ist sie erst nach dem nächsten Werktag.
  (
    haushalt: 'verspäteter Zugang',
    stichtag: '2026-12-03',
    feld: 'Termine, roh › Termine › einwendungsfrist |  | 2028-01-01 | 2028-01-01 › '
        'Toleranz in Tagen',
    alt: 0,
    neu: 2,
  ),
  (
    haushalt: 'verspäteter Zugang',
    stichtag: '2026-12-03',
    feld: 'Termine › Termine › einwendungsfrist |  | 2028-01-01 | 2028-01-01 › '
        'Toleranz in Tagen',
    alt: 0,
    neu: 2,
  ),
  (
    haushalt: 'verspäteter Zugang',
    stichtag: '2027-03-15',
    feld: 'Termine, roh › Termine › einwendungsfrist |  | 2028-01-01 | 2028-01-01 › '
        'Toleranz in Tagen',
    alt: 0,
    neu: 2,
  ),
  (
    haushalt: 'verspäteter Zugang',
    stichtag: '2027-03-15',
    feld: 'Termine › Termine › einwendungsfrist |  | 2028-01-01 | 2028-01-01 › '
        'Toleranz in Tagen',
    alt: 0,
    neu: 2,
  ),
  // Die Abrechnung 2025 umfasst die erste Ablesung. Deren Verbrauch zählt ab dem
  // Anfang der Abrechnung: 812,4 − 768,9 m³ wie dort, in 364 Tagen, zu 4,20 € je m³
  // und 96 € im Jahr.
  (
    haushalt: 'Tausch am letzten Tag',
    stichtag: '2026-12-03',
    feld: 'Zähler, Ablesungen › 2 › 2025-12-31 › Verbrauch',
    alt: null,
    neu: 43.5,
  ),
  (
    haushalt: 'Tausch am letzten Tag',
    stichtag: '2026-12-03',
    feld: 'Zähler, Ablesungen › 2 › 2025-12-31 › Tage',
    alt: null,
    neu: 364,
  ),
  (
    haushalt: 'Tausch am letzten Tag',
    stichtag: '2026-12-03',
    feld: 'Zähler, Ablesungen › 2 › 2025-12-31 › Verbrauch je Tag',
    alt: null,
    neu: 0.11950549450549451,
  ),
  (
    haushalt: 'Tausch am letzten Tag',
    stichtag: '2026-12-03',
    feld: 'Zähler, Ablesungen › 2 › 2025-12-31 › Verbrauchskosten',
    alt: null,
    neu: 182.70000000000002,
  ),
  (
    haushalt: 'Tausch am letzten Tag',
    stichtag: '2026-12-03',
    feld: 'Zähler, Ablesungen › 2 › 2025-12-31 › feste Kosten',
    alt: null,
    neu: 95.73698630136987,
  ),
  (
    haushalt: 'Tausch am letzten Tag',
    stichtag: '2026-12-03',
    feld: 'Zähler, Ablesungen › 2 › 2025-12-31 › Kosten gesamt',
    alt: null,
    neu: 278.43698630136987,
  ),
  (
    haushalt: 'Tausch am letzten Tag',
    stichtag: '2027-03-15',
    feld: 'Zähler, Ablesungen › 2 › 2025-12-31 › Verbrauch',
    alt: null,
    neu: 43.5,
  ),
  (
    haushalt: 'Tausch am letzten Tag',
    stichtag: '2027-03-15',
    feld: 'Zähler, Ablesungen › 2 › 2025-12-31 › Tage',
    alt: null,
    neu: 364,
  ),
  (
    haushalt: 'Tausch am letzten Tag',
    stichtag: '2027-03-15',
    feld: 'Zähler, Ablesungen › 2 › 2025-12-31 › Verbrauch je Tag',
    alt: null,
    neu: 0.11950549450549451,
  ),
  (
    haushalt: 'Tausch am letzten Tag',
    stichtag: '2027-03-15',
    feld: 'Zähler, Ablesungen › 2 › 2025-12-31 › Verbrauchskosten',
    alt: null,
    neu: 182.70000000000002,
  ),
  (
    haushalt: 'Tausch am letzten Tag',
    stichtag: '2027-03-15',
    feld: 'Zähler, Ablesungen › 2 › 2025-12-31 › feste Kosten',
    alt: null,
    neu: 95.73698630136987,
  ),
  (
    haushalt: 'Tausch am letzten Tag',
    stichtag: '2027-03-15',
    feld: 'Zähler, Ablesungen › 2 › 2025-12-31 › Kosten gesamt',
    alt: null,
    neu: 278.43698630136987,
  ),
];

/// Die Terminarten, die es beim Festhalten der Werte noch nicht gab.
const _neueArten = {
  Terminart.abrechnungszugang,
  Terminart.beschlussPruefen,
  Terminart.abrechnungsjahrEndet,
  Terminart.jahresrechnungErwartet,
};

bool _istNeu(Object? termin) => _neueArten.any((a) => '$termin'.startsWith('${a.name} | '));

/// So viele überfällige oder dringende Termine neuer Art stehen in der
/// Terminliste: je Stichtag im Beispiel der Mappe und in dem alten Stand.
const _neueDringende = {
  ('Beispiel der Mappe', '2026-12-03'): 4,
  ('Beispiel der Mappe', '2027-03-15'): 2,
  ('derselbe, alt', '2026-12-03'): 2,
  ('derselbe, alt', '2027-03-15'): 1,
};

/// Die [werte] ohne die Termine neuer Art: in den Listen, ihren Zählern, den
/// Erinnerungen und dem Hinweis der Startseite. Ein Termin bisheriger Art, der
/// fehlt oder an einem anderen Tag steht, bleibt eine Abweichung.
Map<String, Object?> _ohneNeueArten(Map<String, Object?> werte) {
  Map<String, Object?> ohneNeue(Map<String, Object?> termine) => {
        for (final MapEntry(key: name, value: termin) in termine.entries)
          if (!_istNeu(name)) name: termin,
      };

  final ergebnis = {...werte};
  for (final bereich in const ['Termine, roh', 'Termine']) {
    final liste = werte[bereich]! as Map<String, Object?>;
    final termine = liste['Termine']! as Map<String, Object?>;
    final neu = {
      for (final d in Dringlichkeit.values)
        d.name: termine.entries
            .where((t) => _istNeu(t.key) && (t.value! as Map)['Dringlichkeit'] == d.name)
            .length,
    };
    final jetztDringend = neu['ueberfaellig']! + neu['dringend']!;
    ergebnis[bereich] = {
      ...liste,
      'Termine': ohneNeue(termine),
      'je Dringlichkeit': {
        for (final MapEntry(key: name, value: anzahl)
            in (liste['je Dringlichkeit']! as Map<String, Object?>).entries)
          name: (anzahl! as int) - neu[name]!,
      },
      'dringend': (liste['dringend']! as int) - jetztDringend,
      'bald': (liste['bald']! as int) - neu['bald']!,
      'geplant': (liste['geplant']! as int) - neu['geplant']!,
    };
    if (bereich == 'Termine') {
      final startseite = werte['Startseite']! as Map<String, Object?>;
      ergebnis['Startseite'] = {
        ...startseite,
        'dringende Termine': (startseite['dringende Termine']! as int) - jetztDringend,
      };
    }
  }
  for (final bereich in const ['Termine, noch offen', 'Termine, zum Vormerken']) {
    ergebnis[bereich] = ohneNeue(werte[bereich]! as Map<String, Object?>);
  }
  final plan = werte['Termine, Erinnerungen']! as Map<String, Object?>;
  ergebnis['Termine, Erinnerungen'] = {
    for (final MapEntry(key: zeitpunkt, value: erinnerung) in plan.entries)
      if (erinnerung! as Map<String, Object?> case final e)
        if (ohneNeue(e['Termine']! as Map<String, Object?>) case final termine
            when termine.isNotEmpty)
          zeitpunkt: {...e, 'Termine': termine},
  };
  return ergebnis;
}

/// Alle Werte in [wert] mit ihrer Stelle, etwa „Zähler › 2 › Status“. Jeder Wert
/// steht als JSON-Text da: So unterscheiden sich auch 5 und 5,0 oder 0 und –0.
/// Leere Listen und Gruppen zählen selbst als Wert.
Map<String, String> _felder(Object? wert, [String stelle = '']) {
  String unter(Object name) => stelle.isEmpty ? '$name' : '$stelle › $name';
  return switch (wert) {
    Map() when wert.isNotEmpty => {
        for (final e in wert.entries) ..._felder(e.value, unter(e.key as Object)),
      },
    List() when wert.isNotEmpty => {
        for (final (i, w) in wert.indexed) ..._felder(w, unter(i + 1)),
      },
    _ => {stelle: jsonEncode(wert)},
  };
}

/// Wo gemeinsame Einträge von [alt] und [neu] in anderer Folge stehen, etwa zwei
/// Termine desselben Tages: je Gruppe der erste Platz, an dem es abweicht, mit den
/// Namen dort. Neue und fehlende Einträge zählen hier nicht, sie stehen schon für
/// sich.
Map<String, (String, String)> _folgen(Object? alt, Object? neu, [String stelle = '']) {
  if (alt is List && neu is List) {
    return _folgen(alt.asMap(), neu.asMap(), stelle);
  }
  if (alt is! Map || neu is! Map) return const {};
  String unter(Object? name) {
    final teil = alt.keys.first is int ? '${(name! as int) + 1}' : '$name';
    return stelle.isEmpty ? teil : '$stelle › $teil';
  }

  final vorher = alt.keys.where(neu.containsKey).toList();
  final jetzt = neu.keys.where(alt.containsKey).toList();
  final platz = [
    for (var i = 0; i < vorher.length; i++)
      if (vorher[i] != jetzt[i]) i,
  ].firstOrNull;
  return {
    if (platz != null)
      '$stelle, Reihenfolge': (jsonEncode(vorher[platz]), jsonEncode(jetzt[platz])),
    for (final name in vorher) ..._folgen(alt[name], neu[name], unter(name)),
  };
}

/// Was sich zwischen [alt] und [neu] unterscheidet, auch in der Reihenfolge, ohne
/// genau die Abweichungen aus [erlaubt]; dazu jede erlaubte, die nicht eintritt.
List<String> _unterschiede(
  Object? alt,
  Object? neu, {
  Iterable<ErlaubteAbweichung> erlaubt = const [],
}) {
  final vorher = _felder(alt);
  final jetzt = _felder(neu);
  final fehlt = jsonEncode(_fehlt);
  final offen = {
    for (final feld in {...vorher.keys, ...jetzt.keys})
      if (vorher[feld] != jetzt[feld]) feld: (vorher[feld] ?? fehlt, jetzt[feld] ?? fehlt),
    ..._folgen(alt, neu),
  };
  final nichtEingetreten = <String>[];
  for (final e in erlaubt) {
    if (offen[e.feld] == (jsonEncode(e.alt), jsonEncode(e.neu))) {
      offen.remove(e.feld);
    } else {
      nichtEingetreten.add('${e.feld}: erlaubt war ${e.alt} → ${e.neu}, das tritt nicht ein');
    }
  }
  return [
    for (final MapEntry(key: feld, value: (a, n)) in offen.entries) '$feld: $a → $n',
    ...nichtEingetreten,
  ];
}

Vergleichshaushalt _haushalt(String name) =>
    vergleichshaushalte.singleWhere((h) => h.name == name);

void main() {
  final gespeichert = jsonDecode(File('test/fixtures/vergleichswerte.json').readAsStringSync())
      as Map<String, dynamic>;
  late Directory ordner;

  setUp(() => ordner = Directory.systemTemp.createTempSync('finanzplanung_vergleich'));
  tearDown(() => ordner.deleteSync(recursive: true));

  Future<T> mit<T>(
    Vergleichshaushalt haushalt,
    DateTime stichtag,
    Future<T> Function(AppDatenbank db) tu,
  ) async {
    final db = await oeffneHaushalt(haushalt, ordner, stichtag: stichtag);
    try {
      return await tu(db);
    } finally {
      await db.close();
    }
  }

  group('Die Werte sind genau die vom Stand vor dem Umbau:', () {
    for (final haushalt in vergleichshaushalte) {
      for (final stichtag in vergleichsstichtage) {
        final tag = stichtagname(stichtag);
        test('${haushalt.name}, $tag', timeout: const Timeout(Duration(minutes: 2)), () async {
          final fehler = <String>[];
          final werte = await mit(
            haushalt,
            stichtag,
            (db) => leseWerte(db, stichtag, beiFehler: (b, f) => fehler.add('$b: $f')),
          );
          if (_neueDringende[(haushalt.name, tag)] case final anzahl?) {
            final alt = (gespeichert[haushalt.name] as Map<String, dynamic>)[tag] as Map;
            expect(
              (werte['Startseite']! as Map)['dringende Termine'],
              (alt['Startseite'] as Map)['dringende Termine'] + anzahl,
            );
          }
          final unterschiede = _unterschiede(
            (gespeichert[haushalt.name] as Map<String, dynamic>)[tag],
            _ohneNeueArten(werte),
            erlaubt: _erlaubt.where((e) => e.haushalt == haushalt.name && e.stichtag == tag),
          );
          if (unterschiede.isEmpty) return;
          fail([
            '${haushalt.name}, Stichtag $tag, ${unterschiede.length} Abweichungen (alt → neu):',
            ...unterschiede.map((u) => '  $u'),
            if (fehler.isNotEmpty) 'Fehler der Anbieter:',
            ...fehler.map((f) => '  $f'),
          ].join('\n'));
        });
      }
    }

    test('Die Datei kennt genau diese Haushalte und Stichtage', () {
      expect(gespeichert.keys, [for (final h in vergleichshaushalte) h.name]);
      for (final MapEntry(key: name, value: jeStichtag) in gespeichert.entries) {
        expect((jeStichtag as Map).keys, vergleichsstichtage.map(stichtagname), reason: name);
      }
    });

    test('Kein gespeicherter Bereich ist ein Fehler', () {
      expect(_felder(gespeichert).values, isNot(contains(jsonEncode(fehlerwert))));
    });

    test('Jede erlaubte Abweichung nennt einen Haushalt und Stichtag, die es gibt', () {
      for (final e in _erlaubt) {
        expect(vergleichshaushalte.map((h) => h.name), contains(e.haushalt));
        expect(vergleichsstichtage.map(stichtagname), contains(e.stichtag));
      }
    });
  });

  group('Von Hand gerechnet:', () {
    int cent(Object? betrag) => ((betrag! as num) * 100).round();

    /// Liest die Nebenkosten des Haushalts und prüft die Beträge auf den Cent.
    Future<Map<String, Object?>> pruefe(
      Vergleichshaushalt haushalt, {
      required Map<String, double> betraege,
      Map<String, double> anteile = const {},
    }) async {
      final stichtag = vergleichsstichtage.first;
      final werte = await mit(
        haushalt,
        stichtag,
        (db) => leseWerte(db, stichtag, nur: {'Nebenkosten', 'Positionen', '§ 35a'}),
      );
      final nebenkosten = werte['Nebenkosten']! as Map<String, Object?>;
      for (final MapEntry(key: feld, value: betrag) in betraege.entries) {
        expect(cent(nebenkosten[feld]), cent(betrag), reason: '$feld: ${nebenkosten[feld]}');
      }
      final positionen = (werte['Positionen']! as Map<String, Object?>).values;
      expect(
        {
          for (final p in positionen.cast<Map<String, Object?>>())
            if (anteile.isNotEmpty) p['Kostenart']: cent(p['eigener Anteil']),
        },
        anteile.map((kostenart, betrag) => MapEntry(kostenart, cent(betrag))),
      );
      return werte;
    }

    test('kleiner Haushalt zur Miete', () async {
      final werte = await pruefe(
        _haushalt('kleiner Haushalt'),
        betraege: {
          'Kosten des Hauses': 14223.62,
          'Kosten gesamt': 2464.31,
          'herausgerechnet': 262.50,
          'abrechenbar': 2201.81,
          'Vorauszahlungen': 1920,
          'Ergebnis': -281.81,
          'Ergebnis ohne Herausrechnen': -544.31,
          'rechnerische Vorauszahlung': 185,
          '§ 35a haushaltsnah': 314,
          '§ 35a Handwerker': 64.04,
          'Ermäßigung nach § 35a': 75.61,
        },
        anteile: {
          'Grundsteuer': 392.50,
          'Wasser und Abwasser': 520,
          'Hausreinigung': 314,
          'Schornsteinreinigung': 64.04,
          'Verwaltung': 262.50,
          'Heizung': 911.27,
        },
      );
      expect(werte['Nebenkosten'], containsPair('Monate', 12));
      expect(werte['Nebenkosten'], containsPair('Zugang bis', '2026-12-31'));
      expect(werte['Nebenkosten'], containsPair('Einwendungen bis', '2027-10-15'));
      expect(werte['§ 35a'], containsPair('festgehalten am', '2026-11-20'));
      expect(werte['§ 35a'], containsPair('Abweichungen', isEmpty));
    });

    test('kleiner Haushalt als Eigenheim', () async {
      final werte = await pruefe(
        _haushalt('kleiner Haushalt als Eigenheim'),
        betraege: {
          'Kosten gesamt': 14223.62,
          'abrechenbar': 14223.62,
          'Vorauszahlungen': 1920,
          'Ergebnis': -12303.62,
          '§ 35a haushaltsnah': 2560,
          '§ 35a Handwerker': 512.35,
          'Ermäßigung nach § 35a': 614.47,
        },
      );
      expect(werte['Nebenkosten'], containsPair('Zugang bis', isNull));
      expect(werte['Nebenkosten'], containsPair('Einwendungen bis', isNull));
    });

    test('kleiner Haushalt ohne Eckdaten', () async {
      final werte = await pruefe(
        _haushalt('kleiner Haushalt ohne Eckdaten'),
        betraege: {
          'Kosten gesamt': 8463.62,
          'abrechenbar': 6363.62,
          'Vorauszahlungen': 0,
          'Ergebnis': -6363.62,
          '§ 35a haushaltsnah': 0,
          '§ 35a Handwerker': 512.35,
          'Ermäßigung nach § 35a': 102.47,
        },
      );
      expect(werte['Nebenkosten'], containsPair('Eckdaten eingetragen', false));
      expect(werte['Nebenkosten'], containsPair('Zugang bis', isNull));
    });

    test('Beispiel der Mappe', () async {
      final werte = await pruefe(
        _haushalt('Beispiel der Mappe'),
        betraege: {
          'Kosten des Hauses': 26174,
          'Kosten gesamt': 4742.25,
          'abrechenbar': 4322.25,
          'Vorauszahlungen': 4080,
          'Ergebnis': -242.25,
          'Ergebnis ohne Herausrechnen': -662.25,
          'rechnerische Vorauszahlung': 365,
          '§ 35a haushaltsnah': 765,
          '§ 35a Handwerker': 120,
          'Ermäßigung nach § 35a': 177,
        },
      );
      expect(werte['Positionen'], hasLength(16));
    });

    test('Kostenarten ohne Eckdaten: nach Personen der volle Betrag, nach Fläche nichts',
        () async {
      await pruefe(
        (
          name: 'zwei Kostenarten ohne Eckdaten',
          stand: 22,
          anweisungen: [
            'DELETE FROM nebenkosteneckdaten',
            'DELETE FROM nebenkostenpositionen',
            '''
INSERT INTO nebenkostenpositionen (id, kostenart, umlagefaehig, schluessel, kosten_haus)
  VALUES (1, 'Müllabfuhr', 1, 'Personen', 240.0), (2, 'Grundsteuer', 1, 'Wohnfläche', 3200.0)''',
          ],
        ),
        betraege: {'Kosten gesamt': 240, 'Ergebnis': -240},
        anteile: {'Müllabfuhr': 240, 'Grundsteuer': 0},
      );
    });

    test('Zählertausch am letzten Tag des Abrechnungsjahres', () async {
      final stichtag = vergleichsstichtage.first;
      final werte = await mit(
        _haushalt('Tausch am letzten Tag'),
        stichtag,
        (db) => leseWerte(db, stichtag, nur: {'Zähler'}),
      );
      final kaltwasser = (werte['Zähler']! as Map<String, Object?>)['2']! as Map<String, Object?>;
      expect(kaltwasser['letzter Stand'], closeTo(911.6, 1e-9));
      expect(kaltwasser['Verbrauch seit Beginn'], closeTo(-708.2, 1e-9));
    });
  });

  group('Jeder Haushalt zeigt, wofür er da ist:', () {
    Future<Map<String, Object?>> lies(
      String name,
      Set<String> bereiche, {
      DateTime? stichtag,
    }) {
      final tag = stichtag ?? vergleichsstichtage.first;
      return mit(_haushalt(name), tag, (db) => leseWerte(db, tag, nur: bereiche));
    }

    /// Die Tage der Einwendungsfristen in einer Terminliste.
    List<String> einwendungen(Object? liste) => [
          for (final name in ((liste! as Map)['Termine'] as Map).keys.cast<String>())
            if (name.startsWith('einwendungsfrist | ')) name.split(' | ').last,
        ];

    test('Eine Einwendungsfrist gibt es nur zur Miete und mit Zugang', () async {
      for (final (name, tage) in [
        ('Beispiel der Mappe', ['2027-10-15']),
        ('Eigenheim', <String>[]),
        ('ohne Eckdaten', <String>[]),
        ('ohne Nebenkosten', <String>[]),
        ('ohne Zeitraum', <String>[]),
        ('Ende im Februar', <String>[]),
      ]) {
        final werte = await lies(name, {'Termine, roh', 'Termine'});
        expect(einwendungen(werte['Termine, roh']), tage, reason: name);
        expect(einwendungen(werte['Termine']), tage, reason: name);
      }
    });

    test('Die abgehakte Einwendungsfrist fehlt in der Terminliste', () async {
      final werte = await lies('abgehakte Einwendungsfrist', {'Termine, roh', 'Termine'});
      expect(einwendungen(werte['Termine, roh']), ['2027-10-15']);
      expect(einwendungen(werte['Termine']), isEmpty);
    });

    test('Krumme Größen: Anteile unter einem Cent, acht Monate, Zugang am letzten Tag', () async {
      final werte = await lies('krumme Größen', {'Nebenkosten', 'Positionen', 'Steuerjahr 2026'});
      final nebenkosten = werte['Nebenkosten']! as Map<String, Object?>;
      expect(nebenkosten, containsPair('Monate', 8));
      expect(nebenkosten, containsPair('Zugang', nebenkosten['Zugang bis']));
      expect(nebenkosten, containsPair('Frist', 'fristgerecht'));
      expect(nebenkosten, containsPair('über dem Vergleichswert', true));
      expect(nebenkosten['Kosten je m² und Monat'], lessThan(4.4 * 1.2));
      for (final MapEntry(key: nummer, value: position)
          in (werte['Positionen']! as Map<String, Object?>).entries) {
        final anteil = (position! as Map)['eigener Anteil'] as double;
        final glatt = (anteil * 100 - (anteil * 100).round()).abs() < 1e-6;
        // Verbrauch und unbekannter Schlüssel: der volle Betrag und nichts.
        expect(glatt, {'8', '9'}.contains(nummer), reason: '$nummer: $anteil');
      }
    });

    test('Endet die Abrechnung im Planjahr, belegt sie den Jahresabschluss vor', () async {
      const bereiche = {
        'Nebenkosten',
        'Startseite',
        'Jahresabschluss, Vorlage',
        'Jahresabschluss, Jahresübersicht',
      };
      var werte = await lies('Abrechnung des Planjahrs', bereiche);
      expect((werte['Jahresabschluss, Vorlage'] as Map)['Nebenkosten'], {
        'Betrag': closeTo(-242.25, 1e-9),
        'Stand': 'endgueltig',
      });
      final zeile =
          ((werte['Jahresabschluss, Jahresübersicht'] as Map)['Jahre'] as Map)['2026'] as Map;
      expect(zeile['laufend'], true);
      expect(zeile['Ergebnis der Nebenkosten'], closeTo(-242.25, 1e-9));

      werte = await lies('Kostenarten ohne Beträge', bereiche);
      expect(werte['Nebenkosten'], containsPair('Kosten fehlen', true));
      expect(werte['Startseite'], containsPair('Ergebnis der Nebenkosten', isNull));
      expect(
        (werte['Jahresabschluss, Vorlage'] as Map)['Nebenkosten'],
        {'Betrag': null, 'Stand': 'vorlaeufig'},
      );
    });

    test('Geht die Abrechnung am 01.01.2027 zu, ist sie einen Tag zu spät', () async {
      final werte = await lies('verspäteter Zugang', {'Nebenkosten', '§ 35a'});
      expect(werte['Nebenkosten'], containsPair('Frist', 'verspaetet'));
      // 20 % aus 765 € und 15 % aus 120 €, die Sätze von 2027.
      expect(werte['Nebenkosten'], containsPair('Ermäßigung nach § 35a', 171));
      expect(werte['§ 35a'], containsPair('festgehalten', true));
      expect(werte['§ 35a'], containsPair('Belege', isEmpty));
      expect(
        werte['§ 35a'],
        containsPair('ohne Beleg', {'haushaltsnah': 765, 'handwerker': 120}),
      );
    });

    /// Je Zähler ein Feld, nach seiner Nummer.
    Map<String, Object?> jeZaehler(Map<String, Object?> werte, String feld) => {
          for (final MapEntry(key: nummer, value: z)
              in (werte['Zähler']! as Map<String, Object?>).entries)
            nummer: (z! as Map)[feld],
        };

    test('Preiswechsel: fehlende Ablesungen, Sonderkündigung, Gutschriften am Rand', () async {
      const haushalt = 'Preiswechsel';
      final erster = await lies(haushalt, {'Zähler'});
      final zweiter = await lies(haushalt, {'Zähler'}, stichtag: vergleichsstichtage.last);
      Map<String, String> ablesung(String tag) =>
          {'Art': 'ablesungZumPreiswechsel', 'Tag': tag};
      Map<String, String> kuendigung(String tag) => {'Art': 'sonderkuendigung', 'Tag': tag};

      var termine = jeZaehler(erster, 'Termine aus Preisen');
      expect(termine['1'], [ablesung('2027-03-15'), kuendigung('2027-03-14')]);
      expect(termine['2'], [
        ablesung('2026-08-15'),
        ablesung('2027-04-01'),
        kuendigung('2027-03-31'),
      ]);
      // Am 01.10.2026 ist abgelesen, am 01.03.2027 wechselt der Anbieter.
      expect(termine['3'], [ablesung('2027-03-01')]);

      // Was am Stichtag schon gilt, lässt sich nicht mehr wegen der Erhöhung kündigen.
      termine = jeZaehler(zweiter, 'Termine aus Preisen');
      expect(termine['1'], [ablesung('2027-03-15')]);
      expect(jeZaehler(erster, 'Gutschriften')['3'], 15.4);
      // Acht Abschläge zu 35 € und vier zu 41,50 €.
      expect(jeZaehler(erster, 'Abschläge im Jahr')['2'], 446);
    });

    test('Die Zähler stehen in jedem Zustand, den die App kennt', () async {
      final werte =
          await lies('Zähler in jedem Zustand', {'Zähler', 'Zähler, Abrechnungen', 'Termine'});
      final status = jeZaehler(werte, 'Status');
      // Warmwasser hat keine Preise: Ohne Kosten und Abschläge gilt es als Guthaben.
      expect(status, {
        '1': 'guthaben',
        '2': 'ablesungFaellig',
        '3': 'nachzahlung',
        '4': 'ablesungFaellig',
        '5': 'guthaben',
        '6': 'nachbestellen',
        '7': 'vorratReicht',
        '8': 'keineAblesung',
        '9': 'ohnePrognose',
      });

      // Strom läuft seit 548 Tagen, das Abrechnungsjahr hatte 365.
      expect(jeZaehler(werte, 'Tage seit Beginn')['1'], 548);
      // Der alte Zähler endete bei 330,9 m³, der neue begann bei 0,4 m³.
      final warmwasser = (werte['Zähler, Abrechnungen']! as Map)['5'] as Map;
      expect((warmwasser['3'] as Map)['Verbrauch'], closeTo(330.9 - 288.1 + 10.7 - 0.4, 1e-9));
      expect((warmwasser['4'] as Map)['Verbrauch'], closeTo(7, 1e-9));

      final tage = [
        for (final t in ((werte['Termine']! as Map)['Termine'] as Map).values.cast<Map>())
          t['Tage'] as int,
      ];
      expect(tage, contains(-30));
      expect(tage, everyElement(greaterThanOrEqualTo(-30)));
    });

    test('Nach dem Jahreswechsel prüft die Checkliste, was danach kommt', () async {
      final werte = await lies(
        'nach dem Jahreswechsel',
        {'Jahresabschluss, Checkliste', 'Startseite'},
        stichtag: vergleichsstichtage.last,
      );
      final liste = werte['Jahresabschluss, Checkliste']! as Map;
      expect(liste['Jahr'], 2026);
      final aufgaben = liste['Aufgaben'] as Map;
      for (final name in ['zaehler', 'anfangssaldo', 'abrechnungen', 'parameter']) {
        expect(aufgaben[name], containsPair('Befund vorhanden', true), reason: name);
      }
      // Ein Abrechnungsjahr, das heute endet, ist schon abgelaufen.
      expect(aufgaben['zaehler'], containsPair('erkannt', false));
      expect(aufgaben['anfangssaldo'], containsPair('erkannt', true));
      expect((werte['Startseite']! as Map)['Baufinanzierung'], isNotNull);
    });

    /// Die Termine einer Art in einer Terminliste, ohne die Art davor.
    List<String> vonArt(Object? liste, Terminart art) => [
          for (final name in ((liste! as Map)['Termine'] as Map).keys.cast<String>())
            if (name.startsWith('${art.name} | ')) name.substring(art.name.length + 3),
        ];

    test('Termine jeder Art: Jede steht an beiden Stichtagen in der Liste', () async {
      for (final stichtag in vergleichsstichtage) {
        final werte = await lies(
          'Termine jeder Art',
          {'Termine, roh', 'Termine'},
          stichtag: stichtag,
        );
        for (final liste in ['Termine, roh', 'Termine']) {
          for (final (art, termine) in [
            (Terminart.vorratAufgebraucht, ['7 |  | 2027-06-03']),
            // Einen Monat vor dem 01.06., nicht 30 Tage: Das wäre der 02.05.
            (Terminart.sonderkuendigungVertrag, contains('9 | 2027-06-01 | 2027-05-01')),
            (Terminart.steuernachzahlung, [endsWith(' | 2027-09-24')]),
            (Terminart.forwardDarlehen, hasLength(1)),
            (Terminart.einnahmeFaellig, contains(endsWith(' | 2027-04-15'))),
            (Terminart.einnahmeEndet, contains(endsWith(' | 2027-08-31'))),
            (Terminart.ausgabeEndet, [endsWith(' | 2027-07-31')]),
          ]) {
            expect(vonArt(werte[liste], art), termine, reason: '$liste, $stichtag, ${art.name}');
          }
        }
      }
    });

    test('Termine jeder Art: Vorräte ohne Beginn und ohne Ablesung, mit Tankmiete', () async {
      final werte = await lies('Termine jeder Art', {'Zähler', 'Zähler, Preise'});
      // Ab der ersten Ablesung: 2.400 und 1.500 l geliefert, 1.700 l übrig.
      expect(jeZaehler(werte, 'Verbrauch seit Beginn')['7'], 2200);
      expect(jeZaehler(werte, 'Status')['8'], 'keineAblesung');
      expect(jeZaehler(werte, 'Einheitspreis')['8'], 98);
      final gas = (werte['Zähler, Preise']! as Map)['7'] as Map;
      // Gerechnet wird mit dem Preis der Lieferung, nicht mit dem Listenpreis.
      final gerechnet = (gas['zum Rechnen'] as Map)['2026-09-01'] as Map;
      expect(gerechnet['Arbeitspreis'], 0.625);
      expect(gerechnet['Grundpreis im Jahr'], closeTo(104.4 + 12 * 3.5, 1e-9));
      final eingetragen = (gas['eingetragen'] as Map)['6'] as Map;
      expect(eingetragen['Arbeitspreis'], 0.68);
      expect((eingetragen['Änderung'] as Map)['Mehrkosten im Jahr'], isNotNull);
    });

    test('Termine jeder Art: Für 2025 ist einer von zwei Bescheiden da', () async {
      const bereich = 'Steuerjahr 2025, gespeicherte Erklärungen';
      final werte = await lies('Termine jeder Art', {bereich});
      expect((werte[bereich]! as Map)['teilweise'], {'da': 1, 'von': 2});
    });

    test('Zusammen haben die Haushalte jede Terminart', () {
      for (final liste in ['Termine, roh', 'Termine']) {
        final arten = {
          for (final jeStichtag in gespeichert.values)
            for (final werte in (jeStichtag as Map).values)
              for (final name in (((werte as Map)[liste] as Map)['Termine'] as Map).keys)
                (name as String).split(' | ').first,
        };
        expect(
          arten,
          {for (final art in Terminart.values.where((a) => !_neueArten.contains(a))) art.name},
          reason: liste,
        );
      }
    });

    /// Was die Checkliste nach dem Jahreswechsel sagt.
    Future<Map<String, Object?>> checkliste(String name) async {
      const bereich = 'Jahresabschluss, Befunde der Checkliste';
      final werte = await lies(name, {bereich}, stichtag: vergleichsstichtage.last);
      return werte[bereich]! as Map<String, Object?>;
    }

    Map<String, Object?> befund(bool erkannt, Object text) => {'erkannt': erkannt, 'Text': text};

    test('Jahreswechsel erledigt: Alles ist erkannt, nur der Anfangssaldo weicht ab', () async {
      final liste = await checkliste('Jahreswechsel erledigt');
      expect(liste['ausgeblendet'], isEmpty);
      expect(liste['Befunde'], {
        'buchungen': befund(false, 'Letzte Buchung im Dezember: 18.12.2026'),
        'zaehlerstaende': befund(true, 'Ablesung zum Jahresende bei allen 6 Zählern'),
        'zaehler': befund(true, 'Abrechnungsjahr bei allen Zählern aktuell'),
        'vermoegensstaende': befund(true, 'Stand zum 31.12.2026 festgehalten'),
        'anfangssaldo': {
          'erkannt': false,
          'Text': startsWith('Weicht von der Summe deiner Konten ab (7.813,93'),
        },
        'abrechnungen':
            befund(true, 'Alle 2 einmaligen Posten aus 2026 für 2027 eingetragen'),
        'parameter': befund(true, 'Werte für 2027 eingetragen, keiner vorläufig'),
      });
    });

    test('Jahreswechsel mit einem Zähler: Einzahl, automatischer Stand, keine Werte', () async {
      final liste = await checkliste('Jahreswechsel mit einem Zähler');
      expect(liste['ausgeblendet'], {'kredite': 'keine Kredite'});
      expect(liste['Befunde'], {
        'buchungen': befund(false, 'Noch keine Buchung im Dezember 2026'),
        'zaehlerstaende': befund(true, 'Ablesung zum Jahresende beim Zähler'),
        'zaehler': befund(false, 'Abrechnung fehlt: Kaltwasser'),
        'vermoegensstaende':
            befund(false, 'Von der App am 02.01.2027 festgehalten – noch prüfen'),
        'anfangssaldo': befund(true, 'Gleich dem Kontostand laut Auszug vom 31.12.2026'),
        'abrechnungen': befund(true, 'Einmaliger Posten aus 2026 für 2027 eingetragen'),
        'parameter': befund(false, 'Für 2027 sind noch keine Werte eingetragen'),
      });
    });

    test('Jahreswechsel ohne Zähler: Ausgeblendet ist, was es nicht gibt', () async {
      final liste = await checkliste('Jahreswechsel ohne Zähler');
      expect(liste['ausgeblendet'], {
        'zaehlerstaende': 'keine Zähler',
        'zaehler': 'keine Zähler',
        'kredite': 'keine Kredite',
        'vermoegensstaende': 'nichts im Vermögen',
      });
      final befunde = liste['Befunde']! as Map<String, Object?>;
      expect(befunde['anfangssaldo'], {
        'erkannt': false,
        'Text': startsWith('Weicht vom Kontostand laut Auszug ab (7.813,93'),
      });
      expect(befunde['parameter'], befund(false, 'Für 2027 ist 1 Wert vorläufig'));
      final werte = await lies('Jahreswechsel ohne Zähler', {
        'Zähler', 'Zähler, Ablesungen', 'Zähler, Monatswerte', 'Zähler, Abrechnungen',
        'Zähler, Preise', 'Startseite',
      });
      expect((werte.remove('Startseite')! as Map)['Zähler mit Nachzahlung'], isNull);
      for (final MapEntry(key: bereich, :value) in werte.entries) {
        expect(value, isEmpty, reason: bereich);
      }
    });

    test('Jahreswechsel ohne Zähler: 2024 hat nur wegen der Abrechnung Daten zur Steuer', () async {
      final haushalt = _haushalt('Jahreswechsel ohne Zähler');
      const bereich = 'Steuer, Angaben der Jahre';
      for (final stichtag in vergleichsstichtage) {
        Future<Map<String, Object?>> jahre(List<String> zusatz) async {
          final werte = await mit(
            (
              name: haushalt.name,
              stand: haushalt.stand,
              anweisungen: [...haushalt.anweisungen, ...zusatz],
            ),
            stichtag,
            (db) => leseWerte(db, stichtag, nur: {bereich}),
          );
          return werte[bereich]! as Map<String, Object?>;
        }

        final mitKosten = await jahre(const []);
        expect(mitKosten['Jahre mit Daten'], [2024, 2026, 2027]);
        expect(mitKosten['Jahre mit Stand'], isNot(contains(2024)));
        expect(mitKosten['festgehaltene Jahre'], isNot(contains(2024)));
        // Ohne Kosten nach § 35a bleibt von 2024 nichts übrig.
        final ohneKosten = await jahre(const ["UPDATE nebenkostenpositionen SET art35a = '–'"]);
        expect(ohneKosten['Jahre mit Daten'], [2026, 2027]);
      }
    });

    test('leerer Haushalt: Die Startseite ist leer, und Termine gibt es keine', () async {
      for (final stichtag in vergleichsstichtage) {
        final werte = await lies(
          'leerer Haushalt',
          {'Startseite', 'Termine, roh', 'Zähler', 'Positionen'},
          stichtag: stichtag,
        );
        expect(werte['Startseite'], containsPair('leer', true));
        expect((werte['Termine, roh']! as Map)['Termine'], isEmpty);
        expect(werte['Zähler'], isEmpty);
        expect(werte['Positionen'], isEmpty);
      }
    });

    test('leerer Haushalt: Er enthält genau, was eine neue Datenbank enthält', () async {
      final stichtag = vergleichsstichtage.first;
      // Nummern vergibt die Datenbank, und die Parameterwerte hängen an der Zahl
      // der Lieferungen.
      const ohne = {'id'};
      const ohneTabellen = {'sqlite_sequence', 'parameterwerte'};
      final neu = AppDatenbank(NativeDatabase.memory(), uhr: () => stichtag);
      addTearDown(neu.close);
      Future<List<String>> zeilen(AppDatenbank db, String tabelle) async => [
            for (final z in await db.customSelect('SELECT * FROM $tabelle').get())
              if (!'${z.data['schluessel']}'.startsWith('parameter_lieferung'))
                jsonEncode({
                  for (final MapEntry(:key, :value) in z.data.entries)
                    if (!ohne.contains(key) && !(tabelle == 'stichworte' && key == 'position'))
                      key: value,
                }),
          ]..sort();
      await mit(_haushalt('leerer Haushalt'), stichtag, (db) async {
        // Der Altstand hat sich beim Öffnen umgestellt; den Bericht darüber nimmt
        // die App zurück, sobald sie ihn gezeigt hat.
        expect(db.umstellung, isNotNull);
        await db.merkeUmstellungsbericht(null);
        final tabellen = await db
            .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
            .map((z) => z.read<String>('name'))
            .get();
        expect(tabellen, contains('zaehler'));
        for (final tabelle in tabellen.toSet().difference(ohneTabellen)) {
          expect(await zeilen(db, tabelle), await zeilen(neu, tabelle), reason: tabelle);
        }
      });
    });

    test('Die Zeile beim Abschließen übernimmt die Vorlage ungerundet', () async {
      const zeile = 'Jahresabschluss, Zeile beim Abschließen';
      final werte = await lies('Abrechnung des Planjahrs', {'Jahresabschluss, Vorlage', zeile});
      final vorlage = werte['Jahresabschluss, Vorlage']! as Map;
      final geschrieben = werte[zeile]! as Map;
      expect(geschrieben['Ergebnis der Nebenkosten'], (vorlage['Nebenkosten'] as Map)['Betrag']);
      expect(geschrieben['Ergebnis der Nebenkosten'], isNotNull);
      expect(geschrieben['Ergebnis der Steuer'], (vorlage['Steuer'] as Map)['Betrag']);
      expect(geschrieben['Werte von Hand'], false);
    });

    test('Belege nennen ihre Buchung oder Zahlung', () async {
      final werte = await lies('Beispiel der Mappe', {'Steuer, Belege und ihre Quellen'});
      final belege = werte['Steuer, Belege und ihre Quellen']! as Map;
      expect(belege['Belege'], hasLength(20));
      expect(belege['Quelle je Beleg'], isNotEmpty);
    });

    test('Endet das Jahr am 28.02.2027, geht die Abrechnung bis 29.02.2028 zu', () async {
      // So war es bisher; der Tag von heute steht bei den erlaubten Abweichungen.
      for (final werte in (gespeichert['Ende im Februar'] as Map).values) {
        expect((werte as Map)['Nebenkosten'], containsPair('Zugang bis', '2028-02-28'));
      }
      final heute = await lies('Ende im Februar', {'Nebenkosten'});
      expect(heute['Nebenkosten'], containsPair('Zugang bis', '2028-02-29'));
    });

    test('Belege früherer Abrechnungen zählen in ihren Steuerjahren', () async {
      Future<List<Object?>> ermaessigung(String name) async {
        final werte = await lies(name, {'Steuerjahr 2025', 'Steuerjahr 2026'});
        return [
          for (final jahr in [2025, 2026])
            (werte['Steuerjahr $jahr'] as Map)['Ermäßigung nach § 35a'],
        ];
      }

      // 2025 gibt jede Person eine eigene Erklärung ab, es gilt die Hälfte von
      // 20 % aus 765 und 120 €; im zweiten Haushalt kommen 710 und 112,50 € aus
      // der ersten Abrechnung dazu. 2026 ist die Erklärung gemeinsam: 20 % aus
      // 360 und 2.580 €, im zweiten Haushalt aus 1.125 und 2.700 €.
      expect(await ermaessigung('Beispiel der Mappe'), [89, 588]);
      expect(await ermaessigung('dritte Abrechnung'), [171, 765]);
    });
  });

  group('Die Parameterwerte bleiben auf den Lieferungen von damals:', () {
    for (final name in ['Beispiel der Mappe', 'derselbe, alt']) {
      test(name, () async {
        await mit(_haushalt(name), vergleichsstichtage.last, (db) async {
          expect(await parametermarke(db), '3');
        });
      });
    }

    test('Am jüngsten Altstand ändert das Öffnen keinen Wert', () async {
      final haushalt = _haushalt('Beispiel der Mappe');
      final vorlage = File('test/fixtures/schema/finanzplanung-v${haushalt.stand}.sqlite')
          .copySync('${ordner.path}/vorlage.sqlite');
      await mit(haushalt, vergleichsstichtage.last, (db) async {
        await db.customStatement('ATTACH DATABASE ? AS vorlage', [vorlage.path]);
        Future<List<Map<String, Object?>>> zeilen(String datenbank) async => [
              for (final z in await db
                  .customSelect('SELECT schluessel, gueltig_ab_jahr, wert, bezeichnung, hinweis '
                      'FROM $datenbank.parameterwerte ORDER BY schluessel, gueltig_ab_jahr')
                  .get())
                z.data,
            ];
        final erwartet = await zeilen('vorlage');
        expect(erwartet, isNotEmpty);
        expect(await zeilen('main'), erwartet);
      });
    });

    test('Am ältesten Altstand entstehen genau die festgehaltenen Werte', () async {
      const name = 'derselbe, alt';
      for (final stichtag in vergleichsstichtage) {
        final tag = stichtagname(stichtag);
        final erwartet = ((gespeichert[name] as Map)[tag] as Map)['Parameter'] as Map;
        expect(erwartet, isNotEmpty, reason: tag);
        await mit(_haushalt(name), stichtag, (db) async {
          final werte = await leseWerte(db, stichtag, nur: const {'Parameter'});
          expect(_unterschiede({'Parameter': erwartet}, werte), isEmpty, reason: tag);
        });
      }
    });
  });

  group('Der Vergleich', () {
    ErlaubteAbweichung erlaubt(String feld, Object? alt, Object? neu) =>
        (haushalt: 'Beispiel', stichtag: '2026-12-03', feld: feld, alt: alt, neu: neu);

    test('nennt jede Stelle mit altem und neuem Wert, auch fehlende und zusätzliche', () {
      expect(
        _unterschiede(
          {
            'Zähler': {
              '1': {'Stand': 1.5, 'Tage': 3},
            },
            'Listen': [1, 2],
          },
          {
            'Zähler': {
              '1': {'Stand': 1.25, 'Status': 'guthaben'},
            },
            'Listen': <Object?>[],
          },
        ),
        [
          'Zähler › 1 › Stand: 1.5 → 1.25',
          'Zähler › 1 › Tage: 3 → "(fehlt)"',
          'Listen › 1: 1 → "(fehlt)"',
          'Listen › 2: 2 → "(fehlt)"',
          'Zähler › 1 › Status: "(fehlt)" → "guthaben"',
          'Listen: "(fehlt)" → []',
        ],
      );
    });

    test('merkt, wenn gemeinsame Einträge die Plätze tauschen', () {
      const alt = {
        'Termine': {'a': 1, 'b': 2, 'c': 3},
      };
      expect(
        _unterschiede(alt, {
          'Termine': {'a': 1, 'c': 3, 'b': 2},
        }),
        ['Termine, Reihenfolge: "b" → "c"'],
      );
      // Ein neuer Eintrag dazwischen ist nur er selbst eine Abweichung.
      expect(
        _unterschiede(alt, {
          'Termine': {'a': 1, 'neu': 0, 'b': 2, 'c': 3},
        }),
        ['Termine › neu: "(fehlt)" → 0'],
      );
      expect(
        _unterschiede(
          [
            {'a': 1, 'b': 2},
          ],
          [
            {'b': 2, 'a': 1},
          ],
        ),
        ['1, Reihenfolge: "a" → "b"'],
      );
    });

    test('kennt keine Toleranz', () {
      expect(_unterschiede({'a': 0.3}, {'a': 0.1 + 0.2}), ['a: 0.3 → 0.30000000000000004']);
      expect(_unterschiede({'a': null}, {'a': 0.0}), hasLength(1));
      expect(_unterschiede({'a': 0.0}, {'a': -0.0}), hasLength(1));
      expect(_unterschiede({'a': 0.1 + 0.2}, {'a': 0.1 + 0.2}), isEmpty);
    });

    test('lässt nur die genau eingetragene Abweichung zu', () {
      const alt = {'a': 1.0, 'b': 2.0};
      const neu = {'a': 1.5, 'b': 2.0};
      expect(_unterschiede(alt, neu, erlaubt: [erlaubt('a', 1.0, 1.5)]), isEmpty);
      expect(_unterschiede(alt, neu, erlaubt: [erlaubt('a', 1.0, 1.6)]), hasLength(2));
      expect(_unterschiede(alt, neu, erlaubt: [erlaubt('a', 1.1, 1.5)]), hasLength(2));
    });

    test('scheitert an einer erlaubten Abweichung, die nicht eintritt', () {
      expect(
        _unterschiede({'a': 1.0}, {'a': 1.0}, erlaubt: [erlaubt('a', 1.0, 1.5)]),
        ['a: erlaubt war 1.0 → 1.5, das tritt nicht ein'],
      );
    });

    test('legt auch ab, was JSON nicht kennt', () {
      expect(
        jsonWert([
          double.nan,
          double.infinity,
          double.negativeInfinity,
          DateTime.utc(2026, 12, 3),
          DateTime(2026, 12, 3, 9, 30),
        ]),
        ['keine Zahl', 'unendlich', 'minus unendlich', '2026-12-03', '2026-12-03T09:30:00.000'],
      );
      expect(() => jsonWert(Object()), throwsArgumentError);
    });
  });
}
