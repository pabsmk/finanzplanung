import 'dart:async';

import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/datenbankstart.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/einstellungen_repository.dart';
import 'package:finanzplanung/data/seed/parameter_seed.dart';
import 'package:finanzplanung/data/seed/parameterlieferungen.dart';
import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:finanzplanung/domain/parameter/parameterlieferung.dart';
import 'package:finanzplanung/ui/einstellungen/einstellung_dialoge.dart';
import 'package:finanzplanung/ui/einstellungen/einstellungen_anbieter.dart';
import 'package:finanzplanung/ui/einstellungen/parameteruebersicht_dialog.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

/// Das jüngste gelieferte Jahr und seine Werte – aus dem Code, damit ein
/// Tausch der Werte die Tests nicht bricht. Je Schlüssel gilt der jüngste
/// gelieferte Wert: Eine spätere Lieferung darf nur einzelne Werte bestätigen.
final _n = neuestesParameterjahr;
final _geliefert = {
  for (final l in parameterlieferungen)
    for (final w in l.jahre[_n] ?? const <GelieferterWert>[]) w.schluessel: w,
}.values.toList();

/// Schlüssel, die die Tests selbst gestalten; andere nimmt [_andere].
const _belegt = {'P_GFB', 'P_ANPausch', 'P_KiSt', 'P_KVZusatz'};
final _andere = [
  for (final w in _geliefert)
    if (!_belegt.contains(w.schluessel)) w.schluessel,
];

/// Die echten Lieferungen, nur sind genau [vorlaeufig] vorläufig.
List<Parameterlieferung> _lieferungen(Set<String> vorlaeufig) => [
      parameterlieferungen.first,
      Parameterlieferung(nummer: parameterlieferungen.last.nummer, jahre: {
        _n: [
          for (final w in _geliefert)
            GelieferterWert(
              w.schluessel,
              w.wert,
              w.hinweis,
              vorlaeufig: vorlaeufig.contains(w.schluessel),
            ),
        ],
      }),
    ];

String _bez(String schluessel) => parameterkatalog[schluessel]!.bezeichnung;

Finder _imDialog(Finder f) =>
    find.descendant(of: find.byType(ParameteruebersichtDialog), matching: f);

/// Die Zusammenfassung über der Tabelle, in ihre Teile zerlegt.
List<String> _zusammenfassung(WidgetTester tester) {
  final text = tester
      .widgetList<Text>(_imDialog(find.byType(Text)))
      .map((t) => t.data ?? '')
      .firstWhere((t) => t.endsWith('unverändert') || t.contains(' · '));
  return text.split(' · ');
}

bool _gewaehlt(WidgetTester tester, String anfang) => tester
    .widgetList<AuswahlChip>(find.byType(AuswahlChip))
    .singleWhere((c) => c.text.startsWith(anfang))
    .ausgewaehlt;

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _oeffneUebersicht(WidgetTester tester) async {
  await _tippe(tester, find.text('Einstellungen'));
  await _tippe(tester, find.widgetWithText(AuswahlChip, 'Steuerparameter'));
  await _tippe(tester, find.text('Werte $_n ansehen'));
}

Future<void> _setze(AppDatenbank db, String schluessel, int jahr, double wert) =>
    db.customStatement('UPDATE parameterwerte SET wert = $wert '
        "WHERE schluessel = '$schluessel' AND gueltig_ab_jahr = $jahr");

Future<void> _loesche(AppDatenbank db, String schluessel, int jahr) =>
    db.customStatement('DELETE FROM parameterwerte '
        "WHERE schluessel = '$schluessel' AND gueltig_ab_jahr = $jahr");

Future<String> _gemeldet(WidgetTester tester, AppDatenbank db) async =>
    (await tester.runAsync(() => db.einstellung(Einstellung.parameterLieferungGemeldet)))!;

/// Die Werte der zweiten Lieferung der App – die Lieferung, die zuletzt
/// gemeldet war, bevor eine dritte kam.
final _zweite = parameterlieferungen.singleWhere((l) => l.nummer == 2).jahre[_n]!;

GelieferterWert _ausZweiter(String schluessel) =>
    _zweite.singleWhere((w) => w.schluessel == schluessel);

/// Wie in der zweiten Lieferung, aber nicht mehr vorläufig.
GelieferterWert _fest(String schluessel) {
  final w = _ausZweiter(schluessel);
  return GelieferterWert(schluessel, w.wert, w.hinweis);
}

/// Mit einer anderen Zahl als in der zweiten Lieferung.
GelieferterWert _berichtigt(String schluessel) {
  final w = _ausZweiter(schluessel);
  return GelieferterWert(schluessel, w.wert + 1, w.hinweis);
}

/// Die erste Lieferung der App, eine zweite mit ihren Werten für [_n] –
/// genau [vorlaeufig] vorläufig, ohne die Schlüssel [ohne] – und als dritte
/// [dritte].
List<Parameterlieferung> _mitDritter({
  Set<String> vorlaeufig = const {},
  Set<String> ohne = const {},
  required List<GelieferterWert> dritte,
}) =>
    [
      parameterlieferungen.first,
      Parameterlieferung(nummer: 2, jahre: {
        _n: [
          for (final w in _zweite)
            if (!ohne.contains(w.schluessel))
              GelieferterWert(
                w.schluessel,
                w.wert,
                w.hinweis,
                vorlaeufig: vorlaeufig.contains(w.schluessel),
              ),
        ],
      }),
      Parameterlieferung(nummer: 3, jahre: {_n: dritte}),
    ];

