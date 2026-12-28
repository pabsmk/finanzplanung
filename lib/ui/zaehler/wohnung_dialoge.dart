import 'dart:async';
import 'dart:math' as math;

import 'package:drift/drift.dart' show BooleanExpressionOperators, OrderingTerm;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/wohnungen_repository.dart';
import '../../domain/nebenkosten/nebenkostenbegriffe.dart';
import '../../domain/nebenkosten/quote.dart';
import '../../domain/nebenkosten/wohnung.dart';
import '../design/tokens.dart';
import '../jahresplan/posten_bezahlt_dialog.dart' show postenfehlerInsBild;
import '../termine/titelhinweis.dart';
import '../widgets/betragsfeld.dart';
import '../widgets/datentabelle.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularpruefung.dart';
import '../widgets/hinweisband.dart';
import '../widgets/infozeichen.dart';
import '../widgets/ohne_tastenwiederholung.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import 'nebenkosten_anbieter.dart' show abrechnungsangabenProvider;
import 'nebenkosten_dialoge.dart' show nichtGespeichert;
import 'wohnungen_anbieter.dart';

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Warum sich eine Wohnung noch nicht beenden lässt.
const einzugKuenftigText = 'Der Einzug liegt noch in der Zukunft. Ändere ihn zuerst.';

const _einzigeText = 'Die einzige Wohnung lässt sich nicht löschen.';

/// Ob der Einzug nach dem [stichtag] liegt. Dann gibt es keinen letzten Tag, der
/// weder vor dem Einzug noch nach heute läge.
bool einzugKuenftig(Wohnung wohnung, DateTime stichtag) =>
    wohnung.eingezogenAm?.isAfter(stichtag) ?? false;

/// Der Satz nach einem Fehler beim Lesen der Wohnungen.
String wohnungenNichtLesbar(Object fehler) => '$wohnungenUnlesbarText (${fehlerKurz(fehler)})';

void _melden(ScaffoldMessengerState melder, String text) => melder
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

// ---- Öffnen ----

class _Sperre {
  bool belegt = false;
}

/// Ob gerade für einen der Dialoge gelesen wird.
final _sperreProvider = Provider<_Sperre>((ref) => _Sperre());

/// Öffnet den Dialog, den [lies] nach dem Lesen liefert; ohne einen geschieht
/// nichts. Bis dahin steht noch nichts da, und ein Doppelklick öffnete zwei
/// übereinander – deshalb liest immer nur einer.
///
/// Geht er nicht auf, erfährt [melde] den Grund; ohne das erscheint er als
/// Meldung am unteren Rand.
Future<T?> _oeffne<T>(
  BuildContext context,
  ProviderContainer container,
  Future<Widget?> Function() lies, {
  ValueChanged<String>? melde,
}) async {
  final sperre = container.read(_sperreProvider);
  if (sperre.belegt) return null;
  final melder = ScaffoldMessenger.of(context);
  final sage = melde ?? (String text) => _melden(melder, text);
  final Widget? dialog;
  sperre.belegt = true;
  try {
    dialog = await lies();
  } on _NichtOeffnen catch (grund) {
    sage(grund.text);
    return null;
  } catch (fehler) {
    sage(wohnungenNichtLesbar(fehler));
    return null;
  } finally {
    sperre.belegt = false;
  }
  if (dialog == null || !context.mounted) return null;
  final inhalt = dialog;
  return showDialog<T>(context: context, builder: (_) => inhalt);
}

/// Der Dialog geht nicht auf; [text] sagt, warum.
class _NichtOeffnen implements Exception {
  const _NichtOeffnen(this.text);

  final String text;
}

/// Das Ergebnis von [lesen]; scheitert es, sagt [satz], was sich nicht lesen
/// ließ.
Future<T> _oderNichtOeffnen<T>(Future<T> lesen, String satz) async {
  try {
    return await lesen;
  } catch (fehler) {
    throw _NichtOeffnen('$satz (${fehlerKurz(fehler)})');
  }
}

/// Alle Wohnungen nach Position, frisch aus der Datenbank.
Future<List<Wohnung>> _liesAlle(AppDatenbank db) async =>
    wohnungenGeordnet([for (final z in await db.select(db.objekte).get()) wohnungAus(z)]);

/// Die Wohnung [id], wie sie jetzt gespeichert ist. Was der Aufrufer zeigt, kann
/// einen Augenblick älter sein.
Wohnung _jetzt(List<Wohnung> alle, int id) =>
    alle.where((w) => w.id == id).firstOrNull ??
    (throw _NichtOeffnen('${const WohnungFehlt()}'));

/// Öffnet „Wohnung oder Haus anlegen“, mit [bisher] „Wohnung bearbeiten“.
/// Liefert die id einer neu angelegten Wohnung; das Modul zeigt sie dann, ohne
/// sich das zu merken.
Future<int?> zeigeWohnung(BuildContext context, WidgetRef ref, {Wohnung? bisher}) =>
    _zeigeWohnung(context, bisher: bisher);

Future<int?> _zeigeWohnung(
  BuildContext context, {
  Wohnung? bisher,
  ValueChanged<String>? melde,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final neu = await _oeffne<int>(context, container, () async {
    final alle = await _liesAlle(container.read(datenbankProvider));
    return _WohnungDialog(alle: alle, bisher: bisher == null ? null : _jetzt(alle, bisher.id));
  }, melde: melde);
  if (neu != null) container.read(wohnungsspeicherProvider.notifier).zeige(neu);
  return neu;
}

/// Öffnet die Liste aller Wohnungen und Häuser.
Future<void> zeigeWohnungenVerwalten(BuildContext context, WidgetRef ref) =>
    showDialog<void>(context: context, builder: (_) => const _VerwaltenDialog());

/// Öffnet „Wohnung beenden“. Liegt der Einzug noch in der Zukunft, geschieht
/// nichts: Kein Tag käme in Frage.
Future<void> zeigeWohnungBeenden(BuildContext context, WidgetRef ref, Wohnung wohnung) =>
    _zeigeBeenden(context, wohnung);

Future<void> _zeigeBeenden(
  BuildContext context,
  Wohnung wohnung, {
  ValueChanged<String>? melde,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  await _oeffne<void>(context, container, () async {
    final alle = await _liesAlle(container.read(datenbankProvider));
    final jetzt = _jetzt(alle, wohnung.id);
    if (jetzt.istBeendet) throw const _NichtOeffnen('Die Wohnung ist schon beendet.');
    if (einzugKuenftig(jetzt, container.read(stichtagProvider))) return null;
    return _BeendenDialog(
      wohnung: jetzt,
      alle: alle,
      zaehler: await _oderNichtOeffnen(
        _laufendeZaehler(container.read(datenbankProvider), jetzt.id),
        'Die Zähler ließen sich nicht lesen.',
      ),
    );
  }, melde: melde);
}

/// Fragt, ob die Wohnung gelöscht werden soll, und löscht sie. Hängt noch etwas
/// an ihr, nennt der Dialog das und führt stattdessen zum Beenden.
Future<void> zeigeWohnungLoeschen(BuildContext context, WidgetRef ref, Wohnung wohnung) =>
    _zeigeLoeschen(context, wohnung);

Future<void> _zeigeLoeschen(
  BuildContext context,
  Wohnung wohnung, {
  ValueChanged<String>? melde,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final beenden = await _oeffne<bool>(context, container, () async {
    final alle = await _liesAlle(container.read(datenbankProvider));
    final verweise = await _oderNichtOeffnen(
      _ersterStand(container.read(wohnungenRepositoryProvider).beobachteVerweise()),
      'Was daran eingetragen ist, ließ sich nicht lesen.',
    );
    return _LoeschenDialog(
      wohnung: _jetzt(alle, wohnung.id),
      alle: alle,
      verweise: verweise[wohnung.id] ?? const Wohnungsverweise(),
    );
  }, melde: melde);
  if (beenden == true && context.mounted) await _zeigeBeenden(context, wohnung, melde: melde);
}

/// Die Zähler und Vorräte der Wohnung [id], die noch nicht abgeschlossen sind.
Future<List<ZaehlerZeile>> _laufendeZaehler(AppDatenbank db, int id) =>
    (db.select(db.zaehler)
          ..where((z) => z.objektId.equals(id) & z.abgeschlossenAm.isNull())
          ..orderBy([(z) => OrderingTerm(expression: z.id)]))
        .get();

/// Was [strom] als Erstes liefert, ohne auf sein Ende zu warten.
Future<T> _ersterStand<T>(Stream<T> strom) {
  final fertig = Completer<T>();
  late final StreamSubscription<T> abo;
  abo = strom.listen(
    (wert) {
      if (fertig.isCompleted) return;
      fertig.complete(wert);
      unawaited(abo.cancel());
    },
    onError: (Object fehler, StackTrace spur) {
      if (fertig.isCompleted) return;
      fertig.completeError(fehler, spur);
      unawaited(abo.cancel());
    },
  );
  return fertig.future;
}

/// Zeigt das Modul gerade nur vorübergehend die Wohnung [id], gilt danach wieder
/// die gemerkte.
void _vergissWahl(WidgetRef ref, int id) {
  if (ref.read(wohnungsspeicherProvider) == '$id') {
    ref.read(wohnungsspeicherProvider.notifier).vergiss();
  }
}

// ---- Bausteine ----

/// Der Fehler des letzten Versuchs.
class _Fehlerband extends StatelessWidget {
  const _Fehlerband(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Hinweisband(typ: StatusTyp.kritisch, text: text);
}

/// Kleiner Satz in der Nebenfarbe.
class _Kleintext extends StatelessWidget {
  const _Kleintext(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer),
      );
}

/// Überschrift eines Abschnitts im Dialog, wenn nötig mit einem [info]-Zeichen
/// dahinter.
class _Abschnitt extends StatelessWidget {
  const _Abschnitt(this.text, {this.info});

  final String text;
  final String? info;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Flexible(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                text,
                style: Theme.of(context)
                    .textTheme
                    .labelLarge
                    ?.copyWith(color: AppFarben.textPrimaer),
              ),
            ),
          ),
          if (info case final info?) Infozeichen(info),
        ],
      );
}

