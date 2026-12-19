import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../data/db/datenbank.dart';
import '../../data/konten_repository.dart';
import '../../data/kontoimport_repository.dart';
import '../../data/kredite_repository.dart';
import '../../data/vertraege_repository.dart';
import '../../domain/konten/konten.dart';
import '../../domain/kontoimport/kontoimport.dart';
import '../../domain/kontoimport/wiedererkennung.dart';
import '../../domain/kontoimport/zuordnung_konten.dart';
import '../kredite/kredite_anbieter.dart';
import '../vertraege/vertraege_anbieter.dart';
import 'haushaltsbuch_anbieter.dart';
import 'importregel.dart';
import 'konten_anbieter.dart';
import 'uebertragslage_anbieter.dart';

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

/// Alle Einträge des Importverlaufs, nach id.
final importverlaufProvider = StreamProvider<List<ImportverlaufZeile>>(
  (ref) => ref.watch(kontoimportRepositoryProvider).beobachteVerlauf(),
);

/// So rechnet die Wiedererkennung mit einem gespeicherten Eintrag.
Verlaufseintrag verlaufseintragAus(ImportverlaufZeile z) => (
      id: z.id,
      kontoId: z.kontoId,
      importlaufId: z.importlaufId,
      buchungstag: z.buchungstag,
      text: z.verwendungszweck,
      betrag: z.betrag,
      status: z.status,
      buchungId: z.buchungId,
      zahlungId: z.zahlungId,
    );

/// Die gültigen Einträge aller Konten (siehe [gueltigeEintraege]), nach id.
/// Lädt, solange eine Quelle lädt, und reicht den Fehler der ersten Quelle
/// mit Fehler weiter.
final gueltigerVerlaufProvider = Provider<AsyncValue<List<Verlaufseintrag>>>((ref) {
  final verlauf = ref.watch(importverlaufProvider);
  final buchungen = ref.watch(buchungenProvider);
  final zahlungen = ref.watch(alleZahlungenProvider);
  final konten = ref.watch(kontenProvider);
  final warten = nochNicht<List<Verlaufseintrag>>([verlauf, buchungen, zahlungen, konten]);
  if (warten != null) return warten;
  return AsyncData(gueltigeEintraege(
    eintraege: [for (final z in verlauf.requireValue) verlaufseintragAus(z)],
    buchungen: [for (final b in buchungen.requireValue) (id: b.id, kontoId: b.kontoId)],
    zahlungen: [for (final z in zahlungen.requireValue) (id: z.id, kontoId: z.kontoId)],
    bestandId: bestandskontoId(konten.requireValue.map((k) => k.kern)),
  ));
});

/// Filter der Ansicht „Kontoimport“; null heißt „Alle Konten“. Er wird nicht
/// gespeichert und beginnt mit jeder neu geöffneten Datenbank bei „Alle
/// Konten“ – dort kann dieselbe id ein anderes Konto sein.
final kontoimportFilterProvider =
    NotifierProvider<KontoimportFilter, int?>(KontoimportFilter.new);

class KontoimportFilter extends Notifier<int?> {
  @override
  int? build() {
    ref.watch(datenbankProvider);
    return null;
  }

  void waehle(int? kontoId) => state = kontoId;

  void zuruecksetzen() => state = null;
}

/// Auf welchen Vertrag oder Kredit eine Zahlung gebucht wird.
typedef Zahlungszuordnung = ({String zahlungsart, String name});

/// Ein schon erfasster Eintrag, der einer Importzeile in Tag und Betrag
/// gleicht: eine Buchung des Haushaltsbuchs oder eine Zahlung – genau eines
/// von beiden ist gesetzt.
typedef Zwilling = ({BuchungZeile? buchung, ZahlungZeile? zahlung});

