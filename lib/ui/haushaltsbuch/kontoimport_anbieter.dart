import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
import '../../data/kontoimport_repository.dart';
import '../../data/kredite_repository.dart';
import '../../data/vertraege_repository.dart';
import '../../domain/kontoimport/kontoimport.dart';
import '../kredite/kredite_anbieter.dart';
import '../vertraege/vertraege_anbieter.dart';
import 'haushaltsbuch_anbieter.dart';

final kontoimportRepositoryProvider =
    Provider<KontoimportRepository>((ref) => KontoimportRepository(ref.watch(datenbankProvider)));

/// Die Stichwörter in der Reihenfolge, in der sie geprüft werden.
final stichwortzeilenProvider = StreamProvider<List<StichwortZeile>>(
  (ref) => ref.watch(kontoimportRepositoryProvider).beobachteStichworte(),
);

/// Die eingelesenen Buchungen, die noch nicht übernommen sind.
final importzeilenProvider = StreamProvider<List<ImportZeile>>(
  (ref) => ref.watch(kontoimportRepositoryProvider).beobachteImport(),
);

/// Auf welchen Vertrag oder Kredit eine Zahlung gebucht wird.
typedef Zahlungszuordnung = ({String zahlungsart, String name});

/// Ein schon erfasster Eintrag, der einer Importzeile in Tag und Betrag
/// gleicht: eine Buchung des Haushaltsbuchs oder eine Zahlung – genau eines
/// von beiden ist gesetzt.
typedef Zwilling = ({BuchungZeile? buchung, ZahlungZeile? zahlung});

/// Was aus einer Importzeile wird: beim Ziel „Zahlungen“ eine Zahlung auf
/// [zuordnung] – die dann feststehen muss –, sonst eine Buchung unter
/// [kategorie].
Uebernahme uebernahmeAus({
  required int importId,
  required Umsatz umsatz,
  required String kategorie,
  required Importziel ziel,
  Zahlungszuordnung? zuordnung,
}) {
  if (ziel == Importziel.zahlungen) {
    return (
      importId: importId,
      buchung: null,
      zahlung: ZahlungenCompanion.insert(
        datum: umsatz.buchungstag,
        zahlungsart: zuordnung!.zahlungsart,
        zuordnung: zuordnung.name,
        betrag: umsatz.betragAbsolut,
        notiz: Value(umsatz.text),
      ),
    );
  }
  return (
    importId: importId,
    zahlung: null,
    buchung: BuchungenCompanion.insert(
      datum: umsatz.buchungstag,
      // Ohne Text der Bank heißt die Buchung wie ihre Kategorie.
      beschreibung: umsatz.text.isEmpty ? kategorie : umsatz.text,
      kategorie: kategorie,
      typ: umsatz.einnahme ? buchungstypEinnahme : buchungstypAusgabe,
      betrag: umsatz.betragAbsolut,
    ),
  );
}

/// Eine eingelesene Buchung mit dem, was der Kontoimport dazu ausrechnet.
class ImportierteBuchung {
  const ImportierteBuchung({
    required this.zeile,
    required this.pruefung,
    this.zuordnung,
    this.zuordnungGewaehlt = false,
    this.zwillinge = const [],
  });

  final ImportZeile zeile;
  final Umsatzpruefung pruefung;

  /// Fürs Ziel „Zahlungen“: der von Hand gewählte oder vorgeschlagene Vertrag
  /// oder Kredit; `null`, wenn es keinen eindeutigen Vorschlag gibt.
  final Zahlungszuordnung? zuordnung;

  /// Die Zuordnung ist von Hand gewählt, nicht vorgeschlagen.
  final bool zuordnungGewaehlt;

  /// Die Einträge, deretwegen die Zeile als bereits erfasst gilt; sonst leer.
  final List<Zwilling> zwillinge;

