import '../../core/excel/datum.dart' show nurDatum;
import '../budget/budget.dart' show kategorieKreditraten;
import '../konten/konten.dart' show gegenkontoKeines, istSparkonto;
import '../kontoimport/kontoimport.dart' show Importziel;
import '../posten/zusammenfuehren.dart';
import '../vermoegen/kontoverknuepfung.dart' show waehlbareKonten;
import '../versicherungen/versicherungscheck.dart' show kategorieVersicherungen;
import '../zuschuesse/zuschuesse.dart' show kategorieKindergeld, kategorienNettoeinkommen;

/// Kategorien der Einnahmen, an deren Namen die Rechenlogik hängt: Szenarien
/// erkennen das Gehalt, Zuschüsse das Nettoeinkommen und das Kindergeld, die
/// Steuer die Kapitalerträge. Fehlt eine in der Liste oder heißt sie anders,
/// finden diese Auswertungen still nichts mehr.
const festeKategorienEinnahmen = {...kategorienNettoeinkommen, kategorieKindergeld};

/// Kategorien der Ausgaben, an deren Namen die Rechenlogik hängt: Der
/// Versicherungscheck erkennt daran die Versicherungsverträge.
const festeKategorienAusgaben = {kategorieVersicherungen};

/// Feste Kategorie jeder Umbuchung (gleich `buchungskategorieUmbuchung` in
/// lib/data/buchungen_repository.dart). Im Kontoimport und am Stichwort meint
/// der Name immer die Umbuchung.
const kategorieUmbuchung = 'Umbuchung';

/// Ob Stichwörter mit [kategorie], die keine der beiden Kategorienlisten
/// führt, zu den Einnahmen zählen. Welche Liste ein Stichwort meint, steht
/// nirgends; es zählt dann zu den Ausgaben, wo die Kategorie aufs Budget
/// wirkt. Nur die festen Kategorien der Einnahmen verraten ihre Liste am
/// Namen – „Wieder anlegen“ legte sonst etwa ein „Gehalt“ bei den Ausgaben an.
bool stichworteOhneListeBeiEinnahmen(String kategorie) =>
    festeKategorienEinnahmen.contains(kategorie);

/// Namen der Tabellen, wie sie in der Datenbank heißen – so stehen sie in
/// [Befundzeile.tabelle] und, bei Zeilen ohne Haupteintrag, in [Befund.bezug].
abstract final class Prueftabelle {
  static const einnahmen = 'einnahmen';
  static const ausgaben = 'ausgaben';
  static const vertraege = 'vertraege';
  static const kredite = 'kredite';
  static const zahlungen = 'zahlungen';
  static const buchungen = 'buchungen';
  static const budgets = 'budgets';
  static const budgetstaende = 'budgetstaende';
  static const stichworte = 'stichworte';
  static const importzeilen = 'importzeilen';
  static const zaehler = 'zaehler';
  static const zaehlerstaende = 'zaehlerstaende';
  static const preisstaende = 'preisstaende';
  static const preisbestandteile = 'preisbestandteile';
  static const zaehlergutschriften = 'zaehlergutschriften';
  static const lieferungen = 'lieferungen';
  static const zaehlerabrechnungen = 'zaehlerabrechnungen';
  static const einnahmenstaende = 'einnahmenstaende';
  static const ausgabenstaende = 'ausgabenstaende';
  static const beitragsaenderungen = 'beitragsaenderungen';
  static const konten = 'konten';
  static const kontoabgleiche = 'kontoabgleiche';
  static const importlaeufe = 'importlaeufe';
  static const importverlauf = 'importverlauf';
  static const vermoegenspositionen = 'vermoegenspositionen';

  /// Kein Tabellenname: die Spalte `vorher_kategorie` der Tabelle buchungen
  /// als eigener Kategorienträger.
  static const buchungenVorher = 'buchungen.vorher_kategorie';
}

/// Was „Daten prüfen“ finden kann – in der Reihenfolge, in der es gemeldet wird.
enum Befundart {
  /// SQLite meldet Schäden an der Datei selbst.
  dateiBeschaedigt,

  /// Kein Konto oder mehrere Konten gelten als Konto aus der Umstellung.
  bestandskontoUngueltig,

  /// Kein offenes Konto ist Hauptkonto, oder mehrere offene sind es.
  hauptkontoUngueltig,

  /// Buchungen, Zahlungen oder Importzeilen gehören zu einem Konto, das es nicht gibt.
  bewegungOhneKonto,

  /// Vertragszahlungen, deren Vertrag es nicht gibt.
  zahlungOhneVertrag,

  /// Raten und Sondertilgungen, deren Kredit es nicht gibt.
  zahlungOhneKredit,

  /// Zahlungen, deren Zahlungsart die App nicht kennt.
  zahlungsartUnbekannt,

  /// Buchungen des Haushaltsbuchs mit einem Typ, den die App nicht kennt. Sie
  /// zählen als Ausgabe.
  buchungstypUnbekannt,

  /// Einträge mit einer Kategorie, die nicht (mehr) in ihrer Liste steht.
  kategorieFehlt,

  /// Offene Importzeilen, die von Hand einem Vertrag oder Kredit zugeordnet
  /// sind, den es nicht gibt.
  handwahlOhneZiel,

  /// Stichwörter, deren gemerkter Vertrag oder Kredit ins Leere zeigt.
  stichwortOhneZiel,

  /// Ein Gegenkonto, Zielkonto oder verknüpftes Konto, das es nicht gibt.
  kontoverweisUnbekannt,

  /// Ein Konto, das es gibt, ist mit mehreren Vermögenspositionen verknüpft.
  /// Ein Konto gehört zu genau einer Position; die mit der kleinsten id
  /// behält es.
  kontoAnMehrerenPositionen,

  /// Abgleiche, Einlesevorgänge oder Einträge im Importverlauf ohne Konto.
  kontozeileOhneKonto,

  /// Ein Konto hat nur den Anfangsstand oder nur das Anfangsdatum.
  anfangsstandHalb,

  /// Buchungen mit einem eigenen Konto als Gegenkonto, die keine Umbuchung
  /// und keine Sparrate auf ein Sparkonto sind. Keine Auffälligkeit, nur ein
  /// Hinweis (wie [einnahmeUnterAusgaben]).
  bewegungAnEigenesKonto,

  /// Zeilen, deren Haupteintrag fehlt: Zähler, Preisstand, Einnahme, Ausgabe oder Vertrag.
  unterzeileOhneHaupteintrag,

  /// Mehrere Verträge oder mehrere Kredite tragen denselben Namen.
  nameDoppelt,

  /// Eine der festen Kategorien steht nicht in ihrer Liste.
  festeKategorieFehlt,

  /// Die Liste der Einnahmen oder der Ausgaben führt eine Kategorie „Umbuchung“.
  kategorieUmbuchungInListe,

  /// Buchungen vom Typ „Einnahme“ unter einer Kategorie, die nur die Ausgaben
  /// führen. Keine Auffälligkeit, nur ein Angebot (wie [postenGeteilt]).
  einnahmeUnterAusgaben,

