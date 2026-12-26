import '../../core/excel/datum.dart';
import '../../core/excel/runden.dart';
import '../../core/format.dart';
import '../konten/kontostand.dart' show istGueltigerBetrag, unterschiedAufCent;
import '../termine/termine.dart' show rueckschauTage;

/// Eine Leistung, zu der sich Anträge und Bescheide eintragen lassen.
///
/// [text] steht in der Datenbank; nie ändern.
enum Bewilligungsart {
  wohngeld('wohngeld', 'Wohngeld / Lastenzuschuss', 'Wohngeld'),
  kinderzuschlag('kinderzuschlag', 'Kinderzuschlag', 'Kinderzuschlag'),
  grundsicherungsgeld(
    'grundsicherungsgeld',
    'Grundsicherungsgeld (früher Bürgergeld)',
    'Grundsicherungsgeld',
  ),
  grundsicherungAlter(
    'grundsicherung_alter',
    'Grundsicherung im Alter oder bei Erwerbsminderung',
    'Grundsicherung',
  );

  const Bewilligungsart(this.text, this.bezeichnung, this.kurz);

  final String text;

  /// Der volle Name für Karte, Dialog und Rückfragen.
  final String bezeichnung;

  /// Der kurze Name im Titel des Termins.
  final String kurz;

  /// Die Art zum gespeicherten [text]; `null`, wenn die App die Leistung nicht
  /// kennt. Verglichen wird genau: Eine andere Schreibweise ist unbekannt.
  static Bewilligungsart? aus(String text) => values.where((a) => a.text == text).firstOrNull;
}

/// Wie es an einem Stichtag um eine Bewilligung steht – in der Reihenfolge des
/// Vorrangs, wenn es zu einer Leistung mehrere gibt.
enum Bewilligungslage { laeuft, kuenftig, beantragt, abgelaufen, ohneZeitraum }

/// Ein Antrag oder Bescheid zu einer Leistung, wie er eingetragen ist.
class Bewilligung {
  const Bewilligung({
    required this.id,
    required this.artText,
    this.von,
    this.bis,
    this.betragMonat,
    this.beantragtAm,
    this.bescheidVom,
    this.einnahmeId,
    this.notiz = '',
  });

  final int id;

  /// Die Leistung, wie sie gespeichert ist, siehe [art].
  final String artText;
  final DateTime? von;
  final DateTime? bis;

  /// Der gespeicherte Betrag; gerechnet wird mit [gueltigerBetrag].
  final double? betragMonat;
  final DateTime? beantragtAm;
  final DateTime? bescheidVom;

  /// Nummer der verknüpften Einnahme. Es muss sie nicht mehr geben.
  final int? einnahmeId;
  final String notiz;

  /// `null` bei einer Leistung, die die App nicht kennt.
  Bewilligungsart? get art => Bewilligungsart.aus(artText);

  /// Der bewilligte Zeitraum, beide Tage eingeschlossen; `null`, wenn ein Tag
  /// fehlt oder das Ende vor dem Beginn liegt.
  ({DateTime von, DateTime bis})? get zeitraum {
    final v = von, b = bis;
    if (v == null || b == null) return null;
    final beginn = nurDatum(v), ende = nurDatum(b);
    return beginn.isAfter(ende) ? null : (von: beginn, bis: ende);
  }

  /// Ob Beginn oder Ende fehlt oder beide nicht zusammenpassen. Ohne beide
  /// Tage ist nichts unvollständig: Dann ist kein Zeitraum bewilligt.
  bool get unvollstaendig => (von != null || bis != null) && zeitraum == null;

  /// Der Betrag im Monat; `null`, wenn keiner eingetragen oder er beschädigt
  /// ist. 0 € ist ein Betrag wie jeder andere.
  double? get gueltigerBetrag {
    final b = betragMonat;
    return b != null && b >= 0 && istGueltigerBetrag(b) ? b : null;
  }

  Bewilligungslage lageAm(DateTime stichtag) {
    if (zeitraum case final z?) {
      final heute = nurDatum(stichtag);
      if (heute.isBefore(z.von)) return Bewilligungslage.kuenftig;
      return heute.isAfter(z.bis) ? Bewilligungslage.abgelaufen : Bewilligungslage.laeuft;
    }
    return _istAntrag ? Bewilligungslage.beantragt : Bewilligungslage.ohneZeitraum;
  }

