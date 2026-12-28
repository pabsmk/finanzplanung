import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/erledigte_termine_repository.dart';
import '../../data/steuerarchiv.dart' show erklaerungsdatenAus;
import '../../domain/dashboard/terminauswahl.dart' show istDringend;
import '../../domain/steuer/erklaerung.dart';
import '../../domain/steuer/steuerbelege.dart' show Belegperson;
import '../../domain/steuer/vorauszahlungen.dart' show Vorauszahlungslage;
import '../../domain/termine/termine.dart';
import '../../domain/termine/wiederholung.dart';
import '../../domain/zuschuesse/bewilligung.dart' show Bewilligung;
import '../design/tokens.dart';
import '../jahresplan/jahresplan_anbieter.dart';
import '../jahresplan/posten_bezahlt_dialog.dart';
import '../kredite/kredite_anbieter.dart' show personennamenProvider;
import '../shell/modul.dart';
import '../shell/modulkuerzel.dart';
import '../steuer/erklaerung_dialoge.dart' show abgabeZuruecknehmen, zeigeAbgabe;
import '../steuer/erklaerungen_anbieter.dart';
import '../steuer/vorauszahlung_dialoge.dart' show rateWiederOffen, zeigeRateBezahlt;
import '../steuer/vorauszahlungen_anbieter.dart' show vorauszahlungslagenProvider;
import '../vertraege/vertraege_anbieter.dart';
import '../vertraege/vertrag_dialog.dart';
import '../widgets/datentabelle.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/modulkopf.dart';
import '../widgets/ohne_tastenwiederholung.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import '../widgets/zweizeilig.dart';
import '../zaehler/nebenkosten_anbieter.dart'
    show nebenkostenuebersichtProvider, nichtLesbareAbrechnungenProvider;
import '../zaehler/pruefung_dialog.dart';
import '../zaehler/wohnungen_anbieter.dart' show wohnungenProvider;
import '../zaehler/zaehler_anbieter.dart';
import '../zuschuesse/bewilligungen_anbieter.dart' show bewilligungenProvider;
import 'benachrichtigungen_anbieter.dart';
import 'benachrichtigungen_dialog.dart';
import 'erledigt_dialog.dart';
import 'termin_dialog.dart';
import 'termine_anbieter.dart';
import 'terminstatus.dart';
import 'terminziel.dart';
import 'titelhinweis.dart';

enum _Filter {
  alle('Alle'),
  dringend('Dringend'),
  bald('Bald'),
  geplant('Geplant'),

  /// Alle eigenen Termine – auch solche außerhalb der Vorschau.
  eigene('Eigene Termine'),

  /// Der Verlauf der abgehakten Termine.
  erledigt('Erledigt');

  const _Filter(this.bezeichnung);
  final String bezeichnung;

  bool passt(Termin t) => switch (this) {
        _Filter.alle || _Filter.eigene || _Filter.erledigt => true,
        _Filter.dringend => istDringend(t),
        _Filter.bald => t.dringlichkeit == Dringlichkeit.bald,
        _Filter.geplant => t.dringlichkeit == Dringlichkeit.geplant,
      };
}

/// Eine Zeile des Verlaufs: ein abgehakter Termin, eine abgegebene
/// Steuererklärung, eine bezahlte Vorauszahlung oder ein abgehakter einmaliger
/// Posten – bei den drei letzten steht der Haken an der Erklärung, an der Rate
/// und am Posten selbst.
typedef _Verlaufszeile = ({
  DateTime erledigtAm,
  String bezeichnung,
  String zumTermin,
  String bereich,
  String notiz,
  // Text des Chips hinter einem Eintrag, dessen Quelle gelöscht ist.
  String? geloescht,
  // `null`, solange das Steuerjahr dahinter noch lädt.
  VoidCallback? onTap,
  VoidCallback? onZuruecknehmen,
});

/// Die Notiz eines abgehakten Postens im Verlauf: der tatsächliche Betrag,
/// wenn er vom geplanten abweicht; sonst leer.
String _postennotiz(AbrechnungZeile a) => postenHakenMitBetrag(a)
    ? 'Tatsächlich ${euroMitVorzeichen(a.istBetrag!)} statt ${euroMitVorzeichen(a.betrag)}'
    : '';

/// Text des Bands über der Liste, wenn Termine der Arten [fehlend] fehlen, weil
/// sich ihre Quelle nicht lesen lässt; `null`, wenn keine fehlen. Ohne lesbare
/// Vorauszahlungen, Abrechnungen oder Wohnungen rechnet kein Steuerjahr, deshalb
/// nennt es auch dessen Fristen, aber nur einmal.
/// [unlesbareAbrechnungen] zählt die der Nebenkosten; [ohneWohnungen] heißt, dass
/// sich die Wohnungen nicht lesen lassen.
String? _fehlbandText(
  Set<Terminart> fehlend, {
  required int unlesbareAbrechnungen,
  required bool ohneWohnungen,
}) {
  const auchAbgabefristen =
      'Die Termine dazu fehlen hier, auch Abgabefristen der Steuererklärung können fehlen.';
  final steuerUndZuschuesse = switch ((
    fehlend.contains(Terminart.steuervorauszahlung),
    fehlend.contains(Terminart.weiterantrag),
  )) {
    (true, true) =>
      'Vorauszahlungen und Bewilligungen ließen sich nicht lesen. $auchAbgabefristen',
    (true, false) => 'Die Vorauszahlungen ließen sich nicht lesen. $auchAbgabefristen',
    (false, true) =>
      'Die Bewilligungen ließen sich nicht lesen. Die Termine dazu fehlen hier.',
    (false, false) => null,
  };
  final saetze = [
    ?steuerUndZuschuesse,
    if (unlesbareAbrechnungen == 1)
      '1 Nebenkostenabrechnung ließ sich nicht lesen. Ihre Fristen fehlen hier.'
    else if (unlesbareAbrechnungen > 1)
      '$unlesbareAbrechnungen Nebenkostenabrechnungen ließen sich nicht lesen. Ihre Fristen '
          'fehlen hier.',
    if (ohneWohnungen)
      'Die Wohnungen ließen sich nicht lesen. Erwartete Abrechnungen fehlen hier.',
    if ((unlesbareAbrechnungen > 0 || ohneWohnungen) &&
        !fehlend.contains(Terminart.steuervorauszahlung))
      'Auch Abgabefristen der Steuererklärung können fehlen.',
  ];
  return saetze.isEmpty ? null : saetze.join(' ');
}

String _monateText(int monate) => monate == 1 ? '1 Monat' : '$monate Monate';

/// Der Vertrag zur Kündigungsfrist [t] aus [vertraege]; `null`, wenn es ihn
/// nicht (mehr) gibt oder die Verträge noch laden.
VertragMitStand? _vertragZu(Termin t, List<VertragMitStand>? vertraege) {
  final id = int.tryParse(t.eintrag.kennung ?? '');
  if (id == null || vertraege == null) return null;
  return vertraege.where((v) => v.vertrag.id == id).firstOrNull;
}

