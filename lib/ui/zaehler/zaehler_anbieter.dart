import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/db/datenbank.dart';
import '../../data/zaehler_repository.dart';
import '../../domain/nebenkosten/quote.dart' show geltendeQuote;
import '../../domain/nebenkosten/wohnung.dart';
import '../../domain/zaehler/ablesepruefung.dart';
import '../../domain/zaehler/jahresrechnung.dart';
import '../../domain/zaehler/preise.dart';
import '../../domain/zaehler/zaehler.dart';
import 'wohnungen_anbieter.dart';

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

/// Eine festgehaltene Abrechnung neben der Rechnung der App. Ihre Beträge sind
/// die vollen; `quote` ist der Anteil des Haushalts beim Festhalten, `null`
/// heißt „zählt voll“. Ein später geänderter Anteil der Wohnung ändert ihn nicht.
typedef AbrechnungMitVergleich = ({
  ZaehlerabrechnungZeile zeile,
  Abrechnungsvergleich vergleich,
  double? quote,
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
    required this.wohnung,
    required this.stichtag,
  });

  final ZaehlerZeile zeile;

  /// Die Wohnung des Zählers; `null`: keine oder nicht lesbar.
  final Wohnung? wohnung;
  final DateTime stichtag;

  /// Die Prognose mit den vollen Beträgen, auch wenn nur ein Anteil zählt.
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
        quote: geltendeQuote(a.quote),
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

  /// Ob ein letzter Tag eingetragen ist. Danach richten sich Anzeige, Auswahl
  /// und Termine; nach Zeiträumen fragt [laeuftAm].
  bool get istAbgeschlossen => zeile.abgeschlossenAm != null;

  /// Der Anteil des Haushalts an Kosten und Abschlägen des laufenden Jahres;
  /// `null`: Der Zähler zählt voll.
  double? get quote => zeile.mitQuote == true ? wohnung?.wirksameQuote : null;

  /// Was von [voll] auf den Haushalt entfällt; ohne [quote] genau [voll].
  double haushalt(double voll) => switch (quote) { null => voll, final q => voll * q };

  /// Wann das Abrechnungsjahr endet und ob seine Jahresrechnung fehlt; `null`
  /// bei Vorrat, abgeschlossenem Zähler oder fehlendem Beginn.
  Jahresrechnungslage? get jahresrechnung => jahresrechnungslage(
        medium: zeile.medium,
        istVorrat: zeile.istVorrat,
        abrechnungsbeginn: zeile.abrechnungsbeginn,
        abgeschlossenAm: zeile.abgeschlossenAm,
        stichtag: stichtag,
      );

  /// Einheit, in der abgerechnet wird.
  String get abrechnungseinheit =>
      zeile.abrechnungseinheit.isEmpty ? zeile.einheit : zeile.abrechnungseinheit;

  /// Ob Zähler- und Abrechnungseinheit sich unterscheiden (Gas: m³ und kWh).
  bool get rechnetUm => abrechnungseinheit != zeile.einheit;

  /// Rechnet einen Abrechnungszeitraum nach; die Stände sind die des Zählers,
  /// wie sie auf der Abrechnung stehen. [mitAblesungen] ersetzt die
  /// gespeicherten Ablesungen des Zählers, etwa durch die, die nach dem
  /// Speichern dastehen; ein Vorrat rechnet immer mit seinen Beständen.
  Abrechnungsvergleich rechneNach({
    required DateTime von,
    required DateTime bis,
    required double anfangsstand,
    required double endstand,
    double? kosten,
    double? abschlaege,
    Iterable<Rohablesung>? mitAblesungen,
  }) {
    final reihe = mitAblesungen == null || zeile.istVorrat ? null : Standreihe(mitAblesungen);
    final umgerechnet = reihe?.durchlaufend ?? durchlaufend;
    return berechneAbrechnung(
      von: von,
      bis: bis,
      anfangsstand: umgerechnet(von, anfangsstand),
      endstand: umgerechnet(bis, endstand),
      ablesungen: reihe?.ablesungen ??
          [for (final a in ablesungen) (datum: a.verbrauch.datum, stand: a.verbrauch.stand)],
      preise: rechenpreise,
      gutschriften: [for (final g in gutschriften) (datum: g.datum, betrag: g.betrag)],
      kosten: kosten,
      abschlaege: abschlaege,
    );
  }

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

/// Zu jedem Zähler seine Wohnung, für Sprünge dorthin; leer, solange die Zähler
/// laden oder sich nicht lesen lassen.
final zaehlerwohnungenProvider = Provider<Map<int, int?>>((ref) => {
      for (final z in ref.watch(zaehleruebersichtProvider).value ?? const <ZaehlerMitStand>[])
        z.zeile.id: z.wohnung?.id,
    });

/// Die Zähler, denen auch nach dem erwarteten Tag die Jahresabrechnung fehlt.
List<ZaehlerMitStand> ohneJahresabrechnung(Iterable<ZaehlerMitStand> zaehler) => [
      for (final z in zaehler)
        if (z.jahresrechnung?.stufe == Jahresrechnungsstufe.fehlt) z,
    ];

/// Die Abschläge im Jahr, mit denen gerechnet wird. Was keine Zahl von 0 bis 12
/// ist, gilt als nicht angegeben: Eine beschädigte Zeile soll nicht die
/// Prognose des Zählers verfälschen.
int? _abschlaegeJahr(int? gespeichert) =>
    gespeichert != null && gespeichert >= 0 && gespeichert <= 12 ? gespeichert : null;

