import '../../core/excel/datum.dart';
import 'zaehler.dart';

/// Die Ablesung am Tag vor dem Abrechnungsbeginn. Wurde der Zähler an dem Tag
/// getauscht, ist `neuerStand` der Anfangsstand des neuen.
typedef Vortagsablesung = ({double stand, double? neuerStand});

/// Spielraum für Gleitkomma beim Vergleich zweier Stände.
const _toleranz = 1e-9;

bool _gleich(double? a, double? b) =>
    a == null || b == null ? a == b : (a - b).abs() <= _toleranz;

/// Der Stand, mit dem es am Tag danach weitergeht: der des neuen Zählers,
/// sonst [endstand] der Abrechnung bis zu diesem Tag, sonst der abgelesene.
///
/// Der Endstand geht dem abgelesenen vor, weil das neue Jahr mit ihm begonnen
/// hat; beide dürfen voneinander abweichen.
double? wirksamerStand(Vortagsablesung? ablesung, double? endstand) =>
    ablesung?.neuerStand ?? endstand ?? ablesung?.stand;

/// Der Stand bei Beginn, nachdem sich die Ablesung am Vortag geändert hat;
/// `null`: Er bleibt. [endstand] ist der der Abrechnung bis zum Vortag.
double? mitgezogenerBeginn({
  required double? standBeiBeginn,
  required Vortagsablesung? vorher,
  required Vortagsablesung? nachher,
  required double? endstand,
}) {
  if (standBeiBeginn == null) return null;
  // Wer nur Notiz oder Ablesart ändert, ändert keinen Beginn.
  if (_gleich(vorher?.stand, nachher?.stand) && _gleich(vorher?.neuerStand, nachher?.neuerStand)) {
    return null;
  }
  final danach = wirksamerStand(nachher, endstand);
  if (danach == null || _gleich(standBeiBeginn, danach)) return null;
  if (_gleich(standBeiBeginn, wirksamerStand(vorher, endstand))) return danach;
  // Ein nachgetragener Tausch: Der Beginn kann auch vom abgelesenen Stand des
  // alten Zählers stammen statt vom Endstand der Abrechnung.
  if (nachher?.neuerStand != null &&
      (_gleich(standBeiBeginn, vorher?.stand) || _gleich(standBeiBeginn, nachher?.stand))) {
    return danach;
  }
  // Alles andere hat der Nutzer von Hand gesetzt.
  return null;
}

/// Ob die Abrechnung bis [bis] den Zähler auf das nächste Jahr stellt. Stammt
/// der Beginn schon aus ihr, zieht er auch nach dem Abschließen mit.
///
/// [bisherBis] ist ihr Ende vor dem Ändern, `null` bei einer neuen;
/// [andereEnden] sind die letzten Tage der übrigen Abrechnungen des Zählers.
bool beginntNeuesJahr({
  required DateTime bis,
  required DateTime? bisherBis,
  required DateTime? abrechnungsbeginn,
  required DateTime? abgeschlossenAm,
  required Iterable<DateTime> andereEnden,
}) {
  if (andereEnden.any((ende) => ende.isAfter(bis))) return false;
  final ausDieser = bisherBis != null && abrechnungsbeginn == plusTage(bisherBis, 1);
  if (ausDieser) return true;
  return (abrechnungsbeginn == null || !abrechnungsbeginn.isAfter(bis)) &&
      laeuftAm(abgeschlossenAm, plusTage(bis, 1));
}

/// Notiz der Ablesung, die mit einer Abrechnung entsteht.
const notizJahresabrechnung = 'Jahresabrechnung';

/// Eine gespeicherte Ablesung mit allem, woran eine Abrechnung ihre eigene
/// erkennt.
typedef Zaehlerablesung = ({
  int id,
  DateTime datum,
  double stand,
  double? neuerStand,
  String notiz,
});

/// Was eine Abrechnung beim Speichern an den Ablesungen ihres Zählers ändert.
typedef Ablesungsfolge = ({
  /// Am letzten Tag steht noch keine Ablesung; sie entsteht mit dem Endstand.
  bool entsteht,

  /// Die eigene Ablesung am letzten Tag, deren Stand dem Endstand folgt.
  int? folgt,

  /// Die eigene Ablesung am bisherigen letzten Tag, die dort wegfällt. Entsteht
  /// am neuen eine, ist es dieselbe: Sie zieht mit allem um, was sonst an ihr
  /// eingetragen ist.
  int? entfaellt,

  /// Alle Ablesungen, wie sie nach dem Speichern dastehen.
  List<Rohablesung> danach,
});

