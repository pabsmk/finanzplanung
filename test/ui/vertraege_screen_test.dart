import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart' show datenbankProvider;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/belegverweise.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/erledigte_termine_repository.dart';
import 'package:finanzplanung/data/kontoimport_repository.dart' show KontoimportRepository;
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/data/zahlungen_repository.dart';
import 'package:finanzplanung/domain/konten/konten.dart' show kontoartTagesgeld;
import 'package:finanzplanung/domain/vertraege/vertragsfristen.dart';
import 'package:finanzplanung/domain/vertraege/vertragslauf.dart';
import 'package:finanzplanung/domain/vertraege/zahlungscheck.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontoimport_anbieter.dart'
    show kontoimportRepositoryProvider;
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart'
    show Belegquellen, belegquellenProvider;
import 'package:finanzplanung/ui/steuer/steuer_dialoge.dart' show BelegDialog;
import 'package:finanzplanung/ui/termine/termine_anbieter.dart'
    show erledigteTermineRepositoryProvider, terminlisteProvider;
import 'package:finanzplanung/ui/vertraege/beitragsverlauf_karte.dart';
import 'package:finanzplanung/ui/vertraege/vertrag_dialog.dart';
import 'package:finanzplanung/ui/vertraege/vertrag_status.dart';
import 'package:finanzplanung/ui/vertraege/vertraege_anbieter.dart';
import 'package:finanzplanung/ui/vertraege/vertraege_screen.dart';
import 'package:finanzplanung/ui/vertraege/zahlung_dialog.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/dialograhmen.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/widgets/wertetabelle.dart';
import 'package:finanzplanung/ui/widgets/zweizeilig.dart';
import 'package:finanzplanung/ui/zahlungen/zahlungen_anbieter.dart';
import 'package:finanzplanung/ui/zahlungen/zahlungshinweise.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'mappe_daten.dart';
import 'test_app.dart';

/// Drei Verträge nach dem Muster der Finanzmappe: einer mit abweichender
/// Zahlung, einer mit bald ablaufender Frist, einer gekündigt.
Future<void> _beispielvertraege(AppDatenbank db) async {
  VertraegeCompanion vertrag(
    String name,
    String anbieter,
    String kategorie,
    double betrag, {
    String status = 'Aktiv',
    String nummer = '',
    required DateTime beginn,
    required int mlz,
    required int verlaengerung,
    required int frist,
  }) =>
      VertraegeCompanion.insert(
        name: name,
        anbieter: Value(anbieter),
        kategorie: kategorie,
        vertragsnummer: Value(nummer),
        betrag: betrag,
        intervall: 'monatlich',
        status: Value(status),
        beginn: Value(beginn),
        mindestlaufzeitMonate: Value(mlz),
        verlaengerungMonate: Value(verlaengerung),
        kuendigungsfristMonate: Value(frist),
      );

  await db.batch((b) => b.insertAll(db.vertraege, [
        vertrag('Strom', 'Stadtwerke', 'Energie', 95,
            nummer: 'ST-48213',
            beginn: DateTime.utc(2025, 6, 1),
            mlz: 12,
            verlaengerung: 12,
            frist: 1),
        vertrag('Internet & Festnetz', 'NetSpeed DSL', 'Kommunikation & Medien', 39.99,
            beginn: DateTime.utc(2025, 2, 1), mlz: 24, verlaengerung: 1, frist: 1),
        vertrag('Zeitschriften-Abo', 'Leselust Verlag', 'Kommunikation & Medien', 7.99,
            status: 'Gekündigt',
            beginn: DateTime.utc(2025, 1, 1),
            mlz: 12,
            verlaengerung: 1,
            frist: 1),
      ]));
  await VertraegeRepository(db)
      .zahlungErfassen(vertrag: 'Strom', datum: DateTime.utc(2026, 11, 2), betrag: 105);
}

Future<void> _oeffneVertraege(WidgetTester tester) async {
  await tester.tap(find.text('Verträge'));
  await tester.pumpAndSettle();
}

/// Öffnet den gespeicherten Vertrag [name] zum Bearbeiten: aus der Liste in
/// seine Ansicht und dort „Bearbeiten“.
Future<void> _vertragBearbeiten(WidgetTester tester, String name) async {
  if (find.text('Alle Verträge').evaluate().isNotEmpty) {
    await tester.tap(find.text('Alle Verträge'));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.text(name));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Bearbeiten'));
  await tester.pumpAndSettle();
}

/// Tippt auf [ziel]; die Vertragsansicht rollt als Ganzes, darum erst ins Bild.
Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Drückt [taste] mit gehaltener Strg-Taste.
Future<void> _strg(WidgetTester tester, LogicalKeyboardKey taste) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(taste);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

Finder _auswahl(String bezeichnung) =>
    find.widgetWithText(DropdownButtonFormField<String>, bezeichnung);

/// Die gewählte Einheit [einheit] im Feld „Kündigungsfrist“.
Finder _einheit(String einheit) =>
    find.descendant(of: _feld('Kündigungsfrist'), matching: find.text(einheit));

/// Text im Feld [bezeichnung].
String _inhalt(WidgetTester tester, String bezeichnung) =>
    tester.widget<TextFormField>(_feld(bezeichnung)).controller!.text;

/// Wählt im Auswahlfeld [bezeichnung] den Eintrag [wert].
Future<void> _waehle(WidgetTester tester, String bezeichnung, String wert) async {
  await tester.tap(_auswahl(bezeichnung));
  await tester.pumpAndSettle();
  // Der gewählte Wert steht auch im Feld; der Eintrag des Menüs liegt obenauf.
  await tester.tap(find.text(wert).last);
  await tester.pumpAndSettle();
}

/// Verlässt das gerade bearbeitete Feld, damit ein Datumsfeld seine Kurzform
/// ausschreibt.
Future<void> _feldVerlassen(WidgetTester tester) async {
  await tester.tap(_feld('Anbieter'));
  await tester.pump();
}

/// Der gespeicherte Vertrag [name].
Future<VertragZeile> _gespeichert(WidgetTester tester, AppDatenbank db, String name) async =>
    (await tester.runAsync(
      () => (db.select(db.vertraege)..where((v) => v.name.equals(name))).getSingle(),
    ))!;

/// Ob der Text [text] ganz zu lesen ist, ohne „…“ am Ende.
bool _ganz(WidgetTester tester, String text) =>
    !tester.renderObject<RenderParagraph>(find.text(text)).didExceedMaxLines;

/// Ändert einen der Beispielverträge direkt in der Datenbank.
Future<void> _aendere(AppDatenbank db, String name, VertraegeCompanion daten) async {
  final geaendert =
      await (db.update(db.vertraege)..where((v) => v.name.equals(name))).write(daten);
  expect(geaendert, 1);
}

/// Legt für den Beispielvertrag [name] eine Beitragsänderung an.
Future<void> _beitrag(AppDatenbank db, String name, DateTime gueltigAb, double betrag) async {
  final vertrag =
      await (db.select(db.vertraege)..where((v) => v.name.equals(name))).getSingle();
  await db.into(db.beitragsaenderungen).insert(BeitragsaenderungenCompanion.insert(
        vertragId: vertrag.id,
        gueltigAb: gueltigAb,
        betrag: betrag,
      ));
}

/// Typ des Chips mit dem Text [text]; der Chip muss genau einmal da sein.
StatusTyp _chip(WidgetTester tester, String text) =>
    tester.widget<StatusChip>(find.widgetWithText(StatusChip, text)).typ;

/// Legt einen Vertrag an, der nicht monatlich zahlt; ohne Angabe jährlich.
Future<void> _rhythmusvertrag(
  AppDatenbank db,
  String name, {
  required double betrag,
  String intervall = 'jährlich',
  DateTime? beginn,
  DateTime? vertragsjahrAb,
}) =>
    db.into(db.vertraege).insert(VertraegeCompanion.insert(
          name: name,
          kategorie: 'Versicherungen',
          betrag: betrag,
          intervall: intervall,
          beginn: Value(beginn),
          laufzeitAb: Value(vertragsjahrAb),
        ));

/// Hakt die Kündigungsfrist des Vertrags [name] zum Ende [ende] mit einer
/// Notiz ab – so, wie es die Terminliste tut.
Future<void> _fristMitNotiz(AppDatenbank db, String name, DateTime ende) async {
  final vertrag =
      await (db.select(db.vertraege)..where((v) => v.name.equals(name))).getSingle();
  await ErledigteTermineRepository(db).fristGeprueftAbhaken(
    vertragId: vertrag.id,
    kuendbaresEnde: ende,
    erledigtAm: DateTime.utc(2026, 12, 1),
    notiz: 'Angebote verglichen, bleibt',
    bezeichnung: 'Kündigungsfrist: $name',
  );
}

/// Die Einträge im Verlauf der erledigten Termine als (Art, Kennung, Anlass,
/// erledigt am, Notiz, Bezeichnung, Bereich).
Future<List<(String, String, String, DateTime, String, String, String)>> _verlauf(
  WidgetTester tester,
  AppDatenbank db,
) async =>
    [
      for (final e in (await tester.runAsync(() => db.select(db.erledigteTermine).get()))!)
        (e.art, e.kennung, e.anlass, e.erledigtAm, e.notiz, e.bezeichnung, e.bereich),
    ];

/// Ein Verlauf, der lesen, aber nicht schreiben kann – wie bei voller Platte.
class _WerfendesRepository extends ErledigteTermineRepository {
  _WerfendesRepository(super.db);

  @override
  Future<int> fristGeprueftAbhaken({
    required int vertragId,
    required DateTime kuendbaresEnde,
    required DateTime erledigtAm,
    String notiz = '',
    required String bezeichnung,
  }) =>
      Future.error(Exception('Platte voll'));

  @override
  Future<void> pruefungZuruecknehmen(int vertragId) => Future.error(Exception('Platte voll'));
}

/// Ersetzt den Verlauf der App durch einen, der beim Schreiben scheitert.
final _werfendesRepository = erledigteTermineRepositoryProvider
    .overrideWith((ref) => _WerfendesRepository(ref.watch(datenbankProvider)));

/// Die Tooltips der Spalte „Intervall“ mit der nächsten Fälligkeit.
final _faelligkeiten = find.byWidgetPredicate(
  (w) => w is Tooltip && (w.message ?? '').startsWith('Nächste Fälligkeit: '),
);

/// Der Tooltip der Spalte „Intervall“ mit genau dieser Meldung.
Finder _faelligkeit(String meldung) =>
    find.byWidgetPredicate((w) => w is Tooltip && w.message == meldung);

/// Der Strom-Vertrag der Beispiele als Zeile, mit abweichenden Angaben.
VertragZeile _zeile({
  String status = 'Aktiv',
  int verlaengerung = 12,
  int frist = 1,
  int? fristTage,
  DateTime? endetAm,
  DateTime? fristGeprueftBis,
}) =>
    VertragZeile(
      id: 1,
      name: 'Strom',
      anbieter: 'Stadtwerke',
      kategorie: 'Energie',
      vertragsnummer: '',
      betrag: 95,
      intervall: 'monatlich',
      status: status,
      beginn: DateTime.utc(2025, 6, 1),
      mindestlaufzeitMonate: 12,
      verlaengerungMonate: verlaengerung,
      kuendigungsfristMonate: frist,
      endetAm: endetAm,
      fristGeprueftBis: fristGeprueftBis,
      kuendigungsfristTage: fristTage,
    );

/// Rechnet zu [v] Lauf, Fristen und Zahlungscheck am Teststichtag, so wie die
/// Vertragsübersicht es tut.
VertragMitStand _mitStand(VertragZeile v) {
  final stichtag = DateTime.utc(2026, 12, 3);
  final aktiv = v.status == statusAktiv;
  final lauf = Vertragslauf(
    betrag: v.betrag,
    zahlungenProJahr: 12,
    beginn: v.beginn,
    endetAm: v.endetAm,
    statusAktiv: aktiv,
    stichtag: stichtag,
    planjahr: 2026,
    toleranzTage: 5,
  );
  return VertragMitStand(
    vertrag: v,
    beitraege: const [],
    lauf: lauf,
    fristen: berechneVertragsfristen(
      beginn: v.beginn,
      mindestlaufzeitMonate: v.mindestlaufzeitMonate,
      verlaengerungMonate: v.verlaengerungMonate,
      kuendigungsfristMonate: v.kuendigungsfristMonate,
      aktiv: aktiv,
      stichtag: stichtag,
      warnfristTage: 30,
      endetAm: v.endetAm,
      jederzeitKuendbar: v.jederzeitKuendbar ?? false,
      fristGeprueftBis: v.fristGeprueftBis,
      kuendigungsfristTage: v.kuendigungsfristTage,
      laufzeitAb: v.laufzeitAb,
    ),
    zahlungen: berechneZahlungsstand(
      betrag: v.betrag,
      zahlungenProJahr: 12,
      aktiv: lauf.zaehlt,
      zahlungen: const [],
      stichtag: stichtag,
      planjahr: 2026,
      toleranzTage: 5,
    ),
  );
}

/// Ein Kontoimport, der die Stichwörter zu einem Vertrag nicht zählen kann.
class _OhneZaehlung extends KontoimportRepository {
  _OhneZaehlung(super.db);

  @override
  Future<int> stichwoerterAuf({required bool kredit, required String name}) =>
      Future.error(StateError('gesperrt'));
}

/// Öffnet aus der Ansicht eines Vertrags die Rückfrage „Vertrag löschen?“.
Future<void> _vertragLoeschenFragen(WidgetTester tester) async {
  await _tippe(tester, find.text('Bearbeiten'));
  await _tippe(tester, find.text('Löschen'));
  expect(find.text('Vertrag löschen?'), findsOneWidget);
}

/// Hält das Ändern und Löschen einer Zahlung an, bis [frei] fertig ist.
class _LangsameZahlungen extends ZahlungenRepository {
  _LangsameZahlungen(super.db, this.frei);

  final Completer<void> frei;
  int aufrufe = 0;

  @override
  Future<void> aendern(
    int id, {
    required bool kredit,
    required String zuordnung,
    required String zahlungsart,
    required DateTime datum,
    required double betrag,
    required String notiz,
    String? gezahltVon,
    int? kontoId,
    bool? eingang,
  }) {
    aufrufe++;
    return frei.future;
  }

  @override
  Future<void> loeschen(int id, {required bool kredit, bool mitBeleg = false}) {
    aufrufe++;
    return frei.future;
  }
}

/// Hält das Erfassen einer Zahlung an, bis [frei] fertig ist.
class _LangsamesErfassen extends VertraegeRepository {
  _LangsamesErfassen(super.db, this.frei);

  final Completer<void> frei;
  int aufrufe = 0;

  @override
  Future<void> zahlungErfassen({
    required String vertrag,
    required DateTime datum,
    required double betrag,
    String notiz = '',
    int? kontoId,
    bool eingang = false,
  }) async {
    aufrufe++;
    await frei.future;
    await super.zahlungErfassen(
      vertrag: vertrag,
      datum: datum,
      betrag: betrag,
      notiz: notiz,
      kontoId: kontoId,
      eingang: eingang,
    );
  }
}

