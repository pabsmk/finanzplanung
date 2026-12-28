import '../../core/excel/datum.dart';
import '../nebenkosten/nebenkostensummen.dart' show Nebenkostenstand;
import 'abschlusswerte.dart' show Ergebnisstand, nebenkostenVorbelegung;
import 'archivquelle.dart';
import 'jahresabschluss.dart' show istMonateVollstaendig;

/// Wie das Jahresblatt Steuer oder Nebenkosten eines Jahres zeigt.
enum Ergebnisstatus {
  /// Ein Wert steht da, der Bescheid bzw. die Abrechnung aber noch aus.
  vorlaeufig,

  /// Vorläufig ohne Wert – „offen“.
  fehlt,

  /// Laut Bescheid bzw. Abrechnung.
  endgueltig,

  /// Es gibt kein Ergebnis, etwa keine Steuererklärung.
  keines,
}

/// Stand eines gespeicherten Ergebnisses; [vorlaeufig] ist das Kennzeichen der
/// Zeile, gelesen mit `?? false`.
Ergebnisstatus ergebnisstatus({required double? ergebnis, required bool vorlaeufig}) =>
    switch ((vorlaeufig, ergebnis == null)) {
      (true, false) => Ergebnisstatus.vorlaeufig,
      (true, true) => Ergebnisstatus.fehlt,
      (false, false) => Ergebnisstatus.endgueltig,
      (false, true) => Ergebnisstatus.keines,
    };

/// Ein Jahr der Mehrjahresübersicht mit seinen vorläufigen Ergebnissen.
typedef VorlaeufigesJahr = ({int jahr, bool steuer, bool nebenkosten});

/// Die unter den [jahre]n, für die aus [alle]n Abrechnungen, auch den nicht
/// lesbaren, schon ein Ergebnis feststeht: genau die, für die der Abschluss des
/// Jahres es als endgültig vorschlüge. Ist so ein Jahr noch vorläufig, fehlt
/// keine Abrechnung mehr, nur das Übernehmen im Jahresblatt.
Set<int> jahreMitNebenkostenergebnis(Iterable<int> jahre, Iterable<Nebenkostenstand> alle) => {
      for (final jahr in jahre)
        if (nebenkostenVorbelegung(jahr: jahr, alle: alle).stand == Ergebnisstand.endgueltig) jahr,
    };

/// Eine Zeile zu vorläufigen Ergebnissen: links der [text], rechts der [status].
class Vorlaeufighinweis {
  const Vorlaeufighinweis({required this.text, required this.status, this.steuerjahr});

  final String text;
  final String status;

  /// Das älteste Jahr, dem ein Steuerbescheid fehlt; `null` bei der Zeile zu
  /// den Nebenkosten.
  final int? steuerjahr;
}

/// Die Zeilen zu vorläufigen Ergebnissen: zuerst die Steuer, dann die
/// Nebenkosten – getrennt, weil man sie an verschiedenen Stellen einträgt.
/// [bescheide] nennt je Steuerjahr, wie viele Bescheide da und erwartet sind;
/// das zählt nur, wenn ein einziges Steuerjahr vorläufig ist. Ebenso zählt
/// [nebenkostenergebnisse], die Jahre, deren Ergebnis nur noch zu übernehmen ist
/// ([jahreMitNebenkostenergebnis]), nur bei einem einzigen vorläufigen Jahr.
List<Vorlaeufighinweis> vorlaeufigHinweise(
  List<VorlaeufigesJahr> jahre, {
  Map<int, ({int da, int von})> bescheide = const {},
  Set<int> nebenkostenergebnisse = const {},
}) {
  Vorlaeufighinweis zeile(String was, List<int> jahre, String fehlt, {int? steuerjahr}) =>
      jahre.length == 1
          ? Vorlaeufighinweis(
              text: 'Jahr ${jahre.single}: $was noch vorläufig',
              status: fehlt,
              steuerjahr: steuerjahr,
            )
          : Vorlaeufighinweis(
              text: '$was noch vorläufig: ${jahre.join(', ')}',
              status: '${jahre.length} offen',
              steuerjahr: steuerjahr,
            );

  final steuer = [
    for (final j in jahre)
      if (j.steuer) j.jahr,
  ]..sort();
  final nebenkosten = [
    for (final j in jahre)
      if (j.nebenkosten) j.jahr,
  ]..sort();
  return [
    if (steuer.isNotEmpty)
      zeile(
        'Steuer',
        steuer,
        switch (bescheide[steuer.first]) {
          (:final da, :final von) when da > 0 && da < von => '$da von $von Bescheiden',
          _ => 'Bescheid fehlt',
        },
        steuerjahr: steuer.first,
      ),
    if (nebenkosten.isNotEmpty)
      zeile(
        'Nebenkosten',
        nebenkosten,
        nebenkostenergebnisse.contains(nebenkosten.first)
            ? 'Ergebnis übernehmen'
            : 'Abrechnung fehlt',
      ),
  ];
}

