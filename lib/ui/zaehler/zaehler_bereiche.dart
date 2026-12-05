import 'package:material_ui/material_ui.dart';

import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/zaehler/preise.dart';
import '../design/tokens.dart';
import '../widgets/datentabelle.dart';
import '../widgets/status_chip.dart';
import '../widgets/zweizeilig.dart';
import 'zaehler_anbieter.dart';
import 'zaehler_hilfen.dart';

const _weiter = Icon(Icons.chevron_right, size: 20, color: AppFarben.textTertiaer);

/// Der Preisverlauf aller Zähler, neueste Preisstände zuerst (Figma:
/// „Zähler & Nebenkosten · Preise“, Baustein „Tabelle/Preiszeile“).
class Preistabelle extends StatelessWidget {
  const Preistabelle({
    super.key,
    required this.zaehler,
    required this.stichtag,
    required this.onTap,
  });

  final List<ZaehlerMitStand> zaehler;
  final DateTime stichtag;
  final void Function(PreisstandMitZeile preisstand) onTap;

  /// Veränderung gegenüber dem Preisstand davor in Worten.
  static String _veraenderung(bool erster, double? anteil) => erster
      ? 'erster Preis'
      : anteil == null
          ? 'neu'
          : anteil == 0
              ? 'unverändert'
              : prozentMitVorzeichen(anteil);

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
      leerText: 'Noch keine Preise erfasst.',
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
        final (typ, statustext) = stand.gueltigAb.isAfter(stichtag)
            ? (StatusTyp.info, 'Künftig')
            : identical(z.preise.am(stichtag), stand)
                ? (StatusTyp.positiv, 'Aktuell')
                : (
                    StatusTyp.neutral,
                    abgeloest == null ? 'Früher' : 'bis ${datumText(plusTage(abgeloest, -1))}',
                  );
        return [
          Text(datumText(stand.gueltigAb), style: sekundaer),
          Zweizeilig(
            z.zeile.name,
            [
              if (stand.anbieter.isNotEmpty) stand.anbieter,
              if (stand.tarif.isNotEmpty) stand.tarif,
              if (stand.anbieter.isEmpty && stand.tarif.isEmpty)
                istVorrat ? 'feste Kosten' : z.zeile.medium,
            ].join(' · '),
          ),
          if (istVorrat)
            const Zweizeilig('–', 'aus den Lieferungen', rechts: true)
          else
            Zweizeilig(
              preisJeEinheit(
                stand.jeAbrechnungseinheit,
                inCent: z.zeile.preisInCent,
                einheit: z.abrechnungseinheit,
              ),
              _veraenderung(davor == null, aenderung?.arbeitspreis),
              rechts: true,
            ),
          Zweizeilig(
            euro(hatJahrespreis ? stand.grundpreisJahr : stand.grundpreisJahr / 12),
            '${hatJahrespreis ? 'pro Jahr' : 'pro Monat'}'
                '${grundpreisWechsel == 0 ? '' : ' · ${prozentMitVorzeichen(grundpreisWechsel)}'}',
            rechts: true,
          ),
          if (istVorrat)
            Text('–', style: sekundaer)
          else
            Zweizeilig(euro(stand.abschlagMonat), 'pro Monat', rechts: true),
          Text(
            wirkung == null || wirkung.abs() < 0.005 ? '–' : euroMitVorzeichen(wirkung),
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
  });

  final List<ZaehlerMitStand> zaehler;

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
      zeilenhoehe: 48,
      mindestbreite: 800,
      leerText: 'Noch keine Boni oder Gutschriften erfasst.',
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
          Text(
            zaehler.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer),
          ),
          Text(
            gutschrift.bezeichnung,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
          ),
          Text(
            euro(gutschrift.betrag),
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
  const Lieferungstabelle({super.key, required this.vorraete, required this.onTap});

  final List<ZaehlerMitStand> vorraete;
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
      zeilenhoehe: 48,
      mindestbreite: 1000,
      leerText: vorraete.isEmpty
          ? 'Lieferungen gehören zu einem Vorrat wie Heizöl oder Pellets – lege ihn im Bereich '
              '„Zähler“ an.'
          : 'Noch keine Lieferungen erfasst.',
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
          Text(
            vorrat.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer),
          ),
          Text(mengeText(lieferung.menge, vorrat.einheit), style: primaer),
          Text(euro(lieferung.betrag), style: primaer),
          Text(
            lieferung.menge <= 0
                ? '–'
                : preisJeEinheit(
                    lieferung.betrag / lieferung.menge,
                    inCent: false,
                    einheit: vorrat.einheit,
                  ),
            style: sekundaer,
          ),
          Text(lieferung.notiz, maxLines: 1, overflow: TextOverflow.ellipsis, style: sekundaer),
          _weiter,
        ];
      },
    );
  }
}

/// Die festgehaltenen Jahresabrechnungen, neueste zuerst (Figma: „Zähler &
/// Nebenkosten · Abrechnungen“).
class Abrechnungstabelle extends StatelessWidget {
  const Abrechnungstabelle({super.key, required this.zaehler, required this.onTap});

  final List<ZaehlerMitStand> zaehler;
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
      mindestbreite: 1040,
      leerText: 'Noch keine Abrechnung festgehalten.',
      spalten: const [
        Tabellenspalte('Zähler und Zeitraum'),
        Tabellenspalte('Verbrauch', breite: 130, rechts: true),
        Tabellenspalte('Abschläge', breite: 150, rechts: true),
        Tabellenspalte('Kosten', breite: 170, rechts: true),
        Tabellenspalte('Ergebnis', breite: 120, rechts: true),
        Tabellenspalte('Status', breite: 140),
        Tabellenspalte('', breite: 20),
      ],
      zeilen: zeilen.length,
      onTap: (i) => onTap(zeilen[i].abrechnung.zeile),
      zellen: (context, i) {
        final (:zaehler, :abrechnung) = zeilen[i];
        final a = abrechnung.zeile;
        final v = abrechnung.vergleich;
        return [
          Zweizeilig(zaehler.name, '${datumText(a.von)} – ${datumText(a.bis)}'),
          Zweizeilig(mengeText(v.verbrauch, zaehler.einheit), '${v.tage} Tage', rechts: true),
          Zweizeilig(
            euro(v.abschlaege),
            v.abschlaegeGezahlt == null ? 'laut Preisverlauf' : 'gezahlt',
            rechts: true,
          ),
          Zweizeilig(
            euro(v.kosten),
            v.kostenLautAbrechnung == null
                ? 'laut App'
                : 'laut App ${euro(v.kostenLautApp)}',
            rechts: true,
          ),
          Text(
            euroMitVorzeichen(v.ergebnis),
            style: text.labelLarge?.copyWith(
              color: v.ergebnis < 0 ? AppFarben.statusKritisch : AppFarben.textPrimaer,
            ),
          ),
          StatusChip(
            typ: v.ergebnis < 0 ? StatusTyp.warnung : StatusTyp.positiv,
            text: v.ergebnis < 0 ? 'Nachzahlung' : 'Guthaben',
          ),
          _weiter,
        ];
      },
    );
  }
}
