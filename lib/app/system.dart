import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'anbieter.dart';

// Was die App außerhalb ihres Fensters anstößt. Tests ersetzen die Anbieter.

/// Öffnet eine Internetadresse im Standardbrowser. Nur `https` – nichts
/// anderes reicht die App an Windows weiter.
Future<void> _oeffneAdresse(String adresse) async {
  final uri = Uri.tryParse(adresse);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return;
  await Process.start(
    'rundll32',
    ['url.dll,FileProtocolHandler', uri.toString()],
    mode: ProcessStartMode.detached,
  );
}

final adresseOeffnenProvider =
    Provider<Future<void> Function(String adresse)>((ref) => _oeffneAdresse);

/// Zeigt einen Ordner im Explorer.
Future<void> _oeffneOrdner(String ordner) async {
  if (!await Directory(ordner).exists()) return;
  await Process.start('explorer.exe', [ordner], mode: ProcessStartMode.detached);
}

final ordnerOeffnenProvider =
    Provider<Future<void> Function(String ordner)>((ref) => _oeffneOrdner);

/// Ob die App mit dem Installationsprogramm eingerichtet wurde: Dann liegt
/// dessen Deinstallationsprogramm neben der Programmdatei, und ein Update
/// kann die Installation ohne Rückfragen ersetzen.
final installiertProvider = Provider<bool>((ref) {
  final ordner = File(Platform.resolvedExecutable).parent.path;
  return File('$ordner${Platform.pathSeparator}unins000.exe').existsSync();
});

/// Schließt die Datenbank und beendet die App – vor dem Einspielen eines
/// Updates, damit das Installationsprogramm die Dateien ersetzen kann.
final beendenProvider = Provider<Future<void> Function()>((ref) {
  return () async {
    try {
      await ref.read(datenbankProvider).close();
    } catch (_) {
      // Beenden geht vor – auch von einem Startbildschirm aus, auf dem die
      // Datenbank nie geöffnet wurde und schon das Schließen scheitert.
    }
    exit(0);
  };
});
