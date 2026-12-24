import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/db/datenbank.dart';
import '../../data/zaehler_repository.dart';
import '../../domain/zaehler/ablesepruefung.dart';
import '../../domain/zaehler/preise.dart';
import '../../domain/zaehler/zaehler.dart';

final zaehlerRepositoryProvider =
    Provider<ZaehlerRepository>((ref) => ZaehlerRepository(ref.watch(datenbankProvider)));

final _zaehlerzeilenProvider = StreamProvider<List<ZaehlerZeile>>(
  (ref) => ref.watch(zaehlerRepositoryProvider).beobachteZaehler(),
);

final _standzeilenProvider = StreamProvider<List<ZaehlerstandZeile>>(
  (ref) => ref.watch(zaehlerRepositoryProvider).beobachteStaende(),
);

final _preiszeilenProvider = StreamProvider<List<PreisstandZeile>>(
  (ref) => ref.watch(zaehlerRepositoryProvider).beobachtePreisstaende(),
);

final _bestandteilzeilenProvider = StreamProvider<List<PreisbestandteilZeile>>(
  (ref) => ref.watch(zaehlerRepositoryProvider).beobachtePreisbestandteile(),
);

final _gutschriftzeilenProvider = StreamProvider<List<GutschriftZeile>>(
  (ref) => ref.watch(zaehlerRepositoryProvider).beobachteGutschriften(),
);

final _lieferungszeilenProvider = StreamProvider<List<LieferungZeile>>(
  (ref) => ref.watch(zaehlerRepositoryProvider).beobachteLieferungen(),
);

final _abrechnungszeilenProvider = StreamProvider<List<ZaehlerabrechnungZeile>>(
  (ref) => ref.watch(zaehlerRepositoryProvider).beobachteAbrechnungen(),
);

/// Eine gespeicherte Ablesung mit dem Verbrauch seit der vorherigen.
typedef AblesungMitVerbrauch = ({ZaehlerstandZeile zeile, Verbrauchsablesung verbrauch});

/// Ein gespeicherter Preisstand mit seinen Bestandteilen.
typedef PreisstandMitZeile = ({PreisstandZeile zeile, Preisstand stand});

/// Eine festgehaltene Abrechnung neben der Rechnung der App.
typedef AbrechnungMitVergleich = ({
  ZaehlerabrechnungZeile zeile,
  Abrechnungsvergleich vergleich,
});

/// Ein Zähler oder Vorrat mit Prognose, Ablesungen, Preisverlauf und allem,
/// was sonst zu ihm gehört.
class ZaehlerMitStand {
  ZaehlerMitStand({
    required this.zeile,
    required this.stand,
    required this.ablesungen,
    required this.jahr,
    required this.preisstaende,
    required this.preise,
    required this.gutschriften,
    required this.lieferungen,
    required this.preistermine,
    required this.einheitspreis,
    required this.abrechnungszeilen,
    required this.rechenpreise,
    required this.durchlaufend,
  });

  final ZaehlerZeile zeile;
  final ZaehlerStand stand;

  /// Älteste zuerst.
  final List<AblesungMitVerbrauch> ablesungen;
  final Jahresverbrauch jahr;

  /// Älteste zuerst – dieselben Preisstände wie in [preise].
  final List<PreisstandMitZeile> preisstaende;

  /// Der Preisverlauf, wie er eingetragen ist.
  final Preisverlauf preise;

  /// Neueste zuerst.
  final List<GutschriftZeile> gutschriften;

  /// Neueste zuerst; nur ein Vorrat hat welche.
  final List<LieferungZeile> lieferungen;

  final List<ZaehlerabrechnungZeile> abrechnungszeilen;

  /// Die festgehaltenen Abrechnungen, neueste zuerst.
  late final List<AbrechnungMitVergleich> abrechnungen = [
    for (final a in abrechnungszeilen)
      (
        zeile: a,
        vergleich: rechneNach(
          von: a.von,
          bis: a.bis,
          anfangsstand: a.anfangsstand,
          endstand: a.endstand,
          kosten: a.kosten,
          abschlaege: a.abschlaege,
        ),
      ),
  ];

  /// Was sich aus dem Preisverlauf an Terminen ergibt.
  final List<Preistermin> preistermine;

  /// Vorrat: Durchschnittspreis je Einheit am Stichtag; `null` ohne Lieferung.
  final double? einheitspreis;

  /// Die Preise, mit denen gerechnet wird: beim Vorrat die Durchschnitts-
  /// preise aus den Lieferungen samt den festen Kosten der Preisstände.
  final Preisverlauf rechenpreise;

  /// Rechnet einen Stand des Zählers (oder einen Bestand) in die
  /// durchlaufende Zählung um.
  final double Function(DateTime tag, double stand) durchlaufend;

