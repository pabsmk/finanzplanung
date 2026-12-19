import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/konten_repository.dart';
import '../../data/kredite_repository.dart'
    show gezahltVonGemeinsam, gezahltVonPerson1, gezahltVonPerson2;
import '../../domain/konten/konten.dart';
import '../../domain/konten/kontostand.dart';
import '../design/tokens.dart';
import '../kredite/kredite_anbieter.dart';
import '../widgets/betragsfeld.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/status_chip.dart';
import 'konten_anbieter.dart';
import 'kontotexte.dart';

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Dialog „Konto anlegen“ bzw. mit [bisher] „Konto bearbeiten“: Name, Art,
/// Inhaber, Kennung, Anfangsstand mit Anfangsdatum, Notiz und ob das Konto
/// Hauptkonto ist. Schließt nach dem Speichern und gibt nichts zurück.
class KontoDialog extends ConsumerStatefulWidget {
  const KontoDialog({super.key, this.bisher, this.anfangsstandVorschlag});

  /// Das Konto, das bearbeitet wird; `null` legt ein neues an.
  final KontoZeile? bisher;

  /// Vorbelegung des Anfangsstands statt des gespeicherten, etwa wenn alle
  /// Abgleiche um denselben Betrag abweichen.
  final double? anfangsstandVorschlag;

  @override
  ConsumerState<KontoDialog> createState() => _KontoDialogState();
}

