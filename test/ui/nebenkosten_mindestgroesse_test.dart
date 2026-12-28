// Eine Abrechnung mit allen Karten, die Liste und die Dialoge im kleinsten Fenster,
// mit langem Wohnungsnamen und langer Notiz, auch mit größerer Schrift: Ein Überlauf
// oder ein gekürzter Text ließe den Test scheitern.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/nebenkosten/wohnung.dart';
import 'package:finanzplanung/ui/jahresabschluss/ergebnis_dialog.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresblatt_dialog.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_bereich.dart';
import 'package:finanzplanung/ui/zaehler/nebenkostenabrechnung_dialoge.dart';
import 'package:finanzplanung/ui/zaehler/wohnung_dialoge.dart';
import 'package:finanzplanung/ui/zaehler/wohnungen_anbieter.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'abrechnungen_daten.dart';
import 'kostenarten_daten.dart';
import 'nebenkosten_helfer.dart';
import 'test_app.dart';
import 'wohnungsrahmen.dart' show wohnungsfeld;

const _name = 'Ferienwohnung Müritz mit Bootssteg, Gartenhaus und Stellplatz am See';
const _notiz = 'Die Kosten der Hausreinigung sind doppelt aufgeführt, und beim Wasser fehlt der '
    'Zählerstand vom Jahresende; die Kopien der Belege liegen im blauen Ordner im Arbeitszimmer, '
    'zweites Regal von oben, zusammen mit dem Schreiben der Hausverwaltung.';

const _fenster = Size(1100, 700);

/// Der ganze Text steht im Tooltip darüber.
bool _imTooltip(Element element, String text) {
  var gefunden = false;
  element.visitAncestorElements((e) {
    if (e.widget case Tooltip(:final message?)) gefunden = message.contains(text);
    return !gefunden;
  });
  return gefunden;
}

/// Kein Text unter [wo] ist gekürzt, auch keiner, der gerade weggerollt ist. Nur wo der
/// Tooltip ihn ganz zeigt, darf er mit „…“ enden.
void _nichtsGekuerzt(Finder wo, String was) {
  final texte = find.descendant(of: wo, matching: find.byType(RichText), skipOffstage: false);
  expect(texte, findsWidgets, reason: was);
  for (final e in texte.evaluate()) {
    final absatz = e.renderObject! as RenderParagraph;
    final text = absatz.text.toPlainText();
    expect(absatz.didExceedMaxLines && !_imTooltip(e, text), isFalse, reason: '$was: $text');
    expect(absatz.textSize.height, lessThanOrEqualTo(absatz.size.height + 0.5),
        reason: '$was, abgeschnitten: $text');
  }
}

/// Ob der Text unter [wo] mit „…“ endet.
bool _gekuerzt(WidgetTester tester, Finder wo) => tester
    .renderObject<RenderParagraph>(find.descendant(of: wo, matching: find.byType(RichText)))
    .didExceedMaxLines;

