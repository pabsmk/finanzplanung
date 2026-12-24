import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../app/datenbankstart.dart';
import '../../data/db/datenbank.dart';
import '../../data/einstellungen_repository.dart';
import '../../data/seed/parameterlieferungen.dart';
import '../../domain/parameter/parameterlieferung.dart';
import '../design/tokens.dart';
import '../widgets/aufzaehlung.dart';
import '../widgets/datentabelle.dart';
import '../widgets/hinweisband.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import '../widgets/zweizeilig.dart';
import 'datenpruefung_dialog.dart' show datenpruefungWartetakt;
import 'einstellung_dialoge.dart';
import 'einstellungen_anbieter.dart';

/// Zeigt, welche Steuer- und Sozialparameter für [jahr] eingetragen sind;
/// [nachUpdate]: als Meldung nach dem Einspielen einer Lieferung. Dann sagt
/// [aenderung], was die Lieferung an den schon gemeldeten Werten des Jahres
/// geändert hat; ohne sie oder beim ersten Eintragen des Jahres meldet die
/// Übersicht die Werte als eingetragen.
///
/// Das Ergebnis sagt, ob der Nutzer die Übersicht zu sehen bekam: `true`,
/// wenn der Dialog sie bis zum Schließen mindestens einmal mit ihren Daten
/// gezeigt hat; `false`, wenn sie bis dahin nur lud oder sich nicht laden
/// ließ oder der Dialog anders als über seinen Knopf „OK“ (oder Enter, Esc)
/// zuging; `null`, wenn sich gar kein Dialog öffnet, weil es für [jahr] keine
/// gelieferten Werte gibt.
Future<bool?> zeigeParameteruebersicht(
  BuildContext context,
  int jahr, {
  bool nachUpdate = false,
  Lieferaenderung? aenderung,
}) async {
  final lieferungen = ProviderScope.containerOf(context, listen: false)
      .read(parameterlieferungenProvider);
  // Ohne gelieferte Werte für das Jahr gäbe es nichts zu vergleichen.
  if (!lieferungen.any((l) => l.jahre.containsKey(jahr))) return null;
  final gezeigt = await showDialog<bool>(
    context: context,
    // Was sich von selbst geöffnet hat, soll kein Klick daneben wegwischen.
    barrierDismissible: !nachUpdate,
    builder: (_) =>
        ParameteruebersichtDialog(jahr: jahr, nachUpdate: nachUpdate, aenderung: aenderung),
  );
  // Ging der Dialog anders zu als über den eigenen Knopf, ist nicht sicher,
  // dass der Nutzer etwas gesehen hat.
  return gezeigt ?? false;
}

/// Meldung nach dem Start: Hat das Öffnen eine neue Lieferung eingespielt,
/// zeigt die App einmal, was sie eingetragen oder geändert hat. Als gemeldet
/// gilt sie erst, wenn der Nutzer die Übersicht geschlossen hat. Hat die
/// Lieferung an schon gemeldeten Werten nichts berichtigt, nichts Neues
/// gebracht und nichts bestätigt, erscheint keine Übersicht – die Lieferung
/// gilt dann gleich als gemeldet. Ließ sich die Übersicht bis zum Schließen
/// nicht zeigen (sie lud nur oder scheiterte), bleibt die Lieferung offen,
/// und der nächste Start meldet sie noch einmal.
Future<void> meldeParameterlieferung(
  BuildContext context,
  WidgetRef ref,
  Startergebnis start,
) async {
  if (!ref.read(parameterlieferungBeimStartProvider) || !startGilt(ref, start)) return;
  final repo = ref.read(einstellungenRepositoryProvider);
  final int eingespielt;
  final ({int jahr, Lieferaenderung aenderung})? meldung;
  try {
    meldung = await repo.offeneParametermeldung();
    if (meldung == null) return;
    eingespielt = int.tryParse(
          (await ref.read(datenbankProvider).einstellung(Einstellung.parameterLieferung)).trim(),
        ) ??
        1;
  } catch (_) {
    // Dann meldet sie der nächste Start.
    return;
  }
  final (:jahr, :aenderung) = meldung;
  if (_nichtsZuMelden(aenderung)) {
    if (!context.mounted || !startGilt(ref, start)) return;
    await _merkeGemeldet(repo, eingespielt);
    return;
  }
  // Nie zwei Dialoge übereinander: Hat der Nutzer unterdessen selbst einen
  // geöffnet, wartet die Übersicht, bis er wieder zu ist.
  while (context.mounted && startGilt(ref, start) && !(ModalRoute.isCurrentOf(context) ?? true)) {
    await Future<void>.delayed(datenpruefungWartetakt);
  }
  if (!context.mounted || !startGilt(ref, start)) return;
  final gezeigt =
      await zeigeParameteruebersicht(context, jahr, nachUpdate: true, aenderung: aenderung);
  // Gilt unterdessen eine andere Datenbank, gehört die Meldung nicht zu ihr;
  // ist die App abgebaut, kommt sie beim nächsten Start wieder.
  if (!context.mounted || !startGilt(ref, start)) return;
  // Hat der Nutzer nur „lädt“ oder den Fehler gesehen, erfährt er beim
  // nächsten Start, was die Lieferung gebracht hat. Öffnet sich für das Jahr
  // gar keine Übersicht, gibt es auch später nichts zu zeigen.
  if (gezeigt == false) return;
  await _merkeGemeldet(repo, eingespielt);
}

