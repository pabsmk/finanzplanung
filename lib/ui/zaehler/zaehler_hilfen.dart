import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../design/tokens.dart';

/// Pfeil der Auswahlfelder.
const auswahlpfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Menge mit Einheit, z. B. `46.585 kWh`; [ganz] rundet auf ganze Einheiten.
String mengeText(double wert, String einheit, {bool ganz = false}) =>
    '${zahlKurz(ganz ? wert.roundToDouble() : wert)}${einheit.isEmpty ? '' : ' $einheit'}';

/// Prüft ein Zahlenfeld: lesbar und nicht negativ; leer nur ohne [pflicht].
String? zahlPruefen(String? text, {bool pflicht = true}) {
  if (!pflicht && (text ?? '').trim().isEmpty) return null;
  final zahl = zahlAusText(text ?? '');
  if (zahl == null) return 'Bitte eine Zahl angeben';
  return zahl < 0 ? 'Der Wert darf nicht negativ sein' : null;
}

/// Zahl für ein Eingabefeld; `null` bleibt leer.
String zahlFuerFeld(double? wert) => wert == null ? '' : zahlGenau(wert);

/// Eingabefeld für eine Zahl.
class Zahlenfeld extends StatelessWidget {
  const Zahlenfeld({
    super.key,
    required this.controller,
    required this.bezeichnung,
    this.einheit,
    this.pflicht = false,
    this.autofocus = false,
    this.hilfe,
  });

  final TextEditingController controller;
  final String bezeichnung;
  final String? einheit;
  final bool pflicht;
  final bool autofocus;

  /// Erklärung unter dem Feld.
  final String? hilfe;

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        autofocus: autofocus,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: bezeichnung,
          suffixText: (einheit ?? '').isEmpty ? null : einheit,
          helperText: hilfe,
          helperMaxLines: 2,
        ),
        validator: (t) => zahlPruefen(t, pflicht: pflicht),
      );
}

/// Auswahl eines Zählers oder Vorrats.
class Zaehlerauswahl extends StatelessWidget {
  const Zaehlerauswahl({
    super.key,
    required this.zaehler,
    required this.gewaehlt,
    required this.onChanged,
    this.bezeichnung = 'Zähler',
  });

  final List<ZaehlerZeile> zaehler;
  final int gewaehlt;

  /// `null`: Die Auswahl steht fest, etwa beim Bearbeiten.
  final ValueChanged<int>? onChanged;
  final String bezeichnung;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<int>(
        isExpanded: true,
        icon: auswahlpfeil,
        initialValue: gewaehlt,
        decoration: InputDecoration(labelText: bezeichnung),
        items: [
          for (final z in zaehler)
            DropdownMenuItem(value: z.id, child: Text(z.name, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: onChanged == null ? null : (id) => id == null ? null : onChanged!(id),
      );
}

/// Kleiner erklärender Text unter den Feldern eines Dialogs, z. B. eine
/// Zusammenfassung der Eingaben.
class Dialogfusstext extends StatelessWidget {
  const Dialogfusstext(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Mass.abstand20),
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer),
        ),
      );
}

/// Fragt nach, bevor etwas gelöscht wird.
Future<bool> loeschenBestaetigen(BuildContext context, String titel, String was) async {
  final bestaetigt = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(titel),
      content: Text(was),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Abbrechen'),
        ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: AppFarben.statusKritisch),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Löschen'),
        ),
      ],
    ),
  );
  return bestaetigt ?? false;
}
