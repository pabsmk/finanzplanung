import 'package:drift/drift.dart';

import '../domain/datenpruefung/datenpruefung.dart'
    show festeKategorienAusgaben, festeKategorienEinnahmen, stichworteOhneListeBeiEinnahmen;
import '../domain/parameter/parameterlieferung.dart';
import '../domain/steuer/jahresangaben.dart' show Festhalteauftrag;
import 'buchungen_repository.dart';
import 'db/datenbank.dart';
import 'seed/parameter_seed.dart';
import 'seed/parameterlieferungen.dart';
import 'steuer_repository.dart' show halteAngabenFestIn;

/// Eine Auswahlliste enthält den Wert schon.
class ListenwertVergeben implements Exception {
  const ListenwertVergeben(this.wert);

  final String wert;

  @override
  String toString() => 'Der Wert „$wert“ steht schon in der Liste.';
}

/// Eine feste Kategorie soll umbenannt oder gelöscht werden. An ihrem Namen
/// hängt die Rechenlogik – ohne ihn fänden Auswertungen still nichts mehr.
class ListenwertFest implements Exception {
  const ListenwertFest(this.wert);

  final String wert;

  @override
  String toString() => 'Die Kategorie „$wert“ ist fest und lässt sich nicht ändern.';
}

/// Der Name „Umbuchung“ ist für Umbuchungen zwischen eigenen Konten fest
/// vergeben und lässt sich nicht neu anlegen oder als neuer Name wählen.
class ListenwertReserviert implements Exception {
  const ListenwertReserviert(this.wert);
  final String wert;
  @override
  String toString() => 'Der Name „$wert“ ist fest vergeben.';
}

/// Der früheste Stand eines Steuer- oder Sozialparameters soll gelöscht
/// werden. Ohne ihn hätten die Jahre davor keinen eigenen Wert mehr.
class ParameterstandFest implements Exception {
  const ParameterstandFest(this.schluessel, this.gueltigAbJahr);

  final String schluessel;
  final int gueltigAbJahr;

  @override
  String toString() =>
      'Der Stand $gueltigAbJahr ist der früheste von $schluessel und lässt sich nicht löschen.';
}

/// Ändern der Vorgaben, Personen, Auswahllisten und Steuerparameter.
class EinstellungenRepository {
  EinstellungenRepository(this._db, {List<Parameterlieferung>? lieferungen})
      : _lieferungen = lieferungen ?? parameterlieferungen;

  final AppDatenbank _db;
  final List<Parameterlieferung> _lieferungen;

  /// Listen, die sich in den Einstellungen pflegen lassen. Die übrigen Listen
  /// sind fest, weil die Rechenlogik an ihren Werten hängt.
  static const pflegbareListen = {Listen.kategorienEinnahmen, Listen.kategorienAusgaben};

  /// Ob [wert] in der Kategorienliste [liste] fest ist: Szenarien, Zuschüsse,
  /// Steuer und Versicherungscheck erkennen die Kategorie am Namen. In der
  /// anderen Liste ist derselbe Name eine Kategorie wie jede andere.
  static bool istFesteKategorie(String liste, String wert) => switch (liste) {
        Listen.kategorienEinnahmen => festeKategorienEinnahmen.contains(wert),
        Listen.kategorienAusgaben => festeKategorienAusgaben.contains(wert),
        _ => false,
      };

  Future<void> setze(Einstellung einstellung, String wert) =>
      _db.setzeEinstellung(einstellung, wert);

  /// Schreibt mehrere Einstellungen in einem Zug: alle oder keine. Für Werte,
  /// die nur zusammen stimmen – etwa die eines Dialogs.
  Future<void> setzeMehrere(Map<Einstellung, String> werte) => _db.transaction(() async {
        for (final MapEntry(key: einstellung, value: wert) in werte.entries) {
          await _db.setzeEinstellung(einstellung, wert);
        }
      });

