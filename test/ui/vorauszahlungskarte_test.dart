// Die Karte „Vorauszahlungen ans Finanzamt“ für sich auf einer Seite: Texte je
// Stand, Breiten, Auf- und Zuklappen, Menü und Handlungen.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart' show uhrProvider;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/posten_repository.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/domain/steuer/vorauszahlungen.dart';
import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/posten/posten_anbieter.dart';
import 'package:finanzplanung/ui/steuer/erklaerungen_anbieter.dart' show steuererklaerungenProvider;
import 'package:finanzplanung/ui/steuer/vorauszahlungen_anbieter.dart';
import 'package:finanzplanung/ui/steuer/vorauszahlungskarte.dart';
import 'package:finanzplanung/ui/widgets/dialograhmen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'steuerumgebung.dart';
import 'test_app.dart' show beendeApp, tooltipMit, vorgeleseneTooltips;

/// Beträge tragen ein geschütztes Leerzeichen; hier steht ein gewöhnliches.
String glatt(String? text) => (text ?? '').replaceAll('\u00A0', ' ');

const _betraege = 'Einkommensteuer 250,00 € · Soli 5,00 € · Kirchensteuer 20,00 €';
const _ohneAusgabeLang = 'Keine Ausgabe zugeordnet – im Jahresplan steht die Zahlung nur, wenn '
    'du sie dort eingetragen hast.';
const _ohneAusgabe = 'Keine Ausgabe zugeordnet';
const _unpassend = 'Passt nicht zu den Angaben unter Haushalt – zählt nicht mit';
const _aufteilung = 'Gemeinsame Raten teilt die App auf beide Erklärungen auf. Vereinfachte '
    'Aufteilung. War dem Finanzamt bei der Zahlung schon bekannt, dass ihr dauernd getrennt lebt, '
    'zählt die Zahlung allein für die Person, die gezahlt hat.';
const _alleEintragen = 'Vorauszahlungen eintragen …';
const _einzelne = 'Einzelne hinzufügen …';

/// Die Karte in der Breite, die sie bei 1440 (oder [_schmal] bei 1100) hat.
const _breit = 1112.0;
const _schmal = 788.0;

class _Rahmen {
  _Rahmen(this.tester);

  final WidgetTester tester;
  final u = Steuerumgebung();
  final _jahr = ValueNotifier(2027);
  late DateTime _heute;

