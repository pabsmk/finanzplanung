import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart' show datenbankProvider;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/posten_repository.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/posten/posten_anbieter.dart' show postenRepositoryProvider;
import 'package:finanzplanung/ui/widgets/dialograhmen.dart';
import 'package:finanzplanung/ui/widgets/verlaufskarte.dart';
import 'package:finanzplanung/ui/widgets/verlaufstexte.dart';
import 'package:finanzplanung/ui/widgets/zweizeilig.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'dashboard_hilfen.dart';
import 'mappe_daten.dart';
import 'test_app.dart';

Future<void> _oeffnePosten(WidgetTester tester) async {
  await tester.tap(find.text('Einnahmen & Ausgaben'));
  await tester.pumpAndSettle();
}

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

/// Lässt nur das Zählen der Verweise scheitern.
class _OhneZaehlung extends PostenRepository {
  _OhneZaehlung(super.db);

  @override
  Future<int> anzahlVerweise(Postenart art, int id) async => throw StateError('nicht lesbar');
}

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

const _altersrente = 'Altersrente Petra (netto vor Steuer)';

/// Die Mappe und dazu eine Rentenzahlung im November, die 40,65 € über dem
/// Plan von 1.086,86 € liegt.
Future<void> _mappeMitRenteneingang(AppDatenbank db) async {
  await ladeMappe(db);
  await db.into(db.buchungen).insert(BuchungenCompanion.insert(
        datum: DateTime.utc(2026, 11, 30),
        beschreibung: 'Rente Petra',
        kategorie: 'Rente',
        typ: buchungstypEinnahme,
        betrag: 1127.51,
      ));
}

/// Die id der Einnahme [bezeichnung].
Future<int> _einnahmeId(AppDatenbank db, String bezeichnung) async =>
    (await (db.select(db.einnahmen)..where((e) => e.bezeichnung.equals(bezeichnung)))
            .getSingle())
        .id;

/// Schreibt der Einnahme [bezeichnung] eine Betragsänderung direkt in die
/// Datenbank.
Future<void> _einnahmestand(
  AppDatenbank db,
  String bezeichnung,
  DateTime ab,
  double betrag,
) async {
  final id = await _einnahmeId(db, bezeichnung);
  await db.into(db.einnahmenstaende).insert(
        EinnahmenstaendeCompanion.insert(einnahmeId: id, gueltigAb: ab, betrag: betrag),
      );
}

/// Die Betragsänderungen der Einnahme [bezeichnung] als (Tag, Betrag).
Future<List<(DateTime, double)>> _einnahmestaende(AppDatenbank db, String bezeichnung) async {
  final id = await _einnahmeId(db, bezeichnung);
  return [
    for (final s in await (db.select(db.einnahmenstaende)
          ..where((s) => s.einnahmeId.equals(id)))
        .get())
      (s.gueltigAb, s.betrag),
  ];
}

/// Die Mappe und dazu eine Betragsänderung des Kindergelds ab Februar 2027.
Future<void> _mappeMitKindergeldstand(AppDatenbank db) async {
  await ladeMappe(db);
  await _einnahmestand(db, 'Kindergeld', DateTime.utc(2027, 2, 1), 255);
}

/// Öffnet den Postendialog von [posten] aus der Liste.
Future<void> _bearbeite(WidgetTester tester, String posten) async {
  await _oeffnePosten(tester);
  await _tippe(tester, find.text(posten));
}

/// [text] in der Verlaufskarte.
Finder _inKarte(String text) =>
    find.descendant(of: find.byType(Verlaufskarte), matching: find.text(text));

const _nebenaktion = 'Betrag ändern ab …';
const _sperrsatz = erstSpeichernText;

/// Ob die Nebenaktion des Postendialogs sich wählen lässt.
bool _nebenaktionFrei(WidgetTester tester) =>
    tester.widget<TextButton>(find.widgetWithText(TextButton, _nebenaktion)).onPressed != null;

/// Die Mappe und dazu die Miete im Dezember, 30 € über dem Plan von 1.150 €.
Future<void> Function(AppDatenbank) _mappeMitMieteDezember({
  String beschreibung = 'Miete Dezember',
}) =>
    (db) async {
      await ladeMappe(db);
      await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 12, 1),
            beschreibung: beschreibung,
            kategorie: 'Wohnen',
            typ: buchungstypAusgabe,
            betrag: 1180,
          ));
    };

/// Öffnet „Einnahmen & Ausgaben“ im Reiter „Ausgaben“.
Future<void> _oeffneAusgaben(WidgetTester tester) async {
  await _oeffnePosten(tester);
  await _tippe(tester, find.textContaining('Ausgaben · '));
}

/// Farbe des Texts [finder].
Color? _farbe(WidgetTester tester, Finder finder) => tester.widget<Text>(finder).style?.color;