  /// Eine Einnahme oder Ausgabe steht als mehrere Einträge da, weil „Betrag
  /// ändern ab …“ sie früher geteilt hat; sie lässt sich zu einem Eintrag mit
  /// Betragsverlauf zusammenführen. Das ist keine Auffälligkeit, nur ein
  /// Angebot.
  postenGeteilt,
}

/// Was sich gegen einen Befund tun lässt.
enum Abhilfe {
  /// Zahlungen einem vorhandenen Vertrag oder Kredit geben, eine Kategorie
  /// durch eine vorhandene ersetzen oder Bewegungen und Kontoverweise einem
  /// vorhandenen Konto geben.
  zuordnen,

  /// Die betroffenen Zeilen löschen; bei einer Handwahl nur die Wahl, bei
  /// einem Stichwort nur der gemerkte Vertrag oder Kredit; bei einem
  /// Kontoverweis nur der Verweis, bei einem halben Anfangsstand nur
  /// Anfangsstand und Anfangsdatum, bei einem Konto an mehreren
  /// Vermögenspositionen nur die Verknüpfung aller außer der ersten Position.
  loeschen,

  /// Die fehlende Kategorie wieder in ihre Liste aufnehmen.
  wiederAnlegen,

  /// Früher geteilte Einträge zu einem Eintrag mit Betragsverlauf zusammenführen.
  zusammenfuehren,

  /// Buchungen vom Typ „Einnahme“ auf den Typ „Erstattung“ umstellen.
  alsErstattung,

  /// Das Konto aus der Umstellung oder das Hauptkonto festlegen; gibt es gar
  /// kein Konto, das Konto aus der Umstellung anlegen.
  festlegen,
}

/// Eine Zeile der Datenbank, die zu einem Befund gehört.
class Befundzeile {
  const Befundzeile({
    required this.tabelle,
    required this.kennung,
    required this.bezeichnung,
    this.datum,
    this.betrag,
  });

  /// Name der Tabelle, siehe [Prueftabelle].
  final String tabelle;

  /// Die `id` der Zeile als Text; bei Budgets die Kategorie, bei doppelten
  /// Namen der Name.
  final String kennung;

  /// Wie die Zeile für den Nutzer heißt: Bezeichnung, Name, Beschreibung,
  /// Stichwort oder Verwendungszweck; bei Zahlungen die Zahlungsart, bei
  /// Zeilen ohne Haupteintrag die Tabelle, in der dieser fehlt, bei einer
  /// beschädigten Datei die Meldung von SQLite.
  final String bezeichnung;

  /// Bei Zahlungen und Importzeilen mit Handwahl: Tag und Betrag; bei
  /// geteilten Einträgen Beginn und Betrag des Eintrags; bei Zeilen aus
  /// konten `geschlossen_am` (bestandskontoUngueltig, hauptkontoUngueltig)
  /// bzw. `anfangsstand_am` (anfangsstandHalb).
  final DateTime? datum;

  /// Bei anfangsstandHalb der Anfangsstand.
  final double? betrag;
}

/// Eine Auffälligkeit mit allen Zeilen, die sie betrifft.
class Befund {
  const Befund({
    required this.art,
    required this.bezug,
    this.einnahmen,
    this.kredit,
    required this.zeilen,
    required this.abhilfen,
    this.staende,
    this.buchungstyp,
    this.kontoId,
  });

  final Befundart art;

  /// Der Name, der ins Leere zeigt: Vertrag, Kredit, Kategorie oder
  /// Zahlungsart; bei Zeilen ohne Haupteintrag die Tabelle der Zeilen, bei
  /// geteilten Einträgen ihre Bezeichnung; bei bewegungOhneKonto und
  /// kontoverweisUnbekannt die Kennung des fehlenden Kontos als Text, bei
  /// kontozeileOhneKonto die Tabelle, bei anfangsstandHalb,
  /// kontoAnMehrerenPositionen und bewegungAnEigenesKonto der Name des
  /// Kontos; leer bei bestandskontoUngueltig und hauptkontoUngueltig.
  final String bezug;

  /// Bei Kategorien: ob die Liste der Einnahmen (`true`) oder die der
  /// Ausgaben (`false`) gemeint ist; bei geteilten Einträgen ebenso deren
  /// Tabelle.
  final bool? einnahmen;

  /// Bei Zahlungen, Handwahlen und doppelten Namen: ob es um einen Kredit
  /// (`true`) oder einen Vertrag (`false`) geht; `null` bei unbekannter
  /// Zahlungsart.
  final bool? kredit;

  /// Die Zeilen; bei geteilten Einträgen in der Reihenfolge der Kette.
  final List<Befundzeile> zeilen;
  final Set<Abhilfe> abhilfen;

  /// Nur bei geteilten Einträgen: wie viele Betragsänderungen der Eintrag
  /// nach dem Zusammenführen hat.
  final int? staende;

  /// Nur bei [Befundart.bewegungAnEigenesKonto]: der Typ der Buchungen
  /// (`buchungstypAusgabe`, `buchungstypEinnahme` oder `buchungstypErstattung`).
  final String? buchungstyp;

  /// Nur bei [Befundart.kontoAnMehrerenPositionen]: die id des Kontos, mit
  /// dem die Positionen der [zeilen] verknüpft sind.
  final int? kontoId;
}

/// Eine erfasste Zahlung. [kredit] sagt, wohin die Zahlungsart zeigt: auf
/// einen Kredit (`true`), einen Vertrag (`false`) oder – bei unbekannter
/// Zahlungsart – nirgends (`null`).
typedef Pruefzahlung = ({
  int id,
  DateTime datum,
  bool? kredit,
  String zahlungsart,
  String zuordnung,
  double betrag,
});

/// Ein Eintrag, der eine Kategorie trägt. [einnahme] sagt, in welcher Liste
/// sie stehen muss; `null` bei Stichwörtern, die keinen Typ kennen.
typedef Kategorietraeger = ({
  String tabelle,
  String kennung,
  String bezeichnung,
  String kategorie,
  bool? einnahme,
});

/// Eine offene Importzeile, die von Hand einem Vertrag oder Kredit zugeordnet ist.
typedef Pruefhandwahl = ({
  int id,
  DateTime buchungstag,
  String text,
  double betrag,
  bool kredit,
  String zuordnung,
});

/// Eine Buchung des Haushaltsbuchs, die keine Umbuchung ist. [bekannt]: Der Typ
/// ist einer der fünf Typen der App. [einnahme]: Der Typ wirkt als Einnahme.
typedef Pruefbuchung = ({
  int id,
  DateTime datum,
  String beschreibung,
  String kategorie,
  String typ,
  bool bekannt,
  bool einnahme,
  double betrag,
});

/// Worauf ein Stichwort mit gemerkter Zuordnung zeigt: auf einen Vertrag, auf
/// einen Kredit oder – wenn die Zahlungsart keines von beiden ist – auf nichts.
enum Stichwortbezug { vertrag, kredit, ohneArt }

/// Ein Stichwort mit gemerkter Zuordnung namens [zuordnung] (nie leer).
typedef Pruefstichwort = ({int id, String stichwort, Stichwortbezug bezug, String zuordnung});

/// Eine Zeile aus [tabelle], deren Verweis auf [haupttabelle] ins Leere geht.
typedef Pruefverweis = ({String tabelle, int id, String haupttabelle});