  /// Nur beantragt: weder ein Bescheid noch ein Tag des Zeitraums ist
  /// eingetragen.
  bool get _istAntrag =>
      von == null && bis == null && bescheidVom == null && beantragtAm != null;
}

/// Die [alle] mit bekannter Leistung, je Leistung nach Nummer.
Map<Bewilligungsart, List<Bewilligung>> _jeArt(Iterable<Bewilligung> alle) {
  final jeArt = <Bewilligungsart, List<Bewilligung>>{};
  for (final b in alle) {
    if (b.art case final art?) (jeArt[art] ??= []).add(b);
  }
  for (final liste in jeArt.values) {
    liste.sort((a, b) => a.id.compareTo(b.id));
  }
  return jeArt;
}

/// Ob [tag] vor dem Tag genau zwölf Monate vor dem Stichtag liegt.
bool _aelterAlsZwoelfMonate(DateTime tag, DateTime stichtag) =>
    nurDatum(tag).isBefore(edate(nurDatum(stichtag), -12));

// ---- Fristen und Stufen ----

/// Die drei Tage um das Ende einer Bewilligung; [spaetestens] ist der letzte
/// Tag für einen Anschluss ohne Lücke und fehlt, wo es keinen gibt.
typedef Antragsfristen = ({DateTime erinnerung, DateTime ende, DateTime? spaetestens});

/// Die Fristen einer Bewilligung von [art], die am [bis] endet (§ 22, § 25
/// WoGG; § 6a, § 5 BKGG; § 37, § 41 SGB II; § 44 SGB XII).
///
/// Es sind Kalendertage: Anders als bei der Steuer verschiebt sich keiner auf
/// den nächsten Werktag. Beim Wohngeld folgt der Vorlauf der Empfehlung des
/// Bundesbauministeriums, bei den übrigen ist er ein Vorschlag der App.
Antragsfristen antragsfristen(Bewilligungsart art, DateTime bis) {
  final ende = nurDatum(bis);
  final vorlauf = art == Bewilligungsart.kinderzuschlag ? 0 : -1;
  return (
    erinnerung: edate(monatsanfang(ende), vorlauf),
    ende: ende,
    spaetestens: art == Bewilligungsart.grundsicherungAlter ? null : eomonth(ende, 1),
  );
}

/// Welcher Tag der [Antragsfristen] gerade gilt.
enum Antragsstufe { erinnerung, ende, spaetestens }

/// Der Tag, der am [stichtag] ansteht: An seinem Tag gilt er noch, am Folgetag
/// der nächste. Der letzte bleibt stehen, auch wenn er verstrichen ist.
({DateTime tag, Antragsstufe stufe}) antragsstufeAm(Antragsfristen fristen, DateTime stichtag) {
  final heute = nurDatum(stichtag);
  if (!heute.isAfter(fristen.erinnerung)) {
    return (tag: fristen.erinnerung, stufe: Antragsstufe.erinnerung);
  }
  final spaetestens = fristen.spaetestens;
  if (spaetestens == null || !heute.isAfter(fristen.ende)) {
    return (tag: fristen.ende, stufe: Antragsstufe.ende);
  }
  return (tag: spaetestens, stufe: Antragsstufe.spaetestens);
}

// ---- Folgebescheide ----

/// Zu welchen Bewilligungen der Folgebescheid eingetragen ist. Bei denen in
/// [unklar] steht nicht fest, welche von ihnen er meint.
typedef Folgebescheide = ({Set<int> gedeckt, Set<int> unklar});

