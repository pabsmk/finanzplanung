import 'package:material_ui/material_ui.dart';

import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../domain/verlauf/verlauf.dart';
import 'verlaufstexte.dart';
import 'wertetabelle.dart';

/// Karte mit dem Verlauf eines Betrags (Figma: „Verlauf/Zeile“): die Zeile
/// „ab Beginn“ mit dem Ausgangswert, darunter jeder gespeicherte Stand mit
/// der Veränderung zum Wert davor. Passt mit der schmalen Hinweisspalte ohne
/// waagerechtes Verschieben in einen Dialog der Breite 608; reicht der Platz
/// nicht für ihre Spalten, lässt sie sich waagerecht verschieben.
class Verlaufskarte extends StatelessWidget {
  const Verlaufskarte({
    super.key,
    required this.titel,
    required this.zerlegung,
    required this.aktionText,
    this.onNeu,
    this.onStand,
    this.onAusgangswert,
    this.spaltentitel = 'Betrag',
    this.gekennzeichnet = const <DateTime>{},
    this.kennzeichenText,
    this.hinweisbreite = 220,
    this.gesperrt = false,
    this.nullText,
  });

  /// „Betragsverlauf“ oder „Beitragsverlauf“.
  final String titel;

  /// Die gespeicherten Werte des Eintrags: Ausgangswert, alle Stände und die
  /// Laufzeit.
  final Zerlegung<double> zerlegung;

  /// Beschriftung der Aktion im Kartenkopf, z. B. „Betrag ändern ab …“.
  final String aktionText;

  /// Legt einen neuen Stand an; ohne sie ist die Aktion ausgegraut.
  final VoidCallback? onNeu;

  /// Antippen einer Standzeile.
  final ValueChanged<Stand<double>>? onStand;

  /// Antippen der Zeile „ab Beginn“.
  final VoidCallback? onAusgangswert;

  /// Kopf der Wertspalte.
  final String spaltentitel;

  /// Tage der Stände, die ein Kennzeichen tragen.
  final Set<DateTime> gekennzeichnet;

  /// Zusatz im Hinweis jeder gekennzeichneten Zeile; ohne ihn steht dort
  /// nichts weiter.
  final String? kennzeichenText;

  /// Breite der Hinweisspalte: schmal im Dialog, breit auf einer Seite.
  final double hinweisbreite;

  /// Der Eintrag hat ungespeicherte Änderungen: Die Karte rechnet aber mit den
  /// gespeicherten Werten, darum öffnen weder Aktion noch Zeilen etwas.
  final bool gesperrt;

  /// Text für den Wert 0, z. B. „kein Budget“; ohne ihn steht 0 als Betrag da.
  final String? nullText;

  /// Platz, den die Karte mit einer Hinweisspalte dieser Breite braucht:
  /// Ränder, Spaltenabstände, die Wertspalte und eine lesbare Spalte
  /// „Gültig ab“. Darunter lässt sie sich waagerecht verschieben.
  static double mindestbreite(double hinweisbreite) => 320 + hinweisbreite;

  String _hinweis(Stand<double> stand) {
    final String veraenderung;
    if (zerlegung.wirksam.contains(stand)) {
      final vorher = zerlegung.vorgaenger(stand);
      final d = stand.wert - vorher;
      final nullText = this.nullText;
      veraenderung = d.abs() < 0.005
          ? 'unverändert'
          : nullText != null && stand.wert == 0
              ? '$nullText mehr'
              : vorher == 0
              ? euroMitVorzeichen(d)
              : '${euroMitVorzeichen(d)} (${prozentMitVorzeichen(d / vorher)})';
    } else {
      veraenderung = 'zählt nicht – außerhalb der Laufzeit';
    }
    final kennzeichen = kennzeichenText;
    final tag = nurDatum(stand.gueltigAb);
    if (kennzeichen == null || !gekennzeichnet.any((d) => nurDatum(d) == tag)) {
      return veraenderung;
    }
    return '$veraenderung · $kennzeichen';
  }

  String _wert(double wert) {
    final nullText = this.nullText;
    return nullText != null && wert == 0 ? nullText : euro(wert);
  }

  @override
  Widget build(BuildContext context) {
    final staende = zerlegung.verlauf.staende;
    final onStand = this.onStand;
    final onAusgangswert = this.onAusgangswert;
    final antippbar = !gesperrt && (onStand != null || onAusgangswert != null);
    return Wertetabelle(
      titel: titel,
      zusammenfassung: gesperrt ? erstSpeichernText : 'gilt jeweils ab dem Monatsersten',
      aktionen: [(aktionText, gesperrt ? null : onNeu)],
      positionTitel: 'Gültig ab',
      spalten: [Wertespalte(spaltentitel, breite: 116, betont: true)],
      hinweisbreite: hinweisbreite,
      mindestbreite: mindestbreite(hinweisbreite),
      zeilen: [
        Wertezeile('ab Beginn', [_wert(zerlegung.verlauf.ausgangswert)]),
        for (final s in staende)
          Wertezeile('ab ${monatText(s.gueltigAb)}', [_wert(s.wert)], hinweis: _hinweis(s)),
      ],
      onTap: antippbar
          ? (i) => i == 0 ? onAusgangswert?.call() : onStand?.call(staende[i - 1])
          : null,
    );
  }
}
