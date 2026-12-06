import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Öffnet den Ordner-Dialog von Windows für den Speicherort der Daten.
/// `null`, wenn der Nutzer abbricht.
Future<String?> waehleOrdner() async {
  final ordner = await FilePicker.pickDirectory(dialogTitle: 'Ordner für die Daten wählen');
  return ordner == null ? null : ordnerpfad(ordner);
}

/// Der Pfad eines gewählten Ordners, wie ihn der Explorer zeigt: ohne
/// Trennzeichen am Ende – außer beim Stammordner eines Laufwerks (`D:\`).
String ordnerpfad(Uri ordner, {bool? windows}) {
  final unterWindows = windows ?? Platform.isWindows;
  final trenner = unterWindows ? r'\' : '/';
  final stamm = unterWindows ? 3 : 1;
  var pfad = ordner.toFilePath(windows: unterWindows);
  while (pfad.length > stamm && pfad.endsWith(trenner)) {
    pfad = pfad.substring(0, pfad.length - 1);
  }
  return pfad;
}

/// Die Ordnerauswahl für den Speicherort. Tests ersetzen den Dialog des
/// Betriebssystems durch einen festen Ordner.
final ordnerwahlProvider = Provider<Future<String?> Function()>((ref) => waehleOrdner);

/// Öffnet den Ordner-Dialog von Windows für den zweiten Ordner der
/// Sicherungen. `null`, wenn der Nutzer abbricht.
Future<String?> waehleSicherungsordner() async {
  final ordner = await FilePicker.pickDirectory(dialogTitle: 'Ordner für die Sicherungen wählen');
  return ordner == null ? null : ordnerpfad(ordner);
}

/// Die Ordnerauswahl für den zweiten Ordner der Sicherungen. Tests ersetzen
/// den Dialog des Betriebssystems durch einen festen Ordner.
final sicherungsordnerwahlProvider =
    Provider<Future<String?> Function()>((ref) => waehleSicherungsordner);

/// Öffnet den Datei-Dialog von Windows für eine Sicherung, die zurückgeholt
/// werden soll, und nennt ihren Pfad; `null`, wenn der Nutzer abbricht. Der
/// Dialog beginnt in [startordner]. Die Datei wird hier nicht gelesen.
Future<String?> waehleSicherungsdatei(String? startordner) async {
  final datei = await FilePicker.pickFile(
    dialogTitle: 'Sicherung wählen',
    initialDirectory: startordner,
    type: FileType.custom,
    allowedExtensions: const ['sqlite'],
  );
  return datei?.path;
}

/// Die Dateiauswahl für „Aus Datei wiederherstellen …“. Tests ersetzen den
/// Dialog des Betriebssystems durch eine feste Datei.
final sicherungsdateiwahlProvider =
    Provider<Future<String?> Function(String? startordner)>((ref) => waehleSicherungsdatei);
