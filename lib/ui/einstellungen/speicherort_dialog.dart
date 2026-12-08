import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../app/datendateien.dart';
import '../../app/sicherungslauf.dart';
import '../../app/speicherort.dart';
import '../../core/format.dart';
import '../design/tokens.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/hinweisband.dart';
import '../widgets/pfadfeld.dart';
import '../widgets/status_chip.dart';
import 'ordnerwahl.dart';

/// Wie der Hinweis zum Umzug die Dateien nennt, die mitkommen – in der Einzahl
/// und in der Mehrzahl.
const _umzugsnamen = {
  Dateiart.jahresarchiv: ('Jahresarchiv', 'Jahresarchive'),
  Dateiart.jahresende: ('Stand zum Jahresende', 'Stände zum Jahresende'),
  Dateiart.sicherung: ('Sicherung', 'Sicherungen'),
  Dateiart.vorUpdate: ('Kopie vor Updates', 'Kopien vor Updates'),
  Dateiart.vorWiederherstellung: (
    'Stand vor einer Wiederherstellung',
    'Stände vor einer Wiederherstellung',
  ),
};

/// Was der Dialog bewirkt hat – für die Meldung danach.
typedef Umzug = ({String ordner, Umzugsart art});

/// Wie die Einstellungen die Herkunft des Datenordners nennen.
String speicherortquelleText(Speicherortquelle quelle) => switch (quelle) {
      Speicherortquelle.standard => 'Standardordner',
      Speicherortquelle.gewaehlt => 'Eigener Ordner',
      Speicherortquelle.umgebung => 'Fest vorgegeben',
    };

/// Öffnet den Dialog „Speicherort der Daten“ und meldet danach, wo die Daten
/// jetzt liegen.
Future<void> zeigeSpeicherortDialog(BuildContext context) async {
  final melder = ScaffoldMessenger.of(context);
  final umzug = await showDialog<Umzug>(
    context: context,
    builder: (_) => const SpeicherortDialog(),
  );
  if (umzug == null) return;
  melder.showSnackBar(SnackBar(
    content: Text(umzug.art == Umzugsart.verwenden
        ? 'Die App arbeitet jetzt mit den Daten in ${umzug.ordner}.'
        : 'Deine Daten liegen jetzt in ${umzug.ordner}. Die bisherigen Dateien sind am '
            'alten Ort geblieben.'),
  ));
}

/// Dialog nach den Figma-Dialogen „Speicherort der Daten“: zeigt den
/// Datenordner und zieht die Datenbank in einen anderen Ordner um. Liegt dort
/// schon eine Datenbank, entscheidet der Nutzer, welche gilt.
class SpeicherortDialog extends ConsumerStatefulWidget {
  const SpeicherortDialog({super.key});

  @override
  ConsumerState<SpeicherortDialog> createState() => _SpeicherortDialogState();
}

class _SpeicherortDialogState extends ConsumerState<SpeicherortDialog> {
  final _formular = GlobalKey<FormState>();
  Zielordner? _ziel;
  Umzugsart? _art;

  /// Wie viele Dateien jeder Art mit umziehen.
  Map<Dateiart, int> _mit = const {};
  bool _laeuft = false;
  String? _fehler;

  Future<void> _pruefe(String ordner) async {
    final dienst = ref.read(speicherortdienstProvider);
    final ziel = await dienst.pruefe(ordner);
    final mit = {for (final art in Speicherortdienst.ziehtMit) art: await dienst.anzahl(art)};
    if (!mounted) return;
    setState(() {
      _ziel = ziel;
      _mit = mit;
      // Bei einer vorhandenen Datenbank entscheidet der Nutzer ausdrücklich.
      _art = ziel.zustand == Zielzustand.leer ? Umzugsart.kopieren : null;
      _fehler = null;
    });
  }

  Future<void> _waehlen() async {
    final ordner = await ref.read(ordnerwahlProvider)();
    if (ordner == null || !mounted) return;
    await _pruefe(ordner);
  }

  Future<void> _standard() async =>
      _pruefe(await ref.read(speicherortdienstProvider).standardordner());