  /// Die Zahlung ist neu, aber es steht noch nicht fest, auf welchen Vertrag
  /// oder Kredit sie gehört.
  bool get zuordnungFehlt =>
      pruefung.status == Importstatus.neuZahlungen && zuordnung == null;

  /// Kann ins Haushaltsbuch oder zu den Zahlungen übernommen werden.
  bool get uebernehmbar => pruefung.status.neu && !zuordnungFehlt;

  /// Was aus der Zeile wird, wenn sie übernommen wird.
  Uebernahme get uebernahme => uebernahmeAus(
        importId: zeile.id,
        umsatz: pruefung.umsatz,
        kategorie: pruefung.kategorie!,
        ziel: pruefung.ziel,
        zuordnung: zuordnung,
      );
}

/// Alles, was die Ansicht „Kontoimport“ zeigt.
class Kontoimportuebersicht {
  const Kontoimportuebersicht({
    required this.zeilen,
    required this.rechnung,
    required this.stichworte,
    required this.ziele,
  });

  /// Die eingelesenen Buchungen, die älteste zuerst.
  final List<ImportierteBuchung> zeilen;

  /// Die Rechnung der Finanzmappe über dieselben Zeilen.
  final Kontoimport rechnung;
  final List<StichwortZeile> stichworte;

  /// Verträge und Kredite, auf die eine Zahlung gebucht werden kann.
  final List<Zahlungsziel> ziele;

  List<ImportierteBuchung> get uebernehmbar => [
        for (final z in zeilen)
          if (z.uebernehmbar) z,
      ];

  int _neu(Importstatus status) => zeilen.where((z) => z.pruefung.status == status).length;

  /// Neue Buchungen fürs Haushaltsbuch.
  int get insHaushaltsbuch => _neu(Importstatus.neuHaushaltsbuch);

  /// Neue Zahlungen auf Verträge und Kredite.
  int get zuZahlungen => _neu(Importstatus.neuZahlungen);

  /// Neue Zahlungen, bei denen der Vertrag oder Kredit noch zu wählen ist.
  int get ohneZuordnung => zeilen.where((z) => z.zuordnungFehlt).length;
}

/// So rechnet die Rechenlogik mit einem gespeicherten Stichwort.
Stichwort stichwortAus(StichwortZeile zeile) => Stichwort(
      stichwort: zeile.stichwort,
      kategorie: zeile.kategorie,
      ziel: Importziel.von(zeile.ziel) ?? Importziel.haushaltsbuch,
    );

/// So rechnet die Rechenlogik mit einer gespeicherten Zeile der Importliste.
Umsatz umsatzAus(ImportZeile zeile) => Umsatz(
      buchungstag: zeile.buchungstag,
      text: zeile.verwendungszweck,
      betrag: zeile.betrag,
      kategorieManuell: zeile.kategorieManuell,
      zielManuell: Importziel.von(zeile.zielManuell),
    );

/// Die Zahlungsart, mit der eine Zahlung auf dieses Ziel üblicherweise
/// gebucht wird.
String zahlungsartFuer(Zahlungsziel ziel) =>
    ziel.kredit ? zahlungsartKreditrate : zahlungsartVertrag;

Zahlungszuordnung? _zuordnung(ImportZeile zeile, List<Zahlungsziel> ziele) {
  if (zeile.zuordnung.isNotEmpty) {
    final kredit = zeile.zahlungsart != zahlungsartVertrag;
    // Der Vertrag oder Kredit kann inzwischen umbenannt oder gelöscht sein.
    if (ziele.any((z) => z.name == zeile.zuordnung && z.kredit == kredit)) {
      return (zahlungsart: zeile.zahlungsart, name: zeile.zuordnung);
    }
  }
  final vorschlag =
      zuordnungsvorschlag(zeile.verwendungszweck, ziele, buchungstag: zeile.buchungstag);
  return vorschlag == null
      ? null
      : (zahlungsart: zahlungsartFuer(vorschlag), name: vorschlag.name);
}

