import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/benachrichtigungsdienst.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/termine/erinnerungen.dart';
import '../../domain/termine/termine.dart';
import '../../domain/termine/termingruppen.dart';
import '../design/tokens.dart';
import '../einstellungen/einstellungen_anbieter.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import 'benachrichtigungen_anbieter.dart';
import 'termine_anbieter.dart';

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Gilt, solange die Einstellungen noch laden.
const _vorgabe = Erinnerungseinstellungen(aktiv: true, vorlaufTage: 7, stunde: 9);

/// Dialog, in dem sich die Erinnerungen an Termine ein- und ausschalten,
/// Vorlauf und Uhrzeit und je Gruppe ein eigener Vorlauf oder „nicht
/// erinnern“ wählen lassen (Figma: „Dialog · Benachrichtigungen“).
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
  late Map<Termingruppe, Gruppenwahl> _jeGruppe;

  /// Die Wahl je Gruppe, wie sie beim Öffnen gespeichert war.
  late Map<Termingruppe, Gruppenwahl> _gespeichert;

  /// Ob die Einstellungen beim Öffnen geladen waren. Sonst bleibt die
  /// gespeicherte Wahl je Gruppe unangetastet – sie ließe sich nicht wiederherstellen.
  late bool _geladen;
  bool _speichert = false;
  String? _fehler;

  @override
  void initState() {
    super.initState();
    final geladen = ref.read(erinnerungseinstellungenProvider);
    final bisher = geladen ?? _vorgabe;
    _geladen = geladen != null;
    _aktiv = bisher.aktiv;
    _vorlauf = bisher.vorlaufTage;
    _stunde = bisher.stunde;
    _gespeichert = bisher.jeGruppe;
    _jeGruppe = Map.of(bisher.jeGruppe);
  }

  /// Die Auswahl im Dialog, noch ungespeichert.
  Erinnerungseinstellungen get _auswahl => Erinnerungseinstellungen(
        aktiv: _aktiv,
        vorlaufTage: _vorlauf,
        stunde: _stunde,
        jeGruppe: _jeGruppe,
      );

  Future<void> _speichern() async {
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    final repo = ref.read(einstellungenRepositoryProvider);
    try {
      await repo.setzeMehrere({
        Einstellung.benachrichtigungen: _aktiv ? 'ja' : 'nein',
        Einstellung.benachrichtigungVorlaufTage: '$_vorlauf',
        Einstellung.benachrichtigungStunde: '$_stunde',
        if (_geladen) Einstellung.benachrichtigungJeGruppe: schreibeGruppenwahl(_jeGruppe),
      });
    } catch (fehler) {
      // Der Dialog bleibt offen, nennt den Fehler und gibt „Speichern“ frei.
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = 'Die Einstellungen ließen sich nicht speichern. (${fehlerKurz(fehler)})';
      });
      return;
    }
    // Gleich bei Windows nachziehen – auch wenn die App direkt danach geschlossen wird.
    final dienst = ref.read(benachrichtigungsdienstProvider);
    final termine = ref.read(vormerktermineProvider).value?.termine;
    // Ohne geladene Wahl je Gruppe oder solange noch ein Steuerjahr rechnet, wäre der Plan
    // falsch; dann gleicht die App selbst ab.
    if (dienst.verfuegbar && (!_aktiv || (_geladen && termine != null))) {
      try {
        // Ausgeschaltet ist der Plan leer, auch wenn die Termine noch laden.
        await dienst.vormerken(_plan(termine ?? const []));
      } catch (_) {
        // Der Abgleich der App versucht es gleich noch einmal.
      }
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// Die Erinnerungen, die sich aus der Auswahl im Dialog ergeben – mit
  /// derselben Rechnung wie der Plan, den die App bei Windows vormerkt.
  List<Erinnerung> _plan(List<Termin> termine) => erinnerungsplanFuer(
        termine: termine,
        einstellungen: _auswahl,
        jetzt: ref.read(uhrProvider)(),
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
    if (plan.isEmpty) {
      final alleStumm = Termingruppe.values.every((g) => _jeGruppe[g]?.nichtErinnern ?? false);
      return alleStumm
          ? 'Alle Gruppen stehen auf „Nicht erinnern“ – Windows zeigt keine Erinnerungen '
              'der Finanzplanung.'
          : 'Derzeit steht kein Termin an, an den zu erinnern wäre.';
    }
    final naechste = plan.first.zeitpunkt;
    final wann = 'am ${datumText(naechste)} um ${uhrzeitText(naechste.hour)}';
    return plan.length == 1
        ? 'Damit ist 1 Erinnerung vorgemerkt: $wann.'
        : 'Damit sind ${plan.length} Erinnerungen vorgemerkt, die nächste $wann.';
  }

  /// Auswahlfeld einer Gruppe: „Wie oben“, die Vorläufe und „Nicht erinnern“.
  /// Gesperrt, solange die Einstellungen beim Öffnen nicht geladen waren.
  Widget _gruppenfeld(Termingruppe g) {
    final gespeichert = _gespeichert[g]?.tage;
    return DropdownButtonFormField<Gruppenwahl?>(
      isExpanded: true,
      icon: _pfeil,
      initialValue: _jeGruppe[g],
      decoration: InputDecoration(labelText: g.titel, helperText: g.inhalt),
      items: [
        for (final wahl in <Gruppenwahl?>[
          null,
          // Ein anderswo gesetzter Vorlauf bleibt an seiner Stelle wählbar – auch
          // nachdem im Dialog ein anderer gewählt wurde.
          for (final tage in {...vorlaufAuswahl, ?gespeichert}.toList()..sort())
            Gruppenwahl.vorlauf(tage),
          const Gruppenwahl.nichtErinnern(),
        ])
          DropdownMenuItem(value: wahl, child: Text(gruppenwahlText(wahl))),
      ],
      onChanged: _aktiv && _geladen
          ? (wahl) => setState(() {
                if (wahl == null) {
                  _jeGruppe.remove(g);
                } else {
                  _jeGruppe[g] = wahl;
                }
              })
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final verfuegbar = ref.watch(benachrichtigungsdienstProvider).verfuegbar;
    final termine = ref.watch(erinnerungstermineProvider).value?.termine;
    // Gelesen wird er erst beim Speichern; so ist er dann schon geladen.
    ref.watch(vormerktermineProvider);
    const gruppen = Termingruppe.values;

    return Dialograhmen(
      titel: 'Benachrichtigungen',
      formular: _formular,
      breite: 608,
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
        const _Abschnitt(
          'Je Gruppe',
          untertitel: 'Ohne eigene Wahl gilt „Vorab erinnern“ von oben. „Nicht erinnern“ '
              'betrifft nur Windows – in der Liste und auf dem Dashboard bleibt der Termin.',
        ),
        // Zeilenweise, links vor rechts in der Reihenfolge der Gruppen.
        for (var i = 0; i < gruppen.length; i += 2)
          Formularzeile(felder: [
            _gruppenfeld(gruppen[i]),
            if (i + 1 < gruppen.length) _gruppenfeld(gruppen[i + 1]),
          ]),
        Dialoghinweis(_stand(termine, verfuegbar: verfuegbar)),
        if (_fehler case final fehler?)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Text(
              fehler,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: AppFarben.statusKritisch),
            ),
          ),
      ],
    );
  }
}

/// Überschrift eines Abschnitts im Dialog mit einer kurzen Erklärung darunter.
class _Abschnitt extends StatelessWidget {
  const _Abschnitt(this.titel, {required this.untertitel});

  final String titel;
  final String untertitel;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: Mass.abstand12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titel, style: text.titleSmall?.copyWith(color: AppFarben.textPrimaer)),
          const SizedBox(height: Mass.abstand4),
          Text(untertitel, style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer)),
        ],
      ),
    );
  }
}
