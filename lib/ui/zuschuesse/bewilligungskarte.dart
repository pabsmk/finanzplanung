import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../domain/zuschuesse/bewilligung.dart';
import '../design/tokens.dart';
import '../widgets/ohne_tastenwiederholung.dart';
import '../widgets/status_chip.dart';
import 'bewilligung_dialog.dart';
import 'bewilligungen_anbieter.dart';

/// Karte „Bewilligte Leistungen“ (Figma: „Karte · Bewilligte Leistungen“):
/// Anträge und Bescheide mit Zeitraum, Fristen und verknüpfter Einnahme.
///
/// Sie hängt nur an den Bewilligungen: Auch wenn sich die Zuschüsse nicht
/// rechnen lassen, zeigt sie, was eingetragen ist.
class Bewilligungskarte extends ConsumerStatefulWidget {
  const Bewilligungskarte({super.key});

  @override
  ConsumerState<Bewilligungskarte> createState() => _BewilligungskarteState();
}

class _BewilligungskarteState extends ConsumerState<Bewilligungskarte> {
  bool _fruehereZeigen = false;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final klein = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final stichtag = ref.watch(stichtagProvider);
    final stand = ref.watch(bewilligungsuebersichtProvider);
    final uebersicht = stand.hasError || stand.isLoading ? null : stand.value;
    final zeilen = uebersicht?.zeilen ?? const <Bewilligungszeile>[];
    final fruehere = zeilen.where((z) => z.frueher).length;
    final sichtbar = [
      for (final z in zeilen)
        if (_fruehereZeigen || !z.frueher) z,
    ];