  /// Einheit, in der abgerechnet wird.
  String get abrechnungseinheit =>
      zeile.abrechnungseinheit.isEmpty ? zeile.einheit : zeile.abrechnungseinheit;

  /// Ob Zähler- und Abrechnungseinheit sich unterscheiden (Gas: m³ und kWh).
  bool get rechnetUm => abrechnungseinheit != zeile.einheit;

  /// Rechnet einen Abrechnungszeitraum nach; die Stände sind die des Zählers,
  /// wie sie auf der Abrechnung stehen.
  Abrechnungsvergleich rechneNach({
    required DateTime von,
    required DateTime bis,
    required double anfangsstand,
    required double endstand,
    double? kosten,
    double? abschlaege,
  }) =>
      berechneAbrechnung(
        von: von,
        bis: bis,
        anfangsstand: durchlaufend(von, anfangsstand),
        endstand: durchlaufend(bis, endstand),
        ablesungen: [
          for (final a in ablesungen) (datum: a.verbrauch.datum, stand: a.verbrauch.stand),
        ],
        preise: rechenpreise,
        gutschriften: [for (final g in gutschriften) (datum: g.datum, betrag: g.betrag)],
        kosten: kosten,
        abschlaege: abschlaege,
      );

  /// Die übrigen Ablesungen zum Vergleich – ohne die mit [ablesungId], die
  /// gerade bearbeitet wird.
  Ablesevergleich vergleichOhne(int? ablesungId) => Ablesevergleich(
        andere: [
          for (final a in ablesungen)
            if (a.zeile.id != ablesungId)
              (datum: a.zeile.datum, stand: a.zeile.stand, neuerStand: a.zeile.neuerStand),
        ],
        beginn: zeile.abrechnungsbeginn == null || zeile.standBeiBeginn == null
            ? null
            : (datum: zeile.abrechnungsbeginn!, stand: zeile.standBeiBeginn!),
        lieferungen: zeile.istVorrat
            ? [for (final l in lieferungen) (datum: l.datum, menge: l.menge, betrag: l.betrag)]
            : null,
      );
}

Preisstand _preisstand(PreisstandZeile p, List<PreisbestandteilZeile> teile) => Preisstand(
      gueltigAb: p.gueltigAb,
      abschlagMonat: p.abschlagMonat,
      faktor: p.faktor,
      anbieter: p.anbieter,
      tarif: p.tarif,
      preisgarantieBis: p.preisgarantieBis,
      notiz: p.notiz,
      bestandteile: [
        for (final t in teile)
          Preisbestandteil(bezeichnung: t.bezeichnung, art: Preisart.aus(t.art), betrag: t.betrag),
      ],
    );

