// Der Dialog zu einer Bewilligung: eintragen, bearbeiten, Folgebescheid, die
// Prüfungen an den Feldern, die Rückfragen und gescheitertes Schreiben.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/data/bewilligungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/posten_repository.dart';
import 'package:finanzplanung/domain/zuschuesse/bewilligung.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/posten/posten_anbieter.dart';
import 'package:finanzplanung/ui/zuschuesse/bewilligung_dialog.dart';
import 'package:finanzplanung/ui/zuschuesse/bewilligungen_anbieter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'bewilligungsrahmen.dart';

const _wohngeld = 'Wohngeld / Lastenzuschuss';
const _trotzdem = 'Bewilligung trotzdem speichern?';
const _zuLang = 'Der Zeitraum ist länger als 24 Monate. Prüfe die Tage im Bescheid.';
const _hakensatz = 'Änderst du „Bewilligt bis“, steht der Termin dazu wieder offen, auch wenn du '
    'ihn schon abgehakt hast.';
const _abgelehnt = 'Wurde der Antrag abgelehnt, lass den Zeitraum leer und trag „Bescheid vom“ und '
    'eine Notiz ein.';
const _satzWohngeld =
    'Die Behörde kann kürzer oder länger als zwölf Monate bewilligen. $_abgelehnt';
const _satzSonst = 'Übernimm beide Tage aus deinem Bescheid. $_abgelehnt';
const _verweisTot = 'Die bisher verknüpfte Einnahme gibt es nicht mehr. Mit „Speichern“ '
    'entfällt der Verweis.';

String _ueberschneidung(String art, String von, String bis) =>
    'Für „$art“ ist vom $von bis $bis schon ein Bescheid eingetragen. Gelten beide zugleich, '
    'etwa für zwei Personen, zählt die App die Beträge zusammen. Ersetzt der neue Bescheid den '
    'alten, lass den alten am Tag davor enden.';

