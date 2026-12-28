import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/db/datenbank.dart';
import '../../data/steuerarchiv.dart';
import '../../data/steuererklaerungen_repository.dart';
import '../../domain/jahresplan/einmalige_posten.dart';
import '../../domain/konten/kontostand.dart' show istGueltigerBetrag;
import '../../domain/steuer/abgabe.dart';
import '../../domain/steuer/aufteilung.dart' show VerfallendeBetraege;
import '../../domain/steuer/erklaerung.dart';
import '../../domain/steuer/erklaerungsschaetzung.dart';
import '../../domain/steuer/steuerbelege.dart' show Belegperson;
import '../../domain/steuer/steuerposten.dart';
import '../../domain/steuer/vorauszahlungen.dart';
import '../../domain/termine/termine.dart' show Terminart;
import '../jahresabschluss/jahresabschluss_anbieter.dart' show archivjahreProvider;
import '../jahresplan/jahresplan_anbieter.dart' show abrechnungenProvider, postenzustaendeProvider;
import '../kredite/kredite_anbieter.dart' show personennamenProvider;
import '../termine/termine_anbieter.dart' show erledigteTermineProvider;
import '../zaehler/nebenkosten_anbieter.dart';
import 'steuer_anbieter.dart';

final steuererklaerungenRepositoryProvider = Provider<SteuererklaerungenRepository>(
  (ref) => SteuererklaerungenRepository(ref.watch(datenbankProvider)),
);

/// Alle gespeicherten Erklärungen, das neueste Jahr zuerst, darin die
/// gemeinsame vor Person 1 und Person 2.
final steuererklaerungenProvider = StreamProvider<List<SteuererklaerungZeile>>(
  (ref) => ref.watch(steuererklaerungenRepositoryProvider).beobachte(),
);

// ---- Der frühere Haken am Termin ----

/// Tag und Notiz des früheren Hakens am Termin der Steuererklärung.
typedef Steuerhaken = ({DateTime am, String notiz});

/// Der frühere Haken von [jahr], solange er gilt – also keine Erklärung des
/// Jahres einen eigenen Stand hat.
Steuerhaken? geltenderSteuerhaken(
  int jahr, {
  required Iterable<Erklaerungsdaten> zeilenDesJahres,
  required Iterable<ErledigterTerminZeile> erledigte,
}) {
  const person = Belegperson.gemeinsam;
  final kennung = erklaerungskennung((steuerjahr: jahr, person: person));
  final haken = erledigte
      .where((e) =>
          e.art == Terminart.steuererklaerung.name && e.kennung == kennung && e.anlass.isEmpty)
      .firstOrNull;
  if (haken == null) return null;
  final stand = standVon(
    person,
    zeilenDesJahres: zeilenDesJahres,
    archiv: null,
    alterHaken: haken.erledigtAm,
  );
  return stand.quelle == Standquelle.alterHaken
      ? (am: haken.erledigtAm, notiz: haken.notiz)
      : null;
}

List<Erklaerungsdaten> _datenVon(int jahr, Iterable<SteuererklaerungZeile> zeilen) => [
      for (final z in zeilen)
        if (z.steuerjahr == jahr) ?erklaerungsdatenAus(z),
    ];

bool _mitStand(
  int jahr,
  Iterable<Erklaerungsdaten> daten,
  Iterable<ErledigterTerminZeile> erledigte,
) =>
    daten.any((d) => d.eigenerStand != null) ||
    geltenderSteuerhaken(jahr, zeilenDesJahres: daten, erledigte: erledigte) != null;

/// Die Jahre, in denen eine Erklärung einen eigenen Stand hat oder der frühere
/// Haken gilt. Ein Stand allein aus dem Jahresabschluss zählt nicht.
Set<int> jahreMitStand(
  Iterable<SteuererklaerungZeile> zeilen,
  Iterable<ErledigterTerminZeile> erledigte,
) {
  final jahre = {
    for (final z in zeilen) z.steuerjahr,
    for (final e in erledigte)
      if (e.art == Terminart.steuererklaerung.name) ?erklaerungAusKennung(e.kennung)?.steuerjahr,
  };
  return {
    for (final jahr in jahre)
      if (_mitStand(jahr, _datenVon(jahr, zeilen), erledigte)) jahr,
  };
}

// ---- Bescheid und einmaliger Posten ----

/// Was aus einem eingetragenen Bescheid folgt.
typedef _Bescheidfolgen = ({
  DateTime vom,
  double ergebnis,
  DateTime bekanntgabe,
  DateTime einspruchsende,
  DateTime? zahltag,
  AbrechnungZeile? posten,
  bool postenDeckt,
});

