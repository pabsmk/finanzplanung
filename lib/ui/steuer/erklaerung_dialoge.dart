import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/excel/runden.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/steuerarchiv.dart'
    show archivVonHandErledigt, bescheidstand, erklaerungsdatenAus, nachgefuehrteSteuer;
import '../../data/steuererklaerungen_repository.dart';
import '../../domain/jahresplan/einmalige_posten.dart';
import '../../domain/konten/kontostand.dart'
    show centVon, istGueltigerBetrag, unterschiedAufCent;
import '../../domain/nebenkosten/nebenkosten.dart' show Abrechnungsart, Paragraf35aLage;
import '../../domain/nebenkosten/nebenkostentexte.dart' show abrechnungswortSteuer;
import '../../domain/parameter/parametersatz.dart';
import '../../domain/steuer/abgabe.dart';
import '../../domain/steuer/bescheidstand.dart' show bescheidstandAus;
import '../../domain/steuer/erklaerung.dart';
import '../../domain/steuer/jahresangaben.dart';
import '../../domain/steuer/steuerbelege.dart' show Belegperson;
import '../../domain/steuer/steuerposten.dart';
import '../../domain/steuer/vorauszahlungen.dart' show Vorauszahlung, gueltigeBetraege;
import '../design/tokens.dart';
import '../jahresabschluss/jahresabschluss_anbieter.dart' show archivjahreProvider;
import '../jahresplan/jahresplan_anbieter.dart' show abrechnungenProvider, postenzustaendeProvider;
import '../jahresplan/posten_bezahlt_dialog.dart' show postenGibtEsNicht, postenfehlerInsBild;
import '../kredite/kredite_anbieter.dart' show personennamenProvider;
import '../termine/termine_anbieter.dart' show erledigteTermineProvider;
import '../widgets/aufzaehlung.dart';
import '../widgets/betragsfeld.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularpruefung.dart';
import '../widgets/formularzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import '../zaehler/nebenkosten_anbieter.dart';
import 'erklaerungen_anbieter.dart';
import 'steuer_anbieter.dart';
import 'vorauszahlung_dialoge.dart';
import 'vorauszahlungen_anbieter.dart' show vorauszahlungenProvider;

// ---- Reine Helfer ----

/// Fehlertext, wenn [tag] nach dem [stichtag] liegt; der Stichtag selbst ist
/// erlaubt.
String? tagInDerZukunft(DateTime tag, DateTime stichtag) =>
    nurDatum(tag).isAfter(nurDatum(stichtag)) ? 'Das Datum liegt in der Zukunft' : null;

/// Name des einmaligen Postens zu einem Bescheid über eine [erstattung] oder
/// eine Nachzahlung; [name] nennt die Person nur bei zwei Erklärungen.
String postennameAusBescheid(int steuerjahr, String? name, {required bool erstattung}) =>
    steuerpostenname(steuerjahr: steuerjahr, ergebnis: erstattung ? 1 : -1, name: name);

/// In welchem Jahresplan der Posten steht: bei einer Nachzahlung im Jahr des
/// Zahltags, bei einer Erstattung im Jahr der Gutschrift; `null`, solange der Tag
/// fehlt.
int? planjahrAusBescheid({
  required bool nachzahlung,
  DateTime? zahlbarBis,
  DateTime? gutschriftAm,
}) =>
    (nachzahlung ? zahlbarBis : gutschriftAm)?.year;

/// Das Ergebnis des Bescheids aus dem Feld „Betrag“: eine [erstattung] positiv,
/// eine Nachzahlung negativ, 0 immer ohne Minus. `null`, wenn das Feld leer oder
/// unlesbar ist oder ein Minus trägt – die Richtung kommt aus der Auswahl daneben.
///
/// Gerundet wird auf den Cent, und zwar der Betrag selbst: Der Umweg über seinen
/// Text machte aus einem sehr großen einen anderen.
double? ergebnisAusFeld(String text, {required bool erstattung}) {
  final zahl = zahlAusText(text);
  if (zahl == null || zahl < 0 || !istGueltigerBetrag(zahl)) return null;
  final cent = round(zahl, 2);
  return cent == 0 ? 0.0 : (erstattung ? cent : -cent);
}

/// „Bezahlt am“ eines neuen oder angepassten Postens: Eine Gutschrift bis zum
/// [stichtag] ist schon da, der Posten damit erledigt. Eine Nachzahlung hakt der
/// Nutzer selbst ab.
DateTime? bezahltAmDesPostens({
  required bool erstattung,
  DateTime? gutschriftAm,
  required DateTime stichtag,
}) =>
    erstattung && gutschriftAm != null && tagInDerZukunft(gutschriftAm, stichtag) == null
        ? nurDatum(gutschriftAm)
        : null;

/// Der kleine Satz zu einem [Pflichtgrund] oder [Pruefgrund]; `null`, wenn es zu
/// ihm nichts zu erklären gibt. Beträge kommen aus den [parameter]n des Jahres;
/// [grundfreibetragBeschlossen] ist der letzte beschlossene Wert, solange der des
/// Jahres vorläufig ist.
String? grundhinweis(
  Enum grund, {
  required int steuerjahr,
  required Steuerform form,
  required Parametersatz parameter,
  double? grundfreibetragBeschlossen,
}) =>
    switch (grund) {
      Pflichtgrund.einzelveranlagung => hinweisEinzelveranlagung,
      Pflichtgrund.nebeneinkuenfte => '$hinweisNebeneinkuenfte $hinweisBetriebsrente',
      Pflichtgrund.steuerklassen || Pruefgrund.steuerklasseFehlt => hinweisSteuerklassen,
      Pflichtgrund.mehrereArbeitgeber => hinweisMehrereArbeitgeber,
      Pflichtgrund.ohneLohn => hinweisOhneLohn(form, parameter),
      Pruefgrund.aktivrente => hinweisAktivrente,
      Pruefgrund.grundfreibetragVorlaeufig when grundfreibetragBeschlossen != null =>
        hinweisGrundfreibetrag(
          steuerjahr: steuerjahr,
          vorlaeufig: parameter.wert('P_GFB'),
          beschlossen: grundfreibetragBeschlossen,
        ),
      _ => null,
    };

/// Frist und Abgabepflicht in einer Zeile: „Abgabe bis 02.08.2027 ·
/// Pflichtabgabe: … und 1 weiterer Grund“. Ohne Frist steht nur die Pflicht da.
String fristzeile(Erklaerungslage lage, DateTime stichtag) {
  final p = lage.pflicht;
  final weitere = p.gruende.length - 1;
  final pflicht = switch (p.lage) {
    Pflichtlage.pflicht => switch (weitere) {
        < 1 => '${p.kurztext}: ${p.grundtext}',
        1 => '${p.kurztext}: ${p.grundtext} und 1 weiterer Grund',
        _ => '${p.kurztext}: ${p.grundtext} und $weitere weitere Gründe',
      },
    Pflichtlage.moeglich => '${p.kurztext}: ${p.grundtext}',
    Pflichtlage.keinGrund => p.kurztext,
  };
  final frist = lage.frist;
  if (frist == null) return pflicht;
  final tag = datumText(frist);
  final bis = ueberschritten(frist, stichtag)
      ? 'Die Frist war am $tag'
      : nurDatum(frist) == nurDatum(stichtag)
          ? 'Abgabe bis heute, $tag'
          : 'Abgabe bis $tag';
  final zusatz = lage.fristAbweichend
      ? ' (von dir eingetragen)'
      : lage.beratung && p.lage != Pflichtlage.keinGrund
          ? ' (mit Beratung)'
          : '';
  return '$bis$zusatz · $pflicht';
}

// ---- Was die Dialoge über eine Erklärung wissen ----

/// Eine Erklärung mit allem, was ihre Dialoge und Rückfragen brauchen, aus einem
/// Stand der Datenbank. Es gibt sie auch, wenn sich das Jahr nicht rechnen lässt;
/// dann fehlt [lage].
class Erklaerungsgrundlage {
  const Erklaerungsgrundlage._({
    required this.schluessel,
    required this.namen,
    required this.lagen,
    required this.rahmen,
    required this.zeilen,
    required this.alterHaken,
    required this.angaben,
    required this.staende35a,
    required this.alleposten,
    required this.vergeben,
    required this.zustaende,
    required this.archivjahr,
    required this.beratungen,
    required this.planjahr,
    required this.grundfreibetragBeschlossen,
  });

  final Erklaerungsschluessel schluessel;

  /// Anzeigenamen von Person 1 und Person 2.
  final (String, String) namen;

  /// Alle Erklärungen des Jahres; leer, wenn es sich nicht rechnen lässt.
  final List<Erklaerungslage> lagen;
  final Jahresrahmen rahmen;

  /// Alle gespeicherten Erklärungen des Jahres.
  final List<SteuererklaerungZeile> zeilen;

  /// Der frühere Haken am Termin, solange er für das Jahr gilt.
  final Steuerhaken? alterHaken;

  /// Die Angaben zum Haushalt und ob sie schon festgehalten sind.
  final Jahresstand angaben;

  /// Der Stand jeder Nebenkostenabrechnung nach § 35a.
  final List<Paragraf35aStand> staende35a;
  final List<AbrechnungZeile> alleposten;

  /// Nummern der einmaligen Posten, die schon zu einem Bescheid gehören.
  final Set<int> vergeben;
  final Map<int, Postenzustand> zustaende;

  /// Das Jahr im Jahresabschluss, wenn es dort steht.
  final JahrZeile? archivjahr;

  /// Ob die Erklärung jeder Person mit Beratung entsteht: die eigene Angabe, sonst
  /// die aus einem früheren Jahr, sonst nein. Gilt auch, wenn [lage] fehlt.
  final Map<Belegperson, bool> beratungen;
  final int? planjahr;
  final double? grundfreibetragBeschlossen;

  int get jahr => schluessel.steuerjahr;
  Belegperson get person => schluessel.person;
  Erklaerungslage? get lage => lageVon(person);

  Erklaerungslage? lageVon(Belegperson person) =>
      lagen.where((l) => l.schluessel.person == person).firstOrNull;

  bool get zuZweit => rahmen.personenDerForm.length > 1;

  /// Ob es diese Erklärung in der Form des Jahres gibt.
  bool get gibtEs => rahmen.personenDerForm.contains(person);

  /// Gemeint ist der frühere Haken selbst, der für beide Erklärungen gilt – so
  /// steht er in der Liste der erledigten Termine.
  bool get fuerBeide => alterHaken != null && zuZweit && person == Belegperson.gemeinsam;

  String? get name => nameVon(person);

  String? nameVon(Belegperson person) => switch (person) {
        Belegperson.person1 => namen.$1,
        Belegperson.person2 => namen.$2,
        Belegperson.gemeinsam => null,
      };

  /// „ – Petra“ für Titel und Meldungen, „ von Petra“ im Fließtext.
  String get nachstrich => name == null ? '' : ' – $name';
  String get vonName => name == null ? '' : ' von $name';
  String get titel => erklaerungstitel(schluessel, name: name ?? '');

  SteuererklaerungZeile? zeileVon(Belegperson person) =>
      zeilen.where((z) => personAusText(z.person) == person).firstOrNull;

  SteuererklaerungZeile? get zeile => zeileVon(person);
  DateTime? get abgegebenAm => zeile?.abgegebenAm ?? alterHaken?.am;
  String get notiz => zeile?.abgegebenAm == null ? alterHaken?.notiz ?? '' : zeile!.notiz;
  bool get hatBescheid => zeile?.bescheidVom != null;

  /// Der einmalige Posten zum Bescheid, wenn es ihn noch gibt.
  AbrechnungZeile? get posten =>
      alleposten.where((p) => p.id == zeile?.abrechnungId).firstOrNull;

  /// Aus wie vielen Abrechnungen es für das Jahr festgehaltene Belege nach § 35a
  /// gibt.
  int get abrechnungenMitBelegen =>
      staende35a.where((s) => s.belege.any((b) => steuerjahrVon(b) == jahr)).length;

  /// Was mit der Abgabe für das Jahr festgehalten wird.
  List<Paragraf35aStand> get wirdFestgehalten => [
        for (final s in staende35a)
          if (s.automatisch && s.stichtag!.year == jahr) s,
      ];

  /// Abrechnungen, deren Beträge in keinem Steuerjahr zählen.
  List<Paragraf35aStand> get ohneStichtag => [
        for (final s in staende35a)
          if (s.ohneJahr) s,
      ];

  /// Ob es genau eine Abrechnung gibt; eine berichtigte zählt mit ihrer
  /// Berichtigung als eine.
  bool get eineAbrechnung =>
      staende35a.where((s) => s.lage != Paragraf35aLage.zaehltNicht).length == 1;

  bool get haushaltFestgehalten => angaben.herkunft != null;

  /// Womit der Bescheid verglichen wird. Ohne [lage] bleibt, was bei der Abgabe
  /// festgehalten wurde.
  ({double betrag, Vergleichsherkunft herkunft})? get vergleich => switch (zeile) {
        _ when lage != null => lage!.vergleich,
        SteuererklaerungZeile(schaetzungErgebnis: final betrag?)
            when jahr >= ersterSteuerjahrMitTerminen =>
          (betrag: betrag, herkunft: Vergleichsherkunft.abgabe),
        _ => null,
      };
}

/// Lädt, solange eine der Quellen neu lädt; ein Fehler heißt, dass sich etwas
/// nicht lesen lässt.
final _grundlageProvider =
    Provider.family<AsyncValue<Erklaerungsgrundlage>, Erklaerungsschluessel>((ref, schluessel) {
  final jahr = schluessel.steuerjahr;
  final zeilen = ref.watch(steuererklaerungenProvider);
  final erledigte = ref.watch(erledigteTermineProvider);
  final posten = ref.watch(abrechnungenProvider);
  final zustaende = ref.watch(postenzustaendeProvider);
  final archivjahre = ref.watch(archivjahreProvider);
  final angaben = ref.watch(jahresangabenProvider(jahr));
  final nebenkosten = ref.watch(paragraf35aStaendeProvider);
  final rahmen = ref.watch(jahresrahmenProvider(jahr));
  final offen = nochNichtFrisch<Erklaerungsgrundlage>([
    zeilen,
    erledigte,
    posten,
    zustaende,
    archivjahre,
    angaben,
    nebenkosten,
    rahmen,
    ref.watch(personenProvider),
  ]);
  if (offen != null) return offen;
  // Alles ist gelesen: Ein Fehler heißt hier nur noch, dass sich das Jahr nicht
  // rechnen lässt.
  final gerechnet = ref.watch(erklaerungsjahrProvider(jahr));
  if (gerechnet.isLoading) return const AsyncLoading();
  final desJahres = [
    for (final z in zeilen.requireValue)
      if (z.steuerjahr == jahr) z,
  ];
  final archivjahr = archivjahre.requireValue.where((j) => j.jahr == jahr).firstOrNull;
  try {
    pruefeJahresbetraege(desJahres, archivjahr);
  } on UnsupportedError catch (fehler, spur) {
    return AsyncError(fehler, spur);
  }
  return AsyncData(Erklaerungsgrundlage._(
    schluessel: schluessel,
    namen: ref.watch(personennamenProvider),
    lagen: gerechnet.hasError ? const [] : gerechnet.value?.lagen ?? const [],
    rahmen: rahmen.requireValue,
    zeilen: desJahres,
    alterHaken: geltenderSteuerhaken(
      jahr,
      zeilenDesJahres: [for (final z in desJahres) ?erklaerungsdatenAus(z)],
      erledigte: erledigte.requireValue,
    ),
    angaben: angaben.requireValue,
    staende35a: nebenkosten.requireValue,
    alleposten: posten.requireValue,
    vergeben: {for (final z in zeilen.requireValue) ?z.abrechnungId},
    zustaende: zustaende.requireValue,
    archivjahr: archivjahr,
    beratungen: {
      for (final person in Belegperson.values)
        person: geltendeBeratung((steuerjahr: jahr, person: person), [
          for (final z in zeilen.requireValue)
            if (personAusText(z.person) case final wer?)
              (schluessel: (steuerjahr: z.steuerjahr, person: wer), beratung: z.beratung),
        ]).beratung,
    },
    planjahr: ref.watch(planjahrProvider),
    grundfreibetragBeschlossen: gerechnet.hasError
        ? null
        : ref.watch(steueruebersichtFuerProvider(jahr)).value?.grundfreibetragBeschlossen,
  ));
});

