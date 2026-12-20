import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;

import '../../app/anbieter.dart';
import '../../data/db/datenbank.dart';
import '../../data/vertraege_repository.dart';
import '../../domain/posten/monatswert.dart' show rhythmusMonate;
import '../../domain/termine/zahltermine.dart';
import '../../domain/verlauf/verlauf.dart';
import '../../domain/vertraege/vertragsfristen.dart';
import '../../domain/vertraege/vertragslauf.dart';
import '../../domain/vertraege/zahlungscheck.dart';

/// Ein Vertrag mit allen daraus berechneten Werten – eine Zeile von
/// tblVertraege einschließlich der berechneten Spalten.
class VertragMitStand {
  const VertragMitStand({
    required this.vertrag,
    required this.beitraege,
    required this.lauf,
    required this.fristen,
    required this.zahlungen,
    this.beitragstermin,
  });

  final VertragZeile vertrag;

  /// Die Beitragsänderungen des Vertrags, die früheste zuerst.
  final List<BeitragsaenderungZeile> beitraege;

  /// Der Vertrag über die Zeit; Beträge, Abschnitte und Laufzeit kommen von
  /// hier.
  final Vertragslauf lauf;
  final Vertragsfristen fristen;
  final Zahlungsstand zahlungen;

  /// Nächster Zahltag eines vierteljährlich, halbjährlich oder jährlich
  /// zahlenden Vertrags, an dem ein Beitrag über 0 gilt; `null`, wenn keiner
  /// ansteht.
  final Beitragstermin? beitragstermin;

  /// Tag unter dem Intervall in der Liste: die Fälligkeit des Zahlungschecks,
  /// ohne Zahlung der Beitragstermin; nur bei Rhythmus.
  DateTime? get naechsterBeitragstag => rhythmusMonate(lauf.zahlungenProJahr) == null
      ? null
      : zahlungen.naechsteFaelligkeit ?? beitragstermin?.datum;

  /// Ob der Status „Aktiv“ ist – nur der Status, nicht ob der Vertrag zählt.
  bool get statusAktiv => vertrag.status == _statusAktiv;
}

/// Im Rumpf von [VertragMitStand] verdeckt der Getter die Konstante.
const _statusAktiv = statusAktiv;

final vertraegeRepositoryProvider =
    Provider<VertraegeRepository>((ref) => VertraegeRepository(ref.watch(datenbankProvider)));

final _vertragszeilenProvider = StreamProvider<List<VertragZeile>>(
  (ref) => ref.watch(vertraegeRepositoryProvider).beobachteVertraege(),
);

final _vertragszahlungenProvider = StreamProvider<List<ZahlungZeile>>(
  (ref) => ref.watch(vertraegeRepositoryProvider).beobachteZahlungen(),
);

/// Die erfassten Zahlungen des Vertrags mit der id [vertragId] als Zeilen,
/// neueste zuerst (am selben Tag die zuletzt erfasste zuerst); `null`,
/// solange Verträge oder Zahlungen noch keinen Wert haben oder es den Vertrag
/// nicht gibt. Liest dieselben Ströme wie die Übersicht; die Zahlungen hängen
/// über den Namen am Vertrag.
final vertragszahlungszeilenProvider =
    Provider.family<List<ZahlungZeile>?, int>((ref, vertragId) {
  final vertraege = ref.watch(_vertragszeilenProvider);
  final zahlungen = ref.watch(_vertragszahlungenProvider);
  if (!vertraege.hasValue || !zahlungen.hasValue) return null;
  final vertrag = vertraege.requireValue.where((v) => v.id == vertragId).firstOrNull;
  if (vertrag == null) return null;
  return [
    for (final z in zahlungen.requireValue)
      if (z.zuordnung == vertrag.name) z,
  ]..sort((a, b) {
      final nachDatum = b.datum.compareTo(a.datum);
      return nachDatum != 0 ? nachDatum : b.id.compareTo(a.id);
    });
});

/// Alle Beitragsänderungen, nach Vertrag und dann nach dem Tag, ab dem sie
/// gelten.
final beitragsaenderungenProvider = StreamProvider<List<BeitragsaenderungZeile>>(
  (ref) => ref.watch(vertraegeRepositoryProvider).beobachteBeitragsaenderungen(),
);

/// Die Datenbank-Ströme, aus denen [vertragsuebersichtProvider] Verträge,
/// Zahlungen und Beitragsänderungen liest. Wer nach einem Schreiben den neuen
/// Stand der Verträge braucht, lädt diese neu und wartet, bis jeder wieder
/// einen Wert hat: Die Übersicht allein neu zu laden rechnete nur mit dem
/// alten Stand der Ströme. Beim Neuladen behalten die Ströme ihren Wert, die
/// Übersicht fällt also nicht in einen Ladezustand.
final List<ProviderBase<AsyncValue<Object?>>> vertragsquellen = [
  _vertragszeilenProvider,
  _vertragszahlungenProvider,
  beitragsaenderungenProvider,
];

