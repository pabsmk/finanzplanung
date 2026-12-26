import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/konten/kontensumme.dart';
import '../design/tokens.dart';
import '../haushaltsbuch/haushaltsbuch_anbieter.dart' show buchungenProvider;
import '../haushaltsbuch/konten_anbieter.dart' show kontenProvider, kontoabgleicheProvider;
import '../widgets/aufzaehlung.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularpruefung.dart';
import '../widgets/formularzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import 'jahresplan_anbieter.dart';
import 'posten_bezahlt_dialog.dart';
import 'prognose_anbieter.dart';

/// Dialog zum Anlegen und Bearbeiten eines einmaligen Postens (Figma: „Dialog ·
/// Einmaliger Posten“). Unten lässt er sich auch abhaken: „Bezahlt am“ und,
/// wenn es anders kam, der tatsächliche Betrag. Gibt es den Posten beim
/// Speichern nicht mehr, bleibt er offen und sagt es.
class AbrechnungDialog extends ConsumerStatefulWidget {
  const AbrechnungDialog({super.key, this.bisher});

  /// Der zu bearbeitende Posten; `null` legt einen neuen an.
  final AbrechnungZeile? bisher;

  @override
  ConsumerState<AbrechnungDialog> createState() => _AbrechnungDialogState();
}