/// Modul Termine & Fristen nach dem gleichnamigen Figma-Screen: alle Fristen
/// der anderen Module und eigene Termine in einer Liste nach Datum, dazu der
/// Verlauf der erledigten.
class TermineScreen extends ConsumerStatefulWidget {
  const TermineScreen({
    super.key,
    required this.onModulOeffnen,
    required this.onAusgabenOeffnen,
    required this.onSteuerOeffnen,
    this.onBewilligungenOeffnen,
    this.onNebenkostenOeffnen,
  });

  /// Wechselt in das Modul, aus dem ein Termin stammt.
  final ValueChanged<Modul> onModulOeffnen;

  /// Öffnet „Einnahmen & Ausgaben“ mit dem Reiter „Ausgaben“.
  final VoidCallback onAusgabenOeffnen;

  /// Öffnet das Modul „Steuer“ mit diesem Steuerjahr.
  final ValueChanged<int> onSteuerOeffnen;

  /// Öffnet „Zuschüsse“ an der Karte „Bewilligte Leistungen“; ohne öffnet
  /// [onModulOeffnen] das Modul am Anfang.
  final VoidCallback? onBewilligungenOeffnen;

  /// Öffnet „Zähler & Nebenkosten“ an der Abrechnung oder am Zähler; ohne öffnet
  /// [onModulOeffnen] das Modul am Anfang.
  final ValueChanged<Nebenkostenziel>? onNebenkostenOeffnen;

  @override
  ConsumerState<TermineScreen> createState() => _TermineScreenState();
}

class _TermineScreenState extends ConsumerState<TermineScreen> {
  final _suche = TextEditingController();
  final _suchfokus = FocusNode();
  _Filter _filter = _Filter.alle;

  /// Solange die Auswahl der Vorschau oder ein Zeilenmenü offen ist, wirken
  /// die Kürzel nicht. Ein schlichtes Feld: Die Menüs melden sich auch mitten
  /// im Aufbau, und an der Seite ändert sich dadurch nichts.
  bool _auswahlOffen = false;

  /// So lange nach einem „Zurücknehmen“ im Verlauf wirkt dort kein weiteres –
  /// die Zeit, die Windows für einen Doppelklick lässt.
  static const _nachklickzeit = Duration(milliseconds: 500);
  Timer? _nachklick;

  @override
  void dispose() {
    _nachklick?.cancel();
    _suche.dispose();
    _suchfokus.dispose();
    super.dispose();
  }

  void _neu() {
    if (!_auswahlOffen) _bearbeiten();
  }

  void _zurSuche() {
    if (_auswahlOffen) return;
    _suchfokus.requestFocus();
    _suche.selection = TextSelection(baseOffset: 0, extentOffset: _suche.text.length);
  }

  Future<void> _bearbeiten([TerminZeile? termin]) async {
    final datum = await showDialog<DateTime>(
      context: context,
      builder: (_) => TerminDialog(bisher: termin),
    );
    if (datum == null || !mounted) return;
    final vorschau = ref.read(terminVorschauProvider);
    final sichtbar = vorschau != null &&
        inVorschau(datum, stichtag: ref.read(stichtagProvider), horizontMonate: vorschau);
    // Ein Termin, dessen nächstes Datum außerhalb der Vorschau liegt, stünde
    // sonst nirgends in der Liste; der Verlauf zeigt ihn nie.
    if (!sichtbar) {
      setState(() => _filter = _Filter.eigene);
    } else if (_filter == _Filter.erledigt) {
      setState(() => _filter = _Filter.alle);
    }
  }

  void _oeffnen(Termin termin, List<TerminZeile> eigene) {
    final id = termin.eintrag.eigenerTerminId;
    if (id != null) {
      _bearbeiten(eigene.where((t) => t.id == id).firstOrNull);
      return;
    }
    if (oeffnetAusgaben(termin.eintrag)) {
      widget.onAusgabenOeffnen();
      return;
    }
    if (steuerjahrVon(termin.eintrag) case final jahr?) {
      widget.onSteuerOeffnen(jahr);
      return;
    }
    final zurKarte = widget.onBewilligungenOeffnen;
    if (zurKarte != null && oeffnetBewilligungen(termin.eintrag)) {
      zurKarte();
      return;
    }
    final zuNebenkosten = widget.onNebenkostenOeffnen;
    if (zuNebenkosten != null) {
      final wohnungen = ref.read(zaehlerwohnungenProvider);
      final ziel = nebenkostenzielVon(termin.eintrag, wohnungen: wohnungen);
      if (ziel != null) {
        zuNebenkosten(ziel);
        return;
      }
    }
    final modul = modulFuer(termin.eintrag.quelle);
    if (modul != null) widget.onModulOeffnen(modul);
  }

