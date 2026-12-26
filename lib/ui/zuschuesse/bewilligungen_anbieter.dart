import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/bewilligungen_repository.dart';
import '../../data/posten_repository.dart' show Postenart;
import '../../domain/termine/termine.dart' show Terminart, anlassText;
import '../../domain/zuschuesse/bewilligung.dart';
import '../posten/posten_anbieter.dart';
import '../termine/termine_anbieter.dart' show erledigteTermineProvider;

final bewilligungenRepositoryProvider = Provider<BewilligungenRepository>(
  (ref) => BewilligungenRepository(ref.watch(datenbankProvider)),
);

/// Alle eingetragenen Anträge und Bescheide nach Nummer.
final bewilligungenProvider = StreamProvider<List<Bewilligung>>(
  (ref) => ref.watch(bewilligungenRepositoryProvider).beobachte(),
);

/// Die Nummern der Bewilligungen, deren Weiterantrag abgehakt ist. Ein Haken
/// zu einem früheren Ende zählt nicht: Mit neuem Ende ist es ein neuer Termin.
final abgehakteWeiterantraegeProvider = Provider<AsyncValue<Set<int>>>((ref) {
  final bewilligungen = ref.watch(bewilligungenProvider);
  final erledigt = ref.watch(erledigteTermineProvider);
  final wartet = nochNichtFrisch<Set<int>>([bewilligungen, erledigt]);
  if (wartet != null) return wartet;
  final haken = {
    for (final e in erledigt.requireValue)
      if (e.art == Terminart.weiterantrag.name) (e.kennung, e.anlass),
  };
  return AsyncData({
    for (final b in bewilligungen.requireValue)
      if (b.zeitraum case final z? when haken.contains(('${b.id}', anlassText(z.bis)))) b.id,
  });
});

/// Was am Ende der Bewilligungen zu tun ist, auch Abgehaktes, siehe
/// [weiterantraege].
final weiterantraegeProvider = Provider<AsyncValue<List<Weiterantrag>>>((ref) {
  final bewilligungen = ref.watch(bewilligungenProvider);
  final abgehakt = ref.watch(abgehakteWeiterantraegeProvider);
  final stichtag = ref.watch(stichtagProvider);
  return nochNichtFrisch<List<Weiterantrag>>([bewilligungen, abgehakt]) ??
      AsyncData(weiterantraege(
        bewilligungen.requireValue,
        stichtag: stichtag,
        abgehakt: abgehakt.requireValue,
      ));
});

/// Die Einnahmen, für deren Ende kein eigener Termin nötig ist, siehe
/// [verdeckteEinnahmeEnden].
final verdeckteEinnahmeEndenProvider =
    Provider<AsyncValue<Set<({int einnahmeId, DateTime ende})>>>((ref) {
  final bewilligungen = ref.watch(bewilligungenProvider);
  final abgehakt = ref.watch(abgehakteWeiterantraegeProvider);
  return nochNichtFrisch<Set<({int einnahmeId, DateTime ende})>>([bewilligungen, abgehakt]) ??
      AsyncData(verdeckteEinnahmeEnden(
        bewilligungen.requireValue,
        abgehakt: abgehakt.requireValue,
      ));
});

/// Was die Karte zur verknüpften Einnahme sagt.
sealed class Einnahmebezug {
  const Einnahmebezug();
}

/// Es ist keine Einnahme verknüpft.
class KeineEinnahme extends Einnahmebezug {
  const KeineEinnahme();
}

/// Die verknüpfte Einnahme heißt [name].
class Einnahmename extends Einnahmebezug {
  const Einnahmename(this.name);

  final String name;
}

/// Die verknüpfte Einnahme gibt es nicht mehr – ein gewöhnlicher Zustand, kein
/// Fehler.
class EinnahmeWeg extends Einnahmebezug {
  const EinnahmeWeg();
}

/// Die Einnahmen lassen sich nicht lesen; ob es die verknüpfte gibt, ist offen.
class EinnahmeUnbekannt extends Einnahmebezug {
  const EinnahmeUnbekannt();
}

/// Eine Bewilligung, wie die Karte sie am Stichtag zeigt.
class Bewilligungszeile {
  const Bewilligungszeile({
    required this.bewilligung,
    required this.lage,
    required this.folgebescheid,
    required this.folgebescheidUnklar,
    required this.abgehakt,
    required this.neuerAntrag,
    required this.frueher,
    required this.einnahme,
    required this.hinweise,
  });

  final Bewilligung bewilligung;
  final Bewilligungslage lage;

  /// Der Folgebescheid ist eingetragen und dieser Bewilligung zugeordnet.
  final bool folgebescheid;

  /// Ein Folgebescheid ist da, er kann aber auch zu einer anderen Bewilligung
  /// mit demselben Ende gehören.
  final bool folgebescheidUnklar;

  /// Der Weiterantrag zum jetzigen Ende ist abgehakt.
  final bool abgehakt;

  /// Wann der neue Antrag gestellt ist; `null`, wenn keiner eingetragen ist.
  final DateTime? neuerAntrag;

  /// Steht hinter „Frühere anzeigen“, siehe [istFruehere].
  final bool frueher;
  final Einnahmebezug einnahme;

  /// Worin die Einnahme nicht zum Bescheid passt, siehe [einnahmehinweise].
  final List<String> hinweise;
}

/// Alles, was die Karte „Bewilligte Leistungen“ zeigt.
class Bewilligungsuebersicht {
  const Bewilligungsuebersicht({required this.zeilen, this.einnahmefehler});