/// Welche Ablesungen dastehen, sobald die Abrechnung bis [bis] mit dem
/// [endstand] gespeichert ist; [vorher] sind die des Zählers davor.
///
/// [bisher] ist die Abrechnung vor dem Ändern, `null` bei einer neuen;
/// [andereEnden] sind die letzten Tage der übrigen Abrechnungen des Zählers.
///
/// Ihre eigene Ablesung zieht mit: Am selben Tag folgt der Stand, bei einem
/// anderen Ende fällt die am bisherigen weg. Sie bleibt, wenn sie jemand
/// geändert oder dort einen Tausch eingetragen hat, wenn eine andere Abrechnung
/// an dem Tag endet und nach dem Abschließen: Dann ist sie der letzte Stand des
/// Zählers. Eine fremde Ablesung am letzten Tag bleibt immer, wie sie ist, und
/// bei einem Vorrat fällt keine weg.
Ablesungsfolge ablesungenNachAbrechnung({
  required Iterable<Zaehlerablesung> vorher,
  required DateTime bis,
  required double endstand,
  required ({DateTime bis, double endstand})? bisher,
  required DateTime? abgeschlossenAm,
  required bool istVorrat,
  required Iterable<DateTime> andereEnden,
}) {
  final amEnde = vorher.where((a) => a.datum == bis).firstOrNull;
  final folgt = bisher?.bis == bis && amEnde?.notiz == notizJahresabrechnung ? amEnde?.id : null;
  final entfaellt = bisher == null ||
          bisher.bis == bis ||
          istVorrat ||
          abgeschlossenAm != null ||
          andereEnden.contains(bisher.bis)
      ? null
      : vorher
          .where((a) =>
              a.datum == bisher.bis &&
              a.notiz == notizJahresabrechnung &&
              a.neuerStand == null &&
              _gleich(a.stand, bisher.endstand))
          .firstOrNull
          ?.id;
  return (
    entsteht: amEnde == null,
    folgt: folgt,
    entfaellt: entfaellt,
    danach: [
      for (final a in vorher)
        if (a.id != entfaellt)
          (
            datum: a.datum,
            stand: a.id == folgt ? endstand : a.stand,
            neuerStand: a.neuerStand,
          ),
      if (amEnde == null) (datum: bis, stand: endstand, neuerStand: null),
    ],
  );
}

/// Eine Abrechnung, soweit sie das Jahr danach bestimmen kann.
typedef Zaehlerabschnitt = ({int id, DateTime bis, double endstand});

/// Die Abrechnung, die am spätesten endet; bei gleichem Ende die zuletzt
/// festgehaltene.
Zaehlerabschnitt? _spaeteste(Iterable<Zaehlerabschnitt> abrechnungen) {
  Zaehlerabschnitt? letzte;
  for (final a in abrechnungen) {
    if (letzte == null ||
        a.bis.isAfter(letzte.bis) ||
        (a.bis == letzte.bis && a.id > letzte.id)) {
      letzte = a;
    }
  }
  return letzte;
}

/// Das Jahr nach einer Abrechnung bis [bis]: Es beginnt am Tag danach mit ihrem
/// [endstand] oder, nach einem Tausch an ihrem letzten Tag, mit dem Stand des
/// neuen Zählers.
({DateTime beginn, double stand}) _jahrNach(
  DateTime bis,
  double endstand,
  Iterable<Rohablesung> ablesungen,
) {
  final amEnde = ablesungen.where((a) => a.datum == bis).firstOrNull;
  final Vortagsablesung? ablesung =
      amEnde == null ? null : (stand: amEnde.stand, neuerStand: amEnde.neuerStand);
  // Mit einem Endstand gibt es immer einen wirksamen Stand.
  return (beginn: plusTage(bis, 1), stand: wirksamerStand(ablesung, endstand)!);
}

/// Womit das laufende Abrechnungsjahr beginnt, sobald die Abrechnung bis [bis]
/// mit dem [endstand] gespeichert ist; `null`: Der Beginn bleibt.
///
/// [bisherBis] ist ihr Ende vor dem Ändern, `null` bei einer neuen; [andere]
/// sind die übrigen Abrechnungen des Zählers, [ablesungen] alle seine
/// Ablesungen.
///
/// Stellt sie den Zähler um (siehe [beginntNeuesJahr]), geht es nach ihr weiter.
/// Stammt der Beginn aus ihr und endet sie nach dem Berichtigen vor einer
/// anderen, geht es wie beim Löschen nach der spätesten weiter: Ihr bisheriges
/// Ende gilt nicht mehr. Ein Vorrat behält seinen Beginn dann, und einen Tausch
/// kennt er nicht.
({DateTime beginn, double stand})? beginnNachAbrechnung({
  required DateTime bis,
  required double endstand,
  required DateTime? bisherBis,
  required DateTime? abrechnungsbeginn,
  required DateTime? abgeschlossenAm,
  required bool istVorrat,
  required Iterable<Zaehlerabschnitt> andere,
  required Iterable<Rohablesung> ablesungen,
}) {
  if (beginntNeuesJahr(
    bis: bis,
    bisherBis: bisherBis,
    abrechnungsbeginn: abrechnungsbeginn,
    abgeschlossenAm: abgeschlossenAm,
    andereEnden: [for (final a in andere) a.bis],
  )) {
    return _jahrNach(bis, endstand, istVorrat ? const [] : ablesungen);
  }
  // Wer das Ende nicht ändert, ändert auch keinen von Hand gesetzten Beginn.
  if (istVorrat || bisherBis == null || bisherBis == bis) return null;
  if (abrechnungsbeginn != plusTage(bisherBis, 1)) return null;
  final letzte = _spaeteste(andere);
  if (letzte == null || !letzte.bis.isAfter(bis)) return null;
  return _jahrNach(letzte.bis, letzte.endstand, ablesungen);
}

