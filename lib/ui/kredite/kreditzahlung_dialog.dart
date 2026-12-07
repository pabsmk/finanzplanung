import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/runden.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/kredite_repository.dart';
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
import 'kredite_anbieter.dart';

/// Dialog zum Erfassen einer Rate oder Sondertilgung
/// (Figma: „Dialog · Zahlung auf Kredit“) und, mit [bisher], zum Bearbeiten
/// und Löschen einer erfassten Zahlung (Figma: „Zahlung bearbeiten · Kredit“).
class KreditzahlungDialog extends ConsumerStatefulWidget {
  const KreditzahlungDialog({super.key, required this.kredite, this.vorauswahl, this.bisher});

  /// Kredite, auf die gezahlt werden kann; darf beim Erfassen nicht leer sein.
  final List<KreditMitStand> kredite;

  /// Vorbelegter Kredit beim Erfassen, sonst der erste der Liste.
  final KreditMitStand? vorauswahl;

  /// Die gespeicherte Zahlung, die bearbeitet wird; `null` beim Erfassen.
  final ZahlungZeile? bisher;

  @override
  ConsumerState<KreditzahlungDialog> createState() => _KreditzahlungDialogState();
}

class _KreditzahlungDialogState extends ConsumerState<KreditzahlungDialog> {
  final _formular = GlobalKey<FormState>();

  /// Beim Bearbeiten der Kredit, auf den die Zahlung gebucht ist – über den
  /// Namen gesucht, denn die Zahlung kennt nur ihn; `null`, wenn es ihn nicht
  /// mehr gibt. Der Wert muss ein Objekt aus der Liste sein, sonst findet die
  /// Auswahl ihn nicht.
  late final KreditMitStand? _kreditAlt = widget.bisher == null
      ? null
      : widget.kredite.where((k) => k.zeile.name == widget.bisher!.zuordnung).firstOrNull;
  late KreditMitStand? _kredit =
      widget.bisher == null ? widget.vorauswahl ?? widget.kredite.first : _kreditAlt;
  late bool _sondertilgung = widget.bisher?.zahlungsart == zahlungsartSondertilgung;
  late String _gezahltVon = widget.bisher?.gezahltVon ?? gezahltVonGemeinsam;
  late final _datum = DatumController(
    art: Datumsart.vergangen,
    text: datumText(widget.bisher?.datum ?? ref.read(stichtagProvider)),
  );
  late final _betrag = TextEditingController(
    text: widget.bisher == null ? _ratenvorschlag : zahlText(widget.bisher!.betrag),
  );
  late final _notiz = TextEditingController(text: widget.bisher?.notiz ?? '');
  bool _speichert = false;

  bool get _bearbeiten => widget.bisher != null;

  /// Die vereinbarte Rate auf Cent – der übliche Betrag einer Kreditrate.
  /// Nur beim Erfassen, dort ist immer ein Kredit gewählt.
  String get _ratenvorschlag => zahlText(round(_kredit!.stand.monatsrate, 2));

  @override
  void initState() {
    super.initState();
    // Die Hinweise folgen jeder Eingabe in Datum und Betrag sofort.
    if (_bearbeiten) {
      _datum.addListener(_neuZeichnen);
      _betrag.addListener(_neuZeichnen);
    }
  }

  void _neuZeichnen() => setState(() {});

  @override
  void dispose() {
    _datum.removeListener(_neuZeichnen);
    _betrag.removeListener(_neuZeichnen);
    _datum.dispose();
    _betrag.dispose();
    _notiz.dispose();
    super.dispose();
  }

  /// Bei einer Rate ist der Betrag die vereinbarte Rate, eine Sondertilgung
  /// hat keinen üblichen Betrag. Beim Bearbeiten ändert nur die Eingabe den
  /// Betrag.
  void _betragVorschlagen() {
    if (_bearbeiten) return;
    _betrag.text = _sondertilgung ? '' : _ratenvorschlag;
  }