/// Schon gemeldet, und die neue Lieferung ändert an den Werten des Jahres
/// nichts, was sich zu sagen lohnt (etwa nur einen Hinweis).
bool _nichtsZuMelden(Lieferaenderung a) =>
    !a.erstmals && a.bestaetigt.isEmpty && a.berichtigt.isEmpty && a.neu.isEmpty;

Future<void> _merkeGemeldet(EinstellungenRepository repo, int eingespielt) async {
  try {
    await repo.merkeParameterlieferungGemeldet(eingespielt);
  } catch (_) {
    // Dann kommt die Übersicht beim nächsten Start noch einmal.
  }
}

/// Bis zu so vielen Werten nennt ein Band nach einem Update die Namen –
/// darüber würde die Aufzählung länger als die Übersicht darunter.
const _hoechstensNamen = 6;

/// [satz] mit den [namen] nach einem Doppelpunkt, bei zu vielen Namen nur
/// mit Punkt; [nachsatz] folgt in beiden Fällen.
String _mitNamen(String satz, List<String> namen, [String nachsatz = '']) =>
    namen.length > _hoechstensNamen
        ? '$satz.$nachsatz'
        : '$satz: ${aufzaehlung(namen)}.$nachsatz';

/// Die Bänder nach einem Update, das schon gemeldete Werte von [jahr]
/// geändert hat: berichtigt, neu, bestätigt – jedes nur, wenn es etwas zu
/// sagen gibt. [bezeichnung] nennt den Namen zu einem Schlüssel.
List<Hinweisband> _aenderungsbaender(
  Lieferaenderung a,
  String Function(String schluessel) bezeichnung,
) {
  List<String> namen(List<String> schluessel) => [for (final k in schluessel) bezeichnung(k)]
    // Wie die Zeilen der Übersicht: ohne Rücksicht auf Groß- und Kleinschreibung.
    ..sort((x, y) => x.toLowerCase().compareTo(y.toLowerCase()));
  final berichtigt = namen(a.berichtigt);
  final neu = namen(a.neu);
  final fest = namen(a.bestaetigt);
  return [
    if (berichtigt.isNotEmpty)
      Hinweisband(
        typ: StatusTyp.info,
        text: _mitNamen(
          berichtigt.length == 1
              ? '1 Wert hat das Update berichtigt'
              : '${berichtigt.length} Werte hat das Update berichtigt',
          berichtigt,
        ),
      ),
    if (neu.isNotEmpty)
      Hinweisband(
        typ: StatusTyp.info,
        text: _mitNamen(
          neu.length == 1
              ? '1 Wert ist neu dazugekommen'
              : '${neu.length} Werte sind neu dazugekommen',
          neu,
        ),
      ),
    if (fest.isNotEmpty)
      Hinweisband(
        typ: StatusTyp.positiv,
        text: fest.length == 1
            ? _mitNamen(
                '1 Wert steht jetzt fest und gilt nicht mehr als vorläufig',
                fest,
                ' An der Zahl ändert das nichts.',
              )
            : _mitNamen(
                '${fest.length} Werte stehen jetzt fest und gelten nicht mehr als vorläufig',
                fest,
                ' An den Zahlen ändert das nichts.',
              ),
      ),
  ];
}

