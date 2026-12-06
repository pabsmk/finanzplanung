import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/zaehler/ablesepruefung.dart';
import '../../domain/zaehler/zaehler.dart';
import '../design/tokens.dart';

/// Pfeil der Auswahlfelder.
const auswahlpfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Menge mit Einheit, z. B. `46.585 kWh`; [ganz] rundet auf ganze Einheiten.
String mengeText(double wert, String einheit, {bool ganz = false}) =>
    '${zahlKurz(ganz ? wert.roundToDouble() : wert)}${einheit.isEmpty ? '' : ' $einheit'}';

/// Menge pro Tag mit Einheit. Unter 0,1 mit zwei geltenden Ziffern
/// (`0,034 m³`, `0,0071 kWh`), sonst wie [mengeText] – ein sehr kleiner Schnitt
/// stünde dort als „0“, und „ein Vielfaches von 0“ läse sich wie ein
/// Rechenfehler.
String mengeProTagText(double wert, String einheit) {
  if (wert == 0 || wert.abs() >= 0.1 || !wert.isFinite) return mengeText(wert, einheit);
  // Mehr als 15 Stellen trägt ein double nicht; kleinere Reste stammen aus
  // dem Runden beim Rechnen. Das Format scheitert außerdem an sehr vielen
  // Stellen.
  final stellen = math.min(1 - (math.log(wert.abs()) / math.ln10).floor(), 15);
  final zahl = NumberFormat('#,##0.${'#' * stellen}', 'de_DE').format(wert);
  return '$zahl${einheit.isEmpty ? '' : ' $einheit'}';
}

/// Prüft ein Zahlenfeld: lesbar und nicht negativ; leer nur ohne [pflicht].
String? zahlPruefen(String? text, {bool pflicht = true}) {
  if (!pflicht && (text ?? '').trim().isEmpty) return null;
  final zahl = zahlAusText(text ?? '');
  if (zahl == null) return 'Bitte eine Zahl angeben';
  return zahl < 0 ? 'Der Wert darf nicht negativ sein' : null;
}

/// Zahl für ein Eingabefeld; `null` bleibt leer.
String zahlFuerFeld(double? wert) => wert == null ? '' : zahlGenau(wert);

/// Eingabefeld für eine Zahl.
class Zahlenfeld extends StatelessWidget {
  const Zahlenfeld({
    super.key,
    required this.controller,
    required this.bezeichnung,
    this.einheit,
    this.pflicht = false,
    this.autofocus = false,
    this.hilfe,
  });

  final TextEditingController controller;
  final String bezeichnung;
  final String? einheit;
  final bool pflicht;
  final bool autofocus;

  /// Erklärung unter dem Feld.
  final String? hilfe;

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        autofocus: autofocus,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: bezeichnung,
          suffixText: (einheit ?? '').isEmpty ? null : einheit,
          helperText: hilfe,
          helperMaxLines: 2,
        ),
        validator: (t) => zahlPruefen(t, pflicht: pflicht),
      );
}

/// Auswahl eines Zählers oder Vorrats.
class Zaehlerauswahl extends StatelessWidget {
  const Zaehlerauswahl({
    super.key,
    required this.zaehler,
    required this.gewaehlt,
    required this.onChanged,
    this.bezeichnung = 'Zähler',
  });

  final List<ZaehlerZeile> zaehler;
  final int gewaehlt;

  /// `null`: Die Auswahl steht fest, etwa beim Bearbeiten.
  final ValueChanged<int>? onChanged;
  final String bezeichnung;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<int>(
        isExpanded: true,
        icon: auswahlpfeil,
        initialValue: gewaehlt,
        decoration: InputDecoration(labelText: bezeichnung),
        items: [
          for (final z in zaehler)
            DropdownMenuItem(value: z.id, child: Text(z.name, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: onChanged == null ? null : (id) => id == null ? null : onChanged!(id),
      );
}

/// Kleiner erklärender Text unter den Feldern eines Dialogs, z. B. eine
/// Zusammenfassung der Eingaben.
class Dialogfusstext extends StatelessWidget {
  const Dialogfusstext(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Mass.abstand20),
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer),
        ),
      );
}