// ---- Vorauszahlungen ----

/// „ (275,00 €)“ für die Summe der [raten]; leer, wenn ein Betrag beschädigt ist:
/// Er lässt sich nicht summieren.
String _summenklammer(List<Vorauszahlung> raten) =>
    raten.every((r) => gueltigeBetraege(r.betraege))
        ? ' (${euro(summeAufCent([for (final r in raten) r.summe]))})'
        : '';

/// Dass die bei der Abgabe festgehaltene Schätzung eine andere gezahlte Steuer
/// enthält als die von heute. `null` ohne Raten zu dieser Erklärung, ohne
/// festgehaltene Schätzung zum Vergleichen oder wenn beides auf den Cent gleich
/// ist.
String? ratenabweichung(Erklaerungslage l) {
  final festgehalten = l.festgehalten?.bereitsGezahlt;
  if (l.raten.isEmpty ||
      festgehalten == null ||
      l.vergleich?.herkunft != Vergleichsherkunft.abgabe) {
    return null;
  }
  final heute = l.schaetzung.bereitsGezahlt;
  return unterschiedAufCent(heute, festgehalten) == 0
      ? null
      : 'Die festgehaltene Schätzung enthält ${euro(festgehalten)} bereits gezahlte Steuer, '
          'nach heutigem Stand sind es ${euro(heute)}.';
}

// ---- Laden, melden, nachfragen ----

/// Ob die Anbieter zeigen, was gerade in der Datenbank steht. Was sich nicht lesen
/// lässt, meldet der Anbieter selbst.
Future<bool> _wieDatenbank(ProviderContainer container) async {
  final db = container.read(datenbankProvider);
  Future<bool> gleich<T>(
    ProviderListenable<AsyncValue<List<T>>> anbieter,
    Future<List<T>> Function() lesen,
  ) async {
    final jetzt = await lesen();
    final stand = container.read(anbieter);
    return stand.hasError ||
        stand.hasValue && setEquals(stand.requireValue.toSet(), jetzt.toSet());
  }

  try {
    return await gleich(steuererklaerungenProvider, db.select(db.steuererklaerungen).get) &&
        await gleich(erledigteTermineProvider, db.select(db.erledigteTermine).get) &&
        await gleich(abrechnungenProvider, db.select(db.abrechnungen).get) &&
        await gleich(archivjahreProvider, db.select(db.jahre).get) &&
        await gleich(vorauszahlungenProvider, db.select(db.steuervorauszahlungen).get);
  } catch (_) {
    return true;
  }
}

/// Wartet, bis [anbieter] den Stand der Datenbank von jetzt hat – mit Wert oder
/// Fehler. Hört dabei zu: Ein Anbieter, den gerade niemand beobachtet, lädt sonst
/// nicht zu Ende.
Future<AsyncValue<T>> _geladen<T>(
  ProviderContainer container,
  ProviderListenable<AsyncValue<T>> anbieter,
) async {
  final fertig = Completer<AsyncValue<T>>();
  var abgeglichen = false;
  final abo = container.listen<AsyncValue<T>>(anbieter, (_, neu) {
    if (abgeglichen && !fertig.isCompleted && !neu.isLoading) fertig.complete(neu);
  });
  // Wer nicht beobachtet wird, holt nichts nach; der Abgleich braucht alle fünf.
  final quellen = [
    for (final quelle in [
      steuererklaerungenProvider,
      erledigteTermineProvider,
      abrechnungenProvider,
      archivjahreProvider,
      vorauszahlungenProvider,
    ])
      container.listen<Object?>(quelle, (_, _) {}),
  ];
  try {
    // Hat eine Zeit lang niemand zugehört, nennen die Anbieter zuerst einen
    // früheren Stand und holen die Änderungen seitdem nacheinander nach; ein
    // Dialog zeigte dann alte Werte und schriebe sie zurück. Deshalb zählt erst,
    // was mit der Datenbank übereinstimmt. Begrenzt, falls eine Quelle hängt: Dann
    // wartet das Ende auf sie, und beim Schreiben prüft das Repository noch einmal.
    var runde = 0;
    do {
      await Future<void>.delayed(Duration.zero);
    } while (!await _wieDatenbank(container) && ++runde < 100);
    await Future<void>.delayed(Duration.zero);
    abgeglichen = true;
    final stand = abo.read();
    return stand.isLoading ? await fertig.future : stand;
  } finally {
    for (final quelle in quellen) {
      quelle.close();
    }
    abo.close();
  }
}

/// Zu einem Jahr lässt sich gerade etwas nicht lesen; der Grund ist [ursache].
class _NichtLesbar implements Exception {
  const _NichtLesbar(this.jahr, this.ursache);

  final int jahr;
  final Object ursache;

  @override
  String toString() =>
      'Die Angaben zu $jahr lassen sich gerade nicht lesen. (${fehlerKurz(ursache)})';
}

/// Der Wert von [stand]; wirft [_NichtLesbar], wenn er ein Fehler ist.
T _gelesen<T>(AsyncValue<T> stand, int jahr) =>
    stand.hasError ? throw _NichtLesbar(jahr, stand.error!) : stand.requireValue;

Future<Erklaerungsgrundlage> _grundlage(
  ProviderContainer container,
  Erklaerungsschluessel schluessel,
) async =>
    _gelesen(await _geladen(container, _grundlageProvider(schluessel)), schluessel.steuerjahr);

Future<Jahresrahmen> _frischerRahmen(ProviderContainer container, int jahr) async =>
    _gelesen(await _geladen(container, jahresrahmenProvider(jahr)), jahr);

void _melden(ScaffoldMessengerState melder, String text, {SnackBarAction? aktion}) {
  melder
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      // Auch mit „Rückgängig“ verschwindet sie von selbst.
      persist: false,
      content: Text(text),
      action: aktion,
    ));
}

/// Dass die Rücknahme die festgehaltenen Belege nach § 35a aus so vielen
/// [abrechnungen] stehen lässt; `null` ohne Belege.
String? _belegeBleiben(int abrechnungen) => switch (abrechnungen) {
      0 => null,
      1 => 'Festgehaltene Beträge aus der Nebenkostenabrechnung bleiben.',
      final n => 'Festgehaltene §\u00A035a-Beträge aus $n Abrechnungen bleiben.',
    };
const _laedtNoch = 'Die Daten werden noch geladen.';
const _ratenEintragen = 'Vorauszahlungen eintragen …';
const _zuerstBescheid = 'Zum Zurücknehmen entfernst du zuerst den Bescheid.';

String _nichtGespeichert(Object fehler) => fehler is _NichtLesbar
    ? '$fehler'
    : 'Das ließ sich nicht speichern. (${fehlerKurz(fehler)})';

/// Der Text der Fehlerzeile: [anfang] mit dem Grund. Hat sich der Stand seit dem
/// Öffnen geändert oder fehlt der Posten, hilft der Grund nicht weiter.
String _fehlertext(Object fehler, String anfang) => switch (fehler) {
      AbgabeVorhanden() || BescheidVorhanden() || KeinBescheid() || ErklaerungFehlt() =>
        'Diese Erklärung wurde inzwischen geändert. Schließ den Dialog und öffne ihn neu.',
      StateError(message: postenGibtEsNicht) => postenGibtEsNicht,
      _NichtLesbar() => '$fehler',
      _ => '$anfang (${fehlerKurz(fehler)})',
    };

/// Hängt an [meldung] an, wenn das Jahr seine festgehaltenen Angaben behält,
/// obwohl keine Erklärung mehr einen Stand hat. Von einer Abgabe ist nur die Rede,
/// wenn eine zurückgenommen wurde: Auch ein Bescheid und „keine Erklärung“ halten
/// die Angaben fest.
String _mitLoesung(String meldung, Angabenloesung loesung, int jahr, {bool abgabe = false}) {
  if (loesung != Angabenloesung.behalten) return meldung;
  final angaben = abgabe ? 'die Angaben, die bei der Abgabe galten' : 'die festgehaltenen Angaben';
  return '$meldung $jahr behält $angaben. Lösen kannst du sie im Modul „Steuer“ unter „Haushalt“.';
}

/// Wobei der Betrag im Jahresabschluss im Weg steht.
enum _Archivanlass { eintragen, bescheidEntfernen, keineErklaerung }

/// „Ergebnis im Jahresabschluss ersetzen?“ mit drei Knöpfen – deshalb nicht über
/// [rueckfrage]. `null` heißt abbrechen, auch mit Escape oder einem Klick daneben.
Future<Archivwahl?> _archivfrage(
  BuildContext context,
  ArchivbetragWeichtAb f,
  _Archivanlass anlass,
) {
  final (grund, ersetzen) = switch (anlass) {
    // Ergeben die Bescheide eine Summe, sagt sie mehr als der Anlass.
    _ when f.summe != null => (
        'Aus den Bescheiden ergeben sich ${euroMitVorzeichen(f.summe!)}.',
        'Ersetzen',
      ),
    _Archivanlass.bescheidEntfernen => (
        'Es stammt nicht aus dem Bescheid, den du entfernst.',
        'Zurücksetzen',
      ),
    _Archivanlass.keineErklaerung => (
        'Du legst fest, dass es keine Erklärung gibt.',
        'Entfernen',
      ),
    _Archivanlass.eintragen => ('Es stammt nicht aus den Bescheiden.', 'Zurücksetzen'),
  };
  return showDialog<Archivwahl>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: const Text('Ergebnis im Jahresabschluss ersetzen?'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: rueckfrageTextbreite),
        child: Text(
          'Im Jahresabschluss ${f.jahr} steht als Steuerergebnis '
          '${euroMitVorzeichen(f.archiv)}. $grund',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(Archivwahl.behalten),
          child: const Text('So lassen'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(Archivwahl.ersetzen),
          child: Text(ersetzen),
        ),
      ],
    ),
  );
}

/// Führt [vorgang] aus. Steht im Jahresabschluss ein anderer Betrag von Hand, hat
/// er nichts geschrieben; dann wird gefragt und mit der Antwort noch einmal
/// begonnen. `null` heißt abgebrochen, und nichts hat sich geändert.
Future<({T wert, Archivwahl? wahl})?> _mitArchivfrage<T>(
  BuildContext context,
  _Archivanlass anlass,
  Future<T> Function(Archivwahl? wahl) vorgang,
) async {
  try {
    return (wert: await vorgang(null), wahl: null);
  } on ArchivbetragWeichtAb catch (f) {
    if (!context.mounted) return null;
    final wahl = await _archivfrage(context, f, anlass);
    if (wahl == null) return null;
    return (wert: await vorgang(wahl), wahl: wahl);
  }
}

// ---- Öffnen ----

/// Die Erklärungen, zu denen gerade etwas aufgeht oder offen ist.
final _laufendeProvider = Provider<Set<Erklaerungsschluessel>>((ref) => {});

/// Führt [vorgang] aus, außer zu [schluessel] läuft schon einer: Bis alles gelesen
/// ist, steht noch kein Dialog da, und ein Doppelklick öffnete zwei übereinander.
Future<void> _einzeln(
  ProviderContainer container,
  Erklaerungsschluessel schluessel,
  Future<void> Function() vorgang,
) async {
  final laufende = container.read(_laufendeProvider);
  if (!laufende.add(schluessel)) return;
  try {
    await vorgang();
  } finally {
    laufende.remove(schluessel);
  }
}

/// Öffnet einen Dialog zu einer Erklärung, sobald alles geladen ist. Bis er
/// schließt, bleibt die Grundlage beobachtet. [auchHaken] lässt neben den
/// Erklärungen des Jahres den früheren Haken für beide zu.
Future<void> _oeffne(
  BuildContext context,
  Erklaerungsschluessel schluessel,
  Widget? Function(Erklaerungsgrundlage ausgang) dialog, {
  bool auchHaken = false,
}) {
  final container = ProviderScope.containerOf(context, listen: false);
  return _einzeln(
    container,
    schluessel,
    () => _ladeUndZeige(context, container, schluessel, dialog, auchHaken: auchHaken),
  );
}

Future<void> _ladeUndZeige(
  BuildContext context,
  ProviderContainer container,
  Erklaerungsschluessel schluessel,
  Widget? Function(Erklaerungsgrundlage ausgang) dialog, {
  required bool auchHaken,
}) async {
  final melder = ScaffoldMessenger.of(context);
  final abo = container.listen(_grundlageProvider(schluessel), (_, _) {});
  try {
    final stand = await _geladen(container, _grundlageProvider(schluessel));
    if (stand.hasError) {
      _melden(melder, '${_NichtLesbar(schluessel.steuerjahr, stand.error!)}');
      return;
    }
    final ausgang = stand.requireValue;
    // Die Liste, aus der geöffnet wird, kann einen Augenblick älter sein.
    if (!ausgang.gibtEs && !(auchHaken && ausgang.fuerBeide)) {
      _melden(melder, 'Diese Erklärung gibt es für ${ausgang.jahr} nicht mehr.');
      return;
    }
    final inhalt = dialog(ausgang);
    if (inhalt == null || !context.mounted) return;
    await showDialog<bool>(context: context, builder: (_) => inhalt);
  } finally {
    abo.close();
  }
}

/// Öffnet „Abgabe eintragen“ oder, wenn schon eine eingetragen ist, „Abgabe
/// bearbeiten“. Vor [ersterSteuerjahrMitTerminen] und nach einem Bescheid lässt
/// sich keine mehr eintragen; dann geschieht nichts.
///
/// Gilt noch der frühere Haken für zwei Erklärungen, meint
/// [Belegperson.gemeinsam] den Haken für beide.
Future<void> zeigeAbgabe(
  BuildContext context,
  WidgetRef ref, {
  required int steuerjahr,
  required Belegperson person,
}) =>
    _oeffne(
      context,
      (steuerjahr: steuerjahr, person: person),
      (ausgang) => ausgang.abgegebenAm == null &&
              (steuerjahr < ersterSteuerjahrMitTerminen || ausgang.hatBescheid)
          ? null
          : AbgabeDialog(ausgang: ausgang),
      auchHaken: true,
    );

/// Öffnet „Steuerbescheid eintragen“ oder „bearbeiten“, auch für frühere Jahre.
Future<void> zeigeBescheid(
  BuildContext context,
  WidgetRef ref, {
  required int steuerjahr,
  required Belegperson person,
}) =>
    _oeffne(
      context,
      (steuerjahr: steuerjahr, person: person),
      (ausgang) => BescheidDialog(ausgang: ausgang),
    );

/// Öffnet „Frist und Abgabepflicht“ – nur ab [ersterSteuerjahrMitTerminen].
Future<void> zeigeFristUndPflicht(
  BuildContext context,
  WidgetRef ref, {
  required int steuerjahr,
  required Belegperson person,
}) async {
  if (steuerjahr < ersterSteuerjahrMitTerminen) return;
  await _oeffne(
    context,
    (steuerjahr: steuerjahr, person: person),
    (ausgang) => FristDialog(ausgang: ausgang),
  );
}

