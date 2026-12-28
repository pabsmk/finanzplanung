import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

/// Kopfzeile eines Modul-Screens: Titel, eine Zeile Zusammenfassung und
/// rechts die Aktionen (Figma: „Kopfzeile“).
class Modulkopf extends StatelessWidget {
  const Modulkopf({
    super.key,
    required this.titel,
    required this.untertitel,
    this.aktionen = const [],
    this.untertitelEigeneZeile = false,
  });

  final String titel;
  final String untertitel;

  /// Buttons von links nach rechts; die Hauptaktion steht zuletzt.
  final List<Widget> aktionen;

  /// Der Untertitel steht in einer eigenen Zeile unter Titel und Aktionen,
  /// über die volle Breite – für lange Untertitel neben vielen Knöpfen.
  final bool untertitelEigeneZeile;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    if (untertitelEigeneZeile) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  titel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
                ),
              ),
              for (final aktion in aktionen) ...[const SizedBox(width: Mass.abstand16), aktion],
            ],
          ),
          const SizedBox(height: Mass.abstand4),
          Text(
            untertitel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
          ),
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                titel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
              ),
              const SizedBox(height: Mass.abstand4),
              Text(
                untertitel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
              ),
            ],
          ),
        ),
        for (final aktion in aktionen) ...[const SizedBox(width: Mass.abstand16), aktion],
      ],
    );
  }
}

/// Karte für ein Modul ohne Daten: erklärt den ersten Schritt und bietet ihn
/// direkt an (Figma: „Verträge · Leerzustand“).
class Leerzustand extends StatelessWidget {
  const Leerzustand({
    super.key,
    required this.icon,
    required this.titel,
    required this.erklaerung,
    required this.aktion,
    required this.onAktion,
    this.aktionIcon = Icons.add,
    this.zweiteAktion,
    this.onZweiteAktion,
    this.sperrgrund,
  });

  final IconData icon;
  final String titel;
  final String erklaerung;

  /// Beschriftung des Buttons.
  final String aktion;
  final VoidCallback onAktion;

  /// Icon des Buttons – das Plus fürs Anlegen, sonst passend zur Aktion.
  final IconData aktionIcon;

  /// Beschriftung eines zweiten Buttons neben dem ersten; er erscheint nur
  /// zusammen mit [onZweiteAktion].
  final String? zweiteAktion;
  final VoidCallback? onZweiteAktion;

  /// Warum gerade nichts geht: Dann sind beide Buttons ausgegraut, und der Grund
  /// steht als Tooltip daran. Der zweite erscheint auch ohne [onZweiteAktion].
  final String? sperrgrund;

  Widget _mitGrund(Widget knopf) => switch (sperrgrund) {
        null => knopf,
        final grund => Tooltip(message: grund, child: knopf),
      };

  @override
  Widget build(BuildContext context) {
    final gesperrt = sperrgrund != null;
    final knopf = _mitGrund(FilledButton.icon(
      onPressed: gesperrt ? null : onAktion,
      icon: Icon(aktionIcon, size: 20),
      label: Text(aktion),
    ));
    final zweite = zweiteAktion;
    final text = Theme.of(context).textTheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 640),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Mass.abstand32, vertical: 56),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: const BoxDecoration(
                  color: AppFarben.sekundaerContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 20, color: AppFarben.aufSekundaerContainer),
              ),
              const SizedBox(height: Mass.abstand12),
              Text(titel, style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer)),
              const SizedBox(height: Mass.abstand12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Text(
                  erklaerung,
                  textAlign: TextAlign.center,
                  style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                ),
              ),
              const SizedBox(height: Mass.abstand12),
              if (zweite != null && (onZweiteAktion != null || gesperrt))
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: Mass.abstand8,
                  runSpacing: Mass.abstand8,
                  children: [
                    knopf,
                    _mitGrund(OutlinedButton(
                      onPressed: gesperrt ? null : onZweiteAktion,
                      child: Text(zweite),
                    )),
                  ],
                )
              else
                knopf,
            ],
          ),
        ),
      ),
    );
  }
}
