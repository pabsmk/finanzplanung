/// Das gemerkte Format eines Kontos: welche Spalte der Datei was enthält und
/// ob die Vorzeichen umgekehrt werden. Es steht als JSON am jüngsten
/// Einlesevorgang des Kontos und gilt für die nächste Datei.
library;

import 'dart:convert';

import 'kontoauszug.dart';

/// Eine gemerkte Spalte: Name in der Datei (nach trim, Schreibweise der Datei)
/// und nr. Mit Kopfzeile ist nr das wievielte Vorkommen des Namens (klein
/// verglichen, ab 1), ohne Kopfzeile die Stelle (ab 1).
typedef Formatspalte = ({String name, int nr});

/// Die bestätigte Zuordnung einer Datei, unabhängig von der Reihenfolge ihrer
/// Spalten.
class Importformat {
  const Importformat({
    required this.kopf,
    required this.spalten,
    required this.datum,
    this.betrag,
    this.soll,
    this.haben,
    this.empfaenger,
    this.zweck,
    this.status,
    this.umkehren = false,
  });

  /// Die Datei hatte eine Kopfzeile; ohne sie zählt die Stelle der Spalten.
  final bool kopf;

  /// Zahl der Spalten der Datei.
  final int spalten;

  final Formatspalte datum;

  /// Die Betragsspalte; null genau dann, wenn der Betrag in zwei Spalten
  /// steht.
  final Formatspalte? betrag;

  final Formatspalte? soll, haben, empfaenger, zweck, status;

  final bool umkehren;

  static const version = 1;

  /// Liest ein gemerktes Format; null bei leerem Text, kaputtem JSON oder
  /// fehlenden und falschen Werten. Wirft nie: Ein unlesbares Format heißt
  /// nur, dass nichts gemerkt ist.
  static Importformat? ausJson(String text) {
    if (text.trim().isEmpty) return null;
    final Object? gelesen;
    try {
      gelesen = jsonDecode(text);
    } on FormatException {
      return null;
    }
    if (gelesen is! Map<String, Object?> || gelesen['v'] != version) return null;
    final Map<String, Object?> json = gelesen;
    final kopf = json['kopf'], spalten = json['spalten'], umkehren = json['umkehren'];
    if (kopf is! bool || umkehren is! bool || spalten is! int || spalten < 1) return null;
    final datum = _spalte(json['datum']);
    if (datum == null) return null;

    // Ein Wahlschlüssel darf fehlen oder null sein; steht etwas da, muss es
    // eine Spalte sein.
    var gueltig = true;
    Formatspalte? wahl(String schluessel) {
      final wert = json[schluessel];
      if (wert == null) return null;
      final spalte = _spalte(wert);
      if (spalte == null) gueltig = false;
      return spalte;
    }

    final betrag = wahl('betrag');
    final soll = wahl('soll');
    final haben = wahl('haben');
    final empfaenger = wahl('empfaenger');
    final zweck = wahl('zweck');
    final status = wahl('status');
    if (!gueltig) return null;
    // In zwei Spalten braucht es Soll und Haben.
    if (betrag == null && (soll == null || haben == null)) return null;
    return Importformat(
      kopf: kopf,
      spalten: spalten,
      datum: datum,
      betrag: betrag,
      soll: soll,
      haben: haben,
      empfaenger: empfaenger,
      zweck: zweck,
      status: status,
      umkehren: umkehren,
    );
  }

  static Formatspalte? _spalte(Object? wert) {
    if (wert is! Map<String, Object?>) return null;
    final name = wert['name'], nr = wert['nr'];
    if (name is! String || nr is! int || nr < 1) return null;
    return (name: name, nr: nr);
  }

  /// Das Format als JSON in fester Reihenfolge der Schlüssel.
  String zuJson() {
    Map<String, Object>? spalte(Formatspalte? s) =>
        s == null ? null : {'name': s.name, 'nr': s.nr};
    return jsonEncode({
      'v': version,
      'kopf': kopf,
      'spalten': spalten,
      'datum': spalte(datum),
      'betrag': spalte(betrag),
      'soll': spalte(soll),
      'haben': spalte(haben),
      'empfaenger': spalte(empfaenger),
      'zweck': spalte(zweck),
      'status': spalte(status),
      'umkehren': umkehren,
    });
  }

