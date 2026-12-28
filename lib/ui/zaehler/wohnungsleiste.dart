import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../domain/nebenkosten/quote.dart';
import '../../domain/nebenkosten/wohnung.dart';
import '../design/tokens.dart';
import '../termine/titelhinweis.dart';
import '../widgets/hinweisband.dart';
import '../widgets/ohne_tastenwiederholung.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import 'nebenkosten_dialoge.dart' show nichtGespeichert;
import 'wohnung_dialoge.dart';
import 'wohnungen_anbieter.dart';

/// Führt [vorgang] aus; scheitert er, erscheint [text] mit dem Fehler als
/// Meldung.
Future<void> _oderMelden(
  BuildContext context,
  Future<void> Function() vorgang,
  String Function(Object fehler) text,
) async {
  final melder = ScaffoldMessenger.of(context);
  try {
    await vorgang();
  } catch (fehler) {
    melder
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text(fehler))));
  }
}

/// Die Auswahl der Wohnung über allen Bereichen von „Zähler & Nebenkosten“: ab
/// zwei Wohnungen, oder das Band nach einem Lesefehler; sonst nichts.
class Wohnungsleiste extends ConsumerWidget {
  const Wohnungsleiste({super.key});

  /// So breit wird ein Knopf höchstens; ein längerer Name endet mit „…“.
  static const _knopfbreite = 280.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wahl = ref.watch(wohnungswahlProvider).value;
    if (wahl == null) return const SizedBox.shrink();
    if (wahl.fehler case final fehler?) {
      return Hinweisband(typ: StatusTyp.kritisch, text: wohnungenNichtLesbar(fehler));
    }
    if (!wahl.mehrere) return const SizedBox.shrink();

    final gewaehlt = wahl.gewaehlt;
    Widget knopf(int? id, String text, {String? zusatz}) => AuswahlChip(
          text: text,
          zusatz: zusatz,
          hoechstbreite: _knopfbreite,
          ausgewaehlt: gewaehlt?.id == id,
          onTap: () {
            if (gewaehlt?.id == id) return;
            _oderMelden(
              context,
              () => ref.read(wohnungsspeicherProvider.notifier).waehle(id),
              (fehler) => 'Die Auswahl ließ sich nicht merken. (${fehlerKurz(fehler)})',
            );
          },
        );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Wrap(
            spacing: Mass.abstand8,
            runSpacing: Mass.abstand8,
            children: [
              knopf(null, 'Alle'),
              for (final w in wahl.laufende)
                knopf(
                  w.id,
                  w.name,
                  zusatz: switch (w.wirksameQuote) { null => null, final q => quotentext(q) },
                ),
              // Eine beendete steht nur da, solange sie vorübergehend gewählt ist.
              if (gewaehlt != null && gewaehlt.istBeendet)
                knopf(gewaehlt.id, gewaehlt.name, zusatz: 'beendet'),
            ],
          ),
        ),
        const SizedBox(width: Mass.abstand16),
        // Schließt die Eingabetaste den Dialog, liegt der Fokus wieder hier; die
        // noch gehaltene Taste öffnete ihn gleich noch einmal.
        OhneTastenwiederholung(
          child: TextButton(
            // So hoch wie die Knöpfe daneben.
            style: TextButton.styleFrom(
              minimumSize: const Size(64, 32),
              padding: const EdgeInsets.symmetric(horizontal: Mass.abstand12),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () => zeigeWohnungenVerwalten(context, ref),
            child: const Text('Verwalten …'),
          ),
        ),
      ],
    );
  }
}

/// Die leise Zeile bei genau einer Wohnung, mit ihren Angaben und dem Weg zur
/// zweiten. Ohne jede Wohnung bietet sie „Anlegen“; sonst zeigt sie nichts.
class Wohnungszeile extends ConsumerWidget {
  const Wohnungszeile({super.key});

  static const double _hoehe = 40;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wahl = ref.watch(wohnungswahlProvider).value;
    if (wahl == null || wahl.fehler != null || wahl.mehrere) return const SizedBox.shrink();
    final wohnung = wahl.alle.firstOrNull;
    final ohneAngaben = wohnung != null &&
        !wohnung.istBeendet &&
        wohnung.wohnflaeche == null &&
        wohnung.personen == null;
    final (text, knopf) = switch (wohnung) {
      null => ('Noch keine Wohnung angelegt', 'Anlegen'),
      Wohnung(:final name, :final beendetAm?) =>
        ('$name · beendet am ${datumText(beendetAm)}', 'Ändern'),
      Wohnung(:final name) when ohneAngaben => ('$name · ', 'Angaben ergänzen'),
      Wohnung(:final name) => ('$name · ${wohnungszeile(wohnung)}', 'Ändern'),
    };
    final stil =
        Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _hoehe),
      child: Row(
        children: [
          Flexible(
            child: Titelhinweis(
              titel: text,
              stil: stil,
              child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: stil),
            ),
          ),
          // Der Innenrand des Knopfs genügt hinter dem „·“.
          if (!ohneAngaben) const SizedBox(width: Mass.abstand8),
          OhneTastenwiederholung(
            child: TextButton(
              onPressed: () => zeigeWohnung(context, ref, bisher: wohnung),
              child: Text(knopf),
            ),
          ),
          if (wohnung != null) ...[
            const SizedBox(width: Mass.abstand8),
            Wohnungsmenue(name: wohnung.name, aktionen: _aktionen(context, ref, wohnung)),
          ],
        ],
      ),
    );
  }

  List<Wohnungsaktion> _aktionen(BuildContext context, WidgetRef ref, Wohnung wohnung) => [
        Wohnungsaktion('Weitere Wohnung oder Haus', () => zeigeWohnung(context, ref)),
        if (wohnung.istBeendet)
          Wohnungsaktion(
            'Wieder öffnen',
            () => _oderMelden(
              context,
              () => ref.read(wohnungenRepositoryProvider).wiederOeffnen(wohnung.id),
              nichtGespeichert,
            ),
          )
        else
          Wohnungsaktion(
            'Beenden …',
            einzugKuenftig(wohnung, ref.watch(stichtagProvider))
                ? null
                : () => zeigeWohnungBeenden(context, ref, wohnung),
            grund: einzugKuenftigText,
          ),
      ];
}
