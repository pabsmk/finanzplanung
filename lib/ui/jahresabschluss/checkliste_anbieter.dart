import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../data/db/datenbank.dart';
import '../../domain/jahresabschluss/abrechnungsvorschlaege.dart';
import '../../domain/jahresabschluss/checklistenpruefung.dart';
import '../../domain/jahresabschluss/jahresabschluss.dart';
import '../../domain/konten/kontensumme.dart';
import '../../domain/vermoegen/jahresendstand.dart';
import '../einstellungen/einstellungen_anbieter.dart';
import '../haushaltsbuch/haushaltsbuch_anbieter.dart';
import '../haushaltsbuch/konten_anbieter.dart' show kontenProvider, kontoabgleicheProvider;
import '../jahresplan/jahresplan_anbieter.dart';
import '../jahresplan/prognose_anbieter.dart' show kontensummeAmProvider;
import '../kredite/kredite_anbieter.dart';
import '../steuer/erklaerungen_anbieter.dart' show steuerpostenProvider;
import '../vermoegen/vermoegen_anbieter.dart';
import '../zaehler/zaehler_anbieter.dart';
import 'checkliste.dart';
import 'jahresabschluss_anbieter.dart';

/// Schlüssel der von Hand abgehakten Aufgaben.
final erledigteAufgabenProvider = StreamProvider<Set<String>>(
  (ref) => ref.watch(jahresabschlussRepositoryProvider).beobachteErledigt(),
);

/// Stand der Checkliste zum Jahreswechsel.
class Checklistenstand {
  const Checklistenstand({
    required this.jahr,
    required this.erledigt,
    this.pruefung = Checklistenpruefung.leer,
    this.pruefungGeladen = true,
  });

  /// Die Liste gehört zum Wechsel von [jahr] auf das Jahr danach.
  final int jahr;

  /// Schlüssel der von Hand abgehakten Aufgaben, siehe [checkliste].
  final Set<String> erledigt;

  /// Was die App selbst erkennt und ausblendet.
  final Checklistenpruefung pruefung;

  /// `false`, solange die Quellen der Erkennung noch laden.
  final bool pruefungGeladen;

  /// Die Aufgaben ohne die ausgeblendeten.
  List<Checklistenaufgabe> get sichtbar => [
        for (final a in checkliste)
          if (!pruefung.ausgeblendet.containsKey(a.schluessel)) a,
      ];

  /// Ob die Aufgabe von Hand abgehakt ist.
  bool vonHand(Checklistenaufgabe a) => erledigt.contains(a.schluessel);

  /// Ob die App die Aufgabe als erledigt ansieht.
  bool erkannt(Checklistenaufgabe a) => pruefung.befunde[a.schluessel]?.erkannt ?? false;

  bool istErledigt(Checklistenaufgabe a) => vonHand(a) || erkannt(a);

  int get gesamt => sichtbar.length;

  int get anzahlErledigt => sichtbar.where(istErledigt).length;

  /// Haken von Hand über alle Aufgaben, auch ausgeblendete.
  int get anzahlVonHand => checkliste.where(vonHand).length;

  double get fortschritt => checklistenFortschritt(sichtbar.map(istErledigt));
}

/// Das Jahr der Liste: gemerkt nach dem Abschluss, sonst das Planjahr.
int _checklistenjahr(Map<String, String> einstellungen, int planjahr) =>
    int.tryParse(einstellungen[Einstellung.checklisteJahr.schluessel] ?? '') ?? planjahr;

// Rohe Tabellenströme: Die Übersichten von Zählern und Krediten rechnen
// Prognosen und Tilgungspläne, die die Erkennung nicht braucht.
final _zaehlerProvider = StreamProvider<List<ZaehlerZeile>>(
  (ref) => ref.watch(zaehlerRepositoryProvider).beobachteZaehler(),
);

final _ablesungenProvider = StreamProvider<List<ZaehlerstandZeile>>(
  (ref) => ref.watch(zaehlerRepositoryProvider).beobachteStaende(),
);

final _sparzieleProvider = StreamProvider<List<SparzielZeile>>(
  (ref) => ref.watch(vermoegenRepositoryProvider).beobachteSparziele(),
);

final _krediteProvider = StreamProvider<List<KreditZeile>>(
  (ref) => ref.watch(krediteRepositoryProvider).beobachteKredite(),
);

AbrechnungVorlage _vorlage(AbrechnungZeile a) => (
      id: a.id,
      name: a.name,
      faelligAm: a.faelligAm,
      betrag: a.betrag,
      quelle: a.quelle,
      beruecksichtigen: a.beruecksichtigen,
    );

