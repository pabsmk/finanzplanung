/// Die Sätze zu „Gegenbuchung fehlt“: das Kennzeichen im Haushaltsbuch und der
/// gleichnamige Dialog, dazu die Sätze des Buchungsdialogs beim Umstellen auf
/// eine Umbuchung und beim Kontowechsel, dazu die Sätze zu offenen Überträgen
/// zwischen den Konten und die Rückfrage „Zur Umbuchung machen?“ in „Daten
/// prüfen“. Jeder Wortlaut steht nur hier; die Sätze der
/// Stichwort- und Vertragskästchen stehen in kaestchentexte.dart, der Satz zur
/// Zahlung, die zur Umbuchung wird, in uebertragstexte.dart.
///
/// Beträge kommen als ganze Cent und laufen über [euro], Tage über
/// [datumText]; die Klammern der Wirkungszeilen tragen das echte Minuszeichen.
library;

import 'package:intl/intl.dart';

import '../../core/format.dart';
import '../../data/buchungen_repository.dart'
    show
        buchungstypAusgabe,
        buchungstypEinnahme,
        buchungstypErstattung,
        buchungstypUmbuchungAbgang,
        buchungstypUmbuchungZugang;
import '../../domain/konten/umbuchungspaare.dart';
import '../../domain/kontoimport/uebertragswahl.dart';
import '../../domain/kontoimport/zuordnung_konten.dart';
import 'uebertragstexte.dart' show zahlungWirdUmbuchungSatz;

// ---------------------------------------------------------------------------
// Kennzeichen im Haushaltsbuch
// ---------------------------------------------------------------------------

/// Der Tooltip am Kennzeichen „Gegenbuchung fehlt“ einer Buchung über [cent]
/// vom [datum] mit dem Gegenkonto [gegenkonto]; [fenster] ist das Fenster der
/// Paarregel in Tagen. An einem [zugang] fehlt die Abbuchung, sonst der
/// Eingang.
String gegenbuchungTooltip({
  required String gegenkonto,
  required int cent,
  required int fenster,
  required DateTime datum,
  required bool zugang,
}) =>
    'Auf „$gegenkonto“ fehlt ein passender ${zugang ? 'Abgang' : 'Eingang'} über '
    '${_euro(cent)} (bis ${ganzzahlText(fenster)} Tage vor oder nach dem ${_tagMonat(datum)}). '
    'Lies den Auszug von „$gegenkonto“ ein, oder klick hier, um zu sagen, was passiert ist.';

// ---------------------------------------------------------------------------
// Dialog „Gegenbuchung fehlt“
// ---------------------------------------------------------------------------

/// Die Kopfzeile des Dialogs: Konto, Tag, Betrag und Text der Buchung.
String gegenbuchungKopfzeile({
  required String konto,
  required DateTime datum,
  required int cent,
  required String text,
}) =>
    '$konto · ${_tagMonat(datum)} · ${_euro(cent)} · „$text“';

/// Der Titel des Wegs [weg] an einer Buchung mit dem Gegenkonto [gegenkonto];
/// [zugang], wenn die Buchung ein Zugang ist. [vorAnfangsstand] ist das
/// Anfangsdatum des Gegenkontos und nur für den Weg vor dem Anfangsstand
/// nötig; fehlt es dort, wirft die Funktion [ArgumentError].
String wegTitel(
  Gegenbuchungsweg weg, {
  required String gegenkonto,
  required bool zugang,
  DateTime? vorAnfangsstand,
}) {
  switch (weg) {
    case Gegenbuchungsweg.anlegen:
      return zugang
          ? 'Das Geld kam von „$gegenkonto“ – Abbuchung dort eintragen'
          : 'Das Geld kam auf „$gegenkonto“ an – Eingang dort eintragen';
    case Gegenbuchungsweg.vorAnfangsstand:
      if (vorAnfangsstand == null) {
        throw ArgumentError.notNull('vorAnfangsstand');
      }
      final am = datumText(vorAnfangsstand);
      return zugang
          ? 'Es ging vor dem $am von „$gegenkonto“ ab – vor deinem Anfangsstand'
          : 'Es kam vor dem $am auf „$gegenkonto“ an – vor deinem Anfangsstand';
    case Gegenbuchungsweg.gegenkontoLeeren:
      return zugang
          ? 'Es kam nie von dort (z. B. Rücklastschrift)'
          : 'Es kam nie an (z. B. Rücklastschrift)';
    case Gegenbuchungsweg.verbinden:
      return zugang
          ? 'Die Abbuchung steht schon auf „$gegenkonto“'
          : 'Das Geld steht schon auf „$gegenkonto“';
  }
}