/// Ordnet jedem Folgebescheid genau eine Bewilligung zu.
///
/// Folgebescheid ist ein Bescheid derselben Leistung, der am Tag nach dem Ende
/// beginnt. Enden mehrere am selben Tag, entscheidet zuerst dieselbe Einnahme;
/// danach finden sich die ohne Einnahme, zuletzt alle übrigen. Reicht es nicht
/// für alle, gehen die vor, deren Weiterantrag [abgehakt] ist (Nummern, deren
/// Haken zum jetzigen Ende passt): So bleibt die Erinnerung bei der
/// Bewilligung stehen, zu der noch nichts getan ist. Dann entscheidet die
/// kleinere Nummer.
Folgebescheide folgebescheide(Iterable<Bewilligung> alle, {Set<int> abgehakt = const {}}) {
  final gedeckt = <int>{};
  final unklar = <int>{};
  for (final liste in _jeArt(alle).values) {
    final jeEnde = <DateTime, List<Bewilligung>>{};
    for (final b in liste) {
      if (b.zeitraum case final z?) (jeEnde[z.bis] ??= []).add(b);
    }
    for (final MapEntry(key: ende, value: endende) in jeEnde.entries) {
      final folgetag = plusTage(ende, 1);
      final folgende = [
        for (final b in liste)
          if (b.zeitraum?.von == folgetag) b,
      ];
      if (folgende.isEmpty) continue;
      endende.sort((a, b) {
        final haken = (abgehakt.contains(a.id) ? 0 : 1) - (abgehakt.contains(b.id) ? 0 : 1);
        return haken != 0 ? haken : a.id.compareTo(b.id);
      });

      final konkurrenten = <List<int>>[];
      void ordneZu(bool Function(Bewilligung) gehoertDazu) {
        final offen = [
          for (final b in endende)
            if (!gedeckt.contains(b.id) && gehoertDazu(b)) b.id,
        ];
        final frei = folgende.where(gehoertDazu).toList();
        if (frei.isNotEmpty && offen.length > frei.length) konkurrenten.add(offen);
        for (var i = 0; i < offen.length && i < frei.length; i++) {
          gedeckt.add(offen[i]);
          folgende.remove(frei[i]);
        }
      }

      for (final einnahme in {for (final b in endende) ?b.einnahmeId}) {
        ordneZu((b) => b.einnahmeId == einnahme);
      }
      ordneZu((b) => b.einnahmeId == null);
      ordneZu((_) => true);
      for (final gruppe in konkurrenten) {
        if (!gruppe.every(gedeckt.contains)) unklar.addAll(gruppe);
      }
    }
  }
  return (gedeckt: gedeckt, unklar: unklar);
}

// ---- Anträge ----

/// Die Nummern der Anträge, zu denen der Bescheid eingetragen ist oder die
/// älter als zwölf Monate sind.
///
/// Ein Bescheid gehört zu einem Antrag, wenn er frühestens im Monat des Antrags
/// beginnt – verglichen werden Monate, weil ein Zeitraum am Ersten des
/// Antragsmonats beginnen kann (§ 25 Abs. 2 WoGG) – und selbst kein anderes
/// Antragsdatum nennt. Jeder Bescheid erledigt höchstens einen Antrag; der
/// früheste Antrag wählt zuerst.
Set<int> erledigteAntraege(Iterable<Bewilligung> alle, {required DateTime stichtag}) {
  final erledigt = <int>{};
  for (final liste in _jeArt(alle).values) {
    final frei = [
      for (final b in liste)
        if (b.zeitraum != null) b,
    ];
    for (final antrag in _antraege(liste)) {
      final am = nurDatum(antrag.beantragtAm!);
      if (_aelterAlsZwoelfMonate(am, stichtag)) {
        erledigt.add(antrag.id);
        continue;
      }
      bool selberTag(Bewilligung b) => b.beantragtAm != null && nurDatum(b.beantragtAm!) == am;
      bool selbeEinnahme(Bewilligung b) =>
          antrag.einnahmeId != null && b.einnahmeId == antrag.einnahmeId;
      final passend = [
        for (final b in frei)
          if (monatsnummer(b.zeitraum!.von) >= monatsnummer(am) &&
              (b.beantragtAm == null || selberTag(b)))
            b,
      ]..sort((a, b) {
          for (final merkmal in [selberTag, selbeEinnahme]) {
            if (merkmal(a) != merkmal(b)) return merkmal(a) ? -1 : 1;
          }
          final beginn = a.zeitraum!.von.compareTo(b.zeitraum!.von);
          return beginn != 0 ? beginn : a.id.compareTo(b.id);
        });
      if (passend.isEmpty) continue;
      erledigt.add(antrag.id);
      frei.remove(passend.first);
    }
  }
  return erledigt;
}

/// Die reinen Anträge unter [liste], der früheste zuerst.
List<Bewilligung> _antraege(Iterable<Bewilligung> liste) => [
      for (final b in liste)
        if (b._istAntrag) b,
    ]..sort((a, b) {
        final tag = nurDatum(a.beantragtAm!).compareTo(nurDatum(b.beantragtAm!));
        return tag != 0 ? tag : a.id.compareTo(b.id);
      });

