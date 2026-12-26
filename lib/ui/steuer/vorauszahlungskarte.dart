import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart' show SteuererklaerungZeile;
import '../../domain/konten/kontostand.dart' show centVon, istGueltigerBetrag;
import '../../domain/steuer/erklaerung.dart';
import '../../domain/steuer/steuerbelege.dart' show Belegperson;
import '../../domain/steuer/vorauszahlungen.dart';
import '../design/tokens.dart';
import '../widgets/ohne_tastenwiederholung.dart';
import '../widgets/status_chip.dart';
import 'erklaerungen_anbieter.dart';
import 'vorauszahlung_dialoge.dart';
import 'vorauszahlungen_anbieter.dart';

// ---- Texte ----

/// Der Zusatz neben dem Titel; leer ohne Raten.
String ratenkopf(Ratenkarte k) {
  final anzahl = k.zeilen.length;
  if (anzahl == 0) return '';
  return k.anzahlBezahlt == anzahl
      ? 'alle bezahlt · ${euro(k.summe)}'
      : '${k.anzahlBezahlt} von $anzahl bezahlt · ${euro(k.bezahlt)} von ${euro(k.summe)}';
}

/// Die Beträge über 0. Umbrochen wird nur zwischen den Teilen, deshalb steht
/// auch vor der Zahl ein geschütztes Leerzeichen. Leer bei einem beschädigten
/// Betrag: Er lässt sich nicht in Cent ausdrücken.
String ratenbetraege(Vorauszahlung r) {
  if (!gueltigeBetraege(r.betraege)) return '';
  final b = r.betraege;
  return [
    for (final (name, betrag) in [
      ('Einkommensteuer', b.einkommensteuer),
      ('Soli', b.soli),
      ('Kirchensteuer', b.kirchensteuer),
    ])
      if (centVon(betrag) > 0) '$name\u00A0${euro(betrag)}',
  ].join(' · ');
}

/// Der Text des Status-Chips.
String ratenstandtext(Ratenzeile z) => switch (z.stand) {
      Ratenstand.bezahlt => 'bezahlt am ${datumText(z.rate.bezahltAm!)}',
      Ratenstand.ueberfaellig => 'überfällig – nicht abgehakt',
      Ratenstand.offen => 'offen',
    };

/// Der Tag, an dem zu zahlen ist.
String ratentag(Vorauszahlung r) => datumText(r.zahltag);

/// Der Hinweis zu offenen Raten, wenn ein Bescheid der [erklaerungen] eine
/// Nachzahlung nennt. Es zählen nur Raten, die zu einer solchen Erklärung
/// gehören: Zur Nachzahlung von Petra sagt eine Rate von Markus nichts.
String? _nachzahlungssatz(Ratenkarte k, Iterable<SteuererklaerungZeile> erklaerungen) {
  final personen = [
    for (final e in erklaerungen)
      if (e.steuerjahr == k.steuerjahr && e.bescheidVom != null)
        if ((personAusText(e.person), e.bescheidErgebnis) case (final person?, final betrag?)
            when k.form.erklaerungspersonen.contains(person) &&
                istGueltigerBetrag(betrag) &&
                centVon(betrag) < 0)
          person,
  ];
  final offen = [
    for (final z in k.zeilen)
      if (!z.unpassend && z.rate.offenMitBetrag && personen.any((p) => gehoertZu(z.rate, p)))
        z.rate.summe,
  ];
  if (offen.isEmpty) return null;
  final anfang = 'Laut Bescheid ist für ${k.steuerjahr} etwas nachzuzahlen, und';
  final summe = euro(summeAufCent(offen));
  return offen.length == 1
      ? '$anfang 1 Rate ($summe) ist noch offen. Prüf im Bescheid, ob sie in der Nachzahlung '
          'schon enthalten ist.'
      : '$anfang ${offen.length} Raten ($summe) sind noch offen. Prüf im Bescheid, ob sie in der '
          'Nachzahlung schon enthalten sind.';
}

const _aufteilung = 'Gemeinsame Raten teilt die App auf beide Erklärungen auf. Vereinfachte '
    'Aufteilung. War dem Finanzamt bei der Zahlung schon bekannt, dass ihr dauernd getrennt lebt, '
    'zählt die Zahlung allein für die Person, die gezahlt hat.';