  /// Zeigt [text] als Meldung; eine ältere Meldung macht Platz.
  static void _melden(ScaffoldMessengerState melder, String text, {SnackBarAction? aktion}) {
    melder
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        // Auch mit „Rückgängig“ verschwindet sie von selbst.
        persist: false,
        content: Text(text),
        action: aktion,
      ));
  }

  /// Ob es den Vertrag zur Kündigungsfrist [termin] noch gibt; sonst eine
  /// Meldung.
  VertragMitStand? _vertragOderMeldung(Termin termin) {
    final vertrag = _vertragZu(termin, ref.read(vertragsuebersichtProvider).value);
    if (vertrag == null) _melden(ScaffoldMessenger.of(context), 'Den Vertrag gibt es nicht mehr.');
    return vertrag;
  }

  /// Hakt [termin] über den Dialog ab; mit [laeuftWeiter] als „Frist geprüft
  /// – läuft weiter“. Den Termin eines einmaligen Postens hakt der Dialog des
  /// Postens ab: Sein Haken steht am Posten, nicht unter den erledigten
  /// Terminen. Ebenso trägt die Steuererklärung ihre Abgabe selbst, eine
  /// Vorauszahlung den Tag ihrer Zahlung und eine Nebenkostenabrechnung den
  /// Abschluss ihrer Prüfung.
  Future<void> _abhaken(Termin termin, {bool laeuftWeiter = false}) async {
    if (termin.eintrag.art == Terminart.abrechnung) {
      final posten = ref
          .read(abrechnungenProvider)
          .value
          ?.where((a) => '${a.id}' == termin.eintrag.kennung)
          .firstOrNull;
      if (posten == null) {
        _melden(ScaffoldMessenger.of(context), 'Den einmaligen Posten gibt es nicht mehr.');
        return;
      }
      await zeigePostenBezahlt(context, ref, posten, bezeichnung: termin.eintrag.bezeichnung);
      return;
    }
    if (termin.eintrag.art == Terminart.steuererklaerung) {
      final erklaerung = erklaerungAusKennung(termin.eintrag.kennung ?? '');
      if (erklaerung != null) await _abgabe(erklaerung);
      return;
    }
    if (termin.eintrag.art == Terminart.steuervorauszahlung) {
      // Der Dialog liest die Rate selbst und meldet, wenn es sie nicht mehr gibt.
      await zeigeRateBezahlt(context, int.parse(termin.eintrag.kennung!));
      return;
    }
    if (termin.eintrag.art
        case Terminart.einwendungsfrist || Terminart.beschlussPruefen) {
      // Haken und Prüfstand gehören zusammen; Meldung und „Rückgängig“ kommen
      // aus dem Dialog der Abrechnung.
      await zeigePruefungDialog(
        context,
        ref,
        eckdatenId: termin.eintrag.abrechnungId!,
        vorgang: Pruefvorgang.abschliessen,
      );
      return;
    }
    VertragMitStand? vertrag;
    if (termin.eintrag.art == Terminart.kuendigungsfrist) {
      vertrag = _vertragOderMeldung(termin);
      if (vertrag == null) return;
    }
    final weiter = laeuftWeiter ? vertrag : null;
    // Die Meldung und ihr „Rückgängig“ brauchen die Seite nicht mehr: Sie
    // wirken auch, wenn inzwischen ein anderes Modul offen ist.
    final repo = ref.read(erledigteTermineRepositoryProvider);
    final melder = ScaffoldMessenger.of(context);
    final id = await showDialog<int>(
      context: context,
      builder: (_) => ErledigtDialog(termin: termin, laeuftWeiter: weiter),
    );
    if (id == null) return;
    _melden(
      melder,
      erledigtMeldung(termin, laeuftWeiter: weiter),
      aktion: SnackBarAction(
        label: 'Rückgängig',
        onPressed: () async {
          try {
            await repo.zuruecknehmen(id);
          } catch (fehler) {
            _melden(melder, 'Der Haken ließ sich nicht zurücknehmen. (${fehlerKurz(fehler)})');
          }
        },
      ),
    );
  }

  /// Öffnet „Vertrag bearbeiten“ zur Kündigungsfrist [termin], damit dort
  /// „Endet am“ eingetragen wird.
  void _gekuendigt(Termin termin) {
    final vertrag = _vertragOderMeldung(termin);
    if (vertrag == null) return;
    zeigeVertragDialog(context, ref.read(vertragsuebersichtProvider).value ?? const [], vertrag);
  }

  /// Nimmt den Haken des eigenen Termins [termin] zurück.
  Future<void> _zuruecknehmenEigenen(Termin termin) async {
    final repo = ref.read(erledigteTermineRepositoryProvider);
    final melder = ScaffoldMessenger.of(context);
    final schluessel = (
      art: Terminart.eigener,
      kennung: '${termin.eintrag.eigenerTerminId}',
      anlass: anlassText(termin.datum),
    );
    try {
      final zeile = await repo.finde(schluessel);
      if (zeile == null || !mounted || !await hakenZuruecknehmenBestaetigt(context, zeile)) {
        return;
      }
      await repo.zuruecknehmenSchluessel(schluessel);
      _melden(melder, '„${termin.eintrag.bezeichnung}“ ist wieder offen.');
    } catch (fehler) {
      _melden(melder, 'Der Haken ließ sich nicht zurücknehmen. (${fehlerKurz(fehler)})');
    }
  }

  /// Führt ein „Zurücknehmen“ im Verlauf aus und übergeht dabei den zweiten
  /// Klick eines Doppelklicks: Die Zeile verschwindet, und die nächste rückt
  /// unter den Mauszeiger – ihr Haken ginge sonst ungefragt mit verloren.
  void _einmalZuruecknehmen(VoidCallback zuruecknehmen) {
    if (_nachklick?.isActive ?? false) return;
    _nachklick = Timer(_nachklickzeit, () {});
    zuruecknehmen();
  }

  /// Nimmt den Haken [e] aus dem Verlauf zurück.
  Future<void> _zuruecknehmen(ErledigterTerminZeile e) async {
    final repo = ref.read(erledigteTermineRepositoryProvider);
    final melder = ScaffoldMessenger.of(context);
    if (!await hakenZuruecknehmenBestaetigt(context, e)) return;
    try {
      await repo.zuruecknehmen(e.id);
      _melden(melder, '„${e.bezeichnung}“ ist wieder offen.');
    } catch (fehler) {
      _melden(melder, 'Der Haken ließ sich nicht zurücknehmen. (${fehlerKurz(fehler)})');
    }
  }

  /// Öffnet einen Eintrag des Verlaufs zum Bearbeiten.
  Future<void> _verlaufBearbeiten(ErledigterTerminZeile e) async {
    final melder = ScaffoldMessenger.of(context);
    final ergebnis = await showDialog<bool>(
      context: context,
      builder: (_) => ErledigtBearbeitenDialog(eintrag: e),
    );
    if (ergebnis == false) _melden(melder, '„${e.bezeichnung}“ ist wieder offen.');
  }

  /// Ob sich an den Erklärungen von [jahr] noch nichts ändern lässt, weil das
  /// Steuerjahr lädt. Lässt es sich nicht lesen, sagt das die Meldung nach dem
  /// Klick.
  bool _jahrLaedt(int jahr) {
    final rahmen = ref.watch(jahresrahmenProvider(jahr));
    return rahmen.isLoading && !rahmen.hasError;
  }

  /// Öffnet die Abgabe der [erklaerung] zum Eintragen oder Bearbeiten.
  Future<void> _abgabe(Erklaerungsschluessel erklaerung) => zeigeAbgabe(
        context,
        ref,
        steuerjahr: erklaerung.steuerjahr,
        person: erklaerung.person,
      );

  /// Nimmt die Abgabe der [erklaerung] zurück. Mit einem Bescheid geht das
  /// nicht; dann führt die Meldung dorthin, wo er sich entfernen lässt.
  Future<void> _abgabeZuruecknehmen(
    Erklaerungsschluessel erklaerung, {
    bool hatBescheid = false,
  }) async {
    final (steuerjahr: jahr, :person) = erklaerung;
    if (!hatBescheid) {
      return abgabeZuruecknehmen(context, ref, steuerjahr: jahr, person: person);
    }
    // Die Meldung wirkt auch noch, wenn inzwischen ein anderes Modul offen ist.
    final oeffnen = widget.onSteuerOeffnen;
    final namen = ref.read(personennamenProvider);
    final wer = switch (person) {
      Belegperson.gemeinsam => '',
      Belegperson.person1 => 'bei ${namen.$1} ',
      Belegperson.person2 => 'bei ${namen.$2} ',
    };
    _melden(
      ScaffoldMessenger.of(context),
      'Für $jahr ist ${wer}schon ein Bescheid eingetragen. Entferne ihn zuerst im Modul Steuer.',
      aktion: SnackBarAction(label: 'Öffnen', onPressed: () => oeffnen(jahr)),
    );
  }

  /// Bearbeiten und Zurücknehmen eines Eintrags des Verlaufs. Ein früherer
  /// Haken der Steuererklärung gehört zu ihrem Stand; bei zwei Erklärungen gilt
  /// er für beide.
  (VoidCallback?, VoidCallback?) _hakenwege(ErledigterTerminZeile e) =>
      ErledigteTermineRepository.gehoertZurErklaerung(e)
          ? _abgabewege(erklaerungAusKennung(e.kennung)!)
          : (
              () => _verlaufBearbeiten(e),
              () => _einmalZuruecknehmen(() => _zuruecknehmen(e)),
            );

  /// Ob [e] im Verlauf steht. Hat eine Erklärung des Jahres einen eigenen Stand,
  /// zählt der frühere Haken daneben nicht: Seine Zeile führte zur Abgabe der
  /// Erklärung, und „Zurücknehmen“ nähme diese zurück statt des Hakens.
  bool _imVerlauf(ErledigterTerminZeile e, List<ErledigterTerminZeile> erledigte) {
    if (!ErledigteTermineRepository.gehoertZurErklaerung(e)) return true;
    final jahr = erklaerungAusKennung(e.kennung)!.steuerjahr;
    final zeilen = ref.watch(steuererklaerungenProvider).value ?? const <SteuererklaerungZeile>[];
    return geltenderSteuerhaken(
          jahr,
          zeilenDesJahres: [
            for (final z in zeilen)
              if (z.steuerjahr == jahr) ?erklaerungsdatenAus(z),
          ],
          erledigte: erledigte,
        ) !=
        null;
  }

  /// Dasselbe für eine Abgabe; beides fehlt, solange ihr Steuerjahr lädt.
  (VoidCallback?, VoidCallback?) _abgabewege(
    Erklaerungsschluessel erklaerung, {
    bool hatBescheid = false,
  }) =>
      _jahrLaedt(erklaerung.steuerjahr)
          ? (null, null)
          : (
              () => _abgabe(erklaerung),
              () => _einmalZuruecknehmen(
                    () => _abgabeZuruecknehmen(erklaerung, hatBescheid: hatBescheid),
                  ),
            );

  /// Chip hinter einem Eintrag des Verlaufs, dessen Quelle gelöscht ist;
  /// `null`, solange eine Quelle lädt oder sich die Bewilligungen nicht lesen
  /// lassen, und bei Arten ohne Prüfung.
  String? _geloescht(
    ErledigterTerminZeile e, {
    required List<VertragMitStand>? vertraege,
    required List<ZaehlerMitStand>? zaehler,
    required List<TerminZeile>? eigene,
    required List<Bewilligung>? bewilligungen,
    required Set<int>? abrechnungen,
    required Set<int>? wohnungen,
  }) {
    final art = Terminart.values.asNameMap()[e.art];
    bool fehlt(Iterable<int>? ids) => ids != null && !ids.any((id) => '$id' == e.kennung);
    return switch (art) {
      Terminart.kuendigungsfrist || Terminart.sonderkuendigungVertrag
          when fehlt(vertraege?.map((v) => v.vertrag.id)) =>
        'Vertrag gelöscht',
      Terminart.sonderkuendigungZaehler || Terminart.preisgarantie
          when fehlt(zaehler?.map((z) => z.zeile.id)) =>
        'Zähler gelöscht',
      Terminart.eigener when fehlt(eigene?.map((t) => t.id)) => 'Termin gelöscht',
      Terminart.weiterantrag when fehlt(bewilligungen?.map((b) => b.id)) =>
        'Bewilligung gelöscht',
      // Ohne Kennung gehört ein Haken zur ersten Abrechnung oder zu einer
      // früheren; welche das war, ist nicht bekannt.
      Terminart.einwendungsfrist || Terminart.beschlussPruefen
          when e.kennung.isNotEmpty && fehlt(abrechnungen) =>
        'Abrechnung gelöscht',
      Terminart.abrechnungszugang
          when wohnungen != null && _wohnungFehlt(e.kennung, wohnungen) =>
        'Wohnung gelöscht',
      _ => null,
    };
  }

  /// Ob es die Wohnung aus der Kennung „2/beides“ nicht mehr gibt.
  static bool _wohnungFehlt(String kennung, Set<int> wohnungen) {
    final id = int.tryParse(kennung.split('/').first);
    return id != null && id > 0 && !wohnungen.contains(id);
  }

  /// Der Verlauf: die abgehakten Termine [erledigte], die [abgaben] der
  /// Steuererklärungen, die bezahlten Vorauszahlungen [raten] und die abgehakten
  /// einmaligen Posten [bezahlte], der zuletzt erledigte zuerst. Am selben Tag
  /// stehen erst die Termine, dann die Erklärungen, beide in ihrer Reihenfolge,
  /// dann die Raten, dann die Posten, bei beiden der zuletzt erfasste zuerst.
  List<_Verlaufszeile> _verlauf(
    List<ErledigterTerminZeile> erledigte,
    List<Abgabeeintrag> abgaben,
    List<Vorauszahlungslage> raten,
    List<AbrechnungZeile> bezahlte, {
    required String? Function(ErledigterTerminZeile) geloescht,
  }) {
    final zeilen = <(DateTime, int, int, _Verlaufszeile)>[
      for (final (i, e) in erledigte.indexed)
        if (_hakenwege(e) case (final bearbeiten, final zuruecknehmen))
          (
            nurDatum(e.erledigtAm),
            0,
            i,
            (
              erledigtAm: e.erledigtAm,
              bezeichnung: e.bezeichnung,
              zumTermin: switch (schluesselAus(art: e.art, kennung: e.kennung, anlass: e.anlass)) {
                final schluessel? => zumTermin(schluessel),
                null => '–',
              },
              bereich: e.bereich,
              notiz: e.notiz.trim(),
              geloescht: geloescht(e),
              onTap: bearbeiten,
              onZuruecknehmen: zuruecknehmen,
            ),
          ),
      for (final (i, a) in abgaben.indexed)
        if (_abgabewege(a.schluessel, hatBescheid: a.hatBescheid)
            case (final bearbeiten, final zuruecknehmen))
          (
            nurDatum(a.am),
            1,
            i,
            (
              erledigtAm: a.am,
              bezeichnung: a.bezeichnung,
              zumTermin: zumTermin((
                art: Terminart.steuererklaerung,
                kennung: erklaerungskennung(a.schluessel),
                anlass: '',
              )),
              bereich: Terminquelle.steuer.bereich,
              notiz: a.notiz.trim(),
              geloescht: null,
              onTap: bearbeiten,
              onZuruecknehmen: zuruecknehmen,
            ),
          ),
      for (final (i, r) in ([...raten]..sort((a, b) => b.rate.id.compareTo(a.rate.id))).indexed)
        (
          nurDatum(r.rate.bezahltAm!),
          2,
          i,
          (
            erledigtAm: r.rate.bezahltAm!,
            bezeichnung: r.bezeichnung,
            zumTermin: datumText(r.rate.zahltag),
            bereich: Terminquelle.steuer.bereich,
            notiz: r.rate.notiz.trim(),
            geloescht: null,
            onTap: () => zeigeRateBezahlt(context, r.rate.id),
            onZuruecknehmen: () => _einmalZuruecknehmen(
              () => rateWiederOffen(context, r.rate.id),
            ),
          ),
        ),
      for (final (i, a) in ([...bezahlte]..sort((a, b) => b.id.compareTo(a.id))).indexed)
        (
          nurDatum(a.bezahltAm!),
          3,
          i,
          (
            erledigtAm: a.bezahltAm!,
            bezeichnung: postenTerminText(a),
            zumTermin: a.faelligAm == null ? '–' : datumText(a.faelligAm!),
            bereich: Terminquelle.abrechnungen.bereich,
            notiz: _postennotiz(a),
            geloescht: null,
            onTap: () => zeigePostenBezahlt(context, ref, a, bezeichnung: postenTerminText(a)),
            onZuruecknehmen: () => _einmalZuruecknehmen(
              () => postenHakenZuruecknehmen(context, ref, a, bezeichnung: postenTerminText(a)),
            ),
          ),
        ),
    ];
    zeilen.sort((x, y) {
      final nachTag = y.$1.compareTo(x.$1);
      if (nachTag != 0) return nachTag;
      final nachArt = x.$2.compareTo(y.$2);
      return nachArt != 0 ? nachArt : x.$3.compareTo(y.$3);
    });
    return [for (final (_, _, _, zeile) in zeilen) zeile];
  }

  @override
  Widget build(BuildContext context) {
    return ref.watch(terminlisteProvider).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (fehler, _) =>
              Center(child: Text('Termine konnten nicht geladen werden: $fehler')),
          data: (liste) =>
              _inhalt(liste, ref.watch(eigeneTermineProvider).value ?? const <TerminZeile>[]),
        );
  }

  /// Die eigenen Termine für den Filter „Eigene Termine“: je Termin eine
  /// Zeile unter dem ersten offenen Vorkommen ab dem Stichtag; sind alle
  /// erledigt, unter dem letzten. Dazu die Zeilen, die schon erledigt sind.
  (List<Termin>, Set<Termin>) _eigeneZeilen(List<TerminZeile> eigene, DateTime stichtag) {
    final haken = ref.watch(eigeneErledigtProvider);
    final erledigt = Set<Termin>.identity();
    final termine = <(int, Termin)>[];
    for (final t in eigene) {
      final abgehakt = haken[t.id] ?? const <DateTime>{};
      final datum = uebersichtsdatum(
        erstes: t.datum,
        monate: t.wiederholenMonate,
        wiederholenBis: t.wiederholenBis,
        stichtag: stichtag,
        erledigt: abgehakt,
      );
      final termin = Termin(
        eintrag: Termineintrag.eigener(
          id: t.id,
          datum: datum,
          termin: t.termin,
          bereich: t.bereich,
        ),
        datum: datum,
        tage: tageZwischen(stichtag, datum),
      );
      if (abgehakt.contains(nurDatum(datum))) erledigt.add(termin);
      termine.add((t.id, termin));
    }
    termine.sort((a, b) {
      final nachDatum = a.$2.datum.compareTo(b.$2.datum);
      return nachDatum != 0 ? nachDatum : a.$1.compareTo(b.$1);
    });
    return ([for (final (_, t) in termine) t], erledigt);
  }

  Widget _inhalt(Terminliste liste, List<TerminZeile> eigene) {
    final stichtag = ref.watch(stichtagProvider);
    final vorschau = ref.watch(terminVorschauProvider)!;
    final erledigte = ref.watch(erledigteTermineProvider).value ?? const <ErledigterTerminZeile>[];
    final vertraege = ref.watch(vertragsuebersichtProvider);
    final ueberfaellig = liste.anzahl(Dringlichkeit.ueberfaellig);
    final naechster = liste.naechster;
    final anzahl = liste.termine.length;
    final erinnert = ref.watch(erinnerungseinstellungenProvider)?.aktiv ?? true;
    // Abgehakte einmalige Posten stehen im Verlauf, obwohl ihr Haken am Posten
    // steht und nicht unter den erledigten Terminen.
    final bezahlte = [
      for (final a in ref.watch(abrechnungenProvider).value ?? const <AbrechnungZeile>[])
        if (a.bezahltAm != null) a,
    ];
    // Ebenso die Abgaben der Steuererklärungen.
    final abgaben =
        ref.watch(abgegebeneErklaerungenProvider).value ?? const <Abgabeeintrag>[];
    // Und die bezahlten Vorauszahlungen. Ein alter Stand neben einem Fehler zählt
    // nicht: Das Band sagt dann, dass sie fehlen.
    final ratenquelle = ref.watch(vorauszahlungslagenProvider);
    final bezahlteRaten = [
      if (!ratenquelle.hasError)
        for (final r in ratenquelle.value ?? const <Vorauszahlungslage>[])
          if (r.rate.bezahltAm != null) r,
    ];
    final wohnungen = ref.watch(wohnungenProvider);
    final fehlband = _fehlbandText(
      ref.watch(fehlendeTerminartenProvider),
      unlesbareAbrechnungen: ref.watch(nichtLesbareAbrechnungenProvider).value?.length ?? 0,
      ohneWohnungen: wohnungen.hasError,
    );
    final alleWohnungen = wohnungen.hasError ? null : wohnungen.value;
    // Gelesen werden sie erst beim Klick; so stehen sie dann schon fest.
    ref.watch(zaehlerwohnungenProvider);
    final leer = liste.termine.isEmpty &&
        eigene.isEmpty &&
        erledigte.isEmpty &&
        abgaben.isEmpty &&
        bezahlteRaten.isEmpty &&
        bezahlte.isEmpty;
    final eigeneJeId = {for (final t in eigene) t.id: t};
    // Beträge stehen mit geschütztem Leerzeichen vor „€“; getippt wird ein
    // normales, und beide sollen sich finden.
    String vergleichbar(String text) => text.replaceAll('\u00A0', ' ').toLowerCase();
    final suchtext = vergleichbar(_suche.text.trim());
    bool trifft(String? text) => text != null && vergleichbar(text).contains(suchtext);

    final Widget tabelle;
    if (_filter == _Filter.erledigt) {
      final zaehler = ref.watch(zaehleruebersichtProvider);
      final eigeneQuelle = ref.watch(eigeneTermineProvider);
      final bewilligungen = ref.watch(bewilligungenProvider);
      final abrechnungen = ref.watch(nebenkostenuebersichtProvider);
      final zeilen = _verlauf(
        [for (final e in erledigte) if (_imVerlauf(e, erledigte)) e],
        abgaben,
        bezahlteRaten,
        bezahlte,
        geloescht: (e) => _geloescht(
          e,
          vertraege: vertraege.hasValue ? vertraege.requireValue : null,
          zaehler: zaehler.hasValue ? zaehler.requireValue : null,
          eigene: eigeneQuelle.hasValue ? eigeneQuelle.requireValue : null,
          bewilligungen: bewilligungen.isLoading || bewilligungen.hasError
              ? null
              : bewilligungen.requireValue,
          abrechnungen: abrechnungen.isLoading || abrechnungen.hasError
              ? null
              : {for (final s in abrechnungen.requireValue.staende) s.id},
          wohnungen: wohnungen.isLoading ? null : alleWohnungen?.map((w) => w.id).toSet(),
        ),
      );
      tabelle = _Verlaufstabelle(
        eintraege: [
          for (final z in zeilen)
            if (suchtext.isEmpty || trifft(z.bezeichnung) || trifft(z.bereich) || trifft(z.notiz))
              z,
        ],
        leerText: zeilen.isEmpty
            ? 'Noch keine erledigten Termine.'
            : 'Keine Termine für diese Auswahl.',
      );
    } else {
      final (basis, erledigt) = _filter == _Filter.eigene
          ? _eigeneZeilen(eigene, stichtag)
          : (liste.termine, Set<Termin>.identity());
      TerminZeile? zeileVon(Termin t) => eigeneJeId[t.eintrag.eigenerTerminId];
      final sichtbar = [
        for (final t in basis)
          if (_filter.passt(t) &&
              (suchtext.isEmpty ||
                  trifft(t.eintrag.bezeichnung) ||
                  trifft(t.eintrag.bereich) ||
                  trifft(t.eintrag.zusatz) ||
                  trifft(zeileVon(t)?.notiz)))
            t,
      ];
      tabelle = _Termintabelle(
        termine: sichtbar,
        erledigt: erledigt,
        zeileVon: zeileVon,
        wohnungsnamen: {
          if (alleWohnungen case final alle? when alle.length > 1)
            for (final w in alle) w.name,
        },
        vertragVon: (t) => _vertragZu(t, vertraege.value),
        gesperrt: {
          for (final t in sichtbar)
            if (t.eintrag.art == Terminart.steuererklaerung)
              if (steuerjahrVon(t.eintrag) case final jahr? when _jahrLaedt(jahr)) t,
        },
        leerText: _filter == _Filter.eigene && eigene.isEmpty
            ? 'Noch keine eigenen Termine.'
            : 'Keine Termine für diese Auswahl.',
        onTap: (termin) => _oeffnen(termin, eigene),
        onAbhaken: _abhaken,
        onGekuendigt: _gekuendigt,
        onZuruecknehmen: _zuruecknehmenEigenen,
        onMenue: (offen) => _auswahlOffen = offen,
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Modulkuerzel(
            onNeu: _neu,
            onSuchen: leer ? null : _zurSuche,
            child: Modulkopf(
              titel: 'Termine & Fristen',
              untertitel: '${anzahl == 1 ? '1 Termin' : '$anzahl Termine und Fristen'} aus '
                  'Verträgen, Einnahmen & Ausgaben, Zählern, Krediten, Baufinanzierung, '
                  'Sparzielen, Abrechnungen, Steuer, Zuschüssen und eigenen Einträgen',
              aktionen: [
                _Vorschauwahl(
                  monate: vorschau,
                  onGewaehlt: (monate) => ref
                      .read(datenbankProvider)
                      .setzeEinstellung(Einstellung.terminVorschauMonate, '$monate'),
                  onOffen: (offen) => _auswahlOffen = offen,
                ),
                IconButton.outlined(
                  tooltip: 'Benachrichtigungen',
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const BenachrichtigungenDialog(),
                  ),
                  style: IconButton.styleFrom(
                    fixedSize: const Size(40, 40),
                    foregroundColor: AppFarben.primaer,
                    side: const BorderSide(color: AppFarben.rahmenStark),
                  ),
                  // Die einfache Glocke steht schon für das Modul selbst.
                  icon: Icon(
                    erinnert
                        ? Icons.notifications_active_outlined
                        : Icons.notifications_off_outlined,
                    size: 20,
                  ),
                ),
                FilledButton.icon(
                  onPressed: _bearbeiten,
                  icon: const Icon(Icons.add, size: 20),
                  label: const Text('Neuer Termin'),
                ),
              ],
            ),
          ),
          const SizedBox(height: Mass.abstand24),
          if (fehlband != null) ...[
            Hinweisband(typ: StatusTyp.warnung, text: fehlband),
            const SizedBox(height: Mass.abstand24),
          ],
          if (leer)
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: Leerzustand(
                  icon: Icons.notifications_outlined,
                  titel: 'Noch keine Termine',
                  erklaerung: 'Kündigungsfristen, fällige Beiträge, Einnahmen und Ausgaben mit '
                      'Zahltag, Zählerablesungen, letzte Kreditraten, Zinsbindung, Sparziele, '
                      'Abrechnungen, Steuerfristen, Vorauszahlungen und Weiteranträge '
                      'erscheinen hier von selbst, sobald sie erfasst sind. Eigene Termine '
                      'wie TÜV oder Ausweis trägst du selbst ein.',
                  aktion: 'Neuer Termin',
                  onAktion: _bearbeiten,
                ),
              ),
            )
          else ...[
            Row(
              children: [
                for (final (i, (bezeichnung, wert, zusatz)) in [
                  (
                    'Dringend',
                    '${liste.dringend}',
                    ueberfaellig == 0
                        ? 'in den nächsten 30 Tagen'
                        : 'davon $ueberfaellig überfällig',
                  ),
                  ('Bald', '${liste.bald}', 'in 31 bis 90 Tagen'),
                  ('Geplant', '${liste.geplant}', 'später als 90 Tage'),
                  (
                    'Nächster Termin',
                    naechster == null ? '–' : datumText(naechster.datum),
                    naechster?.eintrag.bezeichnung ?? 'kein Termin in der Vorschau',
                  ),
                ].indexed) ...[
                  if (i > 0) const SizedBox(width: Mass.abstand16),
                  Expanded(
                    // Der Name des nächsten Termins ist oft länger als die Karte.
                    child: Titelhinweis(
                      titel: zusatz,
                      stil: Theme.of(context).textTheme.bodySmall,
                      platz: (breite) => breite - 2 * Mass.abstand20,
                      child: KpiKarte(bezeichnung: bezeichnung, wert: wert, zusatz: zusatz),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: Mass.abstand24),
            Wrap(
              spacing: Mass.abstand8,
              runSpacing: Mass.abstand8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Suchfeld(
                  controller: _suche,
                  focusNode: _suchfokus,
                  hinweis: 'Termin, Bereich oder Notiz suchen',
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(width: Mass.abstand8),
                for (final f in _Filter.values)
                  AuswahlChip(
                    text: f.bezeichnung,
                    ausgewaehlt: f == _filter,
                    onTap: () => setState(() => _filter = f),
                  ),
              ],
            ),
            const SizedBox(height: Mass.abstand24),
            Expanded(child: tabelle),
          ],
        ],
      ),
    );
  }
}

