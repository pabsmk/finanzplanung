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
