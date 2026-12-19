// Der Kontoimport mit mehreren Konten: Anbieter des Importverlaufs und die
// Ansicht mit dem Beispielhaushalt.
import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show OrderingTerm, Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kontoimport_repository.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/kontoimport/kontoimport.dart';
import 'package:finanzplanung/domain/kontoimport/wiedererkennung.dart';
import 'package:finanzplanung/ui/haushaltsbuch/dateiwahl.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontoimport_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontoimport_ansicht.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/dialograhmen.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/kontofilter.dart';
import 'package:finanzplanung/ui/widgets/modulkopf.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/tabellenkopf.dart';
import 'package:finanzplanung/ui/widgets/zweizeilig.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'beispielhaushalt.dart';
import 'test_app.dart';

const _import = 'Importierte Buchungen';
const _laeufe = 'Einlesevorgänge';
const _hausrat = 'Muster AG Versicherung Hausrat 11/2026';

/// Die Datei, die der nächste Klick auf „CSV-Datei wählen“ liefert.
Datei? _naechste;

/// Der Beispielhaushalt mit einer Dateiwahl, die [_naechste] liefert.
Future<(AppDatenbank, Beispielkonten)> _starte(
  WidgetTester tester, {
  bool mitEinlesevorgaengen = true,
  List<Override> ueberschreiben = const [],
}) {
  _naechste = null;
  return starteBeispielhaushalt(
    tester,
    mitEinlesevorgaengen: mitEinlesevorgaengen,
    ueberschreiben: [
      dateiwahlProvider.overrideWithValue(() async => _naechste),
      ...ueberschreiben,
    ],
  );
}

/// Ein Schritt an der Datenbank, während die App läuft.
Future<T?> _schreibe<T>(WidgetTester tester, Future<T> Function() schreiben) async {
  final ergebnis = await tester.runAsync(schreiben);
  await tester.pumpAndSettle();
  return ergebnis;
}

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _oeffne(WidgetTester tester) async {
  await _tippe(
    tester,
    find.descendant(of: find.byType(Seitenleiste), matching: find.text('Haushaltsbuch')),
  );
  await _tippe(tester, find.text('Kontoimport'));
}

Finder _imDialog(Finder f) => find.descendant(of: find.byType(Dialog), matching: f);

/// Die Beschriftung des Kontofilters.
String _filtertext(WidgetTester tester) => tester
    .widget<Text>(
      find.descendant(of: find.byType(Kontofilter), matching: find.textContaining('Konto: ')),
    )
    .data!;

/// Wählt im Kontofilter den Eintrag [eintrag].
Future<void> _filter(WidgetTester tester, String eintrag) async {
  await _tippe(tester, find.byType(Kontofilter));
  await _tippe(tester, find.widgetWithText(MenuItemButton, eintrag));
}

/// Räumt die Meldungen weg, damit die nächste gleich zu sehen ist.
Future<void> _ohneMeldung(WidgetTester tester) async {
  ScaffoldMessenger.of(tester.element(find.byType(KontoimportAnsicht))).clearSnackBars();
  await tester.pumpAndSettle();
}

List<(String, String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte)))
        (k.bezeichnung, k.wert, k.zusatz),
    ];

String _zusammenfassung(WidgetTester tester, String titel) =>
    tester.widget<Tabellenkopf>(find.widgetWithText(Tabellenkopf, titel)).zusammenfassung;

List<String> _texte(Widget zelle) => switch (zelle) {
      Column(:final children) || Row(:final children) => [
          for (final kind in children) ..._texte(kind),
        ],
      Text(:final data?) => [data],
      StatusChip(:final text) => [text],
      Zweizeilig(:final oben, :final unten) => [oben, unten],
      Tooltip(:final child?) => _texte(child),
      TextButton(:final child?) => _texte(child),
      _ => const [],
    };

/// Die Texte der Tabelle mit dem Titel [titel], je Zeile und Zelle.
List<List<List<String>>> _tabelle(WidgetTester tester, String titel) {
  final finder = find.widgetWithText(Datentabelle, titel);
  final tabelle = tester.widget<Datentabelle>(finder);
  final context = tester.element(finder);
  return [
    for (var i = 0; i < tabelle.zeilen; i++)
      [for (final zelle in tabelle.zellen(context, i)) _texte(zelle)],
  ];
}

List<String> _spalten(WidgetTester tester, String titel) => [
      for (final s in tester.widget<Datentabelle>(find.widgetWithText(Datentabelle, titel)).spalten)
        s.titel,
    ];

/// Text, Konto und Status der Zeilen der Importliste.
List<(String, String, String)> _zeilen(WidgetTester tester) => [
      for (final z in _tabelle(tester, _import)) (z[1].first, z[1].last, z[5].first),
    ];

/// Die Textknöpfe im Kopf der Importliste mit ihrem Text.
TextButton _kopfknopf(WidgetTester tester, String text) => tester.widget<TextButton>(
      find.descendant(
        of: find.widgetWithText(Tabellenkopf, _import),
        matching: find.widgetWithText(TextButton, text),
      ),
    );

/// Die Knöpfe „Zurücknehmen“ der Tabelle „Einlesevorgänge“ in Zeilenreihenfolge.
Finder _zuruecknehmen() => find.descendant(
      of: find.widgetWithText(Datentabelle, _laeufe),
      matching: find.widgetWithText(TextButton, 'Zurücknehmen'),
    );

const _kopf =
    'Buchungstag;Valuta;Name Zahlungsbeteiligter;Verwendungszweck;Umsatzstatus;Betrag (EUR)';

/// Eine Datei ohne IBAN mit den Umsätzen [umsaetze] (Tag, Text, Betrag).
Datei _datei(String name, List<(String, String, String)> umsaetze) => (
      name: name,
      bytes: utf8.encode([
        _kopf,
        for (final (tag, text, betrag) in umsaetze) '$tag;$tag;;$text;Gebucht;$betrag',
      ].join('\n')),
    );

/// Liest [datei] über den Dialog auf das Konto [konto] ein.
Future<void> _liesEin(WidgetTester tester, Datei datei, String konto) async {
  _naechste = datei;
  await _tippe(tester, find.text('CSV-Datei wählen').first);
  await _tippe(
    tester,
    _imDialog(find.widgetWithText(DropdownButtonFormField<int>, 'Konto der Datei')),
  );
  await _tippe(tester, find.text(konto).last);
  await _tippe(tester, _imDialog(find.byType(FilledButton)));
}