/// Der Satz unter dem Weg vor dem Anfangsstand; [am] ist das Anfangsdatum
/// des Gegenkontos.
String vorAnfangsstandHinweis({
  required String gegenkonto,
  required DateTime am,
  required bool zugang,
}) =>
    zugang
        ? 'Nur wählen, wenn das Geld vor dem ${datumText(am)} von „$gegenkonto“ abging und '
            'deshalb im Anfangsstand schon fehlt.'
        : 'Nur wählen, wenn das Geld vor dem ${datumText(am)} auf „$gegenkonto“ ankam und '
            'deshalb schon im Anfangsstand steckt.';

/// Der Satz nach der Wahl des Wegs vor dem Anfangsstand; [datum] ist der Tag
/// vor dem Anfangsstand.
String vorAnfangsstandDatumSatz({required String gegenkonto, required DateTime datum}) =>
    'Die Gegenbuchung bekommt das Datum ${datumText(datum)}, den Tag vor dem Anfangsstand. '
    'Der Stand von „$gegenkonto“ ändert sich dadurch nicht.';

/// Der Satz unter dem Datumsfeld, wenn das Gegenkonto vor der Buchung
/// geschlossen wurde und [datum] sein Schließtag ist.
String schliesstagSatz({required String gegenkonto, required DateTime datum}) =>
    'Die Gegenbuchung bekommt das Datum ${datumText(datum)} – an diesem Tag hast du '
    '„$gegenkonto“ geschlossen.';

/// Der Fehlertext am Datumsfeld zu [f]; null ohne Fehler. [buchung] ist der
/// Tag der Buchung ohne Gegenbuchung. Beim Fehler nach dem Schließtag muss
/// [geschlossenAm] gesetzt sein.
String? datumsfehlerText(
  Datumsfehler? f, {
  required String gegenkonto,
  required DateTime anfangsstandAm,
  DateTime? geschlossenAm,
  required DateTime buchung,
}) =>
    switch (f) {
      null => null,
      Datumsfehler.vorAnfangsdatum => 'Frühestens ${datumText(anfangsstandAm)} – ab diesem Tag '
          'führst du „$gegenkonto“ in der App.',
      Datumsfehler.nachSchliesstag => 'Spätestens ${datumText(geschlossenAm!)} – an diesem Tag '
          'hast du „$gegenkonto“ geschlossen.',
      Datumsfehler.zuWeitVonBuchung => 'Höchstens ${ganzzahlText(weitesFensterTage)} Tage vor '
          'oder nach der Buchung vom ${datumText(buchung)}.',
    };

/// Der Satz an der Stelle des Wegs „anlegen“, wenn [gegenkonto] am
/// [geschlossenAm] geschlossen wurde, mehr als 31 Tage vor der Buchung.
String anlegenNachSchliesstagSatz({required String gegenkonto, required DateTime geschlossenAm}) =>
    '„$gegenkonto“ hast du am ${datumText(geschlossenAm)} geschlossen – mehr als '
    '${ganzzahlText(weitesFensterTage)} Tage vor dieser Buchung. Eine Gegenbuchung dort würde '
    'nicht mehr zu ihr passen.';

/// Das Kästchen, das die Gegenbuchung für [k] weitere Buchungen mit dem
/// Gegenkonto [gegenkonto] gleich mit anlegt. Mit [sparrate] nennt es die
/// Wahl, die sie übernehmen. [spaetestens] ist der Schließtag des
/// Gegenkontos, wenn eine der Buchungen danach liegt und ihre Gegenbuchung
/// deshalb am Schließtag steht. [k] ist mindestens 1, sonst [ArgumentError].
String weitereKaestchen({
  required int k,
  required String gegenkonto,
  bool? sparrate,
  DateTime? spaetestens,
}) {
  if (k < 1) throw ArgumentError.value(k, 'k', 'mindestens 1');
  final grenze = spaetestens == null ? '' : ', spätestens am ${datumText(spaetestens)}';
  final satz = k == 1
      ? 'Auch für die eine weitere Buchung mit Gegenkonto „$gegenkonto“, der die Gegenbuchung '
          'fehlt – mit ihrem eigenen Datum$grenze'
      : 'Auch für die ${ganzzahlText(k)} weiteren Buchungen mit Gegenkonto „$gegenkonto“, denen '
          'die Gegenbuchung fehlt – jede mit ihrem eigenen Datum$grenze';
  return switch (sparrate) {
    null => satz,
    true => '$satz, ebenfalls als „Sparrate“',
    false => '$satz, ebenfalls als „Umschichten“',
  };
}

