// Farbe und Wort der Dringlichkeit und der Chip der Karte „Nächste Termine“.
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/ui/termine/terminstatus.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:flutter_test/flutter_test.dart';

final stichtag = DateTime.utc(2026, 12, 3);

/// Der Tag [n] Tage nach dem Stichtag (negativ: davor).
DateTime am(int n) => DateTime.utc(2026, 12, 3 + n);

Termin termin(Termineintrag eintrag) =>
    berechneTermine(stichtag: stichtag, horizontMonate: 24, eintraege: [eintrag]).termine.single;

Termin eigener(int tage) => termin(Termineintrag.eigener(
      id: 1,
      datum: am(tage),
      termin: 'Rauchmelder prüfen',
      bereich: 'Wohnen',
    ));

Termin beitrag(int tage, {required int toleranzTage}) => termin(Termineintrag.beitragFaellig(
      vertragId: 1,
      vertrag: 'Kfz-Versicherung',
      betrag: 540,
      datum: am(tage),
      toleranzTage: toleranzTage,
    ));

void main() {
  group('dringlichkeitsstatus', () {
    test('jede Dringlichkeit mit Farbe und Wort der Terminliste', () {
      expect({for (final d in Dringlichkeit.values) d: dringlichkeitsstatus(d)}, {
        Dringlichkeit.ueberfaellig: (StatusTyp.kritisch, 'Überfällig'),
        Dringlichkeit.dringend: (StatusTyp.warnung, 'Dringend'),
        Dringlichkeit.bald: (StatusTyp.info, 'Bald'),
        Dringlichkeit.geplant: (StatusTyp.neutral, 'Geplant'),
      });
    });
  });

  group('terminkartenchip', () {
    test('überfällig: Chip „Überfällig“ in Rot, der Tooltip nennt den Abstand', () {
      expect(terminkartenchip(eigener(-19)),
          (typ: StatusTyp.kritisch, text: 'Überfällig', tooltip: 'vor 19 Tagen'));
      expect(terminkartenchip(eigener(-1)),
          (typ: StatusTyp.kritisch, text: 'Überfällig', tooltip: 'gestern'));
    });

    test('sonst nennt der Chip den Abstand und der Tooltip das Statuswort', () {
      expect(terminkartenchip(eigener(0)),
          (typ: StatusTyp.warnung, text: 'heute', tooltip: 'Dringend'));
      expect(terminkartenchip(eigener(1)),
          (typ: StatusTyp.warnung, text: 'morgen', tooltip: 'Dringend'));
      expect(terminkartenchip(eigener(28)),
          (typ: StatusTyp.warnung, text: 'in 28 Tagen', tooltip: 'Dringend'));
      expect(terminkartenchip(eigener(30)),
          (typ: StatusTyp.warnung, text: 'in 30 Tagen', tooltip: 'Dringend'));
      expect(terminkartenchip(eigener(31)),
          (typ: StatusTyp.info, text: 'in 31 Tagen', tooltip: 'Bald'));
      expect(terminkartenchip(eigener(90)),
          (typ: StatusTyp.info, text: 'in 90 Tagen', tooltip: 'Bald'));
      expect(terminkartenchip(eigener(91)),
          (typ: StatusTyp.neutral, text: 'in 91 Tagen', tooltip: 'Geplant'));
      expect(terminkartenchip(eigener(200)),
          (typ: StatusTyp.neutral, text: 'in 200 Tagen', tooltip: 'Geplant'));
    });

    test('„Beitrag fällig“ in der Toleranz: Abstand in Gelb, danach „Überfällig“', () {
      expect(terminkartenchip(beitrag(-1, toleranzTage: 7)),
          (typ: StatusTyp.warnung, text: 'gestern', tooltip: 'Dringend'));
      expect(terminkartenchip(beitrag(-3, toleranzTage: 7)),
          (typ: StatusTyp.warnung, text: 'vor 3 Tagen', tooltip: 'Dringend'));
      expect(terminkartenchip(beitrag(-7, toleranzTage: 7)),
          (typ: StatusTyp.warnung, text: 'vor 7 Tagen', tooltip: 'Dringend'));
      expect(terminkartenchip(beitrag(-8, toleranzTage: 7)),
          (typ: StatusTyp.kritisch, text: 'Überfällig', tooltip: 'vor 8 Tagen'));
      expect(terminkartenchip(beitrag(-1, toleranzTage: 0)),
          (typ: StatusTyp.kritisch, text: 'Überfällig', tooltip: 'gestern'));
    });
  });
}
