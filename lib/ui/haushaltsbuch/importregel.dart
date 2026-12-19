import '../../core/format.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
import '../../data/kredite_repository.dart';
import '../../data/vertraege_repository.dart';
import '../../domain/kontoimport/kontoimport.dart';
import '../../domain/kontoimport/zuordnung_konten.dart';
import 'kontoimport_anbieter.dart';

export '../../domain/kontoimport/zuordnung_konten.dart' show Kategoriegrund;

/// Die Einnahmen-Kategorie, unter die ein Eingang vom Vertragspartner fällt.
/// Steht nur in dieser Datei.
const kategorieSonstiges = 'Sonstiges';

/// Was der Kontoimport aus einer Importzeile macht.
class Importregel {
  const Importregel({
    required this.kategorie,
    required this.ziel,
    required this.typ,
    required this.grund,
    required this.vertragspartner,
    required this.status,
  });

  /// Die geltende Kategorie; `null` heißt „zuordnen“.
  final String? kategorie;

  /// Das geltende Ziel.
  final Importziel ziel;

  /// Der Buchungstyp beim Ziel „Haushaltsbuch“ – immer eine der Konstanten
  /// `buchungstypAusgabe`, `buchungstypEinnahme`, `buchungstypErstattung`,
  /// `buchungstypUmbuchungAbgang`, `buchungstypUmbuchungZugang`; `null` beim
  /// Ziel „Zahlungen“ und ohne Kategorie.
  final String? typ;

  /// Gesetzt (nicht [Kategoriegrund.keiner]) nur, wenn [kategorie] `null`
  /// ist und ein Stichwort passt oder von Hand „Kreditraten“ gewählt ist.
  final Kategoriegrund grund;

  /// Die Kategorie „Sonstiges“ kommt aus der Regel für ein Guthaben vom
  /// Vertragspartner, nicht von Hand und nicht unmittelbar vom Stichwort.
  final bool vertragspartner;

  /// Status in der App (Spalte „Status“, Kennzahlen, Band, Dashboard).
  final Importstatus status;

  /// Die Zeile wird eine Umbuchung (Abgang oder Zugang).
  bool get umbuchung => kategorie == buchungskategorieUmbuchung;
}

