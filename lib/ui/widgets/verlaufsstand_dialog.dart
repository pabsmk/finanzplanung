import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../domain/posten/betragsaenderung.dart';
import '../../domain/verlauf/verlauf.dart';
import '../design/tokens.dart';
import 'archivhinweis.dart';
import 'betragsfeld.dart';
import 'datum_feld.dart';
import 'dialograhmen.dart';
import 'formularzeile.dart';
import 'hinweisband.dart';
import 'rueckfrage.dart';
import 'status_chip.dart';
import 'verlaufstexte.dart';

/// Was der [VerlaufsstandDialog] beim Speichern übergibt.
/// [gueltigAb] ist der Monatserste des eingegebenen Datums, [bisherAb] beim
/// Ändern der Tag des geänderten Stands und beim Anlegen `null`;
/// [kennzeichen] ist ohne Checkbox immer `false`.
typedef Standeingabe = ({
  DateTime gueltigAb,
  double betrag,
  DateTime? bisherAb,
  bool kennzeichen,
});

/// Dialog für einen Stand eines Verlaufs (Figma: „Betrag ändern“, „Beitrag
/// ändern“): legt einen neuen Wert ab einem Monat an oder ändert bzw. löscht
/// einen gespeicherten. Er rechnet mit den gespeicherten Werten des Eintrags.
/// Aufruf über `showDialog<bool>`; `true`, wenn gespeichert oder gelöscht
/// wurde, sonst `null`.
class VerlaufsstandDialog extends ConsumerStatefulWidget {
  const VerlaufsstandDialog({
    super.key,
    required this.zerlegung,
    this.bisher,
    this.vorgabeBetrag,
    this.vorgabeAb,
    required this.wort,
    required this.hinweis,
    this.bisherZusatz,
    this.beispiel = '120,00',
    this.archivjahre = const <int>[],
    this.kennzeichenText,
    this.kennzeichenHilfe,
    this.kennzeichenVorgabe = false,
    required this.onSpeichern,
    this.onLoeschen,
    this.saechlich = false,
    this.nullText,
    this.archivZusatz,
    this.archivZusatzLoeschen,
  });

  /// Ausgangswert, Stände und Laufzeit, wie sie gespeichert sind.
  final Zerlegung<double> zerlegung;

  /// Der Stand, der geändert wird; `null` legt einen neuen an.
  final Stand<double>? bisher;

  /// Vorbelegung des Betrags beim Anlegen.
  final double? vorgabeBetrag;

  /// Vorbelegung des Datums beim Anlegen; ohne sie der Erste des Folgemonats.
  final DateTime? vorgabeAb;

  /// „Betrag“, „Beitrag“ oder „Budget“.
  final String wort;

  /// Erklärung über den Feldern.
  final String hinweis;

  /// Angabe hinter dem bisherigen Wert, etwa das Intervall.
  final String? bisherZusatz;

  /// Beispiel im Fehlertext für einen fehlenden Betrag.
  final String beispiel;

  /// Die abgeschlossenen Jahre.
  final Iterable<int> archivjahre;

  /// Beschriftung einer Checkbox für ein Kennzeichen des Stands; ohne sie
  /// gibt es keine.
  final String? kennzeichenText;

  /// Erklärung unter der Checkbox.
  final String? kennzeichenHilfe;

  /// Anfangswert der Checkbox.
  final bool kennzeichenVorgabe;

  final Future<void> Function(Standeingabe eingabe) onSpeichern;

  /// Löscht den Stand [bisher]; nur beim Ändern.
  final Future<void> Function()? onLoeschen;

  /// Das Wort ist sächlich („Budget“): „Neues …“, „das bisherige …“,
  /// „das schon erfasste …“, „…änderung“ ohne Fugen-s.
  final bool saechlich;

  /// Text für den Wert 0, z. B. „kein Budget“; ändert Hilfe, Vorschau und
  /// Rückfrage.
  final String? nullText;

