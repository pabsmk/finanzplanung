import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/vertraege_repository.dart';
import '../../domain/posten/monatswert.dart' show rhythmusMonate;
import '../../domain/vertraege/vertragsfristen.dart';
import '../design/tokens.dart';
import '../haushaltsbuch/konten_anbieter.dart';
import '../haushaltsbuch/kontoimport_anbieter.dart' show kontoimportRepositoryProvider;
import '../jahresabschluss/jahresabschluss_anbieter.dart' show archivjahreProvider;
import '../steuer/beleg_aus_zahlung.dart' show belegBleibtText;
import '../steuer/steuer_anbieter.dart' show belegquellenProvider;
import '../widgets/archivhinweis.dart';
import '../widgets/betragsfeld.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import '../widgets/verlaufstexte.dart';
import '../widgets/zielkontofeld.dart';
import '../zahlungen/zahlungshinweise.dart' show kontosatzLoeschen;
import 'vertraege_anbieter.dart';

/// Einheit, in der die Kündigungsfrist im Dialog erfasst wird. Wochen und
/// Tage werden beide als Tage gespeichert.
enum _Fristeinheit {
  monate('Monate'),
  wochen('Wochen'),
  tage('Tage');

  const _Fristeinheit(this.bezeichnung);
  final String bezeichnung;
}

/// Öffnet „Neuer Vertrag“ oder, mit [vertrag], „Vertrag bearbeiten“. Aus
/// [alle] kommen die Namen, die schon vergeben sind, und die der gekündigten
/// Verträge – der bearbeitete Vertrag zählt dabei nicht mit.
Future<void> zeigeVertragDialog(
  BuildContext context,
  List<VertragMitStand> alle, [
  VertragMitStand? vertrag,
]) =>
    showDialog<void>(
      context: context,
      builder: (_) => VertragDialog(
        bisher: vertrag?.vertrag,
        vergebeneNamen: {
          for (final v in alle)
            if (v.vertrag.id != vertrag?.vertrag.id) v.vertrag.name,
        },
        gekuendigteNamen: {
          for (final v in alle)
            if (v.vertrag.id != vertrag?.vertrag.id && !v.statusAktiv) v.vertrag.name,
        },
      ),
    );

/// Dialog zum Anlegen und Bearbeiten eines Vertrags
/// (Figma: „Dialog · Vertrag bearbeiten“).
class VertragDialog extends ConsumerStatefulWidget {
  const VertragDialog({
    super.key,
    this.bisher,
    required this.vergebeneNamen,
    this.gekuendigteNamen = const {},
  });

  /// Der zu bearbeitende Vertrag; `null` legt einen neuen an.
  final VertragZeile? bisher;

  /// Namen aller anderen Verträge – der Name muss eindeutig sein.
  final Set<String> vergebeneNamen;

  /// Die davon, deren Vertrag nicht mehr läuft. Zahlungen hängen am Namen:
  /// Auch der Nachfolger eines gekündigten Vertrags braucht deshalb einen
  /// eigenen – das Feld sagt dann, woran es liegt.
  final Set<String> gekuendigteNamen;

  @override
  ConsumerState<VertragDialog> createState() => _VertragDialogState();
}

