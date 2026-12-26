import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/steuerarchiv.dart' show erklaerungsdatenAus;
import '../../domain/konten/kontostand.dart' show centVon, unterschiedAufCent;
import '../../domain/steuer/abgabe.dart';
import '../../domain/steuer/erklaerung.dart';
import '../../domain/steuer/steuerbelege.dart' show Belegperson;
import '../../domain/steuer/steuerposten.dart' show ergebnistext;
import '../../domain/steuer/vorauszahlungen.dart' show nichtsEigenes;
import '../design/tokens.dart';
import '../widgets/aufzaehlung.dart';
import '../widgets/ohne_tastenwiederholung.dart';
import '../widgets/status_chip.dart';
import 'erklaerung_dialoge.dart';
import 'erklaerungen_anbieter.dart';

// ---- In welcher Lage eine Erklärung ist ----

bool _eigenerStand(Erklaerungslage l, Erklaerungsstand stand) =>
    l.stand == stand && l.standquelle != Standquelle.archiv;

bool _hatBescheid(Erklaerungslage l) => _eigenerStand(l, Erklaerungsstand.bescheid);

bool _ohneErklaerung(Erklaerungslage l) => _eigenerStand(l, Erklaerungsstand.keineErklaerung);

bool _mitTerminen(Erklaerungslage l) =>
    l.schluessel.steuerjahr >= ersterSteuerjahrMitTerminen;

/// Die Pflicht zählt hier so, wie sie einen Termin auslöst: In einem ganz leeren
/// Jahr sagt eine nur vorsorglich angenommene Pflicht nichts aus.
bool _pflichtWirkt(Erklaerungslage l) =>
    l.pflicht.wirkt(jahrHatEinkuenfte: !l.jahrOhneAngaben);

bool _pflichtOderMoeglich(Erklaerungslage l) =>
    _pflichtWirkt(l) || l.pflicht.lage == Pflichtlage.moeglich;

/// Noch zu erledigen, ab dem ersten Jahr mit Terminen.
bool _unerledigt(Erklaerungslage l) => _mitTerminen(l) && l.stand == Erklaerungsstand.offen;

bool _ohneEigeneAngaben(Erklaerungslage l) =>
    _unerledigt(l) && !_pflichtOderMoeglich(l) && !l.zaehlt;

bool _nochOhneAngaben(Erklaerungslage l) =>
    _unerledigt(l) &&
    !_pflichtOderMoeglich(l) &&
    l.zaehlt &&
    !l.schaetzung.hatLohnOderRente;

bool _fristAbgelaufen(Erklaerungslage l, DateTime stichtag) =>
    l.frist != null && ueberschritten(l.frist!, stichtag);

// ---- Texte ----

/// Typ und Text des Status-Chips.
(StatusTyp, String) erklaerungschip(Erklaerungslage l, DateTime stichtag) {
  if (_hatBescheid(l)) return (StatusTyp.positiv, 'Bescheid da');
  if (_ohneErklaerung(l)) return (StatusTyp.neutral, 'Keine Erklärung');
  if (l.stand == Erklaerungsstand.abgegeben) return (StatusTyp.positiv, 'Abgegeben');
  if (!_mitTerminen(l)) return (StatusTyp.neutral, 'Kein Bescheid eingetragen');
  if (l.standquelle == Standquelle.archiv) {
    return (StatusTyp.neutral, 'Im Jahresabschluss erledigt');
  }
  final abgelaufen = _fristAbgelaufen(l, stichtag);
  if (_pflichtOderMoeglich(l) && abgelaufen) return (StatusTyp.kritisch, 'Frist abgelaufen');
  if (_pflichtWirkt(l)) return (StatusTyp.warnung, 'Offen');
  if (l.pflicht.lage == Pflichtlage.moeglich) return (StatusTyp.warnung, 'Bitte prüfen');
  if (!l.zaehlt) return (StatusTyp.neutral, 'Ohne eigene Angaben');
  if (!l.schaetzung.hatLohnOderRente) return (StatusTyp.neutral, 'Noch ohne Angaben');
  // Eine freiwillige Abgabe ist danach nicht mehr möglich, versäumt ist nichts.
  if (abgelaufen) return (StatusTyp.neutral, 'Frist abgelaufen');
  return (StatusTyp.info, 'Offen');
}