/// Startet die App wie nach einem Update, das die dritte Lieferung gebracht
/// hat, während die zweite schon gemeldet war; ohne [lieferungen] mit denen
/// der App. Die Datenbank hat in jedem Fall die Werte der App: Mit eigenen
/// [lieferungen] sagen deshalb nur die Bänder nach dem Update etwas –
/// Zusammenfassung und Tabelle vergleichen die Werte der App mit diesen
/// Lieferungen und zählen etwa einen berichtigten Wert als eigenen.
Future<AppDatenbank> _nachUpdate(
  WidgetTester tester, {
  List<Parameterlieferung>? lieferungen,
  Future<void> Function(AppDatenbank db)? vorbereiten,
  List<Override> ueberschreiben = const [],
}) =>
    starteApp(
      tester,
      ueberschreiben: [
        if (lieferungen != null) parameterlieferungenProvider.overrideWithValue(lieferungen),
        ...ueberschreiben,
      ],
      vorbereiten: (db) async {
        await db.setzeEinstellung(Einstellung.parameterLieferungGemeldet, '2');
        await vorbereiten?.call(db);
      },
    );

/// Das Repository der App, nur lässt sich die Meldung nicht vermerken
/// ([merkenScheitert]) oder nicht erfragen ([fragenScheitert]), oder die
/// Parameter lassen sich nicht lesen ([lesenScheitert]); mit [meldung]
/// meldet es statt des offenen Jahrs dieses.
class _Stoerrisch extends EinstellungenRepository {
  _Stoerrisch(
    super.db, {
    super.lieferungen,
    this.merkenScheitert = false,
    this.fragenScheitert = false,
    this.lesenScheitert = false,
    this.meldung,
  });

  final bool merkenScheitert;
  final bool fragenScheitert;
  final bool lesenScheitert;
  final ({int jahr, Lieferaenderung aenderung})? meldung;

  @override
  Future<void> merkeParameterlieferungGemeldet(int nummer) => merkenScheitert
      ? Future.error(StateError('database is locked'))
      : super.merkeParameterlieferungGemeldet(nummer);

  @override
  Future<({int jahr, Lieferaenderung aenderung})?> offeneParametermeldung() => fragenScheitert
      ? Future.error(StateError('database is locked'))
      : meldung != null
          ? Future.value(meldung)
          : super.offeneParametermeldung();

  @override
  Stream<List<ParameterwertZeile>> beobachteParameter() => lesenScheitert
      ? Stream.error(StateError('database is locked'))
      : super.beobachteParameter();
}

Override _stoerrisch({
  bool merkenScheitert = false,
  bool fragenScheitert = false,
  bool Function()? lesenScheitert,
  ({int jahr, Lieferaenderung aenderung})? meldung,
}) =>
    einstellungenRepositoryProvider.overrideWith(
      (ref) => _Stoerrisch(
        ref.watch(datenbankProvider),
        lieferungen: ref.watch(parameterlieferungenProvider),
        merkenScheitert: merkenScheitert,
        fragenScheitert: fragenScheitert,
        // Erst beim Aufbau gefragt: Ein Test kann das Lesen so später heilen.
        lesenScheitert: lesenScheitert?.call() ?? false,
        meldung: meldung,
      ),
    );

/// Art und Satz der Bänder im Dialog, von oben nach unten.
List<(StatusTyp, String)> _baender(WidgetTester tester) => [
      for (final b in tester.widgetList<Hinweisband>(_imDialog(find.byType(Hinweisband))))
        (b.typ, b.text),
    ];

final _neueEinleitung = 'Mit dem Update hat die App die Steuer- und Sozialparameter für $_n '
    'auf den neuesten Stand gebracht. Deine eigenen Werte hat sie nicht verändert.';

/// Ein Repository, dessen Parameter sich nicht lesen lassen.
class _Unlesbar extends EinstellungenRepository {
  _Unlesbar(super.db);

  @override
  Stream<List<ParameterwertZeile>> beobachteParameter() =>
      Stream.error(StateError('database is locked'));
}

