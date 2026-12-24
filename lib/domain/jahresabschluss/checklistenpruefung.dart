import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../konten/kontensumme.dart';
import 'abrechnungsvorschlaege.dart';

/// Ein Zähler, so wie die Checkliste ihn braucht.
typedef ChecklistenZaehler = ({int id, String name, bool istVorrat, DateTime? abrechnungsbeginn});

/// Was die App zu einer Aufgabe der Checkliste aus den Daten abliest.
class Aufgabenbefund {
  const Aufgabenbefund({required this.erkannt, required this.text});

  /// Die Aufgabe zählt als erledigt, ohne dass ein Haken gesetzt ist.
  final bool erkannt;

  /// Ersetzt in der Zeile den Hinweis.
  final String text;
}

/// Erkennen und Ausblenden der Checkliste – gerechnet, nie gespeichert.
class Checklistenpruefung {
  const Checklistenpruefung({required this.befunde, required this.ausgeblendet});

  /// Kein Befund, nichts erkannt, nichts ausgeblendet.
  static const leer = Checklistenpruefung(befunde: {}, ausgeblendet: {});

  /// Schlüssel der Aufgabe → Befund.
  final Map<String, Aufgabenbefund> befunde;

  /// Schlüssel der Aufgabe → Grund, z. B. „keine Zähler“; in der Reihenfolge
  /// „keine Zähler“, „keine Kredite“, „nichts im Vermögen“.
  final Map<String, String> ausgeblendet;
}

