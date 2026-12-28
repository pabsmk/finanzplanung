import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart' show NebenkostenpositionZeile;
import '../../domain/nebenkosten/kostenkatalog.dart' show Kataloghinweis;
import '../../domain/nebenkosten/nebenkosten.dart';
import '../../domain/nebenkosten/nebenkostenfristen.dart';
import '../../domain/nebenkosten/nebenkostensummen.dart';
import '../../domain/nebenkosten/nebenkostentexte.dart';
import '../../domain/nebenkosten/summentexte.dart';
import '../../domain/nebenkosten/wohnung.dart';
import '../design/tokens.dart';
import '../termine/termin_dialog.dart';
import '../termine/titelhinweis.dart';
import '../widgets/datentabelle.dart';
import '../widgets/hinweisband.dart';
import '../widgets/infozeichen.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/modulkopf.dart';
import '../widgets/ohne_tastenwiederholung.dart';
import '../widgets/status_chip.dart';
import '../widgets/tabellenkopf.dart';
import '../widgets/zweizeilig.dart';
import 'abrechnungskarten.dart';
import 'abrechnungsliste.dart';
import 'nebenkosten_anbieter.dart';
import 'nebenkosten_dialoge.dart';
import 'nebenkostenabrechnung_dialoge.dart';
import 'wohnungen_anbieter.dart';
import 'wohnungsleiste.dart' show Wohnungszeile;

/// Änderung gegenüber dem Vorjahr mit Vorzeichen, z. B. `+3,7 %`.
String _veraenderung(double? v) =>
    v == null ? '–' : '${v > 0 ? '+' : ''}${prozent(v, nachkommastellen: 1)}';

/// Was der Bereich gerade zeigt.
sealed class _Stand {
  const _Stand();
}

final class _Laedt extends _Stand {
  const _Laedt();
}

/// Es lässt sich nichts zeigen. [abrechnungId] ist die einzige Abrechnung, wenn sie
/// selbst der Grund ist: Dann hilft es, sie zu löschen.
final class _Gescheitert extends _Stand {
  const _Gescheitert(this.fehler, {this.abrechnungId});

  final Object? fehler;
  final int? abrechnungId;
}

final class _Gelesen extends _Stand {
  const _Gelesen(this.liste, this.wahl, this.gezeigt);

  final Abrechnungsliste liste;
  final Wohnungswahl wahl;

  /// Nummer der Abrechnung, die zu sehen ist; `null`: die Liste oder, ohne jede, der
  /// leere Zustand.
  final int? gezeigt;
}

/// Kennzahlen und Inhalt stehen an verschiedenen Stellen der Seite und müssen
/// dasselbe zeigen.
final _standProvider = Provider<_Stand>((ref) {
  final gezeigte = ref.watch(gezeigteAbrechnungenProvider);
  final wahl = ref.watch(wohnungswahlProvider).value;
  final gewaehlt = ref.watch(nebenkostenwahlProvider);
  if (gezeigte.hasError) {
    final unlesbare = [
      for (final a in ref.watch(nichtLesbareAbrechnungenProvider).value ??
          const <NichtLesbareAbrechnung>[])
        if (wahl != null && wahl.zeigt(a.wohnungId)) a,
    ];
    if (unlesbare.length < 2) {
      return _Gescheitert(gezeigte.error, abrechnungId: unlesbare.firstOrNull?.id);
    }
    // Keine lässt sich lesen: Jede steht mit ihrem Grund in der Liste.
    return _Gelesen(
      Abrechnungsliste(
        nichtLesbare: unlesbare,
        staende: [
          for (final a in unlesbare)
            UnlesbareNebenkosten(
              id: a.id,
              wohnungId: a.wohnungId,
              berichtigtId: unlesbare.where((b) => b.ersetztDurchId == a.id).firstOrNull?.id,
              fehler: a.fehler,
            ),
        ],
      ),
      wahl!,
      switch (gewaehlt) {
        EineGewaehlt(:final id) when unlesbare.any((a) => a.id == id) => id,
        _ => null,
      },
    );
  }
  final liste = gezeigte.value;
  if (liste == null || wahl == null) return const _Laedt();
  return _Gelesen(
    liste,
    wahl,
    gezeigteAbrechnung(
      liste,
      gewaehlt,
      alleWohnungen: wahl.mehrere && wahl.gewaehlt == null,
    ),
  );
});

