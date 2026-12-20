/// Die Summe der geführten Konten an einem Tag und ihr Vergleich mit dem
/// Anfangssaldo des Jahresplans.
///
/// Gezählt, summiert und verglichen wird in ganzen Cent; erst die Getter ohne
/// „Cent“ im Namen rechnen in Euro um. Die Datei hängt weder von drift noch
/// von der Datenbank ab.
library;

import '../../core/excel/datum.dart';
import 'kontostand.dart';

/// Was die Summe von einem Konto braucht: [anfang] ist `null`, solange
/// Anfangsstand oder Anfangsdatum fehlen; [geschlossenAm] ist `null` bei einem
/// offenen Konto.
typedef Summenkonto = ({int id, String name, Kontoanfang? anfang, DateTime? geschlossenAm});

/// Ein Konto, wie Hinweise es nennen.
typedef Kontoname = ({int id, String name});

/// Ein Konto, das am Ende des Tags zur Summe gehört, mit seinem rechnerischen
/// Stand und – wenn es einen gibt – seinem Stand laut Bank, beides in Cent.
typedef GezaehltesKonto = ({
  int id,
  String name,
  DateTime? geschlossenAm,
  int rechnerischCent,
  int? lautBankCent,
});

/// Ein Konto, dessen Anfangsstand erst nach dem Tag gilt, mit dem Anfangsdatum.
typedef SpaeteresKonto = ({int id, String name, DateTime am});

/// Ein geschlossenes Konto, dessen rechnerischer Stand nicht 0 ist.
typedef GeschlossenesKontoMitStand = ({
  int id,
  String name,
  DateTime geschlossenAm,
  int rechnerischCent,
});

/// Die Summe der Konten am Ende von [tag].
///
/// Die Listen ordnen jedes Konto genau einem Zustand zu, in der Reihenfolge,
/// in der die Konten übergeben wurden. Die Summen leiten sich aus ihnen ab.
class Kontensumme {
  const Kontensumme({
    required this.tag,
    this.zaehlt = const [],
    this.beginntSpaeter = const [],
    this.ohneStand = const [],
  });

  /// Der Tag ohne Uhrzeit; gemeint ist sein Ende.
  final DateTime tag;

  /// Die Konten, die am Ende des Tags einen Stand haben – geschlossene
  /// eingeschlossen.
  final List<GezaehltesKonto> zaehlt;

  /// Die Konten mit einem Anfangsstand, der erst später gilt.
  final List<SpaeteresKonto> beginntSpaeter;

  /// Die Konten noch ohne Anfangsstand.
  final List<Kontoname> ohneStand;

  /// Die Summe der rechnerischen Stände. Es gibt sie nur, wenn mindestens ein
  /// Konto zählt und keinem der Anfangsstand fehlt: Über ein Konto ohne
  /// Anfangsstand ist nichts bekannt, eine Teilsumme sähe aber vollständig aus.
  int? get rechnerischCent => _vollstaendig ? _summe((k) => k.rechnerischCent) : null;

  /// Die Summe der Stände laut Bank – nur, wenn es die rechnerische Summe gibt
  /// und jedes gezählte Konto einen Stand laut Bank hat.
  int? get lautBankCent =>
      _vollstaendig && zaehlt.every((k) => k.lautBankCent != null)
          ? _summe((k) => k.lautBankCent!)
          : null;

  /// Je gezähltem Konto der Stand laut Bank, wo es einen gibt, sonst der
  /// rechnerische; Bedingung wie bei der rechnerischen Summe.
  int? get gemischtCent =>
      _vollstaendig ? _summe((k) => k.lautBankCent ?? k.rechnerischCent) : null;

  /// [rechnerischCent] in Euro.
  double? get rechnerisch => _euro(rechnerischCent);

  /// [lautBankCent] in Euro.
  double? get lautBank => _euro(lautBankCent);

  /// [gemischtCent] in Euro.
  double? get gemischt => _euro(gemischtCent);

  /// Die gezählten Konten ohne Stand laut Bank am Ende des Tags; in der
  /// gemischten Summe stehen sie rechnerisch.
  List<Kontoname> get ohneLautBank => [
        for (final k in zaehlt)
          if (k.lautBankCent == null) (id: k.id, name: k.name),
      ];

