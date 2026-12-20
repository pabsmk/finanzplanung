import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db/datenbank.dart' show KontoZeile;
import '../../data/posten_repository.dart';
import '../../domain/posten/abbuchungscheck.dart';
import '../../domain/posten/einnahmencheck.dart';
import '../../domain/posten/monatswert.dart';
import '../design/tokens.dart';
import '../haushaltsbuch/konten_anbieter.dart';
import '../shell/modulkuerzel.dart';
import '../widgets/datentabelle.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import '../widgets/verlaufstexte.dart';
import '../widgets/zweizeilig.dart';
import 'posten_anbieter.dart';
import 'posten_dialog.dart';

/// Chip der Spalte „Status“.
(StatusTyp, String) _statusChip(PostenMitStand p) => switch (p.status) {
      Postenstatus.aktiv => (StatusTyp.positiv, 'aktiv'),
      Postenstatus.beendet => (StatusTyp.neutral, 'beendet'),
      Postenstatus.zukuenftig => (StatusTyp.info, 'ab ${monatText(p.posten.beginn!)}'),
    };

/// Text der Spalte „Zeitraum“.
String _zeitraum(Posten p) => switch ((p.beginn, p.ende)) {
      (null, null) => 'unbefristet',
      (final b?, null) => 'ab ${datumText(b)}',
      (null, final e?) => 'bis ${datumText(e)}',
      (final b?, final e?) => '${datumText(b)} – ${datumText(e)}',
    };

/// Modul Einnahmen & Ausgaben nach dem gleichnamigen Figma-Screen:
/// wiederkehrende Posten mit Intervall, Monatswert und Laufzeit, getrennt in
/// die Reiter Einnahmen und Ausgaben.
class PostenScreen extends ConsumerStatefulWidget {
  /// Öffnet mit dem Reiter „Ausgaben“, wenn [mitAusgaben] gesetzt ist.
  const PostenScreen({super.key, this.mitAusgaben = false});

  /// Nur beim Anlegen gelesen; danach wählt der Nutzer den Reiter selbst.
  final bool mitAusgaben;

  @override
  ConsumerState<PostenScreen> createState() => _PostenScreenState();
}

class _PostenScreenState extends ConsumerState<PostenScreen> {
  final _suche = TextEditingController();
  final _suchfokus = FocusNode();
  late Postenart _art = widget.mitAusgaben ? Postenart.ausgabe : Postenart.einnahme;
  bool _nurAktive = false;

  @override
  void dispose() {
    _suche.dispose();
    _suchfokus.dispose();
    super.dispose();
  }

  void _zurSuche() {
    _suchfokus.requestFocus();
    _suche.selection = TextSelection(baseOffset: 0, extentOffset: _suche.text.length);
  }

  void _oeffnen([Posten? posten]) {
    // Einnahmen bekommen ihren Eingang, Ausgaben ihre Abbuchung mit – jeweils
    // aus dem Abgleich ihrer eigenen Art.
    final Eingang? eingang = switch (posten?.art) {
      Postenart.einnahme => ref.read(einnahmenabgleichProvider).value?[posten?.id],
      Postenart.ausgabe => ref.read(ausgabenabgleichProvider).value?[posten?.id],
      null => null,
    };
    showDialog<void>(
      context: context,
      builder: (_) => PostenDialog(art: posten?.art ?? _art, bisher: posten, eingang: eingang),
    );
  }

