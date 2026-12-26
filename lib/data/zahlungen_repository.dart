import 'package:drift/drift.dart';

import '../domain/konten/konten.dart';
import '../domain/konten/kontostand.dart';
import 'belegverweise.dart';
import 'db/datenbank.dart';
import 'konten_repository.dart' show bestandskontoIdLesen;
import 'kredite_repository.dart' show zahlungsartKreditrate, zahlungsartSondertilgung;
import 'vertraege_repository.dart' show zahlungsartVertrag;
import 'zahlungsziel.dart';

/// Die Zahlung [id] gibt es nicht (mehr) – oder nicht mit einer Art der
/// erwarteten Seite.
class ZahlungFehlt implements Exception {
  const ZahlungFehlt(this.id);
  final int id;

  @override
  String toString() => 'Die Zahlung gibt es nicht mehr.';
}

/// Die Werte von `zahlungen.zahlungsart` einer Seite: Vertrag (`kredit ==
/// false`: [zahlungsartVertrag]) bzw. Kredit (`true`: [zahlungsartKreditrate],
/// [zahlungsartSondertilgung]).
List<String> zahlungsartenFuer({required bool kredit}) => kredit
    ? const [zahlungsartKreditrate, zahlungsartSondertilgung]
    : const [zahlungsartVertrag];

/// Die Zahlung als Bewegung auf ihrem Konto.
Kontobewegung kontobewegungAusZahlung(ZahlungZeile z) =>
    (id: z.id, zahlung: true, datum: z.datum, betrag: z.betrag * zahlungsvorzeichen(z.zufluss));

/// Ändern und Löschen erfasster Zahlungen auf Verträge und Kredite. Angelegt
/// werden Zahlungen weiter nur über `zahlungErfassen` der beiden Repositories.
class ZahlungenRepository {
  ZahlungenRepository(this._db);

  final AppDatenbank _db;

  /// Ändert die Zahlung [id]. [kredit] ist die Seite vor und nach der
  /// Änderung – eine Zahlung wandert nie zwischen Vertrag und Kredit.
  ///
  /// [zuordnung] ist der Name des Vertrags bzw. Kredits, [zahlungsart] einer
  /// der Werte aus [zahlungsartenFuer]. Bei [gezahltVon] `null` bleibt der
  /// gespeicherte Wert. [eingang] `true` macht die Zahlung zum Eingang aufs
  /// Konto, `false` nimmt das zurück, `null` lässt es. Das Konto ist
  /// [kontoId]; ohne es behält die Zahlung ihr Konto – eine alte Zeile mit
  /// leerer Kontospalte bekommt das Konto aus der Umstellung, zu dem sie
  /// ohnehin gehört. Ein Steuerbeleg zur Zahlung bleibt mit ihr verbunden, wie
  /// er ist.
  ///
  /// Wirft [ArgumentError] bei einer Art der falschen Seite, bevor es die
  /// Datenbank liest; [ZahlungFehlt], wenn es die Zeile nicht als Zahlung
  /// dieser Seite gibt; [ZahlungszielFehlt], wenn das Ziel fehlt. Fehlen Zeile
  /// und Ziel zugleich, gewinnt [ZahlungFehlt]. Wirft es, ist nichts geändert.
  Future<void> aendern(
    int id, {
    required bool kredit,
    required String zuordnung,
    required String zahlungsart,
    required DateTime datum,
    required double betrag,
    required String notiz,
    String? gezahltVon,
    int? kontoId,
    bool? eingang,
  }) async {
    if (!zahlungsartenFuer(kredit: kredit).contains(zahlungsart)) {
      throw ArgumentError.value(zahlungsart, 'zahlungsart');
    }
    await _db.transaction(() async {
      final alt = await _pruefeZeile(id, kredit: kredit);
      await pruefeZahlungsziel(_db, kredit: kredit, name: zuordnung);
      final bestand = kontoId == null ? await bestandskontoIdLesen(_db) : null;
      final konto =
          kontoId ?? (bestand == null ? alt.kontoId : kontoVon(alt.kontoId, bestand));
      await (_db.update(_db.zahlungen)..where((z) => z.id.equals(id))).write(ZahlungenCompanion(
        datum: Value(datum),
        zahlungsart: Value(zahlungsart),
        zuordnung: Value(zuordnung),
        betrag: Value(betrag),
        notiz: Value(notiz),
        gezahltVon: gezahltVon == null ? const Value.absent() : Value(gezahltVon),
        kontoId: Value(konto),
        zufluss: switch (eingang) {
          null => const Value.absent(),
          true => const Value(true),
          false => const Value(null),
        },
      ));
    });
  }

  /// Löscht die Zahlung [id], wenn sie eine Zahlung der Seite [kredit] ist;
  /// sonst wirft es [ZahlungFehlt] und löscht nichts. Importzeilen bleiben.
  ///
  /// Ein Steuerbeleg zur Zahlung bleibt und zählt weiter, nur seine Verbindung
  /// löst sich; mit [mitBeleg] geht er mit.
  Future<void> loeschen(int id, {required bool kredit, bool mitBeleg = false}) {
    return _db.transaction(() async {
      await _pruefeZeile(id, kredit: kredit);
      if (mitBeleg) {
        await loescheBelegeZuIn(_db, zahlungen: [id]);
      } else {
        await loeseBelegeIn(_db, zahlungen: [id]);
      }
      await (_db.delete(_db.zahlungen)..where((z) => z.id.equals(id))).go();
    });
  }

  /// Wirft [ZahlungFehlt], wenn es die Zeile [id] nicht gibt oder ihre
  /// gespeicherte Art nicht zur Seite [kredit] gehört; sonst die gelesene Zeile.
  Future<ZahlungZeile> _pruefeZeile(int id, {required bool kredit}) async {
    final zeile =
        await (_db.select(_db.zahlungen)..where((z) => z.id.equals(id))).getSingleOrNull();
    if (zeile == null || !zahlungsartenFuer(kredit: kredit).contains(zeile.zahlungsart)) {
      throw ZahlungFehlt(id);
    }
    return zeile;
  }
}