// ---- Zurücknehmen, entfernen, keine Erklärung ----

/// Führt einen Vorgang zu [schluessel] ohne Dialog aus; was dabei scheitert, steht
/// als Meldung da.
Future<void> _alsMeldung(
  BuildContext context,
  Erklaerungsschluessel schluessel,
  Future<void> Function(ProviderContainer container) vorgang,
) {
  final melder = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  return _einzeln(container, schluessel, () async {
    try {
      await vorgang(container);
    } catch (fehler) {
      _melden(melder, _nichtGespeichert(fehler));
    }
  });
}

/// Nimmt die Abgabe nach einer Rückfrage zurück und meldet es. Mit einem Bescheid
/// geht das nicht. [Belegperson.gemeinsam] meint wie bei [zeigeAbgabe] den
/// früheren Haken für beide.
Future<void> abgabeZuruecknehmen(
  BuildContext context,
  WidgetRef ref, {
  required int steuerjahr,
  required Belegperson person,
}) =>
    _alsMeldung(
      context,
      (steuerjahr: steuerjahr, person: person),
      (container) =>
          _nimmAbgabeZurueck(context, container, (steuerjahr: steuerjahr, person: person)),
    );

/// Entfernt den Bescheid nach einer Rückfrage und meldet es.
Future<void> bescheidEntfernen(
  BuildContext context,
  WidgetRef ref, {
  required int steuerjahr,
  required Belegperson person,
}) =>
    _alsMeldung(
      context,
      (steuerjahr: steuerjahr, person: person),
      (container) =>
          _entferneBescheid(context, container, (steuerjahr: steuerjahr, person: person)),
    );

/// Legt nach einer Rückfrage fest, dass es keine Erklärung gibt. Vor
/// [ersterSteuerjahrMitTerminen] gibt es das nicht; dann geschieht nichts. Eine
/// eingetragene Abgabe oder ein Bescheid steht im Weg – das sagt die Meldung. Ist
/// es schon so festgelegt, geschieht ebenfalls nichts.
Future<void> keineErklaerungFestlegen(
  BuildContext context,
  WidgetRef ref, {
  required int steuerjahr,
  required Belegperson person,
}) async {
  if (steuerjahr < ersterSteuerjahrMitTerminen) return;
  await _alsMeldung(context, (steuerjahr: steuerjahr, person: person), (container) async {
    final melder = ScaffoldMessenger.of(context);
    final g = await _grundlage(container, (steuerjahr: steuerjahr, person: person));
    if (g.hatBescheid) throw BescheidVorhanden(steuerjahr, person);
    // Ein zweites Festlegen setzte nur den Tag neu, und „Rückgängig“ danach nähme
    // auch das erste zurück.
    if (g.zeile?.keineErklaerungAm != null) return;
    if (g.zeile?.abgegebenAm != null) throw AbgabeVorhanden(steuerjahr, person);
    if (!context.mounted || !await _keineErklaerungBestaetigt(context, g)) return;
    if (!context.mounted) return;
    final ergebnis = await _mitArchivfrage(
      context,
      _Archivanlass.keineErklaerung,
      (archiv) async {
        final rahmen = await _frischerRahmen(container, steuerjahr);
        return container.read(steuererklaerungenRepositoryProvider).keineErklaerungSetzen(
              rahmen,
              person: person,
              am: rahmen.am,
              archiv: archiv,
            );
      },
    );
    if (ergebnis == null) return;
    _melden(
      melder,
      'Für $steuerjahr${g.nachstrich} ist keine Erklärung vorgesehen.',
      aktion: _rueckgaengig(
        melder,
        () => _nimmKeineErklaerungZurueck(
          container,
          g,
          Archivwahl.behalten,
          spur: ergebnis.wert,
        ),
      ),
    );
  });
}

/// Nimmt „keine Erklärung“ zurück und meldet es. Hier wird nicht gefragt: Es geht
/// nichts verloren, was sich nicht mit einem Klick wieder festlegen ließe. Nur ein
/// Betrag von Hand im Jahresabschluss braucht eine Antwort.
Future<void> keineErklaerungZuruecknehmen(
  BuildContext context,
  WidgetRef ref, {
  required int steuerjahr,
  required Belegperson person,
}) =>
    _alsMeldung(context, (steuerjahr: steuerjahr, person: person), (container) async {
      final melder = ScaffoldMessenger.of(context);
      final g = await _grundlage(container, (steuerjahr: steuerjahr, person: person));
      if (!context.mounted) return;
      final ergebnis = await _mitArchivfrage(
        context,
        _Archivanlass.eintragen,
        (archiv) => _nimmKeineErklaerungZurueck(container, g, archiv),
      );
      if (ergebnis != null) _melden(melder, ergebnis.wert);
    });

/// „Rückgängig“ in einer Meldung: [vorgang] ergibt die nächste. Die Seite braucht
/// es dafür nicht mehr.
SnackBarAction _rueckgaengig(
  ScaffoldMessengerState melder,
  Future<String> Function() vorgang,
) =>
    SnackBarAction(
      label: 'Rückgängig',
      onPressed: () async {
        try {
          _melden(melder, await vorgang());
        } on BescheidVorhanden {
          _melden(melder, _zuerstBescheid);
        } catch (fehler) {
          _melden(melder, _nichtGespeichert(fehler));
        }
      },
    );

Future<String> _nimmKeineErklaerungZurueck(
  ProviderContainer container,
  Erklaerungsgrundlage g,
  Archivwahl? archiv, {
  Archivspur? spur,
}) async {
  final rahmen = await _frischerRahmen(container, g.jahr);
  final loesung = await container
      .read(steuererklaerungenRepositoryProvider)
      .keineErklaerungZuruecknehmen(rahmen, person: g.person, archiv: archiv, spur: spur);
  // Offen ist sie danach nicht immer: Es kann ein endgültiges Ergebnis im
  // Jahresabschluss stehen, oder es gibt keine Einkünfte.
  final danach = await _geladen(container, _grundlageProvider(g.schluessel));
  final offen = !danach.hasError && (danach.requireValue.lage?.offen ?? false);
  return _mitLoesung(
    offen
        ? 'Die ${g.titel} ist wieder offen.'
        : 'Die Festlegung „Keine Erklärung“ für ${g.jahr}${g.nachstrich} ist zurückgenommen.',
    loesung,
    g.jahr,
  );
}

/// Ob mit der Abgabe von [g] der frühere Haken selbst verschwindet, für alle
/// Erklärungen zugleich. Sonst wird er vorher zu einzelnen Abgaben.
bool _nimmtHaken(Erklaerungsgrundlage g) =>
    g.alterHaken != null && (g.fuerBeide || g.jahr < ersterSteuerjahrMitTerminen);

/// Was für eine Erklärung gilt, sobald ihre Abgabe zurückgenommen oder ihr Bescheid
/// entfernt ist.
enum _Ruecknahmefolge {
  offen,

  /// Im Jahresabschluss steht ein endgültiges Steuerergebnis; damit bleibt sie
  /// erledigt.
  archiv,

  /// Weder noch, etwa ohne Einkünfte oder wenn sich das Jahr nicht rechnen lässt.
  unbestimmt,
}

/// Sagt voraus, was nach dem Zurücknehmen der Abgabe von [g] gilt. Der Stand kommt
/// aus denselben Regeln wie in den Anbietern, nur mit den Zeilen von danach. Beim
/// früheren Haken für beide zählt eine Folge nur, wenn sie beide trifft. Vor
/// [ersterSteuerjahrMitTerminen] gibt es kein „offen“ und deshalb nichts zu sagen.
_Ruecknahmefolge _ruecknahmefolge(Erklaerungsgrundlage g) {
  if (g.jahr < ersterSteuerjahrMitTerminen) return _Ruecknahmefolge.unbestimmt;
  final haken = g.alterHaken;
  final zeilen = [
    for (final z in g.zeilen)
      personAusText(z.person) == g.person ? z.copyWith(abgegebenAm: const Value(null)) : z,
  ];
  final danach = [
    // Solange der Haken gilt, hat keine Zeile einen Stand.
    if (haken != null && !_nimmtHaken(g))
      for (final person in g.rahmen.personenDerForm)
        if (person != g.person && _bekommtHaken(g, person))
          (daten: Erklaerungsdaten(person: person, abgegebenAm: haken.am), ergebnis: null),
    for (final z in zeilen)
      if (erklaerungsdatenAus(z) case final daten?) (daten: daten, ergebnis: z.bescheidErgebnis),
  ];
  final erwartung = g.rahmen.erwartung;
  final bescheide = bescheidstandAus(danach, erwartung: erwartung);
  final archivjahr = g.archivjahr;
  // Fehlt ohne diese Abgabe kein Bescheid mehr, trägt das Zurücknehmen die Summe in
  // ein leeres Ergebnis ein; von Hand erledigt ist das Jahr dann nicht mehr.
  final fuelltArchiv = archivjahr?.steuerErgebnis == null &&
      bescheide.vollstaendig &&
      bescheide != bescheidstand(g.zeilen, erwartung: erwartung);
  final archiv = !fuelltArchiv && archivVonHandErledigt(archivjahr, bescheide)
      ? (ergebnis: archivjahr!.steuerErgebnis, vorlaeufig: archivjahr.steuerVorlaeufig)
      : null;

  final folgen = {
    for (final p in g.fuerBeide ? g.rahmen.personenDerForm : [g.person])
      _folgeFuer(g, p, zeilen: [for (final (:daten, ergebnis: _) in danach) daten], archiv: archiv),
  };
  return folgen.length == 1 ? folgen.single : _Ruecknahmefolge.unbestimmt;
}

/// Was für die Erklärung von [person] gilt, wenn vom Jahr nur noch die [zeilen] und
/// das von Hand erledigte Ergebnis im [archiv] da sind.
_Ruecknahmefolge _folgeFuer(
  Erklaerungsgrundlage g,
  Belegperson person, {
  required List<Erklaerungsdaten> zeilen,
  required Archivsteuer? archiv,
}) {
  final stand =
      standVon(person, zeilenDesJahres: zeilen, archiv: archiv, alterHaken: null);
  if (stand.quelle == Standquelle.archiv && stand.stand == Erklaerungsstand.bescheid) {
    return _Ruecknahmefolge.archiv;
  }
  final lage = g.lageVon(person);
  if (lage == null) return _Ruecknahmefolge.unbestimmt;
  final offen = istOffen(
    steuerjahr: g.jahr,
    stand: stand.stand,
    hatLohnOderRente: lage.schaetzung.hatLohnOderRente,
    pflichtWirkt: lage.pflicht.wirkt(jahrHatEinkuenfte: !lage.jahrOhneAngaben),
    pflichtMoeglich: lage.pflicht.lage == Pflichtlage.moeglich,
  );
  return offen ? _Ruecknahmefolge.offen : _Ruecknahmefolge.unbestimmt;
}

/// Was die Rückfrage zum Zurücknehmen der Abgabe von [g] ankündigt.
String _ruecknahmefrage(Erklaerungsgrundlage g) {
  final jahr = g.jahr;
  if (_nimmtHaken(g) && jahr < ersterSteuerjahrMitTerminen) {
    return 'Der Haken für die Steuererklärung $jahr wird entfernt.';
  }
  final verloren = g.alterHaken != null
      ? 'Datum und Notiz des Hakens gehen verloren.'
      : g.zeile?.schaetzungAm == null
          ? 'Datum und Notiz gehen verloren.'
          : 'Datum, Notiz und die festgehaltene Schätzung gehen verloren.';
  final folge = _ruecknahmefolge(g);
  final beide = 'Steuererklärungen $jahr von ${g.namen.$1} und ${g.namen.$2}';
  if (folge == _Ruecknahmefolge.offen) {
    return g.fuerBeide
        ? 'Die $beide gelten danach wieder als offen. $verloren'
        : 'Die Steuererklärung $jahr${g.vonName} gilt danach wieder als offen. $verloren';
  }
  final entfernt = g.fuerBeide
      ? 'Die Abgaben der $beide werden entfernt.'
      : 'Die Abgabe der Steuererklärung $jahr${g.vonName} wird entfernt.';
  if (folge != _Ruecknahmefolge.archiv) return '$entfernt $verloren';
  return '$entfernt ${_bleibtErledigt(g)} $verloren';
}

/// Warum die Erklärung ohne Abgabe und Bescheid trotzdem erledigt ist.
String _bleibtErledigt(Erklaerungsgrundlage g) {
  final bleibt = g.fuerBeide ? 'die Erklärungen gelten' : 'die Erklärung gilt';
  return 'Im Jahresabschluss ${g.jahr} steht schon ein Steuerergebnis, $bleibt deshalb '
      'weiter als erledigt.';
}

/// Die Meldung dazu, aus dem Stand [g] von unmittelbar davor.
String _ruecknahmemeldung(Erklaerungsgrundlage g) {
  final jahr = g.jahr;
  if (_nimmtHaken(g) && jahr < ersterSteuerjahrMitTerminen) {
    return 'Der Haken für die Steuererklärung $jahr ist zurückgenommen.';
  }
  final offen = _ruecknahmefolge(g) == _Ruecknahmefolge.offen;
  if (g.fuerBeide) {
    final beide = 'Steuererklärungen $jahr von ${g.namen.$1} und ${g.namen.$2}';
    return offen
        ? 'Die $beide sind wieder offen.'
        : 'Die Abgaben der $beide sind zurückgenommen.';
  }
  return offen
      ? 'Die ${g.titel} ist wieder offen.'
      : 'Die Abgabe der Steuererklärung $jahr${g.vonName} ist zurückgenommen.';
}

/// Nimmt die Abgabe von [ausgang] ohne Rückfrage zurück; [jetzt] ist der Stand
/// unmittelbar davor. Mit [beratung] steht dort danach dieser Wert. Ergibt die
/// Meldung danach.
Future<String> _schreibeRuecknahme(
  ProviderContainer container,
  Erklaerungsgrundlage ausgang, {
  required Erklaerungsgrundlage jetzt,
  Value<bool?> beratung = const Value.absent(),
}) async {
  final repo = container.read(steuererklaerungenRepositoryProvider);
  final loesung = _nimmtHaken(ausgang)
      ? await repo.alterHakenZuruecknehmen(jetzt.rahmen)
      : await repo.abgabeZuruecknehmen(
          jetzt.rahmen,
          person: ausgang.person,
          beratung: beratung,
        );
  return _mitLoesung(_ruecknahmemeldung(jetzt), loesung, jetzt.jahr, abgabe: true);
}

/// Ob die Erklärung der anderen Person abgegeben bleibt, wenn [g] zurückgenommen
/// wird; ergibt ihren Namen. Der frühere Haken wird dabei zur Abgabe jeder
/// Erklärung, mit der im Jahr zu rechnen ist – vor [ersterSteuerjahrMitTerminen]
/// verschwindet er für beide.
String? _bleibtAbgegeben(Erklaerungsgrundlage g) {
  if (!g.zuZweit || g.person == Belegperson.gemeinsam || _nimmtHaken(g)) return null;
  final andere = g.rahmen.personenDerForm.firstWhere((p) => p != g.person);
  final zeile = g.zeileVon(andere);
  final bleibt = g.alterHaken != null
      ? _bekommtHaken(g, andere)
      : zeile?.abgegebenAm != null && zeile?.bescheidVom == null;
  return bleibt ? g.nameVon(andere) : null;
}

