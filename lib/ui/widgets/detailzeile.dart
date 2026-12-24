import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import 'status_chip.dart';

/// Figma-Baustein „Einstellungen/Zeile“: Titel, Erklärung, Wert und Pfeil,
/// vor dem Wert wahlweise ein Status-Chip.
class Detailzeile extends StatelessWidget {
  const Detailzeile({
    super.key,
    required this.titel,
    required this.beschreibung,
    this.onTap,
    this.wert = '',
    this.letzte = false,
    this.status,
    this.umbrechen = false,
  });

  final String titel;
  final String beschreibung;
  final String wert;
  /// Ohne [onTap] ist die Zeile nur Anzeige und trägt keinen Pfeil.
  final VoidCallback? onTap;

  /// Die letzte Zeile der Karte braucht keine Trennlinie.
  final bool letzte;

  /// Steht vor dem Wert; die Erklärung weicht ihm und wird gekürzt.
  final StatusChip? status;

  /// Eine lange Erklärung bricht um, statt mit „…“ zu enden; die Zeile wächst mit.
  final bool umbrechen;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    return InkWell(
      onTap: onTap,
      child: Container(
        height: umbrechen ? null : 64,
        constraints: umbrechen ? const BoxConstraints(minHeight: 64) : null,
        padding: const EdgeInsets.symmetric(horizontal: Mass.abstand20),
        decoration: BoxDecoration(
          border: letzte
              ? null
              : const Border(bottom: BorderSide(color: AppFarben.rahmenStandard)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(titel, maxLines: 1, overflow: TextOverflow.ellipsis, style: betont),
                  const SizedBox(height: 2),
                  Text(
                    beschreibung,
                    maxLines: umbrechen ? null : 1,
                    overflow: umbrechen ? null : TextOverflow.ellipsis,
                    style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                  ),
                ],
              ),
            ),
            if (status case final status?) ...[
              const SizedBox(width: Mass.abstand16),
              status,
            ],
            const SizedBox(width: Mass.abstand16),
            Text(wert, style: betont),
            const SizedBox(width: Mass.abstand16),
            if (onTap == null)
              const SizedBox(width: 20)
            else
              const Icon(Icons.chevron_right, size: 20, color: AppFarben.textTertiaer),
          ],
        ),
      ),
    );
  }
}
