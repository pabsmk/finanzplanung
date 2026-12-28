import 'package:drift/drift.dart';

import '../core/excel/datum.dart';
import '../domain/steuer/abgabe.dart';
import '../domain/steuer/erklaerung.dart';
import '../domain/steuer/jahresangaben.dart';
import '../domain/steuer/steuerbelege.dart' show Belegperson;
import '../domain/steuer/steuerposten.dart';
import 'db/datenbank.dart';
import 'nebenkosten_repository.dart'
    show Paragraf35aAbrechnung, halteParagraf35aFuerAbgabeIn;
import 'steuer_repository.dart'
    show
        Angabenloesung,
        angabenGebundenIn,
        centbetrag,
        geltenderHakenIn,
        halteAngabenFestIn,
        loeseAngabenNachRuecknahmeIn;
import 'steuerarchiv.dart';

export 'steuer_repository.dart' show Angabenloesung;
export 'steuerarchiv.dart'
    show ArchivbetragWeichtAb, Archivwahl, Bescheidstand, Steuererwartung;

/// Die Kernwerte der Schätzung am Tag des Eintragens [am]; mit ihnen wird
/// später der Bescheid verglichen.
class Schaetzungskern {
  const Schaetzungskern({
    required this.am,
    required this.ergebnis,
    required this.zve,
    required this.einkommensteuer,
    required this.soli,
    required this.kirchensteuer,
    required this.abgeltungsteuer,
    required this.bereitsGezahlt,
    required this.vorlaeufig,
  });

  final DateTime am;

  /// Erstattung +, Nachzahlung −.
  final double ergebnis;
  final double zve;
  final double einkommensteuer;
  final double soli;
  final double kirchensteuer;
  final double abgeltungsteuer;
  final double bereitsGezahlt;

  /// Der Lohn darin war noch vorläufig.
  final bool vorlaeufig;
}

/// Was aus einem Steuerbescheid festgehalten wird. Pflicht sind Datum und
/// Ergebnis; leer heißt „nicht eingetragen“.
class Bescheidangaben {
  const Bescheidangaben({
    required this.vom,
    required this.ergebnis,
    this.zve,
    this.einkommensteuer,
    this.soli,
    this.kirchensteuer,
    this.zahlbarBis,
    this.zugangAm,
  });

  final DateTime vom;

  /// Erstattung +, Nachzahlung −.
  final double ergebnis;
  final double? zve;
  final double? einkommensteuer;
  final double? soli;
  final double? kirchensteuer;

  /// Der Zahltag laut Bescheid; zählt nur bei einer Nachzahlung.
  final DateTime? zahlbarBis;

  /// Tag, an dem der Bescheid ankam; zählt nur, wenn er nach der berechneten
  /// Bekanntgabe liegt.
  final DateTime? zugangAm;
}

/// Was ein Vorgang über das Steuerjahr wissen muss, ohne selbst zu rechnen.
class Jahresrahmen {
  const Jahresrahmen({
    required this.jahr,
    required this.erwartung,
    required this.ohneZeile,
    required this.paragraf35a,
    required this.am,
  });

  final int jahr;

  /// Auf wen das Jahr wartet, ohne auf den Stand zu sehen; wer einen hat, kommt
  /// von selbst dazu (siehe [Steuererwartung.personen]). Sie muss die Personen
  /// der Form nennen, sonst lehnen alle Vorgänge ab, die eine Erklärung
  /// schreiben.
  final Steuererwartung erwartung;

  /// Zu wem es in diesem Jahr eine Erklärung gibt.
  List<Belegperson> get personenDerForm => erwartung.personenDerForm;

  /// Die Angaben, die ohne festgehaltene Zeile für das Jahr gelten. Sie werden
  /// mit dem ersten Stand festgehalten.
  final Jahresangaben ohneZeile;

  /// Je Nebenkostenabrechnung ihre offenen Beträge nach § 35a, auch die anderer Jahre:
  /// Welche zu [jahr] gehören, prüft das Festhalten selbst.
  final List<Paragraf35aAbrechnung> paragraf35a;

  /// Der Stichtag – der Tag, an dem etwas festgehalten wird.
  final DateTime am;
}

/// Was mit dem einmaligen Posten zum Bescheid geschehen soll. Einen bezahlten
/// Posten ändert oder löscht keiner dieser Wünsche.
sealed class Postenwunsch {
  const Postenwunsch();
}

/// Nichts anlegen; ein vorhandener Verweis bleibt.
class KeinPosten extends Postenwunsch {
  const KeinPosten();
}

/// Einen Posten über das Ergebnis des Bescheids anlegen, mit [bezahltAm] schon
/// erledigt. Den [name] bildet `steuerpostenname`.
class NeuerPosten extends Postenwunsch {
  const NeuerPosten({required this.name, required this.faelligAm, this.bezahltAm});

  final String name;
  final DateTime faelligAm;
  final DateTime? bezahltAm;
}

/// Den vorhandenen Posten [id] verwenden. Mit [anpassen] bekommt er den Betrag
/// des Bescheids, zählt im Plan und wird bei einer Nachzahlung am [faelligAm]
/// fällig, ohne ihn am Zahltag. Bei einer Erstattung bleibt die Fälligkeit, Name
/// und Quelle bleiben immer.
class VorhandenerPosten extends Postenwunsch {
  const VorhandenerPosten(this.id, {this.anpassen = false, this.faelligAm});

