import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
import '../../data/vertraege_repository.dart';
import '../../domain/konten/konten.dart';
import '../../domain/konten/kontostand.dart';
import '../design/tokens.dart';
import '../kredite/kredite_anbieter.dart';
import '../kredite/kreditzahlung_dialog.dart';
import '../shell/modulkuerzel.dart';
import '../vertraege/vertraege_anbieter.dart';
import '../vertraege/zahlung_dialog.dart';
import '../widgets/datentabelle.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import '../widgets/zeitraumwahl.dart';
import '../widgets/zweizeilig.dart';
import 'abgleich_dialog.dart';
import 'buchung_dialog.dart';
import 'gegenbuchungstexte.dart';
import 'haushaltsbuch_anbieter.dart';
import 'konten_anbieter.dart';
import 'konto_dialog.dart';
import 'kontoimport_anbieter.dart';
import 'kontotexte.dart';

/// Ansicht eines Kontos: Kennzahlen, Hinweise und je Kalenderjahr die
/// Bewegungen mit laufendem Stand und die Abgleiche. Die Seite rollt als
/// Ganzes.
class Kontoansicht extends ConsumerStatefulWidget {
  const Kontoansicht({super.key, required this.kontoId, required this.onZurueck});

  final int kontoId;

  /// Zurück zur Liste der Konten.
  final VoidCallback onZurueck;

  @override
  ConsumerState<Kontoansicht> createState() => _KontoansichtState();
}

class _KontoansichtState extends ConsumerState<Kontoansicht> {
  /// Das gezeigte Kalenderjahr; zuerst das des Stichtags.
  late int _jahr = ref.read(stichtagProvider).year;

  Future<void> _zeige(Widget dialog) => showDialog<void>(context: context, builder: (_) => dialog);

  void _abgleichen() => _zeige(AbgleichDialog(kontoId: widget.kontoId));

