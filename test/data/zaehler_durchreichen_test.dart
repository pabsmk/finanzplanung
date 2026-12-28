// Was die Dialoge noch nicht zeigen, übersteht jedes Speichern.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:finanzplanung/domain/zaehler/preise.dart';
import 'package:flutter_test/flutter_test.dart';

import 'erste_wohnung.dart';

void main() {
  late AppDatenbank db;
  late ZaehlerRepository repo;
  late int strom;

  final tag = DateTime.utc(2026, 11, 1);

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory());
    repo = ZaehlerRepository(db);
    strom = await repo.speichereZaehler(ZaehlerCompanion.insert(
      name: 'Strom',
      medium: 'Strom',
      objektId: Value(await ersteWohnung(db)),
    ));
  });
  tearDown(() => db.close());

  Future<Map<String, Object?>> zeile(String tabelle, [String wo = '1']) async =>
      (await db.customSelect('SELECT * FROM $tabelle WHERE $wo').getSingle()).data;

  Future<void> fuelleAblesung() => db.customStatement(
        "UPDATE zaehlerstaende SET ablesart = 'versorger', neuer_stand = 3, stand2 = 11, "
        'neuer_stand2 = 12, stand3 = 13, neuer_stand3 = 14',
      );

  test('eine geänderte Ablesung behält Ablesart und weitere Zählwerke', () async {
    await repo.speichereStand(zaehlerId: strom, datum: tag, stand: 100);
    await fuelleAblesung();
    final vorher = await zeile('zaehlerstaende');
    await repo.speichereStand(
      zaehlerId: strom,
      datum: tag,
      stand: 100,
      neuerStand: 3,
      notiz: 'neu',
      id: vorher['id']! as int,
    );
    expect(await zeile('zaehlerstaende'), {...vorher, 'notiz': 'neu'});
  });

  test('eine Lieferung mit Bestand leert an der Ablesung des Tages nur den Zählerwechsel',
      () async {
    await repo.speichereStand(zaehlerId: strom, datum: tag, stand: 100, notiz: 'geschätzt');
    await fuelleAblesung();
    final vorher = await zeile('zaehlerstaende');
    await repo.speichereLieferung(
      zaehlerId: strom,
      datum: tag,
      menge: 50,
      betrag: 60,
      bestandDanach: 150,
    );
    expect(await zeile('zaehlerstaende'), {...vorher, 'stand': 150.0, 'neuer_stand': null});
  });

  test('ein geänderter Preisstand behält alle Angaben an sich und seinen Bestandteilen', () async {
    Preisstand stand(String notiz) => Preisstand(
          gueltigAb: tag,
          abschlagMonat: 80,
          abschlaegeJahr: 11,
          mitgeteiltAm: DateTime.utc(2026, 9, 15),
          notiz: notiz,
          bestandteile: const [
            Preisbestandteil(
              bezeichnung: 'Arbeitspreis',
              art: Preisart.jeEinheit,
              betrag: 0.3,
              zaehlwerk: 2,
              ohneAbzugszaehler: true,
            ),
            Preisbestandteil(bezeichnung: 'Grundpreis', art: Preisart.jeMonat, betrag: 12),
          ],
        );
    Future<List<Object?>> teile() async => [
          for (final t in await repo.beobachtePreisbestandteile().first)
            (t.bezeichnung, t.zaehlwerk, t.ohneAbzugszaehler),
        ];
    await repo.speicherePreisstand(zaehlerId: strom, stand: stand(''));
    await db.customStatement(
      "UPDATE preisstaende SET abschlaege_jahr = 11, mitgeteilt_am = '2026-09-15'",
    );
    await db.customStatement(
      "UPDATE preisbestandteile SET zaehlwerk = 2, ohne_abzugszaehler = 1 WHERE position = 0",
    );
    final vorher = await zeile('preisstaende');
    await repo.speicherePreisstand(
        zaehlerId: strom, stand: stand('neu'), id: vorher['id']! as int);
    expect(await zeile('preisstaende'), {...vorher, 'notiz': 'neu'});
    expect(await teile(), [('Arbeitspreis', 2, true), ('Grundpreis', null, null)]);
  });

  test('Abschließen, Öffnen und Speichern lassen jede unbekannte Spalte stehen', () async {
    /// Füllt jede leere Spalte der Tabelle mit einem lesbaren Wert.
    Future<void> fuelle(String tabelle) async {
      final werte = await zeile(tabelle);
      for (final s in await db.customSelect('PRAGMA table_info($tabelle)').get()) {
        final spalte = s.read<String>('name');
        if (werte[spalte] != null) continue;
        final wert = s.read<String>('type') == 'TEXT' ? "'2026-01-01'" : '1';
        await db.customStatement('UPDATE $tabelle SET $spalte = $wert');
      }
    }

    Future<List<Map<String, Object?>>> alles() async => [
          for (final t in ['zaehler', 'zaehlerstaende', 'zaehlerabrechnungen', 'lieferungen'])
            await zeile(t),
        ];

    final von = DateTime.utc(2026);
    Future<void> speichere({int? id}) async {
      await repo.speichereZaehler(const ZaehlerCompanion(name: Value('Strom')), id: strom);
      await repo.speichereAbrechnung(
        zaehlerId: strom,
        von: von,
        bis: tag,
        anfangsstand: 0,
        endstand: 100,
        kosten: 1,
        abschlaege: 1,
        id: id,
      );
      await repo.speichereLieferung(
          zaehlerId: strom, datum: von, menge: 1, betrag: 1, id: id);
    }

    await speichere();
    for (final t in ['zaehler', 'zaehlerstaende', 'zaehlerabrechnungen', 'lieferungen']) {
      await fuelle(t);
    }
    // Er läuft noch, und seine Abrechnung hat das neue Jahr begonnen.
    await db.customStatement('UPDATE zaehler SET abgeschlossen_am = NULL');
    await db.customStatement('UPDATE zaehlerstaende SET neuer_stand = NULL');
    final vorher = await alles();
    await speichere(id: 1);
    expect(await alles(), vorher);

    final amTag = DateTime.utc(2026, 11, 1);
    await repo.schliesseZaehlerAb(
        id: strom, am: amTag, name: 'Strom (bis 01.11.2026)', stand: 100);
    await repo.oeffneZaehlerWieder(strom);
    expect(await alles(), vorher);
  });
}
