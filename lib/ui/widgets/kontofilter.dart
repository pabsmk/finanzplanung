import 'package:material_ui/material_ui.dart';

import '../../data/db/datenbank.dart';
import '../design/tokens.dart';
import '../haushaltsbuch/konten_anbieter.dart';

/// Der Filter, der wirklich gilt: `null` („Alle Konten“), wenn [gewaehlt] auf
/// ein Konto zeigt, das [konten] nicht enthält, oder wenn es weniger als zwei
/// Konten gibt; sonst [gewaehlt]. Ein geschlossenes Konto bleibt gewählt.
/// Nur mit der geladenen Kontenliste aufrufen – solange sie lädt, bleibt der
/// Filter, wie er ist.
int? wirksamerKontofilter(List<KontoZeile> konten, int? gewaehlt) {
  if (gewaehlt == null || konten.length < 2) return null;
  return konten.any((k) => k.id == gewaehlt) ? gewaehlt : null;
}

/// Auswahl eines Kontos über einer Liste: „Konto: Alle Konten“ bzw.
/// „Konto: “ und der Name, aufgeklappt „Alle Konten“ und alle Konten nach ihrer
/// Reihenfolge, geschlossene gedämpft. Der gewählte Eintrag trägt einen Haken.
/// Wie die Filterzeile umbricht, regelt der Ort, der ihn zeigt.
class Kontofilter extends StatelessWidget {
  const Kontofilter({
    super.key,
    required this.konten,
    required this.gewaehlt,
    required this.onGewaehlt,
    this.onOffen,
  });

  final List<KontoZeile> konten;

  /// Die id des gewählten Kontos; `null` für „Alle Konten“.
  final int? gewaehlt;
  final ValueChanged<int?> onGewaehlt;

  /// Meldet, ob das Menü gerade aufgeklappt ist. Es ist keine eigene Seite,
  /// deshalb hält die Prüfung auf offene Dialoge die Kürzel hier nicht auf.
  final ValueChanged<bool>? onOffen;

  /// Größte Breite der Beschriftung; ein längerer Name endet mit „…“.
  static const beschriftungBreite = 280.0;

  static const _haken = 20.0;

  @override
  Widget build(BuildContext context) {
    final sortiert = [...konten]..sort((a, b) {
        final p = a.position.compareTo(b.position);
        return p != 0 ? p : a.id.compareTo(b.id);
      });
    final wirksam = wirksamerKontofilter(sortiert, gewaehlt);
    final konto = wirksam == null ? null : sortiert.firstWhere((k) => k.id == wirksam);
    final name = konto?.name ?? 'Alle Konten';

    Widget eintrag(int? id, String text, {bool gedaempft = false}) => MenuItemButton(
          leadingIcon: id == wirksam
              ? const Icon(Icons.check, size: _haken)
              : const SizedBox(width: _haken, height: _haken),
          onPressed: () => onGewaehlt(id),
          child: Text(
            text,
            style: gedaempft ? const TextStyle(color: AppFarben.textTertiaer) : null,
          ),
        );

    final beschriftung = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: beschriftungBreite),
      child: Text('Konto: $name', maxLines: 1, overflow: TextOverflow.ellipsis, softWrap: false),
    );
    return MenuAnchor(
      onOpen: () => onOffen?.call(true),
      onClose: () => onOffen?.call(false),
      builder: (context, menue, _) => OutlinedButton.icon(
        onPressed: () => menue.isOpen ? menue.close() : menue.open(),
        iconAlignment: IconAlignment.end,
        icon: const Icon(Icons.keyboard_arrow_down, size: 20),
        label: konto == null ? beschriftung : Tooltip(message: konto.name, child: beschriftung),
      ),
      menuChildren: [
        eintrag(null, 'Alle Konten'),
        for (final k in sortiert)
          eintrag(k.id, kontoAnzeige(k), gedaempft: k.geschlossenAm != null),
      ],
    );
  }
}