/// Ein Konto, wie die Prüfung es ansieht.
typedef Pruefkonto = ({
  int id,
  String name,
  String art,
  bool bestand,
  bool hauptkonto,
  DateTime? geschlossenAm,
  int position,
  double? anfangsstand,
  DateTime? anfangsstandAm,
});

/// Eine Zeile aus [tabelle], die mit [konto] auf ein Konto zeigt.
/// [eigenes]: die Kontospalte der Zeile selbst (`konto_id` an buchungen,
/// zahlungen, importzeilen, kontoabgleiche, importlaeufe, importverlauf);
/// sonst ein Verweis (Gegenkonto, Zielkonto, `vermoegenspositionen.konto_id`).
/// [eigenesKonto]: bei Verweisen aus buchungen und importzeilen die `konto_id`
/// der Zeile, bei NULL das Konto aus der Umstellung nach `bestandskontoId`;
/// ist beides null, ist `eigenesKonto` null, und [zuordenbareKonten] schließt
/// kein eigenes Konto aus. Sonst null.
/// [typ]: bei Zeilen aus buchungen der Buchungstyp, sonst null.
/// [wirkung]: bei eigenen Zeilen aus buchungen und zahlungen der Betrag mit
/// dem Vorzeichen für den Kontostand (aus `kontobewegungAusBuchung` bzw.
/// `kontobewegungAusZahlung`), sonst null.
typedef Pruefkontoverweis = ({
  String tabelle,
  int id,
  int konto,
  bool eigenes,
  int? eigenesKonto,
  String bezeichnung,
  DateTime? datum,
  double? betrag,
  String? typ,
  double? wirkung,
});

/// Eine Bewegung ohne `konto_id` (sie gehört zum Konto aus der Umstellung):
/// Tag und Betrag mit dem Vorzeichen für den Kontostand.
typedef Pruefbewegung = ({DateTime datum, double wirkung});

/// Alles, was [pruefeDaten] ansieht – aus der Datenbank gelesen, aber ohne sie
/// zu kennen.
class Datenbestand {
  const Datenbestand({
    required this.vertraege,
    required this.kredite,
    required this.kategorienEinnahmen,
    required this.kategorienAusgaben,
    required this.zahlungen,
    required this.traeger,
    required this.handwahlen,
    required this.verwaist,
    required this.dateifehler,
    this.posten = const [],
    this.buchungen = const [],
    this.stichwortzuordnungen = const [],
    this.konten = const [],
    this.kontoverweise = const [],
    this.ohneKontoId = const [],
    this.stichwortziele = const {},
    this.zielkontenAusgaben = const {},
  });

  /// Die Namen aller Verträge bzw. Kredite; ein mehrfach vergebener Name
  /// steht mehrfach darin.
  final List<String> vertraege;
  final List<String> kredite;

  final Set<String> kategorienEinnahmen;
  final Set<String> kategorienAusgaben;

  final List<Pruefzahlung> zahlungen;
  final List<Kategorietraeger> traeger;
  final List<Pruefhandwahl> handwahlen;
  final List<Pruefverweis> verwaist;

  /// Was SQLite an der Datei bemängelt; leer, wenn sie in Ordnung ist.
  final List<String> dateifehler;

  /// Alle Einnahmen und Ausgaben – um früher geteilte Einträge zu finden.
  final List<Pruefposten> posten;

  /// Alle Buchungen, die keine Umbuchung sind.
  final List<Pruefbuchung> buchungen;

  /// Alle Stichwörter mit gemerkter Zuordnung, in der Reihenfolge der
  /// Stichwortliste.
  final List<Pruefstichwort> stichwortzuordnungen;

  /// Alle Konten nach (position, id).
  final List<Pruefkonto> konten;

  /// Jede eigene Kontospalte, die nicht NULL ist (auch 0), und jeder Verweis,
  /// der weder NULL noch `gegenkontoKeines` ist (an `gegenkonto_manuell` nur
  /// Werte > 0) – aus allen Buchungen, auch Umbuchungen.
  final List<Pruefkontoverweis> kontoverweise;

  /// Alle Buchungen (auch Umbuchungen) und Zahlungen mit `konto_id` NULL.
  final List<Pruefbewegung> ohneKontoId;

  /// Das Ziel jedes Stichworts („Haushaltsbuch“ oder „Zahlungen“) nach seiner
  /// id – wie es in der Spalte `ziel` steht.
  final Map<int, String> stichwortziele;

  /// Das Zielkonto jeder Ausgabe, die eines nennt, nach der id der Ausgabe –
  /// so, wie es in der Spalte `zielkonto_id` steht. Ausgaben ohne Zielkonto
  /// fehlen.
  final Map<int, int> zielkontenAusgaben;
}

/// Der Befund für eine Datei, an der SQLite die [meldungen] bemängelt.
Befund befundDateiBeschaedigt(List<String> meldungen) => Befund(
      art: Befundart.dateiBeschaedigt,
      bezug: '',
      zeilen: [
        for (final meldung in meldungen)
          Befundzeile(tabelle: '', kennung: '', bezeichnung: meldung),
      ],
      abhilfen: const {},
    );

/// Sucht im [b]estand nach Einträgen, die ins Leere zeigen. Die Befunde
/// kommen nach [Befundart] geordnet, innerhalb einer Art nach [Befund.bezug].
///
/// Die Personenrolle an Zahlungen, Belegen und Renten wird nicht geprüft: Sie
/// lässt sich in der App weder ändern noch löschen.
List<Befund> pruefeDaten(Datenbestand b) => [
      if (b.dateifehler.isNotEmpty) befundDateiBeschaedigt(b.dateifehler),
      ..._bestandskonto(b),
      ..._hauptkonto(b),
      ..._bewegungenOhneKonto(b),
      ..._zahlungenOhneZiel(b),
      ..._unbekannteBuchungstypen(b),
      ..._fehlendeKategorien(b),
      ..._handwahlenOhneZiel(b),
      ..._stichwoerterOhneZiel(b),
      ..._kontoverweiseUnbekannt(b),
      ..._kontenAnMehrerenPositionen(b),
      ..._kontozeilenOhneKonto(b),
      ..._halbeAnfangsstaende(b),
      ..._bewegungenAnEigeneKonten(b),
      ..._unterzeilen(b),
      ..._doppelteNamen(b.vertraege, kredit: false),
      ..._doppelteNamen(b.kredite, kredit: true),
      ..._fehlendeFesteKategorien(b),
      ..._umbuchungInListen(b),
      ..._einnahmenUnterAusgaben(b),
      ..._geteiltePosten(b),
    ];

// Buchungstypen, wie lib/data/buchungen_repository.dart sie schreibt. Die
// Prüfung kennt die Datenbank nicht und vergleicht deshalb die Texte selbst.
const _typAusgabe = 'Ausgabe';
const _typEinnahme = 'Einnahme';
const _typErstattung = 'Erstattung';
const _typUmbuchungAbgang = 'Umbuchung (Abgang)';
const _typUmbuchungZugang = 'Umbuchung (Zugang)';