/// Zwei Felder nebeneinander, oben bündig: Ein Fehler unter dem einen verschiebt
/// das andere nicht.
class _Feldpaar extends StatelessWidget {
  const _Feldpaar(this.links, this.rechts);

  final Widget links;
  final Widget rechts;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: links),
          const SizedBox(width: Mass.abstand16),
          Expanded(child: rechts),
        ],
      );
}

/// Wie hoch die Zeilen mit Kästchen und Auswahlpunkten sind.
enum _Zeilenart {
  /// 32 je Zeile, der Text beginnt bei 32.
  eng(hoehe: 32, dichte: VisualDensity(horizontal: -4, vertical: -4)),

  /// 44 je Zeile, der Text beginnt bei 56 – wie in den Rückfragen.
  weit(hoehe: 44, dichte: VisualDensity.standard);

  const _Zeilenart({required this.hoehe, required this.dichte});

  final double hoehe;
  final VisualDensity dichte;
}

/// Gibt den Kästchen und Auswahlpunkten darin die Maße der [art].
class _Schalterzeile extends StatelessWidget {
  const _Schalterzeile({required this.art, this.info, required this.child});

  final _Zeilenart art;

  /// Text eines Infozeichens hinter der Zeile. Es gehört nicht zum Schalter: Ein
  /// Klick darauf schaltet nichts um.
  final String? info;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Kästchen und Punkt selbst richten sich nur nach dem Thema, nicht nach der
    // Dichte der Zeile.
    final thema = Theme.of(context);
    final zeile = Theme(
      data: thema.copyWith(
        visualDensity: art.dichte,
        checkboxTheme: thema.checkboxTheme.copyWith(visualDensity: art.dichte),
      ),
      child: ListTileTheme.merge(
        minTileHeight: art.hoehe,
        minVerticalPadding: 0,
        minLeadingWidth: 24,
        horizontalTitleGap: Mass.abstand16,
        child: child,
      ),
    );
    if (info == null) return zeile;
    return Row(
      children: [Flexible(child: IntrinsicWidth(child: zeile)), Infozeichen(info!)],
    );
  }
}

/// Die Beschriftung eines Kästchens oder Auswahlpunkts.
Widget _schaltertext(BuildContext context, String text, {bool gesperrt = false}) => Text(
      text,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: gesperrt ? AppFarben.textTertiaer : AppFarben.textPrimaer,
          ),
    );

class _Kaestchen extends StatelessWidget {
  const _Kaestchen({
    required this.text,
    required this.wert,
    required this.onChanged,
    this.art = _Zeilenart.eng,
    this.info,
  });

  final String text;
  final bool wert;

  /// `null`: gesperrt.
  final ValueChanged<bool>? onChanged;
  final _Zeilenart art;
  final String? info;

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    return _Schalterzeile(
      art: art,
      info: info,
      child: CheckboxListTile(
        value: wert,
        onChanged: onChanged == null ? null : (v) => onChanged(v ?? false),
        title: _schaltertext(context, text, gesperrt: onChanged == null),
        controlAffinity: ListTileControlAffinity.leading,
        contentPadding: EdgeInsets.zero,
        dense: true,
        visualDensity: art.dichte,
      ),
    );
  }
}

/// Eine Auswahl aus Punkten untereinander.
class _Auswahlpunkte<T extends Object> extends StatelessWidget {
  const _Auswahlpunkte({
    required this.wert,
    required this.punkte,
    required this.onChanged,
    this.art = _Zeilenart.eng,
    this.gesperrt,
    this.info,
  });

  final T wert;
  final List<(T, String)> punkte;
  final ValueChanged<T> onChanged;
  final _Zeilenart art;

  /// Dieser Punkt lässt sich nicht wählen.
  final T? gesperrt;

  /// Text eines Infozeichens hinter dem gewählten Punkt.
  final ({T bei, String text})? info;

  @override
  Widget build(BuildContext context) => RadioGroup<T>(
        groupValue: wert,
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (w, text) in punkte)
              _Schalterzeile(
                art: art,
                info: info?.bei == w && wert == w ? info?.text : null,
                child: RadioListTile<T>(
                  value: w,
                  enabled: w != gesperrt,
                  title: _schaltertext(context, text, gesperrt: w == gesperrt),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  visualDensity: art.dichte,
                ),
              ),
          ],
        ),
      );
}

/// Ein Eintrag im Menü einer Wohnung. Ohne [aktion] ist er ausgegraut; [grund]
/// steht dann als Tooltip daran.
class Wohnungsaktion {
  const Wohnungsaktion(this.text, this.aktion, {this.grund});

  final String text;
  final VoidCallback? aktion;
  final String? grund;
}

/// Der Menüknopf einer Wohnung mit seinen Aktionen.
///
/// Der Knopf hat einen eigenen Fokusknoten, damit die Pfeiltasten von ihm aus
/// ins Menü führen und der Fokus zu ihm zurückkehrt. Knopf und Einträge wirken
/// nur auf einen neuen Tastendruck: Die noch gehaltene Eingabetaste, mit der
/// ein Dialog bestätigt wurde, öffnete sonst gleich den nächsten.
class Wohnungsmenue extends StatefulWidget {
  const Wohnungsmenue({
    super.key,
    required this.name,
    required this.aktionen,
    this.breite = 216,
    this.grundDaneben = false,
    this.gesperrt = false,
  });

  final String name;

