import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/excel/runden.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/vertraege_repository.dart';
import '../../domain/konten/konten.dart';
import '../../domain/vertraege/vertragsfristen.dart';
import '../../domain/vertraege/zahlungscheck.dart';
import '../design/tokens.dart';
import '../einstellungen/einstellung_dialoge.dart' show anzahlText;
import '../haushaltsbuch/konten_anbieter.dart';
import '../shell/modulkuerzel.dart';
import '../widgets/datentabelle.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import '../widgets/tabellenkopf.dart';
import '../widgets/verlaufskarte.dart';
import 'beitragsverlauf_karte.dart';
import 'vertrag_status.dart';
import 'vertraege_anbieter.dart';

/// Breite der Notizkarte neben dem Beitragsverlauf.
const double _notizbreite = 360;

/// Ansicht eines Vertrags nach dem Figma-Screen „Vertrag · Detail“: Kopf,
/// Fristen und Zahlungscheck, Kennzahlen, Beitragsverlauf, Notiz und die
/// erfassten Zahlungen. Die Seite rollt als Ganzes, weil der Beitragsverlauf
/// so hoch ist wie seine Zeilen.
class VertragDetail extends ConsumerWidget {
  const VertragDetail({
    super.key,
    required this.vertrag,
    required this.onZurueck,
    required this.onBearbeiten,
    required this.onZahlung,
    required this.onZahlungBearbeiten,
  });

  final VertragMitStand vertrag;
  final VoidCallback onZurueck;

  /// Öffnet den Vertragsdialog für diesen Vertrag.
  final VoidCallback onBearbeiten;

  /// Öffnet „Zahlung erfassen“ mit diesem Vertrag.
  final VoidCallback onZahlung;

  /// Eine Zeile der Zahlungstabelle wurde angetippt.
  final ValueChanged<ZahlungZeile> onZahlungBearbeiten;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = vertrag;
    final w = v.vertrag;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(Mass.abstand24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              // Der Pfeil steht bündig über dem Titel.
              style: TextButton.styleFrom(
                padding: const EdgeInsets.only(right: Mass.abstand12),
                minimumSize: const Size(0, 36),
              ),
              onPressed: onZurueck,
              icon: const Icon(Icons.chevron_left, size: 20),
              label: const Text('Alle Verträge'),
            ),
          ),
          const SizedBox(height: Mass.abstand16),
          // Strg+N erfasst hier eine Zahlung; ein Suchfeld gibt es nicht.
          Modulkuerzel(
            onNeu: onZahlung,
            onSuchen: null,
            child: Modulkopf(
              titel: w.name,
              // Ein Enddatum steht nicht hier, weil der Chip es schon nennt.
              untertitel: [
                w.anbieter,
                if (w.vertragsnummer.isNotEmpty) 'Nr. ${w.vertragsnummer}',
                w.kategorie,
                w.status,
              ].where((teil) => teil.isNotEmpty).join(' · '),
              aktionen: [
                OutlinedButton(onPressed: onBearbeiten, child: const Text('Bearbeiten')),
                FilledButton.icon(
                  onPressed: onZahlung,
                  icon: const Icon(Icons.add, size: 20),
                  label: const Text('Zahlung erfassen'),
                ),
              ],
            ),
          ),
          const SizedBox(height: Mass.abstand16),
          _Statuszeile(vertrag: v),
          const SizedBox(height: Mass.abstand16),
          Row(
            children: [
              for (final (i, (bezeichnung, wert, zusatz)) in _kennzahlen(v).indexed) ...[
                if (i > 0) const SizedBox(width: Mass.abstand16),
                Expanded(child: KpiKarte(bezeichnung: bezeichnung, wert: wert, zusatz: zusatz)),
              ],
            ],
          ),
          const SizedBox(height: Mass.abstand16),
          LayoutBuilder(
            builder: (context, platz) {
              final verlauf = BeitragsverlaufKarte(vertrag: v, onAusgangswert: onBearbeiten);
              final notiz = _Notizkarte(notiz: w.notizText);
              // Nebeneinander nur, solange der Beitragsverlauf neben der
              // Notiz ganz Platz hat; sonst stehen beide untereinander.
              final nebeneinander =
                  Verlaufskarte.mindestbreite(320) + Mass.abstand16 + _notizbreite;
              if (platz.maxWidth < nebeneinander) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [verlauf, const SizedBox(height: Mass.abstand16), notiz],
                );
              }
              // Die Notiz ist so hoch wie ihr Text, nicht so hoch wie der
              // Beitragsverlauf.
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: verlauf),
                  const SizedBox(width: Mass.abstand16),
                  SizedBox(width: _notizbreite, child: notiz),
                ],
              );
            },
          ),
          const SizedBox(height: Mass.abstand16),
          _Zahlungstabelle(
            zeilen: ref.watch(vertragszahlungszeilenProvider(w.id)),
            onTap: onZahlungBearbeiten,
          ),
        ],
      ),
    );
  }
}

