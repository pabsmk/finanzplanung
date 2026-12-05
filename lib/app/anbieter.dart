import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/excel/datum.dart';
import '../data/db/datenbank.dart';
import 'speicherort.dart';

/// Kennt den Datenordner und zieht die Datenbank um.
final speicherortdienstProvider = Provider<Speicherortdienst>((ref) => Speicherortdienst());

/// Der Ordner, in dem die Datenbank liegt.
final speicherortProvider = FutureProvider<Speicherort>(
  (ref) => ref.watch(speicherortdienstProvider).aktuell(),
);

/// Die lokale Datenbank der App im Datenordner. In Tests durch eine Datenbank
/// im Arbeitsspeicher ersetzt. Nach einem Wechsel des Datenordners werden
/// [speicherortProvider] und dieser Anbieter verworfen: Die App öffnet die
/// Datenbank am neuen Ort, und alles, was aus ihr stammt, lädt neu.
final datenbankProvider = Provider<AppDatenbank>((ref) {
  final dienst = ref.watch(speicherortdienstProvider);
  final db = AppDatenbank.standard(ordner: () async {
    final ort = await dienst.aktuell();
    // Sonst legte SQLite im gewählten Ordner still eine leere Datenbank an.
    if (ort.fehlt) throw StateError('Im Ordner ${ort.ordner} liegt keine Datenbank.');
    return ort.ordner;
  });
  ref.onDispose(db.close);
  return db;
});

/// Stichtag aller Berechnungen – der heutige Tag, wie `HEUTE()` in der
/// Finanzmappe. In Tests auf ein festes Datum gesetzt.
final stichtagProvider = Provider<DateTime>((ref) => heute());

/// Alle Einstellungen als Schlüssel → Wert, siehe [Einstellung].
final einstellungenProvider = StreamProvider<Map<String, String>>((ref) {
  final db = ref.watch(datenbankProvider);
  return db
      .select(db.einstellungen)
      .watch()
      .map((zeilen) => {for (final z in zeilen) z.schluessel: z.wert});
});

/// Das in den Einstellungen gewählte Planjahr; `null`, solange sie laden.
final planjahrProvider = Provider<int?>((ref) {
  final wert = ref.watch(einstellungenProvider).value?[Einstellung.planjahr.schluessel];
  return wert == null ? null : int.tryParse(wert);
});

/// Zahlungsintervalle (Name → Zahlungen pro Jahr), häufigste zuerst.
final intervalleProvider = StreamProvider<Map<String, int>>((ref) {
  final db = ref.watch(datenbankProvider);
  final abfrage = db.select(db.intervalle)
    ..orderBy([(i) => OrderingTerm(expression: i.zahlungenProJahr, mode: OrderingMode.desc)]);
  return abfrage.watch().map((zeilen) => {for (final z in zeilen) z.intervall: z.zahlungenProJahr});
});

/// Werte einer Auswahlliste, z. B. `Listen.kategorienAusgaben`, in der
/// hinterlegten Reihenfolge. Änderungen in den Einstellungen kommen sofort an.
final listenwerteProvider = StreamProvider.family<List<String>, String>((ref, liste) {
  final db = ref.watch(datenbankProvider);
  final abfrage = db.select(db.listenwerte)
    ..where((l) => l.liste.equals(liste))
    ..orderBy([(l) => OrderingTerm(expression: l.position)]);
  return abfrage.watch().map((zeilen) => [for (final z in zeilen) z.wert]);
});

/// Die beiden Personen des Haushalts in der Reihenfolge Person 1, Person 2.
final personenProvider = StreamProvider<List<PersonZeile>>((ref) {
  final db = ref.watch(datenbankProvider);
  return (db.select(db.personen)..orderBy([(p) => OrderingTerm(expression: p.person)])).watch();
});

/// Alle Zahlungen auf Verträge und Kredite – der Jahresplan zählt sie zu den
/// Ist-Ausgaben.
final alleZahlungenProvider = StreamProvider<List<ZahlungZeile>>(
  (ref) {
    final db = ref.watch(datenbankProvider);
    return db.select(db.zahlungen).watch();
  },
);
