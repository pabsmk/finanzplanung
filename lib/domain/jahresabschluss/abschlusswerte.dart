/// Was der Jahresabschluss zum Jahresende festhält: Vermögen und Schulden,
/// Steuer und Nebenkosten, die Warnungen davor und ob er sich zurücknehmen
/// lässt.
library;

import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../konten/kontensumme.dart';
import '../konten/kontostand.dart' show centVon;
import '../nebenkosten/nebenkostensummen.dart';
import '../nebenkosten/nebenkostentexte.dart' show zeitraumkurz;
import '../nebenkosten/summentexte.dart';
import '../steuer/bescheidstand.dart' show Bescheidstand;
import '../vermoegen/jahresendstand.dart';
import 'archivquelle.dart';

/// Wie ein Ergebnis beim Abschluss oder später festgehalten wird.
enum Ergebnisstand {
  /// Der Bescheid bzw. die Abrechnung steht aus; der Betrag ist eine
  /// Schätzung oder fehlt noch.
  vorlaeufig,

  /// Laut Bescheid bzw. laut Abrechnung.
  endgueltig,

  /// Keine Erklärung bzw. keine Abrechnung – es gibt kein Ergebnis.
  entfaellt,
}

/// Was in die Spalten `…Ergebnis`, `…Schaetzung` und `…Vorlaeufig` geht.
typedef Ergebniswerte = ({double? ergebnis, double? schaetzung, bool vorlaeufig});

/// Die Spalten eines Ergebnisses aus dem [stand] der Auswahl und dem Betrag
/// [wert] des Felds. Vorläufig wird der Betrag zugleich als Schätzung
/// festgehalten – mit ihr vergleicht das Jahresblatt später den Bescheid. Ist
/// er schon endgültig, kommt die [schaetzung] zum Vergleich von außen.
Ergebniswerte ergebniswerte(Ergebnisstand stand, double? wert, {double? schaetzung}) =>
    switch (stand) {
      Ergebnisstand.vorlaeufig => (ergebnis: wert, schaetzung: wert, vorlaeufig: true),
      Ergebnisstand.endgueltig => (ergebnis: wert, schaetzung: schaetzung, vorlaeufig: false),
      Ergebnisstand.entfaellt => (ergebnis: null, schaetzung: null, vorlaeufig: false),
    };

/// Betrag, Auswahl und Hilfetext des Nebenkostenfelds im Abschlussdialog.
typedef NebenkostenVorbelegung = ({double? betrag, Ergebnisstand stand, String hilfe});

/// Vorbelegung des Nebenkostenfelds beim Abschluss des Jahres [jahr] aus [alle]n
/// Abrechnungen, auch den nicht lesbaren. Es zählen nur die, deren Zeitraum im
/// Jahr endet – die Abrechnung des Vorjahrs ist nicht das Ergebnis dieses Jahres.
/// Nur hier wird so gefiltert: Die laufende Zeile der Mehrjahresübersicht zeigt
/// weiter, was erfasst ist.
NebenkostenVorbelegung nebenkostenVorbelegung({
  required int jahr,
  required Iterable<Nebenkostenstand> alle,
}) {
  final erfasst = erfassteAbrechnungen(alle);
  if (erfasst.isEmpty) {
    return (
      betrag: null,
      stand: Ergebnisstand.entfaellt,
      hilfe: 'Keine Nebenkostenabrechnung erfasst',
    );
  }
  final summe = nebenkostensumme(alle, jahr);
  final gruende = summe.gesamt == 0
      ? [_keineImJahr(erfasst, jahr)]
      : _vorlaeufigGruende(summe, jahr);
  return (
    betrag: summe.betrag,
    stand: gruende.isEmpty ? Ergebnisstand.endgueltig : Ergebnisstand.vorlaeufig,
    hilfe: switch ((gruende, summe.abrechnungen)) {
      ([], [final einzige]) => 'Abrechnung ${_zeitraum(einzige)} aus „Nebenkosten“',
      ([], _) => 'Summe aus ${summe.gesamt} Abrechnungen, die $jahr enden',
      _ => gruende.join(' '),
    },
  );
}

