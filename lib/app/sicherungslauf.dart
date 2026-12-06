import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/db/datenbank.dart';
import 'anbieter.dart';
import 'benachrichtigungsdienst.dart';
import 'datenbankstart.dart';
import 'datendateien.dart';
import 'sicherung.dart';
import 'speicherort.dart';

/// Wie es um das Sichern steht.
class Sicherungsstand {
  const Sicherungsstand({
    this.laeuft = false,
    this.beschaedigt = false,
    this.zweit,
    this.fehler,
    this.lauf = 0,
  });

  /// Gerade wird gesichert, aufgeräumt oder wiederhergestellt.
  final bool laeuft;

  /// Die letzte Prüfung der Datenbank hat Schäden gefunden. Dann legt die App
  /// keine Sicherung an und räumt keine weg – eine neue verdrängte sonst die
  /// letzte gute.
  final bool beschaedigt;

  /// Was beim letzten Lauf aus der Kopie in den zweiten Ordner geworden ist;
  /// `null`, wenn er nichts zu kopieren hatte.
  final Zweitkopie? zweit;

  /// Warum der letzte Lauf gescheitert ist, für den Nutzer geschrieben.
  final String? fehler;

  /// Zählt hoch, sobald sich an den Dateien etwas geändert hat: Wer sie
  /// auflistet, lädt dann neu.
  final int lauf;
}

/// Sichert die Datenbank beim ersten Start des Tages und auf Wunsch, hält den
/// zweiten Ordner auf dem Stand und holt einen früheren Stand zurück. Was
/// dieselben Dateien anfasst, läuft nacheinander.
///
/// Die Datenbank holt sich jeder Lauf frisch: Beim Wiederherstellen öffnet die
/// App eine andere Datei, und dieser Zustand soll das überdauern.
class Sicherungslauf extends Notifier<Sicherungsstand> {
  /// Was begonnen hat und noch nicht fertig ist.
  int _offen = 0;
  Future<void> _davor = Future.value();

  /// Diese Einstellungen bleiben beim Wiederherstellen die von heute, wenn
  /// ein zweiter Ordner gewählt ist: Mit einem alten Stand käme sonst ein
  /// alter oder gar kein zweiter Ordner zurück, und die zweite Kopie hörte
  /// still auf.
  static const _bleiben = [
    Einstellung.sicherungenAnzahl,
    Einstellung.sicherungZweitordner,
    Einstellung.sicherungZweitordnerZuletzt,
  ];

  /// Der Fehler des täglichen Laufs, wenn sich die Datenbank nicht prüfen
  /// ließ – etwa weil ein anderes Programm die Datei gerade sperrt. Dahinter
  /// steht in Klammern die Meldung.
  static const nichtPruefbar =
      'Die Datenbank ließ sich gerade nicht prüfen. Die Sicherung wird nachgeholt.';

  /// Dasselbe bei „Jetzt sichern“: Gibt es von heute schon eine Sicherung,
  /// holt der tägliche Lauf diese nicht nach.
  static const nichtPruefbarVonHand =
      'Die Datenbank ließ sich gerade nicht prüfen. Versuch es gleich noch einmal.';

  @override
  Sicherungsstand build() => const Sicherungsstand();

  Sicherungsdienst get _dienst => ref.read(sicherungsdienstProvider);

  /// Die Prüfung nach einer Umstellung hat in dieser Sitzung etwas gefunden.
  /// Dann sichert die App nicht von selbst und räumt nichts weg: Eine ältere
  /// Kopie kann noch gebraucht werden.
  bool get _befund => ref.read(sitzungsbefundProvider).gefunden;

  /// Was in dieser Sitzung kein Aufräumen im Datenordner löschen darf.
  Set<String> get _geschuetzt => ref.read(sitzungsbefundProvider).geschuetzt;

  /// Hält fest, was ein Lauf ergeben hat. [zweit] und [fehler] gelten immer
  /// für den letzten Lauf.
  void _melde({bool? beschaedigt, Zweitkopie? zweit, String? fehler, bool geaendert = false}) {
    if (!ref.mounted) return;
    state = Sicherungsstand(
      laeuft: _offen > 0,
      beschaedigt: beschaedigt ?? state.beschaedigt,
      zweit: zweit,
      fehler: fehler,
      lauf: state.lauf + (geaendert ? 1 : 0),
    );
  }

