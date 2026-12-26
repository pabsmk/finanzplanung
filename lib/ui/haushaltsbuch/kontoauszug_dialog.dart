import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/konten/konten.dart';
import '../../domain/kontoimport/einleseplan.dart';
import '../../domain/kontoimport/importformat.dart';
import '../../domain/kontoimport/kontoauszug.dart';
import '../../domain/kontoimport/kontoimport.dart';
import '../../domain/kontoimport/wiedererkennung.dart';
import '../design/tokens.dart';
import '../widgets/datentabelle.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/status_chip.dart';
import '../zahlungen/zahlungen_anbieter.dart' show festgehaltenProvider;
import 'konten_anbieter.dart';
import 'kontoimport_anbieter.dart';

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// So viele Buchungen zeigt die Vorschau.
const _vorschauzeilen = 3;

String _umsaetze(int n) => n == 1 ? '1 Umsatz' : '$n Umsätze';

/// „A“ und „B“ bzw. „A“, „B“ und „C“.
String _aufzaehlung(List<String> namen) {
  final zitiert = [for (final n in namen) '„$n“'];
  if (zitiert.length == 1) return zitiert.single;
  return '${zitiert.sublist(0, zitiert.length - 1).join(', ')} und ${zitiert.last}';
}

/// Das Band, wenn das gemerkte Format nicht zur Datei passt.
String _formatband(List<String> fehlendePflicht) {
  const neu = 'Die Zuordnung ist neu vorgeschlagen – prüfe sie an der Vorschau.';
  if (fehlendePflicht.isEmpty) {
    return 'Diese Datei hat andere Spalten als beim letzten Mal – mit der gemerkten Zuordnung '
        'wären weniger Umsätze lesbar. $neu';
  }
  final fehlt = fehlendePflicht.length == 1 ? 'fehlt' : 'fehlen';
  return 'Diese Datei hat andere Spalten als beim letzten Mal '
      '(${_aufzaehlung(fehlendePflicht)} $fehlt). $neu';
}

/// Ob eine Quelle einen frischen Wert hat – ein alter Wert beim Neuladen oder
/// neben einem Fehler zählt nicht.
bool _bereit(AsyncValue<Object?> quelle) =>
    quelle.hasValue && !quelle.isLoading && !quelle.hasError;

/// Was der Dialog beim Bestätigen zurückgibt: das Konto der Datei und wie
/// viele Umsätze in die Importliste gegangen sind.
typedef Einleseergebnis = ({int kontoId, int anzahl});

/// Dialog nach der Wahl einer CSV-Datei: zeigt, was erkannt wurde, lässt das
/// Konto wählen und die Spalten zuordnen und nimmt die neuen Umsätze in die
/// Importliste auf (Figma: „Dialog · Kontoauszug einlesen“).
class KontoauszugDialog extends ConsumerStatefulWidget {
  const KontoauszugDialog({super.key, required this.dateiname, required this.auszug});

  final String dateiname;
  final Kontoauszug auszug;

  @override
  ConsumerState<KontoauszugDialog> createState() => _KontoauszugDialogState();
}

class _KontoauszugDialogState extends ConsumerState<KontoauszugDialog> {
  final _formular = GlobalKey<FormState>();

  /// Das Konto der Datei; mit einem Konto dessen id.
  int? _kontoId;

  /// Das Konto, dessen Kennung zur IBAN in der Datei passt.
  int? _erkannt;

  /// Zahl der Formatwahlen; 0 heißt, die erste steht noch aus. Sie steckt in
  /// den Schlüsseln der Spaltenfelder, damit jedes Feld nach einer Wahl die
  /// neue Spalte zeigt – `initialValue` wirkt nur beim ersten Bau.
  int _wahlen = 0;

  late Spaltenzuordnung _zuordnung = widget.auszug.vorschlag;

  /// Soll und Haben, die in einer Spalte unsichtbar als Rückfall gelten und
  /// beim Wechsel nach zwei Spalten zurückkommen.
  ({int? soll, int? haben}) _rueckfall = (soll: null, haben: null);

  /// Ergebnis der letzten Formatwahl; Band und Satz dazu hängen an ihr, nicht
  /// an späteren Änderungen der Felder.
  Formatwahl? _wahl;