/// `null` ohne Bescheid. Ein Verweis auf einen Posten, den es nicht mehr gibt,
/// zählt wie keiner. Ein beschädigter Betrag bricht hier ab ([pruefeBetraege]),
/// damit auch die Terminliste ihn nie als Nachzahlung nennt.
_Bescheidfolgen? _bescheidfolgen(
  SteuererklaerungZeile? zeile, {
  required Iterable<AbrechnungZeile> posten,
  required Map<int, Postenzustand> zustaende,
}) {
  final vom = zeile?.bescheidVom;
  final ergebnis = zeile?.bescheidErgebnis;
  if (zeile == null || vom == null || ergebnis == null) return null;
  pruefeBetraege([ergebnis]);
  final bekannt = bekanntgabe(vom, zugangAm: zeile.zugangAm);
  final ende = einspruchsende(bekannt);
  final zahltag = zahlungsfrist(
    ergebnis: ergebnis,
    einspruchsende: ende,
    zahlbarBis: zeile.zahlbarBis,
  );
  final p = posten.where((p) => p.id == zeile.abrechnungId).firstOrNull;
  return (
    vom: vom,
    ergebnis: ergebnis,
    bekanntgabe: bekannt,
    einspruchsende: ende,
    zahltag: zahltag,
    posten: p,
    postenDeckt: p != null &&
        zahltag != null &&
        postenDecktNachzahlung(
          ergebnis: ergebnis,
          zahltag: zahltag,
          betrag: p.betrag,
          istBetrag: p.istBetrag,
          bezahltAm: p.bezahltAm,
          faelligAm: p.faelligAm,
          beruecksichtigen: p.beruecksichtigen,
          frueher: zustaende[p.id] == Postenzustand.frueher,
        ),
  );
}

/// Ein Bescheid mit seinen beiden Terminen.
class Bescheidlage {
  const Bescheidlage({
    required this.schluessel,
    required this.name,
    required this.vom,
    required this.ergebnis,
    required this.einspruchsende,
    required this.zahltag,
    required this.postenDeckt,
  });

  final Erklaerungsschluessel schluessel;

  /// Anzeigename der Person; `null` bei der einzigen Erklärung des Jahres.
  final String? name;
  final DateTime vom;

  /// Erstattung +, Nachzahlung −.
  final double ergebnis;
  final DateTime einspruchsende;

  /// Nur bei einer Nachzahlung.
  final DateTime? zahltag;

  /// Der einmalige Posten deckt die Nachzahlung; ein Termin dafür entfällt.
  final bool postenDeckt;

  String get kennung => erklaerungskennung(schluessel);
}

String? _nameVon(Belegperson person, (String, String) namen) => switch (person) {
      Belegperson.person1 => namen.$1,
      Belegperson.person2 => namen.$2,
      Belegperson.gemeinsam => null,
    };

/// Alle Bescheide ab [ersterSteuerjahrMitTerminen], das älteste Jahr zuerst,
/// darin Person 1 vor Person 2. Es zählt nur, was gespeichert ist: Ob sich ein
/// Steuerjahr rechnen lässt, spielt hier keine Rolle.
final bescheidlagenProvider = Provider<AsyncValue<List<Bescheidlage>>>((ref) {
  final zeilen = ref.watch(steuererklaerungenProvider);
  final posten = ref.watch(abrechnungenProvider);
  final zustaende = ref.watch(postenzustaendeProvider);
  final offen = nochNichtFrisch<List<Bescheidlage>>([
    zeilen,
    posten,
    zustaende,
    // Ohne sie hießen die Personen vorübergehend „Person 1“ und „Person 2“.
    ref.watch(personenProvider),
  ]);
  if (offen != null) return offen;
  final namen = ref.watch(personennamenProvider);
  try {
    return AsyncData([
      for (final zeile in zeilen.requireValue)
        if (zeile.steuerjahr >= ersterSteuerjahrMitTerminen)
          if ((
            personAusText(zeile.person),
            _bescheidfolgen(
              zeile,
              posten: posten.requireValue,
              zustaende: zustaende.requireValue,
            ),
          )
              case (final person?, final b?))
            Bescheidlage(
              schluessel: (steuerjahr: zeile.steuerjahr, person: person),
              name: _nameVon(person, namen),
              vom: b.vom,
              ergebnis: b.ergebnis,
              einspruchsende: b.einspruchsende,
              zahltag: b.zahltag,
              postenDeckt: b.postenDeckt,
            ),
    ]..sort((a, b) => a.kennung.compareTo(b.kennung)));
  } on UnsupportedError catch (fehler, spur) {
    // Der Betrag eines Bescheids oder seines Postens lässt sich nicht in Cent
    // ausdrücken.
    return AsyncError(fehler, spur);
  }
});