/// Bezeichnung, Wert und Zusatz einer Kennzahl.
typedef _Kennzahl = (String bezeichnung, String wert, String zusatz);

/// Die vier Kennzahlen des Bereichs Nebenkosten (Figma: „Kennzahlen“): der gezeigten
/// Abrechnung oder aller zusammen. Der Abstand darunter gehört dazu: Gibt es keine,
/// bleibt auch er weg.
class NebenkostenKennzahlen extends ConsumerWidget {
  const NebenkostenKennzahlen({super.key});

  static const _unlesbar = <_Kennzahl>[
    ('Abrechenbare Kosten', '–', ''),
    ('Vorauszahlungen', '–', ''),
    ('Ergebnis', '–', ''),
    ('Rechnerische Vorauszahlung', '–', ''),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<_Kennzahl> kennzahlen;
    switch (ref.watch(_standProvider)) {
      case _Laedt():
        return const SizedBox(height: 118 + Mass.abstand24);
      case _Gescheitert() || _Gelesen(liste: Abrechnungsliste(leer: true)):
        return const SizedBox.shrink();
      case _Gelesen(liste: Abrechnungsliste(lesbare: [])):
        kennzahlen = _unlesbar;
      case _Gelesen(:final liste, gezeigt: null):
        kennzahlen = _derListe(liste, planjahr: ref.watch(planjahrProvider));
      case _Gelesen(:final liste, :final gezeigt?):
        kennzahlen = switch (liste.mit(gezeigt)?.ergebnis) {
          null => _unlesbar,
          final e => _derAbrechnung(e),
        };
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: Mass.abstand24),
      // Bricht in einer Karte etwas um, bleiben alle gleich hoch.
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, (bezeichnung, wert, zusatz)) in kennzahlen.indexed) ...[
              if (i > 0) const SizedBox(width: Mass.abstand16),
              Expanded(
                child: KpiKarte(
                  bezeichnung: bezeichnung,
                  wert: wert,
                  zusatz: zusatz,
                  umbrechen: true,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<_Kennzahl> _derAbrechnung(Nebenkostenergebnis e) {
    final eck = e.eckdaten;
    final kosten = kostenDerAbrechnung(e);
    final ergebnis = ergebnisDerAbrechnung(e);
    final rechnerisch = e.hatKosten && e.monate > 0 ? e.rechnerischeVorauszahlung : null;
    final monate = zahlKurz(e.monate);
    final monatsrechnung = '$monate ${monate == '1' ? 'Monat' : 'Monate'} × '
        '${euro(eck.vorauszahlungMonat)}';
    return [
      (
        'Abrechenbare Kosten',
        _oderStrich(kosten, euro),
        kosten == null
            ? 'noch nicht eingetragen'
            : switch (eck.wohnform) {
                Wohnform.miete => 'dein Anteil ohne Herausgerechnetes',
                Wohnform.eigentumswohnung => 'Kostenanteil und Rücklage',
                Wohnform.eigenheim => 'dein Anteil',
              },
      ),
      (
        eck.istHausgeld ? 'Vorschüsse' : 'Vorauszahlungen',
        hatVorauszahlung(e) ? euro(e.vorauszahlungen) : '–',
        !hatVorauszahlung(e)
            // Ohne Zeitraum zählt ein monatlicher Betrag nicht, eingetragen ist er trotzdem.
            ? (eck.vorauszahlungMonat == 0 ? 'keine eingetragen' : monatsrechnung)
            : eck.istHausgeld
                ? 'beschlossene Vorschüsse'
                : eck.wohnform == Wohnform.miete && eck.vorauszahlungAngerechnet != null
                    ? 'laut Abrechnung angerechnet'
                    : eck.vorauszahlungSumme != null
                        ? 'für den Zeitraum vereinbart'
                        : monatsrechnung,
      ),
      (
        'Ergebnis',
        ergebnis ?? '–',
        ergebnis == null
            ? 'noch kein Ergebnis'
            : [ergebnisHerkunft(e), ?eigenerTeil(e)].join(' · '),
      ),
      if (!eck.istHausgeld)
        (
          'Rechnerische Vorauszahlung',
          _oderStrich(rechnerisch, euro),
          rechnerisch == null ? 'noch nicht zu rechnen' : 'pro Monat, auf 5\u00A0€ aufgerundet',
        )
      else if (eck.vorauszahlungAngerechnet == null)
        ('Rückstand', '–', 'gezahlte Vorschüsse nicht eingetragen')
      else if (e.rueckstand > 0)
        ('Rückstand', euro(e.rueckstand), 'beschlossen, noch nicht gezahlt')
      else
        ('Rückstand', 'keiner', ''),
    ];
  }

  List<_Kennzahl> _derListe(Abrechnungsliste liste, {required int? planjahr}) {
    final zaehlende = [...liste.zaehlende];
    final summe = laufendeSumme(liste.staende, planjahr: planjahr ?? 0)!;
    final ergebnis = summenergebnis(summe);
    // Ohne Ergebnis zählt eine Abrechnung auch bei den Vorauszahlungen nicht mit.
    final mitVorauszahlung = summe.abrechnungen
        .any((a) => a.ergebnis.ergebnisHaushalt != null && hatVorauszahlung(a.ergebnis));
    final jahr = ergebnis == null || summe.jahr == null ? '' : ' ${summe.jahr}';
    final ohneErgebnis =
        zaehlende.where((a) => a.ergebnis.ergebnisHaushalt == null).length;
    final offen = zaehlende.where((a) => a.ergebnis.eckdaten.erledigtAm == null).length;
    String anzahl(int n) => n == 1 ? '1 Abrechnung' : '$n Abrechnungen';
    // Von einer nicht lesbaren weiß niemand, wie weit sie ist.
    String vonAllen(int n, String keine) =>
        n == 0 && summe.unlesbar == 0 ? keine : 'von ${anzahl(zaehlende.length)}';
    return [
      (
        'Ergebnis$jahr',
        ergebnis ?? '–',
        [
          if (ergebnis == null)
            'noch kein Ergebnis'
          else if (summe.jahr == null)
            'ohne Zeitraum'
          else
            'aus ${anzahl(summe.mitErgebnis)}',
          if (ergebnis != null && summe.ohneBeschluss > 0) 'vorläufig',
          if (summe.unlesbar > 0) '${anzahl(summe.unlesbar)} nicht lesbar',
        ].join(' · '),
      ),
      (
        'Vorauszahlungen$jahr',
        mitVorauszahlung ? euro(summe.vorauszahlungen) : '–',
        mitVorauszahlung && rechnetMitAnteil(summe) ? 'mit eurem Anteil gerechnet' : '',
      ),
      ('Noch ohne Ergebnis', '$ohneErgebnis', vonAllen(ohneErgebnis, 'alle haben ein Ergebnis')),
      ('Prüfung offen', '$offen', vonAllen(offen, 'alle abgeschlossen')),
    ];
  }
}

/// [betrag] als Text; ein Strich, wenn er sich nicht rechnen lässt.
String _oderStrich(double? betrag, String Function(double) text) =>
    betrag == null ? '–' : text(betrag);

/// Was leise über den Abrechnungen steht: bei nur einer Wohnung ihre Zeile, dann
/// Zeiträume ohne Abrechnung mit dem Knopf zum Anlegen, und beim Hausgeld der Weg zu
/// einem eigenen Termin.
class _LeiseZeilen extends ConsumerWidget {
  const _LeiseZeilen(this.wahl, {required this.abstandDarunter});

  final Wohnungswahl wahl;

  /// Zum Inhalt; er fehlt mit den Zeilen.
  final double abstandDarunter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final leise = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final klein = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final stichtag = ref.watch(stichtagProvider);
    final erwartet = ref.watch(erwarteteAbrechnungenProvider).value ?? const [];

    Widget zeile(Wohnung wohnung, String satz, List<Widget> knoepfe, {String? info}) =>
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Wrap(
            spacing: Mass.abstand4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // Das Infozeichen bleibt am Satz; nur die Knöpfe brechen um.
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      wahl.mehrere && wahl.gewaehlt == null ? '${wohnung.name}: $satz' : satz,
                      style: leise,
                    ),
                  ),
                  if (info != null) Infozeichen(info),
                ],
              ),
              ...knoepfe,
            ],
          ),
        );

    Widget anlegen(ErwarteteAbrechnung e, {required bool mitArt}) => Tooltip(
          message: zeitraumText(e.von, e.bis),
          child: TextButton(
            onPressed: () => zeigeNeueAbrechnung(
              context,
              ref,
              wohnungId: e.wohnungId,
              art: e.art,
              von: e.von,
              bis: e.bis,
            ),
            child: Text(mitArt ? '${e.art.kurz} ${e.bis.year} anlegen' : 'Anlegen'),
          ),
        );

    final zeilen = <Widget>[
      // Ab zwei Wohnungen und nach einem Lesefehler steht oben die Leiste.
      if (wahl.fehler == null && !wahl.mehrere) const Wohnungszeile(),
    ];
    for (final wohnung in wahl.alle) {
      if (!wahl.zeigt(wohnung.id)) continue;
      final jeJahr = <int, List<ErwarteteAbrechnung>>{};
      for (final e in erwartet) {
        if (e.wohnungId == wohnung.id) (jeJahr[e.bis.year] ??= []).add(e);
      }
      for (final jahr in jeJahr.keys.toList()..sort()) {
        final fehlende = jeJahr[jahr]!;
        final abgelaufen = fehlende.where((e) => e.frist.abgelaufen(stichtag)).firstOrNull;
        zeilen.add(zeile(
          wohnung,
          keineAbrechnungText(fehlende)!,
          [for (final e in fehlende) anlegen(e, mitArt: fehlende.length > 1)],
        ));
        if (abgelaufen != null) {
          zeilen.addAll([
            Text(
              abrechnungFehltText(
                frist: abgelaufen.frist.tag,
                beendetAm: wohnung.beendetAm,
                stichtag: stichtag,
              ),
              style: klein,
            ),
            const SizedBox(height: Mass.abstand4),
            Text(textOhneGewaehr, style: klein),
            const SizedBox(height: Mass.abstand8),
          ]);
        }
      }
      if (wohnung.nutzung == Wohnform.eigentumswohnung && !wohnung.istBeendet) {
        zeilen.add(zeile(
          wohnung,
          'Termin für die nächste Hausgeldabrechnung:',
          [
            TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const TerminDialog(),
              ),
              child: const Text('Merktermin anlegen …'),
            ),
          ],
          info: textMerktermin,
        ));
      }
    }
    if (zeilen.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(bottom: abstandDarunter),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: zeilen),
    );
  }
}

