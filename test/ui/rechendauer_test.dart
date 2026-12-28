// Zehn Steuerjahre mit je zwei Erklärungen: Die offenen Erklärungen, die
// Terminliste und die Startseite stehen nach einem Aufbau, und ein Schreiben
// rechnet nicht mehr neu als nötig. Gezählt werden die Rechnungen, nicht die
// Sekunden; die Zeitgrenze fängt nur grobe Ausreißer ab. Dieselben zehn Jahre
// gibt es auch mit Vorauszahlungen und bewilligten Leistungen.
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart' show uhrProvider;
import 'package:finanzplanung/data/bewilligungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/vorauszahlungen_repository.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart' show Erklaerungsstand;
import 'package:finanzplanung/domain/steuer/steuerbelege.dart' show Belegperson;
import 'package:finanzplanung/domain/steuer/vorauszahlungen.dart';
import 'package:finanzplanung/domain/termine/termine.dart' show Terminart, Termineintrag;
import 'package:finanzplanung/domain/zuschuesse/bewilligung.dart';
import 'package:finanzplanung/ui/dashboard/dashboard_anbieter.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/steuer/erklaerungen_anbieter.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/steuer/vorauszahlungen_anbieter.dart';
import 'package:finanzplanung/ui/steuer/vorauszahlungskarte.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/zuschuesse/bewilligungen_anbieter.dart';
import 'package:finanzplanung/ui/zuschuesse/bewilligungskarte.dart';
import 'package:finanzplanung/ui/zuschuesse/zuschuesse_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'abrechnungen_daten.dart';
import 'bescheid_daten.dart';
import 'dashboard_hilfen.dart';
import 'test_app.dart';

/// Der 15.01.2036: Das Steuerjahr 2035 ist gerade zu Ende.
final _uhr = DateTime(2036, 1, 15, 9);
final _stichtag = DateTime.utc(2036, 1, 15);
const _jahre = [2026, 2027, 2028, 2029, 2030, 2031, 2032, 2033, 2034, 2035];

/// So lange darf ein Aufbau höchstens dauern – ein Vielfaches dessen, was er
/// braucht.
const _grenze = Duration(seconds: 20);

/// Jedes Jahr mit Daten und das laufende genau einmal.
final _jedesEinmal = {for (final jahr in [..._jahre, 2036]) jahr: 1};

const _personen = [Belegperson.person1, Belegperson.person2];

/// Markus und Petra mit Arbeitslohn, Renten und Belegen in zehn Jahren: 2026 bis
/// 2028 mit Bescheiden, 2029 bis 2031 abgegeben, danach offen.
Future<void> _zehnJahre(AppDatenbank db) async {
  for (final jahr in _jahre) {
    await zweiErklaerungen(db, jahr: jahr);
    for (final person in _personen) {
      for (var monat = 1; monat <= 6; monat++) {
        await db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
              datum: DateTime.utc(jahr, monat, 12),
              beschreibung: 'Reparatur $monat',
              steuerkategorie: 'Handwerkerleistungen (Arbeitskosten)',
              person: Value(person.bezeichnung),
              betrag: 40.0 * monat,
            ));
      }
      if (jahr <= 2028) {
        await bescheid(db, person, 100.0 + jahr, jahr: jahr, vom: DateTime.utc(jahr + 1, 5, 5));
      } else {
        await db.into(db.steuererklaerungen).insert(SteuererklaerungenCompanion.insert(
              steuerjahr: jahr,
              person: person.bezeichnung,
              abgabepflicht: const Value('pflicht'),
              abgegebenAm: Value(jahr <= 2031 ? DateTime.utc(jahr + 1, 3, 12) : null),
            ));
      }
    }
  }
  for (final person in _personen) {
    await db.into(db.rentenangaben).insertOnConflictUpdate(RentenangabenCompanion.insert(
          person: person.bezeichnung,
          rentenbeginn: Value(DateTime.utc(2030, 1, 1)),
          betriebsrente: const Value(250),
        ));
  }
  await db.setzeEinstellung(Einstellung.steuerjahr, '2035');
  await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
        bezeichnung: 'Gehalt',
        kategorie: 'Gehalt',
        betrag: 4000,
        intervall: 'monatlich',
      ));
}

