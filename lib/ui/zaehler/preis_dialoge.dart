import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/zaehler_repository.dart';
import '../../domain/zaehler/medien.dart';
import '../../domain/zaehler/preise.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/rueckfrage.dart';
import 'zaehler_anbieter.dart';
import 'zaehler_hilfen.dart';

/// Eine Zeile „Preisbestandteil“ im Dialog.
class _Teil {
  _Teil({String bezeichnung = '', required this.art, String betrag = ''})
      : bezeichnung = TextEditingController(text: bezeichnung),
        betrag = TextEditingController(text: betrag);

  final TextEditingController bezeichnung;
  final TextEditingController betrag;
  Preisart art;

  void dispose() {
    bezeichnung.dispose();
    betrag.dispose();
  }
}

/// Dialog für einen Preisstand: was ab einem Tag gilt – Anbieter, Tarif,
/// Preisbestandteile und Abschlag (Figma: „Dialog · Preisstand bearbeiten“).
class PreisstandDialog extends ConsumerStatefulWidget {
  const PreisstandDialog({
    super.key,
    required this.zaehler,
    this.bisher,
    this.vorgabeZaehlerId,
  });

  /// Die Zähler und Vorräte zur Auswahl; mindestens einer.
  final List<ZaehlerMitStand> zaehler;

  /// Der zu bearbeitende Preisstand; `null` legt einen neuen an.
  final PreisstandMitZeile? bisher;

  /// Zähler, der bei einem neuen Preisstand vorgewählt ist.
  final int? vorgabeZaehlerId;

  @override
  ConsumerState<PreisstandDialog> createState() => _PreisstandDialogState();
}

class _PreisstandDialogState extends ConsumerState<PreisstandDialog> {
  final _formular = GlobalKey<FormState>();
  late int _zaehlerId =
      widget.bisher?.zeile.zaehlerId ?? widget.vorgabeZaehlerId ?? widget.zaehler.first.zeile.id;
  final _ab = TextEditingController();
  final _garantie = TextEditingController();
  final _anbieter = TextEditingController();
  final _tarif = TextEditingController();
  final _abschlag = TextEditingController();
  final _faktor = TextEditingController();
  final _notiz = TextEditingController();
  final _teile = <_Teil>[];
  bool _vorhanden = false;
  bool _speichert = false;

  ZaehlerMitStand get _z => widget.zaehler.firstWhere((z) => z.zeile.id == _zaehlerId);

  /// Ob Preise je Einheit in Cent eingegeben werden.
  bool get _cent => _z.zeile.preisInCent && !_z.zeile.istVorrat;

  @override
  void initState() {
    super.initState();
    _vorbelegen();
  }

  @override
  void dispose() {
    for (final c in [_ab, _garantie, _anbieter, _tarif, _abschlag, _faktor, _notiz]) {
      c.dispose();
    }
    for (final t in _teile) {
      t.dispose();
    }
    super.dispose();
  }

  String _betragFuerFeld(Preisbestandteil teil) =>
      zahlGenau(teil.art == Preisart.jeEinheit && _cent ? teil.betrag * 100 : teil.betrag);

  /// Füllt die Felder: beim Bearbeiten mit dem Preisstand, sonst mit dem
  /// neuesten des Zählers – meist ändert sich nur ein Preis – und beim ersten
  /// Preisstand mit dem, was für das Medium üblich ist.
  void _vorbelegen() {
    final z = _z;
    final vorlage = widget.bisher?.stand ?? z.preisstaende.lastOrNull?.stand;
    for (final t in _teile) {
      t.dispose();
    }
    _teile.clear();
    final DateTime ab;
    if (vorlage != null) {
      ab = widget.bisher?.stand.gueltigAb ?? ref.read(stichtagProvider);
      _anbieter.text = vorlage.anbieter;
      _tarif.text = vorlage.tarif;
      _abschlag.text = vorlage.abschlagMonat == 0 ? '' : zahlGenau(vorlage.abschlagMonat);
      _faktor.text = zahlGenau(vorlage.faktor);
      for (final teil in vorlage.bestandteile) {
        // Den Preis je Einheit bestimmen bei einem Vorrat die Lieferungen.
        if (z.zeile.istVorrat && teil.art == Preisart.jeEinheit) continue;
        _teile.add(_Teil(
          bezeichnung: teil.bezeichnung,
          art: teil.art,
          betrag: _betragFuerFeld(teil),
        ));
      }
    } else {
      // Der erste Preisstand gilt auch für alle Tage davor.
      ab = z.zeile.abrechnungsbeginn ?? ref.read(stichtagProvider);
      final vorgabe = vorgabeFuer(z.zeile.medium);
      _anbieter.clear();
      _tarif.clear();
      _abschlag.clear();
      _faktor.text = zahlGenau(z.rechnetUm ? vorgabe.faktor : 1);
      if (!z.zeile.istVorrat) {
        for (final (bezeichnung, art) in vorgabe.bestandteile) {
          _teile.add(_Teil(bezeichnung: bezeichnung, art: art));
        }
      }
    }
    _ab.text = datumText(ab);
    final garantie = widget.bisher?.stand.preisgarantieBis;
    _garantie.text = garantie == null ? '' : datumText(garantie);
    _notiz.text = widget.bisher?.stand.notiz ?? '';
  }

