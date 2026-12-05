import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/suchmuster.dart';
import '../../core/format.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
import '../../data/kredite_repository.dart';
import '../../data/vertraege_repository.dart';
import '../../domain/kontoimport/kontoimport.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import 'kontoimport_anbieter.dart';

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Wie der Dialog einen Vertrag oder Kredit mit seiner Zahlungsart nennt.
String zuordnungText(Zahlungszuordnung z) => switch (z.zahlungsart) {
      zahlungsartVertrag => 'Vertrag: ${z.name}',
      zahlungsartSondertilgung => 'Kredit: ${z.name} (Sondertilgung)',
      _ => 'Kredit: ${z.name}',
    };

/// Dialog zu einer eingelesenen Buchung: Kategorie, Ziel und – bei einer
/// Zahlung – der Vertrag oder Kredit (Figma: „Dialog · Importierte Buchung“).
class ImportbuchungDialog extends ConsumerStatefulWidget {
  const ImportbuchungDialog({super.key, required this.buchung, required this.ziele});

  final ImportierteBuchung buchung;

  /// Verträge und Kredite, auf die eine Zahlung gebucht werden kann.
  final List<Zahlungsziel> ziele;

  @override
  ConsumerState<ImportbuchungDialog> createState() => _ImportbuchungDialogState();
}

class _ImportbuchungDialogState extends ConsumerState<ImportbuchungDialog> {
  final _formular = GlobalKey<FormState>();
  final _merken = TextEditingController();

  /// Leer heißt „über die Stichwörter“.
  late String _kategorie = widget.buchung.zeile.kategorieManuell;

  /// `null` heißt „wie in der Mappe aus Stichwort und Kategorie“.
  late Importziel? _ziel = Importziel.von(widget.buchung.zeile.zielManuell);
  late Zahlungszuordnung? _zuordnung = widget.buchung.zuordnung;
  bool _speichert = false;

  Umsatz get _umsatz => widget.buchung.pruefung.umsatz;
  Stichwort? get _stichwort => widget.buchung.pruefung.stichwort;

  /// Die Kategorie, die gilt: die gewählte, sonst die des Stichworts.
  String? get _geltendeKategorie => _kategorie.isNotEmpty ? _kategorie : _stichwort?.kategorie;

  /// Das Ziel ohne Wahl von Hand – wie die Finanzmappe es bestimmt.
  Importziel get _automatischesZiel =>
      _stichwort?.ziel ??
      (_geltendeKategorie == buchungskategorieKreditraten
          ? Importziel.zahlungen
          : Importziel.haushaltsbuch);

  Importziel get _geltendesZiel => _ziel ?? _automatischesZiel;

  /// Die wählbaren Zuordnungen: jeder Vertrag, jeder Kredit als Rate und als Sondertilgung.
  List<Zahlungszuordnung> get _zuordnungen => [
        for (final z in widget.ziele)
          if (!z.kredit) (zahlungsart: zahlungsartVertrag, name: z.name),
        for (final z in widget.ziele)
          if (z.kredit) ...[
            (zahlungsart: zahlungsartKreditrate, name: z.name),
            (zahlungsart: zahlungsartSondertilgung, name: z.name),
          ],
      ];

