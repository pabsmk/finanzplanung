import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/erledigte_termine_repository.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import '../ui/steuerumgebung.dart';

/// Ein Termin als Bezeichnung und Tag.
typedef Zeile = (String, DateTime);

/// Liest die Terminliste an wechselnden Stichtagen, ohne die Anbieter neu zu
/// starten – wie eine App, die über Nacht offen bleibt.
class Terminlauf {
  Terminlauf(this.u);

  final Steuerumgebung u;
  DateTime _heute = tag(2026, 12, 3);

  Future<void> oeffne(
    DateTime stichtag, {
    int vorschau = 12,
    List<Override> dazu = const [],
  }) async {
    await u.db.setzeEinstellung(Einstellung.terminVorschauMonate, '$vorschau');
    _heute = stichtag;
    u.starte(uhr: () => DateTime(_heute.year, _heute.month, _heute.day, 8), dazu: dazu);
    // Hält die Liste offen, solange der Behälter lebt.
    u.container.listen(vormerktermineProvider, (_, _) {});
    u.container.listen(terminlisteProvider, (_, _) {});
    await u.wert(vormerktermineProvider);
  }

  Future<Terminliste> am(DateTime stichtag) {
    _heute = stichtag;
    u.container.invalidate(stichtagProvider);
    return u.wert(terminlisteProvider);
  }

  /// Die Termine der [arten] am [stichtag] in der Reihenfolge der Liste.
  Future<List<Zeile>> zeilen(DateTime stichtag, Set<Terminart> arten) async => [
        for (final t in (await am(stichtag)).termine)
          if (arten.contains(t.eintrag.art)) (t.eintrag.bezeichnung, t.datum),
      ];

  // ---- Daten ----

  Future<int> ausgabe(
    String bezeichnung,
    DateTime? beginn, {
    double betrag = 275,
    String intervall = 'vierteljährlich',
    DateTime? ende,
  }) =>
      u.db.into(u.db.ausgaben).insert(AusgabenCompanion.insert(
            bezeichnung: bezeichnung,
            kategorie: 'Steuern & Abgaben',
            art: 'Fix',
            betrag: betrag,
            intervall: intervall,
            beginn: Value(beginn),
            ende: Value(ende),
          ));

  Future<int> einnahme(
    String bezeichnung, {
    DateTime? beginn,
    DateTime? ende,
    double betrag = 180,
    String intervall = 'monatlich',
  }) =>
      u.db.into(u.db.einnahmen).insert(EinnahmenCompanion.insert(
            bezeichnung: bezeichnung,
            kategorie: 'Kindergeld & Zuschüsse',
            betrag: betrag,
            intervall: intervall,
            beginn: Value(beginn),
            ende: Value(ende),
          ));

  Future<int> bescheid(
    DateTime von,
    DateTime bis, {
    String art = 'wohngeld',
    int? einnahmeId,
  }) =>
      u.db.into(u.db.bewilligungen).insert(BewilligungenCompanion.insert(
            art: art,
            von: Value(von),
            bis: Value(bis),
            betragMonat: const Value(180),
            einnahmeId: Value(einnahmeId),
          ));

  /// Hakt den Termin [eintrag] ab wie der Dialog „Termin erledigt“.
  Future<void> abhaken(Termineintrag eintrag) => ErledigteTermineRepository(u.db).abhaken(
        schluessel: eintrag.schluessel!,
        erledigtAm: _heute,
        bezeichnung: eintrag.bezeichnung,
        bereich: eintrag.bereich,
      );
}
