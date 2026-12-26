// Der Dialog „Kontoauszug einlesen“ mit mehreren Konten (Beispielhaushalt)
// und mit einem Konto.
import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kontoimport_repository.dart';
import 'package:finanzplanung/domain/kontoimport/importformat.dart';
import 'package:finanzplanung/domain/kontoimport/kontoauszug.dart';
import 'package:finanzplanung/domain/kontoimport/kontoimport.dart' show Umsatz;
import 'package:finanzplanung/domain/kontoimport/wiedererkennung.dart';
import 'package:finanzplanung/ui/haushaltsbuch/dateiwahl.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontoauszug_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontoimport_anbieter.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/dialograhmen.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/zahlungen/zahlungen_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'beispielhaushalt.dart';
import 'test_app.dart';

const _kopf =
    'Buchungstag;Valuta;Name Zahlungsbeteiligter;Verwendungszweck;Umsatzstatus;Betrag (EUR)';

/// Die Spalten von [_kopf] nach ihrer Stelle.
const _buchungstag = 0, _valuta = 1, _empfaenger = 2;

/// Die IBAN von „Giro Alltag“ (Kennung 4471) im Kopf der Datei.
const _giroIban = 'IBAN;DE00 1234 5678 0000 0044 71';

String _zeile(
  String tag,
  String zweck,
  String betrag, {
  String name = '',
  String status = 'Gebucht',
  String? valuta,
}) =>
    '$tag;${valuta ?? tag};$name;$zweck;$status;$betrag';

List<int> _csv(List<String> zeilen, {List<String> vorspann = const [], String kopf = _kopf}) =>
    utf8.encode([...vorspann, kopf, ...zeilen].join('\n'));

/// Der Novemberauszug von „Giro Alltag“: zehn lesbare Umsätze, davon die fünf
/// offenen der Importliste, ein vorgemerkter und der Stand laut Bank.
final _giroNovember = _csv(vorspann: [
  _giroIban,
  '"Kontostand vom 19.11.2026:";"3.429,31 €"',
], [
  _zeile('02.11.2026', 'Gehalt November', '3.250,00', name: 'Muster GmbH'),
  _zeile('02.11.2026', 'Uebertrag Haushaltskonto', '-400,00'),
  _zeile('03.11.2026', 'Sparrate Tagesgeld', '-300,00'),
  _zeile('05.11.2026', 'Miete November', '-1.150,00'),
  _zeile('10.11.2026', 'Supermarkt Einkauf', '-45,10'),
  _zeile('16.11.2026', 'Baeckerei Korn Filiale 3', '-6,80'),
  _zeile('17.11.2026', 'Tankstelle Nord Kartenzahlung', '-58,20'),
  _zeile('17.11.2026', 'Ruecklastschrift Fitnessstudio Aktiv', '29,90'),
  _zeile('18.11.2026', 'Muster AG Versicherung Hausrat 11/2026', '-14,90'),
  _zeile('18.11.2026', 'Muster Telekom Mobilfunk 11/2026', '-19,99'),
  _zeile('19.11.2026', 'Kiosk am Bahnhof', '-3,50', status: 'vorgemerkt'),
]);

/// Ein Auszug ohne IBAN mit einer unlesbaren und einer vorgemerkten Zeile.
final _ohneIban = _csv([
  _zeile('05.10.2026', 'Wochenmarkt', '-23,40'),
  _zeile('12.10.2026', 'Drogerie', '-8,15'),
  _zeile('14.10.2026', 'Kiosk', '-2,00', status: 'vorgemerkt'),
  _zeile('', 'Zwischensumme', '', status: ''),
]);

/// Eine Kreditkarte, deren Bank Abbuchungen ohne Minus liefert.
final _visaOhneMinus = _csv([
  _zeile('07.11.2026', 'Online-Shop Bestellung', '189,99'),
  _zeile('08.11.2026', 'Bahn Ticket Online', '49,90'),
  _zeile('09.11.2026', 'Apotheke am Markt', '23,80'),
  _zeile('10.11.2026', 'Tankstelle Sued', '55,06'),
  _zeile('11.11.2026', 'Buchhandlung', '12,00'),
  _zeile('12.11.2026', 'Cafe am Platz', '7,50'),
  _zeile('14.11.2026', 'Ausgleich Abrechnung', '-297,15'),
]);

/// Sechs Umsätze vor dem Anfangsstand des Haushaltskontos, drei danach.
final _haushaltJuli = _csv([
  _zeile('15.06.2026', 'Wochenmarkt Juni', '-50,00'),
  _zeile('18.06.2026', 'Getraenke Juni', '-40,00'),
  _zeile('20.06.2026', 'Drogerie Juni', '-30,00'),
  _zeile('24.06.2026', 'Baeckerei Juni', '-42,30'),
  _zeile('27.06.2026', 'Kiosk Juni', '-25,00'),
  _zeile('30.06.2026', 'Apotheke Juni', '-25,00'),
  _zeile('01.07.2026', 'Wochenmarkt Juli', '-10,00'),
  _zeile('05.07.2026', 'Drogerie Juli', '-20,00'),
  _zeile('10.07.2026', 'Baeckerei Juli', '-5,00'),
]);

/// Die Datei, die der nächste Klick auf „CSV-Datei wählen“ liefert.
Datei? _naechste;

Override get _dateiwahl => dateiwahlProvider.overrideWithValue(() async => _naechste);

/// Der Beispielhaushalt; [dazu] schreibt vor dem Start weitere Daten.
Future<(AppDatenbank, Beispielkonten)> _starte(
  WidgetTester tester, {
  Future<void> Function(AppDatenbank db, Beispielkonten konten)? dazu,
  List<Override> ueberschreiben = const [],
}) async {
  late Beispielkonten konten;
  final db = await starteApp(
    tester,
    uhr: () => beispielUhrzeit,
    ueberschreiben: [
      stichtagProvider.overrideWithValue(beispielStichtag),
      _dateiwahl,
      ...ueberschreiben,
    ],
    vorbereiten: (db) async {
      konten = await legeBeispielhaushaltAn(db);
      await dazu?.call(db, konten);
    },
  );
  return (db, konten);
}

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Wählt im Kontoimport die Datei [name] und öffnet damit den Dialog.
Future<void> _lies(WidgetTester tester, String name, List<int> bytes) async {
  _naechste = (name: name, bytes: bytes);
  if (find.text('CSV-Datei wählen').evaluate().isEmpty) {
    await _tippe(
      tester,
      find.descendant(of: find.byType(Seitenleiste), matching: find.text('Haushaltsbuch')),
    );
    await _tippe(tester, find.text('Kontoimport'));
  }
  await _tippe(tester, find.text('CSV-Datei wählen').first);
  expect(find.text('Kontoauszug einlesen'), findsOneWidget);
}

/// Öffnet den Dialog ohne die Ansicht und liefert, was er zurückgibt.
Future<Future<Einleseergebnis?>> _direkt(
  WidgetTester tester,
  String name,
  List<int> bytes,
) async {
  final ergebnis = showDialog<Einleseergebnis>(
    context: tester.element(find.byType(Scaffold).first),
    builder: (_) => KontoauszugDialog(
      dateiname: name,
      auszug: Kontoauszug.lesen(textAusBytes(bytes)),
    ),
  );
  await tester.pumpAndSettle();
  return ergebnis;
}

Finder _imDialog(Finder f) => find.descendant(of: find.byType(Dialog), matching: f);

Finder _feld(String bezeichnung) =>
    _imDialog(find.widgetWithText(DropdownButtonFormField<int>, bezeichnung));

int? _wert(WidgetTester tester, String bezeichnung) =>
    tester.state<FormFieldState<int>>(_feld(bezeichnung)).value;

Future<void> _waehle(WidgetTester tester, String bezeichnung, String wert) async {
  await _tippe(tester, _feld(bezeichnung));
  await _tippe(tester, find.text(wert).last);
}

/// Die Hinweissätze unter der Vorschau (der letzte Erklärtext des Dialogs).
String _hinweise(WidgetTester tester) =>
    switch (tester.widget(_imDialog(find.byKey(const ValueKey('einlesehinweise'))))) {
      Dialoghinweis(:final text) => text,
      Text(:final data) => data!,
      final andere => throw StateError('Unerwartet: $andere'),
    };

/// Der Überblick über der Zuordnung.
String _ueberblick(WidgetTester tester) =>
    tester.widgetList<Dialoghinweis>(_imDialog(find.byType(Dialoghinweis))).first.text;

FilledButton _hauptknopf(WidgetTester tester) =>
    tester.widget<FilledButton>(_imDialog(find.byType(FilledButton)));

String _knopftext(WidgetTester tester) => (_hauptknopf(tester).child! as Text).data!;

bool _knopfFrei(WidgetTester tester) => _hauptknopf(tester).onPressed != null;

CheckboxListTile _kaestchen(WidgetTester tester, String titel) =>
    tester.widget<CheckboxListTile>(_imDialog(find.widgetWithText(CheckboxListTile, titel)));

