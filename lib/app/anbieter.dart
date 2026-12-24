import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/excel/datum.dart';
import '../data/db/datenbank.dart';
import '../domain/sicherung/sicherungshinweis.dart';
import 'benachrichtigungsdienst.dart' show uhrProvider;
import 'speicherort.dart';

/// Kennt den Datenordner und zieht die Datenbank um. Wann etwas geschieht –
/// für Namen beiseitegelegter Dateien und das Alter von Resten –, sagt die Uhr
/// der App.
final speicherortdienstProvider = Provider<Speicherortdienst>(
  (ref) => Speicherortdienst(uhr: () => ref.read(uhrProvider)()),
);

/// Der Ordner, in dem die Datenbank liegt.
final speicherortProvider = FutureProvider<Speicherort>(
  (ref) => ref.watch(speicherortdienstProvider).aktuell(),
);

/// Die lokale Datenbank der App im Datenordner. In Tests durch eine Datenbank
/// im Arbeitsspeicher ersetzt. Nach einem Wechsel des Datenordners werden
/// [speicherortProvider] und dieser Anbieter verworfen: Die App öffnet die
/// Datenbank am neuen Ort, und alles, was aus ihr stammt, lädt neu. Den
/// heutigen Tag für Einstellungen, die beim Öffnen entstehen, sagt die Uhr der
/// App.
final datenbankProvider = Provider<AppDatenbank>((ref) {
  final dienst = ref.watch(speicherortdienstProvider);
  final db = AppDatenbank.standard(uhr: () => ref.read(uhrProvider)(), ordner: () async {
    final ort = await dienst.aktuell();
    // Sonst legte SQLite im gewählten Ordner still eine leere Datenbank an.
    if (ort.fehlt) throw StateError('Im Ordner ${ort.ordner} liegt keine Datenbank.');
    // Und einer Datenbank aus einer neueren Version setzte das Öffnen den
    // Stand zurück.
    if (ort.zuNeu) {
      throw StateError(
        'Die Datenbank in ${ort.ordner} stammt von einer neueren Version der App.',
      );
    }
    return ort.ordner;
  });
  ref.onDispose(db.close);
  return db;
});

/// So lange nach Mitternacht erneuert sich der Stichtag: Ein Zeitgeber, der
/// eine Spur zu früh käme, sähe noch den alten Tag.
const stichtagNachlauf = Duration(seconds: 1);

/// Zeit von [jetzt] bis kurz nach dem nächsten Tageswechsel. Gerechnet wird
/// in der Zeit von [jetzt] selbst – Ortszeit wie bei der Uhr der App, sonst
/// UTC –, denn dessen Kalendertag ist der Stichtag. Mit der Mitternacht der
/// anderen Zeit läge der Wechsel für eine Uhr in UTC schon hinter ihr, und der
/// Zeitgeber käme ohne Pause immer wieder.
Duration bisTageswechsel(DateTime jetzt) {
  final morgen = jetzt.isUtc
      ? DateTime.utc(jetzt.year, jetzt.month, jetzt.day + 1)
      : DateTime(jetzt.year, jetzt.month, jetzt.day + 1);
  return morgen.difference(jetzt) + stichtagNachlauf;
}

/// Stichtag aller Berechnungen – der heutige Tag, wie `HEUTE()` in der
/// Finanzmappe. Erneuert sich kurz nach Mitternacht von selbst; alles, was an
/// ihm hängt, rechnet dann neu. Nach Standby oder verstellter Uhr zieht ihn
/// der Benachrichtigungswaechter nach. In Tests auf ein festes Datum gesetzt –
/// dann läuft hier nichts, auch kein Zeitgeber.
final stichtagProvider = Provider<DateTime>((ref) {
  final jetzt = ref.watch(uhrProvider)();
  final zeitgeber = Timer(bisTageswechsel(jetzt), ref.invalidateSelf);
  ref.onDispose(zeitgeber.cancel);
  return nurDatum(jetzt);
});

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

/// Das Planjahr in den Einstellungen ist keine Zahl. [wert] ist der
/// gespeicherte Text; `null`, wenn der Eintrag fehlt.
class PlanjahrUnlesbar implements Exception {
  const PlanjahrUnlesbar(this.wert);

  final String? wert;

  @override
  String toString() {
    final w = wert;
    final genannt = w == null || w.trim().isEmpty ? '' : ' „$w“';
    return 'Das Planjahr$genannt in den Einstellungen ist nicht lesbar. Trag es unter '
        '„Einstellungen › Allgemein“ neu ein.';
  }
}

/// Wie es um die Sicherung im zweiten Ordner steht; `null`, wenn keiner
/// gewählt ist, die Einstellungen noch laden oder die App ihn nicht benutzt,
/// weil der Datenordner fest vorgegeben ist – dann warnt auch nichts, dass
/// dort keine Sicherung mehr ankommt.
final zweitordnerstandProvider = Provider<Zweitordnerstand?>((ref) {
  final werte = ref.watch(einstellungenProvider).value;
  if (werte == null || ref.watch(speicherortdienstProvider).festVorgegeben) return null;
  return zweitordnerstand(
    ordner: werte[Einstellung.sicherungZweitordner.schluessel] ?? '',
    zuletzt: werte[Einstellung.sicherungZweitordnerZuletzt.schluessel] ?? '',
    stichtag: ref.watch(stichtagProvider),
  );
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

/// Wartet auf [quellen]: Es entscheidet die erste Quelle in der Reihenfolge der
/// Liste, die einen Fehler hat oder noch lädt – mit Fehler ist das Ergebnis
/// [AsyncError] mit diesem Fehler, beim Laden [AsyncLoading]. Haben alle einen
/// Wert (auch bei leerer Liste), ist es `null`, und der Aufrufer rechnet.
AsyncValue<T>? nochNicht<T>(List<AsyncValue<Object?>> quellen) {
  for (final quelle in quellen) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return AsyncLoading<T>();
  }
  return null;
}

/// Wie [nochNicht], lädt aber auch, solange eine der [quellen] neu lädt: Ihr
/// alter Wert gehört nach dem Wiederherstellen oder einem Ordnerwechsel zur
/// vorigen Datenbank. Für alles, wonach geschrieben wird.
AsyncValue<T>? nochNichtFrisch<T>(List<AsyncValue<Object?>> quellen) =>
    nochNicht<T>(quellen) ?? (quellen.any((q) => q.isLoading) ? AsyncLoading<T>() : null);