/// Woraus die Summe [s] eines Jahres kommt, für den Vorschlag im Jahresblatt:
/// „Abrechnung 01.01.2026–31.12.2026: −242,25 €“; `null` ohne Betrag.
String? ergebnisvorschlag(Nebenkostensumme s) {
  final betrag = s.betrag;
  if (betrag == null) return null;
  final woher = s.gesamt == 1
      ? 'Abrechnung ${_zeitraum(s.abrechnungen.single)}'
      : 'Summe aus ${s.gesamt} Abrechnungen, die ${s.jahr} enden';
  return '$woher: ${euroMitVorzeichen(betrag)}';
}

String _spaeter(int jahr) => 'das Ergebnis für $jahr trägst du später im Jahresblatt ein.';

/// „01.01.2026–31.12.2026“; ohne Beginn „bis 31.12.2026“.
String _zeitraum(Nebenkostenabrechnung a) {
  final (von, bis) = (a.eckdaten.von, a.eckdaten.bis!);
  return von == null ? 'bis ${datumText(bis)}' : zeitraumkurz(von, bis);
}

/// Es gibt lesbare Abrechnungen, aber keine endet [jahr].
String _keineImJahr(List<Nebenkostenstand> erfasst, int jahr) => switch (erfasst) {
      [final Nebenkostenabrechnung einzige] => einzige.eckdaten.bis == null
          ? 'Die erfasste Abrechnung hat keinen Zeitraum – ${_spaeter(jahr)}'
          : 'Die erfasste Abrechnung gilt für ${_zeitraum(einzige)} – ${_spaeter(jahr)}',
      _ => 'Keine der ${erfasst.length} Abrechnungen endet $jahr – ${_spaeter(jahr)}',
    };

/// Warum die Summe noch nicht endgültig ist, je Grund ein Satz: Ergebnis fehlt,
/// Beschluss fehlt, nicht lesbar.
List<String> _vorlaeufigGruende(Nebenkostensumme s, int jahr) {
  if (s.gesamt == 1 && s.unlesbar == 0) {
    final einzige = s.abrechnungen.single;
    if (s.betrag == null) {
      return [
        schluesselFehltNoch(einzige)
            ? 'Bei der Abrechnung ist ein Schlüssel unvollständig – ${_spaeter(jahr)}'
            : 'Die Kosten der Abrechnung fehlen noch – ${_spaeter(jahr)}',
      ];
    }
    return [
      if (s.ohneBeschluss > 0)
        'Zur Hausgeldabrechnung ist noch kein Beschluss eingetragen – das Ergebnis ist '
            'vorläufig.',
    ];
  }
  // Ohne jeden Betrag gibt es keine Summe, die vorläufig sein könnte.
  final folge = s.betrag == null ? _spaeter(jahr) : 'die Summe ist vorläufig.';
  final welche = switch (s.gesamt) {
    final gesamt when s.ohneErgebnis < gesamt => '${s.ohneErgebnis} von $gesamt',
    2 => 'beiden',
    final gesamt => 'allen $gesamt',
  };
  return [
    if (s.ohneErgebnis > 0) 'Bei $welche Abrechnungen fehlt das Ergebnis – $folge',
    if (s.ohneBeschluss > 0)
      'Zu ${s.ohneBeschluss} '
          '${s.ohneBeschluss == 1 ? 'Hausgeldabrechnung' : 'Hausgeldabrechnungen'} '
          'ist noch kein Beschluss eingetragen – $folge',
    if (s.unlesbar == 1)
      '1 Abrechnung ist nicht lesbar – $folge'
    else if (s.unlesbar > 1)
      '${s.unlesbar} Abrechnungen sind nicht lesbar – $folge',
  ];
}

/// Hilfetext des Steuerfelds, wenn „laut Bescheid“ von Hand gewählt ist. Das
/// trägt nichts an der Erklärung ein; dafür gibt es das Modul Steuer.
const hilfeSteuerVonHand = 'Nachzahlung mit Minus · mit Datum und Vergleich trägst du den '
    'Bescheid im Modul Steuer ein';

