import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../domain/nebenkosten/nebenkosten.dart';
import '../../domain/nebenkosten/nebenkostenfristen.dart';
import '../../domain/nebenkosten/nebenkostensummen.dart';
import '../../domain/nebenkosten/nebenkostentexte.dart';
import '../../domain/nebenkosten/quote.dart';
import '../../domain/nebenkosten/summentexte.dart';
import '../../domain/nebenkosten/wohnung.dart';
import '../design/tokens.dart';
import '../termine/titelhinweis.dart';
import '../widgets/datentabelle.dart';
import '../widgets/ohne_tastenwiederholung.dart';
import '../widgets/status_chip.dart';
import '../widgets/zweizeilig.dart';
import 'nebenkosten_anbieter.dart';
import 'nebenkostenabrechnung_dialoge.dart';
import 'wohnungen_anbieter.dart';

const _nichtLesbar = 'Abrechnung nicht lesbar';

/// Eine Zeile der Liste: lesbar oder mit dem Grund, warum nicht.
class Listenzeile {
  const Listenzeile.lesbar(Nebenkostenuebersicht this.abrechnung) : unlesbar = null;
  const Listenzeile.unlesbar(NichtLesbareAbrechnung this.unlesbar) : abrechnung = null;

  final Nebenkostenuebersicht? abrechnung;
  final NichtLesbareAbrechnung? unlesbar;

  int get id => abrechnung?.id ?? unlesbar!.id;
  int? get wohnungId => abrechnung?.zeile?.objektId ?? unlesbar?.wohnungId;
  bool get ersetzt => (abrechnung?.ersetztDurchId ?? unlesbar?.ersetztDurchId) != null;
}

/// Die Zeilen eines Jahres, der Abrechnungen ohne Zeitraum oder der nicht lesbaren.
class Listengruppe {
  const Listengruppe(this.titel, this.zeilen, {this.summe});

  final String titel;
  final List<Listenzeile> zeilen;

  /// `null` bei den nicht lesbaren.
  final Nebenkostensumme? summe;
}

/// Die Gruppen der Liste: das jüngste Jahr zuerst, dann „Ohne Zeitraum“, dann „Nicht
/// lesbar“. Im Jahr steht das späteste Ende oben, danach entscheiden die Reihenfolge
/// der [wohnungen], die Art und die höchste Nummer. Eine ersetzte Abrechnung steht
/// unter ihrer Berichtigung, auch wenn ihr Zeitraum in einem anderen Jahr endet.
List<Listengruppe> abrechnungsgruppen(
  Abrechnungsliste liste, {
  required List<Wohnung> wohnungen,
}) {
  final rang = {for (final (i, w) in wohnungen.indexed) w.id: i};
  int vergleiche(Nebenkostenuebersicht a, Nebenkostenuebersicht b) {
    final (endeA, endeB) = (a.ergebnis.eckdaten.bis, b.ergebnis.eckdaten.bis);
    int wohnung(Nebenkostenuebersicht u) => rang[u.zeile?.objektId] ?? wohnungen.length;
    return [
      if (endeA != null && endeB != null) endeB.compareTo(endeA),
      wohnung(a).compareTo(wohnung(b)),
      artrang(a).compareTo(artrang(b)),
      b.id.compareTo(a.id),
    ].firstWhere((v) => v != 0, orElse: () => 0);
  }

  final untergebracht = <int>{};

  /// Die Abrechnung und darunter, was sie ersetzt hat, die jüngere Fassung zuerst.
  List<Listenzeile> mitErsetzten(Listenzeile zeile) => [
        zeile,
        for (final id in liste.kette(zeile.id).reversed)
          if (id != zeile.id)
            if (liste.mit(id) case final ersetzte?) Listenzeile.lesbar(ersetzte),
      ];
  List<Listenzeile> gruppe(Iterable<Listenzeile> zaehlende) {
    final zeilen = [for (final z in zaehlende) ...mitErsetzten(z)];
    untergebracht.addAll(zeilen.map((z) => z.id));
    return zeilen;
  }

  final zaehlende = liste.zaehlende.toList()..sort(vergleiche);
  final jahre = {for (final a in zaehlende) ?a.jahr}.toList()..sort((a, b) => b.compareTo(a));
  final gruppen = [
    for (final jahr in [...jahre, null])
      Listengruppe(
        jahr == null ? 'Ohne Zeitraum' : '$jahr',
        gruppe([
          for (final a in zaehlende)
            if (a.jahr == jahr) Listenzeile.lesbar(a),
        ]),
        summe: nebenkostensumme(liste.staende, jahr),
      ),
  ];
  // Auch eine ersetzte, die sich nicht lesen lässt, steht hier; sonst fehlte sie.
  final unlesbare = [
    for (final a in liste.nichtLesbare)
      if (a.ersetztDurchId == null)
        ...gruppe([Listenzeile.unlesbar(a)])
      else
        Listenzeile.unlesbar(a),
  ];
  return [
    for (final g in [...gruppen, Listengruppe('Nicht lesbar', unlesbare)])
      if (g.zeilen.isNotEmpty) g,
  ];
}

