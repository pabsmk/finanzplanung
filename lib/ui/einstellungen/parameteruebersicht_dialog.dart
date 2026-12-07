import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../app/datenbankstart.dart';
import '../../data/db/datenbank.dart';
import '../../domain/parameter/parameterlieferung.dart';
import '../design/tokens.dart';
import '../widgets/datentabelle.dart';
import '../widgets/hinweisband.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import '../widgets/zweizeilig.dart';
import 'datenpruefung_dialog.dart' show datenpruefungWartetakt;
import 'einstellung_dialoge.dart';
import 'einstellungen_anbieter.dart';

/// Zeigt, welche Steuer- und Sozialparameter für [jahr] eingetragen sind;
/// [nachUpdate]: als Meldung nach dem Einspielen einer Lieferung.
Future<void> zeigeParameteruebersicht(
  BuildContext context,
  int jahr, {
  bool nachUpdate = false,
}) async {
  final lieferungen = ProviderScope.containerOf(context, listen: false)
      .read(parameterlieferungenProvider);
  // Ohne gelieferte Werte für das Jahr gäbe es nichts zu vergleichen.
  if (!lieferungen.any((l) => l.jahre.containsKey(jahr))) return;
  await showDialog<void>(
    context: context,
    // Was sich von selbst geöffnet hat, soll kein Klick daneben wegwischen.
    barrierDismissible: !nachUpdate,
    builder: (_) => ParameteruebersichtDialog(jahr: jahr, nachUpdate: nachUpdate),
  );
}

/// Meldung nach dem Start: Hat das Öffnen eine neue Lieferung eingespielt,
/// zeigt die App einmal, was eingetragen wurde. Als gemeldet gilt sie erst,
/// wenn der Nutzer die Übersicht geschlossen hat.
Future<void> meldeParameterlieferung(
  BuildContext context,
  WidgetRef ref,
  Startergebnis start,
) async {
  if (!ref.read(parameterlieferungBeimStartProvider) || !startGilt(ref, start)) return;
  final repo = ref.read(einstellungenRepositoryProvider);
  final int eingespielt;
  final int? jahr;
  try {
    jahr = await repo.offeneParameteruebersicht();
    if (jahr == null) return;
    eingespielt = int.tryParse(
          (await ref.read(datenbankProvider).einstellung(Einstellung.parameterLieferung)).trim(),
        ) ??
        1;
  } catch (_) {
    // Dann meldet sie der nächste Start.
    return;
  }
  // Nie zwei Dialoge übereinander: Hat der Nutzer unterdessen selbst einen
  // geöffnet, wartet die Übersicht, bis er wieder zu ist.
  while (context.mounted && startGilt(ref, start) && !(ModalRoute.isCurrentOf(context) ?? true)) {
    await Future<void>.delayed(datenpruefungWartetakt);
  }
  if (!context.mounted || !startGilt(ref, start)) return;
  await zeigeParameteruebersicht(context, jahr, nachUpdate: true);
  // Gilt unterdessen eine andere Datenbank, gehört die Meldung nicht zu ihr;
  // ist die App abgebaut, kommt sie beim nächsten Start wieder.
  if (!context.mounted || !startGilt(ref, start)) return;
  try {
    await repo.merkeParameterlieferungGemeldet(eingespielt);
  } catch (_) {
    // Dann kommt die Übersicht beim nächsten Start noch einmal.
  }
}

/// Chip einer Zeile der Übersicht.
(String, StatusTyp) _vergleichsstatusChip(Vergleichsstatus status, int jahr) => switch (status) {
      Vergleichsstatus.vorlaeufig => ('vorläufig', StatusTyp.warnung),
      Vergleichsstatus.ohneStand => ('ohne Stand $jahr', StatusTyp.warnung),
      Vergleichsstatus.beibehalten => ('eigener Wert gilt weiter', StatusTyp.info),
      Vergleichsstatus.eigenerWert => ('eigener Wert', StatusTyp.info),
      Vergleichsstatus.geaendert => ('geändert', StatusTyp.info),
      Vergleichsstatus.unveraendert => ('unverändert', StatusTyp.neutral),
    };

/// Die Zusammenfassung über der Tabelle: nur Zahlen über null.
String _parameterzusammenfassung(Parameterjahresuebersicht u) => [
      for (final (status, einzahl, mehrzahl) in [
        (Vergleichsstatus.geaendert, 'geändert', 'geändert'),
        (Vergleichsstatus.vorlaeufig, 'vorläufig', 'vorläufig'),
        (Vergleichsstatus.eigenerWert, 'eigener Wert', 'eigene Werte'),
        (Vergleichsstatus.beibehalten, 'eigener Wert gilt weiter', 'eigene Werte gelten weiter'),
        (Vergleichsstatus.ohneStand, 'ohne Stand ${u.jahr}', 'ohne Stand ${u.jahr}'),
        (Vergleichsstatus.unveraendert, 'unverändert', 'unverändert'),
      ])
        if (u.anzahl(status) > 0) anzahlText(u.anzahl(status), einzahl, mehrzahl),
    ].join(' · ');