/// Was aus einer Importzeile wird: beim Ziel „Zahlungen“ eine Zahlung auf
/// [zuordnung] – die dann feststehen muss –, sonst eine Buchung vom Typ [typ]
/// (`Importregel.typ`) unter [kategorie].
///
/// Beide stehen beim Konto [kontoId]. Die Zahlung trägt [gezahltVon] und ist
/// bei einem Eingang (positiver Betrag) als Zufluss markiert; ein Gegenkonto
/// hat sie nie. Die Buchung trägt [gegenkontoId]; ohne Gegenkonto steht dort
/// NULL, nie 0.
Uebernahme uebernahmeAus({
  required int importId,
  required Umsatz umsatz,
  required String kategorie,
  required Importziel ziel,
  required String? typ,
  Zahlungszuordnung? zuordnung,
  required int? kontoId,
  required int? gegenkontoId,
  required String gezahltVon,
}) {
  assert(ziel == Importziel.zahlungen || typ != null);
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
        gezahltVon: Value(gezahltVon),
        kontoId: Value(kontoId),
        zufluss: umsatz.betrag > 0 ? const Value(true) : const Value.absent(),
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
      typ: typ!,
      betrag: umsatz.betragAbsolut,
      kontoId: Value(kontoId),
      gegenkontoId: Value(gegenkontoId),
    ),
  );
}

/// Eine eingelesene Buchung mit dem, was der Kontoimport dazu ausrechnet.
class ImportierteBuchung {
  const ImportierteBuchung({
    required this.zeile,
    required this.pruefung,
    required this.stichwort,
    required this.regel,
    this.zuordnung,
    this.herkunft,
    this.mangel,
    this.zwillinge = const [],
    this.konto,
    this.uebertrag,
  });

  final ImportZeile zeile;

  /// Liefert den Umsatz und ob er als bereits erfasst gilt.
  final Umsatzpruefung pruefung;

  /// Das erste Stichwort, das im Text vorkommt.
  final StichwortZeile? stichwort;

  /// Kategorie, Ziel, Typ und Status der Zeile.
  final Importregel regel;

  /// Fürs Ziel „Zahlungen“: der von Hand gewählte, am Stichwort gemerkte oder
  /// vorgeschlagene Vertrag oder Kredit; `null`, wenn keiner feststeht.
  final Zahlungszuordnung? zuordnung;

  /// Woher [zuordnung] kommt; `null` ohne Zuordnung.
  final Zuordnungsherkunft? herkunft;

  /// Warum die am Stichwort gemerkte Zuordnung nicht gilt; sonst `null`.
  final Stichwortmangel? mangel;

  /// Die Einträge, deretwegen die Zeile als bereits erfasst gilt; sonst leer.
  final List<Zwilling> zwillinge;

  /// Das Konto der Zeile: ihre Kontospalte, leer das Konto aus der Umstellung;
  /// `null`, wenn die Zeile so zu keinem Konto findet (leere Kontospalte ohne
  /// Konto aus der Umstellung, oder die Spalte zeigt auf kein Konto).
  final KontoZeile? konto;

  /// Die Einordnung über alle Konten; null mit einem Konto und für eine Zeile
  /// ohne bestimmbares Konto.
  final Zuordnung? uebertrag;

  /// Als möglicher Übertrag zurückgehalten: Sie zählt in keiner Kennzahl der
  /// neuen Buchungen und wartet auf eine Entscheidung.
  bool get zurueckgehalten => uebertrag != null && alsUebertragZurueckgehalten(uebertrag!);

  /// Die Zahlung ist neu, aber es steht noch nicht fest, auf welchen Vertrag
  /// oder Kredit sie gehört.
  bool get zuordnungFehlt => regel.status == Importstatus.neuZahlungen && zuordnung == null;

  /// Kann ins Haushaltsbuch oder zu den Zahlungen übernommen werden.
  /// Eine zurückgehaltene Zeile und eine mit gleichem Umsatz auf einem
  /// anderen Konto übergeht „N übernehmen“.
  bool get uebernehmbar =>
      regel.status.neu && !zuordnungFehlt && (uebertrag == null || uebertrag!.halt == Halt.keiner);

  /// Gilt als bereits erfasst: gleicher Tag und gleicher Betrag wie ein
  /// erfasster Eintrag.
  bool get bereitsErfasst => regel.status == Importstatus.bereitsErfasst;

  /// Liegt vor dem Anfangsstand ihres Kontos und zählt deshalb nicht zu
  /// dessen Kontostand. Ein Anfangsstand zählt nur mit Betrag und Datum.
  bool get vorAnfang {
    final am = konto?.anfangsstandAm;
    return konto?.anfangsstand != null &&
        am != null &&
        nurDatum(zeile.buchungstag).isBefore(nurDatum(am));
  }

