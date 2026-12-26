import 'dart:async';

import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/domain/verlauf/verlauf.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/widgets/archivhinweis.dart';
import 'package:finanzplanung/ui/widgets/betragsfeld.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/datum_feld.dart';
import 'package:finanzplanung/ui/widgets/dialograhmen.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/rueckfrage.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/verlaufskarte.dart';
import 'package:finanzplanung/ui/widgets/verlaufsstand_dialog.dart';
import 'package:finanzplanung/ui/widgets/verlaufstexte.dart';
import 'package:finanzplanung/ui/widgets/wertetabelle.dart';
import 'package:finanzplanung/ui/widgets/zeitraumwahl.dart';
import 'package:finanzplanung/ui/widgets/zweizeilig.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

final _stichtag = tag(2026, 12, 3);

/// Zeigt [kind] oben links in der Breite [breite], mit festem Stichtag.
Future<void> _zeige(WidgetTester tester, Widget kind, {double breite = 800}) async {
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [stichtagProvider.overrideWithValue(_stichtag)],
    child: MaterialApp(
      theme: appThema(),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: breite, child: kind),
        ),
      ),
    ),
  ));
}

/// Ergebnis eines Dialogs, der über einen Knopf geöffnet wurde.
class _Lauf {
  bool? ergebnis;
  bool geschlossen = false;
}

/// Öffnet [dialog] über `showDialog<bool>` und merkt sich sein Ergebnis.
Future<_Lauf> _oeffne(WidgetTester tester, Widget dialog) async {
  final lauf = _Lauf();
  await _zeige(
    tester,
    Builder(
      builder: (context) => TextButton(
        onPressed: () => showDialog<bool>(context: context, builder: (_) => dialog).then((e) {
          lauf
            ..ergebnis = e
            ..geschlossen = true;
        }),
        child: const Text('öffnen'),
      ),
    ),
  );
  await tester.tap(find.text('öffnen'));
  await tester.pumpAndSettle();
  return lauf;
}

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

Future<void> _eingeben(WidgetTester tester, String bezeichnung, String text) async {
  await tester.enterText(_feld(bezeichnung), text);
  await tester.pumpAndSettle();
}

String _feldtext(WidgetTester tester, String bezeichnung) =>
    tester.widget<TextFormField>(_feld(bezeichnung)).controller!.text;

TextButton _textknopf(WidgetTester tester, String text) =>
    tester.widget<TextButton>(find.widgetWithText(TextButton, text));

const _anbieter = 'Erhöhung durch den Anbieter';
const _anbieterHilfe = 'Dann erinnert dich die App an das Sonderkündigungsrecht.';
const _jahr2025 =
    'Das Jahr 2025 ist schon abgeschlossen; seine archivierten Werte rechnet die App nicht neu.';
const _hinweis = '„Warmmiete“ bekommt ab dem Monat des Datums einen neuen Betrag. Die Monate '
    'davor zählen weiter mit dem bisherigen Betrag.';

final _juli2025 = Stand(gueltigAb: tag(2025, 7, 1), wert: 1086.86);
final _nov2026 = Stand(gueltigAb: tag(2026, 11, 1), wert: 1127.51);
final _maerz2027 = Stand(gueltigAb: tag(2027, 3, 1), wert: 1150.0);

/// Die Warmmiete der Entwürfe: 1.050,00 € ab 01.06.2025 und drei Stände.
Zerlegung<double> _warmmiete({DateTime? beginn, DateTime? ende}) =>
    Verlauf(ausgangswert: 1050.0, staende: [_juli2025, _nov2026, _maerz2027])
        .zerlege(beginn: beginn ?? tag(2025, 6, 1), ende: ende);