/// Die Tabellen mit einer eigenen Kontospalte, deren Zeilen Bewegungen sind –
/// in der Reihenfolge, in der ihre Zeilen in einem Befund stehen.
const _bewegungstabellen = [
  Prueftabelle.buchungen,
  Prueftabelle.zahlungen,
  Prueftabelle.importzeilen,
];

/// Die Tabellen mit einem Kontoverweis, in der Reihenfolge ihrer Befunde.
const _verweistabellen = [
  Prueftabelle.buchungen,
  Prueftabelle.stichworte,
  Prueftabelle.importzeilen,
  Prueftabelle.ausgaben,
  Prueftabelle.vertraege,
  Prueftabelle.vermoegenspositionen,
];

/// Die Tabellen, deren Zeilen nur mit ihrem Konto etwas bedeuten.
const _kontotabellen = [
  Prueftabelle.kontoabgleiche,
  Prueftabelle.importlaeufe,
  Prueftabelle.importverlauf,
];

/// Nach (position, id), wie Kontenliste und Auswahl die Konten führen.
int _nachPosition(Pruefkonto x, Pruefkonto y) {
  final p = x.position.compareTo(y.position);
  return p != 0 ? p : x.id.compareTo(y.id);
}

List<Pruefkonto> _kontenNachPosition(Iterable<Pruefkonto> konten) =>
    konten.toList()..sort(_nachPosition);

Befundzeile _kontozeile(Pruefkonto k, {DateTime? datum, double? betrag}) => Befundzeile(
      tabelle: Prueftabelle.konten,
      kennung: '${k.id}',
      bezeichnung: k.name,
      datum: datum,
      betrag: betrag,
    );

Befundzeile _verweiszeile(Pruefkontoverweis v) => Befundzeile(
      tabelle: v.tabelle,
      kennung: '${v.id}',
      bezeichnung: v.bezeichnung,
      datum: v.datum,
      betrag: v.betrag,
    );

/// Nach Tag, bei gleichem Tag nach Kennung; Zeilen ohne Tag zuerst.
int _verweisNachTag(Pruefkontoverweis x, Pruefkontoverweis y) {
  final dx = x.datum, dy = y.datum;
  final nachTag = dx == null || dy == null
      ? (dx == null ? (dy == null ? 0 : -1) : 1)
      : dx.compareTo(dy);
  return nachTag != 0 ? nachTag : x.id.compareTo(y.id);
}

/// Ob ein Verweis ein Konto meint: 0 heißt „ausdrücklich keines“; an
/// `gegenkonto_manuell` zählen nur Werte über 0.
bool _verweistAufKonto(Pruefkontoverweis v) =>
    v.konto != gegenkontoKeines && (v.tabelle != Prueftabelle.importzeilen || v.konto > 0);

/// Genau ein Konto trägt `bestand` – offen oder geschlossen. Sonst ein Befund;
/// ohne jedes Konto einer ohne Zeilen.
List<Befund> _bestandskonto(Datenbestand b) {
  final mitBestand = [
    for (final k in b.konten)
      if (k.bestand) k,
  ]..sort((x, y) => x.id.compareTo(y.id));
  if (mitBestand.length == 1) return const [];
  return [
    Befund(
      art: Befundart.bestandskontoUngueltig,
      bezug: '',
      zeilen: [for (final k in mitBestand) _kontozeile(k, datum: k.geschlossenAm)],
      abhilfen: const {Abhilfe.festlegen},
    ),
  ];
}

/// Genau ein offenes Konto ist Hauptkonto. Ohne Konten meldet nur
/// [_bestandskonto] – dessen Abhilfe legt das Hauptkonto mit an.
List<Befund> _hauptkonto(Datenbestand b) {
  if (b.konten.isEmpty) return const [];
  final haupt = _kontenNachPosition(b.konten.where((k) => k.hauptkonto));
  final offen = [
    for (final k in haupt)
      if (k.geschlossenAm == null) k,
  ];
  if (offen.length == 1) return const [];
  final zeilen = offen.length > 1
      ? [for (final k in offen) _kontozeile(k)]
      : [for (final k in haupt) _kontozeile(k, datum: k.geschlossenAm)];
  return [
    Befund(
      art: Befundart.hauptkontoUngueltig,
      bezug: '',
      zeilen: zeilen,
      abhilfen: const {Abhilfe.festlegen},
    ),
  ];
}

/// Je Kennung eines fehlenden Kontos ein Befund mit den Buchungen, Zahlungen
/// und Importzeilen, die darauf zeigen. Auch 0 ist an der eigenen Spalte ein
/// fehlendes Konto; NULL gehört zum Konto aus der Umstellung.
List<Befund> _bewegungenOhneKonto(Datenbestand b) {
  final vorhanden = {for (final k in b.konten) k.id};
  final jeKonto = <int, List<Pruefkontoverweis>>{};
  for (final v in b.kontoverweise) {
    if (v.eigenes && _bewegungstabellen.contains(v.tabelle) && !vorhanden.contains(v.konto)) {
      jeKonto.putIfAbsent(v.konto, () => []).add(v);
    }
  }
  return [
    for (final konto in jeKonto.keys.toList()..sort())
      Befund(
        art: Befundart.bewegungOhneKonto,
        bezug: '$konto',
        zeilen: [
          for (final tabelle in _bewegungstabellen)
            for (final v in jeKonto[konto]!.where((v) => v.tabelle == tabelle).toList()
              ..sort(_verweisNachTag))
              _verweiszeile(v),
        ],
        abhilfen: const {Abhilfe.zuordnen},
      ),
  ];
}

/// Je Tabelle und Kennung ein Befund für Gegenkonten, Zielkonten und
/// verknüpfte Konten, die es nicht gibt.
List<Befund> _kontoverweiseUnbekannt(Datenbestand b) {
  final vorhanden = {for (final k in b.konten) k.id};
  final gruppen = <({String tabelle, int konto}), List<Pruefkontoverweis>>{};
  for (final v in b.kontoverweise) {
    if (!v.eigenes &&
        _verweistabellen.contains(v.tabelle) &&
        _verweistAufKonto(v) &&
        !vorhanden.contains(v.konto)) {
      gruppen.putIfAbsent((tabelle: v.tabelle, konto: v.konto), () => []).add(v);
    }
  }
  final schluessel = gruppen.keys.toList()
    ..sort((x, y) {
      final nachTabelle =
          _verweistabellen.indexOf(x.tabelle).compareTo(_verweistabellen.indexOf(y.tabelle));
      return nachTabelle != 0 ? nachTabelle : x.konto.compareTo(y.konto);
    });
  return [
    for (final s in schluessel)
      Befund(
        art: Befundart.kontoverweisUnbekannt,
        bezug: '${s.konto}',
        zeilen: [
          for (final v in gruppen[s]!..sort((x, y) => x.id.compareTo(y.id))) _verweiszeile(v),
        ],
        abhilfen: const {Abhilfe.zuordnen, Abhilfe.loeschen},
      ),
  ];
}

