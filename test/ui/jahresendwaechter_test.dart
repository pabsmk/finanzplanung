import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/app.dart';
import 'package:finanzplanung/app/datenbankstart.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/vermoegen_repository.dart';
import 'package:finanzplanung/ui/vermoegen/jahresendwaechter.dart';
import 'package:finanzplanung/ui/vermoegen/vermoegen_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'stand_daten.dart';
import 'test_app.dart';

/// Zählt, wie oft die App den Stand zum 31.12. festhalten will; die ersten
/// [scheitern] Aufrufe scheitern. Mit [sperre] endet ein Aufruf erst, wenn
/// sie erfüllt ist.
class _Zaehlrepository extends VermoegenRepository {
  _Zaehlrepository(super.db, {required this.scheitern, this.sperre});

  final int scheitern;
  final Completer<void>? sperre;
  int aufrufe = 0;

  @override
  Future<bool> halteJahresendstandFest({
    required int jahr,
    required double vermoegen,
    required double schulden,
    double? liquide,
    double? kontostand,
    double? sparziele,
    required DateTime am,
  }) async {
    aufrufe++;
    await sperre?.future;
    if (aufrufe <= scheitern) throw StateError('Die Datenbank ist gesperrt.');
    return super.halteJahresendstandFest(
      jahr: jahr,
      vermoegen: vermoegen,
      schulden: schulden,
      liquide: liquide,
      kontostand: kontostand,
      sparziele: sparziele,
      am: am,
    );
  }
}

final _neujahr = DateTime(2027, 1, 2, 8);
final _jahresende = DateTime.utc(2026, 12, 31);

/// Startet die App mit der Uhr [uhr] und einem zählenden Repository;
/// [weitere] ersetzt weitere Anbieter.
Future<(AppDatenbank, _Zaehlrepository)> _starte(
  WidgetTester tester, {
  required DateTime Function() uhr,
  Future<void> Function(AppDatenbank db)? vorbereiten,
  int scheitern = 0,
  Completer<void>? sperre,
  List<Override> weitere = const [],
}) async {
  late _Zaehlrepository repo;
  final db = await starteApp(
    tester,
    uhr: uhr,
    vorbereiten: vorbereiten,
    ueberschreiben: [
      vermoegenRepositoryProvider.overrideWith(
        (ref) => repo = _Zaehlrepository(
          ref.watch(datenbankProvider),
          scheitern: scheitern,
          sperre: sperre,
        ),
      ),
      ...weitere,
    ],
  );
  // Nach dem Start kommt nichts mehr nach.
  await tester.pump(const Duration(seconds: 10));
  await tester.pumpAndSettle();
  return (db, repo);
}

Future<String> _gemerkt(WidgetTester tester, AppDatenbank db) async =>
    (await tester.runAsync(() => db.einstellung(Einstellung.jahresendstandJahr)))!;

/// Trägt [jahre] als abgeschlossen in die Tabelle `Jahre` ein.
Future<void> _schliesseAb(AppDatenbank db, Iterable<int> jahre) async {
  for (final jahr in jahre) {
    await db.into(db.jahre).insert(JahreCompanion.insert(
          jahr: Value(jahr),
          einnahmen: 60000,
          ausgaben: 50000,
          gesamtvermoegen: 20000,
          schulden: 15000,
        ));
  }
}

const _hinweisFesthalten2026 = 'Jahresende: Stand zum 31.12.2026 festhalten';
const _hinweisPruefen = 'Jahresende: automatisch festgehaltenen Stand prüfen';