/// Figma: „Auswahl · Vorschau“ – legt fest, wie weit die Liste vorausschaut.
class _Vorschauwahl extends StatelessWidget {
  const _Vorschauwahl({required this.monate, required this.onGewaehlt, required this.onOffen});

  final int monate;
  final ValueChanged<int> onGewaehlt;

  /// Meldet, ob die Auswahl gerade aufgeklappt ist. Sie ist keine eigene Seite,
  /// deshalb hält die Prüfung auf offene Dialoge die Kürzel hier nicht auf.
  final ValueChanged<bool> onOffen;

  static const _auswahl = [3, 6, 12, 24, 36];

  @override
  Widget build(BuildContext context) {
    return _Menue(
      onOffen: onOffen,
      builder: (context, menue, _) => OutlinedButton.icon(
        onPressed: () => menue.isOpen ? menue.close() : menue.open(),
        iconAlignment: IconAlignment.end,
        icon: const Icon(Icons.keyboard_arrow_down, size: 20),
        label: Text('Vorschau: ${_monateText(monate)}'),
      ),
      menuChildren: [
        // Ein anderswo gesetzter Wert bleibt wählbar.
        for (final m in {..._auswahl, monate}.toList()..sort())
          MenuItemButton(onPressed: () => onGewaehlt(m), child: Text(_monateText(m))),
      ],
    );
  }
}

