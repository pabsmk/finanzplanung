import 'package:drift/drift.dart';

import '../domain/datenpruefung/datenpruefung.dart';
import '../domain/posten/zusammenfuehren.dart';
import '../domain/verlauf/verlauf.dart';
import 'buchungen_repository.dart';
import 'db/datenbank.dart';
import 'kredite_repository.dart';
import 'vertraege_repository.dart';
import 'zahlungsziel.dart';

/// Eine Tabelle, deren Zeilen an einem Haupteintrag hängen: [verweis] zeigt
/// auf [hauptId].
typedef _Unterzeilen = ({
  TableInfo<Table, Object?> tabelle,
  GeneratedColumn<int> id,
  GeneratedColumn<int> verweis,
  TableInfo<Table, Object?> haupttabelle,
  GeneratedColumn<int> hauptId,
});

/// Ob das Stichwort sich einen Vertrag oder Kredit merkt: [zuordnung] ist
/// weder `null` noch leer.
bool _gemerkt(String? zuordnung) => zuordnung != null && zuordnung.isNotEmpty;

/// Worauf die gemerkte Zuordnung zeigt – genau nach der Zahlungsart.
Stichwortbezug _stichwortbezug(String? zahlungsart) => switch (zahlungsart) {
      zahlungsartVertrag => Stichwortbezug.vertrag,
      zahlungsartKreditrate => Stichwortbezug.kredit,
      _ => Stichwortbezug.ohneArt,
    };

/// Ob ein Stichwort mit gemerkter Zuordnung ins Leere zeigt.
bool _zeigtInsLeere(StichwortZeile s, Set<String> vertraege, Set<String> kredite) =>
    _gemerkt(s.zuordnung) &&
    switch (_stichwortbezug(s.zahlungsart)) {
      Stichwortbezug.vertrag => !vertraege.contains(s.zuordnung),
      Stichwortbezug.kredit => !kredite.contains(s.zuordnung),
      Stichwortbezug.ohneArt => true,
    };

/// Die Prüfung ist nicht gelaufen, weil sich der Bestand gerade nicht lesen
/// ließ – etwa, weil die Datei gesperrt ist. Über den Zustand der Daten sagt
/// das nichts: Wer die Prüfung von selbst anstößt, zeigt dann nichts an und
/// merkt sie sich nicht als erledigt.
class DatenNichtLesbar implements Exception {
  const DatenNichtLesbar(this.meldung);

  /// Was beim Lesen schiefging, so wie es gemeldet wurde.
  final String meldung;

  @override
  String toString() => meldung;
}

/// „Daten prüfen“: liest aus der Datenbank, was [pruefeDaten] ansieht, und
/// behebt Befunde. Kategorien legt `EinstellungenRepository.listenwertAnlegen`
/// wieder an und ersetzt `EinstellungenRepository.kategorieErsetzen`.
class DatenpruefungRepository {
  DatenpruefungRepository(this._db);

  final AppDatenbank _db;

  /// Sucht nach Einträgen, die ins Leere zeigen. Meldet die Dateiprüfung von
  /// SQLite Schäden, steht die beschädigte Datei an erster Stelle – und ist
  /// der einzige Befund, wenn sich der Bestand danach nicht lesen lässt.
  ///
  /// Wirft [DatenNichtLesbar], wenn die Prüfung gar nicht laufen konnte:
  /// Eine Ausnahme beim Lesen heißt nicht, dass die Datei beschädigt ist –
  /// „beschädigt“ ist sie nur, wenn die Dateiprüfung Fehler meldet oder die
  /// Ausnahme selbst einen Schaden ([AppDatenbank.meldetSchaden]).
  Future<List<Befund>> pruefe() async {
    final List<String> dateifehler;
    try {
      dateifehler = await _db.dateifehler();
    } catch (fehler) {
      if (AppDatenbank.meldetSchaden(fehler)) return [befundDateiBeschaedigt(['$fehler'])];
      throw DatenNichtLesbar('$fehler');
    }
    final Datenbestand bestand;
    try {
      bestand = await _lade(dateifehler);
      // Auch Fehler ohne `Exception`: Steht in einer Spalte ein Wert der
      // falschen Art, scheitert schon das Lesen der Zeile.
    } catch (fehler) {
      if (dateifehler.isEmpty && !AppDatenbank.meldetSchaden(fehler)) {
        throw DatenNichtLesbar('$fehler');
      }
      return [
        // Scheitert schon das Öffnen, melden Prüfung und Lesen dasselbe.
        befundDateiBeschaedigt({...dateifehler, '$fehler'}.toList()),
      ];
    }
    return pruefeDaten(bestand);
  }

