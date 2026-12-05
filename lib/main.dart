import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'app/benachrichtigungsdienst.dart';
import 'app/windows_benachrichtigungen.dart';

void main() {
  runApp(ProviderScope(
    overrides: [
      // Erinnerungen an Termine laufen über das Info-Center von Windows.
      if (Platform.isWindows)
        benachrichtigungsdienstProvider.overrideWithValue(WindowsBenachrichtigungen()),
    ],
    child: const FinanzplanungApp(),
  ));
}