/// Betrag, Auswahl und Hilfetext des Steuerfelds im Abschlussdialog.
class Steuervorbelegung {
  const Steuervorbelegung._({
    required this.betrag,
    required this.stand,
    this.schaetzung,
    this.gesperrt = false,
    required this.hilfe,
  });

  /// Sind alle Bescheide da, gilt ihre Summe und lässt sich hier nicht ändern;
  /// ebenso, wenn es keine Erklärung gibt. Sonst steht das [erwartet]e
  /// Ergebnis vorläufig da, `null` ohne Einkünfte im Modul Steuer. Bei einem
  /// [rechenfehler] bleibt es leer.
  ///
  /// [festgehalten] ist die Summe der bei der Abgabe festgehaltenen
  /// Schätzungen, `null`, wenn einer Erklärung mit Bescheid eine fehlt.
  /// [bescheidVom] zählt nur bei einem einzigen Bescheid.
  factory Steuervorbelegung.aus({
    required Bescheidstand bescheide,
    required double? erwartet,
    required double? festgehalten,
    DateTime? bescheidVom,
    bool rechenfehler = false,
  }) {
    if (bescheide.sicher && bescheide.alleOhneErklaerung) {
      return const Steuervorbelegung._(
        betrag: null,
        stand: Ergebnisstand.entfaellt,
        gesperrt: true,
        hilfe: 'Im Modul Steuer als „keine Erklärung“ festgelegt',
      );
    }
    if (bescheide.sicher && bescheide.vollstaendig) {
      return Steuervorbelegung._(
        betrag: bescheide.summe,
        stand: Ergebnisstand.endgueltig,
        schaetzung: festgehalten,
        gesperrt: true,
        hilfe: switch ((bescheide.eingetragen, bescheidVom)) {
          (1, final vom?) =>
            'Aus dem Bescheid vom ${datumText(vom)} – ändern kannst du ihn im Modul Steuer',
          (1, _) => 'Laut Bescheid – ändern kannst du ihn im Modul Steuer',
          (final n, _) => 'Aus $n Bescheiden – ändern kannst du sie im Modul Steuer',
        },
      );
    }
    final hinweis = switch (bescheide.eingetragen) {
      _ when rechenfehler => 'Die Schätzung im Modul Steuer lässt sich gerade nicht berechnen',
      _ when erwartet == null => 'Keine Einkünfte im Modul Steuer',
      0 => 'Schätzung aus dem Modul Steuer',
      final n => '$n von ${bescheide.erwartet} Bescheiden eingetragen, der Rest geschätzt',
    };
    return Steuervorbelegung._(
      betrag: rechenfehler ? null : erwartet,
      stand: Ergebnisstand.vorlaeufig,
      hilfe: '$hinweis · Nachzahlung mit Minus',
    );
  }

  final double? betrag;
  final Ergebnisstand stand;

  /// Womit das Jahresblatt den Bescheid vergleicht; nur bei Bescheiden.
  final double? schaetzung;

  /// Betrag und Auswahl kommen aus dem Modul Steuer und ändern sich nur dort.
  final bool gesperrt;
  final String hilfe;
}

/// Woher Vermögen, liquide Mittel, Sparziele und Kontostand des Abschlusses
/// kommen.
enum Jahresendherkunft {
  /// Stand zum 31.12., von Hand festgehalten oder geprüft.
  stand,

  /// Stand zum 31.12., von der App festgehalten und noch nicht geprüft.
  standAutomatisch,

  /// Kein Stand zum 31.12.: die Werte von heute.
  heute,
}

/// Was der Abschluss vom Stand zum 31.12. braucht.
typedef Dezemberwerte = ({
  double vermoegen,
  double schulden,
  double? liquide,
  double? kontostand,
  double? sparziele,
  DateTime? automatischAm,
});

/// Vermögen, Schulden und Kontostand, die der Abschluss festhält.
class Jahresendwerte {
  const Jahresendwerte({
    required this.herkunft,
    required this.standZum,
    required this.vermoegen,
    required this.schulden,
    this.liquide,
    this.sparziele,
    this.kontostandIst,
    this.automatischAm,
  });

  final Jahresendherkunft herkunft;

