import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
import '../../data/konten_repository.dart';
import '../../data/kontoabgleiche_repository.dart';
import '../../data/kredite_repository.dart' show gezahltVonPerson1, gezahltVonPerson2;
import '../../data/zahlungen_repository.dart';
import '../../domain/konten/konten.dart';
import '../../domain/konten/kontostand.dart';
import 'haushaltsbuch_anbieter.dart';

final kontenRepositoryProvider =
    Provider<KontenRepository>((ref) => KontenRepository(ref.watch(datenbankProvider)));

/// Alle Konten nach (position, id), offen und geschlossen.
final kontenProvider = StreamProvider<List<KontoZeile>>(
  (ref) => ref.watch(kontenRepositoryProvider).beobachteKonten(),
);

/// Das Konto aus der Umstellung; Daten mit null, wenn es keines gibt.
/// Lädt, solange [kontenProvider] lädt; dessen Fehler reicht es weiter.
final bestandskontoProvider = Provider<AsyncValue<KontoZeile?>>((ref) => ref
    .watch(kontenProvider)
    .whenData((konten) => _mitId(konten, bestandskontoId(_kerne(konten)))));

/// Die Vorgabe für neue Eingaben ([hauptkontoId]); Ladezustand wie
/// [bestandskontoProvider].
final hauptkontoProvider = Provider<AsyncValue<KontoZeile?>>((ref) => ref
    .watch(kontenProvider)
    .whenData((konten) => _mitId(konten, hauptkontoId(_kerne(konten)))));

/// „Mehrere Konten“: mindestens zwei Zeilen in konten, offen oder
/// geschlossen. Solange die Konten laden oder nicht lesbar sind: false – die
/// Oberfläche bleibt dann wie mit einem Konto.
final mehrereKontenProvider = Provider<bool>((ref) {
  final konten = ref.watch(kontenProvider);
  // Riverpod behält beim Neuladen und bei einem Fehler den alten Wert; der
  // zählt dann nicht.
  if (konten.isLoading || konten.hasError) return false;
  return (konten.value?.length ?? 0) >= 2;
});

/// Der Anfangsstand eines Kontos für die Rechnungen; `null`, solange Betrag
/// oder Datum fehlen – ein halber Anfangsstand gilt wie keiner.
Kontoanfang? kontoanfangVon(KontoZeile k) => k.anfangsstand == null || k.anfangsstandAm == null
    ? null
    : (stand: k.anfangsstand!, am: nurDatum(k.anfangsstandAm!));

/// Ob mindestens ein Konto, offen oder geschlossen, einen Anfangsstand mit
/// Betrag und Datum hat. Erst dann erscheint, was Konten voraussetzt. Solange
/// die Konten laden oder nicht lesbar sind: false – wie bei
/// [mehrereKontenProvider] zählt ein alter Wert dann nicht.
final kontoMitAnfangsstandProvider = Provider<bool>((ref) {
  final konten = ref.watch(kontenProvider);
  if (konten.isLoading || konten.hasError) return false;
  return (konten.value ?? const <KontoZeile>[]).any((k) => kontoanfangVon(k) != null);
});

final kontoabgleicheRepositoryProvider = Provider<KontoabgleicheRepository>(
    (ref) => KontoabgleicheRepository(ref.watch(datenbankProvider)));

/// Alle Abgleiche nach (konto_id, datum).
final kontoabgleicheProvider = StreamProvider<List<KontoabgleichZeile>>(
    (ref) => ref.watch(kontoabgleicheRepositoryProvider).beobachteAbgleiche());

/// Je Konto-id seine Abgleiche in der Reihenfolge von [abgleiche], mit dem
/// Tag ohne Uhrzeit; ein Konto ohne Abgleich fehlt. Jeder Aufruf liefert neue
/// Listen.
Map<int, List<Kontoabgleich>> abgleicheNachKonto(Iterable<KontoabgleichZeile> abgleiche) {
  final ergebnis = <int, List<Kontoabgleich>>{};
  for (final a in abgleiche) {
    ergebnis
        .putIfAbsent(a.kontoId, () => [])
        .add((id: a.id, datum: nurDatum(a.datum), kontostand: a.kontostand));
  }
  return ergebnis;
}

