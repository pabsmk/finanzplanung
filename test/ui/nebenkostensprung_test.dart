// Die Wege in „Zähler & Nebenkosten“: von der Startseite, aus der Checkliste, von
// einem Steuerbeleg – und dass ein Ziel genau einmal wirkt, auch bei schon offenem
// Modul.
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/datenbankstart.dart';
import 'package:finanzplanung/app/updatepruefung.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/domain/aktualisierung/aktualisierung.dart';
import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/shell/modul.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart' show steuerRepositoryProvider;
import 'package:finanzplanung/ui/steuer/steuer_screen.dart';
import 'package:finanzplanung/ui/termine/terminziel.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/zaehler/abrechnungsliste.dart' show Abrechnungsauswahl;
import 'package:finanzplanung/ui/zaehler/nebenkosten_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/wohnungen_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/aktualisierung_test.dart' show githubAntwort;
import 'abrechnungen_daten.dart';
import 'dashboard_hilfen.dart';
import 'test_app.dart';

Nebenkostenziel _ziel(bool nebenkosten, {int? objekt, int? abrechnung, int? zaehler}) => (
      nebenkosten: nebenkosten,
      objektId: objekt,
      abrechnungId: abrechnung,
      zaehlerId: zaehler,
    );

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(AppShell)));

Future<void> _starte(
  WidgetTester tester,
  Future<void> Function(AppDatenbank db) daten, {
  DateTime? heute,
  Size? fenster,
  List<Override> ueberschreiben = const [],
}) async {
  await starteApp(
    tester,
    // Ein Update steht bereit; gesucht wird erst auf Wunsch.
    aktualisierung: TestAktualisierung(
      angebot: Veroeffentlichung.ausGithub(githubAntwort(tag: 'v999.0.0')),
    ),
    ueberschreiben: ueberschreiben,
    uhr: () => heute ?? DateTime(2027, 12, 1, 9),
    vorbereiten: (db) async {
      await db.setzeEinstellung(Einstellung.planjahr, '2026');
      // Ohne Einnahmen zeigt die Startseite noch keine Hinweise.
      await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
            bezeichnung: 'Gehalt',
            betrag: 3000,
            kategorie: 'Gehalt',
            intervall: 'monatlich',
          ));
      await daten(db);
    },
  );
  if (fenster != null) {
    tester.view.physicalSize = fenster;
    await tester.pumpAndSettle();
  }
}

Future<void> _zaehler(
  AppDatenbank db,
  int id, {
  required int wohnung,
  required DateTime beginn,
  DateTime? abgeschlossen,
}) =>
    db.into(db.zaehler).insert(ZaehlerCompanion.insert(
          id: Value(id),
          name: 'Zähler $id',
          medium: 'Strom',
          objektId: Value(wohnung),
          abrechnungsbeginn: Value(beginn),
          standBeiBeginn: const Value(100),
          abgeschlossenAm: Value(abgeschlossen),
        ));

/// Ein laufender Zähler, der bis Ende November 1.000 kWh zu einem Euro verbraucht
/// hat, mit diesem Abschlag im Monat.
Future<void> _zaehlerMitPrognose(
  AppDatenbank db,
  int id, {
  required int wohnung,
  required double abschlag,
}) async {
  await _zaehler(db, id, wohnung: wohnung, beginn: DateTime.utc(2027));
  await db.into(db.zaehlerstaende).insert(ZaehlerstaendeCompanion.insert(
        zaehlerId: id,
        datum: DateTime.utc(2027, 11, 30),
        stand: 1100,
      ));
  final preis = await db.into(db.preisstaende).insert(PreisstaendeCompanion.insert(
        zaehlerId: id,
        gueltigAb: DateTime.utc(2027),
        abschlagMonat: Value(abschlag),
      ));
  await db.into(db.preisbestandteile).insert(PreisbestandteileCompanion.insert(
        preisstandId: preis,
        position: 0,
        bezeichnung: 'Arbeitspreis',
        art: 'einheit',
        betrag: 1,
      ));
}

Finder _chip(String text) => find.widgetWithText(AuswahlChip, text);

bool _offen(WidgetTester tester, String text) =>
    tester.widget<AuswahlChip>(_chip(text).first).ausgewaehlt;

