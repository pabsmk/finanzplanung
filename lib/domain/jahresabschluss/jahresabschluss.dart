import 'dart:math' as math;

import '../jahresplan/jahresplan.dart';

/// Ab so vielen Monaten mit Ist-Daten gilt das Jahr als vollständig erfasst;
/// dann geht das Ist statt des Plans ins Archiv.
const istMonateVollstaendig = 12;

/// Die Zeilen des Abschnitts „Plan / Ist“ (Blatt Jahresabschluss, Zeilen 6–11).
enum PlanIstArt {
  einnahmen('Einnahmen'),
  ausgaben('Ausgaben (laufend, Verträge, Kredite)'),
  abrechnungen('Einmalige Posten (Guthaben / Nachzahlungen)'),
  saldo('Saldo'),
  sparquote('Sparquote'),
  kontostand('Kontostand Jahresende (Plan)');

  const PlanIstArt(this.bezeichnung);

  final String bezeichnung;

  /// Ein Anteil statt eines Betrags.
  bool get anteil => this == PlanIstArt.sparquote;
}

/// Plan, Ist und Abweichung einer Größe des Planjahres.
class PlanIstZeile {
  const PlanIstZeile({
    required this.art,
    required this.plan,
    this.ist,
    this.abweichung,
    required this.fuerArchiv,
  });

  final PlanIstArt art;
  final double plan;

  /// `null`, wenn es kein Ist gibt: noch kein Monat mit Ist-Daten, oder die
  /// Größe hat keines (Abrechnungen, Kontostand).
  final double? ist;

  /// Ist minus Plan der Monate, für die Ist-Daten vorliegen.
  final double? abweichung;

  /// Der Wert für die Mehrjahresübersicht: das Ist, sobald zwölf Monate
  /// erfasst sind, sonst der Plan. `null` bei den Abrechnungen eines
  /// vollständig erfassten Jahres – sie stecken dann schon im Ist.
  final double? fuerArchiv;
}

/// Die Werte eines Jahres in der Mehrjahresübersicht (tblJahre).
class Jahreswerte {
  const Jahreswerte({
    required this.jahr,
    this.laufend = false,
    required this.einnahmen,
    required this.ausgaben,
    required this.gesamtvermoegen,
    required this.schulden,
    this.steuerErgebnis,
    this.nebenkostenErgebnis,
    this.zinskosten = 0,
    this.notiz = '',
    this.steuerVorlaeufig = false,
    this.nebenkostenVorlaeufig = false,
  });

  final int jahr;

  /// Das Planjahr, live aus dem Jahresabschluss gerechnet; die anderen Jahre
  /// sind archiviert.
  final bool laufend;
  final double einnahmen;
  final double ausgaben;
  final double gesamtvermoegen;
  final double schulden;

  /// Erstattung (+) oder Nachzahlung (–); `null`, wenn unbekannt.
  final double? steuerErgebnis;

  /// Guthaben (+) oder Nachzahlung (–); `null`, wenn es keine Abrechnung gab.
  final double? nebenkostenErgebnis;
  final double zinskosten;
  final String notiz;

  /// Das Steuerergebnis ist eine Schätzung oder fehlt noch – der Bescheid
  /// steht aus.
  final bool steuerVorlaeufig;

  /// Das Nebenkostenergebnis ist eine Schätzung oder fehlt noch – die
  /// Abrechnung steht aus.
  final bool nebenkostenVorlaeufig;

  double get saldo => einnahmen - ausgaben;

  double get sparquote => einnahmen == 0 ? 0 : saldo / einnahmen;

  double get nettovermoegen => gesamtvermoegen - schulden;
}

/// Plan und Ist des Planjahres, Vermögen zum Jahresende und weitere
/// Jahreswerte (Blatt Jahresabschluss).
class Jahresabschluss {
  const Jahresabschluss({
    required this.jahr,
    required this.istMonate,
    required this.planIst,
    required this.gesamtvermoegen,
    required this.liquide,
    required this.schulden,
    required this.zinskosten,
    required this.tilgung,
    required this.steuerErgebnis,
    required this.nebenkostenErgebnis,
    required this.versicherungsbeitraege,
    required this.sparzieleAngespart,
  });

  final int jahr;

  /// Monate mit Ist-Einnahmen oder Ist-Ausgaben (JA_IstMonate).
  final int istMonate;

  /// Eine Zeile je [PlanIstArt], in deren Reihenfolge.
  final List<PlanIstZeile> planIst;
  final double gesamtvermoegen;
  final double liquide;

  /// Restschuld der Kredite einschließlich der tatsächlichen Zahlungen.
  final double schulden;