  final int id;
  final bool anpassen;
  final DateTime? faelligAm;
}

/// Den Posten des bisherigen Bescheids an den geänderten anpassen: Betrag und
/// Fälligkeit immer, Quelle und Name nur, wenn ihn die App angelegt hat
/// ([vomBescheidAngelegt]). Ein Posten, den der Nutzer selbst angelegt und nur
/// verknüpft hat, behält beide. Ohne [name] bleibt der Name in jedem Fall. Mit
/// [bezahltAm] ist der Posten danach erledigt.
class PostenAnpassen extends Postenwunsch {
  const PostenAnpassen({this.name, required this.faelligAm, this.bezahltAm});

  final String? name;
  final DateTime faelligAm;
  final DateTime? bezahltAm;
}

/// Den Posten des bisherigen Bescheids löschen, etwa wenn das Ergebnis 0 wird.
class PostenLoeschen extends Postenwunsch {
  const PostenLoeschen();
}

/// Das Steuerergebnis eines archivierten Jahres vor und nach
/// [SteuererklaerungenRepository.keineErklaerungSetzen]. Damit kommt beim
/// Zurücknehmen auch ein Betrag wieder, den das Festlegen verworfen hat; aus den
/// Bescheiden allein ergäbe er sich nicht.
class Archivspur {
  const Archivspur({required this.vorher, required this.nachher});

  final Archivsteuer vorher;
  final Archivsteuer nachher;
}

String _bei(Belegperson person) =>
    person == Belegperson.gemeinsam ? '' : ' bei ${person.bezeichnung}';

/// Zu dieser Erklärung gibt es schon einen Bescheid.
class BescheidVorhanden implements Exception {
  const BescheidVorhanden(this.jahr, this.person);

  final int jahr;
  final Belegperson person;

  @override
  String toString() => 'Für $jahr ist${_bei(person)} schon ein Bescheid eingetragen.';
}

/// Diese Erklärung ist schon als abgegeben eingetragen.
class AbgabeVorhanden implements Exception {
  const AbgabeVorhanden(this.jahr, this.person);

  final int jahr;
  final Belegperson person;

  @override
  String toString() => 'Für $jahr ist${_bei(person)} schon eine Abgabe eingetragen.';
}

/// Zu dieser Erklärung ist kein Bescheid eingetragen.
class KeinBescheid implements Exception {
  const KeinBescheid(this.jahr, this.person);

  final int jahr;
  final Belegperson person;

  @override
  String toString() => 'Für $jahr ist${_bei(person)} kein Bescheid eingetragen.';
}

/// Den Stand, der sich ändern soll, gibt es nicht (mehr).
class ErklaerungFehlt implements Exception {
  const ErklaerungFehlt(this.jahr, this.person);

  final int jahr;
  final Belegperson person;

  @override
  String toString() => 'Für $jahr ist${_bei(person)} nichts eingetragen, was sich ändern ließe.';
}

/// Abgabe, „keine Erklärung“ und Bescheid der Steuererklärungen.
///
/// Jeder Vorgang ist ein Zug über alles, was daran hängt: die Erklärung, die
/// festgehaltenen Angaben des Haushalts, die Beträge nach § 35a, den einmaligen
/// Posten und das Steuerergebnis im Jahresabschluss. Scheitert ein Teil, bleibt
/// alles wie vorher. Gerechnet wird hier nichts, und „heute“ kommt aus dem
/// [Jahresrahmen]; dass ein Tag nicht in der Zukunft liegt, prüft der Dialog.
///
/// Der frühere Haken am Termin gilt für alle Erklärungen seines Jahres als
/// Abgabe, solange keine von ihnen einen eigenen Stand hat. Der erste Vorgang
/// wandelt ihn um: Jede erwartete Erklärung bekommt seinen Tag und seine Notiz,
/// und der Haken verschwindet. Ist danach mindestens eine Erklärung als
/// abgegeben eingetragen, gilt das wie jede Abgabe: Auch die Beträge nach § 35a
/// werden festgehalten.
///
/// Alle Vorgänge werfen [ArgumentError], wenn die Person nicht zur Form des
/// Jahres passt, ein Betrag keine endliche Zahl ist oder ein Tag nicht sein
/// kann. Weicht das Steuerergebnis im Jahresabschluss von Hand ab, braucht es
/// eine [Archivwahl], sonst gibt es [ArchivbetragWeichtAb].
class SteuererklaerungenRepository {
  SteuererklaerungenRepository(this._db);

  final AppDatenbank _db;

  /// Alle gespeicherten Erklärungen, das neueste Jahr zuerst, darin die
  /// gemeinsame vor Person 1 und Person 2.
  Stream<List<SteuererklaerungZeile>> beobachte() => (_db.select(_db.steuererklaerungen)
        ..orderBy([
          (e) => OrderingTerm(expression: e.steuerjahr, mode: OrderingMode.desc),
          (e) => OrderingTerm(expression: e.person),
        ]))
      .watch();

  /// Ob die Art der Erklärung für [jahr] feststeht: Eine Erklärung hat einen
  /// Stand, oder der frühere Haken gilt.
  Future<bool> formGesperrt(int jahr) => angabenGebundenIn(_db, jahr);

