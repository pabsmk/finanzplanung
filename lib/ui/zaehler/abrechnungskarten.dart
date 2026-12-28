import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../domain/konten/kontostand.dart' show centVon;
import '../../domain/nebenkosten/nebenkosten.dart';
import '../../domain/nebenkosten/nebenkostenfristen.dart';
import '../../domain/nebenkosten/nebenkostentexte.dart';
import '../../domain/nebenkosten/quote.dart';
import '../../domain/nebenkosten/summentexte.dart' show hatVorauszahlung;
import '../../domain/nebenkosten/zeitanteil.dart';
import '../design/tokens.dart';
import '../steuer/erklaerungen_anbieter.dart' show Abgabeeintrag, abgegebeneErklaerungenProvider;
import '../widgets/angabenkarte.dart';
import '../widgets/hinweisband.dart';
import '../widgets/ohne_tastenwiederholung.dart';
import '../widgets/status_chip.dart';
import 'nebenkosten_anbieter.dart';
import 'nebenkosten_bereich.dart' show Kostenkarte;
import 'nebenkosten_dialoge.dart';
import 'nebenkostenabrechnung_dialoge.dart';
import 'pruefung_dialog.dart';

/// Die Karten und die Kostenarten einer Abrechnung (Figma: „Zähler & Nebenkosten ·
/// Nebenkosten · eine Abrechnung“). Sie rechnen nichts: Zahlen kommen aus dem
/// Ergebnis, Hinweise und Fristen aus ihren Regeln.
class EineAbrechnung extends StatelessWidget {
  const EineAbrechnung({super.key, required this.sicht});

  final Nebenkostenuebersicht sicht;

  /// Auch im schmalen Fenster nebeneinander; jede ist so hoch wie ihr Inhalt.
  Widget _nebeneinander(Widget links, Widget rechts) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: links),
          const SizedBox(width: Mass.abstand16),
          Expanded(child: rechts),
        ],
      );

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _nebeneinander(EckdatenKarte(sicht: sicht), ErgebnisKarte(sicht: sicht)),
          const SizedBox(height: Mass.abstand16),
          _nebeneinander(PruefungKarte(sicht: sicht), Paragraf35aKarte(sicht: sicht)),
          const SizedBox(height: Mass.abstand24),
          Kostenkarte(sicht: sicht),
          const SizedBox(height: Mass.abstand24),
          GutZuWissenKarte(eckdaten: sicht.ergebnis.eckdaten),
        ],
      );
}

// ---- Gemeinsames ----

/// Speichert die Eingabetaste in einem Dialog, liegt der Fokus wieder auf dem Knopf,
/// der ihn geöffnet hat; die noch gehaltene Taste öffnete ihn gleich noch einmal.
Widget _knopf(Widget knopf) => OhneTastenwiederholung(child: knopf);

/// Ein Band, dessen Knopf die Eckdaten an der [stelle] öffnet.
Widget _bandZuEckdaten(
  BuildContext context,
  WidgetRef ref,
  int id, {
  required StatusTyp typ,
  required String text,
  required String aktion,
  required Eckdatenstelle stelle,
}) =>
    _knopf(Hinweisband(
      typ: typ,
      text: text,
      aktion: aktion,
      onAktion: () => zeigeEckdaten(context, ref, id, stelle: stelle),
    ));

/// Ein Satz unter den Zeilen einer Karte.
class _Satz extends StatelessWidget {
  const _Satz(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: Theme.of(context)
            .textTheme
            .bodyMedium
            ?.copyWith(color: AppFarben.textSekundaer),
      );
}

/// „bis“ rutscht nicht allein in eine zweite Zeile.
const _einwendungenBis = 'Einwendungen beim Vermieter\u00A0bis';

/// Der Gedankenstrich bleibt beim Wort davor und dahinter; dafür genügt das geschützte
/// Leerzeichen allein nicht.
String _zusammen(String text) => text.replaceAll(' – ', '\u00A0–\u2060\u00A0');

String? _absaetze(Iterable<String> texte) => texte.isEmpty ? null : texte.join('\n\n');

/// „87 von 1.000“.
String _von(double eigen, double gesamt) => '${zahlGenau(eigen)} von ${zahlGenau(gesamt)}';

// ---- Abrechnung & Eckdaten ----

/// Karte „Abrechnung & Eckdaten“ (Figma: „Nebenkosten · Karte „Abrechnung &
/// Eckdaten““): was zur Abrechnung eingetragen ist, und die Fristen daraus.
class EckdatenKarte extends ConsumerWidget {
  const EckdatenKarte({super.key, required this.sicht});

