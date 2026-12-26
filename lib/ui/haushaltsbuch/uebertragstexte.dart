/// Die Sätze zu Überträgen zwischen den eigenen Konten im Kontoimport: in der
/// Importliste, im Dialog „Importierte Buchung“, im Sammeldialog „Überträge
/// prüfen“ und bei den Stichwörtern. Jeder Wortlaut steht nur hier; Titel und
/// Sätze der Stichwort- und Vertragskästchen stehen in kaestchentexte.dart.
///
/// Beträge, Tage und Anzahlen kommen über die Formatierer der App, Kontonamen
/// aus der Lage, Stichwörter so, wie der Nutzer sie liest (ohne Masken).
library;

import 'package:intl/intl.dart';

import '../../core/format.dart';
import '../../data/buchungen_repository.dart'
    show
        Buchungswirkung,
        buchungskategorieUmbuchung,
        buchungstypErstattung,
        buchungstypUmbuchungAbgang,
        buchungstypUmbuchungZugang,
        buchungswirkung;
import '../../data/db/datenbank.dart' show StichwortZeile;
import '../../data/vertraege_repository.dart' show zahlungsartVertrag;
import '../../domain/kontoimport/kontoimport.dart' show Importziel;
import '../../domain/kontoimport/uebertragswahl.dart';
import '../../domain/kontoimport/zuordnung_konten.dart';
import '../steuer/beleg_aus_zahlung.dart' show belegGeloestText;
import '../steuer/steuer_anbieter.dart' show Belegquellen, Buchungsquelle;

// ---------------------------------------------------------------------------
// Importliste
// ---------------------------------------------------------------------------

/// Die zweite Zeile der Kategoriespalte, wenn die Einordnung nach dem anderen
/// Konto fragt.
String kurzgrund(Zuordnung z) => switch (z.uebertragsgrund) {
      Uebertragsgrund.abgangAufSparkonto => 'Sparrate oder umgeschichtet?',
      Uebertragsgrund.zugangOhneBeleg => 'Eigenes Konto oder Einnahme?',
      Uebertragsgrund.zugangNenntAnderesKonto => 'Erstattung oder Umbuchung?',
      Uebertragsgrund.vertragZahltAufAnderesKonto => 'Einnahme oder Umbuchung?',
      Uebertragsgrund.abgangMitZugangsstichwort ||
      Uebertragsgrund.ausgabeAufNichtSparkonto =>
        'Stichwort passt nicht',
      Uebertragsgrund.zugangAufSammelkonto => z.basis.typ == buchungstypErstattung
          ? 'Erstattung oder Umbuchung?'
          : 'Einnahme oder Umbuchung?',
      Uebertragsgrund.stichwortEinerSparrate => 'Erstattung oder Umbuchung?',
      null => 'kein Stichwort passt',
    };

/// Die zweite Zeile einer still eingeordneten Zeile ohne Stichwort: das Konto,
/// von dem bzw. auf das das Geld ging.
String kurzgrundUebertragMit(Uebertragslage lage, Zuordnung z) =>
    'Übertrag mit „${_name(lage, z.gegenkontoId!)}“';

/// Die zweite Zeile einer Zeile, an der „Kein Übertrag“ gespeichert ist und
/// die ihr Stichwort [stichwort] trotzdem als Umbuchung bucht. Das Neue steht
/// vorn: Ein langer Text endet in der schmalen Spalte mit „…“.
String kurzgrundTrotzKeinUebertrag(String stichwort) =>
    'trotz „Kein Übertrag“: Stichwort „$stichwort“';

/// Der Chip der Statusspalte an einer zurückgehaltenen Zeile.
String statuszeilentext(Statuszeile s) => switch (s) {
      Statuszeile.moeglicherUebertrag || Statuszeile.gleichesStichwort => 'Übertrag? – prüfen',
      Statuszeile.gleicherUmsatz => 'doppelt? – prüfen',
      Statuszeile.wieFrueher => 'wie früher? – prüfen',
    };