// ---- Beträge ----

/// Die Kosten, die gegen die Vorauszahlungen stehen; beim Hausgeld mit dem Beitrag
/// zur Rücklage, denn auch er ist aus den Vorschüssen zu zahlen. `null`, solange keine
/// eingetragen sind.
double? kostenDerAbrechnung(Nebenkostenergebnis e) => !e.hatKosten
    ? null
    : e.abrechenbar +
        (e.eckdaten.istHausgeld ? e.eckdaten.vorauszahlungRuecklage ?? 0 : 0);

/// „laut Abrechnung“, „nachgerechnet“ oder „vorläufig“.
String ergebnisHerkunft(Nebenkostenergebnis e) =>
    e.eckdaten.istHausgeld && e.eckdaten.beschlussAm == null
        ? 'vorläufig'
        : e.eckdaten.ergebnisLautAbrechnung != null
            ? 'laut Abrechnung'
            : 'nachgerechnet';

/// „dein Teil (½): 105,00 €“; `null`, wenn kein Anteil wirkt.
String? eigenerTeil(Nebenkostenergebnis e) =>
    switch ((e.eckdaten.wirksameQuote, e.ergebnisHaushalt)) {
      (final quote?, final betrag?) =>
        'dein Teil (${quotentext(quote)}): ${euro(betrag.abs())}',
      _ => null,
    };

/// Ob in [s] ein Betrag nur anteilig zählt.
bool rechnetMitAnteil(Nebenkostensumme s) => s.abrechnungen
    .any((a) => a.ergebnis.ergebnisHaushalt != null && a.eckdaten.wirksameQuote != null);

StatusTyp _pruefstandfarbe(Pruefstand p) => switch (p) {
      Pruefstand.offen => StatusTyp.neutral,
      Pruefstand.einwendungErhoben => StatusTyp.info,
      Pruefstand.erledigt => StatusTyp.positiv,
    };

// ---- Liste ----

/// Alle Abrechnungen, nach Jahren (Figma: „Zähler & Nebenkosten · Alle Abrechnungen“).
/// Ein Klick auf eine Zeile öffnet die Abrechnung.
class Abrechnungsuebersicht extends ConsumerWidget {
  const Abrechnungsuebersicht({super.key, required this.liste, required this.wahl});

  final Abrechnungsliste liste;
  final Wohnungswahl wahl;

