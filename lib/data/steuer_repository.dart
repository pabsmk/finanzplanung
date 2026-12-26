import 'package:drift/drift.dart';

import '../core/excel/runden.dart';
import '../domain/steuer/erklaerung.dart';
import '../domain/steuer/jahresangaben.dart';
import '../domain/steuer/steuerbelege.dart' show Belegperson;
import '../domain/termine/termine.dart' show Terminart;
import 'belegverweise.dart';
import 'buchungen_repository.dart';
import 'db/datenbank.dart';
import 'nebenkosten_repository.dart' show belegherkunftNebenkosten;
import 'steuerarchiv.dart' show erklaerungsdatenAus;
import 'vertraege_repository.dart' show zahlungsartVertrag;

/// Werte der Spalte `person` in [Steuerangaben] und [Rentenangaben].
const steuerPerson1 = 'Person 1';
const steuerPerson2 = 'Person 2';

/// Werte der Einstellung [Einstellung.zusammenveranlagung].
const zusammenveranlagungJa = 'ja';
const zusammenveranlagungNein = 'nein';

/// Eigene Kapitalbeträge einer Person in einem Steuerjahr; leer heißt „nicht
/// angegeben“ – dann zählt ihr Anteil am Betrag des Haushalts.
typedef Kapitalbetraege = ({double? ertraege, double? steuer});

typedef _Kapitalzeilen = ({
  SteuerjahreCompanion haushalt,
  List<SteuerpersonenCompanion> personen,
});

/// Für das Steuerjahr sind schon Angaben festgehalten; was ab jetzt gelten
/// soll, wirkte dort nicht.
class JahrSchonFestgehalten implements Exception {
  const JahrSchonFestgehalten(this.steuerjahr);

  final int steuerjahr;

  @override
  String toString() => 'Für $steuerjahr sind die Angaben schon festgehalten.';
}

/// Die Art der Erklärung eines Jahres soll sich ändern, obwohl es schon eine
/// Erklärung mit einem Stand gibt.
class FormGesperrt implements Exception {
  const FormGesperrt(this.steuerjahr);

  final int steuerjahr;

  @override
  String toString() => 'Die Art der Erklärung für $steuerjahr ist gesperrt.';
}

/// Die festgehaltenen Angaben eines Jahres sollen sich lösen, obwohl sie zu einer
/// Erklärung mit einem Stand gehören.
class AngabenGebunden implements Exception {
  const AngabenGebunden(this.steuerjahr);

  final int steuerjahr;

  @override
  String toString() => 'Die Angaben für $steuerjahr gehören zu einer Erklärung.';
}

/// Den Beleg, der sich ändern soll, hat inzwischen jemand gelöscht.
class BelegFehlt implements Exception {
  const BelegFehlt();

  @override
  String toString() => 'Diesen Beleg gibt es nicht mehr.';
}

/// Die Buchung oder, mit [zahlung], die Zahlung, zu der ein Beleg entstehen
/// oder gehören soll, gibt es nicht mehr.
class BelegquelleFehlt implements Exception {
  const BelegquelleFehlt({required this.zahlung});

  final bool zahlung;

  @override
  String toString() =>
      zahlung ? 'Die Zahlung gibt es nicht mehr.' : 'Die Buchung gibt es nicht mehr.';
}

/// Zu der Buchung oder, mit [zahlung], der Zahlung passt kein Steuerbeleg: Die
/// Buchung ist keine Ausgabe, die Zahlung ein Eingang oder – mit
/// [ohneVertrag] – keine Vertragszahlung.
class BelegquelleUngeeignet implements Exception {
  const BelegquelleUngeeignet({required this.zahlung, this.ohneVertrag = false});

  final bool zahlung;

  /// Die Zahlung gehört zu keinem Vertrag, etwa weil sie inzwischen einem
  /// Kredit zugeordnet ist. Das geht vor dem Eingang aufs Konto.
  final bool ohneVertrag;

  @override
  String toString() => !zahlung
      ? 'Die Buchung ist keine Ausgabe mehr.'
      : ohneVertrag
          ? 'Die Zahlung gehört nicht mehr zu einem Vertrag.'
          : 'Die Zahlung ist jetzt ein Eingang aufs Konto.';
}

