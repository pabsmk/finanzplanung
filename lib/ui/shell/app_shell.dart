import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../app/sicherungslauf.dart';
import '../../app/updatepruefung.dart';
import '../baufinanzierung/baufinanzierung_screen.dart';
import '../budget/budget_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../einstellungen/einstellungen_screen.dart';
import '../haushaltsbuch/haushaltsbuch_screen.dart';
import '../haushaltsbuch/kontoimport_anbieter.dart';
import '../hilfe/hilfe_screen.dart';
import '../jahresabschluss/jahresabschluss_screen.dart';
import '../steuer/steuer_anbieter.dart';
import '../steuer/steuer_screen.dart';
import '../jahresplan/jahresplan_screen.dart';
import '../kredite/kredite_screen.dart';
import '../posten/posten_screen.dart';
import '../rente/rente_screen.dart';
import '../termine/termine_screen.dart';
import '../termine/terminziel.dart';
import '../vermoegen/vermoegen_screen.dart';
import '../zaehler/nebenkosten_anbieter.dart' show nebenkostenwahlProvider;
import '../zaehler/wohnungen_anbieter.dart' show wohnungsspeicherProvider;
import '../zaehler/zaehler_screen.dart';
import '../szenarien/szenarien_screen.dart';
import '../versicherungen/versicherungscheck_screen.dart';
import '../zuschuesse/zuschuesse_screen.dart';
import '../vertraege/vertraege_screen.dart';
import 'modul.dart';
import 'modulkuerzel.dart';
import 'seitenleiste.dart';
import 'startpruefung.dart';

/// Das in der Seitenleiste gewählte Modul.
class AusgewaehltesModul extends Notifier<Modul> {
  @override
  Modul build() => Modul.dashboard;

  /// Das Haushaltsbuch öffnet sich beim nächsten Wechsel gleich im Kontoimport.
  bool get kontoimportZuerst => _kontoimportZuerst;
  bool _kontoimportZuerst = false;

  /// „Einnahmen & Ausgaben“ öffnet sich beim nächsten Wechsel im Reiter „Ausgaben“.
  bool get ausgabenZuerst => _ausgabenZuerst;
  bool _ausgabenZuerst = false;

  /// Das Haushaltsbuch öffnet sich beim nächsten Wechsel in der Ansicht
  /// „Konten“. Ein späterer Weg in den Kontoimport geht vor.
  bool get kontenZuerst => _kontenZuerst && !_kontoimportZuerst;
  bool _kontenZuerst = false;

  /// „Zuschüsse“ öffnet sich beim nächsten Wechsel an der Karte „Bewilligte
  /// Leistungen“.
  bool get bewilligungenZuerst => _bewilligungenZuerst;
  bool _bewilligungenZuerst = false;

  /// Wohin der letzte Sprung nach „Zähler & Nebenkosten“ führte; `null`, sobald
  /// danach ein Modul gewählt ist. Gewirkt hat er dann längst.
  Nebenkostenziel? get nebenkostenziel => _nebenkostensprung?.ziel;

  /// Der Sprung selbst; ihn nimmt der Bildschirm genau einmal an.
  Nebenkostensprung? get nebenkostensprung => _nebenkostensprung;
  Nebenkostensprung? _nebenkostensprung;

  /// Ein Sprung nach „Zähler & Nebenkosten“ wirkt auch, wenn das Modul schon
  /// offen ist: Die Auswahl bleibt dann gleich, gemeldet wird er trotzdem.
  @override
  bool updateShouldNotify(Modul previous, Modul next) =>
      previous != next || (_nebenkostensprung?.offen ?? false);

  void waehle(Modul modul) {
    _kontoimportZuerst = false;
    _ausgabenZuerst = false;
    _kontenZuerst = false;
    _bewilligungenZuerst = false;
    _nebenkostensprung = null;
    state = modul;
  }