/// Der eingetragene Antrag, den der Folgebescheid zu [bewilligung] ausfüllt;
/// `null`, wenn es keinen oder mehrere gibt.
///
/// In Frage kommt ein offener Antrag derselben Leistung aus einem späteren
/// Monat als dem Beginn der Bewilligung, dessen Einnahme nicht widerspricht.
Bewilligung? offenerAntragZu(
  Iterable<Bewilligung> alle,
  Bewilligung bewilligung, {
  required DateTime stichtag,
}) {
  final art = bewilligung.art;
  final zeitraum = bewilligung.zeitraum;
  if (art == null || zeitraum == null) return null;
  final erledigt = erledigteAntraege(alle, stichtag: stichtag);
  final passend = [
    for (final a in _antraege(alle))
      if (a.art == art &&
          !erledigt.contains(a.id) &&
          monatsnummer(a.beantragtAm!) > monatsnummer(zeitraum.von) &&
          !_andereEinnahme(a, bewilligung))
        a,
  ];
  return passend.length == 1 ? passend.single : null;
}

/// Ob Antrag und Bewilligung ausdrücklich verschiedene Einnahmen nennen; eine
/// fehlende Angabe widerspricht nicht.
bool _andereEinnahme(Bewilligung antrag, Bewilligung bewilligung) =>
    antrag.einnahmeId != null &&
    bewilligung.einnahmeId != null &&
    antrag.einnahmeId != bewilligung.einnahmeId;

/// Je Bewilligung der Tag, an dem der neue Antrag schon gestellt ist.
///
/// Ein offener Antrag ab dem Tag der Erinnerung zählt für höchstens eine
/// Bewilligung ohne Folgebescheid: für die mit derselben Einnahme, sonst nur,
/// wenn genau eine übrig ist, deren Einnahme ihm nicht widerspricht. Lässt er
/// sich nicht zuordnen, bleibt es bei den Fristen.
Map<int, DateTime> neueAntraege(
  Iterable<Bewilligung> alle, {
  required DateTime stichtag,
  Set<int> abgehakt = const {},
}) {
  final erledigt = erledigteAntraege(alle, stichtag: stichtag);
  final folge = folgebescheide(alle, abgehakt: abgehakt);
  final neu = <int, DateTime>{};
  for (final MapEntry(key: art, value: liste) in _jeArt(alle).entries) {
    final wartend = [
      for (final b in liste)
        if (b.zeitraum != null &&
            !folge.gedeckt.contains(b.id) &&
            !istFruehere(
              b,
              folgebescheid: false,
              unklar: folge.unklar.contains(b.id),
              antragErledigt: false,
              stichtag: stichtag,
            ))
          b,
    ];
    List<Bewilligung> moegliche(Bewilligung antrag) => [
          for (final b in wartend)
            if (!nurDatum(antrag.beantragtAm!)
                .isBefore(antragsfristen(art, b.zeitraum!.bis).erinnerung))
              b,
        ];
    final uebrig = <Bewilligung>[];
    for (final a in _antraege(liste)) {
      if (erledigt.contains(a.id)) continue;
      final ziel = a.einnahmeId == null
          ? null
          : moegliche(a).where((b) => b.einnahmeId == a.einnahmeId).firstOrNull;
      // Der früheste Antrag kommt zuerst und bleibt stehen.
      ziel == null ? uebrig.add(a) : neu.putIfAbsent(ziel.id, () => nurDatum(a.beantragtAm!));
    }
    final vergeben = neu.keys.toSet();
    for (final a in uebrig) {
      final rest = [
        for (final b in moegliche(a))
          if (!vergeben.contains(b.id) && !_andereEinnahme(a, b)) b,
      ];
      if (rest.length == 1) neu.putIfAbsent(rest.single.id, () => nurDatum(a.beantragtAm!));
    }
  }
  return neu;
}

// ---- Lage je Leistung ----

/// Wie es um eine Leistung steht, wenn man alle ihre Bewilligungen ansieht.
class Leistungslage {
  const Leistungslage({required this.lage, required this.bescheide, this.betrag, this.tag});

  final Bewilligungslage lage;

  /// Die Bewilligungen in dieser Lage nach Nummer; bei „künftig“ nur die mit
  /// dem frühesten Beginn.
  final List<Bewilligung> bescheide;

  /// Bewilligt im Monat, alle [bescheide] zusammen; `null`, wenn einer keinen
  /// Betrag nennt, und in jeder Lage außer „läuft“ und „künftig“.
  final double? betrag;

  /// Läuft: das früheste Ende; künftig: der Beginn; beantragt: der jüngste
  /// Antrag; abgelaufen: das späteste Ende; ohne Zeitraum: das jüngste Datum
  /// eines Bescheids, falls eines eingetragen ist.
  final DateTime? tag;