  final Nebenkostenuebersicht sicht;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final liste = ref.watch(nebenkostenuebersichtProvider).value;
    return Angabenkarte(
      titel: 'Abrechnung & Eckdaten',
      kopfaktion: _knopf(OutlinedButton(
        onPressed: () => zeigeEckdaten(context, ref, sicht.id),
        child: const Text('Eckdaten ändern'),
      )),
      angaben: _angaben(liste, ref.watch(stichtagProvider)),
    );
  }

  List<Angabe> _angaben(Abrechnungsliste? liste, DateTime stichtag) {
    final e = sicht.ergebnis;
    final eck = e.eckdaten;
    final mitMiteigentum = eck.istHausgeld ||
        eck.gemietet &&
            e.positionen
                .any((p) => p.position.schluessel == Umlageschluessel.miteigentumsanteile);
    return [
      Angabe('Nutzung', eck.wohnform.nutzung),
      Angabe(
        'Art',
        eck.wirksameArt.bezeichnung,
        info: eck.gemietet && eck.wirksameArt == Abrechnungsart.beides ? textArtZusammen : null,
      ),
      Angabe(
        'Zeitraum',
        zeitraumText(eck.von, eck.bis) ?? '–',
        klein: zeitraumZuLang(eck) ? 'länger als zwölf Monate' : null,
        info: zeitraumZuLang(eck) ? textZeitraumZuLang : null,
      ),
      if (eck.nutzungVon != null || eck.nutzungBis != null) _eigeneNutzung(eck),
      if (sicht.urspruenglichId case final id?)
        Angabe('Berichtigt', _urspruengliche(liste?.mit(id)?.ergebnis.eckdaten)),
      if (sicht.ersetztDurchId case final id?)
        Angabe(
          'Ersetzt durch',
          switch (liste?.mit(id)?.ergebnis.eckdaten.abrechnungVom) {
            null => 'eine berichtigte Abrechnung',
            final vom => 'die Abrechnung vom ${datumText(vom)}',
          },
        ),
      if (eck.wohnform != Wohnform.eigenheim)
        if (eck.abrechnungVom case final vom?) Angabe('Datum der Abrechnung', datumText(vom)),
      if (eck.gemietet) ..._mietfristen(eck, liste),
      if (eck.istHausgeld) ..._hausgeldfristen(eck, stichtag),
      Angabe(
        'Wohnfläche',
        '${zahlKurz(eck.wohnflaeche)}\u00A0m² von ${zahlKurz(eck.wohnflaecheHaus)}\u00A0m²',
      ),
      Angabe('Personen', '${eck.personen} von ${eck.personenHaus}'),
      Angabe('Wohneinheiten im Haus', '${eck.einheiten}'),
      if (mitMiteigentum)
        Angabe(
          'Miteigentumsanteile',
          switch ((eck.meaEigen, eck.meaGesamt)) {
            (final eigen?, final gesamt?) => _von(eigen, gesamt),
            _ => 'noch nicht eingetragen',
          },
        ),
      if (!eck.gemietet)
        if (geltendeQuote(eck.quote) case final quote?)
          Angabe(
            'Unser Anteil am Eigentum',
            eck.wirksameQuote == null
                ? '${quotentext(quote)} · hier nicht angewandt'
                : quotentext(quote),
            info: textQuote,
          ),
      Angabe('Vergleichswert pro m² und Monat', euro(eck.vergleichswert)),
    ];
  }

  Angabe _eigeneNutzung(Eckdaten eck) {
    final Eckdaten(:von, :bis, :nutzungVon, :nutzungBis) = eck;
    final vertauscht = nutzungVertauscht(nutzungVon: nutzungVon, nutzungBis: nutzungBis);
    final ausserhalb = nutzungAusserhalb(
      von: von,
      bis: bis,
      nutzungVon: nutzungVon,
      nutzungBis: nutzungBis,
    );
    return Angabe(
      'Eigene Nutzung',
      '${zeitraumText(nutzungVon ?? von, nutzungBis ?? bis)} · '
          'nach ${eck.nachMonaten ? 'Monaten' : 'Tagen'}',
      klein: vertauscht
          ? textNutzungVertauscht
          : ausserhalb
              ? textNutzungAusserhalb
              : null,
    );
  }

  /// Woran die ursprüngliche Abrechnung zu erkennen ist.
  String _urspruengliche(Eckdaten? eck) => switch ((eck?.abrechnungVom, eck?.jahr)) {
        (final vom?, _) => 'die Abrechnung vom ${datumText(vom)}',
        (null, final jahr?) => 'die Abrechnung $jahr',
        (null, null) => 'die ursprüngliche Abrechnung',
      };

  /// Die kleinen Zeilen und die Erläuterung zu einer Frist, die auf ein Wochenende
  /// fallen kann.
  Angabe _frist(String bezeichnung, Frist frist, String erklaerung) => Angabe(
        bezeichnung,
        datumText(frist.tag),
        klein: [
          if (frist.werktag case final werktag?) werktagZusatz(werktag),
          textOhneGewaehr,
        ].join('\n'),
        info: _absaetze([erklaerung, if (frist.werktag != null) textWochenende]),
      );

  List<Angabe> _mietfristen(Eckdaten eck, Abrechnungsliste? liste) {
    final urspruenglichId = sicht.urspruenglichId;
    final lage = zugangspruefung(
      sicht.ergebnis,
      urspruengliche:
          urspruenglichId == null ? null : liste?.mit(urspruenglichId)?.ergebnis,
    )?.anzeige;
    final erhalten = eck.erhaltenAm;
    return [
      if (eck.bis case final bis?)
        _frist('Muss zugehen bis', zugangsfrist(bis), textZugangsfrist),
      Angabe(
        'Abrechnung erhalten am',
        erhalten == null
            ? 'noch offen'
            : [
                datumText(erhalten),
                if (lage != null) _zusammen(zugangslageText(lage)),
              ].join(' · '),
      ),
      if (erhalten == null)
        const Angabe(_einwendungenBis, '–', info: textEinwendungsfrist)
      else
        _frist(_einwendungenBis, einwendungsfrist(erhalten), textEinwendungsfrist),
    ];
  }

  List<Angabe> _hausgeldfristen(Eckdaten eck, DateTime stichtag) {
    final beschluss = eck.beschlussAm;
    Angabe frist(String bezeichnung, DateTime tag, {String? info}) => Angabe(
          bezeichnung,
          tagLang(tag),
          klein: [
            if (tagVorbei(tag, stichtag)) textFristAbgelaufen,
            textOhneGewaehr,
          ].join('\n'),
          info: info,
        );
    final fristen = beschluss == null ? null : klagefristen(beschluss);
    return [
      if (eck.erhaltenAm case final erhalten?)
        Angabe('Abrechnung erhalten am', datumText(erhalten)),
      Angabe(
        'Beschluss am',
        beschluss == null ? 'Noch kein Beschluss eingetragen' : datumText(beschluss),
      ),
      if (beschluss != null && fristen != null) ...[
        // Die Erläuterung nennt beide Tage auch noch, wenn sie vorbei sind.
        frist(
          'Klage bis',
          fristen.klage,
          info: klagefristText(beschluss, stichtag: beschluss),
        ),
        frist('Begründung bis', fristen.begruendung),
      ],
    ];
  }
}

