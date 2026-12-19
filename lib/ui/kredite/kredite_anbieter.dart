import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../data/db/datenbank.dart';
import '../../data/kredite_repository.dart';
import '../../domain/kredite/aufteilung.dart';
import '../../domain/kredite/kreditrechner.dart';
import '../../domain/kredite/tilgungsplan.dart';

/// Ein Kredit mit seinen Zahlungen und allen daraus berechneten Werten –
/// eine Zeile von tblKredite samt Aufteilung nach Personen.
class KreditMitStand {
  const KreditMitStand({
    required this.zeile,
    required this.kredit,
    required this.zahlungen,
    required this.stand,
    required this.aufteilung,
  });

  /// Gespeicherte Eingaben.
  final KreditZeile zeile;

  /// Dieselben Eingaben in der Form, die die Rechenlogik erwartet.
  final Kredit kredit;
  final List<Kreditzahlung> zahlungen;
  final KreditStand stand;
  final Kreditaufteilung aufteilung;
}

final krediteRepositoryProvider =
    Provider<KrediteRepository>((ref) => KrediteRepository(ref.watch(datenbankProvider)));

final _kreditzeilenProvider = StreamProvider<List<KreditZeile>>(
  (ref) => ref.watch(krediteRepositoryProvider).beobachteKredite(),
);

final _kreditzahlungenProvider = StreamProvider<List<ZahlungZeile>>(
  (ref) => ref.watch(krediteRepositoryProvider).beobachteZahlungen(),
);

/// Die erfassten Zahlungen des Kredits mit der id [kreditId] als Zeilen,
/// neueste zuerst (am selben Tag die zuletzt erfasste zuerst); `null`,
/// solange Kredite oder Zahlungen noch keinen Wert haben oder es den Kredit
/// nicht gibt. Liest dieselben Ströme wie die Übersicht, damit
/// [kreditdatenLadenProvider] auch diese Liste abdeckt.
final kreditzahlungszeilenProvider =
    Provider.family<List<ZahlungZeile>?, int>((ref, kreditId) {
  final kredite = ref.watch(_kreditzeilenProvider);
  final zahlungen = ref.watch(_kreditzahlungenProvider);
  if (!kredite.hasValue || !zahlungen.hasValue) return null;
  final kredit = kredite.requireValue.where((k) => k.id == kreditId).firstOrNull;
  if (kredit == null) return null;
  return [
    for (final z in zahlungen.requireValue)
      if (z.zuordnung == kredit.name) z,
  ]..sort((a, b) {
      final nachDatum = b.datum.compareTo(a.datum);
      return nachDatum != 0 ? nachDatum : b.id.compareTo(a.id);
    });
});

/// Ob die Kredite oder ihre Zahlungen gerade laden oder neu laden – nach dem
/// Neuöffnen der Datenbank zeigen sie bis dahin noch die Werte der vorigen.
final kreditdatenLadenProvider = Provider<bool>((ref) =>
    ref.watch(_kreditzeilenProvider).isLoading | ref.watch(_kreditzahlungenProvider).isLoading);

/// Die Datenbank-Ströme, aus denen [kredituebersichtProvider] Kredite und
/// ihre Zahlungen liest. Wer nach einem Schreiben den neuen Stand der Kredite
/// braucht, lädt diese neu und wartet, bis jeder wieder einen Wert hat: Die
/// Übersicht allein neu zu laden rechnete nur mit dem alten Stand der Ströme.
/// Beim Neuladen behalten die Ströme ihren Wert, die Übersicht fällt also
/// nicht in einen Ladezustand.
final List<ProviderBase<AsyncValue<Object?>>> kreditquellen = [
  _kreditzeilenProvider,
  _kreditzahlungenProvider,
];