/// Ob daneben der Chip „vorläufiger Lohn“ steht: solange die gezeigte Schätzung
/// darauf beruht. Nach der Abgabe steht es in der Zeile der festgehaltenen.
bool vorlaeufigerLohn(Erklaerungslage l) =>
    _unerledigt(l) && l.zaehlt && l.schaetzung.vorlaeufig;

/// Die zweite Zeile: Frist und Pflicht, oder seit wann der Stand gilt.
String standzeile(Erklaerungslage l, DateTime stichtag) {
  final jahr = l.schluessel.steuerjahr;
  if (_hatBescheid(l)) return _bescheidzeile(l, stichtag);
  if (_ohneErklaerung(l)) return 'Am ${datumText(l.zeile!.keineErklaerungAm!)} festgelegt';
  if (l.standquelle == Standquelle.archiv) {
    // Ohne Betrag steht dort kein Ergebnis, sondern dass es keine Erklärung gibt.
    final satz = l.stand == Erklaerungsstand.keineErklaerung
        ? 'Im Jahresabschluss $jahr steht „keine Erklärung“.'
        : 'Im Jahresabschluss $jahr steht schon das endgültige Ergebnis.';
    return _mitTerminen(l) ? satz : '$satz Den Bescheid kannst du nachtragen.';
  }
  if (l.stand == Erklaerungsstand.abgegeben) {
    final tag = datumText(l.abgegebenAm!);
    if (l.standquelle == Standquelle.alterHaken) return 'In der Terminliste abgehakt am $tag';
    return 'Abgegeben am $tag${l.zeile?.beratung ?? false ? ' · mit Beratung' : ''}';
  }
  if (!_mitTerminen(l)) return hinweisOhneFrist;
  if (_ohneEigeneAngaben(l)) {
    return '${nichtsEigenes(_name(l), offeneRaten: l.offeneEigeneRaten)}. Diese Erklärung zählt '
        'in der Schätzung nicht mit.';
  }
  if (_nochOhneAngaben(l)) {
    return 'Noch ohne Arbeitslohn und Renten – trag sie in ihren Bereichen ein.';
  }
  return fristzeile(l, stichtag);
}

/// Nur bei zwei Erklärungen gibt es eine, die nicht zählt – dann mit Namen.
String _name(Erklaerungslage l) => l.name ?? l.schluessel.person.bezeichnung;

/// Datum des Bescheids und was danach noch läuft. Ein Tag, der vorbei ist,
/// steht nicht mehr da.
String _bescheidzeile(Erklaerungslage l, DateTime stichtag) {
  final zeile = l.zeile!;
  final einspruch = l.einspruchsende;
  final zahltag = l.zahltag;
  return [
    'Bescheid vom ${datumText(zeile.bescheidVom!)}',
    if (_mitTerminen(l)) ...[
      if (einspruch != null && !ueberschritten(einspruch, stichtag))
        'Einspruch voraussichtlich bis ${datumText(einspruch)}',
      if (zahltag != null && !l.postenDeckt && !ueberschritten(zahltag, stichtag))
        '${zeile.zahlbarBis == null ? 'voraussichtlich zahlbar' : 'zahlbar'} bis '
            '${datumText(zahltag)}',
    ],
  ].join(' · ');
}

/// Die dritte Zeile: das Ergebnis, [betont], oder warum es keines gibt.
typedef Ergebniszeile = ({String text, bool betont});