  /// Das Format der bestätigten [zuordnung] in [auszug].
  static Importformat aus(Spaltenzuordnung zuordnung, Kontoauszug auszug) {
    Formatspalte spalte(int i) {
      final name = i < auszug.spalten.length ? auszug.spalten[i].trim() : '';
      if (!auszug.kopf) return (name: name, nr: i + 1);
      final klein = name.toLowerCase();
      var nr = 0;
      for (var j = 0; j <= i && j < auszug.spalten.length; j++) {
        if (auszug.spalten[j].trim().toLowerCase() == klein) nr++;
      }
      return (name: name, nr: nr < 1 ? 1 : nr);
    }

    Formatspalte? wahl(int? i) => i == null ? null : spalte(i);
    return Importformat(
      kopf: auszug.kopf,
      spalten: auszug.spalten.length,
      datum: spalte(zuordnung.datum),
      betrag: zuordnung.zweiSpalten ? null : spalte(zuordnung.betrag),
      soll: wahl(zuordnung.soll),
      haben: wahl(zuordnung.haben),
      empfaenger: wahl(zuordnung.empfaenger),
      zweck: wahl(zuordnung.zweck),
      status: wahl(zuordnung.status),
      umkehren: zuordnung.umkehren,
    );
  }

  /// Sucht jede gemerkte Spalte in [auszug].
  ///
  /// Mit Kopfzeile zählt der Name, ohne Kopfzeile die Stelle – aber nur bei
  /// gleich vielen Spalten. Hat nur eines von beiden eine Kopfzeile, fehlt
  /// jede gemerkte Spalte. Ein fehlendes Wahlfeld bekommt den Vorschlag; eine
  /// gemerkte null bleibt null, weil sie bewusst „keine Spalte“ heißt.
  Formatanwendung anwenden(Kontoauszug auszug) {
    final vorschlag = auszug.vorschlag;
    final fehlendePflicht = <String>[];
    final fehlendeWahl = <String>[];

    int? finde(Formatspalte s) {
      if (kopf != auszug.kopf) return null;
      if (!kopf) {
        return spalten == auszug.spalten.length && s.nr <= auszug.spalten.length
            ? s.nr - 1
            : null;
      }
      final klein = s.name.trim().toLowerCase();
      var vorkommen = 0;
      for (final (i, name) in auszug.spalten.indexed) {
        if (name.trim().toLowerCase() == klein && ++vorkommen == s.nr) return i;
      }
      return null;
    }

    String bezeichnung(Formatspalte s) => s.name.isEmpty ? 'Spalte ${s.nr}' : s.name;

    int pflicht(Formatspalte s, int ersatz) {
      final i = finde(s);
      if (i != null) return i;
      fehlendePflicht.add(bezeichnung(s));
      return ersatz;
    }

    int? wahl(Formatspalte? s, int? ersatz) {
      if (s == null) return null;
      final i = finde(s);
      if (i != null) return i;
      fehlendeWahl.add(bezeichnung(s));
      return ersatz;
    }

    final datum = pflicht(this.datum, vorschlag.datum);
    final int betrag;
    int? soll, haben;
    final betragGemerkt = this.betrag, sollGemerkt = this.soll, habenGemerkt = this.haben;
    if (betragGemerkt == null) {
      soll = sollGemerkt == null ? vorschlag.soll : pflicht(sollGemerkt, vorschlag.betrag);
      haben = habenGemerkt == null ? vorschlag.haben : pflicht(habenGemerkt, vorschlag.betrag);
      betrag = haben ?? vorschlag.betrag;
    } else {
      betrag = pflicht(betragGemerkt, vorschlag.betrag);
      // Soll und Haben sind in einer Spalte nur der Rückfall für leere
      // Betragszellen; fehlen sie, gilt der des Vorschlags.
      soll = sollGemerkt == null ? null : (finde(sollGemerkt) ?? vorschlag.soll);
      haben = habenGemerkt == null ? null : (finde(habenGemerkt) ?? vorschlag.haben);
      if (betrag == soll || betrag == haben) soll = haben = null;
    }
    final empfaenger = wahl(this.empfaenger, vorschlag.empfaenger);
    final zweck = wahl(this.zweck, vorschlag.zweck);
    final status = wahl(this.status, vorschlag.status);

    return (
      zuordnung: Spaltenzuordnung(
        datum: datum,
        betrag: betrag,
        empfaenger: empfaenger,
        zweck: zweck,
        soll: soll,
        haben: haben,
        status: status,
        umkehren: umkehren,
        zweiSpalten: betragGemerkt == null,
      ),
      fehlendePflicht: fehlendePflicht,
      fehlendeWahl: fehlendeWahl,
    );
  }
}