  @override
  Widget build(BuildContext context) {
    final einnahmen = ref.watch(postenuebersichtProvider(Postenart.einnahme));
    final ausgaben = ref.watch(postenuebersichtProvider(Postenart.ausgabe));
    for (final quelle in [einnahmen, ausgaben]) {
      if (quelle.hasError) {
        return Center(child: Text('Posten konnten nicht geladen werden: ${quelle.error}'));
      }
      if (!quelle.hasValue) return const Center(child: CircularProgressIndicator());
    }
    final istAusgabe = _art == Postenart.ausgabe;
    final alle = (istAusgabe ? ausgaben : einnahmen).requireValue;
    // Der Abgleich mit dem Haushaltsbuch hält die Liste nicht auf.
    // Je Reiter nur der eigene Abgleich: Einnahmen zeigen Eingänge, Ausgaben
    // Abbuchungen.
    final Map<int, Eingang> eingaenge = istAusgabe
        ? ref.watch(ausgabenabgleichProvider).value ?? const <int, Abbuchung>{}
        : ref.watch(einnahmenabgleichProvider).value ?? const <int, Eingang>{};
    // Das Zielkonto einer Ausgabe steht wie das Feld im Dialog erst ab zwei
    // Konten unter ihrer Kategorie. Auch die Konten halten die Liste nicht
    // auf: Bis sie da sind, steht dort nur die Kategorie.
    final konten = istAusgabe && ref.watch(mehrereKontenProvider)
        ? ref.watch(kontenProvider).value
        : null;
    final suchtext = _suche.text.trim().toLowerCase();
    final sichtbar = [
      for (final p in alle)
        if ((!_nurAktive || p.status == Postenstatus.aktiv) &&
            (suchtext.isEmpty ||
                p.posten.bezeichnung.toLowerCase().contains(suchtext) ||
                p.posten.kategorie.toLowerCase().contains(suchtext)))
          p,
    ];
    final neu = istAusgabe ? 'Neue Ausgabe' : 'Neue Einnahme';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Modulkuerzel(
            onNeu: _oeffnen,
            onSuchen: _zurSuche,
            child: Modulkopf(
              titel: 'Einnahmen & Ausgaben',
              untertitel: 'Einnahmen ${euro(summeAktiv(einnahmen.requireValue))} · '
                  'laufende Ausgaben ${euro(summeAktiv(ausgaben.requireValue))} pro Monat · '
                  'aktive Posten zum Stichtag',
              aktionen: [
                FilledButton.icon(
                  onPressed: _oeffnen,
                  icon: const Icon(Icons.add, size: 20),
                  label: Text(neu),
                ),
              ],
            ),
          ),
          const SizedBox(height: Mass.abstand24),
          Row(
            children: [
              for (final (art, name, anzahl) in [
                (Postenart.einnahme, 'Einnahmen', einnahmen.requireValue.length),
                (Postenart.ausgabe, 'Ausgaben', ausgaben.requireValue.length),
              ]) ...[
                AuswahlChip(
                  text: '$name · $anzahl',
                  ausgewaehlt: art == _art,
                  onTap: () => setState(() => _art = art),
                ),
                const SizedBox(width: Mass.abstand8),
              ],
              const SizedBox(width: Mass.abstand8),
              Suchfeld(
                controller: _suche,
                focusNode: _suchfokus,
                hinweis: 'Posten oder Kategorie suchen',
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(width: Mass.abstand8),
              AuswahlChip(
                text: 'Nur aktive',
                ausgewaehlt: _nurAktive,
                onTap: () => setState(() => _nurAktive = !_nurAktive),
              ),
            ],
          ),
          const SizedBox(height: Mass.abstand24),
          Expanded(
            child: alle.isEmpty
                ? Align(
                    alignment: Alignment.topCenter,
                    child: Leerzustand(
                      icon: Icons.swap_vert,
                      titel: istAusgabe ? 'Noch keine Ausgaben' : 'Noch keine Einnahmen',
                      erklaerung: istAusgabe
                          ? 'Trage laufende Ausgaben ein, die nicht über einen Vertrag oder '
                              'Kredit laufen – etwa Miete, Lebensmittel oder Rücklagen.'
                          : 'Trage regelmäßige Einnahmen ein – etwa Gehalt, Kindergeld oder '
                              'Zinsen. Jährliche Beträge werden auf den Monat umgerechnet.',
                      aktion: neu,
                      onAktion: _oeffnen,
                    ),
                  )
                : _Postentabelle(
                    // Die Spalten unterscheiden sich je Reiter.
                    key: ValueKey(_art),
                    posten: sichtbar,
                    mitKostenart: istAusgabe,
                    eingaenge: eingaenge,
                    konten: konten,
                    onTap: (p) => _oeffnen(p.posten),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Tabelle nach dem Figma-Baustein „Tabelle/Postenzeile“; die Spalte „Art“
/// gibt es nur bei Ausgaben.
class _Postentabelle extends StatelessWidget {
  const _Postentabelle({
    super.key,
    required this.posten,
    required this.mitKostenart,
    required this.eingaenge,
    required this.konten,
    required this.onTap,
  });

  final List<PostenMitStand> posten;
  final bool mitKostenart;

  /// Der jüngste Eingang im Haushaltsbuch je Einnahme bzw. die jüngste
  /// Abbuchung ([Abbuchung]) je fester Ausgabe; er steht statt der Notiz unter
  /// der Bezeichnung.
  final Map<int, Eingang> eingaenge;

  /// Die Konten für das Zielkonto unter der Kategorie; `null` mit weniger als
  /// zwei Konten und solange sie laden – dann steht nur die Kategorie da.
  final List<KontoZeile>? konten;
  final ValueChanged<PostenMitStand> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);

    return Datentabelle(
      leerText: 'Kein Posten passt zu Suche und Filter.',
      // Die Betragsspalte trägt die nächste Betragsänderung darunter und ist
      // dafür breiter; die Tabelle braucht dann etwas mehr Platz.
      mindestbreite: 1120,
      spalten: [
        const Tabellenspalte('Bezeichnung'),
        const Tabellenspalte('Kategorie', breite: 150),
        if (mitKostenart) const Tabellenspalte('Art', breite: 72),
        const Tabellenspalte('Betrag', breite: 132, rechts: true),
        const Tabellenspalte('Intervall', breite: 96),
        const Tabellenspalte('Monatlich', breite: 96, rechts: true),
        const Tabellenspalte('Zeitraum', breite: 170),
        const Tabellenspalte('Status', breite: 96),
      ],
      zeilen: posten.length,
      onTap: (i) => onTap(posten[i]),
      zellen: (context, i) {
        final p = posten[i].posten;
        final betrag = euro(posten[i].betragAmStichtag);
        final naechster = posten[i].naechsterStand;
        final (typ, chiptext) = _statusChip(posten[i]);
        final eingang = eingaenge[p.id];
        final zweiteZeile = switch (eingang) {
          final Abbuchung a => abbuchungText(a),
          final Eingang e => eingangText(e),
          null => p.notiz,
        };
        final zeile = Text(
          zweiteZeile,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: text.bodySmall?.copyWith(
            color: eingang != null && eingang.abweichend
                ? AppFarben.statusWarnung
                : AppFarben.textSekundaer,
          ),
        );
        return [
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(p.bezeichnung, maxLines: 1, overflow: TextOverflow.ellipsis, style: betont),
              if (eingang case final Abbuchung a)
                // Nur die Abbuchung nennt im Tooltip die Buchung dazu.
                Tooltip(message: abbuchungTooltip(a), child: zeile)
              else if (zweiteZeile.isNotEmpty)
                zeile,
            ],
          ),
          if ((p.zielkontoId, konten) case (final ziel?, final konten?))
            // Die Kategorie bleibt wie in den übrigen Zeilen, darunter das
            // Konto, auf dem das Geld liegen bleibt.
            Zweizeilig(
              p.kategorie,
              '→ ${kontoAnzeigeZuId(ziel, konten)}',
              obenNormal: true,
              obenFarbe: AppFarben.textSekundaer,
            )
          else
            Text(p.kategorie, maxLines: 1, overflow: TextOverflow.ellipsis, style: sekundaer),
          if (mitKostenart) Text(p.kostenart ?? '', style: sekundaer),
          if (naechster == null)
            Text(betrag, style: betont)
          else
            // Auch ein großer nächster Betrag bleibt ganz zu lesen.
            Zweizeilig(betrag, naechsteAenderungText(naechster), rechts: true, ganz: true),
          Text(p.intervall, maxLines: 1, overflow: TextOverflow.ellipsis, style: sekundaer),
          Text(euro(posten[i].monatlichAmStichtag), style: betont),
          Text(
            _zeitraum(p),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
          ),
          StatusChip(typ: typ, text: chiptext),
        ];
      },
    );
  }
}
