import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/posten_repository.dart';
import '../../domain/posten/einnahmencheck.dart';
import '../../domain/posten/monatswert.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/formularzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/status_chip.dart';
import 'betrag_aendern_dialog.dart';
import 'posten_anbieter.dart';

/// Dialog zum Anlegen und Bearbeiten einer wiederkehrenden Einnahme oder
/// Ausgabe (Figma: „Dialog · Ausgabe bearbeiten“).
class PostenDialog extends ConsumerStatefulWidget {
  const PostenDialog({super.key, required this.art, this.bisher, this.eingang});

  final Postenart art;

  /// Der zu bearbeitende Posten; `null` legt einen neuen an.
  final Posten? bisher;

  /// Der jüngste Eingang zu dieser Einnahme im Haushaltsbuch; weicht er vom
  /// Plan ab, weist der Dialog darauf hin (Figma: „Dialog · Einnahme
  /// bearbeiten (Abgleich)“).
  final Eingang? eingang;

  @override
  ConsumerState<PostenDialog> createState() => _PostenDialogState();
}

class _PostenDialogState extends ConsumerState<PostenDialog> {
  final _formular = GlobalKey<FormState>();
  late final _bezeichnung = TextEditingController(text: widget.bisher?.bezeichnung);
  late final _betrag = TextEditingController(
    text: widget.bisher == null ? '' : zahlText(widget.bisher!.betrag),
  );
  late final _beginn = _datumsfeld(widget.bisher?.beginn);
  late final _ende = _datumsfeld(widget.bisher?.ende);
  late final _notiz = TextEditingController(text: widget.bisher?.notiz);
  late String? _kategorie = widget.bisher?.kategorie;
  late String? _intervall = widget.bisher?.intervall;
  late String? _kostenart = widget.bisher?.kostenart;
  bool _speichert = false;

  bool get _istAusgabe => widget.art == Postenart.ausgabe;

  static TextEditingController _datumsfeld(DateTime? d) =>
      TextEditingController(text: d == null ? '' : datumText(d));

