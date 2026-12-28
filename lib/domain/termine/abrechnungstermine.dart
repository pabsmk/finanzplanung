import '../nebenkosten/nebenkostenfristen.dart';
import 'termine.dart';

/// Die Einträge der Terminliste zu den Terminen der Nebenkosten, in derselben
/// Reihenfolge.
List<Termineintrag> eintraegeAusNebenkosten(Iterable<Nebenkostentermin> termine) => [
      for (final t in termine)
        switch (t.art) {
          // Kennung und Anlass entstehen im Eintrag aus Nummer und Tag – genau wie
          // im Prüftermin.
          Nebenkostenterminart.einwendungsfrist => Termineintrag.einwendungsfrist(
              t.tag,
              bezeichnung: t.bezeichnung,
              abrechnungId: t.abrechnungId!,
              wohnungId: t.wohnungId,
              zusatz: t.zusatz,
              hinweis: _absaetze(t.hinweise),
              toleranzTage: t.toleranzTage,
            ),
          Nebenkostenterminart.beschlussPruefen => Termineintrag.beschlussPruefen(
              bezeichnung: t.bezeichnung,
              klageBis: t.tag,
              beschlussAm: t.anlass,
              abrechnungId: t.abrechnungId!,
              wohnungId: t.wohnungId,
              zusatz: t.zusatz,
              hinweis: _absaetze(t.hinweise),
            ),
          Nebenkostenterminart.abrechnungszugang => Termineintrag.abrechnungszugang(
              bezeichnung: t.bezeichnung,
              frist: t.tag,
              kennung: t.kennung,
              wohnungId: t.wohnungId,
              abrechnungId: t.abrechnungId,
              zusatz: t.zusatz,
              hinweis: _absaetze(t.hinweise),
              nachDemHaken: t.nachDemHaken,
              toleranzTage: t.toleranzTage,
            ),
        },
    ];

String? _absaetze(List<String> texte) => texte.isEmpty ? null : texte.join('\n\n');