  /// Trägt die Abgabe am Tag [am] ein und hält [schaetzung], die Angaben des
  /// Haushalts und die Beträge nach § 35a dazu fest. „Keine Erklärung“ gilt
  /// danach nicht mehr. Ohne [schaetzung] gibt es später keinen Vergleich.
  ///
  /// Geht ab dem Steuerjahr [ersterSteuerjahrMitTerminen] und ab dem 01.01. des
  /// Folgejahres. Wirft [BescheidVorhanden] und [AbgabeVorhanden].
  Future<void> abgabeEintragen(
    Jahresrahmen rahmen, {
    required Belegperson person,
    required DateTime am,
    required bool beratung,
    String notiz = '',
    required Schaetzungskern? schaetzung,
    Archivwahl? archiv,
  }) async {
    _pruefePerson(rahmen, person);
    final jahr = rahmen.jahr;
    if (jahr < ersterSteuerjahrMitTerminen) {
      throw ArgumentError.value(
          jahr, 'rahmen', 'Abgaben gibt es erst ab $ersterSteuerjahrMitTerminen');
    }
    _pruefeNachJahresende(jahr, am, 'am');
    final werte = _schaetzungsspalten(schaetzung).copyWith(
      abgegebenAm: Value(nurDatum(am)),
      keineErklaerungAm: const Value(null),
      beratung: Value(beratung),
      notiz: Value(notiz.trim()),
    );
    await _mitArchiv(rahmen, archiv, () async {
      final zeile = await _zeile(jahr, person);
      if (zeile?.bescheidVom != null) throw BescheidVorhanden(jahr, person);
      if (zeile?.abgegebenAm != null || await _haken(jahr) != null) {
        throw AbgabeVorhanden(jahr, person);
      }
      await _schreibe(jahr, person, werte);
      await _halteAngabenFest(rahmen);
      await _halteParagraf35aFest(rahmen);
    });
  }

  /// Ändert Tag, Beratung und Notiz einer Abgabe, auch wenn schon ein Bescheid
  /// da ist; Schätzung und Angaben bleiben festgehalten. Nur ein neuer Tag muss
  /// nach dem Ende des Steuerjahres liegen. Wirft [ErklaerungFehlt], wenn
  /// nichts abgegeben ist.
  Future<void> abgabeAendern(
    Jahresrahmen rahmen, {
    required Belegperson person,
    required DateTime am,
    required bool beratung,
    String notiz = '',
  }) async {
    _pruefePerson(rahmen, person);
    final jahr = rahmen.jahr;
    await _db.transaction(() async {
      final umgewandelt = await _wandleAltenHaken(rahmen, person);
      final bisher = (await _zeile(jahr, person))?.abgegebenAm;
      if (bisher == null) throw ErklaerungFehlt(jahr, person);
      if (nurDatum(am) != bisher) _pruefeNachJahresende(jahr, am, 'am');
      await _schreibe(
        jahr,
        person,
        SteuererklaerungenCompanion(
          abgegebenAm: Value(nurDatum(am)),
          beratung: Value(beratung),
          notiz: Value(notiz.trim()),
        ),
      );
      if (umgewandelt) await _halteParagraf35aNachUmwandlungFest(rahmen);
    });
  }

  /// Nimmt die Abgabe samt Notiz und festgehaltener Schätzung zurück. Beratung,
  /// Abgabepflicht, abweichende Frist und die Belege nach § 35a bleiben. Mit
  /// [beratung] steht dort danach dieser Wert, auch „keine eigene Angabe“ – so
  /// macht „Rückgängig“ auch ihn ungeschehen. Ergibt, was aus den festgehaltenen
  /// Angaben des Haushalts wurde. Wirft [BescheidVorhanden] und [ErklaerungFehlt].
  ///
  /// Wartete das Jahr nur wegen dieser Abgabe noch auf einen Bescheid, gilt im
  /// Jahresabschluss danach die Summe der übrigen. Ein Betrag von Hand bleibt.
  Future<Angabenloesung> abgabeZuruecknehmen(
    Jahresrahmen rahmen, {
    required Belegperson person,
    Value<bool?> beratung = const Value.absent(),
  }) async {
    _pruefePerson(rahmen, person);
    final jahr = rahmen.jahr;
    return _mitArchiv(rahmen, Archivwahl.behalten, () async {
      final umgewandelt = await _wandleAltenHaken(rahmen, person);
      final zeile = await _zeile(jahr, person);
      if (zeile?.bescheidVom != null) throw BescheidVorhanden(jahr, person);
      if (zeile?.abgegebenAm == null) throw ErklaerungFehlt(jahr, person);
      await _schreibe(
        jahr,
        person,
        _schaetzungsspalten(null).copyWith(
          abgegebenAm: const Value(null),
          beratung: beratung,
          notiz: const Value(''),
        ),
      );
      if (umgewandelt) await _halteParagraf35aNachUmwandlungFest(rahmen);
      return _loeseAngaben(rahmen);
    });
  }