void main() {
  group('Wertetabelle', () {
    Wertetabelle tabelle({double? mindestbreite, List<(String, VoidCallback?)>? aktionen}) =>
        mindestbreite == null
            ? Wertetabelle(
                titel: 'Tabelle',
                zusammenfassung: '',
                spalten: const [Wertespalte('Wert', breite: 116)],
                zeilen: const [Wertezeile('Zeile', ['1,00 €'])],
                aktionen: aktionen ?? const [],
              )
            : Wertetabelle(
                titel: 'Tabelle',
                zusammenfassung: '',
                spalten: const [Wertespalte('Wert', breite: 116)],
                zeilen: const [Wertezeile('Zeile', ['1,00 €'])],
                aktionen: aktionen ?? const [],
                mindestbreite: mindestbreite,
              );

    double waagerecht(WidgetTester tester) => tester
        .state<ScrollableState>(find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.right,
        ))
        .position
        .maxScrollExtent;

    testWidgets('ohne Angabe ist die Mindestbreite 1000 wie bisher', (tester) async {
      await _zeige(tester, tabelle());
      expect(tester.widget<Datentabelle>(find.byType(Datentabelle)).mindestbreite, 1000);
      expect(waagerecht(tester), 200);
    });

    testWidgets('mit Mindestbreite 0 ist sie so breit wie der Platz', (tester) async {
      await _zeige(tester, tabelle(mindestbreite: 0), breite: 560);
      expect(tester.widget<Datentabelle>(find.byType(Datentabelle)).mindestbreite, 0);
      expect(waagerecht(tester), 0);
      expect(tester.getSize(find.byType(Card)).width, 560);
    });

    testWidgets('ein Knopf ohne Aktion ist ausgegraut', (tester) async {
      var geklickt = 0;
      await _zeige(
        tester,
        tabelle(aktionen: [('Gesperrt', null), ('Frei', () => geklickt++)]),
        breite: 1200,
      );
      expect(_textknopf(tester, 'Gesperrt').onPressed, isNull);
      await _tippe(tester, find.text('Gesperrt'));
      expect(geklickt, 0);
      await _tippe(tester, find.text('Frei'));
      expect(geklickt, 1);
    });
  });

  group('Rückfrage', () {
    const text = 'Die Betragsänderung ab 07/2025 wird gelöscht. Ab dann gilt wieder 1.050,00 €.';

    Future<bool?> frage(WidgetTester tester, Future<bool> Function(BuildContext) aufruf) async {
      bool? antwort;
      await _zeige(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => antwort = await aufruf(context),
            child: const Text('fragen'),
          ),
        ),
      );
      await _tippe(tester, find.text('fragen'));
      return antwort;
    }

    testWidgets('mit Hinweis steht ein Band vom Typ Info unter dem Text', (tester) async {
      await frage(
        tester,
        (context) => rueckfrage(
          context,
          titel: 'Frage?',
          text: text,
          bestaetigen: 'Ja',
          hinweis: _jahr2025,
        ),
      );
      final band = tester.widget<Hinweisband>(find.byType(Hinweisband));
      expect(band.typ, StatusTyp.info);
      expect(band.text, _jahr2025);
      final satz = tester.getRect(find.text(text));
      final flaeche = tester.getRect(find.byType(Hinweisband));
      expect(flaeche.top - satz.bottom, 16);
      expect(flaeche.width, rueckfrageTextbreite);
      expect(flaeche.left, satz.left);
    });

    testWidgets('ohne Hinweis wie bisher, auch mit Typ', (tester) async {
      await frage(
        tester,
        (context) => rueckfrage(
          context,
          titel: 'Frage?',
          text: text,
          bestaetigen: 'Ja',
          hinweisTyp: StatusTyp.warnung,
        ),
      );
      expect(find.byType(Hinweisband), findsNothing);
      final inhalt = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byWidgetPredicate(
          (w) => w is ConstrainedBox && w.constraints.maxWidth == rueckfrageTextbreite,
        ),
      );
      expect(tester.widget<ConstrainedBox>(inhalt).child, isA<Text>());
    });

    testWidgets('mit Typ Warnung trägt das Band diesen Typ', (tester) async {
      await frage(
        tester,
        (context) => rueckfrage(
          context,
          titel: 'Frage?',
          text: text,
          bestaetigen: 'Ja',
          hinweis: 'Achtung',
          hinweisTyp: StatusTyp.warnung,
        ),
      );
      expect(tester.widget<Hinweisband>(find.byType(Hinweisband)).typ, StatusTyp.warnung);
    });

    testWidgets('Löschen bestätigen reicht Hinweis und Typ durch', (tester) async {
      await frage(
        tester,
        (context) => loeschenBestaetigen(
          context,
          'Zahlung löschen?',
          text,
          hinweis: 'Achtung',
          hinweisTyp: StatusTyp.warnung,
        ),
      );
      expect(find.text('Zahlung löschen?'), findsOneWidget);
      final band = tester.widget<Hinweisband>(find.byType(Hinweisband));
      expect(band.typ, StatusTyp.warnung);
      expect(band.text, 'Achtung');
    });

    testWidgets('Löschen bestätigen: ohne Typ Info, ohne Hinweis kein Band', (tester) async {
      var antwort = await frage(
        tester,
        (context) => loeschenBestaetigen(context, 'Weg?', text, hinweis: _jahr2025),
      );
      expect(tester.widget<Hinweisband>(find.byType(Hinweisband)).typ, StatusTyp.info);
      await _tippe(tester, find.text('Löschen'));

      antwort = await frage(tester, (context) => loeschenBestaetigen(context, 'Weg?', text));
      expect(antwort, isNull);
      expect(find.byType(Hinweisband), findsNothing);
    });
  });

  group('Betragsfeld', () {
    Future<GlobalKey<FormState>> zeigeFeld(
      WidgetTester tester,
      TextEditingController controller, {
      bool leerErlaubt = false,
      String? negativText = 'Der Wert darf nicht negativ sein',
      String? Function(double)? pruefen,
    }) async {
      final formular = GlobalKey<FormState>();
      await _zeige(
        tester,
        Form(
          key: formular,
          child: Betragsfeld(
            controller: controller,
            bezeichnung: 'Betrag',
            leerErlaubt: leerErlaubt,
            negativText: negativText,
            pruefen: pruefen,
          ),
        ),
      );
      return formular;
    }

    Future<String?> fehler(WidgetTester tester, GlobalKey<FormState> f, String text) async {
      await tester.enterText(find.byType(TextFormField), text);
      f.currentState!.validate();
      await tester.pump();
      final decorator = tester.widget<InputDecorator>(find.byType(InputDecorator));
      return decorator.decoration.errorText;
    }

    testWidgets('prüft leer, unlesbar, negativ und dann die eigene Prüfung', (tester) async {
      final geprueft = <double>[];
      final c = TextEditingController();
      addTearDown(c.dispose);
      final f = await zeigeFeld(
        tester,
        c,
        pruefen: (w) {
          geprueft.add(w);
          return w > 100 ? 'zu groß' : null;
        },
      );
      expect(await fehler(tester, f, ''), 'Bitte eine Zahl angeben');
      expect(await fehler(tester, f, '   '), 'Bitte eine Zahl angeben');
      expect(await fehler(tester, f, 'zwölf'), 'Bitte eine Zahl angeben');
      expect(await fehler(tester, f, '-3'), 'Der Wert darf nicht negativ sein');
      expect(geprueft, isEmpty);
      expect(await fehler(tester, f, '120,50'), 'zu groß');
      expect(await fehler(tester, f, '1.234,50'), 'zu groß');
      expect(await fehler(tester, f, '99'), isNull);
      expect(geprueft, [120.5, 1234.5, 99]);
    });

    testWidgets('leer erlaubt, negativ erlaubt', (tester) async {
      final geprueft = <double>[];
      final c = TextEditingController();
      addTearDown(c.dispose);
      final f = await zeigeFeld(
        tester,
        c,
        leerErlaubt: true,
        negativText: null,
        pruefen: (w) {
          geprueft.add(w);
          return null;
        },
      );
      expect(await fehler(tester, f, ''), isNull);
      expect(await fehler(tester, f, 'x'), 'Bitte eine Zahl angeben');
      expect(await fehler(tester, f, '-3'), isNull);
      expect(geprueft, [-3]);
    });

    testWidgets('eigene Texte und Parameter des Felds', (tester) async {
      final c = TextEditingController(text: '5');
      addTearDown(c.dispose);
      final formular = GlobalKey<FormState>();
      await _zeige(
        tester,
        Form(
          key: formular,
          child: Betragsfeld(
            controller: c,
            bezeichnung: 'Neuer Beitrag',
            hilfe: 'bisher 92,00 €',
            autofocus: true,
            unlesbarText: 'Beitrag angeben, z. B. 120,00',
            negativText: 'Beitrag darf nicht negativ sein',
            einheit: '%',
            bezeichnungOben: true,
            hilfeZeilen: 2,
          ),
        ),
      );
      final feld = tester.widget<TextField>(find.byType(TextField));
      final d = feld.decoration!;
      expect(d.labelText, 'Neuer Beitrag');
      expect(d.helperText, 'bisher 92,00 €');
      expect(d.helperMaxLines, 2);
      expect(d.suffixText, '%');
      expect(d.floatingLabelBehavior, FloatingLabelBehavior.always);
      expect(feld.autofocus, isTrue);
      expect(feld.keyboardType, const TextInputType.numberWithOptions(decimal: true));
      expect(await fehler(tester, formular, ''), 'Beitrag angeben, z. B. 120,00');
      expect(await fehler(tester, formular, '-1'), 'Beitrag darf nicht negativ sein');
    });

    testWidgets('Vorgaben des Felds', (tester) async {
      final c = TextEditingController();
      addTearDown(c.dispose);
      await zeigeFeld(tester, c);
      final feld = tester.widget<TextField>(find.byType(TextField));
      final d = feld.decoration!;
      expect(d.suffixText, '€');
      expect(d.helperText, isNull);
      expect(d.helperMaxLines, isNull);
      expect(d.floatingLabelBehavior, isNot(FloatingLabelBehavior.always));
      expect(feld.autofocus, isFalse);
    });

    test('der Wert ist die gelesene Zahl, leer oder unlesbar null', () {
      expect(Betragsfeld.wert(TextEditingController(text: '1.234,50')), 1234.5);
      expect(Betragsfeld.wert(TextEditingController(text: '83,3333')), closeTo(83.3333, 1e-9));
      expect(Betragsfeld.wert(TextEditingController()), isNull);
      expect(Betragsfeld.wert(TextEditingController(text: 'abc')), isNull);
    });
  });

  group('Hilfe über zwei Zeilen in einem schmalen Feld', () {
    const abweichung = 'Leer: Jede Abweichung wird gemeldet.';
    const vertragsjahr = 'Zählt im Plan bis zu diesem Monat.';

    RenderParagraph absatz(WidgetTester tester, String text) =>
        tester.renderObject<RenderParagraph>(find.text(text));

    testWidgets('Betragsfeld mit zwei Zeilen zeigt die Hilfe ganz', (tester) async {
      final c = TextEditingController();
      addTearDown(c.dispose);
      await _zeige(
        tester,
        Betragsfeld(
          controller: c,
          bezeichnung: 'Erlaubte Abweichung',
          hilfe: abweichung,
          hilfeZeilen: 2,
        ),
        breite: 176,
      );
      final p = absatz(tester, abweichung);
      expect(p.didExceedMaxLines, isFalse);
      expect(p.size.height, greaterThan(p.preferredLineHeight * 1.5));
    });

    testWidgets('Betragsfeld ohne Angabe bleibt einzeilig wie bisher', (tester) async {
      final c = TextEditingController();
      addTearDown(c.dispose);
      await _zeige(
        tester,
        Betragsfeld(controller: c, bezeichnung: 'Erlaubte Abweichung', hilfe: abweichung),
        breite: 176,
      );
      final p = absatz(tester, abweichung);
      expect(p.didExceedMaxLines, isTrue);
      expect(p.size.height, lessThan(p.preferredLineHeight * 1.5));
    });

    for (final (zeilen, text) in [
      (2, vertragsjahr),
      (3, 'Ohne Enddatum zählt der gekündigte Vertrag im Plan nicht.'),
    ]) {
      testWidgets('Datumsfeld mit $zeilen Zeilen zeigt die Hilfe ganz', (tester) async {
        final c = TextEditingController();
        addTearDown(c.dispose);
        await _zeige(
          tester,
          DatumFeld(
            controller: c,
            bezeichnung: 'Endet am',
            kalenderStart: _stichtag,
            hilfe: text,
            hilfeZeilen: zeilen,
          ),
          breite: 176,
        );
        final p = absatz(tester, text);
        expect(p.didExceedMaxLines, isFalse);
        expect(p.size.height, greaterThan(p.preferredLineHeight * 1.5));
        expect(
          tester.widget<TextField>(find.byType(TextField)).decoration!.helperMaxLines,
          zeilen,
        );
      });
    }

    testWidgets('Datumsfeld ohne Angabe bleibt einzeilig wie bisher', (tester) async {
      final c = TextEditingController();
      addTearDown(c.dispose);
      await _zeige(
        tester,
        DatumFeld(
          controller: c,
          bezeichnung: 'Endet am',
          kalenderStart: _stichtag,
          hilfe: vertragsjahr,
        ),
        breite: 176,
      );
      final p = absatz(tester, vertragsjahr);
      expect(p.didExceedMaxLines, isTrue);
      expect(tester.widget<TextField>(find.byType(TextField)).decoration!.helperMaxLines, isNull);
    });
  });

  group('Ein langer Fehler in einem schmalen Feld bricht um', () {
    const fehler = 'Beginnt erst am 01.01.2024 – Beitrag dort ändern';

    /// Zeigt [feld] in halber Dialogbreite, prüft es und liefert den Absatz des Fehlers.
    Future<RenderParagraph> geprueft(WidgetTester tester, Widget feld) async {
      final formular = GlobalKey<FormState>();
      await _zeige(tester, Form(key: formular, child: feld), breite: 268);
      expect(formular.currentState!.validate(), isFalse);
      await tester.pumpAndSettle();
      return tester.renderObject<RenderParagraph>(find.text(fehler));
    }

    testWidgets('Datumsfeld zeigt den Fehler ganz', (tester) async {
      final c = TextEditingController(text: '01.12.2023');
      addTearDown(c.dispose);
      final p = await geprueft(
        tester,
        DatumFeld(
          controller: c,
          bezeichnung: 'Gültig ab',
          kalenderStart: _stichtag,
          pruefen: (_) => fehler,
        ),
      );
      expect(p.didExceedMaxLines, isFalse);
      expect(p.size.height, greaterThan(p.preferredLineHeight * 1.5));
    });

    testWidgets('Betragsfeld zeigt den Fehler ganz', (tester) async {
      final c = TextEditingController(text: '120,00');
      addTearDown(c.dispose);
      final p = await geprueft(
        tester,
        Betragsfeld(controller: c, bezeichnung: 'Neuer Beitrag', pruefen: (_) => fehler),
      );
      expect(p.didExceedMaxLines, isFalse);
      expect(p.size.height, greaterThan(p.preferredLineHeight * 1.5));
    });

    testWidgets('ein kurzer Fehler bleibt einzeilig', (tester) async {
      final c = TextEditingController();
      addTearDown(c.dispose);
      final formular = GlobalKey<FormState>();
      await _zeige(
        tester,
        Form(key: formular, child: Betragsfeld(controller: c, bezeichnung: 'Neuer Beitrag')),
        breite: 268,
      );
      expect(formular.currentState!.validate(), isFalse);
      await tester.pumpAndSettle();
      final p = tester.renderObject<RenderParagraph>(find.text('Bitte eine Zahl angeben'));
      expect(p.size.height, lessThan(p.preferredLineHeight * 1.5));
    });
  });

  group('Abgeschlossene Jahre', () {
    test('der Satz nennt ein Jahr, zwei oder drei Jahre, ohne Jahr nichts', () {
      expect(archivsatz([]), isNull);
      expect(archivsatz([2025]), _jahr2025);
      expect(
        archivsatz([2024, 2025]),
        'Die Jahre 2024 und 2025 sind schon abgeschlossen; ihre archivierten Werte rechnet '
        'die App nicht neu.',
      );
      expect(
        archivsatz([2023, 2024, 2025]),
        'Die Jahre 2023, 2024 und 2025 sind schon abgeschlossen; ihre archivierten Werte '
        'rechnet die App nicht neu.',
      );
    });

    test('die Jahre ab einem Tag: aufsteigend, ohne Doppelte', () {
      expect(archivjahreAb([2025, 2022, 2024, 2025, 2023], tag(2024, 7, 1)), [2024, 2025]);
      expect(archivjahreAb([2022, 2023], tag(2024, 1, 1)), isEmpty);
      expect(archivjahreAb([2025, 2023], tag(2020, 12, 31)), [2023, 2025]);
      expect(archivjahreAb(const [], tag(2020, 1, 1)), isEmpty);
    });
  });

  group('Wörter und Sätze zum Verlauf', () {
    test('Aktion, Wort, Sperre des Intervalls', () {
      expect(aenderungAktion('Betrag'), 'Betrag ändern ab …');
      expect(aenderungAktion('Beitrag'), 'Beitrag ändern ab …');
      expect(aenderungWort('Betrag'), 'Betragsänderung');
      expect(aenderungWort('Beitrag'), 'Beitragsänderung');
      expect(aenderungWort('Betrag', mehrzahl: true), 'Betragsänderungen');
      expect(aenderungWort('Beitrag', mehrzahl: true), 'Beitragsänderungen');
      expect(
        intervallSperre('Betrag'),
        'Solange es Betragsänderungen gibt, bleibt das Intervall fest.',
      );
      expect(
        intervallSperre('Beitrag'),
        'Solange es Beitragsänderungen gibt, bleibt das Intervall fest.',
      );
      expect(erstSpeichernText, 'Speichere zuerst deine Änderungen.');
    });

    test('nächste Änderung als zweite Zeile', () {
      expect(
        naechsteAenderungText(Stand(gueltigAb: tag(2027, 2, 1), wert: 255)),
        'ab 02/2027: ${euro(255)}',
      );
      expect(euro(255), contains('255,00'));
    });

    test('ein sächliches Wort ohne Fugen-s, ein Text für den Wert 0', () {
      expect(aenderungWort('Budget', saechlich: true), 'Budgetänderung');
      expect(aenderungWort('Budget', mehrzahl: true, saechlich: true), 'Budgetänderungen');
      expect(aenderungWort('Betrag', saechlich: false), 'Betragsänderung');
      expect(
        naechsteAenderungText(Stand(gueltigAb: tag(2027, 4, 1), wert: 0), nullText: 'kein Budget'),
        'ab 04/2027: kein Budget',
      );
      expect(
        naechsteAenderungText(
          Stand(gueltigAb: tag(2027, 4, 1), wert: 210),
          nullText: 'kein Budget',
        ),
        'ab 04/2027: ${euro(210)}',
      );
      expect(
        naechsteAenderungText(Stand(gueltigAb: tag(2027, 4, 1), wert: 0)),
        'ab 04/2027: ${euro(0)}',
      );
    });

    test('Gründe zu ruhenden Ständen', () {
      expect(ruhendGruende('Betrag', neuRuhend: 0, wiederWirksam: 0), isEmpty);
      expect(ruhendGruende('Betrag', neuRuhend: 1, wiederWirksam: 0), [
        '1 Betragsänderung liegt dann am oder vor dem Beginn oder nach dem Ende. Sie bleibt '
            'gespeichert, zählt aber nicht, solange Beginn und Ende so bleiben.',
      ]);
      expect(ruhendGruende('Betrag', neuRuhend: 3, wiederWirksam: 2), [
        '3 Betragsänderungen liegen dann am oder vor dem Beginn oder nach dem Ende. Sie bleiben '
            'gespeichert, zählen aber nicht, solange Beginn und Ende so bleiben.',
        '2 Betragsänderungen, die bisher nicht zählten, zählen dann wieder.',
      ]);
      expect(ruhendGruende('Beitrag', neuRuhend: 0, wiederWirksam: 1), [
        '1 Beitragsänderung, die bisher nicht zählte, zählt dann wieder.',
      ]);
      expect(ruhendGruende('Beitrag', neuRuhend: 2, wiederWirksam: 0), [
        '2 Beitragsänderungen liegen dann am oder vor dem Beginn oder nach dem Ende. Sie bleiben '
            'gespeichert, zählen aber nicht, solange Beginn und Ende so bleiben.',
      ]);
    });
  });

  group('Zwei Zeilen in einer Zelle', () {
    const oben = '1.234.567,89 €';
    const unten = 'ab 11/2027: 1.234.567,89 €';

    RenderParagraph absatz(WidgetTester tester, String text) =>
        tester.renderObject<RenderParagraph>(find.text(text));

    testWidgets('mit „ganz“ werden lange Zeilen kleiner, statt gekürzt zu werden', (tester) async {
      await _zeige(tester, const Zweizeilig(oben, unten, rechts: true, ganz: true), breite: 92);
      for (final text in [oben, unten]) {
        final p = absatz(tester, text);
        expect(p.didExceedMaxLines, isFalse);
        // Der Text ist breiter als die Zelle; gezeigt wird er in ihrer Breite.
        expect(p.size.width, greaterThan(92));
        final gezeigt = tester.getRect(
          find.ancestor(of: find.text(text), matching: find.byType(FittedBox)),
        );
        expect(gezeigt.left, moreOrLessEquals(0));
        expect(gezeigt.right, moreOrLessEquals(92));
      }
    });

    testWidgets('ohne „ganz“ enden lange Zeilen mit „…“', (tester) async {
      await _zeige(tester, const Zweizeilig(oben, unten), breite: 92);
      expect(find.byType(FittedBox), findsNothing);
      for (final text in [oben, unten]) {
        expect(absatz(tester, text).didExceedMaxLines, isTrue);
      }
    });

    testWidgets('kurze Zeilen stehen mit „ganz“ so da wie ohne', (tester) async {
      const kurzOben = '95,00 €';
      const kurzUnten = 'ab 02/2027: 105,00 €';
      Future<(Rect, Rect)> lage({required bool rechts, required bool ganz}) async {
        await _zeige(
          tester,
          Zweizeilig(kurzOben, kurzUnten, rechts: rechts, ganz: ganz),
          breite: 400,
        );
        return (tester.getRect(find.text(kurzOben)), tester.getRect(find.text(kurzUnten)));
      }

      for (final rechts in [false, true]) {
        final ohne = await lage(rechts: rechts, ganz: false);
        final mit = await lage(rechts: rechts, ganz: true);
        expect(mit, ohne, reason: 'rechts: $rechts');
        // Rechtsbündig enden beide Zeilen am Rand der Zelle.
        if (rechts) expect((mit.$1.right, mit.$2.right), (400, 400));
      }
    });
  });

  group('Verlaufskarte', () {
    String veraenderung(double neu, double alt) =>
        '${euroMitVorzeichen(neu - alt)} (${prozentMitVorzeichen((neu - alt) / alt)})';

    testWidgets('zeigt „ab Beginn“ und jeden Stand mit seiner Veränderung', (tester) async {
      await _zeige(
        tester,
        Verlaufskarte(
          titel: 'Betragsverlauf',
          zerlegung: _warmmiete(),
          aktionText: aenderungAktion('Betrag'),
        ),
        breite: 560,
      );
      expect(find.text('Betragsverlauf'), findsOneWidget);
      expect(find.text('gilt jeweils ab dem Monatsersten'), findsOneWidget);
      expect(find.text('Betrag ändern ab …'), findsOneWidget);
      expect(find.text('Gültig ab'), findsOneWidget);
      expect(find.text('Betrag'), findsOneWidget);
      expect(find.text('Hinweis'), findsOneWidget);
      final tabelle = tester.widget<Wertetabelle>(find.byType(Wertetabelle));
      expect([for (final z in tabelle.zeilen) z.position],
          ['ab Beginn', 'ab 07/2025', 'ab 11/2026', 'ab 03/2027']);
      expect([for (final z in tabelle.zeilen) z.werte.single],
          [euro(1050), euro(1086.86), euro(1127.51), euro(1150)]);
      expect([for (final z in tabelle.zeilen) z.hinweis], [
        '',
        veraenderung(1086.86, 1050),
        veraenderung(1127.51, 1086.86),
        veraenderung(1150, 1127.51),
      ]);
      expect(tabelle.zeilen[2].hinweis, contains('+3,7'));
      expect(tabelle.zeilen[2].hinweis, contains('40,65'));
      expect(find.text(veraenderung(1127.51, 1086.86)), findsOneWidget);
      expect(tabelle.mindestbreite, 540);
      expect(tabelle.hinweisbreite, 220);
      expect(tabelle.spalten.single.breite, 116);
      expect(tabelle.spalten.single.betont, isTrue);
      final betont = Theme.of(tester.element(find.byType(Verlaufskarte))).textTheme.labelLarge!;
      final stil = tester.widget<Text>(find.text(euro(1086.86))).style!;
      expect(stil.fontSize, betont.fontSize);
      expect(stil.fontWeight, betont.fontWeight);
    });

    testWidgets('ohne Stände nur die Zeile „ab Beginn“', (tester) async {
      await _zeige(
        tester,
        Verlaufskarte(
          titel: 'Beitragsverlauf',
          zerlegung: Verlauf(ausgangswert: 86.0).zerlege(),
          aktionText: aenderungAktion('Beitrag'),
        ),
        breite: 560,
      );
      final tabelle = tester.widget<Wertetabelle>(find.byType(Wertetabelle));
      expect(tabelle.zeilen, hasLength(1));
      expect(tabelle.zeilen.single.position, 'ab Beginn');
      expect(tabelle.zeilen.single.werte, [euro(86)]);
      expect(find.text('Betrag'), findsOneWidget);
      expect(find.text('Beitrag ändern ab …'), findsOneWidget);
    });

    testWidgets('ohne Prozent bei 0, unverändert, außerhalb der Laufzeit, Kennzeichen',
        (tester) async {
      final zerlegung = Verlauf(ausgangswert: 0.0, staende: [
        Stand(gueltigAb: tag(2024, 1, 1), wert: 10.0),
        Stand(gueltigAb: tag(2025, 3, 1), wert: 40.65),
        Stand(gueltigAb: tag(2026, 1, 1), wert: 40.654),
        Stand(gueltigAb: tag(2027, 1, 1), wert: 45.65),
        Stand(gueltigAb: tag(2028, 1, 1), wert: 50.0),
      ]).zerlege(beginn: tag(2024, 1, 1), ende: tag(2027, 12, 31));
      Future<List<String>> hinweise({String? kennzeichenText}) async {
        await _zeige(
          tester,
          Verlaufskarte(
            titel: 'Beitragsverlauf',
            zerlegung: zerlegung,
            aktionText: aenderungAktion('Beitrag'),
            gekennzeichnet: {tag(2027, 1, 1), DateTime(2028, 1, 1, 12)},
            kennzeichenText: kennzeichenText,
          ),
          breite: 560,
        );
        return [
          for (final z in tester.widget<Wertetabelle>(find.byType(Wertetabelle)).zeilen) z.hinweis,
        ];
      }

      const ruhend = 'zählt nicht – außerhalb der Laufzeit';
      const d = 45.65 - 40.654;
      final plus5 = '${euroMitVorzeichen(d)} (${prozentMitVorzeichen(d / 40.654)})';
      expect(
        await hinweise(),
        ['', ruhend, euroMitVorzeichen(40.65), 'unverändert', plus5, ruhend],
      );
      expect(euroMitVorzeichen(40.65), startsWith('+40,65'));
      expect(await hinweise(kennzeichenText: _anbieter), [
        '',
        ruhend,
        euroMitVorzeichen(40.65),
        'unverändert',
        '$plus5 · $_anbieter',
        '$ruhend · $_anbieter',
      ]);
    });

    testWidgets('Aktion und Antippen rufen die Rückrufe', (tester) async {
      var neu = 0;
      var anfang = 0;
      final getippt = <Stand<double>>[];
      await _zeige(
        tester,
        Verlaufskarte(
          titel: 'Betragsverlauf',
          zerlegung: _warmmiete(),
          aktionText: aenderungAktion('Betrag'),
          onNeu: () => neu++,
          onStand: getippt.add,
          onAusgangswert: () => anfang++,
        ),
        breite: 560,
      );
      await _tippe(tester, find.text('Betrag ändern ab …'));
      await _tippe(tester, find.text('ab Beginn'));
      await _tippe(tester, find.text('ab 11/2026'));
      await _tippe(tester, find.text('ab 07/2025'));
      expect(neu, 1);
      expect(anfang, 1);
      expect(getippt, [_nov2026, _juli2025]);
    });

    testWidgets('ohne Rückrufe ist die Aktion ausgegraut und keine Zeile antippbar',
        (tester) async {
      await _zeige(
        tester,
        Verlaufskarte(
          titel: 'Betragsverlauf',
          zerlegung: _warmmiete(),
          aktionText: aenderungAktion('Betrag'),
        ),
        breite: 560,
      );
      expect(_textknopf(tester, 'Betrag ändern ab …').onPressed, isNull);
      expect(tester.widget<Wertetabelle>(find.byType(Wertetabelle)).onTap, isNull);
    });

    testWidgets('nur eine Art Zeile antippbar: die andere tut nichts', (tester) async {
      final getippt = <Stand<double>>[];
      await _zeige(
        tester,
        Verlaufskarte(
          titel: 'Betragsverlauf',
          zerlegung: _warmmiete(),
          aktionText: aenderungAktion('Betrag'),
          onStand: getippt.add,
        ),
        breite: 560,
      );
      await _tippe(tester, find.text('ab Beginn'));
      expect(getippt, isEmpty);
      await _tippe(tester, find.text('ab 03/2027'));
      expect(getippt, [_maerz2027]);
    });

    testWidgets('gesperrt: Satz statt Zusammenfassung, Aktion und Zeilen ohne Wirkung',
        (tester) async {
      var neu = 0;
      var anfang = 0;
      final getippt = <Stand<double>>[];
      await _zeige(
        tester,
        Verlaufskarte(
          titel: 'Betragsverlauf',
          zerlegung: _warmmiete(),
          aktionText: aenderungAktion('Betrag'),
          onNeu: () => neu++,
          onStand: getippt.add,
          onAusgangswert: () => anfang++,
          gesperrt: true,
        ),
        breite: 560,
      );
      expect(find.text('Speichere zuerst deine Änderungen.'), findsOneWidget);
      expect(find.text(erstSpeichernText), findsOneWidget);
      expect(find.text('gilt jeweils ab dem Monatsersten'), findsNothing);
      expect(_textknopf(tester, 'Betrag ändern ab …').onPressed, isNull);
      expect(tester.widget<Wertetabelle>(find.byType(Wertetabelle)).onTap, isNull);
      await _tippe(tester, find.text('Betrag ändern ab …'));
      await _tippe(tester, find.text('ab Beginn'));
      await _tippe(tester, find.text('ab 11/2026'));
      expect(neu, 0);
      expect(anfang, 0);
      expect(getippt, isEmpty);
    });

    for (final (hinweisbreite, platz) in [(220.0, 540.0), (320.0, 640.0)]) {
      testWidgets(
          'braucht mit Hinweis $hinweisbreite die Breite $platz; '
          'darunter lässt sie sich verschieben, statt überzulaufen', (tester) async {
        Future<double> verschiebbar(double breite, {bool gesperrt = false}) async {
          await _zeige(
            tester,
            Verlaufskarte(
              titel: 'Beitragsverlauf',
              zerlegung: Verlauf(ausgangswert: 92.0, staende: [
                Stand(gueltigAb: tag(2027, 1, 1), wert: 1234567.89),
              ]).zerlege(),
              aktionText: aenderungAktion('Beitrag'),
              onNeu: () {},
              hinweisbreite: hinweisbreite,
              gesperrt: gesperrt,
            ),
            breite: breite,
          );
          expect(tester.takeException(), isNull);
          // Monat und Titel stehen ganz da, der Titel in einer Zeile.
          final monat = tester.renderObject<RenderParagraph>(find.text('ab 01/2027'));
          expect(monat.didExceedMaxLines, isFalse);
          final titel = tester.renderObject<RenderParagraph>(find.text('Beitragsverlauf'));
          expect(titel.size.height, lessThan(titel.preferredLineHeight * 1.5));
          return tester
              .state<ScrollableState>(find.byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.right,
              ))
              .position
              .maxScrollExtent;
        }

        expect(Verlaufskarte.mindestbreite(hinweisbreite), platz);
        expect(await verschiebbar(platz), 0);
        expect(await verschiebbar(platz, gesperrt: true), 0);
        expect(await verschiebbar(400), platz - 400);
        expect(await verschiebbar(300, gesperrt: true), platz - 300);
      });
    }

    for (final gesperrt in [false, true]) {
      const hinweisbreite = 220.0;
      testWidgets(
          'passt in einen Dialog der Breite 608 '
          '(Hinweis $hinweisbreite${gesperrt ? ', gesperrt' : ''})', (tester) async {
        await _zeige(
          tester,
          Dialograhmen(
            titel: 'Ausgabe bearbeiten',
            formular: GlobalKey<FormState>(),
            breite: 608,
            onSpeichern: () {},
            kinder: [
              Verlaufskarte(
                titel: 'Beitragsverlauf',
                zerlegung: Verlauf(ausgangswert: 92.0, staende: [
                  Stand(gueltigAb: tag(2027, 1, 1), wert: 1234567.89),
                  Stand(gueltigAb: tag(2029, 1, 1), wert: 1.0),
                ]).zerlege(ende: tag(2028, 12, 31)),
                aktionText: aenderungAktion('Beitrag'),
                onNeu: () {},
                gekennzeichnet: {tag(2027, 1, 1), tag(2029, 1, 1)},
                kennzeichenText: _anbieter,
                hinweisbreite: hinweisbreite,
                gesperrt: gesperrt,
              ),
            ],
          ),
          breite: 1400,
        );
        expect(tester.takeException(), isNull);
        final karte = find.byType(Verlaufskarte);
        final rollen = tester.state<ScrollableState>(find.descendant(
          of: karte,
          matching: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.right,
          ),
        ));
        expect(rollen.position.maxScrollExtent, 0);
        final flaeche = tester.getRect(find.descendant(of: karte, matching: find.byType(Card)));
        expect(flaeche.width, 560);
        final hinweis = tester.widget<Wertetabelle>(find.byType(Wertetabelle)).zeilen[2].hinweis;
        expect(hinweis, 'zählt nicht – außerhalb der Laufzeit · $_anbieter');
        final zeile = tester.getRect(find.text(hinweis));
        expect(zeile.right, lessThanOrEqualTo(flaeche.right));
        expect(zeile.width, greaterThan(0));
        final position = tester.getRect(find.text('Gültig ab'));
        final betrag = tester.getRect(find.text('Betrag'));
        expect(betrag.right - position.left, 560 - 2 * 20 - 16 - hinweisbreite);
        expect(betrag.right - 116 - 16 - position.left, 152);
        expect(find.text(gesperrt ? erstSpeichernText : 'gilt jeweils ab dem Monatsersten'),
            findsOneWidget);
      });
    }

    testWidgets('mit Text für 0: Wertspalte und Hinweise', (tester) async {
      await _zeige(
        tester,
        Verlaufskarte(
          titel: 'Budgetverlauf',
          zerlegung: Verlauf(ausgangswert: 0.0, staende: [
            Stand(gueltigAb: tag(2026, 11, 1), wert: 120.0),
            Stand(gueltigAb: tag(2027, 1, 1), wert: 0.0),
            Stand(gueltigAb: tag(2027, 3, 1), wert: 0.0),
            Stand(gueltigAb: tag(2027, 5, 1), wert: 132.0),
          ]).zerlege(),
          aktionText: aenderungAktion('Budget'),
          spaltentitel: 'Budget',
          nullText: 'kein Budget',
        ),
        breite: 560,
      );
      final tabelle = tester.widget<Wertetabelle>(find.byType(Wertetabelle));
      expect([for (final z in tabelle.zeilen) z.position],
          ['ab Beginn', 'ab 11/2026', 'ab 01/2027', 'ab 03/2027', 'ab 05/2027']);
      expect([for (final z in tabelle.zeilen) z.werte.single],
          ['kein Budget', euro(120), 'kein Budget', 'kein Budget', euro(132)]);
      expect([for (final z in tabelle.zeilen) z.hinweis],
          ['', euroMitVorzeichen(120), 'kein Budget mehr', 'unverändert', euroMitVorzeichen(132)]);
      expect(euroMitVorzeichen(120), startsWith('+120,00'));
      expect(find.text('Budget ändern ab …'), findsOneWidget);
      expect(find.text('Budget'), findsOneWidget);
    });

    testWidgets('mit Text für 0: Veränderungen zwischen Beträgen wie ohne', (tester) async {
      await _zeige(
        tester,
        Verlaufskarte(
          titel: 'Budgetverlauf',
          zerlegung: Verlauf(ausgangswert: 180.0, staende: [
            Stand(gueltigAb: tag(2027, 1, 1), wert: 190.0),
            Stand(gueltigAb: tag(2027, 4, 1), wert: 210.0),
          ]).zerlege(),
          aktionText: aenderungAktion('Budget'),
          nullText: 'kein Budget',
        ),
        breite: 560,
      );
      final tabelle = tester.widget<Wertetabelle>(find.byType(Wertetabelle));
      expect([for (final z in tabelle.zeilen) z.werte.single], [euro(180), euro(190), euro(210)]);
      expect([for (final z in tabelle.zeilen) z.hinweis], [
        '',
        '${euroMitVorzeichen(10)} (${prozentMitVorzeichen(10 / 180)})',
        '${euroMitVorzeichen(20)} (${prozentMitVorzeichen(20 / 190)})',
      ]);
      expect(tabelle.zeilen[1].hinweis, contains('+5,6'));
      expect(tabelle.zeilen[2].hinweis, contains('+10,5'));
    });
  });

  group('Dialog für einen Stand', () {
    VerlaufsstandDialog betragDialog({
      Zerlegung<double>? zerlegung,
      Stand<double>? bisher,
      double? vorgabeBetrag,
      DateTime? vorgabeAb,
      Iterable<int> archivjahre = const [],
      List<Standeingabe>? gespeichert,
      List<String>? geloescht,
      bool loeschbar = true,
    }) =>
        VerlaufsstandDialog(
          zerlegung: zerlegung ?? _warmmiete(),
          bisher: bisher,
          vorgabeBetrag: vorgabeBetrag,
          vorgabeAb: vorgabeAb,
          wort: 'Betrag',
          hinweis: _hinweis,
          bisherZusatz: 'monatlich',
          archivjahre: archivjahre,
          onSpeichern: (e) async => gespeichert?.add(e),
          onLoeschen: loeschbar ? () async => geloescht?.add('gelöscht') : null,
        );

    Dialograhmen rahmen(WidgetTester tester) =>
        tester.widget<Dialograhmen>(find.byType(Dialograhmen));

    String vorschau(WidgetTester tester) {
      final texte = [
        for (final t in tester.widgetList<Text>(find.descendant(
          of: find.byType(Dialograhmen),
          matching: find.byType(Text),
        )))
          t.data ?? '',
      ];
      return texte.firstWhere(
        (t) => t.startsWith('Bis ') || t.startsWith('Neuer ') && t.contains('Datum'),
      );
    }

    Future<void> speichern(WidgetTester tester, String knopf) =>
        _tippe(tester, find.widgetWithText(FilledButton, knopf));

    testWidgets('neu: Aufbau, Vorbelegung, Hilfe und Vorschau mit schon erfasstem Betrag',
        (tester) async {
      await _oeffne(tester, betragDialog());
      final r = rahmen(tester);
      expect(r.titel, 'Betrag ändern');
      expect(r.speichernText, 'Betrag ändern');
      expect(r.breite, 608);
      expect(r.onLoeschen, isNull);
      expect(r.nebenaktionText, isNull);
      expect(find.text('Löschen'), findsNothing);
      expect(find.text(_hinweis), findsOneWidget);
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(_feldtext(tester, 'Neuer Betrag'), '');
      expect(tester.widget<TextField>(find.byType(TextField).first).autofocus, isTrue);
      expect(_feldtext(tester, 'Gültig ab'), '01.01.2027');
      expect(find.text('gilt ab dem Monatsersten'), findsOneWidget);
      expect(find.text('bisher ${euro(1127.51)} · monatlich'), findsOneWidget);
      expect(
        vorschau(tester),
        'Neuer Betrag und Datum ergeben, bis wann der bisherige Betrag zählt.',
      );
      expect(find.byType(Hinweisband), findsNothing);

      await _eingeben(tester, 'Neuer Betrag', '1140');
      expect(
        vorschau(tester),
        'Bis 31.12.2026 gelten ${euro(1127.51)}, ab 01.01.2027 ${euro(1140)}. '
        'Ab 01.03.2027 gilt der schon erfasste Betrag von ${euro(1150)}.',
      );
    });

    testWidgets('neu: ein Datum im Monat eines Stands ersetzt ihn, die Hilfe folgt dem Datum',
        (tester) async {
      final gespeichert = <Standeingabe>[];
      final lauf = await _oeffne(
        tester,
        betragDialog(vorgabeBetrag: 1140, gespeichert: gespeichert),
      );
      expect(_feldtext(tester, 'Neuer Betrag'), '1.140,00');
      expect(tester.widget<TextField>(find.byType(TextField).first).autofocus, isFalse);
      await _eingeben(tester, 'Gültig ab', '15.11.2026');
      expect(find.text('bisher ${euro(1086.86)} · monatlich'), findsOneWidget);
      expect(
        vorschau(tester),
        'Bis 31.10.2026 gelten ${euro(1086.86)}, ab 01.11.2026 ${euro(1140)}. '
        'Ersetzt die Betragsänderung ab 11/2026 (${euro(1127.51)}). '
        'Ab 01.03.2027 gilt der schon erfasste Betrag von ${euro(1150)}.',
      );
      await speichern(tester, 'Betrag ändern');
      expect(gespeichert, [
        (gueltigAb: tag(2026, 11, 1), betrag: 1140.0, bisherAb: null, kennzeichen: false),
      ]);
      expect((lauf.geschlossen, lauf.ergebnis), (true, true));
    });

    testWidgets('neu: Vorbelegung des Datums', (tester) async {
      await _oeffne(tester, betragDialog(vorgabeAb: tag(2027, 5, 1)));
      expect(_feldtext(tester, 'Gültig ab'), '01.05.2027');
    });

    testWidgets('neu: Fehler bei Betrag und Datum', (tester) async {
      final gespeichert = <Standeingabe>[];
      final lauf = await _oeffne(tester, betragDialog(gespeichert: gespeichert));
      await speichern(tester, 'Betrag ändern');
      expect(find.text('Betrag angeben, z. B. 120,00'), findsOneWidget);
      await _eingeben(tester, 'Neuer Betrag', 'viel');
      await speichern(tester, 'Betrag ändern');
      expect(find.text('Betrag angeben, z. B. 120,00'), findsOneWidget);
      await _eingeben(tester, 'Neuer Betrag', '-5');
      // Den negativen Wert lehnt das Feld ab; die Vorschau nennt ihn nicht.
      expect(vorschau(tester), startsWith('Neuer Betrag und Datum'));
      await speichern(tester, 'Betrag ändern');
      expect(find.text('Betrag darf nicht negativ sein'), findsOneWidget);
      await _eingeben(tester, 'Neuer Betrag', '1127,51');
      await speichern(tester, 'Betrag ändern');
      expect(find.text('Das ist der bisherige Betrag'), findsOneWidget);

      await _eingeben(tester, 'Neuer Betrag', '1200');
      await _eingeben(tester, 'Gültig ab', '');
      await speichern(tester, 'Betrag ändern');
      expect(find.text('Bitte ein Datum angeben'), findsOneWidget);
      expect(find.text('bisher ${euro(1127.51)} · monatlich'), findsOneWidget);
      await _eingeben(tester, 'Gültig ab', '32.13.');
      await speichern(tester, 'Betrag ändern');
      expect(find.text('Datum als TT.MM.JJJJ'), findsOneWidget);
      expect(vorschau(tester), startsWith('Neuer Betrag und Datum'));
      await _eingeben(tester, 'Gültig ab', '20.06.2025');
      await speichern(tester, 'Betrag ändern');
      expect(find.text('Beginnt erst am 01.06.2025 – Betrag dort ändern'), findsOneWidget);
      expect(vorschau(tester), startsWith('Neuer Betrag und Datum'));
      expect(gespeichert, isEmpty);
      expect(lauf.geschlossen, isFalse);
    });

    testWidgets('neu: nach dem Ende lässt sich nichts ändern', (tester) async {
      await _oeffne(
        tester,
        betragDialog(zerlegung: _warmmiete(ende: tag(2026, 6, 30)), vorgabeBetrag: 1200),
      );
      await _eingeben(tester, 'Gültig ab', '01.07.2026');
      await speichern(tester, 'Betrag ändern');
      expect(find.text('Endet schon am 30.06.2026'), findsOneWidget);
    });

    testWidgets('auf den Cent: 83,33 ist der bisherige Betrag 83,3333, 83,34 nicht',
        (tester) async {
      final gespeichert = <Standeingabe>[];
      await _oeffne(
        tester,
        betragDialog(
          zerlegung: Verlauf(ausgangswert: 83.3333).zerlege(),
          gespeichert: gespeichert,
        ),
      );
      await _eingeben(tester, 'Neuer Betrag', '83,33');
      await speichern(tester, 'Betrag ändern');
      expect(find.text('Das ist der bisherige Betrag'), findsOneWidget);
      expect(gespeichert, isEmpty);
      await _eingeben(tester, 'Neuer Betrag', '83,34');
      await speichern(tester, 'Betrag ändern');
      expect(find.text('Das ist der bisherige Betrag'), findsNothing);
      expect(gespeichert.single.betrag, closeTo(83.34, 1e-9));
    });

    testWidgets('neu: abgeschlossene Jahre ab dem Datum als Band', (tester) async {
      await _oeffne(tester, betragDialog(archivjahre: [2022, 2023, 2024, 2025]));
      expect(find.byType(Hinweisband), findsNothing);
      await _eingeben(tester, 'Gültig ab', '15.12.2025');
      final band = tester.widget<Hinweisband>(find.byType(Hinweisband));
      expect((band.typ, band.text), (StatusTyp.info, _jahr2025));
      final vorher = tester.getRect(find.textContaining('Neuer Betrag und Datum'));
      expect(tester.getRect(find.byType(Hinweisband)).top - vorher.bottom, 12);
      await _eingeben(tester, 'Gültig ab', 'irgendwann');
      expect(find.byType(Hinweisband), findsNothing);
      await _eingeben(tester, 'Gültig ab', '01.01.2027');
      expect(find.byType(Hinweisband), findsNothing);
    });

    testWidgets('ändern: Aufbau, bisheriger Betrag ohne diesen Stand, Band, Speichern',
        (tester) async {
      final gespeichert = <Standeingabe>[];
      final lauf = await _oeffne(
        tester,
        betragDialog(
          bisher: _juli2025,
          archivjahre: [2022, 2023, 2024, 2025],
          gespeichert: gespeichert,
        ),
      );
      final r = rahmen(tester);
      expect(r.titel, 'Betrag ab 07/2025');
      expect(r.speichernText, 'Speichern');
      expect(r.onLoeschen, isNotNull);
      expect(r.nebenaktionText, isNull);
      expect(find.text('Löschen'), findsOneWidget);
      expect(find.text('Abbrechen'), findsOneWidget);
      expect(_feldtext(tester, 'Neuer Betrag'), '1.086,86');
      expect(_feldtext(tester, 'Gültig ab'), '01.07.2025');
      expect(tester.widget<TextField>(find.byType(TextField).first).autofocus, isFalse);
      expect(find.text('bisher ${euro(1050)} · monatlich'), findsOneWidget);
      expect(tester.widget<Hinweisband>(find.byType(Hinweisband)).text, _jahr2025);

      await _eingeben(tester, 'Neuer Betrag', '1090');
      expect(
        vorschau(tester),
        'Bis 30.06.2025 gelten ${euro(1050)}, ab 01.07.2025 ${euro(1090)}. '
        'Ab 01.11.2026 gilt der schon erfasste Betrag von ${euro(1127.51)}.',
      );
      // Das frühere der beiden Daten zählt.
      await _eingeben(tester, 'Gültig ab', '01.02.2026');
      expect(tester.widget<Hinweisband>(find.byType(Hinweisband)).text, _jahr2025);
      await _eingeben(tester, 'Gültig ab', '?');
      expect(tester.widget<Hinweisband>(find.byType(Hinweisband)).text, _jahr2025);
      await _eingeben(tester, 'Gültig ab', '01.02.2026');
      await speichern(tester, 'Speichern');
      expect(gespeichert, [
        (gueltigAb: tag(2026, 2, 1), betrag: 1090.0, bisherAb: tag(2025, 7, 1), kennzeichen: false),
      ]);
      expect((lauf.geschlossen, lauf.ergebnis), (true, true));
    });

    testWidgets('ändern: ein späterer Stand, früher verschoben, nennt das frühere Jahr',
        (tester) async {
      await _oeffne(tester, betragDialog(bisher: _nov2026, archivjahre: [2024, 2025]));
      expect(find.byType(Hinweisband), findsNothing);
      expect(find.text('bisher ${euro(1086.86)} · monatlich'), findsOneWidget);
      await _eingeben(tester, 'Gültig ab', '01.08.2025');
      expect(tester.widget<Hinweisband>(find.byType(Hinweisband)).text, _jahr2025);
      expect(find.text('bisher ${euro(1086.86)} · monatlich'), findsOneWidget);
      await _eingeben(tester, 'Gültig ab', '01.06.2025');
      expect(find.text('bisher ${euro(1050)} · monatlich'), findsOneWidget);
    });

    testWidgets('ändern: ohne Löschen-Rückruf kein Löschen', (tester) async {
      await _oeffne(tester, betragDialog(bisher: _juli2025, loeschbar: false));
      expect(rahmen(tester).onLoeschen, isNull);
      expect(find.text('Löschen'), findsNothing);
    });

    testWidgets('löschen eines wirksamen Stands: Rückfrage mit Band, Abbrechen lässt offen',
        (tester) async {
      final geloescht = <String>[];
      final lauf = await _oeffne(
        tester,
        betragDialog(bisher: _juli2025, archivjahre: [2024, 2025], geloescht: geloescht),
      );
      await _tippe(tester, find.text('Löschen'));
      expect(find.text('Betragsänderung löschen?'), findsOneWidget);
      expect(
        find.text('Die Betragsänderung ab 07/2025 wird gelöscht. Ab dann gilt wieder '
            '${euro(1050)}.'),
        findsOneWidget,
      );
      final baender = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(Hinweisband),
      );
      expect(tester.widget<Hinweisband>(baender).typ, StatusTyp.info);
      expect(tester.widget<Hinweisband>(baender).text, _jahr2025);

      await _tippe(tester, find.text('Abbrechen').last);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(VerlaufsstandDialog), findsOneWidget);
      expect(geloescht, isEmpty);
      expect(lauf.geschlossen, isFalse);

      await _tippe(tester, find.text('Löschen'));
      await _tippe(tester, find.text('Löschen').last);
      expect(geloescht, ['gelöscht']);
      expect((lauf.geschlossen, lauf.ergebnis), (true, true));
    });

    testWidgets('löschen eines ruhenden Stands: zählt derzeit nicht, ohne Band', (tester) async {
      final ruhend = Stand(gueltigAb: tag(2025, 1, 1), wert: 1000.0);
      final geloescht = <String>[];
      final lauf = await _oeffne(
        tester,
        betragDialog(
          zerlegung: Verlauf(ausgangswert: 1050.0, staende: [ruhend, _nov2026])
              .zerlege(beginn: tag(2025, 6, 1)),
          bisher: ruhend,
          geloescht: geloescht,
        ),
      );
      await _tippe(tester, find.text('Löschen'));
      expect(
        find.text('Die Betragsänderung ab 01/2025 wird gelöscht. Sie zählt derzeit nicht.'),
        findsOneWidget,
      );
      expect(find.byType(Hinweisband), findsNothing);
      await _tippe(tester, find.text('Löschen').last);
      expect(geloescht, ['gelöscht']);
      expect(lauf.ergebnis, isTrue);
    });

    testWidgets('ein ruhender Stand lässt sich nur in die Laufzeit verschieben', (tester) async {
      final ruhend = Stand(gueltigAb: tag(2025, 1, 1), wert: 1000.0);
      final gespeichert = <Standeingabe>[];
      await _oeffne(
        tester,
        betragDialog(
          zerlegung: Verlauf(ausgangswert: 1050.0, staende: [ruhend])
              .zerlege(beginn: tag(2025, 6, 1)),
          bisher: ruhend,
          gespeichert: gespeichert,
        ),
      );
      await speichern(tester, 'Speichern');
      expect(find.text('Beginnt erst am 01.06.2025 – Betrag dort ändern'), findsOneWidget);
      await _eingeben(tester, 'Gültig ab', '01.09.2025');
      await speichern(tester, 'Speichern');
      expect(gespeichert.single.gueltigAb, tag(2025, 9, 1));
      expect(gespeichert.single.bisherAb, tag(2025, 1, 1));
    });

    testWidgets('Abbrechen schließt mit null und speichert nichts', (tester) async {
      final gespeichert = <Standeingabe>[];
      final lauf = await _oeffne(
        tester,
        betragDialog(vorgabeBetrag: 1200, gespeichert: gespeichert),
      );
      await _tippe(tester, find.text('Abbrechen'));
      expect((lauf.geschlossen, lauf.ergebnis), (true, null));
      expect(gespeichert, isEmpty);
    });

    group('Budget', () {
      const budgetHinweis = '„Geschenke“ bekommt ab dem Monat des Datums ein neues Monatsbudget. '
          'Die Monate davor zählen weiter mit dem bisherigen Budget. 0 bedeutet: ab diesem Monat '
          'kein Budget.';
      const neuesBudget = 'Budget und Ansicht „Ganzes Jahr“ zeigen das neue Budget trotzdem '
          'sofort.';
      const geloeschteAenderung = 'Budget und Ansicht „Ganzes Jahr“ zeigen die Änderung '
          'trotzdem sofort.';
      const jahr2026 = 'Das Jahr 2026 ist schon abgeschlossen; seine archivierten Werte rechnet '
          'die App nicht neu.';

      VerlaufsstandDialog budgetDialog(
        Zerlegung<double> zerlegung, {
        Stand<double>? bisher,
        Iterable<int> archivjahre = const [],
        bool mitZusatz = true,
        List<Standeingabe>? gespeichert,
        List<String>? geloescht,
      }) =>
          VerlaufsstandDialog(
            zerlegung: zerlegung,
            bisher: bisher,
            wort: 'Budget',
            saechlich: true,
            nullText: 'kein Budget',
            hinweis: budgetHinweis,
            beispiel: '150,00',
            archivjahre: archivjahre,
            archivZusatz: mitZusatz ? neuesBudget : null,
            archivZusatzLoeschen: mitZusatz ? geloeschteAenderung : null,
            onSpeichern: (e) async => gespeichert?.add(e),
            onLoeschen: bisher == null ? null : () async => geloescht?.add('gelöscht'),
          );

      /// Die Vorschau unter den Feldern, auch die leere „Neues Budget …“.
      String budgetvorschau(WidgetTester tester) => [
            for (final t in tester.widgetList<Text>(find.descendant(
              of: find.byType(Dialograhmen),
              matching: find.byType(Text),
            )))
              t.data ?? '',
          ].firstWhere((t) => t.startsWith('Bis ') || t.startsWith('Neues Budget und'));

      final energie = Verlauf(ausgangswert: 180.0, staende: [
        Stand(gueltigAb: tag(2027, 1, 1), wert: 190.0),
        Stand(gueltigAb: tag(2027, 4, 1), wert: 210.0),
        Stand(gueltigAb: tag(2027, 6, 1), wert: 0.0),
      ]).zerlege();

      testWidgets('neu: sächliche Texte, Feldfehler und Vorschau', (tester) async {
        final gespeichert = <Standeingabe>[];
        await _oeffne(
          tester,
          budgetDialog(Verlauf(ausgangswert: 650.0).zerlege(), gespeichert: gespeichert),
        );
        final r = rahmen(tester);
        expect(r.titel, 'Budget ändern');
        expect(r.speichernText, 'Budget ändern');
        expect(r.onLoeschen, isNull);
        expect(find.text(budgetHinweis), findsOneWidget);
        expect(_feldtext(tester, 'Neues Budget'), '');
        expect(find.text('bisher ${euro(650)}'), findsOneWidget);
        expect(
          budgetvorschau(tester),
          'Neues Budget und Datum ergeben, bis wann das bisherige Budget zählt.',
        );

        await speichern(tester, 'Budget ändern');
        expect(find.text('Budget angeben, z. B. 150,00'), findsOneWidget);
        await _eingeben(tester, 'Neues Budget', '-5');
        await speichern(tester, 'Budget ändern');
        expect(find.text('Budget darf nicht negativ sein'), findsOneWidget);
        // Einen negativen Wert lehnt das Feld ab; die Vorschau nennt ihn nicht.
        expect(
          budgetvorschau(tester),
          'Neues Budget und Datum ergeben, bis wann das bisherige Budget zählt.',
        );

        await _eingeben(tester, 'Gültig ab', '01.04.2027');
        await _eingeben(tester, 'Neues Budget', '700');
        expect(
          budgetvorschau(tester),
          'Bis 31.03.2027 gelten ${euro(650)}, ab 01.04.2027 ${euro(700)}.',
        );
        // Gleicher Wert: Feldfehler, die Vorschau bleibt stehen.
        await _eingeben(tester, 'Neues Budget', '650');
        await speichern(tester, 'Budget ändern');
        expect(find.text('Das ist das bisherige Budget'), findsOneWidget);
        expect(
          budgetvorschau(tester),
          'Bis 31.03.2027 gelten ${euro(650)}, ab 01.04.2027 ${euro(650)}.',
        );
        expect(gespeichert, isEmpty);

        await _eingeben(tester, 'Gültig ab', '01.01.2027');
        await _eingeben(tester, 'Neues Budget', '0');
        expect(
          budgetvorschau(tester),
          'Bis 31.12.2026 gelten ${euro(650)}, ab 01.01.2027 gibt es kein Budget.',
        );
        await speichern(tester, 'Budget ändern');
        expect(gespeichert, [
          (gueltigAb: tag(2027, 1, 1), betrag: 0.0, bisherAb: null, kennzeichen: false),
        ]);
      });

      testWidgets('neu: ohne bisheriges Budget heißt es „kein Budget“', (tester) async {
        await _oeffne(tester, budgetDialog(Verlauf(ausgangswert: 0.0).zerlege()));
        expect(find.text('bisher kein Budget'), findsOneWidget);
        await _eingeben(tester, 'Gültig ab', '01.11.2026');
        await _eingeben(tester, 'Neues Budget', '120');
        expect(
          budgetvorschau(tester),
          'Bis 31.10.2026 gibt es kein Budget, ab 01.11.2026 gelten ${euro(120)}.',
        );
        await _eingeben(tester, 'Neues Budget', '0');
        expect(
          budgetvorschau(tester),
          'Bis 31.10.2026 gibt es kein Budget, ab 01.11.2026 gibt es kein Budget.',
        );
        await speichern(tester, 'Budget ändern');
        expect(find.text('Das ist das bisherige Budget'), findsOneWidget);
      });

      testWidgets('neu: Ersetzen und schon erfasste Budgetänderungen', (tester) async {
        await _oeffne(tester, budgetDialog(energie));
        await _eingeben(tester, 'Neues Budget', '220');
        await _eingeben(tester, 'Gültig ab', '15.04.2027');
        expect(
          budgetvorschau(tester),
          'Bis 31.03.2027 gelten ${euro(190)}, ab 01.04.2027 ${euro(220)}. '
          'Ersetzt die Budgetänderung ab 04/2027 (${euro(210)}). '
          'Ab 01.06.2027 gibt es laut einer schon erfassten Budgetänderung kein Budget.',
        );
        await _eingeben(tester, 'Gültig ab', '01.06.2027');
        expect(
          budgetvorschau(tester),
          'Bis 31.05.2027 gelten ${euro(210)}, ab 01.06.2027 ${euro(220)}. '
          'Ersetzt die Budgetänderung ab 06/2027 (kein Budget).',
        );
        await _eingeben(tester, 'Gültig ab', '01.01.2027');
        expect(
          budgetvorschau(tester),
          'Bis 31.12.2026 gelten ${euro(180)}, ab 01.01.2027 ${euro(220)}. '
          'Ersetzt die Budgetänderung ab 01/2027 (${euro(190)}). '
          'Ab 01.04.2027 gilt das schon erfasste Budget von ${euro(210)}.',
        );
      });

      testWidgets('ändern: Knöpfe und Löschrückfrage mit dem Wert davor', (tester) async {
        final januar = Stand(gueltigAb: tag(2027, 1, 1), wert: 190.0);
        final geloescht = <String>[];
        final lauf = await _oeffne(
          tester,
          budgetDialog(energie, bisher: januar, geloescht: geloescht),
        );
        final r = rahmen(tester);
        expect(r.titel, 'Budget ab 01/2027');
        expect(r.speichernText, 'Speichern');
        expect(find.text('Löschen'), findsOneWidget);
        expect(find.text('Abbrechen'), findsOneWidget);
        expect(_feldtext(tester, 'Neues Budget'), '190,00');

        await _tippe(tester, find.text('Löschen'));
        expect(find.text('Budgetänderung löschen?'), findsOneWidget);
        expect(
          find.text('Die Budgetänderung ab 01/2027 wird gelöscht. Ab dann gilt wieder '
              '${euro(180)}.'),
          findsOneWidget,
        );
        expect(find.byType(Hinweisband), findsNothing);
        await _tippe(tester, find.text('Löschen').last);
        expect(geloescht, ['gelöscht']);
        expect((lauf.geschlossen, lauf.ergebnis), (true, true));
      });

      testWidgets('ändern: gilt davor kein Budget, gibt es wieder keines', (tester) async {
        final november = Stand(gueltigAb: tag(2026, 11, 1), wert: 120.0);
        await _oeffne(
          tester,
          budgetDialog(
            Verlauf(ausgangswert: 0.0, staende: [november]).zerlege(),
            bisher: november,
          ),
        );
        expect(find.text('bisher kein Budget'), findsOneWidget);
        await _tippe(tester, find.text('Löschen'));
        expect(
          find.text('Die Budgetänderung ab 11/2026 wird gelöscht. Ab dann gibt es wieder kein '
              'Budget.'),
          findsOneWidget,
        );
      });

      testWidgets('abgeschlossene Jahre: der Zusatz steht hinter dem Archivsatz', (tester) async {
        final november = Stand(gueltigAb: tag(2026, 11, 1), wert: 150.0);
        final zerlegung = Verlauf(ausgangswert: 120.0, staende: [november]).zerlege();
        await _oeffne(tester, budgetDialog(zerlegung, archivjahre: [2025, 2026]));
        await _eingeben(tester, 'Gültig ab', '01.11.2026');
        expect(
          tester.widget<Hinweisband>(find.byType(Hinweisband)).text,
          '$jahr2026 $neuesBudget',
        );
        await _eingeben(tester, 'Gültig ab', '01.06.2025');
        expect(
          tester.widget<Hinweisband>(find.byType(Hinweisband)).text,
          'Die Jahre 2025 und 2026 sind schon abgeschlossen; ihre archivierten Werte rechnet '
          'die App nicht neu. $neuesBudget',
        );
      });

      testWidgets('abgeschlossene Jahre: die Löschrückfrage bekommt ihren Zusatz',
          (tester) async {
        final november = Stand(gueltigAb: tag(2026, 11, 1), wert: 150.0);
        final zerlegung = Verlauf(ausgangswert: 120.0, staende: [november]).zerlege();
        await _oeffne(
          tester,
          budgetDialog(zerlegung, bisher: november, archivjahre: [2026]),
        );
        expect(
          tester.widget<Hinweisband>(find.byType(Hinweisband)).text,
          '$jahr2026 $neuesBudget',
        );
        await _tippe(tester, find.text('Löschen'));
        expect(
          find.text('Die Budgetänderung ab 11/2026 wird gelöscht. Ab dann gilt wieder '
              '${euro(120)}.'),
          findsOneWidget,
        );
        final band = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(Hinweisband),
        );
        expect(tester.widget<Hinweisband>(band).text, '$jahr2026 $geloeschteAenderung');
      });

      testWidgets('ohne Zusätze bleibt der Archivsatz allein', (tester) async {
        final november = Stand(gueltigAb: tag(2026, 11, 1), wert: 150.0);
        final zerlegung = Verlauf(ausgangswert: 120.0, staende: [november]).zerlege();
        await _oeffne(
          tester,
          budgetDialog(zerlegung, bisher: november, archivjahre: [2026], mitZusatz: false),
        );
        expect(tester.widget<Hinweisband>(find.byType(Hinweisband)).text, jahr2026);
        await _tippe(tester, find.text('Löschen'));
        final band = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(Hinweisband),
        );
        expect(tester.widget<Hinweisband>(band).text, jahr2026);
      });
    });

    for (final loeschen in [false, true]) {
      testWidgets(
          'ein beim ${loeschen ? 'Löschen' : 'Speichern'} geöffneter Kalender hält den Dialog '
          'nicht offen', (tester) async {
        final frei = Completer<void>();
        var aufrufe = 0;
        final lauf = await _oeffne(
          tester,
          VerlaufsstandDialog(
            zerlegung: _warmmiete(),
            bisher: loeschen ? _nov2026 : null,
            wort: 'Betrag',
            hinweis: _hinweis,
            onSpeichern: (_) {
              aufrufe++;
              return frei.future;
            },
            onLoeschen: () {
              aufrufe++;
              return frei.future;
            },
          ),
        );
        if (loeschen) {
          await _tippe(tester, find.text('Löschen'));
          await _tippe(tester, find.text('Löschen').last);
        } else {
          await _eingeben(tester, 'Neuer Betrag', '1140');
          await _tippe(tester, find.widgetWithText(FilledButton, 'Betrag ändern'));
        }
        await _tippe(tester, find.byTooltip('Kalender öffnen'));
        expect(find.byType(DatePickerDialog), findsOneWidget);

        frei.complete();
        await tester.pumpAndSettle();
        // Offen legte ein zweites Speichern eine Änderung in einem anderen
        // Monat dazu.
        expect(tester.takeException(), isNull);
        expect(find.byType(DatePickerDialog), findsNothing);
        expect(find.byType(VerlaufsstandDialog), findsNothing);
        expect(find.text('öffnen'), findsOneWidget);
        expect((lauf.geschlossen, lauf.ergebnis, aufrufe), (true, true, 1));
      });
    }

    group('Fehler beim Speichern und Löschen', () {
      /// Der rote Satz über den Knöpfen, falls es einen gibt – nicht der
      /// Fehlertext eines Felds.
      Finder roteZeile() => find.byWidgetPredicate(
            (w) =>
                w is Text &&
                w.style?.color == AppFarben.statusKritisch &&
                (w.data ?? '').startsWith('Die '),
          );

      VerlaufsstandDialog dialog(
        String wort, {
        bool saechlich = false,
        Stand<double>? bisher,
        required bool Function() wirft,
        List<Standeingabe>? gespeichert,
        Future<void>? warten,
      }) =>
          VerlaufsstandDialog(
            zerlegung: _warmmiete(),
            bisher: bisher,
            wort: wort,
            saechlich: saechlich,
            hinweis: _hinweis,
            onSpeichern: (e) async {
              if (wirft()) throw Exception('database is locked');
              await warten;
              gespeichert?.add(e);
            },
            onLoeschen: () async {
              if (wirft()) throw Exception('database is locked');
            },
          );

      for (final (wort, saechlich, aenderung, knopf) in [
        ('Betrag', false, 'Betragsänderung', 'Betrag ändern'),
        ('Beitrag', false, 'Beitragsänderung', 'Beitrag ändern'),
        ('Budget', true, 'Budgetänderung', 'Budget ändern'),
      ]) {
        testWidgets('$aenderung: der Speicherfehler steht rot, ein neuer Versuch leert ihn',
            (tester) async {
          var wirft = true;
          final gespeichert = <Standeingabe>[];
          final fertig = Completer<void>();
          final lauf = await _oeffne(
            tester,
            dialog(
              wort,
              saechlich: saechlich,
              wirft: () => wirft,
              gespeichert: gespeichert,
              warten: fertig.future,
            ),
          );
          final feld = saechlich ? 'Neues $wort' : 'Neuer $wort';
          await _eingeben(tester, feld, '1140');
          await speichern(tester, knopf);
          expect(lauf.geschlossen, isFalse);
          final satz = tester.widget<Text>(roteZeile()).data!;
          expect(satz, startsWith('Die $aenderung konnte nicht gespeichert werden. ('));
          expect(satz, endsWith('(Exception: database is locked)'));
          // Die Knöpfe sind wieder frei.
          expect(rahmen(tester).onSpeichern, isNotNull);
          expect(
            tester.widget<FilledButton>(find.widgetWithText(FilledButton, knopf)).onPressed,
            isNotNull,
          );
          // Die Zeile steht als letztes Kind 20 über den Knöpfen.
          expect(
            tester.getRect(find.widgetWithText(FilledButton, knopf)).top -
                tester.getRect(roteZeile()).bottom,
            greaterThanOrEqualTo(20),
          );

          // Ein Versuch, der an der Feldprüfung scheitert, lässt den Satz stehen.
          await _eingeben(tester, feld, '');
          await speichern(tester, knopf);
          expect(roteZeile(), findsOneWidget);

          // Besteht ein neuer Versuch die Feldprüfung, ist der Satz schon
          // weg, während gespeichert wird.
          wirft = false;
          await _eingeben(tester, feld, '1140');
          await tester.tap(find.widgetWithText(FilledButton, knopf));
          await tester.pump();
          expect(roteZeile(), findsNothing);
          expect(lauf.geschlossen, isFalse);
          fertig.complete();
          await tester.pumpAndSettle();
          expect(gespeichert, hasLength(1));
          expect((lauf.geschlossen, lauf.ergebnis), (true, true));
        });

        testWidgets('$aenderung: der Löschfehler steht rot, der Dialog bleibt offen',
            (tester) async {
          var wirft = true;
          final lauf = await _oeffne(
            tester,
            dialog(wort, saechlich: saechlich, bisher: _nov2026, wirft: () => wirft),
          );
          await _tippe(tester, find.text('Löschen'));
          await _tippe(tester, find.text('Löschen').last);
          expect(lauf.geschlossen, isFalse);
          final satz = tester.widget<Text>(roteZeile()).data!;
          expect(satz, startsWith('Die $aenderung konnte nicht gelöscht werden. ('));
          expect(satz, endsWith('(Exception: database is locked)'));

          wirft = false;
          await _tippe(tester, find.text('Löschen'));
          await _tippe(tester, find.text('Löschen').last);
          expect(roteZeile(), findsNothing);
          expect((lauf.geschlossen, lauf.ergebnis), (true, true));
        });
      }
    });

    group('Beitrag', () {
      VerlaufsstandDialog beitragDialog({
        Stand<double>? bisher,
        bool kennzeichenVorgabe = false,
        List<Standeingabe>? gespeichert,
        List<String>? geloescht,
        Iterable<Stand<double>> staende = const [],
      }) =>
          VerlaufsstandDialog(
            zerlegung: Verlauf(ausgangswert: 92.0, staende: staende).zerlege(
              beginn: tag(2024, 3, 1),
            ),
            bisher: bisher,
            wort: 'Beitrag',
            hinweis: '„Strom“ bekommt ab dem Monat des Datums einen neuen Beitrag. Die Monate '
                'davor zählen weiter mit dem bisherigen Beitrag.',
            bisherZusatz: 'monatlich',
            kennzeichenText: _anbieter,
            kennzeichenHilfe: _anbieterHilfe,
            kennzeichenVorgabe: kennzeichenVorgabe,
            onSpeichern: (e) async => gespeichert?.add(e),
            onLoeschen: () async => geloescht?.add('gelöscht'),
          );

      testWidgets('neu: Texte, Checkbox und Kennzeichen in der Eingabe', (tester) async {
        final gespeichert = <Standeingabe>[];
        final lauf = await _oeffne(tester, beitragDialog(gespeichert: gespeichert));
        final r = rahmen(tester);
        expect(r.titel, 'Beitrag ändern');
        expect(r.speichernText, 'Beitrag ändern');
        expect(r.onLoeschen, isNull);
        expect(_feldtext(tester, 'Neuer Beitrag'), '');
        expect(find.text('bisher ${euro(92)} · monatlich'), findsOneWidget);
        expect(
          vorschau(tester),
          'Neuer Beitrag und Datum ergeben, bis wann der bisherige Beitrag zählt.',
        );
        final kasten = tester.widget<CheckboxListTile>(find.byType(CheckboxListTile));
        expect(kasten.value, isFalse);
        expect(find.text(_anbieter), findsOneWidget);
        expect(find.text(_anbieterHilfe), findsOneWidget);
        expect(
          tester.getRect(find.byType(CheckboxListTile)).top,
          greaterThanOrEqualTo(tester.getRect(find.text('gilt ab dem Monatsersten')).bottom),
        );

        await speichern(tester, 'Beitrag ändern');
        expect(find.text('Beitrag angeben, z. B. 120,00'), findsOneWidget);
        await _eingeben(tester, 'Neuer Beitrag', '-1');
        await speichern(tester, 'Beitrag ändern');
        expect(find.text('Beitrag darf nicht negativ sein'), findsOneWidget);
        await _eingeben(tester, 'Neuer Beitrag', '92');
        await speichern(tester, 'Beitrag ändern');
        expect(find.text('Das ist der bisherige Beitrag'), findsOneWidget);
        await _eingeben(tester, 'Gültig ab', '01.03.2024');
        await speichern(tester, 'Beitrag ändern');
        expect(find.text('Beginnt erst am 01.03.2024 – Beitrag dort ändern'), findsOneWidget);

        await _eingeben(tester, 'Gültig ab', '01.01.2027');
        await _eingeben(tester, 'Neuer Beitrag', '96');
        expect(vorschau(tester), 'Bis 31.12.2026 gelten ${euro(92)}, ab 01.01.2027 ${euro(96)}.');
        await _tippe(tester, find.text(_anbieter));
        expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value, isTrue);
        await speichern(tester, 'Beitrag ändern');
        expect(gespeichert, [
          (gueltigAb: tag(2027, 1, 1), betrag: 96.0, bisherAb: null, kennzeichen: true),
        ]);
        expect(lauf.ergebnis, isTrue);
      });

      testWidgets('neu: Ersetzen im selben Monat heißt Beitragsänderung', (tester) async {
        final januar = Stand(gueltigAb: tag(2027, 1, 1), wert: 96.0);
        await _oeffne(tester, beitragDialog(staende: [januar]));
        await _eingeben(tester, 'Neuer Beitrag', '97');
        expect(
          vorschau(tester),
          'Bis 31.12.2026 gelten ${euro(92)}, ab 01.01.2027 ${euro(97)}. '
          'Ersetzt die Beitragsänderung ab 01/2027 (${euro(96)}).',
        );
        await _eingeben(tester, 'Gültig ab', '01.12.2026');
        expect(
          vorschau(tester),
          'Bis 30.11.2026 gelten ${euro(92)}, ab 01.12.2026 ${euro(97)}. '
          'Ab 01.01.2027 gilt der schon erfasste Beitrag von ${euro(96)}.',
        );
      });

      testWidgets('ändern: Kennzeichen vorbelegt, Löschen mit Beitragsänderung',
          (tester) async {
        final januar = Stand(gueltigAb: tag(2027, 1, 1), wert: 96.0);
        final gespeichert = <Standeingabe>[];
        final geloescht = <String>[];
        final lauf = await _oeffne(
          tester,
          beitragDialog(
            staende: [januar],
            bisher: januar,
            kennzeichenVorgabe: true,
            gespeichert: gespeichert,
            geloescht: geloescht,
          ),
        );
        expect(rahmen(tester).titel, 'Beitrag ab 01/2027');
        expect(rahmen(tester).speichernText, 'Speichern');
        expect(_feldtext(tester, 'Neuer Beitrag'), '96,00');
        expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value, isTrue);
        expect(
          vorschau(tester),
          'Bis 31.12.2026 gelten ${euro(92)}, ab 01.01.2027 ${euro(96)}.',
        );

        await _tippe(tester, find.text('Löschen'));
        expect(find.text('Beitragsänderung löschen?'), findsOneWidget);
        expect(
          find.text('Die Beitragsänderung ab 01/2027 wird gelöscht. Ab dann gilt wieder '
              '${euro(92)}.'),
          findsOneWidget,
        );
        expect(find.byType(Hinweisband), findsNothing);
        await _tippe(tester, find.text('Abbrechen').last);
        expect(lauf.geschlossen, isFalse);

        await _tippe(tester, find.text(_anbieter));
        await speichern(tester, 'Speichern');
        expect(gespeichert, [
          (gueltigAb: tag(2027, 1, 1), betrag: 96.0, bisherAb: tag(2027, 1, 1), kennzeichen: false),
        ]);
        expect(geloescht, isEmpty);
        expect(lauf.ergebnis, isTrue);
      });
    });
  });

  group('Zeitraumwahl', () {
    IconButton pfeil(WidgetTester tester, String tooltip) => tester.widget<IconButton>(
          find.ancestor(of: find.byTooltip(tooltip), matching: find.byType(IconButton)),
        );
    Color? farbe(WidgetTester tester, String tooltip) =>
        (pfeil(tester, tooltip).icon as Icon).color;

    testWidgets('ohne Rückruf ist der Pfeil ausgegraut, der Tooltip bleibt', (tester) async {
      var weiter = 0;
      await _zeige(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: Zeitraumwahl(text: '2027', onZurueck: null, onWeiter: () => weiter++),
        ),
      );
      expect(find.text('2027'), findsOneWidget);
      expect(find.byTooltip('Zurück'), findsOneWidget);
      expect(pfeil(tester, 'Zurück').onPressed, isNull);
      expect(farbe(tester, 'Zurück'), AppFarben.textTertiaer);
      expect(pfeil(tester, 'Weiter').onPressed, isNotNull);
      expect(farbe(tester, 'Weiter'), AppFarben.textSekundaer);
      await _tippe(tester, find.byTooltip('Weiter'));
      expect(weiter, 1);
    });

    testWidgets('mit beiden Rückrufen sind beide Pfeile aktiv', (tester) async {
      await _zeige(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: Zeitraumwahl(text: 'März 2027', onZurueck: () {}, onWeiter: () {}),
        ),
      );
      for (final tooltip in ['Zurück', 'Weiter']) {
        expect(pfeil(tester, tooltip).onPressed, isNotNull);
        expect(farbe(tester, tooltip), AppFarben.textSekundaer);
      }
    });
  });
}
