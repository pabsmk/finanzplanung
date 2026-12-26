// Ein kleiner Rahmen für die Tests der Karte „Bewilligte Leistungen“ und ihres
// Dialogs: die Karte allein auf einer Seite, mit einer Datenbank im Speicher.
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart' show uhrProvider;
import 'package:finanzplanung/data/bewilligungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/domain/zuschuesse/bewilligung.dart';
import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/zuschuesse/bewilligungskarte.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

/// Ein Satz mit Beträgen, wie die App ihn zeigt: Vor dem „€“ steht ein
/// geschütztes Leerzeichen.
String mitBetrag(String satz) => satz.replaceAll(' €', '\u00A0€');

/// Die Karte auf einer Seite; [stichtag] lässt sich mit [setzeStichtag] ändern.
class Kartenrahmen {
  Kartenrahmen(this.tester);

  final WidgetTester tester;
  late final AppDatenbank db;
  late DateTime _stichtag;

  Future<void> starte({
    DateTime? stichtag,
    Future<void> Function(Kartenrahmen r)? vorbereiten,
    List<Override> ueberschreiben = const [],
    Size fenster = const Size(1440, 960),
    double kartenbreite = 1112,
    double schrift = 1,
    bool warte = true,
  }) async {
    _stichtag = stichtag ?? tag(2027, 3, 15);
    tester.view.physicalSize = fenster;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = AppDatenbank(NativeDatabase.memory(), uhr: () => DateTime(2027, 3, 15, 8));
    addTearDown(() async {
      if (find.byType(Bewilligungskarte, skipOffstage: false).evaluate().isNotEmpty) {
        await beende();
      }
      await db.close();
    });
    await tester.runAsync(() async {
      // Öffnet die Datenbank, bevor die Zeit des Tests gilt.
      await db.select(db.einstellungen).get();
      await vorbereiten?.call(this);
    });
    await tester.pumpWidget(ProviderScope(
      retry: (_, _) => null,
      overrides: [
        datenbankProvider.overrideWithValue(db),
        stichtagProvider.overrideWith((_) => _stichtag),
        uhrProvider.overrideWithValue(
          () => DateTime(_stichtag.year, _stichtag.month, _stichtag.day, 8),
        ),
        ...ueberschreiben,
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: appThema(),
        locale: const Locale('de', 'DE'),
        supportedLocales: const [Locale('de', 'DE')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, kind) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(schrift)),
          child: kind!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: kartenbreite, child: const Bewilligungskarte()),
            ),
          ),
        ),
      ),
    ));
    if (warte) await tester.pumpAndSettle();
  }

  Future<void> beende() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  ProviderContainer get container =>
      ProviderScope.containerOf(tester.element(find.byType(Bewilligungskarte)));

  Future<void> setzeStichtag(DateTime neu) async {
    _stichtag = neu;
    container.invalidate(stichtagProvider);
    await tester.pumpAndSettle();
  }

  // ---- Daten ----

  Future<int> einnahme({
    String name = 'Wohngeld',
    String kategorie = 'Kindergeld & Zuschüsse',
    double betrag = 180,
    String intervall = 'monatlich',
    DateTime? beginn,
    DateTime? ende,
  }) =>
      db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
            bezeichnung: name,
            kategorie: kategorie,
            betrag: betrag,
            intervall: intervall,
            beginn: Value(beginn),
            ende: Value(ende),
          ));

  /// Trägt eine Zeile ein, ohne etwas zu prüfen.
  Future<int> bewilligung({
    String art = 'wohngeld',
    DateTime? von,
    DateTime? bis,
    double? betrag,
    DateTime? beantragt,
    DateTime? bescheid,
    int? einnahmeId,
    String notiz = '',
  }) =>
      db.into(db.bewilligungen).insert(BewilligungenCompanion.insert(
            art: art,
            von: Value(von),
            bis: Value(bis),
            betragMonat: Value(betrag),
            beantragtAm: Value(beantragt),
            bescheidVom: Value(bescheid),
            einnahmeId: Value(einnahmeId),
            notiz: Value(notiz),
          ));

  /// Wohngeld für das Jahr 2027, 180 € im Monat.
  Future<int> jahr2027({
    String art = 'wohngeld',
    double? betrag = 180,
    int? einnahmeId,
    DateTime? bescheid,
    String notiz = '',
  }) =>
      bewilligung(
        art: art,
        von: tag(2027, 1, 1),
        bis: tag(2027, 12, 31),
        betrag: betrag,
        einnahmeId: einnahmeId,
        bescheid: bescheid,
        notiz: notiz,
      );

  Future<void> haken(int id, DateTime bis) =>
      db.into(db.erledigteTermine).insert(ErledigteTermineCompanion.insert(
            art: Terminart.weiterantrag.name,
            kennung: Value('$id'),
            anlass: Value(anlassText(bis)),
            erledigtAm: tag(2027, 6, 1),
            bezeichnung: 'Weiterantrag',
            bereich: 'Zuschüsse',
          ));

  Future<List<Bewilligung>> gespeichert() async => (await tester.runAsync(() async => [
        for (final z in await db.select(db.bewilligungen).get()) bewilligungAus(z),
      ]))!;

  /// Die Zeilen der Tabelle, wie sie dastehen – zum Vergleich vorher und nachher.
  Future<List<BewilligungZeile>> rohzeilen() async =>
      (await tester.runAsync(() => db.select(db.bewilligungen).get()))!;

  // ---- Karte ----

  /// Alle Texte der Karte in ihrer Reihenfolge, Beträge mit gewöhnlichem
  /// Leerzeichen; ohne „Bearbeiten …“, das an jeder bekannten Leistung steht.
  List<String> texte() => [
        for (final t in tester.widgetList<Text>(
          find.descendant(of: find.byType(Bewilligungskarte), matching: find.byType(Text)),
        ))
          if (t.data case final data? when data != 'Bearbeiten …')
            data.replaceAll('\u00A0', ' '),
      ];

  /// Die Texte zwischen Kopf und Fußzeile.
  List<String> zeilen() {
    final alle = texte();
    expect(alle.first, titel);
    expect(alle.last, fuss);
    return alle.sublist(alle.indexOf(eintragen) + 1, alle.length - 1);
  }

  Future<void> tippe(Finder ziel) async {
    await tester.ensureVisible(ziel);
    await tester.pumpAndSettle();
    await tester.tap(ziel);
    await tester.pumpAndSettle();
  }

  Future<void> tippeText(String text) => tippe(find.text(text));

  /// Tippt zweimal, bevor ein Bild den ersten Klick zeigt.
  Future<void> tippeDoppelt(Finder ziel) async {
    await tester.ensureVisible(ziel);
    await tester.pumpAndSettle();
    await tester.tap(ziel);
    await tester.tap(ziel, warnIfMissed: false);
    await tester.pumpAndSettle();
  }

  /// Öffnet das Menü an der [nummer]ten Bewilligung und wählt [eintrag].
  Future<void> menue(String eintrag, {int nummer = 0}) async {
    await tippe(find.byTooltip('Weitere Aktionen').at(nummer));
    await tippeText(eintrag);
  }

  Future<void> taste(LogicalKeyboardKey taste) async {
    await tester.sendKeyEvent(taste);
    await tester.pumpAndSettle();
  }
}

