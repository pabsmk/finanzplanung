import 'package:material_ui/material_ui.dart';

import '../ui/design/thema.dart';
import '../ui/hilfe/updatewaechter.dart';
import '../ui/shell/app_shell.dart';
import '../ui/shell/speicherortpruefung.dart';
import '../ui/termine/benachrichtigungswaechter.dart';

class FinanzplanungApp extends StatelessWidget {
  const FinanzplanungApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Finanzplanung',
      debugShowCheckedModeBanner: false,
      theme: appThema(),
      locale: const Locale('de', 'DE'),
      supportedLocales: const [Locale('de', 'DE')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // Erst wenn feststeht, wo die Datenbank liegt, öffnet die App sie.
      home: const Speicherortpruefung(
        child: Benachrichtigungswaechter(child: Updatewaechter(child: AppShell())),
      ),
    );
  }
}