/// Eine offene Importzeile auf [kontoId].
ImportzeilenCompanion _zeile(
  int kontoId,
  DateTime tag,
  String text,
  double betrag, {
  String kategorie = 'Lebensmittel',
  int? lauf,
}) =>
    ImportzeilenCompanion.insert(
      buchungstag: tag,
      verwendungszweck: text,
      betrag: betrag,
      kategorieManuell: Value(kategorie),
      kontoId: Value(kontoId),
      importlaufId: Value(lauf),
    );

/// Hält [laufZuruecknehmen] an, bis [halt] fertig ist.
class _AngehaltenesRepository extends KontoimportRepository {
  _AngehaltenesRepository(super.db);

  Completer<void>? halt;

  @override
  Future<int> laufZuruecknehmen(int laufId) async {
    await halt?.future;
    return super.laufZuruecknehmen(laufId);
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('Anbieter des Importverlaufs', () {
    late AppDatenbank db;
    late Beispielkonten konten;
    late KontoimportRepository repo;
    ProviderContainer? container;

    setUp(() async {
      db = AppDatenbank(NativeDatabase.memory());
      konten = await legeBeispielhaushaltAn(db);
      repo = KontoimportRepository(db);
    });
    tearDown(() async {
      container?.dispose();
      container = null;
      await db.close();
    });

    ProviderContainer anbieter({List<Override> dazu = const []}) {
      container?.dispose();
      return container = ProviderContainer(overrides: [
          datenbankProvider.overrideWithValue(db),
          uhrProvider.overrideWithValue(() => beispielUhrzeit),
          stichtagProvider.overrideWithValue(beispielStichtag),
          ...dazu,
        ]);
    }

    /// Der Wert von [anbieter], sobald er [passt] – alles kommt als Strom aus
    /// der Datenbank und damit erst nach dem Schreiben an.
    Future<T> sobald<T>(ProviderListenable<T> anbieter, bool Function(T wert) passt) {
      final fertig = Completer<T>();
      final abo = container!.listen<T>(anbieter, (_, neu) {
        if (passt(neu) && !fertig.isCompleted) fertig.complete(neu);
      }, fireImmediately: true);
      return fertig.future.timeout(const Duration(seconds: 10)).whenComplete(abo.close);
    }

    /// Der geladene Wert von [anbieter], sobald er [erwartet] gleicht.
    Future<Map<int, DateTime?>> imVerlauf(
      ProviderListenable<AsyncValue<Map<int, DateTime?>>> anbieter,
      Map<int, DateTime?> erwartet,
    ) async {
      final wert = await sobald(
        anbieter,
        (w) =>
            w.hasValue &&
            !w.isLoading &&
            !w.hasError &&
            w.requireValue.length == erwartet.length &&
            erwartet.entries.every(
                (e) => w.requireValue.containsKey(e.key) && w.requireValue[e.key] == e.value),
      );
      return wert.requireValue;
    }

    Future<List<ImportlaufZeile>> laeufe() =>
        (db.select(db.importlaeufe)..orderBy([(l) => OrderingTerm(expression: l.id)])).get();

    test('übernommene und erledigte Bewegungen tragen den Tag ihres Einlesevorgangs; '
        'Laden und Fehler kommen durch', () async {
      anbieter();
      final november = (await laeufe()).singleWhere((l) => l.dateiname == 'giro_2026-11.csv');
      final oktober = (await laeufe()).singleWhere((l) => l.dateiname == 'giro_2026-10-11.csv');
      final zeilen = await db.select(db.importzeilen).get();
      final hausrat = zeilen.singleWhere((z) => z.verwendungszweck.contains('Hausrat'));
      final baeckerei = zeilen.singleWhere((z) => z.verwendungszweck.startsWith('Baeckerei'));

      // Wie „Trotzdem übernehmen“ und die Sammelübernahme: aus dem Einlesevorgang
      // vom 20.11.2026 eine Zahlung und eine Buchung auf Giro Alltag.
      await repo.uebernehmen([
        (
          importId: hausrat.id,
          buchung: null,
          zahlung: ZahlungenCompanion.insert(
            datum: hausrat.buchungstag,
            zahlungsart: zahlungsartVertrag,
            zuordnung: 'Hausrat',
            betrag: 14.90,
            kontoId: Value(konten.giro),
          ),
        ),
        (
          importId: baeckerei.id,
          zahlung: null,
          buchung: BuchungenCompanion.insert(
            datum: baeckerei.buchungstag,
            beschreibung: baeckerei.verwendungszweck,
            kategorie: 'Lebensmittel',
            typ: buchungstypAusgabe,
            betrag: 6.80,
            kontoId: Value(konten.giro),
          ),
        ),
      ], verarbeitetAm: beispielStichtag);
      final zahlung = (await (db.select(db.zahlungen)
                ..orderBy([(z) => OrderingTerm.desc(z.id)])
                ..limit(1))
              .getSingle())
          .id;
      final buchung = (await (db.select(db.buchungen)
                ..orderBy([(b) => OrderingTerm.desc(b.id)])
                ..limit(1))
              .getSingle())
          .id;

      expect(
        await imVerlauf(zahlungenImVerlaufProvider, {zahlung: DateTime.utc(2026, 11, 20)}),
        {zahlung: DateTime.utc(2026, 11, 20)},
      );
      expect(
        await imVerlauf(buchungenImVerlaufProvider, {buchung: DateTime.utc(2026, 11, 20)}),
        {buchung: DateTime.utc(2026, 11, 20)},
      );

      // Zeigen zwei Einträge auf dieselbe Zahlung, gilt der spätere.
      await db.into(db.importverlauf).insert(ImportverlaufCompanion.insert(
            kontoId: konten.giro,
            importlaufId: Value(oktober.id),
            buchungstag: hausrat.buchungstag,
            verwendungszweck: hausrat.verwendungszweck,
            betrag: hausrat.betrag,
            status: verlaufErledigt,
            zahlungId: Value(zahlung),
            verarbeitetAm: beispielStichtag,
          ));
      await imVerlauf(zahlungenImVerlaufProvider, {zahlung: DateTime.utc(2026, 11, 16)});
      await (db.delete(db.importverlauf)..where((v) => v.status.equals(verlaufErledigt))).go();
      await imVerlauf(zahlungenImVerlaufProvider, {zahlung: DateTime.utc(2026, 11, 20)});

      // Nach dem Zurücknehmen des Einlesevorgangs bleibt die Bewegung im
      // Verlauf, nur ohne Tag.
      expect(await repo.laufZuruecknehmen(november.id), 3);
      expect(await imVerlauf(zahlungenImVerlaufProvider, {zahlung: null}), {zahlung: null});
      expect(await imVerlauf(buchungenImVerlaufProvider, {buchung: null}), {buchung: null});

      // Ohne die Zahlung gilt ihr Eintrag nicht mehr.
      await (db.delete(db.zahlungen)..where((z) => z.id.equals(zahlung))).go();
      expect(await imVerlauf(zahlungenImVerlaufProvider, {}), isEmpty);
      expect(await imVerlauf(buchungenImVerlaufProvider, {buchung: null}), {buchung: null});

      // Ein entfernter Umsatz macht keine Bewegung zu einer aus dem Verlauf.
      final tankstelle = await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
            buchungstag: DateTime.utc(2026, 11, 17),
            verwendungszweck: 'Tankstelle Nord Kartenzahlung',
            betrag: -58.20,
            kontoId: Value(konten.giro),
          ));
      await repo.zeileEntfernen(tankstelle, verarbeitetAm: beispielStichtag);

      final verlauf = await sobald(
        gueltigerVerlaufProvider,
        (w) =>
            w.hasValue && !w.isLoading && w.requireValue.any((e) => e.status == verlaufEntfernt),
      );
      expect(
        [
          for (final e in verlauf.requireValue)
            if (e.status == verlaufEntfernt) (e.kontoId, e.text),
        ],
        [(konten.giro, 'Tankstelle Nord Kartenzahlung')],
      );
      expect(await imVerlauf(zahlungenImVerlaufProvider, {}), isEmpty);
      expect(await imVerlauf(buchungenImVerlaufProvider, {buchung: null}), {buchung: null});

      // Solange die Einlesevorgänge laden, laden auch die Anbieter des Verlaufs.
      final nie = StreamController<List<ImportlaufZeile>>();
      addTearDown(nie.close);
      anbieter(dazu: [importlaeufeProvider.overrideWith((ref) => nie.stream)]);

      // Der Verlauf selbst ist längst geladen.
      await sobald(gueltigerVerlaufProvider, (w) => w.hasValue && !w.isLoading);
      for (final verlauf in [buchungenImVerlaufProvider, zahlungenImVerlaufProvider]) {
        final abo = container!.listen(verlauf, (_, _) {});
        await pumpEventQueue();
        expect(container!.read(verlauf), isA<AsyncLoading<Map<int, DateTime?>>>());
        abo.close();
      }

      // Ein Fehler im Importverlauf erreicht Verlauf und Kontoimport.
      anbieter(dazu: [
        importverlaufProvider.overrideWith((ref) => Stream.error(StateError('Verlauf kaputt'))),
      ]);

      for (final ProviderListenable<AsyncValue<Object?>> quelle in [
        gueltigerVerlaufProvider,
        buchungenImVerlaufProvider,
        zahlungenImVerlaufProvider,
        kontoimportProvider,
      ]) {
        final wert = await sobald(quelle, (w) => w.hasError);
        expect(wert, isA<AsyncError<Object?>>());
        expect('${wert.error}', contains('Verlauf kaputt'));
      }
    });

    test('ohne Konto aus der Umstellung ist eine Zeile ohne Konto nie bereits erfasst',
        () async {
      await db.customStatement('UPDATE konten SET bestand = 0');
      // Eine Buchung und eine Importzeile ohne Konto mit gleichem Tag und Betrag.
      await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 11, 19),
            beschreibung: 'Kiosk ohne Konto',
            kategorie: 'Lebensmittel',
            typ: buchungstypAusgabe,
            betrag: 12.34,
          ));
      await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
            buchungstag: DateTime.utc(2026, 11, 19),
            verwendungszweck: 'Kiosk ohne Konto',
            betrag: -12.34,
          ));
      anbieter();

      final wert = await sobald(kontoimportProvider, (w) => w.hasValue && !w.isLoading);
      final zeile = wert.requireValue.zeilen
          .singleWhere((z) => z.zeile.verwendungszweck == 'Kiosk ohne Konto');
      expect(zeile.konto, isNull);
      expect(zeile.bereitsErfasst, isFalse);
      expect(zeile.zwillinge, isEmpty);
      expect(erledigungen(wert.requireValue.zeilen).map((e) => e.importId),
          isNot(contains(zeile.zeile.id)));
    });
  });

  group('Ansicht mit mehreren Konten', () {
    testWidgets('die Filterzeile steht zwischen Modulkopf und Kennzahlen', (tester) async {
      await _starte(tester);
      await _oeffne(tester);

      expect(_filtertext(tester), 'Konto: Alle Konten');
      final kopf = tester.getRect(find.byType(Modulkopf));
      final filter = tester.getRect(find.byType(Kontofilter));
      final kennzahl = tester.getRect(find.byType(KpiKarte).first);
      expect(filter.top - kopf.bottom, 24);
      expect(kennzahl.top - filter.bottom, 24);
      expect(filter.left, kopf.left);
      await beendeApp(tester);
    });

    testWidgets('der Filter wirkt auf Liste, Kennzahlen, Band und Knöpfe; „Liste leeren“ leert '
        'nur das gewählte Konto', (tester) async {
      final (db, k) = await _starte(tester);
      for (final (tag, text, betrag) in [
        (12, 'Buchhandlung am Markt', -12.0),
        (13, 'Cafe am Platz', -7.5),
      ]) {
        await _schreibe(tester,
            () => db.into(db.importzeilen).insert(_zeile(k.visa, DateTime.utc(2026, 11, tag),
                text, betrag)));
      }
      await _oeffne(tester);
      expect(_zeilen(tester), hasLength(7));

      await _filter(tester, 'Visa Beispielbank');
      expect(_filtertext(tester), 'Konto: Visa Beispielbank');
      expect(_zeilen(tester), [
        ('Buchhandlung am Markt', 'Visa Beispielbank', 'neu'),
        ('Cafe am Platz', 'Visa Beispielbank', 'neu'),
      ]);
      expect(_kennzahlen(tester).map((k) => k.$2), ['2', '0', '0']);
      expect(tester.widget<Hinweisband>(find.byType(Hinweisband)).zusatz,
          '2 Buchungen können übernommen werden');
      expect(find.text('2 übernehmen'), findsOneWidget);

      await _tippe(tester, find.text('Liste leeren'));
      expect(
        find.text('Alle 2 eingelesenen Buchungen von „Visa Beispielbank“ werden aus der '
            'Importliste entfernt. Haushaltsbuch und Zahlungen bleiben unverändert. Liest du die '
            'Datei noch einmal ein, kommen sie wieder.'),
        findsOneWidget,
      );
      await _tippe(tester, find.text('Leeren'));

      final zeilen = (await tester.runAsync(() => db.select(db.importzeilen).get()))!;
      expect(zeilen.map((z) => z.kontoId).toSet(), {k.giro});
      expect(zeilen, hasLength(5));
      expect(find.text('Noch nichts eingelesen'), findsOneWidget);
      await _filter(tester, 'Alle Konten');
      expect(_zeilen(tester), hasLength(5));
      await beendeApp(tester);
    });

    testWidgets('bereits erfasst gilt je Konto; eine übernommene Bewegung ist belegt',
        (tester) async {
      final (db, k) = await _starte(tester);
      await _schreibe(
        tester,
        () => (db.update(db.importzeilen)..where((z) => z.verwendungszweck.equals(_hausrat)))
            .write(const ImportzeilenCompanion(kategorieManuell: Value('Lebensmittel'))),
      );
      await _schreibe(tester,
          () => db.into(db.importzeilen).insert(_zeile(k.giro, DateTime.utc(2026, 11, 18),
              _hausrat, -14.90)));
      await _schreibe(tester,
          () => db.into(db.importzeilen).insert(_zeile(k.visa, DateTime.utc(2026, 11, 18),
              _hausrat, -14.90)));
      await _oeffne(tester);

      List<(String, String, String)> hausrat() =>
          [for (final z in _zeilen(tester)) if (z.$1 == _hausrat) z];
      expect(hausrat(), unorderedEquals([
        (_hausrat, 'Giro Alltag', 'bereits erfasst'),
        (_hausrat, 'Giro Alltag', 'bereits erfasst'),
        (_hausrat, 'Visa Beispielbank', 'doppelt? – prüfen'),
      ]));

      // Eine der beiden Giro-Zeilen wird trotzdem übernommen.
      await _filter(tester, 'Giro Alltag');
      await _tippe(tester,
          find.descendant(of: find.widgetWithText(Datentabelle, _import),
              matching: find.text(_hausrat)).first);
      // Das Stichwort macht aus der Zeile eine Zahlung auf den Vertrag „Hausrat“.
      await _tippe(tester, find.text('Trotzdem übernehmen'));
      expect(find.text('1 Zahlung gebucht.'), findsOneWidget);

      // Die neue Zahlung ist belegt: Zwilling der zweiten Zeile bleibt nur
      // die alte Zahlung „Hausrat“.
      await _filter(tester, 'Alle Konten');
      expect(hausrat(), unorderedEquals([
        (_hausrat, 'Giro Alltag', 'bereits erfasst'),
        (_hausrat, 'Visa Beispielbank', 'doppelt? – prüfen'),
      ]));
      await _tippe(tester,
          find.descendant(of: find.widgetWithText(Datentabelle, _import),
              matching: find.text(_hausrat)).first);
      expect(_tabelle(tester, 'Erfasst in'), hasLength(1));
      await _tippe(tester, _imDialog(find.text('Abbrechen')));

      // Ohne die alte Zahlung ist die zweite Giro-Zeile neu – die übernommene
      // zählt nicht als Zwilling.
      await _schreibe(
        tester,
        () => (db.delete(db.zahlungen)..where((z) => z.notiz.equals('Hausrat Muster AG'))).go(),
      );
      expect(hausrat(), unorderedEquals([
        (_hausrat, 'Giro Alltag', 'neu'),
        (_hausrat, 'Visa Beispielbank', 'neu'),
      ]));
      await beendeApp(tester);
    });

    testWidgets('ein Filter auf ein gelöschtes Konto gilt als „Alle Konten“; der Weg in den '
        'Kontoimport setzt ihn zurück', (tester) async {
      final (db, k) = await _starte(tester);
      final sparbuch = (await _schreibe(
        tester,
        () => db.into(db.konten).insert(KontenCompanion.insert(
              name: 'Sparbuch',
              art: kontoartTagesgeld,
              position: const Value(5),
            )),
      ))!;
      await _oeffne(tester);

      await _filter(tester, 'Sparbuch');
      expect(_filtertext(tester), 'Konto: Sparbuch');
      await _schreibe(
          tester, () => (db.delete(db.konten)..where((k) => k.id.equals(sparbuch))).go());
      expect(_filtertext(tester), 'Konto: Alle Konten');
      expect(_zeilen(tester), hasLength(5));

      final container = ProviderScope.containerOf(tester.element(find.byType(KontoimportAnsicht)));
      container.read(kontoimportFilterProvider.notifier).waehle(k.visa);
      await tester.pumpAndSettle();
      expect(_filtertext(tester), 'Konto: Visa Beispielbank');
      container.read(ausgewaehltesModulProvider.notifier).oeffneKontoimport();
      await tester.pumpAndSettle();
      expect(container.read(kontoimportFilterProvider), isNull);
      expect(_filtertext(tester), 'Konto: Alle Konten');
      await beendeApp(tester);
    });

    testWidgets('nach dem Einlesen erst die Meldung, dann springt der Filter auf das Konto der '
        'Datei', (tester) async {
      await _starte(tester);
      await _oeffne(tester);

      // Filter auf ein anderes Konto: Er springt.
      await _filter(tester, 'Giro Alltag');
      await _liesEin(
        tester,
        _datei('visa_a.csv', [('16.11.2026', 'Buchhandlung', '-12,00'),
            ('17.11.2026', 'Cafe', '-7,50')]),
        'Visa Beispielbank',
      );
      expect(find.text('2 Umsätze eingelesen.'), findsOneWidget);
      expect(_filtertext(tester), 'Konto: Visa Beispielbank');
      expect(_zeilen(tester).map((z) => z.$2), ['Visa Beispielbank', 'Visa Beispielbank']);
      await _ohneMeldung(tester);

      // „Alle Konten“ bleibt.
      await _filter(tester, 'Alle Konten');
      await _liesEin(
        tester,
        _datei('visa_b.csv', [('18.11.2026', 'Kiosk', '-3,00'),
            ('19.11.2026', 'Bäckerei', '-4,10')]),
        'Visa Beispielbank',
      );
      expect(find.text('2 Umsätze eingelesen.'), findsOneWidget);
      expect(_filtertext(tester), 'Konto: Alle Konten');
      expect(_zeilen(tester), hasLength(9));
      await _ohneMeldung(tester);

      // Der Filter auf dem Konto der Datei bleibt.
      await _filter(tester, 'Visa Beispielbank');
      await _liesEin(
        tester,
        _datei('visa_c.csv', [('19.11.2026', 'Apotheke', '-9,20'),
            ('19.11.2026', 'Drogerie', '-5,60')]),
        'Visa Beispielbank',
      );
      expect(find.text('2 Umsätze eingelesen.'), findsOneWidget);
      expect(_filtertext(tester), 'Konto: Visa Beispielbank');
      expect(_zeilen(tester), hasLength(6));
      await _ohneMeldung(tester);

      // „Abbrechen“ ändert nichts.
      await _filter(tester, 'Giro Alltag');
      final vorher = _zeilen(tester);
      _naechste = _datei('visa_d.csv', [('19.11.2026', 'Buchladen', '-1,00')]);
      await _tippe(tester, find.text('CSV-Datei wählen').first);
      await _tippe(tester, _imDialog(find.text('Abbrechen')));
      expect(find.byType(SnackBar), findsNothing);
      expect(_filtertext(tester), 'Konto: Giro Alltag');
      expect(_zeilen(tester), vorher);
      await beendeApp(tester);
    });

    testWidgets('zweite Zeile mit dem Konto; vor dem Anfangsstand mit Tooltip und übernehmbar',
        (tester) async {
      final (db, k) = await _starte(tester);
      await _schreibe(tester,
          () => db.into(db.importzeilen).insert(_zeile(k.haushalt, DateTime.utc(2026, 6, 20),
              'Wochenmarkt Juni', -50)));
      await _oeffne(tester);

      expect(_spalten(tester, _import), [
        'Buchungstag',
        'Verwendungszweck / Empfänger',
        'Kategorie',
        'Ziel',
        'Betrag',
        'Status',
      ]);
      final zeilen = _tabelle(tester, _import);
      expect(zeilen.first[1], ['Wochenmarkt Juni', 'Haushaltskonto']);
      expect(zeilen.first[5], ['neu', 'vor dem Anfangsstand']);
      expect({for (final z in zeilen.skip(1)) z[1].last}, {'Giro Alltag'});
      expect({for (final z in zeilen.skip(1)) z[5].length}, {1});
      expect(
        find.byWidgetPredicate((w) =>
            w is Tooltip &&
            w.message ==
                'Zählt im Haushalt, aber nicht zum Kontostand von „Haushaltskonto“ '
                    '(Anfangsstand am 01.07.2026).'),
        findsOneWidget,
      );
      await _filter(tester, 'Haushaltskonto');
      expect(find.text('1 übernehmen'), findsOneWidget);

      await _tippe(tester, find.text('Wochenmarkt Juni'));
      expect(_imDialog(find.text('vor dem Anfangsstand – zählt nicht zum Kontostand')),
          findsOneWidget);
      await _tippe(tester, _imDialog(find.text('Abbrechen')));

      // Ohne Betrag des Anfangsstands ist das Anfangsdatum keine Grenze.
      await _schreibe(
        tester,
        () => (db.update(db.konten)..where((konto) => konto.id.equals(k.haushalt)))
            .write(const KontenCompanion(anfangsstand: Value(null))),
      );
      expect(_tabelle(tester, _import).first[5], ['neu']);
      expect(find.text('vor dem Anfangsstand'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('mit Filter auf ein Konto nennt die Zusammenfassung, bis wann eingelesen ist',
        (tester) async {
      await _starte(tester);
      await _oeffne(tester);
      expect(_zusammenfassung(tester, _import), '5 Buchungen · 16.11.2026 bis 18.11.2026');

      await _filter(tester, 'Giro Alltag');
      for (final breite in [1440.0, 1100.0]) {
        tester.view.physicalSize = Size(breite, 960);
        await tester.pumpAndSettle();
        expect(
          _zusammenfassung(tester, _import),
          '5 Buchungen · 16.11.2026 bis 18.11.2026 · eingelesen bis 19.11.2026',
        );
        expect(_kopfknopf(tester, 'Bereits erfasste als erledigt merken').onPressed, isNotNull);
        expect(tester.takeException(), isNull, reason: '$breite');

        // Der Kopf steht in der sichtbaren Breite: Der Titel bleibt einzeilig, und alle Knöpfe
        // sind ohne Verschieben erreichbar.
        final kopf = find.widgetWithText(Tabellenkopf, _import);
        expect(tester.widget<Datentabelle>(find.widgetWithText(Datentabelle, _import)).kopfFest,
            isTrue);
        expect(
          tester.getSize(find.descendant(of: kopf, matching: find.text(_import))).height,
          lessThan(30),
          reason: '$breite',
        );
        for (final knopf in [
          find.descendant(of: kopf, matching: find.byType(TextButton)).first,
          find.descendant(of: kopf, matching: find.byType(FilledButton)),
        ]) {
          final lage = tester.getRect(knopf);
          expect(lage.left, greaterThanOrEqualTo(264), reason: '$breite');
          expect(lage.right, lessThanOrEqualTo(breite), reason: '$breite');
        }
      }
      await beendeApp(tester);
    });

    testWidgets('Zusatz und Fußsatz sprechen von demselben Konto', (tester) async {
      await _starte(tester);
      await _oeffne(tester);

      expect(_kennzahlen(tester).last,
          ('Bereits erfasst', '1', 'gleicher Tag und gleicher Betrag auf demselben Konto'));
      expect(
        find.text('Die Datei wird nur auf diesem Rechner gelesen. Als „bereits erfasst“ gilt eine '
            'Buchung, wenn im Haushaltsbuch oder bei den Zahlungen schon ein Eintrag mit gleichem '
            'Datum und gleichem Betrag auf demselben Konto steht. Ist es doch eine andere '
            'Buchung, öffne die Zeile und wähle „Trotzdem übernehmen“.'),
        findsOneWidget,
      );
      await beendeApp(tester);
    });

    testWidgets('die Tabelle „Einlesevorgänge“ zeigt die Läufe, neueste zuerst', (tester) async {
      final (db, _) = await _starte(tester);
      await _oeffne(tester);
      final laeufe = (await tester.runAsync(() => (db.select(db.importlaeufe)
            ..orderBy([(l) => OrderingTerm.desc(l.id)]))
          .get()))!;

      expect(_zusammenfassung(tester, _laeufe), '4 Einlesevorgänge · neueste zuerst');
      expect(_spalten(tester, _laeufe),
          ['Konto', 'Datei', 'Zeitraum', 'Umsätze', 'Stand laut Datei', '']);
      final zeilen = _tabelle(tester, _laeufe);
      expect([for (final z in zeilen) z[1].first], [for (final l in laeufe) l.dateiname]);
      final november = zeilen.singleWhere((z) => z[1].first == 'giro_2026-11.csv');
      expect(november, [
        ['Giro Alltag'],
        ['giro_2026-11.csv', 'eingelesen am 20.11.2026'],
        ['01.11.2026 – 19.11.2026'],
        ['5 neu · 7 schon bekannt', '1 vorgemerkt'],
        [euro(3429.31), 'am 19.11.2026'],
        ['Zurücknehmen'],
      ]);
      expect(zeilen.singleWhere((z) => z[1].first == 'haushalt_2026-07.csv')[3],
          ['3 neu', '6 vor dem Anfangsstand']);
      expect(zeilen.singleWhere((z) => z[1].first == 'visa_2026-10.csv')[3],
          ['18 neu', '2 vorgemerkt']);
      expect(zeilen.singleWhere((z) => z[1].first == 'giro_2026-10-11.csv')[3], ['41 neu']);

      // Zwischen der Importliste und den Stichwörtern.
      final karte = tester.getRect(find.widgetWithText(Datentabelle, _laeufe));
      expect(karte.top, greaterThan(tester.getRect(find.widgetWithText(Datentabelle, _import))
          .bottom));
      expect(karte.bottom, lessThan(tester.getRect(find.widgetWithText(Datentabelle,
          'Stichwörter')).top));

      await _filter(tester, 'Giro Alltag');
      expect(_zusammenfassung(tester, _laeufe), '2 Einlesevorgänge · neueste zuerst');
      expect(_spalten(tester, _laeufe),
          ['Datei', 'Zeitraum', 'Umsätze', 'Stand laut Datei', '']);
      expect(
        [for (final z in _tabelle(tester, _laeufe)) z[0].first],
        [for (final l in laeufe) if (l.dateiname.startsWith('giro')) l.dateiname],
      );
      await beendeApp(tester);
    });

    testWidgets('ein Konto ohne Lauf zeigt den Leertext der Einlesevorgänge; ohne jeden Lauf '
        'fehlen sie', (tester) async {
      await _starte(tester);
      await _oeffne(tester);

      await _filter(tester, 'Tagesgeld Beispielbank');
      expect(find.text('Noch keine Datei für dieses Konto eingelesen.'), findsOneWidget);
      expect(_zusammenfassung(tester, _laeufe), '');
      expect(_spalten(tester, _laeufe), ['Datei', 'Zeitraum', 'Umsätze', 'Stand laut Datei', '']);
      expect(find.text('Noch nichts eingelesen'), findsOneWidget);
      expect(find.widgetWithText(Tabellenkopf, _import), findsNothing);
      await beendeApp(tester);

      await _starte(tester, mitEinlesevorgaengen: false);
      await _oeffne(tester);
      expect(find.text(_laeufe), findsNothing);
      expect(find.text('Zurücknehmen'), findsNothing);
      expect(_zeilen(tester), hasLength(5));
      await beendeApp(tester);
    });

    testWidgets('„Zurücknehmen“ fragt mit allen Absätzen, sperrt und meldet', (tester) async {
      late _AngehaltenesRepository repo;
      final (db, k) = await _starte(tester, ueberschreiben: [
        kontoimportRepositoryProvider
            .overrideWith((ref) => repo = _AngehaltenesRepository(ref.watch(datenbankProvider))),
      ]);
      final lauf = (await _schreibe(
        tester,
        () => db.into(db.importlaeufe).insert(ImportlaeufeCompanion.insert(
              kontoId: k.tagesgeld,
              dateiname: const Value('tagesgeld_2026-10.csv'),
              eingelesenAm: DateTime.utc(2026, 11, 1),
              von: DateTime.utc(2026, 10, 1),
              bis: DateTime.utc(2026, 10, 31),
            )),
      ))!;
      final spaeter = (await _schreibe(
        tester,
        () => db.into(db.importlaeufe).insert(ImportlaeufeCompanion.insert(
              kontoId: k.tagesgeld,
              dateiname: const Value('tagesgeld_2026-10-11.csv'),
              eingelesenAm: DateTime.utc(2026, 11, 18),
              von: DateTime.utc(2026, 10, 15),
              bis: DateTime.utc(2026, 11, 15),
            )),
      ))!;
      for (final (tag, text) in [(10, 'Zinsgutschrift Oktober'), (20, 'Gebühr Oktober')]) {
        await _schreibe(tester,
            () => db.into(db.importzeilen).insert(_zeile(k.tagesgeld, DateTime.utc(2026, 10, tag),
                text, 2.5, lauf: lauf)));
      }
      final buchung = (await _schreibe(
        tester,
        () => db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 10, 5),
              beschreibung: 'Zinsen September',
              kategorie: 'Kapitalerträge',
              typ: buchungstypEinnahme,
              betrag: 4.2,
              kontoId: Value(k.tagesgeld),
            )),
      ))!;
      await _schreibe(
        tester,
        () => db.into(db.importverlauf).insert(ImportverlaufCompanion.insert(
              kontoId: k.tagesgeld,
              importlaufId: Value(lauf),
              buchungstag: DateTime.utc(2026, 10, 5),
              verwendungszweck: 'Zinsen September',
              betrag: 4.2,
              status: verlaufUebernommen,
              buchungId: Value(buchung),
              verarbeitetAm: DateTime.utc(2026, 11, 1),
            )),
      );
      await _oeffne(tester);
      await _filter(tester, 'Tagesgeld Beispielbank');
      expect([for (final z in _tabelle(tester, _laeufe)) z[0].first],
          ['tagesgeld_2026-10-11.csv', 'tagesgeld_2026-10.csv']);

      await _tippe(tester, _zuruecknehmen().at(1));
      expect(find.text('Einlesevorgang zurücknehmen?'), findsOneWidget);
      expect(
        find.text('2 offene Buchungen dieses Einlesevorgangs werden aus der Importliste '
            'genommen.\n\nEine schon übernommene bleibt auf „Tagesgeld Beispielbank“ – ändere '
            'dort ihr Konto oder lösche sie.\n\nDer Einlesevorgang vom 18.11.2026 überschneidet '
            'sich – lies danach die Datei „tagesgeld_2026-10-11.csv“ noch einmal ein.'),
        findsOneWidget,
      );
      final knopf = find.widgetWithText(TextButton, 'Zurücknehmen').last;
      expect(tester.widget<TextButton>(knopf).style?.foregroundColor, isNull);

      // Solange das Zurücknehmen läuft, ist alles gesperrt.
      repo.halt = Completer<void>();
      await _tippe(tester, knopf);
      for (final z in tester.widgetList<TextButton>(_zuruecknehmen())) {
        expect(z.onPressed, isNull);
      }
      expect(_kopfknopf(tester, 'Liste leeren').onPressed, isNull);
      await tester.tap(_zuruecknehmen().first, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text('Einlesevorgang zurücknehmen?'), findsNothing);
      repo.halt!.complete();
      await tester.pumpAndSettle();

      expect(find.text('Einlesevorgang zurückgenommen.'), findsOneWidget);
      expect(
        [for (final l in (await tester.runAsync(() => db.select(db.importlaeufe).get()))!) l.id],
        isNot(contains(lauf)),
      );
      expect(
        [
          for (final z in (await tester.runAsync(() => db.select(db.importzeilen).get()))!)
            if (z.kontoId == k.tagesgeld) z,
        ],
        isEmpty,
      );
      final verlauf = (await tester.runAsync(() => db.select(db.importverlauf).get()))!;
      expect([for (final e in verlauf) (e.status, e.buchungId)], [(verlaufUebernommen, buchung)]);
      expect(
        await tester.runAsync(() =>
            (db.select(db.buchungen)..where((b) => b.id.equals(buchung))).getSingleOrNull()),
        isNotNull,
      );
      expect(_zusammenfassung(tester, _laeufe), '1 Einlesevorgang');
      expect(_zuruecknehmen().evaluate(), hasLength(1));
      expect(spaeter, isNot(lauf));

      // Ein Lauf ohne offene und übernommene Zeilen.
      await _tippe(tester, _zuruecknehmen().first);
      expect(
        find.text('Der Einlesevorgang wird gelöscht. Haushaltsbuch und Zahlungen bleiben '
            'unverändert.'),
        findsOneWidget,
      );
      await _tippe(tester, find.text('Abbrechen').last);
      expect(_zusammenfassung(tester, _laeufe), '1 Einlesevorgang');
      await beendeApp(tester);
    });

    testWidgets('„Bereits erfasste als erledigt merken“ merkt sich die angezeigten Zeilen',
        (tester) async {
      final (db, k) = await _starte(tester);
      await _schreibe(
        tester,
        () => db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 11, 17),
              beschreibung: 'Tankstelle Nord',
              kategorie: 'Mobilität',
              typ: buchungstypAusgabe,
              betrag: 58.20,
              kontoId: Value(k.giro),
            )),
      );
      await _oeffne(tester);
      for (final breite in [1440.0, 1100.0]) {
        tester.view.physicalSize = Size(breite, 960);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$breite');
      }
      tester.view.physicalSize = const Size(1440, 960);
      await tester.pumpAndSettle();
      const frage = '2 bereits erfasste Buchungen werden aus der Importliste genommen und beim '
          'nächsten Einlesen übersprungen. Haushaltsbuch und Zahlungen bleiben unverändert.';

      // Verschwindet eine Zeile vor dem Bestätigen, wird nichts gemerkt.
      await _tippe(tester, find.text('Bereits erfasste als erledigt merken'));
      expect(find.text('Als erledigt merken?'), findsOneWidget);
      expect(find.text(frage), findsOneWidget);
      await tester.runAsync(() => db.customStatement(
          "DELETE FROM importzeilen WHERE verwendungszweck = 'Tankstelle Nord Kartenzahlung'"));
      await _tippe(tester, find.text('Als erledigt merken').last);
      expect(
        find.text('Eine der Buchungen steht nicht mehr in der Importliste. Es wurde nichts '
            'gemerkt – sieh dir die Liste noch einmal an.'),
        findsOneWidget,
      );
      expect(await tester.runAsync(() => db.select(db.importverlauf).get()), isEmpty);
      await _ohneMeldung(tester);

      await _schreibe(tester,
          () => db.into(db.importzeilen).insert(_zeile(k.giro, DateTime.utc(2026, 11, 17),
              'Tankstelle Nord Kartenzahlung', -58.20, kategorie: '')));
      await _tippe(tester, find.text('Bereits erfasste als erledigt merken'));
      expect(find.text(frage), findsOneWidget);
      expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Als erledigt merken').last)
          .style?.foregroundColor, isNull);
      await _tippe(tester, find.text('Als erledigt merken').last);

      expect(find.text('2 Buchungen als erledigt gemerkt.'), findsOneWidget);
      expect(_zeilen(tester).map((z) => z.$1), [
        'Baeckerei Korn Filiale 3',
        'Ruecklastschrift Fitnessstudio Aktiv',
        'Muster Telekom Mobilfunk 11/2026',
      ]);
      expect(find.text('Bereits erfasste als erledigt merken'), findsNothing);
      final verlauf = (await tester.runAsync(() => db.select(db.importverlauf).get()))!;
      expect(
        [for (final e in verlauf) (e.status, e.kontoId, e.buchungId != null, e.zahlungId != null)],
        unorderedEquals([
          (verlaufErledigt, k.giro, true, false),
          (verlaufErledigt, k.giro, false, true),
        ]),
      );

      // Beim nächsten Einlesen kommen beide nicht wieder.
      final wieder = einzulesendeUmsaetze(
        umsaetze: [
          Umsatz(buchungstag: DateTime.utc(2026, 11, 17), text: 'Tankstelle Nord Kartenzahlung',
              betrag: -58.20),
          Umsatz(buchungstag: DateTime.utc(2026, 11, 18), text: _hausrat, betrag: -14.90),
        ],
        offen: const [],
        verlauf: [
          for (final e in verlauf)
            (
              id: e.id,
              kontoId: e.kontoId,
              importlaufId: e.importlaufId,
              buchungstag: e.buchungstag,
              text: e.verwendungszweck,
              betrag: e.betrag,
              status: e.status,
              buchungId: e.buchungId,
              zahlungId: e.zahlungId,
            ),
        ],
      );
      expect(wieder.neu, isEmpty);
      await beendeApp(tester);
    });

    testWidgets('ein Konto ohne Zeilen zeigt den Leerzustand ohne Tabellenkopf', (tester) async {
      await _starte(tester);
      await _oeffne(tester);

      await _filter(tester, 'Visa Beispielbank');
      expect(find.text('Noch nichts eingelesen'), findsOneWidget);
      expect(find.widgetWithText(Tabellenkopf, _import), findsNothing);
      expect(find.byType(Hinweisband), findsNothing);
      expect(_kennzahlen(tester).map((k) => k.$2), ['0', '0', '0']);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('der Dialog einer bereits erfassten Zeile nennt das Konto und merkt sie als '
        'erledigt', (tester) async {
      await _starte(tester);
      await _oeffne(tester);

      await _tippe(tester, find.text(_hausrat));
      final hinweis = tester.widgetList<Dialoghinweis>(_imDialog(find.byType(Dialoghinweis)));
      expect(hinweis.first.text, endsWith(' · Giro Alltag'));
      expect(hinweis.first.text, startsWith('18.11.2026 · $_hausrat · '));
      final entfernen = tester.getRect(_imDialog(find.text('Entfernen')));
      final trotzdem = tester.getRect(_imDialog(find.text('Trotzdem übernehmen')));
      final erledigt = tester.getRect(_imDialog(find.text('Als erledigt merken')));
      expect(entfernen.center.dy, closeTo(trotzdem.center.dy, 0.1));
      expect(erledigt.top, greaterThan(trotzdem.bottom));
      expect(tester.takeException(), isNull);

      await _tippe(tester, _imDialog(find.text('Als erledigt merken')));
      expect(find.text('Als erledigt merken?'), findsOneWidget);
      expect(
        find.text('Die bereits erfasste Buchung wird aus der Importliste genommen und beim '
            'nächsten Einlesen übersprungen. Haushaltsbuch und Zahlungen bleiben unverändert.'),
        findsOneWidget,
      );
      await _tippe(tester, find.text('Als erledigt merken').last);
      expect(find.text('Importierte Buchung'), findsNothing);
      expect(find.text('1 Buchung als erledigt gemerkt.'), findsOneWidget);
      expect(_zeilen(tester).map((z) => z.$1), isNot(contains(_hausrat)));
      await beendeApp(tester);
    });

    testWidgets('„Trotzdem übernehmen“ bucht auf das Konto der Zeile und merkt sich die Zeile',
        (tester) async {
      final (db, k) = await _starte(tester);
      await _schreibe(
        tester,
        () => db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
              datum: DateTime.utc(2026, 11, 18),
              zahlungsart: zahlungsartVertrag,
              zuordnung: 'Hausrat',
              betrag: 14.90,
              kontoId: Value(k.visa),
            )),
      );
      await _schreibe(
        tester,
        () => db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
              buchungstag: DateTime.utc(2026, 11, 18),
              verwendungszweck: _hausrat,
              betrag: -14.90,
              kategorieManuell: const Value('Versicherungen'),
              zielManuell: const Value('Zahlungen'),
              zahlungsart: const Value(zahlungsartVertrag),
              zuordnung: const Value('Hausrat'),
              kontoId: Value(k.visa),
            )),
      );
      final vorher = (await tester.runAsync(() => db.select(db.zahlungen).get()))!.length;
      await _oeffne(tester);

      await _filter(tester, 'Visa Beispielbank');
      expect(_zeilen(tester), [(_hausrat, 'Visa Beispielbank', 'bereits erfasst')]);
      await _tippe(tester, find.text(_hausrat));
      await _tippe(tester, find.text('Trotzdem übernehmen'));
      expect(find.text('1 Zahlung gebucht.'), findsOneWidget);

      final zahlungen = (await tester.runAsync(() => (db.select(db.zahlungen)
            ..orderBy([(z) => OrderingTerm(expression: z.id)]))
          .get()))!;
      expect(zahlungen, hasLength(vorher + 1));
      final neu = zahlungen.last;
      expect((neu.kontoId, neu.gezahltVon, neu.betrag), (k.visa, gezahltVonPerson1, 14.90));
      final verlauf = (await tester.runAsync(() => db.select(db.importverlauf).get()))!;
      expect(
        [for (final e in verlauf) (e.status, e.kontoId, e.zahlungId, e.buchungId, e.verarbeitetAm)],
        [(verlaufUebernommen, k.visa, neu.id, null, DateTime.utc(2026, 11, 20))],
      );
      await beendeApp(tester);
    });

    testWidgets('übernommene Zeilen im abgestimmten Zeitraum stehen in der Meldung',
        (tester) async {
      final (db, k) = await _starte(tester);
      await _schreibe(tester, () => db.delete(db.importzeilen).go());
      for (final (tag, text, betrag) in [
        (20, 'Wochenmarkt August', -23.40),
        (25, 'Bäckerei August', -6.10),
      ]) {
        await _schreibe(tester,
            () => db.into(db.importzeilen).insert(_zeile(k.giro, DateTime.utc(2026, 8, tag),
                text, betrag)));
      }
      await _oeffne(tester);

      await _tippe(tester, find.text('2 übernehmen'));
      expect(
        find.text('2 Buchungen ins Haushaltsbuch übernommen. 2 übernommene Umsätze liegen im '
            'abgestimmten Zeitraum von „Giro Alltag“ (bis 31.08.2026).'),
        findsOneWidget,
      );
      await beendeApp(tester);
    });

    testWidgets('scheitert der Importverlauf, sagt es die Ansicht', (tester) async {
      await _starte(tester, ueberschreiben: [
        importverlaufProvider.overrideWith((ref) => Stream.error(StateError('Verlauf kaputt'))),
      ]);
      await _oeffne(tester);

      expect(find.textContaining('Der Kontoimport konnte nicht berechnet werden: '),
          findsOneWidget);
      expect(find.textContaining('Verlauf kaputt'), findsOneWidget);
      expect(find.byType(Kontofilter), findsNothing);
      await beendeApp(tester);
    });
  });
}
