import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/steuer/abgabe.dart'
    show hinweisEinspruchsfrist, hinweisZahlungTrotzEinspruch, hinweisZahlungstag;
import '../../domain/termine/termine.dart';
import '../../domain/vertraege/vertragsfristen.dart';
import '../design/tokens.dart';
import '../vertraege/vertraege_anbieter.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/rueckfrage.dart';
import 'termine_anbieter.dart';

/// Letzter Tag, bis zu dem sich der Vertrag [v] verlängert, wenn seine
/// Kündigungsfrist als geprüft gilt – dasselbe Ende, das die Vertragsansicht
/// danach als „Verlängert bis“ zeigt.
DateTime _verlaengertBis(VertragMitStand v) =>
    verlaengerungsende(v.fristen.naechstesKuendbaresEnde!, v.vertrag.verlaengerungMonate);

/// Text der Meldung, nachdem [termin] abgehakt ist; mit [laeuftWeiter] die
/// Meldung zu einer Kündigungsfrist, die mit „Läuft weiter“ abgehakt wurde.
String erledigtMeldung(Termin termin, {VertragMitStand? laeuftWeiter}) => laeuftWeiter == null
    ? '„${termin.eintrag.bezeichnung}“ ist erledigt.'
    : '„${termin.eintrag.bezeichnung}“: Der Vertrag läuft weiter bis '
        '${datumText(_verlaengertBis(laeuftWeiter))}.';

/// Ob beim Zurücknehmen des Hakens [e] etwas verloren ginge, das sich nicht
/// mit einem neuen Haken wieder setzen ließe – nur dann wird vorher gefragt.
bool hakenMitNotiz(ErledigterTerminZeile e) => e.notiz.trim().isNotEmpty;

/// Rückfrage „Haken zurücknehmen?“ vor dem Zurücknehmen des Hakens [e];
/// ohne Notiz gleich ja.
Future<bool> hakenZuruecknehmenBestaetigt(BuildContext context, ErledigterTerminZeile e) async {
  if (!hakenMitNotiz(e)) return true;
  return rueckfrage(
    context,
    titel: 'Haken zurücknehmen?',
    text: '„${e.bezeichnung}“ gilt danach wieder als offen. Datum und Notiz des Hakens '
        'gehen verloren.',
    bestaetigen: 'Zurücknehmen',
    gefuellt: true,
  );
}

/// Dialog „Termin erledigt“: hakt [termin] mit Datum und Notiz ab und
/// schließt mit der Nummer des Eintrags; `null` nach „Abbrechen“.
///
/// Mit [laeuftWeiter] wird daraus „Frist geprüft – läuft weiter“ für die
/// Kündigungsfrist dieses Vertrags. Eine Kündigungsfrist setzt immer auch
/// „Frist geprüft“ am Vertrag, mit und ohne Verlängerung.
class ErledigtDialog extends ConsumerStatefulWidget {
  const ErledigtDialog({super.key, required this.termin, this.laeuftWeiter});

  final Termin termin;
  final VertragMitStand? laeuftWeiter;

  @override
  ConsumerState<ErledigtDialog> createState() => _ErledigtDialogState();
}

class _ErledigtDialogState extends ConsumerState<ErledigtDialog> {
  final _formular = GlobalKey<FormState>();
  late final _datum = _datumfeld(datumText(ref.read(stichtagProvider)));
  final _notiz = TextEditingController();
  String? _fehler;

  @override
  void initState() {
    super.initState();
    _fokusAufsDatum(this);
  }

  @override
  void dispose() {
    _datum.dispose();
    _notiz.dispose();
    super.dispose();
  }

  Termineintrag get _eintrag => widget.termin.eintrag;

  /// Erklärung unter dem Hinweis; `null`, wenn es nichts zu erklären gibt.
  String? get _zusatz {
    if (widget.laeuftWeiter case final v?) {
      final bis = datumText(_verlaengertBis(v));
      return 'Der Vertrag verlängert sich bis $bis. '
          'Am Vertrag steht danach „Verlängert bis $bis“.';
    }
    return switch (_eintrag.art) {
      Terminart.bescheidPruefen => hinweisEinspruchsfrist,
      Terminart.steuernachzahlung => '$hinweisZahlungstag $hinweisZahlungTrotzEinspruch',
      Terminart.kuendigungsfrist => 'Am Vertrag steht danach „Frist geprüft“. Ist der Vertrag '
          'gekündigt, trag stattdessen „Endet am“ ein.',
      Terminart.weiterantrag || Terminart.abrechnungszugang => _eintrag.hinweis,
      _ => null,
    };
  }

  Future<void> _abhaken() async {
    if (!_formular.currentState!.validate()) return;
    final erledigtAm = _datum.datum(ref)!;
    final notiz = _notiz.text.trim();
    final repo = ref.read(erledigteTermineRepositoryProvider);
    setState(() => _fehler = null);
    final int id;
    try {
      if (_eintrag.art == Terminart.kuendigungsfrist) {
        id = await repo.fristGeprueftAbhaken(
          vertragId: int.parse(_eintrag.kennung ?? ''),
          kuendbaresEnde:
              widget.laeuftWeiter?.fristen.naechstesKuendbaresEnde ?? anlassTag(_eintrag.anlass!)!,
          erledigtAm: erledigtAm,
          notiz: notiz,
          bezeichnung: _eintrag.bezeichnung,
        );
      } else {
        id = await repo.abhaken(
          schluessel: _eintrag.schluessel!,
          erledigtAm: erledigtAm,
          notiz: notiz,
          bezeichnung: _eintrag.bezeichnung,
          bereich: _eintrag.bereich,
        );
      }
    } catch (fehler) {
      if (!mounted) return;
      setState(() => _fehler = 'Der Haken ließ sich nicht speichern. (${fehlerKurz(fehler)})');
      return;
    }
    if (mounted) schliesseDialog(context, id);
  }

