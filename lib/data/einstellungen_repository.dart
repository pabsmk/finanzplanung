import 'package:drift/drift.dart';

import '../domain/datenpruefung/datenpruefung.dart'
    show festeKategorienAusgaben, festeKategorienEinnahmen, stichworteOhneListeBeiEinnahmen;
import '../domain/parameter/parameterlieferung.dart';
import 'buchungen_repository.dart';
import 'db/datenbank.dart';
import 'seed/parameter_seed.dart';
import 'seed/parameterlieferungen.dart';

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

  Future<void> speicherePerson(int id, PersonenCompanion daten) =>
      (_db.update(_db.personen)..where((p) => p.id.equals(id))).write(daten);

  Future<bool> _enthaelt(String liste, String wert) async {
    final treffer = await (_db.select(_db.listenwerte)
          ..where((l) => l.liste.equals(liste) & l.wert.equals(wert)))
        .get();
    return treffer.isNotEmpty;
  }

  /// Hängt [wert] an das Ende der Liste an.
  Future<void> listenwertAnlegen(String liste, String wert) async {
    assert(pflegbareListen.contains(liste));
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
  /// Datenprüfung ([stichworteOhneListeBeiEinnahmen]).
  static bool stichworteZaehlenZu(
    String liste,
    String kategorie, {
    required Iterable<String> einnahmen,
    required Iterable<String> ausgaben,
  }) {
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

  /// Benennt einen Listenwert um und zieht alles mit, was ihn trägt:
  /// Einnahmen, Ausgaben, Verträge, Budgets und Buchungen, die zur Liste
  /// zählen ([buchungZaehltZu]), dazu Stichwörter und die Handwahl offener
  /// Importzeilen. Wirft
  /// [ListenwertFest] bei einer festen Kategorie.
  Future<void> listenwertUmbenennen(String liste, String alt, String neu) async {
    assert(pflegbareListen.contains(liste));
    if (alt == neu) return;
    if (istFesteKategorie(liste, alt)) throw ListenwertFest(alt);
    if (await _enthaelt(liste, neu)) throw ListenwertVergeben(neu);
    await _db.transaction(() async {
      // Vor dem Umbenennen in der Liste: Wohin Stichwörter und Buchungen
      // gehören, hängt davon ab, welche Liste den alten Namen führt.
      await _traegerUmhaengen(liste, alt, neu);
      await (_db.update(_db.listenwerte)..where((l) => l.liste.equals(liste) & l.wert.equals(alt)))
          .write(ListenwerteCompanion(wert: Value(neu)));
      if (liste == Listen.kategorienAusgaben) {
        await (_db.delete(_db.budgets)..where((b) => b.kategorie.equals(neu))).go();
        await (_db.update(_db.budgets)..where((b) => b.kategorie.equals(alt)))
            .write(BudgetsCompanion(kategorie: Value(neu)));
      } else if (!_fuehrt(
        Listen.kategorienAusgaben,
        alt,
        einnahmen: const [],
        ausgaben: await _db.listenwerteVon(Listen.kategorienAusgaben),
      )) {
        // Das Budget zeigt auch Kategorien der Einnahmen, die Abbuchungen
        // tragen, und lässt dort ein Budget setzen. Es zieht mit wie die
        // Buchungen – sonst zeigte es danach ins Leere. Hat der neue Name
        // schon eines (eine gleichnamige Ausgaben-Kategorie), bleiben beide
        // stehen; „Daten prüfen“ meldet dann das alte.
        final budgetNeu =
            await (_db.select(_db.budgets)..where((b) => b.kategorie.equals(neu))).get();
        if (budgetNeu.isEmpty) {
          await (_db.update(_db.budgets)..where((b) => b.kategorie.equals(alt)))
              .write(BudgetsCompanion(kategorie: Value(neu)));
        }
      }
    });
  }

  /// Entfernt einen Wert aus der Liste. Einnahmen, Ausgaben, Verträge und
  /// Buchungen, die ihn noch tragen, behalten ihn; er lässt sich dann nur
  /// nicht mehr neu auswählen.
  ///
  /// Mit [ersatz] – einer anderen Kategorie derselben Liste – bekommen
  /// Stichwörter und die Handwahl offener Importzeilen diese Kategorie; sonst
  /// buchte der Kontoimport weiter unter dem gelöschten Namen.
  ///
  /// Wirft [ListenwertFest] bei einer festen Kategorie.
  Future<void> listenwertLoeschen(String liste, String wert, {String? ersatz}) async {
    assert(pflegbareListen.contains(liste));
    if (istFesteKategorie(liste, wert)) throw ListenwertFest(wert);
    await _db.transaction(() async {
      if (ersatz != null) {
        if (ersatz == wert || !await _enthaelt(liste, ersatz)) {
          throw ArgumentError.value(ersatz, 'ersatz', 'keine andere Kategorie dieser Liste');
        }
        await _kontoimportUmhaengen(liste, wert, ersatz);
      }
      await (_db.delete(_db.listenwerte)
            ..where((l) => l.liste.equals(liste) & l.wert.equals(wert)))
          .go();
      // Ohne die Kategorie hat auch ihr Budget keinen Platz mehr. Bei den
      // Einnahmen gehört es nur dann zu ihr, wenn die Ausgaben den Namen nicht
      // führen – sonst ist es das Budget der Ausgaben-Kategorie.
      if (liste == Listen.kategorienAusgaben ||
          !_fuehrt(
            Listen.kategorienAusgaben,
            wert,
            einnahmen: const [],
            ausgaben: await _db.listenwerteVon(Listen.kategorienAusgaben),
          )) {
        await (_db.delete(_db.budgets)..where((b) => b.kategorie.equals(wert))).go();
      }
    });
  }

  /// Gibt allem, was die Kategorie [alt] trägt, die Kategorie [neu] derselben
  /// Liste – auch Stichwörtern und der Handwahl offener Importzeilen. Gedacht
  /// für eine Kategorie, die nicht mehr in der Liste steht; steht [alt] noch
  /// darin, wird der Wert entfernt. Das Budget von [alt] zieht um, wenn [neu]
  /// keines hat, sonst entfällt es – außer die Einnahmenliste führt [alt]:
  /// Dann gehört das Budget zu dieser Zeile der Einnahmen und bleibt stehen.
  ///
  /// Wirft [ListenwertFest], wenn [alt] eine feste Kategorie ist, die in der
  /// Liste steht – fehlt sie dort, lassen sich ihre Einträge umhängen.
  Future<void> kategorieErsetzen(String liste, String alt, String neu) async {
    assert(pflegbareListen.contains(liste));
    await _db.transaction(() async {
      if (neu == alt || !await _enthaelt(liste, neu)) {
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
        final budgetNeu =
            await (_db.select(_db.budgets)..where((b) => b.kategorie.equals(neu))).get();
        if (budgetNeu.isEmpty) {
          await (_db.update(_db.budgets)..where((b) => b.kategorie.equals(alt)))
              .write(BudgetsCompanion(kategorie: Value(neu)));
        } else {
          await (_db.delete(_db.budgets)..where((b) => b.kategorie.equals(alt))).go();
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
    final buchungstypen = [
      for (final (typ, einnahme) in const [
        (buchungstypEinnahme, true),
        (buchungstypAusgabe, false),
      ])
        if (buchungZaehltZu(
          liste,
          einnahme: einnahme,
          kategorie: alt,
          einnahmen: einnahmen,
          ausgaben: ausgaben,
        ))
          typ,
    ];
    await (_db.update(_db.buchungen)
          ..where((b) => b.kategorie.equals(alt) & b.typ.isIn(buchungstypen)))
        .write(BuchungenCompanion(kategorie: Value(neu)));
    await _kontoimportUmhaengen(liste, alt, neu);
  }

  /// Der Kontoimport führt Kategorien als Text: Stichwörter und die Handwahl
  /// offener Importzeilen bekommen statt [alt] die Kategorie [neu]. Aufrufen,
  /// solange die Listen noch so stehen wie vor der Änderung.
  Future<void> _kontoimportUmhaengen(String liste, String alt, String neu) async {
    final einnahmen = liste == Listen.kategorienEinnahmen;
    // Eine leere Handwahl heißt „über die Stichwörter“ – das ist keine
    // Kategorie, die sich ersetzen ließe.
    if (alt.isNotEmpty) {
      // Eine Importzeile kennt nur ihren Betrag: über 0 ist sie eine Einnahme.
      await (_db.update(_db.importzeilen)
            ..where((i) =>
                i.kategorieManuell.equals(alt) &
                (einnahmen ? i.betrag.isBiggerThanValue(0) : i.betrag.isSmallerOrEqualValue(0))))
          .write(ImportzeilenCompanion(kategorieManuell: Value(neu)));
    }
    final zaehlenZu = stichworteZaehlenZu(
      liste,
      alt,
      einnahmen: await _db.listenwerteVon(Listen.kategorienEinnahmen),
      ausgaben: await _db.listenwerteVon(Listen.kategorienAusgaben),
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
  Future<int?> offeneParameteruebersicht() async {
    final eingespielt = _marke(await _db.einstellung(Einstellung.parameterLieferung));
    final gemeldet = _marke(await _db.einstellung(Einstellung.parameterLieferungGemeldet));
    int? jahr;
    for (final l in _lieferungen) {
      if (l.nummer <= gemeldet || l.nummer > eingespielt) continue;
      for (final j in l.jahre.keys) {
        if (jahr == null || j > jahr) jahr = j;
      }
    }
    return jahr;
  }

  /// Eine Marke als Zahl; leer oder nicht zu lesen gilt sie als 1.
  static int _marke(String text) => int.tryParse(text.trim()) ?? 1;
}