/// Ob der frühere Haken beim Umwandeln auch zur Abgabe von [person] wird, wenn
/// der Vorgang selbst jemand anderen betrifft.
bool _bekommtHaken(Erklaerungsgrundlage g, Belegperson person) {
  final erwartung = g.rahmen.erwartung;
  return !erwartung.sicher ||
      erwartung.personen.isEmpty ||
      erwartung.personen.contains(person);
}

/// Alle, deren Erklärung beim Bearbeiten des früheren Hakens für beide eine Abgabe
/// bekommt. Nur für sie gilt, was der Dialog dabei schreibt.
List<Belegperson> _hakenpersonen(Erklaerungsgrundlage g) => [
      for (final person in g.rahmen.personenDerForm)
        if (_bekommtHaken(g, person)) person,
    ];

/// Fragt „Abgabe zurücknehmen?“, schreibt und meldet es. `false`, wenn nichts
/// geschehen ist.
Future<bool> _nimmAbgabeZurueck(
  BuildContext context,
  ProviderContainer container,
  Erklaerungsschluessel schluessel,
) async {
  final melder = ScaffoldMessenger.of(context);
  final g = await _grundlage(container, schluessel);
  if (g.hatBescheid) {
    _melden(melder, _zuerstBescheid);
    return false;
  }
  if (g.abgegebenAm == null) throw ErklaerungFehlt(g.jahr, g.person);
  if (!context.mounted) return false;
  final bleibt = _bleibtAbgegeben(g);
  final bestaetigt = await rueckfrage(
    context,
    titel: 'Abgabe zurücknehmen?',
    text: _ruecknahmefrage(g),
    bestaetigen: 'Zurücknehmen',
    gefuellt: true,
    hinweise: [
      if (bleibt != null)
        Rueckfragehinweis(StatusTyp.info, 'Die Erklärung von $bleibt bleibt abgegeben.'),
      if (_belegeBleiben(g.abrechnungenMitBelegen) case final satz?)
        Rueckfragehinweis(StatusTyp.info, satz),
    ],
  );
  if (!bestaetigt) return false;
  final jetzt = await _grundlage(container, schluessel);
  _melden(melder, await _schreibeRuecknahme(container, g, jetzt: jetzt));
  return true;
}

/// Die Erklärungen des Jahres, wie sie ohne den Bescheid von [g] dastehen.
List<SteuererklaerungZeile> _ohneBescheid(Erklaerungsgrundlage g) => [
      for (final z in g.zeilen)
        personAusText(z.person) == g.person
            ? z.copyWith(bescheidVom: const Value(null), bescheidErgebnis: const Value(null))
            : z,
    ];

/// Was für die Erklärung von [g] gilt, sobald ihr Bescheid entfernt ist, in einem
/// Satz; `null`, wenn sich das nicht sagen lässt. Weicht der Betrag im
/// Jahresabschluss ab, entscheidet darüber erst die zweite Rückfrage.
String? _nachDemBescheid(Erklaerungsgrundlage g) {
  final zeile = g.zeile;
  if (zeile?.abgegebenAm != null) return 'Die Erklärung gilt danach wieder als abgegeben.';
  if (zeile?.keineErklaerungAm != null) return 'Danach steht hier wieder „Keine Erklärung“.';

  final erwartung = g.rahmen.erwartung;
  final zeilen = _ohneBescheid(g);
  final nachher = bescheidstand(zeilen, erwartung: erwartung);
  var archivjahr = g.archivjahr;
  if (archivjahr != null) {
    try {
      final neu = nachgefuehrteSteuer(
        archivjahr,
        vorher: bescheidstand(g.zeilen, erwartung: erwartung),
        nachher: nachher,
      );
      if (neu != null) {
        archivjahr = archivjahr.copyWith(
          steuerErgebnis: Value(neu.ergebnis),
          steuerVorlaeufig: Value(neu.vorlaeufig),
        );
      }
    } on ArchivbetragWeichtAb {
      return null;
    }
  }
  final folge = _folgeFuer(
    g,
    g.person,
    zeilen: [for (final z in zeilen) ?erklaerungsdatenAus(z)],
    archiv: archivVonHandErledigt(archivjahr, nachher)
        ? (ergebnis: archivjahr!.steuerErgebnis, vorlaeufig: archivjahr.steuerVorlaeufig)
        : null,
  );
  return switch (folge) {
    _Ruecknahmefolge.offen => 'Die Erklärung gilt danach wieder als offen.',
    _Ruecknahmefolge.archiv => _bleibtErledigt(g),
    _Ruecknahmefolge.unbestimmt => null,
  };
}

/// Was sich am Steuerergebnis im Jahresabschluss ändert, wenn der Bescheid von [g]
/// verschwindet; `null`, wenn nichts. Ein Betrag, der nicht aus den Bescheiden
/// stammt, gehört in die zweite Rückfrage.
String? _archivfolge(Erklaerungsgrundlage g) {
  final archiv = g.archivjahr;
  if (archiv == null || archiv.steuerVorlaeufig == true) return null;
  final erwartung = g.rahmen.erwartung;
  final vorher = bescheidstand(g.zeilen, erwartung: erwartung);
  if (!vorher.gleichtSumme(archiv.steuerErgebnis)) return null;
  final nachher = bescheidstand(_ohneBescheid(g), erwartung: erwartung);
  if (nachher.sicher && nachher.erwartet == 0) return null;
  final anfang = 'Im Jahresabschluss ${g.jahr} steht';
  final summe = nachher.summe;
  if (nachher.vollstaendig && summe != null) {
    return '$anfang danach die Summe der übrigen Bescheide: ${euroMitVorzeichen(summe)}.';
  }
  if (nachher.vollstaendig || archiv.abgeschlossenAm == null) {
    return '$anfang danach kein Ergebnis der Steuer mehr.';
  }
  final schaetzung = archiv.steuerSchaetzung;
  return schaetzung == null
      ? '$anfang das Ergebnis der Steuer danach wieder als offen.'
      : '$anfang danach wieder das vorläufige Ergebnis von ${euroMitVorzeichen(schaetzung)}.';
}

/// Fragt „Bescheid entfernen?“, schreibt und meldet es. `false`, wenn nichts
/// geschehen ist.
Future<bool> _entferneBescheid(
  BuildContext context,
  ProviderContainer container,
  Erklaerungsschluessel schluessel,
) async {
  final melder = ScaffoldMessenger.of(context);
  final g = await _grundlage(container, schluessel);
  final zeile = g.zeile;
  final vom = zeile?.bescheidVom;
  if (zeile == null || vom == null) throw KeinBescheid(g.jahr, g.person);
  if (!context.mounted) return false;

  final stand = 'Der Bescheid vom ${datumText(vom)} '
      '(${ergebnistext(zeile.bescheidErgebnis ?? 0)}) wird entfernt';
  final danach = _nachDemBescheid(g);
  final posten = g.posten;
  final kaestchen = posten == null || posten.bezahltAm != null
      ? null
      : Rueckfragekaestchen(
          'Den einmaligen Posten im Jahresplan auch löschen',
          vorgabe: vomBescheidAngelegt(posten.quelle),
        );
  final archivfolge = _archivfolge(g);
  final bestaetigt = await rueckfrage(
    context,
    titel: 'Bescheid entfernen?',
    text: g.jahr < ersterSteuerjahrMitTerminen
        ? '$stand.'
        : '$stand, ebenso die Termine dazu.${danach == null ? '' : ' $danach'}',
    bestaetigen: 'Entfernen',
    kritisch: true,
    kaestchen: kaestchen,
    hinweise: [
      if (posten?.bezahltAm != null)
        const Rueckfragehinweis(
          StatusTyp.info,
          'Der einmalige Posten im Jahresplan ist schon abgehakt und bleibt stehen.',
        ),
      if (archivfolge != null) Rueckfragehinweis(StatusTyp.info, archivfolge),
    ],
  );
  if (!bestaetigt || !context.mounted) return false;
  final ergebnis = await _mitArchivfrage(
    context,
    _Archivanlass.bescheidEntfernen,
    (archiv) async => container.read(steuererklaerungenRepositoryProvider).bescheidEntfernen(
          await _frischerRahmen(container, g.jahr),
          person: g.person,
          postenLoeschen: kaestchen?.wert ?? false,
          archiv: archiv,
        ),
  );
  if (ergebnis == null) return false;
  _melden(
    melder,
    _mitLoesung('Der Bescheid ${g.jahr}${g.nachstrich} ist entfernt.', ergebnis.wert, g.jahr),
  );
  return true;
}

/// Der Hinweis auf das vorläufige Steuerergebnis im Jahresabschluss, das mit
/// „keine Erklärung“ für [g] entfällt; `null`, wenn es stehen bleibt. Ein
/// endgültiger Betrag gehört in die zweite Rückfrage.
String? _entfallendesErgebnis(Erklaerungsgrundlage g) {
  final archiv = g.archivjahr;
  final ergebnis = archiv?.steuerErgebnis;
  if (archiv?.steuerVorlaeufig != true || ergebnis == null) return null;
  final erwartung = g.rahmen.erwartung;
  final haken = g.alterHaken;
  final nachher = bescheidstandAus(
    [
      (
        daten: Erklaerungsdaten(person: g.person, keineErklaerungAm: g.rahmen.am),
        ergebnis: null,
      ),
      if (haken != null)
        for (final person in g.rahmen.personenDerForm)
          if (person != g.person && _bekommtHaken(g, person))
            (daten: Erklaerungsdaten(person: person, abgegebenAm: haken.am), ergebnis: null),
      // Solange der Haken gilt, hat keine Zeile einen Stand.
      if (haken == null)
        for (final zeile in g.zeilen)
          if (erklaerungsdatenAus(zeile) case final daten? when daten.person != g.person)
            (daten: daten, ergebnis: zeile.bescheidErgebnis),
    ],
    erwartung: erwartung,
  );
  if (!nachher.vollstaendig ||
      nachher == bescheidstand(g.zeilen, erwartung: erwartung) ||
      nachher.gleichtSumme(ergebnis)) {
    return null;
  }
  return 'Das vorläufige Steuerergebnis im Jahresabschluss ${g.jahr} '
      '(${ergebnistext(ergebnis)}) entfällt.';
}

/// Die Rückfrage „Keine Erklärung für JJJJ?“ mit dem Band zur Abgabepflicht und,
/// wenn es eines gibt, dem Hinweis auf das entfallende Ergebnis.
Future<bool> _keineErklaerungBestaetigt(BuildContext context, Erklaerungsgrundlage g) {
  final pflicht = g.lage?.pflicht;
  // Was die App selbst erkennt, sagt mehr als „von dir festgelegt“.
  final erkannt = pflicht?.gruende.where((p) => p != Pflichtgrund.vonHand).firstOrNull;
  const nachfragen = 'Im Zweifel frag beim Finanzamt nach.';
  final (typ, band) = switch (pflicht?.lage) {
    Pflichtlage.pflicht => (
        StatusTyp.warnung,
        'Die App sieht einen Grund für eine Abgabepflicht: '
            '${erkannt?.text ?? pflicht!.grundtext}. $nachfragen',
      ),
    Pflichtlage.moeglich => (
        StatusTyp.warnung,
        'Eine Abgabepflicht ist möglich: ${pflicht!.grundtext}. $nachfragen',
      ),
    Pflichtlage.keinGrund || null => (StatusTyp.info, hinweisKeinGrundRueckfrage),
  };
  final entfaellt = _entfallendesErgebnis(g);
  return rueckfrage(
    context,
    titel: 'Keine Erklärung für ${g.jahr}${g.nachstrich}?',
    text: 'Die App erinnert dich dann nicht mehr an die Abgabe'
        '${g.haushaltFestgehalten ? '' : ' und hält die Haushaltsangaben für ${g.jahr} fest'}. '
        'Du kannst das jederzeit zurücknehmen.',
    bestaetigen: 'Keine Erklärung',
    gefuellt: true,
    hinweis: band,
    hinweisTyp: typ,
    hinweise: [
      if (entfaellt != null) Rueckfragehinweis(StatusTyp.info, entfaellt),
    ],
  );
}

// ---- Bausteine der Dialoge ----

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Einrückung unter einem Kästchen oder einer Auswahl: so weit, wie deren Text
/// vom linken Rand entfernt beginnt.
const _einzug = 36.0;

/// Abstand des gezeichneten Kästchens und des Kreises einer Auswahl vom Rand ihrer
/// Tippfläche. Um ihn rückt die Zeile nach links, damit sie an der Kante der Felder
/// stehen; der Text behält mit ebenso viel Abstand seinen Platz.
const _kaestchenrand = 11.0;

/// Text im Formular mit dem Abstand der Felder darunter.
class _Absatz extends StatelessWidget {
  const _Absatz(this.text, {this.klein = false, this.betont = false, this.abstand = 8});

  final String text;

  /// 12 statt 14 px und in der Nebenfarbe.
  final bool klein;
  final bool betont;
  final double abstand;

  @override
  Widget build(BuildContext context) {
    final stil = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(bottom: abstand),
      child: Text(
        text,
        style: klein
            ? stil.bodySmall?.copyWith(color: AppFarben.textSekundaer)
            : (betont ? stil.labelLarge : stil.bodyMedium)
                ?.copyWith(color: AppFarben.textPrimaer),
      ),
    );
  }
}

class _Band extends StatelessWidget {
  const _Band(this.typ, this.text, {this.abstand = Mass.abstand20});

  final StatusTyp typ;
  final String text;

  /// Bis zu dem, was darunter steht.
  final double abstand;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: abstand),
        child: Hinweisband(typ: typ, text: text),
      );
}

/// Kästchen mit Text und kleinen Zeilen darunter; ohne [onChanged] ausgegraut.
class _Kaestchen extends StatelessWidget {
  const _Kaestchen({
    super.key,
    required this.wert,
    required this.text,
    required this.onChanged,
    this.hinweise = const [],
  });

  final bool wert;
  final String text;
  final ValueChanged<bool>? onChanged;
  final List<String> hinweise;

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    final stil = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Transform.translate(
          offset: const Offset(-_kaestchenrand, 0),
          child: CheckboxListTile(
            value: wert,
            onChanged: onChanged == null ? null : (w) => onChanged(w ?? false),
            title: Text(
              text,
              style: stil.bodyMedium?.copyWith(
                color:
                    onChanged == null ? Theme.of(context).disabledColor : AppFarben.textPrimaer,
              ),
            ),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            horizontalTitleGap: _kaestchenrand,
            minLeadingWidth: 0,
            minTileHeight: 32,
            minVerticalPadding: 0,
            visualDensity: VisualDensity.compact,
            dense: true,
          ),
        ),
        for (final hinweis in hinweise)
          Padding(
            padding: const EdgeInsets.only(left: _einzug),
            child: _Absatz(hinweis, klein: true, abstand: 6),
          ),
      ],
    );
  }
}

/// Ohne [beratung] bleibt die Auswahl leer, bis jemand wählt.
Widget _erstelltFeld(bool? beratung, ValueChanged<bool> onChanged, {String? hilfe}) =>
    DropdownButtonFormField<bool>(
      isExpanded: true,
      icon: _pfeil,
      initialValue: beratung,
      decoration: InputDecoration(labelText: 'Erstellt', helperText: hilfe, helperMaxLines: 3),
      items: const [
        DropdownMenuItem(value: false, child: Text('Selbst')),
        DropdownMenuItem(value: true, child: Text('Mit Beratung')),
      ],
      onChanged: (w) {
        if (w != null) onChanged(w);
      },
    );

/// Was die drei Dialoge gemeinsam haben: die Grundlage, die sich mit der Datenbank
/// ändert, die Fehlerzeile und den Fokus auf dem ersten Feld.
abstract class _Erklaerungszustand<W extends ConsumerStatefulWidget> extends ConsumerState<W> {
  final formular = GlobalKey<FormState>();
  final _fehlerstelle = GlobalKey();
  String? _fehler;