/// Alle Kredite mit Stand und Aufteilung zum Stichtag.
final kredituebersichtProvider = Provider<AsyncValue<List<KreditMitStand>>>((ref) {
  final kredite = ref.watch(_kreditzeilenProvider);
  final zahlungen = ref.watch(_kreditzahlungenProvider);
  final planjahr = ref.watch(planjahrProvider);
  final einstellungen = ref.watch(einstellungenProvider);
  final stichtag = ref.watch(stichtagProvider);

  for (final quelle in <AsyncValue<Object?>>[kredite, zahlungen]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }
  if (planjahr == null) {
    // Nur solange die Einstellungen noch nie geladen haben, wird gewartet;
    // sonst endete die Übersicht in einem Ladekreis, der nie aufhört.
    if (einstellungen.hasError) return AsyncError(einstellungen.error!, einstellungen.stackTrace!);
    if (!einstellungen.hasValue) return const AsyncLoading();
    return AsyncError(
      PlanjahrUnlesbar(einstellungen.requireValue[Einstellung.planjahr.schluessel]),
      StackTrace.current,
    );
  }

  return AsyncData([
    for (final z in kredite.requireValue)
      () {
        final (kredit, eigene) = _kreditMitZahlungen(z, zahlungen.requireValue);
        final stand =
            berechneKredit(kredit, stichtag: stichtag, planjahr: planjahr, zahlungen: eigene);
        return KreditMitStand(
          zeile: z,
          kredit: kredit,
          zahlungen: eigene,
          stand: stand,
          aufteilung: berechneAufteilung(
            anteilPerson1: z.anteilPerson1,
            monatsrate: stand.monatsrate,
            restschuldIst: stand.restschuldIst,
            zahlungen: eigene,
            stichtag: stichtag,
          ),
        );
      }(),
  ]);
});

/// Restschuld aller Kredite zum Tag [tag] – so, wie sie an jenem Tag stand:
/// gerechnet nur mit den Zahlungen bis dahin. Für den Stichtag dieselbe Summe
/// wie aus [kredituebersichtProvider].
final restschuldZumTagProvider = Provider.family<AsyncValue<double>, DateTime>((ref, tag) {
  final kredite = ref.watch(_kreditzeilenProvider);
  final zahlungen = ref.watch(_kreditzahlungenProvider);

  for (final quelle in <AsyncValue<Object?>>[kredite, zahlungen]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }

  final bis = nurDatum(tag);
  // Ausdrücklich gefiltert – die Restschuld darf nicht davon abhängen, wie
  // `berechneKredit` spätere Zahlungen behandelt.
  final bisDahin = [for (final p in zahlungen.requireValue) if (!p.datum.isAfter(bis)) p];
  var summe = 0.0;
  for (final z in kredite.requireValue) {
    final (kredit, eigene) = _kreditMitZahlungen(z, bisDahin);
    // Das Planjahr bestimmt nur Zinsen und Tilgung im Jahr, nicht die Restschuld.
    summe += berechneKredit(kredit, stichtag: bis, planjahr: bis.year, zahlungen: eigene)
        .restschuldIst;
  }
  return AsyncData(summe);
});

/// Eine Zeile von tblKredite und die ihr zugeordneten unter [zahlungen] in
/// der Form, die die Rechenlogik erwartet.
(Kredit, List<Kreditzahlung>) _kreditMitZahlungen(KreditZeile z, List<ZahlungZeile> zahlungen) =>
    (
      Kredit(
        name: z.name,
        kreditsumme: z.kreditsumme,
        zinssatz: z.zinssatz,
        laufzeitMonate: z.laufzeitMonate,
        ersteRate: z.ersteRate,
        erfasstAb: z.erfasstAb,
      ),
      [
        for (final p in zahlungen)
          if (p.zuordnung == z.name)
            Kreditzahlung(
              datum: p.datum,
              betrag: p.betrag,
              sondertilgung: p.zahlungsart == zahlungsartSondertilgung,
              gezahltVon: switch (p.gezahltVon) {
                gezahltVonPerson1 => Zahler.person1,
                gezahltVonPerson2 => Zahler.person2,
                _ => Zahler.gemeinsam,
              },
            ),
      ],
    );

/// Tilgungsplan des Kredits mit dieser id; `null`, solange die Kredite laden
/// oder wenn es den Kredit nicht mehr gibt.
final tilgungsplanProvider = Provider.family<Tilgungsplan?, int>((ref, kreditId) {
  final kredite = ref.watch(kredituebersichtProvider).value;
  final kredit = kredite?.where((k) => k.zeile.id == kreditId).firstOrNull;
  if (kredit == null) return null;
  return berechneTilgungsplan(
    kredit.kredit,
    stichtag: ref.watch(stichtagProvider),
    zahlungen: kredit.zahlungen,
  );
});

/// Anzeigenamen der beiden Personen; die Vorgabe sind ihre Rollen.
final personennamenProvider = Provider<(String, String)>((ref) {
  final personen = ref.watch(personenProvider).value ?? const [];
  String name(String rolle) =>
      personen.where((p) => p.person == rolle).firstOrNull?.name ?? rolle;
  return (name(gezahltVonPerson1), name(gezahltVonPerson2));
});
