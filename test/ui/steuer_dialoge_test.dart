// Die Dialoge „Arbeitslohn“, „Haushalt“ und „Beleg“, geöffnet über die Knöpfe
// des Moduls Steuer.
import 'dart:async';

import 'package:drift/drift.dart' hide Column, isNotNull, isNull;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart' show uhrProvider;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/steuer_repository.dart';
import 'package:finanzplanung/domain/rente/rentenverlauf.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/jahresangaben.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/steuer/erklaerungen_anbieter.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/steuer/steuer_dialoge.dart';
import 'package:finanzplanung/ui/steuer/steuer_screen.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'steuerumgebung.dart';
import 'test_app.dart' show druecke, legeStoerendeSeiteDarueber;

/// Beträge tragen ein geschütztes Leerzeichen; hier steht ein gewöhnliches.
String glatt(String? text) => (text ?? '').replaceAll('\u00a0', ' ');

/// Mehr als 15 Stellen vor dem Komma: gerade zu groß, in Cent unendlich, als Zahl
/// unendlich.
final zuGross = ['1${'0' * 15}', '9' * 307, '9' * 320];
const geradeNoch = '999.999.999.999.999';
const zuGrossText = 'Die Zahl ist zu groß';

Finder satz(String text) =>
    find.byWidgetPredicate((w) => w is Text && glatt(w.data) == text, skipOffstage: false);

const kleinesFenster = Size(1100, 700);

const uebernehmen = 'Werte aus 2025 übernehmen';
const nochKeinLohn = 'Für 2026 ist noch kein Lohn eingetragen.';
const vorlaeufigText = 'Vorläufig, bis die Lohnsteuerbescheinigung da ist';
const annahme = 'Die App nimmt das an, weil hier noch nichts gewählt ist. Stimmt es, genügt '
    '„Speichern“.';
const zusammenText = 'Verheiratet oder verpartnert – eine gemeinsame Erklärung';
const einzelnText = 'Verheiratet oder verpartnert – jede Person eine eigene';
const unverheiratetText = 'Nicht verheiratet – jede Person eine eigene Erklärung';
const alleinText = 'Eine Person – eine Erklärung';

/// Hält das Schreiben der Angaben des Haushalts an, bis [frei] fertig ist.
class LangsamesRepository extends SteuerRepository {
  LangsamesRepository(super.db);

  final frei = Completer<void>();

  @override
  Future<void> loeseAngaben(int steuerjahr) async {
    await frei.future;
    await super.loeseAngaben(steuerjahr);
  }

  @override
  Future<void> speichereHaushaltNurFuer({
    required int steuerjahr,
    required Jahresangaben angaben,
    required double? kapitalertraege,
    required double kapitalertragsteuer,
    Map<String, Kapitalbetraege>? kapitalJePerson,
    required bool formGesperrt,
    required Steuerform bisherigeForm,
    required DateTime am,
  }) async {
    await frei.future;
    await super.speichereHaushaltNurFuer(
      steuerjahr: steuerjahr,
      angaben: angaben,
      kapitalertraege: kapitalertraege,
      kapitalertragsteuer: kapitalertragsteuer,
      kapitalJePerson: kapitalJePerson,
      formGesperrt: formGesperrt,
      bisherigeForm: bisherigeForm,
      am: am,
    );
  }
}

/// Hält jedes Speichern des Haushalts „ab jetzt“ an, bis [frei] fertig ist.
class LangsamAbJetzt extends LangsamesRepository {
  LangsamAbJetzt(super.db);

  @override
  Future<void> speichereHaushaltAbJetzt({
    required int steuerjahr,
    required Steuerform? form,
    required int kinder,
    required double? kapitalertraege,
    required double kapitalertragsteuer,
    Map<String, Kapitalbetraege>? kapitalJePerson,
    Map<int, Festhalteauftrag> festhalten = const {},
    required DateTime am,
  }) async {
    await frei.future;
    await super.speichereHaushaltAbJetzt(
      steuerjahr: steuerjahr,
      form: form,
      kinder: kinder,
      kapitalertraege: kapitalertraege,
      kapitalertragsteuer: kapitalertragsteuer,
      kapitalJePerson: kapitalJePerson,
      festhalten: festhalten,
      am: am,
    );
  }
}

/// Lässt eine Abgabe eintreffen, wenn das Lösen schon unterwegs ist – nach der
/// Prüfung im Dialog.
class RepositoryMitAbgabe extends SteuerRepository {
  RepositoryMitAbgabe(super.db, this.abgabe);

  final Future<void> Function() abgabe;

  @override
  Future<void> loeseAngaben(int steuerjahr) async {
    await abgabe();
    await super.loeseAngaben(steuerjahr);
  }
}

/// Das Modul Steuer mit einer Datenbank im Speicher.
class Steueransicht {
  Steueransicht(this.tester) : u = Steuerumgebung();

  final WidgetTester tester;
  final Steuerumgebung u;

  /// Solange die Karte der Erklärungen lädt, dreht sich ihr Kreis ohne Ende –
  /// dann genügt eine feste Zeit.
  bool karteLaedt = false;

  Future<void> ruhe() async {
    if (!karteLaedt) return tester.pumpAndSettle().then((_) {});
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  AppDatenbank get db => u.db;

  Future<void> starte({
    required DateTime stichtag,
    Future<void> Function(Steuerumgebung u)? daten,
    List<Override> dazu = const [],
    Size fenster = const Size(1440, 900),
    int jahr = 2026,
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
      await daten?.call(u);
    });
    final jetzt = DateTime(stichtag.year, stichtag.month, stichtag.day, 8);
    u.starte(stichtag: stichtag, dazu: [uhrProvider.overrideWithValue(() => jetzt), ...dazu]);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: u.container,
      child: MaterialApp(theme: appThema(), home: const Scaffold(body: SteuerScreen())),
    ));
    await ruhe();
  }

  Future<T> lies<T>(Future<T> Function() abfrage) async => (await tester.runAsync(abfrage)) as T;

  // ---- Gespeichertes ----

  Future<SteuerangabenZeile?> lohn([String person = steuerPerson1]) =>
      lies(() => (db.select(db.steuerangaben)
            ..where((a) => a.steuerjahr.equals(2026) & a.person.equals(person)))
          .getSingleOrNull());

  Future<SteuerpersonZeile?> steuerperson([String person = steuerPerson1]) =>
      lies(() => (db.select(db.steuerpersonen)
            ..where((a) => a.steuerjahr.equals(2026) & a.person.equals(person)))
          .getSingleOrNull());

  Future<List<SteuerhaushaltZeile>> haushalte() =>
      lies(() => db.select(db.steuerhaushalte).get());

  Future<SteuerjahrZeile?> kapital([int jahr = 2026]) =>
      lies(() => (db.select(db.steuerjahre)..where((s) => s.steuerjahr.equals(jahr)))
          .getSingleOrNull());

  /// Zusammenveranlagung, Form und Kinderzahl aus den Einstellungen.
  Future<(String, String, String)> einstellungen() => lies(() async => (
        await db.einstellung(Einstellung.zusammenveranlagung),
        await db.einstellung(Einstellung.haushaltsform),
        await db.einstellung(Einstellung.anzahlKinder),
      ));

  /// Lässt jedes Schreiben in [tabelle] scheitern, bis [freigeben] kommt.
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

  // ---- Bedienen ----

  Future<void> tippe(Finder ziel) async {
    await tester.ensureVisible(ziel);
    await ruhe();
    await tester.tap(ziel);
    await ruhe();
  }

  Future<void> bereich(String name) => tippe(find.widgetWithText(AuswahlChip, name));
  Future<void> knopf(String text) => tippe(find.widgetWithText(FilledButton, text).last);
  Future<void> textknopf(String text) => tippe(find.widgetWithText(TextButton, text).last);

  Future<void> oeffneLohn([String name = 'Markus']) async {
    await bereich('Arbeitslohn');
    await tippe(find.text('$name ändern'));
    expect(find.byType(LohnDialog), findsOneWidget);
  }

  Future<void> oeffneHaushalt() async {
    await bereich('Übersicht');
    // Der Knopf der Tabelle; darüber kann ein Band denselben tragen.
    await textknopf('Haushalt ändern');
    expect(find.byType(HaushaltDialog), findsOneWidget);
  }

  Future<void> oeffneBeleg(String beschreibung) async {
    await bereich('Belege');
    await tippe(find.text(beschreibung));
    expect(find.byType(BelegDialog), findsOneWidget);
  }

  Finder feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);
  Finder auswahl<T>(String bezeichnung) =>
      find.widgetWithText(DropdownButtonFormField<T>, bezeichnung);

  Future<void> trageEin(String bezeichnung, String text) async {
    await tester.ensureVisible(feld(bezeichnung));
    await tester.enterText(feld(bezeichnung), text);
    await tester.pumpAndSettle();
  }

  Future<void> waehle<T>(String bezeichnung, String eintrag) async {
    await tippe(auswahl<T>(bezeichnung));
    await tester.tap(find.text(eintrag).last);
    await tester.pumpAndSettle();
  }

  Future<void> form(String eintrag) => waehle<Steuerform>('Art der Erklärung', eintrag);
  Future<void> gilt(String eintrag) => waehle<bool>('Gilt', eintrag);

  Future<void> taste(LogicalKeyboardKey taste) async {
    await tester.sendKeyEvent(taste);
    await tester.pumpAndSettle();
  }

  // ---- Nachsehen ----

  String inhalt(String bezeichnung) =>
      tester.widget<TextFormField>(feld(bezeichnung)).controller!.text;

  T? gewaehlt<T>(String bezeichnung) =>
      tester.state<FormFieldState<T>>(auswahl<T>(bezeichnung)).value;

  bool get vorlaeufig => tester
      .widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, vorlaeufigText))
      .value!;

  /// Die Hilfe unter dem Feld.
  String? hilfe(String bezeichnung) => tester
      .widgetList<InputDecorator>(find.byType(InputDecorator))
      .where((d) => d.decoration.labelText == bezeichnung)
      .map((d) => d.decoration.helperText == null ? null : glatt(d.decoration.helperText))
      .single;

  /// Bänder des offenen Dialogs mit ihrer Farbe.
  List<(StatusTyp, String)> baender() => [
        for (final b in tester.widgetList<Hinweisband>(
          find.descendant(of: find.byType(Dialog), matching: find.byType(Hinweisband)),
        ))
          (b.typ, b.text),
      ];

  bool get dialogOffen => find.byType(Dialog).evaluate().isNotEmpty;

  /// Bezeichnung des Felds oder Text des Knopfs mit dem Fokus.
  String? fokus() {
    final context = FocusManager.instance.primaryFocus!.context!;
    final eingabe = context.findAncestorWidgetOfExactType<TextField>();
    if (eingabe != null) return eingabe.decoration!.labelText;
    String? text;
    void suche(Element e) {
      final w = e.widget;
      if (w is InputDecorator) text ??= w.decoration.labelText;
      if (w is Text) text ??= w.data;
      if (text == null) e.visitChildren(suche);
    }

    (context as Element).visitChildren(suche);
    return text;
  }

  /// Das Feld samt seinem Fehlertext liegt ganz im Fenster.
  void pruefeFehlerImBild(String bezeichnung, String fehler) {
    expect(find.text(fehler).hitTestable(), findsOneWidget);
    final rahmen = tester.getRect(feld(bezeichnung)).expandToInclude(tester.getRect(
          find.descendant(of: feld(bezeichnung), matching: find.text(bezeichnung)),
        ));
    final fenster = tester.getRect(
      find.descendant(of: find.byType(Dialog), matching: find.byType(SingleChildScrollView)),
    );
    expect(rahmen.top >= fenster.top && rahmen.bottom <= fenster.bottom, isTrue);
  }

  /// Jeder Knopf ist durch Rollen erreichbar, kein Text gekürzt.
  Future<void> pruefeKleinesFenster(List<String> knoepfe) async {
    expect(tester.takeException(), isNull);
    for (final e in find.byType(RichText, skipOffstage: false).evaluate()) {
      if (e.findAncestorWidgetOfExactType<Dialog>() == null) continue;
      final absatz = e.renderObject! as RenderParagraph;
      expect(absatz.didExceedMaxLines, isFalse, reason: absatz.text.toPlainText());
    }
    for (final text in knoepfe) {
      final knopf = find.descendant(of: find.byType(Dialog), matching: find.text(text));
      await tester.ensureVisible(knopf);
      await tester.pumpAndSettle();
      expect(knopf.hitTestable(), findsOneWidget, reason: text);
      final rahmen = tester.getRect(knopf);
      expect(rahmen.top >= 0 && rahmen.bottom <= tester.view.physicalSize.height, isTrue);
    }
  }
}

