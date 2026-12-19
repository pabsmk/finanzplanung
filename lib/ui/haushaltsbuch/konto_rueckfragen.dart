import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/konten_repository.dart';
import '../../domain/konten/konten.dart';
import '../../domain/konten/kontostand.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/hinweisband.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import 'konten_anbieter.dart';
import 'kontotexte.dart';

/// „Löschen …“ an einem Konto: Steht noch etwas darauf, sagt „Löschen nicht
/// möglich“, was; sonst fragt „Konto löschen?“ nach und löscht.
Future<void> kontoLoeschen(BuildContext context, WidgetRef ref, KontoZeile konto) async {
  final repository = ref.read(kontenRepositoryProvider);
  // Die Liste wartet nicht auf das Ergebnis; ein Fehler kommt deshalb als
  // Meldung, statt unbemerkt zu bleiben.
  void melde(Object fehler) {
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      content: Text('Das Konto konnte nicht gelöscht werden. (${fehlerKurz(fehler)})'),
    ));
  }

  final Kontoverweise verweise;
  try {
    verweise = await repository.verweise(konto.id);
  } catch (fehler) {
    melde(fehler);
    return;
  }
  if (!context.mounted) return;
  if (verweise.gesperrt) {
    await _loeschenNichtMoeglich(context, ref, konto, verweise);
    return;
  }
  final bestaetigt =
      await loeschenBestaetigen(context, 'Konto löschen?', loeschenText(konto, verweise));
  if (!bestaetigt) return;
  try {
    await repository.loeschen(konto.id);
  } on KontoGesperrt catch (gesperrt) {
    // Inzwischen steht doch etwas darauf.
    if (context.mounted) await _loeschenNichtMoeglich(context, ref, konto, gesperrt.verweise);
  } catch (fehler) {
    melde(fehler);
  }
}

Future<void> _loeschenNichtMoeglich(
  BuildContext context,
  WidgetRef ref,
  KontoZeile konto,
  Kontoverweise verweise,
) async {
  // Das Hauptkonto lässt sich nicht schließen, ein geschlossenes nicht noch einmal.
  final schliessbar = !verweise.hauptkonto && konto.geschlossenAm == null;
  final schliessen = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Löschen nicht möglich'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: rueckfrageTextbreite),
        child: Text(loeschsperreText(konto, verweise)),
      ),
      actions: [
        if (schliessbar)
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Schließen …'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('OK'),
        ),
      ],
    ),
  );
  if (schliessen == true && context.mounted) await kontoSchliessen(context, ref, konto);
}

/// „Schließen …“ an einem Konto: fragt nach dem Tag der Schließung und
/// schließt es.
Future<void> kontoSchliessen(BuildContext context, WidgetRef ref, KontoZeile konto) =>
    showDialog<void>(context: context, builder: (_) => _SchliessenDialog(konto));

/// „Wieder öffnen“ wirkt sofort, ohne Rückfrage.
Future<void> kontoWiederOeffnen(WidgetRef ref, KontoZeile konto) =>
    ref.read(kontenRepositoryProvider).wiederOeffnen(konto.id);

/// Der vorgeschlagene Tag für „Geschlossen am“: der Stichtag, bei einer Kreditkarte der
/// Tag ihres letzten Eingangs vom Anfangsdatum bis zum Stichtag – danach
/// kommt meist nichts mehr.
DateTime _vorgabe(KontoZeile konto, List<Kontobewegung> bewegungen, DateTime stichtag) {
  final heute = nurDatum(stichtag);
  if (konto.art != kontoartKreditkarte) return heute;
  final anfang = konto.anfangsstandAm;
  DateTime? letzter;
  for (final b in bewegungen) {
    final tag = nurDatum(b.datum);
    if (centVon(b.betrag) <= 0 || tag.isAfter(heute)) continue;
    if (anfang != null && tag.isBefore(nurDatum(anfang))) continue;
    if (letzter == null || tag.isAfter(letzter)) letzter = tag;
  }
  return letzter ?? heute;
}

