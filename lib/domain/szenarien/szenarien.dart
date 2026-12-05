import 'dart:math' as math;

import '../../core/excel/datum.dart';
import '../baufinanzierung/baufinanzierung.dart';
import '../jahresplan/jahresplan.dart';
import '../rente/rentenplanung.dart';

/// Kategorie der Einnahmen, die als Gehalt wegfallen können.
const kategorieGehalt = 'Gehalt';

/// Höchster Abschlag bei vorzeitigem Rentenbeginn: 48 Monate zu 0,3 %.
const hoechsterRentenabschlag = 0.144;

/// Unter diesem Monatssaldo gilt ein tragbares Szenario als knapp.
const saldoKnapp = 200.0;

/// Ab dieser Reichweite (Monate) gilt ein Defizit als vorerst gedeckt.
const reichweiteGedeckt = 12;

/// Über diese Reichweite (Monate) hinaus nennt die Rechnung kein Datum mehr.
const _reichweiteOhneDatum = 1200;

/// Die Szenarien des Blatts Szenarien (Spalten C bis H).
enum Szenarioart { basis, jobverlust1, jobverlust2, rente63, zinsanstieg, eigenes }

/// Bewertung eines Szenarios (Szenarien!C23).
enum Szenariobewertung {
  /// Der Saldo bleibt deutlich positiv.
  tragbar,

  /// Der Saldo ist positiv, aber kleiner als [saldoKnapp].
  knapp,

  /// Defizit, das die Reserven mindestens ein Jahr decken.
  defizitGedeckt,

  /// Defizit, für das die Reserven kein Jahr reichen.
  reserveKnapp,
}

/// Annahmen des Blatts (Szenarien!C26:C29).
class Szenarioannahmen {
  const Szenarioannahmen({
    this.algOhneKind = 0.6,
    this.algMitKind = 0.67,
    this.abschlagJeMonat = 0.003,
    this.fruehesterRentenbeginn = 63,
  });

  /// Arbeitslosengeld I als Anteil am Netto, ohne und mit Kind.
  final double algOhneKind;
  final double algMitKind;

  /// Rentenabschlag je Monat, den die Rente vor der Regelaltersgrenze beginnt.
  final double abschlagJeMonat;

  /// Frühester Rentenbeginn als Alter in Jahren.
  final int fruehesterRentenbeginn;
}

/// Eingaben des Blatts: die Annahmen, die Mehr- oder Minderausgaben der
/// vorgegebenen Szenarien und das eigene Szenario.
class Szenarioeingaben {
  const Szenarioeingaben({
    this.annahmen = const Szenarioannahmen(),
    this.mehrausgabenJobverlust1 = 0,
    this.mehrausgabenJobverlust2 = 0,
    this.mehrausgabenRente63 = 0,
    this.eigenesWegfall = 0,
    this.eigenesErsatz = 0,
    this.eigenesMehrausgaben = 0,
  });

  final Szenarioannahmen annahmen;

  /// Mehr- (positiv) oder Minderausgaben (negativ) pro Monat, z. B. weniger
  /// Fahrtkosten ohne Arbeit.
  final double mehrausgabenJobverlust1;
  final double mehrausgabenJobverlust2;
  final double mehrausgabenRente63;

  /// Das frei wählbare Szenario (Spalte H).
  final double eigenesWegfall;
  final double eigenesErsatz;
  final double eigenesMehrausgaben;
}

/// Eine Einnahme, wie die Zuordnung der Gehälter sie braucht.
typedef Szenarioeinnahme = ({String bezeichnung, String kategorie, double monatlich});

/// Monatliches Gehalt einer Person: alle Einnahmen der Kategorie
/// [kategorieGehalt], deren Bezeichnung die [rolle] (`Person 1`) oder den
/// [name] der Person enthält – Groß- und Kleinschreibung spielen keine Rolle.
///
/// Die Finanzmappe kennt nur die Rolle (`"*Person 1*"`); der Name kommt dazu,
/// weil die App die Personen beim Namen nennt.
double gehaltVon(Iterable<Szenarioeinnahme> einnahmen, {required String rolle, String? name}) {
  final merkmale = [
    rolle.trim().toLowerCase(),
    if (name != null) name.trim().toLowerCase(),
  ].where((m) => m.isNotEmpty).toList();
  return einnahmen
      .where((e) => e.kategorie.toLowerCase() == kategorieGehalt.toLowerCase())
      .where((e) => merkmale.any(e.bezeichnung.toLowerCase().contains))
      .fold(0, (summe, e) => summe + e.monatlich);
}

