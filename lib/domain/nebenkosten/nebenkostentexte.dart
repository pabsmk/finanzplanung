import '../../core/format.dart';
import '../konten/kontostand.dart' show centVon, istGueltigerBetrag;
import 'kostenkatalog.dart';
import 'nebenkosten.dart';
import 'nebenkostenfristen.dart';

// Alle Wortlaute zu den Abrechnungen der Nebenkosten stehen hier und nur hier.
// „§ 35a“ sowie Betrag und „€“ trennt ein geschütztes Leerzeichen, damit sie am
// Zeilenende beisammenbleiben.

// ---- Ergebnis und Titel ----

/// „Guthaben 84,20 €“, „Nachzahlung 120,00 €“ oder „ausgeglichen“; beim
/// Hausgeld „Überdeckung …“ und „Nachschuss …“.
String ergebnistext(double betrag, Abrechnungsart art) {
  if (istGueltigerBetrag(betrag) && centVon(betrag) == 0) return 'ausgeglichen';
  final hausgeld = art == Abrechnungsart.hausgeld;
  final wort = betrag > 0
      ? (hausgeld ? 'Überdeckung' : 'Guthaben')
      : (hausgeld ? 'Nachschuss' : 'Nachzahlung');
  return '$wort ${euro(betrag.abs())}';
}

/// „Betriebs- und Heizkosten 2025“; ohne Ende „Betriebskosten ohne Zeitraum“.
/// Ob die Abrechnung eine Berichtigung ist, wissen die Eckdaten nicht.
String abrechnungstitel(Eckdaten e) => '${e.wirksameArt.kurz} ${e.jahr ?? 'ohne Zeitraum'}';

/// Der Grund an einer Abrechnung mit einem Betrag, der unendlich, keine Zahl oder
/// zu groß ist.
const textNichtRechenbar = 'Ein Betrag der Abrechnung lässt sich nicht rechnen.';

// ---- Kostenpositionen ----

/// Für eine leere Liste von Hinweisen.
const textKeinHinweis = 'Kein Hinweis';

String positionshinweisText(Positionshinweis h) => switch (h) {
      SchluesselUnvollstaendig() => 'Schlüssel unvollständig',
      NichtMitgezaehlt(katalog: null) => 'Herausgerechnet',
      NichtMitgezaehlt(katalog: final katalog?, :final herausgerechnet) =>
        '${kataloghinweisText(katalog)}${herausgerechnet ? ' · herausgerechnet' : ''}',
      WeichtAb(:final unterschied) =>
        'Weicht ab: ${euro(unterschied.abs())} ${unterschied > 0 ? 'mehr' : 'weniger'}',
      Gestiegen(:final veraenderung) => '+${(veraenderung * 100).round()} % ggü. Vorjahr',
    };

String kataloghinweisText(Kataloghinweis k) => switch (k) {
      Kataloghinweis.nichtImKatalog => 'Steht nicht im Katalog',
      Kataloghinweis.kabel => 'Kabel: nicht mehr im Katalog',
      Kataloghinweis.glasfaser => 'Glasfaser: über 60\u00A0€',
    };

/// Der Schlüssel einer Position mit seinen Werten, z. B. „87 von 1.000
/// Anteilen“ oder „12 von 96 Stellplätze“. Beim eigenen Haus und bei einem
/// unbekannten Schlüssel `null`.
String? schluesseltext(Kostenposition p, Eckdaten e) {
  final schluessel = p.schluessel;
  if (e.wohnform == Wohnform.eigenheim || schluessel == null) return null;
  final anteile = schluessel == Umlageschluessel.miteigentumsanteile;
  if (schluesselFehlt(p, e)) {
    return anteile ? 'Miteigentumsanteile fehlen' : 'Eigener Schlüssel ohne Werte';
  }
  final wert = schluesselwert(p, e);
  final einheit = anteile ? 'Anteilen' : (p.massEinheit ?? '').trim();
  final text = (anteile || schluessel == Umlageschluessel.eigener) && wert != null
      ? [
          '${zahlGenau(wert.eigen)} von ${zahlGenau(wert.gesamt)}',
          if (einheit.isNotEmpty) einheit,
        ].join(' ')
      : schluessel.anzeige;
  return positionsanteil(p, e) == null ? text : '$text · anteilig';
}

