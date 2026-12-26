// Die Vorauszahlungen für Karte, Dialoge und Termine und wie sie in die
// Schätzung eines Steuerjahres eingehen.
import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/posten_repository.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/domain/steuer/steuerschaetzung.dart';
import 'package:finanzplanung/domain/steuer/vorauszahlungen.dart';
import 'package:finanzplanung/ui/posten/posten_anbieter.dart';
import 'package:finanzplanung/ui/steuer/erklaerungen_anbieter.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/steuer/vorauszahlungen_anbieter.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

  final beschaedigt = isA<UnsupportedError>()
      .having((e) => e.message, 'message', contains('keinen gültigen Betrag'));

  Future<Steuerschaetzung> schaetzung(int jahr) async =>
      (await u.wert(steueruebersichtFuerProvider(jahr))).schaetzung;

  Future<int> ausgabe(String bezeichnung, {DateTime? beginn, DateTime? ende}) =>
      u.db.into(u.db.ausgaben).insert(AusgabenCompanion.insert(
            bezeichnung: bezeichnung,
            kategorie: 'Steuern',
            art: 'Fix',
            betrag: 275,
            intervall: 'vierteljährlich',
            beginn: Value(beginn),
            ende: Value(ende),
          ));

  /// Eine Zeile mit einer Person, die es in der App nicht gibt.
  Future<void> fremdeRate(DateTime faelligAm) =>
      u.db.into(u.db.steuervorauszahlungen).insert(SteuervorauszahlungenCompanion.insert(
            steuerjahr: faelligAm.year,
            person: 'Haushalt',
            faelligAm: faelligAm,
            einkommensteuer: const Value(99),
          ));

  group('Raten eines Jahres', () {
    test('nach Zahltag und Nummer, ohne andere Jahre und unbekannte Personen', () async {
      final spaet = await u.rate(tag(2026, 12, 10));
      final frueh = await u.rate(tag(2026, 3, 10), wer: p2);
      final gleich = await u.rate(tag(2026, 3, 10));
      await u.rate(tag(2027, 3, 10));
      await fremdeRate(tag(2026, 6, 10));
      u.starte();
      final raten = await u.wert(ratenDesJahresProvider(2026));
      expect([for (final r in raten) r.id], [frueh, gleich, spaet]);
      expect(await u.wert(ratenDesJahresProvider(2025)), isEmpty);
    });
  });

  group('Raten mit Namen', () {
    test('alle Jahre, offene und bezahlte; Namen sagt die Form ihres Jahres', () async {
      await u.einstellungForm(Steuerform.allein);
      await u.haushalt(2025, 'einzeln');
      await u.rate(tag(2026, 3, 10), wer: p2);
      await u.rate(tag(2026, 3, 10));
      await u.rate(tag(2025, 12, 10), bezahltAm: tag(2025, 12, 9));
      await u.rate(tag(2025, 9, 10), wer: gemeinsam);
      await u.rate(tag(2026, 6, 10), wer: gemeinsam);
      await fremdeRate(tag(2026, 6, 10));
      u.starte();
      final lagen = await u.wert(vorauszahlungslagenProvider);
      expect([for (final l in lagen) (l.rate.zahltag, l.name, l.hatTermin)], [
        (tag(2025, 9, 10), null, true),
        (tag(2025, 12, 10), 'Markus', false),
        // Bei einer Person fiele Petras Rate ohne Namen nicht auf.
        (tag(2026, 3, 10), 'Petra', true),
        (tag(2026, 3, 10), null, true),
        (tag(2026, 6, 10), null, true),
      ]);
    });

    test('ist ein Steuerbeleg nicht lesbar, bleiben alle Raten und nennen ihre Person', () async {
      await u.einstellungForm(Steuerform.allein);
      await u.rate(tag(2026, 3, 10));
      await u.rate(tag(2026, 6, 10), wer: p2);
      await u.rate(tag(2026, 9, 10), wer: gemeinsam);
      await u.beleg(tag(2026, 11, 18), 100);
      await u.db.customStatement("UPDATE steuerbelege SET datum = '2026-11-18 00:00:00'");
      u.starte();
      // Welche Form das Jahr hat, ist jetzt offen: Lieber ein Name zu viel.
      expect(await u.fehler(jahresformProvider(2026)), isNotNull);
      final lagen = await u.wert(vorauszahlungslagenProvider);
      expect([for (final l in lagen) (l.rate.zahltag, l.name)], [
        (tag(2026, 3, 10), 'Markus'),
        (tag(2026, 6, 10), 'Petra'),
        (tag(2026, 9, 10), null),
      ]);
    });

    test('eine beschädigte Rate fehlt, die anderen bleiben', () async {
      await u.rate(tag(2026, 3, 10), einkommensteuer: double.infinity);
      final heil = await u.rate(tag(2026, 6, 10));
      u.starte();
      final lagen = await u.wert(vorauszahlungslagenProvider);
      expect([for (final l in lagen) l.rate.id], [heil]);
    });
  });

  group('Karte', () {
    test('Stand, Ausgabe und Summen', () async {
      await u.einstellungForm(Steuerform.allein);
      final abschlag = await ausgabe('Vorauszahlung Finanzamt');
      await u.rate(tag(2026, 3, 10), bezahltAm: tag(2026, 3, 9), ausgabeId: abschlag);
      await u.rate(tag(2026, 9, 10), ausgabeId: abschlag + 1);
      await u.rate(tag(2026, 12, 10));
      u.starte();
      final k = await u.wert(ratenkarteProvider(2026));
      expect((k.steuerjahr, k.form, k.mitPersonen), (2026, Steuerform.allein, false));
      expect((k.summe, k.bezahlt, k.anzahlBezahlt), (825, 275, 1));
      expect([for (final z in k.zeilen) (z.stand, z.ausgabe, z.ausgabeFehlt, z.unpassend)], [
        (Ratenstand.bezahlt, 'Vorauszahlung Finanzamt', false, false),
        (Ratenstand.ueberfaellig, null, true, false),
        (Ratenstand.offen, null, false, false),
      ]);
      final leer = await u.wert(ratenkarteProvider(2027));
      expect((leer.zeilen.length, leer.summe, leer.anzahlBezahlt), (0, 0, 0));
    });

    test('wem eine Rate gehört, steht dabei, sobald es mehrere sein können', () async {
      Future<(bool, List<bool>)> karte(Steuerform form, List<Belegperson> personen) async {
        await u.db.delete(u.db.steuervorauszahlungen).go();
        await u.einstellungForm(form);
        for (final wer in personen) {
          await u.rate(tag(2026, 3, 10), wer: wer);
        }
        u.starte();
        final k = await u.wert(ratenkarteProvider(2026));
        return (k.mitPersonen, [for (final z in k.zeilen) z.unpassend]);
      }

      for (final (form, personen, mitPersonen, unpassend) in [
        (Steuerform.allein, [p1, p1], false, [false, false]),
        (Steuerform.allein, [gemeinsam], false, [false]),
        (Steuerform.allein, [gemeinsam, p1], true, [false, false]),
        (Steuerform.allein, [p2], true, [true]),
        (Steuerform.zusammen, [p1], true, [false]),
        (Steuerform.einzeln, [gemeinsam], true, [false]),
        (Steuerform.unverheiratet, [gemeinsam, p2], true, [true, false]),
      ]) {
        final (mit, nicht) = await karte(form, personen);
        expect(mit, mitPersonen, reason: '$form $personen');
        expect(nicht, unpassend, reason: '$form $personen');
      }
    });
  });

  group('Karte und Ausgaben', () {
    final ausgaben = postenzeilenProvider(Postenart.ausgabe);

    test('sind allein die Ausgaben nicht lesbar, fehlen nur Karte und Dialoge', () async {
      await u.einstellungForm(Steuerform.allein);
      await u.rate(tag(2026, 3, 10), bezahltAm: tag(2026, 3, 9));
      u.starte(dazu: [
        ausgaben.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
      ]);
      expect(await u.fehler(ratenkarteProvider(2026)), isA<StateError>());
      expect(await u.fehler(ratengrundlageProvider(2026)), isA<StateError>());
      expect(await u.wert(vorauszahlungslagenProvider), hasLength(1));
      expect((await schaetzung(2026)).vorauszahlungen, 275);
    });

    test('solange die Ausgaben laden, lädt die Karte und sonst nichts', () async {
      await u.einstellungForm(Steuerform.allein);
      await u.rate(tag(2026, 3, 10), bezahltAm: tag(2026, 3, 9));
      final frei = Completer<void>();
      u.starte(dazu: [
        ausgaben.overrideWith((ref) => zurueckgehalten(
            ref.watch(postenRepositoryProvider).beobachte(Postenart.ausgabe), frei.future)),
      ]);
      u.container
        ..listen(ratenkarteProvider(2026), (_, _) {})
        ..listen(ratengrundlageProvider(2026), (_, _) {});
      expect(await u.wert(vorauszahlungslagenProvider), hasLength(1));
      expect((await schaetzung(2026)).vorauszahlungen, 275);
      for (final AsyncValue<Object> w in [
        u.container.read(ratenkarteProvider(2026)),
        u.container.read(ratengrundlageProvider(2026)),
      ]) {
        expect((w.isLoading, w.hasValue, w.hasError), (true, false, false));
      }
      frei.complete();
      expect((await u.wert(ratenkarteProvider(2026))).summe, 275);
      expect((await u.wert(ratengrundlageProvider(2026))).raten, hasLength(1));
    });

    test('am Tag nach dem Zahltag wird eine offene Rate überfällig, ohne Neuaufbau', () async {
      await u.rate(tag(2026, 12, 10));
      await u.rate(tag(2026, 12, 11));
      var jetzt = DateTime(2026, 12, 10, 23, 59);
      u.starte(uhr: () => jetzt);
      u.container.listen(ratenkarteProvider(2026), (_, _) {});
      List<Ratenstand> staende(Ratenkarte k) => [for (final z in k.zeilen) z.stand];
      expect(staende(await u.wert(ratenkarteProvider(2026))),
          [Ratenstand.offen, Ratenstand.offen]);
      jetzt = DateTime(2026, 12, 11);
      u.container.invalidate(stichtagProvider);
      expect(staende(await u.wert(ratenkarteProvider(2026))),
          [Ratenstand.ueberfaellig, Ratenstand.offen]);
    });

    test('Karte, Dialoge und Namen brauchen weder Schätzung noch Terminliste', () async {
      await u.rate(tag(2026, 12, 10));
      Never gebraucht(String was) => throw StateError('$was gebraucht');
      u.starte(dazu: [
        steueruebersichtFuerProvider.overrideWith((ref, jahr) => gebraucht('Schätzung')),
        steueruebersichtProvider.overrideWith((ref) => gebraucht('Schätzung')),
        erklaerungsjahrProvider.overrideWith((ref, jahr) => gebraucht('Erklärungen')),
        offeneErklaerungenProvider.overrideWith((ref) => gebraucht('offene Erklärungen')),
        rohtermineProvider.overrideWith((ref) => gebraucht('rohe Termine')),
        erinnerungstermineProvider.overrideWith((ref) => gebraucht('Erinnerungen')),
        terminlisteProvider.overrideWith((ref) => gebraucht('Terminliste')),
      ]);
      expect((await u.wert(ratenkarteProvider(2026))).zeilen, hasLength(1));
      expect((await u.wert(ratengrundlageProvider(2026))).raten, hasLength(1));
      expect(await u.wert(vorauszahlungslagenProvider), hasLength(1));
    });
  });

  group('Schätzung', () {
    test('sie wechselt am 1. Januar mit dem Stichtag, ohne Neuaufbau', () async {
      await u.einstellungForm(Steuerform.allein);
      await u.lohn(2026, p1);
      await u.rate(tag(2026, 9, 10), bezahltAm: tag(2026, 9, 9));
      await u.rate(tag(2026, 12, 10));
      var jetzt = DateTime(2026, 12, 31, 12);
      u.starte(uhr: () => jetzt);
      u.container.listen(steueruebersichtFuerProvider(2026), (_, _) {});
      final vorher = await schaetzung(2026);
      expect((vorher.vorauszahlungen, vorher.vorauszahlungenGeplant), (550, 275));
      expect(vorher.person1.kirchensteuerAusRaten, (gezahlt: 20, geplant: 20));

      jetzt = DateTime(2027, 1, 1, 12);
      u.container.invalidate(stichtagProvider);
      final danach = (await u.sobald(steueruebersichtFuerProvider(2026),
              (w) => w.hasValue && w.requireValue.schaetzung.vorauszahlungenGeplant == 0))
          .requireValue
          .schaetzung;
      expect(danach.vorauszahlungen, 275);
      expect(danach.raten.offenNachJahresende, hasLength(1));
      expect(danach.person1.kirchensteuerAusRaten, (gezahlt: 20, geplant: 0));
    });

    test('die Kirchensteuer zählt im Jahr der Zahlung, die Anrechnung im Steuerjahr', () async {
      await u.einstellungForm(Steuerform.allein);
      await u.rate(tag(2026, 12, 10), bezahltAm: tag(2027, 1, 5));
      u.starte(stichtag: tag(2027, 2, 1));
      final (alt, neu) = (await schaetzung(2026), await schaetzung(2027));
      expect((alt.vorauszahlungen, neu.vorauszahlungen), (275, 0));
      expect(alt.person1.kirchensteuerAusRaten, keinKirchensteueranteil);
      expect(neu.person1.kirchensteuerAusRaten, (gezahlt: 20, geplant: 0));
    });

    test('ob eine Rate passt, sagt die Form ihres eigenen Steuerjahres', () async {
      await u.haushalt(2025, 'zusammen');
      await u.haushalt(2026, 'unverheiratet');
      await u.haushalt(2027, 'zusammen');
      await u.rate(tag(2025, 12, 10), wer: gemeinsam, bezahltAm: tag(2026, 1, 5));
      await u.rate(tag(2026, 12, 10), wer: gemeinsam, bezahltAm: tag(2027, 1, 5));
      u.starte(stichtag: tag(2027, 2, 1));
      final [s2025, s2026, s2027] = [
        for (final jahr in [2025, 2026, 2027]) await schaetzung(jahr),
      ];
      expect([for (final s in [s2025, s2026, s2027]) s.vorauszahlungen], [275, 0, 0]);
      List<Kirchensteueranteil> kirche(Steuerschaetzung s) =>
          [s.person1.kirchensteuerAusRaten, s.person2.kirchensteuerAusRaten];
      expect(kirche(s2025), [keinKirchensteueranteil, keinKirchensteueranteil]);
      expect(kirche(s2026), [(gezahlt: 10, geplant: 0), (gezahlt: 10, geplant: 0)]);
      expect(kirche(s2027), [keinKirchensteueranteil, keinKirchensteueranteil]);
      expect(s2026.raten.unpassend, hasLength(1));
    });

    test('lassen sich die Raten nicht lesen, gibt es keine Schätzung', () async {
      await u.lohn(2026, p1);
      u.starte(dazu: [
        vorauszahlungenProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
      ]);
      expect(await u.fehler(steueruebersichtFuerProvider(2026)), isA<StateError>());
      expect(await u.fehler(jahresformProvider(2026)), isA<StateError>());
      expect(await u.fehler(ratenkarteProvider(2026)), isA<StateError>());
      expect(await u.fehler(ratengrundlageProvider(2026)), isA<StateError>());
      expect(await u.fehler(vorauszahlungslagenProvider), isA<StateError>());
    });

    test('ein beschädigter Betrag trifft Steuerjahr und Jahr der Zahlung, sonst keines', () async {
      await u.einstellungForm(Steuerform.allein);
      await u.rate(tag(2026, 12, 10),
          kirchensteuer: double.infinity, bezahltAm: tag(2027, 1, 5));
      u.starte(stichtag: tag(2027, 2, 1));
      for (final jahr in [2026, 2027]) {
        expect(await u.fehler(steueruebersichtFuerProvider(jahr)), beschaedigt, reason: '$jahr');
      }
      expect((await schaetzung(2025)).vorauszahlungen, 0);
      expect((await schaetzung(2028)).vorauszahlungen, 0);
      // Die Karte gehört nur zum Steuerjahr der Rate.
      expect(await u.fehler(ratenkarteProvider(2026)), beschaedigt);
      expect((await u.wert(ratenkarteProvider(2027))).zeilen, isEmpty);
    });

    test('beschädigt und unpassend: Die Schätzung rechnet, die Karte ist ein Fehler', () async {
      await u.einstellungForm(Steuerform.allein);
      await u.lohn(2026, p1);
      u.starte();
      final ohne = (await schaetzung(2026)).erstattung;
      await u.rate(tag(2026, 3, 10), wer: p2, einkommensteuer: double.infinity);
      u.starte();
      final s = await schaetzung(2026);
      expect(s.erstattung, ohne);
      expect(s.raten.unpassend, hasLength(1));
      expect(await u.fehler(ratenkarteProvider(2026)), beschaedigt);
    });

    test('beschädigt und offen nach dem Jahresende: ebenso', () async {
      await u.einstellungForm(Steuerform.allein);
      await u.rate(tag(2026, 12, 10), einkommensteuer: double.infinity);
      u.starte(stichtag: tag(2026, 12, 31));
      expect(await u.fehler(steueruebersichtFuerProvider(2026)), beschaedigt);
      u.starte(stichtag: tag(2027, 1, 1));
      expect((await schaetzung(2026)).raten.offenNachJahresende, hasLength(1));
      expect(await u.fehler(ratenkarteProvider(2026)), beschaedigt);
    });
  });

  group('Form des Jahres', () {
    test('eine Rate von Person 2 macht aus der Annahme „allein“ „unverheiratet“', () async {
      await u.person(p2, const PersonenCompanion(name: Value('Person 2')));
      await u.lohn(2026, p1);
      u.starte();
      expect(await u.wert(jahresformProvider(2026)), (form: Steuerform.allein, angenommen: true));
      expect((await u.wert(steueruebersichtFuerProvider(2026))).person2Benutzt, isFalse);
      // Auch eine Rate, bei der nichts zu zahlen ist.
      await u.rate(tag(2026, 3, 10),
          wer: p2, einkommensteuer: 0, soli: 0, kirchensteuer: 0);
      u.starte();
      expect(await u.wert(jahresformProvider(2026)),
          (form: Steuerform.unverheiratet, angenommen: true));
      expect((await u.wert(steueruebersichtFuerProvider(2026))).person2Benutzt, isTrue);
      expect(await u.wert(jahresformProvider(2027)), (form: Steuerform.allein, angenommen: true));
    });

    test('Karte, Form und Namen bleiben stehen, während die Quellen neu gelesen werden',
        () async {
      await u.einstellungForm(Steuerform.einzeln);
      await u.rate(tag(2026, 3, 10));
      u.starte();
      final anbieter = [
        ratenkarteProvider(2026),
        jahresformProvider(2026),
        vorauszahlungslagenProvider,
        ratengrundlageProvider(2026),
      ];
      for (final a in anbieter) {
        await u.sobald(a, (w) => w.hasValue);
      }
      var luecken = 0;
      for (final a in anbieter) {
        u.container.listen(a, (_, neu) {
          if (!neu.hasValue) luecken++;
        }, fireImmediately: true);
      }
      u.container
        ..invalidate(vorauszahlungenProvider)
        ..invalidate(personenProvider)
        ..invalidate(einstellungenProvider)
        ..invalidate(postenzeilenProvider(Postenart.ausgabe));
      expect(u.container.read(vorauszahlungenProvider).isLoading, isTrue);
      for (final a in anbieter) {
        expect(u.container.read(a).hasValue, isTrue);
      }
      await u.container.read(vorauszahlungenProvider.future);
      await u.container.read(personenProvider.future);
      await u.container.pump();
      expect(luecken, 0);
    });
  });

  group('Grundlage der Dialoge', () {
    test('Personen, Namen, Raten beider Jahre und noch laufende Ausgaben', () async {
      await u.einstellungForm(Steuerform.einzeln);
      final zweite = await ausgabe('vorauszahlung Finanzamt');
      final erste = await ausgabe('Strom', ende: tag(2027, 1, 1));
      await ausgabe('Miete', ende: tag(2026, 12, 31));
      final dritte = await ausgabe('Zeitung', beginn: tag(2028, 1, 1));
      final vorjahr = await u.rate(tag(2026, 12, 10), ausgabeId: zweite);
      final rate = await u.rate(tag(2027, 3, 10), einkommensteuer: double.infinity);
      await u.rate(tag(2025, 3, 10));
      u.starte();
      final g = await u.wert(ratengrundlageProvider(2027));
      expect((g.steuerjahr, g.form, g.formAngenommen), (2027, Steuerform.einzeln, false));
      expect(g.personen, [gemeinsam, p1, p2]);
      expect(g.namen, ('Markus', 'Petra'));
      expect([for (final r in g.raten) r.id], [rate]);
      expect([for (final r in g.ratenVorjahr) r.id], [vorjahr]);
      expect([for (final a in g.ausgaben) a.id], [erste, zweite, dritte]);
    });

    test('Person 2 ist bei „allein“ nur wählbar, solange das angenommen ist', () async {
      await u.person(p2, const PersonenCompanion(name: Value('Person 2')));
      u.starte();
      var g = await u.wert(ratengrundlageProvider(2026));
      expect((g.form, g.formAngenommen), (Steuerform.allein, true));
      expect(g.personen, [p1, p2]);
      await u.einstellungForm(Steuerform.allein);
      u.starte();
      g = await u.wert(ratengrundlageProvider(2026));
      expect(g.formAngenommen, isFalse);
      expect(g.personen, [p1]);
    });
  });
}
