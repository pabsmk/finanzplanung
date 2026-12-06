import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../app/datenbankstart.dart';
import '../../app/speicherort.dart';
import '../design/tokens.dart';
import '../einstellungen/ordnerwahl.dart';
import '../einstellungen/sicherungen_dialog.dart';

/// Figma: „Start · …“ – die Karte der Startbildschirme. Sie stehen statt des
/// Inhalts der App da, solange die Datenbank nicht geöffnet werden kann oder
/// darf.
class Startkarte extends StatelessWidget {
  const Startkarte({
    super.key,
    required this.titel,
    required this.text,
    this.felder = const [],
    this.klein,
    this.hinweise = const [],
    required this.aktionen,
    this.ordneraktionen = const [],
  });

  final String titel;
  final String text;

  /// Was abgesetzt unter dem Text steht – in der Regel ein `Pfadfeld`.
  final List<Widget> felder;

  /// Kleiner Text unter den Feldern.
  final String? klein;

  /// Was über den Schaltflächen steht: Hinweisbänder oder ein weiterer Satz.
  final List<Widget> hinweise;

  /// Die Schaltflächen, die wichtigste zuerst.
  final List<Widget> aktionen;

  /// Eine zweite Reihe unter [aktionen]: der Weg zu einem anderen Datenordner.
  final List<Widget> ordneraktionen;

  @override
  Widget build(BuildContext context) {
    final stil = Theme.of(context).textTheme;
    final sekundaer = AppFarben.textSekundaer;
    const abstand = SizedBox(height: Mass.abstand20);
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
                      titel,
                      style: stil.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
                    ),
                    abstand,
                    Text(text, style: stil.bodyMedium?.copyWith(color: sekundaer)),
                    for (final feld in felder) ...[abstand, feld],
                    if (klein != null) ...[
                      abstand,
                      Text(klein!, style: stil.bodySmall?.copyWith(color: sekundaer)),
                    ],
                    for (final hinweis in hinweise) ...[abstand, hinweis],
                    abstand,
                    Wrap(
                      spacing: Mass.abstand8,
                      runSpacing: Mass.abstand8,
                      children: aktionen,
                    ),
                    if (ordneraktionen.isNotEmpty) ...[
                      const SizedBox(height: Mass.abstand12),
                      Wrap(
                        spacing: Mass.abstand8,
                        runSpacing: Mass.abstand8,
                        children: ordneraktionen,
                      ),
                    ],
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

/// Was die Startbildschirme gemeinsam können: den Datenordner neu lesen, einen
/// anderen wählen und zum Standardordner zurückkehren.
mixin Ordnerwechsel<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  /// Warum es mit dem gewählten Ordner nicht weitergeht.
  String? meldung;

  /// Liest den Datenordner neu und öffnet die Datenbank noch einmal; gelingt
  /// es, startet die App.
  void neuLaden() {
    ref.invalidate(speicherortProvider);
    ref.invalidate(datenbankProvider);
    // drift merkt sich einen Fehler beim Öffnen: Ohne neue Verbindung und
    // neuen Anlauf bliebe es bei ihm.
    ref.invalidate(datenbankstartProvider);
  }

  Future<void> ordnerWaehlen() async {
    final ordner = await ref.read(ordnerwahlProvider)();
    if (ordner == null || !mounted) return;
    final dienst = ref.read(speicherortdienstProvider);
    final ziel = await dienst.pruefe(ordner);
    if (!mounted) return;
    final grund = switch (ziel.zustand) {
      Zielzustand.vorhanden => null,
      Zielzustand.zuNeu =>
        'Die Datenbank in $ordner stammt von einer neueren Version der App.',
      Zielzustand.gesperrt => 'In den Ordner $ordner kann die App nicht schreiben.',
      // Derselbe Ordner noch einmal: Der Bildschirm sagt schon, was dort los ist.
      Zielzustand.aktuell => 'Das ist schon der aktuelle Ordner.',
      _ => 'Im Ordner $ordner liegt keine Datenbank der App.',
    };
    setState(() => meldung = grund);
    if (grund != null) return;
    await dienst.merke(ordner);
    if (mounted) neuLaden();
  }

  Future<void> standardordner() async {
    setState(() => meldung = null);
    await ref.read(speicherortdienstProvider).merke(null);
    if (mounted) neuLaden();
  }

  /// Der Weg aus einem Datenordner, mit dem es nicht weitergeht: ein anderer
  /// Ordner und – bei einem selbst gewählten – zurück zum Standardordner. Ist
  /// der Ordner fest vorgegeben, gibt es ihn nicht; dann steht
  /// [festVorgegeben] da.
  List<Widget> ordnerknoepfe(Speicherort ort) => [
        if (ort.quelle != Speicherortquelle.umgebung)
          OutlinedButton(onPressed: ordnerWaehlen, child: const Text('Anderen Ordner wählen …')),
        if (ort.quelle == Speicherortquelle.gewaehlt)
          TextButton(onPressed: standardordner, child: const Text('Standardordner verwenden')),
      ];

  /// Zeigt die Sicherungen im Datenordner, um eine davon zurückzuholen.
  /// Gelingt es, startet die App mit ihr.
  Future<void> sicherungWiederherstellen() async {
    setState(() => meldung = null);
    await zeigeSicherungenDialog(context, ohneDatenbank: true);
  }
}

/// Der Satz, wenn sich der Datenordner in der App nicht ändern lässt.
const festVorgegeben = 'Der Ordner ist über die Umgebungsvariable $datenordnerVariable '
    'festgelegt und lässt sich hier nicht ändern.';

/// [festVorgegeben] in der Schrift der Startbildschirme.
Widget festVorgegebenText(BuildContext context) => Text(
      festVorgegeben,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer),
    );
