import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import '../termine/titelhinweis.dart';

/// Eine Spalte der [Datentabelle]. Ohne [breite] teilt sie sich den
/// restlichen Platz mit den anderen Spalten ohne feste Breite.
class Tabellenspalte {
  const Tabellenspalte(
    this.titel, {
    this.untertitel,
    this.breite,
    this.rechts = false,
    this.titelhinweis = false,
  });

  final String titel;

  /// Zweite, kleinere Zeile im Kopf, z. B. der Name der Person; die
  /// Kopfzeile braucht dafür eine `kopfhoehe` von 56.
  final String? untertitel;
  final double? breite;

  /// Rechtsbündig, für Beträge.
  final bool rechts;

  /// Ein gekürzter [titel] steht ganz im Tooltip – für Spalten, über denen ein
  /// Name steht.
  final bool titelhinweis;
}

/// Tabelle im Stil der Figma-Tabellen: Karte mit abgesetzter Kopfzeile und
/// durch Linien getrennten Zeilen. Wird das Fenster schmaler als
/// [mindestbreite], lässt sich die Tabelle waagerecht verschieben.
class Datentabelle extends StatefulWidget {
  const Datentabelle({
    super.key,
    required this.spalten,
    required this.zeilen,
    required this.zellen,
    this.onTap,
    this.kopf,
    this.kopfFest = false,
    this.zeilenhoehe = 56,
    this.kopfhoehe = 44,
    this.mindestbreite = 1040,
    this.spaltenabstand = Mass.abstand16,
    this.leerText = 'Keine Einträge',
    this.fussText,
    this.rollend = true,
    this.ersteSichtbareZeile = 0,
    this.hervorgehoben,
    this.hoeheVon,
    this.kopflinie = false,
  }) : assert(hoeheVon == null || !rollend, 'Eine rollende Tabelle hat gleich hohe Zeilen');

  final List<Tabellenspalte> spalten;

  /// Anzahl der Zeilen.
  final int zeilen;

  /// Liefert für eine Zeile je Spalte ein Widget.
  final List<Widget> Function(BuildContext context, int zeile) zellen;
  final ValueChanged<int>? onTap;

  /// Optionaler Bereich über der Kopfzeile, z. B. ein Kartentitel.
  final Widget? kopf;

  /// `true`: [kopf] steht über dem waagerechten Rollbereich und bricht in der
  /// sichtbaren Breite der Karte um; verschoben werden nur Kopfzeile und
  /// Zeilen. `false`: [kopf] rollt mit der Tabelle.
  final bool kopfFest;
  final double zeilenhoehe;
  final double kopfhoehe;
  final double mindestbreite;

  /// Abstand zwischen den Spalten; enger für Tabellen mit vielen Zahlenspalten.
  final double spaltenabstand;

  /// Text, wenn es keine Zeilen gibt.
  final String leerText;

  /// Text unter der letzten Zeile, im Stil des Leertexts; ohne Zeilen gilt
  /// nur [leerText].
  final String? fussText;

  /// `true`: Die Tabelle füllt den verfügbaren Platz, die Zeilen rollen in
  /// ihr. `false`: Sie ist so hoch wie ihr Inhalt, für Seiten, die als Ganzes
  /// rollen.
  final bool rollend;

  /// Zeile, die beim ersten Anzeigen oben steht (nur mit [rollend]).
  final int ersteSichtbareZeile;

  /// Zeilen mit abgesetztem Hintergrund, z. B. Summen (Figma: Art „Summe“).
  final bool Function(int zeile)? hervorgehoben;

  /// Höhe einer einzelnen Zeile statt [zeilenhoehe], für Zeilen, in denen mehr
  /// steht als in den übrigen (nur ohne [rollend]).
  final double Function(int zeile)? hoeheVon;

  /// Eine Linie unter der Kopfzeile – nötig, wenn die erste Zeile
  /// [hervorgehoben] ist und sonst mit ihr verschwömme.
  final bool kopflinie;

  @override
  State<Datentabelle> createState() => _DatentabelleState();
}

class _DatentabelleState extends State<Datentabelle> {
  late final _rollen = ScrollController(
    initialScrollOffset: widget.ersteSichtbareZeile * widget.zeilenhoehe,
  );
  final _waagrecht = ScrollController();

