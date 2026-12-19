import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/konten/kontostand.dart';
import '../design/tokens.dart';
import '../widgets/betragsfeld.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import 'konten_anbieter.dart';
import 'konto_dialog.dart';
import 'kontoimport_anbieter.dart';
import 'kontotexte.dart';

/// Dialog „Kontostand abgleichen“ bzw. mit [bisher] „Abgleich bearbeiten“:
/// der Stand laut Bank am Ende eines Tags, verglichen mit dem rechnerischen
/// Stand. Ohne Anfangsstand des Kontos lässt er sich nicht abgleichen und
/// führt zum Kontodialog. Schließt nach dem Speichern oder Löschen.
class AbgleichDialog extends ConsumerStatefulWidget {
  const AbgleichDialog({super.key, required this.kontoId, this.bisher});

  final int kontoId;

  /// Der Abgleich, der bearbeitet wird; `null` legt einen neuen an.
  final KontoabgleichZeile? bisher;

  @override
  ConsumerState<AbgleichDialog> createState() => _AbgleichDialogState();
}

class _AbgleichDialogState extends ConsumerState<AbgleichDialog> {
  final _formular = GlobalKey<FormState>();
  late final _datum = DatumController(
    art: Datumsart.vergangen,
    text: datumText(widget.bisher?.datum ?? ref.read(stichtagProvider)),
  );
  late final _stand = TextEditingController(
    text: switch (widget.bisher) {
      null => '',
      final bisher => zahlText(bisher.kontostand),
    },
  );
  late final _notiz = TextEditingController(text: widget.bisher?.notiz ?? '');

  /// Warum das Speichern oder Löschen nicht geklappt hat; steht rot über den
  /// Knöpfen.
  String? _fehler;

  @override
  void initState() {
    super.initState();
    // Kennzahlen, Bänder und die Sperre des Speicherns folgen der Eingabe.
    _datum.addListener(_neuZeichnen);
    _stand.addListener(_neuZeichnen);
  }

  @override
  void dispose() {
    _datum.removeListener(_neuZeichnen);
    _stand.removeListener(_neuZeichnen);
    _datum.dispose();
    _stand.dispose();
    _notiz.dispose();
    super.dispose();
  }

  void _neuZeichnen() {
    if (mounted) setState(() {});
  }

  DateTime? get _tag => switch (_datum.datum(ref)) {
        null => null,
        final d => nurDatum(d),
      };

  String? _datumPruefen(DateTime tag, Kontoanfang anfang, DateTime stichtag) {
    final d = nurDatum(tag);
    if (d.isAfter(nurDatum(stichtag))) return 'Spätestens heute, ${datumText(stichtag)}.';
    if (d.isBefore(plusTage(anfang.am, -1))) {
      return 'Frühestens der ${datumText(anfang.am)} – davor rechnet das Konto keinen Stand.';
    }
    return null;
  }

  /// Der Einlesevorgang des Kontos mit dem spätesten Stand laut Datei bis
  /// [tag]; bei gleichem Tag der spätere Vorgang.
  ImportlaufZeile? _laufMitBankstand(List<ImportlaufZeile> laeufe, DateTime tag) {
    ImportlaufZeile? ergebnis;
    for (final l in laeufe) {
      final am = l.bankstandAm;
      if (l.kontoId != widget.kontoId || l.bankstand == null || am == null) continue;
      if (nurDatum(am).isAfter(tag)) continue;
      final bisher = ergebnis?.bankstandAm;
      if (bisher == null ||
          nurDatum(am).isAfter(nurDatum(bisher)) ||
          (nurDatum(am) == nurDatum(bisher) && l.id > ergebnis!.id)) {
        ergebnis = l;
      }
    }
    return ergebnis;
  }

