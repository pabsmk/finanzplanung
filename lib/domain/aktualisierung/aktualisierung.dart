/// Versionsnummer nach dem Muster `1.2.3`.
class Versionsnummer implements Comparable<Versionsnummer> {
  const Versionsnummer(this.haupt, [this.neben = 0, this.korrektur = 0]);

  final int haupt;
  final int neben;
  final int korrektur;

  static final _muster = RegExp(
    r'^[vV]?(\d{1,6})(?:\.(\d{1,6}))?(?:\.(\d{1,6}))?(?:\+[0-9A-Za-z.-]+)?$',
  );

  /// Liest `1.2.3`, `v1.2.3`, `1.2` und `1.2.3+4`. Vorabversionen wie
  /// `1.2.3-beta` und alles andere ergeben `null` – sie werden nicht angeboten.
  static Versionsnummer? lies(String text) {
    final treffer = _muster.firstMatch(text.trim());
    if (treffer == null) return null;
    int teil(int gruppe) => int.parse(treffer.group(gruppe) ?? '0');
    return Versionsnummer(teil(1), teil(2), teil(3));
  }

  @override
  int compareTo(Versionsnummer andere) {
    if (haupt != andere.haupt) return haupt.compareTo(andere.haupt);
    if (neben != andere.neben) return neben.compareTo(andere.neben);
    return korrektur.compareTo(andere.korrektur);
  }

  bool operator >(Versionsnummer andere) => compareTo(andere) > 0;

  @override
  bool operator ==(Object other) => other is Versionsnummer && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(haupt, neben, korrektur);

  @override
  String toString() => '$haupt.$neben.$korrektur';
}

/// Das Installationsprogramm, das einer Veröffentlichung beiliegt.
class Installerdatei {
  const Installerdatei({
    required this.name,
    required this.adresse,
    required this.groesse,
    this.sha256,
  });

  /// So heißt das Installationsprogramm: `Finanzplanung-Setup-1.2.3.exe`. Der
  /// Name wird zum Dateinamen auf der Platte – das Muster lässt deshalb keine
  /// Pfadtrenner zu.
  static final namensmuster = RegExp(r'^Finanzplanung-Setup-[0-9A-Za-z._-]{1,40}\.exe$');

  final String name;
  final Uri adresse;

  /// Größe in Bytes.
  final int groesse;

  /// Prüfsumme in Hex-Schreibweise; ohne sie installiert die App nichts selbst.
  final String? sha256;

  Map<String, Object?> alsJson() => {
        'name': name,
        'adresse': adresse.toString(),
        'groesse': groesse,
        'sha256': sha256,
      };

  static Installerdatei? ausJson(Object? json) {
    if (json is! Map) return null;
    final name = json['name'];
    final adresse = Uri.tryParse('${json['adresse']}');
    final groesse = json['groesse'];
    final summe = json['sha256'];
    if (name is! String || !namensmuster.hasMatch(name)) return null;
    if (adresse == null || groesse is! int) return null;
    return Installerdatei(
      name: name,
      adresse: adresse,
      groesse: groesse,
      sha256: summe is String ? summe : null,
    );
  }
}

/// Eine veröffentlichte Version der App.
class Veroeffentlichung {
  const Veroeffentlichung({
    required this.version,
    required this.seite,
    this.hinweise = '',
    this.veroeffentlicht,
    this.installer,
  });

  final Versionsnummer version;

  /// Die Seite der Veröffentlichung im Browser.
  final Uri seite;

  /// „Was ist neu“ als schlichter Text.
  final String hinweise;
  final DateTime? veroeffentlicht;

  /// `null`, wenn der Veröffentlichung kein Installationsprogramm beiliegt.
  final Installerdatei? installer;

