// Der Katalog der Kostenarten, seine Vorgaben für neue Positionen und die
// Hinweise daraus.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/data/seed/nebenkostenarten.dart';
import 'package:finanzplanung/domain/nebenkosten/kostenkatalog.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostenbegriffe.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Kostenvorgabe vorgabe(Katalogwert wert, {Wohnform nutzung = Wohnform.miete, DateTime? von}) =>
      kostenvorgabe(wert, nutzung: nutzung, zeitraumVon: von);

  Kataloghinweis? hinweis(
    Katalogwert? wert, {
    Wohnform nutzung = Wohnform.miete,
    DateTime? bis,
    double anteil = 100,
  }) =>
      kataloghinweis(wert, nutzung: nutzung, bis: bis, anteil: anteil);

  test('25 verschiedene Werte in der Reihenfolge der Auswahl', () {
    expect([for (final k in Katalogwert.values) k.wert], [
      'nr1', 'nr2', 'nr3', 'nr2_3', 'nr4', 'nr4_wartung', 'nr4_ablesung', 'nr5', 'nr6', //
      'nr7', 'nr8', 'nr9', 'nr9_ungeziefer', 'nr10', 'nr11', 'nr12', 'nr13', 'nr14', 'nr15',
      'kabel_grundgebuehr', 'glasfaser', 'nr16', 'nr17', 'verwaltung', 'instandhaltung',
    ]);
    expect({for (final k in Katalogwert.values) k.bezeichnung}, hasLength(25));
    for (final k in Katalogwert.values) {
      expect(Katalogwert.von(k.wert), k);
    }
    expect(Katalogwert.von(null), isNull);
    expect(Katalogwert.von('nr18'), isNull);
    expect(Katalogwert.values.where((k) => k.brauchtBezeichnung), [Katalogwert.nr17]);
  });

  test('die 16 üblichen Kostenarten stimmen mit dem Katalog überein', () {
    expect(nebenkostenarten, hasLength(16));
    for (final art in nebenkostenarten) {
      final wert = katalogwertZuName(art.kostenart);
      expect(wert, isNotNull, reason: art.kostenart);
      final v = vorgabe(wert!);
      expect(v.fundstelle, art.betrkv == '–' ? '' : art.betrkv, reason: art.kostenart);
      expect(v.art35a, Paragraf35a.von(art.art35a), reason: art.kostenart);
      expect(v.mitzaehlen, art.umlagefaehig, reason: art.kostenart);
    }
    // Verglichen wird genau.
    expect(katalogwertZuName('grundsteuer'), isNull);
    expect(katalogwertZuName('Grundsteuer '), isNull);
  });

  test('Arbeitskosten beginnen immer mit 0 %', () {
    for (final wert in Katalogwert.values) {
      for (final nutzung in Wohnform.values) {
        expect(vorgabe(wert, nutzung: nutzung).anteil35a, 0);
      }
    }
  });

  test('Heizkosten sind genau fünf Kostenarten', () {
    expect(Katalogwert.values.where((k) => k.heizkosten), [
      Katalogwert.nr4,
      Katalogwert.nr4Wartung,
      Katalogwert.nr4Ablesung,
      Katalogwert.nr5,
      Katalogwert.nr6,
    ]);
    expect(vorgabe(Katalogwert.nr5).heizkosten, isTrue);
    expect(vorgabe(Katalogwert.nr1).heizkosten, isFalse);
  });

  test('Kabelgrundgebühr zählt nur in Zeiträumen vor dem 01.07.2024 mit', () {
    for (final (von, zaehlt) in [
      (datum(2024, 1, 1), true),
      (datum(2024, 6, 30), true),
      (datum(2024, 7, 1), false),
      (datum(2026, 1, 1), false),
      (null, false),
    ]) {
      expect(vorgabe(Katalogwert.kabelGrundgebuehr, von: von).mitzaehlen, zaehlt);
    }
    expect(vorgabe(Katalogwert.verwaltung).mitzaehlen, isFalse);
    expect(vorgabe(Katalogwert.instandhaltung).mitzaehlen, isFalse);
  });

  test('bei Eigentum zählt alles mit und es gibt keinen Hinweis', () {
    for (final nutzung in [Wohnform.eigenheim, Wohnform.eigentumswohnung]) {
      for (final wert in Katalogwert.values) {
        expect(vorgabe(wert, nutzung: nutzung).mitzaehlen, isTrue);
        expect(hinweis(wert, nutzung: nutzung, bis: datum(2026, 12, 31)), isNull);
      }
    }
  });

  test('Hinweise zur gemieteten Wohnung', () {
    for (final (wert, bis, anteil, erwartet) in [
      (Katalogwert.verwaltung, null, 0.0, Kataloghinweis.nichtImKatalog),
      (Katalogwert.instandhaltung, null, 0.0, Kataloghinweis.nichtImKatalog),
      (Katalogwert.kabelGrundgebuehr, datum(2024, 6, 30), 100.0, null),
      (Katalogwert.kabelGrundgebuehr, datum(2024, 7, 1), 100.0, Kataloghinweis.kabel),
      (Katalogwert.kabelGrundgebuehr, datum(2024, 12, 31), 100.0, Kataloghinweis.kabel),
      (Katalogwert.kabelGrundgebuehr, null, 100.0, null),
      (Katalogwert.glasfaser, null, 60.0, null),
      (Katalogwert.glasfaser, null, 60.004, null),
      (Katalogwert.glasfaser, null, 60.01, Kataloghinweis.glasfaser),
      (Katalogwert.glasfaser, null, double.infinity, null),
      (Katalogwert.glasfaser, null, double.nan, null),
      (Katalogwert.nr15, datum(2026, 12, 31), 500.0, null),
      (Katalogwert.nr1, datum(2026, 12, 31), 500.0, null),
      (null, datum(2026, 12, 31), 500.0, null),
    ]) {
      expect(hinweis(wert, bis: bis, anteil: anteil), erwartet, reason: '$wert, $bis, $anteil');
    }
  });

  test('Vorgabe für den Schlüssel', () {
    const mea = Umlageschluessel.miteigentumsanteile;
    for (final nutzung in [Wohnform.miete, Wohnform.eigenheim]) {
      expect(vorgabeschluessel(nutzung), Umlageschluessel.wohnflaeche);
      for (final ueblich in Umlageschluessel.values) {
        expect(vorgabeschluessel(nutzung, ueblich), ueblich);
      }
    }
    expect(vorgabeschluessel(Wohnform.eigentumswohnung), mea);
    expect(vorgabeschluessel(Wohnform.eigentumswohnung, Umlageschluessel.personen), mea);
    expect(
      vorgabeschluessel(Wohnform.eigentumswohnung, Umlageschluessel.direkt),
      Umlageschluessel.direkt,
    );
  });
}
