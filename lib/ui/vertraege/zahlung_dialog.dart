import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/vertraege_repository.dart';
import '../../data/zahlungen_repository.dart';
import '../../data/zahlungsziel.dart';
import '../../domain/konten/konten.dart';
import '../../domain/steuer/steuerbelege.dart';
import '../design/tokens.dart';
import '../haushaltsbuch/buchung_dialog.dart' show kontoanfang, kontofeld, kontoname;
import '../haushaltsbuch/buchungshinweise.dart';
import '../haushaltsbuch/konten_anbieter.dart';
import '../haushaltsbuch/kontoimport_anbieter.dart' show zahlungenImVerlaufProvider;
import '../steuer/beleg_aus_zahlung.dart';
import '../steuer/steuer_anbieter.dart' show Belegquellen, belegquellenProvider;
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import '../zahlungen/zahlungen_anbieter.dart';
import '../zahlungen/zahlungshinweise.dart';
import 'vertraege_anbieter.dart';

/// Text und Untertitel des Kästchens „Eingang aufs Konto“.
const eingangTitel = 'Eingang aufs Konto (z. B. Erstattung)';
const eingangUntertitel = 'Nur für den Kontostand: Die Zahlung zählt auf dem Konto als Eingang. '
    'Restschuld und Ausgaben rechnen wie bisher.';

/// Das Kästchen „Eingang aufs Konto“ der Zahlungsdialoge.
Widget eingangskaestchen(
  BuildContext context, {
  required bool wert,
  required ValueChanged<bool> onChanged,
}) =>
    Padding(
      padding: const EdgeInsets.only(bottom: Mass.abstand16),
      child: CheckboxListTile(
        value: wert,
        onChanged: (w) => onChanged(w ?? false),
        title: const Text(eingangTitel),
        subtitle: Text(
          eingangUntertitel,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer),
        ),
        controlAffinity: ListTileControlAffinity.leading,
        contentPadding: EdgeInsets.zero,
        dense: true,
      ),
    );

/// Ob die Zahlungsdialoge das Kästchen „Eingang aufs Konto“ zeigen: wenn ein
/// Konto einen Anfangsstand hat oder die Zahlung schon als Eingang zählt.
bool eingangAnbieten(List<KontoZeile> konten, ZahlungZeile? bisher) =>
    bisher?.zufluss == true ||
    konten.any((k) => k.anfangsstand != null && k.anfangsstandAm != null);

bool _tagAnders(DateTime a, DateTime b) =>
    a.year != b.year || a.month != b.month || a.day != b.day;

/// Die Belege zu Buchungen und Zahlungen; `null`, solange sie laden oder wenn
/// sie nicht lesbar sind.
Belegquellen? _belegquellen(AsyncValue<Belegquellen> wert) => switch (wert) {
      AsyncData(:final value) => value,
      _ => null,
    };

/// Dialog zum Erfassen einer Zahlung auf einen Vertrag
/// (Figma: „Dialog · Zahlung erfassen“) und, mit [bisher], zum Bearbeiten
/// und Löschen einer erfassten Zahlung (Figma: „Zahlung bearbeiten · Vertrag“).
/// Aus der gespeicherten Zahlung lässt sich ein Steuerbeleg anlegen; gibt es
/// schon einen, öffnet derselbe Knopf ihn (Figma: „Dialog · Zahlung bearbeiten
/// · mit Steuerbeleg“).
class ZahlungDialog extends ConsumerStatefulWidget {
  const ZahlungDialog({super.key, required this.vertraege, this.vorauswahl, this.bisher});

  /// Verträge, auf die gezahlt werden kann; darf beim Erfassen nicht leer sein.
  final List<VertragMitStand> vertraege;

  /// Vorbelegter Vertrag beim Erfassen, sonst der erste der Liste.
  final VertragMitStand? vorauswahl;

  /// Die gespeicherte Zahlung, die bearbeitet wird; `null` beim Erfassen.
  final ZahlungZeile? bisher;

  @override
  ConsumerState<ZahlungDialog> createState() => _ZahlungDialogState();
}

class _ZahlungDialogState extends ConsumerState<ZahlungDialog> {
  final _formular = GlobalKey<FormState>();