void main() {
  testWidgets('Kopfzeile zeigt die Monatssummen der Finanzmappe', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffnePosten(tester);

    // Einnahmen im Dezember laut Jahresplan, laufende Ausgaben laut Dashboard.
    expect(find.textContaining('Einnahmen 6.664,19'), findsOneWidget);
    expect(find.textContaining('laufende Ausgaben 3.295,36'), findsOneWidget);
    expect(find.text('Einnahmen · 8'), findsOneWidget);
    expect(find.text('Ausgaben · 14'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Einnahmen zeigen Monatswert, Zeitraum und Status', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffnePosten(tester);

    // Jährliches Weihnachtsgeld von 1.400 € zählt mit 116,67 € im Monat.
    expect(find.text('Weihnachtsgeld (netto)'), findsOneWidget);
    expect(find.textContaining('116,67'), findsOneWidget);
    // Der befristete Nebenjob ist seit Ende Juni beendet.
    expect(find.text('bis 30.06.2026'), findsOneWidget);
    expect(find.text('beendet'), findsOneWidget);
    expect(find.text('ab 01.06.2025'), findsOneWidget);
    // Die Spalte „Art“ gibt es nur bei Ausgaben.
    expect(find.text('Art'), findsNothing);

    await tester.tap(find.text('Nur aktive'));
    await tester.pumpAndSettle();
    expect(find.text('Nebenjob'), findsNothing);
    expect(find.text('Kindergeld'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('der Reiter Ausgaben zeigt die Kostenart, die Suche findet nach Kategorie',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffnePosten(tester);
    await tester.tap(find.text('Ausgaben · 14'));
    await tester.pumpAndSettle();

    expect(find.text('Art'), findsOneWidget);
    expect(find.text('Warmmiete'), findsOneWidget);
    expect(find.text('Variabel'), findsWidgets);
    expect(find.text('Neue Ausgabe'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'mobilität');
    await tester.pumpAndSettle();
    expect(find.text('Warmmiete'), findsNothing);
    expect(find.text('Tanken'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('eine neue jährliche Ausgabe zählt mit einem Zwölftel', (tester) async {
    await starteApp(tester);
    await _oeffnePosten(tester);
    expect(find.text('Noch keine Einnahmen'), findsOneWidget);
    await tester.tap(find.text('Ausgaben · 0'));
    await tester.pumpAndSettle();
    expect(find.text('Noch keine Ausgaben'), findsOneWidget);

    await tester.tap(find.text('Neue Ausgabe').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Pflichtfeld'), findsNWidgets(2)); // Bezeichnung und Kategorie
    expect(find.text('Betrag angeben, z. B. 120,00'), findsOneWidget);

    await tester.enterText(_feld('Bezeichnung'), 'Kfz-Steuer');
    await tester.enterText(_feld('Betrag'), '120');
    await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Kategorie'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mobilität').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Intervall'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('jährlich').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Monatswert 10,00'), findsOneWidget);
    expect(find.textContaining('zählt unbefristet'), findsOneWidget);

    // Ein Ende vor dem Beginn wird abgelehnt.
    await tester.enterText(_feld('Beginn (optional)'), '01.01.2027');
    await tester.enterText(_feld('Ende (optional)'), '31.12.2026');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Ende liegt vor dem Beginn'), findsOneWidget);

    await tester.enterText(_feld('Ende (optional)'), '');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Kfz-Steuer'), findsOneWidget);
    expect(find.text('Ausgaben · 1'), findsOneWidget);
    expect(find.text('ab 01.01.2027'), findsOneWidget);
    // Beginnt erst im nächsten Jahr: noch nicht in der Monatssumme.
    expect(find.text('ab 01/2027'), findsOneWidget);
    expect(find.textContaining('laufende Ausgaben 0,00'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('die Hilfe unter „Beginn (optional)“ folgt dem Intervall', (tester) async {
    const hilfe = 'Ein Tag, an dem schon gezahlt wurde, am besten die erste Zahlung – kein '
        'künftiger. Leer: übers Jahr verteilt.';
    await starteApp(tester);
    await _oeffnePosten(tester);
    await tester.tap(find.text('Ausgaben · 0'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Neue Ausgabe').first);
    await tester.pumpAndSettle();
    final intervall = find.widgetWithText(DropdownButtonFormField<String>, 'Intervall');

    Future<void> waehle(String wert) async {
      await tester.tap(intervall);
      await tester.pumpAndSettle();
      await tester.tap(find.text(wert).last);
      await tester.pumpAndSettle();
    }

    // Monatlich ist vorgewählt: kein Zahltag aus dem Beginn, keine Hilfe.
    expect(find.text(hilfe), findsNothing);
    await waehle('jährlich');
    expect(find.descendant(of: _feld('Beginn (optional)'), matching: find.text(hilfe)),
        findsOneWidget);
    // Im halb breiten Feld ganz zu lesen.
    expect(tester.renderObject<RenderParagraph>(find.text(hilfe)).didExceedMaxLines, isFalse);
    // Unter „Ende (optional)“ steht nichts.
    expect(find.descendant(of: _feld('Ende (optional)'), matching: find.text(hilfe)),
        findsNothing);

    await waehle('monatlich');
    expect(find.text(hilfe), findsNothing);
    for (final wert in ['vierteljährlich', 'halbjährlich']) {
      await waehle(wert);
      expect(find.text(hilfe), findsOneWidget, reason: wert);
    }
    await beendeApp(tester);
  });

  testWidgets('ein Posten lässt sich ändern und löschen', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffnePosten(tester);

    await tester.tap(find.text('Kindergeld'));
    await tester.pumpAndSettle();
    expect(find.text('Einnahme bearbeiten'), findsOneWidget);
    await tester.enterText(_feld('Betrag'), '518');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    // 259 € mehr als zuvor.
    expect(find.textContaining('Einnahmen 6.923,19'), findsOneWidget);

    await tester.tap(find.text('Kindergeld'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(find.text('Einnahme löschen?'), findsOneWidget);
    await tester.tap(find.text('Löschen').last);
    await tester.pumpAndSettle();

    expect(find.text('Kindergeld'), findsNothing);
    expect(find.text('Einnahmen · 7'), findsOneWidget);
    expect(find.textContaining('Einnahmen 6.405,19'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Einnahmen zeigen den jüngsten Eingang aus dem Haushaltsbuch', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffnePosten(tester);

    // Beide Gehälter und das Kindergeld sind im November wie geplant gebucht;
    // für die übrigen Einnahmen gibt es keine Buchung und damit keinen Befund.
    expect(find.text('Eingang November 2026 wie geplant'), findsNWidgets(3));
    expect(find.textContaining('Eingang November 2026:'), findsNothing);

    // Ohne abweichenden Eingang weist der Dialog auf nichts hin.
    await tester.tap(find.text('Kindergeld'));
    await tester.pumpAndSettle();
    expect(find.textContaining('als geplant'), findsNothing);
    expect(find.text('Betrag ändern ab …'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein abweichender Eingang führt vom Dashboard bis zum neuen Betrag', (tester) async {
    await starteApp(tester, vorbereiten: _mappeMitRenteneingang);

    expect(find.text('1 Einnahme'), findsOneWidget);
    await _tippe(tester, find.text('Einnahmen: Eingang weicht vom Plan ab'));
    expect(find.text('Neue Einnahme'), findsOneWidget);
    expect(
      find.text('Eingang November 2026: ${euro(1127.51)} (${euroMitVorzeichen(40.65)})'),
      findsOneWidget,
    );

    await tester.tap(find.text(_altersrente));
    await tester.pumpAndSettle();
    expect(
      find.text('Eingang November 2026: ${euro(1127.51)} – ${euro(40.65)} mehr als geplant.'),
      findsOneWidget,
    );

    // „Betrag ändern“ ist mit dem Eingang und seinem Monat vorbelegt.
    await tester.tap(find.text('Betrag ändern ab …'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, '1.127,51'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '01.11.2026'), findsOneWidget);
    expect(
      find.text('Bis 31.10.2026 gelten ${euro(1086.86)}, ab 01.11.2026 ${euro(1127.51)}.'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Betrag ändern'));
    await tester.pumpAndSettle();

    // Beide Dialoge sind zu; der Eintrag bleibt einer und hat jetzt eine
    // Betragsänderung.
    expect(find.text('Einnahme bearbeiten'), findsNothing);
    expect(find.text('Einnahmen · 8'), findsOneWidget);
    expect(find.text(_altersrente), findsOneWidget);
    expect(find.text('ab 01.06.2025'), findsOneWidget);
    expect(find.text('01.06.2025 – 31.10.2026'), findsNothing);
    expect(find.text('ab 01.11.2026'), findsNothing);
    expect(find.text('beendet'), findsOneWidget);
    // 40,65 € mehr im Monat als die 6.664,19 € zuvor.
    expect(find.textContaining('Einnahmen 6.704,84'), findsOneWidget);
    // Der Eingang passt jetzt zum Plan – auch für das Dashboard.
    expect(find.text('Eingang November 2026 wie geplant'), findsNWidgets(4));
    await _tippe(tester, find.text('Dashboard'));
    // In Ordnung steht die Zeile erst aufgeklappt da.
    await klappeHinweiseAuf(tester);
    expect(find.text('Einnahmen: Eingang weicht vom Plan ab'), findsOneWidget);
    expect(find.text('1 Einnahme'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('Betrag ändern gilt ab dem Monatsersten und prüft den Zeitraum', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffnePosten(tester);
    final aendern = find.widgetWithText(FilledButton, 'Betrag ändern');

    Future<void> oeffne(String posten) async {
      await tester.tap(find.text(posten));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Betrag ändern ab …'));
      await tester.pumpAndSettle();
    }

    Future<void> schliesse() async {
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Abbrechen').last);
        await tester.pumpAndSettle();
      }
    }

    await oeffne('Kindergeld');
    // Vorgabe ist der Erste des Folgemonats.
    expect(find.widgetWithText(TextFormField, '01.01.2027'), findsOneWidget);
    expect(find.text('bisher ${euro(259)} · monatlich'), findsOneWidget);
    await tester.tap(aendern);
    await tester.pumpAndSettle();
    expect(find.text('Betrag angeben, z. B. 120,00'), findsOneWidget);
    await tester.enterText(_feld('Neuer Betrag'), '259');
    await tester.tap(aendern);
    await tester.pumpAndSettle();
    expect(find.text('Das ist der bisherige Betrag'), findsOneWidget);

    // Ein Tag mitten im Monat zählt als sein Monatserster.
    await tester.enterText(_feld('Neuer Betrag'), '255');
    await tester.enterText(_feld('Gültig ab'), '15.02.2027');
    await tester.pump();
    expect(
      find.text('Bis 31.01.2027 gelten ${euro(259)}, ab 01.02.2027 ${euro(255)}.'),
      findsOneWidget,
    );
    await tester.tap(aendern);
    await tester.pumpAndSettle();
    expect(find.text('Kindergeld'), findsOneWidget);
    expect(find.text('bis 31.01.2027'), findsNothing);
    expect(find.text('ab 01.02.2027'), findsNothing);
    expect(find.text('ab 02/2027: ${euro(255)}'), findsOneWidget);
    // Zum Stichtag im Dezember zählt weiter der bisherige Betrag.
    expect(find.textContaining('Einnahmen 6.664,19'), findsOneWidget);

    // Der Nebenjob ist seit Juni beendet, die Rente begann erst im Juni 2025.
    await oeffne('Nebenjob');
    await tester.enterText(_feld('Neuer Betrag'), '500');
    await tester.tap(aendern);
    await tester.pumpAndSettle();
    expect(find.text('Endet schon am 30.06.2026'), findsOneWidget);
    await schliesse();

    await oeffne(_altersrente);
    await tester.enterText(_feld('Neuer Betrag'), '1100');
    await tester.enterText(_feld('Gültig ab'), '20.06.2025');
    await tester.tap(aendern);
    await tester.pumpAndSettle();
    expect(find.text('Beginnt erst am 01.06.2025 – Betrag dort ändern'), findsOneWidget);
    await schliesse();
    expect(find.text('Einnahmen · 8'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('die Spalte „Betrag“ zeigt den Betrag am Stichtag und die nächste Änderung',
      (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      // Vor dem Stichtag: gilt schon. Danach: steht als zweite Zeile da.
      await _einnahmestand(db, 'Kindergeld', DateTime.utc(2026, 11, 1), 270);
      await _einnahmestand(db, 'Kindergeld', DateTime.utc(2027, 2, 1), 255);
      // Der Nebenjob endet im Juni; eine Änderung danach zählt nicht.
      await _einnahmestand(db, 'Nebenjob', DateTime.utc(2027, 1, 1), 500);
    });
    await _oeffnePosten(tester);

    // Betrag und Monatswert sind die vom November, die Kopfsumme 11 € höher.
    expect(find.text(euro(270)), findsNWidgets(2));
    expect(find.text('ab 02/2027: ${euro(255)}'), findsOneWidget);
    expect(find.textContaining('Einnahmen 6.675,19'), findsOneWidget);
    expect(find.text('ab 01/2027: ${euro(500)}'), findsNothing);
    expect(find.text('Einnahmen · 8'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('die Zelle „Betrag“ ist nur mit einer künftigen Änderung zweizeilig',
      (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await _einnahmestand(db, 'Kindergeld', DateTime.utc(2027, 2, 1), 255);
    });
    await _oeffnePosten(tester);

    final zweizeilig = find.byType(Zweizeilig);
    expect(zweizeilig, findsOneWidget);
    final zelle = tester.widget<Zweizeilig>(zweizeilig);
    expect((zelle.oben, zelle.unten), (euro(259), 'ab 02/2027: ${euro(255)}'));
    expect((zelle.rechts, zelle.ganz), (true, true));
    // Die übrigen Einnahmen zeigen ihren Betrag als einfachen Text.
    final weihnachtsgeld = find.text(euro(1400));
    expect(weihnachtsgeld, findsOneWidget);
    expect(find.ancestor(of: weihnachtsgeld, matching: find.byType(Zweizeilig)), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('ein großer nächster Betrag steht ganz in der Spalte „Betrag“', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await _einnahmestand(db, 'Kindergeld', DateTime.utc(2027, 11, 1), 12345.67);
    });
    await _oeffnePosten(tester);

    final zeile = find.text('ab 11/2027: ${euro(12345.67)}');
    expect(zeile, findsOneWidget);
    // Nicht gekürzt – und nicht breiter als die Spalte.
    expect(tester.renderObject<RenderParagraph>(zeile).didExceedMaxLines, isFalse);
    expect(tester.getSize(find.byType(Zweizeilig)).width, lessThanOrEqualTo(132));
    await beendeApp(tester);
  });

  testWidgets('nach „Betrag ändern ab …“ zeigt der Dialog den Betragsverlauf', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _bearbeite(tester, 'Kindergeld');
    expect(find.byType(Verlaufskarte), findsNothing);
    expect(_feld('Betrag'), findsOneWidget);

    await _tippe(tester, find.text(_nebenaktion));
    await tester.enterText(_feld('Neuer Betrag'), '270');
    await _tippe(tester, find.widgetWithText(FilledButton, 'Betrag ändern'));
    // Über die Nebenaktion schließen beide Dialoge.
    expect(find.text('Neuer Betrag'), findsNothing);
    expect(find.text('Einnahme bearbeiten'), findsNothing);

    await _tippe(tester, find.text('Kindergeld'));
    expect(find.text('Einnahme bearbeiten'), findsOneWidget);
    expect(find.text('Betragsverlauf'), findsOneWidget);
    expect(_inKarte('ab 01/2027'), findsOneWidget);
    expect(_feld('Betrag ab Beginn'), findsOneWidget);
    expect(find.textContaining('Monatswert ab Beginn ${euro(259)}'), findsOneWidget);
    expect(find.text('Solange es Betragsänderungen gibt, bleibt das Intervall fest.'),
        findsOneWidget);
    final intervall = find.descendant(
      of: find.widgetWithText(DropdownButtonFormField<String>, 'Intervall'),
      matching: find.byType(DropdownButton<String>),
    );
    expect(tester.widget<DropdownButton<String>>(intervall).onChanged, isNull);
    // Die Aktion steht nur noch in der Karte, nicht mehr als Nebenaktion.
    expect(find.text(_nebenaktion), findsOneWidget);
    expect(_inKarte(_nebenaktion), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('eine Änderung über die Karte lässt den Dialog offen; Ungespeichertes sperrt',
      (tester) async {
    await starteApp(tester, vorbereiten: _mappeMitKindergeldstand);
    await _bearbeite(tester, 'Kindergeld');
    expect(_inKarte('ab 02/2027'), findsOneWidget);

    await _tippe(tester, _inKarte(_nebenaktion));
    expect(find.text('Neuer Betrag'), findsOneWidget);
    await tester.enterText(_feld('Neuer Betrag'), '265');
    await _tippe(tester, find.widgetWithText(FilledButton, 'Betrag ändern'));
    expect(find.text('Neuer Betrag'), findsNothing);
    expect(find.text('Einnahme bearbeiten'), findsOneWidget);
    expect(_inKarte('ab 01/2027'), findsOneWidget);
    expect(_inKarte(euro(265)), findsOneWidget);
    expect(_inKarte('gilt jeweils ab dem Monatsersten'), findsOneWidget);
    expect(find.text(_sperrsatz), findsNothing);

    // Ein geänderter Betrag ist noch nicht gespeichert: Die Karte sperrt.
    await tester.enterText(_feld('Betrag ab Beginn'), '260');
    await tester.pumpAndSettle();
    expect(_inKarte(_sperrsatz), findsOneWidget);
    expect(find.text(_sperrsatz), findsOneWidget);
    await _tippe(tester, _inKarte(_nebenaktion));
    expect(find.text('Neuer Betrag'), findsNothing);
    await _tippe(tester, _inKarte('ab 01/2027'));
    expect(find.text('Betrag ab 01/2027'), findsNothing);
    expect(find.text('Einnahme bearbeiten'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('verschobene Laufzeit fragt nach Betragsänderungen, die nicht mehr zählen',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: _mappeMitKindergeldstand);
    Future<DateTime?> beginn() async {
      final zeile = await tester.runAsync(() =>
          (db.select(db.einnahmen)..where((e) => e.bezeichnung.equals('Kindergeld'))).getSingle());
      return zeile!.beginn;
    }
    final speichern = find.widgetWithText(FilledButton, 'Speichern');
    final ruhend = '1 Betragsänderung liegt dann am oder vor dem Beginn oder nach dem Ende. '
        'Sie bleibt gespeichert, zählt aber nicht, solange Beginn und Ende so bleiben.';
    const wieder = '1 Betragsänderung, die bisher nicht zählte, zählt dann wieder.';

    await _bearbeite(tester, 'Kindergeld');
    await tester.enterText(_feld('Beginn (optional)'), '01.03.2027');
    await _tippe(tester, speichern);
    expect(find.text('Einnahme trotzdem speichern?'), findsOneWidget);
    expect(find.text(ruhend), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen').last);
    expect(find.text('Einnahme trotzdem speichern?'), findsNothing);
    expect(find.text('Einnahme bearbeiten'), findsOneWidget);
    expect(await beginn(), isNull);

    await _tippe(tester, speichern);
    await _tippe(tester, find.text('Trotzdem speichern'));
    expect(find.text('Einnahme bearbeiten'), findsNothing);
    expect(await beginn(), DateTime.utc(2027, 3, 1));

    // Die Änderung zählt schon nicht und bleibt so: keine Rückfrage.
    await _tippe(tester, find.text('Kindergeld'));
    expect(_inKarte('zählt nicht – außerhalb der Laufzeit'), findsOneWidget);
    await tester.enterText(_feld('Beginn (optional)'), '01.04.2027');
    await _tippe(tester, speichern);
    expect(find.text('Einnahme trotzdem speichern?'), findsNothing);
    expect(find.text('Einnahme bearbeiten'), findsNothing);
    expect(await beginn(), DateTime.utc(2027, 4, 1));

    // Ohne Beginn zählt sie wieder.
    await _tippe(tester, find.text('Kindergeld'));
    await tester.enterText(_feld('Beginn (optional)'), '');
    await _tippe(tester, speichern);
    expect(find.text('Einnahme trotzdem speichern?'), findsOneWidget);
    expect(find.text(wieder), findsOneWidget);
    await _tippe(tester, find.text('Trotzdem speichern'));
    expect(find.text('Einnahme bearbeiten'), findsNothing);
    expect(await beginn(), isNull);
    await beendeApp(tester);
  });

  testWidgets('ein abweichender Eingang auf dem Monat einer Änderung ersetzt sie',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      await _mappeMitRenteneingang(db);
      await _einnahmestand(db, _altersrente, DateTime.utc(2026, 11, 1), 1100);
    });
    await _bearbeite(tester, _altersrente);
    expect(find.text(_nebenaktion), findsOneWidget);

    await _tippe(tester, _inKarte(_nebenaktion));
    expect(find.widgetWithText(TextFormField, '1.127,51'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '01.11.2026'), findsOneWidget);
    expect(
      find.text('Bis 31.10.2026 gelten ${euro(1086.86)}, ab 01.11.2026 ${euro(1127.51)}. '
          'Ersetzt die Betragsänderung ab 11/2026 (${euro(1100)}).'),
      findsOneWidget,
    );
    await _tippe(tester, find.widgetWithText(FilledButton, 'Betrag ändern'));

    expect(find.text('Einnahme bearbeiten'), findsOneWidget);
    final staende = await tester.runAsync(() => _einnahmestaende(db, _altersrente));
    expect(staende, hasLength(1));
    expect(staende!.single.$1, DateTime.utc(2026, 11, 1));
    expect(staende.single.$2, closeTo(1127.51, 0.001));
    await beendeApp(tester);
  });

  testWidgets('scheitert das Speichern, bleibt der Dialog offen, nennt den Fehler und gibt frei',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _bearbeite(tester, 'Kindergeld');
    await tester.enterText(_feld('Notiz'), 'neu');
    await tester.runAsync(() => db.customStatement(
          'CREATE TRIGGER sperre BEFORE UPDATE ON einnahmen '
          "BEGIN SELECT RAISE(ABORT, 'gesperrt'); END",
        ));
    await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern'));

    expect(find.text('Einnahme bearbeiten'), findsOneWidget);
    expect(
      find.textContaining('Die Einnahme konnte nicht gespeichert werden. ('),
      findsOneWidget,
    );
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Speichern')).onPressed,
      isNotNull,
    );
    expect(find.text(_sperrsatz), findsNothing);
    expect(_nebenaktionFrei(tester), isTrue);
    await beendeApp(tester);
  });

  testWidgets('nach einer Änderung über die Karte folgen Hinweis und Vorbelegung dem Eingang',
      (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await _mappeMitRenteneingang(db);
      await _einnahmestand(db, _altersrente, DateTime.utc(2026, 11, 1), 1100);
    });
    await _bearbeite(tester, _altersrente);
    // 1.127,51 € gegen 1.100,00 € ab November.
    expect(
      find.text('Eingang November 2026: ${euro(1127.51)} – ${euro(27.51)} mehr als geplant.'),
      findsOneWidget,
    );

    await _tippe(tester, _inKarte(_nebenaktion));
    await _tippe(tester, find.widgetWithText(FilledButton, 'Betrag ändern'));
    expect(find.text('Einnahme bearbeiten'), findsOneWidget);
    // Der Eingang passt jetzt zum Plan: kein Hinweis mehr im offenen Dialog.
    expect(find.textContaining('als geplant'), findsNothing);

    // Eine weitere Änderung ist nicht mehr mit dem Eingang vorbelegt.
    await _tippe(tester, _inKarte(_nebenaktion));
    expect(find.widgetWithText(TextFormField, '1.127,51'), findsNothing);
    expect(find.widgetWithText(TextFormField, '01.01.2027'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('beim Löschen nennt die Rückfrage die Betragsänderungen', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await _mappeMitKindergeldstand(db);
      await _einnahmestand(db, 'Kindergeld', DateTime.utc(2027, 3, 1), 260);
      await _einnahmestand(db, 'Nebenjob', DateTime.utc(2026, 3, 1), 480);
    });
    await _bearbeite(tester, 'Kindergeld');
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Einnahme löschen?'), findsOneWidget);
    expect(
      find.text('„Kindergeld“ wird gelöscht und zählt dann in keinem Monat mehr. Die 2 '
          'Betragsänderungen werden mitgelöscht. Soll der Posten nur enden, trage stattdessen '
          'ein Ende ein.'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Abbrechen').last);
    await _tippe(tester, find.text('Abbrechen').last);

    await _tippe(tester, find.text('Nebenjob'));
    await _tippe(tester, find.text('Löschen'));
    expect(
      find.text('„Nebenjob“ wird gelöscht und zählt dann in keinem Monat mehr. Die '
          'Betragsänderung wird mitgelöscht. Soll der Posten nur enden, trage stattdessen ein '
          'Ende ein.'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Löschen').last);
    expect(find.text('Nebenjob'), findsNothing);
    await beendeApp(tester);
  });

  group('Löschen eines Postens mit Verweisen', () {
    /// [raten] Vorauszahlungen mit der Ausgabe „Vorauszahlung Finanzamt“ und
    /// [bewilligungen] Bewilligungen mit der Einnahme „Wohngeld“; eine Rate ist
    /// bezahlt, eine Bewilligung abgelaufen – gezählt werden sie trotzdem.
    Future<void> Function(AppDatenbank) mit({
      int raten = 0,
      int bewilligungen = 0,
      int staende = 0,
    }) =>
        (db) async {
          final ausgabe = await db.into(db.ausgaben).insert(AusgabenCompanion.insert(
                bezeichnung: 'Vorauszahlung Finanzamt',
                kategorie: 'Steuern',
                art: 'Fix',
                betrag: 275,
                intervall: 'vierteljährlich',
              ));
          final einnahme = await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
                bezeichnung: 'Wohngeld',
                kategorie: 'Sonstiges',
                betrag: 301,
                intervall: 'monatlich',
              ));
          for (var i = 0; i < staende; i++) {
            await db.into(db.ausgabenstaende).insert(AusgabenstaendeCompanion.insert(
                  ausgabeId: ausgabe,
                  gueltigAb: DateTime.utc(2027, 1 + i),
                  betrag: 280.0 + i,
                ));
          }
          for (var i = 0; i < raten; i++) {
            await db.into(db.steuervorauszahlungen).insert(
                  SteuervorauszahlungenCompanion.insert(
                    steuerjahr: 2027,
                    person: 'Gemeinsam',
                    faelligAm: DateTime.utc(2027, 3 * (i + 1), 10),
                    bezahltAm: Value(i == 0 ? DateTime.utc(2026, 12, 1) : null),
                    ausgabeId: Value(ausgabe),
                  ),
                );
          }
          for (var i = 0; i < bewilligungen; i++) {
            await db.into(db.bewilligungen).insert(BewilligungenCompanion.insert(
                  art: 'wohngeld',
                  von: Value(DateTime.utc(2025 + i)),
                  bis: Value(DateTime.utc(2025 + i, 12, 31)),
                  einnahmeId: Value(einnahme),
                ));
          }
        };

    Future<void> oeffne(WidgetTester tester, String posten) async {
      await (posten == 'Wohngeld' ? _oeffnePosten(tester) : _oeffneAusgaben(tester));
      await _tippe(tester, find.text(posten));
    }

    for (final (fall, posten, daten, saetze) in [
      ('ohne Verweis', 'Vorauszahlung Finanzamt', mit(bewilligungen: 2), ''),
      (
        'eine Vorauszahlung',
        'Vorauszahlung Finanzamt',
        mit(raten: 1),
        'Eine zugeordnete Vorauszahlung ans Finanzamt bleibt, danach ohne Ausgabe. ',
      ),
      (
        'vier Vorauszahlungen',
        'Vorauszahlung Finanzamt',
        mit(raten: 4),
        '4 zugeordnete Vorauszahlungen ans Finanzamt bleiben, danach ohne Ausgabe. ',
      ),
      ('Einnahme ohne Verweis', 'Wohngeld', mit(raten: 4), ''),
      (
        'eine Bewilligung',
        'Wohngeld',
        mit(bewilligungen: 1),
        'Eine verknüpfte Bewilligung bleibt, danach ohne Einnahme. ',
      ),
      (
        'zwei Bewilligungen',
        'Wohngeld',
        mit(bewilligungen: 2),
        '2 verknüpfte Bewilligungen bleiben, danach ohne Einnahme. ',
      ),
      (
        'eine Betragsänderung und eine Vorauszahlung',
        'Vorauszahlung Finanzamt',
        mit(raten: 1, staende: 1),
        'Die Betragsänderung wird mitgelöscht. Eine zugeordnete Vorauszahlung ans Finanzamt '
            'bleibt, danach ohne Ausgabe. ',
      ),
      (
        'zwei Betragsänderungen und vier Vorauszahlungen',
        'Vorauszahlung Finanzamt',
        mit(raten: 4, staende: 2),
        'Die 2 Betragsänderungen werden mitgelöscht. 4 zugeordnete Vorauszahlungen ans '
            'Finanzamt bleiben, danach ohne Ausgabe. ',
      ),
    ]) {
      testWidgets('Rückfrage: $fall', (tester) async {
        final db = await starteApp(tester, vorbereiten: daten);
        await oeffne(tester, posten);
        await _tippe(tester, find.text('Löschen'));
        expect(
          find.text(posten == 'Wohngeld' ? 'Einnahme löschen?' : 'Ausgabe löschen?'),
          findsOneWidget,
        );
        expect(
          find.text('„$posten“ wird gelöscht und zählt dann in keinem Monat mehr. ${saetze}Soll '
              'der Posten nur enden, trage stattdessen ein Ende ein.'),
          findsOneWidget,
        );

        await _tippe(tester, find.text('Löschen').last);
        expect(find.byType(Dialog), findsNothing);
        expect(find.text(posten), findsNothing);
        // Was auf den Posten zeigte, bleibt ohne Zuordnung stehen; die andere Seite unberührt.
        final (raten, bescheide) = (await tester.runAsync(() async => (
              await db.select(db.steuervorauszahlungen).get(),
              await db.select(db.bewilligungen).get(),
            )))!;
        expect(
          [for (final r in raten) r.ausgabeId == null],
          everyElement(posten != 'Wohngeld'),
        );
        expect(
          [for (final b in bescheide) b.einnahmeId == null],
          everyElement(posten == 'Wohngeld'),
        );
        await beendeApp(tester);
      });
    }

    testWidgets('ein Doppelklick fragt einmal; nach „Abbrechen“ geht „Löschen“ wieder',
        (tester) async {
      await starteApp(tester, vorbereiten: mit(raten: 1));
      await oeffne(tester, 'Vorauszahlung Finanzamt');
      final loeschen = find.text('Löschen');
      await tester.ensureVisible(loeschen);
      await tester.pumpAndSettle();
      final stelle = tester.getCenter(loeschen);
      await tester.tapAt(stelle);
      await tester.tapAt(stelle);
      await tester.pumpAndSettle();
      expect(find.text('Ausgabe löschen?'), findsOneWidget);

      await _tippe(tester, find.text('Abbrechen').last);
      expect(find.text('Ausgabe löschen?'), findsNothing);
      expect(find.text('Ausgabe bearbeiten'), findsOneWidget);
      await _tippe(tester, loeschen);
      expect(find.text('Ausgabe löschen?'), findsOneWidget);
      await _tippe(tester, find.text('Löschen').last);
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Vorauszahlung Finanzamt'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('auch ohne die Sperre des Rahmens entsteht keine zweite Rückfrage', (tester) async {
      await starteApp(tester, vorbereiten: mit(raten: 1));
      await oeffne(tester, 'Vorauszahlung Finanzamt');
      final loeschen = tester.widget<Dialograhmen>(find.byType(Dialograhmen)).onLoeschen!;
      unawaited(Future.sync(loeschen));
      unawaited(Future.sync(loeschen));
      await tester.pumpAndSettle();
      expect(find.text('Ausgabe löschen?'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen').last);
      expect(find.text('Ausgabe löschen?'), findsNothing);
      expect(find.text('Ausgabe bearbeiten'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('scheitert das Löschen, bleibt der Dialog offen und ein zweiter Versuch gelingt',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: mit(raten: 2, staende: 1));
      Future<(int, int, int)> bestand() async => (await tester.runAsync(() async => (
            (await db.select(db.ausgaben).get()).length,
            (await db.select(db.ausgabenstaende).get()).length,
            (await db.select(db.steuervorauszahlungen).get())
                .where((r) => r.ausgabeId != null)
                .length,
          )))!;
      await oeffne(tester, 'Vorauszahlung Finanzamt');
      await tester.enterText(_feld('Notiz'), 'neu');
      await tester.runAsync(() => db.customStatement(
            'CREATE TRIGGER sperre BEFORE DELETE ON ausgaben '
            "BEGIN SELECT RAISE(ABORT, 'gesperrt'); END",
          ));
      // Eine Meldung gibt es dafür nicht: Der Fehler läuft ins Leere, hier in diese Liste.
      final fehler = <Object>[];
      runZonedGuarded(
        tester.widget<TextButton>(find.widgetWithText(TextButton, 'Löschen')).onPressed!,
        (f, _) => fehler.add(f),
      );
      await tester.pumpAndSettle();
      await _tippe(tester, find.text('Löschen').last);
      expect('${fehler.single}', contains('gesperrt'));
      expect(find.text('Ausgabe bearbeiten'), findsOneWidget);
      expect(tester.widget<TextFormField>(_feld('Notiz')).controller!.text, 'neu');
      expect(await bestand(), (1, 1, 2));

      await tester.runAsync(() => db.customStatement('DROP TRIGGER sperre'));
      await _tippe(tester, find.text('Löschen'));
      expect(find.text('Ausgabe löschen?'), findsOneWidget);
      await _tippe(tester, find.text('Löschen').last);
      expect(find.byType(Dialog), findsNothing);
      expect(await bestand(), (0, 0, 0));
      await beendeApp(tester);
    });

    testWidgets('lassen sich die Verweise nicht zählen, fehlt nur der Satz dazu', (tester) async {
      await starteApp(
        tester,
        vorbereiten: mit(raten: 4),
        ueberschreiben: [
          postenRepositoryProvider.overrideWith(
            (ref) => _OhneZaehlung(ref.watch(datenbankProvider)),
          ),
        ],
      );
      await oeffne(tester, 'Vorauszahlung Finanzamt');
      await _tippe(tester, find.text('Löschen'));
      expect(
        find.text('„Vorauszahlung Finanzamt“ wird gelöscht und zählt dann in keinem Monat mehr. '
            'Soll der Posten nur enden, trage stattdessen ein Ende ein.'),
        findsOneWidget,
      );
      await _tippe(tester, find.text('Löschen').last);
      expect(find.text('Vorauszahlung Finanzamt'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('bei 1100 × 700 passt die Rückfrage mit einer sehr langen Bezeichnung',
        (tester) async {
      final name = 'Vorauszahlung Finanzamt für Einkommensteuer, Solidaritätszuschlag und '
          'Kirchensteuer von Markus und Petra';
      await starteApp(tester, vorbereiten: (db) async {
        await mit(raten: 4, staende: 2)(db);
        await db.update(db.ausgaben).write(AusgabenCompanion(bezeichnung: Value(name)));
      });
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      await oeffne(tester, name);
      await _tippe(tester, find.text('Löschen'));
      expect(find.textContaining('„$name“ wird gelöscht'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.text('Löschen').last).bottom, lessThan(700));
      await beendeApp(tester);
    });
  });

  testWidgets('eine Änderung in einem abgeschlossenen Jahr zeigt den Hinweis', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _bearbeite(tester, _altersrente);
    await _tippe(tester, find.text(_nebenaktion));
    const satz = 'Das Jahr 2025 ist schon abgeschlossen; seine archivierten Werte rechnet die '
        'App nicht neu.';
    expect(find.text(satz), findsNothing);

    await tester.enterText(_feld('Gültig ab'), '01.07.2025');
    await tester.pumpAndSettle();
    expect(find.text(satz), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('die Nebenaktion gibt es nur ohne Betragsänderungen und nur ohne Ungespeichertes',
      (tester) async {
    await starteApp(tester, vorbereiten: _mappeMitKindergeldstand);
    await _bearbeite(tester, 'Kindergeld');
    // Mit Betragsänderung trägt allein die Karte die Aktion.
    expect(find.text(_nebenaktion), findsOneWidget);
    expect(_inKarte(_nebenaktion), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));

    await _tippe(tester, find.text('Weihnachtsgeld (netto)'));
    expect(find.byType(Verlaufskarte), findsNothing);
    expect(_nebenaktionFrei(tester), isTrue);
    expect(find.text(_sperrsatz), findsNothing);

    await tester.enterText(_feld('Betrag'), '1500');
    await tester.pumpAndSettle();
    expect(_nebenaktionFrei(tester), isFalse);
    expect(find.text(_sperrsatz), findsOneWidget);

    // Zurück auf den gespeicherten Betrag: wieder frei.
    await tester.enterText(_feld('Betrag'), '1400');
    await tester.pumpAndSettle();
    expect(_nebenaktionFrei(tester), isTrue);
    expect(find.text(_sperrsatz), findsNothing);

    // Die Notiz rechnet nicht mit, der Beginn schon.
    await tester.enterText(_feld('Notiz'), 'mit dem Novembergehalt');
    await tester.pumpAndSettle();
    expect(_nebenaktionFrei(tester), isTrue);
    // Ein anderes Intervall sperrt, das gespeicherte gibt wieder frei.
    Future<void> intervall(String wert) async {
      await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Intervall'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(wert).last);
      await tester.pumpAndSettle();
    }

    await intervall('monatlich');
    expect(_nebenaktionFrei(tester), isFalse);
    expect(find.text(_sperrsatz), findsOneWidget);
    await intervall('jährlich');
    expect(_nebenaktionFrei(tester), isTrue);
    await tester.enterText(_feld('Beginn (optional)'), '01.01.2026');
    await tester.pumpAndSettle();
    expect(_nebenaktionFrei(tester), isFalse);
    expect(find.text(_sperrsatz), findsOneWidget);
    // Ein Datum, das sich nicht lesen lässt, gilt ebenfalls als geändert.
    await tester.enterText(_feld('Beginn (optional)'), '99.99.');
    await tester.pumpAndSettle();
    expect(_nebenaktionFrei(tester), isFalse);
    await tester.enterText(_feld('Beginn (optional)'), '');
    await tester.pumpAndSettle();
    expect(_nebenaktionFrei(tester), isTrue);
    await beendeApp(tester);
  });

  testWidgets('wird der Posten gelöscht, während eine Änderung offen ist, sagt der Dialog es',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _bearbeite(tester, 'Kindergeld');
    await _tippe(tester, find.text(_nebenaktion));
    await tester.enterText(_feld('Neuer Betrag'), '270');

    await tester.runAsync(() async {
      final id = await _einnahmeId(db, 'Kindergeld');
      await (db.delete(db.einnahmen)..where((e) => e.id.equals(id))).go();
    });
    await tester.pumpAndSettle();
    await _tippe(tester, find.widgetWithText(FilledButton, 'Betrag ändern'));

    expect(find.text('Neuer Betrag'), findsNothing);
    expect(find.text('Den Eintrag „Kindergeld“ gibt es nicht mehr.'), findsOneWidget);
    expect(find.text('Einnahme bearbeiten'), findsOneWidget);
    // Ohne gespeicherten Posten bleibt die Nebenaktion stehen, lässt sich aber
    // nicht wählen.
    expect(_nebenaktionFrei(tester), isFalse);
    expect(find.byType(Verlaufskarte), findsNothing);
    expect(await tester.runAsync(() => db.select(db.einnahmenstaende).get()), isEmpty);
    await beendeApp(tester);
  });

  testWidgets('„ab Beginn“ in der Karte markiert das Betragsfeld', (tester) async {
    await starteApp(tester, vorbereiten: _mappeMitKindergeldstand);
    await _bearbeite(tester, 'Kindergeld');

    await _tippe(tester, _inKarte('ab Beginn'));
    final feld = find.descendant(
      of: _feld('Betrag ab Beginn'),
      matching: find.byType(EditableText),
    );
    final eingabe = tester.widget<EditableText>(feld);
    expect(eingabe.focusNode.hasFocus, isTrue);
    expect(eingabe.controller.text, '259,00');
    expect(
      eingabe.controller.selection,
      const TextSelection(baseOffset: 0, extentOffset: 6),
    );
    // Es öffnet sich kein weiterer Dialog.
    expect(find.text('Neuer Betrag'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('eine Betragsänderung lässt sich über ihre Zeile ändern und löschen',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: _mappeMitKindergeldstand);
    await _bearbeite(tester, 'Kindergeld');

    await _tippe(tester, _inKarte('ab 02/2027'));
    expect(find.text('Betrag ab 02/2027'), findsOneWidget);
    expect(find.text('Löschen'), findsNWidgets(2));
    await tester.enterText(_feld('Neuer Betrag'), '250');
    await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern').last);
    expect(find.text('Betrag ab 02/2027'), findsNothing);
    expect(find.text('Einnahme bearbeiten'), findsOneWidget);
    expect(_inKarte(euro(250)), findsOneWidget);
    expect(_inKarte(euro(255)), findsNothing);

    await _tippe(tester, _inKarte('ab 02/2027'));
    await _tippe(tester, find.text('Löschen').last);
    expect(find.text('Betragsänderung löschen?'), findsOneWidget);
    await _tippe(tester, find.text('Löschen').last);

    expect(find.text('Betrag ab 02/2027'), findsNothing);
    expect(find.text('Einnahme bearbeiten'), findsOneWidget);
    expect(find.byType(Verlaufskarte), findsNothing);
    expect(_nebenaktionFrei(tester), isTrue);
    expect(_feld('Betrag'), findsOneWidget);
    expect(await tester.runAsync(() => _einnahmestaende(db, 'Kindergeld')), isEmpty);
    await beendeApp(tester);
  });

  testWidgets('Ausgaben zeigen die jüngste Abbuchung aus dem Haushaltsbuch', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneAusgaben(tester);

    // Miete, Deutschlandticket, Kita und ETF-Sparplan sind im November wie
    // geplant abgebucht.
    final geplant = find.text('Abbuchung November 2026 wie geplant', skipOffstage: false);
    expect(geplant, findsNWidgets(4));
    for (final e in geplant.evaluate()) {
      expect((e.widget as Text).style?.color, AppFarben.textSekundaer);
      expect((e.widget as Text).maxLines, 1);
    }
    expect(find.textContaining('Eingang ', skipOffstage: false), findsNothing);

    // Der Reiter „Einnahmen“ zeigt keine Abbuchung.
    await _tippe(tester, find.textContaining('Einnahmen · '));
    expect(find.textContaining('Abbuchung', skipOffstage: false), findsNothing);
    expect(find.text('Eingang November 2026 wie geplant'), findsNWidgets(3));
    await beendeApp(tester);
  });

  testWidgets('eine abweichende Abbuchung steht in Warnfarbe mit Tooltip', (tester) async {
    await starteApp(tester, vorbereiten: _mappeMitMieteDezember());
    await _oeffneAusgaben(tester);

    final zeile = find.text(
      'Abbuchung Dezember 2026: ${euro(1180)} (${euroMitVorzeichen(30)})',
    );
    expect(zeile, findsOneWidget);
    expect(_farbe(tester, zeile), AppFarben.statusWarnung);
    final tooltip =
        tester.widget<Tooltip>(find.ancestor(of: zeile, matching: find.byType(Tooltip)));
    expect(
      tooltip.message,
      'Abbuchung Dezember 2026: ${euro(1180)} (${euroMitVorzeichen(30)}) '
      '· Buchung „Miete Dezember“',
    );
    expect(tooltip.constraints, isNull);
    // Die übrigen drei bleiben wie geplant.
    expect(find.text('Abbuchung November 2026 wie geplant', skipOffstage: false),
        findsNWidgets(3));
    // Der Eingang der Einnahmen bekommt keinen Tooltip.
    await _tippe(tester, find.textContaining('Einnahmen · '));
    final eingang = find.text('Eingang November 2026 wie geplant').first;
    expect(find.ancestor(of: eingang, matching: find.byType(Tooltip)), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('ohne Abgleich bleibt die Zelle wie bisher', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      Future<int> ausgabe(String name, String art, {String notiz = ''}) =>
          db.into(db.ausgaben).insert(AusgabenCompanion.insert(
                bezeichnung: name,
                kategorie: 'Wohnen',
                art: art,
                betrag: 1000,
                intervall: 'monatlich',
                notiz: Value(notiz),
              ));
      await ausgabe('Miete variabel', 'Variabel', notiz: 'Wocheneinkauf');
      await ausgabe('Miete ohne Treffer', 'Fix', notiz: 'Dauerauftrag');
      await ausgabe('Nur der Name', 'Fix');
      final mitAenderung = await ausgabe('Miete mit Änderung', 'Fix');
      await db.into(db.ausgabenstaende).insert(AusgabenstaendeCompanion.insert(
            ausgabeId: mitAenderung,
            gueltigAb: DateTime.utc(2027, 2, 1),
            betrag: 1050,
          ));
      // Eine Buchung in einer anderen Kategorie passt zu keiner.
      await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 11, 2),
            beschreibung: 'Miete',
            kategorie: 'Lebensmittel',
            typ: buchungstypAusgabe,
            betrag: 1000,
          ));
    });
    await _oeffneAusgaben(tester);

    expect(find.text('Wocheneinkauf'), findsOneWidget);
    expect(find.text('Dauerauftrag'), findsOneWidget);
    expect(find.textContaining('Abbuchung'), findsNothing);
    final zelle =
        find.ancestor(of: find.text('Nur der Name'), matching: find.byType(Column)).first;
    expect(find.descendant(of: zelle, matching: find.byType(Text)), findsOneWidget);
    expect(find.text('ab 02/2027: ${euro(1050)}'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('die Zeile der Betragsänderung steht neben der Abbuchung', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      final miete = await db.into(db.ausgaben).insert(AusgabenCompanion.insert(
            bezeichnung: 'Miete',
            kategorie: 'Wohnen',
            art: 'Fix',
            betrag: 1000,
            intervall: 'monatlich',
          ));
      await db.into(db.ausgabenstaende).insert(AusgabenstaendeCompanion.insert(
            ausgabeId: miete,
            gueltigAb: DateTime.utc(2027, 2, 1),
            betrag: 1050,
          ));
      await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 11, 2),
            beschreibung: 'Miete November',
            kategorie: 'Wohnen',
            typ: buchungstypAusgabe,
            betrag: 1000,
          ));
    });
    await _oeffneAusgaben(tester);

    expect(find.text('Abbuchung November 2026 wie geplant'), findsOneWidget);
    expect(find.text('ab 02/2027: ${euro(1050)}'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('eine abweichende Abbuchung führt im Dialog zum neuen Betrag', (tester) async {
    await starteApp(tester, vorbereiten: _mappeMitMieteDezember());
    await _oeffneAusgaben(tester);
    await _tippe(tester, find.text('Warmmiete'));

    expect(find.text('Ausgabe bearbeiten'), findsOneWidget);
    expect(
      find.text('Abbuchung Dezember 2026: ${euro(1180)} – ${euro(30)} mehr als geplant '
          '(Buchung „Miete Dezember“).'),
      findsOneWidget,
    );

    // „Betrag ändern“ ist mit der Abbuchung und ihrem Monat vorbelegt.
    await _tippe(tester, find.text(_nebenaktion));
    expect(find.widgetWithText(TextFormField, '1.180,00'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '01.12.2026'), findsOneWidget);
    await _tippe(tester, find.widgetWithText(FilledButton, 'Betrag ändern'));

    // Beide Dialoge sind zu, und die Abbuchung passt jetzt zum Plan.
    expect(find.text('Ausgabe bearbeiten'), findsNothing);
    expect(find.text('Neuer Betrag'), findsNothing);
    final geplant = find.text('Abbuchung Dezember 2026 wie geplant');
    expect(geplant, findsOneWidget);
    expect(_farbe(tester, geplant), AppFarben.textSekundaer);
    await beendeApp(tester);
  });

  testWidgets('das Band kürzt lange Beschreibungen und lässt leere weg', (tester) async {
    const lang = 'SEPA-Lastschrift Wohnbau Musterstadt GmbH Miete Dezember 2026';
    expect(lang.length, 61);
    await starteApp(tester, vorbereiten: _mappeMitMieteDezember(beschreibung: lang));
    await _oeffneAusgaben(tester);
    await _tippe(tester, find.text('Warmmiete'));
    expect(
      find.text('Abbuchung Dezember 2026: ${euro(1180)} – ${euro(30)} mehr als geplant '
          '(Buchung „${lang.substring(0, 60)}…“).'),
      findsOneWidget,
    );
    await beendeApp(tester);

    await starteApp(tester, vorbereiten: _mappeMitMieteDezember(beschreibung: '   '));
    await _oeffneAusgaben(tester);
    await _tippe(tester, find.text('Warmmiete'));
    expect(
      find.text('Abbuchung Dezember 2026: ${euro(1180)} – ${euro(30)} mehr als geplant.'),
      findsOneWidget,
    );
    await beendeApp(tester);
  });

  testWidgets('eine Abbuchung wie geplant zeigt im Dialog kein Band', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneAusgaben(tester);
    await _tippe(tester, find.text('Warmmiete'));
    expect(find.text('Ausgabe bearbeiten'), findsOneWidget);
    expect(find.textContaining('als geplant'), findsNothing);
    expect(find.text(_nebenaktion), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('das Band bleibt, wenn bei offenem Dialog eine Buchung dazukommt', (tester) async {
    final db = await starteApp(tester, vorbereiten: _mappeMitMieteDezember());
    await _oeffneAusgaben(tester);
    await _tippe(tester, find.text('Warmmiete'));
    final band = find.textContaining('${euro(30)} mehr als geplant');
    expect(band, findsOneWidget);

    await tester.runAsync(() => db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 12, 2),
          beschreibung: 'Wocheneinkauf',
          kategorie: 'Lebensmittel',
          typ: buchungstypAusgabe,
          betrag: 80,
        )));
    await tester.pumpAndSettle();
    expect(band, findsOneWidget);
    expect(find.text('Ausgabe bearbeiten'), findsOneWidget);
    await beendeApp(tester);
  });
}