void main() {
  late Kartenrahmen r;
  late Testrepository repo;

  Future<void> starte(
    WidgetTester tester, {
    Future<void> Function(Kartenrahmen r)? daten,
    DateTime? stichtag,
    Size fenster = const Size(1440, 1200),
    List<Override> ueberschreiben = const [],
  }) async {
    r = Kartenrahmen(tester);
    await r.starte(
      stichtag: stichtag,
      fenster: fenster,
      kartenbreite: 788,
      vorbereiten: (r) async {
        repo = Testrepository(r.db);
        await daten?.call(r);
      },
      ueberschreiben: [
        bewilligungenRepositoryProvider.overrideWith((_) => repo),
        ...ueberschreiben,
      ],
    );
  }

  Finder imDialog(Finder f) => find.descendant(of: find.byType(BewilligungDialog), matching: f);
  Finder feld(String name) => imDialog(find.widgetWithText(TextFormField, name));

  /// Gibt [text] ein, ohne vorher zu tippen.
  Future<void> fuelle(WidgetTester tester, String name, String text) async {
    await tester.enterText(feld(name), text);
    await tester.pump();
  }

  Future<void> fuelleAlle(WidgetTester tester, Map<String, String> werte) async {
    for (final MapEntry(key: name, value: text) in werte.entries) {
      await fuelle(tester, name, text);
    }
  }

  String inhalt(WidgetTester tester, String name) => tester
      .widget<EditableText>(find.descendant(of: feld(name), matching: find.byType(EditableText)))
      .controller
      .text;

  /// Der Fehler unter dem Feld [name].
  String? feldfehler(WidgetTester tester, String name) => tester
      .widgetList<InputDecorator>(imDialog(find.byType(InputDecorator)))
      .firstWhere((d) => d.decoration.labelText == name)
      .decoration
      .errorText;

  Future<void> waehleLeistung(String text) async {
    await r.tippe(imDialog(find.byType(DropdownButtonFormField<Bewilligungsart>)));
    await r.tippe(find.text(text).last);
  }

  final einnahmefeld = imDialog(find.byType(DropdownButtonFormField<int?>));

  Future<void> waehleEinnahme(String text) async {
    await r.tippe(einnahmefeld);
    await r.tippe(find.text(mitBetrag(text)).last);
  }

  String? gewaehlteEinnahme(WidgetTester tester) {
    final knopf = tester.widget<DropdownButton<int?>>(
      find.descendant(of: einnahmefeld, matching: find.byType(DropdownButton<int?>)),
    );
    final eintrag = knopf.items!.singleWhere((e) => e.value == knopf.value).child;
    return (eintrag is Tooltip ? eintrag.message : (eintrag as Text).data)
        ?.replaceAll('\u00A0', ' ');
  }

  /// Unter dem Zeitraum steht [satz] und nicht der andere.
  void zeitraumsatz(String satz) => expect(
        [
          for (final e in imDialog(find.textContaining(_abgelehnt)).evaluate())
            (e.widget as Text).data,
        ],
        [satz],
      );

  void offen() => expect(find.byType(BewilligungDialog), findsOneWidget);
  void zu() => expect(find.byType(BewilligungDialog), findsNothing);

  /// Titel, Absätze und Knöpfe der Rückfrage.
  List<String> rueckfragetexte(WidgetTester tester) => [
        for (final t in tester.widgetList<Text>(
          find.descendant(of: find.byType(AlertDialog), matching: find.byType(Text)),
        ))
          t.data!,
      ];

  group('Eintragen', () {
    testWidgets('leer: Texte, Fokus im ersten Feld, alles wird gespeichert', (tester) async {
      late int e;
      await starte(tester, daten: (r) async => e = await r.einnahme(ende: tag(2027, 12, 31)));
      await r.tippeText(eintragen);
      for (final satz in [
        'Bewilligung eintragen',
        'Übernimm die Angaben aus deinem Bescheid. Ist nur der Antrag gestellt, reichen Leistung '
            'und Antragsdatum; kommt der Bescheid, trag ihn mit „Bearbeiten …“ in denselben '
            'Eintrag ein.',
        'Leistung',
        'Bitte wählen',
        'leer = noch kein Bescheid',
        'erster Tag laut Bescheid',
        'letzter Tag laut Bescheid',
        _satzSonst,
        'Ändert ein neuer Bescheid den Betrag mitten im Zeitraum, lass den alten Eintrag am Tag '
            'davor enden und trag den neuen Bescheid als eigenen Eintrag ein.',
        'Einnahme im Jahresplan',
        'Die App verknüpft nur. Betrag und Zeitraum der Einnahme änderst du unter „Einnahmen & '
            'Ausgaben“ selbst.',
        'z. B. für wen der Bescheid gilt oder „abgelehnt“',
      ]) {
        expect(imDialog(find.text(satz)), findsOneWidget, reason: satz);
      }
      // Beim Antrag und beim Betrag.
      expect(imDialog(find.text('leer = nicht eingetragen')), findsNWidgets(2));
      expect(imDialog(find.text('Löschen')), findsNothing);
      expect(find.text(_hakensatz), findsNothing);
      // Es gibt eine passende Einnahme, vorbelegt ist sie nicht.
      expect(gewaehlteEinnahme(tester), 'Keine Einnahme');
      expect(
        FocusManager.instance.primaryFocus!.context!
            .findAncestorWidgetOfExactType<DropdownButtonFormField<Bewilligungsart>>(),
        isNotNull,
      );

      await waehleLeistung(_wohngeld);
      await fuelleAlle(tester, {
        'Beantragt am': '05.11.2026',
        'Bescheid vom': '15.03.2027',
        'Bewilligt von': '01.01.2027',
        'Bewilligt bis': '31.12.2027',
        'Betrag im Monat': '180,50',
        'Notiz': ' Zimmer 12 ',
      });
      await waehleEinnahme('Wohngeld · 180,00 € monatlich · bis 31.12.2027');
      await r.tippeText('Speichern');
      zu();
      expect(find.byType(SnackBar), findsNothing);
      final b = (await r.gespeichert()).single;
      expect(b.art, Bewilligungsart.wohngeld);
      expect(b.beantragtAm, tag(2026, 11, 5));
      // Der Stichtag selbst ist erlaubt.
      expect(b.bescheidVom, tag(2027, 3, 15));
      expect(b.zeitraum, (von: tag(2027, 1, 1), bis: tag(2027, 12, 31)));
      expect(b.betragMonat, 180.5);
      expect(b.einnahmeId, e);
      expect(b.notiz, 'Zimmer 12');
      expect(find.text(_wohngeld), findsOneWidget);
      await r.beende();
    });

    testWidgets('Felder und Sätze stehen in fester Reihenfolge, die Tabulatortaste folgt ihr',
        (tester) async {
      await starte(tester);
      await r.tippeText(eintragen);
      expect([
        for (final t in tester.widgetList<Text>(imDialog(find.byType(Text))))
          if (t.data case final text? when text != 'TT.MM.JJJJ') text,
      ], [
        'Bewilligung eintragen',
        'Übernimm die Angaben aus deinem Bescheid. Ist nur der Antrag gestellt, reichen Leistung '
            'und Antragsdatum; kommt der Bescheid, trag ihn mit „Bearbeiten …“ in denselben '
            'Eintrag ein.',
        'Bitte wählen',
        'Leistung',
        'Beantragt am',
        'leer = nicht eingetragen',
        'Bescheid vom',
        'leer = noch kein Bescheid',
        'Bewilligt von',
        'erster Tag laut Bescheid',
        'Bewilligt bis',
        'letzter Tag laut Bescheid',
        _satzSonst,
        'Ändert ein neuer Bescheid den Betrag mitten im Zeitraum, lass den alten Eintrag am Tag '
            'davor enden und trag den neuen Bescheid als eigenen Eintrag ein.',
        'Betrag im Monat',
        '€',
        'leer = nicht eingetragen',
        'Keine Einnahme',
        'Einnahme im Jahresplan',
        'Die App verknüpft nur. Betrag und Zeitraum der Einnahme änderst du unter „Einnahmen & '
            'Ausgaben“ selbst.',
        'Notiz',
        'z. B. für wen der Bescheid gilt oder „abgelehnt“',
        'Abbrechen',
        'Speichern',
      ]);
      final stationen = <String>[];
      while (stationen.lastOrNull != 'Speichern') {
        final fokus = FocusManager.instance.primaryFocus!.context!;
        final station = fokus
                .findAncestorWidgetOfExactType<InputDecorator>()
                ?.decoration
                .labelText ??
            tester
                .widgetList<Text>(find.descendant(
                  of: find.byElementPredicate((e) => e == fokus),
                  matching: find.byType(Text),
                ))
                .first
                .data!;
        // Der Kalenderknopf gehört zu seinem Feld.
        if (stationen.lastOrNull != station) stationen.add(station);
        expect(stationen.length, lessThan(12), reason: '$stationen');
        await r.taste(LogicalKeyboardKey.tab);
      }
      // Eine Auswahl nennt hier, was sie zeigt, nicht ihre Beschriftung.
      expect(stationen, [
        'Bitte wählen',
        'Beantragt am',
        'Bescheid vom',
        'Bewilligt von',
        'Bewilligt bis',
        'Betrag im Monat',
        'Keine Einnahme',
        'Notiz',
        'Abbrechen',
        'Speichern',
      ]);
      await r.tippeText('Abbrechen');
      await r.beende();
    });

    testWidgets('kurze Tage: Antrag und Bescheid liegen zurück, der Zeitraum im laufenden Jahr',
        (tester) async {
      await starte(tester);
      await r.tippeText(eintragen);
      await waehleLeistung(_wohngeld);
      await fuelleAlle(tester, {
        'Beantragt am': '20.11.',
        'Bescheid vom': '1.12.',
        'Bewilligt von': '1.7.',
        'Bewilligt bis': '31.12.',
      });
      await r.tippeText('Speichern');
      zu();
      final b = (await r.gespeichert()).single;
      expect((b.beantragtAm, b.bescheidVom), (tag(2026, 11, 20), tag(2026, 12, 1)));
      expect(b.zeitraum, (von: tag(2027, 7, 1), bis: tag(2027, 12, 31)));
      await r.beende();
    });

    testWidgets('der Kalender von „Bewilligt bis“ beginnt beim ersten Tag', (tester) async {
      await starte(tester);
      await r.tippeText(eintragen);
      final kalender = imDialog(find.byTooltip('Kalender öffnen')).at(3);
      await r.tippe(kalender);
      expect(find.text('März 2027'), findsOneWidget);
      await r.taste(LogicalKeyboardKey.escape);
      await fuelle(tester, 'Bewilligt von', '01.09.2028');
      await r.tippe(kalender);
      expect(find.text('September 2028'), findsOneWidget);
      await r.taste(LogicalKeyboardKey.escape);
      await r.tippeText('Abbrechen');
      await r.beende();
    });

    testWidgets('die vier Leistungen stehen zur Wahl', (tester) async {
      await starte(tester);
      await r.tippeText(eintragen);
      await r.tippe(imDialog(find.byType(DropdownButtonFormField<Bewilligungsart>)));
      for (final name in [
        _wohngeld,
        'Kinderzuschlag',
        'Grundsicherungsgeld (früher Bürgergeld)',
        'Grundsicherung im Alter oder bei Erwerbsminderung',
      ]) {
        expect(find.text(name).hitTestable(), findsOneWidget, reason: name);
      }
      await r.taste(LogicalKeyboardKey.escape);
      await r.taste(LogicalKeyboardKey.escape);
      await r.beende();
    });

    testWidgets('der Satz zum Zeitraum folgt der Leistung, Eingetipptes bleibt', (tester) async {
      await starte(tester);
      await r.tippeText(eintragen);
      zeitraumsatz(_satzSonst);
      const werte = {
        'Beantragt am': '05.11.2026',
        'Bescheid vom': '01.03.2027',
        'Bewilligt von': '01.01.2027',
        'Bewilligt bis': '30.06.2027',
        'Betrag im Monat': '180,5',
        'Notiz': 'Zimmer 12',
      };
      await fuelleAlle(tester, werte);
      for (final (leistung, satz) in [
        (_wohngeld, _satzWohngeld),
        ('Kinderzuschlag', _satzSonst),
        (_wohngeld, _satzWohngeld),
        ('Grundsicherungsgeld (früher Bürgergeld)', _satzSonst),
        (_wohngeld, _satzWohngeld),
        ('Grundsicherung im Alter oder bei Erwerbsminderung', _satzSonst),
      ]) {
        await waehleLeistung(leistung);
        zeitraumsatz(satz);
        expect({for (final f in werte.keys) f: inhalt(tester, f)}, werte, reason: leistung);
      }
      await r.tippeText('Speichern');
      zu();
      final b = (await r.gespeichert()).single;
      expect(b.art, Bewilligungsart.grundsicherungAlter);
      expect(b.zeitraum, (von: tag(2027, 1, 1), bis: tag(2027, 6, 30)));
      await r.beende();
    });

    testWidgets('nur der Antrag, mit Enter gespeichert', (tester) async {
      await starte(tester);
      await r.tippeText(eintragen);
      await waehleLeistung('Kinderzuschlag');
      await fuelle(tester, 'Beantragt am', '20.11.2026');
      await r.taste(LogicalKeyboardKey.enter);
      zu();
      final b = (await r.gespeichert()).single;
      expect((b.art, b.beantragtAm, b.von, b.bis, b.betragMonat, b.bescheidVom, b.einnahmeId),
          (Bewilligungsart.kinderzuschlag, tag(2026, 11, 20), null, null, null, null, null));
      expect(find.text('Beantragt'), findsOneWidget);
      await r.beende();
    });

    testWidgets('eine Ablehnung: Bescheid und Notiz ohne Zeitraum', (tester) async {
      await starte(tester);
      await r.tippeText(eintragen);
      await waehleLeistung(_wohngeld);
      await fuelleAlle(tester, {'Bescheid vom': '01.03.2027', 'Notiz': 'abgelehnt'});
      await r.tippeText('Speichern');
      zu();
      expect(find.text('Kein Zeitraum'), findsOneWidget);
      expect(find.text('Notiz: abgelehnt'), findsOneWidget);
      await r.beende();
    });

    testWidgets('Esc und „Abbrechen“ speichern nichts', (tester) async {
      await starte(tester);
      for (final schliesse in [
        () => r.taste(LogicalKeyboardKey.escape),
        () => r.tippeText('Abbrechen'),
      ]) {
        await r.tippeText(eintragen);
        await waehleLeistung(_wohngeld);
        await fuelle(tester, 'Beantragt am', '20.11.2026');
        await schliesse();
        zu();
      }
      expect(await r.gespeichert(), isEmpty);
      await r.beende();
    });
  });

  group('Prüfungen an den Feldern', () {
    testWidgets('ganz leer: Leistung und Antrag', (tester) async {
      await starte(tester);
      await r.tippeText(eintragen);
      await r.tippeText('Speichern');
      offen();
      expect(feldfehler(tester, 'Leistung'), 'Wähle eine Leistung');
      expect(feldfehler(tester, 'Beantragt am'), 'Trag Antrag, Bescheid oder Zeitraum ein');
      for (final frei in ['Bescheid vom', 'Bewilligt von', 'Bewilligt bis', 'Betrag im Monat']) {
        expect(feldfehler(tester, frei), isNull, reason: frei);
      }
      expect(repo.speicherungen, 0);
      await r.tippeText('Abbrechen');
      await r.beende();
    });

    testWidgets('Tage und Betrag', (tester) async {
      await starte(tester);
      await r.tippeText(eintragen);
      await waehleLeistung(_wohngeld);
      Future<void> pruefe(Map<String, String> werte, String name, String fehler) async {
        await fuelleAlle(tester, {
          for (final f in [
            'Beantragt am',
            'Bescheid vom',
            'Bewilligt von',
            'Bewilligt bis',
            'Betrag im Monat',
          ])
            f: werte[f] ?? '',
        });
        await r.tippeText('Speichern');
        offen();
        expect(feldfehler(tester, name), fehler, reason: '$werte');
        for (final anderes in werte.keys.where((n) => n != name)) {
          expect(feldfehler(tester, anderes), isNull, reason: '$werte: $anderes');
        }
      }

      const beide = 'Trag beide Tage ein oder lass beide leer';
      const zukunft = 'Das Datum liegt in der Zukunft';
      await pruefe({'Bewilligt von': '01.01.2027'}, 'Bewilligt bis', beide);
      expect(feldfehler(tester, 'Bewilligt von'), isNull);
      await pruefe({'Bewilligt bis': '31.12.2027'}, 'Bewilligt von', beide);
      expect(feldfehler(tester, 'Beantragt am'), isNull);
      await pruefe({'Bewilligt von': '01.07.2027', 'Bewilligt bis': '30.06.2027'},
          'Bewilligt bis', 'Das Ende liegt vor dem Beginn');
      await pruefe({'Beantragt am': '16.03.2027'}, 'Beantragt am', zukunft);
      await pruefe({'Bescheid vom': '16.03.2027'}, 'Bescheid vom', zukunft);
      await pruefe({'Beantragt am': '01.03.2027', 'Betrag im Monat': '-1'}, 'Betrag im Monat',
          'Der Betrag darf nicht negativ sein');
      await pruefe({'Beantragt am': '01.03.2027', 'Betrag im Monat': '9' * 20},
          'Betrag im Monat', 'Die Zahl ist zu groß');
      expect(repo.speicherungen, 0);

      // Ein Bescheid über einen einzigen Tag ist möglich.
      await fuelleAlle(tester, {
        'Beantragt am': '',
        'Bewilligt von': '01.07.2027',
        'Bewilligt bis': '01.07.2027',
        'Betrag im Monat': '0',
      });
      await r.tippeText('Speichern');
      zu();
      expect((await r.gespeichert()).single.betragMonat, 0);
      await r.beende();
    });
  });

  group('Bearbeiten', () {
    Future<void> eineZeile(Kartenrahmen r) async => r.bewilligung(
          von: tag(2027, 1, 1),
          bis: tag(2027, 12, 31),
          betrag: 1180,
          beantragt: tag(2026, 11, 5),
          bescheid: tag(2026, 12, 1),
          einnahmeId: await r.einnahme(),
          notiz: 'Zimmer 12',
        );

    testWidgets('zeigt, was eingetragen ist; Änderungen landen im selben Eintrag',
        (tester) async {
      await starte(tester, daten: eineZeile);
      await r.tippeText('Bearbeiten …');
      expect(imDialog(find.text('Bewilligung bearbeiten')), findsOneWidget);
      expect(imDialog(find.text(_wohngeld)), findsOneWidget);
      expect([
        for (final f in [
          'Beantragt am',
          'Bescheid vom',
          'Bewilligt von',
          'Bewilligt bis',
          'Betrag im Monat',
          'Notiz',
        ])
          inhalt(tester, f),
      ], ['05.11.2026', '01.12.2026', '01.01.2027', '31.12.2027', '1.180,00', 'Zimmer 12']);
      expect(gewaehlteEinnahme(tester), 'Wohngeld · 180,00 € monatlich');
      expect(find.text(_hakensatz), findsOneWidget);
      expect(imDialog(find.text('Löschen')), findsOneWidget);

      await waehleLeistung('Kinderzuschlag');
      await waehleEinnahme('Keine Einnahme');
      await fuelleAlle(tester, {'Betrag im Monat': '', 'Notiz': '', 'Beantragt am': ''});
      await r.tippeText('Speichern');
      zu();
      final b = (await r.gespeichert()).single;
      expect((b.art, b.betragMonat, b.einnahmeId, b.notiz, b.beantragtAm),
          (Bewilligungsart.kinderzuschlag, null, null, '', null));
      expect(b.zeitraum, (von: tag(2027, 1, 1), bis: tag(2027, 12, 31)));
      await r.beende();
    });

    testWidgets('der Satz zum Zeitraum passt zur gespeicherten Leistung', (tester) async {
      await starte(tester, daten: (r) async {
        for (final art in Bewilligungsart.values) {
          await r.jahr2027(art: art.text);
        }
      });
      final knoepfe = find.text('Bearbeiten …');
      expect(knoepfe, findsNWidgets(4));
      final gesehen = <Bewilligungsart>{};
      for (var i = 0; i < 4; i++) {
        await r.tippe(knoepfe.at(i));
        final art = Bewilligungsart.values.singleWhere(
          (a) => imDialog(find.text(a.bezeichnung)).evaluate().isNotEmpty,
        );
        gesehen.add(art);
        zeitraumsatz(art == Bewilligungsart.wohngeld ? _satzWohngeld : _satzSonst);
        await r.tippeText('Abbrechen');
      }
      expect(gesehen, hasLength(4));
      await r.beende();
    });

    testWidgets('ein beschädigter Betrag steht als leeres Feld da', (tester) async {
      await starte(tester, daten: (r) => r.jahr2027(betrag: -5));
      await r.tippeText('Bearbeiten …');
      expect(inhalt(tester, 'Betrag im Monat'), isEmpty);
      await r.tippeText('Speichern');
      zu();
      expect((await r.gespeichert()).single.betragMonat, isNull);
      await r.beende();
    });

    testWidgets('ohne Zeitraum fehlt der Satz zum Termin', (tester) async {
      await starte(tester, daten: (r) => r.bewilligung(beantragt: tag(2027, 3, 1)));
      await r.tippeText('Bearbeiten …');
      expect(find.text(_hakensatz), findsNothing);
      await r.tippeText('Abbrechen');
      await r.beende();
    });

    testWidgets('ein halber Zeitraum: der vorhandene Tag steht da, der andere fehlt',
        (tester) async {
      await starte(tester, daten: (r) => r.bewilligung(von: tag(2027, 7, 1)));
      await r.tippeText('Bearbeiten …');
      expect(inhalt(tester, 'Bewilligt von'), '01.07.2027');
      await r.tippeText('Speichern');
      expect(feldfehler(tester, 'Bewilligt bis'), 'Trag beide Tage ein oder lass beide leer');
      await r.tippeText('Abbrechen');
      await r.beende();
    });
  });

  group('Folgebescheid', () {
    testWidgets('neu: Leistung, Einnahme und der Tag danach stehen schon da', (tester) async {
      late int e;
      await starte(tester, stichtag: tag(2027, 6, 15), daten: (r) async {
        e = await r.einnahme();
        await r.bewilligung(
          von: tag(2027, 1, 1),
          bis: tag(2027, 6, 30),
          betrag: 180,
          beantragt: tag(2026, 12, 1),
          bescheid: tag(2026, 12, 20),
          einnahmeId: e,
          notiz: 'alt',
        );
      });
      await r.menue('Folgebescheid eintragen …');
      expect(imDialog(find.text('Folgebescheid eintragen')), findsOneWidget);
      expect(find.text('Übernimm die Angaben aus dem neuen Bescheid.'), findsOneWidget);
      expect(imDialog(find.text(_wohngeld)), findsOneWidget);
      expect(gewaehlteEinnahme(tester), 'Wohngeld · 180,00 € monatlich');
      expect(inhalt(tester, 'Bewilligt von'), '01.07.2027');
      for (final leer in [
        'Beantragt am',
        'Bescheid vom',
        'Bewilligt bis',
        'Betrag im Monat',
        'Notiz',
      ]) {
        expect(inhalt(tester, leer), isEmpty, reason: leer);
      }
      expect(imDialog(find.text('Löschen')), findsNothing);
      expect(find.text(_hakensatz), findsNothing);
      await fuelleAlle(tester, {'Bewilligt bis': '30.06.2028', 'Betrag im Monat': '210'});
      await r.tippeText('Speichern');
      final alle = await r.gespeichert();
      expect(alle, hasLength(2));
      expect(alle.last.zeitraum, (von: tag(2027, 7, 1), bis: tag(2028, 6, 30)));
      expect(alle.last.einnahmeId, e);
      expect(find.text('Der Folgebescheid ist eingetragen.'), findsOneWidget);
      await r.beende();
    });

    for (final (art, satz) in [
      (Bewilligungsart.wohngeld, _satzWohngeld),
      (Bewilligungsart.kinderzuschlag, _satzSonst),
    ]) {
      testWidgets('der Satz zum Zeitraum passt zur Leistung: ${art.bezeichnung}',
          (tester) async {
        await starte(tester, daten: (r) => r.jahr2027(art: art.text));
        await r.menue('Folgebescheid eintragen …');
        zeitraumsatz(satz);
        await r.tippeText('Abbrechen');
        await r.beende();
      });
    }

    testWidgets('ein eingetragener Antrag wird ausgefüllt, kein dritter Eintrag',
        (tester) async {
      late int petra;
      await starte(tester, stichtag: tag(2027, 6, 15), daten: (r) async {
        await r.einnahme(name: 'Wohngeld Markus');
        petra = await r.einnahme(name: 'Wohngeld Petra');
        await r.bewilligung(von: tag(2027, 1, 1), bis: tag(2027, 6, 30));
        await r.bewilligung(beantragt: tag(2027, 6, 10), einnahmeId: petra, notiz: 'per Post');
      });
      await r.menue('Folgebescheid eintragen …');
      expect(
        find.text('Der Antrag vom 10.06.2027 ist schon eingetragen. Ergänze hier die Angaben aus '
            'dem neuen Bescheid.'),
        findsOneWidget,
      );
      expect(inhalt(tester, 'Beantragt am'), '10.06.2027');
      expect(inhalt(tester, 'Bewilligt von'), '01.07.2027');
      expect(inhalt(tester, 'Notiz'), 'per Post');
      // Die Einnahme des Antrags bleibt.
      expect(gewaehlteEinnahme(tester), 'Wohngeld Petra · 180,00 € monatlich');
      expect(imDialog(find.text('Löschen')), findsNothing);
      await fuelle(tester, 'Bewilligt bis', '30.06.2028');
      await r.tippeText('Speichern');
      final alle = await r.gespeichert();
      expect(alle, hasLength(2));
      expect(alle.last.beantragtAm, tag(2027, 6, 10));
      expect(alle.last.zeitraum, (von: tag(2027, 7, 1), bis: tag(2028, 6, 30)));
      expect(alle.last.einnahmeId, petra);
      await r.beende();
    });

    testWidgets('ein Antrag bleibt unberührt, bis das Speichern gelingt', (tester) async {
      await starte(tester, stichtag: tag(2027, 6, 15), daten: (r) async {
        await r.bewilligung(von: tag(2027, 1, 1), bis: tag(2027, 6, 30));
        await r.bewilligung(beantragt: tag(2027, 6, 10), notiz: 'per Post');
      });
      final vorher = await r.rohzeilen();
      await r.menue('Folgebescheid eintragen …');
      await fuelleAlle(tester, {'Bewilligt bis': '30.06.2028', 'Notiz': 'neu'});
      await r.tippeText('Abbrechen');
      zu();
      expect(await r.rohzeilen(), vorher);

      await r.menue('Folgebescheid eintragen …');
      await fuelle(tester, 'Bewilligt bis', '30.06.2030');
      await r.tippeText('Speichern');
      expect(rueckfragetexte(tester)[1], _zuLang);
      await r.taste(LogicalKeyboardKey.escape);
      offen();
      expect(await r.rohzeilen(), vorher);

      await fuelle(tester, 'Bewilligt bis', '30.06.2028');
      repo.fehler = 'database is locked';
      await r.tippeText('Speichern');
      offen();
      expect(await r.rohzeilen(), vorher);

      repo.fehler = null;
      await r.tippeText('Speichern');
      zu();
      final nachher = await r.rohzeilen();
      expect(nachher, hasLength(2));
      expect(nachher.first, vorher.first);
      expect((nachher.last.id, nachher.last.bis, nachher.last.notiz),
          (vorher.last.id, tag(2028, 6, 30), 'per Post'));
      await r.beende();
    });

    testWidgets('bei zwei passenden Anträgen entsteht ein neuer Eintrag', (tester) async {
      await starte(tester, stichtag: tag(2027, 6, 15), daten: (r) async {
        await r.bewilligung(von: tag(2027, 1, 1), bis: tag(2027, 6, 30));
        await r.bewilligung(beantragt: tag(2027, 6, 10));
        await r.bewilligung(beantragt: tag(2027, 6, 11));
      });
      final vorher = await r.rohzeilen();
      await r.menue('Folgebescheid eintragen …');
      expect(find.text('Übernimm die Angaben aus dem neuen Bescheid.'), findsOneWidget);
      expect(inhalt(tester, 'Beantragt am'), isEmpty);
      await fuelle(tester, 'Bewilligt bis', '30.06.2028');
      await r.tippeText('Speichern');
      zu();
      final nachher = await r.rohzeilen();
      expect(nachher, hasLength(4));
      expect(nachher.take(3), vorher);
      await r.beende();
    });

    testWidgets('ohne Einnahme am Antrag gilt die des Bescheids davor', (tester) async {
      await starte(tester, stichtag: tag(2027, 6, 15), daten: (r) async {
        await r.bewilligung(
            von: tag(2027, 1, 1), bis: tag(2027, 6, 30), einnahmeId: await r.einnahme());
        await r.bewilligung(beantragt: tag(2027, 6, 10));
      });
      await r.menue('Folgebescheid eintragen …');
      expect(gewaehlteEinnahme(tester), 'Wohngeld · 180,00 € monatlich');
      await r.tippeText('Abbrechen');
      await r.beende();
    });

    testWidgets('ein toter Verweis wandert nicht mit', (tester) async {
      await starte(tester, daten: (r) => r.jahr2027(einnahmeId: 99));
      await r.menue('Folgebescheid eintragen …');
      expect(gewaehlteEinnahme(tester), 'Keine Einnahme');
      expect(find.text(_verweisTot), findsNothing);
      await fuelle(tester, 'Bewilligt bis', '31.12.2028');
      await r.tippeText('Speichern');
      expect((await r.gespeichert()).last.einnahmeId, isNull);
      await r.beende();
    });
  });

  group('Rückfrage beim Speichern', () {
    testWidgets('zu lang; genau 24 Monate sind es nicht', (tester) async {
      await starte(tester);
      await r.tippeText(eintragen);
      await waehleLeistung(_wohngeld);
      await fuelleAlle(tester, {
        'Bewilligt von': '01.01.2027',
        'Bewilligt bis': '01.01.2029',
        'Notiz': 'bleibt',
      });
      await r.tippeText('Speichern');
      expect(rueckfragetexte(tester), [_trotzdem, _zuLang, 'Abbrechen', 'Trotzdem speichern']);
      await r.tippe(find.descendant(
          of: find.byType(AlertDialog), matching: find.text('Abbrechen')));
      offen();
      expect(inhalt(tester, 'Bewilligt bis'), '01.01.2029');
      expect(inhalt(tester, 'Notiz'), 'bleibt');
      expect(repo.speicherungen, 0);

      await fuelle(tester, 'Bewilligt bis', '31.12.2028');
      await r.tippeText('Speichern');
      expect(find.byType(AlertDialog), findsNothing);
      zu();
      expect(await r.gespeichert(), hasLength(1));
      await r.beende();
    });

    testWidgets('Überschneidung, dann beides: erst die Länge', (tester) async {
      await starte(tester, daten: (r) => r.jahr2027());
      await r.tippeText(eintragen);
      await waehleLeistung(_wohngeld);
      await fuelleAlle(tester, {'Bewilligt von': '31.12.2027', 'Bewilligt bis': '31.12.2028'});
      await r.tippeText('Speichern');
      final satz = _ueberschneidung(_wohngeld, '01.01.2027', '31.12.2027');
      expect(rueckfragetexte(tester)[1], satz);
      await r.taste(LogicalKeyboardKey.escape);
      offen();
      await fuelle(tester, 'Bewilligt bis', '31.12.2030');
      await r.tippeText('Speichern');
      expect(rueckfragetexte(tester)[1], '$_zuLang\n\n$satz');
      await r.tippeText('Trotzdem speichern');
      zu();
      expect(await r.gespeichert(), hasLength(2));
      await r.beende();
    });

    testWidgets('eine andere Leistung oder der Tag danach überschneidet sich nicht',
        (tester) async {
      await starte(tester, daten: (r) => r.jahr2027());
      for (final (art, von) in [('Kinderzuschlag', '01.06.2027'), (_wohngeld, '01.01.2028')]) {
        await r.tippeText(eintragen);
        await waehleLeistung(art);
        await fuelleAlle(tester, {'Bewilligt von': von, 'Bewilligt bis': '31.05.2028'});
        await r.tippeText('Speichern');
        zu();
      }
      expect(await r.gespeichert(), hasLength(3));
      await r.beende();
    });

    testWidgets('beim Bearbeiten nur, wenn Leistung oder Zeitraum sich ändern', (tester) async {
      await starte(tester, daten: (r) async {
        await r.jahr2027();
        await r.jahr2027(betrag: 90);
        await r.jahr2027(art: 'kinderzuschlag');
        await r.bewilligung(
            art: 'grundsicherungsgeld', von: tag(2027, 1, 1), bis: tag(2029, 6, 30));
      });
      // Überschneidung und Überlänge sind schon bestätigt.
      for (final (nummer, notiz) in [(0, 'für Markus'), (3, 'laut Bescheid')]) {
        await r.tippe(find.text('Bearbeiten …').at(nummer));
        await fuelle(tester, 'Notiz', notiz);
        await r.tippeText('Speichern');
        expect(find.byType(AlertDialog), findsNothing);
        zu();
        expect((await r.gespeichert())[nummer].notiz, notiz);
      }
      repo.speicherungen = 0;

      for (final (aendere, art) in [
        (() => waehleLeistung('Kinderzuschlag'), 'Kinderzuschlag'),
        (() => fuelle(tester, 'Bewilligt von', '02.01.2027'), _wohngeld),
        (() => fuelle(tester, 'Bewilligt bis', '30.12.2027'), _wohngeld),
      ]) {
        await r.tippe(find.text('Bearbeiten …').first);
        await aendere();
        await r.tippeText('Speichern');
        expect(rueckfragetexte(tester), [
          _trotzdem,
          _ueberschneidung(art, '01.01.2027', '31.12.2027'),
          'Abbrechen',
          'Trotzdem speichern',
        ]);
        await r.taste(LogicalKeyboardKey.escape);
        await r.taste(LogicalKeyboardKey.escape);
        zu();
      }
      expect(repo.speicherungen, 0);
      await r.beende();
    });

    testWidgets('ein Doppelklick auf „Trotzdem speichern“ speichert einmal', (tester) async {
      await starte(tester, daten: (r) => r.jahr2027());
      await r.tippeText(eintragen);
      await waehleLeistung(_wohngeld);
      await fuelleAlle(tester, {'Bewilligt von': '01.07.2027', 'Bewilligt bis': '30.06.2028'});
      await r.tippeText('Speichern');
      await r.tippeDoppelt(find.text('Trotzdem speichern'));
      zu();
      expect(find.text(titel), findsOneWidget);
      expect(repo.speicherungen, 1);
      expect(await r.gespeichert(), hasLength(2));
      await r.beende();
    });

    testWidgets('mit sich selbst überschneidet sich ein Eintrag nicht', (tester) async {
      await starte(tester, daten: (r) => r.jahr2027());
      await r.tippeText('Bearbeiten …');
      await fuelle(tester, 'Bewilligt bis', '30.11.2027');
      await r.tippeText('Speichern');
      zu();
      expect((await r.gespeichert()).single.bis, tag(2027, 11, 30));
      await r.beende();
    });
  });

  group('Während des Schreibens geöffnet:', () {
    for (final (was, oeffne) in <(String, Future<void> Function())>[
      (
        'eine Auswahl',
        () => r.tippe(imDialog(find.byType(DropdownButtonFormField<Bewilligungsart>))),
      ),
      ('der Kalender', () => r.tippe(imDialog(find.byTooltip('Kalender öffnen')).first)),
    ]) {
      testWidgets('$was hält den Dialog nicht offen, gespeichert wird einmal', (tester) async {
        await starte(tester);
        await r.tippeText(eintragen);
        await waehleLeistung('Kinderzuschlag');
        await fuelle(tester, 'Beantragt am', '01.03.2027');
        final tor = Completer<void>();
        repo.tor = tor.future;
        await r.tippeText('Speichern');
        offen();
        await oeffne();
        // Über dem Dialog liegt jetzt etwas.
        expect(
          ModalRoute.of(tester.element(find.byType(BewilligungDialog)))!.isCurrent,
          isFalse,
        );
        tor.complete();
        await tester.pumpAndSettle();
        zu();
        expect(find.byType(DatePickerDialog), findsNothing);
        // Zugegangen ist nur der Dialog, nicht die Seite darunter.
        expect(ModalRoute.of(tester.element(find.text(titel)))!.isCurrent, isTrue);
        expect(find.text(eintragen).hitTestable(), findsOneWidget);
        expect(repo.speicherungen, 1);
        expect(await r.gespeichert(), hasLength(1));
        expect(tester.takeException(), isNull);
        await r.beende();
      });
    }
  });

  group('Gescheitertes Schreiben', () {
    testWidgets('Speichern: roter Satz, Eingaben bleiben, der nächste Versuch gelingt',
        (tester) async {
      await starte(tester, daten: (r) => r.jahr2027());
      await r.tippeText('Bearbeiten …');
      await fuelle(tester, 'Notiz', 'neu');
      const satz = 'Die Bewilligung ließ sich nicht speichern. (database is locked)';
      repo.fehler = 'database is locked';
      await r.tippeText('Speichern');
      offen();
      expect(tester.widget<Text>(find.text(satz)).style!.color, AppFarben.statusKritisch);
      expect(inhalt(tester, 'Notiz'), 'neu');

      // Der nächste Versuch nimmt den Satz zuerst weg; ein zweiter Klick
      // währenddessen tut nichts.
      final tor = Completer<void>();
      repo
        ..fehler = null
        ..tor = tor.future
        ..speicherungen = 0;
      final knopf = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Speichern'));
      knopf.onPressed!();
      knopf.onPressed!();
      await tester.pump();
      expect(find.text(satz), findsNothing);
      for (final text in ['Speichern', 'Abbrechen', 'Löschen']) {
        final b = tester.widget<ButtonStyleButton>(find.ancestor(
          of: imDialog(find.text(text)),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
        ));
        expect(b.onPressed, isNull, reason: text);
      }
      tor.complete();
      await tester.pumpAndSettle();
      zu();
      expect(repo.speicherungen, 1);
      expect((await r.gespeichert()).single.notiz, 'neu');
      await r.beende();
    });

    testWidgets('was das Repository meldet, steht ohne Zusatz da', (tester) async {
      await starte(tester, daten: (r) => r.jahr2027());
      await r.tippeText('Bearbeiten …');
      for (final (fehler, satz) in [
        (const BewilligungFehlt(), 'Die Bewilligung gibt es nicht mehr.'),
        (
          const EinnahmeFehlt(),
          'Die gewählte Einnahme gibt es nicht mehr. Wähle eine andere oder „Keine Einnahme“.',
        ),
        (
          const UnbekannteLeistung(),
          'Diese Leistung kennt die App nicht. Die Bewilligung lässt sich nur löschen.',
        ),
        (const BewilligungUngueltig('Die Zahl ist zu groß'), 'Die Zahl ist zu groß'),
      ]) {
        repo.fehler = fehler;
        await r.tippeText('Speichern');
        offen();
        expect(find.text(satz), findsOneWidget);
      }
      await r.tippeText('Abbrechen');
      await r.beende();
    });

    testWidgets('Löschen im Dialog: abbrechen, scheitern, gelingen', (tester) async {
      await starte(tester, daten: (r) => r.jahr2027());
      await r.tippeText('Bearbeiten …');
      await fuelle(tester, 'Notiz', 'neu');
      Future<void> loesche({required bool bestaetigt}) async {
        await r.tippe(imDialog(find.text('Löschen')));
        // Ein neuer Versuch nimmt den Satz des vorigen zuerst weg.
        expect(find.textContaining('ließ sich nicht löschen'), findsNothing);
        expect(rueckfragetexte(tester), [
          'Bewilligung löschen?',
          '$_wohngeld vom 01.01.2027 bis 31.12.2027 wird gelöscht. Die Erinnerung zu dieser '
              'Bewilligung entfällt.',
          'Abbrechen',
          'Löschen',
        ]);
        await r.tippe(find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(bestaetigt ? 'Löschen' : 'Abbrechen'),
        ));
      }

      await loesche(bestaetigt: false);
      offen();
      repo.fehler = 'database is locked';
      await loesche(bestaetigt: true);
      offen();
      const satz = 'Die Bewilligung ließ sich nicht löschen. (database is locked)';
      expect(tester.widget<Text>(imDialog(find.text(satz))).style!.color,
          AppFarben.statusKritisch);
      expect(find.byType(SnackBar), findsNothing);
      expect(inhalt(tester, 'Notiz'), 'neu');
      repo.fehler = null;
      await loesche(bestaetigt: true);
      zu();
      expect(find.text('Bewilligung gelöscht.'), findsOneWidget);
      expect(await r.gespeichert(), isEmpty);
      await r.beende();
    });

    testWidgets('ein Doppelklick beim Löschen fragt und löscht einmal', (tester) async {
      await starte(tester, daten: (r) async {
        await r.jahr2027();
        await r.jahr2027(art: 'kinderzuschlag');
      });
      await r.tippe(find.text('Bearbeiten …').first);
      await r.tippeDoppelt(imDialog(find.text('Löschen')));
      expect(find.byType(AlertDialog, skipOffstage: false), findsOneWidget);
      await r.tippeDoppelt(
          find.descendant(of: find.byType(AlertDialog), matching: find.text('Löschen')));
      expect(find.byType(AlertDialog, skipOffstage: false), findsNothing);
      zu();
      expect(find.text(titel), findsOneWidget);
      expect(repo.loeschungen, 1);
      expect((await r.gespeichert()).single.art, Bewilligungsart.kinderzuschlag);
      await r.beende();
    });

    testWidgets('verschwindet die Zeile bei offenem Dialog, sagen das beide Knöpfe',
        (tester) async {
      await starte(tester, daten: (r) => r.jahr2027());
      await r.tippeText('Bearbeiten …');
      await r.db.delete(r.db.bewilligungen).go();
      await tester.pumpAndSettle();
      final satz = imDialog(find.text('Die Bewilligung gibt es nicht mehr.'));
      expect(satz, findsNothing);
      await r.tippeText('Speichern');
      offen();
      expect(satz, findsOneWidget);
      // Damit der Satz zum Löschen gehört und nicht noch zum Speichern.
      await fuelle(tester, 'Bewilligt bis', '');
      await r.tippeText('Speichern');
      expect(satz, findsNothing);
      await r.tippe(imDialog(find.text('Löschen')));
      expect(find.byType(AlertDialog), findsNothing);
      expect(satz, findsOneWidget);
      expect(await r.gespeichert(), isEmpty);
      await r.tippeText('Abbrechen');
      await r.beende();
    });

    testWidgets('sind die Bewilligungen nicht mehr lesbar, ist „Speichern“ gesperrt',
        (tester) async {
      final strom = StreamController<List<Bewilligung>>();
      addTearDown(() => unawaited(strom.close()));
      r = Kartenrahmen(tester);
      await r.starte(
        ueberschreiben: [bewilligungenProvider.overrideWith((_) => strom.stream)],
        warte: false,
      );
      strom.add([
        Bewilligung(
          id: 1,
          artText: 'wohngeld',
          von: tag(2027, 1, 1),
          bis: tag(2027, 12, 31),
        ),
      ]);
      await tester.pumpAndSettle();
      await r.tippeText('Bearbeiten …');
      strom.addError('kaputt');
      await tester.pumpAndSettle();
      const satz = 'Die Bewilligungen ließen sich nicht lesen. (kaputt)';
      expect(imDialog(find.text(satz)), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
      await r.tippe(imDialog(find.text('Löschen')));
      expect(find.byType(AlertDialog), findsNothing);
      expect(imDialog(find.text(satz)), findsOneWidget);
      await r.tippeText('Abbrechen');
      zu();
      await r.beende();
    });
  });

  group('Öffnen', () {
    testWidgets('sind die Bewilligungen nicht lesbar, sagt das eine Meldung', (tester) async {
      final strom = StreamController<List<Bewilligung>>();
      addTearDown(() => unawaited(strom.close()));
      r = Kartenrahmen(tester);
      await r.starte(
        ueberschreiben: [bewilligungenProvider.overrideWith((_) => strom.stream)],
        warte: false,
      );
      strom.add(const []);
      await tester.pumpAndSettle();
      final knopf = tester.widget<ButtonStyleButton>(find.ancestor(
        of: find.text(eintragen),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ));
      strom.addError('kaputt');
      await tester.pumpAndSettle();
      knopf.onPressed!();
      await tester.pumpAndSettle();
      zu();
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text('Die Bewilligungen ließen sich nicht lesen. (kaputt)'),
        ),
        findsOneWidget,
      );
      await r.beende();
    });
  });

  group('Einnahme', () {
    testWidgets('Reihenfolge: erst Kindergeld & Zuschüsse, dann Name, Beginn, Nummer',
        (tester) async {
      await starte(tester, daten: (r) async {
        await r.einnahme(name: 'Gehalt Petra', kategorie: 'Gehalt', betrag: 2000);
        await r.einnahme(name: 'Wohngeld', betrag: 3, beginn: tag(2027, 1, 1));
        await r.einnahme(name: 'Wohngeld', betrag: 4, beginn: tag(2027, 1, 1));
        await r.einnahme(name: 'Wohngeld', betrag: 2, beginn: tag(2026, 1, 1),
            ende: tag(2026, 12, 31));
        await r.einnahme(name: 'Wohngeld', betrag: 1);
        await r.einnahme(name: 'kindergeld', betrag: 255);
        await r.einnahme(name: 'Bonus', kategorie: 'Gehalt', betrag: 500, intervall: 'jährlich');
      });
      await r.tippeText(eintragen);
      final knopf = tester.widget<DropdownButton<int?>>(
        find.descendant(of: einnahmefeld, matching: find.byType(DropdownButton<int?>)),
      );
      expect([
        for (final e in knopf.items!.skip(1))
          (e.child as Tooltip).message!.replaceAll('\u00A0', ' ').split(' € ').first,
      ], [
        'kindergeld · 255,00',
        'Wohngeld · 1,00',
        'Wohngeld · 2,00',
        'Wohngeld · 3,00',
        'Wohngeld · 4,00',
        'Bonus · 500,00',
        'Gehalt Petra · 2.000,00',
      ]);
      await r.tippeText('Abbrechen');
      await r.beende();
    });

    testWidgets('die Auswahl nennt den Betrag, der am Stichtag gilt', (tester) async {
      await starte(tester, daten: (r) async {
        final e = await r.einnahme();
        for (final (ab, betrag) in [(tag(2027, 2, 1), 222.0), (tag(2027, 4, 1), 333.0)]) {
          await r.db.into(r.db.einnahmenstaende).insert(EinnahmenstaendeCompanion.insert(
                einnahmeId: e,
                gueltigAb: ab,
                betrag: betrag,
              ));
        }
        await r.jahr2027(einnahmeId: e);
      });
      await r.tippeText('Bearbeiten …');
      expect(gewaehlteEinnahme(tester), 'Wohngeld · 222,00 € monatlich');
      await r.tippeText('Abbrechen');
      await r.beende();
    });

    testWidgets('ein toter Verweis wird mit „Speichern“ gelöst', (tester) async {
      await starte(tester, daten: (r) => r.jahr2027(einnahmeId: 99));
      await r.tippeText('Bearbeiten …');
      expect(gewaehlteEinnahme(tester), 'Keine Einnahme');
      expect(find.text(_verweisTot), findsOneWidget);
      await r.tippeText('Speichern');
      zu();
      expect((await r.gespeichert()).single.einnahmeId, isNull);
      await r.beende();
    });

    testWidgets('verschwindet die gewählte bei offenem Dialog, gilt „Keine Einnahme“',
        (tester) async {
      await starte(tester, daten: (r) => r.einnahme());
      await r.tippeText(eintragen);
      await waehleLeistung(_wohngeld);
      await fuelle(tester, 'Beantragt am', '01.03.2027');
      await waehleEinnahme('Wohngeld · 180,00 € monatlich');
      await r.db.delete(r.db.einnahmen).go();
      await tester.pumpAndSettle();
      expect(gewaehlteEinnahme(tester), 'Keine Einnahme');
      expect(find.text(_verweisTot), findsOneWidget);
      expect(inhalt(tester, 'Beantragt am'), '01.03.2027');
      await r.tippeText('Speichern');
      zu();
      expect((await r.gespeichert()).single.einnahmeId, isNull);
      await r.beende();
    });

    final unlesbar =
        postenzeilenProvider(Postenart.einnahme).overrideWith((_) => Stream.error('kaputt'));

    testWidgets('nicht lesbar beim Bearbeiten: Die Verknüpfung bleibt, auch eine tote',
        (tester) async {
      await starte(tester, daten: (r) => r.jahr2027(einnahmeId: 99), ueberschreiben: [unlesbar]);
      await r.tippeText('Bearbeiten …');
      expect(
        find.text('Die Einnahmen ließen sich nicht lesen. Die Verknüpfung bleibt, wie sie ist.'),
        findsOneWidget,
      );
      expect(gewaehlteEinnahme(tester), isEmpty);
      expect(
        tester
            .widget<DropdownButton<int?>>(
              find.descendant(of: einnahmefeld, matching: find.byType(DropdownButton<int?>)),
            )
            .onChanged,
        isNull,
      );
      await fuelle(tester, 'Notiz', 'neu');
      await r.tippeText('Speichern');
      zu();
      final b = (await r.gespeichert()).single;
      expect((b.einnahmeId, b.notiz), (99, 'neu'));
      await r.beende();
    });

    testWidgets('nicht lesbar beim Eintragen: verknüpfen geht später', (tester) async {
      await starte(tester, ueberschreiben: [unlesbar]);
      await r.tippeText(eintragen);
      expect(
        find.text('Die Einnahmen ließen sich nicht lesen. Verknüpfen kannst du später.'),
        findsOneWidget,
      );
      expect(gewaehlteEinnahme(tester), 'Keine Einnahme');
      await waehleLeistung(_wohngeld);
      await fuelle(tester, 'Beantragt am', '01.03.2027');
      await r.tippeText('Speichern');
      zu();
      expect(await r.gespeichert(), hasLength(1));
      await r.beende();
    });
  });

  group('Fenster 1100 × 700', () {
    testWidgets('„Speichern“ ist erreichbar, der oberste Fehler rollt ins Bild', (tester) async {
      await starte(tester, fenster: const Size(1100, 700), daten: (r) async {
        await r.einnahme(name: 'Wohngeld für Markus und Petra, ${'gemeinsames Konto ' * 6}');
      });
      await r.tippeText(eintragen);
      expect(tester.takeException(), isNull);
      expect(find.text('Speichern').hitTestable(), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Speichern'),
        200,
        scrollable: imDialog(find.byType(Scrollable)).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Speichern').hitTestable(), findsOneWidget);
      expect(find.text('Leistung').hitTestable(), findsNothing);
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(find.text('Wähle eine Leistung').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await r.tippeText('Abbrechen');
      await r.beende();
    });

    testWidgets('ein gescheitertes Speichern mit Enter rollt seinen Satz ins Bild',
        (tester) async {
      await starte(tester, fenster: const Size(1100, 700), daten: (r) => r.jahr2027());
      repo.fehler = 'database is locked';
      await r.tippeText('Bearbeiten …');
      await fuelle(tester, 'Beantragt am', '01.03.2027');
      await r.taste(LogicalKeyboardKey.enter);
      offen();
      final satz = find.text('Die Bewilligung ließ sich nicht speichern. (database is locked)');
      expect(satz.hitTestable(), findsOneWidget);
      await r.tippeText('Abbrechen');
      await r.beende();
    });
  });

  testWidgets('ändert sich die Zeile inzwischen, zeigt der Dialog den neuen Stand',
      (tester) async {
    await starte(tester, daten: (r) => r.jahr2027(notiz: 'alt'));
    await r.db.update(r.db.bewilligungen).write(
          const BewilligungenCompanion(notiz: Value('neu')),
        );
    await tester.pumpAndSettle();
    await r.tippeText('Bearbeiten …');
    expect(inhalt(tester, 'Notiz'), 'neu');
    await r.tippeText('Abbrechen');
    await r.beende();
  });
}