/// Zu der Buchung oder, mit [zahlung], der Zahlung gibt es schon einen Beleg.
class BelegSchonVorhanden implements Exception {
  const BelegSchonVorhanden({required this.zahlung});

  final bool zahlung;

  @override
  String toString() => zahlung
      ? 'Zu dieser Zahlung gibt es schon einen Steuerbeleg.'
      : 'Zu dieser Buchung gibt es schon einen Steuerbeleg.';
}

/// Der Beleg, der zu einer Quelle gehören soll, hat schon eine andere oder
/// stammt aus der Nebenkostenabrechnung.
class BelegAnderweitigVerbunden implements Exception {
  const BelegAnderweitigVerbunden();

  @override
  String toString() => 'Der Beleg gehört schon zu einer anderen Zahlung.';
}

/// [betrag] auf den Cent gerundet, aus -0 wird 0. Wirft [ArgumentError] mit
/// [name], wenn er keine endliche Zahl ist.
double centbetrag(double betrag, String name) {
  final gerundet = round(betrag, 2);
  if (!gerundet.isFinite) {
    throw ArgumentError.value(betrag, name, 'Der Betrag muss eine endliche Zahl sein.');
  }
  return gerundet == 0 ? 0 : gerundet;
}

double? _centOderLeer(double? betrag, String name) =>
    betrag == null ? null : centbetrag(betrag, name);

/// [wert] auf den Cent gerundet; ein nicht genannter bleibt ungenannt.
Value<double> _centWert(Value<double> wert, String name) =>
    wert.present ? Value(centbetrag(wert.value, name)) : wert;

String _gepruefterPersonentext(String person) {
  if (person != steuerPerson1 && person != steuerPerson2) {
    throw ArgumentError.value(person, 'person', 'nur „$steuerPerson1“ oder „$steuerPerson2“');
  }
  return person;
}

Future<SteuerhaushaltZeile?> _haushaltszeile(AppDatenbank db, int steuerjahr) =>
    (db.select(db.steuerhaushalte)..where((h) => h.steuerjahr.equals(steuerjahr)))
        .getSingleOrNull();

/// Die sechs Angaben eines Jahres als Spalten, ohne Jahr, Herkunft und Tag.
SteuerhaushalteCompanion _haushaltswerte(Jahresangaben a) => SteuerhaushalteCompanion(
      form: Value(a.form.text),
      kinder: Value(a.kinder),
      status1: Value(a.status1),
      status2: Value(a.status2),
      kirchensteuer1: Value(a.kirche1),
      kirchensteuer2: Value(a.kirche2),
    );

/// Hält die Angaben des [auftrag]s für [steuerjahr] fest, wenn es dafür noch
/// keine gibt; eine vorhandene Zeile bleibt unverändert. `true`, wenn sie
/// angelegt wurde. Ohne eigene Transaktion – für Vorgänge, die noch mehr
/// schreiben.
Future<bool> halteAngabenFestIn(
  AppDatenbank db, {
  required int steuerjahr,
  required Festhalteauftrag auftrag,
  required DateTime am,
}) async {
  if (await _haushaltszeile(db, steuerjahr) != null) return false;
  await db.into(db.steuerhaushalte).insert(_haushaltswerte(auftrag.angaben).copyWith(
        steuerjahr: Value(steuerjahr),
        herkunft: Value(auftrag.herkunft),
        festgehaltenAm: Value(am),
      ));
  return true;
}

/// Was beim Zurücknehmen eines Stands aus den festgehaltenen Angaben wurde.
enum Angabenloesung {
  /// Es gab keine, oder der Nutzer hat sie selbst festgelegt.
  unveraendert,

  /// Gelöscht: Das Jahr folgt wieder den Einstellungen und Personen.
  geloest,

  /// Sie weichen von den heutigen Angaben ab und bleiben deshalb stehen, jetzt
  /// als vom Nutzer festgelegt.
  behalten,
}