  Future<void> starte({
    DateTime? stichtag,
    Steuerform form = Steuerform.allein,
    Future<void> Function(Steuerumgebung u)? daten,
    double breite = _breit,
    double schrift = 1,
    int jahr = 2027,
    (String, String) namen = ('Markus', 'Petra'),
    List<Override> dazu = const [],
    bool ruhig = true,
  }) async {
    _heute = stichtag ?? tag(2027, 2, 15);
    _jahr.value = jahr;
    tester.view.physicalSize = breite == _schmal ? const Size(1100, 700) : const Size(1440, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      await u.db.close();
    });
    await tester.runAsync(() async {
      await u.vorbereiten();
      await u.person(p1, PersonenCompanion(name: Value(namen.$1)));
      await u.person(p2, PersonenCompanion(name: Value(namen.$2)));
      await u.einstellungForm(form);
      await daten?.call(u);
    });
    await tester.pumpWidget(ProviderScope(
      retry: (_, _) => null,
      overrides: [
        datenbankProvider.overrideWithValue(u.db),
        stichtagProvider.overrideWith((ref) => _heute),
        uhrProvider.overrideWithValue(() => DateTime(_heute.year, _heute.month, _heute.day, 8)),
        ...dazu,
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: appThema(),
        locale: const Locale('de', 'DE'),
        supportedLocales: const [Locale('de', 'DE')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, kind) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(schrift)),
          child: kind!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: breite,
                child: ValueListenableBuilder(
                  valueListenable: _jahr,
                  builder: (_, jahr, _) => Vorauszahlungskarte(steuerjahr: jahr, namen: namen),
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    if (ruhig) await ruhe();
  }

  Future<void> ruhe() async {
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> zeigeJahr(int jahr) async {
    _jahr.value = jahr;
    await ruhe();
  }

  /// Lässt den Tag wechseln, während die Karte offen ist.
  Future<void> neuerTag(DateTime tag) async {
    _heute = tag;
    ProviderScope.containerOf(tester.element(find.byType(Vorauszahlungskarte)))
        .invalidate(stichtagProvider);
    await ruhe();
  }

  Future<void> schreibe(Future<void> Function() vorgang) async {
    await tester.runAsync(vorgang);
    await ruhe();
  }

  /// Lässt jedes Schreiben an den Raten scheitern.
  Future<void> sperre() => schreibe(() async {
        for (final art in ['INSERT', 'UPDATE', 'DELETE']) {
          await u.db.customStatement('CREATE TRIGGER sperre_$art BEFORE $art ON '
              "steuervorauszahlungen BEGIN SELECT RAISE(ABORT, 'Platte voll'); END");
        }
      });

  // ---- Bedienen ----

  Future<void> tippe(Finder ziel) async {
    await tester.ensureVisible(ziel);
    await ruhe();
    await tester.tap(ziel);
    await ruhe();
  }

  Future<void> text(String text, {int nummer = 0}) => tippe(find.text(text).at(nummer));

  Future<void> menue(int nummer) => tippe(find.byIcon(Icons.more_vert).at(nummer));

  Future<void> taste(LogicalKeyboardKey taste) async {
    await tester.sendKeyEvent(taste);
    await ruhe();
  }

  /// Tippt doppelt auf den Knopf, mit dem der offene Dialog schreibt.
  Future<void> bestaetige() async {
    final knopf = find
        .descendant(of: find.byType(Dialog), matching: find.bySubtype<ButtonStyleButton>())
        .last;
    await tester.ensureVisible(knopf);
    await ruhe();
    final stelle = tester.getCenter(knopf);
    await tester.tapAt(stelle);
    await tester.tapAt(stelle);
    await ruhe();
  }

  // ---- Nachsehen ----

  Finder inKarte(Finder ziel) =>
      find.descendant(of: find.byType(Vorauszahlungskarte), matching: ziel);

  /// Alle Texte der Karte in der Reihenfolge, in der sie gebaut sind.
  List<String> texte() => [
        for (final t in tester.widgetList<Text>(inKarte(find.byType(Text)))) glatt(t.data),
      ];

  /// Die Texte zwischen dem Kopf und dem Ende.
  List<String> zeilen() => texte().skip(4).toList();

  List<(StatusTyp, String)> chips() => [
        for (final c in tester.widgetList<StatusChip>(inKarte(find.byType(StatusChip))))
          (c.typ, c.text),
      ];

  int menues() => inKarte(find.byIcon(Icons.more_vert)).evaluate().length;

  /// Die offenen Dialoge.
  int dialoge() => find.byType(Dialograhmen).evaluate().length;

  List<String> eintraege() => [
        for (final t in tester.widgetList<Text>(
          find.descendant(of: find.byType(MenuItemButton), matching: find.byType(Text)),
        ))
          t.data!,
      ];

  /// Was mit „…“ endet, weil der Platz nicht reicht.
  List<String> gekuerzt() => [
        for (final e in inKarte(find.byType(RichText)).evaluate())
          if (e.renderObject case final RenderParagraph p when p.didExceedMaxLines)
            p.text.toPlainText(),
      ];

  Future<List<SteuervorauszahlungZeile>> gespeichert() async =>
      (await tester.runAsync(() => u.db.select(u.db.steuervorauszahlungen).get()))!;
}

Future<int> _ausgabe(Steuerumgebung u, {String name = 'Steuervorauszahlung'}) =>
    u.db.into(u.db.ausgaben).insert(AusgabenCompanion.insert(
          bezeichnung: name,
          kategorie: 'Steuern',
          art: 'Fix',
          betrag: 275,
          intervall: 'vierteljährlich',
          beginn: Value(tag(2027, 3, 15)),
        ));

/// Die vier üblichen Raten eines Jahres; die ersten [bezahlt] sind es am Termin.
Future<List<int>> _vier(
  Steuerumgebung u, {
  int bezahlt = 0,
  int jahr = 2027,
  Belegperson wer = p1,
  int? ausgabeId,
}) async =>
    [
      for (final (i, t) in regeltermine(jahr).indexed)
        await u.rate(t, wer: wer, ausgabeId: ausgabeId, bezahltAm: i < bezahlt ? t : null),
    ];

/// Zwölf Raten: an jedem Termin eine gemeinsame und je eine eigene.
Future<void> _zwoelf(Steuerumgebung u, {int bezahlt = 0}) async {
  var nummer = 0;
  for (final t in regeltermine(2027)) {
    for (final wer in [gemeinsam, p1, p2]) {
      await u.rate(t, wer: wer, bezahltAm: nummer++ < bezahlt ? t : null);
    }
  }
}

Vorauszahlung _rate({
  Steuerbetraege betraege = (einkommensteuer: 250, soli: 5, kirchensteuer: 20),
  DateTime? faelligAm,
}) =>
    Vorauszahlung(
      id: 1,
      steuerjahr: 2027,
      person: p1,
      faelligAm: faelligAm ?? tag(2027, 3, 10),
      betraege: betraege,
    );

void main() {
  group('Texte', () {
    test('nur Beträge über 0; umbrochen wird nur zwischen den Teilen', () {
      expect(glatt(ratenbetraege(_rate())), _betraege);
      expect(' '.allMatches(ratenbetraege(_rate())), hasLength(4));
      expect(
        glatt(ratenbetraege(_rate(betraege: (einkommensteuer: 100, soli: 0, kirchensteuer: 0)))),
        'Einkommensteuer 100,00 €',
      );
    });

    test('ein beschädigter Betrag lässt nichts abstürzen', () {
      expect(
        ratenbetraege(_rate(
          betraege: (einkommensteuer: double.infinity, soli: 0, kirchensteuer: 0),
        )),
        '',
      );
    });

    test('der Tag ist der nächste Werktag', () {
      expect(ratentag(_rate()), '10.03.2027');
      expect(ratentag(_rate(faelligAm: tag(2028, 6, 10))), '12.06.2028');
    });
  });

  group('Stände', () {
    testWidgets('ohne Raten: zwei Sätze, der Hauptknopf ist gefüllt', (tester) async {
      final r = _Rahmen(tester);
      await r.starte();
      expect(r.texte(), [
        'Vorauszahlungen ans Finanzamt 2027',
        _alleEintragen,
        _einzelne,
        'Keine Vorauszahlungen für 2027 eingetragen. Hat das Finanzamt welche festgesetzt, '
            'stehen Beträge und Termine im Bescheid.',
        'Bei einer Nachzahlung ab etwa 400 € kann das Finanzamt Vorauszahlungen festsetzen. Ob '
            'und wie viel, steht nur im Bescheid.',
      ]);
      expect(find.widgetWithText(FilledButton, _alleEintragen), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, _alleEintragen), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('vier offene: Was ohne Ausgabe gilt, steht nur an der ersten', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(daten: _vier);
      expect(r.texte().take(4), [
        'Vorauszahlungen ans Finanzamt 2027',
        '0 von 4 bezahlt · 0,00 € von 1.100,00 €',
        _alleEintragen,
        _einzelne,
      ]);
      expect(r.zeilen(), [
        for (final (i, t) in ['10.03.2027', '10.06.2027', '10.09.2027', '10.12.2027'].indexed)
          ...[t, _betraege, i == 0 ? _ohneAusgabeLang : _ohneAusgabe, '275,00 €', 'offen',
              'Bezahlt …'],
      ]);
      expect(find.widgetWithText(OutlinedButton, _alleEintragen), findsOneWidget);
      expect(find.widgetWithText(FilledButton, _alleEintragen), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('bezahlt, überfällig und offen; Ausgabe und Notiz', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(
        stichtag: tag(2027, 9, 15),
        form: Steuerform.zusammen,
        daten: (u) async {
          final a = await _ausgabe(u);
          final ids = await _vier(u, wer: gemeinsam, ausgabeId: a);
          for (final (id, am) in [(ids[0], tag(2027, 3, 9)), (ids[1], tag(2027, 6, 10))]) {
            await (u.db.update(u.db.steuervorauszahlungen)..where((z) => z.id.equals(id)))
                .write(SteuervorauszahlungenCompanion(bezahltAm: Value(am)));
          }
          await (u.db.update(u.db.steuervorauszahlungen)..where((z) => z.id.equals(ids[0])))
              .write(const SteuervorauszahlungenCompanion(
            notiz: Value('laut Bescheid vom 12.01.2027'),
          ));
        },
      );
      expect(r.texte()[1], '2 von 4 bezahlt · 550,00 € von 1.100,00 €');
      expect(r.zeilen().take(7), [
        '10.03.2027',
        'Gemeinsam',
        _betraege,
        'Ausgabe: Steuervorauszahlung',
        'laut Bescheid vom 12.01.2027',
        '275,00 €',
        'bezahlt am 09.03.2027',
      ]);
      expect(r.chips(), [
        (StatusTyp.positiv, 'bezahlt am 09.03.2027'),
        (StatusTyp.positiv, 'bezahlt am 10.06.2027'),
        (StatusTyp.warnung, 'überfällig – nicht abgehakt'),
        (StatusTyp.neutral, 'offen'),
      ]);
      // Nur was noch offen ist, lässt sich abhaken; das Menü haben alle.
      expect(find.text('Bezahlt …'), findsNWidgets(2));
      expect(r.menues(), 4);
      // Die Spalten stehen untereinander, auch wo der Knopf fehlt.
      final chips = find.byType(StatusChip);
      expect({for (var i = 0; i < 4; i++) tester.getTopLeft(chips.at(i)).dx}, hasLength(1));
      final knoepfe = find.byIcon(Icons.more_vert);
      expect({for (var i = 0; i < 4; i++) tester.getTopLeft(knoepfe.at(i)).dx}, hasLength(1));
      await beendeApp(tester);
    });

    testWidgets('alle bezahlt', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(daten: (u) => _vier(u, bezahlt: 4));
      expect(r.texte()[1], 'alle bezahlt · 1.100,00 €');
      expect(find.text('Bezahlt …'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('am Wochenende steht der Werktag da und darunter der Tag aus dem Bescheid',
        (tester) async {
      final r = _Rahmen(tester);
      await r.starte(
        stichtag: tag(2028, 2, 15),
        jahr: 2028,
        daten: (u) => _vier(u, jahr: 2028),
      );
      expect(r.texte().where((t) => RegExp(r'^(statt )?\d\d\.\d\d\.2028$').hasMatch(t)), [
        '10.03.2028',
        '12.06.2028',
        'statt 10.06.2028',
        '11.09.2028',
        'statt 10.09.2028',
        '11.12.2028',
        'statt 10.12.2028',
      ]);
      await beendeApp(tester);
    });

    testWidgets('eine Rate von Petra passt nicht, zählt aber im Kopf', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(daten: (u) async {
        await _vier(u, ausgabeId: await _ausgabe(u));
        await u.rate(tag(2027, 6, 10), wer: p2);
      });
      expect(r.texte()[1], '0 von 5 bezahlt · 0,00 € von 1.375,00 €');
      final texte = r.texte();
      expect(texte.where((t) => t == 'Markus'), hasLength(4));
      final petra = texte.indexOf('Petra');
      expect(texte.sublist(petra - 1, petra + 4), [
        '10.06.2027',
        'Petra',
        _betraege,
        _unpassend,
        _ohneAusgabeLang,
      ]);
      expect(find.text(_unpassend), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('gibt es die Ausgabe nicht mehr, führt ein Knopf zum Zuordnen', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(daten: (u) => u.rate(tag(2027, 9, 10), ausgabeId: 99));
      expect(find.text('Zugeordnete Ausgabe gibt es nicht mehr'), findsOneWidget);
      expect(find.textContaining(_ohneAusgabe), findsNothing);
      await r.text('Neu zuordnen …');
      expect(find.text('Ausgabe zuordnen'), findsOneWidget);
      await beendeApp(tester);
    });
  });

  group('Hinweise am Ende', () {
    Future<List<String>> ende(
      WidgetTester tester, {
      Steuerform form = Steuerform.einzeln,
      DateTime? stichtag,
      required Future<void> Function(Steuerumgebung u) daten,
    }) async {
      final r = _Rahmen(tester);
      await r.starte(form: form, stichtag: stichtag, daten: daten);
      final saetze = [
        for (final t in r.texte())
          if (t.startsWith('Laut Bescheid') || t == _aufteilung) t,
      ];
      expect(r.texte().sublist(r.texte().length - saetze.length), saetze);
      await beendeApp(tester);
      return saetze;
    }

    Future<void> gemeinsame(Steuerumgebung u) => u.rate(tag(2027, 3, 10), wer: gemeinsam);

    testWidgets('zwei Erklärungen von Verheirateten teilen gemeinsame Raten auf', (tester) async {
      expect(await ende(tester, daten: gemeinsame), [_aufteilung]);
    });

    testWidgets('nicht bei einer gemeinsamen Erklärung', (tester) async {
      expect(await ende(tester, form: Steuerform.zusammen, daten: gemeinsame), isEmpty);
    });

    testWidgets('nicht ohne gemeinsame Rate', (tester) async {
      expect(await ende(tester, daten: (u) => u.rate(tag(2027, 3, 10))), isEmpty);
    });

    testWidgets('offen und nach dem Steuerjahr wird nichts mehr aufgeteilt', (tester) async {
      expect(await ende(tester, stichtag: tag(2028, 1, 2), daten: gemeinsame), isEmpty);
    });

    testWidgets('bezahlt auch nach dem Steuerjahr noch', (tester) async {
      expect(
        await ende(
          tester,
          stichtag: tag(2028, 1, 2),
          daten: (u) => u.rate(tag(2027, 3, 10), wer: gemeinsam, bezahltAm: tag(2027, 3, 9)),
        ),
        [_aufteilung],
      );
    });

    testWidgets('Nachzahlung laut Bescheid und eine offene Rate', (tester) async {
      expect(
        await ende(
          tester,
          form: Steuerform.allein,
          stichtag: tag(2028, 6, 15),
          daten: (u) async {
            await _vier(u, bezahlt: 3);
            await u.bescheid(2027, gemeinsam, -200, vom: tag(2028, 5, 5));
          },
        ),
        [
          'Laut Bescheid ist für 2027 etwas nachzuzahlen, und 1 Rate (275,00 €) ist noch offen. '
              'Prüf im Bescheid, ob sie in der Nachzahlung schon enthalten ist.',
        ],
      );
    });

    testWidgets('zwei offene Raten; die Aufteilung steht zuletzt', (tester) async {
      expect(
        await ende(
          tester,
          stichtag: tag(2028, 6, 15),
          daten: (u) async {
            await _vier(u, bezahlt: 2, wer: gemeinsam);
            await u.bescheid(2027, p1, -200, vom: tag(2028, 5, 5));
          },
        ),
        [
          'Laut Bescheid ist für 2027 etwas nachzuzahlen, und 2 Raten (550,00 €) sind noch '
              'offen. Prüf im Bescheid, ob sie in der Nachzahlung schon enthalten sind.',
          _aufteilung,
        ],
      );
    });

    testWidgets('eine Erstattung und ein anderes Jahr sagen nichts dazu', (tester) async {
      expect(
        await ende(
          tester,
          form: Steuerform.allein,
          stichtag: tag(2028, 6, 15),
          daten: (u) async {
            await _vier(u);
            await u.bescheid(2027, gemeinsam, 200, vom: tag(2028, 5, 5));
            await u.bescheid(2026, gemeinsam, -200);
          },
        ),
        isEmpty,
      );
    });

    testWidgets('eine unpassende offene Rate zählt dabei nicht', (tester) async {
      expect(
        await ende(
          tester,
          form: Steuerform.allein,
          stichtag: tag(2028, 6, 15),
          daten: (u) async {
            await u.rate(tag(2027, 3, 10), bezahltAm: tag(2027, 3, 10));
            await u.rate(tag(2027, 6, 10), wer: p2);
            await u.bescheid(2027, gemeinsam, -200, vom: tag(2028, 5, 5));
          },
        ),
        isEmpty,
      );
    });

    testWidgets('die Nachzahlung von Petra betrifft keine Rate von Markus', (tester) async {
      expect(
        await ende(
          tester,
          form: Steuerform.unverheiratet,
          stichtag: tag(2028, 6, 15),
          daten: (u) async {
            await u.rate(tag(2027, 3, 10));
            await u.bescheid(2027, p2, -200, vom: tag(2028, 5, 5));
          },
        ),
        isEmpty,
      );
    });
  });

  testWidgets('Stichtag und Bescheid ändern die Hinweise der offenen Karte', (tester) async {
    final r = _Rahmen(tester);
    await r.starte(
      form: Steuerform.einzeln,
      stichtag: tag(2027, 12, 31),
      daten: (u) => u.rate(tag(2027, 12, 10), wer: gemeinsam),
    );
    expect(r.texte().last, _aufteilung);
    await r.neuerTag(tag(2028, 1, 1));
    expect(find.text(_aufteilung), findsNothing);
    await r.schreibe(() => r.u.bescheid(2027, p1, -200, vom: tag(2027, 12, 30)));
    expect(r.texte().last, startsWith('Laut Bescheid ist für 2027 etwas nachzuzahlen'));
    await r.schreibe(() => r.u.db.delete(r.u.db.steuererklaerungen).go());
    expect(find.textContaining('Laut Bescheid'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('werden die Bescheide unlesbar, bleiben die Raten ohne den Hinweis stehen',
      (tester) async {
    final kaputt = Completer<void>();
    final r = _Rahmen(tester);
    await r.starte(
      stichtag: tag(2028, 6, 15),
      daten: (u) async {
        await _vier(u);
        await u.bescheid(2027, gemeinsam, -200, vom: tag(2028, 5, 5));
      },
      dazu: [
        steuererklaerungenProvider.overrideWith((ref) async* {
          yield await r.u.db.select(r.u.db.steuererklaerungen).get();
          await kaputt.future;
          throw StateError('Platte weg');
        }),
      ],
    );
    expect(find.textContaining('Laut Bescheid'), findsOneWidget);
    kaputt.complete();
    await r.ruhe();
    expect(tester.takeException(), isNull);
    expect(r.menues(), 4);
    expect(find.textContaining('Laut Bescheid'), findsNothing);
    await beendeApp(tester);
  });

  group('Mehr als acht Raten', () {
    testWidgets('stehen eingeklappt da und lassen sich zeigen', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(form: Steuerform.einzeln, daten: _zwoelf);
      expect(r.texte()[1], '0 von 12 bezahlt · 0,00 € von 3.300,00 €');
      expect(r.menues(), 8);
      // Der Hinweis zur Aufteilung bleibt zuletzt.
      expect(r.texte().sublist(r.texte().length - 2), ['Alle 12 anzeigen', _aufteilung]);
      await r.text('Alle 12 anzeigen');
      expect(r.menues(), 12);
      expect(find.text('Alle 12 anzeigen'), findsNothing);
      await r.text('Weniger anzeigen');
      expect(r.menues(), 8);
      await beendeApp(tester);
    });

    testWidgets('schon die neunte steht hinter dem Knopf', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(
        form: Steuerform.unverheiratet,
        daten: (u) async {
          await _vier(u);
          await _vier(u, wer: p2);
          await u.rate(tag(2027, 12, 20));
        },
      );
      expect(r.menues(), 8);
      expect(find.text('20.12.2027'), findsNothing);
      await r.text('Alle 9 anzeigen');
      expect(r.menues(), 9);
      expect(find.text('20.12.2027'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('acht stehen ohne Knopf da', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(
        form: Steuerform.unverheiratet,
        daten: (u) async {
          await _vier(u);
          await _vier(u, wer: p2);
        },
      );
      expect(r.menues(), 8);
      expect(find.textContaining(' anzeigen'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('liegt die nächste offene dahinter, klappt die Karte von selbst auf',
        (tester) async {
      final r = _Rahmen(tester);
      await r.starte(form: Steuerform.einzeln, daten: (u) => _zwoelf(u, bezahlt: 8));
      expect(r.menues(), 12);
      await r.text('Weniger anzeigen');
      expect(r.menues(), 8);
      // Ein anderes Steuerjahr beginnt von vorn.
      await r.zeigeJahr(2028);
      expect(r.menues(), 0);
      await r.zeigeJahr(2027);
      expect(r.menues(), 12);
      await beendeApp(tester);
    });

    testWidgets('ebenso bei einer überfälligen, und sie bleibt offen, wenn alles bezahlt ist',
        (tester) async {
      final r = _Rahmen(tester);
      await r.starte(
        form: Steuerform.einzeln,
        stichtag: tag(2027, 12, 20),
        daten: (u) => _zwoelf(u, bezahlt: 7),
      );
      expect(r.menues(), 12);
      await tester.runAsync(() => r.u.db.update(r.u.db.steuervorauszahlungen).write(
            SteuervorauszahlungenCompanion(bezahltAm: Value(tag(2027, 12, 10))),
          ));
      await r.ruhe();
      expect(r.texte()[1], 'alle bezahlt · 3.300,00 €');
      expect(r.menues(), 12);
      await beendeApp(tester);
    });
  });

  group('Handlungen', () {
    testWidgets('die Knöpfe im Kopf öffnen ihre Dialoge, auch bei Doppelklick nur einmal',
        (tester) async {
      final r = _Rahmen(tester);
      await r.starte();
      for (final (knopf, titel) in [
        (_alleEintragen, 'Vorauszahlungen 2027'),
        (_einzelne, 'Einzelne Vorauszahlung 2027'),
      ]) {
        await tester.tap(find.text(knopf));
        await tester.tap(find.text(knopf), warnIfMissed: false);
        await r.ruhe();
        expect(find.text(titel), findsOneWidget);
        expect(r.dialoge(), 1);
        await r.taste(LogicalKeyboardKey.escape);
        expect(r.dialoge(), 0);
      }
      await beendeApp(tester);
    });

    testWidgets('„Bezahlt …“ hakt die Rate ab, und die Karte zeigt es', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(stichtag: tag(2027, 3, 12), daten: _vier);
      final knopf = find.text('Bezahlt …').first;
      await tester.tap(knopf);
      await tester.tap(knopf, warnIfMissed: false);
      await r.ruhe();
      expect(find.text('Vorauszahlung bezahlt'), findsOneWidget);
      expect(r.dialoge(), 1);
      await r.tippe(find.descendant(
        of: find.byType(Dialograhmen),
        matching: find.byType(FilledButton),
      ));
      expect(r.dialoge(), 0);
      final raten = await r.gespeichert();
      expect([for (final z in raten) z.bezahltAm != null], [true, false, false, false]);
      expect(r.texte()[1], '1 von 4 bezahlt · 275,00 € von 1.100,00 €');
      expect(r.chips().first.$1, StatusTyp.positiv);
      await beendeApp(tester);
    });

    testWidgets('Menü an einer offenen und einer bezahlten Rate', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(form: Steuerform.unverheiratet, daten: (u) async {
        await u.rate(tag(2027, 3, 10), bezahltAm: tag(2027, 3, 9));
        await u.rate(tag(2027, 6, 10), wer: p2);
      });
      await r.menue(0);
      expect(r.eintraege(), [
        'Zahlung ändern …',
        'Bearbeiten …',
        'Ausgabe zuordnen …',
        'Löschen …',
      ]);
      await r.taste(LogicalKeyboardKey.escape);
      await r.menue(1);
      expect(r.eintraege(), ['Bearbeiten …', 'Ausgabe zuordnen …', 'Löschen …']);
      await r.taste(LogicalKeyboardKey.escape);
      expect(r.eintraege(), isEmpty);

      // Bei mehreren Personen sagt der Vorlesetext auch, wessen Rate es ist.
      expect([for (final i in tester.widgetList<Icon>(find.byIcon(Icons.more_vert)))
          i.semanticLabel], [
        'Weitere Aktionen für die Vorauszahlung vom 10.03.2027 – Markus',
        'Weitere Aktionen für die Vorauszahlung vom 10.06.2027 – Petra',
      ]);
      expect(find.byTooltip('Weitere Aktionen'), findsNWidgets(2));
      await beendeApp(tester);
    });

    testWidgets('der Vorlesetext nennt bei einer Person keinen Namen', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(
        stichtag: tag(2028, 2, 15),
        jahr: 2028,
        daten: (u) => u.rate(tag(2028, 6, 10)),
      );
      expect(
        tester.widget<Icon>(find.byIcon(Icons.more_vert)).semanticLabel,
        'Weitere Aktionen für die Vorauszahlung vom 10.06.2028',
      );
      await beendeApp(tester);
    });

    for (final (eintrag, titel) in [
      ('Zahlung ändern …', 'Vorauszahlung bezahlt'),
      ('Bearbeiten …', 'Vorauszahlung bearbeiten'),
      ('Ausgabe zuordnen …', 'Ausgabe zuordnen'),
      ('Löschen …', 'Vorauszahlung löschen?'),
    ]) {
      testWidgets('„$eintrag“ öffnet „$titel“, auch bei Doppelklick nur einmal', (tester) async {
        final r = _Rahmen(tester);
        await r.starte(
          stichtag: tag(2027, 4, 1),
          daten: (u) => u.rate(tag(2027, 3, 10), bezahltAm: tag(2027, 3, 9)),
        );
        await r.menue(0);
        await tester.tap(find.text(eintrag));
        await tester.tap(find.text(eintrag), warnIfMissed: false);
        await r.ruhe();
        expect(find.text(titel), findsOneWidget);
        expect(find.byType(Dialog), findsOneWidget);
        await r.taste(LogicalKeyboardKey.escape);
        expect(find.byType(Dialog), findsNothing);
        expect(await r.gespeichert(), hasLength(1));
        await beendeApp(tester);
      });
    }

    /// Vier Raten zu 100, 200, 300 und 400 €; nur die erste und dritte sind
    /// bezahlt.
    Future<_Rahmen> verschiedene(WidgetTester tester) async {
      final r = _Rahmen(tester);
      await r.starte(
        stichtag: tag(2027, 10, 1),
        daten: (u) async {
          final a = await _ausgabe(u);
          for (final (i, t) in regeltermine(2027).indexed) {
            await u.rate(
              t,
              einkommensteuer: 100.0 * (i + 1),
              soli: 0,
              kirchensteuer: 0,
              ausgabeId: a,
              bezahltAm: i.isEven ? t : null,
            );
          }
        },
      );
      return r;
    }

    Finder imDialog(Finder ziel) => find.descendant(of: find.byType(Dialog), matching: ziel);
    const vorher = '2 von 4 bezahlt · 400,00 € von 1.000,00 €';

    for (final eintrag in ['Zahlung ändern …', 'Bearbeiten …', 'Ausgabe zuordnen …', 'Löschen …']) {
      testWidgets('„$eintrag“ meint die Rate der eigenen Zeile', (tester) async {
        final r = await verschiedene(tester);
        await r.menue(2);
        await r.text(eintrag);
        expect(
          imDialog(eintrag == 'Bearbeiten …'
              ? find.widgetWithText(TextFormField, '10.09.2027')
              : find.textContaining('10.09.2027')),
          findsAtLeast(1),
        );
        for (final tag in ['10.03.2027', '10.06.2027', '10.12.2027']) {
          expect(imDialog(find.textContaining(tag)), findsNothing);
        }
        await beendeApp(tester);
      });
    }

    testWidgets('Löschen, Bearbeiten und Abhaken treffen die zweite Rate', (tester) async {
      final r = await verschiedene(tester);
      expect(r.texte()[1], vorher);
      Future<List<(double, bool)>> stand() async => [
            for (final z in await r.gespeichert()) (z.einkommensteuer, z.bezahltAm != null),
          ];

      await r.menue(1);
      await r.text('Bearbeiten …');
      await tester.enterText(
        imDialog(find.widgetWithText(TextFormField, 'Einkommensteuer')),
        '222',
      );
      await r.bestaetige();
      expect(find.byType(Dialog), findsNothing);
      expect(await stand(), [(100, true), (222, false), (300, true), (400, false)]);
      expect(r.texte()[1], '2 von 4 bezahlt · 400,00 € von 1.022,00 €');

      await r.text('Bezahlt …');
      await r.bestaetige();
      expect(find.byType(Dialog), findsNothing);
      expect(await stand(), [(100, true), (222, true), (300, true), (400, false)]);
      expect(r.texte()[1], '3 von 4 bezahlt · 622,00 € von 1.022,00 €');

      await r.menue(1);
      await r.text('Löschen …');
      await r.bestaetige();
      expect(find.byType(Dialog), findsNothing);
      expect(await stand(), [(100, true), (300, true), (400, false)]);
      expect(r.texte()[1], '2 von 3 bezahlt · 400,00 € von 800,00 €');
      expect(r.menues(), 3);
      await beendeApp(tester);
    });

    for (final eintrag in ['Bezahlt …', 'Bearbeiten …', 'Löschen …']) {
      testWidgets('scheitert „$eintrag“, zeigt die Karte weiter den alten Stand', (tester) async {
        final r = await verschiedene(tester);
        await r.sperre();
        if (eintrag != 'Bezahlt …') await r.menue(1);
        await r.text(eintrag);
        if (eintrag == 'Bearbeiten …') {
          await tester.enterText(
            imDialog(find.widgetWithText(TextFormField, 'Einkommensteuer')),
            '222',
          );
        }
        await r.bestaetige();
        expect(find.textContaining('Platte voll'), findsOneWidget);
        expect(r.texte()[1], vorher);
        expect(r.menues(), 4);
        expect([for (final z in await r.gespeichert()) z.einkommensteuer], [100, 200, 300, 400]);
        await beendeApp(tester);
      });
    }

    testWidgets('Menü mit Tastatur: erster Eintrag, Pfeil, Escape zurück zum Knopf',
        (tester) async {
      final r = _Rahmen(tester);
      await r.starte(daten: _vier);
      await r.menue(0);
      String? fokus() => FocusManager.instance.primaryFocus!.debugLabel;
      expect(fokus(), 'Erste weitere Aktion');
      await r.taste(LogicalKeyboardKey.arrowDown);
      expect(fokus(), isNot(anyOf('Erste weitere Aktion', 'Weitere Aktionen')));
      await r.taste(LogicalKeyboardKey.escape);
      expect(r.eintraege(), isEmpty);
      expect(fokus(), 'Weitere Aktionen');
      // Vom Knopf aus geht es wieder hinein; der zweite Eintrag wirkt.
      await r.taste(LogicalKeyboardKey.enter);
      await r.taste(LogicalKeyboardKey.arrowDown);
      await r.taste(LogicalKeyboardKey.enter);
      expect(find.text('Ausgabe zuordnen'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('eine gehaltene Eingabetaste löst nur einmal aus', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(form: Steuerform.einzeln, daten: _zwoelf);
      await tester.ensureVisible(find.text('Alle 12 anzeigen'));
      Focus.of(tester.element(find.text('Alle 12 anzeigen'))).requestFocus();
      await r.ruhe();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(r.menues(), 12);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(r.menues(), 12);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await beendeApp(tester);
    });
  });

  group('Lädt und Lesefehler', () {
    testWidgets('solange die Raten fehlen, dreht sich ein Kreis', (tester) async {
      final frei = Completer<void>();
      final r = _Rahmen(tester);
      await r.starte(
        ruhig: false,
        daten: _vier,
        dazu: [
          vorauszahlungenProvider.overrideWith((ref) => zurueckgehalten(
                ref.watch(vorauszahlungenRepositoryProvider).beobachte(),
                frei.future,
              )),
        ],
      );
      await r.ruhe();
      expect(r.texte(), ['Vorauszahlungen ans Finanzamt 2027']);
      expect(r.inKarte(find.byType(CircularProgressIndicator)), findsOneWidget);
      frei.complete();
      await r.ruhe();
      expect(r.menues(), 4);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('beim Neuladen bleibt der alte Stand stehen', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(daten: _vier);
      ProviderScope.containerOf(tester.element(find.byType(Vorauszahlungskarte)))
          .invalidate(vorauszahlungenProvider);
      await tester.pump();
      expect(r.menues(), 4);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await r.ruhe();
      expect(r.menues(), 4);
      await beendeApp(tester);
    });

    testWidgets('sind nur die Ausgaben nicht lesbar, sagt es die Karte', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(daten: _vier, dazu: [
        postenzeilenProvider(Postenart.ausgabe)
            .overrideWithValue(AsyncError(StateError('Platte weg'), StackTrace.empty)),
      ]);
      expect(r.texte(), [
        'Vorauszahlungen ans Finanzamt 2027',
        allOf(
          startsWith('Die Vorauszahlungen ließen sich nicht lesen. ('),
          contains('Platte weg'),
          endsWith(')'),
        ),
      ]);
      expect(
        tester.widget<Text>(find.textContaining('Platte weg')).style!.color,
        AppFarben.statusKritisch,
      );
      await beendeApp(tester);
    });

    for (final (name, wer) in [('passende', p1), ('unpassende', p2)]) {
      testWidgets('eine $name Rate mit beschädigtem Betrag: Fehler statt Absturz',
          (tester) async {
        final r = _Rahmen(tester);
        await r.starte(daten: (u) async {
          await _vier(u);
          await u.rate(tag(2027, 6, 10), wer: wer, einkommensteuer: double.infinity);
        });
        expect(tester.takeException(), isNull);
        expect(r.texte(), [
          'Vorauszahlungen ans Finanzamt 2027',
          allOf(
            startsWith('Die Vorauszahlungen ließen sich nicht lesen. ('),
            contains('Die Vorauszahlung vom 10.06.2027 hat keinen gültigen Betrag'),
          ),
        ]);
        await beendeApp(tester);
      });
    }
  });

  group('Kleinstes Fenster', () {
    const lang = 'Petra Alexandra Maximiliane von und zu Musterhausen-Beispielstadt-Neudorf';
    const ausgabe = 'Vorauszahlung Einkommensteuer Finanzamt Musterstadt für die gemeinsame '
        'Veranlagung und die Kirchensteuer der beiden Eheleute im laufenden Kalenderjahr';
    const notiz = 'Bescheid vom 12.01.2027, Beträge und Termine geprüft, Zahlung als Dauerauftrag '
        'bei der Bank angelegt, der Bescheid liegt im Ordner Steuer ganz vorn im Regal';

    testWidgets('lange Texte enden mit „…“ und stehen ganz im Tooltip', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(
        breite: _schmal,
        stichtag: tag(2027, 9, 15),
        form: Steuerform.einzeln,
        namen: ('Markus', lang),
        daten: (u) async {
          final a = await _ausgabe(u, name: ausgabe);
          final id = await u.rate(
            tag(2027, 6, 10),
            wer: p2,
            ausgabeId: a,
            einkommensteuer: 98765.43,
            soli: 12345.67,
            kirchensteuer: 54321,
          );
          await (u.db.update(u.db.steuervorauszahlungen)..where((z) => z.id.equals(id)))
              .write(const SteuervorauszahlungenCompanion(notiz: Value(notiz)));
          await u.rate(tag(2027, 9, 10), wer: gemeinsam, ausgabeId: 99);
        },
      );
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(Vorauszahlungskarte)).width, _schmal);
      expect(r.gekuerzt(), [lang, 'Ausgabe: $ausgabe', notiz]);
      for (final text in [lang, 'Ausgabe: $ausgabe', notiz]) {
        expect(r.inKarte(tooltipMit(text)), findsOneWidget);
        // Vorgelesen wird er schon ganz, nicht noch einmal als Tooltip.
        expect(vorgeleseneTooltips(tester), isNot(contains(contains(text))));
      }
      // Die Beträge stehen unter dem Tag, die Knöpfe unter dem Titel.
      final tagfeld = tester.getRect(find.text('10.09.2027'));
      final betraege = tester.getRect(find.textContaining('Soli\u00A05,00'));
      expect(betraege.top, greaterThan(tagfeld.bottom));
      expect(betraege.left, tagfeld.left);
      expect(
        tester.getRect(find.text(_alleEintragen)).top,
        greaterThan(tester.getRect(find.textContaining('ans Finanzamt 2027')).bottom),
      );
      await r.menue(1);
      expect(r.eintraege().first, 'Bearbeiten …');
      await beendeApp(tester);
    });

    testWidgets('breit stehen die Beträge neben dem Tag und die Knöpfe neben dem Titel',
        (tester) async {
      final r = _Rahmen(tester);
      await r.starte(daten: (u) => _vier(u));
      final tagfeld = tester.getRect(find.text('10.03.2027'));
      final betraege = tester.getRect(find.textContaining('Soli\u00A05,00').first);
      expect(betraege.top, tagfeld.top);
      expect(betraege.left, tagfeld.left + 152);
      final titel = tester.getRect(find.textContaining('ans Finanzamt 2027'));
      expect(tester.getRect(find.text(_alleEintragen)).center.dy, closeTo(titel.center.dy, 2));
      await beendeApp(tester);
    });

    for (final breite in [_breit, _schmal]) {
      testWidgets('bei großer Schrift läuft nichts über ($breite)', (tester) async {
        final r = _Rahmen(tester);
        await r.starte(
          breite: breite,
          schrift: 1.3,
          form: Steuerform.einzeln,
          stichtag: tag(2027, 9, 15),
          daten: (u) => _zwoelf(u, bezahlt: 2),
        );
        expect(tester.takeException(), isNull);
        expect(r.menues(), 12);
        // Stand und Knopf sind ganz zu lesen.
        expect(r.gekuerzt(), isEmpty);
        final hoehe = tester.getSize(find.text('Bezahlt …').first).height;
        expect(hoehe, lessThan(30), reason: 'eine Zeile');
        await beendeApp(tester);
      });
    }

    testWidgets('bei noch größerer Schrift steht der ganze Stand im Tooltip', (tester) async {
      final r = _Rahmen(tester);
      await r.starte(
        breite: _schmal,
        schrift: 1.75,
        daten: (u) => u.rate(tag(2027, 3, 10), bezahltAm: tag(2027, 1, 9)),
      );
      expect(tester.takeException(), isNull);
      expect(r.gekuerzt(), contains('bezahlt am 09.01.2027'));
      expect(r.inKarte(find.byTooltip('bezahlt am 09.01.2027')), findsOneWidget);
      await beendeApp(tester);
    });

    for (final (breite, daneben) in [(899.0, false), (900.0, true)]) {
      testWidgets('bei $breite stehen die Beträge ${daneben ? 'neben' : 'unter'} dem Tag',
          (tester) async {
        final r = _Rahmen(tester);
        await r.starte(breite: breite, daten: (u) => u.rate(tag(2027, 3, 10)));
        final tagfeld = tester.getRect(find.text('10.03.2027'));
        final betraege = tester.getRect(find.textContaining('Soli\u00A05,00'));
        expect(betraege.left, tagfeld.left + (daneben ? 152 : 0));
        await beendeApp(tester);
      });
    }
  });
}