/// Rückfrage „Konto schließen?“ mit dem Tag der Schließung; gebaut wie
/// [rueckfrage], nur mit einem Feld.
class _SchliessenDialog extends ConsumerStatefulWidget {
  const _SchliessenDialog(this.konto);

  final KontoZeile konto;

  @override
  ConsumerState<_SchliessenDialog> createState() => _SchliessenDialogState();
}

class _SchliessenDialogState extends ConsumerState<_SchliessenDialog> {
  final _formular = GlobalKey<FormState>();
  late final _datum = DatumController(
    art: Datumsart.vergangen,
    text: datumText(_vorgabe(
      widget.konto,
      ref.read(kontostaendeProvider).value?[widget.konto.id]?.bewegungen ?? const [],
      ref.read(stichtagProvider),
    )),
  );
  bool _laeuft = false;
  String? _fehler;

  @override
  void dispose() {
    _datum.dispose();
    super.dispose();
  }

  String? _pruefen(DateTime tag, DateTime stichtag) {
    final anfang = widget.konto.anfangsstandAm;
    final d = nurDatum(tag);
    if (anfang != null && d.isBefore(nurDatum(anfang))) {
      return 'Frühestens der ${datumText(anfang)} – das ist das Anfangsdatum des Kontos.';
    }
    if (d.isAfter(nurDatum(stichtag))) return 'Spätestens heute, ${datumText(stichtag)}.';
    return null;
  }

  Future<void> _schliessen() async {
    if (_laeuft || !_formular.currentState!.validate()) return;
    final tag = _datum.datum(ref)!;
    setState(() {
      _laeuft = true;
      _fehler = null;
    });
    try {
      await ref.read(kontenRepositoryProvider).schliessen(widget.konto.id, tag);
    } catch (fehler) {
      if (mounted) {
        setState(() {
          _laeuft = false;
          _fehler = 'Das Konto konnte nicht geschlossen werden. (${fehlerKurz(fehler)})';
        });
      }
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final stil = Theme.of(context).textTheme;
    final konto = widget.konto;
    final stichtag = ref.watch(stichtagProvider);
    final info = ref.watch(kontostaendeProvider).value?[konto.id];
    return ListenableBuilder(
      listenable: _datum,
      builder: (context, _) {
        final tag = _datum.datum(ref);
        final stand = tag == null || info == null
            ? null
            : kontostandAm(info.anfang, info.bewegungen, tag);
        return AlertDialog(
          title: const Text('Konto schließen?'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: rueckfrageTextbreite),
            child: Form(
              key: _formular,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('„${konto.name}“ ist danach nirgends mehr Vorgabe und steht gedämpft in '
                      'der Liste. Buchungen bis zum Schließtag kannst du ihm weiter zuordnen.'),
                  const SizedBox(height: Mass.abstand16),
                  DatumFeld(
                    controller: _datum,
                    bezeichnung: 'Geschlossen am',
                    kalenderStart: stichtag,
                    pflicht: true,
                    pruefen: (d) => _pruefen(d, stichtag),
                  ),
                  if (tag != null && stand != null && centVon(stand) != 0) ...[
                    const SizedBox(height: Mass.abstand16),
                    Hinweisband(typ: StatusTyp.warnung, text: schliessenWarnung(tag, stand)),
                  ],
                  if (_fehler case final fehler?) ...[
                    const SizedBox(height: Mass.abstand16),
                    Text(
                      fehler,
                      style: stil.bodySmall?.copyWith(color: AppFarben.statusKritisch),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: _laeuft ? null : () => Navigator.of(context).pop(),
              child: const Text('Abbrechen'),
            ),
            TextButton(
              onPressed: _laeuft ? null : _schliessen,
              child: const Text('Schließen'),
            ),
          ],
        );
      },
    );
  }
}
