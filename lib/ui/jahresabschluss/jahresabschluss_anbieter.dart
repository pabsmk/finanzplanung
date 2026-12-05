import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/db/datenbank.dart';
import '../../data/jahresabschluss_repository.dart';
import '../../domain/jahresabschluss/jahresabschluss.dart';
import '../jahresplan/jahresplan_anbieter.dart';
import '../kredite/kredite_anbieter.dart';
import '../steuer/steuer_anbieter.dart';
import '../versicherungen/versicherungen_anbieter.dart';
import '../vermoegen/vermoegen_anbieter.dart';
import '../zaehler/nebenkosten_anbieter.dart';
import 'checkliste.dart';

final jahresabschlussRepositoryProvider = Provider<JahresabschlussRepository>(
  (ref) => JahresabschlussRepository(ref.watch(datenbankProvider)),
);

/// Die archivierten Jahre der Mehrjahresübersicht, ältestes zuerst.
final archivjahreProvider = StreamProvider<List<JahrZeile>>(
  (ref) => ref.watch(jahresabschlussRepositoryProvider).beobachteJahre(),
);

final _erledigtProvider = StreamProvider<Set<String>>(
  (ref) => ref.watch(jahresabschlussRepositoryProvider).beobachteErledigt(),
);

/// Plan und Ist des Planjahres mit Vermögen und den weiteren Jahreswerten.
final jahresabschlussProvider = Provider<AsyncValue<Jahresabschluss>>((ref) {
  final plan = ref.watch(jahresplanProvider);
  final vermoegen = ref.watch(vermoegensuebersichtProvider);
  final kredite = ref.watch(kredituebersichtProvider);
  final sparziele = ref.watch(sparzieluebersichtProvider);
  final nebenkosten = ref.watch(nebenkostenProvider);

  for (final quelle in <AsyncValue<Object?>>[plan, vermoegen, kredite, sparziele, nebenkosten]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }

  final v = vermoegen.requireValue;
  final nk = nebenkosten.requireValue;
  // Die Steuerschätzung des Planjahres – ohne Lohn und Renten sagt sie nichts aus.
  final planjahr = ref.watch(planjahrProvider);
  // Der Versicherungscheck hält den Abschluss nicht auf.
  final versicherungen = ref.watch(versicherungsuebersichtProvider).value;
  final steuer =
      planjahr == null ? null : ref.watch(steueruebersichtFuerProvider(planjahr)).value;
  return AsyncData(berechneJahresabschluss(
    plan: plan.requireValue,
    gesamtvermoegen: v.gesamt,
    liquide: v.liquide,
    schulden: v.verbindlichkeiten,
    zinskosten: kredite.requireValue.fold(0, (summe, k) => summe + k.stand.zinsenImPlanjahr),
    tilgung: kredite.requireValue.fold(0, (summe, k) => summe + k.stand.tilgungImPlanjahr),
    versicherungsbeitraege: versicherungen?.check.beitraegeJahr,
    steuerErgebnis: steuer != null && steuer.hatEinkuenfte ? steuer.schaetzung.erstattung : null,
    nebenkostenErgebnis: nk.positionen.isEmpty ? null : nk.ergebnis.ergebnis,
    sparzieleAngespart:
        sparziele.requireValue.ziele.fold(0, (summe, z) => summe + z.ziel.bereitsGespart),
  ));
});

Jahreswerte jahreswerteAus(JahrZeile z) => Jahreswerte(
      jahr: z.jahr,
      einnahmen: z.einnahmen,
      ausgaben: z.ausgaben,
      gesamtvermoegen: z.gesamtvermoegen,
      schulden: z.schulden,
      steuerErgebnis: z.steuerErgebnis,
      nebenkostenErgebnis: z.nebenkostenErgebnis,
      zinskosten: z.zinskosten,
      notiz: z.notiz,
    );

/// Archivierte Jahre und das laufende Planjahr mit ihren Kennzahlen.
final mehrjahresuebersichtProvider = Provider<AsyncValue<Mehrjahresuebersicht>>((ref) {
  final archiv = ref.watch(archivjahreProvider);
  final abschluss = ref.watch(jahresabschlussProvider);
  final einstellungen = ref.watch(einstellungenProvider);

  for (final quelle in <AsyncValue<Object?>>[archiv, abschluss, einstellungen]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }

  const inflation = Einstellung.inflationProzent;
  final prozent = double.tryParse(einstellungen.requireValue[inflation.schluessel] ?? '') ??
      double.parse(inflation.vorgabe!);
  return AsyncData(berechneMehrjahresuebersicht(
    archiv: [for (final z in archiv.requireValue) jahreswerteAus(z)],
    laufend: abschluss.requireValue.jahreswerte,
    inflation: prozent / 100,
  ));
});

/// Stand der Checkliste zum Jahreswechsel.
class Checklistenstand {
  const Checklistenstand({required this.jahr, required this.erledigt});

  /// Die Liste gehört zum Wechsel von [jahr] auf das Jahr danach.
  final int jahr;

  /// Schlüssel der abgehakten Aufgaben, siehe [checkliste].
  final Set<String> erledigt;

  int get gesamt => checkliste.length;

  int get anzahlErledigt => checkliste.where((a) => erledigt.contains(a.schluessel)).length;

  double get fortschritt =>
      checklistenFortschritt(checkliste.map((a) => erledigt.contains(a.schluessel)));
}

/// Die Checkliste; `null`, solange Einstellungen und Haken laden.
final checklistenstandProvider = Provider<Checklistenstand?>((ref) {
  final erledigt = ref.watch(_erledigtProvider).value;
  final einstellungen = ref.watch(einstellungenProvider).value;
  final planjahr = ref.watch(planjahrProvider);
  if (erledigt == null || einstellungen == null || planjahr == null) return null;
  return Checklistenstand(
    jahr: int.tryParse(einstellungen[Einstellung.checklisteJahr.schluessel] ?? '') ?? planjahr,
    erledigt: erledigt,
  );
});