  /// Ändert den früheren Haken für alle erwarteten Erklärungen zugleich: Jede
  /// bekommt den Tag [am] und die [notiz], der Haken verschwindet. Mit [beratung]
  /// bekommt im selben Zug jede dort genannte Person ihre Angabe, ob die Erklärung
  /// mit Beratung entsteht; Abgabepflicht und Frist bleiben. Wirft
  /// [ErklaerungFehlt], wenn keiner gilt.
  Future<void> alterHakenAendern(
    Jahresrahmen rahmen, {
    required DateTime am,
    String notiz = '',
    Map<Belegperson, bool> beratung = const {},
  }) async {
    _pruefeErwartung(rahmen);
    for (final person in beratung.keys) {
      _pruefePerson(rahmen, person);
    }
    final jahr = rahmen.jahr;
    await _db.transaction(() async {
      final haken = await _haken(jahr);
      if (haken == null) throw ErklaerungFehlt(jahr, Belegperson.gemeinsam);
      if (nurDatum(am) != haken.erledigtAm) _pruefeNachJahresende(jahr, am, 'am');
      for (final MapEntry(key: person, value: mitBeratung) in beratung.entries) {
        await _schreibe(
          jahr,
          person,
          SteuererklaerungenCompanion(beratung: Value(mitBeratung)),
        );
      }
      await _ersetzeHaken(rahmen, haken, am: am, notiz: notiz);
      await _halteParagraf35aNachUmwandlungFest(rahmen);
    });
  }

  /// Nimmt den früheren Haken zurück; danach sind alle Erklärungen des Jahres
  /// wieder offen. Ergibt, was aus den festgehaltenen Angaben des Haushalts
  /// wurde. Wirft [ErklaerungFehlt], wenn keiner gilt.
  Future<Angabenloesung> alterHakenZuruecknehmen(Jahresrahmen rahmen) =>
      _db.transaction(() async {
        final jahr = rahmen.jahr;
        final haken = await _haken(jahr);
        if (haken == null) throw ErklaerungFehlt(jahr, Belegperson.gemeinsam);
        await _loescheHaken(haken);
        return _loeseAngaben(rahmen);
      });

  /// Legt am Tag [am] fest, dass es keine Erklärung gibt, und hält die Angaben
  /// des Haushalts fest. Gilt noch der frühere Haken, verliert ihn nur diese
  /// Person. Ergibt, was dabei aus dem Steuerergebnis im Jahresabschluss wurde;
  /// `null`, wenn das Jahr dort nicht steht. Wirft [BescheidVorhanden] und
  /// [AbgabeVorhanden].
  Future<Archivspur?> keineErklaerungSetzen(
    Jahresrahmen rahmen, {
    required Belegperson person,
    required DateTime am,
    Archivwahl? archiv,
  }) async {
    _pruefePerson(rahmen, person);
    final jahr = rahmen.jahr;
    return _db.transaction(() async {
      final vorher = await _archivsteuer(jahr);
      await _mitArchiv(rahmen, archiv, () async {
        final umgewandelt = await _wandleAltenHaken(rahmen, person);
        final zeile = await _zeile(jahr, person);
        if (zeile?.bescheidVom != null) throw BescheidVorhanden(jahr, person);
        if (zeile?.abgegebenAm != null && !umgewandelt) throw AbgabeVorhanden(jahr, person);
        await _schreibe(
          jahr,
          person,
          SteuererklaerungenCompanion(
            abgegebenAm: const Value(null),
            keineErklaerungAm: Value(nurDatum(am)),
            // Die Notiz gehörte zum Haken und damit zur Abgabe.
            notiz: umgewandelt ? const Value('') : const Value.absent(),
          ),
        );
        await _halteAngabenFest(rahmen);
        if (umgewandelt) await _halteParagraf35aNachUmwandlungFest(rahmen);
      });
      final nachher = await _archivsteuer(jahr);
      return vorher == null || nachher == null
          ? null
          : Archivspur(vorher: vorher, nachher: nachher);
    });
  }

  /// Nimmt „keine Erklärung“ zurück. Mit der [spur] des Festlegens steht im
  /// Jahresabschluss danach wieder das Steuerergebnis von davor – außer jemand hat
  /// es seitdem geändert. Ergibt, was aus den festgehaltenen Angaben des Haushalts
  /// wurde. Wirft [ErklaerungFehlt], wenn es nicht festgelegt ist.
  Future<Angabenloesung> keineErklaerungZuruecknehmen(
    Jahresrahmen rahmen, {
    required Belegperson person,
    Archivwahl? archiv,
    Archivspur? spur,
  }) async {
    _pruefePerson(rahmen, person);
    final jahr = rahmen.jahr;
    return _db.transaction(() async {
      final unveraendert = spur != null && await _archivsteuer(jahr) == spur.nachher;
      final loesung = await _mitArchiv(rahmen, archiv, () async {
        if ((await _zeile(jahr, person))?.keineErklaerungAm == null) {
          throw ErklaerungFehlt(jahr, person);
        }
        await _schreibe(
          jahr,
          person,
          const SteuererklaerungenCompanion(keineErklaerungAm: Value(null)),
        );
        return _loeseAngaben(rahmen);
      });
      if (unveraendert) {
        await (_db.update(_db.jahre)..where((j) => j.jahr.equals(jahr))).write(JahreCompanion(
          steuerErgebnis: Value(spur.vorher.ergebnis),
          steuerVorlaeufig: Value(spur.vorher.vorlaeufig),
        ));
      }
      return loesung;
    });
  }