  /// Ändert eine Person. Status und Kirchensteuer wirken auf alle Steuerjahre
  /// ohne festgehaltene Angaben; die Jahre in [festhalten] behalten zuvor im
  /// selben Zug ihre dort genannten Angaben, mit [am] als Tag. Fehlt er dann,
  /// gibt es einen [ArgumentError]. Name, Geburtsdatum und die Angabe zu
  /// Kindern gelten für alle Jahre und werden nie festgehalten.
  Future<void> speicherePerson(
    int id,
    PersonenCompanion daten, {
    Map<int, Festhalteauftrag> festhalten = const {},
    DateTime? am,
  }) async {
    if (festhalten.isNotEmpty && am == null) throw ArgumentError.notNull('am');
    await _db.transaction(() async {
      for (final MapEntry(key: jahr, value: auftrag) in festhalten.entries) {
        await halteAngabenFestIn(_db, steuerjahr: jahr, auftrag: auftrag, am: am!);
      }
      await (_db.update(_db.personen)..where((p) => p.id.equals(id))).write(daten);
    });
  }

  Future<bool> _enthaelt(String liste, String wert) async {
    final treffer = await (_db.select(_db.listenwerte)
          ..where((l) => l.liste.equals(liste) & l.wert.equals(wert)))
        .get();
    return treffer.isNotEmpty;
  }

  /// Hängt [wert] an das Ende der Liste an. Wirft [ListenwertReserviert] bei
  /// „Umbuchung“.
  Future<void> listenwertAnlegen(String liste, String wert) async {
    assert(pflegbareListen.contains(liste));
    if (wert == buchungskategorieUmbuchung) throw ListenwertReserviert(wert);
    if (!await _db.listenwertAnhaengen(liste, wert)) throw ListenwertVergeben(wert);
  }

  /// Ob die Kategorienliste [liste] den Namen [kategorie] führt. Bei den
  /// Ausgaben zählt die feste Zusatzkategorie „Kreditraten“ mit, die in
  /// keiner Liste steht.
  static bool _fuehrt(
    String liste,
    String kategorie, {
    required Iterable<String> einnahmen,
    required Iterable<String> ausgaben,
  }) =>
      liste == Listen.kategorienEinnahmen
          ? einnahmen.contains(kategorie)
          : kategorie == buchungskategorieKreditraten || ausgaben.contains(kategorie);

  /// Ob Stichwörter mit [kategorie] zur Kategorienliste [liste] zählen. Ein
  /// Stichwort kennt keinen Typ; führen beide Listen den Namen (ab Werk
  /// „Sonstiges“), zählt es zu den Ausgaben – nur dort wirkt die Kategorie
  /// auf das Budget. Führt nur eine Liste den Namen, zählt es zu ihr; führt
  /// ihn keine, zu genau einer – nach derselben Regel wie in der
  /// Datenprüfung ([stichworteOhneListeBeiEinnahmen]). Am Stichwort meint
  /// „Umbuchung“ immer die Umbuchung – zu keiner der beiden Listen.
  static bool stichworteZaehlenZu(
    String liste,
    String kategorie, {
    required Iterable<String> einnahmen,
    required Iterable<String> ausgaben,
  }) {
    if (kategorie == buchungskategorieUmbuchung) return false;
    bool fuehrt(String l) => _fuehrt(l, kategorie, einnahmen: einnahmen, ausgaben: ausgaben);
    final zuEinnahmen = !fuehrt(Listen.kategorienAusgaben) &&
        (fuehrt(Listen.kategorienEinnahmen) || stichworteOhneListeBeiEinnahmen(kategorie));
    return (liste == Listen.kategorienEinnahmen) == zuEinnahmen;
  }

  /// Ob eine Buchung des Haushaltsbuchs ([einnahme] je nach Typ) mit
  /// [kategorie] zur Kategorienliste [liste] zählt. Sie gehört zur Liste ihres
  /// Typs – außer diese führt den Namen nicht, wohl aber die andere: Eine
  /// Erstattung bucht der Kontoimport als Einnahme unter einer Kategorie der
  /// Ausgaben, und die gibt es ja.
  static bool buchungZaehltZu(
    String liste, {
    required bool einnahme,
    required String kategorie,
    required Iterable<String> einnahmen,
    required Iterable<String> ausgaben,
  }) {
    bool fuehrt(String l) => _fuehrt(l, kategorie, einnahmen: einnahmen, ausgaben: ausgaben);
    final eigene = einnahme ? Listen.kategorienEinnahmen : Listen.kategorienAusgaben;
    final andere = einnahme ? Listen.kategorienAusgaben : Listen.kategorienEinnahmen;
    final zurAnderen = !fuehrt(eigene) && fuehrt(andere);
    return (liste == eigene) != zurAnderen;
  }