/// Bereich „Nebenkosten“ nach dem Figma-Screen „Zähler & Nebenkosten ·
/// Nebenkosten“: die gezeigte Abrechnung oder die Liste aller.
class NebenkostenBereich extends ConsumerWidget {
  const NebenkostenBereich({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stand = ref.watch(_standProvider);
    if (stand is _Laedt) return const Center(child: CircularProgressIndicator());
    final wahl = ref.watch(wohnungswahlProvider).value;
    // Die Liste und die Auswahl rücken näher heran als Karten und Leerzustand.
    final mitListeOderAuswahl = switch (stand) {
      _Gelesen(:final liste, :final gezeigt) =>
        !liste.leer && (gezeigt == null || liste.staende.length > 1),
      _ => false,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (wahl != null)
          _LeiseZeilen(
            wahl,
            abstandDarunter: mitListeOderAuswahl ? Mass.abstand16 : Mass.abstand24,
          ),
        ...switch (stand) {
          _Laedt() => const [],
          _Gescheitert(:final fehler, :final abrechnungId) => [
              Text(
                'Die Nebenkostenabrechnung konnte nicht berechnet werden: '
                '${fehlerKurz(fehler ?? '')}',
              ),
              if (abrechnungId != null) ...[
                const SizedBox(height: Mass.abstand8),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: () => zeigeAbrechnungLoeschen(context, ref, abrechnungId),
                    child: const Text('Abrechnung löschen …'),
                  ),
                ),
              ],
            ],
          _Gelesen(liste: Abrechnungsliste(leer: true), :final wahl) => [
              _leer(context, ref, wahl),
            ],
          _Gelesen(:final liste, :final wahl, gezeigt: null) => [
              Abrechnungsuebersicht(liste: liste, wahl: wahl),
            ],
          _Gelesen(:final liste, :final wahl, :final gezeigt?) => [
              if (liste.staende.length > 1) ...[
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Abrechnungsauswahl(liste: liste, wahl: wahl, gewaehlt: gezeigt),
                ),
                const SizedBox(height: Mass.abstand24),
              ],
              ..._eine(context, ref, liste, gezeigt),
            ],
        },
      ],
    );
  }

  /// Zu der gezeigten Wohnung gibt es noch nichts.
  Widget _leer(BuildContext context, WidgetRef ref, Wohnungswahl wahl) {
    final gezeigte = wahl.laufende.where((w) => wahl.zeigt(w.id));
    if (gezeigte.isNotEmpty && gezeigte.every((w) => w.pauschale)) {
      return Text(
        textPauschale,
        style: Theme.of(context)
            .textTheme
            .bodyMedium
            ?.copyWith(color: AppFarben.textSekundaer),
      );
    }
    final alle = ref.watch(nebenkostenuebersichtProvider);
    final andere = alle.hasError || !(alle.value?.leer ?? true);
    final gewaehlt = wahl.gewaehlt;
    return Align(
      alignment: Alignment.topCenter,
      child: Leerzustand(
        icon: Icons.receipt_long_outlined,
        titel: gewaehlt != null && andere
            ? 'Zu „${gewaehlt.name}“ gibt es noch keine Abrechnung'
            : 'Noch keine Abrechnung',
        erklaerung: 'Trag die Abrechnung deines Vermieters oder deiner Verwaltung oder deine '
            'eigenen Hauskosten ein.',
        aktion: 'Neue Abrechnung',
        onAktion: () => zeigeNeueAbrechnung(context, ref, wohnungId: gewaehlt?.id),
        zweiteAktion: 'Übliche Kostenarten anlegen',
        onZweiteAktion: () => ersteAbrechnungAnlegen(context),
        sperrgrund: wahl.kannZuordnen ? null : wohnungenUnlesbarText,
      ),
    );
  }

  /// Die Abrechnung [id] mit dem Band darüber, das sagt, was an ihr nicht stimmt.
  List<Widget> _eine(BuildContext context, WidgetRef ref, Abrechnungsliste liste, int id) {
    final sicht = liste.mit(id);
    if (sicht == null) {
      final fehler = liste.nichtLesbare.where((a) => a.id == id).firstOrNull?.fehler;
      return [
        Hinweisband(
          typ: StatusTyp.kritisch,
          text: 'Diese Abrechnung lässt sich nicht lesen. (${fehlerKurz(fehler ?? '')})',
          aktion: 'Abrechnung löschen …',
          onAktion: () => zeigeAbrechnungLoeschen(context, ref, id),
        ),
      ];
    }
    final eck = sicht.ergebnis.eckdaten;
    return [
      if (!sicht.zaehlt) ...[
        Hinweisband(
          typ: StatusTyp.neutral,
          text: 'Diese Abrechnung zählt nicht mehr. Es gilt die berichtigte.',
          aktion: 'Berichtigte öffnen',
          onAktion: () =>
              ref.read(nebenkostenwahlProvider.notifier).waehle(liste.kette(id).last),
        ),
        const SizedBox(height: Mass.abstand16),
      ],
      if (eck.von == null || eck.bis == null) ...[
        Hinweisband(
          typ: StatusTyp.info,
          text: sicht.zeile == null
              ? 'Zeitraum und Vorauszahlung fehlen noch.'
              : 'Zeitraum fehlt noch.',
          aktion: 'Eckdaten eintragen',
          onAktion: () =>
              zeigeEckdaten(context, ref, id, stelle: Eckdatenstelle.zeitraum),
        ),
        const SizedBox(height: Mass.abstand16),
      ],
      EineAbrechnung(sicht: sicht),
    ];
  }
}