  /// Tag, zu dem Vermögen, liquide Mittel und Sparziele gelten: der 31.12.
  /// oder der Tag des Abschlusses.
  final DateTime standZum;
  final double vermoegen;

  /// Restschuld zum 31.12., höchstens zum Tag des Abschlusses.
  final double schulden;

  /// `null`, wenn der Stand zum 31.12. den Wert nicht hat.
  final double? liquide;
  final double? sparziele;

  /// Vorbelegung für den Kontostand laut Auszug; `null` ohne Stand zum 31.12.
  /// – ein Kontostand von heute wäre einer von einem anderen Tag.
  final double? kontostandIst;

  /// Tag, an dem die App den Stand zum 31.12. selbst festgehalten hat.
  final DateTime? automatischAm;
}

/// Die Werte zum Ende des Jahres [jahr], abgeschlossen am [stichtag]: aus dem
/// Stand zum 31.12. ([dezember]), sonst von [heute]. Ohne Stand gelten die
/// [schuldenZumJahresende] – die Restschuld lässt sich zum 31.12. nachrechnen,
/// das Vermögen nicht. Fehlende Werte des Stands werden nicht mit denen von
/// heute ergänzt, sonst stünden Werte zweier Tage nebeneinander.
Jahresendwerte jahresendwerte({
  required int jahr,
  required DateTime stichtag,
  Dezemberwerte? dezember,
  required Standwerte heute,
  required double schuldenZumJahresende,
}) {
  if (dezember == null) {
    return Jahresendwerte(
      herkunft: Jahresendherkunft.heute,
      standZum: nurDatum(stichtag),
      vermoegen: heute.vermoegen,
      schulden: schuldenZumJahresende,
      liquide: heute.liquide,
      sparziele: heute.sparziele,
    );
  }
  return Jahresendwerte(
    herkunft: dezember.automatischAm == null
        ? Jahresendherkunft.stand
        : Jahresendherkunft.standAutomatisch,
    standZum: jahresende(jahr),
    vermoegen: dezember.vermoegen,
    schulden: dezember.schulden,
    liquide: dezember.liquide,
    sparziele: dezember.sparziele,
    kontostandIst: dezember.kontostand,
    automatischAm: dezember.automatischAm,
  );
}

/// Der Wert von `jahre.kontostand_quelle`, wenn der Kontostand laut Auszug die
/// Summe der geführten Konten ist. Leer heißt: wie bisher, aus dem Vermögen
/// oder von Hand.
const kontostandQuelleKonten = 'konten';

/// Ob der gespeicherte [kontostand] laut Auszug einer Zeile der
/// Mehrjahresübersicht die Summe der geführten Konten ist: Die [quelle] der
/// Zeile ist die der Konten, und es gibt einen Kontostand. Eine Quelle ohne
/// Kontostand sagt nichts – ein geleerter Kontostand kann seine Quelle behalten
/// haben.
bool kontostandStammtAusKonten({required String? quelle, required double? kontostand}) =>
    quelle == kontostandQuelleKonten && kontostand != null;

/// Woher die Vorbelegung des Kontostands laut Auszug kommt.
enum Kontostandherkunft {
  /// Die Summe der geführten Konten laut Bank zum 31.12.
  konten,

  /// Der Stand zum 31.12. im Vermögen – die Summe der Positionen der Art
  /// „Girokonto“.
  vermoegen,
}

/// Die Summe der Konten zum 31.12., die der Abschluss anbietet, weil sie nicht
/// ganz laut Bank feststeht: [wert] in Euro, [rechnerisch] die Konten, die
/// darin nur mit ihrem rechnerischen Stand stehen.
typedef Kontostandangebot = ({double wert, List<Kontoname> rechnerisch});

/// Die Vorbelegung des Kontostands laut Auszug beim Abschluss eines Jahres.
class Kontostandvorbelegung {
  const Kontostandvorbelegung({
    required this.herkunft,
    this.wert,
    this.angebot,
    this.ohneStand = const [],
    this.zaehlt = false,
  });

  final Kontostandherkunft herkunft;

  /// Der vorbelegte Betrag; `null`, wenn es bei Herkunft „vermoegen“ keinen
  /// Stand zum 31.12. gibt.
  final double? wert;