  @override
  Widget build(BuildContext context) {
    final staende = ref.watch(kontostaendeProvider);
    if (staende.hasError) {
      return Center(child: Text('Das Konto konnte nicht geladen werden: ${staende.error}'));
    }
    if (!staende.hasValue) return const Center(child: CircularProgressIndicator());
    final info = staende.requireValue[widget.kontoId];
    if (info == null) {
      // Das Konto gibt es nicht mehr: zurück zur Liste.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onZurueck();
      });
      return const SizedBox.shrink();
    }

    final k = info.konto;
    final anfang = info.anfang;
    final stichtag = ref.watch(stichtagProvider);
    final personennamen = ref.watch(personennamenProvider);
    final konten = ref.watch(kontenProvider).value ?? const <KontoZeile>[];
    final buchungswert = ref.watch(buchungenProvider);
    final buchungen = {
      for (final b in buchungswert.value ?? const <BuchungZeile>[]) b.id: b,
    };
    final zahlungen = {
      for (final z in ref.watch(alleZahlungenProvider).value ?? const <ZahlungZeile>[]) z.id: z,
    };
    final abgleiche = {
      for (final a in ref.watch(kontoabgleicheProvider).value ?? const <KontoabgleichZeile>[])
        a.id: a,
    };
    final vertraege = ref.watch(vertragsuebersichtProvider).value;
    final kredite = ref.watch(kredituebersichtProvider).value;
    final import = ref.watch(kontoimportProvider);

    // Blättern reicht vom frühesten Jahr mit Anfangsdatum, Bewegung oder
    // Abgleich – auch vor dem Anfangsdatum, wo Bewegungen und Abgleiche ohne
    // Stand stehen – bis zum spätesten mit Bewegung oder Abgleich, mindestens
    // bis zum Jahr des Stichtags. Ein Anfangsdatum erst im neuen Jahr öffnet
    // dieses Jahr nicht.
    final jahre = [
      for (final b in info.bewegungen) b.datum.year,
      for (final a in info.abgleiche) a.datum.year,
    ];
    final letztesJahr = jahre.fold(stichtag.year, math.max);
    final erstesJahr = [if (anfang != null) anfang.am.year, ...jahre].fold(letztesJahr, math.min);
    final jahr = _jahr.clamp(erstesJahr, letztesJahr);

    final zeilen = kontojahr(anfang, info.bewegungen, info.abgleiche, jahr);
    final vorAnfang = anfang != null && anfang.am.year > jahr;

    final untertitel = [
      k.art,
      inhaberAnzeige(k.inhaber, personennamen),
      if (k.hauptkonto) 'Hauptkonto',
      if (k.bestand) 'Konto aus der Umstellung',
      if (k.geschlossenAm case final geschlossen?) 'geschlossen am ${datumText(geschlossen)}',
    ].join(' · ');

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
              onPressed: widget.onZurueck,
              icon: const Icon(Icons.chevron_left, size: 20),
              label: const Text('Alle Konten'),
            ),
          ),
          const SizedBox(height: Mass.abstand16),
          // Strg+N gleicht hier ab; ein Suchfeld gibt es nicht.
          Modulkuerzel(
            onNeu: _abgleichen,
            onSuchen: null,
            child: Modulkopf(
              titel: k.name,
              untertitel: untertitel,
              aktionen: [
                OutlinedButton(
                  onPressed: () => _zeige(KontoDialog(bisher: k)),
                  child: const Text('Bearbeiten'),
                ),
                // Auch ein geschlossenes Konto lässt sich abgleichen.
                FilledButton(onPressed: _abgleichen, child: const Text('Abgleichen …')),
              ],
            ),
          ),
          const SizedBox(height: Mass.abstand16),
          _Kennzahlen(info: info, stichtag: stichtag),
          for (final band in _baender(info, import, buchungswert)) ...[
            const SizedBox(height: Mass.abstand16),
            band,
          ],
          const SizedBox(height: Mass.abstand16),
          Align(
            alignment: Alignment.centerLeft,
            child: Zeitraumwahl(
              text: '$jahr',
              onZurueck: jahr <= erstesJahr ? null : () => setState(() => _jahr = jahr - 1),
              onWeiter: jahr >= letztesJahr ? null : () => setState(() => _jahr = jahr + 1),
            ),
          ),
          const SizedBox(height: Mass.abstand16),
          _Kontotabelle(
            zeilen: zeilen,
            mitStand: anfang != null,
            leerText: vorAnfang
                ? _vorAnfangText(anfang.am)
                : 'Keine Bewegungen in $jahr',
            fussText: vorAnfang
                ? _vorAnfangText(anfang.am)
                : zeilen.length == 1 && zeilen.single is Startzeile
                    ? 'Keine Bewegungen in $jahr'
                    : null,
            buchungen: buchungen,
            zahlungen: zahlungen,
            konten: konten,
            onTap: (zeile) =>
                _oeffne(zeile, k, buchungen, zahlungen, abgleiche, vertraege, kredite),
          ),
        ],
      ),
    );
  }

  /// Die Bänder über der Tabelle, von oben nach unten.
  List<Widget> _baender(
    Kontostandinfo info,
    AsyncValue<Kontoimportuebersicht> import,
    AsyncValue<List<BuchungZeile>> buchungen,
  ) {
    final k = info.konto;
    final anfang = info.anfang;
    void bearbeiten() => _zeige(KontoDialog(bisher: k));
    final gleich = info.gleicheAbweichungCent;
    final abAnfang = anfang == null
        ? const <Kontoabgleich>[]
        : [
            for (final a in info.abgleiche)
              if (!a.datum.isBefore(anfang.am)) a,
          ];
    // Ohne gelesene Importliste gibt es keine Zahl offener Zeilen.
    final offene = anfang == null ||
            abAnfang.isEmpty ||
            import.isLoading ||
            import.hasError ||
            !import.hasValue
        ? null
        : offeneImportzeilen(
            import.requireValue,
            kontoId: k.id,
            ab: anfang.am,
            bis: abAnfang.first.datum,
          );
    return [
      if (anfang == null)
        Hinweisband(
          typ: StatusTyp.info,
          text: k.bestand
              ? umstellungskontoText(k.name)
              : 'Trag einen Anfangsstand ein, dann rechnet das Konto einen Stand.',
          aktion: 'Bearbeiten',
          onAktion: bearbeiten,
        ),
      if (anfang != null && info.davor > 0)
        Hinweisband(typ: StatusTyp.info, text: davorText(info.davor, anfang.am)),
      if (k.geschlossenAm case final geschlossen? when info.nachSchliessung > 0)
        Hinweisband(
          typ: StatusTyp.info,
          text: nachSchliessungText(info.nachSchliessung, geschlossen),
        ),
      if (anfang != null && gleich != null && abAnfang.isNotEmpty)
        Hinweisband(
          typ: StatusTyp.info,
          text: gleicheAbweichungText(abAnfang.length, gleich, abAnfang.first.datum),
          zusatz: offene == null ? null : gleicheAbweichungZusatz(offene),
          aktion: 'Anfangsstand prüfen',
          // Stehen bis zum ersten Abgleich noch Umsätze in der Importliste,
          // erklären vielleicht sie die Abweichung – dann kein Vorschlag.
          onAktion: () => _zeige(KontoDialog(
            bisher: k,
            anfangsstandVorschlag:
                offene == 0 ? (centVon(anfang.stand) + gleich) / 100 : null,
          )),
        ),
      if (_kartenabrechnungFehlt(info, buchungen))
        Hinweisband(typ: StatusTyp.info, text: kartenabrechnungText(k.name)),
    ];
  }

  /// Ob die Kreditkarte noch niemand als Gegenkonto nennt – weder ein
  /// Stichwort noch eine Buchung: Dann steht die Abbuchung ihrer Abrechnung
  /// vom Girokonto wohl noch als Ausgabe da. Nur für eine offene Kreditkarte mit
  /// Anfangsstand, ab zwei Konten. Solange Stichwörter oder Buchungen laden
  /// oder einen Fehler haben, ist nichts sicher – dann kein Band.
  bool _kartenabrechnungFehlt(Kontostandinfo info, AsyncValue<List<BuchungZeile>> buchungen) {
    final k = info.konto;
    if (k.art != kontoartKreditkarte || k.geschlossenAm != null || info.anfang == null) {
      return false;
    }
    if (!ref.watch(mehrereKontenProvider)) return false;
    final stichworte = ref.watch(stichwortzeilenProvider);
    for (final quelle in [stichworte, buchungen]) {
      if (quelle.isLoading || quelle.hasError || !quelle.hasValue) return false;
    }
    return !stichworte.requireValue.any((s) => s.gegenkontoId == k.id) &&
        !buchungen.requireValue.any((b) => b.gegenkontoId == k.id);
  }

  /// Öffnet zu einer Zeile, was sie bearbeitet; „Stand am 31.12.“ öffnet
  /// nichts, ebenso eine Zahlung, solange ihre Verträge oder Kredite laden.
  void _oeffne(
    Kontozeile zeile,
    KontoZeile konto,
    Map<int, BuchungZeile> buchungen,
    Map<int, ZahlungZeile> zahlungen,
    Map<int, KontoabgleichZeile> abgleiche,
    List<VertragMitStand>? vertraege,
    List<KreditMitStand>? kredite,
  ) {
    switch (zeile) {
      case Startzeile(anfangsstand: true):
        _zeige(KontoDialog(bisher: konto));
      case Startzeile():
        return;
      case Abgleichzeile(:final abgleich):
        final bisher = abgleiche[abgleich.id];
        if (bisher != null) _zeige(AbgleichDialog(kontoId: konto.id, bisher: bisher));
      case Bewegungszeile(:final bewegung) when !bewegung.zahlung:
        final b = buchungen[bewegung.id];
        if (b != null) _zeige(BuchungDialog(bisher: b, vorgabeDatum: b.datum));
      case Bewegungszeile(:final bewegung):
        final z = zahlungen[bewegung.id];
        if (z == null) return;
        if (z.zahlungsart == zahlungsartVertrag) {
          if (vertraege != null) _zeige(ZahlungDialog(vertraege: vertraege, bisher: z));
        } else if (kredite != null) {
          _zeige(KreditzahlungDialog(kredite: kredite, bisher: z));
        }
    }
  }
}