  /// Der erste ist nie ausgegraut: Auf ihm steht nach dem Öffnen der Fokus.
  final List<Wohnungsaktion> aktionen;
  final double breite;

  /// Der Grund an einem grauen Eintrag steht links neben dem Menü statt
  /// darunter, wo er den nächsten Eintrag verdeckte.
  final bool grundDaneben;
  final bool gesperrt;

  @override
  State<Wohnungsmenue> createState() => _WohnungsmenueState();
}

class _WohnungsmenueState extends State<Wohnungsmenue> {
  final _knopf = FocusNode(debugLabel: 'Weitere Aktionen');
  final _erste = FocusNode(debugLabel: 'Erste weitere Aktion');

  @override
  void dispose() {
    _knopf.dispose();
    _erste.dispose();
    super.dispose();
  }

  Offset _links(TooltipPositionContext lage) => Offset(
        math.max(
          Mass.abstand8,
          lage.target.dx - lage.targetSize.width / 2 - Mass.abstand8 - lage.tooltipSize.width,
        ),
        lage.target.dy - lage.tooltipSize.height / 2,
      );

  Widget _eintrag(int i, Wohnungsaktion a) {
    final knopf = MenuItemButton(
      focusNode: i == 0 ? _erste : null,
      style: ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(widget.breite, 48))),
      onPressed: a.aktion,
      child: Text(a.text),
    );
    final grund = a.aktion == null ? a.grund : null;
    return OhneTastenwiederholung(
      child: grund == null
          ? knopf
          : Tooltip(
              message: grund,
              positionDelegate: widget.grundDaneben ? _links : null,
              child: knopf,
            ),
    );
  }

  @override
  Widget build(BuildContext context) => MenuAnchor(
        childFocusNode: _knopf,
        // Rechtsbündig unter dem Knopf.
        alignmentOffset: Offset(-widget.breite, 0),
        style: const MenuStyle(alignment: AlignmentDirectional.bottomEnd),
        // Ohne das liefen die Pfeiltasten am offenen Menü vorbei.
        onOpen: () => WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _erste.requestFocus();
        }),
        builder: (context, menue, _) => OhneTastenwiederholung(
          child: IconButton(
            focusNode: _knopf,
            tooltip: 'Weitere Aktionen',
            icon: Icon(
              Icons.more_vert,
              size: 20,
              semanticLabel: 'Weitere Aktionen für ${widget.name}',
            ),
            onPressed: widget.gesperrt
                ? null
                : () => menue.isOpen ? menue.close() : menue.open(),
          ),
        ),
        menuChildren: [for (final (i, a) in widget.aktionen.indexed) _eintrag(i, a)],
      );
}

// ---- Anlegen und bearbeiten ----

const _nutzungssatz = 'Entscheidend ist, ob ihr mietet oder ob euch die Wohnung gehört. Eine '
    'gemietete Eigentumswohnung ist „Gemietet“.';
const _einzugshilfe =
    'Ohne eingetragene Abrechnung rechnet die App daraus den ersten Zeitraum.';
const _pauschaleInfo = 'Bei einer Pauschale gibt es keine jährliche Abrechnung. Eine Erhöhung '
    'setzt eine Vereinbarung im Mietvertrag und eine begründete Erklärung in Textform voraus.';
const _anteilInfo = 'Gerechnet wird mit eurem Anteil, und zwar nur im Verhältnis unter euch '
    'Eigentümern. Habt ihr etwas anderes vereinbart, trag die vereinbarte Quote ein.';
const _meaSatz =
    'Danach werden Kosten im Haus verteilt. Das ist nicht euer Anteil an der Wohnung.';
const _meaInfo = 'Ohne andere Regelung gelten die Miteigentumsanteile laut Grundbuch; '
    'Teilungserklärung oder Beschluss können etwas anderes bestimmen. Bei baulichen '
    'Veränderungen übernimmst du den Betrag aus der Abrechnung.';
const _hauptsaechlichInfo = 'Wohngeld knüpft an deinen Lebensmittelpunkt an, das Melderecht an '
    'die vorwiegend benutzte Wohnung. Die Angaben hier sind nur Bezeichnungen in der App und '
    'ändern weder Meldung noch Bescheid.';
const _nichtSelbstSatz = 'Für diese Wohnung hält die App nichts nach § 35a fest, weil ihr dort '
    'nicht selbst wohnt. Miteigentum allein reicht dafür nicht.';
const _offene35aSatz = 'Nicht festgehaltene § 35a-Beträge dieser Wohnung zählen dann nicht mehr. '
    'Halte sie vorher fest, wenn ihr in der Zeit dort gewohnt habt.';
const _abrechnungenUnlesbar =
    'Die Abrechnungen ließen sich nicht lesen. Deshalb ist nichts gespeichert.';

const _nichtPositiv = 'Der Wert muss größer als 0 sein';
const _beideOderKeine = 'Trag beide Werte ein oder lass beide leer';

/// Wem die Wohnung gehört.
enum _Anteil { ganz, haelfte, anderer }

/// Eine Zahl im Feld mit dem Wert, aus dem sie entstanden ist: Das Feld zeigt
/// höchstens sechs Nachkommastellen, gespeichert können es mehr sein. Solange
/// der Text derselbe ist, gilt der gespeicherte Wert.
class _Zahl extends TextEditingController {
  factory _Zahl(double? gespeichert) =>
      _Zahl._(gespeichert, gespeichert == null ? '' : zahlGenau(gespeichert));

  _Zahl._(this._gespeichert, this._anfang) : super(text: _anfang);

  final double? _gespeichert;
  final String _anfang;

  double? get wert => text == _anfang ? _gespeichert : zahlAusText(text);
}

class _WohnungDialog extends ConsumerStatefulWidget {
  const _WohnungDialog({required this.alle, this.bisher});

  final List<Wohnung> alle;
  final Wohnung? bisher;

  @override
  ConsumerState<_WohnungDialog> createState() => _WohnungDialogState();
}

class _WohnungDialogState extends ConsumerState<_WohnungDialog> {
  final _formular = GlobalKey<FormState>();
  final _fehlerstelle = GlobalKey();

  late List<Wohnung> _alle = widget.alle;
  late Wohnung? _bisher = widget.bisher;

  late Wohnform _nutzung = widget.bisher?.nutzung ?? Wohnform.miete;
  late final _name = TextEditingController(text: widget.bisher?.name ?? _vorschlag());
  late final _flaeche = _Zahl(widget.bisher?.wohnflaeche);
  late final _personen = TextEditingController(text: '${widget.bisher?.personen ?? ''}');
  late final _einzug = DatumController(
    text: switch (widget.bisher?.eingezogenAm) { null => '', final tag => datumText(tag) },
    art: Datumsart.frei,
  );
  late bool _pauschale = widget.bisher?.pauschale ?? false;

  late final double? _quoteAnfang = widget.bisher?.wirksameQuote;
  late final _Anteil _anteilAnfang = switch (_quoteAnfang) {
    null => _Anteil.ganz,
    final q when (q - 0.5).abs() < 1e-9 => _Anteil.haelfte,
    _ => _Anteil.anderer,
  };
  late _Anteil _anteil = _anteilAnfang;
  late final _teilAnfang = _anteilAnfang == _Anteil.anderer
      ? quotenfelder(_quoteAnfang!)
      : (eigen: '', gesamt: '');
  late final _teil = TextEditingController(text: _teilAnfang.eigen);
  late final _ganzes = TextEditingController(text: _teilAnfang.gesamt);

  late final _meaEigen = _Zahl(widget.bisher?.meaEigen);
  late final _meaGesamt = _Zahl(widget.bisher?.meaGesamt);

  late bool _selbst = widget.bisher?.selbstBewohnt ?? true;
  late bool _hauptsaechlich = widget.bisher != null &&
      hauptsaechlicheWohnung(widget.alle)?.id == widget.bisher!.id;