  /// Ob eine offene Importzeile mit Handwahl [kategorie] und [betrag] zur
  /// Kategorienliste [liste] zählt. Eine Abbuchung zählt zu den Ausgaben. Ein
  /// Eingang zählt zu den Ausgaben, wenn nur die Ausgaben den Namen führen –
  /// er wird beim Übernehmen eine Erstattung; sonst zu den Einnahmen, auch mit
  /// „Kreditraten“.
  static bool importzeileZaehltZu(
    String liste, {
    required double betrag,
    required String kategorie,
    required Iterable<String> einnahmen,
    required Iterable<String> ausgaben,
  }) {
    if (kategorie.isEmpty || kategorie == buchungskategorieUmbuchung) return false;
    final zuAusgaben = betrag <= 0 ||
        (kategorie != buchungskategorieKreditraten &&
            !einnahmen.contains(kategorie) &&
            ausgaben.contains(kategorie));
    return (liste == Listen.kategorienAusgaben) == zuAusgaben;
  }

  /// Ob [kategorie] ein Budget hat: eine Zeile in `budgets` oder mindestens
  /// eine Budgetänderung.
  Future<bool> _hatBudget(String kategorie) async {
    final budget =
        await (_db.select(_db.budgets)..where((b) => b.kategorie.equals(kategorie))).get();
    if (budget.isNotEmpty) return true;
    final aenderungen =
        await (_db.select(_db.budgetstaende)..where((s) => s.kategorie.equals(kategorie))).get();
    return aenderungen.isNotEmpty;
  }

  /// Ob Budget und Budgetänderungen von [wert] zur Kategorie der Liste [liste]
  /// gehören. Bei den Einnahmen nur, wenn die Ausgaben den Namen nicht führen –
  /// sonst sind es die der Ausgaben-Kategorie.
  Future<bool> _budgetGehoertZu(String liste, String wert) async =>
      liste == Listen.kategorienAusgaben ||
      !_fuehrt(
        Listen.kategorienAusgaben,
        wert,
        einnahmen: const [],
        ausgaben: await _db.listenwerteVon(Listen.kategorienAusgaben),
      );

  /// Was das Löschen von [wert] aus der Liste [liste] am Budget mitnimmt: ob
  /// es ein Budget gibt und wie viele Budgetänderungen.
  Future<({bool budget, int budgetaenderungen})> budgetBeimLoeschen(
    String liste,
    String wert,
  ) async {
    if (!await _budgetGehoertZu(liste, wert)) return (budget: false, budgetaenderungen: 0);
    final budget = await (_db.select(_db.budgets)..where((b) => b.kategorie.equals(wert))).get();
    final aenderungen =
        await (_db.select(_db.budgetstaende)..where((s) => s.kategorie.equals(wert))).get();
    return (budget: budget.isNotEmpty, budgetaenderungen: aenderungen.length);
  }

  /// Gibt Budget und Budgetänderungen von [alt] der Kategorie [neu].
  Future<void> _budgetUmziehen(String alt, String neu) async {
    await (_db.update(_db.budgets)..where((b) => b.kategorie.equals(alt)))
        .write(BudgetsCompanion(kategorie: Value(neu)));
    await (_db.update(_db.budgetstaende)..where((s) => s.kategorie.equals(alt)))
        .write(BudgetstaendeCompanion(kategorie: Value(neu)));
  }

  /// Löscht Budget und Budgetänderungen von [kategorie].
  Future<void> _budgetLoeschen(String kategorie) async {
    await (_db.delete(_db.budgets)..where((b) => b.kategorie.equals(kategorie))).go();
    await (_db.delete(_db.budgetstaende)..where((s) => s.kategorie.equals(kategorie))).go();
  }