/// Alle Zähler und Vorräte mit Stand zum Stichtag.
final zaehleruebersichtProvider = Provider<AsyncValue<List<ZaehlerMitStand>>>((ref) {
  final zaehler = ref.watch(_zaehlerzeilenProvider);
  final staende = ref.watch(_standzeilenProvider);
  final preiszeilen = ref.watch(_preiszeilenProvider);
  final bestandteile = ref.watch(_bestandteilzeilenProvider);
  final gutschriften = ref.watch(_gutschriftzeilenProvider);
  final lieferungen = ref.watch(_lieferungszeilenProvider);
  final abrechnungen = ref.watch(_abrechnungszeilenProvider);
  final einstellungen = ref.watch(einstellungenProvider);
  final planjahr = ref.watch(planjahrProvider);
  final stichtag = ref.watch(stichtagProvider);

  for (final quelle in <AsyncValue<Object?>>[
    zaehler, staende, preiszeilen, bestandteile, gutschriften, lieferungen, abrechnungen,
    einstellungen,
  ]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }
  if (planjahr == null) {
    final wert = einstellungen.requireValue[Einstellung.planjahr.schluessel];
    return AsyncError(PlanjahrUnlesbar(wert), StackTrace.current);
  }

  const e = Einstellung.ableseintervallTage;
  final intervall =
      int.tryParse(einstellungen.requireValue[e.schluessel] ?? '') ?? int.parse(e.vorgabe!);

  // Die Bestandteile kommen nach Preisstand und Position geordnet.
  final teileJeStand = <int, List<PreisbestandteilZeile>>{};
  for (final t in bestandteile.requireValue) {
    teileJeStand.putIfAbsent(t.preisstandId, () => []).add(t);
  }

  return AsyncData([
    for (final z in zaehler.requireValue)
      () {
        final eigene = staende.requireValue.where((s) => s.zaehlerId == z.id).toList()
          ..sort((a, b) => a.datum.compareTo(b.datum));
        final preisstaende = [
          for (final p in preiszeilen.requireValue)
            if (p.zaehlerId == z.id) (zeile: p, stand: _preisstand(p, teileJeStand[p.id] ?? [])),
        ]..sort((a, b) => a.zeile.gueltigAb.compareTo(b.zeile.gueltigAb));
        final preise = Preisverlauf([for (final p in preisstaende) p.stand]);
        final eigeneGutschriften =
            gutschriften.requireValue.where((g) => g.zaehlerId == z.id).toList();
        final boni = [for (final g in eigeneGutschriften) (datum: g.datum, betrag: g.betrag)];
        final eigeneLieferungen =
            lieferungen.requireValue.where((l) => l.zaehlerId == z.id).toList();

        // Zähler und Vorrat rechnen gleich – mit durchlaufenden Ständen:
        // beim Zähler über einen Wechsel hinweg, beim Vorrat als gedachter
        // Zähler aus Lieferungen und Bestand.
        final List<Ablesung> reihe;
        final double Function(DateTime tag, double stand) durchlaufend;
        var beginn = z.abrechnungsbeginn;
        var anfang = z.standBeiBeginn;
        var rechenpreise = preise;
        Vorratsangaben? vorrat;
        if (z.istVorrat) {
          final bestaende = [for (final s in eigene) (datum: s.datum, stand: s.stand)];
          // Ohne „Auswertung ab“ zählt ab der ersten Bestandsablesung.
          if (beginn == null) {
            beginn = bestaende.firstOrNull?.datum;
            anfang = bestaende.firstOrNull?.stand;
          }
          final rechnung = Vorratsrechnung(
            bestaende: [
              if (beginn != null && anfang != null && bestaende.every((b) => b.datum != beginn))
                (datum: beginn, stand: anfang),
              ...bestaende,
            ],
            lieferungen: [
              for (final l in eigeneLieferungen) (datum: l.datum, menge: l.menge, betrag: l.betrag),
            ],
          );
          durchlaufend = rechnung.alsZaehlerstand;
          rechenpreise = preise.mitEinheitspreisen(rechnung.einheitspreise);
          final letzte = bestaende.lastOrNull;
          vorrat = (
            letzterBestand: letzte?.stand ?? 0,
            seitherGeliefert: letzte == null
                ? 0
                : rechnung.geliefertBis(stichtag) - rechnung.geliefertBis(letzte.datum),
            meldebestand: z.meldebestand,
          );
          reihe = [
            for (final b in bestaende) (datum: b.datum, stand: durchlaufend(b.datum, b.stand)),
          ];
        } else {
          final standreihe = Standreihe([
            for (final s in eigene) (datum: s.datum, stand: s.stand, neuerStand: s.neuerStand),
          ]);
          durchlaufend = standreihe.durchlaufend;
          reihe = standreihe.ablesungen;
        }

        // Der Stand bei Beginn zählt wie eine Ablesung, solange es bis dahin
        // keine gibt – sonst fehlte der Verbrauch bis zur ersten Ablesung.
        final Ablesung? beginnstand = beginn != null &&
                anfang != null &&
                reihe.isNotEmpty &&
                reihe.first.datum.isAfter(beginn)
            ? (datum: beginn, stand: durchlaufend(beginn, anfang))
            : null;
        final versatz = beginnstand == null ? 0 : 1;
        final verbrauch = berechneAblesungen(
          [?beginnstand, ...reihe],
          preise: rechenpreise,
        );
        return ZaehlerMitStand(
          zeile: z,
          stand: berechneZaehler(
            preise: rechenpreise,
            abrechnungsbeginn: beginn,
            standBeiBeginn: beginn == null || anfang == null ? null : durchlaufend(beginn, anfang),
            ablesungen: reihe,
            stichtag: stichtag,
            ableseintervallTage: intervall,
            gutschriften: boni,
            vorrat: vorrat,
          ),
          // Beide Listen sind nach Datum sortiert; je Tag gibt es nur eine Ablesung.
          ablesungen: [
            for (final (i, s) in eigene.indexed) (zeile: s, verbrauch: verbrauch[i + versatz]),
          ],
          jahr: berechneJahresverbrauch(verbrauch, planjahr),
          preisstaende: preisstaende,
          preise: preise,
          gutschriften: eigeneGutschriften,
          lieferungen: eigeneLieferungen,
          abrechnungszeilen:
              abrechnungen.requireValue.where((a) => a.zaehlerId == z.id).toList(),
          preistermine: z.istVorrat
              ? const []
              : berechnePreistermine(
                  preise,
                  stichtag: stichtag,
                  ablesetage: {for (final s in eigene) s.datum},
                ),
          einheitspreis: z.istVorrat && eigeneLieferungen.isNotEmpty
              ? rechenpreise.am(stichtag)?.arbeitspreis
              : null,
          rechenpreise: rechenpreise,
          durchlaufend: durchlaufend,
        );
      }(),
  ]);
});