  /// Trägt den [bescheid] ein, auch ohne Abgabe und für frühere Jahre, und hält
  /// die Angaben des Haushalts fest – ohne eingetragene Abgabe auch die Beträge
  /// nach § 35a. „Keine Erklärung“ bleibt stehen und gilt wieder, sobald der
  /// Bescheid entfernt ist. Wirft [BescheidVorhanden].
  Future<void> bescheidEintragen(
    Jahresrahmen rahmen, {
    required Belegperson person,
    required Bescheidangaben bescheid,
    Postenwunsch posten = const KeinPosten(),
    Archivwahl? archiv,
  }) async {
    if (posten is PostenAnpassen || posten is PostenLoeschen) {
      throw ArgumentError.value(posten, 'posten', 'nur beim Ändern eines Bescheids');
    }
    await _bescheidSchreiben(rahmen, person, bescheid, posten, archiv, neu: true);
  }

  /// Ersetzt alle Angaben des Bescheids. Ohne eingetragene Abgabe hält auch dies
  /// die Beträge nach § 35a fest, falls die Abrechnung erst später zuging. Wirft
  /// [KeinBescheid], wenn es keinen gibt, und [StateError], wenn der Posten
  /// verschwunden ist.
  Future<void> bescheidAendern(
    Jahresrahmen rahmen, {
    required Belegperson person,
    required Bescheidangaben bescheid,
    Postenwunsch posten = const KeinPosten(),
    Archivwahl? archiv,
  }) =>
      _bescheidSchreiben(rahmen, person, bescheid, posten, archiv, neu: false);

  Future<void> _bescheidSchreiben(
    Jahresrahmen rahmen,
    Belegperson person,
    Bescheidangaben bescheid,
    Postenwunsch posten,
    Archivwahl? archiv, {
    required bool neu,
  }) async {
    _pruefePerson(rahmen, person);
    final jahr = rahmen.jahr;
    final werte = _bescheidspalten(jahr, bescheid);
    _pruefePosten(posten, werte.bescheidErgebnis.value!);
    await _mitArchiv(rahmen, archiv, () async {
      final bisher = await _zeile(jahr, person);
      if (neu && bisher?.bescheidVom != null) throw BescheidVorhanden(jahr, person);
      if (!neu && bisher?.bescheidVom == null) throw KeinBescheid(jahr, person);
      await _wandleAltenHaken(rahmen, person);
      await _schreibe(jahr, person, werte);
      await _halteAngabenFest(rahmen);
      // Mit einer Abgabe sind sie schon festgehalten; wer sie danach gelöst hat,
      // bekommt sie nicht ungefragt zurück. Der frühere Haken selbst hielt nichts
      // fest: Wandelt ihn erst dieser Bescheid um, gehört das hierher.
      if (bisher?.abgegebenAm == null) await _halteParagraf35aFest(rahmen);
      await _erfuellePosten(jahr, person, werte, posten, bisher?.abrechnungId);
    });
  }

  /// Entfernt den Bescheid; danach gilt wieder, was vorher eingetragen war. Mit
  /// [postenLoeschen] verschwindet auch der einmalige Posten, außer er ist schon
  /// bezahlt. Ergibt, was aus den festgehaltenen Angaben des Haushalts wurde.
  /// Wirft [KeinBescheid].
  Future<Angabenloesung> bescheidEntfernen(
    Jahresrahmen rahmen, {
    required Belegperson person,
    bool postenLoeschen = false,
    Archivwahl? archiv,
  }) async {
    _pruefePerson(rahmen, person);
    final jahr = rahmen.jahr;
    return _mitArchiv(rahmen, archiv, () async {
      final zeile = await _zeile(jahr, person);
      if (zeile?.bescheidVom == null) throw KeinBescheid(jahr, person);
      final posten = await _posten(zeile!.abrechnungId);
      if (postenLoeschen && posten != null && posten.bezahltAm == null) {
        await _loeschePosten(posten.id);
      }
      await _schreibe(
        jahr,
        person,
        const SteuererklaerungenCompanion(
          bescheidVom: Value(null),
          bescheidErgebnis: Value(null),
          bescheidZve: Value(null),
          bescheidEinkommensteuer: Value(null),
          bescheidSoli: Value(null),
          bescheidKirchensteuer: Value(null),
          zahlbarBis: Value(null),
          zugangAm: Value(null),
          abrechnungId: Value(null),
        ),
      );
      return _loeseAngaben(rahmen);
    });
  }

  /// Speichert Beratung, Abgabepflicht („pflicht“, „freiwillig“ oder leer für
  /// „berechnet“) und abweichende Frist; leer heißt jeweils „keine eigene
  /// Angabe“. Das ist kein Stand: Der frühere Haken gilt weiter.
  Future<void> speichereFristangaben(
    int jahr,
    Belegperson person, {
    bool? beratung,
    String? abgabepflicht,
    DateTime? abweichendeFrist,
  }) async {
    final pflicht = abgabepflicht == null || abgabepflicht.isEmpty ? null : abgabepflicht;
    if (pflicht != null && Pflichtwahl.vonText(pflicht) == Pflichtwahl.berechnet) {
      throw ArgumentError.value(
          abgabepflicht, 'abgabepflicht', 'nur „pflicht“, „freiwillig“ oder leer');
    }
    if (abweichendeFrist != null) {
      _pruefeNachJahresende(jahr, abweichendeFrist, 'abweichendeFrist');
    }
    await _schreibe(
      jahr,
      person,
      SteuererklaerungenCompanion(
        beratung: Value(beratung),
        abgabepflicht: Value(pflicht),
        fristAbweichend: Value(_tag(abweichendeFrist)),
      ),
    );
  }