/// `null`, wenn es nichts zu nennen gibt.
Ergebniszeile? ergebniszeile(Erklaerungslage l) {
  if (_hatBescheid(l)) {
    final ergebnis = l.zeile!.bescheidErgebnis!;
    return (
      text: switch (centVon(ergebnis).sign) {
        0 => 'Laut Bescheid weder Erstattung noch Nachzahlung',
        1 => 'Erstattung laut Bescheid: ${euro(ergebnis)}',
        _ => 'Nachzahlung laut Bescheid: ${euro(ergebnis.abs())}',
      },
      betont: true,
    );
  }
  if (l.stand == Erklaerungsstand.abgegeben) {
    final festgehalten = l.festgehalten;
    if (festgehalten == null) {
      // Abgehakt wurde nur in der Terminliste. Ohne Schätzung bleibt auch die
      // Abgabe einer Erklärung, die nicht zählt.
      return (
        text: l.standquelle == Standquelle.alterHaken
            ? hinweisAbgehaktOhneSchaetzung
            : hinweisAbgabeOhneSchaetzung,
        betont: false,
      );
    }
    return (
      text: 'Schätzung bei Abgabe: ${ergebnistext(festgehalten.ergebnis)}'
          '${festgehalten.vorlaeufig ? ' · mit vorläufigem Lohn' : ''}',
      betont: true,
    );
  }
  if (!_unerledigt(l) || _ohneEigeneAngaben(l) || _nochOhneAngaben(l)) return null;
  if (l.zaehlt) {
    return (text: 'Geschätzt: ${ergebnistext(l.schaetzung.erstattung)}', betont: true);
  }
  final offeneRaten = l.offeneEigeneRaten;
  final anfang = nichtsEigenes(_name(l), offeneRaten: offeneRaten);
  return (
    text: offeneRaten == 0
        ? '$anfang, in der Schätzung zählt diese Erklärung nicht mit.'
        : '$anfang. In der Schätzung zählt diese Erklärung nicht mit.',
    betont: false,
  );
}

/// Welcher Teil der gemeinsamen Belege wegfällt, weil die Erklärung nicht
/// zählt; `null` ohne einen solchen Betrag.
String? verfallzeile(Erklaerungslage l) {
  final belege = l.verfallend?.belege ?? 0;
  return _unerledigt(l) && belege > 0
      ? 'Diese Hälfte der gemeinsamen Belege fällt weg: ${euro(belege)}'
      : null;
}

/// Ebenso der Teil der gemeinsamen Vorauszahlungen, der wegfällt.
String? ratenverfallzeile(Erklaerungslage l) {
  final raten = l.verfallend?.vorauszahlungen ?? 0;
  return _unerledigt(l) && raten > 0
      ? 'Dieser Teil der gemeinsamen Vorauszahlungen fällt weg: ${euro(raten)}'
      : null;
}

/// Die Schätzung neben dem Bescheid, Unterschiede auf den Cent; `null` ohne
/// Bescheid oder ohne Schätzung zum Vergleichen.
String? vergleichszeile(Erklaerungslage l) {
  final vergleich = l.vergleich;
  if (!_hatBescheid(l) || vergleich == null) return null;
  final bescheid = l.zeile!.bescheidErgebnis!;
  final abweichung = unterschiedAufCent(bescheid, vergleich.betrag);
  return [
    'Schätzung ${switch (vergleich.herkunft) {
      Vergleichsherkunft.abgabe => 'bei Abgabe',
      Vergleichsherkunft.jahresabschluss => 'beim Jahresabschluss',
    }} ${euroMitVorzeichen(vergleich.betrag)}',
    'Bescheid ${euroMitVorzeichen(bescheid)}',
    abweichung == 0
        ? 'keine Abweichung'
        : 'Abweichung ${euroMitVorzeichen(abweichung)}',
  ].join(' · ');
}

/// Ob der Vergleich mit dem Bescheid hinkt, weil seit der Abgabe Vorauszahlungen
/// dazugekommen oder weggefallen sind ([ratenabweichung]); `null` ohne Bescheid.
String? ratenabweichungszeile(Erklaerungslage l) => _hatBescheid(l) ? ratenabweichung(l) : null;

