import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/termine_repository.dart';
import '../../domain/termine/termine.dart';
import '../../domain/termine/wiederholung.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/rueckfrage.dart';
import 'termine_anbieter.dart';

/// Wert der Auswahl „Wiederholen“ für „alle … Monate“; die Zahl steht dann im
/// Feld „Abstand“. „einmalig“ ist `null`, ein fester Rhythmus seine Monate.
const _frei = -1;

/// Dialog zum Anlegen und Bearbeiten eines eigenen Termins
/// (Figma: „Dialog · Termin bearbeiten“). Schließt nach dem Speichern mit dem
/// Datum, unter dem der Termin in der Liste steht – bei einer Wiederholung das
/// nächste offene Vorkommen.
class TerminDialog extends ConsumerStatefulWidget {
  const TerminDialog({super.key, this.bisher});

  /// Der zu bearbeitende Termin; `null` legt einen neuen an.
  final TerminZeile? bisher;

  @override
  ConsumerState<TerminDialog> createState() => _TerminDialogState();
}

class _TerminDialogState extends ConsumerState<TerminDialog> {
  final _formular = GlobalKey<FormState>();
  late final _termin = TextEditingController(text: widget.bisher?.termin);
  late final _datum = DatumController(
    art: Datumsart.kuenftig,
    text: widget.bisher == null ? '' : datumText(widget.bisher!.datum),
  );
  late final _bereich = TextEditingController(
    text: widget.bisher?.bereich ?? Terminquelle.eigene.bereich,
  );
  final _bereichFokus = FocusNode();

  /// Auswahl „Wiederholen“: Ein gespeicherter Abstand, den die Auswahl fest
  /// anbietet, zeigt diesen Eintrag; jeder andere „alle … Monate“ mit der Zahl.
  late int? _wahl = _gespeicherteWahl;
  late final _abstand = TextEditingController(
    text: _gespeicherteWahl == _frei ? '${widget.bisher!.wiederholenMonate}' : '',
  );
  late final _bis = DatumController(
    art: Datumsart.kuenftig,
    text: switch (widget.bisher?.wiederholenBis) {
      final bis? => datumText(bis),
      null => '',
    },
  );
  late final _notiz = TextEditingController(text: widget.bisher?.notiz ?? '');
  bool _speichert = false;
  String? _fehler;

  @override
  void dispose() {
    _termin.dispose();
    _datum.dispose();
    _bereich.dispose();
    _bereichFokus.dispose();
    _abstand.dispose();
    _bis.dispose();
    _notiz.dispose();
    super.dispose();
  }

  /// Die Auswahl zum gespeicherten Abstand – fest gerechnet, denn das Feld
  /// „Abstand“ entsteht erst, wenn die Auswahl schon gewechselt haben kann.
  int? get _gespeicherteWahl => switch (widget.bisher?.wiederholenMonate) {
        final n? when wiederholt(n) => wiederholungsauswahl.contains(n) ? n : _frei,
        _ => null,
      };

  /// Der Abstand im Feld „Abstand“; `null`, wenn er keine ganze Zahl im
  /// erlaubten Bereich ist. Nur Ziffern zählen – `int.tryParse` läse auch
  /// „+12“ oder „0x0C“ und speicherte einen Wert, den das Feld nicht zeigt.
  static int? _abstandAus(String text) {
    final eingabe = text.trim();
    if (!RegExp(r'^\d+$').hasMatch(eingabe)) return null;
    final n = int.tryParse(eingabe);
    return n != null && n >= 1 && n <= hoechsterAbstandMonate ? n : null;
  }

  /// Ob „Bis“ vor dem Datum liegt – dann ist die Eingabe falsch, und auch die
  /// Hilfszeile schweigt, statt eine Reihe zu beschreiben, die nie entsteht.
  static bool _bisVorDatum(DateTime? datum, DateTime bis) =>
      datum != null && nurDatum(bis).isBefore(nurDatum(datum));

  /// Der Abstand nach Auswahl und Feld; `null` bei „einmalig“ und bei einem
  /// unlesbaren freien Abstand.
  int? get _monate => _wahl == _frei ? _abstandAus(_abstand.text) : _wahl;