  bool get _mitWohnung => wahl.mehrere && wahl.gewaehlt == null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final gruppen = abrechnungsgruppen(liste, wohnungen: wahl.alle);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Alle Abrechnungen',
          style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
        ),
        for (final (i, gruppe) in gruppen.indexed) ...[
          SizedBox(height: i == 0 ? Mass.abstand16 : Mass.abstand24),
          _Gruppenkopf(gruppe),
          const SizedBox(height: Mass.abstand8),
          _tabelle(context, ref, gruppe),
        ],
      ],
    );
  }

  Widget _tabelle(BuildContext context, WidgetRef ref, Listengruppe gruppe) {
    void waehle(int id) => ref.read(nebenkostenwahlProvider.notifier).waehle(id);
    return Datentabelle(
      rollend: false,
      mindestbreite: _mitWohnung ? 1114 : 948,
      spalten: [
        const Tabellenspalte('Abrechnung'),
        if (_mitWohnung) const Tabellenspalte('Wohnung', breite: 150),
        // Mit größerer Schrift reicht die Breite nicht für den ganzen Titel.
        const Tabellenspalte('Vorauszahlungen', breite: 112, rechts: true, titelhinweis: true),
        const Tabellenspalte('Kosten', breite: 90, rechts: true),
        const Tabellenspalte('Ergebnis', breite: 190, rechts: true),
        const Tabellenspalte('Prüfung', breite: 156),
        const Tabellenspalte('', breite: 40),
      ],
      zeilen: gruppe.zeilen.length,
      onTap: (i) => waehle(gruppe.zeilen[i].id),
      zellen: (context, i) {
        final zeile = gruppe.zeilen[i];
        final abrechnung = zeile.abrechnung;
        return [
          ...abrechnung == null
              ? _unlesbareZellen(context, zeile.unlesbar!)
              : _zellen(context, abrechnung),
          _Zeilenmenue(
            name: abrechnung?.name ?? _nichtLesbar,
            eintraege: [
              ('Öffnen', () => waehle(zeile.id)),
              if (abrechnung != null)
                ('Eckdaten ändern', () => zeigeEckdaten(context, ref, zeile.id)),
              if (abrechnung != null &&
                  abrechnung.zaehlt &&
                  abrechnung.zeile?.von != null &&
                  abrechnung.zeile?.bis != null)
                ('Berichtigung anlegen', () => berichtigungAnlegen(context, abrechnung)),
              ('Löschen …', () => zeigeAbrechnungLoeschen(context, ref, zeile.id)),
            ],
          ),
        ];
      },
    );
  }

  List<Widget> _unlesbareZellen(BuildContext context, NichtLesbareAbrechnung a) {
    final text = Theme.of(context).textTheme;
    final grund = fehlerKurz(a.fehler);
    final klein = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final strich = Text(
      '–',
      style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
    );
    final wohnung = wahl.alle.where((w) => w.id == a.wohnungId).firstOrNull;
    return [
      Titelhinweis(titel: grund, stil: klein, child: Zweizeilig(_nichtLesbar, grund)),
      if (_mitWohnung) wohnung == null ? strich : _Wohnungszelle(wohnung, ersetzt: false),
      for (var i = 0; i < 4; i++) strich,
    ];
  }

  List<Widget> _zellen(BuildContext context, Nebenkostenuebersicht a) {
    final text = Theme.of(context).textTheme;
    final e = a.ergebnis;
    final eck = e.eckdaten;
    final ersetzt = !a.zaehlt;
    final farbe = ersetzt ? AppFarben.textTertiaer : AppFarben.textPrimaer;
    final klein = ersetzt ? AppFarben.textTertiaer : AppFarben.textSekundaer;
    final stil = text.bodyMedium?.copyWith(color: farbe);
    Widget betrag(String wert) => FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(wert, maxLines: 1, style: stil),
        );

    final vorauszahlungen = hatVorauszahlung(e) ? euro(e.vorauszahlungen) : '–';
    final kosten = kostenDerAbrechnung(e);
    final stand = pruefstand(eck);
    final pruefung = pruefstandText(stand);
    final name = '${eck.wirksameArt.kurz}${a.urspruenglichId == null ? '' : ' (berichtigt)'}';
    return [
      // Mit größerer Schrift fehlte sonst „(berichtigt)“.
      Titelhinweis(
        titel: name,
        stil: text.labelLarge,
        child: Zweizeilig(
          name,
          zeitraumText(eck.von, eck.bis) ?? 'kein Zeitraum eingetragen',
          obenFarbe: farbe,
          untenFarbe: klein,
        ),
      ),
      if (_mitWohnung)
        if (a.wohnung case final wohnung?)
          _Wohnungszelle(wohnung, ersetzt: ersetzt)
        else
          Text('–', style: stil),
      if (angerechnetesGilt(eck))
        Zweizeilig(
          vorauszahlungen,
          'angerechnet',
          rechts: true,
          ganz: true,
          obenNormal: true,
          obenFarbe: farbe,
          untenFarbe: klein,
        )
      else
        betrag(vorauszahlungen),
      betrag(kosten == null ? '–' : euro(kosten)),
      if (ergebnisDerAbrechnung(e) case final ergebnis?)
        Zweizeilig(
          ergebnis,
          eigenerTeil(e) ?? ergebnisHerkunft(e),
          rechts: true,
          ganz: true,
          obenFarbe: farbe,
          untenFarbe: klein,
        )
      else
        betrag('noch kein Ergebnis'),
      if (ersetzt)
        Tastentooltip(
          text: '${_ersetztDurch(a.id)}\nPrüfung: $pruefung',
          child: const _Ersetztzeichen(),
        )
      else
        Titelhinweis(
          titel: pruefung,
          stil: text.labelMedium,
          // Der Punkt und die Ränder des Kennzeichens.
          platz: (breite) => breite - 32,
          child: StatusChip(typ: _pruefstandfarbe(stand), text: pruefung),
        ),
    ];
  }

  /// Nennt die Fassung, die heute zählt, nicht die nächste der Kette.
  String _ersetztDurch(int id) {
    final vom = liste.mit(liste.kette(id).last)?.ergebnis.eckdaten.abrechnungVom;
    return 'Zählt nicht mehr, ersetzt durch '
        '${vom == null ? 'eine berichtigte Abrechnung' : 'die Abrechnung vom ${datumText(vom)}'}';
  }
}

