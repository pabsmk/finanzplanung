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
  });

  /// Ausgangswert, Stände und Laufzeit, wie sie gespeichert sind.
  final Zerlegung<double> zerlegung;

  /// Der Stand, der geändert wird; `null` legt einen neuen an.
  final Stand<double>? bisher;

  /// Vorbelegung des Betrags beim Anlegen.
  final double? vorgabeBetrag;

  /// Vorbelegung des Datums beim Anlegen; ohne sie der Erste des Folgemonats.
  final DateTime? vorgabeAb;

  /// „Betrag“ oder „Beitrag“.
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
        ? 'Das ist der bisherige ${widget.wort}'
        : null;
  }

  /// Zeigt, welcher Wert bis wann und ab wann gilt, und was die Änderung mit
  /// schon erfassten Ständen zu tun hat.
  String _vorschau() {
    final wort = widget.wort;
    final betrag = zahlAusText(_betrag.text);
    final tag = _datum;
    if (betrag == null || tag == null || _datumPruefen(tag) != null) {
      return 'Neuer $wort und Datum ergeben, bis wann der bisherige $wort zählt.';
    }
    final ab = aenderungstag(tag);
    final text = StringBuffer(
      'Bis ${datumText(plusTage(ab, -1))} gelten ${euro(_bisherWert(tag))}, '
      'ab ${datumText(ab)} ${euro(betrag)}.',
    );
    for (final s in _ohneDiesen.verlauf.staende) {
      if (s.gueltigAb.year == ab.year && s.gueltigAb.month == ab.month) {
        text.write(
          ' Ersetzt die ${aenderungWort(wort)} ab ${monatText(s.gueltigAb)} (${euro(s.wert)}).',
        );
        break;
      }
    }
    final naechster = _ohneDiesen.naechsterNach(ab);
    if (naechster != null) {
      text.write(
        ' Ab ${datumText(naechster.gueltigAb)} gilt der schon erfasste $wort von '
        '${euro(naechster.wert)}.',
      );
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
    return von == null ? null : archivsatz(archivjahreAb(widget.archivjahre, von));
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    await widget.onSpeichern((
      gueltigAb: aenderungstag(_datum!),
      betrag: Betragsfeld.wert(_betrag)!,
      bisherAb: widget.bisher?.gueltigAb,
      kennzeichen: widget.kennzeichenText != null && _kennzeichen,
    ));
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> _loeschen() async {
    final bisher = widget.bisher!;
    final z = widget.zerlegung;
    final wort = aenderungWort(widget.wort);
    final was = 'Die $wort ab ${monatText(bisher.gueltigAb)} wird gelöscht.';
    final bestaetigt = await loeschenBestaetigen(
      context,
      '$wort löschen?',
      z.wirksam.contains(bisher)
          ? '$was Ab dann gilt wieder ${euro(z.vorgaenger(bisher))}.'
          : '$was Sie zählt derzeit nicht.',
      hinweis: archivsatz(archivjahreAb(widget.archivjahre, bisher.gueltigAb)),
    );
    if (!bestaetigt || !mounted) return;
    await widget.onLoeschen!();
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
            final bisherWert = euro(_bisherWert(_datum));
            final zusatz = widget.bisherZusatz;
            return Formularzeile(felder: [
              Betragsfeld(
                controller: _betrag,
                bezeichnung: 'Neuer $wort',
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
      ],
    );
  }
}
