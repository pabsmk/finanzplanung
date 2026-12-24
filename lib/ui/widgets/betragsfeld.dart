import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';

/// Einheit eines Betrags, der im Monat oder im Jahr gilt.
enum Betragseinheit { monat, jahr }

/// Controller für ein [Betragsfeld], dessen Inhalt wahlweise pro Monat oder
/// pro Jahr eingegeben wird, während der Wert immer in derselben Einheit
/// ([gespeichert]) gespeichert bleibt.
class BetragController extends TextEditingController {
  /// [wert] steht in der Einheit [gespeichert]; `null` ergibt ein leeres Feld,
  /// mit [leerBeiNull] auch 0. [format] bestimmt die Anzeige.
  BetragController({
    double? wert,
    required this.gespeichert,
    bool leerBeiNull = false,
    String Function(double) format = zahlText,
  })  : _leerBeiNull = leerBeiNull,
        _format = format,
        _eingabe = gespeichert,
        _gemerkterWert = wert,
        _gemerkterText = _anzeige(wert, leerBeiNull, format),
        super(text: _anzeige(wert, leerBeiNull, format));

  /// Einheit, in der der Wert gespeichert wird.
  final Betragseinheit gespeichert;
  final bool _leerBeiNull;
  final String Function(double) _format;
  Betragseinheit _eingabe;

  // Der genaue Wert zum angezeigten Text: Solange der Text unverändert ist,
  // liefert [wert] ihn statt der gerundeten Anzeige – so ändert unverändertes
  // Speichern nichts, und hin und zurück wechseln rundet nicht.
  double? _gemerkterWert;
  String? _gemerkterText;

  static String _anzeige(double? wert, bool leerBeiNull, String Function(double) format) =>
      wert == null || (leerBeiNull && wert == 0) ? '' : format(wert);

  /// Einheit der Eingabe; beim Öffnen die gespeicherte.
  Betragseinheit get eingabe => _eingabe;

  /// Der Wert in der gespeicherten Einheit; `null`, wenn das Feld leer oder
  /// unlesbar ist.
  double? get wert {
    if (text == _gemerkterText) return _gemerkterWert;
    final zahl = zahlAusText(text);
    if (zahl == null) return null;
    return _umrechnen(zahl, von: _eingabe, nach: gespeichert);
  }

  /// Wechselt die Einheit der Eingabe und rechnet den Inhalt um; ein leeres
  /// oder unlesbares Feld bleibt, wie es ist.
  void wechsle() {
    final bisher = wert;
    _eingabe = _eingabe == Betragseinheit.monat ? Betragseinheit.jahr : Betragseinheit.monat;
    if (bisher != null) {
      final neuerText =
          _anzeige(_umrechnen(bisher, von: gespeichert, nach: _eingabe), _leerBeiNull, _format);
      // Erst merken, dann den Text setzen: Ein Zuhörer liest sonst den
      // gerundeten neuen Text als Eingabe.
      _gemerkterWert = bisher;
      _gemerkterText = neuerText;
      text = neuerText;
    } else {
      // Der gemerkte Text gehörte zur bisherigen Einheit und gilt nicht mehr.
      _gemerkterWert = null;
      _gemerkterText = null;
    }
    // Auch wenn der Text gleich bleibt (leer, unlesbar), zeigt der Knopf die
    // neue Einheit.
    notifyListeners();
  }

  static double _umrechnen(
    double betrag, {
    required Betragseinheit von,
    required Betragseinheit nach,
  }) {
    if (von == nach) return betrag;
    return von == Betragseinheit.jahr ? betrag / 12 : betrag * 12;
  }
}

/// Eingabefeld für einen Betrag in deutscher Schreibweise (Figma-Baustein
/// „Eingabefeld“, Art Betrag) mit Einheit am Ende und den üblichen Prüfungen.
///
/// Mit einem [BetragController] trägt das Feld rechts einen Umschalter
/// „pro Monat“ / „pro Jahr“; weicht die Eingabe von der gespeicherten Einheit
/// ab, nennt die Hilfe den Wert, der gespeichert wird.
class Betragsfeld extends StatelessWidget {
  const Betragsfeld({
    super.key,
    required this.controller,
    required this.bezeichnung,
    this.hilfe,
    this.autofocus = false,
    this.leerErlaubt = false,
    this.unlesbarText = 'Bitte eine Zahl angeben',
    this.negativText = 'Der Wert darf nicht negativ sein',
    this.pruefen,
    this.leerPruefen,
    this.begrenzt = false,
    this.einheit = '€',
    this.bezeichnungOben = false,
    this.hilfeZeilen,
  });

  final TextEditingController controller;
  final String bezeichnung;

