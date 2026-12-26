import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../app/sicherung.dart' show Sicherung;
import '../../app/sicherungslauf.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart' show KontoZeile;
import '../../data/kredite_repository.dart' show gezahltVonGemeinsam;
import '../../data/kontoimport_repository.dart';
import '../../domain/kontoimport/kontoimport.dart' show Importziel;
import '../../domain/kontoimport/stichwortkaestchen.dart';
import '../../domain/kontoimport/uebertragswahl.dart';
import '../../domain/kontoimport/zuordnung_konten.dart';
import '../design/tokens.dart';
import '../kredite/kredite_anbieter.dart';
import '../steuer/steuer_anbieter.dart' show Belegquellen, belegquellenProvider;
import '../vertraege/vertraege_anbieter.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/hinweisband.dart';
import '../widgets/status_chip.dart';
import 'gegenkontofeld.dart';
import 'haushaltsbuch_anbieter.dart';
import 'kaestchentexte.dart';
import 'konten_anbieter.dart';
import 'kontoimport_anbieter.dart';
import 'uebertrag_abschnitt.dart';
import 'uebertragslage_anbieter.dart';
import 'uebertragstexte.dart';

/// Breite der Felder rechts in einem Eintrag.
const _feldbreite = 320.0;

/// Ob Lage und Einordnung geladen sind: ein Wert, kein Laden, kein Fehler.
bool _geladen(AsyncValue<Object?> wert) => wert.hasValue && !wert.isLoading && !wert.hasError;

/// Öffnet „Überträge prüfen“ über allen offenen Überträgen aller Konten,
/// unabhängig von Filter und Ansicht. Sind Lage oder Einordnung nicht geladen
/// oder gibt es keine Gruppe, öffnet sie nichts. Kehrt zurück, wenn der
/// Dialog geschlossen ist.
Future<void> zeigeUebertraegePruefen(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final lage = container.read(uebertragslageProvider);
  final alle = container.read(einordnungProvider);
  if (!_geladen(lage) || !_geladen(alle)) return;
  if (sammeldialog(lage.requireValue, alle.requireValue).isEmpty) return;
  await showDialog<void>(context: context, builder: (_) => const UebertraegeDialog());
}

/// Holt die Einordnung aus frischen Quellen: Jede Quelle der Lage und der
/// Importliste, die Importzeilen, Verlauf, Buchungen, Zahlungen, Stichwörter,
/// Verträge oder Kredite liest, lädt neu, und erst wenn jede davon wieder einen Wert
/// hat, wird die Einordnung gelesen. Die abgeleiteten Anbieter selbst
/// rechnen beim Neuladen sofort aus dem alten Wert – auf sie allein zu warten
/// lieferte die alte Einordnung. Wirft, wenn eine Quelle oder die Einordnung
/// einen Fehler hat.
Future<Map<int, Zuordnung>> frischeEinordnung(WidgetRef ref) async {
  final warten = <Future<void>>[];
  final abmelden = <void Function()>[];
  void frisch<T>(ProviderBase<AsyncValue<T>> anbieter) {
    ref.invalidate(anbieter);
    final fertig = Completer<void>();
    final abo = ref.listenManual<AsyncValue<T>>(anbieter, (_, wert) {
      if (fertig.isCompleted) return;
      if (wert.hasError) {
        fertig.completeError(wert.error!, wert.stackTrace);
      } else if (wert.hasValue && !wert.isLoading) {
        fertig.complete();
      }
    }, fireImmediately: true);
    abmelden.add(abo.close);
    warten.add(fertig.future);
  }

  frisch(importzeilenProvider);
  frisch(importverlaufProvider);
  frisch(buchungenProvider);
  frisch(alleZahlungenProvider);
  frisch(stichwortzeilenProvider);
  // Die Übersichten der Verträge und Kredite sind aus Strömen abgeleitet:
  // Neu geladen werden deren Quellen, sonst sähe die Einordnung etwa einen
  // eben gelöschten Vertrag noch.
  vertragsquellen.forEach(frisch);
  kreditquellen.forEach(frisch);
  frisch(vertragsuebersichtProvider);
  frisch(kredituebersichtProvider);
  frisch(gueltigerVerlaufProvider);
  try {
    await Future.wait(warten);
  } finally {
    for (final ab in abmelden) {
      ab();
    }
  }
  final einordnung = ref.read(einordnungProvider);
  if (einordnung.hasError) {
    Error.throwWithStackTrace(einordnung.error!, einordnung.stackTrace ?? StackTrace.current);
  }
  return einordnung.requireValue;
}

/// Ein Eintrag über Neuaufbauten hinweg: seine Zeile, sein Umsatz am Paar und
/// seine Art.
typedef _Eintragsschluessel = ({int zeileId, Knoten? kandidat, Eintragsart art});

_Eintragsschluessel _schluesselVon(Sammeleintrag e) =>
    (zeileId: e.zeileId, kandidat: e.kandidat, art: e.gruppe.art);

