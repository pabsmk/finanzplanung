import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
import '../../data/kredite_repository.dart';
import '../../data/vertraege_repository.dart';
import '../../domain/kontoimport/kontoimport.dart';
import '../design/tokens.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/rueckfrage.dart';
import 'kontoimport_anbieter.dart';

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Die Kategorien, die eine Buchung haben kann – wie in der Finanzmappe erst
/// die der Ausgaben, dann „Kreditraten“, dann die der Einnahmen.
final buchungskategorienProvider = Provider<List<String>?>((ref) {
  final einnahmen = ref.watch(listenwerteProvider(Listen.kategorienEinnahmen)).value;
  final ausgaben = ref.watch(listenwerteProvider(Listen.kategorienAusgaben)).value;
  if (einnahmen == null || ausgaben == null) return null;
  return [...ausgaben, buchungskategorieKreditraten, ...einnahmen];
});

/// Der Vertrag oder Kredit, den sich ein Stichwort gemerkt hat: die
/// Zahlungsart, wie sie gespeichert ist, und der Name.
typedef _Gemerkt = ({String? zahlungsart, String name});

/// Dialog zum Anlegen und Ändern eines Stichworts des Kontoimports
/// (Figma: „Dialog · Stichwort bearbeiten“).
class StichwortDialog extends ConsumerStatefulWidget {
  const StichwortDialog({super.key, this.bisher, required this.anzahl, required this.ziele});

  /// Das gespeicherte Stichwort; `null` beim Anlegen.
  final StichwortZeile? bisher;

  /// So viele Stichwörter stehen in der Liste – ein neues kommt dahinter.
  final int anzahl;

  /// Die Verträge und Kredite, die sich das Stichwort merken kann.
  final List<Zahlungsziel> ziele;

  @override
  ConsumerState<StichwortDialog> createState() => _StichwortDialogState();
}

class _StichwortDialogState extends ConsumerState<StichwortDialog> {
  final _formular = GlobalKey<FormState>();
  late final _stichwort = TextEditingController(text: widget.bisher?.stichwort ?? '');
  late final _position = TextEditingController(
    text: '${widget.bisher?.position ?? widget.anzahl + 1}',
  );
  late String? _kategorie = widget.bisher?.kategorie;
  // Eine Umbuchung geht immer ins Haushaltsbuch.
  late Importziel _ziel = _kategorie == buchungskategorieUmbuchung
      ? Importziel.haushaltsbuch
      : Importziel.von(widget.bisher?.ziel ?? '') ?? Importziel.haushaltsbuch;
  late _Gemerkt? _gemerkt = _gespeichert;
  bool _speichert = false;
  String? _fehler;

  @override
  void dispose() {
    _stichwort.dispose();
    _position.dispose();
    super.dispose();
  }

  /// Der am Stichwort gespeicherte Vertrag oder Kredit; `null` heißt
  /// automatisch.
  _Gemerkt? get _gespeichert {
    final name = widget.bisher?.zuordnung;
    if (name == null || name.isEmpty) return null;
    return (zahlungsart: widget.bisher!.zahlungsart, name: name);
  }

  bool get _umbuchung => _kategorie == buchungskategorieUmbuchung;

  /// Ob das Feld „Vertrag oder Kredit“ steht – nur das zählt beim Speichern.
  bool get _mitVertrag => _ziel == Importziel.zahlungen && !_umbuchung;