  /// Der gewählte Vertrag, über seine id: Ein Vertrag hat keinen Vergleich,
  /// und nach einem Neuaufbau der Liste sind es andere Objekte. Beim
  /// Bearbeiten der Vertrag, auf den die Zahlung gebucht ist – über den Namen
  /// gesucht, denn die Zahlung kennt nur ihn; `null`, wenn es ihn nicht mehr
  /// gibt.
  late int? _vertragId = widget.bisher == null
      ? (widget.vorauswahl ?? widget.vertraege.first).vertrag.id
      : _gespeicherterVertrag;
  late final _datum = DatumController(
    art: Datumsart.vergangen,
    text: datumText(widget.bisher?.datum ?? ref.read(stichtagProvider)),
  );

  /// Beim Erfassen der zuletzt vorbelegte Betrag: Nur solange er unverändert
  /// im Feld steht, folgt das Feld dem Datum und dem Vertrag.
  late String _vorbelegung = switch (_vertrag) {
    final v? => _betragAmZahlungstag(v),
    null => '',
  };
  late final _betrag = TextEditingController(
    text: widget.bisher == null ? _vorbelegung : zahlText(widget.bisher!.betrag),
  );
  late final _notiz = TextEditingController(text: widget.bisher?.notiz ?? '');
  bool _speichert = false;

  /// Feld „Konto“ (ab zwei Konten); gesetzt, sobald die Konten geladen sind.
  int? _konto;
  bool _kontoGesetzt = false;
  bool _kontoGewaehlt = false;
  int _kontoFassung = 0;

  /// Kästchen „Eingang aufs Konto“.
  late bool _eingang = widget.bisher?.zufluss == true;

  /// Ob der letzte Aufbau das Kästchen gezeigt hat.
  bool _eingangGezeigt = false;

  /// Der Steuerbeleg, den der Nutzer gerade angelegt oder verbunden hat. Den
  /// Text dazu bildet das Band aus dem Beleg, wie er heute ist.
  ({int belegId, bool verbunden})? _geradeBelegt;

  bool get _bearbeiten => widget.bisher != null;

  /// Die Nummer des Vertrags, auf den die gespeicherte Zahlung gebucht ist.
  int? get _gespeicherterVertrag => widget.vertraege
      .where((v) => v.vertrag.name == widget.bisher?.zuordnung)
      .firstOrNull
      ?.vertrag
      .id;

  VertragMitStand? get _vertrag =>
      widget.vertraege.where((v) => v.vertrag.id == _vertragId).firstOrNull;

  /// Das gespeicherte Konto der bearbeiteten Zahlung.
  int? _bisherKonto(int? bestand) {
    final bisher = widget.bisher;
    if (bisher == null) return null;
    return bestand == null ? bisher.kontoId : kontoVon(bisher.kontoId, bestand);
  }

  /// Der Tag im Feld „Datum“; ist er unlesbar, der Stichtag.
  DateTime get _zahlungstag => _datum.datum(ref) ?? ref.read(stichtagProvider);

  /// Der vereinbarte Betrag am Zahlungstag als Text fürs Betragsfeld.
  String _betragAmZahlungstag(VertragMitStand v) =>
      zahlText(v.lauf.betragAm(_zahlungstag));

  @override
  void initState() {
    super.initState();
    // „Vereinbart“ und die Hinweise folgen jeder Eingabe sofort.
    _datum.addListener(_datumGeaendert);
    _betrag.addListener(_neuZeichnen);
    // Der Knopf zum Steuerbeleg wartet auch auf eine geänderte Notiz.
    _notiz.addListener(_neuZeichnen);
  }

  void _neuZeichnen() => setState(() {});

  void _datumGeaendert() {
    _betragVorbelegen();
    setState(() {});
  }

  /// Beim Erfassen folgt der Betrag dem Tag und dem Vertrag, solange im Feld
  /// noch die letzte Vorbelegung steht. Eine eigene Eingabe bleibt, und beim
  /// Bearbeiten ändert nur die Eingabe den Betrag.
  void _betragVorbelegen() {
    final vertrag = _vertrag;
    if (_bearbeiten || vertrag == null || _betrag.text != _vorbelegung) return;
    _vorbelegung = _betragAmZahlungstag(vertrag);
    _betrag.text = _vorbelegung;
  }

