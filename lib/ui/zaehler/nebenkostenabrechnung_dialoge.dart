import 'dart:async';
import 'dart:math';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/rendering.dart' show BoxParentData, RenderShiftedBox;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/excel/runden.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/nebenkosten_repository.dart';
import '../../domain/konten/kontostand.dart' show centVon, istGueltigerBetrag;
import '../../domain/nebenkosten/abrechnungszeitraum.dart';
import '../../domain/nebenkosten/nebenkosten.dart';
import '../../domain/nebenkosten/nebenkostenfristen.dart';
import '../../domain/nebenkosten/nebenkostensummen.dart';
import '../../domain/nebenkosten/nebenkostentexte.dart';
import '../../domain/nebenkosten/quote.dart';
import '../../domain/nebenkosten/wohnung.dart';
import '../../domain/nebenkosten/zeitanteil.dart';
import '../design/tokens.dart';
import '../jahresplan/posten_bezahlt_dialog.dart' show postenfehlerInsBild;
import '../termine/titelhinweis.dart';
import '../widgets/betragsfeld.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/fokuszeile.dart';
import '../widgets/formularpruefung.dart';
import '../widgets/hinweisband.dart';
import '../widgets/infozeichen.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart' show AuswahlChip;
import 'nebenkosten_anbieter.dart';
import 'nebenkosten_dialoge.dart' show nichtGespeichert, stichtagfeld35a;
import 'wohnungen_anbieter.dart';

const _breite = 608.0;
const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Was der Nutzer erfährt, wenn das Löschen mit [fehler] scheitert.
String _nichtGeloescht(Object fehler) => 'Das ließ sich nicht löschen. (${fehlerKurz(fehler)})';

/// „01.01.2026 – 31.12.2026“; fehlt ein Tag, „ab …“ oder „bis …“.
String? zeitraumText(DateTime? von, DateTime? bis) => switch ((von, bis)) {
      (null, null) => null,
      (final von?, null) => 'ab ${datumText(von)}',
      (null, final bis?) => 'bis ${datumText(bis)}',
      (final von?, final bis?) => '${datumText(von)} – ${datumText(bis)}',
    };

// ---- Umgebung und Laden ----

/// Was ein Weg durch mehrere Dialoge braucht. Der Knopf, der ihn begonnen hat, kann
/// inzwischen verschwunden sein – der leere Zustand weicht der neuen Abrechnung –,
/// und mit ihm sein `ref` und sein `context`.
class _Umgebung {
  _Umgebung(BuildContext context)
      : container = ProviderScope.containerOf(context, listen: false),
        melder = ScaffoldMessenger.of(context),
        navigator = Navigator.of(context, rootNavigator: true);

  final ProviderContainer container;
  final ScaffoldMessengerState melder;
  final NavigatorState navigator;

  NebenkostenRepository get repo => container.read(nebenkostenRepositoryProvider);

  void melde(String text) => melder
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(persist: false, content: Text(text)));

  Future<T?> zeige<T>(Widget dialog) =>
      showDialog<T>(context: navigator.context, builder: (_) => dialog);
}

class _Sperre {
  bool belegt = false;
}

/// Ob gerade ein Dialog zu einer Abrechnung aufgeht oder offen ist.
final _sperreProvider = Provider<_Sperre>((ref) => _Sperre());

/// Führt [vorgang] aus, außer es läuft schon einer: Bis alles gelesen ist, steht
/// noch kein Dialog da, und ein Doppelklick öffnete zwei übereinander.
Future<T?> _einzeln<T>(_Umgebung u, Future<T?> Function() vorgang) async {
  final sperre = u.container.read(_sperreProvider);
  if (sperre.belegt) return null;
  sperre.belegt = true;
  try {
    return await vorgang();
  } finally {
    sperre.belegt = false;
  }
}

/// Ob die Anbieter zeigen, was gerade in der Datenbank steht. Was sich nicht lesen
/// lässt, melden sie selbst; darauf wartet niemand.
Future<bool> _wieDatenbank(ProviderContainer container) async {
  final db = container.read(datenbankProvider);
  final zeilen = container.read(abrechnungszeilenProvider);
  final positionen = container.read(abrechnungspositionenProvider);
  final wohnungen = container.read(wohnungenProvider);
  bool gleich<T>(AsyncValue<Iterable<T>> gezeigt, Iterable<T> gespeichert) =>
      gezeigt.hasError ||
      gezeigt.hasValue && setEquals(gezeigt.requireValue.toSet(), gespeichert.toSet());
  try {
    if (!gleich(positionen, await db.select(db.nebenkostenpositionen).get())) return false;
    final ids = {for (final o in await db.select(db.objekte).get()) o.id};
    if (!gleich(wohnungen.whenData((alle) => alle.map((w) => w.id)), ids)) return false;
    if (zeilen.value?.any((a) => a is UnlesbareEckdaten) ?? false) return true;
    return gleich(
      zeilen.whenData((alle) => alle.whereType<LesbareEckdaten>().map((a) => a.zeile)),
      await db.select(db.nebenkosteneckdaten).get(),
    );
  } catch (_) {
    return true;
  }
}

/// Die Abrechnungen des Haushalts, sobald sie dem Stand der Datenbank entsprechen;
/// ein Fehler, wenn sich keine lesen lässt.
Future<AsyncValue<Abrechnungsliste>> _abgeglichen(ProviderContainer container) async {
  final fertig = Completer<AsyncValue<Abrechnungsliste>>();
  var abgeglichen = false;
  final abo = container.listen(nebenkostenuebersichtProvider, (_, neu) {
    if (abgeglichen && !neu.isLoading && !fertig.isCompleted) fertig.complete(neu);
  });
  final wahl = container.listen(wohnungswahlProvider, (_, _) {});
  try {
    // Hat eine Zeit lang niemand zugehört, nennen die Anbieter zuerst einen
    // früheren Stand; der Dialog zeigte dann alte Werte und schriebe sie zurück.
    // Begrenzt, falls eine Quelle hängt.
    var runde = 0;
    do {
      await Future<void>.delayed(Duration.zero);
    } while (!await _wieDatenbank(container) && ++runde < 100);
    await Future<void>.delayed(Duration.zero);
    abgeglichen = true;
    final jetzt = abo.read();
    return jetzt.isLoading ? await fertig.future : jetzt;
  } finally {
    abo.close();
    wahl.close();
  }
}

/// Was sich lesen lässt; ohne eine einzige lesbare Abrechnung ist die Liste leer.
Abrechnungsliste _lesbar(AsyncValue<Abrechnungsliste> stand) =>
    stand.hasError ? const Abrechnungsliste() : stand.value ?? const Abrechnungsliste();

/// Die Abrechnung [id]; gibt es sie nicht oder lässt sie sich nicht lesen, steht das
/// als Meldung da und dies ergibt `null`.
Future<Nebenkostenuebersicht?> _geladen(_Umgebung u, int id) async {
  final stand = await _abgeglichen(u.container);
  final liste = _lesbar(stand);
  if (liste.mit(id) case final abrechnung?) return abrechnung;
  final fehler = stand.hasError
      ? stand.error
      : liste.nichtLesbare.where((a) => a.id == id).firstOrNull?.fehler;
  u.melde(
    fehler == null
        ? '${const AbrechnungFehlt()}'
        : 'Die Nebenkostenabrechnung ließ sich nicht lesen. (${fehlerKurz(fehler)})',
  );
  return null;
}

// ---- Einstiege ----

/// Womit „Neue Abrechnung“ beginnt.
class _Vorgabe {
  const _Vorgabe({
    this.wohnungId,
    this.art,
    this.von,
    this.bis,
    this.berichtigt,
    this.tageSelbst = false,
  });

  final int? wohnungId;
  final Abrechnungsart? art;
  final DateTime? von;
  final DateTime? bis;

  /// Nummer der Abrechnung, die berichtigt wird.
  final int? berichtigt;

  /// Die Tage hat der Nutzer schon eingetragen; kein Vorschlag ersetzt sie.
  final bool tageSelbst;
}

/// Öffnet „Neue Abrechnung“ (Figma: „Dialog · Neue Abrechnung“). Ist sie angelegt,
/// ist sie gewählt, und ihre Eckdaten öffnen sich. Liefert die Nummer der angelegten
/// Abrechnung, sobald auch dieser Dialog zu ist.
Future<int?> zeigeNeueAbrechnung(
  BuildContext context,
  WidgetRef ref, {
  int? wohnungId,
  Abrechnungsart? art,
  DateTime? von,
  DateTime? bis,
  int? berichtigt,
}) =>
    _neueAbrechnung(
      _Umgebung(context),
      _Vorgabe(wohnungId: wohnungId, art: art, von: von, bis: bis, berichtigt: berichtigt),
    );

Future<int?> _neueAbrechnung(_Umgebung u, _Vorgabe vorgabe) async {
  final angelegt = await _einzeln<_Angelegt>(u, () async {
    await _abgeglichen(u.container);
    final wahl = u.container.read(wohnungswahlProvider).value;
    if (!u.navigator.mounted) return null;
    if (wahl == null || !wahl.kannZuordnen) {
      u.melde(wohnungenUnlesbarText);
      return null;
    }
    return u.zeige<_Angelegt>(_NeueAbrechnungDialog(vorgabe: vorgabe, wahl: wahl));
  });
  if (angelegt == null) return null;
  _waehleAngelegte(u, angelegt);
  await _eckdaten(u, angelegt.id, stelle: angelegt.stelle, nachAnlegen: true);
  return angelegt.id;
}

/// Legt zur Abrechnung [ursprung] eine Berichtigung an, wählt sie und öffnet ihre
/// Eckdaten; ohne eigenen Dialog. Ein Fehler steht als Meldung da.
Future<void> berichtigungAnlegen(
  BuildContext context,
  Nebenkostenuebersicht ursprung,
) async {
  final u = _Umgebung(context);
  final angelegt = await _einzeln<_Angelegt>(u, () async {
    try {
      return _Angelegt.berichtigung(await u.repo.legeBerichtigungAn(ursprung.id), ursprung);
    } on SchonBerichtigt catch (fehler) {
      u.melde('$fehler');
    } catch (fehler) {
      u.melde(nichtGespeichert(fehler));
    }
    return null;
  });
  if (angelegt == null) return;
  _waehleAngelegte(u, angelegt);
  await _eckdaten(u, angelegt.id, stelle: angelegt.stelle, nachAnlegen: true);
}

/// Legt für die gezeigte Wohnung die erste Abrechnung mit den üblichen Kostenarten
/// an, noch ohne Zeitraum, und wählt sie. Ein Fehler steht als Meldung da.
Future<void> ersteAbrechnungAnlegen(BuildContext context) async {
  final u = _Umgebung(context);
  await _einzeln<void>(u, () async {
    try {
      final wahl = u.container.read(wohnungswahlProvider).value;
      if (wahl == null || !wahl.kannZuordnen) {
        u.melde(wohnungenUnlesbarText);
        return;
      }
      // Auch zu einer beendeten Wohnung, wenn gerade sie zu sehen ist.
      final id = await u.repo.legeUeblicheKostenartenAn(
        wohnungId: wahl.gewaehlt?.id ?? wahl.vorgabeId,
      );
      u.container.read(nebenkostenwahlProvider.notifier).waehle(id);
    } catch (fehler) {
      u.melde(nichtGespeichert(fehler));
    }
  });
}

/// Zeigt die eben angelegte Abrechnung, auch wenn das Modul eine andere Wohnung
/// zeigt: Sonst sähe es aus, als wäre nichts geschehen.
void _waehleAngelegte(_Umgebung u, _Angelegt angelegt) {
  final wohnungId = angelegt.wohnungId;
  final wahl = u.container.read(wohnungswahlProvider).value;
  if (wohnungId != null && wahl != null && !wahl.zeigt(wohnungId)) {
    u.container.read(wohnungsspeicherProvider.notifier).zeige(wohnungId);
  }
  u.container.read(nebenkostenwahlProvider.notifier).waehle(angelegt.id);
  u.melde('${angelegt.name} angelegt.');
}

/// Die Stelle, an der [zeigeEckdaten] aufgeht.
enum Eckdatenstelle {
  zeitraum,
  nutzung,
  aufteilung,
  vorauszahlungen,
  ergebnis,
  beschluss,
  ruecklage,
  verteilung,
  getragen35a,
}

/// Öffnet die Eckdaten der Abrechnung [eckdatenId] (Figma: „Dialog · Eckdaten“). Mit
/// [stelle] ist der passende Abschnitt offen und das Feld im Bild.
Future<void> zeigeEckdaten(
  BuildContext context,
  WidgetRef ref,
  int eckdatenId, {
  Eckdatenstelle? stelle,
}) =>
    _eckdaten(_Umgebung(context), eckdatenId, stelle: stelle);

Future<void> _eckdaten(
  _Umgebung u,
  int id, {
  Eckdatenstelle? stelle,
  bool nachAnlegen = false,
}) async {
  final ausgang = await _einzeln<_Eckdatenausgang>(u, () async {
    final abrechnung = await _geladen(u, id);
    if (abrechnung == null || !u.navigator.mounted) return null;
    final mehrere = u.container.read(wohnungswahlProvider).value?.mehrere ?? false;
    return u.zeige<_Eckdatenausgang>(_EckdatenDialog(
      umgebung: u,
      abrechnung: abrechnung,
      name: [abrechnung.name, if (mehrere) ?abrechnung.wohnung?.name].join(' · '),
      stelle: stelle,
      nachAnlegen: nachAnlegen,
    ));
  });
  switch (ausgang) {
    case null || _Gespeichert(hakenUebernommen: false):
      break;
    case _Gespeichert():
      u.melde(_schonAbgehakt);
    case _Entfernt(:final meldung):
      u.melde(meldung);
    case _AndereAbrechnung(:final vorgabe):
      await _neueAbrechnung(u, vorgabe);
  }
}

/// Fragt nach und löscht die Abrechnung [eckdatenId] (Figma: „Rückfrage · Abrechnung
/// löschen“) – der Weg aus der Liste und vom Band einer nicht lesbaren.
Future<void> zeigeAbrechnungLoeschen(
  BuildContext context,
  WidgetRef ref,
  int eckdatenId,
) async {
  final u = _Umgebung(context);
  await _einzeln<void>(u, () async {
    try {
      if (await _loesche(u, eckdatenId)) u.melde(_geloeschtText);
    } on AbrechnungFehlt catch (fehler) {
      u.melde('$fehler');
    } catch (fehler) {
      u.melde(_nichtGeloescht(fehler));
    }
  });
}

const _geloeschtText = 'Abrechnung gelöscht.';
const _schonAbgehakt = 'Die Einwendungsfrist hattest du schon abgehakt.';

// ---- Bausteine ----

/// Ein Tooltip, den auch die Tabulatortaste zeigt – an etwas, das selbst keinen Fokus
/// bekommt, wie ein gesperrter Knopf oder ein Kennzeichen.
class Tastentooltip extends StatefulWidget {
  const Tastentooltip({super.key, required this.text, required this.child});

  final String text;
  final Widget child;

  @override
  State<Tastentooltip> createState() => _TastentooltipState();
}

class _TastentooltipState extends State<Tastentooltip> {
  final _tooltip = GlobalKey<TooltipState>();
  var _fokus = false;

  void _gewechselt(bool fokus) {
    if (!mounted) return;
    setState(() => _fokus = fokus);
    if (fokus) {
      _tooltip.currentState?.ensureTooltipVisible();
    } else {
      Tooltip.dismissAllToolTips();
    }
  }

  @override
  Widget build(BuildContext context) => Focus(
        onFocusChange: _gewechselt,
        child: Tooltip(
          key: _tooltip,
          message: widget.text,
          constraints: const BoxConstraints(maxWidth: 360),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Mass.radiusKlein),
              border: _fokus ? Border.all(color: AppFarben.primaer, width: 2) : null,
            ),
            child: widget.child,
          ),
        ),
      );
}