String _vorAnfangText(DateTime am) =>
    'Vor dem Anfangsstand am ${datumText(am)} rechnet das Konto keinen Stand.';

/// Die vier Kennzahlen über den Bändern.
class _Kennzahlen extends StatelessWidget {
  const _Kennzahlen({required this.info, required this.stichtag});

  final Kontostandinfo info;
  final DateTime stichtag;

  @override
  Widget build(BuildContext context) {
    final anfang = info.anfang;
    final stand = info.standHeute;
    final bis = info.abgestimmtBis;
    final eingelesen = info.eingelesenBis;
    final karten = [
      KpiKarte(
        bezeichnung: 'Kontostand',
        wert: stand == null ? '–' : euro(stand),
        zusatz: stand == null ? 'kein Anfangsstand' : 'am ${datumText(stichtag)}',
      ),
      if (info.abweichungen.isEmpty)
        KpiKarte(
          bezeichnung: 'Abgestimmt bis',
          wert: bis == null ? '–' : datumText(bis),
          zusatz: info.abgestimmtBisAnfang ? '(Anfangsstand)' : '',
        )
      else
        KpiKarte(
          bezeichnung: 'Abgestimmt bis',
          wert: bis == null ? '–' : datumText(bis),
          // Stimmt schon der erste Abgleich nicht, gilt nur der Anfangsstand.
          zusatz: info.abgestimmtBisAnfang
              ? '(Anfangsstand) · ${abweichungChip(info.abweichungen)}'
              : abweichungChip(info.abweichungen),
          zusatzFarbe: AppFarben.statusWarnung,
        ),
      KpiKarte(
        bezeichnung: 'Anfangsstand',
        wert: anfang == null ? '–' : euro(anfang.stand),
        zusatz: anfang == null ? 'noch nicht eingetragen' : 'am ${datumText(anfang.am)}',
      ),
      KpiKarte(
        bezeichnung: 'Eingelesen bis',
        wert: eingelesen == null ? '–' : datumText(eingelesen.bis),
        zusatz: eingelesen?.datei ?? '',
      ),
    ];
    return Row(
      children: [
        for (final (i, karte) in karten.indexed) ...[
          if (i > 0) const SizedBox(width: Mass.abstand16),
          Expanded(child: karte),
        ],
      ],
    );
  }
}