/// Chip einer Zeile der Übersicht.
(String, StatusTyp) _vergleichsstatusChip(Vergleichsstatus status, int jahr) => switch (status) {
      Vergleichsstatus.vorlaeufig => ('vorläufig', StatusTyp.warnung),
      Vergleichsstatus.ohneStand => ('ohne Stand $jahr', StatusTyp.warnung),
      Vergleichsstatus.beibehalten => ('eigener Wert gilt weiter', StatusTyp.info),
      Vergleichsstatus.eigenerWert => ('eigener Wert', StatusTyp.info),
      Vergleichsstatus.geaendert => ('geändert', StatusTyp.info),
      Vergleichsstatus.unveraendert => ('unverändert', StatusTyp.neutral),
    };

/// Die Zusammenfassung über der Tabelle: nur Zahlen über null.
String _parameterzusammenfassung(Parameterjahresuebersicht u) => [
      for (final (status, einzahl, mehrzahl) in [
        (Vergleichsstatus.geaendert, 'geändert', 'geändert'),
        (Vergleichsstatus.vorlaeufig, 'vorläufig', 'vorläufig'),
        (Vergleichsstatus.eigenerWert, 'eigener Wert', 'eigene Werte'),
        (Vergleichsstatus.beibehalten, 'eigener Wert gilt weiter', 'eigene Werte gelten weiter'),
        (Vergleichsstatus.ohneStand, 'ohne Stand ${u.jahr}', 'ohne Stand ${u.jahr}'),
        (Vergleichsstatus.unveraendert, 'unverändert', 'unverändert'),
      ])
        if (u.anzahl(status) > 0) anzahlText(u.anzahl(status), einzahl, mehrzahl),
    ].join(' · ');

/// Figma: „Dialog · Werte eines Jahres“ – die Parameter eines Jahres im
/// Vergleich mit dem Vorjahr; ein Klick auf eine Zeile ändert den Wert.
/// Nach einem Update, das schon gemeldete Werte des Jahres geändert hat,
/// heißt er „Werte …“ mit dem Jahr und „aktualisiert“ und sagt in eigenen
/// Bändern vor den übrigen, was berichtigt, neu oder nicht mehr vorläufig ist.
/// Beim Schließen gibt er zurück, ob er die Übersicht mit ihren Daten gezeigt
/// hat.
class ParameteruebersichtDialog extends ConsumerStatefulWidget {
  const ParameteruebersichtDialog({
    super.key,
    required this.jahr,
    this.nachUpdate = false,
    this.aenderung,
  });

  final int jahr;
  final bool nachUpdate;

  /// Was die gemeldete Lieferung an den Werten des Jahres geändert hat – nur
  /// mit [nachUpdate] von Belang. Ohne sie oder beim ersten Eintragen des
  /// Jahres bleibt es bei „eingetragen“ im Titel.
  final Lieferaenderung? aenderung;

  @override
  ConsumerState<ParameteruebersichtDialog> createState() => _ParameteruebersichtDialogState();
}

class _ParameteruebersichtDialogState extends ConsumerState<ParameteruebersichtDialog> {
  /// `null`: noch nicht gewählt – dann „Änderungen“, wenn es welche gibt.
  bool? _alle;

  int get _jahr => widget.jahr;

  /// Die Änderung an schon gemeldeten Werten, die die Übersicht nach einem
  /// Update nennt – sonst `null`.
  Lieferaenderung? get _aktualisiert {
    final a = widget.aenderung;
    return widget.nachUpdate && a != null && !a.erstmals ? a : null;
  }

  /// Ob der Dialog die Übersicht schon einmal mit ihren Daten gezeigt hat –
  /// ein späteres Neuladen oder ein Fehler nimmt das nicht zurück.
  bool _gezeigt = false;

  void _schliessen() => Navigator.of(context).pop(_gezeigt);

