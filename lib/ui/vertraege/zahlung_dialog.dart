import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/vertraege_repository.dart';
import '../../data/zahlungen_repository.dart';
import '../../data/zahlungsziel.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import '../zahlungen/zahlungen_anbieter.dart';
import '../zahlungen/zahlungshinweise.dart';
import 'vertraege_anbieter.dart';

/// Dialog zum Erfassen einer Zahlung auf einen Vertrag
/// (Figma: „Dialog · Zahlung erfassen“) und, mit [bisher], zum Bearbeiten
/// und Löschen einer erfassten Zahlung (Figma: „Zahlung bearbeiten · Vertrag“).
class ZahlungDialog extends ConsumerStatefulWidget {
  const ZahlungDialog({super.key, required this.vertraege, this.vorauswahl, this.bisher});

  /// Verträge, auf die gezahlt werden kann; darf beim Erfassen nicht leer sein.
  final List<VertragMitStand> vertraege;

  /// Vorbelegter Vertrag beim Erfassen, sonst der erste der Liste.
  final VertragMitStand? vorauswahl;

  /// Die gespeicherte Zahlung, die bearbeitet wird; `null` beim Erfassen.
  final ZahlungZeile? bisher;

  @override
  ConsumerState<ZahlungDialog> createState() => _ZahlungDialogState();
}

class _ZahlungDialogState extends ConsumerState<ZahlungDialog> {
  final _formular = GlobalKey<FormState>();

  /// Der gewählte Vertrag, über seine id: Ein Vertrag hat keinen Vergleich,
  /// und nach einem Neuaufbau der Liste sind es andere Objekte. Beim
  /// Bearbeiten der Vertrag, auf den die Zahlung gebucht ist – über den Namen
  /// gesucht, denn die Zahlung kennt nur ihn; `null`, wenn es ihn nicht mehr
  /// gibt.
  late int? _vertragId = widget.bisher == null
      ? (widget.vorauswahl ?? widget.vertraege.first).vertrag.id
      : widget.vertraege
          .where((v) => v.vertrag.name == widget.bisher!.zuordnung)
          .firstOrNull
          ?.vertrag
          .id;
  late final _datum = DatumController(
    art: Datumsart.vergangen,
    text: datumText(widget.bisher?.datum ?? ref.read(stichtagProvider)),
  );

  /// Beim Erfassen der zuletzt vorbelegte Betrag: Nur solange er unverändert
  /// im Feld steht, folgt das Feld dem Datum und dem Vertrag.
  late String _vorbelegung = switch (_vertrag) {
    final v? => _betragAmZahlungstag(v),
    null => '',
  };
  late final _betrag = TextEditingController(
    text: widget.bisher == null ? _vorbelegung : zahlText(widget.bisher!.betrag),
  );
  late final _notiz = TextEditingController(text: widget.bisher?.notiz ?? '');
  bool _speichert = false;

  bool get _bearbeiten => widget.bisher != null;

  VertragMitStand? get _vertrag =>
      widget.vertraege.where((v) => v.vertrag.id == _vertragId).firstOrNull;

  /// Der Tag im Feld „Datum“; ist er unlesbar, der Stichtag.
  DateTime get _zahlungstag => _datum.datum(ref) ?? ref.read(stichtagProvider);

  /// Der vereinbarte Betrag am Zahlungstag als Text fürs Betragsfeld.
  String _betragAmZahlungstag(VertragMitStand v) =>
      zahlText(v.lauf.betragAm(_zahlungstag));

  @override
  void initState() {
    super.initState();
    // „Vereinbart“ und die Hinweise folgen jeder Eingabe sofort.
    _datum.addListener(_datumGeaendert);
    if (_bearbeiten) _betrag.addListener(_neuZeichnen);
  }

  void _neuZeichnen() => setState(() {});

  void _datumGeaendert() {
    _betragVorbelegen();
    setState(() {});
  }

  /// Beim Erfassen folgt der Betrag dem Tag und dem Vertrag, solange im Feld
  /// noch die letzte Vorbelegung steht. Eine eigene Eingabe bleibt, und beim
  /// Bearbeiten ändert nur die Eingabe den Betrag.
  void _betragVorbelegen() {
    final vertrag = _vertrag;
    if (_bearbeiten || vertrag == null || _betrag.text != _vorbelegung) return;
    _vorbelegung = _betragAmZahlungstag(vertrag);
    _betrag.text = _vorbelegung;
  }