  /// Der Preisstand aus den Feldern; `null`, solange etwas fehlt.
  Preisstand? _lesen() {
    final ab = datumAusFeld(ref, _ab.text);
    if (ab == null) return null;
    final bestandteile = <Preisbestandteil>[];
    for (final t in _teile) {
      final betrag = zahlAusText(t.betrag.text);
      if (betrag == null) return null;
      bestandteile.add(Preisbestandteil(
        bezeichnung: t.bezeichnung.text.trim(),
        art: t.art,
        betrag: t.art == Preisart.jeEinheit && _cent ? betrag / 100 : betrag,
      ));
    }
    final z = _z;
    return Preisstand(
      gueltigAb: ab,
      bestandteile: bestandteile,
      abschlagMonat: z.zeile.istVorrat ? 0 : zahlAusText(_abschlag.text) ?? 0,
      faktor: z.rechnetUm ? zahlAusText(_faktor.text) ?? 1 : 1,
      anbieter: _anbieter.text.trim(),
      tarif: _tarif.text.trim(),
      preisgarantieBis: datumAusFeld(ref, _garantie.text),
      notiz: _notiz.text.trim(),
    );
  }

  Future<void> _speichern() async {
    _vorhanden = false;
    if (!_formular.currentState!.validate()) return;
    final stand = _lesen();
    if (stand == null) return;
    setState(() => _speichert = true);
    try {
      await ref.read(zaehlerRepositoryProvider).speicherePreisstand(
            zaehlerId: _zaehlerId,
            stand: stand,
            id: widget.bisher?.zeile.id,
          );
      if (mounted) Navigator.of(context).pop();
    } on PreisstandVorhanden {
      if (!mounted) return;
      setState(() {
        _vorhanden = true;
        _speichert = false;
      });
      _formular.currentState!.validate();
    }
  }

  Future<void> _loeschen() async {
    final p = widget.bisher!;
    final ja = await loeschenBestaetigen(
      context,
      'Preisstand löschen?',
      'Der Preisstand ab ${datumText(p.stand.gueltigAb)} wird gelöscht. Für seine Zeit gilt '
          'dann der Preisstand davor – oder, wenn es keinen gibt, der nächste.',
    );
    if (!ja) return;
    await ref.read(zaehlerRepositoryProvider).loeschePreisstand(p.zeile.id);
    if (mounted) Navigator.of(context).pop();
  }