/// Karte „Kostenpositionen“ (Figma: „Tabelle/Nebenkostenzeile“): die Tabelle oder,
/// solange es keine Kostenart gibt, was dann zählt oder zu tun ist – alles unter
/// demselben Kopf mit „Neue Kostenart“.
class Kostenkarte extends ConsumerStatefulWidget {
  const Kostenkarte({super.key, required this.sicht});

  final Nebenkostenuebersicht sicht;

  @override
  ConsumerState<Kostenkarte> createState() => _KostenkarteState();
}

class _KostenkarteState extends ConsumerState<Kostenkarte> {
  /// Mit der ersten Kostenart tritt die Tabelle an die Stelle des Leerzustands. Der
  /// Knopf zieht mit um, sonst verlöre er dabei den Tastaturfokus.
  final _knopf = GlobalKey();

  void _oeffne([NebenkostenpositionZeile? bisher]) => showDialog<void>(
        context: context,
        builder: (_) => KostenpositionDialog(eckdatenId: widget.sicht.id, bisher: bisher),
      );

  @override
  Widget build(BuildContext context) {
    final sicht = widget.sicht;
    final eck = sicht.ergebnis.eckdaten;
    final kopf = Tabellenkopf(
      'Kostenpositionen',
      '',
      // Speichert die Eingabetaste im Dialog, liegt der Fokus wieder hier; die noch
      // gehaltene Taste öffnete ihn gleich noch einmal.
      aktion: OhneTastenwiederholung(
        key: _knopf,
        child: OutlinedButton.icon(
          onPressed: _oeffne,
          icon: const Icon(Icons.add, size: 20),
          label: const Text('Neue Kostenart'),
        ),
      ),
    );
    if (sicht.positionen.isNotEmpty) {
      // Auch eine Zeile öffnet einen Dialog und bekommt danach den Fokus zurück.
      return OhneTastenwiederholung(
        child: _Positionstabelle(kopf: kopf, sicht: sicht, onTap: _oeffne),
      );
    }
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          kopf,
          if (eck.ergebnisLautAbrechnung != null)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Mass.abstand20,
                vertical: Mass.abstand32,
              ),
              child: Text(
                'Keine Kostenarten eingetragen. Es zählt der Betrag laut Abrechnung.',
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: AppFarben.textSekundaer),
              ),
            )
          else
            _OhneKostenarten(
              nutzung: eck.wohnform,
              onUebliche: () => ueblicheKostenartenAnlegen(context, ref, sicht.id),
            ),
        ],
      ),
    );
  }
}

