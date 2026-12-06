import 'db/datenbank.dart';

/// Eine Zahlung soll auf einen Vertrag oder Kredit gehen, den es nicht gibt.
/// Zahlungen hängen über den Namen an ihrem Ziel – ohne das Ziel wären sie in
/// der App nirgends mehr zu sehen.
class ZahlungszielFehlt implements Exception {
  const ZahlungszielFehlt({required this.kredit, required this.name});

  /// Kredit (`true`) oder Vertrag (`false`).
  final bool kredit;
  final String name;

  @override
  String toString() =>
      kredit ? 'Den Kredit „$name“ gibt es nicht mehr.' : 'Den Vertrag „$name“ gibt es nicht mehr.';
}

/// Wirft [ZahlungszielFehlt], wenn kein Vertrag bzw. Kredit genau [name] heißt.
Future<void> pruefeZahlungsziel(
  AppDatenbank db, {
  required bool kredit,
  required String name,
}) async {
  final treffer = kredit
      ? await (db.select(db.kredite)..where((k) => k.name.equals(name))).get()
      : await (db.select(db.vertraege)..where((v) => v.name.equals(name))).get();
  if (treffer.isEmpty) throw ZahlungszielFehlt(kredit: kredit, name: name);
}
