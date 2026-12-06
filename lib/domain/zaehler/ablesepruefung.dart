import 'dart:math' as math;

import '../../core/excel/datum.dart';
import 'zaehler.dart';

/// Ab diesem Vielfachen des bisherigen Tagesverbrauchs fragt die App nach.
const auffaelligesVielfaches = 5;

/// Kürzere Abstände zählen wie so viele Tage – sonst fiele schon ein
/// einzelner Tag mit hohem Verbrauch auf. Ein bisheriger Schnitt aus weniger
/// Tagen zählt nicht.
const mindesttageVergleich = 7;

/// Spielraum für Gleitkomma: (2.500,1 − 1.500,2) − (2.000 − 1.000,1) ist nicht
/// null, sondern ein winziger Scheinrückgang.
const _toleranz = 1e-6;

/// Was an einer Ablesung auffällt. Keiner der Hinweise sperrt das Speichern.
enum Ablesehinweis {
  /// Das Datum liegt nach dem Stichtag.
  zukunft,

  /// Der Stand liegt unter dem vorigen (beim Vorrat: mehr da, als nach dem
  /// Bestand davor und den Lieferungen dazwischen möglich ist).
  gesunken,

  /// Die nächste Ablesung liegt unter diesem Stand.
  ueberNachfolger,

  /// Der Verbrauch seit der vorigen ist ein Vielfaches des bisherigen.
  vervielfacht,
}

/// Ergebnis der Prüfung einer Ablesung gegen ihre Nachbarn.
class Ablesepruefung {
  const Ablesepruefung({
    this.vorige,
    this.naechste,
    this.verbrauch,
    this.tage,
    this.bisherProTag,
    this.hinweise = const {},
  });

  /// Die Ablesung davor, wie gespeichert; der Stand bei Beginn ohne
  /// `neuerStand`.
  final Rohablesung? vorige;

  /// Die Ablesung danach, wie gespeichert.
  final Rohablesung? naechste;

  /// Verbrauch seit [vorige], durchlaufend gezählt.
  final double? verbrauch;

  /// Tage seit [vorige].
  final int? tage;

  /// Bisheriger Schnitt je Tag vom ersten Stand bis [vorige]; `null`, wenn er
  /// sich nicht sinnvoll bilden lässt.
  final double? bisherProTag;

  final Set<Ablesehinweis> hinweise;

  double? get proTag => verbrauch == null || (tage ?? 0) == 0 ? null : verbrauch! / tage!;
}

/// Die übrigen Ablesungen eines Zählers oder Vorrats, gegen die eine neue
/// oder geänderte Ablesung geprüft wird.
class Ablesevergleich {
  /// [andere] sind die übrigen Ablesungen wie gespeichert – ohne die gerade
  /// bearbeitete. [beginn] ist der Abrechnungsbeginn mit dem Stand bei
  /// Beginn. Sind [lieferungen] angegeben, ist es ein Vorrat.
  Ablesevergleich({
    required Iterable<Rohablesung> andere,
    Ablesung? beginn,
    Iterable<Lieferung>? lieferungen,
  })  : _andere = andere.toList()..sort((a, b) => a.datum.compareTo(b.datum)),
        _lieferungen = lieferungen?.toList(),
        // Wie in der Übersicht: Der Stand bei Beginn zählt wie eine Ablesung,
        // solange es bis dahin keine gibt.
        _beginn = beginn != null && andere.every((a) => a.datum.isAfter(beginn.datum))
            ? (datum: beginn.datum, stand: beginn.stand, neuerStand: null)
            : null;

  final List<Rohablesung> _andere;
  final List<Lieferung>? _lieferungen;
  final Rohablesung? _beginn;

  /// Stände, die als Vorgänger in Frage kommen, älteste zuerst.
  List<Rohablesung> get _vorgaenger => [?_beginn, ..._andere];

  /// Die letzte Ablesung (oder der Stand bei Beginn) vor dem [tag].
  Rohablesung? vor(DateTime tag) => _vorgaenger.where((a) => a.datum.isBefore(tag)).lastOrNull;

  /// Prüft [neu] gegen die Ablesungen davor und danach.
  Ablesepruefung pruefe(Rohablesung neu, {required DateTime stichtag}) {
    // Den doppelten Tag meldet das Speichern selbst.
    if (_andere.any((a) => a.datum == neu.datum)) return const Ablesepruefung();

    final hinweise = <Ablesehinweis>{if (neu.datum.isAfter(stichtag)) Ablesehinweis.zukunft};

    final double Function(DateTime tag, double stand) zaehlung;
    final lieferungen = _lieferungen;
    if (lieferungen != null) {
      zaehlung = Vorratsrechnung(bestaende: const [], lieferungen: lieferungen).alsZaehlerstand;
    } else {
      // Mit der neuen Ablesung: ein nachgetragener Wechsel verschiebt die
      // Stände danach.
      zaehlung = Standreihe([..._andere, neu]).durchlaufend;
    }
    double gezaehlt(Rohablesung a) => zaehlung(a.datum, a.stand);

    final vorige = vor(neu.datum);
    final naechste = _andere.where((a) => a.datum.isAfter(neu.datum)).firstOrNull;
    var verbrauch = vorige == null ? null : gezaehlt(neu) - gezaehlt(vorige);
    // Ein Rechenrest ist weder Verbrauch noch Rückgang: Bei gleichem Stand
    // ist der Verbrauch genau null.
    if (verbrauch != null && verbrauch.abs() < _toleranz) verbrauch = 0;
    final tage = vorige == null ? null : tageZwischen(vorige.datum, neu.datum);

    if (verbrauch != null && verbrauch < 0) hinweise.add(Ablesehinweis.gesunken);
    if (naechste != null && gezaehlt(naechste) < gezaehlt(neu) - _toleranz) {
      hinweise.add(Ablesehinweis.ueberNachfolger);
    }

    double? bisherProTag;
    final davor = _vorgaenger.where((a) => a.datum.isBefore(neu.datum)).toList();
    if (davor.length >= 2) {
      final spanne = tageZwischen(davor.first.datum, davor.last.datum);
      final menge = gezaehlt(davor.last) - gezaehlt(davor.first);
      if (spanne >= mindesttageVergleich && menge > _toleranz) bisherProTag = menge / spanne;
    }

    if (bisherProTag != null &&
        verbrauch != null &&
        verbrauch > 0 &&
        verbrauch >=
            auffaelligesVielfaches * bisherProTag * math.max(tage!, mindesttageVergleich) -
                _toleranz) {
      hinweise.add(Ablesehinweis.vervielfacht);
    }

    return Ablesepruefung(
      vorige: vorige,
      naechste: naechste,
      verbrauch: verbrauch,
      tage: tage,
      bisherProTag: bisherProTag,
      hinweise: hinweise,
    );
  }
}
