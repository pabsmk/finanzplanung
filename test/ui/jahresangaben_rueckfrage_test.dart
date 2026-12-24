// Die Rückfrage, welche Jahre ihre bisherigen Angaben behalten.
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/jahresangaben.dart';
import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/steuer/jahresangaben_rueckfrage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _titel = 'Sollen frühere Jahre die bisherigen Angaben behalten?';
const _text = 'Für diese Jahre gibt es schon Daten zur Steuer. Angekreuzte Jahre rechnen weiter '
    'mit den bisherigen Angaben, die übrigen ab jetzt mit den neuen.';
const _schluss = 'Rente und Versicherungscheck rechnen immer mit den neuen Angaben.';
const _bisher = 'bisher: gemeinsame Erklärung · 1 Kind · Markus: Arbeitnehmer, Kirchensteuer · '
    'Petra: Rentner, keine Kirchensteuer';

Jahresangaben _angaben({Steuerform form = Steuerform.zusammen, int kinder = 1}) => Jahresangaben(
      form: form,
      kinder: kinder,
      status1: 'Arbeitnehmer',
      status2: 'Rentner',
      kirche1: true,
      kirche2: false,
    );

BetroffenesJahr _jahr(int jahr, {bool gesperrt = false, Jahresangaben? bisher}) =>
    (jahr: jahr, bisher: bisher ?? _angaben(), gesperrt: gesperrt);

typedef _Antwort = Future<Map<int, Festhalteauftrag>?>;

/// Öffnet die Rückfrage im kleinsten Fenster. Die Antwort steckt in einer Liste,
/// damit das Warten hier nicht auf sie wartet.
Future<List<_Antwort>> _zeige(
  WidgetTester tester,
  List<BetroffenesJahr> jahre, {
  int laufendesJahr = 2026,
  Set<int> keineErklaerung = const {},
  double schriftgroesse = 1,
}) async {
  tester.view.physicalSize = const Size(1100, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: appThema(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(schriftgroesse)),
      child: child!,
    ),
    home: const Scaffold(body: Text('Seite dahinter')),
  ));
  final antwort = jahresangabenRueckfrage(
    tester.element(find.text('Seite dahinter')),
    jahre: jahre,
    laufendesJahr: laufendesJahr,
    namen: ('Markus', 'Petra'),
    keineErklaerung: keineErklaerung,
  );
  await tester.pumpAndSettle();
  return [antwort];
}

Finder _kachel(String titel) => find.widgetWithText(CheckboxListTile, titel);

bool? _an(WidgetTester tester, String titel) =>
    tester.widget<CheckboxListTile>(_kachel(titel)).value;

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

final _speichern = find.widgetWithText(FilledButton, 'Speichern');
final _abbrechen = find.widgetWithText(TextButton, 'Abbrechen');