Future<List<T>> _lese<T>(WidgetTester tester, Future<List<T>> Function() lesen) async =>
    (await tester.runAsync(lesen))!;

Future<List<ImportlaufZeile>> _laeufe(WidgetTester tester, AppDatenbank db) => _lese(
      tester,
      () => (db.select(db.importlaeufe)..orderBy([(l) => OrderingTerm(expression: l.id)])).get(),
    );

Future<List<ImportZeile>> _importzeilen(WidgetTester tester, AppDatenbank db) => _lese(
      tester,
      () => (db.select(db.importzeilen)..orderBy([(z) => OrderingTerm(expression: z.id)])).get(),
    );

/// Ein Einlesevorgang mit dem gemerkten Format [format].
Future<int> _laufMit(AppDatenbank db, int kontoId, String format) =>
    db.into(db.importlaeufe).insert(ImportlaeufeCompanion.insert(
          kontoId: kontoId,
          eingelesenAm: DateTime.utc(2026, 10, 2),
          von: DateTime.utc(2026, 9, 1),
          bis: DateTime.utc(2026, 9, 30),
          importformat: Value(format),
        ));

/// Das Format von [bytes] mit der Zuordnung, die [aendern] aus dem Vorschlag macht.
String _format(List<int> bytes, [Spaltenzuordnung Function(Spaltenzuordnung)? aendern]) {
  final auszug = Kontoauszug.lesen(textAusBytes(bytes));
  final z = aendern == null ? auszug.vorschlag : aendern(auszug.vorschlag);
  return Importformat.aus(z, auszug).zuJson();
}

/// Hält das Einlesen an, bis [frei] fertig ist.
class _LangsamesEinlesen extends KontoimportRepository {
  _LangsamesEinlesen(super.db, this.frei);

  final Completer<void> frei;

  @override
  Future<int> dateiEinlesen({
    required int kontoId,
    required ImportlaeufeCompanion lauf,
    required List<Umsatz> zeilen,
    required List<int> wiederAufgenommen,
  }) async {
    await frei.future;
    return super.dateiEinlesen(
      kontoId: kontoId,
      lauf: lauf,
      zeilen: zeilen,
      wiederAufgenommen: wiederAufgenommen,
    );
  }
}