  void _uebernehmen(ImportlaufZeile lauf) {
    _datum.text = datumText(lauf.bankstandAm!);
    _stand.text = zahlText(lauf.bankstand!);
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    if (_fehler != null) setState(() => _fehler = null);
    final tag = _tag!;
    final stand = Betragsfeld.wert(_stand)!;
    final bisherId = widget.bisher?.id;
    final abgleiche = ref.read(kontoabgleicheProvider).value ?? const <KontoabgleichZeile>[];
    final belegt = abgleiche
        .where((a) => a.kontoId == widget.kontoId && nurDatum(a.datum) == tag && a.id != bisherId)
        .firstOrNull;
    if (belegt != null) {
      final ersetzen = await rueckfrage(
        context,
        titel: 'Abgleich ersetzen?',
        text: 'Am ${datumText(tag)} gibt es schon einen Abgleich (${euro(belegt.kontostand)}). '
            'Er wird durch den neuen ersetzt.',
        bestaetigen: 'Ersetzen',
      );
      if (!ersetzen || !mounted) return;
    }
    try {
      await ref.read(kontoabgleicheRepositoryProvider).speichern(
            kontoId: widget.kontoId,
            datum: tag,
            kontostand: stand,
            notiz: _notiz.text,
            bisherId: bisherId,
          );
    } catch (fehler) {
      if (mounted) {
        setState(() =>
            _fehler = 'Der Abgleich konnte nicht gespeichert werden. (${fehlerKurz(fehler)})');
      }
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    final bisher = widget.bisher!;
    final bestaetigt = await loeschenBestaetigen(
      context,
      'Abgleich löschen?',
      'Der Abgleich vom ${datumText(bisher.datum)} (laut Bank ${euro(bisher.kontostand)}) '
          'wird gelöscht.',
    );
    if (!bestaetigt || !mounted) return;
    if (_fehler != null) setState(() => _fehler = null);
    try {
      await ref.read(kontoabgleicheRepositoryProvider).loeschen(bisher.id);
    } catch (fehler) {
      if (mounted) {
        setState(() =>
            _fehler = 'Der Abgleich konnte nicht gelöscht werden. (${fehlerKurz(fehler)})');
      }
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// Schließt den Dialog und öffnet an seiner Stelle den Kontodialog.
  void _kontoBearbeiten(KontoZeile konto) {
    final navigator = Navigator.of(context);
    navigator.pop();
    unawaited(showDialog<void>(
      context: navigator.context,
      builder: (_) => KontoDialog(bisher: konto),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final stil = Theme.of(context).textTheme;
    final stichtag = ref.watch(stichtagProvider);
    final konto = ref
        .watch(kontenProvider)
        .value
        ?.where((k) => k.id == widget.kontoId)
        .firstOrNull;
    final titel = widget.bisher == null ? 'Kontostand abgleichen' : 'Abgleich bearbeiten';

    // Ohne Konto – solange die Konten laden oder wenn es gelöscht wurde – gibt
    // es nichts abzugleichen.
    if (konto == null) {
      return Dialograhmen(
        titel: titel,
        formular: _formular,
        onSpeichern: null,
        kinder: const [],
      );
    }

    final anfangsstand = konto.anfangsstand;
    final anfangsdatum = konto.anfangsstandAm;
    if (anfangsstand == null || anfangsdatum == null) {
      return Dialograhmen(
        titel: titel,
        formular: _formular,
        speichernText: 'Konto bearbeiten …',
        onSpeichern: () => _kontoBearbeiten(konto),
        // Ein gespeicherter Abgleich sperrt das Löschen des Kontos; er muss
        // sich deshalb auch ohne Anfangsstand löschen lassen.
        onLoeschen: widget.bisher == null ? null : _loeschen,
        kinder: [
          Dialoghinweis('Konto „${konto.name}“'),
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Text(
              'Trag zuerst einen Anfangsstand ein.',
              style: stil.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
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

    final Kontoanfang anfang = (stand: anfangsstand, am: nurDatum(anfangsdatum));
    final staende = ref.watch(kontostaendeProvider);
    final info = staende.value?[widget.kontoId];
    final laedt = ref.watch(kontostaendeLadenProvider);
    final import = ref.watch(kontoimportProvider);
    final laeufe = ref.watch(importlaeufeProvider).value ?? const <ImportlaufZeile>[];

    final tag = _tag;
    final stand = Betragsfeld.wert(_stand);
    final vortag = tag != null && tag == plusTage(anfang.am, -1);
    final rechnerisch = tag == null || stand == null || vortag || info == null
        ? null
        : kontostandAm(anfang, info.bewegungen, tag);
    final abweichung = rechnerisch == null ? null : centVon(stand!) - centVon(rechnerisch);
    final lauf = _laufMitBankstand(laeufe, tag ?? nurDatum(stichtag));
    final offene = tag == null || import.isLoading || import.hasError || !import.hasValue
        ? 0
        : offeneImportzeilen(import.requireValue, kontoId: konto.id, ab: anfang.am, bis: tag);
    final speichernGesperrt = vortag || laedt || !staende.hasValue;

    return Dialograhmen(
      titel: titel,
      formular: _formular,
      onSpeichern: speichernGesperrt ? null : _speichern,
      onLoeschen: widget.bisher == null ? null : _loeschen,
      kinder: [
        Dialoghinweis('Konto „${konto.name}“ · Gemeint ist der Stand am Ende des gewählten '
            'Tags, wie ihn der Kontoauszug zeigt.'),
        if (lauf != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Hinweisband(
              typ: StatusTyp.info,
              text: 'Laut Datei „${lauf.dateiname}“: ${euro(lauf.bankstand!)} am '
                  '${datumText(lauf.bankstandAm!)}.',
              aktion: 'Übernehmen',
              onAktion: () => _uebernehmen(lauf),
            ),
          ),
        // Fest benannt: Erscheinen die Bänder darüber und darunter im selben
        // Takt, behalten die Felder trotzdem ihren Zustand und den Fokus.
        Formularzeile(key: const ValueKey('abgleich-felder'), felder: [
          DatumFeld(
            controller: _datum,
            bezeichnung: 'Datum',
            kalenderStart: stichtag,
            pflicht: true,
            hilfe: vortag
                ? 'Der Anfangsstand gilt schon als Stand am '
                    '${datumText(plusTage(anfang.am, -1))}.'
                : null,
            hilfeZeilen: 2,
            pruefen: (d) => _datumPruefen(d, anfang, stichtag),
          ),
          Betragsfeld(
            controller: _stand,
            bezeichnung: 'Stand laut Bank',
            autofocus: widget.bisher == null,
            negativText: null,
          ),
        ]),
        Kennzahlzeile(
          bezeichnung: 'Rechnerischer Stand',
          wert: rechnerisch == null ? '–' : euro(rechnerisch),
        ),
        Kennzahlzeile(
          bezeichnung: 'Abweichung',
          wert: abweichung == null ? '–' : abweichungText(abweichung),
          wertFarbe: abweichung == null || abweichung == 0
              ? AppFarben.textPrimaer
              : AppFarben.statusWarnung,
        ),
        const SizedBox(height: Mass.abstand16),
        if (offene > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand16),
            child: Hinweisband(typ: StatusTyp.warnung, text: offeneImportzeilenText(offene)),
          ),
        Padding(
          key: const ValueKey('abgleich-notiz'),
          padding: const EdgeInsets.only(bottom: Mass.abstand20),
          child: TextFormField(
            controller: _notiz,
            decoration: const InputDecoration(labelText: 'Notiz'),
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
