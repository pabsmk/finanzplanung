import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/uebertraege_repository.dart';
import '../../domain/konten/konten.dart';
import '../../domain/konten/umbuchungspaare.dart';
import '../../domain/kontoimport/uebertragswahl.dart' show OffeneUebertraege, offeneUebertraege;
import '../../domain/kontoimport/zuordnung_konten.dart';
import 'konten_anbieter.dart';
import 'kontoimport_anbieter.dart';
import 'uebertragslage_anbieter.dart';

/// Alles, was Kennzeichen und Dialog „Gegenbuchung fehlt“ brauchen: die Lage,
/// daraus jede Buchung und Zahlung mit bestimmbarem Konto, die Paare (eng und
/// weit, mit den Zielkonten der Verträge), die Konten und die ids der
/// Buchungen, denen die Gegenbuchung fehlt.
typedef Gegenbuchungslage = ({
  Uebertragslage lage,
  List<Fehlbuchung> buchungen,
  List<Fehlzahlung> zahlungen,
  List<Umbuchungspaar> paare,
  Map<int, Fehlkonto> konten,
  Set<int> fehlend,
});

final uebertraegeRepositoryProvider =
    Provider((ref) => UebertraegeRepository(ref.watch(datenbankProvider)));

/// Die [Gegenbuchungslage] aus [uebertragslageProvider]. Anders als bei
/// `gegenseitenProvider` (nur enge Paare) zählen hier auch weite Paare: Eine
/// Zahlung auf einen Vertrag, der das Konto als Zielkonto nennt, ist die
/// Gegenseite eines Zugangs, auch wenn sie Wochen früher abging. Über
/// [buchungenInPaarProvider] prüft auch der Buchungsdialog alle diese Paare,
/// bevor er „Gegenbuchung anlegen“ anbietet.
///
/// Mit weniger als zwei Konten fehlt keiner Buchung eine Gegenbuchung, auch
/// wenn eine noch ein Gegenkonto trägt. Solange die Lage noch keinen Wert
/// hatte, lädt er; ihren Fehler reicht er weiter.
final gegenbuchungslageProvider = Provider<AsyncValue<Gegenbuchungslage>>((ref) {
  final quelle = ref.watch(uebertragslageProvider);
  final warten = nochNicht<Gegenbuchungslage>([quelle]);
  if (warten != null) return warten;
  final lage = quelle.requireValue;

  final buchungen = <Fehlbuchung>[
    for (final b in lage.buchungen)
      (
        id: b.id,
        kontoId: b.kontoId,
        gegenkontoId: b.gegenkontoId,
        typ: b.typ,
        vorzeichen: b.vorzeichen,
        datum: b.datum,
        cent: b.cent,
        kategorie: b.kategorie,
        text: b.text,
      ),
  ];
  final zahlungen = <Fehlzahlung>[
    for (final z in lage.zahlungen)
      (
        id: z.id,
        kontoId: z.kontoId,
        datum: z.datum,
        cent: z.cent,
        zufluss: z.zufluss,
        vertrag: z.vertrag,
        zielkontoId: lage.vertraege[z.vertrag]?.zielkontoId,
        kreditrate: z.kreditrate,
        text: z.text,
      ),
  ];
  final paare = umbuchungspaare(
    buchungen: [
      for (final b in buchungen)
        (
          id: b.id,
          kontoId: b.kontoId,
          gegenkontoId: b.gegenkontoId,
          typ: b.typ,
          vorzeichen: b.vorzeichen,
          datum: b.datum,
          cent: b.cent,
        ),
    ],
    zahlungen: [
      for (final z in zahlungen)
        (
          id: z.id,
          kontoId: z.kontoId,
          datum: z.datum,
          cent: z.cent,
          zufluss: z.zufluss,
          zielkontoId: z.zielkontoId,
          kreditrate: z.kreditrate,
        ),
    ],
    kontoarten: {for (final k in lage.konten) k.id: k.art},
  );
  final konten = <int, Fehlkonto>{
    for (final k in lage.konten)
      k.id: (
        id: k.id,
        art: k.art,
        // Ohne Betrag zählt ein Anfangsdatum nicht als Anfangsstand.
        anfangsstandAm: k.hatAnfangsstand ? k.anfangsstandAm : null,
        geschlossenAm: k.geschlossenAm,
        zielkontoWaehlbar: istSparkonto(k.art) && k.geschlossenAm == null && k.hatAnfangsstand,
      ),
  };
  final fehlend = lage.mehrereKonten
      ? gegenbuchungFehlt(
          buchungen: buchungen,
          paare: paare,
          konten: konten,
          stichtag: lage.stichtag,
        ).toSet()
      : <int>{};
  return AsyncData((
    lage: lage,
    buchungen: buchungen,
    zahlungen: zahlungen,
    paare: paare,
    konten: konten,
    fehlend: fehlend,
  ));
});

/// Die ids der Buchungen, die in einem Paar der [gegenbuchungslageProvider]
/// stehen – eng oder weit, auch mit einer Zahlung als anderer Seite. Der
/// Buchungsdialog bietet daran keine weitere Gegenbuchung an. Lädt und
/// scheitert wie die Lage.
final buchungenInPaarProvider = Provider<AsyncValue<Set<int>>>((ref) {
  final quelle = ref.watch(gegenbuchungslageProvider);
  if (nochNicht<Set<int>>([quelle]) case final warten?) return warten;
  return AsyncData({
    for (final p in quelle.requireValue.paare) ...[
      p.buchungId,
      if (!p.andereIstZahlung) p.andereId,
    ],
  });
});

/// Wie viele Überträge offen sind – für die Bänder in Haushaltsbuch und
/// Budget, die Zeile im Dashboard und die Kontenliste.
///
/// Mit weniger als zwei Konten ist sofort nichts offen; die Lage der Überträge
/// wird dann gar nicht erst gelesen. Sonst lädt er, solange die Lage oder
/// danach die Einordnung lädt, und reicht ihren Fehler weiter.
final offeneUebertraegeProvider = Provider<AsyncValue<OffeneUebertraege>>((ref) {
  const keine = AsyncData<OffeneUebertraege>((eintraege: 0, zeilenJeKonto: {}, zeilen: 0));
  if (!ref.watch(mehrereKontenProvider)) return keine;
  final lage = ref.watch(uebertragslageProvider);
  if (nochNicht<OffeneUebertraege>([lage]) case final warten?) return warten;
  if (!lage.requireValue.mehrereKonten) return keine;
  final alle = ref.watch(einordnungProvider);
  if (nochNicht<OffeneUebertraege>([alle]) case final warten?) return warten;
  return AsyncData(offeneUebertraege(lage.requireValue, alle.requireValue));
});