/// Je Konto, das es gibt und das mit mindestens zwei Vermögenspositionen
/// verknüpft ist, ein Befund – nach (position, id) der Konten, geschlossene
/// eingeschlossen. Die Zeilen sind die Positionen nach ihrer id; die erste
/// behält die Verknüpfung. Ein Verweis auf ein Konto, das es nicht gibt,
/// gehört zu [_kontoverweiseUnbekannt].
List<Befund> _kontenAnMehrerenPositionen(Datenbestand b) {
  final konten = {for (final k in b.konten) k.id: k};
  final jeKonto = <int, List<Pruefkontoverweis>>{};
  for (final v in b.kontoverweise) {
    if (!v.eigenes &&
        v.tabelle == Prueftabelle.vermoegenspositionen &&
        konten.containsKey(v.konto)) {
      jeKonto.putIfAbsent(v.konto, () => []).add(v);
    }
  }
  final mehrfach = [
    for (final MapEntry(key: konto, value: positionen) in jeKonto.entries)
      if (positionen.length > 1) konten[konto]!,
  ]..sort(_nachPosition);
  return [
    for (final k in mehrfach)
      Befund(
        art: Befundart.kontoAnMehrerenPositionen,
        bezug: k.name,
        kontoId: k.id,
        zeilen: [
          for (final v in jeKonto[k.id]!..sort((x, y) => x.id.compareTo(y.id))) _verweiszeile(v),
        ],
        abhilfen: const {Abhilfe.loeschen},
      ),
  ];
}

/// Je Tabelle ein Befund für Abgleiche, Einlesevorgänge und Einträge im
/// Importverlauf, deren Konto es nicht gibt (auch 0).
List<Befund> _kontozeilenOhneKonto(Datenbestand b) {
  final vorhanden = {for (final k in b.konten) k.id};
  final jeTabelle = <String, List<Pruefkontoverweis>>{};
  for (final v in b.kontoverweise) {
    if (v.eigenes && _kontotabellen.contains(v.tabelle) && !vorhanden.contains(v.konto)) {
      jeTabelle.putIfAbsent(v.tabelle, () => []).add(v);
    }
  }
  return [
    for (final tabelle in _kontotabellen)
      if (jeTabelle[tabelle] case final zeilen?)
        Befund(
          art: Befundart.kontozeileOhneKonto,
          bezug: tabelle,
          zeilen: [
            for (final v in zeilen..sort((x, y) => x.id.compareTo(y.id))) _verweiszeile(v),
          ],
          abhilfen: const {Abhilfe.loeschen},
        ),
  ];
}

/// Je Konto ein Befund, wenn nur Anfangsstand oder nur Anfangsdatum gesetzt
/// ist. 0,00 € mit Datum ist ein vollständiger Anfangsstand.
List<Befund> _halbeAnfangsstaende(Datenbestand b) => [
      for (final k in _kontenNachPosition(b.konten))
        if ((k.anfangsstand == null) != (k.anfangsstandAm == null))
          Befund(
            art: Befundart.anfangsstandHalb,
            bezug: k.name,
            zeilen: [_kontozeile(k, datum: k.anfangsstandAm, betrag: k.anfangsstand)],
            abhilfen: const {Abhilfe.loeschen},
          ),
    ];

/// Buchungen, die ein eigenes Konto als Gegenkonto nennen, ohne Umbuchung zu
/// sein: Einnahmen und Erstattungen immer, Ausgaben, wenn das Gegenkonto kein
/// Sparkonto ist (eine Ausgabe auf ein Sparkonto ist eine Sparrate). Je
/// Gegenkonto und Typ ein Hinweis; ein fehlendes Gegenkonto meldet
/// [_kontoverweiseUnbekannt]. Eine Buchung mit ihrem eigenen Konto als
/// Gegenkonto zählt nicht: Zur Umbuchung gemacht, hätte sie keine Gegenseite.
List<Befund> _bewegungenAnEigeneKonten(Datenbestand b) {
  const typen = [_typAusgabe, _typEinnahme, _typErstattung];
  final konten = {for (final k in b.konten) k.id: k};
  final gruppen = <({int konto, String typ}), List<Pruefkontoverweis>>{};
  for (final v in b.kontoverweise) {
    if (v.eigenes || v.tabelle != Prueftabelle.buchungen) continue;
    if (v.konto == v.eigenesKonto) continue;
    final konto = konten[v.konto];
    final typ = v.typ;
    if (konto == null || typ == null || !typen.contains(typ)) continue;
    if (typ == _typAusgabe && istSparkonto(konto.art)) continue;
    gruppen.putIfAbsent((konto: v.konto, typ: typ), () => []).add(v);
  }
  final schluessel = gruppen.keys.toList()
    ..sort((x, y) {
      final nachKonto = _nachPosition(konten[x.konto]!, konten[y.konto]!);
      return nachKonto != 0 ? nachKonto : typen.indexOf(x.typ).compareTo(typen.indexOf(y.typ));
    });
  return [
    for (final s in schluessel)
      Befund(
        art: Befundart.bewegungAnEigenesKonto,
        bezug: konten[s.konto]!.name,
        buchungstyp: s.typ,
        zeilen: [for (final v in gruppen[s]!..sort(_verweisNachTag)) _verweiszeile(v)],
        // „Zuordnen“ heißt hier: die Buchung zur Umbuchung auf das Konto machen.
        abhilfen: const {Abhilfe.zuordnen},
      ),
  ];
}

