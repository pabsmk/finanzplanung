import 'dart:collection';

import '../../core/excel/datum.dart';
import '../../core/format.dart';
import 'termine.dart';

/// So viele Tage im Voraus werden Erinnerungen bei Windows vorgemerkt. Wer die
/// App mindestens einmal im Jahr öffnet, verpasst deshalb keine.
const erinnerungsPlanungstage = 366;

/// Die wählbaren Vorläufe in Tagen; 0 heißt „nur am Tag selbst“.
const vorlaufAuswahl = [0, 1, 3, 7, 14, 30];

/// Die wählbaren vollen Stunden für die Uhrzeit der Erinnerung.
const stundenAuswahl = [6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22];

/// Wie die App an Termine erinnert (Einstellungen „Benachrichtigungen“).
class Erinnerungseinstellungen {
  const Erinnerungseinstellungen({
    required this.aktiv,
    required this.vorlaufTage,
    required this.stunde,
  });

  final bool aktiv;

  /// So viele Tage vor dem Termin kommt die erste Erinnerung; 0: nur am Tag selbst.
  final int vorlaufTage;

  /// Volle Stunde (Ortszeit), zu der Windows die Erinnerung zeigt.
  final int stunde;
}

/// „7 Tage vorher“ – wie der Vorlauf in Dialog und Einstellungen heißt.
String vorlaufText(int tage) => switch (tage) {
      <= 0 => 'nicht',
      1 => '1 Tag vorher',
      _ => '$tage Tage vorher',
    };

/// „09:00 Uhr“.
String uhrzeitText(int stunde) => '${stunde.toString().padLeft(2, '0')}:00 Uhr';

/// Ein Termin innerhalb einer Erinnerung.
class Erinnerungsposten {
  const Erinnerungsposten({required this.termin, required this.tage});

  final Termin termin;

  /// Tage vom Tag der Erinnerung bis zum Termin; 0 am Tag selbst.
  final int tage;
}

/// Eine Benachrichtigung, die Windows zu [zeitpunkt] zeigt. Alle Termine, an
/// die zur selben Zeit zu erinnern ist, stehen gemeinsam darin.
class Erinnerung {
  const Erinnerung({required this.zeitpunkt, required this.posten});

  /// Ortszeit.
  final DateTime zeitpunkt;

  /// Mindestens ein Termin; die am Tag selbst fälligen zuerst.
  final List<Erinnerungsposten> posten;

  /// Kennung bei Windows: ein Tag hat höchstens eine Erinnerung. Die Kennungen
  /// unter 1000 bleiben frei, z. B. für die Probe.
  int get id => 1000 + tageZwischen(DateTime.utc(2020), zeitpunkt);

  bool get _einheitlich => posten.every((p) => p.tage == posten.first.tage);

  String get titel {
    if (posten.length == 1) return posten.single.termin.eintrag.bezeichnung;
    return _einheitlich
        ? '${posten.length} Termine ${faelligText(posten.first.tage)} fällig'
        : '${posten.length} Termine stehen an';
  }

  /// Der Text unter dem Titel: eine oder zwei Zeilen.
  List<String> get zeilen {
    if (posten.length == 1) {
      final p = posten.single;
      final wann = p.tage == 0
          ? 'Heute fällig'
          : '${_gross(faelligText(p.tage))} fällig (${datumText(p.termin.datum)})';
      return ['$wann · ${p.termin.eintrag.bereich}'];
    }
    final zeilen = [
      for (final p in posten)
        _einheitlich
            ? p.termin.eintrag.bezeichnung
            : '${_gross(faelligText(p.tage))}: ${p.termin.eintrag.bezeichnung}',
    ];
    // Der Rest steht in der Terminliste, die ein Klick öffnet.
    if (zeilen.length > _hoechstzeilen) {
      final rest = zeilen.length - (_hoechstzeilen - 1);
      zeilen
        ..removeRange(_hoechstzeilen - 1, zeilen.length)
        ..add('und $rest weitere');
    }
    return zeilen;
  }

  /// Alle Zeilen als ein Text.
  String get text => zeilen.join('\n');
}

/// Eine Windows-Benachrichtigung zeigt unter dem Titel zwei Textzeilen.
const _hoechstzeilen = 2;

String _gross(String text) => text[0].toUpperCase() + text.substring(1);

/// Plant die Erinnerungen der nächsten [planungstage] Tage: zu jedem Termin
/// eine am Tag selbst und – bei [vorlaufTage] größer 0 – eine vorab, jeweils
/// zur vollen [stunde]. Was nicht mehr in der Zukunft liegt, entfällt: Über
/// Fälliges und Überfälliges unterrichtet das Dashboard.
List<Erinnerung> planeErinnerungen({
  required Iterable<Termin> termine,
  required DateTime jetzt,
  required int vorlaufTage,
  required int stunde,
  int planungstage = erinnerungsPlanungstage,
}) {
  final ende = jetzt.add(Duration(days: planungstage));
  final jeZeitpunkt = SplayTreeMap<DateTime, List<Erinnerungsposten>>();

  void vormerken(Termin termin, int tage) {
    final d = termin.datum;
    final zeitpunkt = DateTime(d.year, d.month, d.day - tage, stunde);
    if (!zeitpunkt.isAfter(jetzt) || zeitpunkt.isAfter(ende)) return;
    (jeZeitpunkt[zeitpunkt] ??= []).add(Erinnerungsposten(termin: termin, tage: tage));
  }

  for (final termin in termine) {
    vormerken(termin, 0);
    if (vorlaufTage > 0) vormerken(termin, vorlaufTage);
  }

  return [
    for (final e in jeZeitpunkt.entries)
      Erinnerung(
        zeitpunkt: e.key,
        // Stabil sortiert: am Tag selbst Fälliges zuerst, sonst wie in der Terminliste.
        posten: [
          for (final p in e.value)
            if (p.tage == 0) p,
          for (final p in e.value)
            if (p.tage != 0) p,
        ],
      ),
  ];
}