  /// Benennt einen Listenwert um und zieht alles mit, was ihn trägt:
  /// Einnahmen, Ausgaben, Verträge, Budgets samt Budgetänderungen und
  /// Buchungen, die zur Liste zählen ([buchungZaehltZu]), dazu Stichwörter und
  /// die Handwahl offener Importzeilen. Wirft [ListenwertFest] bei einer
  /// festen Kategorie und [ListenwertReserviert] beim neuen Namen „Umbuchung“.
  Future<void> listenwertUmbenennen(String liste, String alt, String neu) async {
    assert(pflegbareListen.contains(liste));
    if (alt == neu) return;
    if (istFesteKategorie(liste, alt)) throw ListenwertFest(alt);
    if (neu == buchungskategorieUmbuchung) throw ListenwertReserviert(neu);
    if (await _enthaelt(liste, neu)) throw ListenwertVergeben(neu);
    await _db.transaction(() async {
      // Vor dem Umbenennen in der Liste: Wohin Stichwörter und Buchungen
      // gehören, hängt davon ab, welche Liste den alten Namen führt.
      await _traegerUmhaengen(liste, alt, neu);
      await (_db.update(_db.listenwerte)..where((l) => l.liste.equals(liste) & l.wert.equals(alt)))
          .write(ListenwerteCompanion(wert: Value(neu)));
      if (liste == Listen.kategorienAusgaben) {
        // Budget und Budgetänderungen von [alt] kommen vollständig unter [neu].
        await _budgetLoeschen(neu);
        await _budgetUmziehen(alt, neu);
      } else if (!_fuehrt(
        Listen.kategorienAusgaben,
        alt,
        einnahmen: const [],
        ausgaben: await _db.listenwerteVon(Listen.kategorienAusgaben),
      )) {
        // Das Budget zeigt auch Kategorien der Einnahmen, die Abbuchungen
        // tragen, und lässt dort ein Budget setzen. Es zieht samt seinen
        // Budgetänderungen mit wie die Buchungen – sonst zeigte es danach ins
        // Leere. Hat der neue Name schon eines (eine gleichnamige
        // Ausgaben-Kategorie), bleiben beide stehen; „Daten prüfen“ meldet dann
        // das alte.
        if (!await _hatBudget(neu)) await _budgetUmziehen(alt, neu);
      }
    });
  }

  /// Entfernt einen Wert aus der Liste. Einnahmen, Ausgaben, Verträge und
  /// Buchungen, die ihn noch tragen, behalten ihn; er lässt sich dann nur
  /// nicht mehr neu auswählen.
  ///
  /// Mit [ersatz] – einer anderen Kategorie derselben Liste, nie „Umbuchung“ –
  /// bekommen Stichwörter und die Handwahl offener Importzeilen diese
  /// Kategorie; sonst buchte der Kontoimport weiter unter dem gelöschten
  /// Namen. Budget und Budgetänderungen gehen nicht auf ihn über.
  ///
  /// Wirft [ListenwertFest] bei einer festen Kategorie.
  Future<void> listenwertLoeschen(String liste, String wert, {String? ersatz}) async {
    assert(pflegbareListen.contains(liste));
    if (istFesteKategorie(liste, wert)) throw ListenwertFest(wert);
    await _db.transaction(() async {
      if (ersatz != null) {
        if (ersatz == wert ||
            ersatz == buchungskategorieUmbuchung ||
            !await _enthaelt(liste, ersatz)) {
          throw ArgumentError.value(ersatz, 'ersatz', 'keine andere Kategorie dieser Liste');
        }
        await _kontoimportUmhaengen(liste, wert, ersatz);
      }
      await (_db.delete(_db.listenwerte)
            ..where((l) => l.liste.equals(liste) & l.wert.equals(wert)))
          .go();
      // Ohne die Kategorie haben auch ihr Budget und seine Budgetänderungen
      // keinen Platz mehr.
      if (await _budgetGehoertZu(liste, wert)) await _budgetLoeschen(wert);
    });
  }

