import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/zaehler_repository.dart';
import '../design/tokens.dart';
import '../jahresplan/posten_bezahlt_dialog.dart' show postenfehlerInsBild;
import '../widgets/hinweisband.dart';
import '../widgets/status_chip.dart';
import 'nebenkosten_dialoge.dart' show nichtGespeichert;
import 'zaehler_anbieter.dart';

/// „Das ließ sich nicht löschen. (…)“
String nichtGeloescht(Object fehler) => 'Das ließ sich nicht löschen. (${fehlerKurz(fehler)})';

/// Was an einem Zähler hängt und sich in einem Dialog bearbeiten lässt.
enum Zaehlereintrag {
  ablesung('Diese Ablesung'),
  preisstand('Diesen Preisstand'),
  gutschrift('Diese Gutschrift'),
  lieferung('Diese Lieferung'),
  abrechnung('Diese Abrechnung');

  const Zaehlereintrag(this._diesen);
  final String _diesen;

  Future<bool> _gibtEs(AppDatenbank db, int id) async {
    final tabelle = switch (this) {
      ablesung => db.zaehlerstaende.actualTableName,
      preisstand => db.preisstaende.actualTableName,
      gutschrift => db.zaehlergutschriften.actualTableName,
      lieferung => db.lieferungen.actualTableName,
      abrechnung => db.zaehlerabrechnungen.actualTableName,
    };
    final zeilen = await db.customSelect(
      'SELECT id FROM $tabelle WHERE id = ?',
      variables: [Variable<int>(id)],
    ).get();
    return zeilen.isNotEmpty;
  }
}

/// Den Eintrag, den ein Dialog ändern soll, hat inzwischen jemand gelöscht.
class ZaehlereintragFehlt implements Exception {
  const ZaehlereintragFehlt(this.eintrag);

  final Zaehlereintrag eintrag;

  @override
  String toString() => '${eintrag._diesen} gibt es nicht mehr.';
}

/// Schreiben aus einem Zählerdialog: Scheitert es, bleibt der Dialog mit allen
/// Eingaben offen und nennt den Grund in einem roten Band über den Knöpfen.
mixin Dialogfehler<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  final _fehlerstelle = GlobalKey();
  String? _fehler;

  /// Ein Schreiben läuft; die Knöpfe sind gesperrt.
  bool schreibt = false;

  /// Führt [vorgang] aus und liefert, ob er gelang. [abgefangen] bekommt den
  /// Fehler zuerst; liefert es `true`, steht er schon an einem Feld.
  Future<bool> schreibe(
    Future<void> Function() vorgang, {
    String Function(Object fehler) text = nichtGespeichert,
    bool Function(Object fehler)? abgefangen,
  }) async {
    setState(() {
      schreibt = true;
      _fehler = null;
    });
    try {
      await vorgang();
      return true;
    } catch (fehler) {
      if (!mounted) return false;
      setState(() => schreibt = false);
      if (!(abgefangen?.call(fehler) ?? false)) zeigeFehler(text(fehler));
      return false;
    }
  }

  /// Wie [schreibe] für etwas, das zum Zähler [zaehlerId] gehört. Gibt es ihn
  /// oder die Zeile [id] von [eintrag] nicht mehr, wird nichts geschrieben:
  /// Sonst bliebe eine Zeile ohne Zähler zurück, oder die Änderung verschwände,
  /// ohne dass es jemand erführe.
  Future<bool> schreibeAm(
    int zaehlerId,
    Future<void> Function() vorgang, {
    Zaehlereintrag? eintrag,
    int? id,
    bool Function(Object fehler)? abgefangen,
  }) =>
      schreibe(
        () {
          final db = ref.read(datenbankProvider);
          return db.transaction(() async {
            final zaehler = await (db.select(db.zaehler)..where((z) => z.id.equals(zaehlerId)))
                .getSingleOrNull();
            if (zaehler == null) throw const ZaehlerFehlt();
            if (eintrag != null && id != null && !await eintrag._gibtEs(db, id)) {
              throw ZaehlereintragFehlt(eintrag);
            }
            await vorgang();
          });
        },
        abgefangen: abgefangen,
      );

  /// Der Zähler, wie er jetzt gespeichert ist: Geprüft wird beim Speichern gegen
  /// den Stand von eben, nicht gegen den beim Öffnen des Dialogs.
  ZaehlerMitStand frisch(ZaehlerMitStand z) => _jetzt(z.zeile.id) ?? z;

  /// Wie [frisch] für die Zeile allein.
  ZaehlerZeile frischeZeile(ZaehlerZeile z) => _jetzt(z.id)?.zeile ?? z;

  ZaehlerMitStand? _jetzt(int id) => ref
      .read(zaehleruebersichtProvider)
      .value
      ?.where((z) => z.zeile.id == id)
      .firstOrNull;

  void zeigeFehler(String text) {
    if (!mounted) return;
    setState(() => _fehler = text);
    postenfehlerInsBild(_fehlerstelle);
  }

  /// Nimmt das Band weg, bevor neu geprüft wird.
  void vergissFehler() {
    if (_fehler != null) setState(() => _fehler = null);
  }

  /// Das Band als letztes Kind des Dialogs, sonst nichts.
  List<Widget> get fehlerband => [
        if (_fehler case final fehler?) Dialogband(key: _fehlerstelle, text: fehler),
      ];
}

/// Ein Band zwischen den Feldern eines Dialogs.
class Dialogband extends StatelessWidget {
  const Dialogband({
    super.key,
    this.typ = StatusTyp.kritisch,
    required this.text,
    this.unten = Mass.abstand20,
  });

  final StatusTyp typ;
  final String text;

  /// Abstand zu dem, was folgt.
  final double unten;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: unten),
        child: Hinweisband(typ: typ, text: text),
      );
}