class _AbrechnungDialogState extends ConsumerState<AbrechnungDialog> {
  final _formular = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.bisher?.name);
  late final _betrag = TextEditingController(
    text: widget.bisher == null ? '' : zahlText(widget.bisher!.betrag.abs()),
  );
  late final _faelligAm = TextEditingController(
    text: widget.bisher?.faelligAm == null ? '' : datumText(widget.bisher!.faelligAm!),
  );
  late final _quelle = TextEditingController(text: widget.bisher?.quelle);
  late final _bezahltAm = DatumController(
    art: Datumsart.vergangen,
    text: widget.bisher?.bezahltAm == null ? '' : datumText(widget.bisher!.bezahltAm!),
  );
  late final _ist = TextEditingController(text: istFeldtext(widget.bisher));

  /// Gespeichert wird ein Betrag mit Vorzeichen; im Dialog wählt man die Art.
  /// Sie gilt für den geplanten und den tatsächlichen Betrag zugleich.
  late bool _guthaben = (widget.bisher?.betrag ?? -1) > 0;
  late bool _beruecksichtigen = widget.bisher?.beruecksichtigen ?? true;
  bool _speichert = false;
  final _fehlerstelle = GlobalKey();
  String? _fehler;

  @override
  void initState() {
    super.initState();
    // Der Hinweis „Zählt im Plan …“ hängt an beiden Tagen.
    _bezahltAm.addListener(_neuZeichnen);
    _faelligAm.addListener(_neuZeichnen);
  }

  @override
  void dispose() {
    _bezahltAm.removeListener(_neuZeichnen);
    _faelligAm.removeListener(_neuZeichnen);
    for (final c in [_name, _betrag, _faelligAm, _quelle, _bezahltAm, _ist]) {
      c.dispose();
    }
    super.dispose();
  }

  void _neuZeichnen() => setState(() {});

  Future<void> _speichern() async {
    if (_fehler != null) setState(() => _fehler = null);
    if (!formularGueltig(_formular)) return;
    final bezahltAm = _bezahltAm.datum(ref);
    // Ohne „Bezahlt am“ ist nach der Prüfung auch der Betrag leer: Der Haken
    // fällt weg. Ginge dabei ein abweichender Betrag verloren, wird gefragt;
    // „Abbrechen“ lässt den Dialog offen und speichert nichts.
    final bisher = widget.bisher;
    if (bezahltAm == null &&
        bisher != null &&
        bisher.bezahltAm != null &&
        !await postenHakenZuruecknehmenBestaetigt(context, bisher)) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    final betrag = zahlAusText(_betrag.text)!;
    try {
      await ref.read(abrechnungenRepositoryProvider).speichern(
            AbrechnungenCompanion(
              name: Value(_name.text.trim()),
              faelligAm: Value(datumAusFeld(ref, _faelligAm.text)),
              betrag: Value(_guthaben ? betrag : -betrag),
              quelle: Value(_quelle.text.trim()),
              beruecksichtigen: Value(_beruecksichtigen),
              // Beide immer ausdrücklich: Ein leeres Feld heißt „nicht
              // abgehakt“ bzw. „wie geplant“.
              bezahltAm: Value(bezahltAm),
              istBetrag:
                  Value(bezahltAm == null ? null : istAusFeld(_ist.text, guthaben: _guthaben)),
            ),
            id: bisher?.id,
          );
    } catch (fehler) {
      // Der Dialog bleibt offen, damit nichts still verloren geht. Mit einem
      // StateError meldet das Repository einen Posten, der inzwischen gelöscht ist.
      if (mounted) {
        setState(() {
          _speichert = false;
          _fehler = fehler is StateError
              ? postenGibtEsNicht
              : 'Der einmalige Posten ließ sich nicht speichern. (${fehlerKurz(fehler)})';
        });
        postenfehlerInsBild(_fehlerstelle);
      }
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    final abrechnung = widget.bisher!;
    final bestaetigt = await loeschenBestaetigen(
      context,
      'Einmaligen Posten löschen?',
      '„${abrechnung.name}“ wird gelöscht und zählt dann nicht mehr im Plan. '
          'Soll er nur vorübergehend nicht zählen, stelle „Im Plan berücksichtigen“ auf Nein.',
    );
    if (!bestaetigt || !mounted) return;
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    try {
      await ref.read(abrechnungenRepositoryProvider).loeschen(abrechnung.id);
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = 'Der einmalige Posten ließ sich nicht löschen. (${fehlerKurz(fehler)})';
      });
      postenfehlerInsBild(_fehlerstelle);
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    const pfeil = Icon(Icons.keyboard_arrow_down, size: 20);
    final stichtag = ref.watch(stichtagProvider);

    return Dialograhmen(
      titel: widget.bisher == null ? 'Neuer einmaliger Posten' : 'Einmaligen Posten bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: widget.bisher == null || _speichert ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          TextFormField(
            controller: _name,
            autofocus: widget.bisher == null,
            decoration: const InputDecoration(labelText: 'Bezeichnung'),
            validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
          ),
        ]),
        // Art und Betrag im Verhältnis 3 : 2, damit „Ausgabe / Nachzahlung“
        // ganz zu lesen ist; Abstände wie in einer Formularzeile.
        Padding(
          padding: const EdgeInsets.only(bottom: Mass.abstand20),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: DropdownButtonFormField<bool>(
                  isExpanded: true,
                  icon: pfeil,
                  initialValue: _guthaben,
                  decoration: const InputDecoration(labelText: 'Art'),
                  items: const [
                    DropdownMenuItem(
                      value: false,
                      child: Text('Ausgabe / Nachzahlung', overflow: TextOverflow.ellipsis),
                    ),
                    DropdownMenuItem(
                      value: true,
                      child: Text('Einnahme / Guthaben', overflow: TextOverflow.ellipsis),
                    ),
                  ],
                  // Die Hilfszeile unter „Tatsächlicher Betrag“ folgt der Art.
                  onChanged: (g) => setState(() => _guthaben = g ?? false),
                ),
              ),
              const SizedBox(width: Mass.abstand16),
              Expanded(
                flex: 2,
                child: TextFormField(
                  controller: _betrag,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  // Die schmale Spalte bricht die Fehlermeldung lieber um, als
                  // sie abzuschneiden.
                  decoration: const InputDecoration(
                    labelText: 'Geplanter Betrag',
                    suffixText: '€',
                    errorMaxLines: 3,
                  ),
                  validator: (t) {
                    if (zahlZuGross(t)) return zahlZuGrossText;
                    final betrag = zahlAusText(t ?? '');
                    if (betrag == null) return 'Betrag angeben, z. B. 180,00';
                    return betrag <= 0 ? 'Betrag muss größer als 0 sein' : null;
                  },
                ),
              ),
            ],
          ),
        ),
        Formularzeile(felder: [
          DatumFeld(
            controller: _faelligAm,
            bezeichnung: 'Fällig am',
            kalenderStart: stichtag,
            pflicht: true,
          ),
          DropdownButtonFormField<bool>(
            isExpanded: true,
            icon: pfeil,
            initialValue: _beruecksichtigen,
            decoration: const InputDecoration(labelText: 'Im Plan berücksichtigen'),
            items: const [
              DropdownMenuItem(value: true, child: Text('Ja', overflow: TextOverflow.ellipsis)),
              DropdownMenuItem(value: false, child: Text('Nein', overflow: TextOverflow.ellipsis)),
            ],
            // Der Hinweis „Zählt im Plan …“ gilt nur mit „Ja“.
            onChanged: (b) => setState(() => _beruecksichtigen = b ?? true),
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _quelle,
            decoration: const InputDecoration(labelText: 'Quelle'),
          ),
        ]),
        Formularzeile(felder: [
          DatumFeld(
            controller: _bezahltAm,
            bezeichnung: 'Bezahlt am',
            kalenderStart: stichtag,
            pruefen: bezahltAmPruefen(stichtag),
            leerPruefen: () =>
                _ist.text.trim().isEmpty ? null : 'Zum tatsächlichen Betrag gehört ein Datum',
            hilfe: planjahrHinweis(
                  faelligAm: datumAusFeld(ref, _faelligAm.text),
                  bezahltAm: _bezahltAm.datum(ref),
                  beruecksichtigen: _beruecksichtigen,
                ) ??
                'Bei einem Guthaben: Tag der Gutschrift',
            hilfeZeilen: 3,
          ),
          TextFormField(
            controller: _ist,
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            decoration: InputDecoration(
              labelText: 'Tatsächlicher Betrag',
              suffixText: '€',
              helperText: istHilfe(guthaben: _guthaben),
              // Bei großer Schrift reichen zwei Zeilen nicht bis „mit Minus“.
              helperMaxLines: 3,
              errorMaxLines: 3,
            ),
            validator: istPruefen,
          ),
        ]),
        if (_fehler case final fehler?)
          Padding(
            key: _fehlerstelle,
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Text(
              fehler,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: AppFarben.statusKritisch),
            ),
          ),
      ],
    );
  }
}

