import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart' show belegherkunftNebenkosten;
import 'package:finanzplanung/ui/haushaltsbuch/buchung_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/gegenbuchung_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontoimport_anbieter.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/zahlungen/zahlungen_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'beispielhaushalt.dart';
import 'test_app.dart';

const _abgangHilfe =
    'Nenne hier das Konto, auf das das Geld geht – z. B. „Übertrag auf Tagesgeld“.';
const _sparrateHilfe = 'Nur für eine Sparrate auf eines deiner Sparkonten: Sie bleibt Ausgabe '
    'in Budget und Sparquote.';
const _anlegen = 'Gegenbuchung anlegen';

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

Finder _auswahl(String bezeichnung) =>
    find.widgetWithText(DropdownButtonFormField<String>, bezeichnung);

/// „Konto“ oder „Gegenkonto“.
Finder _kontoauswahl(String bezeichnung) =>
    find.widgetWithText(DropdownButtonFormField<int>, bezeichnung);

int? _wert(WidgetTester tester, String bezeichnung) =>
    tester.state<FormFieldState<int>>(_kontoauswahl(bezeichnung)).value;

String? _textwert(WidgetTester tester, String bezeichnung) =>
    tester.state<FormFieldState<String>>(_auswahl(bezeichnung)).value;

/// Die Werte, die „Konto“ oder „Gegenkonto“ anbietet, in ihrer Reihenfolge.
List<int?> _werte(WidgetTester tester, String bezeichnung) => [
      for (final e in tester
          .widget<DropdownButton<int>>(find.descendant(
            of: _kontoauswahl(bezeichnung),
            matching: find.byType(DropdownButton<int>),
          ))
          .items!)
        e.value,
    ];

bool? _haken(WidgetTester tester, String text) =>
    tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, text)).value;

/// Die Texte aller Hinweisbänder von oben nach unten.
List<String> _baender(WidgetTester tester) =>
    [for (final b in tester.widgetList<Hinweisband>(find.byType(Hinweisband))) b.text];

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _waehle(WidgetTester tester, String feld, String eintrag) async {
  await _tippe(tester, _kontoauswahl(feld));
  await _tippe(tester, find.text(eintrag).last);
}

Future<void> _typ(WidgetTester tester, String eintrag) async {
  await _tippe(tester, _auswahl('Typ'));
  await _tippe(tester, find.text(eintrag).last);
}

Future<void> _kategorie(WidgetTester tester, String kategorie) async {
  await _tippe(tester, _auswahl('Kategorie'));
  await _tippe(tester, find.text(kategorie).last);
}

Future<void> _eingeben(WidgetTester tester, String feld, String text) async {
  await tester.enterText(_feld(feld), text);
  await tester.pumpAndSettle();
}

Future<void> _oeffne(WidgetTester tester, Widget dialog) async {
  unawaited(showDialog<Object?>(
    context: tester.element(find.byType(Scaffold).first),
    builder: (_) => dialog,
  ));
  await tester.pumpAndSettle();
}

Future<void> _neu(WidgetTester tester) =>
    _oeffne(tester, BuchungDialog(vorgabeDatum: beispielStichtag));

Future<void> _bearbeite(WidgetTester tester, AppDatenbank db, String beschreibung) async {
  final zeile = (await _zeilen(tester, db, beschreibung)).single;
  await _oeffne(tester, BuchungDialog(bisher: zeile, vorgabeDatum: beispielStichtag));
  expect(find.text('Buchung bearbeiten'), findsOneWidget);
}

Future<List<BuchungZeile>> _zeilen(
  WidgetTester tester,
  AppDatenbank db,
  String beschreibung,
) async =>
    (await tester.runAsync(() =>
        (db.select(db.buchungen)..where((b) => b.beschreibung.equals(beschreibung))).get()))!;

Future<BuchungZeile?> _zeile(WidgetTester tester, AppDatenbank db, int id) =>
    tester.runAsync<BuchungZeile?>(
        () => (db.select(db.buchungen)..where((b) => b.id.equals(id))).getSingleOrNull());

Future<int> _lege(WidgetTester tester, AppDatenbank db, BuchungenCompanion zeile) async {
  final id = (await tester.runAsync(() => db.into(db.buchungen).insert(zeile)))!;
  await tester.pumpAndSettle();
  return id;
}

/// Eine Umbuchung von [von] nach [nach] samt Gegenbuchung, über Kreuz verwiesen.
Future<(int, int)> _paar(
  WidgetTester tester,
  AppDatenbank db, {
  required int von,
  required int nach,
  required DateTime abgang,
  required DateTime zugang,
  required double betrag,
  required String beschreibung,
}) async {
  final a = await _lege(
      tester,
      db,
      BuchungenCompanion.insert(
        datum: abgang,
        beschreibung: beschreibung,
        kategorie: buchungskategorieUmbuchung,
        typ: buchungstypUmbuchungAbgang,
        betrag: betrag,
        kontoId: Value(von),
        gegenkontoId: Value(nach),
      ));
  final z = await _lege(
      tester,
      db,
      BuchungenCompanion.insert(
        datum: zugang,
        beschreibung: '$beschreibung (Zugang)',
        kategorie: buchungskategorieUmbuchung,
        typ: buchungstypUmbuchungZugang,
        betrag: betrag,
        kontoId: Value(nach),
        gegenkontoId: Value(von),
      ));
  return (a, z);
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));

/// Ein Steuerbeleg über [betrag], verbunden mit einer Buchung oder Zahlung.
Future<int> _steuerbeleg(
  AppDatenbank db, {
  double betrag = 480,
  int? buchung,
  int? zahlung,
  String? herkunft,
}) =>
    db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
          datum: DateTime.utc(2026, 11, 2),
          beschreibung: 'Rechnung',
          steuerkategorie: 'Handwerkerleistungen (Arbeitskosten)',
          betrag: betrag,
          buchungId: Value(buchung),
          zahlungId: Value(zahlung),
          herkunft: Value(herkunft),
        ));

