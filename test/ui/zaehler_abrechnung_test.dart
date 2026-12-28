// Die Jahresabrechnung eines Zählers im Dialog: Was er vor dem Speichern sagt,
// steht danach in Tabelle, Kennzahlen und Terminen – auch nach einem
// berichtigten Ende und nach dem Löschen einer von zwei Abrechnungen.
import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:finanzplanung/domain/zaehler/preise.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_bereiche.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_hilfen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../data/erste_wohnung.dart';
import 'abrechnungen_daten.dart';
import 'test_app.dart';
import 'zaehler_daten.dart';

final _anfang = tag(2026, 1, 1);
final _sommer = tag(2026, 7, 1);
final _november = tag(2026, 11, 30);
final _silvester = tag(2026, 12, 31);
final _neujahr = tag(2027, 1, 1);
const _notiz = ZaehlerRepository.notizAbrechnung;

Preisstand _preis(DateTime ab, double arbeitspreis, {double abschlag = 80, double? faktor}) =>
    Preisstand(
      gueltigAb: ab,
      anbieter: 'Stadtwerke',
      tarif: 'Basis',
      abschlagMonat: abschlag,
      faktor: faktor ?? 1,
      bestandteile: [
        Preisbestandteil(
          bezeichnung: 'Arbeitspreis',
          art: Preisart.jeEinheit,
          betrag: arbeitspreis,
        ),
        const Preisbestandteil(bezeichnung: 'Grundpreis', art: Preisart.jeMonat, betrag: 10),
      ],
    );

/// Ein Stromzähler ab 01.01.2026 mit 1.000, 0,30 €/kWh und 10 € Grundpreis im
/// Monat; dazu die [ablesungen].
Future<int> _legeStromAn(
  AppDatenbank db, {
  List<(DateTime, double)> ablesungen = const [],
  double abschlag = 80,
}) async {
  final repo = ZaehlerRepository(db);
  final id = await repo.speichereZaehler(ZaehlerCompanion.insert(
    name: 'Strom',
    medium: 'Strom',
    einheit: const Value('kWh'),
    abrechnungsbeginn: Value(_anfang),
    standBeiBeginn: const Value(1000),
    objektId: Value(await ersteWohnung(db)),
  ));
  await repo.speicherePreisstand(zaehlerId: id, stand: _preis(_anfang, 0.3, abschlag: abschlag));
  for (final (datum, stand) in ablesungen) {
    await repo.speichereStand(zaehlerId: id, datum: datum, stand: stand);
  }
  return id;
}

Future<void> _halteFest(
  AppDatenbank db,
  int zaehler, {
  DateTime? von,
  required DateTime bis,
  double anfangsstand = 1000,
  required double endstand,
  double? kosten,
}) =>
    ZaehlerRepository(db).speichereAbrechnung(
      zaehlerId: zaehler,
      von: von ?? _anfang,
      bis: bis,
      anfangsstand: anfangsstand,
      endstand: endstand,
      kosten: kosten,
    );

String _ohneFesteLeerzeichen(String text) => text.replaceAll('\u00A0', ' ');

/// Die Zeile „Nachgerechnet: …“ des offenen Dialogs, sonst leer.
String _rechenzeile(WidgetTester tester) => [
      for (final t in tester.widgetList<Text>(find.byType(Text)))
        if (t.data?.startsWith('Nachgerechnet: ') ?? false) _ohneFesteLeerzeichen(t.data!),
    ].join('|');

/// Der Satz des Dialogs, wie ihn die Tabelle nach dem Speichern belegt.
String _satz(WidgetTester tester, String zaehler, {String einheit = 'kWh', int nr = 0}) {
  final v = zaehlerMit(tester, zaehler).abrechnungen[nr].vergleich;
  return _ohneFesteLeerzeichen(
    'Nachgerechnet: ${mengeText(v.verbrauch, einheit)} in ${v.tage} Tagen, '
    'Kosten ${euro(v.kostenLautApp)}, Abschläge ${euro(v.abschlaegeLautApp)}. '
    'Danach: ${v.abschlaegeLautApp < v.kostenLautApp ? 'Nachzahlung' : 'Guthaben'} '
    '${euro((v.abschlaegeLautApp - v.kostenLautApp).abs())}.',
  );
}

Future<void> _oeffne(WidgetTester tester, String zeitraum) =>
    tippe(tester, find.textContaining(zeitraum));

Future<void> _trageEin(WidgetTester tester, String bezeichnung, String wert) async {
  await tester.enterText(feld(bezeichnung), wert);
  await tester.pumpAndSettle();
}

Future<void> _speichere(WidgetTester tester, {bool trotzdem = false}) async {
  await tippe(tester, find.text('Speichern'));
  if (trotzdem) await tippe(tester, find.text('Trotzdem speichern'));
  expect(find.byType(Dialog), findsNothing);
}

/// Alle Ablesungen des Zählers, älteste zuerst.
List<(DateTime, double, String)> _staende(WidgetTester tester, String zaehler) => [
      for (final a in zaehlerMit(tester, zaehler).ablesungen)
        (a.zeile.datum, a.zeile.stand, a.zeile.notiz),
    ];

(DateTime?, double?) _beginn(WidgetTester tester, String zaehler) {
  final z = zaehlerMit(tester, zaehler).zeile;
  return (z.abrechnungsbeginn, z.standBeiBeginn);
}

