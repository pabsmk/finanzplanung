// Einmalige Posten im Jahresplan: die Liste mit Status, Ist und Abweichung,
// das Abhaken im kleinen Dialog, das Zurücknehmen und der große Dialog mit
// „Bezahlt am“ und „Tatsächlicher Betrag“. Jeder Fall setzt den Tag „offen ab“
// und die Uhr ausdrücklich – kein Ergebnis hängt vom Tag ab, an dem er läuft.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/abrechnungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/jahresplan/jahresplan_anbieter.dart';
import 'package:finanzplanung/ui/jahresplan/jahresplan_screen.dart';
import 'package:finanzplanung/ui/jahresplan/posten_bezahlt_dialog.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

DateTime _tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

/// Uhr am 03.03.2027 um 9 Uhr; Planjahr 2027.
DateTime _maerz() => DateTime(2027, 3, 3, 9);

/// Ein Betrag, wie die Liste ihn zeigt: vor „€“ ein geschütztes Leerzeichen.
String _e(String betrag) => '$betrag\u00A0€';

Future<int> _posten(
  AppDatenbank db,
  String name,
  DateTime? faelligAm,
  double betrag, {
  String quelle = '',
  bool beruecksichtigen = true,
  DateTime? bezahltAm,
  double? istBetrag,
}) =>
    db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
          name: name,
          faelligAm: Value(faelligAm),
          betrag: betrag,
          quelle: Value(quelle),
          beruecksichtigen: Value(beruecksichtigen),
          bezahltAm: Value(bezahltAm),
          istBetrag: Value(istBetrag),
        ));

Future<void> _offenAb(AppDatenbank db, String tag) =>
    db.setzeEinstellung(Einstellung.einmaligOffenAb, tag);

/// Ohne Posten, nur mit dem Tag „offen ab“ 20.12.2026.
Future<void> _nurOffenAb(AppDatenbank db) => _offenAb(db, '2026-12-20');

/// Je ein Posten in jedem Zustand am 03.03.2027, mit „offen ab“ 20.12.2026.
Future<void> _alleZustaende(AppDatenbank db) async {
  await _offenAb(db, '2026-12-20');
  // Vor dem Tag „offen ab“ fällig: vergangen.
  await _posten(db, 'Nebenkostenabrechnung', _tag(2026, 11, 14), -242.25,
      quelle: 'Blatt Nebenkosten (Zahlung ca. 30 Tage nach Zugang)');
  // Nach dem Tag „offen ab“, aber im Vorjahr fällig: überfällig und früher.
  await _posten(db, 'Schornsteinfeger', _tag(2026, 12, 28), -96);
  await _posten(db, 'Müllgebühren', _tag(2027, 1, 5), -80,
      bezahltAm: _tag(2027, 1, 5), istBetrag: -80);
  await _posten(db, 'Rundfunkbeitrag Nachzahlung', _tag(2027, 1, 15), -55.08,
      bezahltAm: _tag(2027, 1, 20));
  await _posten(db, 'Hundesteuer', _tag(2027, 2, 10), -60, beruecksichtigen: false);
  await _posten(db, 'Jahresabrechnung Kaltwasser', _tag(2027, 2, 15), -131.31,
      quelle: 'Blatt Zähler');
  await _posten(db, 'Jahresabrechnung Gas Heizung', _tag(2027, 2, 15), -167.57,
      quelle: 'Blatt Zähler', bezahltAm: _tag(2027, 2, 20), istBetrag: -180);
  await _posten(db, 'Zahnarzt Eigenanteil', _tag(2027, 2, 20), -120,
      bezahltAm: _tag(2027, 2, 25), istBetrag: 30);
  await _posten(db, 'Einkommensteuer 2026', _tag(2027, 6, 30), 4621.25, quelle: 'Blatt Steuer');
}

Future<void> _oeffneJahresplan(WidgetTester tester) async {
  await tester.tap(find.text('Jahresplan'));
  await tester.pumpAndSettle();
}

/// Die Liste steht unter den Tabellen – erst hinrollen, dann tippen.
Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

String _inhalt(WidgetTester tester, String bezeichnung) =>
    tester.widget<TextFormField>(_feld(bezeichnung)).controller!.text;

/// Die Zeile der Liste mit dem Posten [name].
Finder _zeile(String name) =>
    find.ancestor(of: find.text(name), matching: find.byType(InkWell)).first;

Finder _inZeile(String name, Finder ziel) => find.descendant(of: _zeile(name), matching: ziel);

/// Die Chips der Zeile [name] von links nach rechts: Status, dann „Im Plan“.
List<String> _chips(WidgetTester tester, String name) => [
      for (final c in tester.widgetList<StatusChip>(_inZeile(name, find.byType(StatusChip))))
        c.text,
    ];

/// Der Tooltip am Chip [chip] der Zeile [name]; `null` ohne Tooltip.
String? _chipTooltip(WidgetTester tester, String name, String chip) {
  final tooltip = find.ancestor(
    of: _inZeile(name, find.widgetWithText(StatusChip, chip)),
    matching: find.byType(Tooltip),
  );
  return tooltip.evaluate().isEmpty ? null : tester.widget<Tooltip>(tooltip.first).message;
}

/// Ob der Text [ziel] gekürzt ist, also mit „…“ endet.
bool _gekuerzt(WidgetTester tester, Finder ziel) => tester
    .renderObject<RenderParagraph>(find.descendant(of: ziel, matching: find.byType(RichText)))
    .didExceedMaxLines;

/// Prüft, dass [inhalt] links und rechts nicht über seine Spalte der Liste
/// hinausragt, die [breite] breit ist, und an ihrem Rand beginnt bzw. endet.
void _erwarteInSpalte(
  WidgetTester tester,
  Finder inhalt, {
  required double breite,
  bool rechts = false,
  required String reason,
}) {
  final stelle = tester.getRect(inhalt);
  // Die Tabelle legt um jede Zelle ein Align, so breit wie die Spalte.
  final spalte =
      tester.getRect(find.ancestor(of: inhalt, matching: find.byType(Align)).first);
  expect(spalte.width, breite, reason: reason);
  expect(stelle.left, greaterThanOrEqualTo(spalte.left - 0.01), reason: reason);
  expect(stelle.right, lessThanOrEqualTo(spalte.right + 0.01), reason: reason);
  if (rechts) {
    expect(stelle.right, closeTo(spalte.right, 0.01), reason: reason);
  } else {
    expect(stelle.left, closeTo(spalte.left, 0.01), reason: reason);
  }
}

