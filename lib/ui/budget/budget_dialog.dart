import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/verlauf/verlauf.dart';
import '../design/tokens.dart';
import '../jahresabschluss/jahresabschluss_anbieter.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/verlaufskarte.dart';
import '../widgets/verlaufsstand_dialog.dart';
import '../widgets/verlaufstexte.dart';
import 'budget_anbieter.dart';

/// Dialog „Budget für …“: Ausgangswert und Budgetverlauf einer
/// Kategorie. Aufruf über `showDialog<void>`.
class BudgetDialog extends ConsumerStatefulWidget {
  const BudgetDialog({super.key, required this.kategorie, required this.monat, required this.plan});

  /// Name der Kategorie wie in der Tabelle (auch „Kreditraten“).
  final String kategorie;

  /// Erster Tag des Monats, auf den sich der Dialog bezieht: der angezeigte
  /// Monat der Monatsansicht, aus der Ansicht „Ganzes Jahr“ der Stichtagsmonat.
  final DateTime monat;

  /// Plan der Kategorie in [monat] (`Budgetzeile.plan`).
  final double plan;

  @override
  ConsumerState<BudgetDialog> createState() => _BudgetDialogState();
}

class _BudgetDialogState extends ConsumerState<BudgetDialog> {
  final _formular = GlobalKey<FormState>();
  final _feld = TextEditingController();
  final _feldFokus = FocusNode();

  /// Das Feld wurde einmal aus dem gespeicherten Ausgangswert gefüllt. Spätere
  /// Werte des Anbieters lassen es stehen – auch nach dem Speichern einer
  /// Budgetänderung über die Karte.
  bool _gefuellt = false;
  bool _speichert = false;

  /// Warum das Speichern nicht geklappt hat; steht rot über den Knöpfen, bis
  /// ein neuer Versuch die Feldprüfung besteht.
  String? _fehler;

  /// Das Feld weicht vom gespeicherten Ausgangswert ab. Der Budgetverlauf
  /// rechnet mit den gespeicherten Werten – solange das Feld anderes zeigt,
  /// lassen sich keine Budgetänderungen anlegen oder ändern.
  bool _ungespeichert = false;

  @override
  void initState() {
    super.initState();
    // Normalerweise liegt der Verlauf schon vor, weil die Seite dahinter erst
    // nach dem Laden eine Tabelle zeigt; sonst füllt der erste Wert das Feld.
    // Nie in build: Der Listener am Feld riefe dort setState.
    final verlaeufe = ref.read(budgetverlaeufeProvider).value;
    if (verlaeufe != null) {
      _fuellen(verlaeufe);
    } else {
      ref.listenManual(budgetverlaeufeProvider, (_, neu) {
        final verlaeufe = neu.value;
        if (_gefuellt || verlaeufe == null) return;
        setState(() => _fuellen(verlaeufe));
      });
    }
    _feld.addListener(_pruefeAenderungen);
  }

  @override
  void dispose() {
    _feld.dispose();
    _feldFokus.dispose();
    super.dispose();
  }

  /// Der gespeicherte Verlauf der Kategorie; ohne Zeile und ohne
  /// Budgetänderung ein Budget von 0.
  Verlauf<double> _verlauf(Map<String, Verlauf<double>> verlaeufe) =>
      verlaeufe[widget.kategorie] ?? Verlauf<double>(ausgangswert: 0);

  void _fuellen(Map<String, Verlauf<double>> verlaeufe) {
    _feld.text = zahlText(_verlauf(verlaeufe).ausgangswert);
    _gefuellt = true;
  }

  /// Ein leeres oder unlesbares Feld gilt als ungespeichert.
  bool _weichtAb(double ausgangswert) =>
      zahlAusText(_feld.text) != zahlAusText(zahlText(ausgangswert));