  /// Zinsen und Tilgung der Kredite im Planjahr laut Plan.
  final double zinskosten;
  final double tilgung;

  /// `null`, solange kein Modul den Wert liefert.
  final double? steuerErgebnis;
  final double? nebenkostenErgebnis;
  final double? versicherungsbeitraege;
  final double sparzieleAngespart;

  PlanIstZeile zeile(PlanIstArt art) => planIst[art.index];

  bool get istVollstaendig => istMonate >= istMonateVollstaendig;

  double get nettovermoegen => gesamtvermoegen - schulden;

  /// Die Zeile des Planjahres für die Mehrjahresübersicht. Abrechnungen
  /// zählen zu den Einnahmen – außer das Ist ist vollständig und enthält sie
  /// schon (die Finanzmappe zählt sie dann doppelt).
  Jahreswerte get jahreswerte => Jahreswerte(
        jahr: jahr,
        laufend: true,
        einnahmen: zeile(PlanIstArt.einnahmen).fuerArchiv! +
            (zeile(PlanIstArt.abrechnungen).fuerArchiv ?? 0),
        ausgaben: zeile(PlanIstArt.ausgaben).fuerArchiv!,
        gesamtvermoegen: gesamtvermoegen,
        schulden: schulden,
        steuerErgebnis: steuerErgebnis,
        nebenkostenErgebnis: nebenkostenErgebnis,
        zinskosten: zinskosten,
      );
}

/// Stellt den Abschluss des Planjahres aus dem Jahresplan und den Werten der
/// anderen Module zusammen.
Jahresabschluss berechneJahresabschluss({
  required Jahresplan plan,
  required double gesamtvermoegen,
  required double liquide,
  required double schulden,
  required double zinskosten,
  required double tilgung,
  double? steuerErgebnis,
  double? nebenkostenErgebnis,
  double? versicherungsbeitraege,
  required double sparzieleAngespart,
}) {
  final mitIst = plan.monate.where((m) => m.istEinnahmen + m.istAusgaben > 0).toList();
  final vollstaendig = mitIst.length >= istMonateVollstaendig;

  double summeMitIst(double Function(JahresplanMonat m) wert) =>
      mitIst.fold(0, (summe, m) => summe + wert(m));
  double quote(double saldo, double einnahmen) => einnahmen == 0 ? 0 : saldo / einnahmen;

  /// Eine Zeile mit Plan und Ist; die Abweichung vergleicht nur die Monate,
  /// in denen es Ist-Daten gibt.
  PlanIstZeile zeile(
    PlanIstArt art,
    double Function(JahresplanMonat m) planwert,
    double Function(JahresplanMonat m) istwert,
  ) {
    final sollwert = plan.summe(planwert);
    final ist = plan.summe(istwert);
    return PlanIstZeile(
      art: art,
      plan: sollwert,
      ist: mitIst.isEmpty ? null : ist,
      abweichung: mitIst.isEmpty ? null : ist - summeMitIst(planwert),
      fuerArchiv: vollstaendig ? ist : sollwert,
    );
  }

  final einnahmen = zeile(PlanIstArt.einnahmen, (m) => m.einnahmen, (m) => m.istEinnahmen);
  final saldo = zeile(PlanIstArt.saldo, (m) => m.saldo, (m) => m.istSaldo);
  final abrechnungen = plan.summe((m) => m.abrechnungen);
  final planquote = quote(saldo.plan, einnahmen.plan);
  final istquote = mitIst.isEmpty ? null : quote(saldo.ist!, einnahmen.ist!);

  return Jahresabschluss(
    jahr: plan.jahr,
    istMonate: mitIst.length,
    planIst: [
      einnahmen,
      zeile(PlanIstArt.ausgaben, (m) => m.ausgabenGesamt, (m) => m.istAusgaben),
      PlanIstZeile(
        art: PlanIstArt.abrechnungen,
        plan: abrechnungen,
        fuerArchiv: vollstaendig ? null : abrechnungen,
      ),
      saldo,
      PlanIstZeile(
        art: PlanIstArt.sparquote,
        plan: planquote,
        ist: istquote,
        abweichung: istquote == null
            ? null
            : istquote - quote(summeMitIst((m) => m.saldo), summeMitIst((m) => m.einnahmen)),
        fuerArchiv: vollstaendig ? istquote! : planquote,
      ),
      PlanIstZeile(
        art: PlanIstArt.kontostand,
        plan: plan.kontostandJahresende,
        fuerArchiv: plan.kontostandJahresende,
      ),
    ],
    gesamtvermoegen: gesamtvermoegen,
    liquide: liquide,
    schulden: schulden,
    zinskosten: zinskosten,
    tilgung: tilgung,
    steuerErgebnis: steuerErgebnis,
    nebenkostenErgebnis: nebenkostenErgebnis,
    versicherungsbeitraege: versicherungsbeitraege,
    sparzieleAngespart: sparzieleAngespart,
  );
}

