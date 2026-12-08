import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

/// Figma: „Monatswahl“ – blättert durch Monate bzw. Jahre.
class Zeitraumwahl extends StatelessWidget {
  const Zeitraumwahl({super.key, required this.text, required this.onZurueck, required this.onWeiter});

  final String text;

  /// Ohne Rückruf ist der Pfeil ausgegraut, etwa am ersten wählbaren Jahr.
  final VoidCallback? onZurueck;
  final VoidCallback? onWeiter;

  @override
  Widget build(BuildContext context) {
    Widget pfeil(IconData icon, String hinweis, VoidCallback? onTap) => IconButton(
          tooltip: hinweis,
          visualDensity: VisualDensity.compact,
          icon: Icon(
            icon,
            size: 20,
            color: onTap == null ? AppFarben.textTertiaer : AppFarben.textSekundaer,
          ),
          onPressed: onTap,
        );
    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: AppFarben.flaecheKarte,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppFarben.rahmenStandard),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          pfeil(Icons.chevron_left, 'Zurück', onZurueck),
          SizedBox(
            width: 128,
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(color: AppFarben.textPrimaer),
            ),
          ),
          pfeil(Icons.chevron_right, 'Weiter', onWeiter),
        ],
      ),
    );
  }
}
