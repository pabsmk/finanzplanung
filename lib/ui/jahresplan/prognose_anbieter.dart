/// Die Summe der geführten Konten, ihr Vergleich mit dem Anfangssaldo, die
/// Prognose des Kontostands und die Überleitung zum Haushaltsbuch.
///
/// Die Anbieter bauen nur die Eingaben aus den Tabellen; gerechnet wird in
/// lib/domain. Sie lesen Konten, Abgleiche, Buchungen und Zahlungen selbst und
/// nicht über `kontostaendeProvider`, der auch die Einlesevorgänge liest –
/// sonst rechnete der Jahresplan nach jedem Einlesen neu. Solange eine Quelle
/// noch keinen Wert hatte, laden sie; den ersten Fehler einer Quelle reichen
/// sie weiter.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
import '../../data/konten_repository.dart';
import '../../data/vertraege_repository.dart' show zahlungsartVertrag;
import '../../data/zahlungen_repository.dart';
import '../../domain/jahresplan/einmalige_posten.dart' show UeberfaelligerPosten;
import '../../domain/jahresplan/prognose.dart';
import '../../domain/konten/konten.dart';
import '../../domain/konten/kontensumme.dart';
import '../../domain/konten/kontostand.dart';
import '../../domain/konten/umbuchungspaare.dart';
import '../haushaltsbuch/haushaltsbuch_anbieter.dart';
import '../haushaltsbuch/konten_anbieter.dart';
import '../vertraege/vertraege_anbieter.dart';
import 'jahresplan_anbieter.dart';

/// Was die Summen der Konten brauchen, einmal aus den Tabellen gebaut.
typedef _Kontenlage = ({
  List<KontoZeile> konten,
  List<Summenkonto> summenkonten,
  Map<int, List<Kontobewegung>> bewegungen,
  Map<int, List<Kontoabgleich>> abgleiche,
  List<BuchungZeile> buchungen,
  List<ZahlungZeile> zahlungen,
});

final _kontenlageProvider = Provider<AsyncValue<_Kontenlage>>((ref) {
  final konten = ref.watch(kontenProvider);
  final abgleiche = ref.watch(kontoabgleicheProvider);
  final buchungen = ref.watch(buchungenProvider);
  final zahlungen = ref.watch(alleZahlungenProvider);
  final offen = nochNicht<_Kontenlage>([konten, abgleiche, buchungen, zahlungen]);
  if (offen != null) return offen;

  final liste = konten.requireValue;
  return AsyncData((
    konten: liste,
    // Alle Konten, offen und geschlossen: Auch ein geschlossenes gehört zur
    // Summe, bis sein Stand ausgeglichen ist.
    summenkonten: [
      for (final k in liste)
        (id: k.id, name: k.name, anfang: kontoanfangVon(k), geschlossenAm: k.geschlossenAm),
    ],
    bewegungen: bewegungenJeKonto(liste, buchungen.requireValue, zahlungen.requireValue),
    abgleiche: abgleicheNachKonto(abgleiche.requireValue),
    buchungen: buchungen.requireValue,
    zahlungen: zahlungen.requireValue,
  ));
});

/// Die Summe der geführten Konten am Ende von [tag] (`kontensummeAm`): je
/// Konto der rechnerische Stand und der Stand laut Bank, die Kreditkarte mit
/// negativem Stand. Für den Jahresabschluss und den Vergleich mit dem
/// Anfangssaldo.
final kontensummeAmProvider =
    Provider.family<AsyncValue<Kontensumme>, DateTime>((ref, tag) {
  final lage = ref.watch(_kontenlageProvider);
  final offen = nochNicht<Kontensumme>([lage]);
  if (offen != null) return offen;

  final l = lage.requireValue;
  return AsyncData(kontensummeAm(nurDatum(tag), l.summenkonten, l.bewegungen, l.abgleiche));
});

/// Die Konten im Planjahr [jahr]: ihre Summen am 31.12. des Vorjahres und an
/// den zwölf Monatsenden, dazu je Monat, was Prognose und Überleitung aus dem
/// Haushaltsbuch brauchen.
class Kontenjahr {
  const Kontenjahr({
    required this.jahr,
    required this.konten,
    required this.vorjahresende,
    required this.monatsenden,
    required this.istAufEigeneKonten,
    required this.zuflussZahlungen,
  });

