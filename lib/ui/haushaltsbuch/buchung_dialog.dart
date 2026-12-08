import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import '../zahlungen/zahlungen_anbieter.dart';
import '../zahlungen/zahlungshinweise.dart';
import 'buchungshinweise.dart';
import 'haushaltsbuch_anbieter.dart';

/// Hilfetext unter „Kategorie“ bei einer Erstattung.
const _erstattungHilfe = 'Mindert die Ausgaben dieser Kategorie im Monat des Datums.';

/// Hilfetext unter der gesperrten „Kategorie“ einer Umbuchung.
const _umbuchungHilfe = 'Umbuchungen zählen weder als Einnahme noch als Ausgabe.';

/// Hilfetext unter „Beschreibung“ je Richtung einer Umbuchung: Ein Kontofeld
/// gibt es nicht, das Gegenkonto steht in der Beschreibung. Die anderen Typen
/// haben dort keinen Hilfetext.
const _kontohinweis = {
  buchungstypUmbuchungAbgang:
      'Nenne hier das Konto, auf das das Geld geht – z. B. „Übertrag auf Tagesgeld“.',
  buchungstypUmbuchungZugang:
      'Nenne hier das Konto, von dem das Geld kommt – z. B. „Übertrag vom Tagesgeld“.',
};

/// Dialog zum Anlegen und Bearbeiten einer Ist-Buchung
/// (Figma: „Dialog · Buchung bearbeiten“). Schließt nach dem Speichern mit
/// dem Datum der Buchung, nach dem Löschen und beim Abbrechen ohne Wert.
class BuchungDialog extends ConsumerStatefulWidget {
  const BuchungDialog({super.key, this.bisher, required this.vorgabeDatum});

  /// Die zu bearbeitende Buchung; `null` legt eine neue an.
  final BuchungZeile? bisher;

  /// Datum, mit dem eine neue Buchung vorbelegt ist.
  final DateTime vorgabeDatum;

  @override
  ConsumerState<BuchungDialog> createState() => _BuchungDialogState();
}

class _BuchungDialogState extends ConsumerState<BuchungDialog> {
  final _formular = GlobalKey<FormState>();
  late final _datum = DatumController(
    art: Datumsart.vergangen,
    text: datumText(widget.bisher?.datum ?? widget.vorgabeDatum),
  );
  late final _beschreibung = TextEditingController(text: widget.bisher?.beschreibung);
  late final _betrag = TextEditingController(
    text: widget.bisher == null ? '' : zahlText(widget.bisher!.betrag),
  );
  late String _typ = widget.bisher?.typ ?? buchungstypAusgabe;

  /// Eine Umbuchung steht immer unter „Umbuchung“, auch wenn fremde Daten
  /// etwas anderes gespeichert haben.
  late String? _kategorie = widget.bisher == null
      ? null
      : buchungswirkung(widget.bisher!.typ) == Buchungswirkung.neutral
          ? buchungskategorieUmbuchung
          : widget.bisher!.kategorie;

  /// Der rote Satz über der Knopfzeile, wenn Speichern oder Löschen scheitert.
  String? _fehler;

  /// Ein gespeicherter Typ, den die App nicht kennt: Er bleibt als eigener
  /// Eintrag wählbar und wird unverändert zurückgeschrieben.
  late final String? _unbekannterTyp = widget.bisher != null &&
          buchungswirkung(widget.bisher!.typ) == Buchungswirkung.unbekannt
      ? widget.bisher!.typ
      : null;

  @override
  void initState() {
    super.initState();
    // Das Band zum abgeschlossenen Jahr folgt jeder Eingabe in Datum und
    // Betrag – beim Anlegen wie beim Bearbeiten.
    _datum.addListener(_neuZeichnen);
    _betrag.addListener(_neuZeichnen);
  }

  void _neuZeichnen() => setState(() {});

  @override
  void dispose() {
    _datum.dispose();
    _beschreibung.dispose();
    _betrag.dispose();
    super.dispose();
  }