  /// Öffnet das Haushaltsbuch in der Ansicht „Kontoimport“.
  void oeffneKontoimport() {
    _kontoimportZuerst = true;
    _ausgabenZuerst = false;
    _bewilligungenZuerst = false;
    _nebenkostensprung = null;
    ref.read(kontoimportFilterProvider.notifier).zuruecksetzen();
    state = Modul.haushaltsbuch;
  }

  /// Öffnet „Einnahmen & Ausgaben“ im Reiter „Ausgaben“.
  void oeffneAusgaben() {
    _ausgabenZuerst = true;
    _kontoimportZuerst = false;
    _kontenZuerst = false;
    _bewilligungenZuerst = false;
    _nebenkostensprung = null;
    state = Modul.posten;
  }

  /// Öffnet das Haushaltsbuch in der Ansicht „Konten“.
  void oeffneKonten() {
    _kontenZuerst = true;
    _kontoimportZuerst = false;
    _ausgabenZuerst = false;
    _bewilligungenZuerst = false;
    _nebenkostensprung = null;
    state = Modul.haushaltsbuch;
  }

  /// Öffnet „Zuschüsse“ an der Karte „Bewilligte Leistungen“.
  void oeffneBewilligungen() {
    _bewilligungenZuerst = true;
    _kontoimportZuerst = false;
    _ausgabenZuerst = false;
    _kontenZuerst = false;
    _nebenkostensprung = null;
    state = Modul.zuschuesse;
  }

  /// Öffnet „Zähler & Nebenkosten“ am [ziel] und zeigt dort dessen Wohnung und
  /// Abrechnung – sofort, auch wenn das Modul schon offen ist. Gibt es die
  /// Wohnung nicht mehr, stehen alle da; fehlt nur die Abrechnung, zeigt der
  /// Bereich, was ohne Wahl zu sehen wäre. Die gemerkte Wohnung bleibt, wie sie
  /// ist.
  void oeffneNebenkosten(Nebenkostenziel ziel) {
    _nebenkostensprung = Nebenkostensprung(ziel);
    _kontoimportZuerst = false;
    _ausgabenZuerst = false;
    _kontenZuerst = false;
    _bewilligungenZuerst = false;
    ref.read(wohnungsspeicherProvider.notifier).zeige(ziel.objektId);
    if (ziel.nebenkosten) {
      final wahl = ref.read(nebenkostenwahlProvider.notifier);
      final id = ziel.abrechnungId;
      id == null ? wahl.zeigeListe() : wahl.waehle(id);
    }
    state = Modul.zaehler;
  }
}

final ausgewaehltesModulProvider =
    NotifierProvider<AusgewaehltesModul, Modul>(AusgewaehltesModul.new);