  int get anzahl => bescheide.length;
}

/// Was die Bewilligungen [bescheide] im Monat zusammen ausmachen; `null`, wenn
/// eine keinen gültigen Betrag nennt oder es keine gibt.
double? bewilligteSumme(Iterable<Bewilligung> bescheide) {
  if (bescheide.isEmpty) return null;
  var summe = 0.0;
  for (final b in bescheide) {
    final betrag = b.gueltigerBetrag;
    if (betrag == null) return null;
    summe += betrag;
  }
  return istGueltigerBetrag(summe) ? summe : null;
}

/// Die Lage der Leistung [art] am [stichtag]; `null`, wenn keine Bewilligung
/// zählt. Erledigte Anträge zählen nicht.
///
/// [ohne] nennt Nummern, die nicht mitzählen. Ob ein Antrag erledigt ist, sagt
/// trotzdem der volle Bestand: Sonst gälte er wieder als offen, nur weil sein
/// Bescheid hier beiseitegelegt ist.
Leistungslage? leistungslage(
  Iterable<Bewilligung> alle,
  Bewilligungsart art, {
  required DateTime stichtag,
  Set<int> ohne = const {},
}) {
  final erledigt = erledigteAntraege(alle, stichtag: stichtag);
  final jeLage = <Bewilligungslage, List<Bewilligung>>{};
  for (final b in _jeArt(alle)[art] ?? const <Bewilligung>[]) {
    if (ohne.contains(b.id) || erledigt.contains(b.id)) continue;
    (jeLage[b.lageAm(stichtag)] ??= []).add(b);
  }
  final lage = Bewilligungslage.values.where(jeLage.containsKey).firstOrNull;
  if (lage == null) return null;
  final bescheide = jeLage[lage]!;

  DateTime? frueheste(Iterable<DateTime> tage) =>
      tage.isEmpty ? null : tage.reduce((a, b) => b.isBefore(a) ? b : a);
  DateTime? spaeteste(Iterable<DateTime> tage) =>
      tage.isEmpty ? null : tage.reduce((a, b) => b.isAfter(a) ? b : a);

  switch (lage) {
    case Bewilligungslage.laeuft:
      return Leistungslage(
        lage: lage,
        bescheide: bescheide,
        betrag: bewilligteSumme(bescheide),
        tag: frueheste([for (final b in bescheide) b.zeitraum!.bis]),
      );
    case Bewilligungslage.kuenftig:
      final beginn = frueheste([for (final b in bescheide) b.zeitraum!.von]);
      final naechste = [
        for (final b in bescheide)
          if (b.zeitraum!.von == beginn) b,
      ];
      return Leistungslage(
        lage: lage,
        bescheide: naechste,
        betrag: bewilligteSumme(naechste),
        tag: beginn,
      );
    case Bewilligungslage.beantragt:
      return Leistungslage(
        lage: lage,
        bescheide: bescheide,
        tag: spaeteste([for (final b in bescheide) nurDatum(b.beantragtAm!)]),
      );
    case Bewilligungslage.abgelaufen:
      return Leistungslage(
        lage: lage,
        bescheide: bescheide,
        tag: spaeteste([for (final b in bescheide) b.zeitraum!.bis]),
      );
    case Bewilligungslage.ohneZeitraum:
      return Leistungslage(
        lage: lage,
        bescheide: bescheide,
        tag: spaeteste([
          for (final b in bescheide)
            if (b.bescheidVom case final vom?) nurDatum(vom),
        ]),
      );
  }
}

// ---- Termine ----

/// Was am Ende einer Bewilligung zu tun ist, am [tag] der Stufe, die gerade
/// gilt.
class Weiterantrag {
  const Weiterantrag({
    required this.bewilligungId,
    required this.art,
    required this.bis,
    required this.tag,
    required this.stufe,
    this.einnahmeId,
  });

  final int bewilligungId;
  final Bewilligungsart art;

  /// Das Ende der Bewilligung.
  final DateTime bis;
  final DateTime tag;
  final Antragsstufe stufe;
  final int? einnahmeId;

  /// Der Text des Termins. Bei der Grundsicherung im Alter oder bei
  /// Erwerbsminderung nennt er keinen Antrag, weil offen ist, ob einer nötig
  /// ist.
  String get titel {
    final ende = 'bewilligt bis ${datumText(bis)}';
    if (art == Bewilligungsart.grundsicherungAlter) {
      return 'Grundsicherung beim Sozialamt klären – $ende';
    }
    final zusatz = stufe == Antragsstufe.spaetestens ? 'spätester Tag, ' : '';
    return 'Weiterantrag ${art.kurz} – $zusatz$ende';
  }

