import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import 'hinweisband.dart';
import 'status_chip.dart';

/// Größte Breite des Textes einer Rückfrage: 480 Dialogbreite ohne den
/// Innenabstand. Längere Texte laufen sonst zu einer einzigen breiten Zeile
/// aus, und die Rückfrage wird fast so breit wie das Fenster.
const rueckfrageTextbreite = 480 - 2 * Mass.abstand24;

/// Ein weiteres Band einer Rückfrage. Mit [nurMitKaestchen] steht es nur,
/// solange das Kästchen der Rückfrage angehakt ist – es gehört zu dem, was
/// das Kästchen mitnimmt.
class Rueckfragehinweis {
  const Rueckfragehinweis(this.typ, this.text, {this.nurMitKaestchen = false});

  final StatusTyp typ;
  final String text;
  final bool nurMitKaestchen;
}

/// Ein Kästchen zwischen Text und Bändern einer Rückfrage. Die Rückfrage
/// schreibt [wert] bei jedem Umschalten; der Aufrufer liest ihn, nachdem sie
/// `true` geliefert hat.
class Rueckfragekaestchen {
  Rueckfragekaestchen(this.text, {bool vorgabe = true}) : wert = vorgabe;

  final String text;
  bool wert;
}

/// Rückfrage vor einer Aktion (Figma: „Ablesung trotzdem speichern?“) mit den
/// Textknöpfen „Abbrechen“ und [bestaetigen]; [kritisch] färbt den zweiten rot.
/// Mit [gefuellt] ist der zweite ein gefüllter Knopf – in der Hauptfarbe, mit
/// [kritisch] in Rot. Das hebt eine Rückfrage heraus, die mehr mitnimmt, als
/// die Zeile zeigt, an der sie ausgelöst wurde.
/// Ein [hinweis] steht als Band vom Typ [hinweisTyp] unter dem Text, danach
/// die [hinweise] in ihrer Reihenfolge. Ein [kaestchen] steht zwischen Text
/// und Bändern.
/// `true` nur, wenn bestätigt wurde – Escape und ein Klick daneben brechen ab.
Future<bool> rueckfrage(
  BuildContext context, {
  required String titel,
  required String text,
  required String bestaetigen,
  bool kritisch = false,
  bool gefuellt = false,
  String? hinweis,
  StatusTyp hinweisTyp = StatusTyp.info,
  List<Rueckfragehinweis> hinweise = const [],
  Rueckfragekaestchen? kaestchen,
}) async {
  // Mit Kästchen baut der ganze Inhalt bei jedem Umschalten neu, weil Bänder
  // mit [Rueckfragehinweis.nurMitKaestchen] erscheinen und verschwinden.
  Widget inhalt(StateSetter setState) {
    final baender = [
      if (hinweis != null) Hinweisband(typ: hinweisTyp, text: hinweis),
      for (final h in hinweise)
        if (!h.nurMitKaestchen || (kaestchen?.wert ?? false))
          Hinweisband(typ: h.typ, text: h.text),
    ];
    if (kaestchen == null && baender.isEmpty) return Text(text);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(text),
        if (kaestchen != null) ...[
          const SizedBox(height: Mass.abstand16),
          CheckboxListTile(
            value: kaestchen.wert,
            onChanged: (wert) => setState(() => kaestchen.wert = wert ?? false),
            title: Text(kaestchen.text),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            dense: true,
          ),
        ],
        if (baender.isNotEmpty) const SizedBox(height: Mass.abstand16),
        for (final (i, band) in baender.indexed) ...[
          if (i > 0) const SizedBox(height: Mass.abstand8),
          band,
        ],
      ],
    );
  }

  final bestaetigt = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      // Mit Kästchen und mehreren Bändern kann der Inhalt höher werden als ein
      // kleines Fenster; dann rollt er. Ohne beides bleibt der Dialog wie immer.
      scrollable: kaestchen != null || hinweise.isNotEmpty,
      title: Text(titel),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: rueckfrageTextbreite),
        child: kaestchen == null
            ? inhalt((_) {})
            : StatefulBuilder(builder: (context, setState) => inhalt(setState)),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Abbrechen'),
        ),
        if (gefuellt)
          FilledButton(
            style: kritisch
                ? FilledButton.styleFrom(
                    backgroundColor: AppFarben.statusKritisch,
                    foregroundColor: AppFarben.aufPrimaer,
                  )
                : null,
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(bestaetigen),
          )
        else
          TextButton(
            style:
                kritisch ? TextButton.styleFrom(foregroundColor: AppFarben.statusKritisch) : null,
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(bestaetigen),
          ),
      ],
    ),
  );
  return bestaetigt ?? false;
}

/// Fragt nach, bevor etwas gelöscht wird: [titel] wie „Buchung löschen?“,
/// [was] sagt, was verschwindet; ein [hinweis] und die [hinweise] stehen als
/// Bänder darunter, ein [kaestchen] dazwischen – wie bei [rueckfrage]. Mit
/// [gefuellt] ist „Löschen“ ein gefüllter roter Knopf.
Future<bool> loeschenBestaetigen(
  BuildContext context,
  String titel,
  String was, {
  bool gefuellt = false,
  String? hinweis,
  StatusTyp hinweisTyp = StatusTyp.info,
  List<Rueckfragehinweis> hinweise = const [],
  Rueckfragekaestchen? kaestchen,
}) =>
    rueckfrage(
      context,
      titel: titel,
      text: was,
      bestaetigen: 'Löschen',
      kritisch: true,
      gefuellt: gefuellt,
      hinweis: hinweis,
      hinweisTyp: hinweisTyp,
      hinweise: hinweise,
      kaestchen: kaestchen,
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
