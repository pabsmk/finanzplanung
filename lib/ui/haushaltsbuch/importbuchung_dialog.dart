import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/suchmuster.dart';
import '../../core/format.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
import '../../data/kontoimport_repository.dart';
import '../../data/kredite_repository.dart';
import '../../data/vertraege_repository.dart';
import '../../data/zahlungsziel.dart';
import '../../domain/konten/konten.dart' show gegenkontoKeines, istSparkonto;
import '../../domain/kontoimport/kontoimport.dart';
import '../../domain/kontoimport/stichwortkaestchen.dart';
import '../../domain/kontoimport/uebertragswahl.dart';
import '../../domain/kontoimport/zuordnung_konten.dart';
import '../design/tokens.dart';
import '../widgets/datentabelle.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import '../zaehler/zaehler_hilfen.dart' show Dialogfusstext;
import 'gegenkontofeld.dart';
import 'importregel.dart';
import 'kaestchentexte.dart';
import 'konten_anbieter.dart';
import 'kontoimport_anbieter.dart';
import 'uebertrag_abschnitt.dart';
import 'uebertragslage_anbieter.dart';
import 'uebertragstexte.dart';

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Der Wert ist frisch geladen: Die Quelle lädt nicht neu und hat keinen Fehler.
bool _geladen(AsyncValue<Object?> wert) => wert.hasValue && !wert.isLoading && !wert.hasError;

/// Unter einer bereits erfassten Zeile: was „Trotzdem übernehmen“ und
/// „Speichern“ tun.
const _zwillingFusstext = 'Ist das eine andere Buchung, wähle „Trotzdem übernehmen“ – sie '
    'wird sofort gebucht und aus der Importliste genommen. „Speichern“ merkt nur Kategorie '
    'und Ziel.';

/// Was die App meldet, wenn eine Buchung übernommen werden soll, die nicht
/// mehr in der Importliste steht.
const importzeileFehltText =
    'Die Buchung steht nicht mehr in der Importliste – es wurde nichts übernommen.';

/// Wie der Dialog einen Vertrag oder Kredit mit seiner Zahlungsart nennt.
String zuordnungText(Zahlungszuordnung z) => switch (z.zahlungsart) {
      zahlungsartVertrag => 'Vertrag: ${z.name}',
      zahlungsartSondertilgung => 'Kredit: ${z.name} (Sondertilgung)',
      _ => 'Kredit: ${z.name}',
    };

/// Womit der Dialog nach „Trotzdem übernehmen“ schließt: wohin gebucht wurde
/// und – wenn danach nur das Anlegen des Stichworts aus „Als Stichwort
/// merken“ scheiterte – dieses Stichwort. Nach „Als erledigt merken“ ist
/// [erledigt] gesetzt und nichts gebucht.
typedef Importdialogergebnis = ({Importziel? ziel, String? stichwortFehlt, bool erledigt});

/// Wie der Dialog einen schon erfassten Eintrag nennt: wo er steht, wie er
/// heißt, worunter er gebucht ist und – wenn es eine zweite Zeile gibt – mit
/// welchem Typ.
(String, String, String, String?) _zwillingText(Zwilling zwilling) {
  final buchung = zwilling.buchung;
  if (buchung != null) {
    // Der Typ steht dabei, damit ein Eingang und eine Abbuchung gleicher Höhe
    // auffallen – in einer eigenen Zeile, damit ihn eine lange Kategorie nicht
    // abschneidet. Bei einer Umbuchung sagt die Kategorie nichts dazu.
    final neutral = buchungswirkung(buchung.typ) == Buchungswirkung.neutral;
    return (
      'Haushaltsbuch',
      buchung.beschreibung,
      neutral ? buchung.typ : buchung.kategorie,
      neutral ? null : buchung.typ,
    );
  }
  final zahlung = zwilling.zahlung!;
  return (
    'Zahlungen',
    zahlung.notiz.isEmpty ? '–' : zahlung.notiz,
    zuordnungText((zahlungsart: zahlung.zahlungsart, name: zahlung.zuordnung)),
    null,
  );
}

/// Dialog zu einer eingelesenen Buchung: Kategorie, Ziel und – bei einer
/// Zahlung – der Vertrag oder Kredit (Figma: „Dialog · Importierte Buchung“).
/// Gilt die Buchung als bereits erfasst, nennt er die Einträge, denen sie
/// gleicht, und bietet „Trotzdem übernehmen“ und „Als erledigt merken“ an;
/// danach schließt er mit einem [Importdialogergebnis], sonst ohne Wert.
class ImportbuchungDialog extends ConsumerStatefulWidget {
  const ImportbuchungDialog({
    super.key,
    required this.buchung,
    required this.ziele,
    required this.einnahmen,
    required this.ausgaben,
  });

  final ImportierteBuchung buchung;

  /// Verträge und Kredite, auf die eine Zahlung gebucht werden kann.
  final List<Zahlungsziel> ziele;

  /// Die Kategorien der Einnahmen und der Ausgaben, wie die Listen sie führen.
  final List<String> einnahmen;
  final List<String> ausgaben;

  @override
  ConsumerState<ImportbuchungDialog> createState() => _ImportbuchungDialogState();
}

class _ImportbuchungDialogState extends ConsumerState<ImportbuchungDialog> {
  final _formular = GlobalKey<FormState>();
  final _merken = TextEditingController();

  /// Leer heißt „über die Stichwörter“.
  late String _kategorie = widget.buchung.zeile.kategorieManuell;

  /// `null` heißt „automatisch“.
  late Importziel? _ziel = Importziel.von(widget.buchung.zeile.zielManuell);
  late Zahlungszuordnung? _zuordnung = widget.buchung.zuordnung;

  /// Die Zuordnung, die vor der Wahl von „Umbuchung“ galt; sie gilt wieder,
  /// wenn eine andere Kategorie gewählt wird.
  late Zahlungszuordnung? _zuordnungVorUmbuchung = widget.buchung.zuordnung;
  bool _speichert = false;

  /// Nur beim Übernehmen müssen Kategorie und Zuordnung feststehen; merken
  /// lässt sich die Zeile auch ohne.
  bool _pflicht = false;

  /// Die Zuordnung, deren Vertrag oder Kredit es beim Übernehmen nicht mehr
  /// gab, mit der Meldung dazu.
  ({Zahlungszuordnung zuordnung, String meldung})? _ohneZiel;

  /// Was an der Datenbank gescheitert ist; steht über der Knopfzeile.
  String? _fehler;

  /// Ab zwei Konten: die Wahl im Abschnitt „Übertrag“ und die Haken seiner
  /// Kästchen.
  Abschnittswahl _abschnittswahl = keineAbschnittswahl;
  Map<Kaestchenschluessel, bool> _kaestchen = const {};

  /// Woran die Wahl hängt (`abschnittsstand`); ändert er sich, beginnt sie neu.
  String? _abschnittsstand;

  /// Der Dialog zeigt den Abschnitt „Übertrag“. Verschwindet die Zeile aus der
  /// Einordnung, bleibt er stehen – mit gesperrtem Hauptknopf.
  bool _imAbschnitt = false;

  /// Ab zwei Konten der letzte geladene Stand von Lage und Einordnung: Lädt
  /// eine der beiden Quellen neu oder hat sie einen Fehler, zeichnet der Dialog
  /// damit weiter – geschrieben wird damit nie.
  Uebertragsstand? _gemerkt;

  /// Ab zwei Konten: das Feld „Gegenkonto“, sobald der Nutzer es geändert
  /// hat, seit die Kategorie zuletzt auf „Automatisch“ gestellt wurde; bis
  /// dahin folgt es der Einordnung bzw. der gespeicherten Wahl.
  bool _gegenkontoGeaendert = false;
  int? _gegenkonto;

  /// Der Haken des Kästchens nach einer Wahl der Kategorie von Hand.
  Map<Kaestchenschluessel, bool> _feldkaestchen = const {};

  Umsatz get _umsatz => widget.buchung.pruefung.umsatz;
  StichwortZeile? get _stichwort => widget.buchung.stichwort;
  bool get _eingang => _umsatz.betrag > 0;

  /// Die Regel mit [kategorie] und [ziel] als Wahl von Hand.
  Importregel _regelMit(String kategorie, Importziel? ziel) => importregel(
        umsatz: Umsatz(
          buchungstag: _umsatz.buchungstag,
          text: _umsatz.text,
          betrag: _umsatz.betrag,
          kategorieManuell: kategorie,
          zielManuell: ziel,
        ),
        stichwort: _stichwort,
        bereitsErfasst: widget.buchung.bereitsErfasst,
        einnahmen: widget.einnahmen,
        ausgaben: widget.ausgaben,
      );