  /// Der Hinweis im Dialog „Termin erledigt“.
  String get hinweis {
    String spaetestens() => datumText(antragsfristen(art, bis).spaetestens!);
    final text = switch (art) {
      Bewilligungsart.wohngeld =>
        'Das Bundesbauministerium empfiehlt den neuen Antrag etwa zwei Monate vor Ablauf. '
            'Damit keine Lücke entsteht, muss er spätestens am ${spaetestens()} gestellt sein; '
            'danach fehlt grundsätzlich für jeden Monat Verspätung ein Monat Wohngeld. '
            'Maßgeblich sind dein Bescheid und die Wohngeldstelle.',
      Bewilligungsart.kinderzuschlag =>
        'Für jeden Zeitraum ist ein neuer Antrag nötig, für einen Anschluss ohne Lücke '
            'spätestens am ${spaetestens()}. Rückwirkend wird nur in Ausnahmefällen gezahlt. '
            'Maßgeblich sind dein Bescheid und die Familienkasse.',
      Bewilligungsart.grundsicherungsgeld =>
        'Stelle den neuen Antrag vor Ablauf, damit die Zahlung nicht unterbrochen wird. '
            'Für einen Anschluss ohne Lücke muss er spätestens am ${spaetestens()} gestellt '
            'sein. Maßgeblich sind dein Bescheid und das Jobcenter.',
      Bewilligungsart.grundsicherungAlter =>
        'Kläre vor Ablauf mit dem Sozialamt, ob du einen neuen Antrag stellen musst. '
            'Maßgeblich sind dein Bescheid und das Sozialamt.',
    };
    return '$text Kommt der neue Bescheid, trag ihn in „Zuschüsse“ ein.';
  }
}

/// Zu jeder Bewilligung mit vollständigem Zeitraum und ohne Folgebescheid, was
/// an ihrem Ende zu tun ist, nach Nummer.
///
/// Auch zu den [abgehakt]en und zu längst abgelaufenen: Beides lässt erst die
/// Terminliste weg. Ein neuer Antrag allein beendet den Termin nicht.
List<Weiterantrag> weiterantraege(
  Iterable<Bewilligung> alle, {
  required DateTime stichtag,
  Set<int> abgehakt = const {},
}) =>
    [
      for (final (b, art, z) in _ohneFolgebescheid(alle, abgehakt))
        if (antragsstufeAm(antragsfristen(art, z.bis), stichtag) case final s)
          Weiterantrag(
            bewilligungId: b.id,
            art: art,
            bis: z.bis,
            tag: s.tag,
            stufe: s.stufe,
            einnahmeId: b.einnahmeId,
          ),
    ]..sort((a, b) => a.bewilligungId.compareTo(b.bewilligungId));

/// Einnahmen und ihr Ende, für die „Einnahme endet“ entfällt, weil der Termin
/// zum neuen Antrag dasselbe sagt.
///
/// Ein Haken am Weiterantrag ändert daran nichts – sonst stünde nach dem
/// Abhaken gleich der nächste Termin zum selben Ende da. Ist der Folgebescheid
/// eingetragen, fehlt das Paar: Jetzt ist die Einnahme anzupassen.
Set<({int einnahmeId, DateTime ende})> verdeckteEinnahmeEnden(
  Iterable<Bewilligung> alle, {
  Set<int> abgehakt = const {},
}) =>
    {
      for (final (b, _, z) in _ohneFolgebescheid(alle, abgehakt))
        if (b.einnahmeId case final einnahme?) (einnahmeId: einnahme, ende: z.bis),
    };

Iterable<(Bewilligung, Bewilligungsart, ({DateTime von, DateTime bis}))> _ohneFolgebescheid(
  Iterable<Bewilligung> alle,
  Set<int> abgehakt,
) sync* {
  final gedeckt = folgebescheide(alle, abgehakt: abgehakt).gedeckt;
  for (final b in alle) {
    final art = b.art;
    final zeitraum = b.zeitraum;
    if (art == null || zeitraum == null || gedeckt.contains(b.id)) continue;
    yield (b, art, zeitraum);
  }
}

// ---- Vergleich mit der Einnahme ----

