import 'package:drift/drift.dart';

import '../core/format.dart' show datumText;
import '../domain/datenpruefung/datenpruefung.dart';
import '../domain/konten/konten.dart';
import '../domain/nebenkosten/nebenkosten.dart' show Eckdaten;
import '../domain/nebenkosten/nebenkostenbegriffe.dart';
import '../domain/nebenkosten/nebenkostensummen.dart' show zaehlendeAbrechnungen;
import '../domain/nebenkosten/nebenkostentexte.dart' show abrechnungstitel, ergebnistext;
import '../domain/posten/zusammenfuehren.dart';
import '../domain/verlauf/verlauf.dart';
import 'belegverweise.dart';
import 'buchungen_repository.dart';
import 'db/datenbank.dart';
import 'konten_repository.dart' show KontoZeileKern, bestandskontoIdLesen;
import 'kredite_repository.dart';
import 'nebenkosten_repository.dart';
import 'vertraege_repository.dart';
import 'wohnungen_repository.dart' show WohnungFehlt;
import 'zahlungen_repository.dart' show kontobewegungAusZahlung;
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

/// Ein Datum, wie die Datenbank es speichert, als derselbe Tag, den ihre
/// Spalten liefern. Was sich nicht lesen lässt, gilt der Prüfung als leer.
DateTime? _tag(Object? wert) {
  if (wert is! String) return null;
  final teile = [for (final t in wert.split('-')) int.tryParse(t)];
  if (teile case [final jahr?, final monat?, final tag?]
      when jahr > 0 && jahr < 10000 && monat >= 1 && monat <= 12 && tag >= 1 && tag <= 31) {
    return DateTime.utc(jahr, monat, tag);
  }
  return null;
}

/// Eine Zahl; Text und Unendliches gelten der Prüfung als leer.
double? _zahl(Object? wert) => wert is num && wert.isFinite ? wert.toDouble() : null;

int? _nummer(Object? wert) => wert is int ? wert : null;

String _text(Object? wert) => wert is String ? wert : '';

/// Eine Tabelle, deren Zeilen mit [spalte] auf ein Konto zeigen.
typedef _Kontospalte = ({
  TableInfo<Table, Object?> tabelle,
  GeneratedColumn<int> id,
  GeneratedColumn<int> spalte,
});

/// Eine Spalte, mit der Zeilen auf ein Konto verweisen; [schreiben] setzt sie
/// an den Zeilen, auf die die Bedingung zutrifft.
typedef _Verweisspalte = ({
  GeneratedColumn<int> id,
  GeneratedColumn<int> spalte,
  Future<int> Function(Expression<bool> wo, int? konto) schreiben,
});

/// Das gewählte Konto gibt es nicht (mehr).
class KontoFehlt implements Exception {
  const KontoFehlt();
  @override
  String toString() => 'Das gewählte Konto gibt es nicht mehr.';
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
    final zahlungen = await (_db.select(_db.zahlungen)
          ..orderBy([
            (z) => OrderingTerm(expression: z.datum),
            (z) => OrderingTerm(expression: z.id),
          ]))
        .get();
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
    // Für die Konten zählt sie wie jede andere Buchung.
    final alleBuchungen = await _db.select(_db.buchungen).get();
    final buchungen = [
      for (final b in alleBuchungen)
        if (buchungswirkung(b.typ) != Buchungswirkung.neutral) b,
    ];
    final stichworte = await (_db.select(_db.stichworte)
          ..orderBy([
            (s) => OrderingTerm(expression: s.position),
            (s) => OrderingTerm(expression: s.id),
          ]))
        .get();
    final kontozeilen = await (_db.select(_db.konten)
          ..orderBy([
            (k) => OrderingTerm(expression: k.position),
            (k) => OrderingTerm(expression: k.id),
          ]))
        .get();
    final bestandId = bestandskontoId([for (final k in kontozeilen) k.kern]);
    // Das Konto, zu dem eine Zeile mit dieser Kontospalte gehört; ohne Konto
    // aus der Umstellung bleibt eine leere Spalte ohne Konto.
    int? eigenesKonto(int? kontoId) => bestandId == null ? kontoId : kontoVon(kontoId, bestandId);
    bool verweist(int? konto) => konto != null && konto != gegenkontoKeines;