  /// „Vorzeichen umkehren“ seit der letzten Formatwahl von Hand geschaltet.
  bool _umkehrenAngefasst = false;

  /// Die früher entfernten Umsätze wieder aufnehmen.
  bool _wiederAufnehmen = false;

  bool _speichert = false;

  /// Wählt die Zuordnung für [kontoId] nach seinem gemerkten Format; eigene
  /// Änderungen an den Feldern gehen dabei verloren.
  void _formatwahl(int? kontoId, List<ImportlaufZeile> laeufe) {
    ImportlaufZeile? juengster;
    for (final l in laeufe) {
      if (l.kontoId == kontoId && (juengster == null || l.id > juengster.id)) juengster = l;
    }
    final wahl = formatWaehlen(widget.auszug, kontoId == null ? null : juengster?.importformat);
    final vorschlag = widget.auszug.vorschlag;
    _wahl = wahl;
    _zuordnung = wahl.zuordnung;
    _rueckfall = (
      soll: wahl.zuordnung.soll ?? vorschlag.soll,
      haben: wahl.zuordnung.haben ?? vorschlag.haben,
    );
    _umkehrenAngefasst = false;
    _wiederAufnehmen = false;
    _wahlen++;
  }

  /// Die erste Wahl, sobald Konten und Einlesevorgänge da sind: das einzige
  /// Konto oder das an der IBAN erkannte, dazu sein Format.
  void _ersteWahl(List<KontoZeile> konten, List<ImportlaufZeile> laeufe) {
    _erkannt = kontoAusDatei(widget.auszug, [
      for (final k in konten) (id: k.id, kennung: k.kennung),
    ]);
    _kontoId = konten.length == 1 ? konten.single.id : _erkannt;
    _formatwahl(_kontoId, laeufe);
  }

  void _kontoWaehlen(int kontoId) {
    if (kontoId == _kontoId) return;
    setState(() {
      _kontoId = kontoId;
      _formatwahl(kontoId, ref.read(importlaeufeProvider).value ?? const []);
    });
  }

  /// Ändert die Zuordnung; der Schalter zum Wiederaufnehmen steht danach aus,
  /// weil sich mit ihr die früher entfernten Umsätze ändern können.
  void _aendere(Spaltenzuordnung neu) => setState(() {
        _zuordnung = neu;
        _wiederAufnehmen = false;
      });

  /// Die Betragsspalte [i] in einer Spalte. Soll und Haben gelten als
  /// Rückfall, außer [i] ist selbst eine von ihnen.
  Spaltenzuordnung _betragsspalte(Spaltenzuordnung z, int i) {
    final (:soll, :haben) = _rueckfall;
    final eigene = i == soll || i == haben;
    return z.mit(betrag: i, soll: eigene ? -1 : soll ?? -1, haben: eigene ? -1 : haben ?? -1);
  }

  void _betragsart(bool zweiSpalten) {
    final z = _zuordnung;
    if (zweiSpalten == z.zweiSpalten) return;
    if (zweiSpalten) {
      final soll = z.soll ?? _rueckfall.soll;
      final haben = z.haben ?? _rueckfall.haben;
      _aendere(z.mit(
        zweiSpalten: true,
        soll: soll ?? -1,
        haben: haben ?? -1,
        betrag: haben ?? z.betrag,
      ));
    } else {
      final vorschlag = widget.auszug.vorschlag;
      final betrag = vorschlag.zweiSpalten ? z.betrag : vorschlag.betrag;
      _aendere(_betragsspalte(z.mit(zweiSpalten: false), betrag));
    }
  }

  void _umkehren(bool an) {
    _umkehrenAngefasst = true;
    _aendere(_zuordnung.mit(umkehren: an));
  }