  /// Gibt allem, was die Kategorie [alt] trägt, die Kategorie [neu] derselben
  /// Liste – auch Stichwörtern und der Handwahl offener Importzeilen. Gedacht
  /// für eine Kategorie, die nicht mehr in der Liste steht; steht [alt] noch
  /// darin, wird der Wert entfernt. Budget und Budgetänderungen von [alt]
  /// ziehen um, wenn [neu] weder Budget noch Budgetänderung hat, sonst
  /// entfallen sie – außer die Einnahmenliste führt [alt]: Dann gehören sie zu
  /// dieser Zeile der Einnahmen und bleiben stehen. „Umbuchung“ ist nie [neu].
  ///
  /// Wirft [ListenwertFest], wenn [alt] eine feste Kategorie ist, die in der
  /// Liste steht – fehlt sie dort, lassen sich ihre Einträge umhängen.
  Future<void> kategorieErsetzen(String liste, String alt, String neu) async {
    assert(pflegbareListen.contains(liste));
    await _db.transaction(() async {
      if (neu == alt || neu == buchungskategorieUmbuchung || !await _enthaelt(liste, neu)) {
        throw ArgumentError.value(neu, 'neu', 'keine andere Kategorie dieser Liste');
      }
      // Sonst verschwände eine feste Kategorie auf diesem Weg doch aus der Liste.
      if (istFesteKategorie(liste, alt) && await _enthaelt(liste, alt)) throw ListenwertFest(alt);
      await _traegerUmhaengen(liste, alt, neu);
      if (liste == Listen.kategorienAusgaben &&
          !_fuehrt(
            Listen.kategorienEinnahmen,
            alt,
            einnahmen: await _db.listenwerteVon(Listen.kategorienEinnahmen),
            ausgaben: const [],
          )) {
        if (await _hatBudget(neu)) {
          await _budgetLoeschen(alt);
        } else {
          await _budgetUmziehen(alt, neu);
        }
      }
      await (_db.delete(_db.listenwerte)..where((l) => l.liste.equals(liste) & l.wert.equals(alt)))
          .go();
    });
  }

  /// Schreibt [neu] überall hin, wo die Kategorie [alt] der Liste [liste]
  /// steht – außer in die Liste selbst und ins Budget, mit denen Umbenennen
  /// und Ersetzen verschieden umgehen.
  Future<void> _traegerUmhaengen(String liste, String alt, String neu) async {
    if (liste == Listen.kategorienEinnahmen) {
      await (_db.update(_db.einnahmen)..where((e) => e.kategorie.equals(alt)))
          .write(EinnahmenCompanion(kategorie: Value(neu)));
    } else {
      await (_db.update(_db.ausgaben)..where((a) => a.kategorie.equals(alt)))
          .write(AusgabenCompanion(kategorie: Value(neu)));
      await (_db.update(_db.vertraege)..where((v) => v.kategorie.equals(alt)))
          .write(VertraegeCompanion(kategorie: Value(neu)));
    }
    final einnahmen = await _db.listenwerteVon(Listen.kategorienEinnahmen);
    final ausgaben = await _db.listenwerteVon(Listen.kategorienAusgaben);
    bool zaehltZu({required bool einnahme}) => buchungZaehltZu(
          liste,
          einnahme: einnahme,
          kategorie: alt,
          einnahmen: einnahmen,
          ausgaben: ausgaben,
        );
    final zuEinnahme = zaehltZu(einnahme: true);
    final zuAusgabe = zaehltZu(einnahme: false);
    // SQL kann die Wirkung eines Typs nicht erfragen; die Mengen entsprechen
    // ihr: „Einnahme“ auf der einen Seite, Ausgabe, Erstattung und unbekannte
    // Typen auf der anderen. Umbuchungen behalten ihre Kategorie immer.
    if (zuEinnahme || zuAusgabe) {
      await (_db.update(_db.buchungen)
            ..where((b) =>
                b.kategorie.equals(alt) &
                [
                  if (zuEinnahme) b.typ.equals(buchungstypEinnahme),
                  if (zuAusgabe)
                    b.typ.isNotIn(const [
                      buchungstypEinnahme,
                      buchungstypUmbuchungAbgang,
                      buchungstypUmbuchungZugang,
                    ]),
                ].reduce((x, y) => x | y)))
          .write(BuchungenCompanion(kategorie: Value(neu)));
      // Die Kategorie vor dem Umstellen zur Umbuchung zieht mit um, damit die
      // Rücknahme sie wiederfindet; es gilt dieselbe Mengenregel, nur auf den
      // Typ vor dem Umstellen. Kategorie und Typ der Umbuchung bleiben.
      await (_db.update(_db.buchungen)
            ..where((b) =>
                b.vorherKategorie.equals(alt) &
                [
                  if (zuEinnahme) b.vorherTyp.equals(buchungstypEinnahme),
                  if (zuAusgabe)
                    b.vorherTyp.isNotIn(const [
                      buchungstypEinnahme,
                      buchungstypUmbuchungAbgang,
                      buchungstypUmbuchungZugang,
                    ]),
                ].reduce((x, y) => x | y)))
          .write(BuchungenCompanion(vorherKategorie: Value(neu)));
    }
    await _kontoimportUmhaengen(liste, alt, neu);
  }

