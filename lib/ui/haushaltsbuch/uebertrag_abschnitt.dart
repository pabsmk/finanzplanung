import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/datenbank.dart' show KontoZeile;
import '../../domain/kontoimport/kontoimport.dart' show Importstatus;
import '../../domain/kontoimport/stichwortkaestchen.dart';
import '../../domain/kontoimport/uebertragswahl.dart';
import '../../domain/kontoimport/zuordnung_konten.dart';
import '../design/tokens.dart';
import '../steuer/steuer_anbieter.dart' show Belegquellen, belegquellenProvider;
import '../widgets/hinweisband.dart';
import '../widgets/status_chip.dart';
import 'gegenkontofeld.dart';
import 'kaestchentexte.dart';
import 'konten_anbieter.dart';
import 'kontoimport_anbieter.dart';
import 'uebertraege_dialog.dart';
import 'uebertragslage_anbieter.dart';
import 'uebertragstexte.dart';

/// Die Wahl im Abschnitt: ein Ziel samt Feldern oder, bei gleichem Umsatz, ein
/// Treffer ([umhaengen]) bzw. „Nein …“ ([anderer]).
typedef Abschnittswahl = ({Wahl? wahl, Knoten? umhaengen, bool anderer});

/// Keine Wahl: so öffnet der Abschnitt ohne Vorwahl.
const Abschnittswahl keineAbschnittswahl = (wahl: null, umhaengen: null, anderer: false);

/// Schlüssel eines Kästchens über Neuaufbauten hinweg.
typedef Kaestchenschluessel = ({Kaestchenart art, String anzeigetext, Uebertragsziel? ziel});

/// Ein angebotenes Kästchen mit seinem Schlüssel; [eingerueckt] steht es unter
/// „Kein Übertrag“.
typedef Abschnittskaestchen = ({
  Kaestchenschluessel schluessel,
  Kaestchenangebot angebot,
  bool eingerueckt,
});

/// Ob die Zeile mit [z] im Zeilendialog den Abschnitt „Übertrag“ zeigt statt
/// der Felder: bei einem möglichen oder mehrdeutigen Paar, bei gleichem
/// Stichwort, wie früher und bei gleichem Umsatz – nicht, wenn sie als
/// bereits erfasst gilt.
bool mitUebertragsabschnitt(Zuordnung z) =>
    z.status != Importstatus.bereitsErfasst && z.halt != Halt.keiner;

/// Was an [z] eine getroffene Wahl ungültig macht: Halt, Kandidaten, der
/// zugeteilte Kandidat und die Treffer gleichen Umsatzes. Ändert er sich,
/// beginnt die Wahl neu.
String abschnittsstand(Zuordnung z) {
  String knoten(Knoten? k) => k == null ? '-' : '${k.art.name}${k.id}';
  final zuteilung = z.zuteilung;
  return [
    z.halt.name,
    knoten(zuteilung?.kandidat),
    for (final k in zuteilung?.kandidaten ?? const <Knoten>[]) knoten(k),
    '|',
    for (final k in z.gleicherUmsatz) knoten(k),
  ].join(' ');
}

/// Die Wahl, mit der der Abschnitt an [z] öffnet: bei einem möglichen Paar
/// das vorgewählte Ziel am zugeteilten Kandidaten, sonst keine.
Abschnittswahl abschnittsvorwahl(Uebertragslage lage, Map<int, Zuordnung> alle, Zuordnung z) {
  if (z.halt != Halt.moeglich) return keineAbschnittswahl;
  final ziel = vorwahlZeilendialog(lage, alle, z.zeileId).ziel;
  if (ziel == null) return keineAbschnittswahl;
  final kandidat = z.zuteilung?.kandidat;
  return (wahl: _wahlFuer(lage, z, ziel, kandidat), umhaengen: null, anderer: false);
}

/// Eine neue Wahl des Ziels [ziel] mit vorbelegten Pflichtfeldern.
Wahl _wahlFuer(Uebertragslage lage, Zuordnung z, Uebertragsziel ziel, Knoten? kandidat) {
  final p = pflichtfelder(lage, z, ziel, kandidat: kandidat);
  return (
    ziel: ziel,
    kandidat: kandidat,
    gegenkonto: p.gegenkontoVorbelegt,
    kategorie: p.kategorieAusRegel,
    // Nur die geöffnete Zeile merkt sich, dass sie kein Übertrag ist.
    keinUebertragAn: ziel == Uebertragsziel.keinUebertrag ? z.zeileId : null,
  );
}

