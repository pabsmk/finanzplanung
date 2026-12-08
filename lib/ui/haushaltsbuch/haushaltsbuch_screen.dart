import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
import '../../domain/haushaltsbuch/istsummen.dart';
import '../design/tokens.dart';
import '../shell/modulkuerzel.dart';
import '../widgets/datentabelle.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import '../widgets/zeitraumwahl.dart';
import 'buchung_dialog.dart';
import 'haushaltsbuch_anbieter.dart';
import 'kontoimport_ansicht.dart';

enum _Typfilter {
  alle('Alle'),
  einnahmen('Einnahmen'),
  ausgaben('Ausgaben'),
  umbuchungen('Umbuchungen');

  const _Typfilter(this.bezeichnung);
  final String bezeichnung;

  /// „Ausgaben“ zeigt alles, was in der Kennzahl „Ausgaben“ zählt – auch
  /// Erstattungen und unbekannte Typen –, „Umbuchungen“ beide Richtungen.
  bool passt(BuchungZeile b) {
    final w = buchungswirkung(b.typ);
    return switch (this) {
      _Typfilter.alle => true,
      _Typfilter.einnahmen => w == Buchungswirkung.einnahme,
      _Typfilter.ausgaben => w.zaehltInAusgaben,
      _Typfilter.umbuchungen => w == Buchungswirkung.neutral,
    };
  }
}

/// Modul Haushaltsbuch nach dem gleichnamigen Figma-Screen: Ist-Buchungen
/// eines Monats oder Jahres mit Summen, Filter, Suche, Anlegen und Bearbeiten.
/// Der Button „Kontoimport“ wechselt in die Ansicht zum Einlesen einer CSV.
class HaushaltsbuchScreen extends ConsumerStatefulWidget {
  const HaushaltsbuchScreen({super.key, this.mitKontoimport = false});

  /// Öffnet das Modul gleich in der Ansicht „Kontoimport“ – für den Hinweis
  /// auf dem Dashboard.
  final bool mitKontoimport;

  @override
  ConsumerState<HaushaltsbuchScreen> createState() => _HaushaltsbuchScreenState();
}

class _HaushaltsbuchScreenState extends ConsumerState<HaushaltsbuchScreen> {
  final _suche = TextEditingController();
  final _suchfokus = FocusNode();

  /// Erster Tag des angezeigten Monats; im Jahresmodus zählt nur das Jahr.
  late DateTime _monat = monatsanfang(ref.read(stichtagProvider));
  bool _ganzesJahr = false;

  /// Ob der Nutzer in einen Zeitraum ohne den heutigen Tag geblättert hat.
  /// Sonst folgt nur die Ansicht nicht dem Tageswechsel – eine neue Buchung
  /// soll trotzdem den heutigen Tag vorschlagen.
  bool _geblaettert = false;
  _Typfilter _typ = _Typfilter.alle;
  late bool _kontoimport = widget.mitKontoimport;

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

  bool _imZeitraum(DateTime datum) =>
      _ganzesJahr ? datum.year == _monat.year : imMonat(datum, _monat);

  /// Blättert einen Monat bzw. im Jahresmodus ein Jahr weiter oder zurück.
  /// Wer zurück in den Zeitraum mit dem heutigen Tag blättert, hat nichts
  /// Abweichendes mehr gewählt: Der Datumsvorschlag folgt dann wieder dem
  /// Tageswechsel.
  void _blaettern(int richtung) => setState(() {
        _monat = edate(_monat, richtung * (_ganzesJahr ? 12 : 1));
        _geblaettert = !_imZeitraum(ref.read(stichtagProvider));
      });

  Future<void> _oeffnen([BuchungZeile? buchung]) async {
    final stichtag = ref.read(stichtagProvider);
    final datum = await showDialog<DateTime>(
      context: context,
      builder: (_) => BuchungDialog(
        bisher: buchung,
        // Der heutige Tag – nur wer bewusst in einen anderen Monat geblättert
        // hat, bekommt den Ersten des gezeigten Monats.
        vorgabeDatum: !_geblaettert || _imZeitraum(stichtag) ? stichtag : _monat,
      ),
    );
    // Steht die Buchung außerhalb des gezeigten Zeitraums – etwa mit einem
    // getippten Jahr –, sähe man sie sonst still verschwinden.
    if (datum == null || _imZeitraum(datum) || !mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Die Buchung steht im ${monatLang(datum)}.')));
  }

  @override
  Widget build(BuildContext context) {
    if (_kontoimport) {
      return KontoimportAnsicht(onZurueck: () => setState(() => _kontoimport = false));
    }
    return ref.watch(buchungenProvider).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (fehler, _) =>
              Center(child: Text('Buchungen konnten nicht geladen werden: $fehler')),
          data: _inhalt,
        );
  }