/// Nach so vielen Tagen erinnert die App an die nächste Ablesung. Am Zähler
/// heißt 0 „nie erinnern“ (hier `null`); leer oder unbrauchbar gilt die
/// [einstellung].
int? _ableseintervall(int? amZaehler, int einstellung) => switch (amZaehler) {
      0 => null,
      final tage? when tage >= 1 && tage <= 366 => tage,
      _ => einstellung,
    };

Preisstand _preisstand(PreisstandZeile p, List<PreisbestandteilZeile> teile) => Preisstand(
      gueltigAb: p.gueltigAb,
      abschlagMonat: p.abschlagMonat,
      abschlaegeJahr: _abschlaegeJahr(p.abschlaegeJahr),
      mitgeteiltAm: p.mitgeteiltAm,
      faktor: p.faktor,
      anbieter: p.anbieter,
      tarif: p.tarif,
      preisgarantieBis: p.preisgarantieBis,
      notiz: p.notiz,
      bestandteile: [
        for (final t in teile)
          Preisbestandteil(
            bezeichnung: t.bezeichnung,
            art: Preisart.aus(t.art),
            betrag: t.betrag,
            zaehlwerk: t.zaehlwerk,
            ohneAbzugszaehler: t.ohneAbzugszaehler,
          ),
      ],
    );

/// Der Anfang der festgehaltenen Abrechnung, in deren Zeitraum der [tag] fällt;
/// am ersten Tag selbst gibt es noch keinen Verbrauch. Überschneiden sich
/// mehrere, gilt die mit dem frühesten Anfang, bei gleichem die zuletzt
/// festgehaltene – unabhängig davon, wie [abrechnungen] geordnet sind.
Ablesung? _abrechnungsanfang(Iterable<ZaehlerabrechnungZeile> abrechnungen, DateTime tag) {
  ZaehlerabrechnungZeile? erste;
  for (final a in abrechnungen) {
    if (!a.von.isBefore(tag) || a.bis.isBefore(tag)) continue;
    if (erste == null ||
        a.von.isBefore(erste.von) ||
        (a.von == erste.von && a.id > erste.id)) {
      erste = a;
    }
  }
  return erste == null ? null : (datum: erste.von, stand: erste.anfangsstand);
}

/// Alle Zähler und Vorräte mit Stand zum Stichtag, auch abgeschlossene und die
/// jeder Wohnung: Welche zu sehen sind, entscheidet die Verwendung. Lassen sich
/// die Wohnungen nicht lesen, bleiben die Zähler und zählen voll.
final zaehleruebersichtProvider = Provider<AsyncValue<List<ZaehlerMitStand>>>((ref) {
  final zaehler = ref.watch(_zaehlerzeilenProvider);
  final staende = ref.watch(_standzeilenProvider);
  final preiszeilen = ref.watch(_preiszeilenProvider);
  final bestandteile = ref.watch(_bestandteilzeilenProvider);
  final gutschriften = ref.watch(_gutschriftzeilenProvider);
  final lieferungen = ref.watch(_lieferungszeilenProvider);
  final abrechnungen = ref.watch(_abrechnungszeilenProvider);
  final einstellungen = ref.watch(einstellungenProvider);
  final wohnungen = ref.watch(wohnungenProvider);
  final planjahr = ref.watch(planjahrProvider);
  final stichtag = ref.watch(stichtagProvider);

  for (final quelle in <AsyncValue<Object?>>[
    zaehler, staende, preiszeilen, bestandteile, gutschriften, lieferungen, abrechnungen,
    einstellungen,
  ]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }
  if (!wohnungen.hasError && !wohnungen.hasValue) return const AsyncLoading();
  if (planjahr == null) {
    final wert = einstellungen.requireValue[Einstellung.planjahr.schluessel];
    return AsyncError(PlanjahrUnlesbar(wert), StackTrace.current);
  }

  const e = Einstellung.ableseintervallTage;
  final intervall =
      int.tryParse(einstellungen.requireValue[e.schluessel] ?? '') ?? int.parse(e.vorgabe!);

  final wohnungMit = {
    if (!wohnungen.hasError)
      for (final w in wohnungen.requireValue) w.id: w,
  };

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
        final eigeneAbrechnungen =
            abrechnungen.requireValue.where((a) => a.zaehlerId == z.id).toList();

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
        // Ist das Jahr dieser Ablesung schon abgerechnet, liegt der Beginn
        // hinter ihr; dann zählt der Anfang der Abrechnung. Das gilt nur für
        // den Verbrauch je Ablesung und je Monat, nicht für die Prognose. Ein
        // Vorrat behält allein seinen Beginn.
        final Ablesung? anfangsstand;
        if (reihe.isEmpty) {
          anfangsstand = null;
        } else if (beginn != null && anfang != null && reihe.first.datum.isAfter(beginn)) {
          anfangsstand = (datum: beginn, stand: anfang);
        } else {
          anfangsstand =
              z.istVorrat ? null : _abrechnungsanfang(eigeneAbrechnungen, reihe.first.datum);
        }
        final Ablesung? ersterStand = anfangsstand == null
            ? null
            : (
                datum: anfangsstand.datum,
                stand: durchlaufend(anfangsstand.datum, anfangsstand.stand),
              );
        final versatz = ersterStand == null ? 0 : 1;
        final verbrauch = berechneAblesungen(
          [?ersterStand, ...reihe],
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
            ableseintervallTage: _ableseintervall(z.ableseintervallTage, intervall),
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
          abrechnungszeilen: eigeneAbrechnungen,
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
          wohnung: wohnungMit[z.objektId],
          stichtag: stichtag,
        );
      }(),
  ]);
});