/// Der Hinweis über den Wegen, wenn auf dem Gegenkonto schon ein passender
/// Umsatz über [cent] vom [datum] steht.
String vorhandenerUmsatzHinweis({
  required String gegenkonto,
  required int cent,
  required DateTime datum,
  required bool zugang,
}) =>
    // Der Punkt nach dem Monat schließt zugleich den Satz.
    'Auf „$gegenkonto“ steht schon ein Umsatz über ${_euro(cent)} vom ${_tagMonat(datum)} '
    'Ist es dieser, wähle '
    '„${wegTitel(Gegenbuchungsweg.verbinden, gegenkonto: gegenkonto, zugang: zugang)}“.';

/// Ein Eintrag der Liste unter „verbinden“; [art] ist Typ und Kategorie bzw.
/// „Zahlung“ und Vertrag der Bewegung.
String bewegungseintrag({
  required String konto,
  required DateTime datum,
  required int cent,
  required String text,
  required String art,
}) =>
    '$konto · ${_tagMonat(datum)} · ${_euro(cent)} · „$text“ · $art';

/// Der Satz unter dem Weg, der nur das Gegenkonto leert.
String gegenkontoLeerenSatz({required String typ, required String kategorie}) =>
    'Die Buchung bleibt „$typ“ unter „$kategorie“, nur ohne Gegenkonto. War es eine Ausgabe '
    'oder Einnahme, nimm unten „Buchung bearbeiten …“.';

/// Die Wirkungszeile beim Anlegen der Gegenbuchung mit dem Text [text] auf
/// [gegenkonto] für einen Eingang auf [konto]: als Sparrate mit der
/// [kategorie], sonst als Umbuchung.
String anlegenWirkung({
  required bool sparrate,
  required String text,
  required String gegenkonto,
  required String kategorie,
  required int cent,
  required String konto,
}) =>
    sparrate
        ? 'Danach steht „$text“ auf „$gegenkonto“ als Ausgabe $kategorie ${_euro(cent)}; dieser '
            'Eingang auf „$konto“ ist die Umbuchung dazu.'
        : 'Danach steht „$text“ auf „$gegenkonto“ als Umbuchung auf „$konto“ und zählt nicht '
            'als Ausgabe.';

/// Die Wirkungszeile beim Verbinden der Buchung [buchungId] mit der
/// vorhandenen Bewegung [bewegung]; [a] sind die Änderungen aus
/// `verbindenWirkung` für diese Wahl, [sparrate] die Antwort auf „Was war
/// es?“. Alle Namen und Werte kommen aus [lage].
String verbindenWirkungstext(
  Uebertragslage lage,
  List<Bewegungsaenderung> a, {
  required int buchungId,
  required Knoten bewegung,
  required bool sparrate,
}) {
  if (bewegung.art == Knotenart.zahlung) {
    final p = lage.zahlungen.firstWhere((z) => z.id == bewegung.id);
    final umbuchung = a.where((x) => x.art == Aenderungsart.zahlungZuUmbuchung).firstOrNull;
    if (umbuchung == null) {
      return 'Danach bleibt „${p.text}“ vom ${_tagMonat(p.datum)} Zahlung an „${p.vertrag}“ über '
          '${_euro(p.cent)}; diese Buchung ist der Eingang dazu.';
    }
    // Die Zahlung geht auf das Konto der Buchung, auf dem der Eingang steht.
    final konto = umbuchung.gegenkontoId ??
        lage.buchungen.firstWhere((b) => b.id == buchungId).kontoId;
    return zahlungWirdUmbuchungSatz(vertrag: p.vertrag, konto: lage.konto(konto)!.name);
  }
  if (bewegung.art != Knotenart.buchung) {
    throw ArgumentError.value(bewegung, 'bewegung', 'keine Buchung und keine Zahlung');
  }
  final n = lage.buchungen.firstWhere((b) => b.id == bewegung.id);
  final anfang = '„${n.text}“ vom ${_tagMonat(n.datum)}';
  final betrag = _euro(n.cent);
  final umstellen = a.any((x) => x.art == Aenderungsart.umstellen);
  if (!umstellen) {
    if (n.typ == buchungstypUmbuchungAbgang || n.typ == buchungstypUmbuchungZugang) {
      return 'Danach gehören $anfang auf „${lage.konto(n.kontoId)!.name}“ und diese Buchung '
          'zusammen. Kontostände bleiben.';
    }
    return 'Danach bleibt $anfang Ausgabe ${n.kategorie} $betrag; diese Buchung ist der '
        'Eingang dazu.';
  }
  final klammer = '${n.kategorie} im ${monatLang(n.datum)}';
  return switch (n.typ) {
    buchungstypAusgabe => 'Danach zählt $anfang nicht mehr als Ausgabe ($klammer $_minus$betrag). '
        'Kontostände bleiben.',
    buchungstypEinnahme => 'Danach zählt $anfang nicht mehr als Einnahme '
        '($klammer $_minus$betrag). Kontostände bleiben.',
    buchungstypErstattung => 'Danach mindert $anfang die Ausgaben nicht mehr '
        '($klammer +$betrag). Kontostände bleiben.',
    _ => throw ArgumentError.value(n.typ, 'typ', 'lässt sich nicht umstellen'),
  };
}