/// Das eigene Konto einer Buchung oder Zahlung mit der Kontospalte [kontoId]:
/// Eine leere Kontospalte gehört zum Konto aus der Umstellung [bestand]; ohne
/// dieses hat sie kein Konto.
int? eigenesKonto(int? kontoId, int? bestand) =>
    bestand == null ? kontoId : kontoVon(kontoId, bestand);

/// Alle Einlesevorgänge nach id.
final importlaeufeProvider = StreamProvider<List<ImportlaufZeile>>((ref) {
  final db = ref.watch(datenbankProvider);
  return (db.select(db.importlaeufe)..orderBy([(l) => OrderingTerm.asc(l.id)])).watch();
});

/// Je Konto-id seine Bewegungen; jedes Konto aus [konten] hat einen Eintrag.
///
/// Eine Buchung oder Zahlung zählt nur bei ihrem eigenen Konto, leer beim
/// Konto aus der Umstellung. Das Gegenkonto ändert keinen Stand: Die andere
/// Seite einer Umbuchung ist ihre eigene Zeile. Ohne Konto aus der Umstellung
/// fehlen Zeilen ohne Konto; Zeilen mit unbekannter Konto-id (auch 0) fehlen
/// überall.
Map<int, List<Kontobewegung>> bewegungenJeKonto(
  List<KontoZeile> konten,
  List<BuchungZeile> buchungen,
  List<ZahlungZeile> zahlungen,
) {
  final bestand = bestandskontoId(_kerne(konten));
  final ergebnis = <int, List<Kontobewegung>>{for (final k in konten) k.id: []};
  for (final b in buchungen) {
    ergebnis[eigenesKonto(b.kontoId, bestand)]?.add(kontobewegungAusBuchung(b));
  }
  for (final z in zahlungen) {
    ergebnis[eigenesKonto(z.kontoId, bestand)]?.add(kontobewegungAusZahlung(z));
  }
  return ergebnis;
}

/// Was die Konten-Ansichten über ein Konto wissen müssen.
class Kontostandinfo {
  const Kontostandinfo({
    required this.konto,
    required this.anfang,
    required this.bewegungen,
    required this.abgleiche,
    required this.standHeute,
    required this.abgestimmtBis,
    required this.abweichungen,
    required this.gleicheAbweichungCent,
    required this.davor,
    required this.nachSchliessung,
    required this.eingelesenBis,
  });

  final KontoZeile konto;

  /// Nur wenn Anfangsstand und Anfangsdatum gesetzt sind.
  final Kontoanfang? anfang;

  /// Die Bewegungen des Kontos, unsortiert.
  final List<Kontobewegung> bewegungen;

  /// Die Abgleiche des Kontos nach Tag.
  final List<Kontoabgleich> abgleiche;

  /// Der rechnerische Stand am Stichtag.
  final double? standHeute;
  final DateTime? abgestimmtBis;

  /// Die Abgleiche ab dem Anfangsdatum, die abweichen, nach Tag.
  final List<({DateTime datum, int cent})> abweichungen;
  final int? gleicheAbweichungCent;

  /// Bewegungen vor dem Anfangsdatum.
  final int davor;

  /// Bewegungen nach dem Tag der Schließung.
  final int nachSchliessung;

  /// Das späteste Ende der Einlesevorgänge des Kontos mit dem Dateinamen
  /// dieses Vorgangs; `null` ohne Einlesevorgang.
  final ({DateTime bis, String datei})? eingelesenBis;

  /// Kein Abgleich stimmt: „abgestimmt bis“ ist der Vortag des Anfangsdatums.
  bool get abgestimmtBisAnfang => anfang != null && abgestimmtBis == plusTage(anfang!.am, -1);
}