// ---- Ergebnis ----

const _infoOhneHerausrechnen = 'So sähe das Ergebnis aus, wenn alle Kostenarten mitzählten.';
const _infoProQm = 'Gerechnet ohne Herausgerechnetes. „Über Vergleichswert“ steht hier ab '
    'zehn Prozent darüber.';

/// Karte „Ergebnis“ (Figma: „Nebenkosten · Karte „Ergebnis““): was die Abrechnung
/// nennt, was die App nachrechnet, woraus sich das ergibt und wie es um die Zahlung
/// steht.
class ErgebnisKarte extends ConsumerWidget {
  const ErgebnisKarte({super.key, required this.sicht});

  final Nebenkostenuebersicht sicht;

  Nebenkostenergebnis get _e => sicht.ergebnis;
  Eckdaten get _eck => _e.eckdaten;

  /// Das Kennzeichen an dem Betrag, der zählt.
  (StatusTyp, String)? get _zaehlt => !sicht.zaehlt || _e.ergebnisAbrechnung == null
      ? null
      : (
          StatusTyp.neutral,
          _eck.istHausgeld && _eck.beschlussAm == null ? 'zählt vorläufig' : 'zählt',
        );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ohneBetrag = _eck.ergebnisLautAbrechnung == null;
    final urspruenglichId = sicht.urspruenglichId;
    final zugang = zugangspruefung(
      _e,
      urspruengliche: urspruenglichId == null
          ? null
          : ref.watch(nebenkostenuebersichtProvider).value?.mit(urspruenglichId)?.ergebnis,
    );
    return Angabenkarte(
      titel: 'Ergebnis',
      angaben: [
        ..._ergebnisse(),
        ..._herkunft(),
        ?_zahlung(ref.watch(stichtagProvider)),
      ],
      fuss: [
        if (ohneBetrag && _eck.wohnform != Wohnform.eigenheim)
          Row(
            children: [
              const Expanded(child: _Satz('Betrag laut Abrechnung noch nicht eingetragen')),
              const SizedBox(width: Mass.abstand8),
              _knopf(TextButton(
                onPressed: () => zeigeEckdaten(
                  context,
                  ref,
                  sicht.id,
                  stelle: Eckdatenstelle.ergebnis,
                ),
                child: const Text('Eintragen'),
              )),
            ],
          ),
        if (_e.kostenFehlen)
          Hinweisband(
            typ: StatusTyp.info,
            text: ohneBetrag
                ? 'Die Kosten der Abrechnung fehlen noch. Bis du sie einträgst, sagt das '
                    'Ergebnis nichts aus.'
                : 'Ohne Kosten rechnet die App nicht nach. Es zählt der Betrag laut Abrechnung.',
          ),
        if (_eck.istHausgeld && _eck.vorauszahlungRuecklage == null)
          _bandZuEckdaten(
            context,
            ref,
            sicht.id,
            typ: StatusTyp.info,
            text: textRuecklageFehlt,
            aktion: 'Eintragen',
            stelle: Eckdatenstelle.ruecklage,
          ),
        if (_eck.istHausgeld && _eck.beschlussAm == null)
          _bandZuEckdaten(
            context,
            ref,
            sicht.id,
            typ: StatusTyp.neutral,
            text: textBeschluss,
            aktion: 'Beschluss eintragen',
            stelle: Eckdatenstelle.beschluss,
          ),
        if (zugang != null && zugang.mitBand)
          Hinweisband(typ: StatusTyp.warnung, text: zugangsbandText(zugang)),
      ],
    );
  }

  /// Die Zeilen mit einem Ergebnis; die erste ist betont. „Dein Teil“ folgt der
  /// Zeile, deren Teil es ist, und trägt dann das Kennzeichen.
  List<Angabe> _ergebnisse() {
    final laut = _eck.ergebnisLautAbrechnung;
    final quote = _eck.wirksameQuote;
    // Wer im eigenen Haus nichts vorauszahlt, hat Kosten und kein Ergebnis.
    final nurKosten = _eck.wohnform == Wohnform.eigenheim && !hatVorauszahlung(_e);
    final kennzeichen = quote == null ? _zaehlt : null;

    final dein = switch (_e.ergebnisHaushalt) {
      final betrag? when quote != null => Angabe(
          'Dein Teil (${quotentext(quote)})',
          nurKosten && laut == null
              ? euro(betrag.abs())
              : ergebnistext(betrag, _eck.wirksameArt),
          info: textQuote,
          kennzeichen: _zaehlt,
          betont: true,
        ),
      _ => null,
    };
    final nachgerechnet = _e.hatKosten && !nurKosten
        ? Angabe(
            'Nachgerechnet',
            ergebnistext(_e.nachgerechnet, _eck.wirksameArt),
            klein: laut == null && _e.schluesselUnvollstaendig
                ? textSchluesselUnvollstaendig
                : null,
            kennzeichen: laut == null ? kennzeichen : null,
            betont: laut == null,
          )
        : null;
    final unterschied = nurKosten ? null : _e.unterschied;
    return [
      if (laut != null) ...[
        Angabe(
          'Laut Abrechnung',
          ergebnistext(laut, _eck.wirksameArt),
          kennzeichen: kennzeichen,
          betont: true,
        ),
        ?dein,
        ?nachgerechnet,
      ] else if (nachgerechnet != null) ...[
        nachgerechnet,
        ?dein,
      ] else if (_e.hatKosten) ...[
        Angabe('Kosten', euro(_e.kostenGesamt), betont: true),
        ?dein,
      ] else
        const Angabe('Ergebnis', 'noch offen', betont: true),
      if (unterschied != null && unterschied != 0) Angabe('Unterschied', euro(unterschied.abs())),
      if (_eck.gemietet && _e.hatKosten && _e.herausgerechnet != 0)
        if (_e.ohneHerausrechnen case final ohne?)
          Angabe(
            'Ohne Herausrechnen',
            ergebnistext(ohne, _eck.wirksameArt),
            info: _infoOhneHerausrechnen,
          ),
    ];
  }

  /// Woraus sich das Ergebnis ergibt.
  List<Angabe> _herkunft() {
    final nurKosten = !hatVorauszahlung(_e) && _eck.ergebnisLautAbrechnung == null;
    final proQm = _e.hatKosten && !_e.schluesselUnvollstaendig
        ? Angabe(
            'Kosten pro m² und Monat',
            [
              euro(_e.kostenProQmMonat),
              if (_eck.vergleichswert > 0)
                _e.ueberVergleichswert ? 'über Vergleichswert' : 'im Rahmen',
            ].join(' · '),
            info: _infoProQm,
          )
        : null;
    return switch (_eck.wohnform) {
      Wohnform.miete => [
          Angabe('Vereinbarte Vorauszahlungen', euro(_e.vereinbart)),
          if (_eck.vorauszahlungAngerechnet case final angerechnet?
              when !gleicherCent(angerechnet, _e.vereinbart)) ...[
            Angabe('Laut Abrechnung angerechnet', euro(angerechnet)),
            _rueckstand(),
          ],
          if (_e.hatKosten) ...[
            Angabe('Kosten (dein Anteil)', euro(_e.kostenGesamt)),
            Angabe('Davon herausgerechnet', euro(_e.herausgerechnet)),
          ],
          ?proQm,
        ],
      Wohnform.eigentumswohnung => [
          if (_e.hatKosten) Angabe('Kostenanteil', euro(_e.kostenGesamt)),
          Angabe(
            'Zuführung zur Erhaltungsrücklage',
            switch (_eck.vorauszahlungRuecklage) {
              null => 'noch nicht eingetragen',
              final betrag => euro(betrag),
            },
            info: textRuecklage,
          ),
          Angabe('Beschlossene Vorschüsse', euro(_e.vereinbart)),
          if (_eck.vorauszahlungAngerechnet != null) _rueckstand(),
          ?proQm,
        ],
      Wohnform.eigenheim => [
          if (hatVorauszahlung(_e)) Angabe('Vorauszahlungen', euro(_e.vereinbart)),
          // Ohne Vorauszahlung und Betrag steht die Summe schon ganz oben.
          if (_e.hatKosten && !nurKosten) Angabe('Kosten', euro(_e.kostenGesamt)),
          ?proQm,
        ],
    };
  }

  /// Er steht nie im Ergebnis; wer mehr gezahlt hat, hat keinen.
  Angabe _rueckstand() {
    if (_e.rueckstand > 0) {
      return Angabe('Rückstand', euro(_e.rueckstand), klein: 'nicht im Ergebnis');
    }
    return Angabe('Rückstand', gleicherCent(_e.angerechnet, _e.vereinbart) ? euro(0) : 'keiner');
  }

  /// Die Zahlungszeile; `null`, solange es nichts zu zahlen gibt oder die App es nicht
  /// weiß.
  Angabe? _zahlung(DateTime stichtag) {
    final ergebnis = _e.ergebnisAbrechnung;
    final ausgeglichen = ergebnis == null || centVon(ergebnis) == 0;
    if (_eck.beglichenAm case final tag? when ausgeglichen) {
      return Angabe('Bezahlt oder gutgeschrieben am', datumText(tag));
    }
    final f = faelligkeit(_e);
    if (f == null) {
      return !ausgeglichen &&
              _eck.istHausgeld &&
              _eck.beschlussAm != null &&
              _eck.ergebnisLautAbrechnung != null
          ? const Angabe('Fällig', 'kein Tag eingetragen', info: textFaelligkeitHausgeld)
          : null;
    }
    final (:bezeichnung, :wert) = faelligkeitText(f)!;
    return Angabe(
      bezeichnung,
      f.art == Faelligkeitsart.zuZahlenBis && tagVorbei(f.tag, stichtag)
          ? '$wert · noch offen'
          : wert,
      info: switch (f.art) {
        Faelligkeitsart.zuZahlenBis ||
        Faelligkeitsart.anhalt ||
        Faelligkeitsart.guthabenSeit =>
          textFaelligkeitMiete,
        Faelligkeitsart.lautBeschluss || Faelligkeitsart.lautVerwaltung => textFaelligkeitHausgeld,
        Faelligkeitsart.bezahlt || Faelligkeitsart.gutgeschrieben => null,
      },
    );
  }
}