  final int jahr;

  /// Alle Konten, offen und geschlossen, wie sie in die Summen eingehen.
  final List<Summenkonto> konten;

  /// Die Summe am 31.12. des Vorjahres – der Stand, mit dem das Jahr beginnt.
  final Kontensumme vorjahresende;

  /// Januar bis Dezember die Summe am Monatsende.
  final List<Kontensumme> monatsenden;

  /// Januar bis Dezember in Euro, was das Haushaltsbuch als Ausgabe zählt, das
  /// aber auf einem der Konten geblieben ist: Ausgaben mit Gegenkonto und
  /// Zahlungen auf einen Vertrag mit Zielkonto. Einnahmen und Erstattungen mit
  /// Gegenkonto und Eingänge aus solchen Zahlungen stehen mit Minus. Gegen- und
  /// Zielkonto zählen nur an Tagen, an denen sie zur Summe gehören und nicht
  /// schon vorher geschlossen wurden; am Schließtag selbst zählen sie noch.
  /// Steht die Gegenseite im Haushaltsbuch – als Umbuchungspaar mit einer
  /// Buchung auf dem Gegenkonto bzw. mit einem Zugang auf dem Zielkonto –,
  /// zählt das Konto auch nach dem Schließen; ob es zur Summe gehört, sagt
  /// weiter der eigene Buchungstag.
  final List<double> istAufEigeneKonten;

  /// Januar bis Dezember in Euro die Zahlungen, die als Eingang aufs Konto
  /// kamen.
  final List<double> zuflussZahlungen;

  /// Januar bis Dezember die rechnerische Summe am Monatsende; `null`, wo es
  /// keine vollständige gibt.
  List<double?> get summen => [for (final k in monatsenden) k.rechnerisch];
}