/// Woher ein übernommener Vergleichswert stammt; `null` bei eigener Eingabe.
String? vorjahrHerkunft(Vorjahreswert v) {
  if (v.jahr == null) return null;
  final tage = v.umgerechnetAufTage;
  return 'aus der Abrechnung ${v.jahr}${tage == null ? '' : ', umgerechnet auf $tage Tage'}';
}

const textSchluesselUnvollstaendig = 'Ein Schlüssel ist unvollständig. Bis du ihn ergänzt, '
    'zählt das nachgerechnete Ergebnis nicht.';

/// Welcher Katalog hinter der Auswahl der Kostenarten steht.
String katalogText(Wohnform nutzung) => nutzung == Wohnform.miete
    ? 'Die Liste folgt der Betriebskostenverordnung. Eine Kostenart trägst du nur, wenn sie '
        'vereinbart ist, sonstige Betriebskosten nur bei Vereinbarung der einzelnen Art.'
    : 'Die Liste dient nur der Übersicht.';

const textKabel = 'Grundgebühren für den Kabelanschluss stehen für Zeiten ab dem 1. Juli 2024 '
    'nicht mehr im Katalog. Betriebsstrom und eigene Verträge sind davon nicht erfasst.';

const textGlasfaser = 'Ein Glasfaserentgelt ist auf 60 Euro im Jahr und 540 Euro insgesamt je '
    'Wohnung begrenzt. Die App vergleicht nur den Betrag dieses Zeitraums mit 60 Euro.';

const textSchluesselMiete = 'Ohne Vereinbarung gilt meist die tatsächliche Wohnfläche, in einer '
    'gemieteten Eigentumswohnung meist der Schlüssel der Eigentümergemeinschaft. Dein '
    'Mietvertrag kann einen anderen Schlüssel festlegen.';

const textVerteilung = 'Ohne andere Regelung gelten die Miteigentumsanteile laut Grundbuch; '
    'Teilungserklärung oder Beschluss können etwas anderes bestimmen. Bei baulichen '
    'Veränderungen übernimmst du den Betrag aus der Abrechnung.';

// ---- Zeitraum und Zugang ----

/// Steht als kleine Zeile unter jeder gerechneten Frist.
const textOhneGewaehr = 'Rechnerisch ermittelt, ohne Gewähr.';

const textZeitraumZuLang = 'Der Zeitraum umfasst in der Regel höchstens zwölf Monate. Eine '
    'einmalige Verlängerung zur Umstellung kann vereinbart sein.';

const textNutzungAusserhalb = 'Die Zeit der Nutzung liegt nicht im Zeitraum. Gerechnet wird mit '
    'dem ganzen Zeitraum.';

/// Geht [textNutzungAusserhalb] vor.
const textNutzungVertauscht = 'Das Ende der Nutzung liegt vor dem Beginn. Gerechnet wird mit '
    'dem ganzen Zeitraum.';

const textEinAuszug = 'Bei Ein- oder Auszug werden Verbrauchskosten nach der Zwischenablesung '
    'und Grundkosten nach Gradtagszahlen oder Zeit verteilt. Dein Vertrag kann etwas anderes '
    'vorsehen.';

const textArtZusammen = 'Rechnet dein Vermieter alles zusammen ab, zählt dieser Zeitraum auch '
    'für die Heizkosten. Bekommst du zwei getrennte Abrechnungen, leg sie einzeln an.';

const textHeizkosten = 'Im Regelfall werden 50 bis 70 Prozent nach Verbrauch verteilt, der Rest '
    'nach Fläche.';

const textPauschale = 'Bei einer Pauschale gibt es keine jährliche Abrechnung. Eine Erhöhung '
    'setzt eine Vereinbarung im Mietvertrag und eine begründete Erklärung in Textform voraus.';

String zugangslageText(Zugangslage lage) => switch (lage) {
      Zugangslage.innerhalb => 'innerhalb der gerechneten Frist',
      Zugangslage.ungewiss => 'am verschobenen Fristende – ungewiss',
      Zugangslage.nachAblauf => 'nach Ablauf der gerechneten Frist',
    };

/// Der Zusatz an einer Frist, die auf keinen Werktag fällt.
String werktagZusatz(DateTime werktag) => 'kann sich auf ${tagLang(werktag)} verschieben';

