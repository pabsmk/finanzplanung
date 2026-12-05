import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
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

/// Alle Kredite mit Stand und Aufteilung zum Stichtag.
final kredituebersichtProvider = Provider<AsyncValue<List<KreditMitStand>>>((ref) {
  final kredite = ref.watch(_kreditzeilenProvider);
  final zahlungen = ref.watch(_kreditzahlungenProvider);
  final planjahr = ref.watch(planjahrProvider);
  final stichtag = ref.watch(stichtagProvider);

  for (final quelle in <AsyncValue<Object?>>[kredite, zahlungen]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }
  if (planjahr == null) return const AsyncLoading();

  return AsyncData([
    for (final z in kredite.requireValue)
      () {
        final kredit = Kredit(
          name: z.name,
          kreditsumme: z.kreditsumme,
          zinssatz: z.zinssatz,
          laufzeitMonate: z.laufzeitMonate,
          ersteRate: z.ersteRate,
          erfasstAb: z.erfasstAb,
        );
        final eigene = [
          for (final p in zahlungen.requireValue)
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
        ];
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