  /// Wer selbst einen Namen getippt hat, bekommt keinen Vorschlag mehr.
  var _nameGetippt = false;
  String? _fehler;

  @override
  void initState() {
    super.initState();
    if (widget.bisher == null) _markiereName();
  }

  @override
  void dispose() {
    for (final c in [
      _name, _flaeche, _personen, _einzug, _teil, _ganzes, _meaEigen, _meaGesamt, //
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String _vorschlag() => namensvorschlag(_nutzung, [for (final w in _alle) w.name]);

  void _markiereName() =>
      _name.selection = TextSelection(baseOffset: 0, extentOffset: _name.text.length);

  void _waehleNutzung(Wohnform? nutzung) {
    if (nutzung == null) return;
    setState(() {
      _nutzung = nutzung;
      if (widget.bisher != null || _nameGetippt) return;
      _name.text = _vorschlag();
      _markiereName();
    });
  }

  // ---- Prüfen ----

  String? _pruefeName(String? text) {
    final name = (text ?? '').trim();
    if (name.isEmpty) return 'Pflichtfeld';
    final andere = nameVergeben(name, _alle, ausser: _bisher?.id);
    if (andere == null) return null;
    return 'Diesen Namen gibt es schon${andere.istBeendet ? ' (beendet)' : ''}';
  }

  /// Nur Dezimalziffern: „0x10“ läse Dart sonst als 16.
  static int? _ganzeZahl(String text) => int.tryParse(text.trim(), radix: 10);

  String? _pruefePersonen(String? text) {
    final t = (text ?? '').trim();
    if (t.isEmpty) return null;
    if (zahlZuGross(t)) return zahlZuGrossText;
    final zahl = _ganzeZahl(t);
    return zahl == null || zahl < 1 ? 'Ganze Zahl ab 1' : null;
  }

  String? _pruefeEinzug(DateTime tag) {
    final letzter = _bisher?.beendetAm;
    return letzter != null && tag.isAfter(letzter)
        ? 'Spätestens der ${datumText(letzter)}, der letzte Tag'
        : null;
  }

  String? _pruefeTeil(double teil) {
    // Ein winziger gespeicherter Anteil erscheint im Feld als 0.
    if (_anteilUnberuehrt) return null;
    if (teil <= 0) return _nichtPositiv;
    final ganzes = zahlAusText(_ganzes.text);
    if (ganzes == null || ganzes <= 0) return null;
    if (teil > ganzes) return 'Höchstens so viel wie das Ganze';
    // Ein Teil, von dem beim Teilen nichts übrig bleibt.
    return quoteAus(teil, ganzes) == null ? _nichtPositiv : null;
  }

  String? _pruefeEigene(double _) {
    final eigen = _meaEigen.wert!;
    if (eigen <= 0) return _nichtPositiv;
    final gesamt = _meaGesamt.wert;
    return gesamt != null && gesamt > 0 && eigen > gesamt ? 'Höchstens der Gesamtwert' : null;
  }

  static String? _ueberNull(double? wert) => (wert ?? 0) > 0 ? null : _nichtPositiv;

  // ---- Speichern ----

  /// Dann gilt der gespeicherte Anteil weiter, auch wenn die Felder ihn nur
  /// gerundet zeigen.
  bool get _anteilUnberuehrt =>
      _anteil == _anteilAnfang &&
      _teil.text == _teilAnfang.eigen &&
      _ganzes.text == _teilAnfang.gesamt;

  double? get _quote {
    if (_anteilUnberuehrt) return _quoteAnfang;
    return switch (_anteil) {
      _Anteil.ganz => null,
      _Anteil.haelfte => 0.5,
      _Anteil.anderer => quoteAus(zahlAusText(_teil.text), zahlAusText(_ganzes.text)),
    };
  }

  Wohnungseingabe _eingabe() => Wohnungseingabe(
        name: _name.text,
        nutzung: _nutzung,
        wohnflaeche: _flaeche.wert,
        personen: _ganzeZahl(_personen.text),
        quote: _quote,
        meaEigen: _meaEigen.wert,
        meaGesamt: _meaGesamt.wert,
        selbstBewohnt: _selbst,
        hauptsaechlich: _hauptsaechlich,
        pauschale: _pauschale,
        eingezogenAm: _einzug.datum(ref),
      ).bereinigt();

  void _zeigeFehler(String text) {
    if (!mounted) return;
    setState(() => _fehler = text);
    postenfehlerInsBild(_fehlerstelle);
  }

  /// Liest den gespeicherten Stand neu: Danach richten sich die Prüfung des
  /// Namens, der letzte Tag und was sich überhaupt ändert.
  Future<void> _lies() async {
    final alle = await _liesAlle(ref.read(datenbankProvider));
    final id = widget.bisher?.id;
    final jetzt = id == null
        ? null
        : alle.where((w) => w.id == id).firstOrNull ?? (throw const WohnungFehlt());
    if (!mounted) return;
    setState(() {
      _alle = alle;
      _bisher = jetzt;
      // Inzwischen beendet: Das Kästchen ist gesperrt, der Haken ließe sich
      // nicht mehr wegnehmen.
      if (jetzt?.istBeendet ?? false) _hauptsaechlich = false;
    });
  }

  Future<void> _speichern() async {
    setState(() => _fehler = null);
    try {
      await _lies();
      if (!mounted || !formularGueltig(_formular)) return;
      final eingabe = _eingabe();
      final repo = ref.read(wohnungenRepositoryProvider);
      final bisher = _bisher;
      if (bisher == null) {
        final id = await repo.anlegen(eingabe);
        if (mounted) schliesseDialog(context, id);
        return;
      }
      final auch = await _abrechnungenDazu(bisher, eingabe);
      if (auch == null || !mounted) return;
      await repo.aendern(bisher.id, eingabe, auchAbrechnungen: auch);
      if (mounted) schliesseDialog(context);
    } on WohnungsnameVergeben {
      // Seit dem Lesen hat jemand den Namen vergeben.
      await _nameInzwischenVergeben();
    } catch (fehler) {
      _zeigeFehler(nichtGespeichert(fehler));
    }
  }

  Future<void> _nameInzwischenVergeben() async {
    try {
      await _lies();
      if (mounted) formularGueltig(_formular);
    } catch (fehler) {
      _zeigeFehler(nichtGespeichert(fehler));
    }
  }

  /// Die Abrechnungen, die die geänderten Angaben mit übernehmen; `null`: Es wird
  /// nicht gespeichert, weil die Rückfrage abgebrochen ist oder sich nicht sagen
  /// lässt, ob sie nötig wäre.
  Future<List<int>?> _abrechnungenDazu(Wohnung bisher, Wohnungseingabe eingabe) async {
    final aenderung = wohnungsaenderung(bisher, eingabe);
    if (aenderung.leer) return const [];
    final angaben = ref.read(abrechnungsangabenProvider(bisher.id));
    if (angaben.isLoading || angaben.hasError || !angaben.hasValue) {
      _zeigeFehler(_abrechnungenUnlesbar);
      return null;
    }
    final juengste = juengsteAbrechnungen(angaben.requireValue);
    if (!juengste.any(aenderung.aendert)) return const [];
    final auch = await frageAuchAbrechnung(
      context,
      gattung: eingabe.nutzung == Wohnform.eigenheim ? 'Haus' : 'Wohnung',
      abrechnungen: juengste,
      hindernis: juengste
          .map((a) => uebernahmehindernis(a, aenderung, mitName: juengste.length > 1))
          .nonNulls
          .firstOrNull,
    );
    if (auch == null) return null;
    return [
      if (auch)
        for (final a in juengste) a.id,
    ];
  }

  // ---- Aufbau ----

  List<Widget> _nebenkosten() => [
        const _Abschnitt('Nebenkosten'),
        const SizedBox(height: Mass.abstand4),
        _Auswahlpunkte<bool>(
          wert: _pauschale,
          punkte: const [
            (false, 'Vorauszahlung mit Abrechnung'),
            (true, 'Pauschale ohne Abrechnung'),
          ],
          info: (bei: true, text: _pauschaleInfo),
          onChanged: (v) => setState(() => _pauschale = v),
        ),
        const SizedBox(height: Mass.abstand12),
      ];

  List<Widget> _eigentum() => [
        _Abschnitt('Wem gehört es?', info: _anteil == _Anteil.ganz ? null : _anteilInfo),
        const SizedBox(height: Mass.abstand4),
        _Auswahlpunkte<_Anteil>(
          wert: _anteil,
          punkte: const [
            (_Anteil.ganz, 'Uns ganz'),
            (_Anteil.haelfte, 'Zur Hälfte'),
            (_Anteil.anderer, 'Anderer Anteil'),
          ],
          onChanged: (v) => setState(() => _anteil = v),
        ),
        if (_anteil == _Anteil.anderer) ...[
          const SizedBox(height: Mass.abstand12),
          _Feldpaar(
            Betragsfeld(
              controller: _teil,
              bezeichnung: 'Unser Teil',
              einheit: '',
              begrenzt: true,
              negativText: _nichtPositiv,
              pruefen: _pruefeTeil,
            ),
            Betragsfeld(
              controller: _ganzes,
              bezeichnung: 'von insgesamt',
              einheit: '',
              begrenzt: true,
              negativText: _nichtPositiv,
              pruefen: _ueberNull,
            ),
          ),
          const SizedBox(height: Mass.abstand20),
        ] else
          const SizedBox(height: Mass.abstand12),
      ];

  List<Widget> _anteile() {
    String? leer(_Zahl andere) => andere.text.trim().isEmpty ? null : _beideOderKeine;
    return [
      const _Abschnitt('Miteigentumsanteile', info: _meaInfo),
      const SizedBox(height: Mass.abstand12),
      _Feldpaar(
        Betragsfeld(
          controller: _meaEigen,
          bezeichnung: 'Eigene Anteile',
          einheit: '',
          begrenzt: true,
          negativText: _nichtPositiv,
          leerPruefen: () => leer(_meaGesamt),
          pruefen: _pruefeEigene,
        ),
        Betragsfeld(
          controller: _meaGesamt,
          bezeichnung: 'Anteile gesamt',
          einheit: '',
          begrenzt: true,
          negativText: _nichtPositiv,
          leerPruefen: () => leer(_meaEigen),
          pruefen: (_) => _ueberNull(_meaGesamt.wert),
        ),
      ),
      const SizedBox(height: Mass.abstand4),
      const _Kleintext(_meaSatz),
      const SizedBox(height: Mass.abstand16),
    ];
  }

  List<Widget> _bewohnt() {
    final beendet = _bisher?.istBeendet ?? false;
    final bisherige = hauptsaechlicheWohnung(_alle);
    final zweiteZeile = switch (null) {
      _ when !_selbst => 'Nur möglich, wenn ihr dort selbst wohnt.',
      _ when beendet => 'Nur bei einer laufenden Wohnung.',
      _ when bisherige != null && bisherige.id != _bisher?.id =>
        'Bisher ist es „${bisherige.name}“.',
      _ => null,
    };
    return [
      _Kaestchen(
        text: 'Hier wohnen wir selbst',
        wert: _selbst,
        onChanged: (v) => setState(() {
          _selbst = v;
          if (!v) _hauptsaechlich = false;
        }),
      ),
      _Kaestchen(
        text: 'Hier wohnen wir hauptsächlich',
        wert: _hauptsaechlich,
        info: _hauptsaechlichInfo,
        onChanged:
            !_selbst || beendet ? null : (v) => setState(() => _hauptsaechlich = v),
      ),
      if (zweiteZeile != null)
        Padding(
          padding: const EdgeInsets.only(left: Mass.abstand32),
          child: _Kleintext(zweiteZeile),
        ),
      if (!_selbst) ...[
        const SizedBox(height: Mass.abstand8),
        const _Kleintext(_nichtSelbstSatz),
      ],
      SizedBox(height: zweiteZeile == null ? Mass.abstand16 : Mass.abstand20),
    ];
  }

  /// Ob es Beträge nach § 35a gibt, die mit dem Ausschalten von „selbst“ aus der
  /// Steuer fallen; auch, wenn sich das nicht lesen lässt.
  bool _offeneBetraege() {
    final bisher = widget.bisher;
    if (bisher == null) return false;
    final angaben = ref.watch(abrechnungsangabenProvider(bisher.id));
    if (_selbst || !bisher.selbstBewohnt) return false;
    return angaben.hasError || (angaben.value?.any((a) => a.offene35a) ?? false);
  }

  @override
  Widget build(BuildContext context) {
    final bisher = widget.bisher;
    final thema = Theme.of(context);
    final offen = _offeneBetraege();
    return Theme(
      // Alle Bezeichnungen stehen oben: So sind auch in leeren Feldern die Einheit
      // und die Form des Datums zu sehen.
      data: thema.copyWith(
        inputDecorationTheme: thema.inputDecorationTheme
            .copyWith(floatingLabelBehavior: FloatingLabelBehavior.always),
      ),
      child: Dialograhmen(
        titel: bisher == null
            ? 'Wohnung oder Haus anlegen'
            : '${bisher.gattung} bearbeiten',
        formular: _formular,
        breite: 608,
        onSpeichern: _speichern,
        kinder: [
          _Feldpaar(
            TextFormField(
              controller: _name,
              autofocus: bisher == null,
              onChanged: (_) => _nameGetippt = true,
              decoration: const InputDecoration(labelText: 'Name', errorMaxLines: 2),
              validator: _pruefeName,
            ),
            DropdownButtonFormField<Wohnform>(
              isExpanded: true,
              icon: _pfeil,
              initialValue: _nutzung,
              decoration: const InputDecoration(labelText: 'Nutzung'),
              items: [
                for (final w in Wohnform.values)
                  DropdownMenuItem(value: w, child: Text(w.nutzung)),
              ],
              onChanged: _waehleNutzung,
            ),
          ),
          const SizedBox(height: Mass.abstand4),
          const _Kleintext(_nutzungssatz),
          const SizedBox(height: Mass.abstand20),
          _Feldpaar(
            Betragsfeld(
              controller: _flaeche,
              bezeichnung: 'Wohnfläche',
              einheit: 'm²',
              leerErlaubt: true,
              begrenzt: true,
              negativText: _nichtPositiv,
              pruefen: (_) => _ueberNull(_flaeche.wert),
            ),
            TextFormField(
              controller: _personen,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Personen im Haushalt',
                errorMaxLines: 2,
              ),
              validator: _pruefePersonen,
            ),
          ),
          const SizedBox(height: Mass.abstand20),
          _Feldpaar(
            DatumFeld(
              controller: _einzug,
              bezeichnung: 'Eingezogen am',
              kalenderStart: ref.watch(stichtagProvider),
              pruefen: _pruefeEinzug,
              hilfe: _nutzung == Wohnform.miete && !_pauschale ? _einzugshilfe : null,
              hilfeZeilen: 3,
            ),
            const SizedBox(),
          ),
          const SizedBox(height: Mass.abstand20),
          if (_nutzung == Wohnform.miete) ..._nebenkosten() else ..._eigentum(),
          if (_nutzung == Wohnform.eigentumswohnung) ..._anteile(),
          ..._bewohnt(),
          if (offen) ...[
            const Hinweisband(typ: StatusTyp.warnung, text: _offene35aSatz),
            const SizedBox(height: Mass.abstand20),
          ],
          if (_fehler case final fehler?) ...[
            _Fehlerband(fehler, key: _fehlerstelle),
            const SizedBox(height: Mass.abstand20),
          ],
        ],
      ),
    );
  }
}

// ---- Auch für die Abrechnung? ----

/// Fragt, ob die [abrechnungen] die geänderten Angaben übernehmen sollen.
/// [gattung] ist „Wohnung“ oder „Haus“. Ein [hindernis] sperrt „Beides“ und
/// steht darunter.
///
/// `true`: „Beides“, `false`: „Nur die Wohnung“, `null`: abgebrochen.
Future<bool?> frageAuchAbrechnung(
  BuildContext context, {
  required String gattung,
  required List<Abrechnungsangaben> abrechnungen,
  String? hindernis,
}) =>
    showDialog<bool>(
      context: context,
      builder: (_) => _AuchAbrechnungFrage(
        gattung: gattung,
        abrechnungen: abrechnungen,
        hindernis: hindernis,
      ),
    );

class _AuchAbrechnungFrage extends StatefulWidget {
  const _AuchAbrechnungFrage({
    required this.gattung,
    required this.abrechnungen,
    required this.hindernis,
  });

  final String gattung;
  final List<Abrechnungsangaben> abrechnungen;
  final String? hindernis;

  @override
  State<_AuchAbrechnungFrage> createState() => _AuchAbrechnungFrageState();
}

class _AuchAbrechnungFrageState extends State<_AuchAbrechnungFrage> {
  var _auch = false;

  String _frage() {
    final abrechnungen = widget.abrechnungen;
    if (abrechnungen.length > 1) {
      final namen = abrechnungen.map((a) => a.bezeichnung).join(', ');
      return 'Sollen auch die jüngsten Abrechnungen ($namen) das übernehmen? Ihre Ergebnisse '
          'können sich ändern.';
    }
    final jahr = abrechnungen.firstOrNull?.bis?.year;
    final welche = jahr == null ? 'eingetragene Abrechnung' : 'jüngste Abrechnung ($jahr)';
    return 'Soll auch die $welche das übernehmen? Ihr Ergebnis kann sich ändern.';
  }

  @override
  Widget build(BuildContext context) {
    final hindernis = widget.hindernis;
    return AlertDialog(
      scrollable: true,
      title: const Text('Auch für die Abrechnung übernehmen?'),
      content: SizedBox(
        width: rueckfrageTextbreite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_frage()),
            const SizedBox(height: Mass.abstand12),
            _Auswahlpunkte<bool>(
              wert: _auch,
              punkte: [
                (false, widget.gattung == 'Haus' ? 'Nur das Haus' : 'Nur die Wohnung'),
                (true, widget.abrechnungen.length > 1 ? 'Alle' : 'Beides'),
              ],
              gesperrt: hindernis == null ? null : true,
              onChanged: (v) => setState(() => _auch = v),
            ),
            if (hindernis != null)
              Padding(
                padding: const EdgeInsets.only(left: Mass.abstand32),
                child: _Kleintext(hindernis),
              ),
            if (widget.abrechnungen.any((a) => a.festgehalten35a)) ...[
              const SizedBox(height: Mass.abstand12),
              const _Kleintext('Schon festgehaltene § 35a-Beträge bleiben, wie sie sind.'),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_auch),
          child: const Text('Speichern'),
        ),
      ],
    );
  }
}