/// Ein Auswahlpunkt mit Titel und kleiner zweiter Zeile; gehört in eine [RadioGroup].
class _Auswahlpunkt<T> extends StatelessWidget {
  const _Auswahlpunkt({
    super.key,
    required this.wert,
    required this.titel,
    required this.onTap,
    this.hilfe,
  });

  final T wert;
  final String titel;
  final String? hilfe;
  final VoidCallback onTap;

  static const double _titelhoehe = 24;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: InkWell(
        // Den Fokus trägt der Punkt selbst; zwei je Zeile wären einer zu viel.
        canRequestFocus: false,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Mass.abstand4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 20,
                height: _titelhoehe,
                child: Radio<T>(
                  value: wert,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
              ),
              const SizedBox(width: Mass.abstand12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      constraints: const BoxConstraints(minHeight: _titelhoehe),
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        titel,
                        style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
                      ),
                    ),
                    if (hilfe case final hilfe?)
                      Text(
                        hilfe,
                        style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                      ),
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

/// Ein Kästchen mit seinem Titel, bündig mit den Auswahlpunkten.
class _Kaestchen extends StatelessWidget {
  const _Kaestchen({
    super.key,
    required this.wert,
    required this.titel,
    required this.onChanged,
  });

  final bool wert;
  final String titel;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: InkWell(
        canRequestFocus: false,
        onTap: () => onChanged(!wert),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Mass.abstand4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox.square(
                dimension: 20,
                child: Checkbox(
                  value: wert,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                  onChanged: (neu) => onChanged(neu ?? false),
                ),
              ),
              const SizedBox(width: Mass.abstand12),
              Expanded(
                child: Text(
                  titel,
                  style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Der Text eines Auswahlfelds, im Feld wie in seiner Liste: einzeilig, gekürzt mit
/// Tooltip.
class _Eintrag extends StatelessWidget {
  const _Eintrag(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Titelhinweis(
        titel: text,
        stil: null,
        child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
      );
}

/// Eine Überschrift im Dialog, dahinter ein Infozeichen.
class _Ueberschrift extends StatelessWidget {
  const _Ueberschrift(this.text, {this.info});

  final String text;
  final String? info;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Flexible(
            child: Text(
              text,
              style: Theme.of(context)
                  .textTheme
                  .labelLarge
                  ?.copyWith(color: AppFarben.textPrimaer),
            ),
          ),
          if (info case final info?) Infozeichen(info),
        ],
      );
}

/// Rückt [child] um [um] nach oben: Der Rahmen lässt unter seinem Titel mehr Platz,
/// als der Name darunter braucht.
class _Hochgerueckt extends SingleChildRenderObjectWidget {
  const _Hochgerueckt({required this.um, required super.child});

  final double um;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderHochgerueckt(um);

  @override
  void updateRenderObject(BuildContext context, _RenderHochgerueckt renderObject) =>
      renderObject.um = um;
}

class _RenderHochgerueckt extends RenderShiftedBox {
  _RenderHochgerueckt(this._um) : super(null);

  double _um;
  set um(double wert) {
    if (wert == _um) return;
    _um = wert;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final kind = child!..layout(constraints, parentUsesSize: true);
    size = constraints.constrain(Size(kind.size.width, max(0, kind.size.height - _um)));
    (kind.parentData! as BoxParentData).offset = Offset(0, -_um);
  }
}

/// Der Fehler des letzten Versuchs über den Knöpfen eines Dialogs.
class _Fehlerband extends StatelessWidget {
  const _Fehlerband(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Mass.abstand20),
        child: Hinweisband(typ: StatusTyp.kritisch, text: text),
      );
}

/// Was an der Zahl in einem [_Wertfeld] nicht stimmt; [text] ist nicht leer.
String? _zahlfehler(String text, {required bool ganzzahl}) {
  if (zahlZuGross(text)) return zahlZuGrossText;
  final zahl = zahlAusText(text);
  if (ganzzahl) {
    // Nur Ziffern: Dart läse auch „0x10“ als ganze Zahl, beim Speichern gilt das nicht.
    return RegExp(r'^\d+$').hasMatch(text) && zahl != null && zahl >= 1
        ? null
        : 'Ganze Zahl ab 1';
  }
  if (zahl == null) return 'Bitte eine Zahl angeben';
  return zahl < 0 ? 'Der Wert darf nicht negativ sein' : null;
}

/// Betragsfeld mit Platzhalter und auf Wunsch einem Infozeichen hinter der
/// Bezeichnung. Mit [info] beginnt der Baustein [DatumFeld.infoUeberstand] über dem
/// Rahmen des Felds, wie ein Datumsfeld auch.
class _Wertfeld extends StatefulWidget {
  const _Wertfeld({
    super.key,
    required this.controller,
    required this.bezeichnung,
    this.platzhalter,
    this.hilfe,
    this.einheit,
    this.info,
    this.ganzzahl = false,
    this.gesperrt = false,
    this.pruefen,
    this.leerPruefen,
  });

  final TextEditingController controller;
  final String bezeichnung;
  final String? platzhalter;
  final String? hilfe;
  final String? einheit;
  final String? info;
  final bool ganzzahl;
  final bool gesperrt;

  /// Weitere Prüfung eines lesbaren Werts ab 0.
  final String? Function(double wert)? pruefen;
  final String? Function()? leerPruefen;

  @override
  State<_Wertfeld> createState() => _WertfeldState();
}

class _WertfeldState extends State<_Wertfeld> {
  final _stelle = LayerLink();

  /// Die Bezeichnung erscheint über dem Feld auf drei Viertel verkleinert; so groß
  /// muss dort sein, was am Ende seine eigene Größe hat.
  static const double _angelegt = Infozeichen.flaeche / 0.75;

  String? _pruefe(String? text) {
    final t = (text ?? '').trim();
    if (t.isEmpty) return widget.leerPruefen?.call();
    return _zahlfehler(t, ganzzahl: widget.ganzzahl) ?? widget.pruefen?.call(zahlAusText(t)!);
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    final feld = TextFormField(
      controller: widget.controller,
      enabled: !widget.gesperrt,
      keyboardType: TextInputType.numberWithOptions(decimal: !widget.ganzzahl),
      decoration: InputDecoration(
        labelText: info == null ? widget.bezeichnung : null,
        label: info == null
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(widget.bezeichnung, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                  CompositedTransformTarget(
                    link: _stelle,
                    child: const SizedBox.square(dimension: _angelegt),
                  ),
                ],
              ),
        hintText: widget.platzhalter,
        suffixText: widget.einheit,
        helperText: widget.hilfe,
        helperMaxLines: 4,
        errorMaxLines: 3,
      ),
      validator: _pruefe,
    );
    if (info == null) return feld;
    // Das Zeichen liegt über dem Feld und nicht in der Bezeichnung: Außerhalb seines
    // Rahmens nimmt das Feld keine Klicks an. Die Tabulatortaste geht erst ins Feld.
    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.only(top: DatumFeld.infoUeberstand),
            child: FocusTraversalOrder(order: const NumericFocusOrder(1), child: feld),
          ),
          Positioned(
            left: 0,
            top: 0,
            child: CompositedTransformFollower(
              link: _stelle,
              showWhenUnlinked: false,
              child: SizedBox.square(
                dimension: _angelegt,
                child: FocusTraversalOrder(
                  order: const NumericFocusOrder(2),
                  child: FittedBox(child: Infozeichen(info)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Zwei Felder nebeneinander. Hat eines ein Infozeichen, beginnt die Reihe um dessen
/// Überstand höher, und das andere rückt gleich weit ein. Die Tabulatortaste geht erst
/// durch das linke, dann durch das rechte, auch wenn ein Infozeichen höher steht.
class _Reihe extends StatelessWidget {
  const _Reihe(this.links, this.rechts, {this.infoLinks = false, this.infoRechts = false});

  final Widget links;
  final Widget? rechts;
  final bool infoLinks;
  final bool infoRechts;

  bool get ragt => infoLinks || infoRechts;

  @override
  Widget build(BuildContext context) {
    Widget feld(Widget? feld, {required bool info}) => Expanded(
          child: FocusTraversalGroup(
            child: Padding(
              padding: EdgeInsets.only(top: ragt && !info ? DatumFeld.infoUeberstand : 0),
              child: feld ?? const SizedBox.shrink(),
            ),
          ),
        );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        feld(links, info: infoLinks),
        const SizedBox(width: Mass.abstand16),
        feld(rechts, info: infoRechts),
      ],
    );
  }
}

/// Die [teile] untereinander, je 20 Abstand; vor einer Reihe mit Infozeichen zählt
/// dessen Überstand mit. [oben] ist der Abstand über dem ersten.
List<Widget> _untereinander(List<Widget> teile, {double oben = 0}) => [
      for (final (i, teil) in teile.indexed) ...[
        SizedBox(
          height: max(
            0,
            (i == 0 ? oben : Mass.abstand20) -
                (teil is _Reihe && teil.ragt ? DatumFeld.infoUeberstand : 0),
          ),
        ),
        teil,
      ],
    ];

/// Im Dialog stehen alle Bezeichnungen über ihrem Feld, auch über einem leeren: Dort
/// steht dann der Platzhalter.
class _BezeichnungOben extends StatelessWidget {
  const _BezeichnungOben({required this.kinder});

  final List<Widget> kinder;

  @override
  Widget build(BuildContext context) {
    final thema = Theme.of(context);
    return Theme(
      data: thema.copyWith(
        inputDecorationTheme: thema.inputDecorationTheme
            .copyWith(floatingLabelBehavior: FloatingLabelBehavior.always),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: kinder,
      ),
    );
  }
}

/// Eine Rückfrage, 480 breit; ihr Inhalt rollt, wenn das Fenster zu niedrig ist. Passen
/// die Knöpfe nicht nebeneinander, etwa bei großer Schrift, stehen sie untereinander.
class _Rueckfrage extends StatelessWidget {
  const _Rueckfrage({required this.titel, required this.kinder, required this.knoepfe});

  final String titel;
  final List<Widget> kinder;
  final List<Widget> knoepfe;

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        constraints: const BoxConstraints(maxWidth: rueckfrageTextbreite + 2 * Mass.abstand24),
        actionsOverflowButtonSpacing: Mass.abstand8,
        title: Text(titel),
        content: SizedBox(
          width: rueckfrageTextbreite,
          child: DefaultTextStyle.merge(
            style: const TextStyle(color: AppFarben.textPrimaer),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: kinder,
            ),
          ),
        ),
        actions: knoepfe,
      );
}

/// Ob ein Jahr nicht stimmen kann: vor 1950 oder mehr als zwei Jahre nach dem
/// [stichtag].
String? _jahrPruefen(DateTime tag, DateTime stichtag) =>
    tag.year < 1950 || nurDatum(tag).isAfter(edate(nurDatum(stichtag), 24))
        ? 'Bitte das Jahr prüfen'
        : null;

const _vorDemBeginn = 'Liegt vor dem Beginn';

// ---- Neue Abrechnung ----

/// Was angelegt wurde, und wo seine Eckdaten aufgehen.
class _Angelegt {
  const _Angelegt({required this.id, required this.name, this.wohnungId, this.stelle});

  factory _Angelegt.berichtigung(int id, Nebenkostenuebersicht ursprung) {
    final e = ursprung.ergebnis.eckdaten;
    return _Angelegt(
      id: id,
      name: '${abrechnungstitel(e)} (berichtigt)',
      wohnungId: ursprung.zeile?.objektId,
      stelle: e.istHausgeld ? Eckdatenstelle.beschluss : null,
    );
  }

  final int id;
  final String name;
  final int? wohnungId;
  final Eckdatenstelle? stelle;
}

/// Wie es weitergeht, wenn es für den Zeitraum schon eine Abrechnung gibt.
enum _Weg { pruefen, trotzdem, berichtigen }

class _NeueAbrechnungDialog extends ConsumerStatefulWidget {
  const _NeueAbrechnungDialog({required this.vorgabe, required this.wahl});

  final _Vorgabe vorgabe;
  final Wohnungswahl wahl;

  @override
  ConsumerState<_NeueAbrechnungDialog> createState() => _NeueAbrechnungDialogState();
}

class _NeueAbrechnungDialogState extends ConsumerState<_NeueAbrechnungDialog> {
  final _formular = GlobalKey<FormState>();
  final _kaestchen = GlobalKey();
  final _bandstelle = GlobalKey();

  late int? _wohnungId = widget.vorgabe.wohnungId ?? widget.wahl.vorgabeId;
  late Abrechnungsart _art;
  final _von = TextEditingController();
  final _bis = TextEditingController();
  late var _letzteTage = ('', '');

  /// Die Tage hat der Nutzer eingetragen; kein Vorschlag ersetzt sie mehr.
  late bool _tageSelbst = widget.vorgabe.tageSelbst;

  late bool _berichtigt = widget.vorgabe.berichtigt != null;
  late int? _welche = widget.vorgabe.berichtigt;

  /// Was der Nutzer selbst gewählt hat; sonst gilt die Vorgabe.
  Kostenartenwahl? _kostenartenwahl;

  /// Die Abrechnungen, die es für diesen Zeitraum schon gibt.
  List<Nebenkostenuebersicht> _treffer = const [];
  _Weg _weg = _Weg.pruefen;
  String? _fehler;

  @override
  void initState() {
    super.initState();
    final vorgabe = widget.vorgabe;
    _art = _artVorgabe(vorgabe.art);
    if (vorgabe.von != null || vorgabe.bis != null || vorgabe.tageSelbst) {
      _setzeTage(vorgabe.von, vorgabe.bis);
    } else {
      _schlageVor();
    }
    for (final c in [_von, _bis]) {
      c.addListener(_tagGeaendert);
    }
  }

  @override
  void dispose() {
    _von.dispose();
    _bis.dispose();
    super.dispose();
  }

  // ---- Lesen ----

  Abrechnungsliste get _liste => _lesbar(ref.read(nebenkostenuebersichtProvider));

  Wohnung? get _wohnung =>
      widget.wahl.alle.where((w) => w.id == _wohnungId).firstOrNull;

  Wohnform get _nutzung => _wohnung?.nutzung ?? Wohnform.miete;

  /// Die zählenden Abrechnungen der Wohnung, die spätesten zuerst.
  List<Nebenkostenuebersicht> get _derWohnung => [
        for (final a in _liste.zaehlende)
          if (a.zeile != null && a.zeile!.objektId == _wohnungId) a,
      ]..sort((a, b) {
          final endeA = a.zeile!.bis;
          final endeB = b.zeile!.bis;
          if (endeA == null || endeB == null) {
            return endeA == endeB ? b.id.compareTo(a.id) : (endeA == null ? 1 : -1);
          }
          final ende = endeB.compareTo(endeA);
          return ende != 0 ? ende : b.id.compareTo(a.id);
        });

  /// Die Abrechnung, von der die neue übernimmt.
  Nebenkostenuebersicht? get _vorlage => _derWohnung
      .where((a) => a.ergebnis.eckdaten.wirksameArt == _art)
      .firstOrNull;

  /// Was sich berichtigen lässt.
  List<Nebenkostenuebersicht> get _berichtigbare => [
        for (final a in _derWohnung)
          if (a.zeile!.von != null && a.zeile!.bis != null) a,
      ];

  Abrechnungsart _artVorgabe(Abrechnungsart? gewuenscht) {
    final arten = Abrechnungsart.fuer(_nutzung);
    if (gewuenscht != null && arten.contains(gewuenscht)) return gewuenscht;
    final letzte = _derWohnung.firstOrNull?.ergebnis.eckdaten.wirksameArt;
    return arten.contains(letzte) ? letzte! : arten.first;
  }

  ({DateTime von, DateTime bis, bool nachLetzter}) get _vorschlag {
    if (_vorlage?.zeile?.bis case final ende?) {
      final (:von, :bis) = folgezeitraum(ende);
      return (von: von, bis: bis, nachLetzter: true);
    }
    final (:von, :bis) = ersterVorschlag(
      stichtag: ref.read(stichtagProvider),
      eingezogenAm: _wohnung?.eingezogenAm,
    );
    return (von: von, bis: bis, nachLetzter: false);
  }

  void _setzeTage(DateTime? von, DateTime? bis) {
    final vonText = von == null ? '' : datumText(von);
    final bisText = bis == null ? '' : datumText(bis);
    // Jedes Feld meldet sich einzeln; keine der Meldungen ist eine Eingabe.
    _letzteTage = (vonText, _bis.text);
    _von.text = vonText;
    _letzteTage = (vonText, bisText);
    _bis.text = bisText;
  }

  void _schlageVor() {
    final (:von, :bis, nachLetzter: _) = _vorschlag;
    _setzeTage(von, bis);
  }

  void _tagGeaendert() {
    final tage = (_von.text, _bis.text);
    // Auch eine verschobene Schreibmarke meldet sich hier.
    if (tage == _letzteTage) return;
    setState(() {
      _letzteTage = tage;
      _tageSelbst = true;
      _treffer = const [];
    });
  }

  DateTime? get _tagVon => datumAusFeld(ref, _von.text);
  DateTime? get _tagBis => datumAusFeld(ref, _bis.text);

  void _waehleWohnung(int id) => setState(() {
        _wohnungId = id;
        _art = _artVorgabe(null);
        _nachWechsel();
        final berichtigbare = _berichtigbare;
        if (berichtigbare.isEmpty) _berichtigt = false;
        _welche = berichtigbare.firstOrNull?.id;
      });

  void _waehleArt(Abrechnungsart art) => setState(() {
        _art = art;
        _nachWechsel();
      });

  void _nachWechsel() {
    _treffer = const [];
    if (!_tageSelbst) _schlageVor();
  }

  Kostenartenwahl get _kostenarten {
    final mitVorlage = _vorlage?.positionen.isNotEmpty ?? false;
    final gewaehlt = _kostenartenwahl;
    if (gewaehlt != null && (mitVorlage || gewaehlt != Kostenartenwahl.vonDerLetzten)) {
      return gewaehlt;
    }
    return mitVorlage ? Kostenartenwahl.vonDerLetzten : Kostenartenwahl.uebliche;
  }

  bool _gleicheTage(Nebenkostenuebersicht a, DateTime von, DateTime bis) =>
      nurDatum(a.zeile!.von!) == von && nurDatum(a.zeile!.bis!) == bis;

  /// Was dieselben Kosten betrifft: „zusammen“ und „getrennt“ schließen einander
  /// ein, Betriebs- und Heizkosten nebeneinander nicht.
  bool _gleicheKosten(Nebenkostenuebersicht a) =>
      a.ergebnis.eckdaten.wirksameArt.erfuellt(_art) ||
      _art.erfuellt(a.ergebnis.eckdaten.wirksameArt);

  /// Die leisen Zeilen unter dem Zeitraum.
  List<String> _hinweise() {
    final von = _tagVon;
    final bis = _tagBis;
    final vorschlag = _vorschlag;
    final wieVorgeschlagen = !_tageSelbst && von == vorschlag.von && bis == vorschlag.bis;
    final erwartet = ref.watch(erwarteteAbrechnungenProvider).value ?? const [];
    final angenommen = erwartet.any(
      (e) =>
          e.angenommen &&
          e.wohnungId == _wohnungId &&
          e.art == _art &&
          e.von == von &&
          e.bis == bis,
    );
    return [
      if (wieVorgeschlagen && vorschlag.nachLetzter)
        'Vorgeschlagen ist die Zeit nach der letzten Abrechnung.'
      else if (wieVorgeschlagen || !_tageSelbst && angenommen)
        'Zeitraum angenommen – trag die Tage aus der Abrechnung ein.',
      if (von != null && bis != null && !bis.isBefore(von)) ...[
        if (zeitraumZuLang(Eckdaten(wohnform: _nutzung, von: von, bis: bis))) textZeitraumZuLang,
        for (final a in _berichtigbare)
          if (_gleicheKosten(a) &&
              !_gleicheTage(a, von, bis) &&
              !a.zeile!.bis!.isBefore(von) &&
              !a.zeile!.von!.isAfter(bis))
            'Überschneidet sich mit ${zeitraumText(a.zeile!.von, a.zeile!.bis)}.',
      ],
    ];
  }

  // ---- Schreiben ----

  void _fehlerZeigen(String text) {
    setState(() => _fehler = text);
    postenfehlerInsBild(_bandstelle);
  }

  /// Nimmt das Band weg und löst danach „Anlegen“ aus – über dieselbe Sperre wie der
  /// Knopf, damit ein Doppelklick nie zwei anlegt.
  void _weiterMit(_Weg weg) {
    // Das Band verschwindet erst mit dem nächsten Bild; ein zweiter Klick davor träfe
    // schon keine Abrechnung mehr.
    if (_treffer.isEmpty) return;
    setState(() {
      _weg = weg;
      _bandweg = _treffer;
      _treffer = const [];
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final formular = _formular.currentContext;
      if (formular != null) Dialograhmen.speichernAusloesen(formular);
    });
  }

  /// Die Treffer, zu denen der Nutzer sich am Band entschieden hat.
  List<Nebenkostenuebersicht> _bandweg = const [];

  Future<void> _anlegen() async {
    final weg = _weg;
    _weg = _Weg.pruefen;
    if (_fehler != null) setState(() => _fehler = null);
    if (!formularGueltig(_formular)) return;
    final repo = ref.read(nebenkostenRepositoryProvider);
    try {
      await _abgeglichen(ProviderScope.containerOf(context, listen: false));
      if (!mounted) return;
      final _Angelegt angelegt;
      if (_berichtigt || weg == _Weg.berichtigen) {
        final id = _berichtigt ? _welche! : _bandweg.single.id;
        final ursprung = _liste.mit(id);
        if (ursprung == null) throw const AbrechnungFehlt();
        angelegt = _Angelegt.berichtigung(await repo.legeBerichtigungAn(id), ursprung);
      } else {
        final von = _tagVon!;
        final bis = _tagBis!;
        final treffer = [
          for (final a in _berichtigbare)
            if (_gleicheTage(a, von, bis) && _gleicheKosten(a)) a,
        ];
        if (treffer.isNotEmpty && weg == _Weg.pruefen) {
          setState(() => _treffer = treffer);
          postenfehlerInsBild(_bandstelle);
          return;
        }
        final neu = await _neue((von: von, bis: bis), repo);
        if (neu == null) return;
        angelegt = neu;
      }
      if (mounted) schliesseDialog(context, angelegt);
    } on NummerVergeben catch (fehler) {
      if (mounted) _fehlerZeigen('$fehler');
    } on SchonBerichtigt catch (fehler) {
      if (mounted) _fehlerZeigen('$fehler');
    } on _BelegeUnlesbar catch (fehler) {
      if (mounted) _fehlerZeigen('$fehler');
    } catch (fehler) {
      if (mounted) _fehlerZeigen(nichtGespeichert(fehler));
    }
  }

  /// Fragt nach vorhandenen Steuerbelegen und schreibt; `null` nach „Zurück“.
  Future<_Angelegt?> _neue(Tagesspanne zeitraum, NebenkostenRepository repo) async {
    final Belegfund? fund;
    try {
      fund = await repo.sucheBelege(zeitraum);
    } catch (fehler) {
      throw _BelegeUnlesbar(fehler);
    }
    int? alteNummer;
    if (fund != null) {
      if (!mounted) return null;
      final dazu = await showDialog<bool>(
        context: context,
        builder: (_) => _Belegfrage(fund: fund!),
      );
      if (dazu == null || !mounted) return null;
      if (dazu) alteNummer = fund.nummer;
    }
    final kostenarten = _kostenarten;
    final id = await repo.legeAbrechnungAn(
      wohnungId: _wohnungId,
      art: _art,
      zeitraum: zeitraum,
      kostenarten: kostenarten,
      alteNummer: alteNummer,
      am: ref.read(stichtagProvider),
    );
    return _Angelegt(
      id: id,
      name: '${_art.kurz} ${zeitraum.bis.year}',
      wohnungId: _wohnungId,
      stelle: kostenarten == Kostenartenwahl.keine
          ? Eckdatenstelle.ergebnis
          : _art == Abrechnungsart.hausgeld
              ? Eckdatenstelle.beschluss
              : null,
    );
  }

  // ---- Aussehen ----

  Widget _band() {
    final namen = [for (final a in _treffer) a.name];
    final eine = _treffer.length == 1;
    final selbeArt = eine && _treffer.single.ergebnis.eckdaten.wirksameArt == _art;
    return Container(
      padding: const EdgeInsets.fromLTRB(Mass.abstand16, Mass.abstand12, Mass.abstand16, 12),
      decoration: BoxDecoration(
        color: StatusTyp.info.hintergrund,
        borderRadius: BorderRadius.circular(Mass.radiusKarte),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 8,
            height: 8,
            margin: const EdgeInsets.only(top: 6),
            decoration: BoxDecoration(color: StatusTyp.info.farbe, shape: BoxShape.circle),
          ),
          const SizedBox(width: Mass.abstand12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Für diesen Zeitraum gibt es schon '
                  '${eine ? 'eine Abrechnung' : 'Abrechnungen'}: ${namen.join(', ')}.',
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(color: AppFarben.textPrimaer),
                ),
                const SizedBox(height: Mass.abstand8),
                Wrap(
                  spacing: Mass.abstand8,
                  runSpacing: Mass.abstand8,
                  children: [
                    if (selbeArt)
                      TextButton(
                        onPressed: () => _weiterMit(_Weg.berichtigen),
                        child: const Text('Als Berichtigung anlegen'),
                      ),
                    TextButton(
                      onPressed: () => _weiterMit(_Weg.trotzdem),
                      child: const Text('Trotzdem anlegen'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _artwahl(BuildContext context) {
    final arten = Abrechnungsart.fuer(_nutzung);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Ueberschrift(
          'Was für eine Abrechnung?',
          info: _nutzung == Wohnform.miete ? textArtZusammen : null,
        ),
        const SizedBox(height: Mass.abstand8),
        if (arten.length == 1)
          Text(
            arten.single.bezeichnung,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
          )
        else
          RadioGroup<Abrechnungsart>(
            groupValue: _art,
            onChanged: (art) => _waehleArt(art!),
            child: Column(
              children: [
                for (final art in arten)
                  _Auswahlpunkt(
                    wert: art,
                    titel: art.bezeichnung,
                    onTap: () => _waehleArt(art),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _zeitraum(BuildContext context) {
    final stichtag = ref.watch(stichtagProvider);
    final klein = Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Reihe(
          DatumFeld(
            controller: _von,
            bezeichnung: 'Zeitraum von',
            kalenderStart: stichtag,
            pflicht: true,
            pruefen: (tag) => _jahrPruefen(tag, stichtag),
          ),
          DatumFeld(
            controller: _bis,
            bezeichnung: 'Zeitraum bis',
            kalenderStart: _tagVon ?? stichtag,
            pflicht: true,
            pruefen: (tag) {
              final von = _tagVon;
              return _jahrPruefen(tag, stichtag) ??
                  (von != null && tag.isBefore(von) ? _vorDemBeginn : null);
            },
          ),
        ),
        for (final hinweis in _hinweise()) ...[
          const SizedBox(height: Mass.abstand8),
          Text(hinweis, style: klein),
        ],
      ],
    );
  }

  Widget _kostenartenwahlfelder() {
    final vorlage = _vorlage;
    final anzahl = vorlage?.positionen.length ?? 0;
    void waehle(Kostenartenwahl wahl) => setState(() => _kostenartenwahl = wahl);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Ueberschrift('Kostenarten'),
        const SizedBox(height: Mass.abstand8),
        RadioGroup<Kostenartenwahl>(
          groupValue: _kostenarten,
          onChanged: (wahl) => waehle(wahl!),
          child: Column(
            children: [
              for (final (wahl, titel, hilfe) in [
                if (anzahl > 0)
                  (
                    Kostenartenwahl.vonDerLetzten,
                    'von der letzten übernehmen',
                    [
                      '$anzahl ${anzahl == 1 ? 'Kostenart' : 'Kostenarten'}',
                      if (vorlage!.jahr case final jahr?) ' aus $jahr',
                      ', ohne Beträge',
                    ].join(),
                  ),
                (
                  Kostenartenwahl.uebliche,
                  'übliche',
                  'Die üblichen Kostenarten als Liste zum Ausfüllen',
                ),
                (
                  Kostenartenwahl.keine,
                  'keine – nur das Ergebnis',
                  'Für ältere Abrechnungen: Zeitraum, Vorauszahlungen und Ergebnis genügen',
                ),
              ])
                _Auswahlpunkt(
                  wert: wahl,
                  titel: titel,
                  hilfe: hilfe,
                  onTap: () => waehle(wahl),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _wohnungsfeld() {
    final wahl = widget.wahl;
    final geordnet = [...wahl.laufende, ...wahl.alle.where((w) => w.istBeendet)];
    return DropdownButtonFormField<int>(
      isExpanded: true,
      icon: _pfeil,
      initialValue: _wohnungId,
      decoration: const InputDecoration(labelText: 'Für'),
      items: [
        for (final w in geordnet)
          DropdownMenuItem(
            value: w.id,
            child: _Eintrag('${w.name}${w.istBeendet ? ' (beendet)' : ''}'),
          ),
      ],
      onChanged: (id) {
        if (id != null) _waehleWohnung(id);
      },
    );
  }

  Widget _berichtigungsfeld(List<Nebenkostenuebersicht> berichtigbare) =>
      DropdownButtonFormField<int>(
        key: ValueKey(_wohnungId),
        isExpanded: true,
        icon: _pfeil,
        initialValue: berichtigbare.any((a) => a.id == _welche) ? _welche : null,
        decoration: const InputDecoration(labelText: 'Welche?'),
        items: [
          for (final a in berichtigbare)
            DropdownMenuItem(
              value: a.id,
              child: _Eintrag('${a.name} · ${zeitraumText(a.zeile!.von, a.zeile!.bis)}'),
            ),
        ],
        validator: (id) => id == null ? 'Bitte eine Abrechnung wählen' : null,
        onChanged: (id) => setState(() => _welche = id),
      );

  @override
  Widget build(BuildContext context) {
    // Hält die Abrechnungen frisch, solange der Dialog offen ist.
    ref.watch(nebenkostenuebersichtProvider);
    final berichtigbare = _berichtigbare;
    final kaestchen = berichtigbare.isEmpty && !_berichtigt
        ? null
        : _Kaestchen(
            key: _kaestchen,
            wert: _berichtigt,
            titel: 'Berichtigt eine vorhandene Abrechnung',
            onChanged: (wert) => setState(() {
              _berichtigt = wert;
              _welche ??= berichtigbare.firstOrNull?.id;
              _treffer = const [];
            }),
          );
    return Dialograhmen(
      titel: 'Neue Abrechnung',
      formular: _formular,
      breite: _breite,
      speichernText: _berichtigt ? 'Berichtigung anlegen' : 'Anlegen',
      onSpeichern: _treffer.isEmpty ? _anlegen : null,
      kinder: [
        _BezeichnungOben(
          kinder: _untereinander([
            if (widget.wahl.mehrere) _wohnungsfeld(),
            if (_berichtigt) ...[
              kaestchen!,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _berichtigungsfeld(berichtigbare),
                  const SizedBox(height: Mass.abstand12),
                  Text(
                    'Zeitraum, Vorauszahlungen und Kosten kommen aus dieser Abrechnung. Danach '
                    'trägst du ein, was sich geändert hat. Die ursprüngliche bleibt sichtbar, '
                    'zählt aber nicht mehr mit.',
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: AppFarben.textSekundaer),
                  ),
                ],
              ),
            ] else ...[
              _artwahl(context),
              _zeitraum(context),
              ?kaestchen,
              _kostenartenwahlfelder(),
            ],
          ]),
        ),
        const SizedBox(height: Mass.abstand20),
        if (_treffer.isNotEmpty)
          Padding(
            key: _bandstelle,
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: _band(),
          )
        else if (_fehler case final fehler?)
          _Fehlerband(fehler, key: _bandstelle),
      ],
    );
  }
}

class _BelegeUnlesbar implements Exception {
  const _BelegeUnlesbar(this.fehler);

  final Object fehler;

  @override
  String toString() => 'Die Steuerbelege ließen sich nicht lesen. Angelegt wurde nichts. '
      '(${fehlerKurz(fehler)})';
}

/// Fragt, ob schon vorhandene Steuerbelege zu der neuen Abrechnung gehören; `null`
/// nach „Zurück“ (Figma: „Rückfrage · Steuerbelege gefunden“).
class _Belegfrage extends StatefulWidget {
  const _Belegfrage({required this.fund});

  final Belegfund fund;

  @override
  State<_Belegfrage> createState() => _BelegfrageState();
}

class _BelegfrageState extends State<_Belegfrage> {
  bool _dazu = true;

  @override
  Widget build(BuildContext context) {
    final fund = widget.fund;
    final einer = fund.anzahl == 1;
    void waehle(bool dazu) => setState(() => _dazu = dazu);
    return _Rueckfrage(
      titel: 'Steuerbelege gefunden',
      kinder: [
        Text(
          'Zu diesem Zeitraum gibt es schon '
          '${einer ? '1 Steuerbeleg' : '${fund.anzahl} Steuerbelege'} (${euro(fund.summe)}). '
          '${einer ? 'Gehört er' : 'Gehören sie'} zu dieser Abrechnung?',
        ),
        const SizedBox(height: Mass.abstand12),
        RadioGroup<bool>(
          groupValue: _dazu,
          onChanged: (dazu) => waehle(dazu!),
          child: Column(
            children: [
              _Auswahlpunkt(
                wert: true,
                titel: 'Ja, dazu',
                hilfe: 'Die Abrechnung gilt dann als für die Steuer festgehalten. So zählt nichts '
                    'doppelt.',
                onTap: () => waehle(true),
              ),
              _Auswahlpunkt(
                wert: false,
                titel: 'Nein',
                hilfe: 'Die Belege bleiben, wie sie sind.',
                onTap: () => waehle(false),
              ),
            ],
          ),
        ),
        if (fund.fristAbgehakt) ...[
          const SizedBox(height: Mass.abstand12),
          const Text(_schonAbgehakt),
        ],
      ],
      knoepfe: [
        TextButton(onPressed: () => schliesseDialog(context), child: const Text('Zurück')),
        FilledButton(
          onPressed: () => schliesseDialog(context, _dazu),
          child: const Text('Weiter'),
        ),
      ],
    );
  }
}

// ---- Eckdaten ----

/// Womit der Dialog „Eckdaten“ schließt; `null` nach „Abbrechen“.
sealed class _Eckdatenausgang {
  const _Eckdatenausgang();
}

class _Gespeichert extends _Eckdatenausgang {
  const _Gespeichert({required this.hakenUebernommen});

  final bool hakenUebernommen;
}

/// Die Abrechnung gibt es nicht mehr.
class _Entfernt extends _Eckdatenausgang {
  const _Entfernt(this.meldung);

  final String meldung;
}

/// Die anderen Tage gehören zu einer neuen Abrechnung.
class _AndereAbrechnung extends _Eckdatenausgang {
  const _AndereAbrechnung(this.vorgabe);

  final _Vorgabe vorgabe;
}

/// Ein Datumsfeld mit dem Tag, der beim Öffnen darin stand.
class _Tag {
  _Tag(this.bisher, {Datumsart? art, required VoidCallback neuZeichnen})
      : controller = art == null
            ? TextEditingController(text: _text(bisher))
            : DatumController(text: _text(bisher), art: art) {
    var letzter = controller.text;
    controller.addListener(() {
      if (controller.text == letzter) return;
      letzter = controller.text;
      if (_vonSelbst) return;
      beruehrt = true;
      neuZeichnen();
    });
  }

  final DateTime? bisher;
  final TextEditingController controller;

  /// Ob hier etwas eingetragen wurde, auch derselbe Tag noch einmal. Nur dann gelten
  /// Prüfungen, die ein früher gespeicherter Tag nicht bestehen muss.
  bool beruehrt = false;

  bool _vonSelbst = false;

  /// Setzt [tag], ohne dass das Feld als berührt gilt.
  void setzeVonSelbst(DateTime? tag) {
    _vonSelbst = true;
    controller.text = _text(tag);
    _vonSelbst = false;
  }

  static String _text(DateTime? tag) => tag == null ? '' : datumText(tag);

  bool get leer => controller.text.trim().isEmpty;

  /// Der Tag im Feld; unverändert der gespeicherte.
  DateTime? tag(WidgetRef ref) => switch (controller) {
        TextEditingController(:final text) when text == _text(bisher) => bisher,
        final DatumController c => c.datum(ref),
        final c => datumAusFeld(ref, c.text),
      };

  bool anders(WidgetRef ref) => tag(ref) != bisher;

  bool lesbar(WidgetRef ref) => leer || tag(ref) != null;
}

/// Ein Zahlenfeld, das unverändert genau den gespeicherten Wert liefert und nicht den
/// angezeigten.
class _Zahl {
  _Zahl(
    this.bisher, {
    bool nullLeer = false,
    String Function(double) format = zahlGenau,
    required VoidCallback neuZeichnen,
  }) : _anfang = bisher == null || nullLeer && bisher == 0 ? '' : format(bisher) {
    controller = TextEditingController(text: _anfang)..addListener(neuZeichnen);
  }

  final double? bisher;
  final String _anfang;
  late final TextEditingController controller;

  bool get leer => controller.text.trim().isEmpty;
  bool get geaendert => controller.text != _anfang;
  double? get wert => geaendert ? zahlAusText(controller.text) : bisher;

  /// Ob [wert] gilt, wie er im Feld steht; der gespeicherte tut es immer, auch ein
  /// ungewöhnlicher. Eine [anzahl] darf nicht fehlen.
  bool lesbar({bool anzahl = false}) =>
      !geaendert ||
      (leer ? !anzahl : _zahlfehler(controller.text.trim(), ganzzahl: anzahl) == null);
}

/// Ein Betrag mit zwei Stellen; nur wenn mehr gespeichert sind, mit allen.
String _betrag(double wert) => (wert * 100).roundToDouble() / 100 == wert
    ? zahlText(wert)
    : zahlGenau(wert);

enum _Abschnittsart {
  zeitraum,
  nutzung,
  vorauszahlungen,
  ergebnis,
  anteil,
  einAuszug,
  paragraf35a,
}

/// Was die Abrechnung als Ergebnis nennt.
enum _Ergebniswahl { nachzahlung, guthaben, ausgeglichen, unbekannt }

/// Ein Abschnitt des Dialogs: Kopfzeile mit Titel, zugeklappt einer Zusammenfassung,
/// und Pfeil. Der Inhalt bleibt auch zugeklappt im Baum: Sonst prüfte das Formular
/// seine Felder nicht. [bleibt] steht zugeklappt weiter da.
class _Abschnitt extends StatelessWidget {
  const _Abschnitt({
    required this.art,
    required this.titel,
    required this.zusammenfassung,
    required this.offen,
    required this.onTap,
    required this.teile,
    this.info,
    this.bleibt,
  });

  final _Abschnittsart art;
  final String titel;
  final String zusammenfassung;
  final bool offen;
  final VoidCallback onTap;
  final List<Widget> teile;
  final String? info;
  final Widget? bleibt;

  static const _unten = SizedBox(height: Mass.abstand24);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: offen,
          child: Fokuszeile(
            onTap: onTap,
            child: Row(
              children: [
                Text(
                  titel,
                  style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer),
                ),
                if (info case final info?) Infozeichen(info),
                const SizedBox(width: Mass.abstand16),
                Expanded(
                  child: offen
                      ? const SizedBox.shrink()
                      : Titelhinweis(
                          titel: zusammenfassung,
                          stil: sekundaer,
                          child: Text(
                            zusammenfassung,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: sekundaer,
                          ),
                        ),
                ),
                const SizedBox(width: Mass.abstand12),
                Icon(
                  offen ? Icons.expand_less : Icons.expand_more,
                  size: 20,
                  color: AppFarben.textSekundaer,
                ),
              ],
            ),
          ),
        ),
        ExcludeFocus(
          excluding: !offen,
          child: Offstage(
            offstage: !offen,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [..._untereinander(teile, oben: Mass.abstand20), _unten],
            ),
          ),
        ),
        if (!offen)
          if (bleibt case final bleibt?) ...[
            ..._untereinander([bleibt], oben: Mass.abstand20),
            _unten,
          ],
      ],
    );
  }
}

class _EckdatenDialog extends ConsumerStatefulWidget {
  const _EckdatenDialog({
    required this.umgebung,
    required this.abrechnung,
    required this.name,
    required this.stelle,
    required this.nachAnlegen,
  });

  final _Umgebung umgebung;

  /// Die Abrechnung, wie sie beim Öffnen gespeichert war.
  final Nebenkostenuebersicht abrechnung;

  /// Name der Abrechnung, ab zwei Wohnungen mit der ihren.
  final String name;
  final Eckdatenstelle? stelle;

  /// Eben angelegt: Zeitraum und Größe sind schon da, gebraucht wird der Zugang.
  final bool nachAnlegen;

  @override
  ConsumerState<_EckdatenDialog> createState() => _EckdatenDialogState();
}

class _EckdatenDialogState extends ConsumerState<_EckdatenDialog> {
  final _formular = GlobalKey<FormState>();
  final _bandstelle = GlobalKey();

  /// Wohin der Dialog springt. Der Schlüssel des Zugangs hält auch dessen Feld
  /// zusammen, wenn der Abschnitt darüber auf- oder zuklappt.
  final _zugangsstelle = GlobalKey();
  final _beschlussstelle = GlobalKey();
  final _stellen = {for (final s in Eckdatenstelle.values) s: GlobalKey()};

  Nebenkostenuebersicht get _abrechnung => widget.abrechnung;
  late final Eckdaten _e = _abrechnung.ergebnis.eckdaten;
  late final Wohnung? _wohnung = _abrechnung.wohnung;

  late Wohnform _nutzung = _e.wohnform;

  /// Bleibt auch hinter „Eigenes Haus“ gemerkt: Wer zu „Gemietet“ zurückkehrt, findet
  /// seine Art wieder.
  late Abrechnungsart _mietart = Abrechnungsart.wirksam(_e.art, Wohnform.miete);

  late final _von = _Tag(_e.von, neuZeichnen: _zeitraumGeaendert);
  late final _bis = _Tag(_e.bis, neuZeichnen: _zeitraumGeaendert);
  late final _abrechnungVom = _tagfeld(_e.abrechnungVom, Datumsart.vergangen);
  late final _erhalten = _tagfeld(_e.erhaltenAm, Datumsart.vergangen);
  late final _zahlungsziel = _tagfeld(_e.zahlungsziel, Datumsart.kuenftig);
  late final _beglichen = _tagfeld(_e.beglichenAm, Datumsart.vergangen);
  late final _beschluss = _tagfeld(_e.beschlussAm, Datumsart.vergangen);
  late final _faellig = _tagfeld(_e.faelligLautBeschluss, Datumsart.kuenftig);
  late final _nutzungVon = _tagfeld(_e.nutzungVon);
  late final _nutzungBis = _tagfeld(_e.nutzungBis);

  late final _wohnflaeche = _zahlfeld(_e.wohnflaeche, nullLeer: true);
  late final _wohnflaecheHaus = _zahlfeld(_e.wohnflaecheHaus, nullLeer: true);
  late final _personen = _zahlfeld(_e.personen.toDouble(), format: (n) => '${n.round()}');
  late final _personenHaus =
      _zahlfeld(_e.personenHaus.toDouble(), format: (n) => '${n.round()}');
  late final _einheiten = _zahlfeld(_e.einheiten.toDouble(), format: (n) => '${n.round()}');
  late final _vergleichswert = _zahlfeld(_e.vergleichswert, nullLeer: true, format: _betrag);
  late final _meaEigen = _zahlfeld(_e.meaEigen);
  late final _meaGesamt = _zahlfeld(_e.meaGesamt);

  late bool _alsSumme = _e.vorauszahlungSumme != null;
  late final _monatsbetrag = BetragController(
    wert: _e.vorauszahlungMonat,
    gespeichert: Betragseinheit.monat,
    leerBeiNull: true,
    format: _betrag,
  )..addListener(_neuZeichnen);
  late final _summe = _zahlfeld(_e.vorauszahlungSumme, format: _betrag);
  late final _angerechnet = _zahlfeld(_e.vorauszahlungAngerechnet, format: _betrag);
  late final _ruecklage = _zahlfeld(_e.vorauszahlungRuecklage, format: _betrag);

  late final _Ergebniswahl _wahlBisher = switch (_e.ergebnisLautAbrechnung) {
    null => _Ergebniswahl.unbekannt,
    final betrag when _istNull(betrag) => _Ergebniswahl.ausgeglichen,
    < 0 => _Ergebniswahl.nachzahlung,
    _ => _Ergebniswahl.guthaben,
  };
  late _Ergebniswahl _wahl = _wahlBisher;
  late final _lautAbrechnung = _zahlfeld(
    _wahlBisher == _Ergebniswahl.nachzahlung || _wahlBisher == _Ergebniswahl.guthaben
        ? _e.ergebnisLautAbrechnung?.abs()
        : null,
    format: _betrag,
  );

  late final ({String eigen, String gesamt}) _quotentexte = switch (_e.quote) {
    null => (eigen: '', gesamt: ''),
    final quote => quotenfelder(quote),
  };
  late final _anteilEigen = TextEditingController(text: _quotentexte.eigen)
    ..addListener(_neuZeichnen);
  late final _anteilGesamt = TextEditingController(text: _quotentexte.gesamt)
    ..addListener(_neuZeichnen);
  late bool _mitQuote = _e.mitQuote ?? true;
  late bool _mitAnteil = _e.quote != null || _wohnung?.quote != null;

  late bool _nachMonaten = _e.nachMonaten;

  late final _haushaltsnah = _zahlfeld(_e.getragenHaushaltsnah, format: _betrag);
  late final _handwerker = _zahlfeld(_e.getragenHandwerker, format: _betrag);

  /// Beim eigenen Haus gibt es diese Abschnitte nur, wenn dort schon etwas steht, das
  /// Ergebnis auch ohne Kostenarten; geprüft wird das beim Öffnen und beim Wechsel der
  /// Nutzung, damit keiner beim Tippen verschwindet.
  late bool _mitVorauszahlungen = _hatVorauszahlungen;
  late bool _mitErgebnis = _brauchtErgebnis || widget.stelle == Eckdatenstelle.ergebnis;

  late final Set<_Abschnittsart> _offen = {
    if (!widget.nachAnlegen) ...[_Abschnittsart.zeitraum, _Abschnittsart.nutzung],
    _Abschnittsart.vorauszahlungen,
    _Abschnittsart.ergebnis,
    if (_e.quote != null) _Abschnittsart.anteil,
    if (_e.nutzungVon != null || _e.nutzungBis != null) _Abschnittsart.einAuszug,
    if (_e.getragenHaushaltsnah != null || _e.getragenHandwerker != null)
      _Abschnittsart.paragraf35a,
  };

  /// Ob das Feld für den Tag der Zahlung schon beim Öffnen zu sehen war.
  late final bool _beglichenVonAnfang;

  /// Ob dieses Feld „Gutgeschrieben am“ heißt.
  bool _gutschrift = false;

  /// Beim ersten Zeitraum kommen Einzug und letzter Tag der Wohnung von selbst in die
  /// leeren Felder der Nutzung, wie bei einer neuen Abrechnung.
  late final bool _ohneZeitraum = (_e.von == null || _e.bis == null) &&
      _e.nutzungVon == null &&
      _e.nutzungBis == null;

  /// Ob der Abschnitt dazu nur offen ist, weil dabei ein Tag gesetzt wurde. Fällt der
  /// wieder heraus, klappt der Abschnitt auch wieder zu: Beim Tippen ist schon „31.12“
  /// ein lesbarer Tag, aber der des laufenden Jahres.
  bool _nutzungVonSelbstOffen = false;

  /// Wer den Abschnitt mit gesetzten Tagen zuklappt, will ihn zu haben.
  bool _nutzungZugeklappt = false;

  /// Ob die Tage der Nutzung noch dem Zeitraum folgen: bis der Nutzer einen anfasst.
  bool get _nutzungFolgt =>
      _ohneZeitraum && !_nutzungVon.beruehrt && !_nutzungBis.beruehrt;

  String? _fehler;

  _Tag _tagfeld(DateTime? tag, [Datumsart? art]) =>
      _Tag(tag, art: art, neuZeichnen: _neuZeichnen);

  _Zahl _zahlfeld(
    double? wert, {
    bool nullLeer = false,
    String Function(double) format = zahlGenau,
  }) =>
      _Zahl(wert, nullLeer: nullLeer, format: format, neuZeichnen: _neuZeichnen);

  void _neuZeichnen() {
    if (mounted) setState(() {});
  }

  void _zeitraumGeaendert() {
    if (_nutzungFolgt) {
      final von = _von.tag(ref);
      final bis = _bis.tag(ref);
      final einzug = tagImZeitraum(_wohnung?.eingezogenAm, von: von, bis: bis);
      final letzter = tagImZeitraum(_wohnung?.beendetAm, von: von, bis: bis);
      _nutzungVon.setzeVonSelbst(einzug);
      _nutzungBis.setzeVonSelbst(letzter);
      if (einzug != null || letzter != null) {
        if (!_nutzungZugeklappt && _offen.add(_Abschnittsart.einAuszug)) {
          _nutzungVonSelbstOffen = true;
        }
      } else if (_nutzungVonSelbstOffen && _nachMonaten == _e.nachMonaten) {
        _nutzungVonSelbstOffen = false;
        _offen.remove(_Abschnittsart.einAuszug);
      }
    }
    _neuZeichnen();
  }

  static bool _istNull(double betrag) => istGueltigerBetrag(betrag) && centVon(betrag) == 0;

  @override
  void initState() {
    super.initState();
    _beglichenVonAnfang = _e.beglichenAm != null || (_vorzeichen ?? 0) != 0;
    WidgetsBinding.instance.addPostFrameCallback((_) => _springe());
  }

  @override
  void dispose() {
    for (final c in [
      for (final t in [
        _von, _bis, _abrechnungVom, _erhalten, _zahlungsziel, _beglichen, _beschluss, _faellig,
        _nutzungVon, _nutzungBis,
      ])
        t.controller,
      for (final z in [
        _wohnflaeche, _wohnflaecheHaus, _personen, _personenHaus, _einheiten, _vergleichswert,
        _meaEigen, _meaGesamt, _summe, _angerechnet, _ruecklage, _lautAbrechnung, _haushaltsnah,
        _handwerker,
      ])
        z.controller,
      _monatsbetrag, _anteilEigen, _anteilGesamt,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  // ---- Springen ----

  /// Öffnet den Abschnitt zu [Eckdatenstelle] und setzt den Fokus in sein Feld.
  void _springe() {
    if (!mounted) return;
    final stelle = widget.stelle;
    if (stelle == null && !widget.nachAnlegen) return;
    final abschnitt = switch (stelle) {
      Eckdatenstelle.zeitraum => _Abschnittsart.zeitraum,
      // Direkt nach dem Anlegen steht das Feld auch zugeklappt da.
      Eckdatenstelle.beschluss => widget.nachAnlegen ? null : _Abschnittsart.zeitraum,
      Eckdatenstelle.nutzung || Eckdatenstelle.verteilung => _Abschnittsart.nutzung,
      Eckdatenstelle.vorauszahlungen ||
      Eckdatenstelle.ruecklage =>
        _Abschnittsart.vorauszahlungen,
      Eckdatenstelle.ergebnis => _Abschnittsart.ergebnis,
      Eckdatenstelle.aufteilung => _Abschnittsart.einAuszug,
      Eckdatenstelle.getragen35a => _Abschnittsart.paragraf35a,
      null => null,
    };
    if (abschnitt != null && !_offen.contains(abschnitt)) {
      setState(() => _offen.add(abschnitt));
      WidgetsBinding.instance.addPostFrameCallback((_) => _fokussiere(stelle));
    } else {
      _fokussiere(stelle);
    }
  }

  void _fokussiere(Eckdatenstelle? stelle) {
    if (!mounted) return;
    final schluessel = switch (stelle) {
      null => _zugangsstelle,
      Eckdatenstelle.beschluss => _beschlussstelle,
      final s => _stellen[s]!,
    };
    // Gibt es die Stelle bei dieser Nutzung nicht, genügt der offene Abschnitt.
    final ziel = schluessel.currentContext;
    if (ziel == null) return;
    _ersterFokus(ziel)?.requestFocus();
    if (!_imBild(ziel)) Scrollable.ensureVisible(ziel, alignment: 0.2);
  }

  /// Was ohnehin ganz zu sehen ist, rollt nicht: Der Titel bliebe sonst angeschnitten.
  bool _imBild(BuildContext ziel) {
    Rect lage(BuildContext context) {
      final kasten = context.findRenderObject()! as RenderBox;
      return kasten.localToGlobal(Offset.zero) & kasten.size;
    }

    final bild = lage(Scrollable.of(ziel).context);
    final feld = lage(ziel);
    return feld.top >= bild.top && feld.bottom <= bild.bottom;
  }

  /// Der erste Fokus unter [context]: der eines Felds oder eines Knopfs.
  FocusNode? _ersterFokus(BuildContext context) {
    final aussen = Focus.maybeOf(context, createDependency: false);
    FocusNode? gefunden;
    void suche(Element element) {
      if (gefunden != null) return;
      final knoten = Focus.maybeOf(element, createDependency: false);
      if (knoten != null && knoten != aussen && knoten.canRequestFocus && !knoten.skipTraversal) {
        gefunden = knoten;
        return;
      }
      element.visitChildElements(suche);
    }

    context.visitChildElements(suche);
    return gefunden;
  }

  // ---- Rechnen ----

  bool get _miete => _nutzung == Wohnform.miete;
  bool get _hausgeld => _nutzung == Wohnform.eigentumswohnung;

  Abrechnungsart get _art =>
      _miete ? _mietart : Abrechnungsart.wirksam(null, _nutzung);

  bool get _hatVorauszahlungen =>
      _e.vorauszahlungMonat != 0 ||
      _e.vorauszahlungSumme != null ||
      _e.vorauszahlungAngerechnet != null ||
      !_monatsbetragLeer ||
      !_summe.leer ||
      !_angerechnet.leer;

  bool get _monatsbetragLeer => _monatsbetrag.text.trim().isEmpty;

  bool get _hatErgebnis =>
      _e.ergebnisLautAbrechnung != null || _wahl != _Ergebniswahl.unbekannt;

  /// Ohne Kostenarten gibt es nur das Ergebnis laut Abrechnung; fehlte der Abschnitt
  /// dann, ließe es sich nirgends mehr eintragen.
  bool get _brauchtErgebnis => _hatErgebnis || _abrechnung.positionen.isEmpty;

  bool get _zeigtVorauszahlungen => _nutzung != Wohnform.eigenheim || _mitVorauszahlungen;
  bool get _zeigtErgebnis => _nutzung != Wohnform.eigenheim || _mitErgebnis;

  bool get _zeigtMiteigentumsanteile =>
      _hausgeld ||
      _abrechnung.ergebnis.positionen
          .any((p) => p.position.schluessel == Umlageschluessel.miteigentumsanteile);

  /// Die Monate zu den Tagen, die gerade in den Feldern stehen.
  double get _monate => vorauszahlungsmonate(
        von: _von.tag(ref),
        bis: _bis.tag(ref),
        nutzungVon: _nutzungVon.tag(ref),
        nutzungBis: _nutzungBis.tag(ref),
      );

  /// Der Monatsbetrag, mit dem gerechnet wird. Beim Hausgeld zeigt und prüft ihn kein
  /// Feld; war die letzte Eingabe unbrauchbar, gilt dort der gespeicherte.
  double get _proMonat => _hausgeld && !_monatsbetragLesbar
      ? _e.vorauszahlungMonat
      : Betragsfeld.wert(_monatsbetrag) ?? 0;

  bool get _monatsbetragLesbar {
    final wert = Betragsfeld.wert(_monatsbetrag);
    return _monatsbetragLeer ||
        wert == _e.vorauszahlungMonat ||
        wert != null && wert >= 0 && !zahlZuGross(zahlText(wert * 12));
  }

  /// Was vereinbart oder beschlossen ist; `null`, solange es sich nicht sagen lässt.
  double? get _vereinbart {
    if (_hausgeld ? !_summe.leer : _alsSumme) return _summe.wert;
    final summe = _proMonat * _monate;
    return summe > 0 ? summe : null;
  }

  /// „12 Monate × 160,00 €“
  String get _monatsrechnung {
    final monate = zahlKurz(_monate);
    return '$monate ${monate == '1' ? 'Monat' : 'Monate'} × ${euro(_proMonat)}';
  }

  bool get _anteilUnveraendert =>
      _anteilEigen.text == _quotentexte.eigen && _anteilGesamt.text == _quotentexte.gesamt;

  double? get _quote => _anteilUnveraendert
      ? _e.quote
      : quoteAus(zahlAusText(_anteilEigen.text), zahlAusText(_anteilGesamt.text));

  double? get _wirksameQuote => _miete || !_mitQuote ? null : geltendeQuote(_quote);

  /// Ob jedes Feld lesbar ist, aus dem die Kosten entstehen.
  bool get _kostenLesbar {
    final paarFehlt = (_meaEigen.geaendert || _meaGesamt.geaendert) &&
        _meaEigen.leer != _meaGesamt.leer;
    final anteilLeer = _anteilEigen.text.trim().isEmpty && _anteilGesamt.text.trim().isEmpty;
    return [
          for (final (feld, bisher) in [(_von, _e.von), (_bis, _e.bis)])
            feld.lesbar(ref) && (bisher == null || !feld.leer),
          for (final feld in [_nutzungVon, _nutzungBis]) feld.lesbar(ref),
          for (final feld in [_wohnflaeche, _wohnflaecheHaus]) feld.lesbar(),
          for (final feld in [_personen, _personenHaus, _einheiten]) feld.lesbar(anzahl: true),
        ].every((lesbar) => lesbar) &&
        (!_zeigtMiteigentumsanteile ||
            _meaEigen.lesbar() && _meaGesamt.lesbar() && !paarFehlt) &&
        (_miete ||
            !_mitAnteil ||
            !_mitQuote ||
            _anteilUnveraendert ||
            anteilLeer ||
            _quote != null);
  }

  /// Ebenso für die Vorauszahlungen.
  bool get _vorauszahlungenLesbar =>
      !_zeigtVorauszahlungen ||
      _angerechnet.lesbar() &&
          (_hausgeld
              ? _summe.lesbar() && _ruecklage.lesbar()
              : _alsSumme
                  ? _summe.lesbar() && !_summe.leer
                  : _monatsbetragLesbar);

  /// Die Abrechnung, wie sie nach dem Speichern der Felder gerechnet wird; `null`,
  /// solange sich die Kosten daraus nicht rechnen lassen.
  Nebenkostenergebnis? _ausFeldern() {
    if (!_kostenLesbar) return null;
    final zeile = _abrechnung.zeile ??
        // Kostenarten ohne Eckdaten rechnen mit den Vorgaben.
        NebenkosteneckdatenZeile(
          id: _abrechnung.id,
          wohnform: _e.wohnform.bezeichnung,
          wohnflaeche: _e.wohnflaeche,
          wohnflaecheHaus: _e.wohnflaecheHaus,
          personen: _e.personen,
          personenHaus: _e.personenHaus,
          einheiten: _e.einheiten,
          vorauszahlungMonat: _e.vorauszahlungMonat,
          vergleichswert: _e.vergleichswert,
        );
    final stand = berechneAbrechnungen([
      (
        id: _abrechnung.id,
        wohnungId: null,
        berichtigtId: null,
        eckdaten: eckdatenAus(zeile.copyWithCompanion(_rechendaten())),
        positionen: [for (final p in _abrechnung.ergebnis.positionen) p.position],
        // Die Ermäßigung zeigt der Dialog nicht.
        saetze: (
          jahr: ref.read(stichtagProvider).year,
          haushaltsnah: null,
          handwerker: null,
          vorlaeufig: const {},
        ),
      ),
    ]).single;
    return stand is Nebenkostenabrechnung ? stand.ergebnis : null;
  }

  /// Das Vorzeichen des Ergebnisses: was die Abrechnung nennt, sonst das aus den
  /// Feldern nachgerechnete; `null`, wenn keins bekannt ist.
  double? get _vorzeichen {
    if (!_zeigtErgebnis) return null;
    return switch (_wahl) {
      _Ergebniswahl.nachzahlung => -1,
      _Ergebniswahl.guthaben => 1,
      _Ergebniswahl.ausgeglichen => 0,
      _Ergebniswahl.unbekannt when !_vorauszahlungenLesbar => null,
      _Ergebniswahl.unbekannt => switch (_ausFeldern()?.ergebnisAbrechnung) {
          final betrag? when _istNull(betrag) => 0,
          final betrag => betrag,
        },
    };
  }

  /// Solange sich das Ergebnis beim Tippen nicht rechnen lässt, bleibt die Beschriftung,
  /// wie sie war.
  void _merkeGutschrift() {
    final unlesbar = _zeigtErgebnis &&
        _wahl == _Ergebniswahl.unbekannt &&
        !(_kostenLesbar && _vorauszahlungenLesbar);
    if (!unlesbar) _gutschrift = (_vorzeichen ?? 0) > 0;
  }

  /// Ein Tag im Feld bleibt zu sehen und wird gespeichert, auch wenn sich das
  /// Vorzeichen mit einer anderen Eingabe ändert.
  bool get _zeigtBeglichen =>
      _e.beglichenAm != null ||
      !_beglichen.leer ||
      _beglichenVonAnfang && _wahl == _Ergebniswahl.unbekannt ||
      (_vorzeichen ?? 0) != 0;

  // ---- Prüfen ----

  /// Prüfungen eines Tages, die nur gelten, wenn er hier eingetragen wurde.
  String? _neuerTag(_Tag feld, DateTime tag, {bool vergangen = false}) {
    if (!feld.beruehrt) return null;
    final stichtag = ref.read(stichtagProvider);
    return _jahrPruefen(tag, stichtag) ??
        (vergangen && tag.isAfter(nurDatum(stichtag)) ? 'Das Datum liegt in der Zukunft' : null);
  }

  /// Ein eingetragener Tag des Zeitraums lässt sich ändern, aber nicht leeren.
  String? _tagFehlt(_Tag feld) => feld.bisher == null ? null : 'Bitte ein Datum angeben';

  String? _nutzungstag(_Tag feld, DateTime tag) {
    if (!_nutzungVon.beruehrt && !_nutzungBis.beruehrt && !_von.beruehrt && !_bis.beruehrt) {
      return null;
    }
    final jahr = _neuerTag(feld, tag);
    if (jahr != null) return jahr;
    final beginn = _nutzungVon.tag(ref);
    if (feld == _nutzungBis && beginn != null && tag.isBefore(beginn)) return _vorDemBeginn;
    final von = _von.tag(ref);
    final bis = _bis.tag(ref);
    return von != null && tag.isBefore(von) || bis != null && tag.isAfter(bis)
        ? 'Liegt außerhalb des Zeitraums'
        : null;
  }

  /// Mehr als das ganze Haus fällt nur auf, wenn sich hier etwas geändert hat: Eine
  /// alte Abrechnung mit ungewöhnlichen Werten bleibt speicherbar.
  String? _hoechstens(_Zahl eigen, _Zahl haus, double wert, String text) {
    final ganz = haus.wert;
    return (eigen.geaendert || haus.geaendert) && ganz != null && ganz > 0 && wert > ganz
        ? text
        : null;
  }

  String? _anteilPruefen(
    double wert, {
    required TextEditingController? ganz,
    required String zuViel,
  }) {
    if (wert == 0) return 'Der Wert muss größer als 0 sein';
    final gesamt = ganz == null ? null : zahlAusText(ganz.text);
    return gesamt != null && gesamt > 0 && wert > gesamt ? zuViel : null;
  }

  // ---- Speichern ----

  /// Prüft alle Felder. Ein Fehler in einem zugeklappten Abschnitt klappt ihn auf.
  bool _gueltig() {
    final falsch = _formular.currentState!.validateGranularly();
    final zu = {
      for (final feld in falsch)
        ?feld.context.findAncestorWidgetOfExactType<_Abschnitt>()?.art,
    }.difference(_offen);
    if (zu.isNotEmpty) setState(() => _offen.addAll(zu));
    return formularGueltig(_formular);
  }

  /// Schreibt nur, was der Dialog gerade zeigt; alles andere bleibt, wie es ist.
  NebenkosteneckdatenCompanion _daten() => _rechendaten().copyWith(
        beglichenAm: _zeigtBeglichen ? Value(_beglichen.tag(ref)) : null,
      );

  /// Alles aus den Feldern außer dem Tag der Zahlung: Ob es den gibt, sagt erst das
  /// Ergebnis, das hieraus entsteht.
  NebenkosteneckdatenCompanion _rechendaten() {
    const bleibt = Value<Never>.absent();
    final eigenheim = _nutzung == Wohnform.eigenheim;
    final artGeaendert = _nutzung != _e.wohnform || _art != _e.wirksameArt;

    var nutzungVon = _nutzungVon.tag(ref);
    var nutzungBis = _nutzungBis.tag(ref);
    final von = _von.tag(ref);
    final bis = _bis.tag(ref);
    final zeitGeaendert =
        [_nutzungVon, _nutzungBis, _von, _bis].any((feld) => feld.anders(ref));
    if (zeitGeaendert &&
        // Von selbst gesetzte Tage stehen da wie bei einer neuen Abrechnung.
        !_nutzungFolgt &&
        von != null &&
        bis != null &&
        nutzungszeit(von: von, bis: bis, nutzungVon: nutzungVon, nutzungBis: nutzungBis) ==
            null) {
      // Wer den ganzen Zeitraum dort war, ist weder ein- noch ausgezogen.
      nutzungVon = nutzungBis = null;
    }

    final proMonat = _zeigtVorauszahlungen && !_hausgeld && !_alsSumme;
    final mitGetragen = _wohnung?.selbstBewohnt ?? true;
    return NebenkosteneckdatenCompanion(
      wohnform: Value(_nutzung.bezeichnung),
      art: artGeaendert ? Value(_art.wert) : bleibt,
      von: Value(von),
      bis: Value(bis),
      abrechnungVom: eigenheim ? bleibt : Value(_abrechnungVom.tag(ref)),
      erhaltenAm: Value(_erhalten.tag(ref)),
      zahlungsziel: eigenheim ? bleibt : Value(_zahlungsziel.tag(ref)),
      beschlussAm: _hausgeld ? Value(_beschluss.tag(ref)) : bleibt,
      faelligLautBeschluss: _hausgeld ? Value(_faellig.tag(ref)) : bleibt,
      wohnflaeche: Value(_wohnflaeche.wert ?? 0),
      wohnflaecheHaus: Value(_wohnflaecheHaus.wert ?? 0),
      personen: Value(_personen.wert!.round()),
      personenHaus: Value(_personenHaus.wert!.round()),
      einheiten: Value(_einheiten.wert!.round()),
      vergleichswert: Value(_vergleichswert.wert ?? 0),
      meaEigen: _zeigtMiteigentumsanteile ? Value(_meaEigen.wert) : bleibt,
      meaGesamt: _zeigtMiteigentumsanteile ? Value(_meaGesamt.wert) : bleibt,
      vorauszahlungMonat: proMonat || _hausgeld && _summe.leer
          ? Value(_proMonat)
          // Beim Hausgeld gilt die Summe; ein verborgener Monatsbetrag bliebe sonst
          // stehen und zählte wieder, sobald sie fehlt.
          : _hausgeld
              ? const Value(0)
              : bleibt,
      vorauszahlungSumme: !_zeigtVorauszahlungen
          ? bleibt
          : proMonat
              ? const Value(null)
              : Value(_summe.wert),
      vorauszahlungAngerechnet: _zeigtVorauszahlungen ? Value(_angerechnet.wert) : bleibt,
      vorauszahlungRuecklage: _hausgeld ? Value(_ruecklage.wert) : bleibt,
      ergebnisLautAbrechnung: _zeigtErgebnis ? Value(_ergebnis) : bleibt,
      quote: _miete || !_mitAnteil ? bleibt : Value(_quote),
      mitQuote: _miete || _mitQuote == (_e.mitQuote ?? true) ? bleibt : Value(_mitQuote),
      nutzungVon: Value(nutzungVon),
      nutzungBis: Value(nutzungBis),
      zeitanteilArt:
          _nachMonaten == _e.nachMonaten ? bleibt : Value(_nachMonaten ? 'monate' : null),
      paragraf35aGetragenHaushaltsnah: mitGetragen ? Value(_haushaltsnah.wert) : bleibt,
      paragraf35aGetragenHandwerker: mitGetragen ? Value(_handwerker.wert) : bleibt,
    );
  }

  double? get _ergebnis => _wahl == _wahlBisher && !_lautAbrechnung.geaendert
      ? _e.ergebnisLautAbrechnung
      : switch (_wahl) {
          _Ergebniswahl.nachzahlung => switch (_lautAbrechnung.wert) {
              final betrag? => -betrag,
              null => null,
            },
          _Ergebniswahl.guthaben => _lautAbrechnung.wert,
          _Ergebniswahl.ausgeglichen => 0,
          _Ergebniswahl.unbekannt => null,
        };

  /// Ob in der Abrechnung schon etwas steht, das zu ihren bisherigen Tagen gehört.
  /// Eine Berichtigung und was berichtigt ist, bleibt bei seinem Zeitraum.
  bool _traegtSchonEtwas() {
    final a = ref.read(nebenkostenabrechnungProvider(_abrechnung.id)).value ?? _abrechnung;
    if (a.urspruenglichId != null || a.ersetztDurchId != null) return false;
    final e = a.ergebnis.eckdaten;
    return a.positionen.any((p) => p.kostenHaus != 0 || p.anteilLautAbrechnung != null) ||
        [
          e.ergebnisLautAbrechnung, e.erhaltenAm, e.beschlussAm, e.einwendungAm, e.erledigtAm,
          a.zeile?.paragraf35aFestgehaltenAm,
        ].any((wert) => wert != null);
  }

  /// Ob sich außer dem Zeitraum noch etwas geändert hat.
  bool _uebrigesGeaendert(NebenkosteneckdatenCompanion daten) {
    final zeile = _abrechnung.zeile;
    if (zeile == null) return true;
    const bleibt = Value<DateTime?>.absent();
    return zeile.copyWithCompanion(daten.copyWith(von: bleibt, bis: bleibt)) != zeile;
  }

  /// Was an den Tagen ungewöhnlich ist; nur, wenn einer davon hier geändert wurde.
  List<String> _gruende() {
    final bis = _bis.tag(ref);
    final erhalten = _erhalten.tag(ref);
    final vom = _nutzung == Wohnform.eigenheim ? null : _abrechnungVom.tag(ref);
    final beschluss = _hausgeld ? _beschluss.tag(ref) : null;
    bool geaendert(_Tag a, _Tag b) => a.anders(ref) || b.anders(ref);
    return [
      if (erhalten != null &&
          bis != null &&
          erhalten.isBefore(bis) &&
          geaendert(_erhalten, _bis))
        'Du hast sie am ${datumText(erhalten)} erhalten, also vor dem Ende des Zeitraums '
            '(${datumText(bis)}).',
      if (erhalten != null &&
          vom != null &&
          erhalten.isBefore(vom) &&
          geaendert(_erhalten, _abrechnungVom))
        'Du hast sie am ${datumText(erhalten)} erhalten, also vor dem Datum der Abrechnung '
            '(${datumText(vom)}).',
      if (beschluss != null &&
          bis != null &&
          beschluss.isBefore(bis) &&
          geaendert(_beschluss, _bis))
        'Der Beschluss (${datumText(beschluss)}) liegt vor dem Ende des Zeitraums '
            '(${datumText(bis)}).',
    ];
  }

  void _fehlerZeigen(String text) {
    setState(() => _fehler = text);
    postenfehlerInsBild(_bandstelle);
  }

  Future<void> _speichern() async {
    if (_fehler != null) setState(() => _fehler = null);
    if (!_gueltig()) return;
    final daten = _daten();
    final von = _von.tag(ref);
    final bis = _bis.tag(ref);
    if (andereTage(von: _e.von, bis: _e.bis, neuVon: von, neuBis: bis) && _traegtSchonEtwas()) {
      final antwort = await showDialog<_Tagesantwort>(
        context: context,
        builder: (_) => _AndereTageFrage(
          bisher: zeitraumText(_e.von, _e.bis)!,
          jetzt: zeitraumText(von, bis)!,
          mehrGeaendert: _uebrigesGeaendert(daten),
        ),
      );
      if (antwort == null || !mounted) return;
      if (antwort == _Tagesantwort.neue) {
        schliesseDialog(
          context,
          _AndereAbrechnung(_Vorgabe(
            wohnungId: _abrechnung.zeile?.objektId,
            art: _art,
            von: von,
            bis: bis,
            tageSelbst: true,
          )),
        );
        return;
      }
    }
    final gruende = _gruende();
    if (gruende.isNotEmpty) {
      if (!await trotzdemSpeichern(context, 'Bitte noch einmal ansehen', gruende)) return;
      if (!mounted) return;
    }
    final Eckdatenfolge folge;
    try {
      folge = await ref
          .read(nebenkostenRepositoryProvider)
          .speichereEckdaten(_abrechnung.id, daten);
    } catch (fehler) {
      if (mounted) _fehlerZeigen(nichtGespeichert(fehler));
      return;
    }
    if (!mounted) return;
    schliesseDialog(
      context,
      _Gespeichert(hakenUebernommen: folge == Eckdatenfolge.hakenUebernommen),
    );
  }

  Future<void> _loeschen() async {
    if (_fehler != null) setState(() => _fehler = null);
    try {
      final geloescht = await _loesche(widget.umgebung, _abrechnung.id);
      if (geloescht && mounted) schliesseDialog(context, const _Entfernt(_geloeschtText));
    } on AbrechnungFehlt catch (fehler) {
      // Was hier noch ungespeichert steht, hat kein Ziel mehr.
      if (mounted) schliesseDialog(context, _Entfernt('$fehler'));
    } catch (fehler) {
      if (mounted) _fehlerZeigen(_nichtGeloescht(fehler));
    }
  }

  // ---- Aussehen ----

  void _wechsleNutzung(Wohnform nutzung) => setState(() {
        _mitVorauszahlungen = _hatVorauszahlungen;
        _mitErgebnis = _brauchtErgebnis;
        // Eingetragene Vorschüsse sind eine Summe; ohne das verschwänden sie hinter
        // einem leeren Betrag pro Monat.
        if (_hausgeld && !_summe.leer && _monatsbetragLeer) _alsSumme = true;
        _nutzung = nutzung;
      });

  Widget _klein(String satz) => Text(
        satz,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer),
      );

  Widget _satz(String satz) => Text(
        satz,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
      );

  Widget _stelle(Eckdatenstelle stelle, Widget feld) =>
      KeyedSubtree(key: _stellen[stelle], child: feld);

  Widget _datumfeld(
    _Tag feld,
    String bezeichnung, {
    String? hilfe,
    String? info,
    bool vergangen = false,
    String? Function(DateTime tag)? pruefen,
    String? Function()? leerPruefen,
    DateTime? kalenderStart,
  }) =>
      DatumFeld(
        controller: feld.controller,
        bezeichnung: bezeichnung,
        kalenderStart: kalenderStart ?? ref.read(stichtagProvider),
        hilfe: hilfe,
        hilfeZeilen: 4,
        info: info,
        leerPruefen: leerPruefen,
        pruefen: pruefen ?? (tag) => _neuerTag(feld, tag, vergangen: vergangen),
      );

  /// „Zeitraum und Daten“
  Widget _zeitraum() {
    final offen = _offen.contains(_Abschnittsart.zeitraum);
    final zugang = KeyedSubtree(
      key: _zugangsstelle,
      child: _datumfeld(
        _erhalten,
        'Abrechnung erhalten am',
        vergangen: true,
        hilfe: switch (_nutzung) {
          Wohnform.miete => 'Für die Fristen zählt der Tag, an dem sie bei dir ankam. Das Datum '
              'im Briefkopf reicht dafür nicht.',
          Wohnform.eigentumswohnung => 'Freiwillig.',
          Wohnform.eigenheim => 'Freiwillig. Bei der Kostenübersicht entscheidet der Tag, in '
              'welchem Jahr die Beträge nach §\u00A035a zählen.',
        },
      ),
    );
    final beschluss = KeyedSubtree(
      key: _beschlussstelle,
      child: _datumfeld(
        _beschluss,
        'Beschluss am',
        vergangen: true,
        hilfe: 'Ohne Beschluss bleibt das Ergebnis vorläufig.',
      ),
    );
    _merkeGutschrift();
    final beglichen = _zeigtBeglichen
        ? _datumfeld(
            _beglichen,
            _gutschrift ? 'Gutgeschrieben am' : 'Bezahlt am',
            vergangen: true,
          )
        : null;
    // Die Felder, die zugeklappt darunter stehen, gibt es nur einmal.
    final darunter = widget.nachAnlegen && !offen;
    const platz = SizedBox.shrink();
    return _Abschnitt(
      art: _Abschnittsart.zeitraum,
      titel: 'Zeitraum und Daten',
      zusammenfassung: zeitraumText(_von.tag(ref), _bis.tag(ref)) ?? _nichtEingetragen,
      offen: offen,
      onTap: () => _klappe(_Abschnittsart.zeitraum),
      bleibt: darunter ? _Reihe(zugang, _hausgeld ? beschluss : null) : null,
      teile: [
        _Reihe(
          _stelle(
            Eckdatenstelle.zeitraum,
            _datumfeld(_von, 'Zeitraum von', leerPruefen: () => _tagFehlt(_von)),
          ),
          _datumfeld(
            _bis,
            'Zeitraum bis',
            kalenderStart: _von.tag(ref),
            leerPruefen: () => _tagFehlt(_bis),
            pruefen: (tag) {
              final von = _von.tag(ref);
              return _neuerTag(_bis, tag) ??
                  (von != null && tag.isBefore(von) ? _vorDemBeginn : null);
            },
          ),
        ),
        if (_nutzung == Wohnform.eigenheim)
          _Reihe(darunter ? platz : zugang, beglichen)
        else ...[
          _Reihe(
            _datumfeld(
              _abrechnungVom,
              'Datum der Abrechnung',
              vergangen: true,
              hilfe: 'Steht im Briefkopf.',
            ),
            darunter ? platz : zugang,
          ),
          if (_hausgeld)
            _Reihe(
              darunter ? platz : beschluss,
              _datumfeld(_faellig, 'Fällig laut Beschluss', info: textFaelligkeitHausgeld),
              infoRechts: true,
            ),
          _Reihe(
            _datumfeld(
              _zahlungsziel,
              'Zahlungsziel laut Schreiben',
              info: _miete ? textFaelligkeitMiete : null,
            ),
            beglichen,
            infoLinks: _miete,
          ),
        ],
      ],
    );
  }

  static const _nichtEingetragen = 'nicht eingetragen';

  void _klappe(_Abschnittsart art) =>
      setState(() => _offen.contains(art) ? _offen.remove(art) : _offen.add(art));

  Widget _nutzungUndGroesse() {
    String vonGanz(_Zahl eigen, _Zahl haus) =>
        '${zahlKurz(eigen.wert ?? 0)} von ${zahlKurz(haus.wert ?? 0)}';
    Widget flaeche(_Zahl feld, String bezeichnung, {String? Function(double)? pruefen}) =>
        _Wertfeld(
          controller: feld.controller,
          bezeichnung: bezeichnung,
          einheit: 'm²',
          pruefen: pruefen,
        );
    Widget anzahl(_Zahl feld, String bezeichnung, {String? Function(double)? pruefen}) =>
        _Wertfeld(
          controller: feld.controller,
          bezeichnung: bezeichnung,
          ganzzahl: true,
          leerPruefen: () => 'Ganze Zahl ab 1',
          pruefen: pruefen,
        );
    Widget anteil(_Zahl feld, _Zahl anderes, String bezeichnung, {required bool eigen}) =>
        _Wertfeld(
          controller: feld.controller,
          bezeichnung: bezeichnung,
          leerPruefen: () =>
              anderes.leer ? null : 'Trag beide Werte ein oder lass beide leer',
          pruefen: (wert) => _anteilPruefen(
            wert,
            ganz: eigen ? anderes.controller : null,
            zuViel: 'Höchstens der Gesamtwert',
          ),
        );
    return _Abschnitt(
      art: _Abschnittsart.nutzung,
      titel: 'Nutzung und Größe',
      zusammenfassung: '${_nutzung.nutzung} · ${vonGanz(_wohnflaeche, _wohnflaecheHaus)} m² · '
          '${vonGanz(_personen, _personenHaus)} Personen',
      offen: _offen.contains(_Abschnittsart.nutzung),
      onTap: () => _klappe(_Abschnittsart.nutzung),
      teile: [
        _Reihe(
          _stelle(
            Eckdatenstelle.nutzung,
            DropdownButtonFormField<Wohnform>(
              isExpanded: true,
              icon: _pfeil,
              initialValue: _nutzung,
              decoration: InputDecoration(
                labelText: 'Nutzung',
                helperText: _nutzung == _e.wohnform
                    ? null
                    : 'Die Angaben der Wohnung ändern sich dadurch nicht.',
                helperMaxLines: 3,
              ),
              items: [
                for (final nutzung in const [
                  Wohnform.miete,
                  Wohnform.eigenheim,
                  Wohnform.eigentumswohnung,
                ])
                  DropdownMenuItem(value: nutzung, child: Text(nutzung.nutzung)),
              ],
              onChanged: (nutzung) => _wechsleNutzung(nutzung!),
            ),
          ),
          null,
        ),
        if (_miete)
          DropdownButtonFormField<Abrechnungsart>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _mietart,
            decoration: const InputDecoration(labelText: 'Art'),
            items: [
              for (final art in Abrechnungsart.fuer(Wohnform.miete))
                DropdownMenuItem(value: art, child: Text(art.bezeichnung)),
            ],
            onChanged: (art) => setState(() => _mietart = art!),
          ),
        _Reihe(
          flaeche(
            _wohnflaeche,
            'Meine Wohnfläche',
            pruefen: (wert) =>
                _hoechstens(_wohnflaeche, _wohnflaecheHaus, wert, 'Größer als das ganze Haus'),
          ),
          flaeche(_wohnflaecheHaus, 'Gesamtwohnfläche Haus'),
        ),
        _Reihe(
          anzahl(
            _personen,
            'Personen im Haushalt',
            pruefen: (wert) =>
                _hoechstens(_personen, _personenHaus, wert, 'Mehr als im ganzen Haus'),
          ),
          anzahl(_personenHaus, 'Personen im Haus'),
        ),
        _Reihe(
          anzahl(_einheiten, 'Wohneinheiten im Haus'),
          _Wertfeld(
            controller: _vergleichswert.controller,
            bezeichnung: 'Vergleichswert pro m²',
            einheit: '€',
          ),
        ),
        if (_zeigtMiteigentumsanteile)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _Ueberschrift('Miteigentumsanteile'),
              const SizedBox(height: Mass.abstand16),
              _Reihe(
                _stelle(
                  Eckdatenstelle.verteilung,
                  anteil(_meaEigen, _meaGesamt, 'Eigene Anteile', eigen: true),
                ),
                anteil(_meaGesamt, _meaEigen, 'Anteile gesamt', eigen: false),
              ),
            ],
          ),
      ],
    );
  }

  Widget _umschalter<T>({
    required String titel,
    required List<(T, String)> werte,
    required T gewaehlt,
    required ValueChanged<T> onChanged,
    String? info,
  }) =>
      Row(
        children: [
          Flexible(
            child: Text(
              titel,
              style:
                  Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
            ),
          ),
          if (info != null) Infozeichen(info),
          SizedBox(width: info == null ? Mass.abstand16 : Mass.abstand12),
          SegmentedButton<T>(
            segments: [
              for (final (wert, text) in werte) ButtonSegment(value: wert, label: Text(text)),
            ],
            selected: {gewaehlt},
            onSelectionChanged: (auswahl) => onChanged(auswahl.single),
          ),
        ],
      );

  Widget _vorauszahlungen() {
    final vereinbart = _vereinbart;
    final platzhalter = vereinbart == null ? null : zahlText(vereinbart);
    final summeText = vereinbart != null
        ? euro(vereinbart)
        : _proMonat > 0 && !(_alsSumme && !_hausgeld)
            ? '${euro(_proMonat)} pro Monat'
            : _nichtEingetragen;
    return _Abschnitt(
      art: _Abschnittsart.vorauszahlungen,
      titel: _hausgeld ? 'Vorschüsse' : 'Vorauszahlungen',
      zusammenfassung: summeText,
      offen: _offen.contains(_Abschnittsart.vorauszahlungen),
      onTap: () => _klappe(_Abschnittsart.vorauszahlungen),
      teile: _hausgeld ? _vorschussfelder() : _vorauszahlungsfelder(platzhalter),
    );
  }

  List<Widget> _vorauszahlungsfelder(String? platzhalter) => [
        _umschalter(
          titel: 'Vereinbart',
          werte: const [(false, 'pro Monat'), (true, 'als Summe')],
          gewaehlt: _alsSumme,
          onChanged: (alsSumme) => setState(() => _alsSumme = alsSumme),
        ),
        _Reihe(
          _stelle(
            Eckdatenstelle.vorauszahlungen,
            _alsSumme
                ? _Wertfeld(
                    key: const ValueKey('Summe'),
                    controller: _summe.controller,
                    bezeichnung: 'Vereinbart für den Zeitraum',
                    einheit: '€',
                    hilfe: 'Alle vereinbarten Vorauszahlungen zusammen, auch wenn sich der Betrag '
                        'geändert hat.',
                    leerPruefen: () => 'Bitte einen Betrag angeben',
                  )
                : Column(
                    key: const ValueKey('Monat'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Betragsfeld(
                        controller: _monatsbetrag,
                        bezeichnung: 'Vorauszahlung pro Monat',
                        leerErlaubt: true,
                        begrenzt: true,
                      ),
                      if (_vereinbart case final summe?) ...[
                        // Eingerückt wie die Erklärung unter dem Feld daneben.
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            Mass.abstand16, Mass.abstand4, Mass.abstand16, 0,
                          ),
                          child: _klein('= $_monatsrechnung = ${euro(summe)}'),
                        ),
                      ],
                    ],
                  ),
          ),
          _Wertfeld(
            controller: _angerechnet.controller,
            bezeichnung: 'Laut Abrechnung angerechnet',
            platzhalter: platzhalter,
            einheit: '€',
            hilfe: 'Leer: wie vereinbart. 0 heißt: Es wurde nichts angerechnet.',
          ),
        ),
      ];

  List<Widget> _vorschussfelder() {
    final ausMonaten = _summe.leer ? _vereinbart : null;
    final beschlossen = _vereinbart;
    return [
      _Reihe(
        _stelle(
          Eckdatenstelle.vorauszahlungen,
          _Wertfeld(
            controller: _summe.controller,
            bezeichnung: 'Beschlossene Vorschüsse',
            platzhalter: ausMonaten == null ? null : zahlText(ausMonaten),
            einheit: '€',
            hilfe: [
              'Was laut Wirtschaftsplan für den Zeitraum zu zahlen war.',
              if (ausMonaten != null) 'Leer: gerechnet mit $_monatsrechnung.',
            ].join('\n'),
          ),
        ),
        _stelle(
          Eckdatenstelle.ruecklage,
          _Wertfeld(
            controller: _ruecklage.controller,
            bezeichnung: 'davon für die Rücklage',
            einheit: '€',
            info: textRuecklage,
            pruefen: (wert) {
              if (wert == 0) return null;
              if (_summe.leer) return 'Bitte erst die Vorschüsse eintragen';
              final summe = _summe.wert;
              return summe != null && wert > summe
                  ? 'Höchstens so viel wie die Vorschüsse'
                  : null;
            },
          ),
        ),
        infoRechts: true,
      ),
      _Reihe(
        _Wertfeld(
          controller: _angerechnet.controller,
          bezeichnung: 'Davon gezahlt',
          platzhalter: beschlossen == null ? null : zahlText(beschlossen),
          einheit: '€',
          hilfe: 'Leer: nicht eingetragen. Ein Rückstand steht getrennt vom Ergebnis.',
        ),
        null,
      ),
    ];
  }

  Widget _ergebnisabschnitt() {
    final namen = {
      _Ergebniswahl.nachzahlung: _hausgeld ? 'Nachschuss' : 'Nachzahlung',
      _Ergebniswahl.guthaben: _hausgeld ? 'Überdeckung' : 'Guthaben',
      _Ergebniswahl.ausgeglichen: 'Ausgeglichen',
      _Ergebniswahl.unbekannt: 'Noch nicht bekannt',
    };
    final mitBetrag =
        _wahl == _Ergebniswahl.nachzahlung || _wahl == _Ergebniswahl.guthaben;
    final betrag = _lautAbrechnung.wert;
    const wert0 = 'Bitte einen Betrag über 0 angeben';
    return _Abschnitt(
      art: _Abschnittsart.ergebnis,
      titel: 'Ergebnis laut Abrechnung',
      zusammenfassung: !mitBetrag
          ? namen[_wahl]!
          : betrag == null
              ? _nichtEingetragen
              : '${namen[_wahl]} ${euro(betrag)}',
      offen: _offen.contains(_Abschnittsart.ergebnis),
      onTap: () => _klappe(_Abschnittsart.ergebnis),
      teile: [
        _stelle(
          Eckdatenstelle.ergebnis,
          Wrap(
            spacing: Mass.abstand8,
            runSpacing: Mass.abstand8,
            children: [
              for (final MapEntry(key: wahl, value: name) in namen.entries)
                AuswahlChip(
                  text: name,
                  ausgewaehlt: _wahl == wahl,
                  onTap: () => setState(() => _wahl = wahl),
                ),
            ],
          ),
        ),
        if (mitBetrag)
          _Reihe(
            _Wertfeld(
              controller: _lautAbrechnung.controller,
              bezeichnung: 'Betrag',
              einheit: '€',
              hilfe: _wirksameQuote == null
                  ? 'So, wie er im Schreiben steht.'
                  : 'So, wie er im Schreiben steht – für die ganze Wohnung.',
              leerPruefen: () => wert0,
              pruefen: (wert) => round(wert, 2) == 0 ? wert0 : null,
            ),
            null,
          ),
        _satz(
          switch (_nutzung) {
            Wohnform.miete => 'Dieser Betrag zählt überall. Der nachgerechnete steht daneben.',
            // Ohne Vorauszahlung gibt es hier nichts Nachgerechnetes, nur die Kosten.
            Wohnform.eigenheim => 'Dieser Betrag zählt überall.',
            Wohnform.eigentumswohnung => textBeschluss,
          },
        ),
      ],
    );
  }

  /// „Unser Anteil“; ohne Anteil an Abrechnung und Wohnung nur ein Textknopf.
  Widget _anteil() {
    if (!_mitAnteil) {
      return Container(
        height: Fokuszeile.hoehe,
        alignment: AlignmentDirectional.centerStart,
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AppFarben.rahmenStandard)),
        ),
        child: TextButton(
          onPressed: () => setState(() {
            _mitAnteil = true;
            _offen.add(_Abschnittsart.anteil);
          }),
          child: const Text('Gehört uns nur zum Teil …'),
        ),
      );
    }
    final quote = _quote;
    Widget feld(
      TextEditingController c,
      TextEditingController anderes,
      String bezeichnung, {
      required bool eigen,
    }) =>
        _Wertfeld(
          controller: c,
          bezeichnung: bezeichnung,
          gesperrt: !_mitQuote,
          leerPruefen: () => anderes.text.trim().isEmpty ? null : 'Bitte eine Zahl angeben',
          pruefen: (wert) => _anteilUnveraendert
              ? null
              : _anteilPruefen(
                  wert,
                  ganz: eigen ? anderes : null,
                  zuViel: 'Höchstens so viel wie das Ganze',
                ),
        );
    return _Abschnitt(
      art: _Abschnittsart.anteil,
      titel: 'Unser Anteil',
      info: textQuote,
      zusammenfassung: quote == null ? 'gehört ganz uns' : quotentext(quote),
      offen: _offen.contains(_Abschnittsart.anteil),
      onTap: () => _klappe(_Abschnittsart.anteil),
      teile: [
        MergeSemantics(
          child: InkWell(
            canRequestFocus: false,
            onTap: () => setState(() => _mitQuote = !_mitQuote),
            child: Row(
              children: [
                SizedBox(
                  height: 24,
                  child: FittedBox(
                    child: Switch(
                      value: _mitQuote,
                      onChanged: (wert) => setState(() => _mitQuote = wert),
                    ),
                  ),
                ),
                const SizedBox(width: Mass.abstand12),
                Flexible(
                  child: Text(
                    'Mit unserem Anteil rechnen',
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: AppFarben.textPrimaer),
                  ),
                ),
              ],
            ),
          ),
        ),
        _Reihe(
          feld(_anteilEigen, _anteilGesamt, 'Unser Teil', eigen: true),
          feld(_anteilGesamt, _anteilEigen, 'von insgesamt', eigen: false),
        ),
      ],
    );
  }

  Widget _einAuszug() {
    final von = _von.tag(ref);
    final bis = _bis.tag(ref);
    // Ein Tag am Rand des Zeitraums teilt nichts auf.
    final einzug = switch (tagImZeitraum(_wohnung?.eingezogenAm, von: von, bis: bis)) {
      final tag? when tag != von && tag != _nutzungVon.tag(ref) => tag,
      _ => null,
    };
    final letzter = switch (tagImZeitraum(_wohnung?.beendetAm, von: von, bis: bis)) {
      final tag? when tag != bis && tag != _nutzungBis.tag(ref) => tag,
      _ => null,
    };
    final uebernehmen = switch ((einzug, letzter)) {
      (null, null) => null,
      (_?, null) => 'Einzug der Wohnung übernehmen',
      (null, _?) => 'Letzten Tag der Wohnung übernehmen',
      _ => 'Einzug und letzten Tag der Wohnung übernehmen',
    };
    final genutztVon = _nutzungVon.tag(ref);
    final genutztBis = _nutzungBis.tag(ref);
    final leer = _nutzungVon.leer && _nutzungBis.leer;
    return _Abschnitt(
      art: _Abschnittsart.einAuszug,
      titel: 'Ein- oder Auszug in diesem Zeitraum',
      zusammenfassung: genutztVon == null && genutztBis == null
          ? _nichtEingetragen
          : '${zeitraumText(genutztVon ?? von, genutztBis ?? bis)} · '
              '${_nachMonaten ? 'nach Monaten' : 'nach Tagen'}',
      offen: _offen.contains(_Abschnittsart.einAuszug),
      onTap: () {
        _nutzungVonSelbstOffen = false;
        if (!leer) _nutzungZugeklappt = true;
        _klappe(_Abschnittsart.einAuszug);
      },
      teile: [
        _Reihe(
          _stelle(
            Eckdatenstelle.aufteilung,
            _datumfeld(
              _nutzungVon,
              'Genutzt von',
              kalenderStart: von,
              pruefen: (tag) => _nutzungstag(_nutzungVon, tag),
            ),
          ),
          _datumfeld(
            _nutzungBis,
            'Genutzt bis',
            kalenderStart: bis,
            pruefen: (tag) => _nutzungstag(_nutzungBis, tag),
          ),
        ),
        if (uebernehmen != null || !leer)
          Wrap(
            spacing: Mass.abstand8,
            children: [
              if (uebernehmen != null)
                TextButton(
                  onPressed: () {
                    if (einzug != null) _nutzungVon.controller.text = datumText(einzug);
                    if (letzter != null) _nutzungBis.controller.text = datumText(letzter);
                  },
                  child: Text(uebernehmen),
                ),
              if (!leer)
                TextButton(
                  onPressed: () {
                    _nutzungVon.controller.clear();
                    _nutzungBis.controller.clear();
                  },
                  child: const Text('Tage entfernen'),
                ),
            ],
          ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _umschalter(
              titel: 'Kosten aufteilen',
              info: _art == Abrechnungsart.beides || _art == Abrechnungsart.heizkosten
                  ? textEinAuszug
                  : null,
              werte: const [(false, 'nach Tagen'), (true, 'nach Monaten')],
              gewaehlt: _nachMonaten,
              onChanged: (nachMonaten) => setState(() => _nachMonaten = nachMonaten),
            ),
            const SizedBox(height: Mass.abstand12),
            _satz('Die Aufteilung ist ein Rechenanhalt der App. Nennt die Abrechnung einen '
                'Betrag, geht er vor.'),
          ],
        ),
      ],
    );
  }