/// Der ganze Satz zum Chip der Statusspalte. Wirft [ArgumentError] an einer
/// Zeile, die nicht zurückgehalten ist und keinen gleichen Umsatz hat.
String statuszeilentooltip(Uebertragslage lage, Zuordnung z) {
  switch (statuszeile(z)) {
    case Statuszeile.moeglicherUebertrag:
      final zuteilung = z.zuteilung!;
      if (zuteilung.mehrdeutig) return 'Mehrere Umsätze auf deinen Konten passen';
      final c = _name(lage, _bewegung(lage, zuteilung.kandidat!).konto);
      return _zugang(lage, z)
          ? 'Vermutlich ein Übertrag von „$c“'
          : 'Vermutlich ein Übertrag auf „$c“';
    case Statuszeile.gleichesStichwort:
      return 'Ein Umsatz mit demselben Stichwort ist vermutlich ein Übertrag.';
    case Statuszeile.gleicherUmsatz:
      final konto = _name(lage, _bewegung(lage, z.gleicherUmsatz.first).konto);
      return 'Gleicher Umsatz auf „$konto“ – hast du ihn dort schon eingetragen?';
    case Statuszeile.wieFrueher:
      final g = _name(lage, z.gegenkontoWieFrueher!);
      return _zugang(lage, z)
          ? 'Diesen Umsatz hast du früher als Umbuchung von „$g“ gebucht.'
          : 'Diesen Umsatz hast du früher als Umbuchung auf „$g“ gebucht.';
    case null:
      throw ArgumentError.value(z.halt, 'z.halt', 'Die Zeile ist nicht zurückgehalten.');
  }
}

/// Das Band über der Importliste zu den zurückgehaltenen Zeilen.
String uebertraegeBand(int zeilen) => zeilen == 1
    ? '1 eingelesener Umsatz ist vermutlich ein Übertrag zwischen deinen Konten. Bis du ihn '
        'prüfst, fehlt er im Haushaltsbuch, Kontostände stimmen nicht, und sein Gegenstück auf '
        'dem anderen Konto zählt vielleicht als Ausgabe.'
    : '${ganzzahlText(zeilen)} eingelesene Umsätze sind vermutlich Überträge zwischen deinen '
        'Konten. Bis du sie prüfst, fehlen sie im Haushaltsbuch, Kontostände stimmen nicht, und '
        'ihr Gegenstück auf dem anderen Konto zählt vielleicht als Ausgabe.';

/// Das Band über der Importliste zu Zeilen mit gleichem Umsatz auf einem
/// anderen Konto.
String gleicherUmsatzBand(int zeilen) => zeilen == 1
    ? '1 neue Buchung gleicht einem Eintrag auf einem anderen Konto. Öffne sie vor dem '
        'Übernehmen.'
    : '${ganzzahlText(zeilen)} neue Buchungen gleichen einem Eintrag auf einem anderen Konto. '
        'Öffne sie vor dem Übernehmen.';

const uebertraegePruefenTitel = 'Überträge prüfen';

// ---------------------------------------------------------------------------
// Zeilendialog
// ---------------------------------------------------------------------------

/// Das Band im Zustand „Kategorie fehlt“, wenn die Einordnung nach dem anderen
/// Konto fragt; null, wenn das bisherige Band ohne Konten gilt.
String? grundband(Uebertragslage lage, Zuordnung z) {
  final zusatz = zusatzEigenesKonto(lage, z)
      ? 'Ist es Geld von einem deiner Konten, wähle „Umbuchung“ und darunter das Konto.'
      : null;
  final grund = z.uebertragsgrund;
  if (grund == null) return zusatz;
  final satz = _bandsatz(lage, z, grund);
  return zusatz == null ? satz : '$satz $zusatz';
}

