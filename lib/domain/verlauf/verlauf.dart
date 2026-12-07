/// Ein Wert im Lauf der Zeit: ein Ausgangswert und Stände, die je ab einem
/// Tag gelten.
///
/// Der Baustein kennt keinen Monatsersten und keine Jahressumme – dass nur
/// Monatserste gespeichert werden, sichern Dialog und Repository. Alle Tage
/// werden als reines Datum verglichen.
library;

import '../../core/excel/datum.dart';

/// Ein Wert, der ab [gueltigAb] gilt.
class Stand<T> {
  const Stand({required this.gueltigAb, required this.wert});

  /// Erster Tag, an dem [wert] gilt.
  final DateTime gueltigAb;

  final T wert;

  @override
  bool operator ==(Object other) =>
      other is Stand<T> && nurDatum(other.gueltigAb) == nurDatum(gueltigAb) && other.wert == wert;

  @override
  int get hashCode => Object.hash(nurDatum(gueltigAb), wert);

  @override
  String toString() => 'Stand(${nurDatum(gueltigAb).toIso8601String()}, $wert)';
}

/// Ein Zeitraum, in dem ein Wert gilt; [von] und [bis] zählen mit.
class Abschnitt<T> {
  const Abschnitt({required this.von, required this.bis, required this.wert, this.stand});

  /// Erster Tag; null heißt ohne Grenze nach vorn (Eintrag ohne Beginn).
  final DateTime? von;

  /// Letzter Tag; null heißt ohne Grenze nach hinten (Eintrag ohne Ende).
  final DateTime? bis;

  final T wert;

  /// Der Stand, mit dem der Abschnitt beginnt; null beim Ausgangswert.
  final Stand<T>? stand;

  /// Ob [tag] in den Abschnitt fällt.
  bool enthaelt(DateTime tag) {
    final t = nurDatum(tag);
    final v = von;
    final b = bis;
    return (v == null || !nurDatum(v).isAfter(t)) && (b == null || !t.isAfter(nurDatum(b)));
  }

  @override
  String toString() => 'Abschnitt($von – $bis: $wert)';
}

/// Ein Ausgangswert und die Stände, ab denen ein anderer Wert gilt.
class Verlauf<T> {
  /// Übernimmt [staende] mit dem reinen Datum als [Stand.gueltigAb], die
  /// früheste zuerst. Zwei Stände am selben Tag sind ein [ArgumentError].
  Verlauf({required this.ausgangswert, Iterable<Stand<T>> staende = const []})
      : staende = _geordnet(staende);

  /// Gilt vor dem ersten Stand.
  final T ausgangswert;

  /// Die Stände, die früheste zuerst; unveränderlich.
  final List<Stand<T>> staende;

  static List<Stand<T>> _geordnet<T>(Iterable<Stand<T>> staende) {
    final liste = [
      for (final s in staende) Stand<T>(gueltigAb: nurDatum(s.gueltigAb), wert: s.wert),
    ]..sort((a, b) => a.gueltigAb.compareTo(b.gueltigAb));
    for (var i = 1; i < liste.length; i++) {
      if (liste[i].gueltigAb == liste[i - 1].gueltigAb) {
        throw ArgumentError.value(
          liste[i].gueltigAb,
          'staende',
          'Zwei Stände am selben Tag',
        );
      }
    }
    return List.unmodifiable(liste);
  }

  /// Der Wert des letzten Stands, der spätestens an [tag] beginnt; ohne einen
  /// solchen der Ausgangswert.
  T wertAm(DateTime tag) {
    final t = nurDatum(tag);
    var wert = ausgangswert;
    for (final s in staende) {
      if (s.gueltigAb.isAfter(t)) break;
      wert = s.wert;
    }
    return wert;
  }

  /// Der Wert am Monatsletzten: Ein Stand irgendwo im Monat gilt für den
  /// ganzen Monat.
  T imMonat(DateTime monat) => wertAm(eomonth(monat));

  /// Der Wert am Tag vor [stand].
  T vorgaenger(Stand<T> stand) => wertAm(plusTage(stand.gueltigAb, -1));

  /// Der erste Stand nach [tag], ohne Rücksicht auf eine Laufzeit.
  Stand<T>? naechsterNach(DateTime tag) {
    final t = nurDatum(tag);
    for (final s in staende) {
      if (s.gueltigAb.isAfter(t)) return s;
    }
    return null;
  }