/// Der Leerzustand in der Karte der Tabelle.
class _OhneKostenarten extends StatelessWidget {
  const _OhneKostenarten({required this.nutzung, required this.onUebliche});

  final Wohnform nutzung;
  final VoidCallback onUebliche;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Mass.abstand20, Mass.abstand32, Mass.abstand20, 56),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: const BoxDecoration(
              color: AppFarben.sekundaerContainer,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.receipt_long_outlined,
              size: 20,
              color: AppFarben.aufSekundaerContainer,
            ),
          ),
          const SizedBox(height: Mass.abstand12),
          Text(
            'Noch keine Kostenpositionen',
            style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
          ),
          const SizedBox(height: Mass.abstand12),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Text(
              nutzung == Wohnform.eigenheim
                  ? 'Trag deine Hauskosten ein. Die üblichen Kostenarten kannst du als Vorlage '
                      'anlegen und dann die Beträge ergänzen.'
                  : 'Trag die Positionen deiner Abrechnung ein. Die üblichen Kostenarten mit '
                      'Schlüssel kannst du als Vorlage anlegen und dann die Beträge ergänzen.',
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
            ),
          ),
          const SizedBox(height: Mass.abstand12),
          FilledButton.icon(
            onPressed: onUebliche,
            icon: const Icon(Icons.add, size: 20),
            label: const Text('Übliche Kostenarten anlegen'),
          ),
        ],
      ),
    );
  }
}

