import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';

/// Eingabefeld für ein Datum (Figma-Baustein „Eingabefeld“, Art Datum):
/// Eingabe als `TT.MM.JJJJ` oder Auswahl im Kalender.
class DatumFeld extends StatelessWidget {
  const DatumFeld({
    super.key,
    required this.controller,
    required this.bezeichnung,
    required this.kalenderStart,
    this.pflicht = false,
    this.pruefen,
    this.hilfe,
  });

  final TextEditingController controller;
  final String bezeichnung;

  /// Tag, den der Kalender zeigt, solange das Feld leer oder ungültig ist.
  final DateTime kalenderStart;
  final bool pflicht;

  /// Zusätzliche Prüfung eines gültigen Datums; liefert den Fehlertext oder
  /// `null`.
  final String? Function(DateTime datum)? pruefen;

  /// Erklärung unter dem Feld.
  final String? hilfe;

  Future<void> _waehlen(BuildContext context) async {
    final gewaehlt = await showDatePicker(
      context: context,
      initialDate: datumAusText(controller.text) ?? kalenderStart,
      firstDate: DateTime.utc(1990),
      lastDate: DateTime.utc(2100, 12, 31),
    );
    if (gewaehlt != null) controller.text = datumText(gewaehlt);
  }

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      keyboardType: TextInputType.datetime,
      decoration: InputDecoration(
        labelText: bezeichnung,
        hintText: 'TT.MM.JJJJ',
        helperText: hilfe,
        suffixIcon: IconButton(
          tooltip: 'Kalender öffnen',
          icon: const Icon(Icons.calendar_month_outlined, size: 20),
          onPressed: () => _waehlen(context),
        ),
      ),
      validator: (text) {
        final t = (text ?? '').trim();
        if (t.isEmpty) return pflicht ? 'Bitte ein Datum angeben' : null;
        final datum = datumAusText(t);
        if (datum == null) return 'Datum als TT.MM.JJJJ';
        return pruefen?.call(datum);
      },
    );
  }
}