String _bandsatz(Uebertragslage lage, Zuordnung z, Uebertragsgrund grund) {
  String h() => _name(lage, stichwortKonto(lage, z.stichwort)!);
  String s() => anzeigetext(z.stichwort!.stichwort);
  String k() => _name(lage, _zeile(lage, z.zeileId).kontoId);
  return switch (grund) {
    Uebertragsgrund.abgangAufSparkonto => 'Auf „${_name(lage, z.gegenkontoId!)}“ ist das Geld '
        'angekommen. War es eine Sparrate (zählt als Ausgabe) oder nur umgeschichtet?',
    Uebertragsgrund.zugangOhneBeleg =>
      'Kam das Geld von einem deiner Konten oder ist es eine Einnahme wie Zinsen?',
    Uebertragsgrund.zugangNenntAnderesKonto =>
      'Rücklastschrift (Erstattung) oder Geld von „${h()}“ (Umbuchung)?',
    Uebertragsgrund.vertragZahltAufAnderesKonto => 'Der Vertrag „${z.stichwort!.vertrag}“ zahlt '
        'auf „${h()}“. Ist dieser Eingang Geld von „${h()}“ (Umbuchung) oder eine Einnahme?',
    Uebertragsgrund.abgangMitZugangsstichwort => 'Das Stichwort „${s()}“ ist für Geld, das auf '
        '„${k()}“ eingeht – hier geht Geld ab. Bitte wähle eine Kategorie.',
    Uebertragsgrund.ausgabeAufNichtSparkonto => 'Das Stichwort „${s()}“ nennt dein Konto '
        '„${h()}“. Geld auf eigene Konten ist eine Umbuchung; nur eine Sparrate auf ein '
        'Sparkonto bleibt Ausgabe. Bitte wähle eine Kategorie.',
    Uebertragsgrund.zugangAufSammelkonto => 'Geld, das auf „${k()}“ eingeht, kommt oft von einem '
        'deiner Konten – dann ist es eine Umbuchung. Bitte wähle eine Kategorie.',
    Uebertragsgrund.stichwortEinerSparrate =>
      'Rücklastschrift (Erstattung) oder Geld von einem deiner Sparkonten (Umbuchung)?',
  };
}

/// Das Band im Abschnitt „Übertrag“ bei gleichem Stichwort oder einer
/// früheren Umbuchung. Wirft [ArgumentError] bei jedem anderen Halt.
String haltband(Uebertragslage lage, Zuordnung z) {
  switch (z.halt) {
    case Halt.gleichesStichwort:
      return 'Ein Umsatz mit demselben Stichwort ist vermutlich ein Übertrag. Prüfe, ob dieser '
          'auch einer ist.';
    case Halt.wieFrueher:
      final g = _name(lage, z.gegenkontoWieFrueher!);
      return _zugang(lage, z)
          ? 'Umsätze mit diesem Stichwort hast du früher als Umbuchung von „$g“ gebucht. Ist es '
              'diesmal auch Geld von einem deiner Konten?'
          : 'Umsätze mit diesem Stichwort hast du früher als Umbuchung auf „$g“ gebucht. Ist es '
              'diesmal auch Geld auf eines deiner Konten?';
    case Halt.keiner || Halt.moeglich || Halt.mehrdeutig || Halt.gleicherUmsatz:
      throw ArgumentError.value(z.halt, 'z.halt', 'Das Band gibt es nur ohne Kandidaten.');
  }
}

/// Der Satz unter der Überschrift „Übertrag“ bei einem möglichen oder
/// mehrdeutigen Paar – derselbe wie im Tooltip der Statusspalte.
String statussatz(Uebertragslage lage, Zuordnung z) => statuszeilentooltip(lage, z);

/// Ein Umsatz auf einem Konto: Konto, Tag, Betrag ohne Vorzeichen und Text.
String bewegungstext(Uebertragslage lage, Knoten k) {
  final b = _bewegung(lage, k);
  return '${_name(lage, b.konto)} · ${_tagMonat(b.datum)} · ${euro(b.betrag)} · „${b.text}“';
}