  /// Liest die Antwort von GitHub auf `/repos/<Projekt>/releases/latest`.
  /// Entwürfe, Vorabversionen und Antworten ohne lesbare Versionsnummer
  /// ergeben `null`.
  static Veroeffentlichung? ausGithub(Map<String, Object?> json) {
    if (json['draft'] == true || json['prerelease'] == true) return null;
    final version = Versionsnummer.lies('${json['tag_name'] ?? ''}');
    final seite = Uri.tryParse('${json['html_url'] ?? ''}');
    if (version == null || seite == null || !seite.hasScheme) return null;

    Installerdatei? installer;
    final anhaenge = json['assets'];
    if (anhaenge is List) {
      for (final anhang in anhaenge) {
        if (anhang is! Map) continue;
        final name = anhang['name'];
        final adresse = Uri.tryParse('${anhang['browser_download_url'] ?? ''}');
        final groesse = anhang['size'];
        if (name is! String || !Installerdatei.namensmuster.hasMatch(name)) continue;
        if (adresse == null || !adresse.hasScheme || groesse is! int) continue;
        installer = Installerdatei(
          name: name,
          adresse: adresse,
          groesse: groesse,
          sha256: _pruefsumme(anhang['digest']),
        );
        break;
      }
    }
    final body = json['body'];
    return Veroeffentlichung(
      version: version,
      seite: seite,
      hinweise: hinweistext(body is String ? body : ''),
      veroeffentlicht: DateTime.tryParse('${json['published_at'] ?? ''}')?.toLocal(),
      installer: installer,
    );
  }

  Map<String, Object?> alsJson() => {
        'version': '$version',
        'seite': seite.toString(),
        'hinweise': hinweise,
        'veroeffentlicht': veroeffentlicht?.toIso8601String(),
        'installer': installer?.alsJson(),
      };

  static Veroeffentlichung? ausJson(Object? json) {
    if (json is! Map) return null;
    final version = Versionsnummer.lies('${json['version'] ?? ''}');
    final seite = Uri.tryParse('${json['seite'] ?? ''}');
    if (version == null || seite == null || !seite.hasScheme) return null;
    final hinweise = json['hinweise'];
    return Veroeffentlichung(
      version: version,
      seite: seite,
      hinweise: hinweise is String ? hinweise : '',
      veroeffentlicht: DateTime.tryParse('${json['veroeffentlicht'] ?? ''}'),
      installer: Installerdatei.ausJson(json['installer']),
    );
  }
}

final _sha256 = RegExp(r'^sha256:([0-9a-fA-F]{64})$');

/// GitHub nennt die Prüfsumme eines Anhangs als `sha256:<64 Hex-Zeichen>`.
String? _pruefsumme(Object? digest) {
  if (digest is! String) return null;
  return _sha256.firstMatch(digest.trim())?.group(1)?.toLowerCase();
}

/// Macht aus den Hinweisen einer Veröffentlichung (Markdown) schlichten Text:
/// Überschriften ohne Rauten, Aufzählungen mit Punkt, Verweise ohne Adresse.
String hinweistext(String markdown) {
  final zeilen = <String>[];
  for (final roh in markdown.replaceAll('\r\n', '\n').split('\n')) {
    var zeile = roh.trimRight();
    zeile = zeile.replaceFirst(RegExp(r'^\s{0,3}#{1,6}\s+'), '');
    zeile = zeile.replaceFirstMapped(RegExp(r'^(\s*)[-*+]\s+'), (m) => '${m.group(1)}• ');
    zeile = zeile.replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]*\)'), (m) => m.group(1)!);
    zeile = zeile.replaceAll(RegExp(r'\*\*|__|`'), '');
    // Mehrere Leerzeilen hintereinander bringen nichts.
    if (zeile.trim().isEmpty && (zeilen.isEmpty || zeilen.last.isEmpty)) continue;
    zeilen.add(zeile.trim().isEmpty ? '' : zeile);
  }
  while (zeilen.isNotEmpty && zeilen.last.isEmpty) {
    zeilen.removeLast();
  }
  return zeilen.join('\n');
}
