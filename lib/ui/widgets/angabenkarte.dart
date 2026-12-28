import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import 'infozeichen.dart';
import 'kennzahlen.dart';
import 'status_chip.dart';

/// Eine Zeile der [Angabenkarte].
class Angabe {
  const Angabe(
    this.bezeichnung,
    this.wert, {
    this.klein,
    this.info,
    this.kennzeichen,
    this.betont = false,
  });

  final String bezeichnung;
  final String wert;

  /// Kleine Zeile unter dem Wert; ein Zeilenumbruch trennt mehrere.
  final String? klein;

  /// Text des Infozeichens hinter der Bezeichnung.
  final String? info;

  /// Kennzeichen rechts vom Wert; ist es dort zu eng, steht es darunter.
  final (StatusTyp, String)? kennzeichen;

  /// Der Wert steht größer da.
  final bool betont;
}

/// Karte mit Titel und Zeilen aus Bezeichnung und Wert, darunter freiwillig
/// Texte, Bänder und Knöpfe (Figma: „Nebenkosten · Karte …“). Anders als bei
/// der Kennzahlkarte kann eine Zeile eine Erläuterung, ein Kennzeichen und
/// kleine Zeilen haben. Nichts endet mit „…“, lange Texte brechen um.
///
/// Die Zeilen teilen sich die Breite erst beim Anordnen auf: Die Karte braucht
/// eine vorgegebene Breite und verträgt kein `IntrinsicHeight` um sich.
class Angabenkarte extends StatelessWidget {
  const Angabenkarte({
    super.key,
    required this.titel,
    this.kopfaktion,
    this.angaben = const [],
    this.fuss = const [],
    this.aktionen = const [],
  });

  final String titel;

  /// Rechts neben dem Titel; passt sie dort nicht hin, steht sie darunter.
  final Widget? kopfaktion;
  final List<Angabe> angaben;

  /// Texte und Bänder unter den Zeilen.
  final List<Widget> fuss;

  /// Knöpfe ganz unten, von links nach rechts.
  final List<Widget> aktionen;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Mass.abstand20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Auch ohne Knopf so hoch wie mit: Neben einer Karte mit Knopf
            // stehen Titel und Zeilen dann auf gleicher Höhe.
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: Row(
                children: [
                  Expanded(
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: Mass.abstand12,
                      runSpacing: Mass.abstand8,
                      children: [
                        Text(
                          titel,
                          style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                        ),
                        ?kopfaktion,
                      ],
                    ),
                  ),
                ],
              ),
            ),
            for (final angabe in angaben) ...[
              const SizedBox(height: Mass.abstand4),
              _Angabenzeile(angabe),
            ],
            for (final teil in fuss) ...[const SizedBox(height: Mass.abstand8), teil],
            if (aktionen.isNotEmpty) ...[
              const SizedBox(height: Mass.abstand8),
              Wrap(
                spacing: Mass.abstand8,
                runSpacing: Mass.abstand8,
                children: aktionen,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Angabenzeile extends StatelessWidget {
  const _Angabenzeile(this.angabe);

  final Angabe angabe;

  /// Breite des längsten Worts der Bezeichnung; geschützte Leerzeichen trennen
  /// nicht. Schmaler bräche sie mitten im Wort um.
  double _laengstesWort(BuildContext context, TextStyle? stil) {
    final maler = TextPainter(
      text: TextSpan(
        text: angabe.bezeichnung,
        style: DefaultTextStyle.of(context).style.merge(stil),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final breite = maler.minIntrinsicWidth;
    maler.dispose();
    return breite.ceilToDouble();
  }

  /// So breit darf der Wert werden: höchstens drei Fünftel, und weniger, wenn
  /// sonst ein Wort der Bezeichnung zerrisse – zwei Fünftel behält er immer.
  double _wertbreite(BuildContext context, double breite, TextStyle? stil) {
    final zeichen = angabe.info == null ? 0 : Infozeichen.flaeche;
    final rest = breite - Mass.abstand12 - zeichen - _laengstesWort(context, stil);
    return rest.clamp(breite * 0.4, breite * 0.6);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final stil = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final wertstil = angabe.betont ? text.titleMedium : text.labelLarge;
    final wert = Text(
      angabe.wert,
      textAlign: TextAlign.end,
      style: wertstil?.copyWith(color: AppFarben.textPrimaer),
    );
    return Container(
      constraints: const BoxConstraints(minHeight: Kennzahlzeile.hoehe),
      padding: const EdgeInsets.symmetric(vertical: Mass.abstand4),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppFarben.rahmenStandard)),
      ),
      child: LayoutBuilder(
        builder: (context, grenzen) => Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      angabe.bezeichnung,
                      // Umbrochen nur so breit wie die längste Zeile: Das
                      // Infozeichen bleibt am Text, statt an den Rand der
                      // Spalte zu rutschen.
                      textWidthBasis: TextWidthBasis.longestLine,
                      style: stil,
                    ),
                  ),
                  if (angabe.info case final info?) Infozeichen(info),
                ],
              ),
            ),
            const SizedBox(width: Mass.abstand12),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: _wertbreite(context, grenzen.maxWidth, stil),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (angabe.kennzeichen case (final typ, final kennzeichen))
                    Wrap(
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: Mass.abstand8,
                      runSpacing: Mass.abstand4,
                      children: [wert, StatusChip(typ: typ, text: kennzeichen)],
                    )
                  else
                    wert,
                  if (angabe.klein case final klein?)
                    for (final zeile in klein.split('\n')) ...[
                      const SizedBox(height: 2),
                      Text(
                        zeile,
                        textAlign: TextAlign.end,
                        style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                      ),
                    ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