// ---- Prüfung ----

/// Karte „Prüfung“ (Figma: „Nebenkosten · Karte „Prüfung““): wie weit sie ist und bis
/// wann. Eintragen lässt sie der Dialog, den auch der abgehakte Termin öffnet.
class PruefungKarte extends ConsumerWidget {
  const PruefungKarte({super.key, required this.sicht});

  final Nebenkostenuebersicht sicht;

  static Iterable<Angabe> _notiz(String bezeichnung, String? text) => [
        if (text != null && text.trim().isNotEmpty) Angabe(bezeichnung, text.trim()),
      ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eck = sicht.ergebnis.eckdaten;
    final stand = pruefstand(eck);
    final erledigt = stand == Pruefstand.erledigt;
    final abgelaufen = prueffristAbgelaufen(eck, ref.watch(stichtagProvider));
    final termin = sicht.prueftermin;
    void oeffne(Pruefvorgang vorgang) =>
        zeigePruefungDialog(context, ref, eckdatenId: sicht.id, vorgang: vorgang);

    final klein = [
      if (!erledigt && sicht.haken != null) 'Der Termin ist abgehakt.',
      if (!erledigt && abgelaufen)
        eck.gemietet ? textEinwendungsfristAbgelaufen : textFristAbgelaufen,
    ];
    return Angabenkarte(
      titel: 'Prüfung',
      angaben: [
        Angabe(
          'Stand',
          switch (stand) {
            Pruefstand.offen => 'Noch nicht abgeschlossen',
            Pruefstand.einwendungErhoben =>
              'Einwendung erhoben am ${datumText(eck.einwendungAm!)}',
            Pruefstand.erledigt => 'Abgeschlossen am ${datumText(eck.erledigtAm!)}',
          },
          klein: klein.isEmpty ? null : klein.join('\n'),
        ),
        if (stand == Pruefstand.einwendungErhoben) ..._notiz('Notiz', eck.einwendungNotiz),
        if (termin != null && !erledigt && !abgelaufen)
          eck.gemietet
              ? Angabe(_einwendungenBis, datumText(termin.tag), klein: textOhneGewaehr)
              : Angabe('Klage bis', tagLang(termin.tag), klein: textOhneGewaehr),
        if (erledigt) ...[
          ..._notiz('Notiz', eck.erledigtNotiz),
          if (eck.gemietet)
            if (eck.einwendungAm case final tag?) ...[
              Angabe('Einwendung erhoben am', datumText(tag)),
              ..._notiz('Notiz zur Einwendung', eck.einwendungNotiz),
            ],
        ],
        if (eck.gemietet) ...[
          if (eck.einsichtVerlangtAm case final tag?)
            Angabe('Einsicht verlangt am', datumText(tag), info: textEinsicht),
          if (eck.einsichtGenommenAm case final tag?)
            Angabe('Einsicht genommen am', datumText(tag), info: textEinsicht),
        ],
      ],
      aktionen: [
        if (erledigt)
          _knopf(TextButton(
            onPressed: () => pruefungWiederOeffnen(context, ref, eckdatenId: sicht.id),
            child: const Text('Wieder öffnen'),
          ))
        else ...[
          if (eck.gemietet)
            _knopf(OutlinedButton(
              onPressed: () => oeffne(Pruefvorgang.einwendung),
              child: Text(
                stand == Pruefstand.einwendungErhoben
                    ? 'Einwendung ändern …'
                    : 'Einwendung festhalten …',
              ),
            )),
          _knopf(FilledButton.tonal(
            onPressed: () => oeffne(Pruefvorgang.abschliessen),
            child: const Text('Prüfung abschließen …'),
          )),
        ],
      ],
    );
  }
}