/// Erkennen und Ausblenden; `null`, solange eine Quelle lädt oder neu lädt.
///
/// Hat eine Quelle einen Fehler: [Checklistenpruefung.leer] – kein Befund,
/// nichts erkannt, nichts ausgeblendet; die Checkliste erscheint dann ohne
/// Marken, statt dass der Jahresabschluss für immer lädt. Die Parameter des
/// Folgejahrs halten nichts auf: Solange sie fehlen, hat ihre Aufgabe keinen
/// Befund.
///
/// Mit einem Anfangssaldo ist auch die Summe der geführten Konten am 31.12.
/// des Jahres der Liste eine Quelle: Mit ihr vergleicht die Checkliste den
/// Anfangssaldo wie das Band im Jahresplan (`anfangssaldoVergleich`). Ohne
/// Konto mit Anfangsstand gibt es keinen Vergleich, und die Aufgabe prüft wie
/// bisher gegen den Kontostand laut Auszug.
final checklistenpruefungProvider = Provider<Checklistenpruefung?>((ref) {
  final einstellungen = ref.watch(einstellungenProvider);
  final archiv = ref.watch(archivjahreProvider);
  final zaehler = ref.watch(_zaehlerProvider);
  final ablesungen = ref.watch(_ablesungenProvider);
  final positionen = ref.watch(vermoegenspositionenProvider);
  final staende = ref.watch(vermoegensstaendeProvider);
  final sparziele = ref.watch(_sparzieleProvider);
  final kredite = ref.watch(_krediteProvider);
  final buchungen = ref.watch(buchungenProvider);
  final abrechnungen = ref.watch(abrechnungenProvider);
  final steuerposten = ref.watch(steuerpostenProvider);
  final quellen = <AsyncValue<Object?>>[
    einstellungen, archiv, zaehler, ablesungen, positionen, staende, sparziele, kredite,
    buchungen, abrechnungen, steuerposten,
  ];
  if (quellen.any((q) => q.hasError)) return Checklistenpruefung.leer;
  // Beim Neuladen behält ein Strom seinen alten Wert – der gehörte womöglich
  // zu einer anderen Datenbank.
  if (quellen.any((q) => q.isLoading || !q.hasValue)) return null;

  final werte = einstellungen.requireValue;
  final planjahr = int.tryParse(werte[Einstellung.planjahr.schluessel] ?? '');
  if (planjahr == null) return Checklistenpruefung.leer;
  final jahr = _checklistenjahr(werte, planjahr);
  final dezemberAb = DateTime.utc(jahr, 12);
  final ende = jahresende(jahr);
  final stichtag = ref.watch(stichtagProvider);
  final anfangssaldo = double.tryParse(werte[Einstellung.anfangssaldo.schluessel] ?? '');

  // Der Anfangssaldo wird mit der Summe der Konten am 31.12. des Jahres der
  // Liste verglichen wie im Jahresplan. Die Summe ist eine Quelle wie die
  // übrigen; mit ihr Konten, Abgleiche und Zahlungen, damit auch ihr Neuladen
  // zählt.
  Anfangssaldovergleich? kontenvergleich;
  if (anfangssaldo != null) {
    final summe = ref.watch(kontensummeAmProvider(ende));
    final konten = <AsyncValue<Object?>>[
      summe,
      ref.watch(kontenProvider),
      ref.watch(kontoabgleicheProvider),
      ref.watch(alleZahlungenProvider),
    ];
    if (konten.any((q) => q.hasError)) return Checklistenpruefung.leer;
    if (konten.any((q) => q.isLoading || !q.hasValue)) return null;
    kontenvergleich = anfangssaldoVergleich(
      anfangssaldo: anfangssaldo,
      summe: summe.requireValue,
      stichtag: stichtag,
    );
  }
  DateTime? letzteBuchung;
  for (final b in buchungen.requireValue) {
    final tag = nurDatum(b.datum);
    if (tag.isBefore(dezemberAb) || tag.isAfter(ende)) continue;
    if (letzteBuchung == null || tag.isAfter(letzteBuchung)) letzteBuchung = tag;
  }
  final dezember = staende.requireValue.where((s) => s.monat == ende).firstOrNull;
  final zeile = archiv.requireValue.where((z) => z.jahr == jahr).firstOrNull;

  return pruefeCheckliste(
    jahr: jahr,
    planjahr: planjahr,
    stichtag: stichtag,
    zaehler: [
      // An einem abgeschlossenen Zähler gibt es nichts mehr abzulesen.
      for (final z in zaehler.requireValue)
        if (z.abgeschlossenAm == null)
          (
            id: z.id,
            name: z.name,
            istVorrat: z.istVorrat,
            abrechnungsbeginn: z.abrechnungsbeginn,
          ),
    ],
    ablesungen: [
      for (final a in ablesungen.requireValue) (zaehlerId: a.zaehlerId, datum: a.datum),
    ],
    etwasFestzuhalten: positionen.requireValue.isNotEmpty ||
        sparziele.requireValue.isNotEmpty ||
        kredite.requireValue.isNotEmpty,
    hatKredite: kredite.requireValue.isNotEmpty,
    dezemberstand: dezember == null ? null : (automatischAm: dezember.automatischAm),
    letzteBuchungImDezember: letzteBuchung,
    anfangssaldo: anfangssaldo,
    kontostandIst: zeile?.kontostandIst,
    abrechnungen: [for (final a in abrechnungen.requireValue) _vorlage(a)],
    steuerposten: steuerposten.requireValue,
    parameterFolgejahr: ref.watch(parameterjahresstandProvider(jahr + 1)),
    kontenvergleich: kontenvergleich,
  );
});

/// Die Checkliste; `null`, solange Einstellungen und Haken laden.
///
/// Wartet nicht auf die Erkennung: Solange sie lädt, gilt
/// [Checklistenpruefung.leer] mit `pruefungGeladen: false`. So hält sie das
/// Dashboard nicht auf; nur der Jahresabschluss wartet, damit die Zahlen dort
/// nicht springen.
final checklistenstandProvider = Provider<Checklistenstand?>((ref) {
  final erledigt = ref.watch(erledigteAufgabenProvider).value;
  final einstellungen = ref.watch(einstellungenProvider).value;
  final planjahr = ref.watch(planjahrProvider);
  final pruefung = ref.watch(checklistenpruefungProvider);
  if (erledigt == null || einstellungen == null || planjahr == null) return null;
  return Checklistenstand(
    jahr: _checklistenjahr(einstellungen, planjahr),
    erledigt: erledigt,
    pruefung: pruefung ?? Checklistenpruefung.leer,
    pruefungGeladen: pruefung != null,
  );
});
