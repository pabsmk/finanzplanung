// Die Dialoge und Rückfragen zu einer Steuererklärung, geöffnet wie aus der App.
import 'dart:async';

import 'package:drift/drift.dart' hide Column, isNotNull, isNull;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/steuererklaerungen_repository.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:finanzplanung/domain/steuer/abgabe.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/einstellungen/einstellungen_anbieter.dart';
import 'package:finanzplanung/ui/jahresplan/posten_bezahlt_dialog.dart';
import 'package:finanzplanung/ui/steuer/erklaerung_dialoge.dart';
import 'package:finanzplanung/ui/steuer/erklaerungen_anbieter.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/steuer/vorauszahlungen_anbieter.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'abrechnungen_daten.dart';
import 'steuerumgebung.dart';

typedef Oeffner = Future<void> Function(
  BuildContext context,
  WidgetRef ref, {
  required int steuerjahr,
  required Belegperson person,
});

/// Beträge tragen ein geschütztes Leerzeichen; hier steht ein gewöhnliches.
String glatt(String? text) => (text ?? '').replaceAll('\u00a0', ' ');

Finder satz(String text) =>
    find.byWidgetPredicate((w) => w is Text && glatt(w.data) == glatt(text));

Finder teil(String text) =>
    find.byWidgetPredicate((w) => w is Text && glatt(w.data).contains(glatt(text)));

/// Eine leere Seite, von der aus die Dialoge aufgehen.
class Testansicht {
  Testansicht(this.tester) : u = Steuerumgebung();

  final WidgetTester tester;
  final Steuerumgebung u;
  late BuildContext context;
  late WidgetRef ref;

  AppDatenbank get db => u.db;

  Future<void> starte({
    DateTime? stichtag,
    DateTime Function()? uhr,
    Future<void> Function(Steuerumgebung u)? daten,
    List<Override> dazu = const [],
    Size fenster = const Size(1440, 900),
  }) async {
    tester.view.physicalSize = fenster;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() async {
      await beende();
      await db.close();
    });
    await tester.runAsync(() async {
      await u.vorbereiten();
      await daten?.call(u);
    });
    u.starte(stichtag: stichtag ?? tag(2027, 6, 1), uhr: uhr, dazu: dazu);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: u.container,
      child: MaterialApp(
        theme: appThema(),
        home: Scaffold(
          body: Consumer(builder: (context, ref, _) {
            this.context = context;
            this.ref = ref;
            return const SizedBox.expand();
          }),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  /// Baut die Seite ab und lässt die Zeitgeber der Abfragen ablaufen.
  Future<void> beende() async {
    await tester.pumpWidget(const SizedBox());
    u.container.dispose();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> oeffne(Oeffner oeffner, {int jahr = 2026, Belegperson person = gemeinsam}) async {
    unawaited(oeffner(context, ref, steuerjahr: jahr, person: person));
    await tester.pumpAndSettle();
  }

  Future<T> lies<T>(Future<T> Function() abfrage) async => (await tester.runAsync(abfrage)) as T;

  Future<SteuererklaerungZeile?> zeile([Belegperson person = gemeinsam, int jahr = 2026]) =>
      lies(() => (db.select(db.steuererklaerungen)
            ..where((e) => e.steuerjahr.equals(jahr) & e.person.equals(person.bezeichnung)))
          .getSingleOrNull());

  Future<Erklaerungsjahr> erklaerungsjahr(int jahr) async {
    final abo = u.container.listen(erklaerungsjahrProvider(jahr), (_, _) {});
    await tester.pumpAndSettle();
    final wert = abo.read().requireValue;
    abo.close();
    return wert;
  }

  Future<List<AbrechnungZeile>> posten() => lies(() => db.select(db.abrechnungen).get());

  Future<JahrZeile> archiv() => lies(() => db.select(db.jahre).getSingle());

  Future<List<SteuerhaushaltZeile>> haushalte() =>
      lies(() => db.select(db.steuerhaushalte).get());

  Future<List<ErledigterTerminZeile>> haken() =>
      lies(() => db.select(db.erledigteTermine).get());

  /// Lässt jedes Schreiben in [tabelle] scheitern.
  Future<void> sperre(String tabelle) => lies(() async {
        for (final art in ['INSERT', 'UPDATE', 'DELETE']) {
          await db.customStatement('CREATE TRIGGER sperre_$art BEFORE $art ON $tabelle '
              "BEGIN SELECT RAISE(ABORT, 'Platte voll'); END");
        }
      });

  Future<void> freigeben() => lies(() async {
        for (final art in ['INSERT', 'UPDATE', 'DELETE']) {
          await db.customStatement('DROP TRIGGER sperre_$art');
        }
      });

  /// Die Schätzung, wie sie die App gerade rechnet.
  Future<double> schaetzung([Belegperson person = gemeinsam]) async {
    final abo = u.container.listen(erklaerungsjahrProvider(2026), (_, _) {});
    await tester.pumpAndSettle();
    final wert = u.container
        .read(erklaerungsjahrProvider(2026))
        .requireValue
        .lagen
        .firstWhere((l) => l.schluessel.person == person)
        .schaetzung
        .erstattung;
    abo.close();
    return wert;
  }

  // ---- Bedienen ----

  Future<void> tippe(Finder ziel) async {
    await tester.ensureVisible(ziel);
    await tester.pumpAndSettle();
    await tester.tap(ziel);
    await tester.pumpAndSettle();
  }

  Future<void> knopf(String text) => tippe(find.widgetWithText(FilledButton, text).last);
  Future<void> textknopf(String text) => tippe(find.widgetWithText(TextButton, text).last);

  Future<void> trageEin(String bezeichnung, String text) async {
    await tester.ensureVisible(feld(bezeichnung));
    await tester.enterText(feld(bezeichnung), text);
    await tester.pumpAndSettle();
  }

  Future<void> waehle<T>(String bezeichnung, String eintrag) async {
    await tippe(find.widgetWithText(DropdownButtonFormField<T>, bezeichnung));
    await tester.tap(satz(eintrag).last);
    await tester.pumpAndSettle();
  }

  Future<void> taste(LogicalKeyboardKey taste) async {
    await tester.sendKeyEvent(taste);
    await tester.pumpAndSettle();
  }

  // ---- Nachsehen ----

  Finder feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

  String inhalt(String bezeichnung) =>
      tester.widget<TextFormField>(feld(bezeichnung)).controller!.text;

  /// Die Bezeichnung des Felds oder der Text des Knopfs, der den Fokus hat.
  String fokus() {
    final context = FocusManager.instance.primaryFocus!.context!;
    // Der Kalenderknopf steckt im Feld, ist aber ein eigener Halt.
    final knopf = context.findAncestorWidgetOfExactType<IconButton>();
    if (knopf != null) return knopf.tooltip!;
    final eingabe = context.findAncestorWidgetOfExactType<TextField>();
    if (eingabe != null) return eingabe.decoration!.labelText!;
    String? text;
    void suche(Element e) {
      final w = e.widget;
      if (w is InputDecorator) text ??= w.decoration.labelText;
      if (w is Tooltip) text ??= w.message;
      if (w is Text) text ??= w.data;
      if (text == null) e.visitChildren(suche);
    }

    (context as Element).visitChildren(suche);
    if (text != null) return text!;
    final kachel = context.findAncestorWidgetOfExactType<CheckboxListTile>();
    return ((kachel?.title as Text?)?.data)!;
  }

  bool get dialogOffen =>
      find.byType(AbgabeDialog).evaluate().isNotEmpty ||
      find.byType(BescheidDialog).evaluate().isNotEmpty ||
      find.byType(FristDialog).evaluate().isNotEmpty;

  CheckboxListTile kaestchen(String text) =>
      tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, text));
}

/// Hält das Speichern der Fristangaben auf, bis [tor] fertig ist.
class _Haltendes extends SteuererklaerungenRepository {
  _Haltendes(super.db, this.tor);

  final Future<void> tor;

  @override
  Future<void> speichereFristangaben(
    int jahr,
    Belegperson person, {
    bool? beratung,
    String? abgabepflicht,
    DateTime? abweichendeFrist,
  }) async {
    await tor;
    await super.speichereFristangaben(
      jahr,
      person,
      beratung: beratung,
      abgabepflicht: abgabepflicht,
      abweichendeFrist: abweichendeFrist,
    );
  }
}

/// Quelle eines Postens, den die App zu einem Bescheid angelegt hat.
const vomBescheid = 'Steuerbescheid vom 05.05.2027';

void main() {
  /// Markus und Petra mit getrennten Erklärungen und je einem Arbeitslohn.
  Future<void> zuZweit(Steuerumgebung u) async {
    await u.namen();
    await u.einstellungForm(Steuerform.unverheiratet);
    await u.lohn(2026, p1);
    await u.lohn(2026, p2, brutto: 30000, steuer: 3000);
  }

  Future<void> allein(Steuerumgebung u) async {
    await u.namen();
    await u.einstellungForm(Steuerform.allein);
    await u.lohn(2026, p1);
  }

  /// Ein Jahr ohne einen einzigen Steuerparameter: Es lässt sich nicht rechnen.
  final nichtRechenbar = parameterjahrProvider(2026).overrideWithValue(
    AsyncData(Parameterjahr(
      satz: Parametersatz(2026, const {}),
      stand: 2026,
      anzahl: 0,
      ohneStand: 0,
      vorlaeufig: 0,
    )),
  );

  SteuererklaerungenCompanion abgegeben({double? schaetzung = 812.4, DateTime? am}) =>
      SteuererklaerungenCompanion(
        abgegebenAm: Value(am ?? tag(2027, 3, 12)),
        beratung: const Value(false),
        notiz: const Value('Az. 1'),
        schaetzungAm: Value(schaetzung == null ? null : tag(2027, 3, 12)),
        schaetzungErgebnis: Value(schaetzung),
        schaetzungZve: Value(schaetzung == null ? null : 41230),
        schaetzungEinkommensteuer: Value(schaetzung == null ? null : 8000),
        schaetzungSoli: Value(schaetzung == null ? null : 0),
        schaetzungKirchensteuer: Value(schaetzung == null ? null : 0),
        schaetzungAbgeltungsteuer: Value(schaetzung == null ? null : 0),
        schaetzungBereitsGezahlt: Value(schaetzung == null ? null : 8812.4),
        schaetzungVorlaeufig: Value(schaetzung == null ? null : false),
      );

  Future<int> lege(
    Steuerumgebung u,
    double betrag, {
    String name = 'Steuernachzahlung 2026',
    DateTime? faelligAm,
    DateTime? bezahltAm,
    double? istBetrag,
    String quelle = '',
    bool beruecksichtigen = true,
  }) =>
      u.db.into(u.db.abrechnungen).insert(AbrechnungenCompanion.insert(
            name: name,
            betrag: betrag,
            faelligAm: Value(faelligAm),
            bezahltAm: Value(bezahltAm),
            istBetrag: Value(istBetrag),
            quelle: Value(quelle),
            beruecksichtigen: Value(beruecksichtigen),
          ));

  group('Helfer', () {
    test('der Stichtag selbst liegt nicht in der Zukunft', () {
      expect(tagInDerZukunft(tag(2027, 6, 1), tag(2027, 6, 1)), isNull);
      expect(tagInDerZukunft(tag(2027, 5, 31), tag(2027, 6, 1)), isNull);
      expect(tagInDerZukunft(tag(2027, 6, 2), tag(2027, 6, 1)), 'Das Datum liegt in der Zukunft');
    });

    test('der Posten heißt nach Ergebnis und Person', () {
      expect(postennameAusBescheid(2026, null, erstattung: true), 'Steuererstattung 2026');
      expect(
        postennameAusBescheid(2026, 'Markus', erstattung: false),
        'Steuernachzahlung 2026 – Markus',
      );
    });

    test('das Jahr im Plan hängt an Zahltag oder Gutschrift', () {
      final (zahltag, gutschrift) = (tag(2027, 6, 10), tag(2028, 1, 5));
      int? jahr({required bool nachzahlung}) => planjahrAusBescheid(
            nachzahlung: nachzahlung,
            zahlbarBis: zahltag,
            gutschriftAm: gutschrift,
          );
      expect(jahr(nachzahlung: true), 2027);
      expect(jahr(nachzahlung: false), 2028);
      expect(planjahrAusBescheid(nachzahlung: false, zahlbarBis: zahltag), isNull);
    });

    test('das Ergebnis trägt das Vorzeichen der Auswahl', () {
      expect(ergebnisAusFeld('790', erstattung: true), 790);
      expect(ergebnisAusFeld('1.234,567', erstattung: false), -1234.57);
      final null0 = ergebnisAusFeld('0,00', erstattung: false)!;
      expect((null0, null0.isNegative), (0, false));
      expect(ergebnisAusFeld('1,005', erstattung: true), 1.01);
      // Der Betrag bleibt der getippte, auch wenn seine Cent nicht mehr in eine
      // ganze Zahl von 64 Bit passen.
      for (final stellen in [15, 18, 19, 20, 306]) {
        final text = '9' * stellen;
        expect(ergebnisAusFeld(text, erstattung: true), double.parse(text), reason: text);
      }
      for (final text in ['', 'abc', '-5', '9' * 308]) {
        expect(ergebnisAusFeld(text, erstattung: true), isNull, reason: text);
      }
    });

    test('nur eine Gutschrift bis heute ist schon bezahlt', () {
      DateTime? bezahlt(DateTime? am, {bool erstattung = true}) => bezahltAmDesPostens(
            erstattung: erstattung,
            gutschriftAm: am,
            stichtag: tag(2027, 6, 1),
          );
      expect(bezahlt(tag(2027, 6, 1)), tag(2027, 6, 1));
      expect(bezahlt(tag(2027, 6, 2)), isNull);
      expect(bezahlt(null), isNull);
      expect(bezahlt(tag(2027, 5, 1), erstattung: false), isNull);
    });

    test('jeder Grund mit einem kleinen Satz nennt ihn', () {
      final p = Parametersatz(2026, const {'P_GFB': 12348});
      String? satz(Enum grund, {double? beschlossen, Steuerform form = Steuerform.allein}) =>
          grundhinweis(
            grund,
            steuerjahr: 2026,
            form: form,
            parameter: p,
            grundfreibetragBeschlossen: beschlossen,
          );
      expect(satz(Pflichtgrund.vonHand), isNull);
      expect(satz(Pflichtgrund.lohnersatz), isNull);
      expect(satz(Pflichtgrund.freibetrag), isNull);
      expect(satz(Pflichtgrund.einzelveranlagung), hinweisEinzelveranlagung);
      expect(
        satz(Pflichtgrund.nebeneinkuenfte),
        '$hinweisNebeneinkuenfte $hinweisBetriebsrente',
      );
      expect(satz(Pflichtgrund.steuerklassen), hinweisSteuerklassen);
      expect(satz(Pruefgrund.steuerklasseFehlt), hinweisSteuerklassen);
      expect(satz(Pflichtgrund.mehrereArbeitgeber), hinweisMehrereArbeitgeber);
      expect(satz(Pruefgrund.aktivrente), hinweisAktivrente);
      expect(satz(Pflichtgrund.ohneLohn, form: Steuerform.zusammen), contains('24.696'));
      expect(satz(Pruefgrund.grundfreibetragVorlaeufig), isNull);
      expect(
        satz(Pruefgrund.grundfreibetragVorlaeufig, beschlossen: 12096),
        allOf(contains('12.348'), contains('12.096')),
      );
    });

    group('Fristzeile', () {
      late Steuerumgebung u;
      setUp(() async {
        u = Steuerumgebung();
        await u.vorbereiten();
        await allein(u);
      });
      tearDown(() => u.schliesse());

      Future<void> erwarte(String text, {DateTime? stichtag}) async {
        final tagHeute = stichtag ?? tag(2027, 6, 1);
        u.starte(stichtag: tagHeute);
        final jahr = await u.wert(erklaerungsjahrProvider(2026));
        expect(fristzeile(jahr.lagen.first, tagHeute), text);
      }

      Future<void> angaben(SteuererklaerungenCompanion daten) async {
        await u.db.delete(u.db.steuererklaerungen).go();
        await u.erklaerung(2026, gemeinsam, daten);
      }

      test('ohne Grund, von Hand, mit Beratung und mit eigener Frist', () async {
        await erwarte('Abgabe bis 31.12.2030 · Kein Pflichtgrund erkannt – Abgabe freiwillig');
        await angaben(const SteuererklaerungenCompanion(abgabepflicht: Value('freiwillig')));
        await erwarte('Abgabe bis 31.12.2030 · freiwillig (von dir festgelegt)');
        await angaben(const SteuererklaerungenCompanion(
          abgabepflicht: Value('pflicht'),
          beratung: Value(true),
        ));
        await erwarte(
          'Abgabe bis 29.02.2028 (mit Beratung) · Pflichtabgabe: von dir festgelegt',
        );
        await angaben(SteuererklaerungenCompanion(
          abgabepflicht: const Value('pflicht'),
          beratung: const Value(true),
          fristAbweichend: Value(tag(2027, 9, 30)),
        ));
        await erwarte(
          'Abgabe bis 30.09.2027 (von dir eingetragen) · Pflichtabgabe: von dir festgelegt',
        );
      });

      test('am letzten Tag und danach', () async {
        await angaben(const SteuererklaerungenCompanion(abgabepflicht: Value('pflicht')));
        const pflicht = '· Pflichtabgabe: von dir festgelegt';
        await erwarte('Abgabe bis heute, 02.08.2027 $pflicht', stichtag: tag(2027, 8, 2));
        await erwarte('Die Frist war am 02.08.2027 $pflicht', stichtag: tag(2027, 8, 3));
      });

      test('zählt weitere Gründe und nennt eine mögliche Pflicht', () async {
        await u.einstellungForm(Steuerform.zusammen);
        await u.lohn(2026, p2, brutto: 30000, steuer: 3000);
        await erwarte(
          'Abgabe bis 02.08.2027 · Abgabepflicht möglich – bitte prüfen: Steuerklasse fehlt',
        );
        await u.einstellungForm(Steuerform.einzeln);
        await u.erklaerung(
          2026,
          p1,
          const SteuererklaerungenCompanion(abgabepflicht: Value('pflicht')),
        );
        await erwarte(
          'Abgabe bis 02.08.2027 · Pflichtabgabe: von dir festgelegt und 1 weiterer Grund',
        );
      });
    });
  });

  group('Abgabe', () {
    testWidgets('eintragen hält alles fest und lässt sich zurücknehmen', (tester) async {
      final t = Testansicht(tester);
      await t.starte(stichtag: tag(2027, 3, 12), daten: zuZweit);
      final schaetzung = await t.schaetzung(p1);
      await t.oeffne(zeigeAbgabe, person: p1);

      expect(satz('Steuererklärung 2026 abgegeben – Markus'), findsOneWidget);
      expect(t.inhalt('Abgegeben am'), '12.03.2027');
      expect(t.fokus(), 'Abgegeben am');
      final feld = tester.widget<TextFormField>(t.feld('Abgegeben am')).controller!;
      expect(feld.selection.textInside(feld.text), '12.03.2027');
      expect(
        satz('Festgehalten werden die Schätzung von heute (Nachzahlung '
            '${euro(-schaetzung)}) und die Haushaltsangaben für 2026. Spätere Änderungen an '
            'Haushalt oder Personen ändern dieses Jahr dann nicht mehr.'),
        findsOneWidget,
      );
      expect(satz('Zurücknehmen'), findsNothing);

      await t.trageEin('Notiz', 'Az. 4711');
      await t.knopf('Abgabe eintragen');
      expect(t.dialogOffen, isFalse);
      final z = (await t.zeile(p1))!;
      expect((z.abgegebenAm, z.notiz, z.beratung), (tag(2027, 3, 12), 'Az. 4711', false));
      expect(z.schaetzungErgebnis, closeTo(schaetzung, 0.005));
      expect(z.schaetzungAm, tag(2027, 3, 12));
      expect((await t.haushalte()).single.steuerjahr, 2026);
      expect(await t.zeile(p2), isNull);

      expect(
        satz('Die Abgabe der Steuererklärung 2026 – Markus ist eingetragen.'),
        findsOneWidget,
      );
      await t.tippe(satz('Rückgängig'));
      expect(satz('Die Steuererklärung 2026 – Markus ist wieder offen.'), findsOneWidget);
      expect((await t.zeile(p1))?.abgegebenAm, isNull);
      expect(await t.haushalte(), isEmpty);
      await t.beende();
    });

    testWidgets('„Rückgängig“ nach einem Bescheid nennt den Weg', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: allein);
      await t.oeffne(zeigeAbgabe);
      await t.knopf('Abgabe eintragen');
      await t.lies(() => (t.db.update(t.db.steuererklaerungen)).write(SteuererklaerungenCompanion(
            bescheidVom: Value(tag(2027, 5, 5)),
            bescheidErgebnis: const Value(1),
          )));
      await tester.pump();
      await t.tippe(satz('Rückgängig'));
      expect(satz('Zum Zurücknehmen entfernst du zuerst den Bescheid.'), findsOneWidget);
      expect((await t.zeile())!.abgegebenAm, isNotNull);
      await t.beende();
    });

    for (final (wahl, vorjahr, eigene) in <(String, bool?, bool?)>[
      ('Mit Beratung', null, null),
      ('Mit Beratung', false, null),
      ('Mit Beratung', null, false),
      ('Selbst', null, null),
      ('Selbst', true, null),
      ('Selbst', null, true),
    ]) {
      testWidgets(
          '„Rückgängig“ nach „$wahl“ stellt Beratung und Frist her, '
          'Vorjahr: $vorjahr, eigene: $eigene', (tester) async {
        final t = Testansicht(tester);
        await t.starte(daten: (u) async {
          await allein(u);
          await u.lohn(2027, p1);
          if (vorjahr != null) {
            await u.erklaerung(
              2026,
              gemeinsam,
              SteuererklaerungenCompanion(beratung: Value(vorjahr)),
            );
          }
          await u.erklaerung(
            2027,
            gemeinsam,
            SteuererklaerungenCompanion(
              abgabepflicht: const Value('pflicht'),
              beratung: Value(eigene),
            ),
          );
        }, stichtag: tag(2028, 3, 1));
        Future<(DateTime?, bool, bool)> frist() async {
          final l = (await t.erklaerungsjahr(2027)).lagen.single;
          return (l.frist, l.beratung, l.beratungAusVorjahr);
        }

        final vorher = await frist();
        await t.oeffne(zeigeAbgabe, jahr: 2027);
        // Steht die Wahl schon da, gäbe es ihren Text im Menü zweimal.
        await t.waehle<bool>('Erstellt', wahl);
        await t.knopf('Abgabe eintragen');
        expect((await t.zeile(gemeinsam, 2027))!.beratung, wahl == 'Mit Beratung');
        await t.tippe(satz('Rückgängig'));
        final z = (await t.zeile(gemeinsam, 2027))!;
        expect((z.abgegebenAm, z.beratung, z.abgabepflicht), (null, eigene, 'pflicht'));
        expect(await frist(), vorher);
        await t.beende();
      });
    }

    testWidgets('ohne gespeicherte Zeile ist die Beratung nach „Rückgängig“ wieder leer',
        (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: allein);
      expect(await t.zeile(), isNull);
      Future<(DateTime?, bool, bool)> frist() async {
        final l = (await t.erklaerungsjahr(2026)).lagen.single;
        return (l.frist, l.beratung, l.beratungAusVorjahr);
      }

      final vorher = await frist();
      await t.oeffne(zeigeAbgabe);
      await t.waehle<bool>('Erstellt', 'Mit Beratung');
      await t.knopf('Abgabe eintragen');
      expect((await t.zeile())!.beratung, isTrue);
      await t.tippe(satz('Rückgängig'));
      final z = await t.zeile();
      expect((z?.abgegebenAm, z?.beratung), (null, null));
      expect(await frist(), vorher);
      await t.beende();
    });

