import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/konten_repository.dart';
import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/widgets/kontofilter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'beispielhaushalt.dart';

/// Die fünf Konten des Beispielhaushalts nach (position, id).
Future<List<KontoZeile>> _beispielkonten(WidgetTester tester) async {
  late List<KontoZeile> konten;
  await tester.runAsync(() async {
    final db = AppDatenbank(NativeDatabase.memory());
    try {
      await legeBeispielhaushaltAn(db);
      konten = await KontenRepository(db).beobachteKonten().first;
    } finally {
      await db.close();
    }
  });
  return konten;
}

Future<void> _zeige(WidgetTester tester, Widget kind) async {
  tester.view.physicalSize = const Size(1440, 960);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: appThema(),
    home: Scaffold(body: Align(alignment: Alignment.topLeft, child: kind)),
  ));
}

/// Die Einträge des offenen Menüs von oben nach unten.
List<String> _eintraege(WidgetTester tester) => [
      for (final knopf in tester.widgetList<MenuItemButton>(find.byType(MenuItemButton)))
        (knopf.child! as Text).data!,
    ];

/// Ob der Eintrag [text] den Haken trägt.
bool _mitHaken(WidgetTester tester, String text) => switch (
        tester.widget<MenuItemButton>(find.widgetWithText(MenuItemButton, text)).leadingIcon) {
      Icon(:final icon) => icon == Icons.check,
      _ => false,
    };