/// Die verknüpfte Einnahme an dem Tag, für den verglichen wird: am Stichtag
/// oder, bei einem künftigen Bescheid, an seinem ersten Tag.
class Einnahmestand {
  const Einnahmestand({
    required this.name,
    required this.monatswert,
    required this.gilt,
    this.beginn,
    this.ende,
  });

  final String name;

  /// `null` bei unbekanntem Intervall.
  final double? monatswert;

  /// Ob die Einnahme an diesem Tag läuft.
  final bool gilt;
  final DateTime? beginn;
  final DateTime? ende;
}

/// Worin die [einnahme] nicht zur [bewilligung] passt, als fertige Sätze.
///
/// Verglichen wird nur, solange die Bewilligung läuft oder bevorsteht.
/// [bewilligteSumme] ist, was an diesem Tag zu derselben Einnahme bewilligt
/// ist, [mehrere], ob das mehrere Bescheide sind; ohne Summe entfällt der
/// Vergleich der Beträge. Beginn und Ende vergleicht dies nach Monaten.
///
/// Beträge werden erst auf den Cent gerundet und dann verglichen und gezeigt:
/// Der Monatswert einer jährlichen Einnahme kann auf einen halben Cent fallen,
/// und der Satz nennte sonst zweimal denselben Betrag.
List<String> einnahmehinweise({
  required Bewilligung bewilligung,
  required Einnahmestand einnahme,
  required double? bewilligteSumme,
  required bool mehrere,
  required bool folgebescheid,
  required DateTime stichtag,
}) {
  final zeitraum = bewilligung.zeitraum;
  if (bewilligung.art == null || zeitraum == null) return const [];
  final lage = bewilligung.lageAm(stichtag);
  final kuenftig = lage == Bewilligungslage.kuenftig;
  if (!kuenftig && lage != Bewilligungslage.laeuft) return const [];

  final (:von, :bis) = zeitraum;
  final bewilligt = bewilligteSumme == null ? null : round(bewilligteSumme, 2);
  final monatswert = einnahme.monatswert == null ? null : round(einnahme.monatswert!, 2);
  final beginn = einnahme.beginn;
  final ende = einnahme.ende;
  return [
    if (bewilligt != null &&
        monatswert != null &&
        istGueltigerBetrag(monatswert) &&
        einnahme.gilt &&
        unterschiedAufCent(bewilligt, monatswert) != 0)
      '${mehrere ? 'Zusammen bewilligt' : 'Bewilligt'} sind '
          '${kuenftig ? 'ab ${datumText(von)} ' : ''}${euro(bewilligt)} im Monat, '
          'in den Einnahmen stehen ${kuenftig ? 'dann ' : ''}${euro(monatswert)}.',
    if (beginn != null && monatsnummer(beginn) > monatsnummer(von))
      'Die Einnahme beginnt erst am ${datumText(beginn)}, bewilligt ist ab ${datumText(von)}.',
    if (ende != null && monatsnummer(ende) < monatsnummer(bis))
      'Die Einnahme '
          '${nurDatum(ende).isBefore(nurDatum(stichtag)) ? 'endete' : 'endet schon'} '
          'am ${datumText(ende)}, bewilligt ist bis ${datumText(bis)}.',
    if (ende != null && monatsnummer(ende) > monatsnummer(bis) && !folgebescheid)
      'Die Einnahme ist bis ${datumText(ende)} eingetragen, '
          'bewilligt ist bis ${datumText(bis)}.',
  ];
}

// ---- Karte und Dialog ----

/// Ab hier gelten die neuen Regeln zum Wohngeld.
final _neuesRechtAb = datum(2027, 1, 1);

/// Ob eine Bewilligung von Wohngeld aus der Zeit vor 2027 stammt und noch
/// weitergilt (§ 41 WoGG). Maßgeblich ist, wann entschieden wurde: Ohne Datum
/// des Bescheids bleibt es offen, aus dem Beginn folgt es nicht.
bool bescheidVorNeuemRecht(Bewilligung b, {required DateTime stichtag}) {
  final vom = b.bescheidVom;
  final zeitraum = b.zeitraum;
  if (b.art != Bewilligungsart.wohngeld || vom == null || zeitraum == null) return false;
  return b.lageAm(stichtag) != Bewilligungslage.abgelaufen &&
      nurDatum(vom).isBefore(_neuesRechtAb) &&
      !zeitraum.bis.isBefore(_neuesRechtAb);
}

