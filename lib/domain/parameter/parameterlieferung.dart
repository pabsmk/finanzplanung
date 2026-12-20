import 'dart:math' as math;

import '../../data/seed/parameter_seed.dart';
import '../../data/seed/parameterlieferungen.dart';
import 'parametersatz.dart';

/// Gleich bis auf Rundung: Prozente kommen als Eingabe/100 in die Datenbank,
/// und 2.9 / 100 != 0.029 in double.
bool gleicherParameterwert(double a, double b) =>
    (a - b).abs() <= 1e-9 * math.max(1, math.max(a.abs(), b.abs()));

/// Ein Stand eines Parameters, wie er in der Datenbank steht.
typedef Parameterzeile = ({String schluessel, int jahr, double wert, String hinweis});

/// Was das Einspielen der noch offenen Lieferungen an einem Bestand ändert.
class Lieferplan {
  const Lieferplan({
    required this.neu,
    required this.ersetzt,
    required this.beibehalten,
    required this.stand,
  });

  /// Stände, die dazukommen.
  final List<({String schluessel, int jahr, double wert, String bezeichnung, String hinweis})> neu;

  /// Vorläufige Werte, die eine Berichtigung ersetzt; [alt] ist der Wert, der
  /// in der Datenbank steht.
  final List<({String schluessel, int jahr, double alt, double wert, String hinweis})> ersetzt;

  /// Persönliche Werte, für die der eigene Wert des Nutzers weiter gilt.
  final Set<({String schluessel, int jahr})> beibehalten;

  /// Die neue Marke: die höchste Nummer der Lieferungen.
  final int stand;

  bool get leer => neu.isEmpty && ersetzt.isEmpty;
}

/// Plant, was die Lieferungen mit einer Nummer über [eingespielt] an
/// [bestand] ändern – jede auf den Bestand, den die vorige hinterlässt.
/// Eigene Werte bleiben, gelöschte Stände und Schlüssel kommen nicht wieder,
/// und ein Wert, der noch einem früher gelieferten gleicht, wird berichtigt.
Lieferplan planeLieferung({
  required List<Parameterzeile> bestand,
  required List<Parameterlieferung> lieferungen,
  required int eingespielt,
  Set<String> persoenlich = persoenlicheParameter,
}) {
  final reihe = [...lieferungen]..sort((a, b) => a.nummer.compareTo(b.nummer));
  final katalog = _katalog(reihe);
  final zeilen = <(String, int), ({double wert, String hinweis})>{
    for (final z in bestand) (z.schluessel, z.jahr): (wert: z.wert, hinweis: z.hinweis),
  };
  // Alles, was je für (Schlüssel, Jahr) geliefert wurde – für den Vergleich
  // eines persönlichen Werts zählen auch die Lieferungen dieses Laufs.
  final alleGeliefert = <(String, int), List<double>>{};
  for (final l in reihe) {
    for (final MapEntry(key: jahr, value: werte) in l.jahre.entries) {
      for (final w in werte) {
        (alleGeliefert[(w.schluessel, jahr)] ??= []).add(w.wert);
      }
    }
  }
  final frueher = <(String, int), List<double>>{};
  final frueheSchluessel = <String>{};
  final neu = <(String, int),
      ({String schluessel, int jahr, double wert, String bezeichnung, String hinweis})>{};
  final ersetzt =
      <(String, int), ({String schluessel, int jahr, double alt, double wert, String hinweis})>{};
  final beibehalten = <({String schluessel, int jahr})>{};

  bool hatZeile(String schluessel) => zeilen.keys.any((k) => k.$1 == schluessel);

  for (final lieferung in reihe) {
    final offen = lieferung.nummer > eingespielt;
    for (final jahr in lieferung.jahre.keys.toList()..sort()) {
      for (final w in lieferung.jahre[jahr]!) {
        final k = w.schluessel;
        final schluessel = (k, jahr);
        if (offen) {
          final zeile = zeilen[schluessel];
          if (zeile != null) {
            final berichtigen = (frueher[schluessel] ?? const <double>[])
                    .any((f) => gleicherParameterwert(f, zeile.wert)) &&
                (!gleicherParameterwert(zeile.wert, w.wert) || zeile.hinweis != w.hinweis);
            if (berichtigen) {
              final geplant = neu[schluessel];
              if (geplant != null) {
                neu[schluessel] = (
                  schluessel: k,
                  jahr: jahr,
                  wert: w.wert,
                  bezeichnung: geplant.bezeichnung,
                  hinweis: w.hinweis,
                );
              } else {
                final alt = ersetzt[schluessel]?.alt ?? zeile.wert;
                ersetzt[schluessel] =
                    (schluessel: k, jahr: jahr, alt: alt, wert: w.wert, hinweis: w.hinweis);
              }
              zeilen[schluessel] = (wert: w.wert, hinweis: w.hinweis);
            }
          } else if (frueher.containsKey(schluessel)) {
            // Gelöscht oder als persönlich beibehalten – bleibt so.
          } else if (frueheSchluessel.contains(k) && !hatZeile(k)) {
            // Der ganze Schlüssel ist gelöscht.
          } else if (persoenlich.contains(k) &&
              _eigenerVorjahreswert(k, jahr, zeilen, alleGeliefert)) {
            beibehalten.add((schluessel: k, jahr: jahr));
          } else {
            neu[schluessel] = (
              schluessel: k,
              jahr: jahr,
              wert: w.wert,
              bezeichnung: w.bezeichnung ?? katalog[k] ?? parameterkatalog[k]?.bezeichnung ?? k,
              hinweis: w.hinweis,
            );
            zeilen[schluessel] = (wert: w.wert, hinweis: w.hinweis);
          }
        }
        (frueher[schluessel] ??= []).add(w.wert);
        frueheSchluessel.add(k);
      }
    }
  }
  return Lieferplan(
    neu: neu.values.toList(),
    ersetzt: ersetzt.values.toList(),
    beibehalten: beibehalten,
    stand: reihe.isEmpty ? eingespielt : math.max(reihe.last.nummer, eingespielt),
  );
}