/// Die einmaligen Posten, die zu einem Steuerbescheid gehören.
final steuerpostenProvider = Provider<AsyncValue<Set<int>>>((ref) {
  final zeilen = ref.watch(steuererklaerungenProvider);
  return nochNichtFrisch<Set<int>>([zeilen]) ??
      AsyncData({for (final z in zeilen.requireValue) ?z.abrechnungId});
});

/// Eine eingetragene Abgabe für den Verlauf.
class Abgabeeintrag {
  const Abgabeeintrag({
    required this.schluessel,
    required this.bezeichnung,
    required this.am,
    required this.notiz,
    required this.hatBescheid,
    required this.hatSchaetzung,
  });

  final Erklaerungsschluessel schluessel;
  final String bezeichnung;
  final DateTime am;
  final String notiz;
  final bool hatBescheid;

  /// Bei der Abgabe wurde die Schätzung festgehalten.
  final bool hatSchaetzung;
}

/// Alle eingetragenen Abgaben, das neueste Jahr zuerst, darin Person 1 vor
/// Person 2. Ein früherer Haken steht hier nicht – ihn führt die Liste der
/// erledigten Termine.
final abgegebeneErklaerungenProvider = Provider<AsyncValue<List<Abgabeeintrag>>>((ref) {
  final zeilen = ref.watch(steuererklaerungenProvider);
  final offen = nochNichtFrisch<List<Abgabeeintrag>>([zeilen, ref.watch(personenProvider)]);
  if (offen != null) return offen;
  final namen = ref.watch(personennamenProvider);
  return AsyncData([
    for (final zeile in zeilen.requireValue)
      if ((personAusText(zeile.person), zeile.abgegebenAm) case (final person?, final am?))
        if ((steuerjahr: zeile.steuerjahr, person: person) case final schluessel)
          Abgabeeintrag(
            schluessel: schluessel,
            bezeichnung: erklaerungstitel(schluessel, name: _nameVon(person, namen) ?? ''),
            am: am,
            notiz: zeile.notiz,
            hatBescheid: zeile.bescheidVom != null,
            hatSchaetzung: zeile.schaetzungAm != null,
          ),
  ]);
});

// ---- Auf wen das Jahr wartet ----

SteuererklaerungZeile? _zeileVon(
  Iterable<SteuererklaerungZeile> zeilen,
  int jahr,
  Belegperson person,
) =>
    zeilen
        .where((z) => z.steuerjahr == jahr && personAusText(z.person) == person)
        .firstOrNull;

Pflichtergebnis _pflicht(
  Steueruebersicht uebersicht,
  Erklaerungsschaetzung e,
  SteuererklaerungZeile? zeile,
) =>
    pruefePflicht(
      e,
      wahl: Pflichtwahl.vonText(zeile?.abgabepflicht),
      grundfreibetragBeschlossen: uebersicht.grundfreibetragBeschlossen,
    );

/// Ob [gelesen] nur an einer Nebenkostenabrechnung scheitert, neben der sich
/// andere lesen lassen.
bool _nurAbrechnungUnlesbar(Ref ref, AsyncValue<void> gelesen) {
  final erste = ref.watch(nebenkostenuebersichtProvider).value?.nichtLesbare.firstOrNull;
  return erste != null &&
      gelesen.hasError &&
      !gelesen.isLoading &&
      identical(gelesen.error, erste.fehler);
}

