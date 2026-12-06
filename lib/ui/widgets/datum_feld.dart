import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';

/// Liest das Datum eines Eingabefelds; ein fehlendes Jahr ist das des
/// Stichtags. Für Rückrufe – im `build` stattdessen das Jahr aus
/// `ref.watch(stichtagProvider)` an [datumAusText] geben.
DateTime? datumAusFeld(WidgetRef ref, String text) =>
    datumAusText(text, jahr: ref.read(stichtagProvider).year);

/// Eingabefeld für ein Datum (Figma-Baustein „Eingabefeld“, Art Datum):
/// Eingabe als `TT.MM.JJJJ` oder Auswahl im Kalender. Kurz geht auch: „5.12.“
/// meint den 5. Dezember des laufenden Jahres, „5.12.26“ den 05.12.2026.
/// Beim Verlassen des Feldes steht das Datum ausgeschrieben da.
///
/// Einziger Baustein, der einen Anbieter liest: Das laufende Jahr und „heute“
/// im Kalender sind der Stichtag.
class DatumFeld extends ConsumerStatefulWidget {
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

  @override
  ConsumerState<DatumFeld> createState() => _DatumFeldState();
}

class _DatumFeldState extends ConsumerState<DatumFeld> {
  late final _fokus = FocusNode()..addListener(_ausschreiben);

  @override
  void dispose() {
    _fokus.removeListener(_ausschreiben);
    _fokus.dispose();
    super.dispose();
  }

  /// Schreibt eine Kurzform beim Verlassen aus, damit das ergänzte Jahr
  /// sichtbar wird; Unlesbares bleibt stehen, wie es getippt ist.
  void _ausschreiben() {
    if (!mounted || _fokus.hasFocus) return;
    final datum = datumAusFeld(ref, widget.controller.text);
    if (datum == null) return;
    final voll = datumText(datum);
    if (widget.controller.text != voll) widget.controller.text = voll;
  }

  Future<void> _waehlen() async {
    final stichtag = ref.read(stichtagProvider);
    final start = datumAusFeld(ref, widget.controller.text) ?? widget.kalenderStart;
    // showDatePicker scheitert an einem Starttag außerhalb der Grenzen – etwa
    // an einem Geburtsdatum vor 1990, das schon im Feld steht.
    final frueheste = DateTime.utc(1900);
    final spaeteste = DateTime.utc(2100, 12, 31);
    final gewaehlt = await showDatePicker(
      context: context,
      initialDate: start,
      firstDate: start.isBefore(frueheste) ? start : frueheste,
      lastDate: start.isAfter(spaeteste) ? start : spaeteste,
      currentDate: stichtag,
    );
    if (gewaehlt != null) widget.controller.text = datumText(gewaehlt);
  }

  @override
  Widget build(BuildContext context) {
    final jahr = ref.watch(stichtagProvider).year;
    return TextFormField(
      controller: widget.controller,
      focusNode: _fokus,
      keyboardType: TextInputType.datetime,
      decoration: InputDecoration(
        labelText: widget.bezeichnung,
        hintText: 'TT.MM.JJJJ',
        helperText: widget.hilfe,
        suffixIcon: IconButton(
          tooltip: 'Kalender öffnen',
          icon: const Icon(Icons.calendar_month_outlined, size: 20),
          onPressed: _waehlen,
        ),
      ),
      validator: (text) {
        final t = (text ?? '').trim();
        if (t.isEmpty) return widget.pflicht ? 'Bitte ein Datum angeben' : null;
        final datum = datumAusText(t, jahr: jahr);
        if (datum == null) return 'Datum als TT.MM.JJJJ';
        return widget.pruefen?.call(datum);
      },
    );
  }
}