  /// Der Kontoimport führt Kategorien als Text: Stichwörter und die Handwahl
  /// offener Importzeilen bekommen statt [alt] die Kategorie [neu]. Aufrufen,
  /// solange die Listen noch so stehen wie vor der Änderung.
  Future<void> _kontoimportUmhaengen(String liste, String alt, String neu) async {
    // Im Kontoimport meint „Umbuchung“ immer die Umbuchung, nie die
    // Kategorie des Nutzers.
    if (alt == buchungskategorieUmbuchung) return;
    final einnahmen = await _db.listenwerteVon(Listen.kategorienEinnahmen);
    final ausgaben = await _db.listenwerteVon(Listen.kategorienAusgaben);
    // Eine leere Handwahl heißt „über die Stichwörter“ – das ist keine
    // Kategorie, die sich ersetzen ließe.
    if (alt.isNotEmpty) {
      bool zaehltZu(double betrag) => importzeileZaehltZu(
            liste,
            betrag: betrag,
            kategorie: alt,
            einnahmen: einnahmen,
            ausgaben: ausgaben,
          );
      final abbuchung = zaehltZu(-1);
      final eingang = zaehltZu(1);
      if (abbuchung || eingang) {
        await (_db.update(_db.importzeilen)
              ..where((i) =>
                  i.kategorieManuell.equals(alt) &
                  [
                    if (abbuchung) i.betrag.isSmallerOrEqualValue(0),
                    if (eingang) i.betrag.isBiggerThanValue(0),
                  ].reduce((x, y) => x | y)))
            .write(ImportzeilenCompanion(kategorieManuell: Value(neu)));
      }
    }
    final zaehlenZu = stichworteZaehlenZu(
      liste,
      alt,
      einnahmen: einnahmen,
      ausgaben: ausgaben,
    );
    if (zaehlenZu) {
      await (_db.update(_db.stichworte)..where((s) => s.kategorie.equals(alt)))
          .write(StichworteCompanion(kategorie: Value(neu)));
    }
  }

  /// Alle Stände aller Steuer- und Sozialparameter.
  Stream<List<ParameterwertZeile>> beobachteParameter() => (_db.select(_db.parameterwerte)
        ..orderBy([
          (p) => OrderingTerm(expression: p.bezeichnung),
          (p) => OrderingTerm(expression: p.gueltigAbJahr),
        ]))
      .watch();

  /// Legt für [schluessel] einen Stand ab [gueltigAbJahr] an oder ändert den
  /// vorhandenen. Ein neuer Stand bekommt die Bezeichnung aus dem Katalog und
  /// den Hinweis des gelieferten Werts für sein Jahr – gibt es keinen, den des
  /// nächstälteren Stands. [auchFuer]: dieselbe Zahl auch in die vorhandenen
  /// Stände dieser Jahre; Jahre ohne Stand bleiben ohne.
  Future<void> speichereParameter({
    required String schluessel,
    required int gueltigAbJahr,
    required double wert,
    Set<int> auchFuer = const {},
  }) =>
      _db.transaction(() async {
        final staende = await (_db.select(_db.parameterwerte)
              ..where((p) => p.schluessel.equals(schluessel))
              ..orderBy([(p) => OrderingTerm(expression: p.gueltigAbJahr)]))
            .get();
        if (staende.isEmpty) {
          throw ArgumentError.value(schluessel, 'schluessel', 'unbekannter Parameter');
        }
        Future<void> setze(int jahr) => (_db.update(_db.parameterwerte)
              ..where((p) => p.schluessel.equals(schluessel) & p.gueltigAbJahr.equals(jahr)))
            .write(ParameterwerteCompanion(wert: Value(wert)));

        if (staende.any((s) => s.gueltigAbJahr == gueltigAbJahr)) {
          await setze(gueltigAbJahr);
        } else {
          final aelter = staende.where((s) => s.gueltigAbJahr < gueltigAbJahr).lastOrNull;
          final geliefert = gelieferterWert(schluessel, gueltigAbJahr, _lieferungen);
          await _db.into(_db.parameterwerte).insert(ParameterwerteCompanion.insert(
                schluessel: schluessel,
                gueltigAbJahr: gueltigAbJahr,
                wert: wert,
                bezeichnung: parameterkatalog[schluessel]?.bezeichnung ?? staende.first.bezeichnung,
                hinweis: Value(geliefert?.hinweis ?? (aelter ?? staende.first).hinweis),
              ));
        }
        for (final jahr in auchFuer) {
          if (jahr != gueltigAbJahr && staende.any((s) => s.gueltigAbJahr == jahr)) {
            await setze(jahr);
          }
        }
      });