void main() {
  group('wieder geöffnet', () {
    testWidgets('Titel, Bänder in der Einzahl, Zeilen, Auswahl; Esc schließt', (tester) async {
      final eigen = _andere.first;
      await starteApp(
        tester,
        ueberschreiben: [parameterlieferungenProvider.overrideWithValue(_lieferungen({'P_GFB'}))],
        vorbereiten: (db) async {
          await _setze(db, 'P_KiSt', 2026, 0.08);
          await _loesche(db, 'P_KiSt', _n);
          await _loesche(db, 'P_ANPausch', _n);
          await db.customStatement('UPDATE parameterwerte SET wert = wert + 1 '
              "WHERE schluessel = '$eigen' AND gueltig_ab_jahr = $_n");
        },
      );
      await _oeffneUebersicht(tester);

      expect(_imDialog(find.text('Werte $_n')), findsOneWidget);
      expect(
        find.text('Die Steuer- und Sozialparameter für $_n im Vergleich mit ${_n - 1}. Ein Wert '
            'gilt ab seinem Jahr, bis ein neuerer folgt.'),
        findsOneWidget,
      );
      expect(
        _zusammenfassung(tester),
        containsAll([
          '1 vorläufig',
          '1 eigener Wert',
          '1 eigener Wert gilt weiter',
          '1 ohne Stand $_n',
        ]),
      );
      expect(
        find.text('1 Wert ist vorläufig: Er war bei Erscheinen dieser Version noch nicht '
            'beschlossen. Ein späteres Update ersetzt ihn, solange du ihn nicht änderst.'),
        findsOneWidget,
      );
      expect(find.text('Für Kirchensteuersatz gilt dein eigener Wert weiter.'), findsOneWidget);
      expect(
        find.text('1 Wert hat keinen Stand für $_n – für ihn gilt weiter der Wert von '
            '${_n - 1}.'),
        findsOneWidget,
      );
      expect(find.text('Mit einem Klick auf eine Zeile änderst du den Wert für $_n.'),
          findsOneWidget);

      // Die vier gestalteten Zeilen stehen vorn, mit ihrem Status.
      for (final (bezeichnung, status) in [
        (_bez('P_GFB'), 'vorläufig'),
        (_bez('P_ANPausch'), 'ohne Stand $_n'),
        ('Kirchensteuersatz', 'eigener Wert gilt weiter'),
        (_bez(eigen), 'eigener Wert'),
      ]) {
        final zeile = find
            .ancestor(of: _imDialog(find.text(bezeichnung)), matching: find.byType(InkWell))
            .first;
        expect(find.descendant(of: zeile, matching: find.text(status)), findsOneWidget);
      }
      expect(find.text('mitgeliefert: ${parameterText(0.09, Parametereinheit.prozent)}'),
          findsOneWidget);
      final eigenGeliefert = _geliefert.singleWhere((w) => w.schluessel == eigen).wert;
      expect(
        find.text('mitgeliefert: '
            '${parameterText(eigenGeliefert, parameterkatalog[eigen]!.einheit)}'),
        findsOneWidget,
      );

      expect(_gewaehlt(tester, 'Änderungen'), isTrue);
      expect(find.text('Alle (${parameterkatalog.length})'), findsOneWidget);
      await _tippe(tester, find.text('Alle (${parameterkatalog.length})'));
      expect(_gewaehlt(tester, 'Alle'), isTrue);
      expect(_gewaehlt(tester, 'Änderungen'), isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(ParameteruebersichtDialog), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('Bänder in der Mehrzahl; ein Klick auf eine Zeile ändert den Wert; Enter schließt',
        (tester) async {
      final db = await starteApp(
        tester,
        ueberschreiben: [
          parameterlieferungenProvider.overrideWithValue(_lieferungen({'P_GFB', 'P_ANPausch'})),
        ],
        vorbereiten: (db) async {
          await _setze(db, 'P_KiSt', 2026, 0.08);
          await _setze(db, 'P_KVZusatz', 2026, 0.0123);
          for (final k in ['P_KiSt', 'P_KVZusatz', _andere[0], _andere[1]]) {
            await _loesche(db, k, _n);
          }
        },
      );
      await _oeffneUebersicht(tester);

      expect(
        find.text('2 Werte sind vorläufig: Sie waren bei Erscheinen dieser Version noch nicht '
            'beschlossen. Ein späteres Update ersetzt sie, solange du sie nicht änderst.'),
        findsOneWidget,
      );
      expect(
        find.text('Für Kirchensteuersatz und ${_bez('P_KVZusatz')} gilt dein eigener Wert '
            'weiter. Den Zusatzbeitrag für $_n nennt dir deine Krankenkasse.'),
        findsOneWidget,
      );
      expect(
        find.text('2 Werte haben keinen Stand für $_n – für sie gilt weiter der Wert von '
            '${_n - 1}.'),
        findsOneWidget,
      );
      expect(_zusammenfassung(tester),
          containsAll(['2 vorläufig', '2 eigene Werte gelten weiter', '2 ohne Stand $_n']));

      // Der Parameterdialog kommt mit dem Jahr der Übersicht.
      await _tippe(tester, _imDialog(find.text(_bez('P_GFB'))));
      expect(find.byType(ParameterDialog), findsOneWidget);
      expect(
        tester.widget<TextFormField>(find.widgetWithText(TextFormField, 'Gültig ab Jahr'))
            .controller!
            .text,
        '$_n',
      );
      await tester.enterText(find.widgetWithText(TextFormField, 'Wert'), '99.999');
      await _tippe(tester, find.text('Speichern'));

      // Die Übersicht steht mit dem neuen Wert wieder da.
      expect(find.byType(ParameterDialog), findsNothing);
      expect(_zusammenfassung(tester), containsAll(['1 vorläufig', '1 eigener Wert']));
      expect(find.textContaining('1 Wert ist vorläufig'), findsOneWidget);
      final gfb = (await tester.runAsync(() => db.parametersatz(_n)))!.wert('P_GFB');
      expect(gfb, 99999);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(ParameteruebersichtDialog), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('ohne Änderung: „Alle“ vorgewählt, unter „Änderungen“ der Leertext',
        (tester) async {
      final gleich = [
        parameterlieferungen.first,
        Parameterlieferung(nummer: parameterlieferungen.last.nummer, jahre: {
          _n: [
            for (final p in steuerparameter2026) GelieferterWert(p.schluessel, p.wert, p.hinweis),
          ],
        }),
      ];
      await starteApp(
        tester,
        ueberschreiben: [parameterlieferungenProvider.overrideWithValue(gleich)],
        vorbereiten: (db) => db.customStatement(
          'UPDATE parameterwerte SET wert = (SELECT p.wert FROM parameterwerte p '
          'WHERE p.schluessel = parameterwerte.schluessel AND p.gueltig_ab_jahr = 2026) '
          'WHERE gueltig_ab_jahr = $_n',
        ),
      );
      await _oeffneUebersicht(tester);

      expect(_zusammenfassung(tester), ['${steuerparameter2026.length} unverändert']);
      expect(find.byType(Hinweisband), findsNothing);
      expect(_gewaehlt(tester, 'Alle'), isTrue);
      await _tippe(tester, find.text('Änderungen (0)'));
      expect(find.text('Gegenüber ${_n - 1} hat sich nichts geändert.'), findsOneWidget);
      await beendeApp(tester);
    });
  });

  group('Startmeldung', () {
    testWidgets('erscheint nach einer Lieferung; gemeldet erst nach dem Schließen; ein neuer '
        'Start zeigt sie nicht mehr, eine zurückgeholte ältere Sicherung wieder', (tester) async {
      final db = await starteApp(
        tester,
        vorbereiten: (db) => db.setzeEinstellung(Einstellung.parameterLieferungGemeldet, '1'),
      );
      final nummer = '${parameterlieferungen.last.nummer}';

      expect(find.text('Werte $_n eingetragen'), findsOneWidget);
      expect(find.textContaining('Mit dem Update hat die App die Steuer- und Sozialparameter '
          'für $_n eingetragen.'), findsOneWidget);
      expect(find.textContaining('Die Übersicht findest du später unter '
          '„Einstellungen › Steuerparameter“.'), findsOneWidget);

      // Ein Klick daneben schließt sie nicht.
      await tester.tapAt(const Offset(8, 8));
      await tester.pumpAndSettle();
      expect(find.byType(ParameteruebersichtDialog), findsOneWidget);
      expect(await _gemeldet(tester, db), '1');

      await _tippe(tester, _imDialog(find.widgetWithText(FilledButton, 'OK')));
      expect(find.byType(ParameteruebersichtDialog), findsNothing);
      expect(await _gemeldet(tester, db), nummer);

      final container = ProviderScope.containerOf(tester.element(find.byType(AppShell)));
      container.invalidate(datenbankstartProvider);
      await tester.pumpAndSettle();
      expect(find.byType(ParameteruebersichtDialog), findsNothing);

      // Wie nach dem Zurückholen einer Sicherung von vor der Meldung.
      await tester.runAsync(() => db.setzeEinstellung(Einstellung.parameterLieferungGemeldet, '1'));
      container.invalidate(datenbankstartProvider);
      await tester.pumpAndSettle();
      expect(find.text('Werte $_n eingetragen'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(ParameteruebersichtDialog), findsNothing);
      expect(await _gemeldet(tester, db), nummer);
      await beendeApp(tester);
    });

    testWidgets('eine neue Datenbank zeigt keine Übersicht', (tester) async {
      final db = await starteApp(tester);
      expect(find.byType(ParameteruebersichtDialog), findsNothing);
      expect(await _gemeldet(tester, db), '${parameterlieferungen.last.nummer}');
      await beendeApp(tester);
    });

    testWidgets('mit abgeschaltetem Schalter keine Übersicht, die Marke bleibt', (tester) async {
      final db = await starteApp(
        tester,
        ueberschreiben: [parameterlieferungBeimStartProvider.overrideWithValue(false)],
        vorbereiten: (db) => db.setzeEinstellung(Einstellung.parameterLieferungGemeldet, '1'),
      );
      expect(find.byType(ParameteruebersichtDialog), findsNothing);
      expect(await _gemeldet(tester, db), '1');
      await beendeApp(tester);
    });
  });

  group('Startmeldung nach einem Update, das schon gemeldete Werte ändert', () {
    const fest9 = '9 Werte stehen jetzt fest und gelten nicht mehr als vorläufig. An den '
        'Zahlen ändert das nichts.';

    testWidgets('mit den Lieferungen der App: aktualisiert, neun Werte stehen fest; von Hand '
        'geöffnet wieder wie bisher', (tester) async {
      final db = await _nachUpdate(tester);

      expect(_imDialog(find.text('Werte $_n aktualisiert')), findsOneWidget);
      expect(find.text('Werte $_n eingetragen'), findsNothing);
      expect(find.text(_neueEinleitung), findsOneWidget);
      expect(_baender(tester), [
        (StatusTyp.positiv, fest9),
        (
          StatusTyp.warnung,
          '18 Werte sind vorläufig: Sie waren bei Erscheinen dieser Version noch nicht '
              'beschlossen. Ein späteres Update ersetzt sie, solange du sie nicht änderst.',
        ),
      ]);

      // Zusammenfassung und Auswahl rechnet die Übersicht selbst – über alle
      // Lieferungen, mit den Werten der Datenbank.
      final zeilen = (await tester.runAsync(() => db.select(db.parameterwerte).get()))!;
      final u = berechneJahresuebersicht(
        jahr: _n,
        bestand: [
          for (final z in zeilen)
            (schluessel: z.schluessel, jahr: z.gueltigAbJahr, wert: z.wert, hinweis: z.hinweis),
        ],
        lieferungen: parameterlieferungen,
      );
      expect(
        [
          u.anzahl(Vergleichsstatus.geaendert),
          u.anzahl(Vergleichsstatus.vorlaeufig),
          u.anzahl(Vergleichsstatus.unveraendert),
          u.aenderungen.length,
          u.zeilen.length,
        ],
        [3, 18, 46, 21, 67],
      );
      expect(_zusammenfassung(tester), ['3 geändert', '18 vorläufig', '46 unverändert']);
      expect(find.text('Änderungen (21)'), findsOneWidget);
      expect(find.text('Alle (67)'), findsOneWidget);
      expect(_gewaehlt(tester, 'Änderungen'), isTrue);
      expect(
        find.text('Mit einem Klick auf eine Zeile änderst du den Wert für $_n. Die Übersicht '
            'findest du später unter „Einstellungen › Steuerparameter“.'),
        findsOneWidget,
      );

      // Ein Klick daneben schließt sie nicht; gemeldet erst nach „OK“.
      await tester.tapAt(const Offset(8, 8));
      await tester.pumpAndSettle();
      expect(find.byType(ParameteruebersichtDialog), findsOneWidget);
      expect(await _gemeldet(tester, db), '2');
      await _tippe(tester, _imDialog(find.widgetWithText(FilledButton, 'OK')));
      expect(find.byType(ParameteruebersichtDialog), findsNothing);
      expect(await _gemeldet(tester, db), '3');

      await _oeffneUebersicht(tester);
      expect(_imDialog(find.text('Werte $_n')), findsOneWidget);
      expect(_imDialog(find.textContaining('aktualisiert')), findsNothing);
      expect(find.text(_neueEinleitung), findsNothing);
      expect(
        find.text('Die Steuer- und Sozialparameter für $_n im Vergleich mit ${_n - 1}. Ein Wert '
            'gilt ab seinem Jahr, bis ein neuerer folgt.'),
        findsOneWidget,
      );
      expect(find.text(fest9), findsNothing);
      expect(_baender(tester).map((b) => b.$1), [StatusTyp.warnung]);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await beendeApp(tester);
    });

    testWidgets('ein Wert steht fest: Einzahl mit Namen', (tester) async {
      await _nachUpdate(
        tester,
        lieferungen: _mitDritter(vorlaeufig: {'P_AVHoechst'}, dritte: [_fest('P_AVHoechst')]),
      );
      expect(_imDialog(find.text('Werte $_n aktualisiert')), findsOneWidget);
      expect(find.text(_neueEinleitung), findsOneWidget);
      expect(_baender(tester).first, (
        StatusTyp.positiv,
        '1 Wert steht jetzt fest und gilt nicht mehr als vorläufig: Höchstbetrag '
            'Altersvorsorge je Person. An der Zahl ändert das nichts.',
      ));
      await beendeApp(tester);
    });

    testWidgets('vier Werte stehen fest: Namen nach Bezeichnung, nicht nach Schlüssel',
        (tester) async {
      const vier = {'P_AVHoechst', 'P_FBAlleinerz', 'P_WoGFaktor', 'P_WoGHeizMehr'};
      await _nachUpdate(
        tester,
        lieferungen: _mitDritter(vorlaeufig: vier, dritte: [for (final k in vier) _fest(k)]),
      );
      expect(_baender(tester).first, (
        StatusTyp.positiv,
        '4 Werte stehen jetzt fest und gelten nicht mehr als vorläufig: Höchstbetrag '
            'Altersvorsorge je Person, Wohngeld: Formelfaktor, Wohngeld: Freibetrag '
            'Alleinerziehende und Wohngeld: Heizkosten je weitere Person. An den Zahlen ändert '
            'das nichts.',
      ));
      await beendeApp(tester);
    });

    // Groß- und Kleinschreibung zählen beim Sortieren nicht: „Kindergeld“ vor „KV“.
    const sechs = {
      'P_KV',
      'P_KiG',
      'P_WoGFaktor',
      'P_FBAlleinerz',
      'P_AVHoechst',
      'P_Abgelt',
    };

    testWidgets('sechs Werte stehen fest: noch mit Namen', (tester) async {
      await _nachUpdate(
        tester,
        lieferungen: _mitDritter(vorlaeufig: sechs, dritte: [for (final k in sechs) _fest(k)]),
      );
      expect(_baender(tester).first, (
        StatusTyp.positiv,
        '6 Werte stehen jetzt fest und gelten nicht mehr als vorläufig: Abgeltungsteuersatz, '
            'Höchstbetrag Altersvorsorge je Person, Kindergeld je Kind/Monat, KV allgemeiner '
            'Beitragssatz, Wohngeld: Formelfaktor und Wohngeld: Freibetrag Alleinerziehende. An '
            'den Zahlen ändert das nichts.',
      ));
      await beendeApp(tester);
    });

    testWidgets('sieben Werte stehen fest: ohne Namen', (tester) async {
      final sieben = {...sechs, 'P_WoGMin'};
      await _nachUpdate(
        tester,
        lieferungen: _mitDritter(vorlaeufig: sieben, dritte: [for (final k in sieben) _fest(k)]),
      );
      expect(_baender(tester).first, (
        StatusTyp.positiv,
        '7 Werte stehen jetzt fest und gelten nicht mehr als vorläufig. An den Zahlen ändert '
            'das nichts.',
      ));
      await beendeApp(tester);
    });

    for (final (schluessel, satz) in [
      ({'P_GFB'}, '1 Wert hat das Update berichtigt: Grundfreibetrag.'),
      (
        {'P_KiG', 'P_GFB', 'P_ANPausch'},
        '3 Werte hat das Update berichtigt: Arbeitnehmer-Pauschbetrag, Grundfreibetrag und '
            'Kindergeld je Kind/Monat.',
      ),
      (
        {'P_KiG', 'P_GFB', 'P_ANPausch', 'P_Km', 'P_HOTag', 'P_SAPausch', 'P_SoliSatz'},
        '7 Werte hat das Update berichtigt.',
      ),
    ]) {
      testWidgets('${schluessel.length} berichtigt', (tester) async {
        await _nachUpdate(
          tester,
          lieferungen: _mitDritter(dritte: [for (final k in schluessel) _berichtigt(k)]),
        );
        expect(_imDialog(find.text('Werte $_n aktualisiert')), findsOneWidget);
        expect(_baender(tester).first, (StatusTyp.info, satz));
        await beendeApp(tester);
      });
    }

    for (final (schluessel, satz) in [
      ({'P_KBMax'}, '1 Wert ist neu dazugekommen: Kinderbetreuung max. je Kind.'),
      (
        {'P_KBMax', 'P_KBQuote'},
        '2 Werte sind neu dazugekommen: Kinderbetreuung absetzbar (Quote) und Kinderbetreuung '
            'max. je Kind.',
      ),
    ]) {
      testWidgets('${schluessel.length} neu', (tester) async {
        await _nachUpdate(
          tester,
          lieferungen: _mitDritter(
            ohne: schluessel,
            dritte: [for (final k in schluessel) _fest(k)],
          ),
        );
        expect(_imDialog(find.text('Werte $_n aktualisiert')), findsOneWidget);
        expect(_baender(tester).first, (StatusTyp.info, satz));
        await beendeApp(tester);
      });
    }

    testWidgets('berichtigt, neu und steht fest zugleich: in dieser Reihenfolge vor den übrigen '
        'Bändern', (tester) async {
      await _nachUpdate(
        tester,
        lieferungen: _mitDritter(
          vorlaeufig: {'P_AVHoechst', 'P_WoGFaktor', 'P_KiG'},
          ohne: {'P_KBMax'},
          dritte: [
            _fest('P_AVHoechst'),
            _berichtigt('P_GFB'),
            _fest('P_KBMax'),
            _fest('P_WoGFaktor'),
          ],
        ),
      );
      expect(_baender(tester), [
        (StatusTyp.info, '1 Wert hat das Update berichtigt: Grundfreibetrag.'),
        (StatusTyp.info, '1 Wert ist neu dazugekommen: Kinderbetreuung max. je Kind.'),
        (
          StatusTyp.positiv,
          '2 Werte stehen jetzt fest und gelten nicht mehr als vorläufig: Höchstbetrag '
              'Altersvorsorge je Person und Wohngeld: Formelfaktor. An den Zahlen ändert das '
              'nichts.',
        ),
        (
          StatusTyp.warnung,
          '1 Wert ist vorläufig: Er war bei Erscheinen dieser Version noch nicht beschlossen. '
              'Ein späteres Update ersetzt ihn, solange du ihn nicht änderst.',
        ),
      ]);
      await beendeApp(tester);
    });

    testWidgets('nichts zu melden: kein Dialog, aber gemeldet', (tester) async {
      // Die dritte Lieferung ändert nur den Hinweis; der Wert bleibt vorläufig.
      final w = _ausZweiter('P_AVHoechst');
      final db = await _nachUpdate(
        tester,
        lieferungen: _mitDritter(
          vorlaeufig: {'P_AVHoechst'},
          dritte: [GelieferterWert('P_AVHoechst', w.wert, 'anderer Hinweis', vorlaeufig: true)],
        ),
      );
      expect(find.byType(ParameteruebersichtDialog), findsNothing);
      expect(await _gemeldet(tester, db), '3');
      await beendeApp(tester);
    });

    testWidgets('nichts zu melden, und das Vermerken scheitert: kein Dialog, kein Fehler, die '
        'Marke bleibt', (tester) async {
      final w = _ausZweiter('P_AVHoechst');
      final db = await _nachUpdate(
        tester,
        lieferungen: _mitDritter(
          vorlaeufig: {'P_AVHoechst'},
          dritte: [GelieferterWert('P_AVHoechst', w.wert, 'anderer Hinweis', vorlaeufig: true)],
        ),
        ueberschreiben: [_stoerrisch(merkenScheitert: true)],
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(ParameteruebersichtDialog), findsNothing);
      expect(await _gemeldet(tester, db), '2');
      await beendeApp(tester);
    });

    testWidgets('lässt sich nicht erfragen, was zu melden ist: kein Dialog, die Marke bleibt',
        (tester) async {
      final db = await _nachUpdate(tester, ueberschreiben: [_stoerrisch(fragenScheitert: true)]);
      expect(tester.takeException(), isNull);
      expect(find.byType(ParameteruebersichtDialog), findsNothing);
      expect(await _gemeldet(tester, db), '2');
      await beendeApp(tester);
    });

    testWidgets('einen Wert ohne Stand in der Datenbank nennt das Band mit der Bezeichnung aus '
        'dem Katalog', (tester) async {
      await _nachUpdate(
        tester,
        lieferungen: _mitDritter(vorlaeufig: {'P_AVHoechst'}, dritte: [_fest('P_AVHoechst')]),
        // Wie vom Nutzer gelöscht: Die Übersicht hat für ihn keine Zeile.
        vorbereiten: (db) =>
            db.customStatement("DELETE FROM parameterwerte WHERE schluessel = 'P_AVHoechst'"),
      );
      expect(_imDialog(find.text('Werte $_n aktualisiert')), findsOneWidget);
      await _tippe(tester, _imDialog(find.textContaining('Alle (')));
      expect(_imDialog(find.text(_bez('P_AVHoechst'))), findsNothing);
      expect(_baender(tester).first, (
        StatusTyp.positiv,
        '1 Wert steht jetzt fest und gilt nicht mehr als vorläufig: Höchstbetrag '
            'Altersvorsorge je Person. An der Zahl ändert das nichts.',
      ));
      await beendeApp(tester);
    });

    testWidgets('ein Band mit sechs langen Namen: in keiner Fensterhöhe läuft etwas über, die '
        'Tabelle behält Kopf und drei Zeilen', (tester) async {
      // Die längsten Bezeichnungen: Das Band braucht vier Zeilen.
      const lang = {
        'P_WoGBewirt',
        'P_Aktivrente',
        'P_SonstVors',
        'P_WoPMax',
        'P_WoGKlimaMehr',
        'P_HHQuote',
      };
      await _nachUpdate(
        tester,
        lieferungen: _mitDritter(
          vorlaeufig: {'P_GFB', 'P_KiG'},
          dritte: [for (final k in lang) _berichtigt(k)],
        ),
      );
      expect(_baender(tester).map((b) => b.$1), [StatusTyp.info, StatusTyp.warnung]);
      expect(_baender(tester).first.$2, startsWith('6 Werte hat das Update berichtigt: '));
      // Von der Höhe des Entwurfs abwärts – auch dort, wo der Dialog gerade
      // noch nicht als Ganzes rollt.
      for (var hoehe = 1100.0; hoehe >= 700; hoehe -= 10) {
        tester.view.physicalSize = Size(1440, hoehe);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'bei $hoehe');
        expect(tester.getSize(_imDialog(find.byType(Datentabelle))).height,
            greaterThanOrEqualTo(44 + 3 * 56),
            reason: 'bei $hoehe');
      }
      await beendeApp(tester);
    });

    testWidgets('mit langen Bändern läuft nichts über – bei 1440 × 900 und im Fenster 1100 × 700',
        (tester) async {
      await _nachUpdate(
        tester,
        lieferungen: _mitDritter(
          // Einer bleibt vorläufig, damit auch das Warnband dasteht.
          vorlaeufig: {...sechs, 'P_GFB', 'P_WoGMin'},
          ohne: {'P_KBMax', 'P_KBQuote'},
          dritte: [
            for (final k in sechs) _fest(k),
            for (final k in ['P_ANPausch', 'P_GFB', 'P_HOTag']) _berichtigt(k),
            _fest('P_KBMax'),
            _fest('P_KBQuote'),
          ],
        ),
      );
      tester.view.physicalSize = const Size(1440, 900);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // Die Tabelle behält mindestens Kopf und drei Zeilen.
      expect(tester.getSize(_imDialog(find.byType(Datentabelle))).height,
          greaterThanOrEqualTo(44 + 3 * 56));
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_baender(tester).map((b) => b.$1),
          [StatusTyp.info, StatusTyp.info, StatusTyp.positiv, StatusTyp.warnung]);
      final dialog = tester.getRect(find.byType(Dialog));
      expect(
        [dialog.left >= 0, dialog.top >= 0, dialog.right <= 1100, dialog.bottom <= 700],
        everyElement(isTrue),
      );
      // „OK“ bleibt erreichbar; das lange Band ist ganz zu lesen, wenn man rollt.
      final ok = _imDialog(find.widgetWithText(FilledButton, 'OK'));
      expect(dialog.contains(tester.getCenter(ok)), isTrue);
      final band = _imDialog(find.textContaining('6 Werte stehen jetzt fest'));
      await tester.ensureVisible(band);
      await tester.pumpAndSettle();
      final satz = tester.getRect(band);
      expect(satz.left >= dialog.left && satz.right <= dialog.right, isTrue);
      expect(tester.takeException(), isNull);
      await _tippe(tester, ok);
      expect(find.byType(ParameteruebersichtDialog), findsNothing);
      await beendeApp(tester);
    });
  });

  group('Startmeldung, wenn sich die Übersicht nicht zeigen lässt', () {
    const nichtGeladen = 'Die Parameter ließen sich nicht laden.';
    final vorlaeufig18 = (
      StatusTyp.warnung,
      '18 Werte sind vorläufig: Sie waren bei Erscheinen dieser Version noch nicht '
          'beschlossen. Ein späteres Update ersetzt sie, solange du sie nicht änderst.',
    );

    testWidgets('nur der Fehler zu sehen: nach „OK“ bleibt die Marke; der nächste Start mit '
        'ladbarer Übersicht meldet noch einmal und vermerkt dann', (tester) async {
      var scheitert = true;
      final db = await _nachUpdate(
        tester,
        ueberschreiben: [_stoerrisch(lesenScheitert: () => scheitert)],
      );

      expect(_imDialog(find.text('Werte $_n aktualisiert')), findsOneWidget);
      expect(_baender(tester), [(StatusTyp.warnung, nichtGeladen)]);
      expect(_imDialog(find.byType(Datentabelle)), findsNothing);
      await _tippe(tester, _imDialog(find.widgetWithText(FilledButton, 'OK')));
      expect(tester.takeException(), isNull);
      expect(find.byType(ParameteruebersichtDialog), findsNothing);
      expect(await _gemeldet(tester, db), '2');

      // Wie beim nächsten Start: Die Parameter lassen sich wieder lesen.
      scheitert = false;
      final container = ProviderScope.containerOf(tester.element(find.byType(AppShell)));
      container.invalidate(einstellungenRepositoryProvider);
      container.invalidate(datenbankstartProvider);
      await tester.pumpAndSettle();

      expect(_imDialog(find.text('Werte $_n aktualisiert')), findsOneWidget);
      expect(_baender(tester), [
        (
          StatusTyp.positiv,
          '9 Werte stehen jetzt fest und gelten nicht mehr als vorläufig. An den Zahlen ändert '
              'das nichts.',
        ),
        vorlaeufig18,
      ]);
      expect(_imDialog(find.byType(Datentabelle)), findsOneWidget);
      expect(await _gemeldet(tester, db), '2');
      await _tippe(tester, _imDialog(find.widgetWithText(FilledButton, 'OK')));
      expect(find.byType(ParameteruebersichtDialog), findsNothing);
      expect(await _gemeldet(tester, db), '3');

      // Danach meldet ein Start nichts mehr.
      container.invalidate(datenbankstartProvider);
      await tester.pumpAndSettle();
      expect(find.byType(ParameteruebersichtDialog), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('beim ersten Eintragen des Jahres ebenso: nur der Fehler zu sehen, die Marke '
        'bleibt; Esc schließt wie „OK“', (tester) async {
      final db = await starteApp(
        tester,
        ueberschreiben: [_stoerrisch(lesenScheitert: () => true)],
        vorbereiten: (db) => db.setzeEinstellung(Einstellung.parameterLieferungGemeldet, '1'),
      );
      expect(_imDialog(find.text('Werte $_n eingetragen')), findsOneWidget);
      expect(_baender(tester), [(StatusTyp.warnung, nichtGeladen)]);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(ParameteruebersichtDialog), findsNothing);
      expect(await _gemeldet(tester, db), '1');
      await beendeApp(tester);
    });

    testWidgets('öffnet sich für das gemeldete Jahr keine Übersicht: kein Dialog, gemeldet wie '
        'bisher', (tester) async {
      // Für das Jahr danach bringt die App keine Werte mit.
      final db = await _nachUpdate(
        tester,
        ueberschreiben: [
          _stoerrisch(
            meldung: (
              jahr: _n + 1,
              aenderung: const Lieferaenderung(
                erstmals: true,
                bestaetigt: [],
                berichtigt: [],
                neu: [],
              ),
            ),
          ),
        ],
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(ParameteruebersichtDialog), findsNothing);
      expect(await _gemeldet(tester, db), '${parameterlieferungen.last.nummer}');
      await beendeApp(tester);
    });

    testWidgets('von Hand geöffnet vermerkt die Übersicht nichts', (tester) async {
      final db = await _nachUpdate(
        tester,
        ueberschreiben: [parameterlieferungBeimStartProvider.overrideWithValue(false)],
      );
      expect(find.byType(ParameteruebersichtDialog), findsNothing);
      await _oeffneUebersicht(tester);
      expect(_imDialog(find.text('Werte $_n')), findsOneWidget);
      expect(_imDialog(find.byType(Datentabelle)), findsOneWidget);
      await _tippe(tester, _imDialog(find.widgetWithText(FilledButton, 'OK')));
      expect(find.byType(ParameteruebersichtDialog), findsNothing);
      expect(await _gemeldet(tester, db), '2');
      await beendeApp(tester);
    });
  });

  testWidgets('lassen sich die Parameter nicht lesen, sagt es ein Band; ohne Lieferung für das '
      'Jahr öffnet sich nichts', (tester) async {
    final db = AppDatenbank(NativeDatabase.memory());
    addTearDown(() => tester.runAsync(db.close));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        datenbankProvider.overrideWithValue(db),
        einstellungenRepositoryProvider.overrideWith((ref) => _Unlesbar(db)),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                TextButton(
                  onPressed: () => zeigeParameteruebersicht(context, _n),
                  child: const Text('Jahr mit Lieferung'),
                ),
                TextButton(
                  onPressed: () => zeigeParameteruebersicht(context, _n + 1),
                  child: const Text('Jahr ohne Lieferung'),
                ),
              ],
            ),
          ),
        ),
      ),
    ));

    await _tippe(tester, find.text('Jahr ohne Lieferung'));
    expect(find.byType(ParameteruebersichtDialog), findsNothing);

    await _tippe(tester, find.text('Jahr mit Lieferung'));
    expect(find.text('Die Parameter ließen sich nicht laden.'), findsOneWidget);
    expect(find.text('Meldung: Bad state: database is locked'), findsOneWidget);
    await _tippe(tester, find.text('OK'));
    expect(find.byType(ParameteruebersichtDialog), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('die Übersicht sagt beim Schließen, ob sie mit Daten zu sehen war', (tester) async {
    final db = AppDatenbank(NativeDatabase.memory());
    addTearDown(() => tester.runAsync(db.close));
    // Nie geschlossen: Ohne Zuhörer hält Riverpod das Abonnement an, und
    // close() wartete dann ewig.
    var parameter = StreamController<List<ParameterwertZeile>>();
    final ergebnisse = <bool?>[];
    await tester.pumpWidget(ProviderScope(
      overrides: [
        datenbankProvider.overrideWithValue(db),
        einstellungenRepositoryProvider.overrideWith((ref) => _Gesteuert(db, parameter.stream)),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                TextButton(
                  onPressed: () async =>
                      ergebnisse.add(await zeigeParameteruebersicht(context, _n)),
                  child: const Text('Jahr mit Lieferung'),
                ),
                TextButton(
                  onPressed: () async =>
                      ergebnisse.add(await zeigeParameteruebersicht(context, _n + 1)),
                  child: const Text('Jahr ohne Lieferung'),
                ),
              ],
            ),
          ),
        ),
      ),
    ));
    final container = ProviderScope.containerOf(tester.element(find.byType(Scaffold)));
    // Solange die Übersicht lädt, dreht sich der Kreis – kein pumpAndSettle.
    Future<void> warte() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<void> ok() async {
      await tester.tap(_imDialog(find.widgetWithText(FilledButton, 'OK')));
      await warte();
      expect(find.byType(ParameteruebersichtDialog), findsNothing);
    }

    // Kein Dialog: kein Ergebnis.
    await tester.tap(find.text('Jahr ohne Lieferung'));
    await warte();
    expect(find.byType(ParameteruebersichtDialog), findsNothing);
    expect(ergebnisse, [null]);

    // Lädt bis zum Schließen.
    await tester.tap(find.text('Jahr mit Lieferung'));
    await warte();
    expect(_imDialog(find.byType(CircularProgressIndicator)), findsOneWidget);
    await ok();
    expect(ergebnisse, [null, false]);

    // Scheitert bis zum Schließen.
    parameter.addError(StateError('database is locked'));
    await tester.tap(find.text('Jahr mit Lieferung'));
    await warte();
    expect(find.text('Die Parameter ließen sich nicht laden.'), findsOneWidget);
    await ok();
    expect(ergebnisse, [null, false, false]);

    // Erst mit Daten zu sehen, dann scheitert das Lesen: gezeigt ist gezeigt.
    parameter = StreamController<List<ParameterwertZeile>>();
    container.invalidate(einstellungenRepositoryProvider);
    await tester.tap(find.text('Jahr mit Lieferung'));
    await warte();
    parameter.add(const []);
    await warte();
    expect(_imDialog(find.byType(Datentabelle)), findsOneWidget);
    parameter.addError(StateError('database is locked'));
    await warte();
    expect(find.text('Die Parameter ließen sich nicht laden.'), findsOneWidget);
    expect(_imDialog(find.byType(Datentabelle)), findsNothing);
    await ok();
    expect(ergebnisse, [null, false, false, true]);

    // Mit Daten zu sehen, aber von außen ohne Wert geschlossen: Ob der Nutzer
    // etwas gesehen hat, ist dann nicht sicher.
    parameter = StreamController<List<ParameterwertZeile>>();
    container.invalidate(einstellungenRepositoryProvider);
    await tester.tap(find.text('Jahr mit Lieferung'));
    await warte();
    parameter.add(const []);
    await warte();
    expect(_imDialog(find.byType(Datentabelle)), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator).last).pop();
    await warte();
    expect(find.byType(ParameteruebersichtDialog), findsNothing);
    expect(ergebnisse, [null, false, false, true, false]);

    await tester.pumpWidget(const SizedBox());
  });
}

/// Ein Repository, dessen Parameter aus [parameter] kommen.
class _Gesteuert extends EinstellungenRepository {
  _Gesteuert(super.db, this.parameter);

  final Stream<List<ParameterwertZeile>> parameter;

  @override
  Stream<List<ParameterwertZeile>> beobachteParameter() => parameter;
}