    return Datenbestand(
      vertraege: [for (final v in vertraege) v.name],
      kredite: [for (final k in await _db.select(_db.kredite).get()) k.name],
      kategorienEinnahmen: (await _db.listenwerteVon(Listen.kategorienEinnahmen)).toSet(),
      kategorienAusgaben: (await _db.listenwerteVon(Listen.kategorienAusgaben)).toSet(),
      zahlungen: [
        for (final z in zahlungen)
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
        // Die Kategorie vor dem Umstellen zur Umbuchung trägt eine Kategorie
        // wie die Buchung – auch wenn die Buchung jetzt eine Umbuchung ist.
        for (final b in alleBuchungen)
          if ((b.vorherKategorie, buchungswirkung(b.vorherTyp ?? ''))
              case (final kategorie?, final wirkung) when wirkung != Buchungswirkung.neutral)
            (
              tabelle: Prueftabelle.buchungenVorher,
              kennung: '${b.id}',
              bezeichnung: b.beschreibung,
              kategorie: kategorie,
              einnahme: wirkung == Buchungswirkung.einnahme,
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
      konten: [
        for (final k in kontozeilen)
          (
            id: k.id,
            name: k.name,
            art: k.art,
            bestand: k.bestand,
            hauptkonto: k.hauptkonto,
            geschlossenAm: k.geschlossenAm,
            position: k.position,
            anfangsstand: k.anfangsstand,
            anfangsstandAm: k.anfangsstandAm,
          ),
      ],
      kontoverweise: [
        for (final b in alleBuchungen) ...[
          if (b.kontoId case final konto?)
            _kontoverweis(Prueftabelle.buchungen, b.id, konto,
                eigenes: true,
                bezeichnung: b.beschreibung,
                datum: b.datum,
                betrag: b.betrag,
                typ: b.typ,
                wirkung: kontobewegungAusBuchung(b).betrag),
          if (b.gegenkontoId case final konto? when verweist(konto))
            _kontoverweis(Prueftabelle.buchungen, b.id, konto,
                eigenesKonto: eigenesKonto(b.kontoId),
                bezeichnung: b.beschreibung,
                datum: b.datum,
                betrag: b.betrag,
                typ: b.typ),
        ],
        for (final z in zahlungen)
          if (z.kontoId case final konto?)
            _kontoverweis(Prueftabelle.zahlungen, z.id, konto,
                eigenes: true,
                bezeichnung: z.zuordnung,
                datum: z.datum,
                betrag: z.betrag,
                wirkung: kontobewegungAusZahlung(z).betrag),
        for (final i in importzeilen) ...[
          if (i.kontoId case final konto?)
            _kontoverweis(Prueftabelle.importzeilen, i.id, konto,
                eigenes: true,
                bezeichnung: i.verwendungszweck,
                datum: i.buchungstag,
                betrag: i.betrag),
          // Nur ein Wert über 0 meint ein Konto; 0 und darunter heißen „keines“.
          if (i.gegenkontoManuell case final konto? when konto > gegenkontoKeines)
            _kontoverweis(Prueftabelle.importzeilen, i.id, konto,
                eigenesKonto: eigenesKonto(i.kontoId),
                bezeichnung: i.verwendungszweck,
                datum: i.buchungstag,
                betrag: i.betrag),
        ],
        for (final a in await _db.select(_db.kontoabgleiche).get())
          _kontoverweis(Prueftabelle.kontoabgleiche, a.id, a.kontoId,
              eigenes: true, bezeichnung: a.notiz, datum: a.datum),
        for (final l in await _db.select(_db.importlaeufe).get())
          _kontoverweis(Prueftabelle.importlaeufe, l.id, l.kontoId,
              eigenes: true, bezeichnung: l.dateiname, datum: l.eingelesenAm),
        for (final v in await _db.select(_db.importverlauf).get())
          _kontoverweis(Prueftabelle.importverlauf, v.id, v.kontoId,
              eigenes: true, bezeichnung: v.verwendungszweck, datum: v.buchungstag),
        for (final s in stichworte)
          if (s.gegenkontoId case final konto? when verweist(konto))
            _kontoverweis(Prueftabelle.stichworte, s.id, konto, bezeichnung: s.stichwort),
        for (final a in ausgaben)
          if (a.zielkontoId case final konto? when verweist(konto))
            _kontoverweis(Prueftabelle.ausgaben, a.id, konto, bezeichnung: a.bezeichnung),
        for (final v in vertraege)
          if (v.zielkontoId case final konto? when verweist(konto))
            _kontoverweis(Prueftabelle.vertraege, v.id, konto, bezeichnung: v.name),
        for (final p in await _db.select(_db.vermoegenspositionen).get())
          if (p.kontoId case final konto? when verweist(konto))
            _kontoverweis(Prueftabelle.vermoegenspositionen, p.id, konto,
                bezeichnung: p.bezeichnung),
      ],
      stichwortziele: {for (final s in stichworte) s.id: s.ziel},
      // Roh wie im Repository der Posten, das beim Zusammenführen danach trennt.
      zielkontenAusgaben: {
        for (final a in ausgaben) a.id: ?a.zielkontoId,
      },
      ohneKontoId: [
        for (final b in alleBuchungen)
          if (b.kontoId == null) (datum: b.datum, wirkung: kontobewegungAusBuchung(b).betrag),
        for (final z in zahlungen)
          if (z.kontoId == null) (datum: z.datum, wirkung: kontobewegungAusZahlung(z).betrag),
      ],
      wohnungen: await _wohnungen(),
      zaehler: [
        for (final z in await _roh('SELECT id, name, einheit, ist_vorrat, objekt_id, '
            'abrechnungsbeginn, stand_bei_beginn, vertrag_id, ausgabe_id, einnahme_id '
            'FROM zaehler ORDER BY id'))
          (
            id: z['id'] as int,
            name: _text(z['name']),
            einheit: _text(z['einheit']),
            vorrat: z['ist_vorrat'] == 1,
            wohnung: _nummer(z['objekt_id']),
            beginn: _tag(z['abrechnungsbeginn']),
            standBeiBeginn: _zahl(z['stand_bei_beginn']),
            verbindungen: [z['vertrag_id'], z['ausgabe_id'], z['einnahme_id']].nonNulls.length,
          ),
      ],
      abrechnungen: await _abrechnungen(),
      positionen: [
        for (final p in await _roh('SELECT id, eckdaten_id, kostenart, kosten_haus '
            'FROM nebenkostenpositionen ORDER BY id'))
          (
            id: p['id'] as int,
            abrechnung: _nummer(p['eckdaten_id']),
            kostenart: _text(p['kostenart']),
            kosten: _zahl(p['kosten_haus']) ?? 0,
          ),
      ],
      zaehlertausche: [
        for (final s in await _roh('SELECT zaehler_id, datum, stand, neuer_stand '
            'FROM zaehlerstaende WHERE neuer_stand IS NOT NULL ORDER BY id'))
          if ((_nummer(s['zaehler_id']), _tag(s['datum']), _zahl(s['stand']))
              case (final zaehler?, final datum?, final stand?))
            (
              zaehlerId: zaehler,
              datum: datum,
              stand: stand,
              neuerStand: _zahl(s['neuer_stand']),
            ),
      ],
      zaehlerabrechnungen: [
        for (final a in await _roh('SELECT id, zaehler_id, von, bis, anfangsstand, endstand '
            'FROM zaehlerabrechnungen ORDER BY id'))
          if ((
            _nummer(a['zaehler_id']),
            _tag(a['von']),
            _tag(a['bis']),
            _zahl(a['anfangsstand']),
            _zahl(a['endstand']),
          )
              case (
                final zaehler?,
                final von?,
                final bis?,
                final anfangsstand?,
                final endstand?,
              ))
            (
              id: a['id'] as int,
              zaehlerId: zaehler,
              von: von,
              bis: bis,
              anfangsstand: anfangsstand,
              endstand: endstand,
            ),
      ],
      steuerbelege: [
        for (final s in await _roh('SELECT id, nebenkosten_nr, zeitraum_von, zeitraum_bis '
            "FROM steuerbelege WHERE herkunft = '$belegherkunftNebenkosten' ORDER BY id"))
          if (_nummer(s['nebenkosten_nr']) case final nummer?)
            (
              id: s['id'] as int,
              nummer: nummer,
              von: _tag(s['zeitraum_von']),
              bis: _tag(s['zeitraum_bis']),
            ),
      ],
    );
  }

  /// Die Zeilen einer Abfrage, ohne sie in die Klassen der Tabellen zu lesen:
  /// Ein unlesbarer Wert hielte sonst die ganze Prüfung auf.
  Future<List<Map<String, Object?>>> _roh(String sql) async =>
      [for (final zeile in await _db.customSelect(sql).get()) zeile.data];

  Future<List<Pruefwohnung>> _wohnungen() async => [
        for (final w in await _roh('SELECT id, name, hauptwohnung, selbst_bewohnt, beendet_am '
            'FROM objekte ORDER BY position, id'))
          (
            id: w['id'] as int,
            name: _text(w['name']),
            hauptsaechlich: w['hauptwohnung'] == 1,
            // Leer heißt „ja“.
            selbstBewohnt: w['selbst_bewohnt'] != 0,
            beendet: _tag(w['beendet_am']) != null,
          ),
      ];

  Future<List<Pruefabrechnung>> _abrechnungen() async {
    final zeilen = await _roh('SELECT id, objekt_id, wohnform, art, von, bis, erhalten_am, '
        'beschluss_am, ergebnis_laut_abrechnung, abrechnung_nr, berichtigt_id, '
        'paragraf35a_festgehalten_am FROM nebenkosteneckdaten ORDER BY id');
    Pruefabrechnung abrechnung(Map<String, Object?> z) {
      final wohnform = Wohnform.von(_text(z['wohnform']));
      final art = Abrechnungsart.wirksam(_text(z['art']), wohnform);
      final bis = _tag(z['bis']);
      final erhaltenAm = _tag(z['erhalten_am']);
      final ergebnis = _zahl(z['ergebnis_laut_abrechnung']);
      return (
        id: z['id'] as int,
        wohnung: _nummer(z['objekt_id']),
        titel: abrechnungstitel(Eckdaten(wohnform: wohnform, art: art.wert, bis: bis)),
        zusatz: _abrechnungszusatz(
          art,
          tag: art == Abrechnungsart.hausgeld ? _tag(z['beschluss_am']) : erhaltenAm,
          ergebnis: ergebnis,
        ),
        von: _tag(z['von']),
        bis: bis,
        erhaltenAm: erhaltenAm,
        ergebnisLautAbrechnung: ergebnis,
        nummer: _nummer(z['abrechnung_nr']) ?? _ersteSteuernummer,
        berichtigt: _nummer(z['berichtigt_id']),
        festgehalten: z['paragraf35a_festgehalten_am'] != null,
      );
    }

    return zeilen.map(abrechnung).toList();
  }

  /// Leer steht an der ersten Abrechnung für diese Nummer.
  static const _ersteSteuernummer = 1;

  /// „Zugang 03.02.2027 · laut Abrechnung Nachzahlung 90,00 €“; beim Hausgeld
  /// steht der Beschluss an der Stelle des Zugangs.
  static String _abrechnungszusatz(
    Abrechnungsart art, {
    required DateTime? tag,
    required double? ergebnis,
  }) {
    final wort = art == Abrechnungsart.hausgeld ? 'Beschluss' : 'Zugang';
    return switch ((tag, ergebnis)) {
      (null, null) => 'ohne $wort und Betrag',
      (final tag?, null) => '$wort ${datumText(tag)} · ohne Betrag laut Abrechnung',
      (null, final betrag?) => 'ohne $wort · laut Abrechnung ${ergebnistext(betrag, art)}',
      (final tag?, final betrag?) =>
        '$wort ${datumText(tag)} · laut Abrechnung ${ergebnistext(betrag, art)}',
    };
  }

  static Pruefkontoverweis _kontoverweis(
    String tabelle,
    int id,
    int konto, {
    bool eigenes = false,
    int? eigenesKonto,
    required String bezeichnung,
    DateTime? datum,
    double? betrag,
    String? typ,
    double? wirkung,
  }) =>
      (
        tabelle: tabelle,
        id: id,
        konto: konto,
        eigenes: eigenes,
        eigenesKonto: eigenesKonto,
        bezeichnung: bezeichnung,
        datum: datum,
        betrag: betrag,
        typ: typ,
        wirkung: wirkung,
      );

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
  /// App kennt ihre Zahlungsart nicht. Steht in derselben Abfrage oder derselben
  /// Transaktion wie die Änderung – zwischen Prüfung und Abhilfe kann jemand das
  /// Ziel angelegt haben.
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

  /// Die Nummern aus [ids], deren Zahlung jetzt noch ins Leere zeigt.
  /// Liest nur sie: Ein unlesbares Datum darf die Abhilfe nicht aufhalten.
  Future<List<int>> _ohneZielIn(Iterable<int> ids) {
    final z = _db.zahlungen;
    return (_db.selectOnly(z)
          ..addColumns([z.id])
          ..where(z.id.isIn(ids) & _zahlungOhneZiel(z)))
        .map((zeile) => zeile.read(z.id)!)
        .get();
  }

  /// Gibt die Zahlungen [ids] dem Vertrag bzw. Kredit [name]. Eine
  /// Sondertilgung bleibt auf einem Kredit Sondertilgung, alles andere wird
  /// zur Kreditrate bzw. Vertragszahlung. Zahlungen, die inzwischen wieder ein
  /// Ziel haben, bleiben, wie sie sind. Liefert die Zahl der geänderten
  /// Zahlungen. Wirft [ZahlungszielFehlt], wenn es das Ziel nicht gibt.
  ///
  /// Zu einer Kreditzahlung gibt es keinen Steuerbeleg: Was auf einen Kredit
  /// geht, verliert die Verbindung zu seinem Beleg; der Beleg bleibt.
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
        await loeseBelegeIn(_db, zahlungen: await _ohneZielIn(ids));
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
  /// Steuerbelege zu den gelöschten bleiben und zählen weiter, nur ihre
  /// Verbindung löst sich. Liefert die Zahl der gelöschten Zahlungen.
  Future<int> zahlungenLoeschen(Iterable<int> ids) => _db.transaction(() async {
        final ohneZiel = await _ohneZielIn(ids);
        await loeseBelegeIn(_db, zahlungen: ohneZiel);
        return (_db.delete(_db.zahlungen)..where((z) => z.id.isIn(ohneZiel))).go();
      });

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
  /// „Umbuchung“ heißt. Eine Buchung mit einem anderen Konto als Gegenkonto
  /// bleibt, wie sie ist; das Gegenkonto selbst ändert sich nie. Liefert die
  /// Zahl der umgestellten Buchungen.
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
        final bestand = await bestandskontoIdLesen(_db);
        return (_db.update(_db.buchungen)
              ..where((b) {
                // Das Konto der Buchung selbst als Gegenkonto zählt wie keines.
                var eigenes = b.gegenkontoId.equalsExp(b.kontoId);
                if (bestand != null) {
                  eigenes = eigenes | (b.kontoId.isNull() & b.gegenkontoId.equals(bestand));
                }
                return b.id.isIn(buchungIds) &
                    b.kategorie.equals(kategorie) &
                    b.typ.equals(buchungstypEinnahme) &
                    // Geld von einem anderen eigenen Konto ist keine Erstattung von außen.
                    (b.gegenkontoId.isNull() | b.gegenkontoId.equals(gegenkontoKeines) | eigenes);
              }))
            .write(const BuchungenCompanion(typ: Value(buchungstypErstattung)));
      });

  /// Macht die Buchung [buchungId] zur Umbuchung auf bzw. von ihrem Gegenkonto:
  /// eine Ausgabe zur „Umbuchung (Abgang)“, eine Einnahme oder Erstattung zur
  /// „Umbuchung (Zugang)“, mit der Kategorie „Umbuchung“. Typ und Kategorie
  /// von vorher merkt sie sich, wenn sie sich noch keine gemerkt hat. Nur
  /// solange Typ und Gegenkonto noch [typ] und [gegenkontoId] sind – sonst
  /// ändert sie nichts und liefert `false`. Eine Gegenbuchung legt sie nicht an.
  /// Ein Steuerbeleg zur Buchung bleibt, nur seine Verbindung löst sich.
  Future<bool> zurUmbuchungMachen(int buchungId,
          {required String typ, required int gegenkontoId}) =>
      _db.transaction(() async {
        final neuerTyp = switch (typ) {
          buchungstypAusgabe => buchungstypUmbuchungAbgang,
          buchungstypEinnahme || buchungstypErstattung => buchungstypUmbuchungZugang,
          _ => null,
        };
        final b = await (_db.select(_db.buchungen)..where((b) => b.id.equals(buchungId)))
            .getSingleOrNull();
        if (neuerTyp == null || b == null || b.typ != typ || b.gegenkontoId != gegenkontoId) {
          return false;
        }
        await loeseBelegeIn(_db, buchungen: [buchungId]);
        final vorherMerken = b.vorherTyp == null;
        await (_db.update(_db.buchungen)..where((x) => x.id.equals(buchungId))).write(
          BuchungenCompanion(
            typ: Value(neuerTyp),
            kategorie: const Value(buchungskategorieUmbuchung),
            vorherTyp: vorherMerken ? Value(b.typ) : const Value.absent(),
            vorherKategorie: vorherMerken ? Value(b.kategorie) : const Value.absent(),
          ),
        );
        return true;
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

  /// Die Kennungen aller Konten – für Bedingungen in derselben Anweisung wie
  /// die Änderung.
  JoinedSelectStatement<$KontenTable, KontoZeile> get _kontoIds =>
      _db.selectOnly(_db.konten)..addColumns([_db.konten.id]);

  /// Eine eigene Kontospalte, die auf kein Konto zeigt: nicht NULL und ohne
  /// Zeile in konten – auch 0.
  Expression<bool> _eigeneOhneKonto(GeneratedColumn<int> spalte) =>
      spalte.isNotNull() & spalte.isNotInQuery(_kontoIds);

  /// Wirft [KontoFehlt], wenn es das Konto [kontoId] nicht gibt.
  Future<void> _pruefeKonto(int kontoId) async {
    final konto = await (_db.select(_db.konten)..where((k) => k.id.equals(kontoId)))
        .getSingleOrNull();
    if (konto == null) throw const KontoFehlt();
  }

  /// bestandskontoUngueltig: Nur [id] gilt danach als Konto aus der
  /// Umstellung. Liefert 1, oder 0, wenn es [id] nicht mehr gibt.
  Future<int> bestandskontoFestlegen(int id) => _db.transaction(() async {
        final gibtEs = await (_db.select(_db.konten)..where((k) => k.id.equals(id)))
            .getSingleOrNull();
        if (gibtEs == null) return 0;
        await (_db.update(_db.konten)..where((k) => k.id.equals(id).not()))
            .write(const KontenCompanion(bestand: Value(false)));
        await (_db.update(_db.konten)..where((k) => k.id.equals(id)))
            .write(const KontenCompanion(bestand: Value(true)));
        return 1;
      });

  /// bestandskontoUngueltig ohne Konto: ruft `AppDatenbank.bestandskontoAnlegen()`.
  /// `true`, wenn danach genau ein Konto mehr da ist.
  Future<bool> bestandskontoAnlegen() => _db.transaction(() async {
        // Die Datenbank legt nur bei leerer Tabelle an und sagt nicht, ob sie
        // es getan hat – das zeigt erst die Zahl der Konten.
        Future<int> anzahl() async {
          final n = _db.konten.id.count();
          return (await (_db.selectOnly(_db.konten)..addColumns([n])).getSingle()).read(n)!;
        }

        final vorher = await anzahl();
        await _db.bestandskontoAnlegen();
        return await anzahl() == vorher + 1;
      });

  /// bewegungOhneKonto: setzt `konto_id` = [kontoId] an den Zeilen der
  /// übergebenen ids, deren `konto_id` noch auf kein Konto zeigt. Liefert die
  /// Zahl der Zeilen. Wirft [KontoFehlt], wenn es [kontoId] nicht gibt.
  Future<int> bewegungenZuordnen({
    required Iterable<int> buchungen,
    required Iterable<int> zahlungen,
    required Iterable<int> importzeilen,
    required int kontoId,
  }) =>
      _db.transaction(() async {
        await _pruefeKonto(kontoId);
        final konto = Value<int?>(kontoId);
        final b = await (_db.update(_db.buchungen)
              ..where((z) => z.id.isIn(buchungen) & _eigeneOhneKonto(z.kontoId)))
            .write(BuchungenCompanion(kontoId: konto));
        final z = await (_db.update(_db.zahlungen)
              ..where((z) => z.id.isIn(zahlungen) & _eigeneOhneKonto(z.kontoId)))
            .write(ZahlungenCompanion(kontoId: konto));
        final i = await (_db.update(_db.importzeilen)
              ..where((z) => z.id.isIn(importzeilen) & _eigeneOhneKonto(z.kontoId)))
            .write(ImportzeilenCompanion(kontoId: konto));
        return b + z + i;
      });

  /// Setzt [spalte] in [tabelle] an den Zeilen, auf die [wo] zutrifft.
  Future<int> _setze<T extends Table, D>(
    TableInfo<T, D> tabelle,
    GeneratedColumn<int> spalte,
    Expression<bool> wo,
    int? konto,
  ) =>
      (_db.update(tabelle)..where((_) => wo))
          .write(RawValuesInsertable<D>({spalte.name: Variable<int>(konto)}));

  /// Die Spalte, mit der eine Zeile aus [tabelle] auf ein Konto verweist.
  /// Wirft [ArgumentError] bei einer Tabelle ohne Kontoverweis.
  _Verweisspalte _verweisspalte(String tabelle) {
    _Verweisspalte spalte<T extends Table, D>(
      TableInfo<T, D> t,
      GeneratedColumn<int> id,
      GeneratedColumn<int> verweis,
    ) =>
        (id: id, spalte: verweis, schreiben: (wo, konto) => _setze(t, verweis, wo, konto));
    return switch (tabelle) {
      Prueftabelle.buchungen =>
        spalte(_db.buchungen, _db.buchungen.id, _db.buchungen.gegenkontoId),
      Prueftabelle.stichworte =>
        spalte(_db.stichworte, _db.stichworte.id, _db.stichworte.gegenkontoId),
      Prueftabelle.importzeilen =>
        spalte(_db.importzeilen, _db.importzeilen.id, _db.importzeilen.gegenkontoManuell),
      Prueftabelle.ausgaben => spalte(_db.ausgaben, _db.ausgaben.id, _db.ausgaben.zielkontoId),
      Prueftabelle.vertraege =>
        spalte(_db.vertraege, _db.vertraege.id, _db.vertraege.zielkontoId),
      Prueftabelle.vermoegenspositionen => spalte(
          _db.vermoegenspositionen,
          _db.vermoegenspositionen.id,
          _db.vermoegenspositionen.kontoId,
        ),
      _ => throw ArgumentError.value(tabelle, 'tabelle', 'keine Tabelle mit Kontoverweis'),
    };
  }

  /// Ein Verweis der Zeilen [ids], der auf kein Konto zeigt: weder NULL noch
  /// „keines“ und ohne Zeile in konten. An `gegenkonto_manuell` meint nur ein
  /// Wert über 0 ein Konto.
  Expression<bool> _verweisInsLeere(String tabelle, _Verweisspalte s, Iterable<int> ids) =>
      s.id.isIn(ids) &
      (tabelle == Prueftabelle.importzeilen
          ? s.spalte.isBiggerThanValue(gegenkontoKeines)
          : s.spalte.isNotNull() & s.spalte.equals(gegenkontoKeines).not()) &
      s.spalte.isNotInQuery(_kontoIds);

  /// kontoverweisUnbekannt: setzt den Verweis in [tabelle] auf [kontoId], nur
  /// wo er noch auf kein Konto zeigt. Wirft [KontoFehlt].
  Future<int> kontoverweiseZuordnen(String tabelle, Iterable<int> ids, int kontoId) {
    final s = _verweisspalte(tabelle);
    return _db.transaction(() async {
      await _pruefeKonto(kontoId);
      return s.schreiben(_verweisInsLeere(tabelle, s, ids), kontoId);
    });
  }

  /// „Verweis entfernen“: setzt den Verweis auf NULL, nur wo er noch auf kein
  /// Konto zeigt.
  Future<int> kontoverweiseEntfernen(String tabelle, Iterable<int> ids) {
    final s = _verweisspalte(tabelle);
    return s.schreiben(_verweisInsLeere(tabelle, s, ids), null);
  }

  /// kontoAnMehrerenPositionen, „Verknüpfung entfernen“: Die erste der
  /// Vermögenspositionen [positionIds] behält das Konto [kontoId]; an den
  /// übrigen löst es die Verknüpfung (`konto_id` auf NULL) – nur dort, wo sie
  /// noch auf dieses Konto zeigt. Wer inzwischen ein anderes oder kein Konto
  /// nennt, bleibt, wie er ist; Stand, Art und alle übrigen Spalten bleiben
  /// ohnehin. Nennt die erste das Konto nicht mehr, ändert es nichts: Sonst
  /// hinge das Konto danach an keiner Position. Liefert die Zahl der gelösten
  /// Verknüpfungen.
  Future<int> verknuepfungenEntfernen(List<int> positionIds, int kontoId) =>
      _db.transaction(() async {
        if (positionIds.isEmpty) return 0;
        final erste = await (_db.select(_db.vermoegenspositionen)
              ..where((p) => p.id.equals(positionIds.first) & p.kontoId.equals(kontoId)))
            .getSingleOrNull();
        if (erste == null) return 0;
        return (_db.update(_db.vermoegenspositionen)
              ..where((p) => p.id.isIn(positionIds.skip(1)) & p.kontoId.equals(kontoId)))
            .write(const VermoegenspositionenCompanion(kontoId: Value(null)));
      });

  /// kontozeileOhneKonto: löscht die Zeilen, deren `konto_id` noch auf kein Konto zeigt.
  Future<int> kontozeilenLoeschen(String tabelle, Iterable<int> ids) {
    final _Kontospalte? s = switch (tabelle) {
      Prueftabelle.kontoabgleiche => (
          tabelle: _db.kontoabgleiche,
          id: _db.kontoabgleiche.id,
          spalte: _db.kontoabgleiche.kontoId,
        ),
      Prueftabelle.importlaeufe => (
          tabelle: _db.importlaeufe,
          id: _db.importlaeufe.id,
          spalte: _db.importlaeufe.kontoId,
        ),
      Prueftabelle.importverlauf => (
          tabelle: _db.importverlauf,
          id: _db.importverlauf.id,
          spalte: _db.importverlauf.kontoId,
        ),
      _ => null,
    };
    if (s == null) {
      throw ArgumentError.value(tabelle, 'tabelle', 'keine Tabelle mit Zeilen eines Kontos');
    }
    return (_db.delete(s.tabelle)..where((_) => s.id.isIn(ids) & _eigeneOhneKonto(s.spalte)))
        .go();
  }

  /// anfangsstandEntfernen: setzt Anfangsstand und Anfangsdatum auf NULL, nur
  /// solange genau eines von beiden gesetzt ist. Liefert 1 oder 0.
  Future<int> anfangsstandEntfernen(int kontoId) => (_db.update(_db.konten)
        ..where((k) =>
            k.id.equals(kontoId) &
            ((k.anfangsstand.isNull() & k.anfangsstandAm.isNotNull()) |
                (k.anfangsstand.isNotNull() & k.anfangsstandAm.isNull()))))
      .write(const KontenCompanion(anfangsstand: Value(null), anfangsstandAm: Value(null)));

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

  // ---- Wohnungen ----

  /// wohnungUngueltig ohne Wohnung: legt die erste an. `true`, wenn danach
  /// genau eine mehr da ist.
  Future<bool> ersteWohnungAnlegen() => _db.transaction(() async {
        final vorher = (await _wohnungen()).length;
        await _db.ersteWohnungAnlegen();
        final neu = (await _wohnungen()).length == vorher + 1;
        // Rohes SQL meldet drift die geänderte Tabelle nicht von selbst.
        if (neu) _db.markTablesUpdated({_db.objekte});
        return neu;
      });

  /// wohnungUngueltig: Nur [id] trägt danach das Merkmal „hauptsächlich
  /// bewohnt“. Liefert 1, oder 0, wenn es [id] nicht mehr gibt oder inzwischen
  /// höchstens eine das Merkmal trägt.
  Future<int> hauptsaechlicheWohnungFestlegen(int id) => _db.transaction(() async {
        final wohnungen = await _wohnungen();
        if (!wohnungen.any((w) => w.id == id) ||
            wohnungen.where((w) => w.hauptsaechlich).length < 2) {
          return 0;
        }
        final o = _db.objekte;
        await (_db.update(o)
              ..where((o) => o.hauptwohnung.equals(true) & o.id.equals(id).not()))
            .write(const ObjekteCompanion(hauptwohnung: Value(false)));
        return (_db.update(o)..where((o) => o.id.equals(id)))
            .write(const ObjekteCompanion(hauptwohnung: Value(true)));
      });

  /// wohnungFehlt: gibt den Zeilen [ids] aus [tabelle] die Wohnung [wohnung],
  /// soweit sie noch keine haben. Wirft [WohnungFehlt], wenn es sie nicht gibt,
  /// und [ArgumentError] bei einer anderen Tabelle.
  Future<int> wohnungZuordnen(String tabelle, Iterable<int> ids, {required int wohnung}) =>
      _db.transaction(() async {
        final o = _db.objekte;
        Expression<bool> ohneWohnung(GeneratedColumn<int> verweis) =>
            verweis.isNull() | verweis.isNotInQuery(_db.selectOnly(o)..addColumns([o.id]));
        final Future<int> Function() schreiben;
        switch (tabelle) {
          case Prueftabelle.zaehler:
            schreiben = () => (_db.update(_db.zaehler)
                  ..where((z) => z.id.isIn(ids) & ohneWohnung(z.objektId)))
                .write(ZaehlerCompanion(objektId: Value(wohnung)));
          case Prueftabelle.nebenkosteneckdaten:
            schreiben = () => (_db.update(_db.nebenkosteneckdaten)
                  ..where((a) => a.id.isIn(ids) & ohneWohnung(a.objektId)))
                .write(NebenkosteneckdatenCompanion(objektId: Value(wohnung)));
          default:
            throw ArgumentError.value(tabelle, 'tabelle', 'gehört zu keiner Wohnung');
        }
        if (!(await _wohnungen()).any((w) => w.id == wohnung)) throw const WohnungFehlt();
        return schreiben();
      });

  // ---- Abrechnungen ----

  /// positionOhneAbrechnung: gibt den Kostenarten [ids], deren Abrechnung es
  /// nicht gibt, die Abrechnung [abrechnung]; die Beträge bleiben. Wirft
  /// [AbrechnungFehlt], wenn es sie nicht gibt.
  Future<int> positionenZuordnen(Iterable<int> ids, {required int abrechnung}) =>
      _db.transaction(() async {
        final e = _db.nebenkosteneckdaten;
        final ziel = await (_db.selectOnly(e)
              ..addColumns([e.id])
              ..where(e.id.equals(abrechnung)))
            .get();
        if (ziel.isEmpty) throw const AbrechnungFehlt();
        return (_db.update(_db.nebenkostenpositionen)
              ..where((p) => p.id.isIn(ids) & _ohneAbrechnung(p)))
            .write(NebenkostenpositionenCompanion(eckdatenId: Value(abrechnung)));
      });

  /// Löscht die Kostenarten [ids], deren Abrechnung es nicht gibt. Liefert ihre
  /// Zahl.
  Future<int> positionenLoeschen(Iterable<int> ids) => (_db.delete(_db.nebenkostenpositionen)
        ..where((p) => p.id.isIn(ids) & _ohneAbrechnung(p)))
      .go();

  /// Dieselbe Bedingung wie in der Prüfung: Ohne Verweis gehört eine Kostenart
  /// zur ersten Abrechnung, und die gibt es auch ohne eigene Zeile.
  Expression<bool> _ohneAbrechnung($NebenkostenpositionenTable p) {
    final e = _db.nebenkosteneckdaten;
    return p.eckdatenId.isNotNull() &
        p.eckdatenId.equals(ersteAbrechnung).not() &
        p.eckdatenId.isNotInQuery(_db.selectOnly(e)..addColumns([e.id]));
  }

  /// steuernummerDoppelt: gibt den Abrechnungen [ids] eigene Nummern und ihre
  /// Belege mit. Liefert die Zahl der geänderten Abrechnungen; 0, wenn sie sich
  /// inzwischen unterscheiden oder nicht eindeutig trennen lassen.
  ///
  /// Die festgehaltene Abrechnung behält Nummer und Belege, sonst die zuerst
  /// angelegte. „Festgehalten“ bleibt überall, wie es ist: Bekäme eine andere
  /// die Belege dazu, zählten sie neben ihren eigenen Beträgen.
  Future<int> steuernummernTrennen(Iterable<int> ids) => _db.transaction(() async {
        final gemeint = ids.toSet();
        final alle = await _abrechnungen();
        final nummern = {
          for (final a in alle)
            if (gemeint.contains(a.id)) a.nummer,
        };
        if (nummern.length != 1) return 0;
        final nummer = nummern.single;
        final gruppe = [
          for (final a in alle)
            if (a.nummer == nummer) a,
        ];
        if (gruppe.length < 2 || !_dieselben(gruppe.map((a) => a.id), gemeint)) return 0;

        final festgehaltene = gruppe.where((a) => a.festgehalten).toList();
        var zuordnung = const <int, int>{};
        if (festgehaltene.length > 1) {
          final nachZeitraum = belegeNachZeitraum(festgehaltene, [
            for (final b in await belegeDerAbrechnung(_db, nummer))
              (id: b.id, nummer: nummer, von: b.zeitraumVon, bis: b.zeitraumBis),
          ]);
          if (nachZeitraum == null) return 0;
          zuordnung = nachZeitraum;
        }
        final behaelt = (festgehaltene.isEmpty ? gruppe : festgehaltene).first.id;
        for (final a in gruppe) {
          if (a.id == behaelt) continue;
          final neu = await naechsteAbrechnungsnummer(_db);
          await (_db.update(_db.nebenkosteneckdaten)..where((e) => e.id.equals(a.id)))
              .write(NebenkosteneckdatenCompanion(abrechnungNr: Value(neu)));
          final eigene = [
            for (final MapEntry(key: beleg, value: abrechnung) in zuordnung.entries)
              if (abrechnung == a.id) beleg,
          ];
          if (eigene.isEmpty) continue;
          await (_db.update(_db.steuerbelege)..where((b) => b.id.isIn(eigene)))
              .write(SteuerbelegeCompanion(nebenkostenNr: Value(neu)));
        }
        return gruppe.length - 1;
      });

  // ---- Berichtigungen ----

  static bool _dieselben(Iterable<int> x, Iterable<int> y) {
    final a = x.toSet(), b = y.toSet();
    return a.length == b.length && a.containsAll(b);
  }

  Future<List<({int id, int? berichtigtId})>> _verweise() async => [
        for (final a in await _abrechnungen()) (id: a.id, berichtigtId: a.berichtigt),
      ];

  /// berichtigungUngueltig: entfernt den Verweis der Abrechnung [id], wenn er
  /// ins Leere oder auf sie selbst zeigt. Liefert 1 oder 0.
  Future<int> berichtigungLoesen(int id) => _db.transaction(() {
        final e = _db.nebenkosteneckdaten;
        final vorhanden = _db.selectOnly(e)..addColumns([e.id]);
        return (_db.update(e)
              ..where((a) =>
                  a.id.equals(id) &
                  (a.berichtigtId.equals(id) | a.berichtigtId.isNotInQuery(vorhanden))))
            .write(const NebenkosteneckdatenCompanion(berichtigtId: Value(null)));
      });

  /// berichtigungUngueltig: Von den Abrechnungen [ids], die alle dieselbe
  /// berichtigen, zählt danach nur [gilt]; die übrigen stehen in einer Kette
  /// davor. Liefert die Zahl der geänderten Abrechnungen; 0, wenn [ids] nicht
  /// mehr genau die zählenden sind.
  Future<int> geltendeBerichtigungFestlegen(Iterable<int> ids, {required int gilt}) =>
      _db.transaction(() async {
        final alle = await _verweise();
        if (!ids.contains(gilt) ||
            !mehrfachBerichtigte(alle).values.any((zaehlende) => _dieselben(zaehlende, ids))) {
          return 0;
        }
        final neu = neueBerichtigungskette(alle, gilt: gilt);
        final danach = zaehlendeAbrechnungen([
          for (final a in alle) (id: a.id, berichtigtId: neu[a.id] ?? a.berichtigtId),
        ]);
        // Geschrieben wird nur, was wirklich allein die gewählte zählen lässt.
        if (!_dieselben(ids.where(danach.contains), [gilt])) return 0;
        for (final MapEntry(key: id, value: berichtigt) in neu.entries) {
          await (_db.update(_db.nebenkosteneckdaten)..where((e) => e.id.equals(id)))
              .write(NebenkosteneckdatenCompanion(berichtigtId: Value(berichtigt)));
        }
        return neu.length;
      });

  /// berichtigungUngueltig: Im Kreis der Abrechnungen [ids] ist danach
  /// [urspruenglich] die ursprüngliche und berichtigt keine mehr. Liefert 1,
  /// oder 0, wenn es den Kreis so nicht mehr gibt.
  Future<int> urspruenglicheFestlegen(Iterable<int> ids, {required int urspruenglich}) =>
      _db.transaction(() async {
        final ringe = berichtigungsringe(await _verweise());
        if (!ids.contains(urspruenglich) || !ringe.any((ring) => _dieselben(ring, ids))) {
          return 0;
        }
        return (_db.update(_db.nebenkosteneckdaten)..where((e) => e.id.equals(urspruenglich)))
            .write(const NebenkosteneckdatenCompanion(berichtigtId: Value(null)));
      });
}