void main() {
  testWidgets('neue Umbuchung: Konto und Gegenkonto, Gegenbuchung je nach Einlesevorgang',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _neu(tester);

    // Die Zeile Konto | Gegenkonto steht unter Datum | Typ; vorbelegt ist das Hauptkonto.
    expect(_wert(tester, 'Konto'), k.giro);
    final datum = tester.getRect(_feld('Datum'));
    final konto = tester.getRect(_kontoauswahl('Konto'));
    expect(konto.top, greaterThan(datum.bottom));
    expect(konto.left, datum.left);
    expect(konto.width, closeTo(datum.width, 0.5));

    await _typ(tester, 'Umbuchung (Abgang)');
    // Der Dialog wächst und steht dann neu in der Mitte.
    expect(
      tester.getRect(_kontoauswahl('Gegenkonto')).top,
      tester.getRect(_kontoauswahl('Konto')).top,
    );
    expect(_wert(tester, 'Gegenkonto'), isNull);
    expect(find.text('nicht geführtes Konto'), findsOneWidget);
    expect(_werte(tester, 'Gegenkonto'), [null, k.haushalt, k.visa, k.tagesgeld, k.karteAlt]);
    expect(find.text(_abgangHilfe), findsOneWidget);
    expect(find.text(_anlegen), findsNothing);

    await _waehle(tester, 'Gegenkonto', 'Tagesgeld Beispielbank');
    expect(find.text(_abgangHilfe), findsNothing);
    expect(_haken(tester, _anlegen), isTrue);
    expect(
      find.text('Legt auf „Tagesgeld Beispielbank“ eine Umbuchung (Zugang) über denselben '
          'Betrag am 20.11.2026 an.'),
      findsOneWidget,
    );
    // Das Kästchen steht über die volle Breite zwischen Konto und Beschreibung.
    final kaestchen = tester.getRect(find.widgetWithText(CheckboxListTile, _anlegen));
    expect(kaestchen.top, greaterThan(tester.getRect(_kontoauswahl('Konto')).bottom));
    expect(kaestchen.bottom, lessThan(tester.getRect(_feld('Beschreibung')).top));
    expect(kaestchen.width, greaterThan(konto.width * 2));

    await _eingeben(tester, 'Beschreibung', 'Übertrag Tagesgeld');
    await _eingeben(tester, 'Betrag', '300');
    expect(
      find.text('Legt auf „Tagesgeld Beispielbank“ eine Umbuchung (Zugang) über ${euro(300)} '
          'am 20.11.2026 an.'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Speichern'));
    expect(find.byType(Dialog), findsNothing);
    final zeilen = await _zeilen(tester, db, 'Übertrag Tagesgeld');
    expect(zeilen, hasLength(2));
    final haupt = zeilen.firstWhere((z) => z.kontoId == k.giro);
    final gegen = zeilen.firstWhere((z) => z.kontoId == k.tagesgeld);
    expect((haupt.typ, haupt.gegenkontoId), (buchungstypUmbuchungAbgang, k.tagesgeld));
    expect(
      (gegen.typ, gegen.kategorie, gegen.gegenkontoId, gegen.vorherTyp, gegen.vorherKategorie),
      (buchungstypUmbuchungZugang, buchungskategorieUmbuchung, k.giro, null, null),
    );
    expect(gegen.betrag, closeTo(300, 0.001));
    expect(datumText(gegen.datum), '20.11.2026');

    // Ein Gegenkonto mit Einlesevorgang: Das Kästchen ist aus.
    await _neu(tester);
    await _typ(tester, 'Umbuchung (Abgang)');
    await _waehle(tester, 'Gegenkonto', 'Haushaltskonto');
    expect(_haken(tester, _anlegen), isFalse);
    expect(
      find.text('Für „Haushaltskonto“ liest du Auszüge ein – die Gegenbuchung kommt dann aus '
          'der Datei.'),
      findsOneWidget,
    );
    await _eingeben(tester, 'Beschreibung', 'Übertrag Haushalt');
    await _eingeben(tester, 'Betrag', '50');
    await _tippe(tester, find.text('Speichern'));
    final ohneGegen = (await _zeilen(tester, db, 'Übertrag Haushalt')).single;
    expect((ohneGegen.kontoId, ohneGegen.gegenkontoId), (k.giro, k.haushalt));

    // „nicht geführtes Konto“ speichert kein Gegenkonto.
    await _neu(tester);
    await _typ(tester, 'Umbuchung (Abgang)');
    await _eingeben(tester, 'Beschreibung', 'Bargeld');
    await _eingeben(tester, 'Betrag', '40');
    await _tippe(tester, find.text('Speichern'));
    final bargeld = (await _zeilen(tester, db, 'Bargeld')).single;
    expect((bargeld.kontoId, bargeld.gegenkontoId), (k.giro, null));
    await beendeApp(tester);
  });

  testWidgets('neue Buchung: Gegenkonto je Typ und Konto, geschlossenes Konto, ohne Hauptkonto',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester, ueberschreiben: [
      hauptkontoProvider.overrideWithValue(const AsyncData(null)),
    ]);
    await _neu(tester);

    // Ohne Hauptkonto bleibt das Feld leer.
    expect(_wert(tester, 'Konto'), isNull);
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Konto wählen'), findsOneWidget);
    await _waehle(tester, 'Konto', 'Giro Alltag');

    // Ausgabe: nur die Sparkonten, mit Hilfetext.
    expect(_werte(tester, 'Gegenkonto'), [null, k.tagesgeld]);
    expect(find.text('keine Sparrate'), findsOneWidget);
    expect(find.text(_sparrateHilfe), findsOneWidget);
    await _typ(tester, 'Einnahme');
    expect(_kontoauswahl('Gegenkonto'), findsNothing);
    expect(_kontoauswahl('Konto'), findsOneWidget);

    // Der Typwechsel leert ein Gegenkonto, das der neue Typ nicht anbietet.
    await _typ(tester, 'Umbuchung (Abgang)');
    await _waehle(tester, 'Gegenkonto', 'Haushaltskonto');
    await _typ(tester, 'Umbuchung (Zugang)');
    expect(_wert(tester, 'Gegenkonto'), k.haushalt);
    await _typ(tester, 'Ausgabe');
    expect(_wert(tester, 'Gegenkonto'), isNull);
    await _typ(tester, 'Umbuchung (Abgang)');
    await _waehle(tester, 'Gegenkonto', 'Tagesgeld Beispielbank');
    await _typ(tester, 'Ausgabe');
    expect(_wert(tester, 'Gegenkonto'), k.tagesgeld);

    // Das gewählte Konto fehlt in der Liste des Gegenkontos; wird es selbst
    // zum Konto, ist das Gegenkonto leer.
    await _typ(tester, 'Umbuchung (Abgang)');
    await _waehle(tester, 'Konto', 'Tagesgeld Beispielbank');
    expect(_wert(tester, 'Gegenkonto'), isNull);
    expect(_werte(tester, 'Gegenkonto'), [null, k.giro, k.haushalt, k.visa, k.karteAlt]);
    await _waehle(tester, 'Gegenkonto', 'Haushaltskonto');
    await _waehle(tester, 'Konto', 'Haushaltskonto');
    expect(_wert(tester, 'Gegenkonto'), isNull);

    // Ein geschlossenes Konto ist bis zum Schließtag wählbar.
    await _typ(tester, 'Ausgabe');
    await _waehle(tester, 'Konto', 'Karte alt (geschlossen am 31.03.2026)');
    await _eingeben(tester, 'Datum', '04.04.2026');
    await _eingeben(tester, 'Beschreibung', 'Jahresabo');
    await _eingeben(tester, 'Betrag', '9,90');
    await _kategorie(tester, 'Sonstiges');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('„Karte alt“ ist seit dem 31.03.2026 geschlossen.'), findsOneWidget);
    expect(find.byType(Dialog), findsOneWidget);
    await _eingeben(tester, 'Datum', '31.03.2026');
    await _tippe(tester, find.text('Speichern'));
    expect(find.byType(Dialog), findsNothing);
    final zeile = (await _zeilen(tester, db, 'Jahresabo'))
        .singleWhere((z) => datumText(z.datum) == '31.03.2026');
    expect(zeile.kontoId, k.karteAlt);
    await beendeApp(tester);
  });

  testWidgets('Kontowechsel einer Buchung mit Gegenbuchung', (tester) async {
    var verlauf = <int, DateTime?>{};
    final (db, k) = await starteBeispielhaushalt(tester, ueberschreiben: [
      buchungenImVerlaufProvider.overrideWith((ref) => AsyncData(verlauf)),
    ]);
    final sparrate = (await _zeilen(tester, db, 'Sparrate Tagesgeld')).single;
    final gegenbuchung = (await _zeilen(tester, db, 'Sparrate von Giro Alltag')).single;
    await _bearbeite(tester, db, 'Sparrate Tagesgeld');
    expect(_wert(tester, 'Konto'), k.giro);
    expect(_wert(tester, 'Gegenkonto'), k.tagesgeld);
    expect(find.text(_anlegen), findsNothing);
    expect(_baender(tester), isEmpty);

    // Auf das Konto der Gegenbuchung: kein Kästchen, das Gegenkonto fällt weg.
    await _waehle(tester, 'Konto', 'Tagesgeld Beispielbank');
    expect(_kontoauswahl('Gegenkonto'), findsNothing);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(_baender(tester), [
      'Wechselt das Konto: Der Kontostand von „Giro Alltag“ steigt ab dem 03.11.2026 um '
          '${euro(300)}, der von „Tagesgeld Beispielbank“ sinkt um ${euro(300)}. Das Gegenkonto '
          '„Tagesgeld Beispielbank“ wird entfernt, weil es jetzt das Konto selbst ist. Die '
          'Gegenbuchung auf „Tagesgeld Beispielbank“ vom 03.11.2026 bleibt, wie sie ist.',
    ]);

    // Auf ein drittes Konto: das Kästchen „… mit umstellen“ unter dem Band.
    // Das entfernte Gegenkonto kommt nicht von selbst zurück.
    await _waehle(tester, 'Konto', 'Haushaltskonto');
    expect(_wert(tester, 'Gegenkonto'), isNull);
    await _waehle(tester, 'Gegenkonto', 'Tagesgeld Beispielbank');
    final wechsel = 'Wechselt das Konto: Der Kontostand von „Giro Alltag“ steigt ab dem '
        '03.11.2026 um ${euro(300)}, der von „Haushaltskonto“ sinkt um ${euro(300)}.';
    expect(_baender(tester), [wechsel]);
    const umstellen = 'Die Gegenbuchung auf „Tagesgeld Beispielbank“ nennt „Giro Alltag“ als '
        'Gegenkonto – mit umstellen';
    expect(_haken(tester, umstellen), isTrue);
    expect(
      tester.getRect(find.widgetWithText(CheckboxListTile, umstellen)).top,
      greaterThan(tester.getRect(find.byType(Hinweisband)).bottom),
    );
    expect(
      tester.getRect(find.byType(Hinweisband)).top,
      greaterThan(tester.getRect(_feld('Betrag')).bottom),
    );

    // Ein anderer Betrag: Die Gegenbuchung bleibt, wie sie ist.
    await _eingeben(tester, 'Betrag', '310');
    expect(
      _baender(tester).last,
      'Die Gegenbuchung auf „Tagesgeld Beispielbank“ vom 03.11.2026 über ${euro(300)} bleibt, '
      'wie sie ist – ändere sie bei Bedarf selbst.',
    );
    expect(find.text(_anlegen), findsNothing);
    await _eingeben(tester, 'Betrag', '300');
    expect(_baender(tester), hasLength(1));

    // Aus einem eingelesenen Auszug.
    verlauf = {sparrate.id: DateTime.utc(2026, 11, 16)};
    _container(tester).invalidate(buchungenImVerlaufProvider);
    await tester.pumpAndSettle();
    expect(
      _baender(tester).single,
      '$wechsel Sie steht im Auszug von „Giro Alltag“ (eingelesen am 16.11.2026). Gehört sie '
      'wirklich zu einem anderen Konto?',
    );
    verlauf = {sparrate.id: null};
    _container(tester).invalidate(buchungenImVerlaufProvider);
    await tester.pumpAndSettle();
    expect(
      _baender(tester).single,
      '$wechsel Sie steht im Auszug von „Giro Alltag“. Gehört sie wirklich zu einem anderen '
      'Konto?',
    );

    // Speichern ändert nur das Konto und das Gegenkonto der Gegenbuchung.
    await _tippe(tester, find.text('Speichern'));
    expect(find.byType(Dialog), findsNothing);
    final nachher = (await _zeile(tester, db, sparrate.id))!;
    expect(
      nachher.copyWith(kontoId: Value(sparrate.kontoId)).toJson(),
      sparrate.toJson(),
    );
    expect(nachher.kontoId, k.haushalt);
    final gegenNachher = (await _zeile(tester, db, gegenbuchung.id))!;
    expect(gegenNachher.gegenkontoId, k.haushalt);
    expect(
      gegenNachher.copyWith(gegenkontoId: Value(gegenbuchung.gegenkontoId)).toJson(),
      gegenbuchung.toJson(),
    );

    // Ohne Haken bleibt die Gegenbuchung.
    await _bearbeite(tester, db, 'Sparrate Tagesgeld');
    await _waehle(tester, 'Konto', 'Giro Alltag');
    await _tippe(tester, find.widgetWithText(CheckboxListTile, umstellen.replaceFirst(
        '„Giro Alltag“', '„Haushaltskonto“')));
    await _tippe(tester, find.text('Speichern'));
    expect((await _zeile(tester, db, sparrate.id))!.kontoId, k.giro);
    expect((await _zeile(tester, db, gegenbuchung.id))!.gegenkontoId, k.haushalt);
    await beendeApp(tester);
  });

  testWidgets('Kontowechsel auf das gespeicherte Gegenkonto entfernt es, auch ohne Feld',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    final sparrate = (await _zeilen(tester, db, 'Sparrate Tagesgeld')).single;
    final gegenbuchung = (await _zeilen(tester, db, 'Sparrate von Giro Alltag')).single;

    // Die Sparrate auf das Tagesgeld, das einzige Sparkonto: Das Feld
    // „Gegenkonto“ verschwindet, gespeichert wird kein Gegenkonto.
    await _bearbeite(tester, db, 'Sparrate Tagesgeld');
    await _waehle(tester, 'Konto', 'Tagesgeld Beispielbank');
    expect(_kontoauswahl('Gegenkonto'), findsNothing);
    await _tippe(tester, find.text('Speichern'));
    expect(find.byType(Dialog), findsNothing);
    final nachher = (await _zeile(tester, db, sparrate.id))!;
    expect((nachher.kontoId, nachher.gegenkontoId), (k.tagesgeld, null));
    expect((await _zeile(tester, db, gegenbuchung.id))!.toJson(), gegenbuchung.toJson());

    // Eine Einnahme hat nie ein Feld: Ihr Gegenkonto bleibt beim Speichern,
    // bis es durch den Kontowechsel das Konto selbst wäre.
    final einnahme = await _lege(
        tester,
        db,
        BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 11, 18),
          beschreibung: 'Erstattung Einkauf',
          kategorie: 'Sonstiges',
          typ: buchungstypEinnahme,
          betrag: 30,
          kontoId: Value(k.giro),
          gegenkontoId: Value(k.haushalt),
        ));
    await _bearbeite(tester, db, 'Erstattung Einkauf');
    await _eingeben(tester, 'Betrag', '31');
    await _tippe(tester, find.text('Speichern'));
    expect((await _zeile(tester, db, einnahme))!.gegenkontoId, k.haushalt);
    await _bearbeite(tester, db, 'Erstattung Einkauf');
    await _waehle(tester, 'Konto', 'Haushaltskonto');
    expect(_baender(tester).first, contains('Das Gegenkonto „Haushaltskonto“ wird entfernt'));
    await _tippe(tester, find.text('Speichern'));
    final gewechselt = (await _zeile(tester, db, einnahme))!;
    expect((gewechselt.kontoId, gewechselt.gegenkontoId), (k.haushalt, null));
    await beendeApp(tester);
  });

  testWidgets('nach der Rücknahme gilt ein neu gewähltes Gegenkonto samt Gegenbuchung',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    final id = await _lege(
        tester,
        db,
        BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 11, 12),
          beschreibung: 'Rücklage November',
          kategorie: buchungskategorieUmbuchung,
          typ: buchungstypUmbuchungAbgang,
          betrag: 80,
          kontoId: Value(k.giro),
          vorherTyp: const Value(buchungstypAusgabe),
          vorherKategorie: const Value('Sparen & Vorsorge'),
        ));
    await _bearbeite(tester, db, 'Rücklage November');
    await _tippe(tester, find.text('Wieder als Ausgabe führen'));
    await _waehle(tester, 'Gegenkonto', 'Tagesgeld Beispielbank');
    expect(_haken(tester, _anlegen), isTrue);
    await _tippe(tester, find.text('Speichern'));
    expect(find.byType(Dialog), findsNothing);
    final zeile = (await _zeile(tester, db, id))!;
    expect(
      (zeile.typ, zeile.kontoId, zeile.gegenkontoId, zeile.vorherTyp, zeile.vorherKategorie),
      (buchungstypAusgabe, k.giro, k.tagesgeld, null, null),
    );
    final gegen = (await _zeilen(tester, db, 'Rücklage November')).singleWhere((z) => z.id != id);
    expect((gegen.typ, gegen.kontoId, gegen.gegenkontoId),
        (buchungstypUmbuchungZugang, k.tagesgeld, k.giro));
    await beendeApp(tester);
  });

  testWidgets('Sparrate in einem weiten Paar zur Umbuchung umgestellt: keine zweite Gegenbuchung',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    final sparrate = await _lege(
        tester,
        db,
        BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 10, 1),
          beschreibung: 'Sparrate Oktober',
          kategorie: 'Sparen & Vorsorge',
          typ: buchungstypAusgabe,
          betrag: 175,
          kontoId: Value(k.giro),
          gegenkontoId: Value(k.tagesgeld),
        ));
    // Elf Tage später auf dem Tagesgeld: nur ein weites Paar.
    await _lege(
        tester,
        db,
        BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 10, 12),
          beschreibung: 'Eingang Sparrate',
          kategorie: buchungskategorieUmbuchung,
          typ: buchungstypUmbuchungZugang,
          betrag: 175,
          kontoId: Value(k.tagesgeld),
          gegenkontoId: Value(k.giro),
        ));
    await _bearbeite(tester, db, 'Sparrate Oktober');
    expect(find.text(_anlegen), findsNothing);
    await _typ(tester, buchungstypUmbuchungAbgang);
    expect(_wert(tester, 'Gegenkonto'), k.tagesgeld);
    expect(find.text(_anlegen), findsNothing);
    await _tippe(tester, find.text('Speichern'));
    expect(find.byType(Dialog), findsNothing);
    final zeile = (await _zeile(tester, db, sparrate))!;
    expect((zeile.typ, zeile.gegenkontoId, zeile.vorherTyp),
        (buchungstypUmbuchungAbgang, k.tagesgeld, buchungstypAusgabe));
    expect(await _zeilen(tester, db, 'Sparrate Oktober'), hasLength(1));
    await beendeApp(tester);
  });

  testWidgets('Bearbeiten: solange die Paare laden oder scheitern, kein „Gegenbuchung anlegen“',
      (tester) async {
    AsyncValue<Set<int>> paare = const AsyncLoading();
    final (db, k) = await starteBeispielhaushalt(tester,
        ueberschreiben: [buchungenInPaarProvider.overrideWith((ref) => paare)]);
    await _lege(
        tester,
        db,
        BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 11, 20),
          beschreibung: 'Rücklage Winter',
          kategorie: buchungskategorieUmbuchung,
          typ: buchungstypUmbuchungAbgang,
          betrag: 60,
          kontoId: Value(k.giro),
          gegenkontoId: Value(k.tagesgeld),
        ));
    await _bearbeite(tester, db, 'Rücklage Winter');
    expect(find.text(_anlegen), findsNothing);

    paare = AsyncError(StateError('Lesefehler'), StackTrace.empty);
    _container(tester).invalidate(buchungenInPaarProvider);
    await tester.pumpAndSettle();
    expect(find.text(_anlegen), findsNothing);

    // Erst wenn feststeht, dass die Buchung in keinem Paar steht, gibt es das Kästchen.
    paare = const AsyncData({});
    _container(tester).invalidate(buchungenInPaarProvider);
    await tester.pumpAndSettle();
    expect(_haken(tester, _anlegen), isTrue);
    await beendeApp(tester);
  });

  testWidgets('Rücknahme und wieder Umbuchung: die Umstellung bleibt gemerkt', (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    final id = await _lege(
        tester,
        db,
        BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 11, 12),
          beschreibung: 'Rücklage November',
          kategorie: buchungskategorieUmbuchung,
          typ: buchungstypUmbuchungAbgang,
          betrag: 80,
          kontoId: Value(k.giro),
          gegenkontoId: Value(k.tagesgeld),
          vorherTyp: const Value(buchungstypAusgabe),
          vorherKategorie: const Value('Sparen & Vorsorge'),
        ));
    await _bearbeite(tester, db, 'Rücklage November');
    await _tippe(tester, find.text('Wieder als Ausgabe führen'));
    await _typ(tester, buchungstypUmbuchungAbgang);
    await _waehle(tester, 'Gegenkonto', 'Tagesgeld Beispielbank');
    if (find.text(_anlegen).evaluate().isNotEmpty && _haken(tester, _anlegen)!) {
      await _tippe(tester, find.widgetWithText(CheckboxListTile, _anlegen));
    }
    await _tippe(tester, find.text('Speichern'));
    expect(find.byType(Dialog), findsNothing);
    final zeile = (await _zeile(tester, db, id))!;
    expect(
      (zeile.typ, zeile.gegenkontoId, zeile.vorherTyp, zeile.vorherKategorie),
      (buchungstypUmbuchungAbgang, k.tagesgeld, buchungstypAusgabe, 'Sparen & Vorsorge'),
    );
    expect(await _zeilen(tester, db, 'Rücklage November'), hasLength(1));
    await beendeApp(tester);
  });

  testWidgets('ein gespeichertes Gegenkonto gleich dem Konto bekommt keine Gegenbuchung',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    final id = await _lege(
        tester,
        db,
        BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 11, 10),
          beschreibung: 'Ausgleich Tagesgeld',
          kategorie: buchungskategorieUmbuchung,
          typ: buchungstypUmbuchungAbgang,
          betrag: 20,
          kontoId: Value(k.tagesgeld),
          gegenkontoId: Value(k.tagesgeld),
        ));
    await _bearbeite(tester, db, 'Ausgleich Tagesgeld');
    expect(_wert(tester, 'Gegenkonto'), k.tagesgeld);
    expect(find.text(_anlegen), findsNothing);
    await _eingeben(tester, 'Betrag', '25');
    await _tippe(tester, find.text('Speichern'));
    expect(find.byType(Dialog), findsNothing);
    final zeile = (await _zeilen(tester, db, 'Ausgleich Tagesgeld')).single;
    expect((zeile.id, zeile.gegenkontoId, zeile.betrag), (id, k.tagesgeld, 25.0));
    await beendeApp(tester);
  });

  testWidgets('Abgleich: je Konto ein Warnband, Speichern gesperrt, solange Stände laden',
      (tester) async {
    var laden = false;
    final (db, k) = await starteBeispielhaushalt(tester, ueberschreiben: [
      kontostaendeLadenProvider.overrideWith((ref) => laden),
    ]);
    const kopf = 'Das Konto „Haushaltskonto“ ist bis 30.09.2026 abgestimmt. Diese Änderung '
        'verschiebt seinen Stand ab dem 30.09.2026 um ';
    await _bearbeite(tester, db, 'Sammelbuchung Juli bis September');
    await _waehle(tester, 'Konto', 'Giro Alltag');
    expect(_baender(tester), [
      'Wechselt das Konto: Der Kontostand von „Haushaltskonto“ steigt ab dem 30.09.2026 um '
          '${euro(420)}, der von „Giro Alltag“ sinkt um ${euro(420)}.',
      '$kopf+${euro(420)}; die Abgleiche danach weichen dann ab.',
    ]);
    expect(
      tester.widgetList<Hinweisband>(find.byType(Hinweisband)).last.typ,
      isNot(tester.widgetList<Hinweisband>(find.byType(Hinweisband)).first.typ),
    );

    await _waehle(tester, 'Konto', 'Haushaltskonto');
    await _eingeben(tester, 'Betrag', '410');
    expect(_baender(tester), ['$kopf+${euro(10)}; die Abgleiche danach weichen dann ab.']);

    FilledButton speichern() => tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Speichern'));
    expect(speichern().onPressed, isNotNull);
    laden = true;
    _container(tester).invalidate(kontostaendeLadenProvider);
    await tester.pumpAndSettle();
    expect(speichern().onPressed, isNull);
    laden = false;
    _container(tester).invalidate(kontostaendeLadenProvider);
    await tester.pumpAndSettle();
    await _tippe(tester, find.text('Speichern'));
    expect(find.byType(Dialog), findsNothing);
    expect(
      (await _zeilen(tester, db, 'Sammelbuchung Juli bis September')).single.betrag,
      closeTo(410, 0.001),
    );
    expect(k.haushalt, isNot(k.giro));
    await beendeApp(tester);
  });

  testWidgets('Abgleich: ohne lesbare Kontostände kein Band, Speichern geht', (tester) async {
    final (db, _) = await starteBeispielhaushalt(tester, ueberschreiben: [
      kontostaendeProvider.overrideWithValue(AsyncError(StateError('kaputt'), StackTrace.empty)),
    ]);
    await _bearbeite(tester, db, 'Sammelbuchung Juli bis September');
    await _eingeben(tester, 'Betrag', '410');
    expect(_baender(tester), isEmpty);
    await _tippe(tester, find.text('Speichern'));
    expect(find.byType(Dialog), findsNothing);
    expect(
      (await _zeilen(tester, db, 'Sammelbuchung Juli bis September')).single.betrag,
      closeTo(410, 0.001),
    );
    await beendeApp(tester);
  });

  testWidgets('umgestellte Buchung: Band über den Feldern und Rücknahme', (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    final (umgestellt, gegen) = await _paar(
      tester,
      db,
      von: k.giro,
      nach: k.tagesgeld,
      abgang: DateTime.utc(2026, 11, 12),
      zugang: DateTime.utc(2026, 11, 12),
      betrag: 150,
      beschreibung: 'Rücklage',
    );
    await tester.runAsync(() => (db.update(db.buchungen)..where((b) => b.id.equals(umgestellt)))
        .write(const BuchungenCompanion(
          vorherTyp: Value(buchungstypAusgabe),
          vorherKategorie: Value('Sparen & Vorsorge'),
        )));
    await tester.pumpAndSettle();
    final gegenVorher = (await _zeile(tester, db, gegen))!;

    await _bearbeite(tester, db, 'Rücklage');
    final band = tester.widget<Hinweisband>(find.byType(Hinweisband));
    expect(
      band.text,
      'Umgestellt aus „Ausgabe“ unter „Sparen & Vorsorge“ – jetzt Umbuchung auf „Tagesgeld '
      'Beispielbank“.\nDie Gegenbuchung auf „Tagesgeld Beispielbank“ bleibt, wie sie ist.',
    );
    expect(band.aktion, 'Wieder als Ausgabe führen');
    expect(
      tester.getRect(find.byType(Hinweisband)).bottom,
      lessThan(tester.getRect(_feld('Datum')).top),
    );

    await _tippe(tester, find.text('Wieder als Ausgabe führen'));
    expect(find.byType(Hinweisband), findsNothing);
    expect(_textwert(tester, 'Typ'), buchungstypAusgabe);
    expect(_textwert(tester, 'Kategorie'), 'Sparen & Vorsorge');
    expect(_wert(tester, 'Gegenkonto'), isNull);
    await _tippe(tester, find.text('Speichern'));
    final zurueck = (await _zeile(tester, db, umgestellt))!;
    expect(
      (zurueck.typ, zurueck.kategorie, zurueck.gegenkontoId, zurueck.vorherTyp,
          zurueck.vorherKategorie),
      (buchungstypAusgabe, 'Sparen & Vorsorge', null, null, null),
    );
    expect((await _zeile(tester, db, gegen))!.toJson(), gegenVorher.toJson());

    // Ohne Gegenkonto endet der Satz mit „jetzt Umbuchung“; ein Typwechsel von
    // Hand beendet die Umstellung.
    final ohne = await _lege(
        tester,
        db,
        BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 11, 13),
          beschreibung: 'Bargeld Flohmarkt',
          kategorie: buchungskategorieUmbuchung,
          typ: buchungstypUmbuchungZugang,
          betrag: 35,
          kontoId: Value(k.giro),
          vorherTyp: const Value(buchungstypEinnahme),
          vorherKategorie: const Value('Sonstiges'),
        ));
    await _bearbeite(tester, db, 'Bargeld Flohmarkt');
    expect(_baender(tester), ['Umgestellt aus „Einnahme“ unter „Sonstiges“ – jetzt Umbuchung.']);
    await _typ(tester, 'Einnahme');
    await _kategorie(tester, 'Gehalt');
    await _tippe(tester, find.text('Speichern'));
    final vonHand = (await _zeile(tester, db, ohne))!;
    expect((vonHand.typ, vonHand.vorherTyp, vonHand.vorherKategorie),
        (buchungstypEinnahme, null, null));
    await beendeApp(tester);
  });

  testWidgets('Löschen: Gegenbuchung mitlöschen, Bänder und gespeicherte Gegenkonten',
      (tester) async {
    var verlauf = <int, DateTime?>{};
    final (db, k) = await starteBeispielhaushalt(tester, ueberschreiben: [
      buchungenImVerlaufProvider.overrideWith((ref) => AsyncData(verlauf)),
      festgehaltenProvider.overrideWithValue((jahre: const [2025], staende: const [])),
    ]);
    const abschluss = 'Das Jahr 2025 ist schon abgeschlossen';
    Future<void> loeschen() => _tippe(tester, find.text('Löschen'));
    Future<void> bestaetigen() => _tippe(tester, find.text('Löschen').last);

    // Mit Haken verschwinden beide Zeilen.
    final umbuchung = (await _zeilen(tester, db, 'Umbuchung Haushaltskonto')).single;
    final zugang = (await _zeilen(tester, db, 'Umbuchung von Giro Alltag')).single;
    await _bearbeite(tester, db, 'Umbuchung Haushaltskonto');
    await loeschen();
    const mitLoeschen = 'Gegenbuchung auf „Haushaltskonto“ vom 02.11.2026 mit löschen';
    expect(_haken(tester, mitLoeschen), isTrue);
    expect(find.byType(Hinweisband), findsNothing);
    await bestaetigen();
    expect(await _zeile(tester, db, umbuchung.id), isNull);
    expect(await _zeile(tester, db, zugang.id), isNull);

    // Ohne Haken nur die eine.
    final visa = (await _zeilen(tester, db, 'Visa-Abrechnung Oktober'))
        .singleWhere((z) => z.kontoId == k.visa);
    await _oeffne(
      tester,
      BuchungDialog(
        bisher: (await _zeilen(tester, db, 'Visa-Abrechnung Oktober'))
            .singleWhere((z) => z.kontoId == k.giro),
        vorgabeDatum: beispielStichtag,
      ),
    );
    await loeschen();
    await _tippe(tester, find.text('Gegenbuchung auf „Visa Beispielbank“ vom 14.11.2026 mit '
        'löschen'));
    await bestaetigen();
    expect((await _zeilen(tester, db, 'Visa-Abrechnung Oktober')).single.id, visa.id);

    // Im abgestimmten Zeitraum: das Abgleichband, danach das Band zum Auszug.
    final sammel = (await _zeilen(tester, db, 'Sammelbuchung Juli bis September')).single;
    verlauf = {sammel.id: DateTime.utc(2026, 7, 3)};
    _container(tester).invalidate(buchungenImVerlaufProvider);
    await _bearbeite(tester, db, 'Sammelbuchung Juli bis September');
    await loeschen();
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(_baender(tester), [
      'Das Konto „Haushaltskonto“ ist bis 30.09.2026 abgestimmt. Diese Änderung verschiebt '
          'seinen Stand ab dem 30.09.2026 um +${euro(420)}; die Abgleiche danach weichen dann '
          'ab.',
      'Liest du einen Kontoauszug mit dieser Buchung noch einmal ein, erscheint sie wieder als '
          'neu.',
    ]);
    await _tippe(tester, find.text('Abbrechen').last);
    await _tippe(tester, find.text('Abbrechen').last);

    // Das Band der Gegenbuchung steht nur mit Haken. Der Ausgleich am selben
    // Tag hält den Abgleich des Haushaltskontos stimmig.
    final (abgang, _) = await _paar(
      tester,
      db,
      von: k.giro,
      nach: k.haushalt,
      abgang: DateTime.utc(2026, 9, 15),
      zugang: DateTime.utc(2026, 9, 15),
      betrag: 100,
      beschreibung: 'Haushaltsgeld September',
    );
    await _lege(
        tester,
        db,
        BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 9, 15),
          beschreibung: 'Markt September',
          kategorie: 'Lebensmittel',
          typ: buchungstypAusgabe,
          betrag: 100,
          kontoId: Value(k.haushalt),
        ));
    await _oeffne(
      tester,
      BuchungDialog(bisher: (await _zeile(tester, db, abgang))!, vorgabeDatum: beispielStichtag),
    );
    await loeschen();
    final gegenAbgleich = 'Das Konto „Haushaltskonto“ ist bis 30.09.2026 abgestimmt. Diese '
        'Änderung verschiebt seinen Stand ab dem 15.09.2026 um -${euro(100)}; die Abgleiche '
        'danach weichen dann ab.';
    expect(_baender(tester), [gegenAbgleich]);
    final kaestchen = find.widgetWithText(
        CheckboxListTile, 'Gegenbuchung auf „Haushaltskonto“ vom 15.09.2026 mit löschen');
    await _tippe(tester, kaestchen);
    expect(_baender(tester), isEmpty);
    await _tippe(tester, kaestchen);
    expect(_baender(tester), [gegenAbgleich]);
    await _tippe(tester, find.text('Abbrechen').last);
    await _tippe(tester, find.text('Abbrechen').last);

    // Über die Jahresgrenze: Das Band zum abgeschlossenen Jahr der
    // Gegenbuchung steht zuerst und nur mit Haken.
    final (alt, neu) = await _paar(
      tester,
      db,
      von: k.giro,
      nach: k.tagesgeld,
      abgang: DateTime.utc(2025, 12, 31),
      zugang: DateTime.utc(2026, 1, 2),
      betrag: 100,
      beschreibung: 'Jahresübertrag',
    );
    await _oeffne(
      tester,
      BuchungDialog(bisher: (await _zeile(tester, db, neu))!, vorgabeDatum: beispielStichtag),
    );
    await loeschen();
    final jahresgrenze = find.widgetWithText(
        CheckboxListTile, 'Gegenbuchung auf „Giro Alltag“ vom 31.12.2025 mit löschen');
    expect(_baender(tester), hasLength(1));
    expect(_baender(tester).first, startsWith(abschluss));
    await _tippe(tester, jahresgrenze);
    expect(_baender(tester), isEmpty);
    await _tippe(tester, jahresgrenze);
    expect(_baender(tester).single, startsWith(abschluss));
    await _tippe(tester, find.text('Abbrechen').last);
    await _tippe(tester, find.text('Abbrechen').last);
    await _oeffne(
      tester,
      BuchungDialog(bisher: (await _zeile(tester, db, alt))!, vorgabeDatum: beispielStichtag),
    );
    await loeschen();
    expect(_baender(tester).single, startsWith(abschluss));
    await _tippe(tester, find.text('Abbrechen').last);
    await _tippe(tester, find.text('Abbrechen').last);

    // Ein gespeichertes geschlossenes oder unbekanntes Gegenkonto bleibt stehen.
    for (final (gegenkonto, anzeige) in [
      (k.karteAlt, 'Karte alt (geschlossen am 31.03.2026)'),
      (999, 'unbekanntes Konto'),
    ]) {
      final id = await _lege(
          tester,
          db,
          BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 3, 15),
            beschreibung: 'Ausgleich $gegenkonto',
            kategorie: buchungskategorieUmbuchung,
            typ: buchungstypUmbuchungAbgang,
            betrag: 50,
            kontoId: Value(k.giro),
            gegenkontoId: Value(gegenkonto),
          ));
      await _bearbeite(tester, db, 'Ausgleich $gegenkonto');
      expect(_wert(tester, 'Gegenkonto'), gegenkonto);
      expect(_werte(tester, 'Gegenkonto').last, gegenkonto);
      expect(
        find.descendant(of: _kontoauswahl('Gegenkonto'), matching: find.text(anzeige)),
        findsOneWidget,
      );
      if (find.text(_anlegen).evaluate().isNotEmpty) {
        await _tippe(tester, find.widgetWithText(CheckboxListTile, _anlegen));
      }
      await _eingeben(tester, 'Betrag', '55');
      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      final gespeichert = (await _zeile(tester, db, id))!;
      expect((gespeichert.gegenkontoId, gespeichert.betrag), (gegenkonto, 55.0));
    }
    await beendeApp(tester);
  });

  group('Steuerbeleg', () {
    const alsBeleg = 'Als Steuerbeleg …';
    bool frei(WidgetTester tester) =>
        tester.widget<TextButton>(find.widgetWithText(TextButton, alsBeleg)).onPressed != null;
    List<String> glatt(WidgetTester tester) =>
        [for (final b in _baender(tester)) b.replaceAll('\u00a0', ' ')];

    testWidgets('das vorbelegte „Gegenbuchung anlegen“ sperrt nicht, sein Umschalten schon',
        (tester) async {
      final (db, k) = await starteBeispielhaushalt(tester);
      await _lege(
          tester,
          db,
          BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 11, 12),
            beschreibung: 'Altersvorsorge',
            kategorie: 'Sparen & Vorsorge',
            typ: buchungstypAusgabe,
            betrag: 150,
            kontoId: Value(k.giro),
            gegenkontoId: Value(k.tagesgeld),
          ));
      await _bearbeite(tester, db, 'Altersvorsorge');
      expect(_haken(tester, _anlegen), isTrue);
      expect(frei(tester), isTrue);
      await _tippe(tester, find.widgetWithText(CheckboxListTile, _anlegen));
      expect(frei(tester), isFalse);
      await beendeApp(tester);
    });

    testWidgets('solange die Konten laden, sperrt ihr leeres Feld nicht', (tester) async {
      var laedt = false;
      final nie = StreamController<List<KontoZeile>>();
      addTearDown(nie.close);
      final (db, k) = await starteBeispielhaushalt(tester, ueberschreiben: [
        kontenProvider.overrideWith((ref) => laedt
            ? nie.stream
            : ref.watch(kontenRepositoryProvider).beobachteKonten()),
      ]);
      final id = await _lege(
          tester,
          db,
          BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 11, 12),
            beschreibung: 'Malerarbeiten Flur',
            kategorie: 'Wohnen',
            typ: buchungstypAusgabe,
            betrag: 480,
            kontoId: Value(k.haushalt),
          ));
      final zeile = (await _zeile(tester, db, id))!;
      laedt = true;
      _container(tester).invalidate(kontenProvider);
      unawaited(showDialog<Object?>(
        context: tester.element(find.byType(Scaffold).first),
        builder: (_) => BuchungDialog(bisher: zeile, vorgabeDatum: beispielStichtag),
      ));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(_kontoauswahl('Konto'), findsNothing);
      expect(frei(tester), isTrue);
      await beendeApp(tester);
    });

    testWidgets('Löschen mit Gegenbuchung: zwei Kästchen, die Bänder zuletzt', (tester) async {
      final (db, k) = await starteBeispielhaushalt(tester);
      // Eine Sparrate samt Eingang; am Abgang hängt ein Beleg.
      Future<int> seite(String text, String kategorie, String typ, int konto, int gegen) => _lege(
          tester,
          db,
          BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 11, 12),
            beschreibung: text,
            kategorie: kategorie,
            typ: typ,
            betrag: 480,
            kontoId: Value(konto),
            gegenkontoId: Value(gegen),
          ));
      final ab = await seite(
          'Altersvorsorge', 'Sparen & Vorsorge', buchungstypAusgabe, k.giro, k.tagesgeld);
      final zu = await seite('Eingang Altersvorsorge', buchungskategorieUmbuchung,
          buchungstypUmbuchungZugang, k.tagesgeld, k.giro);
      final beleg = await tester.runAsync(() => _steuerbeleg(db, buchung: ab));
      await tester.pumpAndSettle();
      await _bearbeite(tester, db, 'Altersvorsorge');
      await _tippe(tester, find.text('Löschen'));
      List<(String, bool?)> kaestchen() => [
            for (final x in tester.widgetList<CheckboxListTile>(find.descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(CheckboxListTile),
            )))
              ((x.title! as Text).data!.replaceAll('\u00a0', ' '), x.value),
          ];
      const gegen = 'Gegenbuchung auf „Tagesgeld Beispielbank“ vom 12.11.2026 mit löschen';
      const mitBeleg = 'Steuerbeleg vom 02.11.2026 über 480,00 € mit löschen';
      expect(kaestchen(), [(gegen, true), (mitBeleg, false)]);
      expect(glatt(tester).last, 'Der Steuerbeleg bleibt und zählt weiter.');
      // Eine Umbuchung hat nie einen verbundenen Beleg.
      expect(glatt(tester), isNot(contains(contains('zur Gegenbuchung'))));
      await _tippe(tester, find.text('Löschen').last);
      expect(await _zeile(tester, db, ab), isNull);
      expect(await _zeile(tester, db, zu), isNull);
      final zeile = (await tester.runAsync(() => db.select(db.steuerbelege).get()))!.single;
      expect((zeile.id, zeile.buchungId), (beleg, null));
      await beendeApp(tester);
    });

    testWidgets('beide Kästchen: Nur der eigene Beleg geht, die übrigen sind gelöst',
        (tester) async {
      final (db, k) = await starteBeispielhaushalt(tester);
      Future<int> seite(String text, String kategorie, String typ, int konto, int gegen) => _lege(
          tester,
          db,
          BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 11, 12),
            beschreibung: text,
            kategorie: kategorie,
            typ: typ,
            betrag: 480,
            kontoId: Value(konto),
            gegenkontoId: Value(gegen),
          ));
      final ab = await seite(
          'Altersvorsorge', 'Sparen & Vorsorge', buchungstypAusgabe, k.giro, k.tagesgeld);
      final zu = await seite('Eingang Altersvorsorge', buchungskategorieUmbuchung,
          buchungstypUmbuchungZugang, k.tagesgeld, k.giro);
      // Einzeln, damit die Anzeige zwischen den Schritten nachkommt.
      Future<int> beleg(double betrag, int buchung, [String? herkunft]) async {
        final id = await tester.runAsync(
            () => _steuerbeleg(db, betrag: betrag, buchung: buchung, herkunft: herkunft));
        await tester.pumpAndSettle();
        return id!;
      }

      await beleg(480, ab);
      // Den aus der Nebenkostenabrechnung löscht die App hier nie.
      final abrechnung = await beleg(70, ab, belegherkunftNebenkosten);
      // Der dritte nennt die Gegenbuchung; zu einer Umbuchung gehört kein Beleg.
      final fremd = await beleg(90, zu);
      await _bearbeite(tester, db, 'Altersvorsorge');
      await _tippe(tester, find.text('Löschen'));
      await _tippe(tester, find.widgetWithText(CheckboxListTile,
          'Steuerbeleg vom 02.11.2026 über ${euro(480)} mit löschen'));
      expect([
        for (final x in tester.widgetList<CheckboxListTile>(find.byType(CheckboxListTile))) x.value,
      ], [true, true]);
      expect(glatt(tester), isNot(contains(startsWith('Der Steuerbeleg'))));
      await _tippe(tester, find.text('Löschen').last);
      expect(await _zeile(tester, db, ab), isNull);
      expect(await _zeile(tester, db, zu), isNull);
      final belege = (await tester.runAsync(() => db.select(db.steuerbelege).get()))!;
      expect([for (final b in belege) (b.id, b.buchungId, b.herkunft)], [
        (abrechnung, null, belegherkunftNebenkosten),
        (fremd, null, null),
      ]);
      await beendeApp(tester);
    });

    testWidgets('Löschen eines Eingangs: Der Beleg der Gegenbuchung bleibt', (tester) async {
      final (db, k) = await starteBeispielhaushalt(tester);
      final ab = await _lege(
          tester,
          db,
          BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 11, 12),
            beschreibung: 'Altersvorsorge',
            kategorie: 'Sparen & Vorsorge',
            typ: buchungstypAusgabe,
            betrag: 480,
            kontoId: Value(k.giro),
            gegenkontoId: Value(k.tagesgeld),
          ));
      await _lege(
          tester,
          db,
          BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 11, 12),
            beschreibung: 'Eingang Altersvorsorge',
            kategorie: buchungskategorieUmbuchung,
            typ: buchungstypUmbuchungZugang,
            betrag: 480,
            kontoId: Value(k.tagesgeld),
            gegenkontoId: Value(k.giro),
          ));
      await tester.runAsync(() => _steuerbeleg(db, buchung: ab));
      await tester.pumpAndSettle();
      await _bearbeite(tester, db, 'Eingang Altersvorsorge');
      await _tippe(tester, find.text('Löschen'));
      const satz = 'Der Steuerbeleg zur Gegenbuchung bleibt und zählt weiter.';
      expect(find.byType(CheckboxListTile), findsOneWidget);
      expect(glatt(tester).last, satz);
      // Ohne den Haken bleibt die Gegenbuchung selbst; der Satz entfällt.
      await _tippe(tester, find.byType(CheckboxListTile));
      expect(glatt(tester), isNot(contains(satz)));
      await _tippe(tester, find.byType(CheckboxListTile));
      await _tippe(tester, find.text('Löschen').last);
      expect(await _zeile(tester, db, ab), isNull);
      final zeile = (await tester.runAsync(() => db.select(db.steuerbelege).get()))!.single;
      expect((zeile.betrag, zeile.buchungId), (480.0, null));
      await beendeApp(tester);
    });
  });
}
