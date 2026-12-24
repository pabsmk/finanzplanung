import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/jahresabschluss/abschlusswerte.dart' show kontostandStammtAusKonten;
import '../../domain/jahresabschluss/archivquelle.dart';
import '../../domain/jahresabschluss/jahresabschluss.dart' show istMonateVollstaendig;
import '../../domain/jahresabschluss/jahresblatt.dart';
import '../../domain/konten/kontostand.dart' show istGueltigerBetrag, unterschiedAufCent;
import '../design/tokens.dart';
import '../steuer/erklaerung_dialoge.dart' show zeigeBescheid;
import '../vermoegen/vermoegen_anbieter.dart';
import '../widgets/detailzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/status_chip.dart';
import 'ergebnis_dialog.dart';
import 'jahresabschluss_anbieter.dart';

const _strich = '–';
const _nichtFestgehalten = 'nicht festgehalten';

/// Das Jahresblatt einer Zeile der Mehrjahresübersicht. Die Kennzeichen
/// gelten ohne Wert als „nein“. Der Kontostand laut Auszug gilt nur dann als
/// Summe der geführten Konten, wenn die Zeile diese Quelle nennt und einen
/// Kontostand hat.
Jahresblatt jahresblattAus(JahrZeile z) => Jahresblatt(
      jahr: z.jahr,
      einnahmen: z.einnahmen,
      ausgaben: z.ausgaben,
      gesamtvermoegen: z.gesamtvermoegen,
      schulden: z.schulden,
      steuerErgebnis: z.steuerErgebnis,
      nebenkostenErgebnis: z.nebenkostenErgebnis,
      zinskosten: z.zinskosten,
      notiz: z.notiz,
      planEinnahmen: z.planEinnahmen,
      planAusgaben: z.planAusgaben,
      planAbrechnungen: z.planAbrechnungen,
      istEinnahmen: z.istEinnahmen,
      istAusgaben: z.istAusgaben,
      istMonate: z.istMonate,
      quelle: archivquelleAus(z.quelle),
      istMaske: z.istMaske,
      werteVonHand: z.werteVonHand ?? false,
      tilgung: z.tilgung,
      versicherungsbeitraege: z.versicherungsbeitraege,
      liquide: z.liquide,
      sparzieleAngespart: z.sparzieleAngespart,
      anfangssaldo: z.anfangssaldo,
      kontostandPlan: z.kontostandPlan,
      kontostandIst: z.kontostandIst,
      kontostandAusKonten:
          kontostandStammtAusKonten(quelle: z.kontostandQuelle, kontostand: z.kontostandIst),
      standZum: z.standZum,
      abgeschlossenAm: z.abgeschlossenAm,
      steuerSchaetzung: z.steuerSchaetzung,
      steuerVorlaeufig: z.steuerVorlaeufig ?? false,
      nebenkostenSchaetzung: z.nebenkostenSchaetzung,
      nebenkostenVorlaeufig: z.nebenkostenVorlaeufig ?? false,
    );

/// Was nach dem Schließen des Jahresblatts geschehen soll. Das Blatt führt
/// nichts davon selbst aus: Die Folgedialoge brauchen einen Kontext, der nach
/// dem Schließen noch lebt.
enum Jahresblattaktion {
  /// „Jahr bearbeiten“ öffnen.
  bearbeiten,

  /// „Aus dem Ist neu berechnen“ öffnen.
  neuBerechnen,

  /// Den Abschluss zurücknehmen (mit Rückfrage).
  zuruecknehmen,
}

/// Öffnet das Jahresblatt von [jahr]; gibt die gewählte Aktion zurück, `null`
/// beim bloßen Schließen.
Future<Jahresblattaktion?> zeigeJahresblatt(BuildContext context, int jahr) =>
    showDialog<Jahresblattaktion>(
      context: context,
      builder: (_) => JahresblattDialog(jahr: jahr),
    );

/// Dialog „Jahresblatt J“ (Figma: „Dialog · Jahresblatt“): alles, was die
/// Mehrjahresübersicht über ein archiviertes Jahr weiß, nur zum Lesen. Liest
/// die Zeile live – verschwindet sie, zeigt das Blatt das an.
class JahresblattDialog extends ConsumerWidget {
  const JahresblattDialog({super.key, required this.jahr});

