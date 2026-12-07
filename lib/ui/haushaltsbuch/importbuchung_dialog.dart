import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/suchmuster.dart';
import '../../core/format.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
import '../../data/kontoimport_repository.dart';
import '../../data/kredite_repository.dart';
import '../../data/vertraege_repository.dart';
import '../../data/zahlungsziel.dart';
import '../../domain/kontoimport/kontoimport.dart';
import '../design/tokens.dart';
import '../widgets/datentabelle.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../zaehler/zaehler_hilfen.dart' show Dialogfusstext;
import 'kontoimport_anbieter.dart';

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Was die App meldet, wenn eine Buchung übernommen werden soll, die nicht
/// mehr in der Importliste steht.
const importzeileFehltText =
    'Die Buchung steht nicht mehr in der Importliste – es wurde nichts übernommen.';

/// Wie der Dialog einen Vertrag oder Kredit mit seiner Zahlungsart nennt.
String zuordnungText(Zahlungszuordnung z) => switch (z.zahlungsart) {
      zahlungsartVertrag => 'Vertrag: ${z.name}',
      zahlungsartSondertilgung => 'Kredit: ${z.name} (Sondertilgung)',
      _ => 'Kredit: ${z.name}',
    };

/// Wie der Dialog einen schon erfassten Eintrag nennt: wo er steht, wie er
/// heißt und worunter er gebucht ist.
(String, String, String) _zwillingText(Zwilling zwilling) {
  final buchung = zwilling.buchung;
  if (buchung != null) {
    // Der Typ steht dabei, damit ein Eingang und eine Abbuchung gleicher Höhe auffallen.
    return ('Haushaltsbuch', buchung.beschreibung, '${buchung.kategorie} · ${buchung.typ}');
  }
  final zahlung = zwilling.zahlung!;
  return (
    'Zahlungen',
    zahlung.notiz.isEmpty ? '–' : zahlung.notiz,
    zuordnungText((zahlungsart: zahlung.zahlungsart, name: zahlung.zuordnung)),
  );
}

