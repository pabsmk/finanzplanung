import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import 'hinweisband.dart';
import 'status_chip.dart';

/// Größte Breite des Textes einer Rückfrage: 480 Dialogbreite ohne den
/// Innenabstand. Längere Texte laufen sonst zu einer einzigen breiten Zeile
/// aus, und die Rückfrage wird fast so breit wie das Fenster.
const rueckfrageTextbreite = 480 - 2 * Mass.abstand24;

/// Rückfrage vor einer Aktion (Figma: „Ablesung trotzdem speichern?“) mit den
/// Textknöpfen „Abbrechen“ und [bestaetigen]; [kritisch] färbt den zweiten rot.
/// Ein [hinweis] steht als Band vom Typ [hinweisTyp] unter dem Text.
/// `true` nur, wenn bestätigt wurde – Escape und ein Klick daneben brechen ab.
Future<bool> rueckfrage(
  BuildContext context, {
  required String titel,
  required String text,
  required String bestaetigen,
  bool kritisch = false,
  String? hinweis,
  StatusTyp hinweisTyp = StatusTyp.info,
}) async {
  final bestaetigt = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(titel),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: rueckfrageTextbreite),
        child: hinweis == null
            ? Text(text)
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(text),
                  const SizedBox(height: Mass.abstand16),
                  Hinweisband(typ: hinweisTyp, text: hinweis),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Abbrechen'),
        ),
        TextButton(
          style: kritisch ? TextButton.styleFrom(foregroundColor: AppFarben.statusKritisch) : null,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(bestaetigen),
        ),
      ],
    ),
  );
  return bestaetigt ?? false;
}

/// Fragt nach, bevor etwas gelöscht wird: [titel] wie „Buchung löschen?“,
/// [was] sagt, was verschwindet; ein [hinweis] steht als Band darunter.
Future<bool> loeschenBestaetigen(
  BuildContext context,
  String titel,
  String was, {
  String? hinweis,
  StatusTyp hinweisTyp = StatusTyp.info,
}) =>
    rueckfrage(
      context,
      titel: titel,
      text: was,
      bestaetigen: 'Löschen',
      kritisch: true,
      hinweis: hinweis,
      hinweisTyp: hinweisTyp,
    );

/// Fragt nach, ob trotz der [gruende] gespeichert werden soll – eine
/// Rückfrage, keine Sperre. Jeder Grund steht in einem eigenen Absatz.
Future<bool> trotzdemSpeichern(BuildContext context, String titel, List<String> gruende) =>
    rueckfrage(
      context,
      titel: titel,
      text: gruende.join('\n\n'),
      bestaetigen: 'Trotzdem speichern',
    );