/// Warum kein Ziel vorgewählt ist.
String hinweissatztext(Hinweissatz s) => switch (s) {
      Hinweissatz.nichtEindeutig => 'Bitte wählen – ein anderer Umsatz passt genauso.',
      Hinweissatz.unsicher => 'Bitte wählen – hier ist sich die App nicht sicher.',
      Hinweissatz.nurBetragPasst =>
        'Bitte wählen – nur der Betrag passt, kein Stichwort nennt das andere Konto.',
      Hinweissatz.einzelnerGleicherBetrag =>
        'Bitte wählen – ein einzelner gleicher Betrag kann Zufall sein.',
      Hinweissatz.betragEinmalInGruppe =>
        'Bitte wählen – dieser Betrag kommt in der Gruppe nur einmal vor.',
      Hinweissatz.andererAuszugFehlt => 'Bitte wählen – der Auszug des anderen Kontos fehlt noch.',
    };

const vorwahlPruefenText =
    'Nur der Betrag passt, kein Stichwort nennt das andere Konto – prüfe die Vorwahl.';

/// Der Verweis auf den Sammeldialog, wenn er die Zeile mit gleichen
/// Überträgen vorwählt; [eintraege] ist immer mindestens 2.
String sammelverweis(int eintraege) => '${ganzzahlText(eintraege)} gleiche Überträge stehen in '
    '„$uebertraegePruefenTitel“ – dort entscheidest du sie auf einmal.';

/// Der Hinweis, wenn die Abbuchung Umsätze vor dem Anfangsstand der Karte
/// [karte] bezahlt.
String kreditkartentext(String karte) => 'Diese Abbuchung bezahlt Umsätze, die schon im '
    'Anfangsstand von „$karte“ stecken; als Umbuchung zählen sie in keinem Jahr als Ausgabe. '
    'Soll sie Ausgabe bleiben, wähle „Kein Übertrag – normal buchen“ und buche den Eingang auf '
    'der Karte als Umbuchung.';

