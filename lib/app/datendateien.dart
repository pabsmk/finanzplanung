import 'dart:io';

/// Was die App außer der Datenbank selbst in den Datenordner legt.
enum Dateiart {
  /// Kopie aus dem Jahresabschluss, z. B. `finanzplanung-archiv-2025.sqlite`.
  jahresarchiv,

  /// Kopie vor einer Umstellung der Datenbank, z. B.
  /// `finanzplanung-vor-update-schema14-2026-12-03.sqlite`.
  vorUpdate,

  /// Datenbank, die beim Wechsel des Datenordners ersetzt und dafür
  /// beiseitegelegt wurde, z. B. `finanzplanung-ersetzt-2026-12-03.sqlite`.
  ersetzt,

  /// Sicherung – täglich oder von Hand angelegt, z. B.
  /// `finanzplanung-sicherung-2026-12-03-081200.sqlite`.
  sicherung,

  /// Datenbank, die beim Zurückholen einer Sicherung ersetzt und dafür
  /// beiseitegelegt wurde, z. B.
  /// `finanzplanung-vor-wiederherstellung-2026-12-03-081200.sqlite`.
  vorWiederherstellung,

  /// Stand zum Ende eines Jahres: die erste Sicherung des Jahres danach,
  /// beim ersten Start im neuen Jahr beiseitegelegt, z. B.
  /// `finanzplanung-jahresende-2026.sqlite`.
  jahresende,
}

/// Eine Datei der App im Datenordner, an ihrem Namen erkannt.
class Datendatei {
  const Datendatei({
    required this.datei,
    required this.art,
    required this.zeitpunkt,
    this.stand,
    this.nummer = 1,
  });

  final File datei;
  final Dateiart art;

  /// Wann sie entstanden ist, so genau ihr Name es sagt: der Tag, bei
  /// Sicherungen und beim Stand vor einer Wiederherstellung auch die Uhrzeit,
  /// beim Jahresarchiv und beim Stand zum Jahresende der letzte Tag des
  /// Jahres. Die Änderungszeit der Datei taugt dafür nicht – ein Umzug und
  /// ein Cloud-Abgleich setzen sie neu.
  final DateTime zeitpunkt;

  /// Stand des Schemas, den der Name nennt – nur bei [Dateiart.vorUpdate].
  final int? stand;

  /// Die wievielte Datei dieses Namens es ist (`…-2.sqlite`); ohne Zusatz die
  /// erste.
  final int nummer;

  String get pfad => datei.path;
  String get name => Datendateien.nameVon(datei.path);
}

/// Kennt die Dateien, die die App neben die Datenbank legt: erkennt sie am
/// Namen, listet sie auf und räumt alte weg. Was hier kein Muster trifft,
/// fasst die App nicht an.
class Datendateien {
  Datendateien({required this._uhr});

  final DateTime Function() _uhr;

  /// Name der Datenbankdatei im Datenordner.
  static const datenbank = 'finanzplanung.sqlite';

  /// So viele Dateien einer Art bleiben beim Aufräumen liegen, die neuesten
  /// zuerst. Eine Art, die hier fehlt, räumt die App nie von selbst weg.
  static const behalten = {Dateiart.vorUpdate: 3, Dateiart.vorWiederherstellung: 3};

  /// Was SQLite neben eine geöffnete Datenbank legt. Die Begleiter gehören zu
  /// ihr: Wer die Datenbank umbenennt, kopiert oder löscht, nimmt sie mit –
  /// ein Journal neben einer anderen Datei spielte SQLite in diese ein.
  static const begleiter = ['-journal', '-wal', '-shm'];

  /// Die Arten, die außer dem Tag die Uhrzeit im Namen tragen – so liegen
  /// mehrere von einem Tag nebeneinander – mit dem Anfang ihres Namens.
  static const _mitUhrzeit = {
    Dateiart.sicherung: 'finanzplanung-sicherung',
    Dateiart.vorWiederherstellung: 'finanzplanung-vor-wiederherstellung',
  };

  /// Anfang des Namens einer Datei mit dem Stand zum Jahresende.
  static const _jahresendanfang = 'finanzplanung-jahresende';

  static const _uhrzeitmuster = r'-(\d{4})-(\d{2})-(\d{2})-(\d{2})(\d{2})(\d{2})';
  static const _nummernmuster = r'(?:-(\d{1,6}))?\.sqlite$';

  /// Erst nach dieser Zeit gilt eine angefangene Kopie als liegen geblieben –
  /// eine frische kann einem zweiten, gerade laufenden Start gehören.
  static const restAlter = Duration(days: 1);

