import '../../core/excel/datum.dart';

/// Die Monatsrenten einer Person, brutto.
class Rentenbetraege {
  const Rentenbetraege({this.gesetzlich = 0, this.betrieb = 0, this.privat = 0});

  /// Gesetzliche Rente pro Monat.
  final double gesetzlich;

  /// Betriebsrente oder Riester-Leistung pro Monat.
  final double betrieb;

  /// Private Leibrente pro Monat.
  final double privat;

  double get summe => gesetzlich + betrieb + privat;

  @override
  bool operator ==(Object other) =>
      other is Rentenbetraege &&
      other.gesetzlich == gesetzlich &&
      other.betrieb == betrieb &&
      other.privat == privat;

  @override
  int get hashCode => Object.hash(gesetzlich, betrieb, privat);
}

/// Eine Rentenanpassung: Ab dem Monat von [gueltigAb] gelten die [betraege].
class Rentenanpassung {
  const Rentenanpassung({required this.gueltigAb, required this.betraege});

  final DateTime gueltigAb;
  final Rentenbetraege betraege;
}

/// Aufeinanderfolgende Monate eines Jahres mit denselben Monatsrenten.
typedef Rentenabschnitt = ({Rentenbetraege betraege, int monate});

/// Die Monatsrenten einer Person im Lauf der Zeit: die Ausgangswerte ab dem
/// Rentenbeginn und jede Anpassung ab ihrem Monat.
class Rentenverlauf {
  Rentenverlauf({required this.ausgangswerte, Iterable<Rentenanpassung> anpassungen = const []})
      : anpassungen = [...anpassungen]
          ..sort((a, b) => monatsnummer(a.gueltigAb).compareTo(monatsnummer(b.gueltigAb)));

  /// Die Monatsrenten bis zur ersten Anpassung.
  final Rentenbetraege ausgangswerte;

  /// Die Anpassungen, die früheste zuerst.
  final List<Rentenanpassung> anpassungen;

  /// Die Monatsrenten, die im Monat von [monat] gelten.
  Rentenbetraege imMonat(DateTime monat) {
    var betraege = ausgangswerte;
    for (final a in anpassungen) {
      if (monatsnummer(a.gueltigAb) > monatsnummer(monat)) break;
      betraege = a.betraege;
    }
    return betraege;
  }

  /// Die Monatsrenten, die bis zum Monat vor [monat] galten.
  Rentenbetraege vor(DateTime monat) => imMonat(edate(monatsanfang(monat), -1));

  /// Die Monate [abMonat] bis Dezember von [jahr], zusammengefasst zu
  /// Abschnitten gleicher Monatsrenten.
  List<Rentenabschnitt> abschnitte(int jahr, {int abMonat = 1}) {
    final ergebnis = <Rentenabschnitt>[];
    for (var monat = abMonat; monat <= 12; monat++) {
      final betraege = imMonat(datum(jahr, monat, 1));
      if (ergebnis.isNotEmpty && ergebnis.last.betraege == betraege) {
        ergebnis.last = (betraege: betraege, monate: ergebnis.last.monate + 1);
      } else {
        ergebnis.add((betraege: betraege, monate: 1));
      }
    }
    return ergebnis;
  }
}

/// Summe eines Jahreswerts über die [abschnitte]: je Abschnitt der Monatswert
/// mal seine Monate.
double jahressumme(
  Iterable<Rentenabschnitt> abschnitte,
  double Function(Rentenbetraege betraege) monatswert,
) =>
    abschnitte.fold(0, (summe, a) => summe + monatswert(a.betraege) * a.monate);