  /// Alles, was [pruefeDaten] ansieht.
  Future<Datenbestand> ladeBestand() async => _lade(await _db.dateifehler());

  /// Ob die Prüfung nach einem Update noch aussteht: Die Marke steht unter
  /// dem Schemastand dieser Version. Eine unlesbare Marke gilt als „noch nie“.
  Future<bool> faellig() async {
    final stand = int.tryParse((await _db.einstellung(Einstellung.datenGeprueftStand)).trim());
    return (stand ?? 0) < AppDatenbank.schema;
  }

  /// Merkt sich, dass die Prüfung für den Schemastand dieser Version gelaufen
  /// ist – mit oder ohne Befund. Bis zur nächsten Umstellung läuft sie dann
  /// nicht mehr von selbst.
  Future<void> merkeGeprueft() =>
      _db.setzeEinstellung(Einstellung.datenGeprueftStand, '${AppDatenbank.schema}');

  Future<Datenbestand> _lade(List<String> dateifehler) async {
    final vertraege = await _db.select(_db.vertraege).get();
    final nachTag = _db.select(_db.zahlungen)
      ..orderBy([
        (z) => OrderingTerm(expression: z.datum),
        (z) => OrderingTerm(expression: z.id),
      ]);
    final importzeilen = await (_db.select(_db.importzeilen)
          ..orderBy([
            (i) => OrderingTerm(expression: i.buchungstag),
            (i) => OrderingTerm(expression: i.id),
          ]))
        .get();
    // Die Prüfung meldet auch dann, wenn die Fremdschlüssel – wie in der App –
    // nicht erzwungen werden.
    final verwaist = await _db.customSelect('PRAGMA foreign_key_check').get();
    final einnahmen = await (_db.select(_db.einnahmen)
          ..orderBy([(e) => OrderingTerm(expression: e.id)]))
        .get();
    final ausgaben = await (_db.select(_db.ausgaben)
          ..orderBy([(a) => OrderingTerm(expression: a.id)]))
        .get();
    final einnahmenstaende = <int, List<Stand<double>>>{};
    for (final s in await _db.select(_db.einnahmenstaende).get()) {
      (einnahmenstaende[s.einnahmeId] ??= []).add(Stand(gueltigAb: s.gueltigAb, wert: s.betrag));
    }
    final ausgabenstaende = <int, List<Stand<double>>>{};
    for (final s in await _db.select(_db.ausgabenstaende).get()) {
      (ausgabenstaende[s.ausgabeId] ??= []).add(Stand(gueltigAb: s.gueltigAb, wert: s.betrag));
    }
    // Einmal gelesen: Dieselben Buchungen sind Träger und Prüfbuchungen. Eine
    // Umbuchung ist keins von beiden – ihre Kategorie muss keine Liste führen.
    final buchungen = [
      for (final b in await _db.select(_db.buchungen).get())
        if (buchungswirkung(b.typ) != Buchungswirkung.neutral) b,
    ];
    final stichworte = await (_db.select(_db.stichworte)
          ..orderBy([
            (s) => OrderingTerm(expression: s.position),
            (s) => OrderingTerm(expression: s.id),
          ]))
        .get();

    return Datenbestand(
      vertraege: [for (final v in vertraege) v.name],
      kredite: [for (final k in await _db.select(_db.kredite).get()) k.name],
      kategorienEinnahmen: (await _db.listenwerteVon(Listen.kategorienEinnahmen)).toSet(),
      kategorienAusgaben: (await _db.listenwerteVon(Listen.kategorienAusgaben)).toSet(),
      zahlungen: [
        for (final z in await nachTag.get())
          (
            id: z.id,
            datum: z.datum,
            kredit: switch (z.zahlungsart) {
              zahlungsartVertrag => false,
              zahlungsartKreditrate || zahlungsartSondertilgung => true,
              _ => null,
            },
            zahlungsart: z.zahlungsart,
            zuordnung: z.zuordnung,
            betrag: z.betrag,
          ),
      ],
      traeger: [
        for (final e in einnahmen)
          (
            tabelle: Prueftabelle.einnahmen,
            kennung: '${e.id}',
            bezeichnung: e.bezeichnung,
            kategorie: e.kategorie,
            einnahme: true,
          ),
        for (final a in ausgaben)
          (
            tabelle: Prueftabelle.ausgaben,
            kennung: '${a.id}',
            bezeichnung: a.bezeichnung,
            kategorie: a.kategorie,
            einnahme: false,
          ),
        for (final v in vertraege)
          (
            tabelle: Prueftabelle.vertraege,
            kennung: '${v.id}',
            bezeichnung: v.name,
            kategorie: v.kategorie,
            einnahme: false,
          ),
        for (final b in buchungen)
          (
            tabelle: Prueftabelle.buchungen,
            kennung: '${b.id}',
            bezeichnung: b.beschreibung,
            kategorie: b.kategorie,
            einnahme: buchungswirkung(b.typ) == Buchungswirkung.einnahme,
          ),
        for (final b in await _db.select(_db.budgets).get())
          (
            tabelle: Prueftabelle.budgets,
            kennung: b.kategorie,
            bezeichnung: b.kategorie,
            kategorie: b.kategorie,
            einnahme: false,
          ),
        for (final s in await _db.select(_db.budgetstaende).get())
          (
            tabelle: Prueftabelle.budgetstaende,
            kennung: '${s.id}',
            bezeichnung: s.kategorie,
            kategorie: s.kategorie,
            einnahme: false,
          ),
        for (final s in await _db.select(_db.stichworte).get())
          (
            tabelle: Prueftabelle.stichworte,
            kennung: '${s.id}',
            bezeichnung: s.stichwort,
            kategorie: s.kategorie,
            einnahme: null,
          ),
        for (final i in importzeilen)
          // Ohne Handwahl kommt die Kategorie vom Stichwort.
          if (i.kategorieManuell.isNotEmpty)
            (
              tabelle: Prueftabelle.importzeilen,
              kennung: '${i.id}',
              bezeichnung: i.verwendungszweck,
              kategorie: i.kategorieManuell,
              einnahme: i.betrag > 0,
            ),
      ],
      handwahlen: [
        for (final i in importzeilen)
          if (i.zuordnung.isNotEmpty)
            (
              id: i.id,
              buchungstag: i.buchungstag,
              text: i.verwendungszweck,
              betrag: i.betrag,
              // Wie die Importliste es liest: Was kein Vertrag ist, ist ein Kredit.
              kredit: i.zahlungsart != zahlungsartVertrag,
              zuordnung: i.zuordnung,
            ),
      ],
      verwaist: [
        for (final v in verwaist)
          if (v.data['rowid'] case final int id)
            (
              tabelle: v.data['table'] as String,
              id: id,
              haupttabelle: v.data['parent'] as String,
            ),
      ],
      dateifehler: dateifehler,
      buchungen: [
        for (final b in buchungen)
          (
            id: b.id,
            datum: b.datum,
            beschreibung: b.beschreibung,
            kategorie: b.kategorie,
            typ: b.typ,
            bekannt: buchungswirkung(b.typ) != Buchungswirkung.unbekannt,
            einnahme: buchungswirkung(b.typ) == Buchungswirkung.einnahme,
            betrag: b.betrag,
          ),
      ],
      stichwortzuordnungen: [
        for (final s in stichworte)
          if (s.zuordnung case final zuordnung? when _gemerkt(zuordnung))
            (
              id: s.id,
              stichwort: s.stichwort,
              bezug: _stichwortbezug(s.zahlungsart),
              zuordnung: zuordnung,
            ),
      ],
      posten: [
        for (final e in einnahmen)
          _pruefposten(
            tabelle: Prueftabelle.einnahmen,
            id: e.id,
            bezeichnung: e.bezeichnung,
            kategorie: e.kategorie,
            intervall: e.intervall,
            betrag: e.betrag,
            beginn: e.beginn,
            ende: e.ende,
            staende: einnahmenstaende[e.id] ?? const [],
          ),
        for (final a in ausgaben)
          _pruefposten(
            tabelle: Prueftabelle.ausgaben,
            id: a.id,
            bezeichnung: a.bezeichnung,
            kategorie: a.kategorie,
            kostenart: a.art,
            intervall: a.intervall,
            betrag: a.betrag,
            beginn: a.beginn,
            ende: a.ende,
            staende: ausgabenstaende[a.id] ?? const [],
          ),
      ],
    );
  }

