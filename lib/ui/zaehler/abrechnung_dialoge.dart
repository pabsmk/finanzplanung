import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/rueckfrage.dart';
import 'zaehler_anbieter.dart';
import 'zaehler_hilfen.dart';

/// Dialog für eine Lieferung in einen Vorrat (Figma: „Dialog · Lieferung
/// erfassen“).
class LieferungDialog extends ConsumerStatefulWidget {
  const LieferungDialog({super.key, required this.vorraete, this.bisher, this.vorgabeZaehlerId});

  /// Die Vorräte zur Auswahl; mindestens einer.
  final List<ZaehlerZeile> vorraete;

  /// Die zu bearbeitende Lieferung; `null` erfasst eine neue.
  final LieferungZeile? bisher;
  final int? vorgabeZaehlerId;

  @override
  ConsumerState<LieferungDialog> createState() => _LieferungDialogState();
}

class _LieferungDialogState extends ConsumerState<LieferungDialog> {
  final _formular = GlobalKey<FormState>();
  late int _zaehlerId =
      widget.bisher?.zaehlerId ?? widget.vorgabeZaehlerId ?? widget.vorraete.first.id;
  late final _datum = DatumController(
    art: Datumsart.vergangen,
    text: datumText(widget.bisher?.datum ?? ref.read(stichtagProvider)),
  );
  late final _menge = TextEditingController(text: zahlFuerFeld(widget.bisher?.menge));
  late final _betrag = TextEditingController(text: zahlFuerFeld(widget.bisher?.betrag));
  final _bestand = TextEditingController();
  late final _notiz = TextEditingController(text: widget.bisher?.notiz);
  bool _speichert = false;

  @override
  void dispose() {
    for (final c in [_datum, _menge, _betrag, _bestand, _notiz]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(zaehlerRepositoryProvider).speichereLieferung(
          zaehlerId: _zaehlerId,
          datum: _datum.datum(ref)!,
          menge: zahlAusText(_menge.text)!,
          betrag: zahlAusText(_betrag.text)!,
          notiz: _notiz.text.trim(),
          bestandDanach: zahlAusText(_bestand.text),
          id: widget.bisher?.id,
        );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    final bisher = widget.bisher!;
    final vorrat = widget.vorraete.where((z) => z.id == bisher.zaehlerId).firstOrNull;
    final name = vorrat == null ? '' : ' für „${vorrat.name}“';
    final ja = await loeschenBestaetigen(
      context,
      'Lieferung löschen?',
      'Die Lieferung vom ${datumText(bisher.datum)}$name '
          '(${mengeText(bisher.menge, vorrat?.einheit ?? '')}, ${euro(bisher.betrag)}) wird '
          'gelöscht. Ein Bestand, der mit ihr als Ablesung gespeichert wurde, bleibt stehen.',
    );
    if (!ja || !mounted) return;
    await ref.read(zaehlerRepositoryProvider).loescheLieferung(bisher.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final einheit =
        widget.vorraete.where((z) => z.id == _zaehlerId).firstOrNull?.einheit ?? '';
    return Dialograhmen(
      titel: widget.bisher == null ? 'Lieferung erfassen' : 'Lieferung bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: widget.bisher == null || _speichert ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          Zaehlerauswahl(
            zaehler: widget.vorraete,
            gewaehlt: _zaehlerId,
            bezeichnung: 'Vorrat',
            onChanged: (id) => setState(() => _zaehlerId = id),
          ),
        ]),
        Formularzeile(felder: [
          DatumFeld(
            controller: _datum,
            bezeichnung: 'Datum',
            kalenderStart: ref.watch(stichtagProvider),
            pflicht: true,
          ),
          Zahlenfeld(
            controller: _menge,
            bezeichnung: 'Menge',
            einheit: einheit,
            pflicht: true,
            autofocus: widget.bisher == null,
          ),
        ]),
        Formularzeile(felder: [
          Zahlenfeld(controller: _betrag, bezeichnung: 'Betrag', einheit: '€', pflicht: true),
          Zahlenfeld(
            controller: _bestand,
            bezeichnung: 'Bestand danach',
            einheit: einheit,
            hilfe: 'freiwillig – wird als Ablesung gespeichert',
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _notiz,
            decoration: const InputDecoration(labelText: 'Notiz'),
          ),
        ]),
        ListenableBuilder(
          listenable: Listenable.merge([_menge, _betrag]),
          builder: (context, _) {
            final menge = zahlAusText(_menge.text) ?? 0;
            final betrag = zahlAusText(_betrag.text);
            if (menge <= 0 || betrag == null) return const SizedBox.shrink();
            final preis = preisJeEinheit(betrag / menge, inCent: false, einheit: einheit);
            return Dialogfusstext(
              'Entspricht $preis. Der Verbrauch wird zum Durchschnittspreis dessen bewertet, '
              'was im Lager ist.',
            );
          },
        ),
      ],
    );
  }
}