/// Womit das laufende Abrechnungsjahr beginnt, sobald die Abrechnung von [von]
/// bis [bis] gelöscht ist; `null`: Sie hat es nicht bestimmt, der Beginn
/// bleibt. [andere] sind die übrigen Abrechnungen des Zählers.
///
/// Endet eine von ihnen am oder nach dem [von], geht es nach der spätesten
/// weiter wie beim Wiederöffnen; bei gleichem Ende zählt die zuletzt
/// festgehaltene. Sonst, und bei einem Vorrat immer, beginnt das Jahr wieder
/// mit dem gelöschten Zeitraum.
({DateTime beginn, double? stand})? beginnNachLoeschen({
  required DateTime von,
  required DateTime bis,
  required double anfangsstand,
  required DateTime? abrechnungsbeginn,
  required bool istVorrat,
  required Iterable<Zaehlerabschnitt> andere,
  required Iterable<Rohablesung> ablesungen,
}) {
  if (abrechnungsbeginn != plusTage(bis, 1)) return null;
  final letzte = _spaeteste(andere);
  if (istVorrat || letzte == null || letzte.bis.isBefore(von)) {
    return (beginn: von, stand: anfangsstand);
  }
  return _jahrNach(letzte.bis, letzte.endstand, ablesungen);
}

/// Ein Jahr oder eine Abrechnung nach einem Zählertausch, die noch mit dem
/// Stand des alten Zählers beginnt. Ohne `abrechnungId` ist es der Stand bei
/// Beginn des Zählers, sonst der Anfangsstand dieser Abrechnung.
typedef Tauschbefund = ({
  int zaehlerId,
  int? abrechnungId,
  DateTime tauschtag,
  double bisher,
  double richtig,
});

/// Sucht Anfangsstände, die nach einem Tausch am Tag davor noch vom alten
/// Zähler stammen: aus der Ablesung am Tauschtag oder aus dem Endstand einer
/// Abrechnung bis zu diesem Tag. Ein von Hand gesetzter anderer Stand ist kein
/// Befund, ein Vorrat kennt keinen Tausch. Abgeschlossene Zähler zählen mit,
/// denn nach dem Wiederöffnen gilt der Stand wieder.
List<Tauschbefund> pruefeTausch({
  required Iterable<({int id, bool istVorrat, DateTime? beginn, double? standBeiBeginn})> zaehler,
  required Iterable<({int zaehlerId, DateTime datum, double stand, double? neuerStand})> staende,
  required Iterable<
          ({
            int id,
            int zaehlerId,
            DateTime von,
            DateTime bis,
            double anfangsstand,
            double endstand,
          })>
      abrechnungen,
}) {
  final befunde = <Tauschbefund>[];
  for (final z in zaehler) {
    if (z.istVorrat) continue;
    final eigene = abrechnungen.where((a) => a.zaehlerId == z.id).toList();

    void pruefe(int? abrechnungId, DateTime beginn, double anfang) {
      final vortag = plusTage(beginn, -1);
      final tausch = staende
          .where((s) => s.zaehlerId == z.id && s.datum == vortag && s.neuerStand != null)
          .firstOrNull;
      if (tausch == null) return;
      final richtig = tausch.neuerStand!;
      if (_gleich(anfang, richtig)) return;
      final vomAlten = _gleich(anfang, tausch.stand) ||
          eigene.any((a) => a.bis == vortag && _gleich(anfang, a.endstand));
      if (!vomAlten) return;
      befunde.add((
        zaehlerId: z.id,
        abrechnungId: abrechnungId,
        tauschtag: vortag,
        bisher: anfang,
        richtig: richtig,
      ));
    }

    final beginn = z.beginn;
    final standBeiBeginn = z.standBeiBeginn;
    if (beginn != null && standBeiBeginn != null) pruefe(null, beginn, standBeiBeginn);
    for (final a in eigene) {
      pruefe(a.id, a.von, a.anfangsstand);
    }
  }
  return befunde;
}
