import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../design/tokens.dart';
import '../shell/app_shell.dart';
import '../shell/modul.dart';

/// Was eine Seite statt ihrer Liste zeigt, wenn das Planjahr in den
/// Einstellungen nicht lesbar ist: den Satz dazu und den Weg dorthin, wo es
/// sich wieder eintragen lässt.
class Planjahrfehler extends ConsumerWidget {
  const Planjahrfehler({super.key, required this.fehler});

  final PlanjahrUnlesbar fehler;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$fehler',
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
            ),
            const SizedBox(height: Mass.abstand16),
            OutlinedButton(
              onPressed: () =>
                  ref.read(ausgewaehltesModulProvider.notifier).waehle(Modul.einstellungen),
              child: const Text('Zu den Einstellungen'),
            ),
          ],
        ),
      ),
    );
  }
}
