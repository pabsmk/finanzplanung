import 'package:material_ui/material_ui.dart';

import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/nebenkosten/quote.dart';
import '../../domain/zaehler/preise.dart';
import '../../domain/zaehler/stromhinweis.dart';
import '../design/tokens.dart';
import '../termine/titelhinweis.dart';
import '../widgets/datentabelle.dart';
import '../widgets/hinweisband.dart';
import '../widgets/status_chip.dart';
import '../widgets/zweizeilig.dart';
import 'namenszelle.dart';
import 'zaehler_anbieter.dart';
import 'zaehler_hilfen.dart';

const _weiter = Icon(Icons.chevron_right, size: 20, color: AppFarben.textTertiaer);

/// Höhe einer Zeile, je nachdem, ob unter dem Namen noch die Wohnung steht.
double _zeilenhoehe(Map<int, String> wohnungen) => wohnungen.isEmpty ? 48 : 56;

/// Der ganze Satz des Bands „Jahresabrechnung fehlt“ für die Zähler [namen].
String fehlendeAbrechnungenText(List<String> namen) {
  if (namen.length == 1) return 'Beim Zähler „${namen.single}“ fehlt die Jahresabrechnung.';
  final aufzaehlung = namen.length < 4
      ? namen.join(', ')
      : '${namen.take(3).join(', ')} und ${namen.length - 3} weitere';
  return 'Bei ${namen.length} Zählern fehlt die Jahresabrechnung: $aufzaehlung.';
}

/// Band in den Bereichen „Zähler“ und „Abrechnungen“, solange [fehlende] nicht
/// leer ist.
class FehlendeAbrechnungenBand extends StatelessWidget {
  const FehlendeAbrechnungenBand({super.key, required this.fehlende, required this.onAbrechnen});

  final List<ZaehlerMitStand> fehlende;

  /// `null`: Der Knopf ist grau.
  final VoidCallback? onAbrechnen;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Mass.abstand24),
        child: Hinweisband(
          typ: StatusTyp.warnung,
          text: fehlendeAbrechnungenText([for (final z in fehlende) z.zeile.name]),
          aktion: 'Jahr abrechnen …',
          onAktion: onAbrechnen,
        ),
      );
}

/// Ob zu [z] der Hinweis zum Strompreis 2027 gehört.
bool stromhinweisFuer(ZaehlerMitStand z, DateTime stichtag) => brauchtStromhinweis(
      medium: z.zeile.medium,
      istVorrat: z.zeile.istVorrat,
      istAbgeschlossen: z.istAbgeschlossen,
      preisstaendeAb: [for (final p in z.preise.staende) p.gueltigAb],
      stichtag: stichtag,
    );

/// Band über den Preisen, das zu einem neuen Preisstand führt.
class Stromhinweisband extends StatelessWidget {
  const Stromhinweisband({super.key, required this.onNeu});

  final VoidCallback onNeu;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Mass.abstand24),
        child: Hinweisband(
          typ: StatusTyp.info,
          text: stromhinweisText,
          aktion: 'Neuer Preisstand',
          onAktion: onNeu,
        ),
      );
}

/// Der Preisverlauf aller Zähler, neueste Preisstände zuerst (Figma:
/// „Zähler & Nebenkosten · Preise“, Baustein „Tabelle/Preiszeile“).
class Preistabelle extends StatelessWidget {
  const Preistabelle({
    super.key,
    required this.zaehler,
    required this.stichtag,
    required this.onTap,
    this.wohnungen = const {},
    this.leerText = 'Noch keine Preise erfasst.',
  });

  final List<ZaehlerMitStand> zaehler;

  /// Je Zähler die Wohnung, die unter seinem Namen steht; leer, wenn nur eine
  /// zu sehen ist.
  final Map<int, String> wohnungen;
  final String leerText;
  final DateTime stichtag;
  final void Function(PreisstandMitZeile preisstand) onTap;

  /// Veränderung gegenüber dem Preisstand davor in Worten.
  static String _veraenderung(bool erster, double? anteil) => erster
      ? 'erster Preis'
      : anteil == null
          ? 'neu'
          : anteil == 0
              ? 'unverändert'
              : _verhaeltnis(anteil);

  static String _verhaeltnis(double anteil) =>
      anteil.isFinite ? prozentMitVorzeichen(anteil) : '–';