/// Ob die Schätzung gemeinsame Raten auf zwei Erklärungen aufteilt. Eine offene
/// zählt nur, bis ihr Steuerjahr vorbei ist.
bool _teiltAuf(Ratenkarte k, DateTime stichtag) =>
    k.form == Steuerform.einzeln &&
    k.zeilen.any((z) =>
        z.rate.person == Belegperson.gemeinsam &&
        z.rate.summe > 0 &&
        (z.stand == Ratenstand.bezahlt || stichtag.year <= k.steuerjahr));

// ---- Die Karte ----

/// So viele Raten stehen da, bevor die übrigen eingeklappt sind.
const _eingeklappt = 8;

/// Unter dieser Breite der Karte stehen die Beträge unter dem Tag statt daneben.
const _schmalUnter = 900.0;

/// Die Spalten für Summe, Stand und „Bezahlt …“ bei normaler Schrift.
const _summenbreite = 88.0;
const _standbreite = 204.0;
const _knopfbreite = 88.0;

/// So weit wachsen diese Spalten mit der Schrift. Mehr Platz gibt die Karte im
/// kleinsten Fenster nicht her; dann hilft der Tooltip am Stand.
const _groessteDehnung = 1.3;

double _schriftfaktor(BuildContext context) => MediaQuery.textScalerOf(context).scale(14) / 14;

double _dehnung(BuildContext context) =>
    _schriftfaktor(context).clamp(1.0, _groessteDehnung).toDouble();

const _linie = Border(top: BorderSide(color: AppFarben.rahmenStandard));

/// Figma: „Karte · Vorauszahlungen“ – die Raten eines Steuerjahres mit Tag,
/// Beträgen, Stand und was sich damit tun lässt.
///
/// Sie hängt nicht an der Schätzung: Auch wenn sich das Jahr nicht rechnen
/// lässt, zeigt sie, was eingetragen ist.
class Vorauszahlungskarte extends ConsumerStatefulWidget {
  const Vorauszahlungskarte({super.key, required this.steuerjahr, required this.namen});

  final int steuerjahr;

  /// Anzeigenamen von Person 1 und Person 2.
  final (String, String) namen;

  @override
  ConsumerState<Vorauszahlungskarte> createState() => _VorauszahlungskarteState();
}

class _VorauszahlungskarteState extends ConsumerState<Vorauszahlungskarte> {
  /// Ob alle Raten dastehen; `null`, solange weder der Nutzer noch die Karte es
  /// entschieden hat.
  bool? _alle;

  @override
  void didUpdateWidget(Vorauszahlungskarte alt) {
    super.didUpdateWidget(alt);
    if (alt.steuerjahr != widget.steuerjahr) _alle = null;
  }

  /// Liegt hinter den ersten Raten eine überfällige oder die nächste offene,
  /// klappt die Karte auf. Sie bleibt es, auch wenn diese Rate danach bezahlt
  /// ist: Sonst verschwände sie dem Nutzer unter der Hand.
  bool _zeigtAlle(List<Ratenzeile> zeilen) {
    if (_alle == null &&
        (zeilen.skip(_eingeklappt).any((z) => z.stand == Ratenstand.ueberfaellig) ||
            zeilen.indexWhere((z) => z.stand == Ratenstand.offen) >= _eingeklappt)) {
      _alle = true;
    }
    return _alle ?? false;
  }

  String _name(Belegperson person) => switch (person) {
        Belegperson.gemeinsam => person.bezeichnung,
        Belegperson.person1 => widget.namen.$1,
        Belegperson.person2 => widget.namen.$2,
      };