  @override
  Widget build(BuildContext context) {
    final weiter = widget.laeuftWeiter != null;
    return Dialograhmen(
      titel: weiter ? 'Frist geprüft – läuft weiter' : 'Termin erledigt',
      formular: _formular,
      speichernText: weiter ? 'Läuft weiter' : 'Abhaken',
      onSpeichern: _abhaken,
      kinder: [
        Dialoghinweis(
          '„${_eintrag.bezeichnung}“ am ${datumText(widget.termin.datum)}',
        ),
        if (_zusatz case final zusatz?) Dialoghinweis(zusatz),
        if (_eintrag.nachDemHaken case final danach?) Dialoghinweis(danach),
        ..._hakenfelder(context, ref, datum: _datum, notiz: _notiz, fehler: _fehler),
      ],
    );
  }
}

/// Dialog „Erledigten Termin bearbeiten“ zu einem Eintrag des Verlaufs:
/// schließt mit `true` nach „Speichern“, mit `false`, wenn der Haken
/// zurückgenommen ist, sonst mit `null`.
class ErledigtBearbeitenDialog extends ConsumerStatefulWidget {
  const ErledigtBearbeitenDialog({super.key, required this.eintrag});

  final ErledigterTerminZeile eintrag;

  @override
  ConsumerState<ErledigtBearbeitenDialog> createState() => _ErledigtBearbeitenDialogState();
}

class _ErledigtBearbeitenDialogState extends ConsumerState<ErledigtBearbeitenDialog> {
  final _formular = GlobalKey<FormState>();
  late final _datum = _datumfeld(datumText(widget.eintrag.erledigtAm));
  late final _notiz = TextEditingController(text: widget.eintrag.notiz);
  String? _fehler;

  @override
  void initState() {
    super.initState();
    _fokusAufsDatum(this);
  }

  @override
  void dispose() {
    _datum.dispose();
    _notiz.dispose();
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _fehler = null);
    try {
      await ref.read(erledigteTermineRepositoryProvider).aendern(
            widget.eintrag.id,
            erledigtAm: _datum.datum(ref)!,
            notiz: _notiz.text.trim(),
          );
    } catch (fehler) {
      if (!mounted) return;
      setState(() => _fehler = 'Der Haken ließ sich nicht speichern. (${fehlerKurz(fehler)})');
      return;
    }
    if (mounted) schliesseDialog(context, true);
  }

  Future<void> _zuruecknehmen() async {
    final e = widget.eintrag;
    if (!await hakenZuruecknehmenBestaetigt(context, e) || !mounted) return;
    setState(() => _fehler = null);
    try {
      await ref.read(erledigteTermineRepositoryProvider).zuruecknehmen(e.id);
    } catch (fehler) {
      if (!mounted) return;
      setState(() => _fehler = 'Der Haken ließ sich nicht zurücknehmen. (${fehlerKurz(fehler)})');
      return;
    }
    if (mounted) schliesseDialog(context, false);
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.eintrag;
    return Dialograhmen(
      titel: 'Erledigten Termin bearbeiten',
      formular: _formular,
      onSpeichern: _speichern,
      nebenaktionText: 'Zurücknehmen',
      onNebenaktion: _zuruecknehmen,
      kinder: [
        Dialoghinweis('„${e.bezeichnung}“ · ${e.bereich}'),
        ..._hakenfelder(context, ref, datum: _datum, notiz: _notiz, fehler: _fehler),
      ],
    );
  }
}

DatumController _datumfeld(String text) =>
    // Abgehakt wird, was schon geschehen ist: „5.12.“ im Januar ist der
    // vergangene Dezember.
    DatumController(art: Datumsart.vergangen, text: text)
      ..selection = TextSelection(baseOffset: 0, extentOffset: text.length);

/// Setzt die Schreibmarke nach dem ersten Bild in das erste Feld des Dialogs,
/// „Erledigt am“; dessen Text ist dann markiert und lässt sich gleich
/// überschreiben.
void _fokusAufsDatum(State<StatefulWidget> dialog) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (dialog.mounted) FocusScope.of(dialog.context).nextFocus();
  });
}

/// „Erledigt am“ und „Notiz“ beider Dialoge, darunter ein Fehler beim
/// Speichern.
List<Widget> _hakenfelder(
  BuildContext context,
  WidgetRef ref, {
  required DatumController datum,
  required TextEditingController notiz,
  required String? fehler,
}) {
  final stichtag = ref.watch(stichtagProvider);
  return [
    Formularzeile(felder: [
      DatumFeld(
        controller: datum,
        bezeichnung: 'Erledigt am',
        kalenderStart: stichtag,
        pflicht: true,
        pruefen: (tag) =>
            nurDatum(tag).isAfter(nurDatum(stichtag)) ? 'Das Datum liegt in der Zukunft' : null,
      ),
    ]),
    Formularzeile(felder: [
      TextFormField(
        controller: notiz,
        decoration: const InputDecoration(labelText: 'Notiz'),
      ),
    ]),
    if (fehler != null)
      Padding(
        padding: const EdgeInsets.only(bottom: Mass.abstand20),
        child: Text(
          fehler,
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: AppFarben.statusKritisch),
        ),
      ),
  ];
}