  /// „§ 35a: selbst getragen“
  Widget _getragen() {
    final bewohnt = _wohnung?.selbstBewohnt ?? true;
    final quote = _wirksameQuote;
    final gerechnet = bewohnt ? _ausFeldern() : null;
    String? vorbelegt(Paragraf35a art) => gerechnet == null || gerechnet.summe35a(art) == 0
        ? null
        : zahlText(gerechnet.vorbelegung35a(art));

    final betraege = [?_haushaltsnah.wert, ?_handwerker.wert];
    Widget feld(_Zahl betrag, String bezeichnung, Paragraf35a art) => _Wertfeld(
          controller: betrag.controller,
          bezeichnung: bezeichnung,
          platzhalter: vorbelegt(art),
          einheit: '€',
        );
    return _Abschnitt(
      art: _Abschnittsart.paragraf35a,
      titel: '§\u00A035a: selbst getragen',
      info: text35aGetragen,
      zusammenfassung:
          betraege.isEmpty ? _nichtEingetragen : betraege.map(euro).join(' · '),
      offen: _offen.contains(_Abschnittsart.paragraf35a),
      onTap: () => _klappe(_Abschnittsart.paragraf35a),
      teile: [
        if (!bewohnt)
          _satz(text35aNichtBewohnt)
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Reihe(
                _stelle(
                  Eckdatenstelle.getragen35a,
                  feld(_haushaltsnah, 'Dienstleistungen', Paragraf35a.haushaltsnah),
                ),
                feld(_handwerker, 'Handwerkerleistungen', Paragraf35a.handwerker),
              ),
              for (final (i, satz) in [
                'Leer: wie von der App gerechnet. 0 heißt: nichts selbst getragen.',
                if (quote != null && _haushaltsnah.leer && _handwerker.leer) text35aVorbelegt,
                if (_abrechnung.zeile?.paragraf35aFestgehaltenAm != null)
                  'Festgehaltene Belege ändern sich dadurch nicht.',
              ].indexed) ...[
                SizedBox(height: i == 0 ? Mass.abstand4 : Mass.abstand8),
                _klein(satz),
              ],
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Hält die Abrechnung frisch, solange der Dialog offen ist; die Eingaben bleiben.
    ref
      ..watch(nebenkostenabrechnungProvider(_abrechnung.id))
      ..watch(stichtagProvider);
    final klein = Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    return Dialograhmen(
      titel: _e.von == null || _e.bis == null ? 'Eckdaten eintragen' : 'Eckdaten ändern',
      formular: _formular,
      breite: _breite,
      loeschenText: 'Abrechnung löschen …',
      onLoeschen: _loeschen,
      onSpeichern: _speichern,
      kinder: [
        _Hochgerueckt(
          um: 18,
          child: Titelhinweis(
            titel: widget.name,
            stil: klein,
            zeilen: 2,
            child: Text(
              widget.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: klein,
            ),
          ),
        ),
        const SizedBox(height: Mass.abstand12),
        _BezeichnungOben(kinder: [
          _zeitraum(),
          _nutzungUndGroesse(),
          if (_zeigtVorauszahlungen) _vorauszahlungen(),
          if (_zeigtErgebnis) _ergebnisabschnitt(),
          if (!_miete) _anteil(),
          _einAuszug(),
          _getragen(),
        ]),
        const SizedBox(height: Mass.abstand20),
        if (_fehler case final fehler?) _Fehlerband(fehler, key: _bandstelle),
      ],
    );
  }
}

enum _Tagesantwort { nurTage, neue }

/// Fragt, ob andere Tage eine neue Abrechnung bedeuten; `null` nach „Zurück“ (Figma:
/// „Rückfrage · Andere Tage eingetragen“).
class _AndereTageFrage extends ConsumerWidget {
  const _AndereTageFrage({
    required this.bisher,
    required this.jetzt,
    required this.mehrGeaendert,
  });

  final String bisher;
  final String jetzt;
  final bool mehrGeaendert;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kannAnlegen = ref.watch(wohnungswahlProvider).value?.kannZuordnen ?? false;
    final neue = FilledButton(
      onPressed: kannAnlegen ? () => schliesseDialog(context, _Tagesantwort.neue) : null,
      child: const Text('Neue Abrechnung anlegen'),
    );
    return _Rueckfrage(
      titel: 'Andere Tage eingetragen',
      kinder: [
        Text('Bisher: $bisher'),
        const SizedBox(height: Mass.abstand4),
        Text('Jetzt: $jetzt'),
        const SizedBox(height: Mass.abstand16),
        const Text('Geht es um eine neue Abrechnung, bleibt die bisherige mit ihren Kosten '
            'unverändert.'),
        if (mehrGeaendert) ...[
          const SizedBox(height: Mass.abstand16),
          const Text('Deine übrigen Änderungen in diesem Dialog gehen dabei verloren.'),
        ],
      ],
      knoepfe: [
        TextButton(onPressed: () => schliesseDialog(context), child: const Text('Zurück')),
        TextButton(
          onPressed: () => schliesseDialog(context, _Tagesantwort.nurTage),
          child: const Text('Nur Tage ändern'),
        ),
        if (kannAnlegen) neue else Tastentooltip(text: wohnungenUnlesbarText, child: neue),
      ],
    );
  }
}

// ---- Löschen ----

/// Was die Rückfrage vor dem Löschen sagt.
class _Loeschtexte {
  const _Loeschtexte({
    required this.satz,
    required this.weitere,
    this.kaestchen,
    this.ohneHaken = '',
    this.vorgewaehlt = false,
  });

