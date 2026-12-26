import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart' show uhrProvider;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/posten_repository.dart';
import 'package:finanzplanung/data/seed/parameter_seed.dart';
import 'package:finanzplanung/data/seed/parameterlieferungen.dart';
import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:finanzplanung/data/zuschuesse_repository.dart';
import 'package:finanzplanung/domain/parameter/parameterlieferung.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:finanzplanung/domain/zuschuesse/bewilligung.dart';
import 'package:finanzplanung/domain/zuschuesse/wohngeld.dart';
import 'package:finanzplanung/domain/zuschuesse/wohngeldregeln.dart';
import 'package:finanzplanung/domain/zuschuesse/zuschuesse.dart';
import 'package:finanzplanung/ui/einstellungen/einstellungen_anbieter.dart';
import 'package:finanzplanung/ui/posten/posten_anbieter.dart' show postenuebersichtProvider;
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/dialograhmen.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/kennzahlkarte.dart';
import 'package:finanzplanung/ui/widgets/personentabelle.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/widgets/tabellenkopf.dart';
import 'package:finanzplanung/ui/widgets/wertetabelle.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_dialoge.dart' show nichtGespeichert;
import 'package:finanzplanung/ui/zuschuesse/bewilligung_dialog.dart';
import 'package:finanzplanung/ui/zuschuesse/bewilligungen_anbieter.dart';
import 'package:finanzplanung/ui/zuschuesse/bewilligungskarte.dart';
import 'package:finanzplanung/ui/zuschuesse/zuschuesse_anbieter.dart';
import 'package:finanzplanung/ui/zuschuesse/zuschuesse_screen.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fixtures/finanzmappe.dart';
import 'mappe_daten.dart';
import 'test_app.dart';

/// Eine Ablage, die auf [warten] wartet und mit [fehler] scheitert.
class _Ablage extends ZuschuesseRepository {
  _Ablage(super.db);

  Object? fehler;
  Completer<void>? warten;
  int aufrufe = 0;

  Future<void> _vorher() async {
    aufrufe++;
    await warten?.future;
    if (fehler case final fehler?) throw fehler;
  }

  @override
  Future<void> speichereAngaben(ZuschussangabenCompanion daten, {int? geprueftAb}) async {
    await _vorher();
    await super.speichereAngaben(daten, geprueftAb: geprueftAb);
  }

  @override
  Future<void> bestaetigeWohngeldangaben(int jahr) async {
    await _vorher();
    await super.bestaetigeWohngeldangaben(jahr);
  }
}

const _checkTitel = 'Zuschüsse & Leistungen – Check';
const _wohngeldTitel = 'Wohngeld nach § 19 WoGG';
const _einkommenTitel = 'Einkommen nach Wohngeldgesetz';
const _hilfsrechnungTitel = 'Kinderzuschlag & Grundsicherung';

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);
Finder _chip(String text) => find.widgetWithText(AuswahlChip, text);
Finder _auswahl<T>(String bezeichnung) =>
    find.widgetWithText(DropdownButtonFormField<T>, bezeichnung);

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _oeffne(WidgetTester tester, [String? bereich]) async {
  await _tippe(
    tester,
    find.descendant(of: find.byType(Seitenleiste), matching: find.text('Zuschüsse')),
  );
  if (bereich != null) await _tippe(tester, _chip(bereich));
}

List<(String, String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte)))
        (k.bezeichnung, k.wert, k.zusatz),
    ];

/// Der Hinweis unter den Kennzahlen; weitere Bänder stehen darunter.
Hinweisband _hinweis(WidgetTester tester) =>
    tester.widgetList<Hinweisband>(find.byType(Hinweisband)).first;

/// Eine Zeile der Check-Liste, wie die Tabelle sie zeigt.
typedef _Checkzeile = ({
  String voraussetzung,
  StatusTyp? typ,
  String status,
  String monat,
  String jahr,
  String zusaetzlich,
});

String _text(Widget zelle) => (zelle as Text).data!;

/// Die Check-Liste: Leistung → Zeile. Die Summe steht unter ihrem Titel.
Map<String, _Checkzeile> _check(WidgetTester tester) {
  final finder = find.widgetWithText(Datentabelle, _checkTitel);
  final tabelle = tester.widget<Datentabelle>(finder);
  final context = tester.element(finder);
  final zeilen = <String, _Checkzeile>{};
  for (var i = 0; i < tabelle.zeilen; i++) {
    final [leistung, status, monat, jahr, zusaetzlich] = tabelle.zellen(context, i);
    final (name, voraussetzung) = switch (leistung) {
      Column(children: [final oben, final unten]) => (_text(oben), _text(unten)),
      _ => (_text(leistung), ''),
    };
    zeilen[name] = (
      voraussetzung: voraussetzung,
      typ: status is StatusChip ? status.typ : null,
      status: switch (status) {
        StatusChip(:final text) => text,
        Text(:final data?) => data,
        _ => '',
      },
      monat: monat is Text ? _text(monat) : '',
      jahr: jahr is Text ? _text(jahr) : '',
      zusaetzlich: _text(zusaetzlich),
    );
  }
  return zeilen;
}

/// Die Zeilen der Wertetabelle mit diesem Titel: Position → Werte und Hinweis.
Map<String, (List<String>, String)> _werte(WidgetTester tester, String titel) => {
      for (final z
          in tester.widget<Wertetabelle>(find.widgetWithText(Wertetabelle, titel)).zeilen)
        z.position: (z.werte, z.hinweis),
    };

/// Die Zeilen der Einkommenstabelle: Position → Person 1, Person 2 und Haushalt.
Map<String, (String, String, String)> _einkommen(WidgetTester tester) => {
      for (final z in tester
          .widget<Personentabelle>(find.widgetWithText(Personentabelle, _einkommenTitel))
          .zeilen)
        z.position: (z.person1, z.person2, z.haushalt),
    };

List<(String, String)> _karte(WidgetTester tester, String titel) =>
    tester.widget<Kennzahlkarte>(find.widgetWithText(Kennzahlkarte, titel)).zeilen;