  Erklaerungsgrundlage get ausgang;

  /// Der zuletzt geladene Stand. Während neu geladen wird, bleibt er sichtbar,
  /// gespeichert wird damit nicht.
  late Erklaerungsgrundlage g = ausgang;

  /// Alles ist geladen; sonst sind die Knöpfe gesperrt.
  bool _bereit = false;

  /// Der Grund, wenn sich die Daten nicht lesen lassen.
  Object? _lesefehler;

  int get jahr => ausgang.jahr;

  @override
  void initState() {
    super.initState();
    // Die Schreibmarke steht nach dem ersten Bild im ersten Feld.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) FocusScope.of(context).nextFocus();
    });
  }

  /// Beobachtet die Grundlage; ruft jeder Dialog zu Beginn von build.
  void beobachten() {
    final stand = ref.watch(_grundlageProvider(ausgang.schluessel));
    _bereit = !stand.isLoading && !stand.hasError;
    _lesefehler = stand.isLoading ? null : stand.error;
    if (_bereit) g = stand.requireValue;
  }

  Dialogaktion? wennBereit(Dialogaktion aktion) => _bereit ? aktion : null;

  /// Der Rahmen in dem Augenblick, in dem geschrieben wird.
  Jahresrahmen rahmenJetzt() =>
      jahresrahmen(ref, jahr) ?? (throw StateError(_laedtNoch));

  /// Führt [vorgang] aus und schließt den Dialog mit seiner Antwort; `null` lässt
  /// ihn offen. Ein Fehler steht danach in der Fehlerzeile, mit [anfang].
  Future<void> ausfuehren(String anfang, Future<bool?> Function() vorgang) async {
    setState(() => _fehler = null);
    try {
      final antwort = await vorgang();
      if (antwort == null || !mounted) return;
      // Escape kann den Dialog inzwischen geschlossen haben. Während er ausblendet,
      // ist er noch da, und pop träfe die Seite darunter.
      final route = ModalRoute.of(context);
      if (route == null || !route.isActive) return;
      // Eine Auswahl oder ein Kalender, während des Schreibens geöffnet, liegt
      // noch darüber.
      Navigator.of(context)
        ..popUntil((r) => identical(r, route))
        ..pop(antwort);
    } catch (fehler) {
      if (!mounted) return;
      setState(() => _fehler = _fehlertext(fehler, anfang));
      postenfehlerInsBild(_fehlerstelle);
    }
  }

  List<Widget> fehlerzeile() {
    final lesefehler = _lesefehler;
    final text = lesefehler == null ? _fehler : '${_NichtLesbar(jahr, lesefehler)}';
    return [
      if (text != null)
        Padding(
          key: _fehlerstelle,
          padding: const EdgeInsets.only(bottom: Mass.abstand20),
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.statusKritisch),
          ),
        ),
    ];
  }
}

// ---- Abgabe ----

/// Dialog zum Eintragen und Bearbeiten einer Abgabe (Figma: „Dialog · Abgabe
/// eintragen“).
///
/// Schließt mit `true` nach dem Speichern, mit `false`, wenn die Abgabe
/// zurückgenommen ist, sonst mit `null`. Scheitert das Schreiben, bleibt er offen
/// und nennt den Fehler.
class AbgabeDialog extends ConsumerStatefulWidget {
  const AbgabeDialog({super.key, required this.ausgang});

  /// Der Stand beim Öffnen.
  final Erklaerungsgrundlage ausgang;

  @override
  ConsumerState<AbgabeDialog> createState() => _AbgabeDialogState();
}

class _AbgabeDialogState extends _Erklaerungszustand<AbgabeDialog> {
  @override
  Erklaerungsgrundlage get ausgang => widget.ausgang;

  /// Vorbelegt beim Öffnen. Wechselt der Stichtag, während der Dialog offen ist,
  /// bleibt der Tag stehen – geprüft wird beim Speichern gegen den neuen.
  late final _am = DatumController(
    art: Datumsart.vergangen,
    text: datumText(ausgang.abgegebenAm ?? ref.read(stichtagProvider)),
  );
  late final _notiz = TextEditingController(text: _bearbeiten ? ausgang.notiz : '');

  bool get _bearbeiten => ausgang.abgegebenAm != null;

  /// Der sichtbare Wert wird immer gespeichert. Beim früheren Haken für beide ist er
  /// `null`, solange für beide Verschiedenes gilt; dann behält jede Erklärung ihren.
  late bool? _beratung = _beratungVorher;

  bool? get _beratungVorher {
    if (!ausgang.fuerBeide) return ausgang.beratungen[ausgang.person]!;
    final werte = {for (final p in _hakenpersonen(ausgang)) ausgang.beratungen[p]!};
    return werte.length == 1 ? werte.single : null;
  }

  @override
  void initState() {
    super.initState();
    _am.selection = TextSelection(baseOffset: 0, extentOffset: _am.text.length);
    // Der Hinweis unter dem Feld folgt jeder Eingabe.
    _am.addListener(_neuZeichnen);
  }

  @override
  void dispose() {
    _am.removeListener(_neuZeichnen);
    _am.dispose();
    _notiz.dispose();
    super.dispose();
  }

  void _neuZeichnen() => setState(() {});

  /// Der erste Tag, an dem sich die Erklärung abgeben lässt.
  DateTime get _fruehestens => datum(jahr + 1, 1, 1);

  /// Ein Tag im Steuerjahr geht nur, wenn er schon so eingetragen war.
  String? _vorJahresende(DateTime tag) => tag.isBefore(_fruehestens) && tag != ausgang.abgegebenAm
      ? 'Das Steuerjahr $jahr ist noch nicht zu Ende – möglich ab dem ${datumText(_fruehestens)}'
      : null;

  String _hilfe(Erklaerungsgrundlage g) {
    final tag = _am.datum(ref);
    final bescheidVom = g.zeile?.bescheidVom;
    if (tag != null) {
      if (_vorJahresende(tag) case final hinweis?) return hinweis;
      if (bescheidVom != null && tag.isAfter(bescheidVom)) {
        return 'Der Bescheid ist schon vom ${datumText(bescheidVom)}.';
      }
    }
    return 'Tag, an dem du sie abgeschickt hast';
  }

  /// Die Schätzung dieses Augenblicks; `null`, wenn sich das Jahr nicht rechnen
  /// lässt oder die Erklärung nicht mitzählt.
  Schaetzungskern? _kern(DateTime am) {
    final stand = ref.read(erklaerungsjahrProvider(jahr));
    // Ohne Schätzung zu speichern hieße, dass es keine gibt.
    if (stand.isLoading) throw StateError(_laedtNoch);
    final lage = stand.hasError
        ? null
        : stand.value?.lagen.where((l) => l.schluessel == ausgang.schluessel).firstOrNull;
    if (lage == null || !lage.zaehlt) return null;
    final s = lage.schaetzung;
    return Schaetzungskern(
      am: am,
      ergebnis: s.erstattung,
      zve: s.zuVersteuerndesEinkommen,
      einkommensteuer: s.festzusetzendeSteuer,
      soli: s.solidaritaetszuschlag,
      kirchensteuer: s.kirchensteuer,
      abgeltungsteuer: s.abgeltungsteuer,
      bereitsGezahlt: s.bereitsGezahlt,
      vorlaeufig: s.vorlaeufig,
    );
  }

  Future<void> _eintragen(Archivwahl? archiv) {
    final rahmen = rahmenJetzt();
    return ref.read(steuererklaerungenRepositoryProvider).abgabeEintragen(
          rahmen,
          person: ausgang.person,
          am: _am.datum(ref)!,
          beratung: _beratung!,
          notiz: _notiz.text.trim(),
          schaetzung: _kern(rahmen.am),
          archiv: archiv,
        );
  }

  Future<void> _aendern() async {
    final repo = ref.read(steuererklaerungenRepositoryProvider);
    final rahmen = rahmenJetzt();
    final am = _am.datum(ref)!;
    final notiz = _notiz.text.trim();
    if (!ausgang.fuerBeide) {
      return repo.abgabeAendern(
        rahmen,
        person: ausgang.person,
        am: am,
        beratung: _beratung!,
        notiz: notiz,
      );
    }
    // Der Haken selbst kennt keine Beratung; sie gehört zu den Erklärungen, die
    // seine Abgabe bekommen.
    await repo.alterHakenAendern(
      rahmen,
      am: am,
      notiz: notiz,
      beratung: {
        for (final person in _hakenpersonen(g)) person: _beratung ?? g.beratungen[person]!,
      },
    );
  }

  Future<void> _speichern() async {
    if (!formularGueltig(formular)) return;
    final melder = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    await ausfuehren('Die Abgabe ließ sich nicht speichern.', () async {
      if (_bearbeiten) {
        await _aendern();
        return true;
      }
      final ergebnis = await _mitArchivfrage(context, _Archivanlass.eintragen, _eintragen);
      if (ergebnis == null) return null;
      _melden(
        melder,
        'Die Abgabe der ${ausgang.titel} ist eingetragen.',
        // Ein ersetzter Betrag im Jahresabschluss käme damit nicht zurück.
        aktion: ergebnis.wahl == Archivwahl.ersetzen
            ? null
            : _rueckgaengig(melder, () async {
                final jetzt = await _grundlage(container, ausgang.schluessel);
                final meldung = await _schreibeRuecknahme(
                  container,
                  ausgang,
                  jetzt: jetzt,
                  // Auch die Beratung steht danach wie beim Öffnen: Als eigene
                  // Angabe verschöbe sie sonst die Frist.
                  beratung: Value(ausgang.zeile?.beratung),
                );
                return [meldung, ?_belegeBleiben(jetzt.abrechnungenMitBelegen)].join(' ');
              }),
      );
      return true;
    });
  }

  Future<void> _zuruecknehmen() => ausfuehren(
        'Das ließ sich nicht speichern.',
        () async => await _nimmAbgabeZurueck(
          context,
          ProviderScope.containerOf(context, listen: false),
          ausgang.schluessel,
        )
            ? false
            : null,
      );

  /// Die Sätze, was mit dem Speichern festgehalten wird oder schon ist.
  List<String> _saetze(Erklaerungsgrundlage g, DateTime stichtag) {
    final zeile = g.zeile;
    if (_bearbeiten) {
      return [
        if ((zeile?.schaetzungAm, zeile?.schaetzungErgebnis) case (final am?, final ergebnis?))
          'Festgehalten am ${datumText(am)}: ${ergebnistext(ergebnis)}. Der Wert bleibt, auch '
              'wenn du hier etwas änderst.'
        else
          g.alterHaken == null ? hinweisAbgabeOhneSchaetzung : hinweisAbgehaktOhneSchaetzung,
        if (ausgang.fuerBeide)
          'Gilt für ${aufzaehlung([for (final p in _hakenpersonen(g)) ?g.nameVon(p)])}.',
        if (g.hatBescheid) _zuerstBescheid,
      ];
    }
    final lage = g.lage;
    if (lage == null) return const [];
    final heute = 'die Schätzung von heute (${ergebnistext(lage.schaetzung.erstattung)})';
    final satz = switch ((lage.zaehlt, g.haushaltFestgehalten)) {
      (true, false) => 'Festgehalten werden $heute und die Haushaltsangaben für $jahr. Spätere '
          'Änderungen an Haushalt oder Personen ändern dieses Jahr dann nicht mehr.',
      (true, true) => 'Festgehalten wird $heute, damit du sie später mit dem Bescheid vergleichen '
          'kannst.',
      (false, false) => 'Festgehalten werden die Haushaltsangaben für $jahr. Eine Schätzung gibt '
          'es für diese Erklärung nicht.',
      (false, true) => 'Eine Schätzung gibt es für diese Erklärung nicht.',
    };
    final auch35a = g.wirdFestgehalten;
    final summe = euro(_summe35a(auch35a));
    return [
      switch (auch35a) {
        [] => satz,
        [final eine] =>
          '$satz Auch die §\u00A035a-Beträge deiner ${abrechnungswortSteuer(eine.art)} ($summe) '
              'bleiben dann als Belege für $jahr stehen.',
        _ => '$satz §\u00A035a-Beträge aus ${auch35a.length} Abrechnungen ($summe) bleiben als '
            'Belege für $jahr stehen.',
      },
      // Bis zum Jahresende zählen offene Raten als geplant mit; erst danach fehlen
      // sie.
      if (lage.zaehlt && stichtag.year > jahr) ?_ratensatz(lage.offeneRaten),
    ];
  }

  /// Was der festgehaltenen Schätzung ohne die offenen Raten fehlt.
  String? _ratensatz(List<Vorauszahlung> offen) => switch (offen.length) {
        0 => null,
        1 => '1 Rate für $jahr${_summenklammer(offen)} ist nicht als bezahlt eingetragen und '
            'fehlt in der festgehaltenen Schätzung.',
        final n => '$n Raten für $jahr${_summenklammer(offen)} sind nicht als bezahlt '
            'eingetragen und fehlen in der festgehaltenen Schätzung.',
      };

  double _summe35a(List<Paragraf35aStand> staende) => [
        for (final n in staende)
          for (final b in n.betraege) b.betrag,
      ].fold(0, (summe, betrag) => summe + betrag);

  /// Ein Satz je Abrechnung, deren Beträge in keinem Steuerjahr zählen, ab vier
  /// einer für alle.
  List<String> _ohneStichtagsaetze(Erklaerungsgrundlage g) {
    final alle = g.ohneStichtag;
    String satz(String womit, String feld, List<Paragraf35aStand> staende) =>
        '$womit fehlt $feld. Ihre §\u00A035a-Beträge (${euro(_summe35a(staende))}) zählen in '
        'keinem Steuerjahr. Gehören sie zu $jahr, halte sie vorher in „Zähler & Nebenkosten“ fest.';
    if (alle.length > 3) {
      return [
        satz('Zu ${alle.length} Abrechnungen', '„Abrechnung erhalten am“ oder „Beschluss am“',
            alle),
      ];
    }
    return [
      for (final s in alle)
        satz(
          g.eineAbrechnung
              ? 'Zu deiner ${abrechnungswortSteuer(s.art)}'
              : 'Zu „${[s.name, ?s.wohnung].join(' · ')}“',
          s.art == Abrechnungsart.hausgeld ? '„Beschluss am“' : '„Abrechnung erhalten am“',
          [s],
        ),
    ];
  }