  /// Die Haken dieses Termins; ein neuer hat keine.
  Set<DateTime> _erledigt(Map<int, Set<DateTime>> jeTermin) =>
      widget.bisher == null ? const {} : jeTermin[widget.bisher!.id] ?? const {};

  /// Text der Hilfszeile – nur bei einer Wiederholung mit gültigen Angaben.
  /// Datum und „Bis“ lesen über ihren Controller, damit „15.1.“ im Dezember
  /// auch hier der kommende Januar ist.
  String? _hinweis(DateTime stichtag, Set<DateTime> erledigt) {
    final monate = _monate;
    final datum = _datum.datum(ref);
    final bis = _bis.datum(ref);
    if (monate == null ||
        datum == null ||
        (bis == null && _bis.text.trim().isNotEmpty) ||
        (bis != null && _bisVorDatum(datum, bis))) {
      return null;
    }
    return wiederholungshinweis(
      erstes: datum,
      monate: monate,
      wiederholenBis: bis,
      stichtag: stichtag,
      erledigt: erledigt,
    );
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    final datum = _datum.datum(ref)!;
    final monate = _monate;
    // Bei „einmalig“ bleibt ein verborgenes „Bis“ ungespeichert.
    final bis = monate == null ? null : _bis.datum(ref);
    final bereich = _bereich.text.trim();
    final notiz = _notiz.text.trim();
    final stichtag = ref.read(stichtagProvider);
    final erledigt = _erledigt(ref.read(eigeneErledigtProvider));
    try {
      await ref.read(termineRepositoryProvider).speichern(
            TermineRepository.eintrag(
              datum: datum,
              termin: _termin.text.trim(),
              bereich: bereich.isEmpty ? Terminquelle.eigene.bereich : bereich,
              wiederholenMonate: monate,
              wiederholenBis: bis,
              notiz: notiz.isEmpty ? null : notiz,
            ),
            id: widget.bisher?.id,
          );
    } catch (fehler) {
      _fehlerZeigen('Der Termin ließ sich nicht speichern. (${fehlerKurz(fehler)})');
      return;
    }
    if (!mounted) return;
    schliesseDialog(
      context,
      uebersichtsdatum(
        erstes: datum,
        monate: monate,
        wiederholenBis: bis,
        stichtag: stichtag,
        erledigt: erledigt,
      ),
    );
  }

