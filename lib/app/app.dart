import 'package:material_ui/material_ui.dart';

import '../ui/design/thema.dart';
import '../ui/einstellungen/sicherungen_dialog.dart';
import '../ui/einstellungen/sicherungswaechter.dart';
import '../ui/hilfe/updatewaechter.dart';
import '../ui/shell/app_shell.dart';
import '../ui/shell/speicherortpruefung.dart';
import '../ui/shell/startpruefung.dart';
import '../ui/termine/benachrichtigungswaechter.dart';
import '../ui/vermoegen/jahresendwaechter.dart';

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
      // Erst wenn feststeht, wo die Datenbank liegt, öffnet die App sie – und
      // erst wenn sie offen ist, zeigt sie ihren Inhalt, merkt Erinnerungen
      // vor, sucht nach Updates, legt die Sicherung des Tages an und hält zum
      // Jahreswechsel den Stand zum 31.12. fest.
      home: const Speicherortpruefung(
        child: Startpruefung(
          child: Benachrichtigungswaechter(
            child: Updatewaechter(
              child: Sicherungswaechter(
                sicherungenOeffnen: _sicherungenOeffnen,
                child: Jahresendwaechter(child: AppShell()),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Der Weg vom Hinweis auf Schäden zu den Sicherungen.
void _sicherungenOeffnen(BuildContext context) => zeigeSicherungenDialog(context);