  /// Satz, der im Hinweisband zu abgeschlossenen Jahren im Dialog nach dem
  /// Archivsatz steht.
  final String? archivZusatz;

  /// Satz, der im Hinweisband der Rückfrage „… löschen?“ nach dem Archivsatz
  /// steht.
  final String? archivZusatzLoeschen;

  @override
  ConsumerState<VerlaufsstandDialog> createState() => _VerlaufsstandDialogState();
}

class _VerlaufsstandDialogState extends ConsumerState<VerlaufsstandDialog> {
  final _formular = GlobalKey<FormState>();
  late final _betrag = TextEditingController(text: _anfangsbetrag());
  late final _ab = TextEditingController(
    text: datumText(
      widget.bisher?.gueltigAb ??
          widget.vorgabeAb ??
          naechsterAenderungstag(ref.read(stichtagProvider)),
    ),
  );
  late bool _kennzeichen = widget.kennzeichenVorgabe;

  /// Warum das Speichern oder Löschen nicht geklappt hat; steht rot über den
  /// Knöpfen, bis ein neuer Versuch beginnt.
  String? _fehler;

  /// Der Verlauf ohne den Stand, der geändert wird – daraus kommen der
  /// bisherige Wert und die schon erfassten Stände.
  late final Zerlegung<double> _ohneDiesen = switch (widget.bisher) {
    null => widget.zerlegung,
    final bisher => widget.zerlegung.verlauf
        .ohne(bisher.gueltigAb)
        .zerlege(beginn: widget.zerlegung.beginn, ende: widget.zerlegung.ende),
  };

  @override
  void dispose() {
    _betrag.dispose();
    _ab.dispose();
    super.dispose();
  }

  String _anfangsbetrag() {
    final wert = widget.bisher?.wert ?? widget.vorgabeBetrag;
    return wert == null ? '' : zahlText(wert);
  }

  DateTime? get _datum => datumAusFeld(ref, _ab.text);

  /// „Neuer Betrag“ bzw. „Neues Budget“.
  String get _neuesWort => '${widget.saechlich ? 'Neues' : 'Neuer'} ${widget.wort}';

  /// „der bisherige Betrag“ bzw. „das bisherige Budget“.
  String get _bisherigesWort =>
      widget.saechlich ? 'das bisherige ${widget.wort}' : 'der bisherige ${widget.wort}';

  /// „Betragsänderung“ bzw. „Budgetänderung“.
  String get _aenderungWort => aenderungWort(widget.wort, saechlich: widget.saechlich);

  /// Der Text für den Wert 0, wenn [wert] 0 ist und es einen gibt; sonst null.
  String? _nullText(double wert) => wert == 0 ? widget.nullText : null;

  /// Ein Wert in Klammern oder als Hilfe: „kein Budget“ für 0, sonst der Betrag.
  String _wertText(double wert) => _nullText(wert) ?? euro(wert);

  /// Ein Satzteil wie „gelten 650,00 €“ oder „gibt es kein Budget“.
  String _gilt(double wert) => switch (_nullText(wert)) {
        null => 'gelten ${euro(wert)}',
        final text => 'gibt es $text',
      };

  /// Der Wert bis zum Monat vor dem eingegebenen Datum; ist es unlesbar, der
  /// Wert am Stichtag.
  double _bisherWert(DateTime? tag) => tag == null
      ? _ohneDiesen.wertAm(ref.read(stichtagProvider))
      : _ohneDiesen.wertAm(plusTage(aenderungstag(tag), -1));

  String? _datumPruefen(DateTime tag) {
    final z = widget.zerlegung;
    return switch (pruefeBetragsaenderung(beginn: z.beginn, ende: z.ende, ab: tag)) {
      null => null,
      Aenderungshindernis.nichtNachBeginn =>
        'Beginnt erst am ${datumText(z.beginn!)} – ${widget.wort} dort ändern',
      Aenderungshindernis.nachEnde => 'Endet schon am ${datumText(z.ende!)}',
    };
  }

