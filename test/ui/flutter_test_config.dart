import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lädt für alle Oberflächentests die Schrift der App. Ohne sie rechnet
/// Flutter im Test mit einer Ersatzschrift aus lauter gleich breiten
/// Quadraten – Texte wären viel breiter als in der App, und die Tests
/// könnten nicht prüfen, ob das Layout wirklich passt.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final roboto = FontLoader('Roboto');
  for (final schnitt in ['Regular', 'Medium', 'Bold']) {
    final bytes = File('assets/fonts/Roboto-$schnitt.ttf').readAsBytesSync();
    roboto.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await roboto.load();
  await testMain();
}