  List<Widget> _baender(Erklaerungsgrundlage g) {
    if (_bearbeiten) return const [];
    final lage = g.lage;
    final ohneStichtag = _ohneStichtagsaetze(g);
    final personen = lage?.schaetzung.personen ?? const [];
    final vorlaeufig = [
      for (final (i, p) in personen.indexed)
        if (p.angaben.lohnVorlaeufig && p.angaben.bruttolohn > 0)
          g.name ?? (i == 0 ? g.namen.$1 : g.namen.$2),
    ];
    return [
      if (vorlaeufig.isNotEmpty)
        _Band(
          StatusTyp.neutral,
          'Der Arbeitslohn von ${aufzaehlung(vorlaeufig)} ist noch vorläufig. Trag am besten '
          'zuerst die Werte der Lohnsteuerbescheinigung ein.',
        ),
      for (final (i, satz) in ohneStichtag.indexed)
        _Band(
          StatusTyp.warnung,
          satz,
          abstand: i < ohneStichtag.length - 1 ? Mass.abstand8 : Mass.abstand20,
        ),
      if (lage == null)
        _Band(
          StatusTyp.warnung,
          'Die Schätzung für $jahr lässt sich gerade nicht berechnen. Die Abgabe wird trotzdem '
          'gespeichert, ein Vergleich mit dem Bescheid ist dann nicht möglich.',
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    beobachten();
    final stichtag = ref.watch(stichtagProvider);
    final lage = g.lage;
    return Dialograhmen(
      titel: _bearbeiten
          ? 'Abgabe $jahr bearbeiten${ausgang.nachstrich}'
          : 'Steuererklärung $jahr abgegeben${ausgang.nachstrich}',
      formular: formular,
      speichernText: _bearbeiten ? 'Speichern' : 'Abgabe eintragen',
      onSpeichern: wennBereit(_speichern),
      nebenaktionText: _bearbeiten && !g.hatBescheid ? 'Zurücknehmen' : null,
      onNebenaktion: wennBereit(_zuruecknehmen),
      kinder: [
        if (!_bearbeiten && lage != null) Dialoghinweis(fristzeile(lage, stichtag)),
        Formularzeile(felder: [
          DatumFeld(
            controller: _am,
            bezeichnung: 'Abgegeben am',
            kalenderStart: stichtag,
            pflicht: true,
            pruefen: (tag) =>
                _vorJahresende(tag) ?? tagInDerZukunft(tag, ref.read(stichtagProvider)),
            hilfe: _hilfe(g),
            hilfeZeilen: 3,
          ),
          _erstelltFeld(
            _beratung,
            (w) => setState(() => _beratung = w),
            hilfe: _beratung == null
                ? 'Bei beiden verschieden – bleibt so, bis du wählst.'
                : null,
          ),
        ]),
        const _Absatz(
          'Mit Beratung heißt: Steuerberatung oder Lohnsteuerhilfeverein. Die Wahl gilt als '
          'Vorgabe fürs nächste Jahr.',
          klein: true,
          abstand: Mass.abstand20,
        ),
        Formularzeile(felder: [
          TextFormField(
            controller: _notiz,
            decoration: const InputDecoration(
              labelText: 'Notiz',
              helperText: 'zum Beispiel das Aktenzeichen der Übermittlung',
              helperMaxLines: 2,
            ),
          ),
        ]),
        for (final satz in _saetze(g, stichtag)) _Absatz(satz, abstand: Mass.abstand20),
        ..._baender(g),
        ...fehlerzeile(),
      ],
    );
  }
}

// ---- Bescheid ----

/// Ein Betrag als Feldinhalt: Eine gespeicherte 0 bleibt eine Eingabe, nur ohne
/// Wert ist das Feld leer.
TextEditingController _betragsfeld(double? wert) =>
    TextEditingController(text: wert == null ? '' : zahlText(wert == 0 ? 0 : wert));

/// Was aus den Eingaben im Bescheid-Dialog folgt. Unlesbares fehlt.
class _Bescheideingabe {
  const _Bescheideingabe({
    required this.vom,
    required this.zugang,
    required this.ergebnis,
    required this.ende,
    required this.zahltag,
    required this.gutschrift,
  });

  final DateTime? vom;

  /// Nur ein Tag, der nicht vor dem Bescheid liegt.
  final DateTime? zugang;

  /// Erstattung +, Nachzahlung −.
  final double? ergebnis;

  /// Das geschätzte Ende der Einspruchsfrist.
  final DateTime? ende;

  /// Nur bei einer Nachzahlung über 0 €.
  final DateTime? zahltag;
  final DateTime? gutschrift;

  bool get mitBetrag => ergebnis != null && ergebnis != 0;
}

/// Dialog zum Eintragen und Bearbeiten eines Steuerbescheids (Figma: „Dialog ·
/// Bescheid eintragen“).
///
/// Schließt mit `true` nach dem Speichern, mit `false`, wenn der Bescheid entfernt
/// ist, sonst mit `null`. Scheitert das Schreiben, bleibt er offen und nennt den
/// Fehler.
class BescheidDialog extends ConsumerStatefulWidget {
  const BescheidDialog({super.key, required this.ausgang});

  /// Der Stand beim Öffnen.
  final Erklaerungsgrundlage ausgang;

  @override
  ConsumerState<BescheidDialog> createState() => _BescheidDialogState();
}

class _BescheidDialogState extends _Erklaerungszustand<BescheidDialog> {
  @override
  Erklaerungsgrundlage get ausgang => widget.ausgang;

  bool get _bearbeiten => ausgang.hatBescheid;
  SteuererklaerungZeile? get _zeile => _bearbeiten ? ausgang.zeile : null;

  static String _tagtext(DateTime? tag) => tag == null ? '' : datumText(tag);

  late final _vom =
      DatumController(art: Datumsart.vergangen, text: _tagtext(_zeile?.bescheidVom));
  late final _zugang =
      DatumController(art: Datumsart.vergangen, text: _tagtext(_zeile?.zugangAm));

  /// Ohne Bescheid zählt das Vorzeichen der bei der Abgabe festgehaltenen
  /// Schätzung. Den Betrag belegt sie nicht vor – sonst bestätigte ihn jemand
  /// ungelesen.
  late bool _nachzahlung =
      ((_zeile?.bescheidErgebnis ?? ausgang.zeile?.schaetzungErgebnis) ?? 0) < 0;
  late final _betrag = _betragsfeld(_zeile?.bescheidErgebnis?.abs());
  late final _zahlbarBis =
      DatumController(art: Datumsart.frei, text: _tagtext(_zeile?.zahlbarBis));
  late final _zve = _betragsfeld(_zeile?.bescheidZve);
  late final _einkommensteuer = _betragsfeld(_zeile?.bescheidEinkommensteuer);
  late final _soli = _betragsfeld(_zeile?.bescheidSoli);
  late final _kirchensteuer = _betragsfeld(_zeile?.bescheidKirchensteuer);

  /// Vorbelegt nur, wenn der Posten schon eine Erstattung war.
  late final _gutschrift = DatumController(
    art: Datumsart.frei,
    text: (ausgang.posten?.betrag ?? 0) > 0 ? _tagtext(ausgang.posten?.faelligAm) : '',
  );

  /// Der Text, den die Rechnung zuletzt in „Zahlbar bis“ geschrieben hat; steht
  /// dort etwas anderes, hat ihn der Nutzer eingetragen, und er bleibt.
  String _berechneterZahltag = '';

  bool _uebernehmen = false;
  bool _vorhandenenVerwenden = true;
  bool _vorhandenenAnpassen = true;
  bool _postenMitAendern = true;
  bool _postenLoeschen = true;

  late final _beobachtet = [_vom, _zugang, _betrag, _zahlbarBis, _gutschrift];

  @override
  void initState() {
    super.initState();
    _folgeZahltag();
    for (final c in _beobachtet) {
      c.addListener(_eingabeGeaendert);
    }
  }

  @override
  void dispose() {
    for (final c in _beobachtet) {
      c.removeListener(_eingabeGeaendert);
    }
    for (final c in [..._beobachtet, _zve, _einkommensteuer, _soli, _kirchensteuer]) {
      c.dispose();
    }
    super.dispose();
  }

  void _eingabeGeaendert() {
    _folgeZahltag();
    setState(() {});
  }

  /// Der Zahltag folgt dem Ende der Einspruchsfrist, bis ihn der Nutzer ändert.
  void _folgeZahltag() {
    if (_zahlbarBis.text != _berechneterZahltag) return;
    final neu = _tagtext(_lies().ende);
    if (neu == _berechneterZahltag) return;
    _berechneterZahltag = neu;
    _zahlbarBis.text = neu;
  }

  _Bescheideingabe _lies() {
    final vom = _vom.datum(ref);
    final zugang = _zugang.datum(ref);
    final gueltigerZugang =
        vom == null || zugang == null || zugang.isBefore(vom) ? null : zugang;
    final ergebnis = ergebnisAusFeld(_betrag.text, erstattung: !_nachzahlung);
    final ende = vom == null ? null : einspruchsende(bekanntgabe(vom, zugangAm: gueltigerZugang));
    return _Bescheideingabe(
      vom: vom,
      zugang: gueltigerZugang,
      ergebnis: ergebnis,
      ende: ende,
      zahltag: ergebnis == null || ende == null
          ? null
          : zahlungsfrist(
              ergebnis: ergebnis,
              einspruchsende: ende,
              zahlbarBis: _zahlbarBis.datum(ref),
            ),
      gutschrift: _gutschrift.datum(ref),
    );
  }

  void _waehleErgebnis(bool nachzahlung) => setState(() {
        // Wer hin und zurück wechselt, bekommt wieder den berechneten Tag.
        if (nachzahlung != _nachzahlung) {
          _berechneterZahltag = _tagtext(_lies().ende);
          _zahlbarBis.text = _berechneterZahltag;
        }
        _nachzahlung = nachzahlung;
      });

  // ---- Einmaliger Posten ----

  /// Ein Posten, der vermutlich schon dieses Ergebnis meint: zuerst der mit
  /// demselben Betrag, sonst der mit der frühesten Fälligkeit.
  ///
  /// Bei einer Erstattung bleibt der Tag eines verwendeten Postens, wie er ist.
  /// Einer aus einem Jahr vor dem Planjahr käme damit nicht in den Plan und wird
  /// deshalb nicht genannt.
  AbrechnungZeile? _aehnlicher(Erklaerungsgrundlage g, _Bescheideingabe e) {
    final (vom, ergebnis) = (e.vom, e.ergebnis);
    if (vom == null || ergebnis == null) return null;
    final passende = [
      for (final p in g.alleposten)
        if (!g.vergeben.contains(p.id) &&
            (ergebnis < 0 || _vorPlanjahr(_tagVon(p)?.year) == null) &&
            aehnlicherSteuerposten(
              steuerjahr: jahr,
              bescheidVom: vom,
              ergebnis: ergebnis,
              postenname: p.name,
              betrag: p.betrag,
              faelligAm: p.faelligAm,
            ))
          p,
    ];
    final spaet = datum(9999, 12, 31);
    int rang(AbrechnungZeile p) => centVon(p.betrag) == centVon(ergebnis) ? 0 : 1;
    passende.sort((a, b) => rang(a) != rang(b)
        ? rang(a) - rang(b)
        : (a.faelligAm ?? spaet).compareTo(b.faelligAm ?? spaet));
    return passende.firstOrNull;
  }

  /// Ob Betrag oder – bei einer Nachzahlung – Fälligkeit vom Bescheid abweichen.
  /// Ein beschädigter Betrag weicht immer ab.
  bool _weichtAb(AbrechnungZeile p, _Bescheideingabe e) =>
      !istGueltigerBetrag(p.betrag) ||
      centVon(p.betrag) != centVon(e.ergebnis ?? 0) ||
      e.zahltag != null && p.faelligAm != e.zahltag;

  /// Der gefundene Posten, wenn er statt eines neuen verwendet werden soll.
  AbrechnungZeile? _verwendeter(Erklaerungsgrundlage g, _Bescheideingabe e) =>
      _vorhandenenVerwenden ? _aehnlicher(g, e) : null;

  static DateTime? _tagVon(AbrechnungZeile p) =>
      wirksamerTag(faelligAm: p.faelligAm, bezahltAm: p.bezahltAm);

  /// Das Jahr, in dessen Plan der Posten steht; `null`, solange es offen ist oder
  /// wenn der Jahresplan es nicht mehr führt. Ein vorhandener Posten bleibt an
  /// seinem Tag, außer er bekommt den Zahltag des Bescheids.
  int? _postenjahr(Erklaerungsgrundlage g, _Bescheideingabe e) {
    final p = _uebernehmen ? _verwendeter(g, e) : null;
    final bleibt =
        p != null && (e.zahltag == null || !_anpassbar(p, e) || !_vorhandenenAnpassen);
    final jahr = bleibt
        ? _tagVon(p)?.year
        : planjahrAusBescheid(
            nachzahlung: _nachzahlung,
            zahlbarBis: e.zahltag,
            gutschriftAm: _uebernehmen ? e.gutschrift : null,
          );
    return _vorPlanjahr(jahr) == null ? jahr : null;
  }

  String? _vorPlanjahr(int? postenjahr) {
    final planjahr = g.planjahr;
    return postenjahr != null && planjahr != null && postenjahr < planjahr
        ? '$postenjahr liegt vor dem Planjahr $planjahr und wird im Jahresplan nicht mehr geführt.'
        : null;
  }

  /// Ob sich das Ergebnis in den Plan übernehmen lässt. Bei einer Erstattung hängt
  /// das Jahr an „Gutschrift am“ unter dem Kästchen: Ausgegraut ließe sich ein
  /// falscher Tag dort nicht mehr berichtigen, deshalb meldet ihn das Feld.
  bool _uebernehmbar(Erklaerungsgrundlage g, _Bescheideingabe e) =>
      e.mitBetrag && _vorPlanjahr(e.zahltag?.year) == null;

  /// Was mit dem einmaligen Posten geschieht.
  Postenwunsch _postenwunsch(Erklaerungsgrundlage g, _Bescheideingabe e, DateTime stichtag) {
    final name = postennameAusBescheid(jahr, g.name, erstattung: !_nachzahlung);
    final bezahltAm = bezahltAmDesPostens(
      erstattung: !_nachzahlung,
      gutschriftAm: e.gutschrift,
      stichtag: stichtag,
    );
    final posten = g.posten;
    if (posten != null) {
      if (posten.bezahltAm != null) return const KeinPosten();
      if (_ueberholt(posten, e)) {
        return _postenLoeschen ? const PostenLoeschen() : const KeinPosten();
      }
      if (_weichtAb(posten, e)) {
        return _postenMitAendern && _vorPlanjahr(e.zahltag?.year) == null
            ? PostenAnpassen(
                name: name,
                faelligAm: e.zahltag ?? e.gutschrift!,
                bezahltAm: bezahltAm,
              )
            : const KeinPosten();
      }
      // Hat sich nur das Datum des Bescheids geändert, folgt die Quelle ihm.
      final (faelligAm, quelle) = (posten.faelligAm, posten.quelle);
      return faelligAm != null &&
              vomBescheidAngelegt(quelle) &&
              quelle != steuerpostenquelle(e.vom!)
          ? PostenAnpassen(faelligAm: faelligAm)
          : const KeinPosten();
    }
    if (!_uebernehmen || !_uebernehmbar(g, e)) return const KeinPosten();
    final vorhanden = _verwendeter(g, e);
    if (vorhanden != null) {
      return VorhandenerPosten(
        vorhanden.id,
        anpassen: _anpassbar(vorhanden, e) && _vorhandenenAnpassen,
        faelligAm: e.zahltag,
      );
    }
    return NeuerPosten(
      name: name,
      faelligAm: e.zahltag ?? e.gutschrift!,
      bezahltAm: bezahltAm,
    );
  }

  /// Ein gefundener Posten lässt sich anpassen, wenn er unbezahlt ist und abweicht
  /// oder im Plan nicht zählt.
  bool _anpassbar(AbrechnungZeile p, _Bescheideingabe e) =>
      p.bezahltAm == null && (_weichtAb(p, e) || !p.beruecksichtigen);

  /// Ob der Posten zum Bescheid mit diesem Ergebnis überholt ist: Es ist nichts
  /// mehr zu zahlen oder zu erwarten, oder aus der Erstattung wurde eine
  /// Nachzahlung, deren Jahr der Jahresplan nicht mehr führt. Ändern lässt er sich
  /// dann nicht, nur löschen.
  bool _ueberholt(AbrechnungZeile p, _Bescheideingabe e) =>
      e.ergebnis == 0 ||
      p.betrag > 0 && (e.ergebnis ?? 0) < 0 && _vorPlanjahr(e.zahltag?.year) != null;

  // ---- Speichern ----

  /// Der Zusatz der Meldung, wenn der Bescheid danach im Jahresplan steht.
  String _imJahresplan(Erklaerungsgrundlage g, _Bescheideingabe e, Postenwunsch wunsch) {
    final zaehlt = switch (wunsch) {
      NeuerPosten() || VorhandenerPosten(anpassen: true) => true,
      VorhandenerPosten() => _verwendeter(g, e)?.beruecksichtigen ?? false,
      _ => false,
    };
    final jahr = zaehlt ? _postenjahr(g, e) : null;
    return jahr == null ? '' : ' und steht im Jahresplan $jahr';
  }

  Future<void> _speichern() async {
    if (!formularGueltig(formular)) return;
    final melder = ScaffoldMessenger.of(context);
    // Der Knopf der Meldung wirkt, wenn dieser Dialog längst zu ist.
    final navigator = Navigator.of(context, rootNavigator: true);
    await ausfuehren('Der Bescheid ließ sich nicht speichern.', () async {
      var imJahresplan = '';
      late DateTime vom;
      late int ratenjahr;
      final ergebnis = await _mitArchivfrage(context, _Archivanlass.eintragen, (archiv) {
        final rahmen = rahmenJetzt();
        final e = _lies();
        final wunsch = _postenwunsch(g, e, rahmen.am);
        imJahresplan = _imJahresplan(g, e, wunsch);
        vom = e.vom!;
        ratenjahr = vorauszahlungsjahrNachBescheid(bescheidjahr: jahr, stichtag: rahmen.am);
        final bekannt = bekanntgabe(e.vom!);
        final bescheid = Bescheidangaben(
          vom: e.vom!,
          ergebnis: e.ergebnis!,
          zve: zahlAusText(_zve.text),
          einkommensteuer: zahlAusText(_einkommensteuer.text),
          soli: zahlAusText(_soli.text),
          kirchensteuer: zahlAusText(_kirchensteuer.text),
          // Nur ein Tag, der von der Rechnung abweicht; sonst folgt er ihr weiter.
          zahlbarBis: e.zahltag == e.ende ? null : e.zahltag,
          // Früher als berechnet ändert er nichts.
          zugangAm: e.zugang != null && e.zugang!.isAfter(bekannt) ? e.zugang : null,
        );
        final repo = ref.read(steuererklaerungenRepositoryProvider);
        final vorgang = _bearbeiten ? repo.bescheidAendern : repo.bescheidEintragen;
        return vorgang(
          rahmen,
          person: ausgang.person,
          bescheid: bescheid,
          posten: wunsch,
          archiv: archiv,
        );
      });
      if (ergebnis == null) return null;
      if (!_bearbeiten) {
        _melden(
          melder,
          'Der Bescheid $jahr${ausgang.nachstrich} ist eingetragen$imJahresplan.',
          aktion: SnackBarAction(
            label: _ratenEintragen,
            onPressed: () {
              if (!navigator.mounted) return;
              unawaited(zeigeVorauszahlungen(
                navigator.context,
                steuerjahr: ratenjahr,
                nachBescheid: vom,
              ));
            },
          ),
        );
      }
      return true;
    });
  }

  /// Öffnet den Dialog zu den Vorauszahlungen über diesem; was hier schon
  /// eingetippt ist, bleibt stehen.
  Future<void> _vorauszahlungen() => zeigeVorauszahlungen(
        context,
        steuerjahr: vorauszahlungsjahrNachBescheid(
          bescheidjahr: jahr,
          stichtag: ref.read(stichtagProvider),
        ),
        nachBescheid: _vom.datum(ref) ?? g.zeile?.bescheidVom,
      );

  Future<void> _entfernen() => ausfuehren(
        'Das ließ sich nicht speichern.',
        () async => await _entferneBescheid(
          context,
          ProviderScope.containerOf(context, listen: false),
          ausgang.schluessel,
        )
            ? false
            : null,
      );

  // ---- Prüfungen und Hinweise an den Feldern ----

  String? _vomPruefen(DateTime tag) {
    if (tag.year <= jahr) return 'Ein Bescheid für $jahr kommt erst nach dem Jahresende';
    final spaetestens = plusTage(ref.read(stichtagProvider), bescheidHoechstensTageVoraus);
    return tag.isAfter(spaetestens) ? fehlerBescheidZukunft : null;
  }

  String _vomHilfe(Erklaerungsgrundlage g, _Bescheideingabe e, DateTime stichtag) {
    final vom = e.vom;
    if (vom != null) {
      if (tagInDerZukunft(vom, stichtag) != null) return hinweisBescheidZukunft;
      final abgegeben = g.abgegebenAm;
      if (abgegeben != null && vom.isBefore(abgegeben)) {
        return 'Die Abgabe ist erst am ${datumText(abgegeben)} eingetragen.';
      }
    }
    return 'Datum oben auf dem Bescheid';
  }

  String _zugangHilfe(_Bescheideingabe e) {
    final vom = e.vom;
    if (vom == null) return 'nur ausfüllen, wenn er später ankam';
    final zugang = e.zugang;
    return zugang != null && zugang.isBefore(bekanntgabe(vom))
        ? hinweisZugangFrueher
        : zugangshinweis(vom);
  }

  /// Zahltag und Gutschrift liegen nie vor dem Bescheid.
  String? _nichtVorBescheid(DateTime tag) {
    final vom = _vom.datum(ref);
    return vom != null && tag.isBefore(vom) ? 'Liegt vor dem Datum des Bescheids' : null;
  }

  // ---- Aufbau ----

  String _dialoghinweis(Erklaerungsgrundlage g) {
    if (jahr < ersterSteuerjahrMitTerminen) {
      return 'Pflicht sind Datum und Ergebnis. Für $jahr gibt es keine Schätzung vom Tag der '
          'Abgabe und keine Termine.';
    }
    const pflicht = 'Pflicht sind Datum und Ergebnis, alles andere kannst du weglassen.';
    return g.abgegebenAm == null
        ? '$pflicht Eine Abgabe ist nicht eingetragen – das ist nicht nötig.'
        : pflicht;
  }

  String? _vergleichstext(Erklaerungsgrundlage g, _Bescheideingabe e) {
    if (jahr < ersterSteuerjahrMitTerminen) return null;
    final v = g.vergleich;
    if (v == null) return 'Zu dieser Erklärung ist keine Schätzung festgehalten.';
    final schaetzung = switch (v.herkunft) {
      Vergleichsherkunft.abgabe => 'Schätzung bei Abgabe',
      Vergleichsherkunft.jahresabschluss => 'Schätzung beim Jahresabschluss',
    };
    final anfang = '$schaetzung ${euroMitVorzeichen(v.betrag)}';
    final ergebnis = e.ergebnis;
    if (ergebnis == null) return anfang;
    final abweichung = unterschiedAufCent(ergebnis, v.betrag);
    return '$anfang · Bescheid ${euroMitVorzeichen(ergebnis)} · '
        '${abweichung == 0 ? 'keine Abweichung' : 'Abweichung ${euroMitVorzeichen(abweichung)}'}';
  }

  /// Dass offene Raten des Jahres in der Nachzahlung schon stecken können.
  String? _ratenhinweis(List<Vorauszahlung> offen) => switch (offen.length) {
        0 => null,
        1 => 'Für $jahr ist noch 1 Rate offen${_summenklammer(offen)}. Prüf im Bescheid, ob sie '
            'in der Nachzahlung schon enthalten ist.',
        final n => 'Für $jahr sind noch $n Raten offen${_summenklammer(offen)}. Prüf im Bescheid, '
            'ob sie in der Nachzahlung schon enthalten sind.',
      };

  /// Welche Angaben zum Haushalt mit dem Bescheid festgehalten werden.
  String _haushaltsband(Erklaerungsgrundlage g) {
    final angaben = g.rahmen.ohneZeile;
    final form = switch (angaben.form) {
      Steuerform.zusammen => 'eine gemeinsame Erklärung',
      Steuerform.einzeln || Steuerform.unverheiratet => 'jede Person eine eigene Erklärung',
      Steuerform.allein => 'eine Erklärung für eine Person',
    };
    final kinder = switch (angaben.kinder) {
      0 => 'keine Kinder',
      1 => '1 Kind',
      final n => '$n Kinder',
    };
    return 'Dabei hält die App die Angaben zum Haushalt für $jahr fest: $form, $kinder. Ob es eine '
        'oder zwei Erklärungen sind, lässt sich danach erst wieder ändern, wenn der Bescheid '
        'entfernt ist. Kinder, Status und Kirchensteuer kannst du für $jahr weiter im Modul '
        'Steuer ändern.';
  }

  Widget _zahlenfeld(TextEditingController controller, String bezeichnung, double? geschaetzt) =>
      Betragsfeld(
        controller: controller,
        bezeichnung: bezeichnung,
        leerErlaubt: true,
        begrenzt: true,
        hilfe: geschaetzt == null ? null : 'geschätzt ${euro(geschaetzt)}',
        hilfeZeilen: 2,
      );

  Widget _gutschriftfeld(DateTime stichtag) {
    final tag = _gutschrift.datum(ref);
    final zuFrueh = _vorPlanjahr(tag?.year);
    return Padding(
      key: const ValueKey('Gutschrift am'),
      padding: const EdgeInsets.only(left: _einzug, top: Mass.abstand12, bottom: Mass.abstand4),
      child: Align(
        alignment: Alignment.centerLeft,
        child: SizedBox(
          width: 257,
          child: DatumFeld(
            controller: _gutschrift,
            bezeichnung: 'Gutschrift am',
            kalenderStart: stichtag,
            pflicht: true,
            pruefen: (tag) => _nichtVorBescheid(tag) ?? _vorPlanjahr(tag.year),
            hilfe: zuFrueh ??
                (tag != null && tagInDerZukunft(tag, stichtag) == null
                    ? 'Der Posten gilt damit als erledigt.'
                    : 'bestimmt den Monat im Jahresplan'),
            hilfeZeilen: 4,
          ),
        ),
      ),
    );
  }

  /// Was zu einem abgehakten Posten über [gezahlt] noch zu prüfen ist, wenn der
  /// Bescheid auf ein anderes [ergebnis] lautet – der Plan führt den Unterschied
  /// nicht von selbst; sonst leer. Leer auch, solange das Ergebnis das des
  /// gespeicherten Bescheids ist ([bisher]): Wer nur nachsieht, hat keinen neuen.
  static String _zuAbgehaktem(double gezahlt, double? ergebnis, double? bisher) {
    if (!istGueltigerBetrag(gezahlt)) return '';
    final alt = centVon(gezahlt);
    final neu = ergebnis == null ? alt : centVon(ergebnis);
    final wieBisher = bisher != null && centVon(bisher) == neu;
    if (alt == 0 || neu == alt || wieBisher) return '';
    final betrag = euro(gezahlt.abs());
    return alt < 0
        ? ' Schon bezahlt sind $betrag. Prüfe, was '
            '${neu < alt ? 'laut neuem Bescheid noch offen ist' : 'du laut neuem Bescheid '
                'zurückbekommst'}.'
        : ' Schon erhalten sind $betrag. Prüfe, was '
            '${neu > alt ? 'laut neuem Bescheid noch dazukommt' : 'du laut neuem Bescheid '
                'zurückzahlen musst'}.';
  }

