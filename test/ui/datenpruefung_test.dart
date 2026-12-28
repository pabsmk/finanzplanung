import 'dart:async';

import 'package:drift/drift.dart' show BooleanExpressionOperators, OrderingTerm, Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/datenbankstart.dart';
import 'package:finanzplanung/app/datendateien.dart';
import 'package:finanzplanung/app/sicherung.dart';
import 'package:finanzplanung/app/sicherungslauf.dart';
import 'package:finanzplanung/app/updatepruefung.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/belegverweise.dart';
import 'package:finanzplanung/data/buchungen_repository.dart'
    show buchungstypAusgabe, buchungstypEinnahme, buchungstypErstattung;
import 'package:finanzplanung/data/datenpruefung_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/db/umstellungsbericht.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart' show AbrechnungFehlt;
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/data/wohnungen_repository.dart' show WohnungFehlt;
import 'package:finanzplanung/domain/aktualisierung/aktualisierung.dart';
import 'package:finanzplanung/domain/datenpruefung/datenpruefung.dart';
import 'package:finanzplanung/domain/konten/konten.dart'
    show kontoartGirokonto, kontoartKreditkarte, kontoartTagesgeld;
import 'package:finanzplanung/ui/einstellungen/datenpruefung_anbieter.dart';
import 'package:finanzplanung/ui/einstellungen/datenpruefung_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart'
    show Kontostandinfo, kontostaendeLadenProvider, kontostaendeProvider;
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/shell/startpruefung.dart';
import 'package:finanzplanung/ui/shell/umstellung_dialog.dart';
import 'package:finanzplanung/ui/widgets/detailzeile.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_anbieter.dart'
    show nebenkostenuebersichtProvider;
import 'package:finanzplanung/ui/zahlungen/zahlungen_anbieter.dart' show festgehaltenProvider;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../data/erste_wohnung.dart';
import '../domain/aktualisierung_test.dart' show githubAntwort;
import 'mappe_daten.dart';
import 'test_app.dart';

const _einleitung = 'Die App sucht nach Einträgen, die ins Leere zeigen oder nicht '
    'zusammenpassen: Zahlungen ohne Vertrag oder Kredit, Einträge mit einer Kategorie, die es '
    'nicht mehr gibt, Zähler und Abrechnungen ohne Wohnung und Zeilen ohne ihren Haupteintrag.';

const _einleitungNachUpdate = 'Nach dem Update hat die App deine Daten geprüft und dabei etwas '
    'gefunden, das ins Leere zeigt oder nicht zusammenpasst.';

DateTime _tag(int monat, int tag) => DateTime.utc(2026, monat, tag);

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Öffnet „Daten prüfen“ so, wie es die Einstellungen und der Start nach einem
/// Update tun: über [zeigeDatenpruefung]. Liefert, ob der Dialog wieder zu ist.
Future<bool Function()> _oeffne(
  WidgetTester tester, {
  List<Befund>? befunde,
  bool nachUpdate = false,
  bool warten = true,
}) async {
  var zu = false;
  unawaited(zeigeDatenpruefung(
    tester.element(find.byType(AppShell)),
    befunde: befunde,
    nachUpdate: nachUpdate,
  ).then((_) => zu = true));
  if (warten) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
  return () => zu;
}

Finder _knopf(String text) => find.widgetWithText(TextButton, text);

/// Wählt [wert] im einzigen Auswahlfeld des offenen Unterdialogs.
Future<void> _waehle(WidgetTester tester, String wert) async {
  await _tippe(tester, find.byWidgetPredicate((w) => w is DropdownButtonFormField));
  await _tippe(tester, find.text(wert).last);
}

Future<int> _zahlung(
  AppDatenbank db,
  String zahlungsart,
  String zuordnung,
  DateTime datum,
  double betrag,
) =>
    db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
          datum: datum,
          zahlungsart: zahlungsart,
          zuordnung: zuordnung,
          betrag: betrag,
          gezahltVon: const Value(gezahltVonPerson1),
        ));

Future<void> _vertrag(AppDatenbank db, String name, {String kategorie = 'Energie'}) =>
    db.into(db.vertraege).insert(VertraegeCompanion.insert(
          name: name,
          kategorie: kategorie,
          betrag: 49,
          intervall: 'monatlich',
        ));

Future<void> _buchung(AppDatenbank db, String beschreibung, String kategorie) =>
    db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: _tag(11, 5),
          beschreibung: beschreibung,
          kategorie: kategorie,
          typ: 'Ausgabe',
          betrag: 80,
        ));

/// Eine offene Zeile der Importliste, von Hand dem Vertrag „Strom alt“
/// zugeordnet, den es nicht gibt.
Future<void> _handwahl(AppDatenbank db) =>
    db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
          buchungstag: _tag(12, 1),
          verwendungszweck: 'Abschlag alt',
          betrag: -95,
          kategorieManuell: const Value('Energie'),
          zielManuell: const Value('Zahlungen'),
          zahlungsart: const Value(zahlungsartVertrag),
          zuordnung: const Value('Strom alt'),
        ));

/// Eine Buchung vom Typ „Einnahme“ unter „Lebensmittel“, einer Kategorie nur
/// der Ausgaben.
Future<int> _einnahme(AppDatenbank db, double betrag, int tag) =>
    db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: _tag(11, tag),
          beschreibung: 'Rückzahlung',
          kategorie: 'Lebensmittel',
          typ: buchungstypEinnahme,
          betrag: betrag,
        ));

/// Ein Stichwort, das sich Zahlungsart und Vertrag oder Kredit gemerkt hat.
Future<int> _stichwortMitZiel(
  AppDatenbank db,
  String stichwort,
  String zahlungsart,
  String zuordnung,
) =>
    db.into(db.stichworte).insert(StichworteCompanion.insert(
          position: 100,
          stichwort: stichwort,
          kategorie: 'Energie',
          ziel: const Value('Zahlungen'),
          zahlungsart: Value(zahlungsart),
          zuordnung: Value(zuordnung),
        ));

/// Der Befund zu einer [_einnahme] mit der id 1 über 12,50 €.
Befund _einnahmeUnterAusgaben() => Befund(
      art: Befundart.einnahmeUnterAusgaben,
      bezug: 'Lebensmittel',
      zeilen: [
        Befundzeile(
          tabelle: Prueftabelle.buchungen,
          kennung: '1',
          bezeichnung: 'Rückzahlung',
          datum: _tag(11, 3),
          betrag: 12.5,
        ),
      ],
      abhilfen: const {Abhilfe.alsErstattung},
    );

const _eigenesKontoTitel = 'Buchungen mit eigenem Konto als Gegenkonto';
const _eigenesKontoErklaerung = 'Diese Buchungen nennen ein eigenes Konto als Gegenkonto – '
    'als Einnahme, als Erstattung oder als Ausgabe an ein Konto, das kein Sparkonto ist. Geld '
    'zwischen deinen Konten ist eine Umbuchung.';

/// Der Satz in „Als Erstattung führen?“ zu Geld von einem eigenen Konto.
const _eigenesKontoSatz = 'Kommt das Geld von einem eigenen Konto, ist es eine Umbuchung – '
    'lies dessen Auszug ein, die App bietet das Umstellen dann an.';

const _erstattungTitel = 'Einnahmen unter Ausgaben-Kategorien';
const _erstattungErklaerung = 'Diese Buchungen sind als Einnahme unter einer Kategorie '
    'gebucht, die nur in der Liste der Ausgaben steht – oft Erstattungen aus dem Kontoimport. '
    'Als Erstattung geführt, mindern sie die Ausgaben der Kategorie, statt als Einnahme zu '
    'zählen; die Einnahmen im Haushaltsbuch und im Jahresplan sinken entsprechend.';

class _Panne implements Exception {
  const _Panne(this.text);

  final String text;

  @override
  String toString() => text;
}

/// Das Verwerfen einer Handwahl scheitert, solange [abhilfeScheitert] gilt;
/// die Prüfung auf Wunsch mit [nichtLesbar] oder einer anderen [panne].
class _ScheiterndePruefung extends DatenpruefungRepository {
  _ScheiterndePruefung(super.db);

  bool abhilfeScheitert = true;
  String? nichtLesbar;
  Object? panne;

  @override
  Future<List<Befund>> pruefe() async {
    if (nichtLesbar case final meldung?) throw DatenNichtLesbar(meldung);
    if (panne case final panne?) throw panne;
    return super.pruefe();
  }

  @override
  Future<int> handwahlVerwerfen(Iterable<int> importIds) async {
    if (abhilfeScheitert) throw const _Panne('Datenbank gesperrt');
    return super.handwahlVerwerfen(importIds);
  }
}

/// Die Prüfung bleibt stehen, bis der Test sie weiterlaufen lässt.
class _WartendePruefung extends DatenpruefungRepository {
  _WartendePruefung(super.db, this._weiter);

  final Completer<void> _weiter;

  @override
  Future<List<Befund>> pruefe() async {
    await _weiter.future;
    return super.pruefe();
  }
}

/// Das Merken der Prüfung bleibt stehen, bis der Test es weiterlaufen lässt.
class _WartendesMerken extends DatenpruefungRepository {
  _WartendesMerken(super.db, this._weiter);

  final Completer<void> _weiter;

  @override
  Future<void> merkeGeprueft() async {
    await _weiter.future;
    await super.merkeGeprueft();
  }
}

/// Wohnung und Abrechnung sind verschwunden, seit sie zur Wahl standen.
class _ZielVerschwunden extends DatenpruefungRepository {
  _ZielVerschwunden(super.db);

  @override
  Future<int> wohnungZuordnen(String tabelle, Iterable<int> ids, {required int wohnung}) async =>
      throw const WohnungFehlt();

  @override
  Future<int> positionenZuordnen(Iterable<int> ids, {required int abrechnung}) async =>
      throw const AbrechnungFehlt();
}

/// Zwischen Karte und Knopfdruck hat jemand alles selbst behoben.
class _SchonBehoben extends DatenpruefungRepository {
  _SchonBehoben(super.db);

  @override
  Future<bool> ersteWohnungAnlegen() async => false;

  @override
  Future<int> hauptsaechlicheWohnungFestlegen(int id) async => 0;

  @override
  Future<int> wohnungZuordnen(String tabelle, Iterable<int> ids, {required int wohnung}) async => 0;

  @override
  Future<int> positionenZuordnen(Iterable<int> ids, {required int abrechnung}) async => 0;

  @override
  Future<int> positionenLoeschen(Iterable<int> ids) async => 0;

  @override
  Future<int> steuernummernTrennen(Iterable<int> ids) async => 0;

  @override
  Future<int> berichtigungLoesen(int id) async => 0;

  @override
  Future<int> geltendeBerichtigungFestlegen(Iterable<int> ids, {required int gilt}) async => 0;

  @override
  Future<int> urspruenglicheFestlegen(Iterable<int> ids, {required int urspruenglich}) async => 0;
}

/// Das Verwerfen einer Handwahl bleibt stehen, bis der Test es weiterlaufen
/// lässt – und scheitert dann auf Wunsch.
class _WartendeAbhilfe extends DatenpruefungRepository {
  _WartendeAbhilfe(super.db, this._weiter, {this.scheitert = false});

  final Completer<void> _weiter;
  final bool scheitert;

  @override
  Future<int> handwahlVerwerfen(Iterable<int> importIds) async {
    await _weiter.future;
    if (scheitert) throw const _Panne('Datenbank gesperrt');
    return super.handwahlVerwerfen(importIds);
  }
}

/// Das Lesen des Bestands scheitert; die Prüfung selbst läuft.
class _ScheiterndesLaden extends DatenpruefungRepository {
  _ScheiterndesLaden(super.db);

  @override
  Future<Datenbestand> ladeBestand() async => throw const _Panne('Datenbank gesperrt');
}

/// Ein Sicherungslauf, dem das Zurückholen gelingt: Wie der echte öffnet er
/// danach die Datenbank neu und kehrt erst zurück, wenn der neue Start steht.
class _HoltZurueck extends Sicherungslauf {
  int geholt = 0;

  @override
  Future<Sicherung?> stelleWiederHer(Sicherung s) async {
    geholt++;
    ref.invalidate(datenbankstartProvider);
    await ref.read(datenbankstartProvider.future);
    return null;
  }
}

Befundzeile _zeile(String tabelle, {String kennung = '1', DateTime? datum, double? betrag}) =>
    Befundzeile(
      tabelle: tabelle,
      kennung: kennung,
      bezeichnung: tabelle,
      datum: datum,
      betrag: betrag,
    );

Befund _doppelt(String name, {int anzahl = 2, bool kredit = false}) => Befund(
      art: Befundart.nameDoppelt,
      bezug: name,
      kredit: kredit,
      zeilen: [
        for (var i = 0; i < anzahl; i++)
          _zeile(kredit ? Prueftabelle.kredite : Prueftabelle.vertraege, kennung: name),
      ],
      abhilfen: const {},
    );

/// Eine Abrechnung über das ganze [jahr]; ab Werk mit eigener Nummer.
Future<void> _abrechnung(
  AppDatenbank db,
  int id, {
  int jahr = 2025,
  int? wohnung = 1,
  int? nummer,
  int? berichtigt,
  double? ergebnis,
  DateTime? zugang,
  bool festgehalten = false,
  String art = 'betriebskosten',
}) =>
    db.into(db.nebenkosteneckdaten).insert(NebenkosteneckdatenCompanion.insert(
          id: Value(id),
          von: Value(DateTime.utc(jahr)),
          bis: Value(DateTime.utc(jahr, 12, 31)),
          art: Value(art),
          objektId: Value(wohnung),
          abrechnungNr: Value(nummer ?? id),
          berichtigtId: Value(berichtigt),
          ergebnisLautAbrechnung: Value(ergebnis),
          erhaltenAm: Value(zugang),
          paragraf35aFestgehaltenAm: Value(festgehalten ? _tag(11, 20) : null),
        ));

Future<int> _wohnung(
  AppDatenbank db,
  String name, {
  bool haupt = false,
  bool? selbstBewohnt,
  bool beendet = false,
}) =>
    db.into(db.objekte).insert(ObjekteCompanion.insert(
          name: name,
          hauptwohnung: Value(haupt),
          selbstBewohnt: Value(selbstBewohnt),
          beendetAm: Value(beendet ? _tag(1, 31) : null),
          position: const Value(2),
        ));

/// Ein Zähler, dessen Jahr ab 01.01.2027 nach einem Tausch am Vortag noch mit
/// dem Stand des alten beginnt.
Future<int> _getauscht(AppDatenbank db, String name, {int? wohnung = 1}) async {
  final id = await db.into(db.zaehler).insert(ZaehlerCompanion.insert(
        name: name,
        medium: 'Strom',
        einheit: const Value('kWh'),
        objektId: Value(wohnung),
        abrechnungsbeginn: Value(DateTime.utc(2027)),
        standBeiBeginn: const Value(1600),
      ));
  await db.into(db.zaehlerstaende).insert(ZaehlerstaendeCompanion.insert(
        zaehlerId: id,
        datum: _tag(12, 31),
        stand: 1600,
        neuerStand: const Value(5),
      ));
  return id;
}

Future<void> _kostenart(AppDatenbank db, String name, int? abrechnung) =>
    db.into(db.nebenkostenpositionen).insert(NebenkostenpositionenCompanion.insert(
          kostenart: name,
          schluessel: 'Wohnfläche',
          eckdatenId: Value(abrechnung),
        ));

/// Die Warmmiete, zweimal mit „Betrag ändern ab …“ geteilt: drei Ausgaben
/// mit den ids 1 bis 3.
Future<void> _warmmiete(AppDatenbank db) async {
  Future<void> glied(double betrag, DateTime beginn, DateTime? ende) =>
      db.into(db.ausgaben).insert(AusgabenCompanion.insert(
            bezeichnung: 'Warmmiete',
            kategorie: 'Wohnen',
            art: 'Fix',
            betrag: betrag,
            intervall: 'monatlich',
            beginn: Value(beginn),
            ende: Value(ende),
          ));
  await glied(1050, DateTime.utc(2024), DateTime.utc(2025, 6, 30));
  await glied(1086.86, DateTime.utc(2025, 7), DateTime.utc(2026, 10, 31));
  await glied(1127.51, DateTime.utc(2026, 11), null);
}

/// Der Befund zur [_warmmiete].
Befund _geteilteWarmmiete() => Befund(
      art: Befundart.postenGeteilt,
      bezug: 'Warmmiete',
      einnahmen: false,
      staende: 2,
      zeilen: [
        for (final (id, beginn, betrag) in [
          (1, DateTime.utc(2024), 1050.0),
          (2, DateTime.utc(2025, 7), 1086.86),
          (3, DateTime.utc(2026, 11), 1127.51),
        ])
          Befundzeile(
            tabelle: Prueftabelle.ausgaben,
            kennung: '$id',
            bezeichnung: 'Warmmiete',
            datum: beginn,
            betrag: betrag,
          ),
      ],
      abhilfen: const {Abhilfe.zusammenfuehren},
    );

const _geteiltErklaerung = '„Betrag ändern ab …“ hat diese Einträge früher geteilt. '
    'Zusammengeführt wird jeder ein Eintrag mit Betragsverlauf; Jahresplan, Budget und Steuer '
    'bleiben gleich.';

const _warmmieteTitel = '„Warmmiete“ steht als 3 Einträge da';

/// Mit [euro], weil zwischen Betrag und „€“ ein geschütztes Leerzeichen steht.
final _warmmieteText = 'Ausgaben · ${euro(1050)} bis 30.06.2025, ${euro(1086.86)} bis '
    '31.10.2026, danach ${euro(1127.51)}. Zusammengeführt: 1 Eintrag mit 2 Betragsänderungen.';