/// „2026“ links, „Nachzahlung 140,80 €“ rechts.
class _Gruppenkopf extends StatelessWidget {
  const _Gruppenkopf(this.gruppe);

  final Listengruppe gruppe;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final summe = gruppe.summe;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(gruppe.titel, style: betont),
        const SizedBox(width: Mass.abstand16),
        if (summe != null)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  switch (summenergebnis(summe)) {
                    null => 'noch kein Ergebnis',
                    final ergebnis => [
                        ergebnis,
                        if (summe.ohneErgebnis > 0) '${summe.ohneErgebnis} noch ohne Ergebnis',
                      ].join(' · '),
                  },
                  textAlign: TextAlign.end,
                  style: betont,
                ),
                if (rechnetMitAnteil(summe))
                  Text(
                    'mit eurem Anteil gerechnet',
                    style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Das Kennzeichen „ersetzt“: wie ein neutraler [StatusChip], nur blass beschriftet wie
/// die übrige Zeile.
class _Ersetztzeichen extends StatelessWidget {
  const _Ersetztzeichen();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: Mass.abstand4),
        decoration: BoxDecoration(
          color: StatusTyp.neutral.hintergrund,
          borderRadius: BorderRadius.circular(Mass.radiusKlein),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: StatusTyp.neutral.farbe, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(
              'ersetzt',
              style: Theme.of(context)
                  .textTheme
                  .labelMedium
                  ?.copyWith(color: AppFarben.textTertiaer),
            ),
          ],
        ),
      );
}

/// Der Name einer Wohnung in höchstens zwei Zeilen. „(beendet)“ bleibt auch hinter
/// einem gekürzten Namen stehen; der Tooltip nennt dann beides ganz.
class _Wohnungszelle extends StatelessWidget {
  const _Wohnungszelle(this.wohnung, {required this.ersetzt});

  final Wohnung wohnung;
  final bool ersetzt;