  /// Erklärung unter dem Feld.
  final String? hilfe;
  final bool autofocus;

  /// Ein leeres Feld ist gültig; sein Wert ist dann `null`.
  final bool leerErlaubt;

  /// Fehlertext, wenn das Feld leer (ohne [leerErlaubt]) oder unlesbar ist.
  final String unlesbarText;

  /// Fehlertext für einen Wert unter 0; `null` erlaubt negative Werte.
  final String? negativText;

  /// Weitere Prüfung eines lesbaren Werts; liefert den Fehlertext oder `null`.
  final String? Function(double wert)? pruefen;

  /// Prüfung des leeren Felds, die statt [leerErlaubt] und [unlesbarText]
  /// gilt – etwa wenn das Feld nur zusammen mit einem anderen gefüllt sein
  /// muss; liefert den Fehlertext oder `null`.
  final String? Function()? leerPruefen;

  /// Weist eine Zahl ab, für die [zahlZuGross] gilt. Mit einem
  /// [BetragController] gilt das für den Betrag im Monat und im Jahr, damit ein
  /// Wechsel der Einheit nichts daran ändert.
  final bool begrenzt;

  final String einheit;

  /// Die Bezeichnung steht immer über dem Feld, auch wenn es leer ist. Mit
  /// einem [BetragController] gilt das ohnehin.
  final bool bezeichnungOben;

  /// Zeilen, über die die Erklärung umbrechen darf – für schmale Felder;
  /// ohne Angabe eine Zeile.
  final int? hilfeZeilen;

  /// Der Wert im Feld; `null`, wenn es leer oder unlesbar ist. Bei einem
  /// [BetragController] in dessen gespeicherter Einheit.
  static double? wert(TextEditingController controller) =>
      controller is BetragController ? controller.wert : zahlAusText(controller.text);

  // Geprüft wird der eingegebene Text, also in der Einheit der Eingabe.
  String? _pruefe(String? text) {
    final t = (text ?? '').trim();
    if (t.isEmpty) {
      final leer = leerPruefen;
      if (leer != null) return leer();
      return leerErlaubt ? null : unlesbarText;
    }
    if (begrenzt && _zuGross(t)) return zahlZuGrossText;
    final wert = zahlAusText(t);
    if (wert == null) return unlesbarText;
    if (wert < 0 && negativText != null) return negativText;
    return pruefen?.call(wert);
  }

  bool _zuGross(String text) {
    if (zahlZuGross(text)) return true;
    final c = controller;
    final wert = zahlAusText(text);
    if (c is! BetragController || wert == null) return false;
    // Im Jahr ist es das Zwölffache; die Eingabe im Jahr ist schon geprüft.
    return c.eingabe == Betragseinheit.monat && zahlZuGross(zahlText(wert * 12));
  }

  /// Die Hilfe unter einem Feld mit Umschalter: der gespeicherte Wert, solange
  /// die Eingabe in der anderen Einheit steht und etwas Lesbares im Feld steht.
  String? _hilfeMitUmschalter(BetragController c) {
    if (c.eingabe == c.gespeichert || c.text.trim().isEmpty) return hilfe;
    final wert = c.wert;
    if (wert == null) return hilfe;
    final einheit = c.gespeichert == Betragseinheit.monat ? 'im Monat' : 'im Jahr';
    return '= ${euro(wert)} $einheit';
  }

  Widget _feld({String? hilfe, Widget? umschalter}) => TextFormField(
        controller: controller,
        autofocus: autofocus,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: bezeichnung,
          suffixText: einheit,
          suffixIcon: umschalter,
          helperText: hilfe,
          helperMaxLines: hilfeZeilen,
          // Ein langer Fehler bricht in einem schmalen Feld um, statt mit „…“ zu enden.
          errorMaxLines: 2,
          // Mit Umschalter steht die Bezeichnung immer über dem Feld: Im leeren
          // Feld müsste sie sich sonst die Breite mit dem Knopf teilen und würde
          // gekürzt.
          floatingLabelBehavior:
              bezeichnungOben || umschalter != null ? FloatingLabelBehavior.always : null,
        ),
        validator: _pruefe,
      );

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c is! BetragController) return _feld(hilfe: hilfe);
    // Knopf und Hilfe folgen jeder Eingabe und jedem Wechsel.
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) => _feld(
        hilfe: _hilfeMitUmschalter(c),
        umschalter: TextButton.icon(
          onPressed: c.wechsle,
          icon: const Icon(Icons.swap_horiz, size: 18),
          label: Text(c.eingabe == Betragseinheit.monat ? 'pro Monat' : 'pro Jahr'),
        ),
      ),
    );
  }
}
