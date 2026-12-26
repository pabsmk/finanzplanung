import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontoimport_anbieter.dart';
import 'package:finanzplanung/ui/kredite/kredit_dialog.dart';
import 'package:finanzplanung/ui/kredite/kredite_anbieter.dart';
import 'package:finanzplanung/ui/kredite/kreditzahlung_dialog.dart';
import 'package:finanzplanung/ui/vertraege/vertraege_anbieter.dart';
import 'package:finanzplanung/ui/vertraege/vertrag_dialog.dart';
import 'package:finanzplanung/ui/vertraege/zahlung_dialog.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart' show AuswahlChip;
import 'package:finanzplanung/ui/zahlungen/zahlungshinweise.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'beispielhaushalt.dart';
import 'mappe_daten.dart';
import 'test_app.dart';

const _eingang = 'Eingang aufs Konto (z. B. Erstattung)';

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

Finder _kontoauswahl() => find.widgetWithText(DropdownButtonFormField<int>, 'Konto');

Finder _gezahltVon() => find.widgetWithText(DropdownButtonFormField<String>, 'Gezahlt von');

int? _konto(WidgetTester tester) => tester.state<FormFieldState<int>>(_kontoauswahl()).value;

String? _gezahltVonWert(WidgetTester tester) =>
    tester.state<FormFieldState<String>>(_gezahltVon()).value;

/// Die Texte aller Hinweisbänder von oben nach unten.
List<String> _baender(WidgetTester tester) =>
    [for (final b in tester.widgetList<Hinweisband>(find.byType(Hinweisband))) b.text];

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _waehle(WidgetTester tester, Finder feld, String eintrag) async {
  await _tippe(tester, feld);
  await _tippe(tester, find.text(eintrag).last);
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));

/// Der Wert von [anbieter], sobald er geladen ist; das Abo hält ihn bis zum
/// Ende des Tests wach.
Future<T> _geladen<T>(WidgetTester tester, Provider<AsyncValue<T>> anbieter) async {
  final abo = _container(tester).listen(anbieter, (_, _) {});
  await tester.pumpAndSettle();
  return abo.read().requireValue;
}

Future<void> _oeffne(WidgetTester tester, Widget dialog) async {
  unawaited(showDialog<Object?>(
    context: tester.element(find.byType(Scaffold).first),
    builder: (_) => dialog,
  ));
  await tester.pumpAndSettle();
}

Future<void> _vertragszahlung(WidgetTester tester, {ZahlungZeile? bisher}) async =>
    _oeffne(
      tester,
      ZahlungDialog(
        vertraege: await _geladen(tester, vertragsuebersichtProvider),
        vorauswahl: (await _geladen(tester, vertragsuebersichtProvider))
            .firstWhere((v) => v.vertrag.name == 'Strom Stadtwerke'),
        bisher: bisher,
      ),
    );

Future<void> _kreditzahlung(WidgetTester tester, {ZahlungZeile? bisher}) async {
  final kredite = await _geladen(tester, kredituebersichtProvider);
  await _oeffne(
    tester,
    KreditzahlungDialog(
      kredite: kredite,
      vorauswahl: kredite.firstWhere((k) => k.zeile.name == 'Autokredit'),
      bisher: bisher,
    ),
  );
}

Future<List<ZahlungZeile>> _zahlungen(WidgetTester tester, AppDatenbank db) async =>
    (await tester.runAsync(() => db.select(db.zahlungen).get()))!;

Future<ZahlungZeile> _zahlung(WidgetTester tester, AppDatenbank db, int id) async =>
    (await _zahlungen(tester, db)).singleWhere((z) => z.id == id);

Future<int> _lege(
  WidgetTester tester,
  AppDatenbank db, {
  required int konto,
  required DateTime datum,
  String zahlungsart = zahlungsartVertrag,
  String zuordnung = 'Strom Stadtwerke',
  double betrag = 95,
}) async {
  final id = (await tester.runAsync(() => db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
        datum: datum,
        zahlungsart: zahlungsart,
        zuordnung: zuordnung,
        betrag: betrag,
        kontoId: Value(konto),
      ))))!;
  await tester.pumpAndSettle();
  return id;
}