    testWidgets('„Abgabe zurücknehmen“ lässt die Beratung stehen', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: allein);
      await t.oeffne(zeigeAbgabe);
      await t.waehle<bool>('Erstellt', 'Mit Beratung');
      await t.knopf('Abgabe eintragen');
      await t.oeffne(abgabeZuruecknehmen);
      await t.knopf('Zurücknehmen');
      final z = (await t.zeile())!;
      expect((z.abgegebenAm, z.beratung), (null, true));
      await t.beende();
    });

    testWidgets('wieder geöffnet zeigt er, was inzwischen geändert ist', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.erklaerung(2026, gemeinsam, abgegeben());
      });
      await t.oeffne(zeigeAbgabe);
      expect((t.inhalt('Abgegeben am'), t.inhalt('Notiz')), ('12.03.2027', 'Az. 1'));
      await t.textknopf('Abbrechen');
      final rahmen = await t.lies(() => t.u.wert(jahresrahmenProvider(2026)));
      await t.lies(() => t.u.container.read(steuererklaerungenRepositoryProvider).abgabeAendern(
            rahmen,
            person: gemeinsam,
            am: tag(2027, 4, 2),
            beratung: true,
            notiz: 'Az. 2',
          ));
      await t.oeffne(zeigeAbgabe);
      expect((t.inhalt('Abgegeben am'), t.inhalt('Notiz')), ('02.04.2027', 'Az. 2'));
      expect(satz('Mit Beratung'), findsOneWidget);
      await t.beende();
    });

    testWidgets('„Selbst“ bleibt, auch wenn das Vorjahr später Beratung bekommt', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.lohn(2027, p1);
      }, stichtag: tag(2028, 3, 1));
      await t.oeffne(zeigeAbgabe, jahr: 2027);
      await t.knopf('Abgabe eintragen');
      await t.lies(
        () => t.u.erklaerung(
          2026,
          gemeinsam,
          const SteuererklaerungenCompanion(beratung: Value(true)),
        ),
      );
      await tester.pumpAndSettle();
      await t.oeffne(zeigeAbgabe, jahr: 2027);
      expect(satz('Selbst'), findsOneWidget);
      expect((await t.zeile(gemeinsam, 2027))!.beratung, isFalse);
      await t.beende();
    });

    testWidgets('prüft den Tag gegen Stichtag und Steuerjahr', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: allein, stichtag: tag(2027, 3, 12));
      await t.oeffne(zeigeAbgabe);
      await t.trageEin('Abgegeben am', '13.03.2027');
      await t.knopf('Abgabe eintragen');
      expect(satz('Das Datum liegt in der Zukunft'), findsOneWidget);
      await t.trageEin('Abgegeben am', '31.12.2026');
      await t.knopf('Abgabe eintragen');
      expect(
        satz('Das Steuerjahr 2026 ist noch nicht zu Ende – möglich ab dem 01.01.2027'),
        findsOneWidget,
      );
      await t.trageEin('Abgegeben am', '');
      await t.knopf('Abgabe eintragen');
      expect(satz('Bitte ein Datum angeben'), findsOneWidget);
      expect(await t.zeile(), isNull);
      await t.beende();
    });

    testWidgets('ein alter Tag im Steuerjahr bleibt beim Bearbeiten erlaubt', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.erklaerung(2026, gemeinsam, abgegeben(am: tag(2026, 12, 1)));
      });
      await t.oeffne(zeigeAbgabe);
      expect(satz('Abgabe 2026 bearbeiten'), findsOneWidget);
      expect(
        satz('Festgehalten am 12.03.2027: Erstattung 812,40 €. Der Wert bleibt, auch wenn du '
            'hier etwas änderst.'),
        findsOneWidget,
      );
      await t.trageEin('Abgegeben am', '02.12.2026');
      await t.knopf('Speichern');
      expect(teil('möglich ab dem 01.01.2027'), findsOneWidget);
      await t.trageEin('Abgegeben am', '01.12.2026');
      await t.trageEin('Notiz', 'neu');
      await t.knopf('Speichern');
      final z = (await t.zeile())!;
      expect((z.abgegebenAm, z.notiz, z.schaetzungErgebnis), (tag(2026, 12, 1), 'neu', 812.4));
      expect(find.byType(SnackBar), findsNothing);
      await t.beende();
    });

    testWidgets('ein Tag nach dem Bescheid ist nur ein Hinweis', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.erklaerung(
          2026,
          gemeinsam,
          abgegeben().copyWith(
            bescheidVom: Value(tag(2027, 5, 5)),
            bescheidErgebnis: const Value(100),
          ),
        );
      });
      await t.oeffne(zeigeAbgabe);
      await t.trageEin('Abgegeben am', '06.05.2027');
      expect(satz('Der Bescheid ist schon vom 05.05.2027.'), findsOneWidget);
      await t.knopf('Speichern');
      expect((await t.zeile())!.abgegebenAm, tag(2027, 5, 6));
      // Mit Bescheid lässt sich die Abgabe nicht zurücknehmen.
      await t.oeffne(zeigeAbgabe);
      expect(satz('Zum Zurücknehmen entfernst du zuerst den Bescheid.'), findsOneWidget);
      expect(satz('Zurücknehmen'), findsNothing);
      await t.textknopf('Abbrechen');
      await t.oeffne(abgabeZuruecknehmen);
      expect(satz('Abgabe zurücknehmen?'), findsNothing);
      expect(satz('Zum Zurücknehmen entfernst du zuerst den Bescheid.'), findsOneWidget);
      await t.beende();
    });

    testWidgets('zurücknehmen fragt nach und schließt den Dialog', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await zuZweit(u);
        await u.erklaerung(2026, p1, abgegeben());
        await u.erklaerung(2026, p2, abgegeben());
      });
      await t.oeffne(zeigeAbgabe, person: p1);
      await t.textknopf('Zurücknehmen');
      expect(satz('Abgabe zurücknehmen?'), findsOneWidget);
      expect(
        satz('Die Steuererklärung 2026 von Markus gilt danach wieder als offen. Datum, Notiz '
            'und die festgehaltene Schätzung gehen verloren.'),
        findsOneWidget,
      );
      expect(satz('Die Erklärung von Petra bleibt abgegeben.'), findsOneWidget);
      await t.textknopf('Abbrechen');
      expect(t.dialogOffen, isTrue);
      expect((await t.zeile(p1))!.abgegebenAm, isNotNull);
      await t.textknopf('Zurücknehmen');
      await t.knopf('Zurücknehmen');
      expect(t.dialogOffen, isFalse);
      expect(satz('Die Steuererklärung 2026 – Markus ist wieder offen.'), findsOneWidget);
      expect((await t.zeile(p1))?.abgegebenAm, isNull);
      expect((await t.zeile(p2))!.abgegebenAm, isNotNull);
      await t.beende();
    });

    testWidgets('der frühere Haken löst sich nur für eine Erklärung', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await zuZweit(u);
        await u.haken(2026, tag(2027, 2, 1), notiz: 'alt');
      });
      await t.oeffne(abgabeZuruecknehmen, person: p1);
      expect(
        satz('Die Steuererklärung 2026 von Markus gilt danach wieder als offen. Datum und '
            'Notiz des Hakens gehen verloren.'),
        findsOneWidget,
      );
      expect(satz('Die Erklärung von Petra bleibt abgegeben.'), findsOneWidget);
      await t.knopf('Zurücknehmen');
      expect((await t.zeile(p1))?.abgegebenAm, isNull);
      expect((await t.zeile(p2))!.abgegebenAm, tag(2027, 2, 1));
      await t.beende();
    });

    testWidgets('der frühere Haken für beide lässt sich bearbeiten', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await zuZweit(u);
        await u.haken(2026, tag(2027, 2, 1), notiz: 'alt');
      });
      await t.oeffne(zeigeAbgabe);
      expect(satz('Gilt für Markus und Petra.'), findsOneWidget);
      expect(satz('Beim Abhaken wurde keine Schätzung festgehalten.'), findsOneWidget);
      expect(t.inhalt('Notiz'), 'alt');
      await t.trageEin('Abgegeben am', '03.02.2027');
      await t.waehle<bool>('Erstellt', 'Mit Beratung');
      await t.knopf('Speichern');
      // Aus dem Haken sind zwei Abgaben geworden.
      expect(await t.haken(), isEmpty);
      for (final person in [p1, p2]) {
        final z = (await t.zeile(person))!;
        expect((z.abgegebenAm, z.notiz, z.beratung), (tag(2027, 2, 3), 'alt', true));
      }
      await t.oeffne(zeigeAbgabe);
      expect(t.dialogOffen, isFalse);
      expect(satz('Diese Erklärung gibt es für 2026 nicht mehr.'), findsOneWidget);
      await t.beende();
    });

    testWidgets('der frühere Haken für beide lässt sich zurücknehmen', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await zuZweit(u);
        await u.haken(2026, tag(2027, 2, 1), notiz: 'alt');
      });
      await t.oeffne(abgabeZuruecknehmen);
      expect(
        satz('Die Steuererklärungen 2026 von Markus und Petra gelten danach wieder als '
            'offen. Datum und Notiz des Hakens gehen verloren.'),
        findsOneWidget,
      );
      await t.knopf('Zurücknehmen');
      expect(
        satz('Die Steuererklärungen 2026 von Markus und Petra sind wieder offen.'),
        findsOneWidget,
      );
      expect(await t.haken(), isEmpty);
      expect((await t.zeile(p1))?.abgegebenAm, isNull);
      await t.beende();
    });

    testWidgets('ein Haken von früher lässt sich entfernen, ein neuer nicht setzen',
        (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.haken(2025, tag(2026, 6, 1));
      });
      await t.oeffne(zeigeAbgabe, jahr: 2024);
      await t.oeffne(zeigeFristUndPflicht, jahr: 2025);
      expect(t.dialogOffen, isFalse);
      await t.oeffne(abgabeZuruecknehmen, jahr: 2025);
      expect(
        satz('Der Haken für die Steuererklärung 2025 wird entfernt.'),
        findsOneWidget,
      );
      await t.knopf('Zurücknehmen');
      expect(satz('Der Haken für die Steuererklärung 2025 ist zurückgenommen.'), findsOneWidget);
      expect(await t.haken(), isEmpty);
      await t.beende();
    });

    testWidgets('vor dem ersten Jahr mit Terminen gilt der Haken für beide', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await zuZweit(u);
        await u.haken(2025, tag(2026, 6, 1));
      });
      await t.oeffne(abgabeZuruecknehmen, jahr: 2025, person: p1);
      expect(satz('Der Haken für die Steuererklärung 2025 wird entfernt.'), findsOneWidget);
      expect(teil('bleibt abgegeben'), findsNothing);
      await t.knopf('Zurücknehmen');
      expect(await t.haken(), isEmpty);
      await t.beende();
    });

    for (final (andere, bleibt) in [(true, true), (false, false)]) {
      testWidgets('nach dem Bearbeiten ist auch vor 2026 von der Abgabe die Rede: $andere',
          (tester) async {
        final t = Testansicht(tester);
        await t.starte(daten: (u) async {
          await zuZweit(u);
          await u.haken(2025, tag(2026, 6, 1));
        });
        await t.oeffne(zeigeAbgabe, jahr: 2025);
        await t.trageEin('Notiz', 'neu');
        await t.knopf('Speichern');
        expect(await t.haken(), isEmpty);
        if (!andere) {
          await t.oeffne(abgabeZuruecknehmen, jahr: 2025, person: p2);
          await t.knopf('Zurücknehmen');
        }
        await t.oeffne(abgabeZuruecknehmen, jahr: 2025, person: p1);
        expect(
          satz('Die Abgabe der Steuererklärung 2025 von Markus wird entfernt. Datum und Notiz '
              'gehen verloren.'),
          findsOneWidget,
        );
        expect(
          satz('Die Erklärung von Petra bleibt abgegeben.'),
          bleibt ? findsOneWidget : findsNothing,
        );
        await t.knopf('Zurücknehmen');
        expect(
          satz('Die Abgabe der Steuererklärung 2025 von Markus ist zurückgenommen.'),
          findsOneWidget,
        );
        expect((await t.zeile(p1, 2025))!.abgegebenAm, isNull);
        expect((await t.zeile(p2, 2025))!.abgegebenAm, bleibt ? isNotNull : isNull);
        await t.beende();
      });
    }

    testWidgets('dasselbe bei einer einzigen Erklärung, ohne Namen', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.erklaerung(2025, gemeinsam, abgegeben(schaetzung: null, am: tag(2026, 6, 1)));
      });
      await t.oeffne(abgabeZuruecknehmen, jahr: 2025);
      expect(
        satz('Die Abgabe der Steuererklärung 2025 wird entfernt. Datum und Notiz gehen '
            'verloren.'),
        findsOneWidget,
      );
      await t.knopf('Zurücknehmen');
      expect(satz('Die Abgabe der Steuererklärung 2025 ist zurückgenommen.'), findsOneWidget);
      await t.beende();
    });

    testWidgets('ein Steuerergebnis im Jahresabschluss hält die Erklärung erledigt',
        (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await zuZweit(u);
        await u.erklaerung(2026, p1, abgegeben());
        await u.archivjahr(2026, steuer: 500, vorlaeufig: false);
      });
      await t.oeffne(abgabeZuruecknehmen, person: p1);
      expect(
        satz('Die Abgabe der Steuererklärung 2026 von Markus wird entfernt. Im Jahresabschluss '
            '2026 steht schon ein Steuerergebnis, die Erklärung gilt deshalb weiter als '
            'erledigt. Datum, Notiz und die festgehaltene Schätzung gehen verloren.'),
        findsOneWidget,
      );
      await t.knopf('Zurücknehmen');
      expect(
        satz('Die Abgabe der Steuererklärung 2026 von Markus ist zurückgenommen.'),
        findsOneWidget,
      );
      expect((await t.archiv()).steuerErgebnis, 500);
      await t.beende();
    });

    testWidgets('dasselbe beim früheren Haken für beide', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await zuZweit(u);
        await u.haken(2026, tag(2027, 2, 1));
        await u.archivjahr(2026, steuer: 500, vorlaeufig: false);
      });
      await t.oeffne(abgabeZuruecknehmen);
      expect(
        satz('Die Abgaben der Steuererklärungen 2026 von Markus und Petra werden entfernt. Im '
            'Jahresabschluss 2026 steht schon ein Steuerergebnis, die Erklärungen gelten '
            'deshalb weiter als erledigt. Datum und Notiz des Hakens gehen verloren.'),
        findsOneWidget,
      );
      await t.knopf('Zurücknehmen');
      expect(
        satz('Die Abgaben der Steuererklärungen 2026 von Markus und Petra sind '
            'zurückgenommen.'),
        findsOneWidget,
      );
      await t.beende();
    });

    testWidgets('lässt sich das Jahr nicht rechnen, verspricht er kein „offen“', (tester) async {
      final t = Testansicht(tester);
      await t.starte(dazu: [nichtRechenbar], daten: (u) async {
        await allein(u);
        await u.erklaerung(2026, gemeinsam, abgegeben());
      });
      await t.oeffne(abgabeZuruecknehmen);
      expect(
        satz('Die Abgabe der Steuererklärung 2026 wird entfernt. Datum, Notiz und die '
            'festgehaltene Schätzung gehen verloren.'),
        findsOneWidget,
      );
      await t.knopf('Zurücknehmen');
      expect(satz('Die Abgabe der Steuererklärung 2026 ist zurückgenommen.'), findsOneWidget);
      await t.beende();
    });

    group('Frage und Meldung sagen, was der Anbieter danach nennt:', () {
      /// Nur Markus hat Einkünfte.
      Future<void> nurMarkus(Steuerumgebung u) async {
        await u.namen();
        await u.einstellungForm(Steuerform.unverheiratet);
        await u.lohn(2026, p1);
      }

      final hakentag = tag(2027, 2, 1);
      for (final (lage, daten, person) in <(
        String,
        Future<void> Function(Steuerumgebung u),
        Belegperson,
      )>[
        (
          'eine Erklärung',
          (u) async {
            await allein(u);
            await u.erklaerung(2026, gemeinsam, abgegeben());
          },
          gemeinsam,
        ),
        (
          'eine Erklärung, früherer Haken',
          (u) async {
            await allein(u);
            await u.haken(2026, hakentag);
          },
          gemeinsam,
        ),
        (
          'zwei, die andere ist offen',
          (u) async {
            await zuZweit(u);
            await u.erklaerung(2026, p1, abgegeben());
          },
          p1,
        ),
        (
          'zwei, die andere ist abgegeben',
          (u) async {
            await zuZweit(u);
            await u.erklaerung(2026, p1, abgegeben());
            await u.erklaerung(2026, p2, abgegeben());
          },
          p1,
        ),
        (
          'zwei, zur anderen gibt es den Bescheid',
          (u) async {
            await zuZweit(u);
            await u.erklaerung(2026, p1, abgegeben());
            await u.bescheid(2026, p2, 300);
          },
          p1,
        ),
        (
          'zwei, für die andere gibt es keine',
          (u) async {
            await zuZweit(u);
            await u.erklaerung(2026, p1, abgegeben());
            await u.erklaerung(
              2026,
              p2,
              SteuererklaerungenCompanion(keineErklaerungAm: Value(hakentag)),
            );
          },
          p1,
        ),
        (
          'ohne Einkünfte neben einem Bescheid',
          (u) async {
            await nurMarkus(u);
            await u.bescheid(2026, p1, 300);
            await u.erklaerung(2026, p2, abgegeben());
          },
          p2,
        ),
        (
          'zwei, früherer Haken, eine Person',
          (u) async {
            await zuZweit(u);
            await u.haken(2026, hakentag);
          },
          p1,
        ),
        (
          'zwei, früherer Haken für beide',
          (u) async {
            await zuZweit(u);
            await u.haken(2026, hakentag);
          },
          gemeinsam,
        ),
        (
          'früherer Haken für beide, eine ohne Einkünfte',
          (u) async {
            await nurMarkus(u);
            await u.haken(2026, hakentag);
          },
          gemeinsam,
        ),
      ]) {
        for (final (ergebnis, vorlaeufig) in <(double?, bool?)?>[
          null,
          (500, false),
          (500, null),
          (300, false),
          (500, true),
          (null, false),
          (null, null),
        ].map((a) => a ?? (double.nan, null))) {
          final ohneArchiv = ergebnis?.isNaN ?? false;
          testWidgets('$lage, Archiv: ${ohneArchiv ? 'keines' : '$ergebnis, $vorlaeufig'}',
              (tester) async {
            final t = Testansicht(tester);
            await t.starte(daten: (u) async {
              await daten(u);
              if (!ohneArchiv) {
                await u.archivjahr(2026, steuer: ergebnis, vorlaeufig: vorlaeufig);
              }
            });
            await t.oeffne(abgabeZuruecknehmen, person: person);
            final alsOffen = teil('wieder als offen.').evaluate().isNotEmpty;
            final alsErledigt = teil('weiter als erledigt.').evaluate().isNotEmpty;
            await t.knopf('Zurücknehmen');
            final gemeldet = teil('wieder offen.').evaluate().isNotEmpty;
            expect(teil('zurückgenommen.'), gemeldet ? findsNothing : findsOneWidget);

            final lagen = [
              for (final l in (await t.erklaerungsjahr(2026)).lagen)
                if (person == gemeinsam || l.schluessel.person == person) l,
            ];
            final offen = lagen.every((l) => l.offen);
            final ausArchiv = lagen.every((l) =>
                l.standquelle == Standquelle.archiv && l.stand == Erklaerungsstand.bescheid);
            expect((alsOffen, gemeldet, alsErledigt), (offen, offen, ausArchiv));
            await t.beende();
          });
        }
      }
    });

    testWidgets('ohne Abgabe gibt es nichts zurückzunehmen', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: allein);
      await t.oeffne(abgabeZuruecknehmen);
      expect(satz('Abgabe zurücknehmen?'), findsNothing);
      expect(teil('Das ließ sich nicht speichern. ('), findsOneWidget);
      await t.beende();
    });

    testWidgets('der frühere Haken für beide übernimmt die Beratung vom Vorjahr',
        (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await zuZweit(u);
        for (final person in [p1, p2]) {
          await u.erklaerung(
            2025,
            person,
            const SteuererklaerungenCompanion(beratung: Value(true)),
          );
        }
        await u.haken(2026, tag(2027, 2, 1));
      });
      await t.oeffne(zeigeAbgabe);
      expect(satz('Mit Beratung'), findsOneWidget);
      await t.knopf('Speichern');
      for (final person in [p1, p2]) {
        final z = (await t.zeile(person))!;
        expect((z.abgegebenAm, z.beratung), (tag(2027, 2, 1), true));
      }
      await t.beende();
    });

    testWidgets('beim früheren Haken nennt er nur, wer die Abgabe bekommt', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await u.namen();
        await u.einstellungForm(Steuerform.unverheiratet);
        await u.lohn(2026, p1);
        await u.haken(2026, tag(2027, 2, 1));
      });
      await t.oeffne(zeigeAbgabe);
      expect(satz('Gilt für Markus.'), findsOneWidget);
      await t.knopf('Speichern');
      expect((await t.zeile(p1))!.abgegebenAm, tag(2027, 2, 1));
      expect((await t.zeile(p2))?.abgegebenAm, isNull);
      await t.beende();
    });

    for (final eigene in [null, false, true]) {
      testWidgets('wer die Abgabe nicht bekommt, behält Beratung und Frist, eigene: $eigene',
          (tester) async {
        final t = Testansicht(tester);
        await t.starte(daten: (u) async {
          await u.namen();
          await u.einstellungForm(Steuerform.unverheiratet);
          await u.lohn(2026, p1);
          await u.lohn(2027, p1);
          await u.lohn(2027, p2);
          await u.erklaerung(
            2027,
            p2,
            const SteuererklaerungenCompanion(abgabepflicht: Value('pflicht')),
          );
          if (eigene != null) {
            await u.erklaerung(2026, p2, SteuererklaerungenCompanion(beratung: Value(eigene)));
          }
          await u.haken(2026, tag(2027, 2, 1));
        }, stichtag: tag(2028, 3, 1));
        Future<(DateTime?, bool)> petra() async {
          final l = (await t.erklaerungsjahr(2027)).lagen.last;
          expect(l.schluessel.person, p2);
          return (l.frist, l.beratung);
        }

        final vorher = await petra();
        await t.oeffne(zeigeAbgabe);
        expect(satz('Gilt für Markus.'), findsOneWidget);
        // Vorbelegt ist, was für Markus gilt.
        expect(satz('Selbst'), findsOneWidget);
        expect(teil('verschieden – bleibt so'), findsNothing);
        await t.waehle<bool>('Erstellt', 'Mit Beratung');
        await t.knopf('Speichern');
        expect((await t.zeile(p1))!.beratung, isTrue);
        expect((await t.zeile(p2))?.beratung, eigene);
        expect(await petra(), vorher);
        await t.beende();
      });
    }

    testWidgets('gilt für beide Verschiedenes, bleibt es ohne Auswahl so', (tester) async {
      final t = Testansicht(tester);
      await t.starte(fenster: const Size(1100, 700), daten: (u) async {
        await zuZweit(u);
        await u.erklaerung(
          2026,
          p2,
          SteuererklaerungenCompanion(
            beratung: const Value(true),
            abgabepflicht: const Value('pflicht'),
            fristAbweichend: Value(tag(2027, 9, 30)),
          ),
        );
        await u.haken(2026, tag(2027, 2, 1));
      });
      await t.oeffne(zeigeAbgabe);
      expect(satz('Bei beiden verschieden – bleibt so, bis du wählst.'), findsOneWidget);
      await t.knopf('Speichern');
      expect((await t.zeile(p1))!.beratung, isFalse);
      final z = (await t.zeile(p2))!;
      expect(
        (z.beratung, z.abgabepflicht, z.fristAbweichend),
        (true, 'pflicht', tag(2027, 9, 30)),
      );
      await t.beende();
    });

    testWidgets('auch bei langen Namen ist ganz zu lesen, dass „Erstellt“ verschieden ist',
        (tester) async {
      final t = Testansicht(tester);
      await t.starte(fenster: const Size(1100, 700), daten: (u) async {
        await zuZweit(u);
        for (final (rolle, name) in [
          ('Person 1', 'Markus mit einem sehr langen Namen'),
          ('Person 2', 'Petra mit einem noch längeren Namen'),
        ]) {
          await (u.db.update(u.db.personen)..where((p) => p.person.equals(rolle)))
              .write(PersonenCompanion(name: Value(name)));
        }
        await u.erklaerung(2026, p2, const SteuererklaerungenCompanion(beratung: Value(true)));
        await u.haken(2026, tag(2027, 2, 1));
      });
      await t.oeffne(zeigeAbgabe);
      final hilfe = teil('verschieden – bleibt so, bis du wählst.');
      expect(hilfe, findsOneWidget);
      expect(tester.renderObject<RenderParagraph>(hilfe).didExceedMaxLines, isFalse);
      await t.beende();
    });

    testWidgets('scheitert der frühere Haken, bleibt auch die Beratung unverändert',
        (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await zuZweit(u);
        await u.haken(2026, tag(2027, 2, 1));
      });
      await t.oeffne(zeigeAbgabe);
      await t.waehle<bool>('Erstellt', 'Mit Beratung');
      await t.sperre('erledigte_termine');
      await t.knopf('Speichern');
      expect(teil('Die Abgabe ließ sich nicht speichern. ('), findsOneWidget);
      expect(t.dialogOffen, isTrue);
      expect((await t.zeile(p1))?.beratung, isNull);
      expect((await t.zeile(p2))?.beratung, isNull);
      expect(await t.haken(), hasLength(1));
      await t.beende();
    });

    testWidgets('mit festgehaltenem Haushalt nennt der Satz nur die Schätzung', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await u.namen();
        await u.einstellungForm(Steuerform.zusammen);
        await u.lohn(2026, p1, vorlaeufig: true);
        await u.lohn(2026, p2, brutto: 30000, steuer: 6000, vorlaeufig: true);
        await u.haushalt(2026, 'zusammen');
      });
      final wert = await t.schaetzung();
      final text = wert < 0 ? 'Nachzahlung ${euro(-wert)}' : 'Erstattung ${euro(wert)}';
      await t.oeffne(zeigeAbgabe);
      expect(
        satz('Festgehalten wird die Schätzung von heute ($text), damit du sie später mit dem '
            'Bescheid vergleichen kannst.'),
        findsOneWidget,
      );
      expect(
        satz('Der Arbeitslohn von Markus und Petra ist noch vorläufig. Trag am besten zuerst '
            'die Werte der Lohnsteuerbescheinigung ein.'),
        findsOneWidget,
      );
      await t.beende();
    });

    for (final (festgehalten, text) in [
      (
        false,
        'Festgehalten werden die Haushaltsangaben für 2026. Eine Schätzung gibt es für diese '
            'Erklärung nicht.',
      ),
      (true, 'Eine Schätzung gibt es für diese Erklärung nicht.'),
    ]) {
      testWidgets('zählt die Erklärung nicht, Haushalt festgehalten: $festgehalten',
          (tester) async {
        final t = Testansicht(tester);
        await t.starte(daten: (u) async {
          await u.namen();
          await u.einstellungForm(Steuerform.unverheiratet);
          await u.lohn(2026, p1);
          if (festgehalten) await u.haushalt(2026, 'unverheiratet');
        });
        await t.oeffne(zeigeAbgabe, person: p2);
        expect(satz(text), findsOneWidget);
        await t.knopf('Abgabe eintragen');
        final z = (await t.zeile(p2))!;
        expect((z.abgegebenAm, z.schaetzungErgebnis), (tag(2027, 6, 1), null));
        await t.beende();
      });
    }

    testWidgets('„Rückgängig“ sagt, dass § 35a-Beträge bleiben', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.abrechnung(haushaltsnah: 500.4, zugang: tag(2026, 9, 1));
      });
      await t.oeffne(zeigeAbgabe);
      await t.knopf('Abgabe eintragen');
      await t.tippe(satz('Rückgängig'));
      expect(
        satz('Die Steuererklärung 2026 ist wieder offen. Festgehaltene Beträge aus der '
            'Nebenkostenabrechnung bleiben.'),
        findsOneWidget,
      );
      expect(await t.lies(() => t.db.select(t.db.steuerbelege).get()), hasLength(1));
      await t.beende();
    });

    testWidgets('nach „Keine Erklärung“ fragt die Abgabe nach dem Jahresabschluss',
        (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.archivjahr(2026, steuer: 111, vorlaeufig: false);
        await u.erklaerung(
          2026,
          gemeinsam,
          SteuererklaerungenCompanion(keineErklaerungAm: Value(tag(2027, 2, 1))),
        );
      });
      await t.oeffne(zeigeAbgabe);
      await t.knopf('Abgabe eintragen');
      expect(satz('Ergebnis im Jahresabschluss ersetzen?'), findsOneWidget);
      await t.textknopf('Abbrechen');
      expect(t.dialogOffen, isTrue);
      expect((await t.zeile())!.abgegebenAm, isNull);
      await t.knopf('Abgabe eintragen');
      await t.textknopf('So lassen');
      final z = (await t.zeile())!;
      expect((z.abgegebenAm, z.keineErklaerungAm), (tag(2027, 6, 1), null));
      expect(z.schaetzungErgebnis, isNotNull);
      expect((await t.archiv()).steuerErgebnis, 111);
      await t.beende();
    });

    testWidgets('nennt vorläufigen Lohn und § 35a-Beträge', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.lohn(2026, p1, vorlaeufig: true);
        await u.abrechnung(haushaltsnah: 500.4);
      });
      await t.oeffne(zeigeAbgabe);
      expect(
        satz('Der Arbeitslohn von Markus ist noch vorläufig. Trag am besten zuerst die Werte '
            'der Lohnsteuerbescheinigung ein.'),
        findsOneWidget,
      );
      expect(
        satz('Zu deiner Nebenkostenabrechnung fehlt „Abrechnung erhalten am“. Ihre § '
            '35a-Beträge (500,40 €) zählen in keinem Steuerjahr. Gehören sie zu 2026, halte sie '
            'vorher in „Zähler & Nebenkosten“ fest.'),
        findsOneWidget,
      );
      await t.beende();
    });

    testWidgets('hält die Beträge aller Abrechnungen des Jahres fest, beim zweiten Mal nichts',
        (tester) async {
      final t = Testansicht(tester);
      await t.starte(stichtag: tag(2028, 3, 1), daten: (u) async {
        await allein(u);
        await u.lohn(2027, p1);
        await ladeVierAbrechnungen(u.db);
      });
      await t.oeffne(zeigeAbgabe, jahr: 2027);
      expect(
        teil('§ 35a-Beträge aus 2 Abrechnungen (244,04 €) bleiben als Belege für 2027 stehen.'),
        findsOneWidget,
      );
      expect(find.textContaining('§ 35a'), findsNothing, reason: 'am Zeilenende trennbar');
      await t.knopf('Abgabe eintragen');
      Future<List<(String?, double, int?)>> belege() async => [
            for (final b in await t.lies(() => t.db.select(t.db.steuerbelege).get()))
              (b.herkunft, b.betrag, b.steuerjahr),
          ];
      final erste = await belege();
      expect([for (final (_, betrag, _) in erste) betrag], unorderedEquals([180.0, 64.04]));
      expect([for (final (_, _, jahr) in erste) jahr], everyElement(2027));
      final eckdaten = await t.lies(() => t.db.select(t.db.nebenkosteneckdaten).get());
      expect(
        {for (final e in eckdaten) if (e.paragraf35aFestgehaltenAm != null) e.id},
        {3, 4},
      );

      await t.oeffne(abgabeZuruecknehmen, jahr: 2027);
      expect(satz('Festgehaltene § 35a-Beträge aus 2 Abrechnungen bleiben.'), findsOneWidget);
      await t.textknopf('Abbrechen');
      await t.oeffne(zeigeAbgabe, jahr: 2027);
      expect(teil('§ 35a-Beträge aus'), findsNothing);
      await t.knopf('Speichern');
      expect(await belege(), erste);
      await t.beende();
    });

    testWidgets('je Abrechnung ohne Tag steht ein Satz da, ab vier einer für alle',
        (tester) async {
      for (final anzahl in [2, 4]) {
        final t = Testansicht(tester);
        await t.starte(fenster: const Size(1100, 700), daten: (u) async {
          await allein(u);
          for (var i = 0; i < anzahl; i++) {
            await u.abrechnung(haushaltsnah: 100, jahr: 2025 - i);
          }
        });
        await t.oeffne(zeigeAbgabe);
        expect(
          teil('Zu „Betriebs- und Heizkosten 2025“ fehlt „Abrechnung erhalten am“.'),
          anzahl == 2 ? findsOneWidget : findsNothing,
        );
        expect(
          satz('Zu 4 Abrechnungen fehlt „Abrechnung erhalten am“ oder „Beschluss am“. Ihre § '
              '35a-Beträge (400,00 €) zählen in keinem Steuerjahr. Gehören sie zu 2026, halte '
              'sie vorher in „Zähler & Nebenkosten“ fest.'),
          anzahl == 4 ? findsOneWidget : findsNothing,
        );
        expect(find.textContaining('§\u00A035a'), anzahl == 4 ? findsOneWidget : findsNWidgets(2));
        expect(find.textContaining('§ 35a'), findsNothing, reason: 'am Zeilenende trennbar');
        await t.beende();
      }
    });

    testWidgets('hält § 35a-Beträge des Jahres mit fest und sagt es', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.abrechnung(haushaltsnah: 500.4, zugang: tag(2026, 9, 1));
      });
      await t.oeffne(zeigeAbgabe);
      expect(
        teil('Auch die § 35a-Beträge deiner Nebenkostenabrechnung (500,40 €) '
            'bleiben dann als Belege für 2026 stehen.'),
        findsOneWidget,
      );
      expect(find.textContaining('§ 35a'), findsNothing, reason: 'am Zeilenende trennbar');
      await t.knopf('Abgabe eintragen');
      final belege = await t.lies(() => t.db.select(t.db.steuerbelege).get());
      expect(belege.single.steuerjahr, 2026);
      await t.oeffne(abgabeZuruecknehmen);
      expect(
        satz('Festgehaltene Beträge aus der Nebenkostenabrechnung bleiben.'),
        findsOneWidget,
      );
      await t.beende();
    });

    testWidgets('ohne Schätzung wird die Abgabe trotzdem gespeichert', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: allein, dazu: [nichtRechenbar]);
      await t.oeffne(zeigeAbgabe);
      expect(
        satz('Die Schätzung für 2026 lässt sich gerade nicht berechnen. Die Abgabe wird '
            'trotzdem gespeichert, ein Vergleich mit dem Bescheid ist dann nicht möglich.'),
        findsOneWidget,
      );
      expect(teil('Festgehalten'), findsNothing);
      await t.knopf('Abgabe eintragen');
      final z = (await t.zeile())!;
      expect((z.abgegebenAm, z.schaetzungAm), (tag(2027, 6, 1), null));
      await t.beende();
    });

    testWidgets('scheitert das Schreiben, bleibt der Dialog offen', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: allein, fenster: const Size(1100, 700));
      await t.oeffne(zeigeAbgabe);
      await t.sperre('steuererklaerungen');
      await t.knopf('Abgabe eintragen');
      expect(t.dialogOffen, isTrue);
      expect(teil('Die Abgabe ließ sich nicht speichern. ('), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(await t.haushalte(), isEmpty);
      await t.beende();
    });

    testWidgets('mit dem nächsten Versuch verschwindet der alte Fehler', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.archivjahr(2026, steuer: 111, vorlaeufig: false);
        await u.erklaerung(
          2026,
          gemeinsam,
          SteuererklaerungenCompanion(keineErklaerungAm: Value(tag(2027, 2, 1))),
        );
      });
      await t.oeffne(zeigeAbgabe);
      await t.sperre('steuererklaerungen');
      await t.knopf('Abgabe eintragen');
      if (satz('Ergebnis im Jahresabschluss ersetzen?').evaluate().isNotEmpty) {
        await t.textknopf('So lassen');
      }
      expect(teil('Die Abgabe ließ sich nicht speichern. ('), findsOneWidget);

      await t.freigeben();
      await t.knopf('Abgabe eintragen');
      expect(satz('Ergebnis im Jahresabschluss ersetzen?'), findsOneWidget);
      await t.textknopf('Abbrechen');
      expect(t.dialogOffen, isTrue);
      expect(teil('Die Abgabe ließ sich nicht speichern. ('), findsNothing);
      await t.beende();
    });

    testWidgets('ohne Schätzung ist nur beim früheren Haken vom Abhaken die Rede', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await u.namen();
        await u.einstellungForm(Steuerform.unverheiratet);
        await u.lohn(2026, p1);
      });
      // Petras Erklärung zählt nicht mit, abgehakt wurde nichts.
      await t.oeffne(zeigeAbgabe, person: p2);
      await t.knopf('Abgabe eintragen');
      await t.oeffne(zeigeAbgabe, person: p2);
      expect(satz('Zu dieser Erklärung ist keine Schätzung festgehalten.'), findsOneWidget);
      expect(teil('Beim Abhaken'), findsNothing);
      await t.beende();
    });

    for (final (wo, beschaedige) in <(String, Future<void> Function(Steuerumgebung u))>[
      (
        'in der festgehaltenen Schätzung',
        (u) => u.db.update(u.db.steuererklaerungen).write(
              const SteuererklaerungenCompanion(schaetzungErgebnis: Value(double.infinity)),
            ),
      ),
      (
        'als Ergebnis im Jahresabschluss',
        (u) => u.archivjahr(2026, steuer: double.infinity, vorlaeufig: false),
      ),
      (
        'als Schätzung im Jahresabschluss',
        (u) => u.archivjahr(2026, steuer: 5, vorlaeufig: true, schaetzung: double.infinity),
      ),
    ]) {
      final bescheid = SteuererklaerungenCompanion(
        bescheidVom: Value(tag(2027, 5, 5)),
        bescheidErgebnis: const Value(300),
      );
      final ohne = SteuererklaerungenCompanion(keineErklaerungAm: Value(tag(2027, 3, 12)));
      for (final (was, oeffner, erklaerung) in <(String, Oeffner, SteuererklaerungenCompanion)>[
        ('Abgabe bearbeiten', zeigeAbgabe, abgegeben()),
        ('Bescheid eintragen', zeigeBescheid, abgegeben()),
        ('Frist und Abgabepflicht', zeigeFristUndPflicht, abgegeben()),
        ('Abgabe zurücknehmen', abgabeZuruecknehmen, abgegeben()),
        ('Bescheid entfernen', bescheidEntfernen, bescheid),
        // Ohne einen Stand; die Zeile gibt es trotzdem.
        (
          'keine Erklärung festlegen',
          keineErklaerungFestlegen,
          const SteuererklaerungenCompanion(notiz: Value('')),
        ),
        ('keine Erklärung zurücknehmen', keineErklaerungZuruecknehmen, ohne),
      ]) {
        testWidgets('ein beschädigter Betrag $wo wird gemeldet: $was öffnet nicht',
            (tester) async {
          final t = Testansicht(tester);
          await t.starte(daten: (u) async {
            await allein(u);
            await u.erklaerung(2026, gemeinsam, erklaerung);
            await beschaedige(u);
          });
          final vorher = await t.zeile();
          expect(vorher, isNotNull);
          await t.oeffne(oeffner);
          expect(tester.takeException(), isNull);
          expect(find.byType(ErrorWidget), findsNothing);
          expect(t.dialogOffen, isFalse);
          expect(find.byType(AlertDialog), findsNothing);
          expect(teil('Die Angaben zu 2026 lassen sich gerade nicht lesen. ('), findsOneWidget);
          expect(await t.zeile(), vorher);
          await t.beende();
        });
      }
    }

    testWidgets('inzwischen anderswo eingetragen: Der Dialog sagt es', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: allein);
      await t.oeffne(zeigeAbgabe);
      await t.lies(() => t.u.erklaerung(2026, gemeinsam, abgegeben()));
      await tester.pumpAndSettle();
      await t.knopf('Abgabe eintragen');
      expect(
        satz('Diese Erklärung wurde inzwischen geändert. Schließ den Dialog und öffne ihn '
            'neu.'),
        findsOneWidget,
      );
      expect((await t.zeile())!.notiz, 'Az. 1');
      await t.beende();
    });

    testWidgets('hält jeden Wert der Schätzung in seinem eigenen Feld fest', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.person(p1, const PersonenCompanion(kirchensteuer: Value(true)));
        await u.lohn(2026, p1, brutto: 150000, steuer: 40000, vorlaeufig: true);
        await u.db.into(u.db.steuerjahre).insert(SteuerjahreCompanion.insert(
              steuerjahr: const Value(2026),
              kapitalertraege: const Value(5000),
              kapitalertragsteuer: const Value(700),
            ));
      });
      final s = (await t.erklaerungsjahr(2026)).lagen.single.schaetzung;
      final werte = [
        s.erstattung,
        s.zuVersteuerndesEinkommen,
        s.festzusetzendeSteuer,
        s.solidaritaetszuschlag,
        s.kirchensteuer,
        s.abgeltungsteuer,
        s.bereitsGezahlt,
      ];
      // Nur lauter verschiedene Werte zeigen eine Verwechslung.
      expect({...werte, 0}, hasLength(8));
      await t.oeffne(zeigeAbgabe);
      await t.knopf('Abgabe eintragen');
      final z = (await t.zeile())!;
      expect(
        [
          z.schaetzungErgebnis,
          z.schaetzungZve,
          z.schaetzungEinkommensteuer,
          z.schaetzungSoli,
          z.schaetzungKirchensteuer,
          z.schaetzungAbgeltungsteuer,
          z.schaetzungBereitsGezahlt,
        ],
        [for (final wert in werte) closeTo(wert, 0.005)],
      );
      expect((z.schaetzungAm, z.schaetzungVorlaeufig), (tag(2027, 6, 1), true));
      await t.beende();
    });

    for (final (antwort, betrag) in [('Zurücksetzen', null), ('So lassen', 111.0)]) {
      testWidgets('nach „$antwort“ im Jahresabschluss '
          '${betrag == null ? 'gibt es kein „Rückgängig“' : 'bleibt „Rückgängig“'}',
          (tester) async {
        final t = Testansicht(tester);
        await t.starte(daten: (u) async {
          await allein(u);
          await u.archivjahr(2026, steuer: 111, vorlaeufig: false);
          await u.erklaerung(
            2026,
            gemeinsam,
            SteuererklaerungenCompanion(keineErklaerungAm: Value(tag(2027, 2, 1))),
          );
        });
        await t.oeffne(zeigeAbgabe);
        await t.knopf('Abgabe eintragen');
        await t.tippe(
          find.descendant(of: find.byType(AlertDialog), matching: find.text(antwort)),
        );
        expect(satz('Die Abgabe der Steuererklärung 2026 ist eingetragen.'), findsOneWidget);
        expect(satz('Rückgängig'), betrag == null ? findsNothing : findsOneWidget);
        final danach = await t.archiv();
        if (betrag == null) {
          expect((danach.steuerErgebnis, danach.steuerVorlaeufig), isNot((111, false)));
        } else {
          expect((danach.steuerErgebnis, danach.steuerVorlaeufig), (betrag, false));
        }
        await t.beende();
      });
    }

    testWidgets('kündigt keine § 35a-Belege an, wenn die Abrechnung in einem anderen Jahr zuging',
        (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.abrechnung(haushaltsnah: 500.4, zugang: tag(2027, 5, 1));
      });
      await t.oeffne(zeigeAbgabe);
      expect(teil('Festgehalten werden die Schätzung von heute'), findsOneWidget);
      expect(teil('§ 35a'), findsNothing);
      await t.knopf('Abgabe eintragen');
      expect((await t.zeile())!.abgegebenAm, isNotNull);
      expect(await t.lies(() => t.db.select(t.db.steuerbelege).get()), isEmpty);
      await t.beende();
    });

    for (final rueckgaengig in [false, true]) {
      testWidgets('nennt beim Zurücknehmen keine § 35a-Beträge eines anderen Jahres, '
          'über „Rückgängig“: $rueckgaengig', (tester) async {
        final t = Testansicht(tester);
        await t.starte(daten: (u) async {
          await allein(u);
          await u.abrechnung(haushaltsnah: 500.4, zugang: tag(2026, 9, 1));
        });
        await t.oeffne(zeigeAbgabe);
        await t.knopf('Abgabe eintragen');
        await t.lies(() => t.db
            .update(t.db.steuerbelege)
            .write(const SteuerbelegeCompanion(steuerjahr: Value(2025))));
        await tester.pumpAndSettle();
        if (rueckgaengig) {
          await t.tippe(satz('Rückgängig'));
        } else {
          await t.oeffne(abgabeZuruecknehmen);
          expect(satz('Abgabe zurücknehmen?'), findsOneWidget);
          expect(teil('Nebenkostenabrechnung'), findsNothing);
          await t.knopf('Zurücknehmen');
        }
        expect(satz('Die Steuererklärung 2026 ist wieder offen.'), findsOneWidget);
        final belege = await t.lies(() => t.db.select(t.db.steuerbelege).get());
        expect(belege.single.steuerjahr, 2025);
        await t.beende();
      });
    }

    testWidgets('inzwischen anderswo gelöscht: Der Dialog sagt es beim Bearbeiten',
        (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.erklaerung(2026, gemeinsam, abgegeben());
      });
      await t.oeffne(zeigeAbgabe);
      await t.lies(() => t.db.delete(t.db.steuererklaerungen).go());
      await tester.pumpAndSettle();
      await t.knopf('Speichern');
      expect(
        satz('Diese Erklärung wurde inzwischen geändert. Schließ den Dialog und öffne ihn '
            'neu.'),
        findsOneWidget,
      );
      expect(t.dialogOffen, isTrue);
      expect(await t.zeile(), isNull);
      await t.beende();
    });

    testWidgets('nach Mitternacht gilt beim Speichern der neue Tag', (tester) async {
      final t = Testansicht(tester);
      var jetzt = DateTime(2027, 3, 12, 23, 30);
      await t.starte(daten: allein, uhr: () => jetzt);
      await t.oeffne(zeigeAbgabe);
      jetzt = DateTime(2027, 3, 13, 0, 5);
      t.u.container.invalidate(stichtagProvider);
      await tester.pumpAndSettle();
      expect(t.inhalt('Abgegeben am'), '12.03.2027');
      await t.trageEin('Abgegeben am', '13.03.2027');
      await t.knopf('Abgabe eintragen');
      final z = (await t.zeile())!;
      expect((z.abgegebenAm, z.schaetzungAm), (tag(2027, 3, 13), tag(2027, 3, 13)));
      expect((await t.haushalte()).single.festgehaltenAm, tag(2027, 3, 13));
      await t.beende();
    });

    group('offene Vorauszahlungen', () {
      Future<void> pruefe(
        WidgetTester tester, {
        required Future<void> Function(Steuerumgebung u) daten,
        Belegperson person = gemeinsam,
        DateTime? stichtag,
        required String? erwartet,
      }) async {
        final t = Testansicht(tester);
        await t.starte(daten: daten, stichtag: stichtag);
        await t.oeffne(zeigeAbgabe, person: person);
        expect(find.byType(AbgabeDialog), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (erwartet == null) {
          expect(teil('als bezahlt eingetragen'), findsNothing);
        } else {
          expect(satz(erwartet), findsOneWidget);
        }
        await t.beende();
      }

      testWidgets('zwei fehlen in der festgehaltenen Schätzung', (tester) => pruefe(
            tester,
            daten: (u) async {
              await allein(u);
              await u.rate(tag(2026, 3, 10), bezahltAm: tag(2026, 3, 9));
              await u.rate(tag(2026, 9, 10));
              await u.rate(tag(2026, 12, 10));
              await u.rate(tag(2027, 3, 10));
            },
            erwartet: '2 Raten für 2026 (550,00 €) sind nicht als bezahlt eingetragen und fehlen '
                'in der festgehaltenen Schätzung.',
          ));

      testWidgets('eine, und nur die der eigenen Erklärung', (tester) => pruefe(
            tester,
            person: p1,
            daten: (u) async {
              await zuZweit(u);
              await u.rate(tag(2026, 12, 10));
              await u.rate(tag(2026, 12, 10), wer: p2);
              await u.rate(tag(2026, 9, 10), wer: p2);
            },
            erwartet: '1 Rate für 2026 (275,00 €) ist nicht als bezahlt eingetragen und fehlt in '
                'der festgehaltenen Schätzung.',
          ));

      testWidgets('ein beschädigter Betrag lässt die Summe weg', (tester) => pruefe(
            tester,
            daten: (u) async {
              await allein(u);
              await u.rate(tag(2026, 9, 10));
              await u.rate(tag(2026, 12, 10), einkommensteuer: double.infinity);
            },
            erwartet: '2 Raten für 2026 sind nicht als bezahlt eingetragen und fehlen in der '
                'festgehaltenen Schätzung.',
          ));

      for (final (am, erwartet) in [
        (tag(2026, 12, 31), null),
        (
          tag(2027, 1, 1),
          '1 Rate für 2026 (275,00 €) ist nicht als bezahlt eingetragen und fehlt in der '
              'festgehaltenen Schätzung.',
        ),
      ]) {
        testWidgets(
          'am ${datumText(am)} ${erwartet == null ? 'zählt sie noch als geplant' : 'fehlt sie'}',
          (tester) => pruefe(
            tester,
            stichtag: am,
            daten: (u) async {
              await allein(u);
              await u.rate(tag(2026, 12, 10));
            },
            erwartet: erwartet,
          ),
        );
      }

      testWidgets('ist alles bezahlt, steht nichts da', (tester) => pruefe(
            tester,
            daten: (u) async {
              await allein(u);
              await u.rate(tag(2026, 12, 10), bezahltAm: tag(2026, 12, 10));
            },
            erwartet: null,
          ));

      testWidgets('ebenso, wenn die Erklärung in der Schätzung nicht zählt', (tester) => pruefe(
            tester,
            person: p2,
            daten: (u) async {
              await u.namen();
              await u.einstellungForm(Steuerform.unverheiratet);
              await u.lohn(2026, p1);
              await u.rate(tag(2026, 12, 10), wer: p2);
            },
            erwartet: null,
          ));

      testWidgets('und beim Bearbeiten: Der festgehaltene Wert bleibt', (tester) => pruefe(
            tester,
            daten: (u) async {
              await allein(u);
              await u.erklaerung(2026, gemeinsam, abgegeben());
              await u.rate(tag(2026, 12, 10));
            },
            erwartet: null,
          ));
    });

    testWidgets('eine eben bezahlte Vorauszahlung ist in der Schätzung schon enthalten',
        (tester) async {
      final t = Testansicht(tester);
      late int id;
      await t.starte(
        daten: (u) async {
          await allein(u);
          id = await u.rate(tag(2026, 12, 10));
        },
        // Diese Quelle ist langsamer als alle anderen.
        dazu: [
          vorauszahlungenProvider.overrideWith((ref) => ref
                  .watch(vorauszahlungenRepositoryProvider)
                  .beobachte()
                  .asyncMap((zeilen) async {
                for (var i = 0; i < 20; i++) {
                  await Future<void>.delayed(Duration.zero);
                }
                return zeilen;
              })),
        ],
      );
      // Einmal gelesen und dann nicht mehr beobachtet: Die Anbieter kennen noch
      // den alten Stand.
      await t.erklaerungsjahr(2026);
      await t.lies(() => (t.db.update(t.db.steuervorauszahlungen)..where((z) => z.id.equals(id)))
          .write(SteuervorauszahlungenCompanion(bezahltAm: Value(tag(2026, 12, 9)))));
      await t.oeffne(zeigeAbgabe);
      // Schon beim Öffnen: Danach ließe sich sofort speichern.
      final ausgang = tester.widget<AbgabeDialog>(find.byType(AbgabeDialog)).ausgang;
      expect(ausgang.lage!.offeneRaten, isEmpty);
      expect(teil('als bezahlt eingetragen'), findsNothing);
      await t.knopf('Abgabe eintragen');
      expect((await t.zeile())!.schaetzungBereitsGezahlt, 6275);
      await t.beende();
    });
  });

  group('Bescheid', () {
    Future<Testansicht> offen(
      WidgetTester tester, {
      Future<void> Function(Steuerumgebung u)? dazu,
      DateTime? stichtag,
      int jahr = 2026,
      Belegperson person = gemeinsam,
      Size fenster = const Size(1440, 900),
    }) async {
      final t = Testansicht(tester);
      await t.starte(
        stichtag: stichtag,
        fenster: fenster,
        daten: (u) async {
          await (person == gemeinsam ? allein : zuZweit)(u);
          await dazu?.call(u);
        },
      );
      await t.oeffne(zeigeBescheid, jahr: jahr, person: person);
      return t;
    }

    Future<void> nachzahlung(Testansicht t, {String vom = '05.05.2027'}) async {
      await t.trageEin('Bescheid vom', vom);
      await t.waehle<bool>('Ergebnis', 'Nachzahlung');
      await t.trageEin('Betrag', '450');
    }

    Future<void> erstattung(Testansicht t, {String vom = '05.05.2027'}) async {
      await t.trageEin('Bescheid vom', vom);
      await t.trageEin('Betrag', '790');
    }

    Finder uebernehmen(String jahr) =>
        satz('Als einmaligen Posten in den Jahresplan $jahrübernehmen');

    testWidgets('eine Erstattung ist positiv, 0,00 ist erlaubt', (tester) async {
      final t = await offen(tester, person: p1);
      expect(satz('Steuerbescheid 2026 eintragen – Markus'), findsOneWidget);
      expect(
        satz('Mit dem Datum des Bescheids schätzt die App die Einspruchsfrist.'),
        findsOneWidget,
      );
      expect(satz('Zu dieser Erklärung ist keine Schätzung festgehalten.'), findsOneWidget);
      expect(teil('Eine Abgabe ist nicht eingetragen'), findsOneWidget);
      await erstattung(t);
      await t.knopf('Bescheid eintragen');
      expect(satz('Der Bescheid 2026 – Markus ist eingetragen.'), findsOneWidget);
      var z = (await t.zeile(p1))!;
      expect((z.bescheidErgebnis, z.bescheidVom), (790, tag(2027, 5, 5)));
      expect((z.bescheidZve, z.bescheidSoli, z.zahlbarBis), (null, null, null));
      expect(await t.posten(), isEmpty);

      await t.oeffne(zeigeBescheid, person: p1);
      await t.trageEin('Betrag', '0,00');
      await t.knopf('Speichern');
      z = (await t.zeile(p1))!;
      expect(z.bescheidErgebnis, 0);
      await t.beende();
    });

    testWidgets('der Zahltag folgt dem Bescheid und bleibt nach Handeingabe', (tester) async {
      final t = await offen(tester);
      await nachzahlung(t);
      expect(t.inhalt('Zahlbar bis'), '10.06.2027');
      expect(teil('Einspruch voraussichtlich bis 10.06.2027'), findsOneWidget);
      expect(satz(hinweisZahlungTrotzEinspruch), findsOneWidget);

      await t.trageEin('Angekommen am', '07.05.2027');
      expect(t.inhalt('Zahlbar bis'), '10.06.2027');
      expect(satz(hinweisZugangFrueher), findsOneWidget);
      await t.trageEin('Angekommen am', '14.05.2027');
      expect(t.inhalt('Zahlbar bis'), '14.06.2027');

      await t.trageEin('Zahlbar bis', '20.06.2027');
      await t.trageEin('Angekommen am', '');
      expect(t.inhalt('Zahlbar bis'), '20.06.2027');
      await t.knopf('Bescheid eintragen');
      final z = (await t.zeile())!;
      expect((z.bescheidErgebnis, z.zahlbarBis), (-450, tag(2027, 6, 20)));
      await t.beende();
    });

    testWidgets('ein Zugang vor dem berechneten Tag und der berechnete Zahltag bleiben leer',
        (tester) async {
      final t = await offen(tester);
      await nachzahlung(t);
      await t.trageEin('Angekommen am', '07.05.2027');
      await t.knopf('Bescheid eintragen');
      final z = (await t.zeile())!;
      expect((z.zugangAm, z.zahlbarBis), (null, null));
      await t.beende();
    });

    testWidgets('28.12.2026 führt über den Jahreswechsel zum 04.02.2027', (tester) async {
      final t = await offen(tester, jahr: 2025, stichtag: tag(2027, 1, 10));
      expect(
        satz('Pflicht sind Datum und Ergebnis. Für 2025 gibt es keine Schätzung vom Tag der '
            'Abgabe und keine Termine.'),
        findsOneWidget,
      );
      await nachzahlung(t, vom: '28.12.2026');
      expect(t.inhalt('Zahlbar bis'), '04.02.2027');
      await t.beende();
    });

    testWidgets('Hin- und Herwechseln stellt den berechneten Tag wieder her', (tester) async {
      final t = await offen(tester);
      await nachzahlung(t);
      await t.trageEin('Zahlbar bis', '');
      await t.waehle<bool>('Ergebnis', 'Erstattung');
      expect(t.feld('Zahlbar bis'), findsNothing);
      await t.waehle<bool>('Ergebnis', 'Nachzahlung');
      expect(t.inhalt('Zahlbar bis'), '10.06.2027');
      await t.beende();
    });

    testWidgets('prüft jedes Feld mit eigenem Wortlaut', (tester) async {
      final t = await offen(tester);
      Future<void> erwarte(String text) async {
        await t.knopf('Bescheid eintragen');
        expect(satz(text), findsOneWidget, reason: text);
      }

      await erwarte('Bitte ein Datum angeben');
      expect(satz('Betrag angeben, z. B. 180,00'), findsOneWidget);
      await t.trageEin('Betrag', '-5');
      await erwarte('Der Wert darf nicht negativ sein');
      await t.trageEin('Betrag', 'abc');
      await erwarte('Bitte eine Zahl angeben');
      await t.trageEin('Bescheid vom', '31.12.2026');
      await erwarte('Ein Bescheid für 2026 kommt erst nach dem Jahresende');
      await nachzahlung(t);
      await t.trageEin('Angekommen am', '04.05.2027');
      await erwarte('Liegt vor dem Datum des Bescheids');
      await t.trageEin('Angekommen am', '02.06.2027');
      await erwarte('Das Datum liegt in der Zukunft');
      await t.trageEin('Angekommen am', '');
      await t.trageEin('Zahlbar bis', '04.05.2027');
      await erwarte('Liegt vor dem Datum des Bescheids');
      expect(await t.zeile(), isNull);
      await t.beende();
    });

    testWidgets('nach „Speichern“ steht das oberste ungültige Feld im Bild', (tester) async {
      final t = await offen(tester, fenster: const Size(1100, 700));
      await nachzahlung(t);
      await t.tippe(uebernehmen('2027 '));
      await t.trageEin('Bescheid vom', '31.12.2026');
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Bescheid eintragen'));
      final lage = tester
          .state<ScrollableState>(find
              .ancestor(of: t.feld('Bescheid vom'), matching: find.byType(Scrollable))
              .first)
          .position;
      lage.jumpTo(lage.maxScrollExtent);
      await tester.pumpAndSettle();
      final fenster = tester.getRect(find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(SingleChildScrollView),
      ));
      expect(tester.getRect(t.feld('Bescheid vom')).top, lessThan(fenster.top));
      await t.knopf('Bescheid eintragen');
      final fehler = satz('Ein Bescheid für 2026 kommt erst nach dem Jahresende');
      expect(fehler.hitTestable(), findsOneWidget);
      final feld = tester.getRect(t.feld('Bescheid vom'));
      expect(feld.top >= fenster.top && feld.bottom <= fenster.bottom, isTrue);
      expect(await t.zeile(), isNull);
      await t.beende();
    });

    testWidgets('sieben Tage voraus sind ein Hinweis, acht ein Fehler', (tester) async {
      final t = await offen(tester);
      await t.trageEin('Betrag', '1');
      await t.trageEin('Bescheid vom', '08.06.2027');
      expect(satz(hinweisBescheidZukunft), findsOneWidget);
      await t.trageEin('Bescheid vom', '09.06.2027');
      await t.knopf('Bescheid eintragen');
      expect(satz(fehlerBescheidZukunft), findsOneWidget);
      await t.trageEin('Bescheid vom', '08.06.2027');
      await t.knopf('Bescheid eintragen');
      expect((await t.zeile())!.bescheidVom, tag(2027, 6, 8));
      await t.beende();
    });

    testWidgets('auch bei einem sehr großen Bescheid stimmt die Abweichung', (tester) async {
      final t = await offen(
        tester,
        dazu: (u) => u.erklaerung(
          2026,
          gemeinsam,
          abgegeben(schaetzung: 1e16).copyWith(
            bescheidVom: Value(tag(2027, 5, 5)),
            bescheidErgebnis: const Value(1e17),
          ),
        ),
      );
      expect(
        satz('Schätzung bei Abgabe ${euroMitVorzeichen(1e16)} · '
            'Bescheid ${euroMitVorzeichen(1e17)} · Abweichung ${euroMitVorzeichen(9e16)}'),
        findsOneWidget,
      );
      await t.beende();
    });

    testWidgets('vor der Abgabe ist nur ein Hinweis, der Vergleich rechnet mit', (tester) async {
      final t = await offen(
        tester,
        dazu: (u) => u.erklaerung(2026, gemeinsam, abgegeben()),
      );
      expect(satz('Schätzung bei Abgabe +812,40 €'), findsOneWidget);
      expect(satz('geschätzt 41.230,00 €'), findsOneWidget);
      await t.trageEin('Bescheid vom', '01.03.2027');
      expect(satz('Die Abgabe ist erst am 12.03.2027 eingetragen.'), findsOneWidget);
      await t.trageEin('Betrag', '790');
      expect(
        satz('Schätzung bei Abgabe +812,40 € · Bescheid +790,00 € · Abweichung '
            '${euroMitVorzeichen(-22.4)}'),
        findsOneWidget,
      );
      await t.trageEin('Betrag', '812,40');
      expect(teil('· keine Abweichung'), findsOneWidget);
      await t.knopf('Bescheid eintragen');
      expect((await t.zeile())!.bescheidVom, tag(2027, 3, 1));
      await t.beende();
    });

    testWidgets('eine geschätzte Nachzahlung wählt „Nachzahlung“ vor', (tester) async {
      final t = await offen(
        tester,
        dazu: (u) => u.erklaerung(2026, gemeinsam, abgegeben(schaetzung: -120)),
      );
      expect(t.feld('Zahlbar bis'), findsOneWidget);
      expect(t.inhalt('Betrag'), '');
      await t.beende();
    });

    testWidgets('eine Nachzahlung wird auf Wunsch genau ein Posten', (tester) async {
      final t = await offen(tester, person: p1);
      expect(t.kaestchen('Als einmaligen Posten in den Jahresplan übernehmen').onChanged, isNull);
      await nachzahlung(t);
      await t.tippe(uebernehmen('2027 '));
      expect(
        satz('„Steuernachzahlung 2026 – Markus“, fällig am 10.06.2027'),
        findsOneWidget,
      );
      expect(teil('Dann erinnert dich der Posten'), findsOneWidget);
      await t.knopf('Bescheid eintragen');
      expect(
        satz('Der Bescheid 2026 – Markus ist eingetragen und steht im Jahresplan 2027.'),
        findsOneWidget,
      );
      final p = (await t.posten()).single;
      expect(
        (p.name, p.betrag, p.faelligAm, p.bezahltAm, p.quelle),
        (
          'Steuernachzahlung 2026 – Markus',
          -450,
          tag(2027, 6, 10),
          null,
          'Steuerbescheid vom 05.05.2027',
        ),
      );
      expect((await t.zeile(p1))!.abrechnungId, p.id);
      await t.beende();
    });

    testWidgets('ein Zahltag vor dem Planjahr lässt sich nicht übernehmen', (tester) async {
      final t = await offen(tester, jahr: 2024);
      await nachzahlung(t, vom: '05.05.2025');
      expect(t.kaestchen('Als einmaligen Posten in den Jahresplan übernehmen').onChanged, isNull);
      expect(
        satz('2025 liegt vor dem Planjahr 2026 und wird im Jahresplan nicht mehr geführt.'),
        findsOneWidget,
      );
      expect(teil('Schätzung bei'), findsNothing);
      await t.knopf('Bescheid eintragen');
      expect((await t.zeile(gemeinsam, 2024))!.bescheidErgebnis, -450);
      expect(await t.posten(), isEmpty);
      await t.beende();
    });

    testWidgets('„Gutschrift am“ ist Pflicht; vergangen heißt bezahlt', (tester) async {
      final t = await offen(tester);
      await erstattung(t);
      await t.tippe(uebernehmen(''));
      await t.trageEin('Gutschrift am', '20.05.2027');
      expect(satz('Der Posten gilt damit als erledigt.'), findsOneWidget);
      await t.trageEin('Gutschrift am', '');
      await t.knopf('Bescheid eintragen');
      expect(satz('Bitte ein Datum angeben'), findsOneWidget);
      await t.trageEin('Gutschrift am', '04.05.2027');
      await t.knopf('Bescheid eintragen');
      expect(satz('Liegt vor dem Datum des Bescheids'), findsOneWidget);
      await t.trageEin('Gutschrift am', '20.05.2027');
      expect(uebernehmen('2027 '), findsOneWidget);
      await t.knopf('Bescheid eintragen');
      final p = (await t.posten()).single;
      expect(
        (p.name, p.betrag, p.faelligAm, p.bezahltAm),
        ('Steuererstattung 2026', 790, tag(2027, 5, 20), tag(2027, 5, 20)),
      );
      await t.beende();
    });

    testWidgets('eine künftige Gutschrift bleibt offen', (tester) async {
      final t = await offen(tester);
      await erstattung(t);
      await t.tippe(uebernehmen(''));
      await t.trageEin('Gutschrift am', '02.06.2027');
      expect(satz('bestimmt den Monat im Jahresplan'), findsOneWidget);
      await t.knopf('Bescheid eintragen');
      final p = (await t.posten()).single;
      expect((p.faelligAm, p.bezahltAm), (tag(2027, 6, 2), null));
      await t.beende();
    });

    testWidgets('eine Gutschrift vor dem Planjahr meldet das Feld', (tester) async {
      final t = await offen(tester, jahr: 2024);
      await t.trageEin('Bescheid vom', '05.05.2025');
      await t.trageEin('Betrag', '790');
      await t.tippe(uebernehmen(''));
      await t.trageEin('Gutschrift am', '20.05.2025');
      await t.knopf('Bescheid eintragen');
      expect(
        satz('2025 liegt vor dem Planjahr 2026 und wird im Jahresplan nicht mehr geführt.'),
        findsOneWidget,
      );
      expect(t.dialogOffen, isTrue);
      expect(await t.posten(), isEmpty);
      await t.beende();
    });

    testWidgets('nennt einen ähnlichen Posten und verwendet ihn', (tester) async {
      final t = await offen(tester, dazu: (u) => lege(u, -400, faelligAm: tag(2027, 6, 30)));
      await nachzahlung(t);
      await t.tippe(uebernehmen('2027 '));
      expect(
        satz('Im Jahresplan steht schon „Steuernachzahlung 2026“ über '
            '${euroMitVorzeichen(-400)}, fällig am 30.06.2027.'),
        findsOneWidget,
      );
      const anpassen = 'Betrag und Fälligkeit an den Bescheid anpassen';
      expect(t.kaestchen(anpassen).value, isTrue);
      await t.tippe(satz(anpassen));
      expect(
        satz('Der Termin „Steuernachzahlung 2026“ bleibt dann zusätzlich stehen.'),
        findsOneWidget,
      );
      await t.tippe(satz(anpassen));
      await t.knopf('Bescheid eintragen');
      final p = (await t.posten()).single;
      expect((p.betrag, p.faelligAm), (-450, tag(2027, 6, 10)));
      expect((await t.zeile())!.abrechnungId, p.id);
      await t.beende();
    });

    testWidgets('unter mehreren ähnlichen Posten nennt er den mit dem Betrag des Bescheids',
        (tester) async {
      late int passend;
      final t = await offen(tester, dazu: (u) async {
        await lege(u, -400, name: 'Steuer 2026 alt', faelligAm: tag(2027, 6, 1));
        passend = await lege(u, -450, faelligAm: tag(2027, 9, 30));
      });
      await nachzahlung(t);
      await t.tippe(uebernehmen('2027 '));
      expect(
        satz('Im Jahresplan steht schon „Steuernachzahlung 2026“ über '
            '${euroMitVorzeichen(-450)}, fällig am 30.09.2027.'),
        findsOneWidget,
      );
      await t.knopf('Bescheid eintragen');
      expect((await t.zeile())!.abrechnungId, passend);
      expect(await t.posten(), hasLength(2));
      await t.beende();
    });

    for (final (betrag, anpassen) in [(-450.0, true), (-450.0, false), (-400.0, false)]) {
      testWidgets('ein passender Posten, der im Jahresplan nicht zählt, über '
          '${euro(-betrag)}, angepasst: $anpassen', (tester) async {
        final t = await offen(
          tester,
          dazu: (u) => lege(u, betrag, faelligAm: tag(2027, 6, 10), beruecksichtigen: false),
        );
        await nachzahlung(t);
        await t.tippe(uebernehmen('2027 '));
        const text = 'Betrag und Fälligkeit an den Bescheid anpassen';
        expect(t.kaestchen(text).value, isTrue);
        if (!anpassen) await t.tippe(satz(text));
        await t.knopf('Bescheid eintragen');
        expect(
          satz(anpassen
              ? 'Der Bescheid 2026 ist eingetragen und steht im Jahresplan 2027.'
              : 'Der Bescheid 2026 ist eingetragen.'),
          findsOneWidget,
        );
        final p = (await t.posten()).single;
        expect(
          (p.betrag, p.faelligAm, p.beruecksichtigen),
          (betrag, tag(2027, 6, 10), anpassen),
        );
        expect((await t.zeile())!.abrechnungId, p.id);
        await t.beende();
      });
    }

    testWidgets('ein ähnlicher Posten vor dem Planjahr wird bei Erstattung nicht genannt',
        (tester) async {
      final t = await offen(
        tester,
        jahr: 2024,
        dazu: (u) => lege(u, 790, name: 'Steuererstattung 2024', faelligAm: tag(2025, 6, 1)),
      );
      await erstattung(t, vom: '05.05.2025');
      await t.tippe(uebernehmen(''));
      expect(teil('Im Jahresplan steht schon'), findsNothing);
      await t.trageEin('Gutschrift am', '01.06.2025');
      expect(uebernehmen(''), findsOneWidget);
      await t.knopf('Bescheid eintragen');
      expect(t.dialogOffen, isTrue);
      await t.tippe(uebernehmen(''));
      await t.knopf('Bescheid eintragen');
      expect(satz('Der Bescheid 2024 ist eingetragen.'), findsOneWidget);
      expect((await t.zeile(gemeinsam, 2024))!.abrechnungId, isNull);
      expect(await t.posten(), hasLength(1));
      await t.beende();
    });

    for (final bezahlt in [false, true]) {
      testWidgets('ein unverändert verwendeter Posten nennt sein Jahr, bezahlt: $bezahlt',
          (tester) async {
        final t = await offen(
          tester,
          stichtag: tag(2028, 1, 10),
          dazu: (u) => lege(
            u,
            -450,
            faelligAm: tag(2027, 12, 20),
            bezahltAm: bezahlt ? tag(2027, 12, 20) : null,
          ),
        );
        await nachzahlung(t, vom: '10.12.2027');
        await t.tippe(uebernehmen('2028 '));
        const anpassen = 'Betrag und Fälligkeit an den Bescheid anpassen';
        if (bezahlt) {
          expect(satz(anpassen), findsNothing);
        } else {
          expect(uebernehmen('2028 '), findsOneWidget);
          await t.tippe(satz(anpassen));
        }
        expect(uebernehmen('2027 '), findsOneWidget);
        await t.knopf('Bescheid eintragen');
        expect(
          satz('Der Bescheid 2026 ist eingetragen und steht im Jahresplan 2027.'),
          findsOneWidget,
        );
        expect((await t.posten()).single.faelligAm, tag(2027, 12, 20));
        await t.beende();
      });
    }

    testWidgets('ein vor dem Planjahr bezahlter Posten wird nur verknüpft', (tester) async {
      final t = await offen(
        tester,
        jahr: 2024,
        stichtag: tag(2026, 1, 5),
        dazu: (u) => lege(
          u,
          -450,
          name: 'Steuernachzahlung 2024',
          faelligAm: tag(2025, 12, 20),
          bezahltAm: tag(2025, 12, 20),
        ),
      );
      await nachzahlung(t, vom: '03.12.2025');
      await t.tippe(uebernehmen('2026 '));
      expect(uebernehmen(''), findsOneWidget);
      await t.knopf('Bescheid eintragen');
      expect(satz('Der Bescheid 2024 ist eingetragen.'), findsOneWidget);
      expect((await t.zeile(gemeinsam, 2024))!.abrechnungId, (await t.posten()).single.id);
      await t.beende();
    });

    testWidgets('über 0 € gibt es keinen Zahltag', (tester) async {
      final t = await offen(tester);
      await nachzahlung(t);
      await t.trageEin('Zahlbar bis', '01.05.2027');
      await t.trageEin('Betrag', '');
      expect(t.feld('Zahlbar bis'), findsOneWidget);
      await t.trageEin('Betrag', '0,00');
      expect(t.feld('Zahlbar bis'), findsNothing);
      expect(satz(hinweisZahlungTrotzEinspruch), findsNothing);
      // Der Tag im ausgeblendeten Feld hält das Speichern nicht auf.
      await t.knopf('Bescheid eintragen');
      final z = (await t.zeile())!;
      expect((z.bescheidErgebnis, z.zahlbarBis), (0, null));
      await t.beende();
    });

    testWidgets('ein überschrittener Zahltag erinnert ans Abhaken', (tester) async {
      final t = await offen(tester, stichtag: tag(2027, 6, 11));
      await nachzahlung(t);
      await t.tippe(uebernehmen('2027 '));
      expect(
        satz('Hast du schon gezahlt, hak den Posten danach im Jahresplan ab.'),
        findsOneWidget,
      );
      expect(teil('Dann erinnert dich der Posten'), findsNothing);
      await t.beende();
    });

    testWidgets('eine zu große Zahl meldet das Feld', (tester) async {
      final t = await offen(tester);
      await erstattung(t);
      const felder = [
        'Betrag',
        'Zu versteuerndes Einkommen',
        'Einkommensteuer',
        'Solidaritätszuschlag',
        'Kirchensteuer',
      ];
      for (final zahl in ['1${'0' * 15}', '9' * 20, '9' * 308, '9' * 320]) {
        for (final feld in felder) {
          await t.trageEin(feld, zahl);
        }
        await t.knopf('Bescheid eintragen');
        for (final feld in felder) {
          expect(
            find.descendant(of: t.feld(feld), matching: satz('Die Zahl ist zu groß')),
            findsOneWidget,
            reason: '$feld, ${zahl.length} Stellen',
          );
        }
      }
      expect(teil('ließ sich nicht speichern'), findsNothing);
      expect(await t.zeile(), isNull);

      for (final feld in felder) {
        await t.trageEin(feld, '999.999.999.999.999');
      }
      await t.knopf('Bescheid eintragen');
      final zeile = (await t.zeile())!;
      expect(
        (zeile.bescheidErgebnis, zeile.bescheidEinkommensteuer),
        (999999999999999, 999999999999999),
      );
      await t.beende();
    });

    testWidgets('ohne Abgabe vergleicht er mit der Schätzung beim Jahresabschluss',
        (tester) async {
      final t = await offen(tester, dazu: (u) async {
        await u.archivjahr(2026, steuer: 820, vorlaeufig: true, schaetzung: 820);
        await u.db.update(u.db.jahre).write(
              JahreCompanion(abgeschlossenAm: Value(tag(2027, 1, 5))),
            );
      });
      expect(satz('Schätzung beim Jahresabschluss +820,00 €'), findsOneWidget);
      await t.beende();
    });

    testWidgets('ein Zahltag vor dem Planjahr verschiebt den Posten nicht', (tester) async {
      final t = await offen(tester, jahr: 2024, stichtag: tag(2026, 1, 5), dazu: (u) async {
        final id = await lege(
          u,
          -450,
          name: 'Steuernachzahlung 2024',
          faelligAm: tag(2026, 1, 8),
          quelle: 'Steuerbescheid vom 03.12.2025',
        );
        await u.bescheid(2024, gemeinsam, -450, vom: tag(2025, 12, 3), postenId: id);
      });
      await t.trageEin('Bescheid vom', '05.05.2025');
      final kaestchen = t.kaestchen('Einmaligen Posten im Jahresplan mit ändern');
      expect((kaestchen.value, kaestchen.onChanged), (false, null));
      expect(
        satz('2025 liegt vor dem Planjahr 2026 und wird im Jahresplan nicht mehr geführt.'),
        findsOneWidget,
      );
      await t.knopf('Speichern');
      expect((await t.zeile(gemeinsam, 2024))!.bescheidVom, tag(2025, 5, 5));
      expect((await t.posten()).single.faelligAm, tag(2026, 1, 8));
      await t.beende();
    });

    for (final (quelle, danach) in [
      (vomBescheid, 'Steuerbescheid vom 12.05.2027'),
      ('von Hand', 'von Hand'),
    ]) {
      testWidgets('ein neues Bescheiddatum führt die Quelle „$quelle“ nach', (tester) async {
        final t = await offen(tester, dazu: (u) async {
          final id = await lege(
            u,
            790,
            name: 'Geld vom Finanzamt',
            faelligAm: tag(2027, 6, 20),
            quelle: quelle,
          );
          await u.bescheid(2026, gemeinsam, 790, postenId: id);
        });
        await t.trageEin('Bescheid vom', '12.05.2027');
        await t.knopf('Speichern');
        final p = (await t.posten()).single;
        expect(
          (p.quelle, p.name, p.betrag, p.faelligAm),
          (danach, 'Geld vom Finanzamt', 790, tag(2027, 6, 20)),
        );
        await t.beende();
      });
    }

    // Über die Eingabe entsteht so ein Betrag nicht mehr; in älteren Daten kann er
    // stehen.
    for (final kaputt in [double.negativeInfinity, -1e307]) {
      testWidgets('ein verknüpfter Posten über $kaputt weicht ab und lässt sich berichtigen',
          (tester) async {
        final t = await offen(tester, dazu: (u) async {
          final id = await lege(u, kaputt, faelligAm: tag(2027, 6, 10), quelle: vomBescheid);
          await u.bescheid(2026, gemeinsam, -450, postenId: id);
        });
        expect(tester.takeException(), isNull);
        expect(t.kaestchen('Einmaligen Posten im Jahresplan mit ändern').value, isTrue);
        await t.knopf('Speichern');
        expect((await t.posten()).single.betrag, -450);
        await t.beende();
      });

      testWidgets('ein Posten über $kaputt gilt nicht als ähnlich', (tester) async {
        final t = await offen(tester, dazu: (u) => lege(u, kaputt, faelligAm: tag(2027, 6, 10)));
        await nachzahlung(t);
        await t.tippe(uebernehmen('2027 '));
        expect(tester.takeException(), isNull);
        expect(teil('Im Jahresplan steht schon'), findsNothing);
        await t.knopf('Bescheid eintragen');
        expect([for (final p in await t.posten()) p.betrag], [kaputt, -450]);
        await t.beende();
      });
    }

    testWidgets('statt des ähnlichen lässt sich ein neuer Posten anlegen', (tester) async {
      final t = await offen(
        tester,
        dazu: (u) => lege(u, 700, name: 'Steuer 2026'),
      );
      await erstattung(t);
      await t.tippe(uebernehmen(''));
      expect(teil('+700,00 €, ohne Fälligkeit.'), findsOneWidget);
      expect(t.kaestchen('Betrag an den Bescheid anpassen').value, isTrue);
      expect(t.feld('Gutschrift am'), findsNothing);
      await t.tippe(satz('Neuen Posten anlegen'));
      await t.trageEin('Gutschrift am', '10.06.2027');
      await t.knopf('Bescheid eintragen');
      expect(await t.posten(), hasLength(2));
      await t.beende();
    });

    testWidgets('ist der Posten gelöscht, ist das Kästchen wieder da', (tester) async {
      final t = await offen(tester, dazu: (u) => u.bescheid(2026, gemeinsam, -450));
      expect(t.kaestchen('Als einmaligen Posten in den Jahresplan 2027 übernehmen').value, isFalse);
      await t.beende();
    });

    testWidgets('aus der Nachzahlung wird eine Erstattung', (tester) async {
      final t = await offen(tester, dazu: (u) async {
        final id = await lege(u, -450, faelligAm: tag(2027, 6, 10), quelle: vomBescheid);
        await u.bescheid(2026, gemeinsam, -450, postenId: id);
      });
      expect(satz('Steuerbescheid 2026 bearbeiten'), findsOneWidget);
      expect(satz('Steht als „Steuernachzahlung 2026“ im Jahresplan 2027.'), findsOneWidget);
      expect(satz('Einmaligen Posten im Jahresplan mit ändern'), findsNothing);
      await t.waehle<bool>('Ergebnis', 'Erstattung');
      expect(satz('Der Posten weicht vom Bescheid ab.'), findsOneWidget);
      await t.knopf('Speichern');
      expect(satz('Bitte ein Datum angeben'), findsOneWidget);
      await t.trageEin('Gutschrift am', '15.06.2027');
      await t.knopf('Speichern');
      expect(find.byType(SnackBar), findsNothing);
      final p = (await t.posten()).single;
      expect(
        (p.name, p.betrag, p.faelligAm),
        ('Steuererstattung 2026', 450, tag(2027, 6, 15)),
      );
      await t.beende();
    });

    for (final (gutschrift, hilfe, bezahltAm) in [
      ('31.05.2027', 'Der Posten gilt damit als erledigt.', tag(2027, 5, 31)),
      ('01.06.2027', 'Der Posten gilt damit als erledigt.', tag(2027, 6, 1)),
      ('02.06.2027', 'bestimmt den Monat im Jahresplan', null),
    ]) {
      testWidgets('eine Gutschrift am $gutschrift hakt den angepassten Posten ab: '
          '${bezahltAm != null}', (tester) async {
        final t = await offen(tester, stichtag: tag(2027, 6, 1), dazu: (u) async {
          final id = await lege(u, -450, faelligAm: tag(2027, 6, 10), quelle: vomBescheid);
          await u.bescheid(2026, gemeinsam, -450, postenId: id);
        });
        await t.waehle<bool>('Ergebnis', 'Erstattung');
        await t.trageEin('Gutschrift am', gutschrift);
        expect(satz(hilfe), findsOneWidget);
        await t.knopf('Speichern');
        final p = (await t.posten()).single;
        expect((p.name, p.betrag, p.bezahltAm), ('Steuererstattung 2026', 450, bezahltAm));

        await t.oeffne(zeigeBescheid);
        expect(
          satz('Der einmalige Posten im Jahresplan ist schon abgehakt und bleibt, wie er ist.'),
          bezahltAm == null ? findsNothing : findsOneWidget,
        );
        await t.beende();
      });
    }

    // „Gutschrift am“ ist hier mit der Fälligkeit des Postens vorbelegt.
    for (final (faelligAm, hilfe, bezahltAm) in [
      (tag(2027, 5, 20), 'Der Posten gilt damit als erledigt.', tag(2027, 5, 20)),
      (tag(2027, 6, 2), 'bestimmt den Monat im Jahresplan', null),
    ]) {
      testWidgets(
          'ein berichtigter Betrag hakt die Erstattung mit vorbelegtem Tag ab: '
          '${bezahltAm != null}', (tester) async {
        final t = await offen(tester, stichtag: tag(2027, 6, 1), dazu: (u) async {
          final id = await lege(u, 300, name: 'Eigener Posten', faelligAm: faelligAm);
          await u.bescheid(2026, gemeinsam, 300, postenId: id);
        });
        await t.trageEin('Betrag', '350');
        expect(satz(hilfe), findsOneWidget);
        await t.knopf('Speichern');
        final p = (await t.posten()).single;
        expect(
          (p.name, p.betrag, p.faelligAm, p.bezahltAm),
          ('Eigener Posten', 350, faelligAm, bezahltAm),
        );
        await t.beende();
      });
    }

    testWidgets('ohne „mit ändern“ bleibt der Posten stehen', (tester) async {
      final t = await offen(tester, dazu: (u) async {
        final id = await lege(u, -450, faelligAm: tag(2027, 6, 10), quelle: vomBescheid);
        await u.bescheid(2026, gemeinsam, -450, postenId: id);
      });
      await t.trageEin('Betrag', '500');
      await t.tippe(satz('Einmaligen Posten im Jahresplan mit ändern'));
      await t.knopf('Speichern');
      expect((await t.zeile())!.bescheidErgebnis, -500);
      expect((await t.posten()).single.betrag, -450);
      await t.beende();
    });

    testWidgets('mit Ergebnis 0 verschwindet der Posten', (tester) async {
      final t = await offen(tester, dazu: (u) async {
        final id = await lege(u, -450, faelligAm: tag(2027, 6, 10), quelle: vomBescheid);
        await u.bescheid(2026, gemeinsam, -450, postenId: id);
      });
      await t.trageEin('Betrag', '0');
      expect(t.kaestchen('Einmaligen Posten im Jahresplan löschen').value, isTrue);
      await t.knopf('Speichern');
      expect(await t.posten(), isEmpty);
      expect((await t.zeile())!.bescheidErgebnis, 0);
      // Für 0 € gibt es auch keinen neuen.
      await t.oeffne(zeigeBescheid);
      expect(t.kaestchen('Als einmaligen Posten in den Jahresplan übernehmen').onChanged, isNull);
      await t.beende();
    });

    testWidgets('mit Ergebnis 0 bleibt der Posten, wenn „löschen“ abgewählt ist', (tester) async {
      final t = await offen(tester, dazu: (u) async {
        final id = await lege(u, -450, faelligAm: tag(2027, 6, 10), quelle: vomBescheid);
        await u.bescheid(2026, gemeinsam, -450, postenId: id);
      });
      final vorher = await t.posten();
      await t.trageEin('Betrag', '0');
      await t.tippe(satz('Einmaligen Posten im Jahresplan löschen'));
      await t.knopf('Speichern');
      expect((await t.zeile())!.bescheidErgebnis, 0);
      expect(await t.posten(), vorher);
      await t.beende();
    });

    for (final loeschen in [true, false]) {
      testWidgets('wird aus der Erstattung eine Nachzahlung vor dem Planjahr, lässt sich der '
          'alte Posten löschen: $loeschen', (tester) async {
        final t = await offen(tester, jahr: 2024, stichtag: tag(2026, 6, 1), dazu: (u) async {
          final id = await lege(
            u,
            500.1,
            name: 'Steuererstattung 2024',
            faelligAm: tag(2026, 7, 1),
            quelle: 'Steuerbescheid vom 05.05.2025',
          );
          await u.bescheid(2024, gemeinsam, 500.1, vom: tag(2025, 5, 5), postenId: id);
        });
        final vorher = await t.posten();
        await t.waehle<bool>('Ergebnis', 'Nachzahlung');
        await t.trageEin('Betrag', '450');
        // Ändern lässt er sich nicht: Im Jahr des Zahltags führt ihn kein Plan mehr.
        expect(satz('Einmaligen Posten im Jahresplan mit ändern'), findsNothing);
        expect(satz('Der Posten weicht vom Bescheid ab.'), findsOneWidget);
        expect(
          satz('2025 liegt vor dem Planjahr 2026 und wird im Jahresplan nicht mehr geführt.'),
          findsOneWidget,
        );
        const text = 'Einmaligen Posten im Jahresplan löschen';
        expect(t.kaestchen(text).value, isTrue);
        if (!loeschen) await t.tippe(satz(text));
        await t.knopf('Speichern');
        final z = (await t.zeile(gemeinsam, 2024))!;
        expect(z.bescheidErgebnis, -450);
        expect(z.abrechnungId, loeschen ? null : vorher.single.id);
        expect(await t.posten(), loeschen ? isEmpty : vorher);
        await t.beende();
      });
    }

    testWidgets('ein bezahlter Posten bleibt unverändert', (tester) async {
      final t = await offen(tester, dazu: (u) async {
        final id = await lege(u, -450, faelligAm: tag(2027, 6, 10), bezahltAm: tag(2027, 5, 30));
        await u.bescheid(2026, gemeinsam, -450, postenId: id);
      });
      const bleibt =
          'Der einmalige Posten im Jahresplan ist schon abgehakt und bleibt, wie er ist.';
      expect(satz(bleibt), findsOneWidget);
      await t.trageEin('Betrag', '600');
      expect(
        satz('$bleibt Schon bezahlt sind 450,00 €. Prüfe, was laut neuem Bescheid noch offen '
            'ist.'),
        findsOneWidget,
      );
      await t.knopf('Speichern');
      expect((await t.posten()).single.betrag, -450);
      expect((await t.zeile())!.bescheidErgebnis, -600);
      await t.beende();
    });

    // Den Unterschied zum abgehakten Betrag führt der Plan nicht von selbst.
    for (final (gezahlt, schon, mehr, weniger) in [
      (
        -450.0,
        'bezahlt',
        'laut neuem Bescheid noch offen ist',
        'du laut neuem Bescheid zurückbekommst',
      ),
      (
        450.0,
        'erhalten',
        'laut neuem Bescheid noch dazukommt',
        'du laut neuem Bescheid zurückzahlen musst',
      ),
    ]) {
      testWidgets('ein abgehakter Posten ($schon) nennt, was nach einem geänderten Bescheid zu '
          'prüfen ist', (tester) async {
        final t = await offen(tester, dazu: (u) async {
          final id =
              await lege(u, gezahlt, faelligAm: tag(2027, 6, 10), bezahltAm: tag(2027, 5, 30));
          await u.bescheid(2026, gemeinsam, gezahlt, postenId: id);
        });
        const bleibt =
            'Der einmalige Posten im Jahresplan ist schon abgehakt und bleibt, wie er ist.';
        String hinweis(String was) => '$bleibt Schon $schon sind 450,00 €. Prüfe, was $was.';
        final gleich = gezahlt < 0 ? 'Nachzahlung' : 'Erstattung';
        final gedreht = gezahlt < 0 ? 'Erstattung' : 'Nachzahlung';

        expect(satz(bleibt), findsOneWidget);
        await t.trageEin('Betrag', '600');
        expect(satz(hinweis(mehr)), findsOneWidget);
        await t.trageEin('Betrag', '300');
        expect(satz(hinweis(weniger)), findsOneWidget);
        await t.trageEin('Betrag', '0');
        expect(satz(hinweis(weniger)), findsOneWidget);
        await t.waehle<bool>('Ergebnis', gedreht);
        await t.trageEin('Betrag', '120');
        expect(satz(hinweis(weniger)), findsOneWidget);
        // Ohne Betrag und mit dem abgehakten Betrag gibt es nichts zu prüfen.
        await t.trageEin('Betrag', '');
        expect(satz(bleibt), findsOneWidget);
        await t.waehle<bool>('Ergebnis', gleich);
        await t.trageEin('Betrag', '450');
        expect(satz(bleibt), findsOneWidget);
        await t.beende();
      });
    }

    testWidgets('verglichen wird mit dem Betrag, der wirklich gezahlt wurde', (tester) async {
      final t = await offen(tester, dazu: (u) async {
        final id = await lege(
          u,
          -450,
          faelligAm: tag(2027, 6, 10),
          bezahltAm: tag(2027, 5, 30),
          istBetrag: -460,
        );
        await u.bescheid(2026, gemeinsam, -450, postenId: id);
      });
      const bleibt =
          'Der einmalige Posten im Jahresplan ist schon abgehakt und bleibt, wie er ist.';
      const zurueck =
          '$bleibt Schon bezahlt sind 460,00 €. Prüfe, was du laut neuem Bescheid zurückbekommst.';
      // Solange der gespeicherte Bescheid dasteht, gibt es keinen neuen.
      expect(satz(bleibt), findsOneWidget);
      await t.trageEin('Betrag', '455');
      expect(satz(zurueck), findsOneWidget);
      await t.trageEin('Betrag', '460');
      expect(satz(bleibt), findsOneWidget);
      await t.trageEin('Betrag', '465');
      expect(
        satz('$bleibt Schon bezahlt sind 460,00 €. Prüfe, was laut neuem Bescheid noch offen '
            'ist.'),
        findsOneWidget,
      );
      await t.trageEin('Betrag', '450');
      expect(satz(bleibt), findsOneWidget);
      await t.beende();
    });

    // Aufgerundet überwiesen oder den Bescheid schon einmal geändert: Beim bloßen
    // Nachsehen steht nichts von einem neuen Bescheid da.
    for (final (was, bescheid, istBetrag) in [
      ('aufgerundet gezahlt', -450.37, -451.0),
      ('der Bescheid ist schon geändert', -600.0, null),
      ('der gezahlte Betrag ist keine gültige Zahl', -450.0, double.negativeInfinity),
    ]) {
      testWidgets('wer den Bescheid nur ansieht, liest nichts von einem neuen: $was',
          (tester) async {
        final t = await offen(tester, dazu: (u) async {
          final id = await lege(
            u,
            -450,
            faelligAm: tag(2027, 6, 10),
            bezahltAm: tag(2027, 5, 30),
            istBetrag: istBetrag,
          );
          await u.bescheid(2026, gemeinsam, bescheid, postenId: id);
        });
        const bleibt =
            'Der einmalige Posten im Jahresplan ist schon abgehakt und bleibt, wie er ist.';
        expect(satz(bleibt), findsOneWidget);
        if (istBetrag == -451) {
          // Dieselbe Höhe mit dem anderen Vorzeichen ist ein anderes Ergebnis.
          await t.waehle<bool>('Ergebnis', 'Erstattung');
          expect(
            satz('$bleibt Schon bezahlt sind 451,00 €. Prüfe, was du laut neuem Bescheid '
                'zurückbekommst.'),
            findsOneWidget,
          );
          await t.waehle<bool>('Ergebnis', 'Nachzahlung');
          expect(satz(bleibt), findsOneWidget);
        }
        await t.trageEin('Betrag', '700');
        final gezahlt = istBetrag ?? -450.0;
        expect(
          satz(gezahlt.isFinite
              ? '$bleibt Schon bezahlt sind ${euro(gezahlt.abs())}. Prüfe, was laut neuem '
                  'Bescheid noch offen ist.'
              : bleibt),
          findsOneWidget,
        );
        await t.beende();
      });
    }

    for (final (was, geplant, istBetrag) in [
      ('der Posten lautet auf 0 €', 0.0, null),
      ('gezahlt wurden 0 €', 300.0, 0.0),
    ]) {
      testWidgets('zu einem abgehakten Posten über 0 € gibt es nichts zu prüfen: $was',
          (tester) async {
        final t = await offen(tester, dazu: (u) async {
          final id = await lege(
            u,
            geplant,
            faelligAm: tag(2027, 6, 10),
            bezahltAm: tag(2027, 5, 30),
            istBetrag: istBetrag,
          );
          await u.bescheid(2026, gemeinsam, 300, postenId: id);
        });
        final bleibt = satz(
          'Der einmalige Posten im Jahresplan ist schon abgehakt und bleibt, wie er ist.',
        );
        expect(bleibt, findsOneWidget);
        await t.trageEin('Betrag', '455');
        expect(bleibt, findsOneWidget);
        await t.waehle<bool>('Ergebnis', 'Nachzahlung');
        expect(bleibt, findsOneWidget);
        await t.beende();
      });
    }

    testWidgets('unverändert gespeichert bleibt jede 0 und jedes leere Feld', (tester) async {
      final t = await offen(
        tester,
        dazu: (u) => u.erklaerung(
          2026,
          gemeinsam,
          SteuererklaerungenCompanion(
            bescheidVom: Value(tag(2027, 5, 5)),
            bescheidErgebnis: const Value(0),
            bescheidSoli: const Value(0),
          ),
        ),
      );
      expect((t.inhalt('Betrag'), t.inhalt('Solidaritätszuschlag')), ('0,00', '0,00'));
      expect(t.inhalt('Kirchensteuer'), '');
      final vorher = (await t.zeile())!;
      await t.knopf('Speichern');
      expect(await t.zeile(), vorher);
      await t.beende();
    });

    testWidgets('mit früherem Haken bleibt die andere Erklärung abgegeben', (tester) async {
      final t = await offen(
        tester,
        person: p1,
        dazu: (u) => u.haken(2026, tag(2027, 2, 1)),
      );
      await erstattung(t);
      await t.knopf('Bescheid eintragen');
      expect((await t.zeile(p1))!.bescheidErgebnis, 790);
      expect((await t.zeile(p2))!.abgegebenAm, tag(2027, 2, 1));
      await t.beende();
    });

    testWidgets('sagt, welche Angaben zum Haushalt festgehalten werden', (tester) async {
      final t = await offen(tester, person: p1);
      expect(
        teil('Dabei hält die App die Angaben zum Haushalt für 2026 fest: jede '
            'Person eine eigene Erklärung, keine Kinder.'),
        findsOneWidget,
      );
      await erstattung(t);
      await t.knopf('Bescheid eintragen');
      await t.oeffne(zeigeBescheid, person: p1);
      expect(teil('Dabei hält die App'), findsNothing);
      await t.beende();
    });

    for (final (kinder, text) in [(0, 'keine Kinder'), (1, '1 Kind'), (2, '2 Kinder')]) {
      testWidgets('das Band zum Haushalt sagt „$text“', (tester) async {
        final t = await offen(
          tester,
          dazu: (u) => u.db.setzeEinstellung(Einstellung.anzahlKinder, '$kinder'),
        );
        expect(
          teil('Dabei hält die App die Angaben zum Haushalt für 2026 fest: eine '
              'Erklärung für eine Person, $text. Ob es'),
          findsOneWidget,
        );
        await t.beende();
      });
    }

    testWidgets('neben jeder freiwilligen Zahl steht ihr eigener Schätzwert', (tester) async {
      final t = await offen(
        tester,
        dazu: (u) => u.erklaerung(
          2026,
          gemeinsam,
          abgegeben().copyWith(
            schaetzungZve: const Value(41230),
            schaetzungEinkommensteuer: const Value(8000),
            schaetzungSoli: const Value(120.5),
            schaetzungKirchensteuer: const Value(640.25),
            schaetzungAbgeltungsteuer: const Value(33.3),
          ),
        ),
      );
      for (final (bezeichnung, wert) in [
        ('Zu versteuerndes Einkommen', 41230.0),
        ('Einkommensteuer', 8000.0),
        ('Solidaritätszuschlag', 120.5),
        ('Kirchensteuer', 640.25),
      ]) {
        expect(
          find.descendant(of: t.feld(bezeichnung), matching: satz('geschätzt ${euro(wert)}')),
          findsOneWidget,
          reason: bezeichnung,
        );
      }
      await t.beende();
    });

    testWidgets('ein inzwischen entfernter Bescheid lässt sich nicht mehr ändern',
        (tester) async {
      final t = await offen(tester, dazu: (u) => u.bescheid(2026, gemeinsam, 790));
      await t.lies(() => t.db.delete(t.db.steuererklaerungen).go());
      await tester.pumpAndSettle();
      await t.knopf('Speichern');
      expect(
        satz('Diese Erklärung wurde inzwischen geändert. Schließ den Dialog und öffne ihn '
            'neu.'),
        findsOneWidget,
      );
      expect(t.dialogOffen, isTrue);
      expect(await t.zeile(), isNull);
      await t.beende();
    });

    testWidgets('ein Fehler beim Schreiben ändert nichts', (tester) async {
      final t = await offen(tester, fenster: const Size(1100, 700));
      await nachzahlung(t);
      await t.tippe(uebernehmen('2027 '));
      await t.sperre('steuererklaerungen');
      await t.knopf('Bescheid eintragen');
      expect(teil('Der Bescheid ließ sich nicht speichern. ('), findsOneWidget);
      expect(t.dialogOffen, isTrue);
      expect(await t.posten(), isEmpty);
      await t.beende();
    });

    testWidgets('ein inzwischen eingetragener Bescheid wird nicht überschrieben',
        (tester) async {
      final t = await offen(tester);
      await erstattung(t);
      await t.lies(() => t.u.bescheid(2026, gemeinsam, 5));
      await tester.pumpAndSettle();
      await t.knopf('Bescheid eintragen');
      expect(teil('Diese Erklärung wurde inzwischen geändert.'), findsOneWidget);
      expect((await t.zeile())!.bescheidErgebnis, 5);
      await t.beende();
    });

    testWidgets('weicht der Jahresabschluss ab: abbrechen, so lassen, ersetzen', (tester) async {
      final t = await offen(
        tester,
        dazu: (u) => u.archivjahr(2026, steuer: 500, vorlaeufig: false),
      );
      await erstattung(t);
      await t.knopf('Bescheid eintragen');
      expect(
        satz('Im Jahresabschluss 2026 steht als Steuerergebnis +500,00 €. Aus den Bescheiden '
            'ergeben sich +790,00 €.'),
        findsOneWidget,
      );
      await t.textknopf('Abbrechen');
      expect(t.dialogOffen, isTrue);
      expect(await t.zeile(), isNull);
      await t.knopf('Bescheid eintragen');
      await t.textknopf('So lassen');
      expect((await t.zeile())!.bescheidErgebnis, 790);
      expect((await t.archiv()).steuerErgebnis, 500);
      await t.oeffne(zeigeBescheid);
      await t.trageEin('Betrag', '780');
      await t.knopf('Speichern');
      await t.knopf('Ersetzen');
      expect((await t.archiv()).steuerErgebnis, 780);
      await t.beende();
    });

    testWidgets('die Tab-Reihenfolge folgt den sichtbaren Feldern', (tester) async {
      final t = await offen(tester);
      Future<List<String>> reihe() async {
        await t.tippe(t.feld('Bescheid vom'));
        final namen = [t.fokus()];
        while (namen.last != 'Bescheid eintragen' && namen.length < 25) {
          await t.taste(LogicalKeyboardKey.tab);
          namen.add(t.fokus());
        }
        return [for (final n in namen) if (n != 'Kalender öffnen') n];
      }

      const zahlen = [
        'Zu versteuerndes Einkommen',
        'Einkommensteuer',
        'Solidaritätszuschlag',
        'Kirchensteuer',
      ];
      const knoepfe = ['Abbrechen', 'Bescheid eintragen'];
      const anfang = ['Bescheid vom', 'Angekommen am', 'Ergebnis', 'Betrag'];
      await nachzahlung(t);
      const an2027 = 'Als einmaligen Posten in den Jahresplan 2027 übernehmen';
      const an = 'Als einmaligen Posten in den Jahresplan übernehmen';
      expect(await reihe(), [...anfang, 'Zahlbar bis', ...zahlen, an2027, ...knoepfe]);
      await t.waehle<bool>('Ergebnis', 'Erstattung');
      expect(await reihe(), [...anfang, ...zahlen, an, ...knoepfe]);
      await t.tippe(satz(an));
      expect(await reihe(), [...anfang, ...zahlen, an, 'Gutschrift am', ...knoepfe]);
      await t.waehle<bool>('Ergebnis', 'Nachzahlung');
      expect(await reihe(), [...anfang, 'Zahlbar bis', ...zahlen, an2027, ...knoepfe]);
      await t.beende();
    });

    testWidgets('Eingabetaste speichert, Escape schließt ohne zu speichern', (tester) async {
      final t = await offen(tester);
      await erstattung(t);
      await t.taste(LogicalKeyboardKey.escape);
      expect(t.dialogOffen, isFalse);
      expect(await t.zeile(), isNull);
      await t.oeffne(zeigeBescheid);
      await erstattung(t);
      await t.taste(LogicalKeyboardKey.enter);
      expect(t.dialogOffen, isFalse);
      expect((await t.zeile())!.bescheidErgebnis, 790);
      await t.beende();
    });

    testWidgets('Escape gleich nach dem Klick schließt nur den Dialog, nicht die Seite darunter',
        (tester) async {
      final t = await offen(tester);
      await erstattung(t);
      final knopf = find.widgetWithText(FilledButton, 'Bescheid eintragen');
      await tester.ensureVisible(knopf);
      await tester.pumpAndSettle();
      // Kein Bild dazwischen: Der Dialog schließt, während noch gespeichert wird.
      await tester.tap(knopf);
      await t.taste(LogicalKeyboardKey.escape);
      expect(t.dialogOffen, isFalse);
      expect(find.byType(Scaffold), findsOneWidget);
      expect(satz('Der Bescheid 2026 ist eingetragen.'), findsOneWidget);
      expect((await t.zeile())!.bescheidErgebnis, 790);
      await t.beende();
    });

    testWidgets('Kästchen und Auswahl stehen an der Kante, ihre Hinweise unter dem Text',
        (tester) async {
      final t = await offen(tester, dazu: (u) => lege(u, -400, faelligAm: tag(2027, 6, 30)));
      final kante = tester.getRect(satz('Zahlen aus dem Bescheid (freiwillig)')).left;
      Matcher bei(double x) => moreOrLessEquals(x, epsilon: 0.5);
      double links(String text) => tester.getRect(teil(text)).left;
      double kasten(int nr) =>
          tester.getCenter(find.byType(Checkbox).at(nr)).dx - Checkbox.width / 2;

      await nachzahlung(t);
      const uebernehmen = 'Als einmaligen Posten in den Jahresplan';
      expect(kasten(0), bei(kante));
      expect(links(uebernehmen), bei(kante + 36));

      await t.tippe(teil(uebernehmen));
      // Unter dem Kästchen beginnt alles dort, wo sein Text beginnt.
      final einzug = links('Im Jahresplan steht schon');
      expect(einzug, bei(links(uebernehmen)));
      for (final wahl in tester.widgetList(find.byType(Radio<bool>))) {
        // Der gezeichnete Kreis ist mit seinem Strich so breit wie ein Kästchen.
        expect(tester.getCenter(find.byWidget(wahl)).dx - Checkbox.width / 2, bei(einzug));
      }
      expect(links('Diesen Posten verwenden'), bei(einzug + 36));
      expect(kasten(1), bei(links('Diesen Posten verwenden')));

      await t.tippe(satz('Neuen Posten anlegen'));
      expect(links('fällig am 10.06.2027'), bei(links('Neuen Posten anlegen')));
      await t.beende();
    });

    testWidgets('am Folgetag gilt beim Speichern der neue Stichtag', (tester) async {
      final t = Testansicht(tester);
      var jetzt = DateTime(2027, 6, 1, 23, 50);
      await t.starte(daten: allein, uhr: () => jetzt);
      await t.oeffne(zeigeBescheid);
      await erstattung(t);
      await t.tippe(uebernehmen(''));
      await t.trageEin('Gutschrift am', '02.06.2027');
      jetzt = DateTime(2027, 6, 2, 0, 5);
      t.u.container.invalidate(stichtagProvider);
      await t.knopf('Bescheid eintragen');
      expect((await t.posten()).single.bezahltAm, tag(2027, 6, 2));
      expect((await t.haushalte()).single.festgehaltenAm, tag(2027, 6, 2));
      await t.beende();
    });

    group('und Vorauszahlungen', () {
      const absatz =
          'Setzt der Bescheid auch Vorauszahlungen fest, trägst du sie nach dem Speichern ein.';
      const eintragen = 'Vorauszahlungen eintragen …';
      const einzahl = 'Für 2026 ist noch 1 Rate offen (275,00 €). Prüf im Bescheid, ob sie in der '
          'Nachzahlung schon enthalten ist.';
      const abweichung = 'Die festgehaltene Schätzung enthält 8.812,40 € bereits gezahlte '
          'Steuer, nach heutigem Stand sind es 6.275,00 €.';

      testWidgets('der Knopf der Meldung wirkt auch in einem anderen Modul', (tester) async {
        final t = await offen(tester);
        expect(satz(absatz), findsOneWidget);
        expect(find.widgetWithText(TextButton, eintragen), findsNothing);
        await erstattung(t);
        await t.knopf('Bescheid eintragen');
        expect(t.dialogOffen, isFalse);
        expect(satz('Der Bescheid 2026 ist eingetragen.'), findsOneWidget);
        // Der Nutzer ist inzwischen woanders: Die Seite von vorhin gibt es nicht mehr.
        await tester.pumpWidget(UncontrolledProviderScope(
          container: t.u.container,
          child: MaterialApp(
            theme: appThema(),
            home: const Scaffold(key: ValueKey('Jahresplan'), body: Text('Jahresplan')),
          ),
        ));
        await tester.pump();
        expect(t.context.mounted, isFalse);
        // Ein Doppelklick öffnet nur einen Dialog.
        await tester.tap(find.text(eintragen));
        await tester.tap(find.text(eintragen), warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(satz('Vorauszahlungen 2027'), findsOneWidget);
        // Angehakt sind nur Termine nach dem Tag des Bescheids.
        expect(t.kaestchen('10.03.2027').value, isFalse);
        expect(t.kaestchen('10.06.2027').value, isTrue);
        await t.taste(LogicalKeyboardKey.escape);
        expect(satz('Vorauszahlungen 2027'), findsNothing);
        expect(tester.takeException(), isNull);
        await t.beende();
      });

      testWidgets('nach dem letzten Termin geht es ums nächste Jahr', (tester) async {
        final t = await offen(tester, stichtag: tag(2027, 12, 20));
        await nachzahlung(t);
        await t.knopf('Bescheid eintragen');
        await t.tippe(find.text(eintragen));
        expect(satz('Vorauszahlungen 2028'), findsOneWidget);
        await t.beende();
      });

      testWidgets('beim Bearbeiten öffnet eine Nebenaktion den Dialog darüber', (tester) async {
        final t = await offen(tester, dazu: (u) => u.bescheid(2026, gemeinsam, 790));
        expect(satz(absatz), findsNothing);
        expect(
          tester.getRect(find.widgetWithText(TextButton, 'Entfernen')).right,
          lessThan(tester.getRect(find.widgetWithText(TextButton, eintragen)).left),
        );
        await t.trageEin('Betrag', '500');
        await t.trageEin('Kirchensteuer', '12');
        final knopf = find.widgetWithText(TextButton, eintragen);
        await tester.ensureVisible(knopf);
        await tester.pumpAndSettle();
        await tester.tap(knopf);
        await tester.tap(knopf, warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(satz('Vorauszahlungen 2027'), findsOneWidget);
        expect(t.kaestchen('10.03.2027').value, isFalse);
        await t.taste(LogicalKeyboardKey.escape);
        expect(satz('Vorauszahlungen 2027'), findsNothing);
        expect(find.byType(BescheidDialog), findsOneWidget);
        expect((t.inhalt('Betrag'), t.inhalt('Kirchensteuer')), ('500', '12'));
        expect((await t.zeile())!.bescheidErgebnis, 790);
        await t.knopf('Speichern');
        expect((await t.zeile())!.bescheidErgebnis, 500);
        // Beim Bearbeiten gibt es wie bisher keine Meldung.
        expect(find.byType(SnackBar), findsNothing);
        await t.beende();
      });

      testWidgets('beim Bearbeiten zählt der eingetippte Tag des Bescheids, nicht der gespeicherte',
          (tester) async {
        final t = await offen(
          tester,
          stichtag: tag(2027, 6, 20),
          dazu: (u) => u.bescheid(2026, gemeinsam, 790),
        );
        Future<(bool?, bool?)> angehakt() async {
          await t.tippe(find.widgetWithText(TextButton, eintragen));
          expect(satz('Vorauszahlungen 2027'), findsOneWidget);
          final haken = (t.kaestchen('10.06.2027').value, t.kaestchen('10.09.2027').value);
          await t.taste(LogicalKeyboardKey.escape);
          return haken;
        }

        expect(t.inhalt('Bescheid vom'), '05.05.2027');
        expect(await angehakt(), (true, true));
        // Der berichtigte Tag liegt nach dem Termin im Juni.
        await t.trageEin('Bescheid vom', '14.06.2027');
        expect(await angehakt(), (false, true));
        // Ist der Tag unlesbar, zählt der gespeicherte.
        await t.trageEin('Bescheid vom', '');
        expect(await angehakt(), (true, true));
        expect((await t.zeile())!.bescheidVom, tag(2027, 5, 5));
        await t.beende();
      });

      testWidgets('der Hinweis zur offenen Rate steht nur bei einer Nachzahlung da',
          (tester) async {
        final t = await offen(tester, dazu: (u) => u.rate(tag(2026, 12, 10)));
        expect(teil('Rate offen'), findsNothing);
        await nachzahlung(t);
        expect(satz(einzahl), findsOneWidget);
        await t.trageEin('Betrag', '0');
        expect(teil('Rate offen'), findsNothing);
        await t.trageEin('Betrag', '450');
        await t.waehle<bool>('Ergebnis', 'Erstattung');
        expect(teil('Rate offen'), findsNothing);
        await t.beende();
      });

      testWidgets('zwei offene Raten, eine andere ist bezahlt', (tester) async {
        final t = await offen(tester, dazu: (u) async {
          await u.rate(tag(2026, 6, 10), bezahltAm: tag(2026, 6, 10));
          await u.rate(tag(2026, 9, 10));
          await u.rate(tag(2026, 12, 10));
        });
        await nachzahlung(t);
        expect(
          satz('Für 2026 sind noch 2 Raten offen (550,00 €). Prüf im Bescheid, ob sie in der '
              'Nachzahlung schon enthalten sind.'),
          findsOneWidget,
        );
        await t.beende();
      });

      testWidgets('ein beschädigter Betrag lässt die Summe weg', (tester) async {
        final t = await offen(
          tester,
          dazu: (u) => u.rate(tag(2026, 12, 10), soli: double.infinity),
        );
        await nachzahlung(t);
        expect(tester.takeException(), isNull);
        expect(
          satz('Für 2026 ist noch 1 Rate offen. Prüf im Bescheid, ob sie in der Nachzahlung '
              'schon enthalten ist.'),
          findsOneWidget,
        );
        await t.beende();
      });

      testWidgets('weicht die festgehaltene gezahlte Steuer ab, steht es unter dem Vergleich',
          (tester) async {
        final t = await offen(tester, dazu: (u) async {
          await u.erklaerung(2026, gemeinsam, abgegeben());
          await u.rate(tag(2026, 12, 10), bezahltAm: tag(2026, 12, 10));
        });
        expect(satz(abweichung), findsOneWidget);
        expect(
          tester.getRect(satz(abweichung)).top,
          greaterThan(tester.getRect(teil('Schätzung bei Abgabe')).bottom),
        );
        await t.beende();
      });

      testWidgets('ohne Raten bleibt es beim Vergleich allein', (tester) async {
        final t = await offen(
          tester,
          dazu: (u) => u.erklaerung(2026, gemeinsam, abgegeben()),
        );
        expect(teil('Schätzung bei Abgabe'), findsOneWidget);
        expect(teil('bereits gezahlte Steuer'), findsNothing);
        await t.beende();
      });

      testWidgets('im kleinsten Fenster passen alle Knöpfe des Bearbeitens', (tester) async {
        final t = await offen(
          tester,
          fenster: const Size(1100, 700),
          dazu: (u) async {
            await u.bescheid(2026, gemeinsam, -450);
            await u.rate(tag(2026, 12, 10));
          },
        );
        expect(satz(einzahl), findsOneWidget);
        await tester.ensureVisible(find.widgetWithText(FilledButton, 'Speichern'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final mitten = {
          for (final text in ['Entfernen', eintragen, 'Abbrechen', 'Speichern'])
            tester.getCenter(find.text(text)).dy,
        };
        expect(mitten, hasLength(1));
        expect(mitten.single, lessThan(700));
        await t.beende();
      });
    });
  });

  // Zählt so eine Rate mit, lässt sich das Jahr nicht rechnen.
  for (final (name, oeffner, dialog) in [
    ('Abgabe', zeigeAbgabe, AbgabeDialog),
    ('Bescheid', zeigeBescheid, BescheidDialog),
  ]) {
    testWidgets('$name bei einer bezahlten Rate mit beschädigtem Betrag', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.rate(
          tag(2026, 12, 10),
          einkommensteuer: double.infinity,
          bezahltAm: tag(2026, 12, 10),
        );
      });
      await t.oeffne(oeffner);
      expect(find.byType(dialog), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(teil('Rate'), findsNothing);
      await t.beende();
    });
  }

  group('Bescheid entfernen', () {
    Future<int> mitPosten(Steuerumgebung u, {String? quelle, DateTime? bezahltAm}) async {
      final id = await lege(
        u,
        -450,
        faelligAm: tag(2027, 6, 10),
        bezahltAm: bezahltAm,
        quelle: quelle ?? vomBescheid,
      );
      await u.bescheid(2026, gemeinsam, -450, postenId: id);
      return id;
    }

    testWidgets('mit eigenem Posten: Das Kästchen löscht ihn mit', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await mitPosten(u);
      });
      await t.oeffne(zeigeBescheid);
      await t.textknopf('Entfernen');
      expect(
        satz('Der Bescheid vom 05.05.2027 (Nachzahlung 450,00 €) wird entfernt, ebenso die '
            'Termine dazu. Die Erklärung gilt danach wieder als offen.'),
        findsOneWidget,
      );
      expect(t.kaestchen('Den einmaligen Posten im Jahresplan auch löschen').value, isTrue);
      await t.textknopf('Entfernen');
      expect(t.dialogOffen, isFalse);
      expect(satz('Der Bescheid 2026 ist entfernt.'), findsOneWidget);
      expect(await t.posten(), isEmpty);
      expect((await t.zeile())?.bescheidVom, isNull);
      await t.beende();
    });

    testWidgets('ein eigener Posten des Nutzers und ein bezahlter bleiben', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await mitPosten(u, quelle: 'von Hand');
      });
      await t.oeffne(bescheidEntfernen);
      expect(t.kaestchen('Den einmaligen Posten im Jahresplan auch löschen').value, isFalse);
      await t.textknopf('Abbrechen');
      await t.lies(() => t.db
          .update(t.db.abrechnungen)
          .write(AbrechnungenCompanion(bezahltAm: Value(tag(2027, 6, 1)))));
      await tester.pumpAndSettle();
      await t.oeffne(bescheidEntfernen);
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(
        satz('Der einmalige Posten im Jahresplan ist schon abgehakt und bleibt stehen.'),
        findsOneWidget,
      );
      await t.textknopf('Entfernen');
      expect(await t.posten(), hasLength(1));
      await t.beende();
    });

    testWidgets('danach steht „Keine Erklärung“ oder „abgegeben“ wieder da', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await zuZweit(u);
        final bescheid = SteuererklaerungenCompanion(
          bescheidVom: Value(tag(2027, 5, 5)),
          bescheidErgebnis: const Value(790),
        );
        await u.erklaerung(
          2026,
          p1,
          bescheid.copyWith(keineErklaerungAm: Value(tag(2027, 2, 1))),
        );
        await u.erklaerung(2026, p2, bescheid.copyWith(abgegebenAm: Value(tag(2027, 2, 1))));
      });
      await t.oeffne(bescheidEntfernen, person: p2);
      expect(
        teil('Die Erklärung gilt danach wieder als abgegeben.'),
        findsOneWidget,
      );
      await t.textknopf('Abbrechen');
      await t.oeffne(bescheidEntfernen, person: p1);
      expect(teil('Danach steht hier wieder „Keine Erklärung“.'), findsOneWidget);
      await t.textknopf('Entfernen');
      final z = (await t.zeile(p1))!;
      expect((z.bescheidVom, z.keineErklaerungAm), (null, tag(2027, 2, 1)));
      await t.beende();
    });

    testWidgets('sagt, was im Jahresabschluss danach steht', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.bescheid(2026, gemeinsam, 790);
        await u.archivjahr(2026, steuer: 790, vorlaeufig: false, schaetzung: 820);
        await u.db.update(u.db.jahre).write(
              JahreCompanion(abgeschlossenAm: Value(tag(2027, 1, 5))),
            );
      });
      await t.oeffne(bescheidEntfernen);
      expect(
        satz('Im Jahresabschluss 2026 steht danach wieder das vorläufige Ergebnis von '
            '+820,00 €.'),
        findsOneWidget,
      );
      await t.textknopf('Entfernen');
      final archiv = await t.archiv();
      expect((archiv.steuerErgebnis, archiv.steuerVorlaeufig), (820, true));
      await t.beende();
    });

    testWidgets('nennt die Summe der übrigen Bescheide', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await zuZweit(u);
        await u.bescheid(2026, p1, 790);
        await u.erklaerung(
          2026,
          p2,
          SteuererklaerungenCompanion(
            bescheidVom: Value(tag(2027, 5, 5)),
            bescheidErgebnis: const Value(100),
            keineErklaerungAm: Value(tag(2027, 2, 1)),
          ),
        );
        await u.archivjahr(2026, steuer: 890, vorlaeufig: false);
      });
      await t.oeffne(bescheidEntfernen, person: p2);
      expect(
        satz('Im Jahresabschluss 2026 steht danach die Summe der übrigen Bescheide: '
            '+790,00 €.'),
        findsOneWidget,
      );
      await t.textknopf('Entfernen');
      expect((await t.archiv()).steuerErgebnis, 790);
      await t.beende();
    });

    for (final (abgeschlossen, text) in [
      (true, 'Im Jahresabschluss 2026 steht das Ergebnis der Steuer danach wieder als offen.'),
      (false, 'Im Jahresabschluss 2026 steht danach kein Ergebnis der Steuer mehr.'),
    ]) {
      testWidgets('ohne Schätzung, abgeschlossen: $abgeschlossen', (tester) async {
        final t = Testansicht(tester);
        await t.starte(daten: (u) async {
          await allein(u);
          await u.bescheid(2026, gemeinsam, 790);
          await u.archivjahr(2026, steuer: 790, vorlaeufig: false);
          if (abgeschlossen) {
            await u.db.update(u.db.jahre).write(
                  JahreCompanion(abgeschlossenAm: Value(tag(2027, 1, 5))),
                );
          }
        });
        await t.oeffne(bescheidEntfernen);
        expect(satz(text), findsOneWidget);
        await t.textknopf('Entfernen');
        expect((await t.archiv()).steuerErgebnis, isNull);
        await t.beende();
      });
    }

    testWidgets('ein anderer Betrag im Jahresabschluss: drei Antworten', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await mitPosten(u);
        await u.archivjahr(2026, steuer: 500, vorlaeufig: false);
      });
      Future<void> bisZurFrage() async {
        await t.oeffne(bescheidEntfernen);
        await t.textknopf('Entfernen');
        expect(satz('Ergebnis im Jahresabschluss ersetzen?'), findsOneWidget);
        expect(
          teil('Es stammt nicht aus dem Bescheid, den du entfernst.'),
          findsOneWidget,
        );
      }

      final vorher = (await t.zeile(), await t.posten(), await t.archiv());
      await bisZurFrage();
      // Die Reihenfolge der Knöpfe ist auch die der Tabulatortaste.
      final knoepfe = <String>{};
      for (var i = 0; i < 3; i++) {
        await t.taste(LogicalKeyboardKey.tab);
        knoepfe.add(t.fokus());
      }
      expect(knoepfe, ['Abbrechen', 'So lassen', 'Zurücksetzen']);
      await t.textknopf('Abbrechen');
      expect((await t.zeile()), vorher.$1);
      expect((await t.posten()), vorher.$2);
      expect((await t.archiv()), vorher.$3);
      expect(find.byType(SnackBar), findsNothing);

      await bisZurFrage();
      await t.textknopf('So lassen');
      expect((await t.zeile())?.bescheidVom, isNull);
      expect(await t.posten(), isEmpty);
      expect((await t.archiv()).steuerErgebnis, 500);

      await t.lies(() async {
        await t.db.delete(t.db.steuererklaerungen).go();
        await t.u.bescheid(2026, gemeinsam, 790);
      });
      await tester.pumpAndSettle();
      await bisZurFrage();
      await t.knopf('Zurücksetzen');
      expect((await t.archiv()).steuerErgebnis, isNull);
      await t.beende();
    });

    group('sagt nur dann „wieder als offen“, wenn der Anbieter es danach nennt:', () {
      for (final (lage, daten, person) in <(
        String,
        Future<void> Function(Steuerumgebung u),
        Belegperson,
      )>[
        (
          'eine Erklärung',
          (u) async {
            await allein(u);
            await u.bescheid(2026, gemeinsam, 790);
          },
          gemeinsam,
        ),
        (
          'zwei, die andere ist offen',
          (u) async {
            await zuZweit(u);
            await u.bescheid(2026, p1, 790);
          },
          p1,
        ),
        (
          'zwei mit Bescheid',
          (u) async {
            await zuZweit(u);
            await u.bescheid(2026, p1, 790);
            await u.bescheid(2026, p2, 300);
          },
          p1,
        ),
        (
          'ohne Einkünfte neben einer offenen',
          (u) async {
            await u.namen();
            await u.einstellungForm(Steuerform.unverheiratet);
            await u.lohn(2026, p1);
            await u.bescheid(2026, p2, 790);
          },
          p2,
        ),
      ]) {
        for (final (mitArchiv, ergebnis, vorlaeufig) in <(bool, double?, bool?)>[
          (false, null, null),
          (true, 500, false),
          (true, 790, false),
          (true, 1090, false),
          (true, 500, true),
          (true, null, false),
          (true, null, null),
        ]) {
          for (final antwort in ['So lassen', 'Zurücksetzen']) {
            testWidgets(
                '$lage, Archiv: ${mitArchiv ? '$ergebnis, $vorlaeufig' : 'keines'}, $antwort',
                (tester) async {
              final t = Testansicht(tester);
              await t.starte(daten: (u) async {
                await daten(u);
                if (mitArchiv) await u.archivjahr(2026, steuer: ergebnis, vorlaeufig: vorlaeufig);
              });
              await t.oeffne(bescheidEntfernen, person: person);
              final alsOffen = teil('wieder als offen.').evaluate().isNotEmpty;
              final alsErledigt = teil('weiter als erledigt.').evaluate().isNotEmpty;
              await t.textknopf('Entfernen');
              // Weicht der Betrag ab, entscheidet erst die zweite Rückfrage.
              final gefragt =
                  satz('Ergebnis im Jahresabschluss ersetzen?').evaluate().isNotEmpty;
              if (gefragt) {
                await t.tippe(
                  find.descendant(of: find.byType(AlertDialog), matching: find.text(antwort)),
                );
              }
              expect(teil('ist entfernt.'), findsOneWidget);
              final l = (await t.erklaerungsjahr(2026))
                  .lagen
                  .firstWhere((l) => l.schluessel.person == person);
              final ausArchiv = l.standquelle == Standquelle.archiv &&
                  l.stand == Erklaerungsstand.bescheid;
              expect(
                (alsOffen, alsErledigt),
                gefragt ? (false, false) : (l.offen, ausArchiv),
              );
              if (gefragt && antwort == 'So lassen') expect(ausArchiv, isTrue);
              await t.beende();
            });
          }
        }
      }

      testWidgets('ein endgültiger Betrag hält die Erklärung erledigt', (tester) async {
        final t = Testansicht(tester);
        await t.starte(daten: (u) async {
          await zuZweit(u);
          await u.bescheid(2026, p1, -100);
          await u.archivjahr(2026, steuer: 777, vorlaeufig: false);
        });
        await t.oeffne(bescheidEntfernen, person: p1);
        expect(
          satz('Der Bescheid vom 05.05.2027 (Nachzahlung 100,00 €) wird entfernt, ebenso die '
              'Termine dazu. Im Jahresabschluss 2026 steht schon ein Steuerergebnis, die '
              'Erklärung gilt deshalb weiter als erledigt.'),
          findsOneWidget,
        );
        await t.beende();
      });

      testWidgets('lässt sich das Jahr nicht rechnen, steht nichts dazu da', (tester) async {
        final t = Testansicht(tester);
        await t.starte(dazu: [nichtRechenbar], daten: (u) async {
          await allein(u);
          await u.bescheid(2026, gemeinsam, 790);
        });
        await t.oeffne(bescheidEntfernen);
        expect(
          satz('Der Bescheid vom 05.05.2027 (Erstattung 790,00 €) wird entfernt, ebenso die '
              'Termine dazu.'),
          findsOneWidget,
        );
        await t.beende();
      });
    });

    testWidgets('vor dem ersten Jahr mit Terminen steht nichts von Terminen da', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.bescheid(2025, gemeinsam, 790, vom: tag(2026, 5, 5));
      });
      await t.oeffne(bescheidEntfernen, jahr: 2025);
      expect(
        satz('Der Bescheid vom 05.05.2026 (Erstattung 790,00 €) wird entfernt.'),
        findsOneWidget,
      );
      await t.beende();
    });
  });

  group('Frist und Abgabepflicht', () {
    Future<Testansicht> offen(
      WidgetTester tester, {
      Future<void> Function(Steuerumgebung u)? dazu,
      List<Override> anbieter = const [],
      Steuerform form = Steuerform.allein,
      Size fenster = const Size(1440, 900),
    }) async {
      final t = Testansicht(tester);
      await t.starte(
        fenster: fenster,
        dazu: anbieter,
        daten: (u) async {
          await allein(u);
          await u.einstellungForm(form);
          await dazu?.call(u);
        },
      );
      await t.oeffne(zeigeFristUndPflicht, person: form == Steuerform.allein ? gemeinsam : p1);
      return t;
    }

    testWidgets('drei Wahlen, die Frist folgt, Beratung bleibt unberührt leer', (tester) async {
      final t = await offen(tester);
      expect(satz('Frist und Abgabepflicht 2026'), findsOneWidget);
      expect(satz('Kein Pflichtgrund erkannt.'), findsOneWidget);
      expect(t.fokus(), 'Abgabepflicht');
      expect(satz(fristhinweis(tag(2030, 12, 31))), findsOneWidget);
      expect(satz(hinweisEingang), findsOneWidget);
      await t.waehle<Pflichtwahl>('Abgabepflicht', 'Pflicht');
      expect(satz(fristhinweis(tag(2027, 8, 2))), findsOneWidget);
      // Oben steht weiter, was die App selbst erkennt.
      expect(satz('Kein Pflichtgrund erkannt.'), findsOneWidget);
      await t.knopf('Speichern');
      expect(find.byType(SnackBar), findsNothing);
      var z = (await t.zeile())!;
      expect((z.abgabepflicht, z.beratung, z.fristAbweichend), ('pflicht', null, null));

      await t.oeffne(zeigeFristUndPflicht);
      await t.waehle<Pflichtwahl>('Abgabepflicht', 'Freiwillig');
      await t.waehle<bool>('Erstellt', 'Mit Beratung');
      await t.knopf('Speichern');
      z = (await t.zeile())!;
      expect((z.abgabepflicht, z.beratung), ('freiwillig', true));

      await t.oeffne(zeigeFristUndPflicht);
      await t.waehle<Pflichtwahl>('Abgabepflicht', 'Wie berechnet');
      await t.knopf('Speichern');
      expect((await t.zeile())!.abgabepflicht, isNull);
      await t.beende();
    });

    testWidgets('„Freiwillig“ nennt die Frist der freiwilligen Abgabe, auch bei einem Grund',
        (tester) async {
      final t = await offen(tester, form: Steuerform.einzeln);
      expect(teil('Erkannt: '), findsOneWidget);
      expect(satz(fristhinweis(tag(2027, 8, 2))), findsOneWidget);
      await t.waehle<Pflichtwahl>('Abgabepflicht', 'Freiwillig');
      expect(satz(fristhinweis(tag(2030, 12, 31))), findsOneWidget);
      await t.waehle<bool>('Erstellt', 'Mit Beratung');
      expect(satz(fristhinweis(tag(2030, 12, 31))), findsOneWidget);
      await t.beende();
    });

    testWidgets('mit Beratung nennt er sofort die längere Frist', (tester) async {
      final t = await offen(tester);
      await t.waehle<Pflichtwahl>('Abgabepflicht', 'Pflicht');
      await t.waehle<bool>('Erstellt', 'Mit Beratung');
      expect(satz(fristhinweis(tag(2028, 2, 29))), findsOneWidget);
      await t.beende();
    });

    testWidgets('eine abweichende Frist setzen, prüfen und leeren', (tester) async {
      final t = await offen(tester);
      await t.trageEin('Abweichende Frist', '31.12.2026');
      await t.knopf('Speichern');
      expect(
        satz('Die Frist liegt vor dem Ende des Steuerjahres 2026'),
        findsOneWidget,
      );
      await t.trageEin('Abweichende Frist', '30.09.2027');
      expect(
        satz(abweichenderFristhinweis(tag(2027, 9, 30), berechnet: tag(2030, 12, 31))),
        findsOneWidget,
      );
      await t.knopf('Speichern');
      expect((await t.zeile())!.fristAbweichend, tag(2027, 9, 30));
      await t.oeffne(zeigeFristUndPflicht);
      await t.trageEin('Abweichende Frist', '');
      await t.knopf('Speichern');
      expect((await t.zeile())?.fristAbweichend, isNull);
      await t.beende();
    });

    testWidgets('nennt den Grund mit seinem kleinen Satz', (tester) async {
      final t = await offen(tester, form: Steuerform.einzeln);
      expect(
        teil('Erkannt: ${Pflichtgrund.einzelveranlagung.text}'),
        findsOneWidget,
      );
      expect(satz(hinweisEinzelveranlagung), findsOneWidget);
      expect(satz('Das prüft die App nicht'), findsOneWidget);
      await t.beende();
    });

    testWidgets('nennt alle erkannten Gründe', (tester) async {
      final t = await offen(
        tester,
        form: Steuerform.einzeln,
        dazu: (u) => u.steuerperson(
          2026,
          p1,
          const SteuerpersonenCompanion(lohnersatz: Value(500), mehrereArbeitgeber: Value(true)),
        ),
      );
      expect(
        satz('Erkannt: vorsorglich, weil ihr getrennt abgebt, Lohnersatz über 410 € neben dem '
            'Lohn, mehrere Arbeitgeber gleichzeitig.'),
        findsOneWidget,
      );
      await t.beende();
    });

    testWidgets('nennt alle Gründe, aus denen eine Pflicht möglich ist', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await u.einstellungForm(Steuerform.allein);
        await u.person(
          p1,
          PersonenCompanion(
            status: const Value('Rentner mit Job'),
            geburtsdatum: Value(tag(1950, 1, 1)),
          ),
        );
        await u.lohn(2027, p1, brutto: 6000, steuer: 0);
        await u.db.into(u.db.rentenangaben).insert(RentenangabenCompanion.insert(
              person: p1.bezeichnung,
              rentenbeginn: Value(tag(2020, 1, 1)),
              betriebsrente: const Value(1050),
            ));
      });
      await t.oeffne(zeigeFristUndPflicht, jahr: 2027);
      expect(
        satz('Nicht zu entscheiden: nur steuerfreier Lohn aus der Aktivrente, Einkünfte nahe '
            'am noch vorläufigen Grundfreibetrag. Vorsichtshalber gilt die Frist der '
            'Pflichtabgabe.'),
        findsOneWidget,
      );
      await t.beende();
    });

    testWidgets('nennt beide Werte, solange der Grundfreibetrag vorläufig ist', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await u.einstellungForm(Steuerform.allein);
        await u.db.into(u.db.rentenangaben).insert(RentenangabenCompanion.insert(
              person: p1.bezeichnung,
              rentenbeginn: Value(tag(2020, 1, 1)),
              betriebsrente: const Value(1050),
            ));
      });
      await t.oeffne(zeigeFristUndPflicht, jahr: 2027);
      expect(
        satz('Nicht zu entscheiden: Einkünfte nahe am noch vorläufigen Grundfreibetrag. '
            'Vorsichtshalber gilt die Frist der Pflichtabgabe.'),
        findsOneWidget,
      );
      final u = t.u.container.read(steueruebersichtFuerProvider(2027)).requireValue;
      expect(
        satz(hinweisGrundfreibetrag(
          steuerjahr: 2027,
          vorlaeufig: u.schaetzung.erklaerungen.single.parameter.wert('P_GFB'),
          beschlossen: u.grundfreibetragBeschlossen!,
        )),
        findsOneWidget,
      );
      await t.beende();
    });

    testWidgets('lässt sich das Jahr nicht rechnen, gilt nur die Wahl von Hand', (tester) async {
      final t = await offen(tester, anbieter: [nichtRechenbar]);
      expect(
        satz('Die Schätzung für 2026 lässt sich gerade nicht berechnen.'),
        findsOneWidget,
      );
      expect(teil('Frist: '), findsNothing);
      await t.waehle<Pflichtwahl>('Abgabepflicht', 'Pflicht');
      expect(satz(fristhinweis(tag(2027, 8, 2))), findsOneWidget);
      await t.knopf('Speichern');
      expect((await t.zeile())!.abgabepflicht, 'pflicht');
      await t.beende();
    });

    testWidgets('eine beim Schreiben geöffnete Auswahl hält den Dialog nicht offen',
        (tester) async {
      final tor = Completer<void>();
      final t = await offen(tester, anbieter: [
        steuererklaerungenRepositoryProvider
            .overrideWith((ref) => _Haltendes(ref.watch(datenbankProvider), tor.future)),
      ]);
      await t.waehle<Pflichtwahl>('Abgabepflicht', 'Pflicht');
      await t.knopf('Speichern');
      expect(t.dialogOffen, isTrue);
      await t.tippe(find.widgetWithText(DropdownButtonFormField<bool>, 'Erstellt'));
      expect(satz('Mit Beratung'), findsWidgets);
      tor.complete();
      await tester.pumpAndSettle();
      expect(t.dialogOffen, isFalse);
      expect(satz('Mit Beratung'), findsNothing);
      // Zugegangen ist nur der Dialog, nicht die Seite darunter.
      expect(find.byType(Scaffold), findsOneWidget);
      expect((await t.zeile())!.abgabepflicht, 'pflicht');
      expect(tester.takeException(), isNull);
      await t.beende();
    });

    testWidgets('ein Fehler beim Schreiben steht im Dialog, auch im kleinen Fenster',
        (tester) async {
      final t = await offen(tester, fenster: const Size(1100, 700));
      await t.waehle<Pflichtwahl>('Abgabepflicht', 'Pflicht');
      await t.sperre('steuererklaerungen');
      await t.knopf('Speichern');
      final fehler = teil('Die Angaben ließen sich nicht speichern. (');
      expect(fehler, findsOneWidget);
      expect(tester.getRect(fehler).bottom, lessThan(700));
      expect(t.dialogOffen, isTrue);
      await t.beende();
    });
  });

  group('Keine Erklärung', () {
    testWidgets('festlegen, rückgängig und zurücknehmen', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: zuZweit);
      await t.oeffne(keineErklaerungFestlegen, person: p2);
      expect(satz('Keine Erklärung für 2026 – Petra?'), findsOneWidget);
      expect(
        satz('Die App erinnert dich dann nicht mehr an die Abgabe und hält die '
            'Haushaltsangaben für 2026 fest. Du kannst das jederzeit zurücknehmen.'),
        findsOneWidget,
      );
      expect(satz(hinweisKeinGrundRueckfrage), findsOneWidget);
      await t.taste(LogicalKeyboardKey.enter);
      expect(await t.zeile(p2), isNull);
      await t.knopf('Keine Erklärung');
      expect(satz('Für 2026 – Petra ist keine Erklärung vorgesehen.'), findsOneWidget);
      expect((await t.zeile(p2))!.keineErklaerungAm, tag(2027, 6, 1));
      await t.tippe(satz('Rückgängig'));
      expect(satz('Die Steuererklärung 2026 – Petra ist wieder offen.'), findsOneWidget);
      expect((await t.zeile(p2))?.keineErklaerungAm, isNull);

      await t.oeffne(keineErklaerungFestlegen, person: p2);
      await t.knopf('Keine Erklärung');
      await t.oeffne(keineErklaerungZuruecknehmen, person: p2);
      expect((await t.zeile(p2))?.keineErklaerungAm, isNull);
      await t.beende();
    });

    testWidgets('ist es schon festgelegt, geschieht nichts', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.archivjahr(2026, steuer: 412, vorlaeufig: true, schaetzung: 412);
        await u.erklaerung(
          2026,
          gemeinsam,
          SteuererklaerungenCompanion(keineErklaerungAm: Value(tag(2027, 2, 1))),
        );
      });
      final vorher = (await t.zeile(), await t.archiv());
      await t.oeffne(keineErklaerungFestlegen);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect((await t.zeile(), await t.archiv()), vorher);
      await t.beende();
    });

    testWidgets('nennt einen erkannten Grund', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await zuZweit(u);
        await u.einstellungForm(Steuerform.einzeln);
        // Die eigene Festlegung sagt nichts darüber, was die App erkennt.
        await u.erklaerung(
          2026,
          p1,
          const SteuererklaerungenCompanion(abgabepflicht: Value('pflicht')),
        );
      });
      await t.oeffne(keineErklaerungFestlegen, person: p1);
      expect(
        satz('Die App sieht einen Grund für eine Abgabepflicht: '
            '${Pflichtgrund.einzelveranlagung.text}. Im Zweifel frag beim Finanzamt nach.'),
        findsOneWidget,
      );
      await t.taste(LogicalKeyboardKey.escape);
      expect((await t.zeile(p1))!.keineErklaerungAm, isNull);
      await t.beende();
    });

    testWidgets('nennt eine mögliche Pflicht', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.einstellungForm(Steuerform.zusammen);
        await u.lohn(2026, p2, brutto: 30000, steuer: 3000);
      });
      await t.oeffne(keineErklaerungFestlegen);
      expect(
        satz('Eine Abgabepflicht ist möglich: Steuerklasse fehlt. Im Zweifel frag beim '
            'Finanzamt nach.'),
        findsOneWidget,
      );
      await t.beende();
    });

    testWidgets('ein Betrag im Jahresabschluss wird nur nach Rückfrage entfernt', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.archivjahr(2026, steuer: 500, vorlaeufig: false);
      });
      await t.oeffne(keineErklaerungFestlegen);
      await t.knopf('Keine Erklärung');
      expect(
        teil('Du legst fest, dass es keine Erklärung gibt.'),
        findsOneWidget,
      );
      await t.textknopf('Abbrechen');
      expect(await t.zeile(), isNull);
      await t.oeffne(keineErklaerungFestlegen);
      await t.knopf('Keine Erklärung');
      await t.knopf('Entfernen');
      expect((await t.archiv()).steuerErgebnis, isNull);
      await t.tippe(satz('Rückgängig'));
      final archiv = await t.archiv();
      expect((archiv.steuerErgebnis, archiv.steuerVorlaeufig), (500, false));
      await t.beende();
    });

    for (final (steuer, vorlaeufig, schaetzung, abgeschlossen) in <(double?, bool, double?, bool)>[
      (500, true, null, false),
      (700, true, 820, true),
      (700, true, null, true),
      (null, false, null, true),
    ]) {
      testWidgets(
          '„Rückgängig“ holt den Jahresabschluss zurück: $steuer, vorläufig $vorlaeufig, '
          'Schätzung $schaetzung, abgeschlossen $abgeschlossen', (tester) async {
        final t = Testansicht(tester);
        await t.starte(daten: (u) async {
          await allein(u);
          await u.archivjahr(
            2026,
            steuer: steuer,
            vorlaeufig: vorlaeufig,
            schaetzung: schaetzung,
          );
          if (abgeschlossen) {
            await u.db.update(u.db.jahre).write(
                  JahreCompanion(abgeschlossenAm: Value(tag(2027, 1, 5))),
                );
          }
        });
        final vorher = await t.archiv();
        await t.oeffne(keineErklaerungFestlegen);
        await t.knopf('Keine Erklärung');
        final dazwischen = await t.archiv();
        expect((dazwischen.steuerErgebnis, dazwischen.steuerVorlaeufig), (null, false));
        await t.tippe(satz('Rückgängig'));
        expect((await t.zeile())?.keineErklaerungAm, isNull);
        expect(await t.archiv(), vorher);
        await t.beende();
      });
    }

    testWidgets('„Rückgängig“ überschreibt keinen inzwischen geänderten Betrag', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.archivjahr(2026, steuer: 500, vorlaeufig: true);
      });
      await t.oeffne(keineErklaerungFestlegen);
      await t.knopf('Keine Erklärung');
      await t.lies(() => t.db.update(t.db.jahre).write(
            const JahreCompanion(steuerErgebnis: Value(333), steuerVorlaeufig: Value(false)),
          ));
      await t.tippe(satz('Rückgängig'));
      expect((await t.zeile())?.keineErklaerungAm, isNull);
      expect((await t.archiv()).steuerErgebnis, 333);
      await t.beende();
    });

    group('Hinweis auf das vorläufige Ergebnis im Jahresabschluss', () {
      String hinweis(String ergebnis) =>
          'Das vorläufige Steuerergebnis im Jahresabschluss 2026 ($ergebnis) entfällt.';
      final irgendeiner = teil('Das vorläufige Steuerergebnis im Jahresabschluss');
      final keine = SteuererklaerungenCompanion(keineErklaerungAm: Value(tag(2027, 2, 1)));

      Future<void> archiv(Steuerumgebung u, double betrag) =>
          u.archivjahr(2026, steuer: betrag, vorlaeufig: true, schaetzung: betrag);

      // Je Fall: Lage, Person, Betrag im Hinweis (sonst keiner) und das Ergebnis
      // danach. Geprüft wird gegen das, was wirklich geschrieben ist.
      for (final (fall, daten, dazu, person, betrag, danach) in <(
        String,
        Future<void> Function(Steuerumgebung u),
        List<Override>,
        Belegperson,
        String?,
        (double?, bool?),
      )>[
        (
          'eine Erklärung, Erstattung',
          (u) async {
            await allein(u);
            await archiv(u, 412);
          },
          const [],
          gemeinsam,
          'Erstattung 412,00 €',
          (null, false),
        ),
        (
          'eine Erklärung, Nachzahlung',
          (u) async {
            await allein(u);
            await archiv(u, -120.5);
          },
          const [],
          gemeinsam,
          'Nachzahlung 120,50 €',
          (null, false),
        ),
        (
          'eine Erklärung, das Jahr lässt sich nicht rechnen',
          (u) async {
            await allein(u);
            await archiv(u, 412);
          },
          [nichtRechenbar],
          gemeinsam,
          'Erstattung 412,00 €',
          (null, false),
        ),
        (
          'zwei Erklärungen, die andere ist offen',
          (u) async {
            await zuZweit(u);
            await archiv(u, 412);
          },
          const [],
          p2,
          null,
          (412, true),
        ),
        (
          'zwei Erklärungen, die andere ist abgegeben',
          (u) async {
            await zuZweit(u);
            await u.erklaerung(2026, p1, abgegeben());
            await archiv(u, 412);
          },
          const [],
          p2,
          null,
          (412, true),
        ),
        (
          'zwei Erklärungen, der frühere Haken gilt für beide',
          (u) async {
            await zuZweit(u);
            await u.haken(2026, tag(2027, 2, 1));
            await archiv(u, 412);
          },
          const [],
          p2,
          null,
          (412, true),
        ),
        (
          'zwei Erklärungen, auch für die andere gibt es keine',
          (u) async {
            await zuZweit(u);
            await u.erklaerung(2026, p1, keine);
            await archiv(u, 412);
          },
          const [],
          p2,
          'Erstattung 412,00 €',
          (null, false),
        ),
        (
          'zwei Erklärungen, zur anderen gibt es den Bescheid',
          (u) async {
            await zuZweit(u);
            await u.bescheid(2026, p1, 300);
            await archiv(u, 412);
          },
          const [],
          p2,
          'Erstattung 412,00 €',
          (300, false),
        ),
        (
          'zwei Erklärungen, der Bescheid der anderen nennt denselben Betrag',
          (u) async {
            await zuZweit(u);
            await u.bescheid(2026, p1, 412);
            await archiv(u, 412);
          },
          const [],
          p2,
          null,
          (412, false),
        ),
        (
          'zwei Erklärungen, nur diese zählt',
          (u) async {
            await u.namen();
            await u.einstellungForm(Steuerform.unverheiratet);
            await u.lohn(2026, p1);
            await archiv(u, 412);
          },
          const [],
          p1,
          'Erstattung 412,00 €',
          (null, false),
        ),
        (
          'zwei Erklärungen, der frühere Haken gilt nur für diese',
          (u) async {
            await u.namen();
            await u.einstellungForm(Steuerform.unverheiratet);
            await u.lohn(2026, p1);
            await u.haken(2026, tag(2027, 2, 1));
            await archiv(u, 412);
          },
          const [],
          p1,
          'Erstattung 412,00 €',
          (null, false),
        ),
        (
          'zwei Erklärungen, das Jahr lässt sich nicht rechnen',
          (u) async {
            await zuZweit(u);
            await archiv(u, 412);
          },
          [nichtRechenbar],
          p2,
          null,
          (412, true),
        ),
      ]) {
        testWidgets(fall, (tester) async {
          final t = Testansicht(tester);
          await t.starte(stichtag: tag(2027, 6, 1), daten: daten, dazu: dazu);
          final vorher = await t.archiv();
          await t.oeffne(keineErklaerungFestlegen, person: person);
          expect(find.byType(AlertDialog), findsOneWidget);
          expect(irgendeiner, betrag == null ? findsNothing : findsOneWidget);
          if (betrag != null) expect(satz(hinweis(betrag)), findsOneWidget);
          await t.knopf('Keine Erklärung');
          expect((await t.zeile(person))!.keineErklaerungAm, tag(2027, 6, 1));
          final nachher = await t.archiv();
          expect((nachher.steuerErgebnis, nachher.steuerVorlaeufig), danach);
          expect(nachher.steuerErgebnis == vorher.steuerErgebnis, betrag == null);
          await t.beende();
        });
      }

      testWidgets('ohne archiviertes Jahr und bei einem endgültigen Betrag fehlt er',
          (tester) async {
        final t = Testansicht(tester);
        await t.starte(stichtag: tag(2027, 6, 1), daten: allein);
        await t.oeffne(keineErklaerungFestlegen);
        expect(satz('Keine Erklärung für 2026?'), findsOneWidget);
        expect(irgendeiner, findsNothing);
        await t.textknopf('Abbrechen');

        // Beim nächsten Öffnen gilt der neue Stand der Datenbank.
        await t.lies(() => archiv(t.u, 412));
        await t.oeffne(keineErklaerungFestlegen);
        expect(satz(hinweis('Erstattung 412,00 €')), findsOneWidget);
        await t.textknopf('Abbrechen');

        await t.lies(() => t.db.update(t.db.jahre).write(
              const JahreCompanion(steuerVorlaeufig: Value(false)),
            ));
        await t.oeffne(keineErklaerungFestlegen);
        expect(satz('Keine Erklärung für 2026?'), findsOneWidget);
        expect(irgendeiner, findsNothing);
        await t.beende();
      });
    });

    testWidgets('vor dem ersten Jahr mit Terminen geschieht nichts', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: allein);
      await t.oeffne(keineErklaerungFestlegen, jahr: 2025);
      expect(find.byType(AlertDialog), findsNothing);
      expect(await t.zeile(gemeinsam, 2025), isNull);
      await t.beende();
    });

    for (final (daten, text) in [
      (abgegeben(), 'Für 2026 ist schon eine Abgabe eingetragen.'),
      (
        SteuererklaerungenCompanion(
          bescheidVom: Value(tag(2027, 5, 5)),
          bescheidErgebnis: const Value(1),
        ),
        'Für 2026 ist schon ein Bescheid eingetragen.',
      ),
    ]) {
      testWidgets('sagt es vor der Rückfrage: $text', (tester) async {
        final t = Testansicht(tester);
        await t.starte(daten: (u) async {
          await allein(u);
          await u.erklaerung(2026, gemeinsam, daten);
        });
        await t.oeffne(keineErklaerungFestlegen);
        expect(find.byType(AlertDialog), findsNothing);
        expect(satz('Das ließ sich nicht speichern. ($text)'), findsOneWidget);
        await t.beende();
      });
    }

    testWidgets('auch das Zurücknehmen fragt nach dem Jahresabschluss', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.archivjahr(2026, steuer: 500, vorlaeufig: false);
        await u.erklaerung(
          2026,
          gemeinsam,
          SteuererklaerungenCompanion(keineErklaerungAm: Value(tag(2027, 2, 1))),
        );
      });
      await t.oeffne(keineErklaerungZuruecknehmen);
      expect(teil('Es stammt nicht aus den Bescheiden.'), findsOneWidget);
      await t.taste(LogicalKeyboardKey.escape);
      expect((await t.zeile())!.keineErklaerungAm, isNotNull);
      expect((await t.archiv()).steuerErgebnis, 500);
      await t.oeffne(keineErklaerungZuruecknehmen);
      await t.knopf('Zurücksetzen');
      expect((await t.zeile())?.keineErklaerungAm, isNull);
      expect((await t.archiv()).steuerErgebnis, isNull);
      await t.beende();
    });

    group('nach dem Zurücknehmen heißt sie nur „wieder offen“, wenn sie es ist:', () {
      Future<void> petraOhneAngaben(Steuerumgebung u) async {
        await u.namen();
        await u.einstellungForm(Steuerform.unverheiratet);
        await u.lohn(2026, p1);
      }

      for (final (lage, daten, person, archiv, offen, nichtRechnen) in <(
        String,
        Future<void> Function(Steuerumgebung u),
        Belegperson,
        (double, bool)?,
        bool,
        bool,
      )>[
        ('mit Lohn', zuZweit, p1, null, true, false),
        ('mit vorläufigem Ergebnis im Jahresabschluss', zuZweit, p1, (300, true), true, false),
        ('mit endgültigem Ergebnis im Jahresabschluss', zuZweit, p1, (777, false), false, false),
        ('ohne Angaben', petraOhneAngaben, p2, null, false, false),
        ('Jahr nicht zu rechnen', zuZweit, p1, null, false, true),
      ]) {
        for (final rueckgaengig in [false, true]) {
          testWidgets('$lage, über „Rückgängig“: $rueckgaengig', (tester) async {
            final t = Testansicht(tester);
            await t.starte(dazu: [if (nichtRechnen) nichtRechenbar], daten: (u) async {
              await daten(u);
              if (archiv case (final ergebnis, final vorlaeufig)?) {
                await u.archivjahr(2026, steuer: ergebnis, vorlaeufig: vorlaeufig);
              }
            });
            await t.oeffne(keineErklaerungFestlegen, person: person);
            await t.knopf('Keine Erklärung');
            if (rueckgaengig) {
              await t.tippe(satz('Rückgängig'));
            } else {
              await t.oeffne(keineErklaerungZuruecknehmen, person: person);
            }
            expect((await t.zeile(person))?.keineErklaerungAm, isNull);
            final name = person == p1 ? 'Markus' : 'Petra';
            expect(
              satz(offen
                  ? 'Die Steuererklärung 2026 – $name ist wieder offen.'
                  : 'Die Festlegung „Keine Erklärung“ für 2026 – $name ist zurückgenommen.'),
              findsOneWidget,
            );
            if (!nichtRechnen) {
              final l = (await t.erklaerungsjahr(2026))
                  .lagen
                  .firstWhere((l) => l.schluessel.person == person);
              expect(l.offen, offen);
            }
            await t.beende();
          });
        }
      }
    });

    testWidgets('behält das Jahr seine Angaben, sagt es die Meldung', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.haushalt(2026, 'allein', kinder: 2);
        await u.erklaerung(
          2026,
          gemeinsam,
          SteuererklaerungenCompanion(keineErklaerungAm: Value(tag(2027, 2, 1))),
        );
      });
      await t.oeffne(keineErklaerungZuruecknehmen);
      expect(
        satz('Die Steuererklärung 2026 ist wieder offen. 2026 behält die festgehaltenen Angaben. '
            'Lösen kannst du sie im Modul „Steuer“ unter „Haushalt“.'),
        findsOneWidget,
      );
      expect(await t.haushalte(), hasLength(1));
      await t.beende();
    });

    testWidgets('nur nach einer Abgabe nennt die Meldung zu den Angaben die Abgabe',
        (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        for (final jahr in [2026, 2027]) {
          await u.haushalt(jahr, 'allein', kinder: 2);
        }
        await u.erklaerung(2026, gemeinsam, abgegeben());
        await u.bescheid(2027, gemeinsam, 100, vom: tag(2028, 5, 5));
      }, stichtag: tag(2028, 6, 1));
      await t.oeffne(abgabeZuruecknehmen);
      await t.knopf('Zurücknehmen');
      expect(
        teil('2026 behält die Angaben, die bei der Abgabe galten. Lösen kannst du sie im Modul '
            '„Steuer“ unter „Haushalt“.'),
        findsOneWidget,
      );
      await t.oeffne(bescheidEntfernen, jahr: 2027);
      await t.textknopf('Entfernen');
      expect(
        satz('Der Bescheid 2027 ist entfernt. 2027 behält die festgehaltenen Angaben. Lösen '
            'kannst du sie im Modul „Steuer“ unter „Haushalt“.'),
        findsOneWidget,
      );
      expect(await t.haushalte(), hasLength(2));
      await t.beende();
    });
  });

  group('Fehler ohne Dialog', () {
    testWidgets('scheitert das Schreiben, steht es als Meldung da', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: allein);
      await t.sperre('steuererklaerungen');
      await t.oeffne(keineErklaerungFestlegen);
      await t.knopf('Keine Erklärung');
      expect(teil('Das ließ sich nicht speichern. ('), findsOneWidget);
      await t.beende();
    });

    testWidgets('lassen sich die Daten nicht lesen, öffnet kein Dialog', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: allein, dazu: [
        steuererklaerungenProvider.overrideWithValue(
          AsyncError(StateError('Datei gesperrt'), StackTrace.empty),
        ),
      ]);
      await t.oeffne(zeigeAbgabe);
      expect(t.dialogOffen, isFalse);
      expect(
        teil('Die Angaben zu 2026 lassen sich gerade nicht lesen. ('),
        findsOneWidget,
      );
      await t.beende();
    });

    for (final (vorgang, rueckgaengig) in [('Zurücknehmen', false), ('„Rückgängig“', true)]) {
      testWidgets('lässt sich beim $vorgang nichts lesen, steht es verständlich da',
          (tester) async {
        var kaputt = false;
        final t = Testansicht(tester);
        await t.starte(
          daten: (u) async {
            await allein(u);
            if (!rueckgaengig) await u.erklaerung(2026, gemeinsam, abgegeben());
          },
          dazu: [
            steuererklaerungenProvider.overrideWith((ref) => kaputt
                ? Stream.error(StateError('Datei gesperrt'))
                : ref.watch(steuererklaerungenRepositoryProvider).beobachte()),
          ],
        );
        void zerbrich() {
          kaputt = true;
          t.u.container.invalidate(steuererklaerungenProvider);
        }

        if (rueckgaengig) {
          await t.oeffne(zeigeAbgabe);
          await t.knopf('Abgabe eintragen');
          zerbrich();
          await t.tippe(satz('Rückgängig'));
        } else {
          zerbrich();
          await t.oeffne(abgabeZuruecknehmen);
          expect(satz('Abgabe zurücknehmen?'), findsNothing);
        }
        expect(
          satz('Die Angaben zu 2026 lassen sich gerade nicht lesen. (Bad state: Datei '
              'gesperrt)'),
          findsOneWidget,
        );
        expect((await t.zeile())!.abgegebenAm, isNotNull);
        await t.beende();
      });
    }

    for (final (name, oeffner, knopf, eingabe) in <(String, Oeffner, String, (String, String))>[
      ('Abgabe', zeigeAbgabe, 'Abgabe eintragen', ('Notiz', 'Az. 4711')),
      ('Bescheid', zeigeBescheid, 'Bescheid eintragen', ('Betrag', '450')),
      ('Frist', zeigeFristUndPflicht, 'Speichern', ('Abweichende Frist', '30.09.2027')),
    ]) {
      testWidgets('$name: Lässt sich bei offenem Dialog nichts mehr lesen, steht es in der '
          'Fehlerzeile', (tester) async {
        var kaputt = false;
        final t = Testansicht(tester);
        await t.starte(daten: allein, dazu: [
          steuererklaerungenProvider.overrideWith((ref) => kaputt
              ? Stream.error(StateError('Datei gesperrt'))
              : ref.watch(steuererklaerungenRepositoryProvider).beobachte()),
        ]);
        await t.oeffne(oeffner);
        await t.trageEin(eingabe.$1, eingabe.$2);
        final speichern = find.widgetWithText(FilledButton, knopf);
        final fehler = satz('Die Angaben zu 2026 lassen sich gerade nicht lesen. (Bad state: '
            'Datei gesperrt)');
        expect(tester.widget<FilledButton>(speichern).enabled, isTrue);
        expect(fehler, findsNothing);

        kaputt = true;
        t.u.container.invalidate(steuererklaerungenProvider);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(t.dialogOffen, isTrue);
        expect(fehler, findsOneWidget);
        expect(tester.widget<FilledButton>(speichern).enabled, isFalse);
        expect(t.inhalt(eingabe.$1), eingabe.$2);

        kaputt = false;
        t.u.container.invalidate(steuererklaerungenProvider);
        await tester.pumpAndSettle();
        expect(fehler, findsNothing);
        expect(tester.widget<FilledButton>(speichern).enabled, isTrue);
        expect(t.inhalt(eingabe.$1), eingabe.$2);
        await t.beende();
      });
    }

    testWidgets('fehlt der Posten beim Speichern, sagt es der Dialog', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        final id = await lege(u, -400, faelligAm: tag(2027, 6, 30));
        await u.db.customStatement('CREATE TRIGGER weg BEFORE INSERT ON steuerhaushalte '
            'BEGIN DELETE FROM abrechnungen WHERE id = $id; END');
      });
      await t.oeffne(zeigeBescheid);
      await t.trageEin('Bescheid vom', '05.05.2027');
      await t.waehle<bool>('Ergebnis', 'Nachzahlung');
      await t.trageEin('Betrag', '450');
      await t.tippe(satz('Als einmaligen Posten in den Jahresplan 2027 übernehmen'));
      await t.knopf('Bescheid eintragen');
      expect(satz(postenGibtEsNicht), findsOneWidget);
      expect(await t.zeile(), isNull);
      await t.beende();
    });
  });

  group('Mehrere Vorgänge nacheinander', () {
    for (final (name, oeffner, inhalt) in <(String, Oeffner, Type)>[
      ('Abgabe', zeigeAbgabe, AbgabeDialog),
      ('Bescheid', zeigeBescheid, BescheidDialog),
      ('Frist', zeigeFristUndPflicht, FristDialog),
      ('Keine Erklärung', keineErklaerungFestlegen, AlertDialog),
    ]) {
      testWidgets('$name: Ein Doppelklick öffnet nur einen Dialog', (tester) async {
        final t = Testansicht(tester);
        await t.starte(daten: allein);
        for (var i = 0; i < 2; i++) {
          unawaited(oeffner(t.context, t.ref, steuerjahr: 2026, person: gemeinsam));
        }
        await tester.pumpAndSettle();
        expect(find.byType(inhalt), findsOneWidget);
        // Danach geht er wieder auf.
        await t.taste(LogicalKeyboardKey.escape);
        expect(find.byType(inhalt), findsNothing);
        await t.oeffne(oeffner);
        expect(find.byType(inhalt), findsOneWidget);
        await t.beende();
      });
    }

    testWidgets('ein Doppelklick nimmt „Keine Erklärung“ nur einmal zurück', (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: (u) async {
        await allein(u);
        await u.erklaerung(
          2026,
          gemeinsam,
          SteuererklaerungenCompanion(keineErklaerungAm: Value(tag(2027, 2, 1))),
        );
      });
      for (var i = 0; i < 2; i++) {
        unawaited(
          keineErklaerungZuruecknehmen(
            t.context,
            t.ref,
            steuerjahr: 2026,
            person: gemeinsam,
          ),
        );
      }
      await tester.pumpAndSettle();
      expect(satz('Die Steuererklärung 2026 ist wieder offen.'), findsOneWidget);
      expect(teil('ließ sich nicht speichern'), findsNothing);
      await t.beende();
    });

    testWidgets('nach jedem Vorgang öffnet der Dialog mit dem Stand der Datenbank',
        (tester) async {
      final t = Testansicht(tester);
      await t.starte(daten: allein);
      await t.oeffne(zeigeAbgabe);
      await t.trageEin('Notiz', 'Az. 1');
      await t.knopf('Abgabe eintragen');
      await t.oeffne(zeigeBescheid);
      await t.trageEin('Bescheid vom', '05.05.2027');
      await t.waehle<bool>('Ergebnis', 'Nachzahlung');
      await t.trageEin('Betrag', '450');
      await t.tippe(satz('Als einmaligen Posten in den Jahresplan 2027 übernehmen'));
      await t.knopf('Bescheid eintragen');
      await t.oeffne(bescheidEntfernen);
      await t.textknopf('Entfernen');
      await t.oeffne(abgabeZuruecknehmen);
      await t.knopf('Zurücknehmen');
      expect((await t.zeile())!.abgegebenAm, isNull);
      // Niemand sonst hört den Quellen zu; trotzdem zählt der letzte Stand.
      await t.oeffne(zeigeAbgabe);
      expect(satz('Steuererklärung 2026 abgegeben'), findsOneWidget);
      expect(t.inhalt('Notiz'), '');
      await t.beende();
    });
  });

  group('Kleinstes Fenster', () {
    for (final (name, oeffner, knopf) in [
      ('Abgabe', zeigeAbgabe, 'Abgabe eintragen'),
      ('Bescheid', zeigeBescheid, 'Bescheid eintragen'),
      ('Frist', zeigeFristUndPflicht, 'Speichern'),
    ]) {
      testWidgets('$name: alles durch Rollen erreichbar', (tester) async {
        final t = Testansicht(tester);
        await t.starte(daten: allein, fenster: const Size(1100, 700));
        await t.oeffne(oeffner);
        await tester.ensureVisible(find.widgetWithText(FilledButton, knopf));
        await tester.pumpAndSettle();
        expect(tester.getRect(find.widgetWithText(FilledButton, knopf)).bottom, lessThan(700));
        await t.taste(LogicalKeyboardKey.escape);
        expect(t.dialogOffen, isFalse);
        await t.beende();
      });
    }
  });
}
