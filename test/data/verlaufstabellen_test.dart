import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:flutter_test/flutter_test.dart';

/// Eine Verlaufstabelle mit ihrem Haupteintrag.
typedef _Verlaufstabelle = ({
  String name,
  String haupttabelle,
  String verweis,
  Future<int> Function(AppDatenbank db, String name) haupteintrag,
  Future<int> Function(AppDatenbank db, int haupt, DateTime ab, double betrag) stand,
});

final List<_Verlaufstabelle> _tabellen = [
  (
    name: 'einnahmenstaende',
    haupttabelle: 'einnahmen',
    verweis: 'einnahme_id',
    haupteintrag: (db, name) => db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
          bezeichnung: name,
          kategorie: 'Gehalt',
          betrag: 3000,
          intervall: 'monatlich',
        )),
    stand: (db, haupt, ab, betrag) => db.into(db.einnahmenstaende).insert(
          EinnahmenstaendeCompanion.insert(einnahmeId: haupt, gueltigAb: ab, betrag: betrag),
        ),
  ),
  (
    name: 'ausgabenstaende',
    haupttabelle: 'ausgaben',
    verweis: 'ausgabe_id',
    haupteintrag: (db, name) => db.into(db.ausgaben).insert(AusgabenCompanion.insert(
          bezeichnung: name,
          kategorie: 'Wohnen',
          art: 'Fix',
          betrag: 1000,
          intervall: 'monatlich',
        )),
    stand: (db, haupt, ab, betrag) => db.into(db.ausgabenstaende).insert(
          AusgabenstaendeCompanion.insert(ausgabeId: haupt, gueltigAb: ab, betrag: betrag),
        ),
  ),
  (
    name: 'beitragsaenderungen',
    haupttabelle: 'vertraege',
    verweis: 'vertrag_id',
    haupteintrag: (db, name) => db.into(db.vertraege).insert(VertraegeCompanion.insert(
          name: name,
          kategorie: 'Energie',
          betrag: 90,
          intervall: 'monatlich',
        )),
    stand: (db, haupt, ab, betrag) => db.into(db.beitragsaenderungen).insert(
          BeitragsaenderungenCompanion.insert(vertragId: haupt, gueltigAb: ab, betrag: betrag),
        ),
  ),
];

Future<List<Map<String, Object?>>> _roh(AppDatenbank db, String sql) async => [
      for (final z in await db.customSelect(sql).get()) z.data,
    ];

Future<int> _anzahl(AppDatenbank db, String tabelle) async =>
    (await db.customSelect('SELECT COUNT(*) AS n FROM $tabelle').getSingle()).read<int>('n');

Matcher _fehlerMit(String text) => throwsA(predicate((e) => '$e'.contains(text), text));