Future<void> _speichern(WidgetTester tester) async {
  await _tippe(tester, find.text('Speichern'));
  expect(find.byType(Dialog), findsNothing);
}

Future<void> _modul(WidgetTester tester, String titel) => _tippe(
      tester,
      find.descendant(of: find.byType(Seitenleiste), matching: find.text(titel)),
    );

/// Öffnet den Vertrag [name] im Modul „Verträge“.
Future<void> _vertragsansicht(WidgetTester tester, String name) async {
  await _modul(tester, 'Verträge');
  await _tippe(tester, find.text(name).first);
}

/// Öffnet die Zahlungen des Kredits „Autokredit“.
Future<void> _kreditzahlungen(WidgetTester tester) async {
  await _modul(tester, 'Kredite & Tilgungsplan');
  await _tippe(tester, find.text('Autokredit').first);
  await _tippe(tester, find.widgetWithText(AuswahlChip, 'Zahlungen'));
}

/// Die Tabelle der Zahlungen; die Seite kann weitere Tabellen haben.
Datentabelle _tabelle(WidgetTester tester) => tester
    .widgetList<Datentabelle>(find.byType(Datentabelle))
    .singleWhere((t) => t.leerText.contains('noch keine Zahlung'));

Finder _inTabelle(WidgetTester tester, String text) =>
    find.descendant(of: find.byWidget(_tabelle(tester)), matching: find.text(text));

List<String> _spalten(WidgetTester tester) => [for (final s in _tabelle(tester).spalten) s.titel];

/// Der Text der Rückfrage zum Löschen; danach sind sie und der Dialog geschlossen.
Future<String> _loeschtext(WidgetTester tester) async {
  await _tippe(tester, find.text('Löschen'));
  final text = tester
      .widgetList<Text>(find.descendant(
        of: find.byType(Dialog).last,
        matching: find.textContaining('Das lässt sich nicht rückgängig machen.'),
      ))
      .single
      .data!;
  await _tippe(tester, find.text('Abbrechen').last);
  await _tippe(tester, find.text('Abbrechen').last);
  return text;
}