/// Der Haken eines Kästchens am Gruppenende: je Gruppe gemerkt, in der Gruppe
/// nach Art, Anzeigetext und Ziel – er bleibt, wenn sich nur der Inhalt des
/// Kästchens ändert.
typedef _Hakenschluessel = ({Gruppenschluessel gruppe, Kaestchenschluessel kaestchen});

_Hakenschluessel _hakenschluessel(
        Sammelgruppe g, Kaestchenangebot erstes, Uebertragsziel ziel) =>
    (
      gruppe: g.schluessel,
      kaestchen: (art: erstes.art, anzeigetext: erstes.anzeigetext, ziel: ziel),
    );

/// Ein Kästchen am Ende einer Gruppe: [erstes] für den Titel, [angebot] mit
/// der ganzen Gruppe für den Satz, [art] und [ziel] für das Anwenden,
/// [eintraege] die Zeilen, für die es gilt.
typedef _Gruppenhaken = ({
  _Hakenschluessel schluessel,
  Kaestchenangebot erstes,
  Kaestchenangebot angebot,
  Kaestchenart art,
  Uebertragsziel ziel,
  List<int> eintraege,
  bool vorgewaehlt,
});

Knoten _zeilenknoten(int id) => (art: Knotenart.zeile, id: id);

/// Das Konto einer Seite.
int _konto(Uebertragslage lage, Knoten k) => switch (k.art) {
      Knotenart.zeile => lage.zeilen.firstWhere((z) => z.id == k.id).kontoId,
      Knotenart.buchung => lage.buchungen.firstWhere((b) => b.id == k.id).kontoId,
      Knotenart.zahlung => lage.zahlungen.firstWhere((z) => z.id == k.id).kontoId,
    };

/// Eine neue Wahl des Ziels [ziel] am Eintrag [e] mit vorbelegten
/// Pflichtfeldern; „Kein Übertrag“ trifft die Zeile des Eintrags.
Wahl _wahlFuer(Uebertragslage lage, Zuordnung z, Sammeleintrag e, Uebertragsziel ziel,
    Knoten? kandidat) {
  final p = pflichtfelder(lage, z, ziel, kandidat: kandidat);
  return (
    ziel: ziel,
    kandidat: kandidat,
    gegenkonto: p.gegenkontoVorbelegt,
    kategorie: p.kategorieAusRegel,
    keinUebertragAn: ziel == Uebertragsziel.keinUebertrag ? e.zeileId : null,
  );
}

/// Die Kästchen am Ende der Gruppe [g]: zu „Umschichten“ und „Sparrate“ die
/// der Gruppe, nach „Kein Übertrag“ in einer Gruppe ohne anderen Auszug das
/// Kästchen „nie als Übertrag“ je Text einmal.
List<_Gruppenhaken> _gruppenhaken(Uebertragslage lage, Map<int, Zuordnung> alle, Sammelgruppe g,
    Map<int, Wahl> wahlen) {
  final haken = <_Gruppenhaken>[
    for (final gk in kaestchenAmGruppenende(lage, alle, g, wahlen))
      (
        schluessel: _hakenschluessel(g, gk.erstes, gk.ziel),
        erstes: gk.erstes,
        angebot: mitGruppe(gk),
        art: gk.erstes.art,
        ziel: gk.ziel,
        eintraege: gk.eintraege,
        vorgewaehlt: gk.vorgewaehlt,
      ),
  ];
  if (g.schluessel.art != Eintragsart.andererAuszug) return haken;
  final nie = <String, ({Kaestchenangebot erstes, List<int> eintraege})>{};
  for (final e in g.eintraege) {
    final w = wahlen[e.zeileId];
    final z = alle[e.zeileId];
    if (w == null || z == null || w.ziel != Uebertragsziel.keinUebertrag) continue;
    if (!wahlVollstaendig(lage, z, w)) continue;
    final k = _nieAngebot(lage, alle, z);
    if (k == null) continue;
    nie.putIfAbsent(k.anzeigetext, () => (erstes: k, eintraege: <int>[])).eintraege.add(e.zeileId);
  }
  for (final (:erstes, :eintraege) in nie.values) {
    haken.add((
      schluessel: _hakenschluessel(g, erstes, Uebertragsziel.keinUebertrag),
      erstes: erstes,
      angebot: erstes,
      art: erstes.art,
      ziel: Uebertragsziel.keinUebertrag,
      eintraege: eintraege,
      vorgewaehlt: erstes.vorgewaehlt,
    ));
  }
  return haken;
}

/// Das Kästchen „nie als Übertrag“ nach „Kein Übertrag“ an der Zeile [z].
Kaestchenangebot? _nieAngebot(Uebertragslage lage, Map<int, Zuordnung> alle, Zuordnung z) =>
    kaestchenNieUebertrag(lage, alle, z.zeileId,
        kategorie: z.kategorie ?? z.stichwort?.kategorie ?? '', nachKeinUebertrag: true);