void main() {
  testWidgets('am 02.01. hält die App genau einen Stand zum 31.12. fest – Schulden zum 31.12.',
      (tester) async {
    final (db, repo) = await _starte(
      tester,
      uhr: () => _neujahr,
      vorbereiten: (db) => legeStandDatenAn(
        db,
        sondertilgungen: {DateTime.utc(2026, 11, 15): 1000, DateTime.utc(2027, 1, 1): 500},
      ),
    );
    final zumJahresende = await restschuldAm(tester, _jahresende);
    final amZweiten = await restschuldAm(tester, DateTime.utc(2027, 1, 2));
    // Die Sondertilgung am 01.01. zählt für den 31.12. nicht.
    expect(zumJahresende - amZweiten, closeTo(500, 0.005));

    expect(repo.aufrufe, 1);
    final s = (await staendeIn(tester, db)).single;
    expect(
      (s.monat, s.vermoegen, s.schulden, s.liquide, s.kontostand, s.sparziele, s.automatischAm),
      (
        _jahresende,
        standVermoegen,
        zumJahresende,
        standLiquide,
        standKontostand,
        standSparziele,
        DateTime.utc(2027, 1, 2),
      ),
    );
    expect(await _gemerkt(tester, db), '2026');
    await beendeApp(tester);
  });

  testWidgets('beim zweiten Start hält sie nichts mehr fest', (tester) async {
    final (db, repo) = await _starte(tester, uhr: () => _neujahr, vorbereiten: (db) async {
      await legeStandDatenAn(db);
      await db.setzeEinstellung(Einstellung.jahresendstandJahr, '2026');
      await db.into(db.vermoegensstaende).insert(VermoegensstaendeCompanion.insert(
            monat: _jahresende,
            vermoegen: 1,
            schulden: 2,
            automatischAm: Value(DateTime.utc(2027, 1, 1)),
          ));
    });
    expect(repo.aufrufe, 0);
    final s = (await staendeIn(tester, db)).single;
    expect((s.vermoegen, s.schulden, s.automatischAm), (1.0, 2.0, DateTime.utc(2027, 1, 1)));
    await beendeApp(tester);
  });

  testWidgets('einen Stand von Hand lässt sie stehen und merkt sich das Jahr', (tester) async {
    final (db, repo) = await _starte(tester, uhr: () => _neujahr, vorbereiten: (db) async {
      await legeStandDatenAn(db);
      await db.into(db.vermoegensstaende).insert(VermoegensstaendeCompanion.insert(
            monat: _jahresende,
            vermoegen: 1,
            schulden: 2,
          ));
    });
    expect(repo.aufrufe, 1);
    final s = (await staendeIn(tester, db)).single;
    expect((s.vermoegen, s.schulden, s.liquide, s.automatischAm), (1.0, 2.0, null, null));
    expect(await _gemerkt(tester, db), '2026');
    await beendeApp(tester);
  });

  testWidgets('ein gelöschter automatischer Stand kommt nicht wieder', (tester) async {
    final (db, repo) =
        await _starte(tester, uhr: () => _neujahr, vorbereiten: legeStandDatenAn);
    expect(await staendeIn(tester, db), hasLength(1));

    await tippeAuf(tester, find.text('Vermögen & Sparziele'));
    await tippeAuf(tester, find.text('Stand prüfen'));
    await tippeAuf(tester, find.text('Löschen'));
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();

    expect(find.text('Stand zum 31.12. festhalten'), findsOneWidget);
    expect(await staendeIn(tester, db), isEmpty);
    expect(repo.aufrufe, 1);
    await beendeApp(tester);
  });

  testWidgets('am 31.12. hält sie nichts fest und erinnert nur', (tester) async {
    final (db, repo) = await _starte(
      tester,
      uhr: () => DateTime(2026, 12, 31, 8),
      vorbereiten: legeStandDatenAn,
    );
    expect(repo.aufrufe, 0);
    expect(await staendeIn(tester, db), isEmpty);
    expect(await _gemerkt(tester, db), '');
    expect(find.text('Jahresende: Stand zum 31.12.2026 festhalten'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('liegt das Planjahr zwei Jahre zurück, hält sie nichts fest', (tester) async {
    final (db, repo) = await _starte(
      tester,
      uhr: () => _neujahr,
      vorbereiten: (db) => legeStandDatenAn(db, planjahr: 2025),
    );
    expect(repo.aufrufe, 0);
    expect(await staendeIn(tester, db), isEmpty);
    expect(await _gemerkt(tester, db), '');
    await beendeApp(tester);
  });

  testWidgets('ohne Positionen, Kredite und Sparziele hält sie nichts fest', (tester) async {
    final (db, repo) = await _starte(tester, uhr: () => _neujahr, vorbereiten: (db) async {
      await db.setzeEinstellung(Einstellung.planjahr, '2026');
    });
    expect(repo.aufrufe, 0);
    expect(await staendeIn(tester, db), isEmpty);
    expect(await _gemerkt(tester, db), '');
    await beendeApp(tester);
  });

  testWidgets('wechselt der Stichtag bei offener App ins neue Jahr, hält sie ihn fest',
      (tester) async {
    var jetzt = DateTime(2026, 12, 31, 23, 59);
    final (db, repo) =
        await _starte(tester, uhr: () => jetzt, vorbereiten: legeStandDatenAn);
    expect(repo.aufrufe, 0);
    expect(await staendeIn(tester, db), isEmpty);

    jetzt = DateTime(2027, 1, 1, 0, 1);
    await tester.pump(const Duration(minutes: 2));
    await tester.pumpAndSettle();

    expect(repo.aufrufe, 1);
    final s = (await staendeIn(tester, db)).single;
    expect((s.monat, s.automatischAm), (_jahresende, DateTime.utc(2027, 1, 1)));
    expect(await _gemerkt(tester, db), '2026');
    await beendeApp(tester);
  });

  testWidgets('solange das Festhalten läuft, beginnt kein zweites', (tester) async {
    final sperre = Completer<void>();
    final (db, repo) = await _starte(
      tester,
      uhr: () => _neujahr,
      vorbereiten: legeStandDatenAn,
      sperre: sperre,
    );
    expect(repo.aufrufe, 1);

    // Ändern sich die Daten, während der erste Aufruf noch läuft, ist der
    // Stand trotzdem nur einmal festzuhalten.
    await tester.runAsync(() => VermoegenRepository(db).speichereSparziel(
          SparzieleCompanion.insert(name: 'Rad', zielbetrag: 900, bereitsGespart: const Value(100)),
        ));
    await tester.pumpAndSettle();
    expect(repo.aufrufe, 1);

    sperre.complete();
    await tester.pumpAndSettle();
    expect(repo.aufrufe, 1);
    expect((await staendeIn(tester, db)).single.sparziele, standSparziele);
    expect(await _gemerkt(tester, db), '2026');
    await beendeApp(tester);
  });

  testWidgets('scheitert das Festhalten, läuft die App weiter, und die nächste Änderung '
      'versucht es wieder', (tester) async {
    final (db, repo) = await _starte(
      tester,
      uhr: () => _neujahr,
      vorbereiten: legeStandDatenAn,
      scheitern: 1,
    );
    expect(tester.takeException(), isA<StateError>());
    expect(repo.aufrufe, 1);
    expect(await staendeIn(tester, db), isEmpty);
    expect(find.text('Dashboard'), findsWidgets);

    await tester.runAsync(() => VermoegenRepository(db).speichereSparziel(
          SparzieleCompanion.insert(name: 'Rad', zielbetrag: 900, bereitsGespart: const Value(100)),
        ));
    await tester.pumpAndSettle();
    expect(repo.aufrufe, 2);
    final s = (await staendeIn(tester, db)).single;
    expect((s.sparziele, s.automatischAm), (standSparziele + 100, DateTime.utc(2027, 1, 2)));
    await beendeApp(tester);
  });

  testWidgets('lädt der Start neu, wartet der Wächter, bis er durch ist', (tester) async {
    // Der erste Start ist sofort durch; jeder weitere hängt, bis der Test ihn
    // freigibt – wie nach dem Wiederherstellen einer Sicherung, wenn die
    // Prüfung nach der Umstellung noch zählt.
    final zweiter = Completer<Startergebnis>();
    var anlauf = 0;
    final (db, repo) = await _starte(
      tester,
      uhr: () => _neujahr,
      vorbereiten: (db) async {
        await legeStandDatenAn(db);
        await db.setzeEinstellung(Einstellung.jahresendstandJahr, '2026');
      },
      weitere: [
        datenbankstartProvider.overrideWith(
          (ref) async => ++anlauf == 1 ? const Startergebnis() : zweiter.future,
        ),
      ],
    );
    expect(repo.aufrufe, 0);

    final container =
        ProviderScope.containerOf(tester.element(find.byType(FinanzplanungApp)));
    container.invalidate(datenbankstartProvider);
    await tester.pump();
    expect(container.read(datenbankstartProvider).isLoading, isTrue);
    // Die Startprüfung lässt den Inhalt stehen – der Wächter bleibt eingehängt.
    expect(find.byType(Jahresendwaechter), findsOneWidget);

    // Die neu geöffnete Datenbank kennt den Merker nicht: Jetzt ist der Stand
    // fällig, aber der Start ist noch nicht durch.
    await tester.runAsync(() => db.setzeEinstellung(Einstellung.jahresendstandJahr, ''));
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.byType(Jahresendwaechter), findsOneWidget);
    expect(repo.aufrufe, 0);
    expect(await staendeIn(tester, db), isEmpty);
    expect(await _gemerkt(tester, db), '');
    expect(container.read(faelligerJahresendstandProvider), isNotNull);

    zweiter.complete(const Startergebnis());
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(anlauf, 2);
    expect(repo.aufrufe, 1);
    final s = (await staendeIn(tester, db)).single;
    expect((s.monat, s.automatischAm), (_jahresende, DateTime.utc(2027, 1, 2)));
    expect(await _gemerkt(tester, db), '2026');
    await beendeApp(tester);
  });

  group('abgeschlossenes Planjahr', () {
    // Am 06.12.2026 wird das Planjahr in den Einstellungen auf 2025
    // zurückgestellt – mit und ohne Zeile 2025 in der Tabelle `Jahre`.
    for (final abgeschlossen in [true, false]) {
      testWidgets(
          abgeschlossen
              ? 'auf ein abgeschlossenes Jahr zurückgestellt: kein Stand, keine Erinnerung'
              : 'auf ein nicht abgeschlossenes Vorjahr gestellt: der Stand entsteht wie bisher',
          (tester) async {
        final (db, repo) = await _starte(
          tester,
          uhr: () => DateTime(2026, 12, 6, 8),
          vorbereiten: (db) async {
            await legeStandDatenAn(db);
            if (abgeschlossen) await _schliesseAb(db, [2025]);
          },
        );
        expect(repo.aufrufe, 0);
        expect(await staendeIn(tester, db), isEmpty);

        await tester.runAsync(() => db.setzeEinstellung(Einstellung.planjahr, '2025'));
        await tester.pump(const Duration(seconds: 10));
        await tester.pumpAndSettle();

        final staende = await staendeIn(tester, db);
        if (abgeschlossen) {
          expect(repo.aufrufe, 0);
          expect(staende, isEmpty);
          expect(await _gemerkt(tester, db), '');
        } else {
          expect(repo.aufrufe, 1);
          final s = staende.single;
          expect(
            (s.monat, s.automatischAm),
            (DateTime.utc(2025, 12, 31), DateTime.utc(2026, 12, 6)),
          );
          expect(await _gemerkt(tester, db), '2025');
        }
        // Dashboard, Karte „Hinweise“.
        expect(find.text(_hinweisPruefen), abgeschlossen ? findsNothing : findsOneWidget);
        expect(find.text('Jahresende: Stand zum 31.12.2025 festhalten'), findsNothing);

        await tippeAuf(tester, find.text('Vermögen & Sparziele'));
        expect(find.text('Stand prüfen'), abgeschlossen ? findsNothing : findsOneWidget);
        expect(find.text('Stand zum 31.12. festhalten'), findsNothing);
        await beendeApp(tester);
      });
    }

    testWidgets('mit archivierten Vorjahren entsteht am 02.01. der Stand zum 31.12.',
        (tester) async {
      final (db, repo) = await _starte(
        tester,
        uhr: () => _neujahr,
        vorbereiten: (db) async {
          await legeStandDatenAn(db);
          await _schliesseAb(db, [2024, 2025]);
        },
      );
      expect(repo.aufrufe, 1);
      final s = (await staendeIn(tester, db)).single;
      expect((s.monat, s.automatischAm), (_jahresende, DateTime.utc(2027, 1, 2)));
      expect(await _gemerkt(tester, db), '2026');
      expect(find.text(_hinweisPruefen), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('mit archivierten Vorjahren erinnert sie am 31.12.', (tester) async {
      final (db, repo) = await _starte(
        tester,
        uhr: () => DateTime(2026, 12, 31, 8),
        vorbereiten: (db) async {
          await legeStandDatenAn(db);
          await _schliesseAb(db, [2024, 2025]);
        },
      );
      expect(repo.aufrufe, 0);
      expect(await staendeIn(tester, db), isEmpty);
      expect(find.text(_hinweisFesthalten2026), findsOneWidget);
      await beendeApp(tester);
    });
  });
}
