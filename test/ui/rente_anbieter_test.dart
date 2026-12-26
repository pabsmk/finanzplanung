// Die Rentenübersicht: Pflegebeitrag nach der Angabe zu Kindern und wessen
// Angabe fehlt oder zu prüfen ist.
import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/einstellungen_repository.dart';
import 'package:finanzplanung/data/steuer_repository.dart';
import 'package:finanzplanung/domain/rente/rente.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/ui/einstellungen/einstellungen_anbieter.dart';
import 'package:finanzplanung/ui/rente/rente_anbieter.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'steuerumgebung.dart';

void main() {
  late Steuerumgebung u;

  setUp(() async {
    u = Steuerumgebung();
    await u.vorbereiten();
    await u.namen();
  });
  tearDown(() => u.schliesse());

  Future<Rentenuebersicht> uebersicht({DateTime? stichtag}) {
    u.starte(stichtag: stichtag);
    return u.wert(rentenuebersichtProvider);
  }

  Future<void> rente(Belegperson wer, {double gesetzlich = 1500, double betrieb = 0}) =>
      u.db.into(u.db.rentenangaben).insertOnConflictUpdate(RentenangabenCompanion.insert(
            person: wer.bezeichnung,
            gesetzlicheRente: Value(gesetzlich),
            betriebsrente: Value(betrieb),
          ));
  Future<void> angabe(Belegperson wer, bool? hatKinder) =>
      u.person(wer, PersonenCompanion(elterneigenschaft: Value(hatKinder)));
  Future<void> kinder(int anzahl) =>
      u.db.setzeEinstellung(Einstellung.anzahlKinder, '$anzahl');

  /// Bei wem die Angabe fehlt und bei wem sie zu prüfen ist.
  Future<(List<String>, List<String>)> betroffen() async {
    final r = await uebersicht();
    return (r.kinderangabeFehlt, r.kinderangabePruefen);
  }

  /// Vergleicht den Inhalt; Listen in Records sind sonst nur bei Identität
  /// gleich.
  Future<void> erwarte({List<String> fehlt = const [], List<String> pruefen = const []}) async {
    final (f, p) = await betroffen();
    expect(f, fehlt, reason: 'fehlt');
    expect(p, pruefen, reason: 'prüfen');
  }

  test('die Angabe der Person steuert ihren Pflegebeitrag', () async {
    await rente(p1);
    await rente(p2, gesetzlich: 1240);
    await angabe(p1, true);
    await angabe(p2, false);
    final plan = (await uebersicht()).planung;
    expect(
      (plan.person1.pflegebeitragsgrund, plan.person2.pflegebeitragsgrund),
      (Pflegebeitragsgrund.kinderAngegeben, Pflegebeitragsgrund.kinderlosAngegeben),
    );
    expect((plan.person1.pflegeversicherung, plan.person2.pflegeversicherung), (-54, -52.08));
  });

  test('ohne Angabe und ohne Kind fehlt sie bei beiden', () async {
    await rente(p1);
    await rente(p2);
    await erwarte(fehlt: [steuerPerson1, steuerPerson2]);
    final r = await uebersicht();
    expect((r.personen.$1?.name, r.personen.$2?.name), ('Markus', 'Petra'));
    expect(r.personFuer(r.kinderangabeFehlt)?.name, 'Markus');
    expect(r.personFuer(r.kinderangabePruefen), isNull);
  });

  test('ist nur eine Person betroffen, geht es nur um sie', () async {
    await rente(p1);
    await rente(p2);
    await angabe(p1, true);
    await erwarte(fehlt: [steuerPerson2]);
    final r = await uebersicht();
    expect(r.personFuer(r.kinderangabeFehlt)?.name, 'Petra');
    // „Nein“ ohne Kind im Haushalt ist eine Angabe und nicht zu prüfen.
    await angabe(p2, false);
    await erwarte();
  });

  test('vor 1940 Geborene brauchen keine Angabe', () async {
    await rente(p1);
    await u.person(p1, PersonenCompanion(geburtsdatum: Value(tag(1939, 12, 31))));
    await erwarte();
    // Auch „Nein“ trotz Kind bleibt ohne Folge.
    await angabe(p1, false);
    await kinder(1);
    await erwarte();
    await angabe(p1, null);
    await kinder(0);
    await u.person(p1, PersonenCompanion(geburtsdatum: Value(tag(1940, 1, 1))));
    await erwarte(fehlt: [steuerPerson1]);
  });

  test('ein Kind im Haushalt ersetzt die Angabe', () async {
    await rente(p1);
    await rente(p2);
    await kinder(1);
    await erwarte();
  });

  test('ohne gesetzliche Rente ist nichts zu fragen', () async {
    await rente(p1, gesetzlich: 0, betrieb: 400);
    await erwarte();
    await angabe(p1, false);
    await kinder(2);
    await erwarte();
  });

  test('es zählt die gesetzliche Rente, die am Stichtag gilt', () async {
    await rente(p1, gesetzlich: 0);
    await u.db.into(u.db.rentenanpassungen).insert(RentenanpassungenCompanion.insert(
          person: p1.bezeichnung,
          gueltigAb: tag(2027, 1, 1),
          gesetzlicheRente: const Value(800),
        ));
    expect((await uebersicht(stichtag: tag(2026, 12, 31))).kinderangabeFehlt, isEmpty);
    expect((await uebersicht(stichtag: tag(2027, 1, 1))).kinderangabeFehlt, [steuerPerson1]);
  });

  test('„Nein“ trotz Kind im Haushalt ist zu prüfen, gerechnet wird mit „Nein“', () async {
    await rente(p1);
    await rente(p2);
    await kinder(1);
    await angabe(p2, false);
    await erwarte(pruefen: [steuerPerson2]);
    final r = await uebersicht();
    expect(r.personFuer(r.kinderangabePruefen)?.name, 'Petra');
    expect((r.planung.person1.pflegeversicherung, r.planung.person2.pflegeversicherung),
        (-54, -63));
    expect(r.planung.person2.kinder, 1);
    await angabe(p1, false);
    await erwarte(pruefen: [steuerPerson1, steuerPerson2]);
  });

  test('fehlt eine Personenzeile, gilt die nächste betroffene Person oder keine', () async {
    await rente(p1);
    await rente(p2);
    Future<void> loesche(Belegperson wer) =>
        (u.db.delete(u.db.personen)..where((p) => p.person.equals(wer.bezeichnung))).go();
    await loesche(p1);
    var r = await uebersicht();
    expect(r.personen.$1, isNull);
    expect(r.kinderangabeFehlt, [steuerPerson1, steuerPerson2]);
    expect(r.personFuer(r.kinderangabeFehlt)?.name, 'Petra');
    expect(r.personFuer([steuerPerson1]), isNull);
    await loesche(p2);
    r = await uebersicht();
    expect(r.kinderangabeFehlt, [steuerPerson1, steuerPerson2]);
    expect(r.personFuer(r.kinderangabeFehlt), isNull);
  });

  test('eine offene Übersicht folgt der gespeicherten Angabe von selbst', () async {
    await rente(p1);
    final r = await uebersicht();
    final id = r.personen.$1!.id;
    final abo = u.container.listen(rentenuebersichtProvider, (_, _) {});
    expect(r.kinderangabeFehlt, [steuerPerson1]);
    for (final (hatKinder, beitrag, fehlt) in [
      (true, -54.0, <String>[]),
      (false, -63.0, <String>[]),
      (null, -63.0, [steuerPerson1]),
    ]) {
      await EinstellungenRepository(u.db)
          .speicherePerson(id, PersonenCompanion(elterneigenschaft: Value(hatKinder)));
      final neu = (await u.sobald(rentenuebersichtProvider,
              (w) => w.hasValue && w.requireValue.personen.$1?.elterneigenschaft == hatKinder))
          .requireValue;
      expect(neu.planung.person1.pflegeversicherung, beitrag, reason: '$hatKinder');
      expect(neu.kinderangabeFehlt, fehlt, reason: '$hatKinder');
    }
    abo.close();
  });

  group('jede Quelle einzeln', () {
    final quellen = <String, Override Function(Future<void> frei)>{
      'Personen': (frei) => personenProvider
          .overrideWith((ref) => zurueckgehalten(u.db.select(u.db.personen).watch(), frei)),
      'Renten': (frei) => steuerRepositoryProvider
          .overrideWithValue(GehaltenesSteuerRepository(u.db, 'renten', frei)),
      'Anpassungen': (frei) => steuerRepositoryProvider
          .overrideWithValue(GehaltenesSteuerRepository(u.db, 'anpassungen', frei)),
      'Einstellungen': (frei) => einstellungenProvider
          .overrideWith((ref) => zurueckgehalten(u.einstellungen(), frei)),
      'Parameter': (frei) => parameterzeilenProvider
          .overrideWith((ref) => zurueckgehalten(u.db.select(u.db.parameterwerte).watch(), frei)),
    };
    for (final MapEntry(key: name, value: halte) in quellen.entries) {
      test('$name: solange sie lädt, gibt es keine Übersicht', () async {
        await rente(p1);
        final frei = Completer<void>();
        u.starte(dazu: [halte(frei.future)]);
        final abo = u.container.listen(rentenuebersichtProvider, (_, _) {});
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect((abo.read().isLoading, abo.read().hasValue), (true, false));
        frei.complete();
        expect((await u.wert(rentenuebersichtProvider)).kinderangabeFehlt, [steuerPerson1]);
      });

      test('$name: ein Lesefehler ist ein Fehler', () async {
        final frei = Completer<void>();
        u.starte(dazu: [halte(frei.future)]);
        final abo = u.container.listen(rentenuebersichtProvider, (_, _) {});
        await Future<void>.delayed(const Duration(milliseconds: 20));
        frei.completeError(StateError('nicht lesbar'));
        expect(
          await u.fehler(rentenuebersichtProvider),
          isA<StateError>().having((f) => f.message, 'Text', 'nicht lesbar'),
        );
        expect(abo.read().hasValue, isFalse);
      });
    }
  });
}