/// Die Konten, die „Zuordnen …“ zu [befund] anbieten darf, nach
/// (position, id). Leer heißt: kein Knopf „Zuordnen …“.
///
/// Ein geschlossenes Konto kommt nur in Frage, wenn keine Zeile des Befunds
/// nach seiner Schließung liegt. Einer Vermögensposition bietet es dieselben
/// Konten an wie das Feld „Geführtes Konto“ – offen, keine Kreditkarte, mit
/// keiner anderen Position verknüpft –, und das nur, wenn der Befund genau
/// eine Position nennt.
List<Pruefkonto> zuordenbareKonten(Befund befund, Datenbestand bestand) {
  final zeilen = befund.zeilen;
  final grundmenge = [
    for (final k in _kontenNachPosition(bestand.konten))
      if (k.geschlossenAm == null ||
          !zeilen.any((z) => z.datum != null && z.datum!.isAfter(k.geschlossenAm!)))
        k,
  ];
  final offen = [
    for (final k in grundmenge)
      if (k.geschlossenAm == null) k,
  ];

  /// Der Verweis der Zeile [z] – nicht ihre eigene Kontospalte.
  Pruefkontoverweis? verweisVon(Befundzeile z) {
    for (final v in bestand.kontoverweise) {
      if (!v.eigenes && v.tabelle == z.tabelle && '${v.id}' == z.kennung) return v;
    }
    return null;
  }

  switch (befund.art) {
    case Befundart.bewegungOhneKonto:
      // Ein Konto, das die Bewegung als Gegenkonto nennt, kann nicht ihr
      // eigenes sein.
      final gegenkonten = {
        for (final z in zeilen)
          if (verweisVon(z) case final v? when _verweistAufKonto(v)) v.konto,
      };
      return [
        for (final k in grundmenge)
          if (!gegenkonten.contains(k.id)) k,
      ];
    case Befundart.kontoverweisUnbekannt:
      if (zeilen.isEmpty) return const [];
      switch (zeilen.first.tabelle) {
        case Prueftabelle.buchungen:
          Set<int> passend(Befundzeile z) {
            final v = verweisVon(z);
            final eigenes = v?.eigenesKonto;
            return switch (v?.typ) {
              _typUmbuchungAbgang || _typUmbuchungZugang => {
                  for (final k in grundmenge)
                    if (k.id != eigenes) k.id,
                },
              _typAusgabe => {
                  for (final k in grundmenge)
                    if (istSparkonto(k.art) && k.id != eigenes) k.id,
                },
              _ => const {},
            };
          }
          final erlaubt = zeilen.map(passend).reduce((a, c) => a.intersection(c));
          return [
            for (final k in grundmenge)
              if (erlaubt.contains(k.id)) k,
          ];
        case Prueftabelle.importzeilen:
          final eigene = {for (final z in zeilen) verweisVon(z)?.eigenesKonto};
          return [
            for (final k in offen)
              if (!eigene.contains(k.id)) k,
          ];
        case Prueftabelle.stichworte:
          // Dieselben Konten wie das Feld „Gegenkonto“ im Stichwortdialog.
          Set<int> passend(Befundzeile z) {
            final id = int.tryParse(z.kennung);
            if (bestand.stichwortziele[id] == Importziel.zahlungen.bezeichnung) return const {};
            final kategorie = bestand.traeger
                .where((t) => t.tabelle == Prueftabelle.stichworte && t.kennung == z.kennung)
                .firstOrNull
                ?.kategorie;
            if (kategorie == kategorieUmbuchung) return {for (final k in offen) k.id};
            if (bestand.kategorienAusgaben.contains(kategorie)) {
              return {
                for (final k in offen)
                  if (istSparkonto(k.art)) k.id,
              };
            }
            return const {};
          }
          final erlaubt = zeilen.map(passend).reduce((a, c) => a.intersection(c));
          return [
            for (final k in offen)
              if (erlaubt.contains(k.id)) k,
          ];
        case Prueftabelle.ausgaben || Prueftabelle.vertraege:
          // Ein Zielkonto ist ein Sparkonto, dessen Stand die App schon kennt.
          return [
            for (final k in offen)
              if (istSparkonto(k.art) && k.anfangsstand != null && k.anfangsstandAm != null) k,
          ];
        case Prueftabelle.vermoegenspositionen:
          // Ein Konto gehört zu genau einer Position: Mehrere Positionen auf
          // einmal bekämen alle dasselbe Konto – dann bleibt nur „Verweis
          // entfernen“.
          if (zeilen.length > 1) return const [];
          final nachId = {for (final k in bestand.konten) k.id: k};
          // Dieselbe Wahl wie das Feld „Geführtes Konto“ im Positionsdialog.
          final waehlbar = waehlbareKonten(
            [
              for (final k in bestand.konten)
                (
                  id: k.id,
                  art: k.art,
                  position: k.position,
                  geschlossenAm: k.geschlossenAm,
                  anfang: switch ((k.anfangsstand, k.anfangsstandAm)) {
                    (final stand?, final am?) => (stand: stand, am: nurDatum(am)),
                    _ => null,
                  },
                ),
            ],
            [
              for (final v in bestand.kontoverweise)
                if (!v.eigenes && v.tabelle == Prueftabelle.vermoegenspositionen)
                  (id: v.id, kontoId: v.konto),
            ],
            int.tryParse(zeilen.single.kennung),
          );
          return [for (final k in waehlbar) nachId[k.id]!];
      }
      return const [];
    case _:
      return const [];
  }
}

/// Einnahmen vor Ausgaben, Verträge vor Krediten – wie die App sie aufführt.
int _zuerst(bool a, bool b) => a == b ? 0 : (a ? -1 : 1);

List<Befund> _zahlungenOhneZiel(Datenbestand b) {
  final vertraege = b.vertraege.toSet();
  final kredite = b.kredite.toSet();
  final ohneVertrag = <String, List<Pruefzahlung>>{};
  final ohneKredit = <String, List<Pruefzahlung>>{};
  final unbekannt = <String, List<Pruefzahlung>>{};
  for (final z in b.zahlungen) {
    switch (z.kredit) {
      // Ein gleichnamiger Kredit rettet eine Vertragszahlung nicht – und umgekehrt.
      case false:
        if (!vertraege.contains(z.zuordnung)) ohneVertrag.putIfAbsent(z.zuordnung, () => []).add(z);
      case true:
        if (!kredite.contains(z.zuordnung)) ohneKredit.putIfAbsent(z.zuordnung, () => []).add(z);
      case null:
        unbekannt.putIfAbsent(z.zahlungsart, () => []).add(z);
    }
  }

  List<Befund> befunde(Befundart art, Map<String, List<Pruefzahlung>> gruppen, bool? kredit) => [
        for (final bezug in gruppen.keys.toList()..sort())
          Befund(
            art: art,
            bezug: bezug,
            kredit: kredit,
            zeilen: [
              for (final z in gruppen[bezug]!
                ..sort((x, y) {
                  final nachTag = x.datum.compareTo(y.datum);
                  return nachTag != 0 ? nachTag : x.id.compareTo(y.id);
                }))
                Befundzeile(
                  tabelle: Prueftabelle.zahlungen,
                  kennung: '${z.id}',
                  bezeichnung: z.zahlungsart,
                  datum: z.datum,
                  betrag: z.betrag,
                ),
            ],
            abhilfen: const {Abhilfe.zuordnen, Abhilfe.loeschen},
          ),
      ];

  return [
    ...befunde(Befundart.zahlungOhneVertrag, ohneVertrag, false),
    ...befunde(Befundart.zahlungOhneKredit, ohneKredit, true),
    ...befunde(Befundart.zahlungsartUnbekannt, unbekannt, null),
  ];
}

/// Nach Tag, bei gleichem Tag nach Kennung.
int _nachTag(Pruefbuchung x, Pruefbuchung y) {
  final nachTag = x.datum.compareTo(y.datum);
  return nachTag != 0 ? nachTag : x.id.compareTo(y.id);
}

Befundzeile _buchungszeile(Pruefbuchung p) => Befundzeile(
      tabelle: Prueftabelle.buchungen,
      kennung: '${p.id}',
      bezeichnung: p.beschreibung,
      datum: p.datum,
      betrag: p.betrag,
    );

/// Je unbekanntem Typtext ein Befund; ein leerer Typ ist ebenso unbekannt.
List<Befund> _unbekannteBuchungstypen(Datenbestand b) {
  final jeTyp = <String, List<Pruefbuchung>>{};
  for (final p in b.buchungen) {
    if (!p.bekannt) jeTyp.putIfAbsent(p.typ, () => []).add(p);
  }
  return [
    for (final typ in jeTyp.keys.toList()..sort())
      Befund(
        art: Befundart.buchungstypUnbekannt,
        bezug: typ,
        zeilen: [for (final p in jeTyp[typ]!..sort(_nachTag)) _buchungszeile(p)],
        abhilfen: const {},
      ),
  ];
}