  @override
  Widget build(BuildContext context) {
    final stand = ref.watch(ratenkarteProvider(widget.steuerjahr));
    final karte = stand.hasError ? null : stand.value;
    return LayoutBuilder(
      builder: (context, platz) {
        // Was die rechten Spalten bei großer Schrift breiter sind, fehlte sonst den
        // Beträgen.
        final breiter =
            (_summenbreite + _standbreite + _knopfbreite) * (_dehnung(context) - 1);
        final schmal = platz.maxWidth < _schmalUnter + breiter;
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(Mass.abstand20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _kopf(context, karte, schmal: schmal),
                if (stand.hasError)
                  Padding(
                    padding: const EdgeInsets.only(top: Mass.abstand12),
                    child: Text(
                      'Die Vorauszahlungen ließen sich nicht lesen. '
                      '(${fehlerKurz(stand.error!)})',
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(color: AppFarben.statusKritisch),
                    ),
                  )
                else if (karte == null)
                  const Padding(
                    padding: EdgeInsets.only(top: Mass.abstand12),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: SizedBox.square(
                        dimension: 24,
                        child: CircularProgressIndicator(strokeWidth: 3),
                      ),
                    ),
                  )
                else if (karte.zeilen.isEmpty)
                  ..._leer(context)
                else
                  ..._raten(context, karte, schmal: schmal),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Titel, Zusatz und – sobald die Raten gelesen sind – die beiden Knöpfe.
  Widget _kopf(BuildContext context, Ratenkarte? karte, {required bool schmal}) {
    final text = Theme.of(context).textTheme;
    final zusatz = karte == null ? '' : ratenkopf(karte);
    final titel = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: Mass.abstand12,
      children: [
        Text(
          'Vorauszahlungen ans Finanzamt ${widget.steuerjahr}',
          style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
        ),
        if (zusatz.isNotEmpty)
          Text(zusatz, style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer)),
      ],
    );
    if (karte == null) return titel;

    void alleEintragen() => zeigeVorauszahlungen(context, steuerjahr: widget.steuerjahr);
    const beschriftung = Text('Vorauszahlungen eintragen …');
    final knoepfe = Wrap(
      spacing: Mass.abstand8,
      runSpacing: Mass.abstand8,
      children: [
        // Nach dem Speichern mit der Eingabetaste liegt der Fokus wieder hier.
        OhneTastenwiederholung(
          child: karte.zeilen.isEmpty
              ? FilledButton(onPressed: alleEintragen, child: beschriftung)
              : OutlinedButton(onPressed: alleEintragen, child: beschriftung),
        ),
        OhneTastenwiederholung(
          child: TextButton(
            onPressed: () => zeigeEinzelneRate(context, steuerjahr: widget.steuerjahr),
            child: const Text('Einzelne hinzufügen …'),
          ),
        ),
      ],
    );
    if (schmal) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Mass.abstand8,
        children: [titel, knoepfe],
      );
    }
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: Mass.abstand16,
      runSpacing: Mass.abstand8,
      children: [titel, knoepfe],
    );
  }

  List<Widget> _leer(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return [
      const SizedBox(height: Mass.abstand12),
      Text(
        'Keine Vorauszahlungen für ${widget.steuerjahr} eingetragen. Hat das Finanzamt welche '
        'festgesetzt, stehen Beträge und Termine im Bescheid.',
        style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
      ),
      const SizedBox(height: Mass.abstand4),
      Text(
        'Bei einer Nachzahlung ab etwa 400\u00A0€ kann das Finanzamt Vorauszahlungen '
        'festsetzen. Ob und wie viel, steht nur im Bescheid.',
        style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
      ),
    ];
  }

  List<Widget> _raten(BuildContext context, Ratenkarte karte, {required bool schmal}) {
    final zeilen = karte.zeilen;
    final alle = _zeigtAlle(zeilen);
    final erklaerungen = ref.watch(steuererklaerungenProvider);
    // Was eine Rate ohne Ausgabe bedeutet, steht einmal da.
    final ersteOhneAusgabe = zeilen.where((z) => z.rate.ausgabeId == null).firstOrNull;
    final hinweise = [
      // Lassen sich die Bescheide nicht lesen, sagt das die Karte darüber.
      if (!erklaerungen.hasError)
        ?_nachzahlungssatz(karte, erklaerungen.value ?? const []),
      if (_teiltAuf(karte, ref.watch(stichtagProvider))) _aufteilung,
    ];
    final klein = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: AppFarben.textSekundaer);
    return [
      const SizedBox(height: Mass.abstand8),
      for (final z in alle ? zeilen : zeilen.take(_eingeklappt))
        _Rate(
          key: ValueKey(z.rate.id),
          zeile: z,
          person: karte.mitPersonen ? _name(z.rate.person) : null,
          erklaertFehlen: identical(z.rate, ersteOhneAusgabe?.rate),
          schmal: schmal,
        ),
      if (zeilen.length > _eingeklappt)
        Container(
          decoration: const BoxDecoration(border: _linie),
          alignment: Alignment.centerLeft,
          child: OhneTastenwiederholung(
            child: TextButton(
              onPressed: () => setState(() => _alle = !alle),
              child: Text(alle ? 'Weniger anzeigen' : 'Alle ${zeilen.length} anzeigen'),
            ),
          ),
        ),
      if (hinweise.isNotEmpty)
        Container(
          padding: const EdgeInsets.only(top: Mass.abstand12),
          decoration: const BoxDecoration(border: _linie),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Mass.abstand4,
            children: [for (final satz in hinweise) Text(satz, style: klein)],
          ),
        ),
    ];
  }
}