  /// Der Abschnitt zu einem Posten, der schon zum Bescheid gehört.
  List<Widget> _vorhandenerPosten(AbrechnungZeile p, _Bescheideingabe e, DateTime stichtag) {
    if (p.bezahltAm != null) {
      final gezahlt =
          wirksamerBetrag(betrag: p.betrag, bezahltAm: p.bezahltAm, istBetrag: p.istBetrag);
      return [
        _Absatz(
          'Der einmalige Posten im Jahresplan ist schon abgehakt und bleibt, wie er ist.'
          '${_zuAbgehaktem(gezahlt, e.ergebnis, _zeile?.bescheidErgebnis)}',
        ),
      ];
    }
    final faelligAm = p.faelligAm;
    final vorPlanjahr = _vorPlanjahr(e.zahltag?.year);
    return [
      _Absatz(
        'Steht als „${p.name}“ im Jahresplan${faelligAm == null ? '' : ' ${faelligAm.year}'}.',
      ),
      if (_ueberholt(p, e))
        _Kaestchen(
          key: const ValueKey('Posten löschen'),
          wert: _postenLoeschen,
          text: 'Einmaligen Posten im Jahresplan löschen',
          onChanged: (w) => setState(() => _postenLoeschen = w),
          hinweise: [
            if (e.ergebnis != 0) ...['Der Posten weicht vom Bescheid ab.', ?vorPlanjahr],
          ],
        )
      else if (e.ergebnis != null && _weichtAb(p, e)) ...[
        _Kaestchen(
          key: const ValueKey('Posten mit ändern'),
          wert: _postenMitAendern && vorPlanjahr == null,
          text: 'Einmaligen Posten im Jahresplan mit ändern',
          onChanged:
              vorPlanjahr == null ? (w) => setState(() => _postenMitAendern = w) : null,
          hinweise: ['Der Posten weicht vom Bescheid ab.', ?vorPlanjahr],
        ),
        if (_postenMitAendern && !_nachzahlung) _gutschriftfeld(stichtag),
      ],
    ];
  }

