import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
import '../../data/konten_repository.dart';
import '../../data/vertraege_repository.dart' show zahlungsartVertrag;
import '../../data/zahlungen_repository.dart' show kontobewegungAusZahlung;
import '../../domain/konten/konten.dart';
import '../../domain/konten/kontostand.dart';
import '../../domain/konten/umbuchungspaare.dart';
import 'haushaltsbuch_anbieter.dart';
import 'konten_anbieter.dart';

/// Die andere Seite eines Umbuchungspaars: eine Buchung ([zahlung] false) oder
/// eine Zahlung, mit ihrem Konto, ihrem Tag und ihrem Betrag mit dem
/// Vorzeichen auf diesem Konto (wie [Kontobewegung.betrag]).
typedef Gegenseite = ({int id, bool zahlung, int kontoId, DateTime datum, double betrag});

/// Je Buchung, die in einem engen Paar steht, ihre Gegenseite. Bei zwei
/// Buchungen stehen beide als Schlüssel da; eine Zahlung ist nie Schlüssel,
/// weil ihre id mit der einer Buchung zusammenfallen kann.
///
/// Nur enge Paare zählen: Löschen, Umstellen beim Kontowechsel und das
/// Info-Band sollen nur ein Paar mitnehmen, dessen Seiten nah beieinanderliegen.
/// Das Kästchen „Gegenbuchung anlegen“ prüft zusätzlich
/// `buchungenInPaarProvider`, der alle Paare kennt, eng und weit. Das Zielkonto
/// eines Vertrags braucht erst das weite Fenster und wird deshalb hier nicht
/// gelesen.
///
/// Solange eine Quelle noch keinen Wert hatte, lädt er; den ersten Fehler der
/// Quellen reicht er weiter. Lädt eine Quelle mit altem Wert neu, rechnet er
/// mit dem alten weiter.
final gegenseitenProvider = Provider<AsyncValue<Map<int, Gegenseite>>>((ref) {
  final buchungen = ref.watch(buchungenProvider);
  final zahlungen = ref.watch(alleZahlungenProvider);
  final konten = ref.watch(kontenProvider);
  final warten = nochNicht<Map<int, Gegenseite>>([buchungen, zahlungen, konten]);
  if (warten != null) return warten;

  final kontoliste = konten.requireValue;
  final bestand = bestandskontoId([for (final k in kontoliste) k.kern]);
  // Ohne Konto aus der Umstellung hat eine Zeile ohne Kontospalte kein Konto
  // und nimmt an keinem Paar teil.
  int? kontoDer(int? kontoId) => bestand == null ? kontoId : kontoVon(kontoId, bestand);

  final buchungenNachId = <int, (BuchungZeile, int)>{};
  for (final b in buchungen.requireValue) {
    final konto = kontoDer(b.kontoId);
    if (konto != null) buchungenNachId[b.id] = (b, konto);
  }
  final zahlungenNachId = <int, (ZahlungZeile, int)>{};
  for (final z in zahlungen.requireValue) {
    final konto = kontoDer(z.kontoId);
    if (konto != null) zahlungenNachId[z.id] = (z, konto);
  }

  final paare = umbuchungspaare(
    buchungen: [
      for (final (b, konto) in buchungenNachId.values)
        (
          id: b.id,
          kontoId: konto,
          gegenkontoId: b.gegenkontoId == gegenkontoKeines ? null : b.gegenkontoId,
          typ: b.typ,
          vorzeichen: kontovorzeichen(b.typ),
          datum: b.datum,
          cent: centVon(b.betrag.abs()),
        ),
    ],
    zahlungen: [
      for (final (z, konto) in zahlungenNachId.values)
        (
          id: z.id,
          kontoId: konto,
          datum: z.datum,
          cent: centVon(z.betrag.abs()),
          zufluss: z.zufluss,
          zielkontoId: null,
          kreditrate: z.zahlungsart != zahlungsartVertrag,
        ),
    ],
    kontoarten: {for (final k in kontoliste) k.id: k.art},
  );

  Gegenseite alsBuchung(int id) {
    final (b, konto) = buchungenNachId[id]!;
    final bewegung = kontobewegungAusBuchung(b);
    return (
      id: id,
      zahlung: false,
      kontoId: konto,
      datum: bewegung.datum,
      betrag: bewegung.betrag,
    );
  }

  Gegenseite alsZahlung(int id) {
    final (z, konto) = zahlungenNachId[id]!;
    final bewegung = kontobewegungAusZahlung(z);
    return (id: id, zahlung: true, kontoId: konto, datum: bewegung.datum, betrag: bewegung.betrag);
  }

  final ergebnis = <int, Gegenseite>{};
  for (final p in paare) {
    if (p.weit) continue;
    if (p.andereIstZahlung) {
      ergebnis[p.buchungId] = alsZahlung(p.andereId);
    } else {
      ergebnis[p.buchungId] = alsBuchung(p.andereId);
      ergebnis[p.andereId] = alsBuchung(p.buchungId);
    }
  }
  return AsyncData(ergebnis);
});