/// Löst die mit einer Erklärung festgehaltenen Angaben von [steuerjahr],
/// nachdem dort der letzte Stand zurückgenommen wurde – das prüft der
/// Aufrufer. [ohneZeile] sind die Angaben, die sonst für das Jahr gälten:
/// Weichen die festgehaltenen davon ab, bleiben sie stehen, damit sich die
/// Zahlen des Jahres nicht still ändern. Ohne eigene Transaktion.
Future<Angabenloesung> loeseAngabenNachRuecknahmeIn(
  AppDatenbank db, {
  required int steuerjahr,
  required Jahresangaben ohneZeile,
}) async {
  final zeile = await _haushaltszeile(db, steuerjahr);
  if (zeile == null || zeile.herkunft != herkunftAbgabe) return Angabenloesung.unveraendert;
  final form = Steuerform.vonText(zeile.form);
  final gleich = form != null &&
      Jahresangaben(
        form: form,
        kinder: zeile.kinder,
        status1: zeile.status1,
        status2: zeile.status2,
        kirche1: zeile.kirchensteuer1,
        kirche2: zeile.kirchensteuer2,
      ).gleicheWerte(ohneZeile);
  if (gleich) {
    await (db.delete(db.steuerhaushalte)..where((h) => h.steuerjahr.equals(steuerjahr))).go();
    return Angabenloesung.geloest;
  }
  await (db.update(db.steuerhaushalte)..where((h) => h.steuerjahr.equals(steuerjahr)))
      .write(const SteuerhaushalteCompanion(herkunft: Value(herkunftBewusst)));
  return Angabenloesung.behalten;
}

Future<bool> _hatStandIn(AppDatenbank db, int steuerjahr) async {
  final zeilen = await (db.select(db.steuererklaerungen)
        ..where((e) => e.steuerjahr.equals(steuerjahr)))
      .get();
  return zeilen.any((z) => erklaerungsdatenAus(z)?.eigenerStand != null);
}

/// Der frühere Haken am Termin von [steuerjahr], solange er gilt – also keine
/// Erklärung des Jahres einen eigenen Stand hat. Ohne eigene Transaktion.
Future<ErledigterTerminZeile?> geltenderHakenIn(AppDatenbank db, int steuerjahr) async {
  if (await _hatStandIn(db, steuerjahr)) return null;
  final kennung =
      erklaerungskennung((steuerjahr: steuerjahr, person: Belegperson.gemeinsam));
  return (db.select(db.erledigteTermine)
        ..where((e) =>
            e.art.equals(Terminart.steuererklaerung.name) &
            e.kennung.equals(kennung) &
            e.anlass.equals('')))
      .getSingleOrNull();
}

/// Ob die Angaben von [steuerjahr] zu einer Erklärung gehören: Eine hat einen
/// Stand, oder der frühere Haken gilt. Ohne eigene Transaktion.
Future<bool> angabenGebundenIn(AppDatenbank db, int steuerjahr) async =>
    await _hatStandIn(db, steuerjahr) || await geltenderHakenIn(db, steuerjahr) != null;

/// Steuerbelege, Lohn- und Rentenangaben und die Angaben des Haushalts.
class SteuerRepository {
  SteuerRepository(this._db);

  final AppDatenbank _db;

  /// Alle Belege, neueste zuerst.
  Stream<List<SteuerbelegZeile>> beobachteBelege() => (_db.select(_db.steuerbelege)
        ..orderBy([
          (b) => OrderingTerm(expression: b.datum, mode: OrderingMode.desc),
          (b) => OrderingTerm(expression: b.id, mode: OrderingMode.desc),
        ]))
      .watch();

  /// Legt einen Beleg an oder ändert den mit [id]. Wirft [BelegFehlt], wenn es
  /// diesen nicht mehr gibt, und [ArgumentError], wenn Betrag oder Erstattung
  /// keine endliche Zahl ist.
  Future<void> speichereBeleg(SteuerbelegeCompanion beleg, {int? id}) async {
    final daten = beleg.copyWith(
      betrag: _centWert(beleg.betrag, 'betrag'),
      erstattung: _centWert(beleg.erstattung, 'erstattung'),
    );
    if (id == null) {
      await _db.into(_db.steuerbelege).insert(daten);
    } else {
      final geaendert =
          await (_db.update(_db.steuerbelege)..where((b) => b.id.equals(id))).write(daten);
      if (geaendert == 0) throw const BelegFehlt();
    }
  }

