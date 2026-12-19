import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/konten_repository.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/konten/kontostand.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontotexte.dart';
import 'package:flutter_test/flutter_test.dart';

/// Das geschützte Leerzeichen, das die Formatierer vor „€“ setzen.
const _e = ' €';

KontoZeile _konto(String name, {DateTime? geschlossenAm}) => KontoZeile(
      id: 4,
      name: name,
      art: kontoartTagesgeld,
      inhaber: 'Gemeinsam',
      hauptkonto: false,
      bestand: false,
      geschlossenAm: geschlossenAm,
      position: 3,
      kennung: '',
      notiz: '',
    );

void main() {
  group('Kontotexte', () {
    final tagesgeld = _konto('Tagesgeld Beispielbank');
    final zu = _konto('Karte alt', geschlossenAm: DateTime.utc(2026, 3, 31));

    test('Bewegungen vor dem Anfangsdatum und nach der Schließung', () {
      expect(
        davorText(1874, DateTime.utc(2026)),
        '1.874 Buchungen und Zahlungen dieses Kontos liegen vor dem 01.01.2026. Sie zählen '
        'weiter im Haushalt, aber nicht zum Kontostand.',
      );
      expect(
        davorText(3, DateTime.utc(2026)),
        '3 Buchungen und Zahlungen dieses Kontos liegen vor dem 01.01.2026. Sie zählen weiter '
        'im Haushalt, aber nicht zum Kontostand.',
      );
      expect(
        davorText(1, DateTime.utc(2026, 7)),
        'Eine Buchung oder Zahlung dieses Kontos liegt vor dem 01.07.2026. Sie zählt weiter im '
        'Haushalt, aber nicht zum Kontostand.',
      );
      expect(
        nachSchliessungText(1, DateTime.utc(2026, 3, 31)),
        'Eine Bewegung nach der Schließung am 31.03.2026 zählt weiter zum Kontostand.',
      );
      expect(
        nachSchliessungText(2, DateTime.utc(2026, 3, 31)),
        '2 Bewegungen nach der Schließung am 31.03.2026 zählen weiter zum Kontostand.',
      );
    });

    test('Chip der Abweichungen', () {
      final okt = (datum: DateTime.utc(2026, 10, 31), cent: -1850);
      final aug = (datum: DateTime.utc(2026, 8, 31), cent: 500);
      final sep = (datum: DateTime.utc(2026, 9, 30), cent: -1);
      expect(abweichungChip([okt]), 'Abgleich 31.10. weicht ab (-18,50$_e)');
      expect(abweichungChip([okt, aug]), 'Abgleich 31.08. weicht ab (+5,00$_e) + 1 weiterer');
      expect(
        abweichungChip([okt, sep, aug]),
        'Abgleich 31.08. weicht ab (+5,00$_e) + 2 weitere',
      );
    });

    test('gleiche Abweichung und offene Importzeilen', () {
      expect(
        gleicheAbweichungText(2, -1850, DateTime.utc(2026, 8, 31)),
        'Alle 2 Abgleiche weichen um -18,50$_e ab. Entweder stimmt der Anfangsstand nicht, '
        'oder vor dem 31.08.2026 (erster Abgleich) fehlt eine Bewegung oder steht doppelt.',
      );
      expect(gleicheAbweichungZusatz(0), isNull);
      expect(
        gleicheAbweichungZusatz(1),
        'Dazu steht 1 eingelesener Umsatz bis zum ersten Abgleich noch in der Importliste.',
      );
      expect(
        gleicheAbweichungZusatz(3),
        'Dazu stehen 3 eingelesene Umsätze bis zum ersten Abgleich noch in der Importliste.',
      );
      expect(
        offeneImportzeilenText(1),
        '1 eingelesener Umsatz bis zu diesem Tag ist noch nicht übernommen – die Abweichung '
        'kann daher kommen.',
      );
      expect(
        offeneImportzeilenText(4),
        '4 eingelesene Umsätze bis zu diesem Tag sind noch nicht übernommen – die Abweichung '
        'kann daher kommen.',
      );
    });

    test('Folgen einer Änderung des Anfangsstands', () {
      Anfangsstandfolge folge({
        int cent = -1850,
        int stimmen = 1,
        int vergleichbar = 2,
        int vorAnfang = 0,
      }) =>
          (
            ab: DateTime.utc(2026),
            aenderungCent: cent,
            stimmen: stimmen,
            vergleichbar: vergleichbar,
            vorAnfang: vorAnfang,
          );
      const erster = 'Der rechnerische Stand ändert sich ab 01.01.2026 um -18,50$_e.';
      expect(
        anfangsstandFolgeText(folge()),
        '$erster Danach stimmen 1 von 2 Abgleichen; 0 liegen vor dem Anfangsstand und zählen '
        'nicht mehr.',
      );
      expect(
        anfangsstandFolgeText(folge(stimmen: 0, vergleichbar: 1, vorAnfang: 1)),
        '$erster Danach stimmen 0 von 1 Abgleich; 1 liegt vor dem Anfangsstand und zählt '
        'nicht mehr.',
      );
      expect(anfangsstandFolgeText(folge(stimmen: 0, vergleichbar: 0)), erster);
      expect(
        anfangsstandFolgeText(folge(stimmen: 0, vergleichbar: 0, vorAnfang: 2)),
        '$erster Danach zählt kein Abgleich mehr: 2 liegen vor dem Anfangsstand.',
      );
      expect(
        anfangsstandFolgeText(folge(stimmen: 0, vergleichbar: 0, vorAnfang: 1)),
        '$erster Danach zählt kein Abgleich mehr: 1 liegt vor dem Anfangsstand.',
      );
      expect(
        anfangsstandFolgeText(folge(cent: 1850, vergleichbar: 0, stimmen: 0)),
        'Der rechnerische Stand ändert sich ab 01.01.2026 um +18,50$_e.',
      );
    });

    test('Abweichung im Abgleichdialog', () {
      expect(abweichungText(0), 'stimmt');
      expect(abweichungText(-1850), 'Laut Bank 18,50$_e weniger als gerechnet');
      expect(abweichungText(5509), 'Laut Bank 55,09$_e mehr als gerechnet');
    });

    test('Löschen nicht möglich', () {
      const schliessen = ' Du kannst es stattdessen schließen.';
      expect(
        loeschsperreText(
          tagesgeld,
          const Kontoverweise(
            bestand: false,
            hauptkonto: false,
            buchungen: 23,
            zahlungen: 1,
            abgleiche: 1,
          ),
        ),
        '„Tagesgeld Beispielbank“ lässt sich nicht löschen, weil noch etwas darauf steht: '
        '23 Buchungen, 1 Zahlung, 1 Abgleich. Du kannst es stattdessen schließen.',
      );
      expect(
        loeschsperreText(
          tagesgeld,
          const Kontoverweise(
            bestand: false,
            hauptkonto: false,
            buchungen: 1,
            zahlungen: 1874,
            einlesevorgaenge: 1,
            offeneImportzeilen: 1,
          ),
        ),
        '„Tagesgeld Beispielbank“ lässt sich nicht löschen, weil noch etwas darauf steht: '
        '1 Buchung, 1.874 Zahlungen, 1 Einlesevorgang, 1 offene Importzeile.$schliessen',
      );
      expect(
        loeschsperreText(
          tagesgeld,
          const Kontoverweise(
            bestand: false,
            hauptkonto: false,
            abgleiche: 2,
            einlesevorgaenge: 2,
            offeneImportzeilen: 3,
          ),
        ),
        '„Tagesgeld Beispielbank“ lässt sich nicht löschen, weil noch etwas darauf steht: '
        '2 Abgleiche, 2 Einlesevorgänge, 3 offene Importzeilen.$schliessen',
      );
      expect(
        loeschsperreText(
          tagesgeld,
          const Kontoverweise(bestand: false, hauptkonto: false, zielAusgaben: 1, zielVertraege: 1),
        ),
        '„Tagesgeld Beispielbank“ lässt sich nicht löschen, weil es Zielkonto von 1 Ausgabe '
        'und 1 Vertrag ist.$schliessen',
      );
      expect(
        loeschsperreText(
          tagesgeld,
          const Kontoverweise(bestand: false, hauptkonto: false, vermoegenspositionen: 1),
        ),
        '„Tagesgeld Beispielbank“ lässt sich nicht löschen, weil es mit 1 Vermögensposition '
        'verknüpft ist.$schliessen',
      );
      expect(
        loeschsperreText(
          tagesgeld,
          const Kontoverweise(
            bestand: false,
            hauptkonto: false,
            zielVertraege: 3,
            vermoegenspositionen: 1,
          ),
        ),
        '„Tagesgeld Beispielbank“ lässt sich nicht löschen, weil es Zielkonto von 3 '
        'Verträgen ist. Außerdem ist es mit 1 Vermögensposition verknüpft.$schliessen',
      );
      expect(
        loeschsperreText(
          tagesgeld,
          const Kontoverweise(bestand: false, hauptkonto: false, buchungen: 2, zielAusgaben: 2),
        ),
        '„Tagesgeld Beispielbank“ lässt sich nicht löschen, weil noch etwas darauf steht: '
        '2 Buchungen. Außerdem ist es Zielkonto von 2 Ausgaben.$schliessen',
      );
      expect(
        loeschsperreText(
          tagesgeld,
          const Kontoverweise(
            bestand: false,
            hauptkonto: false,
            buchungen: 2,
            vermoegenspositionen: 2,
          ),
        ),
        '„Tagesgeld Beispielbank“ lässt sich nicht löschen, weil noch etwas darauf steht: '
        '2 Buchungen. Außerdem ist es mit 2 Vermögenspositionen verknüpft.$schliessen',
      );
      expect(
        loeschsperreText(
          tagesgeld,
          const Kontoverweise(
            bestand: false,
            hauptkonto: false,
            buchungen: 2,
            zielAusgaben: 1,
            zielVertraege: 1,
            vermoegenspositionen: 1,
          ),
        ),
        '„Tagesgeld Beispielbank“ lässt sich nicht löschen, weil noch etwas darauf steht: '
        '2 Buchungen. Außerdem ist es Zielkonto von 1 Ausgabe und 1 Vertrag und mit '
        '1 Vermögensposition verknüpft.$schliessen',
      );
      // Ein geschlossenes Konto: kein Rat zum Schließen.
      expect(
        loeschsperreText(
          zu,
          const Kontoverweise(bestand: false, hauptkonto: false, buchungen: 4),
        ),
        '„Karte alt“ lässt sich nicht löschen, weil noch etwas darauf steht: 4 Buchungen.',
      );
      expect(
        loeschsperreText(
          zu,
          const Kontoverweise(bestand: false, hauptkonto: false, vermoegenspositionen: 1),
        ),
        '„Karte alt“ lässt sich nicht löschen, weil es mit 1 Vermögensposition verknüpft ist.',
      );
      // Das Hauptkonto geht der Liste vor.
      expect(
        loeschsperreText(
          _konto('Giro Alltag'),
          const Kontoverweise(bestand: true, hauptkonto: true, buchungen: 12),
        ),
        '„Giro Alltag“ ist dein Hauptkonto. Mach zuerst ein anderes Konto zum Hauptkonto.',
      );
    });

    test('Konto löschen?', () {
      final depot = _konto('Depot neu');
      expect(
        loeschenText(
          depot,
          const Kontoverweise(
            bestand: false,
            hauptkonto: false,
            gegenkontoBuchungen: 2,
            gegenkontoStichworte: 1,
            gegenkontoImportzeilen: 1,
            importverlauf: 4,
          ),
        ),
        '„Depot neu“ wird gelöscht. 2 Buchungen, 1 Stichwort und 1 offene Importzeile nennen '
        'es als Gegenkonto – dort fällt das Gegenkonto weg. 4 Einträge im Importverlauf werden '
        'mitgelöscht.',
      );
      expect(
        loeschenText(
          depot,
          const Kontoverweise(
            bestand: false,
            hauptkonto: false,
            gegenkontoBuchungen: 1,
            importverlauf: 1,
          ),
        ),
        '„Depot neu“ wird gelöscht. 1 Buchung nennt es als Gegenkonto – dort fällt das '
        'Gegenkonto weg. 1 Eintrag im Importverlauf wird mitgelöscht.',
      );
      expect(
        loeschenText(
          depot,
          const Kontoverweise(
            bestand: false,
            hauptkonto: false,
            gegenkontoBuchungen: 1,
            gegenkontoStichworte: 2,
          ),
        ),
        '„Depot neu“ wird gelöscht. 1 Buchung und 2 Stichwörter nennen es als Gegenkonto – '
        'dort fällt das Gegenkonto weg.',
      );
      expect(
        loeschenText(depot, const Kontoverweise(bestand: false, hauptkonto: false)),
        '„Depot neu“ wird gelöscht.',
      );
    });

    test('Warnung beim Schließen', () {
      expect(
        schliessenWarnung(DateTime.utc(2026, 3, 31), -12.90),
        'Der Stand am 31.03.2026 ist -12,90$_e – ein späterer Ausgleich wird nach dem Schließen '
        'nicht mehr eingelesen.',
      );
      expect(
        schliessenWarnung(DateTime.utc(2026, 11, 14), -263.69),
        'Der Stand am 14.11.2026 ist -263,69$_e – ein späterer Ausgleich wird nach dem '
        'Schließen nicht mehr eingelesen.',
      );
    });
  });
}