/// Ein Menü an einem Knopf, das meldet, ob es offen ist. Verschwindet es,
/// während es offen ist – etwa weil seine Zeile nach einer Änderung der Daten
/// wegfällt –, ruft das Menü selbst kein `onClose`; dann meldet es hier „zu“,
/// sonst wirkten die Kürzel nicht mehr.
class _Menue extends StatefulWidget {
  const _Menue({
    super.key,
    required this.onOffen,
    required this.builder,
    required this.menuChildren,
    this.breite,
  });

  final ValueChanged<bool> onOffen;
  final MenuAnchorChildBuilder builder;
  final List<Widget> menuChildren;

  /// Mit einer Breite liegt das Menü rechtsbündig unter dem Knopf, sonst
  /// linksbündig.
  final double? breite;

  @override
  State<_Menue> createState() => _MenueState();
}

class _MenueState extends State<_Menue> {
  bool _offen = false;

  void _melden(bool offen) {
    _offen = offen;
    widget.onOffen(offen);
  }

  @override
  void dispose() {
    if (_offen) widget.onOffen(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final breite = widget.breite;
    return MenuAnchor(
      onOpen: () => _melden(true),
      onClose: () => _melden(false),
      alignmentOffset: breite == null ? Offset.zero : Offset(-breite, 0),
      style: breite == null
          ? null
          : MenuStyle(
              alignment: AlignmentDirectional.bottomEnd,
              minimumSize: WidgetStatePropertyAll(Size(breite, 0)),
              maximumSize: WidgetStatePropertyAll(Size(breite, double.infinity)),
            ),
      builder: widget.builder,
      menuChildren: widget.menuChildren,
    );
  }
}

/// Tabelle nach dem Figma-Baustein „Tabelle/Terminzeile“.
class _Termintabelle extends StatelessWidget {
  const _Termintabelle({
    required this.termine,
    required this.erledigt,
    required this.zeileVon,
    required this.wohnungsnamen,
    required this.vertragVon,
    required this.gesperrt,
    required this.leerText,
    required this.onTap,
    required this.onAbhaken,
    required this.onGekuendigt,
    required this.onZuruecknehmen,
    required this.onMenue,
  });