  Future<void> loescheBeleg(int id) =>
      (_db.delete(_db.steuerbelege)..where((b) => b.id.equals(id))).go();

  /// Legt einen Beleg zu genau einer Quelle an, der Buchung [buchungId] oder
  /// der Zahlung [zahlungId], und liefert seine Nummer. Er zählt im Jahr seines
  /// Datums; ein Steuerjahr in [beleg] zählt nicht. Beträge stehen wie bei
  /// [speichereBeleg] auf den Cent genau da.
  ///
  /// Wirft [ArgumentError], bevor es etwas liest, wenn nicht genau eine Quelle
  /// genannt ist oder ein Betrag keine endliche Zahl ist; [BelegquelleFehlt],
  /// [BelegquelleUngeeignet] und [BelegSchonVorhanden] in dieser Reihenfolge.
  /// Wirft es, ist nichts geschrieben.
  Future<int> belegAusQuelleAnlegen(
    SteuerbelegeCompanion beleg, {
    int? buchungId,
    int? zahlungId,
  }) async {
    final verweis = _verweisAuf(buchungId: buchungId, zahlungId: zahlungId);
    final daten = beleg.copyWith(
      betrag: _centWert(beleg.betrag, 'betrag'),
      erstattung: _centWert(beleg.erstattung, 'erstattung'),
      steuerjahr: const Value(null),
      herkunft: verweis.herkunft,
      buchungId: verweis.buchungId,
      zahlungId: verweis.zahlungId,
    );
    return _db.transaction(() async {
      await _pruefeBelegquelle(buchungId: buchungId, zahlungId: zahlungId);
      return _db.into(_db.steuerbelege).insert(daten);
    });
  }

  /// Verbindet den vorhandenen Beleg [belegId] mit genau einer Quelle, der
  /// Buchung [buchungId] oder der Zahlung [zahlungId]. Sein Inhalt und sein
  /// Steuerjahr bleiben, wie sie sind.
  ///
  /// Wirft wie [belegAusQuelleAnlegen], danach [BelegFehlt] und zuletzt
  /// [BelegAnderweitigVerbunden]. Wirft es, ist nichts geschrieben.
  Future<void> belegVerbinden(int belegId, {int? buchungId, int? zahlungId}) async {
    final verweis = _verweisAuf(buchungId: buchungId, zahlungId: zahlungId);
    await _db.transaction(() async {
      await _pruefeBelegquelle(buchungId: buchungId, zahlungId: zahlungId);
      final beleg = await (_db.select(_db.steuerbelege)..where((b) => b.id.equals(belegId)))
          .getSingleOrNull();
      if (beleg == null) throw const BelegFehlt();
      if (beleg.herkunft == belegherkunftNebenkosten || await _lebendeHerkunft(beleg) != null) {
        throw const BelegAnderweitigVerbunden();
      }
      await (_db.update(_db.steuerbelege)..where((b) => b.id.equals(belegId))).write(verweis);
    });
  }

  /// Herkunft und Nummern eines Belegs zu genau einer Quelle; die andere
  /// Nummer ist ausdrücklich leer. Wirft [ArgumentError], wenn keine oder zwei
  /// Quellen genannt sind.
  static SteuerbelegeCompanion _verweisAuf({int? buchungId, int? zahlungId}) {
    if ((buchungId == null) == (zahlungId == null)) {
      throw ArgumentError('Ein Beleg gehört zu genau einer Buchung oder einer Zahlung.');
    }
    return SteuerbelegeCompanion(
      herkunft: Value(buchungId == null ? belegherkunftZahlung : belegherkunftBuchung),
      buchungId: Value(buchungId),
      zahlungId: Value(zahlungId),
    );
  }