/// Auf welche Erklärungen ein Jahr wartet, ohne auf ihren Stand zu sehen.
///
/// Lässt sich das Jahr nicht rechnen, ist das kein Fehler, aber unsicher: Eine
/// einzige Erklärung zählt immer, bei zweien steht nicht fest, welche. Ein
/// Fehler ist es, wenn sich etwas nicht lesen lässt – außer einer
/// Nebenkostenabrechnung neben lesbaren: Ohne sie rechnet das Jahr nicht, der
/// Jahresabschluss geht aber weiter.
final steuererwartungProvider = Provider.family<AsyncValue<Steuererwartung>, int>((ref, jahr) {
  final gelesen = ref.watch(steuerquellenProvider(jahr));
  final angaben = ref.watch(jahresangabenProvider(jahr));
  final zeilen = ref.watch(steuererklaerungenProvider);
  final offen = nochNichtFrisch<Steuererwartung>([
    angaben,
    zeilen,
    if (!_nurAbrechnungUnlesbar(ref, gelesen)) gelesen,
  ]);
  if (offen != null) return offen;
  final form = angaben.requireValue.angaben.form;
  final uebersicht = ref.watch(steueruebersichtFuerProvider(jahr));
  if (uebersicht.hasError) {
    return AsyncData(Steuererwartung(
      personen: form.zweiErklaerungen ? const [] : form.erklaerungspersonen,
      sicher: false,
      personenDerForm: form.erklaerungspersonen,
    ));
  }
  if (!uebersicht.hasValue) return const AsyncLoading();
  final u = uebersicht.requireValue;
  final schaetzung = u.schaetzung;
  return AsyncData(Steuererwartung(
    personen: [
      for (final e in schaetzung.erklaerungen)
        if (erscheint(
          zaehlt: e.zaehlt,
          // Wer nur wegen eines Stands dazugehört, kommt aus den gespeicherten
          // Erklärungen dazu.
          stand: Erklaerungsstand.offen,
          pflichtWirkt:
              _pflicht(u, e, _zeileVon(zeilen.requireValue, jahr, e.schluessel.person))
                  .wirkt(jahrHatEinkuenfte: schaetzung.jahrHatEinkuenfte),
        ))
          e.schluessel.person,
    ],
    sicher: true,
    personenDerForm: form.erklaerungspersonen,
  ));
});

/// Was ein Vorgang an einer Erklärung über das Jahr wissen muss. Auch für ein
/// Jahr, das sich nicht rechnen lässt; ein Fehler heißt „nicht lesbar“.
final jahresrahmenProvider = Provider.family<AsyncValue<Jahresrahmen>, int>((ref, jahr) {
  final erwartung = ref.watch(steuererwartungProvider(jahr));
  final ohneZeile = ref.watch(jahresangabenOhneZeileProvider(jahr));
  final paragraf35a = ref.watch(paragraf35aStaendeProvider);
  final offen = nochNichtFrisch<Jahresrahmen>([erwartung, ohneZeile, paragraf35a]);
  if (offen != null) return offen;
  return AsyncData(Jahresrahmen(
    jahr: jahr,
    erwartung: erwartung.requireValue,
    ohneZeile: ohneZeile.requireValue,
    paragraf35a: [
      for (final stand in paragraf35a.requireValue)
        (abrechnungId: stand.abrechnungId, betraege: stand.betraege),
    ],
    am: ref.watch(stichtagProvider),
  ));
});

/// Der Rahmen in diesem Augenblick, für den Moment des Speicherns; `null`,
/// solange das Jahr lädt oder nicht lesbar ist. Ob ein Knopf gesperrt ist, sagt
/// beim Zeichnen [jahresrahmenProvider] – ihn muss die Ansicht beobachten, sonst
/// lädt hier nichts zu Ende.
Jahresrahmen? jahresrahmen(WidgetRef ref, int jahr) {
  final rahmen = ref.read(jahresrahmenProvider(jahr));
  return rahmen.isLoading || rahmen.hasError ? null : rahmen.value;
}

// ---- Die Erklärungen eines Jahres ----

/// Woher die Schätzung stammt, mit der ein Bescheid verglichen wird.
enum Vergleichsherkunft { abgabe, jahresabschluss }

/// Eine Erklärung mit allem, was Karte, Termine und Startseite zeigen.
class Erklaerungslage {
  const Erklaerungslage({
    required this.schluessel,
    required this.name,
    required this.zeile,
    required this.alterHaken,
    required this.stand,
    required this.standquelle,
    required this.abgegebenAm,
    required this.zaehlt,
    required this.erwartet,
    required this.offen,
    required this.pflicht,
    required this.beratung,
    required this.beratungAusVorjahr,
    required this.frist,
    required this.fristAbweichend,
    required this.schaetzung,
    required this.festgehalten,
    required this.vergleich,
    required this.erwartetesErgebnis,
    required this.bekanntgabe,
    required this.einspruchsende,
    required this.zahltag,
    required this.posten,
    required this.postenDeckt,
    required this.verfallend,
    required this.raten,
    required this.jahrOhneAngaben,
    required this.haushaltFestgehalten,
  });

  final Erklaerungsschluessel schluessel;

  /// Anzeigename der Person; `null` bei der einzigen Erklärung des Jahres.
  final String? name;

  /// Die gespeicherte Erklärung; sie kann auch nur Beiwerk wie die Beratung
  /// enthalten.
  final SteuererklaerungZeile? zeile;

  /// Der frühere Haken am Termin, solange er für das Jahr gilt.
  final Steuerhaken? alterHaken;
  final Erklaerungsstand stand;
  final Standquelle standquelle;