/// Bei „keine Erklärung“: dass trotzdem ein Grund für eine Pflicht zu sehen ist.
String? grundzeile(Erklaerungslage l) {
  if (!_ohneErklaerung(l) || !_mitTerminen(l) || !_pflichtOderMoeglich(l)) return null;
  final art = _pflichtWirkt(l) ? 'einen Grund' : 'einen möglichen Grund';
  return 'Die App sieht $art für eine Abgabepflicht: ${l.pflicht.grundtext}. Im Zweifel frag '
      'beim Finanzamt nach.';
}

/// Für wen „Steuerklasse eintragen …“ den Arbeitslohn öffnet: die erste Person
/// ohne Steuerklasse. `null`, solange die Prüfung nicht daran hängt.
Belegperson? ohneSteuerklasse(Erklaerungslage l) {
  if (!_unerledigt(l) ||
      l.pflicht.lage != Pflichtlage.moeglich ||
      !l.pflicht.pruefgruende.contains(Pruefgrund.steuerklasseFehlt)) {
    return null;
  }
  // Der Prüfgrund entsteht nur bei zwei Löhnen in einer gemeinsamen Erklärung.
  return (l.schaetzung.personen.first.angaben.steuerklasse ?? '').isEmpty
      ? Belegperson.person1
      : Belegperson.person2;
}

/// Klein im Kopf der Karte, wie weit beide Erklärungen sind. Nur wenn mit zweien
/// zu rechnen ist – „keine Erklärung“ zählt nicht dazu. Gilt für eine schon das
/// Ergebnis im Jahresabschluss, fehlt nichts mehr, und es steht keine Zahl da.
String? kartenzusatz(List<Erklaerungslage> lagen) {
  final erwartet = [
    for (final l in lagen)
      if (l.erwartet && l.stand != Erklaerungsstand.keineErklaerung) l,
  ];
  if (erwartet.length != 2 || erwartet.any((l) => l.standquelle == Standquelle.archiv)) {
    return null;
  }
  final bescheide = erwartet.where(_hatBescheid).length;
  if (bescheide > 0) return '$bescheide von 2 Bescheiden';
  final abgegeben = erwartet.where((l) => l.stand == Erklaerungsstand.abgegeben).length;
  return abgegeben > 0 ? '$abgegeben von 2 abgegeben' : null;
}

/// Die kleinen Sätze am Fuß der Karte.
List<String> fusssaetze(List<Erklaerungslage> lagen, DateTime stichtag) => [
      if (lagen.any((l) => l.offen)) hinweisKeinGrund,
      if (lagen.any((l) =>
          _hatBescheid(l) &&
          _mitTerminen(l) &&
          l.einspruchsende != null &&
          !ueberschritten(l.einspruchsende!, stichtag)))
        hinweisEinspruchGeschaetzt,
    ];

/// Ein anderes Steuerjahr mit offener Erklärung.
typedef OffenesJahr = ({int jahr, bool fristAbgelaufen});

/// Die Jahre hinter „Auch offen:“, aufsteigend und je Jahr einmal. Eine
/// abgelaufene Frist steht nur bei (möglicher) Pflicht dabei.
List<OffenesJahr> auchOffen(
  Iterable<Erklaerungslage> offen, {
  required int angezeigt,
  required DateTime stichtag,
}) {
  final jahre = <int, bool>{};
  for (final l in offen) {
    final jahr = l.schluessel.steuerjahr;
    if (jahr == angezeigt) continue;
    final abgelaufen = _pflichtOderMoeglich(l) && _fristAbgelaufen(l, stichtag);
    jahre[jahr] = (jahre[jahr] ?? false) || abgelaufen;
  }
  return [
    for (final jahr in jahre.keys.toList()..sort()) (jahr: jahr, fristAbgelaufen: jahre[jahr]!),
  ];
}