/// Die Zeilen eines Jahres; Anfangsstand, Jahresanfang und Abgleiche liegen
/// auf abgesetzter Fläche.
class _Kontotabelle extends StatelessWidget {
  const _Kontotabelle({
    required this.zeilen,
    required this.mitStand,
    required this.leerText,
    required this.fussText,
    required this.buchungen,
    required this.zahlungen,
    required this.konten,
    required this.onTap,
  });

  final List<Kontozeile> zeilen;

  /// Ohne Anfangsstand gibt es keinen Stand und keine Spalte dafür.
  final bool mitStand;
  final String leerText;
  final String? fussText;
  final Map<int, BuchungZeile> buchungen;
  final Map<int, ZahlungZeile> zahlungen;
  final List<KontoZeile> konten;
  final ValueChanged<Kontozeile> onTap;

  /// Die andere Seite einer Umbuchung, „an …“ bzw. „von …“.
  String _gegenseite(BuchungZeile b, {required bool abgang}) {
    final id = b.gegenkontoId;
    if (id == null || id == gegenkontoKeines) {
      return abgang ? 'an nicht geführtes Konto' : 'von nicht geführtem Konto';
    }
    final gegen = konten.where((k) => k.id == id).firstOrNull;
    if (gegen == null) return abgang ? 'an unbekanntes Konto' : 'von unbekanntem Konto';
    return abgang ? 'an ${gegen.name}' : 'von ${gegen.name}';
  }

