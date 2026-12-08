import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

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
import '../widgets/hinweisband.dart';
import '../widgets/status_chip.dart';
import '../zaehler/zaehler_hilfen.dart' show Dialogfusstext;
import 'importregel.dart';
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

/// Womit der Dialog nach „Trotzdem übernehmen“ schließt: wohin gebucht wurde
/// und – wenn danach nur das Anlegen des Stichworts aus „Als Stichwort
/// merken“ scheiterte – dieses Stichwort.
typedef Importdialogergebnis = ({Importziel ziel, String? stichwortFehlt});

/// Wie der Dialog einen schon erfassten Eintrag nennt: wo er steht, wie er
/// heißt, worunter er gebucht ist und – wenn es eine zweite Zeile gibt – mit
/// welchem Typ.
(String, String, String, String?) _zwillingText(Zwilling zwilling) {
  final buchung = zwilling.buchung;
  if (buchung != null) {
    // Der Typ steht dabei, damit ein Eingang und eine Abbuchung gleicher Höhe
    // auffallen – in einer eigenen Zeile, damit ihn eine lange Kategorie nicht
    // abschneidet. Bei einer Umbuchung sagt die Kategorie nichts dazu.
    final neutral = buchungswirkung(buchung.typ) == Buchungswirkung.neutral;
    return (
      'Haushaltsbuch',
      buchung.beschreibung,
      neutral ? buchung.typ : buchung.kategorie,
      neutral ? null : buchung.typ,
    );
  }
  final zahlung = zwilling.zahlung!;
  return (
    'Zahlungen',
    zahlung.notiz.isEmpty ? '–' : zahlung.notiz,
    zuordnungText((zahlungsart: zahlung.zahlungsart, name: zahlung.zuordnung)),
    null,
  );
}

/// Dialog zu einer eingelesenen Buchung: Kategorie, Ziel und – bei einer
/// Zahlung – der Vertrag oder Kredit (Figma: „Dialog · Importierte Buchung“).
/// Gilt die Buchung als bereits erfasst, nennt er die Einträge, denen sie
/// gleicht, und bietet „Trotzdem übernehmen“ an; danach schließt er mit einem
/// [Importdialogergebnis], sonst ohne Wert.
class ImportbuchungDialog extends ConsumerStatefulWidget {
  const ImportbuchungDialog({
    super.key,
    required this.buchung,
    required this.ziele,
    required this.einnahmen,
    required this.ausgaben,
  });

  final ImportierteBuchung buchung;

  /// Verträge und Kredite, auf die eine Zahlung gebucht werden kann.
  final List<Zahlungsziel> ziele;

  /// Die Kategorien der Einnahmen und der Ausgaben, wie die Listen sie führen.
  final List<String> einnahmen;
  final List<String> ausgaben;

  @override
  ConsumerState<ImportbuchungDialog> createState() => _ImportbuchungDialogState();
}

class _ImportbuchungDialogState extends ConsumerState<ImportbuchungDialog> {
  final _formular = GlobalKey<FormState>();
  final _merken = TextEditingController();

  /// Leer heißt „über die Stichwörter“.
  late String _kategorie = widget.buchung.zeile.kategorieManuell;

  /// `null` heißt „automatisch“.
  late Importziel? _ziel = Importziel.von(widget.buchung.zeile.zielManuell);
  late Zahlungszuordnung? _zuordnung = widget.buchung.zuordnung;

  /// Die Zuordnung, die vor der Wahl von „Umbuchung“ galt; sie gilt wieder,
  /// wenn eine andere Kategorie gewählt wird.
  late Zahlungszuordnung? _zuordnungVorUmbuchung = widget.buchung.zuordnung;
  bool _speichert = false;

  /// Nur beim Übernehmen müssen Kategorie und Zuordnung feststehen; merken
  /// lässt sich die Zeile auch ohne.
  bool _pflicht = false;

  /// Die Zuordnung, deren Vertrag oder Kredit es beim Übernehmen nicht mehr
  /// gab, mit der Meldung dazu.
  ({Zahlungszuordnung zuordnung, String meldung})? _ohneZiel;

  /// Was an der Datenbank gescheitert ist; steht über der Knopfzeile.
  String? _fehler;

  Umsatz get _umsatz => widget.buchung.pruefung.umsatz;
  StichwortZeile? get _stichwort => widget.buchung.stichwort;
  bool get _eingang => _umsatz.betrag > 0;

