import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/jahresplan/einmalige_posten.dart';
import '../../domain/termine/termine.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/rueckfrage.dart';
import 'jahresplan_anbieter.dart';

/// Was die Oberfläche sagt, wenn der Posten inzwischen gelöscht ist.
const postenGibtEsNicht = 'Den einmaligen Posten gibt es nicht mehr.';

/// Ob beim Zurücknehmen des Hakens an [a] ein tatsächlicher Betrag verloren
/// ginge, der vom Plan abweicht – nur dann wird vorher gefragt. Ein Haken
/// ohne Betrag oder mit dem geplanten lässt sich mit einem neuen Haken
/// wieder setzen. Dieselbe Grenze ([weichtVomPlanAb]) trennt in der Liste
/// „Betrag wie geplant“ von einer Abweichung.
bool postenHakenMitBetrag(AbrechnungZeile a) =>
    weichtVomPlanAb(betrag: a.betrag, istBetrag: a.istBetrag);

/// Rückfrage „Haken zurücknehmen?“ vor dem Zurücknehmen des Hakens an [a];
/// ohne abweichenden tatsächlichen Betrag gleich ja. Die Frage nennt überall
/// den Namen des Postens – auch dort, wo er sonst als Termin „Abrechnung: …“
/// dasteht.
Future<bool> postenHakenZuruecknehmenBestaetigt(BuildContext context, AbrechnungZeile a) async {
  if (!postenHakenMitBetrag(a)) return true;
  return rueckfrage(
    context,
    titel: 'Haken zurücknehmen?',
    text: '„${a.name}“ ist danach nicht mehr abgehakt. Datum und tatsächlicher Betrag '
        'gehen verloren.',
    bestaetigen: 'Zurücknehmen',
    gefuellt: true,
  );
}

/// Hilfszeile unter „Tatsächlicher Betrag“: Ein leeres Feld heißt „wie
/// geplant“, ein Minus die Gegenrichtung der Art.
String istHilfe({required bool guthaben}) => guthaben
    ? 'Leer: wie geplant. Musstest du zahlen: mit Minus'
    : 'Leer: wie geplant. Kam Geld zurück: mit Minus';

/// Prüfung des Felds „Tatsächlicher Betrag“: leer ist erlaubt, ebenso jeder
/// Betrag, den [istAusFeld] daraus macht – 0 und negative eingeschlossen –, wenn
/// er nicht zu groß ist.
String? istPruefen(String? text) {
  final t = (text ?? '').trim();
  if (t.isEmpty) return null;
  if (zahlZuGross(t)) return zahlZuGrossText;
  // Die Richtung der Art ändert nichts daran, ob ein Betrag entsteht.
  return istAusFeld(t, guthaben: false) == null ? 'Betrag angeben, z. B. 180,00' : null;
}

/// Der tatsächliche Betrag mit Vorzeichen aus dem Feld: `null`, wenn es leer
/// oder unlesbar ist, sonst die Eingabe in Richtung der Art ([guthaben]
/// positiv, eine Nachzahlung negativ). Eine Null hat nie ein Minus.
///
/// Der Betrag wird auf den Cent gerundet, vom selben Formatierer wie überall
/// in der App: So steht im Feld, in der Liste und im Verlauf derselbe Betrag,
/// und dieselbe Eingabe in „Geplanter Betrag“ und hier ist nie eine
/// Abweichung. Selbst gerundet, etwa über „mal 100“, würde aus 100,005 ein
/// Cent mehr, als der geplante Betrag zeigt. Eine Zahl, die in Cent über den
/// Wertebereich liefe, ist unlesbar.
double? istAusFeld(String text, {required bool guthaben}) {
  if (text.trim().isEmpty) return null;
  final zahl = zahlAusText(text);
  if (zahl == null || !(zahl * 100).isFinite) return null;
  final cent = zahlAusText(zahlText(zahl));
  if (cent == null) return null;
  return _ohneMinusNull(guthaben ? cent : -cent);
}