/// Woher Gesamtvermögen, liquide Mittel und Sparziele eines Jahres stammen.
enum Vermoegensherkunft {
  /// Aus dem Stand zum 31.12.
  jahresende,

  /// Vom Tag des Abschlusses nach dem Jahresende – ein Stand zum 31.12. fehlte.
  nachJahresende,

  /// Vom Tag eines Abschlusses vor dem Jahresende.
  vorJahresende,

  /// Nicht festgehalten.
  unbekannt,
}

/// Das Blatt eines archivierten Jahres: alles, was die Mehrjahresübersicht
/// darüber weiß. Fehlende Werte sind `null` – das Jahr wurde nachgetragen oder
/// vor dem Jahresblatt abgeschlossen.
class Jahresblatt {
  const Jahresblatt({
    required this.jahr,
    required this.einnahmen,
    required this.ausgaben,
    required this.gesamtvermoegen,
    required this.schulden,
    required this.steuerErgebnis,
    required this.nebenkostenErgebnis,
    required this.zinskosten,
    required this.notiz,
    this.planEinnahmen,
    this.planAusgaben,
    this.planAbrechnungen,
    this.istEinnahmen,
    this.istAusgaben,
    this.istMonate,
    this.quelle,
    this.istMaske,
    this.werteVonHand = false,
    this.tilgung,
    this.versicherungsbeitraege,
    this.liquide,
    this.sparzieleAngespart,
    this.anfangssaldo,
    this.kontostandPlan,
    this.kontostandIst,
    this.kontostandAusKonten = false,
    this.standZum,
    this.abgeschlossenAm,
    this.steuerSchaetzung,
    this.steuerVorlaeufig = false,
    this.nebenkostenSchaetzung,
    this.nebenkostenVorlaeufig = false,
  });

  final int jahr;
  final double einnahmen;
  final double ausgaben;
  final double gesamtvermoegen;
  final double schulden;
  final double? steuerErgebnis;
  final double? nebenkostenErgebnis;
  final double zinskosten;
  final String notiz;

  /// Plan-Einnahmen ohne Abrechnungen.
  final double? planEinnahmen;
  final double? planAusgaben;
  final double? planAbrechnungen;
  final double? istEinnahmen;
  final double? istAusgaben;

  /// Monate mit Ist-Daten, 0–12.
  final int? istMonate;
  final Archivquelle? quelle;

  /// Monate, deren Werte aus dem Ist kommen (Bit 0 = Januar).
  final int? istMaske;

  /// Einnahmen oder Ausgaben weichen von der gewählten Quelle ab.
  final bool werteVonHand;
  final double? tilgung;
  final double? versicherungsbeitraege;
  final double? liquide;
  final double? sparzieleAngespart;

  /// Anfangssaldo des Jahresplans am 01.01. – vor den geführten Konten der
  /// Stand des Girokontos, mit ihnen die Summe der Konten.
  final double? anfangssaldo;

  /// Kontostand am 31.12. laut Plan.
  final double? kontostandPlan;