  /// Auch neben einem Bescheid; `null`, wenn kein Tag bekannt ist oder das Jahr
  /// laut Jahresabschluss ohne Erklärung blieb.
  final DateTime? abgegebenAm;

  /// Ob sie in die Schätzung des Jahres eingeht.
  final bool zaehlt;

  /// Ob für das Jahr mit ihr zu rechnen ist: Sie zählt, hat einen Stand, oder
  /// eine Abgabepflicht wirkt.
  final bool erwartet;

  /// Ob sie noch zu erledigen ist und Termine bekommt.
  final bool offen;
  final Pflichtergebnis pflicht;

  /// Wird sie mit steuerlicher Beratung erstellt? Ohne eigene Angabe gilt, was
  /// für das Vorjahr gilt, also die letzte frühere Angabe derselben Person
  /// ([beratungAusVorjahr]), sonst nein.
  final bool beratung;
  final bool beratungAusVorjahr;

  /// `null`, wenn die App für das Jahr keine Frist kennt.
  final DateTime? frist;

  /// Die [frist] ist von Hand eingetragen statt berechnet.
  final bool fristAbweichend;

  /// Die laufende Schätzung.
  final Erklaerungsschaetzung schaetzung;

  /// Die bei der Abgabe festgehaltene Schätzung.
  final Schaetzungskern? festgehalten;

  /// Womit der Bescheid verglichen wird, nie die laufende Schätzung.
  final ({double betrag, Vergleichsherkunft herkunft})? vergleich;

  /// `null`, wenn der Bescheid nur aus dem Jahresabschluss bekannt ist: Dort
  /// steht allein der Betrag des ganzen Jahres.
  final double? erwartetesErgebnis;
  final DateTime? bekanntgabe;
  final DateTime? einspruchsende;

  /// Nur bei einer Nachzahlung laut Bescheid.
  final DateTime? zahltag;

  /// Der einmalige Posten zum Bescheid, wenn es ihn noch gibt.
  final AbrechnungZeile? posten;
  final bool postenDeckt;

  /// Was wegfällt, weil diese Erklärung nicht zählt.
  final VerfallendeBetraege? verfallend;

  /// Die Vorauszahlungen des Steuerjahres, die zu dieser Erklärung gehören, auch
  /// offene: bei „Gemeinsam“ alle, sonst die eigenen und die gemeinsamen.
  final List<Vorauszahlung> raten;

  /// Im ganzen Jahr hat keine Person, deren Angaben eingehen, Lohn, Rente oder
  /// Lohnersatz.
  final bool jahrOhneAngaben;

  /// Für das Jahr sind Form, Kinder, Status und Kirche festgehalten.
  final bool haushaltFestgehalten;

  String get kennung => erklaerungskennung(schluessel);

  /// Die [raten], die noch zu zahlen sind, auch solche mit beschädigtem Betrag:
  /// vor dem Summieren [gueltigeBetraege] fragen.
  List<Vorauszahlung> get offeneRaten => [
        for (final r in raten)
          if (r.offenMitBetrag) r,
      ];

  /// Wie viele davon der Person dieser Erklärung selbst gehören; 0 bei
  /// „Gemeinsam“.
  int get offeneEigeneRaten => schluessel.person == Belegperson.gemeinsam
      ? 0
      : offeneRaten.where((r) => r.person == schluessel.person).length;
}

/// Die Erklärungen eines Steuerjahres.
class Erklaerungsjahr {
  const Erklaerungsjahr({
    required this.jahr,
    required this.form,
    required this.formAngenommen,
    required this.formGesperrt,
    required this.lagen,
    required this.erwartetesErgebnis,
    required this.vorlaeufig,
    required this.bescheide,
    required this.rahmen,
  });

  final int jahr;
  final Steuerform form;
  final bool formAngenommen;

  /// Eine Erklärung hat einen eigenen Stand, oder der frühere Haken gilt.
  final bool formGesperrt;

  /// Eine, oder je eine für Person 1 und Person 2.
  final List<Erklaerungslage> lagen;

  /// Erstattung (+) oder Nachzahlung (−) des ganzen Jahres nach heutigem Stand.
  final double erwartetesErgebnis;

  /// In [erwartetesErgebnis] steckt noch vorläufiger Arbeitslohn.
  final bool vorlaeufig;
  final Bescheidstand bescheide;
  final Jahresrahmen rahmen;

  /// Ob [erwartetesErgebnis] etwas aussagt: Zu einer erwarteten Erklärung gibt
  /// es Lohn oder Rente, oder sie hat schon einen Stand. Startseite,
  /// Jahresabschluss und dessen Vorlage fragen alle hier.
  bool get hatErgebnis => _hatErgebnis(mitArchiv: true);