// ---- § 35a ----

/// Karte „§ 35a“ (Figma: „Nebenkosten · Karte „§ 35a““): die Beträge der Abrechnung,
/// in welchem Steuerjahr sie zählen und ob sie als Belege festgehalten sind.
class Paragraf35aKarte extends ConsumerStatefulWidget {
  const Paragraf35aKarte({super.key, required this.sicht});

  final Nebenkostenuebersicht sicht;

  @override
  ConsumerState<Paragraf35aKarte> createState() => _Paragraf35aKarteState();
}

class _Paragraf35aKarteState extends ConsumerState<Paragraf35aKarte> {
  /// Nach dem Festhalten steht „Festhalten lösen“ an derselben Stelle und umgekehrt.
  /// Es bleibt derselbe Knopf, sonst verlöre er dabei den Tastaturfokus.
  final _kopfknopf = GlobalKey();

  /// Der zuletzt gelesene Stand; er bleibt stehen, während neu gelesen wird.
  Paragraf35aStand? _letzter;

  Nebenkostenuebersicht get sicht => widget.sicht;

  Eckdaten get _eck => sicht.ergebnis.eckdaten;

  /// Die Beträge je Art; eine eingetragene 0 steht auch da.
  List<Angabe> _betraege() => [
        for (final art in const [Paragraf35a.haushaltsnah, Paragraf35a.handwerker])
          if (sicht.ergebnis.betrag35a(art) case final betrag
              when centVon(betrag) > 0 || getragen35a(_eck, art) != null)
            Angabe(
              bezeichnung35a(_eck, art),
              euro(betrag),
              // Von Miteigentümern ist bei einer gemieteten Wohnung keine Rede.
              info: _eck.gemietet ? ersterSatz(text35aGetragen) : text35aGetragen,
            ),
      ];