    Widget satz(String satz, {Color farbe = AppFarben.textSekundaer}) => Padding(
          padding: const EdgeInsets.only(top: Mass.abstand12),
          child: Text(satz, style: text.bodyMedium?.copyWith(color: farbe)),
        );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Mass.abstand20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: Mass.abstand4,
                    children: [
                      Text(
                        'Bewilligte Leistungen',
                        style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                      ),
                      Text(
                        'Trag Anträge und Bescheide ein. Die App erinnert dich, bevor eine '
                        'Bewilligung endet.',
                        style: klein,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Mass.abstand16),
                if (fruehere > 0) ...[
                  OhneTastenwiederholung(
                    child: TextButton(
                      onPressed: () => setState(() => _fruehereZeigen = !_fruehereZeigen),
                      child: Text(
                        _fruehereZeigen ? 'Frühere ausblenden' : 'Frühere anzeigen ($fruehere)',
                      ),
                    ),
                  ),
                  const SizedBox(width: Mass.abstand8),
                ],
                // Nach dem Speichern mit der Eingabetaste liegt der Fokus wieder hier.
                OhneTastenwiederholung(
                  child: OutlinedButton.icon(
                    onPressed: uebersicht == null ? null : () => zeigeBewilligung(context, ref),
                    icon: const Icon(Icons.add, size: 20),
                    label: const Text('Bewilligung eintragen …'),
                  ),
                ),
              ],
            ),
            if (stand.hasError)
              satz(bewilligungenNichtLesbar(stand.error!), farbe: AppFarben.statusKritisch)
            else if (uebersicht == null)
              const Padding(
                padding: EdgeInsets.only(top: Mass.abstand12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(strokeWidth: 3),
                  ),
                ),
              )
            else if (zeilen.isEmpty)
              satz('Noch keine Bewilligung eingetragen. Bekommst du Wohngeld, Kinderzuschlag, '
                  'Grundsicherungsgeld oder Grundsicherung im Alter, trag den Bescheid hier ein.')
            else if (sichtbar.isEmpty)
              satz('Keine aktuelle Bewilligung – frühere sind ausgeblendet.')
            else ...[
              for (final z in sichtbar)
                _Bewilligungsblock(
                  key: ValueKey(z.bewilligung.id),
                  zeile: z,
                  stichtag: stichtag,
                  onBearbeiten: () => zeigeBewilligung(context, ref, vorhanden: z.bewilligung),
                  onFolgebescheid: () => zeigeBewilligung(context, ref, folgeVon: z.bewilligung),
                  onLoeschen: () => bewilligungLoeschen(context, ref, z.bewilligung),
                ),
              if (uebersicht.einnahmefehler != null)
                Padding(
                  padding: const EdgeInsets.only(top: Mass.abstand12),
                  child: Text(
                    'Die Einnahmen ließen sich nicht lesen. Der Vergleich mit dem Jahresplan '
                    'fehlt deshalb.',
                    style: klein,
                  ),
                ),
              Container(
                margin: const EdgeInsets.only(top: Mass.abstand12),
                padding: const EdgeInsets.only(top: Mass.abstand12),
                decoration: const BoxDecoration(border: _linie),
                child: Text(
                  'Maßgeblich sind dein Bescheid und die Behörde. Die App rechnet Bescheide '
                  'nicht nach und ändert keine Einnahme.',
                  style: klein,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

const _linie = Border(top: BorderSide(color: AppFarben.rahmenStandard));

// ---- Texte ----

/// Der Chip hinter dem Namen: wie es um die Bewilligung steht.
(StatusTyp, String) _chip(Bewilligungszeile z) {
  final b = z.bewilligung;
  if (b.art == null) return (StatusTyp.neutral, 'Unbekannt');
  if (b.unvollstaendig) return (StatusTyp.warnung, 'Nicht vollständig');
  return switch (z.lage) {
    Bewilligungslage.laeuft => (
        StatusTyp.positiv,
        'Läuft bis ${datumText(b.zeitraum!.bis)}',
      ),
    Bewilligungslage.kuenftig => (
        StatusTyp.info,
        'Bewilligt ab ${datumText(b.zeitraum!.von)}',
      ),
    Bewilligungslage.beantragt => (
        z.frueher ? StatusTyp.neutral : StatusTyp.info,
        'Beantragt',
      ),
    Bewilligungslage.abgelaufen => (
        StatusTyp.neutral,
        'Abgelaufen am ${datumText(b.zeitraum!.bis)}',
      ),
    Bewilligungslage.ohneZeitraum => (StatusTyp.neutral, 'Kein Zeitraum'),
  };
}

/// Zeitraum und Betrag; `null` ohne Zeitraum. Einer unbekannten Leistung mit nur
/// einem Tag fehlt die Zeile: Dort lässt sich nichts nachtragen.
String? _zeitraumzeile(Bewilligung b) {
  if (b.zeitraum case final z?) {
    final betrag = b.gueltigerBetrag;
    return '${datumText(z.von)} bis ${datumText(z.bis)} · '
        '${betrag == null ? 'Betrag nicht eingetragen' : '${euro(betrag)} im Monat'}';
  }
  return b.unvollstaendig && b.art != null
      ? 'Beginn oder Ende fehlt oder passt nicht zusammen. Trag beide Tage aus dem Bescheid ein.'
      : null;
}

/// Was zum Folgebescheid und zum neuen Antrag dasteht – höchstens eine Aussage.
/// Nur wenn offen ist, zu welchem von mehreren Bescheiden der Folgebescheid
/// gehört, folgt für den noch offenen die nächste. Nach dem Ende der Rückschau
/// zählt bloß noch der Folgebescheid.
List<String> _antragssaetze(Bewilligungszeile z, DateTime stichtag) {
  final art = z.bewilligung.art;
  final zeitraum = z.bewilligung.zeitraum;
  if (art == null || zeitraum == null) return const [];
  if (z.folgebescheid && !z.folgebescheidUnklar) {
    return const ['Der Folgebescheid ist eingetragen.'];
  }
  if (z.frueher) return const [];
  return [
    if (z.folgebescheidUnklar)
      'Zu einem der Bescheide bis ${datumText(zeitraum.bis)} ist ein Folgebescheid eingetragen.',
    if (!z.folgebescheid)
      if (z.abgehakt)
        art == Bewilligungsart.grundsicherungAlter
            ? 'Mit dem Sozialamt klären: als erledigt abgehakt.'
            : 'Neuer Antrag: als erledigt abgehakt.'
      else if (z.neuerAntrag case final am?)
        'Neuer Antrag: beantragt am ${datumText(am)}.'
      else
        _fristsatz(art, zeitraum.bis, stichtag),
  ];
}

/// Die Fristen am Ende einer Bewilligung von [art], wie sie am [stichtag] noch
/// ausstehen.
String _fristsatz(Bewilligungsart art, DateTime bis, DateTime stichtag) {
  final fristen = antragsfristen(art, bis);
  final vorErinnerung = antragsstufeAm(fristen, stichtag).stufe == Antragsstufe.erinnerung;
  final erinnerung = 'Erinnerung am ${datumText(fristen.erinnerung)}';
  final spaetestens = fristen.spaetestens;
  // Nur die Grundsicherung im Alter oder bei Erwerbsminderung hat keinen
  // spätesten Tag. Ob es dort einen neuen Antrag braucht, lässt der Satz offen.
  if (spaetestens == null) {
    return vorErinnerung
        ? '$erinnerung: Kläre vor Ablauf mit dem Sozialamt, ob du einen neuen Antrag stellen '
            'musst.'
        : 'Kläre mit dem Sozialamt, ob du einen neuen Antrag stellen musst.';
  }
  if (nurDatum(stichtag).isAfter(spaetestens)) {
    return 'Neuer Antrag: Für einen Anschluss ohne Lücke war der ${datumText(spaetestens)} der '
        'letzte Tag. Frag im Zweifel bei der Behörde nach.';
  }
  final anschluss = 'für einen Anschluss ohne Lücke spätestens am ${datumText(spaetestens)}.';
  final frist = vorErinnerung ? '$erinnerung, $anschluss' : anschluss;
  if (art != Bewilligungsart.wohngeld) return 'Neuer Antrag: $frist';
  return 'Neuer Antrag: Das Bundesbauministerium empfiehlt ihn etwa zwei Monate vor Ablauf'
      '${vorErinnerung ? '.' : ','} $frist';
}

// ---- Bewilligung ----

/// Eine Bewilligung: Name, Stand und Handlungen, darunter ihre Angaben.
class _Bewilligungsblock extends StatelessWidget {
  const _Bewilligungsblock({
    super.key,
    required this.zeile,
    required this.stichtag,
    required this.onBearbeiten,
    required this.onFolgebescheid,
    required this.onLoeschen,
  });

  final Bewilligungszeile zeile;
  final DateTime stichtag;
  final VoidCallback onBearbeiten;
  final VoidCallback onFolgebescheid;
  final VoidCallback onLoeschen;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final klein = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final b = zeile.bewilligung;
    final bekannt = b.art != null;
    final name = b.art?.bezeichnung ?? 'Unbekannte Leistung';
    final (typ, stand) = _chip(zeile);
    final zeitraum = _zeitraumzeile(b);

    Widget einzeilig(String satz) => Tooltip(
          message: satz,
          excludeFromSemantics: true,
          child: Text(satz, maxLines: 1, overflow: TextOverflow.ellipsis, style: klein),
        );

    return Container(
      margin: const EdgeInsets.only(top: Mass.abstand12),
      padding: const EdgeInsets.only(top: Mass.abstand8),
      decoration: const BoxDecoration(border: _linie),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Mass.abstand4,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Tooltip(
                          message: name,
                          excludeFromSemantics: true,
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer),
                          ),
                        ),
                      ),
                      const SizedBox(width: Mass.abstand12),
                      StatusChip(typ: typ, text: stand),
                    ],
                  ),
                ),
                if (bekannt) ...[
                  const SizedBox(width: Mass.abstand12),
                  OhneTastenwiederholung(
                    child: TextButton(
                      onPressed: onBearbeiten,
                      child: const Text('Bearbeiten …'),
                    ),
                  ),
                ],
                const SizedBox(width: Mass.abstand4),
                _Aktionsmenue(
                  name: name,
                  onFolgebescheid: bekannt && b.zeitraum != null && !zeile.folgebescheid
                      ? onFolgebescheid
                      : null,
                  onLoeschen: onLoeschen,
                ),
              ],
            ),
          ),
          if (zeitraum != null)
            Text(zeitraum, style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer)),
          if (b.beantragtAm != null || b.bescheidVom != null)
            Text(
              [
                if (b.beantragtAm case final am?) 'Beantragt am ${datumText(am)}',
                if (b.bescheidVom case final vom?) 'Bescheid vom ${datumText(vom)}',
              ].join(' · '),
              style: klein,
            ),
          if (bekannt && zeile.lage == Bewilligungslage.beantragt && !zeile.frueher)
            Text('Kommt der Bescheid, trag ihn hier mit „Bearbeiten …“ ein.', style: klein),
          if (bescheidVorNeuemRecht(b, stichtag: stichtag))
            Text(
              'Ein Bescheid von vor 2027 gilt grundsätzlich weiter. Bei Änderungen im laufenden '
              'Zeitraum können schon die neuen Regeln gelten.',
              style: klein,
            ),
          for (final satz in _antragssaetze(zeile, stichtag)) Text(satz, style: klein),
          if (bekannt)
            ...switch (zeile.einnahme) {
              Einnahmename(:final name) => [einzeilig('Einnahme im Jahresplan: $name')],
              EinnahmeWeg() => [Text('Die verknüpfte Einnahme gibt es nicht mehr.', style: klein)],
              // Warum der Name fehlt, sagt die Karte einmal für alle.
              KeineEinnahme() || EinnahmeUnbekannt() => const <Widget>[],
            },
          for (final hinweis in zeile.hinweise)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: Mass.abstand8,
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  size: 16,
                  color: AppFarben.statusWarnung,
                ),
                Expanded(child: Text(hinweis, style: klein)),
              ],
            ),
          if (b.notiz.trim().isNotEmpty) einzeilig('Notiz: ${b.notiz.trim()}'),
        ],
      ),
    );
  }
}

