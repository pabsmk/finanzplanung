import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/domain/zuschuesse/bewilligung.dart' show Bewilligung, Weiterantrag;
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:finanzplanung/ui/zuschuesse/bewilligungen_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../ui/steuerumgebung.dart';
import 'terminlauf.dart';

void main() {
  late Steuerumgebung u;
  late Terminlauf lauf;
  setUp(() async {
    u = Steuerumgebung();
    await u.vorbereiten();
    lauf = Terminlauf(u);
  });
  tearDown(() => u.schliesse());

  const antrag = Terminart.weiterantrag;
  const endet = Terminart.einnahmeEndet;
  final juni = tag(2027, 6, 30);
  const wohngeld = 'Weiterantrag Wohngeld – bewilligt bis 30.06.2027';

  Future<List<Zeile>> beide(DateTime stichtag) => lauf.zeilen(stichtag, {antrag, endet});

  /// Ändert eine Bewilligung und wartet, bis die Anbieter es sehen.
  Future<void> aendere(int id, BewilligungenCompanion daten, bool Function(Bewilligung) da) async {
    await (u.db.update(u.db.bewilligungen)..where((b) => b.id.equals(id))).write(daten);
    await u.sobald(
      bewilligungenProvider,
      (l) => l.requireValue.any((b) => b.id == id && da(b)),
    );
  }

  Future<void> hakeAb(DateTime stichtag) async {
    final termin = (await lauf.am(stichtag)).termine.singleWhere((t) => t.eintrag.art == antrag);
    await lauf.abhaken(termin.eintrag);
    await u.sobald(erledigteTermineProvider, (l) => l.requireValue.isNotEmpty);
  }

  group('Weiterantrag in der Liste', () {
    test('wandert mit dem Stichtag von der Erinnerung über das Ende zum spätesten Tag',
        () async {
      final id = await lauf.bescheid(tag(2027, 1, 1), juni);
      await lauf.oeffne(tag(2027, 4, 1));
      const spaetestens =
          'Weiterantrag Wohngeld – spätester Tag, bewilligt bis 30.06.2027';
      for (final (stichtag, erwartet) in [
        (tag(2027, 5, 1), (wohngeld, tag(2027, 5, 1))),
        (tag(2027, 5, 2), (wohngeld, juni)),
        (juni, (wohngeld, juni)),
        (tag(2027, 7, 1), (spaetestens, tag(2027, 7, 31))),
        (tag(2027, 7, 31), (spaetestens, tag(2027, 7, 31))),
        (tag(2027, 8, 1), (spaetestens, tag(2027, 7, 31))),
        (tag(2027, 8, 30), (spaetestens, tag(2027, 7, 31))),
      ]) {
        expect(await beide(stichtag), [erwartet], reason: '$stichtag');
        final eintrag = (await lauf.am(stichtag)).termine.single.eintrag;
        expect(eintrag.schluessel, (art: antrag, kennung: '$id', anlass: '2027-06-30'));
        expect(eintrag.bereich, 'Zuschüsse');
        expect(eintrag.hinweis, contains('spätestens am 31.07.2027'));
      }
      expect(await beide(tag(2027, 8, 31)), isEmpty);
    });

    test('ein Haken gilt für alle Stufen; ein neues Ende öffnet wieder, das alte schließt',
        () async {
      final id = await lauf.bescheid(tag(2027, 1, 1), juni);
      await lauf.oeffne(tag(2027, 5, 1));
      await hakeAb(tag(2027, 5, 1));
      for (final t in [tag(2027, 5, 1), tag(2027, 5, 2), juni, tag(2027, 7, 1), tag(2027, 8, 30)]) {
        expect(await beide(t), isEmpty, reason: '$t');
      }

      final juli = tag(2027, 7, 31);
      await aendere(id, BewilligungenCompanion(bis: Value(juli)), (b) => b.bis == juli);
      expect(await beide(tag(2027, 5, 1)), [
        ('Weiterantrag Wohngeld – bewilligt bis 31.07.2027', tag(2027, 6, 1)),
      ]);
      await aendere(id, BewilligungenCompanion(bis: Value(juni)), (b) => b.bis == juni);
      expect(await beide(tag(2027, 5, 1)), isEmpty);
    });

    test('die Grundsicherung im Alter nennt das Sozialamt und keinen Weiterantrag', () async {
      final id = await lauf.bescheid(tag(2027, 1, 1), juni, art: 'grundsicherung_alter');
      await lauf.oeffne(tag(2027, 5, 1));
      final eintrag = (await lauf.am(tag(2027, 5, 1))).termine.single.eintrag;
      expect(
        eintrag.bezeichnung,
        'Grundsicherung beim Sozialamt klären – bewilligt bis 30.06.2027',
      );
      expect(eintrag.schluessel, (art: antrag, kennung: '$id', anlass: '2027-06-30'));
      expect(eintrag.hinweis, isNot(contains('Weiterantrag')));
    });

    test('am selben Tag steht er ganz hinten, mehrere nach Nummer', () async {
      final erste = await lauf.bescheid(tag(2027, 1, 1), juni);
      final zweite = await lauf.bescheid(tag(2027, 1, 1), juni, art: 'kinderzuschlag');
      await lauf.ausgabe('Grundsteuer', juni);
      await lauf.einnahme('Zuschuss', beginn: juni, intervall: 'jährlich');
      await u.db.into(u.db.baufinanzierungen).insert(BaufinanzierungenCompanion.insert(
            id: const Value(1),
            aktiv: const Value(true),
            darlehen: 210000,
            sollzins: 0.021,
            tilgung: 0.025,
            ersteRate: tag(2017, 7, 1),
            bindungJahre: 10,
          ));
      await lauf.oeffne(tag(2027, 6, 15));
      expect([
        for (final t in (await lauf.am(tag(2027, 6, 15))).termine)
          if (t.datum == juni) (t.eintrag.art, t.eintrag.kennung),
      ], [
        (Terminart.endeZinsbindung, null),
        (Terminart.einnahmeFaellig, '1'),
        (Terminart.ausgabeFaellig, '1'),
        (antrag, '$erste'),
        (antrag, '$zweite'),
      ]);
    });
  });

  group('„Einnahme endet“ neben der Bewilligung', () {
    const endeWohngeld = 'Einnahme endet: Wohngeld';
    final stichtag = tag(2027, 6, 1);

    test('entfällt am selben Tag, auch mit Haken, und kommt mit dem Folgebescheid zurück',
        () async {
      final e = await lauf.einnahme('Wohngeld', ende: juni);
      await lauf.bescheid(tag(2027, 1, 1), juni, einnahmeId: e);
      await lauf.oeffne(stichtag);
      expect(await beide(stichtag), [(wohngeld, juni)]);
      expect(
        [for (final t in u.container.read(rohtermineProvider).requireValue.termine) t.eintrag.art],
        [antrag],
      );

      await hakeAb(stichtag);
      expect(await beide(stichtag), isEmpty);

      await lauf.bescheid(tag(2027, 7, 1), tag(2027, 12, 31), einnahmeId: e);
      await u.sobald(bewilligungenProvider, (l) => l.requireValue.length == 2);
      expect(await beide(stichtag), [
        (endeWohngeld, juni),
        ('Weiterantrag Wohngeld – bewilligt bis 31.12.2027', tag(2027, 11, 1)),
      ]);
    });

    test('bleibt bei einem Tag Abstand, bei anderer Einnahme und bei Verweis ins Leere',
        () async {
      final e = await lauf.einnahme('Wohngeld', ende: juni);
      final andere = await lauf.einnahme('Nebenjob');
      final id = await lauf.bescheid(tag(2027, 1, 1), juni, einnahmeId: e);
      await lauf.oeffne(stichtag);
      expect(await beide(stichtag), [(wohngeld, juni)]);

      for (final bis in [tag(2027, 6, 29), tag(2027, 7, 1)]) {
        await aendere(id, BewilligungenCompanion(bis: Value(bis)), (b) => b.bis == bis);
        expect(await beide(stichtag), contains((endeWohngeld, juni)), reason: '$bis');
        expect(await beide(stichtag), hasLength(2), reason: '$bis');
      }
      for (final verweis in [andere, 99, null]) {
        await aendere(
          id,
          BewilligungenCompanion(bis: Value(juni), einnahmeId: Value(verweis)),
          (b) => b.bis == juni && b.einnahmeId == verweis,
        );
        expect(await beide(stichtag), [(endeWohngeld, juni), (wohngeld, juni)],
            reason: '$verweis');
      }
    });

    test('eine andere Einnahme und eine Ausgabe mit derselben Nummer enden weiter', () async {
      final e = await lauf.einnahme('Wohngeld', ende: juni);
      await lauf.einnahme('Nebenjob', ende: juni);
      final a = await lauf.ausgabe('Musikschule', null, ende: juni);
      expect(a, e);
      await lauf.bescheid(tag(2027, 1, 1), juni, einnahmeId: e);
      await lauf.oeffne(stichtag);
      expect(await lauf.zeilen(stichtag, {antrag, endet, Terminart.ausgabeEndet}), [
        ('Einnahme endet: Nebenjob', juni),
        ('Ausgabe endet: Musikschule', juni),
        (wohngeld, juni),
      ]);
    });

    test('ein Verweis auf den ersten Eintrag einer geteilten Einnahme genügt', () async {
      final erster = await lauf.einnahme('Wohngeld', ende: tag(2026, 12, 31));
      await lauf.einnahme('Wohngeld', beginn: tag(2027, 1, 1), ende: juni);
      await lauf.bescheid(tag(2027, 1, 1), juni, einnahmeId: erster);
      await lauf.oeffne(stichtag);
      expect(await beide(stichtag), [(wohngeld, juni)]);
    });

    test('auch neben einer gleichnamigen, deren Betrag sich am selben Tag ändert', () async {
      final erster = await lauf.einnahme('Wohngeld', ende: tag(2026, 12, 31));
      final zweiter = await lauf.einnahme('Wohngeld', beginn: tag(2027, 1, 1), ende: juni);
      final andere = await lauf.einnahme('Wohngeld', beginn: tag(2026, 5, 1));
      for (final id in [zweiter, andere]) {
        await u.db.into(u.db.einnahmenstaende).insert(EinnahmenstaendeCompanion.insert(
              einnahmeId: id,
              gueltigAb: tag(2027, 4, 1),
              betrag: 200,
            ));
      }
      final id = await lauf.bescheid(tag(2027, 1, 1), juni, einnahmeId: erster);
      await lauf.oeffne(stichtag);
      expect(await beide(stichtag), [(wohngeld, juni)]);

      // Ein Verweis auf die andere trifft dieses Ende nicht.
      await aendere(
        id,
        BewilligungenCompanion(einnahmeId: Value(andere)),
        (b) => b.einnahmeId == andere,
      );
      expect(await beide(stichtag), [(endeWohngeld, juni), (wohngeld, juni)]);
    });

    test('fehlt es, steht bis zum Ende immer der Termin der Bewilligung da', () async {
      await lauf.oeffne(tag(2027, 1, 1), vorschau: 3);
      final e = await lauf.einnahme('Wohngeld', ende: juni);
      await u.sobald(terminlisteProvider, (l) => l.hasValue);
      final tage = [for (var i = 0; i < 181; i++) tag(2027, 1, 1 + i)];
      expect(tage.last, juni);
      await lauf.oeffne(tage.first, vorschau: 3);
      final ohne = {for (final t in tage) t: await beide(t)};

      await lauf.bescheid(tag(2027, 1, 1), juni, einnahmeId: e);
      await lauf.oeffne(tage.first, vorschau: 3);
      var ersetzt = 0;
      for (final t in tage) {
        final mit = await beide(t);
        expect(mit.where((z) => z.$1 == endeWohngeld), isEmpty, reason: '$t');
        if (ohne[t]!.isEmpty) continue;
        ersetzt++;
        expect(mit, hasLength(1), reason: '$t');
      }
      // Vom 30.03. bis zum 30.06.: In diesen Tagen reicht die Vorschau bis zum Ende.
      expect(ersetzt, 93);
    });
  });

  group('Bewilligungen nicht lesbar oder noch nicht da', () {
    test('ein Lesefehler nimmt nur die Weiteranträge mit', () async {
      final e = await lauf.einnahme('Wohngeld', ende: juni);
      await lauf.bescheid(tag(2027, 1, 1), juni, einnahmeId: e);
      await u.db.customStatement('ALTER TABLE bewilligungen RENAME COLUMN art TO weg');
      await lauf.oeffne(tag(2027, 6, 1));
      expect(u.container.read(weiterantraegeProvider).hasError, isTrue);
      expect(await beide(tag(2027, 6, 1)), [('Einnahme endet: Wohngeld', juni)]);
      expect(u.container.read(vormerktermineProvider).requireValue.termine, hasLength(1));
      expect(u.container.read(fehlendeTerminartenProvider), {antrag});
    });

    test('werden die Bewilligungen neu gelesen, lädt die Liste kurz und ist dann dieselbe',
        () async {
      final e = await lauf.einnahme('Wohngeld', ende: juni);
      await lauf.bescheid(tag(2027, 1, 1), juni, einnahmeId: e);
      await lauf.oeffne(tag(2027, 6, 1));
      u.container.invalidate(bewilligungenProvider);
      final laedt = u.container.read(terminlisteProvider);
      expect((laedt.isLoading, laedt.hasValue), (true, false));
      expect([
        for (final t in (await u.wert(terminlisteProvider)).termine)
          (t.eintrag.bezeichnung, t.datum),
      ], [(wohngeld, juni)]);
    });

    // Einen alten Wert neben „lädt“ meldet der Anbieter der Weiteranträge heute
    // nicht; hier ist er gestellt.
    test('ohne Wert lädt die Liste; ein alter Wert hält sie, ein Fehler schlägt ihn',
        () async {
      final e = await lauf.einnahme('Wohngeld', ende: juni);
      await lauf.bescheid(tag(2027, 1, 1), juni, einnahmeId: e);
      await lauf.oeffne(tag(2027, 6, 1));
      final antraege = u.container.read(weiterantraegeProvider);

      AsyncValue<List<Weiterantrag>> stand = antraege;
      await lauf.oeffne(
        tag(2027, 6, 1),
        dazu: [weiterantraegeProvider.overrideWith((ref) => stand)],
      );
      AsyncValue<Terminliste> setze(AsyncValue<List<Weiterantrag>> neu) {
        stand = neu;
        u.container.invalidate(weiterantraegeProvider);
        return u.container.read(terminlisteProvider);
      }

      List<Terminart?> arten(AsyncValue<Terminliste> liste) =>
          [for (final t in liste.requireValue.termine) t.eintrag.art];

      final laedt = setze(const AsyncLoading());
      expect((laedt.isLoading, laedt.hasValue), (true, false));
      expect(u.container.read(fehlendeTerminartenProvider), isEmpty);

      // ignore: invalid_use_of_internal_member
      expect(arten(setze(const AsyncLoading<List<Weiterantrag>>().copyWithPrevious(antraege))),
          [antrag]);

      final fehler = AsyncError<List<Weiterantrag>>(StateError('weg'), StackTrace.empty)
          // ignore: invalid_use_of_internal_member
          .copyWithPrevious(antraege);
      expect((fehler.hasError, fehler.hasValue), (true, true));
      expect(arten(setze(fehler)), [endet]);
      expect(u.container.read(fehlendeTerminartenProvider), {antrag});
    });
  });
}