/// Was das Feld „Tatsächlicher Betrag“ zu [a] zeigt: leer ohne tatsächlichen
/// Betrag, sonst den Betrag in Richtung der Art – „-30,00“ heißt also die
/// Gegenrichtung. Eine Null erscheint ohne Minus.
String istFeldtext(AbrechnungZeile? a) {
  final ist = a?.istBetrag;
  if (a == null || ist == null) return '';
  return zahlText(_ohneMinusNull(a.betrag > 0 ? ist : -ist));
}

/// −0.0 wird zu 0.0: Das Feld zeigte sonst „-0,00“.
double _ohneMinusNull(double wert) => wert == 0 ? 0.0 : wert;

/// Prüfung von „Bezahlt am“: Ein Tag nach dem [stichtag] liegt in der
/// Zukunft; der Stichtag selbst ist erlaubt.
String? Function(DateTime) bezahltAmPruefen(DateTime stichtag) => (tag) =>
    nurDatum(tag).isAfter(nurDatum(stichtag)) ? 'Das Datum liegt in der Zukunft' : null;

/// Hinweis unter „Bezahlt am“, wenn die Zahlung in einem anderen Jahr liegt
/// als die Fälligkeit – der Posten zählt dann im Plan des Zahlungsjahrs. Kein
/// Fehler; `null`, wenn ein Tag fehlt, beide im selben Jahr liegen oder der
/// Posten im Plan nicht berücksichtigt wird und darum in keinem Jahr zählt.
String? planjahrHinweis({
  DateTime? faelligAm,
  DateTime? bezahltAm,
  bool beruecksichtigen = true,
}) {
  if (!beruecksichtigen) return null;
  if (faelligAm == null || bezahltAm == null || faelligAm.year == bezahltAm.year) return null;
  return 'Zählt im Plan ${bezahltAm.year} statt ${faelligAm.year}';
}

/// Der Text des Termins zu [a] in der Terminliste, „Abrechnung: …“ – aus
/// dem Termineintrag selbst, damit beide nie auseinanderlaufen.
String postenTerminText(AbrechnungZeile a) =>
    Termineintrag.abrechnung(name: a.name, beruecksichtigen: true, faelligAm: a.faelligAm)
        .bezeichnung;

/// Holt [stelle] nach dem nächsten Bild in den sichtbaren Teil des Dialogs.
/// Die Fehlerzeile steht unter den Feldern; bei großer Schrift läge sie nach
/// der Eingabetaste in einem oberen Feld sonst unter dem Rand, und es sähe
/// aus, als geschähe nichts.
void postenfehlerInsBild(GlobalKey stelle) =>
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ziel = stelle.currentContext;
      if (ziel == null) return;
      Scrollable.ensureVisible(
        ziel,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });

/// Zeigt [text] als Meldung; eine ältere Meldung macht Platz.
void _melden(ScaffoldMessengerState melder, String text, {SnackBarAction? aktion}) {
  melder
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      // Auch mit „Rückgängig“ verschwindet sie von selbst.
      persist: false,
      content: Text(text),
      action: aktion,
    ));
}

/// Öffnet den Dialog zum Abhaken bzw. Bearbeiten des Hakens an [posten].
/// Nach dem Abhaken meldet es „„[bezeichnung]“ ist erledigt.“ mit
/// „Rückgängig“, nach dem Zurücknehmen „… ist nicht mehr abgehakt.“; nach
/// dem Speichern eines bestehenden Hakens nichts.
///
/// Meldung und „Rückgängig“ brauchen die Seite nicht mehr: Sie wirken auch,
/// wenn inzwischen ein anderes Modul offen ist.
Future<void> zeigePostenBezahlt(
  BuildContext context,
  WidgetRef ref,
  AbrechnungZeile posten, {
  required String bezeichnung,
}) async {
  final repo = ref.read(abrechnungenRepositoryProvider);
  final melder = ScaffoldMessenger.of(context);
  final neu = posten.bezahltAm == null;
  final ergebnis = await showDialog<bool>(
    context: context,
    builder: (_) => PostenBezahltDialog(posten: posten),
  );
  if (ergebnis == false) {
    _melden(melder, '„$bezeichnung“ ist nicht mehr abgehakt.');
    return;
  }
  if (ergebnis != true || !neu) return;
  _melden(
    melder,
    '„$bezeichnung“ ist erledigt.',
    aktion: SnackBarAction(
      label: 'Rückgängig',
      onPressed: () async {
        try {
          if (await repo.bezahltZuruecknehmen(posten.id) == null) {
            _melden(melder, postenGibtEsNicht);
          }
        } catch (fehler) {
          _melden(melder, 'Der Haken ließ sich nicht zurücknehmen. (${fehlerKurz(fehler)})');
        }
      },
    ),
  );
}

