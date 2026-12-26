import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
import '../../data/posten_repository.dart' show Postenart, kostenartFix;
import '../../domain/konten/konten.dart';
import '../../domain/konten/kontostand.dart';
import '../../domain/kontoimport/kontoimport.dart' show Importziel;
import '../../domain/kontoimport/stichwortkaestchen.dart';
import '../../domain/kontoimport/zuordnung_konten.dart';
import '../../domain/steuer/steuerbelege.dart' show Steuerbeleg;
import '../design/tokens.dart';
import '../posten/posten_anbieter.dart' show postenuebersichtProvider;
import '../steuer/beleg_aus_zahlung.dart';
import '../steuer/steuer_anbieter.dart' show belegquellenProvider;
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import '../zahlungen/zahlungen_anbieter.dart';
import '../zahlungen/zahlungshinweise.dart';
import 'buchungshinweise.dart';
import 'gegenbuchung_anbieter.dart' show buchungenInPaarProvider, uebertraegeRepositoryProvider;
import 'gegenbuchungstexte.dart';
import 'haushaltsbuch_anbieter.dart';
import 'importregel.dart' show passendesStichwort, stichwortkernAus;
import 'kaestchentexte.dart';
import 'konten_anbieter.dart';
import 'kontoimport_anbieter.dart'
    show buchungenImVerlaufProvider, einordnungProvider, stichwortzeilenProvider;
import 'uebertrag_abschnitt.dart' show Kaestchenzeile;
import 'uebertragslage_anbieter.dart';
import 'umbuchungspaare_anbieter.dart';

/// Hilfetext unter „Kategorie“ bei einer Erstattung.
const _erstattungHilfe = 'Mindert die Ausgaben dieser Kategorie im Monat des Datums.';

/// Hilfetext unter der gesperrten „Kategorie“ einer Umbuchung.
const _umbuchungHilfe = 'Umbuchungen zählen weder als Einnahme noch als Ausgabe.';

/// Hilfetext unter „Beschreibung“ je Richtung einer Umbuchung, solange kein
/// geführtes Gegenkonto gewählt ist: Dann steht das Gegenkonto in der
/// Beschreibung. Die anderen Typen haben dort keinen Hilfetext.
const _kontohinweis = {
  buchungstypUmbuchungAbgang:
      'Nenne hier das Konto, auf das das Geld geht – z. B. „Übertrag auf Tagesgeld“.',
  buchungstypUmbuchungZugang:
      'Nenne hier das Konto, von dem das Geld kommt – z. B. „Übertrag vom Tagesgeld“.',
};

/// Hilfetext unter „Gegenkonto“ einer Ausgabe.
const _sparrateHilfe =
    'Nur für eine Sparrate auf eines deiner Sparkonten: Sie bleibt Ausgabe in Budget und '
    'Sparquote.';

/// Text des Info-Bands beim Löschen einer Buchung aus einem eingelesenen Auszug.
const _verlaufsatzLoeschen =
    'Liest du einen Kontoauszug mit dieser Buchung noch einmal ein, erscheint sie wieder als neu.';

/// Der Name des Kontos [id]; „unbekanntes Konto“, wenn [konten] es nicht kennt.
/// Auch für die Zahlungsdialoge.
String kontoname(int id, Iterable<KontoZeile> konten) {
  for (final k in konten) {
    if (k.id == id) return k.name;
  }
  return 'unbekanntes Konto';
}

KontoZeile? _kontoMitId(int? id, Iterable<KontoZeile> konten) {
  for (final k in konten) {
    if (k.id == id) return k;
  }
  return null;
}

/// Das Anfangsdatum eines Kontos, nur wenn auch ein Anfangsstand gesetzt ist.
DateTime? kontoanfang(KontoZeile? k) => k?.anfangsstand == null ? null : k!.anfangsstandAm;

/// Der Feldfehler, wenn das Konto [id] geschlossen ist und [datum] nach dem
/// Schließtag liegt; bis einschließlich zum Schließtag ist es wählbar.
String? _geschlossenFehler(int? id, Iterable<KontoZeile> konten, DateTime? datum) {
  final konto = _kontoMitId(id, konten);
  final geschlossen = konto?.geschlossenAm;
  if (konto == null || geschlossen == null || datum == null) return null;
  if (!nurDatum(datum).isAfter(nurDatum(geschlossen))) return null;
  return '„${konto.name}“ ist seit dem ${datumText(geschlossen)} geschlossen.';
}

/// Ein Eintrag eines Kontomenüs: ein geschlossenes Konto gedämpft, der ganze Name
/// im Tooltip.
DropdownMenuItem<int> _kontoEintrag(KontoZeile k) => DropdownMenuItem(
      value: k.id,
      child: Tooltip(
        message: kontoAnzeige(k),
        excludeFromSemantics: true,
        child: Text(
          kontoAnzeige(k),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: k.geschlossenAm == null ? null : const TextStyle(color: AppFarben.textTertiaer),
        ),
      ),
    );

