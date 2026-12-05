import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/db/datenbank.dart';
import '../../data/posten_repository.dart';
import '../../data/zuschuesse_repository.dart';
import '../../domain/kredite/kreditrechner.dart';
import '../../domain/zuschuesse/zuschuesse.dart';
import '../einstellungen/einstellungen_anbieter.dart';
import '../kredite/kredite_anbieter.dart';
import '../posten/posten_anbieter.dart';
import '../rente/rente_anbieter.dart';
import '../steuer/steuer_anbieter.dart';

/// Parameter, mit denen die Prüfung rechnet und die die Oberfläche erklärt.
/// Fehlt einer, meldet das schon der Anbieter und nicht erst das Zeichnen.
const _parameter = [
  'P_WoGFaktor',
  'P_WoGMin',
  'P_WoGAbzug',
  'P_WoGBewirt',
  'P_WoGKlimaMehr',
  'P_WoGHeizMehr',
  'P_WKRente',
  'P_FBSchwerb',
  'P_FBAlleinerz',
  'P_KiG',
  'P_KiZMax',
  'P_KiZAnr',
  'P_KiZMinPaar',
  'P_KiZMinAllein',
  'P_RBPaar',
  'P_RBSingle',
  'P_RiesterGrund',
  'P_RiesterKind',
  'P_VLMax',
  'P_VLFonds',
  'P_VLBau',
  'P_VLGrenze',
  'P_WoPMax',
  'P_WoPSatz',
  'P_WoPGrenze',
  'P_EntlAllein',
];

final zuschuesseRepositoryProvider = Provider<ZuschuesseRepository>(
  (ref) => ZuschuesseRepository(ref.watch(datenbankProvider)),
);

/// Die gespeicherten Angaben zu Haushalt, Wohnung und Szenario; `null`,
/// solange noch nichts gespeichert ist.
final zuschussangabenProvider = StreamProvider<ZuschussangabenZeile?>(
  (ref) => ref.watch(zuschuesseRepositoryProvider).beobachteAngaben(),
);

/// Die Prüfung der Zuschüsse mit allem, was die Oberfläche dazu zeigt.
class Zuschussuebersicht {
  const Zuschussuebersicht({
    required this.pruefung,
    required this.namen,
    required this.stichtag,
    required this.parameterStand,
  });

  final Zuschusspruefung pruefung;

  /// Anzeigenamen von Person 1 und Person 2.
  final (String, String) namen;
  final DateTime stichtag;

  /// Jüngstes Jahr, ab dem einer der Parameter gilt.
  final int parameterStand;

  /// Jahr, dessen Einkommen und Parameter die Prüfung ansetzt: das Planjahr.
  int get jahr => pruefung.parameter.jahr;
}

Zuschusseingaben _eingaben(ZuschussangabenZeile? z) => z == null
    ? const Zuschusseingaben()
    : Zuschusseingaben(
        mietenstufe: z.mietenstufe,
        erwachsene: z.erwachsene,
        bruttokaltmiete: z.bruttokaltmiete,
        heizkosten: z.heizkosten,
        alleinerziehend: z.alleinerziehend,
        schwerbehinderte: z.schwerbehinderte,
        unterhalt: z.unterhalt,
        freibetragGrundrente: z.freibetragGrundrente,
        wohnform: z.wohnform,
        wohnflaeche: z.wohnflaeche,
        zinsen: z.zinsen,
        tilgung: z.tilgung,
        grundsteuer: z.grundsteuer,
        verwaltungskosten: z.verwaltungskosten,
        kalteNebenkosten: z.kalteNebenkosten,
        sonstigeEinkuenfte1: z.sonstigeEinkuenfte1,
        sonstigeEinkuenfte2: z.sonstigeEinkuenfte2,
        szenarioMitglieder: z.szenarioMitglieder,
        szenarioWohnform: z.szenarioWohnform,
        szenarioEinkommen: z.szenarioEinkommen,
      );

/// Die Prüfung der Zuschüsse zum Stichtag: Einkommen aus der Steuerschätzung
/// des Planjahres, Renten aus der Rentenplanung, dazu Personen, Einnahmen,
/// Belege und Kredite.
final zuschussuebersichtProvider = Provider<AsyncValue<Zuschussuebersicht>>((ref) {
  final stichtag = ref.watch(stichtagProvider);
  final jahr = ref.watch(planjahrProvider) ?? stichtag.year;
  final angaben = ref.watch(zuschussangabenProvider);
  final steuer = ref.watch(steueruebersichtFuerProvider(jahr));
  final rente = ref.watch(rentenuebersichtProvider);
  final personen = ref.watch(personenProvider);
  final einnahmen = ref.watch(postenuebersichtProvider(Postenart.einnahme));
  final belege = ref.watch(belegkategorienProvider);
  final kredite = ref.watch(kredituebersichtProvider);
  final parameter = ref.watch(parameterjahrProvider(jahr));

  for (final quelle in <AsyncValue<Object?>>[
    angaben,
    steuer,
    rente,
    personen,
    einnahmen,
    belege,
    kredite,
    parameter,
  ]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }

  try {
    final satz = parameter.requireValue.satz;
    for (final schluessel in _parameter) {
      satz.wert(schluessel);
    }
    return AsyncData(
      Zuschussuebersicht(
        pruefung: Zuschusspruefung.berechne(
          eingaben: _eingaben(angaben.requireValue),
          grundlagen: Zuschussgrundlagen.aus(
            steuer: steuer.requireValue.schaetzung,
            rente: rente.requireValue.planung,
            personenstatus: [for (final p in personen.requireValue) p.status],
            einnahmen: [
              for (final p in einnahmen.requireValue)
                (kategorie: p.posten.kategorie, monatlich: p.monatlich),
            ],
            belegkategorien: belege.requireValue,
            kredite: [
              for (final k in kredite.requireValue)
                (
                  verwendung: k.zeile.verwendung,
                  laeuft: k.stand.status == KreditStatus.laeuft,
                  zinsen: k.stand.zinsenNaechsteRate,
                  tilgung: k.stand.tilgungNaechsteRate,
                ),
            ],
          ),
          parameter: satz,
        ),
        namen: ref.watch(personennamenProvider),
        stichtag: stichtag,
        parameterStand: parameter.requireValue.stand,
      ),
    );
  } on StateError catch (fehler, spur) {
    // Ein Parameter fehlt in den Einstellungen.
    return AsyncError(fehler, spur);
  }
});