/// Eine Zeile der Tabelle: eine Kostenart oder eine Summe.
sealed class _Tabellenzeile {
  const _Tabellenzeile();
}

final class _Kostenart extends _Tabellenzeile {
  const _Kostenart(this.gespeichert, this.gerechnet, {this.ausRuecklage = false});

  final NebenkostenpositionZeile gespeichert;
  final Positionsergebnis gerechnet;

  /// Sie steht unter der Summe und zählt darin nicht.
  final bool ausRuecklage;
}

/// Die Summe der Kostenarten darüber.
final class _Summe extends _Tabellenzeile {
  const _Summe(this.positionen);

  final List<Positionsergebnis> positionen;
}

/// Was beim Nachrechnen übrig bleibt, wenn etwas herausgerechnet ist.
final class _Mitgezaehlt extends _Tabellenzeile {
  const _Mitgezaehlt(this.anzahl);

  final int anzahl;
}

class _Positionstabelle extends StatelessWidget {
  const _Positionstabelle({required this.kopf, required this.sicht, required this.onTap});

  final Widget kopf;
  final Nebenkostenuebersicht sicht;
  final ValueChanged<NebenkostenpositionZeile> onTap;

  List<_Tabellenzeile> _zeilen() {
    final e = sicht.ergebnis;
    final eck = e.eckdaten;
    final alle = [
      for (final (i, zeile) in sicht.positionen.indexed)
        _Kostenart(
          zeile,
          e.positionen[i],
          ausRuecklage: eck.istHausgeld && e.positionen[i].position.ausRuecklage,
        ),
    ];
    final gewoehnliche = [for (final z in alle) if (!z.ausRuecklage) z];
    final mitgezaehlt = gewoehnliche.where((z) => z.gerechnet.position.umlagefaehig).length;
    return [
      ...gewoehnliche,
      _Summe([for (final z in gewoehnliche) z.gerechnet]),
      if (eck.gemietet && mitgezaehlt < gewoehnliche.length) _Mitgezaehlt(mitgezaehlt),
      for (final z in alle) if (z.ausRuecklage) z,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final zeilen = _zeilen();
    final mitLautAbrechnung =
        sicht.ergebnis.positionen.any((p) => p.position.anteilLautAbrechnung != null);
    return Datentabelle(
      kopf: kopf,
      // Sonst läge „Neue Kostenart“ im schmalen Fenster außerhalb des Sichtbaren.
      kopfFest: true,
      rollend: false,
      zeilenhoehe: 56,
      mindestbreite: 1110,
      spalten: [
        const Tabellenspalte('Kostenart'),
        const Tabellenspalte('Kosten Haus', breite: 110, rechts: true),
        Tabellenspalte('Mein Anteil', breite: mitLautAbrechnung ? 160 : 110, rechts: true),
        const Tabellenspalte('Vorjahr', breite: 100, rechts: true),
        const Tabellenspalte('Veränderung', breite: 90, rechts: true, titelhinweis: true),
        const Tabellenspalte('§ 35a', breite: 120, rechts: true),
        const Tabellenspalte('Prüfhinweis', breite: 190),
        const Tabellenspalte('', breite: 20),
      ],
      zeilen: zeilen.length,
      onTap: (i) {
        if (zeilen[i] case _Kostenart(:final gespeichert)) onTap(gespeichert);
      },
      zellen: (context, i) => switch (zeilen[i]) {
        final _Kostenart zeile => _kostenart(zeile, text),
        _Summe(:final positionen) => _summe(positionen, text),
        _Mitgezaehlt(:final anzahl) => [
            Zweizeilig('Davon mitgezählt', _anzahl(anzahl)),
            const SizedBox.shrink(),
            Text(
              euro(sicht.ergebnis.abrechenbar),
              style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer),
            ),
            for (var spalte = 3; spalte < 8; spalte++) const SizedBox.shrink(),
          ],
      },
    );
  }

