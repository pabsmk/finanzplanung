// Wohnungen und Häuser anlegen, bearbeiten, beenden, löschen und verwalten.
import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostenbegriffe.dart';
import 'package:finanzplanung/domain/nebenkosten/wohnung.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/infozeichen.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/wohnung_dialoge.dart';
import 'package:finanzplanung/ui/zaehler/wohnungen_anbieter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'abrechnungen_daten.dart';
import 'test_app.dart' show tooltipMit;
import 'wohnungsrahmen.dart';

const _lang = 'Ferienwohnung Müritz mit Bootssteg und Gartenhaus';
const _offene35a = 'Nicht festgehaltene § 35a-Beträge dieser Wohnung zählen dann nicht mehr. '
    'Halte sie vorher fest, wenn ihr in der Zeit dort gewohnt habt.';

void _test(String name, WidgetTesterCallback ablauf) => testWidgets(
      name,
      ablauf,
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );

extension on Wohnungsrahmen {
  Future<void> tippe(Finder ziel) async {
    await tester.ensureVisible(ziel);
    await tester.pumpAndSettle();
    await tester.tap(ziel);
    await warte();
  }

  Future<void> schreibe(String feld, String text) async {
    await tester.enterText(wohnungsfeld(feld), text);
    await tester.pumpAndSettle();
  }

  Future<void> neu() => zeige(zeigeWohnung);
  Future<void> bearbeite(String name) =>
      zeige((c, ref) => zeigeWohnung(c, ref, bisher: mit(name)));
  Future<void> beende(String name) => zeige((c, ref) => zeigeWohnungBeenden(c, ref, mit(name)));
  Future<void> loesche(String name) => zeige((c, ref) => zeigeWohnungLoeschen(c, ref, mit(name)));
  Future<void> verwalte() => zeige(zeigeWohnungenVerwalten);

  Future<void> nutzung(String text) async {
    await tippe(find.byType(DropdownButtonFormField<Wohnform>));
    await tippe(find.text(text).last);
  }

  String inhalt(String feld) =>
      tester.widget<EditableText>(wohnungsfeld(feld)).controller.text;

  Future<Wohnung> gespeichert(int id) async => (await alle()).singleWhere((w) => w.id == id);

  Future<T> aus<T>(Future<T> Function(AppDatenbank db) lies) async =>
      (await tester.runAsync(() => lies(db))) as T;

  Future<NebenkosteneckdatenZeile> eckdaten(int id) => aus((db) =>
      (db.select(db.nebenkosteneckdaten)..where((e) => e.id.equals(id))).getSingle());
}

bool _an(WidgetTester tester, String text) =>
    tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, text)).value!;

bool _frei(WidgetTester tester, String text) =>
    tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, text)).onChanged !=
    null;

/// Was in der offenen Auswahl aus Punkten gewählt ist.
String _punkt<T>(WidgetTester tester) {
  final gruppe = find.byType(RadioGroup<T>).last;
  final wert = tester.widget<RadioGroup<T>>(gruppe).groupValue;
  final punkt = tester
      .widgetList<RadioListTile<T>>(
        find.descendant(of: gruppe, matching: find.byType(RadioListTile<T>)),
      )
      .singleWhere((r) => r.value == wert);
  return (punkt.title! as Text).data!;
}

List<String> _infos(WidgetTester tester) =>
    [for (final i in tester.widgetList<Infozeichen>(find.byType(Infozeichen))) i.text];

String _band(WidgetTester tester) =>
    tester.widget<Hinweisband>(find.byType(Hinweisband)).text;

/// Ob der Fokus auf [ziel] oder darin steht.
bool _fokusIn(WidgetTester tester, Finder ziel) {
  final fokus = FocusManager.instance.primaryFocus?.context;
  if (fokus == null) return false;
  final element = tester.element(ziel);
  var darin = fokus == element;
  fokus.visitAncestorElements((e) {
    if (e == element) darin = true;
    return !darin;
  });
  return darin;
}

Finder _eintrag(String text) => find.widgetWithText(MenuItemButton, text);

/// Öffnet das Menü der Zeile [name] im Dialog „Wohnungen und Häuser“.
Future<void> _menue(Wohnungsrahmen r, String name) => r.tippe(
      find.byWidgetPredicate((w) => w is Wohnungsmenue && w.name == name),
    );

/// Kein Wort, mit dem die App urteilte oder riete, und kein „Objekt“.
void _pruefeWorte(WidgetTester tester) {
  final texte = [
    for (final t in tester.widgetList<Text>(find.byType(Text))) t.data ?? '',
    ..._infos(tester),
    for (final t in tester.widgetList<Tooltip>(find.byType(Tooltip))) t.message ?? '',
  ];
  for (final t in texte) {
    for (final wort in [
      'empfehl', 'falsch', 'unzulässig', 'du musst', 'hast anspruch', 'objekt', //
      'hauptwohnung',
    ]) {
      expect(t.toLowerCase(), isNot(contains(wort)));
    }
  }
}