  /// Kontostand am 31.12. laut Auszug.
  final double? kontostandIst;

  /// Der Kontostand laut Auszug ist die Summe der geführten Konten, so wie
  /// der Abschluss sie vorbelegt oder angeboten hat. Sonst kommt er aus dem
  /// Vermögen oder ist von Hand eingetragen.
  final bool kontostandAusKonten;

  /// Tag, zu dem Gesamtvermögen, liquide Mittel und Sparziele gelten.
  final DateTime? standZum;
  final DateTime? abgeschlossenAm;
  final double? steuerSchaetzung;
  final bool steuerVorlaeufig;
  final double? nebenkostenSchaetzung;
  final bool nebenkostenVorlaeufig;

  /// Die Zeile wurde nicht über „Jahr abschließen“ angelegt: Es gibt nur die
  /// Summen der Mehrjahresübersicht.
  bool get nurSummen => abgeschlossenAm == null;

  double get saldo => einnahmen - ausgaben;

  double get sparquote => einnahmen == 0 ? 0 : saldo / einnahmen;

  double get nettovermoegen => gesamtvermoegen - schulden;

  /// Wie der Saldo des Jahresplans: Einnahmen − Ausgaben + Abrechnungen.
  double? get planSaldo {
    final (e, a, abr) = (planEinnahmen, planAusgaben, planAbrechnungen);
    return e == null || a == null || abr == null ? null : e - a + abr;
  }

  double? get istSaldo {
    final (e, a) = (istEinnahmen, istAusgaben);
    return e == null || a == null ? null : e - a;
  }

  bool get istVollstaendig => (istMonate ?? 0) >= istMonateVollstaendig;

  /// Ist − Plan. Erst bei zwölf Monaten mit Ist-Daten – das Ist weniger Monate
  /// gegen den Plan des ganzen Jahres wäre ein falscher Vergleich.
  double? abweichung(double? plan, double? ist) =>
      !istVollstaendig || plan == null || ist == null ? null : ist - plan;

  /// Kontostand laut Auszug − laut Plan.
  double? get kontostandAbweichung {
    final (plan, ist) = (kontostandPlan, kontostandIst);
    return plan == null || ist == null ? null : ist - plan;
  }

  bool get hatKontostand => anfangssaldo != null || kontostandPlan != null || kontostandIst != null;

  Vermoegensherkunft get vermoegensherkunft {
    final stand = standZum;
    if (stand == null) return Vermoegensherkunft.unbekannt;
    final tag = nurDatum(stand);
    final ende = DateTime.utc(jahr, 12, 31);
    if (tag == ende) return Vermoegensherkunft.jahresende;
    return tag.isAfter(ende) ? Vermoegensherkunft.nachJahresende : Vermoegensherkunft.vorJahresende;
  }

  Ergebnisstatus get steuerStatus =>
      ergebnisstatus(ergebnis: steuerErgebnis, vorlaeufig: steuerVorlaeufig);

  Ergebnisstatus get nebenkostenStatus =>
      ergebnisstatus(ergebnis: nebenkostenErgebnis, vorlaeufig: nebenkostenVorlaeufig);

  /// Ergebnis − Schätzung; nur bei einem endgültigen Ergebnis mit Schätzung.
  /// Die bei der Abgabe [festgehalteneSteuer] geht der Schätzung vom Abschluss
  /// vor.
  double? steuerAbweichung({double? festgehalteneSteuer}) => _abweichungZurSchaetzung(
      steuerStatus, steuerErgebnis, festgehalteneSteuer ?? steuerSchaetzung);

  double? get nebenkostenAbweichung =>
      _abweichungZurSchaetzung(nebenkostenStatus, nebenkostenErgebnis, nebenkostenSchaetzung);
}

double? _abweichungZurSchaetzung(Ergebnisstatus status, double? ergebnis, double? schaetzung) =>
    status != Ergebnisstatus.endgueltig || ergebnis == null || schaetzung == null
        ? null
        : ergebnis - schaetzung;
