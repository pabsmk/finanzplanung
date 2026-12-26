// Die Karte „Bewilligte Leistungen“: jeder Stand mit seinen Sätzen, die
// früheren Einträge, das Menü und das kleine Fenster.
import 'dart:async';

import 'package:finanzplanung/data/bewilligungen_repository.dart';
import 'package:finanzplanung/data/posten_repository.dart';
import 'package:finanzplanung/domain/zuschuesse/bewilligung.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/posten/posten_anbieter.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart' show erledigteTermineProvider;
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/zuschuesse/bewilligungen_anbieter.dart';
import 'package:finanzplanung/ui/zuschuesse/bewilligungskarte.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'bewilligungsrahmen.dart';
import 'test_app.dart' show tooltipMit, vorgeleseneTooltips;

const _wohngeld = 'Wohngeld / Lastenzuschuss';
const _alter = 'Grundsicherung im Alter oder bei Erwerbsminderung';
const _unterzeile =
    'Trag Anträge und Bescheide ein. Die App erinnert dich, bevor eine Bewilligung endet.';
const _altesRecht = 'Ein Bescheid von vor 2027 gilt grundsätzlich weiter. Bei Änderungen im '
    'laufenden Zeitraum können schon die neuen Regeln gelten.';
const _rat = 'Neuer Antrag: Das Bundesbauministerium empfiehlt ihn etwa zwei Monate vor Ablauf';
const _fristenJahr = '$_rat. Erinnerung am 01.11.2027, für einen Anschluss ohne Lücke '
    'spätestens am 31.01.2028.';