  @override
  void dispose() {
    for (final c in [_bezeichnung, _betrag, _beginn, _ende, _notiz]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Zeigt beim Ausfüllen den Monatswert und ab wann bzw. bis wann er zählt.
  String _vorschau(Map<String, int> intervalle) {
    final betrag = zahlAusText(_betrag.text);
    if (betrag == null) return 'Betrag und Intervall ergeben den Monatswert.';
    final beginn = datumAusText(_beginn.text);
    final ende = datumAusText(_ende.text);
    final zeitraum = switch ((beginn, ende)) {
      (null, null) => 'zählt unbefristet',
      (final b?, null) => 'zählt ab ${datumText(b)}',
      (null, final e?) => 'zählt bis ${datumText(e)}',
      (final b?, final e?) => 'zählt vom ${datumText(b)} bis ${datumText(e)}',
    };
    return 'Monatswert ${euro(monatswert(betrag, intervalle[_intervall]))} · $zeitraum';
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(postenRepositoryProvider).speichern(Posten(
          id: widget.bisher?.id,
          art: widget.art,
          bezeichnung: _bezeichnung.text.trim(),
          kategorie: _kategorie!,
          kostenart: _istAusgabe ? _kostenart : null,
          betrag: zahlAusText(_betrag.text)!,
          intervall: _intervall!,
          beginn: datumAusText(_beginn.text),
          ende: datumAusText(_ende.text),
          notiz: _notiz.text.trim(),
        ));
    if (mounted) Navigator.of(context).pop();
  }

  /// Öffnet „Betrag ändern“ für den gespeicherten Posten – vorbelegt mit dem
  /// abweichenden Eingang, wenn es einen gibt.
  Future<void> _betragAendern() async {
    final eingang = widget.eingang;
    final abweichend = eingang != null && eingang.abweichend;
    final geaendert = await showDialog<bool>(
      context: context,
      builder: (_) => BetragAendernDialog(
        posten: widget.bisher!,
        vorgabeBetrag: abweichend ? eingang.betrag : null,
        vorgabeAb: abweichend ? eingang.monat : null,
      ),
    );
    if (geaendert == true && mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    final posten = widget.bisher!;
    final bestaetigt = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_istAusgabe ? 'Ausgabe löschen?' : 'Einnahme löschen?'),
        content: Text('„${posten.bezeichnung}“ wird gelöscht und zählt dann in keinem Monat mehr. '
            'Soll der Posten nur enden, trage stattdessen ein Ende ein.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Abbrechen'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppFarben.statusKritisch),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
    if (bestaetigt != true) return;
    await ref.read(postenRepositoryProvider).loeschen(posten);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final kategorien = ref
        .watch(listenwerteProvider(
            _istAusgabe ? Listen.kategorienAusgaben : Listen.kategorienEinnahmen))
        .value;
    final kostenarten = ref.watch(listenwerteProvider(Listen.kostenarten)).value;
    final intervalle = ref.watch(intervalleProvider).value;
    final stichtag = ref.watch(stichtagProvider);
    final eingang = widget.eingang;

    if (kategorien == null || kostenarten == null || intervalle == null) {
      return const Dialog(
        child: Padding(
          padding: EdgeInsets.all(Mass.abstand32),
          child: Center(heightFactor: 1, child: CircularProgressIndicator()),
        ),
      );
    }
    _intervall ??= intervalle.containsKey('monatlich') ? 'monatlich' : intervalle.keys.firstOrNull;
    if (_istAusgabe) _kostenart ??= kostenarten.firstOrNull;

    const pfeil = Icon(Icons.keyboard_arrow_down, size: 20);
    // Ein gespeicherter Wert bleibt wählbar, auch wenn er nicht mehr in der Liste steht.
    List<DropdownMenuItem<String>> auswahl(Iterable<String> werte, String? aktuell) => [
          for (final w in {...werte, ?aktuell})
            DropdownMenuItem(value: w, child: Text(w, overflow: TextOverflow.ellipsis)),
        ];
    final was = _istAusgabe ? 'Ausgabe' : 'Einnahme';
    final notiz = TextFormField(
      controller: _notiz,
      decoration: const InputDecoration(labelText: 'Notiz'),
    );

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 608),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Mass.abstand24),
          child: Form(
            key: _formular,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.bisher == null ? 'Neue $was' : '$was bearbeiten',
                  style: text.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
                ),
                const SizedBox(height: Mass.abstand24),
                if (eingang != null && eingang.abweichend) ...[
                  Hinweisband(
                    typ: StatusTyp.warnung,
                    text: 'Eingang ${monatLang(eingang.monat)}: ${euro(eingang.betrag)} – '
                        '${euro(eingang.abweichung.abs())} '
                        '${eingang.abweichung > 0 ? 'mehr' : 'weniger'} als geplant.',
                  ),
                  const SizedBox(height: Mass.abstand20),
                ],
                Formularzeile(felder: [
                  TextFormField(
                    controller: _bezeichnung,
                    autofocus: widget.bisher == null,
                    decoration: const InputDecoration(labelText: 'Bezeichnung'),
                    validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
                  ),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    icon: pfeil,
                    initialValue: _kategorie,
                    decoration: const InputDecoration(labelText: 'Kategorie'),
                    items: auswahl(kategorien, _kategorie),
                    onChanged: (w) => _kategorie = w,
                    validator: (w) => w == null ? 'Pflichtfeld' : null,
                  ),
                ]),
                Formularzeile(felder: [
                  TextFormField(
                    controller: _betrag,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Betrag', suffixText: '€'),
                    validator: (t) {
                      final betrag = zahlAusText(t ?? '');
                      if (betrag == null) return 'Betrag angeben, z. B. 120,00';
                      return betrag < 0 ? 'Betrag darf nicht negativ sein' : null;
                    },
                  ),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    icon: pfeil,
                    initialValue: _intervall,
                    decoration: const InputDecoration(labelText: 'Intervall'),
                    items: auswahl(intervalle.keys, _intervall),
                    // Der Monatswert in der Vorschau hängt vom Intervall ab.
                    onChanged: (w) => setState(() => _intervall = w),
                    validator: (w) => w == null ? 'Pflichtfeld' : null,
                  ),
                ]),
                Formularzeile(felder: [
                  DatumFeld(
                    controller: _beginn,
                    bezeichnung: 'Beginn (optional)',
                    kalenderStart: stichtag,
                  ),
                  DatumFeld(
                    controller: _ende,
                    bezeichnung: 'Ende (optional)',
                    kalenderStart: stichtag,
                    pruefen: (ende) {
                      final beginn = datumAusText(_beginn.text);
                      return (beginn != null && ende.isBefore(beginn))
                          ? 'Ende liegt vor dem Beginn'
                          : null;
                    },
                  ),
                ]),
                Formularzeile(felder: [
                  if (_istAusgabe)
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      icon: pfeil,
                      initialValue: _kostenart,
                      decoration: const InputDecoration(labelText: 'Art'),
                      items: auswahl(kostenarten, _kostenart),
                      onChanged: (w) => _kostenart = w,
                    ),
                  notiz,
                ]),
                ListenableBuilder(
                  listenable: Listenable.merge([_betrag, _beginn, _ende]),
                  builder: (context, _) => Text(
                    _vorschau(intervalle),
                    style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                  ),
                ),
                const SizedBox(height: Mass.abstand24),
                Row(
                  children: [
                    if (widget.bisher != null)
                      TextButton(
                        style: TextButton.styleFrom(foregroundColor: AppFarben.statusKritisch),
                        onPressed: _speichert ? null : _loeschen,
                        child: const Text('Löschen'),
                      ),
                    if (widget.bisher != null)
                      TextButton(
                        onPressed: _speichert ? null : _betragAendern,
                        child: const Text('Betrag ändern ab …'),
                      ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Abbrechen'),
                    ),
                    const SizedBox(width: Mass.abstand8),
                    FilledButton(
                      onPressed: _speichert ? null : _speichern,
                      child: const Text('Speichern'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
