import 'package:material_ui/material_ui.dart';

import '../../data/db/datenbank.dart' show KontoZeile;
import '../../domain/konten/konten.dart' show istSparkonto;
import '../design/tokens.dart';
import '../haushaltsbuch/konten_anbieter.dart' show kontoAnzeigeZuId;

/// Ob ein Dialog das Feld „Zielkonto (optional)“ zeigt: erst ab zwei Konten
/// ([mehrere]) und nur mit geladener Kontenliste – [konten] ist `null`,
/// solange sie lädt oder sich nicht lesen lässt –, und dann nur, wenn es ein
/// offenes Sparkonto gibt oder der Eintrag schon ein Zielkonto [gespeichert]
/// hat. Ohne Feld schreibt der Dialog das Zielkonto nicht.
bool zielkontofeldSichtbar({
  required bool mehrere,
  required List<KontoZeile>? konten,
  required int? gespeichert,
}) {
  if (!mehrere || konten == null) return false;
  return gespeichert != null || konten.any(_offenesSparkonto);
}

bool _offenesSparkonto(KontoZeile k) => istSparkonto(k.art) && k.geschlossenAm == null;

/// Das Feld „Zielkonto (optional)“: zuerst „–“ (kein Zielkonto), dann die
/// offenen Sparkonten in der Reihenfolge der Kontenliste. Wählbar ist nur ein
/// Sparkonto mit Anfangsstand (Betrag und Datum) – nur dann zählt es zur Summe
/// der Konten; eines ohne steht grau mit „Trag zuerst einen Anfangsstand ein“.
/// Ein [gespeichert]es Zielkonto, das so nicht wählbar wäre (geschlossen,
/// ohne Anfangsstand, keine Sparkonto-Art oder unbekannt), bleibt als letzter
/// Eintrag in der Schreibweise von [kontoAnzeigeZuId] stehen. Das Feld füllt
/// die Breite, die es bekommt; Namen enden einzeilig mit „…“.
class Zielkontofeld extends StatelessWidget {
  const Zielkontofeld({
    super.key,
    required this.konten,
    required this.gespeichert,
    required this.wert,
    required this.hilfetext,
    this.hilfezeilen = 2,
    required this.onChanged,
  });

  /// Alle Konten, offen und geschlossen, in der Reihenfolge der Kontenliste.
  final List<KontoZeile> konten;

  /// Das gespeicherte Zielkonto des Eintrags; `null` ohne.
  final int? gespeichert;

  /// Die Wahl beim ersten Aufbau; danach führt das Feld sie selbst.
  final int? wert;

  /// Der Satz unter dem Feld.
  final String hilfetext;

  /// So viele Zeilen darf [hilfetext] unter dem Feld höchstens belegen; was
  /// darüber hinausgeht, endet mit „…“. Zwei reichen für einen Satz – wer mehr
  /// sagt, gibt mehr Zeilen, damit nichts abgeschnitten wird.
  final int hilfezeilen;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final offen = konten.where(_offenesSparkonto);
    bool mitAnfangsstand(KontoZeile k) => k.anfangsstand != null && k.anfangsstandAm != null;
    final angeboten = {
      for (final k in offen)
        if (mitAnfangsstand(k)) k.id,
    };
    // Ein gespeichertes Zielkonto, das nicht angeboten würde, bleibt als
    // letzter Eintrag stehen.
    final gespeichert = this.gespeichert;
    final bleibt = gespeichert != null && !angeboten.contains(gespeichert) ? gespeichert : null;
    final grau = text.bodyMedium?.copyWith(color: AppFarben.textTertiaer);
    final eintraege = <(String, DropdownMenuItem<int?>)>[
      ('–', const DropdownMenuItem(value: null, child: Text('–'))),
      for (final k in offen)
        if (mitAnfangsstand(k))
          (
            k.name,
            DropdownMenuItem(
                value: k.id, child: Text(k.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
          )
        else if (k.id != bleibt)
          (
            k.name,
            DropdownMenuItem(
              value: k.id,
              enabled: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(k.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: grau),
                  Text(
                    'Trag zuerst einen Anfangsstand ein',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodySmall?.copyWith(color: AppFarben.textTertiaer),
                  ),
                ],
              ),
            ),
          ),
      if (bleibt != null)
        (
          kontoAnzeigeZuId(bleibt, konten),
          DropdownMenuItem(
            value: bleibt,
            child: Text(kontoAnzeigeZuId(bleibt, konten),
                maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ),
    ];
    return DropdownButtonFormField<int?>(
      isExpanded: true,
      icon: const Icon(Icons.keyboard_arrow_down, size: 20),
      initialValue: wert,
      decoration: InputDecoration(
        labelText: 'Zielkonto (optional)',
        helperText: hilfetext,
        helperMaxLines: hilfezeilen,
      ),
      items: [for (final (_, eintrag) in eintraege) eintrag],
      // Im Feld steht der Name einzeilig, auch für einen grauen Eintrag.
      selectedItemBuilder: (_) => [
        for (final (name, _) in eintraege) Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      ],
      onChanged: onChanged,
    );
  }
}
