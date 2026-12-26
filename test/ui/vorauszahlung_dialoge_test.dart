// Die Dialoge und Rückfragen zu den Vorauszahlungen, jeder für sich geöffnet:
// Vorbelegung, Prüfungen, Speichern, Meldungen und gescheitertes Schreiben.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart' show uhrProvider;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/vorauszahlungen_repository.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/domain/steuer/vorauszahlungen.dart';
import 'package:finanzplanung/domain/termine/zahltermine.dart';
import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/posten/posten_anbieter.dart';
import 'package:finanzplanung/ui/steuer/vorauszahlung_dialoge.dart';
import 'package:finanzplanung/ui/steuer/vorauszahlungen_anbieter.dart';
import 'package:finanzplanung/ui/widgets/dialograhmen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'steuerumgebung.dart';

const _neueRaten = 'Vorauszahlungen 2027';
const _einzelne = 'Einzelne Vorauszahlung 2027';
const _bearbeiten = 'Vorauszahlung bearbeiten';
const _bezahlt = 'Vorauszahlung bezahlt';
const _zuordnen = 'Ausgabe zuordnen';
const _doppelt = 'Rate schon eingetragen';
const _loeschen = 'Vorauszahlung löschen?';

const _est = 'Einkommensteuer je Termin';
const _soli = 'Solidaritätszuschlag je Termin';
const _kirche = 'Kirchensteuer je Termin';
const _keinBetrag = 'Trag mindestens einen Betrag ein.';
const _verschieden = 'Beträge je Termin verschieden';
const _schonBezahlt = 'Vergangene Termine sind schon bezahlt';

const _nurAusgabe = 'Im Jahresplan zählt weiter nur die Ausgabe. Ordnest du sie zu, erinnert die '
    'App an jede Rate nur einmal.';
const _ohneAusgabe = 'Ohne zugeordnete Ausgabe steht die Zahlung nur im Jahresplan, wenn du sie '
    'dort eingetragen hast.';
const _nochKeine = 'Es gibt noch keine Ausgabe dafür. Du kannst sie unter „Einnahmen & Ausgaben“ '
    'anlegen und später zuordnen.';

/// Schreibt wie das echte, zählt mit, scheitert auf Wunsch und wartet auf [tor].
class _Testrepository extends VorauszahlungenRepository {
  _Testrepository(super.db);

  Object? fehler;
  Completer<void>? tor;

  /// Was aufgerufen wurde, der Reihe nach.
  final aufrufe = <String>[];

  Future<T> _mit<T>(String name, Future<T> Function() echt) async {
    aufrufe.add(name);
    await tor?.future;
    if (fehler case final f?) throw f;
    return echt();
  }

  @override
  Future<List<int>> anlegen(List<NeueRate> raten, {bool auchDoppelte = false}) =>
      _mit('anlegen', () => super.anlegen(raten, auchDoppelte: auchDoppelte));

  @override
  Future<void> aendern(int id, Ratenangaben angaben, {bool auchDoppelte = false}) =>
      _mit('aendern', () => super.aendern(id, angaben, auchDoppelte: auchDoppelte));

  @override
  Future<void> loeschen(int id) => _mit('loeschen', () => super.loeschen(id));

  @override
  Future<void> bezahltSetzen(int id, DateTime am) =>
      _mit('bezahltSetzen', () => super.bezahltSetzen(id, am));

  @override
  Future<DateTime?> bezahltZuruecknehmen(int id) =>
      _mit('bezahltZuruecknehmen', () => super.bezahltZuruecknehmen(id));

  @override
  Future<void> ausgabeZuordnen(List<int> ids, int? ausgabeId) =>
      _mit('ausgabeZuordnen', () => super.ausgabeZuordnen(ids, ausgabeId));
}

/// Eine leere Seite, von der aus die Dialoge aufgehen.
class _Rahmen {
  _Rahmen(this.tester);

  final WidgetTester tester;
  final u = Steuerumgebung();
  late final repo = _Testrepository(u.db);
  final _seite = ValueNotifier('Steuer');
  late BuildContext kontext;

  AppDatenbank get db => u.db;

  Future<void> starte({
    DateTime? stichtag,
    Steuerform form = Steuerform.allein,
    Future<void> Function(Steuerumgebung u)? daten,
    List<Override> dazu = const [],
    Size fenster = const Size(1440, 1200),
  }) async {
    final heute = stichtag ?? tag(2027, 1, 20);
    tester.view.physicalSize = fenster;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      // Eine Rate wird an ihr selbst abgehakt, nie in der Liste der Termine.
      expect(await db.select(db.erledigteTermine).get(), isEmpty);
      await db.close();
    });
    await tester.runAsync(() async {
      await u.vorbereiten();
      await u.namen();
      await u.einstellungForm(form);
      await daten?.call(u);
    });
    await tester.pumpWidget(ProviderScope(
      retry: (_, _) => null,
      overrides: [
        datenbankProvider.overrideWithValue(db),
        stichtagProvider.overrideWithValue(heute),
        uhrProvider.overrideWithValue(() => DateTime(heute.year, heute.month, heute.day, 8)),
        vorauszahlungenRepositoryProvider.overrideWithValue(repo),
        ...dazu,
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: appThema(),
        locale: const Locale('de', 'DE'),
        supportedLocales: const [Locale('de', 'DE')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: _seite,
            builder: (_, name, _) => Builder(
              key: ValueKey(name),
              builder: (context) {
                if (name == 'Steuer') kontext = context;
                return Text(name);
              },
            ),
          ),
        ),
      ),
    ));
    await ruhe();
  }

  /// Auch was ohne ein neues Bild lädt, ist danach fertig.
  Future<void> ruhe() async {
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  /// Der Nutzer wechselt in ein anderes Modul: Die Seite darunter ist weg.
  Future<void> wechsleModul() async {
    _seite.value = 'Jahresplan';
    await ruhe();
    expect(kontext.mounted, isFalse);
  }

  Future<void> oeffne(Future<void> Function(BuildContext context) wie) async {
    unawaited(wie(kontext));
    await ruhe();
  }

  Future<void> plan({DateTime? nachBescheid}) => oeffne(
        (c) => zeigeVorauszahlungen(c, steuerjahr: 2027, nachBescheid: nachBescheid),
      );

  Future<void> einzelne([Vorauszahlung? bisher]) =>
      oeffne((c) => zeigeEinzelneRate(c, steuerjahr: 2027, bisher: bisher));

  Future<void> zuordnen(int id) async {
    final gelesen = await rate(id);
    await oeffne((c) => zeigeAusgabeZuordnen(c, gelesen));
  }

  // ---- Daten ----

  Future<List<Vorauszahlung>> raten() async => (await tester.runAsync(() async => ratenSortiert([
        for (final z in await db.select(db.steuervorauszahlungen).get()) ?vorauszahlungAus(z),
      ])))!;

  Future<Vorauszahlung> rate(int id) async => (await raten()).singleWhere((r) => r.id == id);

  /// Jede gespeicherte Zeile, die ein Dialog ändern könnte.
  Future<List<Object>> bestand() async => (await tester.runAsync(() async => [
        ...await db.select(db.steuervorauszahlungen).get(),
        ...await db.select(db.ausgaben).get(),
        ...await db.select(db.erledigteTermine).get(),
      ]))!;

  Future<void> sql(String befehl) => tester.runAsync(() => db.customStatement(befehl));

  // ---- Bedienen ----

  Finder feld(String name, {int nummer = 0}) =>
      find.widgetWithText(TextFormField, name).at(nummer);

  Future<void> fuelle(String name, String text, {int nummer = 0}) async {
    await tester.ensureVisible(feld(name, nummer: nummer));
    await tester.enterText(feld(name, nummer: nummer), text);
    await tester.pump();
  }

  TextEditingController _controller(String name, int nummer) => tester
      .widget<EditableText>(
        find.descendant(of: feld(name, nummer: nummer), matching: find.byType(EditableText)),
      )
      .controller;

  String inhalt(String name, {int nummer = 0}) => _controller(name, nummer).text;
  TextSelection markiert(String name) => _controller(name, 0).selection;

  String? feldfehler(String name) => tester
      .widgetList<InputDecorator>(find.byType(InputDecorator))
      .firstWhere((d) => d.decoration.labelText == name)
      .decoration
      .errorText;

  Future<void> tippe(Finder ziel) async {
    await tester.ensureVisible(ziel);
    await ruhe();
    await tester.tap(ziel);
    await ruhe();
  }

  Finder knopf(String text) => find.widgetWithText(FilledButton, text).last;
  Future<void> haupt(String text) => tippe(knopf(text));
  Future<void> neben(String text) => tippe(find.widgetWithText(TextButton, text).last);

  Finder kaestchen(String text) => find.widgetWithText(CheckboxListTile, text);
  Future<void> hake(String text) => tippe(kaestchen(text));
  bool angehakt(String text) => tester.widget<CheckboxListTile>(kaestchen(text)).value!;

  /// Die angehakten Termine unter [tage].
  List<String> termine(List<String> tage) => [
        for (final t in tage)
          if (angehakt(t)) t,
      ];

  final personenfeld = find.byType(DropdownButtonFormField<Belegperson>);
  final ausgabefeld = find.byType(DropdownButtonFormField<int?>);

  /// Was gewählt ist – `null` ohne Wahl –, dahinter die Texte aller Einträge.
  List<String?> auswahl<T>(Finder feld) {
    final knopf = tester.widget<DropdownButton<T>>(
      find.descendant(of: feld, matching: find.byType(DropdownButton<T>)),
    );
    String text(DropdownMenuItem<T> e) =>
        ohneNbsp(e.child is Tooltip ? (e.child as Tooltip).message! : (e.child as Text).data!);
    return [
      knopf.items!.where((e) => e.value == knopf.value).map(text).firstOrNull,
      ...knopf.items!.map(text),
    ];
  }

  List<String?> personen() => auswahl<Belegperson>(personenfeld);
  List<String?> ausgaben() => auswahl<int?>(ausgabefeld);

  Future<void> waehlePerson(String name) async {
    await tippe(personenfeld);
    await tippe(find.text(name).last);
  }

  Future<void> waehleAusgabe(String text) async {
    await tippe(ausgabefeld);
    await tippe(find.text(mitBetrag(text)).last);
  }

  Future<void> taste(LogicalKeyboardKey taste) async {
    await tester.sendKeyEvent(taste);
    await ruhe();
  }

  /// Tippt zweimal, bevor ein Bild den ersten Klick zeigt.
  Future<void> doppelklick(Finder ziel) async {
    await tester.ensureVisible(ziel);
    await ruhe();
    await tester.tap(ziel);
    await tester.tap(ziel, warnIfMissed: false);
    await ruhe();
  }

  void zeigt(String text) => expect(find.text(mitBetrag(text)), findsOneWidget, reason: text);
  void zeigtNicht(String text) => expect(find.text(mitBetrag(text)), findsNothing, reason: text);

  /// Wie [zeigt], und zwar im sichtbaren Teil des Dialogs.
  void imBild(String text) =>
      expect(find.text(mitBetrag(text)).hitTestable(), findsOneWidget, reason: text);

  void offen(String titel) => expect(find.text(titel), findsOneWidget, reason: titel);
  void zu() => expect(find.byType(Dialograhmen), findsNothing);

  /// Die Meldung am unteren Rand; `null`, wenn keine da ist.
  String? meldung() {
    final leisten = tester.widgetList<SnackBar>(find.byType(SnackBar));
    return leisten.isEmpty ? null : ohneNbsp((leisten.single.content as Text).data!);
  }
}

/// Ein Satz mit Beträgen, wie die App ihn zeigt: Vor dem „€“ steht ein
/// geschütztes Leerzeichen.
String mitBetrag(String satz) => satz.replaceAll(' €', '\u00A0€');
String ohneNbsp(String text) => text.replaceAll('\u00A0', ' ');

