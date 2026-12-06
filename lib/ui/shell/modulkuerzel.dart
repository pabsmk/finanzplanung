import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Merkt sich, was Strg+N und Strg+F im sichtbaren Modul auslösen. Es gilt die
/// zuletzt angemeldete Stelle – beim Modulwechsel meldet sich das neue Modul
/// an, bevor das alte abgebaut ist.
class Modulkuerzelablage {
  final _angemeldet = <_ModulkuerzelState>[];

  /// Löst „Neu“ aus; `false`, wenn das sichtbare Modul nichts dafür anbietet.
  bool neu() => _ausloesen((k) => k.onNeu);

  /// Setzt die Schreibmarke ins Suchfeld; `false` ohne Suchfeld.
  bool suchen() => _ausloesen((k) => k.onSuchen);

  bool _ausloesen(VoidCallback? Function(Modulkuerzel kuerzel) wahl) {
    // Die Rückrufe kommen erst jetzt aus dem Widget – so gilt der Stand des
    // letzten Aufbaus.
    final aktion = _angemeldet.isEmpty ? null : wahl(_angemeldet.last.widget);
    aktion?.call();
    return aktion != null;
  }
}

final modulkuerzelProvider = Provider((ref) => Modulkuerzelablage());

/// Meldet die Aktionen eines Moduls für Strg+N und Strg+F an; steht um dessen
/// Kopfzeile. `null` heißt: Das Kürzel tut hier nichts.
class Modulkuerzel extends ConsumerStatefulWidget {
  const Modulkuerzel({super.key, this.onNeu, this.onSuchen, required this.child});

  /// Was Strg+N tut – dasselbe wie die Hauptaktion „Neu …“ im Kopf.
  final VoidCallback? onNeu;

  /// Was Strg+F tut: die Schreibmarke ins Suchfeld des Moduls setzen.
  final VoidCallback? onSuchen;

  final Widget child;

  @override
  ConsumerState<Modulkuerzel> createState() => _ModulkuerzelState();
}

class _ModulkuerzelState extends ConsumerState<Modulkuerzel> {
  // Beim Abbauen ist ref nicht mehr zu gebrauchen; die Ablage wird deshalb
  // gleich beim Anmelden gemerkt.
  late final Modulkuerzelablage _ablage;

  @override
  void initState() {
    super.initState();
    _ablage = ref.read(modulkuerzelProvider).._angemeldet.add(this);
  }

  @override
  void dispose() {
    _ablage._angemeldet.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
