import 'dart:convert';
import 'dart:io';

/// Zugriff auf die aus der Original-Finanzmappe exportierten Tabellen
/// (`test/fixtures/finanzmappe.json`, erzeugt von `tool/finanzmappe_export.py`).
///
/// Die Datei enthält neben den Eingaben auch die von Excel berechneten
/// Spalten – sie sind die Sollwerte, gegen die die Dart-Logik geprüft wird.
class Finanzmappe {
  Finanzmappe._(this._json);

  factory Finanzmappe.laden() => Finanzmappe._(
        jsonDecode(File('test/fixtures/finanzmappe.json').readAsStringSync())
            as Map<String, dynamic>,
      );

  final Map<String, dynamic> _json;

  /// Stichtag, zu dem Excel die berechneten Werte ermittelt hat.
  DateTime get stichtag => datumAus(_json['stichtag'])!;

  int get planjahr => (_json['planjahr'] as num).toInt();

  /// Wert eines benannten Excel-Bereichs, z. B. `Warnfrist`.
  Object? name(String name) => (_json['namen'] as Map<String, dynamic>)[name]['wert'];

  /// Ein Bereich, der in der Mappe keine Excel-Tabelle ist: `tilgungsplan`
  /// (Blatt Tilgungsplan) oder `kreditaufteilung` (Blatt Kredite, Zeilen 15–19).
  dynamic bereich(String name) => (_json['bereiche'] as Map<String, dynamic>)[name];

  /// Zeilen einer Excel-Tabelle, z. B. `tblVertraege`.
  List<Map<String, dynamic>> zeilen(String tabelle) =>
      ((_json['tabellen'] as Map<String, dynamic>)[tabelle]['zeilen'] as List)
          .cast<Map<String, dynamic>>();
}

/// Wandelt `"2026-12-03"` in einen Kalendertag; leere Zellen ergeben `null`.
DateTime? datumAus(Object? wert) {
  if (wert == null || wert == '') return null;
  final d = DateTime.parse(wert as String);
  return DateTime.utc(d.year, d.month, d.day);
}
