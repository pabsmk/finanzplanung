import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../app/system.dart';
import '../../app/updatepruefung.dart';
import '../../app/version.dart';
import '../../core/format.dart';
import '../design/tokens.dart';
import '../einstellungen/sicherungen_dialog.dart';
import '../einstellungen/speicherort_dialog.dart';
import '../haushaltsbuch/konten_anbieter.dart';
import '../shell/modul.dart';
import '../widgets/hinweisband.dart';
import '../widgets/modulkopf.dart';
import '../widgets/pfadfeld.dart';
import '../widgets/status_chip.dart';
import 'hilfethemen.dart';
import 'update_dialog.dart';

final _uhrzeit = DateFormat('HH:mm');

/// Screen nach dem Figma-Entwurf „Hilfe“: Version und Updates, eine
/// Kurzanleitung, Lizenz und Verweise, der Ort der Daten.
class HilfeScreen extends StatefulWidget {
  const HilfeScreen({super.key, required this.onModulOeffnen});

  /// Springt aus der Kurzanleitung in ein Modul.
  final ValueChanged<Modul> onModulOeffnen;

  @override
  State<HilfeScreen> createState() => _HilfeScreenState();
}

class _HilfeScreenState extends State<HilfeScreen> {
  /// Das aufgeklappte Thema der Kurzanleitung.
  int? _offen = 0;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Modulkopf(
            titel: 'Hilfe',
            untertitel: 'Version und Updates, eine Kurzanleitung und alles über die App',
          ),
          const SizedBox(height: Mass.abstand24),
          Expanded(
            child: SingleChildScrollView(
              child: Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1128),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 760,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const _Versionskarte(),
                            const SizedBox(height: Mass.abstand24),
                            _Kurzanleitung(
                              offen: _offen,
                              onWahl: (i) => setState(() => _offen = _offen == i ? null : i),
                              onModulOeffnen: widget.onModulOeffnen,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: Mass.abstand24),
                      const Expanded(
                        flex: 344,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _UeberKarte(),
                            SizedBox(height: Mass.abstand24),
                            _DatenKarte(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Karte „Version & Updates“.
class _Versionskarte extends ConsumerWidget {
  const _Versionskarte();

  static (StatusTyp, String) _status(Updatestand stand) => switch (stand.lage) {
        _ when stand.lage != Updatelage.suche && stand.verfuegbar =>
          (StatusTyp.info, 'Update verfügbar'),
        Updatelage.suche => (StatusTyp.info, 'Suche läuft'),
        Updatelage.aktuell => (StatusTyp.positiv, 'Aktuell'),
        Updatelage.fehler => (StatusTyp.warnung, 'Suche gescheitert'),
        _ => (StatusTyp.neutral, 'Noch nicht geprüft'),
      };

  static String _zeile(Updatestand stand) {
    final neu = stand.neu;
    if (neu != null) {
      final tag = neu.veroeffentlicht;
      return 'Version ${neu.version} ist da'
          '${tag == null ? '' : ' – veröffentlicht am ${datumText(tag)}'}';
    }
    final geprueft = stand.geprueft;
    if (geprueft == null) return 'Noch nicht nach Updates gesucht';
    return 'Zuletzt geprüft am ${datumText(geprueft)} um ${_uhrzeit.format(geprueft)} Uhr';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final stand = ref.watch(updatepruefungProvider);
    final pruefung = ref.read(updatepruefungProvider.notifier);
    final sucht = stand.lage == Updatelage.suche;
    final neu = stand.neu;
    final (typ, status) = _status(stand);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(Mass.abstand20),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(Mass.radiusKarte),
                  child: Image.asset('assets/symbol.png', width: 48, height: 48),
                ),
                const SizedBox(width: Mass.abstand16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              '$appName $appVersion',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                            ),
                          ),
                          const SizedBox(width: Mass.abstand12),
                          StatusChip(typ: typ, text: status),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _zeile(stand),
                        style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Mass.abstand16),
                OutlinedButton(
                  onPressed: sucht ? null : pruefung.suche,
                  child: Text(sucht ? 'Suche läuft …' : 'Nach Updates suchen'),
                ),
              ],
            ),
          ),
          if (stand.lage == Updatelage.fehler)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  Mass.abstand20, 0, Mass.abstand20, Mass.abstand20),
              child: Hinweisband(typ: StatusTyp.warnung, text: stand.fehler ?? ''),
            ),
          if (neu != null)
            Padding(
              // Bündig mit dem Text neben dem App-Symbol.
              padding: const EdgeInsets.fromLTRB(84, 0, Mass.abstand20, Mass.abstand20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (neu.hinweise.isNotEmpty) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: Mass.abstand16, vertical: Mass.abstand12),
                      decoration: BoxDecoration(
                        color: AppFarben.flaecheAbgesetzt,
                        borderRadius: BorderRadius.circular(Mass.radiusKlein),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Was ist neu in ${neu.version}',
                            style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                          ),
                          const SizedBox(height: Mass.abstand4),
                          Text(
                            neu.hinweise,
                            maxLines: 8,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: Mass.abstand12),
                  ],
                  Wrap(
                    spacing: Mass.abstand8,
                    runSpacing: Mass.abstand8,
                    children: [
                      if (neu.installer != null)
                        FilledButton(
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (_) => UpdateDialog(veroeffentlichung: neu),
                          ),
                          child: const Text('Jetzt aktualisieren'),
                        ),
                      TextButton(
                        onPressed: () => ref.read(adresseOeffnenProvider)('${neu.seite}'),
                        child: const Text('Im Browser ansehen'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          const Divider(),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: Mass.abstand20, vertical: Mass.abstand12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Beim Start nach Updates suchen',
                          style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Höchstens einmal am Tag fragt die App bei GitHub nach der neuesten '
                          'Version – deine Daten bleiben auf dem Rechner.',
                          style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: Mass.abstand16),
                  Switch(value: stand.automatisch, onChanged: pruefung.setzeAutomatisch),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Karte „Kurzanleitung“: Themen zum Aufklappen, immer eines offen.
class _Kurzanleitung extends ConsumerWidget {
  const _Kurzanleitung({required this.offen, required this.onWahl, required this.onModulOeffnen});

  final int? offen;
  final ValueChanged<int> onWahl;
  final ValueChanged<Modul> onModulOeffnen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final mehrereKonten = ref.watch(mehrereKontenProvider);
    final mitAnfangsstand = ref.watch(kontoMitAnfangsstandProvider);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
                Mass.abstand20, Mass.abstand20, Mass.abstand20, Mass.abstand16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Kurzanleitung',
                  style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                ),
                const SizedBox(height: 2),
                Text(
                  'Die wichtigsten Wege durch die App – ein Thema anklicken, um es aufzuklappen',
                  style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                ),
              ],
            ),
          ),
          for (final (i, thema) in hilfethemen.indexed) ...[
            const Divider(),
            InkWell(
              onTap: () => onWahl(i),
              child: SizedBox(
                height: 48,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Mass.abstand20),
                  child: Row(
                    children: [
                      Icon(
                        i == offen ? Icons.expand_more : Icons.chevron_right,
                        size: 20,
                        color: AppFarben.textTertiaer,
                      ),
                      const SizedBox(width: Mass.abstand12),
                      Expanded(
                        child: Text(
                          thema.titel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (i == offen)
              Padding(
                padding: const EdgeInsets.fromLTRB(52, 0, Mass.abstand20, Mass.abstand16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hilfetext(
                        thema,
                        mehrereKonten: mehrereKonten,
                        kontoMitAnfangsstand: mitAnfangsstand,
                      ),
                      style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                    ),
                    const SizedBox(height: Mass.abstand8),
                    Wrap(
                      spacing: Mass.abstand8,
                      children: [
                        for (final modul in thema.module)
                          TextButton(
                            onPressed: () => onModulOeffnen(modul),
                            child: Text(modul.titel),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Karte „Über die App“: Lizenz, Quelltext, Rückmeldung.
class _UeberKarte extends ConsumerWidget {
  const _UeberKarte();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final oeffne = ref.read(adresseOeffnenProvider);

    Widget verweis(String titel, VoidCallback onTap) => InkWell(
          onTap: onTap,
          child: Container(
            height: 44,
            padding: const EdgeInsets.only(left: Mass.abstand20, right: Mass.abstand16),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: AppFarben.rahmenStandard)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    titel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer),
                  ),
                ),
                const Icon(Icons.chevron_right, size: 20, color: AppFarben.textTertiaer),
              ],
            ),
          ),
        );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
                Mass.abstand20, Mass.abstand20, Mass.abstand20, Mass.abstand16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Über die App',
                  style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                ),
                const SizedBox(height: Mass.abstand8),
                Text(
                  'Finanzplanung ist freie Software unter der GNU General Public License '
                  '(GPL), Version 3 oder später. Du darfst sie nutzen, weitergeben und ändern '
                  '– wer eine geänderte Fassung weitergibt, stellt auch deren Quelltext unter '
                  'dieselbe Lizenz.',
                  style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                ),
              ],
            ),
          ),
          verweis('Quelltext auf GitHub', () => oeffne(quelltextAdresse)),
          verweis('Fehler melden oder Idee vorschlagen', () => oeffne(fehlerMeldenAdresse)),
          verweis(
            'Lizenztext (GPL 3.0)',
            () => showDialog<void>(context: context, builder: (_) => const _LizenzDialog()),
          ),
          verweis(
            'Lizenzen der verwendeten Pakete',
            () => showLicensePage(
              context: context,
              applicationName: appName,
              applicationVersion: appVersion,
              applicationLegalese: appRechte,
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(
                Mass.abstand20, Mass.abstand12, Mass.abstand20, Mass.abstand16),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: AppFarben.rahmenStandard)),
            ),
            child: Text(
              'Ohne Gewährleistung. Die Berechnungen zu Steuer, Rente und Zuschüssen sind '
              'Schätzungen und ersetzen keine Beratung. © 2026 pabsmk',
              style: text.bodySmall?.copyWith(color: AppFarben.textTertiaer),
            ),
          ),
        ],
      ),
    );
  }
}