  final List<Termin> termine;

  /// Die Zeilen, die schon abgehakt sind – nur unter „Eigene Termine“.
  final Set<Termin> erledigt;

  /// Der eigene Termin hinter einer Zeile; `null` bei allen anderen.
  final TerminZeile? Function(Termin) zeileVon;

  /// Die Namen, die am Anfang einer kleinen Zeile stehen können; leer, solange
  /// es nur eine Wohnung gibt.
  final Set<String> wohnungsnamen;

  /// Der Vertrag hinter einer Kündigungsfrist; `null`, wenn es ihn nicht gibt.
  final VertragMitStand? Function(Termin) vertragVon;

  /// Die Steuererklärungen, die sich noch nicht abhaken lassen, weil ihr
  /// Steuerjahr lädt.
  final Set<Termin> gesperrt;
  final String leerText;
  final ValueChanged<Termin> onTap;
  final void Function(Termin termin, {bool laeuftWeiter}) onAbhaken;
  final ValueChanged<Termin> onGekuendigt;
  final ValueChanged<Termin> onZuruecknehmen;

  /// Meldet, ob ein Zeilenmenü offen ist.
  final ValueChanged<bool> onMenue;

  Widget _terminzelle(Termin t, TextStyle? betont) {
    final zeile = zeileVon(t);
    final zusatz = zeile == null
        ? null
        : terminzusatz(
            monate: zeile.wiederholenMonate,
            wiederholenBis: zeile.wiederholenBis,
            notiz: zeile.notiz,
          );
    final titel = t.eintrag.bezeichnung;
    if (zeile == null) {
      if (t.eintrag.quelle case Terminquelle.zaehler || Terminquelle.nebenkosten) {
        final klein = t.eintrag.zusatz;
        final inhalt = klein == null
            ? Text(titel, maxLines: 1, overflow: TextOverflow.ellipsis, style: betont)
            : _MitZusatz(titel: titel, zusatz: klein, wohnungsnamen: wohnungsnamen, stil: betont);
        // Der ganze Titel steht auch dann da, wenn die Zeile ihn kürzt.
        if (t.eintrag.hinweis case final hinweis?) {
          return Tooltip(
            message: '$titel\n\n$hinweis',
            constraints: const BoxConstraints(maxWidth: 420),
            child: inhalt,
          );
        }
        return Titelhinweis(titel: titel, stil: betont, child: inhalt);
      }
    }
    final zelle = zusatz == null
        ? Text(titel, maxLines: 1, overflow: TextOverflow.ellipsis, style: betont)
        : Zweizeilig(titel, zusatz);
    final notiz = zeile?.notiz?.trim() ?? '';
    // Die Zeile zeigt nur den Anfang der Notiz; ganz steht sie beim Zeigen.
    return notiz.isEmpty
        ? Titelhinweis(titel: titel, stil: betont, child: zelle)
        : Tooltip(message: notiz, constraints: const BoxConstraints(maxWidth: 420), child: zelle);
  }

