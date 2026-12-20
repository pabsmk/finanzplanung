import 'dart:collection';

import '../../core/excel/datum.dart';
import '../../core/format.dart';
import 'termine.dart';
import 'termingruppen.dart';

/// Höchstens so viele Tage im Voraus werden Erinnerungen bei Windows vorgemerkt.
/// Die Termine kommen aus der Vorschau der Terminliste; ist sie kürzer, reicht
/// der Plan nur bis zu ihrem Ende. Wer die App seltener öffnet, als die
/// Vorschau (höchstens dieses Jahr) reicht, verpasst spätere Erinnerungen.
const erinnerungsPlanungstage = 366;

/// Die wählbaren Vorläufe in Tagen; 0 heißt „nur am Tag selbst“.
const vorlaufAuswahl = [0, 1, 3, 7, 14, 30, 60];

/// Die wählbaren vollen Stunden für die Uhrzeit der Erinnerung.
const stundenAuswahl = [6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22];

/// Wie die App an Termine erinnert (Einstellungen „Benachrichtigungen“).
class Erinnerungseinstellungen {
  const Erinnerungseinstellungen({
    required this.aktiv,
    required this.vorlaufTage,
    required this.stunde,
    this.jeGruppe = const {},
  });

  final bool aktiv;

  /// So viele Tage vor dem Termin kommt die erste Erinnerung; 0: nur am Tag selbst.
  final int vorlaufTage;

  /// Volle Stunde (Ortszeit), zu der Windows die Erinnerung zeigt.
  final int stunde;

  /// Eigene Wahl je Gruppe; eine fehlende Gruppe folgt [vorlaufTage].
  final Map<Termingruppe, Gruppenwahl> jeGruppe;
}

/// „7 Tage vorher“ – wie der Vorlauf in Dialog und Einstellungen heißt.
String vorlaufText(int tage) => switch (tage) {
      <= 0 => 'nicht',
      1 => '1 Tag vorher',
      _ => '$tage Tage vorher',
    };

/// Wie eine Wahl im Auswahlfeld einer Gruppe heißt; `null`: keine eigene Wahl.
/// Der Vorlauf 0 heißt hier „nur am Tag selbst“, damit er neben „Nicht
/// erinnern“ nicht verwechselt wird.
String gruppenwahlText(Gruppenwahl? wahl) => switch (wahl) {
      null => 'Wie oben',
      Gruppenwahl(tage: null) => 'Nicht erinnern',
      Gruppenwahl(tage: 0) => 'nur am Tag selbst',
      Gruppenwahl(:final tage?) => vorlaufText(tage),
    };

/// Was an der Wahl je Gruppe vom Vorlauf für alle abweicht, etwa „1 Gruppe
/// mit eigenem Vorlauf, 2 ohne Erinnerung“; `null`, wenn nichts abweicht oder
/// die Benachrichtigungen aus sind. Eine eigene Wahl gleich dem Vorlauf für
/// alle zählt nicht: Die Zeile sagt, wo sich etwas anders verhält.
String? gruppenzusammenfassung(Erinnerungseinstellungen e) {
  if (!e.aktiv) return null;
  final stumm = e.jeGruppe.values.where((w) => w.nichtErinnern).length;
  final eigen = e.jeGruppe.values
      .where((w) => !w.nichtErinnern && w.tage != e.vorlaufTage)
      .length;
  if (stumm == Termingruppe.values.length) return 'Alle Gruppen ohne Erinnerung';
  String gruppen(int n) => n == 1 ? '1 Gruppe' : '$n Gruppen';
  return switch ((eigen, stumm)) {
    (0, 0) => null,
    (0, _) => '${gruppen(stumm)} ohne Erinnerung',
    (_, 0) => '${gruppen(eigen)} mit eigenem Vorlauf',
    _ => '${gruppen(eigen)} mit eigenem Vorlauf, $stumm ohne Erinnerung',
  };
}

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
///
/// Je Gruppe gilt ein eigener Vorlauf aus [jeGruppe]; eine Gruppe ohne
/// Erinnerung fällt ganz heraus. Eine Vorab-Erinnerung, deren Tag schon vorbei
/// ist, wird nicht nachgeholt. Weil die Stunde für alle Gruppen dieselbe ist,
/// bleibt es bei höchstens einer Erinnerung je Tag.
List<Erinnerung> planeErinnerungen({
  required Iterable<Termin> termine,
  required DateTime jetzt,
  required int vorlaufTage,
  required int stunde,
  Map<Termingruppe, Gruppenwahl> jeGruppe = const {},
  int planungstage = erinnerungsPlanungstage,
}) {
  final ende = jetzt.add(Duration(days: planungstage));
  final jeZeitpunkt = SplayTreeMap<DateTime, List<Erinnerungsposten>>();

  // Eine Ortszeit anzulegen kostet ein Vielfaches eines UTC-Tags, und Reihen
  // liefern Tausende Vorkommen weit hinter der Grenze der Planung. Darum
  // fällt erst am UTC-Tag heraus, was sicher vor heute oder nach dem letzten
  // Tag der Planung liegt, und jeder übrige Tag bekommt seine Ortszeit nur
  // einmal. Die Grenztage sind die Kalendertage in Ortszeit, wie die
  // Zeitpunkte selbst – auch wenn [jetzt] als UTC-Zeit kommt.
  final heute = jetzt.toLocal();
  final bis = ende.toLocal();
  final ersterTag = DateTime.utc(heute.year, heute.month, heute.day);
  final letzterTag = DateTime.utc(bis.year, bis.month, bis.day);
  final ortszeiten = HashMap<DateTime, DateTime>();

  void vormerken(Termin termin, int tage) {
    final d = termin.datum;
    final tag = DateTime.utc(d.year, d.month, d.day - tage);
    if (tag.isBefore(ersterTag) || tag.isAfter(letzterTag)) return;
    final zeitpunkt = ortszeiten[tag] ??= DateTime(tag.year, tag.month, tag.day, stunde);
    if (!zeitpunkt.isAfter(jetzt) || zeitpunkt.isAfter(ende)) return;
    (jeZeitpunkt[zeitpunkt] ??= []).add(Erinnerungsposten(termin: termin, tage: tage));
  }

  for (final termin in termine) {
    // Einträge ohne Art haben keine Gruppe und folgen immer dem Vorlauf für alle.
    final gruppe = termin.eintrag.gruppe;
    final wahl = gruppe == null ? null : jeGruppe[gruppe];
    if (wahl?.nichtErinnern ?? false) continue;
    final vorlauf = wahl?.tage ?? vorlaufTage;
    vormerken(termin, 0);
    if (vorlauf > 0) vormerken(termin, vorlauf);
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

/// Die Erinnerungen, die bei Windows vorgemerkt sein sollen – leer, wenn die
/// Benachrichtigungen aus sind. Anbieter und Dialog rechnen beide hiermit,
/// damit die Vorschau im Dialog genau dem späteren Plan entspricht.
List<Erinnerung> erinnerungsplanFuer({
  required Iterable<Termin> termine,
  required Erinnerungseinstellungen einstellungen,
  required DateTime jetzt,
}) =>
    einstellungen.aktiv
        ? planeErinnerungen(
            termine: termine,
            jetzt: jetzt,
            vorlaufTage: einstellungen.vorlaufTage,
            stunde: einstellungen.stunde,
            jeGruppe: einstellungen.jeGruppe,
          )
        : const [];
