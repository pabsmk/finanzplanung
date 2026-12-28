import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/zaehler_repository.dart';
import '../../domain/zaehler/medien.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularpruefung.dart';
import '../widgets/formularzeile.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import 'dialogfehler.dart';
import 'wohnungen_anbieter.dart';
import 'zaehler_anbieter.dart';
import 'zaehler_hilfen.dart';

/// Hinweis zu einem Zeitraum von mehr als einem Jahr bei Strom und Gas.
const langerZeitraumText = 'Der Zeitraum ist länger als ein Jahr. Stimmen die beiden Tage?';

/// Ob [von] bis [bis] bei Strom oder Gas mehr als ein Jahr umfasst.
bool istLangerZeitraum(String medium, DateTime von, DateTime bis) =>
    istStromOderGas(medium) && bis.isAfter(plusTage(edate(von, 12), -1));

/// Dialog, der einen Zähler oder Vorrat abschließt: letzter Tag, letzter Stand
/// und auf Wunsch die Schlussabrechnung, noch ohne Beträge (Figma: „Dialog ·
/// Zähler abschließen“).
class ZaehlerAbschlussDialog extends ConsumerStatefulWidget {
  const ZaehlerAbschlussDialog({super.key, required this.zaehler});

  final ZaehlerMitStand zaehler;

  @override
  ConsumerState<ZaehlerAbschlussDialog> createState() => _ZaehlerAbschlussDialogState();
}

