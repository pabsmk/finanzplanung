import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../app/datenbankstart.dart';
import '../../data/db/datenbank.dart';
import 'vermoegen_anbieter.dart';

/// Hält den Stand zum 31.12. des Planjahrs von selbst fest, sobald er fällig
/// ist (siehe [faelligerJahresendstandProvider]): beim Start, sobald alles
/// geladen ist, und wenn sich danach Stichtag oder Daten ändern – etwa, weil
/// die App über Neujahr offen bleibt. Umschließt die App, damit das
/// unabhängig vom gerade gezeigten Modul geschieht; er hängt unter der
/// Startprüfung und tut deshalb nichts, solange die Datenbank nicht offen ist.
///
/// Öffnet die App die Datenbank neu – nach dem Wiederherstellen einer
/// Sicherung oder dem Wechsel des Datenordners –, bleibt er eingehängt, und
/// die Anbieter lesen schon aus der neuen Datenbank, während der Start sie
/// noch prüft. Deshalb wartet er, bis der Start durch ist: Die Prüfung nach
/// einer Umstellung zählt die Einträge und hielte einen Stand, der
/// währenddessen dazukommt, für einen Fehler der Umstellung.
///
/// Scheitert das Festhalten, läuft die App weiter; der Fehler geht an
/// [FlutterError.reportError], und die nächste Änderung versucht es wieder.
class Jahresendwaechter extends ConsumerStatefulWidget {
  const Jahresendwaechter({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<Jahresendwaechter> createState() => _JahresendwaechterState();
}

class _JahresendwaechterState extends ConsumerState<Jahresendwaechter> {
  /// Ein Aufruf läuft – solange beginnt kein zweiter.
  bool _laeuft = false;

  /// Datenbank und Jahr des zuletzt gelungenen Aufrufs. Bis die Einstellung
  /// das Jahr nennt, meldet der Anbieter den Stand noch als fällig.
  (AppDatenbank, int)? _erledigt;

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      faelligerJahresendstandProvider,
      (_, vorhaben) => _festhalten(vorhaben),
      fireImmediately: true,
    );
    // Was während des Starts fällig wurde, kommt danach.
    ref.listenManual(datenbankstartProvider, (_, start) {
      if (_startDurch(start)) _festhalten(ref.read(faelligerJahresendstandProvider));
    });
  }

  static bool _startDurch(AsyncValue<Startergebnis> start) => !start.isLoading && !start.hasError;

  Future<void> _festhalten(Jahresendvorhaben? vorhaben) async {
    if (vorhaben == null || _laeuft || !mounted) return;
    if (!_startDurch(ref.read(datenbankstartProvider))) return;
    final db = ref.read(datenbankProvider);
    final auftrag = (db, vorhaben.jahr);
    if (auftrag == _erledigt) return;
    _laeuft = true;
    try {
      final werte = vorhaben.werte;
      await ref.read(vermoegenRepositoryProvider).halteJahresendstandFest(
            jahr: vorhaben.jahr,
            vermoegen: werte.vermoegen,
            schulden: vorhaben.schulden,
            liquide: werte.liquide,
            kontostand: werte.kontostand,
            sparziele: werte.sparziele,
            am: ref.read(stichtagProvider),
          );
      _erledigt = auftrag;
    } catch (fehler, spur) {
      FlutterError.reportError(FlutterErrorDetails(
        exception: fehler,
        stack: spur,
        library: 'Finanzplanung',
        context: ErrorDescription('beim Festhalten des Stands zum 31.12.'),
      ));
      return;
    } finally {
      _laeuft = false;
    }
    // Was sich während des Aufrufs geändert hat, kam nicht durch.
    if (mounted) await _festhalten(ref.read(faelligerJahresendstandProvider));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