  /// In der Reihenfolge der Karte, frühere eingeschlossen.
  final List<Bewilligungszeile> zeilen;

  /// Warum der Vergleich mit den Einnahmen fehlt; `null`, wenn er da ist.
  final Object? einnahmefehler;
}

/// Die Bewilligungen für die Karte am Stichtag.
///
/// Nur ohne die Bewilligungen selbst gibt es keine Übersicht. Lassen sich die
/// Einnahmen nicht lesen, fehlt bloß der Vergleich; lassen sich die Haken nicht
/// lesen, rechnet sie wie ohne Haken. Lädt eine Quelle neu, lädt auch dies: Ihr
/// alter Wert kann zur vorigen Datenbank gehören. Die Übersicht der Einnahmen
/// behält ihn ohne Ladezeichen, deshalb zählen auch ihre Ströme.
final bewilligungsuebersichtProvider = Provider<AsyncValue<Bewilligungsuebersicht>>((ref) {
  final bewilligungen = ref.watch(bewilligungenProvider);
  final haken = ref.watch(abgehakteWeiterantraegeProvider);
  final einnahmen = ref.watch(postenuebersichtProvider(Postenart.einnahme));
  final einnahmequellen = [
    ref.watch(postenzeilenProvider(Postenart.einnahme)),
    ref.watch(betragsstaendeProvider(Postenart.einnahme)),
    ref.watch(intervalleProvider),
    einnahmen,
  ];
  final stichtag = ref.watch(stichtagProvider);

  final einnahmefehler = einnahmequellen.where((q) => q.hasError).firstOrNull?.error;
  final wartet = nochNichtFrisch<Bewilligungsuebersicht>([
    bewilligungen,
    if (!haken.hasError) haken,
    if (einnahmefehler == null) ...einnahmequellen,
  ]);
  if (wartet != null) return wartet;

  return AsyncData(Bewilligungsuebersicht(
    zeilen: _zeilen(
      bewilligungen.requireValue,
      abgehakt: haken.hasError ? const {} : haken.requireValue,
      einnahmen: einnahmefehler == null
          ? {for (final e in einnahmen.requireValue) ?e.posten.id: e}
          : null,
      stichtag: stichtag,
    ),
    einnahmefehler: einnahmefehler,
  ));
});

/// Die Zeilen der Karte; [einnahmen] nach Nummer, `null`, wenn sie sich nicht
/// lesen lassen.
List<Bewilligungszeile> _zeilen(
  List<Bewilligung> alle, {
  required Set<int> abgehakt,
  required Map<int, PostenMitStand>? einnahmen,
  required DateTime stichtag,
}) {
  final folge = folgebescheide(alle, abgehakt: abgehakt);
  final erledigt = erledigteAntraege(alle, stichtag: stichtag);
  final neue = neueAntraege(alle, stichtag: stichtag, abgehakt: abgehakt);
  // An welchem Tag die Beträge zu einer Einnahme schon verglichen sind: Der
  // Satz über mehrere Bescheide steht nur am ersten.
  final verglichen = <(int, DateTime)>{};

  List<String> hinweise(Bewilligung b, PostenMitStand einnahme) {
    final zeitraum = b.zeitraum;
    if (b.art == null || zeitraum == null) return const [];
    final tag = b.lageAm(stichtag) == Bewilligungslage.kuenftig ? zeitraum.von : stichtag;
    final geltende = [
      for (final a in alle)
        if (a.art != null &&
            a.einnahmeId == b.einnahmeId &&
            a.lageAm(tag) == Bewilligungslage.laeuft)
          a,
    ];
    final verlauf = einnahme.verlauf;
    return einnahmehinweise(
      bewilligung: b,
      einnahme: Einnahmestand(
        name: einnahme.posten.bezeichnung,
        monatswert: verlauf.zahlungenProJahr == null ? null : verlauf.monatlichAm(tag),
        gilt: verlauf.abschnittAm(tag) != null,
        beginn: einnahme.posten.beginn,
        ende: einnahme.posten.ende,
      ),
      bewilligteSumme: verglichen.add((b.einnahmeId!, tag)) ? bewilligteSumme(geltende) : null,
      mehrere: geltende.length > 1,
      // Auch wenn offen ist, welche Bewilligung er meint: Er kann erklären,
      // warum die Einnahme weiterläuft.
      folgebescheid: folge.gedeckt.contains(b.id) || folge.unklar.contains(b.id),
      stichtag: stichtag,
    );
  }

  Bewilligungszeile zeile(Bewilligung b) {
    final folgebescheid = folge.gedeckt.contains(b.id);
    final unklar = folge.unklar.contains(b.id);
    final einnahme = einnahmen?[b.einnahmeId];
    return Bewilligungszeile(
      bewilligung: b,
      lage: b.lageAm(stichtag),
      folgebescheid: folgebescheid,
      folgebescheidUnklar: unklar,
      abgehakt: abgehakt.contains(b.id),
      neuerAntrag: neue[b.id],
      frueher: istFruehere(
        b,
        folgebescheid: folgebescheid,
        unklar: unklar,
        antragErledigt: erledigt.contains(b.id),
        stichtag: stichtag,
      ),
      einnahme: b.einnahmeId == null
          ? const KeineEinnahme()
          : einnahmen == null
              ? const EinnahmeUnbekannt()
              : einnahme == null
                  ? const EinnahmeWeg()
                  : Einnahmename(einnahme.posten.bezeichnung),
      hinweise: einnahme == null ? const [] : hinweise(b, einnahme),
    );
  }

  return [for (final b in bewilligungenSortiert(alle, stichtag: stichtag)) zeile(b)];
}
