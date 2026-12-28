import '../../core/format.dart';

/// Der größte Nenner, mit dem ein Anteil als Bruch erscheint.
const _hoechsterNenner = 1000;

/// So nah muss ein Bruch an der Quote liegen, um sie zu treffen.
const _genauigkeit = 1e-9;

/// Der kleinste Bruch mit einem Nenner bis 1.000, der [quote] trifft.
({int zaehler, int nenner})? quotenbruch(double quote) {
  if (!quote.isFinite || quote <= 0 || quote > 1) return null;
  for (var n = 1; n <= _hoechsterNenner; n++) {
    final z = (quote * n).round();
    if (z >= 1 && (quote - z / n).abs() < _genauigkeit) return (zaehler: z, nenner: n);
  }
  return null;
}

/// „½“, „1/3“, „87/1.000“ oder „33,33 %“.
String quotentext(double quote) {
  final bruch = quotenbruch(quote);
  if (bruch != null) {
    if (bruch.nenner == 2) return '½';
    return '${ganzzahlText(bruch.zaehler)}/${ganzzahlText(bruch.nenner)}';
  }
  final text = prozent(quote, nachkommastellen: 2);
  // Gerundet stünde da „nichts“ oder „alles“; dann sind mehr Stellen nötig.
  return text == prozent(0, nachkommastellen: 2) || text == prozent(1, nachkommastellen: 2)
      ? '${zahlGenau(quote * 100)}\u00A0%'
      : text;
}

/// Die beiden Felder „1“ von „3“ oder „33,33“ von „100“.
({String eigen, String gesamt}) quotenfelder(double quote) {
  final bruch = quotenbruch(quote);
  return bruch == null
      ? (eigen: zahlGenau(quote * 100), gesamt: '100')
      : (eigen: ganzzahlText(bruch.zaehler), gesamt: ganzzahlText(bruch.nenner));
}

/// Der Anteil, mit dem gerechnet wird; `null`: Es zählt das Ganze. So nah an 1,
/// dass er als 1 erscheint, ist ein Anteil das Ganze.
double? geltendeQuote(double? quote) =>
    quote != null && quote > 0 && quote < 1 && 1 - quote >= _genauigkeit ? quote : null;

/// Die Quote aus zwei Eingaben; `null`, wenn sie nicht über 0 und höchstens 1 ist.
double? quoteAus(double? eigen, double? gesamt) {
  if (eigen == null || gesamt == null || !eigen.isFinite || !gesamt.isFinite) return null;
  if (eigen <= 0 || gesamt <= 0 || eigen > gesamt) return null;
  final quote = eigen / gesamt;
  return quote > 0 ? quote : null;
}
