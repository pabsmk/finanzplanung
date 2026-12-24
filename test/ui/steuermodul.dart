import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/steuer/erklaerungskarte.dart';
import 'package:finanzplanung/ui/steuer/steuer_screen.dart';
import 'package:finanzplanung/ui/termine/titelhinweis.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/widgets/tabellenkopf.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'steuerumgebung.dart';

const kleinesFenster = Size(1100, 700);

/// Das Modul Steuer ohne den Rahmen der App, mit einer Datenbank im Speicher und
/// einer Uhr, die sich im Lauf verstellen lässt. Der Platz links entspricht der
/// Seitenleiste, die Breiten stimmen also mit denen in der App überein.
class Steuermodul {
  Steuermodul(this.tester);

  final WidgetTester tester;
  final u = Steuerumgebung();
  late DateTime jetzt;

  AppDatenbank get db => u.db;

  Future<void> starte({
    required DateTime stichtag,
    required Future<void> Function(Steuerumgebung u) daten,
    int jahr = 2026,
    Size fenster = const Size(1440, 900),
    List<Override> dazu = const [],
    bool ruhe = true,
  }) async {
    tester.view.physicalSize = fenster;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      u.container.dispose();
      await tester.pump(const Duration(seconds: 1));
      await db.close();
    });
    await tester.runAsync(() async {
      await u.vorbereiten();
      await u.namen();
      await db.setzeEinstellung(Einstellung.steuerjahr, '$jahr');
      await daten(u);
    });
    _stelle(stichtag);
    u.starte(uhr: () => jetzt, dazu: dazu);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: u.container,
      child: MaterialApp(
        theme: appThema(),
        home: const Scaffold(
          body: Row(children: [SizedBox(width: 264), Expanded(child: SteuerScreen())]),
        ),
      ),
    ));
    if (ruhe) {
      await tester.pumpAndSettle();
    } else {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }
  }

  void _stelle(DateTime tag) => jetzt = DateTime(tag.year, tag.month, tag.day, 8);

  /// Lässt den Tag wechseln, während das Modul offen ist.
  Future<void> neuerTag(DateTime tag) async {
    _stelle(tag);
    u.container.invalidate(stichtagProvider);
    await tester.pumpAndSettle();
  }

  Future<T> lies<T>(Future<T> Function() abfrage) async => (await tester.runAsync(abfrage)) as T;

  // ---- Bedienen ----

  Future<void> tippe(Finder ziel) async {
    await tester.ensureVisible(ziel);
    await tester.pumpAndSettle();
    await tester.tap(ziel);
    await tester.pumpAndSettle();
  }

  Future<void> bereich(String name) => tippe(chip(name));

  Finder chip(String text) => find.widgetWithText(AuswahlChip, text);

  // ---- Nachsehen ----

  Finder inKarte(Finder ziel) =>
      find.descendant(of: find.byType(Erklaerungskarte), matching: ziel);

  /// Alle Texte der Karte von oben nach unten.
  List<String> karte() => [
        for (final t in tester.widgetList<Text>(inKarte(find.byType(Text)))) ?t.data,
      ];

  /// Die Status-Chips der Karte.
  List<(StatusTyp, String)> chips() => [
        for (final c in tester.widgetList<StatusChip>(inKarte(find.byType(StatusChip))))
          (c.typ, c.text),
      ];

  /// Die Hinweisbänder über den Bereichen: Farbe, Text und Knopf.
  List<(StatusTyp, String, String?)> baender() => [
        for (final b in tester.widgetList<Hinweisband>(find.byType(Hinweisband)))
          (b.typ, b.text, b.aktion),
      ];

  KpiKarte kennzahl(int i) => tester.widgetList<KpiKarte>(find.byType(KpiKarte)).elementAt(i);

  /// Kopf und Zeilen der Tabelle mit diesem Titel.
  (List<String>, Map<String, List<String>>) tabelle(String titel) {
    final finder = find.widgetWithText(Datentabelle, titel);
    final t = tester.widget<Datentabelle>(finder);
    final context = tester.element(finder);
    String text(Widget zelle) => switch (zelle) {
          Text(:final data?) => data,
          FittedBox(child: Text(:final data?)) => data,
          Titelhinweis(:final child) => text(child),
          _ => throw StateError('Unerwartete Zelle: $zelle'),
        };
    return (
      [for (final s in t.spalten) s.titel],
      {
        for (var i = 0; i < t.zeilen; i++)
          if (t.zellen(context, i) case [final position, ...final rest])
            text(position): [for (final zelle in rest) text(zelle)],
      },
    );
  }

  String zusammenfassung(String titel) =>
      tester.widget<Tabellenkopf>(find.widgetWithText(Tabellenkopf, titel)).zusammenfassung;

  /// Was unter [bereich] mit „…“ endet, weil der Platz nicht reicht.
  List<String> gekuerzt(Finder bereich) => [
        for (final e in find.descendant(of: bereich, matching: find.byType(RichText)).evaluate())
          if (e.renderObject case final RenderParagraph p when p.didExceedMaxLines)
            p.text.toPlainText(),
      ];
}