/// Ein Jahr der Mehrjahresübersicht mit der Veränderung zum Jahr davor.
class Jahreszeile {
  const Jahreszeile({required this.werte, required this.deltaNettovermoegen});

  final Jahreswerte werte;

  /// `null` im ersten Jahr.
  final double? deltaNettovermoegen;
}

/// Entwicklung über die Jahre mit ihren Kennzahlen (Blatt
/// Mehrjahresübersicht).
class Mehrjahresuebersicht {
  const Mehrjahresuebersicht({required this.jahre, required this.inflation});

  /// Nach Jahr aufsteigend.
  final List<Jahreszeile> jahre;

  /// Angenommene Inflation pro Jahr.
  final double inflation;

  Jahreswerte get _erstes => jahre.first.werte;
  Jahreswerte get _letztes => jahre.last.werte;

  /// Wachstumsraten und Zuwachs brauchen mindestens zwei Jahre.
  bool get vergleichbar => jahre.length >= 2;

  /// „2022–2026“; `null` ohne Jahre.
  String? get zeitraum => jahre.isEmpty
      ? null
      : jahre.length == 1
          ? '${_erstes.jahr}'
          : '${_erstes.jahr}–${_letztes.jahr}';

  double get durchschnittSparquote => jahre.isEmpty
      ? 0
      : jahre.fold<double>(0, (summe, j) => summe + j.werte.sparquote) / jahre.length;

  /// Durchschnittliches Wachstum pro Jahr vom ersten zum letzten Jahr; 0,
  /// wenn es sich nicht berechnen lässt.
  double _wachstum(double Function(Jahreswerte j) wert) {
    if (!vergleichbar) return 0;
    final jahreDazwischen = _letztes.jahr - _erstes.jahr;
    final anfang = wert(_erstes);
    if (jahreDazwischen <= 0 || anfang == 0) return 0;
    final faktor = wert(_letztes) / anfang;
    return faktor < 0 ? 0 : math.pow(faktor, 1 / jahreDazwischen) - 1;
  }

  double get einkommenswachstum => _wachstum((j) => j.einnahmen);

  double get ausgabenwachstum => _wachstum((j) => j.ausgaben);

  /// Einkommenswachstum nach Abzug der Inflation.
  double get realesEinkommenswachstum =>
      inflation <= -1 ? 0 : (1 + einkommenswachstum) / (1 + inflation) - 1;

  /// Nettovermögen des letzten Jahres minus das des ersten.
  double get nettoZuwachs =>
      jahre.isEmpty ? 0 : _letztes.nettovermoegen - _erstes.nettovermoegen;

  double get nettoWachstum => _wachstum((j) => j.nettovermoegen);

  /// Das (erste) Jahr mit dem höchsten Saldo; `null` ohne Jahre.
  int? get bestesJahr {
    Jahreswerte? bestes;
    for (final j in jahre) {
      if (bestes == null || j.werte.saldo > bestes.saldo) bestes = j.werte;
    }
    return bestes?.jahr;
  }

  double get summeSteuer =>
      jahre.fold(0, (summe, j) => summe + (j.werte.steuerErgebnis ?? 0));

  double get summeZinskosten => jahre.fold(0, (summe, j) => summe + j.werte.zinskosten);

  bool get ausgabenWachsenSchneller => ausgabenwachstum > einkommenswachstum;
}

/// Reiht die archivierten Jahre und das laufende Planjahr nach Jahr auf. Ist
/// das Planjahr schon archiviert, gilt die archivierte Zeile.
Mehrjahresuebersicht berechneMehrjahresuebersicht({
  required List<Jahreswerte> archiv,
  Jahreswerte? laufend,
  required double inflation,
}) {
  final werte = [
    ...archiv,
    if (laufend != null && archiv.every((j) => j.jahr != laufend.jahr)) laufend,
  ]..sort((a, b) => a.jahr.compareTo(b.jahr));

  return Mehrjahresuebersicht(
    inflation: inflation,
    jahre: [
      for (final (i, j) in werte.indexed)
        Jahreszeile(
          werte: j,
          deltaNettovermoegen: i == 0 ? null : j.nettovermoegen - werte[i - 1].nettovermoegen,
        ),
    ],
  );
}

/// Anteil der erledigten Aufgaben der Checkliste (JA_Fortschritt).
double checklistenFortschritt(Iterable<bool> erledigt) {
  final alle = erledigt.toList();
  return alle.isEmpty ? 0 : alle.where((e) => e).length / alle.length;
}