  Widget _inhalt(List<BuchungZeile> alle) {
    final imZeitraum = [for (final b in alle) if (_imZeitraum(b.datum)) b];
    // Erstattungen mindern die Ausgaben, Umbuchungen zählen nicht.
    final summe = istSumme([for (final b in imZeitraum) ?istbuchung(b)]);
    final suchtext = _suche.text.trim().toLowerCase();
    final sichtbar = [
      for (final b in imZeitraum)
        if (_typ.passt(b) &&
            (suchtext.isEmpty ||
                b.beschreibung.toLowerCase().contains(suchtext) ||
                b.kategorie.toLowerCase().contains(suchtext)))
          b,
    ];
    final zeitraum = _ganzesJahr ? '${_monat.year}' : monatLang(_monat);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Modulkuerzel(
            onNeu: _oeffnen,
            // Ohne Buchungen gibt es kein Suchfeld.
            onSuchen: alle.isEmpty ? null : _zurSuche,
            child: Modulkopf(
              titel: 'Haushaltsbuch',
              untertitel: [
                zeitraum,
                'Einnahmen ${euro(summe.einnahmen)}',
                'Ausgaben ${euro(summe.ausgaben)}',
                'Saldo ${euro(summe.saldo)}',
              ].join(' · '),
              aktionen: [
                OutlinedButton.icon(
                  onPressed: () => setState(() => _kontoimport = true),
                  icon: const Icon(Icons.file_upload_outlined, size: 20),
                  label: const Text('Kontoimport'),
                ),
                FilledButton.icon(
                  onPressed: _oeffnen,
                  icon: const Icon(Icons.add, size: 20),
                  label: const Text('Neue Buchung'),
                ),
              ],
            ),
          ),
          const SizedBox(height: Mass.abstand24),
          if (alle.isEmpty)
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: Leerzustand(
                  icon: Icons.list_alt_outlined,
                  titel: 'Noch keine Buchungen',
                  erklaerung: 'Trage ein, was tatsächlich auf dem Konto passiert ist – Gehalt, '
                      'Einkäufe, Miete. Zahlungen auf Verträge und Kredite erfasst du in deren '
                      'Modulen.',
                  aktion: 'Neue Buchung',
                  onAktion: _oeffnen,
                ),
              ),
            )
          else ...[
            Wrap(
              spacing: Mass.abstand8,
              runSpacing: Mass.abstand8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Zeitraumwahl(
                  text: zeitraum,
                  onZurueck: () => _blaettern(-1),
                  onWeiter: () => _blaettern(1),
                ),
                AuswahlChip(
                  text: 'Ganzes Jahr',
                  ausgewaehlt: _ganzesJahr,
                  onTap: () => setState(() => _ganzesJahr = !_ganzesJahr),
                ),
                const SizedBox(width: Mass.abstand8),
                for (final t in _Typfilter.values)
                  AuswahlChip(
                    text: t.bezeichnung,
                    ausgewaehlt: t == _typ,
                    onTap: () => setState(() => _typ = t),
                  ),
                const SizedBox(width: Mass.abstand8),
                Suchfeld(
                  controller: _suche,
                  focusNode: _suchfokus,
                  hinweis: 'Buchung oder Kategorie suchen',
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ),
            const SizedBox(height: Mass.abstand24),
            Expanded(child: _Buchungstabelle(buchungen: sichtbar, onTap: _oeffnen)),
          ],
        ],
      ),
    );
  }
}

/// Tabelle nach dem Figma-Baustein „Tabelle/Buchungszeile“.
class _Buchungstabelle extends StatelessWidget {
  const _Buchungstabelle({required this.buchungen, required this.onTap});

  final List<BuchungZeile> buchungen;
  final ValueChanged<BuchungZeile> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final gedaempft = text.labelLarge?.copyWith(color: AppFarben.textSekundaer);

    return Datentabelle(
      zeilenhoehe: 48,
      mindestbreite: 880,
      leerText: 'Keine Buchungen in diesem Zeitraum.',
      spalten: const [
        Tabellenspalte('Datum', breite: 92),
        Tabellenspalte('Beschreibung'),
        Tabellenspalte('Kategorie', breite: 220),
        Tabellenspalte('Typ', breite: 160),
        Tabellenspalte('Betrag', breite: 120, rechts: true),
      ],
      zeilen: buchungen.length,
      onTap: (i) => onTap(buchungen[i]),
      zellen: (context, i) {
        final b = buchungen[i];
        final wirkung = buchungswirkung(b.typ);
        final chiptyp = switch (wirkung) {
          Buchungswirkung.einnahme => StatusTyp.positiv,
          Buchungswirkung.ausgabe || Buchungswirkung.neutral => StatusTyp.neutral,
          Buchungswirkung.erstattung => StatusTyp.info,
          Buchungswirkung.unbekannt => StatusTyp.warnung,
        };
        // Eine Erstattung steht mit Minus, wie sie in den Ausgaben zählt; eine
        // Umbuchung zählt nirgends, deshalb ist nur ihr Betrag gedämpft.
        final betrag = switch (wirkung) {
          Buchungswirkung.erstattung => Text(euro(-b.betrag), style: betont),
          Buchungswirkung.neutral => Text(euro(b.betrag), style: gedaempft),
          _ => Text(euro(b.betrag), style: betont),
        };
        return [
          Text(datumText(b.datum), style: sekundaer),
          Text(b.beschreibung, maxLines: 1, overflow: TextOverflow.ellipsis, style: betont),
          Text(b.kategorie, maxLines: 1, overflow: TextOverflow.ellipsis, style: sekundaer),
          StatusChip(typ: chiptyp, text: b.typ),
          betrag,
        ];
      },
    );
  }
}
