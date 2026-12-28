// Das Ende eines Abrechnungsjahres und die erwartete Jahresrechnung in der
// Terminliste, dazu der erwartete Zugang der Nebenkostenabrechnung.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/wohnungen_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatenbank db;

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory(), uhr: () => DateTime(2026, 12, 3, 8));
    await db.delete(db.zaehler).go();
    await db.delete(db.objekte).go();
  });
  tearDown(() => db.close());

  Future<int> wohnung(String name) =>
      db.into(db.objekte).insert(ObjekteCompanion.insert(name: name));

  /// Ein Zähler, dessen Abrechnungsjahr am 01.01.2026 beginnt.
  Future<int> zaehler(
    String name, {
    String medium = 'Strom',
    bool ohneBeginn = false,
    bool vorrat = false,
    DateTime? abgeschlossen,
    int? wohnung,
  }) =>
      db.into(db.zaehler).insert(ZaehlerCompanion.insert(
            name: name,
            medium: medium,
            einheit: Value(vorrat ? 'l' : 'kWh'),
            istVorrat: Value(vorrat),
            abrechnungsbeginn: Value(ohneBeginn ? null : DateTime.utc(2026)),
            abgeschlossenAm: Value(abgeschlossen),
            objektId: Value(wohnung),
          ));

  const arten = {Terminart.abrechnungsjahrEndet, Terminart.jahresrechnungErwartet};

  Future<List<Termin>> termine(DateTime stichtag, {Set<Terminart> nur = arten}) async {
    final container = ProviderContainer(overrides: [
      datenbankProvider.overrideWithValue(db),
      stichtagProvider.overrideWithValue(stichtag),
    ]);
    final fertig = Completer<Terminliste>();
    final abo = container.listen(terminlisteProvider, (_, neu) {
      if (!neu.isLoading && neu.hasValue && !fertig.isCompleted) {
        fertig.complete(neu.requireValue);
      }
    }, fireImmediately: true);
    final liste = await fertig.future.timeout(const Duration(seconds: 20));
    abo.close();
    container.dispose();
    return [
      for (final t in liste.termine)
        if (nur.contains(t.eintrag.art)) t,
    ];
  }

  List<(Terminart, DateTime)> kurz(List<Termin> liste) =>
      [for (final t in liste) (t.eintrag.art!, t.datum)];

  test('am letzten Tag endet das Jahr, am Tag danach wird die Rechnung erwartet', () async {
    final id = await zaehler('Strom');
    final letzter = await termine(DateTime.utc(2026, 12, 31));
    expect(kurz(letzter), [(Terminart.abrechnungsjahrEndet, DateTime.utc(2026, 12, 31))]);
    final e = letzter.single.eintrag;
    expect(e.bezeichnung, 'Abrechnungsjahr endet: Strom');
    expect((e.kennung, e.anlass, e.zusatz), (
      '$id',
      '2026-12-31',
      'Zählerstand an diesem Tag ablesen',
    ));
    expect(
      e.hinweis,
      'Lies den Zählerstand an diesem Tag ab. Danach kannst du die Jahresabrechnung '
      'festhalten.',
    );

    final danach = await termine(DateTime.utc(2027));
    expect(kurz(danach), [(Terminart.jahresrechnungErwartet, DateTime.utc(2027, 2, 11))]);
    final r = danach.single.eintrag;
    expect(r.bezeichnung, 'Jahresrechnung erwartet: Strom');
    expect((r.kennung, r.anlass), ('$id', '2026-12-31'));
    expect(r.zusatz, 'Erledigt sich, wenn du die Jahresabrechnung festhältst');
    expect(
      r.hinweis,
      'Bis zu diesem Tag soll dir der Versorger die Rechnung zur Verfügung stellen. '
      'Rechnerisch ermittelt, ohne Gewähr.',
    );
    expect((e.art!.abhakbar, r.art!.abhakbar), (false, false));
  });

  test('bei anderen Medien ist es eine Erinnerung der App', () async {
    await zaehler('Kaltwasser', medium: 'Wasser');
    final t = (await termine(DateTime.utc(2027))).single;
    expect(t.datum, DateTime.utc(2027, 3, 31));
    expect(
      t.eintrag.zusatz,
      'Erinnerung der App · erledigt sich mit der Jahresabrechnung',
    );
    expect(
      t.eintrag.hinweis,
      'Das ist eine Erinnerung der App, keine gesetzliche Frist. Sie kommt 90 Tage nach '
      'dem Ende des Abrechnungsjahres.',
    );
  });

  test('30 Tage nach dem erwarteten Tag steht sie noch da, nach 31 nicht mehr', () async {
    await zaehler('Strom');
    expect(await termine(DateTime.utc(2027, 3, 13)), hasLength(1));
    expect(await termine(DateTime.utc(2027, 3, 14)), isEmpty);
  });

  test('Vorrat, abgeschlossen oder ohne Beginn: kein Termin', () async {
    await zaehler('Heizöl', medium: 'Heizöl', vorrat: true);
    await zaehler('Alter Strom', abgeschlossen: DateTime.utc(2026, 6, 30));
    await zaehler('Gas', medium: 'Gas', ohneBeginn: true);
    expect(await termine(DateTime.utc(2026, 12, 3)), isEmpty);
    expect(await termine(DateTime.utc(2027)), isEmpty);
  });

  test('ab zwei Wohnungen steht der Name vorn', () async {
    final erste = await wohnung('Wohnung');
    await zaehler('Strom', wohnung: erste);
    expect((await termine(DateTime.utc(2027))).single.eintrag.zusatz, startsWith('Erledigt'));
    final zweite = await wohnung('Ferienhaus');
    await zaehler('Strom Ferienhaus', wohnung: zweite);
    expect([for (final t in await termine(DateTime.utc(2027))) t.eintrag.zusatz], [
      'Wohnung · erledigt sich, wenn du die Jahresabrechnung festhältst',
      'Ferienhaus · erledigt sich, wenn du die Jahresabrechnung festhältst',
    ]);
  });

  test('lassen sich die Wohnungen nicht lesen, bleiben die Termine der Zähler', () async {
    await zaehler('Strom');
    final container = ProviderContainer(retry: (_, _) => null, overrides: [
      datenbankProvider.overrideWithValue(db),
      stichtagProvider.overrideWithValue(DateTime.utc(2027)),
      wohnungenProvider.overrideWith((ref) => Stream.error(StateError('kaputt'))),
    ]);
    final fehlend = container.listen(fehlendeTerminartenProvider, (_, _) {});
    await container.pump();
    for (var i = 0; i < 50 && fehlend.read().isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(fehlend.read(), {Terminart.abrechnungszugang});
    container.dispose();
  });
}