  /// Beschreibung und Art einer Bewegung.
  (String, Widget) _bewegung(Kontobewegung bewegung) {
    if (!bewegung.zahlung) {
      final b = buchungen[bewegung.id];
      if (b == null) return ('', const SizedBox.shrink());
      final unten = switch (b.typ) {
        buchungstypUmbuchungAbgang => _gegenseite(b, abgang: true),
        buchungstypUmbuchungZugang => _gegenseite(b, abgang: false),
        _ => b.kategorie,
      };
      return (b.beschreibung, Zweizeilig(b.typ, unten));
    }
    final z = zahlungen[bewegung.id];
    if (z == null) return ('', const SizedBox.shrink());
    final beschreibung = z.notiz.trim().isEmpty ? z.zuordnung : z.notiz;
    return (beschreibung, Zweizeilig(z.zahlungsart, z.zuordnung));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    Widget einzeilig(String inhalt, TextStyle? stil) =>
        Text(inhalt, maxLines: 1, overflow: TextOverflow.ellipsis, style: stil);
    String standText(double? stand) => stand == null ? '–' : euro(stand);

    return Datentabelle(
      // Die Seite rollt als Ganzes.
      rollend: false,
      mindestbreite: 960,
      leerText: leerText,
      fussText: fussText,
      spalten: [
        const Tabellenspalte('Datum', breite: 92),
        const Tabellenspalte('Beschreibung'),
        const Tabellenspalte('Art', breite: 260),
        const Tabellenspalte('Betrag', breite: 120, rechts: true),
        if (mitStand) const Tabellenspalte('Stand', breite: 120, rechts: true),
      ],
      zeilen: zeilen.length,
      hervorgehoben: (i) => zeilen[i] is! Bewegungszeile,
      onTap: (i) => onTap(zeilen[i]),
      zellen: (context, i) {
        final (DateTime datum, String beschreibung, Widget art, String betrag, String stand) =
            switch (zeilen[i]) {
          Startzeile(:final datum, :final stand, anfangsstand: true) => (
              datum,
              'Anfangsstand',
              // Lieber zwei Zeilen als ein abgeschnittenes Datum.
              Text(
                'Stand laut Bank am Ende des ${datumText(plusTage(datum, -1))}',
                maxLines: 2,
                style: normal,
              ),
              '–',
              standText(stand),
            ),
          Startzeile(:final datum, :final stand) => (
              datum,
              'Stand am 31.12.${datum.year - 1}',
              const SizedBox.shrink(),
              '–',
              standText(stand),
            ),
          Abgleichzeile(:final abgleich, :final rechnerisch, :final abweichungCent) => (
              abgleich.datum,
              'Abgleich',
              _abgleichArt(abgleich, abweichungCent),
              '–',
              standText(rechnerisch),
            ),
          Bewegungszeile(:final bewegung, :final stand) => () {
              final (beschreibung, art) = _bewegung(bewegung);
              return (
                bewegung.datum,
                beschreibung,
                art,
                euroMitVorzeichen(bewegung.betrag),
                standText(stand),
              );
            }(),
        };
        return [
          Text(datumText(datum), style: sekundaer),
          einzeilig(beschreibung, betont),
          art,
          Text(betrag, style: normal),
          if (mitStand) Text(stand, style: betont),
        ];
      },
    );
  }

  /// „Laut Bank …“ und darunter, wie der Abgleich zum rechnerischen Stand
  /// passt.
  Widget _abgleichArt(Kontoabgleich abgleich, int? cent) {
    final oben = 'Laut Bank ${euro(abgleich.kontostand)}';
    if (cent == null) {
      return Zweizeilig(
        oben,
        mitStand ? 'vor dem Anfangsstand – ohne Vergleich' : 'kein Anfangsstand',
      );
    }
    if (cent == 0) return Zweizeilig(oben, 'stimmt');
    final betrag = euro(cent.abs() / 100);
    return Zweizeilig(
      oben,
      cent > 0 ? '$betrag mehr als gerechnet' : '$betrag weniger als gerechnet',
      untenFarbe: AppFarben.statusWarnung,
    );
  }
}