void main() {
  late AppDatenbank db;

  setUp(() => db = AppDatenbank(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('je Haupteintrag und Tag höchstens ein Stand', () async {
    for (final t in _tabellen) {
      final h1 = await t.haupteintrag(db, 'Erster');
      final h2 = await t.haupteintrag(db, 'Zweiter');
      await t.stand(db, h1, DateTime.utc(2027, 1, 1), 100);
      await t.stand(db, h2, DateTime.utc(2027, 1, 1), 100);
      await t.stand(db, h1, DateTime.utc(2027, 2, 1), 110);
      await expectLater(
        t.stand(db, h1, DateTime.utc(2027, 1, 1), 120),
        _fehlerMit('UNIQUE constraint failed'),
        reason: t.name,
      );
      expect(await _anzahl(db, t.name), 3, reason: t.name);
    }
  });

  test('eindeutig ist das Paar, nicht der Tag allein', () async {
    for (final t in _tabellen) {
      final eindeutig = [
        for (final i in await _roh(db, 'PRAGMA index_list("${t.name}")'))
          if (i['unique'] == 1) i['name'] as String,
      ];
      expect(eindeutig, hasLength(1), reason: t.name);
      final spalten = await _roh(db, 'PRAGMA index_info("${eindeutig.single}")')
        ..sort((a, b) => (a['seqno'] as int).compareTo(b['seqno'] as int));
      expect([for (final s in spalten) s['name']], [t.verweis, 'gueltig_ab'], reason: t.name);
    }
  });

  test('Pflichtspalten und Verweise', () async {
    for (final t in _tabellen) {
      final spalten = {
        for (final s in await _roh(db, 'PRAGMA table_info("${t.name}")')) s['name']: s,
      };
      expect(spalten['id']!['pk'], 1, reason: t.name);
      expect(spalten['id']!['type'], 'INTEGER', reason: t.name);
      for (final (name, typ) in [
        (t.verweis, 'INTEGER'),
        ('gueltig_ab', 'TEXT'),
        ('betrag', 'REAL'),
      ]) {
        final s = spalten[name]!;
        expect((s['type'], s['notnull'], s['dflt_value'], s['pk']), (typ, 1, null, 0),
            reason: '${t.name}.$name');
      }
      final verweise = await _roh(db, 'PRAGMA foreign_key_list("${t.name}")');
      expect(
        [for (final v in verweise) (v['table'], v['from'], v['to'])],
        [(t.haupttabelle, t.verweis, 'id')],
        reason: t.name,
      );
    }
    // Der Verweis wird nicht erzwungen: Erst die Prüfung meldet ihn.
    await _tabellen.first.stand(db, 99, DateTime.utc(2027, 1, 1), 1);
    expect(await _roh(db, 'PRAGMA foreign_key_check'), hasLength(1));
  });

  test('Erhöhung durch den Anbieter ist ohne Angabe nein und nie leer', () async {
    final vertrag = await _tabellen.last.haupteintrag(db, 'Strom');
    await db.into(db.beitragsaenderungen).insert(BeitragsaenderungenCompanion.insert(
          vertragId: vertrag,
          gueltigAb: DateTime.utc(2027, 1, 1),
          betrag: 95,
        ));
    final zeile = await db.select(db.beitragsaenderungen).getSingle();
    expect(zeile.erhoehungDurchAnbieter, isFalse);

    await db.customStatement('INSERT INTO beitragsaenderungen (vertrag_id, gueltig_ab, betrag) '
        "VALUES ($vertrag, '2027-02-01', 96)");
    final roh = await _roh(
      db,
      'SELECT erhoehung_durch_anbieter AS e FROM beitragsaenderungen '
      "WHERE gueltig_ab = '2027-02-01'",
    );
    expect(roh.single['e'], 0);

    final spalte = (await _roh(db, 'PRAGMA table_info("beitragsaenderungen")'))
        .singleWhere((s) => s['name'] == 'erhoehung_durch_anbieter');
    expect((spalte['type'], spalte['notnull'], spalte['dflt_value']), ('INTEGER', 1, '0'));

    await expectLater(
      db.customStatement('INSERT INTO beitragsaenderungen '
          '(vertrag_id, gueltig_ab, betrag, erhoehung_durch_anbieter) '
          "VALUES ($vertrag, '2027-03-01', 97, NULL)"),
      _fehlerMit('NOT NULL constraint failed'),
    );
    await expectLater(
      db.customStatement('INSERT INTO beitragsaenderungen '
          '(vertrag_id, gueltig_ab, betrag, erhoehung_durch_anbieter) '
          "VALUES ($vertrag, '2027-04-01', 98, 2)"),
      _fehlerMit('CHECK constraint failed'),
    );
    expect(await _anzahl(db, 'beitragsaenderungen'), 2);
  });

  test('die neuen Spalten der Verträge stehen zusammenhängend, leer erlaubt und ohne Vorgabe',
      () async {
    final spalten = await _roh(db, 'PRAGMA table_info("vertraege")');
    final ab = spalten.indexWhere((s) => s['name'] == 'endet_am');
    final eigene = spalten.sublist(ab, ab + 7);
    expect([for (final s in eigene) s['name']], [
      'endet_am',
      'notiz',
      'jederzeit_kuendbar',
      'frist_geprueft_bis',
      'kuendigungsfrist_tage',
      'laufzeit_ab',
      'betragstoleranz',
    ]);
    expect(
      [for (final s in eigene) s['type']],
      ['TEXT', 'TEXT', 'INTEGER', 'TEXT', 'INTEGER', 'TEXT', 'REAL'],
    );
    for (final s in eigene) {
      expect((s['notnull'], s['dflt_value']), (0, null), reason: '${s['name']}');
    }

    await db.into(db.vertraege).insert(VertraegeCompanion.insert(
          name: 'Streaming-Abo',
          kategorie: 'Freizeit & Urlaub',
          betrag: 13.99,
          intervall: 'monatlich',
        ));
    final v = await db.select(db.vertraege).getSingle();
    expect(
      [
        v.endetAm,
        v.notiz,
        v.jederzeitKuendbar,
        v.fristGeprueftBis,
        v.kuendigungsfristTage,
        v.laufzeitAb,
        v.betragstoleranz,
      ],
      everyElement(isNull),
    );
  });

  test('das Zielkonto steht hinter der Betragstoleranz, leer erlaubt und ohne Vorgabe',
      () async {
    final spalten = await _roh(db, 'PRAGMA table_info("vertraege")');
    final platz = spalten.indexWhere((s) => s['name'] == 'betragstoleranz') + 1;
    final zielkonto = spalten[platz];
    expect(
      (zielkonto['name'], zielkonto['type'], zielkonto['notnull'], zielkonto['dflt_value']),
      ('zielkonto_id', 'INTEGER', 0, null),
    );
  });
}