/// Prüft die Checkliste zum Wechsel von [jahr] auf [jahr] + 1.
///
/// „Zum Jahresende“ heißt vom 24.12. bis zum 07.01. – ein enges Fenster, damit
/// eine Ablesung im November nicht als Jahresablesung gilt. Aufgaben nach dem
/// Abschluss bekommen erst einen Befund, wenn [jahr] abgeschlossen ist
/// ([planjahr] > [jahr]) und [stichtag] im neuen Jahr liegt: Bei einem Abschluss
/// im Dezember läuft das Abrechnungsjahr noch, und der Anfangssaldo eines
/// nachgetragenen Jahres gehört nicht zu diesem Wechsel.
///
/// [dezemberstand] ist der Vermögensstand zum 31.12. von [jahr],
/// [letzteBuchungImDezember] die jüngste Buchung im Dezember, [kontostandIst]
/// der Kontostand laut Auszug der Zeile [jahr] der Mehrjahresübersicht und
/// [parameterFolgejahr] der Stand der Parameter für [jahr] + 1 – `null`, wenn
/// er nicht bekannt ist; dann bekommt die Aufgabe keinen Befund.
///
/// [kontenvergleich] ist der Vergleich des [anfangssaldo] mit der Summe der
/// geführten Konten am 31.12. von [jahr] (`anfangssaldoVergleich`). Steht die
/// Summe fest, gilt für den Anfangssaldo derselbe Vergleich wie im Jahresplan:
/// gleich heißt erkannt, eine Abweichung lässt die Aufgabe offen und nennt die
/// Summe der Konten. Sonst – kein Vergleich, fehlende Anfangsstände oder
/// `null` – vergleicht die Checkliste ihn mit [kontostandIst]; fehlt einer der
/// beiden, hat die Aufgabe keinen Befund.
///
/// [steuerposten] sind die Nummern der einmaligen Posten zu einem
/// Steuerbescheid. Sie wiederholen sich nicht und brauchen deshalb keinen
/// Nachfolger im neuen Jahr.
Checklistenpruefung pruefeCheckliste({
  required int jahr,
  required int planjahr,
  required DateTime stichtag,
  required List<ChecklistenZaehler> zaehler,
  required List<({int zaehlerId, DateTime datum})> ablesungen,
  required bool etwasFestzuhalten,
  required bool hatKredite,
  required ({DateTime? automatischAm})? dezemberstand,
  required DateTime? letzteBuchungImDezember,
  required double? anfangssaldo,
  required double? kontostandIst,
  required List<AbrechnungVorlage> abrechnungen,
  required ({int anzahl, int vorlaeufig})? parameterFolgejahr,
  Anfangssaldovergleich? kontenvergleich,
  Set<int> steuerposten = const {},
}) {
  final heute = nurDatum(stichtag);
  final folgejahr = jahr + 1;
  final fensterAb = DateTime.utc(jahr, 12, 24);
  final fensterBis = DateTime.utc(folgejahr, 1, 7);
  final jahresende = DateTime.utc(jahr, 12, 31);
  final neuesJahr = DateTime.utc(folgejahr);
  final nachAbschluss = planjahr > jahr && !heute.isBefore(neuesJahr);

  final befunde = <String, Aufgabenbefund>{};
  final ausgeblendet = <String, String>{};
  void erkannt(String schluessel, String text) =>
      befunde[schluessel] = Aufgabenbefund(erkannt: true, text: text);
  void offen(String schluessel, String text) =>
      befunde[schluessel] = Aufgabenbefund(erkannt: false, text: text);

  if (!heute.isBefore(neuesJahr)) {
    offen(
      'buchungen',
      letzteBuchungImDezember == null
          ? 'Noch keine Buchung im Dezember $jahr'
          : 'Letzte Buchung im Dezember: ${datumText(letzteBuchungImDezember)}',
    );
  }

  if (zaehler.isEmpty) {
    ausgeblendet['zaehlerstaende'] = 'keine Zähler';
    ausgeblendet['zaehler'] = 'keine Zähler';
  } else {
    bool imFenster(DateTime d) => !d.isBefore(fensterAb) && !d.isAfter(fensterBis);
    final abgelesen = {
      for (final a in ablesungen)
        if (imFenster(nurDatum(a.datum))) a.zaehlerId,
    };
    final fehlen = [for (final z in zaehler) if (!abgelesen.contains(z.id)) z];
    if (fehlen.isEmpty) {
      erkannt(
        'zaehlerstaende',
        zaehler.length == 1
            ? 'Ablesung zum Jahresende beim Zähler'
            : 'Ablesung zum Jahresende bei allen ${zaehler.length} Zählern',
      );
    } else if (!heute.isBefore(fensterAb)) {
      offen('zaehlerstaende', 'Fehlt noch${_namen(fehlen, zaehler.length)}');
    }

    // Ein Vorrat hat kein Abrechnungsjahr.
    final mitAbrechnung = [for (final z in zaehler) if (!z.istVorrat) z];
    if (nachAbschluss && mitAbrechnung.isNotEmpty) {
      final ohne = [
        for (final z in mitAbrechnung)
          if (z.abrechnungsbeginn == null || !edate(z.abrechnungsbeginn!, 12).isAfter(heute)) z,
      ];
      if (ohne.isEmpty) {
        erkannt('zaehler', 'Abrechnungsjahr bei allen Zählern aktuell');
      } else {
        offen('zaehler', 'Abrechnung fehlt${_namen(ohne, mitAbrechnung.length)}');
      }
    }
  }

  if (!hatKredite) ausgeblendet['kredite'] = 'keine Kredite';

  if (!etwasFestzuhalten) {
    ausgeblendet['vermoegensstaende'] = 'nichts im Vermögen';
  } else if (dezemberstand != null) {
    final automatisch = dezemberstand.automatischAm;
    if (automatisch == null) {
      erkannt('vermoegensstaende', 'Stand zum 31.12.$jahr festgehalten');
    } else {
      offen(
        'vermoegensstaende',
        'Von der App am ${datumText(automatisch)} festgehalten – noch prüfen',
      );
    }
  } else if (!heute.isBefore(jahresende)) {
    offen('vermoegensstaende', 'Noch kein Stand zum 31.12.$jahr');
  }

  if (nachAbschluss) {
    if (kontenvergleich is AnfangssaldoGleich) {
      erkannt('anfangssaldo', 'Gleich der Summe deiner Konten am 31.12.$jahr');
    } else if (kontenvergleich is AnfangssaldoWeichtAb) {
      offen(
        'anfangssaldo',
        'Weicht von der Summe deiner Konten ab (${euro(kontenvergleich.summe)})',
      );
    } else if (anfangssaldo != null && kontostandIst != null) {
      if ((anfangssaldo - kontostandIst).abs() < 0.005) {
        erkannt('anfangssaldo', 'Gleich dem Kontostand laut Auszug vom 31.12.$jahr');
      } else {
        offen('anfangssaldo', 'Weicht vom Kontostand laut Auszug ab (${euro(kontostandIst)})');
      }
    }

    final imPlan = [
      for (final v in abrechnungsvorschlaege(abrechnungen, jahr, ohne: steuerposten))
        if (v.vorlage.beruecksichtigen) v,
    ];
    final fehlend = imPlan.where((v) => v.vorausgewaehlt).length;
    if (imPlan.isNotEmpty && fehlend == 0) {
      erkannt(
        'abrechnungen',
        imPlan.length == 1
            ? 'Einmaliger Posten aus $jahr für $folgejahr eingetragen'
            : 'Alle ${imPlan.length} einmaligen Posten aus $jahr für $folgejahr eingetragen',
      );
    } else if (fehlend > 0) {
      offen('abrechnungen', '$fehlend aus $jahr noch nicht für $folgejahr eingetragen');
    }

    if (parameterFolgejahr case (:final anzahl, :final vorlaeufig)) {
      if (vorlaeufig > 0) {
        offen(
          'parameter',
          vorlaeufig == 1
              ? 'Für $folgejahr ist 1 Wert vorläufig'
              : 'Für $folgejahr sind $vorlaeufig Werte vorläufig',
        );
      } else if (anzahl > 0) {
        erkannt('parameter', 'Werte für $folgejahr eingetragen, keiner vorläufig');
      } else {
        offen('parameter', 'Für $folgejahr sind noch keine Werte eingetragen');
      }
    }
  }

  // Die Gründe stehen in fester Reihenfolge, wie die Fußzeile sie nennt.
  const reihenfolge = ['zaehlerstaende', 'zaehler', 'kredite', 'vermoegensstaende'];
  return Checklistenpruefung(
    befunde: befunde,
    ausgeblendet: {
      for (final s in reihenfolge) s: ?ausgeblendet[s],
    },
  );
}

/// „: Gas, Strom“ für bis zu drei Zähler, alphabetisch; bei mehr „ bei 4 von 6
/// Zählern“.
String _namen(List<ChecklistenZaehler> fehlen, int alle) {
  if (fehlen.length > 3) return ' bei ${fehlen.length} von $alle Zählern';
  final namen = [for (final z in fehlen) z.name]
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return ': ${namen.join(', ')}';
}