  Future<void> _einlesen({
    required int kontoId,
    required ImportlaeufeCompanion Function(DateTime eingelesenAm) lauf,
    required List<Umsatz> zeilen,
    required List<int> wiederAufgenommen,
  }) async {
    setState(() => _speichert = true);
    try {
      await ref.read(kontoimportRepositoryProvider).dateiEinlesen(
            kontoId: kontoId,
            // Eingelesen ist die Datei am Stichtag des Drückens.
            lauf: lauf(ref.read(stichtagProvider)),
            zeilen: zeilen,
            wiederAufgenommen: wiederAufgenommen,
          );
    } catch (fehler, spur) {
      // Ohne eigene Meldung: Der Fehler geht an die Fehlerbehandlung der App,
      // der Dialog bleibt offen, und geschrieben ist nichts.
      FlutterError.reportError(FlutterErrorDetails(
        exception: fehler,
        stack: spur,
        library: 'Finanzplanung',
        context: ErrorDescription('beim Einlesen eines Kontoauszugs'),
      ));
      return;
    } finally {
      if (mounted) setState(() => _speichert = false);
    }
    // Die Ansicht meldet, wie viele Umsätze dazugekommen sind.
    if (mounted) {
      final Einleseergebnis ergebnis = (kontoId: kontoId, anzahl: zeilen.length);
      schliesseDialog(context, ergebnis);
    }
  }