/// Meldet gespeicherte Stände, zu denen es bei der Form des Jahres keine
/// Erklärung gibt. Über die Bedienung entsteht das nicht; `null` ohne solche.
String? unpassendzeile(
  int jahr,
  List<Erklaerungsdaten> unpassend, {
  required String Function(Belegperson person) name,
}) {
  if (unpassend.isEmpty) return null;
  final wen = aufzaehlung([
    for (final u in unpassend)
      u.person == Belegperson.gemeinsam
          ? 'eine gemeinsame Steuererklärung'
          : 'eine eigene Steuererklärung von ${name(u.person)}',
  ]);
  return unpassend.length == 1
      ? 'Für $jahr ist $wen gespeichert, zu der die Angaben unter Haushalt nicht passen. Hier '
          'zählt sie nicht mit.'
      : 'Für $jahr sind $wen gespeichert, zu denen die Angaben unter Haushalt nicht passen. '
          'Hier zählen sie nicht mit.';
}

// ---- Handlungen ----

/// Was sich an einer Erklärung tun lässt.
enum Erklaerungsaktion {
  abgabeEintragen,
  abgabeBearbeiten,
  abgabeZuruecknehmen,
  bescheidEintragen,
  bescheidNachtragen,
  bescheidBearbeiten,
  bescheidEntfernen,
  fristUndPflicht,
  keineErklaerung,
  keineErklaerungZuruecknehmen;

  String text(int steuerjahr) => switch (this) {
        abgabeEintragen => 'Abgabe eintragen …',
        abgabeBearbeiten => 'Abgabe bearbeiten …',
        abgabeZuruecknehmen => 'Abgabe zurücknehmen …',
        bescheidEintragen => 'Bescheid eintragen …',
        bescheidNachtragen => 'Bescheid nachtragen …',
        bescheidBearbeiten => 'Bescheid bearbeiten …',
        bescheidEntfernen => 'Bescheid entfernen …',
        fristUndPflicht => 'Frist und Abgabepflicht …',
        keineErklaerung => 'Keine Erklärung für $steuerjahr …',
        // Wirkt sofort und ohne Rückfrage, daher ohne „…“.
        keineErklaerungZuruecknehmen => 'Zurücknehmen',
      };
}

/// Alle Handlungen haben dieselbe Signatur; was offen steht, liest jede frisch.
Future<void> _ausfuehren(
  Erklaerungsaktion aktion,
  BuildContext context,
  WidgetRef ref,
  Erklaerungsschluessel s,
) {
  final vorgang = switch (aktion) {
    Erklaerungsaktion.abgabeEintragen || Erklaerungsaktion.abgabeBearbeiten => zeigeAbgabe,
    Erklaerungsaktion.abgabeZuruecknehmen => abgabeZuruecknehmen,
    Erklaerungsaktion.bescheidEintragen ||
    Erklaerungsaktion.bescheidNachtragen ||
    Erklaerungsaktion.bescheidBearbeiten =>
      zeigeBescheid,
    Erklaerungsaktion.bescheidEntfernen => bescheidEntfernen,
    Erklaerungsaktion.fristUndPflicht => zeigeFristUndPflicht,
    Erklaerungsaktion.keineErklaerung => keineErklaerungFestlegen,
    Erklaerungsaktion.keineErklaerungZuruecknehmen => keineErklaerungZuruecknehmen,
  };
  return vorgang(context, ref, steuerjahr: s.steuerjahr, person: s.person);
}

/// Die Haupthandlung als Textknopf und die übrigen im Menü.
typedef Erklaerungsaktionen = ({Erklaerungsaktion? haupt, List<Erklaerungsaktion> menue});