  @override
  Widget build(BuildContext context) {
    final gelesen = ref.watch(paragraf35aStandProvider(sicht.id));
    final stand = gelesen.hasError
        ? null
        : gelesen.isLoading
            ? (_letzter?.abrechnungId == sicht.id ? _letzter : null)
            : gelesen.value;
    _letzter = stand;
    if (stand == null) {
      return Angabenkarte(
        titel: '§ 35a',
        angaben: _betraege(),
        fuss: [
          // Ohne diesen Satz sähe es so aus, als wäre nichts festgehalten.
          if (gelesen.hasError)
            const Hinweisband(
              typ: StatusTyp.kritisch,
              text: 'Ob die §\u00A035a-Beträge festgehalten sind, ließ sich nicht lesen.',
            ),
        ],
      );
    }
    final mitBetraegen = stand.betraege.isNotEmpty;
    return switch (stand.lage) {
      Paragraf35aLage.festgehalten => _ganz(
          stand,
          knopf: OutlinedButton(
            key: _kopfknopf,
            onPressed: () => _loesen(stand),
            child: const Text('Festhalten lösen'),
          ),
        ),
      Paragraf35aLage.zaehltNicht =>
        _nurBetraege('Es zählen die Beträge der berichtigten Abrechnung.'),
      Paragraf35aLage.nichtSelbstBewohnt => _nurBetraege(
          _eck.gemietet ? ersterSatz(text35aNichtBewohnt) : text35aNichtBewohnt,
        ),
      Paragraf35aLage.urspruenglicheFestgehalten => mitBetraegen
          ? _ganz(
              stand,
              knopf: OutlinedButton(
                key: _kopfknopf,
                onPressed: () => _zeigeDialog(ersetzen: true),
                child: const Text('Ersetzen …'),
              ),
              zustand: Hinweisband(
                typ: StatusTyp.info,
                text: switch (stand.fruehereFestgehalten?.steuerjahr) {
                  final jahr? => ersetzenText(jahr),
                  null => 'Die §\u00A035a-Beträge der ursprünglichen Abrechnung sind '
                      'festgehalten, Belege dazu gibt es keine mehr. „Ersetzen“ hält die '
                      'berichtigten Beträge fest.',
                },
              ),
            )
          : Angabenkarte(
              titel: '§ 35a',
              fuss: [
                switch (stand.fruehereFestgehalten?.steuerjahr) {
                  final jahr? => Hinweisband(
                      typ: StatusTyp.info,
                      text: 'Die §\u00A035a-Beträge der ursprünglichen Abrechnung sind für $jahr '
                          'festgehalten und zählen weiter. Lösen kannst du sie dort.',
                    ),
                  null => const _Satz(
                      'Die §\u00A035a-Beträge der ursprünglichen Abrechnung sind festgehalten, '
                      'Belege dazu gibt es keine mehr.',
                    ),
                },
              ],
            ),
      _ when !mitBetraegen =>
        _nurBetraege(textKeineBetraege35a),
      Paragraf35aLage.ohneStichtag => _ganz(
          stand,
          knopf: _festhalten('§ 35a festhalten'),
          zustand: Hinweisband(
            typ: StatusTyp.warnung,
            text: 'Ohne „${stichtagfeld35a(_eck.wohnform)}“ zählen die §\u00A035a-Beträge in '
                'keinem Steuerjahr. Trag das Datum in den Eckdaten ein oder halte die Beträge '
                'für ein Jahr fest.',
          ),
        ),
      Paragraf35aLage.offen => _ganz(
          stand,
          knopf: _festhalten('§ 35a für ${stand.stichtag!.year} festhalten'),
        ),
    };
  }