void main() {
  testWidgets('vergangene Jahre sind angekreuzt, das laufende nicht', (tester) async {
    final antwort = await _zeige(tester, [_jahr(2024), _jahr(2025), _jahr(2026)]);
    expect(find.text(_titel), findsOneWidget);
    expect(find.text(_text), findsOneWidget);
    expect(find.text(_schluss), findsOneWidget);
    expect(find.text(_bisher), findsNWidgets(3));
    expect(_an(tester, '2024'), isTrue);
    expect(_an(tester, '2025'), isTrue);
    expect(_an(tester, '2026 (laufendes Jahr)'), isFalse);
    // So breit wie die übrigen Rückfragen, obwohl der Titel länger ist.
    final flaeche =
        find.descendant(of: find.byType(AlertDialog), matching: find.byType(Material)).first;
    expect(tester.getSize(flaeche).width, 480);
    // „Abbrechen“ steht links von „Speichern“.
    expect(tester.getTopRight(_abbrechen).dx, lessThan(tester.getTopLeft(_speichern).dx));

    await _tippe(tester, _speichern);
    final auftraege = (await antwort.single)!;
    expect(auftraege.keys, [2024, 2025]);
    expect(auftraege.values.map((a) => a.herkunft), ['bewusst', 'bewusst']);
  });

  testWidgets('die Antwort trägt je Jahr die bisherigen Angaben und die Herkunft',
      (tester) async {
    final a2023 = _angaben(kinder: 3);
    final a2024 = _angaben(form: Steuerform.einzeln);
    final a2025 = _angaben(form: Steuerform.unverheiratet, kinder: 0);
    final a2026 = _angaben(form: Steuerform.allein, kinder: 2);
    final antwort = await _zeige(tester, [
      _jahr(2023, gesperrt: true, bisher: a2023),
      _jahr(2024, bisher: a2024),
      _jahr(2025, bisher: a2025),
      _jahr(2026, bisher: a2026),
    ]);
    expect(
      find.text('bisher: eine Person · 2 Kinder · Markus: Arbeitnehmer, Kirchensteuer'),
      findsOneWidget,
    );
    await _tippe(tester, _kachel('2024'));
    expect(_an(tester, '2024'), isFalse);
    await _tippe(tester, _kachel('2026 (laufendes Jahr)'));
    expect(_an(tester, '2026 (laufendes Jahr)'), isTrue);
    await _tippe(tester, _speichern);

    final auftraege = (await antwort.single)!;
    expect(auftraege.keys, [2023, 2025, 2026]);
    expect(auftraege[2023]!.angaben, same(a2023));
    expect(auftraege[2023]!.herkunft, 'abgabe');
    expect(auftraege[2025]!.angaben, same(a2025));
    expect(auftraege[2025]!.herkunft, 'bewusst');
    expect(auftraege[2026]!.angaben, same(a2026));
    expect(auftraege[2026]!.herkunft, 'bewusst');
  });

  testWidgets('steht nur das laufende Jahr da, nennt der Titel es', (tester) async {
    final antwort = await _zeige(tester, [_jahr(2026)]);
    expect(find.text('Soll 2026 die bisherigen Angaben behalten?'), findsOneWidget);
    expect(find.text(_titel), findsNothing);
    // Nichts angekreuzt: gespeichert, aber kein Jahr festgehalten.
    await _tippe(tester, _speichern);
    expect(await antwort.single, isEmpty);
  });

  testWidgets('Vorbelegung und Titel richten sich nach dem übergebenen laufenden Jahr',
      (tester) async {
    final antwort = await _zeige(
      tester,
      [for (var jahr = 2024; jahr <= 2027; jahr++) _jahr(jahr)],
      laufendesJahr: 2027,
    );
    expect(find.text(_titel), findsOneWidget);
    for (final titel in ['2024', '2025', '2026']) {
      expect(_an(tester, titel), isTrue, reason: titel);
    }
    expect(_an(tester, '2027 (laufendes Jahr)'), isFalse);
    await _tippe(tester, _speichern);
    expect((await antwort.single)!.keys, [2024, 2025, 2026]);

    await _zeige(tester, [_jahr(2027)], laufendesJahr: 2027);
    expect(find.text('Soll 2027 die bisherigen Angaben behalten?'), findsOneWidget);
    await _tippe(tester, _abbrechen);

    // Ein einzelnes vergangenes Jahr bekommt den allgemeinen Titel.
    await _zeige(tester, [_jahr(2026)], laufendesJahr: 2027);
    expect(find.text(_titel), findsOneWidget);
    expect(_an(tester, '2026'), isTrue);
    await _tippe(tester, _abbrechen);
  });

  testWidgets('beim gesperrten laufenden Jahr steht der Grund der Sperre', (tester) async {
    final antwort = await _zeige(tester, [_jahr(2025), _jahr(2026, gesperrt: true)]);
    expect(find.text(_titel), findsOneWidget);
    expect(find.text('2026 (laufendes Jahr)'), findsNothing);
    await _tippe(tester, _kachel('2026 (schon abgegeben)'));
    expect(_an(tester, '2026 (schon abgegeben)'), isTrue);
    await _tippe(tester, _speichern);
    final auftraege = (await antwort.single)!;
    expect(auftraege.keys, [2025, 2026]);
    expect(auftraege.values.map((a) => a.herkunft), ['bewusst', 'abgabe']);
  });

  testWidgets('ein gesperrtes Jahr bleibt angekreuzt und sagt, warum', (tester) async {
    final antwort = await _zeige(
      tester,
      [_jahr(2024, gesperrt: true), _jahr(2025, gesperrt: true), _jahr(2026)],
      keineErklaerung: {2024},
    );
    expect(find.text(_titel), findsOneWidget);
    // Ohne Erklärung gab es keine Abgabe, auf die sich der Satz berufen könnte.
    Finder unterzeile(String titel, String text) =>
        find.descendant(of: _kachel(titel), matching: find.text(text));
    expect(unterzeile('2024 (keine Erklärung)', 'bleibt wie festgehalten · $_bisher'),
        findsOneWidget);
    expect(unterzeile('2025 (schon abgegeben)', 'bleibt wie bei der Abgabe · $_bisher'),
        findsOneWidget);
    expect(find.text(_bisher), findsOneWidget);
    Color? farbe(String titel) => tester.widget<Text>(find.text(titel)).style?.color;
    expect(farbe('2026 (laufendes Jahr)'), AppFarben.textPrimaer);
    for (final titel in ['2024 (keine Erklärung)', '2025 (schon abgegeben)']) {
      expect(farbe(titel), appThema().disabledColor);
      expect(tester.widget<CheckboxListTile>(_kachel(titel)).onChanged, isNull);
      await _tippe(tester, _kachel(titel));
      expect(_an(tester, titel), isTrue);
    }
    await _tippe(tester, _speichern);
    final auftraege = (await antwort.single)!;
    expect(auftraege.keys, [2024, 2025]);
    expect(auftraege.values.map((a) => a.herkunft), ['abgabe', 'abgabe']);
  });

  testWidgets('ohne Jahre oder nur mit gesperrten kommt die Antwort ohne Dialog',
      (tester) async {
    final leer = await _zeige(tester, const []);
    expect(find.byType(AlertDialog), findsNothing);
    expect(await leer.single, isEmpty);

    final angaben = _angaben(kinder: 2);
    final gesperrt = await _zeige(tester, [
      _jahr(2025, gesperrt: true, bisher: angaben),
      _jahr(2026, gesperrt: true),
    ]);
    expect(find.byType(AlertDialog), findsNothing);
    final auftraege = (await gesperrt.single)!;
    expect(auftraege.keys, [2025, 2026]);
    expect(auftraege[2025]!.angaben, same(angaben));
    expect(auftraege.values.map((a) => a.herkunft), ['abgabe', 'abgabe']);
  });

  testWidgets('„Abbrechen“, Escape und ein Klick daneben liefern nichts', (tester) async {
    final jahre = [_jahr(2024, gesperrt: true), _jahr(2025)];
    final geklickt = await _zeige(tester, jahre);
    await _tippe(tester, _abbrechen);
    expect(find.byType(AlertDialog), findsNothing);
    expect(await geklickt.single, isNull);

    final escape = await _zeige(tester, jahre);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(await escape.single, isNull);

    final daneben = await _zeige(tester, jahre);
    await tester.tapAt(const Offset(10, 350));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(await daneben.single, isNull);
  });

  testWidgets('die Eingabetaste bestätigt nichts', (tester) async {
    final antwort = await _zeige(tester, [_jahr(2025), _jahr(2026)]);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text(_titel), findsOneWidget);
    expect(_an(tester, '2025'), isTrue);
    expect(_an(tester, '2026 (laufendes Jahr)'), isFalse);
    await _tippe(tester, _abbrechen);
    expect(await antwort.single, isNull);
  });

  testWidgets('mit der Tabulatortaste geht es in Lesereihenfolge durch die Rückfrage',
      (tester) async {
    await _zeige(tester, [_jahr(2024, gesperrt: true), _jahr(2025), _jahr(2026)]);
    bool imFokus(Finder ziel) {
      final fokus = FocusManager.instance.primaryFocus!.context!;
      return find
          .descendant(of: ziel, matching: find.byElementPredicate((e) => e == fokus))
          .evaluate()
          .isNotEmpty;
    }

    for (final ziel in [
      _kachel('2025'),
      _kachel('2026 (laufendes Jahr)'),
      _abbrechen,
      _speichern,
    ]) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(imFokus(ziel), isTrue, reason: '$ziel');
    }
    await _tippe(tester, _abbrechen);
  });

  testWidgets('bei vielen Jahren rollt die Liste, die Knöpfe bleiben erreichbar',
      (tester) async {
    final antwort =
        await _zeige(tester, [for (var jahr = 2017; jahr <= 2026; jahr++) _jahr(jahr)]);
    expect(tester.takeException(), isNull);
    for (final fest in [_speichern, _abbrechen, find.text(_titel), find.text(_schluss)]) {
      expect(fest.hitTestable(), findsOneWidget);
    }
    final laufend = _kachel('2026 (laufendes Jahr)');
    expect(laufend.hitTestable(), findsNothing);
    final knopf = tester.getTopLeft(_speichern);

    await tester.drag(_kachel('2018'), const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(laufend.hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(_speichern), knopf);
    await _tippe(tester, laufend);
    await _tippe(tester, _speichern);
    expect((await antwort.single)!.keys, [for (var jahr = 2017; jahr <= 2026; jahr++) jahr]);
  });

  testWidgets('die Farbe einer angeschnittenen Zeile bleibt in der rollenden Liste',
      (tester) async {
    await _zeige(tester, [for (var jahr = 2021; jahr <= 2026; jahr++) _jahr(jahr)]);
    final liste = find.ancestor(
      of: find.byType(CheckboxListTile).first,
      matching: find.byType(SingleChildScrollView),
    );
    // Die Zeile malt auf ihr nächstes Material; nur innerhalb der Liste wird es
    // mit ihr abgeschnitten.
    final material = find
        .ancestor(of: _kachel('2025'), matching: find.byType(Material))
        .first;
    expect(find.descendant(of: liste.first, matching: find.byWidget(tester.widget(material))),
        findsOneWidget);
    await _tippe(tester, _abbrechen);
  });

  testWidgets('mit doppelt großer Schrift läuft nichts über', (tester) async {
    final antwort = await _zeige(
      tester,
      [for (var jahr = 2021; jahr <= 2026; jahr++) _jahr(jahr)],
      schriftgroesse: 2,
    );
    expect(tester.takeException(), isNull);
    expect(_speichern.hitTestable(), findsOneWidget);
    await _tippe(tester, _speichern);
    expect((await antwort.single)!.keys, [2021, 2022, 2023, 2024, 2025]);
  });

  test('ohne Erklärung ist ein Jahr nur, wenn das für jede seiner Erklärungen gilt', () {
    final am = DateTime.utc(2026, 5, 4);
    SteuererklaerungZeile zeile(
      int jahr,
      String person, {
      bool abgegeben = false,
      bool keine = false,
      bool bescheid = false,
    }) =>
        SteuererklaerungZeile(
          steuerjahr: jahr,
          person: person,
          abgegebenAm: abgegeben ? am : null,
          keineErklaerungAm: keine ? am : null,
          bescheidVom: bescheid ? am : null,
          bescheidErgebnis: bescheid ? 100 : null,
          notiz: '',
        );
    expect(
      jahreOhneErklaerung([
        // Eine Zeile ohne Stand, etwa nur mit einer Frist, zählt nicht.
        zeile(2021, 'Gemeinsam'),
        zeile(2022, 'Unbekannt', keine: true),
        zeile(2023, 'Gemeinsam', keine: true, bescheid: true),
        zeile(2024, 'Person 1', abgegeben: true),
        zeile(2024, 'Person 2', keine: true),
        zeile(2025, 'Person 1', keine: true),
        zeile(2025, 'Person 2', keine: true),
        zeile(2026, 'Person 1', keine: true),
        zeile(2026, 'Person 2'),
      ]),
      {2025, 2026},
    );
  });

  group('Meldung nach dem Speichern', () {
    Map<int, Festhalteauftrag> auftraege(Map<int, String> herkunft) => {
          for (final MapEntry(:key, :value) in herkunft.entries)
            key: (angaben: _angaben(), herkunft: value),
        };

    test('ohne festgehaltenes Jahr gibt es keine', () {
      expect(festgehaltenMeldung(const {}), isNull);
    });

    test('gewählte Jahre sind festgehalten', () {
      expect(festgehaltenMeldung(auftraege({2025: 'bewusst'})),
          'Für 2025 sind die bisherigen Angaben festgehalten.');
      expect(festgehaltenMeldung(auftraege({2025: 'bewusst', 2024: 'bewusst'})),
          'Für 2024 und 2025 sind die bisherigen Angaben festgehalten.');
      expect(
          festgehaltenMeldung(auftraege({2023: 'bewusst', 2024: 'bewusst', 2025: 'bewusst'})),
          'Für 2023, 2024 und 2025 sind die bisherigen Angaben festgehalten.');
    });

    test('nur gesperrte Jahre heißen schon abgegeben', () {
      expect(festgehaltenMeldung(auftraege({2025: 'abgabe'})),
          '2025 ist schon abgegeben und behält die bisherigen Angaben.');
      expect(festgehaltenMeldung(auftraege({2024: 'abgabe', 2025: 'abgabe'})),
          '2024 und 2025 sind schon abgegeben und behalten die bisherigen Angaben.');
    });

    test('gemischt oder ohne Erklärung heißt kein Jahr abgegeben', () {
      expect(festgehaltenMeldung(auftraege({2024: 'abgabe', 2025: 'bewusst'})),
          'Für 2024 und 2025 sind die bisherigen Angaben festgehalten.');
      expect(festgehaltenMeldung(auftraege({2025: 'abgabe'}), keineErklaerung: {2025}),
          'Für 2025 sind die bisherigen Angaben festgehalten.');
      expect(
          festgehaltenMeldung(auftraege({2024: 'abgabe', 2025: 'abgabe'}),
              keineErklaerung: {2024}),
          'Für 2024 und 2025 sind die bisherigen Angaben festgehalten.');
    });
  });
}