void main() {
  final dezember = tag(2026, 12, 3);
  final januar = tag(2027, 1, 15);
  final mai = tag(2027, 5, 20);

  group('Arbeitslohn', () {
    /// Ein vollständiges Vorjahr mit Wegen und allem, was nicht mitkommt.
    Future<void> vorjahr(Steuerumgebung u, {bool? vorlaeufig}) async {
      await u.db.into(u.db.steuerangaben).insert(SteuerangabenCompanion.insert(
            steuerjahr: 2025,
            person: steuerPerson1,
            bruttolohn: const Value(58000),
            lohnsteuer: const Value(8650),
            kirchensteuer: const Value(778),
            rvArbeitnehmer: const Value(5394),
            rvArbeitgeber: const Value(5394.5),
            krankenversicherung: const Value(5075),
            pflegeversicherung: const Value(1044),
            arbeitslosenversicherung: const Value(754),
            entfernungKm: const Value(24),
            arbeitstage: const Value(140),
            homeofficeTage: const Value(80),
            vorlaeufig: Value(vorlaeufig),
          ));
      await u.steuerperson(
        2025,
        p1,
        const SteuerpersonenCompanion(
          steuerklasse: Value('III'),
          lohnersatz: Value(2340),
          mehrereArbeitgeber: Value(true),
          freibetrag: Value(true),
          kapitalertraege: Value(700),
        ),
      );
    }

    testWidgets('übernimmt das Vorjahr als vorläufigen Lohn, bis echte Werte da sind',
        (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember, daten: vorjahr);
      await a.oeffneLohn();
      expect(a.baender(), [(StatusTyp.neutral, nochKeinLohn)]);
      expect(a.fokus(), 'Bruttoarbeitslohn (Zeile 3)');
      expect(a.vorlaeufig, isFalse);

      // Der Knopf ist mit der Tastatur erreichbar.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await a.taste(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(a.fokus(), uebernehmen);

      await a.textknopf(uebernehmen);
      expect(a.baender(), [
        (
          StatusTyp.neutral,
          'Werte aus 2025 übernommen. Mit „Speichern“ rechnet die App vorläufig damit.',
        ),
      ]);
      expect(a.fokus(), 'Bruttoarbeitslohn (Zeile 3)');
      expect(a.inhalt('Bruttoarbeitslohn (Zeile 3)'), '58.000,00');
      expect(a.inhalt('Solidaritätszuschlag (Zeile 5)'), '');
      expect(a.inhalt('Rentenversicherung AG (Zeile 22)'), '5.394,50');
      expect(a.inhalt('Krankenversicherung AN (Zeile 25)'), '5.075,00');
      expect(a.inhalt('Pflegeversicherung AN (Zeile 26)'), '1.044,00');
      expect(a.inhalt('Entfernung zur Arbeit'), '24');
      expect(a.inhalt('Homeoffice-Tage'), '80');
      expect(a.gewaehlt<String?>('Steuerklasse'), 'III');
      expect(a.vorlaeufig, isTrue);
      // Diese Angaben gehören zum einzelnen Jahr.
      expect(a.inhalt('Lohnersatzleistungen im Jahr'), '');
      expect(a.gewaehlt<bool?>('Mehrere Arbeitgeber gleichzeitig?'), isNull);
      expect(a.gewaehlt<bool?>('Freibetrag beim Lohnsteuerabzug eingetragen?'), isNull);

      // „Abbrechen“ verwirft die Übernahme.
      await a.textknopf('Abbrechen');
      expect(await a.lohn(), isNull);

      await a.oeffneLohn();
      await a.textknopf(uebernehmen);
      await a.knopf('Speichern');
      expect(a.dialogOffen, isFalse);
      var lohn = (await a.lohn())!;
      expect(
        (lohn.bruttolohn, lohn.lohnsteuer, lohn.kirchensteuer, lohn.arbeitstage, lohn.vorlaeufig),
        (58000, 8650, 778, 140, true),
      );
      // Jeder Wert steht wieder in seinem eigenen Feld.
      expect(
        (
          lohn.solidaritaetszuschlag,
          lohn.rvArbeitnehmer,
          lohn.rvArbeitgeber,
          lohn.krankenversicherung,
          lohn.pflegeversicherung,
          lohn.arbeitslosenversicherung,
          lohn.entfernungKm,
          lohn.homeofficeTage,
        ),
        (0, 5394, 5394.5, 5075, 1044, 754, 24, 80),
      );
      final person = (await a.steuerperson())!;
      expect(
        (person.steuerklasse, person.lohnersatz, person.mehrereArbeitgeber, person.freibetrag),
        ('III', null, null, null),
      );
      expect(person.kapitalertraege, isNull);

      await a.oeffneLohn();
      expect(a.baender(), isEmpty);
      expect(a.vorlaeufig, isTrue);
      await a.trageEin('Bruttoarbeitslohn (Zeile 3)', '59.000');
      await a.tippe(find.text(vorlaeufigText));
      await a.knopf('Speichern');
      lohn = (await a.lohn())!;
      expect((lohn.bruttolohn, lohn.vorlaeufig), (59000, false));
    });

    testWidgets('das Angebot folgt den Feldern', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember, daten: vorjahr);
      await a.oeffneLohn();
      await a.trageEin('Lohnsteuer (Zeile 4)', '5');
      expect(a.baender(), isEmpty);
      await a.trageEin('Lohnsteuer (Zeile 4)', '0');
      expect(find.text(uebernehmen), findsOneWidget);

      await a.textknopf(uebernehmen);
      for (final feld in [
        'Bruttoarbeitslohn (Zeile 3)',
        'Lohnsteuer (Zeile 4)',
        'Kirchensteuer (Zeile 6/7)',
        'Rentenversicherung AN (Zeile 23)',
        'Rentenversicherung AG (Zeile 22)',
        'Krankenversicherung AN (Zeile 25)',
        'Pflegeversicherung AN (Zeile 26)',
        'Arbeitslosenversicherung AN (Zeile 27)',
      ]) {
        await a.trageEin(feld, '');
      }
      expect(find.text(uebernehmen), findsOneWidget);
      expect(a.vorlaeufig, isFalse);
    });

    testWidgets('mit der Übernahme gehen auch ihre Wege und ihre Steuerklasse wieder',
        (tester) async {
      final a = Steueransicht(tester);
      await a.starte(
        stichtag: dezember,
        daten: (u) => u.lohn(2025, p1).then((_) async {
          await u.db.update(u.db.steuerangaben).write(const SteuerangabenCompanion(
                entfernungKm: Value(24),
                arbeitstage: Value(140),
              ));
          await u.steuerperson(
            2025,
            p1,
            const SteuerpersonenCompanion(steuerklasse: Value('III')),
          );
        }),
      );
      await a.oeffneLohn();
      Future<void> leeren() async {
        await a.trageEin('Bruttoarbeitslohn (Zeile 3)', '');
        await a.trageEin('Lohnsteuer (Zeile 4)', '');
      }

      await a.textknopf(uebernehmen);
      await leeren();
      expect(a.inhalt('Entfernung zur Arbeit'), '');
      expect(a.inhalt('Arbeitstage vor Ort'), '');
      expect(a.gewaehlt<String?>('Steuerklasse'), isNull);

      // Was nach der Übernahme geändert ist, bleibt.
      await a.textknopf(uebernehmen);
      await a.trageEin('Arbeitstage vor Ort', '100');
      await a.waehle<String?>('Steuerklasse', 'V');
      await leeren();
      expect(a.inhalt('Entfernung zur Arbeit'), '');
      expect(a.inhalt('Arbeitstage vor Ort'), '100');
      expect(a.gewaehlt<String?>('Steuerklasse'), 'V');
    });

    for (final (was, daten, band) in <(String, Future<void> Function(Steuerumgebung), String?)>[
      (
        'im Steuerjahr steht schon ein Betrag',
        (u) async {
          await vorjahr(u);
          await u.lohn(2026, p1, brutto: 0, steuer: 10);
        },
        null,
      ),
      (
        'das Vorjahr ist selbst vorläufig',
        (u) => vorjahr(u, vorlaeufig: true),
        '$nochKeinLohn Die Werte aus 2025 sind selbst noch vorläufig und lassen sich nicht '
            'übernehmen.',
      ),
      ('das Vorjahr hat keinen Lohn', (u) => u.lohn(2025, p1, brutto: 0, steuer: 0), null),
      ('es gibt kein Vorjahr', (u) => u.lohn(2024, p1), null),
      ('nur die andere Person hat eins', (u) => u.lohn(2025, p2), null),
    ]) {
      testWidgets('kein Knopf zum Übernehmen: $was', (tester) async {
        final a = Steueransicht(tester);
        await a.starte(stichtag: dezember, daten: daten);
        await a.oeffneLohn();
        expect(find.text(uebernehmen), findsNothing);
        expect(a.baender(), [if (band != null) (StatusTyp.neutral, band)]);
      });
    }

    testWidgets('eigene Wege und die eigene Steuerklasse bleiben bei der Übernahme stehen',
        (tester) async {
      final a = Steueransicht(tester);
      await a.starte(
        stichtag: dezember,
        daten: (u) async {
          await vorjahr(u);
          await u.steuerperson(
            2026,
            p1,
            const SteuerpersonenCompanion(steuerklasse: Value('IV mit Faktor')),
          );
        },
      );
      await a.oeffneLohn();
      await a.trageEin('Arbeitstage vor Ort', '12');
      await a.textknopf(uebernehmen);
      expect(a.inhalt('Bruttoarbeitslohn (Zeile 3)'), '58.000,00');
      expect(a.inhalt('Arbeitstage vor Ort'), '12');
      expect(a.inhalt('Entfernung zur Arbeit'), '');
      expect(a.gewaehlt<String?>('Steuerklasse'), 'IV mit Faktor');
    });

    testWidgets('„vorläufig“ ohne einen Lohnbetrag wird nicht gespeichert', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember);
      await a.oeffneLohn();
      await a.tippe(find.text(vorlaeufigText));
      await a.knopf('Speichern');
      expect((await a.lohn())!.vorlaeufig, isFalse);

      // Ein Betrag, der gerundet 0 ist, zählt nicht.
      await a.oeffneLohn();
      await a.trageEin('Lohnsteuer (Zeile 4)', '0,004');
      await a.tippe(find.text(vorlaeufigText));
      await a.knopf('Speichern');
      final lohn = (await a.lohn())!;
      expect((lohn.lohnsteuer, lohn.vorlaeufig), (0, false));
    });

    testWidgets('die Entfernung wird gespeichert, wie das Feld sie wieder zeigt', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember);
      await a.oeffneLohn();
      await a.trageEin('Entfernung zur Arbeit', '12,346');
      await a.knopf('Speichern');
      expect((await a.lohn())!.entfernungKm, 12.35);
      await a.oeffneLohn();
      expect(a.inhalt('Entfernung zur Arbeit'), '12,35');
      await a.knopf('Speichern');
      expect((await a.lohn())!.entfernungKm, 12.35);
    });

    testWidgets('jedes Feld nimmt höchstens 15 Stellen vor dem Komma', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember);
      await a.oeffneLohn();
      const felder = [
        'Bruttoarbeitslohn (Zeile 3)',
        'Lohnsteuer (Zeile 4)',
        'Solidaritätszuschlag (Zeile 5)',
        'Kirchensteuer (Zeile 6/7)',
        'Rentenversicherung AN (Zeile 23)',
        'Rentenversicherung AG (Zeile 22)',
        'Krankenversicherung AN (Zeile 25)',
        'Pflegeversicherung AN (Zeile 26)',
        'Arbeitslosenversicherung AN (Zeile 27)',
        'Entfernung zur Arbeit',
        'Lohnersatzleistungen im Jahr',
      ];
      for (final zahl in zuGross) {
        for (final feld in felder) {
          await a.trageEin(feld, zahl);
        }
        await a.knopf('Speichern');
        expect(a.dialogOffen, isTrue);
        for (final feld in felder) {
          expect(
            find.descendant(of: a.feld(feld), matching: find.text(zuGrossText)),
            findsOneWidget,
            reason: '$feld, ${zahl.length} Stellen',
          );
        }
      }
      expect(await a.lohn(), isNull);

      for (final feld in felder) {
        await a.trageEin(feld, geradeNoch);
      }
      await a.knopf('Speichern');
      expect(a.dialogOffen, isFalse);
      expect((await a.lohn())!.bruttolohn, 999999999999999);
      // Mit den größten Beträgen zeichnet jeder Bereich weiter.
      for (final bereich in ['Übersicht', 'Arbeitslohn', 'Renten & Kapital', 'Belege']) {
        await a.bereich(bereich);
        expect(tester.takeException(), isNull, reason: bereich);
        expect(find.textContaining('∞'), findsNothing, reason: bereich);
      }
    });

    testWidgets('ein ungültiges Feld kommt beim Speichern ins Bild', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember, fenster: kleinesFenster);
      await a.oeffneLohn();
      await a.trageEin('Lohnsteuer (Zeile 4)', 'abc');
      await a.trageEin('Lohnersatzleistungen im Jahr', '-1');
      await a.knopf('Speichern');
      expect(a.dialogOffen, isTrue);
      a.pruefeFehlerImBild('Lohnsteuer (Zeile 4)', 'Bitte eine Zahl angeben');

      await a.trageEin('Lohnsteuer (Zeile 4)', '5');
      await a.knopf('Speichern');
      a.pruefeFehlerImBild('Lohnersatzleistungen im Jahr', 'Der Wert darf nicht negativ sein');
      expect(await a.lohn(), isNull);
    });

    testWidgets('das Kästchen steht an der Kante der Felder, die Hilfe unter seinem Text',
        (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember);
      await a.oeffneLohn();
      final kante = tester.getRect(find.text('Für Abgabepflicht und Frist')).left;
      final kaestchen = tester.getRect(find.byType(Checkbox));
      expect(kaestchen.center.dx - Checkbox.width / 2, moreOrLessEquals(kante, epsilon: 0.5));
      expect(
        tester.getRect(find.text(vorlaeufigText)).left,
        moreOrLessEquals(
          tester.getRect(find.textContaining('Nimm es weg, sobald')).left,
          epsilon: 0.5,
        ),
      );
    });

    testWidgets('Lohnersatz leer und 0 bleiben verschieden, Kapitalbeträge unberührt',
        (tester) async {
      final a = Steueransicht(tester);
      await a.starte(
        stichtag: dezember,
        daten: (u) async {
          await u.lohn(2026, p1);
          await u.steuerperson(
            2026,
            p1,
            const SteuerpersonenCompanion(
              kapitalertraege: Value(2500),
              kapitalertragsteuer: Value(0),
            ),
          );
        },
      );
      await a.oeffneLohn();
      expect(a.inhalt('Lohnersatzleistungen im Jahr'), '');
      expect(a.hilfe('Lohnersatzleistungen im Jahr'), '0 heißt keine');
      await a.knopf('Speichern');
      expect((await a.steuerperson())!.lohnersatz, isNull);

      await a.oeffneLohn();
      await a.trageEin('Lohnersatzleistungen im Jahr', '0');
      await a.waehle<String?>('Steuerklasse', 'V');
      await a.waehle<bool?>('Mehrere Arbeitgeber gleichzeitig?', 'Nein');
      await a.waehle<bool?>('Freibetrag beim Lohnsteuerabzug eingetragen?', 'Ja');
      await a.knopf('Speichern');

      await a.oeffneLohn();
      expect(a.inhalt('Lohnersatzleistungen im Jahr'), '0,00');
      expect(a.gewaehlt<bool?>('Mehrere Arbeitgeber gleichzeitig?'), isFalse);
      await a.knopf('Speichern');
      final person = (await a.steuerperson())!;
      expect(
        (person.steuerklasse, person.lohnersatz, person.mehrereArbeitgeber, person.freibetrag),
        ('V', 0, false, true),
      );
      expect((person.kapitalertraege, person.kapitalertragsteuer), (2500, 0));

      // Zurück auf „Nicht angegeben“ geht auch.
      await a.oeffneLohn();
      await a.waehle<String?>('Steuerklasse', 'Nicht angegeben');
      await a.waehle<bool?>('Mehrere Arbeitgeber gleichzeitig?', 'Nicht angegeben');
      await a.knopf('Speichern');
      final offen = (await a.steuerperson())!;
      expect((offen.steuerklasse, offen.mehrereArbeitgeber), (null, null));
    });

    testWidgets('ein Fehler beim Schreiben steht im Dialog, und nichts ist halb gespeichert',
        (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember);
      await a.oeffneLohn();
      await a.trageEin('Bruttoarbeitslohn (Zeile 3)', '40.000');
      await a.trageEin('Lohnersatzleistungen im Jahr', '100');
      await a.sperre('steuerpersonen');
      await a.knopf('Speichern');
      final fehler = find.textContaining('Die Angaben ließen sich nicht speichern. (');
      expect(fehler.hitTestable(), findsOneWidget);
      expect(tester.widget<Text>(fehler).data, contains('Platte voll'));
      expect(await a.lohn(), isNull);

      await a.freigeben();
      await a.knopf('Speichern');
      expect(a.dialogOffen, isFalse);
      expect((await a.lohn())!.bruttolohn, 40000);
      expect((await a.steuerperson())!.lohnersatz, 100);
    });

    testWidgets('Enter speichert, Escape verwirft, und wieder geöffnet zeigt er den neuen Stand',
        (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember, daten: (u) => u.lohn(2026, p1));
      await a.oeffneLohn();
      await a.trageEin('Bruttoarbeitslohn (Zeile 3)', '1');
      await a.taste(LogicalKeyboardKey.escape);
      expect(a.dialogOffen, isFalse);
      expect((await a.lohn())!.bruttolohn, 40000);

      await a.lies(() => SteuerRepository(a.db).speichereLohn(
            angaben: const SteuerangabenCompanion(
              steuerjahr: Value(2026),
              person: Value(steuerPerson1),
              bruttolohn: Value(41000),
              vorlaeufig: Value(true),
            ),
            steuerklasse: 'II',
            lohnersatz: 0,
            mehrereArbeitgeber: true,
            freibetrag: false,
          ));
      await tester.pumpAndSettle();
      await a.oeffneLohn();
      expect(a.inhalt('Bruttoarbeitslohn (Zeile 3)'), '41.000,00');
      expect(a.inhalt('Lohnersatzleistungen im Jahr'), '0,00');
      expect(a.gewaehlt<String?>('Steuerklasse'), 'II');
      expect(a.vorlaeufig, isTrue);

      await a.trageEin('Lohnsteuer (Zeile 4)', '6.500');
      await a.taste(LogicalKeyboardKey.enter);
      expect(a.dialogOffen, isFalse);
      expect((await a.lohn())!.lohnsteuer, 6500);
    });

    testWidgets('öffnet auf Wunsch bei der Steuerklasse', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember, fenster: kleinesFenster);
      unawaited(showDialog<void>(
        context: tester.element(find.byType(SteuerScreen)),
        builder: (_) => const LohnDialog(
          steuerjahr: 2026,
          person: steuerPerson1,
          name: 'Markus',
          aufSteuerklasse: true,
        ),
      ));
      await tester.pumpAndSettle();
      expect(a.fokus(), 'Steuerklasse');
      final feld = tester.getRect(a.auswahl<String?>('Steuerklasse'));
      expect(feld.top > 0 && feld.bottom < 700, isTrue);
      expect(a.auswahl<String?>('Steuerklasse').hitTestable(), findsOneWidget);
    });

    testWidgets('passt in das kleinste Fenster', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember, fenster: kleinesFenster, daten: vorjahr);
      await a.oeffneLohn();
      await a.pruefeKleinesFenster([uebernehmen, 'Abbrechen', 'Speichern']);
    });
  });

  group('Sperre der Art der Erklärung', () {
    final abgabe = SteuererklaerungenCompanion(abgegebenAm: Value(tag(2027, 3, 15)));
    final bescheid = SteuererklaerungenCompanion(
      bescheidVom: Value(tag(2027, 5, 5)),
      bescheidErgebnis: const Value(100),
    );
    final beides = abgabe.copyWith(
      bescheidVom: bescheid.bescheidVom,
      bescheidErgebnis: bescheid.bescheidErgebnis,
    );
    final keine = SteuererklaerungenCompanion(keineErklaerungAm: Value(tag(2027, 3, 1)));

    /// Der Grund bei zwei Erklärungen mit diesen Zeilen.
    Future<Formsperre> grund(
      SteuererklaerungenCompanion? erste,
      SteuererklaerungenCompanion? zweite, {
      bool haken = false,
      double? archiv,
    }) async {
      final u = Steuerumgebung();
      addTearDown(u.schliesse);
      await u.vorbereiten();
      await u.einstellungForm(Steuerform.einzeln);
      if (erste != null) await u.erklaerung(2026, p1, erste);
      if (zweite != null) await u.erklaerung(2026, p2, zweite);
      if (haken) await u.haken(2026, tag(2027, 2, 1));
      if (archiv != null) await u.archivjahr(2026, steuer: archiv, vorlaeufig: false);
      u.starte(
        stichtag: mai,
        dazu: [uhrProvider.overrideWithValue(() => DateTime(2027, 5, 20, 8))],
      );
      return formsperre((await u.wert(erklaerungsjahrProvider(2026))).lagen);
    }

    test('nennt zuerst, was zuerst zurückzunehmen ist', () async {
      expect(await grund(null, null), Formsperre.keine);
      expect(await grund(keine, null), Formsperre.keineErklaerung);
      expect(await grund(keine, abgabe), Formsperre.abgabe);
      expect(await grund(null, null, haken: true), Formsperre.alterHaken);
      expect(await grund(bescheid, abgabe), Formsperre.bescheidOhneAbgabe);
      expect(await grund(bescheid, beides), Formsperre.bescheidMitAbgabe);
    });

    test('ein Stand allein aus dem Jahresabschluss sperrt nicht', () async {
      expect(await grund(null, null, archiv: 250), Formsperre.keine);
      expect(await grund(null, null, archiv: 250, haken: true), Formsperre.alterHaken);
    });

    test('Beiwerk ohne Stand sperrt nicht', () async {
      expect(
        await grund(const SteuererklaerungenCompanion(beratung: Value(true)), null),
        Formsperre.keine,
      );
    });

    const karte = 'in der Karte „Steuererklärung 2026“';
    const aendern = 'Um die Art der Erklärung zu ändern,';
    for (final (was, jahr, daten, text)
        in <(String, int, Future<void> Function(Steuerumgebung), String)>[
      (
        'Abgabe',
        2026,
        (u) => u.erklaerung(2026, gemeinsam, abgabe),
        'Für 2026 ist eine Erklärung abgegeben. $aendern nimm zuerst die Abgabe $karte zurück.',
      ),
      (
        'früherer Haken',
        2026,
        (u) => u.haken(2026, tag(2027, 2, 1)),
        'Die Steuererklärung 2026 ist in der Terminliste abgehakt. $aendern nimm zuerst die '
            'Abgabe $karte zurück.',
      ),
      (
        'früherer Haken eines älteren Jahres',
        2025,
        (u) => u.haken(2025, tag(2026, 6, 1)),
        'Die Steuererklärung 2025 ist in der Terminliste abgehakt. $aendern nimm zuerst den '
            'Haken unter Termine › Erledigt zurück.',
      ),
      (
        'Bescheid mit Abgabe',
        2026,
        (u) => u.erklaerung(2026, gemeinsam, beides),
        'Für 2026 ist ein Bescheid eingetragen. $aendern entferne zuerst den Bescheid und nimm '
            'dann die Abgabe zurück – beides $karte.',
      ),
      (
        'Abgabe eines älteren Jahres',
        2025,
        (u) => u.erklaerung(2025, gemeinsam, abgabe),
        'Für 2025 ist eine Erklärung abgegeben. $aendern nimm zuerst den Haken unter Termine › '
            'Erledigt zurück.',
      ),
      (
        'Bescheid mit Abgabe eines älteren Jahres',
        2025,
        (u) => u.erklaerung(2025, gemeinsam, beides),
        'Für 2025 ist ein Bescheid eingetragen. $aendern entferne zuerst den Bescheid in der '
            'Karte „Steuererklärung 2025“ und nimm dann den Haken unter Termine › Erledigt '
            'zurück.',
      ),
      (
        'Bescheid ohne Abgabe',
        2024,
        (u) => u.erklaerung(2024, gemeinsam, bescheid),
        'Für 2024 ist ein Bescheid eingetragen. $aendern entferne ihn zuerst in der Karte '
            '„Steuererklärung 2024“.',
      ),
      (
        'keine Erklärung',
        2026,
        (u) => u.erklaerung(2026, gemeinsam, keine),
        'Für 2026 ist „Keine Erklärung“ festgelegt. $aendern nimm das zuerst $karte zurück.',
      ),
    ]) {
      testWidgets('der Dialog nennt den Grund: $was', (tester) async {
        final a = Steueransicht(tester);
        await a.starte(
          stichtag: mai,
          jahr: jahr,
          daten: (u) async {
            await u.einstellungForm(Steuerform.zusammen);
            await daten(u);
          },
        );
        await a.oeffneHaushalt();
        expect(a.baender(), [(StatusTyp.neutral, text)]);
        expect(
          tester
              .widget<DropdownButton<Steuerform>>(find.byType(DropdownButton<Steuerform>))
              .onChanged,
          isNull,
        );
        expect(a.auswahl<bool>('Gilt'), findsNothing);
        expect(a.fokus(), 'Kinder mit Kindergeld');

        // Kinder und Kapitalerträge bleiben änderbar, auch ohne festgehaltene
        // Angaben – dann nur für dieses Jahr.
        await a.trageEin('Kinder mit Kindergeld', '2');
        await a.trageEin('Kapitalerträge im Jahr', '300');
        await a.knopf('Speichern');
        expect(a.dialogOffen, isFalse);
        final zeile = (await a.haushalte()).single;
        expect((zeile.steuerjahr, zeile.form, zeile.kinder), (jahr, 'zusammen', 2));
        expect((await a.kapital(jahr))!.kapitalertraege, 300);
        expect(await a.einstellungen(), ('ja', '', '0'));
      });
    }

    for (final bekannt in [true, false]) {
      testWidgets(
          'nur geändertes Kapital hält ein gesperrtes Jahr nicht fest: Form '
          '${bekannt ? 'bekannt' : 'angenommen'}', (tester) async {
        final a = Steueransicht(tester);
        await a.starte(
          stichtag: mai,
          daten: (u) async {
            if (bekannt) await u.einstellungForm(Steuerform.einzeln);
            await u.lohn(2026, p1);
            await u.haken(2026, tag(2027, 2, 1));
          },
        );
        await a.oeffneHaushalt();
        expect(a.baender().single.$1, StatusTyp.neutral);
        await a.trageEin('Kapitalerträge im Jahr', '300');
        await a.knopf('Speichern');
        expect(a.dialogOffen, isFalse);
        expect((await a.kapital())!.kapitalertraege, 300);
        expect(await a.haushalte(), isEmpty);
        expect(await a.einstellungen(), ('nein', bekannt ? 'einzeln' : '', '0'));
      });
    }
  });

  group('Haushalt', () {
    Future<void> Function(Steuerumgebung) mitForm(Steuerform form) => (u) async {
          await u.einstellungForm(form);
          await u.lohn(2026, p1);
        };

    Future<void> kapital(Steuerumgebung u, {double? ertraege = 3000, double steuer = 100}) =>
        u.db.into(u.db.steuerjahre).insert(SteuerjahreCompanion.insert(
              steuerjahr: const Value(2026),
              kapitalertraege: Value(ertraege),
              kapitalertragsteuer: Value(steuer),
            ));

    testWidgets('jede der vier Formen lässt sich wählen und gilt ab jetzt', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember, daten: mitForm(Steuerform.zusammen));
      const rechnen = 'Entschieden wird das erst in der Steuererklärung selbst; hier legst du '
          'fest, womit die App rechnet.';
      for (final (form, eintrag, hilfe) in [
        (Steuerform.einzeln, einzelnText, rechnen),
        (
          Steuerform.unverheiratet,
          unverheiratetText,
          'Gemeinsame Belege teilt die App je zur Hälfte – eine Annahme.',
        ),
        (
          Steuerform.allein,
          alleinText,
          'Angaben der zweiten Person zählen in der Steuerschätzung nicht.',
        ),
        (Steuerform.zusammen, zusammenText, rechnen),
      ]) {
        await a.oeffneHaushalt();
        expect(find.text('Es gelten die Angaben aus Einstellungen und Personen.'), findsOneWidget);
        expect(a.baender(), isEmpty);
        expect(a.fokus(), 'Art der Erklärung');
        await a.form(eintrag);
        expect(a.hilfe('Art der Erklärung'), hilfe);
        expect(a.gewaehlt<bool>('Gilt'), isFalse);
        expect(a.hilfe('Gilt'), 'für alle nicht festgehaltenen Jahre');
        expect(
          find.text('Kapitalerträge je Person'),
          form.zweiErklaerungen ? findsOneWidget : findsNothing,
        );
        expect(a.auswahl<String>('Status Markus'), findsNothing);
        await a.knopf('Speichern');
        expect(a.dialogOffen, isFalse, reason: eintrag);
        final zusammen = form == Steuerform.zusammen;
        expect(
          await a.einstellungen(),
          (zusammen ? 'ja' : 'nein', zusammen ? '' : form.text, '0'),
        );
      }
      expect(await a.haushalte(), isEmpty);
    });

    testWidgets('eine angenommene Form bestätigt „Speichern“, auch im Januar danach',
        (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: januar, daten: (u) => u.lohn(2026, p1));
      await a.oeffneHaushalt();
      expect(a.gewaehlt<Steuerform>('Art der Erklärung'), Steuerform.unverheiratet);
      expect(a.baender(), [(StatusTyp.info, annahme)]);
      expect(a.gewaehlt<bool>('Gilt'), isFalse);
      await a.knopf('Speichern');
      expect(a.dialogOffen, isFalse);
      expect(await a.einstellungen(), ('nein', 'unverheiratet', '0'));
      expect(await a.haushalte(), isEmpty);

      await a.oeffneHaushalt();
      expect(a.baender(), isEmpty);
      // Ein vergangenes Jahr mit bekannter Form ändert man nur für sich.
      expect(a.gewaehlt<bool>('Gilt'), isTrue);
    });

    testWidgets('eine angenommene Form lässt sich auch nur für das Jahr bestätigen',
        (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember, daten: (u) => u.lohn(2026, p1));
      await a.oeffneHaushalt();
      await a.gilt('Nur für 2026');
      await a.knopf('Speichern');
      final zeile = (await a.haushalte()).single;
      expect((zeile.form, zeile.herkunft), ('unverheiratet', herkunftBewusst));
      expect(await a.einstellungen(), ('nein', '', '0'));
    });

    testWidgets('„Nur für 2026“ hält Status und Kirchensteuer mit fest', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember, daten: mitForm(Steuerform.zusammen));
      await a.oeffneHaushalt();
      await a.gilt('Nur für 2026');
      expect(a.hilfe('Gilt'), 'hält die Angaben für 2026 fest');
      await a.waehle<String>('Status Petra', 'Rentner mit Job');
      await a.waehle<bool>('Kirchensteuer Markus', 'Ja');
      await a.trageEin('Kinder mit Kindergeld', '1');

      // Bei einer Person zählen die Angaben der zweiten nicht; die Eingaben
      // überstehen den Wechsel.
      await a.form(alleinText);
      expect(a.auswahl<String>('Status Petra'), findsNothing);
      expect(a.auswahl<String>('Status Markus'), findsOneWidget);
      await a.form(einzelnText);
      expect(a.gewaehlt<String>('Status Petra'), 'Rentner mit Job');
      await a.knopf('Speichern');

      final zeile = (await a.haushalte()).single;
      expect(
        (zeile.steuerjahr, zeile.form, zeile.kinder, zeile.herkunft, zeile.festgehaltenAm),
        (2026, 'einzeln', 1, herkunftBewusst, dezember),
      );
      expect(
        (zeile.status1, zeile.status2, zeile.kirchensteuer1, zeile.kirchensteuer2),
        ('Arbeitnehmer', 'Rentner mit Job', true, false),
      );
      expect(await a.einstellungen(), ('ja', '', '0'));
    });

    testWidgets('nur geänderte Kapitalerträge halten ein vergangenes Jahr nicht fest',
        (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: januar, daten: mitForm(Steuerform.einzeln));
      await a.oeffneHaushalt();
      expect(a.gewaehlt<bool>('Gilt'), isTrue);
      await a.trageEin('Kapitalerträge im Jahr', '3.000');
      await a.trageEin('Kapitalertragsteuer Petra', '40');
      await a.knopf('Speichern');
      expect(a.dialogOffen, isFalse);
      expect(await a.haushalte(), isEmpty);
      expect((await a.kapital())!.kapitalertraege, 3000);
      expect((await a.steuerperson(steuerPerson2))!.kapitalertragsteuer, 40);
      expect(await a.einstellungen(), ('nein', 'einzeln', '0'));

      // Selbst auf „Nur für 2026“ gestellt hält das Jahr auch ohne Änderung fest.
      await a.oeffneHaushalt();
      await a.gilt('Nur für 2026');
      await a.knopf('Speichern');
      expect((await a.haushalte()).single.form, 'einzeln');
    });

    testWidgets('nur geänderte Kapitalerträge setzen die Kinderzahl nicht zurück', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: januar, daten: mitForm(Steuerform.einzeln));
      await a.oeffneHaushalt();
      await a.trageEin('Kapitalerträge im Jahr', '300');
      await a.lies(() => a.db.setzeEinstellung(Einstellung.anzahlKinder, '3'));
      await a.knopf('Speichern');
      expect(a.dialogOffen, isFalse);
      expect((await a.kapital())!.kapitalertraege, 300);
      expect(await a.einstellungen(), ('nein', 'einzeln', '3'));
    });

    testWidgets('eine geänderte Kirchensteuer der zweiten Person gilt für das Jahr',
        (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember, daten: mitForm(Steuerform.einzeln));
      await a.oeffneHaushalt();
      await a.gilt('Nur für 2026');
      await a.waehle<bool>('Kirchensteuer Petra', 'Ja');
      await a.knopf('Speichern');
      final zeile = (await a.haushalte()).single;
      expect((zeile.form, zeile.kirchensteuer1, zeile.kirchensteuer2), ('einzeln', false, true));
    });

    testWidgets('ein langer Name in einer Bezeichnung steht ganz im Tooltip', (tester) async {
      const lang = 'Petra Alexandra Musterfrauenau';
      for (final (name, erwartet) in [
        ('Petra', <String>{}),
        (
          lang,
          {
            for (final was in ['Kapitalerträge', 'Kapitalertragsteuer', 'Kirchensteuer'])
              '$was $lang',
          },
        ),
        (
          '$lang-Mustermannsen-Musterhausen',
          {
            for (final was in ['Kapitalerträge', 'Kapitalertragsteuer', 'Status', 'Kirchensteuer'])
              '$was $lang-Mustermannsen-Musterhausen',
          },
        ),
      ]) {
        final a = Steueransicht(tester);
        await a.starte(
          stichtag: dezember,
          fenster: kleinesFenster,
          daten: (u) async {
            await mitForm(Steuerform.einzeln)(u);
            await u.person(p2, PersonenCompanion(name: Value(name)));
          },
        );
        await a.oeffneHaushalt();
        await a.gilt('Nur für 2026');
        final imDialog = find.byType(Dialog);
        final gekuerzt = {
          for (final e in find.descendant(of: imDialog, matching: find.byType(RichText)).evaluate())
            if (e.renderObject case final RenderParagraph p when p.didExceedMaxLines)
              p.text.toPlainText(),
        };
        final tooltips = {
          for (final t in tester.widgetList<Tooltip>(
            find.descendant(of: imDialog, matching: find.byType(Tooltip)),
          ))
            t.message,
        };
        expect(gekuerzt, erwartet, reason: name);
        expect(tooltips, erwartet, reason: name);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('bei einer Person bleiben die ausgeblendeten Angaben der zweiten, wie sie waren',
        (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember, daten: mitForm(Steuerform.zusammen));
      await a.oeffneHaushalt();
      await a.gilt('Nur für 2026');
      await a.waehle<String>('Status Petra', 'Rentner mit Job');
      await a.waehle<bool>('Kirchensteuer Petra', 'Ja');
      await a.form(alleinText);
      await a.knopf('Speichern');
      final zeile = (await a.haushalte()).single;
      expect(
        (zeile.form, zeile.status2, zeile.kirchensteuer2),
        ('allein', 'Arbeitnehmer', false),
      );
    });

    testWidgets('ein ungültiges Feld kommt beim Speichern ins Bild', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(
        stichtag: dezember,
        fenster: kleinesFenster,
        daten: mitForm(Steuerform.einzeln),
      );
      await a.oeffneHaushalt();
      await a.trageEin('Kinder mit Kindergeld', '1,5');
      await a.knopf('Speichern');
      expect(a.dialogOffen, isTrue);
      a.pruefeFehlerImBild('Kinder mit Kindergeld', 'Ganze Zahl von 0 bis 20');
    });

    testWidgets('eine geänderte Kinderzahl hält ein vergangenes Jahr fest', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: januar, daten: mitForm(Steuerform.zusammen));
      await a.oeffneHaushalt();
      await a.trageEin('Kinder mit Kindergeld', '2');
      await a.taste(LogicalKeyboardKey.enter);
      expect(a.dialogOffen, isFalse);
      final zeile = (await a.haushalte()).single;
      expect((zeile.steuerjahr, zeile.kinder), (2026, 2));
      expect(await a.einstellungen(), ('ja', '', '0'));
    });

    testWidgets('Kapitalerträge je Person: Hälfte, Rest und abweichende Summen', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(
        stichtag: dezember,
        daten: (u) async {
          await mitForm(Steuerform.unverheiratet)(u);
          await kapital(u);
        },
      );
      await a.oeffneHaushalt();
      expect(a.inhalt('Kapitalerträge im Jahr'), '3.000,00');
      expect(a.hilfe('Kapitalerträge im Jahr'), 'leer = 0,00 € aus den Einnahmen');
      expect(a.hilfe('Kapitalertragsteuer'), 'bereits einbehalten, laut Bank');
      for (final name in ['Markus', 'Petra']) {
        expect(a.hilfe('Kapitalerträge $name'), 'leer = 1.500,00 € (Hälfte)');
        expect(a.hilfe('Kapitalertragsteuer $name'), 'leer = 50,00 € (Hälfte)');
      }

      await a.trageEin('Kapitalerträge Markus', '2.500');
      await a.trageEin('Kapitalertragsteuer Markus', '80');
      expect(a.hilfe('Kapitalerträge Markus'), 'leer = 1.500,00 € (Hälfte)');
      expect(a.hilfe('Kapitalerträge Petra'), 'leer = 500,00 € (Rest)');
      expect(a.hilfe('Kapitalertragsteuer Petra'), 'leer = 20,00 € (Rest)');
      expect(find.textContaining('Zusammen zählen so'), findsNothing);

      await a.trageEin('Kapitalerträge Petra', '1.500');
      expect(
        satz('Zusammen zählen so 4.000,00 € Kapitalerträge, im Haushalt sind es 3.000,00 €.'),
        findsOneWidget,
      );
      expect(find.textContaining('Zusammen zählen so'), findsOneWidget);
      await a.trageEin('Kapitalertragsteuer Petra', '50');
      expect(
        satz('Zusammen zählen so 130,00 € Kapitalertragsteuer, im Haushalt sind es 100,00 €.'),
        findsOneWidget,
      );
      // Der Haushaltsbetrag selbst wirkt sofort mit.
      await a.trageEin('Kapitalerträge im Jahr', '4.000');
      expect(find.textContaining('€ Kapitalerträge, im Haushalt'), findsNothing);
      await a.knopf('Speichern');
      final (markus, petra) = (
        (await a.steuerperson())!,
        (await a.steuerperson(steuerPerson2))!,
      );
      expect((markus.kapitalertraege, markus.kapitalertragsteuer), (2500, 80));
      expect((petra.kapitalertraege, petra.kapitalertragsteuer), (1500, 50));
    });

    for (final form in [Steuerform.einzeln, Steuerform.unverheiratet]) {
      testWidgets('eine zu große Zahl meldet ihr Feld, die Hilfen zählen sie nicht: ${form.name}',
          (tester) async {
        final a = Steueransicht(tester);
        await a.starte(
          stichtag: dezember,
          daten: (u) async {
            await mitForm(form)(u);
            await kapital(u);
          },
        );
        await a.oeffneHaushalt();
        for (final feld in [
          'Kapitalerträge im Jahr',
          'Kapitalertragsteuer',
          for (final name in ['Markus', 'Petra']) ...[
            'Kapitalerträge $name',
            'Kapitalertragsteuer $name',
          ],
        ]) {
          final vorher = a.inhalt(feld);
          for (final zahl in zuGross) {
            await a.trageEin(feld, zahl);
            final grund = '$feld, ${zahl.length} Stellen';
            expect(tester.takeException(), isNull, reason: grund);
            expect(find.byType(ErrorWidget), findsNothing, reason: grund);
            expect(find.textContaining('Zusammen zählen so'), findsNothing, reason: grund);
            // Wie ein leeres Feld: Vom Haushalt bleibt nichts zu teilen.
            expect(
              a.hilfe('Kapitalerträge Petra'),
              'leer = ${feld == 'Kapitalerträge im Jahr' ? '0,00' : '1.500,00'} € (Hälfte)',
              reason: grund,
            );
            expect(
              a.hilfe('Kapitalertragsteuer Petra'),
              'leer = ${feld == 'Kapitalertragsteuer' ? '0,00' : '50,00'} € (Hälfte)',
              reason: grund,
            );
            await a.knopf('Speichern');
            expect(a.dialogOffen, isTrue, reason: grund);
            expect(
              find.descendant(of: a.feld(feld), matching: find.text(zuGrossText)),
              findsOneWidget,
              reason: grund,
            );
          }
          await a.trageEin(feld, vorher);
        }
        expect((await a.kapital())!.kapitalertraege, 3000);
        await a.trageEin('Kapitalerträge im Jahr', geradeNoch);
        expect(a.hilfe('Kapitalerträge Petra'), 'leer = 499.999.999.999.999,50 € (Hälfte)');
        await a.knopf('Speichern');
        expect(a.dialogOffen, isFalse);
        expect((await a.kapital())!.kapitalertraege, 999999999999999);
        expect(tester.takeException(), isNull);
      });
    }

    for (final form in [Steuerform.einzeln, Steuerform.unverheiratet]) {
      testWidgets('was ein Kapitalfeld nicht annimmt, zählen die Hilfen nicht: ${form.name}',
          (tester) async {
        final a = Steueransicht(tester);
        await a.starte(
          stichtag: dezember,
          daten: (u) async {
            await mitForm(form)(u);
            await kapital(u);
          },
        );
        await a.oeffneHaushalt();
        for (final (eingabe, meldung) in [
          ('-5', 'Der Wert darf nicht negativ sein'),
          ('abc', 'Bitte eine Zahl angeben'),
        ]) {
          for (final (feld, ertraege, steuer) in [
            ('Kapitalerträge im Jahr', '0,00', '50,00'),
            ('Kapitalertragsteuer', '1.500,00', '0,00'),
            ('Kapitalerträge Markus', '1.500,00', '50,00'),
            ('Kapitalertragsteuer Markus', '1.500,00', '50,00'),
          ]) {
            final vorher = a.inhalt(feld);
            await a.trageEin(feld, eingabe);
            expect(
              (a.hilfe('Kapitalerträge Petra'), a.hilfe('Kapitalertragsteuer Petra')),
              ('leer = $ertraege € (Hälfte)', 'leer = $steuer € (Hälfte)'),
              reason: '$feld: $eingabe',
            );
            await a.knopf('Speichern');
            expect(a.dialogOffen, isTrue);
            expect(
              find.descendant(of: a.feld(feld), matching: find.text(meldung)),
              findsOneWidget,
              reason: '$feld: $eingabe',
            );
            await a.trageEin(feld, vorher);
          }
        }
        expect((await a.kapital())!.kapitalertraege, 3000);
      });
    }

    testWidgets('0 € je Person bleibt 0, und eine Form ohne die Felder lässt sie stehen',
        (tester) async {
      final a = Steueransicht(tester);
      await a.starte(
        stichtag: dezember,
        daten: (u) async {
          await mitForm(Steuerform.einzeln)(u);
          await kapital(u);
          await u.steuerperson(
            2026,
            p2,
            const SteuerpersonenCompanion(
              steuerklasse: Value('V'),
              kapitalertraege: Value(0),
            ),
          );
        },
      );
      await a.oeffneHaushalt();
      expect(a.inhalt('Kapitalerträge Petra'), '0,00');
      expect(a.inhalt('Kapitalertragsteuer Petra'), '');
      expect(a.hilfe('Kapitalerträge Markus'), 'leer = 3.000,00 € (Rest)');
      await a.knopf('Speichern');
      var petra = (await a.steuerperson(steuerPerson2))!;
      expect(
        (petra.kapitalertraege, petra.kapitalertragsteuer, petra.steuerklasse),
        (0, null, 'V'),
      );

      await a.oeffneHaushalt();
      await a.trageEin('Kapitalerträge Petra', '77');
      await a.form(zusammenText);
      await a.knopf('Speichern');
      petra = (await a.steuerperson(steuerPerson2))!;
      expect(petra.kapitalertraege, 0);
      expect((await a.einstellungen()).$1, 'ja');
    });

    testWidgets('fragt vor „Ab jetzt“ nach früheren Jahren; abgebrochen ist nichts geschrieben',
        (tester) async {
      final a = Steueransicht(tester);
      await a.starte(
        stichtag: dezember,
        daten: (u) async {
          await mitForm(Steuerform.zusammen)(u);
          await u.lohn(2025, p1);
        },
      );
      await a.oeffneHaushalt();
      await a.form(alleinText);
      await a.trageEin('Kapitalerträge im Jahr', '500');
      await a.knopf('Speichern');
      const frage = 'Sollen frühere Jahre die bisherigen Angaben behalten?';
      expect(find.text(frage), findsOneWidget);
      await a.textknopf('Abbrechen');
      expect(find.text(frage), findsNothing);
      expect(find.byType(HaushaltDialog), findsOneWidget);
      expect(a.gewaehlt<Steuerform>('Art der Erklärung'), Steuerform.allein);
      expect(await a.einstellungen(), ('ja', '', '0'));
      expect(await a.haushalte(), isEmpty);
      expect(await a.kapital(), isNull);

      await a.knopf('Speichern');
      await a.knopf('Speichern');
      expect(a.dialogOffen, isFalse);
      expect(find.text('Für 2025 sind die bisherigen Angaben festgehalten.'), findsOneWidget);
      expect(await a.einstellungen(), ('nein', 'allein', '0'));
      final zeile = (await a.haushalte()).single;
      expect((zeile.steuerjahr, zeile.form, zeile.festgehaltenAm), (2025, 'zusammen', dezember));
      expect((await a.kapital())!.kapitalertraege, 500);
    });

    for (final (was, stand, meldung) in [
      (
        'abgegeben',
        SteuererklaerungenCompanion(abgegebenAm: Value(tag(2026, 6, 1))),
        '2025 ist schon abgegeben und behält die bisherigen Angaben.',
      ),
      (
        'keine Erklärung',
        SteuererklaerungenCompanion(keineErklaerungAm: Value(tag(2026, 6, 1))),
        'Für 2025 sind die bisherigen Angaben festgehalten.',
      ),
    ]) {
      testWidgets('„Ab jetzt“ fragt nicht, wenn nur ein Jahr mit Stand betroffen ist: $was',
          (tester) async {
        final a = Steueransicht(tester);
        await a.starte(
          stichtag: dezember,
          daten: (u) async {
            await mitForm(Steuerform.zusammen)(u);
            await u.lohn(2025, p1);
            await u.erklaerung(2025, gemeinsam, stand);
          },
        );
        await a.oeffneHaushalt();
        await a.form(alleinText);
        await a.knopf('Speichern');
        expect(a.dialogOffen, isFalse);
        expect(find.text(meldung), findsOneWidget);
        final zeile = (await a.haushalte()).single;
        expect((zeile.steuerjahr, zeile.form, zeile.herkunft), (2025, 'zusammen', herkunftAbgabe));
      });
    }

    testWidgets('die Rückfrage nennt ein Jahr ohne Erklärung nicht „abgegeben“', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(
        stichtag: dezember,
        daten: (u) async {
          await mitForm(Steuerform.zusammen)(u);
          await u.lohn(2024, p1);
          await u.lohn(2025, p1);
          await u.erklaerung(
            2025,
            gemeinsam,
            SteuererklaerungenCompanion(keineErklaerungAm: Value(tag(2026, 6, 1))),
          );
        },
      );
      await a.oeffneHaushalt();
      await a.form(alleinText);
      await a.knopf('Speichern');
      expect(find.text('2025 (keine Erklärung)'), findsOneWidget);
      expect(find.text('2025 (schon abgegeben)'), findsNothing);
    });

    /// 2026 von Hand festgehalten, anders als in den Einstellungen.
    Future<void> festgehalten(Steuerumgebung u, {String herkunft = herkunftBewusst}) async {
      await mitForm(Steuerform.zusammen)(u);
      await kapital(u);
      await u.haushalt(2026, 'einzeln', kinder: 1, status2: 'Rentner', kirche1: true);
      await u.db.update(u.db.steuerhaushalte).write(
            SteuerhaushalteCompanion(herkunft: Value(herkunft)),
          );
    }

    testWidgets('ein festgehaltenes Jahr ändert nur sich selbst', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: mai, daten: festgehalten);
      await a.oeffneHaushalt();
      expect(
        find.text('Für 2026 festgehalten am 01.03.2027. Änderungen gelten nur für dieses Jahr.'),
        findsOneWidget,
      );
      expect(a.auswahl<bool>('Gilt'), findsNothing);
      expect(a.gewaehlt<String>('Status Petra'), 'Rentner');
      expect(a.gewaehlt<bool>('Kirchensteuer Markus'), isTrue);
      await a.form(unverheiratetText);
      await a.waehle<bool>('Kirchensteuer Markus', 'Nein');
      await a.knopf('Speichern');
      final zeile = (await a.haushalte()).single;
      expect(
        (zeile.form, zeile.kirchensteuer1, zeile.status2, zeile.festgehaltenAm),
        ('unverheiratet', false, 'Rentner', tag(2027, 3, 1)),
      );
      expect(await a.einstellungen(), ('ja', '', '0'));
    });

    testWidgets('Festhalten lösen fragt nach und behält die Kapitalerträge', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: mai, daten: festgehalten);
      await a.oeffneHaushalt();
      await a.trageEin('Kapitalerträge im Jahr', '9');
      const loesen = 'Wieder wie in den Einstellungen';
      await a.textknopf(loesen);
      expect(find.text('Angaben für 2026 lösen?'), findsOneWidget);
      expect(
        find.text('2026 rechnet danach wieder mit den Angaben aus Einstellungen und Personen. '
            'Ändern sie sich, ändert sich auch 2026.'),
        findsOneWidget,
      );
      await a.textknopf('Abbrechen');
      expect(find.byType(HaushaltDialog), findsOneWidget);
      expect(await a.haushalte(), hasLength(1));

      await a.sperre('steuerhaushalte');
      await a.textknopf(loesen);
      await a.knopf('Lösen');
      expect(find.textContaining('Die Angaben ließen sich nicht speichern. ('), findsOneWidget);
      await a.freigeben();

      await a.textknopf(loesen);
      await a.knopf('Lösen');
      expect(a.dialogOffen, isFalse);
      expect(find.text('2026 rechnet wieder wie in den Einstellungen.'), findsOneWidget);
      expect(await a.haushalte(), isEmpty);
      expect((await a.kapital())!.kapitalertraege, 3000);

      await a.oeffneHaushalt();
      expect(a.gewaehlt<Steuerform>('Art der Erklärung'), Steuerform.zusammen);
    });

    const loesenKnopf = 'Wieder wie in den Einstellungen';
    const eintrag = 'Für 2026 gibt es inzwischen einen Eintrag zur Erklärung. Die Art der '
        'Erklärung ist deshalb gesperrt. Gespeichert wurde nichts. Öffne den Dialog bitte noch '
        'einmal.';
    final abgabe = SteuererklaerungenCompanion(abgegebenAm: Value(tag(2027, 3, 1)));

    testWidgets('löst nichts, wenn die Erklärung inzwischen abgegeben ist', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: mai, daten: festgehalten);
      await a.oeffneHaushalt();
      await a.lies(() => a.u.erklaerung(2026, p1, abgabe));
      await a.textknopf(loesenKnopf);
      await a.knopf('Lösen');
      expect(a.baender(), [(StatusTyp.kritisch, eintrag)]);
      expect(await a.haushalte(), hasLength(1));
    });

    testWidgets('löst nichts, wenn die Abgabe erst nach der Prüfung eintrifft', (tester) async {
      final a = Steueransicht(tester);
      final repo = RepositoryMitAbgabe(a.db, () => a.u.erklaerung(2026, p1, abgabe));
      await a.starte(
        stichtag: mai,
        daten: festgehalten,
        dazu: [steuerRepositoryProvider.overrideWithValue(repo)],
      );
      await a.oeffneHaushalt();
      await a.textknopf(loesenKnopf);
      await a.knopf('Lösen');
      expect(a.baender(), [(StatusTyp.kritisch, eintrag)]);
      expect(await a.haushalte(), hasLength(1));
    });

    testWidgets('geöffnet, bevor die Erklärungen geladen sind, löst er kein abgegebenes Jahr',
        (tester) async {
      final frei = Completer<void>();
      final a = Steueransicht(tester)..karteLaedt = true;
      await a.starte(
        stichtag: mai,
        daten: (u) async {
          await festgehalten(u);
          await u.erklaerung(2026, p1, abgabe);
        },
        dazu: [
          steuererklaerungenProvider.overrideWith(
            (ref) => zurueckgehalten(
              ref.watch(steuererklaerungenRepositoryProvider).beobachte(),
              frei.future,
            ),
          ),
        ],
      );
      await a.oeffneHaushalt();
      expect(a.baender(), isEmpty);
      await a.textknopf(loesenKnopf);
      await a.knopf('Lösen');
      expect(find.byType(HaushaltDialog), findsOneWidget);
      expect(await a.haushalte(), hasLength(1));

      frei.complete();
      await tester.pumpAndSettle();
      expect(a.baender(), [(StatusTyp.kritisch, eintrag)]);
      expect(await a.haushalte(), hasLength(1));
    });

    testWidgets('löst nichts, wenn sich die Steuerjahre nicht lesen lassen', (tester) async {
      var kaputt = false;
      final a = Steueransicht(tester);
      await a.starte(
        stichtag: mai,
        daten: festgehalten,
        dazu: [
          personenProvider.overrideWith((ref) {
            final db = ref.watch(datenbankProvider);
            return kaputt ? Stream.error(StateError('kaputt')) : db.select(db.personen).watch();
          }),
        ],
      );
      await a.oeffneHaushalt();
      kaputt = true;
      await a.textknopf(loesenKnopf);
      await a.knopf('Lösen');
      expect(a.baender(), [
        (
          StatusTyp.kritisch,
          'Die Steuerjahre ließen sich nicht lesen. Gespeichert wurde nichts. Bitte noch einmal '
              'speichern.',
        ),
      ]);
      expect(await a.haushalte(), hasLength(1));
      kaputt = false;
      await a.textknopf(loesenKnopf);
      await a.knopf('Lösen');
      expect(a.dialogOffen, isFalse);
      expect(await a.haushalte(), isEmpty);
    });

    testWidgets('während des Lösens schließt weder Escape noch „Abbrechen“', (tester) async {
      final a = Steueransicht(tester);
      final repo = LangsamesRepository(a.db);
      await a.starte(
        stichtag: mai,
        daten: festgehalten,
        dazu: [steuerRepositoryProvider.overrideWithValue(repo)],
      );
      await a.oeffneHaushalt();
      await a.textknopf(loesenKnopf);
      await a.knopf('Lösen');
      await a.taste(LogicalKeyboardKey.escape);
      await a.textknopf('Abbrechen');
      await a.textknopf(loesenKnopf);
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.byType(HaushaltDialog), findsOneWidget);

      repo.frei.complete();
      await tester.pumpAndSettle();
      expect(a.dialogOffen, isFalse);
      expect(find.byType(SteuerScreen), findsOneWidget);
      expect(await a.haushalte(), isEmpty);
    });

    testWidgets('eine beim Lösen geöffnete Auswahl hält „Haushalt“ nicht offen', (tester) async {
      final a = Steueransicht(tester);
      final repo = LangsamesRepository(a.db);
      await a.starte(
        stichtag: mai,
        daten: festgehalten,
        dazu: [steuerRepositoryProvider.overrideWithValue(repo)],
      );
      await a.oeffneHaushalt();
      await a.textknopf(loesenKnopf);
      await a.knopf('Lösen');
      await a.tippe(a.auswahl<Steuerform>('Art der Erklärung'));
      expect(ModalRoute.of(tester.element(find.byType(HaushaltDialog)))!.isCurrent, isFalse);

      repo.frei.complete();
      await tester.pumpAndSettle();
      // Offen hielte „Speichern“ das gerade gelöste Jahr wieder fest.
      expect(tester.takeException(), isNull);
      expect(a.dialogOffen, isFalse);
      expect(find.byType(DropdownMenuItem<Steuerform>), findsNothing);
      expect(find.byType(SteuerScreen), findsOneWidget);
      expect(find.text('2026 rechnet wieder wie in den Einstellungen.'), findsOneWidget);
      expect(await a.haushalte(), isEmpty);
    });

    for (final nurFuer in [false, true]) {
      testWidgets(
          'eine beim Speichern geöffnete Auswahl hält „Haushalt“ nicht offen: '
          '${nurFuer ? 'nur für 2026' : 'ab jetzt'}', (tester) async {
        final a = Steueransicht(tester);
        final repo = LangsamAbJetzt(a.db);
        await a.starte(
          stichtag: dezember,
          daten: mitForm(Steuerform.zusammen),
          dazu: [steuerRepositoryProvider.overrideWithValue(repo)],
        );
        await a.oeffneHaushalt();
        await a.form(einzelnText);
        if (nurFuer) await a.gilt('Nur für 2026');
        await a.knopf('Speichern');
        await a.tippe(a.auswahl<Steuerform>('Art der Erklärung'));
        expect(ModalRoute.of(tester.element(find.byType(HaushaltDialog)))!.isCurrent, isFalse);

        repo.frei.complete();
        await tester.pumpAndSettle();
        // Offen gälte eine zurückgestellte Form als unverändert und bliebe
        // ungeschrieben.
        expect(tester.takeException(), isNull);
        expect(a.dialogOffen, isFalse);
        expect(find.byType(DropdownMenuItem<Steuerform>), findsNothing);
        expect(find.byType(SteuerScreen), findsOneWidget);
        expect(await a.einstellungen(), nurFuer ? ('ja', '', '0') : ('nein', 'einzeln', '0'));
        expect([for (final h in await a.haushalte()) h.form], nurFuer ? ['einzeln'] : isEmpty);
      });
    }

    for (final nurFuer in [false, true]) {
      testWidgets(
          'scheitert erst das Schließen, meldet „Haushalt“ kein gescheitertes Speichern: '
          '${nurFuer ? 'nur für 2026' : 'ab jetzt'}', (tester) async {
        final a = Steueransicht(tester);
        final repo = LangsamAbJetzt(a.db);
        await a.starte(
          stichtag: dezember,
          daten: mitForm(Steuerform.zusammen),
          dazu: [steuerRepositoryProvider.overrideWithValue(repo)],
        );
        await a.oeffneHaushalt();
        await a.form(einzelnText);
        if (nurFuer) await a.gilt('Nur für 2026');
        final fehler = druecke(tester, 'Speichern');
        await tester.pumpAndSettle();
        await legeStoerendeSeiteDarueber(tester);
        repo.frei.complete();
        await tester.pumpAndSettle();

        expect(find.textContaining('Die Angaben ließen sich nicht speichern.'), findsNothing);
        expect(fehler, hasLength(1));
        expect(await a.einstellungen(), nurFuer ? ('ja', '', '0') : ('nein', 'einzeln', '0'));
        expect([for (final h in await a.haushalte()) h.form], nurFuer ? ['einzeln'] : isEmpty);
      });
    }

    testWidgets('während des Speicherns lässt sich nicht lösen', (tester) async {
      final a = Steueransicht(tester);
      final repo = LangsamesRepository(a.db);
      await a.starte(
        stichtag: mai,
        daten: festgehalten,
        dazu: [steuerRepositoryProvider.overrideWithValue(repo)],
      );
      await a.oeffneHaushalt();
      await a.trageEin('Kinder mit Kindergeld', '4');
      await a.knopf('Speichern');
      await a.textknopf(loesenKnopf);
      expect(find.text('Angaben für 2026 lösen?'), findsNothing);

      repo.frei.complete();
      await tester.pumpAndSettle();
      expect(a.dialogOffen, isFalse);
      expect(find.byType(SteuerScreen), findsOneWidget);
      expect((await a.haushalte()).single.kinder, 4);
    });

    testWidgets('mit der Abgabe festgehalten gibt es keinen Knopf zum Lösen', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(
        stichtag: mai,
        daten: (u) async {
          await festgehalten(u, herkunft: herkunftAbgabe);
          await u.erklaerung(
            2026,
            p1,
            SteuererklaerungenCompanion(abgegebenAm: Value(tag(2027, 3, 1))),
          );
        },
      );
      await a.oeffneHaushalt();
      expect(
        find.text('Mit der Abgabe für 2026 festgehalten am 01.03.2027. Änderungen gelten nur '
            'für dieses Jahr.'),
        findsOneWidget,
      );
      expect(find.text('Wieder wie in den Einstellungen'), findsNothing);
      await a.trageEin('Kinder mit Kindergeld', '3');
      await a.knopf('Speichern');
      final zeile = (await a.haushalte()).single;
      expect((zeile.kinder, zeile.herkunft), (3, herkunftAbgabe));
    });

    for (final (was, staende) in <(String, Map<Belegperson, SteuererklaerungenCompanion>)>[
      (
        'nur ein Bescheid',
        {
          p1: SteuererklaerungenCompanion(
            bescheidVom: Value(tag(2027, 3, 1)),
            bescheidErgebnis: const Value(100),
          ),
        },
      ),
      (
        '„Keine Erklärung“',
        {p1: SteuererklaerungenCompanion(keineErklaerungAm: Value(tag(2027, 3, 1)))},
      ),
      // Womit die Angaben festgehalten wurden, steht dann nicht fest.
      (
        '„Keine Erklärung“ neben einer Abgabe',
        {
          p1: SteuererklaerungenCompanion(keineErklaerungAm: Value(tag(2027, 3, 1))),
          p2: SteuererklaerungenCompanion(abgegebenAm: Value(tag(2027, 4, 1))),
        },
      ),
    ]) {
      testWidgets('festgehalten ohne Abgabe ist von keiner die Rede: $was', (tester) async {
        final a = Steueransicht(tester);
        await a.starte(
          stichtag: mai,
          daten: (u) async {
            await festgehalten(u, herkunft: herkunftAbgabe);
            for (final MapEntry(key: person, value: stand) in staende.entries) {
              await u.erklaerung(2026, person, stand);
            }
          },
        );
        await a.oeffneHaushalt();
        expect(
          find.text('Für 2026 festgehalten am 01.03.2027. Änderungen gelten nur für dieses Jahr.'),
          findsOneWidget,
        );
        expect(find.textContaining('Mit der Abgabe'), findsNothing);
        expect(find.text('Wieder wie in den Einstellungen'), findsNothing);
      });
    }

    testWidgets('eine gemeinsame Erklärung ohne zweite Person wird nur gemeldet', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(
        stichtag: dezember,
        daten: (u) async {
          await mitForm(Steuerform.zusammen)(u);
          await u.person(p2, const PersonenCompanion(name: Value('Person 2')));
        },
      );
      await a.oeffneHaushalt();
      expect(a.gewaehlt<Steuerform>('Art der Erklärung'), Steuerform.zusammen);
      expect(a.baender(), [
        (
          StatusTyp.info,
          'Gerechnet wird wie bei Verheirateten. Lebst du allein, wähle „$alleinText“.',
        ),
      ]);
      await a.knopf('Speichern');
      expect(await a.einstellungen(), ('ja', '', '0'));
      await a.oeffneHaushalt();
      await a.form(alleinText);
      expect(a.baender(), isEmpty);
    });

    testWidgets('meldet, was inzwischen feststeht, und schreibt nichts', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: mai, daten: mitForm(Steuerform.zusammen));
      await a.oeffneHaushalt();
      await a.form(alleinText);
      await a.lies(() => a.u.haushalt(2026, 'zusammen'));
      await a.knopf('Speichern');
      expect(a.baender(), [
        (
          StatusTyp.kritisch,
          'Für 2026 sind die Angaben inzwischen festgehalten. Gespeichert wurde nichts. Öffne '
              'den Dialog bitte noch einmal.',
        ),
      ]);

      await a.lies(() => a.u.erklaerung(
            2026,
            gemeinsam,
            SteuererklaerungenCompanion(abgegebenAm: Value(tag(2027, 3, 1))),
          ));
      await a.knopf('Speichern');
      expect(a.baender(), [
        (
          StatusTyp.kritisch,
          'Für 2026 gibt es inzwischen einen Eintrag zur Erklärung. Die Art der Erklärung ist '
              'deshalb gesperrt. Gespeichert wurde nichts. Öffne den Dialog bitte noch einmal.',
        ),
      ]);
      expect((await a.haushalte()).single.form, 'zusammen');
      expect(await a.einstellungen(), ('ja', '', '0'));
      expect(await a.kapital(), isNull);
    });

    testWidgets('meldet einen Fehler beim Lesen und beim Schreiben', (tester) async {
      var kaputt = false;
      final a = Steueransicht(tester);
      await a.starte(
        stichtag: dezember,
        daten: mitForm(Steuerform.zusammen),
        dazu: [
          personenProvider.overrideWith((ref) {
            final db = ref.watch(datenbankProvider);
            return kaputt ? Stream.error(StateError('kaputt')) : db.select(db.personen).watch();
          }),
        ],
      );
      await a.oeffneHaushalt();
      await a.form(alleinText);
      kaputt = true;
      await a.knopf('Speichern');
      expect(a.baender(), [
        (
          StatusTyp.kritisch,
          'Die Steuerjahre ließen sich nicht lesen. Gespeichert wurde nichts. Bitte noch einmal '
              'speichern.',
        ),
      ]);
      kaputt = false;
      await a.sperre('steuerjahre');
      await a.knopf('Speichern');
      final (typ, text) = a.baender().single;
      expect(typ, StatusTyp.kritisch);
      expect(text, startsWith('Die Angaben ließen sich nicht speichern. ('));
      expect(text, contains('Platte voll'));
      expect(await a.einstellungen(), ('ja', '', '0'));

      await a.freigeben();
      await a.knopf('Speichern');
      expect(a.dialogOffen, isFalse);
      expect(await a.einstellungen(), ('nein', 'allein', '0'));
    });

    testWidgets('Escape verwirft, und wieder geöffnet zeigt er den neuen Stand', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: mai, daten: mitForm(Steuerform.zusammen));
      await a.oeffneHaushalt();
      await a.form(alleinText);
      await a.taste(LogicalKeyboardKey.escape);
      expect(a.dialogOffen, isFalse);
      expect(await a.einstellungen(), ('ja', '', '0'));

      await a.lies(() => SteuerRepository(a.db).speichereHaushaltAbJetzt(
            steuerjahr: 2026,
            form: Steuerform.einzeln,
            kinder: 3,
            kapitalertraege: 10,
            kapitalertragsteuer: 1,
            kapitalJePerson: const {steuerPerson2: (ertraege: 0, steuer: null)},
            am: mai,
          ));
      await tester.pumpAndSettle();
      await a.oeffneHaushalt();
      expect(a.gewaehlt<Steuerform>('Art der Erklärung'), Steuerform.einzeln);
      expect(a.inhalt('Kinder mit Kindergeld'), '3');
      expect(a.inhalt('Kapitalerträge Petra'), '0,00');
      await a.textknopf('Abbrechen');

      // Auch eine inzwischen eingetragene Erklärung kommt an.
      await a.lies(() => a.u.erklaerung(
            2026,
            p2,
            SteuererklaerungenCompanion(abgegebenAm: Value(tag(2027, 3, 1))),
          ));
      await tester.pumpAndSettle();
      await a.oeffneHaushalt();
      expect(a.baender().single.$2, startsWith('Für 2026 ist eine Erklärung abgegeben.'));
    });

    testWidgets('passt in das kleinste Fenster', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: mai, fenster: kleinesFenster, daten: festgehalten);
      await a.oeffneHaushalt();
      await a.trageEin('Kapitalerträge Markus', '4.000');
      await a.pruefeKleinesFenster(
        ['Wieder wie in den Einstellungen', 'Abbrechen', 'Speichern'],
      );
    });
  });

  group('Beleg', () {
    /// Womit der Beleg-Dialog zuletzt geschlossen hat.
    Object? schluss;

    /// Ein von Hand erfasster Beleg über 120 €.
    Future<void> reparatur(Steuerumgebung u, {Belegperson wer = gemeinsam}) =>
        u.db.into(u.db.steuerbelege).insert(SteuerbelegeCompanion.insert(
              datum: tag(2026, 4, 14),
              beschreibung: 'Dachreparatur',
              steuerkategorie: 'Handwerkerleistungen (Arbeitskosten)',
              person: Value(wer.bezeichnung),
              betrag: 120,
            ));

    /// Ein Beleg aus der Nebenkostenabrechnung mit der Nummer [nr]; die laufende
    /// hat die Nummer 2.
    Future<void> Function(Steuerumgebung) festgehalten({required int nr}) => (u) async {
          await u.einstellungForm(Steuerform.unverheiratet);
          await u.abrechnung(haushaltsnah: 320.4, zugang: tag(2026, 10, 15));
          await u.db.update(u.db.nebenkosteneckdaten).write(NebenkosteneckdatenCompanion(
                abrechnungNr: const Value(2),
                paragraf35aFestgehaltenAm: Value(tag(2026, 11, 1)),
              ));
          await u.db.into(u.db.steuerbelege).insert(SteuerbelegeCompanion.insert(
                datum: tag(2026, 10, 15),
                beschreibung: 'Treppenreinigung',
                steuerkategorie: 'Haushaltsnahe Dienstleistungen',
                person: const Value('Gemeinsam'),
                betrag: 320.4,
                steuerjahr: const Value(2025),
                herkunft: const Value('nebenkosten'),
                nebenkostenNr: Value(nr),
              ));
        };

    const dialoghinweis = 'Aus der Nebenkostenabrechnung festgehalten. Was du hier änderst, '
        'ändert die Abrechnung nicht.';
    const loeschsatz = '„Treppenreinigung“ vom 15.10.2026 über 320,40 € wird gelöscht. '
        'Der Betrag der Nebenkostenabrechnung zählt danach in keinem Steuerjahr.';

    testWidgets('sagt bei zwei Erklärungen, wie gemeinsame Belege zählen', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(
        stichtag: dezember,
        daten: (u) async {
          await u.einstellungForm(Steuerform.unverheiratet);
          await reparatur(u);
        },
      );
      await a.oeffneBeleg('Dachreparatur');
      expect(a.hilfe('Person'), 'Gemeinsam: bei beiden je zur Hälfte');
      expect(a.hilfe('Datum'), isNull);
      expect(find.text(dialoghinweis), findsNothing);
      await a.taste(LogicalKeyboardKey.escape);
      expect(a.dialogOffen, isFalse);

      await a.lies(() => a.u.einstellungForm(Steuerform.zusammen));
      await tester.pumpAndSettle();
      await a.lies(() => a.db
          .update(a.db.steuerbelege)
          .write(const SteuerbelegeCompanion(betrag: Value(99))));
      await tester.pumpAndSettle();
      await a.oeffneBeleg('Dachreparatur');
      expect(a.hilfe('Person'), isNull);
      expect(a.inhalt('Betrag'), '99,00');
      await a.textknopf('Löschen');
      expect(satz('„Dachreparatur“ vom 14.04.2026 über 99,00 € wird gelöscht.'), findsOneWidget);
    });

    /// Ob Person 2 im geöffneten Dialog zur Wahl steht.
    bool petraWaehlbar(WidgetTester tester) => tester
        .widget<DropdownButton<Belegperson>>(find.byType(DropdownButton<Belegperson>))
        .items!
        .any((i) => i.value == p2);

    for (final (was, form, wer, waehlbar) in [
      ('bei einer Person nicht', Steuerform.allein, gemeinsam, false),
      ('bei einer Person mit ihrem Beleg doch', Steuerform.allein, p2, true),
      ('bei einer gemeinsamen Erklärung immer', Steuerform.zusammen, gemeinsam, true),
    ]) {
      testWidgets('Person 2 steht zur Wahl: $was', (tester) async {
        final a = Steueransicht(tester);
        await a.starte(
          stichtag: dezember,
          daten: (u) async {
            await u.einstellungForm(form);
            await reparatur(u, wer: wer);
          },
        );
        await a.oeffneBeleg('Dachreparatur');
        expect(petraWaehlbar(tester), waehlbar);
        await a.knopf('Speichern');
        final beleg = await a.lies(() => a.db.select(a.db.steuerbelege).getSingle());
        expect(beleg.person, wer.bezeichnung);
      });
    }

    testWidgets('bei einer nur angenommenen einen Person bleibt Person 2 wählbar',
        (tester) async {
      final a = Steueransicht(tester);
      await a.starte(
        stichtag: dezember,
        daten: (u) => u.person(p2, const PersonenCompanion(name: Value('Person 2'))),
      );
      await a.tippe(find.widgetWithText(FilledButton, 'Beleg erfassen'));
      expect(petraWaehlbar(tester), isTrue);
    });

    testWidgets('ein festgehaltener Beleg behält beim Ändern sein Steuerjahr', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember, jahr: 2025, daten: festgehalten(nr: 2));
      await a.oeffneBeleg('Treppenreinigung');
      expect(find.text(dialoghinweis), findsOneWidget);
      expect(a.hilfe('Datum'), 'zählt für 2025');
      await a.waehle<Belegperson>('Person', 'Petra');
      await a.trageEin('Betrag', '300');
      await a.taste(LogicalKeyboardKey.enter);
      expect(a.dialogOffen, isFalse);
      // Er bleibt in der Liste seines Steuerjahres, also gibt es keine Meldung.
      expect(find.byType(SnackBar), findsNothing);
      final beleg = await a.lies(() => a.db.select(a.db.steuerbelege).getSingle());
      expect(
        (beleg.betrag, beleg.person, beleg.steuerjahr, beleg.herkunft, beleg.nebenkostenNr),
        (300, 'Person 2', 2025, 'nebenkosten', 2),
      );
    });

    testWidgets('„zählt für 2025“ folgt dem Datum im Feld', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember, jahr: 2025, daten: festgehalten(nr: 2));
      await a.oeffneBeleg('Treppenreinigung');
      await a.trageEin('Datum', '31.12.2025');
      expect(a.hilfe('Datum'), isNull);
      await a.trageEin('Datum', '01.01.2026');
      expect(a.hilfe('Datum'), 'zählt für 2025');
    });

    testWidgets('Beträge werden auf den Cent geprüft und gespeichert', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember, daten: reparatur);
      await a.oeffneBeleg('Dachreparatur');
      await a.trageEin('Betrag', '0,004');
      await a.knopf('Speichern');
      expect(find.text('Betrag muss größer als 0 sein'), findsOneWidget);
      await a.trageEin('Betrag', '12,346');
      await a.trageEin('Erstattung', '1,234');
      await a.knopf('Speichern');
      final beleg = await a.lies(() => a.db.select(a.db.steuerbelege).getSingle());
      expect((beleg.betrag, beleg.erstattung), (12.35, 1.23));
    });

    testWidgets('ein Betrag mit mehr als 15 Stellen vor dem Komma wird nicht gespeichert',
        (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember, daten: reparatur);
      await a.oeffneBeleg('Dachreparatur');
      for (final zahl in zuGross) {
        await a.trageEin('Betrag', zahl);
        await a.trageEin('Erstattung', zahl);
        await a.knopf('Speichern');
        expect(a.dialogOffen, isTrue);
        expect(find.text(zuGrossText), findsNWidgets(2), reason: '${zahl.length} Stellen');
      }
      await a.trageEin('Betrag', geradeNoch);
      await a.knopf('Speichern');
      expect(a.dialogOffen, isTrue);
      expect(find.text(zuGrossText), findsOneWidget);
      await a.trageEin('Betrag', '12');
      var beleg = await a.lies(() => a.db.select(a.db.steuerbelege).getSingle());
      expect((beleg.betrag, beleg.erstattung), (120, 0));
      await a.trageEin('Erstattung', '');
      await a.knopf('Speichern');
      expect(a.dialogOffen, isFalse);
      beleg = await a.lies(() => a.db.select(a.db.steuerbelege).getSingle());
      expect((beleg.betrag, beleg.erstattung), (12, 0));
    });

    testWidgets('Löschen aus der laufenden Abrechnung nennt den Weg zurück', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember, jahr: 2025, daten: festgehalten(nr: 2));
      await a.oeffneBeleg('Treppenreinigung');
      await a.textknopf('Löschen');
      expect(
        satz('$loeschsatz Zurückholen kannst du ihn in „Zähler & Nebenkosten“ mit „Festhalten '
            'lösen“.'),
        findsOneWidget,
      );
      await a.textknopf('Abbrechen');
      expect(await a.lies(() => a.db.select(a.db.steuerbelege).get()), hasLength(1));
    });

    testWidgets('Löschen aus einer früheren Abrechnung verspricht keinen', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember, jahr: 2025, daten: festgehalten(nr: 1));
      await a.oeffneBeleg('Treppenreinigung');
      await a.textknopf('Löschen');
      expect(satz(loeschsatz), findsOneWidget);
      await a.knopf('Löschen');
      expect(a.dialogOffen, isFalse);
      expect(await a.lies(() => a.db.select(a.db.steuerbelege).get()), isEmpty);
    });

    testWidgets('Fehler beim Speichern und Löschen stehen im Dialog', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember, daten: reparatur);
      await a.oeffneBeleg('Dachreparatur');
      await a.sperre('steuerbelege');
      await a.knopf('Speichern');
      expect(find.textContaining('Das ließ sich nicht speichern. ('), findsOneWidget);
      await a.textknopf('Löschen');
      await a.textknopf('Löschen');
      expect(find.textContaining('Das ließ sich nicht löschen. ('), findsOneWidget);
      await a.freigeben();
      await a.knopf('Speichern');
      expect(a.dialogOffen, isFalse);
    });

    testWidgets('ist der Beleg inzwischen gelöscht, sagt es der Dialog', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember, daten: reparatur);
      await a.oeffneBeleg('Dachreparatur');
      await a.lies(() => a.db.delete(a.db.steuerbelege).go());
      await tester.pumpAndSettle();
      await a.trageEin('Betrag', '130');
      await a.knopf('Speichern');
      expect(find.byType(BelegDialog), findsOneWidget);
      expect(find.text('Diesen Beleg gibt es nicht mehr.'), findsOneWidget);
      expect(await a.lies(() => a.db.select(a.db.steuerbelege).get()), isEmpty);
    });

    testWidgets('passt in das kleinste Fenster', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(
        stichtag: dezember,
        jahr: 2025,
        fenster: kleinesFenster,
        daten: festgehalten(nr: 2),
      );
      await a.oeffneBeleg('Treppenreinigung');
      await a.pruefeKleinesFenster(['Löschen', 'Abbrechen', 'Speichern']);
    });

    const nurArbeitskosten = 'Trage nur Arbeits-, Maschinen- und Fahrtkosten ein, nicht das '
        'Material. Bar bezahlte Rechnungen zählen nicht. Hebe Rechnung und Kontoauszug auf.';

    testWidgets('auch von Hand erfasst steht der Hinweis zur Kategorie da', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember, fenster: const Size(1440, 1400));
      await a.tippe(find.widgetWithText(FilledButton, 'Beleg erfassen'));
      expect(a.fokus(), 'Beschreibung');
      expect(a.baender(), isEmpty);
      expect(a.hilfe('Betrag'), isNull);
      await a.waehle<String>('Steuerkategorie', 'Handwerkerleistungen (Arbeitskosten)');
      expect(a.baender(), [(StatusTyp.info, nurArbeitskosten)]);
      await a.trageEin('Datum', '22.12.2026');
      expect(a.baender().single.$2, startsWith('$nurArbeitskosten Es zählt der Tag der Zahlung.'));
      await a.trageEin('Datum', '21.12.2026');
      expect(a.baender(), [(StatusTyp.info, nurArbeitskosten)]);
      await a.waehle<String>('Steuerkategorie', 'Arbeitsmittel');
      expect(a.baender(), isEmpty);
    });

    testWidgets('bei einem Beleg aus der Abrechnung entfällt der zu § 35a', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember, jahr: 2025, daten: festgehalten(nr: 2));
      await a.oeffneBeleg('Treppenreinigung');
      expect(a.baender(), isEmpty);
    });

    /// Der gespeicherte Beleg „Dachreparatur“, geöffnet mit [quelle].
    Future<Steueransicht> mitQuelle(WidgetTester tester, Belegquelle? quelle) async {
      final a = Steueransicht(tester);
      await a.starte(
        stichtag: dezember,
        daten: (u) async {
          await reparatur(u);
          await u.db.update(u.db.steuerbelege).write(SteuerbelegeCompanion(
                herkunft: Value(quelle is Zahlungsquelle ? 'zahlung' : 'buchung'),
                buchungId: Value(quelle is Zahlungsquelle ? null : 7),
                zahlungId: Value(quelle is Zahlungsquelle ? 7 : null),
              ));
        },
      );
      final zeile = await a.lies(() => a.db.select(a.db.steuerbelege).getSingle());
      schluss = null;
      unawaited(showDialog<Object?>(
        context: tester.element(find.byType(SteuerScreen)),
        builder: (_) => BelegDialog(
          bisher: Steuerbeleg(
            id: zeile.id,
            datum: zeile.datum,
            beschreibung: zeile.beschreibung,
            kategorie: zeile.steuerkategorie,
            person: gemeinsam,
            betrag: zeile.betrag,
            herkunft: zeile.herkunft,
          ),
          quelle: quelle,
          vorgabeDatum: zeile.datum,
          namen: const ('Markus', 'Petra'),
        ),
      ).then((wert) => schluss = wert));
      await tester.pumpAndSettle();
      return a;
    }

    final buchung = Buchungsquelle(BuchungZeile(
      id: 7,
      datum: tag(2026, 4, 12),
      beschreibung: 'Dachdecker',
      kategorie: 'Wohnen',
      typ: 'Ausgabe',
      betrag: 480,
    ));
    final zahlung = Zahlungsquelle(ZahlungZeile(
      id: 7,
      datum: tag(2026, 4, 12),
      zahlungsart: 'Vertragszahlung',
      zuordnung: 'Hausreinigung',
      betrag: 85,
      notiz: '',
      gezahltVon: 'Gemeinsam',
    ));
    const geloescht = '„Dachreparatur“ vom 14.04.2026 über 120,00 € wird gelöscht.';

    for (final (was, quelle, herkunft, bleibt) in [
      (
        'Buchung',
        buchung,
        'Aus der Buchung vom 12.04.2026 über 480,00 € übernommen. Änderungen hier ändern die '
            'Buchung nicht.',
        ' Die Buchung bleibt.',
      ),
      (
        'Zahlung',
        zahlung,
        'Aus der Zahlung für „Hausreinigung“ vom 12.04.2026 über 85,00 € übernommen. Änderungen '
            'hier ändern die Zahlung nicht.',
        ' Die Zahlung bleibt.',
      ),
      ('nicht mehr vorhanden', null, null, ''),
    ]) {
      testWidgets('nennt beim Bearbeiten und Löschen seine Quelle: $was', (tester) async {
        final a = await mitQuelle(tester, quelle);
        if (herkunft == null) {
          expect(find.textContaining('übernommen'), findsNothing);
        } else {
          expect(satz(herkunft), findsOneWidget);
        }
        expect(a.hilfe('Betrag'), isNull);
        expect(a.baender(), [(StatusTyp.info, nurArbeitskosten)]);
        await a.textknopf('Löschen');
        expect(satz('$geloescht$bleibt'), findsOneWidget);
        await a.textknopf('Löschen');
        expect(a.dialogOffen, isFalse);
        expect(await a.lies(() => a.db.select(a.db.steuerbelege).get()), isEmpty);
      });
    }

    testWidgets('Bearbeiten lässt die Verbindung stehen und schließt mit dem Jahr',
        (tester) async {
      final a = await mitQuelle(tester, zahlung);
      await a.trageEin('Datum', '30.12.2025');
      await a.trageEin('Betrag', '500');
      expect(a.baender(), hasLength(1));
      await a.knopf('Speichern');
      expect(schluss, 2025);
      final z = await a.lies(() => a.db.select(a.db.steuerbelege).getSingle());
      expect((z.betrag, z.herkunft, z.buchungId, z.zahlungId), (500, 'zahlung', null, 7));
    });

    testWidgets('der Fehler unter „Erstattung“ steht ganz da', (tester) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember, daten: reparatur);
      await a.oeffneBeleg('Dachreparatur');
      await a.trageEin('Erstattung', '-5');
      await a.knopf('Speichern');
      final fehler = find.text('Der Wert darf nicht negativ sein');
      final absatz = tester.renderObject<RenderParagraph>(
        find.descendant(of: fehler, matching: find.byType(RichText)),
      );
      expect(absatz.didExceedMaxLines, isFalse);
      // Zwei Zeilen der kleinen Schrift.
      expect(absatz.size.height, 32);
    });
  });

  group('Renten', () {
    /// Öffnet [dialog] im kleinsten Fenster.
    Future<Steueransicht> offen(WidgetTester tester, Widget dialog) async {
      final a = Steueransicht(tester);
      await a.starte(stichtag: dezember, fenster: kleinesFenster);
      unawaited(showDialog<void>(
        context: tester.element(find.byType(SteuerScreen)),
        builder: (_) => dialog,
      ));
      await tester.pumpAndSettle();
      return a;
    }

    RentenDialog renten({String? hinweis}) => hinweis == null
        ? RentenDialog(
            person: steuerPerson1,
            name: 'Markus',
            regelaltersrente: null,
            kalenderStart: dezember,
          )
        : RentenDialog(
            person: steuerPerson1,
            name: 'Markus',
            regelaltersrente: null,
            kalenderStart: dezember,
            hinweis: hinweis,
          );

    testWidgets('das oberste ungültige Feld steht nach „Speichern“ im Bild', (tester) async {
      final a = await offen(tester, renten());
      await a.trageEin('Rentenbeginn', 'quatsch');
      await a.trageEin('Ertragsanteil private Rente', '120');
      await a.knopf('Speichern');
      expect(a.dialogOffen, isTrue);
      a.pruefeFehlerImBild('Rentenbeginn', 'Datum als TT.MM.JJJJ');
      expect(await a.lies(() => a.db.select(a.db.rentenangaben).get()), isEmpty);
    });

    testWidgets('liegt es außerhalb des Bildes, rollt der Dialog dorthin', (tester) async {
      // Der lange Text schiebt die Felder unter den Rand des Fensters.
      final a = await offen(
        tester,
        renten(hinweis: List.filled(30, 'Monatsrenten laut Bescheid.').join('\n')),
      );
      await a.trageEin('Rentenbeginn', 'quatsch');
      final lage = tester
          .state<ScrollableState>(
            find.ancestor(of: a.feld('Rentenbeginn'), matching: find.byType(Scrollable)).first,
          )
          .position;
      lage.jumpTo(0);
      await tester.pumpAndSettle();
      expect(find.text('Rentenbeginn').hitTestable(), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(a.dialogOffen, isTrue);
      a.pruefeFehlerImBild('Rentenbeginn', 'Datum als TT.MM.JJJJ');
    });

    RentenanpassungDialog anpassung() => RentenanpassungDialog(
          person: steuerPerson1,
          name: 'Markus',
          verlauf: Rentenverlauf(
            ausgangswerte: const Rentenbetraege(gesetzlich: 1000, betrieb: 0, privat: 0),
            anpassungen: const [],
          ),
          kalenderStart: dezember,
        );

    /// Jedes der [felder] weist eine zu große Zahl ab und nimmt die größte erlaubte.
    Future<void> pruefeGrenze(Steueransicht a, List<String> felder) async {
      for (final zahl in zuGross) {
        for (final feld in felder) {
          await a.trageEin(feld, zahl);
        }
        await a.knopf('Speichern');
        expect(a.dialogOffen, isTrue);
        expect(find.text(zuGrossText), findsNWidgets(felder.length));
      }
      for (final feld in felder) {
        await a.trageEin(feld, geradeNoch);
      }
    }

    testWidgets('eine zu große Rente meldet ihr Feld, die größte erlaubte zeichnet weiter',
        (tester) async {
      final a = await offen(tester, renten());
      await a.trageEin('Rentenbeginn', '01.01.2020');
      // Der Anteil in Prozent hat seine eigene, engere Grenze.
      await a.trageEin('Ertragsanteil private Rente', zuGross.first);
      await a.knopf('Speichern');
      expect(find.text('Höchstens 100'), findsOneWidget);
      await a.trageEin('Ertragsanteil private Rente', '18');
      await pruefeGrenze(a, [
        'Gesetzliche Rente im Monat',
        'Betriebsrente im Monat',
        'Private Rente im Monat',
        'Rentenfreibetrag laut Bescheid',
      ]);
      expect(await a.lies(() => a.db.select(a.db.rentenangaben).get()), isEmpty);
      await a.trageEin('Rentenfreibetrag laut Bescheid', '');
      await a.knopf('Speichern');
      expect(a.dialogOffen, isFalse);
      final zeile = await a.lies(() => a.db.select(a.db.rentenangaben).getSingle());
      expect(zeile.gesetzlicheRente, 999999999999999);
      for (final bereich in ['Renten & Kapital', 'Übersicht']) {
        await a.bereich(bereich);
        expect(tester.takeException(), isNull, reason: bereich);
        expect(find.textContaining('∞'), findsNothing, reason: bereich);
      }
    });

    testWidgets('auch in der Rentenanpassung meldet eine zu große Zahl ihr Feld', (tester) async {
      final a = await offen(tester, anpassung());
      await a.trageEin('Gültig ab', '01.01.2027');
      await pruefeGrenze(a, [
        'Gesetzliche Rente im Monat',
        'Betriebsrente im Monat',
        'Private Rente im Monat',
      ]);
      expect(await a.lies(() => a.db.select(a.db.rentenanpassungen).get()), isEmpty);
      await a.knopf('Speichern');
      expect(a.dialogOffen, isFalse);
      final zeile = await a.lies(() => a.db.select(a.db.rentenanpassungen).getSingle());
      expect(zeile.gesetzlicheRente, 999999999999999);
      expect(tester.takeException(), isNull);
    });

    testWidgets('auch die Rentenanpassung zeigt das ungültige Feld', (tester) async {
      final a = await offen(tester, anpassung());
      await a.knopf('Speichern');
      expect(a.dialogOffen, isTrue);
      a.pruefeFehlerImBild('Gültig ab', 'Bitte ein Datum angeben');
      expect(await a.lies(() => a.db.select(a.db.rentenanpassungen).get()), isEmpty);
    });

    testWidgets('scheitert das Speichern, bleiben die Renten mit ihren Eingaben offen',
        (tester) async {
      final a = await offen(tester, renten());
      await a.trageEin('Gesetzliche Rente im Monat', '1.240');
      await a.sperre('rentenangaben');
      await a.knopf('Speichern');
      final zeile = find.textContaining('Das ließ sich nicht speichern. (');
      expect(zeile.hitTestable(), findsOneWidget);
      expect(tester.widget<Text>(zeile).data, contains('Platte voll'));
      expect(a.inhalt('Gesetzliche Rente im Monat'), '1.240');
      await a.freigeben();
      await a.knopf('Speichern');
      expect(a.dialogOffen, isFalse);
      final z = await a.lies(() => a.db.select(a.db.rentenangaben).getSingle());
      expect(z.gesetzlicheRente, 1240);
    });

    testWidgets('ebenso die Rentenanpassung, auch beim Löschen', (tester) async {
      final a = await offen(
        tester,
        RentenanpassungDialog(
          person: steuerPerson1,
          name: 'Markus',
          verlauf: Rentenverlauf(
            ausgangswerte: const Rentenbetraege(gesetzlich: 1000, betrieb: 0, privat: 0),
            anpassungen: const [],
          ),
          kalenderStart: dezember,
          bisher: RentenanpassungZeile(
            person: steuerPerson1,
            gueltigAb: tag(2026, 7, 1),
            gesetzlicheRente: 1100,
            betriebsrente: 0,
            privateRente: 0,
          ),
        ),
      );
      await a.lies(() => a.db.into(a.db.rentenanpassungen).insert(
            RentenanpassungenCompanion.insert(
              person: steuerPerson1,
              gueltigAb: tag(2026, 7, 1),
              gesetzlicheRente: const Value(1100),
            ),
          ));
      await tester.pumpAndSettle();
      await a.sperre('rentenanpassungen');
      await a.trageEin('Gesetzliche Rente im Monat', '1.286,38');
      await a.knopf('Speichern');
      expect(find.textContaining('Das ließ sich nicht speichern. (').hitTestable(), findsOneWidget);
      expect(a.inhalt('Gesetzliche Rente im Monat'), '1.286,38');

      // Ein Nein lässt die Knöpfe frei und schreibt nichts.
      await a.textknopf('Löschen');
      await a.textknopf('Abbrechen');
      expect(find.textContaining('Das ließ sich nicht'), findsNothing);
      await a.textknopf('Löschen');
      await a.textknopf('Löschen');
      expect(find.textContaining('Das ließ sich nicht löschen. (').hitTestable(), findsOneWidget);
      expect(await a.lies(() => a.db.select(a.db.rentenanpassungen).get()), hasLength(1));

      await a.freigeben();
      await a.textknopf('Löschen');
      await a.textknopf('Löschen');
      expect(a.dialogOffen, isFalse);
      expect(await a.lies(() => a.db.select(a.db.rentenanpassungen).get()), isEmpty);
    });
  });
}