/// Stellt die Textgröße von Windows auf das [faktor]-Fache.
void _schrift(WidgetTester tester, double faktor) {
  tester.platformDispatcher.textScaleFactorTestValue = faktor;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// Wechselt mit Tab zum Symbol [tooltip] der Liste.
Future<void> _tabBis(WidgetTester tester, String tooltip) async {
  for (var i = 0; i < 300 && _knopfImFokus() != tooltip; i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
  }
  expect(_knopfImFokus(), tooltip);
}

/// Der Tooltip des Symbols, auf dem der Fokus liegt.
String? _knopfImFokus() => FocusManager.instance.primaryFocus?.context
    ?.findAncestorWidgetOfExactType<IconButton>()
    ?.tooltip;

Color? _farbe(WidgetTester tester, Finder text) => tester.widget<Text>(text).style?.color;

/// Der Tooltip am Positionsnamen [name] der Monatstabellen.
String? _erklaerung(WidgetTester tester, String name) {
  final tooltip = find.ancestor(of: find.text(name).first, matching: find.byType(Tooltip));
  return tooltip.evaluate().isEmpty ? null : tester.widget<Tooltip>(tooltip.first).message;
}

Future<AbrechnungZeile> _lies(WidgetTester tester, AppDatenbank db, String name) async =>
    (await tester.runAsync(
      () => (db.select(db.abrechnungen)..where((a) => a.name.equals(name))).getSingle(),
    ))!;

/// „Bezahlt am“ und tatsächlicher Betrag des Postens [name].
Future<(String?, double?)> _haken(WidgetTester tester, AppDatenbank db, String name) async {
  final a = await _lies(tester, db, name);
  return (a.bezahltAm == null ? null : datumText(a.bezahltAm!), a.istBetrag);
}

/// Öffnet den kleinen Dialog zu [name] mit dem Termintext als Bezeichnung – so,
/// wie es die Terminliste beim Häkchen eines Postens tut, hier aber vom
/// Jahresplan aus.
Future<void> _zeigeAusTerminliste(WidgetTester tester, AppDatenbank db, String name) async {
  final posten = await _lies(tester, db, name);
  final screen = tester.state<ConsumerState<JahresplanScreen>>(find.byType(JahresplanScreen));
  unawaited(zeigePostenBezahlt(
    screen.context,
    screen.ref,
    posten,
    bezeichnung: postenTerminText(posten),
  ));
  await tester.pumpAndSettle();
}

/// Ein Schreibfehler der Datenbank – kein [StateError], denn so meldet das
/// Repository einen Posten, den es nicht mehr gibt.
class _Gesperrt implements Exception {
  const _Gesperrt([this.text = _gesperrt]);

  final String text;

  @override
  String toString() => text;
}

/// Ein Repository, das beim Abhaken oder Zurücknehmen scheitert oder den
/// Posten nicht mehr findet.
class _Stoerrepository extends AbrechnungenRepository {
  _Stoerrepository(
    super.db, {
    this.abhaken = false,
    this.zuruecknehmen = false,
    this.weg = false,
    this.fehler = const _Gesperrt(),
  });

  final bool abhaken;
  final bool zuruecknehmen;
  final bool weg;
  final _Gesperrt fehler;

  @override
  Future<void> alsBezahltAbhaken(int id, {required DateTime bezahltAm, double? istBetrag}) {
    if (abhaken) throw fehler;
    return super.alsBezahltAbhaken(id, bezahltAm: bezahltAm, istBetrag: istBetrag);
  }

  @override
  Future<AbrechnungZeile?> bezahltZuruecknehmen(int id) async {
    if (zuruecknehmen) throw fehler;
    if (weg) return null;
    return super.bezahltZuruecknehmen(id);
  }
}

List<Override> _stoerung({
  bool abhaken = false,
  bool zuruecknehmen = false,
  bool weg = false,
  _Gesperrt fehler = const _Gesperrt(),
}) =>
    [
      abrechnungenRepositoryProvider.overrideWith((ref) => _Stoerrepository(
            ref.watch(datenbankProvider),
            abhaken: abhaken,
            zuruecknehmen: zuruecknehmen,
            weg: weg,
            fehler: fehler,
          )),
    ];

/// Hält Abhaken und Zurücknehmen an, bis [frei] fertig ist.
class _LangsameHaken extends AbrechnungenRepository {
  _LangsameHaken(super.db, this.frei);

  final Completer<void> frei;

  @override
  Future<void> alsBezahltAbhaken(int id, {required DateTime bezahltAm, double? istBetrag}) async {
    await frei.future;
    await super.alsBezahltAbhaken(id, bezahltAm: bezahltAm, istBetrag: istBetrag);
  }

  @override
  Future<AbrechnungZeile?> bezahltZuruecknehmen(int id) async {
    await frei.future;
    return super.bezahltZuruecknehmen(id);
  }
}

const _gesperrt = 'Die Datenbank ist gesperrt.';

void main() {
  group('Liste', () {
    testWidgets('Kopf, Spalten, Chips, Ist und Abweichung je Zustand', (tester) async {
      await starteApp(tester, uhr: _maerz, vorbereiten: _alleZustaende);
      await _oeffneJahresplan(tester);
      await tester.ensureVisible(find.text('Einmaliger Posten'));
      await tester.pumpAndSettle();

      // Die Zeile im Plan und der Titel der Liste.
      expect(find.text('Einmalige Posten'), findsNWidgets(2));
      expect(
        find.text('Guthaben und Nachzahlungen zählen im Plan im Monat ihrer Fälligkeit, '
            'bezahlte im Monat der Zahlung mit dem tatsächlichen Betrag.'),
        findsOneWidget,
      );
      expect(find.widgetWithText(OutlinedButton, 'Neuer einmaliger Posten'), findsOneWidget);
      final kopf = find.ancestor(of: find.text('Einmaliger Posten'), matching: find.byType(Row));
      expect(
        [
          for (final t in tester.widgetList<Text>(
            find.descendant(of: kopf.first, matching: find.byType(Text)),
          ))
            t.data,
        ],
        ['Einmaliger Posten', 'Fällig am', 'Plan', 'Ist', 'Abweichung', 'Status', 'Im Plan', ''],
      );

      // Früher als 2027 fällig: ausgeblendet; einer davon ist überfällig.
      expect(find.text('Frühere anzeigen (2, davon 1 überfällig)'), findsOneWidget);
      expect(find.text('Nebenkostenabrechnung'), findsNothing);
      expect(find.text('Schornsteinfeger'), findsNothing);

      // Nach Fälligkeit, bei gleicher Fälligkeit nach Nummer.
      final reihenfolge = [
        'Müllgebühren',
        'Rundfunkbeitrag Nachzahlung',
        'Hundesteuer',
        'Jahresabrechnung Kaltwasser',
        'Jahresabrechnung Gas Heizung',
        'Zahnarzt Eigenanteil',
        'Einkommensteuer 2026',
      ];
      for (final (i, name) in reihenfolge.indexed.skip(1)) {
        expect(
          tester.getTopLeft(find.text(name)).dy,
          greaterThan(tester.getTopLeft(find.text(reihenfolge[i - 1])).dy),
          reason: name,
        );
      }

      // Bezahlt wie geplant: Ist mit Betrag, Abweichung „–“.
      expect(_chips(tester, 'Müllgebühren'), ['Bezahlt', 'Ja']);
      expect(_chipTooltip(tester, 'Müllgebühren', 'Bezahlt'),
          'Bezahlt am 05.01.2027 – Betrag wie geplant');
      expect(_inZeile('Müllgebühren', find.text(_e('-80,00'))), findsNWidgets(2));
      final strich = _inZeile('Müllgebühren', find.text('–'));
      expect(strich, findsOneWidget);
      expect(_farbe(tester, strich), AppFarben.textTertiaer);
      expect(_inZeile('Müllgebühren', find.byTooltip('Zurücknehmen')), findsOneWidget);
      expect(_inZeile('Müllgebühren', find.byTooltip('Abhaken')), findsNothing);

      // Bezahlt ohne tatsächlichen Betrag: wie geplant.
      expect(_chips(tester, 'Rundfunkbeitrag Nachzahlung'), ['Bezahlt', 'Ja']);
      expect(_chipTooltip(tester, 'Rundfunkbeitrag Nachzahlung', 'Bezahlt'),
          'Bezahlt am 20.01.2027 – Betrag wie geplant');
      expect(_inZeile('Rundfunkbeitrag Nachzahlung', find.text(_e('-55,08'))), findsNWidgets(2));

      // Nicht im Plan und nicht abgehakt: kein Status-Chip, Ist und Abweichung „–“.
      expect(_chips(tester, 'Hundesteuer'), ['Nein']);
      final striche = _inZeile('Hundesteuer', find.text('–'));
      expect(striche, findsNWidgets(2));
      for (final e in striche.evaluate()) {
        expect((e.widget as Text).style?.color, AppFarben.textTertiaer);
      }
      expect(_inZeile('Hundesteuer', find.byTooltip('Abhaken')), findsOneWidget);

      // Überfällig, mit Quelle darunter.
      expect(_chips(tester, 'Jahresabrechnung Kaltwasser'), ['Überfällig', 'Ja']);
      expect(_chipTooltip(tester, 'Jahresabrechnung Kaltwasser', 'Überfällig'),
          'Fällig seit 15.02.2027 und noch nicht abgehakt');
      expect(_inZeile('Jahresabrechnung Kaltwasser', find.text('Blatt Zähler')), findsOneWidget);
      expect(_inZeile('Jahresabrechnung Kaltwasser', find.text('15.02.2027')), findsOneWidget);

      // Mehr gezahlt als geplant: Abweichung rot.
      expect(_chips(tester, 'Jahresabrechnung Gas Heizung'), ['Bezahlt', 'Ja']);
      expect(_chipTooltip(tester, 'Jahresabrechnung Gas Heizung', 'Bezahlt'),
          'Bezahlt am 20.02.2027');
      expect(_inZeile('Jahresabrechnung Gas Heizung', find.text(_e('-167,57'))), findsOneWidget);
      final istGas = _inZeile('Jahresabrechnung Gas Heizung', find.text(_e('-180,00')));
      expect(_farbe(tester, istGas), AppFarben.textPrimaer);
      final abweichungGas = _inZeile('Jahresabrechnung Gas Heizung', find.text(_e('-12,43')));
      expect(_farbe(tester, abweichungGas), AppFarben.statusKritisch);

      // Geld zurück statt Nachzahlung: Abweichung positiv, in normaler Farbe.
      expect(_inZeile('Zahnarzt Eigenanteil', find.text(_e('+30,00'))), findsOneWidget);
      final abweichungZahnarzt = _inZeile('Zahnarzt Eigenanteil', find.text(_e('+150,00')));
      expect(_farbe(tester, abweichungZahnarzt), AppFarben.textPrimaer);

      // Offen: Chip ohne Tooltip; ein Guthaben mit Plus.
      expect(_chips(tester, 'Einkommensteuer 2026'), ['Offen', 'Ja']);
      expect(_chipTooltip(tester, 'Einkommensteuer 2026', 'Offen'), isNull);
      expect(_inZeile('Einkommensteuer 2026', find.text(_e('+4.621,25'))), findsOneWidget);

      // Eingeblendet: der vergangene und der überfällige Posten des Vorjahres.
      await _tippe(tester, find.text('Frühere anzeigen (2, davon 1 überfällig)'));
      expect(find.text('Frühere ausblenden'), findsOneWidget);
      expect(_chips(tester, 'Nebenkostenabrechnung'), ['Vergangen', 'Ja']);
      expect(_chipTooltip(tester, 'Nebenkostenabrechnung', 'Vergangen'),
          'Fällig vor dem Update am 20.12.2026 – gilt ohne Haken als erledigt');
      expect(_chips(tester, 'Schornsteinfeger'), ['Überfällig', 'Ja']);
      expect(_chipTooltip(tester, 'Schornsteinfeger', 'Überfällig'),
          'Fällig seit 28.12.2026 und noch nicht abgehakt');
      await beendeApp(tester);
    });

    testWidgets('Planzeile „Einmalige Posten“ mit Tooltip', (tester) async {
      await starteApp(tester, uhr: _maerz, vorbereiten: _alleZustaende);
      await _oeffneJahresplan(tester);
      expect(
        _erklaerung(tester, 'Einmalige Posten'),
        'Guthaben mit Plus, Nachzahlungen mit Minus – im Monat ihrer Fälligkeit, bezahlte im '
        'Monat der Zahlung mit dem tatsächlichen Betrag.',
      );
      await beendeApp(tester);
    });

    testWidgets('ohne lesbaren Tag „offen ab“ ist nichts überfällig; „Vergangen“ ohne Datum',
        (tester) async {
      await starteApp(tester, uhr: _maerz, vorbereiten: (db) async {
        await _alleZustaende(db);
        await _offenAb(db, '');
      });
      await _oeffneJahresplan(tester);

      expect(find.text('Frühere anzeigen (2)'), findsOneWidget);
      expect(find.widgetWithText(StatusChip, 'Überfällig'), findsNothing);
      expect(_chips(tester, 'Jahresabrechnung Kaltwasser'), ['Vergangen', 'Ja']);
      expect(_chipTooltip(tester, 'Jahresabrechnung Kaltwasser', 'Vergangen'),
          'Fällig vor dem Update – gilt ohne Haken als erledigt');
      await beendeApp(tester);
    });

    testWidgets('am Fälligkeitstag „Offen“, am Tag danach „Überfällig“', (tester) async {
      var jetzt = DateTime(2027, 3, 3, 23, 59, 30);
      await starteApp(tester, uhr: () => jetzt, vorbereiten: (db) async {
        await _offenAb(db, '2026-12-20');
        await _posten(db, 'Wartung Heizung', _tag(2027, 3, 3), -90);
      });
      await _oeffneJahresplan(tester);
      await tester.ensureVisible(find.text('Wartung Heizung'));
      await tester.pumpAndSettle();
      expect(_chips(tester, 'Wartung Heizung'), ['Offen', 'Ja']);

      jetzt = DateTime(2027, 3, 4, 0, 0, 1);
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();

      expect(_chips(tester, 'Wartung Heizung'), ['Überfällig', 'Ja']);
      expect(_chipTooltip(tester, 'Wartung Heizung', 'Überfällig'),
          'Fällig seit 03.03.2027 und noch nicht abgehakt');
      await beendeApp(tester);
    });

    testWidgets('fällig im Dezember, bezahlt im Januar: steht im alten Jahr, zählt im neuen',
        (tester) async {
      await starteApp(tester, uhr: () => DateTime(2027, 1, 10, 9), vorbereiten: (db) async {
        await db.setzeEinstellung(Einstellung.planjahr, '2026');
        await _offenAb(db, '2026-12-01');
        await _posten(db, 'Heizöl', _tag(2026, 12, 15), -500, bezahltAm: _tag(2027, 1, 5));
      });
      await _oeffneJahresplan(tester);

      // Planjahr 2026: in der Liste nach der Fälligkeit, im Plan nicht.
      expect(find.text('Jahresplan 2026'), findsOneWidget);
      expect(_chips(tester, 'Heizöl'), ['Bezahlt', 'Ja']);
      expect(find.text('-500'), findsNothing);

      // Der große Dialog sagt, in welchem Plan er zählt.
      await _tippe(tester, find.text('Heizöl'));
      expect(find.text('Zählt im Plan 2027 statt 2026'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));

      // Vorschau 2027: im Januar im Plan, in der Liste nur über „Frühere anzeigen“.
      await _tippe(tester, find.text('2027 · Vorschau'));
      expect(find.text('-500'), findsWidgets);
      expect(find.text('Heizöl'), findsNothing);
      // Der Satz über der Vorschau zählt nach der Fälligkeit: Für 2027 ist
      // nichts geplant, auch wenn die Zahlung vom Januar dort schon zählt.
      expect(
        find.textContaining('Für 2027 ist noch kein einmaliger Posten geplant.'),
        findsOneWidget,
      );
      expect(find.text('Frühere anzeigen (1)'), findsOneWidget);
      await _tippe(tester, find.text('Frühere anzeigen (1)'));
      expect(find.text('Heizöl'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('der Satz über der Vorschau, mit und ohne Posten im Folgejahr', (tester) async {
      final db =
          await starteApp(tester, uhr: () => DateTime(2026, 12, 3, 9), vorbereiten: (db) async {
        await db.setzeEinstellung(Einstellung.planjahr, '2026');
        await _offenAb(db, '2026-12-01');
        await _posten(db, 'Wartung Heizung', _tag(2026, 12, 15), -90);
      });
      await _oeffneJahresplan(tester);
      await _tippe(tester, find.text('2027 · Vorschau'));

      const satz = 'Vorschau auf 2027 – beginnt mit dem geplanten Kontostand zum 31.12.2026 und '
          'rechnet mit den Beträgen, die dann gelten – auch mit schon erfassten '
          'Betragsänderungen; einmalige Posten zählen im Monat ihrer Fälligkeit, bezahlte im '
          'Monat der Zahlung. Ist-Werte für 2027 zeigen Haushaltsbuch und Budget.';
      expect(
        find.text('$satz Für 2027 ist noch kein einmaliger Posten geplant.'),
        findsOneWidget,
      );

      // Ein Posten mit „Im Plan: Nein“ steht in der Liste, geplant ist damit
      // noch keiner.
      await tester.runAsync(
        () => _posten(db, 'Zahnarzt Eigenanteil', _tag(2027, 5, 20), -150, beruecksichtigen: false),
      );
      await tester.pumpAndSettle();
      expect(find.text('Zahnarzt Eigenanteil'), findsOneWidget);
      expect(_chips(tester, 'Zahnarzt Eigenanteil'), ['Nein']);
      expect(
        find.text('$satz Für 2027 ist noch kein einmaliger Posten geplant.'),
        findsOneWidget,
      );

      // Auch einer, der erst im Jahr danach fällig ist, zählt für 2027 nicht.
      await tester.runAsync(() => _posten(db, 'Kaminkehrer', _tag(2028, 2, 15), -96));
      await tester.pumpAndSettle();
      expect(find.text('Kaminkehrer'), findsOneWidget);
      expect(
        find.text('$satz Für 2027 ist noch kein einmaliger Posten geplant.'),
        findsOneWidget,
      );

      await tester.runAsync(() => _posten(db, 'Schornsteinfeger', _tag(2027, 2, 10), -96));
      await tester.pumpAndSettle();
      expect(find.text(satz), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ab einem Cent weicht der Betrag ab: Abweichung und Tooltip',
        (tester) async {
      await starteApp(tester, uhr: _maerz, vorbereiten: (db) async {
        await _offenAb(db, '2026-12-20');
        await _posten(db, 'Wartung Heizung', _tag(2027, 2, 15), -100,
            bezahltAm: _tag(2027, 2, 20), istBetrag: -100.01);
        await _posten(db, 'Schornsteinfeger', _tag(2027, 2, 16), -100,
            bezahltAm: _tag(2027, 2, 21), istBetrag: -100.004);
      });
      await _oeffneJahresplan(tester);
      await tester.ensureVisible(find.text('Wartung Heizung'));
      await tester.pumpAndSettle();

      expect(_chipTooltip(tester, 'Wartung Heizung', 'Bezahlt'), 'Bezahlt am 20.02.2027');
      final abweichung = _inZeile('Wartung Heizung', find.text(_e('-0,01')));
      expect(abweichung, findsOneWidget);
      expect(_farbe(tester, abweichung), AppFarben.statusKritisch);
      expect(_inZeile('Wartung Heizung', find.text('–')), findsNothing);

      expect(_chipTooltip(tester, 'Schornsteinfeger', 'Bezahlt'),
          'Bezahlt am 21.02.2027 – Betrag wie geplant');
      expect(_inZeile('Schornsteinfeger', find.text('–')), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('geplant mit drei Nachkommastellen, bezahlt wie er dasteht: keine Abweichung, '
        'Zurücknehmen ohne Rückfrage', (tester) async {
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: _nurOffenAb);
      await _oeffneJahresplan(tester);
      // Eingetippt wie im großen Dialog, der den Plan nicht rundet.
      await _tippe(tester, find.text('Neuer einmaliger Posten'));
      await tester.enterText(_feld('Bezeichnung'), 'Wasserdreier');
      await tester.enterText(_feld('Geplanter Betrag'), '100,005');
      await tester.enterText(_feld('Fällig am'), '01.03.2027');
      await tester.enterText(_feld('Bezahlt am'), '02.03.2027');
      await tester.enterText(_feld('Tatsächlicher Betrag'), '100');
      await _tippe(tester, find.text('Speichern'));
      final posten = await _lies(tester, db, 'Wasserdreier');
      expect((posten.betrag, posten.istBetrag), (-100.005, -100.0));

      await tester.ensureVisible(find.text('Wasserdreier'));
      await tester.pumpAndSettle();
      expect(_chipTooltip(tester, 'Wasserdreier', 'Bezahlt'),
          'Bezahlt am 02.03.2027 – Betrag wie geplant');
      expect(_inZeile('Wasserdreier', find.text('–')), findsOneWidget);
      for (final nichts in ['+0,00', '0,00', '-0,00']) {
        expect(_inZeile('Wasserdreier', find.text(_e(nichts))), findsNothing, reason: nichts);
      }

      await _tippe(tester, _inZeile('Wasserdreier', find.byTooltip('Zurücknehmen')));
      expect(find.text('Haken zurücknehmen?'), findsNothing);
      expect(await _haken(tester, db, 'Wasserdreier'), (null, null));
      await beendeApp(tester);
    });

    testWidgets('derselbe Betrag in beiden Feldern ist nie eine Abweichung, auch nicht bei '
        'halben Cent', (tester) async {
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: _nurOffenAb);
      await _oeffneJahresplan(tester);
      for (final (name, eingabe) in [('Wasserdreier', '100,005'), ('Gasdreier', '2,675')]) {
        await _tippe(tester, find.text('Neuer einmaliger Posten'));
        await tester.enterText(_feld('Bezeichnung'), name);
        await tester.enterText(_feld('Geplanter Betrag'), eingabe);
        await tester.enterText(_feld('Fällig am'), '01.03.2027');
        await tester.enterText(_feld('Bezahlt am'), '02.03.2027');
        await tester.enterText(_feld('Tatsächlicher Betrag'), eingabe);
        await _tippe(tester, find.text('Speichern'));

        await tester.ensureVisible(find.text(name));
        await tester.pumpAndSettle();
        expect(_chipTooltip(tester, name, 'Bezahlt'), 'Bezahlt am 02.03.2027 – Betrag wie geplant');
        expect(_inZeile(name, find.text('–')), findsOneWidget, reason: name);

        await _tippe(tester, _inZeile(name, find.byTooltip('Zurücknehmen')));
        expect(find.text('Haken zurücknehmen?'), findsNothing, reason: name);
        expect(await _haken(tester, db, name), (null, null), reason: name);
      }
      await beendeApp(tester);
    });

    testWidgets('die Abweichung ist der Unterschied der Beträge, wie sie dastehen',
        (tester) async {
      await starteApp(tester, uhr: _maerz, vorbereiten: (db) async {
        await _offenAb(db, '2026-12-20');
        // Ein Achtel-Cent-Betrag ist als Gleitkommazahl genau darstellbar und
        // steht aufgerundet da; ungerundet wäre der Unterschied zu 1,12 kleiner
        // als ein halber Cent.
        await _posten(db, 'Portoachtel', _tag(2027, 2, 15), -1.125,
            bezahltAm: _tag(2027, 2, 20), istBetrag: -1.12);
        await _posten(db, 'Zinsachtel', _tag(2027, 2, 16), 1.125,
            bezahltAm: _tag(2027, 2, 21), istBetrag: 1.12);
      });
      await _oeffneJahresplan(tester);
      await tester.ensureVisible(find.text('Portoachtel'));
      await tester.pumpAndSettle();

      expect(_inZeile('Portoachtel', find.text(_e('-1,13'))), findsOneWidget);
      expect(_inZeile('Portoachtel', find.text(_e('-1,12'))), findsOneWidget);
      expect(_inZeile('Portoachtel', find.text(_e('+0,01'))), findsOneWidget);
      expect(_inZeile('Zinsachtel', find.text(_e('+1,13'))), findsOneWidget);
      expect(_inZeile('Zinsachtel', find.text(_e('+1,12'))), findsOneWidget);
      expect(_inZeile('Zinsachtel', find.text(_e('-0,01'))), findsOneWidget);
      await beendeApp(tester);
    });
  });

  group('postenHakenMitBetrag', () {
    AbrechnungZeile zeile(double? ist) => AbrechnungZeile(
          id: 1,
          name: 'Wartung Heizung',
          faelligAm: _tag(2027, 2, 15),
          betrag: -100,
          quelle: '',
          beruecksichtigen: true,
          bezahltAm: _tag(2027, 2, 20),
          istBetrag: ist,
        );

    test('ab einem Cent Abweichung; ohne tatsächlichen Betrag nie', () {
      expect(postenHakenMitBetrag(zeile(null)), isFalse);
      expect(postenHakenMitBetrag(zeile(-100)), isFalse);
      expect(postenHakenMitBetrag(zeile(-100.004)), isFalse);
      expect(postenHakenMitBetrag(zeile(-99.996)), isFalse);
      expect(postenHakenMitBetrag(zeile(-100.006)), isTrue);
      expect(postenHakenMitBetrag(zeile(-99.994)), isTrue);
      expect(postenHakenMitBetrag(zeile(-100.01)), isTrue);
      expect(postenHakenMitBetrag(zeile(0)), isTrue);
    });

    test('ein geplanter Betrag mit drei Nachkommastellen weicht nur ab, wenn man es sieht', () {
      AbrechnungZeile posten(double plan, double ist) => AbrechnungZeile(
            id: 1,
            name: 'Wasserdreier',
            faelligAm: _tag(2027, 2, 15),
            betrag: plan,
            quelle: '',
            beruecksichtigen: true,
            bezahltAm: _tag(2027, 2, 20),
            istBetrag: ist,
          );
      // So steht er nach „100,005“ im großen Dialog und „100“ im Feld
      // „Tatsächlicher Betrag“ in der Datenbank.
      expect(postenHakenMitBetrag(posten(-100.005, -100)), isFalse);
      expect(postenHakenMitBetrag(posten(100.005, 100)), isFalse);
      expect(postenHakenMitBetrag(posten(-100.005, -100.01)), isTrue);

      // Abweichend heißt: Plan und Ist stehen verschieden da.
      for (final plan in [-100.005, -99.995, -100.015, -242.255, -0.005, 0.125, 1.005, 2.675]) {
        for (final schritt in [-2, -1, 0, 1, 2]) {
          final ist = istAusFeld(zahlText(plan.abs()), guthaben: plan > 0)! + schritt / 100;
          expect(
            postenHakenMitBetrag(posten(plan, ist)),
            euroMitVorzeichen(ist) != euroMitVorzeichen(plan),
            reason: 'Plan $plan, Ist $ist',
          );
        }
      }
    });
  });

  group('istAusFeld', () {
    test('rundet auf den Cent und dreht das Vorzeichen nach der Art', () {
      expect(istAusFeld('', guthaben: false), isNull);
      expect(istAusFeld('   ', guthaben: true), isNull);
      expect(istAusFeld('abc', guthaben: false), isNull);
      expect(istAusFeld('260', guthaben: false), -260);
      expect(istAusFeld('260', guthaben: true), 260);
      expect(istAusFeld('-30,5', guthaben: false), 30.5);
      expect(istAusFeld('10,006', guthaben: true), 10.01);
      expect(istAusFeld('10,004', guthaben: false), -10);
      expect(istAusFeld('1.234,567', guthaben: false), -1234.57);
    });

    test('rundet halbe Cent so, wie der geplante Betrag dasteht', () {
      expect(istAusFeld('100,005', guthaben: false), -100);
      expect(istAusFeld('2,675', guthaben: true), 2.67);
      expect(istAusFeld('1,125', guthaben: true), 1.13);
      for (var tausendstel = 5; tausendstel < 1000000; tausendstel += 130) {
        final eingabe = zahlGenau(tausendstel / 1000);
        for (final guthaben in [true, false]) {
          final plan = zahlAusText(eingabe)! * (guthaben ? 1 : -1);
          expect(euro(istAusFeld(eingabe, guthaben: guthaben)!), euro(plan), reason: eingabe);
        }
      }
    });

    test('eine Null hat nie ein Minus, auch nicht nach dem Runden', () {
      for (final text in ['0', '-0', '0,004', '-0,004']) {
        for (final guthaben in [true, false]) {
          final ist = istAusFeld(text, guthaben: guthaben)!;
          expect(ist, 0, reason: '$text, guthaben $guthaben');
          expect(ist.isNegative, isFalse, reason: '$text, guthaben $guthaben');
        }
      }
    });

    test('eine Zahl, die beim Runden auf den Cent unendlich würde, ist kein Betrag', () {
      final riesig = '1${'0' * 307}';
      final grenze = '1${'0' * 306}';
      for (final guthaben in [true, false]) {
        expect(istAusFeld(riesig, guthaben: guthaben), isNull, reason: 'guthaben $guthaben');
        expect(istAusFeld('-$riesig', guthaben: guthaben), isNull, reason: 'guthaben $guthaben');
        expect(istAusFeld(grenze, guthaben: guthaben)!.isFinite, isTrue);
      }
      for (final text in [riesig, grenze, '9' * 320, '1${'0' * 15}']) {
        expect(istPruefen(text), 'Die Zahl ist zu groß');
        expect(istPruefen('-$text'), 'Die Zahl ist zu groß');
      }
      expect(istPruefen('999.999.999.999.999'), isNull);
      expect(istPruefen('-999.999.999.999.999'), isNull);
      expect(istPruefen(''), isNull);
      expect(istPruefen('-30,5'), isNull);
      expect(istPruefen('0'), isNull);
    });

    test('ein Bruchteil eines Cents macht aus dem geplanten Betrag keine Abweichung', () {
      AbrechnungZeile zeile(String eingabe) => AbrechnungZeile(
            id: 1,
            name: 'Nebenkostenabrechnung',
            faelligAm: _tag(2027, 2, 15),
            betrag: -242.25,
            quelle: '',
            beruecksichtigen: true,
            bezahltAm: _tag(2027, 2, 20),
            istBetrag: istAusFeld(eingabe, guthaben: false),
          );
      expect(postenHakenMitBetrag(zeile('242,25')), isFalse);
      expect(postenHakenMitBetrag(zeile('242,254')), isFalse);
      expect(postenHakenMitBetrag(zeile('242,246')), isFalse);
      // Ab hier steht nach dem Runden ein anderer Betrag da.
      expect(postenHakenMitBetrag(zeile('242,256')), isTrue);
      expect(postenHakenMitBetrag(zeile('242,26')), isTrue);
      expect(postenHakenMitBetrag(zeile('242,24')), isTrue);
    });
  });

  group('Abhaken aus der Liste', () {
    Future<void> kaltwasser(AppDatenbank db) async {
      await _offenAb(db, '2026-12-20');
      await _posten(db, 'Jahresabrechnung Kaltwasser', _tag(2027, 2, 15), -131.31,
          quelle: 'Blatt Zähler');
    }

    testWidgets('vorbelegt mit heute, Enter hakt ab, „Rückgängig“ nimmt beides zurück',
        (tester) async {
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: kaltwasser);
      await _oeffneJahresplan(tester);
      await _tippe(tester, _inZeile('Jahresabrechnung Kaltwasser', find.byTooltip('Abhaken')));

      expect(find.text('Einmaligen Posten abhaken'), findsOneWidget);
      expect(
        find.text('„Jahresabrechnung Kaltwasser“ · fällig am 15.02.2027 · geplant '
            '${_e('-131,31')}'),
        findsOneWidget,
      );
      expect(_inhalt(tester, 'Bezahlt am'), '03.03.2027');
      expect(_inhalt(tester, 'Tatsächlicher Betrag'), '');
      // Die Schreibmarke steht im Datum, der Text ist markiert.
      final datum = tester.widget<EditableText>(
        find.descendant(of: _feld('Bezahlt am'), matching: find.byType(EditableText)),
      );
      expect(datum.focusNode.hasFocus, isTrue);
      expect(datum.controller.selection, const TextSelection(baseOffset: 0, extentOffset: 10));
      expect(find.text('Bei einem Guthaben: Tag der Gutschrift'), findsOneWidget);
      expect(find.text('Leer: wie geplant. Kam Geld zurück: mit Minus'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Abhaken'), findsOneWidget);
      expect(find.text('Zurücknehmen'), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsNothing);
      // Ein leeres Feld heißt „wie geplant“.
      expect(await _haken(tester, db, 'Jahresabrechnung Kaltwasser'), ('03.03.2027', null));
      expect(find.text('„Jahresabrechnung Kaltwasser“ ist erledigt.'), findsOneWidget);
      expect(_chips(tester, 'Jahresabrechnung Kaltwasser'), ['Bezahlt', 'Ja']);

      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(await _haken(tester, db, 'Jahresabrechnung Kaltwasser'), (null, null));
      expect(_chips(tester, 'Jahresabrechnung Kaltwasser'), ['Überfällig', 'Ja']);
      await beendeApp(tester);
    });

    testWidgets('ein Guthaben hat die andere Hilfszeile; ohne Fälligkeit sagt der Hinweis es',
        (tester) async {
      await starteApp(tester, uhr: _maerz, vorbereiten: (db) async {
        await _offenAb(db, '2026-12-20');
        await _posten(db, 'Steuererstattung', null, 900);
      });
      await _oeffneJahresplan(tester);
      await _tippe(tester, _inZeile('Steuererstattung', find.byTooltip('Abhaken')));

      expect(find.text('„Steuererstattung“ · ohne Fälligkeit · geplant ${_e('+900,00')}'),
          findsOneWidget);
      expect(find.text('Leer: wie geplant. Musstest du zahlen: mit Minus'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      await beendeApp(tester);
    });

    testWidgets('der tatsächliche Betrag eines Guthabens ist positiv, mit Minus negativ; beide '
        'Dialoge zeigen ihn ohne gedrehtes Vorzeichen', (tester) async {
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: (db) async {
        await _offenAb(db, '2026-12-20');
        await _posten(db, 'Steuererstattung', _tag(2027, 2, 15), 420);
      });
      await _oeffneJahresplan(tester);

      for (final (eingabe, ist, text) in [('400', 400.0, '400,00'), ('-30', -30.0, '-30,00')]) {
        await _tippe(tester, _inZeile('Steuererstattung', find.byTooltip('Abhaken')));
        await tester.enterText(_feld('Tatsächlicher Betrag'), eingabe);
        await _tippe(tester, find.text('Abhaken'));
        expect(await _haken(tester, db, 'Steuererstattung'), ('03.03.2027', ist));

        // Öffnen und Speichern ohne Änderung lässt den Betrag, wie er ist.
        await _zeigeAusTerminliste(tester, db, 'Steuererstattung');
        expect(find.text('Abgehakten Posten bearbeiten'), findsOneWidget);
        expect(_inhalt(tester, 'Tatsächlicher Betrag'), text);
        await _tippe(tester, find.text('Speichern'));
        expect(await _haken(tester, db, 'Steuererstattung'), ('03.03.2027', ist));

        await _tippe(tester, find.text('Steuererstattung'));
        expect(find.text('Einmaligen Posten bearbeiten'), findsOneWidget);
        expect(_inhalt(tester, 'Tatsächlicher Betrag'), text);
        await _tippe(tester, find.text('Speichern'));
        expect(await _haken(tester, db, 'Steuererstattung'), ('03.03.2027', ist));

        await _tippe(tester, _inZeile('Steuererstattung', find.byTooltip('Zurücknehmen')));
        await _tippe(tester, find.widgetWithText(FilledButton, 'Zurücknehmen'));
        expect(await _haken(tester, db, 'Steuererstattung'), (null, null));
      }
      await beendeApp(tester);
    });

    testWidgets('zählt der Posten nicht im Plan, nennt der Dialog kein Planjahr', (tester) async {
      await starteApp(tester, uhr: _maerz, vorbereiten: (db) async {
        await db.setzeEinstellung(Einstellung.planjahr, '2026');
        await _offenAb(db, '2026-12-20');
        await _posten(db, 'Hundesteuer', _tag(2026, 12, 28), -60, beruecksichtigen: false);
        await _posten(db, 'Schornsteinfeger', _tag(2026, 12, 28), -96);
      });
      await _oeffneJahresplan(tester);
      const gutschrift = 'Bei einem Guthaben: Tag der Gutschrift';

      await _tippe(tester, _inZeile('Hundesteuer', find.byTooltip('Abhaken')));
      expect(_inhalt(tester, 'Bezahlt am'), '03.03.2027');
      expect(find.textContaining('Zählt im Plan'), findsNothing);
      expect(find.text(gutschrift), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));

      await _tippe(tester, _inZeile('Schornsteinfeger', find.byTooltip('Abhaken')));
      expect(find.text('Zählt im Plan 2027 statt 2026'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));

      // Im großen Dialog folgt der Hinweis der Auswahl.
      await _tippe(tester, find.text('Hundesteuer'));
      await tester.enterText(_feld('Bezahlt am'), '03.03.2027');
      await tester.pumpAndSettle();
      expect(find.textContaining('Zählt im Plan'), findsNothing);
      expect(find.text(gutschrift), findsOneWidget);
      final imPlan = find.widgetWithText(DropdownButtonFormField<bool>, 'Im Plan berücksichtigen');
      await _tippe(tester, imPlan);
      await _tippe(tester, find.text('Ja').last);
      expect(find.text('Zählt im Plan 2027 statt 2026'), findsOneWidget);
      await _tippe(tester, imPlan);
      await _tippe(tester, find.text('Nein').last);
      expect(find.textContaining('Zählt im Plan'), findsNothing);
      await _tippe(tester, find.text('Abbrechen'));
      await beendeApp(tester);
    });

    testWidgets('eine gehaltene Eingabetaste hakt ab und nimmt den Haken nicht gleich zurück',
        (tester) async {
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: kaltwasser);
      await _oeffneJahresplan(tester);
      await _tabBis(tester, 'Abhaken');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Einmaligen Posten abhaken'), findsOneWidget);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(_knopfImFokus(), 'Zurücknehmen');
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(await _haken(tester, db, 'Jahresabrechnung Kaltwasser'), ('03.03.2027', null));

      // Ein neuer Druck wirkt weiter.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(await _haken(tester, db, 'Jahresabrechnung Kaltwasser'), (null, null));
      await beendeApp(tester);
    });

    testWidgets('ein vergangener Posten ist mit seiner Fälligkeit vorbelegt; der Plan bleibt',
        (tester) async {
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: (db) async {
        await _offenAb(db, '2027-02-01');
        await _posten(db, 'Wasserzähler Tausch', _tag(2027, 1, 10), -50);
      });
      await _oeffneJahresplan(tester);

      /// Die Spalten, in denen die Planzeile „Einmalige Posten“ „-50“ zeigt.
      List<double> spalten() {
        final hoehe = tester.getCenter(find.text('Einmalige Posten').first).dy;
        return [
          for (final e in find.text('-50').evaluate())
            if ((tester.getCenter(find.byWidget(e.widget)).dy - hoehe).abs() < 1)
              tester.getCenter(find.byWidget(e.widget)).dx,
        ];
      }

      final vorher = spalten();
      // Januar und Jahr.
      expect(vorher, hasLength(2));
      expect(_chips(tester, 'Wasserzähler Tausch'), ['Vergangen', 'Ja']);
      expect(_chipTooltip(tester, 'Wasserzähler Tausch', 'Vergangen'),
          'Fällig vor dem Update am 01.02.2027 – gilt ohne Haken als erledigt');

      await _tippe(tester, _inZeile('Wasserzähler Tausch', find.byTooltip('Abhaken')));
      expect(_inhalt(tester, 'Bezahlt am'), '10.01.2027');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(await _haken(tester, db, 'Wasserzähler Tausch'), ('10.01.2027', null));
      expect(spalten(), vorher);
      await beendeApp(tester);
    });

    testWidgets('mit der Tastatur: Tab zum Häkchen, Enter öffnet, Escape schließt, Enter hakt ab',
        (tester) async {
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: kaltwasser);
      await _oeffneJahresplan(tester);

      bool imHaekchen() {
        final knopf = FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<IconButton>();
        return knopf?.tooltip == 'Abhaken';
      }

      for (var i = 0; i < 300 && !imHaekchen(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(imHaekchen(), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Einmaligen Posten abhaken'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(await _haken(tester, db, 'Jahresabrechnung Kaltwasser'), (null, null));
      expect(find.text('„Jahresabrechnung Kaltwasser“ ist erledigt.'), findsNothing);

      expect(imHaekchen(), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(await _haken(tester, db, 'Jahresabrechnung Kaltwasser'), ('03.03.2027', null));

      // Strg+N öffnet weiter einen neuen Posten.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(Dialog), matching: find.text('Neuer einmaliger Posten')),
        findsOneWidget,
      );
      await beendeApp(tester);
    });

    testWidgets('über Nacht bleibt die Vorbelegung; „in der Zukunft“ prüft gegen den neuen Tag',
        (tester) async {
      var jetzt = DateTime(2027, 3, 3, 23, 59, 30);
      final db = await starteApp(tester, uhr: () => jetzt, vorbereiten: kaltwasser);
      await _oeffneJahresplan(tester);
      await _tippe(tester, _inZeile('Jahresabrechnung Kaltwasser', find.byTooltip('Abhaken')));
      expect(_inhalt(tester, 'Bezahlt am'), '03.03.2027');

      jetzt = DateTime(2027, 3, 4, 0, 0, 1);
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect(_inhalt(tester, 'Bezahlt am'), '03.03.2027');

      await tester.enterText(_feld('Bezahlt am'), '05.03.2027');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Das Datum liegt in der Zukunft'), findsOneWidget);
      expect(await _haken(tester, db, 'Jahresabrechnung Kaltwasser'), (null, null));

      // Am Abend vorher läge der 04.03. noch in der Zukunft.
      await tester.enterText(_feld('Bezahlt am'), '04.03.2027');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(await _haken(tester, db, 'Jahresabrechnung Kaltwasser'), ('04.03.2027', null));
      await beendeApp(tester);
    });

    testWidgets('Prüfungen im kleinen Dialog: Pflicht, Format, Zukunft, Betrag, anderes Jahr',
        (tester) async {
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: kaltwasser);
      await _oeffneJahresplan(tester);
      await _tippe(tester, _inZeile('Jahresabrechnung Kaltwasser', find.byTooltip('Abhaken')));

      // Gezahlt im Vorjahr: kein Fehler, nur ein Hinweis statt der Hilfszeile.
      await tester.enterText(_feld('Bezahlt am'), '30.12.2026');
      await tester.pumpAndSettle();
      expect(find.text('Zählt im Plan 2026 statt 2027'), findsOneWidget);
      expect(find.text('Bei einem Guthaben: Tag der Gutschrift'), findsNothing);

      await tester.enterText(_feld('Bezahlt am'), '');
      await tester.pumpAndSettle();
      expect(find.text('Bei einem Guthaben: Tag der Gutschrift'), findsOneWidget);
      await _tippe(tester, find.text('Abhaken'));
      expect(find.text('Bitte ein Datum angeben'), findsOneWidget);

      await tester.enterText(_feld('Bezahlt am'), '3.13.');
      await tester.enterText(_feld('Tatsächlicher Betrag'), 'abc');
      await _tippe(tester, find.text('Abhaken'));
      expect(find.text('Datum als TT.MM.JJJJ'), findsOneWidget);
      expect(find.text('Betrag angeben, z. B. 180,00'), findsOneWidget);

      await tester.enterText(_feld('Bezahlt am'), '04.03.2027');
      await tester.enterText(_feld('Tatsächlicher Betrag'), '140');
      await _tippe(tester, find.text('Abhaken'));
      expect(find.text('Das Datum liegt in der Zukunft'), findsOneWidget);

      await tester.enterText(_feld('Bezahlt am'), '30.12.2026');
      await _tippe(tester, find.text('Abhaken'));
      expect(find.byType(Dialog), findsNothing);
      expect(await _haken(tester, db, 'Jahresabrechnung Kaltwasser'), ('30.12.2026', -140.0));
      await beendeApp(tester);
    });

    testWidgets('ein zu großer tatsächlicher Betrag ist ein Feldfehler im kleinen Dialog',
        (tester) async {
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: kaltwasser);
      await _oeffneJahresplan(tester);
      await _tippe(tester, _inZeile('Jahresabrechnung Kaltwasser', find.byTooltip('Abhaken')));
      await tester.enterText(_feld('Tatsächlicher Betrag'), '-1${'0' * 15}');
      await _tippe(tester, find.text('Abhaken'));

      expect(find.text('Die Zahl ist zu groß'), findsOneWidget);
      expect(find.textContaining('Der Haken ließ sich nicht speichern.'), findsNothing);
      expect(find.text('Einmaligen Posten abhaken'), findsOneWidget);
      expect(await _haken(tester, db, 'Jahresabrechnung Kaltwasser'), (null, null));
      await beendeApp(tester);
    });

    /// Tippt vor Mitternacht [eingabe] in „Bezahlt am“, lässt die Uhr über
    /// Mitternacht laufen und hakt dann ohne neue Eingabe ab.
    Future<AppDatenbank> ueberMitternacht(WidgetTester tester, String eingabe) async {
      var jetzt = DateTime(2027, 3, 3, 23, 59, 30);
      final db = await starteApp(tester, uhr: () => jetzt, vorbereiten: kaltwasser);
      await _oeffneJahresplan(tester);
      await _tippe(tester, _inZeile('Jahresabrechnung Kaltwasser', find.byTooltip('Abhaken')));
      await tester.enterText(_feld('Bezahlt am'), eingabe);
      await tester.pumpAndSettle();

      jetzt = DateTime(2027, 3, 4, 0, 0, 1);
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      return db;
    }

    testWidgets('vor Mitternacht „morgen“ getippt, danach ohne neue Eingabe abgehakt: gespeichert',
        (tester) async {
      final db = await ueberMitternacht(tester, '04.03.2027');
      expect(find.text('Das Datum liegt in der Zukunft'), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      expect(await _haken(tester, db, 'Jahresabrechnung Kaltwasser'), ('04.03.2027', null));
      await beendeApp(tester);
    });

    testWidgets('vor Mitternacht „übermorgen“ getippt: auch am neuen Tag in der Zukunft',
        (tester) async {
      final db = await ueberMitternacht(tester, '05.03.2027');
      expect(find.text('Das Datum liegt in der Zukunft'), findsOneWidget);
      expect(find.text('Einmaligen Posten abhaken'), findsOneWidget);
      expect(await _haken(tester, db, 'Jahresabrechnung Kaltwasser'), (null, null));
      await beendeApp(tester);
    });
  });

  group('Abgehakten Posten bearbeiten', () {
    testWidgets('vorbelegt mit Tag und Betrag; „Speichern“ überschreibt ohne Meldung',
        (tester) async {
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: _alleZustaende);
      await _oeffneJahresplan(tester);
      await _zeigeAusTerminliste(tester, db, 'Jahresabrechnung Gas Heizung');

      expect(find.text('Abgehakten Posten bearbeiten'), findsOneWidget);
      expect(
        find.text('„Jahresabrechnung Gas Heizung“ · fällig am 15.02.2027 · geplant '
            '${_e('-167,57')}'),
        findsOneWidget,
      );
      expect(_inhalt(tester, 'Bezahlt am'), '20.02.2027');
      expect(_inhalt(tester, 'Tatsächlicher Betrag'), '180,00');
      expect(find.widgetWithText(FilledButton, 'Speichern'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Zurücknehmen'), findsOneWidget);

      await tester.enterText(_feld('Tatsächlicher Betrag'), '175');
      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      expect(await _haken(tester, db, 'Jahresabrechnung Gas Heizung'), ('20.02.2027', -175.0));
      expect(find.byType(SnackBar), findsNothing);

      // Geleert heißt wieder „wie geplant“.
      await _zeigeAusTerminliste(tester, db, 'Jahresabrechnung Gas Heizung');
      expect(_inhalt(tester, 'Tatsächlicher Betrag'), '175,00');
      await tester.enterText(_feld('Tatsächlicher Betrag'), '');
      await _tippe(tester, find.text('Speichern'));
      expect(await _haken(tester, db, 'Jahresabrechnung Gas Heizung'), ('20.02.2027', null));
      await beendeApp(tester);
    });

    testWidgets('„Zurücknehmen“ fragt bei abweichendem Betrag nach und meldet es danach',
        (tester) async {
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: _alleZustaende);
      await _oeffneJahresplan(tester);
      await _zeigeAusTerminliste(tester, db, 'Jahresabrechnung Gas Heizung');

      await _tippe(tester, find.widgetWithText(TextButton, 'Zurücknehmen'));
      expect(find.text('Haken zurücknehmen?'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Zurücknehmen'));

      expect(find.byType(Dialog), findsNothing);
      expect(await _haken(tester, db, 'Jahresabrechnung Gas Heizung'), (null, null));
      expect(
        find.text('„Abrechnung: Jahresabrechnung Gas Heizung“ ist nicht mehr abgehakt.'),
        findsOneWidget,
      );
      await beendeApp(tester);
    });
  });

  for (final (knopf, name, danach) in [
    ('Abhaken', 'Jahresabrechnung Kaltwasser', ('03.03.2027', null)),
    ('Speichern', 'Rundfunkbeitrag Nachzahlung', ('20.01.2027', -60.0)),
    ('Zurücknehmen', 'Rundfunkbeitrag Nachzahlung', (null, null)),
  ]) {
    testWidgets('ein nach „$knopf“ geöffneter Kalender hält den Dialog des Postens nicht offen',
        (tester) async {
      final frei = Completer<void>();
      final db = await starteApp(
        tester,
        uhr: _maerz,
        vorbereiten: _alleZustaende,
        ueberschreiben: [
          abrechnungenRepositoryProvider
              .overrideWith((ref) => _LangsameHaken(ref.watch(datenbankProvider), frei)),
        ],
      );
      await _oeffneJahresplan(tester);
      await _zeigeAusTerminliste(tester, db, name);
      if (knopf == 'Speichern') await tester.enterText(_feld('Tatsächlicher Betrag'), '60');
      await _tippe(
        tester,
        find.descendant(of: find.byType(PostenBezahltDialog), matching: find.text(knopf)),
      );
      await _tippe(tester, find.byTooltip('Kalender öffnen').first);
      expect(find.byType(DatePickerDialog), findsOneWidget);

      frei.complete();
      await tester.pumpAndSettle();
      // Offen setzte „Speichern“ den eben zurückgenommenen Haken wieder.
      expect(tester.takeException(), isNull);
      expect(find.textContaining('ließ sich nicht'), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      expect(await _haken(tester, db, name), danach);
      expect(
        find.text('„Abrechnung: $name“ ist nicht mehr abgehakt.'),
        knopf == 'Zurücknehmen' ? findsOneWidget : findsNothing,
      );
      await beendeApp(tester);
    });
  }

  testWidgets('stehen Plan und Ist gleich da, fragt keiner der beiden Dialoge vor dem Zurücknehmen',
      (tester) async {
    final db = await starteApp(tester, uhr: _maerz, vorbereiten: (db) async {
      await _offenAb(db, '2026-12-20');
      for (final name in ['Wasserdreier', 'Gasdreier']) {
        await _posten(db, name, _tag(2027, 2, 15), -100.005,
            bezahltAm: _tag(2027, 2, 20), istBetrag: -100);
      }
    });
    await _oeffneJahresplan(tester);

    await _zeigeAusTerminliste(tester, db, 'Wasserdreier');
    await _tippe(tester, find.widgetWithText(TextButton, 'Zurücknehmen'));
    expect(find.text('Haken zurücknehmen?'), findsNothing);
    expect(find.byType(Dialog), findsNothing);
    expect(await _haken(tester, db, 'Wasserdreier'), (null, null));

    await _tippe(tester, find.text('Gasdreier'));
    await tester.enterText(_feld('Bezahlt am'), '');
    await tester.enterText(_feld('Tatsächlicher Betrag'), '');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Haken zurücknehmen?'), findsNothing);
    expect(find.byType(Dialog), findsNothing);
    expect(await _haken(tester, db, 'Gasdreier'), (null, null));
    await beendeApp(tester);
  });

  group('Zurücknehmen in der Liste', () {
    testWidgets('ohne abweichenden Betrag ohne Rückfrage', (tester) async {
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: _alleZustaende);
      await _oeffneJahresplan(tester);

      for (final name in ['Rundfunkbeitrag Nachzahlung', 'Müllgebühren']) {
        await _tippe(tester, _inZeile(name, find.byTooltip('Zurücknehmen')));
        expect(find.text('Haken zurücknehmen?'), findsNothing, reason: name);
        expect(await _haken(tester, db, name), (null, null), reason: name);
        expect(find.text('„$name“ ist nicht mehr abgehakt.'), findsOneWidget, reason: name);
      }
      await beendeApp(tester);
    });

    // Wo eben „Zurücknehmen“ war, liegt der Fokus danach auf „Abhaken“.
    testWidgets('eine gehaltene Eingabetaste nimmt den Haken zurück und öffnet nichts',
        (tester) async {
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: (db) async {
        await _offenAb(db, '2026-12-20');
        await _posten(db, 'Müllgebühren', _tag(2027, 1, 5), -80, bezahltAm: _tag(2027, 1, 5));
      });
      await _oeffneJahresplan(tester);
      await _tabBis(tester, 'Zurücknehmen');

      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(_knopfImFokus(), 'Abhaken');
      expect(await _haken(tester, db, 'Müllgebühren'), (null, null));
      await beendeApp(tester);
    });

    testWidgets('mit abweichendem Betrag erst nach der Rückfrage; „Abbrechen“ lässt den Haken',
        (tester) async {
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: _alleZustaende);
      await _oeffneJahresplan(tester);
      const name = 'Jahresabrechnung Gas Heizung';

      await _tippe(tester, _inZeile(name, find.byTooltip('Zurücknehmen')));
      expect(find.text('Haken zurücknehmen?'), findsOneWidget);
      expect(
        find.text('„Jahresabrechnung Gas Heizung“ ist danach nicht mehr abgehakt. Datum und '
            'tatsächlicher Betrag gehen verloren.'),
        findsOneWidget,
      );
      expect(find.widgetWithText(FilledButton, 'Zurücknehmen'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      expect(await _haken(tester, db, name), ('20.02.2027', -180.0));

      await _tippe(tester, _inZeile(name, find.byTooltip('Zurücknehmen')));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Zurücknehmen'));
      expect(await _haken(tester, db, name), (null, null));
      expect(find.text('„$name“ ist nicht mehr abgehakt.'), findsOneWidget);
      expect(_chips(tester, name), ['Überfällig', 'Ja']);
      await beendeApp(tester);
    });
  });

  group('Fehler beim Schreiben', () {
    testWidgets('Abhaken scheitert: Fehlerzeile, der Dialog bleibt offen', (tester) async {
      final db = await starteApp(
        tester,
        uhr: _maerz,
        vorbereiten: _alleZustaende,
        ueberschreiben: _stoerung(abhaken: true),
      );
      await _oeffneJahresplan(tester);
      await _tippe(tester, _inZeile('Jahresabrechnung Kaltwasser', find.byTooltip('Abhaken')));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(find.text('Der Haken ließ sich nicht speichern. ($_gesperrt)'), findsOneWidget);
      expect(find.text('Einmaligen Posten abhaken'), findsOneWidget);
      expect(await _haken(tester, db, 'Jahresabrechnung Kaltwasser'), (null, null));
      await beendeApp(tester);
    });

    testWidgets('Zurücknehmen scheitert: im Dialog als Fehlerzeile, in der Liste als Meldung',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: _maerz,
        vorbereiten: _alleZustaende,
        ueberschreiben: _stoerung(zuruecknehmen: true),
      );
      await _oeffneJahresplan(tester);
      const fehler = 'Der Haken ließ sich nicht zurücknehmen. ($_gesperrt)';

      await _zeigeAusTerminliste(tester, db, 'Rundfunkbeitrag Nachzahlung');
      await _tippe(tester, find.widgetWithText(TextButton, 'Zurücknehmen'));
      expect(find.text(fehler), findsOneWidget);
      expect(find.text('Abgehakten Posten bearbeiten'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));

      await _tippe(tester, _inZeile('Rundfunkbeitrag Nachzahlung', find.byTooltip('Zurücknehmen')));
      expect(find.text(fehler), findsOneWidget);
      expect(await _haken(tester, db, 'Rundfunkbeitrag Nachzahlung'), ('20.01.2027', null));

      // Auch „Rückgängig“ nach dem Abhaken meldet den Fehler.
      await _tippe(tester, _inZeile('Jahresabrechnung Kaltwasser', find.byTooltip('Abhaken')));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(find.text(fehler), findsOneWidget);
      expect(await _haken(tester, db, 'Jahresabrechnung Kaltwasser'), ('03.03.2027', null));
      await beendeApp(tester);
    });

    testWidgets('gibt es den Posten nicht mehr, sagen Dialog, Liste und „Rückgängig“ es',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: _maerz,
        vorbereiten: _alleZustaende,
        ueberschreiben: _stoerung(weg: true),
      );
      await _oeffneJahresplan(tester);
      const weg = 'Den einmaligen Posten gibt es nicht mehr.';

      await _zeigeAusTerminliste(tester, db, 'Rundfunkbeitrag Nachzahlung');
      await _tippe(tester, find.widgetWithText(TextButton, 'Zurücknehmen'));
      expect(find.text(weg), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));

      await _tippe(tester, _inZeile('Rundfunkbeitrag Nachzahlung', find.byTooltip('Zurücknehmen')));
      expect(find.text(weg), findsOneWidget);

      await _tippe(tester, _inZeile('Jahresabrechnung Kaltwasser', find.byTooltip('Abhaken')));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('„Jahresabrechnung Kaltwasser“ ist erledigt.'), findsOneWidget);
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(find.text(weg), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('gelöscht, während der Dialog offen ist: Abhaken sagt es in der Fehlerzeile',
        (tester) async {
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: _alleZustaende);
      await _oeffneJahresplan(tester);
      const name = 'Jahresabrechnung Kaltwasser';
      await _tippe(tester, _inZeile(name, find.byTooltip('Abhaken')));
      await tester.runAsync(
        () => (db.delete(db.abrechnungen)..where((a) => a.name.equals(name))).go(),
      );
      await tester.pumpAndSettle();
      await _tippe(tester, find.widgetWithText(FilledButton, 'Abhaken'));

      expect(find.text('Den einmaligen Posten gibt es nicht mehr.'), findsOneWidget);
      expect(find.textContaining('Bad state'), findsNothing);
      expect(find.text('Einmaligen Posten abhaken'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('gelöscht, während der große Dialog offen ist: Speichern sagt es, der Dialog '
        'bleibt mit allen Eingaben offen und bedienbar', (tester) async {
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: _alleZustaende);
      await _oeffneJahresplan(tester);
      const name = 'Jahresabrechnung Kaltwasser';
      await _tippe(tester, find.text(name));
      const eingaben = {
        'Bezeichnung': 'Kaltwasser neu',
        'Geplanter Betrag': '140,00',
        'Fällig am': '16.02.2027',
        'Quelle': 'Brief vom Februar',
        'Bezahlt am': '01.03.2027',
        'Tatsächlicher Betrag': '150,00',
      };
      for (final MapEntry(key: feld, value: text) in eingaben.entries) {
        await tester.enterText(_feld(feld), text);
      }
      await tester.runAsync(
        () => (db.delete(db.abrechnungen)..where((a) => a.name.equals(name))).go(),
      );
      await tester.pumpAndSettle();
      await _tippe(tester, find.text('Speichern'));

      expect(find.text('Den einmaligen Posten gibt es nicht mehr.'), findsOneWidget);
      expect(find.textContaining('Bad state'), findsNothing);
      expect(find.text('Einmaligen Posten bearbeiten'), findsOneWidget);
      expect({for (final feld in eingaben.keys) feld: _inhalt(tester, feld)}, eingaben);
      expect(
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Speichern')).onPressed,
        isNotNull,
      );
      expect(
        tester.widget<TextButton>(find.widgetWithText(TextButton, 'Löschen')).onPressed,
        isNotNull,
      );
      // Noch einmal: wieder dieselbe Meldung, und nur einmal.
      await _tippe(tester, find.text('Speichern'));
      expect(find.text('Den einmaligen Posten gibt es nicht mehr.'), findsOneWidget);
      expect({for (final feld in eingaben.keys) feld: _inhalt(tester, feld)}, eingaben);
      final namen = [
        for (final a in (await tester.runAsync(() => db.select(db.abrechnungen).get()))!) a.name,
      ];
      expect(namen, isNot(contains('Kaltwasser neu')));
      expect(namen, isNot(contains(name)));

      // Abbrechen schließt ihn; der Fehler steht nicht mehr da.
      await _tippe(tester, find.text('Abbrechen'));
      expect(find.byType(Dialog), findsNothing);
      await beendeApp(tester);
    });
  });

  testWidgets('scheitert das Speichern, sagt es der große Dialog und lässt sich noch einmal '
      'speichern', (tester) async {
    final db = await starteApp(tester, uhr: _maerz, vorbereiten: _alleZustaende);
    await _oeffneJahresplan(tester);
    const name = 'Jahresabrechnung Kaltwasser';
    await _tippe(tester, find.text(name));
    await tester.enterText(_feld('Geplanter Betrag'), '140,00');
    await tester.runAsync(() => db.customStatement('CREATE TRIGGER sperre BEFORE UPDATE ON '
        "abrechnungen BEGIN SELECT RAISE(ABORT, 'gesperrt'); END"));
    await _tippe(tester, find.text('Speichern'));

    expect(tester.takeException(), isNull);
    final meldung = find.textContaining('Der einmalige Posten ließ sich nicht speichern. (');
    expect(meldung, findsOneWidget);
    expect(find.text('Einmaligen Posten bearbeiten'), findsOneWidget);
    expect(_inhalt(tester, 'Geplanter Betrag'), '140,00');

    await tester.runAsync(() => db.customStatement('DROP TRIGGER sperre'));
    await _tippe(tester, find.text('Speichern'));
    expect(find.byType(Dialog), findsNothing);
    expect((await _lies(tester, db, name)).betrag, -140);
    await beendeApp(tester);
  });

  testWidgets('scheitert das Löschen, sagt es der große Dialog, und der zweite Versuch gelingt',
      (tester) async {
    final db = await starteApp(tester, uhr: _maerz, vorbereiten: _alleZustaende);
    await _oeffneJahresplan(tester);
    const name = 'Jahresabrechnung Kaltwasser';
    final vorher = await _lies(tester, db, name);
    await _tippe(tester, find.text(name));
    await tester.enterText(_feld('Geplanter Betrag'), '140,00');
    await tester.runAsync(() => db.customStatement('CREATE TRIGGER sperre BEFORE DELETE ON '
        "abrechnungen BEGIN SELECT RAISE(ABORT, 'gesperrt'); END"));
    await _tippe(tester, find.text('Löschen'));
    await _tippe(tester, find.text('Löschen').last);

    expect(tester.takeException(), isNull);
    final meldung = find.textContaining('Der einmalige Posten ließ sich nicht löschen. (');
    expect(meldung, findsOneWidget);
    expect(
      tester.widget<Text>(meldung).data,
      allOf(startsWith('Der einmalige'), contains('gesperrt'), endsWith(')')),
    );
    expect(_farbe(tester, meldung), AppFarben.statusKritisch);
    expect(find.text('Einmaligen Posten bearbeiten'), findsOneWidget);
    expect(_inhalt(tester, 'Geplanter Betrag'), '140,00');
    for (final knopf in [
      find.widgetWithText(FilledButton, 'Speichern'),
      find.widgetWithText(TextButton, 'Abbrechen'),
      find.widgetWithText(TextButton, 'Löschen'),
    ]) {
      expect(tester.widget<ButtonStyleButton>(knopf).onPressed, isNotNull);
    }
    expect(await _lies(tester, db, name), vorher);

    // Schon ein Versuch, der an der Prüfung hängen bleibt, nimmt die Meldung weg.
    await tester.enterText(_feld('Bezeichnung'), '');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Pflichtfeld'), findsOneWidget);
    expect(meldung, findsNothing);

    await tester.runAsync(() => db.customStatement('DROP TRIGGER sperre'));
    await _tippe(tester, find.text('Löschen'));
    await _tippe(tester, find.text('Löschen').last);
    expect(find.byType(Dialog), findsNothing);
    expect(find.text(name), findsNothing);
    await beendeApp(tester);
  });

  group('Großer Dialog', () {
    Future<void> neu(WidgetTester tester) async {
      await _oeffneJahresplan(tester);
      await _tippe(tester, find.text('Neuer einmaliger Posten'));
    }

    Future<void> ausfuellen(WidgetTester tester, {String name = 'Wartung Heizung'}) async {
      await tester.enterText(_feld('Bezeichnung'), name);
      await tester.enterText(_feld('Geplanter Betrag'), '200');
      await tester.enterText(_feld('Fällig am'), '15.02.2027');
    }

    Future<void> speichern(WidgetTester tester) => _tippe(tester, find.text('Speichern'));

    Future<void> artWaehlen(WidgetTester tester, String art) async {
      await _tippe(tester, find.widgetWithText(DropdownButtonFormField<bool>, 'Art'));
      await _tippe(tester, find.text(art).last);
    }

    testWidgets('Felder, Art im Verhältnis 3 : 2, Hilfszeilen nach der Art', (tester) async {
      await starteApp(tester, uhr: _maerz, vorbereiten: _nurOffenAb);
      await neu(tester);

      final dialog = find.byType(Dialog);
      expect(find.descendant(of: dialog, matching: find.text('Neuer einmaliger Posten')),
          findsOneWidget);
      for (final name in [
        'Bezeichnung',
        'Art',
        'Geplanter Betrag',
        'Fällig am',
        'Im Plan berücksichtigen',
        'Quelle',
        'Bezahlt am',
        'Tatsächlicher Betrag',
      ]) {
        expect(
          find.descendant(of: dialog, matching: find.text(name)),
          findsOneWidget,
          reason: name,
        );
      }
      expect(find.text('Ausgabe / Nachzahlung'), findsOneWidget);
      expect(find.text('Bei einem Guthaben: Tag der Gutschrift'), findsOneWidget);
      expect(find.text('Leer: wie geplant. Kam Geld zurück: mit Minus'), findsOneWidget);

      final art = tester.getSize(find.widgetWithText(DropdownButtonFormField<bool>, 'Art')).width;
      final betrag = tester.getSize(_feld('Geplanter Betrag')).width;
      expect(art / betrag, closeTo(1.5, 0.01));
      // „Fällig am“ und „Im Plan berücksichtigen“ je zur Hälfte.
      final imPlan = find.widgetWithText(DropdownButtonFormField<bool>, 'Im Plan berücksichtigen');
      expect(
        tester.getSize(_feld('Fällig am')).width,
        closeTo(tester.getSize(imPlan).width, 0.5),
      );

      await _tippe(tester, find.widgetWithText(DropdownButtonFormField<bool>, 'Art'));
      expect(find.text('Einnahme / Guthaben'), findsWidgets);
      await _tippe(tester, find.text('Einnahme / Guthaben').last);
      expect(find.text('Leer: wie geplant. Musstest du zahlen: mit Minus'), findsOneWidget);
      expect(find.text('Leer: wie geplant. Kam Geld zurück: mit Minus'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('alle Pflichtfehler zugleich; nichts wird gespeichert', (tester) async {
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: _nurOffenAb);
      await neu(tester);
      await tester.enterText(_feld('Bezahlt am'), '3.13.');
      await tester.enterText(_feld('Tatsächlicher Betrag'), 'abc');
      await speichern(tester);

      expect(find.text('Pflichtfeld'), findsOneWidget);
      expect(find.text('Betrag angeben, z. B. 180,00'), findsNWidgets(2));
      expect(find.text('Bitte ein Datum angeben'), findsOneWidget);
      expect(find.text('Datum als TT.MM.JJJJ'), findsOneWidget);

      await tester.enterText(_feld('Geplanter Betrag'), '0');
      await speichern(tester);
      expect(find.text('Betrag muss größer als 0 sein'), findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);
      expect((await tester.runAsync(() => db.select(db.abrechnungen).get()))!, isEmpty);
      await beendeApp(tester);
    });

    testWidgets('ein tatsächlicher Betrag ohne Datum ist ein Fehler', (tester) async {
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: _nurOffenAb);
      await neu(tester);
      await ausfuellen(tester);
      await tester.enterText(_feld('Tatsächlicher Betrag'), '220');
      await speichern(tester);

      expect(find.text('Zum tatsächlichen Betrag gehört ein Datum'), findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);
      expect((await tester.runAsync(() => db.select(db.abrechnungen).get()))!, isEmpty);
      await beendeApp(tester);
    });

    testWidgets('ein zu großer Betrag ist ein Feldfehler und sperrt den Dialog nicht',
        (tester) async {
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: _nurOffenAb);
      await neu(tester);
      await ausfuellen(tester);
      await tester.enterText(_feld('Bezahlt am'), '01.03.2027');
      for (final zahl in ['1${'0' * 15}', '9' * 307, '9' * 320]) {
        await tester.enterText(_feld('Geplanter Betrag'), zahl);
        await tester.enterText(_feld('Tatsächlicher Betrag'), zahl);
        await speichern(tester);
        expect(tester.takeException(), isNull);
        expect(find.text('Die Zahl ist zu groß'), findsNWidgets(2));
        expect(find.byType(Dialog), findsOneWidget);
      }
      expect((await tester.runAsync(() => db.select(db.abrechnungen).get()))!, isEmpty);
      // Gesperrt ist nichts: Mit brauchbaren Beträgen wird gespeichert.
      await tester.enterText(_feld('Geplanter Betrag'), '999.999.999.999.999');
      await tester.enterText(_feld('Tatsächlicher Betrag'), '220');
      await speichern(tester);
      expect(find.byType(Dialog), findsNothing);
      expect(await _haken(tester, db, 'Wartung Heizung'), ('01.03.2027', -220.0));
      await beendeApp(tester);
    });

    testWidgets('„Bezahlt am“ nach dem Stichtag ist ein Fehler, am Stichtag gespeichert',
        (tester) async {
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: _nurOffenAb);
      await neu(tester);
      await ausfuellen(tester);
      await tester.enterText(_feld('Bezahlt am'), '04.03.2027');
      await speichern(tester);
      expect(find.text('Das Datum liegt in der Zukunft'), findsOneWidget);
      expect((await tester.runAsync(() => db.select(db.abrechnungen).get()))!, isEmpty);

      await tester.enterText(_feld('Bezahlt am'), '03.03.2027');
      await speichern(tester);
      expect(find.byType(Dialog), findsNothing);
      // Nur ein Datum: wie geplant.
      expect(await _haken(tester, db, 'Wartung Heizung'), ('03.03.2027', null));
      await beendeApp(tester);
    });

    /// Füllt den Dialog vor Mitternacht mit „Bezahlt am“ [eingabe], lässt die
    /// Uhr über Mitternacht laufen und speichert dann ohne neue Eingabe.
    Future<AppDatenbank> ueberMitternacht(WidgetTester tester, String eingabe) async {
      var jetzt = DateTime(2027, 3, 3, 23, 59, 30);
      final db = await starteApp(tester, uhr: () => jetzt, vorbereiten: _nurOffenAb);
      await neu(tester);
      await ausfuellen(tester);
      await tester.enterText(_feld('Bezahlt am'), eingabe);
      await tester.pumpAndSettle();

      jetzt = DateTime(2027, 3, 4, 0, 0, 1);
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      await speichern(tester);
      return db;
    }

    testWidgets('vor Mitternacht „morgen“ eingetragen, danach ohne neue Eingabe gespeichert',
        (tester) async {
      final db = await ueberMitternacht(tester, '04.03.2027');
      expect(find.text('Das Datum liegt in der Zukunft'), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      expect(await _haken(tester, db, 'Wartung Heizung'), ('04.03.2027', null));
      await beendeApp(tester);
    });

    testWidgets('vor Mitternacht „übermorgen“ eingetragen: auch am neuen Tag ein Fehler',
        (tester) async {
      final db = await ueberMitternacht(tester, '05.03.2027');
      expect(find.text('Das Datum liegt in der Zukunft'), findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);
      expect((await tester.runAsync(() => db.select(db.abrechnungen).get()))!, isEmpty);
      await beendeApp(tester);
    });

    testWidgets('am 02.01.2027 ist „31.12.“ das Vorjahr, und der Hinweis nennt beide Pläne',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: () => DateTime(2027, 1, 2, 9),
        vorbereiten: (db) => _offenAb(db, '2026-12-20'),
      );
      await neu(tester);
      await ausfuellen(tester);
      await tester.enterText(_feld('Bezahlt am'), '31.12.');
      await tester.pumpAndSettle();
      expect(find.text('Zählt im Plan 2026 statt 2027'), findsOneWidget);
      await speichern(tester);
      expect(find.byType(Dialog), findsNothing);
      expect(await _haken(tester, db, 'Wartung Heizung'), ('31.12.2026', null));
      await beendeApp(tester);
    });

    testWidgets('eine neue Fälligkeit in einem anderen Jahr bringt den Hinweis „Zählt im Plan …“',
        (tester) async {
      await starteApp(tester, uhr: _maerz, vorbereiten: _alleZustaende);
      await _oeffneJahresplan(tester);
      await _tippe(tester, find.text('Jahresabrechnung Gas Heizung'));
      const gutschrift = 'Bei einem Guthaben: Tag der Gutschrift';
      expect(find.text(gutschrift), findsOneWidget);

      await tester.enterText(_feld('Fällig am'), '15.12.2026');
      await tester.pumpAndSettle();
      expect(find.text('Zählt im Plan 2027 statt 2026'), findsOneWidget);
      expect(find.text(gutschrift), findsNothing);

      await tester.enterText(_feld('Fällig am'), '15.02.2027');
      await tester.pumpAndSettle();
      expect(find.textContaining('Zählt im Plan'), findsNothing);
      expect(find.text(gutschrift), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      await beendeApp(tester);
    });

    testWidgets('der tatsächliche Betrag folgt der Art; ein Minus ist die Gegenrichtung',
        (tester) async {
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: _nurOffenAb);
      await neu(tester);
      await ausfuellen(tester);
      await tester.enterText(_feld('Bezahlt am'), '01.03.2027');
      await tester.enterText(_feld('Tatsächlicher Betrag'), '220');
      await speichern(tester);
      expect(await _haken(tester, db, 'Wartung Heizung'), ('01.03.2027', -220.0));

      await _tippe(tester, find.text('Wartung Heizung'));
      expect(find.text('Einmaligen Posten bearbeiten'), findsOneWidget);
      expect(_inhalt(tester, 'Bezahlt am'), '01.03.2027');
      expect(_inhalt(tester, 'Tatsächlicher Betrag'), '220,00');
      await tester.enterText(_feld('Tatsächlicher Betrag'), '-30');
      await speichern(tester);
      expect(await _haken(tester, db, 'Wartung Heizung'), ('01.03.2027', 30.0));

      await _tippe(tester, find.text('Wartung Heizung'));
      expect(_inhalt(tester, 'Tatsächlicher Betrag'), '-30,00');
      await tester.enterText(_feld('Tatsächlicher Betrag'), '0');
      await speichern(tester);
      final ist = (await _haken(tester, db, 'Wartung Heizung')).$2;
      expect(ist, 0);
      expect(ist!.isNegative, isFalse);
      expect(_inZeile('Wartung Heizung', find.text(_e('0,00'))), findsOneWidget);
      await _tippe(tester, find.text('Wartung Heizung'));
      expect(_inhalt(tester, 'Tatsächlicher Betrag'), '0,00');
      await _tippe(tester, find.text('Abbrechen'));

      // Ein Guthaben: positiv.
      await _tippe(tester, find.text('Neuer einmaliger Posten'));
      await ausfuellen(tester, name: 'Steuererstattung');
      await artWaehlen(tester, 'Einnahme / Guthaben');
      await tester.enterText(_feld('Bezahlt am'), '01.03.2027');
      await tester.enterText(_feld('Tatsächlicher Betrag'), '130');
      await speichern(tester);
      expect(await _haken(tester, db, 'Steuererstattung'), ('01.03.2027', 130.0));
      expect((await _lies(tester, db, 'Steuererstattung')).betrag, 200);
      await beendeApp(tester);
    });

    testWidgets('beide Felder leeren nimmt den Haken zurück; mit Betrag erst nach Rückfrage',
        (tester) async {
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: _alleZustaende);
      await _oeffneJahresplan(tester);
      const gas = 'Jahresabrechnung Gas Heizung';

      Future<void> leeren(String name) async {
        await _tippe(tester, find.text(name));
        await tester.enterText(_feld('Bezahlt am'), '');
        await tester.enterText(_feld('Tatsächlicher Betrag'), '');
        await speichern(tester);
      }

      await leeren(gas);
      expect(find.text('Haken zurücknehmen?'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen').last);
      // Der Dialog bleibt offen, nichts ist gespeichert.
      expect(find.text('Einmaligen Posten bearbeiten'), findsOneWidget);
      expect(await _haken(tester, db, gas), ('20.02.2027', -180.0));

      await speichern(tester);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Zurücknehmen'));
      expect(find.byType(Dialog), findsNothing);
      expect(await _haken(tester, db, gas), (null, null));

      // Ohne abweichenden Betrag ohne Rückfrage.
      await leeren('Rundfunkbeitrag Nachzahlung');
      expect(find.text('Haken zurücknehmen?'), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      expect(await _haken(tester, db, 'Rundfunkbeitrag Nachzahlung'), (null, null));
      await beendeApp(tester);
    });

    testWidgets('„Löschen“ fragt mit dem neuen Wortlaut nach', (tester) async {
      await starteApp(tester, uhr: _maerz, vorbereiten: _alleZustaende);
      await _oeffneJahresplan(tester);
      await _tippe(tester, find.text('Jahresabrechnung Kaltwasser'));
      await _tippe(tester, find.text('Löschen'));

      expect(find.text('Einmaligen Posten löschen?'), findsOneWidget);
      expect(
        find.text('„Jahresabrechnung Kaltwasser“ wird gelöscht und zählt dann nicht mehr im '
            'Plan. Soll er nur vorübergehend nicht zählen, stelle „Im Plan berücksichtigen“ auf '
            'Nein.'),
        findsOneWidget,
      );
      await _tippe(tester, find.text('Abbrechen').last);
      await beendeApp(tester);
    });
  });

  testWidgets('die Erklärung der Prognose nennt den überfälligen Posten im laufenden Monat',
      (tester) async {
    await starteApp(tester, uhr: () => DateTime(2027, 2, 10, 8), vorbereiten: (db) async {
      await db.setzeEinstellung(Einstellung.anfangssaldo, '2000');
      await _offenAb(db, '2026-12-01');
      // Das Konto aus der Umstellung mit Anfangsstand: Der Januar hat eine Summe.
      await (db.update(db.konten)..where((k) => k.bestand.equals(true))).write(KontenCompanion(
        name: const Value('Giro'),
        anfangsstand: const Value(2000),
        anfangsstandAm: Value(_tag(2027, 1, 1)),
      ));
      await _posten(db, 'Zahnarzt Eigenanteil', _tag(2027, 1, 15), -300);
    });
    await _oeffneJahresplan(tester);

    const bisJanuar = 'Bis Ende Januar die Summe deiner Konten (rechnerisch, Kreditkarte als '
        'Minus), danach fortgeschrieben mit dem Plan: Saldo plus Ausgaben auf eigene Konten.';
    expect(
      _erklaerung(tester, 'Kontostand (Prognose)'),
      '$bisJanuar Im Februar zählt außerdem ein überfälliger einmaliger Posten mit '
      '(${_e('-300,00')}).',
    );

    // Abgehakt zählt er im Monat der Zahlung; der Satz entfällt.
    await _tippe(tester, _inZeile('Zahnarzt Eigenanteil', find.byTooltip('Abhaken')));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_erklaerung(tester, 'Kontostand (Prognose)'), bisJanuar);
    await beendeApp(tester);
  });

  group('1100 × 700', () {
    Future<void> klein(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
    }

    testWidgets('bei normaler Schrift ist jede Zeile der Liste 48 hoch', (tester) async {
      await starteApp(tester, uhr: _maerz, vorbereiten: _alleZustaende);
      await klein(tester);
      await _oeffneJahresplan(tester);
      // Mit und ohne Quelle unter dem Namen.
      for (final name in ['Jahresabrechnung Kaltwasser', 'Müllgebühren']) {
        expect(tester.getSize(_zeile(name)).height, 48, reason: name);
      }
      await beendeApp(tester);
    });

    testWidgets('die Liste rollt waagrecht, nichts läuft über', (tester) async {
      await starteApp(tester, uhr: _maerz, vorbereiten: _alleZustaende);
      await klein(tester);
      await _oeffneJahresplan(tester);
      await tester.ensureVisible(find.text('Frühere anzeigen (2, davon 1 überfällig)'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final rollen = tester
          .state<ScrollableState>(
            find
                .ancestor(of: find.text('Einmaliger Posten'), matching: find.byType(Scrollable))
                .first,
          )
          .position;
      expect(rollen.axis, Axis.horizontal);
      expect(rollen.maxScrollExtent, greaterThan(0));
      await beendeApp(tester);
    });

    testWidgets('Beträge ab einer Million stehen einzeilig und rechtsbündig in ihrer Spalte',
        (tester) async {
      await starteApp(tester, uhr: _maerz, vorbereiten: (db) async {
        await _offenAb(db, '2026-12-20');
        await _posten(db, 'Hauskauf', _tag(2027, 2, 25), -1234567.89,
            bezahltAm: _tag(2027, 2, 26), istBetrag: -4691246.78);
      });
      await klein(tester);
      await _oeffneJahresplan(tester);
      expect(tester.takeException(), isNull);

      for (final betrag in ['-1.234.567,89', '-4.691.246,78', '-3.456.678,89']) {
        final text = _inZeile('Hauskauf', find.text(_e(betrag)));
        _erwarteInSpalte(tester, text, breite: 100, rechts: true, reason: betrag);
        // Einzeilig: Eine Zeile ist bei normaler Schrift höchstens 20 hoch.
        expect(tester.getRect(text).height, lessThanOrEqualTo(20.5), reason: betrag);
      }
      await beendeApp(tester);
    });

    testWidgets('bei Textgröße 1,5 zeigt die Liste Name, Quelle, Datum, Beträge und Chips ganz',
        (tester) async {
      _schrift(tester, 1.5);
      await starteApp(tester, uhr: _maerz, vorbereiten: (db) async {
        await _alleZustaende(db);
        // Vierstellig passen Ist und Abweichung nur kleiner in ihre Spalte.
        await _posten(db, 'Dachreparatur', _tag(2027, 2, 25), -9000,
            quelle: 'Angebot', bezahltAm: _tag(2027, 2, 26), istBetrag: -7654.32);
      });
      await klein(tester);
      await _oeffneJahresplan(tester);
      await _tippe(tester, find.text('Frühere anzeigen (2, davon 1 überfällig)'));
      expect(tester.takeException(), isNull);

      for (final (name, quelle, texte) in [
        ('Jahresabrechnung Kaltwasser', 'Blatt Zähler', ['15.02.2027', _e('-131,31')]),
        ('Jahresabrechnung Gas Heizung', 'Blatt Zähler', [_e('-180,00'), _e('-12,43')]),
        ('Einkommensteuer 2026', 'Blatt Steuer', ['30.06.2027', _e('+4.621,25')]),
        ('Dachreparatur', 'Angebot', [_e('-9.000,00'), _e('-7.654,32'), _e('+1.345,68')]),
      ]) {
        final zeile = tester.getRect(_zeile(name));
        expect(zeile.height, 72, reason: name);
        for (final text in [name, quelle, ...texte]) {
          final stelle = tester.getRect(_inZeile(name, find.text(text)));
          expect(stelle.top, greaterThanOrEqualTo(zeile.top), reason: text);
          expect(stelle.bottom, lessThanOrEqualTo(zeile.bottom), reason: text);
          // Einzeilig: Eine Zeile ist bei dieser Schrift höchstens 30 hoch.
          expect(stelle.height, lessThanOrEqualTo(30.5), reason: text);
        }
        // Und in der Breite: kleiner, statt über die Nachbarspalte zu laufen.
        for (final text in texte) {
          final betrag = text.endsWith('€');
          _erwarteInSpalte(
            tester,
            _inZeile(name, find.text(text)),
            breite: betrag ? 100 : 92,
            rechts: betrag,
            reason: text,
          );
        }
      }
      for (final chip in ['Überfällig', 'Vergangen', 'Bezahlt', 'Offen', 'Ja', 'Nein']) {
        final texte = find.descendant(of: find.byType(StatusChip), matching: find.text(chip));
        expect(texte, findsWidgets, reason: chip);
        expect(_gekuerzt(tester, texte.first), isFalse, reason: chip);
        _erwarteInSpalte(
          tester,
          find.ancestor(of: texte.first, matching: find.byType(StatusChip)),
          breite: chip == 'Ja' || chip == 'Nein' ? 64 : 110,
          reason: chip,
        );
      }
      await beendeApp(tester);
    });

    for (final (faktor, groesse) in [(1.25, '1,25'), (1.5, '1,5')]) {
      testWidgets('bei Textgröße $groesse stehen Hilfs- und Fehlerzeilen beider Dialoge ganz da',
          (tester) async {
        _schrift(tester, faktor);
        final db = await starteApp(tester, uhr: _maerz, vorbereiten: _alleZustaende);
        await klein(tester);
        await _oeffneJahresplan(tester);

        void ganz(String text) {
          expect(find.text(text), findsWidgets, reason: text);
          for (var i = 0; i < find.text(text).evaluate().length; i++) {
            expect(_gekuerzt(tester, find.text(text).at(i)), isFalse, reason: text);
          }
        }

        const nachzahlung = 'Leer: wie geplant. Kam Geld zurück: mit Minus';
        const guthaben = 'Leer: wie geplant. Musstest du zahlen: mit Minus';
        const gutschrift = 'Bei einem Guthaben: Tag der Gutschrift';
        for (final (name, hilfe) in [
          ('Jahresabrechnung Kaltwasser', nachzahlung),
          ('Einkommensteuer 2026', guthaben),
        ]) {
          // Der kleine Dialog.
          await _zeigeAusTerminliste(tester, db, name);
          ganz(hilfe);
          ganz(gutschrift);
          await tester.enterText(_feld('Bezahlt am'), '05.03.2027');
          await tester.enterText(_feld('Tatsächlicher Betrag'), 'abc');
          await _tippe(tester, find.text('Abhaken'));
          ganz('Das Datum liegt in der Zukunft');
          ganz('Betrag angeben, z. B. 180,00');
          await _tippe(tester, find.text('Abbrechen'));

          // Der große Dialog.
          await _tippe(tester, find.text(name));
          ganz(hilfe);
          ganz(gutschrift);
          await tester.enterText(_feld('Geplanter Betrag'), 'abc');
          await tester.enterText(_feld('Tatsächlicher Betrag'), 'abc');
          await _tippe(tester, find.text('Speichern'));
          ganz('Zum tatsächlichen Betrag gehört ein Datum');
          ganz('Betrag angeben, z. B. 180,00');
          await _tippe(tester, find.text('Abbrechen'));
        }
        expect(tester.takeException(), isNull);
        await beendeApp(tester);
      });
    }

    /// Ob die Fehlerzeile [text] ganz im sichtbaren Teil des Dialogs steht und
    /// der Dialog dafür gerollt ist.
    void insBildGerollt(WidgetTester tester, String text) {
      final inhalt =
          find.descendant(of: find.byType(Dialog), matching: find.byType(SingleChildScrollView));
      final rollen = tester.state<ScrollableState>(
        find.descendant(of: inhalt, matching: find.byType(Scrollable)).first,
      );
      expect(rollen.position.pixels, greaterThan(0));
      final zeile = tester.getRect(find.text(text));
      final sichtbar = tester.getRect(inhalt);
      expect(zeile.top, greaterThanOrEqualTo(sichtbar.top));
      expect(zeile.bottom, lessThanOrEqualTo(sichtbar.bottom));
    }

    testWidgets('bei Textgröße 1,5 rollt der große Dialog zur Fehlerzeile', (tester) async {
      _schrift(tester, 1.5);
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: _alleZustaende);
      await klein(tester);
      await _oeffneJahresplan(tester);
      const name = 'Jahresabrechnung Kaltwasser';
      await _tippe(tester, find.text(name));
      await tester.runAsync(
        () => (db.delete(db.abrechnungen)..where((a) => a.name.equals(name))).go(),
      );
      await tester.pumpAndSettle();
      await tester.enterText(_feld('Bezeichnung'), 'Kaltwasser neu');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      insBildGerollt(tester, 'Den einmaligen Posten gibt es nicht mehr.');
      await beendeApp(tester);
    });

    testWidgets('bei Textgröße 1,5 rollt der große Dialog nach gescheitertem Löschen zur '
        'Fehlerzeile', (tester) async {
      _schrift(tester, 1.5);
      final db = await starteApp(tester, uhr: _maerz, vorbereiten: _alleZustaende);
      await klein(tester);
      await _oeffneJahresplan(tester);
      await _tippe(tester, find.text('Jahresabrechnung Kaltwasser'));
      await tester.runAsync(() => db.customStatement('CREATE TRIGGER sperre BEFORE DELETE ON '
          "abrechnungen BEGIN SELECT RAISE(ABORT, 'gesperrt'); END"));
      await _tippe(tester, find.text('Löschen'));
      await _tippe(tester, find.text('Löschen').last);

      final zeile = find.textContaining('Der einmalige Posten ließ sich nicht löschen. (');
      insBildGerollt(tester, tester.widget<Text>(zeile).data!);
      await beendeApp(tester);
    });

    testWidgets('bei Textgröße 1,5 rollt der große Dialog im niedrigen Fenster zur leeren '
        'Bezeichnung',
        (tester) async {
      _schrift(tester, 1.5);
      await starteApp(tester, uhr: _maerz, vorbereiten: _alleZustaende);
      await klein(tester);
      await _oeffneJahresplan(tester);
      await _tippe(tester, find.text('Jahresabrechnung Kaltwasser'));
      await tester.enterText(_feld('Bezeichnung'), '');
      tester.view.physicalSize = const Size(1100, 460);
      await tester.pumpAndSettle();
      final inhalt = find
          .descendant(of: find.byType(Dialog), matching: find.byType(SingleChildScrollView))
          .first;
      await tester.ensureVisible(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(_feld('Bezeichnung')).top,
        lessThan(tester.getRect(inhalt).top),
      );
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();

      final sichtbar = tester.getRect(inhalt);
      expect(tester.getRect(_feld('Bezeichnung')).top, greaterThanOrEqualTo(sichtbar.top));
      expect(tester.getRect(find.text('Pflichtfeld')).bottom,
          lessThanOrEqualTo(sichtbar.bottom));
      await beendeApp(tester);
    });

    testWidgets('bei Textgröße 1,5 rollt der Dialog „Abhaken“ mit einem sehr langen Namen zur '
        'Fehlerzeile', (tester) async {
      _schrift(tester, 1.5);
      final name = 'Nachzahlung Hausverwaltung ' * 11;
      final grund = 'Die Datenbank ist gesperrt, ein anderes Programm benutzt sie. ' * 2;
      final db = await starteApp(
        tester,
        uhr: _maerz,
        vorbereiten: (db) async {
          await _offenAb(db, '2026-12-20');
          await _posten(db, name, _tag(2027, 2, 15), -131.31);
        },
        ueberschreiben: _stoerung(abhaken: true, fehler: _Gesperrt(grund)),
      );
      await klein(tester);
      await _oeffneJahresplan(tester);
      await _zeigeAusTerminliste(tester, db, name);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      insBildGerollt(tester, 'Der Haken ließ sich nicht speichern. ($grund)');
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('der große Dialog mit allen Pflichtfehlern passt', (tester) async {
      await starteApp(tester, uhr: _maerz, vorbereiten: _nurOffenAb);
      await klein(tester);
      await _oeffneJahresplan(tester);
      await _tippe(tester, find.text('Neuer einmaliger Posten'));
      await tester.enterText(_feld('Bezahlt am'), '3.13.');
      await tester.enterText(_feld('Tatsächlicher Betrag'), 'abc');
      await _tippe(tester, find.text('Speichern'));

      expect(find.text('Pflichtfeld'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.text('Speichern')).bottom, lessThanOrEqualTo(700));
      expect(
        tester.getRect(find.text('Neuer einmaliger Posten').last).top,
        greaterThanOrEqualTo(0),
      );
      await beendeApp(tester);
    });

    testWidgets('der kleine Dialog mit Fehlern und Fehlerzeile passt', (tester) async {
      final db = await starteApp(
        tester,
        uhr: _maerz,
        vorbereiten: _alleZustaende,
        ueberschreiben: _stoerung(zuruecknehmen: true),
      );
      await klein(tester);
      await _oeffneJahresplan(tester);
      await _zeigeAusTerminliste(tester, db, 'Jahresabrechnung Gas Heizung');
      await tester.enterText(_feld('Bezahlt am'), '3.13.');
      await tester.enterText(_feld('Tatsächlicher Betrag'), 'abc');
      await _tippe(tester, find.text('Speichern'));
      await _tippe(tester, find.widgetWithText(TextButton, 'Zurücknehmen'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Zurücknehmen'));

      expect(find.text('Datum als TT.MM.JJJJ'), findsOneWidget);
      expect(find.text('Der Haken ließ sich nicht zurücknehmen. ($_gesperrt)'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.text('Speichern')).bottom, lessThanOrEqualTo(700));
      await beendeApp(tester);
    });
  });
}