  /// Häkchen, Menü oder „Zurücknehmen“ einer Zeile; leer, wo es nichts
  /// abzuhaken gibt.
  Widget _knopf(Termin t) {
    if (erledigt.contains(t)) {
      return OhneTastenwiederholung(
        child: IconButton(
          tooltip: 'Zurücknehmen',
          iconSize: 20,
          color: AppFarben.textSekundaer,
          icon: const Icon(Icons.undo),
          onPressed: () => onZuruecknehmen(t),
        ),
      );
    }
    // Was vergangen ist, mahnt nicht mehr und wird nicht mehr abgehakt.
    if (!(t.eintrag.art?.abhakbar ?? false) || istVergangen(t)) {
      return const SizedBox.shrink();
    }
    if (t.eintrag.art != Terminart.kuendigungsfrist) {
      return OhneTastenwiederholung(
        child: IconButton(
          tooltip: 'Abhaken',
          iconSize: 20,
          color: AppFarben.textSekundaer,
          icon: const Icon(Icons.check_circle_outline),
          onPressed: gesperrt.contains(t) ? null : () => onAbhaken(t),
        ),
      );
    }
    // Ohne Vertrag lässt sich die Verlängerung nicht bestimmen: Die Zeile
    // verhält sich wie eine Frist ohne Verlängerung.
    final vertrag = vertragVon(t);
    final verlaengert = (vertrag?.vertrag.verlaengerungMonate ?? 0) > 0;
    return _Menue(
      // Die Tabelle baut ihre Zeilen nach der Nummer. Ohne Schlüssel bliebe ein
      // offenes Menü stehen, wenn ein anderer Termin an seine Zeile rückt, und
      // wirkte dann auf diesen; so entsteht ein neues, und das alte meldet „zu“.
      key: ValueKey(t.eintrag.schluessel),
      onOffen: onMenue,
      // Wie im Entwurf unter dem Knopf, rechts mit ihm bündig.
      breite: 280,
      builder: (context, menue, _) => IconButton(
        tooltip: verlaengert ? 'Läuft weiter oder gekündigt' : 'Erledigt oder gekündigt',
        iconSize: 20,
        color: AppFarben.textSekundaer,
        icon: const Icon(Icons.check_circle_outline),
        onPressed: () => menue.isOpen ? menue.close() : menue.open(),
      ),
      menuChildren: [
        MenuItemButton(
          onPressed: () => onAbhaken(t, laeuftWeiter: verlaengert),
          child: Text(verlaengert ? 'Läuft weiter …' : 'Erledigt …'),
        ),
        MenuItemButton(
          onPressed: vertrag == null ? null : () => onGekuendigt(t),
          child: const Text('Gekündigt – Enddatum eintragen …'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final primaer = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);

    return Datentabelle(
      zeilenhoehe: 48,
      mindestbreite: 936,
      leerText: leerText,
      spalten: const [
        Tabellenspalte('Datum', breite: 100),
        Tabellenspalte('Termin / Frist'),
        Tabellenspalte('Bereich', breite: 170),
        Tabellenspalte('Fällig', breite: 120),
        Tabellenspalte('Status', breite: 130),
        Tabellenspalte('', breite: 40),
        Tabellenspalte('', breite: 20),
      ],
      zeilen: termine.length,
      onTap: (i) => onTap(termine[i]),
      zellen: (context, i) {
        final t = termine[i];
        // Ein abgehakter eigener Termin ist erledigt; eigene Termine, die
        // länger zurückliegen, als die Vorschau zeigt, gelten als vergangen.
        final (typ, status) = erledigt.contains(t)
            ? (StatusTyp.positiv, 'Erledigt')
            : istVergangen(t)
                ? (StatusTyp.neutral, 'Vergangen')
                : dringlichkeitsstatus(t.dringlichkeit);
        return [
          Text(datumText(t.datum), style: primaer),
          _terminzelle(t, betont),
          Text(t.eintrag.bereich, maxLines: 1, overflow: TextOverflow.ellipsis, style: sekundaer),
          Text(faelligText(t.tage), style: sekundaer),
          StatusChip(typ: typ, text: status),
          _knopf(t),
          // Der Pfeil führt in das Modul, aus dem der Termin stammt.
          if (modulFuer(t.eintrag.quelle) == null)
            const SizedBox.shrink()
          else
            const Icon(Icons.chevron_right, size: 20, color: AppFarben.textTertiaer),
        ];
      },
    );
  }
}

/// Ein Termin mit seiner kleinen Zeile. Beginnt sie mit dem Namen einer Wohnung,
/// wird zuerst dieser gekürzt, höchstens bis auf [_mindestname]; erst danach endet
/// der Rest mit „…“. So bleibt zu lesen, um welche Abrechnung es geht.
class _MitZusatz extends StatelessWidget {
  const _MitZusatz({
    required this.titel,
    required this.zusatz,
    required this.wohnungsnamen,
    required this.stil,
  });

  final String titel;
  final String zusatz;
  final Set<String> wohnungsnamen;
  final TextStyle? stil;

  // Bei der kleinsten Fensterbreite bleibt so neben dem Namen Platz für das ganze
  // „ursprüngliche Abrechnung“.
  static const _mindestname = 56.0;

  /// Name und Rest samt Trennzeichen; von zwei passenden Namen gilt der längere.
  (String, String)? get _geteilt {
    final passende = [
      for (final name in wohnungsnamen)
        if (zusatz.startsWith('$name · ')) name,
    ]..sort((a, b) => b.length.compareTo(a.length));
    final name = passende.firstOrNull;
    return name == null ? null : (name, zusatz.substring(name.length));
  }

  Text _einzeilig(String text, TextStyle? stil) =>
      Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: stil);

  @override
  Widget build(BuildContext context) {
    final klein =
        Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    double breite(String text) {
      final maler = TextPainter(
        text: TextSpan(text: text, style: DefaultTextStyle.of(context).style.merge(klein)),
        maxLines: 1,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final gemessen = maler.width.ceilToDouble();
      maler.dispose();
      return gemessen;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _einzeilig(titel, stil),
        if (_geteilt case (final name, final rest))
          LayoutBuilder(
            builder: (context, grenzen) {
              final ganz = breite(name);
              final platz = grenzen.maxWidth - breite(rest);
              return Row(
                children: [
                  SizedBox(
                    width: math.min(ganz, math.max(platz, _mindestname)),
                    child: _einzeilig(name, klein),
                  ),
                  Expanded(child: _einzeilig(rest, klein)),
                ],
              );
            },
          )
        else
          _einzeilig(zusatz, klein),
      ],
    );
  }
}

/// Verlauf der erledigten Termine, der abgegebenen Steuererklärungen, der
/// bezahlten Vorauszahlungen und der abgehakten einmaligen Posten (Figma:
/// „Termine & Fristen · Erledigt – Verlauf“), der zuletzt erledigte zuerst.
class _Verlaufstabelle extends StatelessWidget {
  const _Verlaufstabelle({required this.eintraege, required this.leerText});

  final List<_Verlaufszeile> eintraege;
  final String leerText;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final primaer = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final tertiaer = text.bodyMedium?.copyWith(color: AppFarben.textTertiaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    Text einzeilig(String inhalt, TextStyle? stil) =>
        Text(inhalt, maxLines: 1, overflow: TextOverflow.ellipsis, style: stil);

    return LayoutBuilder(
      builder: (context, grenzen) => Datentabelle(
        zeilenhoehe: 48,
        mindestbreite: _mindestbreite,
        leerText: leerText,
        spalten: [
          const Tabellenspalte('Erledigt am', breite: 100),
          const Tabellenspalte('Termin / Frist'),
          const Tabellenspalte('Zum Termin', breite: 184),
          const Tabellenspalte('Bereich', breite: 150),
          Tabellenspalte('Notiz', breite: _notizbreite(grenzen.maxWidth)),
          const Tabellenspalte('', breite: 40),
        ],
        zeilen: eintraege.length,
        onTap: (i) => eintraege[i].onTap?.call(),
        zellen: (context, i) {
          final e = eintraege[i];
          final chip = e.geloescht;
          final notiz = e.notiz;
          return [
            Text(datumText(e.erledigtAm), style: primaer),
            Row(
              children: [
                Flexible(
                  child: Titelhinweis(
                    titel: e.bezeichnung,
                    stil: betont,
                    child: einzeilig(e.bezeichnung, betont),
                  ),
                ),
                if (chip != null) ...[
                  const SizedBox(width: Mass.abstand8),
                  StatusChip(typ: StatusTyp.neutral, text: chip),
                ],
              ],
            ),
            einzeilig(e.zumTermin, sekundaer),
            einzeilig(e.bereich, sekundaer),
            notiz.isEmpty ? Text('–', style: tertiaer) : einzeilig(notiz, sekundaer),
            OhneTastenwiederholung(
              child: IconButton(
                tooltip: 'Zurücknehmen',
                iconSize: 20,
                color: AppFarben.textSekundaer,
                icon: const Icon(Icons.undo),
                onPressed: e.onZuruecknehmen,
              ),
            ),
          ];
        },
      ),
    );
  }

  static const _mindestbreite = 936.0;

  /// „Termin / Frist“ und „Notiz“ teilen sich den freien Platz 3 : 2. Die
  /// Datentabelle teilt Spalten ohne Breite nur gleich auf; deshalb bekommt
  /// „Notiz“ zwei Fünftel dessen, was die festen Spalten, ihre Abstände und der
  /// Innenrand der Tabelle in der Breite [breite] übrig lassen.
  static double _notizbreite(double breite) {
    const fest = 100.0 + 184 + 150 + 40 + 5 * Mass.abstand16 + 2 * Mass.abstand20;
    return (math.max(breite, _mindestbreite) - fest) * 2 / 5;
  }
}