/// Die drei Kennzahlen: letzte Zahlung, Gezahltes im Planjahr gegen das
/// Soll und die nächste Fälligkeit – Bezeichnung, Wert und Zusatz.
List<(String, String, String)> _kennzahlen(VertragMitStand v) {
  final z = v.zahlungen;
  final lauf = v.lauf;

  final String letzteWert;
  final String letzteZusatz;
  final letzte = z.letzteZahlung;
  if (letzte == null) {
    letzteWert = '–';
    letzteZusatz = 'noch keine Zahlung erfasst';
  } else {
    letzteWert = euro(z.letzterBetrag!);
    final am = 'am ${datumText(letzte)}';
    final a = z.abweichung;
    // Dasselbe Urteil wie der Chip: Innerhalb der erlaubten Abweichung gilt
    // die Zahlung als vereinbart, die Abweichung wird trotzdem genannt.
    if (a == null) {
      letzteZusatz = am;
    } else if (weichtAb(a, toleranz: v.vertrag.betragstoleranz)) {
      letzteZusatz = '$am · ${euroMitVorzeichen(a)} zum Vertrag';
    } else if (a.abs() <= 0.009) {
      letzteZusatz = '$am · wie vereinbart';
    } else {
      letzteZusatz = '$am · wie vereinbart (${euroMitVorzeichen(a)})';
    }
  }

  final String gezahltZusatz;
  if (lauf.zaehlt) {
    final soll = lauf.sollImPlanjahr;
    final differenz = round(z.gezahltImPlanjahr - soll, 2);
    // Ein gerundetes −0,0 würde als „-0,00 €“ erscheinen.
    gezahltZusatz =
        'Soll ${euro(soll)} · ${euroMitVorzeichen(differenz == 0 ? 0.0 : differenz)}';
  } else {
    gezahltZusatz = 'ohne Soll – gekündigt ohne Enddatum';
  }

  final faellig = z.naechsteFaelligkeit;
  return [
    ('Letzte Zahlung', letzteWert, letzteZusatz),
    ('Gezahlt ${lauf.planjahr}', euro(z.gezahltImPlanjahr), gezahltZusatz),
    (
      'Nächste Fälligkeit',
      faellig == null ? '–' : datumText(faellig),
      faellig == null ? 'keine Fälligkeit berechnet' : v.vertrag.intervall,
    ),
  ];
}

/// Chips der Liste, „Kündigen bis“, die Kündigungsfrist als Text und die
/// Knöpfe, mit denen sich eine verstrichene Frist als geprüft festhalten
/// oder die Prüfung zurücknehmen lässt.
class _Statuszeile extends ConsumerWidget {
  const _Statuszeile({required this.vertrag});

  final VertragMitStand vertrag;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = vertrag;
    final fristen = v.fristen;
    final stil = Theme.of(context)
        .textTheme
        .bodyMedium
        ?.copyWith(color: AppFarben.textSekundaer);
    final (fristTyp, fristText) = fristChip(v);
    final (zahlungTyp, zahlungText) = zahlungChip(v.zahlungen.check);
    final kuendigenBis = fristen.kuendigenBis;
    final repo = ref.read(vertraegeRepositoryProvider);

    return Wrap(
      spacing: Mass.abstand12,
      runSpacing: Mass.abstand8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        StatusChip(typ: fristTyp, text: fristText),
        StatusChip(typ: zahlungTyp, text: zahlungText),
        if (fristen.fristOffen && kuendigenBis != null)
          Text('Kündigen bis ${datumText(kuendigenBis)}', style: stil),
        Text(
          fristen.hinweis == VertragsHinweis.gekuendigt
              ? 'Trage unter „Bearbeiten“ ein, wann der Vertrag endet.'
              : kuendigungsfristText(v.vertrag),
          style: stil,
        ),
        // Ohne Rückfrage: Die Zeile folgt danach dem gespeicherten Stand.
        if (fristPruefbar(v))
          TextButton(
            onPressed: () =>
                repo.fristGeprueftSetzen(v.vertrag.id, fristen.naechstesKuendbaresEnde),
            child: const Text('Frist geprüft – läuft weiter'),
          ),
        if (pruefungRuecknehmbar(v))
          TextButton(
            onPressed: () => repo.fristGeprueftSetzen(v.vertrag.id, null),
            child: const Text('Prüfung zurücknehmen'),
          ),
      ],
    );
  }
}