  final String satz;
  final List<String> weitere;

  /// `null`: Es gibt keine Belege.
  final String? kaestchen;
  final String ohneHaken;
  final bool vorgewaehlt;
}

/// Die Fassung, die nach dem Löschen der Abrechnung [id] ihre Beträge selbst liefert,
/// während die Belege von [id] daneben blieben; `null`, wenn es keine solche gibt. Ist
/// noch eine frühere Fassung festgehalten, zählt jene nicht von selbst. Lässt sich
/// [id] nicht lesen, sagen ihre Belege aus [angaben], dass sie festgehalten ist.
Nebenkostenuebersicht? _nebenDenBelegen(
  Abrechnungsliste liste,
  int id,
  Loeschangaben angaben,
) {
  bool festgehalten(int fassung) =>
      liste.mit(fassung)?.zeile?.paragraf35aFestgehaltenAm != null;
  final hatBelege = liste.mit(id) == null && angaben.belegeLesbar && angaben.belege > 0;
  if (!festgehalten(id) && !hatBelege) return null;
  final uebrige = [...liste.kette(id)]..remove(id);
  if (uebrige.isEmpty) return null;
  final danach = liste.mit(uebrige.removeLast());
  return danach != null &&
          (danach.paragraf35a.value?.betraege.isNotEmpty ?? false) &&
          !festgehalten(danach.id) &&
          (danach.wohnung?.selbstBewohnt ?? true) &&
          !uebrige.any(festgehalten)
      ? danach
      : null;
}

_Loeschtexte _loeschtexte(
  int id,
  Loeschangaben angaben,
  Abrechnungsliste liste,
  Wohnungswahl? wahl,
) {
  final a = liste.mit(id);
  final kette = liste.kette(id);
  final uebrige = [...kette]..remove(id);
  final wohnungId = a?.zeile?.objektId ??
      liste.nichtLesbare.where((n) => n.id == id).firstOrNull?.wohnungId;
  final jahr = a?.jahr;
  final imJahr = liste.lesbare
      .where((b) => b.jahr == jahr && b.zeile?.objektId == a?.zeile?.objektId)
      .length;
  final was = a == null
      ? 'Die nicht lesbare Abrechnung'
      : jahr == null
          ? 'Die Abrechnung ohne Zeitraum'
          : imJahr > 1
              ? 'Die Abrechnung „${a.name}“'
              : 'Die Abrechnung $jahr';
  final arten = angaben.kostenarten;
  final einer = angaben.belege == 1;
  final danach = _nebenDenBelegen(liste, id, angaben)?.ergebnis.eckdaten;
  // Ohne ihren Tag zählen die Beträge der anderen Fassung noch in keinem Jahr; mit den
  // Belegen verschwände der Betrag dann ganz aus der Steuer.
  final doppelt = danach?.stichtag35a != null;
  final danachWelche =
      uebrige.isNotEmpty && uebrige.last == kette.first ? 'ursprünglichen' : 'berichtigten';
  return _Loeschtexte(
    satz: [
      was,
      if (wahl?.nameFuer(wohnungId) case final name?) 'für „$name“',
      if (arten > 0) 'mit $arten ${arten == 1 ? 'Kostenart' : 'Kostenarten'}',
      'wird gelöscht.',
    ].join(' '),
    kaestchen: !angaben.belegeLesbar || angaben.belege == 0
        ? null
        : '${einer ? '1 Steuerbeleg' : '${angaben.belege} Steuerbelege'} '
            '(${euro(angaben.belegsumme)}) mitlöschen',
    vorgewaehlt: doppelt,
    ohneHaken: doppelt
        ? 'Ohne Haken zählen ${einer ? 'dieser Beleg' : 'diese Belege'} und die Beträge der '
            '$danachWelche Abrechnung zusammen.'
        : [
            einer
                ? 'Ohne Haken bleibt er und zählt weiter.'
                : 'Ohne Haken bleiben sie und zählen weiter.',
            if (danach != null)
              'Ist bei der $danachWelche Abrechnung später '
                  '„${stichtagfeld35a(danach.wohnform)}“ eingetragen, zählen ihre Beträge dazu.',
          ].join(' '),
    weitere: [
      if (angaben.hatNachfolger)
        'Die berichtigte Abrechnung bleibt und zählt weiter.'
      else if (angaben.berichtigtId != null)
        uebrige.length > 1
            ? 'Danach zählt wieder die vorige berichtigte Abrechnung.'
            : 'Danach zählt wieder die ursprüngliche Abrechnung.',
      if (angaben.hatPosten) 'Der Posten im Jahresplan bleibt.',
      if (!angaben.belegeLesbar) 'Die Steuerbelege ließen sich nicht lesen; sie bleiben.',
    ],
  );
}

/// Fragt nach und löscht; `false` nach „Abbrechen“. Ein Fehler beim Lesen oder
/// Löschen geht an den Aufrufer.
Future<bool> _loesche(_Umgebung u, int id) async {
  final liste = _lesbar(await _abgeglichen(u.container));
  final angaben = await u.repo.loeschangaben(id);
  if (!u.navigator.mounted) return false;
  final wahl = u.container.read(wohnungswahlProvider).value;
  final mitBelegen = await u.zeige<bool>(
    _Loeschfrage(texte: _loeschtexte(id, angaben, liste, wahl)),
  );
  if (mitBelegen == null) return false;
  await u.repo.loescheAbrechnung(id, belegeMitloeschen: mitBelegen);
  return true;
}

/// Ergibt, ob die Belege mitgehen; `null` nach „Abbrechen“.
class _Loeschfrage extends StatefulWidget {
  const _Loeschfrage({required this.texte});