/// Die Konten im Planjahr ([Kontenjahr]).
///
/// Eine Buchung geht in die Ausgaben auf eigene Konten ein, wenn sie nicht
/// neutral ist und ihr Gegenkonto ein anderes geführtes Konto ist, das am
/// Buchungstag noch Geld aufnimmt: Es zählt an diesem Tag zur Summe und wurde
/// nicht schon vor ihm geschlossen – am Schließtag selbst nimmt es noch auf.
/// Sie zählt mit dem umgekehrten Vorzeichen ihrer Bewegung auf dem eigenen
/// Konto, denn was dort abgeht, kommt dort an. Ein Gegenkonto, das noch nicht
/// zählt oder schon geschlossen ist, das eigene Konto oder „kein Gegenkonto“
/// heißt: Das Geld hat die Summe verlassen oder ist nie hinausgegangen. Liegt
/// nach dem Schließen doch Geld auf dem Konto, meldet das die Summe als
/// geschlossenes Konto mit Stand.
///
/// Eine Zahlung geht ein, wenn sie auf einen Vertrag gebucht ist – nicht auf
/// einen Kredit gleichen Namens –, dessen Zielkonto ein anderes als das
/// Zahlungskonto ist und am Zahlungstag ebenso noch Geld aufnimmt. Haben
/// mehrere Verträge den Namen der Zahlung, gilt ein Zielkonto nur, wenn alle
/// dasselbe nennen; sonst lässt sich die Zahlung keinem zuordnen.
///
/// Steht die Gegenseite im Haushaltsbuch, gilt das Schließen nicht: Bildet
/// die Buchung ein Umbuchungspaar (`umbuchungspaare`, eng oder weit) mit einer
/// Buchung auf ihrem Gegenkonto, oder die Zahlung eines mit einem Zugang auf
/// ihrem Zielkonto, ist das Geld dort angekommen, auch wenn das Konto vor dem
/// Buchungstag geschlossen wurde – etwa weil die Gegenbuchung am Schließtag
/// steht und die Bank die Abbuchung erst danach bucht. Ein Paar mit einem
/// Zugang auf einem anderen Konto genügt nicht. Ob das Konto am Buchungstag
/// zur Summe gehört, entscheidet weiter der eigene Buchungstag; der Betrag
/// fällt in dessen Monat. Die Paare entstehen wie für „Gegenbuchung fehlt“,
/// eine Zahlung aber mit dem Zielkonto, mit dem sie hier bewertet wird; sie
/// werden nur gerechnet, wenn ein Konto geschlossen ist.
final kontenjahrProvider = Provider<AsyncValue<Kontenjahr>>((ref) {
  final lage = ref.watch(_kontenlageProvider);
  final vertraege = ref.watch(vertragsuebersichtProvider);
  final planjahr = ref.watch(planjahrProvider);
  final offen = nochNicht<Kontenjahr>([lage, vertraege]);
  if (offen != null) return offen;
  if (planjahr == null) return const AsyncLoading();

  final l = lage.requireValue;
  final anfaenge = {for (final k in l.summenkonten) k.id: k.anfang};
  final geschlossen = {for (final k in l.summenkonten) k.id: k.geschlossenAm};
  final bestand = bestandskontoId([for (final k in l.konten) k.kern]);
  final zielkonten = _zielkontenNachName([for (final v in vertraege.requireValue) v.vertrag]);
  // Ohne geschlossenes Konto kommt es auf die Gegenseite nicht an.
  final gegenseite = l.summenkonten.any((k) => k.geschlossenAm != null)
      ? _kontoDerGegenseite(l, bestand, zielkonten)
      : _ohneGegenseite;
  // Ein unbekanntes Konto, auch „kein Gegenkonto“, hat keinen Anfang und zählt nie.
  // Am Schließtag nimmt ein Konto noch Geld auf – eingelesen wird bis
  // einschließlich dieses Tags –, ab dem Tag danach nicht mehr; es sei denn,
  // die Gegenseite steht im Haushaltsbuch auf ihm.
  bool nimmtAuf(int kontoId, DateTime tag, int? kontoDerGegenseite) =>
      kontozustandAm(anfaenge[kontoId], tag) == Kontozustand.zaehlt &&
      (kontoDerGegenseite == kontoId ||
          !geschlossenAmTag(geschlossen[kontoId], plusTage(tag, -1)));

  final eigeneCent = List<int>.filled(12, 0);
  final zuflussCent = List<int>.filled(12, 0);
  for (final b in l.buchungen) {
    final tag = nurDatum(b.datum);
    if (tag.year != planjahr || buchungswirkung(b.typ) == Buchungswirkung.neutral) continue;
    final gegen = b.gegenkontoId;
    if (gegen == null ||
        gegen == eigenesKonto(b.kontoId, bestand) ||
        !nimmtAuf(gegen, tag, gegenseite.buchungen[b.id])) {
      continue;
    }
    eigeneCent[tag.month - 1] -= centVon(kontobewegungAusBuchung(b).betrag);
  }
  for (final z in l.zahlungen) {
    final tag = nurDatum(z.datum);
    if (tag.year != planjahr) continue;
    if (zahlungsvorzeichen(z.zufluss) > 0) zuflussCent[tag.month - 1] += centVon(z.betrag);
    if (z.zahlungsart != zahlungsartVertrag) continue;
    final ziel = zielkonten[z.zuordnung];
    if (ziel == null ||
        ziel == eigenesKonto(z.kontoId, bestand) ||
        !nimmtAuf(ziel, tag, gegenseite.zahlungen[z.id])) {
      continue;
    }
    eigeneCent[tag.month - 1] -= centVon(kontobewegungAusZahlung(z).betrag);
  }

  Kontensumme summe(DateTime tag) =>
      kontensummeAm(tag, l.summenkonten, l.bewegungen, l.abgleiche);
  return AsyncData(Kontenjahr(
    jahr: planjahr,
    konten: l.summenkonten,
    vorjahresende: summe(DateTime.utc(planjahr - 1, 12, 31)),
    monatsenden: [for (var m = 1; m <= 12; m++) summe(eomonth(DateTime.utc(planjahr, m)))],
    istAufEigeneKonten: [for (final c in eigeneCent) c / 100],
    zuflussZahlungen: [for (final c in zuflussCent) c / 100],
  ));
});

