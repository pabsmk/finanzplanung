import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/konten/kontensumme.dart';
import '../design/tokens.dart';
import '../einstellungen/einstellung_dialoge.dart' show aufzaehlung;
import '../haushaltsbuch/haushaltsbuch_anbieter.dart' show buchungenProvider;
import '../haushaltsbuch/konten_anbieter.dart' show kontenProvider, kontoabgleicheProvider;
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import 'jahresplan_anbieter.dart';
import 'prognose_anbieter.dart';

/// Dialog zum Anlegen und Bearbeiten einer einmaligen Abrechnung
/// (Figma: „Dialog · Abrechnung bearbeiten“).
class AbrechnungDialog extends ConsumerStatefulWidget {
  const AbrechnungDialog({super.key, this.bisher});

  /// Die zu bearbeitende Abrechnung; `null` legt eine neue an.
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

  /// Gespeichert wird ein Betrag mit Vorzeichen; im Dialog wählt man die Art.
  late bool _guthaben = (widget.bisher?.betrag ?? -1) > 0;
  late bool _beruecksichtigen = widget.bisher?.beruecksichtigen ?? true;
  bool _speichert = false;

  @override
  void dispose() {
    for (final c in [_name, _betrag, _faelligAm, _quelle]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    final betrag = zahlAusText(_betrag.text)!;
    await ref.read(abrechnungenRepositoryProvider).speichern(
          AbrechnungenCompanion(
            name: Value(_name.text.trim()),
            faelligAm: Value(datumAusFeld(ref, _faelligAm.text)),
            betrag: Value(_guthaben ? betrag : -betrag),
            quelle: Value(_quelle.text.trim()),
            beruecksichtigen: Value(_beruecksichtigen),
          ),
          id: widget.bisher?.id,
        );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    final abrechnung = widget.bisher!;
    final bestaetigt = await loeschenBestaetigen(
      context,
      'Abrechnung löschen?',
      '„${abrechnung.name}“ wird gelöscht und zählt dann nicht mehr im Plan. '
          'Soll sie nur vorübergehend nicht zählen, stelle „Im Plan berücksichtigen“ auf Nein.',
    );
    if (!bestaetigt) return;
    await ref.read(abrechnungenRepositoryProvider).loeschen(abrechnung.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    const pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

    return Dialograhmen(
      titel: widget.bisher == null ? 'Neue Abrechnung' : 'Abrechnung bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: widget.bisher == null || _speichert ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          TextFormField(
            controller: _name,
            autofocus: widget.bisher == null,
            decoration: const InputDecoration(labelText: 'Abrechnung'),
            validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
          ),
        ]),
        Formularzeile(felder: [
          DropdownButtonFormField<bool>(
            isExpanded: true,
            icon: pfeil,
            initialValue: _guthaben,
            decoration: const InputDecoration(labelText: 'Art'),
            items: const [
              DropdownMenuItem(
                value: false,
                child: Text('Nachzahlung', overflow: TextOverflow.ellipsis),
              ),
              DropdownMenuItem(
                value: true,
                child: Text('Guthaben', overflow: TextOverflow.ellipsis),
              ),
            ],
            onChanged: (g) => _guthaben = g ?? false,
          ),
          TextFormField(
            controller: _betrag,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Betrag', suffixText: '€'),
            validator: (t) {
              final betrag = zahlAusText(t ?? '');
              if (betrag == null) return 'Betrag angeben, z. B. 180,00';
              return betrag <= 0 ? 'Betrag muss größer als 0 sein' : null;
            },
          ),
        ]),
        Formularzeile(felder: [
          DatumFeld(
            controller: _faelligAm,
            bezeichnung: 'Fällig am',
            kalenderStart: ref.watch(stichtagProvider),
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
            onChanged: (b) => _beruecksichtigen = b ?? true,
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _quelle,
            decoration: const InputDecoration(labelText: 'Quelle'),
          ),
        ]),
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