  /// Je Art der ganze Name: erst, was die Art ausmacht, dann bei mehreren
  /// Dateien desselben Namens die laufende Nummer.
  static final _muster = {
    Dateiart.jahresarchiv: RegExp(r'^finanzplanung-archiv-(\d{4})(?:-(\d{1,6}))?\.sqlite$'),
    Dateiart.vorUpdate: RegExp(
      r'^finanzplanung-vor-update-schema(\d{1,6})-(\d{4})-(\d{2})-(\d{2})(?:-(\d{1,6}))?\.sqlite$',
    ),
    Dateiart.ersetzt: RegExp(
      r'^finanzplanung-ersetzt-(\d{4})-(\d{2})-(\d{2})(?:-(\d{1,6}))?\.sqlite$',
    ),
    Dateiart.jahresende: RegExp('^$_jahresendanfang-' r'(\d{4})' '$_nummernmuster'),
    for (final MapEntry(key: art, value: anfang) in _mitUhrzeit.entries)
      art: RegExp('^$anfang$_uhrzeitmuster$_nummernmuster'),
  };

  /// Der vorläufige Name einer Kopie, solange sie geschrieben wird
  /// (`<Ziel>.<Prozessnummer>.teil`), und das Journal dazu.
  static final _restmuster = RegExp(r'^(.+\.sqlite)\.\d+\.teil(?:-journal)?$');

  /// Der Dateiname am Ende von [pfad].
  static String nameVon(String pfad) => pfad.substring(pfad.lastIndexOf(RegExp(r'[\\/]')) + 1);

  /// Der Tag aus den Ziffern eines Namens; `null`, wenn es ihn nicht gibt.
  static DateTime? _tag(String jahr, String monat, String tag) {
    final datum = DateTime(int.parse(jahr), int.parse(monat), int.parse(tag));
    return datum.month == int.parse(monat) && datum.day == int.parse(tag) ? datum : null;
  }

  /// Tag und Uhrzeit aus den Ziffern eines Namens; `null`, wenn es sie nicht
  /// gibt.
  static DateTime? _sekunde(List<String?> teile) {
    final tag = _tag(teile[0]!, teile[1]!, teile[2]!);
    final [stunde, minute, sekunde] = [for (final teil in teile.skip(3).take(3)) int.parse(teil!)];
    if (tag == null || stunde > 23 || minute > 59 || sekunde > 59) return null;
    return DateTime(tag.year, tag.month, tag.day, stunde, minute, sekunde);
  }

  /// Name einer Datei der Art [art], die zum Zeitpunkt [zeit] entsteht – für
  /// die Arten, die Tag und Uhrzeit im Namen tragen. [nummer] unterscheidet
  /// mehrere aus derselben Sekunde.
  static String zeitname(Dateiart art, DateTime zeit, {int nummer = 1}) {
    final anfang = _mitUhrzeit[art];
    if (anfang == null) throw ArgumentError.value(art, 'art', 'trägt keine Uhrzeit im Namen');
    String ziffern(int wert, [int breite = 2]) => wert.toString().padLeft(breite, '0');
    final name = '$anfang-${ziffern(zeit.year, 4)}-${ziffern(zeit.month)}-${ziffern(zeit.day)}-'
        '${ziffern(zeit.hour)}${ziffern(zeit.minute)}${ziffern(zeit.second)}';
    return nummer <= 1 ? '$name.sqlite' : '$name-$nummer.sqlite';
  }

  /// Name der Datei mit dem Stand zum Ende des Jahres [jahr]. [nummer]
  /// unterscheidet mehrere zum selben Jahr.
  static String jahresendname(int jahr, {int nummer = 1}) {
    final name = '$_jahresendanfang-${jahr.toString().padLeft(4, '0')}';
    return nummer <= 1 ? '$name.sqlite' : '$name-$nummer.sqlite';
  }

  /// Liest aus dem Namen von [datei], was für eine Datei der App sie ist;
  /// `null` bei jeder anderen.
  static Datendatei? erkenne(File datei) {
    final name = nameVon(datei.path);
    for (final MapEntry(key: art, value: muster) in _muster.entries) {
      final treffer = muster.firstMatch(name);
      if (treffer == null) continue;
      final teile = [for (var i = 1; i <= treffer.groupCount; i++) treffer.group(i)];
      final DateTime? zeitpunkt;
      int? stand;
      switch (art) {
        case Dateiart.jahresarchiv || Dateiart.jahresende:
          zeitpunkt = DateTime(int.parse(teile[0]!), 12, 31);
        case Dateiart.vorUpdate:
          stand = int.parse(teile[0]!);
          zeitpunkt = _tag(teile[1]!, teile[2]!, teile[3]!);
        case Dateiart.ersetzt:
          zeitpunkt = _tag(teile[0]!, teile[1]!, teile[2]!);
        case Dateiart.sicherung || Dateiart.vorWiederherstellung:
          zeitpunkt = _sekunde(teile);
      }
      if (zeitpunkt == null) return null;
      return Datendatei(
        datei: datei,
        art: art,
        zeitpunkt: zeitpunkt,
        stand: stand,
        nummer: int.parse(teile.last ?? '1'),
      );
    }
    return null;
  }

