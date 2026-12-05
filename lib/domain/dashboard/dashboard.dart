import '../jahresplan/jahresplan.dart';
import '../kredite/kreditrechner.dart';
import '../vertraege/vertragsfristen.dart';
import '../vertraege/zahlungscheck.dart';

/// Die Kennzahlen des Dashboards (Blatt Dashboard, Zeilen 6–12).
class DashboardKennzahlen {
  const DashboardKennzahlen({
    required this.einnahmenMonat,
    required this.ausgabenMonat,
    required this.kreditratenMonat,
    required this.freiMonat,
    required this.sparquote,
    required this.kontostandJahresende,
    required this.restschuld,
    required this.getilgt,
    required this.zinsenImPlanjahr,
    required this.sparziel,
  });

  /// Ø Einnahmen pro Monat im Planjahr, einschließlich Sonderzahlungen.
  final double einnahmenMonat;

  /// Ø laufende Ausgaben und Verträge pro Monat – ohne Kreditraten.
  final double ausgabenMonat;
  final double kreditratenMonat;

  /// Ø Saldo pro Monat nach Ausgaben, Kreditraten und Abrechnungen.
  final double freiMonat;

  /// Anteil des frei Verfügbaren an den Einnahmen.
  final double sparquote;

  /// Kontostand am 31.12. laut Plan: Anfangssaldo plus Jahressaldo.
  final double kontostandJahresende;

  /// Restschuld aller Kredite nach den erfassten Zahlungen.
  final double restschuld;

  /// Getilgter Anteil der Kreditsummen (0..1).
  final double getilgt;
  final double zinsenImPlanjahr;

  /// Monatliches Sparziel aus den Einstellungen; 0 bedeutet: keines.
  final double sparziel;

  /// `null`, wenn kein Sparziel festgelegt ist.
  bool? get sparzielErreicht => sparziel <= 0 ? null : freiMonat >= sparziel;
}

/// Was das Dashboard von einem Kredit braucht.
typedef Kreditbestand = ({double kreditsumme, double restschuld, double zinsenImPlanjahr});

/// Leitet die Kennzahlen aus dem Jahresplan und den Krediten ab.
DashboardKennzahlen berechneDashboardKennzahlen({
  required Jahresplan plan,
  required Iterable<Kreditbestand> kredite,
  required double sparziel,
}) {
  final kreditsumme = kredite.fold<double>(0, (s, k) => s + k.kreditsumme);
  final restschuld = kredite.fold<double>(0, (s, k) => s + k.restschuld);
  return DashboardKennzahlen(
    einnahmenMonat: plan.summe((m) => m.einnahmen) / 12,
    ausgabenMonat: plan.summe((m) => m.laufendeAusgaben + m.vertraege) / 12,
    kreditratenMonat: plan.summe((m) => m.kreditraten) / 12,
    freiMonat: plan.summe((m) => m.saldo) / 12,
    sparquote: plan.sparquote,
    kontostandJahresende: plan.kontostandJahresende,
    restschuld: restschuld,
    getilgt: kreditsumme == 0 ? 0 : 1 - restschuld / kreditsumme,
    zinsenImPlanjahr: kredite.fold(0, (s, k) => s + k.zinsenImPlanjahr),
    sparziel: sparziel,
  );
}

/// Monatliche Ausgaben einer Kategorie: wiederkehrende Ausgaben und Verträge.
class Kategorieausgaben {
  const Kategorieausgaben({
    required this.kategorie,
    required this.ausgaben,
    required this.vertraege,
  });

  final String kategorie;
  final double ausgaben;
  final double vertraege;

  double get gesamt => ausgaben + vertraege;
}

/// Die Tabelle „Ausgaben nach Kategorie (aktuell, pro Monat)“.
class AusgabenNachKategorie {
  const AusgabenNachKategorie({required this.kategorien, required this.kreditraten});

