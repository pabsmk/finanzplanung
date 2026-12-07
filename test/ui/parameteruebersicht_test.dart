import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/datenbankstart.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/einstellungen_repository.dart';
import 'package:finanzplanung/data/seed/parameter_seed.dart';
import 'package:finanzplanung/data/seed/parameterlieferungen.dart';
import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:finanzplanung/ui/einstellungen/einstellung_dialoge.dart';
import 'package:finanzplanung/ui/einstellungen/einstellungen_anbieter.dart';
import 'package:finanzplanung/ui/einstellungen/parameteruebersicht_dialog.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

/// Das jüngste gelieferte Jahr und seine Werte – aus dem Code, damit ein
/// Tausch der Werte die Tests nicht bricht.
final _n = neuestesParameterjahr;
final _geliefert = parameterlieferungen.last.jahre[_n]!;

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
}
