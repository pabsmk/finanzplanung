import 'package:finanzplanung/data/db/datenbank.dart';

/// Die Spalten, die die Umstellung in alten Zeilen füllt, je Tabelle. Jede
/// andere neue Spalte steht dort leer.
const zugeordneteSpalten = {
  'zaehler': 'objekt_id',
  'nebenkosteneckdaten': 'objekt_id',
  'nebenkostenpositionen': 'eckdaten_id',
};

/// Die id der einzigen Wohnung in [db].
Future<int> ersteWohnung(AppDatenbank db) async =>
    (await db.select(db.objekte).getSingle()).id;