/// In diesen Jahren geben beide eine gemeinsame Erklärung ab.
const _gemeinsameJahre = [2033, 2034];

/// Die zehn Jahre mit je acht Vorauszahlungen und dazu die Raten des laufenden
/// Jahres 2036, mit Bescheiden zu allen vier Leistungen.
///
/// Bis 2034 sind alle Raten bezahlt, für 2035 fehlen die beiden vom Dezember,
/// für 2036 noch alle.
Future<void> _zehnJahreMitLeistungen(AppDatenbank db) async {
  await _zehnJahre(db);
  await (db.delete(db.steuererklaerungen)..where((e) => e.steuerjahr.isIn(_gemeinsameJahre))).go();
  for (final jahr in _gemeinsameJahre) {
    await db.into(db.steuerhaushalte).insert(SteuerhaushalteCompanion.insert(
          steuerjahr: Value(jahr),
          form: 'zusammen',
          kinder: 0,
          status1: 'Arbeitnehmer',
          status2: 'Arbeitnehmer',
          kirchensteuer1: true,
          kirchensteuer2: true,
          herkunft: 'bewusst',
          festgehaltenAm: DateTime.utc(jahr + 1, 1, 2),
        ));
    await db.into(db.steuererklaerungen).insert(SteuererklaerungenCompanion.insert(
          steuerjahr: jahr,
          person: Belegperson.gemeinsam.bezeichnung,
          abgabepflicht: const Value('pflicht'),
        ));
  }
  await _raten(db);
  await _bewilligungen(db);
}

Future<void> _raten(AppDatenbank db) async {
  final ausgabe = await db.into(db.ausgaben).insert(AusgabenCompanion.insert(
        bezeichnung: 'Vorauszahlung Finanzamt',
        kategorie: 'Steuern',
        art: 'Fix',
        betrag: 275,
        intervall: 'vierteljährlich',
        beginn: Value(DateTime.utc(2026, 3, 10)),
      ));
  final raten = <NeueRate>[];
  void rate(int jahr, Belegperson person, DateTime tag, Steuerbetraege betraege, {int? ausgabe}) {
    final bezahlt = jahr < 2035 || jahr == 2035 && tag.month != 12;
    raten.add((
      angaben: Ratenangaben(
        steuerjahr: jahr,
        person: person,
        faelligAm: tag,
        betraege: betraege,
        ausgabeId: ausgabe,
      ),
      bezahltAm: bezahlt ? tag : null,
    ));
  }

  const grosse = (einkommensteuer: 250.0, soli: 5.0, kirchensteuer: 20.0);
  const kleine = (einkommensteuer: 100.0, soli: 0.0, kirchensteuer: 8.0);
  for (final jahr in [..._jahre, 2036]) {
    for (final tag in regeltermine(jahr)) {
      if (_gemeinsameJahre.contains(jahr)) {
        rate(jahr, Belegperson.gemeinsam, tag, grosse, ausgabe: ausgabe);
        // Der zweite Teil folgt einen Monat später, der letzte erst im nächsten Jahr.
        rate(jahr, Belegperson.gemeinsam, DateTime.utc(jahr, tag.month + 1, 10), kleine);
      } else {
        rate(jahr, Belegperson.person1, tag, grosse, ausgabe: ausgabe);
        rate(jahr, Belegperson.person2, tag, kleine);
      }
    }
  }
  await VorauszahlungenRepository(db).anlegen(raten);
}