  /// Prüft die eine genannte Quelle: Es gibt sie, sie ist eine Ausgabe des
  /// Haushaltsbuchs bzw. eine Vertragszahlung, die kein Eingang ist, und sie
  /// hat noch keinen Beleg.
  Future<void> _pruefeBelegquelle({int? buchungId, int? zahlungId}) async {
    final zahlung = zahlungId != null;
    if (zahlung) {
      final z = await (_db.select(_db.zahlungen)..where((z) => z.id.equals(zahlungId)))
          .getSingleOrNull();
      if (z == null) throw const BelegquelleFehlt(zahlung: true);
      final ohneVertrag = z.zahlungsart != zahlungsartVertrag;
      if (ohneVertrag || z.zufluss == true) {
        throw BelegquelleUngeeignet(zahlung: true, ohneVertrag: ohneVertrag);
      }
    } else {
      final b = await (_db.select(_db.buchungen)..where((b) => b.id.equals(buchungId!)))
          .getSingleOrNull();
      if (b == null) throw const BelegquelleFehlt(zahlung: false);
      if (b.typ != buchungstypAusgabe) throw const BelegquelleUngeeignet(zahlung: false);
    }

    final belege = await (_db.select(_db.steuerbelege)
          ..where((b) =>
              zahlung ? b.zahlungId.equals(zahlungId) : b.buchungId.equals(buchungId!)))
        .get();
    final herkunft = zahlung ? belegherkunftZahlung : belegherkunftBuchung;
    for (final beleg in belege) {
      if (await _lebendeHerkunft(beleg) == herkunft) throw BelegSchonVorhanden(zahlung: zahlung);
    }
  }

  /// Fragt [lebendeBelegherkunft], wozu [beleg] heute gehört, und liest dafür
  /// nur, was die Antwort braucht: Entscheidet schon die Buchung, stört eine
  /// Zahlung mit unlesbarem Datum nicht, und zu einem Beleg aus der
  /// Nebenkostenabrechnung wird gar nichts gelesen.
  Future<String?> _lebendeHerkunft(SteuerbelegZeile beleg) async {
    if (beleg.herkunft == belegherkunftNebenkosten) return null;
    final buchungId = beleg.buchungId;
    final buchung = buchungId == null
        ? null
        : await (_db.select(_db.buchungen)..where((b) => b.id.equals(buchungId)))
            .getSingleOrNull();
    final ohneZahlung = lebendeBelegherkunft(beleg, buchung: buchung, zahlung: null);
    final zahlungId = beleg.zahlungId;
    if (ohneZahlung != null || zahlungId == null) return ohneZahlung;
    final zahlung = await (_db.select(_db.zahlungen)..where((z) => z.id.equals(zahlungId)))
        .getSingleOrNull();
    return lebendeBelegherkunft(beleg, buchung: buchung, zahlung: zahlung);
  }

  /// Die Lohnangaben aller Jahre und Personen.
  Stream<List<SteuerangabenZeile>> beobachteAngaben() => _db.select(_db.steuerangaben).watch();

  /// Die weiteren Angaben je Steuerjahr und Person – Steuerklasse, Lohnersatz,
  /// eigene Kapitalbeträge –, das früheste Jahr zuerst.
  Stream<List<SteuerpersonZeile>> beobachteSteuerpersonen() => (_db.select(_db.steuerpersonen)
        ..orderBy([
          (p) => OrderingTerm(expression: p.steuerjahr),
          (p) => OrderingTerm(expression: p.person),
        ]))
      .watch();