  /// Die Konten, die am Tag oder früher geschlossen wurden, rechnerisch aber
  /// nicht bei 0 stehen. Bei der Bank haben sie nichts mehr; im Haushaltsbuch
  /// fehlt also noch eine Bewegung. Sie haben keinen Stand laut Bank und
  /// müssen gemeldet werden.
  List<GeschlossenesKontoMitStand> get geschlossenMitStand => [
        for (final k in zaehlt)
          if (k.geschlossenAm case final am?
              when geschlossenAmTag(am, tag) && k.rechnerischCent != 0)
            (
              id: k.id,
              name: k.name,
              geschlossenAm: nurDatum(am),
              rechnerischCent: k.rechnerischCent,
            ),
      ];

  /// Ob der Tag der Summe vor dem [stichtag] liegt. Dann ist er ganz vorbei,
  /// und es kann keine Bewegung bis zu seinem Ende mehr hinzukommen; vorher
  /// steht nur eine Summe ganz laut Bank fest.
  bool vorStichtag(DateTime stichtag) => tag.isBefore(nurDatum(stichtag));

  bool get _vollstaendig => zaehlt.isNotEmpty && ohneStand.isEmpty;

  int _summe(int Function(GezaehltesKonto) wert) =>
      zaehlt.fold<int>(0, (summe, k) => summe + wert(k));
}

double? _euro(int? cent) => cent == null ? null : cent / 100;

/// Die Summe der [konten] am Ende von [tag].
///
/// [bewegungen] und [abgleiche] führen je Konto-id die Bewegungen bzw. die
/// Abgleiche des Kontos; fehlt eine id, hat das Konto keine.
///
/// Jedes Konto steht am Ende des Tags ohne Stand, beginnt später oder zählt
/// ([kontozustandAm]) – ein geschlossenes Konto genauso wie ein offenes, denn
/// sein Stand gehört bis zum Ausgleich weiter zum Haushalt. Ein gezähltes
/// Konto bringt seinen rechnerischen Stand ([kontostandAm]) und seinen Stand
/// laut Bank ([standLautBankAm]) mit. Die Kreditkarte steht dabei mit ihrem
/// negativen Stand in der Summe.
Kontensumme kontensummeAm(
  DateTime tag,
  Iterable<Summenkonto> konten,
  Map<int, List<Kontobewegung>> bewegungen,
  Map<int, List<Kontoabgleich>> abgleiche,
) {
  final t = nurDatum(tag);
  final zaehlt = <GezaehltesKonto>[];
  final beginntSpaeter = <SpaeteresKonto>[];
  final ohneStand = <Kontoname>[];
  for (final k in konten) {
    final anfang = k.anfang;
    switch (kontozustandAm(anfang, t)) {
      case Kontozustand.ohneStand:
        ohneStand.add((id: k.id, name: k.name));
      case Kontozustand.beginntSpaeter:
        beginntSpaeter.add((id: k.id, name: k.name, am: nurDatum(anfang!.am)));
      case Kontozustand.zaehlt:
        final rechnerisch = centVon(kontostandAm(anfang, bewegungen[k.id] ?? const [], t)!);
        zaehlt.add((
          id: k.id,
          name: k.name,
          geschlossenAm: k.geschlossenAm == null ? null : nurDatum(k.geschlossenAm!),
          rechnerischCent: rechnerisch,
          lautBankCent: standLautBankAm(
            anfang,
            abgleiche[k.id] ?? const [],
            t,
            geschlossenAm: k.geschlossenAm,
            rechnerischCent: rechnerisch,
          ),
        ));
    }
  }
  return Kontensumme(
    tag: t,
    zaehlt: zaehlt,
    beginntSpaeter: beginntSpaeter,
    ohneStand: ohneStand,
  );
}

/// Was der Vergleich des Anfangssaldos mit der Summe der Konten ergibt.
sealed class Anfangssaldovergleich {
  const Anfangssaldovergleich();
}