  String get _zahlungsart => _sondertilgung ? zahlungsartSondertilgung : zahlungsartKreditrate;

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    final bisher = widget.bisher;
    final kredit = _kredit!;
    setState(() => _speichert = true);
    final melder = ScaffoldMessenger.of(context);
    try {
      if (bisher == null) {
        await ref.read(krediteRepositoryProvider).zahlungErfassen(
              kredit: kredit.zeile.name,
              datum: _datum.datum(ref)!,
              betrag: zahlAusText(_betrag.text)!,
              sondertilgung: _sondertilgung,
              gezahltVon: _gezahltVon,
              notiz: _notiz.text.trim(),
            );
      } else {
        await ref.read(zahlungenRepositoryProvider).aendern(
              bisher.id,
              kredit: true,
              zuordnung: kredit.zeile.name,
              zahlungsart: _zahlungsart,
              datum: _datum.datum(ref)!,
              betrag: zahlAusText(_betrag.text)!,
              notiz: _notiz.text.trim(),
              gezahltVon: _gezahltVon,
            );
      }
      if (mounted) Navigator.of(context).pop();
    } on ZahlungszielFehlt catch (e) {
      // Der Kredit wurde gelöscht oder umbenannt, während der Dialog offen war.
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
    final stichtag = ref.read(stichtagProvider);
    // Löschen betrifft immer eine Rechnung; das Band sagt, was dabei
    // festgehalten bleibt.
    final bestaetigt = await loeschenBestaetigen(
      context,
      'Zahlung löschen?',
      loeschtext(bisher),
      hinweis: festhaltetext(
        daten: [bisher.datum],
        restschuld:
            zaehltFuerRestschuld(_kreditAlt?.zeile, bisher.zahlungsart, bisher.datum, stichtag),
        festgehalten: ref.read(festgehaltenProvider),
      ),
      hinweisTyp: StatusTyp.warnung,
    );
    if (!bestaetigt || !mounted) return;
    final melder = ScaffoldMessenger.of(context);
    try {
      await ref.read(zahlungenRepositoryProvider).loeschen(bisher.id, kredit: true);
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
        kredit: true,
        alt: (
          datum: bisher.datum,
          betrag: bisher.betrag,
          zahlungsart: bisher.zahlungsart,
          kredit: _kreditAlt?.zeile,
        ),
        neu: (
          datum: _datum.datum(ref) ?? bisher.datum,
          betrag: zahlAusText(_betrag.text) ?? bisher.betrag,
          zahlungsart: _zahlungsart,
          kredit: _kredit?.zeile,
        ),
        festgehalten: ref.watch(festgehaltenProvider),
        stichtag: ref.watch(stichtagProvider),
      );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final (name1, name2) = ref.watch(personennamenProvider);
    const pfeil = Icon(Icons.keyboard_arrow_down, size: 20);
    final bisher = widget.bisher;
    final kredit = _kredit;
    final baender = bisher == null ? const <Zahlungsband>[] : _baender(bisher);
    // Ein gespeicherter Wert außerhalb der drei festen bleibt wählbar.
    final gezahltVonFrei = bisher != null &&
            !const [gezahltVonGemeinsam, gezahltVonPerson1, gezahltVonPerson2]
                .contains(bisher.gezahltVon)
        ? bisher.gezahltVon
        : null;

    return Dialograhmen(
      titel: bisher == null ? 'Zahlung erfassen' : 'Zahlung bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: bisher == null || _speichert ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          DropdownButtonFormField<KreditMitStand>(
            isExpanded: true,
            icon: pfeil,
            initialValue: kredit,
            decoration: const InputDecoration(labelText: 'Kredit'),
            items: [
              for (final k in widget.kredite)
                DropdownMenuItem(
                  value: k,
                  child: Text(k.zeile.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            validator: (k) => k == null ? 'Kredit wählen' : null,
            onChanged: (k) {
              if (k == null) return;
              setState(() => _kredit = k);
              _betragVorschlagen();
            },
          ),
        ]),
        Formularzeile(felder: [
          DropdownButtonFormField<bool>(
            isExpanded: true,
            icon: pfeil,
            initialValue: _sondertilgung,
            decoration: const InputDecoration(labelText: 'Art'),
            items: const [
              DropdownMenuItem(
                value: false,
                child: Text(zahlungsartKreditrate, overflow: TextOverflow.ellipsis),
              ),
              DropdownMenuItem(
                value: true,
                child: Text(zahlungsartSondertilgung, overflow: TextOverflow.ellipsis),
              ),
            ],
            onChanged: (s) {
              if (s == null) return;
              setState(() => _sondertilgung = s);
              _betragVorschlagen();
            },
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: pfeil,
            initialValue: _gezahltVon,
            decoration: const InputDecoration(labelText: 'Gezahlt von'),
            items: [
              const DropdownMenuItem(
                value: gezahltVonGemeinsam,
                child: Text('Gemeinsam', overflow: TextOverflow.ellipsis),
              ),
              DropdownMenuItem(
                value: gezahltVonPerson1,
                child: Text(name1, overflow: TextOverflow.ellipsis),
              ),
              DropdownMenuItem(
                value: gezahltVonPerson2,
                child: Text(name2, overflow: TextOverflow.ellipsis),
              ),
              if (gezahltVonFrei != null)
                DropdownMenuItem(
                  value: gezahltVonFrei,
                  child: Text(gezahltVonFrei, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() => _gezahltVon = v ?? gezahltVonGemeinsam),
          ),
        ]),
        Formularzeile(felder: [
          DatumFeld(
            controller: _datum,
            bezeichnung: 'Datum',
            kalenderStart: ref.watch(stichtagProvider),
            pflicht: true,
          ),
          TextFormField(
            controller: _betrag,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Betrag', suffixText: '€'),
            validator: (t) {
              final betrag = zahlAusText(t ?? '');
              if (betrag == null) return 'Betrag angeben, z. B. 250,00';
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
        if (kredit != null) ...[
          Text(
            'Vereinbarte Rate: ${euro(kredit.stand.monatsrate)}',
            style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
          ),
          const SizedBox(height: Mass.abstand20),
        ],
      ],
    );
  }
}