  @override
  void dispose() {
    _merken.dispose();
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    final repo = ref.read(kontoimportRepositoryProvider);

    // Nur eine Wahl, die vom Vorschlag abweicht, wird festgehalten.
    final vorschlag = zuordnungsvorschlag(_umsatz.text, widget.ziele);
    final wahl = _geltendesZiel == Importziel.zahlungen ? _zuordnung : null;
    final wieVorschlag = wahl != null &&
        vorschlag != null &&
        wahl.name == vorschlag.name &&
        wahl.zahlungsart == zahlungsartFuer(vorschlag);
    final festhalten = wahl != null && !wieVorschlag;

    await repo.zeileAendern(
      widget.buchung.zeile.id,
      ImportzeilenCompanion(
        kategorieManuell: Value(_kategorie),
        zielManuell: Value(_ziel?.bezeichnung ?? ''),
        zahlungsart: Value(festhalten ? wahl.zahlungsart : ''),
        zuordnung: Value(festhalten ? wahl.name : ''),
      ),
    );
    final merken = _merken.text.trimLeft();
    if (merken.trim().isNotEmpty) {
      // Vorn in der Liste, damit das neue Stichwort vor allgemeineren zählt.
      await repo.stichwortSpeichern(
        stichwort: merken,
        kategorie: _geltendeKategorie!,
        ziel: _geltendesZiel.bezeichnung,
        position: 1,
      );
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _entfernen() async {
    setState(() => _speichert = true);
    await ref.read(kontoimportRepositoryProvider).zeileLoeschen(widget.buchung.zeile.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final einnahmen = ref.watch(listenwerteProvider(Listen.kategorienEinnahmen)).value;
    final ausgaben = ref.watch(listenwerteProvider(Listen.kategorienAusgaben)).value;
    // Die Kategorien richten sich nach dem Vorzeichen des Betrags.
    final kategorien = _umsatz.einnahme
        ? (einnahmen ?? const <String>[])
        : [...?ausgaben, buchungskategorieKreditraten];
    final zuordnungen = _zuordnungen;
    final bereitsErfasst = widget.buchung.pruefung.bereitsErfasst;

    return Dialograhmen(
      titel: 'Importierte Buchung',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: _speichert ? null : _entfernen,
      loeschenText: 'Entfernen',
      kinder: [
        Dialoghinweis(
          [
            datumText(_umsatz.buchungstag),
            if (_umsatz.text.isNotEmpty) _umsatz.text,
            euroMitVorzeichen(_umsatz.betrag),
          ].join(' · '),
        ),
        if (bereitsErfasst)
          const Dialoghinweis(
            'Im Haushaltsbuch oder bei den Zahlungen steht schon ein Eintrag mit diesem Datum '
            'und diesem Betrag. Die Buchung wird deshalb nicht übernommen.',
          ),
        Formularzeile(felder: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _kategorie,
            decoration: const InputDecoration(labelText: 'Kategorie'),
            items: [
              DropdownMenuItem(
                value: '',
                child: Text(
                  'Automatisch: ${_stichwort?.kategorie ?? 'kein Stichwort passt'}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              // Ein gespeicherter Wert bleibt wählbar, auch wenn er nicht mehr in der Liste steht.
              for (final k in {...kategorien, if (_kategorie.isNotEmpty) _kategorie})
                DropdownMenuItem(value: k, child: Text(k, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (k) => setState(() => _kategorie = k ?? ''),
          ),
          DropdownButtonFormField<Importziel?>(
            isExpanded: true,
            // „Automatisch“ hängt von der Kategorie ab.
            key: ValueKey(_automatischesZiel),
            icon: _pfeil,
            initialValue: _ziel,
            decoration: const InputDecoration(labelText: 'Ziel'),
            items: [
              DropdownMenuItem(
                value: null,
                child: Text(
                  'Automatisch: ${_automatischesZiel.bezeichnung}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              for (final z in Importziel.values)
                DropdownMenuItem(value: z, child: Text(z.bezeichnung)),
            ],
            onChanged: (z) => setState(() => _ziel = z),
          ),
        ]),
        if (_geltendesZiel == Importziel.zahlungen)
          Formularzeile(felder: [
            DropdownButtonFormField<Zahlungszuordnung>(
              isExpanded: true,
              icon: _pfeil,
              initialValue: zuordnungen.contains(_zuordnung) ? _zuordnung : null,
              decoration: InputDecoration(
                labelText: 'Zuordnung',
                helperText: zuordnungen.isEmpty
                    ? 'Noch kein Vertrag oder Kredit angelegt'
                    : 'Vertrag oder Kredit, auf den die Zahlung gebucht wird',
              ),
              items: [
                for (final z in zuordnungen)
                  DropdownMenuItem(
                    value: z,
                    child: Text(zuordnungText(z), overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (z) => _zuordnung = z,
            ),
          ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _merken,
            decoration: const InputDecoration(
              labelText: 'Als Stichwort merken',
              helperText:
                  'optional – künftige Importe mit diesem Text werden genauso zugeordnet',
            ),
            validator: (t) {
              final stichwort = (t ?? '').trimLeft();
              if (stichwort.trim().isEmpty) return null;
              if (_geltendeKategorie == null) return 'Erst eine Kategorie wählen';
              return enthaeltMuster(_umsatz.text, stichwort)
                  ? null
                  : 'Kommt im Text dieser Buchung nicht vor';
            },
          ),
        ]),
      ],
    );
  }
}