/// Es gibt nichts zu vergleichen: Kein Konto zählt, oder die Summe steht noch
/// nicht fest.
final class KeinVergleich extends Anfangssaldovergleich {
  const KeinVergleich();
}

/// Mindestens ein Konto zählt, aber [konten] fehlt noch der Anfangsstand; ohne
/// sie gibt es keine Summe.
final class FehlendeAnfangsstaende extends Anfangssaldovergleich {
  const FehlendeAnfangsstaende(this.konten);

  final List<Kontoname> konten;
}

/// Die Summe der Konten zum Jahresanfang liegt vor.
sealed class SummeZumAnfangssaldo extends Anfangssaldovergleich {
  const SummeZumAnfangssaldo({
    required this.summeCent,
    required this.rechnerischeKonten,
    required this.beginnenSpaeter,
  });

  /// Die gemischte Summe: je Konto laut Bank, wo es einen Stand gibt, sonst
  /// rechnerisch.
  final int summeCent;

  /// Die Konten, die nur rechnerisch in der Summe stehen; leer heißt: die
  /// Summe steht ganz laut Bank.
  final List<Kontoname> rechnerischeKonten;

  /// Die Konten, die erst später beginnen und deshalb fehlen, mit Anfangsdatum.
  final List<SpaeteresKonto> beginnenSpaeter;

  /// [summeCent] in Euro.
  double get summe => summeCent / 100;

  /// Die Summe steht ganz laut Bank.
  bool get lautBank => rechnerischeKonten.isEmpty;
}

/// Der Anfangssaldo weicht um mindestens einen Cent von der Summe ab.
final class AnfangssaldoWeichtAb extends SummeZumAnfangssaldo {
  const AnfangssaldoWeichtAb({
    required super.summeCent,
    required super.rechnerischeKonten,
    required super.beginnenSpaeter,
    required this.abweichungCent,
  });

  /// Summe minus Anfangssaldo, in Cent; nie 0.
  final int abweichungCent;
}

/// Anfangssaldo und Summe stimmen auf den Cent.
final class AnfangssaldoGleich extends SummeZumAnfangssaldo {
  const AnfangssaldoGleich({
    required super.summeCent,
    required super.rechnerischeKonten,
    required super.beginnenSpaeter,
  });
}

/// Vergleicht den [anfangssaldo] eines Planjahres mit der [summe] der Konten
/// am 31.12. des Vorjahres – dem Stand, mit dem das Planjahr beginnt.
///
/// Zählt kein Konto, gibt es nichts zu vergleichen. Fehlt einem Konto der
/// Anfangsstand, nennt das Ergebnis diese Konten, egal an welchem Tag. Sonst
/// wird nur verglichen, wenn die Summe feststeht: wenn ihr Tag vor dem
/// [stichtag] liegt oder jedes Konto an ihm einen Stand laut Bank hat. Vorher
/// können noch Bewegungen bis zum Jahresende fehlen, und der Vergleich meldete
/// eine Abweichung, die keine ist. Verglichen wird die gemischte Summe; eine
/// Abweichung gilt ab einem Cent. Der Anfangssaldo ändert sich dabei nie.
Anfangssaldovergleich anfangssaldoVergleich({
  required double anfangssaldo,
  required Kontensumme summe,
  required DateTime stichtag,
}) {
  if (summe.zaehlt.isEmpty) return const KeinVergleich();
  if (summe.ohneStand.isNotEmpty) return FehlendeAnfangsstaende(summe.ohneStand);
  final steht = summe.vorStichtag(stichtag) || summe.lautBankCent != null;
  if (!steht) return const KeinVergleich();

  final summeCent = summe.gemischtCent!;
  final abweichung = summeCent - centVon(anfangssaldo);
  return abweichung == 0
      ? AnfangssaldoGleich(
          summeCent: summeCent,
          rechnerischeKonten: summe.ohneLautBank,
          beginnenSpaeter: summe.beginntSpaeter,
        )
      : AnfangssaldoWeichtAb(
          summeCent: summeCent,
          rechnerischeKonten: summe.ohneLautBank,
          beginnenSpaeter: summe.beginntSpaeter,
          abweichungCent: abweichung,
        );
}