/// Was eine vollständige Wahl bewirkt. Bei „Kein Übertrag“ sagt der Satz,
/// dass die App die Zeile wie eine normale Einnahme oder Ausgabe einordnet –
/// außer die Einordnung bucht sie danach wegen ihres Stichworts doch als
/// Umbuchung (das meldet [Wirkungszeile.stichwortumbuchung]); dann nennt er
/// das Stichwort, die Umbuchung ohne oder mit dem Konto des Stichworts und
/// wie die Zeile stattdessen Einnahme oder Ausgabe wird.
String wirkungssatz(Uebertragslage lage, Wirkungszeile w) {
  String y() => _name(lage, w.gegenkonto!);
  final betrag = euro(w.cent / 100);
  switch (w.ziel) {
    case Uebertragsziel.umschichten:
      if (w.zahlungWirdUmbuchung) {
        return zahlungWirdUmbuchungSatz(vertrag: w.vertrag!, konto: y());
      }
      final kategorie = w.kategorie;
      final monat = w.monat;
      // Eine Klammer nur, wenn eine gebuchte Ausgabe aufhört, Ausgabe zu sein.
      final klammer = kategorie != null && kategorie != buchungskategorieUmbuchung && monat != null
          ? ' ($kategorie im $monat $_minus$betrag)'
          : '';
      final satz = 'Danach zählt „${w.text}“ nicht mehr als Ausgabe$klammer. Kontostände bleiben.';
      final zugang = w.zugangGebucht;
      if (zugang == null || monat == null) return satz;
      final zugangssatz = zugang.typ == buchungstypErstattung
          ? '„${zugang.text}“ auf „${y()}“ mindert die Ausgaben nicht mehr '
              '(${zugang.kategorie} im $monat +$betrag).'
          : '„${zugang.text}“ auf „${y()}“ zählt nicht mehr als Einnahme '
              '(${zugang.kategorie} im $monat $_minus$betrag).';
      return '$satz $zugangssatz';
    case Uebertragsziel.sparrate:
      final anfang = w.vertrag == null
          ? 'Danach bleibt „${w.text}“ Ausgabe ${w.kategorie} $betrag'
          : 'Danach bleibt „${w.text}“ Zahlung an „${w.vertrag}“ über $betrag';
      return w.ohneAndereSeite
          ? '$anfang. Kommt der Auszug von „${y()}“, verbindet die App beides.'
          : '$anfang; auf „${y()}“ steht der Eingang als Umbuchung.';
    case Uebertragsziel.keinUebertrag:
      final andere = w.ohneAndereSeite
          ? ''
          : '; „${w.textAndereSeite}“ auf „${_name(lage, w.kontoAndereSeite!)}“ bleibt, '
              'wie es ist';
      final u = w.stichwortumbuchung;
      if (u == null) {
        return 'Danach ordnet die App diese Zeile wie eine normale Einnahme oder Ausgabe '
            'ein$andere.';
      }
      // Die Zeile bleibt wegen ihres Stichworts eine Umbuchung.
      final art = u.zugang ? 'Einnahme' : 'Ausgabe';
      final g = u.gegenkonto;
      final wie = g == null
          ? 'ohne Gegenkonto'
          : '${u.zugang ? 'von' : 'auf'} „${_name(lage, g)}“';
      return 'Danach bucht die App diese Zeile wegen des Stichworts '
          '„${anzeigetext(u.stichwort.stichwort)}“ als Umbuchung $wie – sie zählt nicht als '
          '$art$andere. Soll sie $art sein, wähle in der Zeile selbst eine Kategorie.';
    case Uebertragsziel.geldVon:
      return 'Danach zählt der Eingang nicht als Einnahme. Kommt der Auszug des anderen Kontos, '
          'verbindet die App beides.';
    case Uebertragsziel.geldAuf:
      return 'Danach zählt die Abbuchung nicht als Ausgabe.';
  }
}

/// Der Satz, wenn eine Zahlung auf den Vertrag [vertrag] zur Umbuchung auf
/// [konto] wird.
String zahlungWirdUmbuchungSatz({required String vertrag, required String konto}) =>
    'Die Zahlung an „$vertrag“ wird zur Umbuchung auf „$konto“ – sie zählt nicht mehr als '
    'Ausgabe.';

/// Der Satz unter der Wirkung, wenn die [aenderungen] eine Buchung oder Zahlung
/// zur Umbuchung machen, zu der es einen Steuerbeleg gibt: Das Schreiben löst
/// dessen Verbindung, der Beleg selbst zählt weiter. Null ohne solchen Beleg
/// und ohne [quellen] – solange die Belege laden oder nicht lesbar sind.
String? belegVerbindungText(List<Bewegungsaenderung> aenderungen, Belegquellen? quellen) {
  if (quellen == null) return null;
  final buchungen = <int>{};
  final zahlungen = <int>{};
  for (final a in aenderungen) {
    switch (a.art) {
      case Aenderungsart.zahlungZuUmbuchung:
        zahlungen.add(a.seite.id);
      case Aenderungsart.umstellen when buchungswirkung(a.typ!) == Buchungswirkung.neutral:
        buchungen.add(a.seite.id);
      default:
        break;
    }
  }
  // Gezählt sind die Belege, nicht die Buchungen: Zu einer kann es mehrere geben.
  final zuZahlungen = quellen.zahlZuZahlungen(zahlungen);
  final zuBuchungen = quellen.quelleZuBeleg.values
      .where((q) => q is Buchungsquelle && buchungen.contains(q.id))
      .length;
  final text = belegGeloestText(zuBuchungen + zuZahlungen, zahlung: zuZahlungen > 0);
  return text.isEmpty ? null : text;
}

