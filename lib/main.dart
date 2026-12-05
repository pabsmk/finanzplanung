import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'app/benachrichtigungsdienst.dart';
import 'app/version.dart';
import 'app/windows_benachrichtigungen.dart';

Future<void> main(List<String> argumente) async {
  if (argumente.contains(abmeldenSchalter)) {
    // Vom Deinstallationsprogramm gerufen: aufräumen und ohne Fenster enden.
    try {
      await WindowsBenachrichtigungen().abmelden().timeout(const Duration(seconds: 15));
    } catch (_) {
      // Die Deinstallation läuft auch ohne das weiter.
    }
    exit(0);
  }

  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(
      ['Roboto (Schrift)'],
      'Copyright 2011 The Roboto Project Authors (https://github.com/googlefonts/roboto)\n\n'
      'Licensed under the Apache License, Version 2.0 (the "License"); you may not use this '
      'file except in compliance with the License. You may obtain a copy of the License at\n\n'
      'http://www.apache.org/licenses/LICENSE-2.0\n\n'
      'Unless required by applicable law or agreed to in writing, software distributed under '
      'the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF '
      'ANY KIND, either express or implied. See the License for the specific language '
      'governing permissions and limitations under the License.',
    );
  });

  runApp(ProviderScope(
    overrides: [
      // Erinnerungen an Termine laufen über das Info-Center von Windows.
      if (Platform.isWindows)
        benachrichtigungsdienstProvider.overrideWithValue(WindowsBenachrichtigungen()),
    ],
    child: const FinanzplanungApp(),
  ));
}