/// Nimmt den Haken an [posten] zurück – nach der Rückfrage, wenn ein
/// abweichender tatsächlicher Betrag verloren ginge – und meldet es. Ein
/// Fehler erscheint ebenfalls als Meldung. [bezeichnung] nennt den Posten in
/// der Meldung so, wie die Stelle ihn zeigt, von der aus zurückgenommen wird.
Future<void> postenHakenZuruecknehmen(
  BuildContext context,
  WidgetRef ref,
  AbrechnungZeile posten, {
  required String bezeichnung,
}) async {
  final repo = ref.read(abrechnungenRepositoryProvider);
  final melder = ScaffoldMessenger.of(context);
  if (!await postenHakenZuruecknehmenBestaetigt(context, posten)) return;
  try {
    final vorher = await repo.bezahltZuruecknehmen(posten.id);
    _melden(
      melder,
      vorher == null ? postenGibtEsNicht : '„$bezeichnung“ ist nicht mehr abgehakt.',
    );
  } catch (fehler) {
    _melden(melder, 'Der Haken ließ sich nicht zurücknehmen. (${fehlerKurz(fehler)})');
  }
}

/// Dialog zum Abhaken eines einmaligen Postens (Figma: „Dialog · Einmaligen
/// Posten abhaken“) – derselbe für die Liste im Jahresplan und die
/// Terminliste. Ist [posten] schon abgehakt, wird daraus „Abgehakten Posten
/// bearbeiten“ mit „Zurücknehmen“.
///
/// Schließt mit `true` nach „Abhaken“ bzw. „Speichern“, mit `false`, wenn der
/// Haken zurückgenommen ist, sonst mit `null`. Scheitert das Schreiben, bleibt
/// er offen und nennt den Fehler.
class PostenBezahltDialog extends ConsumerStatefulWidget {
  const PostenBezahltDialog({super.key, required this.posten});

  final AbrechnungZeile posten;

  @override
  ConsumerState<PostenBezahltDialog> createState() => _PostenBezahltDialogState();
}

class _PostenBezahltDialogState extends ConsumerState<PostenBezahltDialog> {
  final _formular = GlobalKey<FormState>();

  /// Vorbelegt beim Öffnen; wechselt der Stichtag, während der Dialog offen
  /// ist, bleibt der Tag stehen – geprüft wird beim Speichern gegen den neuen.
  late final _bezahltAm = _datumfeld(datumText(_vorgabe()));
  late final _ist = TextEditingController(text: istFeldtext(widget.posten));
  final _fehlerstelle = GlobalKey();
  String? _fehler;