/// Das Menü einer Bewilligung; [onFolgebescheid] ist `null`, wenn es keinen
/// einzutragen gibt.
///
/// Der Knopf hat einen eigenen Fokusknoten, damit die Pfeiltasten von ihm aus
/// ins Menü führen und der Fokus zu ihm zurückkehrt. Knopf und Einträge wirken
/// nur auf einen neuen Tastendruck: Die noch gehaltene Eingabetaste, mit der
/// ein Dialog bestätigt wurde, öffnete sonst gleich den nächsten.
class _Aktionsmenue extends StatefulWidget {
  const _Aktionsmenue({
    required this.name,
    required this.onFolgebescheid,
    required this.onLoeschen,
  });

  final String name;
  final VoidCallback? onFolgebescheid;
  final VoidCallback onLoeschen;

  @override
  State<_Aktionsmenue> createState() => _AktionsmenueState();
}

class _AktionsmenueState extends State<_Aktionsmenue> {
  static const _menuebreite = 216.0;

  final _knopf = FocusNode(debugLabel: 'Weitere Aktionen');
  final _erste = FocusNode(debugLabel: 'Erste weitere Aktion');

  @override
  void dispose() {
    _knopf.dispose();
    _erste.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final eintraege = [
      if (widget.onFolgebescheid case final folge?) ('Folgebescheid eintragen …', folge),
      ('Löschen …', widget.onLoeschen),
    ];
    return MenuAnchor(
      childFocusNode: _knopf,
      // Rechtsbündig unter dem Knopf: Der steht am rechten Rand der Karte.
      alignmentOffset: const Offset(-_menuebreite, 0),
      style: const MenuStyle(alignment: AlignmentDirectional.bottomEnd),
      // Ohne das liefen die Pfeiltasten am offenen Menü vorbei.
      onOpen: () => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _erste.requestFocus();
      }),
      builder: (context, menue, _) => OhneTastenwiederholung(
        child: IconButton(
          focusNode: _knopf,
          tooltip: 'Weitere Aktionen',
          icon: Icon(
            Icons.more_vert,
            size: 20,
            semanticLabel: 'Weitere Aktionen für ${widget.name}',
          ),
          onPressed: () => menue.isOpen ? menue.close() : menue.open(),
        ),
      ),
      menuChildren: [
        for (final (i, (text, aktion)) in eintraege.indexed)
          OhneTastenwiederholung(
            child: MenuItemButton(
              focusNode: i == 0 ? _erste : null,
              style: const ButtonStyle(
                minimumSize: WidgetStatePropertyAll(Size(_menuebreite, 48)),
              ),
              onPressed: aktion,
              child: Text(text),
            ),
          ),
      ],
    );
  }
}
