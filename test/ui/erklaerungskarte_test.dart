// Die Karte „Steuererklärung JJJJ“: ihre Texte und Handlungen je Lage und die
// Karte im Modul Steuer.
import 'dart:async';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:finanzplanung/app/benachrichtigungsdienst.dart' show uhrProvider;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/steuer/abgabe.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/ui/dashboard/dashboard_anbieter.dart';
import 'package:finanzplanung/ui/steuer/erklaerungen_anbieter.dart';
import 'package:finanzplanung/ui/steuer/erklaerungskarte.dart';
import 'package:finanzplanung/ui/steuer/steuer_dialoge.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'bescheid_daten.dart' show bescheidAusfuellen;
import 'steuermodul.dart';
import 'steuerumgebung.dart';
import 'test_app.dart' show tooltipMit, vorgeleseneTooltips;

typedef Daten = Future<void> Function(Steuerumgebung u);

const _aktion = Erklaerungsaktion.values;
final _offen = tag(2027, 3, 12);
final _tagDerFrist = tag(2027, 8, 2);
final _danach = tag(2027, 8, 3);

SteuererklaerungenCompanion _abgabe({
  DateTime? am,
  double? schaetzung,
  bool vorlaeufig = false,
  bool? beratung,
}) =>
    SteuererklaerungenCompanion(
      abgegebenAm: Value(am ?? tag(2027, 3, 12)),
      beratung: Value(beratung),
      schaetzungAm: Value(schaetzung == null ? null : tag(2027, 3, 12)),
      schaetzungErgebnis: Value(schaetzung),
      schaetzungZve: Value(schaetzung == null ? null : 30000),
      schaetzungEinkommensteuer: Value(schaetzung == null ? null : 5000),
      schaetzungSoli: Value(schaetzung == null ? null : 0),
      schaetzungKirchensteuer: Value(schaetzung == null ? null : 0),
      schaetzungAbgeltungsteuer: Value(schaetzung == null ? null : 0),
      schaetzungBereitsGezahlt: Value(schaetzung == null ? null : 6000),
      schaetzungVorlaeufig: Value(schaetzung == null ? null : vorlaeufig),
    );

SteuererklaerungenCompanion _mitBescheid(
  double ergebnis, {
  SteuererklaerungenCompanion abgabe = const SteuererklaerungenCompanion(),
  DateTime? zahlbarBis,
}) =>
    abgabe.copyWith(
      bescheidVom: Value(tag(2027, 5, 5)),
      bescheidErgebnis: Value(ergebnis),
      zahlbarBis: Value(zahlbarBis),
    );

final _keine = SteuererklaerungenCompanion(keineErklaerungAm: Value(tag(2028, 1, 14)));

/// Lohn für Markus (und bei [beide] für Petra) unter dieser Form.
Daten _mitLohn(Steuerform form, {bool beide = false, int jahr = 2026, Daten? dazu}) => (u) async {
      await u.einstellungForm(form);
      await u.namen();
      await u.lohn(jahr, p1);
      if (beide) await u.lohn(jahr, p2, brutto: 30000, steuer: 3000);
      await dazu?.call(u);
    };

/// Eine gemeinsame Erklärung mit zwei Löhnen und den Steuerklassen.
Daten _klassen(String? erste, String? zweite, {Daten? dazu}) =>
    _mitLohn(Steuerform.zusammen, beide: true, dazu: (u) async {
      await u.steuerperson(2026, p1, SteuerpersonenCompanion(steuerklasse: Value(erste)));
      await u.steuerperson(2026, p2, SteuerpersonenCompanion(steuerklasse: Value(zweite)));
      await dazu?.call(u);
    });

Future<Erklaerungsjahr> _jahr(Daten daten, {DateTime? stichtag, int jahr = 2026}) async {
  final u = Steuerumgebung();
  addTearDown(u.schliesse);
  await u.vorbereiten();
  await daten(u);
  final am = stichtag ?? _offen;
  u.starte(
    stichtag: am,
    dazu: [uhrProvider.overrideWithValue(() => DateTime(am.year, am.month, am.day, 8))],
  );
  return u.wert(erklaerungsjahrProvider(jahr));
}

Future<Erklaerungslage> _lage(Daten daten, {DateTime? stichtag, int jahr = 2026}) async =>
    (await _jahr(daten, stichtag: stichtag, jahr: jahr)).lagen.first;

Future<void> _taste(WidgetTester tester, LogicalKeyboardKey taste) async {
  await tester.sendKeyEvent(taste);
  await tester.pumpAndSettle();
}

/// Text oder Tooltip des Knopfs mit dem Fokus.
String? _fokus() {
  final context = FocusManager.instance.primaryFocus!.context!;
  final tooltip = context.findAncestorWidgetOfExactType<IconButton>()?.tooltip;
  if (tooltip != null) return tooltip;
  String? text;
  void suche(Element e) {
    if (e.widget case Text(:final data?)) text ??= data;
    if (text == null) e.visitChildren(suche);
  }

  (context as Element).visitChildren(suche);
  return text;
}