/// Ob der Stand von [schluessel], der vor [jahr] zuletzt gilt, keinem
/// gelieferten Wert seines Jahres gleicht – dann hat ihn der Nutzer geändert.
bool _eigenerVorjahreswert(
  String schluessel,
  int jahr,
  Map<(String, int), ({double wert, String hinweis})> zeilen,
  Map<(String, int), List<double>> alleGeliefert,
) {
  int? vorjahr;
  for (final (k, j) in zeilen.keys) {
    if (k == schluessel && j < jahr && (vorjahr == null || j > vorjahr)) vorjahr = j;
  }
  if (vorjahr == null) return false;
  final wert = zeilen[(schluessel, vorjahr)]!.wert;
  return !(alleGeliefert[(schluessel, vorjahr)] ?? const <double>[])
      .any((g) => gleicherParameterwert(g, wert));
}

/// Bezeichnungen, die die Lieferungen selbst nennen – für Schlüssel, die der
/// Katalog der App (noch) nicht kennt.
Map<String, String> _katalog(List<Parameterlieferung> lieferungen) => {
      for (final l in lieferungen)
        for (final werte in l.jahre.values)
          for (final w in werte)
            if (w.bezeichnung != null) w.schluessel: w.bezeichnung!,
    };

/// Woher der Wert eines Stands kommt.
enum Parameterherkunft {
  /// Wie geliefert.
  geliefert,

  /// Wie geliefert, aber bei Erscheinen der Version noch nicht beschlossen.
  vorlaeufig,

  /// Vom Nutzer geändert.
  eigen,

  /// Für dieses Jahr hat keine Lieferung einen Wert – vom Nutzer angelegt.
  ohneLieferung,
}

/// Der jüngste gelieferte Wert für ([schluessel], [jahr]) aus [lieferungen],
/// sonst `null`.
GelieferterWert? gelieferterWert(
  String schluessel,
  int jahr,
  List<Parameterlieferung> lieferungen,
) {
  GelieferterWert? juengster;
  var nummer = -1;
  for (final l in lieferungen) {
    if (l.nummer < nummer) continue;
    for (final w in l.jahre[jahr] ?? const <GelieferterWert>[]) {
      if (w.schluessel == schluessel) {
        juengster = w;
        nummer = l.nummer;
      }
    }
  }
  return juengster;
}

/// Herkunft eines Stands, verglichen mit allen [lieferungen], die die App
/// kennt – unabhängig davon, was in der Datenbank schon eingespielt ist.
Parameterherkunft herkunft({
  required String schluessel,
  required int jahr,
  required double wert,
  required List<Parameterlieferung> lieferungen,
}) {
  final geliefert = gelieferterWert(schluessel, jahr, lieferungen);
  if (geliefert == null) return Parameterherkunft.ohneLieferung;
  if (!gleicherParameterwert(wert, geliefert.wert)) return Parameterherkunft.eigen;
  return geliefert.vorlaeufig ? Parameterherkunft.vorlaeufig : Parameterherkunft.geliefert;
}

