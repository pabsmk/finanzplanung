import 'package:flutter/rendering.dart' show BoxHitTestResult, RenderBox, RenderProxyBox;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../design/tokens.dart';
import 'infozeichen.dart';

/// Liest das Datum eines Eingabefelds der Art [Datumsart.frei]; ein
/// fehlendes Jahr ist das des Stichtags. Felder einer anderen Art lesen über
/// ihren [DatumController].
DateTime? datumAusFeld(WidgetRef ref, String text) =>
    datumAusText(text, stichtag: ref.read(stichtagProvider));

/// Controller eines Datumsfelds, das eine Kurzform ohne Jahr nach seiner
/// [art] versteht. Feld und Speichern lesen die Art von hier – so steht im
/// Feld ausgeschrieben dasselbe Jahr, das gespeichert wird.
class DatumController extends TextEditingController {
  DatumController({super.text, required this.art});

  final Datumsart art;

  /// Das Datum im Feld nach [art], bezogen auf den Stichtag; `null`, wenn
  /// das Feld leer oder unlesbar ist.
  DateTime? datum(WidgetRef ref) =>
      datumAusText(text, stichtag: ref.read(stichtagProvider), art: art);
}

/// Eingabefeld für ein Datum (Figma-Baustein „Eingabefeld“, Art Datum):
/// Eingabe als `TT.MM.JJJJ` oder Auswahl im Kalender. Kurz geht auch: „5.12.“
/// meint den 5. Dezember – welchen, sagt die Art eines [DatumController]s
/// (sonst das laufende Jahr) –, „5.12.26“ den 05.12.2026.
/// Beim Verlassen des Feldes steht das Datum ausgeschrieben da.
///
/// Einziger Baustein, der einen Anbieter liest: Das laufende Jahr und „heute“
/// im Kalender sind der Stichtag.
class DatumFeld extends ConsumerStatefulWidget {
  const DatumFeld({
    super.key,
    required this.controller,
    required this.bezeichnung,
    required this.kalenderStart,
    this.pflicht = false,
    this.pruefen,
    this.leerPruefen,
    this.hilfe,
    this.hilfeZeilen,
    this.hilfen = const [],
    this.info,
  });

  /// Mit einem [DatumController] gilt dessen Art, sonst [Datumsart.frei].
  final TextEditingController controller;
  final String bezeichnung;

  /// Tag, den der Kalender zeigt, solange das Feld leer oder ungültig ist.
  final DateTime kalenderStart;
  final bool pflicht;

  /// Zusätzliche Prüfung eines gültigen Datums; liefert den Fehlertext oder
  /// `null`.
  final String? Function(DateTime datum)? pruefen;

  /// Prüfung des leeren Felds, die statt [pflicht] gilt – etwa wenn das Feld
  /// nur zusammen mit einem anderen gefüllt sein muss; liefert den
  /// Fehlertext oder `null`.
  final String? Function()? leerPruefen;

  /// Erklärung unter dem Feld.
  final String? hilfe;

  /// Zeilen, über die die Erklärung umbrechen darf – für schmale Felder;
  /// ohne Angabe eine Zeile.
  final int? hilfeZeilen;

  /// Mehrere Sätze unter dem Feld statt [hilfe], jeder für sich und ganz zu
  /// lesen. Ein Fehler steht an ihrer Stelle.
  final List<String> hilfen;

  /// Text eines Infozeichens hinter der Bezeichnung. Damit es auch am leeren Feld
  /// zu sehen ist, steht die Bezeichnung dann immer oben. Der Baustein beginnt dann
  /// [infoUeberstand] über dem Rahmen des Felds.
  final String? info;

  /// So weit ragt das Infozeichen über den Rahmen. Die Fläche gehört zum Baustein:
  /// Außerhalb von ihm nimmt Flutter keine Klicks an.
  static const double infoUeberstand = Infozeichen.flaeche / 2;

  @override
  ConsumerState<DatumFeld> createState() => _DatumFeldState();
}

class _DatumFeldState extends ConsumerState<DatumFeld> {
  late final _fokus = FocusNode()..addListener(_ausschreiben);

  final _infozeichen = GlobalKey();

  @override
  void dispose() {
    _fokus.removeListener(_ausschreiben);
    _fokus.dispose();
    super.dispose();
  }

  Datumsart get _art => switch (widget.controller) {
        DatumController(:final art) => art,
        _ => Datumsart.frei,
      };

  DateTime? _lesen(String text, DateTime stichtag) =>
      datumAusText(text, stichtag: stichtag, art: _art);

  /// Schreibt eine Kurzform beim Verlassen aus, damit das ergänzte Jahr
  /// sichtbar wird; Unlesbares bleibt stehen, wie es getippt ist.
  void _ausschreiben() {
    if (!mounted || _fokus.hasFocus) return;
    final datum = _lesen(widget.controller.text, ref.read(stichtagProvider));
    if (datum == null) return;
    final voll = datumText(datum);
    if (widget.controller.text != voll) widget.controller.text = voll;
  }