/// Die Notiz des Vertrags, ganz und mehrzeilig; bearbeitet wird sie im
/// Vertragsdialog.
class _Notizkarte extends StatelessWidget {
  const _Notizkarte({required this.notiz});

  final String notiz;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Mass.abstand20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Notiz', style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer)),
            const SizedBox(height: Mass.abstand12),
            Text(
              notiz.isEmpty ? 'Noch keine Notiz.' : notiz,
              style: text.bodyMedium?.copyWith(
                color: notiz.isEmpty ? AppFarben.textSekundaer : AppFarben.textPrimaer,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Der Name des Kontos einer Zahlung: ohne eigenes Konto das Konto aus der
/// Umstellung; „unbekanntes Konto“ für eine id, die es nicht gibt.
String _kontoname(ZahlungZeile z, List<KontoZeile> konten, int? bestand) {
  final id = bestand == null ? z.kontoId : kontoVon(z.kontoId, bestand);
  if (id == null) return '–';
  for (final k in konten) {
    if (k.id == id) return k.name;
  }
  return 'unbekanntes Konto';
}

/// Die Notiz einer Zahlung; eine Zahlung, die aufs Konto eingeht, trägt davor
/// den Chip „Eingang“.
Widget _notizzelle(ZahlungZeile z, TextStyle? stil) {
  final notiz = Text(z.notiz, maxLines: 1, overflow: TextOverflow.ellipsis, style: stil);
  if (z.zufluss != true) return notiz;
  const chip = Tooltip(
    message: 'Zählt auf dem Konto als Eingang. Restschuld und Ausgaben rechnen wie bisher.',
    child: StatusChip(typ: StatusTyp.info, text: 'Eingang'),
  );
  // In einer schmalen Spalte (kleines Fenster) kürzen Chip und Notiz beide, der Chip weniger,
  // statt über den Rand zu laufen; sonst behält der Chip seine Breite.
  return LayoutBuilder(
    builder: (context, platz) => Row(
      children: [
        if (platz.maxWidth < _schmaleNotiz) const Flexible(flex: 2, child: chip) else chip,
        const SizedBox(width: Mass.abstand8),
        Flexible(child: notiz),
      ],
    ),
  );
}

/// Unter dieser Breite der Notizspalte kürzt auch der Chip „Eingang“.
const _schmaleNotiz = 160.0;

/// Die erfassten Zahlungen des Vertrags, neueste zuerst; eine Zeile öffnet
/// „Zahlung bearbeiten“. Ab zwei Konten steht vor dem Betrag das Konto.
class _Zahlungstabelle extends ConsumerWidget {
  const _Zahlungstabelle({required this.zeilen, required this.onTap});

  /// `null`, solange die Zahlungen laden.
  final List<ZahlungZeile>? zeilen;
  final ValueChanged<ZahlungZeile> onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final zeilen = this.zeilen;
    final mitKonten = ref.watch(mehrereKontenProvider);
    final konten = ref.watch(kontenProvider).value ?? const <KontoZeile>[];
    final bestand = ref.watch(bestandskontoProvider).value?.id;
    if (zeilen == null) {
      return const Padding(
        padding: EdgeInsets.all(Mass.abstand32),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final text = Theme.of(context).textTheme;
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    return Datentabelle(
      zeilenhoehe: 44,
      kopfhoehe: 40,
      rollend: false,
      // Drei Spalten brauchen wenig Platz: Erst in einem sehr schmalen Fenster
      // lässt sich die Tabelle waagerecht verschieben.
      mindestbreite: 640,
      kopf: Tabellenkopf('Zahlungen', anzahlText(zeilen.length, 'Zahlung', 'Zahlungen')),
      leerText: 'Für diesen Vertrag ist noch keine Zahlung erfasst.',
      spalten: [
        const Tabellenspalte('Datum', breite: 92),
        if (mitKonten) const Tabellenspalte('Konto', breite: 140),
        const Tabellenspalte('Betrag', breite: 100, rechts: true),
        const Tabellenspalte('Notiz'),
      ],
      zeilen: zeilen.length,
      onTap: (i) => onTap(zeilen[i]),
      zellen: (context, i) {
        final z = zeilen[i];
        return [
          Text(datumText(z.datum), style: normal),
          if (mitKonten)
            Text(
              _kontoname(z, konten, bestand),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: sekundaer,
            ),
          Text(euro(z.betrag), style: betont),
          _notizzelle(z, normal),
        ];
      },
    );
  }
}