  Future<void> _loeschen() async {
    final termin = widget.bisher!;
    // Maßgeblich ist der gespeicherte Stand, nicht die Auswahl im Formular.
    final bestaetigt = wiederholt(termin.wiederholenMonate)
        ? await loeschenBestaetigen(
            context,
            'Termin mit allen Wiederholungen löschen?',
            '„${termin.termin}“ (${rhythmusText(termin.wiederholenMonate)} ab '
                '${datumText(termin.datum)}) wird mit allen Wiederholungen gelöscht. '
                'Erledigte Termine bleiben im Verlauf.',
            // Hier verschwindet mehr als der eine Termin, an dem gelöscht wird.
            gefuellt: true,
          )
        : await loeschenBestaetigen(
            context,
            'Termin löschen?',
            '„${termin.termin}“ am ${datumText(termin.datum)} wird gelöscht.',
          );
    if (!bestaetigt || !mounted) return;
    setState(() => _fehler = null);
    try {
      await ref.read(termineRepositoryProvider).loeschen(termin.id);
    } catch (fehler) {
      _fehlerZeigen('Der Termin ließ sich nicht löschen. (${fehlerKurz(fehler)})');
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// Der Dialog bleibt offen, nennt den Fehler und gibt die Knöpfe frei.
  void _fehlerZeigen(String text) {
    if (!mounted) return;
    setState(() {
      _speichert = false;
      _fehler = text;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bereiche = ref.watch(terminbereicheProvider);
    final stichtag = ref.watch(stichtagProvider);
    final erledigt = _erledigt(ref.watch(eigeneErledigtProvider));
    final text = Theme.of(context).textTheme;

    return Dialograhmen(
      titel: widget.bisher == null ? 'Neuer Termin' : 'Termin bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: widget.bisher == null || _speichert ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          TextFormField(
            controller: _termin,
            autofocus: widget.bisher == null,
            decoration: const InputDecoration(labelText: 'Termin'),
            validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
          ),
        ]),
        Formularzeile(felder: [
          DatumFeld(
            controller: _datum,
            bezeichnung: 'Datum',
            kalenderStart: stichtag,
            pflicht: true,
          ),
          // Freier Text mit Vorschlägen. Sie klappen nach oben auf,
          // damit die Buttons darunter erreichbar bleiben.
          Autocomplete<String>(
            textEditingController: _bereich,
            focusNode: _bereichFokus,
            optionsViewOpenDirection: OptionsViewOpenDirection.up,
            optionsBuilder: (eingabe) {
              final gesucht = eingabe.text.trim().toLowerCase();
              return bereiche.where((b) {
                final bereich = b.toLowerCase();
                return bereich.contains(gesucht) && bereich != gesucht;
              });
            },
            fieldViewBuilder: (context, controller, fokus, onAbgeschickt) => TextFormField(
              controller: controller,
              focusNode: fokus,
              decoration: const InputDecoration(labelText: 'Bereich'),
              // Die Schreibmarke bleibt nach Enter im Feld.
              onEditingComplete: () {},
              onFieldSubmitted: (_) {
                // Enter übernimmt einen offenen Vorschlag; ohne Vorschlag
                // speichert es. Ein Vorschlag ändert immer den Text, denn die
                // Liste enthält nie, was schon dasteht.
                final vorher = controller.text;
                onAbgeschickt();
                if (controller.text == vorher) Dialograhmen.speichernAusloesen(context);
              },
            ),
          ),
        ]),
        // Feste Plätze: „Abstand“ erscheint rechts neben „Wiederholen“, „Bis“
        // in der Zeile darunter – sonst verschiebt ein Wechsel der Auswahl nichts.
        Formularzeile(felder: [
          DropdownButtonFormField<int?>(
            isExpanded: true,
            icon: const Icon(Icons.keyboard_arrow_down, size: 20),
            initialValue: _wahl,
            decoration: const InputDecoration(labelText: 'Wiederholen'),
            items: [
              for (final wert in [null, ...wiederholungsauswahl, _frei])
                DropdownMenuItem(
                  value: wert,
                  child: Text(
                    wert == _frei ? 'alle … Monate' : rhythmusText(wert),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (wert) => setState(() => _wahl = wert),
          ),
          if (_wahl == _frei)
            ListenableBuilder(
              listenable: _abstand,
              builder: (context, _) => TextFormField(
                controller: _abstand,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Abstand',
                  suffixText: _abstandAus(_abstand.text) == 1 ? 'Monat' : 'Monate',
                ),
                validator: (t) => _abstandAus(t ?? '') == null
                    ? 'Ganze Zahl von 1 bis $hoechsterAbstandMonate'
                    : null,
              ),
            )
          else
            const SizedBox.shrink(),
        ]),
        if (_wahl != null) ...[
          Formularzeile(felder: [
            DatumFeld(
              controller: _bis,
              bezeichnung: 'Bis',
              kalenderStart: stichtag,
              hilfe: 'Leer: ohne Ende',
              pruefen: (bis) =>
                  _bisVorDatum(_datum.datum(ref), bis) ? '„Bis“ liegt vor dem Datum' : null,
            ),
            const SizedBox.shrink(),
          ]),
          ListenableBuilder(
            listenable: Listenable.merge([_datum, _abstand, _bis]),
            builder: (context, _) {
              final hinweis = _hinweis(stichtag, erledigt);
              return hinweis == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(bottom: Mass.abstand20),
                      child: Text(
                        hinweis,
                        style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                      ),
                    );
            },
          ),
        ],
        // Mehrzeilig: Enter macht hier einen Zeilenumbruch, statt zu speichern.
        Formularzeile(felder: [
          TextFormField(
            controller: _notiz,
            minLines: 2,
            maxLines: 4,
            keyboardType: TextInputType.multiline,
            decoration: const InputDecoration(labelText: 'Notiz'),
          ),
        ]),
        if (_fehler case final fehler?)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Text(fehler, style: text.bodySmall?.copyWith(color: AppFarben.statusKritisch)),
          ),
      ],
    );
  }
}