/// Dialog zu einer eingelesenen Buchung: Kategorie, Ziel und – bei einer
/// Zahlung – der Vertrag oder Kredit (Figma: „Dialog · Importierte Buchung“).
/// Gilt die Buchung als bereits erfasst, nennt er die Einträge, denen sie
/// gleicht, und bietet „Trotzdem übernehmen“ an; danach schließt er mit dem
/// Ziel, in das gebucht wurde, sonst ohne Wert.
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

  /// Nur beim Übernehmen müssen Kategorie und Zuordnung feststehen; merken
  /// lässt sich die Zeile auch ohne.
  bool _pflicht = false;

  /// Die Zuordnung, deren Vertrag oder Kredit es beim Übernehmen nicht mehr
  /// gab, mit der Meldung dazu.
  ({Zahlungszuordnung zuordnung, String meldung})? _ohneZiel;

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
    final vorschlag =
        zuordnungsvorschlag(_umsatz.text, widget.ziele, buchungstag: _umsatz.buchungstag);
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
    await _stichwortMerken(repo);
    if (mounted) Navigator.of(context).pop();
  }

  /// Legt das Stichwort aus „Als Stichwort merken“ an, wenn dort etwas steht.
  Future<void> _stichwortMerken(KontoimportRepository repo) async {
    final merken = _merken.text.trimLeft();
    if (merken.trim().isEmpty) return;
    // Vorn in der Liste, damit das neue Stichwort vor allgemeineren zählt.
    await repo.stichwortSpeichern(
      stichwort: merken,
      kategorie: _geltendeKategorie!,
      ziel: _geltendesZiel.bezeichnung,
      position: 1,
    );
  }

  /// Bucht die Zeile mit dem, was gerade gewählt ist, obwohl sie als bereits
  /// erfasst gilt. Eine Markierung braucht es nicht: Die Zeile verlässt die
  /// Importliste.
  Future<void> _trotzdemUebernehmen() async {
    // Ein zweiter Klick kann den Button noch treffen, bevor er sich sperrt –
    // und buchte dieselbe Zeile ein zweites Mal.
    if (_speichert) return;
    _pflicht = true;
    final gueltig = _formular.currentState!.validate();
    _pflicht = false;
    if (!gueltig) return;
    setState(() => _speichert = true);
    final repo = ref.read(kontoimportRepositoryProvider);
    final ziel = _geltendesZiel;
    try {
      // Erst buchen: Scheitert es, ist auch kein Stichwort angelegt, und ein
      // zweiter Versuch legt keines doppelt an.
      await repo.uebernehmen([
        uebernahmeAus(
          importId: widget.buchung.zeile.id,
          umsatz: _umsatz,
          kategorie: _geltendeKategorie!,
          ziel: ziel,
          zuordnung: _zuordnung,
        ),
      ]);
      await _stichwortMerken(repo);
      // Die Ansicht meldet, wohin gebucht wurde.
      if (mounted) Navigator.of(context).pop(ziel);
    } on ZahlungszielFehlt catch (fehler) {
      // Der Vertrag oder Kredit ist verschwunden, seit der Dialog ihn anbietet.
      // Das Feld „Zuordnung“ zeigt den Fehler selbst an.
      if (!mounted) return;
      setState(() {
        _ohneZiel = (zuordnung: _zuordnung!, meldung: '$fehler');
        _speichert = false;
      });
      _formular.currentState!.validate();
    } on ImportzeileFehlt {
      // Die Zeile ist inzwischen übernommen oder entfernt – hier gibt es
      // nichts mehr zu tun.
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text(importzeileFehltText)));
      Navigator.of(context).pop();
    }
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
    final zwillinge = widget.buchung.zwillinge;
    final normal =
        Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppFarben.textPrimaer);

    return Dialograhmen(
      titel: 'Importierte Buchung',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: _speichert ? null : _entfernen,
      loeschenText: 'Entfernen',
      nebenaktionText: bereitsErfasst ? 'Trotzdem übernehmen' : null,
      onNebenaktion: _speichert ? null : _trotzdemUebernehmen,
      kinder: [
        Dialoghinweis(
          [
            datumText(_umsatz.buchungstag),
            if (_umsatz.text.isNotEmpty) _umsatz.text,
            euroMitVorzeichen(_umsatz.betrag),
          ].join(' · '),
        ),
        if (bereitsErfasst) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand12),
            child: Text(
              zwillinge.length > 1
                  ? 'Gilt als bereits erfasst: Mit diesem Datum und diesem Betrag stehen schon '
                      '${zwillinge.length} Einträge in der App.'
                  : 'Gilt als bereits erfasst: Mit diesem Datum und diesem Betrag steht schon '
                      'ein Eintrag in der App.',
              style: normal,
            ),
          ),
          if (zwillinge.isNotEmpty)
            Datentabelle(
              rollend: false,
              zeilenhoehe: 44,
              mindestbreite: 480,
              spalten: const [
                Tabellenspalte('Erfasst in', breite: 120),
                Tabellenspalte('Beschreibung'),
                Tabellenspalte('Kategorie / Zuordnung', breite: 190),
              ],
              zeilen: zwillinge.length,
              zellen: (context, i) {
                final (wo, was, wohin) = _zwillingText(zwillinge[i]);
                return [
                  for (final zelle in [wo, was, wohin])
                    Text(zelle, maxLines: 1, overflow: TextOverflow.ellipsis, style: normal),
                ];
              },
            ),
          const SizedBox(height: Mass.abstand12),
          const Dialogfusstext(
            'Ist das eine andere Buchung, wähle „Trotzdem übernehmen“ – sie wird sofort gebucht '
            'und aus der Importliste genommen. „Speichern“ merkt nur Kategorie und Ziel.',
          ),
        ],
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
            validator: (_) => _pflicht && _geltendeKategorie == null
                ? 'Zum Übernehmen eine Kategorie wählen'
                : null,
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
              validator: (z) {
                if (z != null && z == _ohneZiel?.zuordnung) return _ohneZiel!.meldung;
                return _pflicht && z == null
                    ? 'Zum Übernehmen einen Vertrag oder Kredit wählen'
                    : null;
              },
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