void main() {
  group('Anlegen', () {
    _test('der Vorschlag folgt der Nutzung, bis ein Name getippt ist', (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: gemietete);
      await r.neu();
      expect(find.text('Wohnung oder Haus anlegen'), findsOneWidget);
      final feld = tester.widget<EditableText>(wohnungsfeld('Name'));
      expect(feld.focusNode.hasFocus, isTrue);
      expect(feld.controller.text, 'Wohnung 2');
      expect(feld.controller.selection, const TextSelection(baseOffset: 0, extentOffset: 9));
      expect(_an(tester, 'Hier wohnen wir selbst'), isTrue);
      expect(_an(tester, 'Hier wohnen wir hauptsächlich'), isFalse);
      expect(find.text('Bisher ist es „Wohnung“.'), findsOneWidget);
      _pruefeWorte(tester);

      await r.nutzung('Eigenes Haus');
      expect(r.inhalt('Name'), 'Haus');
      await r.nutzung('Eigentumswohnung');
      expect(r.inhalt('Name'), 'Wohnung 2');
      await r.schreibe('Name', 'Am See');
      await r.nutzung('Eigenes Haus');
      expect(r.inhalt('Name'), 'Am See');
      await beendeWohnungsrahmen(tester);
    });

    _test('jede Nutzung zeigt ihre Felder und die Texte hinter den Zeichen', (tester) async {
      const pauschale = 'Bei einer Pauschale gibt es keine jährliche Abrechnung. Eine Erhöhung '
          'setzt eine Vereinbarung im Mietvertrag und eine begründete Erklärung in Textform '
          'voraus.';
      const anteil = 'Gerechnet wird mit eurem Anteil, und zwar nur im Verhältnis unter euch '
          'Eigentümern. Habt ihr etwas anderes vereinbart, trag die vereinbarte Quote ein.';
      const mea = 'Ohne andere Regelung gelten die Miteigentumsanteile laut Grundbuch; '
          'Teilungserklärung oder Beschluss können etwas anderes bestimmen. Bei baulichen '
          'Veränderungen übernimmst du den Betrag aus der Abrechnung.';
      const haupt = 'Wohngeld knüpft an deinen Lebensmittelpunkt an, das Melderecht an die '
          'vorwiegend benutzte Wohnung. Die Angaben hier sind nur Bezeichnungen in der App und '
          'ändern weder Meldung noch Bescheid.';
      final r = await starteWohnungsrahmen(tester);
      await r.neu();
      expect(
        find.text('Entscheidend ist, ob ihr mietet oder ob euch die Wohnung gehört. Eine '
            'gemietete Eigentumswohnung ist „Gemietet“.'),
        findsOneWidget,
      );
      const einzug = 'Ohne eingetragene Abrechnung rechnet die App daraus den ersten Zeitraum.';
      expect(find.text(einzug), findsOneWidget);
      expect(_infos(tester), [haupt]);
      await r.tippe(find.text('Pauschale ohne Abrechnung'));
      expect(_infos(tester), [pauschale, haupt]);
      expect(find.text(einzug), findsNothing);
      _pruefeWorte(tester);

      await r.nutzung('Eigenes Haus');
      expect(find.text('Nebenkosten'), findsNothing);
      expect(find.text('Miteigentumsanteile'), findsNothing);
      expect(find.text('Wem gehört es?'), findsOneWidget);
      expect(_infos(tester), [haupt]);
      await r.tippe(find.text('Zur Hälfte'));
      expect(_infos(tester), [anteil, haupt]);
      expect(wohnungsfeld('Unser Teil'), findsNothing);

      await r.nutzung('Eigentumswohnung');
      await r.tippe(find.text('Anderer Anteil'));
      expect(wohnungsfeld('Unser Teil'), findsOneWidget);
      expect(wohnungsfeld('von insgesamt'), findsOneWidget);
      expect(_infos(tester), [anteil, mea, haupt]);
      expect(
        find.text('Danach werden Kosten im Haus verteilt. Das ist nicht euer Anteil an der '
            'Wohnung.'),
        findsOneWidget,
      );
      _pruefeWorte(tester);

      // Ein Klick auf das Zeichen schaltet nichts um.
      final vorher = _an(tester, 'Hier wohnen wir hauptsächlich');
      await r.tippe(find.byType(Infozeichen).last);
      expect(_an(tester, 'Hier wohnen wir hauptsächlich'), vorher);
      await tester.pump(const Duration(seconds: 10));
      await beendeWohnungsrahmen(tester);
    });

    _test('Speichern legt an, zeigt die neue und merkt sich das nicht', (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: gemietete);
      await r.neu();
      await r.nutzung('Eigentumswohnung');
      await r.schreibe('Name', '  Ferienhaus ');
      await r.schreibe('Wohnfläche', '64,25');
      await r.schreibe('Personen im Haushalt', '2');
      await r.schreibe('Eingezogen am', '01.05.2020');
      await r.tippe(find.text('Anderer Anteil'));
      await r.schreibe('Unser Teil', '1');
      await r.schreibe('von insgesamt', '3');
      await r.schreibe('Eigene Anteile', '87');
      await r.schreibe('Anteile gesamt', '1000');
      await r.tippe(find.text('Hier wohnen wir selbst'));
      expect(_frei(tester, 'Hier wohnen wir hauptsächlich'), isFalse);
      expect(find.text('Nur möglich, wenn ihr dort selbst wohnt.'), findsOneWidget);
      expect(
        find.text('Für diese Wohnung hält die App nichts nach § 35a fest, weil ihr dort nicht '
            'selbst wohnt. Miteigentum allein reicht dafür nicht.'),
        findsOneWidget,
      );
      await r.tippe(find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      final neu = (await r.alle()).last;
      expect(
        (neu.name, neu.nutzung, neu.wohnflaeche, neu.personen, neu.quote),
        ('Ferienhaus', Wohnform.eigentumswohnung, 64.25, 2, 1 / 3),
      );
      expect((neu.meaEigen, neu.meaGesamt, neu.selbstBewohnt), (87, 1000, false));
      expect(neu.eingezogenAm, DateTime.utc(2020, 5));
      expect(r.vorlaeufig, '${neu.id}');
      expect(
        await r.aus((db) => (db.select(db.einstellungen)
              ..where((e) => e.schluessel.equals(Einstellung.zaehlerObjekt.schluessel)))
            .get()),
        isNot(contains(predicate<EinstellungZeile>((e) => e.wert == '${neu.id}'))),
      );
      await beendeWohnungsrahmen(tester);
    });

    _test('Enter speichert genau einmal, und nur einer der Dialoge öffnet sich', (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: gemietete);
      zeigeWohnung(r.context, r.ref);
      await r.neu();
      expect(find.byType(Dialog), findsOneWidget);
      await r.schreibe('Name', 'Garten');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await r.warte();
      expect(find.byType(Dialog), findsNothing);
      expect((await r.alle()).map((w) => w.name), ['Wohnung', 'Garten']);
      await beendeWohnungsrahmen(tester);
    });

    _test('geht während des Speicherns die Auswahl auf, schließen beide', (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: gemietete);
      await r.neu();
      await tester.tap(find.text('Speichern'));
      await tester.tap(find.byType(DropdownButtonFormField<Wohnform>), warnIfMissed: false);
      await r.warte();
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Eigenes Haus'), findsNothing);
      expect(r.context.mounted, isTrue);
      expect(await r.alle(), hasLength(2));
      await beendeWohnungsrahmen(tester);
    });

    _test('jedes Feld meldet, was nicht passt', (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: (db) async {
        await gemietete(db);
        await weitere(db, 'Altbau', beendet: DateTime.utc(2026, 11, 30));
      });
      await r.neu();
      await r.nutzung('Eigentumswohnung');
      await r.tippe(find.text('Anderer Anteil'));
      Future<void> meldet(Map<String, String> felder, Map<String, int> texte) async {
        for (final MapEntry(:key, :value) in felder.entries) {
          await r.schreibe(key, value);
        }
        await r.tippe(find.text('Speichern'));
        for (final MapEntry(:key, :value) in texte.entries) {
          expect(find.text(key), findsNWidgets(value), reason: '$felder');
        }
      }

      await meldet(
        {'Name': ' ', 'Eigene Anteile': '5'},
        {'Pflichtfeld': 1, 'Trag beide Werte ein oder lass beide leer': 1},
      );
      await meldet({'Name': 'WOHNUNG'}, {'Diesen Namen gibt es schon': 1});
      await meldet(
        {
          'Name': 'altbau', 'Wohnfläche': '0', 'Personen im Haushalt': '1,5', //
          'Eingezogen am': '32.13.', 'Unser Teil': '4', 'von insgesamt': '3',
          'Eigene Anteile': '9', 'Anteile gesamt': '8',
        },
        {
          'Diesen Namen gibt es schon (beendet)': 1,
          'Der Wert muss größer als 0 sein': 1,
          'Ganze Zahl ab 1': 1,
          'Datum als TT.MM.JJJJ': 1,
          'Höchstens so viel wie das Ganze': 1,
          'Höchstens der Gesamtwert': 1,
        },
      );
      await meldet(
        {
          'Wohnfläche': '-3', 'Personen im Haushalt': '0', 'Unser Teil': '-1', //
          'von insgesamt': '0', 'Eigene Anteile': '0', 'Anteile gesamt': '-8',
        },
        {'Der Wert muss größer als 0 sein': 5, 'Ganze Zahl ab 1': 1},
      );
      const riesig = '9999999999999999';
      await meldet(
        {
          'Wohnfläche': 'viel', 'Personen im Haushalt': riesig, 'Unser Teil': '', //
          'von insgesamt': riesig, 'Eigene Anteile': 'x', 'Anteile gesamt': riesig,
        },
        {'Bitte eine Zahl angeben': 3, 'Die Zahl ist zu groß': 3},
      );
      await meldet({'Personen im Haushalt': '0x10'}, {'Ganze Zahl ab 1': 1});
      expect(await r.alle(), hasLength(2));
      await beendeWohnungsrahmen(tester);
    });

    _test('nach einem Schreibfehler bleibt der Dialog offen, der zweite Versuch gelingt',
        (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: gemietete);
      await r.neu();
      await stoere(r, bei: 'INSERT');
      await r.tippe(find.text('Speichern'));
      final band = tester.widget<Hinweisband>(find.byType(Hinweisband));
      expect(band.text, startsWith('Das ließ sich nicht speichern. ('));
      expect(await r.alle(), hasLength(1));
      await stoereNichtMehr(r);
      await r.tippe(find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      expect(await r.alle(), hasLength(2));
      await beendeWohnungsrahmen(tester);
    });
  });

  group('Bearbeiten', () {
    _test('was das Feld nicht ganz zeigt, bleibt beim Umbenennen erhalten', (tester) async {
      late int id;
      final r = await starteWohnungsrahmen(tester, vorbereiten: (db) async {
        id = await weitere(
          db, 'Ferienhaus',
          wohnform: 'Eigentumswohnung', flaeche: 78.12345678, personen: 2, //
          quote: 0.123456789, meaEigen: 87.12345678, meaGesamt: 1000,
        );
      });
      await r.bearbeite('Ferienhaus');
      expect(find.text('Wohnung bearbeiten'), findsOneWidget);
      expect(tester.widget<EditableText>(wohnungsfeld('Name')).focusNode.hasFocus, isFalse);
      await r.schreibe('Name', 'Am See');
      await r.tippe(find.text('Speichern'));
      final w = await r.gespeichert(id);
      expect(
        (w.name, w.wohnflaeche, w.quote, w.meaEigen),
        ('Am See', 78.12345678, 0.123456789, 87.12345678),
      );
      await beendeWohnungsrahmen(tester);
    });

    _test('ein Anteil über 1 zählt als „Uns ganz“; ein Haus heißt auch so', (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: (db) async {
        await weitere(db, 'Landhaus', wohnform: 'Eigenheim', quote: 1.5);
      });
      await r.bearbeite('Landhaus');
      expect(find.text('Haus bearbeiten'), findsOneWidget);
      final gewaehlt = tester
          .widgetList<RadioListTile<Object>>(
            find.byWidgetPredicate((w) => w is RadioListTile<Object>),
          )
          .map((p) => (p.title! as Text).data);
      expect(gewaehlt, ['Uns ganz', 'Zur Hälfte', 'Anderer Anteil']);
      // Nur bei einem Anteil steht das Zeichen dahinter.
      expect(_infos(tester), hasLength(1));
      await beendeWohnungsrahmen(tester);
    });

    _test('inzwischen gelöscht: Der Dialog sagt es, beim Öffnen die Meldung', (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: ferienhaus);
      final w = r.mit('Ferienhaus');
      await r.bearbeite('Ferienhaus');
      await tester.runAsync(() => r.repo.loeschen(w.id));
      await r.tippe(find.text('Speichern'));
      const text = 'Diese Wohnung gibt es nicht mehr.';
      expect(tester.widget<Hinweisband>(find.byType(Hinweisband)).text, contains(text));
      await r.tippe(find.text('Abbrechen'));
      await r.zeige((c, ref) => zeigeWohnung(c, ref, bisher: w));
      expect(find.byType(Dialog), findsNothing);
      expect(find.text(text), findsOneWidget);
      await beendeWohnungsrahmen(tester);
    });

    _test('eine beendete: „hauptsächlich“ ist gesperrt, der Einzug liegt davor', (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: (db) async {
        await weitere(db, 'Altbau', beendet: DateTime.utc(2026, 11, 30));
      });
      await r.bearbeite('Altbau');
      expect(_frei(tester, 'Hier wohnen wir hauptsächlich'), isFalse);
      expect(find.text('Nur bei einer laufenden Wohnung.'), findsOneWidget);
      await r.schreibe('Eingezogen am', '01.12.2026');
      await r.tippe(find.text('Speichern'));
      expect(find.text('Spätestens der 30.11.2026, der letzte Tag'), findsOneWidget);
      await beendeWohnungsrahmen(tester);
    });

    _test('inzwischen beendet: Der Haken an „hauptsächlich“ hält das Speichern nicht auf',
        (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: (db) async {
        await setzeErste(db, const ObjekteCompanion(hauptwohnung: Value(true)));
        await ferienhaus(db);
      });
      await r.bearbeite('Wohnung');
      expect(_an(tester, 'Hier wohnen wir hauptsächlich'), isTrue);
      await tester.runAsync(() => r.repo.beenden(1, am: wohnungstag));
      await r.schreibe('Name', 'Altbau');
      await r.tippe(find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      final w = await r.gespeichert(1);
      expect((w.name, w.beendetAm, w.hauptsaechlich), ('Altbau', wohnungstag, false));
      await beendeWohnungsrahmen(tester);
    });

    _test('ein winziger Anteil, den das Feld als 0 zeigt, bleibt beim Umbenennen',
        (tester) async {
      final r = await starteWohnungsrahmen(
        tester,
        vorbereiten: (db) => ferienhaus(db, quote: 1e-9),
      );
      await r.bearbeite('Ferienhaus');
      expect((r.inhalt('Unser Teil'), r.inhalt('von insgesamt')), ('0', '100'));
      await r.schreibe('Name', 'Am See');
      await r.tippe(find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      final w = await r.gespeichert(2);
      expect((w.name, w.quote), ('Am See', 1e-9));
      // Neu eingetippt ist die 0 ein Fehler.
      await r.bearbeite('Am See');
      await r.schreibe('von insgesamt', '50');
      await r.tippe(find.text('Speichern'));
      expect(find.text('Der Wert muss größer als 0 sein'), findsOneWidget);
      await beendeWohnungsrahmen(tester);
    });

    _test('„hauptsächlich“ zieht von der bisherigen um', (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: (db) async {
        await setzeErste(db, const ObjekteCompanion(hauptwohnung: Value(true)));
        await ferienhaus(db);
      });
      await r.bearbeite('Ferienhaus');
      await r.tippe(find.text('Hier wohnen wir hauptsächlich'));
      await r.tippe(find.text('Speichern'));
      expect(
        [for (final w in await r.alle()) (w.name, w.hauptsaechlich)],
        [('Wohnung', false), ('Ferienhaus', true)],
      );
      await beendeWohnungsrahmen(tester);
    });

    for (final (fall, betrag, selbst, da) in [
      ('mit offenen Beträgen', 100.0, true, true),
      ('ohne Beträge', 0.0, true, false),
      ('wenn dort ohnehin niemand wohnt', 100.0, false, false),
    ]) {
      _test('§ 35a, $fall', (tester) async {
        final r = await starteWohnungsrahmen(tester, vorbereiten: (db) async {
          final id = await ferienhaus(db, selbst: selbst);
          await trageAbrechnungEin(db, 1,
              wohnung: id, jahr: 2025, art: 'hausgeld', quote: 0.5, handwerker: betrag);
        });
        await r.bearbeite('Ferienhaus');
        expect(find.text(_offene35a), findsNothing);
        if (selbst) await r.tippe(find.text('Hier wohnen wir selbst'));
        expect(find.text(_offene35a), da ? findsOneWidget : findsNothing);
        await beendeWohnungsrahmen(tester);
      });
    }
  });

  group('Auch für die Abrechnung', () {
    const titel = 'Auch für die Abrechnung übernehmen?';

    /// Hausgeld 2025 über 870,00 €, ohne Anteil; mit [ersetzt] gibt es dazu eine
    /// berichtigte Abrechnung.
    Future<Wohnungsrahmen> starte(WidgetTester tester, {bool ersetzt = false}) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: (db) async {
        final id = await ferienhaus(db, quote: null);
        await trageAbrechnungEin(db, 1,
            wohnung: id, jahr: 2025, art: 'hausgeld', handwerker: 870);
        if (ersetzt) {
          await trageAbrechnungEin(db, 2,
              wohnung: id, jahr: 2025, art: 'hausgeld', handwerker: 870, berichtigt: 1);
        }
        // Das Jahr davor fragt niemand mehr.
        await trageAbrechnungEin(db, 3, wohnung: id, jahr: 2024, art: 'hausgeld');
      });
      r.container.listen(nebenkostenuebersichtProvider, (_, _) {});
      await r.warte();
      return r;
    }

    double? ergebnis(Wohnungsrahmen r, int id) => r.container
        .read(nebenkostenabrechnungProvider(id))
        .requireValue!
        .ergebnis
        .ergebnisHaushalt;

    _test('„Beides“ halbiert 870,00 €, „Nur die Wohnung“ ist vorgewählt', (tester) async {
      final r = await starte(tester);
      expect(ergebnis(r, 1), -870);
      await r.bearbeite('Ferienhaus');
      await r.tippe(find.text('Zur Hälfte'));
      await r.tippe(find.text('Speichern'));
      expect(find.text(titel), findsOneWidget);
      expect(
        find.text('Soll auch die jüngste Abrechnung (2025) das übernehmen? Ihr Ergebnis kann '
            'sich ändern.'),
        findsOneWidget,
      );
      expect(_punkt<bool>(tester), 'Nur die Wohnung');
      _pruefeWorte(tester);

      // Abbrechen führt zurück und schreibt nichts.
      await r.tippe(find.text('Abbrechen').last);
      expect(find.text(titel), findsNothing);
      expect(find.text('Wohnung bearbeiten'), findsOneWidget);
      expect((await r.gespeichert(2)).quote, isNull);

      await r.tippe(find.text('Speichern'));
      await r.tippe(find.text('Beides'));
      await r.tippe(find.text('Speichern').last);
      expect(find.byType(AlertDialog), findsNothing);
      expect((await r.gespeichert(2)).quote, 0.5);
      expect(ergebnis(r, 1), -435);
      expect((await r.eckdaten(3)).quote, isNull);
      await beendeWohnungsrahmen(tester);
    });

    _test('„Nur die Wohnung“ lässt die Abrechnung, wie sie ist', (tester) async {
      final r = await starte(tester);
      await r.bearbeite('Ferienhaus');
      await r.tippe(find.text('Zur Hälfte'));
      await r.tippe(find.text('Speichern'));
      await r.tippe(find.text('Speichern').last);
      expect((await r.gespeichert(2)).quote, 0.5);
      expect(ergebnis(r, 1), -870);
      await beendeWohnungsrahmen(tester);
    });

    _test('ein neuer Name fragt nicht; die ersetzte Abrechnung zählt nicht', (tester) async {
      final r = await starte(tester, ersetzt: true);
      await r.bearbeite('Ferienhaus');
      await r.schreibe('Name', 'Am See');
      await r.tippe(find.text('Speichern'));
      expect(find.text(titel), findsNothing);
      expect((await r.gespeichert(2)).name, 'Am See');

      await r.bearbeite('Am See');
      await r.tippe(find.text('Zur Hälfte'));
      await r.tippe(find.text('Speichern'));
      expect(find.textContaining('die jüngste Abrechnung (2025)'), findsOneWidget);
      await r.tippe(find.text('Beides'));
      await r.tippe(find.text('Speichern').last);
      expect((await r.eckdaten(1)).quote, isNull);
      expect((await r.eckdaten(2)).quote, 0.5);
      await beendeWohnungsrahmen(tester);
    });

    _test('Kostenarten ohne Eckdaten fragen nicht', (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: (db) async {
        await gemietete(db);
        await db.into(db.nebenkostenpositionen).insert(NebenkostenpositionenCompanion.insert(
              kostenart: 'Müll', schluessel: 'Wohnfläche', kostenHaus: const Value(100), //
            ));
      });
      await r.bearbeite('Wohnung');
      await r.schreibe('Wohnfläche', '80');
      await r.tippe(find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect((await r.gespeichert(1)).wohnflaeche, 80);
      await beendeWohnungsrahmen(tester);
    });

    _test('mehrere mit demselben Ende: „Alle“, gesperrt mit dem Grund', (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: (db) async {
        final id = await gemietete(db);
        await trageAbrechnungEin(db, 1, wohnung: id, jahr: 2025, art: 'betriebskosten');
        await trageAbrechnungEin(db, 2, wohnung: id, jahr: 2025, art: 'heizkosten');
        await (db.update(db.nebenkosteneckdaten)).write(
          const NebenkosteneckdatenCompanion(personen: Value(2), personenHaus: Value(3)),
        );
      });
      await r.bearbeite('Wohnung');
      await r.schreibe('Personen im Haushalt', '4');
      await r.tippe(find.text('Speichern'));
      expect(
        find.text('Sollen auch die jüngsten Abrechnungen (Betriebskosten 2025, Heizkosten 2025) '
            'das übernehmen? Ihre Ergebnisse können sich ändern.'),
        findsOneWidget,
      );
      expect(
        find.text('In „Betriebskosten 2025“ stehen 3 Personen im Haus. Ändere zuerst dort die '
            'Angaben.'),
        findsOneWidget,
      );
      await r.tippe(find.text('Alle'));
      expect(_punkt<bool>(tester), 'Nur die Wohnung');
      await r.tippe(find.text('Speichern').last);
      expect((await r.gespeichert(1)).personen, 4);
      expect((await r.eckdaten(1)).personen, 2);
      await beendeWohnungsrahmen(tester);
    });

    _test('ändert sich die Abrechnung bei offener Rückfrage, steht der Grund im Band',
        (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: (db) async {
        final id = await gemietete(db);
        await trageAbrechnungEin(db, 1, wohnung: id, jahr: 2025, art: 'betriebskosten');
        await db.update(db.nebenkosteneckdaten).write(
              const NebenkosteneckdatenCompanion(personen: Value(2), personenHaus: Value(8)),
            );
      });
      await r.bearbeite('Wohnung');
      await r.schreibe('Personen im Haushalt', '4');
      await r.tippe(find.text('Speichern'));
      await r.tippe(find.text('Beides'));
      await r.aus((db) => db
          .update(db.nebenkosteneckdaten)
          .write(const NebenkosteneckdatenCompanion(personenHaus: Value(3))));
      await r.tippe(find.text('Speichern').last);
      expect(find.text('Wohnung bearbeiten'), findsOneWidget);
      expect(
        _band(tester),
        'Das ließ sich nicht speichern. (In der Abrechnung stehen 3 Personen im Haus. Ändere '
        'zuerst dort die Angaben.)',
      );
      expect((await r.gespeichert(1)).personen, 2);
      expect((await r.eckdaten(1)).personen, 2);
      await beendeWohnungsrahmen(tester);
    });

    _test('lassen sich die Abrechnungen nicht lesen, wird nichts gespeichert', (tester) async {
      final r = await starteWohnungsrahmen(
        tester,
        vorbereiten: gemietete,
        ueberschreiben: [
          abrechnungszeilenProvider.overrideWith((ref) => Stream.error(Exception('gestört'))),
        ],
      );
      await r.bearbeite('Wohnung');
      await r.schreibe('Wohnfläche', '80');
      await r.tippe(find.text('Speichern'));
      expect(
        tester.widget<Hinweisband>(find.byType(Hinweisband)).text,
        'Die Abrechnungen ließen sich nicht lesen. Deshalb ist nichts gespeichert.',
      );
      expect((await r.gespeichert(1)).wohnflaeche, 78.5);
      await beendeWohnungsrahmen(tester);
    });

    _test('ein Haus, ohne Ende und mit festgehaltenen Beträgen', (tester) async {
      final r = await starteWohnungsrahmen(tester);
      await r.zeige((c, ref) => frageAuchAbrechnung(c, gattung: 'Haus', abrechnungen: [
            (
              id: 1, nutzung: Wohnform.eigenheim, wohnflaeche: 1, wohnflaecheHaus: 1, //
              personen: 1, personenHaus: 1, quote: null, meaEigen: null, meaGesamt: null,
              bis: null, bezeichnung: 'Hauskosten', festgehalten35a: true, offene35a: false,
            ),
          ]));
      expect(
        find.text('Soll auch die eingetragene Abrechnung das übernehmen? Ihr Ergebnis kann sich '
            'ändern.'),
        findsOneWidget,
      );
      expect(find.text('Nur das Haus'), findsOneWidget);
      expect(
        find.text('Schon festgehaltene § 35a-Beträge bleiben, wie sie sind.'),
        findsOneWidget,
      );
      await beendeWohnungsrahmen(tester);
    });
  });

  group('Beenden', () {
    const kern = 'Zähler, Abrechnungen und Fristen bleiben. Du kannst das Beenden '
        'zurücknehmen.';
    const zusatzZaehler = 'Mit abgeschlossene Zähler und Vorräte öffnest du dann einzeln wieder.';
    const zusatzHaupt = 'Die Angabe „hauptsächlich“ setzt du dann neu.';

    _test('eine einzige: Sie gilt als beendet, danach ist keine hauptsächlich', (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: gemietete);
      await r.beende('Wohnung');
      expect(find.text('Wohnung beenden'), findsOneWidget);
      expect(
        find.text('„Wohnung“ gilt danach als beendet. $kern $zusatzHaupt'),
        findsOneWidget,
      );
      expect(r.inhalt('Ausgezogen am'), '26.12.2026');
      expect(
        find.text('Danach ist keine Wohnung als hauptsächlich bewohnt eingetragen.'),
        findsOneWidget,
      );
      expect(find.byType(CheckboxListTile), findsNothing);
      _pruefeWorte(tester);
      await r.tippe(find.text('Beenden'));
      expect((await r.alle()).single.beendetAm, wohnungstag);
      await beendeWohnungsrahmen(tester);
    });

    _test('mit Zählern und Nachfolge: Was angehakt ist, wird abgeschlossen', (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: (db) async {
        final w = await gemietete(db);
        await setzeErste(db, const ObjekteCompanion(hauptwohnung: Value(true)));
        await ferienhaus(db);
        await weitere(db, 'Vermietet', selbst: false, position: 3);
        await weitere(db, 'Altbau', beendet: DateTime.utc(2020), position: 4);
        await zaehlerVon(db, w, 'Strom');
        await zaehlerVon(db, w, 'Gas');
        await zaehlerVon(db, w, 'Brennholz', vorrat: true);
        await zaehlerVon(db, 2, 'Strom am See');
      });
      r.container.read(wohnungsspeicherProvider.notifier).zeige(1);
      await r.beende('Wohnung');
      expect(
        find.text('„Wohnung“ steht danach nur noch unter „Verwalten\u00A0…“. $kern '
            '$zusatzZaehler $zusatzHaupt'),
        findsOneWidget,
      );
      expect(
        [for (final n in ['Strom', 'Gas', 'Brennholz']) _an(tester, n)],
        [true, true, true],
      );
      expect(find.text('Strom am See'), findsNothing);
      expect(
        [
          for (final p in tester.widgetList<RadioListTile<int>>(find.byType(RadioListTile<int>)))
            (p.title! as Text).data,
        ],
        ['Ferienhaus', 'Noch offen'],
      );
      expect(_punkt<int>(tester), 'Noch offen');
      expect(
        find.text('Letzten Stand und Schlussabrechnung trägst du beim Zähler unter '
            '„Abschließen\u00A0…“ ein. Nimm dafür hier den Haken weg.'),
        findsOneWidget,
      );
      await r.tippe(find.text('Gas'));
      await r.tippe(find.text('Ferienhaus'));
      // Inzwischen gelöscht: Das hält den Rest nicht auf.
      await r.aus((db) => (db.delete(db.zaehler)..where((z) => z.name.equals('Brennholz'))).go());
      await r.tippe(find.text('Beenden'));
      expect(find.byType(Dialog), findsNothing);
      expect(
        [for (final w in await r.alle()) if (w.hauptsaechlich) w.name],
        ['Ferienhaus'],
      );
      expect(
        {
          for (final z in await r.aus((db) => db.select(db.zaehler).get()))
            z.name: z.abgeschlossenAm != null,
        },
        {'Strom': true, 'Gas': false, 'Strom am See': false},
      );
      // Das Modul zeigt die beendete nicht weiter.
      expect(r.vorlaeufig, isNull);
      await beendeWohnungsrahmen(tester);
    });

    for (final loeschen in [false, true]) {
      _test(
          'verschwindet die gewählte Nachfolgerin, gelingt der zweite Versuch: '
          '${loeschen ? 'Löschen' : 'Beenden'}', (tester) async {
        final r = await starteWohnungsrahmen(tester, vorbereiten: (db) async {
          await setzeErste(db, const ObjekteCompanion(hauptwohnung: Value(true)));
          await ferienhaus(db);
          await weitere(db, 'Vermietet', selbst: false, position: 3);
        });
        await (loeschen ? r.loesche('Wohnung') : r.beende('Wohnung'));
        await r.tippe(find.text('Ferienhaus'));
        await tester.runAsync(() => r.repo.loeschen(2));
        final knopf = find.text(loeschen ? 'Löschen' : 'Beenden');
        await r.tippe(knopf);
        expect(
          _band(tester),
          'Das ließ sich nicht ${loeschen ? 'löschen' : 'speichern'}. (Dort könnt ihr nicht '
          'hauptsächlich wohnen: Die Wohnung ist beendet, gelöscht oder nicht selbst bewohnt.)',
        );
        expect(
          find.text('Danach ist keine Wohnung als hauptsächlich bewohnt eingetragen.'),
          findsOneWidget,
        );
        expect((await r.gespeichert(1)).istBeendet, isFalse);
        await r.tippe(knopf);
        expect(find.byType(RadioListTile<int>), findsNothing);
        expect(find.byType(Hinweisband), findsNothing);
        expect(
          [for (final w in await r.alle()) if (!w.istBeendet) (w.name, w.hauptsaechlich)],
          [('Vermietet', false)],
        );
        await beendeWohnungsrahmen(tester);
      });
    }

    _test('der letzte Tag liegt zwischen Einzug und heute', (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: (db) async {
        await gemietete(db);
        await weitere(db, 'Landhaus', wohnform: 'Eigenheim', einzug: DateTime.utc(2026, 9, 15));
      });
      await r.beende('Landhaus');
      expect(find.text('Haus beenden'), findsOneWidget);
      expect(find.textContaining('hauptsächlich'), findsNothing);
      for (final (tag, text) in [
        ('', 'Bitte ein Datum angeben'),
        ('27.12.2026', 'Spätestens heute'),
        ('14.09.2026', 'Frühestens der 15.09.2026, der Tag des Einzugs'),
      ]) {
        await r.schreibe('Letzter Tag', tag);
        await r.tippe(find.text('Beenden'));
        expect(find.text(text), findsOneWidget, reason: tag);
      }
      await r.schreibe('Letzter Tag', '15.09.2026');
      await r.tippe(find.text('Beenden'));
      expect((await r.gespeichert(2)).beendetAm, DateTime.utc(2026, 9, 15));
      await beendeWohnungsrahmen(tester);
    });

    _test('ein Zähler, der nicht geht, wird genannt, und nichts ist geschrieben',
        (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: (db) async {
        final w = await gemietete(db);
        final strom = await zaehlerVon(db, w, 'Strom');
        await zaehlerVon(db, w, 'Gas');
        await db.into(db.zaehlerstaende).insert(ZaehlerstaendeCompanion.insert(
              zaehlerId: strom, datum: DateTime.utc(2026, 12, 20), stand: 5, //
            ));
      });
      await r.beende('Wohnung');
      await r.schreibe('Ausgezogen am', '01.12.2026');
      await r.tippe(find.text('Beenden'));
      expect(
        tester.widget<Hinweisband>(find.byType(Hinweisband)).text,
        startsWith('Das ließ sich nicht speichern. (Strom: '),
      );
      expect((await r.alle()).single.istBeendet, isFalse);
      expect(
        [for (final z in await r.aus((db) => db.select(db.zaehler).get())) z.abgeschlossenAm],
        [null, null],
      );
      // Ohne den Haken geht es.
      await r.tippe(find.text('Strom'));
      await r.tippe(find.text('Beenden'));
      expect((await r.alle()).single.istBeendet, isTrue);
      await beendeWohnungsrahmen(tester);
    });

    _test('vor dem Einzug geschieht nichts, bei einer beendeten kommt die Meldung',
        (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: (db) async {
        await gemietete(db, einzug: DateTime.utc(2027, 1, 15));
        await weitere(db, 'Altbau', beendet: DateTime.utc(2026, 11, 30));
      });
      await r.beende('Wohnung');
      expect(find.byType(Dialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      await r.beende('Altbau');
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Die Wohnung ist schon beendet.'), findsOneWidget);
      await beendeWohnungsrahmen(tester);
    });
  });

  group('Löschen', () {
    _test('ohne Einträge: mit Nachfolge, ein Fehler hält den Dialog offen', (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: (db) async {
        await setzeErste(db, const ObjekteCompanion(hauptwohnung: Value(true)));
        await ferienhaus(db);
      });
      await r.loesche('Wohnung');
      expect(find.text('Wohnung löschen?'), findsOneWidget);
      expect(
        find.text('„Wohnung“ wird gelöscht. Es ist nichts daran eingetragen.'),
        findsOneWidget,
      );
      expect(_punkt<int>(tester), 'Noch offen');
      _pruefeWorte(tester);
      await r.tippe(find.text('Ferienhaus'));
      await stoere(r, bei: 'DELETE');
      await r.tippe(find.text('Löschen'));
      expect(
        tester.widget<Hinweisband>(find.byType(Hinweisband)).text,
        startsWith('Das ließ sich nicht löschen. ('),
      );
      await stoereNichtMehr(r);
      await r.tippe(find.text('Löschen'));
      expect(find.byType(AlertDialog), findsNothing);
      expect([for (final w in await r.alle()) (w.name, w.hauptsaechlich)], [('Ferienhaus', true)]);
      await beendeWohnungsrahmen(tester);
    });

    _test('kommt inzwischen ein Zähler dazu, führt der Dialog zum Beenden', (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: ferienhaus);
      await r.loesche('Ferienhaus');
      await r.aus((db) async {
        await zaehlerVon(db, 2, 'Strom');
        await zaehlerVon(db, 2, 'Gas');
        await zaehlerVon(db, 2, 'Holz', vorrat: true);
      });
      await r.tippe(find.text('Löschen'));
      expect(find.text('„Ferienhaus“ lässt sich nicht löschen'), findsOneWidget);
      expect(find.text('Daran hängen noch: 2\u00A0Zähler, 1\u00A0Vorrat.'), findsOneWidget);
      expect(find.text('Du kannst sie stattdessen beenden.'), findsOneWidget);
      _pruefeWorte(tester);
      await r.tippe(find.text('Beenden …'));
      expect(find.text('Wohnung beenden'), findsOneWidget);
      expect(find.byType(CheckboxListTile), findsNWidgets(3));
      await beendeWohnungsrahmen(tester);
    });

    _test('inzwischen gelöscht: Auch bei nur noch einer anderen sagt der Dialog genau das',
        (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: ferienhaus);
      await r.loesche('Ferienhaus');
      await tester.runAsync(() => r.repo.loeschen(2));
      await r.tippe(find.text('Löschen'));
      expect(_band(tester), 'Das ließ sich nicht löschen. (Diese Wohnung gibt es nicht mehr.)');
      expect(find.text('Die einzige Wohnung lässt sich nicht löschen.'), findsNothing);
      expect(find.text('Beenden …'), findsNothing);
      await beendeWohnungsrahmen(tester);
    });

    _test('die einzige', (tester) async {
      final r = await starteWohnungsrahmen(tester);
      await r.loesche('Wohnung');
      expect(find.text('Die einzige Wohnung lässt sich nicht löschen.'), findsOneWidget);
      await beendeWohnungsrahmen(tester);
    });

    _test('eine beendete und eine vor dem Einzug', (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: (db) async {
        await zaehlerVon(db, await weitere(db, 'Altbau', beendet: DateTime.utc(2020)), 'A');
        await zaehlerVon(db, await weitere(db, 'Neubau', einzug: DateTime.utc(2027)), 'B');
      });
      await r.loesche('Altbau');
      expect(find.text('Daran hängen noch: 1\u00A0Zähler.'), findsOneWidget);
      expect(find.text('Beenden …'), findsNothing);
      await r.tippe(find.text('Schließen'));
      await r.loesche('Neubau');
      expect(
        find.text('Der Einzug liegt noch in der Zukunft. Ändere ihn zuerst.'),
        findsOneWidget,
      );
      expect(
        tester.widget<TextButton>(find.widgetWithText(TextButton, 'Beenden …')).onPressed,
        isNull,
      );
      await beendeWohnungsrahmen(tester);
    });
  });

  group('Verwalten', () {
    Future<void> drei(AppDatenbank db) async {
      final w = await gemietete(db);
      await zaehlerVon(db, w, 'Strom');
      await ferienhaus(db);
      await weitere(db, 'Altbau',
          einzug: DateTime.utc(2010), beendet: DateTime.utc(2026, 11, 30), position: 3);
    }

    _test('nennt Angaben und Einträge; beendete erst auf Wunsch', (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: drei);
      await r.verwalte();
      expect(find.text('Wohnungen und Häuser'), findsOneWidget);
      expect(
        find.text('Gemietet · 78,5 m² · 2 Personen · hauptsächlich bewohnt'),
        findsOneWidget,
      );
      expect(find.text('Eigentumswohnung · ½ · 64 m² · 2 Personen'), findsOneWidget);
      expect(find.text('1 Zähler'), findsOneWidget);
      expect(find.text('nichts eingetragen'), findsOneWidget);
      expect(find.text('Altbau'), findsNothing);
      await r.tippe(find.text('1 beendete zeigen'));
      expect(find.text('Gemietet · beendet am 30.11.2026'), findsOneWidget);
      _pruefeWorte(tester);
      await _menue(r, 'Altbau');
      expect(
        [
          for (final e in tester.widgetList<MenuItemButton>(find.byType(MenuItemButton)))
            ((e.child! as Text).data, e.onPressed != null),
        ],
        [
          ('Bearbeiten …', true), ('Anzeigen', true), ('Nach oben', false), //
          ('Nach unten', false), ('Wieder öffnen', true), ('Löschen …', true),
        ],
      );
      await r.tippe(_eintrag('Anzeigen'));
      expect(find.byType(Dialog), findsNothing);
      expect(r.vorlaeufig, '3');
      await r.verwalte();
      await r.tippe(find.text('1 beendete zeigen'));
      await _menue(r, 'Altbau');
      await r.tippe(_eintrag('Wieder öffnen'));
      expect(find.text('Beendete ausblenden'), findsNothing);
      expect((await r.gespeichert(3)).istBeendet, isFalse);
      await beendeWohnungsrahmen(tester);
    });

    _test('verschieben, hauptsächlich setzen, ein Fehler steht im Dialog', (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: drei);
      await r.verwalte();
      await stoere(r);
      await _menue(r, 'Ferienhaus');
      await r.tippe(_eintrag('Nach oben'));
      expect(
        tester.widget<Hinweisband>(find.byType(Hinweisband)).text,
        startsWith('Das ließ sich nicht speichern. ('),
      );
      await stoereNichtMehr(r);
      await _menue(r, 'Ferienhaus');
      await r.tippe(_eintrag('Nach oben'));
      expect(find.byType(Hinweisband), findsNothing);
      expect(
        tester.getTopLeft(find.text('Ferienhaus')).dy,
        lessThan(tester.getTopLeft(find.text('Wohnung').last).dy),
      );
      await _menue(r, 'Ferienhaus');
      expect(tester.widget<MenuItemButton>(_eintrag('Nach oben')).onPressed, isNull);
      await r.tippe(_eintrag('Hier wohnen wir hauptsächlich'));
      expect((await r.gespeichert(2)).hauptsaechlich, isTrue);
      await _menue(r, 'Ferienhaus');
      expect(
        tester.widget<MenuItemButton>(_eintrag('Hier wohnen wir hauptsächlich')).onPressed,
        isNull,
      );
      await beendeWohnungsrahmen(tester);
    });

    _test('geht ein Dialog nicht auf, steht der Grund in der Liste', (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: drei);
      await tester.runAsync(
        () => r.db.customStatement('ALTER TABLE nebenkosteneckdaten RENAME TO weg'),
      );
      await r.verwalte();
      await _menue(r, 'Ferienhaus');
      await r.tippe(_eintrag('Löschen …'));
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(
        _band(tester),
        startsWith('Was daran eingetragen ist, ließ sich nicht lesen. ('),
      );
      await tester.runAsync(
        () => r.db.customStatement('ALTER TABLE weg RENAME TO nebenkosteneckdaten'),
      );

      await tester.runAsync(
        () => r.db.customStatement('ALTER TABLE zaehler RENAME TO weg'),
      );
      await _menue(r, 'Ferienhaus');
      await r.tippe(_eintrag('Beenden …'));
      expect(find.text('Wohnung beenden'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(_band(tester), startsWith('Die Zähler ließen sich nicht lesen. ('));
      await tester.runAsync(
        () => r.db.customStatement('ALTER TABLE weg RENAME TO zaehler'),
      );

      // Der nächste Dialog nimmt das Band weg. Gelöscht wird an der Liste vorbei.
      await r.tippe(find.text('Ferienhaus'));
      expect(find.text('Wohnung bearbeiten'), findsOneWidget);
      await r.tippe(find.text('Abbrechen'));
      expect(find.byType(Hinweisband), findsNothing);
      await tester.runAsync(
        () => r.db.customStatement('DELETE FROM objekte WHERE id = 2'),
      );
      await r.tippe(find.text('Ferienhaus'));
      expect(find.text('Wohnung bearbeiten'), findsNothing);
      expect(_band(tester), 'Diese Wohnung gibt es nicht mehr.');
      expect(find.byType(SnackBar), findsNothing);
      await beendeWohnungsrahmen(tester);
    });

    _test('ohne Zahlen steht „–“ da', (tester) async {
      final r = await starteWohnungsrahmen(
        tester,
        vorbereiten: drei,
        ueberschreiben: [
          wohnungsverweiseProvider.overrideWith((ref) => Stream.error(Exception('gestört'))),
        ],
      );
      await r.verwalte();
      expect(find.text('–'), findsNWidgets(2));
      expect(find.text('nichts eingetragen'), findsNothing);
      await beendeWohnungsrahmen(tester);
    });

    _test('mehrere beendete stehen in der Mehrzahl; läuft keine, stehen sie sofort da',
        (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: (db) async {
        await drei(db);
        await weitere(db, 'Neubau', beendet: DateTime.utc(2026, 12), position: 4);
      });
      await r.verwalte();
      expect(find.text('2 beendete zeigen'), findsOneWidget);
      expect(find.text('Neubau'), findsNothing);
      await r.tippe(find.text('Schließen'));
      await r.aus((db) => db
          .update(db.objekte)
          .write(ObjekteCompanion(beendetAm: Value(DateTime.utc(2026, 12, 1)))));
      await r.verwalte();
      for (final name in ['Wohnung', 'Ferienhaus', 'Altbau', 'Neubau']) {
        expect(find.text(name), findsWidgets, reason: name);
      }
      expect(find.byType(Wohnungsmenue), findsNWidgets(4));
      expect(find.textContaining('beendete zeigen'), findsNothing);
      expect(find.text('Beendete ausblenden'), findsNothing);
      await beendeWohnungsrahmen(tester);
    });

    _test('Escape schließt ohne zu speichern, der Fokus kehrt zum Menüknopf zurück',
        (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: drei);
      await r.verwalte();
      await _menue(r, 'Ferienhaus');
      await r.tippe(_eintrag('Bearbeiten …'));
      await r.schreibe('Name', 'Am See');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await r.warte();
      expect(find.text('Wohnung bearbeiten'), findsNothing);
      expect(find.text('Wohnungen und Häuser'), findsOneWidget);
      expect((await r.gespeichert(2)).name, 'Ferienhaus');
      expect(
        _fokusIn(
          tester,
          find.byWidgetPredicate((w) => w is Wohnungsmenue && w.name == 'Ferienhaus'),
        ),
        isTrue,
      );
      await beendeWohnungsrahmen(tester);
    });

    _test('eine gehaltene Eingabetaste legt nur eine an und öffnet nichts neu',
        (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: gemietete);
      await r.verwalte();
      final knopf = find.text('Weitere Wohnung oder Haus');
      Focus.of(tester.element(knopf)).requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await r.warte();
      expect(find.text('Wohnung oder Haus anlegen'), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await r.warte();
      expect(Focus.of(tester.element(knopf)).hasPrimaryFocus, isTrue);
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await r.warte();
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      expect(find.text('Wohnung oder Haus anlegen'), findsNothing);
      expect((await r.alle()).map((w) => w.name), ['Wohnung', 'Wohnung 2']);
      await beendeWohnungsrahmen(tester);
    });

    _test('graue Einträge nennen den Grund', (tester) async {
      final r = await starteWohnungsrahmen(
        tester,
        vorbereiten: (db) => gemietete(db, einzug: DateTime.utc(2027, 1, 15)),
      );
      await r.verwalte();
      await _menue(r, 'Wohnung');
      for (final (eintrag, grund) in [
        ('Beenden …', 'Der Einzug liegt noch in der Zukunft. Ändere ihn zuerst.'),
        ('Löschen …', 'Die einzige Wohnung lässt sich nicht löschen.'),
      ]) {
        expect(tester.widget<MenuItemButton>(_eintrag(eintrag)).onPressed, isNull);
        expect(
          find.ancestor(of: _eintrag(eintrag), matching: tooltipMit(grund)),
          findsOneWidget,
        );
      }
      await beendeWohnungsrahmen(tester);
    });

    _test('eine neue steht in der Liste und ist danach gewählt', (tester) async {
      final r = await starteWohnungsrahmen(tester, vorbereiten: gemietete);
      await r.verwalte();
      await r.tippe(find.text('Weitere Wohnung oder Haus'));
      await r.schreibe('Name', 'Ferienhaus');
      await r.tippe(find.text('Speichern'));
      expect(find.text('Wohnungen und Häuser'), findsOneWidget);
      expect(find.text('Ferienhaus'), findsOneWidget);
      expect(r.vorlaeufig, '2');
      // Ein Klick auf die Zeile öffnet sie.
      await r.tippe(find.text('Ferienhaus'));
      expect(find.text('Wohnung bearbeiten'), findsOneWidget);
      await beendeWohnungsrahmen(tester);
    });

    _test('ein Lesefehler sperrt nur das Anlegen', (tester) async {
      final r = await starteWohnungsrahmen(
        tester,
        ueberschreiben: [
          wohnungenProvider.overrideWith((ref) => Stream.error(Exception('Datei ist gesperrt'))),
        ],
      );
      await r.verwalte();
      expect(
        find.text('Die Wohnungen ließen sich nicht lesen. (Exception: Datei ist gesperrt)'),
        findsOneWidget,
      );
      final knopf = find.ancestor(
        of: find.text('Weitere Wohnung oder Haus'),
        matching: find.bySubtype<TextButton>(),
      );
      expect(tester.widget<TextButton>(knopf).onPressed, isNull);
      await r.tippe(find.text('Schließen'));
      await beendeWohnungsrahmen(tester);
    });
  });

  group('In 1100 × 700', () {
    for (final schrift in [1.0, 1.25]) {
      Future<Wohnungsrahmen> starte(WidgetTester tester) => starteWohnungsrahmen(
            tester,
            fenster: const Size(1100, 700),
            schrift: schrift,
            vorbereiten: (db) async {
              await gemietete(db);
              await weitere(db, _lang,
                  wohnform: 'Eigentumswohnung', quote: 1 / 3, flaeche: 64, meaEigen: 87, //
                  meaGesamt: 1000);
              for (var i = 3; i <= 8; i++) {
                await weitere(db, 'Wohnung Nummer $i mit langem Namen', position: i);
              }
              for (var i = 0; i < 12; i++) {
                await zaehlerVon(db, 2, '$_lang, Zähler $i');
              }
            },
          );

      _test('bei Schrift $schrift läuft in keinem Dialog etwas über', (tester) async {
        final r = await starte(tester);
        await r.verwalte();
        expect(find.byType(Wohnungsmenue), findsNWidgets(8));
        expect(tester.takeException(), isNull);
        await r.tippe(find.text('Schließen'));
        await r.bearbeite(_lang);
        await r.tippe(find.text('Hier wohnen wir selbst'));
        for (final feld in ['Wohnfläche', 'Unser Teil', 'Eigene Anteile']) {
          await r.schreibe(feld, '-1');
        }
        await r.tippe(find.text('Speichern'));
        expect(tester.takeException(), isNull);
        await r.tippe(find.text('Abbrechen'));
        await r.beende(_lang);
        expect(tester.takeException(), isNull);
        await r.tippe(find.text('Abbrechen'));
        await r.loesche(_lang);
        expect(tester.takeException(), isNull);
        await beendeWohnungsrahmen(tester);
      });
    }

    _test('der Fehler nach dem Speichern steht im Bild', (tester) async {
      final r = await starteWohnungsrahmen(
        tester,
        fenster: const Size(1100, 700),
        vorbereiten: ferienhaus,
      );
      await r.bearbeite('Ferienhaus');
      await stoere(r);
      await r.tippe(find.text('Speichern'));
      final band = tester.getRect(find.byType(Hinweisband));
      expect(band.top, greaterThanOrEqualTo(0));
      expect(band.bottom, lessThanOrEqualTo(700));
      await beendeWohnungsrahmen(tester);
    });
  });
}
