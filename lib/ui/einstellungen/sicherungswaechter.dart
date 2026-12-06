import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/sicherungslauf.dart';
import '../shell/startpruefung.dart';

/// Sichert die Datenbank beim ersten Start des Tages – einige Sekunden nach
/// dem ersten Bild, damit das Sichern den Start nicht aufhält – und sieht
/// danach jede Stunde nach: Bleibt die App über Nacht offen, entsteht am neuen
/// Tag die nächste Sicherung. Die Sicherung selbst meldet nichts. Nur wenn die
/// Prüfung der Datenbank dabei Schäden findet, weist die App einmal je Sitzung
/// darauf hin.
class Sicherungswaechter extends ConsumerStatefulWidget {
  const Sicherungswaechter({super.key, required this.child, this.sicherungenOeffnen});

  final Widget child;

  /// Zeigt die Sicherungen. Damit bekommt der Hinweis auf Schäden die Aktion
  /// „Sicherungen“; ohne steht er für sich.
  final void Function(BuildContext context)? sicherungenOeffnen;

  /// So lange nach dem ersten Bild wartet der erste Lauf: Die Kopie belegt die
  /// einzige Verbindung zur Datenbank, und bis dahin sind die ersten Abfragen
  /// der Startseite durch.
  static const wartezeit = Duration(seconds: 5);

  /// In diesem Abstand sieht der Wächter nach, ob ein neuer Tag begonnen hat.
  static const takt = Duration(hours: 1);

  /// Der Hinweis, wenn die Prüfung vor dem Sichern Schäden gefunden hat.
  static const schadenshinweis =
      'Die Prüfung der Datenbank hat Schäden gefunden – es wurde keine neue Sicherung angelegt.';

  @override
  ConsumerState<Sicherungswaechter> createState() => _SicherungswaechterState();
}

class _SicherungswaechterState extends ConsumerState<Sicherungswaechter> {
  Timer? _verzoegerung;
  Timer? _takt;

  /// Ein eigener Lauf hat Schäden gefunden, und der Hinweis steht noch aus.
  bool _offen = false;
  bool _gemeldet = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _verzoegerung = Timer(Sicherungswaechter.wartezeit, _laufe);
      _takt = Timer.periodic(Sicherungswaechter.takt, (_) => _laufe());
    });
  }

  @override
  void dispose() {
    _verzoegerung?.cancel();
    _takt?.cancel();
    super.dispose();
  }

  /// Der tägliche Lauf – er tut nichts Neues, wenn heute schon gesichert ist.
  Future<void> _laufe() async {
    if (!mounted) return;
    await ref.read(sicherungslaufProvider.notifier).beimStart();
    // Nur nach dem eigenen Lauf: Findet „Jetzt sichern“ die Schäden, steht es
    // dort, wo der Nutzer gerade hinsieht.
    if (!mounted || !ref.read(sicherungslaufProvider).beschaedigt) return;
    _offen = true;
    _melden();
  }

  void _melden() {
    if (!_offen || _gemeldet || !mounted) return;
    // Meldet die App noch, was beim Start geschehen ist, wartet der Hinweis:
    // Unter einem Dialog ginge er unter.
    if (ref.read(startmeldungenProvider)) return;
    _gemeldet = true;
    final oeffnen = widget.sicherungenOeffnen;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      // Auch mit der Aktion verschwindet er von selbst – sonst warteten alle
      // späteren Meldungen hinter ihm.
      persist: false,
      content: const Text(Sicherungswaechter.schadenshinweis),
      action: oeffnen == null
          ? null
          : SnackBarAction(
              label: 'Sicherungen',
              onPressed: () {
                if (mounted) oeffnen(context);
              },
            ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(startmeldungenProvider, (_, laufen) {
      if (!laufen) _melden();
    });
    return widget.child;
  }
}