  Future<void> _waehlen() async {
    final stichtag = ref.read(stichtagProvider);
    final start = _lesen(widget.controller.text, stichtag) ?? widget.kalenderStart;
    // showDatePicker scheitert an einem Starttag außerhalb der Grenzen – etwa
    // an einem Geburtsdatum vor 1990, das schon im Feld steht.
    final frueheste = DateTime.utc(1900);
    final spaeteste = DateTime.utc(2100, 12, 31);
    final gewaehlt = await showDatePicker(
      context: context,
      initialDate: start,
      firstDate: start.isBefore(frueheste) ? start : frueheste,
      lastDate: start.isAfter(spaeteste) ? start : spaeteste,
      currentDate: stichtag,
    );
    if (gewaehlt != null) widget.controller.text = datumText(gewaehlt);
  }

  /// Die Bezeichnung über dem Feld wird auf drei Viertel verkleinert; das
  /// Infozeichen ist deshalb um ein Drittel größer angelegt und erscheint dort in
  /// seiner eigenen Größe.
  Widget _bezeichnungMitInfo(String info) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(widget.bezeichnung, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          SizedBox.square(
            dimension: Infozeichen.flaeche / 0.75,
            child: FittedBox(
              child: FocusTraversalOrder(
                order: const NumericFocusOrder(2),
                child: Infozeichen(key: _infozeichen, info),
              ),
            ),
          ),
        ],
      );

  /// Mit der Tabulatortaste kommt erst das [feld], dann sein Infozeichen, dann der
  /// Kalender; nach der Lage auf dem Bildschirm käme das höhere Zeichen zuerst.
  Widget _mitInfozeichen(Widget feld) => FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: _Trefferflaeche(
          ziel: _infozeichen,
          child: Padding(
            padding: const EdgeInsets.only(top: DatumFeld.infoUeberstand),
            child: FocusTraversalOrder(order: const NumericFocusOrder(1), child: feld),
          ),
        ),
      );

  Widget _saetze(BuildContext context) {
    final stil =
        Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, satz) in widget.hilfen.indexed) ...[
          if (i > 0) const SizedBox(height: Mass.abstand4),
          Text(satz, style: stil),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final stichtag = ref.watch(stichtagProvider);
    final info = widget.info;
    final feld = TextFormField(
      controller: widget.controller,
      focusNode: _fokus,
      keyboardType: TextInputType.datetime,
      decoration: InputDecoration(
        labelText: info == null ? widget.bezeichnung : null,
        label: info == null ? null : _bezeichnungMitInfo(info),
        floatingLabelBehavior: info == null ? null : FloatingLabelBehavior.always,
        hintText: 'TT.MM.JJJJ',
        helperText: widget.hilfen.isEmpty ? widget.hilfe : null,
        helper: widget.hilfen.isEmpty ? null : _saetze(context),
        helperMaxLines: widget.hilfeZeilen,
        // Ein langer Fehler bricht in einem schmalen Feld um, statt mit „…“ zu
        // enden – ein sehr langer oder große Schrift auch in drei Zeilen.
        errorMaxLines: 3,
        // Die Reihenfolge gilt nur neben einem Infozeichen.
        suffixIcon: FocusTraversalOrder(
          order: const NumericFocusOrder(3),
          child: IconButton(
            tooltip: 'Kalender öffnen',
            icon: const Icon(Icons.calendar_month_outlined, size: 20),
            onPressed: _waehlen,
          ),
        ),
      ),
      validator: (text) {
        final t = (text ?? '').trim();
        if (t.isEmpty) {
          final leer = widget.leerPruefen;
          if (leer != null) return leer();
          return widget.pflicht ? 'Bitte ein Datum angeben' : null;
        }
        final datum = _lesen(t, stichtag);
        if (datum == null) return 'Datum als TT.MM.JJJJ';
        return widget.pruefen?.call(datum);
      },
    );
    return info == null ? feld : _mitInfozeichen(feld);
  }
}

/// Gibt Mauszeiger und Klicks zuerst dem Widget [ziel] in der Bezeichnung, wo es zu
/// sehen ist: Außerhalb seines Rahmens nimmt das Feld keine an, und darin sucht
/// Flutter die verkleinerte Bezeichnung an einer etwas anderen Stelle.
class _Trefferflaeche extends SingleChildRenderObjectWidget {
  const _Trefferflaeche({required this.ziel, required super.child});

  final GlobalKey ziel;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderTrefferflaeche(ziel);

  @override
  void updateRenderObject(BuildContext context, _RenderTrefferflaeche renderObject) =>
      renderObject.ziel = ziel;
}

class _RenderTrefferflaeche extends RenderProxyBox {
  _RenderTrefferflaeche(this.ziel);

  GlobalKey ziel;

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final zeichen = ziel.currentContext?.findRenderObject();
    final getroffen = zeichen is RenderBox &&
        result.addWithPaintTransform(
          transform: zeichen.getTransformTo(this),
          position: position,
          hitTest: (result, ort) => zeichen.hitTest(result, position: ort),
        );
    return getroffen || super.hitTestChildren(result, position: position);
  }
}