/// Die Kästchen zur vollständigen Wahl [w] an [z] in der Reihenfolge der
/// Anzeige: am Paar das der Abgangsseite vor dem der Zugangsseite, nach „Kein
/// Übertrag“ an einer früheren Umbuchung das Kästchen „nie als Übertrag“.
List<Abschnittskaestchen> kaestchenZurWahl(
    Uebertragslage lage, Map<int, Zuordnung> alle, Zuordnung z, Wahl w) {
  if (!wahlVollstaendig(lage, z, w)) return const [];
  Abschnittskaestchen eintrag(Kaestchenangebot k, {bool eingerueckt = false}) => (
        schluessel: (art: k.art, anzeigetext: k.anzeigetext, ziel: w.ziel),
        angebot: k,
        eingerueckt: eingerueckt,
      );
  final paar = z.halt == Halt.moeglich || z.halt == Halt.mehrdeutig;
  if (paar && (w.ziel == Uebertragsziel.umschichten || w.ziel == Uebertragsziel.sparrate)) {
    final kandidat = w.kandidat ?? z.zuteilung!.kandidat!;
    final (:ab, :zu) = seitenVon(lage, (art: Knotenart.zeile, id: z.zeileId), kandidat);
    final abgang = kaestchenAbgang(lage, alle, ab, zu, w.ziel, kategorie: w.kategorie);
    final zugang = kaestchenZugang(lage, alle,
        zu: zu, gegenkonto: _konto(lage, ab), anlass: Kaestchenanlass.paarwahl, ab: ab);
    return [
      if (abgang != null) eintrag(abgang),
      if (zugang != null) eintrag(zugang),
    ];
  }
  if (z.halt == Halt.wieFrueher && w.ziel == Uebertragsziel.keinUebertrag) {
    final nie = kaestchenNieUebertrag(lage, alle, z.zeileId,
        kategorie: z.kategorie ?? z.stichwort?.kategorie ?? '', nachKeinUebertrag: true);
    return [if (nie != null) eintrag(nie, eingerueckt: true)];
  }
  return const [];
}

/// Das Konto einer Seite.
int _konto(Uebertragslage lage, Knoten k) => switch (k.art) {
      Knotenart.zeile => lage.zeilen.firstWhere((z) => z.id == k.id).kontoId,
      Knotenart.buchung => lage.buchungen.firstWhere((b) => b.id == k.id).kontoId,
      Knotenart.zahlung => lage.zahlungen.firstWhere((z) => z.id == k.id).kontoId,
    };

/// Lage und Einordnung, mit denen ein Dialog zeichnet.
typedef Uebertragsstand = ({Uebertragslage lage, Map<int, Zuordnung> alle});

/// Abschnitt „Übertrag“ des Zeilendialogs; meldet Wahl und Haken der
/// Kästchen nach oben. Steht die Zeile nicht mehr in der Einordnung, bleibt er
/// leer.
class Uebertragsabschnitt extends ConsumerWidget {
  const Uebertragsabschnitt({
    super.key,
    required this.zeileId,
    required this.wahl,
    required this.onWahl,
    required this.kaestchen,
    required this.onKaestchen,
    this.gesperrt = false,
    this.stand,
  });

  final int zeileId;
  final Abschnittswahl wahl;
  final ValueChanged<Abschnittswahl> onWahl;

  /// Die Haken, die der Nutzer gesetzt oder entfernt hat; ohne Eintrag gilt
  /// die Vorwahl des Kästchens.
  final Map<Kaestchenschluessel, bool> kaestchen;
  final void Function(Kaestchenschluessel, bool) onKaestchen;

  /// Solange der Dialog schreibt, lässt der Abschnitt keine Wahl zu und
  /// öffnet „Überträge prüfen“ nicht.
  final bool gesperrt;

  /// Womit der Abschnitt zeichnet: der Stand, den der Dialog zuletzt geladen
  /// hat – so bleibt er stehen, während eine Quelle lädt oder einen Fehler
  /// hat. Ohne ihn gilt, was die Anbieter gerade liefern.
  final Uebertragsstand? stand;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lagewert = ref.watch(uebertragslageProvider);
    final einordnung = ref.watch(einordnungProvider);
    final belege = ref.watch(belegquellenProvider);
    final lage = stand?.lage ?? lagewert.value;
    final alle = stand?.alle ?? einordnung.value;
    final z = alle?[zeileId];
    if (lage == null || alle == null || z == null) return const SizedBox.shrink();
    return _Abschnittsinhalt(
      // Ändert sich die Lage der Zeile, beginnt auch der gewählte Umsatz neu.
      key: ValueKey(abschnittsstand(z)),
      lage: lage,
      alle: alle,
      z: z,
      konten: ref.watch(kontenProvider).value ?? const [],
      belege: belege.isLoading || belege.hasError ? null : belege.value,
      // „Überträge prüfen“ öffnet nur mit geladenen Werten.
      sammelBereit: !lagewert.isLoading &&
          !lagewert.hasError &&
          !einordnung.isLoading &&
          !einordnung.hasError,
      wahl: wahl,
      onWahl: onWahl,
      kaestchen: kaestchen,
      onKaestchen: onKaestchen,
      gesperrt: gesperrt,
    );
  }
}

