import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/updatepruefung.dart';
import '../baufinanzierung/baufinanzierung_screen.dart';
import '../budget/budget_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../einstellungen/einstellungen_screen.dart';
import '../haushaltsbuch/haushaltsbuch_screen.dart';
import '../hilfe/hilfe_screen.dart';
import '../jahresabschluss/jahresabschluss_screen.dart';
import '../steuer/steuer_screen.dart';
import '../jahresplan/jahresplan_screen.dart';
import '../kredite/kredite_screen.dart';
import '../posten/posten_screen.dart';
import '../rente/rente_screen.dart';
import '../termine/termine_screen.dart';
import '../vermoegen/vermoegen_screen.dart';
import '../zaehler/zaehler_screen.dart';
import '../szenarien/szenarien_screen.dart';
import '../versicherungen/versicherungscheck_screen.dart';
import '../zuschuesse/zuschuesse_screen.dart';
import '../vertraege/vertraege_screen.dart';
import 'modul.dart';
import 'seitenleiste.dart';

/// Das in der Seitenleiste gewählte Modul.
class AusgewaehltesModul extends Notifier<Modul> {
  @override
  Modul build() => Modul.dashboard;

  /// Das Haushaltsbuch öffnet sich beim nächsten Wechsel gleich im Kontoimport.
  bool get kontoimportZuerst => _kontoimportZuerst;
  bool _kontoimportZuerst = false;

  void waehle(Modul modul) {
    _kontoimportZuerst = false;
    state = modul;
  }

  /// Öffnet das Haushaltsbuch in der Ansicht „Kontoimport“.
  void oeffneKontoimport() {
    _kontoimportZuerst = true;
    state = Modul.haushaltsbuch;
  }
}

final ausgewaehltesModulProvider =
    NotifierProvider<AusgewaehltesModul, Modul>(AusgewaehltesModul.new);

/// Rahmen der App: Seitenleiste links, rechts der Inhalt des gewählten Moduls.
/// F1 öffnet die Hilfe.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_taste);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_taste);
    super.dispose();
  }

  bool _taste(KeyEvent ereignis) {
    if (ereignis is! KeyDownEvent || ereignis.logicalKey != LogicalKeyboardKey.f1) return false;
    // Über einem offenen Dialog wechselt das Modul nicht.
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    ref.read(ausgewaehltesModulProvider.notifier).waehle(Modul.hilfe);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final modul = ref.watch(ausgewaehltesModulProvider);
    final auswahl = ref.read(ausgewaehltesModulProvider.notifier);
    final waehle = auswahl.waehle;
    final update = ref.watch(updatepruefungProvider.select((stand) => stand.verfuegbar));
    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Seitenleiste(
            aktiv: modul,
            onAuswahl: waehle,
            hinweise: {if (update) Modul.hilfe},
          ),
          Expanded(
            child: switch (modul) {
              Modul.dashboard => DashboardScreen(
                  onModulOeffnen: waehle,
                  onKontoimportOeffnen: auswahl.oeffneKontoimport,
                ),
              Modul.jahresplan => const JahresplanScreen(),
              Modul.termine => TermineScreen(onModulOeffnen: waehle),
              Modul.posten => const PostenScreen(),
              Modul.vertraege => const VertraegeScreen(),
              Modul.kredite => const KrediteScreen(),
              Modul.haushaltsbuch =>
                HaushaltsbuchScreen(mitKontoimport: auswahl.kontoimportZuerst),
              Modul.budget => const BudgetScreen(),
              Modul.vermoegen => const VermoegenScreen(),
              Modul.zaehler => const ZaehlerScreen(),
              Modul.baufinanzierung => const BaufinanzierungScreen(),
              Modul.jahresabschluss => JahresabschlussScreen(onModulOeffnen: waehle),
              Modul.steuer => const SteuerScreen(),
              Modul.rente => const RenteScreen(),
              Modul.zuschuesse => const ZuschuesseScreen(),
              Modul.szenarien => const SzenarienScreen(),
              Modul.versicherungscheck => const VersicherungscheckScreen(),
              Modul.einstellungen => const EinstellungenScreen(),
              Modul.hilfe => HilfeScreen(onModulOeffnen: waehle),
            },
          ),
        ],
      ),
    );
  }
}