  String? _betragPruefen(double betrag) {
    final bisher = _bisherWert(_datum);
    return (betrag * 100).round() == (bisher * 100).round()
        ? 'Das ist $_bisherigesWort'
        : null;
  }

  /// Zeigt, welcher Wert bis wann und ab wann gilt, und was die Änderung mit
  /// schon erfassten Ständen zu tun hat.
  String _vorschau() {
    final wort = widget.wort;
    final betrag = zahlAusText(_betrag.text);
    final tag = _datum;
    // Einen negativen Wert lehnt das Feld ab; die Vorschau soll ihn nicht als
    // geltend nennen.
    if (betrag == null || betrag < 0 || tag == null || _datumPruefen(tag) != null) {
      return '$_neuesWort und Datum ergeben, bis wann $_bisherigesWort zählt.';
    }
    final ab = aenderungstag(tag);
    final bisher = _bisherWert(tag);
    // Ohne einen Wert 0 mit eigenem Text bleibt der Satz in seiner bisherigen
    // Form; sonst bekommt jede Hälfte ihr eigenes Verb.
    final neu = _nullText(bisher) == null && _nullText(betrag) == null
        ? euro(betrag)
        : _gilt(betrag);
    final text = StringBuffer(
      'Bis ${datumText(plusTage(ab, -1))} ${_gilt(bisher)}, ab ${datumText(ab)} $neu.',
    );
    for (final s in _ohneDiesen.verlauf.staende) {
      if (s.gueltigAb.year == ab.year && s.gueltigAb.month == ab.month) {
        text.write(
          ' Ersetzt die $_aenderungWort ab ${monatText(s.gueltigAb)} (${_wertText(s.wert)}).',
        );
        break;
      }
    }
    final naechster = _ohneDiesen.naechsterNach(ab);
    if (naechster != null) {
      final spaeter = datumText(naechster.gueltigAb);
      text.write(switch (_nullText(naechster.wert)) {
        null => ' Ab $spaeter gilt ${widget.saechlich ? 'das' : 'der'} schon erfasste $wort von '
            '${euro(naechster.wert)}.',
        final nullText =>
          ' Ab $spaeter gibt es laut einer schon erfassten $_aenderungWort $nullText.',
      });
    }
    return text.toString();
  }

  /// Der Satz zu abgeschlossenen Jahren, die die Eingabe berührt: ab dem
  /// neuen Datum, beim Ändern ab dem früheren von altem und neuem.
  String? _archivsatz() {
    final tag = _datum;
    final neu = tag == null ? null : aenderungstag(tag);
    final alt = widget.bisher?.gueltigAb;
    final von = alt == null
        ? neu
        : neu == null || alt.isBefore(neu)
            ? alt
            : neu;
    return von == null
        ? null
        : _mitZusatz(archivsatz(archivjahreAb(widget.archivjahre, von)), widget.archivZusatz);
  }

