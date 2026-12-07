import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/seed/listen.dart' as listen;
import '../../domain/vermoegen/jahresendstand.dart';
import '../design/tokens.dart';
import '../kredite/kredite_anbieter.dart';
import '../widgets/betragsfeld.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import 'vermoegen_anbieter.dart';

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Prüft einen Betrag, der nicht negativ sein darf; [groesserNull] verlangt
/// zusätzlich mehr als 0.
String? _betragPruefen(String? text, {bool groesserNull = false}) {
  final betrag = zahlAusText(text ?? '');
  if (betrag == null) return 'Betrag angeben, z. B. 1.250,00';
  if (groesserNull && betrag <= 0) return 'Betrag muss größer als 0 sein';
  return betrag < 0 ? 'Betrag darf nicht negativ sein' : null;
}

List<DropdownMenuItem<String>> _auswahl(Iterable<String> werte, String aktuell) => [
      // Ein gespeicherter Wert bleibt wählbar, auch wenn er nicht mehr in der Liste steht.
      for (final w in {...werte, aktuell})
        DropdownMenuItem(value: w, child: Text(w, overflow: TextOverflow.ellipsis)),
    ];

/// Dialog zum Anlegen und Bearbeiten einer Vermögensposition
/// (Figma: „Dialog · Position bearbeiten“).
class PositionDialog extends ConsumerStatefulWidget {
  const PositionDialog({super.key, this.bisher});

  /// Die zu bearbeitende Position; `null` legt eine neue an.
  final VermoegenZeile? bisher;

  @override
  ConsumerState<PositionDialog> createState() => _PositionDialogState();
}

class _PositionDialogState extends ConsumerState<PositionDialog> {
  final _formular = GlobalKey<FormState>();
  late final _bezeichnung = TextEditingController(text: widget.bisher?.bezeichnung);
  late final _institut = TextEditingController(text: widget.bisher?.institut);
  late final _stand = TextEditingController(
    text: widget.bisher == null ? '' : zahlText(widget.bisher!.stand),
  );
  late final _standPer = DatumController(
    art: Datumsart.vergangen,
    text: switch (widget.bisher) {
      null => datumText(ref.read(stichtagProvider)),
      final p => p.standPer == null ? '' : datumText(p.standPer!),
    },
  );
  late final _notiz = TextEditingController(text: widget.bisher?.notiz);
  late String _art = widget.bisher?.art ?? listen.vermoegensarten.first;
  late bool _liquide = widget.bisher?.liquide ?? true;
  bool _speichert = false;

  @override
  void dispose() {
    for (final c in [_bezeichnung, _institut, _stand, _standPer, _notiz]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(vermoegenRepositoryProvider).speicherePosition(
          VermoegenspositionenCompanion(
            bezeichnung: Value(_bezeichnung.text.trim()),
            art: Value(_art),
            institut: Value(_institut.text.trim()),
            stand: Value(zahlAusText(_stand.text)!),
            standPer: Value(_standPer.datum(ref)),
            liquide: Value(_liquide),
            notiz: Value(_notiz.text.trim()),
          ),
          id: widget.bisher?.id,
        );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    final p = widget.bisher!;
    final ja = await loeschenBestaetigen(
      context,
      'Position löschen?',
      '„${p.bezeichnung}“ mit ${euro(p.stand)} wird gelöscht.',
    );
    if (!ja) return;
    await ref.read(vermoegenRepositoryProvider).loeschePosition(p.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Dialograhmen(
      titel: widget.bisher == null ? 'Neue Position' : 'Position bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: widget.bisher == null || _speichert ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          TextFormField(
            controller: _bezeichnung,
            autofocus: widget.bisher == null,
            decoration: const InputDecoration(labelText: 'Position'),
            validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
          ),
        ]),
        Formularzeile(felder: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _art,
            decoration: const InputDecoration(labelText: 'Art'),
            items: _auswahl(listen.vermoegensarten, _art),
            onChanged: (art) => _art = art ?? _art,
          ),
          TextFormField(
            controller: _institut,
            decoration: const InputDecoration(labelText: 'Institut'),
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _stand,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Stand', suffixText: '€'),
            validator: _betragPruefen,
          ),
          DatumFeld(
            controller: _standPer,
            bezeichnung: 'Stand per',
            kalenderStart: ref.watch(stichtagProvider),
          ),
        ]),
        Formularzeile(felder: [
          DropdownButtonFormField<bool>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _liquide,
            decoration: const InputDecoration(labelText: 'Liquide'),
            items: const [
              DropdownMenuItem(value: true, child: Text('Ja')),
              DropdownMenuItem(value: false, child: Text('Nein')),
            ],
            onChanged: (l) => _liquide = l ?? _liquide,
          ),
          TextFormField(
            controller: _notiz,
            decoration: const InputDecoration(labelText: 'Notiz'),
          ),
        ]),
      ],
    );
  }
}