/// Woher die Summe der Konten zum Jahresbeginn stammt, für die Klammer hinter
/// dem Betrag: „laut Bank“, wenn jedes Konto einen Stand laut Bank hat, sonst
/// die Konten, die nur rechnerisch darin stehen, z. B. „Visa und Giro
/// rechnerisch“.
String summenherkunft(SummeZumAnfangssaldo summe) => summe.lautBank
    ? 'laut Bank'
    : '${aufzaehlung([for (final k in summe.rechnerischeKonten) k.name])} rechnerisch';

/// Der Satz zu einem Konto, das erst nach dem Jahresbeginn beginnt und darum
/// in der Summe zum Jahresbeginn fehlt.
String beginntErstText(SpaeteresKonto konto) =>
    '${konto.name} beginnt erst am ${datumText(konto.am)} und ist nicht enthalten.';

/// Ob eine Quelle der Summe der Konten (Konten, Abgleiche, Buchungen,
/// Zahlungen) gerade lädt, neu lädt oder einen Fehler hat. Die Anbieter
/// darüber rechnen beim Neuladen mit dem alten Wert weiter; eine Summe, die
/// in ein Feld kommen soll, gilt erst wieder, wenn alle Quellen ihren neuen
/// Wert haben.
bool kontenLadenNeu(WidgetRef ref) => <AsyncValue<Object?>>[
      ref.watch(kontenProvider),
      ref.watch(kontoabgleicheProvider),
      ref.watch(buchungenProvider),
      ref.watch(alleZahlungenProvider),
    ].any((q) => q.isLoading || q.hasError);

/// Dialog zum Ändern des Anfangssaldos (Figma: „Dialog · Anfangssaldo“).
///
/// Zählen am 31.12. des Vorjahres Konten mit Anfangsstand, erklärt er den
/// Anfangssaldo als Summe dieser Konten (bei genau einem als dessen Stand) und
/// bietet die Summe zum Übernehmen an, sobald sie feststeht. „Übernehmen“
/// füllt nur das Feld; gespeichert wird erst mit „Speichern“. Ohne solche
/// Konten bleibt der Dialog, wie er war.
class AnfangssaldoDialog extends ConsumerStatefulWidget {
  const AnfangssaldoDialog({
    super.key,
    required this.planjahr,
    required this.bisher,
    this.vorbelegung,
  });