  /// [satz] mit [zusatz] dahinter, durch ein Leerzeichen getrennt.
  static String? _mitZusatz(String? satz, String? zusatz) =>
      satz == null || zusatz == null ? satz : '$satz $zusatz';

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    if (_fehler != null) setState(() => _fehler = null);
    try {
      await widget.onSpeichern((
        gueltigAb: aenderungstag(_datum!),
        betrag: Betragsfeld.wert(_betrag)!,
        bisherAb: widget.bisher?.gueltigAb,
        kennzeichen: widget.kennzeichenText != null && _kennzeichen,
      ));
    } catch (fehler) {
      // Der Dialog bleibt offen, nennt den Fehler, und der Rahmen gibt die
      // Knöpfe wieder frei, weil die Aktion normal endet.
      if (mounted) {
        setState(() => _fehler =
            'Die $_aenderungWort konnte nicht gespeichert werden. (${fehlerKurz(fehler)})');
      }
      return;
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> _loeschen() async {
    final bisher = widget.bisher!;
    final z = widget.zerlegung;
    final wort = _aenderungWort;
    final was = 'Die $wort ab ${monatText(bisher.gueltigAb)} wird gelöscht.';
    final String folge;
    if (!z.wirksam.contains(bisher)) {
      folge = 'Sie zählt derzeit nicht.';
    } else {
      final vorher = z.vorgaenger(bisher);
      folge = switch (_nullText(vorher)) {
        null => 'Ab dann gilt wieder ${euro(vorher)}.',
        final text => 'Ab dann gibt es wieder $text.',
      };
    }
    final bestaetigt = await loeschenBestaetigen(
      context,
      '$wort löschen?',
      '$was $folge',
      hinweis: _mitZusatz(
        archivsatz(archivjahreAb(widget.archivjahre, bisher.gueltigAb)),
        widget.archivZusatzLoeschen,
      ),
    );
    if (!bestaetigt || !mounted) return;
    if (_fehler != null) setState(() => _fehler = null);
    try {
      await widget.onLoeschen!();
    } catch (fehler) {
      if (mounted) {
        setState(() => _fehler = 'Die $wort konnte nicht gelöscht werden. (${fehlerKurz(fehler)})');
      }
      return;
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final stil = Theme.of(context).textTheme;
    final wort = widget.wort;
    final bisher = widget.bisher;
    final kennzeichenText = widget.kennzeichenText;
    final kennzeichenHilfe = widget.kennzeichenHilfe;
    final stichtag = ref.watch(stichtagProvider);
    return Dialograhmen(
      titel: bisher == null ? '$wort ändern' : '$wort ab ${monatText(bisher.gueltigAb)}',
      formular: _formular,
      breite: 608,
      speichernText: bisher == null ? '$wort ändern' : 'Speichern',
      onSpeichern: _speichern,
      onLoeschen: bisher == null || widget.onLoeschen == null ? null : _loeschen,
      kinder: [
        Dialoghinweis(widget.hinweis),
        ListenableBuilder(
          // Der bisherige Wert hängt am eingegebenen Datum.
          listenable: _ab,
          builder: (context, _) {
            final bisherWert = _wertText(_bisherWert(_datum));
            final zusatz = widget.bisherZusatz;
            return Formularzeile(felder: [
              Betragsfeld(
                controller: _betrag,
                bezeichnung: _neuesWort,
                hilfe: zusatz == null ? 'bisher $bisherWert' : 'bisher $bisherWert · $zusatz',
                autofocus: bisher == null && widget.vorgabeBetrag == null,
                unlesbarText: '$wort angeben, z. B. ${widget.beispiel}',
                negativText: '$wort darf nicht negativ sein',
                pruefen: _betragPruefen,
              ),
              DatumFeld(
                controller: _ab,
                bezeichnung: 'Gültig ab',
                kalenderStart: stichtag,
                pflicht: true,
                hilfe: 'gilt ab dem Monatsersten',
                pruefen: _datumPruefen,
              ),
            ]);
          },
        ),
        if (kennzeichenText != null) ...[
          CheckboxListTile(
            value: _kennzeichen,
            onChanged: (wert) => setState(() => _kennzeichen = wert ?? false),
            title: Text(kennzeichenText),
            subtitle: kennzeichenHilfe == null
                ? null
                : Text(
                    kennzeichenHilfe,
                    style: stil.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                  ),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            dense: true,
          ),
          const SizedBox(height: Mass.abstand12),
        ],
        ListenableBuilder(
          listenable: Listenable.merge([_betrag, _ab]),
          builder: (context, _) {
            final satz = _archivsatz();
            return Padding(
              padding: const EdgeInsets.only(bottom: Mass.abstand20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _vorschau(),
                    style: stil.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                  ),
                  if (satz != null) ...[
                    const SizedBox(height: Mass.abstand12),
                    Hinweisband(typ: StatusTyp.info, text: satz),
                  ],
                ],
              ),
            );
          },
        ),
        if (_fehler case final fehler?)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Text(fehler, style: stil.bodySmall?.copyWith(color: AppFarben.statusKritisch)),
          ),
      ],
    );
  }
}