  void _zeigeLauf() {
    if (!ref.mounted || state.laeuft == _offen > 0) return;
    state = Sicherungsstand(
      laeuft: _offen > 0,
      beschaedigt: state.beschaedigt,
      zweit: state.zweit,
      fehler: state.fehler,
      lauf: state.lauf,
    );
  }

  /// Führt [arbeit] aus, sobald fertig ist, was davor begonnen hat.
  Future<T> _nacheinander<T>(Future<T> Function() arbeit) {
    _offen++;
    _zeigeLauf();
    final ergebnis = _davor.then((_) => arbeit()).whenComplete(() {
      _offen--;
      _zeigeLauf();
    });
    // Ein Fehler gehört dem, der die Arbeit bestellt hat; die nächste beginnt
    // trotzdem.
    _davor = ergebnis.then<void>((_) {}, onError: (Object _) {});
    return ergebnis;
  }

  /// Wartet, bis der Start zur Ruhe gekommen ist – vorher öffnet, prüft und
  /// räumt er selbst –, und nennt den Fehler, an dem er gescheitert ist;
  /// `null`, wenn die Datenbank offen ist.
  Future<Object?> _startfehler() async {
    try {
      await ref.read(datenbankstartProvider.future);
      return null;
    } catch (fehler) {
      // Auf diesem Weg kommt der Fehler verpackt an; im Zustand des Starts
      // steht er selbst.
      return ref.read(datenbankstartProvider).error ?? fehler;
    }
  }

  /// Die Datenbank der App, sobald der Start zur Ruhe gekommen ist; `null`,
  /// wenn sie sich nicht öffnen ließ.
  Future<AppDatenbank?> _offeneDatenbank() async =>
      await _startfehler() == null ? ref.read(datenbankProvider) : null;

  static Future<int> _anzahl(AppDatenbank db) async {
    final wert = int.tryParse(await db.einstellung(Einstellung.sicherungenAnzahl));
    return wert == null || wert < 1 ? int.parse(Einstellung.sicherungenAnzahl.vorgabe!) : wert;
  }

  /// Die jüngste Sicherung aus [liste], die nicht nach der Uhr der App liegt.
  /// Eine aus der Zukunft – die Uhr des Rechners lief einmal vor – gälte im
  /// zweiten Ordner sonst wochenlang als heutige, und die Warnung, dass dort
  /// nichts mehr ankommt, bliebe aus.
  Sicherung? _juengste(List<Sicherung> liste) {
    final jetzt = ref.read(uhrProvider)();
    return liste
        .where((s) => s.art == Dateiart.sicherung && !s.zeitpunkt.isAfter(jetzt))
        .firstOrNull;
  }

  /// Ob die App den zweiten Ordner gerade gar nicht benutzt: Ist der
  /// Datenordner über [datenordnerVariable] fest vorgegeben, arbeitet sie
  /// meist mit einer Kopie der Daten zur Probe. Deren Sicherungen verdrängten
  /// im gemeinsamen zweiten Ordner sonst die echten. Jeder Weg, der dort
  /// schreibt oder löscht, fragt hier.
  bool get _zweitordnerAusgesetzt => ref.read(speicherortdienstProvider).festVorgegeben;

  /// Legt [s] auch in den zweiten Ordner, wenn einer gewählt ist, und merkt
  /// sich, von wann die jüngste Sicherung dort ist. Mit [raeumen] bleiben
  /// dort danach nur die neuesten [anzahl].
  Future<Zweitkopie> _inZweitordner(
    AppDatenbank db,
    Sicherung s,
    String datenordner, {
    required int anzahl,
    required bool raeumen,
  }) async {
    final ordner = await db.einstellung(Einstellung.sicherungZweitordner);
    if (ordner.trim().isNotEmpty && _zweitordnerAusgesetzt) return Zweitkopie.ausgesetzt;
    final ergebnis = await _dienst.kopiere(s, ordner, datenordner);
    if (ergebnis == Zweitkopie.kopiert || ergebnis == Zweitkopie.schonDa) {
      final zuletzt = s.zeitpunkt.toIso8601String();
      // Nur, wenn sich der Wert ändert: Sonst rechnete nach jedem Lauf alles
      // neu, was an den Einstellungen hängt.
      if (await db.einstellung(Einstellung.sicherungZweitordnerZuletzt) != zuletzt) {
        await db.setzeEinstellung(Einstellung.sicherungZweitordnerZuletzt, zuletzt);
      }
      if (raeumen) {
        await _dienst.raeumeAuf(ordner, anzahl: anzahl, nurSicherungen: true, behalte: {s.name});
      }
    }
    return ergebnis;
  }