/// Was die Szenarien aus den anderen Blättern übernehmen.
class Szenariogrundlagen {
  const Szenariogrundlagen({
    required this.einnahmenMonat,
    required this.ausgabenMonat,
    required this.gehalt1,
    required this.gehalt2,
    required this.kinder,
    required this.renteNetto1,
    required this.regelaltersgrenze1,
    required this.baufinanzierungAktiv,
    required this.stressZins,
    required this.stressMehrbelastung,
    required this.reserven,
    required this.stichtag,
  });

  /// Aus Jahresplan, Einnahmen, Rentenplanung, Baufinanzierung und Vermögen.
  ///
  /// [namen] sind die Namen von Person 1 und Person 2; fehlt ein Name, zählt
  /// nur die Rolle.
  factory Szenariogrundlagen.aus({
    required Jahresplan plan,
    required Iterable<Szenarioeinnahme> einnahmen,
    required (String?, String?) namen,
    required int kinder,
    required Rentenplanung rente,
    required Baufinanzierung? baufinanzierung,
    required double reserven,
    required DateTime stichtag,
  }) {
    final aktiv = baufinanzierung != null && baufinanzierung.darlehen.aktiv;
    return Szenariogrundlagen(
      einnahmenMonat: plan.summe((m) => m.einnahmen) / 12,
      ausgabenMonat: plan.summe((m) => m.ausgabenGesamt) / 12,
      gehalt1: gehaltVon(einnahmen, rolle: 'Person 1', name: namen.$1),
      gehalt2: gehaltVon(einnahmen, rolle: 'Person 2', name: namen.$2),
      kinder: kinder,
      renteNetto1: rente.person1.renteNetto,
      regelaltersgrenze1: rente.person1.regelaltersgrenze,
      baufinanzierungAktiv: aktiv,
      stressZins: aktiv ? baufinanzierung.darlehen.stressZins : null,
      stressMehrbelastung: aktiv ? baufinanzierung.stressMehrbelastung : 0,
      reserven: reserven,
      stichtag: stichtag,
    );
  }

  /// Durchschnittliche Einnahmen eines Monats laut Jahresplan, einschließlich
  /// Sonderzahlungen (Jahresplan!O6 / 12).
  final double einnahmenMonat;

  /// Durchschnittliche Ausgaben eines Monats laut Jahresplan: laufende
  /// Ausgaben, Verträge und Kreditraten (Jahresplan!O11 / 12).
  final double ausgabenMonat;

  /// Monatliches Gehalt von Person 1 und Person 2 aus den Einnahmen.
  final double gehalt1;
  final double gehalt2;

  /// Kinder mit Kindergeld; mit Kind gilt der höhere Satz des Arbeitslosengelds.
  final int kinder;

  /// Netto-Rente von Person 1 vor Steuern (Rente!C23).
  final double renteNetto1;

  /// Regelaltersgrenze von Person 1 in Monaten (Rente!C10); `null` ohne
  /// Geburtsdatum.
  final int? regelaltersgrenze1;

  final bool baufinanzierungAktiv;

  /// Stress-Zins der Anschlussfinanzierung; `null` ohne aktive Baufinanzierung.
  final double? stressZins;

  /// Mehr an Rate beim Stress-Zins; 0 ohne aktive Baufinanzierung.
  final double stressMehrbelastung;

  /// Liquide Reserven (Vermögen!K6).
  final double reserven;
  final DateTime stichtag;
}

/// Ein Szenario: eine Spalte des Blatts.
class Szenario {
  const Szenario({
    required this.art,
    required this.einnahmenHeute,
    required this.wegfall,
    required this.ersatz,
    required this.ausgabenHeute,
    required this.mehrausgaben,
    required this.reserven,
    required this.stichtag,
  });

  final Szenarioart art;
  final double einnahmenHeute;

  /// Einkommen, das im Szenario wegfällt.
  final double wegfall;

  /// Einkommen, das stattdessen fließt.
  final double ersatz;
  final double ausgabenHeute;

  /// Mehr- (positiv) oder Minderausgaben (negativ).
  final double mehrausgaben;
  final double reserven;
  final DateTime stichtag;

  double get einnahmen => einnahmenHeute - wegfall + ersatz;
  double get ausgaben => ausgabenHeute + mehrausgaben;
  double get saldo => einnahmen - ausgaben;

  /// Der Saldo ist nicht negativ: Das Szenario ist auf Dauer tragbar.
  bool get tragbar => saldo >= 0;

  /// So viele Monate decken die Reserven das Defizit; `null`, wenn das
  /// Szenario [tragbar] ist.
  double? get reichweite => tragbar ? null : reserven / -saldo;

  /// Monat, in dem die Reserven aufgebraucht sind; `null`, wenn das Szenario
  /// [tragbar] ist oder die Reserven länger als hundert Jahre reichen.
  DateTime? get aufgebraucht {
    final monate = reichweite;
    if (monate == null || monate >= _reichweiteOhneDatum) return null;
    return edate(stichtag, monate.floor());
  }

