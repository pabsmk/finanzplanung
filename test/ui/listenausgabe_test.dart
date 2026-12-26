// Die Knöpfe „Als CSV speichern“ und „Kopieren“ über einer Liste und ihre
// Meldungen. Der Dateidialog von Windows ist überall ersetzt.
import 'dart:async';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:file_picker/file_picker.dart';
import 'package:finanzplanung/domain/ausgabe/tabellenausgabe.dart';
import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/widgets/listenausgabe.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _belege = (eine: 'Beleg', mehrere: 'Belege');
const _buchungen = (eine: 'Buchung', mehrere: 'Buchungen');
const _dokumente = r'C:\Users\Markus\Documents';
const _csvTooltip = 'Alle 23 Belege für 2027, auch wenn ein Filter gesetzt ist. '
    'Die Datei ist nicht verschlüsselt.';
const _kopierenTooltip =
    'Alle 23 Belege für 2027 in die Zwischenablage, auch wenn ein Filter gesetzt ist.';
const _gesperrtText = 'Die Datei ist noch in einem anderen Programm geöffnet, zum Beispiel in '
    'Excel. Schließ sie dort und versuch es noch einmal.';

Ausgabetabelle _mitZeilen(int n) => Ausgabetabelle(kopf: const ['Nr', 'Text'], zeilen: [
      for (var i = 1; i <= n; i++) [Ganzzahlzelle(i), const Textzelle('Flur')],
    ]);

typedef _Aufruf = ({String dateiname, Uint8List inhalt, String titel, String? startordner});

/// Ein Speicherdialog ohne Windows: merkt sich die Aufrufe, antwortet mit
/// [antwort].
class _Dialog {
  _Dialog(this.antwort);

  Future<Uri?> Function() antwort;
  final aufrufe = <_Aufruf>[];

  Future<Uri?> call({
    required String dateiname,
    required Uint8List inhalt,
    required String titel,
    String? startordner,
  }) {
    aufrufe.add(
        (dateiname: dateiname, inhalt: inhalt, titel: titel, startordner: startordner));
    return antwort();
  }
}

/// Steht an der Stelle von Windows hinter dem echten Speicherdialog der App.
class _Dateiplattform extends FilePickerPlatform {
  _Dateiplattform(this.antwort);

  final Uri? antwort;
  final aufrufe = <Map<String, Object?>>[];

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    Object? onFileSaving,
    Object? linuxOptions,
    Object? webOptions,
    Object? windowsOptions,
  }) async {
    aufrufe.add({
      'Name': fileName,
      'Inhalt': bytes,
      'Art': mimeType,
      'Titel': dialogTitle,
      'Ordner': initialDirectory,
    });
    return antwort;
  }
}

Uri _datei(String name) => Uri.file('$_dokumente\\$name', windows: true);

_Dialog _speichertAls(String name) => _Dialog(() async => _datei(name));

_Dialog _scheitertMit(Object fehler) => _Dialog(() async => throw fehler);

Listenausgabe _ausgabe({
  Ausgabetabelle Function()? tabelle,
  bool gesperrt = false,
  ({String eine, String mehrere}) was = _belege,
}) =>
    Listenausgabe(
      tabelle: gesperrt ? null : tabelle ?? () => _mitZeilen(23),
      dateiname: 'Steuerbelege 2027.csv',
      dialogtitel: 'Steuerbelege speichern',
      was: was,
      csvTooltip: gesperrt ? 'Für 2027 gibt es noch keine Belege.' : _csvTooltip,
      kopierenTooltip: gesperrt ? 'Für 2027 gibt es noch keine Belege.' : _kopierenTooltip,
    );

Future<void> _zeige(
  WidgetTester tester,
  _Dialog dialog, {
  Widget? kind,
  Future<String?> Function()? ordner,
}) async {
  tester.view.physicalSize = const Size(1100, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      speicherdialogProvider.overrideWithValue(dialog.call),
      ausgabeordnerProvider.overrideWithValue(ordner ?? () async => _dokumente),
    ],
    child: MaterialApp(
      theme: appThema(),
      home: Scaffold(
        body: Align(alignment: Alignment.topLeft, child: kind ?? _ausgabe()),
      ),
    ),
  ));
}

final _speichern = find.widgetWithText(OutlinedButton, 'Als CSV speichern');
final _kopieren = find.widgetWithText(OutlinedButton, 'Kopieren');

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Der Text der einen sichtbaren Meldung.
String _meldung(WidgetTester tester) {
  final leiste = tester.widget<SnackBar>(find.byType(SnackBar));
  return (leiste.content as Text).data!;
}