/// Der Sammeldialog „Überträge prüfen“: alle offenen Überträge aller Konten
/// in Gruppen, je Eintrag ein Ziel, am Gruppenende die Kästchen. „Übernehmen“
/// legt zuerst eine Sicherung an und wendet dann jeden gewählten Eintrag für
/// sich an; was sich inzwischen geändert hat, überspringt es.
class UebertraegeDialog extends ConsumerStatefulWidget {
  const UebertraegeDialog({super.key});

  @override
  ConsumerState<UebertraegeDialog> createState() => _UebertraegeDialogState();
}

class _UebertraegeDialogState extends ConsumerState<UebertraegeDialog> {
  final _formular = GlobalKey<FormState>();

  /// Die Wahl je Eintrag; ein Eintrag ohne Schlüssel hier bekommt beim ersten
  /// Zeichnen seine Vorwahl.
  final _wahlen = <_Eintragsschluessel, Wahl?>{};

  /// Die Wahl, mit der ein Eintrag geöffnet hat – solange er sie trägt,
  /// steht der Hinweis zur Vorwahl nach Betrag.
  final _vorwahlen = <_Eintragsschluessel, Wahl?>{};

  /// Der Umsatz in „Passt zu“ eines mehrdeutigen Eintrags ohne Ziel.
  final _kandidaten = <_Eintragsschluessel, Knoten?>{};

  /// Die Haken, die der Nutzer gesetzt oder entfernt hat; ohne Eintrag gilt
  /// die Vorwahl des Kästchens.
  var _haken = <_Hakenschluessel, bool>{};

  /// Sicherung und Anwenden laufen: Felder und Knöpfe sind gesperrt.
  bool _wendetAn = false;

  /// Mindestens ein Eintrag ist in diesem Dialog angewendet.
  bool _angewendet = false;

  /// Wie viele Einträge das letzte Anwenden übersprungen hat.
  int _uebersprungen = 0;

  String? _fehler;

  /// Der letzte geladene Wert von Lage und Einordnung: Lädt eine von beiden
  /// neu oder hat einen Fehler, bleibt er stehen.
  Uebertragslage? _lage;
  Map<int, Zuordnung>? _einordnung;

  /// Ob der Umsatz [k] unter den Kandidaten der Zeile des Eintrags [e] steht.
  bool _istKandidat(Map<int, Zuordnung> alle, Sammeleintrag e, Knoten k) =>
      (alle[e.zeileId]?.zuteilung?.kandidaten ?? const <Knoten>[]).contains(k);

  /// Die Wahl des Eintrags [e]; beim ersten Mal seine Vorwahl. Steht der in
  /// „Passt zu“ gewählte Umsatz nicht mehr unter den Kandidaten der Zeile –
  /// etwa weil ein anderer Eintrag ihn schon gebucht hat –, gilt er als nicht
  /// gewählt, und das Ziel dazu ist verworfen.
  Wahl? _wahl(Uebertragslage lage, Map<int, Zuordnung> alle, Sammeleintrag e) {
    final s = _schluesselVon(e);
    if (_wahlen.containsKey(s)) {
      final w = _wahlen[s];
      if (e.kandidat == null && w?.kandidat != null && !_istKandidat(alle, e, w!.kandidat!)) {
        _wahlen[s] = null;
        _kandidaten.remove(s);
        return null;
      }
      return w;
    }
    final z = alle[e.zeileId];
    final vorwahl = e.vorwahl;
    final w = z == null || vorwahl == null ? null : _wahlFuer(lage, z, e, vorwahl, e.kandidat);
    _wahlen[s] = w;
    _vorwahlen[s] = w;
    return w;
  }

  /// Der gewählte Umsatz des Eintrags: am Paar sein Kandidat, bei einem
  /// mehrdeutigen der in „Passt zu“, solange er unter den Kandidaten der Zeile
  /// steht.
  Knoten? _kandidat(Map<int, Zuordnung> alle, Sammeleintrag e) {
    if (e.kandidat case final k?) return k;
    final s = _schluesselVon(e);
    final k = _wahlen[s]?.kandidat ?? _kandidaten[s];
    if (k == null || _istKandidat(alle, e, k)) return k;
    _kandidaten.remove(s);
    return null;
  }

  /// Die Wahl je Zeile aller Einträge der Gruppen.
  Map<int, Wahl?> _wahlenJeZeile(
          Uebertragslage lage, Map<int, Zuordnung> alle, List<Sammelgruppe> gruppen) =>
      {
        for (final g in gruppen)
          for (final e in g.eintraege) e.zeileId: _wahl(lage, alle, e),
      };

  /// Die Kästchen am Ende jeder Gruppe, in der Reihenfolge der Gruppen.
  List<List<_Gruppenhaken>> _alleHaken(Uebertragslage lage, Map<int, Zuordnung> alle,
      List<Sammelgruppe> gruppen, Map<int, Wahl?> wahlen) {
    final vollstaendig = <int, Wahl>{
      for (final MapEntry(key: id, value: w) in wahlen.entries) id: ?w,
    };
    return [for (final g in gruppen) _gruppenhaken(lage, alle, g, vollstaendig)];
  }