  /// Die Summe der Konten zum Übernehmen; nur bei Herkunft „vermoegen“.
  final Kontostandangebot? angebot;

  /// Die Konten, denen für die Summe zum 31.12. noch der Anfangsstand fehlt.
  final List<Kontoname> ohneStand;

  /// Ob zum 31.12. mindestens ein Konto zur Summe gehört. Nur dann spricht der
  /// Abschluss von allen Konten statt vom Girokonto.
  final bool zaehlt;
}

/// Die Vorbelegung des Kontostands laut Auszug beim Abschluss von [jahr] am
/// [stichtag]. [k] ist die Summe der Konten am 31.12. des Jahres,
/// [dezemberKontostand] der Kontostand aus dem Stand zum 31.12. im Vermögen.
///
/// Gehört zum 31.12. kein Konto zur Summe, bleibt es beim Vermögen wie vor
/// den Konten. Steht die Summe ganz laut Bank fest, ist sie der Wert. Sonst
/// bleibt das Vermögen der Wert: Rechnerische Stände sind kein Kontoauszug.
/// Dann bietet der Abschluss die gemischte Summe an – aber nur, wenn der 31.12.
/// vor dem [stichtag] liegt, sonst können noch Bewegungen bis zum Jahresende
/// fehlen. Fehlt einem Konto der Anfangsstand, gibt es keine Summe; genannt
/// werden dann diese Konten. Der Kontostand der Konten wird dabei nie aus dem
/// Vermögen abgeleitet.
Kontostandvorbelegung kontostandVorbelegung({
  required int jahr,
  required DateTime stichtag,
  required Kontensumme k,
  required double? dezemberKontostand,
}) {
  if (k.tag != jahresende(jahr)) {
    throw ArgumentError.value(k.tag, 'k', 'Die Summe muss zum 31.12.$jahr gelten');
  }
  final vermoegen = Kontostandvorbelegung(
    herkunft: Kontostandherkunft.vermoegen,
    wert: dezemberKontostand,
  );
  if (k.zaehlt.isEmpty) return vermoegen;
  final lautBank = k.lautBank;
  if (lautBank != null) {
    return Kontostandvorbelegung(
      herkunft: Kontostandherkunft.konten,
      wert: lautBank,
      zaehlt: true,
    );
  }
  final gemischt = k.gemischt;
  return Kontostandvorbelegung(
    herkunft: Kontostandherkunft.vermoegen,
    wert: dezemberKontostand,
    angebot: gemischt != null && k.vorStichtag(stichtag)
        ? (wert: gemischt, rechnerisch: k.ohneLautBank)
        : null,
    ohneStand: k.ohneStand,
    zaehlt: true,
  );
}

/// Als was ein Betrag des Kontostands laut Auszug die Summe der Konten ist.
enum Kontensummenart {
  /// Die Summe der Konten ganz laut Bank – die Vorbelegung aus den Konten.
  lautBank,

  /// Die angebotene Summe der Konten, die nicht ganz laut Bank feststeht.
  angebot,

  /// Keine Summe der Konten: leer, aus dem Vermögen oder von Hand.
  keine,
}

/// Als was [betrag] die Summe der Konten aus der [vorbelegung] ist. Ein
/// Betrag ist sie, wenn er auf den Cent der Vorbelegung aus den Konten
/// entspricht (ganz laut Bank) oder dem Angebot aus den Konten (nicht ganz
/// laut Bank). Ein leerer Betrag und jeder andere ist keine Summe der Konten
/// – auch dann nicht, wenn er nur dem Stand im Vermögen gleicht, denn der ist
/// kein Kontoauszug der geführten Konten. Gleicht der Stand im Vermögen auf
/// den Cent dem Angebot, ist der Betrag das Angebot.
///
/// Danach richtet sich, ob der Abschluss den Kontostand als Summe der Konten
/// festhält und was der Dialog unter dem Feld dazu sagt; beides muss
/// übereinstimmen.
Kontensummenart kontensummenart(double? betrag, Kontostandvorbelegung vorbelegung) {
  if (betrag == null) return Kontensummenart.keine;
  bool gleich(double? wert) => wert != null && centVon(wert) == centVon(betrag);
  if (vorbelegung.herkunft == Kontostandherkunft.konten && gleich(vorbelegung.wert)) {
    return Kontensummenart.lautBank;
  }
  if (gleich(vorbelegung.angebot?.wert)) return Kontensummenart.angebot;
  return Kontensummenart.keine;
}