/// Eine Rate: Tag, Beträge mit Ausgabe und Notiz, Summe, Stand und Handlungen.
class _Rate extends StatelessWidget {
  const _Rate({
    super.key,
    required this.zeile,
    required this.person,
    required this.erklaertFehlen,
    required this.schmal,
  });

  final Ratenzeile zeile;

  /// Wem die Rate gehört; `null`, wenn es nicht dasteht.
  final String? person;

  /// Ob an dieser Zeile steht, was eine fehlende Ausgabe bedeutet.
  final bool erklaertFehlen;
  final bool schmal;

  @override
  Widget build(BuildContext context) {
    final tag = _tag(context);
    final rechts = _rechts(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: Mass.abstand12),
      decoration: const BoxDecoration(border: _linie),
      child: schmal
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Mass.abstand4,
              children: [
                Row(
                  children: [
                    Expanded(child: tag),
                    const SizedBox(width: Mass.abstand16),
                    ...rechts,
                  ],
                ),
                _angaben(context),
              ],
            )
          : Row(
              children: [
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 136, child: tag),
                      const SizedBox(width: Mass.abstand16),
                      Expanded(child: _angaben(context)),
                    ],
                  ),
                ),
                const SizedBox(width: Mass.abstand16),
                ...rechts,
              ],
            ),
    );
  }

  static TextStyle? _klein(BuildContext context) =>
      Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer);

  /// Ein Text in einer Zeile; reicht der Platz nicht, steht er ganz im Tooltip.
  static Widget _einzeilig(BuildContext context, String satz) => Tooltip(
        message: satz,
        excludeFromSemantics: true,
        constraints: const BoxConstraints(maxWidth: 420),
        child: Text(
          satz,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _klein(context),
        ),
      );

  Widget _tag(BuildContext context) {
    final rate = zeile.rate;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Text(
          ratentag(rate),
          style: Theme.of(context)
              .textTheme
              .labelLarge
              ?.copyWith(color: AppFarben.textPrimaer),
        ),
        if (ratentag(rate) != datumText(rate.faelligAm))
          Text('statt ${datumText(rate.faelligAm)}', style: _klein(context)),
        if (person case final person?) _einzeilig(context, person),
      ],
    );
  }

  Widget _angaben(BuildContext context) {
    final klein = _klein(context);
    final betraege = ratenbetraege(zeile.rate);
    final notiz = zeile.rate.notiz.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        if (betraege.isNotEmpty)
          Text(
            betraege,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: AppFarben.textPrimaer),
          ),
        if (zeile.unpassend)
          Text('Passt nicht zu den Angaben unter Haushalt – zählt nicht mit', style: klein),
        if (zeile.ausgabeFehlt)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: Mass.abstand4,
            children: [
              Text('Zugeordnete Ausgabe gibt es nicht mehr', style: klein),
              OhneTastenwiederholung(
                child: TextButton(
                  onPressed: () => zeigeAusgabeZuordnen(context, zeile.rate),
                  child: const Text('Neu zuordnen …'),
                ),
              ),
            ],
          )
        else if (zeile.ausgabe case final ausgabe?)
          _einzeilig(context, 'Ausgabe: $ausgabe')
        else
          Text(
            erklaertFehlen
                ? 'Keine Ausgabe zugeordnet – im Jahresplan steht die Zahlung nur, wenn du sie '
                    'dort eingetragen hast.'
                : 'Keine Ausgabe zugeordnet',
            style: klein,
          ),
        if (notiz.isNotEmpty) _einzeilig(context, notiz),
      ],
    );
  }

  /// Die festen Spalten rechts. Sie bleiben auch ohne Knopf frei, damit Summen,
  /// Stände und Menüknöpfe untereinander stehen, und wachsen mit der Schrift:
  /// Vom Tag der Zahlung darf das Jahr nicht fehlen.
  List<Widget> _rechts(BuildContext context) {
    final rate = zeile.rate;
    final bezahlt = zeile.stand == Ratenstand.bezahlt;
    void zahlung() => zeigeRateBezahlt(context, rate.id);
    final dehnung = _dehnung(context);
    final standtext = ratenstandtext(zeile);
    final chip = StatusChip(
      typ: switch (zeile.stand) {
        Ratenstand.bezahlt => StatusTyp.positiv,
        Ratenstand.ueberfaellig => StatusTyp.warnung,
        Ratenstand.offen => StatusTyp.neutral,
      },
      text: standtext,
    );
    return [
      SizedBox(
        width: _summenbreite * dehnung,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(
            euro(rate.summe),
            style: Theme.of(context)
                .textTheme
                .labelLarge
                ?.copyWith(color: AppFarben.textPrimaer),
          ),
        ),
      ),
      Container(
        width: _standbreite * dehnung,
        padding: const EdgeInsets.only(left: Mass.abstand8),
        alignment: Alignment.centerLeft,
        child: _schriftfaktor(context) > _groessteDehnung
            ? Tooltip(message: standtext, child: chip)
            : chip,
      ),
      const SizedBox(width: Mass.abstand8),
      SizedBox(
        width: _knopfbreite * dehnung,
        child: bezahlt
            ? null
            : Align(
                alignment: Alignment.centerRight,
                child: OhneTastenwiederholung(
                  child: TextButton(
                    onPressed: zahlung,
                    // Einzeilig, auch wenn die Schrift noch größer ist.
                    child: const FittedBox(fit: BoxFit.scaleDown, child: Text('Bezahlt …')),
                  ),
                ),
              ),
      ),
      const SizedBox(width: Mass.abstand8),
      _Aktionsmenue(
        vorlesetext: 'Weitere Aktionen für die Vorauszahlung vom ${datumText(rate.faelligAm)}'
            '${person == null ? '' : ' – $person'}',
        eintraege: [
          if (bezahlt) ('Zahlung ändern …', zahlung),
          (
            'Bearbeiten …',
            () => zeigeEinzelneRate(context, steuerjahr: rate.steuerjahr, bisher: rate),
          ),
          ('Ausgabe zuordnen …', () => zeigeAusgabeZuordnen(context, rate)),
          ('Löschen …', () => loescheRate(context, rate)),
        ],
      ),
    ];
  }
}

