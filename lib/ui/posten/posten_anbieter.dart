import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/buchungen_repository.dart';
import '../../data/posten_repository.dart';
import '../../domain/posten/betragsverlauf.dart';
import '../../domain/posten/einnahmencheck.dart';
import '../../domain/posten/monatswert.dart';
import '../../domain/verlauf/verlauf.dart';
import '../haushaltsbuch/haushaltsbuch_anbieter.dart';

/// Ein wiederkehrender Posten mit seinem Betragsverlauf und dem Status zum
/// Stichtag.
class PostenMitStand {
  const PostenMitStand({
    required this.posten,
    required this.verlauf,
    required this.status,
    required this.stichtag,
  });

  /// Der Eintrag; sein Betrag gilt ab Beginn.
  final Posten posten;
  final Betragsverlauf verlauf;
  final Postenstatus status;
  final DateTime stichtag;

  Zerlegung<double> get zerlegung => verlauf.zerlegung;
  List<Postenabschnitt> get abschnitte => verlauf.abschnitte;
  List<Stand<double>> get staende => verlauf.staende;
  double get betragAmStichtag => verlauf.betragAm(stichtag);
  double get monatlichAmStichtag => verlauf.monatlichAm(stichtag);
  Postenabschnitt? get abschnittAmStichtag => verlauf.abschnittAm(stichtag);

  /// Die nächste Betragsänderung nach dem Stichtag; ruhende zählen nicht.
  Stand<double>? get naechsterStand => verlauf.naechsterNach(stichtag);
}

final postenRepositoryProvider =
    Provider<PostenRepository>((ref) => PostenRepository(ref.watch(datenbankProvider)));

final _postenProvider = StreamProvider.family<List<Posten>, Postenart>(
  (ref, art) => ref.watch(postenRepositoryProvider).beobachte(art),
);

/// Die Betragsänderungen der Einnahmen bzw. Ausgaben je Posten-id.
final betragsstaendeProvider = StreamProvider.family<Map<int, List<Stand<double>>>, Postenart>(
  (ref, art) => ref.watch(postenRepositoryProvider).beobachteStaende(art),
);

/// Alle Einnahmen bzw. Ausgaben mit Betragsverlauf und Status zum Stichtag.
/// Nur hier werden Posten zerlegt; alle anderen Leser rechnen damit.
final postenuebersichtProvider =
    Provider.family<AsyncValue<List<PostenMitStand>>, Postenart>((ref, art) {
  final posten = ref.watch(_postenProvider(art));
  final staende = ref.watch(betragsstaendeProvider(art));
  final intervalle = ref.watch(intervalleProvider);
  final stichtag = ref.watch(stichtagProvider);

  for (final quelle in <AsyncValue<Object?>>[posten, staende, intervalle]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }
  return AsyncData([
    for (final p in posten.requireValue)
      PostenMitStand(
        posten: p,
        verlauf: Betragsverlauf(
          betrag: p.betrag,
          zahlungenProJahr: intervalle.requireValue[p.intervall],
          beginn: p.beginn,
          ende: p.ende,
          staende: staende.requireValue[p.id] ?? const [],
        ),
        status: postenstatus(beginn: p.beginn, ende: p.ende, tag: stichtag),
        stichtag: stichtag,
      ),
  ]);
});

/// Die Einnahmen, die am Stichtag laufen: Beendete fehlen, künftige kommen
/// erst mit ihrem Beginn dazu. Szenarien und Zuschüsse rechnen damit – bewusst
/// anders als die Finanzmappe, die jede Zeile von tblEinnahmen zählt. Sie
/// zählen mit dem Betrag, der am Stichtag gilt.
final aktiveEinnahmenProvider = Provider<AsyncValue<List<PostenMitStand>>>(
  (ref) => ref.watch(postenuebersichtProvider(Postenart.einnahme)).whenData(
        (einnahmen) => [
          for (final p in einnahmen)
            if (p.status == Postenstatus.aktiv) p,
        ],
      ),
);

/// Der jüngste Eingang im Haushaltsbuch je monatlicher Einnahme, die am
/// Stichtag läuft – nach der Kennung der Einnahme. Einnahmen ohne passende
/// Buchung fehlen.
final einnahmenabgleichProvider = Provider<AsyncValue<Map<int, Eingang>>>((ref) {
  final einnahmen = ref.watch(postenuebersichtProvider(Postenart.einnahme));
  final buchungen = ref.watch(buchungenProvider);
  final stichtag = ref.watch(stichtagProvider);

  for (final quelle in <AsyncValue<Object?>>[einnahmen, buchungen]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }
  return AsyncData(gleicheEinnahmenAb(
    // Je Einnahme nur der Abschnitt, der am Stichtag gilt: Ein Eingang aus
    // einem Monat vor diesem Betrag wird nicht verglichen.
    einnahmen: [
      for (final p in einnahmen.requireValue)
        if (p.posten.id != null)
          if (p.abschnittAmStichtag case final a?)
            (
              id: p.posten.id!,
              kategorie: p.posten.kategorie,
              betrag: a.betrag,
              zahlungenProJahr: p.verlauf.zahlungenProJahr,
              beginn: a.beginn,
              ende: a.ende,
            ),
    ],
    buchungen: [
      for (final b in buchungen.requireValue)
        if (b.typ == buchungstypEinnahme)
          (datum: b.datum, kategorie: b.kategorie, betrag: b.betrag),
    ],
    stichtag: stichtag,
  ));
});

/// Wie viele Einnahmen mit einem anderen Betrag eingehen als geplant; `null`,
/// solange sich keine mit dem Haushaltsbuch vergleichen lässt.
final einnahmenAbweichendProvider = Provider<int?>((ref) {
  final abgleich = ref.watch(einnahmenabgleichProvider).value;
  if (abgleich == null || abgleich.isEmpty) return null;
  return abgleich.values.where((e) => e.abweichend).length;
});

/// Beschreibt einen Eingang in einer Zeile, z. B. „Eingang November 2026:
/// 1.127,51 € (+40,65 €)“.
String eingangText(Eingang eingang) => eingang.abweichend
    ? 'Eingang ${monatLang(eingang.monat)}: ${euro(eingang.betrag)} '
        '(${euroMitVorzeichen(eingang.abweichung)})'
    : 'Eingang ${monatLang(eingang.monat)} wie geplant';

/// Summe der Monatswerte aller am Stichtag aktiven Posten, jeweils mit dem
/// Betrag, der am Stichtag gilt. Für Ausgaben ist das die Summe „Ausgaben“
/// im Dashboard der Finanzmappe.
double summeAktiv(Iterable<PostenMitStand> posten) => posten
    .where((p) => p.status == Postenstatus.aktiv)
    .fold(0, (summe, p) => summe + p.monatlichAmStichtag);