  Future<void> _aendere(String schluessel) async {
    final staende = ref.read(parameteruebersichtFuerProvider(_jahr)).value;
    final stand = staende?.where((s) => s.gueltig.schluessel == schluessel).firstOrNull;
    if (stand == null) return;
    await showDialog<void>(
      context: context,
      builder: (_) => ParameterDialog(parameter: stand, jahr: _jahr),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final aktualisiert = _aktualisiert != null;
    final einleitung = aktualisiert
        ? 'Mit dem Update hat die App die Steuer- und Sozialparameter für $_jahr auf den '
            'neuesten Stand gebracht. Deine eigenen Werte hat sie nicht verändert.'
        : widget.nachUpdate
            ? 'Mit dem Update hat die App die Steuer- und Sozialparameter für $_jahr '
                'eingetragen. Sie gelten ab $_jahr – für ${_jahr - 1} rechnet die App weiter mit '
                'den bisherigen Werten. Deine eigenen Werte hat sie nicht verändert.'
            : 'Die Steuer- und Sozialparameter für $_jahr im Vergleich mit ${_jahr - 1}. Ein '
                'Wert gilt ab seinem Jahr, bis ein neuerer folgt.';
    final titel = aktualisiert
        ? 'Werte $_jahr aktualisiert'
        : widget.nachUpdate
            ? 'Werte $_jahr eingetragen'
            : 'Werte $_jahr';
    final uebersicht = ref.watch(parameterjahresuebersichtProvider(_jahr));
    // Genau dann stehen Bänder und Tabelle im Dialog.
    if (uebersicht is AsyncData) _gezeigt = true;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter): _schliessen,
        const SingleActivator(LogicalKeyboardKey.numpadEnter): _schliessen,
        const SingleActivator(LogicalKeyboardKey.escape): _schliessen,
      },
      child: Focus(
        autofocus: true,
        child: Dialog(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 760,
              maxHeight: MediaQuery.sizeOf(context).height * 0.8,
            ),
            child: Padding(
              padding: const EdgeInsets.all(Mass.abstand24),
              child: LayoutBuilder(builder: (context, grenzen) {
                // In einem niedrigen Fenster bliebe für die Tabelle neben
                // Bändern und Text kaum eine Zeile – dann rollt alles über
                // „OK“, und die Tabelle behält eine feste Höhe. Die Bänder
                // nach einem Update brauchen zusätzlich Platz.
                final eng = grenzen.maxHeight < _mindesthoehe + _zuschlag(_aktualisiert);
                final oben = [
                  Text(
                    titel,
                    style: text.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
                  ),
                  const SizedBox(height: Mass.abstand24),
                  Text(einleitung, style: sekundaer),
                  ...switch (uebersicht) {
                    AsyncData(:final value) => _inhalt(context, value, eng: eng),
                    AsyncError(:final error) => [
                        const SizedBox(height: Mass.abstand20),
                        Hinweisband(
                          typ: StatusTyp.warnung,
                          text: 'Die Parameter ließen sich nicht laden.',
                          zusatz: 'Meldung: $error',
                        ),
                      ],
                    _ => const [
                        SizedBox(height: Mass.abstand20),
                        Center(
                          child: SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      ],
                  },
                ];
                final ok = Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(onPressed: _schliessen, child: const Text('OK')),
                );
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (eng)
                      Flexible(
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: oben,
                          ),
                        ),
                      )
                    else
                      ...oben,
                    const SizedBox(height: Mass.abstand24),
                    ok,
                  ],
                );
              }),
            ),
          ),
        ),
      ),
    );
  }

  /// Darunter rollt der ganze Inhalt statt nur der Tabelle.
  static const _mindesthoehe = 600.0;

  /// Was die Bänder nach einem Update samt Abstand zusätzlich brauchen: eines
  /// ohne Namen eine Zeile; eines mit Namen bis zu vier – so viele füllen die
  /// sechs längsten Bezeichnungen – und eine mehr, damit der Tabelle auch dann
  /// Kopf und drei Zeilen bleiben.
  static double _zuschlag(Lieferaenderung? a) => a == null
      ? 0
      : [
          for (final liste in [a.berichtigt, a.neu, a.bestaetigt])
            if (liste.isNotEmpty) liste.length > _hoechstensNamen ? 56.0 : 136.0,
        ].fold(0, (summe, h) => summe + h);

  /// Kopfzeile und drei Zeilen der Tabelle, samt Rand der Karte.
  static const _engeTabelle = 44 + 3 * 56 + 2.0;

  List<Widget> _inhalt(BuildContext context, Parameterjahresuebersicht u, {required bool eng}) {
    final text = Theme.of(context).textTheme;
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final aenderungen = u.aenderungen;
    final alle = _alle ?? aenderungen.isEmpty;
    final zeilen = alle ? u.zeilen : aenderungen;

    final vorlaeufig = u.anzahl(Vergleichsstatus.vorlaeufig);
    final ohneStand = u.anzahl(Vergleichsstatus.ohneStand);
    final beibehalten = [
      for (final z in u.zeilen)
        if (z.status == Vergleichsstatus.beibehalten) z,
    ];
    final aenderung = _aktualisiert;
    final namen = {for (final z in u.zeilen) z.schluessel: z.bezeichnung};
    final baender = [
      if (aenderung != null)
        ..._aenderungsbaender(
          aenderung,
          // Einen Schlüssel, den der Nutzer gelöscht hat, kennt nur noch der Katalog.
          (k) => namen[k] ?? parameterkatalog[k]?.bezeichnung ?? k,
        ),
      if (vorlaeufig > 0)
        Hinweisband(
          typ: StatusTyp.warnung,
          text: vorlaeufig == 1
              ? '1 Wert ist vorläufig: Er war bei Erscheinen dieser Version noch nicht '
                  'beschlossen. Ein späteres Update ersetzt ihn, solange du ihn nicht änderst.'
              : '$vorlaeufig Werte sind vorläufig: Sie waren bei Erscheinen dieser Version noch '
                  'nicht beschlossen. Ein späteres Update ersetzt sie, solange du sie nicht '
                  'änderst.',
        ),
      if (beibehalten.isNotEmpty)
        Hinweisband(
          typ: StatusTyp.info,
          text: 'Für ${aufzaehlung([for (final z in beibehalten) z.bezeichnung])} gilt dein '
              'eigener Wert weiter.'
              '${beibehalten.any((z) => z.schluessel == 'P_KVZusatz') ? ' Den Zusatzbeitrag '
                  'für $_jahr nennt dir deine Krankenkasse.' : ''}',
        ),
      if (ohneStand > 0)
        Hinweisband(
          typ: StatusTyp.warnung,
          text: ohneStand == 1
              ? '1 Wert hat keinen Stand für $_jahr – für ihn gilt weiter der Wert von '
                  '${_jahr - 1}.'
              : '$ohneStand Werte haben keinen Stand für $_jahr – für sie gilt weiter der Wert '
                  'von ${_jahr - 1}.',
        ),
    ];

    final tabelle = Datentabelle(
      mindestbreite: 640,
      leerText: 'Gegenüber ${_jahr - 1} hat sich nichts geändert.',
      spalten: [
        const Tabellenspalte('Parameter'),
        Tabellenspalte('${_jahr - 1}', breite: 130, rechts: true),
        Tabellenspalte('$_jahr', breite: 130, rechts: true),
        const Tabellenspalte('Status', breite: 170),
      ],
      zeilen: zeilen.length,
      onTap: (i) => _aendere(zeilen[i].schluessel),
      zellen: (context, i) {
        final z = zeilen[i];
        final eigen = z.status == Vergleichsstatus.eigenerWert ||
            z.status == Vergleichsstatus.beibehalten;
        final geliefert = z.geliefert;
        final zurueck = z.status == Vergleichsstatus.ohneStand ||
            z.status == Vergleichsstatus.beibehalten;
        final (chip, typ) = _vergleichsstatusChip(z.status, _jahr);
        final vorjahr = z.vorjahr;
        return [
          Zweizeilig(
            z.bezeichnung,
            eigen && geliefert != null
                ? 'mitgeliefert: ${parameterText(geliefert, z.einheit)}'
                : z.hinweis,
          ),
          Text(
            vorjahr == null ? '–' : parameterText(vorjahr, z.einheit),
            style: sekundaer,
          ),
          Text(parameterText(z.wert, z.einheit), style: zurueck ? sekundaer : betont),
          StatusChip(typ: typ, text: chip),
        ];
      },
    );

    return [
      const SizedBox(height: Mass.abstand20),
      Text(_parameterzusammenfassung(u), style: betont),
      for (final band in baender) ...[const SizedBox(height: Mass.abstand12), band],
      const SizedBox(height: Mass.abstand16),
      Wrap(
        spacing: Mass.abstand8,
        runSpacing: Mass.abstand8,
        children: [
          AuswahlChip(
            text: 'Änderungen (${aenderungen.length})',
            ausgewaehlt: !alle,
            onTap: () => setState(() => _alle = false),
          ),
          AuswahlChip(
            text: 'Alle (${u.zeilen.length})',
            ausgewaehlt: alle,
            onTap: () => setState(() => _alle = true),
          ),
        ],
      ),
      const SizedBox(height: Mass.abstand16),
      // Sonst rollt nur die Tabelle; Zusammenfassung, Bänder und „OK“ bleiben
      // stehen.
      if (eng)
        SizedBox(height: _engeTabelle, child: tabelle)
      else
        Flexible(child: tabelle),
      const SizedBox(height: Mass.abstand16),
      Text(
        'Mit einem Klick auf eine Zeile änderst du den Wert für $_jahr.'
        '${widget.nachUpdate ? ' Die Übersicht findest du später unter '
            '„Einstellungen › Steuerparameter“.' : ''}',
        style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
      ),
    ];
  }
}