Future<void> _bewilligungen(AppDatenbank db) async {
  Future<int> einnahme(String name, double betrag, DateTime beginn, DateTime ende) =>
      db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
            bezeichnung: name,
            kategorie: 'Kindergeld & Zuschüsse',
            betrag: betrag,
            intervall: 'monatlich',
            beginn: Value(beginn),
            ende: Value(ende),
          ));
  final repository = BewilligungenRepository(db);
  Future<void> bescheid(
    Bewilligungsart art,
    DateTime von,
    DateTime bis,
    double betrag, {
    int? einnahme,
  }) =>
      repository.speichern(
        art: art,
        von: von,
        bis: bis,
        betragMonat: betrag,
        bescheidVom: von.isAfter(_stichtag) ? DateTime.utc(2036, 1, 10) : von,
        einnahmeId: einnahme,
        stichtag: _stichtag,
      );

  // Wohngeld lückenlos seit 2026; der letzte Bescheid ist der Folgebescheid zum
  // laufenden.
  final wohngeld =
      await einnahme('Wohngeld', 180, DateTime.utc(2026, 7, 1), DateTime.utc(2037, 6, 30));
  for (var jahr = 2026; jahr <= 2036; jahr++) {
    await bescheid(
      Bewilligungsart.wohngeld,
      DateTime.utc(jahr, 7, 1),
      DateTime.utc(jahr + 1, 6, 30),
      180,
      einnahme: wohngeld,
    );
  }
  // Kinderzuschlag je halbes Jahr, ohne Einnahme; der laufende endet bald.
  for (var beginn = DateTime.utc(2026, 3, 1);
      beginn.isBefore(_stichtag);
      beginn = DateTime.utc(beginn.year, beginn.month + 6, 1)) {
    await bescheid(
      Bewilligungsart.kinderzuschlag,
      beginn,
      DateTime.utc(beginn.year, beginn.month + 6, 0),
      120,
    );
  }
  // Zwei ältere, einer davon mit eigener Einnahme.
  final buergergeld = await einnahme(
      'Grundsicherungsgeld', 300, DateTime.utc(2028, 1, 1), DateTime.utc(2028, 12, 31));
  for (final (jahr, id) in [(2028, buergergeld), (2030, null)]) {
    await bescheid(
      Bewilligungsart.grundsicherungsgeld,
      DateTime.utc(jahr, 1, 1),
      DateTime.utc(jahr, 12, 31),
      300,
      einnahme: id,
    );
  }
  // Eine abgelaufen, eine künftig, beide ohne Einnahme, und ein Antrag ohne Bescheid.
  for (final jahr in [2034, 2036]) {
    await bescheid(
      Bewilligungsart.grundsicherungAlter,
      DateTime.utc(jahr, 2, 1),
      DateTime.utc(jahr + 1, 1, 31),
      250,
    );
  }
  await repository.speichern(
    art: Bewilligungsart.grundsicherungsgeld,
    beantragtAm: DateTime.utc(2036, 1, 5),
    stichtag: _stichtag,
  );
}

/// Zählt je Jahr, wie oft die Steuerschätzung und wie oft die Erklärungen des
/// Jahres mit einem neuen Ergebnis fertig wurden, und dasselbe für die
/// Übersichten, die alle Jahre zusammenfassen.
final class _Zaehler extends ProviderObserver {
  final schaetzungen = <int, int>{};
  final erklaerungen = <int, int>{};
  final uebersichten = <String, int>{};

  static final _uebersichten = {
    rohtermineProvider: 'Termine',
    terminlisteProvider: 'Terminliste',
    dashboardProvider: 'Startseite',
    zuschussuebersichtProvider: 'Zuschüsse',
  };

  /// Alles Gezählte, zum Vergleichen und für die Ausgabe bei einem Fehler.
  String get stand => 'Schätzungen $schaetzungen, Erklärungen $erklaerungen, '
      'Übersichten $uebersichten';

  void leeren() {
    schaetzungen.clear();
    erklaerungen.clear();
    uebersichten.clear();
  }

  void _zaehle(ProviderObserverContext context, Object? wert) {
    if (wert is! AsyncValue || wert.isLoading || !wert.hasValue) return;
    final provider = context.provider;
    if (_uebersichten[provider] case final name?) {
      uebersichten[name] = (uebersichten[name] ?? 0) + 1;
      return;
    }
    final zaehler = provider.from == steueruebersichtFuerProvider
        ? schaetzungen
        : provider.from == erklaerungsjahrProvider
            ? erklaerungen
            : null;
    if (zaehler == null) return;
    final jahr = provider.argument! as int;
    zaehler[jahr] = (zaehler[jahr] ?? 0) + 1;
  }

  @override
  void didAddProvider(ProviderObserverContext context, Object? value) => _zaehle(context, value);

  @override
  void didUpdateProvider(
    ProviderObserverContext context,
    Object? previousValue,
    Object? newValue,
  ) =>
      _zaehle(context, newValue);
}