/// Der Bereich, der offen steht.
String _bereich(WidgetTester tester) => [
      for (final b in ['Zähler', 'Preise', 'Ablesungen', 'Lieferungen', 'Abrechnungen',
          'Nebenkosten'])
        if (_offen(tester, b)) b,
    ].single;

/// Nummer der gewählten Abrechnung; `null` bei der Liste und ohne Wahl.
int? _abrechnung(WidgetTester tester) =>
    switch (_container(tester).read(nebenkostenwahlProvider)) {
      EineGewaehlt(:final id) => id,
      _ => null,
    };

/// Öffnet das Modul über die Seitenleiste.
Future<void> _oeffneModul(WidgetTester tester) async {
  await tester.tap(find.text('Zähler & Nebenkosten').first);
  await tester.pumpAndSettle();
}

/// Springt so, wie es die anderen Module tun.
Future<void> _springe(WidgetTester tester, Nebenkostenziel ziel) async {
  _container(tester).read(ausgewaehltesModulProvider.notifier).oeffneNebenkosten(ziel);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

/// Die Updatesuche findet eine neue Version; die Seitenleiste zeigt sie an.
Future<void> _findeUpdate(WidgetTester tester) async {
  final container = _container(tester);
  expect(container.read(updatepruefungProvider).verfuegbar, isFalse);
  await container.read(updatepruefungProvider.notifier).suche(still: true);
  await tester.pumpAndSettle();
  expect(container.read(updatepruefungProvider).verfuegbar, isTrue);
}

/// Klickt den automatischen Beleg der Abrechnung 1 an, öffnet dann von Hand
/// „Zähler & Nebenkosten“ im Bereich [bereich] und geht erst dort „Zur Abrechnung“.
Future<void> _vomBelegBeiOffenemModul(WidgetTester tester, String bereich) async {
  await _tippe(tester, find.text('Steuer').first);
  await _tippe(tester, find.text('Belege'));
  await _tippe(tester, find.textContaining(' · Wohnung').last);
  await _oeffneModul(tester);
  if (bereich != 'Zähler') await _tippe(tester, _chip(bereich));
  expect(_bereich(tester), bereich);
  await _tippe(tester, find.text('Zur Abrechnung'));
  expect(tester.takeException(), isNull);
}

/// Die Rollfläche, die sich alle Bereiche teilen.
Finder _rollflaeche() => find
    .ancestor(of: _chip('Nebenkosten').first, matching: find.byType(Scrollable))
    .first;

double _rollstand(WidgetTester tester) =>
    tester.state<ScrollableState>(_rollflaeche()).position.pixels;

/// Zieht den Inhalt am linken Rand nach oben, bis die Bereiche nicht mehr zu sehen sind.
Future<void> _rolleHinunter(WidgetTester tester) async {
  final rand = tester.getRect(_rollflaeche());
  await tester.dragFrom(Offset(rand.left + 8, rand.bottom - 100), const Offset(0, -550));
  await tester.pumpAndSettle();
  expect(_rollstand(tester), greaterThan(400));
  expect(tester.getRect(_chip('Nebenkosten').first).bottom, lessThan(rand.top));
}

void main() {
  const fehlt = 'Zähler: Jahresabrechnung fehlt';

  for (final (fall, anzahl) in [('ein Zähler', 1), ('zwei Zähler', 2)]) {
    testWidgets('Startseite, Jahresabrechnung fehlt: $fall', (tester) async {
      await _starte(tester, (db) async {
        final w = await legeZweiWohnungenAn(db);
        for (var i = 1; i <= anzahl; i++) {
          await _zaehler(db, i, wohnung: w.ferienhaus, beginn: DateTime.utc(2026));
        }
        // Ein abgeschlossener Zähler zählt nicht mit.
        await _zaehler(
          db, 9,
          wohnung: w.wohnung,
          beginn: DateTime.utc(2026),
          abgeschlossen: DateTime.utc(2026, 6, 30),
        );
      });
      await klappeHinweiseAuf(tester);
      expect(hinweisChips(tester), contains('$anzahl Zähler'));
      await _tippe(tester, find.text(fehlt));
      final container = _container(tester);
      expect(container.read(ausgewaehltesModulProvider), Modul.zaehler);
      final ziel = container.read(ausgewaehltesModulProvider.notifier).nebenkostenziel!;
      expect(ziel, _ziel(false, objekt: anzahl == 1 ? 2 : null, zaehler: anzahl == 1 ? 1 : null));
      await beendeApp(tester);
    });
  }

  for (final (fall, zweite) in [
    ('eine Abrechnung', false),
    ('eine mit einer offenen daneben', true),
  ]) {
    testWidgets('Startseite, Ergebnis der Nebenkosten: $fall', (tester) async {
      await _starte(tester, (db) async {
        final w = await legeZweiWohnungenAn(db);
        await trageAbrechnungEin(db, 1, wohnung: w.wohnung, jahr: 2026, laut: 30);
        if (zweite) await trageAbrechnungEin(db, 2, wohnung: w.wohnung, jahr: 2026);
      });
      await klappeHinweiseAuf(tester);
      await _tippe(tester, find.textContaining('Nebenkosten 2026: Ergebnis der'));
      expect(
        _container(tester).read(ausgewaehltesModulProvider.notifier).nebenkostenziel,
        zweite ? _ziel(true) : _ziel(true, objekt: 1, abrechnung: 1),
      );
      await beendeApp(tester);
    });
  }

  testWidgets('ein Sprung wählt Wohnung und Abrechnung, der nächste Wechsel vergisst das Ziel',
      (tester) async {
    await _starte(tester, ladeVierAbrechnungen);
    final container = _container(tester);
    final auswahl = container.read(ausgewaehltesModulProvider.notifier);
    auswahl.oeffneNebenkosten(_ziel(true, objekt: 2, abrechnung: 4));
    await tester.pumpAndSettle();
    expect(container.read(wohnungswahlProvider).requireValue.zeigt(2), isTrue);
    expect(container.read(wohnungswahlProvider).requireValue.zeigt(1), isFalse);
    final wahl = container.read(nebenkostenwahlProvider);

    auswahl.oeffneNebenkosten(_ziel(true));
    await tester.pumpAndSettle();
    expect(container.read(nebenkostenwahlProvider), isA<ListeGewaehlt>());
    expect(container.read(nebenkostenwahlProvider), isNot(wahl));
    expect(container.read(wohnungswahlProvider).requireValue.zeigt(1), isTrue);

    auswahl.waehle(Modul.zaehler);
    expect(auswahl.nebenkostenziel, isNull);
    await tester.pumpAndSettle();
    await beendeApp(tester);
  });

  testWidgets('gibt es Wohnung und Abrechnung nicht mehr, stehen alle da', (tester) async {
    await _starte(tester, ladeVierAbrechnungen);
    final container = _container(tester);
    container
        .read(ausgewaehltesModulProvider.notifier)
        .oeffneNebenkosten(_ziel(true, objekt: 77, abrechnung: 88));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(container.read(ausgewaehltesModulProvider), Modul.zaehler);
    final wahl = container.read(wohnungswahlProvider).requireValue;
    expect((wahl.zeigt(1), wahl.zeigt(2)), (true, true));
    await beendeApp(tester);
  });

  testWidgets('das Modul öffnet den Bereich und den Zähler des Ziels, auch beim zweiten Mal',
      (tester) async {
    await _starte(tester, (db) async {
      final w = await legeZweiWohnungenAn(db);
      await _zaehler(db, 1, wohnung: w.wohnung, beginn: DateTime.utc(2026));
      await _zaehler(db, 2, wohnung: w.ferienhaus, beginn: DateTime.utc(2026));
      await _zaehler(db, 3, wohnung: w.ferienhaus, beginn: DateTime.utc(2026));
    });
    final auswahl = _container(tester).read(ausgewaehltesModulProvider.notifier);
    Future<void> springe(Nebenkostenziel ziel) async {
      auswahl.waehle(Modul.dashboard);
      await tester.pumpAndSettle();
      auswahl.oeffneNebenkosten(ziel);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    bool offen(String bereich) => tester
        .widget<AuswahlChip>(find.widgetWithText(AuswahlChip, bereich).first)
        .ausgewaehlt;

    for (var mal = 1; mal <= 2; mal++) {
      await springe(_ziel(true, objekt: 2));
      expect(offen('Nebenkosten'), isTrue, reason: '$mal');

      await springe(_ziel(false, objekt: 2, zaehler: 3));
      expect(offen('Zähler'), isTrue, reason: '$mal');
      expect(find.text('Zähler 1'), findsNothing, reason: '$mal');
      await _tippe(tester, find.widgetWithText(AuswahlChip, 'Preise'));
      expect(offen('Zähler 3'), isTrue, reason: '$mal');

      // Dasselbe Ziel gleich noch einmal.
      await springe(_ziel(false, objekt: 2, zaehler: 3));
      expect(offen('Zähler'), isTrue, reason: '$mal');
    }
    await beendeApp(tester);
  });

  for (final (fall, anzahl) in [('ein Zähler', 1), ('zwei Zähler', 2)]) {
    testWidgets('Startseite, Nachzahlung erwartet: $fall', (tester) async {
      await _starte(tester, (db) async {
        final w = await legeZweiWohnungenAn(db);
        await _zaehlerMitPrognose(db, 1, wohnung: w.ferienhaus, abschlag: 10);
        await _zaehlerMitPrognose(
          db, 2,
          wohnung: w.wohnung,
          abschlag: anzahl == 2 ? 10 : 500,
        );
        // Dieser hat ein Guthaben und zählt nicht mit.
        await _zaehlerMitPrognose(db, 3, wohnung: w.ferienhaus, abschlag: 500);
      });
      await klappeHinweiseAuf(tester);
      expect(hinweisChips(tester), contains('$anzahl Zähler'));
      await _tippe(tester, find.text('Zähler: Nachzahlung erwartet'));
      final container = _container(tester);
      expect(container.read(ausgewaehltesModulProvider), Modul.zaehler);
      expect(_bereich(tester), 'Zähler');
      final wahl = container.read(wohnungswahlProvider).requireValue;
      expect((wahl.zeigt(1), wahl.zeigt(2)), (anzahl == 2, true));
      await _tippe(tester, _chip('Preise'));
      expect(_offen(tester, anzahl == 1 ? 'Zähler 1' : 'Alle Zähler'), isTrue);
      await beendeApp(tester);
    });
  }

  for (final bereich in ['Zähler', 'Preise']) {
    testWidgets('„Zur Abrechnung“ wirkt auch, wenn das Modul in „$bereich“ schon offen ist',
        (tester) async {
      await _starte(tester, ladeVierAbrechnungen);
      await _vomBelegBeiOffenemModul(tester, bereich);
      expect(_bereich(tester), 'Nebenkosten');
      expect(_abrechnung(tester), 1);
      expect(
        tester.widget<Abrechnungsauswahl>(find.byType(Abrechnungsauswahl)).gewaehlt,
        1,
      );
      await beendeApp(tester);
    });
  }

  testWidgets('bei offenem Modul wirkt jedes Ziel, auch zweimal nacheinander', (tester) async {
    await _starte(tester, (db) async {
      final w = await ladeVierAbrechnungen(db);
      await _zaehler(db, 1, wohnung: w.wohnung, beginn: DateTime.utc(2027));
      await _zaehler(db, 2, wohnung: w.ferienhaus, beginn: DateTime.utc(2027));
      await _zaehler(db, 3, wohnung: w.ferienhaus, beginn: DateTime.utc(2027));
    });
    await _oeffneModul(tester);
    for (final (ziel, bereich, vonHand) in [
      (_ziel(true, objekt: 1, abrechnung: 1), 'Nebenkosten', 'Preise'),
      (_ziel(true), 'Nebenkosten', 'Zähler'),
      (_ziel(false, objekt: 2), 'Zähler', 'Nebenkosten'),
      (_ziel(false, objekt: 2, zaehler: 3), 'Zähler', 'Preise'),
    ]) {
      for (var mal = 1; mal <= 2; mal++) {
        final grund = '$ziel, $mal. Mal';
        await _tippe(tester, _chip(vonHand));
        expect(_bereich(tester), vonHand, reason: grund);
        await _springe(tester, ziel);
        expect(_bereich(tester), bereich, reason: grund);
        final wahl = _container(tester).read(wohnungswahlProvider).requireValue;
        expect(wahl.gewaehlt?.id, ziel.objektId, reason: grund);
        if (ziel.nebenkosten) expect(_abrechnung(tester), ziel.abrechnungId, reason: grund);
        if (!ziel.nebenkosten) {
          await _tippe(tester, _chip('Preise'));
          expect(
            _offen(tester, ziel.zaehlerId == null ? 'Alle Zähler' : 'Zähler 3'),
            isTrue,
            reason: grund,
          );
          // Beim nächsten Mal steht hier ein anderer.
          await _tippe(tester, _chip('Zähler 2'));
        }
      }
    }
    await beendeApp(tester);
  });

  testWidgets('nach dem Sprung wirkt das Ziel nicht nach, wenn die App sich neu zeichnet',
      (tester) async {
    await _starte(tester, ladeVierAbrechnungen);
    await _vomBelegBeiOffenemModul(tester, 'Zähler');
    await _tippe(tester, _chip('Preise'));
    await _findeUpdate(tester);
    expect(_bereich(tester), 'Preise');

    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    expect(_bereich(tester), 'Preise');

    _container(tester).read(ausgewaehltesModulProvider.notifier).waehle(Modul.dashboard);
    await tester.pumpAndSettle();
    _container(tester).read(ausgewaehltesModulProvider.notifier).waehle(Modul.zaehler);
    await tester.pumpAndSettle();
    expect(_bereich(tester), 'Zähler');
    await beendeApp(tester);
  });

  testWidgets('ohne Wechsel von Hand bleibt nach dem Sprung stehen, was er zeigt',
      (tester) async {
    await _starte(tester, ladeVierAbrechnungen);
    await _vomBelegBeiOffenemModul(tester, 'Preise');
    expect(_bereich(tester), 'Nebenkosten');
    await _findeUpdate(tester);
    expect(_bereich(tester), 'Nebenkosten');
    expect(_abrechnung(tester), 1);

    // Eine andere, von Hand gewählt, bleibt ebenso.
    _container(tester).read(nebenkostenwahlProvider.notifier).waehle(3);
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    expect(_bereich(tester), 'Nebenkosten');
    expect(_abrechnung(tester), 3);
    await beendeApp(tester);
  });

  testWidgets('öffnet sich die Datenbank neu, wirkt ein früherer Sprung nicht noch einmal',
      (tester) async {
    var scheitert = false;
    await _starte(tester, ladeVierAbrechnungen, ueberschreiben: [
      datenbankstartProvider.overrideWith(
        (ref) async => scheitert ? throw StateError('zu') : const Startergebnis(),
      ),
    ]);
    await _springe(tester, _ziel(true, objekt: 1, abrechnung: 1));
    expect(_bereich(tester), 'Nebenkosten');
    final container = _container(tester);
    for (final zu in [true, false]) {
      scheitert = zu;
      container.invalidate(datenbankstartProvider);
      await tester.pumpAndSettle();
      expect(find.byType(AppShell), zu ? findsNothing : findsOneWidget);
    }
    expect(container.read(ausgewaehltesModulProvider), Modul.zaehler);
    expect(_bereich(tester), 'Zähler');
    await beendeApp(tester);
  });

  testWidgets('ein Sprung zu einer Abrechnung lässt stehen, was er nicht betrifft',
      (tester) async {
    await _starte(tester, (db) async {
      final w = await ladeVierAbrechnungen(db);
      await _zaehler(db, 1, wohnung: w.wohnung, beginn: DateTime.utc(2027));
      await _zaehler(db, 2, wohnung: w.wohnung, beginn: DateTime.utc(2027));
      await _zaehler(
        db, 9,
        wohnung: w.wohnung,
        beginn: DateTime.utc(2026),
        abgeschlossen: DateTime.utc(2026, 6, 30),
      );
    });
    await _oeffneModul(tester);
    await _tippe(tester, find.text('Abgeschlossene anzeigen (1)'));
    await _tippe(tester, _chip('Preise'));
    await _tippe(tester, _chip('Zähler 2'));
    await _springe(tester, _ziel(true, objekt: 1, abrechnung: 1));
    expect(_bereich(tester), 'Nebenkosten');
    await _tippe(tester, _chip('Preise'));
    expect(_offen(tester, 'Zähler 2'), isTrue);
    await _tippe(tester, _chip('Zähler'));
    expect(find.text('Abgeschlossene ausblenden'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein Sprung beginnt oben, auch wenn das offene Modul hinuntergerollt ist',
      (tester) async {
    await _starte(tester, (db) async {
      final w = await ladeVierAbrechnungen(db);
      for (var i = 1; i <= 14; i++) {
        await _zaehler(db, i, wohnung: w.wohnung, beginn: DateTime.utc(2027));
      }
    });
    await _tippe(tester, find.text('Steuer').first);
    await _tippe(tester, find.text('Belege'));
    await _tippe(tester, find.textContaining(' · Wohnung').last);
    await _oeffneModul(tester);
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    await _rolleHinunter(tester);
    await tester.tap(find.text('Zur Abrechnung'));
    await tester.pumpAndSettle();
    expect(_bereich(tester), 'Nebenkosten');
    expect(_rollstand(tester), 0);
    final auswahl = tester.getRect(find.byType(Abrechnungsauswahl));
    expect(auswahl.top, greaterThanOrEqualTo(0));
    expect(auswahl.bottom, lessThanOrEqualTo(700));

    // Wer danach selbst rollt, bleibt dort, bis er wieder springt.
    await _rolleHinunter(tester);
    final stand = _rollstand(tester);
    await _findeUpdate(tester);
    expect(_rollstand(tester), stand);
    await _springe(tester, _ziel(false, objekt: 1, zaehler: 3));
    expect(_bereich(tester), 'Zähler');
    expect(_rollstand(tester), 0);
    await beendeApp(tester);
  });

  testWidgets('fehlt nur die Abrechnung, bleibt die Wohnung, und die zuletzt beendete steht da',
      (tester) async {
    await _starte(tester, ladeVierAbrechnungen);
    await _oeffneModul(tester);
    await _tippe(tester, _chip('Preise'));
    await _springe(tester, _ziel(true, objekt: 1, abrechnung: 88));
    expect(_bereich(tester), 'Nebenkosten');
    expect(_container(tester).read(wohnungswahlProvider).requireValue.gewaehlt?.id, 1);
    expect(
      tester.widget<Abrechnungsauswahl>(find.byType(Abrechnungsauswahl)).gewaehlt,
      3,
    );
    await beendeApp(tester);
  });

  testWidgets('gibt es den Zähler nicht mehr, stehen alle da', (tester) async {
    await _starte(tester, (db) async {
      final w = await legeZweiWohnungenAn(db);
      await _zaehler(db, 1, wohnung: w.wohnung, beginn: DateTime.utc(2026));
      await _zaehler(db, 2, wohnung: w.ferienhaus, beginn: DateTime.utc(2026));
    });
    _container(tester)
        .read(ausgewaehltesModulProvider.notifier)
        .oeffneNebenkosten(_ziel(false, objekt: 77, zaehler: 88));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Zähler 1'), findsWidgets);
    expect(find.text('Zähler 2'), findsWidgets);
    await _tippe(tester, find.widgetWithText(AuswahlChip, 'Preise'));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('ein automatischer Beleg führt zu seiner Abrechnung', (tester) async {
    await _starte(tester, ladeVierAbrechnungen);
    await _tippe(tester, find.text('Steuer').first);
    await _tippe(tester, find.text('Belege'));
    await _tippe(tester, find.textContaining(' · Wohnung').last);
    expect(
      find.text('Dieser Beleg stammt aus der Nebenkostenabrechnung und wird dort geändert.'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Zur Abrechnung'));
    expect(
      _container(tester).read(ausgewaehltesModulProvider.notifier).nebenkostenziel,
      _ziel(true, objekt: 1, abrechnung: 1),
    );
    await beendeApp(tester);
  });

  testWidgets('klickt man auf einen zweiten Beleg, löst seine Meldung die erste ab',
      (tester) async {
    await _starte(tester, ladeVierAbrechnungen);
    _container(tester).read(steuerRepositoryProvider).setzeSteuerjahr(2027);
    await tester.pumpAndSettle();
    await _tippe(tester, find.text('Steuer').first);
    await _tippe(tester, find.text('Belege'));
    await _tippe(tester, find.textContaining(' · Wohnung').last);
    await _tippe(tester, find.textContaining(' · Ferienhaus').last);
    await _tippe(tester, find.text('Zur Abrechnung'));
    expect(
      _container(tester).read(ausgewaehltesModulProvider.notifier).nebenkostenziel,
      _ziel(true, objekt: 2, abrechnung: 4),
    );
    // Dahinter wartet keine zweite.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Zur Abrechnung'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('was auf den Cent ausgeglichen ist, steht auf der Startseite nicht als Warnung',
      (tester) async {
    for (final (laut, text, typ) in [
      (-0.004, 'ausgeglichen', StatusTyp.positiv),
      (-0.005, 'Nachzahlung ${euro(0.01)}', StatusTyp.warnung),
    ]) {
      await _starte(tester, (db) async {
        final w = await legeZweiWohnungenAn(db);
        await trageAbrechnungEin(db, 1, wohnung: w.wohnung, jahr: 2026, laut: laut);
      });
      await klappeHinweiseAuf(tester);
      final chip = tester.widget<StatusChip>(find.widgetWithText(StatusChip, text));
      expect(chip.typ, typ, reason: text);
      await beendeApp(tester);
    }
  });

  testWidgets('ohne Rückruf gibt es an der Meldung keinen Knopf', (tester) async {
    final db = AppDatenbank(NativeDatabase.memory(), uhr: () => DateTime(2027, 12, 1, 9));
    await tester.runAsync(() async {
      await db.setzeEinstellung(Einstellung.planjahr, '2026');
      await ladeVierAbrechnungen(db);
    });
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        datenbankProvider.overrideWithValue(db),
        stichtagProvider.overrideWithValue(DateTime.utc(2027, 12, 1)),
      ],
      child: MaterialApp(theme: appThema(), home: const Scaffold(body: SteuerScreen())),
    ));
    await tester.pumpAndSettle();
    await _tippe(tester, find.text('Belege'));
    await _tippe(tester, find.textContaining(' · Wohnung').last);
    expect(
      find.text('Dieser Beleg stammt aus der Nebenkostenabrechnung und wird dort geändert.'),
      findsOneWidget,
    );
    expect(find.text('Zur Abrechnung'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  });

  testWidgets('die Checkliste führt in den Bereich „Zähler“; abgeschlossene zählen nicht',
      (tester) async {
    await _starte(tester, (db) async {
      final w = await legeZweiWohnungenAn(db);
      await _zaehler(db, 1, wohnung: w.wohnung, beginn: DateTime.utc(2026));
    });
    await _tippe(tester, find.text('Jahresabschluss'));
    await _tippe(tester, find.text('Checkliste').last);
    await _tippe(tester, find.text('Zähler & Nebenkosten').last);
    expect(
      _container(tester).read(ausgewaehltesModulProvider.notifier).nebenkostenziel,
      _ziel(false),
    );
    await beendeApp(tester);
  });

  testWidgets('Startseite, Abschluss und Steuer passen mit dem längsten Namen in 1100 × 700',
      (tester) async {
    const name = 'Ferienhaus an der Mecklenburgischen Seenplatte';
    await _starte(
      tester,
      (db) async {
        await ladeVierAbrechnungen(db, name: name);
        await db.customStatement(
          "UPDATE nebenkosteneckdaten SET von = 'kaputt' WHERE id = 1",
        );
      },
      fenster: const Size(1100, 700),
    );
    await klappeHinweiseAuf(tester);
    final chip = find.textContaining('2 Abrechnungen · 1 nicht lesbar');
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    // Der Chip steht ganz da, der Text daneben bricht um.
    expect(tester.getRect(chip).right, lessThanOrEqualTo(1100));
    expect(tester.takeException(), isNull);

    await _tippe(tester, find.text('Jahresabschluss'));
    await _tippe(tester, find.widgetWithText(FilledButton, 'Jahr abschließen'));
    await _tippe(tester, find.text('Abrechnungen zeigen'));
    expect(find.textContaining(name), findsWidgets);
    expect(tester.takeException(), isNull);
    await _tippe(tester, find.text('Abbrechen'));

    await tester.runAsync(
      () => NebenkostenRepository(_container(tester).read(datenbankProvider)).loescheAbrechnung(1),
    );
    await tester.pumpAndSettle();
    _container(tester).read(steuerRepositoryProvider).setzeSteuerjahr(2027);
    await tester.pumpAndSettle();
    // In der niedrigen Seitenleiste ist „Steuer“ noch nicht gezeichnet.
    _container(tester).read(ausgewaehltesModulProvider.notifier).waehle(Modul.steuer);
    await tester.pumpAndSettle();
    await _tippe(tester, find.text('Belege'));
    expect(find.textContaining(name), findsWidgets);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });
}