  /// Was mit der aktuellen Auswahl gilt.
  Importregel get _regel => _regelMit(_kategorie, _ziel);

  /// Ab zwei Konten die aktuelle Einordnung der Zeile; null mit einem Konto
  /// und für eine Zeile ohne Einordnung.
  Zuordnung? get _einordnung => ref.read(mehrereKontenProvider)
      ? _zeileIn(ref.read(einordnungProvider).value)
      : null;

  Zuordnung? _zeileIn(Map<int, Zuordnung>? alle) => alle?[widget.buchung.zeile.id];

  /// Lage und Einordnung, wenn beide und die Konten frisch geladen sind; sonst
  /// null. Nur mit diesem Stand schreibt der Dialog ab zwei Konten, nie mit
  /// dem gemerkten.
  Uebertragsstand? get _frischerStand {
    final lage = ref.read(uebertragslageProvider);
    final alle = ref.read(einordnungProvider);
    return _geladen(ref.read(kontenProvider)) && _geladen(lage) && _geladen(alle)
        ? (lage: lage.requireValue, alle: alle.requireValue)
        : null;
  }

  /// Ab zwei Konten – auch, wenn die Konten gerade neu laden oder einen Fehler
  /// haben, nachdem der Dialog schon mit mehreren gezeichnet hat. Dann meldet
  /// [mehrereKontenProvider] ein Konto, der Dialog aber bleibt stehen.
  bool _mehrereKonten(bool mehrere, AsyncValue<Object?> konten) =>
      mehrere || (_gemerkt != null && !_geladen(konten));

  /// Die Zeile trägt keine gespeicherte Wahl der Kategorie, und das Ziel ist
  /// im Dialog nicht geändert: Dann nennt „Automatisch“ die Einordnung [z].
  bool _ohneHandwahl(Zuordnung? z) =>
      z != null &&
      widget.buchung.zeile.kategorieManuell.isEmpty &&
      _ziel == Importziel.von(widget.buchung.zeile.zielManuell);

  /// Die Regel, mit der der Dialog rechnet: ab zwei Konten bei „Automatisch“
  /// ohne gespeicherte Wahl die Einordnung [z] – dieselbe, die die Liste zeigt –,
  /// sonst die Regel von Hand.
  Importregel _geltend(Zuordnung? z) => _ohneHandwahl(z) && _kategorie.isEmpty
      ? Importregel(
          status: z!.status,
          typ: z.typ,
          kategorie: z.kategorie,
          ziel: z.ziel,
          grund: z.grund,
          vertragspartner: z.vertragspartner,
        )
      : _regel;

  /// Das Konto der Zeile.
  int? get _kontoId => widget.buchung.konto?.id ?? widget.buchung.zeile.kontoId;

  /// Die Zeile trägt eine gespeicherte Kategorie von Hand, im Dialog steht sie
  /// wieder auf „Automatisch“: Nach dem Speichern ordnet die App die Zeile
  /// wieder ganz selbst ein, auch ihr Gegenkonto.
  bool get _zurueckAufAutomatisch =>
      widget.buchung.zeile.kategorieManuell.isNotEmpty && _kategorie.isEmpty;

  /// Der Dialog rechnet mit der Einordnung [z], und diese bucht die Zeile mit
  /// einem Gegenkonto ins Haushaltsbuch, ohne dass es eine Umbuchung ist: Die
  /// Einordnung beachtet dort kein Ziel von Hand, das Ziel steht fest, bis
  /// der Nutzer die Kategorie selbst wählt.
  bool _zielMitGegenkonto(Zuordnung? z) =>
      _ohneHandwahl(z) &&
      _kategorie.isEmpty &&
      !_geltend(z).umbuchung &&
      z!.status == Importstatus.neuHaushaltsbuch &&
      z.gegenkontoId != null;

  /// Die Zeile trägt eine gespeicherte Kategorie von Hand, und die Einordnung
  /// [z] führt sie als Zahlung – ohne Gegenkonto. Steht dazu das Feld
  /// „Gegenkonto“ im Dialog, hat der Nutzer das Ziel aufs Haushaltsbuch
  /// gestellt: Das Gegenkonto der Einordnung sagt dann nichts darüber, womit
  /// die Liste nach „Speichern“ bucht.
  bool _alsZahlungEingeordnet(Zuordnung z) =>
      widget.buchung.zeile.kategorieManuell.isNotEmpty && z.ziel != Importziel.haushaltsbuch;

  /// Das Gegenkonto, das ein gemerktes Stichwort ab zwei Konten trägt, wenn
  /// an der Zeile danach [gespeichert] steht: an einem Eingang als Umbuchung
  /// dieses Konto oder sonst das eigene, an einer Abbuchung dieses Konto;
  /// sonst und bei Zahlungen keines.
  int? _merkkonto(Importregel regel, int? gespeichert) {
    if (regel.ziel != Importziel.haushaltsbuch) return null;
    final konto = gespeichert != null && gespeichert != gegenkontoKeines ? gespeichert : null;
    if (_eingang) {
      if (regel.kategorie != buchungskategorieUmbuchung) return null;
      return konto != null && konto != _kontoId ? konto : _kontoId;
    }
    return konto;
  }

  /// Das Feld „Gegenkonto“ ab zwei Konten zur Einordnung [z] und zur Regel
  /// [regel]: welche Konten es anbietet und welches es zeigt. Es zeigt das
  /// Gegenkonto, mit dem die Liste die Zeile nach „Speichern“ bucht: wie
  /// gespeichert das der Einordnung; nach einer Wahl im Feld diese, solange sie
  /// unter der Kategorie gelten kann; nach einem Wechsel der Kategorie von Hand
  /// die gespeicherte Wahl oder sonst das Konto der Einordnung, wenn es unter
  /// der neuen Kategorie gelten kann – ebenso, wenn das Ziel einer Zeile mit
  /// Kategorie von Hand von „Zahlungen“ aufs Haushaltsbuch gestellt ist; zurück
  /// auf „Automatisch“ keines. Lässt die Kategorie keine Wahl zu, nennt das
  /// gesperrte Feld das Konto der Einordnung.
  ({Gegenkontoangebot angebot, int? wert}) _gegenkontofeld(
      Zuordnung z, Importregel regel, List<KontoZeile> konten) {
    final zeile = widget.buchung.zeile;
    if (_zurueckAufAutomatisch) return (angebot: (konten: const [], gesperrt: true), wert: null);
    final kategorie = regel.kategorie;
    // Ob die Einordnung das Konto unter der Kategorie als Gegenkonto bucht –
    // ob es geschlossen ist, spielt dafür keine Rolle.
    bool kannGelten(int? id) {
      final konto = konten.where((k) => k.id == id).firstOrNull;
      if (konto == null || konto.id == _kontoId) return false;
      return kategorie == buchungskategorieUmbuchung ||
          (!_eingang &&
              kategorie != null &&
              widget.ausgaben.contains(kategorie) &&
              istSparkonto(konto.art));
    }

    final int? wert;
    if (_gegenkontoGeaendert) {
      wert = kannGelten(_gegenkonto) ? _gegenkonto : null;
    } else if (_kategorie == zeile.kategorieManuell && !_alsZahlungEingeordnet(z)) {
      wert = z.gegenkontoId;
    } else {
      final gespeichert = zeile.gegenkontoManuell;
      wert = kannGelten(gespeichert)
          ? gespeichert
          : kannGelten(z.gegenkontoId)
              ? z.gegenkontoId
              : null;
    }
    // Das gezeigte Konto steht im Angebot, auch wenn es geschlossen ist.
    final angebot = gegenkontoangebot(
      konten: konten,
      kategorie: kategorie,
      einnahmen: widget.einnahmen,
      ausgaben: widget.ausgaben,
      abgang: !_eingang,
      ohneKonto: _kontoId,
      gespeichert: wert,
    );
    if (angebot.gesperrt) {
      // Das gesperrte Feld nennt das Konto, mit dem die Einordnung die Zeile
      // trotzdem bucht oder auf das sie das Geld schon sieht – ohne Kategorie
      // und unter einer, die keine Wahl zulässt. Eine Kategorie mit Gegenkonto
      // gibt das Feld frei.
      final vorbelegt = wert != null ? konten.where((k) => k.id == wert).firstOrNull : null;
      if (vorbelegt != null) return (angebot: (konten: [vorbelegt], gesperrt: true), wert: wert);
      return (angebot: angebot, wert: null);
    }
    final passt = angebot.konten.any((k) => k.id == wert);
    return (angebot: angebot, wert: passt ? wert : null);
  }