  void _pruefeAenderungen() {
    if (!_gefuellt || !mounted) return;
    final verlaeufe = ref.read(budgetverlaeufeProvider).value;
    if (verlaeufe == null) return;
    final ungespeichert = _weichtAb(_verlauf(verlaeufe).ausgangswert);
    if (ungespeichert != _ungespeichert) setState(() => _ungespeichert = ungespeichert);
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    try {
      await ref.read(budgetRepositoryProvider).setze(widget.kategorie, zahlAusText(_feld.text)!);
    } catch (fehler) {
      // Der Dialog bleibt offen, nennt den Fehler und gibt die Knöpfe frei.
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = 'Das Budget konnte nicht gespeichert werden. (${fehlerKurz(fehler)})';
      });
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// Öffnet den Dialog für eine Budgetänderung: ohne [stand] zum Anlegen,
  /// sonst zum Ändern oder Löschen dieses Stands. Kam der Nutzer über die
  /// Nebenaktion, schließt danach auch dieser Dialog.
  Future<void> _standOeffnen(
    Verlauf<double> verlauf, {
    Stand<double>? stand,
    bool nebenaktion = false,
  }) async {
    if (_speichert) return;
    final repo = ref.read(budgetRepositoryProvider);
    final kategorie = widget.kategorie;
    // Ein späterer Monat gibt das Datum vor. Im Januar gilt der Erste des
    // Jahres, solange die Kategorie für dieses Jahr noch keinen Stand hat –
    // sonst der Erste nach dem Stichtag.
    final stichtag = ref.read(stichtagProvider);
    final vorgabeAb = widget.monat.isAfter(monatsanfang(stichtag))
        ? widget.monat
        : stichtag.month == 1 && !verlauf.staende.any((s) => s.gueltigAb.year == stichtag.year)
            ? DateTime.utc(stichtag.year)
            : null;
    final fertig = await showDialog<bool>(
      context: context,
      builder: (_) => VerlaufsstandDialog(
        zerlegung: verlauf.zerlege(),
        bisher: stand,
        vorgabeAb: vorgabeAb,
        wort: 'Budget',
        saechlich: true,
        nullText: 'kein Budget',
        hinweis: '„$kategorie“ bekommt ab dem Monat des Datums ein neues Monatsbudget. Die '
            'Monate davor zählen weiter mit dem bisherigen Budget. 0 bedeutet: ab diesem '
            'Monat kein Budget.',
        beispiel: '150,00',
        archivjahre: [
          for (final j in ref.read(archivjahreProvider).value ?? const <JahrZeile>[]) j.jahr,
        ],
        archivZusatz:
            'Budget und Ansicht „Ganzes Jahr“ zeigen das neue Budget trotzdem sofort.',
        archivZusatzLoeschen:
            'Budget und Ansicht „Ganzes Jahr“ zeigen die Änderung trotzdem sofort.',
        onSpeichern: (e) => repo.standSpeichern(
          kategorie,
          gueltigAb: e.gueltigAb,
          betrag: e.betrag,
          bisherAb: e.bisherAb,
        ),
        onLoeschen: stand == null ? null : () => repo.standLoeschen(kategorie, stand.gueltigAb),
      ),
    );
    if (!mounted) return;
    if (fertig == true && nebenaktion) Navigator.of(context).pop();
  }

  /// Der Ausgangswert ändert sich im Feld dieses Dialogs.
  void _feldMarkieren() {
    if (_speichert) return;
    _feldFokus.requestFocus();
    _feld.selection = TextSelection(baseOffset: 0, extentOffset: _feld.text.length);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final verlaeufe = ref.watch(budgetverlaeufeProvider).value;
    // Der Dialog für einen Stand soll die abgeschlossenen Jahre beim Öffnen
    // schon kennen.
    ref.watch(archivjahreProvider);

    // Auch bei einem Fehler nur der Ladekreis: Die Seite dahinter nennt ihn.
    if (verlaeufe == null) {
      return const Dialog(
        child: Padding(
          padding: EdgeInsets.all(Mass.abstand32),
          child: Center(heightFactor: 1, child: CircularProgressIndicator()),
        ),
      );
    }

    final verlauf = _verlauf(verlaeufe);
    final mitAenderungen = verlauf.staende.isNotEmpty;
    // Gerechnet wird mit dem aktuell gespeicherten Ausgangswert; der Listener
    // am Feld vergleicht danach mit diesem Stand.
    final ungespeichert = _ungespeichert = _gefuellt && _weichtAb(verlauf.ausgangswert);
    final nebensatz = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final erste = mitAenderungen ? verlauf.staende.first.gueltigAb : null;

    return Dialograhmen(
      titel: 'Budget für ${widget.kategorie}',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichern,
      // Mit Budgetänderungen trägt allein die Karte die Aktion.
      nebenaktionText: mitAenderungen ? null : aenderungAktion('Budget'),
      onNebenaktion:
          ungespeichert ? null : () => _standOeffnen(verlauf, nebenaktion: true),
      kinder: [
        Dialoghinweis(
          'Laut Plan fallen im ${monatLang(widget.monat)} ${euro(widget.plan)} an. '
          '0 bedeutet: kein Budget.',
        ),
        Formularzeile(felder: [
          TextFormField(
            controller: _feld,
            focusNode: _feldFokus,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: mitAenderungen ? 'Monatsbudget ab Beginn' : 'Monatsbudget',
              suffixText: '€',
            ),
            validator: (t) {
              final betrag = zahlAusText(t ?? '');
              if (betrag == null) return 'Monatsbudget angeben, z. B. 150,00';
              return betrag < 0 ? 'Monatsbudget darf nicht negativ sein' : null;
            },
          ),
          const SizedBox.shrink(),
        ]),
        Text(
          erste == null
              ? 'Gilt in jedem Monat, auch in vergangenen. Soll es sich erst ab einem Monat '
                  'ändern, nimm „${aenderungAktion('Budget')}“.'
              : 'Gilt bis ${monatText(edate(erste, -1))}; ab ${monatText(erste)} gelten die '
                  'Budgetänderungen im Budgetverlauf.',
          style: nebensatz,
        ),
        if (!mitAenderungen && ungespeichert) Text(erstSpeichernText, style: nebensatz),
        const SizedBox(height: Mass.abstand20),
        if (mitAenderungen) ...[
          Verlaufskarte(
            titel: 'Budgetverlauf',
            zerlegung: verlauf.zerlege(),
            aktionText: aenderungAktion('Budget'),
            spaltentitel: 'Budget',
            nullText: 'kein Budget',
            onNeu: () => _standOeffnen(verlauf),
            onStand: (stand) => _standOeffnen(verlauf, stand: stand),
            onAusgangswert: _feldMarkieren,
            gesperrt: ungespeichert,
          ),
          const SizedBox(height: Mass.abstand20),
        ],
        if (_fehler case final fehler?)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Text(fehler, style: text.bodySmall?.copyWith(color: AppFarben.statusKritisch)),
          ),
      ],
    );
  }
}