/// Dialog, der eine Jahresabrechnung festhält (Figma: „Dialog · Abrechnung
/// festhalten“).
class ZaehlerabrechnungDialog extends ConsumerStatefulWidget {
  const ZaehlerabrechnungDialog({
    super.key,
    required this.zaehler,
    this.bisher,
    this.vorgabeZaehlerId,
  });

  /// Die Zähler zur Auswahl; mindestens einer.
  final List<ZaehlerMitStand> zaehler;

  /// Die zu bearbeitende Abrechnung; `null` hält eine neue fest.
  final ZaehlerabrechnungZeile? bisher;
  final int? vorgabeZaehlerId;

  @override
  ConsumerState<ZaehlerabrechnungDialog> createState() => _ZaehlerabrechnungDialogState();
}

class _ZaehlerabrechnungDialogState extends ConsumerState<ZaehlerabrechnungDialog> {
  final _formular = GlobalKey<FormState>();
  late int _zaehlerId =
      widget.bisher?.zaehlerId ?? widget.vorgabeZaehlerId ?? widget.zaehler.first.zeile.id;
  final _von = TextEditingController();
  final _bis = TextEditingController();
  final _anfang = TextEditingController();
  final _ende = TextEditingController();
  late final _kosten = TextEditingController(text: zahlFuerFeld(widget.bisher?.kosten));
  late final _abschlaege = TextEditingController(text: zahlFuerFeld(widget.bisher?.abschlaege));
  late final _notiz = TextEditingController(text: widget.bisher?.notiz);
  bool _speichert = false;

  ZaehlerMitStand get _z => widget.zaehler.firstWhere((z) => z.zeile.id == _zaehlerId);

  @override
  void initState() {
    super.initState();
    _vorbelegen();
  }