/// Bestimmt Kategorie, Ziel, Typ und Status einer Importzeile.
///
/// [umsatz] trägt Betrag (Eingang: `betrag > 0`), Text, Buchungstag und die
/// Handwahl der Zeile (`kategorieManuell`, '' = keine; `zielManuell`, `null`
/// = keine). Der Importdialog übergibt seine aktuelle Auswahl auf demselben
/// Weg. [stichwort] ist das erste passende Stichwort oder `null`.
/// [bereitsErfasst] kommt aus `Kontoimport.berechne` (Tag + Absolutbetrag).
/// [einnahmen] und [ausgaben] sind die Listen `Listen.kategorienEinnahmen`
/// und `Listen.kategorienAusgaben`.
Importregel importregel({
  required Umsatz umsatz,
  required StichwortZeile? stichwort,
  required bool bereitsErfasst,
  required List<String> einnahmen,
  required List<String> ausgaben,
}) {
  final eingang = umsatz.betrag > 0;
  final vonHand = umsatz.kategorieManuell;
  final zielVonHand = umsatz.zielManuell;
  final s = stichwort == null ? null : stichwortAus(stichwort);
  final roh = vonHand.isNotEmpty ? vonHand : s?.kategorie;

  String? kategorie;
  Importziel ziel;
  String? typ;
  var grund = Kategoriegrund.keiner;
  var vertragspartner = false;

  if (roh == buchungskategorieUmbuchung) {
    // „Umbuchung“ bedeutet hier immer die Umbuchung – auch wenn eine Liste den
    // Namen noch als Kategorie führt.
    kategorie = buchungskategorieUmbuchung;
    ziel = Importziel.haushaltsbuch;
    typ = eingang ? buchungstypUmbuchungZugang : buchungstypUmbuchungAbgang;
  } else if (!eingang) {
    kategorie = roh;
    ziel = zielVonHand ??
        s?.ziel ??
        (roh == buchungskategorieKreditraten ? Importziel.zahlungen : Importziel.haushaltsbuch);
    if (ziel == Importziel.haushaltsbuch && kategorie != null) typ = buchungstypAusgabe;
  } else if (zielVonHand == Importziel.zahlungen) {
    // Nur von Hand wird ein Eingang eine Zahlung – so bleibt eine gespeicherte
    // Wahl, wie sie war.
    kategorie = roh;
    ziel = Importziel.zahlungen;
  } else {
    // Von selbst geht ein Eingang immer ins Haushaltsbuch.
    ziel = Importziel.haushaltsbuch;
    if (vonHand.isNotEmpty) {
      if (vonHand == buchungskategorieKreditraten) {
        grund = Kategoriegrund.kreditratenHandwahl;
      } else {
        kategorie = vonHand;
      }
    } else if (s != null) {
      if (s.kategorie == buchungskategorieKreditraten) {
        grund = Kategoriegrund.kreditratenStichwort;
      } else if (s.ziel == Importziel.zahlungen) {
        // Ein Guthaben vom Versorger oder Versicherer ist eine Einnahme, keine
        // Erstattung der Abschläge.
        if (einnahmen.contains(kategorieSonstiges)) {
          kategorie = kategorieSonstiges;
          vertragspartner = true;
        } else {
          grund = Kategoriegrund.sonstigesFehlt;
        }
      } else {
        kategorie = s.kategorie;
      }
    }
    if (kategorie != null) {
      typ = !einnahmen.contains(kategorie) && ausgaben.contains(kategorie)
          ? buchungstypErstattung
          : buchungstypEinnahme;
    }
  }

  final Importstatus status;
  if (bereitsErfasst) {
    status = Importstatus.bereitsErfasst;
  } else if (kategorie == null) {
    status = Importstatus.kategorieFehlt;
  } else {
    status = ziel == Importziel.zahlungen
        ? Importstatus.neuZahlungen
        : Importstatus.neuHaushaltsbuch;
  }
  return Importregel(
    kategorie: kategorie,
    ziel: ziel,
    typ: typ,
    grund: grund,
    vertragspartner: vertragspartner,
    status: status,
  );
}

/// Das erste Stichwort, das auf den [text] passt – dasselbe wie bei der
/// Einordnung über alle Konten (nach Position, dann id; ein Stichwort für
/// genau einen Banktext passt nur auf diesen Text). Bei gleichem Rang gilt das
/// frühere in der Liste.
StichwortZeile? passendesStichwort(String text, List<StichwortZeile> stichworte) {
  final kerne = [for (final s in stichworte) stichwortkernAus(s)];
  final treffer = erstesStichwort(text, kerne);
  // Die Stelle in der Liste, nicht die id: Bei gleichem Rang gewinnt das
  // frühere, und das gleiche frühere Element ist der Treffer selbst.
  return treffer == null ? null : stichworte[kerne.indexOf(treffer)];
}

/// So rechnet die Einordnung mit einem gespeicherten Stichwort. Einzige
/// Übersetzung von [StichwortZeile] in [Stichwortkern].
Stichwortkern stichwortkernAus(StichwortZeile s) => (
      id: s.id,
      position: s.position,
      stichwort: s.stichwort,
      kategorie: s.kategorie,
      ziel: Importziel.von(s.ziel) ?? Importziel.haushaltsbuch,
      vertrag: s.zahlungsart == zahlungsartVertrag ? s.zuordnung : null,
      kredit: s.zahlungsart == zahlungsartKreditrate || s.zahlungsart == zahlungsartSondertilgung,
      gegenkontoId: s.gegenkontoId,
      nurText: s.nurText ?? false,
      keinUebertrag: s.keinUebertrag ?? false,
    );

/// Woher die Zuordnung einer Zahlung kommt (zweite Zeile der Spalte „Ziel“).
enum Zuordnungsherkunft { handwahl, stichwort, vorschlag }

