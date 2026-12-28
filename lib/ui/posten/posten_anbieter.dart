import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/buchungen_repository.dart';
import '../../data/posten_repository.dart';
import '../../domain/posten/abbuchungscheck.dart';
import '../../domain/posten/betragsverlauf.dart';
import '../../domain/posten/einnahmencheck.dart';
import '../../domain/posten/monatswert.dart';
import '../../domain/termine/zahltermine.dart';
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

/// Die gespeicherten Einnahmen bzw. Ausgaben ohne ihren Betragsverlauf.
final postenzeilenProvider = StreamProvider.family<List<Posten>, Postenart>(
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
  final posten = ref.watch(postenzeilenProvider(art));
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

/// Ein Abschnitt im Betragsverlauf eines Postens als Glied einer Kette.
typedef Postenglied = ({Posten posten, Zahlungsposten glied});

/// Je Posten je Abschnitt seines Betragsverlaufs ein Glied, in der
/// Reihenfolge der Posten: Die Abschnitte eines Postens bilden so eine Kette –
/// über seine Nummer auch neben einem gleichnamigen –, ebenso früher geteilte
/// Einträge. Posten ohne Nummer bleiben außen vor.
List<Postenglied> postenglieder(List<PostenMitStand> posten) => [
      for (final p in posten)
        if (p.posten.id != null)
          for (final a in p.abschnitte)
            (
              posten: p.posten,
              glied: (
                posten: p.posten.id,
                bezeichnung: p.posten.bezeichnung,
                intervall: p.posten.intervall,
                zahlungenProJahr: p.verlauf.zahlungenProJahr,
                betrag: a.betrag,
                beginn: a.beginn,
                ende: a.ende,
              ),
            ),
    ];

/// Die Ketten aus [glieder] mit ihren Zahltagen von [von] bis [bis], beide
/// Tage eingeschlossen ([zahltageJeKette]): je Kette die Nummern ihrer
/// Ausgaben, je Zahltag der Betrag, der dann gilt, und der Index des zahlenden
/// Glieds in [glieder].
List<Ausgabenkette> ausgabenketten(
  List<Postenglied> glieder, {
  required DateTime von,
  required DateTime bis,
}) =>
    [
      for (final k in zahltageJeKette([for (final g in glieder) g.glied], von: von, bis: bis))
        (
          ausgaben: {for (final i in k.glieder) glieder[i].posten.id!},
          abstandMonate: k.abstandMonate,
          zahltage: [
            for (final t in k.tage)
              (tag: t.datum, betrag: glieder[t.glied].glied.betrag, glied: t.glied),
          ],
        ),
    ];

/// Die [ausgabenketten] aller Ausgaben im Zeitraum. Danach werden Zuordnungen
/// gewählt: Solange eine Quelle neu lädt, gehört ihr alter Wert womöglich zur
/// vorigen Datenbank – deshalb wartet dies auf die Ströme selbst und nicht nur
/// auf die Übersicht, die dabei ihren alten Wert behält.
final ausgabenkettenProvider = Provider.autoDispose
    .family<AsyncValue<List<Ausgabenkette>>, ({DateTime von, DateTime bis})>((ref, zeitraum) {
  final ausgaben = ref.watch(postenuebersichtProvider(Postenart.ausgabe));
  return nochNichtFrisch<List<Ausgabenkette>>([
        ref.watch(postenzeilenProvider(Postenart.ausgabe)),
        ref.watch(betragsstaendeProvider(Postenart.ausgabe)),
        ref.watch(intervalleProvider),
        ausgaben,
      ]) ??
      AsyncData(ausgabenketten(
        postenglieder(ausgaben.requireValue),
        von: zeitraum.von,
        bis: zeitraum.bis,
      ));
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

/// Die jüngste Abbuchung im Haushaltsbuch je fester monatlicher Ausgabe, die
/// am Stichtag läuft – nach der Kennung der Ausgabe. Ausgaben ohne passende
/// Buchung fehlen.
final ausgabenabgleichProvider = Provider<AsyncValue<Map<int, Abbuchung>>>((ref) {
  final ausgaben = ref.watch(postenuebersichtProvider(Postenart.ausgabe));
  final buchungen = ref.watch(buchungenProvider);
  final stichtag = ref.watch(stichtagProvider);

  for (final quelle in <AsyncValue<Object?>>[ausgaben, buchungen]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }
  return AsyncData(gleicheAusgabenAb(
    // Nur feste Kosten haben einen verlässlichen Betrag; je Ausgabe zählt der
    // Abschnitt, der am Stichtag gilt.
    ausgaben: [
      for (final p in ausgaben.requireValue)
        if (p.posten.id != null && p.posten.kostenart == kostenartFix)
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
    // Nur genau dieser Typ: Eine Erstattung, eine Umbuchung oder ein
    // unbekannter Typ gleicht keine geplante Ausgabe ab.
    buchungen: [
      for (final b in buchungen.requireValue)
        if (b.typ == buchungstypAusgabe)
          (datum: b.datum, kategorie: b.kategorie, betrag: b.betrag, beschreibung: b.beschreibung),
    ],
    stichtag: stichtag,
  ));
});

/// Wie viele feste Ausgaben mit einem anderen Betrag abgebucht werden als
/// geplant; `null`, solange der Abgleich lädt, fehlschlägt oder leer ist.
final ausgabenAbweichendProvider = Provider<int?>((ref) {
  final abgleich = ref.watch(ausgabenabgleichProvider).value;
  if (abgleich == null || abgleich.isEmpty) return null;
  return abgleich.values.where((a) => a.abweichend).length;
});

/// Zweite Zeile in der Liste, z. B. „Abbuchung Dezember 2026: 1.180,00 €
/// (+30,00 €)“ oder „Abbuchung November 2026 wie geplant“.
String abbuchungText(Abbuchung a) => a.abweichend
    ? 'Abbuchung ${monatLang(a.monat)}: ${euro(a.betrag)} '
        '(${euroMitVorzeichen(a.abweichung)})'
    : 'Abbuchung ${monatLang(a.monat)} wie geplant';

/// Tooltip der zweiten Zeile: ihr Text und die Beschreibung der Buchung.
String abbuchungTooltip(Abbuchung a) {
  final beschreibung = abbuchungsbeschreibung(a.beschreibung);
  if (beschreibung.isEmpty) return abbuchungText(a);
  return '${abbuchungText(a)} · Buchung „$beschreibung“';
}

/// Text des Hinweisbands im Dialog „Ausgabe bearbeiten“.
String abbuchungBandText(Abbuchung a) {
  final richtung = a.abweichung > 0 ? 'mehr' : 'weniger';
  final beschreibung = abbuchungsbeschreibung(a.beschreibung);
  final zusatz = beschreibung.isEmpty ? '' : ' (Buchung „$beschreibung“)';
  return 'Abbuchung ${monatLang(a.monat)}: ${euro(a.betrag)} – '
      '${euro(a.abweichung.abs())} $richtung als geplant$zusatz.';
}

/// Summe der Monatswerte aller am Stichtag aktiven Posten, jeweils mit dem
/// Betrag, der am Stichtag gilt. Für Ausgaben ist das die Summe „Ausgaben“
/// im Dashboard der Finanzmappe.
double summeAktiv(Iterable<PostenMitStand> posten) => posten
    .where((p) => p.status == Postenstatus.aktiv)
    .fold(0, (summe, p) => summe + p.monatlichAmStichtag);
