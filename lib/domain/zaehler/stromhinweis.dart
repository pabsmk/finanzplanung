/// Der Hinweis zum Strompreis im Jahr 2027. Er steht für sich: Nichts anderes
/// rechnet mit ihm, damit er sich als Ganzes entfernen lässt.
library;

const _jahr = 2027;

/// Der Hinweis nennt bewusst keinen Betrag.
const stromhinweisText = 'Für 2027 gilt ein niedrigerer Stromsteuersatz, befristet auf dieses '
    'Jahr. Andere Preisbestandteile können sich gleichzeitig ändern, deshalb trägst du den neuen '
    'Arbeitspreis selbst ein.';

/// Ob der Hinweis zu einem Zähler gehört: ein laufender Stromzähler, der
/// Preisstände hat ([preisstaendeAb] sind ihre ersten Tage), aber noch keinen,
/// der 2027 beginnt. Nach dem Jahr ist der Hinweis überholt.
bool brauchtStromhinweis({
  required String medium,
  required bool istVorrat,
  required bool istAbgeschlossen,
  required Iterable<DateTime> preisstaendeAb,
  required DateTime stichtag,
}) =>
    medium == 'Strom' &&
    !istVorrat &&
    !istAbgeschlossen &&
    stichtag.year <= _jahr &&
    preisstaendeAb.isNotEmpty &&
    preisstaendeAb.every((ab) => ab.year != _jahr);