  Szenariobewertung get bewertung {
    final monate = reichweite;
    if (monate == null) {
      return saldo < saldoKnapp ? Szenariobewertung.knapp : Szenariobewertung.tragbar;
    }
    return monate >= reichweiteGedeckt
        ? Szenariobewertung.defizitGedeckt
        : Szenariobewertung.reserveKnapp;
  }
}

/// Alles, was das Blatt Szenarien rechnet.
class Szenariorechnung {
  Szenariorechnung._(this.eingaben, this.grundlagen, this.szenarien);

  factory Szenariorechnung.berechne({
    required Szenarioeingaben eingaben,
    required Szenariogrundlagen grundlagen,
  }) {
    final g = grundlagen;
    final annahmen = eingaben.annahmen;
    final algSatz = g.kinder > 0 ? annahmen.algMitKind : annahmen.algOhneKind;
    final abschlag = _abschlag(annahmen, g.regelaltersgrenze1);

    Szenario szenario(
      Szenarioart art, {
      double wegfall = 0,
      double ersatz = 0,
      double mehrausgaben = 0,
    }) =>
        Szenario(
          art: art,
          einnahmenHeute: g.einnahmenMonat,
          wegfall: wegfall,
          ersatz: ersatz,
          ausgabenHeute: g.ausgabenMonat,
          mehrausgaben: mehrausgaben,
          reserven: g.reserven,
          stichtag: g.stichtag,
        );

    return Szenariorechnung._(eingaben, grundlagen, [
      szenario(Szenarioart.basis),
      szenario(
        Szenarioart.jobverlust1,
        wegfall: g.gehalt1,
        ersatz: g.gehalt1 * algSatz,
        mehrausgaben: eingaben.mehrausgabenJobverlust1,
      ),
      szenario(
        Szenarioart.jobverlust2,
        wegfall: g.gehalt2,
        ersatz: g.gehalt2 * algSatz,
        mehrausgaben: eingaben.mehrausgabenJobverlust2,
      ),
      szenario(
        Szenarioart.rente63,
        wegfall: g.gehalt1,
        ersatz: g.renteNetto1 * (1 - abschlag),
        mehrausgaben: eingaben.mehrausgabenRente63,
      ),
      szenario(Szenarioart.zinsanstieg, mehrausgaben: g.stressMehrbelastung),
      szenario(
        Szenarioart.eigenes,
        wegfall: eingaben.eigenesWegfall,
        ersatz: eingaben.eigenesErsatz,
        mehrausgaben: eingaben.eigenesMehrausgaben,
      ),
    ]);
  }

  final Szenarioeingaben eingaben;
  final Szenariogrundlagen grundlagen;

  /// Die Szenarien in der Reihenfolge von [Szenarioart].
  final List<Szenario> szenarien;

  Szenario szenario(Szenarioart art) => szenarien[art.index];

  Szenario get basis => szenario(Szenarioart.basis);

  /// Satz des Arbeitslosengelds, der für den Haushalt gilt.
  double get algSatz => grundlagen.kinder > 0
      ? eingaben.annahmen.algMitKind
      : eingaben.annahmen.algOhneKind;

  /// Dauerhafter Abschlag von Person 1 bei frühestem Rentenbeginn
  /// (Szenarien!C30). Ohne Geburtsdatum gilt der höchste Abschlag.
  double get abschlagPerson1 => _abschlag(eingaben.annahmen, grundlagen.regelaltersgrenze1);

  /// Saldo des Szenarios im Vergleich zu heute.
  double veraenderung(Szenario s) => s.saldo - basis.saldo;

  /// Das Szenario mit dem kleinsten Saldo; bei Gleichstand das erste.
  Szenario get schwaechstes => szenarien.reduce((a, b) => b.saldo < a.saldo ? b : a);

  /// Die kürzeste Reichweite der Reserven; `null`, wenn alle Szenarien
  /// tragbar sind.
  Szenario? get kuerzesteReichweite {
    final defizite = szenarien.where((s) => !s.tragbar);
    return defizite.isEmpty
        ? null
        : defizite.reduce((a, b) => b.reichweite! < a.reichweite! ? b : a);
  }

  static double _abschlag(Szenarioannahmen annahmen, int? regelaltersgrenze) {
    if (regelaltersgrenze == null) return hoechsterRentenabschlag;
    final monate = math.max(0, regelaltersgrenze - annahmen.fruehesterRentenbeginn * 12);
    return math.min(hoechsterRentenabschlag, monate * annahmen.abschlagJeMonat);
  }
}