/// Das Band am Ergebnis, wenn [Zugangspruefung.mitBand] zutrifft.
String zugangsbandText(Zugangspruefung p) {
  final betrag = euro(p.betrag ?? 0);
  final anfang = p.berichtigung
      ? 'Unterschied zur ursprünglichen Abrechnung: $betrag.'
      : '$betrag liegen über den vereinbarten Vorauszahlungen.';
  return 'Die Frist ist nach dieser Rechnung abgelaufen; $anfang Ob eine Nachforderung '
      'ausgeschlossen ist, hängt davon ab, ob der Vermieter die Verspätung zu vertreten hat; '
      'offene vereinbarte Vorauszahlungen und ein Guthaben sind nicht betroffen.';
}

// ---- Fristen und Termine ----

const textFristAbgelaufen = 'Die Frist ist nach dieser Rechnung abgelaufen.';

/// Unter der Einwendungsfrist, wenn sie vorbei ist.
const textEinwendungsfristAbgelaufen = '$textFristAbgelaufen Ausnahmen sind möglich.';

/// Zum Tag „muss zugehen bis“, solange die Frist läuft.
const textZugangsfrist = 'Bis zu diesem Tag muss dir die Abrechnung nach dem Gesetz zugegangen '
    'sein. Ob sie rechtzeitig war, hängt vom tatsächlichen Zugang ab, nicht vom Datum im '
    'Briefkopf.';

const textEinwendungsfrist = 'Bis zu diesem vorsichtig gerechneten Tag müssen Einwendungen beim '
    'Vermieter sein. Ausnahmen gibt es etwa bei formellen Mängeln oder wenn du eine Verspätung '
    'nicht zu vertreten hast.';

/// Weiterer Absatz, wenn eine dieser beiden Fristen auf keinen Werktag fällt.
const textWochenende = 'Der letzte Tag fällt auf ein Wochenende oder einen Feiertag; dann kann '
    'sich das Fristende auf den nächsten Werktag verschieben. Für diese Fristen ist dazu keine '
    'höchstrichterliche Entscheidung bekannt, und regionale Feiertage kennt die App nicht.';

const textZeitraumAngenommen = 'Den Zeitraum hat die App ab deinem Einzug angenommen.';

/// Letzter Absatz im Dialog „Termin erledigt“ am Zugang.
const textNachHakenZugang = 'Der Termin kommt für diesen Zeitraum nicht wieder. Die Abrechnung '
    'kannst du weiter eintragen.';

/// Dasselbe an Einwendungsfrist und Beschluss.
const textNachHakenPruefung = 'Damit ist die Prüfung dieser Abrechnung abgeschlossen. An der '
    'Abrechnung kannst du sie wieder öffnen.';

/// Klage- und Begründungsfrist ab dem [beschluss]; nach dem Klagetag nur noch,
/// dass sie abgelaufen ist.
String klagefristText(DateTime beschluss, {required DateTime stichtag}) {
  final fristen = klagefristen(beschluss);
  if (tagVorbei(fristen.klage, stichtag)) return textFristAbgelaufen;
  return 'Klage bis ${tagLang(fristen.klage)}, Begründung bis ${tagLang(fristen.begruendung)} – '
      'gerechnet ab dem Beschluss, nicht ab dem Protokoll, und gemeint ist der Eingang bei '
      'Gericht. Ob eine Klage die Frist wahrt, beurteilt die App nicht.';
}

/// Der Text, wenn die [frist] für den Zugang vorbei ist. Mit einem Ende der
/// Wohnung vor dem [stichtag] sagt er, ob die Frist davor oder danach endete.
/// [angelegt] heißt: Es gibt die Abrechnung schon, nur der Zugang fehlt.
String abrechnungFehltText({
  required DateTime frist,
  required DateTime? beendetAm,
  required DateTime stichtag,
  bool angelegt = false,
}) {
  if (angelegt) {
    return '$textFristAbgelaufen Trag ein, wann du die Abrechnung bekommen hast.';
  }
  const anfang = 'Für diesen Zeitraum ist keine Abrechnung eingetragen, obwohl die Frist nach '
      'dieser Rechnung abgelaufen ist.';
  if (beendetAm == null || !tagVorbei(beendetAm, stichtag)) {
    return '$anfang Welche Rechte daraus folgen, hängt unter anderem davon ab, ob das '
        'Mietverhältnis noch läuft.';
  }
  return '$anfang Die Frist endete ${tagVorbei(beendetAm, frist) ? 'nach' : 'vor'} deinem '
      'Auszug; welche Rechte daraus folgen, hängt vom Einzelfall ab.';
}