/// Fängt ab, was in die Zwischenablage geht; mit [fehler] scheitert sie.
/// Mit [warten] antwortet sie erst, wenn es fertig ist.
List<String> _zwischenablage(
  WidgetTester tester, {
  bool Function()? fehler,
  Future<void>? warten,
}) {
  final texte = <String>[];
  final bote = tester.binding.defaultBinaryMessenger;
  bote.setMockMethodCallHandler(SystemChannels.platform, (aufruf) async {
    if (aufruf.method == 'Clipboard.setData') {
      if (fehler?.call() ?? false) throw PlatformException(code: 'Clipboard error');
      texte.add((aufruf.arguments as Map)['text'] as String);
      await warten;
    }
    return null;
  });
  addTearDown(() => bote.setMockMethodCallHandler(SystemChannels.platform, null));
  return texte;
}

FileSystemException _windowsfehler(int code) =>
    FileSystemException('Cannot open file', '$_dokumente\\x.csv', OSError('Fehler', code));

void main() {
  group('Speichern', () {
    testWidgets('gibt Name, Titel, Ordner und die Datei mit Kennung weiter', (tester) async {
      final dialog = _speichertAls('Steuerbelege 2027.csv');
      await _zeige(tester, dialog);
      await _tippe(tester, _speichern);

      final aufruf = dialog.aufrufe.single;
      expect(aufruf.dateiname, 'Steuerbelege 2027.csv');
      expect(aufruf.titel, 'Steuerbelege speichern');
      expect(aufruf.startordner, _dokumente);
      expect(aufruf.inhalt, csvBytes(_mitZeilen(23)));
      expect(_meldung(tester), '23 Belege gespeichert: „Steuerbelege 2027.csv“.');
    });

    testWidgets('die Meldung nennt den gewählten Namen ohne Ordner, auch ohne Endung',
        (tester) async {
      final dialog = _speichertAls('Für Petra 100 % (neu)');
      await _zeige(tester, dialog);
      await _tippe(tester, _speichern);
      expect(_meldung(tester), '23 Belege gespeichert: „Für Petra 100 % (neu)“.');
      expect(dialog.aufrufe, hasLength(1));
    });

    for (final (was, anzahl, text) in [
      (_belege, 1, '1 Beleg'),
      (_buchungen, 1, '1 Buchung'),
      (_belege, 2, '2 Belege'),
      (_buchungen, 1204, '1.204 Buchungen'),
    ]) {
      testWidgets('$text gespeichert', (tester) async {
        await _zeige(tester, _speichertAls('Liste.csv'),
            kind: _ausgabe(tabelle: () => _mitZeilen(anzahl), was: was));
        await _tippe(tester, _speichern);
        expect(_meldung(tester), '$text gespeichert: „Liste.csv“.');
      });
    }

    testWidgets('Abbruch: keine Meldung, danach geht es wieder', (tester) async {
      final dialog = _Dialog(() async => null);
      await _zeige(tester, dialog);
      await _tippe(tester, _speichern);
      expect(find.byType(SnackBar), findsNothing);
      await _tippe(tester, _speichern);
      expect(dialog.aufrufe, hasLength(2));
    });

    for (final (code, text) in const [
      (32, _gesperrtText),
      (33, _gesperrtText),
      (5, 'In diesen Ordner darf die App nicht schreiben. Wähl einen anderen.'),
      (19, 'In diesen Ordner darf die App nicht schreiben. Wähl einen anderen.'),
    ]) {
      testWidgets('Fehlercode $code hat seinen eigenen Satz', (tester) async {
        final dialog = _scheitertMit(_windowsfehler(code));
        await _zeige(tester, dialog);
        await _tippe(tester, _speichern);
        expect(_meldung(tester), text);
        // Die Sperre ist nach dem Fehler wieder frei.
        await _tippe(tester, _speichern);
        expect(dialog.aufrufe, hasLength(2));
      });
    }

    testWidgets('jeder andere Fehler steht gekürzt in Klammern', (tester) async {
      await _zeige(tester, _scheitertMit(const FormatException('Platte voll\nzweite Zeile')));
      await _tippe(tester, _speichern);
      expect(_meldung(tester),
          'Die Datei ließ sich nicht speichern. (FormatException: Platte voll)');
    });

    testWidgets('scheitert schon die Tabelle, sagt es die App ohne Dialog', (tester) async {
      final texte = _zwischenablage(tester);
      final dialog = _speichertAls('x.csv');
      await _zeige(tester, dialog,
          kind: _ausgabe(tabelle: () => throw const FormatException('kaputt')));
      await _tippe(tester, _speichern);
      expect(_meldung(tester), 'Die Datei ließ sich nicht speichern. (FormatException: kaputt)');
      await _tippe(tester, _kopieren);
      expect(_meldung(tester), 'Das ließ sich nicht kopieren. Versuch es noch einmal.');
      expect(dialog.aufrufe, isEmpty);
      expect(texte, isEmpty);
    });

    testWidgets('nennt die Adresse keinen Namen, steht der vorgeschlagene da', (tester) async {
      await _zeige(tester, _Dialog(() async => Uri.parse('content:')));
      await _tippe(tester, _speichern);
      expect(_meldung(tester), '23 Belege gespeichert: „Steuerbelege 2027.csv“.');
    });

    test('bei anderem Fehlercode steht die Ursache da, auch bei langem Pfad', () {
      final voll = FileSystemException(
          'Cannot open file', '$_dokumente\\${'Ordner ' * 40}', const OSError('Platte voll', 112));
      expect(speicherfehlerText(voll),
          'Die Datei ließ sich nicht speichern. (OS Error: Platte voll, errno = 112)');
    });

    test('ohne Fehlercode steht die Ausnahme selbst da', () {
      const ohne = FileSystemException('Unbekannt');
      expect(speicherfehlerText(ohne), 'Die Datei ließ sich nicht speichern. ($ohne)');
    });

    testWidgets('ohne Startordner speichert die App trotzdem', (tester) async {
      final dialog = _speichertAls('Steuerbelege 2027.csv');
      await _zeige(tester, dialog, ordner: () async => null);
      await _tippe(tester, _speichern);
      expect(dialog.aufrufe.single.startordner, isNull);
      expect(_meldung(tester), '23 Belege gespeichert: „Steuerbelege 2027.csv“.');
    });

    testWidgets('eine neue Meldung löst die alte ab', (tester) async {
      _zwischenablage(tester);
      await _zeige(tester, _speichertAls('Steuerbelege 2027.csv'));
      await _tippe(tester, _speichern);
      await _tippe(tester, _kopieren);
      expect(_meldung(tester), '23 Belege kopiert. Füge sie zum Beispiel in Excel ein.');
    });
  });

  test('der Speicherdialog der App reicht alle Angaben an Windows weiter', () async {
    final vorher = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = vorher);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final inhalt = Uint8List.fromList([1, 2]);
    // Einmal gespeichert, einmal abgebrochen.
    for (final antwort in [_datei('Neu.csv'), null]) {
      final plattform = _Dateiplattform(antwort);
      FilePickerPlatform.instance = plattform;
      final ergebnis = await container.read(speicherdialogProvider)(
        dateiname: 'Steuerbelege 2027.csv',
        inhalt: inhalt,
        titel: 'Steuerbelege speichern',
        startordner: _dokumente,
      );
      expect(ergebnis, antwort);
      expect(plattform.aufrufe, [
        {
          'Name': 'Steuerbelege 2027.csv',
          'Inhalt': inhalt,
          'Art': 'text/csv',
          'Titel': 'Steuerbelege speichern',
          'Ordner': _dokumente,
        },
      ]);
    }
  });

  group('Ordner „Dokumente“', () {
    const kanal = MethodChannel('plugins.flutter.io/path_provider');

    Future<String?> ermittle(
        WidgetTester tester, Future<Object?> Function(MethodCall) antwort) async {
      final bote = tester.binding.defaultBinaryMessenger;
      bote.setMockMethodCallHandler(kanal, antwort);
      addTearDown(() => bote.setMockMethodCallHandler(kanal, null));
      final container = ProviderContainer();
      addTearDown(container.dispose);
      return container.read(ausgabeordnerProvider)();
    }

    testWidgets('kommt vom Betriebssystem', (tester) async {
      final ordner = await ermittle(
          tester, (a) async => a.method == 'getApplicationDocumentsDirectory' ? _dokumente : null);
      expect(ordner, _dokumente);
    });

    testWidgets('fehlt, wenn die Abfrage scheitert', (tester) async {
      expect(await ermittle(tester, (_) async => throw PlatformException(code: 'x')), isNull);
    });

    testWidgets('fehlt, wenn es ihn nicht gibt', (tester) async {
      expect(await ermittle(tester, (_) async => null), isNull);
    });
  });

  group('Eine Ausgabe zur Zeit', () {
    testWidgets('ein Doppelklick öffnet einen Dialog', (tester) async {
      final fertig = Completer<Uri?>();
      final texte = _zwischenablage(tester);
      final dialog = _Dialog(() => fertig.future);
      await _zeige(tester, dialog);
      await tester.tap(_speichern);
      await tester.tap(_speichern);
      await tester.pumpAndSettle();
      // Solange der Dialog offen ist, ruht auch „Kopieren“.
      await _tippe(tester, _kopieren);
      expect(dialog.aufrufe, hasLength(1));
      expect(texte, isEmpty);

      fertig.complete(_datei('Steuerbelege 2027.csv'));
      await tester.pumpAndSettle();
      expect(_meldung(tester), '23 Belege gespeichert: „Steuerbelege 2027.csv“.');
      await _tippe(tester, _kopieren);
      expect(texte, hasLength(1));
    });

    testWidgets('solange das Kopieren läuft, startet keine zweite', (tester) async {
      final fertig = Completer<void>();
      final texte = _zwischenablage(tester, warten: fertig.future);
      final dialog = _speichertAls('Steuerbelege 2027.csv');
      await _zeige(tester, dialog);
      await _tippe(tester, _kopieren);
      await _tippe(tester, _kopieren);
      await _tippe(tester, _speichern);
      expect(texte, hasLength(1));
      expect(dialog.aufrufe, isEmpty);
      expect(find.byType(SnackBar), findsNothing);

      fertig.complete();
      await tester.pumpAndSettle();
      expect(_meldung(tester), '23 Belege kopiert. Füge sie zum Beispiel in Excel ein.');
      await _tippe(tester, _speichern);
      expect(dialog.aufrufe, hasLength(1));
    });

    testWidgets('gilt auch beim Zurückkommen, und die Meldung erscheint trotzdem',
        (tester) async {
      final fertig = Completer<Uri?>();
      final dialog = _Dialog(() => fertig.future);
      final sichtbar = ValueNotifier(true);
      addTearDown(sichtbar.dispose);
      await _zeige(
        tester,
        dialog,
        kind: ValueListenableBuilder(
          valueListenable: sichtbar,
          builder: (_, da, _) => da ? _ausgabe() : const Text('Andere Seite'),
        ),
      );
      await _tippe(tester, _speichern);
      sichtbar.value = false;
      await tester.pumpAndSettle();
      sichtbar.value = true;
      await tester.pumpAndSettle();
      await _tippe(tester, _speichern);
      expect(dialog.aufrufe, hasLength(1));

      sichtbar.value = false;
      await tester.pumpAndSettle();
      fertig.complete(_datei('Steuerbelege 2027.csv'));
      await tester.pumpAndSettle();
      expect(find.text('Andere Seite'), findsOneWidget);
      expect(_meldung(tester), '23 Belege gespeichert: „Steuerbelege 2027.csv“.');
    });
  });

  group('Kopieren', () {
    for (final (was, anzahl, text) in [
      (_belege, 1, '1 Beleg kopiert. Füge ihn zum Beispiel in Excel ein.'),
      (_buchungen, 1, '1 Buchung kopiert. Füge sie zum Beispiel in Excel ein.'),
      (_belege, 23, '23 Belege kopiert. Füge sie zum Beispiel in Excel ein.'),
      (_buchungen, 1204, '1.204 Buchungen kopiert. Füge sie zum Beispiel in Excel ein.'),
    ]) {
      testWidgets(text, (tester) async {
        final texte = _zwischenablage(tester);
        final dialog = _speichertAls('x.csv');
        await _zeige(tester, dialog,
            kind: _ausgabe(tabelle: () => _mitZeilen(anzahl), was: was));
        await _tippe(tester, _kopieren);
        expect(texte, [kopiertext(_mitZeilen(anzahl))]);
        expect(_meldung(tester), text);
        expect(dialog.aufrufe, isEmpty);
      });
    }

    testWidgets('scheitert die Zwischenablage, sagt es die App; danach geht es wieder',
        (tester) async {
      var belegt = true;
      final texte = _zwischenablage(tester, fehler: () => belegt);
      await _zeige(tester, _speichertAls('x.csv'));
      await _tippe(tester, _kopieren);
      expect(_meldung(tester), 'Das ließ sich nicht kopieren. Versuch es noch einmal.');
      belegt = false;
      await _tippe(tester, _kopieren);
      expect(texte, hasLength(1));
      expect(_meldung(tester), '23 Belege kopiert. Füge sie zum Beispiel in Excel ein.');
    });
  });

  group('Knöpfe', () {
    testWidgets('ohne Tabelle sind beide gesperrt, und der Tooltip nennt den Grund',
        (tester) async {
      final texte = _zwischenablage(tester);
      final dialog = _speichertAls('x.csv');
      await _zeige(tester, dialog, kind: _ausgabe(gesperrt: true));
      final maus = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await maus.addPointer(location: const Offset(900, 600));
      for (final knopf in [_speichern, _kopieren]) {
        expect(tester.widget<OutlinedButton>(knopf).onPressed, isNull);
        await _tippe(tester, knopf);
        await maus.moveTo(tester.getCenter(knopf));
        await tester.pumpAndSettle();
        expect(find.text('Für 2027 gibt es noch keine Belege.'), findsOneWidget);
        await maus.moveTo(const Offset(900, 600));
        await tester.pumpAndSettle();
        expect(find.text('Für 2027 gibt es noch keine Belege.'), findsNothing);
      }
      expect(dialog.aufrufe, isEmpty);
      expect(texte, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
      await maus.removePointer();
    });

    testWidgets('freie Knöpfe haben je ihren Tooltip', (tester) async {
      await _zeige(tester, _speichertAls('x.csv'));
      Tooltip um(Finder knopf) =>
          tester.widget<Tooltip>(find.ancestor(of: knopf, matching: find.byType(Tooltip)));
      expect(um(_speichern).message, _csvTooltip);
      expect(um(_kopieren).message, _kopierenTooltip);
      // Lange Tooltips brechen um, statt quer über das Fenster zu laufen.
      expect(um(_speichern).constraints?.maxWidth, 420);
      expect(um(_kopieren).constraints?.maxWidth, 420);
    });

    testWidgets('mit der Tastatur erreichbar, erst Speichern, dann Kopieren', (tester) async {
      final texte = _zwischenablage(tester);
      final dialog = _speichertAls('x.csv');
      await _zeige(tester, dialog);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(dialog.aufrufe, hasLength(1));
      expect(texte, isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(texte, hasLength(1));
    });
  });

  group('Fenster 1100 × 700', () {
    testWidgets('in der umgebrochenen Filterzeile bleiben beide Knöpfe nebeneinander',
        (tester) async {
      final suche = TextEditingController();
      addTearDown(suche.dispose);
      await _zeige(
        tester,
        _scheitertMit(_windowsfehler(32)),
        kind: SizedBox(
          width: 500,
          child: Wrap(
            spacing: Mass.abstand8,
            runSpacing: Mass.abstand8,
            children: [
              Suchfeld(controller: suche, hinweis: 'Suchen', onChanged: (_) {}),
              _ausgabe(),
            ],
          ),
        ),
      );
      final links = tester.getRect(_speichern);
      final rechts = tester.getRect(_kopieren);
      expect(links.top, greaterThan(tester.getRect(find.byType(Suchfeld)).bottom));
      expect(rechts.top, links.top);
      expect(rechts.left - links.right, Mass.abstand8);

      // Die längste Meldung steht ungekürzt darunter.
      await _tippe(tester, _speichern);
      expect(tester.takeException(), isNull);
      final text = tester.widget<Text>(find.text(_gesperrtText));
      expect(text.maxLines, isNull);
      expect(text.overflow, isNull);
      expect(tester.getRect(find.text(_gesperrtText)).bottom, lessThanOrEqualTo(700));
    });

    testWidgets('in einer sehr schmalen Zeile stehen sie untereinander', (tester) async {
      await _zeige(tester, _speichertAls('x.csv'),
          kind: SizedBox(width: 200, child: _ausgabe()));
      expect(tester.takeException(), isNull);
      final oben = tester.getRect(_speichern);
      final unten = tester.getRect(_kopieren);
      expect(unten.left, oben.left);
      expect(unten.top, greaterThanOrEqualTo(oben.bottom + Mass.abstand8));
      expect(oben.right, lessThanOrEqualTo(200));
    });
  });
}