class _Abschnittsinhalt extends StatefulWidget {
  const _Abschnittsinhalt({
    super.key,
    required this.lage,
    required this.alle,
    required this.z,
    required this.konten,
    required this.belege,
    required this.sammelBereit,
    required this.wahl,
    required this.onWahl,
    required this.kaestchen,
    required this.onKaestchen,
    required this.gesperrt,
  });

  final Uebertragslage lage;
  final Map<int, Zuordnung> alle;
  final Zuordnung z;
  final List<KontoZeile> konten;

  /// Die Steuerbelege zu Buchungen und Zahlungen; null, solange sie laden oder
  /// nicht lesbar sind.
  final Belegquellen? belege;
  final bool sammelBereit;
  final Abschnittswahl wahl;
  final ValueChanged<Abschnittswahl> onWahl;
  final Map<Kaestchenschluessel, bool> kaestchen;
  final void Function(Kaestchenschluessel, bool) onKaestchen;
  final bool gesperrt;

  @override
  State<_Abschnittsinhalt> createState() => _AbschnittsinhaltState();
}

class _AbschnittsinhaltState extends State<_Abschnittsinhalt> {
  /// Der Umsatz in „Passt zu“, solange noch kein Ziel gewählt ist; danach
  /// trägt ihn die Wahl.
  late Knoten? _kandidat = widget.wahl.wahl?.kandidat ??
      (widget.z.halt == Halt.moeglich ? widget.z.zuteilung?.kandidat : null);

  Uebertragslage get _lage => widget.lage;
  Zuordnung get _z => widget.z;
  bool get _paar => _z.halt == Halt.moeglich || _z.halt == Halt.mehrdeutig;
  Knoten? get _gewaehlterKandidat => widget.wahl.wahl?.kandidat ?? _kandidat;
  bool get _frei => !widget.gesperrt;

  void _waehle(Wahl? w) => widget.onWahl((wahl: w, umhaengen: null, anderer: false));