/// Die leise Zeile über nur erwartete Abrechnungen, jedes Jahr einmal; `null`,
/// wenn keine erwartet wird. Bekommt jeder Zeitraum seine eigene Zeile, ruft die
/// Ansicht sie mit je einem Eintrag auf.
String? keineAbrechnungText(List<ErwarteteAbrechnung> erwartet) {
  if (erwartet.isEmpty) return null;
  final jahre = [
    ...{for (final e in erwartet) e.bis.year},
  ]..sort();
  final satz = jahre.length == 1
      ? 'Für ${jahre.single} ist noch keine Abrechnung angelegt.'
      : 'Für ${jahre.take(jahre.length - 1).join(', ')} und ${jahre.last} sind noch keine '
          'Abrechnungen angelegt.';
  return erwartet.every((e) => e.angenommen) ? '$satz $textZeitraumAngenommen' : satz;
}

/// Wie die Abrechnung einer Mietwohnung in einem Termin heißt.
String _abrechnungswort(Abrechnungsart art) => switch (art) {
      Abrechnungsart.beides => 'Nebenkostenabrechnung',
      Abrechnungsart.betriebskosten => 'Betriebskostenabrechnung',
      Abrechnungsart.heizkosten => 'Heizkostenabrechnung',
      Abrechnungsart.hausgeld || Abrechnungsart.hauskosten => art.kurz,
    };

/// Wie die Abrechnung in der Steuererklärung heißt: „deine Hausgeldabrechnung“.
String abrechnungswortSteuer(Abrechnungsart art) =>
    art == Abrechnungsart.hauskosten ? 'Nebenkostenabrechnung' : _abrechnungswort(art);

/// „Nebenkostenabrechnung 2026 (Ferienhaus) muss zugehen bis“.
String zugangstitel(Abrechnungsart art, {required String zeitraum, String? wohnung}) => [
      '${_abrechnungswort(art)} $zeitraum',
      if (wohnung != null) '($wohnung)',
      'muss zugehen bis',
    ].join(' ');

/// „Einwendungsfrist Nebenkostenabrechnung“ für die einzige Abrechnung.
const titelEinwendungsfrist = 'Einwendungsfrist Nebenkostenabrechnung';

/// „Einwendungsfrist Heizkostenabrechnung 2026 (berichtigte Abrechnung) –
/// Ferienhaus“.
String einwendungstitel(
  Abrechnungsart art, {
  required String zeitraum,
  String? fassung,
  String? wohnung,
}) =>
    'Einwendungsfrist ${_abrechnungswort(art)} $zeitraum${_titelende(fassung, wohnung)}';

/// Der Prüftermin der einzigen Hausgeldabrechnung.
const titelBeschluss = 'Beschluss zur Jahresabrechnung prüfen';

/// „Beschluss zur Jahresabrechnung 2026 prüfen (berichtigte Abrechnung) –
/// Ferienhaus“.
String beschlusstitel({required String zeitraum, String? fassung, String? wohnung}) =>
    'Beschluss zur Jahresabrechnung $zeitraum prüfen${_titelende(fassung, wohnung)}';

String _titelende(String? fassung, String? wohnung) =>
    '${fassung == null ? '' : ' ($fassung)'}${wohnung == null ? '' : ' – $wohnung'}';

/// Der Zeitraum in Titeln und Zusätzen, z. B. „01.01.2026–30.06.2026“.
String zeitraumkurz(DateTime von, DateTime bis) => '${datumText(von)}–${datumText(bis)}';

/// Eine Fassung in einer Kette von Berichtigungen. Ab der dritten Fassung steht
/// der [tag] ihres Zugangs oder Beschlusses dabei.
String fassungstext({required bool berichtigt, DateTime? tag}) => berichtigt
    ? 'berichtigte Abrechnung${tag == null ? '' : ' vom ${datumText(tag)}'}'
    : 'ursprüngliche Abrechnung';

/// Die kleine Zeile unter einem Termin: Name der [wohnung], [fassung] und die
/// [texte]; `null`, wenn nichts davon da ist. Der Anfang ist groß geschrieben,
/// nur der Name bleibt, wie er ist.
String? terminzusatz({String? wohnung, String? fassung, List<String> texte = const []}) {
  final text = [?fassung, ...texte].join(' · ');
  if (wohnung != null) return text.isEmpty ? wohnung : '$wohnung · $text';
  return text.isEmpty ? null : '${text[0].toUpperCase()}${text.substring(1)}';
}

