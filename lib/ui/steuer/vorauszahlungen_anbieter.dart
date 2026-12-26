import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../data/db/datenbank.dart';
import '../../data/posten_repository.dart';
import '../../data/vorauszahlungen_repository.dart';
import '../../domain/steuer/erklaerung.dart';
import '../../domain/steuer/steuerbelege.dart' show Belegperson;
import '../../domain/steuer/vorauszahlungen.dart';
import '../kredite/kredite_anbieter.dart' show personennamenProvider;
import '../posten/posten_anbieter.dart';
import 'steuer_anbieter.dart';

final vorauszahlungenRepositoryProvider = Provider<VorauszahlungenRepository>(
  (ref) => VorauszahlungenRepository(ref.watch(datenbankProvider)),
);

/// Alle gespeicherten Vorauszahlungen als Zeilen, auch solche mit unbekannter
/// Person, nach dem Tag aus dem Bescheid und der Nummer.
final vorauszahlungenProvider = StreamProvider<List<SteuervorauszahlungZeile>>(
  (ref) => ref.watch(vorauszahlungenRepositoryProvider).beobachte(),
);

// Alles Folgende behält beim Neuladen den alten Stand und hängt weder an der
// Rechnung eines Steuerjahres noch an der Terminliste: Beide lesen selbst von
// hier.

/// Die Raten aller Jahre nach Zahltag und Nummer, ohne unbekannte Personen.
final _ratenProvider = Provider<AsyncValue<List<Vorauszahlung>>>((ref) {
  final zeilen = ref.watch(vorauszahlungenProvider);
  return nochNicht<List<Vorauszahlung>>([zeilen]) ??
      AsyncData(ratenSortiert([for (final z in zeilen.requireValue) ?vorauszahlungAus(z)]));
});

/// Die Raten eines Steuerjahres, nach Zahltag und Nummer.
final ratenDesJahresProvider = Provider.family<AsyncValue<List<Vorauszahlung>>, int>(
  (ref, jahr) => ref.watch(_ratenProvider).whenData(
        (raten) => [
          for (final r in raten)
            if (r.steuerjahr == jahr) r,
        ],
      ),
);

/// Eine Rate, wie die Karte sie zeigt. `ausgabe` ist der Name der zugeordneten
/// Ausgabe; mit `ausgabeFehlt` gibt es die zugeordnete nicht mehr. Eine
/// `unpassend`e Rate zählt in der Schätzung nicht mit.
typedef Ratenzeile = ({
  Vorauszahlung rate,
  Ratenstand stand,
  String? ausgabe,
  bool ausgabeFehlt,
  bool unpassend,
});

/// Die Vorauszahlungen eines Steuerjahres für ihre Karte.
class Ratenkarte {
  const Ratenkarte({
    required this.steuerjahr,
    required this.form,
    required this.zeilen,
    required this.mitPersonen,
  });

  final int steuerjahr;
  final Steuerform form;

  /// Alle Raten des Jahres, auch unpassende, nach Zahltag und Nummer.
  final List<Ratenzeile> zeilen;

  /// Ob an den Zeilen steht, wem die Rate gehört.
  final bool mitPersonen;

  double get summe => summeAufCent([for (final z in zeilen) z.rate.summe]);

  double get bezahlt => summeAufCent([
        for (final z in zeilen)
          if (z.stand == Ratenstand.bezahlt) z.rate.summe,
      ]);

  int get anzahlBezahlt => zeilen.where((z) => z.stand == Ratenstand.bezahlt).length;
}

/// Die Karte eines Steuerjahres. Ein beschädigter Betrag ist hier immer ein
/// Fehler, auch wenn die Schätzung ihn nicht braucht: In der Karte stünde sonst
/// eine falsche Summe.
final ratenkarteProvider = Provider.family<AsyncValue<Ratenkarte>, int>((ref, jahr) {
  final raten = ref.watch(ratenDesJahresProvider(jahr));
  final jahresform = ref.watch(jahresformProvider(jahr));
  final ausgaben = ref.watch(postenzeilenProvider(Postenart.ausgabe));
  final stichtag = ref.watch(stichtagProvider);
  final wartet = nochNicht<Ratenkarte>([raten, jahresform, ausgaben]);
  if (wartet != null) return wartet;

  final alle = raten.requireValue;
  for (final r in alle) {
    if (!gueltigeBetraege(r.betraege)) {
      return AsyncError(ungueltigeRate(r), StackTrace.current);
    }
  }
  final form = jahresform.requireValue.form;
  final namen = {for (final a in ausgaben.requireValue) a.id: a.bezeichnung};
  final personen = {for (final r in alle) r.person};
  return AsyncData(Ratenkarte(
    steuerjahr: jahr,
    form: form,
    zeilen: [
      for (final r in alle)
        (
          rate: r,
          stand: r.standAm(stichtag),
          ausgabe: r.ausgabeId == null ? null : namen[r.ausgabeId],
          ausgabeFehlt: r.ausgabeId != null && !namen.containsKey(r.ausgabeId),
          unpassend: !passtZumHaushalt(r.person, form),
        ),
    ],
    mitPersonen: form != Steuerform.allein ||
        personen.contains(Belegperson.person2) ||
        personen.length > 1,
  ));
});