/// Warum die am Stichwort gemerkte Zuordnung nicht gilt.
enum Stichwortmangel {
  /// Der Vertrag besteht, endete aber vor dem Buchungstag.
  beendet,

  /// Einen Vertrag bzw. Kredit dieses Namens gibt es nicht, oder die Art ist
  /// weder Vertrag noch Kreditrate („zeigt ins Leere“).
  fehlt,
}

typedef Zuordnungsergebnis = ({
  Zahlungszuordnung? zuordnung,
  Zuordnungsherkunft? herkunft, // null genau dann, wenn zuordnung null ist
  Stichwortmangel? mangel, // nur gesetzt, wenn keine gültige Handwahl gilt
});

/// Bestimmt den Vertrag oder Kredit einer Zahlung: Handwahl der Zeile vor
/// Stichwort vor Vorschlag. [handwahlZahlungsart] und [handwahlName] sind
/// die Spalten `importzeilen.zahlungsart`/`zuordnung` ('' = keine Handwahl);
/// der Dialog übergibt '', um die automatische Zuordnung zu erhalten. [ziel]
/// ist `Importregel.ziel`. [ziele] sind die Verträge (mit `endetAm`) und
/// Kredite (ohne Ende).
Zuordnungsergebnis zahlungszuordnung({
  required Umsatz umsatz,
  required StichwortZeile? stichwort,
  required Importziel ziel,
  required String handwahlZahlungsart,
  required String handwahlName,
  required List<Zahlungsziel> ziele,
}) {
  if (ziel != Importziel.zahlungen) return (zuordnung: null, herkunft: null, mangel: null);

  if (handwahlName.isNotEmpty) {
    // Eine Sondertilgung gehört zum Kredit. Der Vertrag oder Kredit kann
    // inzwischen umbenannt oder gelöscht sein; dann gilt die Wahl nicht.
    final kredit = handwahlZahlungsart != zahlungsartVertrag;
    if (ziele.any((z) => z.name == handwahlName && z.kredit == kredit)) {
      return (
        zuordnung: (zahlungsart: handwahlZahlungsart, name: handwahlName),
        herkunft: Zuordnungsherkunft.handwahl,
        mangel: null,
      );
    }
  }

  Stichwortmangel? mangel;
  final gemerkt = stichwort?.zuordnung ?? '';
  // Ein Eingang liest die gemerkte Zuordnung nie.
  if (umsatz.betrag <= 0 && gemerkt.isNotEmpty) {
    final tag = umsatz.buchungstag;
    Zahlungsziel? eintrag;
    switch (stichwort!.zahlungsart) {
      case zahlungsartVertrag:
        final vertraege = [
          for (final z in ziele)
            if (!z.kredit && z.name == gemerkt) z,
        ];
        // Ein Vertrag, der am Buchungstag endet, gilt an diesem Tag noch.
        for (final v in vertraege) {
          if (!(v.endetAm?.isBefore(tag) ?? false)) eintrag = v;
        }
        if (eintrag == null) {
          mangel = vertraege.isEmpty ? Stichwortmangel.fehlt : Stichwortmangel.beendet;
        }
      case zahlungsartKreditrate:
        for (final k in ziele) {
          if (k.kredit && k.name == gemerkt) eintrag = k;
        }
        if (eintrag == null) mangel = Stichwortmangel.fehlt;
      default:
        // Ohne gültige Art zeigt die Zuordnung ins Leere.
        mangel = Stichwortmangel.fehlt;
    }
    if (eintrag != null) {
      return (
        zuordnung: (zahlungsart: zahlungsartFuer(eintrag), name: eintrag.name),
        herkunft: Zuordnungsherkunft.stichwort,
        mangel: null,
      );
    }
  }

  final vorschlag = zuordnungsvorschlag(umsatz.text, ziele, buchungstag: umsatz.buchungstag);
  if (vorschlag == null) return (zuordnung: null, herkunft: null, mangel: mangel);
  return (
    zuordnung: (zahlungsart: zahlungsartFuer(vorschlag), name: vorschlag.name),
    herkunft: Zuordnungsherkunft.vorschlag,
    mangel: mangel,
  );
}