void main() {
  testWidgets('Beschriftung, Menü in Reihenfolge, Haken und Rückmeldungen', (tester) async {
    final konten = await _beispielkonten(tester);
    final giro = konten.firstWhere((k) => k.name == 'Giro Alltag');
    final karteAlt = konten.firstWhere((k) => k.name == 'Karte alt');
    final gewaehlt = <int?>[];
    final offen = <bool>[];
    int? filter;

    await _zeige(
      tester,
      StatefulBuilder(
        builder: (context, setState) => Kontofilter(
          // Umgekehrt übergeben: Das Menü ordnet selbst nach der Reihenfolge der Konten.
          konten: konten.reversed.toList(),
          gewaehlt: filter,
          onGewaehlt: (id) {
            gewaehlt.add(id);
            setState(() => filter = id);
          },
          onOffen: offen.add,
        ),
      ),
    );
    expect(find.text('Konto: Alle Konten'), findsOneWidget);
    // Der Pfeil steht hinter der Beschriftung.
    expect(
      tester.getCenter(find.byIcon(Icons.keyboard_arrow_down)).dx,
      greaterThan(tester.getCenter(find.text('Konto: Alle Konten')).dx),
    );

    await tester.tap(find.text('Konto: Alle Konten'));
    await tester.pumpAndSettle();
    expect(offen, [true]);
    expect(_eintraege(tester), [
      'Alle Konten',
      'Giro Alltag',
      'Haushaltskonto',
      'Visa Beispielbank',
      'Tagesgeld Beispielbank',
      'Karte alt (geschlossen am 31.03.2026)',
    ]);
    expect(_mitHaken(tester, 'Alle Konten'), isTrue);
    expect(_mitHaken(tester, 'Giro Alltag'), isFalse);
    // Die übrigen Einträge halten den Platz des Hakens frei.
    final platz = tester.widget<MenuItemButton>(find.widgetWithText(MenuItemButton, 'Giro Alltag'));
    expect((platz.leadingIcon! as SizedBox).width, 20);
    expect(
      tester.widget<Text>(find.text('Karte alt (geschlossen am 31.03.2026)')).style?.color,
      AppFarben.textTertiaer,
    );
    expect(tester.widget<Text>(find.text('Haushaltskonto')).style?.color, isNull);

    await tester.tap(find.text('Giro Alltag'));
    await tester.pumpAndSettle();
    expect(gewaehlt, [giro.id]);
    expect(offen, [true, false]);
    expect(find.text('Konto: Giro Alltag'), findsOneWidget);
    expect(find.byTooltip('Giro Alltag'), findsOneWidget);

    await tester.tap(find.text('Konto: Giro Alltag'));
    await tester.pumpAndSettle();
    expect(_mitHaken(tester, 'Giro Alltag'), isTrue);
    expect(_mitHaken(tester, 'Alle Konten'), isFalse);
    await tester.tap(find.text('Karte alt (geschlossen am 31.03.2026)'));
    await tester.pumpAndSettle();
    expect(gewaehlt, [giro.id, karteAlt.id]);
    // Ein geschlossenes Konto bleibt gewählt; die Beschriftung nennt nur den Namen.
    expect(find.text('Konto: Karte alt'), findsOneWidget);

    await tester.tap(find.text('Konto: Karte alt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alle Konten'));
    await tester.pumpAndSettle();
    expect(gewaehlt, [giro.id, karteAlt.id, null]);
    expect(find.text('Konto: Alle Konten'), findsOneWidget);
  });

  testWidgets('ein langer Name endet mit „…“, der Tooltip nennt ihn ganz', (tester) async {
    final konten = await _beispielkonten(tester);
    const lang = 'Gemeinschaftskonto für Haushalt, Urlaub und alles, was sonst anfällt';
    final mitLangem = [
      for (final k in konten) k.name == 'Haushaltskonto' ? k.copyWith(name: lang) : k,
    ];
    final id = konten.firstWhere((k) => k.name == 'Haushaltskonto').id;
    await _zeige(
      tester,
      Kontofilter(konten: mitLangem, gewaehlt: id, onGewaehlt: (_) {}),
    );
    final text = tester.widget<Text>(find.text('Konto: $lang'));
    expect(text.maxLines, 1);
    expect(text.overflow, TextOverflow.ellipsis);
    expect(tester.getSize(find.text('Konto: $lang')).width, lessThanOrEqualTo(280));
    expect(find.byTooltip(lang), findsOneWidget);
  });

  testWidgets('ein Konto, das es nicht mehr gibt, zeigt „Alle Konten“ mit Haken',
      (tester) async {
    final konten = await _beispielkonten(tester);
    await _zeige(tester, Kontofilter(konten: konten, gewaehlt: 999, onGewaehlt: (_) {}));
    expect(find.text('Konto: Alle Konten'), findsOneWidget);
    await tester.tap(find.text('Konto: Alle Konten'));
    await tester.pumpAndSettle();
    expect(_mitHaken(tester, 'Alle Konten'), isTrue);
  });

  group('wirksamerKontofilter', () {
    KontoZeile konto(int id, {DateTime? geschlossenAm}) => KontoZeile(
          id: id,
          name: 'Konto $id',
          art: 'Girokonto',
          inhaber: 'Gemeinsam',
          hauptkonto: id == 1,
          bestand: id == 1,
          geschlossenAm: geschlossenAm,
          position: id,
          kennung: '',
          notiz: '',
        );

    final zwei = [konto(1), konto(2, geschlossenAm: DateTime.utc(2026, 3, 31))];

    test('ein Konto, das die Liste nicht enthält, gilt als „Alle Konten“', () {
      expect(wirksamerKontofilter(zwei, 7), isNull);
    });

    test('mit weniger als zwei Konten gilt „Alle Konten“', () {
      expect(wirksamerKontofilter([konto(1)], 1), isNull);
      expect(wirksamerKontofilter(const [], 1), isNull);
    });

    test('ein geschlossenes Konto bleibt gewählt', () {
      expect(wirksamerKontofilter(zwei, 2), 2);
    });

    test('ein vorhandenes Konto und „Alle Konten“ bleiben', () {
      expect(wirksamerKontofilter(zwei, 1), 1);
      expect(wirksamerKontofilter(zwei, null), isNull);
    });
  });
}