/// Der Satz unter dem Kästchen beim Verbinden, wenn die Wahl ohne seinen Haken
/// nichts schreibt: Eine Zahlung bleibt als Sparrate, wie sie ist, und erst
/// das Zielkonto an ihrem Vertrag macht sie zur Gegenseite der Buchung.
const ohneHakenText = 'Ohne den Haken ändert sich nichts: Erst das Zielkonto am Vertrag '
    'verbindet die Zahlung mit dieser Buchung.';

// ---------------------------------------------------------------------------
// Buchungsdialog: Umstellen und Kontowechsel
// ---------------------------------------------------------------------------

/// Das Band, wenn eine gespeicherte Buchung vom Typ [vorherTyp] („Ausgabe“,
/// „Einnahme“ oder „Erstattung“) im Dialog zur Umbuchung wird: was sich unter
/// der [kategorie] im Monat von [datum] um [betrag] ändert; der Stand von
/// [konto] bleibt. [festeAusgabe] nennt bei einer Ausgabe die feste Ausgabe,
/// deren Abgleich die Abbuchung danach nicht mehr findet. Andere Typen werfen
/// [ArgumentError].
String umstellwirkung({
  required String vorherTyp,
  required String kategorie,
  required DateTime datum,
  required double betrag,
  required String konto,
  String? festeAusgabe,
}) {
  final unter = '„$kategorie“ im ${monatLang(datum)}';
  final bleibt = 'Der Kontostand von „$konto“ bleibt gleich.';
  return switch (vorherTyp) {
    buchungstypAusgabe => 'Danach zählt die Buchung nicht mehr als Ausgabe: Die Ausgaben unter '
        '$unter sinken um ${euro(betrag)}, im Budget ebenso; die Sparquote ändert sich. $bleibt'
        '${festeAusgabe == null ? '' : ' Der Abgleich der festen Ausgabe „$festeAusgabe“ '
            'findet diese Abbuchung dann nicht mehr.'}',
    buchungstypEinnahme => 'Danach zählt die Buchung nicht mehr als Einnahme: Die Einnahmen '
        'unter $unter sinken um ${euro(betrag)}; die Sparquote ändert sich. $bleibt',
    buchungstypErstattung => 'Danach mindert die Buchung die Ausgaben nicht mehr: Die Ausgaben '
        'unter $unter steigen um ${euro(betrag)}, im Budget ebenso; die Sparquote ändert sich. '
        '$bleibt',
    _ => throw ArgumentError.value(vorherTyp, 'vorherTyp', 'lässt sich nicht umstellen'),
  };
}