/// Stichwörter, deren gemerkte Zuordnung ins Leere zeigt – je Bezug und Name
/// ein Befund. Ein gleichnamiger Kredit rettet einen Vertrag nicht und
/// umgekehrt; ohne Art zeigt die Zuordnung immer ins Leere.
List<Befund> _stichwoerterOhneZiel(Datenbestand b) {
  final vertraege = b.vertraege.toSet();
  final kredite = b.kredite.toSet();
  final ohneZiel = <({Stichwortbezug bezug, String name}), List<Befundzeile>>{};
  for (final s in b.stichwortzuordnungen) {
    final insLeere = switch (s.bezug) {
      Stichwortbezug.vertrag => !vertraege.contains(s.zuordnung),
      Stichwortbezug.kredit => !kredite.contains(s.zuordnung),
      Stichwortbezug.ohneArt => true,
    };
    if (!insLeere) continue;
    ohneZiel.putIfAbsent((bezug: s.bezug, name: s.zuordnung), () => []).add(Befundzeile(
          tabelle: Prueftabelle.stichworte,
          kennung: '${s.id}',
          bezeichnung: s.stichwort,
        ));
  }
  final schluessel = ohneZiel.keys.toList()
    ..sort((x, y) {
      final nachName = x.name.compareTo(y.name);
      return nachName != 0 ? nachName : x.bezug.index.compareTo(y.bezug.index);
    });
  return [
    for (final s in schluessel)
      Befund(
        art: Befundart.stichwortOhneZiel,
        bezug: s.name,
        kredit: switch (s.bezug) {
          Stichwortbezug.vertrag => false,
          Stichwortbezug.kredit => true,
          Stichwortbezug.ohneArt => null,
        },
        zeilen: ohneZiel[s]!,
        abhilfen: const {Abhilfe.loeschen},
      ),
  ];
}

/// Eine Kategorie „Umbuchung“ in einer Liste des Nutzers – genau in dieser
/// Schreibung; die Einnahmen vor den Ausgaben.
List<Befund> _umbuchungInListen(Datenbestand b) => [
      for (final (einnahmen, liste) in [
        (true, b.kategorienEinnahmen),
        (false, b.kategorienAusgaben),
      ])
        if (liste.contains(kategorieUmbuchung))
          Befund(
            art: Befundart.kategorieUmbuchungInListe,
            bezug: kategorieUmbuchung,
            einnahmen: einnahmen,
            zeilen: const [],
            abhilfen: const {},
          ),
    ];

/// Buchungen, die als Einnahme wirken, unter einer Kategorie, die nur die
/// Ausgaben führen – je Kategorie ein Angebot, sie als Erstattung zu führen.
List<Befund> _einnahmenUnterAusgaben(Datenbestand b) {
  // Eine Buchung mit Gegenkonto – vorhanden oder nicht – ist keine Erstattung
  // von außen; sie steht beim Hinweis zum eigenen Konto bzw. beim fehlenden
  // Verweis. Das eigene Konto als Gegenkonto zählt wie keines: Es steht bei
  // keinem Hinweis und ist kein Geld von einem anderen Konto.
  final mitGegenkonto = {
    for (final v in b.kontoverweise)
      if (v.tabelle == Prueftabelle.buchungen &&
          !v.eigenes &&
          _verweistAufKonto(v) &&
          v.konto != v.eigenesKonto)
        v.id,
  };
  final jeKategorie = <String, List<Pruefbuchung>>{};
  for (final p in b.buchungen) {
    if (mitGegenkonto.contains(p.id)) continue;
    if (p.einnahme &&
        b.kategorienAusgaben.contains(p.kategorie) &&
        !b.kategorienEinnahmen.contains(p.kategorie) &&
        p.kategorie != kategorieKreditraten &&
        p.kategorie != kategorieUmbuchung) {
      jeKategorie.putIfAbsent(p.kategorie, () => []).add(p);
    }
  }
  return [
    for (final kategorie in jeKategorie.keys.toList()..sort())
      Befund(
        art: Befundart.einnahmeUnterAusgaben,
        bezug: kategorie,
        zeilen: [for (final p in jeKategorie[kategorie]!..sort(_nachTag)) _buchungszeile(p)],
        abhilfen: const {Abhilfe.alsErstattung},
      ),
  ];
}

List<Befund> _fehlendeKategorien(Datenbestand b) {
  final fehlend = <({bool einnahmen, String kategorie}), List<Befundzeile>>{};
  final stichworte = <Kategorietraeger>[];
  Befundzeile zeile(Kategorietraeger t) =>
      Befundzeile(tabelle: t.tabelle, kennung: t.kennung, bezeichnung: t.bezeichnung);

  for (final t in b.traeger) {
    // Im Kontoimport und am Stichwort meint „Umbuchung“ immer die Umbuchung –
    // ob eine Liste den Namen führt, spielt dort keine Rolle.
    if ((t.tabelle == Prueftabelle.stichworte || t.tabelle == Prueftabelle.importzeilen) &&
        t.kategorie == kategorieUmbuchung) {
      continue;
    }
    final einnahme = t.einnahme;
    // „Kreditraten“ steht in keiner Liste, ist aber überall wählbar, wo es um
    // Ausgaben geht.
    final alsAusgabeBekannt =
        t.kategorie == kategorieKreditraten || b.kategorienAusgaben.contains(t.kategorie);
    final alsEinnahmeBekannt = b.kategorienEinnahmen.contains(t.kategorie);
    if (einnahme == null) {
      // Ein Stichwort gilt für Eingänge wie für Abbuchungen: Eine der beiden
      // Listen genügt.
      if (!alsAusgabeBekannt && !alsEinnahmeBekannt) stichworte.add(t);
    } else if (t.tabelle == Prueftabelle.importzeilen &&
        einnahme &&
        t.kategorie != kategorieKreditraten &&
        b.kategorienAusgaben.contains(t.kategorie) &&
        !alsEinnahmeBekannt) {
      // Ein Eingang unter einer Kategorie, die nur die Ausgaben führen, wird
      // beim Übernehmen eine Erstattung dieser Kategorie.
      continue;
    } else if ((t.tabelle == Prueftabelle.buchungen ||
            t.tabelle == Prueftabelle.buchungenVorher ||
            t.tabelle == Prueftabelle.budgets ||
            t.tabelle == Prueftabelle.budgetstaende) &&
        (alsAusgabeBekannt || alsEinnahmeBekannt)) {
      // Eine Buchung des Haushaltsbuchs darf die Kategorie der anderen Liste
      // tragen – etwa eine Erstattung, die als Eingang unter „Lebensmittel“
      // gebucht ist. Die Kategorie gibt es ja. Das Budget zeigt solche
      // Kategorien als eigene Zeile und lässt dort ein Budget setzen.
      continue;
    } else if (einnahme ? !alsEinnahmeBekannt : !alsAusgabeBekannt) {
      fehlend
          .putIfAbsent((einnahmen: einnahme, kategorie: t.kategorie), () => [])
          .add(zeile(t));
    }
  }
  // Ein Stichwort gehört zu genau einem Befund – zu dem der Liste, auf die
  // „Ersetzen …“ es auch umhängt –, nicht etwa zu dem einer Erstattung, die
  // dieselbe Kategorie als Einnahme trägt.
  for (final s in stichworte) {
    final schluessel = (
      einnahmen: stichworteOhneListeBeiEinnahmen(s.kategorie),
      kategorie: s.kategorie,
    );
    fehlend.putIfAbsent(schluessel, () => []).add(zeile(s));
  }

  final schluessel = fehlend.keys.toList()
    ..sort((x, y) {
      final nachName = x.kategorie.compareTo(y.kategorie);
      return nachName != 0 ? nachName : _zuerst(x.einnahmen, y.einnahmen);
    });
  return [
    for (final s in schluessel)
      Befund(
        art: Befundart.kategorieFehlt,
        bezug: s.kategorie,
        einnahmen: s.einnahmen,
        zeilen: fehlend[s]!,
        // Löschen träfe Posten, Verträge und Buchungen – das bietet die
        // Prüfung nicht an. „Umbuchung“ lässt sich nicht wieder anlegen: Der
        // Name ist fest vergeben.
        abhilfen: s.kategorie == kategorieUmbuchung
            ? const {Abhilfe.zuordnen}
            : const {Abhilfe.wiederAnlegen, Abhilfe.zuordnen},
      ),
  ];
}