class _ZaehlerAbschlussDialogState extends ConsumerState<ZaehlerAbschlussDialog>
    with Dialogfehler {
  final _formular = GlobalKey<FormState>();
  late final _tag = DatumController(
    art: Datumsart.vergangen,
    text: datumText(ref.read(stichtagProvider)),
  );
  final _stand = Wertcontroller();
  late final _name = TextEditingController(text: _nameZu(ref.read(stichtagProvider)));

  /// Der zuletzt vorgeschlagene Name: Solange er dasteht, folgt er dem Tag.
  late String _vorschlag = _name.text;
  bool _schlussGewuenscht = true;

  /// Tag und Grund, aus dem er nicht geht.
  (DateTime, String)? _tagUngueltig;

  /// Vergebener Name und sein Fehlertext.
  (String, String)? _vergeben;

  ZaehlerMitStand get _z => widget.zaehler;

  @override
  void initState() {
    super.initState();
    _stand.wert = _ablesungAm(ref.read(stichtagProvider))?.zeile.stand;
    _tag.addListener(_tagGeaendert);
  }

  @override
  void dispose() {
    for (final c in [_tag, _stand, _name]) {
      c.dispose();
    }
    super.dispose();
  }

  String _nameZu(DateTime tag) => '${_z.zeile.name} (bis ${datumText(tag)})';

  AblesungMitVerbrauch? _ablesungAm(DateTime tag) =>
      frisch(_z).ablesungen.where((a) => a.zeile.datum == tag).firstOrNull;

  /// Name und Stand folgen dem Tag, bis der Nutzer sie selbst einträgt.
  void _tagGeaendert() {
    final tag = _tag.datum(ref);
    if (tag == null) return;
    if (_name.text == _vorschlag) {
      _vorschlag = _nameZu(tag);
      _name.text = _vorschlag;
    }
    _standFolgt();
  }

  /// Ein Stand, den niemand angefasst hat, ist der gespeicherte dieses Tages:
  /// Sonst schriebe das Abschließen einen überholten Stand zurück.
  void _standFolgt() {
    final tag = _tag.datum(ref);
    if (tag == null || !_stand.unveraendert) return;
    final stand = _ablesungAm(tag)?.zeile.stand;
    if (stand != _stand.wert) _stand.wert = stand;
  }

  /// Was statt des Hakens dasteht, wenn es zum Zähler [zeile] keine
  /// Schlussabrechnung geben kann.
  String? _ohneSchluss(ZaehlerZeile zeile, DateTime? tag) {
    final beginn = zeile.abrechnungsbeginn;
    if (beginn == null || zeile.standBeiBeginn == null) {
      return 'Für eine Schlussabrechnung fehlen Abrechnungsbeginn oder Stand bei Beginn.';
    }
    return tag == plusTage(beginn, -1) ? 'Bis zu diesem Tag ist schon abgerechnet.' : null;
  }

  /// Ob eine Schlussabrechnung entsteht. Sie braucht wie jede Abrechnung die
  /// Wohnung, deren Anteil sie festhält. Den Beginn nennt der Zähler von jetzt:
  /// Seit dem Öffnen kann eine Abrechnung dazugekommen sein.
  bool _mitSchluss(DateTime? tag, Wohnungswahl? wahl) =>
      !_z.zeile.istVorrat &&
      _schlussGewuenscht &&
      (wahl == null || wahl.kannZuordnen) &&
      _ohneSchluss(frischeZeile(_z.zeile), tag) == null;

  Future<void> _abschliessen() async {
    _tagUngueltig = null;
    _vergeben = null;
    vergissFehler();
    if (!formularGueltig(_formular)) return;
    final wahl = ref.read(wohnungswahlProvider).value;
    if (wahl == null) return;
    final z = frisch(_z);
    final tag = _tag.datum(ref)!;
    final stand = _stand.wert;
    final mitSchluss = _mitSchluss(tag, wahl);
    final name = _name.text.trim();
    final vorhanden = z.ablesungen.where((a) => a.zeile.datum == tag).firstOrNull?.zeile;
    // Ein schon gespeicherter Stand ist schon bestätigt.
    if (stand != null && stand != vorhanden?.stand) {
      final pruefung = z.vergleichOhne(vorhanden?.id).pruefe(
        (datum: tag, stand: stand, neuerStand: vorhanden?.neuerStand),
        stichtag: ref.read(stichtagProvider),
      );
      final gruende = ablesehinweisTexte(pruefung, z.zeile);
      if (gruende.isNotEmpty) {
        final ja = await rueckfrage(
          context,
          titel: 'Trotzdem abschließen?',
          text: gruende.join('\n\n'),
          bestaetigen: 'Trotzdem abschließen',
        );
        if (!ja || !mounted) return;
      }
    }
    final melder = ScaffoldMessenger.of(context);
    final gelungen = await schreibeAm(
      z.zeile.id,
      () async {
        // Auch während der Rückfrage kann bis zu diesem Tag abgerechnet worden
        // sein; dann gibt es nichts mehr festzuhalten.
        final db = ref.read(datenbankProvider);
        final zeile =
            await (db.select(db.zaehler)..where((r) => r.id.equals(z.zeile.id))).getSingle();
        final wohnung = wahl.alle.where((w) => w.id == zeile.objektId).firstOrNull;
        await ref.read(zaehlerRepositoryProvider).schliesseZaehlerAb(
              id: zeile.id,
              am: tag,
              name: name,
              stand: stand,
              schlussabrechnung: mitSchluss && _ohneSchluss(zeile, tag) == null
                  ? (quote: zeile.mitQuote == true ? wohnung?.wirksameQuote : null)
                  : null,
            );
      },
      abgefangen: (fehler) {
        switch (fehler) {
          case ZaehlerAbschlussUngueltig(:final grund):
            _tagUngueltig = (tag, grund);
          case ZaehlernameVergeben(:final zaehlerId):
            final alle = ref.read(zaehleruebersichtProvider).value ?? const <ZaehlerMitStand>[];
            _vergeben = (
              name,
              nameVergebenText(
                name,
                traeger: alle.where((a) => a.zeile.id == zaehlerId).firstOrNull?.zeile,
                vergebene: const [],
                wahl: wahl,
                wohnungId: z.zeile.objektId,
                mitVorschlag: false,
              ),
            );
          default:
            return false;
        }
        formularGueltig(_formular);
        return true;
      },
    );
    if (!gelungen || !mounted) return;
    schliesseDialog(context);
    melder
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('„${z.zeile.name}“ ist abgeschlossen.')));
  }

  String? _tagPruefen(DateTime tag) {
    if (tag.isAfter(ref.read(stichtagProvider))) return 'Höchstens heute';
    return _tagUngueltig?.$1 == tag ? _tagUngueltig!.$2 : null;
  }

  // ---- Aufbau ----

  Widget _tagUndStand(DateTime stichtag, Wohnungswahl? wahl) {
    final istVorrat = _z.zeile.istVorrat;
    final datum = _tag.datum(ref);
    final tag = DatumFeld(
      controller: _tag,
      bezeichnung: 'Letzter Tag',
      kalenderStart: stichtag,
      pflicht: true,
      pruefen: _tagPruefen,
    );
    final vorige = datum == null
        ? null
        : frisch(_z).vergleichOhne(_ablesungAm(datum)?.zeile.id).vor(datum);
    final stand = Zahlenfeld(
      controller: _stand,
      bezeichnung: istVorrat ? 'Restbestand' : 'Stand an diesem Tag',
      einheit: _z.zeile.einheit,
      info: istVorrat ? null : standhinweisText,
      hilfe: davorText(vorige, _z.zeile),
      pruefen: (t) => zahlPruefen(t, pflicht: _mitSchluss(_tag.datum(ref), wahl)),
    );
    return Formularzeile(felder: istVorrat ? [tag, stand] : mitInfoRechts(tag, stand));
  }

  List<Widget> _schlussabrechnung(Wohnungswahl? wahl) {
    final text = Theme.of(context).textTheme;
    final tag = _tag.datum(ref);
    final zeile = frischeZeile(_z.zeile);
    if (_ohneSchluss(zeile, tag) case final grund?) return [Dialoghinweis(grund)];
    final beginn = zeile.abrechnungsbeginn!;
    final gesperrt = wahl != null && !wahl.kannZuordnen;
    return [
      CheckboxListTile(
        value: _mitSchluss(tag, wahl),
        onChanged: gesperrt ? null : (v) => setState(() => _schlussGewuenscht = v ?? false),
        title: const Text('Schlussabrechnung festhalten'),
        subtitle: Text(
          'Vom ${datumText(beginn)} bis zum letzten Tag. Die Beträge trägst du nach, sobald die '
          'Rechnung da ist.',
          style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
        ),
        controlAffinity: ListTileControlAffinity.leading,
        contentPadding: EdgeInsets.zero,
        dense: true,
      ),
      const SizedBox(height: Mass.abstand20),
      if (tag != null &&
          _mitSchluss(tag, wahl) &&
          istLangerZeitraum(_z.zeile.medium, beginn, tag))
        const Dialogband(typ: StatusTyp.warnung, text: langerZeitraumText),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final istVorrat = _z.zeile.istVorrat;
    final stichtag = ref.watch(stichtagProvider);
    final wahl = ref.watch(wohnungswahlProvider).value;
    // Kommt bei offenem Dialog eine Ablesung oder Abrechnung dazu, folgen Stand,
    // Haken und Zeitraum.
    ref
      ..watch(zaehleruebersichtProvider)
      ..listen(zaehleruebersichtProvider, (_, _) => _standFolgt());
    return Dialograhmen(
      titel: istVorrat ? 'Vorrat abschließen' : 'Zähler abschließen',
      formular: _formular,
      speichernText: 'Abschließen',
      onSpeichern: schreibt || wahl == null ? null : _abschliessen,
      kinder: [
        // Das Infozeichen am Stand ragt über seinen Rahmen.
        Padding(
          padding: EdgeInsets.only(
            bottom: istVorrat ? Mass.abstand20 : Mass.abstand20 - DatumFeld.infoUeberstand,
          ),
          child: Text(
            istVorrat
                ? 'Der Vorrat zählt danach nicht mehr mit. Lieferungen und Ablesungen bleiben '
                    'stehen.'
                : 'Wurde nur das Gerät getauscht, trag eine Ablesung mit „getauscht“ ein. Bei '
                    'einem neuen Anbieter genügt ein neuer Preisstand.',
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: AppFarben.textSekundaer),
          ),
        ),
        ListenableBuilder(
          listenable: _tag,
          builder: (context, _) => _tagUndStand(stichtag, wahl),
        ),
        Formularzeile(felder: [
          Builder(
            builder: (context) => TextFormField(
              controller: _name,
              // Ein langer Name bleibt samt Datum lesbar; einen Umbruch enthält er nicht.
              minLines: 1,
              maxLines: 2,
              keyboardType: TextInputType.text,
              textInputAction: TextInputAction.done,
              inputFormatters: [FilteringTextInputFormatter.singleLineFormatter],
              onFieldSubmitted: (_) => Dialograhmen.speichernAusloesen(context),
              decoration: const InputDecoration(labelText: 'Name danach', errorMaxLines: 3),
              validator: (t) {
                final name = (t ?? '').trim();
                if (name.isEmpty) return 'Pflichtfeld';
                return _vergeben?.$1 == name ? _vergeben!.$2 : null;
              },
            ),
          ),
        ]),
        if (!istVorrat) ...[
          ListenableBuilder(
            listenable: _tag,
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _schlussabrechnung(wahl),
            ),
          ),
          const Dialogfusstext(
            'Danach gibt es keine Hochrechnung und keine Termine mehr. Alles Erfasste bleibt '
            'lesbar.',
          ),
        ],
        ...fehlerband,
      ],
    );
  }
}
