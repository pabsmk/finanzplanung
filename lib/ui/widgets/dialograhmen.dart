import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

/// Rahmen eines Formulardialogs: Titel, Formular und die Buttons
/// „Löschen“ (optional), „Abbrechen“ und „Speichern“. Statt „Löschen“ kann
/// links eine neutrale Nebenaktion stehen.
class Dialograhmen extends StatelessWidget {
  const Dialograhmen({
    super.key,
    required this.titel,
    required this.formular,
    required this.kinder,
    required this.onSpeichern,
    this.onLoeschen,
    this.loeschenText = 'Löschen',
    this.speichernText = 'Speichern',
    this.nebenaktionText,
    this.onNebenaktion,
    this.breite = 480,
  });

  final String titel;
  final GlobalKey<FormState> formular;
  final List<Widget> kinder;
  final VoidCallback? onSpeichern;
  final VoidCallback? onLoeschen;
  final String loeschenText;

  /// Beschriftung des Hauptbuttons.
  final String speichernText;

  /// Beschriftung einer Nebenaktion links, die nichts löscht, z. B. „Probe
  /// senden“; ohne [onNebenaktion] ist sie ausgegraut.
  final String? nebenaktionText;
  final VoidCallback? onNebenaktion;
  final double breite;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Dialog(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: breite),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Mass.abstand24),
          child: Form(
            key: formular,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(titel, style: text.headlineSmall?.copyWith(color: AppFarben.textPrimaer)),
                const SizedBox(height: Mass.abstand24),
                ...kinder,
                const SizedBox(height: Mass.abstand4),
                Row(
                  children: [
                    if (onLoeschen != null)
                      TextButton(
                        style: TextButton.styleFrom(foregroundColor: AppFarben.statusKritisch),
                        onPressed: onLoeschen,
                        child: Text(loeschenText),
                      ),
                    if (nebenaktionText != null)
                      TextButton(onPressed: onNebenaktion, child: Text(nebenaktionText!)),
                    const Spacer(),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Abbrechen'),
                    ),
                    const SizedBox(width: Mass.abstand8),
                    FilledButton(onPressed: onSpeichern, child: Text(speichernText)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Erklärender Text über den Feldern eines Dialogs.
class Dialoghinweis extends StatelessWidget {
  const Dialoghinweis(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Mass.abstand20),
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
        ),
      );
}