void main() {
  late AppDatenbank db;
  late ProviderContainer container;
  late _Zaehler zaehler;
  late List<ProviderListenable<AsyncValue<Object?>>> beobachtet;

  Future<void> starte({bool mitLeistungen = false}) async {
    db = AppDatenbank(NativeDatabase.memory(), uhr: () => _uhr);
    await db.setzeEinstellung(Einstellung.planjahr, '2036');
    await (mitLeistungen ? _zehnJahreMitLeistungen(db) : _zehnJahre(db));
    zaehler = _Zaehler();
    container = ProviderContainer(
      observers: [zaehler],
      overrides: [
        datenbankProvider.overrideWithValue(db),
        uhrProvider.overrideWithValue(() => _uhr),
        stichtagProvider.overrideWithValue(_stichtag),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    beobachtet = [
      offeneErklaerungenProvider,
      terminlisteProvider,
      dashboardProvider,
      if (mitLeistungen) ...[
        for (final jahr in [..._jahre, 2036]) ratenkarteProvider(jahr),
        bewilligungsuebersichtProvider,
        zuschussuebersichtProvider,
      ],
    ];
    for (final anbieter in beobachtet) {
      container.listen(anbieter, (_, _) {});
    }
  }

  /// Ob alles steht: jedes Jahr gerechnet, alles Beobachtete da.
  bool fertig() {
    final offen = container.read(offeneErklaerungenProvider);
    return (offen.value?.vollstaendig ?? false) &&
        beobachtet.map(container.read).every((w) => !w.isLoading && w.hasValue);
  }

  /// Wartet, bis alles steht und sich danach nichts mehr rührt.
  Future<Duration> warte() async {
    final uhr = Stopwatch()..start();
    var gebraucht = Duration.zero;
    var ruhig = 0;
    while (ruhig < 10) {
      expect(uhr.elapsed, lessThan(_grenze));
      final vorher = zaehler.stand;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if (fertig() && vorher == zaehler.stand) {
        ruhig++;
      } else {
        ruhig = 0;
        gebraucht = uhr.elapsed;
      }
    }
    return gebraucht;
  }

  Map<int, double> ergebnisse() => {
        for (final j in _jahre)
          j: container.read(steueruebersichtFuerProvider(j)).requireValue.schaetzung.erstattung,
      };

  test('der erste Aufbau liefert alle Jahre, Termine und Startseite', () async {
    await starte();
    final dauer = await warte();
    printOnFailure('$dauer, Schätzungen ${zaehler.schaetzungen}, '
        'Erklärungen ${zaehler.erklaerungen}');

    final offen = container.read(offeneErklaerungenProvider).requireValue;
    expect(offen.fehler, isEmpty);
    expect(
      [for (final l in offen.offen) l.schluessel.steuerjahr],
      [2032, 2032, 2033, 2033, 2034, 2034, 2035, 2035, 2036, 2036],
      reason: 'bis zum laufenden Jahr',
    );
    final termine = container.read(terminlisteProvider).requireValue;
    expect(
      [
        for (final t in termine.termine)
          if (t.eintrag.art == Terminart.steuererklaerung) t.eintrag.kennung,
      ],
      ['2035/1', '2035/2'],
    );
    final startseite = container.read(dashboardProvider).requireValue;
    expect(
      [for (final f in startseite.abgelaufeneFristen) f.steuerjahr],
      [2032, 2032, 2033, 2033, 2034, 2034],
    );
    expect(startseite.steuer!.steuerjahr, 2035);
    expect(zaehler.schaetzungen, _jedesEinmal);
    expect(zaehler.erklaerungen, _jedesEinmal);
  });

  test('ein Bescheid für ein Jahr rechnet keine Steuerschätzung neu', () async {
    await starte();
    await warte();
    final vorher = ergebnisse();
    zaehler.leeren();
    await bescheid(db, Belegperson.person1, 321.09, jahr: 2032, vom: DateTime.utc(2033, 5, 5));
    final dauer = await warte();
    printOnFailure('$dauer, Schätzungen ${zaehler.schaetzungen}, '
        'Erklärungen ${zaehler.erklaerungen}');

    final j2032 = container.read(erklaerungsjahrProvider(2032)).requireValue;
    expect(j2032.lagen.first.stand, Erklaerungsstand.bescheid);
    expect(container.read(offeneErklaerungenProvider).requireValue.offen, hasLength(9));
    expect(zaehler.schaetzungen, isEmpty);
    // Alle Jahre lesen dieselbe Tabelle; öfter als einmal wird keines neu.
    expect(zaehler.erklaerungen, _jedesEinmal);
    expect(ergebnisse(), vorher);
  });

  test('neuer Lohn für ein Jahr rechnet jedes Jahr nur einmal neu', () async {
    await starte();
    await warte();
    final vorher = ergebnisse();
    zaehler.leeren();
    await db.into(db.steuerangaben).insertOnConflictUpdate(SteuerangabenCompanion.insert(
          steuerjahr: 2033,
          person: Belegperson.person1.bezeichnung,
          bruttolohn: const Value(40000),
          lohnsteuer: const Value(6500),
        ));
    final dauer = await warte();
    printOnFailure('$dauer, Schätzungen ${zaehler.schaetzungen}, '
        'Erklärungen ${zaehler.erklaerungen}');

    // Alle Jahre rechnen aus denselben Tabellen, deshalb rechnen auch die
    // übrigen – aber nur einmal und mit demselben Ergebnis.
    expect(zaehler.schaetzungen, _jedesEinmal);
    expect(zaehler.erklaerungen, _jedesEinmal);
    expect(ergebnisse(), {...vorher, 2033: closeTo(vorher[2033]! + 500, 0.005)});
  });

  test('mit Abrechnungen aus zwei Wohnungen rechnet ein neuer Zugang jedes Jahr höchstens '
      'einmal neu', () async {
    await starte();
    await ladeVierAbrechnungen(db);
    await warte();
    zaehler.leeren();
    await (db.update(db.nebenkosteneckdaten)..where((e) => e.id.equals(3)))
        .write(NebenkosteneckdatenCompanion(erhaltenAm: Value(DateTime.utc(2027, 11, 22))));
    await warte();
    expect(zaehler.schaetzungen, isNotEmpty);
    for (final gerechnet in [zaehler.schaetzungen, zaehler.erklaerungen]) {
      expect(gerechnet.values, everyElement(1), reason: '$gerechnet');
    }
  });

  test('eine Einstellung ohne Bezug zur Steuer rechnet jedes Jahr höchstens einmal neu', () async {
    await starte();
    await warte();
    final vorher = ergebnisse();
    zaehler.leeren();
    await db.setzeEinstellung(Einstellung.warnfristTage, '45');
    await warte();
    for (final gerechnet in [zaehler.schaetzungen, zaehler.erklaerungen]) {
      expect(gerechnet.values, everyElement(1), reason: '$gerechnet');
    }
    expect(ergebnisse(), vorher);
  });

  group('mit Vorauszahlungen und bewilligten Leistungen', () {
    test('der erste Aufbau rechnet jedes Jahr einmal', () async {
      await starte(mitLeistungen: true);
      final dauer = await warte();
      printOnFailure('$dauer, Schätzungen ${zaehler.schaetzungen}, '
          'Erklärungen ${zaehler.erklaerungen}');

      final offen = container.read(offeneErklaerungenProvider).requireValue;
      expect(offen.fehler, isEmpty);
      expect(
        [for (final l in offen.offen) l.kennung],
        ['2032/1', '2032/2', '2033', '2034', '2035/1', '2035/2', '2036/1', '2036/2'],
      );
      for (final jahr in _jahre) {
        final karte = container.read(ratenkarteProvider(jahr)).requireValue;
        expect(karte.zeilen, hasLength(8), reason: '$jahr');
        expect(karte.zeilen.where((z) => z.unpassend), isEmpty, reason: '$jahr');
        expect(karte.anzahlBezahlt, jahr == 2035 ? 6 : 8, reason: '$jahr');
        final s = container.read(steueruebersichtFuerProvider(jahr)).requireValue.schaetzung;
        expect(s.vorauszahlungen, jahr == 2035 ? 3 * 383.0 : 4 * 383.0, reason: '$jahr');
      }

      List<(String, DateTime)> termine(Terminart art) => [
            for (final t in container.read(terminlisteProvider).requireValue.termine)
              if (t.eintrag.art == art) (t.eintrag.bezeichnung, t.datum),
          ];
      expect(
        [for (final (_, tag) in termine(Terminart.steuervorauszahlung)) tag],
        [for (final tag in regeltermine(2036)) ...[tag, tag]],
      );
      // Die Ausgabe zu den Raten und das Ende des Wohngelds stehen nicht doppelt da.
      expect(termine(Terminart.ausgabeFaellig), isEmpty);
      expect(termine(Terminart.einnahmeEndet), isEmpty);
      expect([for (final (_, tag) in termine(Terminart.weiterantrag)) tag], [
        DateTime.utc(2036, 2, 1),
        DateTime.utc(2036, 12, 1),
        DateTime.utc(2037, 5, 1),
      ]);
      expect(
        [
          for (final z in container.read(bewilligungsuebersichtProvider).requireValue.zeilen)
            if (!z.frueher) z.lage,
        ],
        unorderedEquals([
          Bewilligungslage.laeuft,
          Bewilligungslage.laeuft,
          Bewilligungslage.kuenftig,
          Bewilligungslage.kuenftig,
          Bewilligungslage.beantragt,
        ]),
      );
      expect(zaehler.schaetzungen, _jedesEinmal);
      expect(zaehler.erklaerungen, _jedesEinmal);
    });

    /// Die gespeicherte Rate für [jahr] mit dem Bescheidtag [tag].
    Future<SteuervorauszahlungZeile> rate(int jahr, Belegperson person, DateTime tag) async {
      final zeilen = await db.select(db.steuervorauszahlungen).get();
      return zeilen.singleWhere(
        (r) => r.steuerjahr == jahr && r.person == person.bezeichnung && r.faelligAm == tag,
      );
    }

    /// Jede Übersicht ist nach einer Änderung genau einmal neu gerechnet.
    const jedeUebersichtEinmal = {
      'Termine': 1,
      'Terminliste': 1,
      'Startseite': 1,
      'Zuschüsse': 1,
    };

    // Zu jeder Änderung die Jahre, die die Rate berührt: das Steuerjahr, für das
    // sie zählt, und das Jahr der Zahlung mit der Kirchensteuer als Sonderausgabe.
    // „erstattung“ nennt, um wie viel sich das Ergebnis dieser Jahre ändert.
    final aenderungen =
        <String, ({Set<int> jahre, Map<int, double> erstattung, Future<void> Function() tu})>{
      'eine Rate bezahlt setzen': (
        jahre: {2035, 2036},
        // 2036 rechnet mit 20 € Sonderausgaben mehr, ohne Wirkung auf das Ergebnis.
        erstattung: {2035: 275, 2036: 0},
        tu: () async => VorauszahlungenRepository(db).bezahltSetzen(
              (await rate(2035, Belegperson.person1, DateTime.utc(2035, 12, 10))).id,
              DateTime.utc(2036, 1, 12),
            ),
      ),
      'den Betrag einer Rate ändern': (
        jahre: {2032},
        erstattung: {2032: 50},
        tu: () async {
          final bisher = await rate(2032, Belegperson.person1, DateTime.utc(2032, 6, 10));
          await VorauszahlungenRepository(db).aendern(
            bisher.id,
            Ratenangaben(
              steuerjahr: 2032,
              person: Belegperson.person1,
              faelligAm: bisher.faelligAm,
              betraege: (einkommensteuer: 300, soli: 5, kirchensteuer: 20),
              ausgabeId: bisher.ausgabeId,
            ),
          );
        },
      ),
      'eine Rate löschen': (
        jahre: {2034, 2035},
        // 2035 fehlen 8 € Sonderausgaben.
        erstattung: {2034: -108, 2035: -1},
        tu: () async => VorauszahlungenRepository(db).loeschen(
              (await rate(2034, Belegperson.gemeinsam, DateTime.utc(2035, 1, 10))).id,
            ),
      ),
    };

    Map<int, double> mitLaufendem() => {
          ...ergebnisse(),
          2036: container
              .read(steueruebersichtFuerProvider(2036))
              .requireValue
              .schaetzung
              .erstattung,
        };

    for (final MapEntry(key: name, value: aenderung) in aenderungen.entries) {
      test('$name rechnet kein Jahr öfter als einmal neu', () async {
        await starte(mitLeistungen: true);
        await warte();
        final vorher = mitLaufendem();
        zaehler.leeren();
        await aenderung.tu();
        final dauer = await warte();
        printOnFailure('$dauer, ${zaehler.stand}');

        // Alle Jahre lesen die Raten aus derselben Quelle, deshalb rechnen auch
        // die übrigen – aber nur einmal und mit demselben Ergebnis.
        for (final gerechnet in [zaehler.schaetzungen, zaehler.erklaerungen]) {
          expect(gerechnet.keys, containsAll(aenderung.jahre));
          expect(gerechnet.values, everyElement(1), reason: '$gerechnet');
        }
        expect(zaehler.uebersichten, jedeUebersichtEinmal);
        expect(mitLaufendem(), {
          ...vorher,
          for (final MapEntry(key: jahr, value: um) in aenderung.erstattung.entries)
            jahr: closeTo(vorher[jahr]! + um, 0.005),
        });
      });
    }

    test('eine im Folgejahr bezahlte Rate zählt dort mit ihrer Kirchensteuer', () async {
      await starte(mitLeistungen: true);
      await warte();
      double gezahlt() => container
          .read(steueruebersichtFuerProvider(2036))
          .requireValue
          .schaetzung
          .raten
          .sonderausgabe1
          .gezahlt;
      expect(gezahlt(), 0);
      await aenderungen['eine Rate bezahlt setzen']!.tu();
      await warte();
      expect(gezahlt(), 20);
    });

    test('eine Änderung an einer Bewilligung rechnet keine Steuerschätzung neu', () async {
      await starte(mitLeistungen: true);
      await warte();
      List<Object> schaetzungen() => [
            for (final jahr in [..._jahre, 2036])
              container.read(steueruebersichtFuerProvider(jahr)).requireValue,
          ];
      final vorher = schaetzungen();
      zaehler.leeren();

      final repository = BewilligungenRepository(db);
      List<Bewilligung> alle() => container.read(bewilligungenProvider).requireValue;
      // Alles, was sich ändern soll, kommt auch an – sonst wäre nichts gezeigt.
      final laufend = alle().singleWhere((b) =>
          b.art == Bewilligungsart.wohngeld && b.lageAm(_stichtag) == Bewilligungslage.laeuft);
      await repository.speichern(
        id: laufend.id,
        art: Bewilligungsart.wohngeld,
        von: laufend.von,
        bis: laufend.bis,
        betragMonat: 210,
        einnahmeId: laufend.einnahmeId,
        stichtag: _stichtag,
      );
      await warte();
      expect(zaehler.uebersichten, jedeUebersichtEinmal);
      zaehler.uebersichten.clear();
      expect(alle().singleWhere((b) => b.id == laufend.id).betragMonat, 210);

      final neu = await repository.speichern(
        art: Bewilligungsart.kinderzuschlag,
        von: DateTime.utc(2036, 3, 1),
        bis: DateTime.utc(2036, 8, 31),
        betragMonat: 130,
        stichtag: _stichtag,
      );
      await warte();
      expect(zaehler.uebersichten, jedeUebersichtEinmal);
      zaehler.uebersichten.clear();
      expect(alle().map((b) => b.id), contains(neu));

      await repository.loeschen(neu);
      await warte();
      expect(zaehler.uebersichten, jedeUebersichtEinmal);
      expect(alle().map((b) => b.id), isNot(contains(neu)));

      expect(zaehler.schaetzungen, isEmpty);
      expect(zaehler.erklaerungen, isEmpty);
      final nachher = schaetzungen();
      for (final (i, uebersicht) in vorher.indexed) {
        expect(nachher[i], same(uebersicht));
      }
    });

    test('ein Haken am Weiterantrag rechnet keine Steuerschätzung neu', () async {
      await starte(mitLeistungen: true);
      await warte();
      final vorher = ergebnisse();
      Iterable<Termineintrag> antraege() => container
          .read(terminlisteProvider)
          .requireValue
          .termine
          .map((t) => t.eintrag)
          .where((e) => e.art == Terminart.weiterantrag);
      final antrag = antraege().first;
      final anzahl = antraege().length;
      zaehler.leeren();
      await container.read(erledigteTermineRepositoryProvider).abhaken(
            schluessel: antrag.schluessel!,
            erledigtAm: _stichtag,
            bezeichnung: antrag.bezeichnung,
            bereich: antrag.bereich,
          );
      await warte();
      printOnFailure(zaehler.stand);

      expect(antraege(), hasLength(anzahl - 1));
      expect(zaehler.schaetzungen, isEmpty);
      // Die Erklärungen lesen dieselbe Tabelle der erledigten Termine.
      expect(zaehler.erklaerungen, _jedesEinmal);
      // Am Haken hängt auch, welcher Folgebescheid zu welchem Antrag gehört; die
      // Zuschüsse rechnen ohne ihn.
      expect(zaehler.uebersichten, {'Termine': 1, 'Terminliste': 1, 'Startseite': 1});
      expect(ergebnisse(), vorher);
    });

    testWidgets('Startseite, Terminliste, Steuer und Zuschüsse stehen nach einem Aufbau',
        (tester) async {
      final uhr = Stopwatch()..start();
      await starteApp(tester, uhr: () => _uhr, vorbereiten: _zehnJahreMitLeistungen);
      final zeiten = {'Start': uhr.elapsed};
      final container = ProviderScope.containerOf(tester.element(find.byType(AppShell)));
      expect(container.read(offeneErklaerungenProvider).requireValue.vollstaendig, isTrue);
      await klappeHinweiseAuf(tester);
      expect(find.text('Steuererklärung 2033: Frist abgelaufen'), findsOneWidget);
      expect(find.text('Steuer 2035: Ergebnis der Schätzung'), findsOneWidget);

      for (final (modul, zeigt) in <(String, void Function())>[
        (
          'Termine & Fristen',
          () => expect(
                find.descendant(
                  of: find.byType(Datentabelle),
                  matching: find.textContaining('Steuervorauszahlung 2036 – '),
                ),
                findsWidgets,
              ),
        ),
        (
          'Steuer',
          () => expect(
                find.descendant(
                  of: find.byType(Vorauszahlungskarte),
                  matching: find.textContaining('6 von 8 bezahlt'),
                ),
                findsOneWidget,
              ),
        ),
        (
          'Zuschüsse',
          () => expect(
                find.descendant(
                  of: find.byType(Bewilligungskarte),
                  matching: find.textContaining('Läuft bis 30.06.2036'),
                ),
                findsOneWidget,
              ),
        ),
      ]) {
        final eintrag =
            find.descendant(of: find.byType(Seitenleiste), matching: find.text(modul));
        uhr.reset();
        await tester.tap(eintrag);
        // Auch hier ein einziges Bild, ohne Ladeanzeige.
        await tester.pump();
        zeiten[modul] = uhr.elapsed;
        expect(find.byType(CircularProgressIndicator), findsNothing, reason: modul);
        zeigt();
        await tester.pumpAndSettle();
      }
      printOnFailure('$zeiten');
      expect(zeiten.values, everyElement(lessThan(_grenze)));
      await beendeApp(tester);
    });
  });

  testWidgets('Startseite und Terminliste zeigen zehn Jahre nach einem Aufbau', (tester) async {
    final uhr = Stopwatch()..start();
    await starteApp(tester, uhr: () => _uhr, vorbereiten: _zehnJahre);
    final start = uhr.elapsed;
    final container = ProviderScope.containerOf(tester.element(find.byType(AppShell)));
    expect(container.read(offeneErklaerungenProvider).requireValue.vollstaendig, isTrue);
    await klappeHinweiseAuf(tester);
    for (final jahr in [2032, 2033, 2034]) {
      for (final name in ['Markus', 'Petra']) {
        expect(find.text('Steuererklärung $jahr von $name: Frist abgelaufen'), findsOneWidget);
      }
    }
    expect(find.text('Steuer 2035: Ergebnis der Schätzung'), findsOneWidget);

    final eintrag =
        find.descendant(of: find.byType(Seitenleiste), matching: find.text('Termine & Fristen'));
    uhr.reset();
    await tester.tap(eintrag);
    // Ein einziges Bild: Die Liste steht sofort da, ohne Ladeanzeige.
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(
      find.descendant(
        of: find.byType(Datentabelle),
        matching: find.textContaining('Steuererklärung 2035 – '),
      ),
      findsNWidgets(2),
    );
    final liste = uhr.elapsed;
    printOnFailure('Start $start, Terminliste $liste');
    expect(start, lessThan(_grenze));
    expect(liste, lessThan(_grenze));
    await tester.pumpAndSettle();
    await beendeApp(tester);
  });
}
