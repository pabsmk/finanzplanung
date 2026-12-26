import 'package:drift/drift.dart';

import '../domain/zuschuesse/wohngeldregeln.dart' show wohngeldNeuregelungAb;
import 'db/datenbank.dart';

/// Lesen und Ändern der Eingaben zum Modul Zuschüsse.
class ZuschuesseRepository {
  ZuschuesseRepository(this._db);

  final AppDatenbank _db;

  /// Schlüssel der einen Zeile mit den Angaben.
  static const _id = 1;

  /// Die Angaben; `null`, solange noch nichts gespeichert ist.
  Stream<ZuschussangabenZeile?> beobachteAngaben() =>
      (_db.select(_db.zuschussangaben)..where((z) => z.id.equals(_id))).watchSingleOrNull();

  /// Speichert die Angaben; nicht genannte Felder behalten ihren Wert. Mit
  /// [geprueftAb] gelten Mietenstufe und Freibetrag des Wohngelds zugleich ab
  /// diesem Planjahr als geprüft, siehe [bestaetigeWohngeldangaben].
  Future<void> speichereAngaben(ZuschussangabenCompanion daten, {int? geprueftAb}) async {
    if (geprueftAb != null) _pruefeJahr(geprueftAb);
    await _db.transaction(() async {
      await _db
          .into(_db.zuschussangaben)
          .insertOnConflictUpdate(daten.copyWith(id: const Value(_id)));
      if (geprueftAb != null) await _merkeGeprueft(geprueftAb);
    });
  }

  /// Merkt sich, dass Mietenstufe und Freibetrag für das Planjahr [jahr] geprüft
  /// sind. Vor 2027 gibt es nichts zu bestätigen.
  Future<void> bestaetigeWohngeldangaben(int jahr) async {
    _pruefeJahr(jahr);
    await _merkeGeprueft(jahr);
  }

  Future<void> _merkeGeprueft(int jahr) =>
      _db.setzeEinstellung(Einstellung.wohngeldGeprueftAb, '$jahr');

  static void _pruefeJahr(int jahr) {
    if (jahr < wohngeldNeuregelungAb) {
      throw ArgumentError.value(jahr, 'jahr', 'liegt vor den neuen Wohngeldregeln');
    }
  }
}