  static Widget _abschlag(Preisstand stand) => stand.ohneAbschlag
      ? const Zweizeilig('–', 'ohne Abschlag', rechts: true, ganz: true)
      : Zweizeilig(
          betragText(stand.abschlagMonat),
          switch (stand.abschlaegeJahr) {
            null || 12 => 'pro Monat',
            final anzahl => '$anzahl-mal im Jahr',
          },
          rechts: true,
          ganz: true,
        );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final zeilen = [
      for (final z in zaehler)
        for (final p in z.preisstaende) (zaehler: z, preisstand: p),
    ]..sort((a, b) {
        final nachDatum = b.preisstand.stand.gueltigAb.compareTo(a.preisstand.stand.gueltigAb);
        return nachDatum != 0 ? nachDatum : a.zaehler.zeile.id.compareTo(b.zaehler.zeile.id);
      });

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 56,
      mindestbreite: 1080,
      leerText: leerText,
      spalten: const [
        Tabellenspalte('Gültig ab', breite: 100),
        Tabellenspalte('Zähler'),
        Tabellenspalte('Arbeitspreis', breite: 130, rechts: true),
        Tabellenspalte('Grundpreis', breite: 140, rechts: true),
        Tabellenspalte('Abschlag', breite: 90, rechts: true),
        Tabellenspalte('Wirkung im Jahr', breite: 110, rechts: true),
        Tabellenspalte('Status', breite: 130),
        Tabellenspalte('', breite: 20),
      ],
      zeilen: zeilen.length,
      onTap: (i) => onTap(zeilen[i].preisstand),
      zellen: (context, i) {
        final z = zeilen[i].zaehler;
        final stand = zeilen[i].preisstand.stand;
        final istVorrat = z.zeile.istVorrat;
        final davor = z.preise.vorgaenger(stand);
        final aenderung = davor == null
            ? null
            : vergleichePreise(davor, stand, jahresverbrauch: z.stand.prognoseJahresverbrauch);
        final abgeloest = z.preise.abgeloestAm(stand);
        final hatJahrespreis = stand.bestandteile.any((b) => b.art == Preisart.jeJahr);
        final grundpreisWechsel = aenderung?.grundpreisJahr ?? 0;
        final wirkung = aenderung?.mehrkostenJahr;
        final kuenftig = stand.gueltigAb.isAfter(stichtag);
        final aktuell = !kuenftig && identical(z.preise.am(stichtag), stand);
        final (typ, statustext) = switch (z.zeile.abgeschlossenAm) {
          final letzter? when kuenftig || aktuell =>
            (StatusTyp.neutral, 'bis ${datumText(letzter)}'),
          _ when kuenftig => (StatusTyp.info, 'Künftig'),
          _ when aktuell => (StatusTyp.positiv, 'Aktuell'),
          _ => (
              StatusTyp.neutral,
              abgeloest == null ? 'Früher' : 'bis ${datumText(plusTage(abgeloest, -1))}',
            ),
        };
        return [
          Text(datumText(stand.gueltigAb), style: sekundaer),
          Namenszelle(
            z.zeile.name,
            unten: [
              if (stand.anbieter.isNotEmpty) stand.anbieter,
              if (stand.tarif.isNotEmpty) stand.tarif,
              if (stand.anbieter.isEmpty && stand.tarif.isEmpty)
                istVorrat ? 'feste Kosten' : z.zeile.medium,
              ?wohnungen[z.zeile.id],
            ].join(' · '),
          ),
          if (istVorrat)
            const Zweizeilig('–', 'aus den Lieferungen', rechts: true, ganz: true)
          else
            Zweizeilig(
              preisJeEinheit(
                stand.jeAbrechnungseinheit,
                inCent: z.zeile.preisInCent,
                einheit: z.abrechnungseinheit,
              ),
              _veraenderung(davor == null, aenderung?.arbeitspreis),
              rechts: true,
              ganz: true,
            ),
          Zweizeilig(
            betragText(hatJahrespreis ? stand.grundpreisJahr : stand.grundpreisJahr / 12),
            '${hatJahrespreis ? 'pro Jahr' : 'pro Monat'}'
                '${grundpreisWechsel == 0 ? '' : ' · ${_verhaeltnis(grundpreisWechsel)}'}',
            rechts: true,
            ganz: true,
          ),
          if (istVorrat)
            Text('–', style: sekundaer)
          else
            _abschlag(stand),
          Text(
            wirkung == null || wirkung.abs() < 0.005
                ? '–'
                : betragText(wirkung, vorzeichen: true),
            style: text.labelLarge?.copyWith(
              color: (wirkung ?? 0) > 0.005 ? AppFarben.statusKritisch : AppFarben.textPrimaer,
            ),
          ),
          StatusChip(typ: typ, text: statustext),
          _weiter,
        ];
      },
    );
  }
}