/// Die Regel für Importzeilen, mit der die Einordnung über alle Konten eine
/// Zeile ohne Übertrag einordnet: [importregel] und der Vertrag oder Kredit aus
/// [zahlungszuordnung] – diesen nur bei einer Abbuchung. Die Parameter sind die
/// der beiden Funktionen; die Handwahl der Zeile ist '', wenn keine gilt.
Grundregel grundregelFuer({
  required Umsatz umsatz,
  required StichwortZeile? stichwort,
  required bool bereitsErfasst,
  required List<String> einnahmen,
  required List<String> ausgaben,
  required List<Zahlungsziel> ziele,
  String handwahlZahlungsart = '',
  String handwahlName = '',
}) {
  final regel = importregel(
    umsatz: umsatz,
    stichwort: stichwort,
    bereitsErfasst: bereitsErfasst,
    einnahmen: einnahmen,
    ausgaben: ausgaben,
  );
  final zuordnung = zahlungszuordnung(
    umsatz: umsatz,
    stichwort: stichwort,
    ziel: regel.ziel,
    handwahlZahlungsart: handwahlZahlungsart,
    handwahlName: handwahlName,
    ziele: ziele,
  );
  return (
    status: regel.status,
    typ: regel.typ,
    kategorie: regel.kategorie,
    ziel: regel.ziel,
    grund: regel.grund,
    vertragspartner: regel.vertragspartner,
    vertrag: umsatz.betrag < 0 ? zuordnung.zuordnung?.name : null,
  );
}

/// Der Satz unter den Auswahlfeldern des Importdialogs. Jeder Fall hat
/// einen Satz.
String vorschausatz({
  required Importregel regel,
  required Umsatz umsatz,
  required Zahlungszuordnung? zuordnung,
}) {
  final kategorie = regel.kategorie;
  if (kategorie == null) return 'Zum Übernehmen fehlt noch die Kategorie.';

  final String wie;
  var danach = '';
  if (regel.ziel == Importziel.zahlungen) {
    if (zuordnung == null) return 'Zum Übernehmen fehlt noch der Vertrag oder Kredit.';
    wie = switch (zuordnung.zahlungsart) {
      zahlungsartVertrag => 'als Zahlung auf den Vertrag „${zuordnung.name}“',
      zahlungsartSondertilgung => 'als Sondertilgung auf den Kredit „${zuordnung.name}“',
      _ => 'als Kreditrate auf den Kredit „${zuordnung.name}“',
    };
  } else {
    final typ = regel.typ!;
    switch (buchungswirkung(typ)) {
      case Buchungswirkung.einnahme:
        wie = 'als Einnahme unter „$kategorie“ ins Haushaltsbuch';
        if (regel.vertragspartner) {
          danach = ' – ein Guthaben vom Vertragspartner zählt als Einnahme';
        }
      case Buchungswirkung.ausgabe:
        wie = 'als Ausgabe unter „$kategorie“ ins Haushaltsbuch';
      case Buchungswirkung.erstattung:
        wie = 'als Erstattung unter „$kategorie“ ins Haushaltsbuch';
        danach = ' und mindert die Ausgaben dieser Kategorie im ${monatLang(umsatz.buchungstag)}';
      case Buchungswirkung.neutral:
        wie = 'als $typ ins Haushaltsbuch';
        danach = ' und zählt weder als Einnahme noch als Ausgabe';
      case Buchungswirkung.unbekannt:
        wie = 'als $typ unter „$kategorie“ ins Haushaltsbuch';
    }
  }
  return regel.status == Importstatus.bereitsErfasst
      ? 'Mit „Trotzdem übernehmen“ wird sie $wie gebucht$danach.'
      : regel.ziel == Importziel.zahlungen
          ? 'Wird $wie gebucht$danach.'
          : 'Wird $wie übernommen$danach.';
}