/// Dialog zum Anlegen und Bearbeiten eines Sparziels
/// (Figma: „Dialog · Sparziel bearbeiten“).
class SparzielDialog extends ConsumerStatefulWidget {
  const SparzielDialog({super.key, this.bisher});

  /// Das zu bearbeitende Sparziel; `null` legt ein neues an.
  final SparzielZeile? bisher;

  @override
  ConsumerState<SparzielDialog> createState() => _SparzielDialogState();
}

class _SparzielDialogState extends ConsumerState<SparzielDialog> {
  final _formular = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.bisher?.name);
  late final _zielbetrag = _betrag(widget.bisher?.zielbetrag);
  late final _zieldatum = DatumController(
    art: Datumsart.kuenftig,
    text: widget.bisher?.zieldatum == null ? '' : datumText(widget.bisher!.zieldatum!),
  );
  late final _gespart = _betrag(widget.bisher?.bereitsGespart ?? 0);
  late final _rate = BetragController(
    wert: widget.bisher?.geplanteRate ?? 0,
    gespeichert: Betragseinheit.monat,
  );
  late String _prioritaet = widget.bisher?.prioritaet ?? listen.prioritaeten[1];
  bool _speichert = false;

  static TextEditingController _betrag(double? wert) =>
      TextEditingController(text: wert == null ? '' : zahlText(wert));

  @override
  void dispose() {
    for (final c in [_name, _zielbetrag, _zieldatum, _gespart, _rate]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(vermoegenRepositoryProvider).speichereSparziel(
          SparzieleCompanion(
            name: Value(_name.text.trim()),
            prioritaet: Value(_prioritaet),
            zielbetrag: Value(zahlAusText(_zielbetrag.text)!),
            zieldatum: Value(_zieldatum.datum(ref)),
            bereitsGespart: Value(zahlAusText(_gespart.text)!),
            geplanteRate: Value(Betragsfeld.wert(_rate)!),
          ),
          id: widget.bisher?.id,
        );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    final z = widget.bisher!;
    final ja = await loeschenBestaetigen(
      context,
      'Sparziel löschen?',
      '„${z.name}“ über ${euro(z.zielbetrag)} wird gelöscht.',
    );
    if (!ja) return;
    await ref.read(vermoegenRepositoryProvider).loescheSparziel(z.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    Widget betrag(TextEditingController controller, String bezeichnung, {bool groesserNull = false}) =>
        TextFormField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: bezeichnung, suffixText: '€'),
          validator: (t) => _betragPruefen(t, groesserNull: groesserNull),
        );

    return Dialograhmen(
      titel: widget.bisher == null ? 'Neues Sparziel' : 'Sparziel bearbeiten',
      formular: _formular,
      // Breit genug, dass neben dem Umschalter der Rate auch ein Jahresbetrag Platz hat.
      breite: 608,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: widget.bisher == null || _speichert ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          TextFormField(
            controller: _name,
            autofocus: widget.bisher == null,
            decoration: const InputDecoration(labelText: 'Sparziel'),
            validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
          ),
        ]),
        Formularzeile(felder: [
          betrag(_zielbetrag, 'Zielbetrag', groesserNull: true),
          DatumFeld(
            controller: _zieldatum,
            bezeichnung: 'Zieldatum',
            kalenderStart: ref.watch(stichtagProvider),
          ),
        ]),
        Formularzeile(felder: [
          betrag(_gespart, 'Bereits gespart'),
          Betragsfeld(
            controller: _rate,
            bezeichnung: 'Geplante Rate',
            unlesbarText: 'Betrag angeben, z. B. 1.250,00',
            negativText: 'Betrag darf nicht negativ sein',
          ),
        ]),
        Formularzeile(felder: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _prioritaet,
            decoration: const InputDecoration(labelText: 'Priorität'),
            items: _auswahl(listen.prioritaeten, _prioritaet),
            onChanged: (p) => _prioritaet = p ?? _prioritaet,
          ),
          const SizedBox.shrink(),
        ]),
      ],
    );
  }
}

/// Kleiner Text zwischen den Feldern eines Dialogs.
class _Kleintext extends StatelessWidget {
  const _Kleintext(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Mass.abstand20),
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer),
        ),
      );
}

/// Fehlertext für ein Monatsende nach dem laufenden Monat.
const _monatsendeZuSpaet = 'Höchstens das Ende des laufenden Monats';