  @override
  void initState() {
    super.initState();
    // Der Hinweis „Zählt im Plan …“ folgt jeder Eingabe.
    _bezahltAm.addListener(_neuZeichnen);
    // Die Schreibmarke steht nach dem ersten Bild in „Bezahlt am“, der Text
    // ist markiert und lässt sich gleich überschreiben.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) FocusScope.of(context).nextFocus();
    });
  }

  @override
  void dispose() {
    _bezahltAm.removeListener(_neuZeichnen);
    _bezahltAm.dispose();
    _ist.dispose();
    super.dispose();
  }

  void _neuZeichnen() => setState(() {});

  void _fehlerZeigen(String text) {
    setState(() => _fehler = text);
    postenfehlerInsBild(_fehlerstelle);
  }

  AbrechnungZeile get _posten => widget.posten;

  /// Der vorbelegte Tag nach dem Zustand des Postens. Ist sein Zustand noch
  /// nicht bekannt, gilt heute; für einen offenen und einen überfälligen
  /// Posten ist das ohnehin die Vorgabe.
  DateTime _vorgabe() {
    final bekannt = ref.read(postenzustaendeProvider).value?[_posten.id];
    final zustand = _posten.bezahltAm != null
        ? Postenzustand.bezahlt
        : bekannt == Postenzustand.frueher && _posten.faelligAm != null
            ? Postenzustand.frueher
            : Postenzustand.offen;
    return vorgabeBezahltAm(
      faelligAm: _posten.faelligAm,
      bezahltAm: _posten.bezahltAm,
      zustand: zustand,
      stichtag: ref.read(stichtagProvider),
    );
  }

  Future<void> _abhaken() async {
    if (!_formular.currentState!.validate()) return;
    final bezahltAm = _bezahltAm.datum(ref)!;
    final ist = istAusFeld(_ist.text, guthaben: _posten.betrag > 0);
    setState(() => _fehler = null);
    try {
      await ref
          .read(abrechnungenRepositoryProvider)
          .alsBezahltAbhaken(_posten.id, bezahltAm: bezahltAm, istBetrag: ist);
    } on StateError {
      // So meldet das Repository einen Posten, der inzwischen gelöscht ist.
      if (mounted) _fehlerZeigen(postenGibtEsNicht);
      return;
    } catch (fehler) {
      if (!mounted) return;
      _fehlerZeigen('Der Haken ließ sich nicht speichern. (${fehlerKurz(fehler)})');
      return;
    }
    if (mounted) schliesseDialog(context, true);
  }

  Future<void> _zuruecknehmen() async {
    if (!await postenHakenZuruecknehmenBestaetigt(context, _posten) || !mounted) return;
    setState(() => _fehler = null);
    final AbrechnungZeile? vorher;
    try {
      vorher = await ref.read(abrechnungenRepositoryProvider).bezahltZuruecknehmen(_posten.id);
    } catch (fehler) {
      if (!mounted) return;
      _fehlerZeigen('Der Haken ließ sich nicht zurücknehmen. (${fehlerKurz(fehler)})');
      return;
    }
    if (!mounted) return;
    if (vorher == null) {
      _fehlerZeigen(postenGibtEsNicht);
      return;
    }
    schliesseDialog(context, false);
  }

  @override
  Widget build(BuildContext context) {
    final neu = _posten.bezahltAm == null;
    final stichtag = ref.watch(stichtagProvider);
    final faelligAm = _posten.faelligAm;
    final fehler = _fehler;
    return Dialograhmen(
      titel: neu ? 'Einmaligen Posten abhaken' : 'Abgehakten Posten bearbeiten',
      formular: _formular,
      speichernText: neu ? 'Abhaken' : 'Speichern',
      onSpeichern: _abhaken,
      nebenaktionText: neu ? null : 'Zurücknehmen',
      onNebenaktion: neu ? null : _zuruecknehmen,
      kinder: [
        Dialoghinweis(
          '„${_posten.name}“ · '
          '${faelligAm == null ? 'ohne Fälligkeit' : 'fällig am ${datumText(faelligAm)}'} · '
          'geplant ${euroMitVorzeichen(_posten.betrag)}',
        ),
        Formularzeile(felder: [
          DatumFeld(
            controller: _bezahltAm,
            bezeichnung: 'Bezahlt am',
            kalenderStart: stichtag,
            pflicht: true,
            pruefen: bezahltAmPruefen(stichtag),
            hilfe: planjahrHinweis(
                  faelligAm: faelligAm,
                  bezahltAm: _bezahltAm.datum(ref),
                  beruecksichtigen: _posten.beruecksichtigen,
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
              helperText: istHilfe(guthaben: _posten.betrag > 0),
              // Bei großer Schrift reichen zwei Zeilen nicht bis „mit Minus“.
              helperMaxLines: 3,
              errorMaxLines: 3,
            ),
            validator: istPruefen,
          ),
        ]),
        if (fehler != null)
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

/// „Bezahlt am“ ist geschehen: „5.12.“ im Januar ist der vergangene Dezember.
DatumController _datumfeld(String text) => DatumController(art: Datumsart.vergangen, text: text)
  ..selection = TextSelection(baseOffset: 0, extentOffset: text.length);