class _VertragDialogState extends ConsumerState<VertragDialog> {
  final _formular = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.bisher?.name);
  late final _anbieter = TextEditingController(text: widget.bisher?.anbieter);
  late final _nummer = TextEditingController(text: widget.bisher?.vertragsnummer);
  late final _betrag = TextEditingController(
    text: widget.bisher == null ? '' : zahlText(widget.bisher!.betrag),
  );
  late final _toleranz = TextEditingController(
    text: widget.bisher?.betragstoleranz == null ? '' : zahlText(widget.bisher!.betragstoleranz!),
  );
  late final _notiz = TextEditingController(text: widget.bisher?.notizText ?? '');
  late final _beginn = TextEditingController(text: _datum(widget.bisher?.beginn));
  late final _endetAm = DatumController(text: _datum(widget.bisher?.endetAm), art: Datumsart.frei);
  late final _laufzeitAb =
      DatumController(text: _datum(widget.bisher?.laufzeitAb), art: Datumsart.frei);
  late final _mindestlaufzeit = _monatsfeld(widget.bisher?.mindestlaufzeitMonate);
  late final _verlaengerung = _monatsfeld(widget.bisher?.verlaengerungMonate);

  // Eine Frist in Tagen, die volle Wochen ergibt, zeigt der Dialog in Wochen.
  late final _einheit0 = switch (widget.bisher?.kuendigungsfristTage) {
    null => _Fristeinheit.monate,
    final tage when tage > 0 && tage % 7 == 0 => _Fristeinheit.wochen,
    _ => _Fristeinheit.tage,
  };
  late _Fristeinheit _einheit = _einheit0;
  late final _kuendigungsfrist = TextEditingController(
    text: switch (_einheit0) {
      _Fristeinheit.monate => widget.bisher?.kuendigungsfristMonate.toString() ?? '',
      _Fristeinheit.wochen => '${widget.bisher!.kuendigungsfristTage! ~/ 7}',
      _Fristeinheit.tage => '${widget.bisher!.kuendigungsfristTage!}',
    },
  );

  late String? _kategorie = widget.bisher?.kategorie;
  late String? _intervall = widget.bisher?.intervall;
  late String _status = widget.bisher?.status ?? statusAktiv;
  late bool _jederzeit = widget.bisher?.jederzeitKuendbar ?? false;
  bool _speichert = false;

  /// Das Sparkonto, auf das der Vertrag einzahlt; geschrieben wird es nur,
  /// wenn der letzte Aufbau das Feld „Zielkonto (optional)“ gezeigt hat.
  late int? _zielkonto = widget.bisher?.zielkontoId;
  bool _zielkontofeld = false;

  static String _datum(DateTime? datum) => datum == null ? '' : datumText(datum);

  static TextEditingController _monatsfeld(int? monate) =>
      TextEditingController(text: monate?.toString() ?? '');

  @override
  void dispose() {
    for (final c in [
      _name,
      _anbieter,
      _nummer,
      _betrag,
      _toleranz,
      _notiz,
      _beginn,
      _endetAm,
      _laufzeitAb,
      _mindestlaufzeit,
      _verlaengerung,
      _kuendigungsfrist,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Leeres Feld zählt als 0 Monate; `null` bei ungültiger Eingabe.
  static int? _monate(String text) {
    final t = text.trim();
    if (t.isEmpty) return 0;
    final n = int.tryParse(t);
    return (n == null || n < 0) ? null : n;
  }

  static String? _pflicht(String? text) => (text ?? '').trim().isEmpty ? 'Pflichtfeld' : null;

  static String? _monatePruefen(String? text) =>
      _monate(text ?? '') == null ? 'Ganze Zahl ab 0' : null;

  /// Der Name muss unter allen Verträgen eindeutig sein, auch gegenüber den
  /// gekündigten.
  String? _namePruefen(String name) {
    if (widget.gekuendigteNamen.contains(name)) {
      return 'So heißt schon ein gekündigter Vertrag – gib dem neuen einen eigenen Namen, '
          'z. B. mit Jahr';
    }
    return widget.vergebeneNamen.contains(name) ? 'Diesen Namen gibt es schon' : null;
  }

  /// Der gespeicherte Vertrag mit Beitragsänderungen und Lauf aus der
  /// Übersicht; `null` bei einem neuen Vertrag oder wenn es ihn nicht mehr
  /// gibt.
  VertragMitStand? _eintrag(AsyncValue<List<VertragMitStand>>? uebersicht) {
    final bisher = widget.bisher;
    if (bisher == null) return null;
    return uebersicht?.value?.where((v) => v.vertrag.id == bisher.id).firstOrNull;
  }

  /// Die Kündigungsfrist im Formular so, wie sie gespeichert wird; `null` bei
  /// unlesbarer Eingabe. In Wochen oder Tagen erfasst, zählen die Monate
  /// nicht, bleiben aber beim gespeicherten Wert.
  ({int monate, int? tage})? _frist() {
    final n = _monate(_kuendigungsfrist.text);
    if (n == null) return null;
    final monate = widget.bisher?.kuendigungsfristMonate ?? 0;
    return switch (_einheit) {
      _Fristeinheit.monate => (monate: n, tage: null),
      _Fristeinheit.wochen => (monate: monate, tage: 7 * n),
      _Fristeinheit.tage => (monate: monate, tage: n),
    };
  }

  /// Die Fristen aus den Werten im Formular für einen laufenden Vertrag ohne
  /// Ende und ohne Prüfung – für Vorschau und Vorbelegung von „Endet am“.
  /// Lässt sich nichts rechnen, steht statt der Fristen der Satz, der sagt,
  /// woran es liegt.
  ({Vertragsfristen? fristen, String? fehlt}) _formularfristen(DateTime stichtag) {
    final beginn = datumAusFeld(ref, _beginn.text);
    final laufzeitAb = _laufzeitAb.datum(ref);
    if ((laufzeitAb ?? beginn) == null) {
      return (
        fristen: null,
        fehlt: 'Ohne Vertragsbeginn und ohne „Vertragsjahr beginnt am“ werden keine Fristen '
            'berechnet.',
      );
    }
    final mlz = _monate(_mindestlaufzeit.text);
    final verlaengerung = _monate(_verlaengerung.text);
    final frist = _frist();
    final fristInMonaten = _einheit == _Fristeinheit.monate;
    if (mlz == null || verlaengerung == null || (frist == null && fristInMonaten)) {
      return (fristen: null, fehlt: 'Laufzeiten bitte in ganzen Monaten angeben.');
    }
    if (frist == null) {
      final einheit = _einheit == _Fristeinheit.wochen ? 'Wochen' : 'Tagen';
      return (fristen: null, fehlt: 'Kündigungsfrist bitte in ganzen $einheit angeben.');
    }
    final fristen = berechneVertragsfristen(
      beginn: beginn,
      mindestlaufzeitMonate: mlz,
      verlaengerungMonate: verlaengerung,
      kuendigungsfristMonate: frist.monate,
      aktiv: true,
      stichtag: stichtag,
      warnfristTage: 0,
      jederzeitKuendbar: _jederzeit,
      kuendigungsfristTage: frist.tage,
      laufzeitAb: laufzeitAb,
    );
    return (fristen: fristen, fehlt: null);
  }

  /// Zeigt schon beim Ausfüllen, welche Termine sich aus den Angaben ergeben.
  String _fristenVorschau(DateTime stichtag) {
    final (:fristen, :fehlt) = _formularfristen(stichtag);
    if (fristen == null) return fehlt!;
    final ende = fristen.naechstesKuendbaresEnde;
    final bis = fristen.kuendigenBis;
    if (ende == null) return '';
    if (bis == null) return 'Jederzeit kündbar · frühestes Ende ${datumText(ende)}';
    return 'Kündbar zum ${datumText(ende)} · Kündigung bis ${datumText(bis)}';
  }

  /// Wird der Vertrag gekündigt, endet er meist zum nächsten kündbaren Ende;
  /// das steht dann schon im Feld. Ein Wert im Feld bleibt stehen.
  void _statusWechseln(String? status) {
    final neu = status ?? statusAktiv;
    setState(() {
      if (_status == statusAktiv && neu != statusAktiv && _endetAm.text.trim().isEmpty) {
        final stichtag = ref.read(stichtagProvider);
        final ende = _formularfristen(stichtag).fristen?.naechstesKuendbaresEnde;
        // Ein schon verstrichenes Ende (ohne Verlängerung) wäre kein Vorschlag,
        // sondern nähme dem Vertrag rückwirkend Monate; das Feld bleibt leer.
        if (ende != null && !ende.isBefore(nurDatum(stichtag))) {
          _endetAm.text = datumText(ende);
        }
      }
      _status = neu;
    });
  }

  /// Der Hinweis auf abgeschlossene Jahre, wenn sich „Endet am“ gegenüber dem
  /// gespeicherten Wert ändert; sonst `null`.
  String? _archivhinweis(List<int> archivjahre) {
    final feld = _endetAm.datum(ref);
    // Unlesbares meldet das Feld selbst; es zählt nicht als Änderung.
    if (_endetAm.text.trim().isNotEmpty && feld == null) return null;
    final bisher = widget.bisher;
    final gespeichert = bisher?.endetAm;
    if (feld == null && gespeichert == null) return null;
    if (feld != null && gespeichert != null && nurDatum(feld) == nurDatum(gespeichert)) {
      return null;
    }

    // Zählt der Vertrag vorher oder nachher gar nicht, ändert sich seine ganze
    // Laufzeit – betroffen ist alles ab dem Beginn, ohne Beginn jedes Jahr.
    final zaehltNicht = (bisher != null && bisher.status != statusAktiv && gespeichert == null) ||
        (_status != statusAktiv && feld == null);
    if (zaehltNicht) {
      final beginn = _beginn.text.trim().isEmpty
          ? null
          : datumAusFeld(ref, _beginn.text) ?? bisher?.beginn;
      return archivsatz(archivjahreAb(archivjahre, beginn ?? DateTime.utc(1)));
    }
    final von = [?feld, ?gespeichert].reduce((a, b) => a.isBefore(b) ? a : b);
    return archivsatz(archivjahreAb(archivjahre, von));
  }

  /// Der Satz unter Betrag und Intervall, solange es Beitragsänderungen gibt.
  /// Die Beträge kommen aus den gespeicherten Werten, nicht aus dem Feld.
  static String _beitragshinweis(VertragMitStand eintrag) {
    final lauf = eintrag.lauf;
    final naechste = lauf.naechsteAenderung;
    return 'Aktuell gelten ${euro(lauf.betragAmStichtag)}'
        '${naechste == null ? '' : ', ab ${monatText(naechste.gueltigAb)} ${euro(naechste.wert)}'}'
        '. Die Beitragsänderungen stehen in der Vertragsansicht. ${intervallSperre('Beitrag')}';
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    final beginn = datumAusFeld(ref, _beginn.text);
    final ende = _endetAm.datum(ref);

    // Schieben Beginn oder Ende Beitragsänderungen aus der Laufzeit oder
    // wieder hinein, fragt der Dialog vorher nach.
    final eintrag = _eintrag(ref.read(vertragsuebersichtProvider));
    if (eintrag != null && eintrag.beitraege.isNotEmpty) {
      final alt = eintrag.lauf.zerlegung;
      final neu = alt.verlauf.zerlege(beginn: beginn, ende: ende);
      final gruende = ruhendGruende(
        'Beitrag',
        neuRuhend: alt.wirksam.where(neu.ruhend.contains).length,
        wiederWirksam: alt.ruhend.where(neu.wirksam.contains).length,
      );
      if (gruende.isNotEmpty &&
          !await trotzdemSpeichern(context, 'Vertrag trotzdem speichern?', gruende)) {
        return;
      }
      if (!mounted) return;
    }

    setState(() => _speichert = true);
    final frist = _frist()!;
    final notiz = _notiz.text.trim();
    final daten = VertraegeCompanion(
      name: Value(_name.text.trim()),
      anbieter: Value(_anbieter.text.trim()),
      kategorie: Value(_kategorie!),
      vertragsnummer: Value(_nummer.text.trim()),
      betrag: Value(zahlAusText(_betrag.text)!),
      intervall: Value(_intervall!),
      status: Value(_status),
      beginn: Value(beginn),
      mindestlaufzeitMonate: Value(_monate(_mindestlaufzeit.text)!),
      verlaengerungMonate: Value(_monate(_verlaengerung.text)!),
      kuendigungsfristMonate: Value(frist.monate),
      endetAm: Value(ende),
      jederzeitKuendbar: Value(_jederzeit ? true : null),
      kuendigungsfristTage: Value(frist.tage),
      laufzeitAb: Value(_laufzeitAb.datum(ref)),
      // Leer heißt: Jede Abweichung wird gemeldet.
      betragstoleranz: Value(Betragsfeld.wert(_toleranz)),
      // Immer mitschreiben, damit auch ein geleertes Feld gespeichert wird.
      notiz: Value(notiz.isEmpty ? null : notiz),
      // Ohne Feld bleibt der gespeicherte Wert.
      zielkontoId: _zielkontofeld ? Value(_zielkonto) : const Value.absent(),
    );
    try {
      await ref.read(vertraegeRepositoryProvider).speichern(daten, bisher: widget.bisher);
      if (mounted) Navigator.of(context).pop();
    } on VertragsnameVergeben catch (e) {
      if (!mounted) return;
      setState(() => _speichert = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  /// Die Zahlungen, die das Löschen des Vertrags [name] mitnimmt; `null`,
  /// solange sie laden oder wenn sie nicht lesbar sind.
  List<ZahlungZeile>? _zahlungenVon(String name) {
    final zahlungen = ref.read(alleZahlungenProvider);
    if (!zahlungen.hasValue || zahlungen.isLoading || zahlungen.hasError) return null;
    return [
      for (final z in zahlungen.requireValue)
        if (z.zuordnung == name && z.zahlungsart == zahlungsartVertrag) z,
    ];
  }

  /// Wie viele Steuerbelege zu den Zahlungen auf [name] bleiben; leer, wenn es
  /// keine gibt oder sie noch nicht geladen sind.
  String _belegsatz(String name) {
    final zahlungen = _zahlungenVon(name);
    final quellen = ref.read(belegquellenProvider);
    if (zahlungen == null || !quellen.hasValue || quellen.isLoading || quellen.hasError) return '';
    return belegBleibtText(
      quellen.requireValue.zahlZuZahlungen([for (final z in zahlungen) z.id]),
    );
  }

  /// Welche Kontostände das Löschen der Zahlungen auf [name] ändert; `null`,
  /// wenn keiner oder Zahlungen und Konten noch nicht geladen sind.
  String? _kontosatz(String name) {
    final zahlungen = _zahlungenVon(name);
    final konten = ref.read(kontenProvider);
    if (zahlungen == null) return null;
    if (!konten.hasValue || konten.isLoading || konten.hasError) return null;
    return kontosatzLoeschen(
      zahlungen: zahlungen,
      konten: konten.requireValue,
      bestand: ref.read(bestandskontoProvider).value?.id,
    );
  }

  Future<void> _loeschen() async {
    final vertrag = widget.bisher!;
    final anzahl = _eintrag(ref.read(vertragsuebersichtProvider))?.beitraege.length ?? 0;
    final beitraege = switch (anzahl) {
      0 => '',
      1 => 'Die ${aenderungWort('Beitrag')} wird mitgelöscht. ',
      _ => 'Die $anzahl ${aenderungWort('Beitrag', mehrzahl: true)} werden mitgelöscht. ',
    };
    var stichwoerter = '';
    try {
      final gemerkt = await ref
          .read(kontoimportRepositoryProvider)
          .stichwoerterAuf(kredit: false, name: vertrag.name);
      stichwoerter = switch (gemerkt) {
        0 => '',
        1 => '1 Stichwort verliert seine Zuordnung; der Kontoimport schlägt dann selbst vor. ',
        _ => '$gemerkt Stichwörter verlieren ihre Zuordnung; der Kontoimport schlägt dann '
            'selbst vor. ',
      };
    } catch (_) {
      // Lassen sich die Stichwörter nicht zählen, fragt der Dialog wie ohne sie.
    }
    if (!mounted) return;
    final kontosatz = _kontosatz(vertrag.name);
    final belegsatz = _belegsatz(vertrag.name);
    final bestaetigt = await loeschenBestaetigen(
      context,
      'Vertrag löschen?',
      '„${vertrag.name}“ und alle dazu erfassten Zahlungen werden gelöscht. '
          '$beitraege$stichwoerter${kontosatz == null ? '' : '$kontosatz '}'
          '${belegsatz.isEmpty ? '' : '$belegsatz '}'
          'Das lässt sich nicht rückgängig machen.',
    );
    if (!bestaetigt) return;
    await ref.read(vertraegeRepositoryProvider).loeschen(vertrag);
    if (mounted) Navigator.of(context).pop();
  }

  /// Das Feld „Zielkonto (optional)“ über die volle Breite – ab zwei Konten,
  /// wenn es ein offenes Sparkonto gibt oder der Vertrag ein Zielkonto hat;
  /// sonst und solange die Konten laden `null`.
  Widget? _zielkontofeldBauen({
    required bool mehrere,
    required List<KontoZeile>? konten,
  }) {
    final gespeichert = widget.bisher?.zielkontoId;
    if (konten == null ||
        !zielkontofeldSichtbar(mehrere: mehrere, konten: konten, gespeichert: gespeichert)) {
      return null;
    }
    return Formularzeile(felder: [
      Zielkontofeld(
        konten: konten,
        gespeichert: gespeichert,
        wert: _zielkonto,
        hilfetext: 'Das Sparkonto, auf das dieser Vertrag einzahlt. Dann erkennt die App die '
            'Gutschrift dort als Teil der Sparrate. Sie bleibt Ausgabe in Budget und '
            'Sparquote, senkt den geplanten Kontostand aber nicht.',
        // Zwei Sätze brauchen im schmalen Fenster drei Zeilen.
        hilfezeilen: 3,
        onChanged: (id) => _zielkonto = id,
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final kategorien = ref.watch(listenwerteProvider(Listen.kategorienAusgaben)).value;
    final statuswerte = ref.watch(listenwerteProvider(Listen.vertragsstatus)).value;
    final zahlungenProJahr = ref.watch(intervalleProvider).value;
    final intervalle = zahlungenProJahr?.keys.toList();
    final stichtag = ref.watch(stichtagProvider);
    // Ein neuer Vertrag hat nichts in der Übersicht und wartet nicht auf sie.
    final uebersicht = widget.bisher == null ? null : ref.watch(vertragsuebersichtProvider);
    final archivjahre = [
      for (final z in ref.watch(archivjahreProvider).value ?? const <JahrZeile>[]) z.jahr,
    ];
    // Gehalten, damit die Rückfrage beim Löschen die Kontostände und die
    // Steuerbelege nennen kann.
    if (widget.bisher != null) {
      ref.watch(alleZahlungenProvider);
      ref.watch(belegquellenProvider);
    }
    final kontenWert = ref.watch(kontenProvider);
    final mehrere = ref.watch(mehrereKontenProvider);

    if (kategorien == null ||
        statuswerte == null ||
        intervalle == null ||
        (uebersicht != null && (!uebersicht.hasValue || uebersicht.hasError))) {
      return const Dialog(
        child: Padding(
          padding: EdgeInsets.all(Mass.abstand32),
          child: Center(heightFactor: 1, child: CircularProgressIndicator()),
        ),
      );
    }
    _intervall ??= intervalle.contains('monatlich') ? 'monatlich' : intervalle.firstOrNull;

    final eintrag = _eintrag(uebersicht);
    final zielkontofeld = _zielkontofeldBauen(
      mehrere: mehrere,
      konten: kontenWert.isLoading || kontenWert.hasError ? null : kontenWert.value,
    );
    _zielkontofeld = zielkontofeld != null;
    final mitBeitraegen = eintrag != null && eintrag.beitraege.isNotEmpty;
    // Nur ein Intervall mit Rhythmus rechnet ohne erfasste Zahlung den Zahltag
    // aus dem Vertragsjahr oder dem Beginn; dann sagen die Hilfen, welcher Tag
    // dorthin gehört.
    final rhythmus = rhythmusMonate(zahlungenProJahr![_intervall]) != null;
    final hilfestil = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);

    // Ein gespeicherter Wert bleibt wählbar, auch wenn er nicht mehr in der Liste steht.
    List<DropdownMenuItem<String>> auswahl(List<String> werte, String? aktuell) => [
          for (final w in {...werte, ?aktuell})
            DropdownMenuItem(value: w, child: Text(w, overflow: TextOverflow.ellipsis)),
        ];

    return Dialograhmen(
      titel: widget.bisher == null ? 'Neuer Vertrag' : 'Vertrag bearbeiten',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: widget.bisher == null || _speichert ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          TextFormField(
            controller: _name,
            autofocus: widget.bisher == null,
            // Im halb breiten Feld braucht der Hinweis auf den gekündigten
            // Vertrag drei Zeilen.
            decoration: const InputDecoration(labelText: 'Vertrag', errorMaxLines: 3),
            validator: (t) => _pflicht(t) ?? _namePruefen(t!.trim()),
          ),
          TextFormField(
            controller: _anbieter,
            decoration: const InputDecoration(labelText: 'Anbieter'),
          ),
        ]),
        Formularzeile(felder: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: const Icon(Icons.keyboard_arrow_down, size: 20),
            initialValue: _kategorie,
            decoration: const InputDecoration(labelText: 'Kategorie'),
            items: auswahl(kategorien, _kategorie),
            onChanged: (w) => _kategorie = w,
            validator: (w) => w == null ? 'Pflichtfeld' : null,
          ),
          TextFormField(
            controller: _nummer,
            decoration: const InputDecoration(labelText: 'Vertragsnummer'),
          ),
        ]),
        ?zielkontofeld,
        Formularzeile(felder: [
          TextFormField(
            controller: _betrag,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: mitBeitraegen ? 'Betrag ab Beginn' : 'Betrag',
              suffixText: '€',
            ),
            validator: (t) {
              final betrag = zahlAusText(t ?? '');
              if (betrag == null) return 'Betrag angeben, z. B. 39,99';
              return betrag < 0 ? 'Betrag darf nicht negativ sein' : null;
            },
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: const Icon(Icons.keyboard_arrow_down, size: 20),
            initialValue: _intervall,
            decoration: const InputDecoration(labelText: 'Intervall'),
            items: auswahl(intervalle, _intervall),
            // Die Beitragsänderungen rechnen mit dem Intervall; es bleibt
            // deshalb fest, solange es sie gibt. Die Hilfe unter „Beginn“
            // folgt der Wahl sofort.
            onChanged: mitBeitraegen ? null : (w) => setState(() => _intervall = w),
            validator: (w) => w == null ? 'Pflichtfeld' : null,
          ),
          Betragsfeld(
            controller: _toleranz,
            bezeichnung: 'Erlaubte Abweichung',
            hilfe: 'Leer: Jede Abweichung wird gemeldet.',
            hilfeZeilen: 2,
            leerErlaubt: true,
            unlesbarText: 'Betrag ab 0 angeben, z. B. 5,00',
            negativText: 'Betrag ab 0 angeben, z. B. 5,00',
            // Im drittelbreiten Feld fände die Bezeichnung im leeren Feld
            // keinen Platz und würde gekürzt.
            bezeichnungOben: true,
          ),
        ]),
        if (mitBeitraegen)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Mass.abstand16,
              0,
              Mass.abstand16,
              Mass.abstand20,
            ),
            child: Text(_beitragshinweis(eintrag), style: hilfestil),
          ),
        Formularzeile(felder: [
          DatumFeld(
            controller: _beginn,
            bezeichnung: 'Beginn',
            kalenderStart: stichtag,
            hilfe: rhythmus
                ? 'Ein Tag, an dem schon gezahlt wurde, kein künftiger. Erfasste Zahlungen '
                    'gehen vor.'
                : null,
            // Im drittelbreiten Feld braucht der Satz vier Zeilen.
            hilfeZeilen: 4,
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: const Icon(Icons.keyboard_arrow_down, size: 20),
            initialValue: _status,
            decoration: const InputDecoration(labelText: 'Status'),
            items: auswahl(statuswerte, _status),
            onChanged: _statusWechseln,
          ),
          // Die Hilfe folgt dem Feldinhalt und dem Status.
          ListenableBuilder(
            listenable: _endetAm,
            builder: (context, _) => DatumFeld(
              controller: _endetAm,
              bezeichnung: 'Endet am',
              kalenderStart: stichtag,
              hilfe: _status != statusAktiv && _endetAm.text.trim().isEmpty
                  ? 'Ohne Enddatum zählt der gekündigte Vertrag im Plan nicht.'
                  : 'Zählt im Plan bis zu diesem Monat.',
              hilfeZeilen: 3,
              pruefen: (ende) {
                final beginn = datumAusFeld(ref, _beginn.text);
                return beginn != null && nurDatum(ende).isBefore(nurDatum(beginn))
                    ? 'Ende liegt vor dem Beginn'
                    : null;
              },
            ),
          ),
        ]),
        ListenableBuilder(
          listenable: Listenable.merge([_endetAm, _beginn]),
          builder: (context, _) {
            final satz = _archivhinweis(archivjahre);
            return satz == null
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(bottom: Mass.abstand20),
                    child: Hinweisband(typ: StatusTyp.info, text: satz),
                  );
          },
        ),
        Formularzeile(felder: [
          for (final (bezeichnung, controller) in [
            ('Mindestlaufzeit', _mindestlaufzeit),
            ('Verlängerung', _verlaengerung),
          ])
            ListenableBuilder(
              listenable: controller,
              builder: (context, _) => TextFormField(
                controller: controller,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: bezeichnung,
                  suffixText: controller.text.trim() == '1' ? 'Monat' : 'Monate',
                ),
                validator: _monatePruefen,
              ),
            ),
          TextFormField(
            controller: _kuendigungsfrist,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Kündigungsfrist',
              // Die Einheit steht im Feld, wo sonst „Monate“ steht.
              // Die Höhe des Felds, damit die Auswahl mittig neben der Zahl steht.
              suffixIcon: SizedBox(
                height: 48,
                child: Align(
                  widthFactor: 1,
                  child: Padding(
                    padding: const EdgeInsets.only(right: Mass.abstand8),
                    child: DropdownButton<_Fristeinheit>(
                      value: _einheit,
                      isDense: true,
                      underline: const SizedBox.shrink(),
                      icon: const Icon(Icons.keyboard_arrow_down, size: 18),
                      style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                      items: [
                        for (final e in _Fristeinheit.values)
                          DropdownMenuItem(value: e, child: Text(e.bezeichnung)),
                      ],
                      onChanged: (e) => setState(() => _einheit = e ?? _einheit),
                    ),
                  ),
                ),
              ),
            ),
            validator: _monatePruefen,
          ),
        ]),
        Formularzeile(felder: [
          DatumFeld(
            controller: _laufzeitAb,
            bezeichnung: 'Vertragsjahr beginnt am',
            kalenderStart: stichtag,
            // Ohne Rhythmus gibt es keinen Zahltag aus dem Vertragsjahr; dann
            // bleibt es beim ersten Satz.
            hilfe: 'Nur wenn das Vertragsjahr nicht am Beginn startet, z. B. immer am 01.01.'
                '${rhythmus ? ' Ohne erfasste Zahlung auch der Zahltag.' : ''}',
            hilfeZeilen: 3,
          ),
          CheckboxListTile(
            value: _jederzeit,
            onChanged: (wert) => setState(() => _jederzeit = wert ?? false),
            title: const Text('Nach der Mindestlaufzeit jederzeit kündbar'),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            dense: true,
          ),
        ]),
        ListenableBuilder(
          listenable: Listenable.merge(
            [_beginn, _laufzeitAb, _mindestlaufzeit, _verlaengerung, _kuendigungsfrist],
          ),
          builder: (context, _) => Text(
            _fristenVorschau(stichtag),
            style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
          ),
        ),
        const SizedBox(height: Mass.abstand20),
        // Mehrzeilig: Enter macht hier einen Zeilenumbruch, statt zu speichern.
        Formularzeile(felder: [
          TextFormField(
            controller: _notiz,
            minLines: 2,
            maxLines: 4,
            keyboardType: TextInputType.multiline,
            decoration: const InputDecoration(labelText: 'Notiz'),
          ),
        ]),
      ],
    );
  }
}