  /// Dasselbe, ohne dass ein Stand allein aus dem Jahresabschluss zählt.
  bool get hatErgebnisOhneArchiv => _hatErgebnis(mitArchiv: false);

  bool _hatErgebnis({required bool mitArchiv}) => lagen.any((l) =>
      l.erwartet &&
      (l.schaetzung.hatLohnOderRente ||
          l.stand != Erklaerungsstand.offen &&
              (mitArchiv || l.standquelle != Standquelle.archiv)));

  /// Für jede erwartete Erklärung steht „keine Erklärung“ fest. Ein Betrag von
  /// 0 € sähe dann aus wie gerechnet.
  bool get ohneErklaerung {
    final erwartete = lagen.where((l) => l.erwartet);
    return erwartete.isNotEmpty &&
        erwartete.every((l) => l.stand == Erklaerungsstand.keineErklaerung);
  }
}

/// Ein Betrag, der sich nicht in Cent ausdrücken lässt, ist beschädigt. Dann
/// lässt sich das ganze Jahr nicht rechnen: Sonst stünde er als Ergebnis da,
/// und die erste Ansicht, die ihn rundet, bräche ab.
void pruefeBetraege(Iterable<double?> betraege) {
  for (final betrag in betraege.nonNulls) {
    if (!istGueltigerBetrag(betrag)) {
      throw UnsupportedError('Ein gespeicherter Betrag ist keine gültige Zahl ($betrag)');
    }
  }
}

/// Alle Beträge, die mit einer Erklärung gespeichert sind.
List<double?> betraegeVon(SteuererklaerungZeile z) => [
      z.bescheidErgebnis,
      z.bescheidZve,
      z.bescheidEinkommensteuer,
      z.bescheidSoli,
      z.bescheidKirchensteuer,
      z.schaetzungErgebnis,
      z.schaetzungZve,
      z.schaetzungEinkommensteuer,
      z.schaetzungSoli,
      z.schaetzungKirchensteuer,
      z.schaetzungAbgeltungsteuer,
      z.schaetzungBereitsGezahlt,
    ];

/// Prüft alles, was zur Steuer eines Jahres gespeichert ist: die Beträge seiner
/// Erklärungen und die im Jahresabschluss ([pruefeBetraege]).
void pruefeJahresbetraege(Iterable<SteuererklaerungZeile> desJahres, JahrZeile? archivjahr) =>
    pruefeBetraege([
      ...desJahres.expand(betraegeVon),
      archivjahr?.steuerErgebnis,
      archivjahr?.steuerSchaetzung,
    ]);

/// `null`, solange nicht alle Werte festgehalten sind – das geschieht immer in
/// einem Zug.
Schaetzungskern? _kernAus(SteuererklaerungZeile? z) => switch ((
      z?.schaetzungAm,
      z?.schaetzungErgebnis,
      z?.schaetzungZve,
      z?.schaetzungEinkommensteuer,
      z?.schaetzungSoli,
      z?.schaetzungKirchensteuer,
      z?.schaetzungAbgeltungsteuer,
      z?.schaetzungBereitsGezahlt,
    )) {
      (
        final am?,
        final ergebnis?,
        final zve?,
        final einkommensteuer?,
        final soli?,
        final kirchensteuer?,
        final abgeltungsteuer?,
        final bereitsGezahlt?,
      ) =>
        Schaetzungskern(
          am: am,
          ergebnis: ergebnis,
          zve: zve,
          einkommensteuer: einkommensteuer,
          soli: soli,
          kirchensteuer: kirchensteuer,
          abgeltungsteuer: abgeltungsteuer,
          bereitsGezahlt: bereitsGezahlt,
          vorlaeufig: z?.schaetzungVorlaeufig ?? false,
        ),
      _ => null,
    };

/// Ob das erwartete Ergebnis dieser Erklärung noch auf vorläufigem Lohn beruht:
/// ohne Bescheid und ohne „keine Erklärung“ an der Schätzung, aus der es kommt.
bool _beruhtAufVorlaeufigem(Erklaerungslage lage) => switch (lage.stand) {
      Erklaerungsstand.bescheid || Erklaerungsstand.keineErklaerung => false,
      Erklaerungsstand.abgegeben when lage.festgehalten != null => lage.festgehalten!.vorlaeufig,
      _ => lage.zaehlt && lage.schaetzung.vorlaeufig,
    };

