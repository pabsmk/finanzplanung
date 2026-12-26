// „Beleg erfassen“ aus einer Buchung oder Vertragszahlung, „Steuerbeleg öffnen“
// und die Sätze zu verbundenen Belegen. Die Dialoge liegen hier über einem
// kleinen Dialog, der für die Buchung oder Zahlung steht.
import 'dart:async';

import 'package:drift/drift.dart' hide Column, isNotNull, isNull;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/belegverweise.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/konten_repository.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/steuer_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart' show zahlungsartVertrag;
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/steuer/beleg_aus_zahlung.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/steuer/steuer_dialoge.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'steuerumgebung.dart';
import 'test_app.dart' show beendeApp, starteApp;

/// Beträge tragen ein geschütztes Leerzeichen; hier steht ein gewöhnliches.
String glatt(String? text) => (text ?? '').replaceAll('\u00a0', ' ');

Finder satz(String text) => find.byWidgetPredicate((w) => w is Text && glatt(w.data) == text);

const handwerker = 'Handwerkerleistungen (Arbeitskosten)';
const haushaltsnah = 'Haushaltsnahe Dienstleistungen';
const kirche = 'Kirchensteuer (zusätzlich gezahlt)';
const kranken = 'Private Kranken-/Pflegevers. (Basis)';

const hinweis35a = 'Trage nur Arbeits-, Maschinen- und Fahrtkosten ein, nicht das Material. Bar '
    'bezahlte Rechnungen zählen nicht. Hebe Rechnung und Kontoauszug auf.';
const hinweisJahreswechsel = 'Es zählt der Tag der Zahlung. Regelmäßige Zahlungen, die kurz vor '
    'oder nach dem Jahreswechsel fällig und bezahlt sind, können zum anderen Jahr gehören.';
const hinweisKirche = 'Vorauszahlungen gehören in die Karte „Vorauszahlungen ans Finanzamt“. '
    'Stehen sie dort, erfasse sie hier nicht noch einmal – sonst zählen sie doppelt.';
const hinweisKranken = 'Steht der Beitrag schon auf der Lohnsteuerbescheinigung, erfasse ihn hier '
    'nicht noch einmal – sonst zählt er doppelt.';
const nichtPruefbar = 'Ob es schon einen ähnlichen Beleg gibt, ließ sich nicht prüfen.';
const verbinden = 'Diesen Beleg verbinden';
const herkunftBuchung =
    'Übernommen aus der Buchung „Malerarbeiten Flur“ vom 12.03.2027 über 480,00 €.';

/// Hält das Anlegen und Verbinden an, bis [frei] fertig ist, und zählt mit.
class LangsamesRepository extends SteuerRepository {
  LangsamesRepository(super.db);

  final frei = Completer<void>();
  int angelegt = 0;
  int verbunden = 0;

  @override
  Future<int> belegAusQuelleAnlegen(
    SteuerbelegeCompanion beleg, {
    int? buchungId,
    int? zahlungId,
  }) async {
    angelegt++;
    await frei.future;
    return super.belegAusQuelleAnlegen(beleg, buchungId: buchungId, zahlungId: zahlungId);
  }

  @override
  Future<void> belegVerbinden(int belegId, {int? buchungId, int? zahlungId}) async {
    verbunden++;
    await frei.future;
    await super.belegVerbinden(belegId, buchungId: buchungId, zahlungId: zahlungId);
  }
}

/// Scheitert beim Anlegen und Verbinden mit [fehler].
class ScheiterndesRepository extends SteuerRepository {
  ScheiterndesRepository(super.db, this.fehler);

  Object fehler;

  @override
  Future<int> belegAusQuelleAnlegen(
    SteuerbelegeCompanion beleg, {
    int? buchungId,
    int? zahlungId,
  }) async =>
      throw fehler;

  @override
  Future<void> belegVerbinden(int belegId, {int? buchungId, int? zahlungId}) async =>
      throw fehler;
}

/// Wählt im Beleg-Dialog die Steuerkategorie [name].
Future<void> waehleKategorie(WidgetTester tester, String name) async {
  final auswahl = find.widgetWithText(DropdownButtonFormField<String>, 'Steuerkategorie');
  await tester.ensureVisible(auswahl);
  await tester.pumpAndSettle();
  await tester.tap(auswahl);
  await tester.pumpAndSettle();
  // Im kleinen Fenster ist die Liste länger als das Bild.
  if (find.text(name).evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      find.text(name),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(find.text(name).last);
    await tester.pumpAndSettle();
  }
  await tester.tap(find.text(name).last);
  await tester.pumpAndSettle();
}

/// Hört wie die App hinter dem Dialog auf Personen, Einstellungen, Konten und
/// Belege.
class Zuhoerer extends ConsumerWidget {
  const Zuhoerer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref
      ..watch(personenProvider)
      ..watch(einstellungenProvider)
      ..watch(kontenProvider)
      ..watch(belegquellenProvider);
    return const Text('Modul');
  }
}

/// Ein Dialog, der für die Buchung oder Zahlung steht, und darüber der Dialog
/// des Belegs.
class Quellansicht {
  Quellansicht(this.tester) : u = Steuerumgebung();

  final WidgetTester tester;
  final Steuerumgebung u;
  Object? ergebnis;
  bool geschlossen = false;

  AppDatenbank get db => u.db;

  Future<T> lies<T>(Future<T> Function() abfrage) async => (await tester.runAsync(abfrage)) as T;

  Future<void> starte({
    Future<void> Function()? daten,
    List<Override> Function()? dazu,
    Size fenster = const Size(1100, 1200),
    bool hoertZu = true,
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
    await lies(() async {
      await u.vorbereiten();
      await u.namen();
      await u.einstellungForm(Steuerform.unverheiratet);
      await db.setzeEinstellung(Einstellung.steuerjahr, '2026');
      await daten?.call();
    });
    u.starte(stichtag: tag(2027, 4, 20), dazu: dazu?.call() ?? const []);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: u.container,
      child: MaterialApp(
        theme: appThema(),
        home: Scaffold(body: hoertZu ? const Zuhoerer() : const Text('Modul')),
      ),
    ));
    unawaited(showDialog<void>(
      context: tester.element(find.text('Modul')),
      builder: (_) => const AlertDialog(content: Text('Quelle')),
    ));
    await tester.pumpAndSettle();
  }

  /// Öffnet [dialog] über der Quelle, ohne auf das Laden zu warten.
  Future<void> zeige(Widget dialog) async {
    geschlossen = false;
    ergebnis = null;
    unawaited(showDialog<Object?>(
      context: tester.element(find.text('Quelle')),
      builder: (_) => dialog,
    ).then((wert) {
      ergebnis = wert;
      geschlossen = true;
    }));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> oeffne(Widget dialog) async {
    await zeige(dialog);
    await tester.pumpAndSettle();
  }

  Future<BuchungZeile> buchung({
    DateTime? datum,
    double betrag = 480,
    String text = 'Malerarbeiten Flur',
    int? konto,
  }) async {
    final id = await db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: datum ?? tag(2027, 3, 12),
          beschreibung: text,
          kategorie: 'Wohnen',
          typ: buchungstypAusgabe,
          betrag: betrag,
          kontoId: Value(konto),
        ));
    return (db.select(db.buchungen)..where((b) => b.id.equals(id))).getSingle();
  }

  Future<ZahlungZeile> zahlung({
    DateTime? datum,
    double betrag = 85,
    String vertrag = 'Hausreinigung',
    String notiz = '',
    int? konto,
  }) async {
    final id = await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
          datum: datum ?? tag(2027, 3, 12),
          zahlungsart: zahlungsartVertrag,
          zuordnung: vertrag,
          betrag: betrag,
          notiz: Value(notiz),
          kontoId: Value(konto),
        ));
    return (db.select(db.zahlungen)..where((b) => b.id.equals(id))).getSingle();
  }

  Future<int> beleg({
    DateTime? datum,
    double betrag = 480,
    String text = 'Maler',
    String kategorie = handwerker,
    int? steuerjahr,
    String? herkunft,
    int? buchung,
    int? zahlung,
  }) =>
      db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
            datum: datum ?? tag(2027, 3, 14),
            beschreibung: text,
            steuerkategorie: kategorie,
            betrag: betrag,
            steuerjahr: Value(steuerjahr),
            herkunft: Value(herkunft),
            buchungId: Value(buchung),
            zahlungId: Value(zahlung),
          ));

  Future<List<SteuerbelegZeile>> belege() => lies(() => db.select(db.steuerbelege).get());

  // ---- Bedienen ----

  Finder feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

  Future<void> tippe(Finder ziel) async {
    await tester.ensureVisible(ziel);
    await tester.pumpAndSettle();
    await tester.tap(ziel);
    await tester.pumpAndSettle();
  }

  Future<void> speichern() => tippe(find.widgetWithText(FilledButton, 'Speichern'));

  Future<void> trageEin(String bezeichnung, String text) async {
    await tester.ensureVisible(feld(bezeichnung));
    await tester.enterText(feld(bezeichnung), text);
    await tester.pumpAndSettle();
  }

  Future<void> kategorie(String name) => waehleKategorie(tester, name);

  Future<void> escape() async {
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  }

  // ---- Nachsehen ----

  String inhalt(String bezeichnung) =>
      tester.widget<TextFormField>(feld(bezeichnung)).controller!.text;

  Belegperson? get person => tester
      .state<FormFieldState<Belegperson>>(find.byType(DropdownButtonFormField<Belegperson>))
      .value;

  List<Belegperson?> get personen => [
        for (final i in tester
            .widget<DropdownButton<Belegperson>>(find.byType(DropdownButton<Belegperson>))
            .items!)
          i.value,
      ];

  List<(StatusTyp, String)> get baender => [
        for (final b in tester.widgetList<Hinweisband>(find.byType(Hinweisband)))
          (b.typ, glatt(b.text)),
      ];

  bool get quelleOffen => find.text('Quelle').evaluate().isNotEmpty;
  bool get formularOffen => find.byType(BelegDialog).evaluate().isNotEmpty;
  bool get laedt => find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
}