  Future<void> _anwenden() async {
    final ziel = _ziel!;
    final art = _art!;
    setState(() {
      _laeuft = true;
      _fehler = null;
    });
    try {
      await ref
          .read(speicherortdienstProvider)
          .umziehen(ref.read(datenbankProvider), ziel.ordner, art);
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _laeuft = false;
        _fehler = 'Der Wechsel ist nicht gelungen; die App arbeitet weiter mit dem '
            'bisherigen Ordner. (${fehlerKurz(fehler)})';
      });
      return;
    }
    if (!mounted) return;
    // Die App öffnet die Datenbank am neuen Ort.
    ref.invalidate(speicherortProvider);
    ref.invalidate(datenbankProvider);
    // Und sieht gleich nach ihr wie nach dem Start: Eine Meldung über Schäden
    // gehörte zur bisherigen Datei und stünde sonst bis zum nächsten Takt da.
    // Der Lauf wartet selbst, bis die Datenbank am neuen Ort offen ist.
    unawaited(ref.read(sicherungslaufProvider.notifier).beimStart());
    Navigator.of(context).pop<Umzug>((ordner: ziel.ordner, art: art));
  }

  /// Was beim Kopieren in einen leeren Ordner mitkommt.
  String get _kopierhinweis {
    final dateien = [
      for (final art in Speicherortdienst.ziehtMit)
        if ((_mit[art] ?? 0, _umzugsnamen[art]) case (final n, (final eine, final mehrere)?)
            when n > 0)
          n == 1 ? '1 $eine' : '$n $mehrere',
    ];
    const anfang = 'Dort liegt noch keine Datenbank. Deine Daten werden hineinkopiert';
    if (dateien.isEmpty) return '$anfang. Die bisherige Datei bleibt am alten Ort liegen.';
    final davor = ['die Datenbank', ...dateien.take(dateien.length - 1)].join(', ');
    return '$anfang: $davor und ${dateien.last}. Die bisherigen Dateien bleiben am alten Ort '
        'liegen.';
  }

  List<Widget> _zielhinweis(Zielordner ziel, TextStyle? sekundaer) {
    Widget kritisch(String text) => Hinweisband(typ: StatusTyp.kritisch, text: text);
    switch (ziel.zustand) {
      case Zielzustand.aktuell:
        return [Text('Das ist schon der aktuelle Ordner.', style: sekundaer)];
      case Zielzustand.leer:
        return [Text(_kopierhinweis, style: sekundaer)];
      case Zielzustand.fremd:
        return [
          kritisch('Die Datei $datenbankdatei in diesem Ordner ist keine Datenbank der App. '
              'Wähle einen anderen Ordner.'),
        ];
      case Zielzustand.zuNeu:
        return [
          kritisch('Die Datenbank in diesem Ordner stammt von einer neueren Version der App '
              'und lässt sich mit dieser Version nicht öffnen.'),
        ];
      case Zielzustand.gesperrt:
        return [kritisch('In diesen Ordner kann die App nicht schreiben. Wähle einen anderen.')];
      case Zielzustand.vorhanden:
        final geaendert = ziel.geaendert!;
        String zwei(int n) => n.toString().padLeft(2, '0');
        final ersatz = ref.read(speicherortdienstProvider).ersetztName(ziel.ordner);
        Widget auswahl(Umzugsart art, String titel, String beschreibung) => _Auswahlkarte(
              titel: titel,
              beschreibung: beschreibung,
              gewaehlt: _art == art,
              onTap: _laeuft ? null : () => setState(() => _art = art),
            );
        return [
          Hinweisband(
            typ: StatusTyp.warnung,
            text: 'In diesem Ordner liegt schon eine Datenbank der App, zuletzt geändert am '
                '${datumText(geaendert)} um ${zwei(geaendert.hour)}:${zwei(geaendert.minute)} Uhr.',
          ),
          const SizedBox(height: Mass.abstand20),
          auswahl(
            Umzugsart.verwenden,
            'Diese Datenbank verwenden',
            'Die App arbeitet mit den Daten aus dem Ordner weiter. Deine jetzigen Daten '
                'bleiben am alten Ort liegen.',
          ),
          const SizedBox(height: Mass.abstand8),
          auswahl(
            Umzugsart.ersetzen,
            'Durch meine jetzigen Daten ersetzen',
            'Die vorhandene Datei wird nicht gelöscht, sondern in $ersatz umbenannt.',
          ),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final ort = ref.watch(speicherortProvider).value;
    if (ort == null) {
      return const Dialog(
        child: Padding(
          padding: EdgeInsets.all(Mass.abstand32),
          child: Center(heightFactor: 1, child: CircularProgressIndicator()),
        ),
      );
    }
    final fest = ort.quelle == Speicherortquelle.umgebung;
    final ziel = _ziel;
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);

    return Dialograhmen(
      titel: 'Speicherort der Daten',
      formular: _formular,
      breite: 608,
      speichernText: _art == Umzugsart.verwenden ? 'Verwenden' : 'Umziehen',
      onSpeichern: _laeuft || fest || _art == null ? null : _anwenden,
      // Umziehen verlegt die Datenbank samt Sicherungen in einen anderen Ordner.
      enterSpeichert: false,
      kinder: [
        const Dialoghinweis('In diesem Ordner liegt die Datenbank der App: die Datei '
            '$datenbankdatei samt Sicherungen, Jahresarchiven und Kopien vor Updates und '
            'Wiederherstellungen.'),
        Pfadfeld(
          bezeichnung: 'Aktueller Ordner · ${speicherortquelleText(ort.quelle)}',
          ordner: ort.ordner,
        ),
        const SizedBox(height: Mass.abstand20),
        if (fest)
          Text(
            'Der Ordner ist über die Umgebungsvariable $datenordnerVariable festgelegt und '
            'lässt sich hier nicht ändern.',
            style: sekundaer,
          )
        else
          Row(
            children: [
              OutlinedButton(
                onPressed: _laeuft ? null : _waehlen,
                child: const Text('Ordner wählen …'),
              ),
              if (ort.quelle == Speicherortquelle.gewaehlt) ...[
                const SizedBox(width: Mass.abstand8),
                TextButton(
                  onPressed: _laeuft ? null : _standard,
                  child: const Text('Standardordner verwenden'),
                ),
              ],
            ],
          ),
        const SizedBox(height: Mass.abstand20),
        if (ziel != null) ...[
          Pfadfeld(bezeichnung: 'Neuer Ordner', ordner: ziel.ordner),
          const SizedBox(height: Mass.abstand20),
          ..._zielhinweis(ziel, sekundaer),
          const SizedBox(height: Mass.abstand20),
        ],
        Text(
          'Liegt der Ordner in einer Cloud oder im Netzwerk, öffne die App immer nur auf '
          'einem Gerät gleichzeitig.',
          style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
        ),
        if (_fehler != null) ...[
          const SizedBox(height: Mass.abstand12),
          Text(_fehler!, style: text.bodyMedium?.copyWith(color: AppFarben.statusKritisch)),
        ],
        const SizedBox(height: Mass.abstand20),
      ],
    );
  }
}

/// Figma: „Auswahl · …“ – eine von mehreren Möglichkeiten mit Erklärung.
class _Auswahlkarte extends StatelessWidget {
  const _Auswahlkarte({
    required this.titel,
    required this.beschreibung,
    required this.gewaehlt,
    required this.onTap,
  });

  final String titel;
  final String beschreibung;
  final bool gewaehlt;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final rand = BorderRadius.circular(Mass.radiusKarte);
    return Material(
      color: gewaehlt ? AppFarben.sekundaerContainer : AppFarben.flaecheKarte,
      shape: RoundedRectangleBorder(
        borderRadius: rand,
        side: BorderSide(color: gewaehlt ? AppFarben.primaer : AppFarben.rahmenStandard),
      ),
      child: InkWell(
        borderRadius: rand,
        onTap: onTap,
        child: Padding(
          padding:
              const EdgeInsets.symmetric(horizontal: Mass.abstand16, vertical: Mass.abstand12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                gewaehlt ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                size: 20,
                color: gewaehlt ? AppFarben.primaer : AppFarben.textSekundaer,
              ),
              const SizedBox(width: Mass.abstand12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titel, style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer)),
                    const SizedBox(height: 2),
                    Text(
                      beschreibung,
                      style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