  /// Text eines Eintrags im aufgeklappten Typmenü.
  String _typEintrag(String typ) =>
      buchungswirkung(typ) == Buchungswirkung.erstattung ? 'Erstattung (mindert Ausgaben)' : typ;

  /// Die Kategorien, die der Typ [typ] anbietet – ohne den Zusatz des aktuellen Werts.
  List<String> _grundliste(String typ, List<String> einnahmen, List<String> ausgaben) =>
      switch (buchungswirkung(typ)) {
        Buchungswirkung.einnahme => einnahmen,
        Buchungswirkung.ausgabe ||
        Buchungswirkung.unbekannt =>
          [...ausgaben, buchungskategorieKreditraten],
        // Eine Kreditrate wird nicht erstattet.
        Buchungswirkung.erstattung => [
            for (final k in ausgaben)
              if (k != buchungskategorieKreditraten) k,
          ],
        Buchungswirkung.neutral => const [buchungskategorieUmbuchung],
      };

  /// Wechselt den Typ. Die Kategorie bleibt nur, wenn beide Typen auf der
  /// Ausgabenseite zählen und der neue sie anbietet; eine Umbuchung steht
  /// immer unter „Umbuchung“.
  void _typWaehlen(String? typ, List<String> einnahmen, List<String> ausgaben) {
    if (typ == null || typ == _typ) return;
    final alt = buchungswirkung(_typ);
    final neu = buchungswirkung(typ);
    setState(() {
      if (neu == Buchungswirkung.neutral) {
        _kategorie = buchungskategorieUmbuchung;
      } else if (!alt.zaehltInAusgaben ||
          !neu.zaehltInAusgaben ||
          !_grundliste(typ, einnahmen, ausgaben).contains(_kategorie)) {
        _kategorie = null;
      }
      _typ = typ;
    });
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _fehler = null);
    final datum = _datum.datum(ref)!;
    final umbuchung = buchungswirkung(_typ) == Buchungswirkung.neutral;
    try {
      await ref.read(buchungenRepositoryProvider).speichern(
            BuchungenCompanion(
              datum: Value(datum),
              beschreibung: Value(_beschreibung.text.trim()),
              kategorie: Value(umbuchung ? buchungskategorieUmbuchung : _kategorie!),
              typ: Value(_typ),
              betrag: Value(zahlAusText(_betrag.text)!),
            ),
            id: widget.bisher?.id,
          );
    } catch (fehler) {
      // Der Dialog bleibt offen, behält die Eingaben und nennt den Fehler.
      if (!mounted) return;
      setState(() => _fehler =
          'Die Buchung konnte nicht gespeichert werden. (${fehlerKurz(fehler)})');
      return;
    }
    if (mounted) Navigator.of(context).pop(datum);
  }

  Future<void> _loeschen() async {
    final buchung = widget.bisher!;
    final bestaetigt = await loeschenBestaetigen(
      context,
      'Buchung löschen?',
      '„${buchung.beschreibung}“ vom ${datumText(buchung.datum)} über '
          '${euro(buchung.betrag)} wird gelöscht.',
      hinweis: festhaltetext(
        daten: [buchung.datum],
        restschuld: false,
        festgehalten: ref.read(festgehaltenProvider),
      ),
      hinweisTyp: StatusTyp.warnung,
    );
    // Wer abbricht, ändert nichts – auch nicht an einem stehenden Fehlersatz.
    if (!bestaetigt || !mounted) return;
    setState(() => _fehler = null);
    try {
      await ref.read(buchungenRepositoryProvider).loeschen(buchung.id);
    } catch (fehler) {
      if (!mounted) return;
      setState(() => _fehler = 'Die Buchung konnte nicht gelöscht werden. (${fehlerKurz(fehler)})');
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final einnahmen = ref.watch(listenwerteProvider(Listen.kategorienEinnahmen)).value;
    final ausgaben = ref.watch(listenwerteProvider(Listen.kategorienAusgaben)).value;
    final festgehalten = ref.watch(festgehaltenProvider);

    if (einnahmen == null || ausgaben == null) {
      return const Dialog(
        child: Padding(
          padding: EdgeInsets.all(Mass.abstand32),
          child: Center(heightFactor: 1, child: CircularProgressIndicator()),
        ),
      );
    }
    final text = Theme.of(context).textTheme;
    final wirkung = buchungswirkung(_typ);
    final umbuchung = wirkung == Buchungswirkung.neutral;
    final typen = [...bekannteBuchungstypen, ?_unbekannterTyp];
    final archivtext = buchungsarchivtext(
      bisher: widget.bisher,
      datum: _datum.datum(ref),
      betrag: zahlAusText(_betrag.text),
      typ: _typ,
      festgehalten: festgehalten,
    );
    final baender = [
      if (_typ == _unbekannterTyp)
        'Den Typ „$_typ“ kennt die App nicht; bis du einen anderen Typ wählst, zählt die '
            'Buchung als Ausgabe.',
      ?archivtext,
    ];
    const pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

    return Dialograhmen(
      titel: widget.bisher == null ? 'Neue Buchung' : 'Buchung bearbeiten',
      formular: _formular,
      breite: 608,
      // Während Speichern oder Löschen sperrt der Rahmen alle Knöpfe selbst.
      onSpeichern: _speichern,
      onLoeschen: widget.bisher == null ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          DatumFeld(
            controller: _datum,
            bezeichnung: 'Datum',
            kalenderStart: widget.vorgabeDatum,
            pflicht: true,
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: pfeil,
            initialValue: _typ,
            decoration: const InputDecoration(labelText: 'Typ'),
            items: [
              for (final t in typen)
                DropdownMenuItem(
                  value: t,
                  child: Text(_typEintrag(t), maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
            ],
            // Geschlossen steht der kurze Typ, der lange Text nur im Menü.
            selectedItemBuilder: (_) => [
              for (final t in typen) Text(t, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
            onChanged: (t) => _typWaehlen(t, einnahmen, ausgaben),
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _beschreibung,
            autofocus: widget.bisher == null,
            decoration: InputDecoration(
              labelText: 'Beschreibung',
              helperText: _kontohinweis[_typ],
              helperMaxLines: 2,
            ),
            validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
          ),
        ]),
        Formularzeile(felder: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            // Mit dem Typ wechselt die Liste; das Feld beginnt dann neu.
            key: ValueKey(_typ),
            icon: pfeil,
            initialValue: _kategorie,
            // Gesperrt zeigt das Feld einer Umbuchung immer „Umbuchung“.
            disabledHint: const Text(
              buchungskategorieUmbuchung,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            decoration: InputDecoration(
              labelText: 'Kategorie',
              helperText: switch (wirkung) {
                Buchungswirkung.erstattung => _erstattungHilfe,
                Buchungswirkung.neutral => _umbuchungHilfe,
                _ => null,
              },
              // Im halbbreiten Feld braucht der Satz zwei Zeilen, im schmalen Fenster drei.
              helperMaxLines: 3,
            ),
            items: [
              // Der aktuelle Wert bleibt wählbar, auch wenn er nicht in der Liste steht.
              for (final k in {..._grundliste(_typ, einnahmen, ausgaben), ?_kategorie})
                DropdownMenuItem(value: k, child: Text(k, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: umbuchung ? null : (k) => _kategorie = k,
            validator: (k) => k == null ? 'Pflichtfeld' : null,
          ),
          TextFormField(
            controller: _betrag,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Betrag', suffixText: '€'),
            validator: (t) {
              final betrag = zahlAusText(t ?? '');
              if (betrag == null) return 'Betrag angeben, z. B. 42,90';
              return betrag <= 0 ? 'Betrag muss größer als 0 sein' : null;
            },
          ),
        ]),
        for (final (i, band) in baender.indexed) ...[
          if (i > 0) const SizedBox(height: Mass.abstand12),
          Hinweisband(typ: StatusTyp.warnung, text: band),
        ],
        if (baender.isNotEmpty) const SizedBox(height: Mass.abstand20),
        if (_fehler case final fehler?)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Text(fehler, style: text.bodySmall?.copyWith(color: AppFarben.statusKritisch)),
          ),
      ],
    );
  }
}