  @override
  Widget build(BuildContext context) {
    final stil = Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: ersetzt ? AppFarben.textTertiaer : AppFarben.textPrimaer,
        );
    if (!wohnung.istBeendet) {
      return Titelhinweis(
        titel: wohnung.name,
        stil: stil,
        zeilen: 2,
        child: Text(wohnung.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: stil),
      );
    }
    final ganz = '${wohnung.name} (beendet)';
    return LayoutBuilder(builder: (context, grenzen) {
      final schrift = DefaultTextStyle.of(context).style.merge(stil);
      bool passt(String text) {
        final maler = TextPainter(
          text: TextSpan(text: text, style: schrift),
          maxLines: 2,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: grenzen.maxWidth);
        final zuLang = maler.didExceedMaxLines;
        maler.dispose();
        return !zuLang;
      }

      if (passt(ganz)) return Text(ganz, style: stil);
      // So viel vom Namen, wie mit dem Zusatz in zwei Zeilen geht.
      final zeichen = wohnung.name.characters;
      String gekuerzt(int laenge) => '${zeichen.take(laenge).string.trimRight()}… (beendet)';
      var (sicher, hoechstens) = (0, zeichen.length - 1);
      while (sicher < hoechstens) {
        final mitte = (sicher + hoechstens + 1) ~/ 2;
        passt(gekuerzt(mitte)) ? sicher = mitte : hoechstens = mitte - 1;
      }
      return Tooltip(
        message: ganz,
        excludeFromSemantics: true,
        constraints: const BoxConstraints(maxWidth: 360),
        child: Text(
          gekuerzt(sicher),
          semanticsLabel: ganz,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: stil,
        ),
      );
    });
  }
}

/// Menü hinter „⋮“ am Ende einer Zeile.
class _Zeilenmenue extends StatefulWidget {
  const _Zeilenmenue({required this.name, required this.eintraege});

  final String name;
  final List<(String, VoidCallback)> eintraege;

  @override
  State<_Zeilenmenue> createState() => _ZeilenmenueState();
}

class _ZeilenmenueState extends State<_Zeilenmenue> {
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
            icon: Icon(
              Icons.more_vert,
              size: 20,
              semanticLabel: 'Weitere Aktionen für ${widget.name}',
            ),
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

// ---- Auswahl ----

/// Wechselt zwischen den Abrechnungen: Pfeile zur früheren und späteren, dazwischen
/// ein Aufklappfeld, daneben der Weg zur Liste (Figma: „Abrechnungsauswahl“).
class Abrechnungsauswahl extends ConsumerStatefulWidget {
  const Abrechnungsauswahl({
    super.key,
    required this.liste,
    required this.wahl,
    required this.gewaehlt,
  });

  final Abrechnungsliste liste;
  final Wohnungswahl wahl;
  final int gewaehlt;

  /// Breiter wird das Feld nicht; ein längerer Name endet mit „…“.
  static const hoechstbreite = 280.0;

  @override
  ConsumerState<Abrechnungsauswahl> createState() => _AbrechnungsauswahlState();
}

class _AbrechnungsauswahlState extends ConsumerState<Abrechnungsauswahl> {
  static const _menuebreite = 456.0;

  final _feld = FocusNode(debugLabel: 'Abrechnungsauswahl');
  final _gewaehlt = FocusNode(debugLabel: 'Gewählte Abrechnung');

  @override
  void dispose() {
    _feld.dispose();
    _gewaehlt.dispose();
    super.dispose();
  }

  String _name(Listenzeile zeile) {
    final a = zeile.abrechnung;
    if (a == null) return _nichtLesbar;
    final wahl = widget.wahl;
    final wohnung = wahl.gewaehlt == null ? wahl.nameFuer(a.zeile?.objektId) : null;
    return [a.name, ?wohnung].join(' · ');
  }