/// Eine vierteljährliche Ausgabe, wenn nichts anderes dasteht.
Future<int> _ausgabe(
  Steuerumgebung u, {
  String name = 'Steuervorauszahlung',
  String kategorie = 'Steuern',
  double betrag = 275,
  String intervall = 'vierteljährlich',
  DateTime? beginn,
  DateTime? ende,
}) =>
    u.db.into(u.db.ausgaben).insert(AusgabenCompanion.insert(
          bezeichnung: name,
          kategorie: kategorie,
          art: 'Fix',
          betrag: betrag,
          intervall: intervall,
          beginn: Value(beginn ?? tag(2027, 3, 15)),
          ende: Value(ende),
        ));

const _tage = ['10.03.2027', '10.06.2027', '10.09.2027', '10.12.2027'];

void main() {
  group('Welches Jahr nach einem Bescheid', () {
    for (final (bescheid, stichtag, jahr) in [
      (2026, tag(2027, 9, 15), 2027),
      // Der letzte Termin selbst zählt noch mit.
      (2026, tag(2027, 12, 10), 2027),
      (2026, tag(2027, 12, 11), 2028),
      // Der 10.12.2028 ist ein Sonntag; gezahlt wird am Montag.
      (2026, tag(2028, 12, 11), 2028),
      (2026, tag(2028, 12, 12), 2029),
      (2024, tag(2027, 2, 1), 2027),
      (2027, tag(2027, 5, 1), 2028),
      (2028, tag(2027, 5, 1), 2029),
    ]) {
      test('Bescheid $bescheid am ${stichtag.day}.${stichtag.month}.${stichtag.year}: $jahr', () {
        expect(vorauszahlungsjahrNachBescheid(bescheidjahr: bescheid, stichtag: stichtag), jahr);
      });
    }
  });

  group('Vorauszahlungen eines Jahres', () {
    testWidgets('eine Person: Texte, Fokus, vier gleiche Raten', (tester) async {
      final r = _Rahmen(tester);
      // Festgehalten ist eine Person; die Einstellung von heute zählt dann nicht.
      await r.starte(
        form: Steuerform.unverheiratet,
        daten: (u) => u.haushalt(2027, Steuerform.allein.text),
      );
      await r.plan();
      r.offen(_neueRaten);
      r.zeigt('Übernimm Beträge und Termine aus deinem Bescheid. Für die Kirchensteuer gelten '
          'Landesregeln.');
      expect(r.personenfeld, findsNothing);
      expect(r.termine(_tage), _tage);
      expect(r.angehakt(_verschieden), isFalse);
      r.zeigt('Termine');
      r.zeigt('4 Termine · zusammen 0,00 €');
      // Noch ist kein Termin vorbei.
      r.zeigtNicht(_schonBezahlt);
      for (final satz in [
        _nurAusgabe,
        'Ein einmaliger Posten lässt sich nicht zuordnen.',
        _nochKeine,
      ]) {
        r.zeigt(satz);
      }
      r.zeigtNicht(_ohneAusgabe);

      // Die Schreibmarke steht schon im ersten Feld.
      tester.testTextInput.enterText('250');
      await tester.pump();
      expect(r.inhalt(_est), '250');
      await r.fuelle(_soli, '5');
      await r.fuelle(_kirche, '20');
      await r.fuelle('Notiz', 'aus dem Bescheid');
      r.zeigt('4 Termine · zusammen 1.100,00 €');
      await r.haupt('Eintragen');
      r.zu();
      expect(r.meldung(), '4 Vorauszahlungen für 2027 sind eingetragen.');

      final raten = await r.raten();
      expect(
        [for (final x in raten) x.faelligAm],
        [tag(2027, 3, 10), tag(2027, 6, 10), tag(2027, 9, 10), tag(2027, 12, 10)],
      );
      for (final x in raten) {
        expect(x.steuerjahr, 2027);
        expect(x.person, p1);
        expect(x.betraege, (einkommensteuer: 250.0, soli: 5.0, kirchensteuer: 20.0));
        expect((x.bezahltAm, x.ausgabeId, x.notiz), (null, null, 'aus dem Bescheid'));
      }
    });

    testWidgets('nur angenommen eine Person: Markus ist vorgewählt, die andere wählbar',
        (tester) async {
      final r = _Rahmen(tester);
      // Ohne Angabe zur Haushaltsform nimmt die App eine Person nur an.
      await r.starte(daten: (u) async {
        await u.db.setzeEinstellung(Einstellung.haushaltsform, '');
        await u.person(p2, const PersonenCompanion(name: Value('Person 2')));
      });
      await r.plan();
      expect(r.personen(), ['Markus', 'Markus', 'Person 2']);
      r.zeigt('An wen sich der Bescheid richtet, steht in der Anschrift.');
      await r.waehlePerson('Person 2');
      await r.fuelle(_est, '100');
      await r.haupt('Eintragen');
      expect({for (final x in await r.raten()) x.person}, {p2});
    });

    testWidgets('verheiratet: Gemeinsam ist vorgewählt', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(form: Steuerform.zusammen);
      await r.plan();
      expect(r.personen(), ['Gemeinsam', 'Gemeinsam', 'Markus', 'Petra']);
      await r.fuelle(_est, '100');
      await r.haupt('Eintragen');
      expect({for (final x in await r.raten()) x.person}, {gemeinsam});
    });

    testWidgets('unverheiratet: Die Person muss gewählt werden', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(form: Steuerform.unverheiratet);
      await r.plan();
      expect(r.personen(), [null, 'Markus', 'Petra']);
      await r.fuelle(_est, '100');
      await r.haupt('Eintragen');
      r.offen(_neueRaten);
      expect(r.feldfehler('Für wen'), 'Bitte wählen');
      expect(r.repo.aufrufe, isEmpty);
      await r.waehlePerson('Markus');
      await r.haupt('Eintragen');
      expect({for (final x in await r.raten()) x.person}, {p1});
    });

    testWidgets('einzeln veranlagt: alle drei wählbar, niemand vorgewählt', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(form: Steuerform.einzeln);
      await r.plan();
      expect(r.personen(), [null, 'Gemeinsam', 'Markus', 'Petra']);
    });

    testWidgets('ohne Betrag und ohne Termin: beide Fehler, nichts gespeichert', (tester) async {
      final r = _Rahmen(tester);
      await r.starte();
      await r.plan();
      await r.haupt('Eintragen');
      r.zeigt(_keinBetrag);
      for (final t in _tage) {
        await r.hake(t);
      }
      r.zeigt('Noch kein Termin gewählt');
      await r.haupt('Eintragen');
      r.zeigt('Wähl mindestens einen Termin.');
      r.zeigt(_keinBetrag);
      await r.fuelle(_kirche, '20');
      await r.hake('10.06.2027');
      r.zeigt('1 Termin · zusammen 20,00 €');
      // Beides stimmt nicht mehr.
      r.zeigtNicht('Wähl mindestens einen Termin.');
      r.zeigtNicht(_keinBetrag);
      await r.haupt('Eintragen');
      r.zu();
      expect(r.meldung(), 'Die Vorauszahlung vom 10.06.2027 ist eingetragen.');
      expect((await r.raten()).single.faelligAm, tag(2027, 6, 10));
    });

    testWidgets('unlesbar, negativ, zu groß: der Fehler steht am Feld', (tester) async {
      final r = _Rahmen(tester);
      await r.starte();
      await r.plan();
      for (final (text, fehler, zaehltAlsBetrag) in [
        ('abc', 'Bitte eine Zahl angeben', false),
        ('-5', 'Der Wert darf nicht negativ sein', false),
        ('9999999999999999', 'Die Zahl ist zu groß', true),
      ]) {
        await r.fuelle(_est, text);
        await r.haupt('Eintragen');
        expect(r.feldfehler(_est), fehler);
        zaehltAlsBetrag ? r.zeigtNicht(_keinBetrag) : r.zeigt(_keinBetrag);
        r.zeigt('4 Termine · zusammen 0,00 €');
      }
      expect(r.repo.aufrufe, isEmpty);
    });

    testWidgets('verschiedene Beträge: übernommen, einzeln geändert, je Termin geprüft',
        (tester) async {
      final r = _Rahmen(tester);
      await r.starte();
      await r.plan();
      await r.fuelle(_est, '250');
      await r.fuelle(_soli, '5');
      await r.hake('10.03.2027');
      await r.hake(_verschieden);
      expect(find.widgetWithText(TextFormField, _est), findsNothing);
      // Nur die drei angehakten Termine haben Felder.
      expect(find.widgetWithText(TextFormField, 'Einkommensteuer'), findsNWidgets(3));
      expect(r.inhalt('Einkommensteuer', nummer: 2), '250');
      expect(r.inhalt('Soli', nummer: 2), '5');
      await r.fuelle('Einkommensteuer', '300', nummer: 1);
      await r.fuelle('Einkommensteuer', '', nummer: 2);
      await r.fuelle('Soli', '', nummer: 2);
      r.zeigt('3 Termine · zusammen 560,00 €');
      await r.haupt('Eintragen');
      r.zeigt(_keinBetrag);
      expect(r.repo.aufrufe, isEmpty);
      await r.fuelle('Kirchensteuer', '20,50', nummer: 2);
      await r.haupt('Eintragen');
      expect([for (final x in await r.raten()) x.summe], [255.0, 305.0, 20.5]);
    });

    testWidgets('zurück auf gleiche Beträge: Die des ersten angehakten Termins gelten',
        (tester) async {
      final r = _Rahmen(tester);
      await r.starte();
      await r.plan();
      await r.hake(_verschieden);
      await r.fuelle('Einkommensteuer', '100');
      await r.fuelle('Einkommensteuer', '200', nummer: 1);
      await r.hake('10.03.2027');
      await r.hake(_verschieden);
      expect(r.inhalt(_est), '200');
      r.zeigt('3 Termine · zusammen 600,00 €');
    });

    testWidgets('verschobene Termine zeigen den Zahltag, gespeichert wird der Tag des Bescheids',
        (tester) async {
      final r = _Rahmen(tester);
      await r.starte(stichtag: tag(2028, 6, 12));
      await r.oeffne((c) => zeigeVorauszahlungen(c, steuerjahr: 2028));
      for (final t in [
        '10.03.2028',
        '12.06.2028 (statt 10.06.2028)',
        '11.09.2028 (statt 10.09.2028)',
        '11.12.2028 (statt 10.12.2028)',
      ]) {
        expect(r.angehakt(t), isTrue);
      }
      await r.fuelle(_est, '100');
      await r.hake(_schonBezahlt);
      await r.haupt('Eintragen');
      expect(
        r.meldung(),
        '4 Vorauszahlungen für 2028 sind eingetragen, 2 davon als bezahlt.',
      );
      expect(
        [for (final x in await r.raten()) (x.faelligAm, x.bezahltAm)],
        [
          (tag(2028, 3, 10), tag(2028, 3, 10)),
          (tag(2028, 6, 10), tag(2028, 6, 12)),
          (tag(2028, 9, 10), null),
          (tag(2028, 12, 10), null),
        ],
      );
    });

    testWidgets('schon bezahlt zählt ab dem verschobenen Tag, nicht ab dem des Bescheids',
        (tester) async {
      final r = _Rahmen(tester);
      await r.starte(stichtag: tag(2028, 6, 11));
      await r.oeffne((c) => zeigeVorauszahlungen(c, steuerjahr: 2028));
      await r.fuelle(_est, '100');
      await r.hake(_schonBezahlt);
      await r.haupt('Eintragen');
      expect(
        r.meldung(),
        '4 Vorauszahlungen für 2028 sind eingetragen, 1 davon als bezahlt.',
      );
      expect(
        [for (final x in await r.raten()) x.bezahltAm],
        [tag(2028, 3, 10), null, null, null],
      );
    });

    for (final (bescheid, davor) in [
      (tag(2028, 6, 10), 1),
      (tag(2028, 6, 11), 1),
      (tag(2028, 6, 12), 2),
    ]) {
      testWidgets('Bescheid vom ${bescheid.day}.6.2028: $davor von vier Terminen davor',
          (tester) async {
        const tage = [
          '10.03.2028',
          '12.06.2028 (statt 10.06.2028)',
          '11.09.2028 (statt 10.09.2028)',
          '11.12.2028 (statt 10.12.2028)',
        ];
        final r = _Rahmen(tester);
        await r.starte(stichtag: tag(2028, 6, 14));
        await r.oeffne(
          (c) => zeigeVorauszahlungen(c, steuerjahr: 2028, nachBescheid: bescheid),
        );
        expect(r.termine(tage), tage.sublist(davor));
        expect(find.text('liegt vor dem Bescheid'), findsNWidgets(davor));
      });
    }

    testWidgets('schon bezahlt: vorgegeben ist nein, der Satz dazu steht darunter',
        (tester) async {
      final r = _Rahmen(tester);
      await r.starte(stichtag: tag(2027, 6, 9));
      await r.plan();
      expect(r.angehakt(_schonBezahlt), isFalse);
      r.zeigt('Eingetragen wird jeweils der Tag des Termins. Hast du an einem anderen Tag '
          'gezahlt, ändere ihn danach in der Karte.');
      // Nur der März ist vorbei; ohne ihn gibt es nichts zu fragen.
      await r.hake('10.03.2027');
      expect(r.kaestchen(_schonBezahlt), findsNothing);
      await r.hake('10.03.2027');
      await r.fuelle(_est, '100');
      await r.haupt('Eintragen');
      expect({for (final x in await r.raten()) x.bezahltAm}, {null});
    });

    testWidgets('alle bezahlt, eine bezahlt: eigene Meldungen', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(stichtag: tag(2028, 1, 5));
      await r.plan();
      await r.fuelle(_est, '100');
      await r.hake('10.03.2027');
      await r.hake(_schonBezahlt);
      await r.haupt('Eintragen');
      expect(r.meldung(), '3 Vorauszahlungen für 2027 sind als bezahlt eingetragen.');

      await r.plan();
      // Nur der März fehlt noch.
      expect(r.termine(_tage), ['10.03.2027']);
      await r.fuelle(_est, '100');
      await r.hake(_schonBezahlt);
      await r.haupt('Eintragen');
      expect(r.meldung(), 'Die Vorauszahlung vom 10.03.2027 ist als bezahlt eingetragen.');
    });

    testWidgets('nach einem Bescheid: Termine bis zu seinem Tag sind nicht angehakt',
        (tester) async {
      final r = _Rahmen(tester);
      await r.starte(stichtag: tag(2027, 6, 14));
      await r.plan(nachBescheid: tag(2027, 6, 10));
      expect(r.termine(_tage), ['10.09.2027', '10.12.2027']);
      expect(find.text('liegt vor dem Bescheid'), findsNWidgets(2));
      await r.hake('10.03.2027');
      expect(r.angehakt('10.03.2027'), isTrue);
    });

    testWidgets('schon eingetragen: je Person, von Hand Umgeschaltetes bleibt', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(
        form: Steuerform.zusammen,
        daten: (u) async {
          await u.rate(tag(2027, 3, 10));
          await u.rate(tag(2027, 6, 10), wer: p2);
          // Ein anderes Steuerjahr zählt nicht mit.
          await u.rate(tag(2027, 9, 10), steuerjahr: 2026, wer: p2);
        },
      );
      await r.plan();
      expect(r.termine(_tage), _tage);
      await r.waehlePerson('Markus');
      expect(r.termine(_tage), ['10.06.2027', '10.09.2027', '10.12.2027']);
      r.zeigt('schon eingetragen (275,00 €)');
      await r.hake('10.12.2027');
      await r.waehlePerson('Petra');
      expect(r.termine(_tage), ['10.03.2027', '10.09.2027']);
    });

    testWidgets('doppelt: gefragt, abgebrochen, dann zusätzlich eingetragen', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(daten: (u) => u.rate(tag(2027, 3, 10)));
      await r.plan();
      await r.fuelle(_est, '40');
      await r.hake('10.03.2027');
      await r.haupt('Eintragen');
      r.offen(_doppelt);
      r.zeigt('Für den 10.03.2027 gibt es schon eine Rate (275,00 €). Trotzdem eintragen?');
      // Die Eingabetaste bestätigt nicht.
      await r.taste(LogicalKeyboardKey.enter);
      r.offen(_doppelt);
      expect(await r.raten(), hasLength(1));
      await r.neben('Abbrechen');
      r.offen(_neueRaten);
      expect(r.inhalt(_est), '40');
      expect(await r.raten(), hasLength(1));

      await r.haupt('Eintragen');
      await r.haupt('Zusätzlich eintragen');
      r.zu();
      expect(r.meldung(), '4 Vorauszahlungen für 2027 sind eingetragen.');
      expect(await r.raten(), hasLength(5));
    });

    testWidgets('mehrere doppelt: Die Frage zählt die Termine', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async {
        await u.rate(tag(2027, 3, 10));
        await u.rate(tag(2027, 6, 10));
      });
      await r.plan();
      await r.fuelle(_est, '40');
      await r.hake('10.03.2027');
      await r.hake('10.06.2027');
      await r.haupt('Eintragen');
      r.zeigt('Für 2 der gewählten Termine gibt es schon Raten (550,00 €). Trotzdem eintragen?');
    });

    testWidgets('zwei Raten am selben Tag: Die Frage nennt den Tag und beide', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async {
        await u.rate(tag(2027, 3, 10));
        await u.rate(tag(2027, 3, 10));
      });
      await r.plan();
      r.zeigt('schon eingetragen (550,00 €)');
      await r.fuelle(_est, '40');
      await r.hake('10.03.2027');
      await r.haupt('Eintragen');
      r.zeigt('Für den 10.03.2027 gibt es schon 2 Raten (550,00 €). Trotzdem eintragen?');
    });

    testWidgets('beschädigter Betrag: Zusatz und Rückfrage ohne Summe', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(daten: (u) => u.rate(tag(2027, 3, 10)));
      await r.sql('UPDATE steuervorauszahlungen SET einkommensteuer = 9e999');
      await r.ruhe();
      await r.plan();
      r.zeigt('schon eingetragen');
      await r.fuelle(_est, '40');
      await r.hake('10.03.2027');
      await r.haupt('Eintragen');
      r.zeigt('Für den 10.03.2027 gibt es schon eine Rate. Trotzdem eintragen?');
      expect(tester.takeException(), isNull);
    });

    testWidgets('Fehler beim Speichern: Zeile, Knöpfe frei, beim nächsten Mal weg',
        (tester) async {
      final r = _Rahmen(tester);
      await r.starte();
      await r.plan();
      await r.fuelle(_est, '100');
      r.repo.fehler = 'Platte voll';
      await r.haupt('Eintragen');
      r.zeigt('Die Vorauszahlungen ließen sich nicht speichern. (Platte voll)');
      expect(await r.raten(), isEmpty);
      r.repo
        ..fehler = null
        ..tor = Completer();
      await r.haupt('Eintragen');
      r.zeigtNicht('Die Vorauszahlungen ließen sich nicht speichern. (Platte voll)');
      r.repo.tor!.complete();
      await r.ruhe();
      r.zu();
      expect(await r.raten(), hasLength(4));
    });

    testWidgets('gelöschte Ausgabe: ihr eigener Fehlertext', (tester) async {
      final r = _Rahmen(tester);
      await r.starte();
      await r.plan();
      await r.fuelle(_est, '100');
      r.repo.fehler = const AusgabeFehlt();
      await r.haupt('Eintragen');
      r.zeigt('Die zugeordnete Ausgabe gibt es nicht mehr.');
    });

    testWidgets('Doppelklick und Enter tragen einmal ein, Escape gar nicht', (tester) async {
      final r = _Rahmen(tester);
      await r.starte();
      await r.plan();
      await r.fuelle(_est, '100');
      await r.doppelklick(r.knopf('Eintragen'));
      expect(r.repo.aufrufe, ['anlegen']);
      expect(await r.raten(), hasLength(4));

      await r.oeffne((c) => zeigeVorauszahlungen(c, steuerjahr: 2028));
      await r.fuelle(_est, '100');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await r.ruhe();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      r.zu();
      expect(r.repo.aufrufe, ['anlegen', 'anlegen']);

      await r.oeffne((c) => zeigeVorauszahlungen(c, steuerjahr: 2029));
      await r.fuelle(_est, '100');
      await r.taste(LogicalKeyboardKey.escape);
      r.zu();
      expect(await r.raten(), hasLength(8));
    });

    testWidgets('neu geöffnet gilt, was inzwischen geändert wurde', (tester) async {
      final r = _Rahmen(tester);
      await r.starte();
      await r.plan();
      await r.neben('Abbrechen');
      // Bei geschlossenem Dialog hört niemand zu; jede Änderung steht einzeln an.
      late int a;
      for (final schritt in <Future<void> Function()>[
        () => r.u.einstellungForm(Steuerform.zusammen),
        () => r.u.person(p1, const PersonenCompanion(name: Value('Markus Eins'))),
        () => r.u.person(p1, const PersonenCompanion(name: Value('Markus Zwei'))),
        () => r.u.einstellungForm(Steuerform.unverheiratet),
        () => r.u.person(p1, const PersonenCompanion(name: Value('Markus Drei'))),
        () => r.u.einstellungForm(Steuerform.zusammen),
        () async => a = await _ausgabe(r.u),
        () => r.u.rate(tag(2027, 3, 10), wer: gemeinsam),
        () => r.u.rate(tag(2027, 6, 10), wer: gemeinsam),
        () => r.u.rate(tag(2027, 9, 10), wer: gemeinsam),
      ]) {
        await tester.runAsync(schritt);
      }
      await r.plan();
      expect(r.personen(), ['Gemeinsam', 'Gemeinsam', 'Markus Drei', 'Petra']);
      expect(r.termine(_tage), ['10.12.2027']);
      await r.fuelle(_est, '100');
      await r.haupt('Eintragen');
      final neu = (await r.raten()).last;
      expect((neu.faelligAm, neu.person, neu.ausgabeId), (tag(2027, 12, 10), gemeinsam, a));
    });

    testWidgets('während des Schreibens bleibt stehen, was zu sehen ist', (tester) async {
      final r = _Rahmen(tester);
      await r.starte();
      await r.plan();
      await r.fuelle(_est, '100');
      r.repo.tor = Completer();
      await r.haupt('Eintragen');
      await tester.runAsync(() => r.u.rate(tag(2027, 3, 10), wer: p2));
      await tester.runAsync(() => r.u.rate(tag(2027, 6, 10)));
      await r.ruhe();
      expect(find.textContaining('schon eingetragen'), findsNothing);
      expect(r.termine(_tage), _tage);
      r.repo.tor!.complete();
      await r.ruhe();
      r.offen(_doppelt);
    });

    testWidgets('eine beim Schreiben geöffnete Auswahl hält den Dialog nicht offen',
        (tester) async {
      final r = _Rahmen(tester);
      await r.starte();
      await r.plan();
      await r.fuelle(_est, '100');
      r.repo.tor = Completer();
      await r.haupt('Eintragen');
      await r.tippe(r.ausgabefeld);
      r.repo.tor!.complete();
      await r.ruhe();
      r.zu();
      expect(find.text('Keine'), findsNothing);
      r.offen('Steuer');
      expect(r.meldung(), '4 Vorauszahlungen für 2027 sind eingetragen.');
      expect(await r.raten(), hasLength(4));
      expect(tester.takeException(), isNull);
    });

    testWidgets('zweimal geöffnet: nur ein Dialog', (tester) async {
      final r = _Rahmen(tester);
      await r.starte();
      unawaited(zeigeVorauszahlungen(r.kontext, steuerjahr: 2027));
      await r.plan();
      expect(find.byType(Dialograhmen), findsOneWidget);
      // Danach geht er wieder auf.
      await r.neben('Abbrechen');
      await r.plan();
      r.offen(_neueRaten);
    });

    testWidgets('lädt: Ladekreis und gesperrter Knopf, dann die Felder', (tester) async {
      final frei = Completer<void>();
      final r = _Rahmen(tester);
      await r.starte(dazu: [
        vorauszahlungenProvider.overrideWith(
          (ref) => zurueckgehalten(
            ref.watch(vorauszahlungenRepositoryProvider).beobachte(),
            frei.future,
          ),
        ),
      ]);
      await r.plan();
      r.offen(_neueRaten);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tester.widget<FilledButton>(r.knopf('Eintragen')).onPressed, isNull);
      expect(find.byType(TextFormField), findsNothing);
      frei.complete();
      await r.ruhe();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      // Auch jetzt steht die Schreibmarke im ersten Feld.
      tester.testTextInput.enterText('100');
      await tester.pump();
      expect(r.inhalt(_est), '100');
      await r.haupt('Eintragen');
      expect(await r.raten(), hasLength(4));
    });

    testWidgets('nicht lesbar: nur der Satz dazu', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(dazu: [
        vorauszahlungenProvider.overrideWith((_) => Stream.error('Datei beschädigt')),
      ]);
      await r.plan();
      r.zeigt('Die Angaben zu 2027 lassen sich gerade nicht lesen. (Datei beschädigt)');
      expect(find.byType(TextFormField), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.widget<FilledButton>(r.knopf('Eintragen')).onPressed, isNull);
      await r.neben('Abbrechen');
      r.zu();
    });
  });

  group('Ausgabe im Jahresplan', () {
    testWidgets('eine passende ist vorgewählt und wird gespeichert', (tester) async {
      late int a;
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async {
        a = await _ausgabe(u);
        await _ausgabe(u, name: 'Hausrat', kategorie: 'Versicherung', betrag: 80);
      });
      await r.plan();
      expect(r.ausgaben(), [
        'Steuervorauszahlung – 275,00 €, vierteljährlich',
        'Keine',
        'Hausrat – 80,00 €, vierteljährlich',
        'Steuervorauszahlung – 275,00 €, vierteljährlich',
      ]);
      r.zeigtNicht(_ohneAusgabe);
      await r.fuelle(_est, '275');
      expect(find.textContaining('Bitte prüfen.'), findsNothing);
      await r.haupt('Eintragen');
      expect({for (final x in await r.raten()) x.ausgabeId}, {a});
    });

    testWidgets('zwei passende: keine vorgewählt', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async {
        await _ausgabe(u, name: 'Vorauszahlung Finanzamt');
        await _ausgabe(u, name: 'Steuervorauszahlung Petra', kategorie: 'Sonstiges');
        // Klingt nur halb danach.
        await _ausgabe(u, name: 'Vorauszahlung Strom', kategorie: 'Wohnen');
      });
      await r.plan();
      expect(r.ausgaben().first, 'Keine');
      expect(r.ausgaben(), hasLength(5));
      r.zeigt(_ohneAusgabe);
      r.zeigtNicht(_nochKeine);
    });

    testWidgets('die Ausgabe aller Raten des Vorjahres geht vor', (tester) async {
      late int a;
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async {
        await _ausgabe(u);
        a = await _ausgabe(u, name: 'Finanzamt', beginn: tag(2026, 3, 15));
        await u.rate(tag(2026, 3, 10), ausgabeId: a);
        await u.rate(tag(2026, 6, 10), ausgabeId: a);
      });
      await r.plan();
      expect(r.ausgaben().first, startsWith('Finanzamt'));
    });

    testWidgets('abweichender Betrag: beide Tage, gespeichert wird trotzdem', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(daten: _ausgabe);
      await r.plan();
      // Ohne Betrag gibt es nichts zu vergleichen.
      expect(find.textContaining('Bitte prüfen.'), findsNothing);
      await r.fuelle(_est, '300');
      r.zeigt('Die Ausgabe steht mit 275,00 € am 15.03.2027 da, die Rate mit 300,00 € am '
          '10.03.2027. Bitte prüfen.');
      await r.haupt('Eintragen');
      expect(await r.raten(), hasLength(4));
    });

    testWidgets('zwei Raten decken einen Zahltag zusammen', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(
        form: Steuerform.unverheiratet,
        daten: (u) async {
          final a = await _ausgabe(u);
          for (final m in [3, 6, 9, 12]) {
            await u.rate(tag(2027, m, 10), wer: p1, einkommensteuer: 150, ausgabeId: a);
          }
        },
      );
      await r.plan();
      await r.waehlePerson('Petra');
      // 150 + 5 + 20 stehen schon da.
      await r.fuelle(_est, '100');
      expect(find.textContaining('Bitte prüfen.'), findsNothing);
      await r.fuelle(_est, '99');
      r.zeigt('Die Ausgabe steht mit 275,00 € am 15.03.2027 da, die Rate mit 274,00 € am '
          '10.03.2027. Bitte prüfen.');
    });

    for (final (name, neu, andere, jahr, beginn) in [
      ('Folgejahr', '10.12.2027', tag(2028, 1, 10), 2028, tag(2028, 1, 5)),
      ('Vorjahr', '10.01.2027', tag(2026, 12, 20), 2026, tag(2027, 1, 5)),
    ]) {
      testWidgets('eine Rate für das $name deckt denselben Zahltag mit', (tester) async {
        final r = _Rahmen(tester);
        await r.starte(daten: (u) async {
          final a = await _ausgabe(u, betrag: 200, intervall: 'jährlich', beginn: beginn);
          // 75 + 5 + 20 stehen schon da.
          await u.rate(andere, steuerjahr: jahr, einkommensteuer: 75, ausgabeId: a);
        });
        await r.einzelne();
        await r.waehleAusgabe('Steuervorauszahlung – 200,00 €, jährlich');
        await r.fuelle('Fällig am', neu);
        await r.fuelle('Einkommensteuer', '100');
        expect(find.textContaining('Bitte prüfen.'), findsNothing);
        await r.fuelle('Einkommensteuer', '99,99');
        final zahltag = beginn.year == 2028 ? '05.01.2028' : '05.01.2027';
        r.zeigt('Die Ausgabe steht mit 200,00 € am $zahltag da, die Rate mit 199,99 € am $neu. '
            'Bitte prüfen.');
      });
    }

    testWidgets('die Raten des Vorjahres uneinheitlich: Es gilt der Name', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async {
        final a = await _ausgabe(u, name: 'Finanzamt', beginn: tag(2026, 3, 15));
        await _ausgabe(u);
        await u.rate(tag(2026, 3, 10), ausgabeId: a);
        await u.rate(tag(2026, 6, 10));
      });
      await r.plan();
      expect(r.ausgaben().first, startsWith('Steuervorauszahlung'));
    });

    testWidgets('zwei Ausgaben im Vorjahr und kein passender Name: keine', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async {
        for (final (name, monat) in [('Finanzamt', 3), ('Stadtkasse', 6)]) {
          final a = await _ausgabe(u, name: name, beginn: tag(2026, 3, 15));
          await u.rate(tag(2026, monat, 10), ausgabeId: a);
        }
      });
      await r.plan();
      expect(r.ausgaben().first, 'Keine');
    });

    testWidgets('die Auswahl nennt den Betrag, der heute gilt', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(
        stichtag: tag(2027, 8, 1),
        daten: (u) async {
          final a = await _ausgabe(u);
          for (final (ab, betrag) in [(tag(2027, 7, 1), 300.0), (tag(2027, 10, 1), 320.0)]) {
            await u.db.into(u.db.ausgabenstaende).insert(
                  AusgabenstaendeCompanion.insert(ausgabeId: a, gueltigAb: ab, betrag: betrag),
                );
          }
        },
      );
      await r.plan();
      expect(r.ausgaben().first, 'Steuervorauszahlung – 300,00 €, vierteljährlich');
    });

    testWidgets('jährlich: Termine ohne Zahltag in der Nähe werden gezählt', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(daten: (u) => _ausgabe(u, intervall: 'jährlich', beginn: tag(2027, 12, 15)));
      await r.plan();
      await r.fuelle(_est, '275');
      // Nur der Dezember liegt nah genug am 15.12.
      r.zeigt('Für 3 Termine hat die Ausgabe keinen Zahltag in der Nähe. Für sie zeigt die App '
          'Rate und Ausgabe getrennt.');
      await r.hake('10.12.2027');
      await r.hake('10.09.2027');
      await r.hake('10.06.2027');
      r.zeigt('Für 1 Termin hat die Ausgabe keinen Zahltag in der Nähe. Für ihn zeigt die App '
          'Rate und Ausgabe getrennt.');
    });

    testWidgets('monatlich: Für sie gibt es keine Termine', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(daten: (u) => _ausgabe(u, betrag: 91.67, intervall: 'monatlich'));
      await r.plan();
      await r.fuelle(_est, '300');
      r.zeigt('Diese Ausgabe wird monatlich gezahlt. Für sie gibt es ohnehin keine Termine.');
      expect(find.textContaining('Bitte prüfen.'), findsNothing);
      expect(find.textContaining('in der Nähe'), findsNothing);
    });

    for (final (name, zahltage) in <(String, AsyncValue<List<Ausgabenkette>>)>[
      ('laden', const AsyncLoading()),
      ('sind nicht lesbar', AsyncError('kaputt', StackTrace.empty)),
    ]) {
      testWidgets('die Zahltage $name: kein Hinweis, Speichern geht', (tester) async {
        final r = _Rahmen(tester);
        await r.starte(
          daten: _ausgabe,
          dazu: [ausgabenkettenProvider.overrideWith((_, _) => zahltage)],
        );
        await r.plan();
        await r.fuelle(_est, '300');
        expect(find.textContaining('Bitte prüfen.'), findsNothing);
        expect(find.textContaining('in der Nähe'), findsNothing);
        await r.haupt('Eintragen');
        expect(await r.raten(), hasLength(4));
      });
    }
  });

  group('Einzelne Rate', () {
    testWidgets('neu: vorbelegt mit dem nächsten freien Termin', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(
        stichtag: tag(2027, 4, 1),
        form: Steuerform.unverheiratet,
        daten: (u) async {
          await u.haushalt(2027, Steuerform.allein.text);
          await u.rate(tag(2027, 6, 10));
        },
      );
      await r.einzelne();
      r.offen(_einzelne);
      r.zeigt('Für eine nachträglich festgesetzte Rate oder einen Termin, der von den üblichen '
          'abweicht.');
      r.zeigt('Der Tag laut Bescheid. Fällt er auf ein Wochenende oder einen bundesweiten '
          'Feiertag, nennt die App den nächsten Werktag.');
      expect(r.personenfeld, findsNothing);
      expect(r.inhalt('Fällig am'), '10.09.2027');
      expect(find.textContaining('Hast du sie schon gezahlt'), findsNothing);
      expect(find.text('Löschen'), findsNothing);
      await r.fuelle('Einkommensteuer', '250');
      await r.haupt('Eintragen');
      r.zu();
      expect(r.meldung(), 'Die Vorauszahlung vom 10.09.2027 ist eingetragen.');
      expect(await r.raten(), hasLength(2));
    });

    for (final (stichtag, vorgabe) in [
      // Der 10.06.2028 ist ein Samstag; gezahlt wird am Montag.
      (tag(2028, 6, 12), '10.06.2028'),
      (tag(2028, 6, 13), '10.09.2028'),
      (tag(2028, 12, 11), '10.12.2028'),
      (tag(2028, 12, 12), ''),
    ]) {
      testWidgets('neu am ${stichtag.day}.${stichtag.month}.2028: vorbelegt „$vorgabe“',
          (tester) async {
        final r = _Rahmen(tester);
        await r.starte(stichtag: stichtag);
        await r.oeffne((c) => zeigeEinzelneRate(c, steuerjahr: 2028));
        expect(r.inhalt('Fällig am'), vorgabe);
      });
    }

    testWidgets('neu ohne vorgewählte Person: „Fällig am“ bleibt leer', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(form: Steuerform.unverheiratet);
      await r.einzelne();
      expect(r.inhalt('Fällig am'), '');
      await r.haupt('Eintragen');
      expect(r.feldfehler('Für wen'), 'Bitte wählen');
      expect(r.feldfehler('Fällig am'), 'Bitte ein Datum angeben');
      r.zeigt(_keinBetrag);
    });

    testWidgets('vergangener Tag: der Satz zur Karte', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(stichtag: tag(2027, 9, 15));
      await r.einzelne();
      await r.fuelle('Fällig am', '15.09.2027');
      expect(
        find.text('Hast du sie schon gezahlt, trag den Tag danach in der Karte mit '
            '„Bezahlt\u00A0…“ ein.'),
        findsOneWidget,
      );
      await r.fuelle('Fällig am', '16.09.2027');
      expect(find.textContaining('Hast du sie schon gezahlt'), findsNothing);
    });

    testWidgets('Zeitraum und Folgejahr', (tester) async {
      final r = _Rahmen(tester);
      late int a;
      await r.starte(daten: (u) async => a = await _ausgabe(u));
      await r.einzelne();
      await r.waehleAusgabe('Steuervorauszahlung – 275,00 €, vierteljährlich');
      await r.fuelle('Einkommensteuer', '275');
      for (final falsch in ['31.12.2026', '01.01.2030']) {
        await r.fuelle('Fällig am', falsch);
        await r.haupt('Eintragen');
        expect(
          r.feldfehler('Fällig am'),
          'Der Tag muss zwischen dem 01.01.2027 und dem 31.12.2029 liegen.',
        );
      }
      // Im Steuerjahr selbst fehlt der Satz bis zum letzten Tag.
      for (final imJahr in ['10.06.2027', '31.12.2027']) {
        await r.fuelle('Fällig am', imJahr);
        expect(find.textContaining('wird aber erst'), findsNothing, reason: imJahr);
      }
      await r.fuelle('Fällig am', '01.01.2028');
      expect(find.textContaining('wird aber erst 2028 fällig'), findsOneWidget);
      await r.fuelle('Fällig am', '15.04.2028');
      r.zeigt('Die Rate zählt für 2027, wird aber erst 2028 fällig. Sie ersetzt keinen Termin '
          'der Ausgabe. Prüf, ob die Zahlung im Jahresplan steht.');
      expect(find.textContaining('in der Nähe'), findsNothing);
      await r.haupt('Eintragen');
      expect(r.meldung(), 'Die Vorauszahlung vom 15.04.2028 ist eingetragen.');
      final x = (await r.raten()).single;
      expect((x.steuerjahr, x.faelligAm, x.ausgabeId), (2027, tag(2028, 4, 15), a));
    });

    testWidgets('bearbeiten: vorbelegt, ohne Meldung, der Tag der Zahlung bleibt',
        (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(
        stichtag: tag(2027, 4, 1),
        daten: (u) async => id = await u.rate(tag(2027, 3, 10), bezahltAm: tag(2027, 3, 9)),
      );
      await r.einzelne(await r.rate(id));
      r.offen(_bearbeiten);
      r.zeigt('Zählt für das Steuerjahr 2027.');
      expect(r.inhalt('Fällig am'), '10.03.2027');
      expect(r.inhalt('Einkommensteuer'), '250,00');
      expect(r.inhalt('Solidaritätszuschlag'), '5,00');
      expect(r.inhalt('Kirchensteuer'), '20,00');
      expect(
        find.text('Bezahlt am 09.03.2027. Den Tag änderst du unter „Zahlung ändern\u00A0…“.'),
        findsOneWidget,
      );
      await r.fuelle('Einkommensteuer', '260');
      await r.fuelle('Kirchensteuer', '');
      await r.haupt('Speichern');
      r.zu();
      expect(r.meldung(), isNull);
      final x = await r.rate(id);
      expect(x.betraege, (einkommensteuer: 260.0, soli: 5.0, kirchensteuer: 0.0));
      expect(x.bezahltAm, tag(2027, 3, 9));
    });

    testWidgets('bearbeiten lässt alles, was niemand ändert', (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(
        stichtag: tag(2027, 4, 1),
        daten: (u) async {
          id = await u.rate(
            tag(2027, 3, 10),
            einkommensteuer: 123456789.12,
            bezahltAm: tag(2027, 3, 9),
            ausgabeId: await _ausgabe(u),
          );
          await u.db.customStatement("UPDATE steuervorauszahlungen SET notiz = 'alt'");
          await u.rate(tag(2027, 6, 10));
          await u.rate(tag(2027, 6, 10));
        },
      );
      final vorher = await r.bestand();
      await r.einzelne(await r.rate(id));
      expect(r.inhalt('Notiz'), 'alt');
      await r.haupt('Speichern');
      r.zu();
      expect(await r.bestand(), vorher);

      await r.einzelne(await r.rate(id));
      await r.fuelle('Fällig am', '10.06.2027');
      await r.haupt('Speichern');
      r.zeigt('Für den 10.06.2027 gibt es schon 2 andere Raten (550,00 €). Trotzdem speichern?');
      await r.haupt('Trotzdem speichern');
      final verschoben = [
        for (final z in vorher)
          z is SteuervorauszahlungZeile && z.id == id
              ? z.copyWith(faelligAm: tag(2027, 6, 10))
              : z,
      ];
      expect(await r.bestand(), verschoben);

      // Schon bestätigt; die Notiz allein fragt nicht noch einmal.
      await r.einzelne(await r.rate(id));
      await r.fuelle('Notiz', 'neu');
      await r.haupt('Speichern');
      r.zu();
      expect((await r.rate(id)).notiz, 'neu');
    });

    testWidgets('die gewählte Ausgabe wird gespeichert, auch „Keine“', (tester) async {
      late int a, fehlt;
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async {
        a = await _ausgabe(u);
        fehlt = await u.rate(tag(2027, 6, 10), ausgabeId: 99);
      });
      const text = 'Steuervorauszahlung – 275,00 €, vierteljährlich';
      await r.einzelne();
      expect(r.ausgaben().first, 'Keine');
      await r.waehleAusgabe(text);
      await r.fuelle('Einkommensteuer', '275');
      await r.haupt('Eintragen');
      final neu = (await r.raten()).first;
      expect((neu.faelligAm, neu.ausgabeId), (tag(2027, 3, 10), a));

      for (final (id, wahl, erwartet) in [
        (neu.id, 'Keine', null),
        (neu.id, text, a),
        (fehlt, text, a),
      ]) {
        await r.einzelne(await r.rate(id));
        await r.waehleAusgabe(wahl);
        await r.haupt('Speichern');
        r.zu();
        expect((await r.rate(id)).ausgabeId, erwartet);
      }
    });

    testWidgets('das Steuerjahr der Rate geht dem übergebenen vor', (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async => id = await u.rate(tag(2027, 3, 10)));
      final rate = await r.rate(id);
      await r.oeffne((c) => zeigeEinzelneRate(c, steuerjahr: 2028, bisher: rate));
      r.zeigt('Zählt für das Steuerjahr 2027.');
      await r.fuelle('Einkommensteuer', '260');
      await r.haupt('Speichern');
      final x = await r.rate(id);
      expect((x.steuerjahr, x.summe), (2027, 285.0));
    });

    testWidgets('zur gespeicherten Person geht es nach einem Fehlgriff zurück', (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(
        form: Steuerform.unverheiratet,
        daten: (u) async => id = await u.rate(tag(2027, 3, 10), wer: gemeinsam),
      );
      await r.einzelne(await r.rate(id));
      expect(r.personen(), ['Gemeinsam', 'Gemeinsam', 'Markus', 'Petra']);
      await r.waehlePerson('Markus');
      expect(r.personen(), ['Markus', 'Gemeinsam', 'Markus', 'Petra']);
      await r.waehlePerson('Gemeinsam');
      await r.fuelle('Einkommensteuer', '260');
      await r.haupt('Speichern');
      final x = await r.rate(id);
      expect((x.person, x.summe), (gemeinsam, 285.0));
    });

    testWidgets('eine Person, die nicht mehr passt, bleibt bis zur neuen Wahl', (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(
        form: Steuerform.unverheiratet,
        daten: (u) async {
          await u.haushalt(2027, Steuerform.allein.text);
          id = await u.rate(tag(2027, 3, 10), wer: p2);
        },
      );
      await r.einzelne(await r.rate(id));
      expect(r.personen(), ['Petra', 'Markus', 'Petra']);
      await r.haupt('Speichern');
      expect((await r.rate(id)).person, p2);
      await r.einzelne(await r.rate(id));
      await r.waehlePerson('Markus');
      // Das Feld bleibt, auch wenn jetzt nur noch Markus passt.
      expect(r.personen(), ['Markus', 'Markus', 'Petra']);
      await r.haupt('Speichern');
      expect((await r.rate(id)).person, p1);
      await r.einzelne(await r.rate(id));
      expect(r.personenfeld, findsNothing);
    });

    testWidgets('Ausgabe gelöscht: eigener Eintrag, Speichern lässt den Verweis', (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async {
        await _ausgabe(u);
        id = await u.rate(tag(2027, 3, 10), ausgabeId: 99);
      });
      await r.einzelne(await r.rate(id));
      expect(r.ausgaben().first, 'Gibt es nicht mehr – neu wählen');
      expect(r.ausgaben(), hasLength(4));
      r.zeigtNicht(_ohneAusgabe);
      await r.haupt('Speichern');
      expect((await r.rate(id)).ausgabeId, 99);
    });

    testWidgets('eine früher beendete Ausgabe bleibt wählbar', (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async {
        final a = await _ausgabe(u, beginn: tag(2025, 3, 15), ende: tag(2026, 12, 31));
        id = await u.rate(tag(2027, 3, 10), ausgabeId: a);
      });
      await r.einzelne(await r.rate(id));
      expect(r.ausgaben().first, 'Steuervorauszahlung – 275,00 €, vierteljährlich');
    });

    testWidgets('doppelt beim Bearbeiten: eigene Frage', (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async {
        await u.rate(tag(2027, 3, 10));
        id = await u.rate(tag(2027, 6, 10));
      });
      await r.einzelne(await r.rate(id));
      await r.fuelle('Fällig am', '10.03.2027');
      await r.haupt('Speichern');
      r.offen(_doppelt);
      r.zeigt('Für den 10.03.2027 gibt es schon eine andere Rate (275,00 €). Trotzdem '
          'speichern?');
      await r.neben('Abbrechen');
      r.offen(_bearbeiten);
      expect((await r.rate(id)).faelligAm, tag(2027, 6, 10));
      await r.haupt('Speichern');
      await r.haupt('Trotzdem speichern');
      r.zu();
      expect((await r.rate(id)).faelligAm, tag(2027, 3, 10));
    });

    testWidgets('beschädigter Betrag: Der Dialog geht auf, gespeichert wird erst ein neuer',
        (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async => id = await u.rate(tag(2027, 3, 10)));
      final vorher = await r.rate(id);
      await r.sql('UPDATE steuervorauszahlungen SET einkommensteuer = 9e999');
      await r.ruhe();
      await r.einzelne(vorher);
      r.offen(_bearbeiten);
      expect(tester.takeException(), isNull);
      await r.haupt('Speichern');
      r.offen(_bearbeiten);
      expect(r.feldfehler('Einkommensteuer'), isNotNull);
      expect(r.repo.aufrufe, isEmpty);
      await r.fuelle('Einkommensteuer', '100');
      await r.haupt('Speichern');
      expect((await r.rate(id)).summe, 125);
    });

    testWidgets('Fehler beim Speichern und eine verschwundene Rate', (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async => id = await u.rate(tag(2027, 3, 10)));
      final rate = await r.rate(id);
      await r.einzelne(rate);
      r.repo.fehler = 'Platte voll';
      await r.haupt('Speichern');
      r.zeigt('Die Vorauszahlung ließ sich nicht speichern. (Platte voll)');
      r.repo.fehler = null;
      await tester.runAsync(() => r.db.delete(r.db.steuervorauszahlungen).go());
      await r.haupt('Speichern');
      r.zeigt('Diese Vorauszahlung gibt es nicht mehr.');
      await r.neben('Abbrechen');
      // Und wenn sie schon vor dem Öffnen weg ist.
      await r.einzelne(rate);
      r.zeigt('Diese Vorauszahlung gibt es nicht mehr.');
      expect(tester.widget<FilledButton>(r.knopf('Speichern')).onPressed, isNull);
    });

    testWidgets('löschen aus dem Dialog: gefragt, dann schließt er', (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async => id = await u.rate(tag(2027, 3, 10)));
      await r.einzelne(await r.rate(id));
      await r.neben('Löschen');
      r.offen(_loeschen);
      await r.neben('Abbrechen');
      r.offen(_bearbeiten);
      r.repo.fehler = 'Platte voll';
      await r.neben('Löschen');
      await r.haupt('Löschen');
      r.zeigt('Die Vorauszahlung ließ sich nicht löschen. (Platte voll)');
      r.repo.fehler = null;
      await r.neben('Löschen');
      await r.haupt('Löschen');
      r.zu();
      expect(r.meldung(), 'Die Vorauszahlung vom 10.03.2027 ist gelöscht.');
      expect(await r.raten(), isEmpty);
    });
  });

  group('Bezahlt', () {
    testWidgets('abhaken: heute markiert, Meldung mit „Rückgängig“', (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(
        stichtag: tag(2027, 3, 12),
        daten: (u) async => id = await u.rate(tag(2027, 3, 10)),
      );
      await r.oeffne((c) => zeigeRateBezahlt(c, id));
      r.offen(_bezahlt);
      r.zeigt('Vorauszahlung 2027 vom 10.03.2027 – 275,00 €');
      r.zeigt('Bei einer Überweisung zählt der Tag, an dem das Geld beim Finanzamt '
          'gutgeschrieben wird.');
      r.zeigt('Hast du einen anderen Betrag gezahlt, ändere zuerst die Rate.');
      expect(find.text('Zurücknehmen'), findsNothing);
      expect(find.textContaining('Sonderausgabe'), findsNothing);
      expect(r.inhalt('Bezahlt am'), '12.03.2027');
      expect(r.markiert('Bezahlt am'), const TextSelection(baseOffset: 0, extentOffset: 10));
      await r.fuelle('Bezahlt am', '09.03.2027');
      await r.haupt('Abhaken');
      r.zu();
      expect(r.meldung(), 'Die Vorauszahlung vom 10.03.2027 ist als bezahlt eingetragen.');
      expect((await r.rate(id)).bezahltAm, tag(2027, 3, 9));

      await r.tippe(find.text('Rückgängig'));
      expect(r.meldung(), 'Die Vorauszahlung vom 10.03.2027 ist wieder offen.');
      expect((await r.rate(id)).bezahltAm, isNull);
    });

    testWidgets('„Rückgängig“ wirkt auch nach dem Wechsel des Moduls', (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(
        stichtag: tag(2027, 3, 12),
        daten: (u) async => id = await u.rate(tag(2027, 3, 10)),
      );
      await r.oeffne((c) => zeigeRateBezahlt(c, id));
      await r.haupt('Abhaken');
      await r.wechsleModul();
      r.repo.fehler = 'Platte voll';
      await r.tippe(find.text('Rückgängig'));
      expect(r.meldung(), 'Der Haken ließ sich nicht zurücknehmen. (Platte voll)');
      expect((await r.rate(id)).bezahltAm, tag(2027, 3, 12));
    });

    testWidgets('„Rückgängig“ nach dem Wechsel ohne Fehler', (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(
        stichtag: tag(2027, 3, 12),
        daten: (u) async => id = await u.rate(tag(2027, 3, 10)),
      );
      await r.oeffne((c) => zeigeRateBezahlt(c, id));
      await r.haupt('Abhaken');
      await r.wechsleModul();
      await r.tippe(find.text('Rückgängig'));
      expect(r.meldung(), 'Die Vorauszahlung vom 10.03.2027 ist wieder offen.');
      expect((await r.rate(id)).bezahltAm, isNull);
    });

    testWidgets('Datum fehlt oder liegt in der Zukunft', (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(
        stichtag: tag(2027, 3, 12),
        daten: (u) async => id = await u.rate(tag(2027, 3, 10)),
      );
      await r.oeffne((c) => zeigeRateBezahlt(c, id));
      await r.fuelle('Bezahlt am', '13.03.2027');
      await r.haupt('Abhaken');
      expect(r.feldfehler('Bezahlt am'), 'Das Datum liegt in der Zukunft');
      await r.fuelle('Bezahlt am', '');
      await r.haupt('Abhaken');
      expect(r.feldfehler('Bezahlt am'), 'Bitte ein Datum angeben');
      expect(r.repo.aufrufe, isEmpty);
    });

    testWidgets('Tag ändern: ohne Meldung; zurücknehmen: mit', (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(
        stichtag: tag(2027, 4, 1),
        daten: (u) async => id = await u.rate(tag(2027, 3, 10), bezahltAm: tag(2027, 3, 9)),
      );
      await r.oeffne((c) => zeigeRateBezahlt(c, id));
      expect(r.inhalt('Bezahlt am'), '09.03.2027');
      await r.fuelle('Bezahlt am', '08.03.2027');
      await r.haupt('Speichern');
      r.zu();
      expect(r.meldung(), isNull);
      expect((await r.rate(id)).bezahltAm, tag(2027, 3, 8));

      await r.oeffne((c) => zeigeRateBezahlt(c, id));
      // Ein unlesbarer Tag hindert das Zurücknehmen nicht.
      await r.fuelle('Bezahlt am', 'x');
      r.repo.fehler = 'Platte voll';
      await r.neben('Zurücknehmen');
      r.zeigt('Der Haken ließ sich nicht zurücknehmen. (Platte voll)');
      r.repo.fehler = null;
      await r.neben('Zurücknehmen');
      r.zu();
      expect(r.meldung(), 'Die Vorauszahlung vom 10.03.2027 ist wieder offen.');
      expect((await r.rate(id)).bezahltAm, isNull);
    });

    testWidgets('Kirchensteuer, die im Folgejahr zählt', (tester) async {
      late int mit, ohne;
      final r = _Rahmen(tester);
      await r.starte(
        stichtag: tag(2028, 1, 5),
        daten: (u) async {
          mit = await u.rate(tag(2027, 12, 10));
          ohne = await u.rate(tag(2027, 9, 10), kirchensteuer: 0);
        },
      );
      await r.oeffne((c) => zeigeRateBezahlt(c, mit));
      const satz = 'Die Kirchensteuer darin (20,00 €) zählt als Sonderausgabe im Jahr der '
          'Zahlung, also 2028.';
      r.zeigt(satz);
      await r.fuelle('Bezahlt am', '31.12.2027');
      r.zeigtNicht(satz);
      await r.neben('Abbrechen');
      await r.oeffne((c) => zeigeRateBezahlt(c, ohne));
      expect(find.textContaining('Sonderausgabe'), findsNothing);
    });

    testWidgets('mit Namen: zwei Personen und die zweite immer', (tester) async {
      late int markus, petra, beide;
      final r = _Rahmen(tester);
      await r.starte(
        form: Steuerform.zusammen,
        daten: (u) async {
          markus = await u.rate(tag(2027, 3, 10));
          petra = await u.rate(tag(2027, 3, 10), wer: p2);
          beide = await u.rate(tag(2027, 3, 10), wer: gemeinsam);
        },
      );
      for (final (id, zeile) in [
        (markus, 'Vorauszahlung 2027 vom 10.03.2027 für Markus – 275,00 €'),
        (petra, 'Vorauszahlung 2027 vom 10.03.2027 für Petra – 275,00 €'),
        (beide, 'Vorauszahlung 2027 vom 10.03.2027 – 275,00 €'),
      ]) {
        await r.oeffne((c) => zeigeRateBezahlt(c, id));
        r.zeigt(zeile);
        await r.neben('Abbrechen');
      }
    });

    testWidgets('Fehler beim Abhaken; Doppelklick hakt einmal ab', (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(
        stichtag: tag(2027, 3, 12),
        daten: (u) async => id = await u.rate(tag(2027, 3, 10)),
      );
      await r.oeffne((c) => zeigeRateBezahlt(c, id));
      r.repo.fehler = 'Platte voll';
      await r.haupt('Abhaken');
      r.zeigt('Der Haken ließ sich nicht speichern. (Platte voll)');
      r.repo
        ..fehler = null
        ..aufrufe.clear();
      await r.doppelklick(r.knopf('Abhaken'));
      expect(r.repo.aufrufe, ['bezahltSetzen']);
      r.zu();
      expect(r.meldung(), isNotNull);
      // Trotz „Rückgängig“ geht die Meldung von selbst.
      await tester.pump(const Duration(seconds: 5));
      await r.ruhe();
      expect(r.meldung(), isNull);
    });

    testWidgets('fehlt die Rate, steht eine Meldung da', (tester) async {
      final r = _Rahmen(tester);
      await r.starte();
      await r.oeffne((c) => zeigeRateBezahlt(c, 77));
      r.zu();
      expect(r.meldung(), 'Diese Vorauszahlung gibt es nicht mehr.');
      await r.oeffne((c) => rateWiederOffen(c, 77));
      expect(r.meldung(), 'Diese Vorauszahlung gibt es nicht mehr.');
    });

    testWidgets('verschwindet die Rate bei offenem Dialog, steht es darin', (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(
        stichtag: tag(2027, 3, 12),
        daten: (u) async => id = await u.rate(tag(2027, 3, 10)),
      );
      await r.oeffne((c) => zeigeRateBezahlt(c, id));
      await tester.runAsync(() => r.db.delete(r.db.steuervorauszahlungen).go());
      await r.haupt('Abhaken');
      r.zeigt('Diese Vorauszahlung gibt es nicht mehr.');
    });

    testWidgets('Raten nicht lesbar: Meldung statt Dialog', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(dazu: [
        vorauszahlungenProvider.overrideWith((_) => Stream.error('Datei beschädigt')),
      ]);
      await r.oeffne((c) => zeigeRateBezahlt(c, 1));
      r.zu();
      expect(
        r.meldung(),
        'Die Vorauszahlungen ließen sich nicht lesen. (Datei beschädigt)',
      );
    });

    testWidgets('wieder offen, ohne Dialog', (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(
        stichtag: tag(2027, 4, 1),
        daten: (u) async => id = await u.rate(tag(2027, 3, 10), bezahltAm: tag(2027, 3, 9)),
      );
      r.repo.fehler = 'Platte voll';
      await r.oeffne((c) => rateWiederOffen(c, id));
      expect(r.meldung(), 'Der Haken ließ sich nicht zurücknehmen. (Platte voll)');
      r.repo.fehler = null;
      await r.oeffne((c) => rateWiederOffen(c, id));
      expect(r.meldung(), 'Die Vorauszahlung vom 10.03.2027 ist wieder offen.');
      expect((await r.rate(id)).bezahltAm, isNull);
    });

    testWidgets('beschädigter Betrag: Die Zeile kommt ohne ihn aus', (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(
        stichtag: tag(2028, 1, 5),
        daten: (u) async => id = await u.rate(tag(2027, 3, 10)),
      );
      await r.sql('UPDATE steuervorauszahlungen SET kirchensteuer = 9e999');
      await r.ruhe();
      await r.oeffne((c) => zeigeRateBezahlt(c, id));
      r.zeigt('Vorauszahlung 2027 vom 10.03.2027');
      expect(tester.takeException(), isNull);
    });
  });

  group('Ausgabe zuordnen', () {
    testWidgets('ohne Ausgabe: Kästchen aus, auf Wunsch alle Raten des Jahres', (tester) async {
      late int a, id;
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async {
        a = await _ausgabe(u);
        id = await u.rate(tag(2027, 3, 10));
        await u.rate(tag(2027, 6, 10));
        await u.rate(tag(2028, 3, 10));
      });
      await r.zuordnen(id);
      expect(find.text(_zuordnen), findsOneWidget);
      r.zeigt('Vorauszahlung 2027 vom 10.03.2027 – 275,00 €');
      expect(r.ausgaben().first, 'Keine');
      expect(r.angehakt('Für alle Raten für 2027'), isFalse);
      await r.waehleAusgabe('Steuervorauszahlung – 275,00 €, vierteljährlich');
      await r.haupt('Zuordnen');
      r.zu();
      expect(r.meldung(), 'Die Ausgabe ist zugeordnet.');
      expect([for (final x in await r.raten()) x.ausgabeId], [a, null, null]);

      await r.zuordnen(id);
      await r.hake('Für alle Raten für 2027');
      await r.haupt('Zuordnen');
      expect([for (final x in await r.raten()) x.ausgabeId], [a, a, null]);
      expect(r.repo.aufrufe, ['ausgabeZuordnen', 'ausgabeZuordnen']);
    });

    testWidgets('entfernen, bei der einzigen Rate ohne Kästchen', (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async {
        id = await u.rate(tag(2027, 3, 10), ausgabeId: await _ausgabe(u));
      });
      await r.zuordnen(id);
      expect(r.ausgaben().first, 'Steuervorauszahlung – 275,00 €, vierteljährlich');
      expect(find.byType(CheckboxListTile), findsNothing);
      await r.waehleAusgabe('Keine');
      r.zeigt(_ohneAusgabe);
      await r.haupt('Zuordnen');
      expect(r.meldung(), 'Die Zuordnung ist entfernt.');
      expect((await r.rate(id)).ausgabeId, isNull);
    });

    testWidgets('bisherige gelöscht: Satz dazu, die anderen damit sind angehakt',
        (tester) async {
      late int a, id;
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async {
        a = await _ausgabe(u);
        id = await u.rate(tag(2027, 3, 10), ausgabeId: 99);
        await u.rate(tag(2027, 6, 10), ausgabeId: 99);
        await u.rate(tag(2027, 9, 10), ausgabeId: 99);
        await u.rate(tag(2027, 12, 10));
      });
      await r.zuordnen(id);
      r.zeigt('Die bisher zugeordnete Ausgabe gibt es nicht mehr.');
      expect(r.angehakt('Auch für die 2 anderen Raten für 2027 mit derselben Ausgabe'), isTrue);
      expect(r.ausgaben().first, 'Steuervorauszahlung – 275,00 €, vierteljährlich');
      await r.haupt('Zuordnen');
      expect([for (final x in await r.raten()) x.ausgabeId], [a, a, a, null]);
      expect(r.repo.aufrufe, ['ausgabeZuordnen']);
    });

    testWidgets('bisherige gelöscht, eine andere damit: Einzahl', (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async {
        id = await u.rate(tag(2027, 3, 10), ausgabeId: 99);
        await u.rate(tag(2027, 6, 10), ausgabeId: 99);
      });
      await r.zuordnen(id);
      expect(r.angehakt('Auch für die andere Rate für 2027 mit derselben Ausgabe'), isTrue);
      r.zeigt(_nochKeine);
    });

    testWidgets('die angehakten bleiben die mit derselben fehlenden Ausgabe', (tester) async {
      late int neu, andere, id, weg;
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async {
        neu = await _ausgabe(u);
        andere = await _ausgabe(u, name: 'Finanzamt');
        id = await u.rate(tag(2027, 3, 10), ausgabeId: 99);
        weg = await u.rate(tag(2027, 6, 10), ausgabeId: 99);
        await u.rate(tag(2027, 9, 10), ausgabeId: andere);
      });
      await r.zuordnen(id);
      expect(r.angehakt('Auch für die andere Rate für 2027 mit derselben Ausgabe'), isTrue);
      await tester.runAsync(
        () => (r.db.delete(r.db.steuervorauszahlungen)..where((z) => z.id.equals(weg))).go(),
      );
      await r.ruhe();
      expect(find.byType(CheckboxListTile), findsNothing);
      await r.haupt('Zuordnen');
      expect([for (final x in await r.raten()) x.ausgabeId], [neu, andere]);
    });

    testWidgets('alle Raten des Jahres heißt alle, die es beim Zuordnen gibt', (tester) async {
      late int a, id;
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async {
        a = await _ausgabe(u);
        id = await u.rate(tag(2027, 3, 10), ausgabeId: a);
        await u.rate(tag(2027, 6, 10));
      });
      await r.zuordnen(id);
      await r.hake('Für alle Raten für 2027');
      await tester.runAsync(() => r.u.rate(tag(2027, 9, 10)));
      // Der Dialog hat davon noch kein Bild gezeichnet.
      await tester.tap(r.knopf('Zuordnen'));
      await r.ruhe();
      r.zu();
      expect([for (final x in await r.raten()) x.ausgabeId], [a, a, a]);
    });

    testWidgets('eine früher beendete Ausgabe bleibt wählbar', (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async {
        final a = await _ausgabe(u, beginn: tag(2025, 3, 15), ende: tag(2026, 12, 31));
        id = await u.rate(tag(2027, 3, 10), ausgabeId: a);
      });
      await r.zuordnen(id);
      expect(r.ausgaben(), [
        'Steuervorauszahlung – 275,00 €, vierteljährlich',
        'Keine',
        'Steuervorauszahlung – 275,00 €, vierteljährlich',
      ]);
      r.zeigtNicht('Die bisher zugeordnete Ausgabe gibt es nicht mehr.');
      // Auch nach einem Fehlgriff.
      await r.waehleAusgabe('Keine');
      expect(r.ausgaben(), hasLength(3));
    });

    testWidgets('Fehler: Zeile im Dialog, die Knöpfe sind wieder frei', (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async => id = await u.rate(tag(2027, 3, 10)));
      await r.zuordnen(id);
      r.repo.fehler = 'Platte voll';
      await r.haupt('Zuordnen');
      r.zeigt('Die Zuordnung ließ sich nicht speichern. (Platte voll)');
      r.repo.fehler = null;
      await r.haupt('Zuordnen');
      r.zu();
    });
  });

  group('Löschen', () {
    testWidgets('offen, mit Ausgabe, bezahlt: der Satz passt', (tester) async {
      late int offen, mit, beides, tot;
      final r = _Rahmen(tester);
      await r.starte(
        stichtag: tag(2028, 1, 5),
        daten: (u) async {
          final a = await _ausgabe(u);
          offen = await u.rate(tag(2027, 3, 10));
          mit = await u.rate(tag(2027, 6, 10), ausgabeId: a);
          beides = await u.rate(tag(2027, 9, 10), ausgabeId: a, bezahltAm: tag(2027, 9, 9));
          tot = await u.rate(tag(2027, 12, 10), ausgabeId: 99, bezahltAm: tag(2027, 12, 9));
        },
      );
      const ende = '(275,00 €) wird gelöscht und zählt nicht mehr in der Schätzung.';
      for (final (id, text) in [
        (offen, 'Die Vorauszahlung vom 10.03.2027 $ende'),
        (mit, 'Die Vorauszahlung vom 10.06.2027 $ende Die Ausgabe bleibt.'),
        (
          beides,
          'Die Vorauszahlung vom 10.09.2027 $ende Die Ausgabe bleibt. Sie ist als bezahlt '
              'eingetragen.',
        ),
        (tot, 'Die Vorauszahlung vom 10.12.2027 $ende Sie ist als bezahlt eingetragen.'),
      ]) {
        final rate = await r.rate(id);
        await r.oeffne((c) => loescheRate(c, rate));
        r.offen(_loeschen);
        r.zeigt(text);
        await r.neben('Abbrechen');
      }
      expect(await r.raten(), hasLength(4));
      expect(r.meldung(), isNull);

      final rate = await r.rate(offen);
      r.repo.fehler = 'Platte voll';
      await r.oeffne((c) => loescheRate(c, rate));
      await r.haupt('Löschen');
      expect(r.meldung(), 'Die Vorauszahlung ließ sich nicht löschen. (Platte voll)');
      r.repo.fehler = null;
      await r.oeffne((c) => loescheRate(c, rate));
      await r.haupt('Löschen');
      expect(r.meldung(), 'Die Vorauszahlung vom 10.03.2027 ist gelöscht.');
      expect(await r.raten(), hasLength(3));
      // Ein zweites Mal gibt es sie nicht mehr.
      await r.oeffne((c) => loescheRate(c, rate));
      expect(r.meldung(), 'Diese Vorauszahlung gibt es nicht mehr.');
    });

    testWidgets('beschädigter Betrag: ohne Klammer', (tester) async {
      late int id;
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async => id = await u.rate(tag(2027, 3, 10)));
      final rate = await r.rate(id);
      await r.sql('UPDATE steuervorauszahlungen SET soli = 9e999');
      await r.ruhe();
      await r.oeffne((c) => loescheRate(c, rate));
      r.zeigt('Die Vorauszahlung vom 10.03.2027 wird gelöscht und zählt nicht mehr in der '
          'Schätzung.');
    });
  });

  group('Alle Dialoge', () {
    // Eine bezahlte Rate im März, eine offene im Juni und eine Ausgabe.
    late int bezahlt, offen;
    Future<void> daten(Steuerumgebung u) async {
      await _ausgabe(u);
      bezahlt = await u.rate(tag(2027, 3, 10), bezahltAm: tag(2027, 3, 9));
      offen = await u.rate(tag(2027, 6, 10));
    }

    Future<void> planMitDoppelter(_Rahmen r) async {
      await r.plan();
      await r.fuelle(_est, '40');
      await r.hake('10.03.2027');
    }

    Future<void> bearbeiteOffene(_Rahmen r) async {
      await r.einzelne(await r.rate(offen));
      await r.fuelle('Notiz', 'neu');
      await r.fuelle('Einkommensteuer', '99');
    }

    Future<void> aendereZahlung(_Rahmen r) async {
      await r.oeffne((c) => zeigeRateBezahlt(c, bezahlt));
      await r.fuelle('Bezahlt am', '08.03.2027');
    }

    Future<void> hakeAb(_Rahmen r) => r.oeffne((c) => zeigeRateBezahlt(c, offen));

    Future<void> ordneZu(_Rahmen r) async {
      await r.zuordnen(offen);
      await r.waehleAusgabe('Steuervorauszahlung – 275,00 €, vierteljährlich');
      await r.hake('Für alle Raten für 2027');
    }

    Finder haupt(_Rahmen r, String text) => r.knopf(text);
    Finder neben(_Rahmen r, String text) => find.widgetWithText(TextButton, text).last;

    for (final (name, bisDahin, knopf, aufrufe, anzahl) in <(
      String,
      Future<void> Function(_Rahmen r),
      Finder Function(_Rahmen r),
      List<String>,
      int,
    )>[
      (
        'Eintragen einer Rate',
        (r) async {
          await r.einzelne();
          await r.fuelle('Einkommensteuer', '40');
        },
        (r) => haupt(r, 'Eintragen'),
        ['anlegen'],
        3,
      ),
      (
        'Zusätzlich eintragen',
        (r) async {
          await planMitDoppelter(r);
          await r.haupt('Eintragen');
        },
        (r) => haupt(r, 'Zusätzlich eintragen'),
        ['anlegen', 'anlegen'],
        5,
      ),
      ('Speichern', bearbeiteOffene, (r) => haupt(r, 'Speichern'), ['aendern'], 2),
      (
        'Trotzdem speichern',
        (r) async {
          await bearbeiteOffene(r);
          await r.fuelle('Fällig am', '10.03.2027');
          await r.haupt('Speichern');
        },
        (r) => haupt(r, 'Trotzdem speichern'),
        ['aendern', 'aendern'],
        2,
      ),
      (
        'Speichern des Zahlungstags',
        aendereZahlung,
        (r) => haupt(r, 'Speichern'),
        ['bezahltSetzen'],
        2,
      ),
      (
        'Zurücknehmen',
        aendereZahlung,
        (r) => neben(r, 'Zurücknehmen'),
        ['bezahltZuruecknehmen'],
        2,
      ),
      (
        'Rückgängig',
        (r) async {
          await hakeAb(r);
          await r.haupt('Abhaken');
        },
        (r) => find.text('Rückgängig'),
        ['bezahltSetzen', 'bezahltZuruecknehmen'],
        2,
      ),
      ('Zuordnen', ordneZu, (r) => haupt(r, 'Zuordnen'), ['ausgabeZuordnen'], 2),
      (
        'Löschen',
        (r) async {
          final rate = await r.rate(offen);
          await r.oeffne((c) => loescheRate(c, rate));
        },
        (r) => haupt(r, 'Löschen'),
        ['loeschen'],
        1,
      ),
      (
        'Löschen aus dem Dialog',
        (r) async {
          await bearbeiteOffene(r);
          await r.doppelklick(neben(r, 'Löschen'));
          r.offen(_loeschen);
        },
        (r) => haupt(r, 'Löschen'),
        ['loeschen'],
        1,
      ),
    ]) {
      testWidgets('Doppelklick auf „$name“ schreibt einmal', (tester) async {
        final r = _Rahmen(tester);
        await r.starte(stichtag: tag(2027, 4, 1), daten: daten);
        await bisDahin(r);
        await r.doppelklick(knopf(r));
        expect(r.repo.aufrufe, aufrufe);
        expect(await r.raten(), hasLength(anzahl));
        r.zu();
        expect(find.byType(AlertDialog), findsNothing);
        r.offen('Steuer');
        expect(tester.takeException(), isNull);
      });
    }

    for (final (name, oeffnen, knopf, fehler) in <(
      String,
      Future<void> Function(_Rahmen r),
      String,
      String,
    )>[
      (
        _neueRaten,
        planMitDoppelter,
        'Eintragen',
        'Die Vorauszahlungen ließen sich nicht speichern. (',
      ),
      (_bearbeiten, bearbeiteOffene, 'Speichern', 'Die Vorauszahlung ließ sich nicht speichern. ('),
      (_bezahlt, hakeAb, 'Abhaken', 'Der Haken ließ sich nicht speichern. ('),
      (
        '$_bezahlt, geändert',
        aendereZahlung,
        'Speichern',
        'Der Haken ließ sich nicht speichern. (',
      ),
      (_zuordnen, ordneZu, 'Zuordnen', 'Die Zuordnung ließ sich nicht speichern. ('),
    ]) {
      testWidgets('$name: Abbrechen und Escape ändern nichts', (tester) async {
        final r = _Rahmen(tester);
        await r.starte(stichtag: tag(2027, 4, 1), daten: daten);
        final vorher = await r.bestand();
        await oeffnen(r);
        await r.neben('Abbrechen');
        r.zu();
        await oeffnen(r);
        await r.taste(LogicalKeyboardKey.escape);
        r.zu();
        expect(await r.bestand(), vorher);
        expect(r.repo.aufrufe, isEmpty);
        expect(r.meldung(), isNull);
      });

      testWidgets('$name: scheitert es mittendrin, bleibt alles wie vorher', (tester) async {
        final r = _Rahmen(tester);
        await r.starte(stichtag: tag(2027, 4, 1), daten: daten);
        final vorher = await r.bestand();
        // Die zweite neue Zeile scheitert und jede Änderung an der zweiten Rate; die
        // erste ist da schon geschrieben.
        await r.sql('CREATE TRIGGER voll_neu BEFORE INSERT ON steuervorauszahlungen '
            'WHEN (SELECT COUNT(*) FROM steuervorauszahlungen) >= 3 '
            "BEGIN SELECT RAISE(ABORT, 'voll'); END");
        await r.sql('CREATE TRIGGER voll_alt BEFORE UPDATE ON steuervorauszahlungen '
            'WHEN OLD.id = $offen OR NEW.bezahlt_am IS NOT OLD.bezahlt_am '
            "BEGIN SELECT RAISE(ABORT, 'voll'); END");
        await oeffnen(r);
        await r.haupt(knopf);
        if (name == _neueRaten) await r.haupt('Zusätzlich eintragen');
        expect(find.byType(Dialograhmen), findsOneWidget);
        expect(find.textContaining(fehler), findsOneWidget);
        expect(await r.bestand(), vorher);
        if (name == _neueRaten) expect(r.inhalt(_est), '40');

        await r.sql('DROP TRIGGER voll_neu');
        await r.sql('DROP TRIGGER voll_alt');
        await r.haupt(knopf);
        if (name == _neueRaten) await r.haupt('Zusätzlich eintragen');
        r.zu();
        expect(await r.bestand(), isNot(vorher));
      });
    }

    testWidgets('die Fehlerzeile rollt ins Bild', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(
        stichtag: tag(2027, 4, 1),
        form: Steuerform.zusammen,
        daten: daten,
        fenster: const Size(1100, 700),
      );
      r.repo.fehler = 'Platte voll';
      await r.plan();
      // Oben im Dialog, die Knöpfe liegen außerhalb.
      await r.fuelle(_est, '40');
      expect(r.knopf('Eintragen').hitTestable(), findsNothing);
      await r.taste(LogicalKeyboardKey.enter);
      r.imBild('Die Vorauszahlungen ließen sich nicht speichern. (Platte voll)');
      await r.taste(LogicalKeyboardKey.escape);

      await r.einzelne(await r.rate(bezahlt));
      await tester.enterText(r.feld('Einkommensteuer'), '40');
      await r.ruhe();
      expect(r.knopf('Speichern').hitTestable(), findsNothing);
      await r.taste(LogicalKeyboardKey.enter);
      r.imBild('Die Vorauszahlung ließ sich nicht speichern. (Platte voll)');
    });

    for (final (name, oeffnen, knopf) in <(
      String,
      Future<void> Function(_Rahmen r),
      String,
    )>[
      (_bearbeiten, (r) async => r.einzelne(await r.rate(offen)), 'Speichern'),
      (_zuordnen, (r) => r.zuordnen(offen), 'Zuordnen'),
    ]) {
      testWidgets('$name: Ladekreis, dann die Felder', (tester) async {
        final frei = Completer<void>();
        final r = _Rahmen(tester);
        await r.starte(daten: daten, dazu: [
          vorauszahlungenProvider.overrideWith(
            (ref) => zurueckgehalten(
              ref.watch(vorauszahlungenRepositoryProvider).beobachte(),
              frei.future,
            ),
          ),
        ]);
        await oeffnen(r);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(r.ausgabefeld, findsNothing);
        expect(tester.widget<FilledButton>(r.knopf(knopf)).onPressed, isNull);
        frei.complete();
        await r.ruhe();
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(r.ausgabefeld, findsOneWidget);
        expect(tester.widget<FilledButton>(r.knopf(knopf)).onPressed, isNotNull);
      });

      testWidgets('$name: nicht lesbar', (tester) async {
        final r = _Rahmen(tester);
        await r.starte(daten: daten, dazu: [
          vorauszahlungenProvider.overrideWith((_) => Stream.error('Datei beschädigt')),
        ]);
        await oeffnen(r);
        r.zeigt('Die Angaben zu 2027 lassen sich gerade nicht lesen. (Datei beschädigt)');
        expect(r.ausgabefeld, findsNothing);
        expect(tester.widget<FilledButton>(r.knopf(knopf)).onPressed, isNull);
      });
    }

    testWidgets('$_bezahlt: geht erst auf, wenn die Rate gelesen ist, und nur einmal',
        (tester) async {
      final frei = Completer<void>();
      final r = _Rahmen(tester);
      await r.starte(daten: daten, dazu: [
        vorauszahlungenProvider.overrideWith(
          (ref) => zurueckgehalten(
            ref.watch(vorauszahlungenRepositoryProvider).beobachte(),
            frei.future,
          ),
        ),
      ]);
      await hakeAb(r);
      await hakeAb(r);
      r.zu();
      frei.complete();
      await r.ruhe();
      expect(find.byType(Dialograhmen), findsOneWidget);
      r.offen(_bezahlt);
    });
  });

  testWidgets('im kleinsten Fenster mit langen Namen läuft nichts über', (tester) async {
    final lang = 'Markus ${'Sehrlangername-' * 8}';
    late int id;
    final r = _Rahmen(tester);
    await r.starte(
      stichtag: tag(2028, 1, 5),
      form: Steuerform.zusammen,
      fenster: const Size(1100, 700),
      daten: (u) async {
        await u.person(p1, PersonenCompanion(name: Value(lang)));
        final a = await _ausgabe(u, name: 'Steuervorauszahlung ${'an das Finanzamt ' * 8}');
        id = await u.rate(
          tag(2027, 3, 10),
          einkommensteuer: 123456789.12,
          ausgabeId: a,
          bezahltAm: tag(2028, 1, 4),
        );
        await u.rate(tag(2027, 6, 10));
      },
    );
    final rate = await r.rate(id);
    await r.plan(nachBescheid: tag(2027, 4, 1));
    await r.waehlePerson(lang);
    // Gekürzt; den ganzen Namen zeigt der Tooltip.
    expect(
      find.byWidgetPredicate((w) => w is Tooltip && w.message == lang),
      findsOneWidget,
    );
    await r.fuelle(_est, '123456789');
    await r.hake(_verschieden);
    await r.haupt('Eintragen');
    await r.taste(LogicalKeyboardKey.escape);
    await r.einzelne(rate);
    await r.fuelle('Einkommensteuer', '');
    await r.fuelle('Solidaritätszuschlag', '');
    await r.fuelle('Kirchensteuer', '');
    await r.haupt('Speichern');
    r.zeigt(_keinBetrag);
    await r.taste(LogicalKeyboardKey.escape);
    await r.oeffne((c) => zeigeRateBezahlt(c, id));
    expect(find.textContaining(lang), findsOneWidget);
    await r.taste(LogicalKeyboardKey.escape);
    await r.oeffne((c) => zeigeAusgabeZuordnen(c, rate));
    await r.taste(LogicalKeyboardKey.escape);
    r.zu();
    expect(tester.takeException(), isNull);
  });
}