  final _Loeschtexte texte;

  @override
  State<_Loeschfrage> createState() => _LoeschfrageState();
}

class _LoeschfrageState extends State<_Loeschfrage> {
  late bool _mitBelegen = widget.texte.vorgewaehlt;

  @override
  Widget build(BuildContext context) {
    final texte = widget.texte;
    final text = Theme.of(context).textTheme;
    return _Rueckfrage(
      titel: 'Abrechnung löschen?',
      kinder: [
        Text(texte.satz),
        if (texte.kaestchen case final kaestchen?) ...[
          const SizedBox(height: Mass.abstand12),
          ListTileTheme.merge(
            minTileHeight: 40,
            minVerticalPadding: Mass.abstand4,
            titleAlignment: ListTileTitleAlignment.center,
            child: CheckboxListTile(
              value: _mitBelegen,
              onChanged: (wert) => setState(() => _mitBelegen = wert ?? false),
              title: Text(
                kaestchen,
                style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
              ),
              subtitle: Text(
                texte.ohneHaken,
                style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
              ),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              dense: true,
            ),
          ),
        ],
        for (final satz in texte.weitere) ...[
          const SizedBox(height: Mass.abstand12),
          Text(satz),
        ],
      ],
      knoepfe: [
        TextButton(onPressed: () => schliesseDialog(context), child: const Text('Abbrechen')),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: AppFarben.statusKritisch),
          onPressed: () => schliesseDialog(context, texte.kaestchen != null && _mitBelegen),
          child: const Text('Löschen'),
        ),
      ],
    );
  }
}
