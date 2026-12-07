import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/db/umstellungsbericht.dart';
import '../data/umstellungspruefung.dart';
import 'anbieter.dart';
import 'speicherort.dart';

/// Was der Start ergeben hat: Die Datenbank ist offen und – wenn es nötig war –
/// umgestellt und geprüft.
class Startergebnis {
  const Startergebnis({this.ordner, this.bericht});

  /// Ordner, in dem die Datei der Datenbank liegt; `null` bei einer Datenbank
  /// im Arbeitsspeicher.
  final String? ordner;

  /// Die Umstellung, die die App dem Nutzer noch nicht gemeldet hat, mit dem
  /// Ergebnis der Prüfung danach; `null`, wenn es nichts zu melden gibt.
  final Umstellungsbericht? bericht;

  /// Voller Pfad der Kopie vom Stand vor der Umstellung; `null`, wenn es keine
  /// gibt.
  String? get kopie {
    final name = bericht?.kopie;
    return ordner == null || name == null ? null : Speicherortdienst.pfad(ordner!, name);
  }

  /// Die Prüfung nach der Umstellung hat etwas gefunden. Dann räumt die App
  /// nichts von selbst weg: Eine ältere Kopie kann noch gebraucht werden.
  bool get befund => !(bericht?.pruefung?.inOrdnung ?? true);
}

/// Merkt sich bis zum Ende der Sitzung, dass die Prüfung nach einer Umstellung
/// etwas gefunden hat. Der Bericht selbst verschwindet, sobald der Nutzer ihn
/// bestätigt hat – geklärt ist damit noch nichts. Öffnet die App die Datenbank
/// danach noch einmal, etwa nach einem Wechsel des Datenordners, räumt sie
/// deshalb weiterhin nichts von selbst weg.
///
/// Dazu merkt sie sich die Dateien, die in dieser Sitzung kein Aufräumen
/// löschen darf.
class Sitzungsbefund {
  bool gefunden = false;

  /// Namen von Dateien im Datenordner, die bis zum Ende der Sitzung liegen
  /// bleiben – etwa der Stand, den ein Wiederherstellen beiseitegelegt hat.
  /// Steht die Uhr hinter älteren Ständen derselben Art, wäre er dem Namen
  /// nach der älteste und fiele dem nächsten Aufräumen zum Opfer.
  final geschuetzt = <String>{};
}

final sitzungsbefundProvider = Provider<Sitzungsbefund>((ref) => Sitzungsbefund());

/// Die Datenbank ließ sich beim Start nicht öffnen oder nicht umstellen.
class Startfehler implements Exception {
  const Startfehler({required this.ursache, required this.ort, this.umstellung});

  /// Der Fehler, an dem es lag.
  final Object ursache;

  /// Der Datenordner, nach dem Fehler neu gelesen – mit dem Stand, den die
  /// Datei jetzt hat.
  final Speicherort ort;

  /// Die Umstellung, die beim Öffnen begonnen hat; `null`, wenn es nicht so
  /// weit kam oder nichts umzustellen war.
  final Umstellungsbericht? umstellung;

  /// Die Datenbank stammt aus einer neueren Version der App.
  bool get zuNeu => ort.zuNeu;

  /// Die Umstellung ist abgebrochen, und die Datei steht im Stand von vorher.
  bool get unveraendert => umstellung != null && ort.stand == umstellung!.von;

  /// Voller Pfad der Datenbankdatei.
  String get datei => Speicherortdienst.pfad(ort.ordner, datenbankdatei);

  /// Voller Pfad der Kopie, die vor der Umstellung entstanden ist; `null`,
  /// wenn es keine gibt.
  String? get kopie {
    final name = umstellung?.kopie;
    return name == null ? null : Speicherortdienst.pfad(ort.ordner, name);
  }

  /// Der technische Text des Fehlers.
  String get meldung => '$ursache';

  @override
  String toString() => meldung;
}

/// Öffnet die Datenbank – dabei stellt sie sich um, wenn sie älter ist als die
/// App –, prüft das Ergebnis einer Umstellung und räumt im Datenordner auf,
/// solange die Prüfung in dieser Sitzung nichts gefunden hat. Erst danach
/// zeigt die App ihren Inhalt. Scheitert der Start, ist der Fehler ein
/// [Startfehler], und die Datei ist wieder frei.
///
/// Der Anbieter wiederholt einen gescheiterten Start nicht von selbst: Jeder
/// Anlauf legt vor einer Umstellung eine weitere Kopie an, und der Fehler soll
/// sofort dastehen. Neu versucht wird, wenn [datenbankProvider] oder dieser
/// Anbieter verworfen wird.
final datenbankstartProvider = FutureProvider<Startergebnis>(
  (ref) async {
    final dienst = ref.watch(speicherortdienstProvider);
    final sitzung = ref.watch(sitzungsbefundProvider);
    // Fehlt die Datenbank, wird sie gar nicht erst angefasst: Der Fehler
    // nennt dann nur, was fehlt, und es bleibt nichts zu schließen.
    final vorher = await dienst.aktuell();
    if (vorher.fehlt) {
      throw Startfehler(
        ursache: 'Im Ordner ${vorher.ordner} liegt keine Datei $datenbankdatei.',
        ort: vorher,
      );
    }
    final db = ref.watch(datenbankProvider);
    try {
      // Mit der ersten Abfrage öffnet sich die Datenbank und stellt sich um.
      await db.customSelect('SELECT 1').get();
      // Der Ordner kommt von der geöffneten Datei, nicht aus dem Speicherort:
      // Aufgeräumt wird nur dort, wo die Datenbank wirklich liegt.
      final datei = await db.dateipfad();
      final ordner = datei == null ? null : File(datei).parent.path;
      var bericht = await db.umstellungsbericht();
      if (bericht != null && bericht.pruefung == null) {
        final kopie = Startergebnis(ordner: ordner, bericht: bericht).kopie;
        bericht = bericht.mit(
          pruefung: await Umstellungspruefung(db).pruefe(bericht, kopie: kopie),
        );
        // Endet die App vor der Meldung, muss der nächste Start nicht noch
        // einmal prüfen.
        await db.merkeUmstellungsbericht(bericht);
      }
      final ergebnis = Startergebnis(ordner: ordner, bericht: bericht);
      if (ergebnis.befund) sitzung.gefunden = true;
      if (ordner != null && !sitzung.gefunden) {
        try {
          dienst.raeumeAuf(ordner, behalte: {?bericht?.kopie, ...sitzung.geschuetzt});
        } on Exception {
          // Am Aufräumen scheitert kein Start.
        }
      }
      return ergebnis;
    } catch (fehler) {
      final ort = await dienst.aktuell();
      try {
        // Sonst hielte die App die Datei weiter fest – sie ließe sich im
        // Explorer weder umbenennen noch ersetzen.
        await db.close();
      } catch (_) {
        // Was sich nie öffnen ließ, lässt sich auch nicht schließen.
      }
      throw Startfehler(ursache: fehler, ort: ort, umstellung: db.umstellung);
    }
  },
  retry: (_, _) => null,
);

/// Ob [start] noch die Datenbank beschreibt, mit der die App arbeitet. Holt
/// der Nutzer während der Meldungen nach dem Start eine Sicherung zurück, ist
/// die bisherige geschlossen, und der Start läuft neu.
bool startGilt(WidgetRef ref, Startergebnis start) {
  final jetzt = ref.read(datenbankstartProvider);
  return !jetzt.isLoading && !jetzt.hasError && identical(jetzt.value, start);
}