/// Je Vertragsname das Zielkonto – nur, wenn alle Verträge dieses Namens
/// dasselbe nennen.
Map<String, int> _zielkontenNachName(Iterable<VertragZeile> vertraege) {
  final jeName = <String, Set<int?>>{};
  for (final v in vertraege) {
    jeName.putIfAbsent(v.name, () => {}).add(v.zielkontoId);
  }
  return {
    for (final MapEntry(key: name, value: ziele) in jeName.entries)
      if (ziele.length == 1 && ziele.single != null) name: ziele.single!,
  };
}

/// Je Buchung bzw. Zahlung (nach id) das Konto ihrer Gegenseite.
typedef _Gegenseiten = ({Map<int, int> buchungen, Map<int, int> zahlungen});

const _Gegenseiten _ohneGegenseite = (buchungen: {}, zahlungen: {});

/// Je Buchung, die mit einer anderen Buchung ein Umbuchungspaar bildet (eng
/// oder weit), das Konto der anderen; je Zahlung, die mit einem Zugang ein
/// Paar bildet, das Konto des Zugangs. Die Paare entstehen aus denselben
/// Eingaben wie für „Gegenbuchung fehlt“: Eine Zeile, deren Konto sich nicht
/// bestimmen lässt, nimmt nicht teil; eine Zahlung nennt das Zielkonto, mit
/// dem die Überleitung sie selbst bewertet.
_Gegenseiten _kontoDerGegenseite(_Kontenlage l, int? bestand, Map<String, int> zielkonten) {
  final bekannt = {for (final k in l.konten) k.id};
  int? kontoDer(int? kontoId) => switch (eigenesKonto(kontoId, bestand)) {
        final konto? when bekannt.contains(konto) => konto,
        _ => null,
      };
  final buchungen = <Paarbuchung>[
    for (final b in l.buchungen)
      if (kontoDer(b.kontoId) case final konto?)
        (
          id: b.id,
          kontoId: konto,
          gegenkontoId: b.gegenkontoId == gegenkontoKeines ? null : b.gegenkontoId,
          typ: b.typ,
          vorzeichen: kontovorzeichen(b.typ),
          datum: nurDatum(b.datum),
          cent: centVon(b.betrag.abs()),
        ),
  ];
  final paare = umbuchungspaare(
    buchungen: buchungen,
    zahlungen: [
      for (final z in l.zahlungen)
        if (kontoDer(z.kontoId) case final konto?)
          (
            id: z.id,
            kontoId: konto,
            datum: nurDatum(z.datum),
            cent: centVon(z.betrag.abs()),
            zufluss: z.zufluss,
            zielkontoId: z.zahlungsart == zahlungsartVertrag ? zielkonten[z.zuordnung] : null,
            kreditrate: z.zahlungsart != zahlungsartVertrag,
          ),
    ],
    kontoarten: {for (final k in l.konten) k.id: k.art},
  );

  final kontoDerBuchung = {for (final b in buchungen) b.id: b.kontoId};
  final ergebnis = (buchungen: <int, int>{}, zahlungen: <int, int>{});
  for (final p in paare) {
    if (p.andereIstZahlung) {
      ergebnis.zahlungen[p.andereId] = kontoDerBuchung[p.buchungId]!;
    } else {
      ergebnis.buchungen[p.buchungId] = kontoDerBuchung[p.andereId]!;
      ergebnis.buchungen[p.andereId] = kontoDerBuchung[p.buchungId]!;
    }
  }
  return ergebnis;
}

/// Der Vergleich des Anfangssaldos des Planjahres mit der Summe der Konten
/// am 31.12. des Vorjahres (`anfangssaldoVergleich`). Der Anfangssaldo
/// ändert sich dabei nie. Lädt, solange Planjahr oder Anfangssaldo laden.
final anfangssaldoVergleichProvider = Provider<AsyncValue<Anfangssaldovergleich>>((ref) {
  final planjahr = ref.watch(planjahrProvider);
  final anfangssaldo = ref.watch(anfangssaldoProvider);
  final stichtag = ref.watch(stichtagProvider);
  if (planjahr == null || anfangssaldo == null) return const AsyncLoading();
  final summe = ref.watch(kontensummeAmProvider(DateTime.utc(planjahr - 1, 12, 31)));
  final offen = nochNicht<Anfangssaldovergleich>([summe]);
  if (offen != null) return offen;

  return AsyncData(anfangssaldoVergleich(
    anfangssaldo: anfangssaldo,
    summe: summe.requireValue,
    stichtag: stichtag,
  ));
});