void main() {
  testWidgets('zeigt Verträge mit Kündigungsfrist und Zahlungscheck', (tester) async {
    await starteApp(tester, vorbereiten: _beispielvertraege);
    await _oeffneVertraege(tester);

    expect(find.textContaining('3 Verträge'), findsOneWidget);
    expect(find.textContaining('1 Kündigungsfrist läuft bald ab'), findsOneWidget);
    // Strom: Frist weit entfernt, letzte Zahlung 10 € über dem Vertrag.
    expect(find.text('OK · 148 Tage'), findsOneWidget);
    expect(find.text('Betrag weicht ab'), findsOneWidget);
    // Internet: Kündigung nur noch bis 31.12. möglich, noch keine Zahlung.
    expect(find.text('Frist in 28 Tagen'), findsOneWidget);
    expect(find.text('Keine Zahlung erfasst'), findsOneWidget);
    // „Gekündigt“ steht im Filter; das Zeitschriften-Abo hat kein Enddatum.
    expect(find.text('Gekündigt'), findsOneWidget);
    expect(find.text('Gekündigt · Ende fehlt'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('die Kündigungsfrist zeigt Ende, „jederzeit kündbar“ und fehlendes Ende',
      (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await _beispielvertraege(db);
      await _aendere(
          db, 'Internet & Festnetz', VertraegeCompanion(endetAm: Value(DateTime.utc(2027, 1, 31))));
      await _aendere(db, 'Strom', const VertraegeCompanion(jederzeitKuendbar: Value(true)));
    });
    await _oeffneVertraege(tester);

    expect(_chip(tester, 'Endet am 31.01.2027'), StatusTyp.neutral);
    expect(_chip(tester, 'Jederzeit kündbar'), StatusTyp.positiv);
    expect(_chip(tester, 'Gekündigt · Ende fehlt'), StatusTyp.neutral);
    expect(find.text('Frist in 28 Tagen'), findsNothing);
    expect(find.text('OK · 148 Tage'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('die Kündigungsfrist zeigt ein vergangenes Ende und eine geprüfte Frist',
      (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await _beispielvertraege(db);
      await _aendere(db, 'Internet & Festnetz',
          VertraegeCompanion(endetAm: Value(DateTime.utc(2026, 11, 30))));
      await _aendere(
          db, 'Strom', VertraegeCompanion(fristGeprueftBis: Value(DateTime.utc(2027, 5, 31))));
    });
    await _oeffneVertraege(tester);

    expect(_chip(tester, 'Beendet am 30.11.2026'), StatusTyp.neutral);
    expect(_chip(tester, 'Verlängert bis 31.05.2028'), StatusTyp.positiv);
    expect(find.text('OK · 148 Tage'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('„Kündigen bis“ steht nur bei offener Frist, sonst „–“', (tester) async {
    await starteApp(tester, vorbereiten: _beispielvertraege);
    await _oeffneVertraege(tester);

    // Das gekündigte Zeitschriften-Abo hätte rechnerisch auch den 31.12.2026.
    expect(find.text('31.12.2026'), findsOneWidget);
    expect(find.text('30.04.2027'), findsOneWidget);
    // Ein „–“ in „Kündigen bis“, das andere ist der Zahlungscheck des Abos.
    expect(find.text('–'), findsNWidgets(2));
    expect(find.descendant(of: find.byType(StatusChip), matching: find.text('–')), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('der Betrag zeigt darunter die nächste Beitragsänderung', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await _beispielvertraege(db);
      await _beitrag(db, 'Strom', DateTime.utc(2027, 2, 1), 105);
    });
    await _oeffneVertraege(tester);

    final zelle = tester.widget<Zweizeilig>(find.byType(Zweizeilig));
    expect(zelle.oben, euro(95));
    expect(zelle.unten, 'ab 02/2027: ${euro(105)}');
    expect(zelle.rechts, isTrue);
    expect(zelle.ganz, isTrue);
    // Die übrigen Verträge haben nur eine Zeile.
    expect(find.text(euro(39.99)), findsOneWidget);
    expect(find.text(euro(7.99)), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein großer nächster Beitrag steht ganz in der Spalte „Betrag“', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await _beispielvertraege(db);
      await _beitrag(db, 'Strom', DateTime.utc(2027, 11, 1), 12345.67);
    });
    await _oeffneVertraege(tester);

    final zeile = find.text('ab 11/2027: ${euro(12345.67)}');
    expect(zeile, findsOneWidget);
    // Nicht gekürzt – und nicht breiter als die Spalte.
    expect(tester.renderObject<RenderParagraph>(zeile).didExceedMaxLines, isFalse);
    expect(tester.getSize(find.byType(Zweizeilig)).width, lessThanOrEqualTo(132));
    await beendeApp(tester);
  });

  testWidgets('ein befristeter Vertrag steht nach seinem Ende unter „Gekündigt“',
      (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await _beispielvertraege(db);
      await _aendere(db, 'Internet & Festnetz',
          VertraegeCompanion(endetAm: Value(DateTime.utc(2026, 11, 30))));
    });
    await _oeffneVertraege(tester);

    await tester.tap(find.text('Aktiv'));
    await tester.pumpAndSettle();
    expect(find.text('Strom'), findsOneWidget);
    expect(find.text('Internet & Festnetz'), findsNothing);
    expect(find.text('Zeitschriften-Abo'), findsNothing);

    await tester.tap(find.text('Gekündigt'));
    await tester.pumpAndSettle();
    expect(find.text('Strom'), findsNothing);
    expect(find.text('Internet & Festnetz'), findsOneWidget);
    expect(find.text('Zeitschriften-Abo'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('die Kopfsumme zählt, was am Stichtag läuft', (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      await _beispielvertraege(db);
      await _aendere(db, 'Zeitschriften-Abo',
          VertraegeCompanion(endetAm: Value(DateTime.utc(2026, 12, 31))));
    });
    await _oeffneVertraege(tester);
    // 95 + 39,99 + 7,99: Das gekündigte Abo läuft bis zu seinem Ende.
    expect(find.textContaining('${euro(142.98)} pro Monat'), findsOneWidget);

    await tester.runAsync(() => _aendere(
        db, 'Zeitschriften-Abo', const VertraegeCompanion(endetAm: Value(null))));
    await tester.pumpAndSettle();
    expect(find.textContaining('${euro(134.99)} pro Monat'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('die Liste hat sieben Spalten mit festen Breiten', (tester) async {
    await starteApp(tester, vorbereiten: _beispielvertraege);
    await _oeffneVertraege(tester);

    final tabelle = tester.widget<Datentabelle>(find.byType(Datentabelle));
    expect(tabelle.mindestbreite, 1120);
    expect([for (final s in tabelle.spalten) s.titel], [
      'Vertrag',
      'Kategorie',
      'Betrag',
      'Intervall',
      'Kündigen bis',
      'Kündigungsfrist',
      'Zahlungscheck',
    ]);
    expect([for (final s in tabelle.spalten) s.breite], [null, 168, 132, 88, 88, 184, 172]);
    expect([for (final s in tabelle.spalten) s.rechts],
        [false, false, true, false, false, false, false]);
    await beendeApp(tester);
  });

  testWidgets('unter dem Intervall steht bei Jahresbeiträgen die nächste Fälligkeit',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneVertraege(tester);

    // Nur die drei jährlich zahlenden Verträge der Mappe; die übrigen zahlen
    // monatlich und bleiben einzeilig.
    expect(_faelligkeiten, findsNWidgets(3));
    expect(find.descendant(of: find.byType(Zweizeilig), matching: find.text('monatlich')),
        findsNothing);
    expect(find.text('monatlich'), findsWidgets);
    for (final (name, tag, betrag) in [
      ('Kfz-Versicherung', '02.01.2027', 540.0),
      ('Hausratversicherung', '01.07.2027', 98.0),
      ('Privathaftpflicht', '01.07.2027', 65.0),
    ]) {
      final zelle = _faelligkeit('Nächste Fälligkeit: $tag · ${euro(betrag)}');
      expect(zelle, findsOneWidget, reason: name);
      final zweizeilig =
          tester.widget<Zweizeilig>(find.descendant(of: zelle, matching: find.byType(Zweizeilig)));
      expect((zweizeilig.oben, zweizeilig.unten), ('jährlich', tag), reason: name);
      // Oben wie die einzeilige Zelle, unten klein in der Nebenfarbe.
      expect(zweizeilig.obenNormal, isTrue);
      expect(zweizeilig.obenFarbe, AppFarben.textSekundaer);
      expect(zweizeilig.untenFarbe, AppFarben.textSekundaer);
      // In der Zeile des Vertrags.
      expect(tester.getCenter(zelle).dy, closeTo(tester.getCenter(find.text(name)).dy, 20),
          reason: name);
    }
    await beendeApp(tester);
  });

  testWidgets('ein überfälliger Jahresbeitrag steht unter dem Intervall und in der Terminliste',
      (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await _beispielvertraege(db);
      await _rhythmusvertrag(db, 'Gebäudeversicherung',
          betrag: 240, beginn: DateTime.utc(2023, 7, 1));
      await VertraegeRepository(db).zahlungErfassen(
          vertrag: 'Gebäudeversicherung', datum: DateTime.utc(2025, 7, 1), betrag: 240);
    });
    await _oeffneVertraege(tester);

    // Die Liste nennt die Fälligkeit des Zahlungschecks, auch überfällig.
    final zelle = _faelligkeit('Nächste Fälligkeit: 01.07.2026 · ${euro(240)}');
    expect(zelle, findsOneWidget);
    expect(find.descendant(of: zelle, matching: find.text('01.07.2026')), findsOneWidget);
    expect(_chip(tester, 'Zahlung überfällig'), StatusTyp.kritisch);
    expect(
      tester.getCenter(find.widgetWithText(StatusChip, 'Zahlung überfällig')).dy,
      closeTo(tester.getCenter(zelle).dy, 20),
    );

    // Die Terminliste rückt den Beitrag nach 30 Tagen im Rhythmus weiter.
    await tester.tap(find.text('Termine & Fristen'));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
    final termine = container.read(terminlisteProvider).requireValue.termine;
    expect(
      [
        for (final t in termine)
          if (t.eintrag.bezeichnung.startsWith('Beitrag fällig: '))
            (t.eintrag.bezeichnung, datumText(t.datum)),
      ],
      [('Beitrag fällig: Gebäudeversicherung (${euro(240)})', '01.07.2027')],
    );
    await beendeApp(tester);
  });

  testWidgets('ohne Zahlung steht unter dem Intervall der Beitragstermin', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await _beispielvertraege(db);
      await _rhythmusvertrag(db, 'Wohngebäude',
          betrag: 120,
          beginn: DateTime.utc(2024, 3, 15),
          vertragsjahrAb: DateTime.utc(2025, 1, 1));
      await _rhythmusvertrag(db, 'Rechtsschutz',
          betrag: 80, intervall: 'halbjährlich', beginn: DateTime.utc(2024, 3, 15));
      // Gekündigt ohne Ende: kein Termin, einzeilig wie bisher.
      await db.into(db.vertraege).insert(VertraegeCompanion.insert(
            name: 'Unfallversicherung',
            kategorie: 'Versicherungen',
            betrag: 60,
            intervall: 'jährlich',
            status: const Value('Gekündigt'),
            beginn: Value(DateTime.utc(2024, 3, 15)),
          ));
    });
    await _oeffneVertraege(tester);

    expect(_faelligkeiten, findsNWidgets(2));
    expect(_faelligkeit('Nächste Fälligkeit: 01.01.2027 · ${euro(120)}'), findsOneWidget);
    expect(_faelligkeit('Nächste Fälligkeit: 15.03.2027 · ${euro(80)}'), findsOneWidget);
    final zeilen = [for (final z in tester.widgetList<Zweizeilig>(find.byType(Zweizeilig))) z];
    expect([for (final z in zeilen) (z.oben, z.unten)],
        containsAll([('jährlich', '01.01.2027'), ('halbjährlich', '15.03.2027')]));
    expect(find.descendant(of: _faelligkeiten, matching: find.text('jährlich')), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('der Tooltip nennt den Beitrag am Zahltag; ohne Zahltag bleibt die Zelle einzeilig',
      (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await _beispielvertraege(db);
      // Der Beitrag steigt zwischen Stichtag und Zahltag.
      await _rhythmusvertrag(db, 'Wohngebäude', betrag: 100, beginn: DateTime.utc(2024, 3, 15));
      await _beitrag(db, 'Wohngebäude', DateTime.utc(2027, 1, 1), 130);
      // Ohne Beitrag, ohne Beginn und Vertragsjahr, mit Ende vor dem Zahltag:
      // jeweils kein Termin.
      await _rhythmusvertrag(db, 'Glasversicherung', betrag: 0, beginn: DateTime.utc(2024, 3, 15));
      await _rhythmusvertrag(db, 'Fahrradversicherung', betrag: 50);
      await db.into(db.vertraege).insert(VertraegeCompanion.insert(
            name: 'Reiseversicherung',
            kategorie: 'Versicherungen',
            betrag: 40,
            intervall: 'jährlich',
            status: const Value('Gekündigt'),
            beginn: Value(DateTime.utc(2024, 3, 15)),
            endetAm: Value(DateTime.utc(2027, 3, 14)),
          ));
    });
    await _oeffneVertraege(tester);

    expect(_faelligkeiten, findsOneWidget);
    expect(_faelligkeit('Nächste Fälligkeit: 15.03.2027 · ${euro(130)}'), findsOneWidget);
    for (final name in ['Glasversicherung', 'Fahrradversicherung', 'Reiseversicherung']) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    // Nur die Zelle des Wohngebäudes ist zweizeilig.
    expect(find.descendant(of: _faelligkeiten, matching: find.text('jährlich')), findsOneWidget);
    expect(find.text('jährlich'), findsNWidgets(4));
    await beendeApp(tester);
  });

  group('Kündigungsfrist als Text und Prüfung der Frist', () {
    test('die Frist steht in Monaten, Wochen oder Tagen', () {
      expect(kuendigungsfristText(_zeile(frist: 1)), 'Kündigungsfrist 1 Monat');
      expect(kuendigungsfristText(_zeile(frist: 3)), 'Kündigungsfrist 3 Monate');
      expect(kuendigungsfristText(_zeile(frist: 3, fristTage: 7)), 'Kündigungsfrist 1 Woche');
      expect(kuendigungsfristText(_zeile(fristTage: 14)), 'Kündigungsfrist 2 Wochen');
      expect(kuendigungsfristText(_zeile(fristTage: 10)), 'Kündigungsfrist 10 Tage');
      expect(kuendigungsfristText(_zeile(fristTage: 1)), 'Kündigungsfrist 1 Tag');
      expect(kuendigungsfristText(_zeile(frist: 0)), 'ohne Kündigungsfrist');
      expect(kuendigungsfristText(_zeile(frist: 2, fristTage: 0)), 'ohne Kündigungsfrist');
    });

    test('prüfen lässt sich nur eine offene Frist eines aktiven Vertrags ohne Enddatum', () {
      final offen = _mitStand(_zeile());
      expect(offen.fristen.fristOffen, isTrue);
      expect(fristPruefbar(offen), isTrue);
      expect(pruefungRuecknehmbar(offen), isFalse);

      expect(fristPruefbar(_mitStand(_zeile(endetAm: DateTime.utc(2027, 5, 31)))), isFalse);
      expect(fristPruefbar(_mitStand(_zeile(verlaengerung: 0))), isTrue);
      expect(fristPruefbar(_mitStand(_zeile(status: 'Gekündigt'))), isFalse);

      final geprueft = _mitStand(_zeile(fristGeprueftBis: DateTime.utc(2027, 5, 31)));
      expect(geprueft.fristen.hinweis, VertragsHinweis.verlaengert);
      expect(fristPruefbar(geprueft), isFalse);
      expect(pruefungRuecknehmbar(geprueft), isTrue);

      // Deckt die Prüfung das nächste Ende nicht mehr, gibt es nichts zurückzunehmen.
      final veraltet = _mitStand(_zeile(fristGeprueftBis: DateTime.utc(2026, 5, 31)));
      expect(pruefungRuecknehmbar(veraltet), isFalse);
      expect(fristPruefbar(veraltet), isTrue);
    });

    test('ohne Verlängerung beruhigt die Prüfung auch eine verstrichene Frist', () {
      final offen = _mitStand(_zeile(verlaengerung: 0));
      expect(fristChip(offen), (StatusTyp.kritisch, 'Abgelaufen – prüfen'));
      expect(pruefungRuecknehmbar(offen), isFalse);

      final geprueft =
          _mitStand(_zeile(verlaengerung: 0, fristGeprueftBis: DateTime.utc(2026, 5, 31)));
      expect(geprueft.fristen.hinweis, VertragsHinweis.fristGeprueft);
      expect(fristChip(geprueft), (StatusTyp.neutral, 'Frist geprüft'));
      expect(fristPruefbar(geprueft), isFalse);
      expect(pruefungRuecknehmbar(geprueft), isTrue);
    });
  });

  testWidgets('Filter und Suche schränken die Liste ein', (tester) async {
    await starteApp(tester, vorbereiten: _beispielvertraege);
    await _oeffneVertraege(tester);

    await tester.tap(find.text('Frist läuft bald ab'));
    await tester.pumpAndSettle();
    expect(find.text('Internet & Festnetz'), findsOneWidget);
    expect(find.text('Strom'), findsNothing);

    await tester.tap(find.text('Alle'));
    await tester.enterText(find.byType(TextField).first, 'stadtwerke');
    await tester.pumpAndSettle();
    expect(find.text('Strom'), findsOneWidget);
    expect(find.text('Internet & Festnetz'), findsNothing);

    await tester.enterText(find.byType(TextField).first, 'gibt es nicht');
    await tester.pumpAndSettle();
    expect(find.text('Kein Vertrag passt zu Suche und Filter.'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('die Suche findet auch Vertragsnummer und Notiz', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await _beispielvertraege(db);
      await _aendere(db, 'Internet & Festnetz',
          const VertraegeCompanion(notiz: Value('Kündigung per Mail an den Kundendienst')));
    });
    await _oeffneVertraege(tester);
    expect(
      tester.widget<Suchfeld>(find.byType(Suchfeld)).hinweis,
      'Vertrag, Nummer oder Notiz suchen',
    );

    Future<List<String>> suche(String text) async {
      await tester.enterText(find.byType(TextField).first, text);
      await tester.pumpAndSettle();
      return [
        for (final name in ['Strom', 'Internet & Festnetz', 'Zeitschriften-Abo'])
          if (find.text(name).evaluate().isNotEmpty) name,
      ];
    }

    expect(await suche('st-48213'), ['Strom']);
    expect(await suche('  ST-48213 '), ['Strom']);
    expect(await suche('kundendienst'), ['Internet & Festnetz']);
    // Ein Vertrag ohne Notiz stört die Suche nicht und wird bei einem
    // gemeinsamen Wort weiter gefunden.
    expect(await suche('abo'), ['Zeitschriften-Abo']);
    expect(await suche(''), ['Strom', 'Internet & Festnetz', 'Zeitschriften-Abo']);
    await beendeApp(tester);
  });

  testWidgets('ein neuer Vertrag erscheint nach dem Speichern in der Liste', (tester) async {
    await starteApp(tester, vorbereiten: _beispielvertraege);
    await _oeffneVertraege(tester);

    await tester.tap(find.text('Neuer Vertrag'));
    await tester.pumpAndSettle();
    await tester.enterText(_feld('Vertrag'), 'Fitnessstudio');
    await tester.enterText(_feld('Betrag'), '29,90');
    await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Kategorie'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Freizeit & Urlaub').last);
    await tester.pumpAndSettle();
    await tester.enterText(_feld('Beginn'), '01.04.2026');
    await tester.enterText(_feld('Mindestlaufzeit'), '12');
    await tester.enterText(_feld('Verlängerung'), '1');
    await tester.enterText(_feld('Kündigungsfrist'), '1');
    await tester.pump();
    expect(find.text('Kündbar zum 31.03.2027 · Kündigung bis 28.02.2027'), findsOneWidget);

    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Fitnessstudio'), findsOneWidget);
    expect(find.text('OK · 87 Tage'), findsOneWidget);
    expect(find.textContaining('4 Verträge'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Pflichtfelder und doppelte Namen werden abgelehnt', (tester) async {
    final db = await starteApp(tester, vorbereiten: _beispielvertraege);
    await _oeffneVertraege(tester);

    await tester.tap(find.text('Neuer Vertrag'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Pflichtfeld'), findsNWidgets(2)); // Vertrag und Kategorie
    expect(find.text('Betrag angeben, z. B. 39,99'), findsOneWidget);

    await tester.enterText(_feld('Vertrag'), 'Strom');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Diesen Namen gibt es schon'), findsOneWidget);

    final gespeichert = await tester.runAsync(() => db.select(db.vertraege).get());
    expect(gespeichert, hasLength(3));
    await beendeApp(tester);
  });

  testWidgets('der Name eines gekündigten Vertrags wird mit Hinweis auf den Nachfolger abgelehnt',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: _beispielvertraege);
    await _oeffneVertraege(tester);
    const hinweis = 'So heißt schon ein gekündigter Vertrag – gib dem neuen einen eigenen Namen, '
        'z. B. mit Jahr';

    await tester.tap(find.text('Neuer Vertrag'));
    await tester.pumpAndSettle();
    await tester.enterText(_feld('Vertrag'), 'Zeitschriften-Abo');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text(hinweis), findsOneWidget);
    expect(find.text('Diesen Namen gibt es schon'), findsNothing);
    // Der Satz steht ganz unter dem Feld, auch wenn es nur die halbe Breite hat.
    expect(tester.renderObject<RenderParagraph>(find.text(hinweis)).didExceedMaxLines, isFalse);

    // Ein laufender Vertrag gleichen Namens bekommt die kurze Meldung.
    await tester.enterText(_feld('Vertrag'), 'Strom');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Diesen Namen gibt es schon'), findsOneWidget);
    expect(find.text(hinweis), findsNothing);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();

    // Auch ein vorhandener Vertrag darf nicht so heißen wie der gekündigte …
    await tester.tap(find.text('Strom'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bearbeiten'));
    await tester.pumpAndSettle();
    await tester.enterText(_feld('Vertrag'), 'Zeitschriften-Abo');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text(hinweis), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alle Verträge'));
    await tester.pumpAndSettle();

    // … der gekündigte selbst behält seinen Namen.
    await tester.tap(find.text('Zeitschriften-Abo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bearbeiten'));
    await tester.pumpAndSettle();
    expect(find.text('Vertrag bearbeiten'), findsOneWidget);
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Vertrag bearbeiten'), findsNothing);
    // Die Ansicht des Vertrags bleibt nach dem Speichern offen.
    expect(find.text('Alle Verträge'), findsOneWidget);

    final gespeichert = await tester.runAsync(() => db.select(db.vertraege).get());
    expect(
      gespeichert!.map((v) => v.name),
      unorderedEquals(['Strom', 'Internet & Festnetz', 'Zeitschriften-Abo']),
    );
    await beendeApp(tester);
  });

  testWidgets('eine erfasste Zahlung aktualisiert den Zahlungscheck', (tester) async {
    await starteApp(tester, vorbereiten: _beispielvertraege);
    await _oeffneVertraege(tester);
    expect(find.text('OK'), findsNothing);

    await tester.tap(find.text('Zahlung erfassen'));
    await tester.pumpAndSettle();
    // Vorbelegt: erster Vertrag der Liste mit seinem vereinbarten Betrag und dem Stichtag.
    expect(find.textContaining('Vereinbart: 39,99'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '03.12.2026'), findsOneWidget);
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Keine Zahlung erfasst'), findsNothing);
    expect(find.text('OK'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('gibt es den Vertrag nicht mehr, wird die Zahlung nicht erfasst', (tester) async {
    final db = await starteApp(tester, vorbereiten: _beispielvertraege);
    await _oeffneVertraege(tester);
    await tester.tap(find.text('Zahlung erfassen'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Vereinbart: 39,99'), findsOneWidget);

    // Der vorbelegte Vertrag verschwindet, während der Dialog offen ist – an
    // der App vorbei, damit der Dialog davon nichts erfährt.
    await tester.runAsync(
      () => db.customStatement("DELETE FROM vertraege WHERE name = 'Internet & Festnetz'"),
    );
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Den Vertrag „Internet & Festnetz“ gibt es nicht mehr.'), findsOneWidget);
    // Der Dialog bleibt offen und lässt sich weiter bedienen.
    expect(find.textContaining('Vereinbart: 39,99'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Speichern')).onPressed,
      isNotNull,
    );
    final zahlungen = await tester.runAsync(() => db.select(db.zahlungen).get());
    expect(zahlungen!.map((z) => z.zuordnung), ['Strom']);
    await beendeApp(tester);
  });

  testWidgets('ein Vertrag lässt sich bearbeiten und samt Zahlungen löschen', (tester) async {
    final db = await starteApp(tester, vorbereiten: _beispielvertraege);
    await _oeffneVertraege(tester);

    // Umbenennen: die erfasste Zahlung bleibt dem Vertrag zugeordnet.
    await tester.tap(find.text('Strom'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bearbeiten'));
    await tester.pumpAndSettle();
    expect(find.text('Vertrag bearbeiten'), findsOneWidget);
    await tester.enterText(_feld('Vertrag'), 'Ökostrom');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    // Die Ansicht hängt am Vertrag, nicht an seinem Namen: Sie bleibt offen.
    expect(find.text('Ökostrom'), findsOneWidget);
    expect(find.text('Betrag weicht ab'), findsOneWidget);
    expect(find.text('02.11.2026'), findsOneWidget);

    await tester.tap(find.text('Bearbeiten'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(find.text('Vertrag löschen?'), findsOneWidget);
    await tester.tap(find.text('Löschen').last);
    await tester.pumpAndSettle();

    expect(find.text('Ökostrom'), findsNothing);
    expect(find.textContaining('2 Verträge'), findsOneWidget);
    final zahlungen = await tester.runAsync(() => db.select(db.zahlungen).get());
    expect(zahlungen, isEmpty);
    await beendeApp(tester);
  });

  testWidgets('die Rückfrage zum Löschen nennt die Stichwörter, die sich den Vertrag merken',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: _beispielvertraege);
    await _oeffneVertraege(tester);
    await _vertragBearbeiten(tester, 'Strom');

    // Ohne Stichwort lautet die Rückfrage wie bisher.
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(
      find.text('„Strom“ und alle dazu erfassten Zahlungen werden gelöscht. Das lässt sich nicht '
          'rückgängig machen.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Abbrechen').last);
    await tester.pumpAndSettle();

    // Ein Stichwort hat sich den Vertrag gemerkt, ein anderes einen gleichnamigen Kredit.
    await tester.runAsync(() async {
      for (final (position, stichwort, zahlungsart) in [
        (1, 'Stadtwerke', zahlungsartVertrag),
        (2, 'Darlehen', 'Kreditrate'),
      ]) {
        await db.into(db.stichworte).insert(StichworteCompanion.insert(
              position: position,
              stichwort: stichwort,
              kategorie: 'Energie',
              ziel: const Value('Zahlungen'),
              zahlungsart: Value(zahlungsart),
              zuordnung: const Value('Strom'),
            ));
      }
    });
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(
      find.text('„Strom“ und alle dazu erfassten Zahlungen werden gelöscht. 1 Stichwort '
          'verliert seine Zuordnung; der Kontoimport schlägt dann selbst vor. Das lässt sich '
          'nicht rückgängig machen.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Löschen').last);
    await tester.pumpAndSettle();

    final stichworte = (await tester.runAsync(() => db.select(db.stichworte).get()))!;
    expect(
      {for (final s in stichworte) s.stichwort: (s.zahlungsart, s.zuordnung)},
      containsPair('Stadtwerke', (null, null)),
    );
    expect(
      {for (final s in stichworte) s.stichwort: (s.zahlungsart, s.zuordnung)},
      containsPair('Darlehen', ('Kreditrate', 'Strom')),
    );
    await beendeApp(tester);
  });

  testWidgets('lassen sich die Stichwörter nicht zählen, fragt „Vertrag löschen?“ wie bisher',
      (tester) async {
    await starteApp(
      tester,
      vorbereiten: (db) async {
        await _beispielvertraege(db);
        await db.into(db.stichworte).insert(StichworteCompanion.insert(
              position: 1,
              stichwort: 'Stadtwerke',
              kategorie: 'Energie',
              ziel: const Value('Zahlungen'),
              zahlungsart: const Value(zahlungsartVertrag),
              zuordnung: const Value('Strom'),
            ));
      },
      ueberschreiben: [
        kontoimportRepositoryProvider
            .overrideWith((ref) => _OhneZaehlung(ref.watch(datenbankProvider))),
      ],
    );
    await _oeffneVertraege(tester);
    await _vertragBearbeiten(tester, 'Strom');

    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(
      find.text('„Strom“ und alle dazu erfassten Zahlungen werden gelöscht. Das lässt sich nicht '
          'rückgängig machen.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Abbrechen').last);
    await tester.pumpAndSettle();
    await beendeApp(tester);
  });

  testWidgets('ohne Verträge erklärt der Leerzustand den ersten Schritt', (tester) async {
    await starteApp(tester);
    await _oeffneVertraege(tester);

    expect(find.text('Noch keine Verträge'), findsOneWidget);
    final zahlungErfassen = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Zahlung erfassen'),
    );
    expect(zahlungErfassen.onPressed, isNull);
    await beendeApp(tester);
  });

  testWidgets('eine beim Speichern geöffnete Auswahl hält „Zahlung erfassen“ nicht offen',
      (tester) async {
    final weiter = Completer<void>();
    late _LangsamesErfassen repository;
    final db = await starteApp(tester, vorbereiten: _beispielvertraege, ueberschreiben: [
      vertraegeRepositoryProvider.overrideWith(
        (ref) => repository = _LangsamesErfassen(ref.watch(datenbankProvider), weiter),
      ),
    ]);
    final vorher = (await tester.runAsync(() => db.select(db.zahlungen).get()))!.length;
    await _oeffneVertraege(tester);
    await _tippe(tester, find.text('Zahlung erfassen'));
    await _tippe(tester, find.text('Speichern'));
    await _tippe(tester, find.widgetWithText(InputDecorator, 'Vertrag'));
    expect(ModalRoute.of(tester.element(find.byType(Dialog)))!.isCurrent, isFalse);

    weiter.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(Dialog), findsNothing);
    expect(find.byType(VertraegeScreen), findsOneWidget);
    expect(repository.aufrufe, 1);
    expect(await tester.runAsync(() => db.select(db.zahlungen).get()), hasLength(vorher + 1));
    await beendeApp(tester);
  });

  testWidgets('Enter speichert die erfasste Zahlung', (tester) async {
    final db = await starteApp(tester, vorbereiten: _beispielvertraege);
    await _oeffneVertraege(tester);
    await tester.tap(find.text('Zahlung erfassen'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextFormField, 'Notiz'), 'Dezember');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsNothing);
    expect(find.text('OK'), findsOneWidget);
    final zahlungen = await tester.runAsync(() => db.select(db.zahlungen).get());
    expect(zahlungen!.where((z) => z.zuordnung == 'Internet & Festnetz'), hasLength(1));
    await beendeApp(tester);
  });

  testWidgets('eine Zahlung auf einen fehlenden Vertrag verlangt einen Vertrag', (tester) async {
    await starteApp(tester, vorbereiten: _beispielvertraege);
    await _oeffneVertraege(tester);
    final ort = tester.element(find.byType(VertraegeScreen));
    final vertraege =
        ProviderScope.containerOf(ort).read(vertragsuebersichtProvider).requireValue;
    unawaited(showDialog<void>(
      context: ort,
      builder: (_) => ZahlungDialog(
        vertraege: vertraege,
        bisher: ZahlungZeile(
          id: 9999,
          datum: DateTime.utc(2026, 11, 15),
          zahlungsart: zahlungsartVertrag,
          zuordnung: 'Gibt es nicht',
          betrag: 50,
          notiz: '',
          gezahltVon: 'Gemeinsam',
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Zahlung bearbeiten'), findsOneWidget);
    expect(
      tester
          .widget<DropdownButtonFormField<int>>(find.byType(DropdownButtonFormField<int>))
          .initialValue,
      isNull,
    );
    expect(find.textContaining('Vereinbart'), findsNothing);
    expect(_inhalt(tester, 'Betrag'), '50,00');

    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Vertrag wählen'), findsOneWidget);
    expect(find.text('Zahlung bearbeiten'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  group('Vertragsansicht', () {
    /// Öffnet in der Vertragsliste die Ansicht des Vertrags [name].
    Future<void> oeffne(WidgetTester tester, String name) async {
      await _oeffneVertraege(tester);
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
    }

    testWidgets('zeigt Kopf, Status, Kennzahlen, Beitragsverlauf, Notiz und Zahlungen',
        (tester) async {
      await starteApp(tester, vorbereiten: _beispielvertraege);
      await oeffne(tester, 'Strom');

      expect(find.text('Alle Verträge'), findsOneWidget);
      // Ein Enddatum steht nie im Untertitel.
      expect(find.text('Stadtwerke · Nr. ST-48213 · Energie · Aktiv'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Bearbeiten'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Zahlung erfassen'), findsOneWidget);
      // Dieselben Chips wie in der Liste, dazu Frist und „Kündigen bis“.
      expect(find.widgetWithText(StatusChip, 'OK · 148 Tage'), findsOneWidget);
      expect(find.widgetWithText(StatusChip, 'Betrag weicht ab'), findsOneWidget);
      expect(find.text('Kündigen bis 30.04.2027'), findsOneWidget);
      expect(find.text('Kündigungsfrist 1 Monat'), findsOneWidget);
      // Die Frist ist offen und der Vertrag verlängert sich: Sie lässt sich prüfen.
      expect(find.widgetWithText(TextButton, 'Frist geprüft – läuft weiter'), findsOneWidget);
      expect(find.text('Prüfung zurücknehmen'), findsNothing);

      final kennzahlen = tester.widgetList<KpiKarte>(find.byType(KpiKarte)).toList();
      expect([for (final k in kennzahlen) (k.bezeichnung, k.wert)], [
        ('Letzte Zahlung', euro(105)),
        ('Gezahlt 2026', euro(105)),
        ('Nächste Fälligkeit', '02.12.2026'),
      ]);
      expect(find.text('am 02.11.2026 · ${euroMitVorzeichen(10)} zum Vertrag'), findsOneWidget);
      // 95 € monatlich seit 01.06.2025: im Planjahr 2026 ein Soll von 12 Monaten.
      expect(find.textContaining('Soll ${euro(1140)} · '), findsOneWidget);
      expect(kennzahlen.last.zusatz, 'monatlich');

      expect(find.text('Beitragsverlauf'), findsOneWidget);
      expect(find.text('ab Beginn'), findsOneWidget);
      final karte = tester.widget<Wertetabelle>(find.descendant(
        of: find.byType(BeitragsverlaufKarte),
        matching: find.byType(Wertetabelle),
      ));
      expect(karte.hinweisbreite, 320);
      expect([for (final s in karte.spalten) s.titel], ['Betrag']);
      expect(find.text('Notiz'), findsNWidgets(2)); // Notizkarte und Spalte der Zahlungen
      expect(find.text('Noch keine Notiz.'), findsOneWidget);

      expect(find.text('Zahlungen'), findsOneWidget);
      expect(find.text('1 Zahlung'), findsOneWidget);
      expect(find.text('02.11.2026'), findsOneWidget);

      // Von oben nach unten: Zurück, Kopf, Status, Kennzahlen, Verlauf, Zahlungen.
      final oben = [
        for (final text in [
          'Alle Verträge',
          'Strom',
          'Kündigen bis 30.04.2027',
          'Letzte Zahlung',
          'Beitragsverlauf',
          'Zahlungen',
        ])
          tester.getTopLeft(find.text(text)).dy,
      ];
      for (var i = 1; i < oben.length; i++) {
        expect(oben[i], greaterThan(oben[i - 1]), reason: 'Teil $i');
      }
      await beendeApp(tester);
    });

    testWidgets('Beitragsverlauf und Notiz stehen nebeneinander, bei wenig Platz untereinander',
        (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _beispielvertraege(db);
        await _aendere(db, 'Strom', const VertraegeCompanion(notiz: Value('Preisgarantie')));
      });
      await oeffne(tester, 'Strom');
      final verlauf = find.byType(BeitragsverlaufKarte);
      final notiz = find.ancestor(of: find.text('Preisgarantie'), matching: find.byType(Card));

      var v = tester.getRect(verlauf);
      var n = tester.getRect(notiz);
      expect(n.left, greaterThan(v.right));
      expect(n.top, closeTo(v.top, 0.5));
      expect(n.width, closeTo(360, 0.5));

      // Schmales Fenster: Die Notiz rückt unter den Verlauf, beide so breit wie
      // der Platz.
      tester.view.physicalSize = const Size(900, 960);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      v = tester.getRect(verlauf);
      n = tester.getRect(notiz);
      expect(n.top, greaterThan(v.bottom));
      expect(n.left, closeTo(v.left, 0.5));
      expect(n.width, closeTo(v.width, 0.5));
      expect(find.text('Preisgarantie'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('in einem kleineren Fenster bleibt die Zahlungstabelle ganz zu sehen',
        (tester) async {
      await starteApp(tester, vorbereiten: _beispielvertraege);
      await oeffne(tester, 'Strom');
      tester.view.physicalSize = const Size(1280, 960);
      await tester.pumpAndSettle();

      // Die Anzahl rechts im Kopf ragt nicht über den Rand des Fensters.
      expect(tester.getRect(find.text('1 Zahlung')).right, lessThan(1280 - 24));
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('„Alle Verträge“ zeigt die Liste mit Suche und Filter wie vorher',
        (tester) async {
      await starteApp(tester, vorbereiten: _beispielvertraege);
      await _oeffneVertraege(tester);
      await tester.tap(find.text('Aktiv'));
      await tester.enterText(find.byType(TextField).first, 'strom');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Strom'));
      await tester.pumpAndSettle();
      expect(find.byType(Suchfeld), findsNothing);

      await tester.tap(find.text('Alle Verträge'));
      await tester.pumpAndSettle();
      final suchfeld = find.descendant(of: find.byType(Suchfeld), matching: find.byType(TextField));
      expect(tester.widget<TextField>(suchfeld).controller!.text, 'strom');
      expect(tester.widget<AuswahlChip>(find.widgetWithText(AuswahlChip, 'Aktiv')).ausgewaehlt,
          isTrue);
      expect(find.text('Strom'), findsOneWidget);
      expect(find.text('Internet & Festnetz'), findsNothing);
      expect(find.text('Zeitschriften-Abo'), findsNothing);

      // Die Liste meldet ihre Tastenkürzel wieder an.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await _strg(tester, LogicalKeyboardKey.keyF);
      expect(tester.widget<TextField>(suchfeld).focusNode!.hasFocus, isTrue);
      await _strg(tester, LogicalKeyboardKey.keyN);
      expect(find.byType(VertragDialog), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('eine Zahlung lässt sich auf einen anderen Vertrag umbuchen', (tester) async {
      final db = await starteApp(tester, vorbereiten: _beispielvertraege);
      await oeffne(tester, 'Strom');

      await _tippe(tester, find.text('02.11.2026'));
      expect(find.text('Zahlung bearbeiten'), findsOneWidget);
      expect(_inhalt(tester, 'Betrag'), '105,00');
      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Internet & Festnetz').last);
      await tester.pumpAndSettle();
      // Beim Bearbeiten belegt der Vertrag den Betrag nicht neu vor.
      expect(_inhalt(tester, 'Betrag'), '105,00');
      expect(find.byType(Hinweisband), findsNothing);
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsNothing);
      final zahlungen = (await tester.runAsync(() => db.select(db.zahlungen).get()))!;
      expect([for (final z in zahlungen) (z.zuordnung, z.betrag, datumText(z.datum))], [
        ('Internet & Festnetz', 105.0, '02.11.2026'),
      ]);
      expect(find.text('Für diesen Vertrag ist noch keine Zahlung erfasst.'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('beim Bearbeiten ändern weder Datum noch Vertrag den Betrag', (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await _beispielvertraege(db);
        await _beitrag(db, 'Internet & Festnetz', DateTime.utc(2027, 7, 1), 44.99);
        // Genau der vereinbarte Betrag an diesem Tag.
        await VertraegeRepository(db).zahlungErfassen(
            vertrag: 'Internet & Festnetz', datum: DateTime.utc(2027, 6, 23), betrag: 39.99);
      });
      await oeffne(tester, 'Internet & Festnetz');
      await _tippe(tester, find.text('23.06.2027'));
      expect(find.text('Zahlung bearbeiten'), findsOneWidget);
      expect(_inhalt(tester, 'Betrag'), '39,99');

      // Am neuen Tag gilt schon der neue Beitrag; die Zahlung behält ihren Betrag.
      await tester.enterText(_feld('Datum'), '02.07.2027');
      await tester.pump();
      expect(find.text('Vereinbart: ${euro(44.99)} monatlich'), findsOneWidget);
      expect(_inhalt(tester, 'Betrag'), '39,99');

      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Strom').last);
      await tester.pumpAndSettle();
      expect(find.text('Vereinbart: ${euro(95)} monatlich'), findsOneWidget);
      expect(_inhalt(tester, 'Betrag'), '39,99');

      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      final zahlungen = (await tester.runAsync(() => db.select(db.zahlungen).get()))!;
      expect(
        [for (final z in zahlungen) (z.zuordnung, z.betrag, datumText(z.datum))],
        contains(('Strom', 39.99, '02.07.2027')),
      );
      await beendeApp(tester);
    });

    testWidgets('eine Zahlung lässt sich nach einer Rückfrage löschen', (tester) async {
      final db = await starteApp(tester, vorbereiten: _beispielvertraege);
      await oeffne(tester, 'Strom');

      await _tippe(tester, find.text('02.11.2026'));
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();
      expect(find.text('Zahlung löschen?'), findsOneWidget);
      expect(
        find.text('Die Zahlung vom 02.11.2026 über ${euro(105)} auf „Strom“ wird gelöscht. '
            '$importsatzLoeschen'),
        findsOneWidget,
      );
      // Kein abgeschlossenes Jahr betroffen: kein Band.
      expect(find.byType(Hinweisband), findsNothing);
      await tester.tap(find.text('Löschen').last);
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsNothing);
      expect(await tester.runAsync(() => db.select(db.zahlungen).get()), isEmpty);
      expect(find.text('Für diesen Vertrag ist noch keine Zahlung erfasst.'), findsOneWidget);
      expect(find.text('0 Zahlungen'), findsOneWidget);
      await tester.tap(find.text('Alle Verträge'));
      await tester.pumpAndSettle();
      // Strom und Internet & Festnetz; das gekündigte Abo zeigt „–“.
      expect(find.text('Keine Zahlung erfasst'), findsNWidgets(2));
      await beendeApp(tester);
    });

    testWidgets('„Zahlung erfassen“ nimmt den Vertrag und folgt mit dem Betrag dem Datum',
        (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _beispielvertraege(db);
        await _beitrag(db, 'Internet & Festnetz', DateTime.utc(2027, 7, 1), 44.99);
      });
      await oeffne(tester, 'Internet & Festnetz');

      await tester.tap(find.widgetWithText(FilledButton, 'Zahlung erfassen'));
      await tester.pumpAndSettle();
      expect(find.text('Zahlung erfassen'), findsNWidgets(2)); // Knopf und Dialogtitel
      final auswahl = find.byType(DropdownButtonFormField<int>);
      expect(find.descendant(of: auswahl, matching: find.text('Internet & Festnetz')),
          findsOneWidget);
      expect(_inhalt(tester, 'Betrag'), '39,99');

      // Vorbelegt ist der Beitrag am Zahlungstag, auch kurz vor der Änderung.
      await tester.enterText(_feld('Datum'), '01.07.2027');
      await tester.pump();
      expect(_inhalt(tester, 'Betrag'), '44,99');
      expect(find.text('Vereinbart: ${euro(44.99)} monatlich'), findsOneWidget);
      await tester.enterText(_feld('Datum'), '25.06.2027');
      await tester.pump();
      expect(_inhalt(tester, 'Betrag'), '39,99');
      expect(find.text('Vereinbart: ${euro(39.99)} monatlich'), findsOneWidget);

      // Auch dem Vertrag folgt der Betrag, solange er unverändert ist.
      await tester.tap(auswahl);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Strom').last);
      await tester.pumpAndSettle();
      expect(_inhalt(tester, 'Betrag'), '95,00');
      expect(find.text('Vereinbart: ${euro(95)} monatlich'), findsOneWidget);
      await tester.tap(auswahl);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Internet & Festnetz').last);
      await tester.pumpAndSettle();
      expect(_inhalt(tester, 'Betrag'), '39,99');

      // Ein unlesbares Datum zählt wie der Stichtag, der 03.12.2026.
      await tester.enterText(_feld('Datum'), '01.07.2027');
      await tester.pump();
      expect(_inhalt(tester, 'Betrag'), '44,99');
      await tester.enterText(_feld('Datum'), 'bald');
      await tester.pump();
      expect(_inhalt(tester, 'Betrag'), '39,99');
      expect(find.text('Vereinbart: ${euro(39.99)} monatlich'), findsOneWidget);

      // Ein eigener Betrag bleibt stehen.
      await tester.enterText(_feld('Betrag'), '40,00');
      await tester.enterText(_feld('Datum'), '01.07.2027');
      await tester.pump();
      expect(_inhalt(tester, 'Betrag'), '40,00');
      await beendeApp(tester);
    });

    testWidgets('um eine Beitragsänderung passt die Rate zum alten wie zum neuen Beitrag',
        (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _beispielvertraege(db);
        await _beitrag(db, 'Internet & Festnetz', DateTime.utc(2027, 1, 1), 44.99);
        await VertraegeRepository(db).zahlungErfassen(
            vertrag: 'Internet & Festnetz', datum: DateTime.utc(2026, 12, 28), betrag: 39.99);
      });
      await oeffne(tester, 'Internet & Festnetz');
      // Am 28.12.2026 gilt noch 39,99 €; die neue Rate erst eine Toleranz später.
      expect(find.textContaining('am 28.12.2026 · wie vereinbart'), findsOneWidget);
      expect(find.textContaining('zum Vertrag'), findsNothing);
      expect(find.widgetWithText(StatusChip, 'Betrag weicht ab'), findsNothing);

      await tester.tap(find.widgetWithText(FilledButton, 'Zahlung erfassen'));
      await tester.pumpAndSettle();
      await tester.enterText(_feld('Datum'), '28.12.2026');
      await tester.pump();
      expect(_inhalt(tester, 'Betrag'), '39,99');
      expect(find.text('Vereinbart: ${euro(39.99)} monatlich'), findsOneWidget);
      await tester.enterText(_feld('Datum'), '02.01.2027');
      await tester.pump();
      expect(_inhalt(tester, 'Betrag'), '44,99');
      expect(find.text('Vereinbart: ${euro(44.99)} monatlich'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ein gekündigter Vertrag ohne Ende zeigt kein Soll und keine Frist',
        (tester) async {
      await starteApp(tester, vorbereiten: _beispielvertraege);
      await oeffne(tester, 'Zeitschriften-Abo');

      expect(find.text('ohne Soll – gekündigt ohne Enddatum'), findsOneWidget);
      expect(find.textContaining('Kündigen bis'), findsNothing);
      expect(find.widgetWithText(StatusChip, 'Gekündigt · Ende fehlt'), findsOneWidget);
      expect(find.text('Trage unter „Bearbeiten“ ein, wann der Vertrag endet.'), findsOneWidget);
      // Der Beitragsverlauf steht auch hier.
      expect(find.text('Beitragsverlauf'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ohne Zahlung zeigen die Kennzahlen einen Strich', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _beispielvertraege(db);
        await db.into(db.vertraege).insert(VertraegeCompanion.insert(
              name: 'Fitnessstudio',
              kategorie: 'Freizeit & Urlaub',
              betrag: 29.9,
              intervall: 'monatlich',
            ));
      });
      await oeffne(tester, 'Fitnessstudio');

      expect(find.text('Freizeit & Urlaub · Aktiv'), findsOneWidget);
      expect(find.text('–'), findsNWidgets(2));
      expect(find.text('noch keine Zahlung erfasst'), findsOneWidget);
      expect(find.text('keine Fälligkeit berechnet'), findsOneWidget);
      expect(find.text('Für diesen Vertrag ist noch keine Zahlung erfasst.'), findsOneWidget);
      await beendeApp(tester);
    });

    /// Bezeichnung, Wert und Zusatz der Kennzahl „Nächste Fälligkeit“.
    (String, String, String) faelligkeit(WidgetTester tester) {
      final karte = tester.widgetList<KpiKarte>(find.byType(KpiKarte)).last;
      return (karte.bezeichnung, karte.wert, karte.zusatz);
    }

    testWidgets('mit Zahlung nennt die Kennzahl die Fälligkeit aus dem Zahlungscheck',
        (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await oeffne(tester, 'Kfz-Versicherung');
      expect(faelligkeit(tester), ('Nächste Fälligkeit', '02.01.2027', 'jährlich'));
      await beendeApp(tester);
    });

    testWidgets('ein überfälliger Jahresbeitrag bleibt in der Kennzahl stehen', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _beispielvertraege(db);
        await _rhythmusvertrag(db, 'Gebäudeversicherung',
            betrag: 240, beginn: DateTime.utc(2023, 7, 1));
        await VertraegeRepository(db).zahlungErfassen(
            vertrag: 'Gebäudeversicherung', datum: DateTime.utc(2025, 7, 1), betrag: 240);
      });
      await oeffne(tester, 'Gebäudeversicherung');
      expect(faelligkeit(tester), ('Nächste Fälligkeit', '01.07.2026', 'jährlich'));
      expect(find.widgetWithText(StatusChip, 'Zahlung überfällig'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ohne Zahlung nennt die Kennzahl den Beitragstermin und woraus er gerechnet ist',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await _beispielvertraege(db);
        await _rhythmusvertrag(db, 'Wohngebäude',
            betrag: 120,
            beginn: DateTime.utc(2024, 3, 15),
            vertragsjahrAb: DateTime.utc(2025, 1, 1));
      });
      await oeffne(tester, 'Wohngebäude');
      expect(faelligkeit(tester),
          ('Nächste Fälligkeit', '01.01.2027', 'jährlich · aus Vertragsjahr'));

      // Ohne „Vertragsjahr beginnt am“ zählt der Beginn.
      await tester.runAsync(() => _aendere(
          db, 'Wohngebäude', const VertraegeCompanion(laufzeitAb: Value(null))));
      await tester.pumpAndSettle();
      expect(faelligkeit(tester), ('Nächste Fälligkeit', '15.03.2027', 'jährlich · aus Beginn'));

      // Eine erfasste Zahlung geht vor; der Zusatz ist wieder nur das Intervall.
      await tester.runAsync(() => VertraegeRepository(db).zahlungErfassen(
          vertrag: 'Wohngebäude', datum: DateTime.utc(2026, 3, 20), betrag: 120));
      await tester.pumpAndSettle();
      expect(faelligkeit(tester), ('Nächste Fälligkeit', '20.03.2027', 'jährlich'));
      await beendeApp(tester);
    });

    testWidgets('der längste Zusatz der Kennzahl ist auch im kleinsten Fenster ganz zu lesen',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await _beispielvertraege(db);
        await _rhythmusvertrag(db, 'Wohngebäude',
            betrag: 30,
            intervall: 'vierteljährlich',
            beginn: DateTime.utc(2024, 3, 15),
            vertragsjahrAb: DateTime.utc(2025, 1, 1));
      });
      await oeffne(tester, 'Wohngebäude');
      const zusatz = 'vierteljährlich · aus Vertragsjahr';
      expect(faelligkeit(tester), ('Nächste Fälligkeit', '01.01.2027', zusatz));
      expect(_ganz(tester, zusatz), isTrue);

      // Im kleinsten Fenster ist die Karte am schmalsten.
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_ganz(tester, zusatz), isTrue);

      // Ebenso die übrigen Zusätze mit Herkunft.
      await tester.runAsync(() => _aendere(db, 'Wohngebäude',
          const VertraegeCompanion(intervall: Value('jährlich'), laufzeitAb: Value(null))));
      await tester.pumpAndSettle();
      expect(faelligkeit(tester).$3, 'jährlich · aus Beginn');
      expect(_ganz(tester, 'jährlich · aus Beginn'), isTrue);
      await tester.runAsync(() => _aendere(
          db, 'Wohngebäude', const VertraegeCompanion(intervall: Value('halbjährlich'))));
      await tester.pumpAndSettle();
      expect(faelligkeit(tester).$3, 'halbjährlich · aus Beginn');
      expect(_ganz(tester, 'halbjährlich · aus Beginn'), isTrue);
      await beendeApp(tester);
    });

    testWidgets('Beitragsänderungen lassen sich anlegen, ändern und löschen', (tester) async {
      final db = await starteApp(tester, vorbereiten: _beispielvertraege);
      await oeffne(tester, 'Strom');

      await _tippe(tester, find.text('Beitrag ändern ab …'));
      expect(find.text('Beitrag ändern'), findsNWidgets(2)); // Titel und Knopf
      expect(find.widgetWithText(CheckboxListTile, 'Erhöhung durch den Anbieter'), findsOneWidget);
      expect(find.text('Dann erinnert dich die App an das Sonderkündigungsrecht.'), findsOneWidget);
      // Vorbelegt ist der Monatserste nach dem Stichtag.
      expect(_inhalt(tester, 'Gültig ab'), '01.01.2027');
      await tester.enterText(_feld('Neuer Beitrag'), '100');
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Beitrag ändern'));
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsNothing);
      expect(find.text('ab 01/2027'), findsOneWidget);
      expect(find.textContaining(RegExp(r' · Erhöhung durch den Anbieter$')), findsOneWidget);
      final gespeichert = (await tester.runAsync(() => db.select(db.beitragsaenderungen).get()))!;
      expect([for (final b in gespeichert) (b.betrag, b.erhoehungDurchAnbieter)], [(100.0, true)]);

      await _tippe(tester, find.text('ab 01/2027'));
      expect(find.text('Beitrag ab 01/2027'), findsOneWidget);
      expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value, isTrue);
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();
      expect(find.text('Beitragsänderung löschen?'), findsOneWidget);
      await tester.tap(find.text('Löschen').last);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('ab 01/2027'), findsNothing);
      expect(await tester.runAsync(() => db.select(db.beitragsaenderungen).get()), isEmpty);

      // Vor dem Beginn am 01.06.2025: steht da, zählt aber nicht.
      await tester.runAsync(() => _beitrag(db, 'Strom', DateTime.utc(2025, 3, 1), 90));
      await tester.pumpAndSettle();
      expect(find.text('ab 03/2025'), findsOneWidget);
      expect(find.text('zählt nicht – außerhalb der Laufzeit'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('eine Beitragsänderung in abgeschlossenen Jahren zeigt den Hinweis',
        (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _beispielvertraege(db);
        for (final j in [2019, 2020, 2025]) {
          await db.into(db.jahre).insert(JahreCompanion.insert(
                jahr: Value(j),
                einnahmen: 0,
                ausgaben: 0,
                gesamtvermoegen: 0,
                schulden: 0,
              ));
        }
        await _beitrag(db, 'Strom', DateTime.utc(2020, 3, 1), 90);
      });
      await oeffne(tester, 'Strom');
      const nur2025 = 'Das Jahr 2025 ist schon abgeschlossen; seine archivierten Werte rechnet '
          'die App nicht neu.';
      const ab2020 = 'Die Jahre 2020 und 2025 sind schon abgeschlossen; ihre archivierten Werte '
          'rechnet die App nicht neu.';

      // Neu ab dem vorbelegten 01.01.2027: kein abgeschlossenes Jahr betroffen.
      await _tippe(tester, find.text('Beitrag ändern ab …'));
      expect(_inhalt(tester, 'Gültig ab'), '01.01.2027');
      expect(find.textContaining('schon abgeschlossen'), findsNothing);
      await tester.enterText(_feld('Gültig ab'), '01.07.2025');
      await tester.pumpAndSettle();
      expect(find.text(nur2025), findsOneWidget);
      await tester.enterText(_feld('Gültig ab'), '01.07.2020');
      await tester.pumpAndSettle();
      expect(find.text(ab2020), findsOneWidget);
      expect(find.text(nur2025), findsNothing);
      await _tippe(tester, find.text('Abbrechen'));

      // Die gespeicherte Änderung ab 03/2020 berührt 2020 und 2025, auch beim Löschen.
      await _tippe(tester, find.text('ab 03/2020'));
      expect(find.text(ab2020), findsOneWidget);
      await _tippe(tester, find.text('Löschen'));
      expect(find.text('Beitragsänderung löschen?'), findsOneWidget);
      expect(find.text(ab2020), findsNWidgets(2));
      await beendeApp(tester);
    });

    testWidgets('gibt es den Vertrag nicht mehr, schließt der Dialog mit einer Meldung',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: _beispielvertraege);
      await oeffne(tester, 'Strom');
      await _tippe(tester, find.text('Beitrag ändern ab …'));
      await tester.enterText(_feld('Neuer Beitrag'), '100');

      // An der App vorbei, damit Ansicht und Dialog davon nichts erfahren.
      await tester.runAsync(() => db.customStatement("DELETE FROM vertraege WHERE name = 'Strom'"));
      await tester.tap(find.widgetWithText(FilledButton, 'Beitrag ändern'));
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Den Vertrag „Strom“ gibt es nicht mehr.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(await tester.runAsync(() => db.select(db.beitragsaenderungen).get()), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('eine verstrichene Frist lässt sich als geprüft festhalten und zurücknehmen',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: _beispielvertraege);
      await oeffne(tester, 'Strom');

      await tester.tap(find.text('Frist geprüft – läuft weiter'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(StatusChip, 'Verlängert bis 31.05.2028'), findsOneWidget);
      expect(find.text('Frist geprüft – läuft weiter'), findsNothing);
      expect(find.textContaining('Kündigen bis'), findsNothing);
      expect((await _gespeichert(tester, db, 'Strom')).fristGeprueftBis,
          DateTime.utc(2027, 5, 31));

      await tester.tap(find.text('Prüfung zurücknehmen'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(StatusChip, 'OK · 148 Tage'), findsOneWidget);
      expect(find.text('Prüfung zurücknehmen'), findsNothing);
      expect(find.text('Frist geprüft – läuft weiter'), findsOneWidget);
      expect((await _gespeichert(tester, db, 'Strom')).fristGeprueftBis, isNull);
      await beendeApp(tester);
    });

    testWidgets('ohne Verlängerung heißt der Knopf „Frist geprüft“ und beruhigt den Vertrag',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await _beispielvertraege(db);
        await _aendere(db, 'Strom', const VertraegeCompanion(verlaengerungMonate: Value(0)));
      });
      await oeffne(tester, 'Strom');

      expect(find.widgetWithText(StatusChip, 'Abgelaufen – prüfen'), findsOneWidget);
      expect(find.text('Kündigen bis 30.04.2026'), findsOneWidget);
      expect(find.text('Frist geprüft – läuft weiter'), findsNothing);

      await _tippe(tester, find.widgetWithText(TextButton, 'Frist geprüft'));
      expect(find.widgetWithText(StatusChip, 'Frist geprüft'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Frist geprüft'), findsNothing);
      expect(find.textContaining('Kündigen bis'), findsNothing);
      expect((await _gespeichert(tester, db, 'Strom')).fristGeprueftBis,
          DateTime.utc(2026, 5, 31));

      await _tippe(tester, find.text('Prüfung zurücknehmen'));
      expect(find.widgetWithText(StatusChip, 'Abgelaufen – prüfen'), findsOneWidget);
      expect(find.text('Prüfung zurücknehmen'), findsNothing);
      expect(find.widgetWithText(TextButton, 'Frist geprüft'), findsOneWidget);
      expect((await _gespeichert(tester, db, 'Strom')).fristGeprueftBis, isNull);
      await beendeApp(tester);
    });

    const rueckfragetext = '„Kündigungsfrist: Strom“ gilt danach wieder als offen. Der Haken '
        'unter „Termine & Fristen“ samt Datum und Notiz geht verloren.';

    testWidgets('„Frist geprüft – läuft weiter“ steht im Verlauf, bis die Prüfung zurückgeht',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: _beispielvertraege);
      await oeffne(tester, 'Strom');
      final id = (await _gespeichert(tester, db, 'Strom')).id;

      await _tippe(tester, find.text('Frist geprüft – läuft weiter'));
      expect(find.widgetWithText(StatusChip, 'Verlängert bis 31.05.2028'), findsOneWidget);
      expect(await _verlauf(tester, db), [
        (
          'kuendigungsfrist',
          '$id',
          '2027-05-31',
          DateTime.utc(2026, 12, 3),
          '',
          'Kündigungsfrist: Strom',
          'Verträge',
        ),
      ]);
      expect(find.byType(SnackBar), findsNothing);

      // Ohne Notiz geht nichts verloren: keine Rückfrage.
      await _tippe(tester, find.text('Prüfung zurücknehmen'));
      expect(find.text('Prüfung zurücknehmen?'), findsNothing);
      expect(find.widgetWithText(StatusChip, 'OK · 148 Tage'), findsOneWidget);
      expect(await _verlauf(tester, db), isEmpty);
      expect((await _gespeichert(tester, db, 'Strom')).fristGeprueftBis, isNull);
      await beendeApp(tester);
    });

    testWidgets('trägt der Haken eine Notiz, fragt „Prüfung zurücknehmen“ vorher nach',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await _beispielvertraege(db);
        await _fristMitNotiz(db, 'Strom', DateTime.utc(2027, 5, 31));
      });
      await oeffne(tester, 'Strom');
      expect(find.widgetWithText(StatusChip, 'Verlängert bis 31.05.2028'), findsOneWidget);

      await _tippe(tester, find.text('Prüfung zurücknehmen'));
      expect(find.text('Prüfung zurücknehmen?'), findsOneWidget);
      expect(find.text(rueckfragetext), findsOneWidget);
      // Es geht nichts verloren, was sich nicht neu eintragen ließe: gefüllt in
      // der Hauptfarbe, nicht rot.
      final knopf = find.widgetWithText(FilledButton, 'Zurücknehmen');
      expect(knopf, findsOneWidget);
      expect(tester.widget<FilledButton>(knopf).style, isNull);
      expect(find.widgetWithText(TextButton, 'Abbrechen'), findsOneWidget);
      expect(tester.getCenter(find.text('Abbrechen')).dx, lessThan(tester.getCenter(knopf).dx));

      // „Abbrechen“ lässt Prüfung und Haken stehen.
      await _tippe(tester, find.text('Abbrechen'));
      expect(find.text('Prüfung zurücknehmen?'), findsNothing);
      expect(find.widgetWithText(StatusChip, 'Verlängert bis 31.05.2028'), findsOneWidget);
      expect((await _gespeichert(tester, db, 'Strom')).fristGeprueftBis,
          DateTime.utc(2027, 5, 31));
      expect([for (final e in await _verlauf(tester, db)) e.$5], ['Angebote verglichen, bleibt']);

      await _tippe(tester, find.text('Prüfung zurücknehmen'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Zurücknehmen'));
      expect(find.text('Prüfung zurücknehmen?'), findsNothing);
      expect(find.widgetWithText(StatusChip, 'OK · 148 Tage'), findsOneWidget);
      expect((await _gespeichert(tester, db, 'Strom')).fristGeprueftBis, isNull);
      expect(await _verlauf(tester, db), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('ohne Verlängerung steht „Frist geprüft“ im Verlauf und fragt nur mit Notiz',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await _beispielvertraege(db);
        await _aendere(db, 'Strom', const VertraegeCompanion(verlaengerungMonate: Value(0)));
      });
      await oeffne(tester, 'Strom');
      final id = (await _gespeichert(tester, db, 'Strom')).id;

      await _tippe(tester, find.widgetWithText(TextButton, 'Frist geprüft'));
      expect(find.widgetWithText(StatusChip, 'Frist geprüft'), findsOneWidget);
      expect(await _verlauf(tester, db), [
        (
          'kuendigungsfrist',
          '$id',
          '2026-05-31',
          DateTime.utc(2026, 12, 3),
          '',
          'Kündigungsfrist: Strom',
          'Verträge',
        ),
      ]);

      await _tippe(tester, find.text('Prüfung zurücknehmen'));
      expect(find.text('Prüfung zurücknehmen?'), findsNothing);
      expect(find.widgetWithText(StatusChip, 'Abgelaufen – prüfen'), findsOneWidget);
      expect(await _verlauf(tester, db), isEmpty);

      // Mit Notiz – etwa abgehakt in der Terminliste – kommt die Rückfrage.
      await tester.runAsync(() => _fristMitNotiz(db, 'Strom', DateTime.utc(2026, 5, 31)));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(StatusChip, 'Frist geprüft'), findsOneWidget);
      await _tippe(tester, find.text('Prüfung zurücknehmen'));
      expect(find.text(rueckfragetext), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      expect(find.widgetWithText(StatusChip, 'Frist geprüft'), findsOneWidget);
      expect(await _verlauf(tester, db), hasLength(1));

      await _tippe(tester, find.text('Prüfung zurücknehmen'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Zurücknehmen'));
      expect(find.widgetWithText(StatusChip, 'Abgelaufen – prüfen'), findsOneWidget);
      expect((await _gespeichert(tester, db, 'Strom')).fristGeprueftBis, isNull);
      expect(await _verlauf(tester, db), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('eine Notiz aus Leerzeichen zählt wie in der Terminliste als keine Notiz',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await _beispielvertraege(db);
        await _fristMitNotiz(db, 'Strom', DateTime.utc(2027, 5, 31));
        await db.update(db.erledigteTermine).write(
            const ErledigteTermineCompanion(notiz: Value('  ')));
      });
      await oeffne(tester, 'Strom');

      await _tippe(tester, find.text('Prüfung zurücknehmen'));
      expect(find.text('Prüfung zurücknehmen?'), findsNothing);
      expect(find.widgetWithText(StatusChip, 'OK · 148 Tage'), findsOneWidget);
      expect((await _gespeichert(tester, db, 'Strom')).fristGeprueftBis, isNull);
      expect(await _verlauf(tester, db), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('eine Prüfung ohne Eintrag im Verlauf geht ohne Rückfrage zurück',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await _beispielvertraege(db);
        await _aendere(
            db, 'Strom', VertraegeCompanion(fristGeprueftBis: Value(DateTime.utc(2027, 5, 31))));
      });
      await oeffne(tester, 'Strom');

      await _tippe(tester, find.text('Prüfung zurücknehmen'));
      expect(find.text('Prüfung zurücknehmen?'), findsNothing);
      expect(find.widgetWithText(StatusChip, 'OK · 148 Tage'), findsOneWidget);
      expect((await _gespeichert(tester, db, 'Strom')).fristGeprueftBis, isNull);
      expect(await _verlauf(tester, db), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('gibt es den Vertrag nicht mehr, meldet „Frist geprüft“ das und schreibt nichts',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: _beispielvertraege);
      await oeffne(tester, 'Strom');

      // An der App vorbei, damit die Ansicht davon nichts erfährt.
      await tester.runAsync(() => db.customStatement("DELETE FROM vertraege WHERE name = 'Strom'"));
      await _tippe(tester, find.text('Frist geprüft – läuft weiter'));

      expect(find.text('Den Vertrag „Strom“ gibt es nicht mehr.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(await _verlauf(tester, db), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('lässt sich „Frist geprüft“ nicht speichern, meldet die Ansicht das',
        (tester) async {
      final db = await starteApp(
        tester,
        vorbereiten: _beispielvertraege,
        ueberschreiben: [_werfendesRepository],
      );
      await oeffne(tester, 'Strom');

      await _tippe(tester, find.text('Frist geprüft – läuft weiter'));
      expect(find.text('Der Haken ließ sich nicht speichern. (Exception: Platte voll)'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(find.text('Frist geprüft – läuft weiter'), findsOneWidget);
      expect((await _gespeichert(tester, db, 'Strom')).fristGeprueftBis, isNull);
      expect(await _verlauf(tester, db), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('lässt sich die Prüfung nicht zurücknehmen, meldet die Ansicht das',
        (tester) async {
      final db = await starteApp(
        tester,
        vorbereiten: (db) async {
          await _beispielvertraege(db);
          await _fristMitNotiz(db, 'Strom', DateTime.utc(2027, 5, 31));
        },
        ueberschreiben: [_werfendesRepository],
      );
      await oeffne(tester, 'Strom');

      await _tippe(tester, find.text('Prüfung zurücknehmen'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Zurücknehmen'));
      expect(find.text('Der Haken ließ sich nicht zurücknehmen. (Exception: Platte voll)'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(find.widgetWithText(StatusChip, 'Verlängert bis 31.05.2028'), findsOneWidget);
      expect((await _gespeichert(tester, db, 'Strom')).fristGeprueftBis,
          DateTime.utc(2027, 5, 31));
      expect([for (final e in await _verlauf(tester, db)) e.$5], ['Angebote verglichen, bleibt']);
      await beendeApp(tester);
    });

    testWidgets('die Zahlungen stehen nach Datum, am selben Tag die zuletzt erfasste zuerst',
        (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _beispielvertraege(db);
        final repo = VertraegeRepository(db);
        await repo.zahlungErfassen(
            vertrag: 'Strom', datum: DateTime.utc(2026, 11, 2), betrag: 20, notiz: 'Nachzahlung');
        await repo.zahlungErfassen(
            vertrag: 'Strom', datum: DateTime.utc(2026, 10, 15), betrag: 95, notiz: 'Oktober');
      });
      await oeffne(tester, 'Strom');

      expect(find.text('3 Zahlungen'), findsOneWidget);
      final november = find.text('02.11.2026');
      expect(november, findsNWidgets(2));
      final nachzahlung = tester.getCenter(find.text('Nachzahlung')).dy;
      expect(tester.getCenter(november.first).dy, closeTo(nachzahlung, 0.5));
      expect(tester.getCenter(november.last).dy, greaterThan(nachzahlung));
      expect(tester.getCenter(find.text('Oktober')).dy,
          greaterThan(tester.getCenter(november.last).dy));
      await beendeApp(tester);
    });

    testWidgets('eine Zahlung in einem abgeschlossenen Jahr zeigt beide Hinweise',
        (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await ladeMappe(db);
        await VertraegeRepository(db)
            .zahlungErfassen(vertrag: 'Strom', datum: DateTime.utc(2025, 3, 15), betrag: 95);
      });
      await oeffne(tester, 'Strom');
      await _tippe(tester, find.text('15.03.2025'));
      expect(find.text('Zahlung bearbeiten'), findsOneWidget);
      expect(find.byType(Hinweisband), findsNothing);

      const jahr = 'Das Jahr 2025 ist schon abgeschlossen; seine archivierten Werte rechnet die '
          'App nicht neu. Übernimm die Änderung bei Bedarf im Jahresblatt mit „Aus dem Ist neu '
          'berechnen“.';
      await tester.enterText(_feld('Datum'), '15.03.2026');
      await tester.pump();
      final baender = tester.widgetList<Hinweisband>(find.byType(Hinweisband)).toList();
      expect([for (final b in baender) b.text], [importsatzAendern, jahr]);
      // Zwischen dem letzten Band und „Vereinbart“ bleibt Abstand.
      expect(
        tester.getTopLeft(find.textContaining('Vereinbart:')).dy -
            tester.getBottomLeft(find.byType(Hinweisband).last).dy,
        closeTo(Mass.abstand20, 0.5),
      );

      await tester.enterText(_feld('Datum'), '15.03.2025');
      await tester.pump();
      expect(find.byType(Hinweisband), findsNothing);
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Die Zahlung vom 15.03.2025 über ${euro(95)} auf „Strom“'),
          findsOneWidget);
      final band = tester.widget<Hinweisband>(find.byType(Hinweisband));
      expect((band.typ, band.text), (StatusTyp.warnung, jahr));

      await tester.tap(find.text('Abbrechen').last);
      await tester.pumpAndSettle();
      expect(find.text('Zahlung löschen?'), findsNothing);
      expect(find.text('Zahlung bearbeiten'), findsOneWidget);
      await beendeApp(tester);
    });
  });

  group('Vertragsdialog', () {
    const hilfeAktiv = 'Zählt im Plan bis zu diesem Monat.';
    const hilfeOhneEnde = 'Ohne Enddatum zählt der gekündigte Vertrag im Plan nicht.';
    const hilfeVertragsjahr =
        'Nur wenn das Vertragsjahr nicht am Beginn startet, z. B. immer am 01.01.';
    const hilfeVertragsjahrZahltag = '$hilfeVertragsjahr Ohne erfasste Zahlung auch der Zahltag.';
    const hilfeBeginn =
        'Ein Tag, an dem schon gezahlt wurde, kein künftiger. Erfasste Zahlungen gehen vor.';
    const intervallFest = 'Die Beitragsänderungen stehen in der Vertragsansicht. Solange es '
        'Beitragsänderungen gibt, bleibt das Intervall fest.';

    testWidgets('die Felder stehen in acht Zeilen, Zeile 3 mit drei gleich breiten Feldern',
        (tester) async {
      await starteApp(tester, vorbereiten: _beispielvertraege);
      await _oeffneVertraege(tester);
      await _vertragBearbeiten(tester, 'Strom');

      final zeilen = [
        [_feld('Vertrag'), _feld('Anbieter')],
        [_auswahl('Kategorie'), _feld('Vertragsnummer')],
        [_feld('Betrag'), _auswahl('Intervall'), _feld('Erlaubte Abweichung')],
        [_feld('Beginn'), _auswahl('Status'), _feld('Endet am')],
        [_feld('Mindestlaufzeit'), _feld('Verlängerung'), _feld('Kündigungsfrist')],
        [_feld('Vertragsjahr beginnt am'), find.byType(CheckboxListTile)],
        [find.text('Kündbar zum 31.05.2027 · Kündigung bis 30.04.2027')],
        [_feld('Notiz')],
      ];
      var oben = double.negativeInfinity;
      for (final zeile in zeilen) {
        final links = [for (final f in zeile) tester.getTopLeft(f)];
        for (final (i, l) in links.indexed) {
          expect(l.dy, closeTo(links.first.dy, 0.5), reason: 'Zeile ${zeilen.indexOf(zeile)}');
          if (i > 0) expect(l.dx, greaterThan(links[i - 1].dx));
        }
        expect(links.first.dy, greaterThan(oben));
        oben = links.first.dy;
      }

      // Zeile 3: drei gleich breite Felder in denselben Spalten wie Zeile 4.
      final betrag = tester.getRect(_feld('Betrag'));
      final intervall = tester.getRect(_auswahl('Intervall'));
      final abweichung = tester.getRect(_feld('Erlaubte Abweichung'));
      final endetAm = tester.getRect(_feld('Endet am'));
      expect(betrag.width, closeTo(intervall.width, 0.5));
      expect(betrag.width, closeTo(endetAm.width, 0.5));
      expect(abweichung.width, closeTo(endetAm.width, 0.5));
      expect(intervall.left, closeTo(tester.getRect(_auswahl('Status')).left, 0.5));
      expect(abweichung.left, closeTo(endetAm.left, 0.5));
      // Die Notiz steht über die volle Breite, mehrzeilig.
      final notiz = tester.getRect(_feld('Notiz'));
      expect(notiz.left, closeTo(betrag.left, 0.5));
      expect(notiz.right, closeTo(endetAm.right, 0.5));
      final notizfeld = tester.widget<TextField>(
          find.descendant(of: _feld('Notiz'), matching: find.byType(TextField)));
      expect((notizfeld.minLines, notizfeld.maxLines), (2, 4));
      expect(notizfeld.keyboardType, TextInputType.multiline);
      expect(find.byType(Hinweisband), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('die Hilfen von „Endet am“ und „Vertragsjahr beginnt am“ sind ganz zu lesen',
        (tester) async {
      await starteApp(tester, vorbereiten: _beispielvertraege);
      await _oeffneVertraege(tester);

      await _vertragBearbeiten(tester, 'Strom');
      expect(find.text(hilfeAktiv), findsOneWidget);
      expect(_ganz(tester, hilfeAktiv), isTrue);
      expect(_ganz(tester, hilfeVertragsjahr), isTrue);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();

      // Ein gekündigter Vertrag ohne Ende sagt es schon beim Öffnen; das Feld
      // bleibt dabei leer.
      await _vertragBearbeiten(tester, 'Zeitschriften-Abo');
      expect(find.text(hilfeOhneEnde), findsOneWidget);
      expect(_ganz(tester, hilfeOhneEnde), isTrue);
      expect(_inhalt(tester, 'Endet am'), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('die Hilfen unter „Beginn“ und „Vertragsjahr beginnt am“ folgen dem Intervall',
        (tester) async {
      await starteApp(tester, vorbereiten: _beispielvertraege);
      await _oeffneVertraege(tester);
      await tester.tap(find.text('Neuer Vertrag'));
      await tester.pumpAndSettle();
      Finder unter(String feld, String hilfe) =>
          find.descendant(of: _feld(feld), matching: find.text(hilfe));

      // Monatlich ist vorgewählt: kein Zahltag aus Beginn oder Vertragsjahr.
      expect(find.text(hilfeBeginn), findsNothing);
      expect(unter('Vertragsjahr beginnt am', hilfeVertragsjahr), findsOneWidget);
      expect(find.text(hilfeVertragsjahrZahltag), findsNothing);

      await _waehle(tester, 'Intervall', 'jährlich');
      expect(unter('Beginn', hilfeBeginn), findsOneWidget);
      expect(unter('Vertragsjahr beginnt am', hilfeVertragsjahrZahltag), findsOneWidget);
      // Beide ganz zu lesen, auch im drittelbreiten Feld „Beginn“.
      expect(_ganz(tester, hilfeBeginn), isTrue);
      expect(_ganz(tester, hilfeVertragsjahrZahltag), isTrue);

      await _waehle(tester, 'Intervall', 'monatlich');
      expect(find.text(hilfeBeginn), findsNothing);
      expect(unter('Vertragsjahr beginnt am', hilfeVertragsjahr), findsOneWidget);
      for (final intervall in ['vierteljährlich', 'halbjährlich']) {
        await _waehle(tester, 'Intervall', intervall);
        expect(find.text(hilfeBeginn), findsOneWidget, reason: intervall);
        expect(find.text(hilfeVertragsjahrZahltag), findsOneWidget, reason: intervall);
      }
      await beendeApp(tester);
    });

    testWidgets('ein festes Intervall mit Rhythmus zeigt die Hilfe unter „Beginn“',
        (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _beispielvertraege(db);
        await _rhythmusvertrag(db, 'Wohngebäude', betrag: 120, beginn: DateTime.utc(2024, 3, 15));
        await _beitrag(db, 'Wohngebäude', DateTime.utc(2025, 3, 15), 130);
      });
      await _oeffneVertraege(tester);
      await _vertragBearbeiten(tester, 'Wohngebäude');

      // Die Beitragsänderung sperrt das Intervall; die Hilfe richtet sich danach.
      expect(
        tester.widget<DropdownButtonFormField<String>>(_auswahl('Intervall')).onChanged,
        isNull,
      );
      expect(find.text(hilfeBeginn), findsOneWidget);
      expect(find.text(hilfeVertragsjahrZahltag), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('„Endet am“ ergänzt eine Kurzform um das Jahr des Stichtags', (tester) async {
      await starteApp(tester, vorbereiten: _beispielvertraege);
      await _oeffneVertraege(tester);
      await _vertragBearbeiten(tester, 'Strom');

      await tester.enterText(_feld('Endet am'), '31.10.');
      await _feldVerlassen(tester);
      expect(_inhalt(tester, 'Endet am'), '31.10.2026');
      await beendeApp(tester);
    });

    testWidgets('ein Ende vor dem Beginn wird abgelehnt', (tester) async {
      final db = await starteApp(tester, vorbereiten: _beispielvertraege);
      await _oeffneVertraege(tester);
      await _vertragBearbeiten(tester, 'Strom');

      await tester.enterText(_feld('Endet am'), '31.05.2025');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(find.text('Ende liegt vor dem Beginn'), findsOneWidget);
      expect((await _gespeichert(tester, db, 'Strom')).endetAm, isNull);

      // Ein vergangenes Ende nach dem Beginn ist erlaubt.
      await tester.enterText(_feld('Endet am'), '30.11.2026');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(find.text('Vertrag bearbeiten'), findsNothing);
      expect((await _gespeichert(tester, db, 'Strom')).endetAm, DateTime.utc(2026, 11, 30));
      await beendeApp(tester);
    });

    testWidgets('die Hilfe von „Endet am“ folgt dem Status', (tester) async {
      await starteApp(tester, vorbereiten: _beispielvertraege);
      await _oeffneVertraege(tester);
      await tester.tap(find.text('Neuer Vertrag'));
      await tester.pumpAndSettle();
      expect(find.text(hilfeAktiv), findsOneWidget);

      // Ohne Beginn gibt es kein kündbares Ende; das Feld bleibt leer.
      await _waehle(tester, 'Status', 'Gekündigt');
      expect(find.text(hilfeOhneEnde), findsOneWidget);
      expect(find.text(hilfeAktiv), findsNothing);
      expect(_inhalt(tester, 'Endet am'), isEmpty);

      await tester.enterText(_feld('Endet am'), '31.01.2027');
      await tester.pump();
      expect(find.text(hilfeAktiv), findsOneWidget);
      await _waehle(tester, 'Status', 'Aktiv');
      await tester.enterText(_feld('Endet am'), '');
      await tester.pump();
      expect(find.text(hilfeAktiv), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('beim Kündigen steht das nächste kündbare Ende schon in „Endet am“',
        (tester) async {
      await starteApp(tester, vorbereiten: _beispielvertraege);
      await _oeffneVertraege(tester);
      await _vertragBearbeiten(tester, 'Internet & Festnetz');
      expect(_inhalt(tester, 'Endet am'), isEmpty);

      await _waehle(tester, 'Status', 'Gekündigt');
      expect(_inhalt(tester, 'Endet am'), '31.01.2027');
      // Zurück auf „Aktiv“ bleibt das Datum stehen.
      await _waehle(tester, 'Status', 'Aktiv');
      expect(_inhalt(tester, 'Endet am'), '31.01.2027');
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();

      // Ein eingetragenes Datum wird nicht überschrieben.
      await _vertragBearbeiten(tester, 'Internet & Festnetz');
      await tester.enterText(_feld('Endet am'), '28.02.2027');
      await _waehle(tester, 'Status', 'Gekündigt');
      expect(_inhalt(tester, 'Endet am'), '28.02.2027');
      await beendeApp(tester);
    });

    testWidgets('Vorbelegung bei geprüfter Frist ist das nächste kündbare Ende',
        (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _beispielvertraege(db);
        await _aendere(
            db, 'Strom', VertraegeCompanion(fristGeprueftBis: Value(DateTime.utc(2027, 5, 31))));
      });
      await _oeffneVertraege(tester);
      expect(find.text('Verlängert bis 31.05.2028'), findsOneWidget);
      await _vertragBearbeiten(tester, 'Strom');

      await _waehle(tester, 'Status', 'Gekündigt');
      expect(_inhalt(tester, 'Endet am'), '31.05.2027');
      await beendeApp(tester);
    });

    testWidgets('ein kündbares Ende vor dem Stichtag wird nicht vorbelegt', (tester) async {
      await starteApp(tester, vorbereiten: _beispielvertraege);
      await _oeffneVertraege(tester);

      // Ohne Verlängerung ist das Ende der Mindestlaufzeit (31.12.2024) längst vorbei.
      for (final mindestlaufzeit in ['12', '0']) {
        await _vertragBearbeiten(tester, 'Strom');
        await tester.enterText(_feld('Beginn'), '01.01.2024');
        await tester.enterText(_feld('Mindestlaufzeit'), mindestlaufzeit);
        await tester.enterText(_feld('Verlängerung'), '');
        await tester.pump();
        await _waehle(tester, 'Status', 'Gekündigt');
        expect(_inhalt(tester, 'Endet am'), isEmpty);
        expect(find.text('Ende liegt vor dem Beginn'), findsNothing);
        expect(find.text(hilfeOhneEnde), findsOneWidget);
        await tester.tap(find.text('Abbrechen'));
        await tester.pumpAndSettle();
      }
      await beendeApp(tester);
    });

    testWidgets('eine Kündigungsfrist in Wochen wird als Tage gespeichert', (tester) async {
      final db = await starteApp(tester, vorbereiten: _beispielvertraege);
      await _oeffneVertraege(tester);
      await _vertragBearbeiten(tester, 'Strom');

      final frist = _feld('Kündigungsfrist');
      expect(_einheit('Monate'), findsOneWidget);
      await tester.tap(_einheit('Monate'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Wochen').last);
      await tester.pumpAndSettle();
      await tester.enterText(frist, '2');
      await tester.pump();
      // Beginn 01.06.2025, 12 Monate, Verlängerung 12: Ende 31.05.2027, 14 Tage vorher.
      expect(find.text('Kündbar zum 31.05.2027 · Kündigung bis 17.05.2027'), findsOneWidget);
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();

      final strom = await _gespeichert(tester, db, 'Strom');
      expect(strom.kuendigungsfristTage, 14);
      expect(strom.kuendigungsfristMonate, 1);

      await _vertragBearbeiten(tester, 'Strom');
      expect(_einheit('Wochen'), findsOneWidget);
      expect(_inhalt(tester, 'Kündigungsfrist'), '2');

      // Zurück auf Monate: Die Tage fallen weg.
      await tester.tap(_einheit('Wochen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Monate').last);
      await tester.pumpAndSettle();
      await tester.enterText(_feld('Kündigungsfrist'), '3');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      final zurueck = await _gespeichert(tester, db, 'Strom');
      expect(zurueck.kuendigungsfristTage, isNull);
      expect(zurueck.kuendigungsfristMonate, 3);
      await beendeApp(tester);
    });

    testWidgets('die Fristvorschau braucht einen Anker und kennt „jederzeit kündbar“',
        (tester) async {
      await starteApp(tester, vorbereiten: _beispielvertraege);
      await _oeffneVertraege(tester);
      await tester.tap(find.text('Neuer Vertrag'));
      await tester.pumpAndSettle();
      expect(
        find.text('Ohne Vertragsbeginn und ohne „Vertragsjahr beginnt am“ werden keine Fristen '
            'berechnet.'),
        findsOneWidget,
      );

      await tester.enterText(_feld('Beginn'), '01.01.2024');
      await tester.enterText(_feld('Mindestlaufzeit'), '1');
      await tester.enterText(_feld('Verlängerung'), '1');
      await tester.enterText(_feld('Kündigungsfrist'), '0');
      await tester.pump();
      expect(find.text('Kündbar zum 31.12.2026 · Kündigung bis 31.12.2026'), findsOneWidget);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pump();
      expect(find.text('Jederzeit kündbar · frühestes Ende 03.12.2026'), findsOneWidget);

      // Ohne Beginn rechnet das Vertragsjahr allein.
      await tester.tap(find.byType(CheckboxListTile));
      await tester.enterText(_feld('Beginn'), '');
      await tester.enterText(_feld('Vertragsjahr beginnt am'), '01.01.2020');
      await tester.enterText(_feld('Mindestlaufzeit'), '12');
      await tester.enterText(_feld('Verlängerung'), '12');
      await tester.enterText(_feld('Kündigungsfrist'), '3');
      await tester.pump();
      expect(find.text('Kündbar zum 31.12.2027 · Kündigung bis 30.09.2027'), findsOneWidget);

      await tester.enterText(_feld('Kündigungsfrist'), 'x');
      await tester.pump();
      expect(find.text('Laufzeiten bitte in ganzen Monaten angeben.'), findsOneWidget);
      await tester.tap(_einheit('Monate'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tage').last);
      await tester.pumpAndSettle();
      expect(find.text('Kündigungsfrist bitte in ganzen Tagen angeben.'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('Ende, Vertragsjahr, „jederzeit kündbar“ und Frist werden gespeichert',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await _beispielvertraege(db);
        await _aendere(
            db, 'Strom', VertraegeCompanion(fristGeprueftBis: Value(DateTime.utc(2027, 5, 31))));
      });
      await _oeffneVertraege(tester);
      await _vertragBearbeiten(tester, 'Strom');
      expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value, isFalse);

      await tester.enterText(_feld('Endet am'), '31.05.2028');
      await tester.enterText(_feld('Vertragsjahr beginnt am'), '01.01.2025');
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pump();
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();

      var strom = await _gespeichert(tester, db, 'Strom');
      expect(strom.endetAm, DateTime.utc(2028, 5, 31));
      expect(strom.laufzeitAb, DateTime.utc(2025, 1, 1));
      expect(strom.jederzeitKuendbar, isTrue);
      expect(strom.kuendigungsfristMonate, 1);
      expect(strom.kuendigungsfristTage, isNull);
      // Die geprüfte Frist setzt der Dialog nicht; sie bleibt gespeichert.
      expect(strom.fristGeprueftBis, DateTime.utc(2027, 5, 31));

      await _vertragBearbeiten(tester, 'Strom');
      expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value, isTrue);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.enterText(_feld('Endet am'), '');
      await tester.enterText(_feld('Vertragsjahr beginnt am'), '');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      strom = await _gespeichert(tester, db, 'Strom');
      expect(strom.endetAm, isNull);
      expect(strom.laufzeitAb, isNull);
      expect(strom.jederzeitKuendbar, isNull);
      expect(strom.fristGeprueftBis, DateTime.utc(2027, 5, 31));
      await beendeApp(tester);
    });

    testWidgets('die Notiz wird gespeichert, in der Ansicht gezeigt und lässt sich leeren',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: _beispielvertraege);
      await _oeffneVertraege(tester);
      await _vertragBearbeiten(tester, 'Strom');
      expect(_inhalt(tester, 'Notiz'), isEmpty);

      await tester.enterText(_feld('Notiz'), 'Kündigung per Mail');
      // Enter macht im Notizfeld einen Zeilenumbruch und speichert nicht.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Vertrag bearbeiten'), findsOneWidget);
      await tester.enterText(_feld('Notiz'), '  Kündigung per Mail  ');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();

      expect((await _gespeichert(tester, db, 'Strom')).notiz, 'Kündigung per Mail');
      expect(find.text('Kündigung per Mail'), findsOneWidget);
      expect(find.text('Noch keine Notiz.'), findsNothing);

      // Beim nächsten Öffnen steht sie im Feld; geleert wird sie wieder NULL.
      await _vertragBearbeiten(tester, 'Strom');
      expect(_inhalt(tester, 'Notiz'), 'Kündigung per Mail');
      await tester.enterText(_feld('Notiz'), '   ');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect((await _gespeichert(tester, db, 'Strom')).notiz, isNull);
      expect(find.text('Noch keine Notiz.'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('die erlaubte Abweichung wird gespeichert und gilt für die letzte Zahlung',
        (tester) async {
      const hilfe = 'Leer: Jede Abweichung wird gemeldet.';
      const fehler = 'Betrag ab 0 angeben, z. B. 5,00';
      final db = await starteApp(tester, vorbereiten: _beispielvertraege);
      await _oeffneVertraege(tester);
      await _vertragBearbeiten(tester, 'Strom');

      // Die Bezeichnung steht auch im leeren Feld ganz darüber; die Hilfe bricht
      // im drittelbreiten Feld auf zwei Zeilen um.
      expect(_inhalt(tester, 'Erlaubte Abweichung'), isEmpty);
      expect(_ganz(tester, 'Erlaubte Abweichung'), isTrue);
      expect(
        tester.getBottomLeft(find.text('Erlaubte Abweichung')).dy,
        lessThan(tester.getTopLeft(find.text('Leer: Jede Abweichung wird gemeldet.')).dy - 40),
      );
      expect(_ganz(tester, hilfe), isTrue);
      final absatz = tester.renderObject<RenderParagraph>(find.text(hilfe));
      expect(absatz.size.height, greaterThan(1.5 * absatz.text.style!.fontSize!));

      await tester.enterText(_feld('Erlaubte Abweichung'), '-1');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(find.text(fehler), findsOneWidget);
      expect(_ganz(tester, fehler), isTrue);
      expect((await _gespeichert(tester, db, 'Strom')).betragstoleranz, isNull);

      await tester.enterText(_feld('Erlaubte Abweichung'), '5');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect((await _gespeichert(tester, db, 'Strom')).betragstoleranz, 5.0);
      // 105 € gegen 95 €: 10 € liegen über den erlaubten 5 €.
      expect(find.text('am 02.11.2026 · ${euroMitVorzeichen(10)} zum Vertrag'), findsOneWidget);

      await _vertragBearbeiten(tester, 'Strom');
      expect(_inhalt(tester, 'Erlaubte Abweichung'), '5,00');
      await tester.enterText(_feld('Erlaubte Abweichung'), '10');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect((await _gespeichert(tester, db, 'Strom')).betragstoleranz, 10.0);
      // Innerhalb der erlaubten Abweichung gilt die Zahlung als vereinbart; die
      // Abweichung steht trotzdem da.
      expect(find.text('am 02.11.2026 · wie vereinbart (${euroMitVorzeichen(10)})'),
          findsOneWidget);
      expect(find.widgetWithText(StatusChip, 'Betrag weicht ab'), findsNothing);

      await _vertragBearbeiten(tester, 'Strom');
      await tester.enterText(_feld('Erlaubte Abweichung'), '');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect((await _gespeichert(tester, db, 'Strom')).betragstoleranz, isNull);
      await beendeApp(tester);
    });

    group('Hinweis auf abgeschlossene Jahre bei „Endet am“', () {
      Future<void> mitJahren(AppDatenbank db) async {
        await _beispielvertraege(db);
        for (final j in [2019, 2020, 2025]) {
          await db.into(db.jahre).insert(JahreCompanion.insert(
                jahr: Value(j),
                einnahmen: 0,
                ausgaben: 0,
                gesamtvermoegen: 0,
                schulden: 0,
              ));
        }
      }

      Finder band(String satz) =>
          find.ancestor(of: find.text(satz), matching: find.byType(Hinweisband));

      const nur2025 = 'Das Jahr 2025 ist schon abgeschlossen; seine archivierten Werte rechnet '
          'die App nicht neu.';
      const ab2020 = 'Die Jahre 2020 und 2025 sind schon abgeschlossen; ihre archivierten Werte '
          'rechnet die App nicht neu.';
      const alle = 'Die Jahre 2019, 2020 und 2025 sind schon abgeschlossen; ihre archivierten '
          'Werte rechnet die App nicht neu.';

      testWidgets('ab dem früheren Ende oder, wenn der Vertrag nicht zählte, ab dem Beginn',
          (tester) async {
        await starteApp(tester, vorbereiten: mitJahren);
        await _oeffneVertraege(tester);

        // Aktiv ohne Ende: Es zählt nur das neue Ende.
        await _vertragBearbeiten(tester, 'Internet & Festnetz');
        await tester.enterText(_feld('Beginn'), '01.03.2020');
        await tester.enterText(_feld('Endet am'), '31.12.2025');
        await tester.pump();
        expect(band(nur2025), findsOneWidget);
        await tester.tap(find.text('Abbrechen'));
        await tester.pumpAndSettle();

        // Gekündigt ohne Ende zählte bisher gar nicht: ab dem Beginn.
        await _vertragBearbeiten(tester, 'Zeitschriften-Abo');
        expect(find.byType(Hinweisband), findsNothing);
        await tester.enterText(_feld('Beginn'), '01.03.2020');
        await tester.enterText(_feld('Endet am'), '31.12.2025');
        await tester.pump();
        expect(band(ab2020), findsOneWidget);

        // Ohne Beginn sind alle abgeschlossenen Jahre betroffen.
        await tester.enterText(_feld('Beginn'), '');
        await tester.pump();
        expect(band(alle), findsOneWidget);

        // Ein unlesbares Ende ist keine Änderung.
        await tester.enterText(_feld('Endet am'), '31.13.');
        await tester.pump();
        expect(find.byType(Hinweisband), findsNothing);
        await beendeApp(tester);
      });

      testWidgets('ein geleertes Ende betrifft die Jahre ab dem Beginn, ein Statuswechsel nichts',
          (tester) async {
        await starteApp(tester, vorbereiten: (db) async {
          await mitJahren(db);
          await _aendere(db, 'Zeitschriften-Abo',
              VertraegeCompanion(endetAm: Value(DateTime.utc(2025, 12, 31))));
        });
        await _oeffneVertraege(tester);

        await _vertragBearbeiten(tester, 'Zeitschriften-Abo');
        await tester.enterText(_feld('Beginn'), '01.03.2020');
        await tester.enterText(_feld('Endet am'), '');
        await tester.pump();
        expect(band(ab2020), findsOneWidget);
        // Mit dem Band ist der Dialog höher als das Fenster.
        await _tippe(tester, find.text('Abbrechen'));

        await _vertragBearbeiten(tester, 'Zeitschriften-Abo');
        await tester.enterText(_feld('Beginn'), '01.03.2020');
        await _waehle(tester, 'Status', 'Aktiv');
        expect(_inhalt(tester, 'Endet am'), '31.12.2025');
        expect(find.byType(Hinweisband), findsNothing);
        await beendeApp(tester);
      });
    });

    testWidgets('mit Beitragsänderungen heißt das Feld „Betrag ab Beginn“, das Intervall bleibt',
        (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _beispielvertraege(db);
        await _beitrag(db, 'Strom', DateTime.utc(2027, 1, 1), 105);
        // Vor dem Beginn am 01.02.2025: zählt nicht.
        await _beitrag(db, 'Internet & Festnetz', DateTime.utc(2025, 1, 1), 34.99);
      });
      await _oeffneVertraege(tester);

      await _vertragBearbeiten(tester, 'Strom');
      expect(_feld('Betrag ab Beginn'), findsOneWidget);
      expect(_inhalt(tester, 'Betrag ab Beginn'), '95,00');
      expect(tester.widget<DropdownButtonFormField<String>>(_auswahl('Intervall')).onChanged,
          isNull);
      expect(
        find.text('Aktuell gelten ${euro(95)}, ab 01/2027 ${euro(105)}. $intervallFest'),
        findsOneWidget,
      );
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();

      await _vertragBearbeiten(tester, 'Internet & Festnetz');
      expect(_feld('Betrag ab Beginn'), findsOneWidget);
      expect(find.text('Aktuell gelten ${euro(39.99)}. $intervallFest'), findsOneWidget);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();

      // Ohne Beitragsänderungen wie bisher.
      await _vertragBearbeiten(tester, 'Zeitschriften-Abo');
      expect(_feld('Betrag'), findsOneWidget);
      expect(_feld('Betrag ab Beginn'), findsNothing);
      expect(tester.widget<DropdownButtonFormField<String>>(_auswahl('Intervall')).onChanged,
          isNotNull);
      expect(find.textContaining('Aktuell gelten'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('fehlen die gespeicherten Werte, wartet nur der gespeicherte Vertrag',
        (tester) async {
      final quelle = StreamController<List<BeitragsaenderungZeile>>.broadcast();
      addTearDown(quelle.close);
      final db = await starteApp(
        tester,
        vorbereiten: _beispielvertraege,
        ueberschreiben: [
          beitragsaenderungenProvider.overrideWith((ref) async* {
            yield const <BeitragsaenderungZeile>[];
            yield* quelle.stream;
          }),
        ],
      );
      await _oeffneVertraege(tester);
      final strom = await _gespeichert(tester, db, 'Strom');
      final beitraege = [
        BeitragsaenderungZeile(
          id: 1,
          vertragId: strom.id,
          gueltigAb: DateTime.utc(2027, 1, 1),
          betrag: 105,
          erhoehungDurchAnbieter: false,
        ),
      ];
      quelle.add(beitraege);
      await tester.pumpAndSettle();
      final kreis = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(CircularProgressIndicator),
      );

      // Ein neuer Vertrag braucht die Übersicht nicht.
      await tester.tap(find.text('Neuer Vertrag'));
      await tester.pumpAndSettle();
      quelle.addError(StateError('kaputt'));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Verträge konnten nicht geladen werden'), findsOneWidget);
      expect(kreis, findsNothing);
      expect(_feld('Vertrag'), findsOneWidget);
      await tester.tap(find.text('Abbrechen'));
      quelle.add(beitraege);
      await tester.pumpAndSettle();

      await _vertragBearbeiten(tester, 'Strom');
      expect(_feld('Betrag ab Beginn'), findsOneWidget);
      // Mit einem Fehler der Übersicht täte der Dialog sonst so, als gäbe es
      // keine Beitragsänderungen.
      quelle.addError(StateError('kaputt'));
      await tester.pump();
      await tester.pump();
      expect(kreis, findsOneWidget);
      expect(_feld('Betrag'), findsNothing);
      expect(_feld('Betrag ab Beginn'), findsNothing);

      quelle.add(beitraege);
      await tester.pump();
      await tester.pump();
      expect(kreis, findsNothing);
      expect(_feld('Betrag ab Beginn'), findsOneWidget);
      expect(_inhalt(tester, 'Vertrag'), 'Strom');
      await beendeApp(tester);
    });

    testWidgets('verschwindet der Vertrag, gilt er als einer ohne Beitragsänderungen',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await _beispielvertraege(db);
        await _beitrag(db, 'Strom', DateTime.utc(2027, 1, 1), 105);
      });
      await _oeffneVertraege(tester);
      await _vertragBearbeiten(tester, 'Strom');
      expect(_feld('Betrag ab Beginn'), findsOneWidget);

      final strom = await _gespeichert(tester, db, 'Strom');
      await tester.runAsync(() => VertraegeRepository(db).loeschen(strom));
      await tester.pumpAndSettle();
      expect(find.text('Vertrag bearbeiten'), findsOneWidget);
      expect(_feld('Betrag'), findsOneWidget);
      expect(_feld('Betrag ab Beginn'), findsNothing);
      expect(find.textContaining('Aktuell gelten'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('fällt eine Beitragsänderung aus der Laufzeit, fragt der Dialog nach',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await _beispielvertraege(db);
        await _beitrag(db, 'Strom', DateTime.utc(2027, 1, 1), 105);
      });
      await _oeffneVertraege(tester);
      await _vertragBearbeiten(tester, 'Strom');

      await tester.enterText(_feld('Endet am'), '31.12.2026');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(find.text('Vertrag trotzdem speichern?'), findsOneWidget);
      expect(
        find.text('1 Beitragsänderung liegt dann am oder vor dem Beginn oder nach dem Ende. Sie '
            'bleibt gespeichert, zählt aber nicht, solange Beginn und Ende so bleiben.'),
        findsOneWidget,
      );

      // Abbrechen speichert nichts, und der Dialog bleibt offen.
      await tester.tap(find.text('Abbrechen').last);
      await tester.pumpAndSettle();
      expect(find.text('Vertrag trotzdem speichern?'), findsNothing);
      expect(find.text('Vertrag bearbeiten'), findsOneWidget);
      expect((await _gespeichert(tester, db, 'Strom')).endetAm, isNull);

      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Trotzdem speichern'));
      await tester.pumpAndSettle();
      expect(find.text('Vertrag bearbeiten'), findsNothing);
      expect((await _gespeichert(tester, db, 'Strom')).endetAm, DateTime.utc(2026, 12, 31));
      await beendeApp(tester);
    });

    testWidgets('zählt eine Beitragsänderung wieder, sagt die Rückfrage das', (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await _beispielvertraege(db);
        // Vor dem Beginn am 01.06.2025: zählt bisher nicht.
        await _beitrag(db, 'Strom', DateTime.utc(2025, 3, 1), 90);
      });
      await _oeffneVertraege(tester);
      await _vertragBearbeiten(tester, 'Strom');

      // Ohne Änderung an Beginn und Ende gibt es keine Rückfrage.
      await tester.enterText(_feld('Anbieter'), 'Stadtwerke Musterstadt');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(find.text('Vertrag trotzdem speichern?'), findsNothing);
      expect((await _gespeichert(tester, db, 'Strom')).anbieter, 'Stadtwerke Musterstadt');

      await _vertragBearbeiten(tester, 'Strom');
      await tester.enterText(_feld('Beginn'), '01.01.2025');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(find.text('Vertrag trotzdem speichern?'), findsOneWidget);
      expect(find.text('1 Beitragsänderung, die bisher nicht zählte, zählt dann wieder.'),
          findsOneWidget);
      await tester.tap(find.text('Trotzdem speichern'));
      await tester.pumpAndSettle();
      expect((await _gespeichert(tester, db, 'Strom')).beginn, DateTime.utc(2025, 1, 1));
      await beendeApp(tester);
    });

    testWidgets('der Löschtext nennt die Beitragsänderungen', (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await _beispielvertraege(db);
        await _beitrag(db, 'Strom', DateTime.utc(2027, 1, 1), 105);
      });
      await _oeffneVertraege(tester);
      await _vertragBearbeiten(tester, 'Strom');

      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();
      expect(
        find.text('„Strom“ und alle dazu erfassten Zahlungen werden gelöscht. Die '
            'Beitragsänderung wird mitgelöscht. Das lässt sich nicht rückgängig machen.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Abbrechen').last);
      await tester.pumpAndSettle();

      await tester.runAsync(() => _beitrag(db, 'Strom', DateTime.utc(2027, 6, 1), 110));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();
      expect(
        find.text('„Strom“ und alle dazu erfassten Zahlungen werden gelöscht. Die 2 '
            'Beitragsänderungen werden mitgelöscht. Das lässt sich nicht rückgängig machen.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Löschen').last);
      await tester.pumpAndSettle();
      final uebrig = await tester.runAsync(() => db.select(db.beitragsaenderungen).get());
      expect(uebrig, isEmpty);
      await beendeApp(tester);
    });
  });

  group('Steuerbeleg zur Zahlung', () {
    const alsBeleg = 'Als Steuerbeleg …';
    const oeffnen = 'Steuerbeleg öffnen';
    const erstSpeichern =
        'Speichere zuerst deine Änderungen und öffne die Zahlung dann noch einmal.';
    const laedt = 'Steuerbelege werden geladen …';
    const bleibt = 'Der Steuerbeleg bleibt und zählt weiter.';
    final satz = 'vom 12.03.2026 über ${euro(85)}';

    /// Legt den Vertrag „Hausreinigung“ mit einer Zahlung an; liefert ihre Nummer.
    Future<int> zahlung(
      AppDatenbank db, {
      DateTime? datum,
      double betrag = 85,
      String notiz = '',
      bool? eingang,
      int? konto,
    }) async {
      final vorhanden = await (db.select(db.vertraege)
            ..where((v) => v.name.equals('Hausreinigung')))
          .get();
      if (vorhanden.isEmpty) {
        await db.into(db.vertraege).insert(VertraegeCompanion.insert(
              name: 'Hausreinigung',
              kategorie: 'Wohnen',
              betrag: 85,
              intervall: 'monatlich',
              beginn: Value(DateTime.utc(2025, 1, 1)),
            ));
      }
      return db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: datum ?? DateTime.utc(2026, 3, 12),
            zahlungsart: zahlungsartVertrag,
            zuordnung: 'Hausreinigung',
            betrag: betrag,
            notiz: Value(notiz),
            zufluss: Value(eingang),
            kontoId: Value(konto),
          ));
    }

    /// Ein Beleg über 85 €; mit [zu] gehört er zu dieser Zahlung.
    Future<int> beleg(AppDatenbank db, {int? zu, DateTime? datum, double betrag = 85}) =>
        db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
              datum: datum ?? DateTime.utc(2026, 3, 12),
              beschreibung: 'Hausreinigung',
              steuerkategorie: 'Haushaltsnahe Dienstleistungen',
              betrag: betrag,
              herkunft: Value(zu == null ? null : belegherkunftZahlung),
              zahlungId: Value(zu),
            ));

    Future<AppDatenbank> starte(
      WidgetTester tester,
      Future<void> Function(AppDatenbank db) daten, {
      List<Override> ueberschreiben = const [],
      bool klein = true,
    }) async {
      final db = await starteApp(
        tester,
        vorbereiten: (db) async {
          await _beispielvertraege(db);
          await daten(db);
        },
        ueberschreiben: ueberschreiben,
      );
      if (klein) tester.view.physicalSize = const Size(1100, 700);
      await _oeffneVertraege(tester);
      await tester.tap(find.text('Hausreinigung'));
      await tester.pumpAndSettle();
      return db;
    }

    /// Öffnet „Zahlung bearbeiten“ über die Zeile vom [tag].
    Future<void> bearbeite(WidgetTester tester, [String tag = '12.03.2026']) async {
      await _tippe(tester, find.text(tag));
      expect(find.text('Zahlung bearbeiten'), findsOneWidget);
    }

    Finder knopf(String text) => find.widgetWithText(TextButton, text);

    bool frei(WidgetTester tester, String text) =>
        tester.widget<TextButton>(knopf(text)).onPressed != null;

    List<(StatusTyp, String)> baender(WidgetTester tester) => [
          for (final b in tester.widgetList<Hinweisband>(find.descendant(
            of: find.byType(Dialog),
            matching: find.byType(Hinweisband),
          )))
            (b.typ, b.text),
        ];

    Future<void> schreibe(WidgetTester tester, String feld, String text) async {
      await tester.enterText(_feld(feld), text);
      await tester.pump();
    }

    Future<List<SteuerbelegZeile>> belege(WidgetTester tester, AppDatenbank db) async =>
        (await tester.runAsync(() => db.select(db.steuerbelege).get()))!;

    testWidgets('ohne Beleg steht der Knopf unter „Löschen“, beim Erfassen gibt es ihn nicht',
        (tester) async {
      await starte(tester, zahlung);
      await bearbeite(tester);
      expect(frei(tester, alsBeleg), isTrue);
      expect(knopf(oeffnen), findsNothing);
      expect(baender(tester), isEmpty);
      expect(find.text(erstSpeichern), findsNothing);
      expect(find.text(laedt), findsNothing);
      expect(tester.getSize(find.byType(Form)).width, 480 - 2 * Mass.abstand24);

      // „Löschen“ und der Belegknopf stehen untereinander, dieser auf einer
      // Linie mit „Abbrechen“ und „Speichern“; nichts läuft über.
      final loeschen = tester.getRect(knopf('Löschen'));
      final belegknopf = tester.getRect(knopf(alsBeleg));
      expect(belegknopf.top, greaterThanOrEqualTo(loeschen.bottom));
      expect(belegknopf.left, loeschen.left);
      expect(tester.getRect(knopf('Abbrechen')).bottom, closeTo(belegknopf.bottom, 0.5));
      expect(belegknopf.right, lessThanOrEqualTo(tester.getRect(knopf('Abbrechen')).left));
      expect(tester.takeException(), isNull);

      await _tippe(tester, find.text('Abbrechen'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Zahlung erfassen'));
      expect(find.byType(Dialograhmen), findsOneWidget);
      expect(knopf(alsBeleg), findsNothing);
      expect(baender(tester), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('jede ungespeicherte Änderung sperrt den Knopf, bis sie zurückgenommen ist',
        (tester) async {
      await starte(tester, (db) => zahlung(db, notiz: 'März, zwei Termine'));
      await bearbeite(tester);

      for (final (feld, anders, gleich) in [
        ('Notiz', 'März', ' März, zwei Termine '),
        ('Betrag', '85,01', '85'),
        ('Betrag', '', '85,00'),
        ('Datum', '13.03.2026', '12.03.2026'),
        ('Datum', 'bald', '12.03.2026'),
      ]) {
        await schreibe(tester, feld, anders);
        expect(frei(tester, alsBeleg), isFalse, reason: '$feld: $anders');
        expect(find.text(erstSpeichern), findsOneWidget, reason: '$feld: $anders');
        await schreibe(tester, feld, gleich);
        expect(frei(tester, alsBeleg), isTrue, reason: '$feld: $gleich');
        expect(find.text(erstSpeichern), findsNothing, reason: '$feld: $gleich');
      }

      Future<void> vertrag(String name) async {
        await _tippe(tester, find.byType(DropdownButtonFormField<int>));
        await tester.tap(find.text(name).last);
        await tester.pumpAndSettle();
      }

      await vertrag('Strom');
      expect(frei(tester, alsBeleg), isFalse);
      // Der Satz steht in eigener Zeile über den Knöpfen.
      final hinweis = tester.getRect(find.text(erstSpeichern));
      expect(tester.getRect(knopf('Löschen')).top - hinweis.bottom, closeTo(Mass.abstand8, 0.5));
      await vertrag('Hausreinigung');
      expect(frei(tester, alsBeleg), isTrue);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('ein gespeicherter Betrag mit halben Cent zählt nicht als Änderung',
        (tester) async {
      // Was das Feld beim Öffnen zeigt, ist unverändert, wie immer es rundet.
      for (final (betrag, gezeigt, anders) in [
        (12.345, '12,35', '12,34'),
        (1.045, zahlText(1.045), '1,06'),
      ]) {
        await starte(tester, (db) => zahlung(db, betrag: betrag));
        await bearbeite(tester);
        expect(_inhalt(tester, 'Betrag'), gezeigt);
        expect(frei(tester, alsBeleg), isTrue, reason: gezeigt);
        await schreibe(tester, 'Betrag', anders);
        expect(frei(tester, alsBeleg), isFalse);
        await beendeApp(tester);
      }
    });

    testWidgets('bei halben Cent gilt auch ein geleerter Betrag nicht als neuer', (tester) async {
      final vorhanden = (StatusTyp.info, 'Dazu gibt es einen Steuerbeleg $satz.');
      for (final betrag in [1.045, 2.675, 12.345]) {
        await starte(tester, (db) async => beleg(db, zu: await zahlung(db, betrag: betrag)));
        await bearbeite(tester);
        expect(baender(tester).last, vorhanden, reason: '$betrag');
        await schreibe(tester, 'Betrag', '');
        expect(baender(tester), [vorhanden], reason: '$betrag');
        await schreibe(tester, 'Betrag', '95');
        expect(
          baender(tester).last,
          (
            StatusTyp.info,
            'Der Steuerbeleg $satz bleibt, wie er ist – ändere ihn bei Bedarf selbst.',
          ),
          reason: '$betrag',
        );
        await beendeApp(tester);
      }
    });

    testWidgets('halbe Cent zeigen unverändert kein Band, ein Cent mehr oder weniger schon',
        (tester) async {
      for (final (betrag, gezeigt, anders) in [
        (1.045, '1,04', '1,03'),
        (250.755, '250,75', '250,74'),
        (12.345, '12,35', '12,36'),
      ]) {
        await starte(tester, (db) => zahlung(db, betrag: betrag));
        await bearbeite(tester);
        expect(_inhalt(tester, 'Betrag'), gezeigt);
        expect(baender(tester), isEmpty, reason: gezeigt);
        await schreibe(tester, 'Betrag', anders);
        expect(baender(tester), [(StatusTyp.info, importsatzAendern)], reason: anders);
        await schreibe(tester, 'Betrag', gezeigt);
        expect(baender(tester), isEmpty, reason: gezeigt);
        await beendeApp(tester);
      }
    });

    testWidgets('auch mit einem beschädigten Betrag öffnet sich die Zahlung', (tester) async {
      await starte(tester, (db) => zahlung(db, betrag: double.infinity));
      await bearbeite(tester);
      expect(tester.takeException(), isNull);
      expect(baender(tester), [(StatusTyp.info, importsatzAendern)]);
      await schreibe(tester, 'Betrag', '85');
      expect(tester.takeException(), isNull);
      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('ein anderes Konto sperrt, das leere Konto einer alten Zahlung nicht',
        (tester) async {
      await starte(tester, (db) async {
        await db.into(db.konten).insert(KontenCompanion.insert(
              name: 'Tagesgeld',
              art: kontoartTagesgeld,
              position: const Value(2),
            ));
        await zahlung(db);
      });
      await bearbeite(tester);
      expect(frei(tester, alsBeleg), isTrue);

      Future<void> konto(String name) async {
        await _tippe(tester, find.byType(DropdownButtonFormField<int>).first);
        await tester.tap(find.textContaining(name).last);
        await tester.pumpAndSettle();
      }

      await konto('Tagesgeld');
      expect(frei(tester, alsBeleg), isFalse);
      expect(find.text(erstSpeichern), findsOneWidget);
      await konto('Girokonto');
      expect(frei(tester, alsBeleg), isTrue);
      await beendeApp(tester);
    });

    testWidgets('gibt es den Vertrag nicht mehr, bleibt der Knopf frei', (tester) async {
      final db = await starte(tester, zahlung);
      final zeile = (await tester.runAsync(() => (db.select(db.zahlungen)
            ..where((z) => z.zuordnung.equals('Hausreinigung')))
          .getSingle()))!;
      final ort = tester.element(find.byType(VertraegeScreen));
      final alle = ProviderScope.containerOf(ort).read(vertragsuebersichtProvider).requireValue;
      final vertraege = [
        for (final v in alle)
          if (v.vertrag.name != 'Hausreinigung') v,
      ];
      unawaited(showDialog<void>(
        context: ort,
        builder: (_) => ZahlungDialog(vertraege: vertraege, bisher: zeile),
      ));
      await tester.pumpAndSettle();
      expect(frei(tester, alsBeleg), isTrue);
      await _tippe(tester, find.byType(DropdownButtonFormField<int>));
      await tester.tap(find.text('Strom').last);
      await tester.pumpAndSettle();
      expect(frei(tester, alsBeleg), isFalse);
      await beendeApp(tester);
    });

    testWidgets('mit Beleg nennt ein Band ihn; je nach Änderung steht genau eines da',
        (tester) async {
      await starte(tester, (db) async {
        // Ein Kontostand, damit es das Kästchen „Eingang aufs Konto“ gibt.
        await db.update(db.konten).write(KontenCompanion(
              anfangsstand: const Value(0),
              anfangsstandAm: Value(DateTime.utc(2026, 1, 1)),
            ));
        await beleg(db, zu: await zahlung(db));
      });
      await bearbeite(tester);
      final vorhanden = (StatusTyp.info, 'Dazu gibt es einen Steuerbeleg $satz.');
      final unveraendert = (
        StatusTyp.info,
        'Der Steuerbeleg $satz bleibt, wie er ist – ändere ihn bei Bedarf selbst.',
      );
      final pruefen = (
        StatusTyp.warnung,
        'Zu dieser Zahlung gibt es einen Steuerbeleg über ${euro(85)}. Er zählt weiter. '
            'Prüfe, ob das noch stimmt.',
      );
      expect(frei(tester, oeffnen), isTrue);
      expect(knopf(alsBeleg), findsNothing);
      expect(baender(tester), [vorhanden]);

      // Datum oder Betrag geändert: das Belegband als letztes.
      for (final (feld, anders, gleich) in [
        ('Betrag', '95', '85'),
        ('Datum', '11.03.2026', '12.03.2026'),
      ]) {
        await schreibe(tester, feld, anders);
        expect(baender(tester), [(StatusTyp.info, importsatzAendern), unveraendert]);
        expect(frei(tester, oeffnen), isFalse);
        expect(find.text(erstSpeichern), findsOneWidget);
        await schreibe(tester, feld, gleich);
        expect(baender(tester), [vorhanden]);
      }
      // Eine andere Notiz sperrt nur, und ein unlesbarer Betrag ist kein neuer.
      await schreibe(tester, 'Notiz', 'März');
      expect(baender(tester), [vorhanden]);
      expect(frei(tester, oeffnen), isFalse);
      await schreibe(tester, 'Notiz', '');
      await schreibe(tester, 'Betrag', '');
      expect(baender(tester), [vorhanden]);

      // Der Eingang geht dem geänderten Betrag vor.
      await schreibe(tester, 'Betrag', '95');
      await _tippe(tester, find.byType(CheckboxListTile));
      expect(baender(tester).last, pruefen);
      expect(baender(tester), isNot(contains(unveraendert)));
      expect(frei(tester, oeffnen), isFalse);
      await schreibe(tester, 'Betrag', '85');
      expect(baender(tester).last, pruefen);
      await _tippe(tester, find.byType(CheckboxListTile));
      expect(baender(tester), [vorhanden]);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('ein Eingang hat nur mit Beleg einen Knopf', (tester) async {
      await starte(tester, (db) async {
        await zahlung(db, eingang: true);
        await beleg(
          db,
          zu: await zahlung(db, datum: DateTime.utc(2026, 4, 12), eingang: true),
        );
        await zahlung(db, datum: DateTime.utc(2026, 5, 12));
        await db.update(db.konten).write(KontenCompanion(
              anfangsstand: const Value(0),
              anfangsstandAm: Value(DateTime.utc(2026, 1, 1)),
            ));
      });
      await bearbeite(tester);
      expect(knopf(alsBeleg), findsNothing);
      expect(knopf(oeffnen), findsNothing);
      expect(baender(tester), isEmpty);
      // Gespeichert ist noch ein Eingang.
      await _tippe(tester, find.byType(CheckboxListTile));
      expect(knopf(alsBeleg), findsNothing);
      expect(find.text(erstSpeichern), findsNothing);
      await _tippe(tester, find.text('Abbrechen'));

      await bearbeite(tester, '12.04.2026');
      expect(frei(tester, oeffnen), isTrue);
      expect(baender(tester).single.$1, StatusTyp.warnung);
      expect(baender(tester).single.$2, startsWith('Zu dieser Zahlung gibt es einen Steuerbeleg'));
      await _tippe(tester, find.text('Abbrechen'));

      // Angehakt verschwindet der Knopf samt Fußhinweis.
      await bearbeite(tester, '12.05.2026');
      expect(frei(tester, alsBeleg), isTrue);
      await _tippe(tester, find.byType(CheckboxListTile));
      expect(knopf(alsBeleg), findsNothing);
      expect(find.text(erstSpeichern), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('zählt der Beleg für ein anderes Jahr, nennt das Band beide Jahre',
        (tester) async {
      await starte(tester, (db) async {
        await beleg(
          db,
          zu: await zahlung(db, datum: DateTime.utc(2026, 1, 4)),
          datum: DateTime.utc(2025, 12, 28),
        );
      });
      await bearbeite(tester, '04.01.2026');
      expect(baender(tester), [
        (
          StatusTyp.info,
          'Dazu gibt es einen Steuerbeleg vom 28.12.2025 über ${euro(85)}. Er zählt für 2025, '
              'bezahlt hast du 2026.',
        ),
      ]);
      await beendeApp(tester);
    });

    testWidgets('anlegen, öffnen, ändern und löschen: Knopf und Band folgen dem Beleg',
        (tester) async {
      final db = await starte(tester, zahlung, klein: false);
      await bearbeite(tester);
      // Ein Doppelklick öffnet nur einen Dialog.
      await tester.tap(knopf(alsBeleg));
      await tester.tap(knopf(alsBeleg), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byType(BelegDialog), findsOneWidget);

      Finder imBeleg(Finder ziel) => find.descendant(of: find.byType(BelegDialog), matching: ziel);
      await _tippe(tester, imBeleg(_auswahl('Steuerkategorie')));
      await tester.tap(find.text('Haushaltsnahe Dienstleistungen').last);
      await tester.pumpAndSettle();
      await _tippe(tester, imBeleg(find.widgetWithText(FilledButton, 'Speichern')));

      expect(find.byType(BelegDialog), findsNothing);
      expect(find.text('Zahlung bearbeiten'), findsOneWidget);
      expect(baender(tester), [(StatusTyp.positiv, 'Steuerbeleg für 2026 angelegt.')]);
      final z = (await tester.runAsync(() => (db.select(db.zahlungen)
            ..where((z) => z.zuordnung.equals('Hausreinigung')))
          .getSingle()))!;
      expect(
        [for (final b in await belege(tester, db)) (b.zahlungId, b.betrag, b.datum)],
        [(z.id, 85.0, DateTime.utc(2026, 3, 12))],
      );

      // Öffnen und den Betrag ändern: Danach steht das ruhige Band mit dem
      // neuen Betrag.
      await _tippe(tester, knopf(oeffnen));
      await tester.enterText(imBeleg(_feld('Betrag')), '80');
      await _tippe(tester, imBeleg(find.widgetWithText(FilledButton, 'Speichern')));
      expect(baender(tester), [
        (StatusTyp.info, 'Dazu gibt es einen Steuerbeleg vom 12.03.2026 über ${euro(80)}.'),
      ]);

      await _tippe(tester, knopf(oeffnen));
      await _tippe(tester, imBeleg(knopf('Löschen')));
      await _tippe(tester, find.text('Löschen').last);
      expect(await belege(tester, db), isEmpty);
      expect(find.text('Zahlung bearbeiten'), findsOneWidget);
      expect(baender(tester), isEmpty);
      expect(frei(tester, alsBeleg), isTrue);
      await beendeApp(tester);
    });

    testWidgets('verbinden: das Band sagt es, bei einem anderen Steuerjahr als Warnung',
        (tester) async {
      for (final (gezahlt, belegtag, erwartet) in [
        (
          DateTime.utc(2026, 3, 12),
          DateTime.utc(2026, 3, 14),
          (StatusTyp.positiv, 'Mit dem Steuerbeleg vom 14.03.2026 über ${euro(85)} verbunden.'),
        ),
        (
          DateTime.utc(2026, 1, 4),
          DateTime.utc(2025, 12, 28),
          (
            StatusTyp.warnung,
            'Verbunden. Der Steuerbeleg zählt für 2025, bezahlt hast du 2026 – ändere bei '
                'Bedarf sein Datum.',
          ),
        ),
      ]) {
        final db = await starte(tester, (db) async {
          await zahlung(db, datum: gezahlt);
          await beleg(db, datum: belegtag);
        }, klein: false);
        await bearbeite(tester, datumText(gezahlt));
        await _tippe(tester, knopf(alsBeleg));
        await _tippe(tester, find.text('Diesen Beleg verbinden'));
        expect(find.byType(BelegDialog), findsNothing);
        expect(baender(tester), [erwartet]);
        expect(frei(tester, oeffnen), isTrue);
        final b = (await belege(tester, db)).single;
        expect((b.zahlungId == null, b.datum, b.steuerjahr), (false, belegtag, null));
        await beendeApp(tester);
      }
    });

    testWidgets('laden die Belege, ist der Knopf gesperrt; sind sie nicht lesbar, bleibt er frei',
        (tester) async {
      for (final (wert, knopfFrei) in <(AsyncValue<Belegquellen>, bool)>[
        (const AsyncLoading(), false),
        (AsyncError(StateError('kaputt'), StackTrace.empty), true),
      ]) {
        final db = await starte(
          tester,
          (db) async => beleg(db, zu: await zahlung(db)),
          ueberschreiben: [belegquellenProvider.overrideWithValue(wert)],
        );
        expect(find.widgetWithText(StatusChip, 'Steuerbeleg'), findsNothing);
        await bearbeite(tester);
        expect(frei(tester, alsBeleg), knopfFrei);
        expect(find.text(laedt), knopfFrei ? findsNothing : findsOneWidget);
        expect(baender(tester), isEmpty);
        // Der Grund, der bleibt, geht vor.
        await schreibe(tester, 'Notiz', 'März');
        expect(find.text(erstSpeichern), findsOneWidget);
        expect(find.text(laedt), findsNothing);
        await schreibe(tester, 'Notiz', '');

        // Ohne lesbare Belege fragt das Löschen wie ohne Beleg.
        await _tippe(tester, knopf('Löschen'));
        expect(find.text('Zahlung löschen?'), findsOneWidget);
        expect(find.byType(CheckboxListTile), findsNothing);
        expect(find.text(bleibt), findsNothing);
        await _tippe(tester, find.text('Abbrechen').last);
        await _tippe(tester, find.text('Abbrechen'));
        await _vertragLoeschenFragen(tester);
        expect(find.textContaining('Steuerbeleg'), findsNothing);
        await _tippe(tester, find.text('Abbrechen').last);
        await _tippe(tester, find.text('Abbrechen'));

        // Das Löschen lässt den Beleg stehen und löst ihn trotzdem.
        await bearbeite(tester);
        await _tippe(tester, knopf('Löschen'));
        await _tippe(tester, find.text('Löschen').last);
        expect(find.byType(Dialog), findsNothing);
        final b = (await belege(tester, db)).single;
        expect((b.betrag, b.zahlungId, b.herkunft), (85.0, null, null));
        await beendeApp(tester);
      }
    });

    testWidgets('solange gespeichert wird, ist der Knopf gesperrt', (tester) async {
      final weiter = Completer<void>();
      await starte(tester, zahlung, ueberschreiben: [
        zahlungenRepositoryProvider
            .overrideWith((ref) => _LangsameZahlungen(ref.watch(datenbankProvider), weiter)),
      ]);
      await bearbeite(tester);
      await tester.tap(find.text('Speichern'));
      await tester.pump();
      expect(frei(tester, alsBeleg), isFalse);
      weiter.complete();
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      await beendeApp(tester);
    });

    for (final (loeschen, fehlt) in [
      (false, false),
      (true, false),
      (false, true),
      (true, true),
    ]) {
      testWidgets(
          'eine beim ${loeschen ? 'Löschen' : 'Speichern'} geöffnete Auswahl hält '
          '„Zahlung bearbeiten“ nicht offen'
          '${fehlt ? ', auch wenn es die Zahlung nicht mehr gibt' : ''}', (tester) async {
        final weiter = Completer<void>();
        late _LangsameZahlungen repository;
        await starte(tester, zahlung, ueberschreiben: [
          zahlungenRepositoryProvider.overrideWith(
            (ref) => repository = _LangsameZahlungen(ref.watch(datenbankProvider), weiter),
          ),
        ]);
        await bearbeite(tester);
        if (loeschen) {
          await _tippe(tester, knopf('Löschen'));
          await _tippe(tester, find.text('Löschen').last);
        } else {
          await _tippe(tester, find.text('Speichern'));
        }
        await _tippe(tester, find.widgetWithText(InputDecorator, 'Vertrag'));
        expect(ModalRoute.of(tester.element(find.byType(Dialog)))!.isCurrent, isFalse);

        fehlt ? weiter.completeError(const ZahlungFehlt(1)) : weiter.complete();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(Dialog), findsNothing);
        // Die Vertragsansicht dahinter steht noch da.
        expect(find.text('12.03.2026'), findsOneWidget);
        expect(
          find.text('Die Zahlung gibt es nicht mehr.'),
          fehlt ? findsOneWidget : findsNothing,
        );
        expect(repository.aufrufe, 1);
        await beendeApp(tester);
      });
    }

    testWidgets('Löschen lässt den Beleg stehen oder nimmt ihn mit dem Haken mit',
        (tester) async {
      for (final mit in [false, true]) {
        final db = await starte(tester, (db) async {
          await beleg(db, zu: await zahlung(db));
          await beleg(db, datum: DateTime.utc(2026, 5, 1));
        });
        await bearbeite(tester);
        await _tippe(tester, knopf('Löschen'));
        expect(
          find.text('Die Zahlung vom 12.03.2026 über ${euro(85)} auf „Hausreinigung“ wird '
              'gelöscht. $importsatzLoeschen'),
          findsOneWidget,
        );
        final kaestchen = find.widgetWithText(CheckboxListTile, 'Steuerbeleg $satz mit löschen');
        final band = find.descendant(of: find.byType(AlertDialog), matching: find.text(bleibt));
        expect(tester.widget<CheckboxListTile>(kaestchen).value, isFalse);
        expect(band, findsOneWidget);
        if (mit) {
          await _tippe(tester, kaestchen);
          expect(band, findsNothing);
        }
        await _tippe(tester, find.text('Löschen').last);

        expect(find.byType(Dialog), findsNothing);
        final uebrig = await belege(tester, db);
        expect(
          [for (final b in uebrig) (b.datum, b.zahlungId, b.herkunft)],
          [
            if (!mit) (DateTime.utc(2026, 3, 12), null, null),
            (DateTime.utc(2026, 5, 1), null, null),
          ],
        );
        expect(find.text('Für diesen Vertrag ist noch keine Zahlung erfasst.'), findsOneWidget);
        await beendeApp(tester);
      }
    });

    testWidgets('die Rückfrage nennt nur den Beleg der gewählten Zahlung', (tester) async {
      await starte(tester, (db) async {
        await beleg(db, zu: await zahlung(db));
        final april = DateTime.utc(2026, 4, 12);
        await beleg(db, zu: await zahlung(db, datum: april, betrag: 60), datum: april, betrag: 60);
        await zahlung(db, datum: DateTime.utc(2026, 5, 12), betrag: 70);
      });
      for (final (tag, belegtext) in [
        ('12.03.2026', satz),
        ('12.04.2026', 'vom 12.04.2026 über ${euro(60)}'),
        ('12.05.2026', null),
      ]) {
        await bearbeite(tester, tag);
        await _tippe(tester, knopf('Löschen'));
        expect(find.text('Zahlung löschen?'), findsOneWidget);
        expect(
          [
            for (final t in tester.widgetList<Text>(find.descendant(
              of: find.byType(CheckboxListTile),
              matching: find.textContaining('Steuerbeleg'),
            )))
              t.data,
          ],
          [if (belegtext != null) 'Steuerbeleg $belegtext mit löschen'],
          reason: tag,
        );
        expect(find.text(bleibt), belegtext == null ? findsNothing : findsOneWidget, reason: tag);
        await _tippe(tester, find.text('Abbrechen').last);
        await _tippe(tester, find.text('Abbrechen'));
      }
      await beendeApp(tester);
    });

    testWidgets('in der Rückfrage steht das Band zum Beleg nach dem zum abgeschlossenen Jahr',
        (tester) async {
      await starte(
        tester,
        (db) async => beleg(db, zu: await zahlung(db)),
        ueberschreiben: [
          festgehaltenProvider.overrideWithValue((jahre: const [2026], staende: const [])),
        ],
      );
      await bearbeite(tester);
      await _tippe(tester, knopf('Löschen'));
      final texte = tester
          .widgetList<Hinweisband>(find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(Hinweisband),
          ))
          .toList();
      expect([for (final b in texte) b.typ], [StatusTyp.warnung, StatusTyp.info]);
      expect(texte.first.text, startsWith('Das Jahr 2026 ist schon abgeschlossen'));
      expect(texte.last.text, bleibt);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('„Vertrag löschen?“ nennt, wie viele Steuerbelege bleiben', (tester) async {
      const anfang = '„Hausreinigung“ und alle dazu erfassten Zahlungen werden gelöscht. ';
      const ende = 'Das lässt sich nicht rückgängig machen.';
      for (final (anzahl, belegsatz) in [
        (0, ''),
        (1, '1 Steuerbeleg dazu bleibt und zählt weiter. '),
        (3, '3 Steuerbelege dazu bleiben und zählen weiter. '),
      ]) {
        final db = await starte(tester, (db) async {
          for (var i = 0; i < 3; i++) {
            final z = await zahlung(db, datum: DateTime.utc(2026, 3 + i, 12));
            if (i < anzahl) await beleg(db, zu: z);
          }
          // Weder ein Beleg von Hand noch einer zu einem anderen Vertrag zählt.
          await beleg(db);
          final strom = await (db.select(db.zahlungen)
                ..where((z) => z.zuordnung.equals('Strom')))
              .getSingle();
          await beleg(db, zu: strom.id);
        });
        await _vertragLoeschenFragen(tester);
        expect(find.text('$anfang$belegsatz$ende'), findsOneWidget);
        await _tippe(tester, find.text('Löschen').last);
        final uebrig = await belege(tester, db);
        expect(uebrig, hasLength(anzahl + 2));
        expect(uebrig.where((b) => b.zahlungId != null), hasLength(1));
        await beendeApp(tester);
      }
    });

    testWidgets('nach dem Umbenennen zählen genau die Belege dieses Vertrags', (tester) async {
      late final List<int> eigene;
      late final int fremd;
      final db = await starte(tester, (db) async {
        final z = await zahlung(db);
        // Zwei Belege zur selben Zahlung zählen einzeln.
        eigene = [await beleg(db, zu: z), await beleg(db, zu: z, betrag: 60)];
        await db.into(db.vertraege).insert(VertraegeCompanion.insert(
              name: 'Hausreinigung Büro',
              kategorie: 'Wohnen',
              betrag: 40,
              intervall: 'monatlich',
            ));
        final buero = await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
              datum: DateTime.utc(2026, 4, 12),
              zahlungsart: zahlungsartVertrag,
              zuordnung: 'Hausreinigung Büro',
              betrag: 40,
            ));
        fremd = await beleg(db, zu: buero, betrag: 40);
      });
      await _tippe(tester, find.text('Bearbeiten'));
      await schreibe(tester, 'Vertrag', 'Hausreinigung neu');
      await _tippe(tester, find.text('Speichern'));
      await _vertragLoeschenFragen(tester);
      expect(
        find.text('„Hausreinigung neu“ und alle dazu erfassten Zahlungen werden gelöscht. '
            '2 Steuerbelege dazu bleiben und zählen weiter. '
            'Das lässt sich nicht rückgängig machen.'),
        findsOneWidget,
      );
      await _tippe(tester, find.text('Löschen').last);
      expect(
        {for (final b in await belege(tester, db)) b.id: b.zahlungId == null},
        {for (final id in eigene) id: true, fremd: false},
      );
      await beendeApp(tester);
    });

    testWidgets('Stichwörter, Kontostand und Belege stehen in dieser Reihenfolge',
        (tester) async {
      final db = await starte(tester, (db) async {
        await db.update(db.konten).write(KontenCompanion(
              name: const Value('Giro Alltag'),
              anfangsstand: const Value(0),
              anfangsstandAm: Value(DateTime.utc(2026, 1, 1)),
            ));
        for (final (position, wort) in [(1, 'Reinigung'), (2, 'Fensterputzer')]) {
          await db.into(db.stichworte).insert(StichworteCompanion.insert(
                position: position,
                stichwort: wort,
                kategorie: 'Wohnen',
                ziel: const Value('Zahlungen'),
                zahlungsart: const Value(zahlungsartVertrag),
                zuordnung: const Value('Hausreinigung'),
              ));
        }
        for (var i = 0; i < 2; i++) {
          await beleg(db, zu: await zahlung(db, datum: DateTime.utc(2026, 3 + i, 12)));
        }
      });
      await tester.tap(find.text('Bearbeiten'));
      await tester.pumpAndSettle();
      // Ein Beleg, der bei offenem Dialog dazukommt, zählt mit.
      final mai = (await tester.runAsync(() => zahlung(db, datum: DateTime.utc(2026, 5, 12))))!;
      await tester.pumpAndSettle();
      await tester.runAsync(() => beleg(db, zu: mai));
      await tester.pumpAndSettle();
      await _tippe(tester, find.text('Löschen'));
      expect(
        find.text('„Hausreinigung“ und alle dazu erfassten Zahlungen werden gelöscht. '
            '2 Stichwörter verlieren ihre Zuordnung; der Kontoimport schlägt dann selbst vor. '
            'Seine 3 Zahlungen verschwinden auch aus dem Kontostand von „Giro Alltag“. '
            '3 Steuerbelege dazu bleiben und zählen weiter. '
            'Das lässt sich nicht rückgängig machen.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('die Zahlungsliste zeigt den Chip „Steuerbeleg“ vor der Notiz', (tester) async {
      await starte(tester, (db) async {
        await zahlung(db, datum: DateTime.utc(2026, 1, 12), notiz: 'Januar');
        await beleg(db, zu: await zahlung(db, datum: DateTime.utc(2026, 2, 12)));
        await beleg(db, zu: await zahlung(db, notiz: 'März, zwei Termine'));
        final april = await zahlung(db, datum: DateTime.utc(2026, 4, 12), eingang: true);
        await beleg(db, zu: april);
        await zahlung(db, datum: DateTime.utc(2026, 5, 12), eingang: true);
      });
      final chip = find.widgetWithText(StatusChip, 'Steuerbeleg');
      expect(chip, findsNWidgets(2));
      expect(tester.widget<StatusChip>(chip.first).typ, StatusTyp.info);
      final tabelle = tester.widget<Datentabelle>(
        find.ancestor(of: chip.first, matching: find.byType(Datentabelle)),
      );
      expect([for (final s in tabelle.spalten) s.titel], ['Datum', 'Betrag', 'Notiz']);
      expect(tabelle.zeilenhoehe, 44);

      // Chip und Notiz stehen in der Zeile vom 12.03., der Chip davor.
      final notiz = tester.getRect(find.text('März, zwei Termine'));
      final maerz = tester.getRect(chip.first);
      expect(maerz.center.dy, closeTo(tester.getCenter(find.text('12.03.2026')).dy, 0.5));
      expect(notiz.center.dy, closeTo(maerz.center.dy, 0.5));
      expect(notiz.left - maerz.right, closeTo(Mass.abstand8, 0.5));
      expect(tester.getCenter(chip.last).dy,
          closeTo(tester.getCenter(find.text('12.02.2026')).dy, 0.5));

      Finder tooltip(String text) =>
          find.byWidgetPredicate((w) => w is Tooltip && w.message == text);
      expect(tooltip('Dazu gibt es einen Steuerbeleg $satz.'), findsNWidgets(2));
      // Ein Eingang zeigt nur seinen Chip; den Beleg nennt der Tooltip.
      const eingang =
          'Zählt auf dem Konto als Eingang. Restschuld und Ausgaben rechnen wie bisher.';
      expect(find.widgetWithText(StatusChip, 'Eingang'), findsNWidgets(2));
      expect(tester.widget<Tooltip>(tooltip(eingang)).constraints, isNull);
      final beides = tooltip('$eingang Dazu gibt es einen Steuerbeleg $satz.');
      expect(tester.widget<Tooltip>(beides).constraints?.maxWidth, 420);

      // Ein Klick auf den Chip öffnet die Zahlung wie die Zeile.
      await _tippe(tester, chip.first);
      expect(find.text('Zahlung bearbeiten'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('in der Mindestbreite der Tabelle bleibt der Chip ganz, die Notiz kürzt',
        (tester) async {
      await starte(tester, (db) async {
        await db.into(db.konten).insert(KontenCompanion.insert(
              name: 'Tagesgeld',
              art: kontoartTagesgeld,
              position: const Value(2),
            ));
        await beleg(db, zu: await zahlung(db, notiz: 'März, zwei Termine mit Fenstern'));
      });
      final chip = find.widgetWithText(StatusChip, 'Steuerbeleg');
      final voll = tester.getSize(chip).width;
      expect(_ganz(tester, 'Steuerbeleg'), isTrue);

      tester.view.physicalSize = const Size(700, 700);
      await tester.pumpAndSettle();
      expect(tester.getSize(chip).width, voll);
      expect(_ganz(tester, 'März, zwei Termine mit Fenstern'), isFalse);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });
  });
}