  /// Die Regel mit [kategorie] und [ziel] als Wahl von Hand.
  Importregel _regelMit(String kategorie, Importziel? ziel) => importregel(
        umsatz: Umsatz(
          buchungstag: _umsatz.buchungstag,
          text: _umsatz.text,
          betrag: _umsatz.betrag,
          kategorieManuell: kategorie,
          zielManuell: ziel,
        ),
        stichwort: _stichwort,
        bereitsErfasst: widget.buchung.pruefung.bereitsErfasst,
        einnahmen: widget.einnahmen,
        ausgaben: widget.ausgaben,
      );

  /// Was mit der aktuellen Auswahl gilt.
  Importregel get _regel => _regelMit(_kategorie, _ziel);

  /// Die Zuordnung ohne Wahl von Hand – fürs geltende Ziel.
  Zuordnungsergebnis _automatischeZuordnung(Importregel regel) => zahlungszuordnung(
        umsatz: _umsatz,
        stichwort: _stichwort,
        ziel: regel.ziel,
        handwahlZahlungsart: '',
        handwahlName: '',
        ziele: widget.ziele,
      );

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

  /// Die Einträge des Felds „Kategorie“ nach dem automatischen: Einnahmen vor
  /// Kategorien nur der Ausgaben bzw. die Ausgaben mit „Kreditraten“, dann
  /// ein gespeicherter Wert, der in keiner Liste steht, zuletzt „Umbuchung“.
  List<String> get _kategorien {
    const umbuchung = buchungskategorieUmbuchung;
    const kreditraten = buchungskategorieKreditraten;
    final namen = <String>{
      if (_eingang)
        for (final k in [...widget.einnahmen, ...widget.ausgaben])
          if (k != kreditraten && k != umbuchung) k,
      if (!_eingang) ...[
        for (final k in widget.ausgaben)
          if (k != umbuchung) k,
        kreditraten,
      ],
      if (_kategorie.isNotEmpty && _kategorie != umbuchung) _kategorie,
    };
    return [...namen, umbuchung];
  }