  Widget _nurBetraege(String satz) =>
      Angabenkarte(titel: '§ 35a', angaben: _betraege(), fuss: [_Satz(satz)]);

  void _zeigeDialog({bool ersetzen = false}) => showDialog<void>(
        context: context,
        builder: (_) => Paragraf35aDialog(eckdatenId: sicht.id, ersetzen: ersetzen),
      );

  Widget _festhalten(String text) => Tooltip(
        message: 'Legt die Beträge als Belege im Modul Steuer an.',
        child: OutlinedButton(key: _kopfknopf, onPressed: _zeigeDialog, child: Text(text)),
      );

  /// Alle Zeilen mit dem [knopf], dem Hinweis zum [zustand] und den Zusätzen dahinter.
  Widget _ganz(
    Paragraf35aStand stand, {
    required Widget knopf,
    Widget? zustand,
  }) {
    final e = sicht.ergebnis;
    final belege = stand.belege;
    final belegjahr = belege.isEmpty ? null : steuerjahrVon(belege.first);
    final stichtag = stand.stichtag;
    final mitBetraegen = stand.betraege.isNotEmpty;
    final liste = ref.watch(nebenkostenuebersichtProvider).value;
    final verschieden = liste == null ? null : verschiedeneWahl35a(liste)[sicht.id];
    final satzjahr = belegjahr ?? stichtag?.year ?? ref.watch(planjahrProvider);
    return Angabenkarte(
      titel: '§ 35a',
      kopfaktion: _knopf(knopf),
      angaben: [
        ..._betraege(),
        if (mitBetraegen)
          if (stand.festgehalten) ...[
            if (belegjahr != null) Angabe('Steuerjahr', '$belegjahr'),
          ] else if (stichtag != null)
            Angabe(
              'Steuerjahr',
              '${stichtag.year} · ${stichtagtext35a(_eck.wohnform, stichtag)}',
            ),
        if (stand.festgehaltenAm case final am?) ...[
          Angabe(
            'Festgehalten',
            belegjahr == null
                ? 'am ${datumText(am)} · keine Belege mehr da'
                : 'für $belegjahr · am ${datumText(am)}',
          ),
          // Sind alle Belege weg, sagt das schon die Zeile darüber.
          if (belege.isNotEmpty && stand.ohneBeleg.isNotEmpty)
            Angabe(
              'Nicht als Beleg da',
              [
                for (final b in stand.ohneBeleg) '${kurzname35a(b.art)} ${euro(b.betrag)}',
              ].join(', '),
            ),
        ],
        if (mitBetraegen)
          if (e.steuerermaessigung case final ermaessigung?)
            Angabe(
              'Rechnerische Ermäßigung, ohne Höchstbetrag',
              euro(ermaessigung),
              info: text35aHoechstbetrag,
              kennzeichen:
                  e.ermaessigungVorlaeufig ? (StatusTyp.neutral, 'vorläufig') : null,
            ),
      ],
      fuss: [
        ?zustand,
        if (!stand.festgehalten && stand.vorbelegtMitQuote)
          _bandZuEckdaten(
            context,
            ref,
            sicht.id,
            typ: StatusTyp.info,
            text: text35aVorbelegt,
            aktion: 'Eintragen',
            stelle: Eckdatenstelle.getragen35a,
          ),
        if (e.fehlendeSaetze.isNotEmpty && satzjahr != null)
          _Satz(fehlenderSatzText(e.fehlendeSaetze, satzjahr)),
        if (stand.abweichungen.isNotEmpty)
          Hinweisband(
            typ: StatusTyp.info,
            text: 'Die festgehaltenen Belege weichen von der Abrechnung ab: ${[
              for (final a in stand.abweichungen)
                '${kurzname35a(a.art)} ${euro(a.beleg)} statt ${euro(a.abrechnung)}',
            ].join(', ')}. Hast du sie selbst geändert, ist nichts zu tun. Sonst löse das '
                'Festhalten und halte die Beträge neu fest.',
          ),
        if (verschieden != null)
          Hinweisband(typ: StatusTyp.neutral, text: verschiedeneJahreText(verschieden)),
      ],
    );
  }

  Future<void> _loesen(Paragraf35aStand stand) async {
    final melder = ScaffoldMessenger.of(context);
    final repo = ref.read(nebenkostenRepositoryProvider);
    final bestaetigt = await paragraf35aLoesenBestaetigen(
      context,
      stand: stand,
      zaehltDanach: sicht.zaehlt &&
          stand.fruehereFestgehalten == null &&
          (sicht.wohnung?.selbstBewohnt ?? true),
      nutzung: _eck.wohnform,
      abgegebeneJahre: {
        for (final a in ref.read(abgegebeneErklaerungenProvider).value ?? const <Abgabeeintrag>[])
          a.schluessel.steuerjahr,
      },
    );
    if (!bestaetigt) return;
    String meldung;
    try {
      await repo.loeseParagraf35a(stand.abrechnungId);
      meldung = 'Festhalten gelöst.';
    } catch (fehler) {
      meldung = nichtGespeichert(fehler);
    }
    if (!melder.mounted) return;
    melder
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(meldung)));
  }
}

// ---- Gut zu wissen ----

/// Karte „Gut zu wissen“ (Figma: „Nebenkosten · Karte „Gut zu wissen““): was zu dieser
/// Art von Abrechnung allgemein gilt.
class GutZuWissenKarte extends StatelessWidget {
  const GutZuWissenKarte({super.key, required this.eckdaten});

  final Eckdaten eckdaten;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final mitFrist = eckdaten.gemietet && eckdaten.erhaltenAm != null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Mass.abstand20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Gut zu wissen',
              style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
            ),
            for (final (i, eintrag) in gutZuWissen(eckdaten).indexed) ...[
              const SizedBox(height: Mass.abstand12),
              Text(
                eintrag.titel,
                style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer),
              ),
              const SizedBox(height: Mass.abstand4),
              _Satz(eintrag.text),
              // Der erste Eintrag nennt dann einen gerechneten Tag.
              if (i == 0 && mitFrist) ...[
                const SizedBox(height: Mass.abstand4),
                Text(
                  textOhneGewaehr,
                  style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