  @override
  void didUpdateWidget(Datentabelle alt) {
    super.didUpdateWidget(alt);
    // Verschwindet die letzte Zeile, während die Tabelle waagrecht gerollt
    // ist, stünden Kopf und Leertext abgeschnitten da: zurück an den Anfang.
    if (widget.zeilen == 0 && alt.zeilen > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _waagrecht.hasClients) _waagrecht.jumpTo(0);
      });
    }
  }

  @override
  void dispose() {
    _rollen.dispose();
    _waagrecht.dispose();
    super.dispose();
  }

  Widget _raster(List<Widget> zellen) {
    assert(zellen.length == widget.spalten.length, 'Je Spalte genau eine Zelle');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand20),
      child: Row(
        children: [
          for (final (i, spalte) in widget.spalten.indexed) ...[
            if (i > 0) SizedBox(width: widget.spaltenabstand),
            if (spalte.breite == null)
              Expanded(child: Align(alignment: Alignment.centerLeft, child: zellen[i]))
            else
              SizedBox(
                width: spalte.breite,
                child: Align(
                  alignment: spalte.rechts ? Alignment.centerRight : Alignment.centerLeft,
                  child: zellen[i],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _zeile(BuildContext context, int i) {
    final inhalt = Container(
      height: widget.hoeheVon?.call(i) ?? widget.zeilenhoehe,
      decoration: BoxDecoration(
        color: widget.hervorgehoben?.call(i) ?? false ? AppFarben.flaecheAbgesetzt : null,
        border: i == widget.zeilen - 1 && widget.fussText == null
            ? null
            : const Border(bottom: BorderSide(color: AppFarben.rahmenStandard)),
      ),
      child: _raster(widget.zellen(context, i)),
    );
    final onTap = widget.onTap;
    return onTap == null ? inhalt : InkWell(onTap: () => onTap(i), child: inhalt);
  }

  /// Der Titel einer Spalte ohne Untertitel.
  Widget _kopftext(Tabellenspalte spalte, TextStyle? stil) {
    final titel = Text(
      spalte.titel,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: stil,
    );
    return spalte.titelhinweis
        ? Titelhinweis(titel: spalte.titel, stil: stil, child: titel)
        : titel;
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final kopfstil = text.labelMedium?.copyWith(color: AppFarben.textSekundaer);

    Widget hinweis(String inhalt) => Padding(
          padding: const EdgeInsets.all(Mass.abstand32),
          child: Text(inhalt, style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer)),
        );

    final Widget zeilen;
    final fussText = widget.zeilen == 0 ? null : widget.fussText;
    if (widget.zeilen == 0) {
      zeilen = hinweis(widget.leerText);
    } else if (widget.rollend) {
      zeilen = Flexible(
        child: ListView.builder(
          controller: _rollen,
          shrinkWrap: true,
          itemExtent: widget.zeilenhoehe,
          itemCount: widget.zeilen,
          itemBuilder: _zeile,
        ),
      );
    } else {
      zeilen = Column(
        mainAxisSize: MainAxisSize.min,
        children: [for (var i = 0; i < widget.zeilen; i++) _zeile(context, i)],
      );
    }

    final kopfFest = widget.kopfFest && widget.kopf != null;
    final Widget tabelle = LayoutBuilder(
      builder: (context, grenzen) => SingleChildScrollView(
        controller: _waagrecht,
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: math.max(grenzen.maxWidth, widget.mindestbreite),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!kopfFest) ?widget.kopf,
              Container(
                height: widget.kopfhoehe,
                decoration: BoxDecoration(
                  color: AppFarben.flaecheAbgesetzt,
                  border: widget.kopflinie && widget.zeilen > 0
                      ? const Border(bottom: BorderSide(color: AppFarben.rahmenStandard))
                      : null,
                ),
                child: _raster([
                  for (final s in widget.spalten)
                    if (s.untertitel == null)
                      _kopftext(s, kopfstil)
                    else
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment:
                            s.rechts ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.titel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: kopfstil?.copyWith(color: AppFarben.textPrimaer),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            s.untertitel!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                          ),
                        ],
                      ),
                ]),
              ),
              zeilen,
              if (fussText != null) hinweis(fussText),
            ],
          ),
        ),
      ),
    );

    return Align(
      alignment: Alignment.topCenter,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: kopfFest
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  widget.kopf!,
                  if (widget.rollend) Flexible(child: tabelle) else tabelle,
                ],
              )
            : tabelle,
      ),
    );
  }
}