/// Dialog, der Vermögen und Schulden zum Ende eines Monats festhält, dazu die
/// liquiden Mittel, den Kontostand der Girokonten und das in Sparzielen
/// Angesparte (Figma: „Dialog · Stand festhalten“, „Dialog · Stand
/// bearbeiten“).
class StandDialog extends ConsumerStatefulWidget {
  /// Hält einen neuen Stand fest, vorbelegt mit dem Ende des Monats [monat]
  /// und den Werten von jetzt.
  const StandDialog({super.key, required DateTime this.monat}) : bisher = null;

  /// Ändert den festgehaltenen Stand [bisher]; es stehen seine Werte da.
  const StandDialog.bearbeiten(VermoegensstandZeile this.bisher, {super.key}) : monat = null;

  final VermoegensstandZeile? bisher;
  final DateTime? monat;

  @override
  ConsumerState<StandDialog> createState() => _StandDialogState();
}

class _StandDialogState extends ConsumerState<StandDialog> {
  final _formular = GlobalKey<FormState>();
  late final _bisher = widget.bisher;
  late final _start = _bisher?.monat ?? widget.monat!;
  late final _monat = DatumController(art: Datumsart.vergangen, text: datumText(_start));
  late final _vermoegen = _betrag(_bisher?.vermoegen);
  late final _schulden = _betrag(_bisher?.schulden);
  late final _liquide = _betrag(_bisher?.liquide);
  late final _kontostand = _betrag(_bisher?.kontostand);
  late final _sparziele = _betrag(_bisher?.sparziele);
  bool _speichert = false;

  /// Das zuletzt gültige Monatsende im Feld – ein halb getipptes oder zu
  /// spätes ändert nichts. Hilfetext und Schulden folgen ihm.
  late DateTime _monatsende = eomonth(_start);

  /// Die Schulden hat der Nutzer selbst eingetragen; sie folgen dem
  /// Monatsende nicht mehr.
  bool _schuldenSelbst = false;

  /// Die Werte von jetzt stehen in den Feldern.
  bool _vorbelegt = false;

  ProviderSubscription<AsyncValue<double>>? _restschuld;

  bool get _neu => _bisher == null;

  static TextEditingController _betrag(double? wert) =>
      TextEditingController(text: wert == null ? '' : zahlText(wert));

  @override
  void initState() {
    super.initState();
    _monat.addListener(_monatGeaendert);
    // Beim Bearbeiten stehen die gespeicherten Werte da; nichts wird
    // nachgeführt.
    if (!_neu) return;
    ref.listenManual(aktuelleStandwerteProvider, (_, werte) {
      final w = werte.value;
      if (_vorbelegt || w == null) return;
      _vorbelegt = true;
      _uebernehmen(w);
    }, fireImmediately: true);
    _schuldenFolgen();
  }

  @override
  void dispose() {
    _monat.removeListener(_monatGeaendert);
    for (final c in [_monat, _vermoegen, _schulden, _liquide, _kontostand, _sparziele]) {
      c.dispose();
    }
    super.dispose();
  }

  void _monatGeaendert() {
    final stichtag = ref.read(stichtagProvider);
    final datum = _monat.datum(ref);
    if (datum == null || !monatsendeZulaessig(datum, stichtag)) return;
    final ende = eomonth(datum);
    if (ende == _monatsende) return;
    setState(() => _monatsende = ende);
    if (_neu) _schuldenFolgen();
  }

  /// Trägt die Restschuld zum Monatsende in das Feld Schulden ein, sobald sie
  /// gerechnet ist – solange der Nutzer dort nichts selbst eingetragen hat.
  /// Das Eintragen von hier zählt nicht als eigene Eingabe: `onChanged` des
  /// Felds kommt nur vom Tippen.
  void _schuldenFolgen() {
    _restschuld?.close();
    _restschuld = ref.listenManual(
      restschuldZumTagProvider(schuldentag(_monatsende, ref.read(stichtagProvider))),
      (_, wert) {
        final betrag = wert.value;
        if (betrag != null && !_schuldenSelbst) _schulden.text = zahlText(betrag);
      },
      fireImmediately: true,
    );
  }

  /// Setzt alles außer den Schulden auf die Werte von jetzt.
  void _uebernehmen(Standwerte w) {
    String text(double? wert) => wert == null ? '' : zahlText(wert);
    _vermoegen.text = text(w.vermoegen);
    _liquide.text = text(w.liquide);
    _kontostand.text = text(w.kontostand);
    _sparziele.text = text(w.sparziele);
  }

