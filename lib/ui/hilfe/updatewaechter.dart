import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/updatepruefung.dart';
import '../shell/app_shell.dart';
import '../shell/modul.dart';
import '../shell/startpruefung.dart';

/// Sucht beim Start der App nach einer neuen Version – höchstens einmal am
/// Tag und nur, wenn es in der Hilfe eingeschaltet ist – und weist einmal je
/// Sitzung darauf hin, wenn es eine gibt.
class Updatewaechter extends ConsumerStatefulWidget {
  const Updatewaechter({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<Updatewaechter> createState() => _UpdatewaechterState();
}

class _UpdatewaechterState extends ConsumerState<Updatewaechter> {
  bool _gemeldet = false;

  @override
  void initState() {
    super.initState();
    // Erst nach dem ersten Bild: Die Suche ändert den Stand, den die Hilfe zeigt.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(updatepruefungProvider.notifier).beimStart();
    });
  }

  void _melden(Updatestand stand) {
    final neu = stand.neu;
    if (neu == null || _gemeldet || !mounted) return;
    // Meldet die App noch, was beim Start geschehen ist, wartet der Hinweis:
    // Unter einem Dialog ginge er unter.
    if (ref.read(startmeldungenProvider)) return;
    _gemeldet = true;
    // Wer die Hilfe schon offen hat, sieht es dort.
    if (ref.read(ausgewaehltesModulProvider) == Modul.hilfe) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Version ${neu.version} der App ist verfügbar.'),
      action: SnackBarAction(
        label: 'Anzeigen',
        onPressed: () => ref.read(ausgewaehltesModulProvider.notifier).waehle(Modul.hilfe),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(updatepruefungProvider, (_, stand) => _melden(stand));
    ref.listen(startmeldungenProvider, (_, laufen) {
      if (!laufen) _melden(ref.read(updatepruefungProvider));
    });
    return widget.child;
  }
}