  /// Was aus der Zeile wird, wenn sie übernommen wird.
  Uebernahme get uebernahme => uebernahmeAus(
        importId: zeile.id,
        umsatz: pruefung.umsatz,
        kategorie: regel.kategorie!,
        ziel: regel.ziel,
        typ: regel.typ,
        zuordnung: zuordnung,
        kontoId: konto?.id ?? zeile.kontoId,
        gegenkontoId: uebertrag?.gegenkontoId,
        gezahltVon: konto?.inhaber ?? gezahltVonGemeinsam,
      );
}

/// Alles, was die Ansicht „Kontoimport“ zeigt.
class Kontoimportuebersicht {
  const Kontoimportuebersicht({
    required this.zeilen,
    required this.stichworte,
    required this.ziele,
    required this.einnahmen,
    required this.ausgaben,
  });

  /// Die eingelesenen Buchungen, die älteste zuerst. Gezählt wird nach
  /// [ImportierteBuchung.regel].
  final List<ImportierteBuchung> zeilen;
  final List<StichwortZeile> stichworte;

  /// Verträge und Kredite, auf die eine Zahlung gebucht werden kann.
  final List<Zahlungsziel> ziele;

  /// Die Kategorien der Einnahmen und der Ausgaben, wie die Listen sie führen.
  final List<String> einnahmen;
  final List<String> ausgaben;

  List<ImportierteBuchung> get uebernehmbar => [
        for (final z in zeilen)
          if (z.uebernehmbar) z,
      ];

  /// Die Zeilen, die in den Kennzahlen der neuen Buchungen zählen: ohne die
  /// als Übertrag zurückgehaltenen.
  Iterable<ImportierteBuchung> get _gezaehlt => zeilen.where((z) => !z.zurueckgehalten);

  int _neu(Importstatus status) => _gezaehlt.where((z) => z.regel.status == status).length;

  /// „Neue Buchungen“: ins Haushaltsbuch und zu den Zahlungen.
  int get neu => _gezaehlt.where((z) => z.regel.status.neu).length;

  /// „Ohne Kategorie“ – auch die Zahl im Dashboard.
  int get ohneKategorie => _neu(Importstatus.kategorieFehlt);

  /// „Bereits erfasst“: gleicher Tag und gleicher Betrag.
  int get bereitsErfasst => zeilen.where((z) => z.bereitsErfasst).length;

  /// Neue Buchungen fürs Haushaltsbuch.
  int get insHaushaltsbuch => _neu(Importstatus.neuHaushaltsbuch);

  /// Neue Zahlungen auf Verträge und Kredite.
  int get zuZahlungen => _neu(Importstatus.neuZahlungen);

  /// Neue Zahlungen, bei denen der Vertrag oder Kredit noch zu wählen ist.
  int get ohneZuordnung => _gezaehlt.where((z) => z.zuordnungFehlt).length;

  /// Dieselbe Übersicht nur mit den Zeilen des Kontos [kontoId]; ohne Konto
  /// die ganze. Alle Zahlen folgen den Zeilen.
  Kontoimportuebersicht gefiltert(int? kontoId) => kontoId == null
      ? this
      : Kontoimportuebersicht(
          zeilen: [
            for (final z in zeilen)
              if (z.konto?.id == kontoId) z,
          ],
          stichworte: stichworte,
          ziele: ziele,
          einnahmen: einnahmen,
          ausgaben: ausgaben,
        );
}

