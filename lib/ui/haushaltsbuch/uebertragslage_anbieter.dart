import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
import '../../data/konten_repository.dart';
import '../../data/vertraege_repository.dart' show zahlungsartVertrag;
import '../../domain/konten/konten.dart';
import '../../domain/konten/kontostand.dart';
import '../../domain/kontoimport/wiedererkennung.dart';
import '../../domain/kontoimport/zuordnung_konten.dart';
import '../jahresabschluss/jahresabschluss_anbieter.dart';
import '../vertraege/vertraege_anbieter.dart';
import 'haushaltsbuch_anbieter.dart';
import 'importregel.dart';
import 'konten_anbieter.dart';
import 'kontoimport_anbieter.dart';

/// Alles, womit die Überträge zwischen den eigenen Konten rechnen: Konten,
/// Stichwörter, Verträge, Buchungen, Zahlungen und offene Importzeilen, dazu
/// die belegten Bewegungen, die Einlesezeiträume, die Kategorienlisten, der
/// Stichtag und die abgeschlossenen Jahre.
///
/// Eine Zeile, Buchung oder Zahlung, deren Konto sich nicht bestimmen lässt
/// (leere Kontospalte ohne Konto aus der Umstellung, oder eine Kontospalte,
/// die auf kein Konto zeigt), fehlt. Solche Bewegungen ordnet „Daten prüfen“
/// zu; bis dahin nehmen sie an Paaren und Kandidaten nicht teil.
///
/// Solange eine Quelle noch keinen Wert hatte, lädt er; den ersten Fehler der
/// Quellen reicht er weiter. Die Importliste liest er nie – sie liest ihn.
final uebertragslageProvider = Provider<AsyncValue<Uebertragslage>>((ref) {
  final konten = ref.watch(kontenProvider);
  final stichworte = ref.watch(stichwortzeilenProvider);
  final vertraege = ref.watch(vertragsuebersichtProvider);
  final buchungen = ref.watch(buchungenProvider);
  final zahlungen = ref.watch(alleZahlungenProvider);
  final importzeilen = ref.watch(importzeilenProvider);
  final verlauf = ref.watch(gueltigerVerlaufProvider);
  final laeufe = ref.watch(importlaeufeProvider);
  final einnahmen = ref.watch(listenwerteProvider(Listen.kategorienEinnahmen));
  final ausgaben = ref.watch(listenwerteProvider(Listen.kategorienAusgaben));
  final archiv = ref.watch(archivjahreProvider);
  final stichtag = ref.watch(stichtagProvider);
  final warten = nochNicht<Uebertragslage>([
    konten,
    stichworte,
    vertraege,
    buchungen,
    zahlungen,
    importzeilen,
    verlauf,
    laeufe,
    einnahmen,
    ausgaben,
    archiv,
  ]);
  if (warten != null) return warten;

  final kontoliste = [...konten.requireValue]..sort((a, b) => a.id.compareTo(b.id));
  final bekannt = {for (final k in kontoliste) k.id};
  final bestand = bestandskontoId([for (final k in kontoliste) k.kern]);
  // Ohne Konto aus der Umstellung hat eine leere Kontospalte kein Konto.
  int? kontoDer(int? kontoId) => bestand == null ? kontoId : kontoVon(kontoId, bestand);

  final belegt = <Knoten>{};
  for (final e in verlauf.requireValue) {
    if (e.status != verlaufUebernommen && e.status != verlaufErledigt) continue;
    if (e.buchungId case final id?) belegt.add((art: Knotenart.buchung, id: id));
    if (e.zahlungId case final id?) belegt.add((art: Knotenart.zahlung, id: id));
  }

  return AsyncData(Uebertragslage(
    konten: [
      for (final k in kontoliste)
        (
          id: k.id,
          bestand: k.bestand,
          name: k.name,
          art: k.art,
          hatAnfangsstand: k.anfangsstand != null && k.anfangsstandAm != null,
          anfangsstandAm: k.anfangsstandAm == null ? null : nurDatum(k.anfangsstandAm!),
          geschlossenAm: k.geschlossenAm == null ? null : nurDatum(k.geschlossenAm!),
          hauptkonto: k.hauptkonto,
          position: k.position,
        ),
    ],
    stichworte: [
      for (final s
          in [...stichworte.requireValue]..sort((a, b) {
              final p = a.position.compareTo(b.position);
              return p != 0 ? p : a.id.compareTo(b.id);
            }))
        stichwortkernAus(s),
    ],
    vertraege: {
      for (final v in vertraege.requireValue)
        v.vertrag.name: (
          name: v.vertrag.name,
          kategorie: v.vertrag.kategorie,
          zielkontoId: v.vertrag.zielkontoId,
        ),
    },
    buchungen: [
      for (final b in [...buchungen.requireValue]..sort((a, b) => a.id.compareTo(b.id)))
        if (kontoDer(b.kontoId) case final konto? when bekannt.contains(konto))
          (
            id: b.id,
            kontoId: konto,
            datum: nurDatum(b.datum),
            cent: centVon(b.betrag.abs()),
            typ: b.typ,
            vorzeichen: kontovorzeichen(b.typ),
            kategorie: b.kategorie,
            gegenkontoId: b.gegenkontoId == gegenkontoKeines ? null : b.gegenkontoId,
            text: b.beschreibung,
          ),
    ],
    zahlungen: [
      for (final z in [...zahlungen.requireValue]..sort((a, b) => a.id.compareTo(b.id)))
        if (kontoDer(z.kontoId) case final konto? when bekannt.contains(konto))
          (
            id: z.id,
            kontoId: konto,
            datum: nurDatum(z.datum),
            cent: centVon(z.betrag.abs()),
            zufluss: z.zufluss,
            vertrag: z.zuordnung,
            kreditrate: z.zahlungsart != zahlungsartVertrag,
            text: z.notiz,
          ),
    ],
    zeilen: [
      for (final z in [...importzeilen.requireValue]..sort((a, b) => a.id.compareTo(b.id)))
        if (kontoDer(z.kontoId) case final konto? when bekannt.contains(konto))
          (
            id: z.id,
            kontoId: konto,
            datum: nurDatum(z.buchungstag),
            betrag: z.betrag,
            text: z.verwendungszweck,
            kategorieManuell: z.kategorieManuell,
            gegenkontoManuell: z.gegenkontoManuell,
          ),
    ],
    belegt: belegt,
    einlesezeitraeume: [
      for (final l in laeufe.requireValue)
        (kontoId: l.kontoId, von: nurDatum(l.von), bis: nurDatum(l.bis)),
    ],
    einnahmen: einnahmen.requireValue,
    ausgaben: ausgaben.requireValue,
    stichtag: nurDatum(stichtag),
    abgeschlosseneJahre: {for (final j in archiv.requireValue) j.jahr},
  ));
});