const zusatzKeineAbrechnung = 'keine Abrechnung eingetragen';
const zusatzOhneZugang = 'Abrechnung ohne Zugang eingetragen';
const zusatzEinwendungErhoben = 'Einwendung erhoben';

String zusatzAngenommen(DateTime von, DateTime bis) =>
    'Zeitraum angenommen: ${zeitraumkurz(von, bis)}';

String zusatzKlage(DateTime beschluss) {
  final fristen = klagefristen(beschluss);
  return 'Klage bis ${datumText(fristen.klage)}, '
      'Begründung bis ${datumText(fristen.begruendung)}';
}

// ---- Fälligkeit und Prüfstand ----

({String bezeichnung, String wert})? faelligkeitText(({Faelligkeitsart art, DateTime tag})? f) =>
    f == null
        ? null
        : (
            bezeichnung: switch (f.art) {
              Faelligkeitsart.zuZahlenBis => 'Zu zahlen bis',
              Faelligkeitsart.anhalt => 'Offen seit (Anhalt)',
              Faelligkeitsart.guthabenSeit => 'Guthaben offen seit',
              Faelligkeitsart.lautBeschluss => 'Fällig laut Beschluss',
              Faelligkeitsart.lautVerwaltung => 'Termin der Verwaltung',
              Faelligkeitsart.bezahlt => 'Bezahlt am',
              Faelligkeitsart.gutgeschrieben => 'Gutgeschrieben am',
            },
            wert: datumText(f.tag),
          );

String pruefstandText(Pruefstand p) => switch (p) {
      Pruefstand.offen => 'offen',
      Pruefstand.einwendungErhoben => 'Einwendung erhoben',
      Pruefstand.erledigt => 'abgeschlossen',
    };

const textFaelligkeitMiete = 'Steht im Schreiben ein Zahlungsziel, trag dieses Datum ein. Das '
    'Mietrecht nennt weder für die Nachzahlung noch für das Guthaben eine feste Frist.';

const textFaelligkeitHausgeld = 'Den Zahlungstermin legen die Eigentümer im Beschluss fest. '
    'Steht dort kein Datum, trag den Termin ein, den die Verwaltung nennt.';

const textEinsicht = 'Du kannst die Belege zur Abrechnung einsehen; der Vermieter darf sie auch '
    'elektronisch bereitstellen. Wird eine verlangte Einsicht verweigert, kann das die Zahlung '
    'vorübergehend aufschieben; das ist eine Einzelfallfrage.';

// ---- Eigentum ----

const textBeschluss = 'Maßgeblich ist der Beschluss der Eigentümerversammlung, nicht die '
    'Abrechnung allein. Rückständige Vorschüsse trägst du getrennt ein.';

const textMerktermin = 'Das Gesetz nennt keinen letzten Tag für die Jahresabrechnung. Einen '
    'Termin aus Verwaltervertrag oder Teilungserklärung kannst du selbst eintragen.';

const textRuecklage = 'Die Erhaltungsrücklage gehört der Gemeinschaft. Eine feste Höhe nennt '
    'das Gesetz nicht.';

const textRuecklageFehlt = 'Der Beitrag zur Erhaltungsrücklage fehlt noch. Ist er in den '
    'Vorschüssen enthalten, stimmt der nachgerechnete Wert nicht.';

const textQuote = 'Gerechnet wird mit eurem Anteil, und zwar nur im Verhältnis unter euch '
    'Eigentümern. Habt ihr etwas anderes vereinbart, trag die vereinbarte Quote ein.';

// ---- § 35a ----

String fehlenderSatzText(List<Paragraf35a> arten, int jahr) =>
    switch ((arten.contains(Paragraf35a.haushaltsnah), arten.contains(Paragraf35a.handwerker))) {
      (true, false) => 'Der Satz für haushaltsnahe Dienstleistungen $jahr fehlt.',
      (false, true) => 'Der Satz für Handwerkerleistungen $jahr fehlt.',
      _ => 'Die Sätze nach §\u00A035a für $jahr fehlen.',
    };

