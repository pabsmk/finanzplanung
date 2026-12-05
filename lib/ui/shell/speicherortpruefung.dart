import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../app/speicherort.dart';
import '../design/tokens.dart';
import '../einstellungen/ordnerwahl.dart';
import '../widgets/hinweisband.dart';
import '../widgets/pfadfeld.dart';
import '../widgets/status_chip.dart';

/// Klärt vor dem Start, wo die Datenbank liegt. Fehlt sie im gewählten Ordner
/// – Laufwerk oder Cloud-Ordner nicht verbunden –, zeigt die App statt des
/// Inhalts den Bildschirm „Datenbank nicht gefunden“ und öffnet nichts.
class Speicherortpruefung extends ConsumerWidget {
  const Speicherortpruefung({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ort = ref.watch(speicherortProvider);
    final wert = ort.value;
    if (wert == null) {
      return Scaffold(
        body: ort.hasError
            ? Center(child: Text('Der Datenordner ließ sich nicht bestimmen: ${ort.error}'))
            : const SizedBox.expand(),
      );
    }
    return wert.fehlt ? DatenbankFehltScreen(ort: wert) : child;
  }
}

/// Figma: „Start · Datenbank nicht gefunden“.
class DatenbankFehltScreen extends ConsumerStatefulWidget {
  const DatenbankFehltScreen({super.key, required this.ort});

  final Speicherort ort;

  @override
  ConsumerState<DatenbankFehltScreen> createState() => _DatenbankFehltScreenState();
}

class _DatenbankFehltScreenState extends ConsumerState<DatenbankFehltScreen> {
  String? _meldung;

  /// Liest den Datenordner neu; ist die Datenbank da, startet die App.
  void _neuLaden() {
    ref.invalidate(speicherortProvider);
    ref.invalidate(datenbankProvider);
  }

  Future<void> _erneut() async {
    _neuLaden();
    final ort = await ref.read(speicherortProvider.future);
    if (mounted && ort.fehlt) {
      setState(() => _meldung = 'Die Datenbank ist weiterhin nicht zu finden.');
    }
  }

  Future<void> _waehlen() async {
    final ordner = await ref.read(ordnerwahlProvider)();
    if (ordner == null || !mounted) return;
    final dienst = ref.read(speicherortdienstProvider);
    final ziel = await dienst.pruefe(ordner);
    if (!mounted) return;
    final meldung = switch (ziel.zustand) {
      Zielzustand.vorhanden => null,
      Zielzustand.zuNeu =>
        'Die Datenbank in $ordner stammt von einer neueren Version der App.',
      Zielzustand.gesperrt => 'In den Ordner $ordner kann die App nicht schreiben.',
      _ => 'Im Ordner $ordner liegt keine Datenbank der App.',
    };
    if (meldung != null) {
      setState(() => _meldung = meldung);
      return;
    }
    await dienst.merke(ordner);
    _neuLaden();
  }

  Future<void> _standard() async {
    await ref.read(speicherortdienstProvider).merke(null);
    _neuLaden();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sekundaer = AppFarben.textSekundaer;
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Mass.abstand24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(Mass.abstand32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Die Datenbank wurde nicht gefunden',
                      style: text.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
                    ),
                    const SizedBox(height: Mass.abstand20),
                    Text(
                      'Im gewählten Ordner liegt keine Datei $datenbankdatei. Ist das Laufwerk '
                      'oder der Cloud-Ordner verbunden?',
                      style: text.bodyMedium?.copyWith(color: sekundaer),
                    ),
                    const SizedBox(height: Mass.abstand20),
                    Pfadfeld(bezeichnung: 'Gewählter Ordner', ordner: widget.ort.ordner),
                    const SizedBox(height: Mass.abstand20),
                    Text(
                      'Die App legt dort nicht von selbst eine neue, leere Datenbank an – '
                      'deine Daten bleiben, wo sie sind.',
                      style: text.bodySmall?.copyWith(color: sekundaer),
                    ),
                    if (_meldung != null) ...[
                      const SizedBox(height: Mass.abstand20),
                      Hinweisband(typ: StatusTyp.warnung, text: _meldung!),
                    ],
                    const SizedBox(height: Mass.abstand20),
                    Wrap(
                      spacing: Mass.abstand8,
                      runSpacing: Mass.abstand8,
                      children: [
                        FilledButton(onPressed: _erneut, child: const Text('Erneut versuchen')),
                        OutlinedButton(
                          onPressed: _waehlen,
                          child: const Text('Anderen Ordner wählen …'),
                        ),
                        TextButton(
                          onPressed: _standard,
                          child: const Text('Standardordner verwenden'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