/// Das Pflichtfeld „Konto“ der Buchungs- und Zahlungsdialoge mit allen
/// [konten] in ihrer Reihenfolge. Ein gespeicherter [wert], den die Liste
/// nicht kennt, bleibt als letzter Eintrag „unbekanntes Konto“ stehen. Der
/// Feldfehler nennt ein leeres Feld und ein Konto, das am Tag aus [datum]
/// schon geschlossen ist.
///
/// [key] muss sich ändern, wenn der Dialog [wert] selbst setzt: Das Feld
/// übernimmt seinen Wert nur beim ersten Bauen.
Widget kontofeld({
  required Key key,
  required List<KontoZeile> konten,
  required int? wert,
  required DateTime? Function() datum,
  required ValueChanged<int?> onChanged,
}) {
  final unbekannt = wert != null && _kontoMitId(wert, konten) == null ? wert : null;
  final eintraege = [
    for (final k in konten) (k.id, kontoAnzeige(k)),
    if (unbekannt != null) (unbekannt, kontoAnzeigeZuId(unbekannt, konten)),
  ];
  return DropdownButtonFormField<int>(
    key: key,
    isExpanded: true,
    icon: const Icon(Icons.keyboard_arrow_down, size: 20),
    initialValue: wert,
    decoration: const InputDecoration(labelText: 'Konto'),
    items: [
      for (final k in konten) _kontoEintrag(k),
      if (unbekannt != null)
        DropdownMenuItem(
          value: unbekannt,
          child: Text(kontoAnzeigeZuId(unbekannt, konten), overflow: TextOverflow.ellipsis),
        ),
    ],
    // Geschlossen steht der Name ohne Dämpfung, ein langer ganz im Tooltip.
    selectedItemBuilder: (_) => [
      for (final (_, text) in eintraege)
        Tooltip(
          message: text,
          excludeFromSemantics: true,
          child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
    ],
    validator: (id) => id == null ? 'Konto wählen' : _geschlossenFehler(id, konten, datum()),
    onChanged: onChanged,
  );
}

/// Dialog zum Anlegen und Bearbeiten einer Ist-Buchung
/// (Figma: „Dialog · Buchung bearbeiten“). Schließt nach dem Speichern mit
/// dem Datum der Buchung, nach dem Löschen und beim Abbrechen ohne Wert.
class BuchungDialog extends ConsumerStatefulWidget {
  const BuchungDialog({super.key, this.bisher, required this.vorgabeDatum, this.vorgabeKonto});

  /// Die zu bearbeitende Buchung; `null` legt eine neue an.
  final BuchungZeile? bisher;

  /// Datum, mit dem eine neue Buchung vorbelegt ist.
  final DateTime vorgabeDatum;

  /// Konto, mit dem eine neue Buchung angelegt wird; ohne es (oder für ein
  /// geschlossenes Konto) das Hauptkonto. Eine bearbeitete Buchung behält ihr
  /// Konto.
  final int? vorgabeKonto;

  @override
  ConsumerState<BuchungDialog> createState() => _BuchungDialogState();
}

class _BuchungDialogState extends ConsumerState<BuchungDialog> {
  final _formular = GlobalKey<FormState>();
  late final _datum = DatumController(
    art: Datumsart.vergangen,
    text: datumText(widget.bisher?.datum ?? widget.vorgabeDatum),
  );
  late final _beschreibung = TextEditingController(text: widget.bisher?.beschreibung);
  late final _betrag = TextEditingController(
    text: widget.bisher == null ? '' : zahlText(widget.bisher!.betrag),
  );
  late String _typ = widget.bisher?.typ ?? buchungstypAusgabe;

  late String? _kategorie = _gespeicherteKategorie;

  /// Der rote Satz über der Knopfzeile, wenn Speichern oder Löschen scheitert.
  String? _fehler;

  /// Ein gespeicherter Typ, den die App nicht kennt: Er bleibt als eigener
  /// Eintrag wählbar und wird unverändert zurückgeschrieben.
  late final String? _unbekannterTyp = widget.bisher != null &&
          buchungswirkung(widget.bisher!.typ) == Buchungswirkung.unbekannt
      ? widget.bisher!.typ
      : null;

  /// Feld „Konto“ (ab zwei Konten). Gesetzt wird es, sobald die Konten
  /// geladen sind; danach überschreibt keine Vorbelegung den Wert mehr.
  int? _konto;
  bool _kontoGesetzt = false;
  bool _kontoGewaehlt = false;

  /// Zählt, wie oft der Dialog „Konto“ selbst gesetzt hat – für den Schlüssel
  /// des Felds.
  int _kontoFassung = 0;

  /// Das gespeicherte Gegenkonto der bearbeiteten Buchung; eine 0 gilt wie
  /// kein Gegenkonto.
  int? get _gespeichertesGegenkonto => switch (widget.bisher?.gegenkontoId) {
        null || gegenkontoKeines => null,
        final id => id,
      };

  /// Feld „Gegenkonto“.
  late int? _gegenkonto = _gespeichertesGegenkonto;

  /// Kästchen „Gegenbuchung anlegen“: `null` folgt der Vorbelegung (an, außer das
  /// Gegenkonto hat einen Einlesevorgang), sonst die Wahl des Nutzers.
  bool? _anlegenGewaehlt;

  /// Kästchen „… mit umstellen“.
  bool _umstellen = true;

  /// „Wieder als … führen“ wurde gedrückt.
  bool _zurueckgenommen = false;

  /// Der Typ wurde im Dialog gewechselt.
  bool _typGewechselt = false;

  /// Die beim Öffnen gefundene Gegenseite; spätere Werte des Anbieters ändern
  /// sie nicht, sonst löste das eigene Speichern das Paar vor dem Schließen.
  Gegenseite? _gegenseite;
  bool _gegenseiteGelesen = false;

  /// Ob die Buchung beim Öffnen in irgendeinem Paar stand – eng oder weit,
  /// auch mit einer Zahlung. Nur dann zählt das, wenn es mehrere Konten gibt.
  bool _inPaar = false;
  bool _paarGelesen = false;

  /// Kästchen „Neues Stichwort …“ beim Umstellen auf „Umbuchung (Abgang)“;
  /// [_kaestchenKonto] ist das Gegenkonto, für das es zuletzt vorbelegt wurde.
  bool _stichwortKaestchen = false;
  int? _kaestchenKonto;

  /// Zweites Kästchen beim Kontowechsel: Das Stichwort der Gegenbuchung nennt
  /// künftig das neue Konto.
  bool _stichwortMitziehen = true;

  /// Was der letzte Aufbau angeboten hat – Speichern schreibt danach.
  bool _gegenkontofeld = false;
  bool _mitAnlegen = false;
  bool _mitUmstellen = false;
  bool _mitVorher = false;
  Kaestchenangebot? _stichwortangebot;
  StichwortZeile? _mitzuziehendes;

  /// Der Steuerbeleg, der gerade aus diesem Dialog angelegt oder verbunden
  /// wurde. Gemerkt sind nur Nummer und Weg: Das Band dazu steht nur, solange
  /// die Buchung wirklich mit ihm verbunden ist, und nennt seinen heutigen Stand.
  ({int belegId, bool verbunden})? _gerade;

  @override
  void initState() {
    super.initState();
    // Das Band zum abgeschlossenen Jahr folgt jeder Eingabe in Datum und
    // Betrag – beim Anlegen wie beim Bearbeiten.
    _datum.addListener(_neuZeichnen);
    _betrag.addListener(_neuZeichnen);
    // Auch eine neue Beschreibung sperrt den Weg zum Steuerbeleg.
    _beschreibung.addListener(_neuZeichnen);
  }

  void _neuZeichnen() => setState(() {});

  @override
  void dispose() {
    _datum.dispose();
    _beschreibung.dispose();
    _betrag.dispose();
    super.dispose();
  }

  /// Text eines Eintrags im aufgeklappten Typmenü.
  String _typEintrag(String typ) =>
      buchungswirkung(typ) == Buchungswirkung.erstattung ? 'Erstattung (mindert Ausgaben)' : typ;

  /// Die Kategorien, die der Typ [typ] anbietet – ohne den Zusatz des aktuellen Werts.
  List<String> _grundliste(String typ, List<String> einnahmen, List<String> ausgaben) =>
      switch (buchungswirkung(typ)) {
        Buchungswirkung.einnahme => einnahmen,
        Buchungswirkung.ausgabe ||
        Buchungswirkung.unbekannt =>
          [...ausgaben, buchungskategorieKreditraten],
        // Eine Kreditrate wird nicht erstattet.
        Buchungswirkung.erstattung => [
            for (final k in ausgaben)
              if (k != buchungskategorieKreditraten) k,
          ],
        Buchungswirkung.neutral => const [buchungskategorieUmbuchung],
      };

  /// Das gespeicherte Konto der bearbeiteten Buchung; eine leere Kontospalte
  /// gehört zum Konto aus der Umstellung.
  int? _bisherKonto(int? bestand) {
    final bisher = widget.bisher;
    if (bisher == null) return null;
    return bestand == null ? bisher.kontoId : kontoVon(bisher.kontoId, bestand);
  }

  /// Die gespeicherte Kategorie, wie das Feld sie zeigt: Eine Umbuchung steht
  /// immer unter „Umbuchung“, auch wenn fremde Daten etwas anderes gespeichert
  /// haben.
  String? get _gespeicherteKategorie => switch (widget.bisher) {
        null => null,
        final b when buchungswirkung(b.typ) == Buchungswirkung.neutral =>
          buchungskategorieUmbuchung,
        final b => b.kategorie,
      };

  /// Ob in Datum oder Betrag etwas anderes steht als an [bisher]. Mit
  /// [halbes] zählt auch, was sich gerade nicht lesen lässt. Beträge vergleicht
  /// [betragAnders].
  bool _tagOderBetragNeu(BuchungZeile bisher, {bool halbes = false}) {
    final datum = _datum.datum(ref);
    final betrag = zahlAusText(_betrag.text);
    final lesbar = betrag != null && istGueltigerBetrag(betrag);
    return (datum == null ? halbes : nurDatum(datum) != nurDatum(bisher.datum)) ||
        (lesbar ? betragAnders(bisher.betrag, betrag) : halbes);
  }

  /// Ob irgendein Feld vom gespeicherten Stand [bisher] abweicht. Verglichen
  /// werden Werte, nicht Eingaben: Wer eine Änderung zurücknimmt, hat keine mehr.
  /// Was der Dialog selbst vorbelegt, zählt nicht.
  bool _geaendert(BuchungZeile bisher, int? bestand) =>
      _tagOderBetragNeu(bisher, halbes: true) ||
      _beschreibung.text.trim() != bisher.beschreibung.trim() ||
      _typ != bisher.typ ||
      _kategorie != _gespeicherteKategorie ||
      ((_kontoGesetzt || _kontoGewaehlt) && _konto != _bisherKonto(bestand)) ||
      _gegenkonto != _gespeichertesGegenkonto ||
      _anlegenGewaehlt != null;

  /// „Als Steuerbeleg …“: legt über dem offenen Dialog einen Beleg mit den
  /// Angaben der Buchung an oder verbindet sie mit einem vorhandenen.
  Future<void> _belegAnlegen() async {
    final ergebnis = await showDialog<Belegergebnis>(
      context: context,
      builder: (_) => BelegAusZahlungDialog.buchung(widget.bisher!),
    );
    if (ergebnis == null || !mounted) return;
    setState(() => _gerade = (belegId: ergebnis.belegId, verbunden: ergebnis.verbunden));
  }

  /// „Steuerbeleg öffnen“: Danach gilt wieder nur, was dort gespeichert ist.
  Future<void> _belegOeffnen(int belegId) async {
    setState(() => _gerade = null);
    await showDialog<void>(
      context: context,
      builder: (_) => VerbundenerBelegDialog(belegId: belegId),
    );
  }

  /// Das eine Band zum verbundenen [beleg]; was durch das Speichern mit ihm
  /// geschieht, geht vor.
  Hinweisband _belegband(BuchungZeile bisher, Steuerbeleg beleg) {
    final wirkungen = {buchungswirkung(_typ), buchungswirkung(bisher.typ)};
    if (buchungswirkung(_typ) == Buchungswirkung.neutral) {
      return Hinweisband(
        typ: StatusTyp.warnung,
        text: 'Der Steuerbeleg über ${euro(beleg.betrag)} bleibt und zählt weiter, ist aber '
            'nach dem Speichern nicht mehr mit dieser Buchung verbunden.',
      );
    }
    if (wirkungen.contains(Buchungswirkung.einnahme) ||
        wirkungen.contains(Buchungswirkung.erstattung)) {
      return Hinweisband(
        typ: StatusTyp.warnung,
        text: 'Zu dieser Buchung gibt es einen Steuerbeleg über ${euro(beleg.betrag)}. Er zählt '
            'weiter. Prüfe, ob das noch stimmt.',
      );
    }
    if (_tagOderBetragNeu(bisher)) {
      return Hinweisband(
        typ: StatusTyp.info,
        text: 'Der Steuerbeleg ${belegSatz(beleg)} bleibt, wie er ist – ändere ihn bei Bedarf '
            'selbst.',
      );
    }
    final gerade = _gerade;
    if (gerade != null && gerade.belegId == beleg.id) {
      if (!gerade.verbunden) {
        return Hinweisband(
          typ: StatusTyp.positiv,
          text: 'Steuerbeleg für ${beleg.steuerjahr} angelegt.',
        );
      }
      if (beleg.steuerjahr != bisher.datum.year) {
        return Hinweisband(
          typ: StatusTyp.warnung,
          text: 'Verbunden. Der Steuerbeleg zählt für ${beleg.steuerjahr}, bezahlt hast du '
              '${bisher.datum.year} – ändere bei Bedarf sein Datum.',
        );
      }
      return Hinweisband(
        typ: StatusTyp.positiv,
        text: 'Mit dem Steuerbeleg ${belegSatz(beleg)} verbunden.',
      );
    }
    final jahr = belegjahrSatz(beleg, bisher.datum);
    return Hinweisband(
      typ: StatusTyp.info,
      text: [belegVorhandenText(beleg), ?jahr].join(' '),
    );
  }

  /// Die Konten, die „Gegenkonto“ für den Typ [typ] anbietet (ohne den
  /// leeren Eintrag); `null`, wenn der Typ kein Gegenkonto hat.
  List<KontoZeile>? _angebot(String typ, List<KontoZeile> konten) =>
      switch (buchungswirkung(typ)) {
        Buchungswirkung.neutral => [
            for (final k in konten)
              if (k.id != _konto) k,
          ],
        Buchungswirkung.ausgabe => [
            for (final k in konten)
              if (k.id != _konto && istSparkonto(k.art)) k,
          ],
        _ => null,
      };

  /// Wechselt den Typ. Die Kategorie bleibt nur, wenn beide Typen auf der
  /// Ausgabenseite zählen und der neue sie anbietet; eine Umbuchung steht
  /// immer unter „Umbuchung“. Ein Gegenkonto, das der neue Typ nicht
  /// anbietet, fällt weg.
  void _typWaehlen(String? typ, List<String> einnahmen, List<String> ausgaben) {
    if (typ == null || typ == _typ) return;
    final alt = buchungswirkung(_typ);
    final neu = buchungswirkung(typ);
    final konten = ref.read(kontenProvider).value ?? const <KontoZeile>[];
    setState(() {
      if (neu == Buchungswirkung.neutral) {
        _kategorie = buchungskategorieUmbuchung;
      } else if (!alt.zaehltInAusgaben ||
          !neu.zaehltInAusgaben ||
          !_grundliste(typ, einnahmen, ausgaben).contains(_kategorie)) {
        _kategorie = null;
      }
      final gegenkonto = _gegenkonto;
      if (gegenkonto != null) {
        final bleibt = switch (neu) {
          Buchungswirkung.neutral => true,
          Buchungswirkung.ausgabe => istSparkonto(_kontoMitId(gegenkonto, konten)?.art ?? ''),
          _ => false,
        };
        if (!bleibt) _setzeGegenkonto(null);
      }
      _typ = typ;
      _typGewechselt = true;
    });
  }

  void _setzeGegenkonto(int? id) {
    _gegenkonto = id;
    _anlegenGewaehlt = null;
  }

  void _kontoWaehlen(int? id) {
    if (id == null) return;
    setState(() {
      _konto = id;
      _kontoGewaehlt = true;
      if (_gegenkonto == id) _setzeGegenkonto(null);
    });
  }

  /// „Wieder als … führen“: Typ und Kategorie von vor der Umstellung, ohne
  /// Gegenkonto. Gegenbuchung und Stichwort bleiben, wie sie sind.
  void _zuruecknehmen(List<String> einnahmen, List<String> ausgaben) {
    final bisher = widget.bisher!;
    final typ = bisher.vorherTyp!;
    setState(() {
      _typ = typ;
      _kategorie = _grundliste(typ, einnahmen, ausgaben).contains(bisher.vorherKategorie)
          ? bisher.vorherKategorie
          : null;
      _setzeGegenkonto(null);
      _zurueckgenommen = true;
      _typGewechselt = true;
    });
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _fehler = null);
    final datum = _datum.datum(ref)!;
    final umbuchung = buchungswirkung(_typ) == Buchungswirkung.neutral;
    final bisher = widget.bisher;
    final mehrere = ref.read(mehrereKontenProvider);
    // Ein Typwechsel weg von der Umbuchung beendet die Umstellung – auch die
    // Rücknahme, außer der Typ ist danach wieder eine Umbuchung.
    final vorherLeeren = !umbuchung &&
        (_zurueckgenommen || (bisher?.vorherTyp != null && _typ != bisher!.typ));
    final Value<int?> gegenkonto;
    if (_zurueckgenommen) {
      // Die Rücknahme leert das Gegenkonto; was danach im Feld gewählt ist, gilt.
      gegenkonto = Value(_gegenkontofeld ? _gegenkonto : null);
    } else if (!mehrere) {
      gegenkonto = const Value.absent();
    } else if (_gegenkontofeld) {
      gegenkonto = Value(_gegenkonto);
    } else if (bisher != null && !_typGewechselt) {
      // Ohne Feld bleibt ein gespeichertes Gegenkonto, wie es ist – außer der
      // Kontowechsel hat es geleert, weil es jetzt das Konto selbst wäre.
      gegenkonto = _gegenkonto == _gespeichertesGegenkonto
          ? const Value.absent()
          : Value(_gegenkonto);
    } else {
      gegenkonto = const Value(null);
    }
    // Wird eine Ausgabe, Einnahme oder Erstattung zur Umbuchung, merkt sich
    // die Buchung, was sie vorher war – eine frühere Umstellung bleibt.
    final vorherMerken = mehrere && _mitVorher && bisher != null && bisher.vorherTyp == null;
    final daten = BuchungenCompanion(
      datum: Value(datum),
      beschreibung: Value(_beschreibung.text.trim()),
      kategorie: Value(umbuchung ? buchungskategorieUmbuchung : _kategorie!),
      typ: Value(_typ),
      betrag: Value(zahlAusText(_betrag.text)!),
      gegenkontoId: gegenkonto,
      vorherTyp: vorherLeeren
          ? const Value(null)
          : vorherMerken
              ? Value(bisher.typ)
              : const Value.absent(),
      vorherKategorie: vorherLeeren
          ? const Value(null)
          : vorherMerken
              ? Value(bisher.kategorie)
              : const Value.absent(),
    );
    final kontoId = mehrere ? _konto : (bisher == null ? widget.vorgabeKonto : null);
    final anlegen = mehrere && _mitAnlegen;
    final umstellenId = mehrere && _mitUmstellen ? _gegenseite!.id : null;
    final kaestchen = switch (_stichwortangebot) {
      final k? when mehrere && _stichwortKaestchen => k,
      _ => null,
    };
    final mitzuziehen = _mitzuziehendes;
    final neuesKonto = _konto;
    final stichwortMerkt =
        umstellenId != null && mitzuziehen != null && _stichwortMitziehen && neuesKonto != null
            ? (stichwortId: mitzuziehen.id, gegenkontoId: neuesKonto)
            : null;
    try {
      if (kaestchen != null || stichwortMerkt != null) {
        // Buchung und Stichwort in einer Transaktion: Scheitert eines, steht keines.
        await ref.read(uebertraegeRepositoryProvider).buchungSpeichern(
              daten,
              id: bisher?.id,
              kontoId: kontoId,
              gegenbuchungAnlegen: anlegen,
              gegenbuchungUmstellen: umstellenId,
              kaestchen: kaestchen,
              stichwortMerkt: stichwortMerkt,
            );
      } else {
        await ref.read(buchungenRepositoryProvider).speichern(
              daten,
              id: bisher?.id,
              kontoId: kontoId,
              gegenbuchungAnlegen: anlegen,
              gegenbuchungUmstellen: umstellenId,
            );
      }
    } catch (fehler) {
      // Der Dialog bleibt offen, behält die Eingaben und nennt den Fehler.
      if (!mounted) return;
      setState(() => _fehler =
          'Die Buchung konnte nicht gespeichert werden. (${fehlerKurz(fehler)})');
      return;
    }
    if (mounted) schliesseDialog(context, datum);
  }

  Future<void> _loeschen() async {
    final buchung = widget.bisher!;
    final festgehalten = ref.read(festgehaltenProvider);
    final konten = ref.read(kontenProvider).value ?? const <KontoZeile>[];
    final staendeWert = ref.read(kontostaendeProvider);
    final staende = staendeWert.hasError ? null : staendeWert.value;
    final verlauf = ref.read(buchungenImVerlaufProvider);
    final konto = _bisherKonto(ref.read(bestandskontoProvider).value?.id);
    // Nur eine Buchung als Gegenseite lässt sich mitlöschen.
    final gegenbuchung = switch (_gegenseite) {
      final g? when !g.zahlung => g,
      _ => null,
    };
    final kaestchen = gegenbuchung == null
        ? null
        : Rueckfragekaestchen('Gegenbuchung auf „${kontoname(gegenbuchung.kontoId, konten)}“ '
            'vom ${datumText(gegenbuchung.datum)} mit löschen');
    final eigenesJahr = festhaltetext(
      daten: [buchung.datum],
      restschuld: false,
      festgehalten: festgehalten,
    );
    final jahrDerGegenbuchung =
        gegenbuchung == null || gegenbuchung.datum.year == buchung.datum.year
            ? null
            : festhaltetext(
                daten: [gegenbuchung.datum],
                restschuld: false,
                festgehalten: festgehalten,
              );
    final eigenerAbgleich = staende == null || konto == null
        ? null
        : abgleichtext(
            vorher: [
              (
                kontoId: konto,
                datum: buchung.datum,
                betrag: kontobewegungAusBuchung(buchung).betrag,
              ),
            ],
            nachher: const [],
            staende: staende,
          );
    final abgleichDerGegenbuchung = staende == null || gegenbuchung == null
        ? null
        : abgleichtext(
            vorher: [
              (
                kontoId: gegenbuchung.kontoId,
                datum: gegenbuchung.datum,
                betrag: gegenbuchung.betrag,
              ),
            ],
            nachher: const [],
            staende: staende,
          );
    final imVerlauf = !verlauf.isLoading &&
        !verlauf.hasError &&
        (verlauf.value?.containsKey(buchung.id) ?? false);
    // Laden die Steuerbelege noch oder sind sie nicht lesbar, fragt der Dialog
    // nicht nach ihnen: Sie bleiben dann, nur die Verbindung löst sich.
    final belegwert = ref.read(belegquellenProvider);
    final belege =
        belegwert.isLoading || belegwert.hasError ? null : belegwert.value?.belegZuBuchung;
    final belegKaestchen = switch (belege?[buchung.id]) {
      null => null,
      final b => Rueckfragekaestchen('Steuerbeleg ${belegSatz(b)} mit löschen', vorgabe: false),
    };
    final belegDerGegenbuchung =
        gegenbuchung != null && (belege?.containsKey(gegenbuchung.id) ?? false);

    final bestaetigt = await loeschenBestaetigen(
      context,
      'Buchung löschen?',
      '„${buchung.beschreibung}“ vom ${datumText(buchung.datum)} über '
          '${euro(buchung.betrag)} wird gelöscht.',
      hinweise: [
        if (eigenesJahr != null) Rueckfragehinweis(StatusTyp.warnung, eigenesJahr),
        if (jahrDerGegenbuchung != null)
          Rueckfragehinweis(StatusTyp.warnung, jahrDerGegenbuchung, nurMitKaestchen: true),
        if (eigenerAbgleich != null) Rueckfragehinweis(StatusTyp.warnung, eigenerAbgleich),
        if (abgleichDerGegenbuchung != null)
          Rueckfragehinweis(StatusTyp.warnung, abgleichDerGegenbuchung, nurMitKaestchen: true),
        if (imVerlauf) const Rueckfragehinweis(StatusTyp.info, _verlaufsatzLoeschen),
        if (belegKaestchen != null)
          Rueckfragehinweis(
            StatusTyp.info,
            'Der Steuerbeleg bleibt und zählt weiter.',
            nurOhne: belegKaestchen,
          ),
        if (belegDerGegenbuchung)
          const Rueckfragehinweis(
            StatusTyp.info,
            'Der Steuerbeleg zur Gegenbuchung bleibt und zählt weiter.',
            nurMitKaestchen: true,
          ),
      ],
      kaestchen: kaestchen,
      zweitesKaestchen: belegKaestchen,
    );
    // Wer abbricht, ändert nichts – auch nicht an einem stehenden Fehlersatz.
    if (!bestaetigt || !mounted) return;
    setState(() => _fehler = null);
    try {
      await ref.read(buchungenRepositoryProvider).loeschen(
            buchung.id,
            gegenbuchungId: (kaestchen?.wert ?? false) ? gegenbuchung!.id : null,
            mitBeleg: belegKaestchen?.wert ?? false,
          );
    } catch (fehler) {
      if (!mounted) return;
      setState(() => _fehler = 'Die Buchung konnte nicht gelöscht werden. (${fehlerKurz(fehler)})');
      return;
    }
    if (mounted) schliesseDialog(context);
  }

  @override
  Widget build(BuildContext context) {
    final einnahmen = ref.watch(listenwerteProvider(Listen.kategorienEinnahmen)).value;
    final ausgaben = ref.watch(listenwerteProvider(Listen.kategorienAusgaben)).value;
    final festgehalten = ref.watch(festgehaltenProvider);
    final kontenWert = ref.watch(kontenProvider);
    final hauptkonto = ref.watch(hauptkontoProvider);
    final bestand = ref.watch(bestandskontoProvider).value?.id;
    final mehrere = ref.watch(mehrereKontenProvider);
    final laden = ref.watch(kontostaendeLadenProvider);
    final staendeWert = ref.watch(kontostaendeProvider);
    final verlaufWert = ref.watch(buchungenImVerlaufProvider);
    final laeufe = ref.watch(importlaeufeProvider);
    final bisher = widget.bisher;
    // Eine neue Buchung hat noch keinen Steuerbeleg.
    final belegwert = bisher == null ? null : ref.watch(belegquellenProvider);

    if (bisher != null && !_gegenseiteGelesen) {
      if (ref.watch(gegenseitenProvider) case AsyncData(:final value)) {
        _gegenseite = value[bisher.id];
        _gegenseiteGelesen = true;
      }
    }
    if (bisher != null && !_paarGelesen && ref.watch(mehrereKontenProvider)) {
      final paare = ref.watch(buchungenInPaarProvider);
      if (!paare.isLoading && !paare.hasError && paare.hasValue) {
        _inPaar = paare.requireValue.contains(bisher.id);
        _paarGelesen = true;
      }
    }
    final konten = kontenWert.value ?? const <KontoZeile>[];
    // Das Konto wird erst gesetzt, wenn die Konten fertig geladen sind; bis
    // dahin steht der Dialog wie mit einem Konto.
    if (!_kontoGesetzt && !_kontoGewaehlt && !kontenWert.isLoading && !kontenWert.hasError) {
      if (bisher != null) {
        _konto = _bisherKonto(bestand);
        _kontoGesetzt = true;
      } else if (hauptkonto case AsyncData(:final value)) {
        final vorgabe = _kontoMitId(widget.vorgabeKonto, konten);
        _konto = vorgabe != null && vorgabe.geschlossenAm == null ? vorgabe.id : value?.id;
        _kontoGesetzt = true;
      }
      if (_kontoGesetzt) _kontoFassung++;
    }

    if (einnahmen == null || ausgaben == null) {
      return const Dialog(
        child: Padding(
          padding: EdgeInsets.all(Mass.abstand32),
          child: Center(heightFactor: 1, child: CircularProgressIndicator()),
        ),
      );
    }
    final text = Theme.of(context).textTheme;
    final wirkung = buchungswirkung(_typ);
    final umbuchung = wirkung == Buchungswirkung.neutral;
    final typen = [
      ...bekannteBuchungstypen,
      ?_unbekannterTyp,
      // Ein Typ von vor einer Umstellung, den die App nicht kennt, bleibt wählbar.
      if (!bekannteBuchungstypen.contains(_typ) && _typ != _unbekannterTyp) _typ,
    ];
    final datum = _datum.datum(ref);
    final betrag = zahlAusText(_betrag.text);
    final archivtext = buchungsarchivtext(
      bisher: bisher,
      datum: datum,
      betrag: betrag,
      typ: _typ,
      festgehalten: festgehalten,
    );
    const pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

    // Gegenkonto: nur ab zwei Konten, bei Umbuchungen immer, bei Ausgaben,
    // wenn es ein Sparkonto gibt oder schon ein Gegenkonto gespeichert ist.
    final angebot = mehrere ? _angebot(_typ, konten) : null;
    final gegenkonto = _gegenkonto;
    final gegenkontofeld = angebot != null &&
        (umbuchung || angebot.isNotEmpty || gegenkonto != null);
    _gegenkontofeld = gegenkontofeld;
    final gegenkontoZusatz =
        gegenkonto != null && !(angebot ?? const []).any((k) => k.id == gegenkonto)
            ? gegenkonto
            : null;
    final gegenKonto = _kontoMitId(gegenkonto, konten);

    // „Gegenbuchung anlegen“: beim Anlegen immer, beim Bearbeiten nur, wenn
    // die Buchung beim Öffnen in keinem Paar stand – auch keinem weiten, sonst
    // entstünde eine zweite Gegenbuchung. Ein gespeichertes Gegenkonto gleich
    // dem Konto selbst bekommt keine.
    final hatLauf = gegenkonto != null &&
        !laeufe.isLoading &&
        !laeufe.hasError &&
        (laeufe.value ?? const []).any((l) => l.kontoId == gegenkonto);
    final anlegenKaestchen = gegenkontofeld &&
        gegenKonto != null &&
        _konto != null &&
        gegenkonto != _konto &&
        (bisher == null ||
            (_gegenseiteGelesen && _gegenseite == null && _paarGelesen && !_inPaar));
    final anlegen = _anlegenGewaehlt ?? !hatLauf;
    _mitAnlegen = anlegenKaestchen && anlegen;

    // Kontowechsel beim Bearbeiten.
    final bisherKonto = _bisherKonto(bestand);
    final neuesKonto = _konto;
    final wechsel = mehrere &&
        bisher != null &&
        bisherKonto != null &&
        neuesKonto != null &&
        neuesKonto != bisherKonto;
    final gegenseite = _gegenseite;
    final verlauf =
        verlaufWert.isLoading || verlaufWert.hasError ? null : verlaufWert.value;
    final bisherGegenkonto = _gespeichertesGegenkonto;
    String? wechseltext;
    if (wechsel) {
      final alt = _kontoMitId(bisherKonto, konten);
      final neu = _kontoMitId(neuesKonto, konten);
      wechseltext = kontowechseltext(
        alt: kontoname(bisherKonto, konten),
        altAnfang: kontoanfang(alt),
        neu: kontoname(neuesKonto, konten),
        neuAnfang: kontoanfang(neu),
        datum: datum ?? bisher.datum,
        betrag: betrag ?? bisher.betrag,
        vorzeichen: kontovorzeichen(_typ),
        ausAuszug: verlauf?.containsKey(bisher.id) ?? false,
        eingelesenAm: verlauf?[bisher.id],
        gegenkontoEntfernt: bisherGegenkonto == neuesKonto,
        gegenbuchungBleibt: gegenseite != null && gegenseite.kontoId == neuesKonto
            ? (konto: kontoname(gegenseite.kontoId, konten), datum: gegenseite.datum)
            : null,
      );
    }
    final umstellenKaestchen = wechsel &&
        gegenseite != null &&
        !gegenseite.zahlung &&
        gegenseite.kontoId != neuesKonto;
    _mitUmstellen = umstellenKaestchen && _umstellen;

    // Ab zwei Konten: Wird eine Ausgabe, Einnahme oder Erstattung zur
    // Umbuchung, sagt ein Band, was das ändert.
    final wirdUmbuchung = mehrere &&
        bisher != null &&
        const {buchungstypAusgabe, buchungstypEinnahme, buchungstypErstattung}
            .contains(bisher.typ) &&
        (_typ == buchungstypUmbuchungAbgang || _typ == buchungstypUmbuchungZugang);
    _mitVorher = wirdUmbuchung;
    String? wirkungstext;
    if (wirdUmbuchung) {
      final summe = betrag ?? bisher.betrag;
      String? festeAusgabe;
      if (bisher.typ == buchungstypAusgabe) {
        final posten = ref.watch(postenuebersichtProvider(Postenart.ausgabe));
        if (!posten.isLoading && !posten.hasError) {
          festeAusgabe = festeAusgabeImAbgleich(
            kategorie: bisher.kategorie,
            betrag: summe,
            feste: [
              for (final p in posten.value ?? const [])
                if (p.posten.kostenart == kostenartFix && p.verlauf.zahlungenProJahr == 12)
                  if (p.abschnittAmStichtag case final a?)
                    (name: p.posten.bezeichnung, kategorie: p.posten.kategorie, betrag: a.betrag),
            ],
          );
        }
      }
      final konto = _konto;
      wirkungstext = umstellwirkung(
        vorherTyp: bisher.typ,
        kategorie: bisher.kategorie,
        datum: datum ?? bisher.datum,
        betrag: summe,
        konto: konto == null ? '' : kontoname(konto, konten),
        festeAusgabe: festeAusgabe,
      );
    }

    // Lage und Einordnung nur, wenn ein Kästchen in Frage kommt.
    final gegenkontoNeu = gegenkonto;
    final kaestchenMoeglich = mehrere &&
        bisher != null &&
        bisher.typ != buchungstypUmbuchungAbgang &&
        _typ == buchungstypUmbuchungAbgang &&
        gegenkontoNeu != null;
    final lageWert = kaestchenMoeglich || umstellenKaestchen
        ? ref.watch(uebertragslageProvider)
        : null;
    final lage = lageWert == null || lageWert.isLoading || lageWert.hasError
        ? null
        : lageWert.value;
    Kaestchenangebot? stichwortangebot;
    // Lädt eine der Quellen nur nach, bleibt die Wahl des Nutzers stehen; das
    // Kästchen fehlt nur so lange.
    var kaestchenLaedt = kaestchenMoeglich && lage == null;
    if (kaestchenMoeglich && lage != null) {
      final alle = ref.watch(einordnungProvider);
      if (alle.isLoading || alle.hasError || alle.value == null) {
        kaestchenLaedt = true;
      } else if (lage.buchungen.any((x) => x.id == bisher.id)) {
        // Eine Buchung, deren Konto die Lage nicht bestimmen kann, bekommt kein Kästchen.
        stichwortangebot = kaestchenUmstellenAbgang(
          lage,
          alle.value!,
          seite: (art: Knotenart.buchung, id: bisher.id),
          gegenkonto: gegenkontoNeu,
        );
      }
    }
    if (stichwortangebot == null) {
      if (!kaestchenLaedt) _kaestchenKonto = null;
    } else if (_kaestchenKonto != gegenkontoNeu) {
      // Beim ersten Erscheinen und bei jedem anderen Gegenkonto neu vorbelegt.
      _kaestchenKonto = gegenkontoNeu;
      _stichwortKaestchen = stichwortangebot.vorgewaehlt;
    }
    _stichwortangebot = stichwortangebot;

    // Beim Kontowechsel: Nennt das Stichwort der Gegenbuchung das alte Konto,
    // kann es sich das neue merken.
    final stichwortzeilen = umstellenKaestchen || bisher?.vorherTyp != null
        ? ref.watch(stichwortzeilenProvider)
        : null;
    final stichworte = stichwortzeilen == null ||
            stichwortzeilen.isLoading ||
            stichwortzeilen.hasError
        ? null
        : stichwortzeilen.value;
    bool imHaushaltsbuch(StichwortZeile s) =>
        stichwortkernAus(s).ziel == Importziel.haushaltsbuch;
    StichwortZeile? mitzuziehen;
    if (umstellenKaestchen && lage != null && stichworte != null) {
      final text = lage.buchungen.where((b) => b.id == gegenseite.id).firstOrNull?.text;
      final s = text == null ? null : passendesStichwort(text, stichworte);
      if (s != null && imHaushaltsbuch(s) && s.gegenkontoId == bisherKonto) mitzuziehen = s;
    }
    _mitzuziehendes = _mitUmstellen ? mitzuziehen : null;

    // Die Gegenseite ändert sich nie mit; ändern sich Tag oder Betrag, sagt
    // das ein Band.
    final bleibtText = bisher != null &&
            gegenseite != null &&
            _tagOderBetragNeu(bisher)
        ? gegenbuchungBleibtText(
            konto: kontoname(gegenseite.kontoId, konten),
            datum: gegenseite.datum,
            betrag: gegenseite.betrag,
          )
        : null;

    // Abgleich: je betroffenem Konto ein Band.
    final staende = staendeWert.hasError ? null : staendeWert.value;
    final abgleiche = <String>[];
    if (staende != null) {
      // Ohne Feld „Konto“ schreibt das Repository das Konto aus der Umstellung.
      final ziel = mehrere
          ? _konto
          : (bisher == null ? widget.vorgabeKonto ?? bestand : bisherKonto);
      final vorher = <Kontoseite>[
        if (bisher != null && bisherKonto != null)
          (
            kontoId: bisherKonto,
            datum: bisher.datum,
            betrag: kontobewegungAusBuchung(bisher).betrag,
          ),
      ];
      final tag = datum ?? bisher?.datum;
      final summe = betrag ?? bisher?.betrag;
      final nachher = <Kontoseite>[
        if (ziel != null && tag != null && summe != null) ...[
          (kontoId: ziel, datum: tag, betrag: summe * kontovorzeichen(_typ)),
          if (_mitAnlegen)
            (kontoId: gegenkonto!, datum: tag, betrag: -summe * kontovorzeichen(_typ)),
        ],
      ];
      abgleiche.addAll(
          abgleichsaetze(konten: konten, staende: staende, vorher: vorher, nachher: nachher));
    }

    // Der Weg zum Steuerbeleg. Der Fehler zählt vor dem Laden: Riverpod
    // versucht es von selbst wieder und meldet so lange beides. Sind die Belege
    // nicht lesbar, bleibt der Weg frei – der Beleg-Dialog sagt es dann selbst.
    final belegeLaden = belegwert != null &&
        !belegwert.hasError &&
        (belegwert.isLoading || !belegwert.hasValue);
    final beleg = belegwert == null || belegeLaden || belegwert.hasError
        ? null
        : belegwert.requireValue.belegZuBuchung[bisher!.id];
    final mitBelegknopf = beleg != null ||
        (bisher != null &&
            buchungswirkung(bisher.typ) == Buchungswirkung.ausgabe &&
            wirkung == Buchungswirkung.ausgabe);
    // Der Beleg entstünde aus der gespeicherten Buchung, nicht aus den Feldern.
    final belegsperre = !mitBelegknopf
        ? null
        : _geaendert(bisher!, bestand)
            ? 'Speichere zuerst deine Änderungen und öffne die Buchung dann noch einmal.'
            : belegeLaden
                ? 'Steuerbelege werden geladen …'
                : null;

    final hinweise = <Widget>[
      if (wirkungstext != null) Hinweisband(typ: StatusTyp.info, text: wirkungstext),
      if (stichwortangebot != null && lage != null)
        Kaestchenzeile(
          titel: kaestchenTitel(lage, stichwortangebot),
          satz: kaestchenUntertitel(lage, stichwortangebot, angehakt: _stichwortKaestchen),
          angehakt: _stichwortKaestchen,
          onChanged: (v) => setState(() => _stichwortKaestchen = v),
        ),
      if (_typ == _unbekannterTyp)
        Hinweisband(
          typ: StatusTyp.warnung,
          text: 'Den Typ „$_typ“ kennt die App nicht; bis du einen anderen Typ wählst, zählt '
              'die Buchung als Ausgabe.',
        ),
      if (wechseltext != null) Hinweisband(typ: StatusTyp.info, text: wechseltext),
      if (umstellenKaestchen)
        CheckboxListTile(
          value: _umstellen,
          onChanged: (wert) => setState(() => _umstellen = wert ?? false),
          title: Text('Die Gegenbuchung auf „${kontoname(gegenseite.kontoId, konten)}“ nennt '
              '„${kontoname(bisherKonto, konten)}“ als Gegenkonto – mit umstellen'),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          dense: true,
        ),
      if (umstellenKaestchen && _umstellen && mitzuziehen != null)
        CheckboxListTile(
          value: _stichwortMitziehen,
          onChanged: (wert) => setState(() => _stichwortMitziehen = wert ?? false),
          title: Text(stichwortMerktSich(
            stichwort: anzeigetext(mitzuziehen.stichwort),
            neu: kontoname(neuesKonto, konten),
          )),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: const EdgeInsets.only(left: Mass.abstand32),
          dense: true,
        ),
      if (bleibtText != null) Hinweisband(typ: StatusTyp.info, text: bleibtText),
      for (final satz in abgleiche) Hinweisband(typ: StatusTyp.warnung, text: satz),
      if (archivtext != null) Hinweisband(typ: StatusTyp.warnung, text: archivtext),
      if (beleg != null) _belegband(bisher!, beleg),
    ];

    final vorherTyp = bisher?.vorherTyp;
    Widget? umgestellt;
    if (bisher != null && vorherTyp != null && !_zurueckgenommen) {
      // Das Stichwort, das die Buchung künftig als diese Umbuchung einordnet.
      final eigenes = stichworte == null
          ? null
          : passendesStichwort(bisher.beschreibung, stichworte);
      final zusatz = umgestelltZusatz(
        gegenbuchungKonto: gegenseite == null ? null : kontoname(gegenseite.kontoId, konten),
        stichwort: eigenes != null &&
                imHaushaltsbuch(eigenes) &&
                eigenes.kategorie == buchungskategorieUmbuchung &&
                bisherGegenkonto != null &&
                eigenes.gegenkontoId == bisherGegenkonto
            ? anzeigetext(eigenes.stichwort)
            : null,
      );
      umgestellt = Hinweisband(
        typ: StatusTyp.info,
        text: umgestellttext(
              vorherTyp: vorherTyp,
              vorherKategorie: bisher.vorherKategorie,
              gegenkonto:
                  bisherGegenkonto == null ? null : kontoname(bisherGegenkonto, konten),
              zugang: bisher.typ == buchungstypUmbuchungZugang,
            ) +
            (zusatz == null ? '' : '\n$zusatz'),
        aktion: 'Wieder als $vorherTyp führen',
        onAktion: () => _zuruecknehmen(einnahmen, ausgaben),
      );
    }

    final kontofeldWidget = kontofeld(
      key: ValueKey(('konto', _kontoFassung)),
      konten: konten,
      wert: _konto,
      datum: () => _datum.datum(ref),
      onChanged: _kontoWaehlen,
    );

    return Dialograhmen(
      titel: bisher == null ? 'Neue Buchung' : 'Buchung bearbeiten',
      formular: _formular,
      breite: 608,
      // Während Speichern oder Löschen sperrt der Rahmen alle Knöpfe selbst;
      // solange die Kontostände laden, stimmten die Bänder nicht.
      onSpeichern: laden ? null : _speichern,
      onLoeschen: bisher == null ? null : _loeschen,
      nebenaktionText: !mitBelegknopf
          ? null
          : beleg == null
              ? 'Als Steuerbeleg …'
              : 'Steuerbeleg öffnen',
      onNebenaktion: belegsperre != null
          ? null
          : beleg == null
              ? _belegAnlegen
              : () => _belegOeffnen(beleg.id!),
      kinder: [
        if (umgestellt != null) ...[umgestellt, const SizedBox(height: Mass.abstand20)],
        Formularzeile(felder: [
          DatumFeld(
            controller: _datum,
            bezeichnung: 'Datum',
            kalenderStart: widget.vorgabeDatum,
            pflicht: true,
          ),
          DropdownButtonFormField<String>(
            // Die Rücknahme setzt den Typ; das Feld beginnt dann neu.
            key: ValueKey(('typ', _zurueckgenommen)),
            isExpanded: true,
            icon: pfeil,
            initialValue: _typ,
            decoration: const InputDecoration(labelText: 'Typ'),
            items: [
              for (final t in typen)
                DropdownMenuItem(
                  value: t,
                  child: Text(_typEintrag(t), maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
            ],
            // Geschlossen steht der kurze Typ, der lange Text nur im Menü.
            selectedItemBuilder: (_) => [
              for (final t in typen) Text(t, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
            onChanged: (t) => _typWaehlen(t, einnahmen, ausgaben),
          ),
        ]),
        if (mehrere)
          Formularzeile(felder: [
            kontofeldWidget,
            if (gegenkontofeld)
              DropdownButtonFormField<int>(
                // Mit Typ und Konto wechselt die Liste; das Feld beginnt dann neu.
                key: ValueKey(('gegenkonto', _typ, _konto)),
                isExpanded: true,
                icon: pfeil,
                initialValue: gegenkonto,
                decoration: InputDecoration(
                  labelText: 'Gegenkonto',
                  helperText: wirkung == Buchungswirkung.ausgabe ? _sparrateHilfe : null,
                  helperMaxLines: 3,
                ),
                items: [
                  DropdownMenuItem<int>(
                    value: null,
                    child: Text(
                      umbuchung ? 'nicht geführtes Konto' : 'keine Sparrate',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  for (final k in angebot) _kontoEintrag(k),
                  if (gegenkontoZusatz != null)
                    switch (_kontoMitId(gegenkontoZusatz, konten)) {
                      final k? => _kontoEintrag(k),
                      null => DropdownMenuItem(
                          value: gegenkontoZusatz,
                          child: const Text('unbekanntes Konto', overflow: TextOverflow.ellipsis),
                        ),
                    },
                ],
                validator: (id) => _geschlossenFehler(id, konten, _datum.datum(ref)),
                onChanged: (id) => setState(() => _setzeGegenkonto(id)),
              )
            else
              const SizedBox.shrink(),
          ]),
        if (anlegenKaestchen)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand16),
            child: CheckboxListTile(
              value: anlegen,
              onChanged: (wert) => setState(() => _anlegenGewaehlt = wert ?? false),
              title: const Text('Gegenbuchung anlegen'),
              subtitle: Text(
                !anlegen && hatLauf
                    ? 'Für „${gegenKonto.name}“ liest du Auszüge ein – die Gegenbuchung '
                        'kommt dann aus der Datei.'
                    : 'Legt auf „${gegenKonto.name}“ eine Umbuchung '
                        '(${kontovorzeichen(_typ) == -1 ? 'Zugang' : 'Abgang'}) über '
                        '${betrag == null ? 'denselben Betrag' : euro(betrag)} am '
                        '${datum == null ? 'selben Tag' : datumText(datum)} an.',
                style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
              ),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              dense: true,
            ),
          ),
        Formularzeile(felder: [
          TextFormField(
            controller: _beschreibung,
            autofocus: bisher == null,
            decoration: InputDecoration(
              labelText: 'Beschreibung',
              // Mit einem geführten Gegenkonto braucht die Beschreibung es nicht.
              helperText: mehrere && gegenkontofeld && gegenkonto != null
                  ? null
                  : _kontohinweis[_typ],
              helperMaxLines: 2,
            ),
            validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
          ),
        ]),
        Formularzeile(felder: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            // Mit dem Typ wechselt die Liste; das Feld beginnt dann neu.
            key: ValueKey(_typ),
            icon: pfeil,
            initialValue: _kategorie,
            // Gesperrt zeigt das Feld einer Umbuchung immer „Umbuchung“.
            disabledHint: const Text(
              buchungskategorieUmbuchung,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            decoration: InputDecoration(
              labelText: 'Kategorie',
              helperText: switch (wirkung) {
                Buchungswirkung.erstattung => _erstattungHilfe,
                Buchungswirkung.neutral => _umbuchungHilfe,
                _ => null,
              },
              // Im halbbreiten Feld braucht der Satz zwei Zeilen, im schmalen Fenster drei.
              helperMaxLines: 3,
            ),
            items: [
              // Der aktuelle Wert bleibt wählbar, auch wenn er nicht in der Liste
              // steht – ebenso der gespeicherte, solange der Typ nicht wechselte.
              for (final k in {
                ..._grundliste(_typ, einnahmen, ausgaben),
                if (!_typGewechselt) ?_gespeicherteKategorie,
                ?_kategorie,
              })
                DropdownMenuItem(value: k, child: Text(k, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: umbuchung ? null : (k) => setState(() => _kategorie = k),
            validator: (k) => k == null ? 'Pflichtfeld' : null,
          ),
          TextFormField(
            controller: _betrag,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Betrag', suffixText: '€'),
            validator: (t) {
              final betrag = zahlAusText(t ?? '');
              if (betrag == null) return 'Betrag angeben, z. B. 42,90';
              return betrag <= 0 ? 'Betrag muss größer als 0 sein' : null;
            },
          ),
        ]),
        for (final (i, hinweis) in hinweise.indexed) ...[
          if (i > 0) const SizedBox(height: Mass.abstand12),
          hinweis,
        ],
        if (hinweise.isNotEmpty) const SizedBox(height: Mass.abstand20),
        if (_fehler case final fehler?)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Text(fehler, style: text.bodySmall?.copyWith(color: AppFarben.statusKritisch)),
          ),
        // Eigene Zeile über den Knöpfen: Neben ihnen ist für den Satz kein Platz.
        if (belegsperre != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand4),
            child: Text(
              belegsperre,
              style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
            ),
          ),
      ],
    );
  }
}