/// Der Kontoimport: die Importliste geprüft gegen Stichwörter, Haushaltsbuch
/// und Zahlungen, dazu die möglichen Ziele einer Zahlung.
final kontoimportProvider = Provider<AsyncValue<Kontoimportuebersicht>>((ref) {
  final importzeilen = ref.watch(importzeilenProvider);
  final stichworte = ref.watch(stichwortzeilenProvider);
  final buchungen = ref.watch(buchungenProvider);
  final zahlungen = ref.watch(alleZahlungenProvider);
  final vertraege = ref.watch(vertragsuebersichtProvider);
  final kredite = ref.watch(kredituebersichtProvider);

  for (final AsyncValue<Object?> quelle in [
    importzeilen,
    stichworte,
    buchungen,
    zahlungen,
    vertraege,
    kredite,
  ]) {
    if (quelle.hasError) return AsyncValue.error(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncValue.loading();
  }

  final ziele = [
    for (final v in vertraege.requireValue)
      Zahlungsziel(
        name: v.vertrag.name,
        anbieter: v.vertrag.anbieter,
        kredit: false,
        endetAm: v.vertrag.endetAm,
        nummer: v.vertrag.vertragsnummer,
      ),
    for (final k in kredite.requireValue)
      Zahlungsziel(name: k.zeile.name, anbieter: k.zeile.bank, kredit: true),
  ];
  final zeilen = importzeilen.requireValue;
  // Die Rechnung sagt nur, dass es einen Eintrag mit gleichem Tag und Betrag
  // gibt; der Dialog zeigt auch, welcher es ist.
  final erfasst = <String, List<Zwilling>>{};
  for (final b in buchungen.requireValue) {
    erfasst
        .putIfAbsent(dublettenschluessel(b.datum, b.betrag), () => [])
        .add((buchung: b, zahlung: null));
  }
  for (final z in zahlungen.requireValue) {
    erfasst
        .putIfAbsent(dublettenschluessel(z.datum, z.betrag), () => [])
        .add((buchung: null, zahlung: z));
  }
  final rechnung = Kontoimport.berechne(
    umsaetze: [for (final z in zeilen) umsatzAus(z)],
    stichworte: [for (final s in stichworte.requireValue) stichwortAus(s)],
    buchungen: [for (final b in buchungen.requireValue) (datum: b.datum, betrag: b.betrag)],
    zahlungen: [for (final z in zahlungen.requireValue) (datum: z.datum, betrag: z.betrag)],
  );

  return AsyncValue.data(Kontoimportuebersicht(
    rechnung: rechnung,
    stichworte: stichworte.requireValue,
    ziele: ziele,
    zeilen: [
      for (final (i, zeile) in zeilen.indexed)
        () {
          final pruefung = rechnung.zeilen[i];
          final fuerZahlung = pruefung.ziel == Importziel.zahlungen;
          final zuordnung = fuerZahlung ? _zuordnung(zeile, ziele) : null;
          final umsatz = pruefung.umsatz;
          return ImportierteBuchung(
            zeile: zeile,
            pruefung: pruefung,
            zuordnung: zuordnung,
            zuordnungGewaehlt: zuordnung != null && zuordnung.name == zeile.zuordnung,
            zwillinge: pruefung.bereitsErfasst
                ? erfasst[dublettenschluessel(umsatz.buchungstag, umsatz.betragAbsolut)] ??
                    const []
                : const [],
          );
        }(),
    ],
  ));
});

/// So viele eingelesene Buchungen haben noch keine Kategorie – fürs Dashboard
/// (Finanzmappe: `KI_Offen`). `null`, solange die Importliste leer ist.
final importOhneKategorieProvider = Provider<int?>((ref) {
  final uebersicht = ref.watch(kontoimportProvider).value;
  if (uebersicht == null || uebersicht.zeilen.isEmpty) return null;
  return uebersicht.rechnung.ohneKategorie;
});