/// Karte „Boni und Gutschriften“ unter dem Preisverlauf (Baustein
/// „Tabelle/Gutschriftzeile“).
class Gutschrifttabelle extends StatelessWidget {
  const Gutschrifttabelle({
    super.key,
    required this.zaehler,
    required this.onNeu,
    required this.onTap,
    this.wohnungen = const {},
    this.leerText = 'Noch keine Boni oder Gutschriften erfasst.',
  });

  final List<ZaehlerMitStand> zaehler;

  /// Wie in der [Preistabelle].
  final Map<int, String> wohnungen;
  final String leerText;

  /// `null`: Es gibt noch keinen Zähler, dem eine Gutschrift gehören könnte.
  final VoidCallback? onNeu;
  final ValueChanged<GutschriftZeile> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final zeilen = [
      for (final z in zaehler)
        for (final g in z.gutschriften) (zaehler: z.zeile, gutschrift: g),
    ]..sort((a, b) {
        final nachDatum = b.gutschrift.datum.compareTo(a.gutschrift.datum);
        return nachDatum != 0 ? nachDatum : a.gutschrift.id.compareTo(b.gutschrift.id);
      });

    return Datentabelle(
      rollend: false,
      zeilenhoehe: _zeilenhoehe(wohnungen),
      mindestbreite: 800,
      leerText: leerText,
      kopf: Padding(
        padding: const EdgeInsets.fromLTRB(
          Mass.abstand20, Mass.abstand12, Mass.abstand12, Mass.abstand12,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Boni und Gutschriften',
                    style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                  ),
                  Text(
                    'mindern die Kosten des Abrechnungsjahres, in das sie fallen',
                    style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                  ),
                ],
              ),
            ),
            TextButton.icon(
              onPressed: onNeu,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Gutschrift erfassen'),
            ),
          ],
        ),
      ),
      spalten: const [
        Tabellenspalte('Datum', breite: 100),
        Tabellenspalte('Zähler', breite: 240),
        Tabellenspalte('Bezeichnung'),
        Tabellenspalte('Betrag', breite: 120, rechts: true),
        Tabellenspalte('', breite: 20),
      ],
      zeilen: zeilen.length,
      onTap: (i) => onTap(zeilen[i].gutschrift),
      zellen: (context, i) {
        final (:zaehler, :gutschrift) = zeilen[i];
        return [
          Text(datumText(gutschrift.datum), style: sekundaer),
          Namenszelle(zaehler.name, unten: wohnungen[zaehler.id] ?? ''),
          Titelhinweis(
            titel: gutschrift.bezeichnung,
            stil: text.bodyMedium,
            child: Text(
              gutschrift.bezeichnung,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
            ),
          ),
          Text(
            betragText(gutschrift.betrag),
            style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer),
          ),
          _weiter,
        ];
      },
    );
  }
}

/// Die Lieferungen der Vorräte, neueste zuerst (Figma: „Zähler & Nebenkosten
/// · Lieferungen“, Baustein „Tabelle/Lieferungszeile“).
class Lieferungstabelle extends StatelessWidget {
  const Lieferungstabelle({
    super.key,
    required this.vorraete,
    required this.onTap,
    this.wohnungen = const {},
    this.leerText = 'Noch keine Lieferungen erfasst.',
  });

  final List<ZaehlerMitStand> vorraete;

  /// Wie in der [Preistabelle].
  final Map<int, String> wohnungen;
  final String leerText;
  final ValueChanged<LieferungZeile> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final primaer = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final zeilen = [
      for (final z in vorraete)
        for (final l in z.lieferungen) (vorrat: z.zeile, lieferung: l),
    ]..sort((a, b) {
        final nachDatum = b.lieferung.datum.compareTo(a.lieferung.datum);
        return nachDatum != 0 ? nachDatum : a.lieferung.id.compareTo(b.lieferung.id);
      });

    return Datentabelle(
      rollend: false,
      zeilenhoehe: _zeilenhoehe(wohnungen),
      mindestbreite: 1000,
      leerText: leerText,
      spalten: const [
        Tabellenspalte('Datum', breite: 100),
        Tabellenspalte('Vorrat'),
        Tabellenspalte('Menge', breite: 130, rechts: true),
        Tabellenspalte('Betrag', breite: 130, rechts: true),
        Tabellenspalte('Preis je Einheit', breite: 150, rechts: true),
        Tabellenspalte('Notiz', breite: 220),
        Tabellenspalte('', breite: 20),
      ],
      zeilen: zeilen.length,
      onTap: (i) => onTap(zeilen[i].lieferung),
      zellen: (context, i) {
        final (:vorrat, :lieferung) = zeilen[i];
        return [
          Text(datumText(lieferung.datum), style: sekundaer),
          Namenszelle(vorrat.name, unten: wohnungen[vorrat.id] ?? ''),
          Text(mengeText(lieferung.menge, vorrat.einheit), style: primaer),
          Text(betragText(lieferung.betrag), style: primaer),
          Text(
            lieferung.menge <= 0 || !(lieferung.betrag / lieferung.menge).isFinite
                ? '–'
                : preisJeEinheit(
                    lieferung.betrag / lieferung.menge,
                    inCent: false,
                    einheit: vorrat.einheit,
                  ),
            style: sekundaer,
          ),
          Titelhinweis(
            titel: lieferung.notiz,
            stil: sekundaer,
            child: Text(
              lieferung.notiz,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: sekundaer,
            ),
          ),
          _weiter,
        ];
      },
    );
  }
}