  /// Was die Eingaben bedeuten – und was sich gegenüber bisher ändert.
  String _zusammenfassung() {
    final neu = _lesen();
    if (neu == null) return '';
    final z = _z;
    final saetze = <String>[];
    if (z.zeile.istVorrat) {
      saetze.add('Feste Kosten: ${euro(neu.grundpreisJahr)} im Jahr.');
    } else {
      final jeEinheit = preisJeEinheit(neu.arbeitspreis, inCent: _cent, einheit: z.zeile.einheit);
      saetze.add('Entspricht $jeEinheit und ${euro(neu.grundpreisJahr)} Grundpreis im Jahr.');
    }
    // Verglichen wird mit dem, was bis zu diesem Tag gilt.
    final davor = z.preise.staende
        .where((s) => s.gueltigAb.isBefore(neu.gueltigAb) && s != widget.bisher?.stand)
        .lastOrNull;
    if (davor != null) {
      final mehr = vergleichePreise(
        davor,
        neu,
        jahresverbrauch: z.stand.prognoseJahresverbrauch,
      ).mehrkostenJahr;
      if (mehr != null && mehr.abs() >= 0.5) {
        saetze.add(
          'Beim hochgerechneten Verbrauch rund ${euroGanz(mehr.abs())} '
          '${mehr > 0 ? 'mehr' : 'weniger'} im Jahr als bisher.',
        );
      }
    }
    return saetze.join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final z = _z;
    final istVorrat = z.zeile.istVorrat;
    final stichtag = ref.watch(stichtagProvider);
    final einheit = z.abrechnungseinheit;
    final arten = [if (!istVorrat) Preisart.jeEinheit, Preisart.jeMonat, Preisart.jeJahr];
    String artText(Preisart art) => switch (art) {
          Preisart.jeEinheit => einheit.isEmpty ? 'je Einheit' : 'je $einheit',
          Preisart.jeMonat => 'pro Monat',
          Preisart.jeJahr => 'pro Jahr',
        };

    return Dialograhmen(
      titel: widget.bisher == null ? 'Neuer Preisstand' : 'Preisstand bearbeiten',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: widget.bisher == null || _speichert ? null : _loeschen,
      kinder: [
        Dialoghinweis(
          istVorrat
              ? 'Der Preis je Einheit ergibt sich bei einem Vorrat aus den Lieferungen. Hier '
                  'stehen feste Kosten, z. B. Tankmiete oder Wartung – ab dem Datum, bis der '
                  'nächste Preisstand beginnt.'
              : 'Ein Preisstand gilt ab seinem Datum, bis der nächste beginnt. Die früheren '
                  'bleiben stehen – so lässt sich nachlesen, wann welcher Preis galt.',
        ),
        Formularzeile(felder: [
          Zaehlerauswahl(
            // Der Schlüssel hält die Auswahl fest, wenn sich die Liste ändert.
            key: ValueKey(_zaehlerId),
            zaehler: [for (final z in widget.zaehler) z.zeile],
            gewaehlt: _zaehlerId,
            bezeichnung: 'Zähler oder Vorrat',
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
            controller: _ab,
            bezeichnung: 'Gültig ab',
            kalenderStart: stichtag,
            pflicht: true,
            pruefen: (_) => _vorhanden ? 'Für diesen Tag gibt es schon einen Preisstand' : null,
          ),
          DatumFeld(
            controller: _garantie,
            bezeichnung: 'Preisgarantie bis',
            kalenderStart: stichtag,
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _anbieter,
            decoration: const InputDecoration(labelText: 'Anbieter'),
          ),
          TextFormField(
            controller: _tarif,
            decoration: const InputDecoration(labelText: 'Tarif'),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.only(bottom: Mass.abstand12),
          child: Text(
            istVorrat ? 'Feste Kosten' : 'Preisbestandteile',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(color: AppFarben.textPrimaer),
          ),
        ),
        for (final teil in _teile)
          Padding(
            key: ObjectKey(teil),
            padding: const EdgeInsets.only(bottom: Mass.abstand12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: TextFormField(
                    controller: teil.bezeichnung,
                    decoration: const InputDecoration(labelText: 'Bezeichnung'),
                    validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
                  ),
                ),
                const SizedBox(width: Mass.abstand12),
                Expanded(
                  flex: 4,
                  child: DropdownButtonFormField<Preisart>(
                    isExpanded: true,
                    icon: auswahlpfeil,
                    initialValue: teil.art,
                    decoration: const InputDecoration(labelText: 'Berechnung'),
                    items: [
                      for (final art in arten)
                        DropdownMenuItem(value: art, child: Text(artText(art))),
                    ],
                    onChanged: (art) => setState(() => teil.art = art ?? teil.art),
                  ),
                ),
                const SizedBox(width: Mass.abstand12),
                Expanded(
                  flex: 4,
                  child: Zahlenfeld(
                    controller: teil.betrag,
                    bezeichnung: 'Betrag',
                    einheit: teil.art == Preisart.jeEinheit && _cent ? 'ct' : '€',
                    pflicht: true,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: Mass.abstand4),
                  child: IconButton(
                    tooltip: 'Bestandteil entfernen',
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => setState(() {
                      _teile.remove(teil);
                      teil.dispose();
                    }),
                  ),
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => _teile.add(_Teil(art: arten.first))),
            icon: const Icon(Icons.add, size: 18),
            label: Text(istVorrat ? 'Kosten hinzufügen' : 'Bestandteil hinzufügen'),
          ),
        ),
        const SizedBox(height: Mass.abstand16),
        if (!istVorrat)
          Formularzeile(felder: [
            Zahlenfeld(controller: _abschlag, bezeichnung: 'Abschlag pro Monat', einheit: '€'),
            if (z.rechnetUm)
              Zahlenfeld(
                controller: _faktor,
                bezeichnung: 'Umrechnung: $einheit je ${z.zeile.einheit}',
                pflicht: true,
                hilfe: 'steht auf der Abrechnung (Gas: Zustandszahl × Brennwert)',
              )
            else
              const SizedBox.shrink(),
          ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _notiz,
            decoration: const InputDecoration(labelText: 'Notiz'),
          ),
        ]),
        ListenableBuilder(
          listenable: Listenable.merge([
            _ab, _abschlag, _faktor,
            for (final t in _teile) t.betrag,
          ]),
          builder: (context, _) {
            final text = _zusammenfassung();
            return text.isEmpty ? const SizedBox.shrink() : Dialogfusstext(text);
          },
        ),
      ],
    );
  }
}