/// Die Frage im Abschnitt „Übertrag“ bei gleichem Umsatz auf einem anderen
/// Konto.
String gleicherUmsatzFrage(Uebertragslage lage, Zuordnung z) {
  final konto = _name(lage, _bewegung(lage, z.gleicherUmsatz.first).konto);
  return 'Hast du diesen Umsatz schon von Hand auf „$konto“ eingetragen?';
}

/// Die Antwort, mit der der Eintrag [eintrag] auf das Konto
/// [kontoDerZeile] umgehängt wird.
String umhaengenText(Uebertragslage lage, Knoten eintrag, int kontoDerZeile) {
  final b = _bewegung(lage, eintrag);
  return 'Ja, das ist mein Eintrag „${b.text}“ vom ${_tagMonat(b.datum)} – auf '
      '„${_name(lage, kontoDerZeile)}“ umhängen';
}

/// Der Satz unter der Antwort zum Umhängen: welches Datum der Eintrag
/// bekommt.
String umhaengenDatum(Uebertragslage lage, Knoten eintrag, DateTime tagDerZeile) =>
    'Das Datum wird ${datumText(tagDerZeile)} wie im Auszug '
    '(vorher ${datumText(_bewegung(lage, eintrag).datum)}).';

const anderesUmsatzText = 'Nein, das ist ein anderer Umsatz – übernehmen';

/// Das Band an Stelle von Satz und Tabelle, wenn eine Buchung an einem
/// anderen Tag die Zeile schon abbildet. Dieser Zwilling ist immer eine
/// Buchung mit Gegenkonto: eine Umbuchung oder eine Ausgabe als Sparrate.
String fensterZwillingBand(Uebertragslage lage, Zuordnung z) {
  final id = z.fensterZwilling!.id;
  final b = lage.buchungen.firstWhere((b) => b.id == id);
  final gegenkonto = _name(lage, b.gegenkontoId!);
  final umbuchung = b.typ == buchungstypUmbuchungAbgang || b.typ == buchungstypUmbuchungZugang;
  final art = umbuchung ? 'Umbuchung mit „$gegenkonto“' : 'Sparrate auf „$gegenkonto“';
  return 'Gilt als bereits erfasst: Auf „${_name(lage, b.kontoId)}“ steht schon „${b.text}“ vom '
      '${_tagMonat(b.datum)} über ${euro(b.cent / 100)} ($art). Ist das ein anderer Umsatz, '
      'wähle „Trotzdem übernehmen“.';
}

const kategorieWaehlenText = 'Bitte wähle eine Kategorie.';
const kontoWaehlenText = 'Bitte wähle das Konto.';
const gegenkontoHandwahlText = 'Wähle das Konto, von dem das Geld kam – dann ordnet '
    'die App diesen Eingang künftig selbst ein.';

/// Unter dem gesperrten Feld „Gegenkonto“, wenn die Kategorie einer Zeile mit
/// gespeicherter Wahl von Hand im Dialog wieder auf „Automatisch“ steht.
const gegenkontoAutomatischText =
    'Nach dem Speichern bestimmt die App das Gegenkonto wieder selbst.';

/// Unter dem gesperrten Feld „Ziel“, wenn die App die Zeile mit einem
/// Gegenkonto ins Haushaltsbuch bucht.
const zielMitGegenkontoText = 'Mit Gegenkonto geht die Buchung ins Haushaltsbuch. Für ein '
    'anderes Ziel wähle erst die Kategorie selbst.';

// ---------------------------------------------------------------------------
// Sammeldialog
// ---------------------------------------------------------------------------

const sammeldialogKopf = 'Geld zwischen deinen eigenen Konten steht in zwei Auszügen. '
    'Wähle je Übertrag, was es war – „Umschichten“ zählt nicht als Ausgabe, „Sparrate“ auf '
    'ein Sparkonto bleibt Ausgabe.';