/// Die Prognose des Kontostands an den zwölf Monatsenden des Planjahres
/// (`berechneKontostandprognose`): vorbeigegangene Monate aus der Summe der
/// Konten, danach mit dem Plan fortgeschrieben; überfällige einmalige Posten
/// im laufenden Monat. Daten mit `null`, solange kein vorbeigegangener Monat
/// eine vollständige Summe hat – etwa ohne Konto mit Anfangsstand.
final kontostandprognoseProvider = Provider<AsyncValue<List<double>?>>((ref) {
  final plan = ref.watch(jahresplanProvider);
  final konten = ref.watch(kontenjahrProvider);
  final ueberfaellig = ref.watch(ueberfaelligePostenProvider);
  final stichtag = ref.watch(stichtagProvider);
  final offen = nochNicht<List<double>?>([plan, konten, ueberfaellig]);
  if (offen != null) return offen;
  final p = plan.requireValue;
  final k = konten.requireValue;
  // Beide lesen das Planjahr; nur derselbe Stand passt zusammen.
  if (p.jahr != k.jahr) return const AsyncLoading();

  return AsyncData(berechneKontostandprognose(
    p,
    stichtag,
    k.summen,
    ueberfaellig: _ueberfaellig(ueberfaellig.requireValue),
  ));
});

/// Was überfällige einmalige Posten im laufenden Monat an der Prognose ändern
/// (`prognosenachtrag`); Daten mit `null`, wenn nichts. Dieselben Quellen und
/// dieselbe Prüfung des Jahres wie [kontostandprognoseProvider].
final prognosenachtragProvider = Provider<AsyncValue<Prognosenachtrag?>>((ref) {
  final plan = ref.watch(jahresplanProvider);
  final konten = ref.watch(kontenjahrProvider);
  final ueberfaellig = ref.watch(ueberfaelligePostenProvider);
  final stichtag = ref.watch(stichtagProvider);
  final offen = nochNicht<Prognosenachtrag?>([plan, konten, ueberfaellig]);
  if (offen != null) return offen;
  final p = plan.requireValue;
  final k = konten.requireValue;
  if (p.jahr != k.jahr) return const AsyncLoading();

  return AsyncData(
    prognosenachtrag(p, stichtag, k.summen, _ueberfaellig(ueberfaellig.requireValue)),
  );
});

/// Die überfälligen Posten so, wie die Prognose sie braucht. Überfällig ist
/// nur ein Posten mit Fälligkeit.
List<UeberfaelligerPosten> _ueberfaellig(List<AbrechnungZeile> liste) =>
    [for (final a in liste) (faelligAm: a.faelligAm!, betrag: a.betrag)];

/// Die Überleitung zwischen der Summe der Konten und dem Haushaltsbuch im
/// Planjahr (`ueberleitung`). Daten mit `null` genau dann, wenn es keine
/// Prognose gibt.
final ueberleitungProvider = Provider<AsyncValue<Ueberleitung?>>((ref) {
  final plan = ref.watch(jahresplanProvider);
  final konten = ref.watch(kontenjahrProvider);
  final stichtag = ref.watch(stichtagProvider);
  final offen = nochNicht<Ueberleitung?>([plan, konten]);
  if (offen != null) return offen;
  final p = plan.requireValue;
  final k = konten.requireValue;
  if (p.jahr != k.jahr) return const AsyncLoading();

  return AsyncData(ueberleitung(
    plan: p,
    stichtag: stichtag,
    konten: k.konten,
    vorjahresende: k.vorjahresende,
    monatsenden: k.monatsenden,
    istAufEigeneKonten: k.istAufEigeneKonten,
    zuflussZahlungen: k.zuflussZahlungen,
  ));
});
