import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../domain/versicherungen/versicherungscheck.dart';
import '../design/tokens.dart';
import '../shell/modulkuerzel.dart';
import '../widgets/datentabelle.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import '../widgets/tabellenkopf.dart';
import 'versicherung_dialog.dart';
import 'versicherungen_anbieter.dart';

const _strich = '–';

/// Der Status in Worten, wie ihn der Status-Chip zeigt (Spalte „Status“).
String versicherungsstatusText(Versicherungsstatus status) => switch (status) {
      Versicherungsstatus.fehlt => 'fehlt',
      Versicherungsstatus.doppelt => 'doppelt? prüfen',
      Versicherungsstatus.kuendbar => 'evtl. kündbar',
      Versicherungsstatus.nichtNoetig => 'evtl. nicht nötig',
      Versicherungsstatus.vorhanden => 'vorhanden',
      Versicherungsstatus.beiBedarf => 'bei Bedarf prüfen',
      Versicherungsstatus.ohne => _strich,
    };

/// Farbe des Status-Chips; `null`, wenn nichts zu tun ist.
StatusTyp? _statusTyp(Versicherungsstatus status) => switch (status) {
      Versicherungsstatus.fehlt => StatusTyp.kritisch,
      Versicherungsstatus.doppelt ||
      Versicherungsstatus.kuendbar ||
      Versicherungsstatus.nichtNoetig =>
        StatusTyp.warnung,
      Versicherungsstatus.vorhanden => StatusTyp.positiv,
      Versicherungsstatus.beiBedarf => StatusTyp.info,
      Versicherungsstatus.ohne => null,
    };

/// Woraus sich „Relevant“ ergibt – steht klein unter „Ja“ oder „Nein“.
String? _regelText(Relevanzregel regel) => switch (regel) {
      Relevanzregel.ja || Relevanzregel.nein => null,
      Relevanzregel.kfz => 'nach Auto-Ausgaben',
      Relevanzregel.eigenheim => 'nach Wohnform',
      Relevanzregel.arbeitnehmer => 'nach Personenstatus',
      Relevanzregel.absicherung => 'nach Kindern, Krediten',
    };

String _anzahl(int n, String einzahl, String mehrzahl) => n == 1 ? '1 $einzahl' : '$n $mehrzahl';

/// „A“, „A und B“, „A, B und C“.
String _aufzaehlung(List<String> teile) => teile.length < 2
    ? teile.join()
    : '${teile.sublist(0, teile.length - 1).join(', ')} und ${teile.last}';

/// Der Satz über der Tabelle.
(StatusTyp, String) _hinweis(Versicherungsuebersicht u) {
  final fehlend = u.mit((s) => s == Versicherungsstatus.fehlt);
  if (fehlend.isNotEmpty) {
    final anfang = fehlend.length == 1
        ? 'Eine wichtige Versicherung fehlt'
        : '${fehlend.length} wichtige Versicherungen fehlen';
    return (StatusTyp.kritisch, '$anfang: ${_aufzaehlung(fehlend)}.');
  }
  final pruefen = u.mit((s) => s.pruefhinweis);
  if (pruefen.isNotEmpty) {
    return (
      StatusTyp.warnung,
      'Keine wichtige Versicherung fehlt. Zu prüfen: ${_aufzaehlung(pruefen)}.',
    );
  }
  return (
    StatusTyp.positiv,
    'Keine wichtige Versicherung fehlt, kein Vertrag ist doppelt oder unnötig.',
  );
}

/// Modul „Versicherungscheck“: die Bedarfsliste gegen die Verträge geprüft –
/// was fehlt, was doppelt ist und was eher unnötig ist.
class VersicherungscheckScreen extends ConsumerWidget {
  const VersicherungscheckScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uebersicht = ref.watch(versicherungsuebersichtProvider);
    if (uebersicht.hasError) {
      return Center(
        child: Text('Der Versicherungscheck konnte nicht berechnet werden: ${uebersicht.error}'),
      );
    }
    if (!uebersicht.hasValue) return const Center(child: CircularProgressIndicator());

    final u = uebersicht.requireValue;
    final check = u.check;
    final fehlend = u.mit((s) => s == Versicherungsstatus.fehlt);
    final (hinweisTyp, hinweisText) = _hinweis(u);
    const abstand = SizedBox(height: Mass.abstand24);