  /// Der Abschnitt, solange kein Posten zum Bescheid gehört.
  List<Widget> _neuerPosten(Erklaerungsgrundlage g, _Bescheideingabe e, DateTime stichtag) {
    final moeglich = _uebernehmbar(g, e);
    final an = moeglich && _uebernehmen;
    final aehnlich = an ? _aehnlicher(g, e) : null;
    final neu = aehnlich == null || !_vorhandenenVerwenden;
    final postenjahr = moeglich ? _postenjahr(g, e) : null;
    final zahltag = e.zahltag;

    final hinweise = [
      if (e.mitBetrag) ?_vorPlanjahr(zahltag?.year),
      if (an && neu)
        if (_nachzahlung && zahltag != null) ...[
          '„${postennameAusBescheid(jahr, g.name, erstattung: false)}“, '
              'fällig am ${datumText(zahltag)}',
          ueberschritten(zahltag, stichtag)
              ? 'Hast du schon gezahlt, hak den Posten danach im Jahresplan ab.'
              : 'Dann erinnert dich der Posten an die Zahlung, einen eigenen Termin gibt es nicht '
                  'zusätzlich.',
        ] else if (!_nachzahlung)
          'Den Tag der Gutschrift kennt die App nicht – trag ihn vom Kontoauszug ein oder schätze '
              'ihn.',
    ];
    final kaestchen = _Kaestchen(
      key: const ValueKey('Posten übernehmen'),
      wert: an,
      text: 'Als einmaligen Posten in den Jahresplan '
          '${postenjahr == null ? '' : '$postenjahr '}übernehmen',
      onChanged: moeglich ? (w) => setState(() => _uebernehmen = w) : null,
      hinweise: aehnlich == null ? hinweise : const [],
    );
    if (!an) return [kaestchen];
    if (aehnlich == null) {
      return [
        kaestchen,
        if (!_nachzahlung) _gutschriftfeld(stichtag),
      ];
    }

    final faelligAm = aehnlich.faelligAm;
    final deckt = zahltag == null ||
        postenDecktNachzahlung(
          ergebnis: e.ergebnis!,
          zahltag: zahltag,
          betrag: aehnlich.betrag,
          istBetrag: aehnlich.istBetrag,
          bezahltAm: aehnlich.bezahltAm,
          faelligAm: faelligAm,
          beruecksichtigen: aehnlich.beruecksichtigen,
          frueher: g.zustaende[aehnlich.id] == Postenzustand.frueher,
        );
    Widget wahl(bool wert, String text) => Transform.translate(
          offset: const Offset(-_kaestchenrand, 0),
          child: RadioListTile<bool>(
            value: wert,
            dense: true,
            contentPadding: EdgeInsets.zero,
            horizontalTitleGap: _kaestchenrand,
            minLeadingWidth: 0,
            minTileHeight: 32,
            minVerticalPadding: 0,
            visualDensity: VisualDensity.compact,
            title: Text(text, style: Theme.of(context).textTheme.bodyMedium),
          ),
        );
    return [
      kaestchen,
      Padding(
        key: const ValueKey('Vorhandener Posten'),
        padding: const EdgeInsets.only(left: _einzug, top: Mass.abstand4),
        child: RadioGroup<bool>(
          groupValue: _vorhandenenVerwenden,
          onChanged: (w) => setState(() => _vorhandenenVerwenden = w ?? true),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Absatz(
                'Im Jahresplan steht schon „${aehnlich.name}“ über '
                '${euroMitVorzeichen(aehnlich.betrag)}, '
                '${faelligAm == null ? 'ohne Fälligkeit' : 'fällig am ${datumText(faelligAm)}'}.',
                abstand: Mass.abstand4,
              ),
              wahl(true, 'Diesen Posten verwenden'),
              if (_vorhandenenVerwenden && _anpassbar(aehnlich, e))
                Padding(
                  key: const ValueKey('Posten anpassen'),
                  padding: const EdgeInsets.only(left: _einzug),
                  child: _Kaestchen(
                    wert: _vorhandenenAnpassen,
                    text: _nachzahlung
                        ? 'Betrag und Fälligkeit an den Bescheid anpassen'
                        : 'Betrag an den Bescheid anpassen',
                    onChanged: (w) => setState(() => _vorhandenenAnpassen = w),
                    hinweise: [
                      if (!_vorhandenenAnpassen && !deckt)
                        'Der Termin „${postennameAusBescheid(jahr, g.name, erstattung: false)}“ '
                            'bleibt dann zusätzlich stehen.',
                    ],
                  ),
                ),
              wahl(false, 'Neuen Posten anlegen'),
              if (neu)
                for (final hinweis in hinweise)
                  Padding(
                    padding: const EdgeInsets.only(left: _einzug),
                    child: _Absatz(hinweis, klein: true, abstand: 6),
                  ),
              if (neu && !_nachzahlung) _gutschriftfeld(stichtag),
            ],
          ),
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    beobachten();
    final stichtag = ref.watch(stichtagProvider);
    final e = _lies();
    // Über 0 € ist nichts zu zahlen; ohne Betrag kann es noch dazu kommen.
    final zuZahlen = _nachzahlung && e.ergebnis != 0;
    final posten = g.posten;
    final schaetzung = g.zeile;
    final lage = g.lage;
    final ratenhinweis = zuZahlen ? _ratenhinweis(lage?.offeneRaten ?? const []) : null;
    final vergleich = [
      ?_vergleichstext(g, e),
      if (lage != null) ?ratenabweichung(lage),
    ];
    final ruhig = Theme.of(context)
        .textTheme
        .bodyMedium
        ?.copyWith(color: AppFarben.textSekundaer);

    return Dialograhmen(
      titel: 'Steuerbescheid $jahr ${_bearbeiten ? 'bearbeiten' : 'eintragen'}'
          '${ausgang.nachstrich}',
      formular: formular,
      breite: 608,
      speichernText: _bearbeiten ? 'Speichern' : 'Bescheid eintragen',
      onSpeichern: wennBereit(_speichern),
      loeschenText: 'Entfernen',
      // Ohne Aktion verschwände der Knopf, solange geladen wird. Das Entfernen
      // wartet selbst, bis alles gelesen ist.
      onLoeschen: _bearbeiten ? _entfernen : null,
      nebenaktionText: _bearbeiten ? _ratenEintragen : null,
      onNebenaktion: _vorauszahlungen,
      kinder: [
        Dialoghinweis(_dialoghinweis(g)),
        Formularzeile(felder: [
          DatumFeld(
            controller: _vom,
            bezeichnung: 'Bescheid vom',
            kalenderStart: stichtag,
            pflicht: true,
            pruefen: _vomPruefen,
            hilfe: _vomHilfe(g, e, stichtag),
            hilfeZeilen: 3,
          ),
          DatumFeld(
            controller: _zugang,
            bezeichnung: 'Angekommen am',
            kalenderStart: e.vom ?? stichtag,
            pruefen: (tag) =>
                _nichtVorBescheid(tag) ?? tagInDerZukunft(tag, ref.read(stichtagProvider)),
            hilfe: _zugangHilfe(e),
            hilfeZeilen: 3,
          ),
        ]),
        const _Absatz(hinweisElektronischerBescheid, klein: true, abstand: Mass.abstand20),
        // Wie Art und Betrag eines einmaligen Postens im Verhältnis 3 : 2.
        Padding(
          padding: const EdgeInsets.only(bottom: Mass.abstand20),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: DropdownButtonFormField<bool>(
                  isExpanded: true,
                  icon: _pfeil,
                  initialValue: _nachzahlung,
                  decoration: const InputDecoration(labelText: 'Ergebnis'),
                  items: const [
                    DropdownMenuItem(value: false, child: Text('Erstattung')),
                    DropdownMenuItem(value: true, child: Text('Nachzahlung')),
                  ],
                  onChanged: (w) => _waehleErgebnis(w ?? _nachzahlung),
                ),
              ),
              const SizedBox(width: Mass.abstand16),
              Expanded(
                flex: 2,
                child: Betragsfeld(
                  controller: _betrag,
                  bezeichnung: 'Betrag',
                  hilfe: 'ohne Vorzeichen, 0 bei keinem von beiden',
                  hilfeZeilen: 3,
                  leerPruefen: () => 'Betrag angeben, z. B. 180,00',
                  begrenzt: true,
                ),
              ),
            ],
          ),
        ),
        if (zuZahlen)
          Formularzeile(
            key: const ValueKey('Zahlbar bis'),
            felder: [
              DatumFeld(
                controller: _zahlbarBis,
                bezeichnung: 'Zahlbar bis',
                kalenderStart: e.ende ?? stichtag,
                pruefen: _nichtVorBescheid,
                hilfe: 'Leer: berechnet. Der Tag im Bescheid geht vor.',
                hilfeZeilen: 2,
              ),
              const SizedBox.shrink(),
            ],
          ),
        _Absatz(
          e.ende == null
              ? 'Mit dem Datum des Bescheids schätzt die App die Einspruchsfrist.'
              : einspruchshinweis(e.ende!, stichtag: stichtag),
        ),
        if (zuZahlen) const _Absatz(hinweisZahlungTrotzEinspruch),
        if (ratenhinweis != null) _Absatz(ratenhinweis),
        for (final (i, satz) in vergleich.indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : Mass.abstand8),
            child: Text(satz, style: ruhig),
          ),
        const SizedBox(height: Mass.abstand20),
        const _Absatz(
          'Zahlen aus dem Bescheid (freiwillig)',
          betont: true,
          abstand: Mass.abstand12,
        ),
        Formularzeile(felder: [
          _zahlenfeld(_zve, 'Zu versteuerndes Einkommen', schaetzung?.schaetzungZve),
          _zahlenfeld(
            _einkommensteuer,
            'Einkommensteuer',
            schaetzung?.schaetzungEinkommensteuer,
          ),
        ]),
        Formularzeile(felder: [
          _zahlenfeld(_soli, 'Solidaritätszuschlag', schaetzung?.schaetzungSoli),
          _zahlenfeld(_kirchensteuer, 'Kirchensteuer', schaetzung?.schaetzungKirchensteuer),
        ]),
        Column(
          key: const ValueKey('Einmaliger Posten'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: posten == null
              ? _neuerPosten(g, e, stichtag)
              : _vorhandenerPosten(posten, e, stichtag),
        ),
        const SizedBox(height: Mass.abstand20),
        if (!_bearbeiten)
          const _Absatz(
            'Setzt der Bescheid auch Vorauszahlungen fest, trägst du sie nach dem Speichern ein.',
            abstand: Mass.abstand20,
          ),
        if (!g.haushaltFestgehalten) _Band(StatusTyp.info, _haushaltsband(g)),
        ...fehlerzeile(),
      ],
    );
  }
}

// ---- Frist und Abgabepflicht ----

/// Dialog für Abgabepflicht, Beratung und abweichende Frist (Figma: „Dialog ·
/// Frist und Abgabepflicht“). Oben steht immer, was die App erkennt, unabhängig
/// von der Wahl darunter.
///
/// Schließt mit `true` nach dem Speichern, sonst mit `null`.
class FristDialog extends ConsumerStatefulWidget {
  const FristDialog({super.key, required this.ausgang});

  /// Der Stand beim Öffnen.
  final Erklaerungsgrundlage ausgang;

  @override
  ConsumerState<FristDialog> createState() => _FristDialogState();
}

class _FristDialogState extends _Erklaerungszustand<FristDialog> {
  @override
  Erklaerungsgrundlage get ausgang => widget.ausgang;

  late Pflichtwahl _wahl = Pflichtwahl.vonText(ausgang.zeile?.abgabepflicht);
  late bool _beratung = ausgang.beratungen[ausgang.person]!;

  /// Erst eine Auswahl macht aus der Vorgabe eine eigene Angabe.
  bool _beratungGewaehlt = false;
  late final _abweichend = DatumController(
    art: Datumsart.frei,
    text: switch (ausgang.zeile?.fristAbweichend) {
      null => '',
      final tag => datumText(tag),
    },
  );

  @override
  void initState() {
    super.initState();
    // Die geltende Frist darunter folgt jeder Eingabe.
    _abweichend.addListener(_neuZeichnen);
  }

  @override
  void dispose() {
    _abweichend.removeListener(_neuZeichnen);
    _abweichend.dispose();
    super.dispose();
  }

  void _neuZeichnen() => setState(() {});

  String? _fristPruefen(DateTime tag) =>
      tag.year <= jahr ? 'Die Frist liegt vor dem Ende des Steuerjahres $jahr' : null;

  Future<void> _speichern() async {
    if (!formularGueltig(formular)) return;
    await ausfuehren('Die Angaben ließen sich nicht speichern.', () async {
      await ref.read(steuererklaerungenRepositoryProvider).speichereFristangaben(
            jahr,
            ausgang.person,
            beratung: _beratungGewaehlt ? _beratung : g.zeile?.beratung,
            abgabepflicht: _wahl.text,
            abweichendeFrist: _abweichend.datum(ref),
          );
      return true;
    });
  }

  /// Das Ergebnis der Prüfung mit [wahl]; `null`, wenn sich das Jahr nicht rechnen
  /// lässt.
  Pflichtergebnis? _pflicht(Pflichtwahl wahl) {
    final lage = g.lage;
    return lage == null
        ? null
        : pruefePflicht(
            lage.schaetzung,
            wahl: wahl,
            grundfreibetragBeschlossen: g.grundfreibetragBeschlossen,
          );
  }

  List<Widget> _kopf() {
    final p = _pflicht(Pflichtwahl.berechnet);
    if (p == null) {
      return [
        _Absatz(
          'Die Schätzung für $jahr lässt sich gerade nicht berechnen.',
          abstand: Mass.abstand20,
        ),
      ];
    }
    final (text, gruende) = switch (p.lage) {
      Pflichtlage.pflicht => (
          'Erkannt: ${[for (final grund in p.gruende) grund.text].join(', ')}.',
          p.gruende as List<Enum>,
        ),
      Pflichtlage.moeglich => (
          'Nicht zu entscheiden: '
              '${[for (final grund in p.pruefgruende) grund.text(jahr)].join(', ')}. '
              'Vorsichtshalber gilt die Frist der Pflichtabgabe.',
          p.pruefgruende as List<Enum>,
        ),
      Pflichtlage.keinGrund => ('Kein Pflichtgrund erkannt.', const <Enum>[]),
    };
    final schaetzung = g.lage!.schaetzung;
    final hinweise = {
      for (final grund in gruende)
        ?grundhinweis(
          grund,
          steuerjahr: jahr,
          form: schaetzung.form,
          parameter: schaetzung.parameter,
          grundfreibetragBeschlossen: g.grundfreibetragBeschlossen,
        ),
    };
    return [
      _Absatz(text),
      for (final hinweis in hinweise) _Absatz(hinweis, klein: true),
      const SizedBox(height: Mass.abstand12),
    ];
  }

  /// Die Frist, die mit den Eingaben gilt; `null`, solange sie sich nicht sagen
  /// lässt.
  String? _fristtext() {
    final lage = switch (_wahl) {
      Pflichtwahl.pflicht => Pflichtlage.pflicht,
      Pflichtwahl.freiwillig => Pflichtlage.keinGrund,
      Pflichtwahl.berechnet => _pflicht(_wahl)?.lage,
    };
    final berechnet = lage == null
        ? null
        : abgabefrist(steuerjahr: jahr, lage: lage, beratung: _beratung);
    final tag = _abweichend.datum(ref);
    if (tag == null || _fristPruefen(tag) != null) {
      return berechnet == null ? null : fristhinweis(berechnet);
    }
    return berechnet == null
        ? fristhinweis(tag)
        : abweichenderFristhinweis(tag, berechnet: berechnet);
  }

  @override
  Widget build(BuildContext context) {
    beobachten();
    final stil = Theme.of(context).textTheme;
    final klein = stil.bodySmall?.copyWith(color: AppFarben.textPrimaer);
    final frist = _fristtext();
    return Dialograhmen(
      titel: 'Frist und Abgabepflicht $jahr${ausgang.nachstrich}',
      formular: formular,
      onSpeichern: wennBereit(_speichern),
      kinder: [
        ..._kopf(),
        Formularzeile(felder: [
          DropdownButtonFormField<Pflichtwahl>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _wahl,
            decoration: const InputDecoration(
              labelText: 'Abgabepflicht',
              helperText: 'Weißt du es besser als die App, leg es hier fest.',
              helperMaxLines: 2,
            ),
            items: const [
              DropdownMenuItem(value: Pflichtwahl.berechnet, child: Text('Wie berechnet')),
              DropdownMenuItem(value: Pflichtwahl.pflicht, child: Text('Pflicht')),
              DropdownMenuItem(value: Pflichtwahl.freiwillig, child: Text('Freiwillig')),
            ],
            onChanged: (w) => setState(() => _wahl = w ?? _wahl),
          ),
        ]),
        Formularzeile(felder: [
          _erstelltFeld(
            _beratung,
            (w) => setState(() {
              _beratung = w;
              _beratungGewaehlt = true;
            }),
          ),
          DatumFeld(
            controller: _abweichend,
            bezeichnung: 'Abweichende Frist',
            kalenderStart: g.lage?.frist ?? ref.watch(stichtagProvider),
            pruefen: _fristPruefen,
            hilfe: 'leer = berechnet',
          ),
        ]),
        const _Absatz(hinweisBeratung, klein: true),
        const _Absatz(hinweisAbweichendeFrist, klein: true, abstand: Mass.abstand20),
        if (frist != null) ...[
          _Absatz(frist, betont: true, abstand: Mass.abstand4),
          const _Absatz(hinweisEingang, abstand: Mass.abstand20),
        ],
        const _Absatz(ungepruefteGruendeTitel, betont: true),
        for (final grund in ungepruefteGruende)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: Mass.abstand12, child: Text('•', style: klein)),
                Expanded(child: Text(grund, style: klein)),
              ],
            ),
          ),
        const _Absatz(ungepruefteGruendeSchluss, abstand: Mass.abstand20),
        ...fehlerzeile(),
      ],
    );
  }
}