/// Der Lizenztext, wie er der App beiliegt – lesbar auch ohne Internet.
class _LizenzDialog extends StatelessWidget {
  const _LizenzDialog();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 720),
        child: Padding(
          padding: const EdgeInsets.all(Mass.abstand24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'GNU General Public License, Version 3',
                style: text.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
              ),
              const SizedBox(height: Mass.abstand16),
              Expanded(
                child: FutureBuilder<String>(
                  future: rootBundle.loadString('LICENSE'),
                  builder: (context, lizenz) => SingleChildScrollView(
                    child: SelectableText(
                      lizenz.data ?? (lizenz.hasError ? 'Der Lizenztext fehlt.' : ''),
                      style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: Mass.abstand16),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Schließen'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Karte „Deine Daten“: wo die Datenbank liegt und wie man sie sichert.
class _DatenKarte extends ConsumerWidget {
  const _DatenKarte();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final ordner = ref.watch(speicherortProvider).value?.ordner;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Mass.abstand20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Deine Daten', style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer)),
            const SizedBox(height: Mass.abstand12),
            Text(
              'Alle Daten liegen nur auf diesem Rechner. Die App sichert sie täglich beim ersten '
              'Start; unter „Sicherungen“ holst du einen früheren Stand zurück.',
              style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
            ),
            const SizedBox(height: Mass.abstand12),
            Pfadfeld(bezeichnung: 'Speicherort', ordner: ordner ?? '…'),
            const SizedBox(height: Mass.abstand12),
            Wrap(
              spacing: Mass.abstand8,
              runSpacing: Mass.abstand8,
              children: [
                OutlinedButton(
                  onPressed: ordner == null ? null : () => ref.read(ordnerOeffnenProvider)(ordner),
                  child: const Text('Ordner öffnen'),
                ),
                TextButton(
                  onPressed: () => zeigeSpeicherortDialog(context),
                  child: const Text('Speicherort ändern'),
                ),
                TextButton(
                  onPressed: () => zeigeSicherungenDialog(context),
                  child: const Text('Sicherungen'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