void main() {
  // Manche Tests vergleichen Lagen aus mehreren Datenbanken im Speicher.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('Offene Erklärung', () {
    test('ohne erkannten Grund: vier Jahre Zeit', () async {
      final l = await _lage(_mitLohn(Steuerform.allein));
      expect(erklaerungschip(l, _offen), (StatusTyp.info, 'Offen'));
      expect(
        standzeile(l, _offen),
        'Abgabe bis 31.12.2030 · Kein Pflichtgrund erkannt – Abgabe freiwillig',
      );
      final betrag = l.schaetzung.erstattung;
      expect(betrag, lessThan(0));
      expect(ergebniszeile(l), (text: 'Geschätzt: Nachzahlung ${euro(-betrag)}', betont: true));
      expect(vergleichszeile(l), isNull);
      expect(grundzeile(l), isNull);
      expect(ohneSteuerklasse(l), isNull);
      expect(vorlaeufigerLohn(l), isFalse);
      // Danach ist nichts versäumt.
      expect(erklaerungschip(l, tag(2030, 12, 31)), (StatusTyp.info, 'Offen'));
      expect(erklaerungschip(l, tag(2031, 1, 1)), (StatusTyp.neutral, 'Frist abgelaufen'));
    });

    test('Nachzahlung und 0 € in der Schätzung', () async {
      Future<String> text(double steuer) async {
        final l = await _lage((u) async {
          await u.einstellungForm(Steuerform.allein);
          await u.lohn(2026, p1, steuer: steuer);
        });
        return ergebniszeile(l)!.text;
      }

      final genau = (await _lage(_mitLohn(Steuerform.allein))).schaetzung.steuerGesamt;
      expect(await text(genau), 'Geschätzt: weder Erstattung noch Nachzahlung');
      expect(await text(genau - 120), 'Geschätzt: Nachzahlung ${euro(120)}');
      expect(await text(genau + 812.4), 'Geschätzt: Erstattung ${euro(812.4)}');
    });

    test('Pflicht: Frist am Tag selbst noch offen, danach abgelaufen', () async {
      final l = await _lage(_klassen('III', 'V'));
      final grund = 'Pflichtabgabe: ${Pflichtgrund.steuerklassen.text}';
      expect(erklaerungschip(l, _offen), (StatusTyp.warnung, 'Offen'));
      expect(standzeile(l, _offen), 'Abgabe bis 02.08.2027 · $grund');
      expect(erklaerungschip(l, _tagDerFrist), (StatusTyp.warnung, 'Offen'));
      expect(standzeile(l, _tagDerFrist), 'Abgabe bis heute, 02.08.2027 · $grund');
      expect(erklaerungschip(l, _danach), (StatusTyp.kritisch, 'Frist abgelaufen'));
      expect(standzeile(l, _danach), 'Die Frist war am 02.08.2027 · $grund');
    });

    test('von mehreren Gründen steht der erste da, die übrigen als Zahl', () async {
      final l = await _lage(_klassen('III', 'V', dazu: (u) async {
        await (u.db.update(u.db.steuerpersonen)
              ..where((p) => p.person.equals(p1.bezeichnung)))
            .write(const SteuerpersonenCompanion(
          lohnersatz: Value(500),
          mehrereArbeitgeber: Value(true),
        ));
      }));
      expect(
        standzeile(l, _offen),
        'Abgabe bis 02.08.2027 · Pflichtabgabe: ${Pflichtgrund.lohnersatz.text} und 2 weitere '
        'Gründe',
      );
    });

    test('mit Beratung, mit eigener Frist und von Hand freiwillig', () async {
      Future<String> zeile(SteuererklaerungenCompanion e) async => standzeile(
            await _lage(_klassen('III', 'V', dazu: (u) => u.erklaerung(2026, gemeinsam, e))),
            _offen,
          );
      final grund = 'Pflichtabgabe: ${Pflichtgrund.steuerklassen.text}';
      expect(
        await zeile(const SteuererklaerungenCompanion(beratung: Value(true))),
        'Abgabe bis 29.02.2028 (mit Beratung) · $grund',
      );
      expect(
        await zeile(SteuererklaerungenCompanion(fristAbweichend: Value(tag(2027, 9, 30)))),
        'Abgabe bis 30.09.2027 (von dir eingetragen) · $grund',
      );
      expect(
        await zeile(const SteuererklaerungenCompanion(abgabepflicht: Value('freiwillig'))),
        'Abgabe bis 31.12.2030 · freiwillig (von dir festgelegt)',
      );
      expect(
        await zeile(const SteuererklaerungenCompanion(abgabepflicht: Value('pflicht'))),
        'Abgabe bis 02.08.2027 · Pflichtabgabe: ${Pflichtgrund.vonHand.text} und 1 weiterer Grund',
      );
    });

    test('Pflicht möglich: Steuerklasse fehlt, der Knopf gilt der ersten Person ohne', () async {
      final ohne = await _lage(_klassen(null, null));
      expect(erklaerungschip(ohne, _offen), (StatusTyp.warnung, 'Bitte prüfen'));
      expect(erklaerungschip(ohne, _danach), (StatusTyp.kritisch, 'Frist abgelaufen'));
      expect(
        standzeile(ohne, _offen),
        'Abgabe bis 02.08.2027 · Abgabepflicht möglich – bitte prüfen: Steuerklasse fehlt',
      );
      expect(ohneSteuerklasse(ohne), p1);
      expect(ohneSteuerklasse(await _lage(_klassen('IV', null))), p2);
      expect(ohneSteuerklasse(await _lage(_klassen(null, 'IV'))), p1);
      expect(ohneSteuerklasse(await _lage(_klassen('IV', 'IV'))), isNull);
    });

    test('vorläufiger Lohn bekommt einen zweiten Chip, nach der Abgabe nicht mehr', () async {
      Daten daten([SteuererklaerungenCompanion? e]) => (u) async {
            await u.einstellungForm(Steuerform.allein);
            await u.lohn(2026, p1, vorlaeufig: true);
            if (e != null) await u.erklaerung(2026, gemeinsam, e);
          };
      expect(vorlaeufigerLohn(await _lage(daten())), isTrue);
      final abgegeben = await _lage(daten(_abgabe(schaetzung: 812.4, vorlaeufig: true)));
      expect(vorlaeufigerLohn(abgegeben), isFalse);
      expect(ergebniszeile(abgegeben), (
        text: 'Schätzung bei Abgabe: Erstattung ${euro(812.4)} · mit vorläufigem Lohn',
        betont: true,
      ));
    });

    test('Handlungen: Abgabe voran, der Rest im Menü', () async {
      final l = await _lage(_mitLohn(Steuerform.allein));
      final a = erklaerungsaktionen(l);
      expect(a.haupt!.text(2026), 'Abgabe eintragen …');
      expect([for (final m in a.menue) m.text(2026)], [
        'Bescheid eintragen …',
        'Frist und Abgabepflicht …',
        'Keine Erklärung für 2026 …',
      ]);
    });
  });

  group('Ohne Angaben', () {
    test('ein Jahr ohne Lohn und Renten nennt weder Frist noch Schätzung', () async {
      for (final form in [Steuerform.allein, Steuerform.zusammen, Steuerform.einzeln]) {
        final j = await _jahr((u) => u.einstellungForm(form));
        for (final l in j.lagen) {
          // Auch bei „einzeln“: Die nur vorsorglich angenommene Pflicht wirkt hier nicht.
          expect(erklaerungschip(l, _danach), (StatusTyp.neutral, 'Noch ohne Angaben'));
          expect(
            standzeile(l, _danach),
            'Noch ohne Arbeitslohn und Renten – trag sie in ihren Bereichen ein.',
          );
          expect(ergebniszeile(l), isNull);
          final a = erklaerungsaktionen(l);
          expect(a.haupt, isNull);
          expect(a.menue, [
            Erklaerungsaktion.abgabeEintragen,
            Erklaerungsaktion.bescheidEintragen,
            Erklaerungsaktion.fristUndPflicht,
            Erklaerungsaktion.keineErklaerung,
          ]);
        }
        expect(kartenzusatz(j.lagen), isNull);
        expect(fusssaetze(j.lagen, _offen), isEmpty);
      }
    });

    test('ohne Eigenes und ohne Pflicht zählt sie nicht und nennt keine Frist', () async {
      final j = await _jahr(_mitLohn(Steuerform.unverheiratet, dazu: (u) async {
        await u.beleg(tag(2026, 4, 1), 1200);
      }));
      final petra = j.lagen.last;
      expect(erklaerungschip(petra, _offen), (StatusTyp.neutral, 'Ohne eigene Angaben'));
      expect(
        standzeile(petra, _offen),
        'Für Petra ist nichts Eigenes eingetragen. Diese Erklärung zählt in der Schätzung nicht '
        'mit.',
      );
      expect(ergebniszeile(petra), isNull);
      expect(
        verfallzeile(petra),
        'Diese Hälfte der gemeinsamen Belege fällt weg: ${euro(600)}',
      );
      expect(verfallzeile(j.lagen.first), isNull);
      expect(erklaerungsaktionen(petra).haupt, isNull);
      expect(kartenzusatz(j.lagen), isNull);
      // Markus ist noch offen, der Vorbehalt bleibt also.
      expect(fusssaetze(j.lagen, _offen), [hinweisKeinGrund]);
    });

    test('trotz Pflicht zählt sie nicht mit, zeigt aber Frist und Grund', () async {
      final einzeln = (await _jahr(_mitLohn(Steuerform.einzeln))).lagen.last;
      final vonHand = (await _jahr(_mitLohn(
        Steuerform.unverheiratet,
        dazu: (u) => u.erklaerung(
          2026,
          p2,
          const SteuererklaerungenCompanion(abgabepflicht: Value('pflicht')),
        ),
      )))
          .lagen
          .last;
      for (final (l, grund) in [
        (einzeln, Pflichtgrund.einzelveranlagung),
        (vonHand, Pflichtgrund.vonHand),
      ]) {
        expect(erklaerungschip(l, _offen), (StatusTyp.warnung, 'Offen'));
        expect(standzeile(l, _offen), 'Abgabe bis 02.08.2027 · Pflichtabgabe: ${grund.text}');
        expect(ergebniszeile(l), (
          text: 'Für Petra ist nichts Eigenes eingetragen, in der Schätzung zählt diese '
              'Erklärung nicht mit.',
          betont: false,
        ));
        expect(verfallzeile(l), isNull);
        expect(erklaerungsaktionen(l).haupt, Erklaerungsaktion.abgabeEintragen);
      }
    });
  });

  group('Abgegeben', () {
    test('nennt Tag und die festgehaltene Schätzung', () async {
      Future<Erklaerungslage> l(SteuererklaerungenCompanion e) =>
          _lage(_mitLohn(Steuerform.allein, dazu: (u) => u.erklaerung(2026, gemeinsam, e)));
      final abgegeben = await l(_abgabe(schaetzung: -120));
      expect(erklaerungschip(abgegeben, _danach), (StatusTyp.positiv, 'Abgegeben'));
      expect(standzeile(abgegeben, _danach), 'Abgegeben am 12.03.2027');
      expect(
        ergebniszeile(abgegeben)!.text,
        'Schätzung bei Abgabe: Nachzahlung ${euro(120)}',
      );
      expect(
        standzeile(await l(_abgabe(beratung: true)), _offen),
        'Abgegeben am 12.03.2027 · mit Beratung',
      );
      expect(
        ergebniszeile(await l(_abgabe(schaetzung: 0)))!.text,
        'Schätzung bei Abgabe: weder Erstattung noch Nachzahlung',
      );
      final a = erklaerungsaktionen(abgegeben);
      expect(a.haupt, Erklaerungsaktion.bescheidEintragen);
      expect(
        [for (final m in a.menue) m.text(2026)],
        ['Abgabe bearbeiten …', 'Abgabe zurücknehmen …'],
      );
    });

    test('ohne festgehaltene Schätzung ist von keinem Haken die Rede', () async {
      final j = await _jahr(_mitLohn(
        Steuerform.unverheiratet,
        dazu: (u) => u.erklaerung(2026, p2, _abgabe()),
      ));
      expect(j.lagen.last.zaehlt, isFalse);
      expect(ergebniszeile(j.lagen.last), (
        text: 'Zu dieser Erklärung ist keine Schätzung festgehalten.',
        betont: false,
      ));
    });

    test('ein früherer Haken gilt als Abgabe ohne Schätzung', () async {
      final l = await _lage(
        _mitLohn(Steuerform.allein, dazu: (u) => u.haken(2026, tag(2027, 7, 20))),
        stichtag: _danach,
      );
      expect(erklaerungschip(l, _danach), (StatusTyp.positiv, 'Abgegeben'));
      expect(standzeile(l, _danach), 'In der Terminliste abgehakt am 20.07.2027');
      expect(
        ergebniszeile(l),
        (text: 'Beim Abhaken wurde keine Schätzung festgehalten.', betont: false),
      );
      expect(erklaerungsaktionen(l).haupt, Erklaerungsaktion.bescheidEintragen);
    });
  });

  group('Bescheid', () {
    Future<Erklaerungslage> mit(SteuererklaerungenCompanion e, {DateTime? stichtag}) => _lage(
          _mitLohn(Steuerform.allein, dazu: (u) => u.erklaerung(2026, gemeinsam, e)),
          stichtag: stichtag ?? tag(2027, 5, 20),
        );
    final mai = tag(2027, 5, 20);

    test('Erstattung mit Vergleich auf den Cent', () async {
      final l = await mit(_mitBescheid(790, abgabe: _abgabe(schaetzung: 812.4)));
      expect(erklaerungschip(l, mai), (StatusTyp.positiv, 'Bescheid da'));
      expect(
        standzeile(l, mai),
        'Bescheid vom 05.05.2027 · Einspruch voraussichtlich bis 10.06.2027',
      );
      expect(
        ergebniszeile(l),
        (text: 'Erstattung laut Bescheid: ${euro(790)}', betont: true),
      );
      expect(
        vergleichszeile(l),
        'Schätzung bei Abgabe ${euroMitVorzeichen(812.4)} · Bescheid ${euroMitVorzeichen(790)} · '
        'Abweichung ${euroMitVorzeichen(-22.4)}',
      );
      final a = erklaerungsaktionen(l);
      expect(a.haupt!.text(2026), 'Bescheid bearbeiten …');
      expect(
        [for (final m in a.menue) m.text(2026)],
        ['Abgabe bearbeiten …', 'Bescheid entfernen …'],
      );
      expect(fusssaetze([l], tag(2027, 6, 10)), [hinweisEinspruchGeschaetzt]);
      // Nach dem letzten Tag steht weder die Frist noch der Vorbehalt dazu da.
      expect(standzeile(l, tag(2027, 6, 11)), 'Bescheid vom 05.05.2027');
      expect(fusssaetze([l], tag(2027, 6, 11)), isEmpty);
    });

    test('Nachzahlung mit berechnetem und mit eingetragenem Zahltag', () async {
      final berechnet = await mit(_mitBescheid(-120, abgabe: _abgabe(schaetzung: 50)));
      expect(
        standzeile(berechnet, mai),
        'Bescheid vom 05.05.2027 · Einspruch voraussichtlich bis 10.06.2027 · voraussichtlich '
        'zahlbar bis 10.06.2027',
      );
      expect(ergebniszeile(berechnet)!.text, 'Nachzahlung laut Bescheid: ${euro(120)}');
      expect(vergleichszeile(berechnet), endsWith('Abweichung ${euroMitVorzeichen(-170)}'));
      final eingetragen = await mit(_mitBescheid(-120, zahlbarBis: tag(2027, 6, 14)));
      expect(standzeile(eingetragen, mai), endsWith(' · zahlbar bis 14.06.2027'));
      // Zwischen beiden Tagen bleibt nur der Zahltag.
      expect(
        standzeile(eingetragen, tag(2027, 6, 11)),
        'Bescheid vom 05.05.2027 · zahlbar bis 14.06.2027',
      );
      expect(standzeile(eingetragen, tag(2027, 6, 14)), endsWith(' · zahlbar bis 14.06.2027'));
      // Vorbei: Was danach gilt, sagt die Terminliste.
      expect(standzeile(eingetragen, tag(2027, 6, 15)), 'Bescheid vom 05.05.2027');
    });

    test('deckt ein einmaliger Posten die Nachzahlung, fehlt der Zahltag', () async {
      final l = await _lage(
        _mitLohn(Steuerform.allein, dazu: (u) async {
          final id = await u.db.into(u.db.abrechnungen).insert(AbrechnungenCompanion.insert(
                name: 'Steuernachzahlung 2026',
                betrag: -120,
                faelligAm: Value(tag(2027, 6, 10)),
              ));
          await u.bescheid(2026, gemeinsam, -120, postenId: id);
        }),
        stichtag: mai,
      );
      expect(l.postenDeckt, isTrue);
      expect(standzeile(l, mai), isNot(contains('zahlbar')));
    });

    test('0 €, gleich viel und ohne Schätzung', () async {
      final null0 = await mit(_mitBescheid(0));
      expect(ergebniszeile(null0)!.text, 'Laut Bescheid weder Erstattung noch Nachzahlung');
      expect(vergleichszeile(null0), isNull);
      // Ohne Abgabe gibt es auch nichts zu bearbeiten.
      expect(erklaerungsaktionen(null0).menue, [Erklaerungsaktion.bescheidEntfernen]);
      final gleich = await mit(_mitBescheid(790, abgabe: _abgabe(schaetzung: 790)));
      expect(vergleichszeile(gleich), endsWith(' · keine Abweichung'));
    });

    test('auch bei einem sehr großen Bescheid stimmt die Abweichung', () async {
      final l = await mit(_mitBescheid(1e17, abgabe: _abgabe(schaetzung: 1e16)));
      expect(vergleichszeile(l), endsWith('Abweichung ${euroMitVorzeichen(9e16)}'));
      final gleich = await mit(_mitBescheid(1e17, abgabe: _abgabe(schaetzung: 1e17)));
      expect(vergleichszeile(gleich), endsWith(' · keine Abweichung'));
      final anders = await mit(_mitBescheid(3e17, abgabe: _abgabe(schaetzung: 2e17)));
      expect(vergleichszeile(anders), endsWith('Abweichung ${euroMitVorzeichen(1e17)}'));
    });

    test('Vergleich mit dem Jahresabschluss, wenn bei der Abgabe nichts festgehalten ist',
        () async {
      final l = await _lage(
        _mitLohn(Steuerform.allein, dazu: (u) async {
          await u.archivjahr(2026, steuer: 790, vorlaeufig: false, schaetzung: 812.4);
          await u.bescheid(2026, gemeinsam, 790);
        }),
        stichtag: mai,
      );
      expect(
        vergleichszeile(l),
        'Schätzung beim Jahresabschluss ${euroMitVorzeichen(812.4)} · Bescheid '
        '${euroMitVorzeichen(790)} · Abweichung ${euroMitVorzeichen(-22.4)}',
      );
    });
  });

  group('Vorauszahlungen', () {
    /// Petra hat keinen eigenen Lohn, gemeinsam ist [gemeinsame] bezahlt.
    Daten ohnePetra(
      Steuerform form, {
      double gemeinsame = 6000,
      int offene = 0,
      bool freiwillig = false,
    }) =>
        _mitLohn(form, dazu: (u) async {
          if (gemeinsame > 0) {
            await u.rate(
              tag(2026, 3, 10),
              wer: gemeinsam,
              einkommensteuer: gemeinsame,
              soli: 0,
              kirchensteuer: 0,
              bezahltAm: tag(2026, 3, 10),
            );
          }
          for (var i = 0; i < offene; i++) {
            await u.rate(tag(2026, 6 + 3 * i, 10), wer: p2);
          }
          if (freiwillig) {
            await u.erklaerung(
              2026,
              p2,
              const SteuererklaerungenCompanion(abgabepflicht: Value('freiwillig')),
            );
          }
        });

    test('der Teil der gemeinsamen, der wegfällt', () async {
      final j = await _jahr(ohnePetra(Steuerform.einzeln));
      final petra = j.lagen.last;
      // Markus fehlen nach dem Lohnabzug noch 811,00 € bis zu seiner Steuer; vom
      // Rest der 6.000,00 € käme Petra die Hälfte zu.
      expect(
        ratenverfallzeile(petra),
        'Dieser Teil der gemeinsamen Vorauszahlungen fällt weg: ${euro(2594.5)}',
      );
      // Ohne gemeinsame Belege fehlt deren Zeile; Markus zählt mit.
      expect(verfallzeile(petra), isNull);
      expect(ratenverfallzeile(j.lagen.first), isNull);

      final ohne = await _jahr(ohnePetra(Steuerform.einzeln, gemeinsame: 0));
      expect(ratenverfallzeile(ohne.lagen.last), isNull);
    });

    test('nach der Abgabe fällt nichts mehr weg', () async {
      final j = await _jahr((u) async {
        await ohnePetra(Steuerform.einzeln)(u);
        await u.erklaerung(2026, p2, _abgabe());
      });
      expect(ratenverfallzeile(j.lagen.last), isNull);
    });

    test('warum Petra nicht zählt, wenn eigene Raten noch offen sind', () async {
      for (final (offene, anfang) in [
        (1, 'Für Petra zählt noch nichts Eigenes: Eine eigene Rate ist nicht als bezahlt '
            'eingetragen.'),
        (2, 'Für Petra zählt noch nichts Eigenes: 2 eigene Raten sind nicht als bezahlt '
            'eingetragen.'),
      ]) {
        final pflicht = (await _jahr(ohnePetra(Steuerform.einzeln, offene: offene))).lagen.last;
        expect(erklaerungschip(pflicht, _offen), (StatusTyp.warnung, 'Offen'));
        expect(ergebniszeile(pflicht), (
          text: '$anfang In der Schätzung zählt diese Erklärung nicht mit.',
          betont: false,
        ));
        final frei = (await _jahr(
          ohnePetra(Steuerform.einzeln, offene: offene, freiwillig: true),
        ))
            .lagen
            .last;
        expect(erklaerungschip(frei, _offen), (StatusTyp.neutral, 'Ohne eigene Angaben'));
        expect(
          standzeile(frei, _offen),
          '$anfang Diese Erklärung zählt in der Schätzung nicht mit.',
        );
        expect(ergebniszeile(frei), isNull);
      }
    });

    test('nur gemeinsame Raten ändern an den Sätzen nichts', () async {
      final petra = (await _jahr(ohnePetra(Steuerform.einzeln))).lagen.last;
      expect(
        ergebniszeile(petra)!.text,
        'Für Petra ist nichts Eigenes eingetragen, in der Schätzung zählt diese Erklärung '
        'nicht mit.',
      );
    });

    test('die festgehaltene gezahlte Steuer weicht von der heutigen ab', () async {
      // Festgehalten sind 6.000,00 €, so viel wie die Lohnsteuer.
      Future<String?> zeile({
        bool rate = true,
        double steuer = 6000,
        bool bescheid = true,
        double? schaetzung = -200,
      }) async {
        final abgabe = _abgabe(schaetzung: schaetzung);
        return ratenabweichungszeile(await _lage(
          (u) async {
            await u.einstellungForm(Steuerform.allein);
            await u.lohn(2026, p1, steuer: steuer);
            if (rate) await u.rate(tag(2026, 12, 10), bezahltAm: tag(2026, 12, 10));
            await u.archivjahr(2026, steuer: -200, vorlaeufig: false, schaetzung: -200);
            await u.erklaerung(
              2026,
              gemeinsam,
              bescheid ? _mitBescheid(-200, abgabe: abgabe) : abgabe,
            );
          },
          stichtag: tag(2027, 5, 20),
        ));
      }

      expect(
        await zeile(),
        'Die festgehaltene Schätzung enthält ${euro(6000)} bereits gezahlte Steuer, nach '
        'heutigem Stand sind es ${euro(6275)}.',
      );
      expect(await zeile(steuer: 5725), isNull, reason: 'gleich viel');
      expect(await zeile(steuer: 5724.99), endsWith('sind es ${euro(5999.99)}.'));
      expect(await zeile(steuer: 5725.01), endsWith('sind es ${euro(6000.01)}.'));
      expect(await zeile(rate: false, steuer: 7000), isNull, reason: 'ohne Rate');
      expect(await zeile(bescheid: false), isNull, reason: 'ohne Bescheid');
      expect(await zeile(schaetzung: null), isNull, reason: 'nichts festgehalten');
    });

    testWidgets('beide Zeilen stehen klein in der Karte', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: tag(2027, 5, 20),
        fenster: kleinesFenster,
        daten: (u) async {
          await ohnePetra(Steuerform.einzeln, offene: 1)(u);
          await u.beleg(tag(2026, 4, 1), 1200);
          await u.erklaerung(2026, p1, _mitBescheid(-200, abgabe: _abgabe(schaetzung: -750)));
        },
      );
      expect(tester.takeException(), isNull);
      final [markus, petra] =
          m.u.container.read(erklaerungsjahrProvider(2026)).requireValue.lagen;
      final texte = m.karte();
      final vergleich = texte.indexOf(vergleichszeile(markus)!);
      expect(
        texte[vergleich + 1],
        'Die festgehaltene Schätzung enthält ${euro(6000)} bereits gezahlte Steuer, nach '
        'heutigem Stand sind es ${euro(9345.5)}.',
      );
      final belege = texte.indexOf(verfallzeile(petra)!);
      expect(texte[belege - 1], ergebniszeile(petra)!.text);
      expect(
        texte[belege + 1],
        'Dieser Teil der gemeinsamen Vorauszahlungen fällt weg: ${euro(2654.5)}',
      );
      for (final satz in [texte[vergleich + 1], texte[belege + 1]]) {
        expect(tester.widget<Text>(find.text(satz)).style!.fontSize, 12);
      }
      expect(m.gekuerzt(find.byType(Erklaerungskarte)), isEmpty);
    });

    testWidgets('eine offene Rate mit beschädigtem Betrag lässt nichts abstürzen',
        (tester) async {
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: tag(2027, 5, 20),
        daten: _mitLohn(
          Steuerform.allein,
          dazu: (u) => u.rate(tag(2026, 12, 10), einkommensteuer: double.infinity),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(m.karte(), contains('Geschätzt: Nachzahlung ${euro(811)}'));
    });
  });

  group('Keine Erklärung', () {
    test('nennt den Tag und lässt sich zurücknehmen', () async {
      final l = await _lage(
        _mitLohn(Steuerform.allein, dazu: (u) => u.erklaerung(2026, gemeinsam, _keine)),
        stichtag: tag(2028, 1, 20),
      );
      expect(erklaerungschip(l, tag(2028, 1, 20)), (StatusTyp.neutral, 'Keine Erklärung'));
      expect(standzeile(l, tag(2028, 1, 20)), 'Am 14.01.2028 festgelegt');
      expect(ergebniszeile(l), isNull);
      expect(grundzeile(l), isNull);
      final a = erklaerungsaktionen(l);
      expect(a.haupt!.text(2026), 'Zurücknehmen');
      expect(a.menue, [Erklaerungsaktion.bescheidEintragen]);
    });

    test('trotz eines Grundes verweist sie ans Finanzamt', () async {
      Future<String?> zeile(Daten daten) async => grundzeile(await _lage(daten));
      Future<void> keine(Steuerumgebung u) => u.erklaerung(2026, gemeinsam, _keine);
      expect(
        await zeile(_klassen('III', 'V', dazu: keine)),
        'Die App sieht einen Grund für eine Abgabepflicht: ${Pflichtgrund.steuerklassen.text}. '
        'Im Zweifel frag beim Finanzamt nach.',
      );
      expect(
        await zeile(_klassen(null, null, dazu: keine)),
        'Die App sieht einen möglichen Grund für eine Abgabepflicht: Steuerklasse fehlt. Im '
        'Zweifel frag beim Finanzamt nach.',
      );
    });
  });

  group('Vor dem ersten Jahr mit Terminen und im Jahresabschluss', () {
    test('ohne Bescheid bleibt nur das Nachtragen, ohne Menü', () async {
      Daten im(int jahr, [Daten? dazu]) => _mitLohn(Steuerform.allein, jahr: jahr, dazu: dazu);
      final faelle = [
        (await _lage(im(2025), jahr: 2025), 'Kein Bescheid eingetragen', hinweisOhneFrist),
        (
          await _lage(
            im(2025, (u) => u.archivjahr(2025, steuer: 300, vorlaeufig: false)),
            jahr: 2025,
          ),
          'Kein Bescheid eingetragen',
          'Im Jahresabschluss 2025 steht schon das endgültige Ergebnis. Den Bescheid kannst du '
              'nachtragen.',
        ),
        (
          await _lage(im(2025, (u) => u.haken(2025, tag(2026, 7, 20))), jahr: 2025),
          'Abgegeben',
          'In der Terminliste abgehakt am 20.07.2026',
        ),
      ];
      for (final (l, chip, zeile) in faelle) {
        expect(erklaerungschip(l, _offen).$2, chip);
        expect(standzeile(l, _offen), zeile);
        final a = erklaerungsaktionen(l);
        expect(a.haupt!.text(2025), 'Bescheid nachtragen …');
        expect(a.menue, isEmpty);
        expect(fusssaetze([l], _offen), isEmpty);
      }
      expect(ergebniszeile(faelle.first.$1), isNull);
    });

    test('mit Bescheid ohne Fristen und ohne Vergleich', () async {
      final l = await _lage(
        _mitLohn(
          Steuerform.allein,
          jahr: 2024,
          dazu: (u) => u.erklaerung(
            2024,
            gemeinsam,
            _mitBescheid(-120, abgabe: _abgabe(schaetzung: 50)),
          ),
        ),
        jahr: 2024,
        stichtag: tag(2027, 5, 6),
      );
      expect(standzeile(l, tag(2027, 5, 6)), 'Bescheid vom 05.05.2027');
      expect(vergleichszeile(l), isNull);
      expect(fusssaetze([l], tag(2027, 5, 6)), isEmpty);
      final a = erklaerungsaktionen(l);
      expect(a.haupt, Erklaerungsaktion.bescheidBearbeiten);
      expect(a.menue, [Erklaerungsaktion.bescheidEntfernen]);
    });

    test('ein endgültiges Jahr im Jahresabschluss drängt zu nichts', () async {
      final l = await _lage(_mitLohn(
        Steuerform.allein,
        dazu: (u) => u.archivjahr(2026, steuer: 300, vorlaeufig: false),
      ));
      expect(erklaerungschip(l, _danach), (StatusTyp.neutral, 'Im Jahresabschluss erledigt'));
      expect(
        standzeile(l, _danach),
        'Im Jahresabschluss 2026 steht schon das endgültige Ergebnis.',
      );
      expect(ergebniszeile(l), isNull);
      expect(erklaerungsaktionen(l).haupt, isNull);
      expect(erklaerungsaktionen(l).menue, hasLength(4));
    });

    test('steht dort „keine Erklärung“, nennt die Karte kein Ergebnis', () async {
      for (final (jahr, danach) in [
        (2026, ''),
        (2025, ' Den Bescheid kannst du nachtragen.'),
      ]) {
        final l = await _lage(
          _mitLohn(
            Steuerform.allein,
            jahr: jahr,
            dazu: (u) => u.archivjahr(jahr, vorlaeufig: false),
          ),
          jahr: jahr,
        );
        expect(l.stand, Erklaerungsstand.keineErklaerung);
        expect(
          standzeile(l, _danach),
          'Im Jahresabschluss $jahr steht „keine Erklärung“.$danach',
        );
      }
    });
  });

  group('Zwei Erklärungen', () {
    Future<String?> zusatz(
      SteuererklaerungenCompanion? erste,
      SteuererklaerungenCompanion? zweite,
    ) async =>
        kartenzusatz((await _jahr(
          _mitLohn(Steuerform.unverheiratet, beide: true, dazu: (u) async {
            if (erste != null) await u.erklaerung(2026, p1, erste);
            if (zweite != null) await u.erklaerung(2026, p2, zweite);
          }),
          stichtag: tag(2027, 5, 20),
        ))
            .lagen);

    test('der Zusatz im Kopf zählt Bescheide vor Abgaben', () async {
      expect(await zusatz(null, null), isNull);
      expect(await zusatz(_abgabe(), null), '1 von 2 abgegeben');
      expect(await zusatz(_abgabe(), _abgabe()), '2 von 2 abgegeben');
      expect(await zusatz(_mitBescheid(100), _abgabe()), '1 von 2 Bescheiden');
      expect(await zusatz(_mitBescheid(100), _mitBescheid(50)), '2 von 2 Bescheiden');
      // Mit nur einer erwarteten sagt „1 von 2“ nichts Richtiges.
      expect(await zusatz(_mitBescheid(100), _keine), isNull);
    });

    test('nach Bescheid und offener Erklärung stehen beide Vorbehalte da', () async {
      final j = await _jahr(
        _mitLohn(
          Steuerform.unverheiratet,
          beide: true,
          dazu: (u) => u.erklaerung(2026, p1, _mitBescheid(100)),
        ),
        stichtag: tag(2027, 5, 20),
      );
      expect(
        fusssaetze(j.lagen, tag(2027, 5, 20)),
        [hinweisKeinGrund, hinweisEinspruchGeschaetzt],
      );
    });
  });

  test('„Auch offen“ nennt jedes andere Jahr einmal und aufsteigend', () async {
    final u = Steuerumgebung();
    addTearDown(u.schliesse);
    await u.vorbereiten();
    await u.einstellungForm(Steuerform.einzeln);
    for (final jahr in [2026, 2027, 2028]) {
      await u.lohn(jahr, p1);
      await u.lohn(jahr, p2);
    }
    u.starte(
      stichtag: tag(2028, 1, 10),
      dazu: [uhrProvider.overrideWithValue(() => DateTime(2028, 1, 10, 8))],
    );
    final offen = (await u.sobald(
      offeneErklaerungenProvider,
      (w) => w.value?.vollstaendig ?? false,
    ))
        .requireValue
        .offen;
    expect(offen, hasLength(6));
    List<OffenesJahr> ohne(int jahr) => auchOffen(
          offen.reversed,
          angezeigt: jahr,
          stichtag: tag(2028, 1, 10),
        );
    expect(ohne(2027), [
      (jahr: 2026, fristAbgelaufen: true),
      (jahr: 2028, fristAbgelaufen: false),
    ]);
    expect(ohne(2026), [
      (jahr: 2027, fristAbgelaufen: false),
      (jahr: 2028, fristAbgelaufen: false),
    ]);
  });

  test('eine freiwillige Frist gilt unter „Auch offen“ nicht als abgelaufen', () async {
    final l = await _lage(_mitLohn(Steuerform.allein));
    expect(
      auchOffen([l], angezeigt: 2031, stichtag: tag(2031, 2, 1)),
      [(jahr: 2026, fristAbgelaufen: false)],
    );
  });

  test('gespeicherte Stände ohne passende Erklärung werden genannt', () {
    String name(Belegperson p) => p == p1 ? 'Markus' : 'Petra';
    Erklaerungsdaten von(Belegperson p) => Erklaerungsdaten(person: p, abgegebenAm: _offen);
    expect(unpassendzeile(2026, const [], name: name), isNull);
    expect(
      unpassendzeile(2026, [von(gemeinsam)], name: name),
      'Für 2026 ist eine gemeinsame Steuererklärung gespeichert, zu der die Angaben unter '
      'Haushalt nicht passen. Hier zählt sie nicht mit.',
    );
    expect(
      unpassendzeile(2026, [von(p2)], name: name),
      startsWith('Für 2026 ist eine eigene Steuererklärung von Petra gespeichert'),
    );
    expect(
      unpassendzeile(2026, [von(p1), von(p2)], name: name),
      'Für 2026 sind eine eigene Steuererklärung von Markus und eine eigene Steuererklärung '
      'von Petra gespeichert, zu denen die Angaben unter Haushalt nicht passen. Hier zählen '
      'sie nicht mit.',
    );
  });

  test('jede Handlung hat einen eigenen Text', () {
    // Eintragen und Nachtragen öffnen denselben Dialog, heißen aber verschieden.
    expect({for (final a in _aktion) a.text(2026)}, hasLength(_aktion.length));
  });

  group('Karte', () {
    testWidgets('steht zwischen Kennzahlen und Hinweisen und zeigt jede Zeile', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(stichtag: _offen, daten: _klassen(null, 'IV'));
      final oben = tester.getRect(find.byType(Erklaerungskarte));
      final l = m.u.container.read(erklaerungsjahrProvider(2026)).requireValue.lagen.single;
      expect(m.karte(), [
        'Steuererklärung 2026',
        'Bitte prüfen',
        'Abgabe eintragen …',
        standzeile(l, _offen),
        ergebniszeile(l)!.text,
        'Steuerklasse eintragen …',
        hinweisKeinGrund,
      ]);
      final band = tester.getRect(find.text('Maßgeblich ist dein Steuerbescheid.'));
      final kennzahl = tester.getRect(find.text('Steuer gesamt').first);
      expect(kennzahl.bottom < oben.top && oben.bottom < band.top, isTrue);

      await m.tippe(find.text('Steuerklasse eintragen …'));
      final dialog = tester.widget<LohnDialog>(find.byType(LohnDialog));
      expect((dialog.name, dialog.steuerjahr), ('Markus', 2026));
      expect(dialog.aufSteuerklasse, isTrue);
    });

    testWidgets('jede Handlung wirkt, und die Karte zeigt den neuen Stand', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(stichtag: tag(2027, 5, 20), daten: (u) async {
        await u.einstellungForm(Steuerform.allein);
        await u.lohn(2026, p1, steuer: 9000);
      });
      Future<void> menue(String text) async {
        await m.tippe(m.inKarte(find.byTooltip('Weitere Aktionen')));
        await m.tippe(find.widgetWithText(MenuItemButton, text));
      }

      Future<void> knopf(String text) => m.tippe(find.widgetWithText(FilledButton, text).last);
      String chip() => m.chips().first.$2;
      expect(chip(), 'Offen');

      await menue('Frist und Abgabepflicht …');
      await m.tippe(find.byType(DropdownButtonFormField<Pflichtwahl>));
      await m.tippe(find.textContaining('Pflicht').last);
      await knopf('Speichern');
      expect(m.karte().join('\n'), contains(Pflichtgrund.vonHand.text));

      await menue('Keine Erklärung für 2026 …');
      await knopf('Keine Erklärung');
      expect(chip(), 'Keine Erklärung');
      expect(m.karte(), contains('Am 20.05.2027 festgelegt'));
      await m.tippe(m.inKarte(find.text('Zurücknehmen')));
      expect(chip(), 'Offen');

      await m.tippe(m.inKarte(find.text('Abgabe eintragen …')));
      await knopf('Abgabe eintragen');
      expect(chip(), 'Abgegeben');
      expect(m.karte(), contains('Abgegeben am 20.05.2027'));

      await menue('Abgabe bearbeiten …');
      await tester.enterText(find.byType(TextFormField).first, '12.03.2027');
      await tester.pumpAndSettle();
      await knopf('Speichern');
      expect(m.karte(), contains('Abgegeben am 12.03.2027'));

      await m.tippe(m.inKarte(find.text('Bescheid eintragen …')));
      await bescheidAusfuellen(tester, vom: '05.05.2027', betrag: '790');
      expect(chip(), 'Bescheid da');
      expect(m.karte(), contains('Erstattung laut Bescheid: ${euro(790)}'));
      expect(m.kennzahl(0).zusatz, 'Schätzung – Bescheid siehe unten');

      await m.tippe(m.inKarte(find.text('Bescheid bearbeiten …')));
      await tester.enterText(find.widgetWithText(TextFormField, 'Betrag'), '800');
      await tester.pumpAndSettle();
      await knopf('Speichern');
      expect(m.karte(), contains('Erstattung laut Bescheid: ${euro(800)}'));

      await menue('Bescheid entfernen …');
      await m.tippe(find.text('Entfernen'));
      expect(chip(), 'Abgegeben');
      await menue('Abgabe zurücknehmen …');
      await m.tippe(find.text('Zurücknehmen').last);
      expect(chip(), 'Offen');
    });

    testWidgets('vor dem ersten Jahr mit Terminen öffnet „Nachtragen“ den Bescheid',
        (tester) async {
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: tag(2027, 5, 20),
        jahr: 2025,
        daten: _mitLohn(Steuerform.allein, jahr: 2025),
      );
      expect(m.inKarte(find.byType(IconButton)), findsNothing);
      await m.tippe(m.inKarte(find.text('Bescheid nachtragen …')));
      await bescheidAusfuellen(tester, vom: '05.05.2026', betrag: '300');
      expect(m.chips(), [(StatusTyp.positiv, 'Bescheid da')]);
      expect(m.karte(), contains('Bescheid vom 05.05.2026'));
    });

    testWidgets('zwei Erklärungen mit Namen, Zusatz und eigenem Vorlesetext', (tester) async {
      final semantik = tester.ensureSemantics();
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: tag(2027, 5, 20),
        daten: _mitLohn(
          Steuerform.unverheiratet,
          beide: true,
          dazu: (u) => u.erklaerung(2026, p1, _mitBescheid(100)),
        ),
      );
      expect(m.karte().take(4), [
        'Steuererklärung 2026',
        '1 von 2 Bescheiden',
        'Markus',
        'Bescheid da',
      ]);
      expect(m.karte(), contains('Petra'));
      expect(m.kennzahl(0).zusatz, 'Summe beider Erklärungen');
      for (final name in ['Markus', 'Petra']) {
        expect(
          tester.getSemantics(find.bySemanticsLabel('Weitere Aktionen für $name')),
          isSemantics(isButton: true, hasTapAction: true),
        );
      }
      semantik.dispose();
    });

    testWidgets('„Auch offen“ wechselt das Steuerjahr', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: tag(2027, 9, 1),
        daten: _klassen('III', 'V', dazu: (u) => u.lohn(2027, p1)),
      );
      expect(m.karte(), containsAllInOrder(['Auch offen:', '2027']));
      expect(m.inKarte(find.byTooltip('Steuerjahr 2027 anzeigen')), findsOneWidget);
      await m.tippe(m.inKarte(find.text('2027')));
      expect(find.text('Steuer 2027'), findsOneWidget);
      expect(m.karte().first, 'Steuererklärung 2027');
      expect(m.karte(), contains('2026 – Frist abgelaufen'));
      await m.tippe(m.inKarte(find.text('2026 – Frist abgelaufen')));
      expect(find.text('Steuer 2026'), findsOneWidget);
    });

    testWidgets('ein Fehler der Liste offener Jahre lässt die Karte stehen', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: tag(2027, 9, 1),
        daten: _mitLohn(Steuerform.allein),
        dazu: [
          offeneErklaerungenProvider
              .overrideWithValue(AsyncError(StateError('kaputt'), StackTrace.empty)),
        ],
      );
      expect(m.chips(), [(StatusTyp.info, 'Offen')]);
      expect(find.text('Auch offen:'), findsNothing);
      expect(find.textContaining('kaputt'), findsNothing);
    });

    testWidgets('lässt sich der Stand nicht lesen, sagt es die Karte', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: _offen,
        daten: _mitLohn(Steuerform.allein),
        dazu: [
          steuererklaerungenProvider.overrideWith((ref) => Stream.error(StateError('kaputt'))),
        ],
      );
      expect(m.karte(), [
        'Steuererklärung 2026',
        'Der Stand der Steuererklärung ließ sich nicht lesen. (Bad state: kaputt)',
      ]);
      // Tabellen und Bänder hängen nicht daran.
      expect(find.text('Steuerberechnung'), findsOneWidget);
      expect(m.baender(), isNotEmpty);
    });

    testWidgets('lädt der Stand noch, stehen Titel und Kreis da, die Bänder schon',
        (tester) async {
      final frei = Completer<void>();
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: _offen,
        daten: _mitLohn(Steuerform.allein),
        ruhe: false,
        dazu: [
          steuererklaerungenProvider.overrideWith(
            (ref) => zurueckgehalten(
              ref.watch(steuererklaerungenRepositoryProvider).beobachte(),
              frei.future,
            ),
          ),
        ],
      );
      expect(m.karte(), ['Steuererklärung 2026']);
      expect(m.inKarte(find.byType(CircularProgressIndicator)), findsOneWidget);
      expect(m.baender(), hasLength(1));
      expect(m.kennzahl(0).zusatz, 'grobe Schätzung');
      frei.complete();
      await tester.pumpAndSettle();
      expect(m.chips(), [(StatusTyp.info, 'Offen')]);
    });

    testWidgets('ein gespeicherter Stand, der nicht zum Haushalt passt, steht als Fehler da',
        (tester) async {
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: _offen,
        daten: _mitLohn(
          Steuerform.allein,
          dazu: (u) => u.erklaerung(2026, p2, _abgabe()),
        ),
      );
      expect(
        m.karte(),
        contains(
          'Für 2026 ist eine eigene Steuererklärung von Petra gespeichert, zu der die Angaben '
          'unter Haushalt nicht passen. Hier zählt sie nicht mit.',
        ),
      );
    });

    testWidgets('über Mitternacht läuft die Frist ab', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(stichtag: _tagDerFrist, daten: _klassen('III', 'V'));
      expect(m.chips(), [(StatusTyp.warnung, 'Offen')]);
      expect(m.karte().join('\n'), contains('Abgabe bis heute, 02.08.2027'));
      await m.neuerTag(_danach);
      expect(m.chips(), [(StatusTyp.kritisch, 'Frist abgelaufen')]);
      expect(m.karte().join('\n'), contains('Die Frist war am 02.08.2027'));
    });

    testWidgets('Tabulator, Pfeiltasten und Escape', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: tag(2027, 9, 1),
        daten: _klassen(null, 'IV', dazu: (u) => u.lohn(2027, p1)),
      );
      Focus.of(tester.element(m.inKarte(find.text('Abgabe eintragen …')))).requestFocus();
      await tester.pumpAndSettle();
      final folge = [_fokus()];
      for (var i = 0; i < 3; i++) {
        await _taste(tester, LogicalKeyboardKey.tab);
        folge.add(_fokus());
      }
      expect(folge, [
        'Abgabe eintragen …',
        'Weitere Aktionen',
        'Steuerklasse eintragen …',
        '2027',
      ]);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await _taste(tester, LogicalKeyboardKey.tab);
      await _taste(tester, LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(_fokus(), 'Weitere Aktionen');
      await _taste(tester, LogicalKeyboardKey.enter);
      expect(find.byType(MenuItemButton), findsNWidgets(3));
      expect(_fokus(), 'Bescheid eintragen …');
      await _taste(tester, LogicalKeyboardKey.arrowDown);
      expect(_fokus(), 'Frist und Abgabepflicht …');
      await _taste(tester, LogicalKeyboardKey.escape);
      expect(find.byType(MenuItemButton), findsNothing);
      expect(_fokus(), 'Weitere Aktionen');

      await _taste(tester, LogicalKeyboardKey.space);
      await _taste(tester, LogicalKeyboardKey.enter);
      expect(find.text('Steuerbescheid 2026 eintragen'), findsOneWidget);
    });

    testWidgets('das Menü steht in jedem Stand rechtsbündig unter seinem Knopf',
        (tester) async {
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: tag(2028, 1, 20),
        fenster: kleinesFenster,
        daten: _mitLohn(Steuerform.allein),
      );
      Future<void> pruefe(String stand) async {
        expect(m.chips().first.$2, stand);
        final knopf = m.inKarte(find.byType(IconButton));
        await m.tippe(knopf);
        final rand = tester.getRect(knopf);
        for (final e in find.byType(MenuItemButton).evaluate()) {
          final eintrag = tester.getRect(find.byWidget(e.widget));
          expect(eintrag.right, moreOrLessEquals(rand.right, epsilon: 1), reason: stand);
          expect(eintrag.top, greaterThanOrEqualTo(rand.bottom - 1), reason: stand);
        }
        await _taste(tester, LogicalKeyboardKey.escape);
      }

      Future<void> setze(SteuererklaerungenCompanion e) async {
        await m.lies(() async {
          await m.db.delete(m.db.steuererklaerungen).go();
        });
        await tester.pumpAndSettle();
        await m.lies(() => m.u.erklaerung(2026, gemeinsam, e));
        await tester.pumpAndSettle();
      }

      await pruefe('Offen');
      await setze(_abgabe());
      await pruefe('Abgegeben');
      await setze(_keine);
      await pruefe('Keine Erklärung');
    });

    testWidgets('eine gehaltene Eingabetaste nimmt nur zurück', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: tag(2028, 1, 20),
        daten: _mitLohn(
          Steuerform.allein,
          dazu: (u) => u.erklaerung(2026, gemeinsam, _keine),
        ),
      );
      Focus.of(tester.element(m.inKarte(find.text('Zurücknehmen')))).requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(m.inKarte(find.text('Abgabe eintragen …')), findsOneWidget);
      for (var i = 0; i < 5; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      expect(find.byType(Dialog), findsNothing);
      // Ein neuer Druck wirkt wieder.
      await _taste(tester, LogicalKeyboardKey.enter);
      expect(find.byType(Dialog), findsOneWidget);
    });

    testWidgets('eine gehaltene Eingabetaste öffnet nach „Keine Erklärung“ nicht das Menü',
        (tester) async {
      final m = Steuermodul(tester);
      await m.starte(stichtag: tag(2028, 1, 20), daten: _mitLohn(Steuerform.allein));
      Future<void> halte() async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        for (var i = 0; i < 10; i++) {
          await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
        }
        await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }

      Focus.of(tester.element(m.inKarte(find.text('Abgabe eintragen …')))).requestFocus();
      await tester.pumpAndSettle();
      await _taste(tester, LogicalKeyboardKey.tab);
      // Auch am Menü selbst wirkt nur der erste Druck: Es geht auf und bleibt offen.
      await halte();
      expect(find.byType(MenuItemButton), findsNWidgets(3));
      expect(find.byType(Dialog), findsNothing);

      await _taste(tester, LogicalKeyboardKey.arrowDown);
      await _taste(tester, LogicalKeyboardKey.arrowDown);
      expect(_fokus(), 'Keine Erklärung für 2026 …');
      await _taste(tester, LogicalKeyboardKey.enter);
      expect(find.text('Keine Erklärung für 2026?'), findsOneWidget);
      for (var i = 0; i < 5 && _fokus() != 'Keine Erklärung'; i++) {
        await _taste(tester, LogicalKeyboardKey.tab);
      }
      expect(_fokus(), 'Keine Erklärung');
      await halte();
      expect(m.chips(), [(StatusTyp.neutral, 'Keine Erklärung')]);
      expect(_fokus(), 'Weitere Aktionen');
      expect(find.byType(Dialog), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(MenuItemButton), findsNothing);

      // Ein neuer Druck wirkt wieder.
      await _taste(tester, LogicalKeyboardKey.enter);
      expect(find.byType(MenuItemButton), findsOneWidget);
    });

    testWidgets('im kleinsten Fenster wird nur ein sehr langer Name gekürzt', (tester) async {
      const lang = 'Petra Theodora Wilhelmine von und zu Musterhausen-Beispielstadt-Neudorf';
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: tag(2027, 9, 1),
        fenster: kleinesFenster,
        daten: (u) async {
          await u.einstellungForm(Steuerform.einzeln);
          await u.person(p2, const PersonenCompanion(name: Value(lang)));
          for (final p in [p1, p2]) {
            await u.lohn(2026, p, vorlaeufig: true);
            await u.lohn(2027, p);
          }
          await u.erklaerung(2026, p1, _mitBescheid(-120, abgabe: _abgabe(schaetzung: 812.4)));
        },
      );
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(Erklaerungskarte)).width, 788);
      expect(m.gekuerzt(find.byType(Erklaerungskarte)), [lang]);
      expect(m.inKarte(tooltipMit(lang)), findsOneWidget);
      // Vorgelesen wird er schon ganz, nicht noch einmal als Tooltip.
      expect(vorgeleseneTooltips(tester), isNot(contains(contains(lang))));
      expect(m.chips(), [
        (StatusTyp.positiv, 'Bescheid da'),
        (StatusTyp.kritisch, 'Frist abgelaufen'),
        (StatusTyp.neutral, 'vorläufiger Lohn'),
      ]);
      await tester.ensureVisible(m.inKarte(find.text('Abgabe eintragen …')));
      await tester.pumpAndSettle();
      expect(m.inKarte(find.text('Abgabe eintragen …')).hitTestable(), findsOneWidget);
    });
  });

  group('Karte und Startseite sagen dasselbe', () {
    /// Was die Startseite aus demselben Datenstand macht.
    Future<Steuerzeile> startseite(Steuermodul m) async {
      final abo = m.u.container.listen(dashboardProvider, (_, _) {});
      await m.tester.pumpAndSettle();
      final zeile = abo.read().requireValue.steuer!;
      abo.close();
      return zeile;
    }

    /// Die Summe dessen, was die Karte je Erklärung nennt.
    double summe(Steuermodul m) {
      final lagen = m.u.container.read(erklaerungsjahrProvider(2026)).requireValue.lagen;
      for (final l in lagen) {
        expect(m.karte(), contains(ergebniszeile(l)!.text));
      }
      return summeAufCent([
        for (final l in lagen) l.zeile?.bescheidErgebnis ?? l.schaetzung.erstattung,
      ]);
    }

    testWidgets('bei einer Erklärung', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(stichtag: _offen, daten: _mitLohn(Steuerform.allein));
      final zeile = await startseite(m);
      expect(zeile.quelle, Steuerquelle.schaetzung);
      expect(euro(zeile.ergebnis), euro(summe(m)));
      expect(m.kennzahl(0).wert, euroMitVorzeichen(zeile.ergebnis));
    });

    testWidgets('bei zwei Erklärungen', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(stichtag: _offen, daten: _mitLohn(Steuerform.unverheiratet, beide: true));
      final zeile = await startseite(m);
      expect((zeile.quelle, zeile.erklaerungen), (Steuerquelle.schaetzung, 2));
      expect(euro(zeile.ergebnis), euro(summe(m)));
      expect(m.kennzahl(0).wert, euroMitVorzeichen(zeile.ergebnis));
    });

    testWidgets('mit einem Bescheid von zweien', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: tag(2027, 5, 20),
        daten: _mitLohn(
          Steuerform.unverheiratet,
          beide: true,
          dazu: (u) => u.erklaerung(2026, p1, _mitBescheid(790)),
        ),
      );
      final zeile = await startseite(m);
      expect(zeile.quelle, Steuerquelle.teilweiseBescheid);
      expect(m.karte(), contains('${zeile.bescheide} von ${zeile.erklaerungen} Bescheiden'));
      expect(euro(zeile.ergebnis), euro(summe(m)));
    });

    testWidgets('mit einem Bescheid neben „keine Erklärung“', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: tag(2028, 1, 20),
        daten: _mitLohn(
          Steuerform.unverheiratet,
          beide: true,
          dazu: (u) async {
            await u.erklaerung(2026, p1, _mitBescheid(100));
            await u.erklaerung(2026, p2, _keine);
          },
        ),
      );
      final zeile = await startseite(m);
      expect((zeile.quelle, zeile.ergebnis), (Steuerquelle.bescheid, 100));
      expect(m.kennzahl(0).zusatz, 'Schätzung – Bescheid siehe unten');
      expect(m.karte().join(), isNot(contains('von 2')));
    });

    testWidgets('mit einem Bescheid neben dem Ergebnis im Jahresabschluss', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: tag(2027, 5, 20),
        daten: _mitLohn(
          Steuerform.unverheiratet,
          beide: true,
          dazu: (u) async {
            await u.archivjahr(2026, steuer: 500, vorlaeufig: false);
            await u.erklaerung(2026, p1, _mitBescheid(300));
          },
        ),
      );
      final zeile = await startseite(m);
      expect((zeile.quelle, zeile.ergebnis), (Steuerquelle.bescheid, 500));
      expect(
        [for (final (_, text) in m.chips()) text],
        ['Bescheid da', 'Im Jahresabschluss erledigt'],
      );
      // „1 von 2 Bescheiden“ hieße, dass noch einer fehlt.
      expect(m.karte().join(), isNot(contains('von 2')));
    });
  });
}