/// Was zum Stand nicht passt, fehlt – es steht nicht ausgegraut da.
Erklaerungsaktionen erklaerungsaktionen(Erklaerungslage l) {
  final mitTerminen = _mitTerminen(l);
  if (_hatBescheid(l)) {
    return (
      haupt: Erklaerungsaktion.bescheidBearbeiten,
      menue: [
        if (mitTerminen && l.zeile?.abgegebenAm != null) Erklaerungsaktion.abgabeBearbeiten,
        Erklaerungsaktion.bescheidEntfernen,
      ],
    );
  }
  if (!mitTerminen) return (haupt: Erklaerungsaktion.bescheidNachtragen, menue: const []);
  if (_ohneErklaerung(l)) {
    return (
      haupt: Erklaerungsaktion.keineErklaerungZuruecknehmen,
      menue: const [Erklaerungsaktion.bescheidEintragen],
    );
  }
  if (l.stand == Erklaerungsstand.abgegeben) {
    return (
      haupt: Erklaerungsaktion.bescheidEintragen,
      menue: const [Erklaerungsaktion.abgabeBearbeiten, Erklaerungsaktion.abgabeZuruecknehmen],
    );
  }
  // Ohne Angaben oder schon erledigt drängt sich keine Handlung auf; möglich
  // bleiben alle.
  final ohneHaupt =
      l.standquelle == Standquelle.archiv || _ohneEigeneAngaben(l) || _nochOhneAngaben(l);
  return (
    haupt: ohneHaupt ? null : Erklaerungsaktion.abgabeEintragen,
    menue: [
      if (ohneHaupt) Erklaerungsaktion.abgabeEintragen,
      Erklaerungsaktion.bescheidEintragen,
      Erklaerungsaktion.fristUndPflicht,
      Erklaerungsaktion.keineErklaerung,
    ],
  );
}

// ---- Die Karte ----

/// Figma: „Karte · Steuererklärung“ – je Erklärung des Steuerjahres Stand,
/// Frist, Ergebnis und was sich als Nächstes tun lässt.
class Erklaerungskarte extends ConsumerWidget {
  const Erklaerungskarte({
    super.key,
    required this.steuerjahr,
    required this.namen,
    required this.onJahr,
    required this.onSteuerklasse,
  });

  final int steuerjahr;

  /// Anzeigenamen von Person 1 und Person 2.
  final (String, String) namen;

  /// Wechselt zu einem anderen Steuerjahr.
  final ValueChanged<int> onJahr;

  /// Öffnet den Arbeitslohn der Person, um ihre Steuerklasse einzutragen.
  final ValueChanged<Belegperson> onSteuerklasse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final stichtag = ref.watch(stichtagProvider);
    final stand = ref.watch(erklaerungsjahrProvider(steuerjahr));
    final jahr = stand.hasError ? null : stand.value;
    final zusatz = jahr == null ? null : kartenzusatz(jahr.lagen);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Mass.abstand20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Steuererklärung $steuerjahr',
                    style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                  ),
                ),
                if (zusatz != null)
                  Text(zusatz, style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer)),
              ],
            ),
            if (stand.hasError)
              _Fehlerzeile('Der Stand der Steuererklärung ließ sich nicht lesen. '
                  '(${fehlerKurz(stand.error!)})')
            else if (jahr == null)
              const Padding(
                padding: EdgeInsets.only(top: Mass.abstand12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: CircularProgressIndicator(),
                ),
              )
            else ...[
              for (final (i, lage) in jahr.lagen.indexed)
                _Erklaerungsblock(
                  key: ValueKey(lage.kennung),
                  lage: lage,
                  stichtag: stichtag,
                  mitLinie: i > 0,
                  onSteuerklasse: onSteuerklasse,
                ),
              ..._unpassend(ref, jahr),
              ..._fuss(ref, jahr, stichtag),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _unpassend(WidgetRef ref, Erklaerungsjahr jahr) {
    final zeilen = ref.watch(steuererklaerungenProvider).value ?? const [];
    final satz = unpassendzeile(
      steuerjahr,
      unpassendeStaende(jahr.form, [
        for (final z in zeilen)
          if (z.steuerjahr == steuerjahr) ?erklaerungsdatenAus(z),
      ]),
      name: (person) => person == Belegperson.person1 ? namen.$1 : namen.$2,
    );
    return [if (satz != null) _Fehlerzeile(satz)];
  }

  List<Widget> _fuss(WidgetRef ref, Erklaerungsjahr jahr, DateTime stichtag) {
    // Lädt die Liste noch oder lässt sie sich nicht lesen, fehlt nur diese Zeile.
    final offene = ref.watch(offeneErklaerungenProvider);
    final jahre = offene.hasError
        ? const <OffenesJahr>[]
        : auchOffen(offene.value?.offen ?? const [], angezeigt: steuerjahr, stichtag: stichtag);
    final saetze = fusssaetze(jahr.lagen, stichtag);
    if (jahre.isEmpty && saetze.isEmpty) return const [];
    return [_Fuss(jahre: jahre, saetze: saetze, onJahr: onJahr)];
  }
}