/// Ob ein Zeitraum länger als 24 Monate dauert – selten, aber möglich. Beginnt er
/// am 29.02., enden genau 24 Monate am 28.02.: Den Tag des Beginns gibt es zwei
/// Jahre später nicht, länger ist der Zeitraum dann erst ab dem 01.03.
bool laengerAls24Monate(DateTime von, DateTime bis) {
  final beginn = nurDatum(von);
  final spaeter = edate(beginn, 24);
  final erster = spaeter.day < beginn.day ? plusTage(spaeter, 1) : spaeter;
  return !nurDatum(bis).isBefore(erster);
}

/// Die Bewilligung derselben Leistung, die sich mit dem Zeitraum von [von] bis
/// [bis] um mindestens einen Tag überschneidet; bei mehreren die mit dem
/// frühesten Beginn. [ausser] ist die Nummer der Zeile, die gerade bearbeitet
/// wird.
Bewilligung? ueberschneidung(
  Iterable<Bewilligung> alle, {
  required Bewilligungsart art,
  required DateTime von,
  required DateTime bis,
  int? ausser,
}) {
  final beginn = nurDatum(von), ende = nurDatum(bis);
  Bewilligung? erste;
  for (final b in _jeArt(alle)[art] ?? const <Bewilligung>[]) {
    final z = b.zeitraum;
    if (b.id == ausser || z == null || z.von.isAfter(ende) || z.bis.isBefore(beginn)) continue;
    if (erste == null || z.von.isBefore(erste.zeitraum!.von)) erste = b;
  }
  return erste;
}

/// Ob die Karte [b] hinter „Frühere anzeigen“ stellt: abgelaufen mit
/// eindeutigem Folgebescheid oder nach dem Ende der Rückschau, ein Bescheid
/// ohne Zeitraum von vor über zwölf Monaten, ein erledigter Antrag. Was die App
/// nicht einordnen kann, bleibt immer sichtbar.
bool istFruehere(
  Bewilligung b, {
  required bool folgebescheid,
  required bool unklar,
  required bool antragErledigt,
  required DateTime stichtag,
}) {
  final art = b.art;
  if (art == null || b.unvollstaendig) return false;
  switch (b.lageAm(stichtag)) {
    case Bewilligungslage.laeuft || Bewilligungslage.kuenftig:
      return false;
    case Bewilligungslage.beantragt:
      return antragErledigt;
    case Bewilligungslage.abgelaufen:
      final fristen = antragsfristen(art, b.zeitraum!.bis);
      final letzterTag = fristen.spaetestens ?? fristen.ende;
      return (folgebescheid && !unklar) ||
          nurDatum(stichtag).isAfter(plusTage(letzterTag, rueckschauTage));
    case Bewilligungslage.ohneZeitraum:
      final vom = b.bescheidVom;
      return vom != null && _aelterAlsZwoelfMonate(vom, stichtag);
  }
}

/// Alle Bewilligungen in der Reihenfolge der Karte: was läuft und bevorsteht,
/// das Nächste zuerst; Anträge, Abgelaufenes und Bescheide ohne Zeitraum, das
/// Jüngste zuerst; unbekannte Leistungen zuletzt.
List<Bewilligung> bewilligungenSortiert(
  Iterable<Bewilligung> alle, {
  required DateTime stichtag,
}) {
  int rang(Bewilligung b) =>
      b.art == null ? Bewilligungslage.values.length : b.lageAm(stichtag).index;
  int imRang(Bewilligung a, Bewilligung b) {
    if (a.art == null) return 0;
    switch (a.lageAm(stichtag)) {
      case Bewilligungslage.laeuft:
        return a.zeitraum!.bis.compareTo(b.zeitraum!.bis);
      case Bewilligungslage.kuenftig:
        return a.zeitraum!.von.compareTo(b.zeitraum!.von);
      case Bewilligungslage.beantragt:
        return nurDatum(b.beantragtAm!).compareTo(nurDatum(a.beantragtAm!));
      case Bewilligungslage.abgelaufen:
        return b.zeitraum!.bis.compareTo(a.zeitraum!.bis);
      case Bewilligungslage.ohneZeitraum:
        final va = a.bescheidVom, vb = b.bescheidVom;
        if (va == null || vb == null) return (va == null ? 1 : 0) - (vb == null ? 1 : 0);
        return nurDatum(vb).compareTo(nurDatum(va));
    }
  }

  return [...alle]..sort((a, b) {
      final r = rang(a).compareTo(rang(b));
      if (r != 0) return r;
      final i = imRang(a, b);
      return i != 0 ? i : a.id.compareTo(b.id);
    });
}