  /// Legt im Datenordner [ordner] den Stand zum Ende des Vorjahrs ab, wenn er
  /// fehlt (siehe [Sicherungsdienst.legeJahresendeAn]), und bringt ihn auch
  /// in den zweiten Ordner – ohne dort etwas wegzuräumen oder zu ersetzen und
  /// ohne zu ändern, von wann die jüngste Sicherung dort ist: Weicht die Datei
  /// im Datenordner später ab, bleibt die gute Kopie dort. Ob er eben
  /// entstanden ist; ein Fehler dabei hält nichts anderes auf, und das nächste
  /// Mal versucht es die App wieder.
  Future<bool> _jahresende(AppDatenbank db, String ordner) async {
    try {
      final ergebnis = await _dienst.legeJahresendeAn(ordner);
      if (ergebnis == null) return false;
      final zweit = await db.einstellung(Einstellung.sicherungZweitordner);
      if (zweit.trim().isNotEmpty && !_zweitordnerAusgesetzt) {
        await _dienst.kopiere(ergebnis.stand, zweit, ordner, ersetzen: false);
      }
      return ergebnis.neu;
    } catch (_) {
      return false;
    }
  }

  /// Sichert, wenn es [vonHand] verlangt ist oder von heute noch keine
  /// Sicherung da ist, räumt danach auf und holt im zweiten Ordner nach, was
  /// dort fehlt – etwa weil das Laufwerk beim letzten Mal nicht angeschlossen
  /// war. Nach dem Sichern legt er den Stand zum Ende des Vorjahrs ab, wenn er
  /// fehlt. Findet die Prüfung davor Schäden oder lässt sie sich nicht
  /// ausführen, geschieht nichts davon. Kein Fehler geht nach außen; er steht
  /// im Zustand.
  Future<Sicherung?> _sichere({required bool vonHand}) async {
    Sicherung? neu;
    // Was die Prüfung in diesem Lauf ergeben hat; `null`, solange keine lief.
    bool? beschaedigt;
    try {
      final db = await _offeneDatenbank();
      if (db == null || (_befund && !vonHand)) return null;
      final dienst = _dienst;
      final datei = await dienst.hauptdatei(db);
      if (datei == null) return null;
      final ordner = File(datei).parent.path;
      final anzahl = await _anzahl(db);
      final vorhanden = await dienst.liste(ordner);
      final faellig = vonHand || !dienst.heuteGesichert(vorhanden);
      // Sind Schäden gemeldet, prüft jeder Lauf wieder, auch wenn von heute
      // schon eine Sicherung da ist: Solange sie bestehen, fasst die App
      // keinen der beiden Ordner an. Besteht die Datenbank – etwa weil die App
      // inzwischen eine andere geöffnet hat –, ist die Meldung erledigt.
      if (faellig || state.beschaedigt) {
        final bool heil;
        try {
          // Immer gründlich: Nur sie findet ein Suchverzeichnis, das nicht
          // mehr zur Tabelle passt – mit der schnellen sicherte die App dann
          // weiter und räumte alte, heile Sicherungen weg. Teuer ist sie
          // nicht: Bei 50 000 Buchungen und 20 000 Importzeilen (7 MB) dauert
          // sie wie die schnelle rund 20 ms, beim Zehnfachen rund 170 ms.
          heil = await dienst.unbeschaedigt(db, gruendlich: true);
        } catch (fehler) {
          // Etwa eine Datei, die ein anderes Programm gerade sperrt: Das ist
          // kein Schaden, aber ungeprüft entsteht keine Sicherung, und nichts
          // wird weggeräumt. Ohne Sicherung von heute versucht es der nächste
          // Takt wieder; ein gemeldeter Schaden bleibt gemeldet.
          _melde(fehler: '${vonHand ? nichtPruefbarVonHand : nichtPruefbar} ($fehler)');
          return null;
        }
        if (!heil) {
          _melde(beschaedigt: true);
          return null;
        }
        beschaedigt = false;
      }
      if (faellig) neu = await dienst.sichere(db);
      // Vor dem Aufräumen: Es nähme sonst womöglich die letzte Sicherung des
      // alten Jahres mit, und mit ihr den Beleg, dass die älteste des neuen
      // die erste ist. Hat die Prüfung nach einem Update etwas gefunden, legt
      // die App in dieser Sitzung nichts von selbst ab – auch nicht nach
      // „Jetzt sichern“.
      final jahresende = !_befund && await _jahresende(db, ordner);
      if (neu != null && !_befund) {
        await dienst.raeumeAuf(ordner, anzahl: anzahl, behalte: {neu.name, ..._geschuetzt});
      }
      final juengste = neu ?? _juengste(vorhanden);
      final zweit = juengste == null
          ? null
          : await _inZweitordner(db, juengste, ordner, anzahl: anzahl, raeumen: !_befund);
      _melde(
        beschaedigt: beschaedigt,
        zweit: zweit,
        geaendert: neu != null || zweit == Zweitkopie.kopiert || jahresende,
      );
    } on Sicherungsfehler catch (fehler) {
      _melde(beschaedigt: beschaedigt, fehler: fehler.meldung, geaendert: neu != null);
    } catch (fehler) {
      _melde(
        beschaedigt: beschaedigt,
        fehler: 'Die Sicherung ist gescheitert. ($fehler)',
        geaendert: neu != null,
      );
    }
    return neu;
  }