List<Befund> _handwahlenOhneZiel(Datenbestand b) {
  final vertraege = b.vertraege.toSet();
  final kredite = b.kredite.toSet();
  final ohneZiel = <({bool kredit, String name}), List<Befundzeile>>{};
  for (final h in b.handwahlen) {
    if ((h.kredit ? kredite : vertraege).contains(h.zuordnung)) continue;
    ohneZiel.putIfAbsent((kredit: h.kredit, name: h.zuordnung), () => []).add(Befundzeile(
          tabelle: Prueftabelle.importzeilen,
          kennung: '${h.id}',
          bezeichnung: h.text,
          datum: h.buchungstag,
          betrag: h.betrag,
        ));
  }
  final schluessel = ohneZiel.keys.toList()
    ..sort((x, y) {
      final nachName = x.name.compareTo(y.name);
      return nachName != 0 ? nachName : _zuerst(!x.kredit, !y.kredit);
    });
  return [
    for (final s in schluessel)
      Befund(
        art: Befundart.handwahlOhneZiel,
        bezug: s.name,
        kredit: s.kredit,
        zeilen: ohneZiel[s]!,
        abhilfen: const {Abhilfe.loeschen},
      ),
  ];
}

List<Befund> _unterzeilen(Datenbestand b) {
  final jeTabelle = <String, Map<int, Befundzeile>>{};
  for (final v in b.verwaist) {
    // Eine Zeile zählt einmal, auch wenn mehrere ihrer Verweise ins Leere gehen.
    jeTabelle.putIfAbsent(v.tabelle, () => {}).putIfAbsent(
          v.id,
          () => Befundzeile(tabelle: v.tabelle, kennung: '${v.id}', bezeichnung: v.haupttabelle),
        );
  }
  return [
    for (final tabelle in jeTabelle.keys.toList()..sort())
      Befund(
        art: Befundart.unterzeileOhneHaupteintrag,
        bezug: tabelle,
        zeilen: jeTabelle[tabelle]!.values.toList(),
        abhilfen: const {Abhilfe.loeschen},
      ),
  ];
}

/// Doppelte Namen meldet die Prüfung nur: Zahlungen hängen am Namen, die App
/// kann die gleichnamigen Einträge deshalb nicht sauber trennen.
List<Befund> _doppelteNamen(List<String> namen, {required bool kredit}) {
  final anzahl = <String, int>{};
  for (final name in namen) {
    anzahl[name] = (anzahl[name] ?? 0) + 1;
  }
  final tabelle = kredit ? Prueftabelle.kredite : Prueftabelle.vertraege;
  return [
    for (final name in anzahl.keys.toList()..sort())
      if (anzahl[name]! > 1)
        Befund(
          art: Befundart.nameDoppelt,
          bezug: name,
          kredit: kredit,
          zeilen: [
            for (var i = 0; i < anzahl[name]!; i++)
              Befundzeile(tabelle: tabelle, kennung: name, bezeichnung: name),
          ],
          abhilfen: const {},
        ),
  ];
}

List<Befund> _fehlendeFesteKategorien(Datenbestand b) {
  final fehlend = [
    for (final k in festeKategorienEinnahmen)
      if (!b.kategorienEinnahmen.contains(k)) (einnahmen: true, kategorie: k),
    for (final k in festeKategorienAusgaben)
      if (!b.kategorienAusgaben.contains(k)) (einnahmen: false, kategorie: k),
  ]..sort((x, y) {
      final nachName = x.kategorie.compareTo(y.kategorie);
      return nachName != 0 ? nachName : _zuerst(x.einnahmen, y.einnahmen);
    });
  return [
    for (final f in fehlend)
      Befund(
        art: Befundart.festeKategorieFehlt,
        bezug: f.kategorie,
        einnahmen: f.einnahmen,
        zeilen: const [],
        abhilfen: const {Abhilfe.wiederAnlegen},
      ),
  ];
}

/// Früher geteilte Einträge, die sich zusammenführen lassen – Einnahmen vor
/// Ausgaben, dann nach Bezeichnung.
///
/// Eine Kette bilden nur Ausgaben mit demselben Zielkonto (oder alle ohne),
/// genau wie beim Zusammenführen selbst: Das Zielkonto gilt für den ganzen
/// Verlauf, und eine Kette mit verschiedenen Zielkonten lehnte es ab.
List<Befund> _geteiltePosten(Datenbestand b) {
  final befunde = <Befund>[];
  for (final tabelle in const [Prueftabelle.einnahmen, Prueftabelle.ausgaben]) {
    final jeZielkonto = <int?, List<Pruefposten>>{};
    for (final p in b.posten) {
      if (p.tabelle != tabelle) continue;
      // Einnahmen haben nie ein Zielkonto; ihre ids zählen nicht als Ausgaben.
      final ziel = tabelle == Prueftabelle.ausgaben ? b.zielkontenAusgaben[p.id] : null;
      (jeZielkonto[ziel] ??= []).add(p);
    }
    // Über alle Zielkonten hinweg sortiert, damit die Befunde so stehen wie
    // ohne Zielkonten.
    final ketten = [
      for (final gruppe in jeZielkonto.values) ...zusammenfuehrbareKetten(gruppe),
    ]..sort((x, y) {
        final nachName = x.first.bezeichnung.compareTo(y.first.bezeichnung);
        return nachName != 0 ? nachName : x.first.id.compareTo(y.first.id);
      });
    for (final kette in ketten) {
      befunde.add(Befund(
        art: Befundart.postenGeteilt,
        bezug: kette.first.bezeichnung,
        einnahmen: tabelle == Prueftabelle.einnahmen,
        // Jedes weitere Glied wird eine Betragsänderung; die eigenen aller
        // Glieder kommen dazu.
        staende: kette.length - 1 + kette.fold(0, (summe, g) => summe + g.staende),
        zeilen: [
          for (final g in kette)
            Befundzeile(
              tabelle: g.tabelle,
              kennung: '${g.id}',
              bezeichnung: g.bezeichnung,
              datum: g.beginn,
              betrag: g.betrag,
            ),
        ],
        abhilfen: const {Abhilfe.zusammenfuehren},
      ));
    }
  }
  return befunde;
}