/// Ergebnis von [Importformat.anwenden].
typedef Formatanwendung = ({
  // fehlende Wahlfelder schon aus dem Vorschlag ersetzt
  Spaltenzuordnung zuordnung,
  // gemerkte Namen, Reihenfolge datum, betrag, soll, haben
  List<String> fehlendePflicht,
  // gemerkte Namen, Reihenfolge empfaenger, zweck, status
  List<String> fehlendeWahl,
});

/// Wie die Zuordnung zustande kam.
enum Formatstufe {
  /// Nichts gemerkt: der Vorschlag.
  keins,

  /// Das gemerkte Format passt zur Datei.
  gemerkt,

  /// Das gemerkte Format passt nicht; die Zuordnung ist neu vorgeschlagen.
  neuVorgeschlagen,
}

/// Ergebnis von [formatWaehlen].
typedef Formatwahl = ({
  Spaltenzuordnung zuordnung,
  Formatstufe stufe,
  // nur bei gemerkt, sonst leer
  List<String> fehlendeWahl,
  // nur bei neuVorgeschlagen; leer, wenn nur weniger lesbar war
  List<String> fehlendePflicht,
  // umkehren kam true aus dem Format
  bool umkehrenGemerkt,
});

/// Welche Zuordnung beim Wählen oder Wechseln des Kontos gilt. [gemerkt] ist
/// das Format des Einlesevorgangs des Kontos mit der größten id, sonst null.
///
/// Das gemerkte Format gilt, wenn alle Pflichtspalten da sind und damit
/// mindestens so viele Zeilen lesbar sind wie mit dem Vorschlag – vorgemerkte
/// mitgezählt, sonst wäre eine gemerkte Status-Spalte immer im Nachteil.
/// Sonst gilt der Vorschlag; das Umkehren der Vorzeichen bleibt gemerkt.
Formatwahl formatWaehlen(Kontoauszug auszug, String? gemerkt) {
  final format = gemerkt == null ? null : Importformat.ausJson(gemerkt);
  if (format == null) {
    return (
      zuordnung: auszug.vorschlag,
      stufe: Formatstufe.keins,
      fehlendeWahl: const [],
      fehlendePflicht: const [],
      umkehrenGemerkt: false,
    );
  }
  int lesbar(Spaltenzuordnung z) {
    final u = auszug.umsaetze(z);
    return u.umsaetze.length + u.vorgemerkt;
  }

  final anwendung = format.anwenden(auszug);
  if (anwendung.fehlendePflicht.isEmpty &&
      lesbar(anwendung.zuordnung) >= lesbar(auszug.vorschlag)) {
    return (
      zuordnung: anwendung.zuordnung,
      stufe: Formatstufe.gemerkt,
      fehlendeWahl: anwendung.fehlendeWahl,
      fehlendePflicht: const [],
      umkehrenGemerkt: format.umkehren,
    );
  }
  return (
    zuordnung: auszug.vorschlag.mit(umkehren: format.umkehren),
    stufe: Formatstufe.neuVorgeschlagen,
    fehlendeWahl: const [],
    fehlendePflicht: anwendung.fehlendePflicht,
    umkehrenGemerkt: format.umkehren,
  );
}