void main() {
  testWidgets('Vertragszahlung: Konto zuerst, Eingang, Kontowechsel ohne „Gezahlt von“',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _vertragszahlung(tester);

    // „Konto“ steht in eigener Zeile über „Vertrag“, vorbelegt ist das Hauptkonto.
    expect(_konto(tester), k.giro);
    final konto = tester.getRect(_kontoauswahl());
    final vertrag = tester.getRect(find.widgetWithText(DropdownButtonFormField<int>, 'Vertrag'));
    expect(konto.bottom, lessThan(vertrag.top));
    expect(konto.width, closeTo(vertrag.width, 0.5));
    // Das Kästchen steht zwischen Datum | Betrag und Notiz.
    final eingang = tester.getRect(find.widgetWithText(CheckboxListTile, _eingang));
    expect(eingang.top, greaterThan(tester.getRect(_feld('Betrag')).bottom));
    expect(eingang.bottom, lessThan(tester.getRect(_feld('Notiz')).top));
    expect(
      find.text('Nur für den Kontostand: Die Zahlung zählt auf dem Konto als Eingang. '
          'Restschuld und Ausgaben rechnen wie bisher.'),
      findsOneWidget,
    );
    expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value, isFalse);

    await _waehle(tester, _kontoauswahl(), 'Visa Beispielbank');
    await tester.enterText(_feld('Notiz'), 'Rückzahlung');
    await _tippe(tester, find.text(_eingang));
    await _speichern(tester);
    final mitEingang = (await _zahlungen(tester, db)).singleWhere((z) => z.notiz == 'Rückzahlung');
    expect((mitEingang.kontoId, mitEingang.zufluss), (k.visa, true));

    await _vertragszahlung(tester);
    await tester.enterText(_feld('Notiz'), 'Abschlag');
    await _speichern(tester);
    final ohne = (await _zahlungen(tester, db)).singleWhere((z) => z.notiz == 'Abschlag');
    expect((ohne.kontoId, ohne.zufluss), (k.giro, null));

    // Bearbeiten mit Kontowechsel: das Band ohne Satz zu „Gezahlt von“.
    await _vertragszahlung(tester, bisher: mitEingang);
    expect(_konto(tester), k.visa);
    expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value, isTrue);
    await _waehle(tester, _kontoauswahl(), 'Giro Alltag');
    final band = _baender(tester).first;
    expect(band, startsWith('Wechselt das Konto: Der Kontostand von „Visa Beispielbank“ '));
    expect(band, isNot(contains('Gezahlt von')));
    await _tippe(tester, find.text(_eingang));
    await _speichern(tester);
    final gewechselt = await _zahlung(tester, db, mitEingang.id);
    expect((gewechselt.kontoId, gewechselt.zufluss), (k.giro, null));
    await beendeApp(tester);
  });

  testWidgets('Vertragszahlung: Abgleich je Konto, Sperre beim Laden, Löschen mit Abgleich',
      (tester) async {
    var laden = false;
    final (db, k) = await starteBeispielhaushalt(tester, ueberschreiben: [
      kontostaendeLadenProvider.overrideWith((ref) => laden),
    ]);
    final id = await _lege(tester, db, konto: k.giro, datum: DateTime.utc(2026, 9, 15));
    await _vertragszahlung(tester, bisher: await _zahlung(tester, db, id));
    expect(_baender(tester), isEmpty);
    await _waehle(tester, _kontoauswahl(), 'Haushaltskonto');
    final baender = _baender(tester);
    expect(baender, hasLength(2));
    expect(baender.first, startsWith('Wechselt das Konto: '));
    expect(
      baender.last,
      'Das Konto „Haushaltskonto“ ist bis 30.09.2026 abgestimmt. Diese Änderung verschiebt '
      'seinen Stand ab dem 15.09.2026 um -${euro(95)}; die Abgleiche danach weichen dann ab.',
    );

    FilledButton speichern() =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Speichern'));
    expect(speichern().onPressed, isNotNull);
    laden = true;
    _container(tester).invalidate(kontostaendeLadenProvider);
    await tester.pumpAndSettle();
    expect(speichern().onPressed, isNull);
    laden = false;
    _container(tester).invalidate(kontostaendeLadenProvider);
    await tester.pumpAndSettle();
    await _speichern(tester);
    expect((await _zahlung(tester, db, id)).kontoId, k.haushalt);

    // Die Rückfrage beim Löschen nennt den Abgleich. Ein Eingang am selben
    // Tag hält den Abgleich des Haushaltskontos stimmig.
    await tester.runAsync(() => db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 9, 15),
          beschreibung: 'Rückzahlung Strom',
          kategorie: 'Sonstiges',
          typ: buchungstypEinnahme,
          betrag: 95,
          kontoId: Value(k.haushalt),
        )));
    await tester.pumpAndSettle();
    await _vertragszahlung(tester, bisher: await _zahlung(tester, db, id));
    await _tippe(tester, find.text('Löschen'));
    expect(_baender(tester), [
      'Das Konto „Haushaltskonto“ ist bis 30.09.2026 abgestimmt. Diese Änderung verschiebt '
          'seinen Stand ab dem 15.09.2026 um +${euro(95)}; die Abgleiche danach weichen dann ab.',
    ]);
    await _tippe(tester, find.text('Löschen').last);
    expect((await _zahlungen(tester, db)).where((z) => z.id == id), isEmpty);
    await beendeApp(tester);
  });

  testWidgets('beide Zahlungsdialoge öffnen sich auch mit einem beschädigten Betrag',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    final strom = await _lege(tester, db, konto: k.haushalt, datum: DateTime.utc(2026, 11, 3));
    final rate = await _lege(
      tester,
      db,
      konto: k.haushalt,
      datum: DateTime.utc(2026, 11, 3),
      zahlungsart: zahlungsartKreditrate,
      zuordnung: 'Autokredit',
    );
    for (final (id, oeffne) in [(strom, _vertragszahlung), (rate, _kreditzahlung)]) {
      final heil = await _zahlung(tester, db, id);
      await oeffne(tester, bisher: heil.copyWith(betrag: double.infinity));
      expect(tester.takeException(), isNull);
      expect(find.text('Zahlung bearbeiten'), findsOneWidget);
      expect(_baender(tester), contains(importsatzAendern));
      // Auch im abgestimmten Zeitraum des Kontos und beim Löschen bricht nichts ab.
      await tester.enterText(_feld('Datum'), '15.09.2026');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _tippe(tester, find.text('Löschen'));
      expect(tester.takeException(), isNull);
      expect(find.text('Zahlung löschen?'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen').last);
      await _tippe(tester, find.text('Abbrechen').last);
    }
    await beendeApp(tester);
  });

  testWidgets('Zahlung im Importverlauf: kein Band zum erneuten Einlesen', (tester) async {
    for (final imVerlauf in [false, true]) {
      final (db, k) = await starteBeispielhaushalt(tester, ueberschreiben: [
        if (imVerlauf)
          zahlungenImVerlaufProvider.overrideWith(
            (ref) => switch (ref.watch(alleZahlungenProvider)) {
              AsyncData(:final value) => AsyncData({
                  for (final z in value)
                    if (z.zuordnung == 'Strom Stadtwerke') z.id: null,
                }),
              _ => const AsyncLoading(),
            },
          ),
      ]);
      final strom = (await _zahlungen(tester, db))
          .singleWhere((z) => z.zuordnung == 'Strom Stadtwerke' && z.kontoId == k.giro);
      await _vertragszahlung(tester, bisher: strom);
      await tester.enterText(_feld('Datum'), '04.11.2026');
      await tester.pumpAndSettle();
      expect(_baender(tester).contains(importsatzAendern), !imVerlauf, reason: '$imVerlauf');
      await beendeApp(tester);
    }
  });

  testWidgets('Kreditzahlung: „Gezahlt von“ folgt dem Inhaber des Kontos', (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _kreditzahlung(tester);
    expect(_konto(tester), k.giro);
    expect(_gezahltVonWert(tester), gezahltVonGemeinsam);
    expect(find.text('Vom Inhaber von „Giro Alltag“ übernommen – du kannst es ändern.'),
        findsOneWidget);

    await _waehle(tester, _kontoauswahl(), 'Visa Beispielbank');
    expect(_gezahltVonWert(tester), gezahltVonPerson1);
    expect(find.descendant(of: _gezahltVon(), matching: find.text('Jana')), findsOneWidget);
    expect(find.text('Vom Inhaber von „Visa Beispielbank“ übernommen – du kannst es ändern.'),
        findsOneWidget);

    // Eine eigene Wahl beendet das Folgen. Das Feld bleibt dabei dasselbe und
    // behält so den Fokus.
    final feld = tester.state<FormFieldState<String>>(_gezahltVon());
    await _waehle(tester, _gezahltVon(), 'Gemeinsam');
    expect(find.textContaining('übernommen'), findsNothing);
    expect(tester.state<FormFieldState<String>>(_gezahltVon()), same(feld));
    await _waehle(tester, _kontoauswahl(), 'Karte alt (geschlossen am 31.03.2026)');
    await _waehle(tester, _kontoauswahl(), 'Visa Beispielbank');
    expect(_gezahltVonWert(tester), gezahltVonGemeinsam);
    await tester.enterText(_feld('Notiz'), 'Rate per Kreditkarte');
    await _speichern(tester);
    final neu =
        (await _zahlungen(tester, db)).singleWhere((z) => z.notiz == 'Rate per Kreditkarte');
    expect((neu.kontoId, neu.gezahltVon), (k.visa, gezahltVonGemeinsam));

    // Bearbeiten der Rate vom 05.11.: Ein Kontowechsel ändert „Gezahlt von“ nicht.
    final rate = (await _zahlungen(tester, db))
        .singleWhere((z) => z.zuordnung == 'Autokredit' && z.kontoId == k.giro);
    await _kreditzahlung(tester, bisher: rate);
    expect(find.textContaining('übernommen'), findsNothing);
    await _waehle(tester, _kontoauswahl(), 'Visa Beispielbank');
    expect(_gezahltVonWert(tester), gezahltVonGemeinsam);
    expect(
      _baender(tester).first,
      'Wechselt das Konto: Der Kontostand von „Giro Alltag“ steigt ab dem 05.11.2026 um '
      '${euro(310)}, der von „Visa Beispielbank“ sinkt um ${euro(310)}. „Gezahlt von“ bleibt '
      '„Gemeinsam“ – ändere es bei Bedarf selbst.',
    );
    await _speichern(tester);
    final gewechselt = await _zahlung(tester, db, rate.id);
    expect((gewechselt.kontoId, gewechselt.gezahltVon), (k.visa, gezahltVonGemeinsam));
    await beendeApp(tester);
  });

  testWidgets('Kreditzahlung: Lädt das Hauptkonto, bleibt eine eigene Wahl', (tester) async {
    AsyncValue<KontoZeile?> hauptkonto = const AsyncLoading();
    final (db, k) = await starteBeispielhaushalt(tester, ueberschreiben: [
      hauptkontoProvider.overrideWith((ref) => hauptkonto),
    ]);
    await _kreditzahlung(tester);
    expect(_gezahltVonWert(tester), gezahltVonGemeinsam);
    expect(find.textContaining('übernommen'), findsNothing);
    await _waehle(tester, _gezahltVon(), 'Tom');

    final giro = (await tester.runAsync(() =>
        (db.select(db.konten)..where((t) => t.id.equals(k.giro))).getSingle()))!;
    hauptkonto = AsyncData(giro);
    _container(tester).invalidate(hauptkontoProvider);
    await tester.pumpAndSettle();
    expect(_konto(tester), k.giro);
    expect(_gezahltVonWert(tester), gezahltVonPerson2);
    expect(find.textContaining('übernommen'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('Vertragszahlung: „gezahlt von“ ist der Inhaber und bleibt beim Kontowechsel',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _vertragszahlung(tester);
    await _waehle(tester, _kontoauswahl(), 'Visa Beispielbank');
    await tester.enterText(_feld('Notiz'), 'Per Kreditkarte');
    await _speichern(tester);
    final zahlung = (await _zahlungen(tester, db)).singleWhere((z) => z.notiz == 'Per Kreditkarte');
    expect((zahlung.kontoId, zahlung.gezahltVon), (k.visa, gezahltVonPerson1));

    await _vertragszahlung(tester, bisher: zahlung);
    await _waehle(tester, _kontoauswahl(), 'Haushaltskonto');
    await tester.enterText(_feld('Betrag'), '96');
    await _speichern(tester);
    final geaendert = await _zahlung(tester, db, zahlung.id);
    expect((geaendert.kontoId, geaendert.gezahltVon), (k.haushalt, gezahltVonPerson1));
    await beendeApp(tester);
  });

  testWidgets('Vertrag und Kredit löschen nennen die betroffenen Kontostände', (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    const schluss = 'Das lässt sich nicht rückgängig machen.';
    Future<String> vertragLoeschen() async {
      final vertrag = (await tester.runAsync(() => (db.select(db.vertraege)
            ..where((v) => v.name.equals('Strom Stadtwerke')))
          .getSingle()))!;
      await _oeffne(tester, VertragDialog(bisher: vertrag, vergebeneNamen: const {}));
      return _loeschtext(tester);
    }

    Future<String> kreditLoeschen() async {
      final kredit = (await tester.runAsync(() =>
          (db.select(db.kredite)..where((v) => v.name.equals('Autokredit'))).getSingle()))!;
      await _oeffne(tester, KreditDialog(bisher: kredit, vergebeneNamen: const {}));
      return _loeschtext(tester);
    }

    expect(
      await vertragLoeschen(),
      endsWith('Seine Zahlung verschwindet auch aus dem Kontostand von „Giro Alltag“. $schluss'),
    );
    // Die Zahlung vor dem Anfangsdatum des Haushaltskontos zählt nicht.
    await _lege(tester, db, konto: k.haushalt, datum: DateTime.utc(2026, 10, 3));
    await _lege(tester, db, konto: k.haushalt, datum: DateTime.utc(2026, 6, 3));
    expect(
      await vertragLoeschen(),
      endsWith('Seine Zahlung verschwindet auch aus dem Kontostand von „Giro Alltag“. Seine '
          'Zahlung verschwindet auch aus dem Kontostand von „Haushaltskonto“. $schluss'),
    );
    await _lege(tester, db, konto: k.giro, datum: DateTime.utc(2026, 10, 3));
    expect(
      await vertragLoeschen(),
      endsWith('Seine 2 Zahlungen verschwinden auch aus dem Kontostand von „Giro Alltag“. Seine '
          'Zahlung verschwindet auch aus dem Kontostand von „Haushaltskonto“. $schluss'),
    );

    expect(
      await kreditLoeschen(),
      endsWith('Seine Zahlung verschwindet auch aus dem Kontostand von „Giro Alltag“. $schluss'),
    );
    await _lege(
      tester,
      db,
      konto: k.giro,
      datum: DateTime.utc(2026, 10, 5),
      zahlungsart: zahlungsartKreditrate,
      zuordnung: 'Autokredit',
      betrag: 310,
    );
    await _lege(
      tester,
      db,
      konto: k.haushalt,
      datum: DateTime.utc(2026, 9, 1),
      zahlungsart: zahlungsartSondertilgung,
      zuordnung: 'Autokredit',
      betrag: 1000,
    );
    expect(
      await kreditLoeschen(),
      endsWith('Seine 2 Zahlungen verschwinden auch aus dem Kontostand von „Giro Alltag“. Seine '
          'Zahlung verschwindet auch aus dem Kontostand von „Haushaltskonto“. $schluss'),
    );
    await beendeApp(tester);
  });

  testWidgets('eine Zahlung mit Eingang trägt den Chip, auch mit einem Konto', (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      await db.into(db.vertraege).insert(VertraegeCompanion.insert(
            name: 'Strom Stadtwerke',
            kategorie: 'Energie',
            betrag: 95,
            intervall: 'monatlich',
          ));
      for (final (datum, notiz, zufluss) in [
        (DateTime.utc(2026, 11, 3), 'Abschlag November', null),
        (DateTime.utc(2026, 11, 12), 'Guthaben aus der Jahresabrechnung', true),
      ]) {
        await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
              datum: datum,
              zahlungsart: zahlungsartVertrag,
              zuordnung: 'Strom Stadtwerke',
              betrag: 84.20,
              notiz: Value(notiz),
              zufluss: Value(zufluss),
            ));
      }
    });
    await _vertragsansicht(tester, 'Strom Stadtwerke');

    // Mit einem Konto keine Spalte „Konto“; der Chip steht vor der Notiz.
    expect(_spalten(tester), ['Datum', 'Betrag', 'Notiz']);
    expect(_tabelle(tester).zeilenhoehe, 44);
    final chip = find.widgetWithText(StatusChip, 'Eingang');
    expect(chip, findsOneWidget);
    expect(tester.widget<StatusChip>(chip).typ, StatusTyp.info);
    expect(
      tester.widget<Tooltip>(find.ancestor(of: chip, matching: find.byType(Tooltip))).message,
      'Zählt auf dem Konto als Eingang. Restschuld und Ausgaben rechnen wie bisher.',
    );
    final notiz = tester.getRect(find.text('Guthaben aus der Jahresabrechnung'));
    expect(notiz.left - tester.getRect(chip).right, closeTo(8, 0.5));

    // Im Dialog ist das Kästchen angehakt; abgehakt schreibt Speichern NULL.
    await _tippe(tester, find.text('Guthaben aus der Jahresabrechnung'));
    expect(_kontoauswahl(), findsNothing);
    expect(tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, _eingang)).value,
        isTrue);
    await _tippe(tester, find.text(_eingang));
    await _speichern(tester);
    final zahlungen = await _zahlungen(tester, db);
    expect([for (final z in zahlungen) z.zufluss], [null, null]);
    expect(chip, findsNothing);

    // Ohne Eingang und ohne Anfangsstand: weder Kästchen noch Chip.
    await _tippe(tester, find.text('Abschlag November'));
    expect(find.text(_eingang), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));
    await beendeApp(tester);
  });

  testWidgets('die Zahlungstabellen zeigen ab zwei Konten die Spalte „Konto“ vor dem Betrag',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _lege(tester, db, konto: 999, datum: DateTime.utc(2026, 10, 3));
    await _lege(tester, db, konto: k.haushalt, datum: DateTime.utc(2026, 9, 3));

    void spalteVorBetrag() {
      final konto = tester.getRect(_inTabelle(tester, 'Konto'));
      final betrag = tester.getRect(_inTabelle(tester, 'Betrag'));
      // „Betrag“ steht rechtsbündig in seiner 100 breiten Spalte.
      expect(betrag.right - konto.left, closeTo(140 + _tabelle(tester).spaltenabstand + 100, 0.5));
      expect(_tabelle(tester).zeilenhoehe, 44);
    }

    await _vertragsansicht(tester, 'Strom Stadtwerke');
    for (final breite in const <double>[1424, 1200, 1000]) {
      tester.view.physicalSize = Size(breite, 960);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$breite');
      expect(_spalten(tester), ['Datum', 'Konto', 'Betrag', 'Notiz'], reason: '$breite');
      spalteVorBetrag();
    }
    expect(_inTabelle(tester, 'Giro Alltag'), findsOneWidget);
    expect(_inTabelle(tester, 'Haushaltskonto'), findsOneWidget);
    expect(_inTabelle(tester, 'unbekanntes Konto'), findsOneWidget);

    // Ein Eingang in der schmalen Notizspalte der Kreditzahlungen läuft auch
    // im kleinsten Fenster nicht über.
    await tester.runAsync(() => db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
          datum: DateTime.utc(2026, 10, 6),
          zahlungsart: zahlungsartKreditrate,
          zuordnung: 'Autokredit',
          betrag: 12,
          notiz: const Value('Gutschrift der Bank'),
          kontoId: Value(k.visa),
          zufluss: const Value(true),
        )));
    await tester.pumpAndSettle();
    await _kreditzahlungen(tester);
    for (final breite in const <double>[1424, 1200, 1100, 1000]) {
      tester.view.physicalSize = Size(breite, breite == 1100 ? 700 : 960);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$breite');
      expect(_spalten(tester), ['Datum', 'Art', 'Konto', 'Betrag', 'Gezahlt von', 'Notiz'],
          reason: '$breite');
      spalteVorBetrag();
      expect(_inTabelle(tester, 'Eingang'), findsOneWidget, reason: '$breite');
    }
    expect(_inTabelle(tester, 'Giro Alltag'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('mit einem Konto haben die Kreditzahlungen keine Spalte „Konto“', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _kreditzahlungen(tester);
    expect(_spalten(tester), ['Datum', 'Art', 'Betrag', 'Gezahlt von', 'Notiz']);
    expect(_tabelle(tester).zeilenhoehe, 44);
    await beendeApp(tester);
  });
}