  static String _anzahl(int n) => n == 1 ? '1 Position' : '$n Positionen';

  List<Widget> _summe(List<Positionsergebnis> positionen, TextTheme text) {
    final e = sicht.ergebnis;
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    double summe(double Function(Positionsergebnis p) wert) =>
        positionen.fold(0, (s, p) => s + wert(p));
    final vorjahr = e.vorjahrGesamt;
    return [
      Zweizeilig(
        e.eckdaten.istHausgeld ? 'Kostenanteil' : 'Summe',
        _anzahl(positionen.length),
      ),
      Text(euro(summe((p) => p.position.kostenHaus)), style: betont),
      Text(euro(e.kostenGesamt), style: betont),
      Text(vorjahr == 0 ? '–' : euro(vorjahr), style: sekundaer),
      Text(_veraenderung(e.veraenderungGesamt), style: sekundaer),
      Text(euro(summe((p) => p.betrag35a)), style: betont),
      const SizedBox.shrink(),
      const SizedBox.shrink(),
    ];
  }

  List<Widget> _kostenart(_Kostenart zeile, TextTheme text) {
    final p = zeile.gerechnet;
    final eck = sicht.ergebnis.eckdaten;
    final leise = zeile.ausRuecklage;
    final farbe = leise ? AppFarben.textSekundaer : AppFarben.textPrimaer;
    final primaer = text.bodyMedium?.copyWith(color: farbe);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final betont = text.labelLarge?.copyWith(color: farbe);
    final klein = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final laut = p.position.anteilLautAbrechnung;
    final vorjahr = p.vorjahr;
    final herkunft = vorjahr == null ? null : vorjahrHerkunft(vorjahr);
    // Einen Schlüssel, den die App nicht kennt, zeigt sie, wie er dasteht.
    final schluessel = schluesseltext(p.position, eck) ??
        (eck.wohnform == Wohnform.eigenheim ? '' : zeile.gespeichert.schluessel);

    Widget einzeilig(String inhalt, TextStyle? stil) => Titelhinweis(
          titel: inhalt,
          stil: stil,
          child: Text(inhalt, maxLines: 1, overflow: TextOverflow.ellipsis, style: stil),
        );
    Widget zweizeilig(Widget oben, String unten, {bool rechts = false}) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: rechts ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [oben, if (unten.isNotEmpty) einzeilig(unten, klein)],
        );