  /// Ein Posten, wie die Prüfung ihn ansieht: Ob eine seiner Betragsänderungen
  /// ruht, rechnet dieselbe Zerlegung wie überall in der App – das
  /// Zusammenführen im Repository der Posten sieht es genauso.
  static Pruefposten _pruefposten({
    required String tabelle,
    required int id,
    required String bezeichnung,
    required String kategorie,
    String? kostenart,
    required String intervall,
    required double betrag,
    required DateTime? beginn,
    required DateTime? ende,
    required List<Stand<double>> staende,
  }) =>
      (
        tabelle: tabelle,
        id: id,
        bezeichnung: bezeichnung,
        kategorie: kategorie,
        kostenart: kostenart,
        intervall: intervall,
        betrag: betrag,
        beginn: beginn,
        ende: ende,
        staende: staende.length,
        ruhend: Verlauf(ausgangswert: betrag, staende: staende)
            .zerlege(beginn: beginn, ende: ende)
            .ruhend
            .isNotEmpty,
      );

  /// Ob eine Zahlung ins Leere zeigt: Ihr Vertrag bzw. Kredit fehlt, oder die
  /// App kennt ihre Zahlungsart nicht. Steht in derselben Abfrage wie die
  /// Änderung – zwischen Prüfung und Abhilfe kann jemand das Ziel angelegt haben.
  Expression<bool> _zahlungOhneZiel($ZahlungenTable z) {
    final vertraege = _db.selectOnly(_db.vertraege)..addColumns([_db.vertraege.name]);
    final kredite = _db.selectOnly(_db.kredite)..addColumns([_db.kredite.name]);
    return (z.zahlungsart.equals(zahlungsartVertrag) & z.zuordnung.isNotInQuery(vertraege)) |
        (z.zahlungsart.isIn(const [zahlungsartKreditrate, zahlungsartSondertilgung]) &
            z.zuordnung.isNotInQuery(kredite)) |
        z.zahlungsart.isNotIn(const [
          zahlungsartVertrag,
          zahlungsartKreditrate,
          zahlungsartSondertilgung,
        ]);
  }