/// Die Überschrift einer Gruppe des Sammeldialogs.
String gruppenkopf(Uebertragslage lage, Sammelgruppe g) {
  final s = g.schluessel;
  switch (s.art) {
    case Eintragsart.paar:
      final kopf = g.kopf!;
      final zu = kopf.stichwortZu;
      return 'Von „${_name(lage, kopf.kontoAb)}“ auf „${_name(lage, kopf.kontoZu)}“ · '
          '${_stichwortteil(lage, kopf.stichwortAb)}'
          '${zu == null ? '' : ' · Eingang „${_stichworttext(lage, zu)}“'}';
    case Eintragsart.andererAuszug:
      return 'Anderer Auszug fehlt noch · „${_name(lage, s.konto!)}“ · '
          '${_stichwortteil(lage, s.stichwort)}';
    case Eintragsart.mehrdeutig:
      return 'Mehrere Umsätze passen – wähle den richtigen';
  }
}

String _stichwortteil(Uebertragslage lage, int? stichwort) =>
    stichwort == null ? 'ohne Stichwort' : 'Stichwort „${_stichworttext(lage, stichwort)}“';

String _stichworttext(Uebertragslage lage, int id) =>
    anzeigetext(lage.stichworte.firstWhere((s) => s.id == id).stichwort);

const ohneWahlText = 'Einträge ohne Wahl bleiben offen.';

/// Der Hinweis, wenn beim Anwenden Einträge übersprungen wurden. Er nennt die
/// Ursache – ein vorher angewendeter Eintrag hat die Lage verändert – und sagt,
/// was zu tun ist, damit niemand denkt, die Einträge seien verloren.
String uebersprungenText(int eintraege) => eintraege == 1
    ? '1 Eintrag wurde nicht übernommen, weil ein früherer Schritt ihn verändert hat – '
        'prüfe ihn und übernimm ihn dann.'
    : '${ganzzahlText(eintraege)} Einträge wurden nicht übernommen, weil frühere Schritte '
        'sie verändert haben – prüfe sie und übernimm sie dann.';

/// Die Fehlerzeile, wenn nach einem geschriebenen Eintrag der neue Stand nicht
/// lädt: Was bis dahin angewendet ist, bleibt gebucht. [grund] ist der kurze
/// Fehlertext.
String neuerStandFehltText(String grund) =>
    'Die Einträge bis hierher sind gebucht. Der neue Stand ließ sich nicht laden. ($grund)';

/// Wie der Satz in „Daten prüfen“, wenn vor dem Umstellen keine Sicherung
/// entsteht.
const sicherungFehltText = 'Die Sicherung ließ sich nicht anlegen – es wurde nichts umgestellt.';

/// Der Knopf links neben „Übernehmen“, sobald ein Eintrag angewendet ist: Was
/// angewendet ist, bleibt.
const schliessenText = 'Schließen';

// ---------------------------------------------------------------------------
// Stichwortdialog und Liste
// ---------------------------------------------------------------------------

/// Der Hilfetext unter „Gegenkonto“ im Stichwortdialog: was das gewählte
/// Konto bewirkt, auch wenn es das Konto ist, auf dem der Umsatz steht.
const stichwortGegenkontoHilfe = 'Das eigene Konto, auf das das Geld geht. Mit „Umbuchung“ '
    'zählt der Umsatz nicht als Ausgabe; mit einer Ausgaben-Kategorie bleibt er Ausgabe '
    '(Sparrate auf ein Sparkonto). Auf diesem Konto selbst bucht die App mit „Umbuchung“ '
    'Eingänge und Abbuchungen mit dem Stichwort als Umbuchung, auch ohne Gegenbuchung.';
const stichwortHinweisErsterSatz =
    'Steht das Stichwort im Text einer Buchung, bekommt sie diese Kategorie.';
