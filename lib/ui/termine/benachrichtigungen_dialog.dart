import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/benachrichtigungsdienst.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/termine/erinnerungen.dart';
import '../../domain/termine/termine.dart';
import '../einstellungen/einstellungen_anbieter.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import 'benachrichtigungen_anbieter.dart';
import 'termine_anbieter.dart';

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Gilt, solange die Einstellungen noch laden.
const _vorgabe = Erinnerungseinstellungen(aktiv: true, vorlaufTage: 7, stunde: 9);

/// Dialog, in dem sich die Erinnerungen an Termine ein- und ausschalten und
/// Vorlauf und Uhrzeit wählen lassen (Figma: „Dialog · Benachrichtigungen“).
class BenachrichtigungenDialog extends ConsumerStatefulWidget {
  const BenachrichtigungenDialog({super.key});

  @override
  ConsumerState<BenachrichtigungenDialog> createState() => _BenachrichtigungenDialogState();
}

class _BenachrichtigungenDialogState extends ConsumerState<BenachrichtigungenDialog> {
  final _formular = GlobalKey<FormState>();
  late bool _aktiv;
  late int _vorlauf;
  late int _stunde;
  bool _speichert = false;

  @override
  void initState() {
    super.initState();
    final bisher = ref.read(erinnerungseinstellungenProvider) ?? _vorgabe;
    _aktiv = bisher.aktiv;
    _vorlauf = bisher.vorlaufTage;
    _stunde = bisher.stunde;
  }

  Future<void> _speichern() async {
    setState(() => _speichert = true);
    final repo = ref.read(einstellungenRepositoryProvider);
    await repo.setze(Einstellung.benachrichtigungen, _aktiv ? 'ja' : 'nein');
    await repo.setze(Einstellung.benachrichtigungVorlaufTage, '$_vorlauf');
    await repo.setze(Einstellung.benachrichtigungStunde, '$_stunde');
    // Gleich bei Windows nachziehen – auch wenn die App direkt danach geschlossen wird.
    final dienst = ref.read(benachrichtigungsdienstProvider);
    final termine = ref.read(terminlisteProvider).value?.termine;
    if (dienst.verfuegbar && (termine != null || !_aktiv)) {
      try {
        await dienst.vormerken(_aktiv ? _plan(termine!) : const []);
      } catch (_) {
        // Der Abgleich der App versucht es gleich noch einmal.
      }
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// Die Erinnerungen, die sich aus der Auswahl im Dialog ergeben.
  List<Erinnerung> _plan(List<Termin> termine) => planeErinnerungen(
        termine: termine,
        jetzt: ref.read(uhrProvider)(),
        vorlaufTage: _vorlauf,
        stunde: _stunde,
      );

  Future<void> _probe() async {
    final melder = ScaffoldMessenger.of(context);
    String meldung;
    try {
      await ref.read(benachrichtigungsdienstProvider).zeigen(
            titel: 'Probe der Finanzplanung',
            text: 'So erinnert dich Windows an Termine und Fristen. '
                'Ein Klick öffnet die Terminliste.',
          );
      meldung = 'Probe gesendet. Kommt nichts an, prüfe die Benachrichtigungen '
          'in den Windows-Einstellungen.';
    } catch (_) {
      meldung = 'Die Probe ließ sich nicht senden.';
    }
    melder.showSnackBar(SnackBar(content: Text(meldung)));
  }

  /// Was mit der gewählten Einstellung bei Windows vorgemerkt ist.
  String _stand(List<Termin>? termine, {required bool verfuegbar}) {
    if (!verfuegbar) {
      return 'Auf diesem Gerät kann die Finanzplanung keine Windows-Benachrichtigungen zeigen.';
    }
    if (!_aktiv) return 'Ausgeschaltet – Windows zeigt keine Erinnerungen der Finanzplanung.';
    if (termine == null) return 'Die Termine werden noch geladen.';
    final plan = _plan(termine);
    if (plan.isEmpty) return 'Derzeit steht kein Termin an, an den zu erinnern wäre.';
    final naechste = plan.first.zeitpunkt;
    final wann = 'am ${datumText(naechste)} um ${uhrzeitText(naechste.hour)}';
    return plan.length == 1
        ? 'Damit ist 1 Erinnerung vorgemerkt: $wann.'
        : 'Damit sind ${plan.length} Erinnerungen vorgemerkt, die nächste $wann.';
  }

  @override
  Widget build(BuildContext context) {
    final verfuegbar = ref.watch(benachrichtigungsdienstProvider).verfuegbar;
    final termine = ref.watch(terminlisteProvider).value?.termine;

    return Dialograhmen(
      titel: 'Benachrichtigungen',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      nebenaktionText: 'Probe senden',
      onNebenaktion: verfuegbar ? _probe : null,
      kinder: [
        const Dialoghinweis(
          'Windows erinnert dich an Termine und Fristen – auch wenn die Finanzplanung '
          'geschlossen ist. Der Rechner muss zur gewählten Uhrzeit eingeschaltet sein.',
        ),
        Formularzeile(felder: [
          DropdownButtonFormField<bool>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _aktiv,
            decoration: const InputDecoration(labelText: 'Benachrichtigungen'),
            items: const [
              DropdownMenuItem(value: true, child: Text('Ein')),
              DropdownMenuItem(value: false, child: Text('Aus')),
            ],
            onChanged: (wert) => setState(() => _aktiv = wert ?? _aktiv),
          ),
        ]),
        Formularzeile(felder: [
          DropdownButtonFormField<int>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _vorlauf,
            decoration: const InputDecoration(
              labelText: 'Vorab erinnern',
              helperText: 'zusätzlich zum Tag selbst',
            ),
            items: [
              // Ein anderswo gesetzter Wert bleibt wählbar.
              for (final tage in {...vorlaufAuswahl, _vorlauf}.toList()..sort())
                DropdownMenuItem(value: tage, child: Text(vorlaufText(tage))),
            ],
            onChanged: _aktiv ? (wert) => setState(() => _vorlauf = wert ?? _vorlauf) : null,
          ),
          DropdownButtonFormField<int>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _stunde,
            decoration: const InputDecoration(
              labelText: 'Uhrzeit',
              helperText: 'der Rechner muss dann laufen',
            ),
            items: [
              for (final stunde in {...stundenAuswahl, _stunde}.toList()..sort())
                DropdownMenuItem(value: stunde, child: Text(uhrzeitText(stunde))),
            ],
            onChanged: _aktiv ? (wert) => setState(() => _stunde = wert ?? _stunde) : null,
          ),
        ]),
        Dialoghinweis(_stand(termine, verfuegbar: verfuegbar)),
      ],
    );
  }
}