void main() {
  setUp(() => _naechste = null);

  testWidgets('ohne passende IBAN ist kein Konto gewählt; eine Wahl von Hand bleibt Pflichtfeld',
      (tester) async {
    await _starte(tester);
    await _lies(tester, 'haushalt.csv', _ohneIban);

    expect(_wert(tester, 'Konto der Datei'), isNull);
    expect(_imDialog(find.text('Pflichtfeld – an ihm hängen Spalten und Vorzeichen')),
        findsOneWidget);
    expect(_knopftext(tester), 'Einlesen');
    expect(_knopfFrei(tester), isFalse);
    expect(
      _hinweise(tester),
      'Eine Zeile ohne Datum oder Betrag wird übersprungen.\n'
      'Ein vorgemerkter Umsatz wird übersprungen.',
    );
    // Die Zählzeile zählt alle lesbaren Umsätze der Datei.
    expect(_imDialog(find.text('2 Abbuchungen, 0 Eingänge')), findsOneWidget);

    await _waehle(tester, 'Konto der Datei', 'Haushaltskonto');
    expect(_imDialog(find.text('Pflichtfeld – an ihm hängen Spalten und Vorzeichen')),
        findsOneWidget);
    expect(_knopftext(tester), '2 Umsätze einlesen');
    expect(_knopfFrei(tester), isTrue);
    await beendeApp(tester);
  });

  testWidgets('die IBAN in der Datei wählt das Konto vor', (tester) async {
    final (_, konten) = await _starte(tester);
    await _lies(tester, 'giro_2026-11.csv', _giroNovember);

    expect(_wert(tester, 'Konto der Datei'), konten.giro);
    expect(_imDialog(find.text('erkannt an der IBAN in der Datei')), findsOneWidget);

    await _waehle(tester, 'Konto der Datei', 'Visa Beispielbank');
    expect(_wert(tester, 'Konto der Datei'), konten.visa);
    expect(_imDialog(find.text('Die IBAN in der Datei gehört zu „Giro Alltag“.')),
        findsOneWidget);

    await _waehle(tester, 'Konto der Datei', 'Giro Alltag');
    expect(_imDialog(find.text('erkannt an der IBAN in der Datei')), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein geschlossenes Konto steht mit Datum in der Liste und lässt sich wählen',
      (tester) async {
    final (_, konten) = await _starte(tester);
    await _lies(tester, 'karte.csv', _ohneIban);

    await _tippe(tester, _feld('Konto der Datei'));
    expect(find.text('Karte alt (geschlossen am 31.03.2026)'), findsWidgets);
    await _tippe(tester, find.text('Karte alt (geschlossen am 31.03.2026)').last);
    expect(_wert(tester, 'Konto der Datei'), konten.karteAlt);
    await beendeApp(tester);
  });

  testWidgets('mit einem Konto: kein Kontofeld, aber Betragswahl und Kästchen, 700 breit',
      (tester) async {
    await starteApp(tester, ueberschreiben: [_dateiwahl]);
    await _lies(tester, 'umsaetze.csv', _ohneIban);

    expect(_feld('Konto der Datei'), findsNothing);
    final wahl =
        tester.widget<SegmentedButton<bool>>(_imDialog(find.byType(SegmentedButton<bool>)));
    expect(wahl.selected, {false});
    expect(_imDialog(find.text('in einer Spalte')), findsOneWidget);
    expect(_imDialog(find.text('Vorzeichen umkehren')), findsOneWidget);
    expect(tester.widget<Dialograhmen>(find.byType(Dialograhmen)).breite, 700);
    expect(tester.getSize(_imDialog(find.byType(Form))).width, 700 - 2 * 24);
    expect(_knopftext(tester), '2 Umsätze einlesen');
    await beendeApp(tester);
  });

  testWidgets('ein vorgemerkter Umsatz wird übersprungen und steht als eigener Satz',
      (tester) async {
    await _starte(tester);
    await _lies(tester, 'giro_2026-11.csv', _giroNovember);

    expect(
      _ueberblick(tester),
      '„giro_2026-11.csv“: 10 Umsätze vom 02.11.2026 bis 18.11.2026. Stimmt die Zuordnung '
      'der Spalten?',
    );
    expect(_hinweise(tester).split('\n'), [
      '5 Umsätze stehen schon in der Importliste und kommen nicht doppelt hinein.',
      'Ein vorgemerkter Umsatz wird übersprungen.',
    ]);
    expect(_imDialog(find.text('8 Abbuchungen, 2 Eingänge')), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Kreditkarte ohne Minus: Warnsatz, bis „Vorzeichen umkehren“ an ist', (tester) async {
    await _starte(tester);
    await _lies(tester, 'visa.csv', _visaOhneMinus);
    await _waehle(tester, 'Konto der Datei', 'Visa Beispielbank');

    const warnsatz = 'Bei einer Kreditkarte sind Abbuchungen fast immer in der Überzahl. Liefert '
        'die Bank Umsätze ohne Minus, schalte „Vorzeichen umkehren“ ein.';
    expect(_imDialog(find.text('Eine Abbuchung, 6 Eingänge')), findsOneWidget);
    expect(_imDialog(find.text(warnsatz)), findsOneWidget);
    expect(_imDialog(find.text(euroMitVorzeichen(189.99))), findsOneWidget);

    await _tippe(tester, _imDialog(find.text('Vorzeichen umkehren')));
    expect(_imDialog(find.text('6 Abbuchungen, ein Eingang')), findsOneWidget);
    expect(_imDialog(find.text(warnsatz)), findsNothing);
    expect(_imDialog(find.text(euroMitVorzeichen(-189.99))), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('„Vorzeichen umkehren“ wird gemerkt; gespeichert wird das Vorzeichen der App',
      (tester) async {
    final (db, konten) = await _starte(tester);
    await _lies(tester, 'visa.csv', _visaOhneMinus);
    await _waehle(tester, 'Konto der Datei', 'Visa Beispielbank');
    await _tippe(tester, _imDialog(find.text('Vorzeichen umkehren')));
    expect(_imDialog(find.text('Vorzeichen werden umgekehrt (gemerkt).')), findsNothing);
    await _tippe(tester, find.text('7 Umsätze einlesen'));
    expect(find.text('7 Umsätze eingelesen.'), findsOneWidget);

    final zeilen = [
      for (final z in await _importzeilen(tester, db))
        if (z.kontoId == konten.visa) (z.verwendungszweck, z.betrag),
    ];
    expect(zeilen.first, ('Online-Shop Bestellung', -189.99));
    expect(zeilen.last, ('Ausgleich Abrechnung', 297.15));
    expect(zeilen.where((z) => z.$2 < 0), hasLength(6));

    await _lies(tester, 'visa_2.csv', _csv([
      _zeile('16.11.2026', 'Baumarkt', '34,99'),
      _zeile('17.11.2026', 'Kino', '12,00'),
    ]));
    expect(_wert(tester, 'Konto der Datei'), isNull);
    await _waehle(tester, 'Konto der Datei', 'Visa Beispielbank');
    expect(_kaestchen(tester, 'Vorzeichen umkehren').value, isTrue);
    expect(_imDialog(find.text('Vorzeichen werden umgekehrt (gemerkt).')), findsOneWidget);
    expect(_imDialog(find.text('2 Abbuchungen, 0 Eingänge')), findsOneWidget);

    await _tippe(tester, _imDialog(find.text('Vorzeichen umkehren')));
    expect(_imDialog(find.text('Vorzeichen werden umgekehrt (gemerkt).')), findsNothing);
    await _tippe(tester, _imDialog(find.text('Vorzeichen umkehren')));
    // Von Hand geschaltet: Der Satz kommt erst mit der nächsten Formatwahl wieder.
    expect(_imDialog(find.text('Vorzeichen werden umgekehrt (gemerkt).')), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('das gemerkte Format gilt je Konto; die Felder zeigen nach jeder Wahl die Spalte',
      (tester) async {
    final datei = _csv(vorspann: [_giroIban], [
      _zeile('02.10.2026', 'Valuta später', '-10,00', valuta: '05.10.2026'),
      _zeile('03.10.2026', 'Noch einer', '-11,00', valuta: '06.10.2026'),
    ]);
    await _starte(tester, dazu: (db, konten) async {
      await _laufMit(db, konten.giro, _format(datei, (z) => z.mit(datum: _valuta)));
    });
    await _lies(tester, 'giro.csv', datei);

    expect(_wert(tester, 'Buchungstag'), _valuta);
    expect(_imDialog(find.text('05.10.2026')), findsOneWidget);

    await _waehle(tester, 'Konto der Datei', 'Tagesgeld Beispielbank');
    expect(_wert(tester, 'Buchungstag'), _buchungstag);
    expect(_imDialog(find.text('02.10.2026')), findsOneWidget);
    expect(_imDialog(find.text('05.10.2026')), findsNothing);

    await _waehle(tester, 'Konto der Datei', 'Giro Alltag');
    expect(_wert(tester, 'Buchungstag'), _valuta);
    expect(_imDialog(find.text('05.10.2026')), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('fehlt eine gemerkte Wahlspalte, sagt es der letzte Satz', (tester) async {
    final mitStatus = _csv([_zeile('02.10.2026', 'Alt', '-1,00')]);
    final ohneStatus = utf8.encode(
      'Buchungstag;Valuta;Name Zahlungsbeteiligter;Verwendungszweck;Betrag (EUR)\n'
      '02.11.2026;02.11.2026;;Neu;-2,00\n',
    );
    await _starte(tester, dazu: (db, konten) async {
      await _laufMit(db, konten.haushalt, _format(mitStatus));
    });
    await _lies(tester, 'haushalt.csv', ohneStatus);
    await _waehle(tester, 'Konto der Datei', 'Haushaltskonto');

    expect(_imDialog(find.byType(Hinweisband)), findsNothing);
    expect(
      _hinweise(tester).split('\n').last,
      'Die gemerkte Spalte „Umsatzstatus“ fehlt in dieser Datei – dafür gilt der Vorschlag.',
    );
    await beendeApp(tester);
  });

  testWidgets('fehlt eine gemerkte Pflichtspalte, steht das Band bis zur nächsten Formatwahl',
      (tester) async {
    final neu = utf8.encode(
      'Buchungsdatum;Valuta;Name Zahlungsbeteiligter;Verwendungszweck;Umsatzstatus;'
      'Betrag (EUR)\n'
      '02.11.2026;02.11.2026;;Neu;Gebucht;-2,00\n',
    );
    await _starte(tester, dazu: (db, konten) async {
      await _laufMit(db, konten.haushalt, _format(_ohneIban));
    });
    await _lies(tester, 'haushalt.csv', neu);
    await _waehle(tester, 'Konto der Datei', 'Haushaltskonto');

    const band = 'Diese Datei hat andere Spalten als beim letzten Mal („Buchungstag“ fehlt). Die '
        'Zuordnung ist neu vorgeschlagen – prüfe sie an der Vorschau.';
    expect(tester.widget<Hinweisband>(_imDialog(find.byType(Hinweisband))).text, band);
    expect(
      tester.getTopLeft(_imDialog(find.byType(Hinweisband))).dy,
      lessThan(tester.getTopLeft(_feld('Buchungstag')).dy),
    );

    await _waehle(tester, 'Empfänger', '–');
    expect(tester.widget<Hinweisband>(_imDialog(find.byType(Hinweisband))).text, band);

    await _waehle(tester, 'Konto der Datei', 'Tagesgeld Beispielbank');
    expect(_imDialog(find.byType(Hinweisband)), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('vor dem Anfangsstand und nach dem Schließen wird nichts eingelesen',
      (tester) async {
    final (db, konten) = await _starte(tester);
    await _lies(tester, 'haushalt_2026-07.csv', _haushaltJuli);
    await _waehle(tester, 'Konto der Datei', 'Haushaltskonto');

    expect(
      _hinweise(tester).split('\n'),
      contains('6 Umsätze vor dem Anfangsstand am 01.07.2026 werden nicht eingelesen – '
          'zusammen ${euro(-212.3)}.'),
    );
    expect(_knopftext(tester), '3 Umsätze einlesen');
    await _tippe(tester, find.text('3 Umsätze einlesen'));

    var lauf = (await _laeufe(tester, db)).last;
    expect(lauf.kontoId, konten.haushalt);
    expect((lauf.gelesen, lauf.neu, lauf.bekannt, lauf.vorAnfang, lauf.nachSchluss),
        (9, 3, 0, 6, 0));
    expect((lauf.von, lauf.bis), (DateTime.utc(2026, 6, 15), DateTime.utc(2026, 7, 10)));

    await _lies(tester, 'karte.csv', _csv([
      _zeile('10.03.2026', 'Jahresgebuehr', '-12,90'),
      _zeile('20.03.2026', 'Tankstelle', '-30,00'),
      _zeile('02.04.2026', 'Nachbuchung eins', '-1,00'),
      _zeile('05.04.2026', 'Nachbuchung zwei', '-2,00'),
      _zeile('08.04.2026', 'Nachbuchung drei', '-3,00'),
      _zeile('12.04.2026', 'Nachbuchung vier', '-4,00'),
    ]));
    await _waehle(tester, 'Konto der Datei', 'Karte alt (geschlossen am 31.03.2026)');
    expect(
      _hinweise(tester).split('\n'),
      contains('4 Umsätze nach dem Schließen am 31.03.2026 werden nicht eingelesen.'),
    );
    await _tippe(tester, find.text('2 Umsätze einlesen'));

    lauf = (await _laeufe(tester, db)).last;
    expect(lauf.kontoId, konten.karteAlt);
    expect((lauf.gelesen, lauf.neu, lauf.bekannt, lauf.vorAnfang, lauf.nachSchluss),
        (6, 2, 0, 0, 4));
    expect((lauf.von, lauf.bis), (DateTime.utc(2026, 3, 10), DateTime.utc(2026, 4, 12)));
    for (final l in await _laeufe(tester, db)) {
      expect(l.gelesen, l.neu + l.bekannt + l.vorAnfang + l.nachSchluss);
    }
    await beendeApp(tester);
  });

  testWidgets('früher verarbeitete Umsätze kommen nicht wieder; entfernte lassen sich '
      'wieder aufnehmen', (tester) async {
    late int entferntId;
    final (db, konten) = await _starte(tester, dazu: (db, konten) async {
      await _gedaechtnis(db, konten.giro);
      entferntId = (await (db.select(db.importverlauf)
                ..where((v) => v.status.equals(verlaufEntfernt)))
              .getSingle())
          .id;
    });
    await _lies(tester, 'giro_2026-10.csv', _giroOktober);

    expect(
      _hinweise(tester),
      '7 Umsätze wurden schon früher verarbeitet und kommen nicht wieder (davon 1 entfernt).',
    );
    const schalter = 'Einen früher entfernten Umsatz wieder aufnehmen';
    expect(_kaestchen(tester, schalter).value, isFalse);
    expect(_knopftext(tester), '2 Umsätze einlesen');
    // Der Schalter steht direkt unter den Sätzen, erst danach der Abstand zu
    // den Knöpfen.
    final saetze = tester.getRect(_imDialog(find.byKey(const ValueKey('einlesehinweise'))));
    final kaestchen = tester.getRect(_imDialog(find.widgetWithText(CheckboxListTile, schalter)));
    expect(kaestchen.top - saetze.bottom, lessThan(4));
    expect(
      tester.getRect(_imDialog(find.text('Abbrechen'))).top - kaestchen.bottom,
      greaterThanOrEqualTo(20),
    );

    await _tippe(tester, _imDialog(find.text(schalter)));
    expect(
      _hinweise(tester),
      '6 Umsätze wurden schon früher verarbeitet und kommen nicht wieder.',
    );
    expect(_knopftext(tester), '3 Umsätze einlesen');
    await _tippe(tester, find.text('3 Umsätze einlesen'));

    final verlauf = await _lese(tester, () => db.select(db.importverlauf).get());
    expect(verlauf.map((v) => v.id), isNot(contains(entferntId)));
    expect(verlauf, hasLength(6));
    final lauf = (await _laeufe(tester, db)).last;
    expect([
      for (final z in await _importzeilen(tester, db))
        if (z.importlaufId == lauf.id) z.verwendungszweck,
    ], ['Neu A', 'Entfernt B', 'Neu C']);
    expect((lauf.kontoId, lauf.neu, lauf.bekannt), (konten.giro, 3, 6));
    await beendeApp(tester);
  });

  testWidgets('Sätze zum abgestimmten Zeitraum und zum abgeschlossenen Jahr', (tester) async {
    await _starte(tester);
    await _lies(tester, 'haushalt.csv', _csv([
      _zeile('03.07.2026', 'Wochenmarkt', '-10,00'),
      _zeile('15.08.2026', 'Drogerie', '-20,00'),
      _zeile('30.09.2026', 'Baeckerei', '-5,00'),
      _zeile('01.10.2026', 'Kiosk', '-1,00'),
    ]));
    await _waehle(tester, 'Konto der Datei', 'Haushaltskonto');
    expect(
      _hinweise(tester),
      '3 neue Umsätze liegen vor „abgestimmt bis 30.09.2026“ – der Abgleich stimmt danach nicht '
      'mehr.',
    );
    await beendeApp(tester);

    await starteApp(tester, ueberschreiben: [
      _dateiwahl,
      festgehaltenProvider.overrideWithValue((jahre: [2025], staende: <DateTime>[])),
    ]);
    await _lies(tester, 'alt.csv', _csv([
      _zeile('10.12.2025', 'Geschenk', '-30,00'),
      _zeile('15.12.2025', 'Weihnachtsmarkt', '-12,00'),
      _zeile('05.01.2026', 'Neujahr', '-3,00'),
    ]));
    expect(
      _hinweise(tester),
      '2 neue Umsätze fallen in das abgeschlossene Jahr 2025 – das Archiv behält seine Zahlen.',
    );
    await beendeApp(tester);
  });

  testWidgets('der Einlesevorgang hält Stand laut Bank, Format und Zahlen fest', (tester) async {
    final (db, konten) = await _starte(tester);
    final laeufeVorher = (await _laeufe(tester, db)).length;
    await _lies(tester, 'giro_2026-11.csv', _giroNovember);
    await _tippe(tester, find.text('5 Umsätze einlesen'));
    expect(find.text('Kontoauszug einlesen'), findsNothing);
    expect(find.text('5 Umsätze eingelesen.'), findsOneWidget);

    final laeufe = await _laeufe(tester, db);
    expect(laeufe, hasLength(laeufeVorher + 1));
    final lauf = laeufe.last;
    expect(lauf.kontoId, konten.giro);
    expect(lauf.dateiname, 'giro_2026-11.csv');
    expect(lauf.eingelesenAm, beispielStichtag);
    expect((lauf.von, lauf.bis), (DateTime.utc(2026, 11, 2), DateTime.utc(2026, 11, 18)));
    expect(
      (lauf.gelesen, lauf.neu, lauf.bekannt, lauf.vorgemerkt, lauf.uebersprungen),
      (10, 5, 5, 1, 0),
    );
    expect((lauf.vorAnfang, lauf.nachSchluss), (0, 0));
    expect(lauf.bankstand, closeTo(3429.31, 0.001));
    expect(lauf.bankstandAm, DateTime.utc(2026, 11, 19));
    expect(lauf.importformat, _format(_giroNovember));
    expect([
      for (final z in await _importzeilen(tester, db))
        if (z.importlaufId == lauf.id) (z.verwendungszweck, z.kontoId),
    ], [
      ('Muster GmbH Gehalt November', konten.giro),
      ('Uebertrag Haushaltskonto', konten.giro),
      ('Sparrate Tagesgeld', konten.giro),
      ('Miete November', konten.giro),
      ('Supermarkt Einkauf', konten.giro),
    ]);

    // Der Dialog gibt Konto und Zahl zurück.
    final ergebnis = await _direkt(tester, 'visa.csv', _visaOhneMinus);
    await _waehle(tester, 'Konto der Datei', 'Visa Beispielbank');
    await _tippe(tester, find.text('7 Umsätze einlesen'));
    expect(await ergebnis, (kontoId: konten.visa, anzahl: 7));
    await beendeApp(tester);
  });

  testWidgets('bei 1100 und 1440 Breite: 700 breit, Bausteine in ihrer Reihenfolge',
      (tester) async {
    await _starte(tester);
    for (final breite in [1440.0, 1100.0]) {
      tester.view.physicalSize = Size(breite, 960);
      await tester.pumpAndSettle();
      await _lies(tester, 'giro_2026-11.csv', _giroNovember);

      expect(tester.getSize(_imDialog(find.byType(Form))).width, 700 - 2 * 24, reason: '$breite');
      double oben(Finder f) => tester.getTopLeft(f).dy;
      double unten(Finder f) => tester.getBottomLeft(f).dy;
      expect(unten(_feld('Konto der Datei')), lessThan(oben(_feld('Buchungstag'))));
      expect(oben(_feld('Buchungstag')), closeTo(oben(_feld('Status')), 0.1));
      expect(oben(_feld('Empfänger')), closeTo(oben(_feld('Verwendungszweck')), 0.1));
      expect(unten(_feld('Status')), lessThan(oben(_feld('Empfänger'))));
      expect(unten(_feld('Verwendungszweck')),
          lessThan(oben(_imDialog(find.byType(SegmentedButton<bool>)))));
      expect(unten(_imDialog(find.byType(SegmentedButton<bool>))),
          lessThan(oben(_feld('Betrag'))));
      expect(unten(_feld('Betrag')),
          lessThan(oben(_imDialog(find.widgetWithText(CheckboxListTile, 'Vorzeichen umkehren')))));
      expect(
        unten(_imDialog(find.widgetWithText(CheckboxListTile, 'Vorzeichen umkehren'))),
        lessThan(oben(_imDialog(find.byType(Datentabelle)))),
      );
      expect(unten(_imDialog(find.byType(Datentabelle))),
          lessThan(oben(_imDialog(find.text(_hinweise(tester))))));
      expect(
        tester.getCenter(_imDialog(find.text('Abbrechen'))).dy,
        closeTo(tester.getCenter(_imDialog(find.byType(FilledButton))).dy, 0.1),
      );
      expect(tester.takeException(), isNull);
      await _tippe(tester, find.text('Abbrechen'));
    }
    await beendeApp(tester);
  });

  testWidgets('„Abbrechen“ gibt nichts zurück und schreibt nichts', (tester) async {
    final (db, _) = await _starte(tester);
    await _lies(tester, 'giro_2026-11.csv', _giroNovember);
    final laeufe = (await _laeufe(tester, db)).length;
    final zeilen = (await _importzeilen(tester, db)).length;
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.text('Kontoauszug einlesen'), findsNothing);
    expect(find.textContaining('eingelesen.'), findsNothing);
    expect((await _laeufe(tester, db)).length, laeufe);
    expect((await _importzeilen(tester, db)).length, zeilen);

    final ergebnis = await _direkt(tester, 'giro_2026-11.csv', _giroNovember);
    await _tippe(tester, find.text('Abbrechen'));
    expect(await ergebnis, isNull);
    await beendeApp(tester);
  });

  testWidgets('Betrag in zwei Spalten: ohne Haben ist nichts lesbar; in einer Spalte halb breit',
      (tester) async {
    const kopf = 'Buchungstag;Empfänger;Verwendungszweck;Status;Soll;Haben';
    final zweiSpalten = utf8.encode('$kopf\n'
        '07.11.2026;Online-Shop;Bestellung;Gebucht;189,99;\n'
        '10.11.2026;Bahn;Ticket;Gebucht;49,90;\n'
        '14.11.2026;Beispielbank;Ausgleich;Gebucht;;297,15\n');
    final (db, konten) = await _starte(tester);
    await _lies(tester, 'visa.csv', zweiSpalten);
    await _waehle(tester, 'Konto der Datei', 'Visa Beispielbank');

    SegmentedButton<bool> wahl() =>
        tester.widget<SegmentedButton<bool>>(_imDialog(find.byType(SegmentedButton<bool>)));
    expect(wahl().selected, {true});
    expect(_feld('Betrag'), findsNothing);
    expect(_knopftext(tester), '3 Umsätze einlesen');

    await _waehle(tester, 'Gutschrift (Haben)', '–');
    expect(_knopfFrei(tester), isFalse);
    expect(_ueberblick(tester), '„visa.csv“: Mit dieser Zuordnung ist keine Buchung lesbar.');
    expect(_imDialog(find.byType(Datentabelle)), findsNothing);

    await _waehle(tester, 'Gutschrift (Haben)', 'Haben');
    expect(_knopftext(tester), '3 Umsätze einlesen');
    expect(_knopfFrei(tester), isTrue);

    await _tippe(tester, _imDialog(find.text('in einer Spalte')));
    expect(wahl().selected, {false});
    expect(_feld('Abbuchung (Soll)'), findsNothing);
    expect(tester.getSize(_feld('Betrag')).width, tester.getSize(_feld('Buchungstag')).width);
    // Die Betragsspalte ist Haben selbst: Gelesen wird nur sie.
    expect(_wert(tester, 'Betrag'), 5);
    expect(_knopftext(tester), '1 Umsatz einlesen');
    await _tippe(tester, find.text('1 Umsatz einlesen'));
    expect(
      (await _laeufe(tester, db)).last.importformat,
      contains('"betrag":{"name":"Haben","nr":1}'),
    );

    await _lies(tester, 'visa_2.csv', utf8.encode('$kopf\n'
        '20.11.2026;Beispielbank;Gutschrift;Gebucht;;15,00\n'));
    await _waehle(tester, 'Konto der Datei', 'Visa Beispielbank');
    expect(wahl().selected, {false});
    expect(_wert(tester, 'Betrag'), 5);
    expect(konten.visa, isPositive);
    await beendeApp(tester);
  });

  testWidgets('ohne jedes Konto lässt sich nichts einlesen', (tester) async {
    await starteApp(tester, ueberschreiben: [
      kontenProvider.overrideWith((ref) => Stream.value(const <KontoZeile>[])),
    ]);
    await _direkt(tester, 'umsaetze.csv', _ohneIban);

    expect(_feld('Konto der Datei'), findsNothing);
    expect(_feld('Buchungstag'), findsOneWidget);
    expect(_knopftext(tester), 'Einlesen');
    expect(_knopfFrei(tester), isFalse);
    expect(_hinweise(tester).split('\n'), [
      'Eine Zeile ohne Datum oder Betrag wird übersprungen.',
      'Ein vorgemerkter Umsatz wird übersprungen.',
      'Es gibt kein Konto, dem die Datei gehören kann – „Daten prüfen“ legt es wieder an.',
    ]);
    await _tippe(tester, find.text('Abbrechen'));
    await beendeApp(tester);
  });

  testWidgets('die erste Wahl wartet auf die Einlesevorgänge und läuft nur einmal',
      (tester) async {
    final datei = _csv(vorspann: [_giroIban], [
      _zeile('02.10.2026', 'Valuta später', '-10,00', valuta: '05.10.2026'),
    ]);
    final laeufe = StreamController<List<ImportlaufZeile>>();
    addTearDown(laeufe.close);
    ImportlaufZeile lauf(int id, String format) => ImportlaufZeile(
          id: id,
          kontoId: 1,
          dateiname: '',
          eingelesenAm: DateTime.utc(2026, 10, 2),
          von: DateTime.utc(2026, 9, 1),
          bis: DateTime.utc(2026, 9, 30),
          gelesen: 0,
          neu: 0,
          uebersprungen: 0,
          vorgemerkt: 0,
          vorAnfang: 0,
          nachSchluss: 0,
          bekannt: 0,
          importformat: format,
        );
    await _starte(tester, ueberschreiben: [
      importlaeufeProvider.overrideWith((ref) => laeufe.stream),
    ]);
    await _direkt(tester, 'giro.csv', datei);

    // Das Kontofeld steht schon, gewählt wird erst mit den Einlesevorgängen.
    expect(_feld('Konto der Datei'), findsOneWidget);
    expect(_wert(tester, 'Konto der Datei'), isNull);
    expect(
      tester.widget<DropdownButtonFormField<int>>(_feld('Konto der Datei')).onChanged,
      isNull,
    );
    expect(_feld('Buchungstag'), findsNothing);
    expect(_imDialog(find.byType(SegmentedButton<bool>)), findsNothing);
    expect(_imDialog(find.text('Vorzeichen umkehren')), findsNothing);
    expect(_knopftext(tester), 'Einlesen');
    expect(_knopfFrei(tester), isFalse);
    // Überblick und Vorschau hängen nur an der Datei.
    expect(_imDialog(find.text('02.10.2026')), findsOneWidget);

    laeufe.add([lauf(1, _format(datei, (z) => z.mit(datum: _valuta)))]);
    await tester.pumpAndSettle();
    expect(_wert(tester, 'Konto der Datei'), 1);
    expect(
      tester.widget<DropdownButtonFormField<int>>(_feld('Konto der Datei')).onChanged,
      isNotNull,
    );
    expect(_wert(tester, 'Buchungstag'), _valuta);
    expect(_imDialog(find.text('05.10.2026')), findsOneWidget);
    expect(_knopftext(tester), '1 Umsatz einlesen');

    laeufe.add([
      lauf(1, _format(datei, (z) => z.mit(datum: _valuta))),
      lauf(2, _format(datei)),
    ]);
    await tester.pumpAndSettle();
    expect(_wert(tester, 'Buchungstag'), _valuta);
    expect(_imDialog(find.text('05.10.2026')), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));
    await beendeApp(tester);
  });

  testWidgets('eine Zeile ohne Konto zählt ohne Konto aus der Umstellung zu keinem Konto',
      (tester) async {
    await _starte(tester, dazu: (db, konten) async {
      await db.customStatement('UPDATE konten SET bestand = 0');
      await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
            buchungstag: DateTime.utc(2026, 10, 7),
            verwendungszweck: 'Wochenmarkt Oktober',
            betrag: -23.4,
          ));
    });
    await _lies(tester, 'giro.csv', _csv(vorspann: [_giroIban], [
      _zeile('07.10.2026', 'Wochenmarkt Oktober', '-23,40'),
      _zeile('08.10.2026', 'Drogerie Oktober', '-8,15'),
    ]));

    expect(_hinweise(tester), isNot(contains('schon in der Importliste und')));
    expect(_knopftext(tester), '2 Umsätze einlesen');
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('die offenen Zeilen des Kontos zählen unabhängig vom Filter der Importliste',
      (tester) async {
    final (_, konten) = await _starte(tester);
    await _tippe(
      tester,
      find.descendant(of: find.byType(Seitenleiste), matching: find.text('Haushaltsbuch')),
    );
    await _tippe(tester, find.text('Kontoimport'));
    ProviderScope.containerOf(tester.element(find.byType(Seitenleiste)))
        .read(kontoimportFilterProvider.notifier)
        .waehle(konten.visa);
    await tester.pumpAndSettle();
    await _lies(tester, 'giro.csv', _csv(vorspann: [_giroIban], [
      _zeile('16.11.2026', 'Baeckerei Korn Filiale 3', '-6,80'),
      _zeile('17.11.2026', 'Tankstelle Nord Kartenzahlung', '-58,20'),
      _zeile('18.11.2026', 'Muster Telekom Mobilfunk 11/2026', '-19,99'),
      _zeile('19.11.2026', 'Neu im November', '-4,00'),
    ]));

    expect(
      _hinweise(tester),
      '3 Umsätze stehen schon in der Importliste und kommen nicht doppelt hinein.',
    );
    expect(_knopftext(tester), '1 Umsatz einlesen');
    await beendeApp(tester);
  });

  testWidgets('der Schalter zum Wiederaufnehmen steht nach jeder Änderung wieder aus',
      (tester) async {
    await _starte(tester, dazu: (db, konten) => _gedaechtnis(db, konten.giro));
    await _lies(tester, 'giro_2026-10.csv', _giroOktober);
    const schalter = 'Einen früher entfernten Umsatz wieder aufnehmen';
    Future<void> anschalten() async {
      await _tippe(tester, _imDialog(find.text(schalter)));
      expect(_kaestchen(tester, schalter).value, isTrue);
    }

    await anschalten();
    await _tippe(tester, _imDialog(find.text('Vorzeichen umkehren')));
    expect(_imDialog(find.text(schalter)), findsNothing);
    await _tippe(tester, _imDialog(find.text('Vorzeichen umkehren')));
    expect(_kaestchen(tester, schalter).value, isFalse);

    await anschalten();
    await _waehle(tester, 'Empfänger', '–');
    expect(_kaestchen(tester, schalter).value, isFalse);

    await anschalten();
    await _waehle(tester, 'Konto der Datei', 'Visa Beispielbank');
    expect(_imDialog(find.text(schalter)), findsNothing);
    await _waehle(tester, 'Konto der Datei', 'Giro Alltag');
    expect(_kaestchen(tester, schalter).value, isFalse);
    await beendeApp(tester);
  });

  testWidgets('ohne lesbare Kontostände fehlt nur der Satz zum Abgleich', (tester) async {
    await _starte(tester, ueberschreiben: [
      kontostaendeProvider.overrideWithValue(AsyncError(StateError('kaputt'), StackTrace.empty)),
    ]);
    await _lies(tester, 'haushalt.csv', _csv([
      _zeile('03.07.2026', 'Wochenmarkt', '-10,00'),
      _zeile('15.08.2026', 'Drogerie', '-20,00'),
    ]));
    await _waehle(tester, 'Konto der Datei', 'Haushaltskonto');

    expect(_hinweise(tester), isNot(contains('abgestimmt bis')));
    expect(_knopftext(tester), '2 Umsätze einlesen');
    expect(_knopfFrei(tester), isTrue);
    await beendeApp(tester);
  });

  testWidgets('mit „Vorzeichen umkehren“ steht statt des Warnsatzes der Satz zum Ausschalten',
      (tester) async {
    await _starte(tester);
    await _lies(tester, 'visa.csv', _csv([
      _zeile('07.11.2026', 'Online-Shop', '-189,99'),
      _zeile('08.11.2026', 'Bahn', '-49,90'),
      _zeile('09.11.2026', 'Apotheke', '-23,80'),
      _zeile('14.11.2026', 'Ausgleich', '297,15'),
    ]));
    await _waehle(tester, 'Konto der Datei', 'Visa Beispielbank');
    expect(_imDialog(find.textContaining('Bei einer Kreditkarte')), findsNothing);

    expect(_imDialog(find.textContaining('Mit umgekehrten Vorzeichen')), findsNothing);

    await _tippe(tester, _imDialog(find.text('Vorzeichen umkehren')));
    expect(_imDialog(find.text('Eine Abbuchung, 3 Eingänge')), findsOneWidget);
    expect(_imDialog(find.textContaining('Bei einer Kreditkarte')), findsNothing);
    expect(
      _imDialog(find.text('Mit umgekehrten Vorzeichen sind die Eingänge in der Überzahl. Liefert '
          'die Bank die Umsätze schon mit Minus, schalte „Vorzeichen umkehren“ aus.')),
      findsOneWidget,
    );
    await beendeApp(tester);
  });

  testWidgets('das Band ohne fehlenden Namen und mit zwei fehlenden Namen', (tester) async {
    final andere = utf8.encode(
      'Buchungsdatum;Valuta;Name Zahlungsbeteiligter;Verwendungszweck;Umsatzstatus;Umsatz\n'
      '02.11.2026;02.11.2026;;Neu;Gebucht;-2,00\n',
    );
    await _starte(tester, dazu: (db, konten) async {
      // Gleiche Namen, aber der Betrag stand in einer Textspalte.
      await _laufMit(db, konten.haushalt, _format(_ohneIban, (z) => z.mit(betrag: _empfaenger)));
      await _laufMit(
        db,
        konten.tagesgeld,
        const Importformat(
          kopf: true,
          spalten: 6,
          datum: (name: 'Buchungstag', nr: 1),
          betrag: (name: 'Betrag', nr: 1),
        ).zuJson(),
      );
    });
    String band() => tester.widget<Hinweisband>(_imDialog(find.byType(Hinweisband))).text;

    await _lies(tester, 'haushalt.csv', _ohneIban);
    await _waehle(tester, 'Konto der Datei', 'Haushaltskonto');
    expect(
      band(),
      'Diese Datei hat andere Spalten als beim letzten Mal – mit der gemerkten Zuordnung wären '
      'weniger Umsätze lesbar. Die Zuordnung ist neu vorgeschlagen – prüfe sie an der Vorschau.',
    );
    await _tippe(tester, find.text('Abbrechen'));

    await _lies(tester, 'tagesgeld.csv', andere);
    await _waehle(tester, 'Konto der Datei', 'Tagesgeld Beispielbank');
    expect(
      band(),
      'Diese Datei hat andere Spalten als beim letzten Mal („Buchungstag“ und „Betrag“ '
      'fehlen). Die Zuordnung ist neu vorgeschlagen – prüfe sie an der Vorschau.',
    );
    await beendeApp(tester);
  });

  testWidgets('solange die Importliste lädt, ist der Knopf gesperrt', (tester) async {
    await _starte(tester, ueberschreiben: [
      kontoimportProvider.overrideWithValue(const AsyncLoading()),
    ], dazu: (db, konten) => _gedaechtnis(db, konten.giro));
    await _direkt(tester, 'giro_2026-10.csv', _giroOktober);

    expect(_wert(tester, 'Konto der Datei'), 1);
    expect(_knopftext(tester), 'Einlesen');
    expect(_knopfFrei(tester), isFalse);
    expect(_hinweise(tester), isNot(contains('schon in der Importliste und')));
    expect(_hinweise(tester), isNot(contains('früher')));
    expect(_imDialog(find.text('Einen früher entfernten Umsatz wieder aufnehmen')), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));
    await beendeApp(tester);
  });

  testWidgets('eine beim Einlesen geöffnete Auswahl hält „Kontoauszug einlesen“ nicht offen',
      (tester) async {
    final frei = Completer<void>();
    final (db, konten) = await _starte(tester, ueberschreiben: [
      kontoimportRepositoryProvider
          .overrideWith((ref) => _LangsamesEinlesen(ref.watch(datenbankProvider), frei)),
    ]);
    await _lies(tester, 'visa.csv', _visaOhneMinus);
    final laeufe = (await _laeufe(tester, db)).length;
    final zeilen = (await _importzeilen(tester, db)).length;
    await _waehle(tester, 'Konto der Datei', 'Visa Beispielbank');
    await _tippe(tester, find.text('7 Umsätze einlesen'));
    await _tippe(tester, _feld('Konto der Datei'));
    expect(ModalRoute.of(tester.element(find.byType(KontoauszugDialog)))!.isCurrent, isFalse);

    frei.complete();
    await tester.pumpAndSettle();
    // Offen ließe sich dieselbe Datei auf ein zweites Konto einlesen.
    expect(tester.takeException(), isNull);
    expect(find.byType(KontoauszugDialog), findsNothing);
    expect(find.byType(DropdownMenuItem<int>), findsNothing);
    expect(find.text('7 Umsätze eingelesen.'), findsOneWidget);
    final danach = await _laeufe(tester, db);
    expect(danach, hasLength(laeufe + 1));
    expect(danach.last.kontoId, konten.visa);
    expect(await _importzeilen(tester, db), hasLength(zeilen + 7));
    await beendeApp(tester);
  });

  testWidgets('scheitert das Schreiben, bleibt der Dialog offen und nichts ist geschrieben',
      (tester) async {
    final (db, _) = await _starte(tester);
    await _lies(tester, 'giro_2026-11.csv', _giroNovember);
    final laeufe = (await _laeufe(tester, db)).length;
    final zeilen = (await _importzeilen(tester, db)).length;
    await tester.runAsync(() => db.customStatement(
          "CREATE TRIGGER sperre BEFORE INSERT ON importzeilen BEGIN SELECT RAISE(ABORT, "
          "'gesperrt'); END",
        ));

    await _tippe(tester, find.text('5 Umsätze einlesen'));
    // Die Datenbank antwortet außerhalb der Testuhr.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isA<Exception>());
    expect(find.text('Kontoauszug einlesen'), findsOneWidget);
    expect(_knopftext(tester), '5 Umsätze einlesen');
    expect(_knopfFrei(tester), isTrue);
    expect((await _laeufe(tester, db)).length, laeufe);
    expect((await _importzeilen(tester, db)).length, zeilen);
    expect(await _lese(tester, () => db.select(db.importverlauf).get()), isEmpty);
    expect(find.textContaining('eingelesen.'), findsNothing);

    await tester.runAsync(() => db.customStatement('DROP TRIGGER sperre'));
    await _tippe(tester, find.text('Abbrechen'));
    await beendeApp(tester);
  });

  testWidgets('Hilfetexte der Spaltenfelder; am Buchungstag keiner', (tester) async {
    await _starte(tester);
    await _lies(tester, 'visa.csv', _visaOhneMinus);
    await _waehle(tester, 'Konto der Datei', 'Visa Beispielbank');

    Finder hilfe(String feld, String text) =>
        find.descendant(of: _feld(feld), matching: find.text(text));
    expect(hilfe('Status', 'Zeilen mit „vorgemerkt“ werden übersprungen'), findsOneWidget);
    expect(hilfe('Empfänger', 'Name des Gegenübers'), findsOneWidget);
    expect(hilfe('Verwendungszweck', 'zusammen der Text der Buchung'), findsOneWidget);
    final spalten = _kopf.split(';');
    final texte = {
      for (final t in tester.widgetList<Text>(
          find.descendant(of: _feld('Buchungstag'), matching: find.byType(Text))))
        t.data,
    };
    expect(texte.difference({...spalten, 'Buchungstag'}), isEmpty);
    await beendeApp(tester);
  });

  testWidgets('offene Zeilen vor dem Anfangsstand bleiben, wie sie sind', (tester) async {
    late int alt;
    final (db, konten) = await _starte(tester, dazu: (db, konten) async {
      alt = await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
            buchungstag: DateTime.utc(2026, 6, 20),
            verwendungszweck: 'Drogerie Juni',
            betrag: -30,
            kontoId: Value(konten.haushalt),
          ));
    });
    final vorher =
        (await _importzeilen(tester, db)).singleWhere((z) => z.id == alt);
    await _lies(tester, 'haushalt.csv', _csv([
      _zeile('20.06.2026', 'Drogerie Juni', '-30,00'),
      _zeile('01.07.2026', 'Wochenmarkt Juli', '-10,00'),
      _zeile('05.07.2026', 'Drogerie Juli', '-20,00'),
    ]));
    await _waehle(tester, 'Konto der Datei', 'Haushaltskonto');

    final saetze = _hinweise(tester).split('\n');
    expect(
      saetze,
      contains('Ein Umsatz über ${euro(-30)} vor dem Anfangsstand am 01.07.2026 wird nicht '
          'eingelesen.'),
    );
    expect(saetze.where((s) => s.contains('Importliste')), isEmpty);
    expect(_knopftext(tester), '2 Umsätze einlesen');
    await _tippe(tester, find.text('2 Umsätze einlesen'));

    final nachher = (await _importzeilen(tester, db)).singleWhere((z) => z.id == alt);
    expect(nachher, vorher);
    expect(konten.haushalt, nachher.kontoId);
    await beendeApp(tester);
  });

  testWidgets('ein halber Anfangsstand ist keine Grenze', (tester) async {
    final (db, _) = await _starte(tester, dazu: (db, konten) async {
      await (db.update(db.konten)..where((k) => k.id.equals(konten.haushalt)))
          .write(const KontenCompanion(anfangsstand: Value(null)));
    });
    await _lies(tester, 'haushalt_2026-07.csv', _haushaltJuli);
    await _waehle(tester, 'Konto der Datei', 'Haushaltskonto');

    expect(_hinweise(tester), isNot(contains('vor dem Anfangsstand')));
    expect(_knopftext(tester), '9 Umsätze einlesen');
    await _tippe(tester, find.text('9 Umsätze einlesen'));
    final lauf = (await _laeufe(tester, db)).last;
    expect((lauf.gelesen, lauf.neu, lauf.vorAnfang), (9, 9, 0));
    await beendeApp(tester);
  });

  testWidgets('stehen Umsätze der Datei schon bei einem anderen Konto, warnt ein Band unter dem '
      'Kontofeld', (tester) async {
    await _starte(tester, dazu: (db, konten) async {
      for (final (tag, text, betrag) in [
        (3, 'Wochenmarkt', -23.40),
        (5, 'Stadtwerke', -80.00),
        (7, 'Gehalt', 2500.00),
      ]) {
        final buchung = await db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 9, tag),
              beschreibung: text,
              kategorie: 'Sonstiges',
              typ: betrag < 0 ? buchungstypAusgabe : buchungstypEinnahme,
              betrag: betrag.abs(),
              kontoId: Value(konten.giro),
            ));
        await db.into(db.importverlauf).insert(ImportverlaufCompanion.insert(
              kontoId: konten.giro,
              buchungstag: DateTime.utc(2026, 9, tag),
              verwendungszweck: text,
              betrag: betrag,
              status: verlaufUebernommen,
              buchungId: Value(buchung),
              verarbeitetAm: DateTime.utc(2026, 9, 20),
            ));
      }
    });
    await _lies(tester, 'september.csv', _csv([
      _zeile('03.09.2026', 'Wochenmarkt', '-23,40'),
      _zeile('05.09.2026', 'Stadtwerke', '-80,00'),
      _zeile('07.09.2026', 'Gehalt', '2.500,00'),
    ]));
    const band = '3 Umsätze dieser Datei stehen schon bei „Giro Alltag“. Stimmt das Konto der '
        'Datei?';
    // Ohne gewähltes Konto gibt es nichts zu vergleichen.
    expect(_imDialog(find.byType(Hinweisband)), findsNothing);

    await _waehle(tester, 'Konto der Datei', 'Visa Beispielbank');
    final hinweis = _imDialog(find.widgetWithText(Hinweisband, band));
    expect(hinweis, findsOneWidget);
    expect(tester.widget<Hinweisband>(hinweis).typ, StatusTyp.warnung);
    // Direkt unter dem Kontofeld, über den Spaltenfeldern.
    expect(tester.getTopLeft(hinweis).dy,
        greaterThan(tester.getBottomLeft(_feld('Konto der Datei')).dy));
    expect(tester.getBottomLeft(hinweis).dy,
        lessThan(tester.getTopLeft(_feld('Buchungstag')).dy));
    // Nur ein Hinweis: Knopf und Sätze bleiben.
    expect(_knopftext(tester), '3 Umsätze einlesen');
    expect(_knopfFrei(tester), isTrue);
    expect(_hinweise(tester), isNot(contains('früher')));
    expect(_imDialog(find.text('Pflichtfeld – an ihm hängen Spalten und Vorzeichen')),
        findsOneWidget);

    await _waehle(tester, 'Konto der Datei', 'Giro Alltag');
    expect(_imDialog(find.byType(Hinweisband)), findsNothing);
    expect(
      _hinweise(tester),
      '3 Umsätze wurden schon früher verarbeitet und kommen nicht wieder.',
    );
    expect(_knopftext(tester), '0 Umsätze einlesen');
    await beendeApp(tester);
  });

  testWidgets('Umsätze in der Importliste eines anderen Kontos; die IBAN nennt es im Hilfetext',
      (tester) async {
    await _starte(tester);
    await _lies(tester, 'giro_2026-11.csv', _giroNovember);
    expect(_imDialog(find.byType(Hinweisband)), findsNothing);

    await _waehle(tester, 'Konto der Datei', 'Tagesgeld Beispielbank');
    expect(
      _imDialog(find.widgetWithText(
        Hinweisband,
        '5 Umsätze dieser Datei stehen schon bei „Giro Alltag“. Stimmt das Konto der Datei?',
      )),
      findsOneWidget,
    );
    expect(_imDialog(find.text('Die IBAN in der Datei gehört zu „Giro Alltag“.')),
        findsOneWidget);
    expect(_knopftext(tester), '10 Umsätze einlesen');
    await beendeApp(tester);
  });

  testWidgets('Kreditkarte mit gemerkt umgekehrten Vorzeichen und mehr Eingängen: eigener Satz',
      (tester) async {
    final datei = _csv([
      _zeile('07.11.2026', 'Online-Shop', '-189,99'),
      _zeile('08.11.2026', 'Bahn', '-49,90'),
      _zeile('09.11.2026', 'Apotheke', '-23,80'),
      _zeile('14.11.2026', 'Ausgleich', '297,15'),
    ]);
    await _starte(tester, dazu: (db, konten) async {
      await _laufMit(db, konten.visa, _format(datei, (z) => z.mit(umkehren: true)));
    });
    await _lies(tester, 'visa.csv', datei);
    await _waehle(tester, 'Konto der Datei', 'Visa Beispielbank');

    const satz = 'Mit umgekehrten Vorzeichen sind die Eingänge in der Überzahl. Liefert die Bank '
        'die Umsätze schon mit Minus, schalte „Vorzeichen umkehren“ aus.';
    expect(_kaestchen(tester, 'Vorzeichen umkehren').value, isTrue);
    expect(_imDialog(find.text('Eine Abbuchung, 3 Eingänge')), findsOneWidget);
    expect(_imDialog(find.text(satz)), findsOneWidget);
    expect(_imDialog(find.text('Vorzeichen werden umgekehrt (gemerkt).')), findsOneWidget);
    expect(_imDialog(find.textContaining('Bei einer Kreditkarte')), findsNothing);

    await _tippe(tester, _imDialog(find.text('Vorzeichen umkehren')));
    expect(_imDialog(find.text('3 Abbuchungen, ein Eingang')), findsOneWidget);
    expect(_imDialog(find.text(satz)), findsNothing);
    expect(_imDialog(find.textContaining('Bei einer Kreditkarte')), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('es gilt das Format des jüngsten Einlesevorgangs, nach dem Zurücknehmen das des '
      'verbliebenen', (tester) async {
    final datei = _csv(vorspann: [_giroIban], [
      _zeile('02.10.2026', 'Valuta später', '-10,00', valuta: '05.10.2026'),
    ]);
    late int juengster;
    final (db, _) = await _starte(tester, dazu: (db, konten) async {
      await _laufMit(db, konten.giro, _format(datei, (z) => z.mit(datum: _valuta)));
      juengster = await _laufMit(db, konten.giro, _format(datei));
    });
    await _lies(tester, 'giro.csv', datei);
    expect(_wert(tester, 'Buchungstag'), _buchungstag);
    expect(_imDialog(find.text('02.10.2026')), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));

    await tester.runAsync(() => KontoimportRepository(db).laufZuruecknehmen(juengster));
    await tester.pumpAndSettle();
    await _lies(tester, 'giro.csv', datei);
    expect(_wert(tester, 'Buchungstag'), _valuta);
    expect(_imDialog(find.text('05.10.2026')), findsOneWidget);
    await beendeApp(tester);
  });

  group('das Band zu Umsätzen bei einem anderen Konto', () {
    final september = _csv([
      _zeile('03.09.2026', 'Wochenmarkt', '-23,40'),
      _zeile('05.09.2026', 'Stadtwerke', '-80,00'),
    ]);
    const zweiBeiGiro = '2 Umsätze dieser Datei stehen schon bei „Giro Alltag“. Stimmt das '
        'Konto der Datei?';

    /// Beide Umsätze von [september] bei [kontoId], als entfernt gemerkt.
    Future<void> entfernt(AppDatenbank db, int kontoId) async {
      for (final (tag, text, betrag) in [(3, 'Wochenmarkt', -23.40), (5, 'Stadtwerke', -80.00)]) {
        await db.into(db.importverlauf).insert(ImportverlaufCompanion.insert(
              kontoId: kontoId,
              buchungstag: DateTime.utc(2026, 9, tag),
              verwendungszweck: text,
              betrag: betrag,
              status: verlaufEntfernt,
              verarbeitetAm: DateTime.utc(2026, 9, 20),
            ));
      }
    }

    testWidgets('auch ein entfernter Umsatz eines anderen Kontos zählt', (tester) async {
      await _starte(tester, dazu: (db, konten) => entfernt(db, konten.giro));
      await _lies(tester, 'september.csv', september);

      await _waehle(tester, 'Konto der Datei', 'Visa Beispielbank');
      expect(_imDialog(find.widgetWithText(Hinweisband, zweiBeiGiro)), findsOneWidget);

      await _waehle(tester, 'Konto der Datei', 'Giro Alltag');
      expect(_imDialog(find.byType(Hinweisband)), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('solange Importliste oder Verlauf laden oder scheitern, steht kein Band',
        (tester) async {
      for (final (fall, ueberschreiben) in <(String, List<Override>)>[
        ('bereit', []),
        ('Importliste lädt', [kontoimportProvider.overrideWithValue(const AsyncLoading())]),
        (
          'Importliste scheitert',
          [kontoimportProvider.overrideWithValue(AsyncError(StateError('x'), StackTrace.empty))],
        ),
        ('Verlauf lädt', [gueltigerVerlaufProvider.overrideWithValue(const AsyncLoading())]),
        (
          'Verlauf scheitert',
          [
            gueltigerVerlaufProvider.overrideWithValue(
              AsyncError(StateError('x'), StackTrace.empty),
            ),
          ],
        ),
      ]) {
        await _starte(
          tester,
          ueberschreiben: ueberschreiben,
          dazu: (db, konten) => entfernt(db, konten.giro),
        );
        await _direkt(tester, 'september.csv', september);
        await _waehle(tester, 'Konto der Datei', 'Visa Beispielbank');

        expect(
          _imDialog(find.byType(Hinweisband)),
          fall == 'bereit' ? findsOneWidget : findsNothing,
          reason: fall,
        );
        await _tippe(tester, find.text('Abbrechen'));
        await beendeApp(tester);
      }
    });

    testWidgets('mit „Vorzeichen umkehren“ zählt der Betrag, wie der Dialog ihn liest',
        (tester) async {
      // Mit Minus geliefert, für die Kreditkarte umgekehrt gelesen: Nur der
      // Wochenmarkt trifft bei „Giro Alltag“ mit gleichem Vorzeichen.
      final datei = _csv([
        _zeile('03.09.2026', 'Wochenmarkt', '-23,40'),
        _zeile('05.09.2026', 'Stadtwerke', '-80,00'),
        _zeile('06.09.2026', 'Kiosk', '-15,00'),
        _zeile('08.09.2026', 'Buchhandlung', '-12,00'),
      ]);
      await _starte(tester, dazu: (db, konten) async {
        await _laufMit(db, konten.visa, _format(datei, (z) => z.mit(umkehren: true)));
        final buchung = await db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 9, 3),
              beschreibung: 'Wochenmarkt',
              kategorie: 'Sonstiges',
              typ: buchungstypEinnahme,
              betrag: 23.40,
              kontoId: Value(konten.giro),
            ));
        await db.into(db.importverlauf).insert(ImportverlaufCompanion.insert(
              kontoId: konten.giro,
              buchungstag: DateTime.utc(2026, 9, 3),
              verwendungszweck: 'Wochenmarkt',
              betrag: 23.40,
              status: verlaufUebernommen,
              buchungId: Value(buchung),
              verarbeitetAm: DateTime.utc(2026, 9, 20),
            ));
      });
      await _lies(tester, 'visa.csv', datei);
      await _waehle(tester, 'Konto der Datei', 'Visa Beispielbank');

      expect(_kaestchen(tester, 'Vorzeichen umkehren').value, isTrue);
      expect(
        _imDialog(find.widgetWithText(
          Hinweisband,
          '1 Umsatz dieser Datei steht schon bei „Giro Alltag“. Stimmt das Konto der Datei?',
        )),
        findsOneWidget,
      );

      // Wie geliefert gelesen, trifft er nur mit umgekehrtem Vorzeichen – einer
      // von vier Umsätzen ist zu wenig für ein Band.
      await _tippe(tester, _imDialog(find.text('Vorzeichen umkehren')));
      expect(_kaestchen(tester, 'Vorzeichen umkehren').value, isFalse);
      expect(_imDialog(find.byType(Hinweisband)), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('mit genau einem Konto kein Band', (tester) async {
      await starteApp(
        tester,
        ueberschreiben: [_dateiwahl],
        vorbereiten: (db) async => entfernt(db, (await db.select(db.konten).getSingle()).id),
      );
      await _lies(tester, 'september.csv', september);
      expect(_feld('Konto der Datei'), findsNothing);
      expect(_imDialog(find.byType(Hinweisband)), findsNothing);
      await beendeApp(tester);

      // Gilt der Haushalt als einer mit nur einem Konto, warnt auch ein
      // Treffer bei einem anderen Konto nicht.
      for (final mehrere in [true, false]) {
        await _starte(
          tester,
          ueberschreiben: [if (!mehrere) mehrereKontenProvider.overrideWithValue(false)],
          dazu: (db, konten) => entfernt(db, konten.visa),
        );
        await _lies(tester, 'giro.csv', _csv(vorspann: [_giroIban], [
          _zeile('03.09.2026', 'Wochenmarkt', '-23,40'),
          _zeile('05.09.2026', 'Stadtwerke', '-80,00'),
        ]));
        expect(
          _imDialog(find.widgetWithText(
            Hinweisband,
            '2 Umsätze dieser Datei stehen schon bei „Visa Beispielbank“. Stimmt das Konto der '
                'Datei?',
          )),
          mehrere ? findsOneWidget : findsNothing,
          reason: 'mehrere Konten: $mehrere',
        );
        await beendeApp(tester);
      }
    });
  });
}

/// Ein Oktoberauszug von „Giro Alltag“: sechs übernommene Umsätze, ein
/// entfernter zwischen zwei neuen.
final _giroOktober = _csv(vorspann: [
  _giroIban,
], [
  for (var i = 1; i <= 6; i++) _zeile('0$i.10.2026', 'Posten $i', '-1$i,00'),
  _zeile('07.10.2026', 'Neu A', '-20,00'),
  _zeile('08.10.2026', 'Entfernt B', '-21,00'),
  _zeile('09.10.2026', 'Neu C', '-22,00'),
]);

/// Das Gedächtnis zu [_giroOktober]: sechs übernommene Buchungen und ein
/// entfernter Umsatz.
Future<void> _gedaechtnis(AppDatenbank db, int giro) async {
  for (var i = 1; i <= 6; i++) {
    final tag = DateTime.utc(2026, 10, i);
    final buchung = await db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: tag,
          beschreibung: 'Posten $i',
          kategorie: 'Sonstiges',
          typ: buchungstypAusgabe,
          betrag: 10.0 + i,
          kontoId: Value(giro),
        ));
    await db.into(db.importverlauf).insert(ImportverlaufCompanion.insert(
          kontoId: giro,
          buchungstag: tag,
          verwendungszweck: 'Posten $i',
          betrag: -(10.0 + i),
          status: verlaufUebernommen,
          buchungId: Value(buchung),
          verarbeitetAm: DateTime.utc(2026, 10, 20),
        ));
  }
  await db.into(db.importverlauf).insert(ImportverlaufCompanion.insert(
        kontoId: giro,
        buchungstag: DateTime.utc(2026, 10, 8),
        verwendungszweck: 'Entfernt B',
        betrag: -21,
        status: verlaufEntfernt,
        verarbeitetAm: DateTime.utc(2026, 10, 20),
      ));
}