void main() {
  testWidgets('bei den Beispieldaten ist alles in Ordnung', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);

    final zu = await _oeffne(tester);

    expect(find.text('Daten prüfen'), findsOneWidget);
    expect(find.text(_einleitung), findsOneWidget);
    expect(find.text('Alles in Ordnung'), findsOneWidget);
    expect(find.text('Nichts zeigt ins Leere.'), findsOneWidget);
    expect(find.textContaining('Auffälligkeit'), findsNothing);
    expect(find.text('Daten werden geprüft …'), findsNothing);
    expect(zu(), isFalse);

    await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));

    expect(find.byType(DatenpruefungDialog), findsNothing);
    expect(zu(), isTrue);
    await beendeApp(tester);
  });

  testWidgets('solange die Prüfung läuft, sagt der Dialog das; „Erneut prüfen“ prüft neu',
      (tester) async {
    final weiter = Completer<void>();
    final db = await starteApp(tester, ueberschreiben: [
      datenpruefungRepositoryProvider.overrideWith(
        (ref) => _WartendePruefung(ref.watch(datenbankProvider), weiter),
      ),
    ]);

    await _oeffne(tester, warten: false);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Daten werden geprüft …'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Alles in Ordnung'), findsNothing);
    expect(tester.widget<TextButton>(_knopf('Erneut prüfen')).onPressed, isNull);
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Schließen')).onPressed,
      isNotNull,
    );

    weiter.complete();
    await tester.pumpAndSettle();

    expect(find.text('Daten werden geprüft …'), findsNothing);
    expect(find.text('Alles in Ordnung'), findsOneWidget);

    // Was inzwischen dazugekommen ist, findet erst die nächste Prüfung.
    await tester.runAsync(() => _zahlung(db, zahlungsartVertrag, 'Strom alt', _tag(1, 15), 49));
    await tester.pumpAndSettle();
    expect(find.text('Alles in Ordnung'), findsOneWidget);

    await _tippe(tester, _knopf('Erneut prüfen'));

    expect(find.text('Alles in Ordnung'), findsNothing);
    expect(find.text('1 Auffälligkeit gefunden'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Zahlungen ohne Vertrag lassen sich einem Vertrag zuordnen', (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      for (final monat in [1, 2, 3]) {
        await _zahlung(db, zahlungsartVertrag, 'Strom alt', _tag(monat, 15), 49);
      }
    });
    Future<int> aufStrom() async => (await tester.runAsync(
          () => (db.select(db.zahlungen)..where((z) => z.zuordnung.equals('Strom'))).get(),
        ))!
            .length;
    final vorher = await aufStrom();

    await _oeffne(tester);

    expect(find.text('1 Auffälligkeit gefunden'), findsOneWidget);
    expect(
      find.text('Solange sie bestehen, fehlen Beträge in Auswertungen oder stehen an der '
          'falschen Stelle.'),
      findsOneWidget,
    );
    expect(find.text('3 Zahlungen auf den Vertrag „Strom alt“'), findsOneWidget);
    expect(
      find.text('Den Vertrag gibt es nicht – im Budget fehlen diese Zahlungen. '
          'Zusammen ${euro(147)}, 15.01.2026 bis 15.03.2026.'),
      findsOneWidget,
    );

    // Abbrechen ändert nichts.
    await _tippe(tester, _knopf('Zuordnen …'));
    expect(find.text('Zahlungen zuordnen'), findsOneWidget);
    expect(
      find.text('3 Zahlungen über zusammen ${euro(147)} zeigen auf „Strom alt“.'),
      findsOneWidget,
    );
    expect(
      find.text('Alle 3 Zahlungen wandern zu dem gewählten Vertrag oder Kredit.'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.text('Zahlungen zuordnen'), findsNothing);
    expect(find.text('3 Zahlungen auf den Vertrag „Strom alt“'), findsOneWidget);
    expect(await aufStrom(), vorher);

    // Ohne Wahl geht es nicht weiter.
    await _tippe(tester, _knopf('Zuordnen …'));
    await _tippe(tester, find.widgetWithText(FilledButton, 'Zuordnen'));
    expect(find.text('Pflichtfeld'), findsOneWidget);
    expect(find.text('Zahlungen zuordnen'), findsOneWidget);

    await _waehle(tester, 'Vertrag: Strom');
    await _tippe(tester, find.widgetWithText(FilledButton, 'Zuordnen'));

    expect(find.text('Zahlungen zuordnen'), findsNothing);
    expect(find.text('3 Zahlungen dem Vertrag „Strom“ zugeordnet.'), findsOneWidget);
    expect(find.text('Alles in Ordnung'), findsOneWidget);
    expect(find.text('3 Zahlungen auf den Vertrag „Strom alt“'), findsNothing);
    expect(await aufStrom(), vorher + 3);
    await beendeApp(tester);
  });

  testWidgets('eine Zahlung ohne Kredit: Löschen fragt nach', (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await _zahlung(db, zahlungsartKreditrate, 'Altkredit', _tag(2, 1), 250);
    });
    Future<int> aufAltkredit() async => (await tester.runAsync(
          () => (db.select(db.zahlungen)..where((z) => z.zuordnung.equals('Altkredit'))).get(),
        ))!
            .length;

    await _oeffne(tester);

    expect(find.text('1 Zahlung auf den Kredit „Altkredit“'), findsOneWidget);
    expect(
      find.text('Den Kredit gibt es nicht – beim Budget zählt sie weiter unter „Kreditraten“, '
          'bei den Krediten fehlt sie. ${euro(250)} am 01.02.2026.'),
      findsOneWidget,
    );

    await _tippe(tester, _knopf('Löschen'));
    expect(find.text('Zahlung löschen?'), findsOneWidget);
    expect(
      find.text('1 Zahlung auf „Altkredit“ über ${euro(250)} wird gelöscht. '
          'Das lässt sich nicht rückgängig machen.'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.text('Zahlung löschen?'), findsNothing);
    expect(await aufAltkredit(), 1);
    expect(find.text('1 Zahlung auf den Kredit „Altkredit“'), findsOneWidget);

    await _tippe(tester, _knopf('Löschen'));
    await _tippe(tester, _knopf('Löschen').last);

    expect(find.text('1 Zahlung gelöscht.'), findsOneWidget);
    expect(find.text('Alles in Ordnung'), findsOneWidget);
    expect(await aufAltkredit(), 0);

    // Der Unterdialog nennt bei einer Zahlung die Einzahl.
    await tester.runAsync(() => _zahlung(db, 'Dauerauftrag', 'Miete', _tag(4, 1), 12.5));
    await _tippe(tester, _knopf('Erneut prüfen'));
    expect(find.text('1 Zahlung mit der unbekannten Zahlungsart „Dauerauftrag“'), findsOneWidget);
    await _tippe(tester, _knopf('Zuordnen …'));
    expect(find.text('Zahlung zuordnen'), findsOneWidget);
    expect(
      find.text('1 Zahlung über ${euro(12.5)} trägt die unbekannte Zahlungsart „Dauerauftrag“.'),
      findsOneWidget,
    );
    expect(
      find.text('Die Zahlung wandert zu dem gewählten Vertrag oder Kredit.'),
      findsOneWidget,
    );
    await _waehle(tester, 'Kredit: Autokredit');
    await _tippe(tester, find.widgetWithText(FilledButton, 'Zuordnen'));

    expect(find.text('1 Zahlung dem Kredit „Autokredit“ zugeordnet.'), findsOneWidget);
    expect(find.text('Alles in Ordnung'), findsOneWidget);
    final zahlung = (await tester.runAsync(
      () => (db.select(db.zahlungen)..where((z) => z.betrag.equals(12.5))).getSingle(),
    ))!;
    expect((zahlung.zahlungsart, zahlung.zuordnung), (zahlungsartKreditrate, 'Autokredit'));
    await beendeApp(tester);
  });

  testWidgets('beim Löschen von Zahlungen nennt die Rückfrage, wie viele Steuerbelege bleiben',
      (tester) async {
    for (final (zahlungen, belege, titel, text) in [
      (2, 0, 'Zahlungen löschen?', '2 Zahlungen auf „Strom alt“ über zusammen ${euro(98)} werden '
          'gelöscht. '),
      (1, 1, 'Zahlung löschen?', '1 Zahlung auf „Strom alt“ über ${euro(49)} wird gelöscht. '
          '1 Steuerbeleg dazu bleibt und zählt weiter. '),
      (3, 2, 'Zahlungen löschen?', '3 Zahlungen auf „Strom alt“ über zusammen ${euro(147)} werden '
          'gelöscht. 2 Steuerbelege dazu bleiben und zählen weiter. '),
    ]) {
      Future<void> beleg(AppDatenbank db, int zahlung) =>
          db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
                datum: _tag(1, 15),
                beschreibung: 'Wartung',
                steuerkategorie: 'Handwerkerleistungen (Arbeitskosten)',
                betrag: 49,
                herkunft: const Value(belegherkunftZahlung),
                zahlungId: Value(zahlung),
              ));

      final db = await starteApp(tester, vorbereiten: (db) async {
        for (var i = 0; i < zahlungen; i++) {
          final id = await _zahlung(db, zahlungsartVertrag, 'Strom alt', _tag(i + 1, 15), 49);
          if (i < belege) await beleg(db, id);
        }
        // Der Beleg zu einer Zahlung mit Vertrag zählt nicht mit.
        await _vertrag(db, 'Stadtwerke');
        await beleg(db, await _zahlung(db, zahlungsartVertrag, 'Stadtwerke', _tag(5, 1), 49));
      });

      // Von der Startseite aus: Steuer und Haushaltsbuch waren noch nicht offen.
      await _oeffne(tester);
      await _tippe(tester, _knopf('Löschen'));
      expect(find.text(titel), findsOneWidget);
      expect(find.text('${text}Das lässt sich nicht rückgängig machen.'), findsOneWidget);
      expect(find.byType(CheckboxListTile), findsNothing);
      await _tippe(tester, _knopf('Löschen').last);

      expect(find.text('Alles in Ordnung'), findsOneWidget);
      final uebrig = (await tester.runAsync(() => db.select(db.steuerbelege).get()))!;
      expect(uebrig, hasLength(belege + 1));
      expect(uebrig.where((b) => b.zahlungId != null), hasLength(1));
      await beendeApp(tester);
    }
  });

  testWidgets('verschwindet das Ziel vor dem Zuordnen, bleibt alles, wie es war', (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      await _vertrag(db, 'Stadtwerke');
      await _zahlung(db, zahlungsartVertrag, 'Strom alt', _tag(1, 15), 49);
    });

    await _oeffne(tester);
    await _tippe(tester, _knopf('Zuordnen …'));
    await _waehle(tester, 'Vertrag: Stadtwerke');
    // An der App vorbei gelöscht: Das Auswahlfeld erfährt davon nichts.
    await tester.runAsync(
      () => db.customStatement("DELETE FROM vertraege WHERE name = 'Stadtwerke'"),
    );
    await _tippe(tester, find.widgetWithText(FilledButton, 'Zuordnen'));

    expect(
      find.text('Den Vertrag „Stadtwerke“ gibt es nicht mehr. Es wurde nichts zugeordnet.'),
      findsOneWidget,
    );
    expect(find.text('1 Zahlung auf den Vertrag „Strom alt“'), findsOneWidget);
    expect(tester.widget<TextButton>(_knopf('Zuordnen …')).onPressed, isNotNull);
    final zahlung = (await tester.runAsync(() => db.select(db.zahlungen).getSingle()))!;
    expect(zahlung.zuordnung, 'Strom alt');
    await beendeApp(tester);
  });

  group('eine Kategorie, die nicht mehr in der Liste steht,', () {
    Future<void> haustier(AppDatenbank db) async {
      await _vertrag(db, 'Hundeversicherung', kategorie: 'Haustier');
      await _buchung(db, 'Tierarzt', 'Haustier');
      await db.into(db.budgets).insert(BudgetsCompanion.insert(kategorie: 'Haustier', betrag: 80));
    }

    const titel = 'Kategorie „Haustier“ steht nicht in der Liste der Ausgaben';

    testWidgets('lässt sich wieder anlegen', (tester) async {
      final db = await starteApp(tester, vorbereiten: haustier);

      await _oeffne(tester);

      expect(find.text('1 Auffälligkeit gefunden'), findsOneWidget);
      expect(find.text(titel), findsOneWidget);
      expect(
        find.text('Verwendet von 1 Vertrag, 1 Buchung und 1 Budget. Die Einträge behalten den '
            'Namen, auswählen lässt er sich nicht mehr.'),
        findsOneWidget,
      );

      await _tippe(tester, _knopf('Wieder anlegen'));

      expect(find.text('Kategorie „Haustier“ wieder angelegt.'), findsOneWidget);
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      expect(
        await tester.runAsync(() => db.listenwerteVon(Listen.kategorienAusgaben)),
        contains('Haustier'),
      );
      expect(
        await tester.runAsync(() => db.listenwerteVon(Listen.kategorienEinnahmen)),
        isNot(contains('Haustier')),
      );
      await beendeApp(tester);
    });

    testWidgets('lässt sich durch eine andere ersetzen', (tester) async {
      final db = await starteApp(tester, vorbereiten: haustier);

      await _oeffne(tester);
      await _tippe(tester, _knopf('Ersetzen …'));

      expect(find.text('Kategorie ersetzen'), findsOneWidget);
      expect(
        find.text('„Haustier“ steht nicht in der Liste der Ausgaben. 3 Einträge tragen sie noch.'),
        findsOneWidget,
      );
      expect(
        find.text('Alle Einträge bekommen die neue Kategorie. Das Budget für „Haustier“ geht '
            'auf sie über; hat sie schon eines, entfällt es.'),
        findsOneWidget,
      );
      await _tippe(tester, find.widgetWithText(FilledButton, 'Ersetzen'));
      expect(find.text('Pflichtfeld'), findsOneWidget);

      await _waehle(tester, 'Freizeit & Urlaub');
      await _tippe(tester, find.widgetWithText(FilledButton, 'Ersetzen'));

      expect(find.text('Kategorie ersetzen'), findsNothing);
      expect(find.text('„Haustier“ durch „Freizeit & Urlaub“ ersetzt.'), findsOneWidget);
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      final (vertrag, buchung, budgets, liste) = (await tester.runAsync(() async => (
            await db.select(db.vertraege).getSingle(),
            await db.select(db.buchungen).getSingle(),
            await db.select(db.budgets).get(),
            await db.listenwerteVon(Listen.kategorienAusgaben),
          )))!;
      expect(vertrag.kategorie, 'Freizeit & Urlaub');
      expect(buchung.kategorie, 'Freizeit & Urlaub');
      expect(budgets.map((b) => (b.kategorie, b.betrag)), [('Freizeit & Urlaub', 80.0)]);
      expect(liste, isNot(contains('Haustier')));
      await beendeApp(tester);
    });

    testWidgets('mit Budgetänderungen nennt das Ersetzen, was mit ihnen geschieht; '
        '„Umbuchung“ steht nicht zur Wahl', (tester) async {
      await starteApp(
        tester,
        vorbereiten: (db) => db.listenwertAnhaengen(Listen.kategorienAusgaben, 'Umbuchung'),
      );
      Befund hobby(List<String> tabellen, {String name = 'Hobby'}) => Befund(
            art: Befundart.kategorieFehlt,
            bezug: name,
            einnahmen: false,
            zeilen: [for (final t in tabellen) _zeile(t)],
            abhilfen: const {Abhilfe.wiederAnlegen, Abhilfe.zuordnen},
          );
      const budget = Prueftabelle.budgets;
      const aenderung = Prueftabelle.budgetstaende;
      final faelle = {
        hobby([budget, aenderung]): 'Alle Einträge bekommen die neue Kategorie. Das Budget für '
            '„Hobby“ und seine Budgetänderung gehen auf sie über; hat sie schon ein Budget, '
            'entfallen sie.',
        hobby([budget, aenderung, aenderung]): 'Alle Einträge bekommen die neue Kategorie. Das '
            'Budget für „Hobby“ und seine 2 Budgetänderungen gehen auf sie über; hat sie schon '
            'ein Budget, entfallen sie.',
        hobby([aenderung]): 'Der Eintrag bekommt die neue Kategorie. Die Budgetänderung von '
            '„Hobby“ geht auf sie über; hat sie schon ein Budget, entfällt sie.',
        hobby([aenderung, aenderung, aenderung]): 'Alle Einträge bekommen die neue Kategorie. '
            'Die 3 Budgetänderungen von „Hobby“ gehen auf sie über; hat sie schon ein Budget, '
            'entfallen sie.',
        hobby([Prueftabelle.buchungen]): 'Der Eintrag bekommt die neue Kategorie.',
        // Ohne Namen gibt es kein Budget, das übergehen könnte.
        hobby([aenderung], name: ''): 'Der Eintrag bekommt die neue Kategorie.',
      };

      for (final MapEntry(key: befund, value: fusstext) in faelle.entries) {
        await _oeffne(tester, befunde: [befund]);
        await _tippe(tester, _knopf('Ersetzen …'));
        expect(find.text(fusstext), findsOneWidget, reason: fusstext);

        await _tippe(tester, find.byWidgetPredicate((w) => w is DropdownButtonFormField));
        expect(find.text('Wohnen'), findsWidgets);
        expect(find.text('Umbuchung'), findsNothing);
        await _tippe(tester, find.text('Wohnen').last);
        await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));
        expect(find.text('Kategorie ersetzen'), findsNothing);
        await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      }
      await beendeApp(tester);
    });

    testWidgets('Einträge ganz ohne Kategorie bekommen eine – anlegen lässt sich keine',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) => _buchung(db, 'Tierarzt', ''));

      await _oeffne(tester);

      expect(find.text('Einträge ohne Kategorie bei den Ausgaben'), findsOneWidget);
      expect(find.text('Bei 1 Buchung fehlt die Kategorie.'), findsOneWidget);
      expect(_knopf('Wieder anlegen'), findsNothing);

      await _tippe(tester, _knopf('Ersetzen …'));
      expect(find.text('1 Eintrag der Ausgaben hat keine Kategorie.'), findsOneWidget);
      expect(find.text('Der Eintrag bekommt die neue Kategorie.'), findsOneWidget);
      await _waehle(tester, 'Gesundheit & Pflege');
      await _tippe(tester, find.widgetWithText(FilledButton, 'Ersetzen'));

      expect(find.text('Kategorie „Gesundheit & Pflege“ eingetragen.'), findsOneWidget);
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      final buchung = (await tester.runAsync(() => db.select(db.buchungen).getSingle()))!;
      expect(buchung.kategorie, 'Gesundheit & Pflege');
      await beendeApp(tester);
    });
  });

  testWidgets('fehlt eine feste Kategorie, lässt sie sich wieder anlegen; doppelte Namen '
      'meldet der Dialog nur', (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      await _vertrag(db, 'Strom');
      await _vertrag(db, 'Strom');
      await (db.delete(db.listenwerte)
            ..where((l) => l.liste.equals(Listen.kategorienEinnahmen) & l.wert.equals('Rente')))
          .go();
    });

    await _oeffne(tester);

    expect(find.text('3 Auffälligkeiten gefunden'), findsOneWidget);
    expect(find.text('Kategorie „Rente“ steht nicht in der Liste der Einnahmen'), findsOneWidget);
    expect(
      find.text('Verwendet von 1 Stichwort. Der Eintrag behält den Namen, auswählen lässt er '
          'sich nicht mehr.'),
      findsOneWidget,
    );
    expect(find.text('Zwei Verträge heißen „Strom“'), findsOneWidget);
    expect(
      find.text('Ihre Zahlungen lassen sich nicht auseinanderhalten. Beim Umbenennen oder '
          'Löschen eines der beiden gehen alle Zahlungen mit.'),
      findsOneWidget,
    );
    expect(find.text('Kategorie „Rente“ fehlt in der Liste der Einnahmen'), findsOneWidget);
    expect(find.text('Szenarien, Zuschüsse und Steuer erkennen sie am Namen.'), findsOneWidget);
    // Die verwendete Kategorie lässt sich anlegen oder ersetzen, die feste nur anlegen.
    expect(_knopf('Wieder anlegen'), findsNWidgets(2));
    expect(_knopf('Ersetzen …'), findsOneWidget);

    await _tippe(tester, _knopf('Wieder anlegen').last);

    expect(find.text('Kategorie „Rente“ wieder angelegt.'), findsOneWidget);
    expect(find.text('1 Auffälligkeit gefunden'), findsOneWidget);
    expect(find.text('Zwei Verträge heißen „Strom“'), findsOneWidget);
    expect(_knopf('Wieder anlegen'), findsNothing);
    expect(_knopf('Ersetzen …'), findsNothing);
    expect(_knopf('Zuordnen …'), findsNothing);
    expect(_knopf('Löschen'), findsNothing);
    expect(
      await tester.runAsync(() => db.listenwerteVon(Listen.kategorienEinnahmen)),
      contains('Rente'),
    );
    await beendeApp(tester);
  });

  testWidgets('eine Handwahl ohne Ziel lässt sich verwerfen', (tester) async {
    final db = await starteApp(tester, vorbereiten: _handwahl);

    await _oeffne(tester);

    expect(find.text('1 Buchung der Importliste zeigt auf „Strom alt“'), findsOneWidget);
    expect(
      find.text('Den Vertrag gibt es nicht; beim Übernehmen schlägt die App selbst etwas vor.'),
      findsOneWidget,
    );

    await _tippe(tester, _knopf('Handwahl verwerfen'));

    expect(find.text('Handwahl verworfen.'), findsOneWidget);
    expect(find.text('Alles in Ordnung'), findsOneWidget);
    final zeile = (await tester.runAsync(() => db.select(db.importzeilen).getSingle()))!;
    expect((zeile.zahlungsart, zeile.zuordnung), ('', ''));
    expect((zeile.kategorieManuell, zeile.zielManuell), ('Energie', 'Zahlungen'));
    await beendeApp(tester);
  });

  testWidgets('die gemerkte Zuordnung eines Stichworts lässt sich verwerfen', (tester) async {
    late int abschlag;
    final db = await starteApp(tester, vorbereiten: (db) async {
      await _stichwortMitZiel(db, 'Abschlag alt', zahlungsartVertrag, 'Strom alt');
      await _stichwortMitZiel(db, 'Abschlag neu', zahlungsartVertrag, 'Strom alt');
      await _stichwortMitZiel(db, 'Rate alt', zahlungsartKreditrate, 'Altkredit');
      await _vertrag(db, 'Strom');
      abschlag = await _stichwortMitZiel(db, 'Abschlag', zahlungsartVertrag, 'Strom');
    });
    Future<List<(String, String?, String?)>> gemerkt() async => [
          for (final s in (await tester.runAsync(() => db.select(db.stichworte).get()))!)
            if (s.position == 100) (s.stichwort, s.zahlungsart, s.zuordnung),
        ];

    await _oeffne(tester);

    expect(find.text('2 Auffälligkeiten gefunden'), findsOneWidget);
    expect(find.text('1 Stichwort zeigt auf „Altkredit“'), findsOneWidget);
    expect(find.text('2 Stichwörter zeigen auf „Strom alt“'), findsOneWidget);
    expect(
      find.text('Den Vertrag gibt es nicht; für Abbuchungen mit „Abschlag alt“ und „Abschlag '
          'neu“ schlägt die App selbst etwas vor.'),
      findsOneWidget,
    );
    expect(_knopf('Zuordnung verwerfen'), findsNWidgets(2));

    await _tippe(tester, _knopf('Zuordnung verwerfen').first);
    expect(find.text('Zuordnung am Stichwort verworfen.'), findsOneWidget);
    expect(find.text('1 Auffälligkeit gefunden'), findsOneWidget);

    await _tippe(tester, _knopf('Zuordnung verwerfen'));
    expect(find.text('Zuordnung bei 2 Stichwörtern verworfen.'), findsOneWidget);
    expect(find.text('Alles in Ordnung'), findsOneWidget);
    expect(await gemerkt(), [
      ('Abschlag alt', null, null),
      ('Abschlag neu', null, null),
      ('Rate alt', null, null),
      ('Abschlag', zahlungsartVertrag, 'Strom'),
    ]);
    // Die Kategorie bleibt; nur die gemerkte Zuordnung ist weg.
    final kategorien = {
      for (final s in (await tester.runAsync(() => db.select(db.stichworte).get()))!)
        if (s.position == 100) s.kategorie,
    };
    expect(kategorien, {'Energie'});
    await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));

    // Ein veralteter Befund: Der Vertrag ist da, verworfen wird nichts.
    await _oeffne(tester, befunde: [
      Befund(
        art: Befundart.stichwortOhneZiel,
        bezug: 'Strom',
        kredit: false,
        zeilen: [
          Befundzeile(tabelle: Prueftabelle.stichworte, kennung: '$abschlag', bezeichnung: 'x'),
        ],
        abhilfen: const {Abhilfe.loeschen},
      ),
    ]);
    await _tippe(tester, _knopf('Zuordnung verwerfen'));
    expect(
      find.text('Nichts verworfen – der Vertrag oder Kredit ist wieder da.'),
      findsOneWidget,
    );
    expect((await gemerkt()).last, ('Abschlag', zahlungsartVertrag, 'Strom'));
    await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
    await beendeApp(tester);
  });

  testWidgets('scheitert eine Abhilfe, steht das rot im Dialog, bis eine gelingt',
      (tester) async {
    late _ScheiterndePruefung pruefung;
    await starteApp(
      tester,
      vorbereiten: (db) async {
        await _handwahl(db);
        await _zahlung(db, zahlungsartVertrag, 'Strom alt', _tag(1, 15), 49);
      },
      ueberschreiben: [
        datenpruefungRepositoryProvider.overrideWith(
          (ref) => pruefung = _ScheiterndePruefung(ref.watch(datenbankProvider)),
        ),
      ],
    );

    await _oeffne(tester);
    await _tippe(tester, _knopf('Handwahl verwerfen'));

    expect(find.text('Das hat nicht geklappt'), findsOneWidget);
    expect(find.text('Datenbank gesperrt'), findsOneWidget);
    // Die SnackBar läge unter dem abgedunkelten Hintergrund – der Fehler steht im Dialog.
    expect(find.byType(SnackBar), findsNothing);
    // Rot unter dem Band der Auffälligkeiten, über der Liste.
    expect(
      tester.getTopLeft(find.text('Das hat nicht geklappt')).dy,
      greaterThan(tester.getTopLeft(find.text('2 Auffälligkeiten gefunden')).dy),
    );
    expect(
      tester.getTopLeft(find.text('Das hat nicht geklappt')).dy,
      lessThan(tester.getTopLeft(find.text('1 Zahlung auf den Vertrag „Strom alt“')).dy),
    );
    expect(find.text('1 Buchung der Importliste zeigt auf „Strom alt“'), findsOneWidget);
    expect(tester.widget<TextButton>(_knopf('Handwahl verwerfen')).onPressed, isNotNull);
    expect(tester.widget<TextButton>(_knopf('Erneut prüfen')).onPressed, isNotNull);

    // Die nächste gelungene Abhilfe nimmt das Band weg.
    pruefung.abhilfeScheitert = false;
    await _tippe(tester, _knopf('Handwahl verwerfen'));
    expect(find.text('Das hat nicht geklappt'), findsNothing);
    expect(find.text('Handwahl verworfen.'), findsOneWidget);
    expect(find.text('1 Auffälligkeit gefunden'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('„Erneut prüfen“ nimmt das rote Band einer gescheiterten Abhilfe weg',
      (tester) async {
    await starteApp(tester, vorbereiten: _handwahl, ueberschreiben: [
      datenpruefungRepositoryProvider.overrideWith(
        (ref) => _ScheiterndePruefung(ref.watch(datenbankProvider)),
      ),
    ]);

    await _oeffne(tester);
    await _tippe(tester, _knopf('Handwahl verwerfen'));
    expect(find.text('Das hat nicht geklappt'), findsOneWidget);

    await _tippe(tester, _knopf('Erneut prüfen'));

    expect(find.text('Das hat nicht geklappt'), findsNothing);
    expect(find.text('1 Buchung der Importliste zeigt auf „Strom alt“'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('lässt sich der Bestand nicht lesen, sagt der Dialog das – ohne „beschädigt“',
      (tester) async {
    late _ScheiterndePruefung pruefung;
    await starteApp(tester, vorbereiten: _handwahl, ueberschreiben: [
      datenpruefungRepositoryProvider.overrideWith(
        (ref) => pruefung = _ScheiterndePruefung(ref.watch(datenbankProvider))
          ..nichtLesbar = 'SqliteException(5): database is locked',
      ),
    ]);

    await _oeffne(tester);

    expect(find.text('Daten werden geprüft …'), findsNothing);
    expect(find.text('Die Daten ließen sich gerade nicht lesen'), findsOneWidget);
    expect(
      find.text('Die Prüfung ist nicht gelaufen – über den Zustand der Daten sagt das nichts. '
          'Versuch es gleich noch einmal.'),
      findsOneWidget,
    );
    expect(find.text('Meldung: SqliteException(5): database is locked'), findsOneWidget);
    expect(find.textContaining('beschädigt'), findsNothing);
    expect(find.textContaining('Auffälligkeit'), findsNothing);
    expect(find.text('Alles in Ordnung'), findsNothing);
    // Keine Befundliste, aber „Erneut prüfen“ bleibt.
    expect(_knopf('Handwahl verwerfen'), findsNothing);
    expect(tester.widget<TextButton>(_knopf('Erneut prüfen')).onPressed, isNotNull);

    // Auch eine Ausnahme anderer Art heißt nur: nicht gelaufen.
    pruefung
      ..nichtLesbar = null
      ..panne = const _Panne('Datei gesperrt');
    await _tippe(tester, _knopf('Erneut prüfen'));
    expect(find.text('Meldung: Datei gesperrt'), findsOneWidget);
    expect(find.textContaining('beschädigt'), findsNothing);

    // Gelingt das Lesen wieder, ist alles wie gewohnt.
    pruefung.panne = null;
    await _tippe(tester, _knopf('Erneut prüfen'));
    expect(find.text('Die Daten ließen sich gerade nicht lesen'), findsNothing);
    expect(find.text('1 Auffälligkeit gefunden'), findsOneWidget);
    expect(find.text('1 Buchung der Importliste zeigt auf „Strom alt“'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('hat das Ziel sich inzwischen gefunden, ändert eine Abhilfe nichts und sagt das',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      await _zahlung(db, zahlungsartVertrag, 'Strom alt', _tag(1, 15), 49);
      await _handwahl(db);
    });
    await _oeffne(tester);
    expect(find.text('2 Auffälligkeiten gefunden'), findsOneWidget);

    // Den Vertrag gibt es wieder – der Dialog zeigt noch den alten Stand.
    await tester.runAsync(() => _vertrag(db, 'Strom alt'));
    await tester.pumpAndSettle();
    expect(find.text('1 Zahlung auf den Vertrag „Strom alt“'), findsOneWidget);

    await _tippe(tester, _knopf('Löschen'));
    await _tippe(tester, _knopf('Löschen').last);

    expect(
      find.text('Nichts gelöscht – die Zahlungen zeigen nicht mehr ins Leere.'),
      findsOneWidget,
    );
    expect(find.text('Alles in Ordnung'), findsOneWidget);
    expect(await tester.runAsync(() => db.select(db.zahlungen).get()), hasLength(1));
    final zeile = (await tester.runAsync(() => db.select(db.importzeilen).getSingle()))!;
    expect(zeile.zuordnung, 'Strom alt');
    await beendeApp(tester);
  });

  testWidgets('mitgegebene, veraltete Befunde: Abhilfen fassen nur noch Verwaistes an',
      (tester) async {
    late List<Befund> alt;
    final db = await starteApp(tester, vorbereiten: (db) async {
      await _zahlung(db, zahlungsartVertrag, 'Strom alt', _tag(1, 15), 49);
      await _handwahl(db);
      alt = await DatenpruefungRepository(db).pruefe();
      await _vertrag(db, 'Strom alt');
      await _vertrag(db, 'Gas');
    });

    // So öffnet ihn der Lauf nach einem Update: mit den Befunden von vorhin.
    await _oeffne(tester, befunde: alt, nachUpdate: true);
    expect(find.text('2 Auffälligkeiten gefunden'), findsOneWidget);

    await _tippe(tester, _knopf('Handwahl verwerfen'));
    expect(
      find.text('Nichts verworfen – der Vertrag oder Kredit der Handwahl ist wieder da.'),
      findsOneWidget,
    );
    expect(find.text('Alles in Ordnung'), findsOneWidget);
    final zeile = (await tester.runAsync(() => db.select(db.importzeilen).getSingle()))!;
    expect((zeile.zahlungsart, zeile.zuordnung), (zahlungsartVertrag, 'Strom alt'));
    await beendeApp(tester);
  });

  group('solange eine Abhilfe läuft,', () {
    Future<(AppDatenbank, Completer<void>)> starte(
      WidgetTester tester, {
      bool scheitert = false,
    }) async {
      final weiter = Completer<void>();
      final db = await starteApp(
        tester,
        vorbereiten: (db) async {
          await _handwahl(db);
          await _zahlung(db, zahlungsartVertrag, 'Strom alt', _tag(1, 15), 49);
        },
        ueberschreiben: [
          datenpruefungRepositoryProvider.overrideWith(
            (ref) => _WartendeAbhilfe(ref.watch(datenbankProvider), weiter, scheitert: scheitert),
          ),
        ],
      );
      await _oeffne(tester);
      await _tippe(tester, _knopf('Handwahl verwerfen'));
      return (db, weiter);
    }

    testWidgets('bleibt die Liste stehen und keine zweite lässt sich anstoßen', (tester) async {
      final (db, weiter) = await starte(tester);

      expect(find.text('2 Auffälligkeiten gefunden'), findsOneWidget);
      expect(find.text('1 Zahlung auf den Vertrag „Strom alt“'), findsOneWidget);
      expect(find.text('1 Buchung der Importliste zeigt auf „Strom alt“'), findsOneWidget);
      expect(find.text('Daten werden geprüft …'), findsNothing);
      for (final knopf in ['Zuordnen …', 'Löschen', 'Handwahl verwerfen', 'Erneut prüfen']) {
        expect(tester.widget<TextButton>(_knopf(knopf)).onPressed, isNull, reason: knopf);
      }
      expect(
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Schließen')).onPressed,
        isNotNull,
      );

      weiter.complete();
      await tester.pumpAndSettle();

      expect(find.text('Handwahl verworfen.'), findsOneWidget);
      expect(find.text('1 Auffälligkeit gefunden'), findsOneWidget);
      expect(find.text('1 Buchung der Importliste zeigt auf „Strom alt“'), findsNothing);
      for (final knopf in ['Zuordnen …', 'Löschen', 'Erneut prüfen']) {
        expect(tester.widget<TextButton>(_knopf(knopf)).onPressed, isNotNull, reason: knopf);
      }
      final zeile = (await tester.runAsync(() => db.select(db.importzeilen).getSingle()))!;
      expect(zeile.zuordnung, '');
      await beendeApp(tester);
    });

    testWidgets('lässt sich der Dialog schließen; die Abhilfe läuft zu Ende und meldet sich',
        (tester) async {
      final (db, weiter) = await starte(tester);

      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      expect(find.byType(DatenpruefungDialog), findsNothing);

      weiter.complete();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Handwahl verworfen.'), findsOneWidget);
      final zeile = (await tester.runAsync(() => db.select(db.importzeilen).getSingle()))!;
      expect((zeile.zahlungsart, zeile.zuordnung), ('', ''));
      await beendeApp(tester);
    });

    testWidgets('scheitert sie nach dem Schließen, bleibt die Meldung als SnackBar',
        (tester) async {
      final (_, weiter) = await starte(tester, scheitert: true);

      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      weiter.complete();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Das hat nicht geklappt: Datenbank gesperrt'), findsOneWidget);
      await beendeApp(tester);
    });
  });

  testWidgets('ein Doppelklick stößt eine Abhilfe nur einmal an', (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      await _buchung(db, 'Tierarzt', 'Haustier');
      await _zahlung(db, zahlungsartVertrag, 'Strom alt', _tag(1, 15), 49);
    });
    await _oeffne(tester);

    // Zwei Klicks, bevor das nächste Bild den Knopf sperrt.
    void doppelt(String knopf) {
      final druecken = tester.widget<TextButton>(_knopf(knopf)).onPressed!;
      druecken();
      druecken();
    }

    doppelt('Wieder anlegen');
    await tester.pumpAndSettle();

    expect(find.text('Kategorie „Haustier“ wieder angelegt.'), findsOneWidget);
    expect(find.textContaining('Das hat nicht geklappt'), findsNothing);
    expect(find.text('1 Auffälligkeit gefunden'), findsOneWidget);
    final liste = (await tester.runAsync(() => db.listenwerteVon(Listen.kategorienAusgaben)))!;
    expect(liste.where((k) => k == 'Haustier'), hasLength(1));

    // Auch Unterdialog und Rückfrage öffnen sich nur einmal.
    doppelt('Zuordnen …');
    await tester.pumpAndSettle();
    expect(find.text('Zahlung zuordnen'), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.text('Zahlung zuordnen'), findsNothing);

    doppelt('Löschen');
    await tester.pumpAndSettle();
    expect(find.text('Zahlung löschen?'), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.text('Zahlung löschen?'), findsNothing);

    // Danach lässt sich wieder eine Abhilfe anstoßen.
    await _tippe(tester, _knopf('Löschen'));
    await _tippe(tester, _knopf('Löschen').last);
    expect(find.text('1 Zahlung gelöscht.'), findsOneWidget);
    expect(find.text('Alles in Ordnung'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('mit einem Preisstand ohne Zähler gehen auch seine Preise', (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      final gas =
          await db.into(db.zaehler).insert(ZaehlerCompanion.insert(
                name: 'Gas',
                medium: 'Gas',
                objektId: Value(await ersteWohnung(db)),
              ));
      final stand = await db.into(db.preisstaende).insert(
            PreisstaendeCompanion.insert(zaehlerId: gas, gueltigAb: _tag(1, 1)),
          );
      await db.into(db.preisbestandteile).insert(PreisbestandteileCompanion.insert(
            preisstandId: stand,
            position: 0,
            bezeichnung: 'Arbeitspreis',
            art: 'einheit',
            betrag: 0.12,
          ));
      // An der App vorbei gelöscht – sie nähme Preisstand und Preise mit.
      await (db.delete(db.zaehler)..where((z) => z.id.equals(gas))).go();
    });

    await _oeffne(tester);

    expect(find.text('1 Auffälligkeit gefunden'), findsOneWidget);
    expect(find.text('1 Preisstand ohne Zähler'), findsOneWidget);
    expect(
      find.text('Der Zähler wurde gelöscht; in der App ist die Zeile nicht mehr zu sehen.'),
      findsOneWidget,
    );

    await _tippe(tester, _knopf('Löschen'));
    expect(find.text('Zeile löschen?'), findsOneWidget);
    expect(
      find.text('1 Preisstand ohne Zähler wird samt den zugehörigen Preisen gelöscht. '
          'Das lässt sich nicht rückgängig machen.'),
      findsOneWidget,
    );
    await _tippe(tester, _knopf('Löschen').last);

    expect(find.text('1 Zeile gelöscht.'), findsOneWidget);
    expect(find.text('Alles in Ordnung'), findsOneWidget);
    expect(await tester.runAsync(() => db.select(db.preisstaende).get()), isEmpty);
    expect(await tester.runAsync(() => db.select(db.preisbestandteile).get()), isEmpty);
    await beendeApp(tester);
  });

  testWidgets('Zeilen ohne Zähler lassen sich nach Rückfrage löschen', (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      final strom =
          await db.into(db.zaehler).insert(ZaehlerCompanion.insert(
                name: 'Strom',
                medium: 'Strom',
                objektId: Value(await ersteWohnung(db)),
              ));
      for (final (monat, stand) in [(1, 100.0), (2, 130.0)]) {
        await db.into(db.zaehlerstaende).insert(
              ZaehlerstaendeCompanion.insert(zaehlerId: strom, datum: _tag(monat, 1), stand: stand),
            );
      }
      // An der App vorbei gelöscht – sie nähme die Stände mit.
      await (db.delete(db.zaehler)..where((z) => z.id.equals(strom))).go();
    });

    await _oeffne(tester);

    expect(find.text('2 Zählerstände ohne Zähler'), findsOneWidget);
    expect(
      find.text('Der Zähler wurde gelöscht; in der App sind die Zeilen nicht mehr zu sehen.'),
      findsOneWidget,
    );

    await _tippe(tester, _knopf('Löschen'));
    expect(find.text('Zeilen löschen?'), findsOneWidget);
    expect(
      find.text('2 Zählerstände ohne Zähler werden gelöscht. '
          'Das lässt sich nicht rückgängig machen.'),
      findsOneWidget,
    );
    await _tippe(tester, _knopf('Löschen').last);

    expect(find.text('2 Zeilen gelöscht.'), findsOneWidget);
    expect(find.text('Alles in Ordnung'), findsOneWidget);
    expect(await tester.runAsync(() => db.select(db.zaehlerstaende).get()), isEmpty);
    await beendeApp(tester);
  });

  testWidgets('Beitragsänderungen ohne Vertrag lassen sich nach Rückfrage löschen',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      final strom = await db.into(db.vertraege).insert(VertraegeCompanion.insert(
            name: 'Strom',
            kategorie: 'Energie',
            betrag: 49,
            intervall: 'monatlich',
          ));
      for (final (monat, betrag) in [(1, 52.0), (7, 55.0)]) {
        await db.into(db.beitragsaenderungen).insert(BeitragsaenderungenCompanion.insert(
              vertragId: strom,
              gueltigAb: DateTime.utc(2027, monat, 1),
              betrag: betrag,
            ));
      }
      // An der App vorbei gelöscht – sie nähme die Beitragsänderungen mit.
      await (db.delete(db.vertraege)..where((v) => v.id.equals(strom))).go();
    });

    await _oeffne(tester);

    expect(find.text('2 Beitragsänderungen ohne Vertrag'), findsOneWidget);
    expect(
      find.text('Der Vertrag wurde gelöscht; in der App sind die Zeilen nicht mehr zu sehen.'),
      findsOneWidget,
    );

    await _tippe(tester, _knopf('Löschen'));
    expect(find.text('Zeilen löschen?'), findsOneWidget);
    expect(
      find.text('2 Beitragsänderungen ohne Vertrag werden gelöscht. '
          'Das lässt sich nicht rückgängig machen.'),
      findsOneWidget,
    );
    await _tippe(tester, _knopf('Löschen').last);

    expect(find.text('2 Zeilen gelöscht.'), findsOneWidget);
    expect(find.text('Alles in Ordnung'), findsOneWidget);
    expect(await tester.runAsync(() => db.select(db.beitragsaenderungen).get()), isEmpty);
    await beendeApp(tester);
  });

  testWidgets('eine Betragsänderung ohne Ausgabe lässt sich nach Rückfrage löschen',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      final miete = await db.into(db.ausgaben).insert(AusgabenCompanion.insert(
            bezeichnung: 'Miete',
            kategorie: 'Wohnen',
            art: 'Fix',
            betrag: 1000,
            intervall: 'monatlich',
          ));
      await db.into(db.ausgabenstaende).insert(AusgabenstaendeCompanion.insert(
            ausgabeId: miete,
            gueltigAb: DateTime.utc(2027, 1, 1),
            betrag: 1050,
          ));
      // An der App vorbei gelöscht – sie nähme die Betragsänderung mit.
      await (db.delete(db.ausgaben)..where((a) => a.id.equals(miete))).go();
    });

    await _oeffne(tester);

    expect(find.text('1 Betragsänderung ohne Ausgabe'), findsOneWidget);
    expect(
      find.text('Die Ausgabe wurde gelöscht; in der App ist die Zeile nicht mehr zu sehen.'),
      findsOneWidget,
    );

    await _tippe(tester, _knopf('Löschen'));
    expect(find.text('Zeile löschen?'), findsOneWidget);
    expect(
      find.text('1 Betragsänderung ohne Ausgabe wird gelöscht. '
          'Das lässt sich nicht rückgängig machen.'),
      findsOneWidget,
    );
    await _tippe(tester, _knopf('Löschen').last);

    expect(find.text('1 Zeile gelöscht.'), findsOneWidget);
    expect(await tester.runAsync(() => db.select(db.ausgabenstaende).get()), isEmpty);
    await beendeApp(tester);
  });

  testWidgets('eine beschädigte Datei steht rot über allem anderen', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await _zahlung(db, zahlungsartVertrag, 'Strom alt', _tag(1, 15), 49);
      // Ein Wert, den die Tabelle nicht zulässt – so meldet SQLite eine Datei,
      // an der etwas nicht stimmt.
      await db.customStatement('PRAGMA ignore_check_constraints = ON');
      await db.customStatement(
        'INSERT INTO zaehler (name, medium, ist_vorrat, objekt_id) '
        "VALUES ('Strom', 'Strom', 7, ${await ersteWohnung(db)})",
      );
      await db.customStatement('PRAGMA ignore_check_constraints = OFF');
    });

    await _oeffne(tester);

    expect(find.text('Die Datenbankdatei ist beschädigt'), findsOneWidget);
    expect(
      find.text('Arbeite nicht weiter und hol eine ältere Kopie zurück – unter '
          '„Einstellungen › Sicherungen“.'),
      findsOneWidget,
    );
    // Die Datei selbst zählt nicht zu den Auffälligkeiten in den Daten.
    expect(find.text('1 Auffälligkeit gefunden'), findsOneWidget);
    expect(find.text('Die Prüfung der Datei meldet 1 Fehler'), findsOneWidget);
    expect(find.textContaining('CHECK constraint failed'), findsOneWidget);
    expect(find.text('1 Zahlung auf den Vertrag „Strom alt“'), findsOneWidget);
    expect(find.text('Alles in Ordnung'), findsNothing);
    expect(
      tester.getTopLeft(find.text('Die Datenbankdatei ist beschädigt')).dy,
      lessThan(tester.getTopLeft(find.text('1 Auffälligkeit gefunden')).dy),
    );
    // Der Dialog warnt, sperrt aber nichts: Die Karte der Datei hat keinen
    // Knopf, die Abhilfen der übrigen Befunde bleiben bedienbar.
    expect(
      find.descendant(of: find.byType(DatenpruefungDialog), matching: find.byType(TextButton)),
      findsNWidgets(3),
    );
    for (final knopf in ['Zuordnen …', 'Löschen', 'Erneut prüfen']) {
      expect(tester.widget<TextButton>(_knopf(knopf)).onPressed, isNotNull, reason: knopf);
    }
    await beendeApp(tester);
  });

  testWidgets('nach einem Update: eigene Einleitung, gegebene Befunde, kein Wegklicken',
      (tester) async {
    await starteApp(tester);

    // Die Datenbank ist in Ordnung – der Dialog zeigt, was ihm mitgegeben wird.
    final zu = await _oeffne(tester, befunde: [_doppelt('Strom')], nachUpdate: true);

    expect(find.text(_einleitungNachUpdate), findsOneWidget);
    expect(find.text(_einleitung), findsNothing);
    expect(find.text('1 Auffälligkeit gefunden'), findsOneWidget);
    expect(find.text('Zwei Verträge heißen „Strom“'), findsOneWidget);

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(DatenpruefungDialog), findsOneWidget);
    expect(zu(), isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(DatenpruefungDialog), findsOneWidget);
    expect(zu(), isFalse);

    // Ist nichts mehr gefunden, stimmt „etwas gefunden“ nicht mehr.
    await _tippe(tester, _knopf('Erneut prüfen'));
    expect(find.text('Alles in Ordnung'), findsOneWidget);
    expect(find.text(_einleitung), findsOneWidget);
    expect(find.text(_einleitungNachUpdate), findsNothing);

    await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
    expect(zu(), isTrue);

    // Von Hand geöffnet schließt auch ein Klick daneben.
    final wiederZu = await _oeffne(tester, befunde: [_doppelt('Strom')]);
    expect(find.text(_einleitung), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(DatenpruefungDialog), findsNothing);
    expect(wiederZu(), isTrue);
    await beendeApp(tester);
  });

  testWidgets('bei vielen Befunden rollt die Liste, die Knöpfe bleiben stehen', (tester) async {
    await starteApp(tester);
    final befunde = [for (var i = 1; i <= 14; i++) _doppelt('Vertrag ${'$i'.padLeft(2, '0')}')];

    await _oeffne(tester, befunde: befunde);

    expect(tester.takeException(), isNull);
    expect(find.text('14 Auffälligkeiten gefunden'), findsOneWidget);
    // Die Fläche des Dialogs – `Dialog` selbst füllt das Fenster.
    final dialog = tester.getRect(
      find.descendant(of: find.byType(Dialog), matching: find.byType(Material)).first,
    );
    expect(dialog.width, 608);
    expect(dialog.top, greaterThanOrEqualTo(0));
    expect(dialog.bottom, lessThanOrEqualTo(960));
    final schliessen = find.widgetWithText(FilledButton, 'Schließen');
    expect(dialog.contains(tester.getRect(schliessen).bottomRight), isTrue);
    expect(find.text('Zwei Verträge heißen „Vertrag 01“').hitTestable(), findsOneWidget);
    expect(find.text('Zwei Verträge heißen „Vertrag 14“').hitTestable(), findsNothing);

    await tester.scrollUntilVisible(
      find.text('Zwei Verträge heißen „Vertrag 14“'),
      300,
      scrollable: find.descendant(
        of: find.byType(DatenpruefungDialog),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Zwei Verträge heißen „Vertrag 14“').hitTestable(), findsOneWidget);
    expect(find.text('Zwei Verträge heißen „Vertrag 01“').hitTestable(), findsNothing);
    expect(find.text('14 Auffälligkeiten gefunden').hitTestable(), findsOneWidget);
    await _tippe(tester, schliessen);
    expect(find.byType(DatenpruefungDialog), findsNothing);
    await beendeApp(tester);
  });

  group('Geteilte Einträge', () {
    testWidgets('allein sind sie keine Auffälligkeit, sondern ein eigener Abschnitt',
        (tester) async {
      await starteApp(tester);

      await _oeffne(tester, befunde: [_geteilteWarmmiete()], nachUpdate: true);

      expect(find.text('Alles in Ordnung'), findsOneWidget);
      expect(find.textContaining('Auffälligkeit'), findsNothing);
      // „Etwas gefunden, das ins Leere zeigt“ stimmt dann nicht.
      expect(find.text(_einleitung), findsOneWidget);
      expect(find.text('Geteilte Einträge'), findsOneWidget);
      expect(find.text(_geteiltErklaerung), findsOneWidget);
      expect(find.text(_warmmieteTitel), findsOneWidget);
      expect(find.text(_warmmieteText), findsOneWidget);
      expect(tester.widget<TextButton>(_knopf('Zusammenführen …')).onPressed, isNotNull);
      double oben(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(oben('Alles in Ordnung'), lessThan(oben('Geteilte Einträge')));
      expect(oben('Geteilte Einträge'), lessThan(oben(_geteiltErklaerung)));
      expect(oben(_geteiltErklaerung), lessThan(oben(_warmmieteTitel)));
      final ueberschrift = tester.widget<Text>(find.text('Geteilte Einträge'));
      final theme = Theme.of(tester.element(find.text('Geteilte Einträge')));
      expect(ueberschrift.style?.fontSize, theme.textTheme.titleSmall?.fontSize);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('neben anderen Befunden zählt das Band nur die anderen; der Abschnitt steht '
        'darunter', (tester) async {
      await starteApp(tester);

      await _oeffne(tester, befunde: [_doppelt('Strom'), _geteilteWarmmiete()]);

      expect(find.text('1 Auffälligkeit gefunden'), findsOneWidget);
      expect(find.text('Alles in Ordnung'), findsNothing);
      expect(
        tester.getTopLeft(find.text('Zwei Verträge heißen „Strom“')).dy,
        lessThan(tester.getTopLeft(find.text('Geteilte Einträge')).dy),
      );
      expect(find.text(_warmmieteTitel), findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('„Zusammenführen …“ fragt nach, sichert und führt zusammen', (tester) async {
      final sicherung = TestSicherung(datei: '$testDatenordner\\finanzplanung.sqlite');
      final db = await starteApp(tester, vorbereiten: _warmmiete, sicherung: sicherung);
      Future<int> ausgaben() async =>
          (await tester.runAsync(() => db.select(db.ausgaben).get()))!.length;

      await _oeffne(tester);
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      expect(find.text(_warmmieteText), findsOneWidget);

      await _tippe(tester, _knopf('Zusammenführen …'));
      expect(find.text('Einträge zusammenführen?'), findsOneWidget);
      expect(
        find.text('Aus den 3 Einträgen „Warmmiete“ wird ein Eintrag mit 2 Betragsänderungen. '
            'Jahresplan, Budget und Steuer bleiben gleich.\n\nVorher legt die App eine '
            'Sicherung an.'),
        findsOneWidget,
      );
      final dialog = find.byType(AlertDialog);
      expect(
        tester
            .widgetList<TextButton>(find.descendant(of: dialog, matching: find.byType(TextButton)))
            .map((k) => (k.child! as Text).data),
        ['Abbrechen', 'Zusammenführen'],
      );

      // Abbrechen ändert nichts.
      await _tippe(tester, find.descendant(of: dialog, matching: _knopf('Abbrechen')));
      expect(sicherung.aufrufe, isNot(contains('sichere')));
      expect(await ausgaben(), 3);

      await _tippe(tester, _knopf('Zusammenführen …'));
      await _tippe(tester, find.descendant(of: dialog, matching: _knopf('Zusammenführen')));

      expect(find.text('„Warmmiete“ ist jetzt ein Eintrag mit Betragsverlauf.'), findsOneWidget);
      expect(sicherung.aufrufe, contains('sichere'));
      expect(await ausgaben(), 1);
      // Danach ist neu geprüft: Es gibt nichts mehr zusammenzuführen.
      expect(find.text('Geteilte Einträge'), findsNothing);
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      expect(find.text('Das hat nicht geklappt'), findsNothing);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('scheitert die Sicherung, wird nichts zusammengeführt', (tester) async {
      // Ohne Datei legt der Sicherungsdienst der Tests keine Sicherung an.
      final db = await starteApp(tester, vorbereiten: _warmmiete);

      await _oeffne(tester);
      await _tippe(tester, _knopf('Zusammenführen …'));
      await _tippe(
        tester,
        find.descendant(of: find.byType(AlertDialog), matching: _knopf('Zusammenführen')),
      );

      expect(find.text('Das hat nicht geklappt'), findsOneWidget);
      expect(
        find.text('Die Sicherung ließ sich nicht anlegen – es wurde nichts zusammengeführt.'),
        findsOneWidget,
      );
      expect(find.textContaining('ist jetzt ein Eintrag'), findsNothing);
      expect((await tester.runAsync(() => db.select(db.ausgaben).get()))!.length, 3);
      expect(await tester.runAsync(() => db.select(db.ausgabenstaende).get()), isEmpty);
      expect(find.text(_warmmieteTitel), findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('aus der Datenbank: eigene Betragsänderungen zählen mit, eine ruhende verhindert '
        'das Angebot', (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await _warmmiete(db);
        await db.into(db.ausgabenstaende).insert(AusgabenstaendeCompanion.insert(
              ausgabeId: 2,
              gueltigAb: DateTime.utc(2026),
              betrag: 1090,
            ));
      });

      await _oeffne(tester);
      expect(find.text(_warmmieteTitel), findsOneWidget);
      expect(find.textContaining('Zusammengeführt: 1 Eintrag mit 3 Betragsänderungen.'),
          findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));

      // Am Beginn des Glieds zählt die Betragsänderung nicht – zusammengeführt
      // rechnete die Kette dann anders.
      await tester.runAsync(() => (db.update(db.ausgabenstaende)
            ..where((s) => s.ausgabeId.equals(2)))
          .write(AusgabenstaendeCompanion(gueltigAb: Value(DateTime.utc(2025, 7)))));
      await _oeffne(tester);
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      expect(find.text('Geteilte Einträge'), findsNothing);
      expect(find.text(_warmmieteTitel), findsNothing);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });
  });

  group('Einnahmen unter Ausgaben-Kategorien', () {
    testWidgets('allein sind sie keine Auffälligkeit; der Abschnitt steht vor den geteilten '
        'Einträgen', (tester) async {
      await starteApp(tester);

      await _oeffne(
        tester,
        befunde: [_geteilteWarmmiete(), _einnahmeUnterAusgaben()],
        nachUpdate: true,
      );

      expect(find.text('Alles in Ordnung'), findsOneWidget);
      expect(find.text('Nichts zeigt ins Leere.'), findsOneWidget);
      expect(find.textContaining('Auffälligkeit'), findsNothing);
      expect(find.text(_einleitung), findsOneWidget);
      expect(find.text('1 Buchung vom Typ „Einnahme“ unter „Lebensmittel“'), findsOneWidget);
      expect(find.text('${euro(12.5)} am 03.11.2026.'), findsOneWidget);
      expect(tester.widget<TextButton>(_knopf('Als Erstattung führen …')).onPressed, isNotNull);
      double oben(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(oben('Alles in Ordnung'), lessThan(oben(_erstattungTitel)));
      expect(oben(_erstattungTitel), lessThan(oben(_erstattungErklaerung)));
      expect(
        oben(_erstattungErklaerung),
        lessThan(oben('1 Buchung vom Typ „Einnahme“ unter „Lebensmittel“')),
      );
      expect(
        oben('1 Buchung vom Typ „Einnahme“ unter „Lebensmittel“'),
        lessThan(oben('Geteilte Einträge')),
      );
      final ueberschrift = tester.widget<Text>(find.text(_erstattungTitel));
      final theme = Theme.of(tester.element(find.text(_erstattungTitel)));
      expect(ueberschrift.style?.fontSize, theme.textTheme.titleSmall?.fontSize);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('neben anderen Befunden zählt das Band nur die anderen', (tester) async {
      await starteApp(tester);

      await _oeffne(tester, befunde: [_doppelt('Strom'), _einnahmeUnterAusgaben()]);

      expect(find.text('1 Auffälligkeit gefunden'), findsOneWidget);
      expect(find.text('Alles in Ordnung'), findsNothing);
      expect(
        tester.getTopLeft(find.text('Zwei Verträge heißen „Strom“')).dy,
        lessThan(tester.getTopLeft(find.text(_erstattungTitel)).dy),
      );
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('„Als Erstattung führen …“ fragt nach, sichert und stellt um', (tester) async {
      final sicherung = TestSicherung(datei: '$testDatenordner\\finanzplanung.sqlite');
      final db = await starteApp(
        tester,
        vorbereiten: (db) async {
          await _einnahme(db, 12.5, 3);
          await _einnahme(db, 7.5, 10);
        },
        sicherung: sicherung,
      );
      Future<List<String>> typen() async =>
          [for (final b in (await tester.runAsync(() => db.select(db.buchungen).get()))!) b.typ];

      await _oeffne(tester);
      expect(find.text('2 Buchungen vom Typ „Einnahme“ unter „Lebensmittel“'), findsOneWidget);
      expect(find.text('Zusammen ${euro(20)}, 03.11.2026 bis 10.11.2026.'), findsOneWidget);

      await _tippe(tester, _knopf('Als Erstattung führen …'));
      expect(find.text('Als Erstattung führen?'), findsOneWidget);
      expect(
        find.text('Die 2 Buchungen vom Typ „Einnahme“ unter „Lebensmittel“ über zusammen '
            '${euro(20)} werden Erstattungen. Sie zählen dann nicht mehr als Einnahmen, sondern '
            'mindern die Ausgaben von „Lebensmittel“.\n\n$_eigenesKontoSatz\n\n'
            'Vorher legt die App eine Sicherung an.'),
        findsOneWidget,
      );
      // Ohne archiviertes Jahr kein Band.
      expect(find.byType(Hinweisband), findsNothing);
      final dialog = find.byType(AlertDialog);
      expect(
        tester
            .widgetList<TextButton>(find.descendant(of: dialog, matching: find.byType(TextButton)))
            .map((k) => (k.child! as Text).data),
        ['Abbrechen', 'Als Erstattung führen'],
      );

      // Abbrechen ändert nichts.
      await _tippe(tester, find.descendant(of: dialog, matching: _knopf('Abbrechen')));
      expect(sicherung.aufrufe, isNot(contains('sichere')));
      expect(await typen(), [buchungstypEinnahme, buchungstypEinnahme]);

      await _tippe(tester, _knopf('Als Erstattung führen …'));
      await _tippe(tester, find.descendant(of: dialog, matching: _knopf('Als Erstattung führen')));

      expect(
        find.text('2 Buchungen unter „Lebensmittel“ als Erstattung geführt.'),
        findsOneWidget,
      );
      expect(sicherung.aufrufe, contains('sichere'));
      expect(await typen(), [buchungstypErstattung, buchungstypErstattung]);
      expect(find.text(_erstattungTitel), findsNothing);
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      expect(find.text('Das hat nicht geklappt'), findsNothing);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('liegt die Buchung in einem archivierten Jahr, warnt die Rückfrage davor',
        (tester) async {
      final sicherung = TestSicherung(datei: '$testDatenordner\\finanzplanung.sqlite');
      final db = await starteApp(
        tester,
        vorbereiten: (db) => _einnahme(db, 12.5, 3),
        sicherung: sicherung,
        ueberschreiben: [
          festgehaltenProvider.overrideWithValue((jahre: const [2026], staende: const [])),
        ],
      );

      await _oeffne(tester);
      await _tippe(tester, _knopf('Als Erstattung führen …'));

      expect(
        find.text('Die Buchung vom Typ „Einnahme“ unter „Lebensmittel“ über ${euro(12.5)} wird '
            'eine Erstattung. Sie zählt dann nicht mehr als Einnahme, sondern mindert die '
            'Ausgaben von „Lebensmittel“.\n\n$_eigenesKontoSatz\n\n'
            'Vorher legt die App eine Sicherung an.'),
        findsOneWidget,
      );
      final band = tester.widget<Hinweisband>(find.byType(Hinweisband));
      expect(band.typ, StatusTyp.warnung);
      expect(
        band.text,
        'Das Jahr 2026 ist schon abgeschlossen; seine archivierten Werte rechnet die App nicht '
        'neu. Übernimm die Änderung bei Bedarf im Jahresblatt mit „Aus dem Ist neu berechnen“.',
      );

      await _tippe(
        tester,
        find.descendant(of: find.byType(AlertDialog), matching: _knopf('Als Erstattung führen')),
      );
      expect(find.text('1 Buchung unter „Lebensmittel“ als Erstattung geführt.'), findsOneWidget);
      expect(
        (await tester.runAsync(() => db.select(db.buchungen).getSingle()))!.typ,
        buchungstypErstattung,
      );
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));

      // Ein veralteter Befund: Die Buchung ist schon eine Erstattung.
      await _oeffne(tester, befunde: [_einnahmeUnterAusgaben()]);
      await _tippe(tester, _knopf('Als Erstattung führen …'));
      await _tippe(
        tester,
        find.descendant(of: find.byType(AlertDialog), matching: _knopf('Als Erstattung führen')),
      );
      expect(
        find.text('Nichts umgestellt – unter „Lebensmittel“ steht keine Einnahme mehr.'),
        findsOneWidget,
      );
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('das archivierte Jahr kommt aus der Datenbank und steht in der Rückfrage bereit',
        (tester) async {
      await starteApp(
        tester,
        vorbereiten: (db) async {
          await db.into(db.jahre).insert(JahreCompanion.insert(
                jahr: const Value(2026),
                einnahmen: 52000,
                ausgaben: 48000,
                gesamtvermoegen: 30000,
                schulden: 9000,
              ));
          await _einnahme(db, 12.5, 3);
        },
      );

      // Geöffnet wie vom Nutzer: über die Zeile in den Einstellungen, ohne
      // dass eine andere Seite die archivierten Jahre schon geladen hält.
      await _tippe(tester, find.text('Einstellungen'));
      await _tippe(tester, find.text('Daten prüfen'));
      await _tippe(tester, _knopf('Als Erstattung führen …'));

      final band = tester.widget<Hinweisband>(find.byType(Hinweisband));
      expect(band.typ, StatusTyp.warnung);
      expect(band.text, startsWith('Das Jahr 2026 ist schon abgeschlossen;'));
      await _tippe(
        tester,
        find.descendant(of: find.byType(AlertDialog), matching: _knopf('Abbrechen')),
      );
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('scheitert die Sicherung, wird nichts umgestellt', (tester) async {
      // Ohne Datei legt der Sicherungsdienst der Tests keine Sicherung an.
      final db = await starteApp(tester, vorbereiten: (db) => _einnahme(db, 12.5, 3));

      await _oeffne(tester);
      await _tippe(tester, _knopf('Als Erstattung führen …'));
      await _tippe(
        tester,
        find.descendant(of: find.byType(AlertDialog), matching: _knopf('Als Erstattung führen')),
      );

      expect(find.text('Das hat nicht geklappt'), findsOneWidget);
      expect(
        find.text('Die Sicherung ließ sich nicht anlegen – es wurde nichts umgestellt.'),
        findsOneWidget,
      );
      expect(find.textContaining('als Erstattung geführt'), findsNothing);
      expect(
        (await tester.runAsync(() => db.select(db.buchungen).getSingle()))!.typ,
        buchungstypEinnahme,
      );
      expect(find.text('1 Buchung vom Typ „Einnahme“ unter „Lebensmittel“'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });
  });

  group('Wohnungen, Abrechnungen und Zähler', () {
    /// Der Hauptknopf [text] des Unterdialogs lässt sich drücken.
    bool frei(WidgetTester tester, String text) =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, text)).onPressed != null;

    /// Das positive Band im Dialog trägt [text].
    void meldet(WidgetTester tester, String text) {
      final band = tester.widget<Hinweisband>(
        find.ancestor(of: find.text(text), matching: find.byType(Hinweisband)),
      );
      expect(band.typ, StatusTyp.positiv);
    }

    testWidgets('nach einem Update mit Zählertausch genügt ein Klick', (tester) async {
      final db = await starteApp(
        tester,
        datenpruefung: true,
        vorbereiten: (db) => _getauscht(db, 'Strom'),
      );

      expect(find.byType(DatenpruefungDialog), findsOneWidget);
      expect(find.text(_einleitungNachUpdate), findsOneWidget);
      expect(find.text('1 Auffälligkeit gefunden'), findsOneWidget);
      expect(find.text('Strom: alter Stand nach dem Zählertausch'), findsOneWidget);
      await _tippe(tester, _knopf('Stand bei Beginn 5 statt 1.600 kWh'));

      expect(find.text('Alles in Ordnung'), findsOneWidget);
      meldet(tester, 'Stand bei „Strom“ geändert: 5 kWh.');
      final zaehler = await tester.runAsync(() => db.select(db.zaehler).getSingle());
      expect(zaehler!.standBeiBeginn, 5);
      await beendeApp(tester);
    });

    testWidgets('ist der Stand inzwischen richtig, sagt es der Dialog', (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) => _getauscht(db, 'Strom'));
      await _oeffne(tester);
      await tester.runAsync(
        () => db.update(db.zaehler).write(const ZaehlerCompanion(standBeiBeginn: Value(5))),
      );
      await _tippe(tester, _knopf('Stand bei Beginn 5 statt 1.600 kWh'));
      meldet(tester, 'Nichts geändert – der Stand passt inzwischen.');
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ohne Wohnung erst anlegen, dann zuordnen', (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await db.delete(db.objekte).go();
        for (final name in ['Strom', 'Gas']) {
          await db.into(db.zaehler).insert(ZaehlerCompanion.insert(name: name, medium: name));
        }
      });
      await _oeffne(tester);

      expect(find.text('Keine Wohnung vorhanden'), findsOneWidget);
      expect(find.text('2 Zähler ohne Wohnung'), findsOneWidget);
      // Zur Wahl steht noch keine.
      expect(_kartenknoepfe(tester), ['Wohnung anlegen']);
      await _tippe(tester, _knopf('Wohnung anlegen'));
      meldet(tester, 'Wohnung angelegt.');

      await _tippe(tester, _knopf('Zuordnen …'));
      expect(find.text('Wohnung zuordnen'), findsOneWidget);
      expect(
        find.text('Alle hier genannten Einträge gehören danach zu der gewählten Wohnung.'),
        findsOneWidget,
      );
      expect(_auswahl(tester), ['Wohnung']);
      expect(_zusaetze(tester), ['']);
      expect(frei(tester, 'Zuordnen'), isTrue);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Zuordnen'));
      meldet(tester, '2 Zähler „Wohnung“ zugeordnet.');
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      final wohnung = await tester.runAsync(() => ersteWohnung(db));
      final zaehler = await tester.runAsync(() => db.select(db.zaehler).get());
      expect({for (final z in zaehler!) z.objektId}, {wohnung});
      await beendeApp(tester);
    });

    testWidgets('von mehreren hauptsächlich bewohnten ist die geltende vorgewählt',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await db.update(db.objekte).write(ObjekteCompanion(beendetAm: Value(_tag(1, 31))));
        await _wohnung(db, 'Wohnung Lindenstraße', haupt: true, selbstBewohnt: false);
        await _wohnung(db, 'Ferienhaus', haupt: true);
        await _wohnung(db, 'Haus');
      });
      await _oeffne(tester);
      expect(find.text('3 Wohnungen gelten als hauptsächlich bewohnt'), findsOneWidget);

      await _tippe(tester, _knopf('Festlegen …'));
      expect(find.text('Hauptsächlich bewohnte Wohnung'), findsOneWidget);
      expect(
        find.text('Bei den übrigen fällt die Angabe weg. Sonst ändert sich an ihnen nichts.'),
        findsOneWidget,
      );
      expect(_auswahl(tester), ['Wohnung', 'Wohnung Lindenstraße', 'Ferienhaus']);
      expect(_zusaetze(tester), ['beendet', 'nicht selbst bewohnt', '']);
      expect(_gewaehlt(tester), 3);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Festlegen'));
      meldet(tester, '„Ferienhaus“ gilt jetzt als hauptsächlich bewohnt.');
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      final wohnungen = await tester.runAsync(() => db.select(db.objekte).get());
      expect([for (final w in wohnungen!) if (w.hauptwohnung) w.name], ['Ferienhaus']);
      await beendeApp(tester);
    });

    testWidgets('gilt keine der genannten, ist auch keine vorgewählt', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await db.update(db.objekte).write(ObjekteCompanion(beendetAm: Value(_tag(1, 31))));
        await _wohnung(db, 'Ferienhaus', haupt: true, selbstBewohnt: false);
      });
      await _oeffne(tester);
      await _tippe(tester, _knopf('Festlegen …'));
      expect(_gewaehlt(tester), isNull);
      expect(frei(tester, 'Festlegen'), isFalse);
      // Mit der Tastatur wählen und wieder heraus: Escape schließt nur die Auswahl.
      await _tippe(tester, find.text('Ferienhaus').last);
      expect(frei(tester, 'Festlegen'), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Hauptsächlich bewohnte Wohnung'), findsNothing);
      expect(find.text('2 Wohnungen gelten als hauptsächlich bewohnt'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(DatenpruefungDialog), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('Kostenarten bekommen eine Abrechnung oder gehen nach Rückfrage', (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await _abrechnung(db, 2, jahr: 2024);
        await _abrechnung(db, 3);
        await _abrechnung(db, 4, jahr: 2024, art: 'heizkosten');
        await db.into(db.nebenkosteneckdaten).insert(NebenkosteneckdatenCompanion.insert(
              id: const Value(5),
              abrechnungNr: const Value(5),
              objektId: const Value(1),
            ));
        await _kostenart(db, 'Grundsteuer', 9);
        for (final name in ['Hausreinigung', 'Hauswart']) {
          await _kostenart(db, name, 7);
        }
      });
      await _oeffne(tester);
      expect(find.text('2 Kostenarten ohne Abrechnung'), findsOneWidget);
      expect(_kartenknoepfe(tester), ['Zuordnen …', 'Löschen', 'Zuordnen …', 'Löschen']);

      await _tippe(tester, _knopf('Zuordnen …').last);
      expect(find.text('Abrechnung zuordnen'), findsOneWidget);
      expect(
        find.text('Die Kostenarten zählen danach im Ergebnis dieser Abrechnung mit.'),
        findsOneWidget,
      );
      // Das jüngste Ende zuerst, ohne Zeitraum zuletzt.
      expect(_auswahl(tester), [
        'Betriebskosten 2025',
        'Betriebskosten 2024',
        'Heizkosten 2024',
        'Betriebs- und Heizkosten ohne Zeitraum',
      ]);
      expect(_gewaehlt(tester), isNull);
      expect(frei(tester, 'Zuordnen'), isFalse);
      await _tippe(tester, find.text('Heizkosten 2024'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Zuordnen'));
      meldet(tester, '1 Kostenart „Heizkosten 2024“ zugeordnet.');

      await _tippe(tester, _knopf('Löschen'));
      expect(find.text('Kostenarten löschen?'), findsOneWidget);
      expect(
        find.text('2 Kostenarten ohne Abrechnung werden gelöscht. '
            'Das lässt sich nicht rückgängig machen.'),
        findsOneWidget,
      );
      await _tippe(tester, _knopf('Abbrechen'));
      expect(find.text('2 Kostenarten ohne Abrechnung'), findsOneWidget);
      await _tippe(tester, _knopf('Löschen'));
      await _tippe(tester, _knopf('Löschen').last);
      meldet(tester, '2 Kostenarten gelöscht.');
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      final uebrig = await tester.runAsync(() => db.select(db.nebenkostenpositionen).get());
      expect(uebrig!.map((p) => (p.kostenart, p.eckdatenId)), [('Grundsteuer', 4)]);
      await beendeApp(tester);
    });

    testWidgets('eine einzelne Kostenart; ohne Abrechnung lässt sie sich nur löschen',
        (tester) async {
      await starteApp(tester, vorbereiten: (db) => _kostenart(db, 'Grundsteuer', 9));
      await _oeffne(tester);
      expect(_kartenknoepfe(tester), ['Löschen']);
      await _tippe(tester, _knopf('Löschen'));
      expect(find.text('Kostenart löschen?'), findsOneWidget);
      expect(
        find.text('1 Kostenart ohne Abrechnung wird gelöscht. '
            'Das lässt sich nicht rückgängig machen.'),
        findsOneWidget,
      );
      await _tippe(tester, _knopf('Löschen').last);
      meldet(tester, '1 Kostenart gelöscht.');
      await beendeApp(tester);
    });

    testWidgets('Steuerbelege trennen, ohne Rückfrage', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _abrechnung(db, 1);
        await _abrechnung(db, 2, jahr: 2026, nummer: 1);
      });
      await _oeffne(tester);
      await _tippe(tester, _knopf('Trennen'));
      meldet(tester, 'Steuerbelege getrennt.');
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('scheitert das Schreiben, steht im Band nur die erste Zeile des Fehlers',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await _abrechnung(db, 1);
        await _abrechnung(db, 2, jahr: 2026, nummer: 1);
      });
      final tabelle = db.nebenkosteneckdaten.actualTableName;
      Future<List<String>> zeilen() async => (await tester.runAsync(() async => [
            for (final z in await db.customSelect('SELECT * FROM $tabelle ORDER BY id').get())
              '${z.data}',
          ]))!;
      final vorher = await zeilen();
      await tester.runAsync(() => db.customStatement(
          'CREATE TRIGGER stoerung BEFORE UPDATE ON $tabelle '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END"));

      await _oeffne(tester);
      await _tippe(tester, _knopf('Trennen'));
      expect(find.text('Das hat nicht geklappt'), findsOneWidget);
      final band = find.descendant(
        of: find.byType(DatenpruefungDialog),
        matching: find.textContaining('gestört'),
      );
      expect(band, findsOneWidget);
      final text = tester.widget<Text>(band).data!;
      expect(text, isNot(contains('\n')));
      expect(text, startsWith('SqliteException('));
      for (final verraeterisch in ['Causing statement', 'parameters', tabelle]) {
        expect(find.textContaining(verraeterisch), findsNothing, reason: verraeterisch);
      }
      expect(await zeilen(), vorher);

      await tester.runAsync(() => db.customStatement('DROP TRIGGER stoerung'));
      await _tippe(tester, _knopf('Trennen'));
      expect(find.text('Das hat nicht geklappt'), findsNothing);
      meldet(tester, 'Steuerbelege getrennt.');
      expect(await zeilen(), isNot(vorher));
      await beendeApp(tester);
    });

    testWidgets('sind die Steuerbelege nicht eindeutig, steht nur der Rat da', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _abrechnung(db, 1, festgehalten: true);
        await _abrechnung(db, 2, jahr: 2026, nummer: 1, festgehalten: true);
        await db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
              datum: _tag(11, 20),
              beschreibung: 'Hausreinigung',
              steuerkategorie: 'Haushaltsnah',
              betrag: 40,
              herkunft: const Value('nebenkosten'),
              nebenkostenNr: const Value(1),
            ));
      });
      await _oeffne(tester);
      expect(find.text('2 Abrechnungen teilen sich ihre Steuerbelege'), findsOneWidget);
      expect(find.textContaining('Löse das Festhalten an diesen Abrechnungen'), findsOneWidget);
      expect(_kartenknoepfe(tester), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('zwei gleiche Berichtigungen sind in der Auswahl zu unterscheiden',
        (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _abrechnung(db, 1, ergebnis: -300);
        await _abrechnung(db, 2, berichtigt: 1, ergebnis: -90, zugang: DateTime.utc(2027, 2, 3));
        await _abrechnung(db, 3, berichtigt: 1);
        await _abrechnung(db, 4, berichtigt: 1);
      });
      await _oeffne(tester);
      expect(find.text('3 Abrechnungen berichtigen dieselbe'), findsOneWidget);

      await _tippe(tester, _knopf('Festlegen …'));
      expect(find.text('Welche Abrechnung gilt?'), findsOneWidget);
      expect(
        find.text('Nur die gewählte zählt danach. Die übrigen bleiben als ersetzte Abrechnungen '
            'stehen.'),
        findsOneWidget,
      );
      expect(_auswahl(tester).toSet(), {'Betriebskosten 2025'});
      expect(_zusaetze(tester), [
        'Zugang 03.02.2027 · laut Abrechnung Nachzahlung 90,00\u00a0€',
        'ohne Zugang und Betrag',
        'ohne Zugang und Betrag · als\u00a02.\u00a0angelegt',
      ]);
      expect(frei(tester, 'Festlegen'), isFalse);
      await _tippe(tester, find.text(_zusaetze(tester).last));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Festlegen'));
      meldet(tester, 'Festgelegt: „Betriebskosten 2025“.');
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('im Kreis wird die ursprüngliche festgelegt, sonst der Verweis entfernt',
        (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _abrechnung(db, 1, berichtigt: 2);
        await _abrechnung(db, 2, berichtigt: 1, art: 'heizkosten');
        await _abrechnung(db, 3, jahr: 2026, berichtigt: 77);
      });
      await _oeffne(tester);
      // Erst der Verweis ins Leere, dann der Kreis.
      expect(_kartenknoepfe(tester), ['Verweis entfernen', 'Festlegen …']);
      await _tippe(tester, _knopf('Verweis entfernen'));
      meldet(tester, 'Verweis entfernt.');

      await _tippe(tester, _knopf('Festlegen …'));
      expect(find.text('Welche ist die ursprüngliche?'), findsOneWidget);
      expect(
        find.text('Die gewählte gilt danach nicht mehr als Berichtigung.'),
        findsOneWidget,
      );
      expect(_auswahl(tester), ['Betriebskosten 2025', 'Heizkosten 2025']);
      expect(_gewaehlt(tester), isNull);
      await _tippe(tester, find.text('Heizkosten 2025'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Festlegen'));
      meldet(tester, 'Festgelegt: „Heizkosten 2025“.');
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ab zwei Wohnungen steht die Wohnung in Karte, Auswahl und Meldung',
        (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        final haus = await _wohnung(db, 'Ferienhaus');
        await _getauscht(db, 'Strom', wohnung: haus);
        await _abrechnung(db, 1);
        await _abrechnung(db, 2, wohnung: haus, berichtigt: 3);
        await _abrechnung(db, 3, wohnung: haus, berichtigt: 2, art: 'heizkosten');
        await _abrechnung(db, 4, jahr: 2024, wohnung: null);
      });
      await _oeffne(tester);

      expect(find.text('Strom · Ferienhaus: alter Stand nach dem Zählertausch'), findsOneWidget);
      expect(
        find.textContaining('„Betriebskosten 2025 · Ferienhaus“ und „Heizkosten 2025 · '
            'Ferienhaus“: Jede nennt'),
        findsOneWidget,
      );
      expect(find.textContaining('„Betriebskosten 2024“ gehört zu keiner Wohnung'), findsOneWidget);

      await _tippe(tester, _knopf('Stand bei Beginn 5 statt 1.600 kWh'));
      meldet(tester, 'Stand bei „Strom · Ferienhaus“ geändert: 5 kWh.');
      await _tippe(tester, _knopf('Festlegen …'));
      expect(_auswahl(tester), [
        'Betriebskosten 2025 · Ferienhaus',
        'Heizkosten 2025 · Ferienhaus',
      ]);
      await _tippe(tester, find.text('Betriebskosten 2025 · Ferienhaus'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Festlegen'));
      meldet(tester, 'Festgelegt: „Betriebskosten 2025 · Ferienhaus“.');

      // Bei mehreren Wohnungen ist keine vorgewählt.
      await _tippe(tester, _knopf('Zuordnen …'));
      expect(_auswahl(tester), ['Wohnung', 'Ferienhaus']);
      expect(_gewaehlt(tester), isNull);
      expect(frei(tester, 'Zuordnen'), isFalse);
      await _tippe(tester, find.text('Ferienhaus'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Zuordnen'));
      meldet(tester, '1 Abrechnung „Ferienhaus“ zugeordnet.');
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ist das Ziel verschwunden, sagt es das rote Band', (tester) async {
      await starteApp(
        tester,
        vorbereiten: (db) async {
          await _abrechnung(db, 2, wohnung: null);
          await _kostenart(db, 'Grundsteuer', 9);
        },
        ueberschreiben: [
          datenpruefungRepositoryProvider
              .overrideWith((ref) => _ZielVerschwunden(ref.watch(datenbankProvider))),
        ],
      );
      await _oeffne(tester);
      await _tippe(tester, _knopf('Zuordnen …').first);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Zuordnen'));
      expect(find.text('Das hat nicht geklappt'), findsOneWidget);
      expect(
        find.text('Diese Wohnung gibt es nicht mehr. Es wurde nichts zugeordnet.'),
        findsOneWidget,
      );
      await _tippe(tester, _knopf('Zuordnen …').last);
      await _tippe(tester, find.text('Betriebskosten 2025'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Zuordnen'));
      expect(
        find.text('Diese Abrechnung gibt es nicht mehr. Es wurde nichts zugeordnet.'),
        findsOneWidget,
      );
      await beendeApp(tester);
    });

    testWidgets('ist inzwischen alles behoben, meldet der Dialog, dass nichts zu tun war',
        (tester) async {
      Future<void> geht(Future<void> Function(AppDatenbank db) vorbereiten,
          List<(String knopf, String? wahl, String? unten, String meldung)> schritte) async {
        await starteApp(tester, vorbereiten: vorbereiten, ueberschreiben: [
          datenpruefungRepositoryProvider
              .overrideWith((ref) => _SchonBehoben(ref.watch(datenbankProvider))),
        ]);
        await _oeffne(tester);
        for (final (knopf, wahl, unten, meldung) in schritte) {
          await _tippe(tester, _knopf(knopf).first);
          if (wahl != null) await _tippe(tester, find.byType(RadioListTile<int>).first);
          if (unten != null) {
            await _tippe(
              tester,
              wahl == null ? _knopf(unten).last : find.widgetWithText(FilledButton, unten),
            );
          }
          meldet(tester, meldung);
        }
        await beendeApp(tester);
      }

      await geht((db) => db.delete(db.objekte).go(), [
        ('Wohnung anlegen', null, null, 'Nichts angelegt – es gibt schon eine Wohnung.'),
      ]);
      await geht((db) async => _wohnung(db, 'Ferienhaus', haupt: true), [
        (
          'Festlegen …',
          'Wohnung',
          'Festlegen',
          'Nichts festgelegt – es gilt nur noch eine Wohnung als hauptsächlich bewohnt.',
        ),
      ]);
      await geht((db) => _abrechnung(db, 1, wohnung: null), [
        (
          'Zuordnen …',
          'Wohnung',
          'Zuordnen',
          'Nichts zugeordnet – die Einträge haben wieder eine Wohnung.',
        ),
      ]);
      await geht((db) async {
        await _abrechnung(db, 1);
        await _kostenart(db, 'Grundsteuer', 9);
      }, [
        (
          'Zuordnen …',
          'Betriebskosten 2025',
          'Zuordnen',
          'Nichts zugeordnet – die Kostenarten haben wieder eine Abrechnung.',
        ),
        (
          'Löschen',
          null,
          'Löschen',
          'Nichts gelöscht – die Kostenarten haben wieder eine Abrechnung.',
        ),
      ]);
      await geht((db) async {
        await _abrechnung(db, 1);
        await _abrechnung(db, 2, nummer: 1, berichtigt: 77, jahr: 2026);
        await _abrechnung(db, 3, berichtigt: 1);
        await _abrechnung(db, 4, berichtigt: 1);
      }, [
        (
          'Trennen',
          null,
          null,
          'Nichts getrennt – die Angaben haben sich inzwischen geändert.',
        ),
        (
          'Verweis entfernen',
          null,
          null,
          'Nichts entfernt – den Verweis gibt es nicht mehr.',
        ),
        (
          'Festlegen …',
          'Betriebskosten 2025',
          'Festlegen',
          'Nichts festgelegt – die Angaben haben sich inzwischen geändert.',
        ),
      ]);
      // Im Kreis steht dieselbe Meldung an der Wahl der ursprünglichen.
      await geht((db) async {
        await _abrechnung(db, 1, berichtigt: 2);
        await _abrechnung(db, 2, berichtigt: 1);
      }, [
        (
          'Festlegen …',
          'Betriebskosten 2025',
          'Festlegen',
          'Nichts festgelegt – die Angaben haben sich inzwischen geändert.',
        ),
      ]);
    });

    testWidgets('lässt sich der Bestand nicht lesen, bleibt, was keine Wahl braucht',
        (tester) async {
      await starteApp(
        tester,
        vorbereiten: (db) async {
          await _abrechnung(db, 1, wohnung: null, berichtigt: 1);
          await _kostenart(db, 'Grundsteuer', 9);
        },
        ueberschreiben: [
          datenpruefungRepositoryProvider
              .overrideWith((ref) => _ScheiterndesLaden(ref.watch(datenbankProvider))),
        ],
      );
      await _oeffne(tester);
      expect(_kartenknoepfe(tester), ['Löschen', 'Verweis entfernen']);
      await beendeApp(tester);
    });

    testWidgets('alle Karten mit langen Namen passen ins kleinste Fenster', (tester) async {
      const lang = 'Ferienwohnung Müritz mit Bootssteg und Gartenhaus';
      await starteApp(tester, vorbereiten: (db) async {
        final haus = await _wohnung(db, lang, haupt: true);
        await _getauscht(db, 'Strom Einliegerwohnung mit Wärmepumpe', wohnung: haus);
        await db.into(db.zaehler).insert(ZaehlerCompanion.insert(name: lang, medium: 'Gas'));
        await _abrechnung(db, 1, wohnung: haus, art: 'beides');
        for (final id in [2, 3]) {
          await _abrechnung(db, id, wohnung: haus, art: 'beides', nummer: 1, berichtigt: 1);
        }
        await _kostenart(db, 'Betriebskosten für den gemeinschaftlichen Bootssteg', 9);
      });
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      await _oeffne(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('6 Auffälligkeiten gefunden'), findsOneWidget);
      expect(
        _kartenknoepfe(tester),
        [
          'Festlegen …',
          'Zuordnen …',
          'Zuordnen …',
          'Löschen',
          'Trennen',
          'Festlegen …',
          'Stand bei Beginn 5 statt 1.600 kWh',
        ],
      );
      final schliessen = find.widgetWithText(FilledButton, 'Schließen');
      expect(schliessen.hitTestable(), findsOneWidget);
      await _tippe(tester, _knopf('Festlegen …').last);
      expect(tester.takeException(), isNull);
      expect(find.widgetWithText(FilledButton, 'Festlegen').hitTestable(), findsOneWidget);
      await _tippe(tester, _knopf('Abbrechen'));
      // Die letzte Karte ist zu erreichen, „Schließen“ bleibt stehen.
      final stand = _knopf('Stand bei Beginn 5 statt 1.600 kWh');
      await tester.ensureVisible(stand);
      await tester.pumpAndSettle();
      expect(stand.hitTestable(), findsOneWidget);
      await _tippe(tester, schliessen);
      expect(find.byType(DatenpruefungDialog), findsNothing);
      await beendeApp(tester);
    });

    group('Texte', () {
      Befund befund(
        Befundart art,
        List<String> namen, {
        String bezug = '',
        Set<Abhilfe> abhilfen = const {},
        String? urspruengliche,
      }) =>
          Befund(
            art: art,
            bezug: bezug,
            urspruengliche: urspruengliche,
            zeilen: [
              for (final (i, name) in namen.indexed)
                Befundzeile(tabelle: '', kennung: '${i + 1}', bezeichnung: name),
            ],
            abhilfen: abhilfen,
          );
      void heisst(Befund b, String titel, String erklaerung) =>
          expect(befundText(b), (titel: titel, erklaerung: erklaerung));

      test('zu den Wohnungen', () {
        heisst(
          befund(Befundart.wohnungUngueltig, const []),
          'Keine Wohnung vorhanden',
          'Zähler und Abrechnungen gehören zu einer Wohnung oder einem Haus. Die App legt eine '
              'an; Name und Angaben änderst du danach unter „Zähler & Nebenkosten“.',
        );
        heisst(
          befund(Befundart.wohnungUngueltig, ['Wohnung', 'Ferienhaus']),
          '2 Wohnungen gelten als hauptsächlich bewohnt',
          '„Wohnung“ und „Ferienhaus“. Das kann nur eine sein; ohne deine Wahl ist offen, welche '
              'gemeint ist.',
        );
        Befund fehlt(String tabelle, List<String> namen) =>
            befund(Befundart.wohnungFehlt, namen, bezug: tabelle);
        heisst(
          fehlt(Prueftabelle.zaehler, ['Strom']),
          '1 Zähler ohne Wohnung',
          '„Strom“ gehört zu keiner Wohnung und fehlt, sobald du eine Wohnung auswählst.',
        );
        heisst(
          fehlt(Prueftabelle.zaehler, ['Strom', 'Gas', 'Wasser']),
          '3 Zähler ohne Wohnung',
          '„Strom“, „Gas“ und „Wasser“ gehören zu keiner Wohnung und fehlen, sobald du eine '
              'Wohnung auswählst.',
        );
        heisst(
          fehlt(Prueftabelle.nebenkosteneckdaten, ['Betriebskosten 2025']),
          '1 Abrechnung ohne Wohnung',
          '„Betriebskosten 2025“ gehört zu keiner Wohnung und fehlt, sobald du eine Wohnung '
              'auswählst.',
        );
        heisst(
          fehlt(Prueftabelle.nebenkosteneckdaten, ['Betriebskosten 2025', 'Heizkosten 2025']),
          '2 Abrechnungen ohne Wohnung',
          '„Betriebskosten 2025“ und „Heizkosten 2025“ gehören zu keiner Wohnung und fehlen, '
              'sobald du eine Wohnung auswählst.',
        );
      });

      test('zu den Kostenarten; ab vier Namen steht nur noch die Zahl', () {
        heisst(
          befund(Befundart.positionOhneAbrechnung, ['Grundsteuer']),
          '1 Kostenart ohne Abrechnung',
          '„Grundsteuer“ zählt in keinem Ergebnis, weil die Abrechnung dazu fehlt.',
        );
        heisst(
          befund(Befundart.positionOhneAbrechnung,
              ['Grundsteuer', 'Hausreinigung', 'Hauswart', 'Aufzug']),
          '4 Kostenarten ohne Abrechnung',
          '„Grundsteuer“, „Hausreinigung“, „Hauswart“ und 1 weitere zählen in keinem Ergebnis, '
              'weil die Abrechnung dazu fehlt.',
        );
      });

      test('zu geteilten Steuerbelegen', () {
        Befund geteilt(List<String> namen, {bool trennbar = true}) => befund(
              Befundart.steuernummerDoppelt,
              namen,
              bezug: '1',
              abhilfen: {if (trennbar) Abhilfe.trennen},
            );
        heisst(
          geteilt(['Betriebskosten 2025', 'Betriebskosten 2026']),
          '2 Abrechnungen teilen sich ihre Steuerbelege',
          '„Betriebskosten 2025“ und „Betriebskosten 2026“ sind für die §\u00a035a-Belege nicht zu '
              'unterscheiden. Beträge können fehlen oder doppelt zählen. Nach dem Trennen hat '
              'jede ihre eigenen; die Belege selbst bleiben, wie sie sind.',
        );
        heisst(
          geteilt(['Betriebskosten 2025', 'Betriebskosten 2026'], trennbar: false),
          '2 Abrechnungen teilen sich ihre Steuerbelege',
          '„Betriebskosten 2025“ und „Betriebskosten 2026“ sind für die §\u00a035a-Belege nicht zu '
              'unterscheiden, und die App kann die Belege nicht sicher zuordnen. Beträge können '
              'fehlen oder doppelt zählen. Löse das Festhalten an diesen Abrechnungen, prüf hier '
              'noch einmal und halte sie danach neu fest.',
        );
        String anfang(List<String> namen) =>
            befundText(geteilt(namen)).erklaerung.split(' für die').first;
        const name = 'Betriebskosten 2025';
        expect(anfang(List.filled(2, name)), 'Zweimal „$name“ ist');
        expect(anfang(List.filled(3, name)), 'Dreimal „$name“ ist');
        expect(anfang(List.filled(4, name)), 'Viermal „$name“ ist');
        expect(anfang(List.filled(5, name)), '5-mal „$name“ ist');
        expect(anfang(['Heizkosten 2025', name, name]),
            '„Heizkosten 2025“ und zweimal „$name“ sind');
      });

      test('zu den Berichtigungen', () {
        Befund berichtigt(String lage, List<String> namen, {String? urspruengliche}) => befund(
              Befundart.berichtigungUngueltig,
              namen,
              bezug: lage,
              urspruengliche: urspruengliche,
            );
        heisst(
          berichtigt(Berichtigungslage.mehrfach, ['Betriebskosten 2025', 'Betriebskosten 2025'],
              urspruengliche: 'Betriebskosten 2025'),
          '2 Abrechnungen berichtigen dieselbe',
          'Zu „Betriebskosten 2025“ gibt es mehrere Berichtigungen, und jede davon zählt. Leg '
              'fest, welche gilt.',
        );
        heisst(
          berichtigt(Berichtigungslage.ohneZiel, ['Betriebskosten 2025']),
          'Berichtigte Abrechnung fehlt',
          '„Betriebskosten 2025“ berichtigt eine Abrechnung, die es nicht mehr gibt. Sie zählt '
              'weiter; nur der Verweis geht ins Leere.',
        );
        heisst(
          berichtigt(Berichtigungslage.ring, ['Betriebskosten 2025', 'Heizkosten 2025']),
          '2 Abrechnungen berichtigen sich gegenseitig',
          '„Betriebskosten 2025“ und „Heizkosten 2025“: Jede nennt die andere als ursprüngliche; '
              'welche zählt, ist deshalb nicht sicher. Leg fest, welche die ursprüngliche ist.',
        );
        heisst(
          berichtigt(Berichtigungslage.ring, ['Betriebskosten 2025', 'Betriebskosten 2025']),
          '2 Abrechnungen berichtigen sich gegenseitig',
          'Zweimal „Betriebskosten 2025“: Jede nennt die andere als ursprüngliche; welche zählt, '
              'ist deshalb nicht sicher. Leg fest, welche die ursprüngliche ist.',
        );
        heisst(
          berichtigt(Berichtigungslage.ring,
              ['Betriebskosten 2025', 'Heizkosten 2025', 'Betriebskosten 2026']),
          '3 Abrechnungen berichtigen sich im Kreis',
          '„Betriebskosten 2025“, „Heizkosten 2025“ und „Betriebskosten 2026“: Jede nennt eine '
              'andere als ursprüngliche; welche zählt, ist deshalb nicht sicher. Leg fest, welche '
              'die ursprüngliche ist.',
        );
        heisst(
          berichtigt(Berichtigungslage.ring, ['Betriebskosten 2025']),
          'Eine Abrechnung berichtigt sich selbst',
          '„Betriebskosten 2025“: Der Verweis auf sich selbst hat keine Bedeutung.',
        );
      });

      test('zum Stand nach einem Zählertausch', () {
        Befund tausch(int? abrechnung) => Befund(
              art: Befundart.standNachTausch,
              bezug: 'Strom',
              zeilen: const [],
              abhilfen: const {Abhilfe.standBerichtigen},
              tausch: (
                befund: (
                  zaehlerId: 1,
                  abrechnungId: abrechnung,
                  tauschtag: _tag(12, 31),
                  bisher: 1600,
                  richtig: 5,
                ),
                beginn: DateTime.utc(2027),
                einheit: 'kWh',
              ),
            );
        heisst(
          tausch(null),
          'Strom: alter Stand nach dem Zählertausch',
          'Am 31.12.2026 wurde der Zähler getauscht. Das Abrechnungsjahr ab 01.01.2027 beginnt '
              'aber mit dem Stand des alten Zählers; Verbrauch und Kosten stimmen deshalb nicht.',
        );
        heisst(
          tausch(4),
          'Strom: alter Anfangsstand nach dem Zählertausch',
          'Am 31.12.2026 wurde der Zähler getauscht. Die Abrechnung ab 01.01.2027 beginnt aber '
              'mit dem Stand des alten Zählers; Verbrauch und nachgerechneter Betrag stimmen '
              'deshalb nicht. Eingetragene Beträge bleiben.',
        );
      });
    });

    testWidgets('der Knopf zur Folgeabrechnung nennt ihr Feld; ohne Einheit nur die Zahl',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        final id = await _getauscht(db, 'Strom');
        await db.update(db.zaehler).write(const ZaehlerCompanion(
              standBeiBeginn: Value(5),
              einheit: Value(''),
            ));
        await db.into(db.zaehlerabrechnungen).insert(ZaehlerabrechnungenCompanion.insert(
              zaehlerId: id,
              von: DateTime.utc(2027),
              bis: DateTime.utc(2027, 12, 31),
              anfangsstand: 1600,
              endstand: 2000,
            ));
      });
      await _oeffne(tester);
      await _tippe(tester, _knopf('Stand zu Beginn 5 statt 1.600'));
      meldet(tester, 'Stand bei „Strom“ geändert: 5.');
      final a = await tester.runAsync(() => db.select(db.zaehlerabrechnungen).getSingle());
      expect(a!.anfangsstand, 5);
      await beendeApp(tester);
    });
  });

  // Die Karte sagt „zählt in keinem Ergebnis“ und bietet das Löschen an.
  for (final (lage, abrechnungen) in [
    ('ohne jede Abrechnung', <int>[]),
    ('mit der ersten', [1]),
    ('nur mit einer späteren', [2]),
  ]) {
    test('gemeldet wird genau die Kostenart, die nirgends mitzählt: $lage', () async {
      final db = AppDatenbank(NativeDatabase.memory(), uhr: () => DateTime(2026, 12, 3, 8));
      addTearDown(db.close);
      for (final id in abrechnungen) {
        await _abrechnung(db, id);
      }
      await _kostenart(db, 'Müll', null);
      await _kostenart(db, 'Grundsteuer', 1);
      await _kostenart(db, 'Hauswart', 9);

      final container = ProviderContainer(overrides: [
        datenbankProvider.overrideWithValue(db),
        stichtagProvider.overrideWithValue(_tag(12, 3)),
      ]);
      addTearDown(container.dispose);
      container.listen(nebenkostenuebersichtProvider, (_, _) {});
      while (container.read(nebenkostenuebersichtProvider).isLoading) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      final gerechnet = {
        for (final a in container.read(nebenkostenuebersichtProvider).requireValue.lesbare)
          for (final p in a.positionen) p.kostenart,
      };
      final gemeldet = {
        for (final b in await DatenpruefungRepository(db).pruefe())
          if (b.art == Befundart.positionOhneAbrechnung)
            for (final z in b.zeilen) z.bezeichnung,
      };
      expect(gerechnet, {'Müll', 'Grundsteuer'});
      expect(gemeldet, {'Hauswart'});
    });
  }

  group('befundText', () {
    Befund zahlungen(Befundart art, String bezug, List<(DateTime, double)> zeilen) => Befund(
          art: art,
          bezug: bezug,
          kredit: art == Befundart.zahlungsartUnbekannt ? null : art == Befundart.zahlungOhneKredit,
          zeilen: [
            for (final (i, (datum, betrag)) in zeilen.indexed)
              _zeile(Prueftabelle.zahlungen, kennung: '${i + 1}', datum: datum, betrag: betrag),
          ],
          abhilfen: const {Abhilfe.zuordnen, Abhilfe.loeschen},
        );

    Befund kategorie(String name, List<String> tabellen, {bool einnahmen = false}) => Befund(
          art: Befundart.kategorieFehlt,
          bezug: name,
          einnahmen: einnahmen,
          zeilen: [for (final t in tabellen) _zeile(t)],
          abhilfen: const {Abhilfe.wiederAnlegen, Abhilfe.zuordnen},
        );

    Befund unterzeilen(String tabelle, int anzahl) => Befund(
          art: Befundart.unterzeileOhneHaupteintrag,
          bezug: tabelle,
          zeilen: [for (var i = 1; i <= anzahl; i++) _zeile(tabelle, kennung: '$i')],
          abhilfen: const {Abhilfe.loeschen},
        );

    test('Zahlungen: Einzahl, Mehrzahl, ein Tag, kein Tag', () {
      expect(
        befundText(zahlungen(Befundart.zahlungOhneVertrag, 'Strom alt', [(_tag(1, 15), 49)])),
        (
          titel: '1 Zahlung auf den Vertrag „Strom alt“',
          erklaerung: 'Den Vertrag gibt es nicht – im Budget fehlt diese Zahlung. '
              '${euro(49)} am 15.01.2026.',
        ),
      );
      expect(
        befundText(zahlungen(
          Befundart.zahlungOhneKredit,
          'Altkredit',
          [(_tag(3, 1), 250), (_tag(1, 1), 250.5)],
        )),
        (
          titel: '2 Zahlungen auf den Kredit „Altkredit“',
          erklaerung: 'Den Kredit gibt es nicht – beim Budget zählen sie weiter unter '
              '„Kreditraten“, bei den Krediten fehlen sie. '
              'Zusammen ${euro(500.5)}, 01.01.2026 bis 01.03.2026.',
        ),
      );
      expect(
        befundText(zahlungen(
          Befundart.zahlungsartUnbekannt,
          'Dauerauftrag',
          [(_tag(4, 1), 10), (_tag(4, 1), 20)],
        )),
        (
          titel: '2 Zahlungen mit der unbekannten Zahlungsart „Dauerauftrag“',
          erklaerung: 'Sie gehören weder zu einem Vertrag noch zu einem Kredit. '
              'Zusammen ${euro(30)}, alle am 01.04.2026.',
        ),
      );
      expect(
        befundText(zahlungen(Befundart.zahlungsartUnbekannt, '', [(_tag(4, 1), 10)])).erklaerung,
        'Sie gehört weder zu einem Vertrag noch zu einem Kredit. ${euro(10)} am 01.04.2026.',
      );
    });

    test('Kategorien: wer sie trägt, in der Reihenfolge der App', () {
      expect(
        befundText(kategorie('Hobby', [
          Prueftabelle.stichworte,
          Prueftabelle.importzeilen,
          Prueftabelle.importzeilen,
          Prueftabelle.budgets,
          Prueftabelle.buchungen,
          Prueftabelle.vertraege,
          Prueftabelle.vertraege,
          Prueftabelle.ausgaben,
        ])),
        (
          titel: 'Kategorie „Hobby“ steht nicht in der Liste der Ausgaben',
          erklaerung: 'Verwendet von 1 Ausgabe, 2 Verträgen, 1 Buchung, 1 Budget, 1 Stichwort '
              'und 2 Zeilen der Importliste. Die Einträge behalten den Namen, auswählen lässt '
              'er sich nicht mehr.',
        ),
      );
      expect(
        befundText(kategorie('Hobby', [Prueftabelle.einnahmen], einnahmen: true)),
        (
          titel: 'Kategorie „Hobby“ steht nicht in der Liste der Einnahmen',
          erklaerung: 'Verwendet von 1 Einnahme. Der Eintrag behält den Namen, auswählen lässt '
              'er sich nicht mehr.',
        ),
      );
      expect(
        befundText(kategorie(' ', [Prueftabelle.einnahmen, Prueftabelle.einnahmen],
            einnahmen: true)),
        (
          titel: 'Einträge ohne Kategorie bei den Einnahmen',
          erklaerung: 'Bei 2 Einnahmen fehlt die Kategorie.',
        ),
      );
    });

    test('feste Kategorien: wozu die App sie braucht', () {
      Befund fest(String name, {required bool einnahmen}) => Befund(
            art: Befundart.festeKategorieFehlt,
            bezug: name,
            einnahmen: einnahmen,
            zeilen: const [],
            abhilfen: const {Abhilfe.wiederAnlegen},
          );

      expect(
        befundText(fest('Gehalt', einnahmen: true)),
        (
          titel: 'Kategorie „Gehalt“ fehlt in der Liste der Einnahmen',
          erklaerung: 'Szenarien, Zuschüsse und Steuer erkennen sie am Namen.',
        ),
      );
      expect(
        befundText(fest('Versicherungen', einnahmen: false)),
        (
          titel: 'Kategorie „Versicherungen“ fehlt in der Liste der Ausgaben',
          erklaerung: 'Der Versicherungscheck erkennt sie am Namen.',
        ),
      );
    });

    test('Handwahl und doppelte Namen', () {
      Befund handwahl(int anzahl, {required bool kredit}) => Befund(
            art: Befundart.handwahlOhneZiel,
            bezug: 'Alt',
            kredit: kredit,
            zeilen: [for (var i = 1; i <= anzahl; i++) _zeile(Prueftabelle.importzeilen)],
            abhilfen: const {Abhilfe.loeschen},
          );

      expect(
        befundText(handwahl(1, kredit: true)),
        (
          titel: '1 Buchung der Importliste zeigt auf „Alt“',
          erklaerung: 'Den Kredit gibt es nicht; beim Übernehmen schlägt die App selbst etwas vor.',
        ),
      );
      expect(
        befundText(handwahl(3, kredit: false)),
        (
          titel: '3 Buchungen der Importliste zeigen auf „Alt“',
          erklaerung:
              'Den Vertrag gibt es nicht; beim Übernehmen schlägt die App selbst etwas vor.',
        ),
      );
      expect(befundText(_doppelt('Auto', kredit: true)).titel, 'Zwei Kredite heißen „Auto“');
      expect(
        befundText(_doppelt('Strom', anzahl: 3)),
        (
          titel: '3 Verträge heißen „Strom“',
          erklaerung: 'Ihre Zahlungen lassen sich nicht auseinanderhalten. Beim Umbenennen oder '
              'Löschen eines von ihnen gehen alle Zahlungen mit.',
        ),
      );
    });

    test('Zeilen ohne Haupteintrag heißen wie in der App', () {
      expect(
        {
          for (final tabelle in [
            Prueftabelle.zaehlerstaende,
            Prueftabelle.preisstaende,
            Prueftabelle.zaehlergutschriften,
            Prueftabelle.lieferungen,
            Prueftabelle.zaehlerabrechnungen,
            Prueftabelle.preisbestandteile,
            Prueftabelle.einnahmenstaende,
            Prueftabelle.ausgabenstaende,
            Prueftabelle.beitragsaenderungen,
          ])
            befundText(unterzeilen(tabelle, 1)).titel: befundText(unterzeilen(tabelle, 2)).titel,
        },
        {
          '1 Zählerstand ohne Zähler': '2 Zählerstände ohne Zähler',
          '1 Preisstand ohne Zähler': '2 Preisstände ohne Zähler',
          '1 Gutschrift ohne Zähler': '2 Gutschriften ohne Zähler',
          '1 Lieferung ohne Zähler': '2 Lieferungen ohne Zähler',
          '1 Abrechnung ohne Zähler': '2 Abrechnungen ohne Zähler',
          '1 Preisbestandteil ohne Preisstand': '2 Preisbestandteile ohne Preisstand',
          '1 Betragsänderung ohne Einnahme': '2 Betragsänderungen ohne Einnahme',
          '1 Betragsänderung ohne Ausgabe': '2 Betragsänderungen ohne Ausgabe',
          '1 Beitragsänderung ohne Vertrag': '2 Beitragsänderungen ohne Vertrag',
        },
      );
      expect(
        befundText(unterzeilen(Prueftabelle.preisbestandteile, 1)).erklaerung,
        'Der Preisstand wurde gelöscht; in der App ist die Zeile nicht mehr zu sehen.',
      );
      expect(
        befundText(unterzeilen(Prueftabelle.einnahmenstaende, 1)).erklaerung,
        'Die Einnahme wurde gelöscht; in der App ist die Zeile nicht mehr zu sehen.',
      );
      expect(
        befundText(unterzeilen(Prueftabelle.ausgabenstaende, 1)).erklaerung,
        'Die Ausgabe wurde gelöscht; in der App ist die Zeile nicht mehr zu sehen.',
      );
      expect(
        befundText(unterzeilen(Prueftabelle.beitragsaenderungen, 2)).erklaerung,
        'Der Vertrag wurde gelöscht; in der App sind die Zeilen nicht mehr zu sehen.',
      );
      // Eine Tabelle, die der Dialog nicht kennt, nennt er beim Namen.
      expect(
        befundText(unterzeilen('neue_tabelle', 2)),
        (
          titel: '2 Zeilen in „neue_tabelle“ ohne Haupteintrag',
          erklaerung:
              'Der Haupteintrag wurde gelöscht; in der App sind die Zeilen nicht mehr zu sehen.',
        ),
      );
    });

    test('Kategorien: Budgetänderungen tragen sie mit', () {
      expect(
        befundText(kategorie('Hobby', [Prueftabelle.budgetstaende, Prueftabelle.budgets]))
            .erklaerung,
        'Verwendet von 1 Budget und 1 Budgetänderung. Die Einträge behalten den Namen, '
        'auswählen lässt er sich nicht mehr.',
      );
      expect(
        befundText(kategorie('Hobby', [Prueftabelle.budgetstaende, Prueftabelle.budgetstaende]))
            .erklaerung,
        'Verwendet von 2 Budgetänderungen. Die Einträge behalten den Namen, auswählen lässt er '
        'sich nicht mehr.',
      );
    });

    test('unbekannter Buchungstyp und „Umbuchung“ in einer Liste', () {
      Befund unbekannt(List<(DateTime, double)> zeilen) => Befund(
            art: Befundart.buchungstypUnbekannt,
            bezug: 'Bonus',
            zeilen: [
              for (final (i, (datum, betrag)) in zeilen.indexed)
                _zeile(Prueftabelle.buchungen, kennung: '${i + 1}', datum: datum, betrag: betrag),
            ],
            abhilfen: const {},
          );
      expect(
        befundText(unbekannt([(_tag(11, 5), 20)])),
        (
          titel: '1 Buchung mit dem unbekannten Typ „Bonus“',
          erklaerung: 'Sie zählt als Ausgabe. Öffne sie im Haushaltsbuch und wähle einen '
              'bekannten Typ. ${euro(20)} am 05.11.2026.',
        ),
      );
      expect(
        befundText(unbekannt([(_tag(11, 10), 30), (_tag(11, 5), 20)])),
        (
          titel: '2 Buchungen mit dem unbekannten Typ „Bonus“',
          erklaerung: 'Sie zählen als Ausgaben. Öffne sie im Haushaltsbuch und wähle je einen '
              'bekannten Typ. Zusammen ${euro(50)}, 05.11.2026 bis 10.11.2026.',
        ),
      );

      Befund umbuchung({required bool einnahmen}) => Befund(
            art: Befundart.kategorieUmbuchungInListe,
            bezug: 'Umbuchung',
            einnahmen: einnahmen,
            zeilen: const [],
            abhilfen: const {},
          );
      const erklaerung = 'Der Name ist jetzt für Umbuchungen zwischen eigenen Konten vergeben; '
          'im Kontoimport und am Stichwort bedeutet „Umbuchung“ immer eine Umbuchung. Benenne die '
          'Kategorie unter „Einstellungen › Auswahllisten“ um. Ihre Einnahmen, Ausgaben und '
          'Buchungen zählen bis dahin wie bisher.';
      expect(
        befundText(umbuchung(einnahmen: false)),
        (titel: 'Kategorie „Umbuchung“ in der Liste der Ausgaben', erklaerung: erklaerung),
      );
      expect(
        befundText(umbuchung(einnahmen: true)),
        (titel: 'Kategorie „Umbuchung“ in der Liste der Einnahmen', erklaerung: erklaerung),
      );
    });

    test('Stichwörter, die auf einen fehlenden Vertrag oder Kredit zeigen', () {
      Befund stichwort(String bezug, List<String> stichwoerter, {required bool? kredit}) =>
          Befund(
            art: Befundart.stichwortOhneZiel,
            bezug: bezug,
            kredit: kredit,
            zeilen: [
              for (final (i, s) in stichwoerter.indexed)
                Befundzeile(tabelle: Prueftabelle.stichworte, kennung: '$i', bezeichnung: s),
            ],
            abhilfen: const {Abhilfe.loeschen},
          );
      expect(
        befundText(stichwort('Strom alt', ['Abschlag'], kredit: false)),
        (
          titel: '1 Stichwort zeigt auf „Strom alt“',
          erklaerung: 'Den Vertrag gibt es nicht; für Abbuchungen mit „Abschlag“ schlägt die '
              'App selbst etwas vor.',
        ),
      );
      expect(
        befundText(stichwort('Altkredit', ['Rate', 'Tilgung', 'Zins'], kredit: true)),
        (
          titel: '3 Stichwörter zeigen auf „Altkredit“',
          erklaerung: 'Den Kredit gibt es nicht; für Abbuchungen mit „Rate“, „Tilgung“ und '
              '„Zins“ schlägt die App selbst etwas vor.',
        ),
      );
      expect(
        befundText(stichwort('Fitness', ['Studio'], kredit: null)).erklaerung,
        'Ob ein Vertrag oder ein Kredit gemeint ist, hat die App nicht gespeichert; für '
        'Abbuchungen mit „Studio“ schlägt die App selbst etwas vor.',
      );
    });

    test('Einnahmen unter Ausgaben-Kategorien: Betrag und Zeitraum', () {
      expect(
        befundText(_einnahmeUnterAusgaben()),
        (
          titel: '1 Buchung vom Typ „Einnahme“ unter „Lebensmittel“',
          erklaerung: '${euro(12.5)} am 03.11.2026.',
        ),
      );
      final zwei = Befund(
        art: Befundart.einnahmeUnterAusgaben,
        bezug: 'Lebensmittel',
        zeilen: [
          _zeile(Prueftabelle.buchungen, datum: _tag(11, 3), betrag: 12.5),
          _zeile(Prueftabelle.buchungen, kennung: '2', datum: _tag(11, 3), betrag: 7.5),
        ],
        abhilfen: const {Abhilfe.alsErstattung},
      );
      expect(
        befundText(zwei),
        (
          titel: '2 Buchungen vom Typ „Einnahme“ unter „Lebensmittel“',
          erklaerung: 'Zusammen ${euro(20)}, alle am 03.11.2026.',
        ),
      );
    });

    testWidgets('die neuen Befunde: Knöpfe nur, wo sich etwas tun lässt', (tester) async {
      await starteApp(tester);

      await _oeffne(tester, befunde: [
        Befund(
          art: Befundart.buchungstypUnbekannt,
          bezug: 'Bonus',
          zeilen: [_zeile(Prueftabelle.buchungen, datum: _tag(11, 5), betrag: 20)],
          abhilfen: const {},
        ),
        Befund(
          art: Befundart.kategorieUmbuchungInListe,
          bezug: 'Umbuchung',
          einnahmen: false,
          zeilen: const [],
          abhilfen: const {},
        ),
        Befund(
          art: Befundart.stichwortOhneZiel,
          bezug: 'Strom alt',
          kredit: false,
          zeilen: [_zeile(Prueftabelle.stichworte)],
          abhilfen: const {Abhilfe.loeschen},
        ),
        _einnahmeUnterAusgaben(),
      ]);

      expect(find.text('3 Auffälligkeiten gefunden'), findsOneWidget);
      expect(find.text('1 Buchung mit dem unbekannten Typ „Bonus“'), findsOneWidget);
      expect(find.text('Kategorie „Umbuchung“ in der Liste der Ausgaben'), findsOneWidget);
      expect(find.text('1 Stichwort zeigt auf „Strom alt“'), findsOneWidget);
      // Nur Stichwort und Einnahme haben einen Knopf.
      expect(
        tester
            .widgetList<TextButton>(find.descendant(
              of: find.descendant(
                of: find.byType(DatenpruefungDialog),
                matching: find.byType(SingleChildScrollView),
              ),
              matching: find.byType(TextButton),
            ))
            .map((k) => (k.child! as Text).data),
        ['Zuordnung verwerfen', 'Als Erstattung führen …'],
      );
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    test('geteilte Einträge: je Glied der Betrag bis zum Vortag des nächsten', () {
      expect(
        befundText(_geteilteWarmmiete()),
        (titel: _warmmieteTitel, erklaerung: _warmmieteText),
      );
      final zinsen = Befund(
        art: Befundart.postenGeteilt,
        bezug: 'Zinsen',
        einnahmen: true,
        staende: 1,
        zeilen: [
          _zeile(Prueftabelle.einnahmen, datum: DateTime.utc(2025, 3, 15), betrag: 10),
          _zeile(Prueftabelle.einnahmen, kennung: '2', datum: DateTime.utc(2026), betrag: 12),
        ],
        abhilfen: const {Abhilfe.zusammenfuehren},
      );
      expect(befundText(zinsen), (
        titel: '„Zinsen“ steht als 2 Einträge da',
        erklaerung: 'Einnahmen · ${euro(10)} bis 31.12.2025, danach ${euro(12)}. '
            'Zusammengeführt: 1 Eintrag mit 1 Betragsänderung.',
      ));
    });

    test('beschädigte Datei: wenige, gekürzte Meldungen', () {
      expect(
        befundText(befundDateiBeschaedigt(['eins'])),
        (titel: 'Die Prüfung der Datei meldet 1 Fehler', erklaerung: 'eins'),
      );
      final lang = 'x' * 300;
      final text = befundText(befundDateiBeschaedigt([lang, 'zwei', 'drei', 'vier', 'fünf']));
      expect(text.titel, 'Die Prüfung der Datei meldet 5 Fehler');
      expect(text.erklaerung, '${'x' * 240} …\nzwei\ndrei\n… und 2 weitere');
    });
  });

  group('nach einem Update von selbst', () {
    /// Eine Zahlung auf den Vertrag „Strom alt“, den es nicht gibt.
    Future<void> ohneVertrag(AppDatenbank db) async {
      await _zahlung(db, zahlungsartVertrag, 'Strom alt', _tag(11, 15), 49);
    }

    Future<String> marke(WidgetTester tester, AppDatenbank db) async =>
        (await tester.runAsync(() => db.einstellung(Einstellung.datenGeprueftStand)))!;

    ProviderContainer container(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(AppShell)));

    /// Ein Start, der eine Umstellung ohne Kopie meldet – mit „Sicherungen …“.
    Override umgestellt() {
      const bericht = Umstellungsbericht(
        von: 14,
        nach: AppDatenbank.schema,
        ohneKopie: 'Kein Platz',
        pruefung: Pruefergebnis(dateiInOrdnung: true, verglichen: false, abweichungen: []),
      );
      // Wie in der App liefert jeder Start ein eigenes Ergebnis – ein const
      // wäre nach dem Zurückholen dasselbe wie vorher.
      return datenbankstartProvider.overrideWith(
        // ignore: prefer_const_constructors
        (ref) async => Startergebnis(ordner: testDatenordner, bericht: bericht),
      );
    }

    testWidgets('öffnet sich der Dialog, wenn es Befunde gibt, und merkt sich den Stand',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: ohneVertrag, datenpruefung: true);

      expect(find.byType(DatenpruefungDialog), findsOneWidget);
      expect(find.text(_einleitungNachUpdate), findsOneWidget);
      expect(find.text('1 Auffälligkeit gefunden'), findsOneWidget);
      expect(find.text('1 Zahlung auf den Vertrag „Strom alt“'), findsOneWidget);
      // Gemerkt ist die Prüfung schon jetzt: Wer den Dialog schließt, ohne
      // etwas zu beheben, sieht ihn nicht wieder.
      expect(await marke(tester, db), '${AppDatenbank.schema}');
      expect(container(tester).read(startmeldungenProvider), isTrue);

      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      expect(find.byType(DatenpruefungDialog), findsNothing);
      expect(container(tester).read(startmeldungenProvider), isFalse);
      expect(find.text('Dashboard'), findsWidgets);
      await beendeApp(tester);
    });

    testWidgets('ohne Befund bleibt die App still und merkt sich den Stand', (tester) async {
      final db = await starteApp(tester, vorbereiten: ladeMappe, datenpruefung: true);

      expect(find.byType(DatenpruefungDialog), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      expect(await marke(tester, db), '${AppDatenbank.schema}');
      expect(container(tester).read(startmeldungenProvider), isFalse);
      await beendeApp(tester);
    });

    testWidgets('beim zweiten Start kommt der Dialog nicht wieder', (tester) async {
      var db = await starteApp(tester, vorbereiten: ohneVertrag, datenpruefung: true);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));

      // Öffnet die App die Datenbank in derselben Sitzung noch einmal …
      container(tester).invalidate(datenbankstartProvider);
      await tester.pumpAndSettle();
      expect(find.byType(DatenpruefungDialog), findsNothing);
      expect(await marke(tester, db), '${AppDatenbank.schema}');
      await beendeApp(tester);

      // … oder startet sie neu mit der gemerkten Prüfung: Der Befund steht
      // noch da, gemeldet wird er nicht wieder.
      db = await starteApp(
        tester,
        vorbereiten: (db) async {
          await ohneVertrag(db);
          await db.setzeEinstellung(Einstellung.datenGeprueftStand, '${AppDatenbank.schema}');
        },
        datenpruefung: true,
      );
      expect(find.byType(DatenpruefungDialog), findsNothing);
      // Über die Einstellungen bleibt er erreichbar.
      await _tippe(tester, find.text('Einstellungen'));
      await _tippe(tester, find.text('Daten prüfen'));
      expect(find.text('1 Zahlung auf den Vertrag „Strom alt“'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('lässt sich der Bestand nicht lesen, öffnet sich nichts und nichts ist gemerkt',
        (tester) async {
      late _ScheiterndePruefung pruefung;
      final db = await starteApp(
        tester,
        vorbereiten: ohneVertrag,
        datenpruefung: true,
        ueberschreiben: [
          datenpruefungRepositoryProvider.overrideWith(
            (ref) => pruefung = _ScheiterndePruefung(ref.watch(datenbankProvider))
              ..nichtLesbar = 'SqliteException(5): database is locked',
          ),
        ],
      );

      expect(find.byType(Dialog), findsNothing);
      expect(await marke(tester, db), '0');
      expect(container(tester).read(startmeldungenProvider), isFalse);

      // Eine Ausnahme anderer Art ebenso – am Start scheitert die App nicht.
      pruefung
        ..nichtLesbar = null
        ..panne = const _Panne('Datei gesperrt');
      container(tester).invalidate(datenbankstartProvider);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(Dialog), findsNothing);
      expect(await marke(tester, db), '0');
      expect(find.text('Dashboard'), findsWidgets);

      // Beim nächsten Anlauf, der lesen kann, läuft die Prüfung nach.
      pruefung.panne = null;
      container(tester).invalidate(datenbankstartProvider);
      await tester.pumpAndSettle();
      expect(find.byType(DatenpruefungDialog), findsOneWidget);
      expect(await marke(tester, db), '${AppDatenbank.schema}');
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('nur eine Handwahl ohne Ziel: Es öffnet sich nichts, der Stand ist gemerkt',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: _handwahl, datenpruefung: true);

      expect(find.byType(Dialog), findsNothing);
      expect(await marke(tester, db), '${AppDatenbank.schema}');
      await beendeApp(tester);
    });

    testWidgets('nur früher geteilte Einträge: Es öffnet sich nichts, der Stand ist gemerkt',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: _warmmiete, datenpruefung: true);

      expect(find.byType(Dialog), findsNothing);
      expect(await marke(tester, db), '${AppDatenbank.schema}');
      // Über die Einstellungen bleibt das Angebot erreichbar.
      await _tippe(tester, find.text('Einstellungen'));
      await _tippe(tester, find.text('Daten prüfen'));
      expect(find.text(_warmmieteTitel), findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('eine Handwahl ohne Ziel neben einem anderen Befund wird mitgezeigt',
        (tester) async {
      await starteApp(
        tester,
        vorbereiten: (db) async {
          await _handwahl(db);
          await ohneVertrag(db);
        },
        datenpruefung: true,
      );

      expect(find.text('2 Auffälligkeiten gefunden'), findsOneWidget);
      expect(find.text('1 Buchung der Importliste zeigt auf „Strom alt“'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('nur Stichwörter ohne Ziel oder Einnahmen unter Ausgaben-Kategorien: Es '
        'öffnet sich nichts, der Stand ist gemerkt', (tester) async {
      for (final vorbereiten in <Future<void> Function(AppDatenbank)>[
        (db) => _stichwortMitZiel(db, 'Abschlag alt', zahlungsartVertrag, 'Strom alt'),
        (db) => _einnahme(db, 12.5, 3),
        // Auch alle vier zusammen.
        (db) async {
          await _handwahl(db);
          await _stichwortMitZiel(db, 'Abschlag alt', zahlungsartVertrag, 'Strom alt');
          await _einnahme(db, 12.5, 3);
          await _warmmiete(db);
        },
      ]) {
        final db = await starteApp(tester, vorbereiten: vorbereiten, datenpruefung: true);

        expect(find.byType(Dialog), findsNothing);
        expect(await marke(tester, db), '${AppDatenbank.schema}');
        await beendeApp(tester);
      }
    });

    testWidgets('ein unbekannter Buchungstyp oder „Umbuchung“ in einer Liste öffnet den Dialog',
        (tester) async {
      final faelle = <String, Future<void> Function(AppDatenbank)>{
        '1 Buchung mit dem unbekannten Typ „Bonus“': (db) =>
            db.into(db.buchungen).insert(BuchungenCompanion.insert(
                  datum: _tag(11, 5),
                  beschreibung: 'Prämie',
                  kategorie: 'Sonstiges',
                  typ: 'Bonus',
                  betrag: 20,
                )),
        'Kategorie „Umbuchung“ in der Liste der Ausgaben': (db) =>
            db.listenwertAnhaengen(Listen.kategorienAusgaben, 'Umbuchung'),
      };
      for (final MapEntry(key: titel, value: vorbereiten) in faelle.entries) {
        await starteApp(tester, vorbereiten: vorbereiten, datenpruefung: true);

        expect(find.byType(DatenpruefungDialog), findsOneWidget);
        expect(find.text('1 Auffälligkeit gefunden'), findsOneWidget);
        expect(find.text(titel), findsOneWidget);
        await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
        await beendeApp(tester);
      }
    });

    testWidgets('erst der Dialog „umgestellt“, dann die Datenprüfung', (tester) async {
      final db = await starteApp(
        tester,
        vorbereiten: ohneVertrag,
        datenpruefung: true,
        ueberschreiben: [umgestellt()],
      );

      expect(find.byType(UmstellungDialog), findsOneWidget);
      expect(find.byType(DatenpruefungDialog), findsNothing);
      expect(await marke(tester, db), '0');

      await _tippe(tester, find.widgetWithText(FilledButton, 'OK'));
      expect(find.byType(UmstellungDialog), findsNothing);
      expect(find.byType(DatenpruefungDialog), findsOneWidget);
      expect(find.text(_einleitungNachUpdate), findsOneWidget);
      expect(await marke(tester, db), '${AppDatenbank.schema}');

      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      expect(find.byType(Dialog), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('der Hinweis auf ein Update wartet, bis die Datenprüfung geschlossen ist',
        (tester) async {
      const hinweis = 'Version 1.1.0 der App ist verfügbar.';
      final suche = TestAktualisierung(angebot: Veroeffentlichung.ausGithub(githubAntwort())!);
      await starteApp(
        tester,
        vorbereiten: ohneVertrag,
        datenpruefung: true,
        aktualisierung: suche,
        updateablage: Speicherablage(),
        ueberschreiben: [
          installierteVersionProvider.overrideWithValue(const Versionsnummer(1, 0, 0)),
        ],
      );

      // Gesucht hat die App schon – gemeldet wird erst die Datenprüfung.
      expect(suche.suchen, 1);
      expect(find.byType(DatenpruefungDialog), findsOneWidget);
      expect(find.text(hinweis), findsNothing);
      expect(container(tester).read(startmeldungenProvider), isTrue);

      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      expect(container(tester).read(startmeldungenProvider), isFalse);
      expect(find.text(hinweis), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('holt der Nutzer im Dialog „umgestellt“ eine Sicherung zurück, prüft die App '
        'in dieser Sitzung nicht mehr', (tester) async {
      final lauf = _HoltZurueck();
      final db = await starteApp(
        tester,
        vorbereiten: ohneVertrag,
        datenpruefung: true,
        sicherung: TestSicherung(vorhanden: [
          Sicherung(
            pfad: '$testDatenordner\\finanzplanung-sicherung-2026-12-02-195500.sqlite',
            art: Dateiart.sicherung,
            zeitpunkt: DateTime(2026, 12, 2, 19, 55),
            groesse: 204800,
            stand: AppDatenbank.schema,
          ),
        ]),
        ueberschreiben: [
          umgestellt(),
          sicherungslaufProvider.overrideWith(() => lauf),
        ],
      );

      await _tippe(tester, _knopf('Sicherungen …'));
      await _tippe(tester, _knopf('Wiederherstellen …'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Wiederherstellen'));

      expect(lauf.geholt, 1);
      // Beide Dialoge sind zu, und an der Datenbank von vorher prüft die App
      // nichts mehr – auch wenn dort ein Befund steht.
      expect(find.byType(UmstellungDialog), findsNothing);
      expect(find.byType(DatenpruefungDialog), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      expect(await marke(tester, db), '0');
      expect(container(tester).read(startmeldungenProvider), isFalse);
      await beendeApp(tester);
    });

    testWidgets('öffnet die App die Datenbank neu, während die Prüfung läuft, zählt ihr '
        'Ergebnis nicht', (tester) async {
      final weiter = Completer<void>();
      final db = await starteApp(
        tester,
        vorbereiten: ohneVertrag,
        datenpruefung: true,
        ueberschreiben: [
          datenpruefungRepositoryProvider.overrideWith(
            (ref) => _WartendePruefung(ref.watch(datenbankProvider), weiter),
          ),
        ],
      );
      // Die Prüfung läuft still; die App ist schon bedienbar.
      expect(find.byType(Dialog), findsNothing);
      expect(container(tester).read(startmeldungenProvider), isTrue);

      // So endet ein Zurückholen über Einstellungen › Sicherungen.
      container(tester).invalidate(datenbankstartProvider);
      await tester.pumpAndSettle();
      weiter.complete();
      await tester.pumpAndSettle();

      expect(find.byType(DatenpruefungDialog), findsNothing);
      expect(await marke(tester, db), '0');
      expect(container(tester).read(startmeldungenProvider), isFalse);
      await beendeApp(tester);
    });

    testWidgets('die Zeile in den Einstellungen öffnet den Dialog', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _tippe(tester, find.text('Einstellungen'));

      final zeilen = tester.widgetList<Detailzeile>(find.byType(Detailzeile)).toList();
      final pruefen = zeilen.singleWhere((z) => z.titel == 'Daten prüfen');
      expect(pruefen.beschreibung, 'Sucht nach Einträgen, die ins Leere zeigen');
      expect(pruefen.wert, isEmpty);
      // Sie steht als letzte hinter „Sicherungen“.
      expect(zeilen.last, same(pruefen));
      expect(zeilen[zeilen.length - 2].titel, 'Sicherungen');
      expect(zeilen.where((z) => z.letzte), [pruefen]);

      await _tippe(tester, find.text('Daten prüfen'));
      expect(find.byType(DatenpruefungDialog), findsOneWidget);
      expect(find.text(_einleitung), findsOneWidget);
      expect(find.text(_einleitungNachUpdate), findsNothing);
      expect(find.text('Alles in Ordnung'), findsOneWidget);

      // Von Hand geöffnet schließt auch ein Klick daneben.
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.byType(DatenpruefungDialog), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('öffnet die App die Datenbank neu, während sie die Prüfung merkt, öffnet sich '
        'nichts', (tester) async {
      final weiter = Completer<void>();
      final db = await starteApp(
        tester,
        vorbereiten: ohneVertrag,
        datenpruefung: true,
        ueberschreiben: [
          datenpruefungRepositoryProvider.overrideWith(
            (ref) => _WartendesMerken(ref.watch(datenbankProvider), weiter),
          ),
        ],
      );
      expect(find.byType(Dialog), findsNothing);
      expect(container(tester).read(startmeldungenProvider), isTrue);

      container(tester).invalidate(datenbankstartProvider);
      await tester.pumpAndSettle();
      weiter.complete();
      await tester.pumpAndSettle();

      // Die Befunde gehören zum Stand von vorher – deshalb bleibt der Dialog zu.
      expect(find.byType(DatenpruefungDialog), findsNothing);
      expect(await marke(tester, db), '${AppDatenbank.schema}');
      expect(container(tester).read(startmeldungenProvider), isFalse);
      await beendeApp(tester);
    });

    testWidgets('hat der Nutzer unterdessen einen Dialog geöffnet, wartet die Prüfung, bis er '
        'zu ist', (tester) async {
      final weiter = Completer<void>();
      final db = await starteApp(
        tester,
        vorbereiten: ohneVertrag,
        datenpruefung: true,
        ueberschreiben: [
          datenpruefungRepositoryProvider.overrideWith(
            (ref) => _WartendePruefung(ref.watch(datenbankProvider), weiter),
          ),
        ],
      );
      // Die Maus geht durch, solange die Prüfung still läuft.
      await _tippe(tester, find.text('Buchung erfassen'));
      expect(find.byType(Dialog), findsOneWidget);

      weiter.complete();
      await tester.pumpAndSettle();
      await tester.pump(datenpruefungWartetakt * 3);
      await tester.pumpAndSettle();
      expect(find.byType(DatenpruefungDialog), findsNothing);
      expect(find.byType(Dialog), findsOneWidget);
      expect(await marke(tester, db), '${AppDatenbank.schema}');
      expect(container(tester).read(startmeldungenProvider), isTrue);

      await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));
      await tester.pump(datenpruefungWartetakt);
      await tester.pumpAndSettle();
      expect(find.byType(DatenpruefungDialog), findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text(_einleitungNachUpdate), findsOneWidget);

      // Genau einmal.
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await tester.pump(datenpruefungWartetakt * 3);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(container(tester).read(startmeldungenProvider), isFalse);
      await beendeApp(tester);
    });

    testWidgets('wird die App abgebaut, während die Prüfung wartet, bleibt kein Takt offen',
        (tester) async {
      final weiter = Completer<void>();
      await starteApp(
        tester,
        vorbereiten: ohneVertrag,
        datenpruefung: true,
        ueberschreiben: [
          datenpruefungRepositoryProvider.overrideWith(
            (ref) => _WartendePruefung(ref.watch(datenbankProvider), weiter),
          ),
        ],
      );
      await _tippe(tester, find.text('Buchung erfassen'));
      weiter.complete();
      await tester.pumpAndSettle();
      expect(find.byType(DatenpruefungDialog), findsNothing);

      // Mit der App endet das Warten: Danach ist kein Zeitgeber mehr offen –
      // sonst scheiterte der Test.
      await beendeApp(tester);
      expect(find.byType(DatenpruefungDialog), findsNothing);
    });

    /// Startet mit einer Zahlung ohne Vertrag und einer Prüfung, die erst
    /// fertig wird, wenn der Nutzer schon „Buchung erfassen“ offen hat.
    Future<AppDatenbank> wartetAufBuchung(WidgetTester tester) async {
      final weiter = Completer<void>();
      final db = await starteApp(
        tester,
        vorbereiten: ohneVertrag,
        datenpruefung: true,
        ueberschreiben: [
          datenpruefungRepositoryProvider.overrideWith(
            (ref) => _WartendePruefung(ref.watch(datenbankProvider), weiter),
          ),
        ],
      );
      await _tippe(tester, find.text('Buchung erfassen'));
      weiter.complete();
      await tester.pumpAndSettle();
      expect(find.byType(DatenpruefungDialog), findsNothing);
      expect(container(tester).read(startmeldungenProvider), isTrue);
      return db;
    }

    testWidgets('ist der Befund in der Wartezeit behoben, öffnet sich danach nichts',
        (tester) async {
      final db = await wartetAufBuchung(tester);
      await tester.runAsync(() => _vertrag(db, 'Strom alt'));

      await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));
      await tester.pump(datenpruefungWartetakt * 2);
      await tester.pumpAndSettle();
      expect(find.byType(DatenpruefungDialog), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      expect(await marke(tester, db), '${AppDatenbank.schema}');
      expect(container(tester).read(startmeldungenProvider), isFalse);
      await beendeApp(tester);
    });

    testWidgets('kommt in der Wartezeit ein Befund dazu, zeigt der Dialog den neuen Stand',
        (tester) async {
      final db = await wartetAufBuchung(tester);
      await tester.runAsync(
        () => _zahlung(db, zahlungsartVertrag, 'Wasser alt', _tag(11, 20), 30),
      );

      await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));
      await tester.pump(datenpruefungWartetakt * 2);
      await tester.pumpAndSettle();
      expect(find.byType(DatenpruefungDialog), findsOneWidget);
      expect(find.text('2 Auffälligkeiten gefunden'), findsOneWidget);
      expect(find.text('1 Zahlung auf den Vertrag „Strom alt“'), findsOneWidget);
      expect(find.text('1 Zahlung auf den Vertrag „Wasser alt“'), findsOneWidget);

      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await tester.pump(datenpruefungWartetakt * 3);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(container(tester).read(startmeldungenProvider), isFalse);
      await beendeApp(tester);
    });
  });

  group('Konten', () {
    final blumen = Befundzeile(
      tabelle: Prueftabelle.buchungen,
      kennung: '1',
      bezeichnung: 'Blumen Wochenmarkt',
      datum: _tag(9, 22),
      betrag: 27.5,
    );

    Befund bestandsbefund(List<Befundzeile> zeilen) => Befund(
          art: Befundart.bestandskontoUngueltig,
          bezug: '',
          zeilen: zeilen,
          abhilfen: const {Abhilfe.festlegen},
        );

    test('die Texte der Kontobefunde, in Einzahl und Mehrzahl', () {
      final texte = <({String titel, String erklaerung})>[];
      ({String titel, String erklaerung}) text(
        Befundart art,
        List<Befundzeile> zeilen, {
        String bezug = '',
        String? buchungstyp,
      }) {
        final t = befundText(Befund(
          art: art,
          bezug: bezug,
          zeilen: zeilen,
          abhilfen: const {},
          buchungstyp: buchungstyp,
        ));
        texte.add(t);
        return t;
      }

      List<Befundzeile> zeilen(String tabelle, int n, {int ab = 1}) => [
            for (var i = ab; i < ab + n; i++)
              Befundzeile(tabelle: tabelle, kennung: '$i', bezeichnung: 'Zeile $i'),
          ];

      expect(
        text(Befundart.bestandskontoUngueltig, [
          _kontozeile(1, 'Girokonto'),
          _kontozeile(4, 'Giro Alltag'),
        ]),
        (
          titel: '2 Konten gelten als Konto aus der Umstellung',
          erklaerung: 'Nur ein Konto kann das sein, bei dem die Buchungen aus der Zeit vor den '
              'Konten stehen: „Girokonto“ und „Giro Alltag“.',
        ),
      );
      expect(text(Befundart.bestandskontoUngueltig, const []), (
        titel: 'Kein Konto ist Konto aus der Umstellung',
        erklaerung: 'Es gibt kein oder mehr als ein Konto mit den Buchungen aus der Zeit vor den '
            'Konten.',
      ));

      const vorgabe = 'Neue Buchungen und Zahlungen brauchen ein Hauptkonto als Vorgabe.';
      expect(
        text(Befundart.hauptkontoUngueltig, [
          _kontozeile(1, 'Girokonto'),
          _kontozeile(2, 'Giro Alltag'),
        ]),
        (titel: 'Mehrere offene Konten sind Hauptkonto', erklaerung: vorgabe),
      );
      expect(
        text(Befundart.hauptkontoUngueltig, [_kontozeile(3, 'Karte alt', datum: _tag(6, 30))]),
        (titel: 'Das Hauptkonto „Karte alt“ ist geschlossen', erklaerung: vorgabe),
      );
      expect(
        text(Befundart.hauptkontoUngueltig, const []),
        (titel: 'Kein offenes Konto ist Hauptkonto', erklaerung: vorgabe),
      );

      expect(text(Befundart.bewegungOhneKonto, zeilen(Prueftabelle.buchungen, 1), bezug: '7'), (
        titel: '1 Buchung gehört zu einem Konto, das es nicht gibt',
        erklaerung: 'Sie verweist auf ein Konto, das es nicht mehr gibt.',
      ));
      expect(
        text(
          Befundart.bewegungOhneKonto,
          [...zeilen(Prueftabelle.buchungen, 3), ...zeilen(Prueftabelle.zahlungen, 1)],
          bezug: '7',
        ),
        (
          titel: '3 Buchungen und 1 Zahlung gehören zu einem Konto, das es nicht gibt',
          erklaerung: 'Diese Buchungen, Zahlungen und Importzeilen verweisen auf ein Konto, das '
              'es nicht mehr gibt.',
        ),
      );
      expect(
        text(Befundart.bewegungOhneKonto, zeilen(Prueftabelle.buchungen, 1874), bezug: '0').titel,
        '1.874 Buchungen gehören zu einem Konto, das es nicht gibt',
      );
      expect(
        text(
          Befundart.bewegungOhneKonto,
          [...zeilen(Prueftabelle.zahlungen, 2), ...zeilen(Prueftabelle.importzeilen, 1)],
          bezug: '7',
        ).titel,
        '2 Zahlungen und 1 Importzeile gehören zu einem Konto, das es nicht gibt',
      );

      expect(
        text(
          Befundart.kontoverweisUnbekannt,
          [
            const Befundzeile(
              tabelle: Prueftabelle.stichworte,
              kennung: '1',
              bezeichnung: 'Sparplan',
            ),
          ],
          bezug: '9',
        ),
        (
          titel: '1 Stichwort nennt ein Gegenkonto, das es nicht gibt',
          erklaerung: 'Stichwort „Sparplan“. Solange der Verweis besteht, schlägt der '
              'Kontoimport dafür kein Gegenkonto vor.',
        ),
      );
      expect(
        text(
          Befundart.kontoverweisUnbekannt,
          [
            const Befundzeile(
              tabelle: Prueftabelle.stichworte,
              kennung: '1',
              bezeichnung: 'Sparplan',
            ),
            const Befundzeile(tabelle: Prueftabelle.stichworte, kennung: '2', bezeichnung: 'Depot'),
          ],
          bezug: '9',
        ),
        (
          titel: '2 Stichwörter nennen ein Gegenkonto, das es nicht gibt',
          erklaerung: 'Stichwörter „Sparplan“ und „Depot“. Solange die Verweise bestehen, '
              'schlägt der Kontoimport dafür kein Gegenkonto vor.',
        ),
      );
      const insLeere = 'Hier ist ein Gegenkonto, ein Zielkonto oder ein verknüpftes Konto '
          'eingetragen, das es nicht mehr gibt.';
      for (final (tabelle, n, titel) in [
        (Prueftabelle.buchungen, 1, '1 Buchung nennt ein Konto, das es nicht gibt'),
        (Prueftabelle.buchungen, 2, '2 Buchungen nennen ein Konto, das es nicht gibt'),
        (Prueftabelle.importzeilen, 1, '1 offene Importzeile nennt ein Konto, das es nicht gibt'),
        (
          Prueftabelle.importzeilen,
          3,
          '3 offene Importzeilen nennen ein Konto, das es nicht gibt',
        ),
        (Prueftabelle.ausgaben, 1, '1 Ausgabe nennt ein Konto, das es nicht gibt'),
        (Prueftabelle.ausgaben, 2, '2 Ausgaben nennen ein Konto, das es nicht gibt'),
        (Prueftabelle.vertraege, 1, '1 Vertrag nennt ein Konto, das es nicht gibt'),
        (Prueftabelle.vertraege, 2, '2 Verträge nennen ein Konto, das es nicht gibt'),
        (
          Prueftabelle.vermoegenspositionen,
          1,
          '1 Vermögensposition nennt ein Konto, das es nicht gibt',
        ),
        (
          Prueftabelle.vermoegenspositionen,
          2,
          '2 Vermögenspositionen nennen ein Konto, das es nicht gibt',
        ),
      ]) {
        expect(
          text(Befundart.kontoverweisUnbekannt, zeilen(tabelle, n), bezug: '9'),
          (titel: titel, erklaerung: insLeere),
          reason: '$tabelle $n',
        );
      }

      const ohneKonto = 'Abgleiche, Einlesevorgänge oder Einträge im Importverlauf gehören zu '
          'keinem Konto mehr.';
      for (final (tabelle, n, titel) in [
        (Prueftabelle.kontoabgleiche, 1, '1 Abgleich gehört zu keinem Konto'),
        (Prueftabelle.kontoabgleiche, 2, '2 Abgleiche gehören zu keinem Konto'),
        (Prueftabelle.importlaeufe, 1, '1 Einlesevorgang gehört zu keinem Konto'),
        (Prueftabelle.importlaeufe, 3, '3 Einlesevorgänge gehören zu keinem Konto'),
        (Prueftabelle.importverlauf, 1, '1 Eintrag im Importverlauf gehört zu keinem Konto'),
        (Prueftabelle.importverlauf, 2, '2 Einträge im Importverlauf gehören zu keinem Konto'),
      ]) {
        expect(
          text(Befundart.kontozeileOhneKonto, zeilen(tabelle, n), bezug: tabelle),
          (titel: titel, erklaerung: ohneKonto),
          reason: '$tabelle $n',
        );
      }

      expect(
        text(
          Befundart.anfangsstandHalb,
          [_kontozeile(5, 'Depot neu', datum: _tag(10, 1))],
          bezug: 'Depot neu',
        ),
        (
          titel: 'Anfangsstand von „Depot neu“ nur halb eingetragen',
          erklaerung: 'Eingetragen ist das Anfangsdatum 01.10.2026, aber kein Betrag. Erst mit '
              'Betrag und Datum rechnet das Konto einen Stand.',
        ),
      );
      expect(
        text(
          Befundart.anfangsstandHalb,
          [_kontozeile(6, 'Sparbuch', betrag: 250)],
          bezug: 'Sparbuch',
        ),
        (
          titel: 'Anfangsstand von „Sparbuch“ nur halb eingetragen',
          erklaerung: 'Eingetragen ist der Anfangsstand ${euro(250)}, aber kein Anfangsdatum. '
              'Erst mit Betrag und Datum rechnet das Konto einen Stand.',
        ),
      );

      expect(
        text(
          Befundart.bewegungAnEigenesKonto,
          [blumen],
          bezug: 'Giro Alltag',
          buchungstyp: buchungstypAusgabe,
        ),
        (
          titel: '1 Ausgabe mit dem Gegenkonto „Giro Alltag“',
          erklaerung: '${euro(27.5)} am 22.09.2026 · Blumen Wochenmarkt.',
        ),
      );
      expect(
        text(
          Befundart.bewegungAnEigenesKonto,
          [
            _zeile(Prueftabelle.buchungen, datum: _tag(9, 28), betrag: 400),
            _zeile(Prueftabelle.buchungen, kennung: '2', datum: _tag(10, 28), betrag: 400),
          ],
          bezug: 'Giro Alltag',
          buchungstyp: buchungstypEinnahme,
        ),
        (
          titel: '2 Einnahmen mit dem Gegenkonto „Giro Alltag“',
          erklaerung: 'Zusammen ${euro(800)}, 28.09.2026 bis 28.10.2026.',
        ),
      );
      expect(
        text(
          Befundart.bewegungAnEigenesKonto,
          [blumen],
          bezug: 'Tagesgeld Beispielbank',
          buchungstyp: buchungstypErstattung,
        ).titel,
        '1 Erstattung mit dem Gegenkonto „Tagesgeld Beispielbank“',
      );

      for (final t in texte) {
        expect('${t.titel} ${t.erklaerung}', isNot(contains('Kennzeichen')));
      }
    });

    testWidgets('nach einem Update öffnen nur fehlende Konten den Dialog von selbst',
        (tester) async {
      for (final vorbereiten in <Future<void> Function(AppDatenbank)>[
        // Ein Gegenkonto, das es nicht gibt.
        (db) => _bewegung(db, _tag(3, 10), gegenkontoId: 99),
        // Ein Abgleich ohne Konto.
        (db) => _abgleich(db, 99, _tag(6, 30), 100),
        // Nur das Anfangsdatum.
        (db) => _konto(db, 'Depot neu', art: kontoartTagesgeld, anfangsstandAm: _tag(10, 1)),
        // Eine Ausgabe an das eigene Girokonto.
        (db) => _bewegung(db, _tag(9, 22), gegenkontoId: 1, beschreibung: 'Blumen Wochenmarkt'),
      ]) {
        final db = await starteApp(tester, vorbereiten: vorbereiten, datenpruefung: true);

        expect(find.byType(Dialog), findsNothing);
        expect(
          await tester.runAsync(() => db.einstellung(Einstellung.datenGeprueftStand)),
          '${AppDatenbank.schema}',
        );
        await beendeApp(tester);
      }

      await starteApp(
        tester,
        vorbereiten: (db) => _bewegung(db, _tag(3, 10), kontoId: 99),
        datenpruefung: true,
      );
      expect(find.byType(DatenpruefungDialog), findsOneWidget);
      expect(find.text(_einleitungNachUpdate), findsOneWidget);
      expect(find.text('1 Buchung gehört zu einem Konto, das es nicht gibt'), findsOneWidget);
      // Auch ohne „Erneut prüfen“ steht das Zuordnen bereit.
      expect(_kartenknoepfe(tester), ['Zuordnen …']);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('Buchungen mit eigenem Konto als Gegenkonto: eigener Abschnitt ohne Knopf',
        (tester) async {
      await starteApp(tester);
      final eigenes = Befund(
        art: Befundart.bewegungAnEigenesKonto,
        bezug: 'Girokonto',
        buchungstyp: buchungstypAusgabe,
        zeilen: [blumen],
        abhilfen: const {},
      );
      const kartentitel = '1 Ausgabe mit dem Gegenkonto „Girokonto“';

      await _oeffne(tester, befunde: [_doppelt('Strom'), eigenes, _einnahmeUnterAusgaben()]);

      expect(find.text('1 Auffälligkeit gefunden'), findsOneWidget);
      expect(find.text('${euro(27.5)} am 22.09.2026 · Blumen Wochenmarkt.'), findsOneWidget);
      double oben(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(oben('Zwei Verträge heißen „Strom“'), lessThan(oben(_eigenesKontoTitel)));
      expect(oben(_eigenesKontoTitel), lessThan(oben(_eigenesKontoErklaerung)));
      expect(oben(_eigenesKontoErklaerung), lessThan(oben(kartentitel)));
      expect(oben(kartentitel), lessThan(oben(_erstattungTitel)));
      // Der folgende Abschnitt klebt nicht an der Karte.
      final karte = find.ancestor(of: find.text(kartentitel), matching: find.byType(DecoratedBox));
      expect(oben(_erstattungTitel) - tester.getBottomLeft(karte.first).dy, 20);
      final ueberschrift = tester.widget<Text>(find.text(_eigenesKontoTitel));
      final theme = Theme.of(tester.element(find.text(_eigenesKontoTitel)));
      expect(ueberschrift.style?.fontSize, theme.textTheme.titleSmall?.fontSize);
      // Nur die Einnahme hat einen Knopf.
      expect(_kartenknoepfe(tester), ['Als Erstattung führen …']);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));

      // Allein ist der Abschnitt keine Auffälligkeit.
      await _oeffne(tester, befunde: [eigenes]);
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      expect(find.text('Nichts zeigt ins Leere.'), findsOneWidget);
      expect(find.textContaining('Auffälligkeit'), findsNothing);
      expect(find.text(_eigenesKontoTitel), findsOneWidget);
      expect(oben('Alles in Ordnung'), lessThan(oben(_eigenesKontoTitel)));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    /// „Girokonto“ (id 1) und „Giro Alltag“ gelten beide als Konto aus der
    /// Umstellung; „Giro Alltag“ hat Anfangsstand und einen stimmenden Abgleich,
    /// vor dem eine Buchung ohne Konto liegt. Dazu das geschlossene „Karte alt“
    /// mit dem Merkmal und das Tagesgeld ohne.
    Future<void> zweiAusDerUmstellung(AppDatenbank db) async {
      final giro = await _konto(
        db,
        'Giro Alltag',
        bestand: true,
        anfangsstand: 1000,
        anfangsstandAm: _tag(1, 1),
      );
      await _abgleich(db, giro, _tag(6, 30), 1000);
      await _konto(db, 'Karte alt', position: 3, bestand: true, geschlossenAm: _tag(6, 30));
      await _konto(db, 'Tagesgeld Beispielbank', art: kontoartTagesgeld, position: 4);
      await _bewegung(db, _tag(3, 10));
    }

    testWidgets('„Festlegen …“ wählt das Konto aus der Umstellung; das Band warnt vor dem '
        'Abgleich', (tester) async {
      final db = await starteApp(tester, vorbereiten: zweiAusDerUmstellung);

      await _oeffne(tester);
      expect(find.text('3 Konten gelten als Konto aus der Umstellung'), findsOneWidget);
      await _tippe(tester, _knopf('Festlegen …'));

      expect(find.text('Konto für die Buchungen aus der Zeit vor den Konten'), findsOneWidget);
      expect(
        find.text('Bisher rechnet die App mit „Girokonto“ (dem ältesten). Die anderen gelten '
            'danach nicht mehr als Konto aus der Umstellung; ihre eigenen Buchungen bleiben bei '
            'ihnen.'),
        findsOneWidget,
      );
      expect(_auswahl(tester), [
        'Girokonto',
        'Giro Alltag',
        'Karte alt (geschlossen am 30.06.2026)',
      ]);
      expect(_gewaehlt(tester), 1);
      expect(find.byType(Hinweisband), findsNothing);
      expect(tester.widget<FilledButton>(_gefuellt('Festlegen')).onPressed, isNotNull);

      await _tippe(tester, find.text('Giro Alltag'));
      final band = tester.widget<Hinweisband>(find.byType(Hinweisband));
      expect(band.typ, StatusTyp.warnung);
      // Die Ausgabe ohne Konto wandert mit ihrem Vorzeichen zu „Giro Alltag“.
      expect(
        band.text,
        'Das Konto „Giro Alltag“ ist bis 30.06.2026 abgestimmt. Diese Änderung verschiebt '
        'seinen Stand ab dem 10.03.2026 um ${euroMitVorzeichen(-80)}; die Abgleiche danach '
        'weichen dann ab.',
      );
      // Zurück beim bisherigen Konto verschiebt sich nichts.
      await _tippe(tester, find.text('Girokonto'));
      expect(find.byType(Hinweisband), findsNothing);

      await _tippe(tester, find.text('Giro Alltag'));
      await _tippe(tester, _gefuellt('Festlegen'));

      expect(
        find.text('„Giro Alltag“ ist jetzt das Konto für die Buchungen aus der Zeit vor den '
            'Konten.'),
        findsOneWidget,
      );
      final konten = (await tester.runAsync(() => db.select(db.konten).get()))!;
      expect([
        for (final k in konten)
          if (k.bestand) k.name,
      ], ['Giro Alltag']);
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('ist auch das bisherige Konto abgestimmt, nennt das Band beide Konten',
        (tester) async {
      await starteApp(
        tester,
        vorbereiten: (db) async {
          // Das „Girokonto“ stimmt am 30.06. nur mit der Ausgabe ohne Konto.
          await (db.update(db.konten)..where((k) => k.name.equals('Girokonto'))).write(
            KontenCompanion(anfangsstand: const Value(1000), anfangsstandAm: Value(_tag(1, 1))),
          );
          final girokonto = (await db.select(db.konten).getSingle()).id;
          await _abgleich(db, girokonto, _tag(6, 30), 920);
          final giro = await _konto(
            db,
            'Giro Alltag',
            bestand: true,
            anfangsstand: 1000,
            anfangsstandAm: _tag(1, 1),
          );
          await _abgleich(db, giro, _tag(6, 30), 1000);
          await _bewegung(db, _tag(3, 10));
        },
      );

      await _oeffne(tester);
      await _tippe(tester, _knopf('Festlegen …'));
      await _tippe(tester, find.text('Giro Alltag'));

      // Was beim bisherigen Konto wegfällt, kommt beim gewählten dazu.
      expect(
        tester.widget<Hinweisband>(find.byType(Hinweisband)).text,
        'Das Konto „Girokonto“ ist bis 30.06.2026 abgestimmt. Diese Änderung verschiebt seinen '
        'Stand ab dem 10.03.2026 um ${euroMitVorzeichen(80)}; die Abgleiche danach weichen dann '
        'ab. Das Konto „Giro Alltag“ ist bis 30.06.2026 abgestimmt. Diese Änderung verschiebt '
        'seinen Stand ab dem 10.03.2026 um ${euroMitVorzeichen(-80)}; die Abgleiche danach '
        'weichen dann ab.',
      );
      await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('ohne frische Kontostände kein Band; solange sie laden, sind „Festlegen“ und '
        '„Zuordnen“ gesperrt', (tester) async {
      for (final (ueberschreiben, gesperrt) in <(List<Override>, bool)>[
        (
          [
            kontostaendeProvider.overrideWithValue(
              AsyncError<Map<int, Kontostandinfo>>(const _Panne('kaputt'), StackTrace.empty),
            ),
          ],
          false,
        ),
        ([kontostaendeLadenProvider.overrideWithValue(true)], true),
      ]) {
        await starteApp(
          tester,
          vorbereiten: (db) async {
            await zweiAusDerUmstellung(db);
            await _bewegung(db, _tag(3, 12), kontoId: 99);
          },
          ueberschreiben: ueberschreiben,
        );
        final sperre = gesperrt ? isNull : isNotNull;
        await _oeffne(tester);

        await _tippe(tester, _knopf('Festlegen …'));
        await _tippe(tester, find.text('Giro Alltag'));
        expect(find.byType(Hinweisband), findsNothing);
        expect(tester.widget<FilledButton>(_gefuellt('Festlegen')).onPressed, sperre);
        await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));

        await _tippe(tester, _knopf('Zuordnen …'));
        await _waehle(tester, 'Giro Alltag');
        expect(find.byType(Hinweisband), findsNothing);
        expect(tester.widget<FilledButton>(_gefuellt('Zuordnen')).onPressed, sperre);
        await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));

        await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
        await beendeApp(tester);
      }
    });

    testWidgets('ohne jedes Konto legt „Konto anlegen“ das Konto aus der Umstellung an',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) => db.delete(db.konten).go());

      await _oeffne(tester);
      expect(find.text('Kein Konto ist Konto aus der Umstellung'), findsOneWidget);
      expect(find.text('Kein offenes Konto ist Hauptkonto'), findsNothing);
      expect(_kartenknoepfe(tester), ['Konto anlegen']);

      await _tippe(tester, _knopf('Konto anlegen'));
      // Ohne Unterdialog.
      expect(find.byType(RadioListTile<int>), findsNothing);
      expect(find.text('Konto „Girokonto“ angelegt.'), findsOneWidget);
      final konto = (await tester.runAsync(() => db.select(db.konten).getSingle()))!;
      expect(konto.name, 'Girokonto');
      expect(konto.bestand, isTrue);
      expect(konto.hauptkonto, isTrue);
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('mit mitgegebenen Befunden liest der Dialog den Bestand selbst', (tester) async {
      await starteApp(tester, vorbereiten: zweiAusDerUmstellung);

      await _oeffne(
        tester,
        nachUpdate: true,
        befunde: [
          bestandsbefund([_kontozeile(1, 'Girokonto'), _kontozeile(2, 'Giro Alltag')]),
        ],
      );
      expect(find.text('2 Konten gelten als Konto aus der Umstellung'), findsOneWidget);
      // Ohne dass „Erneut prüfen“ gedrückt wurde.
      await _tippe(tester, _knopf('Festlegen …'));
      expect(_auswahl(tester), ['Girokonto', 'Giro Alltag']);
      await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));

      // Ohne Zeilen stehen alle Konten zur Wahl.
      await _oeffne(tester, befunde: [bestandsbefund(const [])]);
      expect(find.text('Kein Konto ist Konto aus der Umstellung'), findsOneWidget);
      await _tippe(tester, _knopf('Festlegen …'));
      expect(
        find.text('Die Buchungen aus der Zeit vor den Konten stehen danach bei dem Konto, das du '
            'hier festlegst.'),
        findsOneWidget,
      );
      expect(_auswahl(tester), [
        'Girokonto',
        'Giro Alltag',
        'Karte alt (geschlossen am 30.06.2026)',
        'Tagesgeld Beispielbank',
      ]);
      expect(_gewaehlt(tester), 1);
      await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('scheitert das Lesen des Bestands, fehlen nur die Knöpfe, die ihn brauchen',
        (tester) async {
      await starteApp(
        tester,
        vorbereiten: (db) async {
          await _konto(db, 'Giro Alltag', bestand: true);
          await _bewegung(db, _tag(3, 10), kontoId: 99);
        },
        ueberschreiben: [
          datenpruefungRepositoryProvider.overrideWith(
            (ref) => _ScheiterndesLaden(ref.watch(datenbankProvider)),
          ),
        ],
      );

      await _oeffne(tester);
      expect(find.text('2 Auffälligkeiten gefunden'), findsOneWidget);
      expect(find.text('1 Buchung gehört zu einem Konto, das es nicht gibt'), findsOneWidget);
      expect(find.text('2 Konten gelten als Konto aus der Umstellung'), findsOneWidget);
      expect(_kartenknoepfe(tester), isEmpty);
      expect(find.text('Das hat nicht geklappt'), findsNothing);
      expect(tester.takeException(), isNull);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));

      // Mit mitgegebenen Befunden ebenso.
      await _oeffne(
        tester,
        nachUpdate: true,
        befunde: [
          bestandsbefund([_kontozeile(1, 'Girokonto'), _kontozeile(2, 'Giro Alltag')]),
        ],
      );
      expect(find.text('2 Konten gelten als Konto aus der Umstellung'), findsOneWidget);
      expect(_knopf('Festlegen …'), findsNothing);
      expect(find.text('Das hat nicht geklappt'), findsNothing);
      expect(tester.takeException(), isNull);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    /// „Girokonto“ (id 1) und „Giro Alltag“ sind beide Hauptkonto; „Karte alt“
    /// ist geschlossen.
    Future<void> zweiHauptkonten(AppDatenbank db) async {
      await _konto(db, 'Giro Alltag', hauptkonto: true);
      await _konto(db, 'Karte alt', position: 3, geschlossenAm: _tag(6, 30));
    }

    testWidgets('„Festlegen …“ beim Hauptkonto: nur offene Konten, Vorwahl und Wechsel',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: zweiHauptkonten);

      await _oeffne(tester);
      expect(find.text('Mehrere offene Konten sind Hauptkonto'), findsOneWidget);
      await _tippe(tester, _knopf('Festlegen …'));

      expect(find.text('Hauptkonto festlegen'), findsOneWidget);
      expect(
        find.text('Das Hauptkonto ist die Vorgabe in neuen Buchungen und Zahlungen.'),
        findsOneWidget,
      );
      expect(_auswahl(tester), ['Girokonto', 'Giro Alltag']);
      expect(_gewaehlt(tester), 1);

      await _tippe(tester, find.text('Giro Alltag'));
      expect(find.byType(Hinweisband), findsNothing);
      await _tippe(tester, _gefuellt('Festlegen'));

      expect(find.text('„Giro Alltag“ ist jetzt das Hauptkonto.'), findsOneWidget);
      final konten = (await tester.runAsync(() => db.select(db.konten).get()))!;
      expect([
        for (final k in konten)
          if (k.hauptkonto) k.name,
      ], ['Giro Alltag']);
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('wird das gewählte Hauptkonto vor dem Festlegen geschlossen, ändert sich nichts',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: zweiHauptkonten);

      await _oeffne(tester);
      await _tippe(tester, _knopf('Festlegen …'));
      await _tippe(tester, find.text('Giro Alltag'));
      await tester.runAsync(
        () => (db.update(db.konten)..where((k) => k.name.equals('Giro Alltag')))
            .write(KontenCompanion(geschlossenAm: Value(_tag(11, 30)))),
      );
      await tester.pumpAndSettle();
      await _tippe(tester, _gefuellt('Festlegen'));

      expect(find.text('Das hat nicht geklappt'), findsOneWidget);
      expect(
        find.text('Das Konto ist geschlossen oder gelöscht – es wurde nichts geändert.'),
        findsOneWidget,
      );
      expect(find.textContaining('Bad state'), findsNothing);
      expect(find.textContaining('ist jetzt das Hauptkonto'), findsNothing);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('ohne offenes Konto zeigt „Hauptkonto festlegen“ nur einen Satz und „OK“',
        (tester) async {
      await starteApp(
        tester,
        vorbereiten: (db) =>
            db.update(db.konten).write(KontenCompanion(geschlossenAm: Value(_tag(6, 30)))),
      );

      await _oeffne(tester);
      expect(find.text('Das Hauptkonto „Girokonto“ ist geschlossen'), findsOneWidget);
      await _tippe(tester, _knopf('Festlegen …'));

      final dialog = find.byType(AlertDialog);
      expect(
        find.descendant(of: dialog, matching: find.text('Hauptkonto festlegen')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: dialog,
          matching: find.text('Es gibt kein offenes Konto. Öffne zuerst ein Konto wieder.'),
        ),
        findsOneWidget,
      );
      expect(_knopftexte(tester, dialog), ['OK']);
      expect(find.descendant(of: dialog, matching: find.byType(FilledButton)), findsNothing);
      expect(find.byType(RadioListTile<int>), findsNothing);

      await _tippe(tester, find.descendant(of: dialog, matching: _knopf('OK')));
      expect(dialog, findsNothing);
      expect(find.text('Das hat nicht geklappt'), findsNothing);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    /// Zwei Buchungen zeigen auf das fehlende Konto 99 und liegen vor dem
    /// stimmenden Abgleich von „Giro Alltag“; „Karte alt“ war da schon zu.
    Future<void> fehlendesKonto(AppDatenbank db) async {
      final giro = await _konto(db, 'Giro Alltag', anfangsstand: 1000, anfangsstandAm: _tag(1, 1));
      await _abgleich(db, giro, _tag(6, 30), 1000);
      await _konto(db, 'Karte alt', position: 3, geschlossenAm: _tag(1, 31));
      await _bewegung(db, _tag(3, 10), kontoId: 99);
      await _bewegung(db, _tag(3, 12), kontoId: 99, betrag: 20);
    }

    testWidgets('„Zuordnen …“ gibt den Buchungen eines fehlenden Kontos ein vorhandenes',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: fehlendesKonto);
      const titel = '2 Buchungen gehören zu einem Konto, das es nicht gibt';

      await _oeffne(tester);
      expect(find.text(titel), findsOneWidget);
      await _tippe(tester, _knopf('Zuordnen …'));

      expect(find.text('Konto zuordnen'), findsOneWidget);
      expect(find.text('$titel.'), findsOneWidget);
      expect(find.text('Alle 2 Einträge wandern zu dem gewählten Konto.'), findsOneWidget);
      // „Karte alt“ war schon geschlossen, als die Buchungen kamen.
      expect(_kontenZurWahl(tester), ['Girokonto', 'Giro Alltag']);
      await _tippe(tester, _gefuellt('Zuordnen'));
      expect(find.text('Pflichtfeld'), findsOneWidget);
      expect(find.byType(Hinweisband), findsNothing);

      await _waehle(tester, 'Giro Alltag');
      final band = tester.widget<Hinweisband>(find.byType(Hinweisband));
      expect(band.typ, StatusTyp.warnung);
      // Beide Ausgaben zählen mit ihrem Vorzeichen, ab der früheren.
      expect(
        band.text,
        'Das Konto „Giro Alltag“ ist bis 30.06.2026 abgestimmt. Diese Änderung verschiebt '
        'seinen Stand ab dem 10.03.2026 um ${euroMitVorzeichen(-100)}; die Abgleiche danach '
        'weichen dann ab.',
      );
      await _tippe(tester, _gefuellt('Zuordnen'));

      expect(find.text('2 Einträge dem Konto „Giro Alltag“ zugeordnet.'), findsOneWidget);
      final konten = (await tester.runAsync(() => db.select(db.konten).get()))!;
      final giro = konten.singleWhere((k) => k.name == 'Giro Alltag').id;
      final buchungen = (await tester.runAsync(() => db.select(db.buchungen).get()))!;
      expect([for (final b in buchungen) b.kontoId], [giro, giro]);
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));

      // Eine einzelne Zahlung: der Satz in der Einzahl.
      await _oeffne(tester, befunde: [
        Befund(
          art: Befundart.bewegungOhneKonto,
          bezug: '99',
          zeilen: [_zeile(Prueftabelle.zahlungen, datum: _tag(3, 10), betrag: 49)],
          abhilfen: const {Abhilfe.zuordnen},
        ),
      ]);
      await _tippe(tester, _knopf('Zuordnen …'));
      expect(find.text('1 Zahlung gehört zu einem Konto, das es nicht gibt.'), findsOneWidget);
      expect(find.text('Der Eintrag wandert zu dem gewählten Konto.'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('ist das gewählte Konto vor dem Zuordnen fort, steht das im Dialog',
        (tester) async {
      final db = await starteApp(
        tester,
        vorbereiten: (db) async {
          await _konto(db, 'Giro Alltag');
          await _bewegung(db, _tag(3, 10), kontoId: 99);
        },
      );

      await _oeffne(tester);
      await _tippe(tester, _knopf('Zuordnen …'));
      await _waehle(tester, 'Giro Alltag');
      await tester.runAsync(
        () => (db.delete(db.konten)..where((k) => k.name.equals('Giro Alltag'))).go(),
      );
      await tester.pumpAndSettle();
      await _tippe(tester, _gefuellt('Zuordnen'));

      expect(find.text('Das hat nicht geklappt'), findsOneWidget);
      expect(
        find.text('Das gewählte Konto gibt es nicht mehr. Es wurde nichts zugeordnet.'),
        findsOneWidget,
      );
      expect(
        (await tester.runAsync(() => db.select(db.buchungen).getSingle()))!.kontoId,
        99,
      );
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('Verweise ins Leere lassen sich zuordnen oder ohne Rückfrage entfernen',
        (tester) async {
      final db = await starteApp(
        tester,
        vorbereiten: (db) async {
          await _konto(db, 'Tagesgeld Beispielbank', art: kontoartTagesgeld);
          await db.into(db.stichworte).insert(StichworteCompanion.insert(
                position: 100,
                stichwort: 'Sparplan',
                kategorie: 'Lebensmittel',
                gegenkontoId: const Value(77),
              ));
          // Als Gegenkonto einer Einnahme kommt kein eigenes Konto in Frage.
          await _bewegung(
            db,
            _tag(5, 2),
            typ: buchungstypEinnahme,
            gegenkontoId: 9,
            beschreibung: 'Rückzahlung',
          );
        },
      );

      await _oeffne(tester);
      expect(find.text('2 Auffälligkeiten gefunden'), findsOneWidget);
      expect(find.text('1 Buchung nennt ein Konto, das es nicht gibt'), findsOneWidget);
      expect(find.text('1 Stichwort nennt ein Gegenkonto, das es nicht gibt'), findsOneWidget);
      expect(_kartenknoepfe(tester), ['Verweis entfernen', 'Zuordnen …', 'Verweis entfernen']);

      await _tippe(tester, _knopf('Verweis entfernen').first);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('1 Verweis entfernt.'), findsOneWidget);
      expect(
        (await tester.runAsync(() => db.select(db.buchungen).getSingle()))!.gegenkontoId,
        isNull,
      );

      await _tippe(tester, _knopf('Zuordnen …'));
      expect(find.text('Der Verweis zeigt danach auf das gewählte Konto.'), findsOneWidget);
      expect(_kontenZurWahl(tester), ['Tagesgeld Beispielbank']);
      await _waehle(tester, 'Tagesgeld Beispielbank');
      expect(find.byType(Hinweisband), findsNothing);
      await _tippe(tester, _gefuellt('Zuordnen'));

      expect(find.text('1 Verweis auf „Tagesgeld Beispielbank“ gesetzt.'), findsOneWidget);
      final konten = (await tester.runAsync(() => db.select(db.konten).get()))!;
      final stichwort = (await tester.runAsync(() => db.select(db.stichworte).get()))!
          .singleWhere((s) => s.stichwort == 'Sparplan');
      expect(
        stichwort.gegenkontoId,
        konten.singleWhere((k) => k.name == 'Tagesgeld Beispielbank').id,
      );
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));

      // Mehrere Verweise: der Satz in der Mehrzahl. Die Stichwörter 6 und 7 der
      // Grunddaten tragen eine Ausgabenkategorie – nur dann bietet „Zuordnen …“
      // ein Konto an, hier das Sparkonto.
      await _oeffne(tester, befunde: [
        Befund(
          art: Befundart.kontoverweisUnbekannt,
          bezug: '77',
          zeilen: [
            _zeile(Prueftabelle.stichworte, kennung: '6'),
            _zeile(Prueftabelle.stichworte, kennung: '7'),
          ],
          abhilfen: const {Abhilfe.zuordnen, Abhilfe.loeschen},
        ),
      ]);
      await _tippe(tester, _knopf('Zuordnen …'));
      expect(find.text('Alle 2 Verweise zeigen danach auf das gewählte Konto.'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('Abgleiche, Einlesevorgänge und Einträge im Importverlauf ohne Konto lassen sich '
        'nach Rückfrage löschen', (tester) async {
      final db = await starteApp(
        tester,
        vorbereiten: (db) async {
          await _abgleich(db, 99, _tag(6, 30), 100);
          await _abgleich(db, 99, _tag(7, 31), 120);
          await db.into(db.importlaeufe).insert(ImportlaeufeCompanion.insert(
                kontoId: 0,
                eingelesenAm: _tag(8, 1),
                von: _tag(7, 1),
                bis: _tag(7, 31),
              ));
          await db.into(db.importverlauf).insert(ImportverlaufCompanion.insert(
                kontoId: 99,
                buchungstag: _tag(7, 3),
                verwendungszweck: 'Wocheneinkauf',
                betrag: -80,
                status: 'übernommen',
                verarbeitetAm: _tag(8, 1),
              ));
        },
      );

      await _oeffne(tester);
      expect(find.text('2 Abgleiche gehören zu keinem Konto'), findsOneWidget);
      expect(find.text('1 Einlesevorgang gehört zu keinem Konto'), findsOneWidget);
      expect(find.text('1 Eintrag im Importverlauf gehört zu keinem Konto'), findsOneWidget);
      expect(_kartenknoepfe(tester), ['Löschen', 'Löschen', 'Löschen']);

      for (final (titel, text, meldung) in [
        (
          'Abgleiche löschen?',
          '2 Abgleiche ohne Konto werden gelöscht. Das lässt sich nicht rückgängig machen.',
          '2 Abgleiche gelöscht.',
        ),
        (
          'Einlesevorgang löschen?',
          '1 Einlesevorgang ohne Konto wird gelöscht. Das lässt sich nicht rückgängig machen.',
          '1 Einlesevorgang gelöscht.',
        ),
        (
          'Eintrag löschen?',
          '1 Eintrag im Importverlauf ohne Konto wird gelöscht. Das lässt sich nicht '
              'rückgängig machen.',
          '1 Eintrag im Importverlauf gelöscht.',
        ),
      ]) {
        await _tippe(tester, _knopf('Löschen').first);
        final dialog = find.byType(AlertDialog);
        expect(find.descendant(of: dialog, matching: find.text(titel)), findsOneWidget);
        expect(find.descendant(of: dialog, matching: find.text(text)), findsOneWidget);
        await _tippe(tester, find.descendant(of: dialog, matching: _knopf('Löschen')));
        expect(find.text(meldung), findsOneWidget);
      }

      expect((await tester.runAsync(() => db.select(db.kontoabgleiche).get()))!, isEmpty);
      expect((await tester.runAsync(() => db.select(db.importlaeufe).get()))!, isEmpty);
      expect((await tester.runAsync(() => db.select(db.importverlauf).get()))!, isEmpty);
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('ein halber Anfangsstand lässt sich nach Rückfrage entfernen; die Abgleiche '
        'bleiben', (tester) async {
      final db = await starteApp(
        tester,
        vorbereiten: (db) async {
          final depot =
              await _konto(db, 'Depot neu', art: kontoartTagesgeld, anfangsstandAm: _tag(10, 1));
          await _abgleich(db, depot, _tag(10, 31), 500);
          await _konto(
            db,
            'Tagesgeld Beispielbank',
            art: kontoartTagesgeld,
            position: 3,
            anfangsstand: 250,
          );
        },
      );

      await _oeffne(tester);
      expect(find.text('Anfangsstand von „Depot neu“ nur halb eingetragen'), findsOneWidget);
      expect(_kartenknoepfe(tester), ['Anfangsstand entfernen', 'Anfangsstand entfernen']);

      for (final (text, name) in [
        (
          'Beim Konto „Depot neu“ wird das Anfangsdatum 01.10.2026 entfernt. Trag danach im '
              'Konto Anfangsstand und Anfangsdatum zusammen ein.',
          'Depot neu',
        ),
        (
          'Beim Konto „Tagesgeld Beispielbank“ wird der Anfangsstand ${euro(250)} entfernt. '
              'Trag danach im Konto Anfangsstand und Anfangsdatum zusammen ein.',
          'Tagesgeld Beispielbank',
        ),
      ]) {
        await _tippe(tester, _knopf('Anfangsstand entfernen').first);
        final dialog = find.byType(AlertDialog);
        expect(
          find.descendant(of: dialog, matching: find.text('Anfangsstand entfernen?')),
          findsOneWidget,
        );
        expect(find.descendant(of: dialog, matching: find.text(text)), findsOneWidget);
        expect(_knopftexte(tester, dialog), ['Abbrechen', 'Anfangsstand entfernen']);
        await _tippe(
          tester,
          find.descendant(of: dialog, matching: _knopf('Anfangsstand entfernen')),
        );
        expect(find.text('Anfangsstand bei „$name“ entfernt.'), findsOneWidget);
      }

      final konten = (await tester.runAsync(() => db.select(db.konten).get()))!;
      for (final k in konten) {
        expect(k.anfangsstand, isNull, reason: k.name);
        expect(k.anfangsstandAm, isNull, reason: k.name);
      }
      expect((await tester.runAsync(() => db.select(db.kontoabgleiche).get()))!, hasLength(1));
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('Verweise und Abgleiche: Meldungen in Einzahl und Mehrzahl, und „Nichts …“, '
        'wenn die Karte veraltet ist', (tester) async {
      late int giro, abgang1, abgang2;
      Future<int> umbuchung(AppDatenbank db, int tag) =>
          db.into(db.buchungen).insert(BuchungenCompanion.insert(
                datum: _tag(4, tag),
                beschreibung: 'Übertrag $tag',
                kategorie: 'Umbuchung',
                typ: 'Umbuchung (Abgang)',
                betrag: 100,
                gegenkontoId: const Value(77),
              ));
      final db = await starteApp(
        tester,
        vorbereiten: (db) async {
          giro = await _konto(db, 'Giro Alltag');
          abgang1 = await umbuchung(db, 2);
          abgang2 = await umbuchung(db, 3);
          await _abgleich(db, 99, _tag(6, 30), 100);
        },
      );
      Future<List<int?>> gegenkonten() async => [
            for (final b in (await tester.runAsync(() => db.select(db.buchungen).get()))!)
              b.gegenkontoId,
          ];
      Future<void> schliessen() =>
          _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      final veraltet = Befund(
        art: Befundart.kontoverweisUnbekannt,
        bezug: '77',
        zeilen: [
          _zeile(Prueftabelle.buchungen, kennung: '$abgang1'),
          _zeile(Prueftabelle.buchungen, kennung: '$abgang2'),
        ],
        abhilfen: const {Abhilfe.zuordnen, Abhilfe.loeschen},
      );

      await _oeffne(tester);
      await _tippe(tester, _knopf('Löschen'));
      await _tippe(
        tester,
        find.descendant(of: find.byType(AlertDialog), matching: _knopf('Löschen')),
      );
      expect(find.text('1 Abgleich gelöscht.'), findsOneWidget);

      await _tippe(tester, _knopf('Zuordnen …'));
      await _waehle(tester, 'Giro Alltag');
      await _tippe(tester, _gefuellt('Zuordnen'));
      expect(find.text('2 Verweise auf „Giro Alltag“ gesetzt.'), findsOneWidget);
      expect(await gegenkonten(), [giro, giro]);
      await schliessen();

      // Die Verweise zeigen schon auf ein Konto: Beide Knöpfe ändern nichts.
      await _oeffne(tester, befunde: [veraltet]);
      await _tippe(tester, _knopf('Zuordnen …'));
      await _waehle(tester, 'Giro Alltag');
      await _tippe(tester, _gefuellt('Zuordnen'));
      expect(
        find.text('Nichts geändert – die Verweise zeigen nicht mehr ins Leere.'),
        findsOneWidget,
      );
      await schliessen();
      await _oeffne(tester, befunde: [veraltet]);
      await _tippe(tester, _knopf('Verweis entfernen'));
      expect(
        find.text('Nichts geändert – die Verweise zeigen nicht mehr ins Leere.'),
        findsOneWidget,
      );
      expect(await gegenkonten(), [giro, giro]);
      await schliessen();

      await tester.runAsync(
        () => db.update(db.buchungen).write(const BuchungenCompanion(gegenkontoId: Value(77))),
      );
      await _oeffne(tester);
      await _tippe(tester, _knopf('Verweis entfernen'));
      expect(find.text('2 Verweise entfernt.'), findsOneWidget);
      expect(await gegenkonten(), [null, null]);
      await schliessen();

      // Der Abgleich gehört schon zu einem Konto: Es wird nichts gelöscht.
      final abgleich = (await tester.runAsync(() => _abgleich(db, giro, _tag(7, 31), 200)))!;
      await _oeffne(tester, befunde: [
        Befund(
          art: Befundart.kontozeileOhneKonto,
          bezug: Prueftabelle.kontoabgleiche,
          zeilen: [_zeile(Prueftabelle.kontoabgleiche, kennung: '$abgleich')],
          abhilfen: const {Abhilfe.loeschen},
        ),
      ]);
      await _tippe(tester, _knopf('Löschen'));
      await _tippe(
        tester,
        find.descendant(of: find.byType(AlertDialog), matching: _knopf('Löschen')),
      );
      expect(
        find.text('Nichts gelöscht – die Einträge gehören wieder zu einem Konto.'),
        findsOneWidget,
      );
      expect(
        [for (final a in (await tester.runAsync(() => db.select(db.kontoabgleiche).get()))!) a.id],
        [abgleich],
      );
      await schliessen();
      await beendeApp(tester);
    });

    testWidgets('„Zuordnen …“ und „Anfangsstand entfernen“ melden „Nichts …“, wenn die Karte '
        'veraltet ist', (tester) async {
      late int giro, einkauf, depot;
      final db = await starteApp(
        tester,
        vorbereiten: (db) async {
          giro = await _konto(db, 'Giro Alltag');
          einkauf = await _bewegung(db, _tag(3, 10), kontoId: giro);
          depot = await _konto(
            db,
            'Depot neu',
            art: kontoartTagesgeld,
            position: 3,
            anfangsstand: 500,
            anfangsstandAm: _tag(10, 1),
          );
        },
      );

      await _oeffne(tester, befunde: [
        Befund(
          art: Befundart.bewegungOhneKonto,
          bezug: '99',
          zeilen: [
            _zeile(Prueftabelle.buchungen, kennung: '$einkauf', datum: _tag(3, 10), betrag: 80),
          ],
          abhilfen: const {Abhilfe.zuordnen},
        ),
      ]);
      await _tippe(tester, _knopf('Zuordnen …'));
      await _waehle(tester, 'Girokonto');
      await _tippe(tester, _gefuellt('Zuordnen'));
      expect(
        find.text('Nichts zugeordnet – die Einträge gehören wieder zu einem Konto.'),
        findsOneWidget,
      );
      expect((await tester.runAsync(() => db.select(db.buchungen).getSingle()))!.kontoId, giro);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));

      await _oeffne(tester, befunde: [
        Befund(
          art: Befundart.anfangsstandHalb,
          bezug: 'Depot neu',
          zeilen: [_kontozeile(depot, 'Depot neu', datum: _tag(10, 1))],
          abhilfen: const {Abhilfe.loeschen},
        ),
      ]);
      await _tippe(tester, _knopf('Anfangsstand entfernen'));
      await _tippe(
        tester,
        find.descendant(
          of: find.byType(AlertDialog),
          matching: _knopf('Anfangsstand entfernen'),
        ),
      );
      expect(
        find.text('Nichts entfernt – der Anfangsstand ist inzwischen vollständig oder leer.'),
        findsOneWidget,
      );
      final konto = (await tester.runAsync(
        () => (db.select(db.konten)..where((k) => k.id.equals(depot))).getSingle(),
      ))!;
      expect((konto.anfangsstand, konto.anfangsstandAm), (500.0, _tag(10, 1)));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('ist das gewählte Konto vor dem Festlegen fort, wird nichts festgelegt',
        (tester) async {
      final db = await starteApp(
        tester,
        vorbereiten: (db) => _konto(db, 'Giro Alltag', bestand: true),
      );

      await _oeffne(tester);
      await _tippe(tester, _knopf('Festlegen …'));
      await _tippe(tester, find.text('Giro Alltag'));
      await tester.runAsync(
        () => (db.delete(db.konten)..where((k) => k.name.equals('Giro Alltag'))).go(),
      );
      await tester.pumpAndSettle();
      await _tippe(tester, _gefuellt('Festlegen'));

      expect(find.text('Nichts festgelegt – das Konto gibt es nicht mehr.'), findsOneWidget);
      final konten = (await tester.runAsync(() => db.select(db.konten).get()))!;
      expect([for (final k in konten) (k.name, k.bestand)], [('Girokonto', true)]);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('gibt es vor „Konto anlegen“ schon ein Konto, wird keines angelegt',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) => db.delete(db.konten).go());

      await _oeffne(tester);
      await tester.runAsync(
        () => _konto(db, 'Giro Alltag', position: 1, bestand: true, hauptkonto: true),
      );
      await tester.pumpAndSettle();
      await _tippe(tester, _knopf('Konto anlegen'));

      expect(find.text('Nichts angelegt – es gibt inzwischen ein Konto.'), findsOneWidget);
      final konten = (await tester.runAsync(() => db.select(db.konten).get()))!;
      expect([for (final k in konten) k.name], ['Giro Alltag']);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('die Kategorie einer Buchung vor dem Umstellen trägt mit', (tester) async {
      await starteApp(
        tester,
        vorbereiten: (db) => db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: _tag(4, 2),
              beschreibung: 'Blumen Wochenmarkt',
              kategorie: 'Umbuchung',
              typ: 'Umbuchung (Abgang)',
              betrag: 27.5,
              vorherTyp: const Value('Ausgabe'),
              vorherKategorie: const Value('Blumen'),
            )),
      );

      await _oeffne(tester);
      expect(
        find.text('Kategorie „Blumen“ steht nicht in der Liste der Ausgaben'),
        findsOneWidget,
      );
      expect(
        find.text('Verwendet von 1 Buchung vor dem Umstellen. Der Eintrag behält den Namen, '
            'auswählen lässt er sich nicht mehr.'),
        findsOneWidget,
      );
      expect(_kartenknoepfe(tester), ['Wieder anlegen', 'Ersetzen …']);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    test('ein Konto an mehreren Vermögenspositionen: Titel und Erklärung', () {
      Befundzeile position(int id, String name) => Befundzeile(
            tabelle: Prueftabelle.vermoegenspositionen,
            kennung: '$id',
            bezeichnung: name,
          );
      ({String titel, String erklaerung}) text(List<Befundzeile> zeilen) => befundText(Befund(
            art: Befundart.kontoAnMehrerenPositionen,
            bezug: 'Tagesgeld',
            kontoId: 3,
            zeilen: zeilen,
            abhilfen: const {Abhilfe.loeschen},
          ));

      expect(
        text([position(4, 'Tagesgeld Notgroschen'), position(7, 'Tagesgeld Reserve')]),
        (
          titel: 'Konto „Tagesgeld“ an 2 Vermögenspositionen',
          erklaerung: 'Verknüpft mit „Tagesgeld Notgroschen“ und „Tagesgeld Reserve“. Ein Konto '
              'gehört zu genau einer Position. „Verknüpfung entfernen“ lässt es an „Tagesgeld '
              'Notgroschen“; Stände und Arten der Positionen bleiben.',
        ),
      );
      expect(
        text([
          position(4, 'Tagesgeld Notgroschen'),
          position(7, 'Tagesgeld Reserve'),
          position(9, 'Urlaubskasse'),
        ]),
        (
          titel: 'Konto „Tagesgeld“ an 3 Vermögenspositionen',
          erklaerung: 'Verknüpft mit „Tagesgeld Notgroschen“, „Tagesgeld Reserve“ und '
              '„Urlaubskasse“. Ein Konto gehört zu genau einer Position. „Verknüpfung '
              'entfernen“ lässt es an „Tagesgeld Notgroschen“; Stände und Arten der Positionen '
              'bleiben.',
        ),
      );
    });

    testWidgets('ein Konto an mehreren Vermögenspositionen: „Verknüpfung entfernen“ ohne '
        'Rückfrage, die Meldung als positives Band', (tester) async {
      late int tagesgeld, sparkonto;
      late List<int> positionen;
      final db = await starteApp(
        tester,
        vorbereiten: (db) async {
          tagesgeld = await _konto(db, 'Tagesgeld', art: kontoartTagesgeld);
          sparkonto = await _konto(db, 'Sparkonto', art: kontoartTagesgeld, position: 3);
          positionen = [
            await _position(db, 'Tagesgeld Notgroschen', tagesgeld),
            await _position(db, 'Spar A', sparkonto),
            await _position(db, 'Tagesgeld Reserve', tagesgeld),
            await _position(db, 'Spar B', sparkonto),
            await _position(db, 'Spar C', sparkonto),
          ];
        },
      );
      Future<List<int?>> verknuepft() async => [
            for (final p in (await tester.runAsync(
              () => (db.select(db.vermoegenspositionen)
                    ..orderBy([(p) => OrderingTerm(expression: p.id)]))
                  .get(),
            ))!)
              p.kontoId,
          ];
      Finder band(String text) => find.widgetWithText(Hinweisband, text);
      const einer = '1 Verknüpfung entfernt – „Tagesgeld“ bleibt an „Tagesgeld Notgroschen“.';
      const zwei = '2 Verknüpfungen entfernt – „Sparkonto“ bleibt an „Spar A“.';

      await _oeffne(tester);
      expect(find.text('2 Auffälligkeiten gefunden'), findsOneWidget);
      expect(find.text('Konto „Tagesgeld“ an 2 Vermögenspositionen'), findsOneWidget);
      expect(find.text('Konto „Sparkonto“ an 3 Vermögenspositionen'), findsOneWidget);
      expect(_kartenknoepfe(tester), ['Verknüpfung entfernen', 'Verknüpfung entfernen']);

      await _tippe(tester, _knopf('Verknüpfung entfernen').first);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(band(einer), findsOneWidget);
      expect(tester.widget<Hinweisband>(band(einer)).typ, StatusTyp.positiv);
      expect(find.text('1 Auffälligkeit gefunden'), findsOneWidget);
      // Das Band steht unter dem Ergebnis, über der Liste.
      expect(
        tester.getTopLeft(find.text('1 Auffälligkeit gefunden')).dy,
        lessThan(tester.getTopLeft(band(einer)).dy),
      );
      expect(
        tester.getTopLeft(band(einer)).dy,
        lessThan(tester.getTopLeft(find.text('Konto „Sparkonto“ an 3 Vermögenspositionen')).dy),
      );
      expect(await verknuepft(), [tagesgeld, sparkonto, null, sparkonto, sparkonto]);

      await _tippe(tester, _knopf('Verknüpfung entfernen'));
      expect(band(einer), findsNothing);
      expect(band(zwei), findsOneWidget);
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(await verknuepft(), [tagesgeld, sparkonto, null, null, null]);

      // „Erneut prüfen“ nimmt die Meldung weg.
      await _tippe(tester, _knopf('Erneut prüfen'));
      expect(band(zwei), findsNothing);
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));

      // Eine veraltete Karte: Es wird nichts entfernt, kein Band meldet einen
      // Erfolg, und die neue Prüfung zeigt den Stand.
      await _oeffne(tester, befunde: [
        Befund(
          art: Befundart.kontoAnMehrerenPositionen,
          bezug: 'Tagesgeld',
          kontoId: tagesgeld,
          zeilen: [
            for (final (id, name) in [
              (positionen[0], 'Tagesgeld Notgroschen'),
              (positionen[2], 'Tagesgeld Reserve'),
            ])
              Befundzeile(
                tabelle: Prueftabelle.vermoegenspositionen,
                kennung: '$id',
                bezeichnung: name,
              ),
          ],
          abhilfen: const {Abhilfe.loeschen},
        ),
      ]);
      expect(find.text('Konto „Tagesgeld“ an 2 Vermögenspositionen'), findsOneWidget);
      await _tippe(tester, _knopf('Verknüpfung entfernen'));
      expect(find.byType(Hinweisband), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('Konto „Tagesgeld“ an 2 Vermögenspositionen'), findsNothing);
      expect(find.text('Alles in Ordnung'), findsOneWidget);
      expect(await verknuepft(), [tagesgeld, sparkonto, null, null, null]);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('ein Konto an mehreren Vermögenspositionen öffnet nach einem Update nichts von '
        'selbst', (tester) async {
      final db = await starteApp(
        tester,
        vorbereiten: (db) async {
          final tagesgeld = await _konto(db, 'Tagesgeld', art: kontoartTagesgeld);
          await _position(db, 'Tagesgeld Notgroschen', tagesgeld);
          await _position(db, 'Tagesgeld Reserve', tagesgeld);
        },
        datenpruefung: true,
      );

      expect(find.byType(Dialog), findsNothing);
      expect(
        await tester.runAsync(() => db.einstellung(Einstellung.datenGeprueftStand)),
        '${AppDatenbank.schema}',
      );
      // Geöffnet zeigt der Dialog den Befund.
      await _oeffne(tester);
      expect(find.text('Konto „Tagesgeld“ an 2 Vermögenspositionen'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });

    testWidgets('„Zuordnen …“ an einer Vermögensposition: keine Kreditkarte, kein schon '
        'verknüpftes Konto; bei mehreren Positionen nur „Verweis entfernen“', (tester) async {
      late int depot, reserve;
      await starteApp(
        tester,
        vorbereiten: (db) async {
          final tagesgeld = await _konto(db, 'Tagesgeld', art: kontoartTagesgeld);
          await _konto(db, 'Visa', art: kontoartKreditkarte, position: 3);
          await _konto(db, 'Sparkonto', art: kontoartTagesgeld, position: 4);
          await _position(db, 'Tagesgeld Notgroschen', tagesgeld);
          depot = await _position(db, 'Depot alt', 77);
          reserve = await _position(db, 'Reserve alt', 78);
        },
      );

      await _oeffne(tester);
      expect(find.text('1 Vermögensposition nennt ein Konto, das es nicht gibt'), findsNWidgets(2));
      expect(
        _kartenknoepfe(tester),
        ['Zuordnen …', 'Verweis entfernen', 'Zuordnen …', 'Verweis entfernen'],
      );
      await _tippe(tester, _knopf('Zuordnen …').first);
      expect(_kontenZurWahl(tester), ['Girokonto', 'Sparkonto']);
      await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));

      // Zwei Positionen in einem Befund bekämen dasselbe Konto: kein „Zuordnen …“.
      await _oeffne(tester, befunde: [
        Befund(
          art: Befundart.kontoverweisUnbekannt,
          bezug: '77',
          zeilen: [
            _zeile(Prueftabelle.vermoegenspositionen, kennung: '$depot'),
            _zeile(Prueftabelle.vermoegenspositionen, kennung: '$reserve'),
          ],
          abhilfen: const {Abhilfe.zuordnen, Abhilfe.loeschen},
        ),
      ]);
      expect(
        find.text('2 Vermögenspositionen nennen ein Konto, das es nicht gibt'),
        findsOneWidget,
      );
      expect(_kartenknoepfe(tester), ['Verweis entfernen']);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));
      await beendeApp(tester);
    });
  });
}

/// Eine Vermögensposition, mit [konto] verknüpft.
Future<int> _position(AppDatenbank db, String bezeichnung, int? konto) =>
    db.into(db.vermoegenspositionen).insert(VermoegenspositionenCompanion.insert(
          bezeichnung: bezeichnung,
          art: 'Tagesgeld',
          stand: 1000,
          kontoId: Value(konto),
        ));

Befundzeile _kontozeile(int id, String name, {DateTime? datum, double? betrag}) => Befundzeile(
      tabelle: Prueftabelle.konten,
      kennung: '$id',
      bezeichnung: name,
      datum: datum,
      betrag: betrag,
    );

/// Ein weiteres Konto hinter dem Konto aus der Umstellung „Girokonto“, das
/// eine neue Datenbank an Position 1 mitbringt.
Future<int> _konto(
  AppDatenbank db,
  String name, {
  String art = kontoartGirokonto,
  int position = 2,
  bool bestand = false,
  bool hauptkonto = false,
  DateTime? geschlossenAm,
  double? anfangsstand,
  DateTime? anfangsstandAm,
}) =>
    db.into(db.konten).insert(KontenCompanion.insert(
          name: name,
          art: art,
          position: Value(position),
          bestand: Value(bestand),
          hauptkonto: Value(hauptkonto),
          geschlossenAm: Value(geschlossenAm),
          anfangsstand: Value(anfangsstand),
          anfangsstandAm: Value(anfangsstandAm),
        ));

/// Eine Buchung, ohne Angabe eine Ausgabe über 80,00 € ohne Konto.
Future<int> _bewegung(
  AppDatenbank db,
  DateTime datum, {
  int? kontoId,
  int? gegenkontoId,
  String typ = 'Ausgabe',
  String beschreibung = 'Wocheneinkauf',
  double betrag = 80,
}) =>
    db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: datum,
          beschreibung: beschreibung,
          kategorie: 'Lebensmittel',
          typ: typ,
          betrag: betrag,
          kontoId: Value(kontoId),
          gegenkontoId: Value(gegenkontoId),
        ));

Future<int> _abgleich(AppDatenbank db, int kontoId, DateTime datum, double kontostand) =>
    db.into(db.kontoabgleiche).insert(KontoabgleicheCompanion.insert(
          kontoId: kontoId,
          datum: datum,
          kontostand: kontostand,
        ));

Finder _gefuellt(String text) => find.widgetWithText(FilledButton, text);

/// Die Texte der Textknöpfe unter [wo].
List<String?> _knopftexte(WidgetTester tester, Finder wo) => [
      for (final k in tester.widgetList<TextButton>(
        find.descendant(of: wo, matching: find.byType(TextButton)),
      ))
        (k.child! as Text).data,
    ];

/// Die Knöpfe auf den Karten des Dialogs „Daten prüfen“.
List<String?> _kartenknoepfe(WidgetTester tester) => _knopftexte(
      tester,
      find.descendant(
        of: find.byType(DatenpruefungDialog),
        matching: find.byType(SingleChildScrollView),
      ),
    );

/// Die Konten im Unterdialog „Festlegen“, wie sie zur Wahl stehen.
List<String?> _auswahl(WidgetTester tester) => [
      for (final r in tester.widgetList<RadioListTile<int>>(find.byType(RadioListTile<int>)))
        (r.title! as Text).data,
    ];

/// Das Konto, das im Unterdialog „Festlegen“ gewählt ist.
int? _gewaehlt(WidgetTester tester) =>
    tester.widget<RadioGroup<int>>(find.byType(RadioGroup<int>)).groupValue;

/// Die Konten im Unterdialog „Konto zuordnen“, wie sie zur Wahl stehen.
List<String?> _kontenZurWahl(WidgetTester tester) => [
      for (final i in tester.widget<DropdownButton<int>>(find.byType(DropdownButton<int>)).items!)
        (i.child as Text).data,
    ];

/// Die zweiten Zeilen im Unterdialog mit einer Auswahl; leer, wo keine steht.
List<String> _zusaetze(WidgetTester tester) => [
      for (final r in tester.widgetList<RadioListTile<int>>(find.byType(RadioListTile<int>)))
        (r.subtitle as Text?)?.data ?? '',
    ];
