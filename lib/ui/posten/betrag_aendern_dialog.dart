import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/posten_repository.dart';
import '../../domain/posten/betragsaenderung.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import 'posten_anbieter.dart';

/// Dialog „Betrag ändern“ (Figma: „Dialog · Betrag ändern“): gibt einem
/// wiederkehrenden Posten ab einem Monat einen neuen Betrag. Der bisherige
/// Eintrag endet am Tag davor, ein neuer mit dem neuen Betrag schließt an.
/// Schließt mit `true`, wenn der Betrag geändert wurde.
class BetragAendernDialog extends ConsumerStatefulWidget {
  const BetragAendernDialog({super.key, required this.posten, this.vorgabeBetrag, this.vorgabeAb});

  /// Der gespeicherte Posten.
  final Posten posten;

  /// Vorbelegung des neuen Betrags, etwa der zuletzt eingegangene.
  final double? vorgabeBetrag;

  /// Vorbelegung des Datums; ohne sie der Erste des Folgemonats.
  final DateTime? vorgabeAb;

  @override
  ConsumerState<BetragAendernDialog> createState() => _BetragAendernDialogState();
}

class _BetragAendernDialogState extends ConsumerState<BetragAendernDialog> {
  final _formular = GlobalKey<FormState>();
  late final _betrag = TextEditingController(
    text: widget.vorgabeBetrag == null ? '' : zahlText(widget.vorgabeBetrag!),
  );
  late final _ab = TextEditingController(
    text: datumText(widget.vorgabeAb ?? naechsterAenderungstag(ref.read(stichtagProvider))),
  );
  bool _speichert = false;

  @override
  void dispose() {
    _betrag.dispose();
    _ab.dispose();
    super.dispose();
  }

  String? _datumPruefen(DateTime tag) {
    final p = widget.posten;
    return switch (pruefeBetragsaenderung(beginn: p.beginn, ende: p.ende, ab: tag)) {
      null => null,
      Aenderungshindernis.nichtNachBeginn =>
        'Beginnt erst am ${datumText(p.beginn!)} – Betrag dort ändern',
      Aenderungshindernis.nachEnde => 'Endet schon am ${datumText(p.ende!)}',
    };
  }

  /// Zeigt, welcher Betrag bis wann und ab wann gilt.
  String _vorschau() {
    final betrag = zahlAusText(_betrag.text);
    final tag = datumAusFeld(ref, _ab.text);
    if (betrag == null || tag == null || _datumPruefen(tag) != null) {
      return 'Neuer Betrag und Datum ergeben, bis wann der bisherige Betrag zählt.';
    }
    final teile = teileZeitraum(ende: widget.posten.ende, ab: tag);
    return 'Bis ${datumText(teile.endeBisher)} gelten ${euro(widget.posten.betrag)}, '
        'ab ${datumText(teile.beginnNeu)} ${euro(betrag)}.';
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(postenRepositoryProvider).betragAendern(
          widget.posten,
          betrag: zahlAusText(_betrag.text)!,
          ab: datumAusFeld(ref, _ab.text)!,
        );
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.posten;
    return Dialograhmen(
      titel: 'Betrag ändern',
      formular: _formular,
      breite: 608,
      speichernText: 'Betrag ändern',
      onSpeichern: _speichert ? null : _speichern,
      kinder: [
        Dialoghinweis(
          '„${p.bezeichnung}“ bekommt ab dem Monat des Datums einen neuen Betrag. Der bisherige '
          'Eintrag endet am Tag davor und zählt für die Monate bis dahin weiter.',
        ),
        Formularzeile(felder: [
          TextFormField(
            controller: _betrag,
            autofocus: widget.vorgabeBetrag == null,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Neuer Betrag',
              suffixText: '€',
              helperText: 'bisher ${euro(p.betrag)} · ${p.intervall}',
            ),
            validator: (t) {
              final betrag = zahlAusText(t ?? '');
              if (betrag == null) return 'Betrag angeben, z. B. 120,00';
              if (betrag < 0) return 'Betrag darf nicht negativ sein';
              return betrag == p.betrag ? 'Das ist der bisherige Betrag' : null;
            },
          ),
          DatumFeld(
            controller: _ab,
            bezeichnung: 'Gültig ab',
            kalenderStart: ref.watch(stichtagProvider),
            pflicht: true,
            hilfe: 'gilt ab dem Monatsersten',
            pruefen: _datumPruefen,
          ),
        ]),
        ListenableBuilder(
          listenable: Listenable.merge([_betrag, _ab]),
          builder: (context, _) => Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Text(
              _vorschau(),
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: AppFarben.textSekundaer),
            ),
          ),
        ),
      ],
    );
  }
}