/// Der Name der festen Ausgabe aus [feste], deren Abgleich eine Abbuchung
/// über [betrag] unter der [kategorie] findet: gleiche Kategorie, und ihr
/// Betrag weicht höchstens 25 % von [betrag] ab. Bei mehreren gilt die erste
/// nach dem Namen; null ohne eine solche.
String? festeAusgabeImAbgleich({
  required String kategorie,
  required double betrag,
  required List<({String name, String kategorie, double betrag})> feste,
}) {
  // In ganzen Cent, damit die Grenze von 25 % nicht an der Rundung hängt.
  final b = (betrag * 100).round().abs();
  final passend = [
    for (final f in feste)
      if (f.kategorie == kategorie && ((f.betrag * 100).round() - b).abs() * 4 <= b) f.name,
  ]..sort((x, y) {
      final klein = x.toLowerCase().compareTo(y.toLowerCase());
      return klein != 0 ? klein : x.compareTo(y);
    });
  return passend.firstOrNull;
}

/// Das zweite Kästchen beim Kontowechsel: Das Stichwort [stichwort] der
/// Gegenbuchung nennt künftig das neue Konto [neu].
String stichwortMerktSich({required String stichwort, required String neu}) =>
    'Stichwort „$stichwort“ merkt sich künftig „$neu“';

// ---------------------------------------------------------------------------
// Offene Überträge in Kontenliste, Haushaltsbuch, Budget und Dashboard
// ---------------------------------------------------------------------------

/// Die zweite Zeile unter „Eingelesen bis“ in der Kontenliste: [k] offene
/// Zeilen des Kontos sind als Übertrag zurückgehalten.
String uebertraegeOffenZeile(int k) =>
    k == 1 ? '1 Übertrag offen' : '${ganzzahlText(k)} Überträge offen';

/// Das Band über Haushaltsbuch und Budget bei [k] offenen Überträgen.
String uebertraegeOffenBand(int k) => k == 1
    ? '1 Übertrag zwischen deinen Konten ist offen – Ausgaben und Kontostände stimmen erst '
        'danach.'
    : '${ganzzahlText(k)} Überträge zwischen deinen Konten sind offen – Ausgaben und '
        'Kontostände stimmen erst danach.';

/// Der Chip der Dashboard-Zeile bei [k] offenen Überträgen.
String uebertraegeChip(int k) => k == 1 ? '1 Übertrag' : '${ganzzahlText(k)} Überträge';

/// Das Band in der Kontoansicht einer Kreditkarte [karte], die noch niemand
/// als Gegenkonto nennt: Die Abbuchung der Kartenabrechnung gehört umgestellt.
String kartenabrechnungText(String karte) =>
    'Die Abbuchung der Kartenabrechnung vom Girokonto ist keine Ausgabe – die Einkäufe stehen '
    'schon einzeln auf „$karte“. Stell sie im Haushaltsbuch auf „Umbuchung“ mit Gegenkonto '
    '„$karte“; die App merkt sich das auf Wunsch für die nächsten Monate.';

// ---------------------------------------------------------------------------
// „Daten prüfen“: Buchung zur Umbuchung machen
// ---------------------------------------------------------------------------

/// Die Rückfrage „Zur Umbuchung machen?“ zu einer Buchung vom Typ [typ] mit
/// dem eigenen Konto [gegenkonto] als Gegenkonto, in drei Absätzen: was aus
/// der Buchung wird, ihre [wirkung] (der Satz aus [umstellwirkung]) und was
/// danach fehlen kann. Eine Ausgabe wird zum Abgang, alles andere zum Zugang.
String zurUmbuchungText({
  required String beschreibung,
  required DateTime datum,
  required double betrag,
  required String typ,
  required String gegenkonto,
  required String wirkung,
}) {
  final abgang = typ == buchungstypAusgabe;
  final wird = abgang
      ? 'wird zur Umbuchung (Abgang) auf „$gegenkonto“.'
      : 'wird zur Umbuchung (Zugang) von „$gegenkonto“.';
  final fehlt = abgang ? 'der passende Eingang' : 'die passende Abbuchung';
  return '„$beschreibung“ vom ${datumText(datum)} über ${euro(betrag)} $wird\n\n'
      '$wirkung\n\n'
      'Fehlt auf „$gegenkonto“ $fehlt, zeigt das Haushaltsbuch danach „Gegenbuchung fehlt“.';
}

// ---------------------------------------------------------------------------
// Hilfen
// ---------------------------------------------------------------------------

/// Das Minuszeichen in den Klammern der Wirkungszeilen.
const _minus = '−';

final _tagMonatFormat = DateFormat('dd.MM.');

String _tagMonat(DateTime d) => _tagMonatFormat.format(d);

String _euro(int cent) => euro(cent / 100);
