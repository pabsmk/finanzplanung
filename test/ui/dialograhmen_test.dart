import 'dart:async';

import 'package:finanzplanung/ui/widgets/dialograhmen.dart';
import 'package:finanzplanung/ui/widgets/formularzeile.dart';
import 'package:finanzplanung/ui/widgets/rueckfrage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Ein Formulardialog wie in den Modulen: prüft, sperrt sich selbst erst mit
/// `setState` und schließt nach dem Speichern mit `pop` – das Speichern
/// wartet auf [schreiben], damit der Test bestimmt, wann es fertig ist.
class _Probedialog extends StatefulWidget {
  const _Probedialog({
    required this.protokoll,
    this.schreiben,
    this.mitLoeschen = false,
    this.enterSpeichert = true,
  });

  final List<String> protokoll;
  final Completer<void>? schreiben;
  final bool mitLoeschen;
  final bool enterSpeichert;

  @override
  State<_Probedialog> createState() => _ProbedialogState();
}

class _ProbedialogState extends State<_Probedialog> {
  final _formular = GlobalKey<FormState>();
  final _betrag = TextEditingController();
  bool _speichert = false;

  @override
  void dispose() {
    _betrag.dispose();
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    widget.protokoll.add('speichere ${_betrag.text}');
    await widget.schreiben?.future;
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    if (!await loeschenBestaetigen(context, 'Eintrag löschen?', '„Probe“ wird gelöscht.')) {
      return;
    }
    widget.protokoll.add('lösche');
    await widget.schreiben?.future;
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => Dialograhmen(
        titel: 'Probe',
        formular: _formular,
        enterSpeichert: widget.enterSpeichert,
        onSpeichern: _speichert ? null : _speichern,
        onLoeschen: !widget.mitLoeschen || _speichert ? null : _loeschen,
        kinder: [
          Formularzeile(felder: [
            TextFormField(
              controller: _betrag,
              decoration: const InputDecoration(labelText: 'Betrag'),
              validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
            ),
            DropdownButtonFormField<String>(
              initialValue: 'a',
              decoration: const InputDecoration(labelText: 'Art'),
              items: const [
                DropdownMenuItem(value: 'a', child: Text('Erste')),
                DropdownMenuItem(value: 'b', child: Text('Zweite')),
              ],
              onChanged: (_) {},
            ),
          ]),
        ],
      );
}

/// Startseite → „Seite dahinter“ → Dialog. Ein überzähliges `pop` schlösse
/// die Seite dahinter mit; die Tests prüfen deshalb, dass sie stehen bleibt.
Future<void> _oeffne(
  WidgetTester tester,
  Widget dialog, {
  Size fenster = const Size(1440, 960),
}) async {
  tester.view.physicalSize = fenster;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (context) => Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<void>(context: context, builder: (_) => dialog),
                  child: const Text('Seite dahinter'),
                ),
              ),
            ),
          )),
          child: const Text('Startseite'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('Startseite'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Seite dahinter'));
  await tester.pumpAndSettle();
}

Finder get _betrag => find.widgetWithText(TextFormField, 'Betrag');

/// Der Dialog ist zu, die Seite dahinter steht noch.
void _nurDerDialogIstZu() {
  expect(find.byType(Dialog), findsNothing);
  expect(find.text('Seite dahinter'), findsOneWidget);
}

/// Die sichtbare Fläche der Rückfrage (das AlertDialog selbst füllt das Fenster).
Finder get _flaeche =>
    find.descendant(of: find.byType(AlertDialog), matching: find.byType(Material)).first;

void main() {
  group('Enter speichert', () {
    testWidgets('Enter in einem Textfeld speichert wie der Knopf, auch über den Ziffernblock',
        (tester) async {
      for (final taste in [LogicalKeyboardKey.enter, LogicalKeyboardKey.numpadEnter]) {
        final protokoll = <String>[];
        await _oeffne(tester, _Probedialog(protokoll: protokoll));
        await tester.enterText(_betrag, '42');
        await tester.sendKeyEvent(taste);
        await tester.pumpAndSettle();
        expect(protokoll, ['speichere 42']);
        _nurDerDialogIstZu();
      }
    });

    testWidgets('ein Fehler hält den Dialog offen; danach speichert Enter wieder', (tester) async {
      final protokoll = <String>[];
      await _oeffne(tester, _Probedialog(protokoll: protokoll));
      await tester.tap(_betrag);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Pflichtfeld'), findsOneWidget);
      expect(protokoll, isEmpty);
      // Die Schreibmarke bleibt im Feld; nach der Korrektur genügt Enter.
      await tester.enterText(_betrag, '7');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(protokoll, ['speichere 7']);
      _nurDerDialogIstZu();
    });

    testWidgets('Enter mit Strg, Umschalt oder Alt speichert nicht', (tester) async {
      final protokoll = <String>[];
      await _oeffne(tester, _Probedialog(protokoll: protokoll));
      await tester.enterText(_betrag, '42');
      for (final halten in [
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.altLeft,
      ]) {
        await tester.sendKeyDownEvent(halten);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(halten);
        await tester.pumpAndSettle();
      }
      expect(protokoll, isEmpty);
      expect(find.byType(Dialog), findsOneWidget);
    });

    testWidgets('auf einem Auswahlfeld öffnet Enter die Auswahl, auf „Abbrechen“ schließt es',
        (tester) async {
      final protokoll = <String>[];
      await _oeffne(tester, _Probedialog(protokoll: protokoll));
      await tester.enterText(_betrag, '42');
      // Tab führt vom Betrag zum Auswahlfeld „Art“.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Zweite'), findsWidgets);
      expect(protokoll, isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);

      // Weiter mit Tab bis „Abbrechen“ – ohne „Löschen“ ist das der nächste Knopf.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(
        Focus.of(tester.element(find.text('Abbrechen'))).hasFocus,
        isTrue,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(protokoll, isEmpty);
      _nurDerDialogIstZu();
    });

    testWidgets('mit enterSpeichert: false tut Enter im Textfeld nichts', (tester) async {
      final protokoll = <String>[];
      await _oeffne(tester, _Probedialog(protokoll: protokoll, enterSpeichert: false));
      await tester.enterText(_betrag, '42');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(protokoll, isEmpty);
      expect(find.byType(Dialog), findsOneWidget);
      // Der Knopf speichert weiter.
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(protokoll, ['speichere 42']);
      _nurDerDialogIstZu();
    });
  });

  group('kein doppeltes Auslösen', () {
    testWidgets('zwei Klicks auf „Speichern“ vor dem nächsten Bild speichern und schließen einmal',
        (tester) async {
      final protokoll = <String>[];
      final schreiben = Completer<void>();
      await _oeffne(tester, _Probedialog(protokoll: protokoll, schreiben: schreiben));
      await tester.enterText(_betrag, '42');
      await tester.tap(find.text('Speichern'));
      await tester.tap(find.text('Speichern'));
      await tester.pump();
      expect(protokoll, ['speichere 42']);
      schreiben.complete();
      await tester.pumpAndSettle();
      expect(protokoll, ['speichere 42']);
      _nurDerDialogIstZu();
    });

    testWidgets('Enter und Klick vor dem nächsten Bild speichern einmal', (tester) async {
      final protokoll = <String>[];
      final schreiben = Completer<void>();
      await _oeffne(tester, _Probedialog(protokoll: protokoll, schreiben: schreiben));
      await tester.enterText(_betrag, '42');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.tap(find.text('Speichern'));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(protokoll, ['speichere 42']);
      schreiben.complete();
      await tester.pumpAndSettle();
      expect(protokoll, ['speichere 42']);
      _nurDerDialogIstZu();
    });

    testWidgets('eine gehaltene Eingabetaste speichert einmal', (tester) async {
      final protokoll = <String>[];
      final schreiben = Completer<void>();
      await _oeffne(tester, _Probedialog(protokoll: protokoll, schreiben: schreiben));
      await tester.enterText(_betrag, '42');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      schreiben.complete();
      await tester.pumpAndSettle();
      expect(protokoll, ['speichere 42']);
      _nurDerDialogIstZu();
    });

    testWidgets('zweimal „Löschen“ öffnet eine Rückfrage und löscht einmal', (tester) async {
      final protokoll = <String>[];
      await _oeffne(tester, _Probedialog(protokoll: protokoll, mitLoeschen: true));
      final loeschen =
          tester.widget<TextButton>(find.widgetWithText(TextButton, 'Löschen')).onPressed!;
      // Zwei Klicks vor dem nächsten Bild treffen beide noch denselben Knopf.
      loeschen();
      loeschen();
      await tester.pumpAndSettle();
      expect(find.text('Eintrag löschen?'), findsOneWidget);

      await tester.tap(find.text('Löschen').last);
      await tester.pumpAndSettle();
      expect(protokoll, ['lösche']);
      _nurDerDialogIstZu();
    });

    testWidgets('„Abbrechen“ in der Rückfrage gibt „Löschen“ wieder frei', (tester) async {
      final protokoll = <String>[];
      await _oeffne(tester, _Probedialog(protokoll: protokoll, mitLoeschen: true));
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Abbrechen').last);
      await tester.pumpAndSettle();
      expect(find.text('Eintrag löschen?'), findsNothing);
      expect(protokoll, isEmpty);

      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();
      expect(find.text('Eintrag löschen?'), findsOneWidget);
      await tester.tap(find.text('Löschen').last);
      await tester.pumpAndSettle();
      expect(protokoll, ['lösche']);
      _nurDerDialogIstZu();
    });

    testWidgets('„Abbrechen“, Escape und Klick daneben schließen nicht, solange gespeichert wird',
        (tester) async {
      final protokoll = <String>[];
      final schreiben = Completer<void>();
      await _oeffne(tester, _Probedialog(protokoll: protokoll, schreiben: schreiben));
      await tester.enterText(_betrag, '42');
      await tester.tap(find.text('Speichern'));
      // Noch vor dem nächsten Bild: Der Knopf sieht frei aus, tut aber nichts.
      await tester.tap(find.text('Abbrechen'));
      await tester.pump();
      expect(find.byType(Dialog), findsOneWidget);
      expect(
        tester.widget<TextButton>(find.widgetWithText(TextButton, 'Abbrechen')).onPressed,
        isNull,
      );
      await tester.tap(find.text('Abbrechen'), warnIfMissed: false);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.tapAt(const Offset(20, 20));
      await tester.pump();
      expect(find.byType(Dialog), findsOneWidget);

      schreiben.complete();
      await tester.pumpAndSettle();
      expect(protokoll, ['speichere 42']);
      _nurDerDialogIstZu();
    });

    testWidgets('nach dem Schließen löst ein weiteres Enter nichts mehr aus', (tester) async {
      final protokoll = <String>[];
      await _oeffne(tester, _Probedialog(protokoll: protokoll));
      await tester.enterText(_betrag, '42');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      // Der Dialog schließt gerade; die Taste kommt mitten in den Übergang.
      await tester.pump(const Duration(milliseconds: 20));
      // Bis er verschwunden ist, bleibt er gesperrt – auch „Abbrechen“.
      expect(find.byType(Dialog), findsOneWidget);
      expect(
        tester.widget<TextButton>(find.widgetWithText(TextButton, 'Abbrechen')).onPressed,
        isNull,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(protokoll, ['speichere 42']);
      _nurDerDialogIstZu();
    });

    group('Sperre und Aussehen', () {
      /// Ein Rahmen ohne Felder, dessen Hauptknopf [aktion] auslöst und offen bleibt.
      Dialograhmen rahmen(Dialogaktion aktion) => Dialograhmen(
            titel: 'Probe',
            formular: GlobalKey<FormState>(),
            kinder: const [],
            onSpeichern: aktion,
          );

      VoidCallback? speichern(WidgetTester tester) =>
          tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Speichern')).onPressed;
      VoidCallback? abbrechen(WidgetTester tester) =>
          tester.widget<TextButton>(find.widgetWithText(TextButton, 'Abbrechen')).onPressed;
      bool kannSchliessen(WidgetTester tester) => (tester.widget(find.descendant(
            of: find.byType(Dialograhmen),
            matching: find.byWidgetPredicate((w) => w is PopScope),
          )) as PopScope)
              .canPop;

      testWidgets('eine synchrone Aktion lässt die Knöpfe frei, löst aber nicht zweimal aus',
          (tester) async {
        var aufrufe = 0;
        await _oeffne(tester, rahmen(() => aufrufe++));
        final knopf = speichern(tester)!;

        knopf();
        knopf();
        expect(aufrufe, 1);
        // Auch „Abbrechen“ wirkt bis zum nächsten Bild nicht.
        abbrechen(tester)!();
        await tester.pump();
        expect(find.byType(Dialog), findsOneWidget);

        // Kein graues Bild: Die Knöpfe sehen aus wie vorher.
        expect(speichern(tester), isNotNull);
        expect(abbrechen(tester), isNotNull);
        expect(kannSchliessen(tester), isTrue);
        // Mit dem Bild ist die Aktion fertig – sie lässt sich wieder auslösen.
        speichern(tester)!();
        expect(aufrufe, 2);
        await tester.pump();
      });

      testWidgets('eine Aktion mit Future sperrt sichtbar, bis sie fertig ist', (tester) async {
        var aufrufe = 0;
        var fertig = Completer<void>();
        await _oeffne(tester, rahmen(() {
          aufrufe++;
          return fertig.future;
        }));

        await tester.tap(find.text('Speichern'));
        await tester.pump();
        expect(speichern(tester), isNull);
        expect(abbrechen(tester), isNull);
        expect(kannSchliessen(tester), isFalse);
        await tester.pump(const Duration(seconds: 1));
        expect(speichern(tester), isNull);

        fertig.complete();
        // Ein Bild, bis die Future fertig gemeldet ist, eines für die Knöpfe.
        await tester.pump();
        await tester.pump();
        expect(speichern(tester), isNotNull);
        expect(abbrechen(tester), isNotNull);
        expect(kannSchliessen(tester), isTrue);

        fertig = Completer<void>()..complete();
        await tester.tap(find.text('Speichern'));
        await tester.pumpAndSettle();
        expect(aufrufe, 2);
      });

      testWidgets('eine Aktion, die wirft, gibt die Sperre wieder frei', (tester) async {
        var aufrufe = 0;
        await _oeffne(tester, rahmen(() {
          aufrufe++;
          throw StateError('Probe');
        }));
        final knopf = speichern(tester)!;

        expect(knopf, throwsStateError);
        expect(knopf, throwsStateError);
        expect(aufrufe, 2);
        await tester.pump();
        expect(speichern(tester), isNotNull);
        expect(find.byType(Dialog), findsOneWidget);
      });
    });
  });

  group('Knopfzeile', () {
    Dialograhmen vierKnoepfe() => Dialograhmen(
          titel: 'Importierte Buchung',
          formular: GlobalKey<FormState>(),
          breite: 608,
          onSpeichern: () {},
          onLoeschen: () {},
          loeschenText: 'Entfernen',
          nebenaktionText: 'Trotzdem übernehmen',
          onNebenaktion: () {},
          kinder: const [],
        );

    testWidgets('„Löschen“ und Nebenaktion stehen links mit 8 px Abstand', (tester) async {
      await _oeffne(tester, vierKnoepfe());
      final entfernen = tester.getRect(find.widgetWithText(TextButton, 'Entfernen'));
      final trotzdem = tester.getRect(find.widgetWithText(TextButton, 'Trotzdem übernehmen'));
      final abbrechen = tester.getRect(find.widgetWithText(TextButton, 'Abbrechen'));
      final speichern = tester.getRect(find.widgetWithText(FilledButton, 'Speichern'));
      expect(trotzdem.left - entfernen.right, 8);
      expect(trotzdem.top, entfernen.top);
      expect(speichern.left - abbrechen.right, 8);
      expect(abbrechen.top, entfernen.top);
      expect(abbrechen.left, greaterThan(trotzdem.right));
    });

    testWidgets('in einem schmalen Fenster rücken die linken Knöpfe untereinander',
        (tester) async {
      await _oeffne(tester, vierKnoepfe(), fenster: const Size(560, 960));
      expect(tester.takeException(), isNull);
      final dialog = tester.getRect(find.byType(Dialog));
      final entfernen = tester.getRect(find.widgetWithText(TextButton, 'Entfernen'));
      final trotzdem = tester.getRect(find.widgetWithText(TextButton, 'Trotzdem übernehmen'));
      final speichern = tester.getRect(find.widgetWithText(FilledButton, 'Speichern'));
      expect(trotzdem.top, greaterThanOrEqualTo(entfernen.bottom));
      expect(trotzdem.left, entfernen.left);
      // Die rechten Knöpfe stehen unten bündig mit der letzten Zeile.
      expect(speichern.bottom, trotzdem.bottom);
      expect(speichern.right, lessThanOrEqualTo(dialog.right - 24));
    });
  });

  group('Rückfrage', () {
    const lang = '„Autokredit“ und alle dazu erfassten Raten und Sondertilgungen werden gelöscht. '
        'Das lässt sich nicht rückgängig machen.';

    Future<void> zeige(WidgetTester tester, Future<bool> Function(BuildContext) frage) async {
      await _oeffne(tester, const SizedBox());
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      unawaited(frage(tester.element(find.text('Seite dahinter'))));
      await tester.pumpAndSettle();
    }

    testWidgets('eine lange Löschrückfrage bleibt 480 breit und bricht um', (tester) async {
      await zeige(tester, (c) => loeschenBestaetigen(c, 'Kredit löschen?', lang));
      expect(tester.getSize(_flaeche).width, lessThanOrEqualTo(480));
      expect(tester.getSize(find.text(lang)).width, lessThanOrEqualTo(432));
      final loeschen = tester.widget<TextButton>(find.widgetWithText(TextButton, 'Löschen'));
      expect(loeschen.style?.foregroundColor?.resolve({}), isNot(isNull));
    });

    testWidgets('„Trotzdem speichern“ zeigt jeden Grund als Absatz, beide Knöpfe ungefärbt',
        (tester) async {
      bool? antwort;
      await _oeffne(tester, const SizedBox());
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      unawaited(trotzdemSpeichern(
        tester.element(find.text('Seite dahinter')),
        'Ablesung trotzdem speichern?',
        ['Das Datum liegt in der Zukunft.', lang],
      ).then((a) => antwort = a));
      await tester.pumpAndSettle();
      expect(find.text('Das Datum liegt in der Zukunft.\n\n$lang'), findsOneWidget);
      expect(tester.getSize(_flaeche).width, lessThanOrEqualTo(480));
      expect(
        tester.widget<TextButton>(find.widgetWithText(TextButton, 'Trotzdem speichern')).style,
        isNull,
      );
      // Escape bricht ab.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(antwort, isFalse);
    });
  });
}