  static double? _freiwillig(TextEditingController c) =>
      c.text.trim().isEmpty ? null : zahlAusText(c.text);

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    // Ein Stand gilt immer für das Ende seines Monats. Von Hand gespeichert
    // gilt er als geprüft.
    await ref.read(vermoegenRepositoryProvider).speichereStand(
          monat: eomonth(_monat.datum(ref)!),
          vermoegen: zahlAusText(_vermoegen.text)!,
          schulden: zahlAusText(_schulden.text)!,
          liquide: _freiwillig(_liquide),
          kontostand: _freiwillig(_kontostand),
          sparziele: _freiwillig(_sparziele),
          bisherigerMonat: _bisher?.monat,
        );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    await ref.read(vermoegenRepositoryProvider).loescheStand(_bisher!.monat);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final stichtag = ref.watch(stichtagProvider);
    final mitKrediten = ref.watch(kredituebersichtProvider).value?.isNotEmpty ?? false;
    final jetzt = ref.watch(aktuelleStandwerteProvider).value;
    final automatischAm = _bisher?.automatischAm;
    // Beim Bearbeiten wird nichts nachgeführt: Gerechnet sind die Schulden nur
    // bei einem automatischen Stand, und nur für seinen eigenen Monat. Woher
    // die Schulden eines anderen Stands stammen, weiß der Dialog nicht.
    final schuldenGerechnet =
        _neu || (automatischAm != null && _monatsende == eomonth(_start));

    Widget betrag(
      TextEditingController controller,
      String bezeichnung, {
      bool pflicht = true,
      ValueChanged<String>? onChanged,
    }) =>
        TextFormField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: bezeichnung, suffixText: '€'),
          validator: (t) => !pflicht && (t ?? '').trim().isEmpty ? null : _betragPruefen(t),
          onChanged: onChanged,
        );

    return Dialograhmen(
      titel: _neu ? 'Stand festhalten' : 'Stand bearbeiten',
      formular: _formular,
      // Breiter als üblich: Die Hilfetexte unter den Feldern passen so in eine
      // Zeile, und es stehen zwei Beträge nebeneinander.
      breite: 608,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: _neu || _speichert ? null : _loeschen,
      kinder: [
        if (automatischAm != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Hinweisband(
              typ: StatusTyp.warnung,
              text: 'Die App hat diesen Stand am ${datumText(automatischAm)} selbst '
                  'festgehalten. Prüfe die Werte gegen deine Auszüge zum '
                  '${_start.day}.${_start.month}. – mit „Speichern“ gilt er als geprüft.',
              aktion: 'Aktuelle Werte übernehmen',
              onAktion: jetzt == null ? null : () => _uebernehmen(jetzt),
            ),
          ),
        const Dialoghinweis(
          'Der Stand gilt für das Ende des Monats. Ein vorhandener Stand desselben Monats wird '
          'ersetzt.',
        ),
        Formularzeile(felder: [
          DatumFeld(
            controller: _monat,
            bezeichnung: 'Monatsende',
            kalenderStart: _start,
            pflicht: true,
            pruefen: (datum) => monatsendeZulaessig(datum, stichtag) ? null : _monatsendeZuSpaet,
          ),
          const SizedBox.shrink(),
        ]),
        Formularzeile(felder: [
          betrag(_vermoegen, 'Vermögen'),
          betrag(_schulden, 'Schulden', onChanged: (_) => _schuldenSelbst = true),
        ]),
        if (mitKrediten && schuldenGerechnet)
          _Kleintext(
            !_neu || _monatsende.isBefore(stichtag)
                ? 'Schulden: Restschuld der Kredite zum ${datumText(_monatsende)} – gerechnet, '
                    'nicht der Stand von heute.'
                : 'Schulden: Restschuld der Kredite von heute.',
          ),
        Formularzeile(felder: [
          betrag(_liquide, 'Davon liquide', pflicht: false),
          betrag(_kontostand, 'Kontostand Girokonto', pflicht: false),
        ]),
        Formularzeile(felder: [
          betrag(_sparziele, 'Sparziele angespart', pflicht: false),
          const SizedBox.shrink(),
        ]),
        if (_neu)
          const _Kleintext(
            'Vorbelegt mit den heutigen Ständen deiner Positionen und Sparziele. Hast du seit dem '
            'Monatsende neuere Werte eingetragen, trag hier die Werte vom Monatsende ein.',
          )
        else if (automatischAm != null)
          const _Kleintext(
            '„Aktuelle Werte übernehmen“ setzt Vermögen, liquide Mittel, Kontostand und '
            'Sparziele auf den Stand von heute; die Schulden bleiben zum Monatsende gerechnet.',
          ),
      ],
    );
  }
}