/// Rahmen der App: Seitenleiste links, rechts der Inhalt des gewählten Moduls.
/// F1 öffnet die Hilfe, Strg+N und Strg+F wirken im sichtbaren Modul.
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
    if (ereignis is! KeyDownEvent) return false;
    final tasten = HardwareKeyboard.instance;
    // AltGr meldet sich als Strg+Alt und zählt nicht.
    final nurStrg = tasten.isControlPressed &&
        !tasten.isAltPressed &&
        !tasten.isShiftPressed &&
        !tasten.isMetaPressed;
    final f1 = ereignis.logicalKey == LogicalKeyboardKey.f1;
    final neu = nurStrg && ereignis.logicalKey == LogicalKeyboardKey.keyN;
    final suchen = nurStrg && ereignis.logicalKey == LogicalKeyboardKey.keyF;
    if (!f1 && !neu && !suchen) return false;
    // Über einem offenen Dialog, einer Auswahlliste oder dem Kalender wechselt
    // das Modul nicht und öffnet sich nichts. Das gilt auch, solange die App
    // meldet, was beim Start geschehen ist – deren Dialog kommt erst noch.
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    if (ref.read(startmeldungenProvider)) return false;
    if (f1) {
      ref.read(ausgewaehltesModulProvider.notifier).waehle(Modul.hilfe);
      return true;
    }
    final kuerzel = ref.read(modulkuerzelProvider);
    return neu ? kuerzel.neu() : kuerzel.suchen();
  }

  /// Öffnet das Modul „Steuer“ mit dem Steuerjahr [jahr]. Gilt es schon, wird
  /// nichts gespeichert – sonst folgte das Steuerjahr nicht mehr dem Planjahr.
  Future<void> _oeffneSteuer(int jahr) async {
    if (ref.read(steuerjahrProvider) != jahr) {
      await ref.read(steuerRepositoryProvider).setzeSteuerjahr(jahr);
      if (!mounted) return;
    }
    ref.read(ausgewaehltesModulProvider.notifier).waehle(Modul.steuer);
  }

  @override
  Widget build(BuildContext context) {
    final modul = ref.watch(ausgewaehltesModulProvider);
    final auswahl = ref.read(ausgewaehltesModulProvider.notifier);
    final waehle = auswahl.waehle;
    final update = ref.watch(updatepruefungProvider.select((stand) => stand.verfuegbar));
    // Die Sicherung im zweiten Ordner ist überfällig, oder die Prüfung vor dem
    // Sichern hat Schäden gefunden.
    final sicherung =
        ref.watch(zweitordnerstandProvider.select((stand) => stand?.ueberfaellig ?? false)) ||
            ref.watch(sicherungslaufProvider.select((stand) => stand.beschaedigt));
    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Seitenleiste(
            aktiv: modul,
            onAuswahl: waehle,
            hinweise: {if (update) Modul.hilfe, if (sicherung) Modul.einstellungen},
          ),
          Expanded(
            child: switch (modul) {
              Modul.dashboard => DashboardScreen(
                  onModulOeffnen: waehle,
                  onKontoimportOeffnen: auswahl.oeffneKontoimport,
                  onAusgabenOeffnen: auswahl.oeffneAusgaben,
                  onSteuerOeffnen: _oeffneSteuer,
                  onBewilligungenOeffnen: auswahl.oeffneBewilligungen,
                  onNebenkostenOeffnen: auswahl.oeffneNebenkosten,
                ),
              Modul.jahresplan => const JahresplanScreen(),
              Modul.termine => TermineScreen(
                  onModulOeffnen: waehle,
                  onAusgabenOeffnen: auswahl.oeffneAusgaben,
                  onSteuerOeffnen: _oeffneSteuer,
                  onBewilligungenOeffnen: auswahl.oeffneBewilligungen,
                  onNebenkostenOeffnen: auswahl.oeffneNebenkosten,
                ),
              Modul.posten => PostenScreen(mitAusgaben: auswahl.ausgabenZuerst),
              Modul.vertraege => const VertraegeScreen(),
              Modul.kredite => const KrediteScreen(),
              Modul.haushaltsbuch => HaushaltsbuchScreen(
                  mitKontoimport: auswahl.kontoimportZuerst,
                  mitKonten: auswahl.kontenZuerst,
                ),
              Modul.budget => const BudgetScreen(),
              Modul.vermoegen => const VermoegenScreen(),
              Modul.zaehler => ZaehlerScreen(sprung: auswahl.nebenkostensprung),
              Modul.baufinanzierung => const BaufinanzierungScreen(),
              Modul.jahresabschluss => JahresabschlussScreen(
                  onModulOeffnen: waehle,
                  onNebenkostenOeffnen: auswahl.oeffneNebenkosten,
                ),
              Modul.steuer => SteuerScreen(onNebenkostenOeffnen: auswahl.oeffneNebenkosten),
              Modul.rente => const RenteScreen(),
              Modul.zuschuesse => ZuschuesseScreen(zurKarte: auswahl.bewilligungenZuerst),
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
