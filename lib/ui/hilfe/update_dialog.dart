import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/aktualisierungsdienst.dart';
import '../../app/system.dart';
import '../../core/format.dart';
import '../../domain/aktualisierung/aktualisierung.dart';
import '../design/tokens.dart';
import '../widgets/fortschrittsbalken.dart';
import '../widgets/hinweisband.dart';
import '../widgets/status_chip.dart';

String _megabyte(int bytes) => zahlEineStelle(bytes / (1024 * 1024));

/// Größe einer Datei in Megabyte, z. B. „22,8 MB“.
String megabyte(int bytes) => '${_megabyte(bytes)} MB';

/// Dialog nach dem Figma-Dialog „Update“: lädt das Installationsprogramm der
/// neuen Version, prüft es, startet es und beendet die App.
class UpdateDialog extends ConsumerStatefulWidget {
  const UpdateDialog({super.key, required this.veroeffentlichung});

  final Veroeffentlichung veroeffentlichung;

  @override
  ConsumerState<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends ConsumerState<UpdateDialog> {
  Abbruch? _abbruch;
  bool _laeuft = false;
  bool _begonnen = false;
  int _geladen = 0;
  String _schritt = '';
  String? _fehler;

  @override
  void dispose() {
    // Wer den Dialog schließt, bricht auch das Herunterladen ab.
    _abbruch?.gewuenscht = true;
    super.dispose();
  }

  Future<void> _installieren() async {
    final installer = widget.veroeffentlichung.installer;
    if (installer == null || _laeuft) return;
    final dienst = ref.read(aktualisierungsdienstProvider);
    final still = ref.read(installiertProvider);
    final beenden = ref.read(beendenProvider);
    final abbruch = _abbruch = Abbruch();
    setState(() {
      _laeuft = true;
      _begonnen = true;
      _fehler = null;
      _geladen = 0;
      _schritt = 'Wird heruntergeladen …';
    });
    try {
      final datei = await dienst.lade(
        installer,
        abbruch: abbruch,
        fortschritt: (geladen, _) {
          // Nur neu zeichnen, wenn sich die angezeigte Zahl ändert.
          if (mounted && _megabyte(geladen) != _megabyte(_geladen)) {
            setState(() => _geladen = geladen);
          }
        },
      );
      if (!mounted || abbruch.gewuenscht) return;
      setState(() {
        _geladen = installer.groesse;
        _schritt = 'Geprüft – das Installationsprogramm startet …';
      });
      await dienst.starte(datei, still: still);
      await beenden();
      if (mounted) Navigator.of(context).pop();
    } on Aktualisierungsabbruch {
      // Der Dialog ist schon zu.
    } on Aktualisierungsfehler catch (fehler) {
      _gescheitert(fehler.meldung);
    } on Exception {
      _gescheitert('Das Installationsprogramm ließ sich nicht starten.');
    }
  }

  void _gescheitert(String meldung) {
    if (!mounted) return;
    setState(() {
      _laeuft = false;
      _fehler = meldung;
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final neu = widget.veroeffentlichung;
    final groesse = neu.installer?.groesse ?? 0;
    final installiert = ref.watch(installiertProvider);
    final erklaerung = installiert
        ? 'Die App lädt das Installationsprogramm (${megabyte(groesse)}) von GitHub und prüft '
            'es. Danach schließt sie sich, das Update wird eingespielt, und die App öffnet '
            'sich wieder. Deine Daten bleiben unverändert.'
        : 'Diese Kopie der App wurde ohne Installationsprogramm eingerichtet. Die App lädt '
            'das Installationsprogramm (${megabyte(groesse)}) von GitHub, prüft es, startet es '
            'und schließt sich. Es richtet die neue Version unter deinem Benutzerkonto ein – '
            'deine Daten bleiben unverändert.';
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 608),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Mass.abstand24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Update auf Version ${neu.version}',
                style: text.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
              ),
              const SizedBox(height: Mass.abstand24),
              Text(erklaerung, style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer)),
              if (_begonnen && _fehler == null) ...[
                const SizedBox(height: Mass.abstand20),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _schritt,
                        style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer),
                      ),
                    ),
                    const SizedBox(width: Mass.abstand12),
                    Text(
                      '${_megabyte(_geladen)} von ${megabyte(groesse)}',
                      style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                    ),
                  ],
                ),
                const SizedBox(height: Mass.abstand8),
                Fortschrittsbalken(
                  anteil: groesse == 0 ? 0 : _geladen / groesse,
                  farbe: AppFarben.primaer,
                ),
              ],
              if (_fehler != null) ...[
                const SizedBox(height: Mass.abstand20),
                Hinweisband(typ: StatusTyp.kritisch, text: _fehler!),
              ],
              const SizedBox(height: Mass.abstand24),
              Row(
                children: [
                  if (_fehler != null)
                    TextButton(
                      onPressed: () => ref.read(adresseOeffnenProvider)('${neu.seite}'),
                      child: const Text('Im Browser laden'),
                    ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Abbrechen'),
                  ),
                  const SizedBox(width: Mass.abstand8),
                  FilledButton(
                    onPressed: _laeuft ? null : _installieren,
                    child: Text(_fehler == null ? 'Installieren' : 'Erneut versuchen'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
