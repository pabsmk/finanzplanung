import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/buchungen_repository.dart';
import '../../data/posten_repository.dart';
import '../../domain/posten/einnahmencheck.dart';
import '../../domain/posten/monatswert.dart';
import '../haushaltsbuch/haushaltsbuch_anbieter.dart';

/// Ein wiederkehrender Posten mit Monatswert und Status zum Stichtag.
class PostenMitStand {
  const PostenMitStand({required this.posten, required this.monatlich, required this.status});

  final Posten posten;

  /// `Betrag × Zahlungen pro Jahr / 12`, unabhängig davon, ob der Posten
  /// gerade läuft.
  final double monatlich;
  final Postenstatus status;
}

final postenRepositoryProvider =
    Provider<PostenRepository>((ref) => PostenRepository(ref.watch(datenbankProvider)));

final _postenProvider = StreamProvider.family<List<Posten>, Postenart>(
  (ref, art) => ref.watch(postenRepositoryProvider).beobachte(art),
);

/// Alle Einnahmen bzw. Ausgaben mit Monatswert und Status zum Stichtag.
final postenuebersichtProvider =
    Provider.family<AsyncValue<List<PostenMitStand>>, Postenart>((ref, art) {
  final posten = ref.watch(_postenProvider(art));
  final intervalle = ref.watch(intervalleProvider);
  final stichtag = ref.watch(stichtagProvider);

  for (final quelle in <AsyncValue<Object?>>[posten, intervalle]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }
  return AsyncData([
    for (final p in posten.requireValue)
      PostenMitStand(
        posten: p,
        monatlich: monatswert(p.betrag, intervalle.requireValue[p.intervall]),
        status: postenstatus(beginn: p.beginn, ende: p.ende, tag: stichtag),
      ),
  ]);
});

/// Die Einnahmen, die am Stichtag laufen: Beendete fehlen, künftige kommen
/// erst mit ihrem Beginn dazu. Szenarien und Zuschüsse rechnen damit – bewusst
/// anders als die Finanzmappe, die jede Zeile von tblEinnahmen zählt. Nach
/// „Betrag ändern ab …“ zählt so nur der Betrag, der gerade gilt.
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
  final einnahmen = ref.watch(_postenProvider(Postenart.einnahme));
  final intervalle = ref.watch(intervalleProvider);
  final buchungen = ref.watch(buchungenProvider);
  final stichtag = ref.watch(stichtagProvider);

  for (final quelle in <AsyncValue<Object?>>[einnahmen, intervalle, buchungen]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }
  return AsyncData(gleicheEinnahmenAb(
    einnahmen: [
      for (final p in einnahmen.requireValue)
        if (p.id != null)
          (
            id: p.id!,
            kategorie: p.kategorie,
            betrag: p.betrag,
            zahlungenProJahr: intervalle.requireValue[p.intervall],
            beginn: p.beginn,
            ende: p.ende,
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

/// Summe der Monatswerte aller am Stichtag aktiven Posten. Für Ausgaben ist
/// das die Summe „Ausgaben“ im Dashboard der Finanzmappe.
double summeAktiv(Iterable<PostenMitStand> posten) => posten
    .where((p) => p.status == Postenstatus.aktiv)
    .fold(0, (summe, p) => summe + p.monatlich);
