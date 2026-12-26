import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

/// Aktion eines Knopfs im [Dialograhmen]; gibt sie ein Future zurück, gilt
/// sie erst als fertig, wenn es endet.
typedef Dialogaktion = FutureOr<void> Function();

/// Rahmen eines Formulardialogs (Figma: „Dialog · Beleg bearbeiten“): Titel,
/// Formular und darunter die Knopfzeile. Links stehen „Löschen“ in Rot und
/// eine neutrale Nebenaktion wie „Betrag ändern ab …“, dahinter eine zweite –
/// alle optional, mit 8 px Abstand –, rechts „Abbrechen“ und der Hauptknopf. Reicht die Breite
/// nicht, rücken die linken Knöpfe untereinander.
///
/// Enter in einem einzeiligen Textfeld löst den Hauptknopf aus (siehe
/// [enterSpeichert]). Hauptknopf, „Löschen“ und Nebenaktionen teilen sich eine
/// Sperre: Solange eine ihrer Aktionen läuft, löst keine ein zweites Mal aus,
/// und „Abbrechen“ wirkt nicht. Läuft eine Aktion mit Future, erscheinen
/// außerdem alle Knöpfe gesperrt, und der Dialog schließt weder mit Escape
/// noch mit einem Klick daneben. Die Dialoge müssen dafür nichts tun.
class Dialograhmen extends StatefulWidget {
  const Dialograhmen({
    super.key,
    required this.titel,
    required this.formular,
    required this.kinder,
    required this.onSpeichern,
    this.onLoeschen,
    this.loeschenText = 'Löschen',
    this.speichernText = 'Speichern',
    this.nebenaktionText,
    this.onNebenaktion,
    this.zweiteNebenaktionText,
    this.onZweiteNebenaktion,
    this.breite = 480,
    this.aktionsabstand = 0,
    this.enterSpeichert = true,
    this.fusshinweis,
    this.abbrechenText = 'Abbrechen',
  });

  final String titel;
  final GlobalKey<FormState> formular;
  final List<Widget> kinder;
  final Dialogaktion? onSpeichern;
  final Dialogaktion? onLoeschen;
  final String loeschenText;

  /// Beschriftung des Hauptbuttons.
  final String speichernText;

  /// Beschriftung einer Nebenaktion links, die nichts löscht, z. B. „Probe
  /// senden“; ohne [onNebenaktion] ist sie ausgegraut.
  final String? nebenaktionText;
  final Dialogaktion? onNebenaktion;

  /// Eine zweite Nebenaktion hinter der ersten, mit derselben Sperre; ohne
  /// [onZweiteNebenaktion] ist sie ausgegraut.
  final String? zweiteNebenaktionText;
  final Dialogaktion? onZweiteNebenaktion;
  final double breite;

  /// Abstand zwischen den Reihen, wenn die linken Knöpfe umbrechen.
  final double aktionsabstand;

  /// Enter in einem einzeiligen Textfeld löst den Hauptbutton aus. Aus für
  /// Dialoge, deren Hauptaktion sich nicht zurücknehmen lässt.
  final bool enterSpeichert;

  /// Ein kurzer Satz links neben den Knöpfen, etwa was mit Einträgen ohne
  /// Wahl geschieht.
  final String? fusshinweis;

  /// Beschriftung des Knopfs links neben dem Hauptknopf; er schließt immer
  /// ohne Speichern.
  final String abbrechenText;

  /// Löst den Hauptknopf des Rahmens um [context] aus – über dieselbe Sperre
  /// wie Knopf und Enter. Für Felder, die Enter selbst auswerten.
  static void speichernAusloesen(BuildContext context) {
    final rahmen = context.findAncestorStateOfType<_DialograhmenState>();
    rahmen?._ausloesen(rahmen.widget.onSpeichern);
  }

  @override
  State<Dialograhmen> createState() => _DialograhmenState();
}

class _DialograhmenState extends State<Dialograhmen> {
  /// Eine Aktion läuft. Gesetzt wird sofort beim Auslösen und nicht erst mit
  /// dem nächsten Bild: Ein zweiter Klick oder Enter davor träfe sonst noch
  /// die alten Rückrufe und schriebe oder schlösse ein zweites Mal – ein
  /// zweites `pop` schlösse die Seite hinter dem Dialog. Die Sperre allein
  /// ändert nichts am Aussehen.
  bool _belegt = false;

  /// Eine Aktion mit Future läuft: Nur dann erscheinen die Knöpfe gesperrt.
  /// Eine synchrone Aktion ist mit dem nächsten Bild fertig – ein einzelnes
  /// graues Bild sähe nach einem Flackern aus, nicht nach Arbeit.
  bool _laeuft = false;

  ModalRoute<Object?>? _route;

  void _ausloesen(Dialogaktion? aktion) {
    if (aktion == null || _belegt) return;
    _belegt = true;
    final FutureOr<void> ergebnis;
    try {
      ergebnis = aktion();
    } catch (_) {
      _freigeben();
      rethrow;
    }
    if (ergebnis is Future<void>) {
      if (mounted) setState(() => _laeuft = true);
      unawaited(ergebnis.whenComplete(_freigeben));
    } else {
      // Ohne Future gilt die Aktion mit dem nächsten Bild als fertig; bis dahin
      // hat der Dialog seinen eigenen Zustand nachgezogen. Das Bild muss auch
      // kommen, wenn die Aktion selbst nichts neu zeichnet.
      WidgetsBinding.instance.addPostFrameCallback((_) => _freigeben());
      WidgetsBinding.instance.ensureVisualUpdate();
    }
  }

