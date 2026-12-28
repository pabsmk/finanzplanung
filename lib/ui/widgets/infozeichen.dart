import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

/// Ein „i“ im Kreis, das seinen Text als Tooltip zeigt: beim Überfahren, beim
/// Anklicken und mit der Eingabe- oder Leertaste. Beim Anklicken und mit der
/// Taste bleibt er stehen, auch wenn die Maus noch einmal darüberfährt – lange
/// Texte wollen in Ruhe gelesen sein. Er schließt sich, wenn man woanders
/// hinklickt, mit Tab weitergeht, die Seite rollt oder Escape drückt; einen
/// Dialog darunter schließt erst das nächste Escape. Da immer nur ein Tooltip
/// offen ist, löst ihn auch der nächste ab, über den die Maus fährt.
///
/// Das Zeichen ist 16 groß, die Fläche zum Treffen 24. Die 4 Rand darum sind
/// zugleich der Abstand zur Bezeichnung: Es gehört ohne weiteren Abstand
/// direkt hinter den Text.
class Infozeichen extends StatelessWidget {
  const Infozeichen(this.text, {super.key});

  final String text;

  /// Breite und Höhe der Fläche zum Treffen.
  static const double flaeche = 24;

  @override
  Widget build(BuildContext context) => _Zeichen(text);
}

class _Zeichen extends StatefulWidget {
  const _Zeichen(this.text);

  final String text;

  @override
  State<_Zeichen> createState() => _ZeichenState();
}

class _ZeichenState extends State<_Zeichen> {
  final _tooltip = GlobalKey<TooltipState>();
  final _knoten = FocusNode();
  ScrollPosition? _rollbereich;

  /// Mit Klick oder Taste geöffnet: Das Verlassen mit der Maus schließt nicht.
  var _festgehalten = false;

  /// Der Fokus kam mit der Tastatur; nur dann zeigt ihn die Umrandung.
  var _umrandet = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _rollbereich?.isScrollingNotifier.removeListener(_gerollt);
    _rollbereich = Scrollable.maybeOf(context)?.position;
    _rollbereich?.isScrollingNotifier.addListener(_gerollt);
  }

  @override
  void dispose() {
    _rollbereich?.isScrollingNotifier.removeListener(_gerollt);
    _knoten.dispose();
    super.dispose();
  }

  void _oeffne() {
    // Ohne den Fokus bekäme das Zeichen nicht mit, dass man nach einem Klick
    // mit Tab weitergeht. Er wechselt sofort: Ein anderes Zeichen, das ihn
    // dabei verliert, schließt seinen Text, bevor dieser hier aufgeht.
    if (!_knoten.hasFocus) {
      _knoten.requestFocus();
      FocusManager.instance.applyFocusChangesIfNeeded();
      _umrandet = false;
    }
    setState(() => _festgehalten = true);
    _tooltip.currentState?.ensureTooltipVisible();
  }

  void _schliesse() {
    if (!_festgehalten) return;
    Tooltip.dismissAllToolTips();
    setState(() => _festgehalten = false);
  }

  /// Der Text wanderte sonst ohne sein Zeichen über den Rand des Rollbereichs.
  void _gerollt() {
    if (_rollbereich?.isScrollingNotifier.value ?? false) _schliesse();
  }

  /// Kommt vor dem Tooltip selbst an die Reihe. War er zu, öffnet ihn das
  /// Überfahren; dann schließt ihn auch das Verlassen.
  void _ueberfahren() {
    final warZu = _tooltip.currentState?.ensureTooltipVisible() ?? false;
    if (warZu && _festgehalten) setState(() => _festgehalten = false);
  }

  void _fokusGewechselt(bool fokus) {
    if (!mounted) return;
    if (!fokus) _schliesse();
    setState(() => _umrandet = fokus);
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => _ueberfahren(),
        child: Tooltip(
          key: _tooltip,
          message: widget.text,
          // Der Klick kommt vom Zeichen selbst: Der Tooltip öffnet von sich aus
          // nur bei Berührung, ein Mausklick schlösse ihn.
          triggerMode: TooltipTriggerMode.manual,
          // Verlässt die Maus einen festgehaltenen Text, bleibt er stehen.
          exitDuration: _festgehalten ? const Duration(days: 1) : null,
          // Vorlesehilfen bekommen den Text schon als Beschriftung des Zeichens.
          excludeFromSemantics: true,
          constraints: const BoxConstraints(maxWidth: 360),
          padding: const EdgeInsets.symmetric(horizontal: Mass.abstand8, vertical: 6),
          textStyle: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.aufPrimaer),
          child: _knopf(),
        ),
      );

  Widget _knopf() => Semantics(
        container: true,
        button: true,
        label: widget.text,
        child: InkWell(
          focusNode: _knoten,
          onTap: _oeffne,
          onFocusChange: _fokusGewechselt,
          customBorder: const CircleBorder(),
          // Den Fokus zeigt die Umrandung, nicht dieselbe Fläche wie beim Überfahren.
          focusColor: Colors.transparent,
          child: Container(
            width: Infozeichen.flaeche,
            height: Infozeichen.flaeche,
            alignment: Alignment.center,
            foregroundDecoration: _umrandet
                ? BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: AppFarben.primaer, width: 2),
                  )
                : null,
            child: const Icon(Icons.info_outline, size: 16, color: AppFarben.textTertiaer),
          ),
        ),
      );
}
