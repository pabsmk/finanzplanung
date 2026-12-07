import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresabschluss_anbieter.dart';
import 'package:flutter_test/flutter_test.dart';

JahrZeile _zeile({bool? steuerVorlaeufig, bool? nebenkostenVorlaeufig}) => JahrZeile(
      jahr: 2025,
      einnahmen: 70000,
      ausgaben: 45000,
      gesamtvermoegen: 40000,
      schulden: 5000,
      steuerErgebnis: 820,
      nebenkostenErgebnis: null,
      zinskosten: 0,
      notiz: '',
      steuerVorlaeufig: steuerVorlaeufig,
      nebenkostenVorlaeufig: nebenkostenVorlaeufig,
    );

void main() {
  test('ein archiviertes Jahr trägt, ob Steuer und Nebenkosten vorläufig sind', () {
    final w = jahreswerteAus(_zeile(steuerVorlaeufig: true, nebenkostenVorlaeufig: false));
    expect((w.steuerVorlaeufig, w.nebenkostenVorlaeufig), (true, false));
    expect((w.steuerErgebnis, w.nebenkostenErgebnis), (820, null));

    final umgekehrt = jahreswerteAus(_zeile(steuerVorlaeufig: false, nebenkostenVorlaeufig: true));
    expect((umgekehrt.steuerVorlaeufig, umgekehrt.nebenkostenVorlaeufig), (false, true));
  });

  test('ohne Kennzeichen – nachgetragen oder vor dem Jahresblatt abgeschlossen – ist nichts '
      'vorläufig', () {
    final w = jahreswerteAus(_zeile());
    expect((w.steuerVorlaeufig, w.nebenkostenVorlaeufig), (false, false));
  });
}