/// Der Kontostand laut Auszug, den eine Neuberechnung eines archivierten
/// Jahres aus den Konten einträgt; `null`, wenn er nicht aus den Konten kommt.
///
/// Einen Wert gibt es genau dann, wenn der [bisher] festgehaltene Kontostand
/// fehlt, zum 31.12. mindestens ein Konto zur Summe gehört, die [vorbelegung]
/// aus den Konten stammt – die Summe also ganz laut Bank feststeht – und sie
/// einen Wert hat. Ein vorhandener Kontostand wird nie ersetzt, und ein
/// rechnerischer Stand ist kein Kontoauszug.
double? kontostandNachtrag({
  required double? bisher,
  required Kontostandvorbelegung? vorbelegung,
}) {
  if (bisher != null || vorbelegung == null) return null;
  if (!vorbelegung.zaehlt || vorbelegung.herkunft != Kontostandherkunft.konten) return null;
  return vorbelegung.wert;
}

/// Worauf der Abschlussdialog hinweist; keine Warnung sperrt den Abschluss.
enum Abschlusswarnung {
  /// Das Jahr ist noch nicht zu Ende.
  vorJahresende,

  /// Den Stand zum 31.12. hat die App selbst festgehalten.
  standUngeprueft,

  /// Für den 31.12. ist kein Stand festgehalten.
  keinStand,

  /// Für das Jahr gibt es schon eine Zeile in der Mehrjahresübersicht.
  zeileVorhanden,

  /// Monate mit Zahlungen, aber ohne Buchungen.
  nurZahlungen,
}

/// Die Warnungen zum Abschluss des Jahres [jahr] am [stichtag], in der
/// Reihenfolge von [Abschlusswarnung]. Der 31.12. zählt noch als vor dem
/// Jahresende. An einen fehlenden Stand erinnert nur, wer etwas festzuhalten
/// hat ([etwasFestzuhalten]: eine Position, ein Kredit oder ein Sparziel).
List<Abschlusswarnung> abschlusswarnungen({
  required int jahr,
  required DateTime stichtag,
  required Jahresendherkunft herkunft,
  required bool etwasFestzuhalten,
  required bool zeileVorhanden,
  required List<Monatsdaten> monate,
}) =>
    [
      if (stichtag.year <= jahr) Abschlusswarnung.vorJahresende,
      if (herkunft == Jahresendherkunft.standAutomatisch) Abschlusswarnung.standUngeprueft,
      if (herkunft == Jahresendherkunft.heute && stichtag.year > jahr && etwasFestzuhalten)
        Abschlusswarnung.keinStand,
      if (zeileVorhanden) Abschlusswarnung.zeileVorhanden,
      if (monate.contains(Monatsdaten.nurZahlungen)) Abschlusswarnung.nurZahlungen,
    ];

/// Ob sich der gemerkte Abschluss von [jahr] (am [abgeschlossenAm])
/// zurücknehmen lässt: Das Planjahr steht noch auf dem Jahr danach, kein
/// späteres Jahr ist archiviert, und die Zeile des Jahres ist die dieses
/// Abschlusses. [archivjahre] nennt je archiviertem Jahr den Tag seines
/// Abschlusses.
///
/// In einer zurückgeholten Archivkopie steht das Planjahr noch auf [jahr] –
/// dort lässt sich nichts zurücknehmen.
bool ruecknehmbar({
  required int jahr,
  required DateTime abgeschlossenAm,
  required int? planjahr,
  required Map<int, DateTime?> archivjahre,
}) =>
    planjahr == jahr + 1 &&
    archivjahre.keys.every((j) => j <= jahr) &&
    archivjahre.containsKey(jahr) &&
    archivjahre[jahr] == abgeschlossenAm;