  /// Auswahl einer Spalte der Datei; [leer] erlaubt „keine Spalte“ (Wert -1).
  Widget _spalte(
    String schluessel,
    String bezeichnung,
    int? wert,
    ValueChanged<int> onChanged, {
    bool leer = false,
    String? hilfe,
  }) {
    return DropdownButtonFormField<int>(
      key: ValueKey('$schluessel-$_kontoId-$_wahlen'),
      isExpanded: true,
      icon: _pfeil,
      initialValue: wert ?? -1,
      decoration: InputDecoration(labelText: bezeichnung, helperText: hilfe),
      items: [
        if (leer) const DropdownMenuItem(value: -1, child: Text('–')),
        for (final (i, name) in widget.auszug.spalten.indexed)
          DropdownMenuItem(
            value: i,
            child: Text(name.isEmpty ? 'Spalte ${i + 1}' : name, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (i) {
        if (i != null) onChanged(i);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final konten = ref.watch(kontenProvider);
    final laeufe = ref.watch(importlaeufeProvider);
    final uebersicht = ref.watch(kontoimportProvider);
    final verlauf = ref.watch(gueltigerVerlaufProvider);
    final staende = ref.watch(kontostaendeProvider);
    final festgehalten = ref.watch(festgehaltenProvider);
    final mehrereKonten = ref.watch(mehrereKontenProvider);

    // Spätere Werte der Ströme wählen nichts mehr; das tut nur ein
    // Kontowechsel.
    if (_wahlen == 0 && konten.hasValue && laeufe.hasValue) {
      _ersteWahl(konten.requireValue, laeufe.requireValue);
    }
    final gewaehlt = _wahlen > 0;
    final kontenListe = konten.value ?? const <KontoZeile>[];
    final keinKonto = konten.hasValue && kontenListe.isEmpty;
    KontoZeile? konto;
    for (final k in kontenListe) {
      if (k.id == _kontoId) konto = k;
    }
    final kontoId = konto?.id;

    final ergebnis = widget.auszug.umsaetze(_zuordnung);
    final lesbar = ergebnis.umsaetze;
    // Ein Anfangsstand zählt nur mit Betrag und Datum.
    final anfangAm = konto?.anfangsstand != null ? konto?.anfangsstandAm : null;
    final geschlossenAm = konto?.geschlossenAm;
    final fenster = umsatzfenster(lesbar, anfangAm: anfangAm, geschlossenAm: geschlossenAm);
    final d = fenster.imFenster;

    final quellen = _bereit(uebersicht) && _bereit(verlauf);
    final Wiedererkennung? wiedererkennung = kontoId == null || !quellen
        ? null
        : einzulesendeUmsaetze(
            umsaetze: d,
            offen: [
              for (final z in uebersicht.requireValue.zeilen)
                if (z.konto?.id == kontoId) z.pruefung.umsatz,
            ],
            verlauf: [
              for (final e in verlauf.requireValue)
                if (e.kontoId == kontoId) e,
            ]..sort((a, b) => a.id.compareTo(b.id)),
          );
    final zeilen = wiedererkennung == null
        ? const <Umsatz>[]
        : einzulesendeZeilen(d, wiedererkennung, wiederAufnehmen: _wiederAufnehmen);
    final entfernt = wiedererkennung?.frueherEntfernt ?? const <FrueherEntfernt>[];

    // Steht die Datei schon bei einem anderen Konto, ist sie vielleicht im
    // falschen: Dort wiedererkannt würde hier jeder Umsatz neu.
    ({int konto, int anzahl})? anderesKonto;
    if (kontoId != null && mehrereKonten && quellen) {
      final bekannt = <int, List<Umsatz>>{};
      for (final z in uebersicht.requireValue.zeilen) {
        final id = z.konto?.id;
        if (id != null) bekannt.putIfAbsent(id, () => []).add(z.pruefung.umsatz);
      }
      for (final e in verlauf.requireValue) {
        bekannt.putIfAbsent(e.kontoId, () => []).add(alsUmsatz(e));
      }
      anderesKonto = schonAufAnderemKonto(lesbar, bekannt, gewaehlt: kontoId);
    }
    String? nameVon(int? id) {
      for (final k in kontenListe) {
        if (k.id == id) return k.name;
      }
      return null;
    }

    final erkanntName = nameVon(_erkannt);
    final anderesName = nameVon(anderesKonto?.konto);

    final abgestimmtBis =
        kontoId != null && _bereit(staende) ? staende.requireValue[kontoId]?.abgestimmtBis : null;
    final archivjahre = <int, int>{};
    if (wiedererkennung != null) {
      for (final u in zeilen) {
        final jahr = u.buchungstag.year;
        if (festgehalten.jahre.contains(jahr)) archivjahre[jahr] = (archivjahre[jahr] ?? 0) + 1;
      }
    }
    final kreditkarte = konto?.art == kontoartKreditkarte;
    final hinweise = einlesehinweise(
      (
        uebersprungen: ergebnis.uebersprungen,
        vorgemerkt: ergebnis.vorgemerkt,
        vorAnfang: fenster.vorAnfang.length,
        summeVorAnfang: fenster.vorAnfang.fold(0.0, (summe, u) => summe + u.betrag),
        nachSchluss: fenster.nachSchluss.length,
        inListe: wiedererkennung?.inListe,
        frueher: wiedererkennung?.frueher,
        frueherEntfernt: entfernt.length,
        vorAbgleich: wiedererkennung == null || abgestimmtBis == null
            ? null
            : zeilen.where((u) => !nurDatum(u.buchungstag).isAfter(abgestimmtBis)).length,
        inArchivjahr: archivjahre,
      ),
      kontoGewaehlt: kontoId != null,
      keinKonto: keinKonto,
      anfangAm: anfangAm,
      geschlossenAm: geschlossenAm,
      abgestimmtBis: abgestimmtBis,
      kreditkarte: kreditkarte,
      wiederAufnehmen: _wiederAufnehmen,
      fehlendeWahl: _wahl?.stufe == Formatstufe.gemerkt ? _wahl!.fehlendeWahl : const [],
    );

    final (:abbuchungen, :eingaenge) = vorzeichenZahl(d);
    final warnung = vorzeichenwarnung(
      kreditkarte: kreditkarte,
      abbuchungen: abbuchungen,
      eingaenge: eingaenge,
      umkehren: _zuordnung.umkehren,
    );
    final umkehrenGemerkt = (_wahl?.umkehrenGemerkt ?? false) && !_umkehrenAngefasst;

    // Den Knopf sperren nur die Quellen für Konto, Format, offene Liste und
    // Verlauf; Kontostände und Archiv kosten höchstens ihren Satz.
    final bereit = kontoId != null && gewaehlt && _bereit(konten) && _bereit(laeufe) && quellen;
    final ohneSollHaben =
        _zuordnung.zweiSpalten && (_zuordnung.soll == null || _zuordnung.haben == null);

    final tage = [for (final u in lesbar) u.buchungstag]..sort();
    final ueberblick = lesbar.isEmpty
        ? 'Mit dieser Zuordnung ist keine Buchung lesbar.'
        : '${_umsaetze(lesbar.length)} vom ${datumText(tage.first)} bis '
            '${datumText(tage.last)}. Stimmt die Zuordnung der Spalten?';

    Dialogaktion? einlesen;
    if (bereit && zeilen.isNotEmpty && !ohneSollHaben && !_speichert) {
      final zuordnung = _zuordnung;
      final bankstand = widget.auszug.bankstand(zuordnung);
      ImportlaeufeCompanion lauf(DateTime eingelesenAm) => ImportlaeufeCompanion.insert(
        kontoId: kontoId,
        dateiname: Value(widget.dateiname),
        eingelesenAm: eingelesenAm,
        von: tage.first,
        bis: tage.last,
        gelesen: Value(lesbar.length),
        neu: Value(zeilen.length),
        bekannt: Value(d.length - zeilen.length),
        uebersprungen: Value(ergebnis.uebersprungen),
        vorgemerkt: Value(ergebnis.vorgemerkt),
        vorAnfang: Value(fenster.vorAnfang.length),
        nachSchluss: Value(fenster.nachSchluss.length),
        bankstand: Value(bankstand?.betrag),
        bankstandAm: Value(bankstand?.am),
        importformat: Value(Importformat.aus(zuordnung, widget.auszug).zuJson()),
      );
      final wiederAufgenommen = [
        if (_wiederAufnehmen)
          for (final f in entfernt) f.verlaufId,
      ];
      einlesen = () => _einlesen(
            kontoId: kontoId,
            lauf: lauf,
            zeilen: zeilen,
            wiederAufgenommen: wiederAufgenommen,
          );
    }

    final hinweistext = hinweise.isEmpty
        ? 'Zeilen ohne Datum oder Betrag werden übersprungen. Was schon in der Importliste '
            'steht, kommt nicht doppelt hinein.'
        : hinweise.join('\n');
    final kleinSekundaer = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final z = _zuordnung;

    return Dialograhmen(
      titel: 'Kontoauszug einlesen',
      formular: _formular,
      breite: 700,
      speichernText: bereit ? '${_umsaetze(zeilen.length)} einlesen' : 'Einlesen',
      onSpeichern: einlesen,
      // Einlesen schreibt alle Umsätze der Datei auf einmal in die Importliste.
      enterSpeichert: false,
      kinder: [
        Dialoghinweis('„${widget.dateiname}“: $ueberblick'),
        // Das Feld steht, sobald die Konten da sind; wählen lässt es sich erst
        // nach der ersten Wahl, weil ein Wechsel das gemerkte Format braucht.
        if (konten.hasValue && mehrereKonten) ...[
          DropdownButtonFormField<int>(
            key: ValueKey('konto-$kontoId'),
            isExpanded: true,
            icon: _pfeil,
            initialValue: kontoId,
            decoration: InputDecoration(
              labelText: 'Konto der Datei',
              helperText: kontoId != null && kontoId == _erkannt
                  ? 'erkannt an der IBAN in der Datei'
                  : kontoId != null && erkanntName != null
                      ? ibanGehoertZu(erkanntName)
                      : 'Pflichtfeld – an ihm hängen Spalten und Vorzeichen',
            ),
            items: [
              for (final k in kontenListe)
                DropdownMenuItem(
                  value: k.id,
                  child: Text(kontoAnzeige(k), overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: gewaehlt
                ? (id) {
                    if (id != null) _kontoWaehlen(id);
                  }
                : null,
          ),
          const SizedBox(height: Mass.abstand20),
          if (anderesKonto != null && anderesName != null) ...[
            Hinweisband(
              typ: StatusTyp.warnung,
              text: schonAufAnderemKontoSatz(anderesKonto.anzahl, anderesName),
            ),
            const SizedBox(height: Mass.abstand20),
          ],
        ],
        if (gewaehlt && _wahl?.stufe == Formatstufe.neuVorgeschlagen) ...[
          Hinweisband(typ: StatusTyp.warnung, text: _formatband(_wahl!.fehlendePflicht)),
          const SizedBox(height: Mass.abstand20),
        ],
        if (gewaehlt) ...[
          Formularzeile(felder: [
            _spalte('datum', 'Buchungstag', z.datum, (i) => _aendere(_zuordnung.mit(datum: i))),
            _spalte(
              'status',
              'Status',
              z.status,
              (i) => _aendere(_zuordnung.mit(status: i)),
              leer: true,
              hilfe: 'Zeilen mit „vorgemerkt“ werden übersprungen',
            ),
          ]),
          Formularzeile(felder: [
            _spalte(
              'empfaenger',
              'Empfänger',
              z.empfaenger,
              (i) => _aendere(_zuordnung.mit(empfaenger: i)),
              leer: true,
              hilfe: 'Name des Gegenübers',
            ),
            _spalte(
              'zweck',
              'Verwendungszweck',
              z.zweck,
              (i) => _aendere(_zuordnung.mit(zweck: i)),
              leer: true,
              hilfe: 'zusammen der Text der Buchung',
            ),
          ]),
          Row(
            children: [
              Text(
                'Betrag',
                style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
              ),
              const SizedBox(width: Mass.abstand16),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('in einer Spalte')),
                  ButtonSegment(value: true, label: Text('in zwei Spalten')),
                ],
                selected: {z.zweiSpalten},
                showSelectedIcon: true,
                onSelectionChanged: (auswahl) => _betragsart(auswahl.single),
              ),
            ],
          ),
          const SizedBox(height: Mass.abstand16),
          if (z.zweiSpalten)
            Formularzeile(felder: [
              _spalte(
                'soll',
                'Abbuchung (Soll)',
                z.soll,
                (i) => _aendere(_zuordnung.mit(soll: i)),
                leer: true,
              ),
              _spalte(
                'haben',
                'Gutschrift (Haben)',
                z.haben,
                (i) => _aendere(_zuordnung.mit(haben: i, betrag: i < 0 ? null : i)),
                leer: true,
              ),
            ])
          else
            Formularzeile(felder: [
              _spalte(
                'betrag',
                'Betrag',
                z.betrag,
                (i) => _aendere(_betragsspalte(_zuordnung, i)),
              ),
              const SizedBox(),
            ]),
          CheckboxListTile(
            value: z.umkehren,
            onChanged: (an) => _umkehren(an ?? false),
            title: const Text('Vorzeichen umkehren'),
            subtitle: Text(vorzeichenzeile(abbuchungen, eingaenge), style: kleinSekundaer),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            dense: true,
          ),
          if (warnung != null)
            Text(warnung, style: text.bodyMedium?.copyWith(color: AppFarben.statusWarnung)),
          if (umkehrenGemerkt)
            Text(
              'Vorzeichen werden umgekehrt (gemerkt).',
              style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
            ),
          const SizedBox(height: Mass.abstand16),
        ],
        if (lesbar.isNotEmpty)
          Datentabelle(
            rollend: false,
            zeilenhoehe: 44,
            mindestbreite: 480,
            spalten: const [
              Tabellenspalte('Buchungstag', breite: 92),
              Tabellenspalte('Verwendungszweck / Empfänger'),
              Tabellenspalte('Betrag', breite: 110, rechts: true),
            ],
            zeilen: lesbar.length < _vorschauzeilen ? lesbar.length : _vorschauzeilen,
            zellen: (context, i) {
              final u = lesbar[i];
              return [
                Text(
                  datumText(u.buchungstag),
                  style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                ),
                Text(
                  u.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer),
                ),
                Text(
                  euroMitVorzeichen(u.betrag),
                  style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
                ),
              ];
            },
          ),
        const SizedBox(height: Mass.abstand20),
        if (entfernt.isEmpty)
          Dialoghinweis(hinweistext, key: const ValueKey('einlesehinweise'))
        else ...[
          // Der Schalter gehört zu den Sätzen und steht direkt darunter; der
          // Abstand zu den Knöpfen kommt erst nach ihm.
          Text(
            hinweistext,
            key: const ValueKey('einlesehinweise'),
            style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
          ),
          CheckboxListTile(
            value: _wiederAufnehmen,
            onChanged: (an) => setState(() => _wiederAufnehmen = an ?? false),
            title: Text(
              entfernt.length == 1
                  ? 'Einen früher entfernten Umsatz wieder aufnehmen'
                  : '${ganzzahlText(entfernt.length)} früher entfernte Umsätze wieder aufnehmen',
            ),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            dense: true,
          ),
          const SizedBox(height: Mass.abstand20),
        ],
      ],
    );
  }
}