/// Was „Als erledigt merken“ für die [zeilen] schreibt: je bereits erfasster
/// Zeile in Listenreihenfolge ihr erster Zwilling, den in diesem Zug noch
/// keine andere Zeile bekommen hat. Zeilen ohne solchen Zwilling fehlen – sie
/// bleiben in der Importliste.
List<Erledigung> erledigungen(List<ImportierteBuchung> zeilen) {
  final vergeben = <({bool zahlung, int id})>{};
  final ergebnis = <Erledigung>[];
  for (final z in zeilen) {
    if (!z.bereitsErfasst) continue;
    for (final zwilling in z.zwillinge) {
      final buchung = zwilling.buchung;
      final schluessel = buchung != null
          ? (zahlung: false, id: buchung.id)
          : (zahlung: true, id: zwilling.zahlung!.id);
      if (!vergeben.add(schluessel)) continue;
      ergebnis.add((
        importId: z.zeile.id,
        buchungId: buchung?.id,
        zahlungId: zwilling.zahlung?.id,
      ));
      break;
    }
  }
  return ergebnis;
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

/// Der Kontoimport: die Importliste geprüft gegen Stichwörter, Haushaltsbuch
/// und Zahlungen, dazu die möglichen Ziele einer Zahlung.
final kontoimportProvider = Provider<AsyncValue<Kontoimportuebersicht>>((ref) {
  final importzeilen = ref.watch(importzeilenProvider);
  final stichworte = ref.watch(stichwortzeilenProvider);
  final buchungen = ref.watch(buchungenProvider);
  final zahlungen = ref.watch(alleZahlungenProvider);
  final vertraege = ref.watch(vertragsuebersichtProvider);
  final kredite = ref.watch(kredituebersichtProvider);
  final einnahmen = ref.watch(listenwerteProvider(Listen.kategorienEinnahmen));
  final ausgaben = ref.watch(listenwerteProvider(Listen.kategorienAusgaben));
  final konten = ref.watch(kontenProvider);
  final verlauf = ref.watch(gueltigerVerlaufProvider);

  for (final AsyncValue<Object?> quelle in [
    importzeilen,
    stichworte,
    buchungen,
    zahlungen,
    vertraege,
    kredite,
    einnahmen,
    ausgaben,
    konten,
    verlauf,
  ]) {
    if (quelle.hasError) return AsyncValue.error(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncValue.loading();
  }
  // Erst ab zwei Konten wird über alle Konten eingeordnet; mit einem Konto
  // wartet die Importliste auf keine weitere Quelle.
  final mitLage = konten.requireValue.length >= 2;
  final lage = mitLage ? ref.watch(uebertragslageProvider) : null;
  if (lage != null) {
    if (lage.hasError) return AsyncValue.error(lage.error!, lage.stackTrace!);
    if (!lage.hasValue) return const AsyncValue.loading();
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
  final listeEinnahmen = einnahmen.requireValue;
  final listeAusgaben = ausgaben.requireValue;
  final kontenListe = konten.requireValue;
  final bestand = bestandskontoId(kontenListe.map((k) => k.kern));

  // Eine Buchung oder Zahlung, die schon eine Importzeile ihres Kontos
  // erfasst hat, steht für keine weitere gleiche Zeile mehr bereit.
  final belegteBuchungen = <int>{};
  final belegteZahlungen = <int>{};
  for (final e in verlauf.requireValue) {
    if (e.status != verlaufUebernommen && e.status != verlaufErledigt) continue;
    if (e.buchungId case final id?) belegteBuchungen.add(id);
    if (e.zahlungId case final id?) belegteZahlungen.add(id);
  }

  // Bereits erfasst ist eine Zeile nur durch einen Eintrag auf ihrem eigenen
  // Konto. Ohne Konto aus der Umstellung gehören die Zeilen ohne Konto zu
  // keinem Konto: Sie bilden eine eigene Gruppe, die nichts als erfasst gilt.
  final zeilenJeKonto = <int?, List<int>>{};
  for (final (i, z) in zeilen.indexed) {
    zeilenJeKonto.putIfAbsent(z.kontoId ?? bestand, () => []).add(i);
  }
  final buchungenJeKonto = <int?, List<BuchungZeile>>{};
  for (final b in buchungen.requireValue) {
    if (belegteBuchungen.contains(b.id)) continue;
    buchungenJeKonto.putIfAbsent(b.kontoId ?? bestand, () => []).add(b);
  }
  final zahlungenJeKonto = <int?, List<ZahlungZeile>>{};
  for (final z in zahlungen.requireValue) {
    if (belegteZahlungen.contains(z.id)) continue;
    zahlungenJeKonto.putIfAbsent(z.kontoId ?? bestand, () => []).add(z);
  }

  final alleStichworte = [for (final s in stichworte.requireValue) stichwortAus(s)];
  final pruefungen = List<Umsatzpruefung?>.filled(zeilen.length, null);
  final zwillingeJeZeile = List<Map<String, List<Zwilling>>>.filled(zeilen.length, const {});
  for (final MapEntry(key: konto, value: stellen) in zeilenJeKonto.entries) {
    final kontoBuchungen =
        (konto == null ? null : buchungenJeKonto[konto]) ?? const <BuchungZeile>[];
    final kontoZahlungen =
        (konto == null ? null : zahlungenJeKonto[konto]) ?? const <ZahlungZeile>[];
    // Die Rechnung sagt nur, dass es einen Eintrag mit gleichem Tag und
    // Betrag gibt; der Dialog zeigt auch, welcher es ist.
    final erfasst = <String, List<Zwilling>>{};
    for (final b in kontoBuchungen) {
      erfasst
          .putIfAbsent(dublettenschluessel(b.datum, b.betrag), () => [])
          .add((buchung: b, zahlung: null));
    }
    for (final z in kontoZahlungen) {
      erfasst
          .putIfAbsent(dublettenschluessel(z.datum, z.betrag), () => [])
          .add((buchung: null, zahlung: z));
    }
    final rechnung = Kontoimport.berechne(
      umsaetze: [for (final i in stellen) umsatzAus(zeilen[i])],
      stichworte: alleStichworte,
      buchungen: [for (final b in kontoBuchungen) (datum: b.datum, betrag: b.betrag)],
      zahlungen: [for (final z in kontoZahlungen) (datum: z.datum, betrag: z.betrag)],
    );
    for (final (j, i) in stellen.indexed) {
      pruefungen[i] = rechnung.zeilen[j];
      zwillingeJeZeile[i] = erfasst;
    }
  }

  final stichwortliste = stichworte.requireValue;
  StichwortZeile? stichwortMitId(int? id) {
    if (id == null) return null;
    for (final s in stichwortliste) {
      if (s.id == id) return s;
    }
    return null;
  }

  // Die Einordnung über alle Konten, einmal für alle Zeilen.
  final einordnung = <int, Zuordnung>{};
  if (lage != null) {
    final zeileNachId = {for (final z in zeilen) z.id: z};
    einordnung.addAll(einordnen(
      lage.requireValue,
      genauErfasst: {
        for (final (i, z) in zeilen.indexed)
          if (pruefungen[i]!.bereitsErfasst) z.id,
      },
      grundregel: (kern, s, bereitsErfasst) {
        final zeile = zeileNachId[kern.id];
        final umsatz = zeile == null
            ? Umsatz(
                buchungstag: kern.datum,
                text: kern.text,
                betrag: kern.betrag,
                kategorieManuell: kern.kategorieManuell,
              )
            : umsatzAus(zeile);
        return grundregelFuer(
          umsatz: umsatz,
          stichwort: stichwortMitId(s?.id),
          bereitsErfasst: bereitsErfasst,
          einnahmen: listeEinnahmen,
          ausgaben: listeAusgaben,
          ziele: ziele,
          handwahlZahlungsart: zeile?.zahlungsart ?? '',
          handwahlName: zeile?.zuordnung ?? '',
        );
      },
    ));
  }
  final buchungNachId = {for (final b in buchungen.requireValue) b.id: b};

  KontoZeile? kontoDer(ImportZeile zeile) {
    if (bestand == null && zeile.kontoId == null) return null;
    final id = bestand == null ? zeile.kontoId! : kontoVon(zeile.kontoId, bestand);
    for (final k in kontenListe) {
      if (k.id == id) return k;
    }
    return null;
  }

  return AsyncValue.data(Kontoimportuebersicht(
    stichworte: stichworte.requireValue,
    ziele: ziele,
    einnahmen: listeEinnahmen,
    ausgaben: listeAusgaben,
    zeilen: [
      for (final (i, zeile) in zeilen.indexed)
        () {
          final pruefung = pruefungen[i]!;
          final umsatz = pruefung.umsatz;
          final uebertrag = einordnung[zeile.id];
          if (uebertrag != null) {
            return _mitUebertrag(zeile, pruefung, uebertrag,
                stichwort: stichwortMitId(uebertrag.stichwort?.id),
                ziele: ziele,
                zwillinge: zwillingeJeZeile[i],
                buchungNachId: buchungNachId,
                konto: kontoDer(zeile));
          }
          final stichwort = passendesStichwort(umsatz.text, stichworte.requireValue);
          final regel = importregel(
            umsatz: umsatz,
            stichwort: stichwort,
            bereitsErfasst: pruefung.bereitsErfasst,
            einnahmen: listeEinnahmen,
            ausgaben: listeAusgaben,
          );
          final zuordnung = zahlungszuordnung(
            umsatz: umsatz,
            stichwort: stichwort,
            ziel: regel.ziel,
            handwahlZahlungsart: zeile.zahlungsart,
            handwahlName: zeile.zuordnung,
            ziele: ziele,
          );
          return ImportierteBuchung(
            zeile: zeile,
            pruefung: pruefung,
            stichwort: stichwort,
            regel: regel,
            zuordnung: zuordnung.zuordnung,
            herkunft: zuordnung.herkunft,
            mangel: zuordnung.mangel,
            zwillinge: pruefung.bereitsErfasst
                ? zwillingeJeZeile[i]
                        [dublettenschluessel(umsatz.buchungstag, umsatz.betragAbsolut)] ??
                    const []
                : const [],
            konto: kontoDer(zeile),
          );
        }(),
    ],
  ));
});

/// Die Zeile [zeile] mit ihrer Einordnung über alle Konten: Regel, Stichwort
/// und Zuordnung der Zahlung folgen [uebertrag]. Bereits erfasst durch eine
/// Buchung, die nicht am selben Tag liegt, ist diese Buchung ihr einziger
/// Zwilling.
ImportierteBuchung _mitUebertrag(
  ImportZeile zeile,
  Umsatzpruefung pruefung,
  Zuordnung uebertrag, {
  required StichwortZeile? stichwort,
  required List<Zahlungsziel> ziele,
  required Map<String, List<Zwilling>> zwillinge,
  required Map<int, BuchungZeile> buchungNachId,
  required KontoZeile? konto,
}) {
  final umsatz = pruefung.umsatz;
  final zuordnung = zahlungszuordnung(
    umsatz: umsatz,
    stichwort: stichwort,
    ziel: uebertrag.ziel,
    handwahlZahlungsart: zeile.zahlungsart,
    handwahlName: zeile.zuordnung,
    ziele: ziele,
  );
  final fenster = uebertrag.fensterZwilling;
  final fensterBuchung = fenster == null ? null : buchungNachId[fenster.id];
  return ImportierteBuchung(
    zeile: zeile,
    pruefung: pruefung,
    stichwort: stichwort,
    regel: Importregel(
      status: uebertrag.status,
      typ: uebertrag.typ,
      kategorie: uebertrag.kategorie,
      ziel: uebertrag.ziel,
      grund: uebertrag.grund,
      vertragspartner: uebertrag.vertragspartner,
    ),
    zuordnung: zuordnung.zuordnung,
    herkunft: zuordnung.herkunft,
    mangel: zuordnung.mangel,
    zwillinge: fensterBuchung != null
        ? [(buchung: fensterBuchung, zahlung: null)]
        : pruefung.bereitsErfasst
            ? zwillinge[dublettenschluessel(umsatz.buchungstag, umsatz.betragAbsolut)] ?? const []
            : const [],
    konto: konto,
    uebertrag: uebertrag,
  );
}

/// Die Einordnung der Importzeilen über alle Konten: id der Zeile → ihre
/// [Zuordnung], nur Zeilen mit Einordnung; mit einem Konto leer. Folgt
/// [kontoimportProvider].
final einordnungProvider = Provider<AsyncValue<Map<int, Zuordnung>>>(
  (ref) => ref.watch(kontoimportProvider).whenData((u) => {
        for (final z in u.zeilen) z.zeile.id: ?z.uebertrag,
      }),
);

/// So viele eingelesene Buchungen haben noch keine Kategorie – fürs Dashboard
/// (Finanzmappe: `KI_Offen`). `null`, solange die Importliste leer ist.
final importOhneKategorieProvider = Provider<int?>((ref) {
  final uebersicht = ref.watch(kontoimportProvider).value;
  if (uebersicht == null || uebersicht.zeilen.isEmpty) return null;
  return uebersicht.ohneKategorie;
});

/// Buchungen, die aus dem Kontoimport kamen: id der Buchung → Tag des
/// Einlesens (oder null ohne Einlesevorgang oder nach dessen Zurücknehmen).
/// Es zählen gültige Einträge „übernommen“ und „erledigt“. Lädt, solange eine
/// Quelle lädt, und reicht deren Fehler weiter.
final buchungenImVerlaufProvider = Provider<AsyncValue<Map<int, DateTime?>>>(
  (ref) => _imVerlauf(
    ref.watch(gueltigerVerlaufProvider),
    ref.watch(importlaeufeProvider),
    (e) => e.buchungId,
  ),
);

/// Dasselbe für Zahlungen: id der Zahlung → Tag des Einlesens (oder null).
final zahlungenImVerlaufProvider = Provider<AsyncValue<Map<int, DateTime?>>>(
  (ref) => _imVerlauf(
    ref.watch(gueltigerVerlaufProvider),
    ref.watch(importlaeufeProvider),
    (e) => e.zahlungId,
  ),
);

AsyncValue<Map<int, DateTime?>> _imVerlauf(
  AsyncValue<List<Verlaufseintrag>> verlauf,
  AsyncValue<List<ImportlaufZeile>> laeufe,
  int? Function(Verlaufseintrag) bewegung,
) {
  final warten = nochNicht<Map<int, DateTime?>>([verlauf, laeufe]);
  if (warten != null) return warten;
  final eingelesenAm = {for (final l in laeufe.requireValue) l.id: l.eingelesenAm};
  final eintraege = [...verlauf.requireValue]..sort((a, b) => a.id.compareTo(b.id));
  final ergebnis = <int, DateTime?>{};
  // Zeigen zwei Einträge auf dieselbe Bewegung, gilt der spätere.
  for (final e in eintraege) {
    if (e.status != verlaufUebernommen && e.status != verlaufErledigt) continue;
    final id = bewegung(e);
    if (id == null) continue;
    final lauf = e.importlaufId;
    ergebnis[id] = lauf == null ? null : eingelesenAm[lauf];
  }
  return AsyncData(ergebnis);
}

/// Die offenen Zeilen ohne „bereits erfasst“ je Konto-id (nach
/// [ImportierteBuchung.konto]), nach Buchungstag und id. Zeilen ohne Konto
/// fehlen. Folgt [kontoimportProvider]: lädt, solange er lädt, und reicht
/// seinen Fehler weiter.
final importzeilenJeKontoProvider =
    Provider<AsyncValue<Map<int, List<ImportierteBuchung>>>>((ref) =>
        ref.watch(kontoimportProvider).whenData((u) {
          final je = <int, List<ImportierteBuchung>>{};
          for (final z in u.zeilen) {
            final konto = z.konto;
            if (konto == null || z.bereitsErfasst) continue;
            je.putIfAbsent(konto.id, () => []).add(z);
          }
          for (final zeilen in je.values) {
            zeilen.sort((a, b) {
              final tag = nurDatum(a.zeile.buchungstag).compareTo(nurDatum(b.zeile.buchungstag));
              return tag != 0 ? tag : a.zeile.id.compareTo(b.zeile.id);
            });
          }
          return je;
        }));

/// Zahl der offenen Zeilen von [kontoId] ohne „bereits erfasst“ mit
/// [ab] ≤ Buchungstag ≤ [bis], beide einschließlich; ohne [ab] gibt es keine
/// Untergrenze. Zurückgehaltene Zeilen zählen mit – auch ihr Umsatz fehlt
/// noch im Kontostand.
int offeneImportzeilen(
  Kontoimportuebersicht u, {
  required int kontoId,
  required DateTime? ab,
  required DateTime bis,
}) {
  final von = ab == null ? null : nurDatum(ab);
  final ende = nurDatum(bis);
  var n = 0;
  for (final z in u.zeilen) {
    if (z.konto?.id != kontoId || z.bereitsErfasst) continue;
    final tag = nurDatum(z.zeile.buchungstag);
    if (von != null && tag.isBefore(von)) continue;
    if (tag.isAfter(ende)) continue;
    n++;
  }
  return n;
}