const stichwortHinweisMehrereKonten = 'Das erste passende Stichwort zählt. Bei einem Eingang '
    'wird aus einer Kategorie, die nur in der Liste der Ausgaben steht, eine Erstattung – auf '
    'einem Sparkonto oder Gemeinschaftskonto fragt die App vorher nach.';

const nurTextTitel = 'Trifft nur den ganzen Text';
const nurTextSatz = 'Mit Haken trifft es nur Umsätze, deren ganzer Banktext so lautet – Datum, '
    'Monat und kurze Nummern dürfen abweichen. Ohne Haken trifft das Stichwort jeden Umsatz, in '
    'dessen Text es steht.';
const keinUebertragTitel = 'Nie als Übertrag behandeln';
const keinUebertragSatz =
    'Ohne Haken fragt die App bei Geld auf einem Sparkonto oder Gemeinschaftskonto wieder nach.';

/// Die zweite Zeile eines Stichworts in der Liste: seine Merkmale; null ohne.
String? stichwortzusatz(StichwortZeile s) {
  final teile = [
    if (s.nurText ?? false) '(ganzer Text)',
    if (s.keinUebertrag ?? false) '(nie Übertrag)',
  ];
  return teile.isEmpty ? null : teile.join(' · ');
}

/// Die zweite Zeile der Kategorie eines Stichworts in der Liste: das Konto,
/// das es sich merkt – bei Ziel „Haushaltsbuch“ sein Gegenkonto, bei einer
/// Vertragszahlung das Zielkonto des Vertrags; null ohne Konto.
String? stichwortGegenkontoZeile(StichwortZeile s, Uebertragslage lage) {
  final int? konto;
  if (s.ziel == Importziel.haushaltsbuch.bezeichnung) {
    konto = s.gegenkontoId;
  } else if (s.ziel == Importziel.zahlungen.bezeichnung && s.zahlungsart == zahlungsartVertrag) {
    konto = lage.vertraege[s.zuordnung]?.zielkontoId;
  } else {
    konto = null;
  }
  if (konto == null) return null;
  final k = lage.konto(konto);
  final geschlossen = k?.geschlossenAm;
  final anzeige = k == null
      ? 'unbekanntes Konto'
      : geschlossen == null
          ? k.name
          : '${k.name} (geschlossen am ${datumText(geschlossen)})';
  return 'Gegenkonto „$anzeige“';
}

// ---------------------------------------------------------------------------
// Hilfen
// ---------------------------------------------------------------------------

/// Das Minuszeichen in den Klammern der Wirkungszeile.
const _minus = '−';

final _tagMonatFormat = DateFormat('dd.MM.');

String _tagMonat(DateTime d) => _tagMonatFormat.format(d);

String _name(Uebertragslage lage, int konto) => lage.konto(konto)!.name;

Zeilenkern _zeile(Uebertragslage lage, int id) => lage.zeilen.firstWhere((z) => z.id == id);

bool _zugang(Uebertragslage lage, Zuordnung z) => _zeile(lage, z.zeileId).betrag > 0;

/// Konto, Tag, Betrag ohne Vorzeichen und Text einer Seite: der Text der
/// Zeile, die Beschreibung der Buchung bzw. die Notiz der Zahlung.
({int konto, DateTime datum, double betrag, String text}) _bewegung(
    Uebertragslage lage, Knoten k) {
  switch (k.art) {
    case Knotenart.zeile:
      final z = _zeile(lage, k.id);
      return (konto: z.kontoId, datum: z.datum, betrag: z.betrag.abs(), text: z.text);
    case Knotenart.buchung:
      final b = lage.buchungen.firstWhere((b) => b.id == k.id);
      return (konto: b.kontoId, datum: b.datum, betrag: b.cent / 100, text: b.text);
    case Knotenart.zahlung:
      final z = lage.zahlungen.firstWhere((z) => z.id == k.id);
      return (konto: z.kontoId, datum: z.datum, betrag: z.cent / 100, text: z.text);
  }
}