  /// Das Ende des Vertrags [name], wenn er am Stichtag schon beendet ist.
  DateTime? _beendetAm(String name, DateTime stichtag) {
    for (final z in widget.ziele) {
      if (!z.kredit && z.name == name && (z.endetAm?.isBefore(stichtag) ?? false)) {
        return z.endetAm;
      }
    }
    return null;
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    final gemerkt = _mitVertrag ? _gemerkt : null;
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    try {
      await ref.read(kontoimportRepositoryProvider).stichwortSpeichern(
            id: widget.bisher?.id,
            // Ein Leerzeichen am Ende gehört zum Stichwort: „Rate “ trifft „Ratenkauf“ nicht.
            stichwort: _stichwort.text.trimLeft(),
            kategorie: _kategorie!,
            ziel: _ziel.bezeichnung,
            zahlungsart: gemerkt?.zahlungsart,
            zuordnung: gemerkt?.name,
            position: int.parse(_position.text.trim()),
          );
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = 'Das Stichwort konnte nicht gespeichert werden. (${fehlerKurz(fehler)})';
      });
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    final s = widget.bisher!;
    final bestaetigt = await loeschenBestaetigen(
      context,
      'Stichwort löschen?',
      '„${s.stichwort.trim()}“ wird gelöscht. Buchungen mit diesem Text bekommen beim '
          'nächsten Import keine Kategorie mehr.',
    );
    if (!bestaetigt || !mounted) return;
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    try {
      await ref.read(kontoimportRepositoryProvider).stichwortLoeschen(s.id);
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = 'Das Stichwort konnte nicht gelöscht werden. (${fehlerKurz(fehler)})';
      });
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final stichtag = ref.watch(stichtagProvider);
    // Wer eine Kategorie in beiden Listen führt, sieht sie nur einmal – an
    // ihrer ersten Stelle. „Umbuchung“ steht immer genau einmal am Ende.
    final grundliste = [
      for (final k in {...?ref.watch(buchungskategorienProvider)})
        if (k != buchungskategorieUmbuchung) k,
    ];
    final kategorien = [
      ...grundliste,
      // Ein gespeicherter Wert bleibt wählbar, auch wenn er nicht mehr in der Liste steht.
      if (_kategorie case final k? when k != buchungskategorieUmbuchung && !grundliste.contains(k))
        k,
      buchungskategorieUmbuchung,
    ];

    final vertraege = <_Gemerkt?, String>{
      null: 'Automatisch: nach Name, Anbieter oder Vertragsnummer',
      for (final z in widget.ziele)
        if (!z.kredit && !(z.endetAm?.isBefore(stichtag) ?? false))
          (zahlungsart: zahlungsartVertrag, name: z.name): 'Vertrag: ${z.name}',
      for (final z in widget.ziele)
        if (z.kredit) (zahlungsart: zahlungsartKreditrate, name: z.name): 'Kredit: ${z.name}',
    };
    // Der gespeicherte Wert bleibt wählbar, auch wenn er nicht mehr gilt.
    final gespeichert = _gespeichert;
    if (gespeichert != null && !vertraege.containsKey(gespeichert)) {
      final name = gespeichert.name;
      vertraege[gespeichert] = switch (gespeichert.zahlungsart) {
        zahlungsartVertrag when _beendetAm(name, stichtag) != null => 'Vertrag: $name (beendet)',
        zahlungsartVertrag => 'Vertrag: $name',
        zahlungsartKreditrate => 'Kredit: $name',
        _ => 'Unbekannt: $name',
      };
    }
    final gewaehlt = _gemerkt;
    final endeGewaehlt = gewaehlt?.zahlungsart == zahlungsartVertrag
        ? _beendetAm(gewaehlt!.name, stichtag)
        : null;
    final vertragHilfe = endeGewaehlt != null
        ? 'Vertrag endete am ${datumText(endeGewaehlt)} – die App schlägt selbst vor'
        : gewaehlt != null &&
                gewaehlt.zahlungsart != zahlungsartVertrag &&
                gewaehlt.zahlungsart != zahlungsartKreditrate
            ? 'Ob ein Vertrag oder ein Kredit gemeint ist, hat die App nicht gespeichert – '
                'wähle selbst.'
            : 'Gilt nur für Abbuchungen, bei Verträgen bis zum Vertragsende';

    return Dialograhmen(
      titel: widget.bisher == null ? 'Neues Stichwort' : 'Stichwort bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: widget.bisher == null || _speichert ? null : _loeschen,
      kinder: [
        const Dialoghinweis(
          'Steht das Stichwort im Text einer Buchung, bekommt sie diese Kategorie. '
          'Das erste passende Stichwort zählt. Bei einem Eingang wird aus einer Kategorie, '
          'die nur in der Liste der Ausgaben steht, eine Erstattung.',
        ),
        Formularzeile(felder: [
          TextFormField(
            controller: _stichwort,
            autofocus: widget.bisher == null,
            decoration: const InputDecoration(
              labelText: 'Stichwort',
              helperText: 'Groß/klein ist egal',
            ),
            validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
          ),
          TextFormField(
            controller: _position,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Position',
              helperText: '1 wird zuerst geprüft',
            ),
            validator: (t) {
              final position = int.tryParse((t ?? '').trim());
              return position == null || position < 1 ? 'Ganze Zahl ab 1' : null;
            },
          ),
        ]),
        Formularzeile(felder: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _kategorie,
            decoration: InputDecoration(
              labelText: 'Kategorie',
              helperText: _umbuchung
                  ? 'Zwischen eigenen Konten; zählt weder als Einnahme noch als Ausgabe'
                  : null,
              // Mit dem Einzug der Hilfetexte braucht der Satz im halben Feld drei Zeilen.
              helperMaxLines: 3,
            ),
            items: [
              for (final k in kategorien)
                DropdownMenuItem(value: k, child: Text(k, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (k) => setState(() {
              _kategorie = k;
              // Eine Umbuchung geht ins Haushaltsbuch und auf keinen Vertrag.
              if (_umbuchung) {
                _ziel = Importziel.haushaltsbuch;
                _gemerkt = null;
              }
            }),
            validator: (k) => k == null ? 'Pflichtfeld' : null,
          ),
          DropdownButtonFormField<Importziel>(
            isExpanded: true,
            // Beim Wechsel zu oder weg von „Umbuchung“ neu aufbauen.
            key: ValueKey(_umbuchung),
            icon: _pfeil,
            initialValue: _ziel,
            decoration: InputDecoration(
              labelText: 'Ziel',
              helperText: _umbuchung ? 'Umbuchungen gehen ins Haushaltsbuch' : null,
              helperMaxLines: 2,
            ),
            items: [
              for (final z in Importziel.values)
                DropdownMenuItem(value: z, child: Text(z.bezeichnung)),
            ],
            onChanged: _umbuchung
                ? null
                : (z) => setState(() {
                      _ziel = z ?? _ziel;
                      if (_ziel == Importziel.haushaltsbuch) _gemerkt = null;
                    }),
          ),
        ]),
        if (_mitVertrag)
          Formularzeile(felder: [
            DropdownButtonFormField<_Gemerkt?>(
              isExpanded: true,
              icon: _pfeil,
              initialValue: _gemerkt,
              decoration: InputDecoration(
                labelText: 'Vertrag oder Kredit',
                helperText: vertragHilfe,
                helperMaxLines: 2,
              ),
              items: [
                for (final MapEntry(key: wert, value: beschriftung) in vertraege.entries)
                  DropdownMenuItem(
                    value: wert,
                    child: Text(beschriftung, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (g) => setState(() => _gemerkt = g),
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