  // ---- Prüfen, bevor etwas geschrieben wird ----

  static DateTime? _tag(DateTime? tag) => tag == null ? null : nurDatum(tag);

  static void _pruefePerson(Jahresrahmen rahmen, Belegperson person) {
    if (!rahmen.personenDerForm.contains(person)) {
      throw ArgumentError.value(
          person.bezeichnung, 'person', 'hat für ${rahmen.jahr} keine eigene Erklärung');
    }
    _pruefeErwartung(rahmen);
  }

  static void _pruefeErwartung(Jahresrahmen rahmen) {
    // Ohne die Form ginge der frühere Haken verloren, statt sich umzuwandeln.
    if (rahmen.personenDerForm.isEmpty) {
      throw ArgumentError.value(rahmen.erwartung, 'rahmen', 'nennt keine Form des Jahres');
    }
    if (!rahmen.erwartung.personen.every(rahmen.personenDerForm.contains)) {
      throw ArgumentError.value(rahmen.erwartung.personen, 'rahmen',
          'nennt Erklärungen, die es für ${rahmen.jahr} nicht gibt');
    }
  }

  static void _pruefeNachJahresende(int jahr, DateTime tag, String name) {
    if (nurDatum(tag).isBefore(datum(jahr + 1, 1, 1))) {
      throw ArgumentError.value(tag, name, 'Das Steuerjahr $jahr ist da noch nicht zu Ende');
    }
  }

  static double? _cent(double? betrag, String name) =>
      betrag == null ? null : centbetrag(betrag, name);

  /// Alle Spalten der festgehaltenen Schätzung; ohne [s] leer.
  static SteuererklaerungenCompanion _schaetzungsspalten(Schaetzungskern? s) =>
      SteuererklaerungenCompanion(
        schaetzungAm: Value(_tag(s?.am)),
        schaetzungErgebnis: Value(_cent(s?.ergebnis, 'ergebnis')),
        schaetzungZve: Value(_cent(s?.zve, 'zve')),
        schaetzungEinkommensteuer: Value(_cent(s?.einkommensteuer, 'einkommensteuer')),
        schaetzungSoli: Value(_cent(s?.soli, 'soli')),
        schaetzungKirchensteuer: Value(_cent(s?.kirchensteuer, 'kirchensteuer')),
        schaetzungAbgeltungsteuer: Value(_cent(s?.abgeltungsteuer, 'abgeltungsteuer')),
        schaetzungBereitsGezahlt: Value(_cent(s?.bereitsGezahlt, 'bereitsGezahlt')),
        schaetzungVorlaeufig: Value(s?.vorlaeufig),
      );

  /// Alle Spalten des Bescheids. Ein Zahltag ohne Nachzahlung und ein Zugang
  /// bis zur berechneten Bekanntgabe ändern nichts und werden nicht gespeichert.
  static SteuererklaerungenCompanion _bescheidspalten(int jahr, Bescheidangaben b) {
    _pruefeNachJahresende(jahr, b.vom, 'vom');
    final vom = nurDatum(b.vom);
    final ergebnis = centbetrag(b.ergebnis, 'ergebnis');
    final zahlbarBis = ergebnis < 0 ? _tag(b.zahlbarBis) : null;
    final zugang = _tag(b.zugangAm);
    for (final (tag, name) in [(zahlbarBis, 'zahlbarBis'), (zugang, 'zugangAm')]) {
      if (tag != null && tag.isBefore(vom)) {
        throw ArgumentError.value(tag, name, 'liegt vor dem Datum des Bescheids');
      }
    }
    return SteuererklaerungenCompanion(
      bescheidVom: Value(vom),
      bescheidErgebnis: Value(ergebnis),
      bescheidZve: Value(_cent(b.zve, 'zve')),
      bescheidEinkommensteuer: Value(_cent(b.einkommensteuer, 'einkommensteuer')),
      bescheidSoli: Value(_cent(b.soli, 'soli')),
      bescheidKirchensteuer: Value(_cent(b.kirchensteuer, 'kirchensteuer')),
      zahlbarBis: Value(zahlbarBis),
      zugangAm: Value(zugang != null && zugang.isAfter(bekanntgabe(vom)) ? zugang : null),
    );
  }

  static void _pruefePosten(Postenwunsch wunsch, double ergebnis) {
    if (wunsch is KeinPosten || wunsch is PostenLoeschen) return;
    if (ergebnis == 0) {
      throw ArgumentError.value(ergebnis, 'ergebnis', 'Ohne Betrag gibt es keinen Posten');
    }
    final name = switch (wunsch) {
      NeuerPosten(:final name) => name,
      PostenAnpassen(:final name) => name,
      _ => null,
    };
    if (name != null && name.trim().isEmpty) {
      throw ArgumentError.value(name, 'name', 'Der Posten braucht einen Namen');
    }
  }