  final int jahr;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final archiv = ref.watch(archivjahreProvider);
    Widget zustand(Widget inhalt) => _Rahmen(titel: 'Jahresblatt $jahr', kinder: [inhalt]);
    Widget satz(String s) =>
        Text(s, style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer));

    if (archiv.hasError) {
      return zustand(satz('Das Jahr konnte nicht gelesen werden: ${archiv.error}'));
    }
    final zeilen = archiv.value;
    if (zeilen == null) {
      return zustand(
        const SizedBox(height: 120, child: Center(child: CircularProgressIndicator())),
      );
    }
    final zeile = zeilen.where((z) => z.jahr == jahr).firstOrNull;
    if (zeile == null) {
      return zustand(satz('Das Jahr $jahr steht nicht mehr in der Mehrjahresübersicht.'));
    }
    return _Blatt(blatt: jahresblattAus(zeile));
  }
}

/// Dialogfläche wie „Sicherungen“: Titel, Inhalt, rechts die Knöpfe.
class _Rahmen extends StatelessWidget {
  const _Rahmen({required this.titel, required this.kinder, this.bearbeiten});

  final String titel;
  final List<Widget> kinder;

  /// Ohne steht nur „Schließen“ da.
  final VoidCallback? bearbeiten;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final schliessen = FilledButton(
      onPressed: () => Navigator.of(context).pop(),
      child: const Text('Schließen'),
    );
    final bearbeiten = this.bearbeiten;
    final knopf = bearbeiten == null
        ? null
        : TextButton(onPressed: bearbeiten, child: const Text('Bearbeiten …'));

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 608),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Mass.abstand24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(titel, style: text.headlineSmall?.copyWith(color: AppFarben.textPrimaer)),
              const SizedBox(height: Mass.abstand4),
              ...kinder,
              const SizedBox(height: Mass.abstand24),
              LayoutBuilder(
                // Schmal rückt „Bearbeiten …“ über „Schließen“.
                builder: (context, grenzen) => grenzen.maxWidth < 440 && knopf != null
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [knopf, const SizedBox(height: Mass.abstand8), schliessen],
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (knopf != null) ...[knopf, const SizedBox(width: Mass.abstand8)],
                          schliessen,
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Blatt extends ConsumerWidget {
  const _Blatt({required this.blatt});

  final Jahresblatt blatt;

  /// Je Erklärung ein Knopf, der ihren Bescheid über dem Blatt öffnet; gesperrt,
  /// solange die Erklärungen des Jahres laden.
  List<Widget> _steuerknoepfe(BuildContext context, WidgetRef ref, Archivsteuer? steuer) {
    if (steuer == null) {
      return const [
        TextButton(onPressed: null, child: Text('Steuer: Bescheid eintragen …')),
      ];
    }
    return [
      for (final e in steuer.erklaerungen)
        TextButton(
          onPressed: () =>
              zeigeBescheid(context, ref, steuerjahr: blatt.jahr, person: e.person),
          child: Text(
            'Steuer: Bescheid ${e.name == null ? '' : 'von ${e.name} '}'
            '${e.hatBescheid ? 'ansehen' : 'eintragen'} …',
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final klein = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final b = blatt;
    final j = b.jahr;
    final zuruecknehmbar = ref.watch(zuruecknehmbaresJahrProvider) == j;
    final unterzeile = _unterzeile(b);
    final gelesen = ref.watch(archivsteuerProvider(j));
    final steuer = gelesen.value;
    // Womit der Bescheid verglichen wird, wurde bei der Abgabe festgehalten. Ein
    // Betrag von Hand gehört nicht zu dieser Schätzung.
    final festgehalten = steuer != null && steuer.bescheide.gleichtSumme(b.steuerErgebnis)
        ? steuer.festgehalten
        : null;
    void schliessenMit(Jahresblattaktion aktion) => Navigator.of(context).pop(aktion);

    return _Rahmen(
      titel: 'Jahresblatt $j',
      bearbeiten: () => schliessenMit(Jahresblattaktion.bearbeiten),
      kinder: [
        if (b.nurSummen) ...[
          const SizedBox(height: Mass.abstand12),
          Hinweisband(
            typ: StatusTyp.info,
            text: 'Für $j sind nur die Summen der Mehrjahresübersicht festgehalten – das Jahr '
                'wurde nachgetragen oder mit einer früheren Version abgeschlossen.',
          ),
        ] else if (unterzeile != null)
          Text(unterzeile, style: klein),
        if (b.planEinnahmen != null || b.planAusgaben != null || b.planAbrechnungen != null)
          ..._abschnitt(context, 'Plan und Ist', [
            _PlanIstTabelle(blatt: b),
            if (!b.istVollstaendig)
              Padding(
                padding: const EdgeInsets.only(top: Mass.abstand8),
                child: Text('Abweichung erst bei zwölf Monaten mit Ist-Daten', style: klein),
              ),
          ]),
        ..._abschnitt(context, 'Werte in der Mehrjahresübersicht', [
          Kennzahlzeile(bezeichnung: 'Einnahmen', wert: euro(b.einnahmen)),
          Kennzahlzeile(bezeichnung: 'Ausgaben', wert: euro(b.ausgaben)),
          Kennzahlzeile(bezeichnung: 'Saldo', wert: euro(b.saldo)),
          Kennzahlzeile(
            bezeichnung: 'Sparquote',
            wert: prozent(b.sparquote, nachkommastellen: 1),
          ),
        ]),
        if (b.hatKontostand)
          ..._abschnitt(
            context,
            'Kontostand',
            [
              Kennzahlzeile(bezeichnung: 'Anfangssaldo 01.01.$j', wert: _betrag(b.anfangssaldo)),
              Kennzahlzeile(
                bezeichnung: 'Kontostand 31.12.$j laut Plan',
                wert: _betrag(b.kontostandPlan),
              ),
              Kennzahlzeile(
                bezeichnung: 'Kontostand 31.12.$j laut Auszug',
                wert: _betrag(b.kontostandIst),
              ),
              if (b.kontostandAbweichung case final abweichung?)
                Kennzahlzeile(
                  bezeichnung: 'Abweichung',
                  wert: euroMitVorzeichen(_aufCent(abweichung)),
                ),
            ],
            untertitel: b.kontostandAusKonten ? 'Summe der geführten Konten' : null,
          ),
        ..._vermoegen(context, ref),
        ..._abschnitt(context, 'Kredite und Versicherungen', [
          Kennzahlzeile(bezeichnung: 'Zinskosten Kredite (laut Plan)', wert: euro(b.zinskosten)),
          if (b.tilgung case final tilgung?)
            Kennzahlzeile(bezeichnung: 'Tilgung Kredite (laut Plan)', wert: euro(tilgung)),
          if (b.versicherungsbeitraege case final beitraege?)
            Kennzahlzeile(
              bezeichnung: b.abgeschlossenAm == null
                  ? 'Versicherungsbeiträge im Jahr'
                  : 'Versicherungsbeiträge im Jahr (Stand ${datumText(b.abgeschlossenAm!)})',
              wert: euro(beitraege),
            ),
        ]),
        ..._abschnitt(context, 'Steuer und Nebenkosten', [
          _Ergebniszeile(
            bezeichnung: 'Steuer: Erstattung (+) / Nachzahlung (–)',
            ergebnis: b.steuerErgebnis,
            status: b.steuerStatus,
            schaetzung: festgehalten ?? b.steuerSchaetzung,
            abweichung: b.steuerAbweichung(festgehalteneSteuer: festgehalten),
            zusatz: switch (steuer?.teilweise) {
              (:final da, :final von) => '$da von $von Bescheiden eingetragen',
              null => null,
            },
          ),
          _Ergebniszeile(
            bezeichnung: 'Nebenkosten: Guthaben (+) / Nachzahlung (–)',
            ergebnis: b.nebenkostenErgebnis,
            status: b.nebenkostenStatus,
            schaetzung: b.nebenkostenSchaetzung,
            abweichung: b.nebenkostenAbweichung,
          ),
          if (gelesen.hasError)
            Padding(
              padding: const EdgeInsets.only(top: Mass.abstand8),
              child: Text(
                'Die Steuererklärungen konnten nicht gelesen werden: ${gelesen.error}',
                style: text.bodySmall?.copyWith(color: AppFarben.statusKritisch),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: Mass.abstand8),
            child: Wrap(
              spacing: Mass.abstand8,
              children: [
                if (!gelesen.hasError) ..._steuerknoepfe(context, ref, steuer),
                // Bei alten Zeilen korrigiert man die Nebenkosten über „Bearbeiten …“.
                if (!b.nurSummen)
                  TextButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => ErgebnisDialog(blatt: b),
                    ),
                    child: const Text('Nebenkosten: Ergebnis laut Abrechnung eintragen …'),
                  ),
              ],
            ),
          ),
        ]),
        if (b.notiz.trim().isNotEmpty)
          ..._abschnitt(context, 'Notiz', [
            Text(b.notiz.trim(), style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer)),
          ]),
        ..._abschnitt(context, 'Abschluss', [
          Detailzeile(
            titel: 'Aus dem Ist neu berechnen',
            beschreibung:
                'Einnahmen und Ausgaben aus Haushaltsbuch und Zahlungen von $j neu zusammenzählen',
            umbrechen: true,
            letzte: !zuruecknehmbar,
            onTap: () => schliessenMit(Jahresblattaktion.neuBerechnen),
          ),
          if (zuruecknehmbar)
            Detailzeile(
              titel: 'Abschluss zurücknehmen',
              beschreibung:
                  'Planjahr und Anfangssaldo wie vor dem Abschluss – die Archivkopie bleibt',
              letzte: true,
              onTap: () => schliessenMit(Jahresblattaktion.zuruecknehmen),
            ),
        ]),
      ],
    );
  }

  List<Widget> _vermoegen(BuildContext context, WidgetRef ref) {
    final b = blatt;
    final j = b.jahr;
    final text = Theme.of(context).textTheme;
    final klein = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final herkunft = b.vermoegensherkunft;
    final stand = b.standZum;
    final titel = switch (herkunft) {
      Vermoegensherkunft.jahresende => 'Vermögen zum 31.12.$j',
      Vermoegensherkunft.nachJahresende ||
      Vermoegensherkunft.vorJahresende =>
        'Vermögen am ${datumText(stand!)}',
      Vermoegensherkunft.unbekannt => 'Vermögen',
    };
    final saetze = <Widget>[];
    switch (herkunft) {
      case Vermoegensherkunft.jahresende:
        // Der Stand zum 31.12. lebt weiter; was seither mit ihm geschah, sagt
        // das Blatt – übernehmen lässt es sich über „Bearbeiten …“.
        final ende = DateTime.utc(j, 12, 31);
        final heute = ref
            .watch(vermoegensstaendeProvider)
            .value
            ?.where((s) => s.monat == ende)
            .firstOrNull;
        if (heute?.automatischAm case final am?) {
          saetze.add(Text(
            'Den Stand zum 31.12.$j hat die App am ${datumText(am)} selbst festgehalten – er '
            'ist noch nicht geprüft.',
            style: text.bodySmall?.copyWith(color: AppFarben.statusWarnung),
          ));
        }
        // Liquide Mittel und Sparziele lassen sich in „Jahr bearbeiten“ nicht
        // ändern; ein Hinweis darauf liefe ins Leere.
        if (heute != null &&
            ((heute.vermoegen - b.gesamtvermoegen).abs() >= 0.005 ||
                (heute.schulden - b.schulden).abs() >= 0.005)) {
          saetze.add(Text(
            'Der Stand zum 31.12.$j wurde nach dem Abschluss geändert – Gesamtvermögen und '
            'Schulden passt du mit „Bearbeiten …“ an.',
            style: klein,
          ));
        }
      case Vermoegensherkunft.nachJahresende:
        saetze.add(Text(
          'Beim Abschluss war kein Stand zum 31.12.$j festgehalten – Vermögen, liquide Mittel '
          'und Sparziele sind vom ${datumText(stand!)}, die Schulden zum 31.12.$j gerechnet.',
          style: klein,
        ));
      case Vermoegensherkunft.vorJahresende:
        saetze.add(Text(
          'Das Jahr wurde vor seinem Ende abgeschlossen – alle Werte sind vom '
          '${datumText(stand!)}.',
          style: klein,
        ));
      case Vermoegensherkunft.unbekannt:
        break;
    }

    // Abgeschlossene Jahre nennen auch fehlende Werte; nachgetragene kennen
    // sie gar nicht.
    final mitZusatz = !b.nurSummen;
    return _abschnitt(context, titel, [
      for (final s in saetze)
        Padding(padding: const EdgeInsets.only(bottom: Mass.abstand4), child: s),
      Kennzahlzeile(bezeichnung: 'Gesamtvermögen', wert: euro(b.gesamtvermoegen)),
      if (b.liquide != null || mitZusatz)
        Kennzahlzeile(bezeichnung: 'davon liquide', wert: _betrag(b.liquide)),
      Kennzahlzeile(bezeichnung: 'Schulden (Restschuld Kredite)', wert: euro(b.schulden)),
      Kennzahlzeile(bezeichnung: 'Nettovermögen', wert: euro(b.nettovermoegen)),
      if (b.sparzieleAngespart != null || mitZusatz)
        Kennzahlzeile(bezeichnung: 'Auf Sparziele angespart', wert: _betrag(b.sparzieleAngespart)),
    ]);
  }
}

/// Titel eines Abschnitts mit seinen Zeilen; ein [untertitel] steht klein
/// direkt unter dem Titel.
List<Widget> _abschnitt(
  BuildContext context,
  String titel,
  List<Widget> zeilen, {
  String? untertitel,
}) {
  final text = Theme.of(context).textTheme;
  return [
    const SizedBox(height: Mass.abstand16),
    Text(titel, style: text.labelMedium?.copyWith(color: AppFarben.textSekundaer)),
    if (untertitel != null) ...[
      const SizedBox(height: 2),
      Text(untertitel, style: text.bodySmall?.copyWith(color: AppFarben.textTertiaer)),
    ],
    const SizedBox(height: Mass.abstand8),
    ...zeilen,
  ];
}

String _betrag(double? wert) => wert == null ? _nichtFestgehalten : euro(wert);

/// Auf Cent gerundet, damit eine Differenz gleicher Beträge nicht als
/// „-0,00 €“ erscheint.
double _aufCent(double wert) {
  final gerundet = (wert * 100).round() / 100;
  return gerundet == 0 ? 0 : gerundet;
}

/// „Abgeschlossen am … · Quelle: …“; `null` ohne Abschluss.
String? _unterzeile(Jahresblatt b) {
  final am = b.abgeschlossenAm;
  if (am == null) return null;
  final quelle = _quelle(b);
  return [
    'Abgeschlossen am ${datumText(am)}',
    ?quelle,
    if (b.werteVonHand) 'Einnahmen oder Ausgaben von Hand geändert',
  ].join(' · ');
}

/// Woraus Einnahmen und Ausgaben stammen; `null`, wenn die Quelle unbekannt ist.
String? _quelle(Jahresblatt b) {
  final monate = b.istMonate;
  final maske = b.istMaske;
  switch (b.quelle) {
    case null:
      return null;
    case Archivquelle.ist:
      if (monate == null) return 'Quelle: Ist';
      return monate >= istMonateVollstaendig
          ? 'Quelle: Ist – alle zwölf Monate mit Ist-Daten'
          : 'Quelle: Ist – $monate von 12 Monaten mit Ist-Daten, die übrigen zählen mit 0 €';
    case Archivquelle.plan:
      if (monate == null) return 'Quelle: Plan';
      return 'Quelle: Plan – $monate von 12 Monaten ${monate == 1 ? 'hatte' : 'hatten'} '
          'Ist-Daten';
    case Archivquelle.istPlusPlan:
      if (maske == null) return 'Quelle: Ist + Plan';
      final ausDemIst = monateInMaske(maske);
      return 'Quelle: Ist + Plan – ${ausDemIst == 1 ? '1 Monat' : '$ausDemIst Monate'} aus dem '
          'Ist, ${12 - ausDemIst} aus dem Plan';
  }
}

/// Kleine Tabelle „Plan und Ist“: Position, Plan, Ist und Abweichung.
class _PlanIstTabelle extends StatelessWidget {
  const _PlanIstTabelle({required this.blatt});

  final Jahresblatt blatt;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final kopf = text.labelMedium?.copyWith(color: AppFarben.textSekundaer);
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final b = blatt;

    String wert(double? w) => w == null ? _strich : euro(w);
    String abweichung(double? plan, double? ist) => switch (b.abweichung(plan, ist)) {
          null => _strich,
          final a => euroMitVorzeichen(_aufCent(a)),
        };

    Widget zeile(List<String> zellen, TextStyle? stil, double spalte) => Container(
          height: 36,
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: AppFarben.rahmenStandard)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  zellen.first,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: stil,
                ),
              ),
              for (final z in zellen.skip(1))
                SizedBox(
                  width: spalte,
                  // Auch große Beträge bleiben in ihrer Spalte.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(z, style: stil),
                  ),
                ),
            ],
          ),
        );

    // Schmal teilen sich die drei Betragsspalten drei Viertel der Breite.
    return LayoutBuilder(
      builder: (context, grenzen) {
        final spalte = math.min(120.0, grenzen.maxWidth / 4);
        return Column(
          children: [
            zeile(const ['Position', 'Plan', 'Ist', 'Abweichung'], kopf, spalte),
            zeile([
              'Einnahmen',
              wert(b.planEinnahmen),
              wert(b.istEinnahmen),
              abweichung(b.planEinnahmen, b.istEinnahmen),
            ], normal, spalte),
            zeile([
              'Ausgaben',
              wert(b.planAusgaben),
              wert(b.istAusgaben),
              abweichung(b.planAusgaben, b.istAusgaben),
            ], normal, spalte),
            // Einmalige Posten gibt es nur im Plan.
            zeile(['Einmalige Posten', wert(b.planAbrechnungen), _strich, _strich], normal, spalte),
            zeile([
              'Saldo',
              wert(b.planSaldo),
              wert(b.istSaldo),
              abweichung(b.planSaldo, b.istSaldo),
            ], betont, spalte),
          ],
        );
      },
    );
  }
}