// ---- Beenden ----

/// Steht für „Noch offen“; eine id ist nie 0.
const _nochOffen = 0;

/// Wer nach [wohnung] hauptsächlich bewohnt sein kann; `null`, wenn sie es gar
/// nicht ist und es nichts zu fragen gibt.
List<Wohnung>? _nachfolgerinnen(List<Wohnung> alle, Wohnung wohnung) =>
    hauptsaechlicheWohnung(alle)?.id != wohnung.id
        ? null
        : [
            for (final w in wohnungenGeordnet(alle))
              if (w.id != wohnung.id && !w.istBeendet && w.selbstBewohnt) w,
          ];

/// Die Wahl [danach], solange sie noch zu den [andere]n gehört; sonst „Noch
/// offen“. Ist die gewählte Wohnung inzwischen gelöscht oder beendet, scheiterte
/// sonst jeder weitere Versuch an ihr.
int _nochWaehlbar(int danach, List<Wohnung>? andere) =>
    andere?.any((w) => w.id == danach) ?? false ? danach : _nochOffen;

/// „Wo wohnt ihr jetzt hauptsächlich?“ – oder, wenn es keine andere Wohnung
/// dafür gibt, der Satz, dass es danach keine ist.
class _Nachfolgefrage extends StatelessWidget {
  const _Nachfolgefrage({
    required this.andere,
    required this.wert,
    required this.onChanged,
  });