  /// Gibt die Zahlungen [ids] dem Vertrag bzw. Kredit [name]. Eine
  /// Sondertilgung bleibt auf einem Kredit Sondertilgung, alles andere wird
  /// zur Kreditrate bzw. Vertragszahlung. Zahlungen, die inzwischen wieder ein
  /// Ziel haben, bleiben, wie sie sind. Liefert die Zahl der geänderten
  /// Zahlungen. Wirft [ZahlungszielFehlt], wenn es das Ziel nicht gibt.
  Future<int> zahlungenZuordnen(
    Iterable<int> ids, {
    required bool kredit,
    required String name,
  }) =>
      _db.transaction(() async {
        await pruefeZahlungsziel(_db, kredit: kredit, name: name);
        final ziel = ZahlungenCompanion(zuordnung: Value(name));
        if (!kredit) {
          return (_db.update(_db.zahlungen)
                ..where((z) => z.id.isIn(ids) & _zahlungOhneZiel(z)))
              .write(ziel.copyWith(zahlungsart: const Value(zahlungsartVertrag)));
        }
        final raten = await (_db.update(_db.zahlungen)
              ..where((z) =>
                  z.id.isIn(ids) &
                  z.zahlungsart.isNotIn(const [zahlungsartSondertilgung]) &
                  _zahlungOhneZiel(z)))
            .write(ziel.copyWith(zahlungsart: const Value(zahlungsartKreditrate)));
        final sondertilgungen = await (_db.update(_db.zahlungen)
              ..where((z) =>
                  z.id.isIn(ids) &
                  z.zahlungsart.equals(zahlungsartSondertilgung) &
                  _zahlungOhneZiel(z)))
            .write(ziel);
        return raten + sondertilgungen;
      });