  /// Speichert Lohn und Wege ([angaben]) und die Angaben, an denen
  /// Abgabepflicht und Frist hängen, für eine Person und ein Steuerjahr in
  /// einem Zug. Leer heißt bei den vier Angaben „nicht angegeben“ und bleibt
  /// leer; die eigenen Kapitalbeträge der Person bleiben unberührt.
  ///
  /// [angaben] muss Steuerjahr, Person und ausdrücklich „vorläufig“ nennen:
  /// Fehlte es, blieben echte Werte nach einer Übernahme aus dem Vorjahr
  /// still vorläufig. Sonst wirft es [ArgumentError] und schreibt nichts.
  Future<void> speichereLohn({
    required SteuerangabenCompanion angaben,
    required String? steuerklasse,
    required double? lohnersatz,
    required bool? mehrereArbeitgeber,
    required bool? freibetrag,
  }) async {
    if (!angaben.steuerjahr.present || !angaben.person.present) {
      throw ArgumentError.value(angaben, 'angaben', 'Steuerjahr und Person fehlen');
    }
    if (!angaben.vorlaeufig.present || angaben.vorlaeufig.value == null) {
      throw ArgumentError.value(angaben, 'angaben', '„vorläufig“ fehlt');
    }
    _gepruefterPersonentext(angaben.person.value);
    final lohn = _lohnAufCent(angaben);
    final person = SteuerpersonenCompanion(
      steuerjahr: angaben.steuerjahr,
      person: angaben.person,
      steuerklasse: Value(steuerklasse),
      lohnersatz: Value(_centOderLeer(lohnersatz, 'lohnersatz')),
      mehrereArbeitgeber: Value(mehrereArbeitgeber),
      freibetrag: Value(freibetrag),
    );
    await _db.transaction(() async {
      await _db.into(_db.steuerangaben).insertOnConflictUpdate(lohn);
      await _db.into(_db.steuerpersonen).insertOnConflictUpdate(person);
    });
  }

  static SteuerangabenCompanion _lohnAufCent(SteuerangabenCompanion a) {
    final km = a.entfernungKm;
    if (km.present && !km.value.isFinite) {
      throw ArgumentError.value(km.value, 'entfernungKm', 'keine endliche Zahl');
    }
    return a.copyWith(
      bruttolohn: _centWert(a.bruttolohn, 'bruttolohn'),
      lohnsteuer: _centWert(a.lohnsteuer, 'lohnsteuer'),
      solidaritaetszuschlag: _centWert(a.solidaritaetszuschlag, 'solidaritaetszuschlag'),
      kirchensteuer: _centWert(a.kirchensteuer, 'kirchensteuer'),
      rvArbeitnehmer: _centWert(a.rvArbeitnehmer, 'rvArbeitnehmer'),
      rvArbeitgeber: _centWert(a.rvArbeitgeber, 'rvArbeitgeber'),
      krankenversicherung: _centWert(a.krankenversicherung, 'krankenversicherung'),
      pflegeversicherung: _centWert(a.pflegeversicherung, 'pflegeversicherung'),
      arbeitslosenversicherung: _centWert(a.arbeitslosenversicherung, 'arbeitslosenversicherung'),
    );
  }

  /// Die Kapitalbeträge des Haushalts je Steuerjahr.
  Stream<List<SteuerjahrZeile>> beobachteSteuerjahre() => _db.select(_db.steuerjahre).watch();

  /// Die Renten beider Personen.
  Stream<List<RentenangabenZeile>> beobachteRentenangaben() =>
      _db.select(_db.rentenangaben).watch();

  Future<void> speichereRentenangaben(RentenangabenCompanion daten) =>
      _db.into(_db.rentenangaben).insertOnConflictUpdate(daten);

  /// Die Rentenanpassungen beider Personen, die früheste zuerst.
  Stream<List<RentenanpassungZeile>> beobachteRentenanpassungen() =>
      (_db.select(_db.rentenanpassungen)
            ..orderBy([
              (a) => OrderingTerm(expression: a.gueltigAb),
              (a) => OrderingTerm(expression: a.person),
            ]))
          .watch();

  /// Speichert die Monatsrenten einer Person ab [gueltigAb]; der Tag zählt als
  /// sein Monatserster. Eine Anpassung desselben Monats wird ersetzt, ebenso
  /// die bisherige mit dem Datum [bisherAb], wenn sie verschoben wurde.
  Future<void> speichereRentenanpassung({
    required String person,
    required DateTime gueltigAb,
    required double gesetzlicheRente,
    required double betriebsrente,
    required double privateRente,
    DateTime? bisherAb,
  }) {
    final ab = DateTime.utc(gueltigAb.year, gueltigAb.month);
    return _db.transaction(() async {
      if (bisherAb != null && bisherAb != ab) await loescheRentenanpassung(person, bisherAb);
      await _db.into(_db.rentenanpassungen).insertOnConflictUpdate(RentenanpassungenCompanion(
            person: Value(person),
            gueltigAb: Value(ab),
            gesetzlicheRente: Value(gesetzlicheRente),
            betriebsrente: Value(betriebsrente),
            privateRente: Value(privateRente),
          ));
    });
  }