void main() {
  Future<Kartenrahmen> karte(
    WidgetTester tester,
    Future<void> Function(Kartenrahmen r) daten, {
    DateTime? stichtag,
  }) async {
    final r = Kartenrahmen(tester);
    await r.starte(stichtag: stichtag, vorbereiten: daten);
    return r;
  }

  bool knopfFrei(WidgetTester tester) =>
      tester.widget<ButtonStyleButton>(find.ancestor(
        of: find.text(eintragen),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      )).onPressed !=
      null;

  List<(StatusTyp, String)> chips(WidgetTester tester) =>
      [for (final c in tester.widgetList<StatusChip>(find.byType(StatusChip))) (c.typ, c.text)];

  group('Ohne Einträge', () {
    testWidgets('lädt: Titel und Ladekreis, der Knopf ist gesperrt', (tester) async {
      final strom = StreamController<List<Bewilligung>>();
      addTearDown(() => unawaited(strom.close()));
      final r = Kartenrahmen(tester);
      await r.starte(
        ueberschreiben: [bewilligungenProvider.overrideWith((_) => strom.stream)],
        warte: false,
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(r.texte(), [titel, _unterzeile, eintragen]);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(knopfFrei(tester), isFalse);

      strom.add(const []);
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(knopfFrei(tester), isTrue);
      await r.beende();
    });

    testWidgets('leer', (tester) async {
      final r = await karte(tester, (_) async {});
      expect(r.texte(), [
        titel,
        _unterzeile,
        eintragen,
        'Noch keine Bewilligung eingetragen. Bekommst du Wohngeld, Kinderzuschlag, '
            'Grundsicherungsgeld oder Grundsicherung im Alter, trag den Bescheid hier ein.',
      ]);
      await r.beende();
    });

    testWidgets('nicht lesbar: roter Satz, der Knopf ist gesperrt', (tester) async {
      final r = Kartenrahmen(tester);
      await r.starte(ueberschreiben: [
        bewilligungenProvider.overrideWith((_) => Stream.error('database is locked')),
      ]);
      const satz = 'Die Bewilligungen ließen sich nicht lesen. (database is locked)';
      expect(r.texte(), [titel, _unterzeile, eintragen, satz]);
      expect(tester.widget<Text>(find.text(satz)).style!.color, AppFarben.statusKritisch);
      expect(knopfFrei(tester), isFalse);
      await r.beende();
    });
  });

  group('Stand', () {
    testWidgets('läuft, mit allem, was dazugehört', (tester) async {
      final r = await karte(tester, (r) async {
        final e = await r.einnahme();
        await r.bewilligung(
          von: tag(2027, 1, 1),
          bis: tag(2027, 12, 31),
          betrag: 180,
          beantragt: tag(2026, 11, 5),
          bescheid: tag(2026, 12, 1),
          einnahmeId: e,
          notiz: 'Wohngeldstelle, Zimmer 12',
        );
      });
      expect(r.zeilen(), [
        _wohngeld,
        'Läuft bis 31.12.2027',
        '01.01.2027 bis 31.12.2027 · 180,00 € im Monat',
        'Beantragt am 05.11.2026 · Bescheid vom 01.12.2026',
        _altesRecht,
        _fristenJahr,
        'Einnahme im Jahresplan: Wohngeld',
        'Notiz: Wohngeldstelle, Zimmer 12',
      ]);
      expect(chips(tester).single.$1, StatusTyp.positiv);
      expect(find.text('Bearbeiten …'), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
      await r.beende();
    });

    testWidgets('ohne Betrag; 0 € ist ein Betrag', (tester) async {
      final r = await karte(tester, (r) async {
        await r.jahr2027(betrag: null, bescheid: tag(2027, 1, 1));
        await r.jahr2027(art: 'kinderzuschlag', betrag: 0);
      });
      expect(r.zeilen(), [
        _wohngeld,
        'Läuft bis 31.12.2027',
        '01.01.2027 bis 31.12.2027 · Betrag nicht eingetragen',
        'Bescheid vom 01.01.2027',
        _fristenJahr,
        'Kinderzuschlag',
        'Läuft bis 31.12.2027',
        '01.01.2027 bis 31.12.2027 · 0,00 € im Monat',
        'Neuer Antrag: Erinnerung am 01.12.2027, für einen Anschluss ohne Lücke spätestens am '
            '31.01.2028.',
      ]);
      await r.beende();
    });

    testWidgets('nur beantragt, kein Zeitraum, nicht vollständig, unbekannt', (tester) async {
      final r = await karte(tester, (r) async {
        await r.bewilligung(art: 'bafoeg', von: tag(2027, 1, 1), bis: tag(2027, 12, 31),
            betrag: 90, beantragt: tag(2026, 11, 5), bescheid: tag(2026, 12, 1), notiz: 'Petra');
        await r.bewilligung(von: tag(2027, 7, 1), betrag: 50, bescheid: tag(2027, 3, 1));
        await r.bewilligung(bescheid: tag(2026, 12, 1), notiz: 'abgelehnt, Einkommen zu hoch');
        await r.bewilligung(art: 'kinderzuschlag', beantragt: tag(2026, 11, 20));
      });
      expect(r.zeilen(), [
        'Kinderzuschlag',
        'Beantragt',
        'Beantragt am 20.11.2026',
        'Kommt der Bescheid, trag ihn hier mit „Bearbeiten …“ ein.',
        _wohngeld,
        'Nicht vollständig',
        'Beginn oder Ende fehlt oder passt nicht zusammen. Trag beide Tage aus dem Bescheid ein.',
        'Bescheid vom 01.03.2027',
        _wohngeld,
        'Kein Zeitraum',
        'Bescheid vom 01.12.2026',
        'Notiz: abgelehnt, Einkommen zu hoch',
        'Unbekannte Leistung',
        'Unbekannt',
        '01.01.2027 bis 31.12.2027 · 90,00 € im Monat',
        'Beantragt am 05.11.2026 · Bescheid vom 01.12.2026',
        'Notiz: Petra',
      ]);
      expect([for (final (typ, _) in chips(tester)) typ],
          [StatusTyp.info, StatusTyp.warnung, StatusTyp.neutral, StatusTyp.neutral]);
      // Eine unbekannte Leistung lässt sich nur löschen.
      expect(find.text('Bearbeiten …'), findsNWidgets(3));
      for (var i = 0; i < 4; i++) {
        await r.tippe(find.byTooltip('Weitere Aktionen').at(i));
        expect(find.text('Folgebescheid eintragen …'), findsNothing);
        expect(find.text('Löschen …'), findsOneWidget);
        await r.taste(LogicalKeyboardKey.escape);
      }
      await r.beende();
    });
  });

  testWidgets('unbekannt mit nur einem Tag: Die Karte bittet nicht, ihn zu ergänzen',
      (tester) async {
    final r = await karte(
        tester, (r) => r.bewilligung(art: 'bafoeg', von: tag(2027, 1, 1), betrag: 90));
    expect(r.zeilen(), ['Unbekannte Leistung', 'Unbekannt']);
    await r.beende();
  });

  group('Fristen', () {
    Future<void> saetze(
      WidgetTester tester,
      String art,
      DateTime bis,
      Map<DateTime, String> erwartet, {
      Future<void> Function(Kartenrahmen r)? danach,
    }) async {
      final r = await karte(
        tester,
        (r) => r.bewilligung(art: art, von: tag(2027, 1, 1), bis: bis),
        stichtag: tag(2027, 1, 15),
      );
      for (final MapEntry(key: am, value: satz) in erwartet.entries) {
        await r.setzeStichtag(am);
        // Name, Chip und Zeitraum, dann nur noch dieser Satz.
        expect(r.zeilen().sublist(3), [satz], reason: '$am');
      }
      await danach?.call(r);
      await r.beende();
    }

    testWidgets('Wohngeld', (tester) async {
      const vorher = '$_rat. Erinnerung am 01.05.2027, für einen Anschluss ohne Lücke '
          'spätestens am 31.07.2027.';
      const danach = '$_rat, für einen Anschluss ohne Lücke spätestens am 31.07.2027.';
      const vorbei = 'Neuer Antrag: Für einen Anschluss ohne Lücke war der 31.07.2027 der letzte '
          'Tag. Frag im Zweifel bei der Behörde nach.';
      await saetze(tester, 'wohngeld', tag(2027, 6, 30), {
        tag(2027, 5, 1): vorher,
        tag(2027, 5, 2): danach,
        tag(2027, 7, 31): danach,
        tag(2027, 8, 1): vorbei,
        tag(2027, 8, 30): vorbei,
      }, danach: (r) async {
        expect(chips(tester), [(StatusTyp.neutral, 'Abgelaufen am 30.06.2027')]);
        await r.setzeStichtag(tag(2027, 8, 31));
        expect(r.texte().last, 'Keine aktuelle Bewilligung – frühere sind ausgeblendet.');
        await r.tippeText('Frühere anzeigen (1)');
        expect(r.zeilen(), [
          _wohngeld,
          'Abgelaufen am 30.06.2027',
          '01.01.2027 bis 30.06.2027 · Betrag nicht eingetragen',
        ]);
      });
    });

    testWidgets('Kinderzuschlag', (tester) async {
      await saetze(tester, 'kinderzuschlag', tag(2027, 8, 31), {
        tag(2027, 8, 1): 'Neuer Antrag: Erinnerung am 01.08.2027, für einen Anschluss ohne Lücke '
            'spätestens am 30.09.2027.',
        tag(2027, 8, 2):
            'Neuer Antrag: für einen Anschluss ohne Lücke spätestens am 30.09.2027.',
        tag(2027, 10, 1): 'Neuer Antrag: Für einen Anschluss ohne Lücke war der 30.09.2027 der '
            'letzte Tag. Frag im Zweifel bei der Behörde nach.',
      });
    });

    testWidgets('Grundsicherungsgeld', (tester) async {
      await saetze(tester, 'grundsicherungsgeld', tag(2027, 3, 31), {
        tag(2027, 2, 1): 'Neuer Antrag: Erinnerung am 01.02.2027, für einen Anschluss ohne Lücke '
            'spätestens am 30.04.2027.',
        tag(2027, 2, 2):
            'Neuer Antrag: für einen Anschluss ohne Lücke spätestens am 30.04.2027.',
      }, danach: (r) async {
        expect(r.zeilen().first, 'Grundsicherungsgeld (früher Bürgergeld)');
      });
    });

    testWidgets('Grundsicherung im Alter nennt keinen spätesten Tag', (tester) async {
      const danach = 'Kläre mit dem Sozialamt, ob du einen neuen Antrag stellen musst.';
      await saetze(tester, 'grundsicherung_alter', tag(2027, 12, 31), {
        tag(2027, 11, 1): 'Erinnerung am 01.11.2027: Kläre vor Ablauf mit dem Sozialamt, ob du '
            'einen neuen Antrag stellen musst.',
        tag(2027, 11, 2): danach,
        tag(2028, 1, 30): danach,
      });
    });

    testWidgets('ein Haken ersetzt sie, sein Zurücknehmen bringt sie wieder', (tester) async {
      late int id;
      final r = await karte(tester, (r) async {
        id = await r.jahr2027();
        final alter = await r.jahr2027(art: 'grundsicherung_alter');
        await r.haken(alter, tag(2027, 12, 31));
      });
      expect(r.zeilen()[3], _fristenJahr);
      expect(r.zeilen().last, 'Mit dem Sozialamt klären: als erledigt abgehakt.');
      await r.haken(id, tag(2027, 12, 31));
      await tester.pumpAndSettle();
      expect(r.zeilen()[3], 'Neuer Antrag: als erledigt abgehakt.');
      await r.db.delete(r.db.erledigteTermine).go();
      await tester.pumpAndSettle();
      expect(r.zeilen()[3], _fristenJahr);
      await r.beende();
    });

    testWidgets('ohne lesbare Haken stehen sie da', (tester) async {
      final r = Kartenrahmen(tester);
      await r.starte(
        vorbereiten: (r) async => r.haken(await r.jahr2027(), tag(2027, 12, 31)),
        ueberschreiben: [erledigteTermineProvider.overrideWith((_) => Stream.error('kaputt'))],
      );
      expect(r.zeilen()[3], _fristenJahr);
      await r.beende();
    });

    testWidgets('ein eingetragener neuer Antrag ersetzt sie', (tester) async {
      final r = await karte(tester, stichtag: tag(2027, 6, 15), (r) async {
        await r.bewilligung(von: tag(2027, 1, 1), bis: tag(2027, 6, 30));
        await r.bewilligung(beantragt: tag(2027, 6, 10));
      });
      expect(r.zeilen(), [
        _wohngeld,
        'Läuft bis 30.06.2027',
        '01.01.2027 bis 30.06.2027 · Betrag nicht eingetragen',
        'Neuer Antrag: beantragt am 10.06.2027.',
        _wohngeld,
        'Beantragt',
        'Beantragt am 10.06.2027',
        'Kommt der Bescheid, trag ihn hier mit „Bearbeiten …“ ein.',
      ]);
      await r.beende();
    });
  });

  group('Folgebescheid', () {
    testWidgets('eingetragen: künftig neben dem laufenden', (tester) async {
      final r = await karte(tester, stichtag: tag(2027, 6, 15), (r) async {
        final e = await r.einnahme();
        await r.bewilligung(
            von: tag(2027, 1, 1), bis: tag(2027, 6, 30), betrag: 180, einnahmeId: e);
        await r.bewilligung(
            von: tag(2027, 7, 1), bis: tag(2028, 6, 30), betrag: 210, einnahmeId: e);
      });
      expect(r.zeilen(), [
        _wohngeld,
        'Läuft bis 30.06.2027',
        '01.01.2027 bis 30.06.2027 · 180,00 € im Monat',
        'Der Folgebescheid ist eingetragen.',
        'Einnahme im Jahresplan: Wohngeld',
        _wohngeld,
        'Bewilligt ab 01.07.2027',
        '01.07.2027 bis 30.06.2028 · 210,00 € im Monat',
        '$_rat. Erinnerung am 01.05.2028, für einen Anschluss ohne Lücke spätestens am '
            '31.07.2028.',
        'Einnahme im Jahresplan: Wohngeld',
        'Bewilligt sind ab 01.07.2027 210,00 € im Monat, in den Einnahmen stehen dann 180,00 €.',
      ]);
      expect(chips(tester)[1].$1, StatusTyp.info);
      // Der Eintrag im Menü fehlt nur, wo der Folgebescheid schon da ist.
      await r.tippe(find.byTooltip('Weitere Aktionen').first);
      expect(find.text('Folgebescheid eintragen …'), findsNothing);
      await r.taste(LogicalKeyboardKey.escape);
      await r.tippe(find.byTooltip('Weitere Aktionen').last);
      expect(find.text('Folgebescheid eintragen …'), findsOneWidget);
      await r.taste(LogicalKeyboardKey.escape);
      await r.beende();
    });

    const unklar = 'Zu einem der Bescheide bis 31.12.2027 ist ein Folgebescheid eingetragen.';
    const offen = '$_rat, für einen Anschluss ohne Lücke spätestens am 31.01.2028.';

    testWidgets('aus dem Menü der zweiten von zwei gleich endenden, mit Einnahmen',
        (tester) async {
      final r = await karte(tester, stichtag: tag(2027, 12, 15), (r) async {
        await r.jahr2027(einnahmeId: await r.einnahme(name: 'Wohngeld Markus'));
        await r.jahr2027(einnahmeId: await r.einnahme(name: 'Wohngeld Petra'));
      });
      await r.menue('Folgebescheid eintragen …', nummer: 1);
      await tester.enterText(find.widgetWithText(TextFormField, 'Bewilligt bis'), '31.12.2028');
      await r.tippeText('Speichern');
      expect(r.zeilen()[3], offen);
      expect(r.zeilen()[4], 'Einnahme im Jahresplan: Wohngeld Markus');
      expect(r.zeilen()[8], 'Der Folgebescheid ist eingetragen.');
      expect(r.zeilen()[9], 'Einnahme im Jahresplan: Wohngeld Petra');
      expect(find.text(unklar), findsNothing);
      await r.beende();
    });

    testWidgets('ohne Einnahmen ist unklar, zu welcher er gehört', (tester) async {
      final r = await karte(tester, stichtag: tag(2027, 12, 15), (r) async {
        await r.jahr2027();
        await r.jahr2027(betrag: 90);
      });
      await r.menue('Folgebescheid eintragen …', nummer: 1);
      await tester.enterText(find.widgetWithText(TextFormField, 'Bewilligt bis'), '31.12.2028');
      await r.tippeText('Speichern');
      expect(r.zeilen().sublist(0, 9), [
        _wohngeld,
        'Läuft bis 31.12.2027',
        '01.01.2027 bis 31.12.2027 · 180,00 € im Monat',
        unklar,
        _wohngeld,
        'Läuft bis 31.12.2027',
        '01.01.2027 bis 31.12.2027 · 90,00 € im Monat',
        unklar,
        offen,
      ]);
      await r.beende();
    });

    testWidgets('unklar: Nach der Rückschau steht dazu nichts mehr da', (tester) async {
      final r = await karte(tester, stichtag: tag(2028, 3, 1), (r) async {
        await r.jahr2027();
        await r.jahr2027(betrag: 90);
        await r.bewilligung(von: tag(2028, 1, 1), bis: tag(2028, 12, 31));
      });
      expect(find.text(unklar), findsNWidgets(2));
      await r.setzeStichtag(tag(2028, 3, 2));
      await r.tippeText('Frühere anzeigen (2)');
      expect(r.zeilen().skip(4), [
        _wohngeld,
        'Abgelaufen am 31.12.2027',
        '01.01.2027 bis 31.12.2027 · 180,00 € im Monat',
        _wohngeld,
        'Abgelaufen am 31.12.2027',
        '01.01.2027 bis 31.12.2027 · 90,00 € im Monat',
      ]);
      await r.beende();
    });
  });

  group('Einnahme', () {
    testWidgets('zwei Hinweise mit Achtung-Zeichen; nach ihrem Ende nur noch einer',
        (tester) async {
      final r = await karte(tester, (r) async {
        await r.jahr2027(betrag: 210, einnahmeId: await r.einnahme(ende: tag(2027, 10, 31)));
      });
      expect(r.zeilen().sublist(4), [
        'Einnahme im Jahresplan: Wohngeld',
        'Bewilligt sind 210,00 € im Monat, in den Einnahmen stehen 180,00 €.',
        'Die Einnahme endet schon am 31.10.2027, bewilligt ist bis 31.12.2027.',
      ]);
      final zeichen = tester.widgetList<Icon>(find.byIcon(Icons.warning_amber_rounded));
      expect(zeichen, hasLength(2));
      expect(zeichen.first.color, AppFarben.statusWarnung);
      await r.setzeStichtag(tag(2027, 11, 10));
      expect(r.zeilen().sublist(5),
          ['Die Einnahme endete am 31.10.2027, bewilligt ist bis 31.12.2027.']);
      await r.beende();
    });

    testWidgets('zwei Bescheide zu einer: der gemeinsame Satz steht am ersten', (tester) async {
      final r = await karte(tester, (r) async {
        final e = await r.einnahme();
        await r.jahr2027(einnahmeId: e);
        await r.jahr2027(betrag: 90, einnahmeId: e);
      });
      expect(r.zeilen()[5],
          'Zusammen bewilligt sind 270,00 € im Monat, in den Einnahmen stehen 180,00 €.');
      expect(find.textContaining('Zusammen bewilligt'), findsOneWidget);
      await r.beende();
    });

    testWidgets('gibt es sie nicht mehr, steht das ruhig da', (tester) async {
      final r = await karte(tester, (r) => r.jahr2027(einnahmeId: 99));
      expect(r.zeilen().last, 'Die verknüpfte Einnahme gibt es nicht mehr.');
      expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
      await r.beende();
    });

    testWidgets('nicht lesbar: ein Satz vor der Fußzeile, eintragen geht', (tester) async {
      final r = Kartenrahmen(tester);
      await r.starte(
        vorbereiten: (r) async {
          await r.jahr2027(einnahmeId: 99);
          await r.jahr2027(art: 'kinderzuschlag', einnahmeId: 99);
        },
        ueberschreiben: [
          postenzeilenProvider(Postenart.einnahme).overrideWith((_) => Stream.error('kaputt')),
        ],
      );
      const satz = 'Die Einnahmen ließen sich nicht lesen. Der Vergleich mit dem Jahresplan '
          'fehlt deshalb.';
      expect(r.zeilen().last, satz);
      expect(find.text(satz), findsOneWidget);
      expect(find.text('Die verknüpfte Einnahme gibt es nicht mehr.'), findsNothing);
      expect(knopfFrei(tester), isTrue);
      await r.beende();
    });
  });

  testWidgets('Frühere: ausgeblendet, eingeblendet, wieder ausgeblendet', (tester) async {
    final r = await karte(tester, stichtag: tag(2027, 9, 15), (r) async {
      await r.bewilligung(von: tag(2027, 1, 1), bis: tag(2027, 6, 30), betrag: 180);
      await r.bewilligung(beantragt: tag(2027, 6, 10));
      await r.bewilligung(von: tag(2027, 7, 1), bis: tag(2028, 6, 30), betrag: 180);
    });
    final aktuell = [
      _wohngeld,
      'Läuft bis 30.06.2028',
      '01.07.2027 bis 30.06.2028 · 180,00 € im Monat',
      '$_rat. Erinnerung am 01.05.2028, für einen Anschluss ohne Lücke spätestens am 31.07.2028.',
    ];
    expect(r.zeilen(), aktuell);
    await r.tippeText('Frühere anzeigen (2)');
    expect(r.zeilen(), [
      ...aktuell,
      _wohngeld,
      'Beantragt',
      'Beantragt am 10.06.2027',
      _wohngeld,
      'Abgelaufen am 30.06.2027',
      '01.01.2027 bis 30.06.2027 · 180,00 € im Monat',
      'Der Folgebescheid ist eingetragen.',
    ]);
    // Ein erledigter Antrag tritt auch in der Farbe zurück.
    expect(chips(tester)[1], (StatusTyp.neutral, 'Beantragt'));
    await r.tippeText('Frühere ausblenden');
    expect(r.zeilen(), aktuell);
    await r.beende();
  });

  group('Bedienung', () {
    testWidgets('ein Doppelklick öffnet einen Dialog', (tester) async {
      final r = await karte(tester, (_) async {});
      // Zweimal, bevor ein Bild den Dialog zeigt.
      final knopf = tester.widget<ButtonStyleButton>(find.ancestor(
        of: find.text(eintragen),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ));
      knopf.onPressed!();
      knopf.onPressed!();
      await tester.pumpAndSettle();
      expect(find.byType(Dialog, skipOffstage: false), findsOneWidget);
      await r.tippeText('Abbrechen');
      expect(find.byType(Dialog, skipOffstage: false), findsNothing);
      // Danach geht er wieder auf.
      await r.tippeText(eintragen);
      expect(find.byType(Dialog), findsOneWidget);
      await r.taste(LogicalKeyboardKey.escape);
      await r.beende();
    });

    testWidgets('der Fokus kehrt zurück, eine gehaltene Taste öffnet nichts', (tester) async {
      final r = await karte(tester, (r) => r.jahr2027());
      await r.taste(LogicalKeyboardKey.tab);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await r.taste(LogicalKeyboardKey.escape);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      await r.taste(LogicalKeyboardKey.enter);
      expect(find.text('Bewilligung eintragen'), findsOneWidget);
      await r.taste(LogicalKeyboardKey.escape);

      // Weiter in der Reihenfolge: „Bearbeiten …“, dann das Menü.
      await r.taste(LogicalKeyboardKey.tab);
      await r.taste(LogicalKeyboardKey.enter);
      expect(find.text('Bewilligung bearbeiten'), findsOneWidget);
      await r.taste(LogicalKeyboardKey.escape);
      await r.taste(LogicalKeyboardKey.tab);
      await r.taste(LogicalKeyboardKey.enter);
      await r.taste(LogicalKeyboardKey.enter);
      expect(find.text('Folgebescheid eintragen'), findsOneWidget);
      await r.taste(LogicalKeyboardKey.escape);
      final fokus = FocusManager.instance.primaryFocus!.context!
          .findAncestorWidgetOfExactType<IconButton>();
      expect(fokus?.tooltip, 'Weitere Aktionen');
      await r.beende();
    });

    testWidgets('das Menü nennt beim Vorlesen die Leistung', (tester) async {
      final vorlesen = tester.ensureSemantics();
      final r = await karte(tester, (r) => r.jahr2027());
      expect(find.bySemanticsLabel(RegExp('Weitere Aktionen für $_wohngeld')), findsOneWidget);
      vorlesen.dispose();
      await r.beende();
    });

    testWidgets('gibt es den Eintrag nicht mehr, sagt das eine Meldung', (tester) async {
      const weg = Bewilligung(id: 7, artText: 'wohngeld');
      final strom = StreamController<List<Bewilligung>>();
      addTearDown(() => unawaited(strom.close()));
      final r = Kartenrahmen(tester);
      await r.starte(
        ueberschreiben: [bewilligungenProvider.overrideWith((_) => strom.stream)],
        warte: false,
      );
      strom.add(const [weg]);
      await tester.pumpAndSettle();
      final knopf = tester.widget<TextButton>(find.widgetWithText(TextButton, 'Bearbeiten …'));
      strom.add(const []);
      await tester.pumpAndSettle();
      knopf.onPressed!();
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Die Bewilligung gibt es nicht mehr.'), findsOneWidget);
      await r.beende();
    });
  });

  group('Kleines Fenster', () {
    const einnahme = 'Grundsicherung im Alter für Markus und Petra, Überweisung vom Sozialamt '
        'zum Monatsende auf das gemeinsame Konto';
    const notiz = 'gilt für Markus und Petra, Unterlagen zu Miete und Heizung liegen im Ordner, '
        'nächster Termin im Sozialamt nach Vereinbarung, Zimmer 12';

    Future<Kartenrahmen> lang(WidgetTester tester, {double schrift = 1}) async {
      final r = Kartenrahmen(tester);
      await r.starte(
        fenster: const Size(1100, 700),
        kartenbreite: 788,
        schrift: schrift,
        vorbereiten: (r) async {
          await r.jahr2027(
            art: 'grundsicherung_alter',
            betrag: 210,
            einnahmeId: await r.einnahme(name: einnahme),
            notiz: notiz,
          );
          await r.bewilligung(bescheid: tag(2025, 1, 1));
        },
      );
      expect(tester.takeException(), isNull);
      return r;
    }

    void ganzDa(WidgetTester tester) {
      final karte = tester.getRect(find.byType(Bewilligungskarte));
      for (final ziel in [
        find.byType(StatusChip).first,
        find.text('Bearbeiten …').first,
        find.byTooltip('Weitere Aktionen').first,
        find.text(eintragen),
        find.text('Frühere anzeigen (1)'),
      ]) {
        final r = tester.getRect(ziel);
        expect(r.left >= karte.left && r.right <= karte.right, isTrue, reason: '$ziel');
      }
      final chip = tester.renderObject<RenderParagraph>(find.descendant(
        of: find.text('Läuft bis 31.12.2027'),
        matching: find.byType(RichText),
      ));
      expect(chip.didExceedMaxLines, isFalse);
    }

    bool gekuerzt(WidgetTester tester, String text) => tester
        .renderObject<RenderParagraph>(
            find.descendant(of: find.text(text), matching: find.byType(RichText)))
        .didExceedMaxLines;

    testWidgets('lange Namen enden mit „…“ und stehen ganz im Tooltip', (tester) async {
      final r = await lang(tester);
      ganzDa(tester);
      expect(gekuerzt(tester, _alter), isFalse);
      for (final satz in ['Einnahme im Jahresplan: $einnahme', 'Notiz: $notiz']) {
        expect(gekuerzt(tester, satz), isTrue);
        expect(tooltipMit(satz), findsOneWidget);
        // Vorgelesen wird er schon ganz, nicht noch einmal als Tooltip.
        expect(vorgeleseneTooltips(tester), isNot(contains(contains(satz))));
      }
      expect(vorgeleseneTooltips(tester), isNot(contains(contains(_alter))));
      await r.beende();
    });

    testWidgets('mit anderthalbfacher Schrift läuft nichts über', (tester) async {
      final r = await lang(tester, schrift: 1.5);
      ganzDa(tester);
      expect(gekuerzt(tester, _alter), isTrue);
      expect(tooltipMit(_alter), findsOneWidget);
      await r.beende();
    });
  });

  group('Löschen aus dem Menü', () {
    Future<String> frage(WidgetTester tester) async {
      expect(find.text('Bewilligung löschen?'), findsOneWidget);
      final dialog = find.byType(AlertDialog);
      return tester
          .widgetList<Text>(find.descendant(of: dialog, matching: find.byType(Text)))
          .elementAt(1)
          .data!;
    }

    testWidgets('mit Zeitraum und Einnahme; danach steht die Meldung da', (tester) async {
      final r = await karte(tester, (r) async {
        await r.jahr2027(einnahmeId: await r.einnahme());
      });
      await r.menue('Löschen …');
      expect(
        await frage(tester),
        '$_wohngeld vom 01.01.2027 bis 31.12.2027 wird gelöscht. Die Erinnerung zu dieser '
        'Bewilligung entfällt. Die Einnahme im Jahresplan bleibt.',
      );
      await r.tippeText('Abbrechen');
      expect(await r.gespeichert(), hasLength(1));
      await r.menue('Löschen …');
      await r.tippeText('Löschen');
      expect(find.text('Bewilligung gelöscht.'), findsOneWidget);
      expect(await r.gespeichert(), isEmpty);
      expect(await tester.runAsync(() => r.db.select(r.db.einnahmen).get()), hasLength(1));
      await r.beende();
    });

    testWidgets('ohne Zeitraum und bei unbekannter Leistung', (tester) async {
      final r = await karte(tester, (r) async {
        await r.bewilligung(art: 'kinderzuschlag', beantragt: tag(2026, 11, 20), einnahmeId: 99);
        await r.jahr2027(art: 'bafoeg');
      });
      await r.menue('Löschen …');
      expect(await frage(tester), 'Der Eintrag zu Kinderzuschlag wird gelöscht.');
      await r.tippeText('Abbrechen');
      await r.menue('Löschen …', nummer: 1);
      expect(await frage(tester),
          'Der Eintrag zu einer Leistung, die diese Version nicht kennt, wird gelöscht.');
      await r.tippeText('Löschen');
      expect((await r.gespeichert()).single.artText, 'kinderzuschlag');
      await r.beende();
    });

    testWidgets('als Folgebescheid: die Erinnerung davor kommt wieder', (tester) async {
      late int erste;
      final r = await karte(tester, stichtag: tag(2027, 6, 15), (r) async {
        erste = await r.bewilligung(von: tag(2027, 1, 1), bis: tag(2027, 6, 30));
        await r.bewilligung(
          von: tag(2027, 7, 1),
          bis: tag(2028, 6, 30),
          einnahmeId: await r.einnahme(),
        );
      });
      const anfang = '$_wohngeld vom 01.07.2027 bis 30.06.2028 wird gelöscht. Die Erinnerung zu '
          'dieser Bewilligung entfällt. Die Einnahme im Jahresplan bleibt.';
      const wieder = 'Die Erinnerung zum Bescheid davor kommt wieder.';
      await r.menue('Löschen …', nummer: 1);
      expect(await frage(tester), '$anfang $wieder');
      await r.tippeText('Abbrechen');
      // Die erste selbst hat keine Erinnerung mehr.
      await r.menue('Löschen …');
      expect(await frage(tester), '$_wohngeld vom 01.01.2027 bis 30.06.2027 wird gelöscht.');
      await r.tippeText('Abbrechen');
      // Ist sie abgehakt, kommt nichts wieder.
      await r.haken(erste, tag(2027, 6, 30));
      await tester.pumpAndSettle();
      await r.menue('Löschen …', nummer: 1);
      expect(await frage(tester), anfang);
      await r.tippeText('Abbrechen');
      await r.beende();
    });

    testWidgets('abgehakt oder nach der Rückschau entfällt keine Erinnerung', (tester) async {
      late int id;
      final r = await karte(tester, stichtag: tag(2027, 8, 30), (r) async {
        id = await r.bewilligung(von: tag(2027, 1, 1), bis: tag(2027, 6, 30));
      });
      const satz = '$_wohngeld vom 01.01.2027 bis 30.06.2027 wird gelöscht.';
      await r.menue('Löschen …');
      expect(await frage(tester), '$satz Die Erinnerung zu dieser Bewilligung entfällt.');
      await r.tippeText('Abbrechen');
      await r.setzeStichtag(tag(2027, 8, 31));
      await r.tippeText('Frühere anzeigen (1)');
      await r.menue('Löschen …');
      expect(await frage(tester), satz);
      await r.tippeText('Abbrechen');
      await r.setzeStichtag(tag(2027, 6, 1));
      await r.haken(id, tag(2027, 6, 30));
      await tester.pumpAndSettle();
      await r.menue('Löschen …');
      expect(await frage(tester), satz);
      await r.tippeText('Abbrechen');
      await r.beende();
    });

    testWidgets('ein Doppelklick fragt und löscht einmal', (tester) async {
      final r = Kartenrahmen(tester);
      late final Testrepository repo;
      await r.starte(
        vorbereiten: (r) async {
          repo = Testrepository(r.db);
          await r.jahr2027();
          await r.jahr2027(art: 'kinderzuschlag');
        },
        ueberschreiben: [
          bewilligungenRepositoryProvider.overrideWith((_) => repo),
        ],
      );
      await r.tippe(find.byTooltip('Weitere Aktionen').first);
      final eintrag = tester
          .widget<MenuItemButton>(find.widgetWithText(MenuItemButton, 'Löschen …'))
          .onPressed!;
      eintrag();
      eintrag();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog, skipOffstage: false), findsOneWidget);
      await r.tippeDoppelt(find.text('Löschen'));
      expect(find.byType(AlertDialog, skipOffstage: false), findsNothing);
      expect(find.text(titel), findsOneWidget);
      expect(repo.loeschungen, 1);
      expect((await r.gespeichert()).single.artText, 'kinderzuschlag');
      await r.beende();
    });

    testWidgets('sind die Bewilligungen nicht mehr lesbar, sagt das eine Meldung',
        (tester) async {
      final strom = StreamController<List<Bewilligung>>();
      addTearDown(() => unawaited(strom.close()));
      final r = Kartenrahmen(tester);
      await r.starte(
        ueberschreiben: [bewilligungenProvider.overrideWith((_) => strom.stream)],
        warte: false,
      );
      strom.add(const [Bewilligung(id: 7, artText: 'wohngeld')]);
      await tester.pumpAndSettle();
      await r.tippe(find.byTooltip('Weitere Aktionen'));
      final eintrag =
          tester.widget<MenuItemButton>(find.widgetWithText(MenuItemButton, 'Löschen …'));
      strom.addError('database is locked');
      await tester.pumpAndSettle();
      eintrag.onPressed!();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching:
              find.text('Die Bewilligungen ließen sich nicht lesen. (database is locked)'),
        ),
        findsOneWidget,
      );
      await r.beende();
    });

    testWidgets('scheitert es, steht das als Meldung da', (tester) async {
      final r = Kartenrahmen(tester);
      late final Testrepository repo;
      await r.starte(
        vorbereiten: (r) async {
          repo = Testrepository(r.db)..fehler = 'database is locked';
          await r.jahr2027();
        },
        ueberschreiben: [
          bewilligungenRepositoryProvider.overrideWith((_) => repo),
        ],
      );
      await r.menue('Löschen …');
      await r.tippeText('Löschen');
      expect(find.text('Die Bewilligung ließ sich nicht löschen. (database is locked)'),
          findsOneWidget);
      expect(find.text(_wohngeld), findsOneWidget);
      repo.fehler = const BewilligungFehlt();
      await r.menue('Löschen …');
      await r.tippeText('Löschen');
      expect(find.text('Die Bewilligung gibt es nicht mehr.'), findsOneWidget);
      await r.beende();
    });
  });
}