/// Figma: „Dialog · Werte eines Jahres“ – die Parameter eines Jahres im
/// Vergleich mit dem Vorjahr; ein Klick auf eine Zeile ändert den Wert.
class ParameteruebersichtDialog extends ConsumerStatefulWidget {
  const ParameteruebersichtDialog({super.key, required this.jahr, this.nachUpdate = false});

  final int jahr;
  final bool nachUpdate;

  @override
  ConsumerState<ParameteruebersichtDialog> createState() => _ParameteruebersichtDialogState();
}

class _ParameteruebersichtDialogState extends ConsumerState<ParameteruebersichtDialog> {
  /// `null`: noch nicht gewählt – dann „Änderungen“, wenn es welche gibt.
  bool? _alle;

  int get _jahr => widget.jahr;

  void _schliessen() => Navigator.of(context).pop();

  Future<void> _aendere(String schluessel) async {
    final staende = ref.read(parameteruebersichtFuerProvider(_jahr)).value;
    final stand = staende?.where((s) => s.gueltig.schluessel == schluessel).firstOrNull;
    if (stand == null) return;
    await showDialog<void>(
      context: context,
      builder: (_) => ParameterDialog(parameter: stand, jahr: _jahr),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final einleitung = widget.nachUpdate
        ? 'Mit dem Update hat die App die Steuer- und Sozialparameter für $_jahr eingetragen. '
            'Sie gelten ab $_jahr – für ${_jahr - 1} rechnet die App weiter mit den bisherigen '
            'Werten. Deine eigenen Werte hat sie nicht verändert.'
        : 'Die Steuer- und Sozialparameter für $_jahr im Vergleich mit ${_jahr - 1}. Ein Wert '
            'gilt ab seinem Jahr, bis ein neuerer folgt.';
    final uebersicht = ref.watch(parameterjahresuebersichtProvider(_jahr));

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter): _schliessen,
        const SingleActivator(LogicalKeyboardKey.numpadEnter): _schliessen,
        const SingleActivator(LogicalKeyboardKey.escape): _schliessen,
      },
      child: Focus(
        autofocus: true,
        child: Dialog(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 760,
              maxHeight: MediaQuery.sizeOf(context).height * 0.8,
            ),
            child: Padding(
              padding: const EdgeInsets.all(Mass.abstand24),
              child: LayoutBuilder(builder: (context, grenzen) {
                // In einem niedrigen Fenster bliebe für die Tabelle neben
                // Bändern und Text kaum eine Zeile – dann rollt alles über
                // „OK“, und die Tabelle behält eine feste Höhe.
                final eng = grenzen.maxHeight < _mindesthoehe;
                final oben = [
                  Text(
                    widget.nachUpdate ? 'Werte $_jahr eingetragen' : 'Werte $_jahr',
                    style: text.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
                  ),
                  const SizedBox(height: Mass.abstand24),
                  Text(einleitung, style: sekundaer),
                  ...switch (uebersicht) {
                    AsyncData(:final value) => _inhalt(context, value, eng: eng),
                    AsyncError(:final error) => [
                        const SizedBox(height: Mass.abstand20),
                        Hinweisband(
                          typ: StatusTyp.warnung,
                          text: 'Die Parameter ließen sich nicht laden.',
                          zusatz: 'Meldung: $error',
                        ),
                      ],
                    _ => const [
                        SizedBox(height: Mass.abstand20),
                        Center(
                          child: SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      ],
                  },
                ];
                final ok = Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(onPressed: _schliessen, child: const Text('OK')),
                );
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (eng)
                      Flexible(
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: oben,
                          ),
                        ),
                      )
                    else
                      ...oben,
                    const SizedBox(height: Mass.abstand24),
                    ok,
                  ],
                );
              }),
            ),
          ),
        ),
      ),
    );
  }

  /// Darunter rollt der ganze Inhalt statt nur der Tabelle.
  static const _mindesthoehe = 600.0;

  /// Kopfzeile und drei Zeilen der Tabelle, samt Rand der Karte.
  static const _engeTabelle = 44 + 3 * 56 + 2.0;

  List<Widget> _inhalt(BuildContext context, Parameterjahresuebersicht u, {required bool eng}) {
    final text = Theme.of(context).textTheme;
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final aenderungen = u.aenderungen;
    final alle = _alle ?? aenderungen.isEmpty;
    final zeilen = alle ? u.zeilen : aenderungen;

    final vorlaeufig = u.anzahl(Vergleichsstatus.vorlaeufig);
    final ohneStand = u.anzahl(Vergleichsstatus.ohneStand);
    final beibehalten = [
      for (final z in u.zeilen)
        if (z.status == Vergleichsstatus.beibehalten) z,
    ];
    final baender = [
      if (vorlaeufig > 0)
        Hinweisband(
          typ: StatusTyp.warnung,
          text: vorlaeufig == 1
              ? '1 Wert ist vorläufig: Er war bei Erscheinen dieser Version noch nicht '
                  'beschlossen. Ein späteres Update ersetzt ihn, solange du ihn nicht änderst.'
              : '$vorlaeufig Werte sind vorläufig: Sie waren bei Erscheinen dieser Version noch '
                  'nicht beschlossen. Ein späteres Update ersetzt sie, solange du sie nicht '
                  'änderst.',
        ),
      if (beibehalten.isNotEmpty)
        Hinweisband(
          typ: StatusTyp.info,
          text: 'Für ${aufzaehlung([for (final z in beibehalten) z.bezeichnung])} gilt dein '
              'eigener Wert weiter.'
              '${beibehalten.any((z) => z.schluessel == 'P_KVZusatz') ? ' Den Zusatzbeitrag '
                  'für $_jahr nennt dir deine Krankenkasse.' : ''}',
        ),
      if (ohneStand > 0)
        Hinweisband(
          typ: StatusTyp.warnung,
          text: ohneStand == 1
              ? '1 Wert hat keinen Stand für $_jahr – für ihn gilt weiter der Wert von '
                  '${_jahr - 1}.'
              : '$ohneStand Werte haben keinen Stand für $_jahr – für sie gilt weiter der Wert '
                  'von ${_jahr - 1}.',
        ),
    ];

    final tabelle = Datentabelle(
      mindestbreite: 640,
      leerText: 'Gegenüber ${_jahr - 1} hat sich nichts geändert.',
      spalten: [
        const Tabellenspalte('Parameter'),
        Tabellenspalte('${_jahr - 1}', breite: 130, rechts: true),
        Tabellenspalte('$_jahr', breite: 130, rechts: true),
        const Tabellenspalte('Status', breite: 170),
      ],
      zeilen: zeilen.length,
      onTap: (i) => _aendere(zeilen[i].schluessel),
      zellen: (context, i) {
        final z = zeilen[i];
        final eigen = z.status == Vergleichsstatus.eigenerWert ||
            z.status == Vergleichsstatus.beibehalten;
        final geliefert = z.geliefert;
        final zurueck = z.status == Vergleichsstatus.ohneStand ||
            z.status == Vergleichsstatus.beibehalten;
        final (chip, typ) = _vergleichsstatusChip(z.status, _jahr);
        final vorjahr = z.vorjahr;
        return [
          Zweizeilig(
            z.bezeichnung,
            eigen && geliefert != null
                ? 'mitgeliefert: ${parameterText(geliefert, z.einheit)}'
                : z.hinweis,
          ),
          Text(
            vorjahr == null ? '–' : parameterText(vorjahr, z.einheit),
            style: sekundaer,
          ),
          Text(parameterText(z.wert, z.einheit), style: zurueck ? sekundaer : betont),
          StatusChip(typ: typ, text: chip),
        ];
      },
    );

    return [
      const SizedBox(height: Mass.abstand20),
      Text(_parameterzusammenfassung(u), style: betont),
      for (final band in baender) ...[const SizedBox(height: Mass.abstand12), band],
      const SizedBox(height: Mass.abstand16),
      Wrap(
        spacing: Mass.abstand8,
        runSpacing: Mass.abstand8,
        children: [
          AuswahlChip(
            text: 'Änderungen (${aenderungen.length})',
            ausgewaehlt: !alle,
            onTap: () => setState(() => _alle = false),
          ),
          AuswahlChip(
            text: 'Alle (${u.zeilen.length})',
            ausgewaehlt: alle,
            onTap: () => setState(() => _alle = true),
          ),
        ],
      ),
      const SizedBox(height: Mass.abstand16),
      // Sonst rollt nur die Tabelle; Zusammenfassung, Bänder und „OK“ bleiben
      // stehen.
      if (eng)
        SizedBox(height: _engeTabelle, child: tabelle)
      else
        Flexible(child: tabelle),
      const SizedBox(height: Mass.abstand16),
      Text(
        'Mit einem Klick auf eine Zeile änderst du den Wert für $_jahr.'
        '${widget.nachUpdate ? ' Die Übersicht findest du später unter '
            '„Einstellungen › Steuerparameter“.' : ''}',
        style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
      ),
    ];
  }
}
