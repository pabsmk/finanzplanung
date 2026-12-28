// Rahmen für die Tests der Wohnungen: eine Seite mit einer Datenbank im
// Arbeitsspeicher, von der aus sich jeder Dialog öffnen lässt.
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/wohnungen_repository.dart';
import 'package:finanzplanung/domain/nebenkosten/wohnung.dart';
import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/widgets/betragsfeld.dart';
import 'package:finanzplanung/ui/widgets/datum_feld.dart';
import 'package:finanzplanung/ui/zaehler/wohnungen_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// „Heute“ in den Tests der Wohnungen.
final wohnungstag = DateTime.utc(2026, 12, 26);

class Wohnungsrahmen {
  Wohnungsrahmen(this.tester, this.db);

  final WidgetTester tester;
  final AppDatenbank db;
  late BuildContext context;
  late WidgetRef ref;

  WohnungenRepository get repo => WohnungenRepository(db);

  ProviderContainer get container => ProviderScope.containerOf(context);

  Future<List<Wohnung>> alle() async =>
      (await tester.runAsync(() async => [
            for (final z in await db.select(db.objekte).get()) wohnungAus(z),
          ]))!;

  /// Die Wohnung [name], wie die Oberfläche sie gerade kennt.
  Wohnung mit(String name) => container
      .read(wohnungenProvider)
      .requireValue
      .singleWhere((w) => w.name == name);

  /// Was die Einstellung und was der Speicher zur Auswahl sagen.
  String? get vorlaeufig => container.read(wohnungsspeicherProvider);

  /// Bis auch das Lesen aus der Datenbank fertig ist, das selbst kein Bild
  /// anfordert.
  Future<void> warte() async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    await tester.pumpAndSettle();
  }

  Future<void> zeige(Future<Object?> Function(BuildContext, WidgetRef) dialog) async {
    dialog(context, ref);
    await warte();
  }
}

/// Zeigt [kind] auf einer Seite mit den Daten aus [vorbereiten].
Future<Wohnungsrahmen> starteWohnungsrahmen(
  WidgetTester tester, {
  Future<void> Function(AppDatenbank db)? vorbereiten,
  DateTime? heute,
  Size fenster = const Size(1440, 900),
  double schrift = 1,
  Widget kind = const SizedBox(),
  List<Override> ueberschreiben = const [],
}) async {
  tester.view.physicalSize = fenster;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final tag = heute ?? wohnungstag;
  final db = AppDatenbank(NativeDatabase.memory(), uhr: () => tag);
  final rahmen = Wohnungsrahmen(tester, db);
  // Nach einem gescheiterten Test steht die Seite noch; close() wartete auf sie.
  addTearDown(() async {
    if (find.byType(MaterialApp, skipOffstage: false).evaluate().isNotEmpty) {
      await beendeWohnungsrahmen(tester);
    }
    await db.close();
  });
  await tester.runAsync(() async {
    await db.setzeEinstellung(Einstellung.planjahr, '${tag.year}');
    await vorbereiten?.call(db);
  });
  await tester.pumpWidget(ProviderScope(
    // Wie in der App: Nach einem Fehler liest niemand von selbst noch einmal.
    retry: (_, _) => null,
    overrides: [
      datenbankProvider.overrideWithValue(db),
      stichtagProvider.overrideWithValue(tag),
      ...ueberschreiben,
    ],
    child: MaterialApp(
      theme: appThema(),
      debugShowCheckedModeBanner: false,
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(schrift)),
        child: app!,
      ),
      home: Scaffold(
        body: Consumer(builder: (context, ref, _) {
          rahmen
            ..context = context
            ..ref = ref;
          ref.watch(wohnungenProvider);
          return Padding(padding: const EdgeInsets.all(24), child: kind);
        }),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return rahmen;
}

Future<void> beendeWohnungsrahmen(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

/// Ändert die erste Wohnung und liefert ihre id.
Future<int> setzeErste(AppDatenbank db, ObjekteCompanion daten) async {
  final id = (await db.select(db.objekte).get()).first.id;
  await (db.update(db.objekte)..where((o) => o.id.equals(id))).write(daten);
  return id;
}

/// Die Wohnung aus den Entwürfen: gemietet, 78,5 m², zwei Personen.
Future<int> gemietete(AppDatenbank db, {DateTime? einzug, double flaeche = 78.5}) => setzeErste(
      db,
      ObjekteCompanion(
        wohnflaeche: Value(flaeche),
        personen: const Value(2),
        eingezogenAm: Value(einzug ?? DateTime.utc(2026, 9, 15)),
      ),
    );

/// Eine weitere Zeile am Ende der Reihenfolge.
Future<int> weitere(
  AppDatenbank db,
  String name, {
  String wohnform = 'Miete',
  double? flaeche,
  int? personen,
  double? quote,
  double? meaEigen,
  double? meaGesamt,
  bool selbst = true,
  DateTime? einzug,
  DateTime? beendet,
  int position = 2,
}) =>
    db.into(db.objekte).insert(ObjekteCompanion.insert(
          name: name,
          wohnform: Value(wohnform),
          wohnflaeche: Value(flaeche),
          personen: Value(personen),
          quote: Value(quote),
          meaEigen: Value(meaEigen),
          meaGesamt: Value(meaGesamt),
          selbstBewohnt: Value(selbst ? null : false),
          eingezogenAm: Value(einzug),
          beendetAm: Value(beendet),
          position: Value(position),
        ));

/// Das Ferienhaus aus den Entwürfen: Eigentumswohnung zur Hälfte.
Future<int> ferienhaus(AppDatenbank db, {bool selbst = true, double? quote = 0.5}) => weitere(
      db, 'Ferienhaus',
      wohnform: 'Eigentumswohnung', flaeche: 64, personen: 2, quote: quote, //
      meaEigen: 87, meaGesamt: 1000, selbst: selbst,
    );

/// Ein Zähler oder Vorrat von [wohnung].
Future<int> zaehlerVon(AppDatenbank db, int? wohnung, String name, {bool vorrat = false}) =>
    db.into(db.zaehler).insert(ZaehlerCompanion.insert(
          name: name,
          medium: vorrat ? 'Brennholz' : 'Strom',
          istVorrat: Value(vorrat),
          objektId: Value(wohnung),
        ));

/// Lässt jedes Schreiben in die Tabelle der Wohnungen scheitern.
Future<void> stoere(Wohnungsrahmen r, {String bei = 'UPDATE'}) => r.tester.runAsync(
      () => r.db.customStatement(
        'CREATE TRIGGER stoerung BEFORE $bei ON objekte '
        "BEGIN SELECT RAISE(ABORT, 'gestört'); END",
      ),
    );

Future<void> stoereNichtMehr(Wohnungsrahmen r) =>
    r.tester.runAsync(() => r.db.customStatement('DROP TRIGGER stoerung'));

/// Das Eingabefeld mit der Bezeichnung [text], auch in den Bausteinen.
Finder wohnungsfeld(String text) => find.descendant(
      of: find.byWidgetPredicate((w) => switch (w) {
            Betragsfeld(:final bezeichnung) => bezeichnung == text,
            DatumFeld(:final bezeichnung) => bezeichnung == text,
            TextField(:final decoration?) => decoration.labelText == text,
            _ => false,
          }),
      matching: find.byType(EditableText),
    );