/// Die Lieferungen, die eingespielt, aber noch nicht gemeldet sind: mit einer
/// Nummer über [gemeldet] bis einschließlich [eingespielt].
Iterable<Parameterlieferung> offeneLieferungen(
  List<Parameterlieferung> lieferungen, {
  required int gemeldet,
  required int eingespielt,
}) =>
    lieferungen.where((l) => l.nummer > gemeldet && l.nummer <= eingespielt);

/// Was die Lieferungen mit einer Nummer über [gemeldet] bis einschließlich
/// [eingespielt] für [jahr] gegenüber dem Stand der früheren Lieferungen ändern.
/// Jede Liste ist nach dem Schlüssel sortiert; ein Schlüssel steht in höchstens
/// einer von ihnen.
class Lieferaenderung {
  const Lieferaenderung({
    required this.erstmals,
    required this.bestaetigt,
    required this.berichtigt,
    required this.neu,
  });

  /// Keine frühere Lieferung kannte das Jahr: Alle seine Werte sind neu
  /// eingetragen, die Listen bleiben dann leer.
  final bool erstmals;

  /// Schlüssel, deren Wert gleich geblieben ist und nicht mehr vorläufig ist.
  final List<String> bestaetigt;

  /// Schlüssel, deren gelieferter Wert sich geändert hat.
  final List<String> berichtigt;

  /// Schlüssel, für die es im Jahr vorher keinen gelieferten Wert gab.
  final List<String> neu;
}

/// Vergleicht je Schlüssel, den eine noch nicht gemeldete Lieferung für
/// [jahr] nennt, den jüngsten gelieferten Wert bis zur Lieferung [gemeldet]
/// mit dem bis zur Lieferung [eingespielt]. Nennt keine Lieferung dazwischen
/// das Jahr, ist nichts zu melden; kannte keine frühere Lieferung das Jahr,
/// ist es erstmals eingetragen. Sonst steht jeder Schlüssel höchstens einmal
/// da: als neu, als berichtigt (andere Zahl) oder als bestätigt (gleiche Zahl,
/// nicht mehr vorläufig). Die Reihenfolge von [lieferungen] spielt keine Rolle.
Lieferaenderung lieferaenderung({
  required int jahr,
  required List<Parameterlieferung> lieferungen,
  required int gemeldet,
  required int eingespielt,
}) {
  const nichts = Lieferaenderung(erstmals: false, bestaetigt: [], berichtigt: [], neu: []);
  final offen = [
    for (final l in offeneLieferungen(lieferungen, gemeldet: gemeldet, eingespielt: eingespielt))
      if (l.jahre.containsKey(jahr)) l,
  ];
  if (offen.isEmpty) return nichts;
  final vorher = [
    for (final l in lieferungen)
      if (l.nummer <= gemeldet) l,
  ];
  if (!vorher.any((l) => l.jahre.containsKey(jahr))) {
    return const Lieferaenderung(erstmals: true, bestaetigt: [], berichtigt: [], neu: []);
  }
  final nachher = [
    for (final l in lieferungen)
      if (l.nummer <= eingespielt) l,
  ];
  final schluessel = {
    for (final l in offen)
      for (final w in l.jahre[jahr]!) w.schluessel,
  }.toList()
    ..sort();
  final bestaetigt = <String>[], berichtigt = <String>[], neu = <String>[];
  for (final k in schluessel) {
    final alt = gelieferterWert(k, jahr, vorher);
    final jetzt = gelieferterWert(k, jahr, nachher)!;
    if (alt == null) {
      neu.add(k);
    } else if (!gleicherParameterwert(alt.wert, jetzt.wert)) {
      berichtigt.add(k);
    } else if (alt.vorlaeufig && !jetzt.vorlaeufig) {
      bestaetigt.add(k);
    }
  }
  return Lieferaenderung(
    erstmals: false,
    bestaetigt: bestaetigt,
    berichtigt: berichtigt,
    neu: neu,
  );
}

/// Wie ein Parameter in einem Jahr gegenüber dem Vorjahr steht – in der
/// Reihenfolge, in der die Übersicht die Zeilen zeigt.
enum Vergleichsstatus { vorlaeufig, ohneStand, beibehalten, eigenerWert, geaendert, unveraendert }