const text35aHoechstbetrag = 'Die Höchstbeträge gelten einmal je Haushalt für alle selbst '
    'genutzten Wohnungen zusammen. Ob das Finanzamt die Kosten anerkennt, hängt von Nachweis '
    'und Einzelfall ab.';

const text35aGetragen = 'Angesetzt wird, was du selbst für einen Haushalt getragen hast, den du '
    'dort führst. Hast du von Miteigentümern Geld zurückbekommen, ist rechtlich offen, ob das '
    'den Betrag mindert.';

const text35aVorbelegt = 'Vorbelegt mit eurem Anteil. Trag ein, was ihr selbst bezahlt habt.';

const text35aNichtBewohnt = 'Für diese Wohnung hält die App nichts nach §\u00A035a fest, weil '
    'ihr dort nicht selbst wohnt. Miteigentum allein reicht dafür nicht.';

const text35aArbeitskosten = 'Fehlt der Arbeitskostenanteil in der Abrechnung, kann die App ihn '
    'nicht schätzen.';

const text35aZuordnung = 'Die Vorgabe folgt der beispielhaften Liste der Finanzverwaltung. '
    'Weist deine Abrechnung oder Bescheinigung etwas anderes aus, übernimmst du deren Angaben.';

/// Zur Wahl des Steuerjahrs beim Festhalten.
String steuerjahrText(Wohnform nutzung) {
  const wahl = 'Du wählst, ob laufende Leistungen im Jahr der Vorauszahlung oder zusammen mit '
      'der Abrechnung zählen; dieselben Kosten stehen nur in einem Jahr.';
  return switch (nutzung) {
    Wohnform.miete =>
      '$wahl Einmalige Leistungen rechnet die App bei Mietern im Jahr des Zugangs.',
    Wohnform.eigentumswohnung => '$wahl Einmalige Leistungen zählen im Jahr des Beschlusses.',
    Wohnform.eigenheim => 'Die App nimmt das Jahr des eingetragenen Datums. Du kannst das '
        'Steuerjahr am Beleg ändern.',
  };
}

String verschiedeneJahreText(int stichtagsjahr) =>
    'Für Abrechnungen aus $stichtagsjahr sind verschiedene Steuerjahre gewählt. Die '
    'Finanzverwaltung sieht für ein Jahr eine einheitliche Wahl vor.';

/// Steht im Dialog, wenn ein Jahr des Zeitraums gewählt ist und es Beträge für
/// Handwerker gibt. Bei jeder [nutzung] derselbe Satz: Was für einmalige
/// Leistungen gilt, sagt [steuerjahrText] unmittelbar darüber.
String zeitraumjahrText(Wohnform nutzung) => 'Ändere bei Bedarf das Steuerjahr am Beleg.';

String ersetzenText(int steuerjahr) =>
    'Die §\u00A035a-Beträge der ursprünglichen Abrechnung sind für $steuerjahr '
    'festgehalten. „Ersetzen“ löscht diese Belege und hält die berichtigten Beträge fest.';

// ---- Gut zu wissen ----

/// Die Einträge der Karte „Gut zu wissen“, je nach Nutzung der Abrechnung. Mit
/// einem Zugang ist der erste Eintrag einer Mietwohnung die Einwendungsfrist, eine
/// gerechnete Frist; darunter gehört [textOhneGewaehr] als kleine Zeile.
List<({String titel, String text})> gutZuWissen(Eckdaten e) => switch (e.wohnform) {
      Wohnform.miete => [
          if (e.erhaltenAm case final zugang?)
            (
              titel: 'Einwendungen bis ${datumText(einwendungsfrist(zugang).tag)}',
              text: textEinwendungsfrist,
            ),
          (titel: 'Schlüssel', text: textSchluesselMiete),
          (titel: 'Katalog der Betriebskosten', text: katalogText(e.wohnform)),
          (titel: 'Belege einsehen', text: textEinsicht),
          if (e.wirksameArt != Abrechnungsart.betriebskosten)
            (titel: 'Heizkosten', text: textHeizkosten),
        ],
      Wohnform.eigentumswohnung => const [
          (titel: 'Beschluss', text: textBeschluss),
          (titel: 'Fälligkeit', text: textFaelligkeitHausgeld),
          (titel: 'Verteilung', text: textVerteilung),
          (titel: 'Erhaltungsrücklage', text: textRuecklage),
        ],
      Wohnform.eigenheim => const [
          (titel: '§\u00A035a', text: text35aZuordnung),
        ],
    };