  final List<Wohnung> andere;
  final int wert;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    if (andere.isEmpty) {
      return const Text(
        'Danach ist keine Wohnung als hauptsächlich bewohnt eingetragen.',
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Abschnitt('Wo wohnt ihr jetzt hauptsächlich?'),
        _Auswahlpunkte<int>(
          wert: wert,
          art: _Zeilenart.weit,
          punkte: [for (final w in andere) (w.id, w.name), (_nochOffen, 'Noch offen')],
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _BeendenDialog extends ConsumerStatefulWidget {
  const _BeendenDialog({required this.wohnung, required this.alle, required this.zaehler});

  final Wohnung wohnung;
  final List<Wohnung> alle;
  final List<ZaehlerZeile> zaehler;

  @override
  ConsumerState<_BeendenDialog> createState() => _BeendenDialogState();
}

class _BeendenDialogState extends ConsumerState<_BeendenDialog> {
  final _formular = GlobalKey<FormState>();
  final _fehlerstelle = GlobalKey();

  late Wohnung _wohnung = widget.wohnung;
  late List<Wohnung> _alle = widget.alle;
  late final _am = DatumController(
    text: datumText(ref.read(stichtagProvider)),
    art: Datumsart.vergangen,
  );

  /// Was mit abgeschlossen wird.
  late final Set<int> _dabei = {for (final z in widget.zaehler) z.id};
  int _danach = _nochOffen;
  String? _fehler;

  @override
  void dispose() {
    _am.dispose();
    super.dispose();
  }

  String? _pruefeTag(DateTime tag) {
    if (tag.isAfter(ref.read(stichtagProvider))) return 'Spätestens heute';
    final einzug = _wohnung.eingezogenAm;
    return einzug != null && tag.isBefore(einzug)
        ? 'Frühestens der ${datumText(einzug)}, der Tag des Einzugs'
        : null;
  }

  Future<void> _beenden() async {
    setState(() => _fehler = null);
    final id = widget.wohnung.id;
    try {
      final repo = ref.read(wohnungenRepositoryProvider);
      final alle = await _liesAlle(ref.read(datenbankProvider));
      final jetzt =
          alle.where((w) => w.id == id).firstOrNull ?? (throw const WohnungFehlt());
      // Was inzwischen gelöscht, abgeschlossen oder umgezogen ist, bleibt außen vor.
      final laufende = {
        for (final z in await _laufendeZaehler(ref.read(datenbankProvider), id)) z.id,
      };
      if (!mounted) return;
      setState(() {
        _alle = alle;
        _wohnung = jetzt;
      });
      if (!formularGueltig(_formular)) return;
      final fragt = _nachfolgerinnen(alle, jetzt) != null;
      await repo.beenden(
        id,
        am: _am.datum(ref)!,
        hauptsaechlichDanach: fragt && _danach != _nochOffen ? _danach : null,
        zaehlerAbschliessen: [
          for (final z in widget.zaehler)
            if (_dabei.contains(z.id) && laufende.contains(z.id)) z.id,
        ],
      );
      if (!mounted) return;
      _vergissWahl(ref, id);
      schliesseDialog(context);
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _fehler = nichtGespeichert(fehler);
        _danach = _nochWaehlbar(_danach, _nachfolgerinnen(_alle, _wohnung));
      });
      postenfehlerInsBild(_fehlerstelle);
    }
  }

  String _einleitung(bool hauptsaechlich) => [
        // Vor den drei Punkten soll die Zeile nicht umbrechen.
        if (_alle.length > 1)
          '„${_wohnung.name}“ steht danach nur noch unter „Verwalten\u00A0…“.'
        else
          '„${_wohnung.name}“ gilt danach als beendet.',
        'Zähler, Abrechnungen und Fristen bleiben. Du kannst das Beenden zurücknehmen.',
        if (widget.zaehler.isNotEmpty)
          'Mit abgeschlossene Zähler und Vorräte öffnest du dann einzeln wieder.',
        if (hauptsaechlich) 'Die Angabe „hauptsächlich“ setzt du dann neu.',
      ].join(' ');

  @override
  Widget build(BuildContext context) {
    final andere = _nachfolgerinnen(_alle, _wohnung);
    final text = Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    return Dialograhmen(
      titel: '${_wohnung.gattung} beenden',
      formular: _formular,
      onSpeichern: _beenden,
      speichernText: 'Beenden',
      enterSpeichert: false,
      kinder: [
        Text(_einleitung(andere != null), style: text),
        const SizedBox(height: Mass.abstand20),
        DatumFeld(
          controller: _am,
          bezeichnung: _wohnung.istGemietet ? 'Ausgezogen am' : 'Letzter Tag',
          kalenderStart: ref.watch(stichtagProvider),
          pflicht: true,
          pruefen: _pruefeTag,
        ),
        const SizedBox(height: Mass.abstand20),
        if (widget.zaehler.isNotEmpty) ...[
          const _Abschnitt('Zähler und Vorräte mit abschließen'),
          for (final z in widget.zaehler)
            _Kaestchen(
              text: z.name,
              art: _Zeilenart.weit,
              wert: _dabei.contains(z.id),
              onChanged: (v) => setState(() => v ? _dabei.add(z.id) : _dabei.remove(z.id)),
            ),
          const _Kleintext('Letzten Stand und Schlussabrechnung trägst du beim Zähler unter '
              '„Abschließen\u00A0…“ ein. Nimm dafür hier den Haken weg.'),
          const SizedBox(height: Mass.abstand20),
        ],
        if (andere != null) ...[
          DefaultTextStyle.merge(
            style: text,
            child: _Nachfolgefrage(
              andere: andere,
              wert: _danach,
              onChanged: (v) => setState(() => _danach = v),
            ),
          ),
          const SizedBox(height: Mass.abstand20),
        ],
        if (_fehler case final fehler?) ...[
          _Fehlerband(fehler, key: _fehlerstelle),
          const SizedBox(height: Mass.abstand20),
        ],
      ],
    );
  }
}

// ---- Löschen ----

/// Schließt mit `true`, wenn die Wohnung stattdessen beendet werden soll.
class _LoeschenDialog extends ConsumerStatefulWidget {
  const _LoeschenDialog({required this.wohnung, required this.alle, required this.verweise});

  final Wohnung wohnung;
  final List<Wohnung> alle;
  final Wohnungsverweise verweise;

  @override
  ConsumerState<_LoeschenDialog> createState() => _LoeschenDialogState();
}

class _LoeschenDialogState extends ConsumerState<_LoeschenDialog> {
  final _fehlerstelle = GlobalKey();

  late Wohnung _wohnung = widget.wohnung;
  late List<Wohnung> _alle = widget.alle;
  late Wohnungsverweise _verweise = widget.verweise;
  int _danach = _nochOffen;
  String? _fehler;
  var _laeuft = false;

  Future<void> _loeschen() async {
    if (_laeuft) return;
    setState(() {
      _laeuft = true;
      _fehler = null;
    });
    final id = widget.wohnung.id;
    final repo = ref.read(wohnungenRepositoryProvider);
    try {
      final alle = await _liesAlle(ref.read(datenbankProvider));
      final jetzt =
          alle.where((w) => w.id == id).firstOrNull ?? (throw const WohnungFehlt());
      if (!mounted) return;
      setState(() {
        _alle = alle;
        _wohnung = jetzt;
      });
      final fragt = _nachfolgerinnen(_alle, _wohnung) != null;
      await repo.loeschen(
        id,
        hauptsaechlichDanach: fragt && _danach != _nochOffen ? _danach : null,
      );
      if (!mounted) return;
      _vergissWahl(ref, id);
      schliesseDialog(context);
    } on WohnungGesperrt catch (gesperrt) {
      if (!mounted) return;
      setState(() {
        _verweise = gesperrt.verweise;
        _laeuft = false;
      });
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _fehler = 'Das ließ sich nicht löschen. (${fehlerKurz(fehler)})';
        _danach = _nochWaehlbar(_danach, _nachfolgerinnen(_alle, _wohnung));
        _laeuft = false;
      });
      postenfehlerInsBild(_fehlerstelle);
    }
  }