  /// Die Kästchen aller Gruppen je Art, Anzeigetext und Ziel.
  Map<Kaestchenschluessel, List<_Gruppenhaken>> _gleicheKaestchen(
      List<List<_Gruppenhaken>> haken) {
    final gleiche = <Kaestchenschluessel, List<_Gruppenhaken>>{};
    for (final liste in haken) {
      for (final h in liste) {
        gleiche.putIfAbsent(h.schluessel.kaestchen, () => []).add(h);
      }
    }
    return gleiche;
  }

  /// Ob zwei Kästchen dasselbe schreiben.
  static bool _gleicherInhalt(_Gruppenhaken a, _Gruppenhaken b) =>
      a.erstes.stichwort == b.erstes.stichwort && a.erstes.vertrag == b.erstes.vertrag;

  /// Der Haken von [h] ohne Blick auf andere, die Verschiedenes schreiben:
  /// gesetzt, sonst der eines Kästchens einer anderen Gruppe, das dasselbe
  /// schreibt, sonst die Vorwahl – sie gilt nur, wenn kein gleiches Kästchen
  /// Verschiedenes schreibt.
  bool _eigenerHaken(_Gruppenhaken h, List<_Gruppenhaken> gleiche) {
    if (_haken[h.schluessel] case final v?) return v;
    for (final x in gleiche) {
      if (_gleicherInhalt(x, h) && _haken[x.schluessel] != null) return _haken[x.schluessel]!;
    }
    return h.vorgewaehlt && gleiche.every((x) => _gleicherInhalt(x, h));
  }

  /// Ob [h] angehakt ist. Kästchen zweier Gruppen mit gleicher Art,
  /// gleichem Anzeigetext und Ziel teilen den Haken, wenn sie dasselbe
  /// schreiben; schreiben sie Verschiedenes (dasselbe Stichwort oder derselbe
  /// Vertrag mit verschiedenen Konten), ist höchstens eines angehakt – stehen
  /// zwei davon auf angehakt, gilt keines.
  bool _angehakt(_Gruppenhaken h, Map<Kaestchenschluessel, List<_Gruppenhaken>> gleicheJe) {
    final gleiche = gleicheJe[h.schluessel.kaestchen] ?? [h];
    return _eigenerHaken(h, gleiche) &&
        gleiche.every((x) => _gleicherInhalt(x, h) || !_eigenerHaken(x, gleiche));
  }

  /// Setzt den Haken [h] auf [v], ebenso an den Kästchen, die dasselbe
  /// schreiben; ein Haken nimmt ihn denen weg, die Verschiedenes schreiben.
  void _setzeHaken(
      _Gruppenhaken h, bool v, Map<Kaestchenschluessel, List<_Gruppenhaken>> gleicheJe) {
    setState(() => _haken = {
          ..._haken,
          for (final x in gleicheJe[h.schluessel.kaestchen] ?? [h])
            if (_gleicherInhalt(x, h))
              x.schluessel: v
            else if (v)
              x.schluessel: false,
        });
  }

  /// Setzt die Wahl eines Eintrags und vergisst die Haken der Kästchen, die
  /// danach nicht mehr angeboten werden.
  void _setzeWahl(Sammeleintrag e, Wahl? w) {
    setState(() {
      _wahlen[_schluesselVon(e)] = w;
      _fehler = null;
      final lage = ref.read(uebertragslageProvider).value;
      final alle = ref.read(einordnungProvider).value;
      if (lage == null || alle == null) return;
      final gruppen = sammeldialog(lage, alle);
      final angeboten = {
        for (final liste in _alleHaken(lage, alle, gruppen, _wahlenJeZeile(lage, alle, gruppen)))
          for (final h in liste) h.schluessel,
      };
      _haken = {
        for (final MapEntry(key: k, value: v) in _haken.entries)
          if (angeboten.contains(k)) k: v,
      };
    });
  }

  /// Alle Wahlen und Haken beginnen neu, mit der Vorwahl der neuen Einträge.
  void _neuBeginnen() {
    _wahlen.clear();
    _vorwahlen.clear();
    _kandidaten.clear();
    _haken = {};
  }