/// Was die Dialoge zum Eintragen von Raten eines Steuerjahres brauchen.
class Ratengrundlage {
  const Ratengrundlage({
    required this.steuerjahr,
    required this.form,
    required this.formAngenommen,
    required this.personen,
    required this.namen,
    required this.raten,
    required this.ratenVorjahr,
    required this.ausgaben,
  });

  final int steuerjahr;
  final Steuerform form;

  /// Die [form] hat niemand gewählt.
  final bool formAngenommen;

  /// Wem eine neue Rate gehören darf, siehe [ratenpersonen].
  final List<Belegperson> personen;

  /// Die Anzeigenamen von Person 1 und Person 2.
  final (String, String) namen;

  /// Die schon eingetragenen Raten des Jahres und die des Vorjahres.
  final List<Vorauszahlung> raten;
  final List<Vorauszahlung> ratenVorjahr;

  /// Die Ausgaben, die am 1. Januar des Steuerjahres oder später noch laufen,
  /// alphabetisch.
  final List<Posten> ausgaben;
}

final ratengrundlageProvider = Provider.family<AsyncValue<Ratengrundlage>, int>((ref, jahr) {
  final raten = ref.watch(ratenDesJahresProvider(jahr));
  final vorjahr = ref.watch(ratenDesJahresProvider(jahr - 1));
  final jahresform = ref.watch(jahresformProvider(jahr));
  final ausgaben = ref.watch(postenzeilenProvider(Postenart.ausgabe));
  // Ohne die Personen stünden als Namen nur ihre Rollen da.
  final personen = ref.watch(personenProvider);
  final namen = ref.watch(personennamenProvider);
  final wartet = nochNicht<Ratengrundlage>([raten, vorjahr, jahresform, ausgaben, personen]);
  if (wartet != null) return wartet;

  final (:form, :angenommen) = jahresform.requireValue;
  final jahresbeginn = datum(jahr, 1, 1);
  return AsyncData(Ratengrundlage(
    steuerjahr: jahr,
    form: form,
    formAngenommen: angenommen,
    personen: ratenpersonen(form, mitPerson2: angenommen),
    namen: namen,
    raten: raten.requireValue,
    ratenVorjahr: vorjahr.requireValue,
    ausgaben: [
      for (final a in ausgaben.requireValue)
        if (a.ende == null || !nurDatum(a.ende!).isBefore(jahresbeginn)) a,
    ]..sort((a, b) => a.bezeichnung.toLowerCase().compareTo(b.bezeichnung.toLowerCase())),
  ));
});

/// Die Raten aller Jahre mit ihrem Namen für Termin und Verlauf, offene und
/// bezahlte, nach Zahltag und Nummer. Eine mit beschädigtem Betrag fehlt, damit
/// sie nicht alle Termine mitnimmt; die Karte ihres Steuerjahres meldet sie.
///
/// Ein Fehler ist dies nur, wenn sich die Raten oder die Personen nicht lesen
/// lassen. Die Form eines Jahres hängt auch an Belegen, Lohn und Renten; sie
/// entscheidet hier bloß über einen Namen und nimmt deshalb keine Rate mit.
final vorauszahlungslagenProvider = Provider<AsyncValue<List<Vorauszahlungslage>>>((ref) {
  final raten = ref.watch(_ratenProvider);
  // Ohne die Personen stünden als Namen nur ihre Rollen da.
  final personen = ref.watch(personenProvider);
  final namen = ref.watch(personennamenProvider);
  final wartet = nochNicht<List<Vorauszahlungslage>>([raten, personen]);
  if (wartet != null) return wartet;

  final lesbare = [
    for (final r in raten.requireValue)
      if (gueltigeBetraege(r.betraege)) r,
  ];
  final formen = {
    for (final jahr in {for (final r in lesbare) r.steuerjahr})
      jahr: ref.watch(jahresformProvider(jahr)),
  };
  final ohneForm = nochNicht<List<Vorauszahlungslage>>([
    for (final f in formen.values)
      if (!f.hasError) f,
  ]);
  if (ohneForm != null) return ohneForm;

  bool allein(int jahr) {
    final form = formen[jahr]!;
    return !form.hasError && form.requireValue.form == Steuerform.allein;
  }

  // Bei nur einer Person sagt ihr Name nichts; eine Rate von Person 2 fiele dort
  // ohne Namen nicht auf. Ist die Form nicht lesbar, steht der Name dabei.
  String? name(Vorauszahlung r) => switch (r.person) {
        Belegperson.gemeinsam => null,
        Belegperson.person1 => allein(r.steuerjahr) ? null : namen.$1,
        Belegperson.person2 => namen.$2,
      };
  return AsyncData([for (final r in lesbare) Vorauszahlungslage(rate: r, name: name(r))]);
});