  Future<void> loescheRentenanpassung(String person, DateTime gueltigAb) =>
      (_db.delete(_db.rentenanpassungen)
            ..where((a) => a.person.equals(person) & a.gueltigAb.equalsValue(gueltigAb)))
          .go();

  /// Die für einzelne Steuerjahre festgehaltenen Angaben des Haushalts, das
  /// früheste Jahr zuerst.
  Stream<List<SteuerhaushaltZeile>> beobachteHaushalte() => (_db.select(_db.steuerhaushalte)
        ..orderBy([(h) => OrderingTerm(expression: h.steuerjahr)]))
      .watch();

  /// Speichert, was ab jetzt für den Haushalt gilt: die Art der Erklärung und
  /// die Kinderzahl für alle Jahre ohne festgehaltene Angaben, die
  /// Kapitalbeträge nur für [steuerjahr].
  ///
  /// Die Jahre in [festhalten] behalten zuvor ihre dort genannten Angaben, mit
  /// [am] als Tag. Ohne [form] bleiben beide Einstellungen zur Form, wie sie
  /// sind – so wird eine nur angenommene Form nicht still festgelegt. Ohne
  /// [kapitalertraege] zählen die Einnahmen der Kategorie „Kapitalerträge“.
  /// [kapitalJePerson] hat die Schlüssel [steuerPerson1] und [steuerPerson2];
  /// wer dort fehlt, behält seine eigenen Beträge.
  ///
  /// Wirft [JahrSchonFestgehalten], wenn für [steuerjahr] schon Angaben
  /// festgehalten sind: Die neuen Einstellungen wirkten dort nicht. Nennt
  /// [festhalten] dieses Jahr selbst, ist ein Betrag nicht endlich oder eine
  /// Person unbekannt, gibt es einen [ArgumentError]. In beiden Fällen ist
  /// nichts geschrieben.
  Future<void> speichereHaushaltAbJetzt({
    required int steuerjahr,
    required Steuerform? form,
    required int kinder,
    required double? kapitalertraege,
    required double kapitalertragsteuer,
    Map<String, Kapitalbetraege>? kapitalJePerson,
    Map<int, Festhalteauftrag> festhalten = const {},
    required DateTime am,
  }) async {
    if (festhalten.containsKey(steuerjahr)) {
      throw ArgumentError.value(steuerjahr, 'festhalten', 'für dieses Jahr soll das Neue gelten');
    }
    final kapital = _kapital(steuerjahr, kapitalertraege, kapitalertragsteuer, kapitalJePerson);
    await _db.transaction(() async {
      if (await _haushaltszeile(_db, steuerjahr) != null) throw JahrSchonFestgehalten(steuerjahr);
      for (final MapEntry(key: jahr, value: auftrag) in festhalten.entries) {
        await halteAngabenFestIn(_db, steuerjahr: jahr, auftrag: auftrag, am: am);
      }
      if (form != null) {
        final zusammen = form == Steuerform.zusammen;
        await _db.setzeEinstellung(
          Einstellung.zusammenveranlagung,
          zusammen ? zusammenveranlagungJa : zusammenveranlagungNein,
        );
        await _db.setzeEinstellung(Einstellung.haushaltsform, zusammen ? '' : form.text);
      }
      await _db.setzeEinstellung(Einstellung.anzahlKinder, '$kinder');
      await _schreibeKapital(kapital);
    });
  }