  @override
  void dispose() {
    _merken.dispose();
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    final repo = ref.read(kontoimportRepositoryProvider);
    final regel = _regel;

    // Nur eine Wahl, die von der automatischen Zuordnung abweicht, wird
    // festgehalten – so folgt die Zeile weiter Stichwort und Vorschlag.
    final wahl = regel.ziel == Importziel.zahlungen ? _zuordnung : null;
    final festhalten = wahl != null && wahl != _automatischeZuordnung(regel).zuordnung;

    try {
      await repo.zeileAendern(
        widget.buchung.zeile.id,
        ImportzeilenCompanion(
          kategorieManuell: Value(_kategorie),
          // Eine Umbuchung geht immer ins Haushaltsbuch.
          zielManuell: Value(regel.umbuchung ? '' : _ziel?.bezeichnung ?? ''),
          zahlungsart: Value(festhalten ? wahl.zahlungsart : ''),
          zuordnung: Value(festhalten ? wahl.name : ''),
        ),
      );
    } catch (fehler) {
      // Der Dialog bleibt offen, nennt den Fehler und gibt die Knöpfe frei.
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = 'Die Angaben zur Buchung konnten nicht gespeichert werden. '
            '(${fehlerKurz(fehler)})';
      });
      return;
    }
    try {
      await _stichwortMerken(repo, regel);
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = 'Die Angaben sind gespeichert, das Stichwort „${_merken.text.trimLeft()}“ '
            'konnte aber nicht angelegt werden. (${fehlerKurz(fehler)})';
      });
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// Legt das Stichwort aus „Als Stichwort merken“ an, wenn dort etwas steht:
  /// mit Kategorie und Ziel der [regel] und – bei einer Zahlung auf einen
  /// Vertrag oder eine Kreditrate – dem Vertrag oder Kredit.
  Future<void> _stichwortMerken(KontoimportRepository repo, Importregel regel) async {
    final merken = _merken.text.trimLeft();
    if (merken.trim().isEmpty) return;
    final zuordnung = regel.ziel == Importziel.zahlungen ? _zuordnung : null;
    // Eine Sondertilgung ist jedes Mal eine eigene Entscheidung.
    final gemerkt = zuordnung?.zahlungsart == zahlungsartSondertilgung ? null : zuordnung;
    // Vorn in der Liste, damit das neue Stichwort vor allgemeineren zählt.
    await repo.stichwortSpeichern(
      stichwort: merken,
      kategorie: regel.kategorie!,
      ziel: regel.ziel.bezeichnung,
      zahlungsart: gemerkt?.zahlungsart,
      zuordnung: gemerkt?.name,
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
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    final repo = ref.read(kontoimportRepositoryProvider);
    final regel = _regel;
    final ziel = regel.ziel;
    try {
      // Erst buchen: Scheitert es, ist auch kein Stichwort angelegt, und ein
      // zweiter Versuch legt keines doppelt an.
      await repo.uebernehmen([
        uebernahmeAus(
          importId: widget.buchung.zeile.id,
          umsatz: _umsatz,
          kategorie: regel.kategorie!,
          ziel: ziel,
          typ: regel.typ,
          zuordnung: ziel == Importziel.zahlungen ? _zuordnung : null,
        ),
      ]);
    } on ZahlungszielFehlt catch (fehler) {
      // Der Vertrag oder Kredit ist verschwunden, seit der Dialog ihn anbietet.
      // Das Feld „Zuordnung“ zeigt den Fehler selbst an.
      if (!mounted) return;
      setState(() {
        _ohneZiel = (zuordnung: _zuordnung!, meldung: '$fehler');
        _speichert = false;
      });
      _formular.currentState!.validate();
      return;
    } on ImportzeileFehlt {
      // Die Zeile ist inzwischen übernommen oder entfernt – hier gibt es
      // nichts mehr zu tun.
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text(importzeileFehltText)));
      Navigator.of(context).pop();
      return;
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = 'Die Buchung konnte nicht übernommen werden – es wurde nichts gebucht. '
            '(${fehlerKurz(fehler)})';
      });
      return;
    }
    // Gebucht ist schon; scheitert nur das Stichwort, sagt es die Ansicht.
    String? stichwortFehlt;
    try {
      await _stichwortMerken(repo, regel);
    } catch (_) {
      stichwortFehlt = _merken.text.trimLeft();
    }
    // Die Ansicht meldet, wohin gebucht wurde.
    if (mounted) {
      Navigator.of(context)
          .pop<Importdialogergebnis>((ziel: ziel, stichwortFehlt: stichwortFehlt));
    }
  }

  Future<void> _entfernen() async {
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    try {
      await ref.read(kontoimportRepositoryProvider).zeileLoeschen(widget.buchung.zeile.id);
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = 'Die Buchung konnte nicht aus der Importliste entfernt werden. '
            '(${fehlerKurz(fehler)})';
      });
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// Das Band über den Feldern, wenn die Kategorie oder die gemerkte
  /// Zuordnung des Stichworts nicht so gilt, wie man erwarten könnte.
  String? _band(Importregel regel, Zuordnungsergebnis automatisch) {
    final stichwort = _stichwort?.stichwort.trim() ?? '';
    const selbst = 'wähle den Vertrag oder Kredit selbst.';
    switch (regel.grund) {
      case Kategoriegrund.kreditratenStichwort when _kategorie.isEmpty:
        return 'Das Stichwort „$stichwort“ ordnet „Kreditraten“ zu, aber dies ist ein Eingang. '
            'Er wird nicht als Kreditrate gebucht – wähle die Kategorie selbst.';
      case Kategoriegrund.kreditratenHandwahl:
        return 'Für diese Zeile ist „Kreditraten“ gewählt, aber dies ist ein Eingang. Er wird '
            'nicht als Kreditrate gebucht – wähle die Kategorie selbst.';
      case Kategoriegrund.sonstigesFehlt when _kategorie.isEmpty:
        return 'Ein Eingang zum Stichwort „$stichwort“ gehört zu „Sonstiges“ bei den Einnahmen – '
            'diese Kategorie fehlt dort. Wähle die Kategorie selbst oder lege „Sonstiges“ in den '
            'Einstellungen an.';
      default:
    }
    final mangel = automatisch.mangel;
    if (regel.ziel != Importziel.zahlungen || mangel == null) return null;
    // Wer selbst etwas anderes wählt, braucht den Hinweis nicht mehr.
    if (_zuordnung != automatisch.zuordnung) return null;
    final name = _stichwort?.zuordnung ?? '';
    final vorschlag = automatisch.zuordnung != null;
    return switch (mangel) {
      Stichwortmangel.beendet => 'Das Stichwort „$stichwort“ zeigt auf den beendeten Vertrag '
          '„$name“ – ${vorschlag ? 'die App schlägt selbst einen Vertrag vor.' : selbst}',
      Stichwortmangel.fehlt => 'Das Stichwort „$stichwort“ zeigt auf „$name“, den es nicht mehr '
          'gibt – ${vorschlag ? 'die App schlägt selbst einen Vertrag vor.' : selbst} '
          '„Daten prüfen“ räumt das auf.',
    };
  }

  /// Der Hilfetext unter „Zuordnung“: woher die gewählte Zuordnung kommt.
  String _zuordnungHilfe(Zuordnungsergebnis automatisch) {
    if (_zuordnungen.isEmpty) return 'Noch kein Vertrag oder Kredit angelegt';
    final zuordnung = _zuordnung;
    if (zuordnung == null) return 'Vertrag oder Kredit, auf den die Zahlung gebucht wird';
    final zeile = widget.buchung.zeile;
    if (widget.buchung.herkunft == Zuordnungsherkunft.handwahl &&
        zuordnung == (zahlungsart: zeile.zahlungsart, name: zeile.zuordnung)) {
      return 'von Hand gewählt';
    }
    if (zuordnung == automatisch.zuordnung) {
      switch (automatisch.herkunft) {
        case Zuordnungsherkunft.stichwort:
          return 'gemerkt am Stichwort „${_stichwort?.stichwort.trim() ?? ''}“';
        case Zuordnungsherkunft.vorschlag:
          return 'vorgeschlagen nach Name, Anbieter oder Vertragsnummer';
        case Zuordnungsherkunft.handwahl || null:
      }
    }
    return 'von Hand gewählt';
  }

  /// Der Hilfetext unter „Als Stichwort merken“: was das Stichwort künftig bewirkt.
  String _merkenHilfe(Importregel regel) {
    final kategorie = regel.kategorie;
    final zuordnung = _zuordnung;
    // Ein Stichwort für das Guthaben träfe auch die Abschläge; die Feldprüfung
    // lehnt es ab.
    if (regel.vertragspartner) {
      return 'hier nicht möglich – auch die Abschläge gingen dann nach „Sonstiges“';
    }
    if (kategorie != null && !regel.umbuchung) {
      if (_eingang && regel.ziel == Importziel.haushaltsbuch) {
        switch (buchungswirkung(regel.typ!)) {
          case Buchungswirkung.einnahme || Buchungswirkung.erstattung:
            return 'optional – künftige Buchungen mit diesem Text, auch Abbuchungen, bekommen '
                '„$kategorie“';
          default:
        }
      }
      if (!_eingang && regel.ziel == Importziel.zahlungen && zuordnung != null) {
        return zuordnung.zahlungsart == zahlungsartSondertilgung
            ? 'optional – merkt Kategorie und Ziel; eine Sondertilgung wählst du jedes Mal selbst'
            : 'optional – künftige Abbuchungen mit diesem Text gehen auf „${zuordnung.name}“';
      }
    }
    return 'optional – künftige Importe mit diesem Text werden genauso zugeordnet';
  }

  @override
  Widget build(BuildContext context) {
    final regel = _regel;
    final automatisch = _automatischeZuordnung(regel);
    final zahlung = regel.ziel == Importziel.zahlungen;
    final umbuchung = regel.umbuchung;

    // Die automatischen Einträge rechnen ohne die Wahl im jeweiligen Feld.
    final ohneKategorie = _regelMit('', _ziel).kategorie;
    final automatischeKategorie = ohneKategorie ??
        (_stichwort == null ? 'kein Stichwort passt' : 'keine');
    final automatischesZiel = _regelMit(_kategorie, null).ziel;

    final zuordnungen = _zuordnungen;
    final bereitsErfasst = widget.buchung.pruefung.bereitsErfasst;
    final zwillinge = widget.buchung.zwillinge;
    final text = Theme.of(context).textTheme;
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final band = _band(regel, automatisch);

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
        if (band != null) ...[
          Hinweisband(typ: StatusTyp.warnung, text: band),
          const SizedBox(height: Mass.abstand20),
        ],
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
                final (wo, was, wohin, typ) = _zwillingText(zwillinge[i]);
                Text zeile(String t, TextStyle? stil) =>
                    Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: stil);
                return [
                  zeile(wo, normal),
                  zeile(was, normal),
                  if (typ == null)
                    zeile(wohin, normal)
                  else
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        zeile(wohin, normal),
                        zeile(typ, text.bodySmall?.copyWith(color: AppFarben.textSekundaer)),
                      ],
                    ),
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
                  'Automatisch: $automatischeKategorie',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              for (final k in _kategorien)
                DropdownMenuItem(
                  value: k,
                  child: Text(k, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (k) => setState(() {
              const umbuchung = buchungskategorieUmbuchung;
              final vorher = _kategorie;
              _kategorie = k ?? '';
              // Eine Umbuchung geht ins Haushaltsbuch und auf keinen Vertrag. Die
              // Zuordnung davor bleibt gemerkt: Wer zurückwechselt, verliert sie
              // nicht – auch keine gespeicherte Handwahl.
              if (_kategorie == umbuchung && vorher != umbuchung) {
                _zuordnungVorUmbuchung = _zuordnung;
                _ziel = null;
                _zuordnung = null;
              } else if (_kategorie != umbuchung && vorher == umbuchung) {
                // War die Zeile schon als Umbuchung gespeichert, stand vorher
                // keine Zuordnung da: Dann gilt die automatische – dieselbe, die
                // nach dem Speichern auch die Liste zeigt.
                _zuordnung = _zuordnungVorUmbuchung ??
                    (widget.buchung.zeile.kategorieManuell == umbuchung
                        ? _automatischeZuordnung(_regel).zuordnung
                        : null);
              }
            }),
            validator: (_) => _pflicht && _regel.kategorie == null
                ? 'Zum Übernehmen eine Kategorie wählen'
                : null,
          ),
          DropdownButtonFormField<Importziel?>(
            isExpanded: true,
            // „Automatisch“ hängt von der Kategorie ab, die Sperre von „Umbuchung“.
            key: ValueKey((automatischesZiel, umbuchung)),
            icon: _pfeil,
            initialValue: umbuchung ? Importziel.haushaltsbuch : _ziel,
            decoration: InputDecoration(
              labelText: 'Ziel',
              helperText: umbuchung
                  ? 'Umbuchungen gehen ins Haushaltsbuch'
                  : _eingang && zahlung
                      ? 'Ein Eingang als Zahlung senkt bei einem Kredit die Restschuld'
                      : null,
              helperMaxLines: 2,
            ),
            items: [
              DropdownMenuItem(
                value: null,
                child: Text(
                  'Automatisch: ${automatischesZiel.bezeichnung}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              for (final z in Importziel.values)
                DropdownMenuItem(value: z, child: Text(z.bezeichnung)),
            ],
            onChanged: umbuchung ? null : (z) => setState(() => _ziel = z),
          ),
        ]),
        if (zahlung)
          Formularzeile(felder: [
            DropdownButtonFormField<Zahlungszuordnung>(
              isExpanded: true,
              icon: _pfeil,
              initialValue: zuordnungen.contains(_zuordnung) ? _zuordnung : null,
              decoration: InputDecoration(
                labelText: 'Zuordnung',
                helperText: _zuordnungHilfe(automatisch),
              ),
              items: [
                for (final z in zuordnungen)
                  DropdownMenuItem(
                    value: z,
                    child: Text(zuordnungText(z), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (z) => setState(() => _zuordnung = z),
              validator: (z) {
                if (z != null && z == _ohneZiel?.zuordnung) return _ohneZiel!.meldung;
                return _pflicht && z == null
                    ? 'Zum Übernehmen einen Vertrag oder Kredit wählen'
                    : null;
              },
            ),
          ]),
        Padding(
          padding: const EdgeInsets.only(bottom: Mass.abstand20),
          child: Text(
            vorschausatz(
              regel: regel,
              umsatz: _umsatz,
              zuordnung: zahlung ? _zuordnung : null,
            ),
            style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
          ),
        ),
        Formularzeile(felder: [
          TextFormField(
            controller: _merken,
            decoration: InputDecoration(
              labelText: 'Als Stichwort merken',
              helperText: _merkenHilfe(regel),
              helperMaxLines: 2,
            ),
            validator: (t) {
              final stichwort = (t ?? '').trimLeft();
              if (stichwort.trim().isEmpty) return null;
              if (_regel.vertragspartner) {
                return 'Nicht möglich: Auch die Abschläge gingen dann nach „Sonstiges“.';
              }
              if (_regel.kategorie == null) return 'Erst eine Kategorie wählen';
              return enthaeltMuster(_umsatz.text, stichwort)
                  ? null
                  : 'Kommt im Text dieser Buchung nicht vor';
            },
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