/// Das Menü einer Rate.
///
/// Der Knopf hat einen eigenen Fokusknoten, damit die Pfeiltasten von ihm aus
/// ins Menü führen und der Fokus zu ihm zurückkehrt. Knopf und Einträge wirken
/// nur auf einen neuen Tastendruck: Die noch gehaltene Eingabetaste, mit der
/// ein Dialog bestätigt wurde, öffnete sonst gleich den nächsten.
class _Aktionsmenue extends StatefulWidget {
  const _Aktionsmenue({required this.vorlesetext, required this.eintraege});

  final String vorlesetext;
  final List<(String, VoidCallback)> eintraege;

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
        // Rechtsbündig unter dem Knopf: Der steht am rechten Rand der Karte.
        alignmentOffset: const Offset(-_menuebreite, 0),
        style: const MenuStyle(alignment: AlignmentDirectional.bottomEnd),
        // Ohne das liefen die Pfeiltasten am offenen Menü vorbei.
        onOpen: () => WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _erste.requestFocus();
        }),
        builder: (context, menue, _) => OhneTastenwiederholung(
          child: IconButton(
            focusNode: _knopf,
            tooltip: 'Weitere Aktionen',
            icon: Icon(Icons.more_vert, size: 20, semanticLabel: widget.vorlesetext),
            onPressed: () => menue.isOpen ? menue.close() : menue.open(),
          ),
        ),
        menuChildren: [
          for (final (i, (text, aktion)) in widget.eintraege.indexed)
            OhneTastenwiederholung(
              child: MenuItemButton(
                focusNode: i == 0 ? _erste : null,
                style: const ButtonStyle(
                  minimumSize: WidgetStatePropertyAll(Size(_menuebreite, 48)),
                ),
                onPressed: aktion,
                child: Text(text),
              ),
            ),
        ],
      );
}