  @override
  void dispose() {
    _datum.removeListener(_datumGeaendert);
    _betrag.removeListener(_neuZeichnen);
    _notiz.removeListener(_neuZeichnen);
    _datum.dispose();
    _betrag.dispose();
    _notiz.dispose();
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    final bisher = widget.bisher;
    final vertrag = _vertrag!;
    final kontoId = ref.read(mehrereKontenProvider) ? _konto : null;
    setState(() => _speichert = true);
    final melder = ScaffoldMessenger.of(context);
    try {
      if (bisher == null) {
        await ref.read(vertraegeRepositoryProvider).zahlungErfassen(
              vertrag: vertrag.vertrag.name,
              datum: _datum.datum(ref)!,
              betrag: zahlAusText(_betrag.text)!,
              notiz: _notiz.text.trim(),
              kontoId: kontoId,
              eingang: _eingangGezeigt && _eingang,
            );
      } else {
        await ref.read(zahlungenRepositoryProvider).aendern(
              bisher.id,
              kredit: false,
              zuordnung: vertrag.vertrag.name,
              zahlungsart: zahlungsartVertrag,
              datum: _datum.datum(ref)!,
              betrag: zahlAusText(_betrag.text)!,
              notiz: _notiz.text.trim(),
              kontoId: kontoId,
              eingang: _eingangGezeigt ? _eingang : null,
            );
      }
      if (mounted) schliesseDialog(context);
    } on ZahlungszielFehlt catch (e) {
      // Der Vertrag wurde gelöscht oder umbenannt, während der Dialog offen war.
      if (!mounted) return;
      setState(() => _speichert = false);
      melder.showSnackBar(SnackBar(content: Text(e.toString())));
    } on ZahlungFehlt catch (e) {
      // Die Zahlung verschwand, während der Dialog offen war: Es gibt nichts
      // mehr zu bearbeiten.
      if (!mounted) return;
      schliesseDialog(context);
      melder.showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  /// Ob ein Feld vom gespeicherten Stand abweicht. Verglichen werden Werte,
  /// nicht Texte: „480“ und „480,00“ sind gleich. Ein unlesbares Feld weicht ab.
  bool _geaendert(ZahlungZeile bisher, {required int? bisherKonto}) {
    final betrag = zahlAusText(_betrag.text);
    final datum = _datum.datum(ref);
    return _vertragId != _gespeicherterVertrag ||
        // Vorher steht im Feld noch nichts, was der Nutzer gewählt hätte.
        (_kontoGesetzt || _kontoGewaehlt) && _konto != bisherKonto ||
        datum == null ||
        _tagAnders(datum, bisher.datum) ||
        betrag == null ||
        betragAnders(bisher.betrag, betrag) ||
        _notiz.text.trim() != bisher.notiz.trim() ||
        (_eingangGezeigt && _eingang) != (bisher.zufluss == true);
  }

  /// Das Band zum verbundenen Steuerbeleg – höchstens eines. Ein unlesbares
  /// Datum oder ein unlesbarer Betrag zählt wie bei den übrigen Bändern als
  /// unverändert.
  Zahlungsband _belegband(ZahlungZeile bisher, Steuerbeleg beleg) {
    if (bisher.zufluss == true || _eingangGezeigt && _eingang) {
      return (
        typ: StatusTyp.warnung,
        text: 'Zu dieser Zahlung gibt es einen Steuerbeleg über ${euro(beleg.betrag)}. Er zählt '
            'weiter. Prüfe, ob das noch stimmt.',
      );
    }
    final datum = _datum.datum(ref);
    final betrag = zahlAusText(_betrag.text);
    if (datum != null && _tagAnders(datum, bisher.datum) ||
        betrag != null && betragAnders(bisher.betrag, betrag)) {
      return (
        typ: StatusTyp.info,
        text: 'Der Steuerbeleg ${belegSatz(beleg)} bleibt, wie er ist – ändere ihn bei Bedarf '
            'selbst.',
      );
    }
    final jahrsatz = belegjahrSatz(beleg, bisher.datum);
    return switch (_geradeBelegt) {
      (:final belegId, verbunden: false) when belegId == beleg.id => (
          typ: StatusTyp.positiv,
          text: 'Steuerbeleg für ${beleg.steuerjahr} angelegt.',
        ),
      (:final belegId, verbunden: true) when belegId == beleg.id => jahrsatz == null
          ? (typ: StatusTyp.positiv, text: 'Mit dem Steuerbeleg ${belegSatz(beleg)} verbunden.')
          : (
              typ: StatusTyp.warnung,
              text: 'Verbunden. Der Steuerbeleg zählt für ${beleg.steuerjahr}, bezahlt hast du '
                  '${bisher.datum.year} – ändere bei Bedarf sein Datum.',
            ),
      _ => (
          typ: StatusTyp.info,
          text: [belegVorhandenText(beleg), ?jahrsatz].join(' '),
        ),
    };
  }

  /// Öffnet „Beleg erfassen“ über diesem Dialog; er bleibt offen und sagt
  /// danach, was geschehen ist.
  Future<void> _alsSteuerbeleg() async {
    final ergebnis = await showDialog<Belegergebnis>(
      context: context,
      builder: (_) => BelegAusZahlungDialog.zahlung(widget.bisher!),
    );
    if (ergebnis == null || !mounted) return;
    setState(() => _geradeBelegt = (belegId: ergebnis.belegId, verbunden: ergebnis.verbunden));
  }

  Future<void> _steuerbelegOeffnen(int belegId) async {
    setState(() => _geradeBelegt = null);
    await showDialog<void>(
      context: context,
      builder: (_) => VerbundenerBelegDialog(belegId: belegId),
    );
  }

  Future<void> _loeschen() async {
    final bisher = widget.bisher!;
    // Laden die Steuerbelege noch oder sind sie nicht lesbar, fragt der Dialog
    // wie ohne Beleg; das Löschen löst die Verbindung trotzdem.
    final beleg = _belegquellen(ref.read(belegquellenProvider))?.belegZuZahlung[bisher.id];
    final mitBeleg = beleg == null
        ? null
        : Rueckfragekaestchen('Steuerbeleg ${belegSatz(beleg)} mit löschen', vorgabe: false);
    final staende = ref.read(kontostaendeProvider);
    final konto = _bisherKonto(ref.read(bestandskontoProvider).value?.id);
    final abgleich = staende.hasError || staende.value == null || konto == null
        ? null
        : abgleichtext(
            vorher: [
              (
                kontoId: konto,
                datum: bisher.datum,
                betrag: kontobewegungAusZahlung(bisher).betrag,
              ),
            ],
            nachher: const [],
            staende: staende.value!,
          );
    // Löschen betrifft immer eine Rechnung; das Band sagt, was dabei
    // festgehalten bleibt.
    final bestaetigt = await loeschenBestaetigen(
      context,
      'Zahlung löschen?',
      loeschtext(bisher),
      hinweis: festhaltetext(
        daten: [bisher.datum],
        restschuld: false,
        festgehalten: ref.read(festgehaltenProvider),
      ),
      hinweisTyp: StatusTyp.warnung,
      hinweise: [
        if (abgleich != null) Rueckfragehinweis(StatusTyp.warnung, abgleich),
        if (mitBeleg != null)
          Rueckfragehinweis(
            StatusTyp.info,
            'Der Steuerbeleg bleibt und zählt weiter.',
            nurOhne: mitBeleg,
          ),
      ],
      zweitesKaestchen: mitBeleg,
    );
    if (!bestaetigt || !mounted) return;
    final melder = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(zahlungenRepositoryProvider)
          .loeschen(bisher.id, kredit: false, mitBeleg: mitBeleg?.wert ?? false);
      if (mounted) schliesseDialog(context);
    } on ZahlungFehlt catch (e) {
      if (!mounted) return;
      schliesseDialog(context);
      melder.showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  /// Die Hinweisbänder beim Bearbeiten; ein unlesbares Datum oder ein
  /// unlesbarer Betrag zählt mit dem gespeicherten Wert.
  List<Zahlungsband> _baender(ZahlungZeile bisher) => zahlungsbaender(
        kredit: false,
        alt: (
          datum: bisher.datum,
          betrag: bisher.betrag,
          zahlungsart: bisher.zahlungsart,
          kredit: null,
        ),
        neu: (
          datum: _datum.datum(ref) ?? bisher.datum,
          betrag: zahlAusText(_betrag.text) ?? bisher.betrag,
          zahlungsart: zahlungsartVertrag,
          kredit: null,
        ),
        festgehalten: ref.watch(festgehaltenProvider),
        stichtag: ref.watch(stichtagProvider),
        imVerlauf: switch (ref.watch(zahlungenImVerlaufProvider)) {
          AsyncData(:final value) => value.containsKey(bisher.id),
          _ => false,
        },
      );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final stichtag = ref.watch(stichtagProvider);
    final bisher = widget.bisher;
    final vertrag = _vertrag;
    final baender = bisher == null ? const <Zahlungsband>[] : _baender(bisher);
    final tag = _datum.datum(ref) ?? stichtag;
    final kontenWert = ref.watch(kontenProvider);
    final konten = kontenWert.value ?? const <KontoZeile>[];
    final hauptkonto = ref.watch(hauptkontoProvider);
    final bestand = ref.watch(bestandskontoProvider).value?.id;
    final mehrere = ref.watch(mehrereKontenProvider);
    final laden = ref.watch(kontostaendeLadenProvider);
    final staendeWert = ref.watch(kontostaendeProvider);
    final verlaufWert = ref.watch(zahlungenImVerlaufProvider);
    if (!_kontoGesetzt && !_kontoGewaehlt && !kontenWert.isLoading && !kontenWert.hasError) {
      if (bisher != null) {
        _konto = _bisherKonto(bestand);
        _kontoGesetzt = true;
      } else if (hauptkonto case AsyncData(:final value)) {
        _konto = value?.id;
        _kontoGesetzt = true;
      }
      if (_kontoGesetzt) _kontoFassung++;
    }
    final eingangGezeigt = eingangAnbieten(konten, bisher);
    _eingangGezeigt = eingangGezeigt;
    final vorzeichen = zahlungsvorzeichen(eingangGezeigt && _eingang ? true : null);
    final datum = _datum.datum(ref);
    final betrag = zahlAusText(_betrag.text);

    // Kontowechsel beim Bearbeiten.
    final bisherKonto = _bisherKonto(bestand);
    String? wechseltext;
    if (mehrere && bisher != null && bisherKonto != null && _konto != null &&
        _konto != bisherKonto) {
      final verlauf = switch (verlaufWert) {
        AsyncData(:final value) => value,
        _ => const <int, DateTime?>{},
      };
      KontoZeile? mitId(int id) => konten.where((k) => k.id == id).firstOrNull;
      wechseltext = kontowechseltext(
        alt: kontoname(bisherKonto, konten),
        altAnfang: kontoanfang(mitId(bisherKonto)),
        neu: kontoname(_konto!, konten),
        neuAnfang: kontoanfang(mitId(_konto!)),
        datum: datum ?? bisher.datum,
        betrag: betrag ?? bisher.betrag,
        vorzeichen: vorzeichen,
        zahlung: true,
        ausAuszug: verlauf.containsKey(bisher.id),
        eingelesenAm: verlauf[bisher.id],
      );
    }

    // Abgleich je Konto; unlesbare Felder zählen beim Bearbeiten mit den
    // gespeicherten Werten.
    final staende = staendeWert.hasError ? null : staendeWert.value;
    final ziel = mehrere ? _konto : (bisher == null ? bestand : bisherKonto);
    final zahltag = datum ?? bisher?.datum;
    final summe = betrag ?? bisher?.betrag;
    final abgleiche = staende == null
        ? const <String>[]
        : abgleichsaetze(
            konten: konten,
            staende: staende,
            vorher: [
              if (bisher != null && bisherKonto != null)
                (
                  kontoId: bisherKonto,
                  datum: bisher.datum,
                  betrag: kontobewegungAusZahlung(bisher).betrag,
                ),
            ],
            nachher: [
              if (ziel != null && zahltag != null && summe != null)
                (kontoId: ziel, datum: zahltag, betrag: summe * vorzeichen),
            ],
          );

    // Der Knopf zum Steuerbeleg. Ohne Beleg gibt es ihn nur, solange die
    // Zahlung gespeichert wie gewählt kein Eingang ist. Er arbeitet mit der
    // gespeicherten Zahlung und wartet deshalb, bis im Dialog nichts anderes
    // steht. Sind die Belege nicht lesbar, bleibt er frei: Einen zweiten Beleg
    // verhindert das Speichern.
    final belegeWert = bisher == null ? null : ref.watch(belegquellenProvider);
    final beleg = belegeWert == null ? null : _belegquellen(belegeWert)?.belegZuZahlung[bisher!.id];
    final belegknopf = bisher != null &&
        (beleg != null || bisher.zufluss != true && !(eingangGezeigt && _eingang));
    final belegsperre = !belegknopf
        ? null
        : _geaendert(bisher, bisherKonto: bisherKonto)
            ? 'Speichere zuerst deine Änderungen und öffne die Zahlung dann noch einmal.'
            : belegeWert is AsyncLoading
                ? 'Steuerbelege werden geladen …'
                : null;
    final alleBaender = [
      if (wechseltext != null) (typ: StatusTyp.info, text: wechseltext),
      for (final satz in abgleiche) (typ: StatusTyp.warnung, text: satz),
      ...baender,
      if (beleg != null) _belegband(bisher!, beleg),
    ];

    return Dialograhmen(
      titel: bisher == null ? 'Zahlung erfassen' : 'Zahlung bearbeiten',
      formular: _formular,
      // Solange die Kontostände laden, stimmten die Bänder nicht.
      onSpeichern: _speichert || laden ? null : _speichern,
      onLoeschen: bisher == null || _speichert ? null : _loeschen,
      nebenaktionText: !belegknopf
          ? null
          : beleg == null
              ? 'Als Steuerbeleg …'
              : 'Steuerbeleg öffnen',
      onNebenaktion: _speichert || belegsperre != null
          ? null
          : beleg == null
              ? _alsSteuerbeleg
              : () => _steuerbelegOeffnen(beleg.id!),
      kinder: [
        if (mehrere)
          Formularzeile(felder: [
            kontofeld(
              key: ValueKey(('konto', _kontoFassung)),
              konten: konten,
              wert: _konto,
              datum: () => _datum.datum(ref),
              onChanged: (id) {
                if (id == null) return;
                setState(() {
                  _konto = id;
                  _kontoGewaehlt = true;
                });
              },
            ),
          ]),
        Formularzeile(felder: [
          DropdownButtonFormField<int>(
            isExpanded: true,
            icon: const Icon(Icons.keyboard_arrow_down, size: 20),
            initialValue: vertrag?.vertrag.id,
            decoration: const InputDecoration(labelText: 'Vertrag'),
            items: [
              for (final v in widget.vertraege)
                DropdownMenuItem(
                  value: v.vertrag.id,
                  // Ein langer Name steht ganz im Tooltip.
                  child: Tooltip(
                    message: v.vertrag.name,
                    excludeFromSemantics: true,
                    child: Text(v.vertrag.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ),
            ],
            validator: (id) => id == null ? 'Vertrag wählen' : null,
            onChanged: (id) {
              if (id == null) return;
              setState(() => _vertragId = id);
              _betragVorbelegen();
            },
          ),
        ]),
        Formularzeile(felder: [
          DatumFeld(
            controller: _datum,
            bezeichnung: 'Datum',
            kalenderStart: stichtag,
            pflicht: true,
          ),
          TextFormField(
            controller: _betrag,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Betrag', suffixText: '€'),
            validator: (t) {
              final betrag = zahlAusText(t ?? '');
              if (betrag == null) return 'Betrag angeben, z. B. 39,99';
              return betrag <= 0 ? 'Betrag muss größer als 0 sein' : null;
            },
          ),
        ]),
        if (eingangGezeigt)
          eingangskaestchen(
            context,
            wert: _eingang,
            onChanged: (wert) => setState(() => _eingang = wert),
          ),
        Formularzeile(felder: [
          TextFormField(
            controller: _notiz,
            decoration: const InputDecoration(labelText: 'Notiz'),
          ),
        ]),
        for (final (i, band) in alleBaender.indexed) ...[
          if (i > 0) const SizedBox(height: Mass.abstand12),
          Hinweisband(typ: band.typ, text: band.text),
        ],
        if (alleBaender.isNotEmpty) const SizedBox(height: Mass.abstand20),
        if (vertrag != null) ...[
          Text(
            'Vereinbart: ${euro(vertrag.lauf.betragAm(tag))} '
            '${vertrag.vertrag.intervall}',
            style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
          ),
          const SizedBox(height: Mass.abstand20),
        ],
        // In eigener Zeile über den Knöpfen: Neben ihnen bliebe in diesem
        // schmalen Dialog zu wenig Platz für den Satz.
        if (belegsperre != null) ...[
          Text(
            belegsperre,
            style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
          ),
          const SizedBox(height: Mass.abstand4),
        ],
      ],
    );
  }
}