/// Dialog für einen Bonus oder eine Gutschrift (Figma: „Dialog · Gutschrift
/// erfassen“).
class GutschriftDialog extends ConsumerStatefulWidget {
  const GutschriftDialog({super.key, required this.zaehler, this.bisher, this.vorgabeZaehlerId});

  /// Die Zähler und Vorräte zur Auswahl; mindestens einer.
  final List<ZaehlerZeile> zaehler;

  /// Die zu bearbeitende Gutschrift; `null` erfasst eine neue.
  final GutschriftZeile? bisher;
  final int? vorgabeZaehlerId;

  @override
  ConsumerState<GutschriftDialog> createState() => _GutschriftDialogState();
}

class _GutschriftDialogState extends ConsumerState<GutschriftDialog> {
  final _formular = GlobalKey<FormState>();
  late int _zaehlerId =
      widget.bisher?.zaehlerId ?? widget.vorgabeZaehlerId ?? widget.zaehler.first.id;
  late final _datum = DatumController(
    art: Datumsart.vergangen,
    text: datumText(widget.bisher?.datum ?? ref.read(stichtagProvider)),
  );
  late final _betrag = TextEditingController(text: zahlFuerFeld(widget.bisher?.betrag));
  late final _bezeichnung = TextEditingController(text: widget.bisher?.bezeichnung);
  bool _speichert = false;

  @override
  void dispose() {
    for (final c in [_datum, _betrag, _bezeichnung]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(zaehlerRepositoryProvider).speichereGutschrift(
          zaehlerId: _zaehlerId,
          datum: _datum.datum(ref)!,
          bezeichnung: _bezeichnung.text.trim(),
          betrag: zahlAusText(_betrag.text)!,
          id: widget.bisher?.id,
        );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    final bisher = widget.bisher!;
    final ja = await loeschenBestaetigen(
      context,
      'Gutschrift löschen?',
      '„${bisher.bezeichnung}“ vom ${datumText(bisher.datum)} über ${euro(bisher.betrag)} wird '
          'gelöscht.',
    );
    if (!ja || !mounted) return;
    await ref.read(zaehlerRepositoryProvider).loescheGutschrift(bisher.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Dialograhmen(
      titel: widget.bisher == null ? 'Gutschrift erfassen' : 'Gutschrift bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: widget.bisher == null || _speichert ? null : _loeschen,
      kinder: [
        const Dialoghinweis(
          'Ein Neukundenbonus, Sofortbonus oder eine Gutschrift mindert die Kosten des '
          'Abrechnungsjahres, in das das Datum fällt.',
        ),
        Formularzeile(felder: [
          Zaehlerauswahl(
            zaehler: widget.zaehler,
            gewaehlt: _zaehlerId,
            bezeichnung: 'Zähler oder Vorrat',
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
            controller: _betrag,
            bezeichnung: 'Betrag',
            einheit: '€',
            pflicht: true,
            autofocus: widget.bisher == null,
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _bezeichnung,
            decoration: const InputDecoration(labelText: 'Bezeichnung'),
            validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
          ),
        ]),
      ],
    );
  }
}