/// Die Erklärungen eines Jahres mit Stand, Pflicht, Frist und Bescheid. Lässt
/// sich das Jahr nicht rechnen, ist das sein Fehler und betrifft kein anderes.
final erklaerungsjahrProvider = Provider.family<AsyncValue<Erklaerungsjahr>, int>((ref, jahr) {
  final erklaerungen = ref.watch(steuererklaerungenProvider);
  final erledigte = ref.watch(erledigteTermineProvider);
  final archivjahre = ref.watch(archivjahreProvider);
  final posten = ref.watch(abrechnungenProvider);
  final zustaende = ref.watch(postenzustaendeProvider);
  final rahmen = ref.watch(jahresrahmenProvider(jahr));
  final uebersicht = ref.watch(steueruebersichtFuerProvider(jahr));
  final wartet = nochNichtFrisch<Erklaerungsjahr>([
    erklaerungen,
    erledigte,
    archivjahre,
    posten,
    zustaende,
    rahmen,
    uebersicht,
  ]);
  if (wartet != null) return wartet;

  try {
    final u = uebersicht.requireValue;
    final schaetzung = u.schaetzung;
    final alle = erklaerungen.requireValue;
    final daten = _datenVon(jahr, alle);
    final archivzeile = archivjahre.requireValue.where((j) => j.jahr == jahr).firstOrNull;
    pruefeJahresbetraege(alle.where((z) => z.steuerjahr == jahr), archivzeile);
    final bescheide = bescheidstand(
      alle.where((z) => z.steuerjahr == jahr),
      erwartung: rahmen.requireValue.erwartung,
    );
    // Ein Betrag, der aus den Bescheiden selbst stammt, macht keine weitere
    // Erklärung erledigt.
    final archiv = archivVonHandErledigt(archivzeile, bescheide)
        ? (ergebnis: archivzeile!.steuerErgebnis, vorlaeufig: archivzeile.steuerVorlaeufig)
        : null;
    final haken =
        geltenderSteuerhaken(jahr, zeilenDesJahres: daten, erledigte: erledigte.requireValue);

    final beratungen = [
      for (final z in alle)
        if (personAusText(z.person) case final person?)
          (schluessel: (steuerjahr: z.steuerjahr, person: person), beratung: z.beratung),
    ];

    Erklaerungslage lage(Erklaerungsschaetzung e) {
      final person = e.schluessel.person;
      final zeile = _zeileVon(alle, jahr, person);
      final pflicht = _pflicht(u, e, zeile);
      final wirkt = pflicht.wirkt(jahrHatEinkuenfte: schaetzung.jahrHatEinkuenfte);
      final stand =
          standVon(person, zeilenDesJahres: daten, archiv: archiv, alterHaken: haken?.am);
      final beratung = geltendeBeratung(e.schluessel, beratungen);
      final kern = _kernAus(zeile);
      final folgen = _bescheidfolgen(
        zeile,
        posten: posten.requireValue,
        zustaende: zustaende.requireValue,
      );
      final verfallend = schaetzung.verfallend;
      return Erklaerungslage(
        schluessel: e.schluessel,
        name: _nameVon(person, u.namen),
        zeile: zeile,
        alterHaken: haken,
        stand: stand.stand,
        standquelle: stand.quelle,
        abgegebenAm: zeile?.abgegebenAm ??
            (stand.stand == Erklaerungsstand.keineErklaerung ? null : haken?.am),
        zaehlt: e.zaehlt,
        erwartet: erscheint(zaehlt: e.zaehlt, stand: stand.stand, pflichtWirkt: wirkt),
        offen: istOffen(
          steuerjahr: jahr,
          stand: stand.stand,
          hatLohnOderRente: e.hatLohnOderRente,
          pflichtWirkt: wirkt,
          pflichtMoeglich: pflicht.lage == Pflichtlage.moeglich,
        ),
        pflicht: pflicht,
        beratung: beratung.beratung,
        beratungAusVorjahr: beratung.frueher,
        frist: abgabefrist(
          steuerjahr: jahr,
          lage: pflicht.lage,
          beratung: beratung.beratung,
          abweichend: zeile?.fristAbweichend,
        ),
        fristAbweichend: zeile?.fristAbweichend != null,
        schaetzung: e,
        festgehalten: kern,
        vergleich: switch ((kern, archivzeile?.steuerSchaetzung)) {
          _ when jahr < ersterSteuerjahrMitTerminen => null,
          (final kern?, _) => (betrag: kern.ergebnis, herkunft: Vergleichsherkunft.abgabe),
          // Die Schätzung des Jahresabschlusses gilt für das ganze Jahr.
          (_, final betrag?) when !schaetzung.form.zweiErklaerungen => (
              betrag: betrag,
              herkunft: Vergleichsherkunft.jahresabschluss,
            ),
          _ => null,
        },
        erwartetesErgebnis: erwartetesErgebnis(
          stand: stand,
          zaehlt: e.zaehlt,
          laufend: e.erstattung,
          festgehalten: kern?.ergebnis,
          bescheid: zeile?.bescheidErgebnis,
        ),
        bekanntgabe: folgen?.bekanntgabe,
        einspruchsende: folgen?.einspruchsende,
        zahltag: folgen?.zahltag,
        posten: folgen?.posten,
        postenDeckt: folgen?.postenDeckt ?? false,
        verfallend: verfallend?.person == person ? verfallend : null,
        raten: [
          for (final r in schaetzung.raten.passend)
            if (gehoertZu(r, person)) r,
        ],
        jahrOhneAngaben: !schaetzung.jahrHatEinkuenfte,
        haushaltFestgehalten: u.jahresstand.herkunft != null,
      );
    }

    final lagen = [for (final e in schaetzung.erklaerungen) lage(e)];
    final ausArchiv = lagen.any(
      (l) => l.stand == Erklaerungsstand.bescheid && l.standquelle == Standquelle.archiv,
    );
    return AsyncData(Erklaerungsjahr(
      jahr: jahr,
      form: schaetzung.form,
      formAngenommen: u.formAngenommen,
      formGesperrt: _mitStand(jahr, daten, erledigte.requireValue),
      lagen: lagen,
      erwartetesErgebnis: jahresergebnis(
        [for (final l in lagen) l.erwartetesErgebnis],
        archivbetrag: ausArchiv ? archiv?.ergebnis : null,
      ),
      // Der Betrag des Jahresabschlusses gilt dann allein, ohne jede Schätzung.
      vorlaeufig: !ausArchiv && lagen.any(_beruhtAufVorlaeufigem),
      bescheide: bescheide,
      rahmen: rahmen.requireValue,
    ));
  } on ArgumentError catch (fehler, spur) {
    // Ein Bescheid ohne Betrag: Die Zeile ist beschädigt, die anderen Jahre
    // sind es nicht.
    return AsyncError(fehler, spur);
  } on UnsupportedError catch (fehler, spur) {
    // Ein gespeicherter Betrag ist unendlich.
    return AsyncError(fehler, spur);
  }
});