  /// Das eine Kästchen nach einer Wahl der Kategorie von Hand an einer Zeile
  /// ohne gespeicherte Wahl; [gegenkonto] ist der Wert des Felds.
  Kaestchenangebot? _handwahlkaestchen(
      Uebertragslage lage, Map<int, Zuordnung> alle, int? gegenkonto) {
    final zeile = widget.buchung.zeile;
    if (zeile.kategorieManuell.isNotEmpty || _kategorie.isEmpty) return null;
    if (!lage.zeilen.any((z) => z.id == zeile.id)) return null;
    final knoten = (art: Knotenart.zeile, id: zeile.id);
    final umbuchung = _kategorie == buchungskategorieUmbuchung;
    final konto = gegenkonto == gegenkontoKeines ? null : gegenkonto;
    if (_eingang) {
      if (!umbuchung) {
        return kaestchenNieUebertrag(lage, alle, zeile.id,
            kategorie: _kategorie, nachKeinUebertrag: false);
      }
      final zugang = konto == null
          ? null
          : kaestchenZugang(lage, alle,
              zu: knoten, gegenkonto: konto, anlass: Kaestchenanlass.handwahl);
      return zugang ?? kaestchenHandwahlUmbuchung(lage, alle, zeile.id);
    }
    if (konto == null) return null;
    if (umbuchung) {
      return konto == _kontoId
          ? null
          : kaestchenUmstellenAbgang(lage, alle, seite: knoten, gegenkonto: konto);
    }
    if (!widget.ausgaben.contains(_kategorie)) return null;
    return kaestchenSparrateHandwahl(lage, alle, zeile.id,
        kategorie: _kategorie, gegenkonto: konto);
  }

  static Kaestchenschluessel _schluessel(Kaestchenangebot k) =>
      (art: k.art, anzeigetext: k.anzeigetext, ziel: null);

  bool _angehakt(Kaestchenangebot k) => _feldkaestchen[_schluessel(k)] ?? k.vorgewaehlt;

  /// Was ab zwei Konten zur Zeile mit den Feldern gehört: Feld „Gegenkonto“
  /// und Kästchen, nur bei Ziel Haushaltsbuch und nicht bei einer bereits
  /// erfassten Zeile; null sonst. Das Kästchen kommt aus [stand].
  ({Gegenkontoangebot angebot, int? wert, Kaestchenangebot? kaestchen})? _felderMitKonten(
      Zuordnung? z, Importregel regel, Uebertragsstand? stand) {
    if (z == null || widget.buchung.bereitsErfasst) return null;
    if (regel.ziel != Importziel.haushaltsbuch) return null;
    final feld = _gegenkontofeld(z, regel, ref.read(kontenProvider).value ?? const []);
    final kaestchen =
        stand == null ? null : _handwahlkaestchen(stand.lage, stand.alle, feld.wert);
    return (angebot: feld.angebot, wert: feld.wert, kaestchen: kaestchen);
  }

  /// Die Zuordnung ohne Wahl von Hand – fürs geltende Ziel.
  Zuordnungsergebnis _automatischeZuordnung(Importregel regel) => zahlungszuordnung(
        umsatz: _umsatz,
        stichwort: _stichwort,
        ziel: regel.ziel,
        handwahlZahlungsart: '',
        handwahlName: '',
        ziele: widget.ziele,
      );

  /// Die wählbaren Zuordnungen: jeder Vertrag, jeder Kredit als Rate und als Sondertilgung.
  List<Zahlungszuordnung> get _zuordnungen => [
        for (final z in widget.ziele)
          if (!z.kredit) (zahlungsart: zahlungsartVertrag, name: z.name),
        for (final z in widget.ziele)
          if (z.kredit) ...[
            (zahlungsart: zahlungsartKreditrate, name: z.name),
            (zahlungsart: zahlungsartSondertilgung, name: z.name),
          ],
      ];

  /// Die Einträge des Felds „Kategorie“ nach dem automatischen: Einnahmen vor
  /// Kategorien nur der Ausgaben bzw. die Ausgaben mit „Kreditraten“, dann
  /// ein gespeicherter Wert, der in keiner Liste steht, zuletzt „Umbuchung“.
  List<String> get _kategorien {
    const umbuchung = buchungskategorieUmbuchung;
    const kreditraten = buchungskategorieKreditraten;
    final namen = <String>{
      if (_eingang)
        for (final k in [...widget.einnahmen, ...widget.ausgaben])
          if (k != kreditraten && k != umbuchung) k,
      if (!_eingang) ...[
        for (final k in widget.ausgaben)
          if (k != umbuchung) k,
        kreditraten,
      ],
      if (_kategorie.isNotEmpty && _kategorie != umbuchung) _kategorie,
    };
    return [...namen, umbuchung];
  }

  @override
  void dispose() {
    _merken.dispose();
    super.dispose();
  }

  /// Eine Wahl im Feld „Kategorie“ ([k] leer heißt „Automatisch“).
  void _kategorieGewaehlt(String k) {
    const umbuchung = buchungskategorieUmbuchung;
    final vorher = _kategorie;
    _kategorie = k;
    // „Automatisch“ folgt wieder der Einordnung: Was der Nutzer davor in
    // diesem Dialog im Feld „Gegenkonto“ gewählt hat, gilt nicht mehr.
    if (_kategorie.isEmpty && vorher.isNotEmpty) {
      _gegenkontoGeaendert = false;
      _gegenkonto = null;
    }
    // Eine Umbuchung geht ins Haushaltsbuch und auf keinen Vertrag. Die
    // Zuordnung davor bleibt gemerkt: Wer zurückwechselt, verliert sie
    // nicht – auch keine gespeicherte Handwahl.
    if (_kategorie == umbuchung && vorher != umbuchung) {
      _zuordnungVorUmbuchung = _zuordnung;
      _ziel = null;
      _zuordnung = null;
    } else if (_kategorie != umbuchung && vorher == umbuchung) {
      // War die Zeile schon als Umbuchung gespeichert, stand vorher
      // keine Zuordnung da: Dann gilt die automatische – dieselbe, die
      // nach dem Speichern auch die Liste zeigt.
      _zuordnung = _zuordnungVorUmbuchung ??
          (widget.buchung.zeile.kategorieManuell == umbuchung
              ? _automatischeZuordnung(_regel).zuordnung
              : null);
    }
    // Bucht die Einordnung die Zeile mit einem Gegenkonto ins Haushaltsbuch
    // oder als Umbuchung, beachtet sie kein Ziel von Hand: Zurück auf
    // „Automatisch“ stehen Ziel und Zuordnung wieder wie beim Öffnen.
    final z = _zeileIn(_gemerkt?.alle);
    if (_kategorie.isEmpty &&
        vorher.isNotEmpty &&
        widget.buchung.zeile.kategorieManuell.isEmpty &&
        z != null &&
        z.status == Importstatus.neuHaushaltsbuch &&
        (z.kategorie == umbuchung || z.gegenkontoId != null)) {
      _ziel = Importziel.von(widget.buchung.zeile.zielManuell);
      _zuordnung = widget.buchung.zuordnung;
      _zuordnungVorUmbuchung = widget.buchung.zuordnung;
    }
  }

  /// Eine Wahl im Feld „Gegenkonto“, während die Regel [regel] gilt. Steht die
  /// Kategorie dabei auf „Automatisch“, wählt der Nutzer damit die Kategorie,
  /// die „Automatisch: …“ nannte – als Wahl von Hand, sichtbar im Feld
  /// „Kategorie“ (es übernimmt den neuen Wert beim Neuaufbau); Ziel und Angebot
  /// bleiben, wie sie waren. Unter „Automatisch“ schreibt der Dialog aus dem
  /// Feld nie eine Wahl.
  void _gegenkontoGewaehlt(int? id, Importregel regel) {
    final kategorie = regel.kategorie;
    setState(() {
      if (_kategorie.isEmpty && kategorie != null) {
        _kategorieGewaehlt(kategorie);
        if (_regel.ziel != regel.ziel) _ziel = regel.ziel;
      }
      _gegenkontoGeaendert = true;
      _gegenkonto = id;
    });
  }