  void _kandidatWaehlen(Knoten? k) {
    setState(() => _kandidat = k);
    final w = widget.wahl.wahl;
    if (w == null || k == null) return;
    final ziele = zieleFuer(_lage, widget.alle, _z.zeileId, kandidat: k);
    // Gilt das gewählte Ziel am neuen Umsatz nicht, beginnt die Wahl neu;
    // sonst bleiben die Felder, die schon einen Wert tragen.
    if (!ziele.contains(w.ziel)) return _waehle(null);
    final neu = _wahlFuer(_lage, _z, w.ziel, k);
    _waehle((
      ziel: w.ziel,
      kandidat: k,
      gegenkonto: w.gegenkonto ?? neu.gegenkonto,
      kategorie: w.kategorie ?? neu.kategorie,
      keinUebertragAn: neu.keinUebertragAn,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    if (_z.halt == Halt.gleicherUmsatz) return _gleicherUmsatz(context);

    final w = widget.wahl.wahl;
    final kandidat = _gewaehlterKandidat;
    final ziele = zieleFuer(_lage, widget.alle, _z.zeileId, kandidat: kandidat);
    final vorwahl = vorwahlZeilendialog(_lage, widget.alle, _z.zeileId);
    final karte = _paar && kandidat != null
        ? kreditkarteVorAnfang(_lage, _z.zeileId, kandidat)
        : null;
    final satz = _paar && w == null ? vorwahl.satz : null;
    final kaestchen = w == null
        ? const <Abschnittskaestchen>[]
        : kaestchenZurWahl(_lage, widget.alle, _z, w);
    final unten = [
      for (final k in kaestchen)
        if (!k.eingerueckt) k,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Übertrag', style: text.titleSmall?.copyWith(color: AppFarben.textPrimaer)),
        const SizedBox(height: Mass.abstand8),
        if (_paar) ...[
          Text(statussatz(_lage, _z), style: sekundaer),
          const SizedBox(height: Mass.abstand16),
          _passtZu(kandidat),
          const SizedBox(height: Mass.abstand16),
          if (karte != null) ...[
            Hinweisband(typ: StatusTyp.info, text: kreditkartentext(_lage.konto(karte)!.name)),
            const SizedBox(height: Mass.abstand16),
          ],
        ] else ...[
          Hinweisband(typ: StatusTyp.warnung, text: haltband(_lage, _z)),
          const SizedBox(height: Mass.abstand16),
        ],
        if (satz != null) ...[
          Text(hinweissatztext(satz), style: sekundaer),
          const SizedBox(height: Mass.abstand8),
        ],
        RadioGroup<Uebertragsziel>(
          groupValue: w?.ziel,
          onChanged: (ziel) {
            if (ziel != null) _waehle(_wahlFuer(_lage, _z, ziel, kandidat));
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final ziel in ziele) ...[
                RadioListTile<Uebertragsziel>(
                  value: ziel,
                  enabled: _frei,
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(zieltext[ziel]!, style: text.bodyMedium),
                ),
                if (w != null && w.ziel == ziel) ...[
                  _zumZiel(context, w),
                  for (final k in kaestchen)
                    if (k.eingerueckt) _kaestchenzeile(k),
                ],
              ],
            ],
          ),
        ),
        if (unten.isNotEmpty) ...[
          const Divider(height: Mass.abstand24),
          for (final k in unten) _kaestchenzeile(k),
        ],
        if (vorwahl.sammeldialogWaehltVor) ...[
          const SizedBox(height: Mass.abstand16),
          Hinweisband(
            typ: StatusTyp.info,
            text: sammelverweis(vorwahl.anzahlInGruppe),
            aktion: uebertraegePruefenTitel,
            onAktion: widget.sammelBereit && _frei ? _sammeldialog : null,
          ),
        ],
        const SizedBox(height: Mass.abstand20),
      ],
    );
  }

  /// Schließt den Zeilendialog ohne Änderung und öffnet „Überträge prüfen“.
  void _sammeldialog() {
    final navigator = Navigator.of(context);
    navigator.pop();
    unawaited(zeigeUebertraegePruefen(navigator.context));
  }

  /// Das Feld „Passt zu“: geschlossen einzeilig, offen jeder Umsatz ganz.
  Widget _passtZu(Knoten? kandidat) {
    final kandidaten = _z.zuteilung?.kandidaten ?? const <Knoten>[];
    return DropdownButtonFormField<Knoten>(
      isExpanded: true,
      icon: const Icon(Icons.keyboard_arrow_down, size: 20),
      initialValue: kandidat,
      hint: const Text('Bitte wählen'),
      decoration: const InputDecoration(labelText: 'Passt zu'),
      selectedItemBuilder: (_) => [
        for (final k in kandidaten)
          Text(bewegungstext(_lage, k), maxLines: 1, overflow: TextOverflow.ellipsis),
      ],
      items: [
        for (final k in kandidaten)
          DropdownMenuItem(value: k, child: Text(bewegungstext(_lage, k))),
      ],
      onChanged: _frei ? _kandidatWaehlen : null,
    );
  }

  /// Unter dem gewählten Ziel, eingerückt: seine Pflichtfelder und, sobald die
  /// Wahl vollständig ist, der Satz zur Wirkung und der zu einem Steuerbeleg,
  /// dessen Verbindung sich dabei löst.
  Widget _zumZiel(BuildContext context, Wahl w) {
    final text = Theme.of(context).textTheme;
    final klein = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final p = pflichtfelder(_lage, _z, w.ziel, kandidat: w.kandidat);
    final angabe = wirkungszeile(_lage, _z, w);
    final belegtext = belegVerbindungText(wirkung(_lage, _z, w), widget.belege);
    final konten = {for (final k in widget.konten) k.id: k};
    return Padding(
      padding: const EdgeInsets.only(left: Mass.abstand32, bottom: Mass.abstand8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (p.gegenkonten.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: Mass.abstand8),
              child: Gegenkontofeld(
                angebot: (
                  konten: [
                    for (final id in p.gegenkonten) ?konten[id],
                  ],
                  // Gesperrt lässt das Feld keine Wahl zu.
                  gesperrt: !_frei,
                ),
                wert: w.gegenkonto,
                hinweis: kontoWaehlenText,
                onChanged: (id) => _waehle((
                  ziel: w.ziel,
                  kandidat: w.kandidat,
                  gegenkonto: id,
                  kategorie: w.kategorie,
                  keinUebertragAn: w.keinUebertragAn,
                )),
              ),
            ),
          if (p.kategoriePflicht)
            Padding(
              padding: const EdgeInsets.only(top: Mass.abstand8),
              child: DropdownButtonFormField<String>(
                // Eine neue Wahl von außen baut das Feld neu.
                key: ValueKey((w.ziel, w.kandidat, w.kategorie)),
                isExpanded: true,
                icon: const Icon(Icons.keyboard_arrow_down, size: 20),
                initialValue: w.kategorie,
                hint: const Text('Bitte wählen'),
                decoration: InputDecoration(
                  labelText: 'Kategorie der Sparrate',
                  helperText: w.kategorie == null ? kategorieWaehlenText : null,
                  helperStyle: klein,
                ),
                items: [
                  for (final k in p.kategorien)
                    DropdownMenuItem(
                      value: k,
                      child: Text(k, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: _frei
                    ? (k) => _waehle((
                          ziel: w.ziel,
                          kandidat: w.kandidat,
                          gegenkonto: w.gegenkonto,
                          kategorie: k,
                          keinUebertragAn: w.keinUebertragAn,
                        ))
                    : null,
              ),
            ),
          if (angabe != null)
            Padding(
              padding: const EdgeInsets.only(top: Mass.abstand4),
              child: Text(wirkungssatz(_lage, angabe), style: klein),
            ),
          if (belegtext != null)
            Padding(
              padding: const EdgeInsets.only(top: Mass.abstand4),
              child: Text(belegtext, style: klein),
            ),
        ],
      ),
    );
  }

  Widget _kaestchenzeile(Abschnittskaestchen k) {
    final angehakt = widget.kaestchen[k.schluessel] ?? k.angebot.vorgewaehlt;
    return Kaestchenzeile(
      titel: kaestchenTitel(_lage, k.angebot),
      satz: kaestchenUntertitel(_lage, k.angebot, angehakt: angehakt),
      angehakt: angehakt,
      eingerueckt: k.eingerueckt,
      onChanged: _frei ? (v) => widget.onKaestchen(k.schluessel, v) : null,
    );
  }

  /// Die Frage bei gleichem Umsatz auf einem anderen Konto: je Treffer „Ja
  /// …“ mit dem Datum, das er bekäme, zuletzt „Nein …“.
  Widget _gleicherUmsatz(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final zeile = _lage.zeilen.firstWhere((x) => x.id == _z.zeileId);
    final treffer = _z.gleicherUmsatz;
    final umhaengen = widget.wahl.umhaengen;
    // „Nein …“ steht hinter allen Treffern.
    final nein = treffer.length;
    final gewaehlt = umhaengen != null
        ? treffer.indexOf(umhaengen)
        : widget.wahl.anderer
            ? nein
            : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          gleicherUmsatzFrage(_lage, _z),
          style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
        ),
        const SizedBox(height: Mass.abstand8),
        RadioGroup<int>(
          groupValue: gewaehlt != null && gewaehlt >= 0 ? gewaehlt : null,
          onChanged: (i) {
            if (i == null) return;
            widget.onWahl(i == nein
                ? (wahl: null, umhaengen: null, anderer: true)
                : (wahl: null, umhaengen: treffer[i], anderer: false));
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, t) in treffer.indexed) ...[
                RadioListTile<int>(
                  value: i,
                  enabled: _frei,
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(umhaengenText(_lage, t, zeile.kontoId), style: text.bodyMedium),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: Mass.abstand32, bottom: Mass.abstand8),
                  child: Text(
                    umhaengenDatum(_lage, t, zeile.datum),
                    style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                  ),
                ),
              ],
              RadioListTile<int>(
                value: nein,
                enabled: _frei,
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(anderesUmsatzText, style: text.bodyMedium),
              ),
            ],
          ),
        ),
        const SizedBox(height: Mass.abstand20),
      ],
    );
  }
}

/// Eine Zeile mit Kästchen, Titel und genau einem Satz darunter;
/// [eingerueckt] steht sie 32 weiter rechts unter einem Ziel.
class Kaestchenzeile extends StatelessWidget {
  const Kaestchenzeile({
    super.key,
    required this.titel,
    required this.satz,
    required this.angehakt,
    required this.onChanged,
    this.eingerueckt = false,
  });

  final String titel, satz;
  final bool angehakt, eingerueckt;

  /// Ohne Rückruf ist das Kästchen gesperrt.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final onChanged = this.onChanged;
    return CheckboxListTile(
      value: angehakt,
      dense: true,
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: EdgeInsets.only(left: eingerueckt ? Mass.abstand32 : 0),
      title: Text(titel, style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer)),
      subtitle: Text(satz, style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer)),
      onChanged: onChanged == null ? null : (v) => onChanged(v ?? false),
    );
  }
}