  @override
  void dispose() {
    _datum.removeListener(_datumGeaendert);
    _betrag.removeListener(_neuZeichnen);
    _datum.dispose();
    _betrag.dispose();
    _notiz.dispose();
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    final bisher = widget.bisher;
    final vertrag = _vertrag!;
    setState(() => _speichert = true);
    final melder = ScaffoldMessenger.of(context);
    try {
      if (bisher == null) {
        await ref.read(vertraegeRepositoryProvider).zahlungErfassen(
              vertrag: vertrag.vertrag.name,
              datum: _datum.datum(ref)!,
              betrag: zahlAusText(_betrag.text)!,
              notiz: _notiz.text.trim(),
            );
      } else {
        await ref.read(zahlungenRepositoryProvider).aendern(
              bisher.id,
              kredit: false,
              zuordnung: vertrag.vertrag.name,
              zahlungsart: zahlungsartVertrag,
              datum: _datum.datum(ref)!,
              betrag: zahlAusText(_betrag.text)!,
              notiz: _notiz.text.trim(),
            );
      }
      if (mounted) Navigator.of(context).pop();
    } on ZahlungszielFehlt catch (e) {
      // Der Vertrag wurde gelöscht oder umbenannt, während der Dialog offen war.
      if (!mounted) return;
      setState(() => _speichert = false);
      melder.showSnackBar(SnackBar(content: Text(e.toString())));
    } on ZahlungFehlt catch (e) {
      // Die Zahlung verschwand, während der Dialog offen war: Es gibt nichts
      // mehr zu bearbeiten.
      if (!mounted) return;
      Navigator.of(context).pop();
      melder.showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _loeschen() async {
    final bisher = widget.bisher!;
    // Löschen betrifft immer eine Rechnung; das Band sagt, was dabei
    // festgehalten bleibt.
    final bestaetigt = await loeschenBestaetigen(
      context,
      'Zahlung löschen?',
      loeschtext(bisher),
      hinweis: festhaltetext(
        daten: [bisher.datum],
        restschuld: false,
        festgehalten: ref.read(festgehaltenProvider),
      ),
      hinweisTyp: StatusTyp.warnung,
    );
    if (!bestaetigt || !mounted) return;
    final melder = ScaffoldMessenger.of(context);
    try {
      await ref.read(zahlungenRepositoryProvider).loeschen(bisher.id, kredit: false);
      if (mounted) Navigator.of(context).pop();
    } on ZahlungFehlt catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      melder.showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  /// Die Hinweisbänder beim Bearbeiten; ein unlesbares Datum oder ein
  /// unlesbarer Betrag zählt mit dem gespeicherten Wert.
  List<Zahlungsband> _baender(ZahlungZeile bisher) => zahlungsbaender(
        kredit: false,
        alt: (
          datum: bisher.datum,
          betrag: bisher.betrag,
          zahlungsart: bisher.zahlungsart,
          kredit: null,
        ),
        neu: (
          datum: _datum.datum(ref) ?? bisher.datum,
          betrag: zahlAusText(_betrag.text) ?? bisher.betrag,
          zahlungsart: zahlungsartVertrag,
          kredit: null,
        ),
        festgehalten: ref.watch(festgehaltenProvider),
        stichtag: ref.watch(stichtagProvider),
      );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final stichtag = ref.watch(stichtagProvider);
    final bisher = widget.bisher;
    final vertrag = _vertrag;
    final baender = bisher == null ? const <Zahlungsband>[] : _baender(bisher);
    final tag = _datum.datum(ref) ?? stichtag;

    return Dialograhmen(
      titel: bisher == null ? 'Zahlung erfassen' : 'Zahlung bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: bisher == null || _speichert ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          DropdownButtonFormField<int>(
            isExpanded: true,
            icon: const Icon(Icons.keyboard_arrow_down, size: 20),
            initialValue: vertrag?.vertrag.id,
            decoration: const InputDecoration(labelText: 'Vertrag'),
            items: [
              for (final v in widget.vertraege)
                DropdownMenuItem(
                  value: v.vertrag.id,
                  child: Text(v.vertrag.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            validator: (id) => id == null ? 'Vertrag wählen' : null,
            onChanged: (id) {
              if (id == null) return;
              setState(() => _vertragId = id);
              _betragVorbelegen();
            },
          ),
        ]),
        Formularzeile(felder: [
          DatumFeld(
            controller: _datum,
            bezeichnung: 'Datum',
            kalenderStart: stichtag,
            pflicht: true,
          ),
          TextFormField(
            controller: _betrag,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Betrag', suffixText: '€'),
            validator: (t) {
              final betrag = zahlAusText(t ?? '');
              if (betrag == null) return 'Betrag angeben, z. B. 39,99';
              return betrag <= 0 ? 'Betrag muss größer als 0 sein' : null;
            },
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _notiz,
            decoration: const InputDecoration(labelText: 'Notiz'),
          ),
        ]),
        for (final (i, band) in baender.indexed) ...[
          if (i > 0) const SizedBox(height: Mass.abstand12),
          Hinweisband(typ: band.typ, text: band.text),
        ],
        if (baender.isNotEmpty) const SizedBox(height: Mass.abstand20),
        if (vertrag != null) ...[
          Text(
            'Vereinbart: ${euro(vertrag.lauf.betragAm(tag))} '
            '${vertrag.vertrag.intervall}',
            style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
          ),
          const SizedBox(height: Mass.abstand20),
        ],
      ],
    );
  }
}
