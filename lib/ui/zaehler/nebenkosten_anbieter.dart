import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/db/datenbank.dart';
import '../../data/nebenkosten_repository.dart';
import '../../domain/nebenkosten/nebenkosten.dart';
import '../einstellungen/einstellungen_anbieter.dart';

final nebenkostenRepositoryProvider = Provider<NebenkostenRepository>(
  (ref) => NebenkostenRepository(ref.watch(datenbankProvider)),
);

final _eckdatenProvider = StreamProvider<NebenkosteneckdatenZeile?>(
  (ref) => ref.watch(nebenkostenRepositoryProvider).beobachteEckdaten(),
);

final _positionenProvider = StreamProvider<List<NebenkostenpositionZeile>>(
  (ref) => ref.watch(nebenkostenRepositoryProvider).beobachtePositionen(),
);

/// Die Nebenkostenabrechnung mit ihrem Ergebnis.
class Nebenkostenuebersicht {
  const Nebenkostenuebersicht({
    required this.eckdaten,
    required this.positionen,
    required this.ergebnis,
  });

  /// Die gespeicherten Eckdaten; `null`, solange noch nichts eingetragen ist.
  final NebenkosteneckdatenZeile? eckdaten;

  /// Die gespeicherten Positionen – in derselben Reihenfolge wie
  /// `ergebnis.positionen`.
  final List<NebenkostenpositionZeile> positionen;
  final Nebenkostenergebnis ergebnis;
}

/// Ermäßigungssatz nach § 35a EStG, falls der Parameter fehlt.
const _quoteVorgabe = 0.2;

/// Das Steuerjahr, in dem ein gespeicherter Beleg zählt.
int steuerjahrVon(SteuerbelegZeile beleg) => beleg.steuerjahr ?? beleg.datum.year;

/// Die geprüfte Nebenkostenabrechnung. Die Steuerermäßigung rechnet mit den
/// Sätzen des Jahres, in dem die Beträge zählen: dem der festgehaltenen Belege,
/// sonst dem des Zugangs. Steht beides nicht fest, gilt das Planjahr. Ohne
/// lesbares Planjahr ist die Abrechnung ein Fehler.
final nebenkostenProvider = Provider<AsyncValue<Nebenkostenuebersicht>>((ref) {
  final eckdaten = ref.watch(_eckdatenProvider);
  final positionen = ref.watch(_positionenProvider);
  final einstellungen = ref.watch(einstellungenProvider);
  // Nur das Jahr: Ein anderer Steuerbeleg rechnet die Abrechnung nicht neu.
  final belegjahr = ref.watch(_festgehaltene35aProvider.select(
    (belege) => belege.whenData((b) => b.isEmpty ? null : steuerjahrVon(b.first)),
  ));
  final offen = nochNicht<Nebenkostenuebersicht>([eckdaten, positionen, einstellungen]);
  if (offen != null) return offen;
  // Sind die Belege nicht lesbar, sagt das der Stand nach § 35a; die Abrechnung
  // hängt nicht daran.
  if (!belegjahr.hasValue && !belegjahr.hasError) return const AsyncLoading();

  final planjahr = ref.watch(planjahrProvider);
  if (planjahr == null) {
    final wert = einstellungen.requireValue[Einstellung.planjahr.schluessel];
    return AsyncError(PlanjahrUnlesbar(wert), StackTrace.current);
  }
  final parameter = ref.watch(parameteruebersichtFuerProvider(
    belegjahr.value ?? eckdaten.requireValue?.erhaltenAm?.year ?? planjahr,
  ));
  final ohneParameter = nochNicht<Nebenkostenuebersicht>([parameter]);
  if (ohneParameter != null) return ohneParameter;

  double quote(String schluessel) =>
      parameter.requireValue
          .where((p) => p.gueltig.schluessel == schluessel)
          .firstOrNull
          ?.gueltig
          .wert ??
      _quoteVorgabe;

  final e = eckdaten.requireValue;
  return AsyncData(Nebenkostenuebersicht(
    eckdaten: e,
    positionen: positionen.requireValue,
    ergebnis: berechneNebenkosten(
      eckdaten: e == null
          ? const Eckdaten()
          : Eckdaten(
              wohnform: Wohnform.von(e.wohnform),
              von: e.von,
              bis: e.bis,
              erhaltenAm: e.erhaltenAm,
              wohnflaeche: e.wohnflaeche,
              wohnflaecheHaus: e.wohnflaecheHaus,
              personen: e.personen,
              personenHaus: e.personenHaus,
              einheiten: e.einheiten,
              vorauszahlungMonat: e.vorauszahlungMonat,
              vergleichswert: e.vergleichswert,
            ),
      positionen: [
        for (final p in positionen.requireValue)
          Kostenposition(
            kostenart: p.kostenart,
            umlagefaehig: p.umlagefaehig,
            schluessel: Umlageschluessel.von(p.schluessel),
            kostenHaus: p.kostenHaus,
            vorjahrAnteil: p.vorjahrAnteil,
            art35a: Paragraf35a.von(p.art35a),
            anteil35a: p.anteil35a,
          ),
      ],
      quoteHaushaltsnah: quote('P_HHQuote'),
      quoteHandwerker: quote('P_HWQuote'),
    ),
  ));
});