Map<String, DateTime> _termine(WidgetTester tester) => {
      for (final t in behaelter(tester).read(terminlisteProvider).requireValue.termine)
        t.eintrag.bezeichnung: t.datum,
    };

List<(String, String?)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte))) (k.wert, k.zusatz),
    ];

void main() {
  group('Ende berichtigt', () {
    testWidgets('ein vertipptes Jahr: Kennzahlen, Termin und Abschließen stimmen danach',
        (tester) async {
      final db = await starteZaehler(
        tester,
        (db) => _legeStromAn(db, ablesungen: [(_sommer, 2000)]),
        heute: tag(2027, 2, 20),
      );
      await oeffneModul(tester, 'Abrechnungen');
      await tippe(tester, find.widgetWithText(FilledButton, 'Abrechnung festhalten'));
      await _trageEin(tester, 'bis', '31.12.2027');
      await _trageEin(tester, 'Stand am Ende', '3200');
      await _speichere(tester);
      expect(_staende(tester, 'Strom'), [
        (_sommer, 2000.0, ''),
        (tag(2027, 12, 31), 3200.0, _notiz),
      ]);

      await _oeffne(tester, '01.01.2026 – 31.12.2027');
      await _trageEin(tester, 'bis', '31.12.2026');
      final zeile = _rechenzeile(tester);
      expect(find.text('Danach beginnt das Abrechnungsjahr am 01.01.2027 mit 3.200 kWh.'),
          findsOneWidget);
      await _speichere(tester);

      expect(zeile, startsWith(_satz(tester, 'Strom')));
      expect(find.textContaining('01.01.2026 – 31.12.2026'), findsOneWidget);
      expect(_staende(tester, 'Strom'), [(_sommer, 2000.0, ''), (_silvester, 3200.0, _notiz)]);
      expect(_beginn(tester, 'Strom'), (_neujahr, 3200.0));
      final stand = zaehlerMit(tester, 'Strom').stand;
      expect(
        (stand.letzteAblesung, stand.prognoseJahresverbrauch, stand.prognoseJahreskosten),
        (_silvester, null, null),
      );
      expect(stand.naechsteAblesung, tag(2027, 2, 4));
      expect(_termine(tester)['Zählerablesung: Strom'], tag(2027, 2, 4));

      await zeigeBereich(tester, 'Zähler');
      final karten = _kennzahlen(tester);
      expect(karten[2].$2, 'noch keine Prognose');
      expect(karten[3], ('04.02.2027', 'Strom · überfällig'));

      // Keine spätere Ablesung steht dem Abschließen im Weg.
      await schliesseAb(tester, db, 'Strom', tag(2027, 2, 20), stand: 3300);
      expect(zaehlerMit(tester, 'Strom').istAbgeschlossen, isTrue);
      await beendeApp(tester);
    });

    testWidgets('einen Monat früher: kein Dezember ohne Verbrauch, keine Prognose von null',
        (tester) async {
      await starteZaehler(tester, (db) async {
        final id = await _legeStromAn(db, ablesungen: [(_sommer, 2000)]);
        await _halteFest(db, id, bis: _silvester, endstand: 3200);
      }, heute: tag(2027, 2, 20));
      await oeffneModul(tester, 'Abrechnungen');
      await _oeffne(tester, '01.01.2026 – 31.12.2026');
      await _trageEin(tester, 'bis', '30.11.2026');
      final zeile = _rechenzeile(tester);
      await _speichere(tester);
      expect(zeile, startsWith(_satz(tester, 'Strom')));
      expect(_staende(tester, 'Strom'), [(_sommer, 2000.0, ''), (_november, 3200.0, _notiz)]);
      expect(_beginn(tester, 'Strom'), (tag(2026, 12, 1), 3200.0));
      expect(zaehlerMit(tester, 'Strom').stand.prognoseJahresverbrauch, isNull);

      // Und wieder zurück: am Schluss steht genau eine Ablesung der Abrechnung.
      await _oeffne(tester, '01.01.2026 – 30.11.2026');
      await _trageEin(tester, 'bis', '31.12.2026');
      await _speichere(tester);
      expect(_staende(tester, 'Strom'), [(_sommer, 2000.0, ''), (_silvester, 3200.0, _notiz)]);
      expect(_beginn(tester, 'Strom'), (_neujahr, 3200.0));
      await beendeApp(tester);
    });

    testWidgets('am neuen Ende steht eine fremde Ablesung: Rückfrage, sie bleibt', (tester) async {
      await starteZaehler(tester, (db) async {
        final id = await _legeStromAn(db, ablesungen: [(_sommer, 2000), (_november, 2990)]);
        await _halteFest(db, id, bis: _silvester, endstand: 3200);
        // Zwischen altem und neuem Ende wechselt der Preis.
        await ZaehlerRepository(db)
            .speicherePreisstand(zaehlerId: id, stand: _preis(_november, 0.5));
      }, heute: tag(2027, 2, 20));
      await oeffneModul(tester, 'Abrechnungen');
      await _oeffne(tester, '01.01.2026 – 31.12.2026');
      await _trageEin(tester, 'bis', '30.11.2026');
      await _trageEin(tester, 'Stand am Ende', '3000');
      // 1.990 zu 0,30 € und die letzten 10 am 30.11. zu 0,50 €, dazu der Grundpreis.
      expect(597 + 5 + 120 * 334 / 365, closeTo(711.81, 0.005));
      final zeile = _rechenzeile(tester);
      expect(zeile, contains('2.000 kWh in 334 Tagen, Kosten 711,81 €'));
      await tippe(tester, find.text('Speichern'));
      expect(
        find.textContaining('Am 30.11.2026 sind 2.990 kWh abgelesen, hier stehen 3.000 kWh. '
            'Die Ablesung bleibt, wie sie ist.'),
        findsOneWidget,
      );
      await tippe(tester, find.text('Trotzdem speichern'));
      expect(zeile, startsWith(_satz(tester, 'Strom')));
      expect(_staende(tester, 'Strom'), [(_sommer, 2000.0, ''), (_november, 2990.0, '')]);
      await beendeApp(tester);
    });

    testWidgets('abgeschlossener Zähler: Der Stand vom letzten Tag bleibt', (tester) async {
      await starteZaehler(tester, (db) async {
        final id = await _legeStromAn(db, ablesungen: [(_sommer, 2000)]);
        await ZaehlerRepository(db).schliesseZaehlerAb(
          id: id,
          am: _silvester,
          name: 'Strom',
          stand: 3200,
          schlussabrechnung: (quote: null),
        );
      }, heute: tag(2027, 2, 20));
      await oeffneModul(tester, 'Abrechnungen');
      await _oeffne(tester, '01.01.2026 – 31.12.2026');
      await _trageEin(tester, 'bis', '15.12.2026');
      await _trageEin(tester, 'Stand am Ende', '3100');
      final zeile = _rechenzeile(tester);
      await _speichere(tester);
      expect(zeile, startsWith(_satz(tester, 'Strom')));
      expect(_staende(tester, 'Strom'), [
        (_sommer, 2000.0, ''),
        (tag(2026, 12, 15), 3100.0, _notiz),
        (_silvester, 3200.0, _notiz),
      ]);
      expect(zaehlerMit(tester, 'Strom').ablesungen.last.verbrauch.verbrauch, 100);

      // Wieder zurück mit einem anderen Endstand: Was die Rückfrage sagt, gilt.
      await _oeffne(tester, '01.01.2026 – 15.12.2026');
      await _trageEin(tester, 'bis', '31.12.2026');
      await _trageEin(tester, 'Stand am Ende', '3250');
      final zurueck = _rechenzeile(tester);
      await tippe(tester, find.text('Speichern'));
      expect(
        find.textContaining('Am 31.12.2026 sind 3.200 kWh abgelesen, hier stehen 3.250 kWh. '
            'Die Ablesung bleibt, wie sie ist.'),
        findsOneWidget,
      );
      await tippe(tester, find.text('Trotzdem speichern'));
      expect(zurueck, startsWith(_satz(tester, 'Strom')));
      expect(_staende(tester, 'Strom'), [
        (_sommer, 2000.0, ''),
        (tag(2026, 12, 15), 3100.0, _notiz),
        (_silvester, 3200.0, _notiz),
      ]);
      expect(_beginn(tester, 'Strom'), (_neujahr, 3250.0));
      await beendeApp(tester);
    });
  });

  group('Ende berichtigt, und eine andere endet später', () {
    final ende2024 = tag(2024, 12, 31);
    final ende2025 = tag(2025, 12, 31);

    /// Strom ab 01.01.2026 mit 1.000 aus der Abrechnung 2025 von 800 bis 1.000.
    Future<int> mit2025(AppDatenbank db, {double? neuerStand}) async {
      final id = await _legeStromAn(db);
      if (neuerStand != null) {
        await ZaehlerRepository(db).speichereStand(
            zaehlerId: id, datum: ende2025, stand: 1000, neuerStand: neuerStand);
      }
      await _halteFest(db, id,
          von: tag(2025, 1, 1), bis: ende2025, anfangsstand: 800, endstand: 1000);
      return id;
    }

    Future<void> halte2024(AppDatenbank db, int id, DateTime bis) =>
        _halteFest(db, id, von: tag(2024, 1, 1), bis: bis, anfangsstand: 500, endstand: 800);

    /// Der Satz des offenen Dialogs zum Beginn, sonst leer.
    String satz(WidgetTester tester) => [
          for (final t in tester.widgetList<Text>(find.byType(Text)))
            if (t.data case final text?
                when text.contains('beginnt das Abrechnungsjahr') ||
                    text.contains('Das neue Jahr beginnt') ||
                    text.contains('Es beginnt kein neues'))
              _ohneFesteLeerzeichen(text),
        ].join('|');

    testWidgets('ein vertipptes Jahr beim Nachtragen: Beginn, Prognose und Termin wie zuvor',
        (tester) async {
      final db = await starteZaehler(tester, mit2025, heute: tag(2027, 2, 20));
      await oeffneModul(tester, 'Abrechnungen');
      expect(_beginn(tester, 'Strom'), (_anfang, 1000.0));
      // Die Prognose, wie sie ohne das Nachtragen lautet: 2.400 kWh vom
      // 01.01.2026 bis zum 20.02.2027, in 415 Tagen.
      final strom = zaehlerMit(tester, 'Strom').zeile.id;
      await inDb(
        tester,
        () => ZaehlerRepository(db)
            .speichereStand(zaehlerId: strom, datum: tag(2027, 2, 20), stand: 3400),
      );
      final stand = zaehlerMit(tester, 'Strom').stand;
      final richtig = (stand.prognoseJahresverbrauch, stand.prognoseJahreskosten);
      expect(richtig.$1, closeTo(2400 / 415 * 365, 1e-6));
      expect(richtig.$2, closeTo(2400 / 415 * 365 * 0.3 + 120, 1e-6));
      final termine = _termine(tester);

      await tippe(tester, find.widgetWithText(FilledButton, 'Abrechnung festhalten'));
      await _trageEin(tester, 'Zeitraum von', '01.01.2024');
      await _trageEin(tester, 'bis', '31.12.2026');
      await _trageEin(tester, 'Stand zu Beginn', '500');
      await _trageEin(tester, 'Stand am Ende', '800');
      expect(satz(tester), 'Danach beginnt das Abrechnungsjahr am 01.01.2027 mit 800 kWh.');
      await _speichere(tester, trotzdem: true);
      expect(_beginn(tester, 'Strom'), (_neujahr, 800.0));
      // 2.600 kWh in 50 Tagen.
      final vertippt = zaehlerMit(tester, 'Strom').stand;
      expect(vertippt.prognoseJahresverbrauch, closeTo(18980, 1e-6));
      expect(vertippt.prognoseJahreskosten, closeTo(5814, 1e-6));

      await _oeffne(tester, '01.01.2024 – 31.12.2026');
      await _trageEin(tester, 'bis', '31.12.2024');
      expect(satz(tester), 'Danach beginnt das Abrechnungsjahr am 01.01.2026 mit 1.000 kWh.');
      await _speichere(tester);

      expect(_beginn(tester, 'Strom'), (_anfang, 1000.0));
      expect(_staende(tester, 'Strom'), [
        (ende2024, 800.0, _notiz),
        (ende2025, 1000.0, _notiz),
        (tag(2027, 2, 20), 3400.0, ''),
      ]);
      final danach = zaehlerMit(tester, 'Strom').stand;
      expect((danach.prognoseJahresverbrauch, danach.prognoseJahreskosten), richtig);
      expect(_termine(tester), termine);
      expect(find.byType(FehlendeAbrechnungenBand), findsOneWidget);
      await zeigeBereich(tester, 'Zähler');
      // Zwölf Abschläge zu 80 € gegen 2.110,84 × 0,30 € und 120 € Grundpreis.
      expect(960 - (2400 / 415 * 365 * 0.3 + 120), closeTo(206.75, 0.005));
      expect(_kennzahlen(tester)[2].$1, euroMitVorzeichen(206.75));

      // Noch einmal geöffnet sagt der Dialog nichts mehr zum Beginn, und das
      // Löschen ändert ihn nicht.
      await zeigeBereich(tester, 'Abrechnungen');
      await _oeffne(tester, '01.01.2024 – 31.12.2024');
      expect(satz(tester), '');
      await tippe(tester, find.text('Löschen'));
      expect(find.text('Die Abrechnung 01.01.2024 – 31.12.2024 wird gelöscht.'), findsOneWidget);
      await tippe(tester, find.text('Löschen').last);
      expect(_beginn(tester, 'Strom'), (_anfang, 1000.0));
      await beendeApp(tester);
    });

    testWidgets('Tausch am Ende der spätesten: Der Dialog nennt den Stand des neuen Zählers',
        (tester) async {
      await starteZaehler(tester, (db) async {
        await halte2024(db, await mit2025(db, neuerStand: 5), _silvester);
      }, heute: tag(2027, 2, 20));
      await oeffneModul(tester, 'Abrechnungen');
      expect(_beginn(tester, 'Strom'), (_neujahr, 800.0));
      await _oeffne(tester, '01.01.2024 – 31.12.2026');
      await _trageEin(tester, 'bis', '31.12.2024');
      expect(satz(tester), 'Tausch am 31.12.2025: Das neue Jahr beginnt mit 5 kWh.');
      await _speichere(tester);
      expect(_beginn(tester, 'Strom'), (_anfang, 5.0));
      await beendeApp(tester);
    });

    testWidgets('abgeschlossener Zähler: der Satz mit „Wieder öffnen“', (tester) async {
      final db = await starteZaehler(tester, (db) async {
        final id = await mit2025(db);
        await halte2024(db, id, _silvester);
        await ZaehlerRepository(db)
            .schliesseZaehlerAb(id: id, am: tag(2027, 1, 31), name: 'Strom', stand: 3400);
      }, heute: tag(2027, 2, 20));
      await oeffneModul(tester, 'Abrechnungen');
      await _oeffne(tester, '01.01.2024 – 31.12.2026');
      await _trageEin(tester, 'bis', '31.12.2024');
      expect(satz(tester),
          'Nach „Wieder öffnen“ beginnt das Abrechnungsjahr am 01.01.2026 mit 1.000 kWh.');
      await _speichere(tester);
      expect(_beginn(tester, 'Strom'), (_anfang, 1000.0));
      final id = zaehlerMit(tester, 'Strom').zeile.id;
      await inDb(tester, () => ZaehlerRepository(db).oeffneZaehlerWieder(id));
      expect(_beginn(tester, 'Strom'), (_anfang, 1000.0));
      await beendeApp(tester);
    });

    testWidgets('stammt der Beginn nicht aus ihr, sagt der Dialog nichts und nichts ändert sich',
        (tester) async {
      await starteZaehler(tester, (db) async {
        await halte2024(db, await mit2025(db), _silvester);
        await db.update(db.zaehler).write(ZaehlerCompanion(
              abrechnungsbeginn: Value(tag(2027, 1, 2)),
              standBeiBeginn: const Value(810),
            ));
      }, heute: tag(2027, 2, 20));
      await oeffneModul(tester, 'Abrechnungen');
      await _oeffne(tester, '01.01.2024 – 31.12.2026');
      await _trageEin(tester, 'bis', '31.12.2024');
      expect(satz(tester), '');
      await _speichere(tester);
      expect(_beginn(tester, 'Strom'), (tag(2027, 1, 2), 810.0));
      await beendeApp(tester);
    });

    testWidgets('Satz und Rechenzeile folgen dem, was bei offenem Dialog dazukommt',
        (tester) async {
      final db = await starteZaehler(tester, (db) async {
        await halte2024(db, await mit2025(db), _silvester);
      }, heute: tag(2027, 2, 20));
      await oeffneModul(tester, 'Abrechnungen');
      final repo = ZaehlerRepository(db);
      final id = zaehlerMit(tester, 'Strom').zeile.id;
      await _oeffne(tester, '01.01.2024 – 31.12.2026');
      await _trageEin(tester, 'bis', '30.06.2026');
      await _trageEin(tester, 'Stand am Ende', '900');
      expect(satz(tester), 'Danach beginnt das Abrechnungsjahr am 01.07.2026 mit 900 kWh.');
      final vorher = _rechenzeile(tester);
      expect(vorher, contains('400 kWh in 912 Tagen'));

      // Eine spätere Abrechnung bestimmt jetzt den Beginn, ein Tausch mitten im
      // Zeitraum den Verbrauch: 500 bis 1.000 und danach 5 bis 900.
      await inDb(
        tester,
        () => repo.speichereAbrechnung(
          zaehlerId: id,
          von: _sommer,
          bis: _november,
          anfangsstand: 900,
          endstand: 1500,
        ),
      );
      final alt = zaehlerMit(tester, 'Strom')
          .ablesungen
          .singleWhere((a) => a.zeile.datum == ende2025)
          .zeile;
      await inDb(
        tester,
        () => repo.speichereStand(
          zaehlerId: id,
          datum: ende2025,
          stand: 1000,
          neuerStand: 5,
          notiz: _notiz,
          id: alt.id,
        ),
      );
      expect(satz(tester), 'Danach beginnt das Abrechnungsjahr am 01.12.2026 mit 1.500 kWh.');
      final zeile = _rechenzeile(tester);
      expect(zeile, contains('1.395 kWh in 912 Tagen'));
      await _speichere(tester, trotzdem: true);
      expect(_beginn(tester, 'Strom'), (tag(2026, 12, 1), 1500.0));
      expect(zeile, startsWith(_satz(tester, 'Strom', nr: 1)));
      await beendeApp(tester);
    });

    testWidgets('Satz und Löschfrage folgen auch der eigenen Abrechnung von jetzt',
        (tester) async {
      final db = await starteZaehler(tester, (db) async {
        await halte2024(db, await mit2025(db), ende2024);
      }, heute: tag(2027, 2, 20));
      await oeffneModul(tester, 'Abrechnungen');
      final eigene = zaehlerMit(tester, 'Strom')
          .abrechnungszeilen
          .singleWhere((a) => a.bis == ende2024);
      await _oeffne(tester, '01.01.2024 – 31.12.2024');
      expect(satz(tester), '');

      // Dieselbe Abrechnung bekommt daneben ein späteres Ende.
      await inDb(
        tester,
        () => ZaehlerRepository(db).speichereAbrechnung(
          zaehlerId: eigene.zaehlerId,
          von: eigene.von,
          bis: _silvester,
          anfangsstand: 500,
          endstand: 810,
          id: eigene.id,
        ),
      );
      expect(_beginn(tester, 'Strom'), (_neujahr, 810.0));
      expect(satz(tester), 'Danach beginnt das Abrechnungsjahr am 01.01.2026 mit 1.000 kWh.');
      await tippe(tester, find.text('Löschen'));
      expect(
        find.text('Die Abrechnung 01.01.2024 – 31.12.2026 wird gelöscht. Hat sie das laufende '
            'Abrechnungsjahr bestimmt, beginnt es wieder am 01.01.2026.'),
        findsOneWidget,
      );
      await tippe(tester, find.text('Abbrechen').last);
      await _speichere(tester);
      expect(_beginn(tester, 'Strom'), (_anfang, 1000.0));
      await beendeApp(tester);
    });

    testWidgets('während des Speicherns bleibt stehen, was der Dialog gesagt hat',
        (tester) async {
      await starteZaehler(tester, (db) async {
        await halte2024(db, await mit2025(db), _silvester);
      }, heute: tag(2027, 2, 20));
      await oeffneModul(tester, 'Abrechnungen');
      await _oeffne(tester, '01.01.2024 – 31.12.2026');
      await _trageEin(tester, 'bis', '31.12.2024');
      final vorher = satz(tester);
      expect(vorher, isNotEmpty);
      await tester.ensureVisible(find.text('Speichern'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Speichern'));
      var gesehen = 0;
      for (var i = 0; i < 200 && find.byType(Dialog).evaluate().isNotEmpty; i++) {
        expect(satz(tester), vorher);
        gesehen++;
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(gesehen, greaterThan(1));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(_beginn(tester, 'Strom'), (_anfang, 1000.0));
      await beendeApp(tester);
    });
  });

  group('Von zwei Abrechnungen eine gelöscht', () {
    const zumBeginn = 'Hat sie das laufende Abrechnungsjahr bestimmt, beginnt es wieder am ';

    /// Öffnet die Löschfrage der Abrechnung [ziel], prüft den ganzen Text und
    /// löscht.
    Future<void> loesche(
      WidgetTester tester,
      Finder ziel,
      String zeitraum, {
      required String? beginn,
    }) async {
      await tippe(tester, ziel);
      await tippe(tester, find.text('Löschen'));
      expect(
        find.text('Die Abrechnung $zeitraum wird gelöscht.'
            '${beginn == null ? '' : ' $zumBeginn$beginn.'}'),
        findsOneWidget,
      );
      await tippe(tester, find.text('Löschen').last);
      expect(find.byType(Dialog), findsNothing);
    }

    testWidgets('ohne andere Abrechnung beginnt das Jahr wieder mit dem Zeitraum',
        (tester) async {
      await starteZaehler(tester, (db) async {
        final id = await _legeStromAn(db, ablesungen: [(_sommer, 2000)]);
        await _halteFest(db, id, bis: _silvester, endstand: 3200);
      }, heute: tag(2027, 2, 20));
      await oeffneModul(tester, 'Abrechnungen');
      await loesche(
        tester,
        find.textContaining('01.01.2026 – 31.12.2026'),
        '01.01.2026 – 31.12.2026',
        beginn: '01.01.2026',
      );
      expect(_beginn(tester, 'Strom'), (_anfang, 1000.0));
      expect(find.byType(FehlendeAbrechnungenBand), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('mit gleichem Ende: Das Jahr bleibt abgerechnet, die Frage sagt nichts dazu',
        (tester) async {
      await starteZaehler(tester, (db) async {
        final id = await _legeStromAn(db, ablesungen: [(_sommer, 2000)]);
        await _halteFest(db, id, bis: _silvester, endstand: 3200, kosten: 780);
        await _halteFest(db, id, bis: _silvester, endstand: 3200, kosten: 790);
      }, heute: tag(2027, 2, 20));
      await oeffneModul(tester, 'Abrechnungen');
      await loesche(
        tester,
        find.text(euro(790)),
        '01.01.2026 – 31.12.2026',
        beginn: null,
      );
      expect(find.text(euro(780)), findsWidgets);
      expect(_beginn(tester, 'Strom'), (_neujahr, 3200.0));
      expect(find.byType(FehlendeAbrechnungenBand), findsNothing);
      expect(_termine(tester), isNot(contains('Jahresrechnung erwartet: Strom')));
      expect(_termine(tester)['Abrechnungsjahr endet: Strom'], tag(2027, 12, 31));
      await beendeApp(tester);
    });

    testWidgets('endet die andere früher, nennt die Frage den Tag nach ihr', (tester) async {
      await starteZaehler(tester, (db) async {
        final id = await _legeStromAn(db, ablesungen: [(_sommer, 2000)]);
        await _halteFest(db, id, bis: _november, endstand: 3000);
        await _halteFest(db, id, bis: _silvester, endstand: 3200);
      }, heute: tag(2027, 2, 20));
      await oeffneModul(tester, 'Abrechnungen');
      await loesche(
        tester,
        find.textContaining('01.01.2026 – 31.12.2026'),
        '01.01.2026 – 31.12.2026',
        beginn: '01.12.2026',
      );
      expect(_beginn(tester, 'Strom'), (tag(2026, 12, 1), 3000.0));
      expect(find.byType(FehlendeAbrechnungenBand), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('hat sie das Jahr nicht bestimmt, sagt die Frage nichts zum Beginn',
        (tester) async {
      await starteZaehler(tester, (db) async {
        final id = await _legeStromAn(db, ablesungen: [(_sommer, 2000)]);
        await _halteFest(db, id, bis: _november, endstand: 3000);
        await _halteFest(db, id, bis: _silvester, endstand: 3200);
      }, heute: tag(2027, 2, 20));
      await oeffneModul(tester, 'Abrechnungen');
      await loesche(
        tester,
        find.textContaining('01.01.2026 – 30.11.2026'),
        '01.01.2026 – 30.11.2026',
        beginn: null,
      );
      expect(_beginn(tester, 'Strom'), (_neujahr, 3200.0));
      await beendeApp(tester);
    });

    testWidgets('die mit dem späteren Anfang gelöscht: Der Verbrauch bis zum Sommer bleibt',
        (tester) async {
      await starteZaehler(tester, (db) async {
        final id = await _legeStromAn(db, ablesungen: [(_sommer, 2000)]);
        await _halteFest(db, id, bis: _silvester, endstand: 3200);
        await _halteFest(db, id,
            von: tag(2026, 3, 1), bis: _silvester, anfangsstand: 1300, endstand: 3200);
      }, heute: tag(2027, 2, 20));
      await oeffneModul(tester, 'Abrechnungen');
      List<double?> verbrauch() => [
            for (final a in zaehlerMit(tester, 'Strom').ablesungen) a.verbrauch.verbrauch,
          ];
      expect(verbrauch(), [1000, 1200]);
      await loesche(
        tester,
        find.textContaining('01.03.2026 – 31.12.2026'),
        '01.03.2026 – 31.12.2026',
        beginn: null,
      );
      expect(_beginn(tester, 'Strom'), (_neujahr, 3200.0));
      expect(verbrauch(), [1000, 1200]);
      await beendeApp(tester);
    });
  });

  group('Die Rechenzeile vor dem Speichern', () {
    testWidgets('neu, Preiswechsel nach der letzten Ablesung', (tester) async {
      await starteZaehler(tester, (db) async {
        final id = await _legeStromAn(db, abschlag: 100);
        await ZaehlerRepository(db).speicherePreisstand(
            zaehlerId: id, stand: _preis(_sommer, 0.4, abschlag: 100));
      }, heute: tag(2027, 1, 10));
      await oeffneModul(tester, 'Abrechnungen');
      await tippe(tester, find.widgetWithText(FilledButton, 'Abrechnung festhalten'));
      await _trageEin(tester, 'Stand am Ende', '4500');
      // Mit der Ablesung am 31.12. verteilen sich 3.500 kWh auf 364 Tage: 181 zu
      // 0,30 € und 183 zu 0,40 €, dazu 120 € Grundpreis.
      expect(3500 * (181 * 0.3 + 183 * 0.4) / 364 + 120, closeTo(1345.96, 0.005));
      const satz = 'Nachgerechnet: 3.500 kWh in 365 Tagen, Kosten 1.345,96 €, '
          'Abschläge 1.200,00 €. Danach: Nachzahlung 145,96 €.';
      expect(_rechenzeile(tester), satz);
      await _speichere(tester);
      expect(find.text(euro(1345.96)), findsOneWidget);
      expect(find.text(euroMitVorzeichen(-145.96)), findsOneWidget);
      await _oeffne(tester, '01.01.2026 – 31.12.2026');
      expect(_rechenzeile(tester), satz);
      await beendeApp(tester);
    });

    testWidgets('geänderter Endstand, Preiswechsel am letzten Tag', (tester) async {
      await starteZaehler(tester, (db) async {
        final id = await _legeStromAn(
          db,
          ablesungen: [(_sommer, 2000), (tag(2026, 12, 1), 3000)],
        );
        await _halteFest(db, id, bis: _silvester, endstand: 3200);
        await ZaehlerRepository(db)
            .speicherePreisstand(zaehlerId: id, stand: _preis(_silvester, 0.5));
      }, heute: tag(2027, 1, 10));
      await oeffneModul(tester, 'Abrechnungen');
      await _oeffne(tester, '01.01.2026 – 31.12.2026');
      await _trageEin(tester, 'Stand am Ende', '3700');
      // 2.700 kWh bis zur Ablesung am 31.12., alle zu 0,30 €, dazu 120 €.
      expect(2700 * 0.3 + 120, closeTo(930, 1e-9));
      const satz = 'Nachgerechnet: 2.700 kWh in 365 Tagen, Kosten 930,00 €, '
          'Abschläge 960,00 €. Danach: Guthaben 30,00 €.';
      expect(_rechenzeile(tester), satz);
      // Auch mit einem eigenen Betrag zählen die nachgerechneten Kosten.
      await _trageEin(tester, 'Gezahlte Abschläge', '900');
      expect(_rechenzeile(tester),
          '$satz Mit den Beträgen der Abrechnung: Nachzahlung 30,00 €.');
      await _trageEin(tester, 'Gezahlte Abschläge', '');
      await _speichere(tester);
      expect(find.text(euro(930)), findsOneWidget);
      expect(find.text(euroMitVorzeichen(30)), findsOneWidget);
      await _oeffne(tester, '01.01.2026 – 31.12.2026');
      expect(_rechenzeile(tester), satz);
      await beendeApp(tester);
    });

    testWidgets('„Jahr abrechnen …“: bei jedem Zähler der Reihe', (tester) async {
      await starteZaehler(tester, (db) async {
        await ladeEineWohnung(db);
        for (final z in await db.select(db.zaehler).get()) {
          if (z.istVorrat) continue;
          await ZaehlerRepository(db).speicherePreisstand(
              zaehlerId: z.id, stand: _preis(tag(2026, 12, 20), 0.6));
        }
      }, heute: tag(2027, 2, 20));
      await oeffneModul(tester, 'Abrechnungen');
      await tippe(tester, find.text('Jahr abrechnen …'));
      await _trageEin(tester, 'Stand am Ende', '3200');
      final strom = _rechenzeile(tester);
      await tippe(tester, find.text('Weiter mit Gas'));
      await _trageEin(tester, 'Stand am Ende', '3300');
      final gas = _rechenzeile(tester);
      await _speichere(tester);
      expect(strom, _satz(tester, 'Strom'));
      expect(gas, _satz(tester, 'Gas', einheit: 'm³'));
      await beendeApp(tester);
    });

    testWidgets('Gas mit Umrechnung', (tester) async {
      await starteZaehler(tester, (db) async {
        final repo = ZaehlerRepository(db);
        final id = await repo.speichereZaehler(ZaehlerCompanion.insert(
          name: 'Gas',
          medium: 'Gas',
          einheit: const Value('m³'),
          abrechnungseinheit: const Value('kWh'),
          abrechnungsbeginn: Value(_anfang),
          standBeiBeginn: const Value(1000),
          objektId: Value(await ersteWohnung(db)),
        ));
        await repo.speicherePreisstand(zaehlerId: id, stand: _preis(_anfang, 0.1, faktor: 10));
        await repo.speicherePreisstand(zaehlerId: id, stand: _preis(_silvester, 0.2, faktor: 10));
        await _halteFest(db, id, bis: _silvester, endstand: 1500);
      }, heute: tag(2027, 1, 10));
      await oeffneModul(tester, 'Abrechnungen');
      await _oeffne(tester, '01.01.2026 – 31.12.2026');
      await _trageEin(tester, 'Stand am Ende', '1600');
      // 600 m³ × 10 kWh × 0,10 € und 120 € Grundpreis.
      final zeile = _rechenzeile(tester);
      expect(zeile, contains('600 m³ in 365 Tagen, Kosten 720,00 €'));
      await _speichere(tester);
      expect(zeile, _satz(tester, 'Gas', einheit: 'm³'));
      await beendeApp(tester);
    });

    testWidgets('mit Anteil: Auch „Unser Anteil“ folgt', (tester) async {
      await starteZaehler(tester, (db) async {
        await ladeEineWohnung(db);
        final w = await legeZweiWohnungenAn(db);
        final id = await legeZaehlerAn(db, w.ferienhaus, 'Strom Ferienhaus', mitQuote: true);
        await ZaehlerRepository(db)
            .speicherePreisstand(zaehlerId: id, stand: _preis(_silvester, 0.5));
        await ZaehlerRepository(db).speichereAbrechnung(
          zaehlerId: id,
          von: _anfang,
          bis: _silvester,
          anfangsstand: 1000,
          endstand: 3200,
          quote: const Value(0.5),
        );
      }, heute: tag(2027, 1, 10));
      await oeffneModul(tester, 'Abrechnungen');
      await tippe(tester, find.text('Ferienhaus').last);
      await _oeffne(tester, '01.01.2026 – 31.12.2026');
      await _trageEin(tester, 'Stand am Ende', '3700');
      expect(
        _rechenzeile(tester),
        'Nachgerechnet: 2.700 kWh in 365 Tagen, Kosten 930,00 €, Abschläge 960,00 €. '
        'Danach: Guthaben 30,00 €. Unser Anteil (½): Guthaben 15,00 €.',
      );
      await _speichere(tester);
      expect(find.text(euro(465)), findsOneWidget);
      expect(find.text(euroMitVorzeichen(15)), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('Tausch am letzten Tag und einer mitten im Jahr', (tester) async {
      await starteZaehler(tester, (db) async {
        final repo = ZaehlerRepository(db);
        final id = await _legeStromAn(db);
        await repo.speichereStand(zaehlerId: id, datum: _sommer, stand: 2000, neuerStand: 10);
        await repo.speichereStand(
            zaehlerId: id, datum: _silvester, stand: 1210, neuerStand: 5, notiz: _notiz);
        await repo.speicherePreisstand(zaehlerId: id, stand: _preis(_silvester, 0.5));
        await _halteFest(db, id, bis: _silvester, endstand: 1210);
      }, heute: tag(2027, 1, 10));
      expect(_beginn(tester, 'Strom'), (_neujahr, 5.0));
      await oeffneModul(tester, 'Abrechnungen');
      await _oeffne(tester, '01.01.2026 – 31.12.2026');
      await _trageEin(tester, 'Stand am Ende', '1310');
      // 1.000 am alten und 1.300 am neuen Zähler, alle zu 0,30 €.
      final zeile = _rechenzeile(tester);
      expect(zeile, contains('2.300 kWh in 365 Tagen, Kosten 810,00 €'));
      await _speichere(tester);
      expect(zeile, startsWith(_satz(tester, 'Strom')));
      expect(_beginn(tester, 'Strom'), (_neujahr, 5.0));

      // Mit früherem Ende bleibt die Ablesung vom Tag des Tauschs.
      await _oeffne(tester, '01.01.2026 – 31.12.2026');
      await _trageEin(tester, 'bis', '30.11.2026');
      await _trageEin(tester, 'Stand am Ende', '1200');
      final frueher = _rechenzeile(tester);
      await _speichere(tester);
      expect(frueher, startsWith(_satz(tester, 'Strom')));
      expect(_staende(tester, 'Strom'), [
        (_sommer, 2000.0, ''),
        (_november, 1200.0, _notiz),
        (_silvester, 1310.0, _notiz),
      ]);
      expect(_beginn(tester, 'Strom'), (tag(2026, 12, 1), 1200.0));
      await beendeApp(tester);
    });
  });
}