void main() {
  for (final schrift in [1.0, 1.25]) {
    final zusatz = schrift == 1 ? '' : ' mit größerer Schrift';

    Future<AppDatenbank> starte(
      WidgetTester tester,
      Future<void> Function(AppDatenbank db) laden, {
      String zweite = 'Wohnung Lindenstraße',
    }) async {
      tester.platformDispatcher.textScaleFactorTestValue = schrift;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final db = await starteApp(
        tester,
        uhr: () => DateTime(2027, 5, 25, 9),
        vorbereiten: (db) async {
          await laden(db);
          await db.update(db.objekte).write(const ObjekteCompanion(
                name: Value(_name),
                wohnflaeche: Value(78.5),
                personen: Value(2),
              ));
          // Ab zwei Wohnungen steht oben die Auswahl.
          await db.into(db.objekte).insert(ObjekteCompanion.insert(name: zweite));
        },
      );
      tester.view.physicalSize = _fenster;
      await tester.pumpAndSettle();
      await oeffneNebenkosten(tester);
      return db;
    }

    /// Der Knopf lässt sich ins Bild holen und trifft dort auch.
    Future<void> erreichbar(WidgetTester tester, Finder knopf, String was) async {
      await tester.ensureVisible(knopf);
      await tester.pumpAndSettle();
      expect(knopf.hitTestable(), findsOneWidget, reason: was);
      final rahmen = tester.getRect(knopf);
      expect(rahmen.left >= 0 && rahmen.right <= _fenster.width, isTrue, reason: was);
    }

    /// Öffnet einen Dialog aus dem Bereich, wie er gerade dasteht.
    Future<void> oeffne(
      WidgetTester tester,
      Future<Object?> Function(BuildContext context, WidgetRef ref) dialog,
    ) async {
      final bereich = tester.element(find.byType(NebenkostenBereich));
      unawaited(dialog(bereich, bereich as WidgetRef));
      await tester.pumpAndSettle();
    }

    /// Der oberste Dialog passt, [knopf] ist zu erreichen; danach ist er wieder zu, und
    /// [darunter] bleiben offen.
    Future<void> dialog(
      WidgetTester tester,
      String was,
      String knopf, {
      String zurueck = 'Abbrechen',
      int darunter = 0,
    }) async {
      expect(find.byType(Dialog), findsNWidgets(darunter + 1), reason: was);
      expect(tester.takeException(), isNull, reason: was);
      _nichtsGekuerzt(find.byType(Dialog).last, was);
      await erreichbar(
        tester,
        find.descendant(of: find.byType(Dialog).last, matching: find.text(knopf)).last,
        '$was: $knopf',
      );
      await tippe(tester, find.text(zurueck).last);
      expect(find.byType(Dialog), findsNWidgets(darunter), reason: was);
    }

    /// Alle Karten stehen ganz da, und jeder Knopf darauf lässt sich drücken.
    Future<void> karten(WidgetTester tester, String was) async {
      expect(tester.takeException(), isNull, reason: was);
      _nichtsGekuerzt(find.byType(NebenkostenBereich), was);
      final knoepfe = find.descendant(
        of: find.byType(NebenkostenBereich),
        matching: find.bySubtype<ButtonStyleButton>(),
      );
      expect(knoepfe, findsWidgets, reason: was);
      for (var i = 0; i < knoepfe.evaluate().length; i++) {
        if (find.descendant(of: find.byType(Datentabelle), matching: knoepfe.at(i))
            .evaluate()
            .isNotEmpty) {
          continue;
        }
        await erreichbar(tester, knoepfe.at(i), '$was, Knopf $i');
      }
      expect(tester.takeException(), isNull, reason: was);
    }

    group('In 1100 × 700$zusatz:', () {
      testWidgets('gemietet, mit Einwendung, Einsicht und langer Notiz', (tester) async {
        await starte(
          tester,
          (db) => ladeMietwohnung(
            db,
            mehr: NebenkosteneckdatenCompanion(
              einwendungAm: Value(tag(2027, 1, 12)),
              einwendungNotiz: const Value(_notiz),
              einsichtVerlangtAm: Value(tag(2027, 1, 12)),
              einsichtGenommenAm: Value(tag(2027, 2, 3)),
              beglichenAm: Value(tag(2026, 11, 20)),
              nutzungVon: Value(tag(2025, 3, 1)),
              vorauszahlungAngerechnet: const Value(1760),
            ),
          ),
        );
        expect(find.text(_notiz), findsOneWidget);
        await karten(tester, 'Miete');

        await tippe(tester, find.text('Einwendung ändern …'));
        await dialog(tester, 'Einwendung ändern', 'Festhalten');
        await tippe(tester, find.text('Prüfung abschließen …'));
        await dialog(tester, 'Prüfung abschließen', 'Abschließen');
        await tippe(tester, find.text('Eckdaten ändern'));
        await dialog(tester, 'Eckdaten', 'Speichern');
        await tippe(tester, find.text('§ 35a für 2026 festhalten'));
        await dialog(tester, '§ 35a festhalten', 'Festhalten');
        await tippe(tester, find.text('Neue Kostenart'));
        await dialog(tester, 'Neue Kostenart', 'Speichern');
        await tippe(tester, find.text('Neue Abrechnung'));
        await dialog(tester, 'Neue Abrechnung', 'Anlegen');

        // Danach steht der zweite Knopf auf der Karte und die Rückfrage dazu.
        await tippe(tester, find.text('§ 35a für 2026 festhalten'));
        await tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
        await tippe(tester, find.text('Festhalten lösen'));
        await dialog(tester, 'Festhalten lösen', 'Lösen');
        await karten(tester, 'Miete, festgehalten');
        await beendeApp(tester);
      });

      testWidgets('Hausgeld, abgeschlossen mit langer Notiz, und die Liste', (tester) async {
        final db = await starte(tester, (db) async {
          await ladeHausgeld(db);
          // Ab zwei Abrechnungen gibt es die Liste.
          await trageAbrechnungEin(db, 2, wohnung: 1, jahr: 2025, laut: -120);
        });
        await karten(tester, 'Hausgeld');
        await schreibe(
          tester,
          () => (db.update(db.nebenkosteneckdaten)..where((e) => e.id.equals(1)))
              .write(NebenkosteneckdatenCompanion(
                erledigtAm: Value(tag(2027, 5, 24)),
                erledigtNotiz: const Value(_notiz),
              )),
        );
        expect(find.text(_notiz), findsOneWidget);
        await karten(tester, 'Hausgeld, abgeschlossen');
        await tippe(tester, find.text('Wieder öffnen'));
        await dialog(tester, 'Prüfung wieder öffnen', 'Wieder öffnen');
        await tippe(tester, find.text('Eckdaten ändern'));
        await dialog(tester, 'Eckdaten', 'Speichern');

        waehleAbrechnung(tester, null);
        await tester.pumpAndSettle();
        expect(find.text('Alle Abrechnungen'), findsOneWidget);
        expect(tester.takeException(), isNull);
        _nichtsGekuerzt(find.byType(NebenkostenBereich), 'Liste');
        await beendeApp(tester);
      });

      testWidgets('jeder Spaltenkopf der Liste ist ganz zu lesen oder steht im Tooltip',
          (tester) async {
        late int zweite;
        await starte(tester, (db) async {
          await ladeMietwohnung(db);
          zweite = await db.into(db.objekte).insert(ObjekteCompanion.insert(
                name: 'Ferienhaus',
                wohnform: const Value('Eigentumswohnung'),
              ));
          await trageAbrechnungEin(db, 2, wohnung: 1, jahr: 2024, laut: -120);
          for (final (id, jahr) in [(3, 2026), (4, 2025)]) {
            await trageAbrechnungEin(db, id, wohnung: zweite, jahr: jahr, art: 'hausgeld');
          }
        });
        final bereich = tester.element(find.byType(NebenkostenBereich)) as WidgetRef;
        for (final (fall, wohnung) in [
          ('alle', null),
          ('gemietet', 1),
          ('Hausgeld', zweite),
        ]) {
          bereich.read(wohnungsspeicherProvider.notifier).zeige(wohnung);
          await tester.pumpAndSettle();
          waehleAbrechnung(tester, null);
          await tester.pumpAndSettle();
          final tabellen = find.byType(Datentabelle);
          expect(tabellen, findsAtLeastNWidgets(2), reason: fall);
          for (var i = 0; i < tabellen.evaluate().length; i++) {
            for (final titel in [
              'Abrechnung',
              if (wohnung == null) 'Wohnung',
              'Vorauszahlungen',
              'Kosten',
              'Ergebnis',
              'Prüfung',
            ]) {
              // Der Kopf steht vor den Zeilen.
              final kopf =
                  find.descendant(of: tabellen.at(i), matching: find.text(titel)).first;
              final gekuerzt = schrift > 1 && titel == 'Vorauszahlungen';
              expect(_gekuerzt(tester, kopf), gekuerzt, reason: '$fall: $titel');
              expect(
                find.ancestor(of: kopf, matching: tooltipMit(titel)),
                gekuerzt ? findsOneWidget : findsNothing,
                reason: '$fall: $titel',
              );
            }
          }
          expect(tester.takeException(), isNull, reason: fall);
        }
        await beendeApp(tester);
      });

      testWidgets('Berichtigung und Einwendung sind in der Liste ganz zu lesen oder im Tooltip',
          (tester) async {
        await starte(tester, (db) async {
          await ladeVierAbrechnungen(db);
          await (db.update(db.nebenkosteneckdaten)..where((e) => e.id.equals(3)))
              .write(NebenkosteneckdatenCompanion(einwendungAm: Value(tag(2027, 5, 20))));
        });
        final bereich = tester.element(find.byType(NebenkostenBereich)) as WidgetRef;
        for (final (fall, wohnung) in [('alle', null), ('gemietet', 1)]) {
          bereich.read(wohnungsspeicherProvider.notifier).zeige(wohnung);
          await tester.pumpAndSettle();
          waehleAbrechnung(tester, null);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: fall);
          _nichtsGekuerzt(find.byType(NebenkostenBereich), fall);
          for (final text in ['Betriebs- und Heizkosten (berichtigt)', 'Einwendung erhoben']) {
            final zelle = find.descendant(of: find.byType(Datentabelle), matching: find.text(text));
            expect(_gekuerzt(tester, zelle), schrift > 1, reason: '$fall: $text');
            expect(
              find.ancestor(of: zelle, matching: tooltipMit(text)),
              schrift > 1 ? findsOneWidget : findsNothing,
              reason: '$fall: $text',
            );
          }
        }
        await beendeApp(tester);
      });

      testWidgets('die Tage der Einsicht sind in jedem Dialog zur Prüfung ganz bezeichnet',
          (tester) async {
        final db = await starte(tester, ladeMietwohnung);
        Future<void> pruefe(String titel, String knopf) async {
          for (final gestoert in [false, true]) {
            final was = '$titel${gestoert ? ', Fehlerband' : ''}';
            await tippe(tester, find.text('$titel …'));
            expect(find.descendant(of: find.byType(Dialog), matching: find.text(titel)),
                findsOneWidget, reason: was);
            if (gestoert) {
              await stoere(tester, db);
              await tippe(tester, find.widgetWithText(FilledButton, knopf));
              erwarteSchreibfehler(tester);
              await heile(tester, db);
            }
            final [verlangt, genommen] = [
              for (final feld in ['Einsicht verlangt am', 'Einsicht genommen am'])
                tester.getRect(eingabefeld(feld)),
            ];
            for (final feld in ['Einsicht verlangt am', 'Einsicht genommen am']) {
              // Ein Tooltip genügt hier nicht.
              expect(_gekuerzt(tester, find.text(feld)), isFalse, reason: '$was: $feld');
              await erreichbar(tester, eingabefeld(feld), '$was: $feld');
            }
            if (schrift == 1) {
              expect(genommen.top, verlangt.top, reason: was);
              expect((verlangt.width, genommen.width), (208, 208), reason: was);
              expect(genommen.left - verlangt.right, 16, reason: was);
            } else {
              expect(genommen.left, verlangt.left, reason: was);
              expect((verlangt.width, genommen.width), (432, 432), reason: was);
              expect(genommen.top - verlangt.bottom, 20, reason: was);
            }
            if (titel == 'Einwendung ändern') {
              await erreichbar(tester, find.text('Einwendung entfernen'), '$was: entfernen');
            }
            await dialog(tester, was, knopf);
          }
        }

        await pruefe('Einwendung festhalten', 'Festhalten');
        await pruefe('Prüfung abschließen', 'Abschließen');
        await schreibe(
          tester,
          () => db.update(db.nebenkosteneckdaten).write(NebenkosteneckdatenCompanion(
                einwendungAm: Value(tag(2027, 1, 12)),
                einwendungNotiz: const Value(_notiz),
              )),
        );
        await pruefe('Einwendung ändern', 'Festhalten');
        await beendeApp(tester);
      });

      testWidgets('eine Berichtigung neben der ursprünglichen', (tester) async {
        final db = await starte(tester, ladeMietwohnung);
        await tippe(tester, find.text('§ 35a für 2026 festhalten'));
        await tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
        final alt = await leseEckdaten(tester, db);
        await schreibe(
          tester,
          () => db.into(db.nebenkosteneckdaten).insert(alt.toCompanion(false).copyWith(
                id: const Value(2),
                abrechnungNr: const Value(2),
                berichtigtId: const Value(1),
                paragraf35aFestgehaltenAm: const Value(null),
                erhaltenAm: Value(tag(2027, 3, 2)),
                einwendungAm: Value(tag(2027, 4, 1)),
                einwendungNotiz: const Value(_notiz),
              )),
        );
        await schreibe(
          tester,
          () => trageKostenartEin(
            db, 'Hausreinigung', 2400,
            eckdaten: 2,
            schluessel: 'Wohnfläche',
            mehr: const NebenkostenpositionenCompanion(
              art35a: Value('Haushaltsnah'),
              anteil35a: Value(1),
            ),
          ),
        );
        waehleAbrechnung(tester, 2);
        await tester.pumpAndSettle();
        expect(find.text(_notiz), findsOneWidget);
        await karten(tester, 'Berichtigung');
        await tippe(tester, find.text('Ersetzen …'));
        await dialog(tester, '§ 35a ersetzen', 'Ersetzen');
        waehleAbrechnung(tester, 1);
        await tester.pumpAndSettle();
        await karten(tester, 'ursprüngliche');
        await beendeApp(tester);
      });

      testWidgets('eigenes Haus', (tester) async {
        await starte(tester, ladeHauskosten);
        await karten(tester, 'eigenes Haus');
        await tippe(tester, find.text('Eckdaten ändern'));
        await dialog(tester, 'Eckdaten', 'Speichern');
        await beendeApp(tester);
      });

      testWidgets('„Ergebnis laut Abrechnung“ mit der Summe als Vorschlag', (tester) async {
        await starte(tester, (db) async {
          await ladeVierAbrechnungen(db);
          await db.into(db.jahre).insert(JahreCompanion(
                jahr: const Value(2026),
                einnahmen: const Value(61200),
                ausgaben: const Value(49500),
                gesamtvermoegen: const Value(84500),
                schulden: const Value(11320.15),
                nebenkostenVorlaeufig: const Value(true),
                abgeschlossenAm: Value(tag(2027, 2, 14)),
              ));
        });
        unawaited(zeigeJahresblatt(tester.element(find.byType(AppShell)), 2026));
        await tippe(tester, find.text('Nebenkosten: Ergebnis laut Abrechnung eintragen …'));
        expect(find.textContaining('Summe aus 2 Abrechnungen'), findsOneWidget);
        await erreichbar(tester, find.widgetWithText(TextButton, 'Übernehmen'), 'Übernehmen');
        await erreichbar(tester, find.text('Speichern'), 'Speichern');
        expect(tester.takeException(), isNull);
        _nichtsGekuerzt(find.byType(ErgebnisDialog), 'Ergebnis laut Abrechnung');
        await beendeApp(tester);
      });

      testWidgets('die Rückfragen zu Steuerbelegen beim Löschen und beim Anlegen',
          (tester) async {
        final db = await starte(tester, (db) async {
          await ladeMietwohnung(db);
          // Die berichtigte Abrechnung zählt mit denselben Beträgen.
          await trageAbrechnungEin(
            db, 2,
            wohnung: 1, jahr: 2025, berichtigt: 1, handwerker: 100, zugang: tag(2027, 3, 2),
          );
          await NebenkostenRepository(db).halteParagraf35aFest(
            eckdatenId: 1,
            steuerjahr: 2026,
            am: tag(2027, 3, 1),
            betraege: const [
              (art: Paragraf35a.haushaltsnah, betrag: 314),
              (art: Paragraf35a.handwerker, betrag: 64.04),
            ],
          );
        });
        await oeffne(tester, (context, ref) => zeigeAbrechnungLoeschen(context, ref, 1));
        expect(find.text('Abrechnung löschen?'), findsOneWidget);
        expect(find.textContaining('für „$_name“'), findsOneWidget);
        expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
        await dialog(tester, 'Abrechnung löschen', 'Löschen');

        // Ohne die Abrechnungen bleiben ihre Belege übrig.
        for (final id in [2, 1]) {
          await schreibe(tester, () => NebenkostenRepository(db).loescheAbrechnung(id));
        }
        await oeffne(
          tester,
          (context, ref) => zeigeNeueAbrechnung(
            context, ref,
            wohnungId: 1, von: tag(2025, 1, 1), bis: tag(2025, 12, 31),
          ),
        );
        await tippe(tester, find.text('Anlegen').last);
        expect(find.text('Steuerbelege gefunden'), findsOneWidget);
        await dialog(tester, 'Steuerbelege gefunden', 'Weiter', zurueck: 'Zurück', darunter: 1);
        await tippe(tester, find.text('Abbrechen').last);
        await beendeApp(tester);
      });

      for (final hausgeld in [false, true]) {
        testWidgets(
            'Löschen neben einer Berichtigung ohne Tag, ${hausgeld ? 'Hausgeld' : 'Miete'}',
            (tester) async {
          await starte(tester, (db) async {
            await trageAbrechnungEin(
              db, 1,
              wohnung: 1, jahr: 2025, art: hausgeld ? 'hausgeld' : 'beides', handwerker: 100,
              zugang: tag(2026, 10, 15), beschluss: tag(2026, 10, 15),
            );
            final repo = NebenkostenRepository(db);
            await repo.legeBerichtigungAn(1);
            await repo.halteParagraf35aFest(
              eckdatenId: 1,
              steuerjahr: 2026,
              am: tag(2027, 3, 1),
              betraege: [
                if (hausgeld) (art: Paragraf35a.haushaltsnah, betrag: 314),
                (art: Paragraf35a.handwerker, betrag: 100),
              ],
            );
          });
          await oeffne(tester, (context, ref) => zeigeAbrechnungLoeschen(context, ref, 1));
          expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
          final satz = find.textContaining(
            'später „${hausgeld ? 'Beschluss am' : 'Abrechnung erhalten am'}“ eingetragen',
          );
          expect(satz, findsOneWidget);
          for (final ziel in [satz, find.byType(Checkbox), find.text('Abbrechen')]) {
            await erreichbar(tester, ziel, 'Löschen neben einer Berichtigung');
          }
          await dialog(tester, 'Löschen neben einer Berichtigung', 'Löschen');
          await beendeApp(tester);
        });
      }

      testWidgets('eigenes Haus ohne Kostenarten: Eckdaten mit dem Ergebnis', (tester) async {
        final db = await starte(tester, ladeHauskosten);
        await schreibe(tester, () => db.delete(db.nebenkostenpositionen).go());
        await tippe(tester, find.text('Eckdaten ändern'));
        for (final wahl in [
          'Nachzahlung', 'Guthaben', 'Ausgeglichen', 'Noch nicht bekannt',
        ]) {
          final knopf = find.descendant(of: find.byType(Dialog), matching: find.text(wahl));
          await erreichbar(tester, knopf, wahl);
        }
        for (final knopf in ['Abrechnung löschen …', 'Abbrechen']) {
          await erreichbar(tester, find.text(knopf), knopf);
        }
        await dialog(tester, 'Eckdaten ohne Kostenarten', 'Speichern');
        await beendeApp(tester);
      });

      testWidgets('die Rückfragen beim Ändern, Beenden und Löschen einer Wohnung',
          (tester) async {
        final db = await starte(tester, (db) async {
          await ladeMietwohnung(db);
          await db.update(db.objekte).write(const ObjekteCompanion(hauptwohnung: Value(true)));
          await NebenkostenRepository(db).halteParagraf35aFest(
            eckdatenId: 1,
            steuerjahr: 2026,
            am: tag(2027, 3, 1),
            betraege: const [(art: Paragraf35a.haushaltsnah, betrag: 314)],
          );
        }, zweite: '$_name, zweite Etage');
        Wohnung erste(WidgetRef ref) =>
            ref.read(wohnungenProvider).requireValue.singleWhere((w) => w.name == _name);

        await oeffne(tester, (context, ref) => zeigeWohnung(context, ref, bisher: erste(ref)));
        await tester.enterText(wohnungsfeld('Wohnfläche'), '80');
        await tippe(tester, find.text('Speichern').last);
        expect(find.text('Auch für die Abrechnung übernehmen?'), findsOneWidget);
        expect(find.textContaining('Schon festgehaltene'), findsOneWidget);
        await dialog(tester, 'Auch für die Abrechnung', 'Speichern', darunter: 1);
        await tippe(tester, find.text('Abbrechen').last);

        await oeffne(tester, (context, ref) => zeigeWohnungBeenden(context, ref, erste(ref)));
        expect(find.text('Wo wohnt ihr jetzt hauptsächlich?'), findsOneWidget);
        await dialog(tester, 'Wohnung beenden', 'Beenden');

        // Löschen lässt sich nur eine Wohnung, an der nichts eingetragen ist.
        await schreibe(
          tester,
          () => NebenkostenRepository(db).loescheAbrechnung(1, belegeMitloeschen: true),
        );
        await oeffne(tester, (context, ref) => zeigeWohnungLoeschen(context, ref, erste(ref)));
        expect(find.text('Wo wohnt ihr jetzt hauptsächlich?'), findsOneWidget);
        await dialog(tester, 'Wohnung löschen', 'Löschen');
        await beendeApp(tester);
      });
    });
  }
}