/// Kein Text im Beleg-Dialog ist gekürzt.
void nichtsAbgeschnitten(WidgetTester tester) {
  expect(tester.takeException(), isNull);
  for (final e in find.byType(RichText, skipOffstage: false).evaluate()) {
    if (e.findAncestorWidgetOfExactType<BelegDialog>() == null) continue;
    final absatz = e.renderObject! as RenderParagraph;
    expect(absatz.didExceedMaxLines, isFalse, reason: absatz.text.toPlainText());
  }
}

StatusTyp get info => StatusTyp.info;
StatusTyp get warnung => StatusTyp.warnung;

void main() {
  group('Vorlage', () {
    Belegquelle buchung({double betrag = 480, String text = 'Malerarbeiten Flur'}) =>
        Buchungsquelle(BuchungZeile(
          id: 7,
          datum: tag(2027, 3, 12),
          beschreibung: text,
          kategorie: 'Wohnen',
          typ: buchungstypAusgabe,
          betrag: betrag,
        ));
    Belegquelle zahlung({String notiz = ''}) => Zahlungsquelle(ZahlungZeile(
          id: 8,
          datum: tag(2027, 3, 12),
          zahlungsart: zahlungsartVertrag,
          zuordnung: 'Hausreinigung',
          betrag: 85,
          notiz: notiz,
          gezahltVon: gezahltVonPerson1,
        ));
    Belegvorlage aus(Belegquelle q, {String? inhaber, bool ohnePerson2 = false}) =>
        belegvorlage(quelle: q, inhaber: inhaber, ohnePerson2: ohnePerson2);

    test('übernimmt Datum, Text, Betrag und Herkunft', () {
      final b = aus(buchung());
      expect((b.datum, b.beschreibung, b.betrag), (tag(2027, 3, 12), 'Malerarbeiten Flur', 480));
      expect(glatt(b.quellsatz), herkunftBuchung);
      final z = aus(zahlung());
      expect((z.beschreibung, z.betrag), ('Hausreinigung', 85));
      expect(
        glatt(z.quellsatz),
        'Übernommen aus der Zahlung für „Hausreinigung“ vom 12.03.2027 über 85,00 €.',
      );
      final mitNotiz = aus(zahlung(notiz: ' März '));
      expect(mitNotiz.beschreibung, 'Hausreinigung – März');
      expect(mitNotiz.quellsatz, z.quellsatz);
    });

    test('rundet auf den Cent und lässt einen Betrag bis 0 weg', () {
      expect(aus(buchung(betrag: 12.346)).betrag, 12.35);
      for (final betrag in [0.0, 0.004, -5.0, double.infinity]) {
        expect(aus(buchung(betrag: betrag)).betrag, isNull, reason: '$betrag');
      }
    });

    test('die Person ist der Inhaber des Kontos, wenn das Jahr sie kennt', () {
      expect(aus(buchung(), inhaber: gezahltVonPerson1).person, p1);
      expect(aus(buchung(), inhaber: gezahltVonPerson2).person, p2);
      expect(aus(buchung(), inhaber: gezahltVonPerson2, ohnePerson2: true).person, gemeinsam);
      expect(aus(buchung(), inhaber: gezahltVonPerson1, ohnePerson2: true).person, p1);
      expect(aus(buchung(), inhaber: 'Oma').person, gemeinsam);
      // „gezahlt von“ an der Zahlung zählt nicht.
      expect(aus(zahlung()).person, gemeinsam);
    });
  });

  group('Sätze', () {
    Steuerbeleg beleg(DateTime datum, {int? jahr}) => Steuerbeleg(
          id: 1,
          datum: datum,
          beschreibung: 'Maler',
          kategorie: handwerker,
          person: gemeinsam,
          betrag: 480,
          gewaehltesSteuerjahr: jahr,
        );

    test('nennen den Beleg und ein abweichendes Jahr', () {
      expect(glatt(belegSatz(beleg(tag(2027, 3, 12)))), 'vom 12.03.2027 über 480,00 €');
      expect(belegjahrSatz(beleg(tag(2027, 1, 4)), tag(2027, 12, 31)), isNull);
      expect(
        belegjahrSatz(beleg(tag(2026, 12, 28)), tag(2027, 1, 4)),
        'Er zählt für 2026, bezahlt hast du 2027.',
      );
      expect(belegjahrSatz(beleg(tag(2026, 12, 28), jahr: 2027), tag(2027, 1, 4)), isNull);
    });

    test('zählen, was bleibt', () {
      expect(belegBleibtText(0), '');
      expect(belegBleibtText(1), '1 Steuerbeleg dazu bleibt und zählt weiter.');
      expect(belegBleibtText(3), '3 Steuerbelege dazu bleiben und zählen weiter.');
      expect(belegBleibtText(1204), '1.204 Steuerbelege dazu bleiben und zählen weiter.');
    });

    test('sagen, was nicht mehr verbunden ist', () {
      expect(belegGeloestText(0, zahlung: true), '');
      expect(
        belegGeloestText(1, zahlung: true),
        'Der Steuerbeleg zu dieser Zahlung bleibt und zählt weiter, ist aber nicht mehr mit ihr '
        'verbunden.',
      );
      expect(
        belegGeloestText(1, zahlung: false),
        'Der Steuerbeleg zu dieser Buchung bleibt und zählt weiter, ist aber nicht mehr mit ihr '
        'verbunden.',
      );
      for (final zahlung in [true, false]) {
        expect(
          belegGeloestText(2, zahlung: zahlung),
          'Die 2 Steuerbelege dazu bleiben und zählen weiter, sind aber nicht mehr verbunden.',
        );
      }
    });

    testWidgets('das Kennzeichen nennt den Beleg im Tooltip', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: appThema(),
        home: Scaffold(body: Belegkennzeichen(beleg(tag(2027, 3, 12)))),
      ));
      expect(find.text('Steuerbeleg'), findsOneWidget);
      expect(
        glatt(tester.widget<Tooltip>(find.byType(Tooltip)).message),
        'Dazu gibt es einen Steuerbeleg vom 12.03.2027 über 480,00 €.',
      );
    });
  });

  group('Hinweise zur Kategorie', () {
    test('am Jahreswechsel kommt bei § 35a ein Satz dazu', () {
      for (final kategorie in [handwerker, haushaltsnah]) {
        for (final (datum, dazu) in [
          (tag(2026, 12, 21), false),
          (tag(2026, 12, 22), true),
          (tag(2026, 12, 31), true),
          (tag(2027, 1, 1), true),
          (tag(2027, 1, 10), true),
          (tag(2027, 1, 11), false),
          (null, false),
        ]) {
          expect(
            belegkategorieHinweise(kategorie, datum, festgehalten: false),
            [dazu ? '$hinweis35a $hinweisJahreswechsel' : hinweis35a],
            reason: '$kategorie $datum',
          );
          expect(belegkategorieHinweise(kategorie, datum, festgehalten: true), isEmpty);
        }
      }
    });

    test('Kirchensteuer und Krankenversicherung warnen vor doppelten Beträgen', () {
      final januar = tag(2027, 1, 4);
      for (final festgehalten in [true, false]) {
        expect(
          belegkategorieHinweise(kirche, januar, festgehalten: festgehalten),
          [hinweisKirche],
        );
        expect(
          belegkategorieHinweise(kranken, januar, festgehalten: festgehalten),
          [hinweisKranken],
        );
      }
      for (final kategorie in [null, 'Arbeitsmittel', 'gibt es nicht']) {
        expect(belegkategorieHinweise(kategorie, januar, festgehalten: false), isEmpty);
      }
    });
  });

  group('Aus einer Buchung oder Zahlung', () {
    testWidgets('ist alles bis auf die Kategorie ausgefüllt und wird angelegt', (tester) async {
      final a = Quellansicht(tester);
      late BuchungZeile b;
      await a.starte(daten: () async => b = await a.buchung());
      await a.oeffne(BelegAusZahlungDialog.buchung(b));
      expect(find.text('Beleg erfassen'), findsOneWidget);
      expect(satz(herkunftBuchung), findsOneWidget);
      expect(
        [for (final f in ['Datum', 'Beschreibung', 'Betrag', 'Erstattung', 'Notiz']) a.inhalt(f)],
        ['12.03.2027', 'Malerarbeiten Flur', '480,00', '', ''],
      );
      expect(a.person, gemeinsam);
      expect(find.text('Zählt nur ein Teil, trag nur den Teil ein.'), findsOneWidget);
      expect(find.text('Gemeinsam: bei beiden je zur Hälfte'), findsOneWidget);
      expect(a.baender, isEmpty);
      // Nur die Kategorie fehlt; dort steht der Fokus.
      expect(
        FocusManager.instance.primaryFocus!.context!
            .findAncestorWidgetOfExactType<DropdownButtonFormField<String>>(),
        isNotNull,
      );
      await a.speichern();
      expect(find.text('Pflichtfeld'), findsOneWidget);
      expect(await a.belege(), isEmpty);
      await a.kategorie(handwerker);
      await a.speichern();
      expect((a.formularOffen, a.quelleOffen), (false, true));
      final z = (await a.belege()).single;
      expect(a.ergebnis, (belegId: z.id, verbunden: false, steuerjahr: 2027));
      expect(
        (z.datum, z.beschreibung, z.betrag, z.person, z.belegVorhanden, z.steuerkategorie),
        (tag(2027, 3, 12), 'Malerarbeiten Flur', 480, 'Gemeinsam', false, handwerker),
      );
      expect((z.herkunft, z.buchungId, z.zahlungId), (belegherkunftBuchung, b.id, null));
    });

    testWidgets('eine Zahlung verbindet ihren Beleg mit sich', (tester) async {
      final a = Quellansicht(tester);
      late ZahlungZeile z;
      await a.starte(daten: () async => z = await a.zahlung(notiz: 'März'));
      await a.oeffne(BelegAusZahlungDialog.zahlung(z));
      expect(
        satz('Übernommen aus der Zahlung für „Hausreinigung“ vom 12.03.2027 über 85,00 €.'),
        findsOneWidget,
      );
      expect(a.inhalt('Beschreibung'), 'Hausreinigung – März');
      await a.kategorie(haushaltsnah);
      // Das Steuerjahr folgt dem Datum im Feld.
      await a.trageEin('Datum', '30.12.2026');
      await a.trageEin('Betrag', '40');
      await a.speichern();
      final beleg = (await a.belege()).single;
      expect(a.ergebnis, (belegId: beleg.id, verbunden: false, steuerjahr: 2026));
      expect((beleg.betrag, beleg.zahlungId, beleg.buchungId), (40, z.id, null));
    });

    testWidgets('Abbrechen und Escape führen zurück zur Quelle', (tester) async {
      final a = Quellansicht(tester);
      late BuchungZeile b;
      await a.starte(daten: () async => b = await a.buchung());
      await a.oeffne(BelegAusZahlungDialog.buchung(b));
      await a.tippe(find.text('Abbrechen'));
      expect((a.geschlossen, a.ergebnis, a.quelleOffen), (true, null, true));
      await a.oeffne(BelegAusZahlungDialog.buchung(b));
      await a.escape();
      expect((a.geschlossen, a.ergebnis, a.quelleOffen), (true, null, true));
      expect(await a.belege(), isEmpty);
    });

    /// Legt ein Konto von Petra an.
    Future<int> petrasKonto(Quellansicht a) => KontenRepository(a.db)
        .anlegen(name: 'Petras Konto', art: 'Girokonto', inhaber: gezahltVonPerson2);

    testWidgets('das Konto der Quelle bestimmt die Person', (tester) async {
      final a = Quellansicht(tester);
      late BuchungZeile petras;
      late BuchungZeile ohneKonto;
      late BuchungZeile unbekannt;
      late ZahlungZeile petrasZahlung;
      late ZahlungZeile zahlungOhneKonto;
      late ZahlungZeile zahlungUnbekannt;
      await a.starte(daten: () async {
        final konto = await petrasKonto(a);
        petras = await a.buchung(konto: konto);
        ohneKonto = await a.buchung();
        unbekannt = await a.buchung(konto: 999);
        petrasZahlung = await a.zahlung(konto: konto);
        zahlungOhneKonto = await a.zahlung();
        zahlungUnbekannt = await a.zahlung(konto: 999);
        await (a.db.update(a.db.konten)..where((k) => k.bestand.equals(true)))
            .write(const KontenCompanion(inhaber: Value(gezahltVonPerson1)));
      });
      for (final (dialog, person) in [
        (BelegAusZahlungDialog.buchung(petras), p2),
        (BelegAusZahlungDialog.buchung(ohneKonto), p1),
        (BelegAusZahlungDialog.buchung(unbekannt), gemeinsam),
        (BelegAusZahlungDialog.zahlung(petrasZahlung), p2),
        (BelegAusZahlungDialog.zahlung(zahlungOhneKonto), p1),
        (BelegAusZahlungDialog.zahlung(zahlungUnbekannt), gemeinsam),
      ]) {
        await a.oeffne(dialog);
        expect(a.person, person);
        expect(a.personen, [p1, p2, gemeinsam]);
        await a.escape();
      }
    });

    testWidgets('es gilt der Haushalt im Jahr der Quelle, nicht im gewählten', (tester) async {
      final a = Quellansicht(tester);
      late BuchungZeile heuer;
      late BuchungZeile frueher;
      await a.starte(daten: () async {
        final konto = await petrasKonto(a);
        heuer = await a.buchung(konto: konto);
        frueher = await a.buchung(datum: tag(2026, 3, 12), konto: konto);
        // Gewählt ist 2026; dort gibt es zwei Personen, 2027 nur eine.
        await a.u.haushalt(2027, Steuerform.allein.text);
      });
      await a.oeffne(BelegAusZahlungDialog.buchung(heuer));
      expect((a.person, a.personen.contains(p2)), (gemeinsam, false));
      expect(find.text('Gemeinsam: bei beiden je zur Hälfte'), findsNothing);
      // Ein Datum im anderen Jahr ändert die Auswahl nicht.
      await a.trageEin('Datum', '30.12.2026');
      expect(a.personen.contains(p2), isFalse);
      await a.escape();
      await a.oeffne(BelegAusZahlungDialog.buchung(frueher));
      expect((a.person, a.personen.contains(p2)), (p2, true));
    });

    for (final hoertZu in [true, false]) {
      final fall = hoertZu ? 'mit Zuhörer' : 'ohne Zuhörer';
      testWidgets('eine inzwischen geänderte Form des Haushalts zählt beim Öffnen, $fall',
          (tester) async {
        final a = Quellansicht(tester);
        late BuchungZeile b;
        await a.starte(
          hoertZu: hoertZu,
          daten: () async => b = await a.buchung(konto: await petrasKonto(a)),
        );
        await a.oeffne(BelegAusZahlungDialog.buchung(b));
        expect(a.person, p2);
        await a.escape();
        await a.lies(() => a.u.einstellungForm(Steuerform.allein));
        await a.oeffne(BelegAusZahlungDialog.buchung(b));
        expect((a.person, a.personen.contains(p2)), (gemeinsam, false));
        await a.escape();
        // Ebenso, was nur für das Jahr festgehalten ist.
        await a.lies(() => a.u.haushalt(2027, Steuerform.unverheiratet.text));
        await a.oeffne(BelegAusZahlungDialog.buchung(b));
        expect((a.person, a.personen.contains(p2)), (p2, true));
      });
    }
  });

  group('Laden und Fehler', () {
    testWidgets('kommen die Konten zuletzt, steht trotzdem der Inhaber da', (tester) async {
      final a = Quellansicht(tester);
      final frei = Completer<void>();
      late BuchungZeile b;
      await a.starte(
        daten: () async {
          final konto = await KontenRepository(a.db)
              .anlegen(name: 'Petras Konto', art: 'Girokonto', inhaber: gezahltVonPerson2);
          b = await a.buchung(konto: konto);
        },
        dazu: () => [
          kontenProvider.overrideWith((ref) =>
              zurueckgehalten(ref.watch(kontenRepositoryProvider).beobachteKonten(), frei.future)),
        ],
      );
      await a.zeige(BelegAusZahlungDialog.buchung(b));
      await tester.pump(const Duration(seconds: 1));
      expect((a.laedt, a.formularOffen), (true, false));
      expect(a.u.container.read(steueruebersichtFuerProvider(2027)).hasValue, isTrue);
      frei.complete();
      await tester.pumpAndSettle();
      expect((a.laedt, a.person), (false, p2));
      // Danach ersetzt ein Neuladen den Dialog nicht mehr.
      await a.trageEin('Notiz', 'angefangen');
      a.u.container.invalidate(kontenProvider);
      a.u.container.invalidate(personenProvider);
      a.u.container.invalidate(steueruebersichtFuerProvider(2027));
      await tester.pump();
      expect((a.formularOffen, a.inhalt('Notiz')), (true, 'angefangen'));
      await tester.pumpAndSettle();
      expect(a.inhalt('Notiz'), 'angefangen');
      // Auch nicht, wenn sich Konto, Haushalt und Buchung wirklich ändern.
      await a.lies(() => a.db
          .update(a.db.konten)
          .write(const KontenCompanion(inhaber: Value(gezahltVonPerson1))));
      await tester.pumpAndSettle();
      await a.lies(() => a.u.einstellungForm(Steuerform.allein));
      await tester.pumpAndSettle();
      await a.lies(() => a.db
          .update(a.db.buchungen)
          .write(const BuchungenCompanion(betrag: Value(9), beschreibung: Value('anders'))));
      await tester.pumpAndSettle();
      expect(a.person, p2);
      expect(a.personen, [p1, p2, gemeinsam]);
      expect(
        [for (final f in ['Beschreibung', 'Betrag', 'Notiz']) a.inhalt(f)],
        ['Malerarbeiten Flur', '480,00', 'angefangen'],
      );
      expect(satz(herkunftBuchung), findsOneWidget);
    });

    testWidgets('sind die Konten nicht lesbar, gehört der Beleg beiden', (tester) async {
      final a = Quellansicht(tester);
      late BuchungZeile b;
      await a.starte(
        daten: () async => b = await a.buchung(),
        dazu: () => [kontenProvider.overrideWith((ref) => Stream.error('kaputt'))],
      );
      await a.oeffne(BelegAusZahlungDialog.buchung(b));
      expect(a.person, gemeinsam);
      expect(a.baender, isEmpty);
      await a.kategorie(handwerker);
      await a.speichern();
      expect(await a.belege(), hasLength(1));
    });

    for (final (was, lade, scheitere) in [
      (
        'Verknüpfung',
        belegquellenProvider.overrideWithValue(const AsyncLoading()),
        belegquellenProvider.overrideWithValue(const AsyncError('kaputt', StackTrace.empty)),
      ),
      (
        'laufende Abrechnung',
        automatischeBelegeProvider.overrideWithValue(const AsyncLoading()),
        automatischeBelegeProvider.overrideWithValue(const AsyncError('kaputt', StackTrace.empty)),
      ),
    ]) {
      testWidgets('$was: beim Laden der Kreis, sonst ein Hinweis', (tester) async {
        final a = Quellansicht(tester);
        late BuchungZeile b;
        await a.starte(daten: () async => b = await a.buchung(), dazu: () => [lade]);
        await a.zeige(BelegAusZahlungDialog.buchung(b));
        await tester.pump(const Duration(seconds: 1));
        expect((a.laedt, a.formularOffen), (true, false));
        expect(find.text('Beleg erfassen'), findsNothing);
        await a.escape();
        expect((a.geschlossen, a.quelleOffen), (true, true));

        await tester.pumpWidget(const SizedBox());
        a.u.starte(stichtag: tag(2027, 4, 20), dazu: [scheitere]);
        await tester.pumpWidget(UncontrolledProviderScope(
          container: a.u.container,
          child: MaterialApp(theme: appThema(), home: const Scaffold(body: Text('Quelle'))),
        ));
        await a.oeffne(BelegAusZahlungDialog.buchung(b));
        expect(a.baender, [(info, nichtPruefbar)]);
        await a.kategorie(handwerker);
        await a.speichern();
        expect(await a.belege(), hasLength(1));
      });
    }

    testWidgets('lädt die Übersicht, erscheint der Dialog danach von selbst', (tester) async {
      final a = Quellansicht(tester);
      final frei = Completer<void>();
      late BuchungZeile b;
      await a.starte(
        daten: () async => b = await a.buchung(),
        dazu: () => [
          steuerRepositoryProvider
              .overrideWithValue(GehaltenesSteuerRepository(a.db, 'lohn', frei.future)),
        ],
      );
      await a.zeige(BelegAusZahlungDialog.buchung(b));
      await tester.pump(const Duration(seconds: 1));
      expect((a.laedt, a.formularOffen), (true, false));
      frei.complete();
      await tester.pumpAndSettle();
      expect((a.laedt, a.formularOffen), (false, true));
    });

    testWidgets('ist das Steuerjahr nicht lesbar, wird nichts angelegt', (tester) async {
      final a = Quellansicht(tester);
      late BuchungZeile b;
      await a.starte(
        daten: () async => b = await a.buchung(),
        dazu: () => [
          steueruebersichtFuerProvider(2027)
              .overrideWithValue(const AsyncError('Platte weg\nSELECT', StackTrace.empty)),
        ],
      );
      await a.oeffne(BelegAusZahlungDialog.buchung(b));
      expect(find.text('Beleg erfassen'), findsOneWidget);
      expect(
        find.text('Die Angaben zum Steuerjahr 2027 ließen sich nicht lesen. Der Beleg wurde '
            'nicht angelegt. (Platte weg)'),
        findsOneWidget,
      );
      expect(find.text('Speichern'), findsNothing);
      await a.tippe(find.text('Schließen'));
      expect((a.geschlossen, a.ergebnis, a.quelleOffen), (true, null, true));
      await a.oeffne(BelegAusZahlungDialog.buchung(b));
      await a.escape();
      expect((a.geschlossen, a.quelleOffen), (true, true));
    });

    testWidgets('auch wenn Einstellungen langsam nachkommen, zählt der heutige Haushalt',
        (tester) async {
      final a = Quellansicht(tester);
      late BuchungZeile b;
      late int id;
      await a.starte(
        hoertZu: false,
        daten: () async {
          b = await a.buchung();
          id = await a.beleg();
        },
        dazu: () => [
          einstellungenProvider.overrideWith((ref) => a.u.einstellungen().asyncMap((werte) async {
                await Future<void>.delayed(const Duration(milliseconds: 500));
                return werte;
              })),
        ],
      );
      final dialoge = [BelegAusZahlungDialog.buchung(b), VerbundenerBelegDialog(belegId: id)];
      for (final dialog in dialoge) {
        await a.lies(() => a.u.einstellungForm(Steuerform.unverheiratet));
        await a.oeffne(dialog);
        expect(a.personen, [p1, p2, gemeinsam]);
        await a.escape();
        await a.lies(() => a.u.einstellungForm(Steuerform.allein));
        await a.zeige(dialog);
        expect((a.laedt, a.formularOffen), (true, false));
        await tester.pumpAndSettle();
        expect(a.personen, [p1, gemeinsam]);
        await a.escape();
      }
    });
  });

  group('Ähnlicher Beleg', () {
    const maler = 'Es gibt schon einen Beleg vom 14.03.2027 über 480,00 €: „Maler“. Prüfe, ob es '
        'derselbe ist.';

    testWidgets('lässt sich verbinden, statt einen zweiten anzulegen', (tester) async {
      final a = Quellansicht(tester);
      late BuchungZeile b;
      late int maler_;
      await a.starte(daten: () async {
        b = await a.buchung();
        maler_ = await a.beleg();
      });
      await a.oeffne(BelegAusZahlungDialog.buchung(b));
      expect(a.baender, [(warnung, maler)]);
      await a.trageEin('Beschreibung', 'verworfen');
      await a.tippe(find.text(verbinden));
      expect((a.formularOffen, a.quelleOffen), (false, true));
      expect(a.ergebnis, (belegId: maler_, verbunden: true, steuerjahr: 2027));
      final z = (await a.belege()).single;
      expect((z.beschreibung, z.buchungId, z.herkunft), ('Maler', b.id, belegherkunftBuchung));
    });

    testWidgets('sperrt das Speichern nicht', (tester) async {
      final a = Quellansicht(tester);
      late BuchungZeile b;
      await a.starte(daten: () async {
        b = await a.buchung();
        await a.beleg();
      });
      await a.oeffne(BelegAusZahlungDialog.buchung(b));
      await a.kategorie(handwerker);
      await a.speichern();
      expect((a.ergebnis! as Belegergebnis).verbunden, isFalse);
      expect(await a.belege(), hasLength(2));
    });

    testWidgets('nennt beide Jahre und die Zahl der weiteren', (tester) async {
      final a = Quellansicht(tester);
      late BuchungZeile b;
      late int erster;
      await a.starte(daten: () async {
        b = await a.buchung(datum: tag(2027, 1, 4));
        erster = await a.beleg(datum: tag(2026, 12, 28));
      });
      const anfang = 'Es gibt schon einen Beleg vom 28.12.2026 über 480,00 €: „Maler“. Prüfe, ob '
          'es derselbe ist. Er zählt für 2026, bezahlt hast du 2027.';
      await a.oeffne(BelegAusZahlungDialog.buchung(b));
      expect(a.baender, [(warnung, anfang)]);
      // Das Band folgt dem heutigen Stand, auch bei offenem Dialog.
      await a.lies(() => a.beleg(datum: tag(2027, 1, 20)));
      await tester.pumpAndSettle();
      expect(a.baender, [(warnung, '$anfang Es gibt noch 1 ähnlichen Beleg.')]);
      for (final tagImJanuar in [21, 22]) {
        await a.lies(() => a.beleg(datum: tag(2027, 1, tagImJanuar)));
        await tester.pumpAndSettle();
      }
      expect(a.baender, [(warnung, '$anfang Es gibt noch 3 ähnliche Belege.')]);
      await a.tippe(find.text(verbinden));
      expect(a.ergebnis, (belegId: erster, verbunden: true, steuerjahr: 2026));
      final z = (await a.belege()).first;
      expect((z.datum, z.steuerjahr), (tag(2026, 12, 28), null));
    });

    testWidgets('zählt auch zum Betrag im Feld, aber nur zum Datum der Quelle', (tester) async {
      final a = Quellansicht(tester);
      late BuchungZeile b;
      await a.starte(daten: () async {
        b = await a.buchung();
        await a.beleg(betrag: 200);
        final andere = await a.buchung(text: 'andere');
        await a.beleg(betrag: 480, buchung: andere.id, herkunft: belegherkunftBuchung);
      });
      await a.oeffne(BelegAusZahlungDialog.buchung(b));
      expect(a.baender, isEmpty);
      await a.trageEin('Betrag', '200');
      expect(a.baender.single.$2, contains('über 200,00 €: „Maler“'));
      await a.trageEin('Datum', '12.08.2027');
      expect(a.baender, hasLength(1));
      await a.trageEin('Betrag', '200,01');
      expect(a.baender, isEmpty);
    });

    testWidgets('aus der laufenden Abrechnung des Vorjahres kommt ohne Knopf', (tester) async {
      final a = Quellansicht(tester);
      late ZahlungZeile z;
      await a.starte(daten: () async {
        await a.u.abrechnung(haushaltsnah: 85, zugang: tag(2026, 12, 20));
        z = await a.zahlung(datum: tag(2027, 1, 4));
      });
      await a.oeffne(BelegAusZahlungDialog.zahlung(z));
      expect(a.baender, [
        (
          warnung,
          'Aus der Nebenkostenabrechnung gibt es schon einen Beleg vom 20.12.2026 über 85,00 €. '
              'Prüfe, ob es dieselben Kosten sind.',
        ),
      ]);
      expect(find.text(verbinden), findsNothing);
      await a.kategorie(haushaltsnah);
      await a.speichern();
      expect(await a.belege(), hasLength(1));
    });

    testWidgets('auch ein festgehaltener aus der Abrechnung kommt ohne Knopf', (tester) async {
      final a = Quellansicht(tester);
      late BuchungZeile b;
      await a.starte(daten: () async {
        b = await a.buchung();
        await a.beleg(herkunft: 'nebenkosten', steuerjahr: 2026);
      });
      await a.oeffne(BelegAusZahlungDialog.buchung(b));
      expect(a.baender, [
        (
          warnung,
          'Aus der Nebenkostenabrechnung gibt es schon einen Beleg vom 14.03.2027 über 480,00 €. '
              'Prüfe, ob es dieselben Kosten sind.',
        ),
      ]);
      expect(find.text(verbinden), findsNothing);
    });
  });

  group('Hinweise im Dialog', () {
    testWidgets('folgen Kategorie, Datum und Betrag in fester Reihenfolge', (tester) async {
      final a = Quellansicht(tester);
      late BuchungZeile b;
      await a.starte(daten: () async {
        b = await a.buchung(datum: tag(2027, 1, 4));
        await a.beleg(datum: tag(2027, 1, 5));
      });
      const hoeher = 'Der Betrag ist höher als die Zahlung (480,00 €).';
      await a.oeffne(BelegAusZahlungDialog.buchung(b));
      await a.kategorie(handwerker);
      await a.trageEin('Betrag', '480,01');
      expect(a.baender.map((x) => x.$1), [info, warnung, info]);
      expect(a.baender.first.$2, '$hinweis35a $hinweisJahreswechsel');
      expect(a.baender.last.$2, hoeher);
      // 8 zwischen den Bändern, 24 bis zu den Knöpfen.
      final rahmen = [
        for (final e in find.byType(Hinweisband).evaluate())
          tester.getRect(find.byWidget(e.widget)),
      ];
      expect(rahmen[1].top - rahmen[0].bottom, 8);
      expect(rahmen[2].top - rahmen[1].bottom, 8);
      expect(
        tester.getRect(find.widgetWithText(FilledButton, 'Speichern')).top - rahmen[2].bottom,
        24,
      );
      for (final betrag in ['480,00', '480,004', '', 'viel', '9' * 20]) {
        await a.trageEin('Betrag', betrag);
        expect(a.baender.map((x) => x.$2), isNot(contains(hoeher)), reason: betrag);
      }
      await a.trageEin('Datum', '11.01.2027');
      expect(a.baender.first.$2, hinweis35a);
      await a.kategorie(kirche);
      expect(a.baender.first, (info, hinweisKirche));
      await a.kategorie(kranken);
      expect(a.baender.first, (info, hinweisKranken));
      await a.kategorie('Arbeitsmittel');
      expect(a.baender, hasLength(1));
    });

    testWidgets('höher ist ein Betrag auch, wenn an der Buchung keiner über 0 steht',
        (tester) async {
      final a = Quellansicht(tester);
      late BuchungZeile null_;
      late BuchungZeile gerundet;
      await a.starte(daten: () async {
        null_ = await a.buchung(betrag: 0);
        gerundet = await a.buchung(betrag: 1.005);
      });
      await a.oeffne(BelegAusZahlungDialog.buchung(null_));
      expect(a.inhalt('Betrag'), '');
      expect(a.baender, isEmpty);
      await a.trageEin('Betrag', '0,01');
      expect(a.baender, [(info, 'Der Betrag ist höher als die Zahlung (0,00 €).')]);
      await a.escape();
      await a.oeffne(BelegAusZahlungDialog.buchung(gerundet));
      expect(a.inhalt('Betrag'), '1,01');
      expect(a.baender, isEmpty);
      await a.trageEin('Betrag', '1,02');
      expect(a.baender, [(info, 'Der Betrag ist höher als die Zahlung (1,01 €).')]);
    });

    testWidgets('mit allem zugleich rollt der Dialog im kleinsten Fenster', (tester) async {
      final a = Quellansicht(tester);
      late ZahlungZeile z;
      final vertrag = 'Hausreinigung und Gartenpflege ' * 6;
      await a.starte(
        fenster: const Size(1100, 700),
        daten: () async {
          z = await a.zahlung(datum: tag(2027, 1, 4), vertrag: vertrag);
          await a.beleg(datum: tag(2026, 12, 28), betrag: 85, text: vertrag);
          await a.beleg(datum: tag(2026, 12, 27), betrag: 85);
        },
      );
      await a.oeffne(BelegAusZahlungDialog.zahlung(z));
      await a.kategorie(haushaltsnah);
      await a.trageEin('Betrag', '90');
      await a.trageEin('Erstattung', '-5');
      await a.speichern();
      expect(find.text('Der Wert darf nicht negativ sein').hitTestable(), findsOneWidget);
      expect(a.baender, hasLength(3));
      nichtsAbgeschnitten(tester);
      await a.lies(() => a.db.delete(a.db.zahlungen).go());
      await a.trageEin('Erstattung', '');
      await a.speichern();
      expect(tester.takeException(), isNull);
      expect(a.baender, hasLength(3));
      expect(
        find.text('Die Zahlung gibt es nicht mehr. Der Beleg wurde nicht angelegt.').hitTestable(),
        findsOneWidget,
      );
      nichtsAbgeschnitten(tester);
      for (final text in ['Beleg erfassen', verbinden, 'Abbrechen', 'Speichern']) {
        await tester.ensureVisible(find.text(text));
        await tester.pumpAndSettle();
        expect(find.text(text).hitTestable(), findsOneWidget, reason: text);
      }
    });
  });

  group('Schreiben', () {
    /// Dialog zu einer Buchung mit einem ähnlichen Beleg und einem eigenen
    /// Repository.
    Future<(Quellansicht, BuchungZeile)> offen<R extends SteuerRepository>(
      WidgetTester tester,
      R Function(AppDatenbank db) repository,
    ) async {
      final a = Quellansicht(tester);
      late BuchungZeile b;
      await a.starte(
        daten: () async {
          b = await a.buchung();
          await a.beleg();
        },
        dazu: () => [steuerRepositoryProvider.overrideWithValue(repository(a.db))],
      );
      await a.oeffne(BelegAusZahlungDialog.buchung(b));
      return (a, b);
    }

    bool frei(WidgetTester tester, Finder knopf) =>
        tester.widget<ButtonStyleButton>(knopf).onPressed != null;
    final speichernKnopf = find.widgetWithText(FilledButton, 'Speichern');
    final verbindenKnopf = find.widgetWithText(TextButton, verbinden);

    testWidgets('ein doppelter Klick verbindet nur einmal', (tester) async {
      late LangsamesRepository repo;
      final (a, _) = await offen(tester, (db) => repo = LangsamesRepository(db));
      await a.kategorie(handwerker);
      await tester.ensureVisible(verbindenKnopf);
      await tester.pumpAndSettle();
      await tester.tap(verbindenKnopf);
      await tester.tap(verbindenKnopf);
      // Vor dem nächsten Bild trifft auch „Speichern“ noch den alten Knopf.
      await tester.tap(speichernKnopf);
      await tester.pump();
      expect((frei(tester, verbindenKnopf), frei(tester, speichernKnopf)), (false, false));
      expect((repo.verbunden, repo.angelegt), (1, 0));
      repo.frei.complete();
      await tester.pumpAndSettle();
      expect((a.formularOffen, a.quelleOffen, a.geschlossen), (false, true, true));
      expect((a.ergebnis! as Belegergebnis).verbunden, isTrue);
    });

    testWidgets('beim Speichern ist auch der Knopf im Band gesperrt', (tester) async {
      late LangsamesRepository repo;
      final (a, _) = await offen(tester, (db) => repo = LangsamesRepository(db));
      await a.kategorie(handwerker);
      await tester.ensureVisible(speichernKnopf);
      await tester.pumpAndSettle();
      await tester.tap(speichernKnopf);
      await tester.pump();
      expect((frei(tester, verbindenKnopf), frei(tester, speichernKnopf)), (false, false));
      repo.frei.complete();
      await tester.pumpAndSettle();
      expect((repo.verbunden, repo.angelegt, a.quelleOffen), (0, 1, true));
    });

    testWidgets('schließt der Dialog beim Verbinden, bleibt die Quelle offen', (tester) async {
      late LangsamesRepository repo;
      final (a, b) = await offen(tester, (db) => repo = LangsamesRepository(db));
      await a.tippe(verbindenKnopf);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      // Noch blendet er aus, schon ist das Verbinden fertig.
      repo.frei.complete();
      await tester.pumpAndSettle();
      expect((a.formularOffen, a.quelleOffen, a.ergebnis), (false, true, null));
      expect((await a.belege()).single.buchungId, b.id);
    });

    testWidgets('eine offene Auswahl geht nach dem Verbinden mit zu', (tester) async {
      late LangsamesRepository repo;
      final (a, _) = await offen(tester, (db) => repo = LangsamesRepository(db));
      await a.tippe(verbindenKnopf);
      await a.tippe(find.widgetWithText(DropdownButtonFormField<String>, 'Steuerkategorie'));
      repo.frei.complete();
      await tester.pumpAndSettle();
      expect((a.formularOffen, a.quelleOffen), (false, true));
      expect((a.ergebnis! as Belegergebnis).verbunden, isTrue);
    });

    testWidgets('ist die Buchung inzwischen weg, sagen es beide Wege', (tester) async {
      final a = Quellansicht(tester);
      late BuchungZeile b;
      await a.starte(daten: () async {
        b = await a.buchung();
        await a.beleg();
      });
      await a.oeffne(BelegAusZahlungDialog.buchung(b));
      await a.kategorie(handwerker);
      await a.lies(() => a.db.delete(a.db.buchungen).go());
      await tester.pumpAndSettle();
      await a.speichern();
      expect(
        find.text('Die Buchung gibt es nicht mehr. Der Beleg wurde nicht angelegt.'),
        findsOneWidget,
      );
      await a.tippe(verbindenKnopf);
      expect(
        find.text('Die Buchung gibt es nicht mehr. Der Beleg wurde nicht verbunden.'),
        findsOneWidget,
      );
      expect((a.formularOffen, a.inhalt('Beschreibung')), (true, 'Malerarbeiten Flur'));
      expect((frei(tester, verbindenKnopf), frei(tester, speichernKnopf)), (true, true));
      expect((await a.belege()).single.buchungId, isNull);
    });

    for (final (was, zahlung, aendere, grund, mitFolge)
        in <(String, bool, Future<void> Function(Quellansicht a), String, bool)>[
      (
        'die Buchung eine Umbuchung',
        false,
        (a) => a.db
            .update(a.db.buchungen)
            .write(const BuchungenCompanion(typ: Value(buchungstypUmbuchungAbgang))),
        'Die Buchung ist keine Ausgabe mehr.',
        true,
      ),
      (
        'die Zahlung ein Eingang',
        true,
        (a) =>
            a.db.update(a.db.zahlungen).write(const ZahlungenCompanion(zufluss: Value(true))),
        'Die Zahlung ist jetzt ein Eingang aufs Konto.',
        true,
      ),
      (
        'die Zahlung eine Kreditrate',
        true,
        (a) => a.db.update(a.db.zahlungen).write(const ZahlungenCompanion(
              zahlungsart: Value(zahlungsartKreditrate),
              zufluss: Value(true),
            )),
        'Die Zahlung gehört nicht mehr zu einem Vertrag.',
        true,
      ),
      (
        'ein anderer Beleg mit der Buchung verbunden',
        false,
        (a) => a.beleg(text: 'anderer', betrag: 1, buchung: 1, herkunft: belegherkunftBuchung),
        'Zu dieser Buchung gibt es schon einen Steuerbeleg.',
        false,
      ),
      (
        'ein anderer Beleg mit der Zahlung verbunden',
        true,
        (a) => a.beleg(text: 'anderer', betrag: 1, zahlung: 1, herkunft: belegherkunftZahlung),
        'Zu dieser Zahlung gibt es schon einen Steuerbeleg.',
        false,
      ),
    ]) {
      testWidgets('ist inzwischen $was, wird nichts geschrieben', (tester) async {
        final a = Quellansicht(tester);
        late Widget dialog;
        await a.starte(daten: () async {
          dialog = zahlung
              ? BelegAusZahlungDialog.zahlung(await a.zahlung(betrag: 480))
              : BelegAusZahlungDialog.buchung(await a.buchung());
          await a.beleg();
        });
        await a.oeffne(dialog);
        await a.kategorie(handwerker);
        await a.lies(() => aendere(a));
        await tester.pumpAndSettle();
        final vorher = await a.belege();
        await a.speichern();
        expect(
          find.text(mitFolge ? '$grund Der Beleg wurde nicht angelegt.' : grund),
          findsOneWidget,
        );
        await a.tippe(verbindenKnopf);
        expect(
          find.text(mitFolge ? '$grund Der Beleg wurde nicht verbunden.' : grund),
          findsOneWidget,
        );
        expect(a.formularOffen, isTrue);
        expect(await a.belege(), vorher);
      });
    }

    testWidgets('jeder Grund steht wörtlich in der Fehlerzeile', (tester) async {
      late ScheiterndesRepository repo;
      final (a, _) = await offen(tester, (db) => repo = ScheiterndesRepository(db, ''));
      await a.kategorie(handwerker);
      const angelegt = ' Der Beleg wurde nicht angelegt.';
      const verbunden = ' Der Beleg wurde nicht verbunden.';
      for (final (fehler, text, mitFolge) in <(Object, String, bool)>[
        (const BelegquelleFehlt(zahlung: false), 'Die Buchung gibt es nicht mehr.', true),
        (const BelegquelleFehlt(zahlung: true), 'Die Zahlung gibt es nicht mehr.', true),
        (const BelegquelleUngeeignet(zahlung: false), 'Die Buchung ist keine Ausgabe mehr.', true),
        (
          const BelegquelleUngeeignet(zahlung: true),
          'Die Zahlung ist jetzt ein Eingang aufs Konto.',
          true,
        ),
        (
          const BelegquelleUngeeignet(zahlung: true, ohneVertrag: true),
          'Die Zahlung gehört nicht mehr zu einem Vertrag.',
          true,
        ),
        (
          const BelegSchonVorhanden(zahlung: false),
          'Zu dieser Buchung gibt es schon einen Steuerbeleg.',
          false,
        ),
        (
          const BelegSchonVorhanden(zahlung: true),
          'Zu dieser Zahlung gibt es schon einen Steuerbeleg.',
          false,
        ),
        (const BelegFehlt(), 'Diesen Beleg gibt es nicht mehr.', false),
        (
          const BelegAnderweitigVerbunden(),
          'Der Beleg gehört schon zu einer anderen Zahlung.',
          false,
        ),
        ('Platte voll\nINSERT', 'Das ließ sich nicht speichern. (Platte voll)', false),
      ]) {
        repo.fehler = fehler;
        await a.speichern();
        expect(find.text(mitFolge ? '$text$angelegt' : text), findsOneWidget);
        await a.tippe(verbindenKnopf);
        expect(find.text(mitFolge ? '$text$verbunden' : text), findsOneWidget);
        expect(a.formularOffen, isTrue);
      }
    });
  });

  group('Steuerbeleg öffnen', () {
    testWidgets('zeigt den Beleg mit seiner Quelle und den Personen seines Jahres',
        (tester) async {
      final a = Quellansicht(tester);
      late int id;
      await a.starte(daten: () async {
        final b = await a.buchung(datum: tag(2027, 1, 4));
        id = await a.beleg(
          datum: tag(2026, 12, 28),
          buchung: b.id,
          herkunft: belegherkunftBuchung,
        );
        await a.u.haushalt(2027, Steuerform.allein.text);
      });
      await a.oeffne(VerbundenerBelegDialog(belegId: id));
      expect(find.text('Beleg bearbeiten'), findsOneWidget);
      expect(
        satz('Aus der Buchung vom 04.01.2027 über 480,00 € übernommen. Änderungen hier ändern '
            'die Buchung nicht.'),
        findsOneWidget,
      );
      expect(a.personen, contains(p2));
      await a.trageEin('Betrag', '500');
      expect(a.baender.map((b) => b.$2), ['$hinweis35a $hinweisJahreswechsel']);
      await a.speichern();
      expect((a.formularOffen, a.quelleOffen), (false, true));
      final z = (await a.belege()).single;
      expect((z.betrag, z.herkunft, z.buchungId != null), (500, belegherkunftBuchung, true));
    });

    testWidgets('lädt, bis die Belege da sind', (tester) async {
      final a = Quellansicht(tester);
      await a.starte(
        dazu: () => [belegquellenProvider.overrideWithValue(const AsyncLoading())],
      );
      await a.zeige(const VerbundenerBelegDialog(belegId: 1));
      await tester.pump(const Duration(seconds: 1));
      expect((a.laedt, a.formularOffen), (true, false));
      expect(find.text('Beleg bearbeiten'), findsNothing);
      await a.escape();
      expect((a.geschlossen, a.quelleOffen), (true, true));
    });

    for (final hoertZu in [true, false]) {
      testWidgets(
          'zeigt Haushalt und Beleg von heute, ${hoertZu ? 'mit' : 'ohne'} Zuhörer',
          (tester) async {
        final a = Quellansicht(tester);
        late int id;
        await a.starte(hoertZu: hoertZu, daten: () async => id = await a.beleg());
        await a.oeffne(VerbundenerBelegDialog(belegId: id));
        expect(a.personen, [p1, p2, gemeinsam]);
        await a.escape();
        await a.lies(() => a.u.einstellungForm(Steuerform.allein));
        await a.lies(() => a.db
            .update(a.db.steuerbelege)
            .write(const SteuerbelegeCompanion(beschreibung: Value('Malermeister'))));
        await a.oeffne(VerbundenerBelegDialog(belegId: id));
        expect(a.personen, [p1, gemeinsam]);
        expect(a.inhalt('Beschreibung'), 'Malermeister');
      });
    }

    testWidgets('verschwindet die Buchung, bleiben die Eingaben ohne Herkunft', (tester) async {
      final a = Quellansicht(tester);
      late int id;
      await a.starte(daten: () async {
        final b = await a.buchung();
        id = await a.beleg(buchung: b.id, herkunft: belegherkunftBuchung);
      });
      await a.oeffne(VerbundenerBelegDialog(belegId: id));
      final herkunft = find.textContaining('Änderungen hier ändern die Buchung nicht.');
      expect(herkunft, findsOneWidget);
      await a.trageEin('Notiz', 'mein');
      await a.lies(() => a.db.delete(a.db.buchungen).go());
      await tester.pumpAndSettle();
      expect(herkunft, findsNothing);
      expect(a.inhalt('Notiz'), 'mein');
      await a.tippe(find.text('Löschen'));
      expect(satz('„Maler“ vom 14.03.2027 über 480,00 € wird gelöscht.'), findsOneWidget);
    });

    testWidgets('verschwindet der Beleg, sagt es erst das Speichern', (tester) async {
      final a = Quellansicht(tester);
      late int id;
      await a.starte(daten: () async => id = await a.beleg());
      await a.oeffne(VerbundenerBelegDialog(belegId: id));
      await a.trageEin('Notiz', 'mein');
      await a.lies(() => a.db.delete(a.db.steuerbelege).go());
      await tester.pumpAndSettle();
      expect((a.formularOffen, a.inhalt('Notiz')), (true, 'mein'));
      await a.speichern();
      expect(find.text('Diesen Beleg gibt es nicht mehr.'), findsOneWidget);
      expect((a.formularOffen, a.inhalt('Notiz')), (true, 'mein'));
      expect(await a.belege(), isEmpty);
    });

    testWidgets('schließt nach dem Löschen nur sich selbst', (tester) async {
      final a = Quellansicht(tester);
      late int id;
      await a.starte(daten: () async {
        final z = await a.zahlung();
        id = await a.beleg(zahlung: z.id, herkunft: belegherkunftZahlung);
      });
      await a.oeffne(VerbundenerBelegDialog(belegId: id));
      await a.tippe(find.text('Löschen'));
      expect(
        satz('„Maler“ vom 14.03.2027 über 480,00 € wird gelöscht. Die Zahlung bleibt.'),
        findsOneWidget,
      );
      await a.tippe(find.widgetWithText(TextButton, 'Löschen').last);
      expect((a.formularOffen, a.quelleOffen, a.geschlossen), (false, true, true));
      expect(await a.belege(), isEmpty);
      expect(await a.lies(() => a.db.select(a.db.zahlungen).get()), hasLength(1));
    });

    testWidgets('sagt, wenn es den Beleg nicht mehr gibt', (tester) async {
      final a = Quellansicht(tester);
      await a.starte();
      await a.oeffne(const VerbundenerBelegDialog(belegId: 77));
      expect(find.text('Beleg bearbeiten'), findsOneWidget);
      expect(find.text('Diesen Beleg gibt es nicht mehr.'), findsOneWidget);
      await a.tippe(find.text('Schließen'));
      expect((a.geschlossen, a.quelleOffen), (true, true));
    });

    testWidgets('nennt den Fehler, wenn die Belege nicht lesbar sind', (tester) async {
      final a = Quellansicht(tester);
      await a.starte(
        dazu: () => [
          belegquellenProvider.overrideWithValue(const AsyncError('kaputt', StackTrace.empty)),
        ],
      );
      await a.oeffne(const VerbundenerBelegDialog(belegId: 1));
      expect(find.text('Der Beleg ließ sich nicht lesen. (kaputt)'), findsOneWidget);
    });

    testWidgets('nennt ein nicht lesbares Steuerjahr', (tester) async {
      final a = Quellansicht(tester);
      late int id;
      await a.starte(
        daten: () async => id = await a.beleg(),
        dazu: () => [
          steueruebersichtFuerProvider(2027)
              .overrideWithValue(const AsyncError('Platte weg', StackTrace.empty)),
        ],
      );
      await a.oeffne(VerbundenerBelegDialog(belegId: id));
      expect(
        find.text('Die Angaben zum Steuerjahr 2027 ließen sich nicht lesen. (Platte weg)'),
        findsOneWidget,
      );
      await a.escape();
      expect((a.geschlossen, a.quelleOffen), (true, true));
    });
  });

  group('Über der laufenden App', () {
    for (final modul in ['Dashboard', 'Haushaltsbuch', 'Verträge', 'Steuer']) {
      testWidgets('gehen beide Dialoge auf: $modul', (tester) async {
        late BuchungZeile b;
        final db = await starteApp(tester, vorbereiten: (db) async {
          b = await db.into(db.buchungen).insertReturning(BuchungenCompanion.insert(
                datum: tag(2026, 3, 12),
                beschreibung: 'Malerarbeiten Flur',
                kategorie: 'Wohnen',
                typ: buchungstypAusgabe,
                betrag: 480,
              ));
        });
        if (modul != 'Dashboard') {
          await tester.tap(find.text(modul).first);
          await tester.pumpAndSettle();
        }
        final app = tester.element(find.byType(AppShell));
        final angelegt = showDialog<Belegergebnis>(
          context: app,
          builder: (_) => BelegAusZahlungDialog.buchung(b),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(satz('Übernommen aus der Buchung „Malerarbeiten Flur“ vom 12.03.2026 über '
            '480,00 €.'), findsOneWidget);
        await waehleKategorie(tester, handwerker);
        await tester.ensureVisible(find.text('Speichern'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Speichern'));
        await tester.pumpAndSettle();
        final ergebnis = (await angelegt)!;
        expect((ergebnis.verbunden, ergebnis.steuerjahr), (false, 2026));

        unawaited(showDialog<void>(
          context: app,
          builder: (_) => VerbundenerBelegDialog(belegId: ergebnis.belegId),
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          satz('Aus der Buchung vom 12.03.2026 über 480,00 € übernommen. Änderungen hier ändern '
              'die Buchung nicht.'),
          findsOneWidget,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(BelegDialog), findsNothing);
        expect(await tester.runAsync(() => db.select(db.steuerbelege).get()), hasLength(1));
        await beendeApp(tester);
      });
    }
  });
}