/// Kontostand, Abgleich und Einlesestand je Konto-id; jedes Konto aus
/// [kontenProvider] hat einen Eintrag. Solange eine Quelle noch keinen Wert
/// hatte, lädt er; bei einem Fehler einer Quelle reicht er ihn weiter. Lädt
/// eine Quelle mit altem Wert neu, rechnet er mit dem alten weiter – das
/// zeigt [kontostaendeLadenProvider]. Die Planrechnungen lesen ihn nicht.
final kontostaendeProvider = Provider<AsyncValue<Map<int, Kontostandinfo>>>((ref) {
  final konten = ref.watch(kontenProvider);
  final buchungen = ref.watch(buchungenProvider);
  final zahlungen = ref.watch(alleZahlungenProvider);
  final abgleiche = ref.watch(kontoabgleicheProvider);
  final laeufe = ref.watch(importlaeufeProvider);
  final stichtag = nurDatum(ref.watch(stichtagProvider));
  final warten =
      nochNicht<Map<int, Kontostandinfo>>([konten, buchungen, zahlungen, abgleiche, laeufe]);
  if (warten != null) return warten;

  final liste = konten.requireValue;
  final bewegungen = bewegungenJeKonto(liste, buchungen.requireValue, zahlungen.requireValue);
  final abgleicheJeKonto = abgleicheNachKonto(abgleiche.requireValue);
  final eingelesen = <int, ImportlaufZeile>{};
  for (final l in laeufe.requireValue) {
    final bisher = eingelesen[l.kontoId];
    final spaeter = bisher == null ||
        l.bis.isAfter(bisher.bis) ||
        (l.bis == bisher.bis && l.id > bisher.id);
    if (spaeter) eingelesen[l.kontoId] = l;
  }

  return AsyncData({
    for (final k in liste)
      k.id: () {
        final eigene = bewegungen[k.id]!;
        final anfang = kontoanfangVon(k);
        final kontoabgleiche = (abgleicheJeKonto[k.id] ?? <Kontoabgleich>[])
          ..sort((a, b) {
            final tag = a.datum.compareTo(b.datum);
            return tag != 0 ? tag : a.id.compareTo(b.id);
          });
        final geschlossen = k.geschlossenAm == null ? null : nurDatum(k.geschlossenAm!);
        final lauf = eingelesen[k.id];
        return Kontostandinfo(
          konto: k,
          anfang: anfang,
          bewegungen: eigene,
          abgleiche: kontoabgleiche,
          standHeute: kontostandAm(anfang, eigene, stichtag),
          abgestimmtBis: abgestimmtBis(anfang, eigene, kontoabgleiche),
          abweichungen: [
            for (final a in kontoabgleiche)
              if (abweichungCent(anfang, eigene, a) case final cent? when cent != 0)
                (datum: a.datum, cent: cent),
          ],
          gleicheAbweichungCent: gleicheAbweichung(anfang, eigene, kontoabgleiche),
          davor: anfang == null
              ? 0
              : eigene.where((b) => nurDatum(b.datum).isBefore(anfang.am)).length,
          nachSchliessung: geschlossen == null
              ? 0
              : eigene.where((b) => nurDatum(b.datum).isAfter(geschlossen)).length,
          eingelesenBis: lauf == null ? null : (bis: nurDatum(lauf.bis), datei: lauf.dateiname),
        );
      }(),
  });
});

/// Wahr, solange eine Quelle von [kontostaendeProvider] lädt – auch mit altem
/// Wert. Wer gegen frische Stände rechnen muss, sperrt damit „Speichern“.
final kontostaendeLadenProvider = Provider<bool>((ref) => [
      ref.watch(kontenProvider),
      ref.watch(buchungenProvider),
      ref.watch(alleZahlungenProvider),
      ref.watch(kontoabgleicheProvider),
      ref.watch(importlaeufeProvider),
    ].any((q) => q.isLoading));

/// Der Name des Kontos, ein geschlossenes mit „(geschlossen am TT.MM.JJJJ)“.
String kontoAnzeige(KontoZeile k) {
  final geschlossen = k.geschlossenAm;
  return geschlossen == null ? k.name : '${k.name} (geschlossen am ${datumText(geschlossen)})';
}

/// Die Anzeige zu einer gespeicherten Konto-id; „unbekanntes Konto“, wenn
/// [konten] sie nicht kennt.
String kontoAnzeigeZuId(int id, Iterable<KontoZeile> konten) {
  for (final k in konten) {
    if (k.id == id) return kontoAnzeige(k);
  }
  return 'unbekanntes Konto';
}

/// Der Inhaber eines Kontos als Personenname; „Gemeinsam“ und jeder andere
/// gespeicherte Wert stehen, wie sie sind.
String inhaberAnzeige(String inhaber, (String, String) personennamen) => switch (inhaber) {
      gezahltVonPerson1 => personennamen.$1,
      gezahltVonPerson2 => personennamen.$2,
      _ => inhaber,
    };

List<Kontokern> _kerne(List<KontoZeile> konten) => [for (final k in konten) k.kern];

KontoZeile? _mitId(List<KontoZeile> konten, int? id) {
  if (id == null) return null;
  for (final k in konten) {
    if (k.id == id) return k;
  }
  return null;
}