  void _freigeben() {
    if (!mounted || !_belegt) return;
    // Hat die Aktion den Dialog geschlossen, bleibt alles gesperrt, bis er
    // verschwunden ist.
    if (!(_route?.isActive ?? true)) return;
    _belegt = false;
    if (_laeuft) setState(() => _laeuft = false);
  }

  void _abbrechen() {
    if (_belegt) return;
    Navigator.of(context).pop();
  }

  KeyEventResult _taste(FocusNode knoten, KeyEvent ereignis) {
    if (!widget.enterSpeichert || ereignis is KeyUpEvent) return KeyEventResult.ignored;
    final taste = ereignis.logicalKey;
    if (taste != LogicalKeyboardKey.enter && taste != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    final tasten = HardwareKeyboard.instance;
    if (tasten.isControlPressed ||
        tasten.isAltPressed ||
        tasten.isShiftPressed ||
        tasten.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final feld = FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<EditableText>();
    // Mehrzeilige Felder brauchen Enter für den Umbruch; ein Feld mit eigenem
    // Abschluss (Vorschlagsliste) wertet die Taste selbst aus. Auf Knöpfen und
    // Auswahlfeldern tut Enter, was es dort immer tut.
    if (feld == null || feld.maxLines != 1 || feld.onSubmitted != null) {
      return KeyEventResult.ignored;
    }
    // Eine gehaltene Taste speichert nicht noch einmal; sie verpufft wie ein
    // Enter, während schon gespeichert wird.
    if (ereignis is KeyDownEvent) _ausloesen(widget.onSpeichern);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    _route = ModalRoute.of(context);
    final text = Theme.of(context).textTheme;
    final gesperrt = _laeuft;
    final onLoeschen = widget.onLoeschen;
    final onNebenaktion = widget.onNebenaktion;
    final onZweiteNebenaktion = widget.onZweiteNebenaktion;
    final onSpeichern = widget.onSpeichern;
    return PopScope(
      canPop: !gesperrt,
      child: Dialog(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: widget.breite),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Mass.abstand24),
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onKeyEvent: _taste,
              child: Form(
                key: widget.formular,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      widget.titel,
                      style: text.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
                    ),
                    const SizedBox(height: Mass.abstand24),
                    ...widget.kinder,
                    const SizedBox(height: Mass.abstand4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Wrap(
                            spacing: Mass.abstand8,
                            runSpacing: widget.aktionsabstand,
                            children: [
                              if (widget.fusshinweis case final fusshinweis?)
                                Text(
                                  fusshinweis,
                                  style: text.bodySmall?.copyWith(
                                    color: AppFarben.textSekundaer,
                                  ),
                                ),
                              if (onLoeschen != null)
                                TextButton(
                                  style: TextButton.styleFrom(
                                    foregroundColor: AppFarben.statusKritisch,
                                  ),
                                  onPressed: gesperrt ? null : () => _ausloesen(onLoeschen),
                                  child: Text(widget.loeschenText),
                                ),
                              if (widget.nebenaktionText != null)
                                TextButton(
                                  onPressed: gesperrt || onNebenaktion == null
                                      ? null
                                      : () => _ausloesen(onNebenaktion),
                                  child: Text(widget.nebenaktionText!),
                                ),
                              if (widget.zweiteNebenaktionText != null)
                                TextButton(
                                  onPressed: gesperrt || onZweiteNebenaktion == null
                                      ? null
                                      : () => _ausloesen(onZweiteNebenaktion),
                                  child: Text(widget.zweiteNebenaktionText!),
                                ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: gesperrt ? null : _abbrechen,
                          child: Text(widget.abbrechenText),
                        ),
                        const SizedBox(width: Mass.abstand8),
                        FilledButton(
                          onPressed: gesperrt || onSpeichern == null
                              ? null
                              : () => _ausloesen(onSpeichern),
                          child: Text(widget.speichernText),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Schließt nach dem Schreiben genau den Dialog um [context], mit [ergebnis].
/// Eine Auswahl oder ein Kalender, währenddessen geöffnet, liegt noch darüber
/// und geht mit zu; ein einfaches `pop` träfe nur sie, und der Dialog bliebe
/// trotz des Speicherns offen. Ist der Dialog schon zu, geschieht nichts –
/// sonst träfe es die Seite dahinter.
void schliesseDialog(BuildContext context, [Object? ergebnis]) {
  if (!context.mounted) return;
  final route = ModalRoute.of(context);
  if (route == null || !route.isActive) return;
  Navigator.of(context)
    ..popUntil((r) => identical(r, route))
    ..pop(ergebnis);
}

/// Erklärender Text über den Feldern eines Dialogs.
class Dialoghinweis extends StatelessWidget {
  const Dialoghinweis(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Mass.abstand20),
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
        ),
      );
}
