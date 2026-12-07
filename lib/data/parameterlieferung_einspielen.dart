import 'package:drift/drift.dart';

import '../domain/parameter/parameterlieferung.dart';
import 'db/datenbank.dart';
import 'seed/parameter_seed.dart';
import 'seed/parameterlieferungen.dart';

/// Spielt jede Lieferung ein, die [db] noch nicht hat – genau einmal. Läuft in
/// `beforeOpen` nach dem Nachtragen der Einstellungen. Ein Fehler lässt die
/// Datenbank, wie sie war, und das Öffnen geht weiter.
/// Ohne [lieferungen] gelten alle [parameterlieferungen].
Future<void> spieleParameterlieferungenEin(
  AppDatenbank db, {
  required bool neu,
  List<Parameterlieferung>? lieferungen,
}) async {
  final liste = lieferungen ?? parameterlieferungen;
  if (liste.isEmpty) return;
  try {
    final hoechste = liste.map((l) => l.nummer).reduce((a, b) => a > b ? a : b);
    // Nur lesen: Ist alles eingespielt, bleibt die Datei Byte für Byte, wie sie war.
    if (!neu && await _marke(db, Einstellung.parameterLieferung) >= hoechste) return;
    _pruefe(liste);
    await db.transaction(() async {
      final eingespielt = await _marke(db, Einstellung.parameterLieferung);
      final bestand = [
        for (final z in await db.select(db.parameterwerte).get())
          (schluessel: z.schluessel, jahr: z.gueltigAbJahr, wert: z.wert, hinweis: z.hinweis),
      ];
      final plan = planeLieferung(bestand: bestand, lieferungen: liste, eingespielt: eingespielt);
      for (final n in plan.neu) {
        await db.into(db.parameterwerte).insert(
              ParameterwerteCompanion.insert(
                schluessel: n.schluessel,
                gueltigAbJahr: n.jahr,
                wert: n.wert,
                bezeichnung: n.bezeichnung,
                hinweis: Value(n.hinweis),
              ),
              mode: InsertMode.insertOrIgnore,
            );
      }
      for (final e in plan.ersetzt) {
        // Nur, wenn dort noch genau der gelesene Wert steht.
        await (db.update(db.parameterwerte)
              ..where((p) =>
                  p.schluessel.equals(e.schluessel) &
                  p.gueltigAbJahr.equals(e.jahr) &
                  p.wert.equals(e.alt)))
            .write(ParameterwerteCompanion(wert: Value(e.wert), hinweis: Value(e.hinweis)));
      }
      if (plan.stand != eingespielt) {
        await db.setzeEinstellung(Einstellung.parameterLieferung, '${plan.stand}');
      }
      // Wer die Datenbank gerade anlegt, hat keinen Stand davor, der sich
      // vergleichen ließe – für ihn gibt es keine Übersicht.
      if (neu) {
        await db.setzeEinstellung(Einstellung.parameterLieferungGemeldet, '${plan.stand}');
      }
    });
  } catch (_) {
    // Bis zum nächsten Start rechnet die App mit dem bisherigen Stand.
  }
}

/// Eine Lieferung, die einen Schlüssel für ein Jahr zweimal bringt, ist
/// fehlerhaft – eingespielt wird dann nichts.
void _pruefe(List<Parameterlieferung> liste) {
  for (final l in liste) {
    for (final MapEntry(key: jahr, value: werte) in l.jahre.entries) {
      final schluessel = <String>{};
      for (final w in werte) {
        if (!schluessel.add(w.schluessel)) {
          throw StateError('Lieferung ${l.nummer} bringt ${w.schluessel} für $jahr doppelt');
        }
      }
    }
  }
}

/// Eine Marke als Zahl; fehlt sie oder ist sie nicht zu lesen, gilt 1 – den
/// Stand 2026 hat jede Datenbank seit dem Anlegen.
Future<int> _marke(AppDatenbank db, Einstellung e) async {
  final zeile = await (db.select(db.einstellungen)
        ..where((x) => x.schluessel.equals(e.schluessel)))
      .getSingleOrNull();
  return int.tryParse(zeile?.wert.trim() ?? '') ?? 1;
}