  /// „2 Zähler, 1 Vorrat“; Zahl und Wort bleiben in derselben Zeile.
  String _anhang() => _verweise.text
      .replaceAll(' · ', ', ')
      .replaceAllMapped(RegExp(r'(\d+) '), (m) => '${m[1]}\u00A0');

  AlertDialog _gesperrt() {
    final kuenftig = einzugKuenftig(_wohnung, ref.watch(stichtagProvider));
    return AlertDialog(
      scrollable: true,
      title: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: rueckfrageTextbreite),
        child: Text('„${_wohnung.name}“ lässt sich nicht löschen'),
      ),
      content: SizedBox(
        width: rueckfrageTextbreite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_verweise.leer ? _einzigeText : 'Daran hängen noch: ${_anhang()}.'),
            if (!_wohnung.istBeendet) ...[
              const SizedBox(height: Mass.abstand16),
              Text(kuenftig ? einzugKuenftigText : 'Du kannst sie stattdessen beenden.'),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Schließen'),
        ),
        if (!_wohnung.istBeendet)
          TextButton(
            onPressed: kuenftig ? null : () => Navigator.of(context).pop(true),
            child: const Text('Beenden …'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_alle.length == 1 || !_verweise.leer) return _gesperrt();
    final andere = _nachfolgerinnen(_alle, _wohnung);
    return PopScope(
      canPop: !_laeuft,
      child: AlertDialog(
        scrollable: true,
        title: Text('${_wohnung.gattung} löschen?'),
        content: SizedBox(
          width: rueckfrageTextbreite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('„${_wohnung.name}“ wird gelöscht. Es ist nichts daran eingetragen.'),
              if (andere != null) ...[
                const SizedBox(height: Mass.abstand16),
                _Nachfolgefrage(
                  andere: andere,
                  wert: _danach,
                  onChanged: (v) => setState(() => _danach = v),
                ),
              ],
              if (_fehler case final fehler?) ...[
                const SizedBox(height: Mass.abstand16),
                _Fehlerband(fehler, key: _fehlerstelle),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _laeuft ? null : () => Navigator.of(context).pop(),
            child: const Text('Abbrechen'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppFarben.statusKritisch),
            onPressed: _laeuft ? null : _loeschen,
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
  }
}

// ---- Verwalten ----

class _VerwaltenDialog extends ConsumerStatefulWidget {
  const _VerwaltenDialog();

  @override
  ConsumerState<_VerwaltenDialog> createState() => _VerwaltenDialogState();
}

class _VerwaltenDialogState extends ConsumerState<_VerwaltenDialog> {
  final _fehlerstelle = GlobalKey();
  var _mitBeendeten = false;
  var _schreibt = false;
  String? _fehler;

  /// Öffnet einen Dialog über diesem. Geht er nicht auf, steht der Grund hier:
  /// Eine Meldung am unteren Rand läge hinter diesem Dialog.
  Future<void> _oeffneDarueber(
    Future<void> Function(ValueChanged<String> melde) oeffne,
  ) {
    setState(() => _fehler = null);
    return oeffne((text) {
      if (!mounted) return;
      setState(() => _fehler = text);
      postenfehlerInsBild(_fehlerstelle);
    });
  }

  void _bearbeite([Wohnung? w]) => _oeffneDarueber(
        (melde) => _zeigeWohnung(context, bisher: w, melde: melde),
      );

  Future<void> _schreibe(Future<void> Function(WohnungenRepository repo) vorgang) async {
    if (_schreibt) return;
    setState(() {
      _schreibt = true;
      _fehler = null;
    });
    String? fehler;
    try {
      await vorgang(ref.read(wohnungenRepositoryProvider));
    } catch (f) {
      fehler = nichtGespeichert(f);
    }
    if (!mounted) return;
    setState(() {
      _schreibt = false;
      _fehler = fehler;
    });
    if (fehler != null) postenfehlerInsBild(_fehlerstelle);
  }

  void _anzeigen(Wohnung w) {
    ref.read(wohnungsspeicherProvider.notifier).zeige(w.id);
    schliesseDialog(context);
  }

  List<Wohnungsaktion> _aktionen(Wohnung w, Wohnungswahl wahl) {
    final gruppe = [for (final a in wahl.alle) if (a.istBeendet == w.istBeendet) a.id];
    final platz = gruppe.indexOf(w.id);
    final kuenftig = einzugKuenftig(w, ref.read(stichtagProvider));
    final hauptsaechlich = hauptsaechlicheWohnung(wahl.alle)?.id == w.id;

    VoidCallback? schreibend(bool geht, Future<void> Function(WohnungenRepository) vorgang) =>
        geht ? () => _schreibe(vorgang) : null;

    return [
      Wohnungsaktion('Bearbeiten …', () => _bearbeite(w)),
      if (w.istBeendet) Wohnungsaktion('Anzeigen', () => _anzeigen(w)),
      Wohnungsaktion(
        'Nach oben',
        schreibend(platz > 0, (repo) => repo.verschieben(w.id, nachOben: true)),
      ),
      Wohnungsaktion(
        'Nach unten',
        schreibend(
          platz < gruppe.length - 1,
          (repo) => repo.verschieben(w.id, nachOben: false),
        ),
      ),
      if (w.istBeendet)
        Wohnungsaktion('Wieder öffnen', schreibend(true, (repo) => repo.wiederOeffnen(w.id)))
      else ...[
        Wohnungsaktion(
          'Hier wohnen wir hauptsächlich',
          schreibend(
            w.selbstBewohnt && !hauptsaechlich,
            (repo) => repo.hauptsaechlichSetzen(w.id),
          ),
        ),
        Wohnungsaktion(
          'Beenden …',
          kuenftig
              ? null
              : () => _oeffneDarueber((melde) => _zeigeBeenden(context, w, melde: melde)),
          grund: einzugKuenftigText,
        ),
      ],
      Wohnungsaktion(
        'Löschen …',
        wahl.alle.length == 1
            ? null
            : () => _oeffneDarueber((melde) => _zeigeLoeschen(context, w, melde: melde)),
        grund: _einzigeText,
      ),
    ];
  }

  Widget _tabelle(Wohnungswahl wahl) {
    final laufende = wahl.laufende;
    final beendete = [for (final w in wahl.alle) if (w.istBeendet) w];
    // Läuft keine, wäre die Tabelle sonst leer.
    final zeilen = [
      ...laufende,
      if (_mitBeendeten || laufende.isEmpty) ...beendete,
    ];
    final verweise = ref.watch(wohnungsverweiseProvider);
    final gezaehlt =
        verweise.hasError || verweise.isLoading ? null : verweise.value;
    final hauptsaechlich = hauptsaechlicheWohnung(wahl.alle)?.id;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Schließt die Eingabetaste einen Dialog, liegt der Fokus wieder in der
        // Zeile; die noch gehaltene Taste öffnete ihn gleich noch einmal.
        OhneTastenwiederholung(
          child: Datentabelle(
            rollend: false,
            mindestbreite: 700,
            leerText: 'Noch keine Wohnung angelegt',
            spalten: const [
              Tabellenspalte('Wohnung'),
              Tabellenspalte('Eingetragen', breite: 240),
              Tabellenspalte('', breite: 56),
            ],
            zeilen: zeilen.length,
            onTap: (i) => _bearbeite(zeilen[i]),
            zellen: (context, i) {
              final w = zeilen[i];
              final stil = Theme.of(context).textTheme;
              return [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Zelltext(
                      w.name,
                      stil.bodyMedium?.copyWith(
                        color: w.istBeendet ? AppFarben.textTertiaer : AppFarben.textPrimaer,
                      ),
                    ),
                    _Zelltext(
                      [
                        wohnungszeile(w),
                        if (w.beendetAm case final tag?)
                          'beendet am ${datumText(tag)}'
                        else if (w.id == hauptsaechlich)
                          'hauptsächlich bewohnt'
                        else if (!w.selbstBewohnt)
                          'nicht selbst bewohnt',
                      ].join(' · '),
                      stil.bodySmall?.copyWith(
                        color: w.istBeendet ? AppFarben.textTertiaer : AppFarben.textSekundaer,
                      ),
                    ),
                  ],
                ),
                _Zelltext(
                  gezaehlt?[w.id]?.text ?? '–',
                  stil.bodyMedium?.copyWith(
                    color: w.istBeendet ? AppFarben.textTertiaer : AppFarben.textPrimaer,
                  ),
                ),
                Wohnungsmenue(
                  name: w.name,
                  breite: 240,
                  grundDaneben: true,
                  gesperrt: _schreibt,
                  aktionen: _aktionen(w, wahl),
                ),
              ];
            },
          ),
        ),
        if (beendete.isNotEmpty && laufende.isNotEmpty) ...[
          const SizedBox(height: Mass.abstand8),
          OhneTastenwiederholung(
            child: TextButton(
              onPressed: () => setState(() => _mitBeendeten = !_mitBeendeten),
              child: Text(
                _mitBeendeten ? 'Beendete ausblenden' : '${beendete.length} beendete zeigen',
              ),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final stil = Theme.of(context).textTheme;
    final wahl = ref.watch(wohnungswahlProvider).value;
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Mass.abstand24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Wohnungen und Häuser',
                style: stil.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
              ),
              const SizedBox(height: Mass.abstand24),
              if (wahl == null)
                const Center(child: CircularProgressIndicator())
              else if (wahl.fehler case final fehler?)
                Text(
                  wohnungenNichtLesbar(fehler),
                  style: stil.bodyMedium?.copyWith(color: AppFarben.statusKritisch),
                )
              else
                _tabelle(wahl),
              if (_fehler case final fehler?) ...[
                const SizedBox(height: Mass.abstand24),
                _Fehlerband(fehler, key: _fehlerstelle),
              ],
              const SizedBox(height: Mass.abstand24),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    // Nach dem Speichern mit der Eingabetaste liegt der Fokus
                    // wieder hier.
                    child: OhneTastenwiederholung(
                      child: TextButton.icon(
                        onPressed:
                            wahl == null || wahl.fehler != null ? null : _bearbeite,
                        icon: const Icon(Icons.add, size: 20),
                        label: const Text('Weitere Wohnung oder Haus'),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Schließen'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Eine Zeile Text in der Tabelle; gekürzt steht sie ganz im Tooltip.
class _Zelltext extends StatelessWidget {
  const _Zelltext(this.text, this.stil);

  final String text;
  final TextStyle? stil;

  @override
  Widget build(BuildContext context) => Titelhinweis(
        titel: text,
        stil: stil,
        child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: stil),
      );
}