  // Die Hilfen ab hier öffnen keinen eigenen Zug; sie laufen im Zug des
  // Vorgangs, der sie ruft.

  // ---- Die Erklärungen eines Jahres ----

  Future<List<SteuererklaerungZeile>> _zeilen(int jahr) =>
      (_db.select(_db.steuererklaerungen)..where((e) => e.steuerjahr.equals(jahr))).get();

  Future<SteuererklaerungZeile?> _zeile(int jahr, Belegperson person) =>
      (_db.select(_db.steuererklaerungen)
            ..where((e) => e.steuerjahr.equals(jahr) & e.person.equals(person.bezeichnung)))
          .getSingleOrNull();

  /// Schreibt [werte] an die Erklärung und legt sie an, wenn es sie noch nicht
  /// gibt. Was [werte] nicht nennt, bleibt stehen.
  Future<void> _schreibe(int jahr, Belegperson person, SteuererklaerungenCompanion werte) =>
      _db.into(_db.steuererklaerungen).insertOnConflictUpdate(
            werte.copyWith(steuerjahr: Value(jahr), person: Value(person.bezeichnung)),
          );

  /// Führt [vorgang] in einem Zug aus und danach das archivierte Jahr nach.
  Future<T> _mitArchiv<T>(
    Jahresrahmen rahmen,
    Archivwahl? wahl,
    Future<T> Function() vorgang,
  ) =>
      _db.transaction(() async {
        final vorher =
            await liesBescheidstand(_db, rahmen.jahr, erwartung: rahmen.erwartung);
        final ergebnis = await vorgang();
        await fuehreSteuerNach(
          _db,
          rahmen.jahr,
          vorher: vorher,
          nachher: await liesBescheidstand(_db, rahmen.jahr, erwartung: rahmen.erwartung),
          wahl: wahl,
        );
        return ergebnis;
      });

  /// Das Steuerergebnis von [jahr] im Jahresabschluss; `null`, wenn das Jahr dort
  /// nicht steht.
  Future<Archivsteuer?> _archivsteuer(int jahr) async {
    final zeile = await (_db.select(_db.jahre)..where((j) => j.jahr.equals(jahr)))
        .getSingleOrNull();
    return zeile == null
        ? null
        : (ergebnis: zeile.steuerErgebnis, vorlaeufig: zeile.steuerVorlaeufig);
  }

  // ---- Der frühere Haken am Termin ----

  /// Der frühere Haken von [jahr], solange er gilt.
  Future<ErledigterTerminZeile?> _haken(int jahr) => geltenderHakenIn(_db, jahr);

  Future<void> _loescheHaken(ErledigterTerminZeile haken) =>
      (_db.delete(_db.erledigteTermine)..where((e) => e.id.equals(haken.id))).go();

  /// Macht aus dem früheren Haken, falls er gilt, Abgaben der einzelnen
  /// Erklärungen, auch der von [person]. Ergibt, ob es ihn gab.
  Future<bool> _wandleAltenHaken(Jahresrahmen rahmen, Belegperson person) async {
    final haken = await _haken(rahmen.jahr);
    if (haken == null) return false;
    await _ersetzeHaken(rahmen, haken, am: haken.erledigtAm, notiz: haken.notiz, dazu: person);
    return true;
  }

  Future<void> _ersetzeHaken(
    Jahresrahmen rahmen,
    ErledigterTerminZeile haken, {
    required DateTime am,
    required String notiz,
    Belegperson? dazu,
  }) async {
    final erwartung = rahmen.erwartung;
    final alle = !erwartung.sicher || erwartung.personen.isEmpty;
    for (final person in rahmen.personenDerForm) {
      if (!alle && person != dazu && !erwartung.personen.contains(person)) continue;
      await _schreibe(
        rahmen.jahr,
        person,
        SteuererklaerungenCompanion(
          abgegebenAm: Value(nurDatum(am)),
          notiz: Value(notiz.trim()),
        ),
      );
    }
    await _halteAngabenFest(rahmen);
    await _loescheHaken(haken);
  }

  // ---- Was mit einem Stand festgehalten wird ----

  Future<void> _halteAngabenFest(Jahresrahmen rahmen) => halteAngabenFestIn(
        _db,
        steuerjahr: rahmen.jahr,
        auftrag: (angaben: rahmen.ohneZeile, herkunft: herkunftAbgabe),
        am: nurDatum(rahmen.am),
      );

  Future<void> _halteParagraf35aFest(Jahresrahmen rahmen) => halteParagraf35aFuerAbgabeIn(
        _db,
        steuerjahr: rahmen.jahr,
        abrechnungen: rahmen.paragraf35a,
        am: nurDatum(rahmen.am),
      );

  /// Der umgewandelte Haken gilt wie eine Abgabe – aber nur, wenn der Vorgang
  /// danach noch eine stehen lässt.
  Future<void> _halteParagraf35aNachUmwandlungFest(Jahresrahmen rahmen) async {
    if ((await _zeilen(rahmen.jahr)).any((z) => z.abgegebenAm != null)) {
      await _halteParagraf35aFest(rahmen);
    }
  }