  /// Derselbe Verlauf ohne den Stand an [gueltigAb]; gibt es dort keinen,
  /// bleiben die Stände dieselben.
  Verlauf<T> ohne(DateTime gueltigAb) {
    final t = nurDatum(gueltigAb);
    return Verlauf<T>(
      ausgangswert: ausgangswert,
      staende: staende.where((s) => s.gueltigAb != t),
    );
  }

  /// Zerlegt den Verlauf innerhalb der Laufzeit von [beginn] bis [ende].
  ///
  /// Ein Stand zählt nur, wenn er nach dem Beginn und spätestens am Ende
  /// liegt: Ab dem Beginn gilt der Ausgangswert. Alle übrigen Stände ruhen.
  /// Liegt das Ende vor dem Beginn, ruhen alle, und es bleibt ein Abschnitt
  /// mit dem Ausgangswert.
  Zerlegung<T> zerlege({DateTime? beginn, DateTime? ende}) {
    final b = beginn == null ? null : nurDatum(beginn);
    final e = ende == null ? null : nurDatum(ende);
    final widerspruechlich = b != null && e != null && e.isBefore(b);
    bool zaehlt(Stand<T> s) =>
        !widerspruechlich &&
        (b == null || s.gueltigAb.isAfter(b)) &&
        (e == null || !s.gueltigAb.isAfter(e));
    final wirksam = [for (final s in staende) if (zaehlt(s)) s];
    final ruhend = [for (final s in staende) if (!zaehlt(s)) s];
    final abschnitte = <Abschnitt<T>>[
      Abschnitt<T>(
        von: beginn,
        bis: wirksam.isEmpty ? ende : plusTage(wirksam.first.gueltigAb, -1),
        wert: ausgangswert,
      ),
      for (var i = 0; i < wirksam.length; i++)
        Abschnitt<T>(
          von: wirksam[i].gueltigAb,
          bis: i + 1 < wirksam.length ? plusTage(wirksam[i + 1].gueltigAb, -1) : ende,
          wert: wirksam[i].wert,
          stand: wirksam[i],
        ),
    ];
    return Zerlegung._(
      verlauf: this,
      beginn: beginn,
      ende: ende,
      abschnitte: List.unmodifiable(abschnitte),
      wirksam: List.unmodifiable(wirksam),
      ruhend: List.unmodifiable(ruhend),
    );
  }
}

/// Ein Verlauf, zerlegt innerhalb einer Laufzeit von [beginn] bis [ende].
class Zerlegung<T> {
  const Zerlegung._({
    required this.verlauf,
    required this.beginn,
    required this.ende,
    required this.abschnitte,
    required this.wirksam,
    required this.ruhend,
  });

  final Verlauf<T> verlauf;
  final DateTime? beginn;
  final DateTime? ende;

  /// Mindestens ein Abschnitt, lückenlos, der früheste zuerst.
  final List<Abschnitt<T>> abschnitte;

  /// Die Stände innerhalb der Laufzeit, der früheste zuerst.
  final List<Stand<T>> wirksam;

  /// Alle übrigen gespeicherten Stände, der früheste zuerst.
  final List<Stand<T>> ruhend;

  bool istRuhend(Stand<T> stand) => ruhend.contains(stand);

  /// Der Abschnitt, der [tag] enthält; außerhalb der Laufzeit null.
  Abschnitt<T>? abschnittAm(DateTime tag) {
    for (final a in abschnitte) {
      if (a.enthaelt(tag)) return a;
    }
    return null;
  }

  /// Der Wert an [tag]; vor dem Beginn der des ersten, nach dem Ende der des
  /// letzten Abschnitts.
  T wertAm(DateTime tag) {
    final abschnitt = abschnittAm(tag);
    if (abschnitt != null) return abschnitt.wert;
    final b = beginn;
    if (b != null && nurDatum(tag).isBefore(nurDatum(b))) return abschnitte.first.wert;
    return abschnitte.last.wert;
  }

  /// Der Wert des Abschnitts vor dem, der mit [stand] beginnt. Nur für
  /// wirksame Stände; sonst ein [ArgumentError].
  T vorgaenger(Stand<T> stand) {
    final index = abschnitte.indexWhere((a) => a.stand != null && a.stand == stand);
    if (index < 1) {
      throw ArgumentError.value(stand, 'stand', 'Kein wirksamer Stand dieser Zerlegung');
    }
    return abschnitte[index - 1].wert;
  }

  /// Der erste wirksame Stand nach [tag]; ruhende zählen nicht.
  Stand<T>? naechsterNach(DateTime tag) {
    final t = nurDatum(tag);
    for (final s in wirksam) {
      if (s.gueltigAb.isAfter(t)) return s;
    }
    return null;
  }
}
