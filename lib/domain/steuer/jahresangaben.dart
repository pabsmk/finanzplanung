import 'erklaerung.dart';

/// Was für ein Steuerjahr über den Haushalt gilt: Art der Erklärung, Kinder
/// sowie Status und Kirchenmitgliedschaft beider Personen.
class Jahresangaben {
  const Jahresangaben({
    required this.form,
    required this.kinder,
    required this.status1,
    required this.status2,
    required this.kirche1,
    required this.kirche2,
  });

  final Steuerform form;

  /// Kinder mit Kindergeld.
  final int kinder;

  /// Personenstatus, z. B. „Arbeitnehmer“.
  final String status1;
  final String status2;

  /// Kirchenmitgliedschaft.
  final bool kirche1;
  final bool kirche2;

  /// Ob beide Angaben dasselbe bewirken. Gibt auf beiden Seiten nur eine
  /// Person eine Erklärung ab, zählen Status und Kirche von Person 2 nicht mit.
  bool gleicheWerte(Jahresangaben a) =>
      form == a.form &&
      kinder == a.kinder &&
      status1 == a.status1 &&
      kirche1 == a.kirche1 &&
      (form == Steuerform.allein || status2 == a.status2 && kirche2 == a.kirche2);
}

/// Mit dem ersten Stand einer Erklärung festgehalten.
const herkunftAbgabe = 'abgabe';

/// Vom Nutzer für dieses eine Jahr festgelegt.
const herkunftBewusst = 'bewusst';

/// Die geltenden Angaben eines Jahres; ohne [herkunft] sind sie nicht
/// festgehalten und folgen den Einstellungen und Personen von heute.
typedef Jahresstand = ({
  Jahresangaben angaben,
  bool formAngenommen,
  String? herkunft,
  DateTime? festgehaltenAm,
});

/// Angaben, die für ein Jahr festgehalten werden sollen.
typedef Festhalteauftrag = ({Jahresangaben angaben, String herkunft});

/// Ein Jahr, das nach einer Änderung andere Angaben hätte als [bisher];
/// [gesperrt], wenn es seine Angaben ohne Wahl behält.
typedef BetroffenesJahr = ({int jahr, Jahresangaben bisher, bool gesperrt});

/// Die Jahre bis einschließlich [laufendesJahr], deren Angaben sich durch eine
/// Änderung der Einstellungen oder Personen verschieben würden, aufsteigend.
///
/// [jahreMitDaten] sind Jahre mit Daten zur Steuer oder mit einer offenen
/// Erklärung. [jahreMitStand] sind Jahre, in denen eine Erklärung einen eigenen
/// Stand oder das frühere Häkchen hat – diese sind auch ohne Daten dabei und
/// gesperrt. Ein Stand allein aus dem Jahresabschluss sperrt nicht. Jahre mit
/// festgehaltenen Angaben ([jahreMitZeile]) ändern sich nicht, und für
/// [ohneJahr], das gerade bearbeitete, soll das Neue gelten.
List<BetroffenesJahr> betroffeneJahre({
  required Iterable<int> jahreMitDaten,
  required Set<int> jahreMitStand,
  required Set<int> jahreMitZeile,
  required Jahresangaben Function(int jahr) vorher,
  required Jahresangaben Function(int jahr) nachher,
  required int laufendesJahr,
  int? ohneJahr,
}) {
  final jahre = {...jahreMitDaten, ...jahreMitStand}
      .where((j) => j <= laufendesJahr && j != ohneJahr && !jahreMitZeile.contains(j))
      .toList()
    ..sort();
  return [
    for (final jahr in jahre)
      if (vorher(jahr) case final bisher when !bisher.gleicheWerte(nachher(jahr)))
        (jahr: jahr, bisher: bisher, gesperrt: jahreMitStand.contains(jahr)),
  ];
}

/// Die bisherigen Angaben eines Jahres in einer Zeile, z. B. „bisher:
/// gemeinsame Erklärung · 1 Kind · Markus: Arbeitnehmer, Kirchensteuer · …“.
String angabenText(Jahresangaben a, (String, String) namen) {
  String person(String name, String status, bool kirche) =>
      '$name: $status, ${kirche ? 'Kirchensteuer' : 'keine Kirchensteuer'}';
  final teile = [
    switch (a.form) {
      Steuerform.zusammen => 'gemeinsame Erklärung',
      Steuerform.einzeln => 'verheiratet, zwei Erklärungen',
      Steuerform.unverheiratet => 'nicht verheiratet, zwei Erklärungen',
      Steuerform.allein => 'eine Person',
    },
    switch (a.kinder) {
      0 => 'keine Kinder',
      1 => '1 Kind',
      final kinder => '$kinder Kinder',
    },
    person(namen.$1, a.status1, a.kirche1),
    if (a.form != Steuerform.allein) person(namen.$2, a.status2, a.kirche2),
  ];
  return 'bisher: ${teile.join(' · ')}';
}
