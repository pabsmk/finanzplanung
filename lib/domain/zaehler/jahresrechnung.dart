import '../../core/excel/datum.dart';
import 'medien.dart';

/// Wie weit es mit der Jahresrechnung eines Zählers ist. Die Stufe steht neben
/// dem Status des Zählers und ändert ihn nicht.
enum Jahresrechnungsstufe {
  /// Das Abrechnungsjahr ist noch nicht vorbei; sein letzter Tag zählt mit.
  laeuft,

  /// Das Abrechnungsjahr ist vorbei, der erwartete Tag noch nicht.
  erwartet,

  /// Auch der erwartete Tag ist vorbei, und nichts ist festgehalten.
  fehlt,
}

/// Wann das laufende Abrechnungsjahr endet und bis wann die Rechnung kommt.
class Jahresrechnungslage {
  const Jahresrechnungslage({
    required this.letzterTag,
    required this.erwartetBis,
    required this.stufe,
    required this.gesetzlich,
  });

  /// Letzter Tag des Abrechnungsjahres.
  final DateTime letzterTag;

  /// Der Tag, bis zu dem die Rechnung erwartet wird. Fällt er auf ein
  /// Wochenende oder einen Feiertag, bleibt er so.
  final DateTime erwartetBis;
  final Jahresrechnungsstufe stufe;

  /// Strom oder Gas. Bei allen anderen Medien ist [erwartetBis] eine
  /// Erinnerung der App, keine gesetzliche Frist.
  final bool gesetzlich;
}

/// Tage vom Ende des Abrechnungsjahres bis zur Rechnung bei Strom und Gas.
const tageBisRechnungStromGas = 42;

/// Dasselbe bei allen übrigen Medien, als eigene Erinnerung der App.
const tageBisRechnungUebrige = 90;

/// Die Lage des Abrechnungsjahres, das am [abrechnungsbeginn] beginnt. Hält der
/// Nutzer die Abrechnung fest, rückt der Beginn auf den Tag nach ihrem Ende und
/// mit ihm die Lage; deshalb heißt ein vergangenes Jahr hier immer: noch nicht
/// festgehalten.
///
/// `null` bei Vorrat, abgeschlossenem Zähler oder fehlendem Beginn.
Jahresrechnungslage? jahresrechnungslage({
  required String medium,
  required bool istVorrat,
  required DateTime? abrechnungsbeginn,
  required DateTime? abgeschlossenAm,
  required DateTime stichtag,
}) {
  if (istVorrat || abgeschlossenAm != null || abrechnungsbeginn == null) return null;
  final gesetzlich = istStromOderGas(medium);
  final letzterTag = plusTage(edate(abrechnungsbeginn, 12), -1);
  final erwartetBis =
      plusTage(letzterTag, gesetzlich ? tageBisRechnungStromGas : tageBisRechnungUebrige);
  return Jahresrechnungslage(
    letzterTag: letzterTag,
    erwartetBis: erwartetBis,
    stufe: !stichtag.isAfter(letzterTag)
        ? Jahresrechnungsstufe.laeuft
        : !stichtag.isAfter(erwartetBis)
            ? Jahresrechnungsstufe.erwartet
            : Jahresrechnungsstufe.fehlt,
    gesetzlich: gesetzlich,
  );
}