  Future<void> _speichern() async {
    // Ab zwei Konten schreibt der Dialog nur mit frisch geladener Lage und
    // Einordnung; der Knopf ist sonst ohnehin gesperrt.
    final mehrere = _mehrereKonten(ref.read(mehrereKontenProvider), ref.read(kontenProvider));
    if (mehrere && _frischerStand == null) return;
    // Ab zwei Konten schreibt „Speichern“ Wahl, Kästchen und Stichwort auf
    // einmal.
    if (_einordnung case final z?) return _speichernMitKonten(z);
    if (mehrere) return _speichernOhneEinordnung();
    if (!_formular.currentState!.validate()) return;
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    final repo = ref.read(kontoimportRepositoryProvider);
    final regel = _regel;

    // Nur eine Wahl, die von der automatischen Zuordnung abweicht, wird
    // festgehalten – so folgt die Zeile weiter Stichwort und Vorschlag.
    final wahl = regel.ziel == Importziel.zahlungen ? _zuordnung : null;
    final festhalten = wahl != null && wahl != _automatischeZuordnung(regel).zuordnung;

    try {
      await repo.zeileAendern(
        widget.buchung.zeile.id,
        ImportzeilenCompanion(
          kategorieManuell: Value(_kategorie),
          // Eine Umbuchung geht immer ins Haushaltsbuch.
          zielManuell: Value(regel.umbuchung ? '' : _ziel?.bezeichnung ?? ''),
          zahlungsart: Value(festhalten ? wahl.zahlungsart : ''),
          zuordnung: Value(festhalten ? wahl.name : ''),
        ),
      );
    } catch (fehler) {
      // Der Dialog bleibt offen, nennt den Fehler und gibt die Knöpfe frei.
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = 'Die Angaben zur Buchung konnten nicht gespeichert werden. '
            '(${fehlerKurz(fehler)})';
      });
      return;
    }
    try {
      await _stichwortMerken(repo, regel);
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = 'Die Angaben sind gespeichert, das Stichwort „${_merken.text.trimLeft()}“ '
            'konnte aber nicht angelegt werden. (${fehlerKurz(fehler)})';
      });
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// „Speichern“ ab zwei Konten an einer Zeile mit der Einordnung [z]: die
  /// Wahl von Hand samt Gegenkonto, das angehakte Kästchen und das Stichwort
  /// aus „Als Stichwort merken“ in einem Schritt – alles oder nichts.
  Future<void> _speichernMitKonten(Zuordnung z) async {
    if (!_formular.currentState!.validate()) return;
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    final repo = ref.read(kontoimportRepositoryProvider);
    final zeile = widget.buchung.zeile;
    final regel = _geltend(z);
    final wahl = regel.ziel == Importziel.zahlungen ? _zuordnung : null;
    final festhalten = wahl != null && wahl != _automatischeZuordnung(regel).zuordnung;
    final felder = _felderMitKonten(z, regel, _frischerStand);

    // Geschrieben wird, was das Feld zeigt – nur, wenn der Nutzer das Feld
    // oder die Kategorie geändert oder das Ziel einer Zeile mit Kategorie von
    // Hand von „Zahlungen“ aufs Haushaltsbuch gestellt hat. Zurück auf
    // „Automatisch“ ordnet die App die Zeile wieder ganz selbst ein: kein
    // Gegenkonto, auch ohne Feld und auch nach einer gespeicherten Wahl „–“.
    var gegenkonto = const Value<int?>.absent();
    if (_zurueckAufAutomatisch) {
      gegenkonto = const Value(null);
    } else if (felder != null &&
        (_gegenkontoGeaendert ||
            _kategorie != zeile.kategorieManuell ||
            _alsZahlungEingeordnet(z))) {
      gegenkonto = Value(felder.wert ?? gegenkontoKeines);
    }
    final kaestchen = felder?.kaestchen;
    // Steht das Ziel fest, weil die Einordnung die Zeile mit einem Gegenkonto
    // ins Haushaltsbuch bucht, bleibt stehen, was an der Zeile zu Ziel und
    // Zuordnung gespeichert ist: Es gilt wieder, sobald der Nutzer die
    // Kategorie selbst wählt.
    final zielFest = _zielMitGegenkonto(z);

    GemerktesStichwort? gemerkt;
    final merken = _merken.text.trimLeft();
    if (merken.trim().isNotEmpty) {
      final zuordnung = regel.ziel == Importziel.zahlungen ? _zuordnung : null;
      // Eine Sondertilgung ist jedes Mal eine eigene Entscheidung.
      final g = zuordnung?.zahlungsart == zahlungsartSondertilgung ? null : zuordnung;
      // Das Stichwort ordnet künftige Zeilen so ein, wie der Dialog diese beim
      // Speichern zeigt: Ist das Feld zu sehen, zählt sein Konto – auch das
      // der Einordnung –, sonst die Spalte nach diesem Speichern.
      final nachher = felder != null
          ? felder.wert
          : gegenkonto.present
              ? gegenkonto.value
              : zeile.gegenkontoManuell;
      gemerkt = (
        stichwort: merken,
        kategorie: regel.kategorie!,
        ziel: regel.ziel.bezeichnung,
        zahlungsart: g?.zahlungsart,
        zuordnung: g?.name,
        gegenkontoId: _merkkonto(regel, nachher),
      );
    }

    try {
      await repo.zeileSpeichern(
        zeile.id,
        ImportzeilenCompanion(
          kategorieManuell: Value(_kategorie),
          // Eine Umbuchung geht immer ins Haushaltsbuch.
          zielManuell: zielFest
              ? const Value.absent()
              : Value(regel.umbuchung ? '' : _ziel?.bezeichnung ?? ''),
          zahlungsart:
              zielFest ? const Value.absent() : Value(festhalten ? wahl.zahlungsart : ''),
          zuordnung: zielFest ? const Value.absent() : Value(festhalten ? wahl.name : ''),
          gegenkontoManuell: gegenkonto,
        ),
        kaestchen: [if (kaestchen != null && _angehakt(kaestchen)) kaestchen],
        gemerkt: gemerkt,
      );
    } on ImportzeileFehlt {
      // Die Zeile ist inzwischen übernommen oder entfernt.
      if (mounted) _zeileFehlt();
      return;
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = 'Die Angaben zur Buchung konnten nicht gespeichert werden. '
            '(${fehlerKurz(fehler)})';
      });
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// „Speichern“ ab zwei Konten an einer Zeile ohne Einordnung – meist ist
  /// sie inzwischen übernommen oder entfernt: Wahl und Stichwort in einem
  /// Schritt, der prüft, ob die Zeile noch da ist; fehlt sie, wird nichts
  /// angelegt.
  Future<void> _speichernOhneEinordnung() async {
    // Steht die Zeile nicht mehr in der Importliste, sagt der Dialog das,
    // bevor ein Feld noch eine Angabe verlangt, die es dann nicht mehr braucht.
    final liste = ref.read(kontoimportProvider).value;
    if (liste != null && !liste.zeilen.any((b) => b.zeile.id == widget.buchung.zeile.id)) {
      _zeileFehlt();
      return;
    }
    if (!_formular.currentState!.validate()) return;
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    final repo = ref.read(kontoimportRepositoryProvider);
    final regel = _regel;
    final wahl = regel.ziel == Importziel.zahlungen ? _zuordnung : null;
    final festhalten = wahl != null && wahl != _automatischeZuordnung(regel).zuordnung;

    GemerktesStichwort? gemerkt;
    final merken = _merken.text.trimLeft();
    if (merken.trim().isNotEmpty) {
      // Eine Sondertilgung ist jedes Mal eine eigene Entscheidung.
      final g = wahl?.zahlungsart == zahlungsartSondertilgung ? null : wahl;
      gemerkt = (
        stichwort: merken,
        kategorie: regel.kategorie!,
        ziel: regel.ziel.bezeichnung,
        zahlungsart: g?.zahlungsart,
        zuordnung: g?.name,
        gegenkontoId: null,
      );
    }

    try {
      await repo.zeileSpeichern(
        widget.buchung.zeile.id,
        ImportzeilenCompanion(
          kategorieManuell: Value(_kategorie),
          // Eine Umbuchung geht immer ins Haushaltsbuch.
          zielManuell: Value(regel.umbuchung ? '' : _ziel?.bezeichnung ?? ''),
          zahlungsart: Value(festhalten ? wahl.zahlungsart : ''),
          zuordnung: Value(festhalten ? wahl.name : ''),
        ),
        kaestchen: const [],
        gemerkt: gemerkt,
      );
    } on ImportzeileFehlt {
      if (mounted) _zeileFehlt();
      return;
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = 'Die Angaben zur Buchung konnten nicht gespeichert werden. '
            '(${fehlerKurz(fehler)})';
      });
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// Legt das Stichwort aus „Als Stichwort merken“ an, wenn dort etwas steht:
  /// mit Kategorie und Ziel der [regel] und – bei einer Zahlung auf einen
  /// Vertrag oder eine Kreditrate – dem Vertrag oder Kredit; ab zwei Konten
  /// mit [gegenkontoId].
  Future<void> _stichwortMerken(KontoimportRepository repo, Importregel regel,
      {int? gegenkontoId}) async {
    final merken = _merken.text.trimLeft();
    if (merken.trim().isEmpty) return;
    final zuordnung = regel.ziel == Importziel.zahlungen ? _zuordnung : null;
    // Eine Sondertilgung ist jedes Mal eine eigene Entscheidung.
    final gemerkt = zuordnung?.zahlungsart == zahlungsartSondertilgung ? null : zuordnung;
    // Vorn in der Liste, damit das neue Stichwort vor allgemeineren zählt.
    await repo.stichwortSpeichern(
      stichwort: merken,
      kategorie: regel.kategorie!,
      ziel: regel.ziel.bezeichnung,
      zahlungsart: gemerkt?.zahlungsart,
      zuordnung: gemerkt?.name,
      position: 1,
      gegenkontoId: gegenkontoId,
    );
  }

  /// Bucht die Zeile mit dem, was gerade gewählt ist, obwohl sie als bereits
  /// erfasst gilt. Eine Markierung braucht es nicht: Die Zeile verlässt die
  /// Importliste.
  Future<void> _trotzdemUebernehmen() async {
    // Ein zweiter Klick kann den Button noch treffen, bevor er sich sperrt –
    // und buchte dieselbe Zeile ein zweites Mal.
    if (_speichert) return;
    // Ab zwei Konten bucht der Dialog nur, wenn Konten, Lage und Einordnung
    // frisch geladen sind; sonst ginge das Gegenkonto still verloren. Die
    // Gegenseite prüft er an dieser Lage, die Einordnung der Zeile bleibt die
    // vom Öffnen des Dialogs.
    final mehrere = _mehrereKonten(ref.read(mehrereKontenProvider), ref.read(kontenProvider));
    final stand = mehrere ? _frischerStand : null;
    if (mehrere && stand == null) return;
    _pflicht = true;
    final gueltig = _formular.currentState!.validate();
    _pflicht = false;
    if (!gueltig) return;
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    final repo = ref.read(kontoimportRepositoryProvider);
    final regel = _regel;
    final ziel = regel.ziel;
    // Weichen Typ oder Ziel von der Einordnung ab, gilt ihr Gegenkonto nicht
    // mehr – die andere Seite bekäme sonst eines ohne Gegenbuchung.
    final einordnung = widget.buchung.uebertrag;
    final uebertrag = einordnung != null &&
            regel.typ == einordnung.typ &&
            regel.ziel == einordnung.ziel
        ? einordnung
        : null;
    final lage = stand?.lage;
    final gegenseite =
        uebertrag != null && lage != null ? gegenkontoBeimUebernehmen(lage, uebertrag) : null;
    try {
      // Erst buchen: Scheitert es, ist auch kein Stichwort angelegt, und ein
      // zweiter Versuch legt keines doppelt an.
      final zeilen = [
        uebernahmeAus(
          importId: widget.buchung.zeile.id,
          umsatz: _umsatz,
          kategorie: regel.kategorie!,
          ziel: ziel,
          typ: regel.typ,
          zuordnung: ziel == Importziel.zahlungen ? _zuordnung : null,
          kontoId: widget.buchung.konto?.id ?? widget.buchung.zeile.kontoId,
          gegenkontoId: uebertrag?.gegenkontoId,
          gezahltVon: widget.buchung.konto?.inhaber ?? gezahltVonGemeinsam,
        ),
      ];
      final verarbeitetAm = ref.read(stichtagProvider);
      if (mehrere) {
        await repo.uebernehmenMitGegenkonten(zeilen, [?gegenseite], verarbeitetAm: verarbeitetAm);
      } else {
        await repo.uebernehmen(zeilen, verarbeitetAm: verarbeitetAm);
      }
    } on ZahlungszielFehlt catch (fehler) {
      // Der Vertrag oder Kredit ist verschwunden, seit der Dialog ihn anbietet.
      // Das Feld „Zuordnung“ zeigt den Fehler selbst an.
      if (!mounted) return;
      setState(() {
        _ohneZiel = (zuordnung: _zuordnung!, meldung: '$fehler');
        _speichert = false;
      });
      _formular.currentState!.validate();
      return;
    } on ImportzeileFehlt {
      // Die Zeile ist inzwischen übernommen oder entfernt – hier gibt es
      // nichts mehr zu tun.
      if (mounted) _zeileFehlt();
      return;
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = 'Die Buchung konnte nicht übernommen werden – es wurde nichts gebucht. '
            '(${fehlerKurz(fehler)})';
      });
      return;
    }
    // Gebucht ist schon; scheitert nur das Stichwort, sagt es die Ansicht.
    String? stichwortFehlt;
    try {
      // Das Feld „Gegenkonto“ steht hier nicht da; es zählt die gespeicherte
      // Wahl der Zeile.
      await _stichwortMerken(repo, regel,
          gegenkontoId:
              mehrere ? _merkkonto(regel, widget.buchung.zeile.gegenkontoManuell) : null);
    } catch (_) {
      stichwortFehlt = _merken.text.trimLeft();
    }
    // Die Ansicht meldet, wohin gebucht wurde.
    if (mounted) {
      Navigator.of(context).pop<Importdialogergebnis>(
          (ziel: ziel, stichwortFehlt: stichwortFehlt, erledigt: false));
    }
  }

  /// Die Importzeile [id] – die geöffnete oder eine andere offene Zeile der
  /// Liste; null, wenn sie nicht mehr dasteht.
  ImportierteBuchung? _importzeile(int id) => id == widget.buchung.zeile.id
      ? widget.buchung
      : ref.read(kontoimportProvider).value?.zeilen.where((b) => b.zeile.id == id).firstOrNull;

  /// Ob die Wahl im Abschnitt geschrieben werden kann: vollständig, und jede
  /// offene Zeile, die als Zahlung gebucht wird, hat ihren Vertrag oder Kredit.
  bool _abschnittFertig(Uebertragslage lage, Zuordnung z) {
    final a = _abschnittswahl;
    if (z.halt == Halt.gleicherUmsatz) {
      final eintrag = a.umhaengen;
      if (eintrag != null) return z.gleicherUmsatz.contains(eintrag);
      // „Nein …“ bucht mit der Einordnung; eine Zahlung braucht ihren Vertrag.
      return a.anderer && (z.ziel != Importziel.zahlungen || widget.buchung.zuordnung != null);
    }
    final w = a.wahl;
    if (w == null || !wahlVollstaendig(lage, z, w)) return false;
    return wirkung(lage, z, w).every((x) =>
        x.art != Aenderungsart.zeileAlsZahlung || _importzeile(x.seite.id)?.zuordnung != null);
  }

  /// Was aus der offenen Zeile der Änderung [x] wird: Buchung oder Zahlung
  /// mit Typ, Kategorie und Gegenkonto der Änderung.
  Uebernahme _uebernahmeFuer(Bewegungsaenderung x) {
    final b = _importzeile(x.seite.id);
    if (b == null) throw ImportzeileFehlt(x.seite.id);
    final zahlung = x.art == Aenderungsart.zeileAlsZahlung;
    return uebernahmeAus(
      importId: b.zeile.id,
      umsatz: b.pruefung.umsatz,
      kategorie: x.kategorie ?? '',
      ziel: zahlung ? Importziel.zahlungen : Importziel.haushaltsbuch,
      typ: x.typ,
      zuordnung: zahlung ? b.zuordnung : null,
      kontoId: b.konto?.id ?? b.zeile.kontoId,
      gegenkontoId: zahlung ? null : x.gegenkontoId,
      gezahltVon: b.konto?.inhaber ?? gezahltVonGemeinsam,
    );
  }

  /// Schreibt die Wahl im Abschnitt „Übertrag“: Umhängen, „Nein …“ oder das
  /// gewählte Ziel samt angehakten Kästchen. Schließt nach dem Buchen der
  /// geöffneten Zeile mit ihrem Ziel, sonst ohne Ergebnis.
  Future<void> _uebertragUebernehmen() async {
    // Ein zweiter Klick kann den Knopf noch treffen, bevor er sich sperrt.
    if (_speichert) return;
    final id = widget.buchung.zeile.id;
    // Geschrieben wird nur mit frisch geladenem Stand, nie mit dem gemerkten.
    final stand = _frischerStand;
    final z = stand?.alle[id];
    if (stand == null || z == null) return;
    final (:lage, :alle) = stand;
    final a = _abschnittswahl;
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    final repo = ref.read(kontoimportRepositoryProvider);
    final stichtag = ref.read(stichtagProvider);
    Importdialogergebnis? ergebnis;
    try {
      if (a.umhaengen case final eintrag?) {
        await repo.gleichenUmsatzUmhaengen(importId: id, eintrag: eintrag, verarbeitetAm: stichtag);
      } else if (a.anderer) {
        // Die Felder stehen hier nicht da: Es gilt die Einordnung der Zeile.
        final b = widget.buchung;
        final gegenkonto = gegenkontoBeimUebernehmen(lage, z);
        await repo.uebernehmenMitGegenkonten([
          uebernahmeAus(
            importId: id,
            umsatz: _umsatz,
            kategorie: z.kategorie ?? '',
            ziel: z.ziel,
            typ: z.typ,
            zuordnung: z.ziel == Importziel.zahlungen ? b.zuordnung : null,
            kontoId: b.konto?.id ?? b.zeile.kontoId,
            gegenkontoId: z.gegenkontoId,
            gezahltVon: b.konto?.inhaber ?? gezahltVonGemeinsam,
          ),
        ], [?gegenkonto], verarbeitetAm: stichtag);
        ergebnis = (ziel: z.ziel, stichwortFehlt: null, erledigt: false);
      } else {
        final w = a.wahl!;
        final aenderungen = wirkung(lage, z, w);
        final buchen = {
          for (final x in aenderungen)
            if (x.art == Aenderungsart.zeileBuchen || x.art == Aenderungsart.zeileAlsZahlung)
              x.seite.id: _uebernahmeFuer(x),
        };
        // Zugang vor Abgang: So steht das neue Stichwort der Abgangsseite
        // danach an erster Stelle.
        final kaestchen = [
          for (final k in kaestchenZurWahl(lage, alle, z, w).reversed)
            if (_kaestchen[k.schluessel] ?? k.angebot.vorgewaehlt) k.angebot,
        ];
        await repo.uebertragSchreiben(
          (aenderungen: aenderungen, buchen: buchen, kaestchen: kaestchen),
          verarbeitetAm: stichtag,
        );
        final eigene = aenderungen.where((x) =>
            x.seite == (art: Knotenart.zeile, id: id) && buchen.containsKey(x.seite.id));
        if (eigene.firstOrNull case final x?) {
          ergebnis = (
            ziel: x.art == Aenderungsart.zeileAlsZahlung
                ? Importziel.zahlungen
                : Importziel.haushaltsbuch,
            stichwortFehlt: null,
            erledigt: false,
          );
        }
      }
    } on ImportzeileFehlt {
      // Die Zeile ist inzwischen übernommen oder entfernt.
      if (mounted) _zeileFehlt();
      return;
    } on ZahlungszielFehlt catch (fehler) {
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = '$fehler';
      });
      return;
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = 'Die Buchung konnte nicht übernommen werden – es wurde nichts gebucht. '
            '(${fehlerKurz(fehler)})';
      });
      return;
    }
    // Nach „Kein Übertrag“ und dem Umhängen meldet die Ansicht nichts.
    if (mounted) Navigator.of(context).pop<Importdialogergebnis>(ergebnis);
  }

  /// Schließt den Dialog mit der Meldung, dass die Zeile nicht mehr in der
  /// Importliste steht – sie ist inzwischen übernommen oder entfernt.
  void _zeileFehlt() {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text(importzeileFehltText)));
    Navigator.of(context).pop();
  }

  /// Nimmt die Zeile nach einer Rückfrage aus der Importliste und merkt sie
  /// sich als entfernt, damit das nächste Einlesen sie überspringt.
  Future<void> _entfernen() async {
    final umsatztext = _umsatz.text;
    final bestaetigt = await rueckfrage(
      context,
      titel: 'Aus der Importliste entfernen?',
      text: '${umsatztext.isEmpty ? 'Die Buchung' : '„$umsatztext“'} wird aus der Importliste '
          'genommen und beim nächsten Einlesen übersprungen. Im Dialog „Kontoauszug einlesen“ '
          'kannst du früher entfernte Umsätze wieder aufnehmen.',
      bestaetigen: 'Entfernen',
    );
    if (!bestaetigt || !mounted) return;
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    try {
      await ref.read(kontoimportRepositoryProvider).zeileEntfernen(
            widget.buchung.zeile.id,
            verarbeitetAm: ref.read(stichtagProvider),
          );
    } on ImportzeileFehlt {
      if (mounted) _zeileFehlt();
      return;
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = 'Die Buchung konnte nicht aus der Importliste entfernt werden. '
            '(${fehlerKurz(fehler)})';
      });
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// Merkt sich die Zeile nach einer Rückfrage als erledigt: Sie verlässt die
  /// Importliste, ihr erster Zwilling gilt als der Eintrag, der sie erfasst.
  Future<void> _alsErledigtMerken() async {
    final bestaetigt = await rueckfrage(
      context,
      titel: 'Als erledigt merken?',
      text: 'Die bereits erfasste Buchung wird aus der Importliste genommen und beim nächsten '
          'Einlesen übersprungen. Haushaltsbuch und Zahlungen bleiben unverändert.',
      bestaetigen: 'Als erledigt merken',
    );
    if (!bestaetigt || !mounted) return;
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    try {
      await ref.read(kontoimportRepositoryProvider).alsErledigtMerken(
            erledigungen([widget.buchung]),
            verarbeitetAm: ref.read(stichtagProvider),
          );
    } on ImportzeileFehlt {
      if (mounted) _zeileFehlt();
      return;
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = 'Die Buchung konnte nicht als erledigt gemerkt werden. '
            '(${fehlerKurz(fehler)})';
      });
      return;
    }
    if (mounted) {
      Navigator.of(context).pop<Importdialogergebnis>(
          (ziel: null, stichwortFehlt: null, erledigt: true));
    }
  }

  /// Das Band über den Feldern, wenn die Kategorie oder die gemerkte
  /// Zuordnung des Stichworts nicht so gilt, wie man erwarten könnte.
  String? _band(Importregel regel, Zuordnungsergebnis automatisch) {
    final stichwort = _stichwort?.stichwort.trim() ?? '';
    const selbst = 'wähle den Vertrag oder Kredit selbst.';
    switch (regel.grund) {
      case Kategoriegrund.kreditratenStichwort when _kategorie.isEmpty:
        return 'Das Stichwort „$stichwort“ ordnet „Kreditraten“ zu, aber dies ist ein Eingang. '
            'Er wird nicht als Kreditrate gebucht – wähle die Kategorie selbst.';
      case Kategoriegrund.kreditratenHandwahl:
        return 'Für diese Zeile ist „Kreditraten“ gewählt, aber dies ist ein Eingang. Er wird '
            'nicht als Kreditrate gebucht – wähle die Kategorie selbst.';
      case Kategoriegrund.sonstigesFehlt when _kategorie.isEmpty:
        return 'Ein Eingang zum Stichwort „$stichwort“ gehört zu „Sonstiges“ bei den Einnahmen – '
            'diese Kategorie fehlt dort. Wähle die Kategorie selbst oder lege „Sonstiges“ in den '
            'Einstellungen an.';
      default:
    }
    final mangel = automatisch.mangel;
    if (regel.ziel != Importziel.zahlungen || mangel == null) return null;
    // Wer selbst etwas anderes wählt, braucht den Hinweis nicht mehr.
    if (_zuordnung != automatisch.zuordnung) return null;
    final name = _stichwort?.zuordnung ?? '';
    final vorschlag = automatisch.zuordnung != null;
    return switch (mangel) {
      Stichwortmangel.beendet => 'Das Stichwort „$stichwort“ zeigt auf den beendeten Vertrag '
          '„$name“ – ${vorschlag ? 'die App schlägt selbst einen Vertrag vor.' : selbst}',
      Stichwortmangel.fehlt => 'Das Stichwort „$stichwort“ zeigt auf „$name“, den es nicht mehr '
          'gibt – ${vorschlag ? 'die App schlägt selbst einen Vertrag vor.' : selbst} '
          '„Daten prüfen“ räumt das auf.',
    };
  }

  /// Der Hilfetext unter „Zuordnung“: woher die gewählte Zuordnung kommt.
  String _zuordnungHilfe(Zuordnungsergebnis automatisch) {
    if (_zuordnungen.isEmpty) return 'Noch kein Vertrag oder Kredit angelegt';
    final zuordnung = _zuordnung;
    if (zuordnung == null) return 'Vertrag oder Kredit, auf den die Zahlung gebucht wird';
    final zeile = widget.buchung.zeile;
    if (widget.buchung.herkunft == Zuordnungsherkunft.handwahl &&
        zuordnung == (zahlungsart: zeile.zahlungsart, name: zeile.zuordnung)) {
      return 'von Hand gewählt';
    }
    if (zuordnung == automatisch.zuordnung) {
      switch (automatisch.herkunft) {
        case Zuordnungsherkunft.stichwort:
          return 'gemerkt am Stichwort „${_stichwort?.stichwort.trim() ?? ''}“';
        case Zuordnungsherkunft.vorschlag:
          return 'vorgeschlagen nach Name, Anbieter oder Vertragsnummer';
        case Zuordnungsherkunft.handwahl || null:
      }
    }
    return 'von Hand gewählt';
  }

  /// Der Hilfetext unter „Als Stichwort merken“: was das Stichwort künftig bewirkt.
  String _merkenHilfe(Importregel regel) {
    final kategorie = regel.kategorie;
    final zuordnung = _zuordnung;
    // Ein Stichwort für das Guthaben träfe auch die Abschläge; die Feldprüfung
    // lehnt es ab.
    if (regel.vertragspartner) {
      return 'hier nicht möglich – auch die Abschläge gingen dann nach „Sonstiges“';
    }
    if (kategorie != null && !regel.umbuchung) {
      if (_eingang && regel.ziel == Importziel.haushaltsbuch) {
        switch (buchungswirkung(regel.typ!)) {
          case Buchungswirkung.einnahme || Buchungswirkung.erstattung:
            return 'optional – künftige Buchungen mit diesem Text, auch Abbuchungen, bekommen '
                '„$kategorie“';
          default:
        }
      }
      if (!_eingang && regel.ziel == Importziel.zahlungen && zuordnung != null) {
        return zuordnung.zahlungsart == zahlungsartSondertilgung
            ? 'optional – merkt Kategorie und Ziel; eine Sondertilgung wählst du jedes Mal selbst'
            : 'optional – künftige Abbuchungen mit diesem Text gehen auf „${zuordnung.name}“';
      }
    }
    return 'optional – künftige Importe mit diesem Text werden genauso zugeordnet';
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // Ab zwei Konten nennt der Hinweis das Konto der Zeile.
    final konto = widget.buchung.konto;
    final kontenwert = ref.watch(kontenProvider);
    final mehrere = _mehrereKonten(ref.watch(mehrereKontenProvider), kontenwert);
    final hinweis = [
      datumText(_umsatz.buchungstag),
      if (_umsatz.text.isNotEmpty) _umsatz.text,
      euroMitVorzeichen(_umsatz.betrag),
      if (mehrere) konto?.name ?? 'unbekanntes Konto',
    ].join(' · ');
    final kopf = widget.buchung.vorAnfang
        // Die Zeile direkt unter dem Hinweis gehört zu ihm; der Abstand zu den
        // Feldern bleibt der des Hinweises.
        ? Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(hinweis, style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer)),
                const SizedBox(height: Mass.abstand4),
                Text(
                  'vor dem Anfangsstand – zählt nicht zum Kontostand',
                  style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                ),
              ],
            ),
          )
        : Dialoghinweis(hinweis);

    // Ab zwei Konten zeichnet der Dialog mit dem letzten geladenen Stand von
    // Lage und Einordnung. Lädt eine der Quellen neu oder hat sie einen
    // Fehler – auch die Konten –, bleibt er stehen, und „Speichern“ bzw.
    // „Übernehmen“ ist gesperrt, ebenso „Trotzdem übernehmen“ – auch beim
    // ersten Laden, sonst speicherte der Dialog wie mit einem Konto.
    var wartet = false;
    if (mehrere) {
      final lagewert = ref.watch(uebertragslageProvider);
      final einordnungswert = ref.watch(einordnungProvider);
      wartet = !_geladen(kontenwert) || !_geladen(lagewert) || !_geladen(einordnungswert);
      if (!wartet) _gemerkt = (lage: lagewert.requireValue, alle: einordnungswert.requireValue);
    }
    final stand = mehrere ? _gemerkt : null;

    // Ab zwei Konten steht bei möglichen Überträgen der Abschnitt „Übertrag“
    // statt der Felder.
    if (mehrere) {
      if (_uebertragsdialog(kopf, text, stand, wartet: wartet) case final dialog?) return dialog;
    }

    // Ab zwei Konten rechnet jede Stelle mit derselben Regel: bei
    // „Automatisch“ ohne gespeicherte Wahl mit der Einordnung, wie die Liste.
    final z = _zeileIn(stand?.alle);
    final lage = stand?.lage;
    final ohneHandwahl = _ohneHandwahl(z);
    final nachEinordnung = ohneHandwahl && _kategorie.isEmpty;
    final regel = _geltend(z);
    final automatisch = _automatischeZuordnung(regel);
    final zahlung = regel.ziel == Importziel.zahlungen;
    final umbuchung = regel.umbuchung;
    // Bucht die Einordnung die Zeile mit einem Gegenkonto ins Haushaltsbuch,
    // steht das Ziel fest wie bei einer Umbuchung.
    final zielMitGegenkonto = _zielMitGegenkonto(z);
    final zielFest = umbuchung || zielMitGegenkonto;

    // Die automatischen Einträge rechnen ohne die Wahl im jeweiligen Feld.
    // Ab zwei Konten nennt der Eintrag der Kategorie, was „Automatisch“
    // nach der Einordnung ergäbe – auch, während eine Kategorie gewählt ist.
    final ohneKategorie = _regelMit('', _ziel).kategorie;
    final automatischeKategorie = ohneHandwahl
        ? z!.kategorie ?? 'keine'
        : ohneKategorie ?? (_stichwort == null ? 'kein Stichwort passt' : 'keine');
    final automatischesZiel = nachEinordnung ? z!.ziel : _regelMit(_kategorie, null).ziel;

    final zuordnungen = _zuordnungen;
    final bereitsErfasst = widget.buchung.bereitsErfasst;
    final zwillinge = widget.buchung.zwillinge;
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    // Fragt die Einordnung nach dem anderen Konto, sagt das ihr eigenes Band.
    final grund = nachEinordnung && z!.status == Importstatus.kategorieFehlt && lage != null
        ? grundband(lage, z)
        : null;
    final band = grund ?? _band(regel, automatisch);
    // Liegt der Eintrag, der die Zeile schon abbildet, an einem anderen Tag,
    // nennt ihn ein Band statt Satz und Tabelle.
    final fensterZwilling = z?.fensterZwilling;
    final fensterband = bereitsErfasst &&
            lage != null &&
            fensterZwilling != null &&
            lage.buchungen.any((b) => b.id == fensterZwilling.id)
        ? fensterZwillingBand(lage, z!)
        : null;
    final felder = _felderMitKonten(z, regel, stand);
    final feldkaestchen = felder?.kaestchen;

    return Dialograhmen(
      titel: 'Importierte Buchung',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichert || wartet ? null : _speichern,
      onLoeschen: _speichert ? null : _entfernen,
      loeschenText: 'Entfernen',
      nebenaktionText: bereitsErfasst ? 'Trotzdem übernehmen' : null,
      onNebenaktion: _speichert || wartet ? null : _trotzdemUebernehmen,
      zweiteNebenaktionText:
          bereitsErfasst && zwillinge.isNotEmpty ? 'Als erledigt merken' : null,
      onZweiteNebenaktion: _speichert ? null : _alsErledigtMerken,
      aktionsabstand: Mass.abstand8,
      kinder: [
        kopf,
        if (band != null) ...[
          Hinweisband(typ: StatusTyp.warnung, text: band),
          const SizedBox(height: Mass.abstand20),
        ],
        if (bereitsErfasst && fensterband != null) ...[
          Hinweisband(typ: StatusTyp.info, text: fensterband),
          const SizedBox(height: Mass.abstand12),
          const Dialogfusstext(_zwillingFusstext),
        ] else if (bereitsErfasst) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand12),
            child: Text(
              zwillinge.length > 1
                  ? 'Gilt als bereits erfasst: Mit diesem Datum und diesem Betrag stehen schon '
                      '${zwillinge.length} Einträge in der App.'
                  : 'Gilt als bereits erfasst: Mit diesem Datum und diesem Betrag steht schon '
                      'ein Eintrag in der App.',
              style: normal,
            ),
          ),
          if (zwillinge.isNotEmpty)
            Datentabelle(
              rollend: false,
              zeilenhoehe: 44,
              mindestbreite: 480,
              spalten: const [
                Tabellenspalte('Erfasst in', breite: 120),
                Tabellenspalte('Beschreibung'),
                Tabellenspalte('Kategorie / Zuordnung', breite: 190),
              ],
              zeilen: zwillinge.length,
              zellen: (context, i) {
                final (wo, was, wohin, typ) = _zwillingText(zwillinge[i]);
                Text zeile(String t, TextStyle? stil) =>
                    Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: stil);
                return [
                  zeile(wo, normal),
                  zeile(was, normal),
                  if (typ == null)
                    zeile(wohin, normal)
                  else
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        zeile(wohin, normal),
                        zeile(typ, text.bodySmall?.copyWith(color: AppFarben.textSekundaer)),
                      ],
                    ),
                ];
              },
            ),
          const SizedBox(height: Mass.abstand12),
          const Dialogfusstext(_zwillingFusstext),
        ],
        Formularzeile(felder: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _kategorie,
            decoration: const InputDecoration(labelText: 'Kategorie'),
            items: [
              DropdownMenuItem(
                value: '',
                child: Text(
                  'Automatisch: $automatischeKategorie',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              for (final k in _kategorien)
                DropdownMenuItem(
                  value: k,
                  child: Text(k, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (k) => setState(() => _kategorieGewaehlt(k ?? '')),
            validator: (_) => _pflicht && _regel.kategorie == null
                ? 'Zum Übernehmen eine Kategorie wählen'
                : null,
          ),
          DropdownButtonFormField<Importziel?>(
            isExpanded: true,
            // „Automatisch“ hängt von der Kategorie ab, die Sperre von
            // „Umbuchung“ bzw. dem Gegenkonto der Einordnung.
            key: ValueKey((automatischesZiel, umbuchung, zielMitGegenkonto)),
            icon: _pfeil,
            initialValue: zielFest ? Importziel.haushaltsbuch : _ziel,
            decoration: InputDecoration(
              labelText: 'Ziel',
              helperText: umbuchung
                  ? 'Umbuchungen gehen ins Haushaltsbuch'
                  : zielMitGegenkonto
                      ? zielMitGegenkontoText
                      : _eingang && zahlung
                          ? 'Ein Eingang als Zahlung senkt bei einem Kredit die Restschuld'
                          : null,
              helperMaxLines: 4,
            ),
            items: [
              DropdownMenuItem(
                value: null,
                child: Text(
                  'Automatisch: ${automatischesZiel.bezeichnung}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              for (final z in Importziel.values)
                DropdownMenuItem(value: z, child: Text(z.bezeichnung)),
            ],
            onChanged: zielFest ? null : (z) => setState(() => _ziel = z),
          ),
        ]),
        if (felder != null)
          Formularzeile(felder: [
            Gegenkontofeld(
              angebot: felder.angebot,
              wert: felder.wert,
              hilfetext: _zurueckAufAutomatisch
                  ? gegenkontoAutomatischText
                  : _eingang && _kategorie == buchungskategorieUmbuchung && felder.wert == null
                      ? gegenkontoHandwahlText
                      : null,
              onChanged: (id) => _gegenkontoGewaehlt(id, regel),
            ),
            const SizedBox.shrink(),
          ]),
        if (zahlung)
          Formularzeile(felder: [
            DropdownButtonFormField<Zahlungszuordnung>(
              isExpanded: true,
              icon: _pfeil,
              initialValue: zuordnungen.contains(_zuordnung) ? _zuordnung : null,
              decoration: InputDecoration(
                labelText: 'Zuordnung',
                helperText: _zuordnungHilfe(automatisch),
              ),
              items: [
                for (final z in zuordnungen)
                  DropdownMenuItem(
                    value: z,
                    child: Text(zuordnungText(z), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (z) => setState(() => _zuordnung = z),
              validator: (z) {
                if (z != null && z == _ohneZiel?.zuordnung) return _ohneZiel!.meldung;
                return _pflicht && z == null
                    ? 'Zum Übernehmen einen Vertrag oder Kredit wählen'
                    : null;
              },
            ),
          ]),
        Padding(
          padding: const EdgeInsets.only(bottom: Mass.abstand20),
          child: Text(
            vorschausatz(
              regel: regel,
              umsatz: _umsatz,
              zuordnung: zahlung ? _zuordnung : null,
            ),
            style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
          ),
        ),
        if (feldkaestchen != null && lage != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand12),
            child: Kaestchenzeile(
              titel: kaestchenTitel(lage, feldkaestchen),
              satz: kaestchenUntertitel(lage, feldkaestchen, angehakt: _angehakt(feldkaestchen)),
              angehakt: _angehakt(feldkaestchen),
              onChanged: (v) => setState(
                  () => _feldkaestchen = {..._feldkaestchen, _schluessel(feldkaestchen): v}),
            ),
          ),
        Formularzeile(felder: [
          TextFormField(
            controller: _merken,
            decoration: InputDecoration(
              labelText: 'Als Stichwort merken',
              helperText: _merkenHilfe(regel),
              helperMaxLines: 2,
            ),
            validator: (t) {
              final stichwort = (t ?? '').trimLeft();
              if (stichwort.trim().isEmpty) return null;
              final geltend = _geltend(_einordnung);
              if (geltend.vertragspartner) {
                return 'Nicht möglich: Auch die Abschläge gingen dann nach „Sonstiges“.';
              }
              if (geltend.kategorie == null) return 'Erst eine Kategorie wählen';
              return enthaeltMuster(_umsatz.text, stichwort)
                  ? null
                  : 'Kommt im Text dieser Buchung nicht vor';
            },
          ),
        ]),
        ?_fehlerzeile(text),
      ],
    );
  }

  /// Was an der Datenbank gescheitert ist, über der Knopfzeile.
  Widget? _fehlerzeile(TextTheme text) => switch (_fehler) {
        final fehler? => Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Text(fehler, style: text.bodySmall?.copyWith(color: AppFarben.statusKritisch)),
          ),
        null => null,
      };

  /// Der Dialog mit dem Abschnitt „Übertrag“ ab zwei Konten; null, wenn die
  /// Zeile die Felder zeigt (ohne Einordnung, bereits erfasst, ohne Halt).
  /// Er zeichnet mit [stand]; solange er [wartet], ist alles darin gesperrt.
  Widget? _uebertragsdialog(Widget kopf, TextTheme text, Uebertragsstand? stand,
      {required bool wartet}) {
    final id = widget.buchung.zeile.id;
    final lage = stand?.lage;
    final alle = stand?.alle;
    final z = alle?[id];
    if (z != null) _imAbschnitt = mitUebertragsabschnitt(z);
    if (!_imAbschnitt) return null;
    if (lage != null && alle != null && z != null) {
      // Halt, Kandidaten oder der zugeteilte Kandidat haben sich geändert (oder
      // der Abschnitt steht zum ersten Mal da): Die Wahl beginnt mit der Vorwahl.
      final stand = abschnittsstand(z);
      if (stand != _abschnittsstand) {
        _abschnittsstand = stand;
        _abschnittswahl = abschnittsvorwahl(lage, alle, z);
        _kaestchen = const {};
      }
    }
    // Die andere offene Zeile einer Wahl kommt aus der Liste.
    ref.watch(kontoimportProvider);
    final frei = !_speichert &&
        !wartet &&
        lage != null &&
        z != null &&
        _abschnittFertig(lage, z);
    return Dialograhmen(
      titel: 'Importierte Buchung',
      formular: _formular,
      breite: 608,
      enterSpeichert: false,
      speichernText: 'Übernehmen',
      onSpeichern: frei ? _uebertragUebernehmen : null,
      onLoeschen: _speichert ? null : _entfernen,
      loeschenText: 'Entfernen',
      aktionsabstand: Mass.abstand8,
      kinder: [
        kopf,
        Uebertragsabschnitt(
          zeileId: id,
          wahl: _abschnittswahl,
          onWahl: (w) => setState(() {
            _abschnittswahl = w;
            _fehler = null;
          }),
          kaestchen: _kaestchen,
          onKaestchen: (k, v) => setState(() => _kaestchen = {..._kaestchen, k: v}),
          gesperrt: _speichert || wartet,
          stand: stand,
        ),
        ?_fehlerzeile(text),
      ],
    );
  }
}