    void oeffne(Widget dialog) => showDialog<void>(context: context, builder: (_) => dialog);

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Modulkuerzel(
            onNeu: () => oeffne(const VersicherungDialog()),
            child: Modulkopf(
              titel: 'Versicherungscheck',
              untertitel: 'Bedarfsliste gegen die Verträge geprüft – Lücken, Doppelungen und '
                  'eher unnötige Policen. Allgemeine Orientierung, keine Beratung.',
              aktionen: [
                FilledButton.icon(
                  onPressed: () => oeffne(const VersicherungDialog()),
                  icon: const Icon(Icons.add, size: 20),
                  label: const Text('Neue Versicherung'),
                ),
              ],
            ),
          ),
          abstand,
          Row(
            children: [
              for (final (i, (bezeichnung, wert, zusatz)) in [
                (
                  'Versicherungsbeiträge pro Jahr',
                  euro(check.beitraegeJahr),
                  '${euro(check.beitraegeJahr / 12)} pro Monat',
                ),
                (
                  'Anteil am Nettoeinkommen',
                  prozent(check.anteilAmEinkommen, nachkommastellen: 1),
                  check.einnahmenJahr == 0
                      ? 'noch keine Einnahmen im Plan'
                      : 'der geplanten Einnahmen ${u.planjahr}',
                ),
                (
                  'Fehlende wichtige Versicherungen',
                  '${check.fehlend}',
                  fehlend.isEmpty ? 'keine Lücke' : _aufzaehlung(fehlend),
                ),
                ('Prüfhinweise', '${check.pruefhinweise}', 'doppelt oder evtl. unnötig'),
              ].indexed) ...[
                if (i > 0) const SizedBox(width: Mass.abstand16),
                Expanded(child: KpiKarte(bezeichnung: bezeichnung, wert: wert, zusatz: zusatz)),
              ],
            ],
          ),
          abstand,
          if (u.zeilen.isEmpty)
            Align(
              alignment: Alignment.topCenter,
              child: Leerzustand(
                icon: Icons.shield_outlined,
                titel: 'Noch keine Versicherungen',
                erklaerung: 'Die Bedarfsliste ist leer. Die Standardliste enthält die üblichen '
                    'Versicherungen mit Priorität, Suchbegriff und Richtwert.',
                aktion: 'Standardliste laden',
                onAktion: () => ref.read(versicherungenRepositoryProvider).standardlisteAnlegen(),
              ),
            )
          else ...[
            Hinweisband(
              typ: hinweisTyp,
              text: hinweisText,
              zusatz: 'Zuordnung über den Suchbegriff im Vertragsnamen',
            ),
            abstand,
            _Bedarfsliste(
              uebersicht: u,
              onTap: (z) => oeffne(VersicherungDialog(bisher: z.zeile)),
            ),
            const SizedBox(height: Mass.abstand16),
            Text(
              'Der Check ordnet Verträge über den Suchbegriff im Vertragsnamen zu. '
              'Versicherungen ohne Vertrag in der App – zum Beispiel über den Arbeitgeber – als '
              '„ohne Vertrag vorhanden“ markieren. Die Versicherungsbeiträge zählen alle Verträge '
              'der Kategorie „$kategorieVersicherungen“, die am Stichtag nicht beendet sind – '
              'gekündigte nur bis zu ihrem Enddatum.',
              style:
                  Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer),
            ),
          ],
        ],
      ),
    );
  }
}

/// Die geprüfte Bedarfsliste (Figma: „Tabelle · Bedarfsliste“).
class _Bedarfsliste extends StatelessWidget {
  const _Bedarfsliste({required this.uebersicht, required this.onTap});

  final Versicherungsuebersicht uebersicht;
  final ValueChanged<GepruefteVersicherung> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final klein = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final zeilen = uebersicht.zeilen;
    final fehlend = uebersicht.check.fehlend;
    final vorhanden = zeilen.where((z) => z.pruefung.vorhanden).length;

    Widget zweizeilig(String oben, TextStyle? stil, String? unten, {int zeilenUnten = 1}) =>
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(oben, maxLines: 1, overflow: TextOverflow.ellipsis, style: stil),
            if (unten != null && unten.isNotEmpty)
              Text(unten, maxLines: zeilenUnten, overflow: TextOverflow.ellipsis, style: klein),
          ],
        );

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 60,
      mindestbreite: 1000,
      onTap: (i) => onTap(zeilen[i]),
      kopf: Tabellenkopf(
        'Bedarfsliste',
        '${_anzahl(zeilen.length, 'Versicherung', 'Versicherungen')} · $vorhanden vorhanden · '
            '${fehlend == 0 ? 'keine fehlt' : fehlend == 1 ? '1 fehlt' : '$fehlend fehlen'}',
      ),
      spalten: const [
        Tabellenspalte('Versicherung'),
        Tabellenspalte('Priorität', breite: 110),
        Tabellenspalte('Relevant', breite: 140),
        Tabellenspalte('Verträge', breite: 216),
        Tabellenspalte('Beitrag / Jahr', breite: 100, rechts: true),
        Tabellenspalte('Status', breite: 160),
      ],
      zeilen: zeilen.length,
      zellen: (context, i) {
        final p = zeilen[i].pruefung;
        final v = p.versicherung;
        final typ = _statusTyp(p.status);
        final vertraege = p.vertraege.isNotEmpty
            ? p.vertraege.join(', ')
            : v.manuellVorhanden
                ? 'ohne Vertrag vorhanden'
                : _strich;
        return [
          zweizeilig(v.bezeichnung, betont, v.empfehlung, zeilenUnten: 2),
          Text(v.prioritaet.bezeichnung, style: normal),
          zweizeilig(p.relevant ? 'Ja' : 'Nein', normal, _regelText(v.relevanz)),
          Text(
            vertraege,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: p.vertraege.isEmpty ? sekundaer : normal,
          ),
          p.beitragJahr == 0
              ? Text(_strich, style: sekundaer)
              : Text(euro(p.beitragJahr), style: normal),
          if (typ == null)
            Text(_strich, style: sekundaer)
          else
            StatusChip(typ: typ, text: versicherungsstatusText(p.status)),
        ];
      },
    );
  }
}