  /// Löscht die Zahlungen [ids], die ins Leere zeigen; die übrigen bleiben.
  /// Liefert die Zahl der gelöschten Zahlungen.
  Future<int> zahlungenLoeschen(Iterable<int> ids) =>
      (_db.delete(_db.zahlungen)..where((z) => z.id.isIn(ids) & _zahlungOhneZiel(z))).go();

  /// Stellt die Importzeilen [importIds] wieder auf „nach Vorschlag“: Beim
  /// Übernehmen schlägt die App dann selbst einen Vertrag oder Kredit vor.
  /// Kategorie und Ziel bleiben gewählt. Nur eine Handwahl, deren Vertrag
  /// bzw. Kredit fehlt, wird verworfen. Liefert die Zahl der geänderten Zeilen.
  Future<int> handwahlVerwerfen(Iterable<int> importIds) {
    final vertraege = _db.selectOnly(_db.vertraege)..addColumns([_db.vertraege.name]);
    final kredite = _db.selectOnly(_db.kredite)..addColumns([_db.kredite.name]);
    return (_db.update(_db.importzeilen)
          ..where((i) =>
              i.id.isIn(importIds) &
              i.zuordnung.equals('').not() &
              // Wie die Importliste es liest: Was kein Vertrag ist, ist ein Kredit.
              ((i.zahlungsart.equals(zahlungsartVertrag) & i.zuordnung.isNotInQuery(vertraege)) |
                  (i.zahlungsart.equals(zahlungsartVertrag).not() &
                      i.zuordnung.isNotInQuery(kredite)))))
        .write(const ImportzeilenCompanion(zahlungsart: Value(''), zuordnung: Value('')));
  }

  /// Stellt die Buchungen [buchungIds] vom Typ „Einnahme“ mit der Kategorie
  /// [kategorie] auf „Erstattung“ um – nur solange [kategorie] in der Liste der
  /// Ausgaben steht, nicht in der der Einnahmen und weder „Kreditraten“ noch
  /// „Umbuchung“ heißt. Liefert die Zahl der umgestellten Buchungen.
  Future<int> alsErstattungFuehren(String kategorie, Iterable<int> buchungIds) =>
      _db.transaction(() async {
        // Zwischen Prüfung und Klick können sich die Listen geändert haben.
        final einnahmen = await _db.listenwerteVon(Listen.kategorienEinnahmen);
        final ausgaben = await _db.listenwerteVon(Listen.kategorienAusgaben);
        if (kategorie == buchungskategorieKreditraten ||
            kategorie == buchungskategorieUmbuchung ||
            einnahmen.contains(kategorie) ||
            !ausgaben.contains(kategorie)) {
          return 0;
        }
        return (_db.update(_db.buchungen)
              ..where((b) =>
                  b.id.isIn(buchungIds) &
                  b.kategorie.equals(kategorie) &
                  b.typ.equals(buchungstypEinnahme)))
            .write(const BuchungenCompanion(typ: Value(buchungstypErstattung)));
      });

  /// Verwirft an den Stichwörtern [stichwortIds] den gemerkten Vertrag oder
  /// Kredit (beide Spalten auf `null`) – nur dort, wo er ins Leere zeigt.
  /// Kategorie, Ziel und Position bleiben. Liefert die Zahl der geänderten
  /// Stichwörter.
  Future<int> stichwortzuordnungVerwerfen(Iterable<int> stichwortIds) =>
      _db.transaction(() async {
        final stichworte =
            await (_db.select(_db.stichworte)..where((s) => s.id.isIn(stichwortIds))).get();
        final vertraege = {for (final v in await _db.select(_db.vertraege).get()) v.name};
        final kredite = {for (final k in await _db.select(_db.kredite).get()) k.name};
        // Die Regel steht in Dart, damit keine Zahlungsart als Text in die
        // Abfrage gerät; geschrieben wird nur nach der Kennung.
        final insLeere = [
          for (final s in stichworte)
            if (_zeigtInsLeere(s, vertraege, kredite)) s.id,
        ];
        if (insLeere.isEmpty) return 0;
        return (_db.update(_db.stichworte)..where((s) => s.id.isIn(insLeere)))
            .write(const StichworteCompanion(zahlungsart: Value(null), zuordnung: Value(null)));
      });