/// Eine Zeile der Jahresübersicht.
class Parametervergleich {
  const Parametervergleich({
    required this.schluessel,
    required this.bezeichnung,
    required this.hinweis,
    required this.einheit,
    required this.vorjahr,
    required this.wert,
    required this.geliefert,
    required this.status,
  });

  final String schluessel;
  final String bezeichnung;

  /// Hinweis des Stands, der im Jahr gilt.
  final String hinweis;
  final Parametereinheit einheit;

  /// Der Wert, der im Vorjahr gilt (mit Rückfall).
  final double? vorjahr;

  /// Der Wert, der im Jahr gilt (mit Rückfall).
  final double wert;

  /// Der jüngste gelieferte Wert für das Jahr.
  final double? geliefert;
  final Vergleichsstatus status;
}

/// Die Parameter eines Jahres im Vergleich mit dem Vorjahr.
class Parameterjahresuebersicht {
  const Parameterjahresuebersicht({required this.jahr, required this.zeilen});

  final int jahr;

  /// Nach Status in der Reihenfolge von [Vergleichsstatus], darin nach
  /// Bezeichnung.
  final List<Parametervergleich> zeilen;

  int anzahl(Vergleichsstatus status) => zeilen.where((z) => z.status == status).length;

  /// Alle Zeilen außer den unveränderten.
  List<Parametervergleich> get aenderungen =>
      [for (final z in zeilen) if (z.status != Vergleichsstatus.unveraendert) z];
}

/// Vergleicht je Schlüssel aus [bestand] den Wert für [jahr] mit dem Vorjahr
/// und mit dem gelieferten. Bezeichnung und Einheit kommen aus dem Katalog.
Parameterjahresuebersicht berechneJahresuebersicht({
  required int jahr,
  required List<Parameterzeile> bestand,
  required List<Parameterlieferung> lieferungen,
  Set<String> persoenlich = persoenlicheParameter,
}) {
  final katalog = _katalog(lieferungen);
  final jeSchluessel = <String, List<Parameterzeile>>{};
  for (final z in bestand) {
    (jeSchluessel[z.schluessel] ??= []).add(z);
  }
  final zeilen = <Parametervergleich>[];
  for (final MapEntry(key: k, value: staende) in jeSchluessel.entries) {
    Parameterzeile? fuer(int j) =>
        staendeFuerJahr(j, staende, schluessel: (z) => z.schluessel, ab: (z) => z.jahr)[k];
    final gilt = fuer(jahr)!;
    final vorjahr = fuer(jahr - 1);
    final eigene = staende.where((z) => z.jahr == jahr).firstOrNull;
    final geliefert = gelieferterWert(k, jahr, lieferungen)?.wert;
    final Vergleichsstatus status;
    if (eigene == null) {
      status = persoenlich.contains(k) &&
              geliefert != null &&
              !gleicherParameterwert(gilt.wert, geliefert)
          ? Vergleichsstatus.beibehalten
          : Vergleichsstatus.ohneStand;
    } else {
      status = switch (herkunft(
        schluessel: k,
        jahr: jahr,
        wert: eigene.wert,
        lieferungen: lieferungen,
      )) {
        Parameterherkunft.vorlaeufig => Vergleichsstatus.vorlaeufig,
        Parameterherkunft.eigen || Parameterherkunft.ohneLieferung => Vergleichsstatus.eigenerWert,
        Parameterherkunft.geliefert =>
          vorjahr != null && gleicherParameterwert(eigene.wert, vorjahr.wert)
              ? Vergleichsstatus.unveraendert
              : Vergleichsstatus.geaendert,
      };
    }
    zeilen.add(Parametervergleich(
      schluessel: k,
      bezeichnung: parameterkatalog[k]?.bezeichnung ?? katalog[k] ?? k,
      hinweis: gilt.hinweis,
      einheit: parameterkatalog[k]?.einheit ?? Parametereinheit.zahl,
      vorjahr: vorjahr?.wert,
      wert: gilt.wert,
      geliefert: geliefert,
      status: status,
    ));
  }
  zeilen.sort((a, b) {
    final s = a.status.index.compareTo(b.status.index);
    // Ohne Rücksicht auf Groß- und Kleinschreibung: „KV …“ gehört hinter „Ki…“.
    return s != 0 ? s : a.bezeichnung.toLowerCase().compareTo(b.bezeichnung.toLowerCase());
  });
  return Parameterjahresuebersicht(jahr: jahr, zeilen: zeilen);
}
