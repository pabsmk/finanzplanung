import 'dart:convert';

/// Was die Prüfung nach einer Umstellung ergeben hat.
class Pruefergebnis {
  const Pruefergebnis({
    required this.dateiInOrdnung,
    required this.verglichen,
    this.abweichungen = const [],
  });

  /// SQLite hat an der Datei der Datenbank nichts auszusetzen.
  final bool dateiInOrdnung;

  /// Die Zahl der Einträge wurde mit der Kopie von vorher verglichen – ohne
  /// lesbare Kopie geht das nicht.
  final bool verglichen;

  /// Was aufgefallen ist, für den Nutzer geschrieben; je Befund ein Eintrag.
  final List<String> abweichungen;

  bool get inOrdnung => dateiInOrdnung && abweichungen.isEmpty;

  Map<String, Object?> alsJson() => {
        'dateiInOrdnung': dateiInOrdnung,
        'verglichen': verglichen,
        'abweichungen': abweichungen,
      };

  static Pruefergebnis? ausJson(Object? json) {
    if (json is! Map) return null;
    final dateiInOrdnung = json['dateiInOrdnung'];
    final verglichen = json['verglichen'];
    final abweichungen = json['abweichungen'];
    // Lieber noch einmal prüfen als ein halbes Ergebnis für ein gutes halten.
    if (dateiInOrdnung is! bool || verglichen is! bool) return null;
    return Pruefergebnis(
      dateiInOrdnung: dateiInOrdnung,
      verglichen: verglichen,
      abweichungen: [
        if (abweichungen is List)
          for (final abweichung in abweichungen) '$abweichung',
      ],
    );
  }
}

/// Was beim Umstellen der Datenbank auf einen neuen Stand geschehen ist. Die
/// App meldet es dem Nutzer einmal; bis dahin steht der Bericht in den
/// Einstellungen und übersteht so auch einen Absturz.
class Umstellungsbericht {
  const Umstellungsbericht({
    required this.von,
    required this.nach,
    this.kopie,
    this.ohneKopie,
    this.pruefung,
  });

  /// Stand des Schemas vor und nach der Umstellung.
  final int von;
  final int nach;

  /// Dateiname der Kopie von vorher im Datenordner – kein Pfad: So stimmt er
  /// auch, nachdem der Datenordner umgezogen ist. `null`, wenn keine entstand.
  final String? kopie;

  /// Warum keine Kopie entstand, für den Nutzer geschrieben.
  final String? ohneKopie;

  /// `null`, solange die Prüfung nach der Umstellung aussteht.
  final Pruefergebnis? pruefung;

  /// Derselbe Bericht mit dem Ergebnis der Prüfung.
  Umstellungsbericht mit({required Pruefergebnis pruefung}) => Umstellungsbericht(
        von: von,
        nach: nach,
        kopie: kopie,
        ohneKopie: ohneKopie,
        pruefung: pruefung,
      );

  Map<String, Object?> alsJson() => {
        'von': von,
        'nach': nach,
        'kopie': kopie,
        'ohneKopie': ohneKopie,
        'pruefung': pruefung?.alsJson(),
      };

  /// Der Bericht als Text, wie er in den Einstellungen steht.
  String alsText() => jsonEncode(alsJson());

  /// Liest, was [alsText] geschrieben hat; `null`, wenn [text] leer ist oder
  /// sich nicht lesen lässt.
  static Umstellungsbericht? lies(String text) {
    if (text.trim().isEmpty) return null;
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return null;
    }
    if (json is! Map) return null;
    final von = json['von'];
    final nach = json['nach'];
    final kopie = json['kopie'];
    final ohneKopie = json['ohneKopie'];
    if (von is! int || nach is! int) return null;
    return Umstellungsbericht(
      von: von,
      nach: nach,
      kopie: kopie is String && kopie.isNotEmpty ? kopie : null,
      ohneKopie: ohneKopie is String && ohneKopie.isNotEmpty ? ohneKopie : null,
      pruefung: Pruefergebnis.ausJson(json['pruefung']),
    );
  }
}