class _Fehlerzeile extends StatelessWidget {
  const _Fehlerzeile(this.satz);

  final String satz;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: Mass.abstand12),
        child: Text(
          satz,
          style: Theme.of(context)
              .textTheme
              .bodyMedium
              ?.copyWith(color: AppFarben.statusKritisch),
        ),
      );
}

const _linie = Border(top: BorderSide(color: AppFarben.rahmenStandard));

/// Eine Erklärung: Name, Stand und Handlungen, darunter bis zu fünf Zeilen.
class _Erklaerungsblock extends ConsumerWidget {
  const _Erklaerungsblock({
    super.key,
    required this.lage,
    required this.stichtag,
    required this.mitLinie,
    required this.onSteuerklasse,
  });

  final Erklaerungslage lage;
  final DateTime stichtag;
  final bool mitLinie;
  final ValueChanged<Belegperson> onSteuerklasse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final klein = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);

    final (typ, stand) = erklaerungschip(lage, stichtag);
    final aktionen = erklaerungsaktionen(lage);
    final jahr = lage.schluessel.steuerjahr;
    void starte(Erklaerungsaktion aktion) =>
        _ausfuehren(aktion, context, ref, lage.schluessel);

    final ergebnis = ergebniszeile(lage);
    final kleine = [
      verfallzeile(lage),
      ratenverfallzeile(lage),
      vergleichszeile(lage),
      ratenabweichungszeile(lage),
      grundzeile(lage),
    ].nonNulls;
    final person = ohneSteuerklasse(lage);
    final name = lage.name;

    return Container(
      margin: EdgeInsets.only(top: mitLinie ? Mass.abstand12 : 0),
      padding: EdgeInsets.only(top: mitLinie ? Mass.abstand8 : Mass.abstand4),
      decoration: mitLinie ? const BoxDecoration(border: _linie) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Mass.abstand4,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      if (name != null) ...[
                        Flexible(
                          child: Tooltip(
                            message: name,
                            excludeFromSemantics: true,
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: betont,
                            ),
                          ),
                        ),
                        const SizedBox(width: Mass.abstand12),
                      ],
                      StatusChip(typ: typ, text: stand),
                      if (vorlaeufigerLohn(lage)) ...[
                        const SizedBox(width: Mass.abstand8),
                        const StatusChip(typ: StatusTyp.neutral, text: 'vorläufiger Lohn'),
                      ],
                    ],
                  ),
                ),
                if (aktionen.haupt case final haupt?) ...[
                  const SizedBox(width: Mass.abstand12),
                  // Nach „Zurücknehmen“ steht hier sofort die nächste Handlung.
                  OhneTastenwiederholung(
                    child: TextButton(
                      onPressed: () => starte(haupt),
                      child: Text(haupt.text(jahr)),
                    ),
                  ),
                ],
                if (aktionen.menue.isNotEmpty) ...[
                  const SizedBox(width: Mass.abstand4),
                  _Aktionsmenue(
                    aktionen: aktionen.menue,
                    steuerjahr: jahr,
                    name: name,
                    onAktion: starte,
                  ),
                ],
              ],
            ),
          ),
          Text(standzeile(lage, stichtag), style: normal),
          if (ergebnis != null) Text(ergebnis.text, style: ergebnis.betont ? betont : normal),
          for (final zeile in kleine) Text(zeile, style: klein),
          if (person != null)
            TextButton(
              onPressed: () => onSteuerklasse(person),
              child: const Text('Steuerklasse eintragen …'),
            ),
        ],
      ),
    );
  }
}