  @override
  void dispose() {
    for (final c in [_von, _bis, _anfang, _ende, _kosten, _abschlaege, _notiz]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Zeitraum und Stände: beim Bearbeiten die der Abrechnung, sonst das
  /// laufende Abrechnungsjahr des Zählers mit der Ablesung zum Jahresende.
  void _vorbelegen() {
    final a = widget.bisher;
    if (a != null) {
      _von.text = datumText(a.von);
      _bis.text = datumText(a.bis);
      _anfang.text = zahlGenau(a.anfangsstand);
      _ende.text = zahlGenau(a.endstand);
      return;
    }
    final z = _z;
    final von = z.zeile.abrechnungsbeginn;
    final bis = von == null ? null : plusTage(edate(von, 12), -1);
    final amEnde = z.ablesungen.where((s) => s.zeile.datum == bis).firstOrNull?.zeile.stand;
    _von.text = von == null ? '' : datumText(von);
    _bis.text = bis == null ? '' : datumText(bis);
    _anfang.text = zahlFuerFeld(z.zeile.standBeiBeginn);
    _ende.text = zahlFuerFeld(amEnde);
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(zaehlerRepositoryProvider).speichereAbrechnung(
          zaehlerId: _zaehlerId,
          von: datumAusFeld(ref, _von.text)!,
          bis: datumAusFeld(ref, _bis.text)!,
          anfangsstand: zahlAusText(_anfang.text)!,
          endstand: zahlAusText(_ende.text)!,
          kosten: zahlAusText(_kosten.text),
          abschlaege: zahlAusText(_abschlaege.text),
          notiz: _notiz.text.trim(),
          id: widget.bisher?.id,
        );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    final a = widget.bisher!;
    final ja = await loeschenBestaetigen(
      context,
      'Abrechnung löschen?',
      'Die Abrechnung ${datumText(a.von)} – ${datumText(a.bis)} wird gelöscht. Hat sie das '
          'laufende Abrechnungsjahr bestimmt, beginnt es wieder am ${datumText(a.von)}.',
    );
    if (!ja) return;
    await ref.read(zaehlerRepositoryProvider).loescheAbrechnung(a.id);
    if (mounted) Navigator.of(context).pop();
  }

  /// Was die App für den eingetragenen Zeitraum rechnet.
  String _lautApp() {
    final von = datumAusFeld(ref, _von.text);
    final bis = datumAusFeld(ref, _bis.text);
    final anfang = zahlAusText(_anfang.text);
    final ende = zahlAusText(_ende.text);
    if (von == null || bis == null || anfang == null || ende == null || bis.isBefore(von)) {
      return '';
    }
    final z = _z;
    final kosten = zahlAusText(_kosten.text);
    final v = z.rechneNach(
      von: von,
      bis: bis,
      anfangsstand: anfang,
      endstand: ende,
      kosten: kosten,
      abschlaege: zahlAusText(_abschlaege.text),
    );
    final ergebnis = v.ergebnis < 0
        ? 'Nachzahlung ${euro(-v.ergebnis)}'
        : 'Guthaben ${euro(v.ergebnis)}';
    return 'Laut App: ${mengeText(v.verbrauch, z.zeile.einheit)} in ${v.tage} Tagen, Kosten '
        '${euro(v.kostenLautApp)}, Abschläge ${euro(v.abschlaegeLautApp)}. '
        '${kosten == null ? 'Danach' : 'Mit den Beträgen der Abrechnung'}: $ergebnis.';
  }

  @override
  Widget build(BuildContext context) {
    final stichtag = ref.watch(stichtagProvider);
    final einheit = _z.zeile.einheit;
    return Dialograhmen(
      titel: widget.bisher == null ? 'Abrechnung festhalten' : 'Abrechnung bearbeiten',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: widget.bisher == null || _speichert ? null : _loeschen,
      kinder: [
        const Dialoghinweis(
          'Trage ein, was auf der Jahresabrechnung steht. Die jüngste Abrechnung stellt den '
          'Zähler um: Das nächste Abrechnungsjahr beginnt am Tag nach dem Ende, mit dem '
          'Endstand als Stand bei Beginn.',
        ),
        Formularzeile(felder: [
          Zaehlerauswahl(
            key: ValueKey(_zaehlerId),
            zaehler: [for (final z in widget.zaehler) z.zeile],
            gewaehlt: _zaehlerId,
            onChanged: widget.bisher != null
                ? null
                : (id) => setState(() {
                      _zaehlerId = id;
                      _vorbelegen();
                    }),
          ),
        ]),
        Formularzeile(felder: [
          DatumFeld(
            controller: _von,
            bezeichnung: 'Zeitraum von',
            kalenderStart: stichtag,
            pflicht: true,
          ),
          DatumFeld(
            controller: _bis,
            bezeichnung: 'bis',
            kalenderStart: stichtag,
            pflicht: true,
            pruefen: (bis) {
              final von = datumAusFeld(ref, _von.text);
              return von != null && bis.isBefore(von) ? 'Das Ende liegt vor dem Beginn' : null;
            },
          ),
        ]),
        Formularzeile(felder: [
          Zahlenfeld(
            controller: _anfang,
            bezeichnung: 'Stand zu Beginn',
            einheit: einheit,
            pflicht: true,
          ),
          Zahlenfeld(
            controller: _ende,
            bezeichnung: 'Stand am Ende',
            einheit: einheit,
            pflicht: true,
          ),
        ]),
        Formularzeile(felder: [
          Zahlenfeld(
            controller: _kosten,
            bezeichnung: 'Kosten laut Abrechnung',
            einheit: '€',
            hilfe: 'leer: Es zählt die Rechnung der App',
          ),
          Zahlenfeld(
            controller: _abschlaege,
            bezeichnung: 'Gezahlte Abschläge',
            einheit: '€',
            hilfe: 'leer: laut Preisverlauf',
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _notiz,
            decoration: const InputDecoration(labelText: 'Notiz'),
          ),
        ]),
        ListenableBuilder(
          listenable: Listenable.merge([_von, _bis, _anfang, _ende, _kosten, _abschlaege]),
          builder: (context, _) {
            final text = _lautApp();
            return text.isEmpty ? const SizedBox.shrink() : Dialogfusstext(text);
          },
        ),
      ],
    );
  }
}