  /// Ob [name] der Rest einer angefangenen Kopie ist – der Datenbank selbst
  /// oder einer der Dateien, die die App neben sie legt.
  static bool istRest(String name) {
    final ziel = _restmuster.firstMatch(name)?.group(1);
    return ziel != null && (ziel == datenbank || erkenne(File(ziel)) != null);
  }

  static List<File> _dateien(String ordner) {
    try {
      final verzeichnis = Directory(ordner);
      if (!verzeichnis.existsSync()) return const [];
      return verzeichnis.listSync().whereType<File>().toList();
    } on FileSystemException {
      // Ein Ordner, der sich nicht lesen lässt, hat nichts zu bieten.
      return const [];
    }
  }

  /// Die Dateien der App in [ordner], die neueste zuerst – mit [art] nur die
  /// dieser Art. Ein Ordner, den es nicht gibt, hat keine. Dateien, deren Name
  /// keine Uhrzeit nennt, stehen hinter denen desselben Tages mit Uhrzeit.
  List<Datendatei> liste(String ordner, {Dateiart? art}) {
    final gefunden = [
      for (final datei in _dateien(ordner))
        if (erkenne(datei) case final erkannt? when art == null || erkannt.art == art) erkannt,
    ];
    int vergleiche(Datendatei a, Datendatei b) {
      for (final unterschied in [
        b.zeitpunkt.compareTo(a.zeitpunkt),
        (b.stand ?? 0).compareTo(a.stand ?? 0),
        b.nummer.compareTo(a.nummer),
      ]) {
        if (unterschied != 0) return unterschied;
      }
      return b.name.compareTo(a.name);
    }

    return gefunden..sort(vergleiche);
  }

  /// Räumt in [ordner] auf: Von jeder Art aus [behalten] bleiben die neuesten
  /// so vielen Dateien liegen – dazu ebenso viele, deren Zeitpunkt nicht nach
  /// der Uhr liegt –, und liegen gebliebene Reste angefangener Kopien
  /// verschwinden. Dateien, deren Name in [geschuetzt] steht, bleiben in jedem
  /// Fall. Mit einer Datei verschwinden ihre [begleiter]. Was sich nicht
  /// löschen lässt, bleibt liegen.
  void raeumeAuf(
    String ordner, {
    Map<Dateiart, int> behalten = Datendateien.behalten,
    Set<String> geschuetzt = const {},
  }) {
    final jetzt = _uhr();
    for (final MapEntry(key: art, value: anzahl) in behalten.entries) {
      final alle = liste(ordner, art: art);
      // Lief die Uhr des Rechners einmal vor, belegen Dateien „aus der
      // Zukunft“ sonst dauerhaft alle Plätze, und jeder neue Lauf löscht den
      // echten Stand vom Vortag. Sie bleiben deshalb liegen, bis die Uhr sie
      // einholt – die jüngsten Stände bis jetzt aber auch.
      final bleiben = {
        ...alle.take(anzahl).map((d) => d.name),
        ...alle.where((d) => !d.zeitpunkt.isAfter(jetzt)).take(anzahl).map((d) => d.name),
        ...geschuetzt,
      };
      for (final alt in alle) {
        if (bleiben.contains(alt.name) || !_loesche(alt.datei)) continue;
        for (final endung in begleiter) {
          final daneben = File('${alt.pfad}$endung');
          if (daneben.existsSync()) _loesche(daneben);
        }
      }
    }
    for (final datei in _dateien(ordner)) {
      final name = nameVon(datei.path);
      if (!istRest(name) || geschuetzt.contains(name)) continue;
      try {
        if (jetzt.difference(datei.lastModifiedSync()) > restAlter) _loesche(datei);
      } on FileSystemException {
        // Inzwischen verschwunden – umso besser.
      }
    }
  }

  /// Ob [datei] danach weg ist.
  static bool _loesche(File datei) {
    try {
      datei.deleteSync();
      return true;
    } on FileSystemException {
      // Bleibt liegen.
      return false;
    }
  }
}