    final anteil = Text(euro(p.meinAnteil), style: betont);
    final vorjahreswert = Text(vorjahr == null ? '–' : euro(vorjahr.betrag), style: sekundaer);
    return [
      zweizeilig(
        einzeilig(p.position.kostenart, betont),
        [
          if (zeile.gespeichert.betrkv.isNotEmpty) zeile.gespeichert.betrkv,
          if (schluessel.isNotEmpty) schluessel,
          if (leise) 'aus der Rücklage bezahlt',
        ].join(' · '),
      ),
      Text(euro(p.position.kostenHaus), style: primaer),
      laut == null ? anteil : zweizeilig(anteil, 'Laut Abrechnung ${euro(laut)}', rechts: true),
      herkunft == null ? vorjahreswert : Tooltip(message: herkunft, child: vorjahreswert),
      Text(_veraenderung(p.veraenderung), style: sekundaer),
      if (p.position.art35a == Paragraf35a.keine)
        Text('–', style: sekundaer)
      else
        Zweizeilig(
          p.position.art35a.bezeichnung,
          euro(p.betrag35a),
          rechts: true,
          obenFarbe: farbe,
        ),
      _Kennzeichen(p, eck.wohnform),
      const Icon(Icons.chevron_right, size: 20, color: AppFarben.textTertiaer),
    ];
  }
}

/// Das Kennzeichen zum wichtigsten Hinweis einer Kostenart; sein Tooltip nennt alle.
class _Kennzeichen extends StatelessWidget {
  const _Kennzeichen(this.position, this.nutzung);

  final Positionsergebnis position;
  final Wohnform nutzung;

  @override
  Widget build(BuildContext context) {
    final hinweise = position.hinweise;
    if (hinweise.isEmpty) {
      return const StatusChip(typ: StatusTyp.neutral, text: textKeinHinweis);
    }
    final (typ, text, herausgerechnet) = switch (hinweise.first) {
      NichtMitgezaehlt(katalog: final katalog?, :final herausgerechnet) => (
          herausgerechnet ? StatusTyp.warnung : StatusTyp.info,
          kataloghinweisText(katalog),
          herausgerechnet,
        ),
      final hinweis => (StatusTyp.warnung, positionshinweisText(hinweis), false),
    };
    final chip = Tastentooltip(
      text: [
        for (final hinweis in hinweise) ...[
          positionshinweisText(hinweis),
          ..._erlaeuterung(hinweis),
        ],
      ].join('\n\n'),
      child: StatusChip(typ: typ, text: text),
    );
    if (!herausgerechnet) return chip;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        chip,
        Text(
          'Herausgerechnet',
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: AppFarben.textSekundaer),
        ),
      ],
    );
  }

  List<String> _erlaeuterung(Positionshinweis hinweis) => switch (hinweis) {
        SchluesselUnvollstaendig() => const [
            'Ohne vollständigen Schlüssel ist dein Anteil 0\u00A0€.',
          ],
        NichtMitgezaehlt(:final katalog, :final herausgerechnet) => [
            ?switch (katalog) {
              Kataloghinweis.nichtImKatalog => katalogText(nutzung),
              Kataloghinweis.kabel => textKabel,
              Kataloghinweis.glasfaser => textGlasfaser,
              null => null,
            },
            if (herausgerechnet) 'Zählt beim Nachrechnen nicht mit.',
          ],
        WeichtAb() => [
            'Laut Abrechnung ${euro(position.position.anteilLautAbrechnung!)}, '
                'nachgerechnet ${euro(position.meinAnteil)}.',
          ],
        Gestiegen() => [
            'Vorjahr ${euro(position.vorjahr!.betrag)}, jetzt ${euro(position.meinAnteil)}.',
          ],
      };
}