  /// In der Reihenfolge der Kategorienliste.
  final List<Kategorieausgaben> kategorien;

  /// Monatsraten aller laufenden Kredite.
  final double kreditraten;

  double get summeAusgaben => kategorien.fold(0, (s, k) => s + k.ausgaben);
  double get summeVertraege => kategorien.fold(0, (s, k) => s + k.vertraege);
  double get summeGesamt => summeAusgaben + summeVertraege + kreditraten;

  /// Anteil eines Betrags an der Gesamtsumme (0..1).
  double anteil(double betrag) => summeGesamt == 0 ? 0 : betrag / summeGesamt;
}

/// Monatswert eines Postens oder Vertrags mit seiner Kategorie.
typedef Kategoriebetrag = ({String kategorie, double monatlich});

/// Summiert je Kategorie die [ausgaben], die am Stichtag laufen, und die
/// Monatswerte der [vertraege] (0 bei gekündigten).
///
/// Die Mappe kennt nur die Kategorien ihrer Liste. Beträge mit einer anderen
/// Kategorie gingen dort verloren; hier bekommen sie eine eigene Zeile am Ende.
AusgabenNachKategorie berechneAusgabenNachKategorie({
  required Iterable<String> kategorien,
  required Iterable<Kategoriebetrag> ausgaben,
  required Iterable<Kategoriebetrag> vertraege,
  required double kreditraten,
}) {
  final namen = <String>{
    ...kategorien,
    for (final a in ausgaben) a.kategorie,
    for (final v in vertraege) v.kategorie,
  };
  double summe(Iterable<Kategoriebetrag> posten, String kategorie) =>
      posten.where((p) => p.kategorie == kategorie).fold(0, (s, p) => s + p.monatlich);
  return AusgabenNachKategorie(
    kategorien: [
      for (final name in namen)
        Kategorieausgaben(
          kategorie: name,
          ausgaben: summe(ausgaben, name),
          vertraege: summe(vertraege, name),
        ),
    ],
    kreditraten: kreditraten,
  );
}

/// Wie viele Einträge der anderen Module Aufmerksamkeit brauchen.
class Hinweiszaehler {
  const Hinweiszaehler({
    required this.kuendigungsfristen,
    required this.zahlungenVertraege,
    required this.zahlungenKredite,
    required this.termineDringend,
  });

  /// Verträge, deren Kündigungsfrist in der Warnfrist liegt oder verstrichen
  /// ist („Verträge mit Handlungsbedarf“).
  final int kuendigungsfristen;

  /// Verträge mit überfälliger oder abweichender Zahlung.
  final int zahlungenVertraege;

  /// Kredite, bei denen Raten fehlen.
  final int zahlungenKredite;

  /// Termine, die überfällig sind oder in höchstens 30 Tagen anstehen.
  final int termineDringend;

  /// „Offene Zahlungshinweise (Kredite & Verträge)“ der Mappe.
  int get zahlungshinweise => zahlungenVertraege + zahlungenKredite;
}

/// Zählt die Warnungen so, wie die Mappe ihre „⚠“-Einträge zählt.
Hinweiszaehler zaehleHinweise({
  required Iterable<VertragsHinweis> fristen,
  required Iterable<Zahlungscheck> zahlungschecks,
  required Iterable<Zahlungsstatus> zahlungsstatus,
  required int termineDringend,
}) =>
    Hinweiszaehler(
      kuendigungsfristen: fristen
          .where((h) => h == VertragsHinweis.fristLaeuftBaldAb || h == VertragsHinweis.abgelaufen)
          .length,
      zahlungenVertraege: zahlungschecks
          .where((c) => c == Zahlungscheck.ueberfaellig || c == Zahlungscheck.betragWeichtAb)
          .length,
      zahlungenKredite: zahlungsstatus.where((s) => s == Zahlungsstatus.ratenFehlen).length,
      termineDringend: termineDringend,
    );