class _KontoDialogState extends ConsumerState<KontoDialog> {
  final _formular = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.bisher?.name ?? '');
  late final _kennung = TextEditingController(text: widget.bisher?.kennung ?? '');
  late final _notiz = TextEditingController(text: widget.bisher?.notiz ?? '');
  late final _stand = TextEditingController(text: _anfangsText());
  late final _datum = TextEditingController(
    text: switch (widget.bisher?.anfangsstandAm) {
      null => '',
      final am => datumText(am),
    },
  );
  late String _art = widget.bisher?.art ?? kontoartGirokonto;
  late String _inhaber = widget.bisher?.inhaber ?? gezahltVonGemeinsam;
  late bool _hauptkonto = widget.bisher?.hauptkonto ?? false;

  /// Das Formular wurde einmal geprüft: Ab dann prüft jede Änderung an
  /// Anfangsstand oder Anfangsdatum es neu, damit ein Fehler am anderen Feld
  /// verschwindet, sobald beide zusammenpassen.
  bool _geprueft = false;

  /// Ein Name, den laut Datenbank schon ein anderes Konto trägt – klein und
  /// ohne Leerzeichen am Rand.
  String? _vergeben;

  /// Warum das Speichern nicht geklappt hat; steht rot über den Knöpfen.
  String? _fehler;

  static const _fehltText = 'Fehlt – Anfangsstand und Anfangsdatum gehören zusammen.';

  @override
  void initState() {
    super.initState();
    _stand.addListener(_neuPruefen);
    _datum.addListener(_neuPruefen);
  }

  @override
  void dispose() {
    _stand.removeListener(_neuPruefen);
    _datum.removeListener(_neuPruefen);
    for (final c in [_name, _kennung, _notiz, _stand, _datum]) {
      c.dispose();
    }
    super.dispose();
  }

  String _anfangsText() {
    final wert = widget.anfangsstandVorschlag ?? widget.bisher?.anfangsstand;
    return wert == null ? '' : zahlText(wert);
  }

  void _neuPruefen() {
    if (!_geprueft) return;
    // Erst wenn auch die Felder selbst den neuen Text übernommen haben – sie
    // hören nach diesem Zuhörer auf denselben Controller.
    scheduleMicrotask(() {
      if (mounted) _formular.currentState?.validate();
    });
  }

  DateTime? get _anfangsdatum => datumAusFeld(ref, _datum.text);

  bool get _kreditkarte => _art == kontoartKreditkarte;

  String? _namePruefen(String? text) {
    final getrimmt = (text ?? '').trim();
    if (getrimmt.isEmpty) return 'Pflichtfeld';
    final klein = getrimmt.toLowerCase();
    final andere = ref.read(kontenProvider).value ?? const <KontoZeile>[];
    final schonDa =
        andere.any((k) => k.id != widget.bisher?.id && k.name.trim().toLowerCase() == klein);
    if (schonDa || klein == _vergeben) return 'Ein Konto mit diesem Namen gibt es schon.';
    return null;
  }

  String? _datumPruefen(DateTime tag) {
    final geschlossen = widget.bisher?.geschlossenAm;
    if (geschlossen != null && nurDatum(tag).isAfter(nurDatum(geschlossen))) {
      return 'Spätestens der ${datumText(geschlossen)} – an dem Tag wurde das Konto geschlossen.';
    }
    final spaetestens = plusTage(nurDatum(ref.read(stichtagProvider)), 1);
    if (nurDatum(tag).isAfter(spaetestens)) {
      return 'Spätestens der ${datumText(spaetestens)} – der Stand gilt zu Beginn dieses Tags.';
    }
    return null;
  }

  /// Der Hilfetext unter „Anfangsstand“: welcher Stand gemeint ist.
  String _standHilfe() {
    if (_kreditkarte) {
      return 'Offener Betrag am Ende des Vortags mit Minus – auch Umsätze, die noch nicht '
          'abgerechnet sind.';
    }
    final am = _anfangsdatum;
    return am == null
        ? 'Stand laut Kontoauszug am Ende des Tags vor dem Anfangsdatum.'
        : 'Stand laut Kontoauszug am Ende des Vortags, hier am ${datumText(plusTage(am, -1))}.';
  }

  /// Die Bänder unter der Zeile „Anfangsstand | Anfangsdatum“; sie folgen der
  /// Eingabe.
  List<String> _anfangsbaender(Kontostandinfo? info) {
    final stand = Betragsfeld.wert(_stand);
    final am = _anfangsdatum;
    return [
      if (_kreditkarte && stand != null && centVon(stand) > 0)
        'Bei einer Kreditkarte ist der Stand meist negativ. Stimmt das Vorzeichen?',
      if (_kreditkarte && stand != null && centVon(stand) == 0)
        'Mit 0 fehlt der offene Betrag vom Vortag; jeder Abgleich weicht dann um ihn ab.',
      if (_folge(info, stand, am) case final folge?) anfangsstandFolgeText(folge),
    ];
  }

  /// Was die Änderung des gespeicherten Anfangsstands bewirkt; `null` ohne
  /// gespeicherten Anfang, ohne lesbare Eingabe oder ohne Änderung.
  Anfangsstandfolge? _folge(Kontostandinfo? info, double? stand, DateTime? am) {
    final alt = info?.anfang;
    if (info == null || alt == null || stand == null || am == null) return null;
    return anfangsstandFolge(
      alt: alt,
      neu: (stand: stand, am: nurDatum(am)),
      bewegungen: info.bewegungen,
      abgleiche: info.abgleiche,
      stichtag: ref.read(stichtagProvider),
    );
  }

  Future<void> _speichern() async {
    _geprueft = true;
    if (!_formular.currentState!.validate()) return;
    if (_fehler != null) setState(() => _fehler = null);
    final bisher = widget.bisher;
    final repository = ref.read(kontenRepositoryProvider);
    final stand = Betragsfeld.wert(_stand);
    final am = stand == null ? null : _anfangsdatum;
    try {
      if (bisher == null) {
        await repository.anlegen(
          name: _name.text,
          art: _art,
          inhaber: _inhaber,
          anfangsstand: stand,
          anfangsstandAm: am,
          kennung: _kennung.text,
          notiz: _notiz.text,
          alsHauptkonto: _hauptkonto,
        );
      } else {
        await repository.aendern(
          bisher.id,
          name: _name.text,
          art: _art,
          inhaber: _inhaber,
          anfangsstand: stand,
          anfangsstandAm: am,
          kennung: _kennung.text,
          notiz: _notiz.text,
          alsHauptkonto: _hauptkonto && bisher.geschlossenAm == null,
        );
      }
    } on KontonameVergeben catch (fehler) {
      if (!mounted) return;
      setState(() => _vergeben = fehler.name.trim().toLowerCase());
      _formular.currentState!.validate();
      return;
    } catch (fehler) {
      if (mounted) {
        setState(
            () => _fehler = 'Das Konto konnte nicht gespeichert werden. (${fehlerKurz(fehler)})');
      }
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final stil = Theme.of(context).textTheme;
    final bisher = widget.bisher;
    final personen = ref.watch(personennamenProvider);
    final stichtag = ref.watch(stichtagProvider);
    final info = bisher == null ? null : ref.watch(kontostaendeProvider).value?[bisher.id];
    final umstellung =
        bisher == null ? null : ref.watch(bestandskontoProvider).value?.id == bisher.id;

    final geschlossen = bisher?.geschlossenAm;
    final oben = <String>[
      if (bisher != null && umstellung == true)
        bisher.anfangsstand != null && bisher.anfangsstandAm != null
            ? 'Bei „${bisher.name}“ stehen die Buchungen und Zahlungen aus der Zeit vor den '
                'Konten.'
            : umstellungskontoText(bisher.name),
      if (geschlossen != null)
        'Geschlossen am ${datumText(geschlossen)}. Über das Menü der Liste kannst du es wieder '
            'öffnen.',
      if (info?.anfang case final anfang? when info!.davor > 0) davorText(info.davor, anfang.am),
    ];

    // Ein gespeicherter Wert, den die Auswahl nicht anbietet, bleibt wählbar.
    final arten = [...kontoarten, if (!kontoarten.contains(_art)) _art];
    const feste = [gezahltVonGemeinsam, gezahltVonPerson1, gezahltVonPerson2];
    final inhaber = [...feste, if (!feste.contains(_inhaber)) _inhaber];

    final String kaestchenText;
    final ValueChanged<bool?>? onKaestchen;
    if (bisher?.hauptkonto ?? false) {
      kaestchenText = 'Vorgabe in neuen Buchungen und Zahlungen. Um zu wechseln, mach ein '
          'anderes Konto zum Hauptkonto.';
      onKaestchen = null;
    } else if (geschlossen != null) {
      kaestchenText = 'Ein geschlossenes Konto kann nicht Hauptkonto sein.';
      onKaestchen = null;
    } else {
      kaestchenText = 'Vorgabe in neuen Buchungen und Zahlungen';
      onKaestchen = (wert) => setState(() => _hauptkonto = wert ?? false);
    }

    return Dialograhmen(
      titel: bisher == null ? 'Konto anlegen' : 'Konto bearbeiten',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichern,
      kinder: [
        if (oben.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: _Baender(oben),
          ),
        Formularzeile(felder: [
          TextFormField(
            controller: _name,
            autofocus: bisher == null,
            decoration: const InputDecoration(labelText: 'Name'),
            validator: _namePruefen,
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _art,
            decoration: const InputDecoration(labelText: 'Art'),
            items: [
              for (final a in arten)
                DropdownMenuItem(value: a, child: Text(a, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (a) => setState(() => _art = a ?? _art),
          ),
        ]),
        Formularzeile(felder: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _inhaber,
            decoration: const InputDecoration(labelText: 'Inhaber'),
            items: [
              for (final i in inhaber)
                DropdownMenuItem(
                  value: i,
                  child: Text(inhaberAnzeige(i, personen), overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (i) => setState(() => _inhaber = i ?? _inhaber),
          ),
          TextFormField(
            controller: _kennung,
            decoration: const InputDecoration(
              labelText: 'Kennung',
              helperText: 'Die letzten Stellen der IBAN – daran erkennt der Kontoimport die Datei.',
              helperMaxLines: 2,
            ),
          ),
        ]),
        ListenableBuilder(
          // Hilfetext, Prüfung und Bänder hängen an beiden Feldern.
          listenable: Listenable.merge([_stand, _datum]),
          builder: (context, _) {
            final baender = _anfangsbaender(info);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Formularzeile(felder: [
                  Betragsfeld(
                    controller: _stand,
                    bezeichnung: 'Anfangsstand',
                    hilfe: _standHilfe(),
                    hilfeZeilen: 3,
                    negativText: null,
                    leerPruefen: () => _datum.text.trim().isEmpty ? null : _fehltText,
                  ),
                  DatumFeld(
                    controller: _datum,
                    bezeichnung: 'Anfangsdatum',
                    kalenderStart: stichtag,
                    pruefen: _datumPruefen,
                    leerPruefen: () => _stand.text.trim().isEmpty ? null : _fehltText,
                  ),
                ]),
                if (baender.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Mass.abstand20),
                    child: _Baender(baender),
                  ),
              ],
            );
          },
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: Mass.abstand12),
          child: TextFormField(
            controller: _notiz,
            decoration: const InputDecoration(labelText: 'Notiz'),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: Mass.abstand20),
          child: CheckboxListTile(
            value: geschlossen != null ? false : _hauptkonto,
            onChanged: onKaestchen,
            title: const Text('Hauptkonto'),
            subtitle: Text(
              kaestchenText,
              style: stil.bodySmall?.copyWith(color: AppFarben.textSekundaer),
            ),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            dense: true,
          ),
        ),
        if (_fehler case final fehler?)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Text(fehler, style: stil.bodySmall?.copyWith(color: AppFarben.statusKritisch)),
          ),
      ],
    );
  }
}

/// Info-Bänder untereinander mit 8 px Abstand.
class _Baender extends StatelessWidget {
  const _Baender(this.texte);

  final List<String> texte;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, text) in texte.indexed) ...[
            if (i > 0) const SizedBox(height: Mass.abstand8),
            Hinweisband(typ: StatusTyp.info, text: text),
          ],
        ],
      );
}