const titel = 'Bewilligte Leistungen';
const eintragen = 'Bewilligung eintragen …';
const fuss = 'Maßgeblich sind dein Bescheid und die Behörde. Die App rechnet Bescheide nicht '
    'nach und ändert keine Einnahme.';

/// Ein Repository, dessen Schreiben sich aufhalten und stören lässt.
class Testrepository extends BewilligungenRepository {
  Testrepository(super.db);

  /// Damit scheitern Speichern und Löschen.
  Object? fehler;

  /// Darauf wartet das Speichern.
  Future<void>? tor;
  int speicherungen = 0;
  int loeschungen = 0;

  @override
  Future<int> speichern({
    int? id,
    required Bewilligungsart art,
    DateTime? von,
    DateTime? bis,
    double? betragMonat,
    DateTime? beantragtAm,
    DateTime? bescheidVom,
    int? einnahmeId,
    String notiz = '',
    required DateTime stichtag,
  }) async {
    speicherungen++;
    await tor;
    if (fehler case final f?) throw f;
    return super.speichern(
      id: id,
      art: art,
      von: von,
      bis: bis,
      betragMonat: betragMonat,
      beantragtAm: beantragtAm,
      bescheidVom: bescheidVom,
      einnahmeId: einnahmeId,
      notiz: notiz,
      stichtag: stichtag,
    );
  }

  @override
  Future<void> loeschen(int id) async {
    loeschungen++;
    if (fehler case final f?) throw f;
    return super.loeschen(id);
  }
}