final _festgehaltene35aProvider = StreamProvider<List<SteuerbelegZeile>>(
  (ref) => ref.watch(nebenkostenRepositoryProvider).beobachteFestgehaltene35a(),
);

/// Die Ströme, aus denen die laufende Abrechnung und ihre festgehaltenen Belege
/// kommen – zum Verwerfen, wenn sie frisch gelesen werden müssen.
final nebenkostenstroeme = <StreamProvider<Object?>>[
  _eckdatenProvider,
  _positionenProvider,
  _festgehaltene35aProvider,
];

/// Weicht der festgehaltene Betrag einer Art von der Abrechnung ab: die Summe
/// ihrer Belege und der Betrag, der sich heute aus der Abrechnung ergibt.
typedef Paragraf35aAbweichung = ({Paragraf35a art, double beleg, double abrechnung});

/// Die Beträge nach § 35a der laufenden Abrechnung und was davon als
/// Steuerbelege festgehalten ist.
class Paragraf35aStand {
  const Paragraf35aStand({
    required this.betraege,
    required this.zugang,
    required this.festgehaltenAm,
    required this.belege,
  });

  /// Was sich heute aus der Abrechnung ergibt, nur Arten mit einem Betrag.
  final List<Paragraf35aBetrag> betraege;

  /// Tag, an dem die Abrechnung zuging; sein Jahr ist das Steuerjahr der
  /// Beträge, solange nichts festgehalten ist.
  final DateTime? zugang;
  final DateTime? festgehaltenAm;

  /// Die festgehaltenen Belege der laufenden Abrechnung; auch nach dem
  /// Festhalten leer, wenn sie gelöscht wurden.
  final List<SteuerbelegZeile> belege;

  bool get festgehalten => festgehaltenAm != null;

  /// Es gibt Beträge, aber sie zählen in keinem Steuerjahr: Der Zugang fehlt,
  /// und festgehalten ist nichts.
  bool get ohneJahr => betraege.isNotEmpty && zugang == null && !festgehalten;

  List<SteuerbelegZeile> _belegeVon(Paragraf35a art) {
    final kategorie = belegtexte35a(art).kategorie;
    return [
      for (final b in belege)
        if (b.steuerkategorie == kategorie) b,
    ];
  }

  /// Arten, zu denen es noch festgehaltene Belege gibt, deren Summe aber nicht
  /// auf den Cent der Abrechnung entspricht – auch wenn dort nichts mehr steht.
  List<Paragraf35aAbweichung> get abweichungen => [
        if (festgehalten)
          for (final art in const [Paragraf35a.haushaltsnah, Paragraf35a.handwerker])
            if (_belegeVon(art) case final vorhanden when vorhanden.isNotEmpty)
              if ((
                art: art,
                beleg: vorhanden.fold<double>(0, (summe, b) => summe + b.betrag),
                abrechnung: betraege
                    .where((b) => b.art == art)
                    .fold<double>(0, (summe, b) => summe + b.betrag),
              )
                  case final a when !gleicherCent(a.beleg, a.abrechnung))
                a,
      ];

  /// Nach dem Festhalten: Beträge der Abrechnung, zu denen es keinen Beleg
  /// (mehr) gibt. Sie zählen in keinem Steuerjahr.
  List<Paragraf35aBetrag> get ohneBeleg => [
        if (festgehalten)
          for (final b in betraege)
            if (_belegeVon(b.art).isEmpty) b,
      ];
}

/// Die Beträge nach § 35a der laufenden Abrechnung. Lädt auch, solange die
/// Abrechnung neu geladen wird: Nach diesen Beträgen wird geschrieben.
final paragraf35aStandProvider = Provider<AsyncValue<Paragraf35aStand>>((ref) {
  final nebenkosten = ref.watch(nebenkostenProvider);
  final belege = ref.watch(_festgehaltene35aProvider);
  final offen = nochNichtFrisch<Paragraf35aStand>([
    ref.watch(einstellungenProvider),
    belege,
    ref.watch(_eckdatenProvider),
    ref.watch(_positionenProvider),
    ref.watch(parameterzeilenProvider),
    nebenkosten,
  ]);
  if (offen != null) return offen;
  final nk = nebenkosten.requireValue;
  return AsyncData(Paragraf35aStand(
    betraege: paragraf35aBetraege(nk.ergebnis),
    zugang: nk.eckdaten?.erhaltenAm,
    festgehaltenAm: nk.eckdaten?.paragraf35aFestgehaltenAm,
    belege: belege.requireValue,
  ));
});
