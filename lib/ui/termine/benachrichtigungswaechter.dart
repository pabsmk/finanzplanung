import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../app/benachrichtigungsdienst.dart';
import '../../core/excel/datum.dart';
import '../shell/app_shell.dart';
import '../shell/modul.dart';
import 'benachrichtigungen_anbieter.dart';

/// Hält die bei Windows vorgemerkten Erinnerungen auf dem Stand der
/// Terminliste und öffnet „Termine & Fristen“, wenn jemand eine
/// Benachrichtigung anklickt. Umschließt die App, damit das unabhängig vom
/// gerade gezeigten Modul geschieht. Hält außerdem den Stichtag auf dem Stand
/// der Uhr, wenn die App über Tage offen bleibt.
class Benachrichtigungswaechter extends ConsumerStatefulWidget {
  const Benachrichtigungswaechter({super.key, required this.child});

  final Widget child;

  /// Nach einer Änderung wartet der Abgleich kurz, damit mehrere Änderungen
  /// hintereinander nur einmal bei Windows ankommen.
  static const wartezeit = Duration(seconds: 2);

  @override
  ConsumerState<Benachrichtigungswaechter> createState() => _BenachrichtigungswaechterState();
}

class _BenachrichtigungswaechterState extends ConsumerState<Benachrichtigungswaechter> {
  Timer? _verzoegerung;
  Timer? _takt;
  late final AppLifecycleListener _beobachter;
  bool _gestartet = false;

  /// Was zuletzt vorgemerkt wurde – ein unveränderter Plan geht nicht erneut an Windows.
  String? _stand;

  @override
  void initState() {
    super.initState();
    ref.read(benachrichtigungsdienstProvider).starten(onGeoeffnet: _termineOeffnen).then((_) {
      _gestartet = true;
      _abgleichen();
    });
    // Mit der Zeit rücken weitere Termine in den geplanten Zeitraum.
    _takt = Timer.periodic(const Duration(hours: 1), (_) => _zeitPruefen());
    // Nach dem Standby kommt der Takt verspätet – das Fenster aber nach vorn.
    _beobachter = AppLifecycleListener(onResume: _zeitPruefen);
  }

  @override
  void dispose() {
    _verzoegerung?.cancel();
    _takt?.cancel();
    _beobachter.dispose();
    super.dispose();
  }

  /// Die Zeit ist weitergelaufen: Zeigt die Uhr einen anderen Tag als der
  /// Stichtag, erneuert er sich – und mit ihm Terminliste, Dashboard und alle
  /// Module. Der Erinnerungsplan rechnet in jedem Fall mit der neuen Uhrzeit.
  void _zeitPruefen() {
    if (!mounted) return;
    if (nurDatum(ref.read(uhrProvider)()) != ref.read(stichtagProvider)) {
      ref.invalidate(stichtagProvider);
    }
    ref.invalidate(erinnerungsplanProvider);
  }

  void _termineOeffnen() {
    if (mounted) ref.read(ausgewaehltesModulProvider.notifier).waehle(Modul.termine);
  }

  Future<void> _abgleichen() async {
    if (!mounted || !_gestartet) return;
    final dienst = ref.read(benachrichtigungsdienstProvider);
    final plan = ref.read(erinnerungsplanProvider).value;
    if (!dienst.verfuegbar || plan == null) return;
    final stand = [
      for (final e in plan) '${e.zeitpunkt.toIso8601String()}|${e.titel}|${e.text}',
    ].join('\n');
    if (stand == _stand) return;
    _stand = stand;
    try {
      await dienst.vormerken(plan);
    } catch (_) {
      // Beim nächsten Anlass noch einmal versuchen.
      _stand = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(erinnerungsplanProvider, (_, _) {
      _verzoegerung?.cancel();
      _verzoegerung = Timer(Benachrichtigungswaechter.wartezeit, _abgleichen);
    });
    return widget.child;
  }
}