/// Das Menü einer Erklärung. Der Knopf hat einen eigenen Fokusknoten, damit die
/// Pfeiltasten von ihm aus ins Menü führen und der Fokus zu ihm zurückkehrt.
///
/// Weil er nach einem Dialog wieder dort liegt, wirken Knopf und Einträge nur auf
/// einen neuen Tastendruck: Die noch gehaltene Eingabetaste, mit der ein Dialog
/// bestätigt wurde, öffnete sonst das Menü und daraus den nächsten Dialog.
class _Aktionsmenue extends StatefulWidget {
  const _Aktionsmenue({
    required this.aktionen,
    required this.steuerjahr,
    required this.name,
    required this.onAktion,
  });

  final List<Erklaerungsaktion> aktionen;
  final int steuerjahr;

  /// `null` bei der einzigen Erklärung des Jahres.
  final String? name;
  final ValueChanged<Erklaerungsaktion> onAktion;

  @override
  State<_Aktionsmenue> createState() => _AktionsmenueState();
}

class _AktionsmenueState extends State<_Aktionsmenue> {
  static const _menuebreite = 216.0;

  final _knopf = FocusNode(debugLabel: 'Weitere Aktionen');
  final _erste = FocusNode(debugLabel: 'Erste weitere Aktion');

  @override
  void dispose() {
    _knopf.dispose();
    _erste.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MenuAnchor(
        childFocusNode: _knopf,
        // Rechtsbündig unter dem Knopf: Der steht am rechten Rand der Seite. Die
        // Breite geben die Einträge vor, das Menü selbst wird nur so breit wie sie.
        alignmentOffset: const Offset(-_menuebreite, 0),
        style: const MenuStyle(alignment: AlignmentDirectional.bottomEnd),
        // Ohne das liefen die Pfeiltasten am offenen Menü vorbei zum nächsten
        // Knopf der Seite.
        onOpen: () => WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _erste.requestFocus();
        }),
        builder: (context, menue, _) => OhneTastenwiederholung(
          child: IconButton(
            focusNode: _knopf,
            tooltip: 'Weitere Aktionen',
            icon: Icon(
              Icons.more_vert,
              size: 20,
              // Bei zweien sagt erst der Name, um welche Erklärung es geht.
              semanticLabel: widget.name == null ? null : 'Weitere Aktionen für ${widget.name}',
            ),
            onPressed: () => menue.isOpen ? menue.close() : menue.open(),
          ),
        ),
        menuChildren: [
          for (final (i, aktion) in widget.aktionen.indexed)
            OhneTastenwiederholung(
              child: MenuItemButton(
                focusNode: i == 0 ? _erste : null,
                style: const ButtonStyle(
                  minimumSize: WidgetStatePropertyAll(Size(_menuebreite, 48)),
                ),
                onPressed: () => widget.onAktion(aktion),
                child: Text(aktion.text(widget.steuerjahr)),
              ),
            ),
        ],
      );
}

/// Der Fuß der Karte: andere offene Jahre und die kleinen Vorbehalte.
class _Fuss extends StatelessWidget {
  const _Fuss({required this.jahre, required this.saetze, required this.onJahr});

  final List<OffenesJahr> jahre;
  final List<String> saetze;
  final ValueChanged<int> onJahr;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.only(top: Mass.abstand12),
      padding: const EdgeInsets.only(top: Mass.abstand12),
      decoration: const BoxDecoration(border: _linie),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Mass.abstand4,
        children: [
          if (jahre.isNotEmpty)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: Mass.abstand4,
              children: [
                Text(
                  'Auch offen:',
                  style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                ),
                for (final (:jahr, :fristAbgelaufen) in jahre)
                  Tooltip(
                    message: 'Steuerjahr $jahr anzeigen',
                    child: TextButton(
                      onPressed: () => onJahr(jahr),
                      child: Text(fristAbgelaufen ? '$jahr – Frist abgelaufen' : '$jahr'),
                    ),
                  ),
              ],
            ),
          for (final satz in saetze)
            Text(satz, style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer)),
        ],
      ),
    );
  }
}