/// Die offenen Erklärungen aller Jahre mit Terminen; [fehler] nennt die Jahre,
/// die sich nicht rechnen lassen, und [vollstaendig] ist falsch, solange eines
/// noch lädt.
typedef OffeneErklaerungen = ({
  List<Erklaerungslage> offen,
  Map<int, Object> fehler,
  bool vollstaendig,
});

/// Von [ersterSteuerjahrMitTerminen] bis zum Jahr des Stichtags, das älteste
/// Jahr zuerst, darin Person 1 vor Person 2. Einen Fehler gibt es hier nur,
/// wenn sich die Erklärungen oder die erledigten Termine nicht lesen lassen.
final offeneErklaerungenProvider = Provider<AsyncValue<OffeneErklaerungen>>((ref) {
  final wartet = nochNichtFrisch<OffeneErklaerungen>([
    ref.watch(steuererklaerungenProvider),
    ref.watch(erledigteTermineProvider),
  ]);
  if (wartet != null) return wartet;
  final offen = <Erklaerungslage>[];
  final fehler = <int, Object>{};
  var vollstaendig = true;
  final bis = ref.watch(stichtagProvider).year;
  for (var jahr = ersterSteuerjahrMitTerminen; jahr <= bis; jahr++) {
    final wert = ref.watch(erklaerungsjahrProvider(jahr));
    if (wert.hasError) {
      fehler[jahr] = wert.error!;
    } else if (!wert.hasValue) {
      vollstaendig = false;
    } else {
      offen.addAll(wert.requireValue.lagen.where((l) => l.offen));
    }
  }
  return AsyncData((offen: offen, fehler: fehler, vollstaendig: vollstaendig));
});

/// Das erwartete Steuerergebnis eines Jahres – Erstattung (+) oder Nachzahlung
/// (−); `null`, wenn es nichts aussagt ([Erklaerungsjahr.hatErgebnis]) oder es
/// für das Jahr keine Erklärung gibt.
final erwartetesSteuerergebnisProvider = Provider.family<AsyncValue<double?>, int>(
  (ref, jahr) => ref
      .watch(erklaerungsjahrProvider(jahr))
      .whenData((j) => j.hatErgebnis && !j.ohneErklaerung ? j.erwartetesErgebnis : null),
);