  /// Der tägliche Lauf: Er legt die Sicherung des Tages an, wenn es noch keine
  /// gibt, und tut sonst nichts Neues. Läuft schon etwas, kehrt er sofort
  /// zurück – der nächste Anlass kommt bestimmt.
  Future<void> beimStart() async {
    if (_offen > 0) return;
    await _nacheinander(() => _sichere(vonHand: false));
  }

  /// Sichert jetzt, auch wenn es heute schon eine Sicherung gibt, und prüft
  /// die Datenbank vorher gründlich – wie der tägliche Lauf. Gibt die neue
  /// Sicherung zurück; `null`, wenn keine entstanden ist – warum, steht im
  /// Zustand.
  Future<Sicherung?> jetzt() => _nacheinander(() => _sichere(vonHand: true));

  /// Legt den zweiten Ordner fest und bringt die jüngste Sicherung gleich
  /// dorthin; `null` oder leer heißt: keinen mehr verwenden. Die Rückgabe
  /// nennt den Grund, wenn der Ordner nicht taugt – dann ändert sich nichts.
  Future<String?> setzeZweitordner(String? ordner) => _nacheinander(() async {
        final db = ref.read(datenbankProvider);
        final neu = ordner?.trim() ?? '';
        final datei = await _dienst.hauptdatei(db);
        if (neu.isNotEmpty) {
          final datenordner = datei == null
              ? (await ref.read(speicherortdienstProvider).aktuell()).ordner
              : File(datei).parent.path;
          final grund = !_zweitordnerAusgesetzt
              ? _dienst.pruefeZweitordner(neu, datenordner)
              // Schon die Probe, ob sich dort schreiben lässt, legt eine Datei
              // an. Gemerkt wird der Ordner trotzdem, benutzt erst ohne Vorgabe.
              : Speicherortdienst.normal(neu) == Speicherortdienst.normal(datenordner)
                  ? Sicherungsdienst.istDatenordner
                  : null;
          if (grund != null) return grund;
        }
        await db.transaction(() async {
          await db.setzeEinstellung(Einstellung.sicherungZweitordner, neu);
          // Was im Ordner von eben lag, sagt nichts über den neuen.
          await db.setzeEinstellung(Einstellung.sicherungZweitordnerZuletzt, '');
        });
        if (neu.isEmpty || datei == null) {
          _melde();
          return null;
        }
        try {
          final ordner = File(datei).parent.path;
          final juengste = _juengste(await _dienst.liste(ordner));
          final zweit = juengste == null
              ? null
              : await _inZweitordner(
                  db,
                  juengste,
                  ordner,
                  anzahl: await _anzahl(db),
                  // Weggeräumt wird auch im neuen Ordner nichts, solange die
                  // App sich mit dem Löschen zurückhält.
                  raeumen: !_befund && !state.beschaedigt,
                );
          _melde(zweit: zweit, geaendert: zweit == Zweitkopie.kopiert);
        } catch (fehler) {
          _melde(fehler: 'Die Kopie in den zweiten Ordner ist gescheitert. ($fehler)');
        }
        return null;
      });