  final int planjahr;
  final double bisher;

  /// Was das Feld beim Öffnen zeigt, wenn nicht [bisher] – etwa die Summe der
  /// Konten, die jemand übernehmen will. Gespeichert ist damit noch nichts.
  final double? vorbelegung;

  @override
  ConsumerState<AnfangssaldoDialog> createState() => _AnfangssaldoDialogState();
}

class _AnfangssaldoDialogState extends ConsumerState<AnfangssaldoDialog> {
  final _formular = GlobalKey<FormState>();
  late final _saldo = TextEditingController(text: zahlText(widget.vorbelegung ?? widget.bisher));
  bool _speichert = false;

  @override
  void dispose() {
    _saldo.dispose();
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref
        .read(datenbankProvider)
        .setzeEinstellung(Einstellung.anfangssaldo, zahlAusText(_saldo.text)!.toString());
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final jahresbeginn = '01.01.${widget.planjahr}';
    // Bevor die Konten zum ersten Mal geladen sind oder wenn sie nicht lesbar
    // sind, gilt der Text ohne Konten. Beim Neuladen bleibt der alte Text
    // stehen – er zeigt nur an.
    final konten = ref.watch(kontensummeAmProvider(DateTime.utc(widget.planjahr - 1, 12, 31)));
    final summe = konten.hasError ? null : konten.value;
    final vergleich = ref.watch(anfangssaldoVergleichProvider);
    // Der Vergleich gilt dem Planjahr; nur zu ihm passt seine Summe. Die Summe
    // zum Übernehmen steht nur, solange keine ihrer Quellen neu lädt – sonst
    // käme ein veralteter Betrag ins Feld.
    final angebot = ref.watch(planjahrProvider) == widget.planjahr &&
            !kontenLadenNeu(ref) &&
            !vergleich.isLoading &&
            !vergleich.hasError
        ? switch (vergleich.value) {
            final SummeZumAnfangssaldo s => s,
            _ => null,
          }
        : null;

    // Genannt werden die Konten, die zum Jahresbeginn zählen. Zählt keines –
    // auch wenn ein Konto erst im Jahr beginnt –, steckt keines in der Summe:
    // Dann gilt der Text ohne Konten, und die später beginnenden nennt der
    // Satz dahinter.
    final gezaehlt = [for (final k in summe?.zaehlt ?? const <GezaehltesKonto>[]) k.name];
    final erklaerung = [
      switch (gezaehlt) {
        [] => 'Kontostand des Girokontos am $jahresbeginn. Von ihm aus rechnet der '
            'Jahresplan den Kontostand jedes Monats.',
        [final name] => 'Stand von $name am $jahresbeginn.',
        _ => 'Summe deiner geführten Konten am $jahresbeginn (${gezaehlt.join(', ')}), die '
            'Kreditkarte als Minus. Konten, die du nur im Vermögen führst, gehören nicht dazu. '
            'Von ihr aus rechnet der Jahresplan den Kontostand jedes Monats.',
      },
      for (final k in summe?.beginntSpaeter ?? const <SpaeteresKonto>[]) beginntErstText(k),
    ].join(' ');

    return Dialograhmen(
      titel: 'Anfangssaldo',
      formular: _formular,
      breite: 400,
      onSpeichern: _speichert ? null : _speichern,
      kinder: [
        Dialoghinweis(erklaerung),
        if (angebot != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Hinweisband(
              typ: StatusTyp.info,
              text: 'Summe deiner Konten am $jahresbeginn: ${euro(angebot.summe)} '
                  '(${summenherkunft(angebot)})',
              aktion: 'Übernehmen',
              onAktion: () => _saldo.text = zahlText(angebot.summe),
            ),
          ),
        Formularzeile(felder: [
          TextFormField(
            controller: _saldo,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            decoration: const InputDecoration(labelText: 'Anfangssaldo', suffixText: '€'),
            // Ein überzogenes Konto ist möglich, deshalb sind negative Werte erlaubt.
            validator: (t) =>
                zahlAusText(t ?? '') == null ? 'Betrag angeben, z. B. 2.500,00' : null,
          ),
        ]),
      ],
    );
  }
}