  /// Legt die Sicherung an und wendet jeden Eintrag mit vollständiger Wahl in
  /// der Reihenfolge des Anwendens an, jeden für sich und mit frischer
  /// Einordnung. Schließt, wenn nichts übersprungen ist.
  Future<void> _uebernehmen() async {
    final lage0 = ref.read(uebertragslageProvider).value;
    final alle0 = ref.read(einordnungProvider).value;
    if (lage0 == null || alle0 == null) return;
    final gruppen = sammeldialog(lage0, alle0);
    final wahlen = _wahlenJeZeile(lage0, alle0, gruppen);
    final alleHaken = _alleHaken(lage0, alle0, gruppen, wahlen);
    final gleiche = _gleicheKaestchen(alleHaken);
    final haken = [
      for (final liste in alleHaken)
        for (final h in liste)
          if (_angehakt(h, gleiche)) h,
    ];
    // Die Zeilen, deren Wahl beim Drücken vollständig ist und keine Zeile ohne
    // Vertrag als Zahlung übernähme.
    final anwendbarBeimDruecken = <int>{
      for (final e in anwendungsreihenfolge(gruppen))
        if ((wahlen[e.zeileId], alle0[e.zeileId]) case (final w?, final z0?)
            when wahlVollstaendig(lage0, z0, w) &&
                !wirkung(lage0, z0, w).any(_zahlungOhneVertrag))
          e.zeileId,
    };
    setState(() {
      _wendetAn = true;
      _fehler = null;
      _uebersprungen = 0;
    });

    Sicherung? sicherung;
    try {
      sicherung = await ref.read(sicherungslaufProvider.notifier).jetzt();
    } catch (_) {
      sicherung = null;
    }
    if (!mounted) return;
    if (sicherung == null) {
      setState(() {
        _wendetAn = false;
        _fehler = sicherungFehltText;
      });
      return;
    }

    final repo = ref.read(kontoimportRepositoryProvider);
    var uebersprungen = 0;
    // Ein angehaktes Kästchen legt nur der erste Eintrag an, der es schreiben kann.
    final geschrieben = <_Gruppenhaken>{};
    // Ob gerade nach einem geschriebenen Eintrag neu geladen wird: Scheitert
    // das, ist bis dahin gebucht.
    var neuLaden = false;
    try {
      var neu = await frischeEinordnung(ref);
      for (final e in anwendungsreihenfolge(gruppen)) {
        if (!mounted) return;
        final w = wahlen[e.zeileId];
        if (w == null) continue;
        // Ist der Eintrag nach einem früheren nicht mehr gültig, zählt er nur
        // als übersprungen, wenn seine Wahl beim Drücken anwendbar war; eine
        // schon beim Drücken unvollständige Wahl bleibt still liegen.
        if (!eintragNochGueltig(e, neu)) {
          if (anwendbarBeimDruecken.contains(e.zeileId)) uebersprungen++;
          continue;
        }
        final lage = ref.read(uebertragslageProvider).requireValue;
        final z = neu[e.zeileId]!;
        // Eine Wahl, die an der frischen Einordnung nicht vollständig ist oder
        // eine Zeile ohne Vertrag als Zahlung übernähme (der Zeilendialog sperrt
        // dafür seinen Knopf), wird nicht angewendet. War sie beim Drücken
        // anwendbar, hat erst ein früherer Eintrag ihre Lage geändert: Sie ist
        // übersprungen. Sonst bleibt sie still liegen wie ein Eintrag ohne Wahl.
        final vollstaendig = wahlVollstaendig(lage, z, w);
        final aenderungen = vollstaendig ? wirkung(lage, z, w) : const <Bewegungsaenderung>[];
        if (!vollstaendig || aenderungen.any(_zahlungOhneVertrag)) {
          if (anwendbarBeimDruecken.contains(e.zeileId)) uebersprungen++;
          continue;
        }
        final buchen = {
          for (final x in aenderungen)
            if (x.art == Aenderungsart.zeileBuchen || x.art == Aenderungsart.zeileAlsZahlung)
              x.seite.id: _uebernahmeFuer(x),
        };
        final jetzt = <_Gruppenhaken>[];
        final kaestchen = <Kaestchenangebot>[];
        for (final k in _angeboteFuer(lage, neu, e, z, w)) {
          if (_hakenFuer(haken, {...geschrieben, ...jetzt}, e, w, k) case final h?) {
            kaestchen.add(k);
            jetzt.add(h);
          }
        }
        await repo.uebertragSchreiben(
          (aenderungen: aenderungen, buchen: buchen, kaestchen: kaestchen),
          verarbeitetAm: ref.read(stichtagProvider),
        );
        geschrieben.addAll(jetzt);
        if (mounted && !_angewendet) setState(() => _angewendet = true);
        neuLaden = true;
        neu = await frischeEinordnung(ref);
        neuLaden = false;
      }
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _wendetAn = false;
        _uebersprungen = uebersprungen;
        _neuBeginnen();
        _fehler = neuLaden
            ? neuerStandFehltText(fehlerKurz(fehler))
            : 'Die Buchung konnte nicht übernommen werden – es wurde nichts gebucht. '
                '(${fehlerKurz(fehler)})';
      });
      return;
    }
    if (!mounted) return;
    if (uebersprungen == 0) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _wendetAn = false;
      _uebersprungen = uebersprungen;
      _neuBeginnen();
    });
  }

  /// Die Kästchen, die der Eintrag [e] mit der Wahl [w] selbst anlegen
  /// würde, aus seinem eigenen Banktext: das der Zugangsseite vor dem der
  /// Abgangsseite, nach „Kein Übertrag“ das Kästchen „nie als Übertrag“.
  List<Kaestchenangebot> _angeboteFuer(
      Uebertragslage lage, Map<int, Zuordnung> alle, Sammeleintrag e, Zuordnung z, Wahl w) {
    if (w.ziel == Uebertragsziel.umschichten || w.ziel == Uebertragsziel.sparrate) {
      final kandidat = w.kandidat ?? e.kandidat;
      if (kandidat == null) return const [];
      final (:ab, :zu) = seitenVon(lage, _zeilenknoten(e.zeileId), kandidat);
      final abgang = kaestchenAbgang(lage, alle, ab, zu, w.ziel, kategorie: w.kategorie);
      final zugang = kaestchenZugang(lage, alle,
          zu: zu, gegenkonto: _konto(lage, ab), anlass: Kaestchenanlass.paarwahl, ab: ab);
      return [?zugang, ?abgang];
    }
    if (w.ziel == Uebertragsziel.keinUebertrag && e.gruppe.art == Eintragsart.andererAuszug) {
      return [?_nieAngebot(lage, alle, z)];
    }
    return const [];
  }

  /// Das angehakte Kästchen am Gruppenende, das für [e] mit dem Angebot [k]
  /// gilt und noch an keinem früheren Eintrag geschrieben ist; sonst null.
  _Gruppenhaken? _hakenFuer(List<_Gruppenhaken> haken, Set<_Gruppenhaken> geschrieben,
          Sammeleintrag e, Wahl w, Kaestchenangebot k) =>
      haken
          .where((h) =>
              h.art == k.art &&
              h.ziel == w.ziel &&
              h.eintraege.contains(e.zeileId) &&
              !geschrieben.contains(h))
          .firstOrNull;

  /// Die offene Zeile, die die Änderung [x] betrifft; null, wenn sie nicht
  /// mehr in der Importliste steht.
  ImportierteBuchung? _zeileZu(Bewegungsaenderung x) => ref
      .read(kontoimportProvider)
      .value
      ?.zeilen
      .where((b) => b.zeile.id == x.seite.id)
      .firstOrNull;

  /// Ob die Änderung [x] eine offene Zeile als Zahlung übernähme, die keinen
  /// Vertrag hat. Eine Zeile, die fehlt, meldet das Schreiben selbst.
  bool _zahlungOhneVertrag(Bewegungsaenderung x) =>
      x.art == Aenderungsart.zeileAlsZahlung &&
      _zeileZu(x) != null &&
      _zeileZu(x)!.zuordnung == null;

  /// Was aus der offenen Zeile der Änderung [x] wird: Buchung oder Zahlung
  /// mit Typ, Kategorie und Gegenkonto der Änderung.
  Uebernahme _uebernahmeFuer(Bewegungsaenderung x) {
    final b = _zeileZu(x);
    if (b == null) throw ImportzeileFehlt(x.seite.id);
    final zahlung = x.art == Aenderungsart.zeileAlsZahlung;
    return uebernahmeAus(
      importId: b.zeile.id,
      umsatz: b.pruefung.umsatz,
      kategorie: x.kategorie ?? '',
      ziel: zahlung ? Importziel.zahlungen : Importziel.haushaltsbuch,
      typ: x.typ,
      zuordnung: zahlung ? b.zuordnung : null,
      kontoId: b.konto?.id ?? b.zeile.kontoId,
      gegenkontoId: zahlung ? null : x.gegenkontoId,
      gezahltVon: b.konto?.inhaber ?? gezahltVonGemeinsam,
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final lagewert = ref.watch(uebertragslageProvider);
    final einordnung = ref.watch(einordnungProvider);
    // Für die offenen Zeilen, die beim Anwenden gebucht werden.
    ref.watch(kontoimportProvider);
    final konten = ref.watch(kontenProvider).value ?? const <KontoZeile>[];
    // Nur für den Satz zu Steuerbelegen: Laden sie oder sind sie nicht lesbar,
    // fehlt er, und der Dialog geht trotzdem.
    final belegwert = ref.watch(belegquellenProvider);
    final belege = belegwert.isLoading || belegwert.hasError ? null : belegwert.value;
    final lage = _lage = lagewert.value ?? _lage;
    final alle = _einordnung = einordnung.value ?? _einordnung;

    final kinder = <Widget>[const Dialoghinweis(sammeldialogKopf)];
    if (_uebersprungen > 0) {
      kinder.addAll([
        Hinweisband(typ: StatusTyp.info, text: uebersprungenText(_uebersprungen)),
        const SizedBox(height: Mass.abstand8),
      ]);
    }
    var aktiv = false;
    String? fusshinweis;
    if (lage != null && alle != null) {
      final gruppen = sammeldialog(lage, alle);
      final wahlen = _wahlenJeZeile(lage, alle, gruppen);
      final knopf = sammelknopf(lage, alle, wahlen);
      aktiv = knopf.uebernehmenAktiv;
      if (knopf.hatEintraegeOhneWahl) fusshinweis = ohneWahlText;
      final haken = _alleHaken(lage, alle, gruppen, wahlen);
      final gleiche = _gleicheKaestchen(haken);
      for (final (i, g) in gruppen.indexed) {
        kinder.addAll([
          const SizedBox(height: Mass.abstand24),
          Text(
            gruppenkopf(lage, g),
            style: text.titleSmall?.copyWith(color: AppFarben.textPrimaer),
          ),
          const SizedBox(height: Mass.abstand8),
          for (final e in g.eintraege) ...[
            const Divider(height: Mass.abstand16),
            _eintrag(context, lage, alle, konten, belege, e),
          ],
          if (haken[i].isNotEmpty) ...[
            const Divider(height: Mass.abstand24),
            for (final h in haken[i])
              Kaestchenzeile(
                titel: kaestchenTitel(lage, h.erstes),
                satz: kaestchenUntertitel(lage, h.angebot, angehakt: _angehakt(h, gleiche)),
                angehakt: _angehakt(h, gleiche),
                onChanged: _wendetAn ? null : (v) => _setzeHaken(h, v, gleiche),
              ),
          ],
        ]);
      }
    }
    if (_fehler case final fehler?) {
      kinder.add(Padding(
        padding: const EdgeInsets.only(top: Mass.abstand16, bottom: Mass.abstand20),
        child: Text(fehler, style: text.bodySmall?.copyWith(color: AppFarben.statusKritisch)),
      ));
    } else {
      kinder.add(const SizedBox(height: Mass.abstand20));
    }

    final frei = aktiv &&
        !_wendetAn &&
        !lagewert.isLoading &&
        !lagewert.hasError &&
        !einordnung.isLoading &&
        !einordnung.hasError;
    return Dialograhmen(
      titel: uebertraegePruefenTitel,
      formular: _formular,
      breite: 920,
      enterSpeichert: false,
      speichernText: 'Übernehmen',
      onSpeichern: frei ? _uebernehmen : null,
      fusshinweis: fusshinweis,
      abbrechenText: _angewendet ? schliessenText : 'Abbrechen',
      kinder: kinder,
    );
  }

  /// Ein Eintrag: links seine Umsätze, rechts die Felder und genau ein Satz,
  /// dahinter der zu einem Steuerbeleg, dessen Verbindung sich dabei löst;
  /// darunter über die ganze Breite der Hinweis zur Kreditkarte.
  Widget _eintrag(BuildContext context, Uebertragslage lage, Map<int, Zuordnung> alle,
      List<KontoZeile> konten, Belegquellen? belege, Sammeleintrag e) {
    final text = Theme.of(context).textTheme;
    final klein = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final z = alle[e.zeileId];
    if (z == null) return const SizedBox.shrink();
    final s = _schluesselVon(e);
    final w = _wahl(lage, alle, e);
    final kandidat = _kandidat(alle, e);
    final mehrdeutig = e.gruppe.art == Eintragsart.mehrdeutig;
    final zeile = _zeilenknoten(e.zeileId);
    final umsaetze = switch (e.kandidat) {
      final c? => () {
          final (:ab, :zu) = seitenVon(lage, zeile, c);
          return [ab, zu];
        }(),
      null => [zeile],
    };
    final ziele = zieleFuer(lage, alle, e.zeileId, kandidat: kandidat);
    final angabe = w == null ? null : wirkungszeile(lage, z, w);
    final belegtext = w == null ? null : belegVerbindungText(wirkung(lage, z, w), belege);
    final karte = kandidat == null ? null : kreditkarteVorAnfang(lage, e.zeileId, kandidat);
    final gesperrt = _wendetAn;

    final rechts = <Widget>[
      if (mehrdeutig) ...[
        _passtZu(lage, z, e, w, kandidat, gesperrt),
        const SizedBox(height: Mass.abstand8),
      ],
      DropdownButtonFormField<Uebertragsziel>(
        // Eine Wahl von außen (Zurücksetzen, neuer Umsatz) baut das Feld neu.
        key: ValueKey(('ziel', s, w?.ziel, kandidat)),
        isExpanded: true,
        icon: const Icon(Icons.keyboard_arrow_down, size: 20),
        initialValue: w != null && ziele.contains(w.ziel) ? w.ziel : null,
        hint: const Text('Bitte wählen'),
        decoration: const InputDecoration(labelText: 'Ziel'),
        selectedItemBuilder: (_) => [
          for (final ziel in ziele)
            Text(zieltext[ziel]!, maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
        items: [
          for (final ziel in ziele) DropdownMenuItem(value: ziel, child: Text(zieltext[ziel]!)),
        ],
        onChanged: gesperrt
            ? null
            : (ziel) {
                if (ziel == null) return;
                _setzeWahl(e, _wahlFuer(lage, z, e, ziel, kandidat));
              },
      ),
      if (w != null) ..._pflichtfelder(lage, z, e, w, konten, gesperrt, klein),
      if (angabe != null) ...[
        const SizedBox(height: Mass.abstand4),
        Text(wirkungssatz(lage, angabe), style: klein),
        if (belegtext != null) ...[
          const SizedBox(height: Mass.abstand4),
          Text(belegtext, style: klein),
        ],
        if (e.vorwahlNurNachBetrag && w == _vorwahlen[s]) ...[
          const SizedBox(height: Mass.abstand4),
          Text(vorwahlPruefenText, style: klein),
        ],
      ] else if (w == null && e.satz != null) ...[
        const SizedBox(height: Mass.abstand4),
        Text(hinweissatztext(e.satz!), style: klein),
      ],
    ];

    return Column(
      key: ValueKey(('uebertrag', e.zeileId)),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final k in umsaetze)
                    Text(
                      bewegungstext(lage, k),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
                    ),
                ],
              ),
            ),
            const SizedBox(width: Mass.abstand24),
            SizedBox(
              width: _feldbreite,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rechts),
            ),
          ],
        ),
        if (karte != null) ...[
          const SizedBox(height: Mass.abstand8),
          Hinweisband(typ: StatusTyp.info, text: kreditkartentext(lage.konto(karte)!.name)),
        ],
      ],
    );
  }

  /// Das Feld „Passt zu“ eines mehrdeutigen Eintrags: Pflicht, geschlossen
  /// einzeilig. Gilt das gewählte Ziel am neuen Umsatz nicht, beginnt die
  /// Wahl neu.
  Widget _passtZu(Uebertragslage lage, Zuordnung z, Sammeleintrag e, Wahl? w, Knoten? kandidat,
      bool gesperrt) {
    final kandidaten = z.zuteilung?.kandidaten ?? const <Knoten>[];
    return DropdownButtonFormField<Knoten>(
      key: ValueKey(('passt', _schluesselVon(e), kandidat)),
      isExpanded: true,
      icon: const Icon(Icons.keyboard_arrow_down, size: 20),
      initialValue: kandidaten.contains(kandidat) ? kandidat : null,
      hint: const Text('Bitte wählen'),
      decoration: const InputDecoration(labelText: 'Passt zu'),
      selectedItemBuilder: (_) => [
        for (final k in kandidaten)
          Text(bewegungstext(lage, k), maxLines: 1, overflow: TextOverflow.ellipsis),
      ],
      items: [
        for (final k in kandidaten) DropdownMenuItem(value: k, child: Text(bewegungstext(lage, k))),
      ],
      onChanged: gesperrt
          ? null
          : (k) {
              if (k == null) return;
              _kandidaten[_schluesselVon(e)] = k;
              if (w == null) return setState(() {});
              final ziele = zieleFuer(lage, ref.read(einordnungProvider).value ?? const {},
                  e.zeileId, kandidat: k);
              if (!ziele.contains(w.ziel)) return _setzeWahl(e, null);
              final neu = _wahlFuer(lage, z, e, w.ziel, k);
              _setzeWahl(e, (
                ziel: w.ziel,
                kandidat: k,
                gegenkonto: w.gegenkonto ?? neu.gegenkonto,
                kategorie: w.kategorie ?? neu.kategorie,
                keinUebertragAn: neu.keinUebertragAn,
              ));
            },
    );
  }

  /// Die Pflichtfelder unter „Ziel“, gleich breit: „Gegenkonto“ und
  /// „Kategorie der Sparrate“; leer mit grauem Hinweis darunter.
  List<Widget> _pflichtfelder(Uebertragslage lage, Zuordnung z, Sammeleintrag e, Wahl w,
      List<KontoZeile> konten, bool gesperrt, TextStyle? klein) {
    final p = pflichtfelder(lage, z, w.ziel, kandidat: w.kandidat);
    final nachId = {for (final k in konten) k.id: k};
    return [
      if (p.gegenkonten.isNotEmpty) ...[
        const SizedBox(height: Mass.abstand8),
        Gegenkontofeld(
          angebot: (
            konten: [
              for (final id in p.gegenkonten) ?nachId[id],
            ],
            gesperrt: gesperrt,
          ),
          wert: w.gegenkonto,
          hinweis: kontoWaehlenText,
          onChanged: (id) => _setzeWahl(e, (
            ziel: w.ziel,
            kandidat: w.kandidat,
            gegenkonto: id,
            kategorie: w.kategorie,
            keinUebertragAn: w.keinUebertragAn,
          )),
        ),
      ],
      if (p.kategoriePflicht) ...[
        const SizedBox(height: Mass.abstand8),
        DropdownButtonFormField<String>(
          key: ValueKey(('kategorie', _schluesselVon(e), w.ziel, w.kandidat, w.kategorie)),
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
          onChanged: gesperrt
              ? null
              : (k) => _setzeWahl(e, (
                    ziel: w.ziel,
                    kandidat: w.kandidat,
                    gegenkonto: w.gegenkonto,
                    kategorie: k,
                    keinUebertragAn: w.keinUebertragAn,
                  )),
        ),
      ],
    ];
  }
}