/// Wie eine Kennzahlzeile, rechts mit dem Stand des Ergebnisses als Chip;
/// darunter bei einem endgültigen Ergebnis der Vergleich mit der Schätzung und
/// ein [zusatz]. Statt eines beschädigten Betrags steht dort ein Satz.
class _Ergebniszeile extends StatelessWidget {
  const _Ergebniszeile({
    required this.bezeichnung,
    required this.ergebnis,
    required this.status,
    required this.schaetzung,
    required this.abweichung,
    this.zusatz,
  });

  final String bezeichnung;
  final double? ergebnis;
  final Ergebnisstatus status;
  final double? schaetzung;
  final double? abweichung;
  final String? zusatz;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final gueltig = ergebnis == null || istGueltigerBetrag(ergebnis!);
    final wert = switch (status) {
      Ergebnisstatus.fehlt => 'offen',
      Ergebnisstatus.keines => _strich,
      _ => gueltig ? euroMitVorzeichen(ergebnis!) : betragNichtLesbar,
    };
    final chip = switch (status) {
      Ergebnisstatus.vorlaeufig => const StatusChip(typ: StatusTyp.warnung, text: 'vorläufig'),
      Ergebnisstatus.fehlt => const StatusChip(typ: StatusTyp.warnung, text: 'fehlt noch'),
      _ => null,
    };
    final schaetzung = this.schaetzung;
    final abweichung = this.abweichung;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 40,
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: AppFarben.rahmenStandard)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  bezeichnung,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                ),
              ),
              const SizedBox(width: Mass.abstand12),
              Text(wert, style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer)),
              if (chip != null) ...[const SizedBox(width: Mass.abstand8), chip],
            ],
          ),
        ),
        for (final zeile in [
          if (!gueltig)
            'Der gespeicherte Betrag ist keine gültige Zahl.'
          else if (schaetzung != null && abweichung != null)
            istGueltigerBetrag(abweichung)
                ? 'Schätzung ${euroMitVorzeichen(schaetzung)} · '
                    'Abweichung ${euroMitVorzeichen(unterschiedAufCent(abweichung, 0))}'
                : 'Die gespeicherte Schätzung ist keine gültige Zahl.',
          ?zusatz,
        ])
          Padding(
            padding: const EdgeInsets.only(top: Mass.abstand4, bottom: Mass.abstand4),
            child: Text(
              zeile,
              style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
            ),
          ),
      ],
    );
  }
}