  String _zusatz(Listenzeile zeile) {
    final a = zeile.abrechnung;
    if (a == null) return 'Bitte öffnen, um den Grund zu sehen.';
    final eck = a.ergebnis.eckdaten;
    return [
      zeitraumText(eck.von, eck.bis) ?? 'ohne Zeitraum',
      ergebnisDerAbrechnung(a.ergebnis) ?? 'noch kein Ergebnis',
      if (!a.zaehlt)
        'zählt nicht mehr'
      else
        switch (pruefstand(eck)) {
          Pruefstand.offen => 'Prüfung offen',
          final stand => pruefstandText(stand),
        },
    ].join(' · ');
  }

  Widget _eintrag(BuildContext context, Listenzeile zeile) {
    final text = Theme.of(context).textTheme;
    final gewaehlt = zeile.id == widget.gewaehlt;
    return OhneTastenwiederholung(
      child: MenuItemButton(
        focusNode: gewaehlt ? _gewaehlt : null,
        style: const ButtonStyle(
          minimumSize: WidgetStatePropertyAll(Size(_menuebreite, 56)),
          maximumSize: WidgetStatePropertyAll(Size(_menuebreite, double.infinity)),
        ),
        leadingIcon: SizedBox.square(
          dimension: 20,
          child: gewaehlt
              ? const Icon(Icons.check, size: 20, color: AppFarben.primaer)
              : null,
        ),
        onPressed: () => ref.read(nebenkostenwahlProvider.notifier).waehle(zeile.id),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _name(zeile),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.bodyMedium?.copyWith(
                color: zeile.ersetzt ? AppFarben.textTertiaer : AppFarben.textPrimaer,
              ),
            ),
            Text(
              _zusatz(zeile),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.bodySmall?.copyWith(
                color: zeile.ersetzt ? AppFarben.textTertiaer : AppFarben.textSekundaer,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final zeilen = [
      for (final g in abrechnungsgruppen(widget.liste, wohnungen: widget.wahl.alle)) ...g.zeilen,
    ];
    final stelle = zeilen.indexWhere((z) => z.id == widget.gewaehlt);
    final name = _name(zeilen[stelle]);
    Widget pfeil(IconData icon, String tooltip, int ziel) => IconButton(
          tooltip: tooltip,
          icon: Icon(icon, size: 20),
          onPressed: ziel < 0 || ziel >= zeilen.length
              ? null
              : () => ref.read(nebenkostenwahlProvider.notifier).waehle(zeilen[ziel].id),
        );
    final stil = Theme.of(context).textTheme.labelLarge;
    return Wrap(
      spacing: Mass.abstand8,
      runSpacing: Mass.abstand8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Die späteste steht oben; zur früheren geht es in der Liste abwärts.
            pfeil(Icons.chevron_left, 'Frühere Abrechnung', stelle + 1),
            const SizedBox(width: Mass.abstand8),
            Flexible(
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxWidth: Abrechnungsauswahl.hoechstbreite),
                child: MenuAnchor(
                  childFocusNode: _feld,
                  onOpen: () => WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _gewaehlt.requestFocus();
                  }),
                  builder: (context, menue, _) => OhneTastenwiederholung(
                    child: OutlinedButton.icon(
                      focusNode: _feld,
                      onPressed: () => menue.isOpen ? menue.close() : menue.open(),
                      iconAlignment: IconAlignment.end,
                      icon: const Icon(Icons.keyboard_arrow_down, size: 20),
                      label: Titelhinweis(
                        titel: name,
                        stil: stil,
                        child: Text(
                          name,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                  menuChildren: [for (final zeile in zeilen) _eintrag(context, zeile)],
                ),
              ),
            ),
            const SizedBox(width: Mass.abstand8),
            pfeil(Icons.chevron_right, 'Spätere Abrechnung', stelle - 1),
          ],
        ),
        TextButton(
          onPressed: () => ref.read(nebenkostenwahlProvider.notifier).zeigeListe(),
          child: const Text('Alle anzeigen'),
        ),
      ],
    );
  }
}