  /// Entfernt den Stand ab [gueltigAbJahr]; davor gilt wieder der ältere.
  /// Wirft [ParameterstandFest] beim frühesten Stand – auch beim einzigen.
  Future<void> loescheParameter(String schluessel, int gueltigAbJahr) => _db.transaction(() async {
        final jahre = [
          for (final s in await (_db.select(_db.parameterwerte)
                ..where((p) => p.schluessel.equals(schluessel)))
              .get())
            s.gueltigAbJahr,
        ];
        if (jahre.isNotEmpty && jahre.reduce((a, b) => a < b ? a : b) == gueltigAbJahr) {
          throw ParameterstandFest(schluessel, gueltigAbJahr);
        }
        await (_db.delete(_db.parameterwerte)
              ..where(
                (p) => p.schluessel.equals(schluessel) & p.gueltigAbJahr.equals(gueltigAbJahr),
              ))
            .go();
      });

  /// Merkt, dass der Nutzer die Übersicht bis zur Lieferung [nummer] gesehen
  /// hat – nie auf eine kleinere Nummer zurück.
  Future<void> merkeParameterlieferungGemeldet(int nummer) => _db.transaction(() async {
        final bisher = _marke(await _db.einstellung(Einstellung.parameterLieferungGemeldet));
        if (nummer > bisher) {
          await _db.setzeEinstellung(Einstellung.parameterLieferungGemeldet, '$nummer');
        }
      });

  /// Das jüngste Jahr der Lieferungen, die eingespielt, aber noch nicht
  /// gemeldet sind – sonst `null`.
  Future<int?> offeneParameteruebersicht() async => _offenesJahr(await _marken());

  /// Das Jahr der noch nicht gemeldeten Lieferungen und was sie dort geändert
  /// haben – sonst `null`. Das Jahr ist dasselbe wie bei
  /// [offeneParameteruebersicht]; die Änderung vergleicht die Lieferungen bis
  /// zur gemeldeten mit denen bis zur eingespielten.
  Future<({int jahr, Lieferaenderung aenderung})?> offeneParametermeldung() async {
    final marken = await _marken();
    final jahr = _offenesJahr(marken);
    if (jahr == null) return null;
    return (
      jahr: jahr,
      aenderung: lieferaenderung(
        jahr: jahr,
        lieferungen: _lieferungen,
        gemeldet: marken.gemeldet,
        eingespielt: marken.eingespielt,
      ),
    );
  }

  /// Die Marken der eingespielten und der gemeldeten Lieferung.
  Future<({int eingespielt, int gemeldet})> _marken() async => (
        eingespielt: _marke(await _db.einstellung(Einstellung.parameterLieferung)),
        gemeldet: _marke(await _db.einstellung(Einstellung.parameterLieferungGemeldet)),
      );

  /// Das jüngste Jahr der Lieferungen über der gemeldeten bis einschließlich
  /// der eingespielten – sonst `null`.
  int? _offenesJahr(({int eingespielt, int gemeldet}) marken) {
    int? jahr;
    for (final l in offeneLieferungen(
      _lieferungen,
      gemeldet: marken.gemeldet,
      eingespielt: marken.eingespielt,
    )) {
      for (final j in l.jahre.keys) {
        if (jahr == null || j > jahr) jahr = j;
      }
    }
    return jahr;
  }

  /// Eine Marke als Zahl; leer oder nicht zu lesen gilt sie als 1.
  static int _marke(String text) => int.tryParse(text.trim()) ?? 1;
}