  /// Legt fest, wie viele Sicherungen je Ordner liegen bleiben, und räumt
  /// gleich auf – außer die App hält sich in dieser Sitzung mit dem Löschen
  /// zurück.
  Future<void> setzeAnzahl(int anzahl) => _nacheinander(() async {
        final db = ref.read(datenbankProvider);
        final bleiben = anzahl < 1 ? 1 : anzahl;
        await db.setzeEinstellung(Einstellung.sicherungenAnzahl, '$bleiben');
        if (!ref.mounted || _befund || state.beschaedigt) return;
        try {
          final datei = await _dienst.hauptdatei(db);
          if (datei == null) return;
          await _dienst.raeumeAuf(
            File(datei).parent.path,
            anzahl: bleiben,
            behalte: {..._geschuetzt},
          );
          final zweit = (await db.einstellung(Einstellung.sicherungZweitordner)).trim();
          if (zweit.isNotEmpty && !_zweitordnerAusgesetzt) {
            await _dienst.raeumeAuf(zweit, anzahl: bleiben, nurSicherungen: true);
          }
          if (ref.mounted) _melde(zweit: state.zweit, fehler: state.fehler, geaendert: true);
        } catch (_) {
          // Dann räumt der nächste Lauf auf.
        }
      });

  /// Was von den heutigen Einstellungen in den zurückgeholten Stand kommt.
  Future<Map<Einstellung, String>> _bleibendeEinstellungen(AppDatenbank db) async {
    try {
      if ((await db.einstellung(Einstellung.sicherungZweitordner)).trim().isEmpty) return const {};
      return {for (final einstellung in _bleiben) einstellung: await db.einstellung(einstellung)};
    } catch (_) {
      // Eine Datenbank, die sich nicht mehr lesen lässt, gibt nichts vor.
      return const {};
    }
  }

  /// Hält den beiseitegelegten Stand [pfad] bis zum Ende der Sitzung fest: Die
  /// Rückfrage verspricht, dass er danach in der Liste steht.
  void _schuetze(String? pfad) {
    if (pfad != null) _geschuetzt.add(Datendateien.nameVon(pfad));
  }

  /// Lässt die App die Datenbank neu öffnen – über den Start, der dabei wie
  /// immer prüft, aufräumt und meldet, was zu melden ist.
  void _oeffneNeu() {
    ref.invalidate(speicherortProvider);
    ref.invalidate(datenbankProvider);
    ref.invalidate(datenbankstartProvider);
  }

  /// Bereitet den Tausch der Datenbank gegen den Stand aus [s] vor. Dabei
  /// arbeitet die App ungestört weiter: Die Sicherung wird kopiert, geprüft
  /// und umgestellt, ohne die Datenbank anzufassen. [offen] sagt, ob die App
  /// gerade eine geöffnete Datenbank hat.
  Future<({Tausch tausch, bool offen})> _bereiteVor(Sicherung s) async {
    try {
      final dienst = _dienst;
      final offen = await _offeneDatenbank();
      final String hauptdatei;
      var einstellungen = const <Einstellung, String>{};
      if (offen == null) {
        final ort = await ref.read(speicherortdienstProvider).aktuell();
        hauptdatei = Speicherortdienst.pfad(ort.ordner, datenbankdatei);
      } else {
        final datei = await dienst.hauptdatei(offen);
        if (datei == null) {
          throw const Sicherungsfehler(
            'Die Datenbank liegt nicht in einer Datei – es gibt nichts zu ersetzen.',
          );
        }
        hauptdatei = datei;
        einstellungen = await _bleibendeEinstellungen(offen);
      }
      final tausch = await dienst.bereiteVor(
        s,
        hauptdatei: hauptdatei,
        einstellungen: einstellungen,
      );
      return (tausch: tausch, offen: offen != null);
    } on Sicherungsfehler {
      rethrow;
    } catch (fehler) {
      // Etwa eine Datenbank, die inzwischen geschlossen ist. Wer aufgerufen
      // hat, bekommt auch dann einen Fehler, den er zeigen kann.
      throw Sicherungsfehler(
        'Das Wiederherstellen ist nicht gelungen – an den Daten hat sich nichts geändert. '
        '($fehler)',
      );
    }
  }