/// Die vorige Ablesung als Hilfetext unter dem Stand, z. B.
/// „davor: 46.585 kWh am 01.12.2026“; `null` ohne vorige.
String? davorText(Rohablesung? vorige, ZaehlerZeile zaehler) {
  if (vorige == null) return null;
  final wechsel = vorige.neuerStand != null;
  return 'davor: ${mengeText(vorige.neuerStand ?? vorige.stand, zaehler.einheit)} '
      'am ${datumText(vorige.datum)}${wechsel ? ' (neuer Zähler)' : ''}';
}

/// Verbrauch seit der vorigen Ablesung, z. B. „Seit dem 01.12.2026: 15 kWh in
/// 2 Tagen, 7,5 kWh pro Tag.“; leer ohne vorige oder bei sinkendem Stand.
String verbrauchText(Ablesepruefung p, ZaehlerZeile zaehler) {
  final vorige = p.vorige;
  final verbrauch = p.verbrauch;
  final tage = p.tage;
  final proTag = p.proTag;
  if (vorige == null || verbrauch == null || tage == null || proTag == null || verbrauch < 0) {
    return '';
  }
  final e = zaehler.einheit;
  final bisher = p.bisherProTag;
  return 'Seit dem ${datumText(vorige.datum)}: ${mengeText(verbrauch, e)} in $tage '
      '${tage == 1 ? 'Tag' : 'Tagen'}, ${mengeProTagText(proTag, e)} pro Tag.'
      '${bisher == null ? '' : ' Bisher im Schnitt ${mengeProTagText(bisher, e)} pro Tag.'}';
}

/// Je Hinweis der [p] ein Absatz für die Rückfrage vor dem Speichern.
List<String> ablesehinweisTexte(Ablesepruefung p, ZaehlerZeile zaehler) {
  final e = zaehler.einheit;
  final vorige = p.vorige;
  final naechste = p.naechste;
  return [
    for (final h in Ablesehinweis.values)
      if (p.hinweise.contains(h))
        switch (h) {
          Ablesehinweis.zukunft => 'Das Datum liegt in der Zukunft.',
          Ablesehinweis.gesunken when zaehler.istVorrat =>
            'Es ist mehr da als am ${datumText(vorige!.datum)} '
                '(${mengeText(vorige.stand, e)}), ohne dass dazwischen so viel geliefert wurde. '
                'Fehlt eine Lieferung?',
          Ablesehinweis.gesunken =>
            'Der Stand liegt unter dem vom ${datumText(vorige!.datum)} '
                '(${mengeText(vorige.neuerStand ?? vorige.stand, e)}). Wurde der Zähler '
                'getauscht, erfasse zuerst die Ablesung vom Tag des Wechsels.',
          Ablesehinweis.ueberNachfolger when zaehler.istVorrat =>
            'Am ${datumText(naechste!.datum)} (${mengeText(naechste.stand, e)}) ist mehr da, '
                'als nach diesem Bestand und den Lieferungen möglich ist.',
          Ablesehinweis.ueberNachfolger =>
            'Die nächste Ablesung vom ${datumText(naechste!.datum)} '
                '(${mengeText(naechste.stand, e)}) liegt unter diesem Stand.',
          Ablesehinweis.vervielfacht =>
            '${mengeProTagText(p.proTag!, e)} pro Tag seit dem ${datumText(vorige!.datum)} – rund '
                '${zahlKurz((p.proTag! / p.bisherProTag!).roundToDouble())}-mal so viel wie '
                'bisher (${mengeProTagText(p.bisherProTag!, e)} pro Tag).',
        },
  ];
}