/// Die festgehaltenen Jahresabrechnungen, neueste zuerst (Figma: „Zähler &
/// Nebenkosten · Abrechnungen“).
class Abrechnungstabelle extends StatelessWidget {
  const Abrechnungstabelle({
    super.key,
    required this.zaehler,
    required this.onTap,
    this.wohnungen = const {},
    this.leerText = 'Noch keine Abrechnung festgehalten.',
  });

  final List<ZaehlerMitStand> zaehler;

  /// Wie in der [Preistabelle].
  final Map<int, String> wohnungen;
  final String leerText;
  final ValueChanged<ZaehlerabrechnungZeile> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final zeilen = [
      for (final z in zaehler)
        for (final a in z.abrechnungen) (zaehler: z.zeile, abrechnung: a),
    ]..sort((a, b) {
        final nachEnde = b.abrechnung.zeile.bis.compareTo(a.abrechnung.zeile.bis);
        return nachEnde != 0 ? nachEnde : a.zaehler.id.compareTo(b.zaehler.id);
      });

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 56,
      mindestbreite: 1080,
      leerText: leerText,
      spalten: const [
        Tabellenspalte('Zähler und Zeitraum'),
        Tabellenspalte('Verbrauch', breite: 110, rechts: true),
        Tabellenspalte('Abschläge', breite: 130, rechts: true),
        Tabellenspalte('Kosten', breite: 160, rechts: true),
        Tabellenspalte('Ergebnis', breite: 100, rechts: true),
        Tabellenspalte('Status', breite: 140),
        Tabellenspalte('', breite: 20),
      ],
      zeilen: zeilen.length,
      onTap: (i) => onTap(zeilen[i].abrechnung.zeile),
      zellen: (context, i) {
        final (:zaehler, :abrechnung) = zeilen[i];
        final a = abrechnung.zeile;
        final v = abrechnung.vergleich;
        // Der beim Festhalten gemerkte Anteil, nicht der heutige der Wohnung.
        final quote = abrechnung.quote;
        double unser(double voll) => quote == null ? voll : voll * quote;
        final ergebnis = unser(v.ergebnis);
        final ausgeglichen = istAusgeglichen(ergebnis);
        final (typ, statustext) = !ergebnis.isFinite
            ? (StatusTyp.neutral, '–')
            : ausgeglichen
                ? (StatusTyp.neutral, 'Ausgeglichen')
                : ergebnis < 0
                    ? (StatusTyp.warnung, 'Nachzahlung')
                    : (StatusTyp.positiv, 'Guthaben');
        return [
          Namenszelle(
            zaehler.name,
            unten: [
              '${datumText(a.von)} – ${datumText(a.bis)}',
              if (quote != null) 'Anteil ${quotentext(quote)}',
              ?wohnungen[zaehler.id],
            ].join(' · '),
          ),
          Zweizeilig(mengeText(v.verbrauch, zaehler.einheit), '${v.tage} Tage', rechts: true),
          Zweizeilig(
            betragText(unser(v.abschlaege)),
            v.abschlaegeGezahlt == null ? 'laut Preisverlauf' : 'gezahlt',
            rechts: true,
            ganz: true,
          ),
          Zweizeilig(
            betragText(unser(v.kosten)),
            v.kostenLautAbrechnung == null
                ? 'nachgerechnet'
                : 'nachgerechnet ${betragText(unser(v.kostenLautApp))}',
            rechts: true,
            ganz: true,
          ),
          Text(
            ausgeglichen ? euro(0) : betragText(ergebnis, vorzeichen: true),
            style: text.labelLarge?.copyWith(
              color: ergebnis < 0 && !ausgeglichen
                  ? AppFarben.statusKritisch
                  : AppFarben.textPrimaer,
            ),
          ),
          StatusChip(typ: typ, text: statustext),
          _weiter,
        ];
      },
    );
  }
}