  /// Speichert [angaben] und Kapitalbeträge nur für [steuerjahr]; die
  /// Einstellungen bleiben, wie sie sind. Sind für das Jahr schon Angaben
  /// festgehalten, ändern sich nur ihre Werte – Herkunft und Tag bleiben.
  /// [kapitalertraege] und [kapitalJePerson] wie bei [speichereHaushaltAbJetzt].
  ///
  /// Wirft [FormGesperrt], wenn das Jahr schon eine Erklärung mit einem Stand
  /// hat ([formGesperrt]) und sich die Form ändern soll. Verglichen wird mit
  /// der festgehaltenen Form, ohne sie mit [bisherigeForm]. Nicht endliche
  /// Beträge und unbekannte Personen ergeben einen [ArgumentError].
  Future<void> speichereHaushaltNurFuer({
    required int steuerjahr,
    required Jahresangaben angaben,
    required double? kapitalertraege,
    required double kapitalertragsteuer,
    Map<String, Kapitalbetraege>? kapitalJePerson,
    required bool formGesperrt,
    required Steuerform bisherigeForm,
    required DateTime am,
  }) async {
    final kapital = _kapital(steuerjahr, kapitalertraege, kapitalertragsteuer, kapitalJePerson);
    await _db.transaction(() async {
      final zeile = await _haushaltszeile(_db, steuerjahr);
      final geltend = Steuerform.vonText(zeile?.form) ?? bisherigeForm;
      if (formGesperrt && angaben.form != geltend) throw FormGesperrt(steuerjahr);
      if (zeile == null) {
        await halteAngabenFestIn(
          _db,
          steuerjahr: steuerjahr,
          auftrag: (angaben: angaben, herkunft: herkunftBewusst),
          am: am,
        );
      } else {
        await (_db.update(_db.steuerhaushalte)..where((h) => h.steuerjahr.equals(steuerjahr)))
            .write(_haushaltswerte(angaben));
      }
      await _schreibeKapital(kapital);
    });
  }

  /// Löst die festgehaltenen Angaben eines Jahres: Es folgt wieder den
  /// Einstellungen und Personen. Die Kapitalbeträge des Jahres bleiben.
  ///
  /// Wirft [AngabenGebunden] und löscht nichts, wenn die Angaben zu einer
  /// Erklärung gehören ([angabenGebundenIn]). Geprüft wird im selben Zug: Eine
  /// Abgabe kann noch nach jeder Prüfung davor eintreffen.
  Future<void> loeseAngaben(int steuerjahr) => _db.transaction(() async {
        if (await angabenGebundenIn(_db, steuerjahr)) throw AngabenGebunden(steuerjahr);
        await (_db.delete(_db.steuerhaushalte)..where((h) => h.steuerjahr.equals(steuerjahr)))
            .go();
      });

  /// Prüft die Kapitalbeträge eines Jahres und macht daraus die Zeilen für
  /// Haushalt und Personen – vor dem ersten Schreiben.
  static _Kapitalzeilen _kapital(
    int steuerjahr,
    double? ertraege,
    double steuer,
    Map<String, Kapitalbetraege>? jePerson,
  ) =>
      (
        haushalt: SteuerjahreCompanion(
          steuerjahr: Value(steuerjahr),
          kapitalertraege: Value(_centOderLeer(ertraege, 'kapitalertraege')),
          kapitalertragsteuer: Value(centbetrag(steuer, 'kapitalertragsteuer')),
        ),
        personen: [
          for (final MapEntry(key: person, value: k) in (jePerson ?? const {}).entries)
            SteuerpersonenCompanion(
              steuerjahr: Value(steuerjahr),
              person: Value(_gepruefterPersonentext(person)),
              kapitalertraege: Value(_centOderLeer(k.ertraege, 'kapitalJePerson')),
              kapitalertragsteuer: Value(_centOderLeer(k.steuer, 'kapitalJePerson')),
            ),
        ],
      );

  Future<void> _schreibeKapital(_Kapitalzeilen kapital) async {
    await _db.into(_db.steuerjahre).insertOnConflictUpdate(kapital.haushalt);
    // Steuerklasse, Lohnersatz und die übrigen Angaben der Person kommen hier
    // nicht vor und behalten deshalb ihren Wert.
    for (final person in kapital.personen) {
      await _db.into(_db.steuerpersonen).insertOnConflictUpdate(person);
    }
  }

  /// Wählt das Jahr der Steuerschätzung; `null` folgt wieder dem Planjahr.
  Future<void> setzeSteuerjahr(int? jahr) =>
      _db.setzeEinstellung(Einstellung.steuerjahr, jahr == null ? '' : '$jahr');
}
