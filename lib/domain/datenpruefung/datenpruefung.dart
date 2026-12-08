import '../budget/budget.dart' show kategorieKreditraten;
import '../posten/zusammenfuehren.dart';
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
}

/// Was „Daten prüfen“ finden kann – in der Reihenfolge, in der es gemeldet wird.
enum Befundart {
  /// SQLite meldet Schäden an der Datei selbst.
  dateiBeschaedigt,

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
  /// Zahlungen einem vorhandenen Vertrag oder Kredit geben bzw. eine
  /// Kategorie durch eine vorhandene ersetzen.
  zuordnen,

  /// Die betroffenen Zeilen löschen; bei einer Handwahl nur die Wahl, bei
  /// einem Stichwort nur der gemerkte Vertrag oder Kredit.
  loeschen,

  /// Die fehlende Kategorie wieder in ihre Liste aufnehmen.
  wiederAnlegen,

  /// Früher geteilte Einträge zu einem Eintrag mit Betragsverlauf zusammenführen.
  zusammenfuehren,

  /// Buchungen vom Typ „Einnahme“ auf den Typ „Erstattung“ umstellen.
  alsErstattung,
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
  /// geteilten Einträgen Beginn und Betrag des Eintrags.
  final DateTime? datum;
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
  });

  final Befundart art;

  /// Der Name, der ins Leere zeigt: Vertrag, Kredit, Kategorie oder
  /// Zahlungsart; bei Zeilen ohne Haupteintrag die Tabelle der Zeilen, bei
  /// geteilten Einträgen ihre Bezeichnung.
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
      ..._zahlungenOhneZiel(b),
      ..._unbekannteBuchungstypen(b),
      ..._fehlendeKategorien(b),
      ..._handwahlenOhneZiel(b),
      ..._stichwoerterOhneZiel(b),
      ..._unterzeilen(b),
      ..._doppelteNamen(b.vertraege, kredit: false),
      ..._doppelteNamen(b.kredite, kredit: true),
      ..._fehlendeFesteKategorien(b),
      ..._umbuchungInListen(b),
      ..._einnahmenUnterAusgaben(b),
      ..._geteiltePosten(b),
    ];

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
  final jeKategorie = <String, List<Pruefbuchung>>{};
  for (final p in b.buchungen) {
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
List<Befund> _geteiltePosten(Datenbestand b) {
  final befunde = <Befund>[];
  for (final tabelle in const [Prueftabelle.einnahmen, Prueftabelle.ausgaben]) {
    final ketten = zusammenfuehrbareKetten([
      for (final p in b.posten)
        if (p.tabelle == tabelle) p,
    ])
      ..sort((x, y) {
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