  /// Die Tabellen, deren Zeilen an einem Haupteintrag hängen (Zähler,
  /// Preisstand, Einnahme, Ausgabe, Vertrag), nach ihrem Namen in der Datenbank.
  Map<String, _Unterzeilen> get _unterzeilen {
    _Unterzeilen anZaehler(
      TableInfo<Table, Object?> tabelle,
      GeneratedColumn<int> id,
      GeneratedColumn<int> zaehlerId,
    ) =>
        (
          tabelle: tabelle,
          id: id,
          verweis: zaehlerId,
          haupttabelle: _db.zaehler,
          hauptId: _db.zaehler.id,
        );
    return {
      for (final u in <_Unterzeilen>[
        anZaehler(_db.zaehlerstaende, _db.zaehlerstaende.id, _db.zaehlerstaende.zaehlerId),
        anZaehler(_db.preisstaende, _db.preisstaende.id, _db.preisstaende.zaehlerId),
        anZaehler(
          _db.zaehlergutschriften,
          _db.zaehlergutschriften.id,
          _db.zaehlergutschriften.zaehlerId,
        ),
        anZaehler(_db.lieferungen, _db.lieferungen.id, _db.lieferungen.zaehlerId),
        anZaehler(
          _db.zaehlerabrechnungen,
          _db.zaehlerabrechnungen.id,
          _db.zaehlerabrechnungen.zaehlerId,
        ),
        (
          tabelle: _db.preisbestandteile,
          id: _db.preisbestandteile.id,
          verweis: _db.preisbestandteile.preisstandId,
          haupttabelle: _db.preisstaende,
          hauptId: _db.preisstaende.id,
        ),
        (
          tabelle: _db.einnahmenstaende,
          id: _db.einnahmenstaende.id,
          verweis: _db.einnahmenstaende.einnahmeId,
          haupttabelle: _db.einnahmen,
          hauptId: _db.einnahmen.id,
        ),
        (
          tabelle: _db.ausgabenstaende,
          id: _db.ausgabenstaende.id,
          verweis: _db.ausgabenstaende.ausgabeId,
          haupttabelle: _db.ausgaben,
          hauptId: _db.ausgaben.id,
        ),
        (
          tabelle: _db.beitragsaenderungen,
          id: _db.beitragsaenderungen.id,
          verweis: _db.beitragsaenderungen.vertragId,
          haupttabelle: _db.vertraege,
          hauptId: _db.vertraege.id,
        ),
      ])
        u.tabelle.actualTableName: u,
    };
  }

  /// Löscht aus [tabelle] die Zeilen [ids], deren Haupteintrag es nicht
  /// gibt – mit einem Preisstand auch seine Preise. Eine Zeile, die
  /// ihren Haupteintrag hat, bleibt stehen. Liefert die Zahl der gelöschten
  /// Zeilen aus [tabelle]. Wirft [ArgumentError] bei einer Tabelle, deren
  /// Zeilen an keinem Haupteintrag hängen.
  Future<int> unterzeilenLoeschen(String tabelle, Iterable<int> ids) {
    final u = _unterzeilen[tabelle];
    if (u == null) {
      throw ArgumentError.value(tabelle, 'tabelle', 'keine Tabelle mit Unterzeilen');
    }
    final vorhanden = _db.selectOnly(u.haupttabelle)..addColumns([u.hauptId]);
    final verwaist = u.id.isIn(ids) & u.verweis.isNotInQuery(vorhanden);
    return _db.transaction(() async {
      if (tabelle == _db.preisstaende.actualTableName) {
        final staende = _db.selectOnly(_db.preisstaende)
          ..addColumns([_db.preisstaende.id])
          ..where(verwaist);
        await (_db.delete(_db.preisbestandteile)..where((b) => b.preisstandId.isInQuery(staende)))
            .go();
      }
      return (_db.delete(u.tabelle)..where((_) => verwaist)).go();
    });
  }
}