  /// Der Fehler, wenn nach einem gescheiterten Tausch auch die bisherige
  /// Datenbank nicht an ihren Platz zurückkam: Er nennt, wo sie liegt.
  Sicherungsfehler _nichtZurueckgelegt(String? beiseite, Object fehler) {
    // Wer die Sicherungen auflistet, findet sie dort.
    _melde(geaendert: true);
    final wo =
        beiseite == null ? '' : ' Er liegt im Datenordner als ${Datendateien.nameVon(beiseite)}.';
    return Sicherungsfehler(
      'Das Wiederherstellen ist nicht gelungen, und der Stand von vorher ließ sich nicht '
      'zurücklegen.$wo ($fehler)',
    );
  }

  /// Ersetzt die Daten der App durch den Stand aus [s]. Die bisherige
  /// Datenbank wird dafür nicht gelöscht, sondern beiseitegelegt; die Rückgabe
  /// beschreibt sie (`null`, wenn es keine gab). Das geht auch, wenn sich die
  /// Datenbank der App nicht öffnen ließ.
  ///
  /// Scheitert es, gibt es einen [Sicherungsfehler], und die App arbeitet mit
  /// den bisherigen Daten weiter – außer die bisherige Datenbank ließ sich
  /// nicht zurücklegen; dann nennt der Fehler, wo sie liegt. Gelingt es, kehrt
  /// der Aufruf zurück, sobald die App die zurückgeholte Datenbank geöffnet
  /// hat – noch bevor der Start etwas dazu meldet.
  Future<Sicherung?> stelleWiederHer(Sicherung s) => _nacheinander(() async {
        final (:tausch, :offen) = await _bereiteVor(s);
        final bleibt = offen
            ? 'die App arbeitet mit den bisherigen Daten weiter'
            : 'die bisherige Datei ist unverändert';
        // Ist sie nicht offen, hat der Start sie nach seinem Fehler schon
        // geschlossen – oder sie fehlt, und schon das Anlegen der Verbindung
        // fragte vergeblich nach ihr.
        if (offen) {
          try {
            // Abwarten: Erst danach gibt Windows die Datei zum Umbenennen frei.
            await ref.read(datenbankProvider).close();
          } catch (_) {
            // Was sich nie öffnen ließ, lässt sich auch nicht schließen.
          }
        }
        // Von hier bis zum neuen Öffnen wartet nichts: Solange darf niemand
        // die geschlossene Datenbank fragen.
        try {
          tausch.tauschen();
        } on FileSystemException catch (fehler) {
          // Der Tausch hat sich selbst zurückgenommen. Nur wenn auch das
          // scheiterte, liegt die bisherige Datenbank noch beiseite.
          final beiseite = tausch.beiseite;
          _schuetze(beiseite);
          if (offen) {
            _oeffneNeu();
            await _startfehler();
          }
          if (beiseite != null) throw _nichtZurueckgelegt(beiseite, fehler);
          throw Sicherungsfehler(
            'Das Wiederherstellen ist nicht gelungen – $bleibt. Ist die App ein zweites Mal '
            'geöffnet? ($fehler)',
          );
        }
        // Vor dem neuen Öffnen: Der Start räumt dabei auf.
        _schuetze(tausch.beiseite);
        _oeffneNeu();
        final fehler = await _startfehler();
        if (fehler != null) {
          // Der Start hat die Datenbank nach dem Fehler wieder geschlossen.
          final beiseite = tausch.beiseite;
          try {
            tausch.zuruecknehmen();
          } on FileSystemException catch (zweiter) {
            throw _nichtZurueckgelegt(beiseite, zweiter);
          } finally {
            _oeffneNeu();
          }
          // Scheitert auch das, zeigt der Start, woran es liegt.
          await _startfehler();
          throw Sicherungsfehler('Das Wiederherstellen ist nicht gelungen – $bleibt. ($fehler)');
        }
        // Ab hier ohne Warten bis zur Rückkehr: Wer aufgerufen hat, schließt
        // seinen Dialog, bevor der Start einen eigenen zeigt.
        final beiseite = tausch.beiseite;
        _melde(beschaedigt: false, geaendert: true);
        return beiseite == null ? null : _dienst.beschreibe(beiseite);
      });
}

final sicherungsdienstProvider = Provider<Sicherungsdienst>(
  (ref) => Sicherungsdienst(uhr: () => ref.read(uhrProvider)()),
);

final sicherungslaufProvider =
    NotifierProvider<Sicherungslauf, Sicherungsstand>(Sicherungslauf.new);