/// Zusammenfassung rechts im Kopf der Tabelle mit diesem Titel.
String _zusammenfassung(WidgetTester tester, String titel) =>
    tester.widget<Tabellenkopf>(find.widgetWithText(Tabellenkopf, titel)).zusammenfassung;

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('zuschuesse') as Map<String, dynamic>;
  final eingaben = soll['eingaben'] as Map<String, dynamic>;
  final einkommen = soll['einkommen'] as Map<String, dynamic>;
  final wohngeld = soll['wohngeld'] as Map<String, dynamic>;
  final hilfsrechnung = soll['hilfsrechnung'] as Map<String, dynamic>;
  final check = (soll['check'] as List).cast<Map<String, dynamic>>();
  // Gewollt anders als die Mappe: Die Arbeitnehmersparzulage – dort 136,30 € im Jahr – ist keine
  // laufende Einnahme und fehlt in der Monatssumme.
  const sparzulageDerMappe = 136.30;
  final zusaetzlich = (soll['zusaetzlichMoeglich'] as num).toDouble() - sparzulageDerMappe / 12;
  final parameter = Parametersatz.ausSeed(2026, steuerparameter2026);

  double zahl(Object? wert) => (wert as num).toDouble();
  Object? spalte(Map<String, dynamic> bereich, String zeile, String name) =>
      (bereich[zeile] as Map<String, dynamic>)[name];

  /// Die Beträge einer Zeile aus Abschnitt 3 des Blatts: Aktuell und Szenario.
  List<String> beide(String zeile) => [
        euro(zahl(spalte(wohngeld, zeile, 'aktuell'))),
        euro(zahl(spalte(wohngeld, zeile, 'szenario'))),
      ];

  testWidgets('zeigt die Prüfung der Mappe: Kennzahlen, Hinweis und Check-Liste', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    expect(
      find.text(
        'Wohngeld, Kinderzuschlag und weitere Leistungen – was für den Haushalt möglich ist. '
        'Stand 03.12.2026.',
      ),
      findsOneWidget,
    );
    final grenze = zahl(spalte(wohngeld, 'einkommensgrenze', 'aktuell'));
    expect(_kennzahlen(tester), [
      (
        'Zusätzlich möglich im Monat',
        euro(zusaetzlich),
        '${euro(zusaetzlich * 12)} im Jahr · 2 Leistungen',
      ),
      ('Wohngeld im Monat', euro(0), 'Einkommen zu hoch'),
      (
        'Gesamteinkommen nach WoGG',
        euro(zahl(spalte(einkommen, 'gesamteinkommen', 'haushalt'))),
        'Wohngeld bis ${euro(grenze)} im Monat',
      ),
      (
        'Kinderzuschlag im Monat',
        euro(zahl(hilfsrechnung['kinderzuschlag'])),
        'Einkommen zu hoch',
      ),
    ]);
    expect(_kennzahlen(tester)[0].$2, euro(51.25));

    final hinweis = _hinweis(tester);
    expect(hinweis.typ, StatusTyp.info);
    expect(
      hinweis.text,
      'Zusätzlich möglich: Riester-Zulagen und Wohnungsbauprämie '
      '– zusammen ${euro(zusaetzlich)} im Monat. Dazu Arbeitnehmersparzulage (VL): höchstens '
      '${euro(123)} im Jahr, meist erst nach der Sperrfrist ausgezahlt.',
    );
    expect(hinweis.zusatz, 'Parameter Stand 2026 · Wohngeld 2025 bis 2027');

    expect(_zusammenfassung(tester, _checkTitel),
        '14 Leistungen · 2 zusätzlich möglich, 1 nur als Jahresbetrag');
    final liste = _check(tester);
    expect(liste, hasLength(check.length + 1));
    for (final (i, zeile) in check.indexed) {
      final leistung = Leistung.values[i];
      expect(leistung.bezeichnung, zeile['leistung']);
      final ist = liste[leistungText(leistung)];
      expect(ist, isNotNull, reason: leistung.bezeichnung);

      // Die Mappe beginnt den Status mit einem Zeichen, die Oberfläche zeigt eine Farbe.
      // Beim Kindergeld nennt die App nur ihre Einträge, nicht den Bescheid.
      final status = leistung == Leistung.kindergeld
          ? '✔ in den Einnahmen erfasst'
          : zeile['status'] as String;
      final entfaellt = status == '–';
      expect(
        (ist!.typ, ist.status),
        switch (status[0]) {
          '✔' => (StatusTyp.positiv, status.substring(2)),
          '●' => (StatusTyp.info, status.substring(2)),
          '✖' => (StatusTyp.neutral, status.substring(2)),
          '–' => (null, 'entfällt'),
          _ => (StatusTyp.neutral, status),
        },
        reason: leistung.bezeichnung,
      );
      String betrag(Object? wert) => wert == null || entfaellt ? '–' : euro(zahl(wert));
      expect(
        (ist.monat, ist.jahr, ist.zusaetzlich),
        leistung == Leistung.sparzulage
            ? ('–', euro(123), '–')
            : (
                betrag(zeile['monat']),
                betrag(zeile['jahr']),
                zahl(zeile['zusaetzlich']) > 0 ? euro(zahl(zeile['zusaetzlich'])) : '–',
              ),
        reason: leistung.bezeichnung,
      );
      expect(ist.voraussetzung, isNotEmpty, reason: leistung.bezeichnung);
    }
    expect(liste['Zusätzlich möglich pro Monat']!.zusaetzlich, euro(zusaetzlich));

    // Die Hinweise nennen die Sätze der Parameter.
    expect(
      liste['Riester-Zulagen']!.voraussetzung,
      '${euroGanz(175)} je Förderberechtigtem und ${euroGanz(300)} je Kind; '
      'Eigenbeitrag 4 % vom Vorjahresbrutto',
    );
    expect(
      liste['Arbeitnehmersparzulage (VL)']!.voraussetzung,
      'VL über den Arbeitgeber: Fonds ${prozent(0.2)} von ${euroGanz(400)}, '
      'Bausparen ${prozent(0.09)} von ${euroGanz(470)}; Antrag beim Finanzamt',
    );
    expect(
      liste['Wohnungsbauprämie']!.voraussetzung,
      '${prozent(0.1)} auf bis zu ${euroGanz(700)} eigene Bauspareinzahlung je Person; '
      'Antrag über die Bausparkasse',
    );
    expect(
      liste['Wohngeld / Lastenzuschuss']!.voraussetzung,
      'Wohngeldstelle der Gemeinde; in der Regel nicht neben Grundsicherung oder '
      'Grundsicherungsgeld',
    );
    expect(
      liste['Kinderzuschlag (KiZ)']!.voraussetzung,
      'Familienkasse; Antrag für 6 Monate, grundsätzlich keine Rückwirkung',
    );
    expect(find.textContaining('verbindlich entscheidet die zuständige Stelle'), findsOneWidget);
    await beendeApp(tester);
  });

  group('Sparzulage und Wohnungsbauprämie', () {
    /// Arbeitslöhne 2026 mit Miete, ohne Kinder. Ein Riester-Beleg sorgt dafür,
    /// dass die Zulage dazu schon genutzt ist.
    Future<void> Function(AppDatenbank) haushalt(
      String form,
      Map<String, double> lohn, {
      bool riester = false,
      String? status2,
    }) =>
        (db) async {
          await db.setzeEinstellung(Einstellung.zusammenveranlagung, 'nein');
          await db.setzeEinstellung(Einstellung.haushaltsform, form);
          if (status2 != null) {
            await (db.update(db.personen)..where((p) => p.person.equals('Person 2')))
                .write(PersonenCompanion(status: Value(status2)));
          }
          await db
              .into(db.zuschussangaben)
              .insert(const ZuschussangabenCompanion(id: Value(1), bruttokaltmiete: Value(500)));
          for (final MapEntry(key: person, value: brutto) in lohn.entries) {
            await db.into(db.steuerangaben).insert(SteuerangabenCompanion.insert(
                  steuerjahr: 2026,
                  person: person,
                  bruttolohn: Value(brutto),
                ));
          }
          if (riester) {
            await db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
                  datum: DateTime.utc(2025, 3, 1),
                  beschreibung: 'Vertrag',
                  steuerkategorie: kategorieRiester,
                  betrag: 60,
                ));
          }
        };

    for (final (fall, brutto, text, zusatz, nurImJahr) in [
      (
        'nur die Sparzulage ist möglich',
        38500.0,
        'Zusätzlich möglich: Arbeitnehmersparzulage (VL), höchstens ${euro(123)} im Jahr, '
            'meist erst nach der Sperrfrist ausgezahlt.',
        'Sparzulage nur als Jahresbetrag',
        ', 1 nur als Jahresbetrag',
      ),
      (
        'gar nichts ist möglich',
        45000.0,
        'Derzeit ist keine weitere Leistung möglich.',
        'derzeit keine weitere Leistung',
        '',
      ),
    ]) {
      testWidgets('Hinweis: $fall', (tester) async {
        await starteApp(
          tester,
          vorbereiten: haushalt('allein', {'Person 1': brutto}, riester: true),
        );
        await _oeffne(tester);
        expect((_hinweis(tester).typ, _hinweis(tester).text), (StatusTyp.info, text));
        expect(_kennzahlen(tester)[0], ('Zusätzlich möglich im Monat', euro(0), zusatz));
        final zeile = _check(tester)['Arbeitnehmersparzulage (VL)']!;
        expect((zeile.monat, zeile.zusaetzlich), ('–', '–'));
        expect(_zusammenfassung(tester, _checkTitel),
            '14 Leistungen · 0 zusätzlich möglich$nurImJahr');
        await beendeApp(tester);
      });
    }

    for (final (fall, lohn1, lohn2, status2, sparzulage, praemie) in [
      (
        'beide unter der Grenze',
        20000.0,
        20000.0,
        null,
        (StatusTyp.info, 'möglich', 246.0),
        ('möglich', 140.0),
      ),
      (
        'nur eine unter der Grenze',
        90000.0,
        20000.0,
        null,
        (StatusTyp.info, 'möglich für eine Person', 123.0),
        ('möglich für eine Person', 70.0),
      ),
      (
        'der einzige Arbeitnehmer darüber',
        90000.0,
        20000.0,
        'Rentner',
        (StatusTyp.neutral, 'Einkommen zu hoch', 123.0),
        ('möglich für eine Person', 70.0),
      ),
      (
        'beide über der Grenze',
        90000.0,
        90000.0,
        null,
        (StatusTyp.neutral, 'Einkommen zu hoch', 246.0),
        ('Einkommen zu hoch', 140.0),
      ),
    ]) {
      testWidgets('zwei Erklärungen, $fall', (tester) async {
        await starteApp(
          tester,
          vorbereiten: haushalt(
            'unverheiratet',
            {'Person 1': lohn1, 'Person 2': lohn2},
            status2: status2,
          ),
        );
        await _oeffne(tester);
        final liste = _check(tester);
        final vl = liste['Arbeitnehmersparzulage (VL)']!;
        expect((vl.typ, vl.status), (sparzulage.$1, sparzulage.$2));
        expect((vl.monat, vl.jahr, vl.zusaetzlich), ('–', euro(sparzulage.$3), '–'));
        final wop = liste['Wohnungsbauprämie']!;
        final zuHoch = praemie.$1 == 'Einkommen zu hoch';
        expect(
          (wop.typ, wop.status),
          (zuHoch ? StatusTyp.neutral : StatusTyp.info, praemie.$1),
        );
        expect((wop.monat, wop.jahr, wop.zusaetzlich),
            (euro(praemie.$2 / 12), euro(praemie.$2), zuHoch ? '–' : euro(praemie.$2 / 12)));
        expect(
          _hinweis(tester).text.contains('Dazu Arbeitnehmersparzulage (VL)'),
          sparzulage.$1 == StatusTyp.info,
        );
        await beendeApp(tester);
      });
    }

    testWidgets('1100 × 700: Kein Voraussetzungstext ist gekürzt', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffne(tester);
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final MapEntry(key: name, value: zeile) in _check(tester).entries) {
        if (zeile.voraussetzung.isEmpty) continue;
        final absatz = tester.renderObject<RenderParagraph>(find.text(zeile.voraussetzung));
        expect(absatz.didExceedMaxLines, isFalse, reason: name);
      }
      await beendeApp(tester);
    });
  });

  group('Angaben der zweiten Person bei nur einer Erklärung', () {
    const hinweis = 'Für Petra sind Lohn oder Renten erfasst. Wohngeld und Kinderzuschlag rechnen '
        'sie mit, weil dort der Haushalt zählt. Riester, Sparzulage und Wohnungsbauprämie '
        'rechnen nur mit Markus.';

    Future<void> Function(AppDatenbank) haushalt(
      String form, {
      double lohn2 = 0,
      double rente2 = 0,
      int jahr2 = 2026,
    }) =>
        (db) async {
          await db.setzeEinstellung(Einstellung.zusammenveranlagung, 'nein');
          await db.setzeEinstellung(Einstellung.haushaltsform, form);
          for (final (person, name) in [('Person 1', 'Markus'), ('Person 2', 'Petra')]) {
            await (db.update(db.personen)..where((p) => p.person.equals(person)))
                .write(PersonenCompanion(name: Value(name)));
          }
          Future<void> lohn(int jahr, String person, double brutto) =>
              db.into(db.steuerangaben).insert(SteuerangabenCompanion.insert(
                    steuerjahr: jahr,
                    person: person,
                    bruttolohn: Value(brutto),
                  ));
          await lohn(2026, 'Person 1', 50000);
          // Auch eine Zeile ohne Lohn: Sie allein ist noch keine Angabe.
          await lohn(jahr2, 'Person 2', lohn2);
          if (rente2 > 0) {
            await db.into(db.rentenangaben).insertOnConflictUpdate(RentenangabenCompanion.insert(
                  person: 'Person 2',
                  gesetzlicheRente: Value(rente2),
                  rentenbeginn: Value(DateTime.utc(2025, 1, 1)),
                ));
          }
        };

    for (final (was, daten, spalte2) in [
      ('Lohn', haushalt('allein', lohn2: 20000), 'Bruttoarbeitslohn'),
      ('Renten', haushalt('allein', rente2: 900), 'Renten brutto'),
    ]) {
      testWidgets('$was: Über der Einkommenstabelle steht, wer wo zählt', (tester) async {
        await starteApp(tester, vorbereiten: daten);
        await _oeffne(tester);
        // Wohngeld und Check nennen ihre Einkünfte nicht je Person.
        expect(find.text(hinweis), findsNothing);
        await _tippe(tester, _chip('Wohngeld'));
        expect(find.text(hinweis), findsNothing);
        await _tippe(tester, _chip('Einkommen'));

        expect(_einkommen(tester)[spalte2]!.$2, isNot(euro(0)));
        final band = find.widgetWithText(Hinweisband, hinweis);
        final wert = tester.widget<Hinweisband>(band);
        expect((wert.typ, wert.zusatz, wert.aktion), (StatusTyp.info, null, null));
        expect(
          tester.getBottomLeft(band).dy,
          lessThan(tester.getTopLeft(find.byType(Personentabelle)).dy),
        );

        tester.view.physicalSize = const Size(1100, 700);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final absatz = tester.renderObject<RenderParagraph>(find.text(hinweis));
        expect(absatz.didExceedMaxLines, isFalse);
        expect(absatz.size.width, lessThanOrEqualTo(absatz.constraints.maxWidth));
        await beendeApp(tester);
      });
    }

    for (final (fall, daten) in [
      ('ohne Lohn und Renten der zweiten Person', haushalt('allein')),
      ('mit ihrem Lohn nur in einem anderen Jahr', haushalt('allein', lohn2: 20000, jahr2: 2025)),
      ('bei zwei Erklärungen', haushalt('unverheiratet', lohn2: 20000)),
      ('bei Verheirateten mit je einer Erklärung', haushalt('einzeln', lohn2: 20000)),
      (
        'bei gemeinsamer Erklärung',
        (AppDatenbank db) async {
          await haushalt('', lohn2: 20000)(db);
          await db.setzeEinstellung(Einstellung.zusammenveranlagung, 'ja');
        },
      ),
    ]) {
      testWidgets('kein Hinweis $fall', (tester) async {
        await starteApp(tester, vorbereiten: daten);
        await _oeffne(tester, 'Einkommen');
        expect(find.byType(Personentabelle), findsOneWidget);
        expect(find.textContaining('sind Lohn oder Renten erfasst'), findsNothing);
        expect(find.byType(Hinweisband), findsOneWidget);
        await beendeApp(tester);
      });
    }
  });

  group('Kennzahlkarten', () {
    /// Kein Text der Karten vom Typ [karte] ist gekürzt.
    void nichtGekuerzt(WidgetTester tester, Type karte) {
      final karten = find.byType(karte);
      expect(karten, findsWidgets);
      for (final absatz in tester.renderObjectList<RenderParagraph>(
        find.descendant(of: karten, matching: find.byType(RichText)),
      )) {
        final text = absatz.text.toPlainText();
        expect(absatz.didExceedMaxLines, isFalse, reason: text);
        // Auch ohne „…“ darf nichts über den Rand laufen.
        expect(absatz.size.width, lessThanOrEqualTo(absatz.constraints.maxWidth), reason: text);
      }
    }

    void pruefeReihe(WidgetTester tester) {
      nichtGekuerzt(tester, KpiKarte);
      expect(
        {for (final k in find.byType(KpiKarte).evaluate()) k.size!.height},
        hasLength(1),
        reason: 'gleich hoch',
      );
    }

    for (final fenster in const [Size(1100, 700), Size(1440, 900)]) {
      final groesse = '${fenster.width.round()} × ${fenster.height.round()}';

      Future<void> zeige(
        WidgetTester tester,
        Future<void> Function(AppDatenbank db) daten,
      ) async {
        await starteApp(tester, uhr: () => testUhrzeit, vorbereiten: daten);
        await _oeffne(tester);
        tester.view.physicalSize = fenster;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      testWidgets('$groesse: mit den Beispieldaten ist nichts gekürzt', (tester) async {
        await zeige(tester, ladeMappe);
        expect(_kennzahlen(tester).first.$3, endsWith('im Jahr · 2 Leistungen'));
        pruefeReihe(tester);
        await _tippe(tester, _chip('Wohngeld'));
        nichtGekuerzt(tester, Kennzahlkarte);
        await beendeApp(tester);
      });

      testWidgets('$groesse: im Eigenheim mit „Sparzulage nur als Jahresbetrag“', (tester) async {
        await zeige(tester, (db) async {
          await db.setzeEinstellung(Einstellung.zusammenveranlagung, 'nein');
          await db.setzeEinstellung(Einstellung.haushaltsform, 'allein');
          await db.into(db.zuschussangaben).insert(const ZuschussangabenCompanion(
                id: Value(1),
                wohnform: Value('Eigenheim'),
              ));
          await db.into(db.steuerangaben).insert(SteuerangabenCompanion.insert(
                steuerjahr: 2026,
                person: 'Person 1',
                bruttolohn: const Value(38500),
              ));
          await db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
                datum: DateTime.utc(2025, 3, 1),
                beschreibung: 'Vertrag',
                steuerkategorie: kategorieRiester,
                betrag: 60,
              ));
        });
        final karten = _kennzahlen(tester);
        expect(karten[0].$3, 'Sparzulage nur als Jahresbetrag');
        expect(karten[1].$1, 'Lastenzuschuss im Monat');
        pruefeReihe(tester);
        await beendeApp(tester);
      });
    }
  });

  testWidgets('Wohngeld, Einkommen und Hilfsrechnung stimmen mit dem Blatt Zuschüsse überein',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Wohngeld');

    expect(_zusammenfassung(tester, _wohngeldTitel), 'heute und nach eigenen Annahmen');
    final tabelle = _werte(tester, _wohngeldTitel);
    expect(tabelle.keys, [
      'Haushaltsmitglieder',
      'Mietenstufe',
      'Wohnsituation',
      'Miete bzw. Belastung',
      'Monatliches Gesamteinkommen (Y)',
      'Höchstbetrag (Anlage 1 WoGG)',
      '+ Klimakomponente',
      '+ Entlastung Heizkosten',
      'Zu berücksichtigende Miete (M)',
      'Angesetztes Einkommen (Y)',
      'Wohngeld pro Monat',
      'Einkommensgrenze',
      'Status',
    ]);
    expect(tabelle['Haushaltsmitglieder']!.$1, ['3', '2']);
    expect(tabelle['Haushaltsmitglieder']!.$2, 'heute: 2 Erwachsene und 1 Kind');
    expect(tabelle['Mietenstufe']!.$1, ['III', 'III']);
    expect(tabelle['Wohnsituation']!.$1, ['Miete', 'Eigenheim']);
    for (final MapEntry(key: position, value: zeile) in {
      'Miete bzw. Belastung': 'miete',
      'Monatliches Gesamteinkommen (Y)': 'einkommen',
      'Höchstbetrag (Anlage 1 WoGG)': 'hoechstbetrag',
      '+ Klimakomponente': 'klima',
      '+ Entlastung Heizkosten': 'heizkosten',
      'Zu berücksichtigende Miete (M)': 'm',
      'Angesetztes Einkommen (Y)': 'yAngesetzt',
      'Wohngeld pro Monat': 'wohngeld',
      'Einkommensgrenze': 'einkommensgrenze',
    }.entries) {
      expect(tabelle[position]!.$1, beide(zeile), reason: position);
    }
    // Die Mappe schreibt „✖ Einkommen zu hoch“.
    expect(tabelle['Status']!.$1, ['Einkommen zu hoch', 'Einkommen zu hoch']);
    expect(spalte(wohngeld, 'status', 'szenario'), '✖ Einkommen zu hoch');
    expect(
      tabelle['Monatliches Gesamteinkommen (Y)']!.$2,
      'Szenario: nur die Renten, ${prozent(0.1)} Abzug',
    );
    expect(
      tabelle['Wohngeld pro Monat']!.$2,
      '1,15 × (M − (a + b·M + c·Y) · Y), ab ${euroGanz(10)}',
    );

    expect(_karte(tester, 'Haushalt'), [
      ('Erwachsene im Haushalt', '${eingaben['erwachsene']}'),
      ('Kinder mit Kindergeld', '${eingaben['kinder']} · aus der Steuer'),
      ('Haushaltsmitglieder', '${eingaben['haushaltsmitglieder']}'),
      ('Alleinerziehend', 'Nein'),
      ('Schwerbehinderte Haushaltsmitglieder', '0'),
      ('Gezahlter Unterhalt im Jahr', euro(0)),
      ('Freibetrag Grundrentenzeiten im Jahr', euro(0)),
      ('Sonstige Einkünfte Markus im Jahr', euro(0)),
      ('Sonstige Einkünfte Petra im Jahr', euro(0)),
    ]);
    expect(_karte(tester, 'Wohnung'), [
      ('Mietenstufe des Wohnorts', eingaben['mietenstufe']),
      ('Wohnsituation', eingaben['wohnform']),
      ('Bruttokaltmiete im Monat', euro(zahl(eingaben['bruttokaltmiete']))),
      ('Heiz- und Warmwasserkosten im Monat', euro(zahl(eingaben['heizkosten']))),
      ('Wohnfläche Eigenheim', '120 m²'),
      // Die Kredite der Mappe sind Konsumkredite: Es gelten die Werte von Hand.
      ('Zinsen Baufinanzierung im Monat', '${euro(zahl(eingaben['zinsen']))} · von Hand'),
      ('Tilgung Baufinanzierung im Monat', '${euro(zahl(eingaben['tilgung']))} · von Hand'),
      ('Grundsteuer im Jahr', euro(zahl(eingaben['grundsteuer']))),
      ('Verwaltungskosten im Monat', euro(zahl(eingaben['verwaltungskosten']))),
      ('Kalte Nebenkosten im Monat', euro(zahl(eingaben['kalteNebenkosten']))),
      ('Pauschale Instandhaltung im Monat', euro(zahl(eingaben['pauschale']))),
      ('Belastung im Monat (Lastenzuschuss)', euro(zahl(eingaben['belastung']))),
    ]);

    await _tippe(tester, _chip('Einkommen'));
    expect(_zusammenfassung(tester, _einkommenTitel), 'pro Jahr · aus der Steuerschätzung 2026');
    final ist = _einkommen(tester);
    for (final MapEntry(key: position, value: zeile) in {
      'Bruttoarbeitslohn': 'bruttolohn',
      // Die Mappe führt die Abzüge als negative Zahlen.
      '– Werbungskosten': 'werbungskosten',
      'Renten brutto': 'renten',
      '– Werbungskosten Rente': 'werbungskostenRente',
      'Sonstige Einkünfte': 'sonstige',
      'Summe': 'summe',
      'Jahreseinkommen': 'jahreseinkommen',
    }.entries) {
      expect(
        ist[position],
        (
          euro(zahl(spalte(einkommen, zeile, 'person1'))),
          euro(zahl(spalte(einkommen, zeile, 'person2'))),
          euro(zahl(spalte(einkommen, zeile, 'haushalt'))),
        ),
        reason: position,
      );
    }
    for (final MapEntry(key: position, value: zeile) in {
      'Steuern vom Einkommen': 'steuern',
      'Kranken- und Pflegeversicherung': 'kvPv',
      'Rentenversicherung': 'rv',
    }.entries) {
      expect(
        ist[position],
        (spalte(einkommen, zeile, 'person1'), spalte(einkommen, zeile, 'person2'), ''),
        reason: position,
      );
    }
    expect(ist['Pauschalabzug'], (prozent(0.3), prozent(0.2), ''));
    expect(
      ist['– Freibeträge und gezahlter Unterhalt'],
      ('', '', euro(zahl(spalte(einkommen, 'freibetraege', 'haushalt')))),
    );
    expect(
      ist['Monatliches Gesamteinkommen (Y)'],
      ('', '', euro(zahl(spalte(einkommen, 'gesamteinkommen', 'haushalt')))),
    );

    expect(_zusammenfassung(tester, _hilfsrechnungTitel), 'grobe Hilfsrechnung · pro Monat');
    final hilfe = _werte(tester, _hilfsrechnungTitel);
    expect(
      {for (final e in hilfe.entries) e.key: e.value.$1.single},
      {
        'Unterkunftskosten kalt': euro(zahl(hilfsrechnung['unterkunftskosten'])),
        'Erwerbseinkommen der Eltern, brutto': euro(zahl(hilfsrechnung['erwerbseinkommen'])),
        // Der Nebenjob der Mappe endete am 30.06.2026 – die App zählt ihn am
        // Stichtag nicht mehr, bewusst anders als Zuschüsse!C82.
        'Nettoeinkommen der Eltern': euro(zahl(hilfsrechnung['nettoeinkommen']) - 450),
        'Elternbedarf': euro(zahl(hilfsrechnung['elternbedarf'])),
        'Kinderzuschlag geschätzt': euro(zahl(hilfsrechnung['kinderzuschlag'])),
        'Mindesteinkommen erreicht': hilfsrechnung['mindesteinkommen'] == true ? 'Ja' : 'Nein',
        'Bedarf Grundsicherung im Alter': euro(zahl(hilfsrechnung['bedarfGrundsicherung'])),
        'Renten netto Haushalt': euro(zahl(hilfsrechnung['rentenNetto'])),
      },
    );
    expect(hilfe['Nettoeinkommen der Eltern']!.$1.single, euro(6330.19));
    expect(
      hilfe['Nettoeinkommen der Eltern']!.$2,
      'aktive Einnahmen zum Stichtag: Gehalt, Nebeneinkommen, Rente und Kapitalerträge',
    );
    expect(
      hilfe['Kinderzuschlag geschätzt']!.$2,
      'höchstens ${euroGanz(297)} je Kind; '
      '${prozent(0.45)} des Einkommens über dem Bedarf zählen',
    );
    expect(
      hilfe['Mindesteinkommen erreicht']!.$2,
      'Paare ${euroGanz(900)}, Alleinerziehende ${euroGanz(600)} brutto im Monat',
    );
    await beendeApp(tester);
  });

  testWidgets(
      'beendete und künftige Einnahmen zählen weder zum Nettoeinkommen '
      'noch als bezogenes Kindergeld', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await (db.update(db.einnahmen)..where((e) => e.bezeichnung.equals('Kindergeld')))
          .write(EinnahmenCompanion(ende: Value(DateTime.utc(2026, 11, 30))));
      final repo = PostenRepository(db);
      final einnahmen = await repo.beobachte(Postenart.einnahme).first;
      await repo.betragAendern(
        einnahmen.firstWhere((p) => p.bezeichnung == 'Nettogehalt Person 1'),
        betrag: 3400,
        ab: DateTime.utc(2027),
      );
    });
    await _oeffne(tester);

    final kindergeld = _check(tester)['Kindergeld']!;
    expect(
      (kindergeld.typ, kindergeld.status, kindergeld.monat, kindergeld.zusaetzlich),
      (StatusTyp.info, 'nicht erfasst – bitte prüfen', euro(259), euro(259)),
    );

    // Zählte jede Zeile, stünden hier 10.180,19 € – mit dem Nebenjob und beiden Gehältern.
    await _tippe(tester, _chip('Einkommen'));
    expect(
      _werte(tester, _hilfsrechnungTitel)['Nettoeinkommen der Eltern']!.$1.single,
      euro(6330.19),
    );
    await beendeApp(tester);
  });

  testWidgets('Szenario, Wohnung und Haushalt lassen sich ändern', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Wohngeld');

    // Szenario: allein im Eigenheim mit eigenem Einkommen.
    await _tippe(tester, find.text('Szenario ändern'));
    expect(find.text('Wohngeld-Szenario'), findsOneWidget);
    final ausRenten = zahl(spalte(wohngeld, 'einkommen', 'szenario'));
    expect(find.text('leer: aus den Renten gerechnet (${euro(ausRenten)})'), findsOneWidget);
    expect(tester.widget<TextFormField>(_feld('Haushaltsmitglieder')).controller!.text, '2');
    await tester.enterText(_feld('Haushaltsmitglieder'), '0');
    await tester.enterText(_feld('Monatliches Gesamteinkommen'), '-5');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Ganze Zahl von 1 bis 20'), findsOneWidget);
    expect(find.text('Der Wert darf nicht negativ sein'), findsOneWidget);
    await tester.enterText(_feld('Haushaltsmitglieder'), '1');
    await tester.enterText(_feld('Monatliches Gesamteinkommen'), '1.200');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Wohngeld-Szenario'), findsNothing);

    final erwartet = Wohngeld.berechne(
      haushaltsmitglieder: 1,
      mietenstufe: 'III',
      wohnform: wohnformEigenheim,
      miete: zahl(eingaben['belastung']),
      einkommen: 1200,
      parameter: parameter,
      regeln: Wohngeldregeln.fuer(parameter),
    );
    expect(erwartet.betrag, greaterThan(0));
    var tabelle = _werte(tester, _wohngeldTitel);
    expect(tabelle['Haushaltsmitglieder']!.$1, ['3', '1']);
    expect(
      tabelle['Monatliches Gesamteinkommen (Y)']!.$1,
      [euro(zahl(spalte(wohngeld, 'einkommen', 'aktuell'))), euro(1200)],
    );
    expect(tabelle['Monatliches Gesamteinkommen (Y)']!.$2, 'Szenario: eigene Annahme');
    expect(tabelle['Wohngeld pro Monat']!.$1, [euro(0), euro(erwartet.betrag)]);
    expect(tabelle['Status']!.$1, ['Einkommen zu hoch', 'Anspruch wahrscheinlich']);
    // Das Szenario ändert nichts an der Prüfung für heute.
    expect(_kennzahlen(tester)[0].$2, euro(zusaetzlich));

    // Ein leeres Feld rechnet wieder aus den Renten.
    await _tippe(tester, find.text('Szenario ändern'));
    expect(
      tester.widget<TextFormField>(_feld('Monatliches Gesamteinkommen')).controller!.text,
      '1.200,00',
    );
    await tester.enterText(_feld('Monatliches Gesamteinkommen'), '');
    await _tippe(tester, find.text('Speichern'));
    expect(
      _werte(tester, _wohngeldTitel)['Monatliches Gesamteinkommen (Y)']!.$1[1],
      euro(ausRenten),
    );

    // Wohnung: Im Eigenheim zählt die Belastung statt der Miete.
    await _tippe(tester, find.text('Wohnung ändern'));
    expect(find.text('Wohnung'), findsNWidgets(2));
    expect(tester.widget<TextFormField>(_feld('Wohnfläche')).controller!.text, '120,00');
    await _tippe(tester, _auswahl<String>('Wohnsituation'));
    await _tippe(tester, find.text('Eigenheim').last);
    await _tippe(tester, _auswahl<String>('Mietenstufe des Wohnorts'));
    await _tippe(tester, find.text('IV').last);
    await _tippe(tester, find.text('Speichern'));

    tabelle = _werte(tester, _wohngeldTitel);
    expect(tabelle['Mietenstufe']!.$1, ['IV', 'IV']);
    expect(tabelle['Wohnsituation']!.$1[0], 'Eigenheim');
    expect(tabelle['Miete bzw. Belastung']!.$1[0], euro(zahl(eingaben['belastung'])));
    expect(_karte(tester, 'Wohnung')[1], ('Wohnsituation', 'Eigenheim'));
    expect(_kennzahlen(tester)[1].$1, 'Lastenzuschuss im Monat');

    // Haushalt: Alleinerziehende bekommen Freibetrag und Entlastungsbetrag.
    await _tippe(tester, find.text('Haushalt ändern'));
    expect(
      find.text(
        'Wer im Haushalt lebt und was beim Wohngeld vom Einkommen abgeht. Die Zahl der Kinder '
        'kommt aus der Steuer.',
      ),
      findsOneWidget,
    );
    expect(_feld('Sonstige Einkünfte Markus im Jahr'), findsOneWidget);
    expect(_feld('Sonstige Einkünfte Petra im Jahr'), findsOneWidget);
    await tester.enterText(_feld('Erwachsene im Haushalt'), '1');
    await _tippe(tester, _auswahl<bool>('Alleinerziehend'));
    await _tippe(tester, find.text('Ja').last);
    await tester.enterText(_feld('Gezahlter Unterhalt im Jahr'), '1.200');
    await _tippe(tester, find.text('Speichern'));
    expect(_karte(tester, 'Haushalt').sublist(0, 6), [
      ('Erwachsene im Haushalt', '1'),
      ('Kinder mit Kindergeld', '1 · aus der Steuer'),
      ('Haushaltsmitglieder', '2'),
      ('Alleinerziehend', 'Ja'),
      ('Schwerbehinderte Haushaltsmitglieder', '0'),
      ('Gezahlter Unterhalt im Jahr', euro(1200)),
    ]);

    await _tippe(tester, _chip('Einkommen'));
    // Freibetrag für Alleinerziehende (1.320 €) und der Unterhalt.
    expect(_einkommen(tester)['– Freibeträge und gezahlter Unterhalt']!.$3, euro(-2520));

    await _tippe(tester, _chip('Check'));
    final liste = _check(tester);
    expect(
      liste['Entlastungsbetrag Alleinerziehende'],
      (
        voraussetzung: 'Freibetrag, kein Zuschuss – mindert das zu versteuernde Einkommen',
        typ: StatusTyp.positiv,
        status: 'in Steuerklasse II / Erklärung',
        monat: '–',
        jahr: euro(4260),
        zusaetzlich: '–',
      ),
    );
    final heizung = liste['Heizungstausch (KfW, BAFA)']!;
    expect(
      (heizung.typ, heizung.status),
      (StatusTyp.info, 'prüfen – vor Auftragsvergabe beantragen'),
    );
    expect(
      liste['Wohngeld / Lastenzuschuss']!.voraussetzung,
      'Lastenzuschuss für selbst genutztes Eigentum – Wohngeldstelle der Gemeinde',
    );

    // Jeder Dialog hat nur seine Spalten überschrieben.
    final z = (await tester.runAsync(() => db.select(db.zuschussangaben).getSingle()))!;
    expect(
      (z.mietenstufe, z.wohnform, z.bruttokaltmiete, z.wohnflaeche),
      ('IV', 'Eigenheim', 950, 120),
    );
    expect((z.erwachsene, z.alleinerziehend, z.unterhalt), (1, true, 1200));
    expect(
      (z.szenarioMitglieder, z.szenarioWohnform, z.szenarioEinkommen),
      (1, 'Eigenheim', null),
    );
    await beendeApp(tester);
  });

  testWidgets('ohne Angaben sagt die Prüfung nichts aus; mit Lohn und Miete ergibt sich Wohngeld',
      (tester) async {
    final db = await starteApp(tester);
    await _oeffne(tester);

    expect(_hinweis(tester).typ, StatusTyp.warnung);
    expect(
      _hinweis(tester).text,
      'Noch kein Einkommen erfasst – Lohn und Renten im Modul Steuer eintragen.',
    );
    expect(_kennzahlen(tester).sublist(1), [
      ('Wohngeld im Monat', euro(0), 'Wohnkosten fehlen'),
      ('Gesamteinkommen nach WoGG', euro(0), 'pro Monat, Haushalt'),
      ('Kinderzuschlag im Monat', euro(0), 'kein Kind mit Kindergeld'),
    ]);
    var liste = _check(tester);
    final ohneWohnkosten = liste['Wohngeld / Lastenzuschuss']!;
    expect((ohneWohnkosten.typ, ohneWohnkosten.status), (null, 'Wohnkosten fehlen'));
    expect((liste['Kindergeld']!.status, liste['Kindergeld']!.monat), ('entfällt', '–'));

    // Lohn einer Person wie aus der Lohnsteuerbescheinigung.
    await tester.runAsync(
      () => db.into(db.steuerangaben).insert(
            SteuerangabenCompanion.insert(
              steuerjahr: 2026,
              person: 'Person 1',
              bruttolohn: const Value(24000),
              lohnsteuer: const Value(1000),
              rvArbeitnehmer: const Value(2232),
            ),
          ),
    );
    await tester.pumpAndSettle();
    expect(_hinweis(tester).typ, StatusTyp.info);
    expect(
      _hinweis(tester).text,
      'Für das Wohngeld fehlen die Wohnkosten – im Bereich Wohngeld unter „Wohnung ändern“ '
      'eintragen.',
    );

    await _tippe(tester, _chip('Wohngeld'));
    await _tippe(tester, find.text('Wohnung ändern'));
    await tester.enterText(_feld('Bruttokaltmiete im Monat'), '600');
    await _tippe(tester, find.text('Speichern'));

    // Lohn abzüglich Pauschbetrag, 30 % Pauschalabzug, ein Zwölftel.
    final y = (24000 - 1230) * 0.7 / 12;
    final erwartet = Wohngeld.berechne(
      haushaltsmitglieder: 2,
      mietenstufe: 'I',
      wohnform: wohnformMiete,
      miete: 600,
      einkommen: y,
      parameter: parameter,
      regeln: Wohngeldregeln.fuer(parameter),
    );
    expect(erwartet.status, Wohngeldstatus.anspruch);
    expect(
      _kennzahlen(tester)[1],
      ('Wohngeld im Monat', euro(erwartet.betrag), 'Anspruch wahrscheinlich'),
    );
    expect(_kennzahlen(tester)[2].$2, euro(y));
    expect(_hinweis(tester).typ, StatusTyp.positiv);
    expect(_hinweis(tester).text, startsWith('Zusätzlich möglich: Wohngeld / Lastenzuschuss, '));

    await _tippe(tester, _chip('Check'));
    liste = _check(tester);
    final zeile = liste['Wohngeld / Lastenzuschuss']!;
    expect(
      (zeile.typ, zeile.status, zeile.monat, zeile.jahr, zeile.zusaetzlich),
      (
        StatusTyp.positiv,
        'Anspruch wahrscheinlich',
        euro(erwartet.betrag),
        euro(erwartet.betrag * 12),
        euro(erwartet.betrag),
      ),
    );
    final sozialtarife = liste['Sozialtarife']!;
    expect((sozialtarife.typ, sozialtarife.status), (StatusTyp.info, 'vor Ort prüfen'));

    final z = (await tester.runAsync(() => db.select(db.zuschussangaben).getSingle()))!;
    expect((z.bruttokaltmiete, z.mietenstufe, z.erwachsene, z.wohnform), (600, 'I', 2, 'Miete'));
    await beendeApp(tester);
  });

  testWidgets('ein fehlender Parameter wird gemeldet statt falsch gerechnet', (tester) async {
    await starteApp(
      tester,
      vorbereiten: (db) => (db.delete(db.parameterwerte)
            ..where((p) => p.schluessel.equals('P_WoGBewirt')))
          .go(),
    );
    await _oeffne(tester);

    expect(find.textContaining('Die Zuschüsse konnten nicht geprüft werden'), findsOneWidget);
    expect(find.textContaining('P_WoGBewirt'), findsOneWidget);
    expect(find.byType(KpiKarte), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('2027 gelten die Wohngeldtabellen: kein Hinweis zu ihrem Stand', (tester) async {
    // Über alle Lieferungen: Eine spätere darf vorläufige Werte bestätigen.
    final vorlaeufig = [
      for (final k in parameterkatalog.keys)
        if (gelieferterWert(k, 2027, parameterlieferungen)?.vorlaeufig ?? false) k,
    ].length;
    await starteApp(
      tester,
      vorbereiten: (db) => db.setzeEinstellung(Einstellung.planjahr, '2027'),
    );
    await _oeffne(tester);

    expect(
      tester.widget<Hinweisband>(find.byType(Hinweisband)).zusatz,
      vorlaeufig == 0
          ? 'Parameter Stand 2027 · Wohngeld 2025 bis 2027'
          : 'Parameter Stand 2027, $vorlaeufig vorläufig · Wohngeld 2025 bis 2027',
    );
    await _tippe(tester, _chip('Wohngeld'));
    expect(find.byType(Hinweisband), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('2028, außerhalb der Wohngeldtabellen, erscheint der Hinweis zum Wohngeld',
      (tester) async {
    await starteApp(
      tester,
      vorbereiten: (db) => db.setzeEinstellung(Einstellung.planjahr, '2028'),
    );
    await _oeffne(tester);

    const band = 'Die Wohngeldtabellen der App haben den Stand 2025 bis 2027. Für 2028 '
        'rechnet sie damit weiter – das Wohngeld ist hier nur eine grobe Orientierung. Genau '
        'rechnet der Wohngeldrechner des Bundesbauministeriums.';
    final baender = tester.widgetList<Hinweisband>(find.byType(Hinweisband)).toList();
    expect(baender, hasLength(2));
    expect(baender.first.zusatz, 'Parameter Stand 2027 – für 2028 prüfen');
    expect((baender.last.typ, baender.last.text, baender.last.zusatz, baender.last.aktion),
        (StatusTyp.info, band, null, null));

    await _tippe(tester, _chip('Wohngeld'));
    expect(find.text(band), findsOneWidget);
    await _tippe(tester, _chip('Einkommen'));
    expect(find.text(band), findsNothing);
    await beendeApp(tester);
  });

  group('Zahlen und Texte der neuen Regeln', () {
    // Eigene Lieferungen, damit eine spätere Bestätigung der Werte nichts ändert.
    final lieferungen = [
      parameterlieferungen.first,
      const Parameterlieferung(nummer: 2, jahre: {
        2027: [GelieferterWert('P_ANPausch', 1430, 'Entwurf', vorlaeufig: true)],
      }),
    ];

    /// Eine Person mit 550 € Miete in Stufe IV im Planjahr [jahr]. Mit [lohn2]
    /// oder [rente2] sind es zwei mit je eigener Erklärung. [pauschbetrag] ist
    /// der gespeicherte Arbeitnehmer-Pauschbetrag 2027, [gehalt] das Nettogehalt
    /// im Jahresplan.
    Future<void> Function(AppDatenbank) haushalt({
      int jahr = 2027,
      double lohn = 18000,
      double lohn2 = 0,
      double rente = 0,
      double rente2 = 0,
      double entfernung = 0,
      double pauschbetrag = 1430,
      double miete = 550,
      bool eigenheim = false,
      int kinder = 0,
      bool kindergeld = false,
      double gehalt = 0,
      int schwerbehinderte = 0,
      DateTime? riester,
      List<BewilligungenCompanion> bewilligungen = const [],
    }) =>
        (db) async {
          await db.setzeEinstellung(Einstellung.planjahr, '$jahr');
          await db.setzeEinstellung(Einstellung.zusammenveranlagung, 'nein');
          final zuZweit = lohn2 > 0 || rente2 > 0;
          await db.setzeEinstellung(
            Einstellung.haushaltsform,
            zuZweit ? 'unverheiratet' : 'allein',
          );
          await db.setzeEinstellung(Einstellung.anzahlKinder, '$kinder');
          await db.customStatement('UPDATE parameterwerte SET wert = $pauschbetrag '
              "WHERE schluessel = 'P_ANPausch' AND gueltig_ab_jahr = 2027");
          await db.into(db.zuschussangaben).insert(ZuschussangabenCompanion(
                id: const Value(1),
                mietenstufe: const Value('IV'),
                erwachsene: Value(zuZweit ? 2 : 1),
                bruttokaltmiete: Value(eigenheim ? 0 : miete),
                wohnform: Value(eigenheim ? wohnformEigenheim : wohnformMiete),
                zinsen: Value(eigenheim ? miete : 0),
                schwerbehinderte: Value(schwerbehinderte),
              ));
          for (final (person, betrag) in [('Person 1', lohn), ('Person 2', lohn2)]) {
            if (betrag == 0) continue;
            await db.into(db.steuerangaben).insert(SteuerangabenCompanion.insert(
                  steuerjahr: jahr,
                  person: person,
                  bruttolohn: Value(betrag),
                  lohnsteuer: const Value(500),
                  rvArbeitnehmer: const Value(1674),
                  entfernungKm: Value(entfernung),
                  arbeitstage: const Value(220),
                ));
          }
          for (final (person, betrag) in [('Person 1', rente), ('Person 2', rente2)]) {
            if (betrag == 0) continue;
            await (db.update(db.personen)..where((p) => p.person.equals(person))).write(
                PersonenCompanion(
                  status: const Value('Rentner'),
                  geburtsdatum: Value(DateTime.utc(1950, 7, 14)),
                ));
            await db.into(db.rentenangaben).insert(RentenangabenCompanion.insert(
                  person: person,
                  gesetzlicheRente: Value(betrag),
                ));
          }
          if (kindergeld) {
            await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
                  bezeichnung: 'Kindergeld',
                  kategorie: kategorieKindergeld,
                  betrag: 259,
                  intervall: 'monatlich',
                ));
          }
          if (gehalt > 0) {
            await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
                  bezeichnung: 'Gehalt',
                  kategorie: 'Gehalt',
                  betrag: gehalt,
                  intervall: 'monatlich',
                ));
          }
          if (riester != null) {
            await db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
                  datum: riester,
                  beschreibung: 'Vertrag',
                  steuerkategorie: kategorieRiester,
                  betrag: 60,
                ));
          }
          for (final b in bewilligungen) {
            await db.into(db.bewilligungen).insert(b);
          }
        };

    BewilligungenCompanion bescheid(
      String art,
      DateTime von,
      DateTime bis,
      double? betrag, {
      DateTime? vom,
    }) =>
        BewilligungenCompanion.insert(
          art: art,
          von: Value(von),
          bis: Value(bis),
          betragMonat: Value(betrag),
          bescheidVom: Value(vom),
        );

    /// Öffnet das Modul. [weitere] kommen als vorläufige Werte 2027 dazu,
    /// [danach] sind spätere Lieferungen.
    Future<AppDatenbank> starte(
      WidgetTester tester,
      Future<void> Function(AppDatenbank) vorbereiten, {
      List<GelieferterWert> weitere = const [],
      List<Parameterlieferung> danach = const [],
      List<Override> ueberschreiben = const [],
    }) async {
      final db = await starteApp(
        tester,
        vorbereiten: vorbereiten,
        ueberschreiben: [
          parameterlieferungenProvider.overrideWithValue([
            ...lieferungen,
            if (weitere.isNotEmpty) Parameterlieferung(nummer: 3, jahre: {2027: weitere}),
            ...danach,
          ]),
          ...ueberschreiben,
        ],
      );
      await _oeffne(tester);
      return db;
    }

    testWidgets('2027: Wohngeld mit dem geltenden Pauschbetrag, Riester nur im Jahr',
        (tester) async {
      await starte(tester, haushalt());
      final kennzahlen = _kennzahlen(tester);
      expect(kennzahlen[1], ('Wohngeld im Monat', euro(301), 'Anspruch wahrscheinlich'));
      expect(kennzahlen[2].$2, euro(978.25));
      expect(
        _hinweis(tester).text,
        'Zusätzlich möglich: Wohngeld / Lastenzuschuss und Wohnungsbauprämie – zusammen '
        '${euro(301 + 70 / 12)} im Monat. Dazu Riester-Zulagen: höchstens ${euro(540)} im Jahr, '
        'abhängig vom Eigenbeitrag; Arbeitnehmersparzulage (VL): höchstens ${euro(123)} im Jahr, '
        'meist erst nach der Sperrfrist ausgezahlt.',
      );
      expect(_zusammenfassung(tester, _checkTitel),
          '14 Leistungen · 2 zusätzlich möglich, 2 nur als Jahresbetrag');
      final riester = _check(tester)['Riester-Zulagen']!;
      expect((riester.status, riester.monat, riester.jahr, riester.zusaetzlich),
          ('möglich – Vertrag nötig', '–', euro(540), '–'));
      expect(
        riester.voraussetzung,
        'Bis zu ${euroGanz(540)} und ${euroGanz(300)} je Kind, abhängig vom Eigenbeitrag; '
        'ab 120 € Eigenbeitrag im Jahr',
      );

      await _tippe(tester, _chip('Wohngeld'));
      final tabelle = _werte(tester, _wohngeldTitel);
      expect(tabelle['+ Klimakomponente']!.$2, 'Anlage 1 zu § 12 Abs. 1 WoGG');
      expect(tabelle['Wohngeld pro Monat']!.$1.first, euro(301));
      expect(tabelle['Wohngeld pro Monat']!.$2,
          '1,15 × (M − (a + b·M + c·Y) · Y), ab ${euroGanz(15)}, '
          'höchstens Miete plus Entlastungen');

      await _tippe(tester, _chip('Einkommen'));
      expect(_einkommen(tester)['– Werbungskosten']!.$1, euro(-1230));
      expect(find.text('je Person höchstens der geltende Pauschbetrag von ${euroGanz(1230)}'),
          findsOneWidget);
      // „Vorläufig“ steht nur bei den Parametern, nie beim Wohngeld.
      expect(find.textContaining('vorläufig'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('2028 gelten die Regeln von 2027 weiter', (tester) async {
      await starte(tester, haushalt(jahr: 2028));
      await _tippe(tester, _chip('Wohngeld'));
      final tabelle = _werte(tester, _wohngeldTitel);
      expect(tabelle['+ Klimakomponente']!.$2, 'Anlage 1 zu § 12 Abs. 1 WoGG');
      expect(tabelle['Wohngeld pro Monat']!.$2,
          '1,15 × (M − (a + b·M + c·Y) · Y), ab ${euroGanz(15)}, '
          'höchstens Miete plus Entlastungen');
      await beendeApp(tester);
    });

    testWidgets('2026 bleiben die Fundstelle und der Satz zu den Werbungskosten',
        (tester) async {
      await starte(tester, haushalt(jahr: 2026));
      await _tippe(tester, _chip('Wohngeld'));
      final tabelle = _werte(tester, _wohngeldTitel);
      expect(tabelle['+ Klimakomponente']!.$2, '§ 12 Abs. 7 WoGG');
      expect(tabelle['Wohngeld pro Monat']!.$2,
          '1,15 × (M − (a + b·M + c·Y) · Y), ab ${euroGanz(10)}');
      await _tippe(tester, _chip('Einkommen'));
      expect(find.text('mindestens der Arbeitnehmer-Pauschbetrag'), findsOneWidget);
      await beendeApp(tester);
    });

    for (final (fall, lohn, hinweis, zusatz) in [
      (
        'nur Riester',
        98500.0,
        'Zusätzlich möglich: Riester-Zulagen, höchstens ${euro(540)} im Jahr, abhängig vom '
            'Eigenbeitrag.',
        'Riester nur als Jahresbetrag',
      ),
      (
        'Riester und Sparzulage',
        38500.0,
        'Zusätzlich möglich: Riester-Zulagen, höchstens ${euro(540)} im Jahr, abhängig vom '
            'Eigenbeitrag; Arbeitnehmersparzulage (VL), höchstens ${euro(123)} im Jahr, meist '
            'erst nach der Sperrfrist ausgezahlt.',
        'Riester und Sparzulage nur als Jahresbetrag',
      ),
    ]) {
      testWidgets('2027 im Monat nichts, im Jahr $fall', (tester) async {
        await starte(tester, haushalt(lohn: lohn));
        expect((_hinweis(tester).typ, _hinweis(tester).text), (StatusTyp.info, hinweis));
        expect(_kennzahlen(tester).first, ('Zusätzlich möglich im Monat', euro(0), zusatz));
        await beendeApp(tester);
      });
    }

    for (final (fall, datum, monat, jahr, voraussetzung) in [
      (
        'von vor 2027',
        DateTime.utc(2026, 3, 1),
        euro(175 / 12),
        euro(175),
        'Höchstens ${euroGanz(175)}, je Kind ${euroGanz(300)} (geboren vor 2008: 185 €); voll ab '
            '4 % Eigenbeitrag abzüglich Zulagen',
      ),
      (
        'ab 2027',
        DateTime.utc(2027, 1, 4),
        '–',
        '–',
        'Höchstens ${euroGanz(175)} (Vertrag von vor 2027) oder ${euroGanz(540)} (Vertrag ab '
            '2027), je Kind höchstens ${euroGanz(300)}',
      ),
    ]) {
      testWidgets('2027 mit einem Riester-Beleg $fall', (tester) async {
        await starte(tester, haushalt(riester: datum));
        final z = _check(tester)['Riester-Zulagen']!;
        expect((z.typ, z.status, z.monat, z.jahr, z.zusaetzlich),
            (StatusTyp.positiv, 'genutzt', monat, jahr, '–'));
        expect(z.voraussetzung, voraussetzung);
        await beendeApp(tester);
      });
    }

    testWidgets('ein laufender Bescheid zählt nicht als zusätzlich möglich', (tester) async {
      await starte(
        tester,
        haushalt(jahr: 2026, bewilligungen: [
          bescheid('wohngeld', DateTime.utc(2026, 1, 1), DateTime.utc(2026, 12, 31), 180),
        ]),
      );
      final z = _check(tester)['Wohngeld / Lastenzuschuss']!;
      expect((z.typ, z.status, z.monat, z.jahr, z.zusaetzlich),
          (StatusTyp.positiv, 'bewilligt bis 31.12.2026', euro(180), '–', '–'));
      // Die Kennzahl zeigt weiter die Schätzung.
      expect(_kennzahlen(tester)[1].$2, isNot(euro(180)));
      await beendeApp(tester);
    });

    testWidgets('Wohngeld und Grundsicherung im Alter: Die Summe enthält nur eine',
        (tester) async {
      await starte(tester, haushalt(jahr: 2026, lohn: 0, rente: 1000));
      final liste = _check(tester);
      final (w, g) =
          (liste['Wohngeld / Lastenzuschuss']!, liste['Grundsicherung im Alter']!);
      expect((w.typ, w.status), (StatusTyp.positiv, 'entweder – oder mit Grundsicherung'));
      expect((g.typ, g.status, g.zusaetzlich),
          (StatusTyp.info, 'entweder – oder mit Wohngeld', '–'));
      expect(g.monat, euro(563 + 550 - 870.5));
      expect(g.voraussetzung,
          'In der Regel nur eine der beiden Leistungen; gezählt ist die andere, weil sie höher '
          'ist.');
      expect(w.zusaetzlich, w.monat);
      expect(_zusammenfassung(tester, _checkTitel), '14 Leistungen · 2 zusätzlich möglich');
      await beendeApp(tester);
    });

    for (final jahr in [2026, 2027]) {
      testWidgets('Voraussetzungen $jahr ohne Bescheid, wörtlich', (tester) async {
        await starte(tester, haushalt(jahr: jahr));
        final liste = _check(tester);
        expect({
          for (final leistung in Leistung.values)
            leistung: liste[leistungText(leistung)]!.voraussetzung.replaceAll('\u00A0', ' '),
        }, {
          Leistung.wohngeld: 'Wohngeldstelle der Gemeinde; in der Regel nicht neben '
              'Grundsicherung oder Grundsicherungsgeld',
          Leistung.kindergeld: 'Familienkasse; bis 18 Jahre, in Ausbildung bis 25 Jahre',
          Leistung.kinderzuschlag:
              'Familienkasse; Antrag für 6 Monate, grundsätzlich keine Rückwirkung',
          Leistung.bildungTeilhabe: 'Schulbedarf, Mittagessen, Ausflüge, Nachhilfe, '
              'Kita-Gebühren – Kommune oder Jobcenter',
          Leistung.riester: jahr == 2026
              ? '175 € je Förderberechtigtem und 300 € je Kind; Eigenbeitrag 4 % vom '
                  'Vorjahresbrutto'
              : 'Bis zu 540 € und 300 € je Kind, abhängig vom Eigenbeitrag; ab 120 € '
                  'Eigenbeitrag im Jahr',
          Leistung.sparzulage: 'VL über den Arbeitgeber: Fonds 20 % von 400 €, Bausparen 9 % '
              'von 470 €; Antrag beim Finanzamt',
          Leistung.wohnungsbaupraemie: '10 % auf bis zu 700 € eigene Bauspareinzahlung je '
              'Person; Antrag über die Bausparkasse',
          Leistung.entlastungsbetrag:
              'Freibetrag, kein Zuschuss – mindert das zu versteuernde Einkommen',
          Leistung.grundsicherung:
              'Sozialamt; in der Regel nicht neben Wohngeld, Vermögen wird angerechnet',
          Leistung.grundrentenzuschlag:
              'prüft die Rentenversicherung von sich aus (ab 33 Beitragsjahren)',
          Leistung.rundfunkbeitrag:
              'Beitragsservice; nicht bei reinem Wohngeld (dort gegebenenfalls Härtefall)',
          Leistung.heizungstausch:
              'Förderprogramme für Eigentümer; Konditionen ändern sich häufig',
          Leistung.sanierung: '20 % der Kosten über 3 Jahre, höchstens 40.000 €; nicht '
              'zusammen mit KfW-Förderung',
          Leistung.sozialtarife:
              'Sozialticket, Stromspar-Check, Kultur – oft mit Wohngeld- oder KiZ-Bescheid',
        });
        await beendeApp(tester);
      });
    }

    for (final (fall, vorbereiten) in [
      ('ohne Riester-Beleg', haushalt(lohn: 0, rente: 1000)),
      ('Riester vor 2027', haushalt(riester: DateTime.utc(2026, 3, 1))),
      ('Riester ab 2027', haushalt(riester: DateTime.utc(2027, 1, 4))),
      (
        'Bescheide',
        haushalt(bewilligungen: [
          for (var i = 0; i < 2; i++)
            bescheid('wohngeld', DateTime.utc(2026, 12, 1), DateTime.utc(2027, 11, 30), 90),
        ]),
      ),
      (
        'ausgeschlossen',
        haushalt(bewilligungen: [
          bescheid('grundsicherungsgeld', DateTime.utc(2026, 12, 1), DateTime.utc(2027, 5, 31),
              900),
        ]),
      ),
    ]) {
      testWidgets('1100 × 700, 2027: nichts in der Check-Liste ist gekürzt, $fall',
          (tester) async {
        await starte(tester, vorbereiten);
        tester.view.physicalSize = const Size(1100, 700);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (final MapEntry(key: name, value: zeile) in _check(tester).entries) {
          for (final text in [zeile.voraussetzung, if (zeile.typ != null) zeile.status]) {
            if (text.isEmpty) continue;
            for (final absatz in tester.renderObjectList<RenderParagraph>(
              find.descendant(of: find.byType(Datentabelle), matching: find.text(text)),
            )) {
              expect(absatz.didExceedMaxLines, isFalse, reason: '$name: $text');
            }
          }
        }
        await beendeApp(tester);
      });
    }

    group('Hinweis, Kennzahlen und Voraussetzungen', () {
      DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);
      String mit(String satz) => satz.replaceAll(' €', '\u00A0€');

      final wohngeld = bescheid('wohngeld', tag(2026, 12, 1), tag(2027, 11, 30), 180);
      final kinderzuschlag =
          bescheid('kinderzuschlag', tag(2026, 12, 1), tag(2027, 5, 31), 250);
      final grundsicherungsgeld =
          bescheid('grundsicherungsgeld', tag(2026, 12, 1), tag(2027, 5, 31), 650);
      final grundsicherung =
          bescheid('grundsicherung_alter', tag(2026, 12, 1), tag(2027, 11, 30), 210);
      BewilligungenCompanion antrag(String art) =>
          BewilligungenCompanion.insert(art: art, beantragtAm: Value(tag(2026, 11, 5)));

      BewilligungenCompanion ohneZeitraum(String art) =>
          BewilligungenCompanion.insert(art: art, bescheidVom: Value(tag(2026, 11, 12)));

      const imJahr = ' Dazu Riester-Zulagen: höchstens 540,00 € im Jahr, abhängig vom '
          'Eigenbeitrag; Arbeitnehmersparzulage (VL): höchstens 123,00 € im Jahr, meist erst '
          'nach der Sperrfrist ausgezahlt.';
      const imJahrMitKind = ' Dazu Riester-Zulagen: höchstens 840,00 € im Jahr, abhängig vom '
          'Eigenbeitrag; Arbeitnehmersparzulage (VL): höchstens 123,00 € im Jahr, meist erst '
          'nach der Sperrfrist ausgezahlt.';
      const nurEine = ' Wohngeld und Grundsicherung schließen sich in der Regel aus; gezählt '
          'ist nur eine der beiden.';
      const praemie = 'Zusätzlich möglich: Wohnungsbauprämie – zusammen 5,83 € im Monat.$imJahr';
      const beides = 'Zusätzlich möglich: Wohngeld / Lastenzuschuss und Wohnungsbauprämie – '
          'zusammen 306,83 € im Monat.$imJahr';
      const geschaetzt = 'Anspruch wahrscheinlich';
      const ohneKind = 'kein Kind mit Kindergeld';
      const neben = 'in der Regel nicht neben Grundsicherung';

      for (final (fall, daten, zusatzWohngeld, zusatzKinderzuschlag, typ, text) in [
        ('ohne Bescheid', haushalt(), geschaetzt, ohneKind, StatusTyp.positiv, beides),
        (
          'Wohngeld läuft',
          haushalt(bewilligungen: [wohngeld]),
          'Schätzung; bewilligt sind 180,00 €',
          ohneKind,
          StatusTyp.positiv,
          'Bewilligt: Wohngeld, 180,00 € im Monat. $praemie',
        ),
        (
          'Lastenzuschuss läuft',
          haushalt(eigenheim: true, bewilligungen: [wohngeld]),
          'Schätzung; bewilligt sind 180,00 €',
          ohneKind,
          StatusTyp.positiv,
          'Bewilligt: Lastenzuschuss, 180,00 € im Monat. $praemie',
        ),
        (
          'Wohngeld läuft ohne Betrag',
          haushalt(bewilligungen: [
            bescheid('wohngeld', tag(2026, 12, 1), tag(2027, 11, 30), null),
          ]),
          'Schätzung; bewilligt bis 30.11.2027',
          ohneKind,
          StatusTyp.positiv,
          'Bewilligt: Wohngeld. $praemie',
        ),
        (
          'Wohngeld beginnt erst',
          haushalt(bewilligungen: [
            bescheid('wohngeld', tag(2027, 2, 1), tag(2028, 1, 31), 180),
          ]),
          'Schätzung; bewilligt ab 01.02.2027',
          ohneKind,
          StatusTyp.info,
          praemie,
        ),
        (
          'Wohngeld beantragt',
          haushalt(bewilligungen: [antrag('wohngeld')]),
          'Anspruch wahrscheinlich · beantragt',
          ohneKind,
          StatusTyp.positiv,
          beides,
        ),
        (
          'Wohngeld knapp darüber und beantragt',
          haushalt(lohn: 27500, bewilligungen: [antrag('wohngeld')]),
          'knapp darüber – Antrag prüfen · beantragt',
          ohneKind,
          StatusTyp.info,
          praemie,
        ),
        (
          'im Monat etwas, im Jahr nur Riester',
          haushalt(lohn: 98500, kinder: 1),
          'Einkommen zu hoch',
          'möglich – KiZ-Lotse prüfen',
          StatusTyp.info,
          'Zusätzlich möglich: Kindergeld und Kinderzuschlag (KiZ) – zusammen 564,00 € im '
              'Monat. Dazu Riester-Zulagen: höchstens 840,00 € im Jahr, abhängig vom '
              'Eigenbeitrag.',
        ),
        (
          'Kinderzuschlag beantragt',
          haushalt(kinder: 1, kindergeld: true, bewilligungen: [antrag('kinderzuschlag')]),
          geschaetzt,
          'möglich – KiZ-Lotse prüfen · beantragt',
          StatusTyp.positiv,
          'Zusätzlich möglich: Wohngeld / Lastenzuschuss, Kinderzuschlag (KiZ) und '
              'Wohnungsbauprämie – zusammen 753,83 € im Monat.$imJahrMitKind',
        ),
        (
          'Wohngeld und Kinderzuschlag laufen, langer Hinweis',
          haushalt(kinder: 1, bewilligungen: [wohngeld, kinderzuschlag]),
          'Schätzung; bewilligt sind 180,00 €',
          'Schätzung; bewilligt sind 250,00 €',
          StatusTyp.positiv,
          'Bewilligt: Wohngeld und Kinderzuschlag, zusammen 430,00 € im Monat. Zusätzlich '
              'möglich: Kindergeld und Wohnungsbauprämie – zusammen 272,83 € im '
              'Monat.$imJahrMitKind',
        ),
        (
          'beide laufen, ein Betrag fehlt',
          haushalt(kinder: 1, bewilligungen: [
            wohngeld,
            bescheid('kinderzuschlag', tag(2026, 12, 1), tag(2027, 5, 31), null),
          ]),
          'Schätzung; bewilligt sind 180,00 €',
          'Schätzung; bewilligt bis 31.05.2027',
          StatusTyp.positiv,
          'Bewilligt: Wohngeld und Kinderzuschlag. Zusätzlich möglich: Kindergeld und '
              'Wohnungsbauprämie – zusammen 272,83 € im Monat.$imJahrMitKind',
        ),
        (
          'Grundsicherungsgeld läuft',
          haushalt(kinder: 1, kindergeld: true, bewilligungen: [grundsicherungsgeld]),
          neben,
          neben,
          StatusTyp.positiv,
          'Bewilligt: Grundsicherungsgeld, 650,00 € im Monat. Zusätzlich möglich: '
              'Wohnungsbauprämie – zusammen 5,83 € im Monat.$imJahrMitKind',
        ),
        (
          'Grundsicherung im Alter läuft',
          haushalt(lohn: 0, rente: 1000, bewilligungen: [grundsicherung]),
          neben,
          ohneKind,
          StatusTyp.positiv,
          'Bewilligt: Grundsicherung, 210,00 € im Monat. Zusätzlich möglich: '
              'Wohnungsbauprämie – zusammen 5,83 € im Monat.',
        ),
        (
          'ausgeschlossen und beantragt',
          haushalt(bewilligungen: [grundsicherungsgeld, antrag('wohngeld')]),
          neben,
          ohneKind,
          StatusTyp.positiv,
          'Bewilligt: Grundsicherungsgeld, 650,00 € im Monat. $praemie',
        ),
        (
          'entweder – oder',
          haushalt(lohn: 0, rente: 1000),
          'entweder – oder mit Grundsicherung',
          ohneKind,
          StatusTyp.positiv,
          'Zusätzlich möglich: Wohngeld / Lastenzuschuss und Wohnungsbauprämie – zusammen '
              '348,83 € im Monat.$nurEine',
        ),
        (
          'Kinderzuschlag läuft, entweder – oder, langer Hinweis',
          haushalt(
            lohn: 12000,
            rente2: 900,
            kinder: 1,
            kindergeld: true,
            bewilligungen: [kinderzuschlag],
          ),
          'entweder – oder mit Grundsicherung',
          'Schätzung; bewilligt sind 250,00 €',
          StatusTyp.positiv,
          'Bewilligt: Kinderzuschlag, 250,00 € im Monat. Zusätzlich möglich: '
              'Wohnungsbauprämie und Grundsicherung im Alter – zusammen 784,82 € im '
              'Monat.$imJahrMitKind$nurEine',
        ),
        (
          'ohne Einkommen',
          haushalt(lohn: 0),
          geschaetzt,
          ohneKind,
          StatusTyp.warnung,
          'Noch kein Einkommen erfasst – Lohn und Renten im Modul Steuer eintragen.',
        ),
        (
          'ohne Einkommen, nur Grundsicherungsgeld läuft',
          haushalt(lohn: 0, bewilligungen: [grundsicherungsgeld]),
          neben,
          ohneKind,
          StatusTyp.info,
          'Bewilligt: Grundsicherungsgeld, 650,00 € im Monat. Für die Schätzung fehlt das '
              'Einkommen – Lohn und Renten im Modul Steuer eintragen.',
        ),
        (
          'ohne Wohnkosten',
          haushalt(miete: 0),
          'Wohnkosten fehlen',
          ohneKind,
          StatusTyp.info,
          'Für das Wohngeld fehlen die Wohnkosten – im Bereich Wohngeld unter „Wohnung '
              'ändern“ eintragen.',
        ),
        (
          'ohne Wohnkosten, Wohngeld läuft',
          haushalt(miete: 0, bewilligungen: [wohngeld]),
          'Schätzung; bewilligt sind 180,00 €',
          ohneKind,
          StatusTyp.info,
          'Bewilligt: Wohngeld, 180,00 € im Monat. Für das Wohngeld fehlen die Wohnkosten – im '
              'Bereich Wohngeld unter „Wohnung ändern“ eintragen.',
        ),
        (
          'nichts mehr möglich, Wohngeld läuft',
          haushalt(lohn: 45000, riester: tag(2026, 3, 1), bewilligungen: [wohngeld]),
          'Schätzung; bewilligt sind 180,00 €',
          ohneKind,
          StatusTyp.positiv,
          'Bewilligt: Wohngeld, 180,00 € im Monat. Derzeit ist keine weitere Leistung möglich.',
        ),
      ]) {
        testWidgets('Hinweis und Kennzahlen: $fall', (tester) async {
          await starte(tester, daten);
          expect((_hinweis(tester).typ, _hinweis(tester).text), (typ, mit(text)));
          final kennzahlen = _kennzahlen(tester);
          expect(kennzahlen[1].$3, mit(zusatzWohngeld));
          expect(kennzahlen[3].$3, mit(zusatzKinderzuschlag));
          tester.view.physicalSize = const Size(1100, 700);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          for (final satz in [mit(text), mit(zusatzWohngeld), mit(zusatzKinderzuschlag)]) {
            for (final absatz in tester.renderObjectList<RenderParagraph>(find.text(satz))) {
              expect(absatz.didExceedMaxLines, isFalse, reason: satz);
            }
          }
          await beendeApp(tester);
        });
      }

      testWidgets('nicht lesbare Bewilligungen: Die Schätzung bleibt, der Hinweis sagt es',
          (tester) async {
        await starte(
          tester,
          haushalt(lohn: 12000, rente2: 900, kinder: 1, kindergeld: true),
          ueberschreiben: [
            bewilligungenProvider.overrideWith((_) => Stream.error(StateError('gesperrt'))),
          ],
        );
        expect(
          (_hinweis(tester).typ, _hinweis(tester).text),
          (
            StatusTyp.warnung,
            mit('Die Bewilligungen ließen sich nicht lesen; gezeigt ist nur die Schätzung. '
                'Zusätzlich möglich: Kinderzuschlag (KiZ), Wohnungsbauprämie und Grundsicherung '
                'im Alter – zusammen 1.081,82 € im Monat.$imJahrMitKind$nurEine'),
          ),
        );
        expect(_check(tester), hasLength(15));
        expect(find.byType(Bewilligungskarte), findsOneWidget);
        await beendeApp(tester);
      });

      testWidgets('nicht lesbare Bewilligungen ohne Einkommen', (tester) async {
        await starte(tester, haushalt(lohn: 0), ueberschreiben: [
          bewilligungenProvider.overrideWith((_) => Stream.error(StateError('gesperrt'))),
        ]);
        expect(
          (_hinweis(tester).typ, _hinweis(tester).text),
          (
            StatusTyp.warnung,
            'Die Bewilligungen ließen sich nicht lesen; gezeigt ist nur die Schätzung. Noch kein '
                'Einkommen erfasst – Lohn und Renten im Modul Steuer eintragen.',
          ),
        );
        await beendeApp(tester);
      });

      const w = 'Wohngeld / Lastenzuschuss';
      const k = 'Kinderzuschlag (KiZ)';
      const g = 'Grundsicherung im Alter';
      const nichtBeides = 'Beides zusammen gibt es in der Regel nicht.';
      const altesRecht = 'Ein Bescheid von vor 2027 gilt grundsätzlich weiter.';
      BewilligungenCompanion alt({double? betrag}) => bescheid(
            'wohngeld',
            tag(2026, 12, 1),
            tag(2027, 11, 30),
            betrag,
            vom: tag(2026, 11, 20),
          );
      BewilligungenCompanion kuenftig(String art) =>
          bescheid(art, tag(2027, 6, 1), tag(2028, 5, 31), 180);
      BewilligungenCompanion abgelaufen(String art) =>
          bescheid(art, tag(2025, 12, 1), tag(2026, 11, 30), 180);

      for (final (fall, daten, texte) in [
        (
          'läuft',
          haushalt(kinder: 1, bewilligungen: [wohngeld, kinderzuschlag]),
          {
            w: 'Betrag laut Bescheid; die App schätzt 451,00 € im Monat.',
            k: 'Betrag laut Bescheid; die App schätzt 297,00 € im Monat.',
          },
        ),
        (
          'läuft, aber ohne Schätzbetrag',
          haushalt(lohn: 45000, bewilligungen: [wohngeld, kinderzuschlag]),
          {
            w: 'Betrag laut Bescheid; die App schätzt derzeit keinen Betrag.',
            k: 'Betrag laut Bescheid; die App schätzt derzeit keinen Betrag.',
          },
        ),
        (
          'läuft ohne Betrag',
          haushalt(bewilligungen: [
            bescheid('wohngeld', tag(2026, 12, 1), tag(2027, 11, 30), null),
            bescheid('kinderzuschlag', tag(2026, 12, 1), tag(2027, 5, 31), null),
          ]),
          {
            w: 'Kein Betrag eingetragen; die App schätzt 301,00 € im Monat.',
            k: 'Kein Betrag eingetragen; die App schätzt derzeit auch keinen.',
          },
        ),
        (
          'Bescheid von vor 2027',
          haushalt(bewilligungen: [alt(betrag: 180)]),
          {w: 'Betrag laut Bescheid, geschätzt 301,00 €. $altesRecht'},
        ),
        (
          'Bescheid von vor 2027, ohne Schätzbetrag',
          haushalt(lohn: 45000, bewilligungen: [alt(betrag: 180)]),
          {w: 'Betrag laut Bescheid. $altesRecht'},
        ),
        (
          'Bescheid von vor 2027, ohne Betrag',
          haushalt(bewilligungen: [alt()]),
          {w: 'Kein Betrag eingetragen. $altesRecht'},
        ),
        (
          'derselbe Bescheid im Planjahr 2026',
          haushalt(jahr: 2026, lohn: 45000, bewilligungen: [alt(betrag: 180)]),
          {w: 'Betrag laut Bescheid; die App schätzt derzeit keinen Betrag.'},
        ),
        (
          'beginnt erst',
          haushalt(bewilligungen: [kuenftig('wohngeld')]),
          {w: 'Betrag laut Bescheid; die App schätzt 301,00 € im Monat.'},
        ),
        (
          'Grundsicherungsgeld läuft',
          haushalt(kinder: 1, bewilligungen: [grundsicherungsgeld]),
          {
            w: 'Grundsicherungsgeld ist bewilligt. $nichtBeides',
            k: 'Grundsicherungsgeld ist bewilligt. $nichtBeides',
          },
        ),
        (
          'Grundsicherungsgeld beginnt erst',
          haushalt(kinder: 1, bewilligungen: [kuenftig('grundsicherungsgeld')]),
          {
            w: 'Grundsicherungsgeld ist ab 01.06.2027 bewilligt. $nichtBeides',
            k: 'Grundsicherungsgeld ist ab 01.06.2027 bewilligt. $nichtBeides',
          },
        ),
        (
          'Grundsicherung im Alter läuft',
          haushalt(lohn: 0, rente: 1000, bewilligungen: [grundsicherung]),
          {
            w: 'Grundsicherung ist bewilligt. $nichtBeides',
            g: 'Betrag laut Bescheid; die App schätzt 245,50 € im Monat.',
          },
        ),
        (
          'Grundsicherung im Alter beginnt erst',
          haushalt(lohn: 0, rente: 1000, bewilligungen: [kuenftig('grundsicherung_alter')]),
          {w: 'Grundsicherung ist ab 01.06.2027 bewilligt. $nichtBeides'},
        ),
        (
          'Wohngeld schließt Grundsicherung aus',
          haushalt(lohn: 0, rente: 1000, bewilligungen: [wohngeld]),
          {g: 'Wohngeld ist bewilligt. $nichtBeides'},
        ),
        (
          'Wohngeld beginnt erst, Grundsicherung im Alter möglich',
          haushalt(lohn: 0, rente: 1000, bewilligungen: [kuenftig('wohngeld')]),
          {g: 'Wohngeld ist ab 01.06.2027 bewilligt. $nichtBeides'},
        ),
        (
          'ausgeschlossen geht dem eigenen Antrag vor',
          haushalt(bewilligungen: [grundsicherungsgeld, antrag('wohngeld')]),
          {w: 'Grundsicherungsgeld ist bewilligt. $nichtBeides'},
        ),
        (
          'entweder – oder, Wohngeld ist höher',
          haushalt(lohn: 0, rente: 1000, bewilligungen: [antrag('wohngeld')]),
          {
            w: 'In der Regel nur eine der beiden Leistungen; gezählt ist diese, weil sie höher '
                'ist.',
            g: 'In der Regel nur eine der beiden Leistungen; gezählt ist die andere, weil sie '
                'höher ist.',
          },
        ),
        (
          'entweder – oder, beide gleich hoch',
          haushalt(lohn: 0, rente: 778.09),
          {
            for (final leistung in [w, g])
              leistung: 'In der Regel nur eine der beiden Leistungen; beide sind gleich hoch, '
                  'gezählt ist eine davon.',
          },
        ),
        (
          'beantragt',
          haushalt(kinder: 1, bewilligungen: [antrag('wohngeld'), antrag('kinderzuschlag')]),
          {
            w: 'Schätzung der App: Anspruch wahrscheinlich. Wohngeldstelle der Gemeinde',
            k: 'Schätzung der App: möglich. Familienkasse',
          },
        ),
        (
          'beantragt, Schätzung ohne Anspruch',
          haushalt(
            lohn: 0,
            rente: 3000,
            kinder: 1,
            bewilligungen: [
              for (final art in ['wohngeld', 'kinderzuschlag', 'grundsicherung_alter']) antrag(art),
            ],
          ),
          {
            w: 'Schätzung der App: Einkommen zu hoch. Wohngeldstelle der Gemeinde',
            k: 'Schätzung der App: Mindesteinkommen nicht erreicht. Familienkasse',
            g: 'Schätzung der App: Bedarf gedeckt. Sozialamt',
          },
        ),
        (
          'beantragt, Wohngeld knapp darüber',
          haushalt(lohn: 27500, bewilligungen: [antrag('wohngeld')]),
          {
            w: 'Schätzung der App: knapp darüber – Antrag prüfen. Wohngeldstelle der Gemeinde',
          },
        ),
        (
          'beantragt, Einkommen zu hoch für den Kinderzuschlag',
          haushalt(
            lohn: 45000,
            gehalt: 4000,
            kinder: 1,
            bewilligungen: [antrag('kinderzuschlag')],
          ),
          {k: 'Schätzung der App: Einkommen zu hoch. Familienkasse'},
        ),
        (
          'nur ein Bescheid ohne Zeitraum, Grundsicherung möglich',
          haushalt(lohn: 0, rente: 600, miete: 0, bewilligungen: [
            ohneZeitraum('grundsicherung_alter'),
          ]),
          {g: 'Schätzung der App: möglich. Sozialamt'},
        ),
        (
          'nur ein Bescheid ohne Zeitraum, Wohngeld wahrscheinlich',
          haushalt(bewilligungen: [ohneZeitraum('wohngeld')]),
          {w: 'Schätzung der App: Anspruch wahrscheinlich. Wohngeldstelle der Gemeinde'},
        ),
        (
          'abgelaufen, Wohnkosten, Kind und Rente fehlen',
          haushalt(miete: 0, bewilligungen: [
            for (final art in ['wohngeld', 'kinderzuschlag', 'grundsicherung_alter'])
              abgelaufen(art),
          ]),
          {
            w: 'Für die Schätzung fehlen die Wohnkosten. Wohngeldstelle der Gemeinde',
            k: 'Die App schätzt dafür keinen Betrag. Familienkasse',
            g: 'Die App schätzt dafür keinen Betrag. Sozialamt',
          },
        ),
        (
          'Zeitraum fehlt',
          haushalt(lohn: 5000, rente2: 700, bewilligungen: [
            for (final art in ['wohngeld', 'grundsicherung_alter']) ohneZeitraum(art),
          ]),
          {
            // Beide sind möglich: Dann zählt, was sie füreinander bedeuten.
            g: 'In der Regel nur eine der beiden Leistungen; gezählt ist diese, weil sie höher '
                'ist.',
          },
        ),
        (
          'endet vor dem Planjahr',
          haushalt(bewilligungen: [
            bescheid('wohngeld', tag(2026, 1, 1), tag(2026, 12, 31), 180),
          ]),
          {w: 'Für 2027 ist kein Bescheid eingetragen; gezeigt ist die Schätzung.'},
        ),
      ]) {
        testWidgets('Voraussetzung, $fall', (tester) async {
          await starte(tester, daten);
          tester.view.physicalSize = const Size(1100, 700);
          await tester.pumpAndSettle();
          final liste = _check(tester);
          for (final MapEntry(key: leistung, value: text) in texte.entries) {
            expect(liste[leistung]!.voraussetzung, mit(text), reason: leistung);
            for (final absatz in tester.renderObjectList<RenderParagraph>(
              find.descendant(of: find.byType(Datentabelle), matching: find.text(mit(text))),
            )) {
              expect(absatz.didExceedMaxLines, isFalse, reason: text);
            }
          }
          await beendeApp(tester);
        });
      }

      for (final (erfasst, vorlaeufig, text) in [
        (true, false, 'Familienkasse; bis 18 Jahre, in Ausbildung bis 25 Jahre'),
        (
          true,
          true,
          'Familienkasse; gerechnet mit geplanten 267 €, beschlossen sind 259 €',
        ),
        (
          false,
          false,
          'Familienkasse; erkannt am Wort „Kindergeld“ in der Bezeichnung der Einnahme',
        ),
        (
          false,
          true,
          'Familienkasse; gesucht ist „Kindergeld“ in der Einnahme; 267 € geplant, 259 € '
              'beschlossen',
        ),
      ]) {
        testWidgets(
            'Kindergeld ${erfasst ? '' : 'nicht '}erfasst, '
            'Betrag ${vorlaeufig ? 'noch nicht ' : ''}beschlossen', (tester) async {
          await starte(
            tester,
            haushalt(kinder: 1, kindergeld: erfasst),
            weitere: [
              if (vorlaeufig) const GelieferterWert('P_KiG', 267, 'Entwurf', vorlaeufig: true),
            ],
          );
          tester.view.physicalSize = const Size(1100, 700);
          await tester.pumpAndSettle();
          expect(_check(tester)['Kindergeld']!.voraussetzung, mit(text));
          final absatz = tester.renderObject<RenderParagraph>(find.text(mit(text)));
          expect(absatz.didExceedMaxLines, isFalse);
          await beendeApp(tester);
        });
      }

      testWidgets('ohne Kind nennt das Kindergeld keinen geplanten Betrag', (tester) async {
        await starte(tester, haushalt(), weitere: const [
          GelieferterWert('P_KiG', 267, 'Entwurf', vorlaeufig: true),
        ]);
        expect(_check(tester)['Kindergeld']!.voraussetzung,
            'Familienkasse; bis 18 Jahre, in Ausbildung bis 25 Jahre');
        await beendeApp(tester);
      });

      const rechner = 'Offizielle Rechner: Wohngeldrechner des Bundesbauministeriums, KiZ-Lotse '
          'der Familienkasse.';
      const ausschluss = 'verbindlich entscheidet die zuständige Stelle. Wohngeld und '
          'Grundsicherung schließen sich in der Regel aus, Wohngeld und Kinderzuschlag nicht. '
          'Vermögen prüft die App nicht';
      const familie = 'Der Kinderzuschlag setzt grundsätzlich voraus, dass die Familie damit und '
          'mit Wohngeld ohne Grundsicherungsgeld auskommt; das prüft die App nicht. ';
      for (final (jahr, kinder) in [(2026, 0), (2026, 1), (2027, 0), (2027, 1), (2028, 0)]) {
        testWidgets('Fußnote der Check-Liste $jahr mit $kinder Kindern', (tester) async {
          await starte(tester, haushalt(jahr: jahr, kinder: kinder));
          final anfang = jahr == 2026
              ? 'Orientierung – $ausschluss. '
              : 'Orientierung – beim Wohngeld nach den Regeln ab 2027; $ausschluss; bei mehr als '
                  '60.000 € (erste Person, 30.000 € je weitere) entfällt Wohngeld meist. ';
          expect(find.text(mit('$anfang${kinder == 0 ? '' : familie}$rechner')), findsOneWidget);
          await _tippe(tester, _chip('Wohngeld'));
          expect(find.textContaining('Orientierung – '), findsNothing);
          await beendeApp(tester);
        });
      }

      for (final (fall, bewilligung) in [
        ('der Kinderzuschlag läuft', kinderzuschlag),
        ('Grundsicherungsgeld läuft', grundsicherungsgeld),
      ]) {
        testWidgets('Fußnote mit Kind ohne den Satz zum Kinderzuschlag: $fall', (tester) async {
          await starte(tester, haushalt(kinder: 1, bewilligungen: [bewilligung]));
          expect(_check(tester)[k]!.zusaetzlich, '–');
          expect(find.textContaining('Orientierung – '), findsOneWidget);
          expect(find.textContaining('Der Kinderzuschlag setzt'), findsNothing);
          await beendeApp(tester);
        });
      }
    });

    group('Wohngeld mit dem geplanten Pauschbetrag', () {
      final anfang = 'Die App rechnet mit dem geltenden Pauschbetrag für Werbungskosten, '
          '${euroGanz(1230)}. Mit den geplanten ${euroGanz(1430)} läge die Schätzung unter '
          '„Aktuell“ bei rund ';
      final satz = find.textContaining('Die App rechnet mit dem geltenden Pauschbetrag');
      String ganz(double geplant, double heute) => '$anfang${euroGanz(geplant)} statt '
          '${euroGanz(heute)} im Monat – vorläufig, das Gesetz ist noch nicht beschlossen.';
      final laufend = DateTime.utc(2026, 12, 1);
      final ende = DateTime.utc(2027, 11, 30);

      for (final (fall, daten, geplant, heute, inDerListe) in [
        ('2027', haushalt(), 307.0, 301.0, 301.0),
        ('2028', haushalt(jahr: 2028), 307.0, 301.0, 301.0),
        ('im Eigenheim', haushalt(eigenheim: true), 307.0, 301.0, 301.0),
        (
          'zwei Personen mit Lohn',
          haushalt(lohn: 18000, lohn2: 12000, miete: 700),
          251.0,
          240.0,
          240.0,
        ),
        ('nur mit dem geplanten Betrag Wohngeld', haushalt(lohn: 27500), 21.0, 0.0, 0.0),
        (
          'mit laufendem Bescheid',
          haushalt(bewilligungen: [bescheid('wohngeld', laufend, ende, 180)]),
          307.0,
          301.0,
          180.0,
        ),
        (
          'neben Grundsicherungsgeld',
          haushalt(bewilligungen: [bescheid('grundsicherungsgeld', laufend, ende, 650)]),
          307.0,
          301.0,
          301.0,
        ),
      ]) {
        testWidgets('Satz unter der Tabelle: $fall', (tester) async {
          await starte(tester, daten);
          // Kennzahl, Hinweis und Check-Liste kennen nur das geltende Ergebnis.
          expect(satz, findsNothing);
          expect(_kennzahlen(tester)[1].$2, euro(heute));
          expect(_check(tester)['Wohngeld / Lastenzuschuss']!.monat, euro(inDerListe));
          expect(find.textContaining('${geplant.round()},00'), findsNothing);
          await _tippe(tester, _chip('Wohngeld'));
          expect(satz, findsOneWidget);
          expect(tester.widget<Text>(satz).data, ganz(geplant, heute));
          expect(_werte(tester, _wohngeldTitel)['Wohngeld pro Monat']!.$1.first, euro(heute));
          final tabelle = find.byType(Wertetabelle);
          expect(tester.getTopLeft(satz).dy - tester.getBottomLeft(tabelle).dy, 16);
          await _tippe(tester, _chip('Einkommen'));
          expect(satz, findsNothing);
          await beendeApp(tester);
        });
      }

      testWidgets('mit eigenem Szenario meint der Satz weiter „Aktuell“', (tester) async {
        await starte(tester, (db) async {
          await haushalt()(db);
          await db.update(db.zuschussangaben).write(const ZuschussangabenCompanion(
                szenarioMitglieder: Value(1),
                szenarioEinkommen: Value(1200),
              ));
        });
        await _tippe(tester, _chip('Wohngeld'));
        final werte = _werte(tester, _wohngeldTitel)['Wohngeld pro Monat']!.$1;
        expect(werte, [euro(301), euro(190)]);
        expect(tester.widget<Text>(satz).data, ganz(307, 301));
        await beendeApp(tester);
      });

      for (final (fall, daten) in [
        ('2026', haushalt(jahr: 2026)),
        ('ohne Lohn', haushalt(lohn: 0, rente: 1000)),
        ('bei gleichem Ergebnis', haushalt(lohn: 45000)),
        ('bei eigenem Pauschbetrag', haushalt(pauschbetrag: 1300)),
      ]) {
        testWidgets('kein Satz $fall', (tester) async {
          await starte(tester, daten);
          await _tippe(tester, _chip('Wohngeld'));
          expect(satz, findsNothing);
          expect(find.textContaining('noch nicht beschlossen'), findsNothing);
          await beendeApp(tester);
        });
      }

      testWidgets('ist der Betrag beschlossen, rechnet die App damit', (tester) async {
        await starte(tester, haushalt(), danach: [
          const Parameterlieferung(nummer: 3, jahre: {
            2027: [GelieferterWert('P_ANPausch', 1430, '§ 9a EStG')],
          }),
        ]);
        expect(_kennzahlen(tester)[1].$2, euro(307));
        await _tippe(tester, _chip('Wohngeld'));
        expect(satz, findsNothing);
        await _tippe(tester, _chip('Einkommen'));
        expect(find.text('je Person höchstens der Pauschbetrag von ${euroGanz(1430)}'),
            findsOneWidget);
        await beendeApp(tester);
      });
    });

    group('Fußzeilen im Bereich „Einkommen“', () {
      const nurPauschbetrag = 'Beim Wohngeld zählt ab 2027 nur noch der Pauschbetrag, auch wenn '
          'deine Werbungskosten höher sind.';
      final mitSteuer = '$nurPauschbetrag Die Steuerschätzung rechnet schon mit dem geplanten '
          'Pauschbetrag von ${euroGanz(1430)} oder mit deinen höheren Werbungskosten.';
      final geltend = 'je Person höchstens der geltende Pauschbetrag von ${euroGanz(1230)}';

      for (final (fall, daten, text, abzug, hinweis) in [
        ('zwei Löhne', haushalt(lohn: 15000, lohn2: 9000), mitSteuer, 2460.0, geltend),
        ('auch 2028', haushalt(jahr: 2028), mitSteuer, 1230.0, geltend),
        ('höhere Werbungskosten', haushalt(entfernung: 60), mitSteuer, 1230.0, geltend),
        ('ohne Lohn', haushalt(lohn: 0, rente: 1000), nurPauschbetrag, 0.0, geltend),
        ('Lohn unter dem Pauschbetrag', haushalt(lohn: 1000), nurPauschbetrag, 1000.0, geltend),
        (
          'eigener Pauschbetrag',
          haushalt(pauschbetrag: 1300),
          nurPauschbetrag,
          1300.0,
          'je Person höchstens der Pauschbetrag von ${euroGanz(1300)}',
        ),
      ]) {
        testWidgets('Werbungskosten ab 2027: $fall', (tester) async {
          await starte(tester, daten);
          await _tippe(tester, _chip('Einkommen'));
          tester.view.physicalSize = const Size(1100, 700);
          await tester.pumpAndSettle();
          expect(_einkommen(tester)['– Werbungskosten']!.$3, euro(abzug == 0 ? 0 : -abzug));
          final absatz = tester.renderObject<RenderParagraph>(find.text(hinweis));
          expect(absatz.didExceedMaxLines, isFalse);
          expect(find.text(text), findsOneWidget);
          expect(
            tester.getTopLeft(find.text(text)).dy -
                tester.getBottomLeft(find.byType(Personentabelle)).dy,
            16,
          );
          await beendeApp(tester);
        });
      }

      testWidgets('2026 stehen dort keine Fußzeilen', (tester) async {
        await starte(tester, haushalt(jahr: 2026, kinder: 1));
        await _tippe(tester, _chip('Einkommen'));
        expect(find.textContaining('Beim Wohngeld zählt'), findsNothing);
        expect(find.textContaining('Der Höchstbetrag 2027'), findsNothing);
        await beendeApp(tester);
      });

      const offen = [GelieferterWert('P_KiZMax', 297, 'Entwurf', vorlaeufig: true)];
      for (final (fall, daten, weitere, steht) in [
        ('mit Kind', haushalt(kinder: 1), offen, true),
        ('ohne Kind', haushalt(), offen, false),
        ('mit beschlossenem Betrag', haushalt(kinder: 1), const <GelieferterWert>[], false),
        ('2028', haushalt(jahr: 2028, kinder: 1), offen, false),
      ]) {
        testWidgets('Höchstbetrag beim Kinderzuschlag: $fall', (tester) async {
          await starte(tester, daten, weitere: weitere);
          await _tippe(tester, _chip('Einkommen'));
          expect(
            find.text('Der Höchstbetrag 2027 beim Kinderzuschlag ist noch nicht bekannt gegeben. '
                'Die App rechnet mit ${euroGanz(297)}, weniger wird es nach geltendem Recht '
                'nicht.'),
            steht ? findsOneWidget : findsNothing,
          );
          await beendeApp(tester);
        });
      }
    });

    group('Prüfung der Mietenstufe', () {
      const stufe = 'Die Mietenstufen wurden zum 01.01.2027 neu festgelegt. Eingetragen ist Stufe '
          'IV. Bitte prüfe die Stufe deiner Gemeinde. Ändern kannst du sie im Bereich '
          '„Wohngeld“.';
      const mitFreibetrag = 'Die Mietenstufen wurden zum 01.01.2027 neu festgelegt. Eingetragen '
          'ist Stufe IV. Der Freibetrag für schwerbehinderte Haushaltsmitglieder gilt jetzt bei '
          'einem Grad der Behinderung von 100 oder ab Pflegegrad 3. Bitte prüfe beide Angaben. '
          'Ändern kannst du sie im Bereich „Wohngeld“.';
      final band = find.widgetWithText(Hinweisband, 'Stimmt so');
      final knopf = find.widgetWithText(TextButton, 'Stimmt so');

      Future<String> geprueft(WidgetTester tester, AppDatenbank db) async =>
          (await tester.runAsync(() => db.einstellung(Einstellung.wohngeldGeprueftAb)))!;

      for (final (schwerbehinderte, text) in [(0, stufe), (1, mitFreibetrag)]) {
        testWidgets('2027 mit $schwerbehinderte Freibeträgen: Band und „Stimmt so“',
            (tester) async {
          final db = await starte(tester, haushalt(schwerbehinderte: schwerbehinderte));
          for (final (bereich, steht) in [
            ('Wohngeld', true),
            ('Einkommen', false),
            ('Check', true),
          ]) {
            await _tippe(tester, _chip(bereich));
            expect(band, steht ? findsOneWidget : findsNothing, reason: bereich);
          }
          expect(
            (tester.widget<Hinweisband>(band).typ, tester.widget<Hinweisband>(band).text),
            (StatusTyp.info, text),
          );
          tester.view.physicalSize = const Size(1100, 700);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await _tippe(tester, knopf);
          expect(band, findsNothing);
          expect(find.byType(SnackBar), findsNothing);
          expect(await geprueft(tester, db), '2027');
          await beendeApp(tester);
        });
      }

      for (final (fall, daten) in [
        ('2026', haushalt(jahr: 2026)),
        ('2027 ohne Wohnkosten', haushalt(miete: 0)),
      ]) {
        testWidgets('kein Band $fall', (tester) async {
          await starte(tester, daten);
          expect(band, findsNothing);
          await beendeApp(tester);
        });
      }

      testWidgets('2028 steht es unter dem Band zu den Tabellen', (tester) async {
        final db = await starte(tester, haushalt(jahr: 2028));
        final texte = [
          for (final b in tester.widgetList<Hinweisband>(find.byType(Hinweisband))) b.text,
        ];
        expect(texte, hasLength(3));
        expect(texte[1], startsWith('Die Wohngeldtabellen der App haben den Stand 2025 bis 2027.'));
        expect(texte[2], stufe);
        await _tippe(tester, knopf);
        expect(await geprueft(tester, db), '2028');
        await beendeApp(tester);
      });

      testWidgets('einmal bestätigt bleibt es 2027, 2028 und 2026 weg', (tester) async {
        final db = await starte(tester, haushalt());
        await _tippe(tester, knopf);
        for (final jahr in ['2028', '2026', '2027']) {
          await tester.runAsync(() => db.setzeEinstellung(Einstellung.planjahr, jahr));
          await tester.pumpAndSettle();
          expect(band, findsNothing, reason: jahr);
        }
        await beendeApp(tester);
      });

      testWidgets('währenddessen gesperrt, ein Doppelklick schreibt einmal; nach einem Fehler '
          'geht es noch einmal', (tester) async {
        late _Ablage ablage;
        final db = await starte(tester, haushalt(), ueberschreiben: [
          zuschuesseRepositoryProvider
              .overrideWith((ref) => ablage = _Ablage(ref.watch(datenbankProvider))),
        ]);
        ablage.fehler = StateError('gesperrt');
        ablage.warten = Completer<void>();
        await tester.tap(knopf);
        await tester.tap(knopf);
        await tester.pump();
        expect(tester.widget<TextButton>(knopf).onPressed, isNull);
        await tester.tap(knopf);
        ablage.warten!.complete();
        await tester.pumpAndSettle();
        expect(ablage.aufrufe, 1);
        expect(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.text(nichtGespeichert(StateError('gesperrt'))),
          ),
          findsOneWidget,
        );
        expect(tester.widget<TextButton>(knopf).onPressed, isNotNull);
        expect(await geprueft(tester, db), '');

        ablage.fehler = null;
        await _tippe(tester, knopf);
        expect(band, findsNothing);
        expect(ablage.aufrufe, 2);
        expect(await geprueft(tester, db), '2027');
        await beendeApp(tester);
      });

      testWidgets('hat sich die Stufe inzwischen geändert, bestätigt der Klick sie nicht',
          (tester) async {
        final db = await starte(tester, haushalt());
        final druecken = tester.widget<TextButton>(knopf).onPressed!;
        await tester.runAsync(() => db
            .update(db.zuschussangaben)
            .write(const ZuschussangabenCompanion(mietenstufe: Value('V'))));
        druecken();
        await tester.pumpAndSettle();
        expect(await geprueft(tester, db), '');
        expect(
          tester.widget<Hinweisband>(band).text,
          stufe.replaceFirst('Stufe IV', 'Stufe V'),
        );
        await beendeApp(tester);
      });

      /// Was sich ändert, während das Band oder der Dialog schon offen ist.
      final inzwischen = <(String, Future<void> Function(AppDatenbank))>[
        (
          'ein Freibetrag eingetragen',
          (db) => db
              .update(db.zuschussangaben)
              .write(const ZuschussangabenCompanion(schwerbehinderte: Value(1))),
        ),
        ('das Planjahr 2026 gewählt', (db) => db.setzeEinstellung(Einstellung.planjahr, '2026')),
      ];
      for (final (fall, aendern) in inzwischen) {
        testWidgets('ist inzwischen $fall, bestätigt „Stimmt so“ nichts', (tester) async {
          final db = await starte(tester, haushalt());
          final druecken = tester.widget<TextButton>(knopf).onPressed!;
          await tester.runAsync(() => aendern(db));
          druecken();
          await tester.pumpAndSettle();
          expect(await geprueft(tester, db), '');
          expect(find.byType(SnackBar), findsNothing);
          await beendeApp(tester);
        });

        testWidgets('ist inzwischen $fall, speichert „Wohnung“ ohne zu bestätigen',
            (tester) async {
          final db = await starte(tester, haushalt());
          await _tippe(tester, _chip('Wohngeld'));
          await _tippe(tester, find.text('Wohnung ändern'));
          await tester.enterText(_feld('Kalte Nebenkosten im Monat'), '45');
          await tester.runAsync(() => aendern(db));
          await _tippe(tester, find.text('Speichern'));
          expect(find.byType(Dialograhmen), findsNothing);
          final angaben =
              (await tester.runAsync(() => db.select(db.zuschussangaben).getSingle()))!;
          expect(angaben.kalteNebenkosten, 45);
          expect(await geprueft(tester, db), '');
          await beendeApp(tester);
        });
      }

      testWidgets('eine unbekannte Stufe zählt als I und lässt sich bestätigen', (tester) async {
        final db = await starte(tester, (db) async {
          await haushalt()(db);
          await db
              .update(db.zuschussangaben)
              .write(const ZuschussangabenCompanion(mietenstufe: Value('VIII')));
        });
        expect(
          tester.widget<Hinweisband>(band).text,
          stufe.replaceFirst('Stufe IV', 'Stufe I'),
        );
        await _tippe(tester, knopf);
        expect(band, findsNothing);
        expect(await geprueft(tester, db), '2027');
        await beendeApp(tester);
      });

      for (final (fall, daten, titel, erwartet) in [
        ('„Wohnung“ bestätigt sie', haushalt(), 'Wohnung ändern', '2027'),
        (
          '„Wohnung“ bestätigt sie nicht, solange auch der Freibetrag zu prüfen ist',
          haushalt(schwerbehinderte: 1),
          'Wohnung ändern',
          '',
        ),
        ('„Haushalt“ bestätigt sie nicht', haushalt(), 'Haushalt ändern', ''),
        ('„Szenario“ bestätigt sie nicht', haushalt(), 'Szenario ändern', ''),
        ('„Wohnung“ 2026', haushalt(jahr: 2026), 'Wohnung ändern', ''),
      ]) {
        testWidgets('Speichern in $fall', (tester) async {
          final db = await starte(tester, daten);
          await _tippe(tester, _chip('Wohngeld'));
          await _tippe(tester, find.text(titel));
          await _tippe(tester, find.text('Speichern'));
          expect(find.byType(Dialograhmen), findsNothing);
          expect(await geprueft(tester, db), erwartet);
          await beendeApp(tester);
        });
      }
    });

    group('Dialoge', () {
      for (final (jahr, freibetrag, kapital, stufe) in [
        (
          2026,
          'GdB 100, oder schwerbehindert und zugleich pflegebedürftig mit häuslicher, '
              'teilstationärer oder Kurzzeitpflege',
          'Zinsen und Dividenden zählen, soweit sie ${euroGanz(100)} im Jahr übersteigen.',
          'I bis VII, je Gemeinde',
        ),
        (
          2027,
          'GdB 100 oder mindestens Pflegegrad 3',
          'Zinsen und Dividenden zählen ab 2027 erst oberhalb des Sparer-Pauschbetrags. Der neue '
              'Mütterrenten-Zuschlag zählt 2027 nicht; die App kann ihn nicht aus der Rente '
              'herausrechnen.',
          'I bis VII, je Gemeinde; ab 2027 neu festgelegt – bitte prüfen',
        ),
        (
          2028,
          'GdB 100 oder mindestens Pflegegrad 3',
          'Zinsen und Dividenden zählen erst oberhalb des Sparer-Pauschbetrags.',
          'I bis VII, je Gemeinde; ab 2027 neu festgelegt – bitte prüfen',
        ),
      ]) {
        testWidgets('Hilfstexte im Planjahr $jahr, ungekürzt', (tester) async {
          await starte(tester, haushalt(jahr: jahr));
          tester.view.physicalSize = const Size(1100, 700);
          await tester.pumpAndSettle();
          await _tippe(tester, _chip('Wohngeld'));
          for (final (titel, texte) in [
            ('Haushalt ändern', [freibetrag, kapital]),
            ('Wohnung ändern', [stufe]),
          ]) {
            await _tippe(tester, find.text(titel));
            for (final text in texte) {
              final absatz = tester.renderObject<RenderParagraph>(find.text(text));
              expect(absatz.didExceedMaxLines, isFalse, reason: text);
            }
            await _tippe(tester, find.text('Abbrechen'));
          }
          await beendeApp(tester);
        });
      }

      final faelle = <(String, String, String, ZuschussangabenZeile Function(ZuschussangabenZeile),
          String)>[
        (
          'Haushalt ändern',
          'Gezahlter Unterhalt im Jahr',
          '1.234',
          (z) => z.copyWith(unterhalt: 1234),
          '',
        ),
        (
          'Wohnung ändern',
          'Kalte Nebenkosten im Monat',
          '45',
          (z) => z.copyWith(kalteNebenkosten: 45),
          '2027',
        ),
        (
          'Szenario ändern',
          'Monatliches Gesamteinkommen',
          '1.300',
          (z) => z.copyWith(szenarioEinkommen: const Value(1300)),
          '',
        ),
      ];

      /// Die gespeicherten Angaben und ab wann das Wohngeld geprüft ist.
      Future<(ZuschussangabenZeile, String)> stand(WidgetTester tester, AppDatenbank db) async =>
          (await tester.runAsync(() async => (
                await db.select(db.zuschussangaben).getSingle(),
                await db.einstellung(Einstellung.wohngeldGeprueftAb),
              )))!;

      for (final (titel, feld, eingabe, geaendert, geprueft) in faelle) {
        testWidgets('„$titel“: Abbrechen schreibt nichts', (tester) async {
          final db = await starte(tester, haushalt());
          final vorher = await stand(tester, db);
          await _tippe(tester, _chip('Wohngeld'));
          await _tippe(tester, find.text(titel));
          await tester.enterText(_feld(feld), eingabe);
          await _tippe(tester, find.text('Abbrechen'));
          expect(find.byType(Dialograhmen), findsNothing);
          expect(await stand(tester, db), vorher);
          await beendeApp(tester);
        });

        testWidgets('1100 × 700, „$titel“: Fehler beim Speichern, dann noch einmal',
            (tester) async {
          late _Ablage ablage;
          final db = await starte(tester, haushalt(), ueberschreiben: [
            zuschuesseRepositoryProvider
                .overrideWith((ref) => ablage = _Ablage(ref.watch(datenbankProvider))),
          ]);
          tester.view.physicalSize = const Size(1100, 700);
          await tester.pumpAndSettle();
          await _tippe(tester, _chip('Wohngeld'));
          await _tippe(tester, find.text(titel));
          await tester.enterText(_feld(feld), eingabe);
          await tester.pumpAndSettle();
          ablage.fehler = StateError('gesperrt');

          // Gespeichert wird von oben aus, wie mit der Eingabetaste im ersten Feld.
          await tester.drag(find.byType(Dialograhmen), const Offset(0, 900));
          await tester.pumpAndSettle();
          final knopf = find.widgetWithText(FilledButton, 'Speichern');
          tester.widget<FilledButton>(knopf).onPressed!();
          await tester.pumpAndSettle();
          final band = find.widgetWithText(Hinweisband, nichtGespeichert(StateError('gesperrt')));
          expect(tester.widget<Hinweisband>(band).typ, StatusTyp.kritisch);
          final lage = tester.getRect(band);
          final dialog = tester.getRect(find.descendant(
            of: find.byType(Dialograhmen),
            matching: find.byType(SingleChildScrollView),
          ));
          expect(lage.top, greaterThanOrEqualTo(dialog.top));
          expect(lage.bottom, lessThanOrEqualTo(dialog.bottom));
          expect(tester.getTopLeft(knopf).dy - lage.bottom, 24);
          // Auch die Knöpfe darunter sind ganz zu sehen.
          expect(dialog.bottom - tester.getBottomLeft(knopf).dy, 24);
          expect(tester.widget<TextFormField>(_feld(feld)).controller!.text, eingabe);
          expect(tester.widget<FilledButton>(knopf).onPressed, isNotNull);
          final vorher = await stand(tester, db);
          expect(vorher.$2, '');

          // Ein Doppelklick speichert einmal, und der alte Fehler verschwindet.
          ablage
            ..fehler = null
            ..warten = Completer<void>()
            ..aufrufe = 0;
          await tester.ensureVisible(knopf);
          await tester.pumpAndSettle();
          await tester.tap(knopf);
          await tester.tap(knopf);
          await tester.pump();
          expect(band, findsNothing);
          expect(tester.widget<FilledButton>(knopf).onPressed, isNull);
          ablage.warten!.complete();
          await tester.pumpAndSettle();
          expect(ablage.aufrufe, 1);
          expect(find.byType(Dialograhmen), findsNothing);
          expect(await stand(tester, db), (geaendert(vorher.$1), geprueft));
          await beendeApp(tester);
        });
      }
    });

    group('Karte der bewilligten Leistungen', () {
      final karte = find.byType(Bewilligungskarte);

      testWidgets('steht nur im Bereich „Check“, über der Tabelle', (tester) async {
        await starte(tester, haushalt());
        final tabelle = find.widgetWithText(Datentabelle, _checkTitel);
        expect(tester.getTopLeft(tabelle).dy - tester.getBottomLeft(karte).dy, 24);
        for (final bereich in ['Wohngeld', 'Einkommen']) {
          await _tippe(tester, _chip(bereich));
          expect(karte, findsNothing, reason: bereich);
        }
        await beendeApp(tester);
      });

      testWidgets('steht auch unter der gescheiterten Prüfung und lässt eintragen',
          (tester) async {
        final db = await starte(tester, (db) async {
          await haushalt()(db);
          await (db.delete(db.parameterwerte)
                ..where((p) => p.schluessel.equals('P_WoGBewirt')))
              .go();
        });
        final fehler = find.textContaining('Die Zuschüsse konnten nicht geprüft werden: ');
        expect(fehler, findsOneWidget);
        expect(tester.getTopLeft(karte).dy - tester.getBottomLeft(fehler).dy, 24);
        await _tippe(tester, find.text('Bewilligung eintragen …'));
        expect(find.byType(BewilligungDialog), findsOneWidget);
        await _tippe(tester, find.descendant(
          of: find.byType(BewilligungDialog),
          matching: find.byType(DropdownButtonFormField<Bewilligungsart>),
        ));
        await _tippe(tester, find.text('Wohngeld / Lastenzuschuss').last);
        await tester.enterText(_feld('Beantragt am'), '05.11.2026');
        await _tippe(tester, find.text('Speichern'));
        expect(find.byType(BewilligungDialog), findsNothing);
        expect(
          (await tester.runAsync(() => db.select(db.bewilligungen).get()))!.single.art,
          'wohngeld',
        );
        expect(find.descendant(of: karte, matching: find.text('Wohngeld / Lastenzuschuss')),
            findsOneWidget);
        await beendeApp(tester);
      });

      testWidgets('sagt bei nicht lesbaren Einnahmen, dass der Vergleich fehlt; die Seite rollt',
          (tester) async {
        await starte(
          tester,
          haushalt(bewilligungen: [
            bescheid('wohngeld', DateTime.utc(2026, 12, 1), DateTime.utc(2027, 11, 30), 180),
          ]),
          ueberschreiben: [
            postenuebersichtProvider(Postenart.einnahme)
                .overrideWithValue(AsyncError(StateError('gesperrt'), StackTrace.empty)),
          ],
        );
        expect(find.textContaining('Die Zuschüsse konnten nicht geprüft werden: '), findsOneWidget);
        expect(
          find.text('Die Einnahmen ließen sich nicht lesen. Der Vergleich mit dem Jahresplan '
              'fehlt deshalb.'),
          findsOneWidget,
        );
        tester.view.physicalSize = const Size(1100, 300);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.textContaining('Maßgeblich sind dein Bescheid'));
        await beendeApp(tester);
      });

      /// Nur der Bildschirm, ohne die App darum; am Ende steht `abbauen`.
      Future<void> nurBildschirm(
        WidgetTester tester,
        Size fenster,
        Future<void> Function(AppDatenbank) vorbereiten, {
        required bool zurKarte,
      }) async {
        tester.view.physicalSize = fenster;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final db = AppDatenbank(NativeDatabase.memory(), uhr: () => testUhrzeit);
        addTearDown(db.close);
        await tester.runAsync(() => vorbereiten(db));
        await tester.pumpWidget(ProviderScope(
          overrides: [
            datenbankProvider.overrideWithValue(db),
            stichtagProvider.overrideWithValue(testStichtag),
            uhrProvider.overrideWithValue(() => testUhrzeit),
            parameterlieferungenProvider.overrideWithValue(lieferungen),
          ],
          child: MaterialApp(home: Scaffold(body: ZuschuesseScreen(zurKarte: zurKarte))),
        ));
        await tester.pumpAndSettle();
      }

      Future<void> abbauen(WidgetTester tester) async {
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      }

      for (final (fall, kaputt) in <(String, Future<void> Function(AppDatenbank))>[
        ('nicht lesbarem Planjahr', (db) => db.setzeEinstellung(Einstellung.planjahr, '20x6')),
        (
          'gescheiterter Prüfung',
          (db) => (db.delete(db.parameterwerte)
                ..where((p) => p.schluessel.equals('P_WoGBewirt')))
              .go(),
        ),
      ]) {
        testWidgets('niedriges Fenster: Auch bei $fall rollt der Bildschirm zur Karte',
            (tester) async {
          await nurBildschirm(
            tester,
            const Size(1100, 200),
            (db) async {
              await haushalt(bewilligungen: [
                bescheid('wohngeld', DateTime.utc(2026, 12, 1), DateTime.utc(2027, 11, 30), 180),
              ])(db);
              await kaputt(db);
            },
            zurKarte: true,
          );
          expect(tester.takeException(), isNull);
          expect(tester.getTopLeft(karte).dy, 0);
          await abbauen(tester);
        });
      }

      for (final zurKarte in [true, false]) {
        testWidgets('1100 × 700: ${zurKarte ? 'Aus einem Termin' : 'Sonst'} rollt der Bildschirm '
            '${zurKarte ? '' : 'nicht '}zur Karte', (tester) async {
          await nurBildschirm(
            tester,
            const Size(1100, 700),
            haushalt(),
            zurKarte: zurKarte,
          );
          final oben = tester.getTopLeft(karte).dy;
          expect(oben, zurKarte ? 0 : greaterThan(300));
          // Danach rollt nur noch, wer selbst rollt.
          if (zurKarte) {
            await _tippe(tester, _chip('Einkommen'));
            await _tippe(tester, _chip('Check'));
            expect(tester.getTopLeft(karte).dy, greaterThan(0));
          }
          await abbauen(tester);
        });
      }
    });
  });

  testWidgets('ohne Stand für das Jahr warnt die Zusatzzeile, ohne Stand der Wohngeldtabellen',
      (tester) async {
    final jahr = neuestesParameterjahr;
    await starteApp(
      tester,
      vorbereiten: (db) async {
        await db.setzeEinstellung(Einstellung.planjahr, '$jahr');
        await db.customStatement('DELETE FROM parameterwerte WHERE gueltig_ab_jahr = $jahr '
            "AND schluessel IN ('P_KiG', 'P_RBSingle')");
      },
    );
    await _oeffne(tester);

    expect(tester.widgetList<Hinweisband>(find.byType(Hinweisband)).first.zusatz,
        '2 Parameter ohne Stand $jahr – prüfen');
    await beendeApp(tester);
  });

  testWidgets('im Planjahr 2026 gibt es keinen Hinweis zum Wohngeld', (tester) async {
    await starteApp(tester);
    await _oeffne(tester);
    expect(find.byType(Hinweisband), findsOneWidget);
    await _tippe(tester, _chip('Wohngeld'));
    expect(find.byType(Hinweisband), findsOneWidget);
    await beendeApp(tester);
  });
}