  /// Löst die festgehaltenen Angaben, sobald keine Erklärung des Jahres mehr
  /// einen Stand hat.
  Future<Angabenloesung> _loeseAngaben(Jahresrahmen rahmen) async =>
      await formGesperrt(rahmen.jahr)
          ? Angabenloesung.unveraendert
          : loeseAngabenNachRuecknahmeIn(
              _db,
              steuerjahr: rahmen.jahr,
              ohneZeile: rahmen.ohneZeile,
            );

  // ---- Der einmalige Posten zum Bescheid ----

  /// `null` auch, wenn es zur Nummer keinen Posten mehr gibt.
  Future<AbrechnungZeile?> _posten(int? id) async => id == null
      ? null
      : (_db.select(_db.abrechnungen)..where((a) => a.id.equals(id))).getSingleOrNull();

  Future<void> _aenderePosten(int id, AbrechnungenCompanion werte) =>
      (_db.update(_db.abrechnungen)..where((a) => a.id.equals(id))).write(werte);

  Future<void> _loeschePosten(int id) =>
      (_db.delete(_db.abrechnungen)..where((a) => a.id.equals(id))).go();

  Future<void> _verweise(int jahr, Belegperson person, int? id) =>
      _schreibe(jahr, person, SteuererklaerungenCompanion(abrechnungId: Value(id)));

  /// Erfüllt den [wunsch] zum geschriebenen [bescheid]; [verknuepft] ist die
  /// Nummer, auf die die Erklärung bisher zeigte.
  Future<void> _erfuellePosten(
    int jahr,
    Belegperson person,
    SteuererklaerungenCompanion bescheid,
    Postenwunsch wunsch,
    int? verknuepft,
  ) async {
    if (wunsch is KeinPosten) return;
    final vom = bescheid.bescheidVom.value!;
    final betrag = bescheid.bescheidErgebnis.value!;
    final bisher = await _posten(verknuepft);
    switch (wunsch) {
      case KeinPosten():
        break;
      case NeuerPosten(:final name, :final faelligAm, :final bezahltAm):
        // Zwei Posten zum selben Bescheid stünden doppelt im Plan.
        if (bisher != null) {
          throw ArgumentError.value(name, 'posten', 'Zum Bescheid gibt es schon einen Posten');
        }
        final id = await _db.into(_db.abrechnungen).insert(AbrechnungenCompanion.insert(
              name: name.trim(),
              betrag: betrag,
              faelligAm: Value(nurDatum(faelligAm)),
              quelle: Value(steuerpostenquelle(vom)),
              beruecksichtigen: const Value(true),
              bezahltAm: Value(_tag(bezahltAm)),
            ));
        await _verweise(jahr, person, id);
      case VorhandenerPosten(:final id, :final anpassen, :final faelligAm):
        if (bisher != null && bisher.id != id) {
          throw ArgumentError.value(id, 'posten', 'Zum Bescheid gibt es schon einen Posten');
        }
        final posten = await _posten(id);
        if (posten == null) throw _postenFehlt();
        await _pruefeFrei(jahr, person, id);
        if (anpassen && posten.bezahltAm == null) {
          final zugang = bescheid.zugangAm.value;
          final frist = zahlungsfrist(
            ergebnis: betrag,
            einspruchsende: einspruchsende(bekanntgabe(vom, zugangAm: zugang)),
            zahlbarBis: bescheid.zahlbarBis.value,
          );
          await _aenderePosten(
            id,
            AbrechnungenCompanion(
              betrag: Value(betrag),
              // Ohne Zahlungsfrist, also bei einer Erstattung, bleibt der
              // erwartete Tag.
              faelligAm:
                  frist == null ? const Value.absent() : Value(nurDatum(faelligAm ?? frist)),
              beruecksichtigen: const Value(true),
            ),
          );
        }
        await _verweise(jahr, person, id);
      case PostenAnpassen(:final name, :final faelligAm, :final bezahltAm):
        if (bisher == null) throw _postenFehlt();
        if (bisher.bezahltAm != null) return;
        final vonDerApp = vomBescheidAngelegt(bisher.quelle);
        await _aenderePosten(
          bisher.id,
          AbrechnungenCompanion(
            name: vonDerApp && name != null ? Value(name.trim()) : const Value.absent(),
            betrag: Value(betrag),
            faelligAm: Value(nurDatum(faelligAm)),
            quelle: vonDerApp ? Value(steuerpostenquelle(vom)) : const Value.absent(),
            bezahltAm: bezahltAm == null ? const Value.absent() : Value(_tag(bezahltAm)),
          ),
        );
      case PostenLoeschen():
        if (bisher?.bezahltAm != null) return;
        if (bisher != null) await _loeschePosten(bisher.id);
        await _verweise(jahr, person, null);
    }
  }

  static StateError _postenFehlt() => StateError('Den einmaligen Posten gibt es nicht mehr.');

  /// Zwei Erklärungen verweisen nie auf denselben Posten.
  Future<void> _pruefeFrei(int jahr, Belegperson person, int id) async {
    final verweise = await (_db.select(_db.steuererklaerungen)
          ..where((e) => e.abrechnungId.equals(id)))
        .get();
    if (verweise.any((e) => e.steuerjahr != jahr || e.person != person.bezeichnung)) {
      throw ArgumentError.value(id, 'posten', 'gehört schon zu einem anderen Bescheid');
    }
  }
}