/// Alle Verträge mit Beitragsverlauf, Kündigungsfristen und Zahlungscheck zum
/// Stichtag.
final vertragsuebersichtProvider = Provider<AsyncValue<List<VertragMitStand>>>((ref) {
  final vertraege = ref.watch(_vertragszeilenProvider);
  final zahlungen = ref.watch(_vertragszahlungenProvider);
  final beitraege = ref.watch(beitragsaenderungenProvider);
  final einstellungen = ref.watch(einstellungenProvider);
  final intervalle = ref.watch(intervalleProvider);
  final stichtag = ref.watch(stichtagProvider);

  for (final quelle in <AsyncValue<Object?>>[
    vertraege,
    zahlungen,
    beitraege,
    einstellungen,
    intervalle,
  ]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }

  int einstellung(Einstellung e) => int.parse(einstellungen.requireValue[e.schluessel]!);
  final warnfrist = einstellung(Einstellung.warnfristTage);
  final toleranz = einstellung(Einstellung.toleranzZahlungTage);
  // Ohne lesbares Planjahr lässt sich keine Frist rechnen; die Seite sagt dann,
  // was in den Einstellungen steht, statt an einer Ausnahme zu scheitern.
  final planjahrText = einstellungen.requireValue[Einstellung.planjahr.schluessel];
  final planjahr = planjahrText == null ? null : int.tryParse(planjahrText);
  if (planjahr == null) return AsyncError(PlanjahrUnlesbar(planjahrText), StackTrace.current);

  final liste = <VertragMitStand>[];
  for (final v in vertraege.requireValue) {
    // Beitragsänderungen gehören über die id zum Vertrag, nicht über den
    // Namen: So bleiben sie beim Umbenennen bei ihm.
    final beitraegeDesVertrags = [
      for (final b in beitraege.requireValue)
        if (b.vertragId == v.id) b,
    ];
    final lauf = Vertragslauf(
      betrag: v.betrag,
      zahlungenProJahr: intervalle.requireValue[v.intervall],
      beginn: v.beginn,
      endetAm: v.endetAm,
      statusAktiv: v.status == statusAktiv,
      staende: [
        for (final b in beitraegeDesVertrags) Stand(gueltigAb: b.gueltigAb, wert: b.betrag),
      ],
      stichtag: stichtag,
      planjahr: planjahr,
      toleranzTage: toleranz,
    );
    final stand = berechneZahlungsstand(
      betrag: v.betrag,
      zahlungenProJahr: intervalle.requireValue[v.intervall],
      aktiv: lauf.zaehlt,
      zahlungen: [
        for (final z in zahlungen.requireValue)
          if (z.zuordnung == v.name) (datum: z.datum, betrag: z.betrag),
      ],
      stichtag: stichtag,
      planjahr: planjahr,
      toleranzTage: toleranz,
      ende: v.endetAm,
      abweichungFuerZahlung: lauf.abweichungFuerZahlung,
      betragstoleranz: v.betragstoleranz,
    );
    // Ohne erfasste Zahlung nennt „Vertragsjahr beginnt am“ den Zahltag, erst
    // ohne beides der Beginn. An einem Tag ohne Beitrag ist nichts zu zahlen.
    final termin = naechsterBeitragstermin(
      zahlungenProJahr: lauf.zahlungenProJahr,
      laeuft: lauf.laeuftAmStichtag,
      beginn: v.beginn,
      vertragsjahrAb: v.laufzeitAb,
      endetAm: v.endetAm,
      letzteZahlung: stand.letzteZahlung,
      stichtag: stichtag,
    );
    liste.add(VertragMitStand(
      vertrag: v,
      beitraege: beitraegeDesVertrags,
      lauf: lauf,
      fristen: berechneVertragsfristen(
        beginn: v.beginn,
        mindestlaufzeitMonate: v.mindestlaufzeitMonate,
        verlaengerungMonate: v.verlaengerungMonate,
        kuendigungsfristMonate: v.kuendigungsfristMonate,
        aktiv: v.status == statusAktiv,
        stichtag: stichtag,
        warnfristTage: warnfrist,
        endetAm: v.endetAm,
        jederzeitKuendbar: v.jederzeitKuendbar ?? false,
        fristGeprueftBis: v.fristGeprueftBis,
        kuendigungsfristTage: v.kuendigungsfristTage,
        laufzeitAb: v.laufzeitAb,
      ),
      zahlungen: stand,
      beitragstermin:
          termin == null || lauf.betragAm(termin.datum) <= 0.005 ? null : termin,
    ));
  }
  return AsyncData(liste);
});
