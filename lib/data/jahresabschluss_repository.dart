import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';

import '../core/excel/datum.dart';
import '../domain/jahresabschluss/abschlusswerte.dart';
import '../domain/jahresabschluss/archivquelle.dart';
import '../domain/konten/kontostand.dart' show centVon;
import '../domain/steuer/steuerbelege.dart' show Belegperson;
import '../domain/vermoegen/jahresendstand.dart';
import 'db/datenbank.dart';
import 'steuerarchiv.dart';

export 'steuerarchiv.dart' show Steuererwartung;

/// Für das Jahr gibt es in der Mehrjahresübersicht schon eine Zeile.
class JahrVergeben implements Exception {
  const JahrVergeben(this.jahr);

  final int jahr;

  @override
  String toString() => 'Das Jahr $jahr steht schon in der Mehrjahresübersicht.';
}

/// Was ein Jahresabschluss bewirkt hat.
class Abschlussergebnis {
  const Abschlussergebnis({required this.jahr, required this.neuesPlanjahr, this.archivdatei});

  /// Das abgeschlossene Jahr.
  final int jahr;
  final int neuesPlanjahr;

  /// Pfad der Archivkopie; `null`, wenn die Datenbank nicht in einer Datei
  /// liegt (Tests).
  final String? archivdatei;
}

/// Was der Merkwert eines Abschlusses von den Steuerbescheiden weiß: ihre Summe,
/// ob für jede erwartete Erklärung „keine Erklärung“ galt, ob keine mehr fehlte,
/// wie viele erwartet waren und ob das feststand. Ohne Summe gab es keinen
/// Bescheid, aber mindestens eine Erklärung mit „keine Erklärung“. Ein älterer
/// Merkwert sagt nichts zur Vollständigkeit und gilt als unvollständig; was er
/// von [erwartet] und [sicher] nicht nennt, ist `null` und wird nicht verglichen.
typedef Bescheidmerkwert = ({
  double? summe,
  bool alleOhneErklaerung,
  bool vollstaendig,
  int? erwartet,
  bool? sicher,
});

/// Der Stand vor dem letzten Jahresabschluss (Einstellung `abschluss_vorher`).
class Abschlussvorher {
  const Abschlussvorher({
    required this.jahr,
    required this.planjahr,
    required this.anfangssaldo,
    required this.steuerjahr,
    required this.checklisteJahr,
    required this.abgeschlossenAm,
    this.zeileBisher,
    this.steuerBescheide,
  });

  /// Das abgeschlossene Jahr.
  final int jahr;

  /// Die Einstellungen `planjahr`, `anfangssaldo`, `steuerjahr` und
  /// `checkliste_jahr` vor dem Abschluss, wie sie dort standen.
  final String planjahr, anfangssaldo, steuerjahr, checklisteJahr;

  /// Derselbe Tag wie `abgeschlossenAm` in der Zeile des Jahres – so lässt
  /// sich erkennen, ob die Zeile noch die vom Abschluss ist.
  final DateTime abgeschlossenAm;

  /// Die Zeile des Jahres vor dem Abschluss, falls es sie schon gab
  /// (nachgetragen); `null`: Der Abschluss hat sie angelegt.
  final JahrZeile? zeileBisher;

  /// Die Steuerbescheide beim Abschluss. Daran erkennt die Rücknahme, ob das
  /// Steuerergebnis in [zeileBisher] aus ihnen stammte und ob sie sich seither
  /// geändert haben; `null`, wenn es weder Bescheid noch „keine Erklärung“ gab
  /// oder der Abschluss das noch nicht festhielt.
  final Bescheidmerkwert? steuerBescheide;

  static const _version = 1;

  // Daten als Text: Als Zahl kämen sie in Ortszeit zurück.
  static const _serializer = ValueSerializer.defaults(serializeDateTimeValuesAsString: true);

  /// Der Merkwert als JSON, wie er in der Einstellung steht.
  String alsJson() => jsonEncode({
        'version': _version,
        'jahr': jahr,
        'planjahr': planjahr,
        'anfangssaldo': anfangssaldo,
        'steuerjahr': steuerjahr,
        'checklisteJahr': checklisteJahr,
        'abgeschlossenAm': const DatumConverter().toSql(abgeschlossenAm),
        'zeileBisher': zeileBisher?.toJson(serializer: _serializer),
        if (steuerBescheide case final bescheide?)
          'steuerBescheide': {
            'summe': bescheide.summe,
            'alleOhneErklaerung': bescheide.alleOhneErklaerung,
            'vollstaendig': bescheide.vollstaendig,
            'erwartet': bescheide.erwartet,
            'sicher': bescheide.sicher,
          },
      });

  /// Liest, was [alsJson] geschrieben hat; `null` für leer, unlesbar oder
  /// eine unbekannte Version – dann gibt es nichts zurückzunehmen.
  static Abschlussvorher? ausJson(String text) {
    if (text.trim().isEmpty) return null;
    try {
      final json = jsonDecode(text);
      if (json is! Map<String, dynamic> || json['version'] != _version) return null;
      final zeile = json['zeileBisher'];
      final bescheide = json['steuerBescheide'] as Map<String, dynamic>?;
      final tag = json['abgeschlossenAm'] as String;
      final vorher = Abschlussvorher(
        jahr: json['jahr'] as int,
        planjahr: json['planjahr'] as String,
        anfangssaldo: json['anfangssaldo'] as String,
        steuerjahr: json['steuerjahr'] as String,
        checklisteJahr: json['checklisteJahr'] as String,
        abgeschlossenAm: const DatumConverter().fromSql(tag),
        zeileBisher: zeile == null ? null : _zeileAus(zeile as Map<String, dynamic>),
        steuerBescheide: bescheide == null
            ? null
            : (
                summe: (bescheide['summe'] as num?)?.toDouble(),
                alleOhneErklaerung: bescheide['alleOhneErklaerung'] as bool,
                vollstaendig: bescheide['vollstaendig'] as bool? ?? false,
                erwartet: bescheide['erwartet'] as int?,
                sicher: bescheide['sicher'] as bool?,
              ),
      );
      // Ein Tag, den es nicht gibt, käme verschoben zurück; eine Zeile eines
      // anderen Jahres überschriebe beim Zurücknehmen ein fremdes Jahr.
      if (const DatumConverter().toSql(vorher.abgeschlossenAm) != tag) return null;
      if (vorher.zeileBisher != null && vorher.zeileBisher!.jahr != vorher.jahr) return null;
      return vorher;
    } catch (_) {
      return null;
    }
  }

  static JahrZeile _zeileAus(Map<String, dynamic> json) {
    final zeile = JahrZeile.fromJson(json, serializer: _serializer);
    DateTime? tag(DateTime? d) => d == null ? null : nurDatum(d.toUtc());
    return zeile.copyWith(
      standZum: Value(tag(zeile.standZum)),
      abgeschlossenAm: Value(tag(zeile.abgeschlossenAm)),
    );
  }
}

/// Es gibt keinen Abschluss, der sich zurücknehmen ließe – nichts gemerkt,
/// oder Planjahr bzw. Mehrjahresübersicht passen nicht mehr dazu.
class KeineRuecknahme implements Exception {
  const KeineRuecknahme();

  @override
  String toString() => 'Der Abschluss lässt sich nicht mehr zurücknehmen.';
}

/// Der Abschluss ist gescheitert – beim Schreiben der Zeile, beim Wechsel des
/// Planjahrs, oder er ließ sich nach einem Fehler nicht zurückstellen. [fehler]
/// ist der ursprüngliche Fehler.
class AbschlussGescheitert implements Exception {
  const AbschlussGescheitert(this.fehler, {required this.zurueckgestellt});

  final Object fehler;

  /// In der Datenbank steht alles wie vor dem Abschluss – zurückgestellt oder
  /// gar nicht erst geschrieben. Sonst sind Zeile und Merkwert geschrieben, und
  /// das Planjahr ist noch das abgeschlossene Jahr.
  final bool zurueckgestellt;

  @override
  String toString() => '$fehler';
}

/// Archivierte Jahre, Checkliste und der Jahreswechsel.
class JahresabschlussRepository {
  /// [archivkopie] ersetzt in Tests das Anlegen der Archivdatei.
  JahresabschlussRepository(this._db, {Future<String?> Function(int jahr)? archivkopie})
      : _archivkopieErsatz = archivkopie;

  final AppDatenbank _db;
  final Future<String?> Function(int jahr)? _archivkopieErsatz;

  /// Die archivierten Jahre, ältestes zuerst.
  Stream<List<JahrZeile>> beobachteJahre() =>
      (_db.select(_db.jahre)..orderBy([(j) => OrderingTerm(expression: j.jahr)])).watch();

  /// Legt ein Jahr an oder ändert es. [bisherigesJahr] ist das Jahr der Zeile
  /// vor der Änderung; fehlt es, entsteht eine neue Zeile. Steht das Jahr
  /// schon in einer anderen Zeile, gibt es [JahrVergeben].
  ///
  /// Geändert wird nur, was in [daten] steht; alle übrigen Spalten bleiben –
  /// auch wenn die Zeile ein anderes Jahr bekommt. Nur die Quelle des
  /// Kontostands laut Auszug wird leer, wenn sich der Kontostand um
  /// mindestens einen Cent ändert oder die Zeile ein anderes Jahr bekommt:
  /// Dann ist er nicht mehr die Summe der Konten zum 31.12. dieses Jahres.
  /// Nennt [daten] die Quelle selbst, gilt diese.
  ///
  /// Eine neue Zeile und eine, die ein anderes Jahr bekommt, übernimmt die
  /// Steuerbescheide ihres Jahres, sobald alle nach [steuerErwartung] erwarteten
  /// da sind. Wer ein Jahr nur bearbeitet, ändert an den Bescheiden nichts;
  /// dann bleibt das Steuerergebnis, wie [daten] es nennt – auch eines, das
  /// bewusst von den Bescheiden abweicht. Bekommt die Zeile ein anderes Jahr,
  /// kommt ein Ergebnis aus den Erklärungen des bisherigen nicht mit: Im neuen
  /// Jahr sähe es aus wie von Hand eingetragen.
  Future<void> speichereJahr(
    JahreCompanion daten, {
    int? bisherigesJahr,
    required Steuererwartung steuerErwartung,
  }) =>
      _db.transaction(() async {
        final jahr = daten.jahr.value;
        Future<void> uebernimmBescheide() async => fuehreSteuerNach(
              _db,
              jahr,
              vorher: Bescheidstand.leer,
              nachher: await liesBescheidstand(_db, jahr, erwartung: steuerErwartung),
              wahl: Archivwahl.ersetzen,
            );
        if (jahr != bisherigesJahr && await _zeile(jahr) != null) throw JahrVergeben(jahr);
        if (bisherigesJahr != null) {
          final bisher = await _zeile(bisherigesJahr);
          final werte = bisher != null &&
                  !daten.kontostandQuelle.present &&
                  (jahr != bisherigesJahr || _kontostandGeaendert(bisher, daten))
              ? daten.copyWith(kontostandQuelle: const Value(null))
              : daten;
          if (jahr != bisherigesJahr) {
            await (_db.update(_db.jahre)..where((j) => j.jahr.equals(bisherigesJahr)))
                .write(JahreCompanion(jahr: Value(jahr)));
          }
          final geaendert =
              await (_db.update(_db.jahre)..where((j) => j.jahr.equals(jahr))).write(werte);
          if (geaendert > 0) {
            if (jahr != bisherigesJahr) {
              await _loeseVonErklaerungen(jahr, bisherigesJahr: bisherigesJahr);
              await uebernimmBescheide();
            }
            return;
          }
        }
        // Neu – oder die Zeile ist inzwischen verschwunden: dann wie bisher neu anlegen.
        await _db.into(_db.jahre).insert(daten);
        await uebernimmBescheide();
      });

  /// Stellt ein Steuerergebnis zurück, das zu den Erklärungen von
  /// [bisherigesJahr] gehört, nachdem dessen Zeile zu [jahr] geworden ist. Dafür
  /// genügt, wer dort einen Stand hat; ob noch jemand fehlt, ist gleich.
  Future<void> _loeseVonErklaerungen(int jahr, {required int bisherigesJahr}) async {
    const jeder = Steuererwartung(
      personen: [],
      sicher: false,
      personenDerForm: Belegperson.values,
    );
    await fuehreSteuerNach(
      _db,
      jahr,
      vorher: await liesBescheidstand(_db, bisherigesJahr, erwartung: jeder),
      nachher: bescheidstand(const [], erwartung: jeder),
    );
  }

  Future<JahrZeile?> _zeile(int jahr) =>
      (_db.select(_db.jahre)..where((j) => j.jahr.equals(jahr))).getSingleOrNull();

  /// Ob [daten] den Kontostand laut Auszug von [bisher] um mindestens einen
  /// Cent ändert – auch von leer auf einen Wert und zurück.
  static bool _kontostandGeaendert(JahrZeile bisher, JahreCompanion daten) {
    if (!daten.kontostandIst.present) return false;
    int? cent(double? euro) => euro == null ? null : centVon(euro);
    return cent(daten.kontostandIst.value) != cent(bisher.kontostandIst);
  }

  Future<void> loescheJahr(int jahr) =>
      (_db.delete(_db.jahre)..where((j) => j.jahr.equals(jahr))).go();

  /// Trägt das endgültige Ergebnis der Nebenkosten des archivierten Jahres
  /// [jahr] ein: [betrag] laut Abrechnung, `null`, wenn es keine gibt. Danach
  /// ist es nicht mehr vorläufig; die Schätzung vom Abschluss bleibt zum
  /// Vergleich. Steht das Jahr nicht in der Mehrjahresübersicht, gibt es einen
  /// [StateError].
  Future<void> nebenkostenErgebnisEintragen({required int jahr, double? betrag}) async {
    final geaendert = await (_db.update(_db.jahre)..where((j) => j.jahr.equals(jahr))).write(
      JahreCompanion(
        nebenkostenErgebnis: Value(betrag),
        nebenkostenVorlaeufig: const Value(false),
      ),
    );
    if (geaendert == 0) {
      throw StateError('Das Jahr $jahr steht nicht in der Mehrjahresübersicht.');
    }
  }

  /// Schlüssel der abgehakten Aufgaben.
  Stream<Set<String>> beobachteErledigt() => _db
      .select(_db.erledigteAufgaben)
      .watch()
      .map((zeilen) => {for (final z in zeilen) z.schluessel});

  Future<void> setzeErledigt(String schluessel, bool erledigt) => erledigt
      ? _db.into(_db.erledigteAufgaben).insert(
            ErledigteAufgabenCompanion.insert(schluessel: schluessel),
            mode: InsertMode.insertOrIgnore,
          )
      : (_db.delete(_db.erledigteAufgaben)..where((a) => a.schluessel.equals(schluessel))).go();

  /// Entfernt alle Haken; die Liste gehört danach wieder zum Planjahr.
  Future<void> checklisteZuruecksetzen() => _db.transaction(() async {
        await _db.delete(_db.erledigteAufgaben).go();
        await _db.setzeEinstellung(Einstellung.checklisteJahr, '');
      });

  /// Schließt das Jahr aus [werte] ab: Die Jahreswerte gehen in die
  /// Mehrjahresübersicht, eine Kopie der Datenbank wird neben ihr abgelegt,
  /// das Planjahr rückt eins weiter und startet mit [anfangssaldo]. Es werden
  /// keine Daten gelöscht.
  ///
  /// Die Zeile des Jahres wird ganz ersetzt: Was [werte] nicht nennt, steht
  /// danach leer. Ihr Anfangssaldo ist der des Jahres aus den Einstellungen.
  /// Der Stand davor wird gemerkt, damit sich der Abschluss zurücknehmen
  /// lässt (siehe [abschlussZuruecknehmen]) – schon vor der Archivkopie,
  /// damit sie Zeile und Merkwert zusammen enthält.
  ///
  /// Sind alle nach [steuerErwartung] erwarteten Steuerbescheide da, gilt ihre
  /// Summe statt des Steuerergebnisses aus [werte] – auch schon in der Kopie.
  ///
  /// Scheitert schon das Schreiben der Zeile, bleibt alles, wie es war
  /// ([AbschlussGescheitert]). Schlägt die Archivkopie fehl, bleibt alles, wie
  /// es war. Scheitert der Wechsel des Planjahrs danach, werden Zeile und
  /// Merkwert ebenso zurückgestellt ([AbschlussGescheitert]). Steht von einem
  /// abgebrochenen Abschluss noch dessen Zeile mit passendem Merkwert da, gilt
  /// als „vorher“, was jener sich gemerkt hat.
  Future<Abschlussergebnis> jahrAbschliessen({
    required JahreCompanion werte,
    required double anfangssaldo,
    required Steuererwartung steuerErwartung,
  }) async {
    final jahr = werte.jahr.value;
    // Ohne Tag nur in Tests des Repositorys; der Dialog nennt ihn immer.
    final tag = werte.abgeschlossenAm.present && werte.abgeschlossenAm.value != null
        ? nurDatum(werte.abgeschlossenAm.value!)
        : nurDatum(DateTime.now());

    late final JahrZeile? bisher;
    late final String merkwertBisher;
    try {
      await _db.transaction(() async {
        bisher = await _zeile(jahr);
        merkwertBisher = await _db.einstellung(Einstellung.abschlussVorher);
        final planjahr = await _db.einstellung(Einstellung.planjahr);
        final anfangssaldoBisher = await _db.einstellung(Einstellung.anfangssaldo);
        final steuerjahr = await _db.einstellung(Einstellung.steuerjahr);
        final checklisteJahr = await _db.einstellung(Einstellung.checklisteJahr);
        // Endete die App nach dem ersten Schritt eines Abschlusses dieses Jahres,
        // ist die vorhandene Zeile dessen halbe – vorher war, was er sich gemerkt hat.
        final gemerkt = Abschlussvorher.ausJson(merkwertBisher);
        final halb = gemerkt != null &&
            gemerkt.jahr == jahr &&
            bisher?.abgeschlossenAm == gemerkt.abgeschlossenAm &&
            planjahr == '$jahr' &&
            gemerkt.planjahr == planjahr &&
            gemerkt.anfangssaldo == anfangssaldoBisher &&
            gemerkt.steuerjahr == steuerjahr &&
            gemerkt.checklisteJahr == checklisteJahr;
        final bescheide = await liesBescheidstand(_db, jahr, erwartung: steuerErwartung);
        final vorher = Abschlussvorher(
          jahr: jahr,
          planjahr: planjahr,
          anfangssaldo: anfangssaldoBisher,
          steuerjahr: steuerjahr,
          checklisteJahr: checklisteJahr,
          abgeschlossenAm: tag,
          zeileBisher: halb ? gemerkt.zeileBisher : bisher,
          steuerBescheide: halb ? gemerkt.steuerBescheide : _merkwert(bescheide),
        );
        await _db.into(_db.jahre).insert(
              werte.copyWith(
                anfangssaldo: Value(double.tryParse(vorher.anfangssaldo)),
                abgeschlossenAm: Value(tag),
              ),
              mode: InsertMode.insertOrReplace,
            );
        await fuehreSteuerNach(
          _db,
          jahr,
          vorher: Bescheidstand.leer,
          nachher: bescheide,
          wahl: Archivwahl.ersetzen,
        );
        await _db.setzeEinstellung(Einstellung.abschlussVorher, vorher.alsJson());
      });
    } catch (fehler, stapel) {
      // Die Transaktion hat nichts hinterlassen; eine Archivkopie gibt es noch nicht.
      Error.throwWithStackTrace(AbschlussGescheitert(fehler, zurueckgestellt: true), stapel);
    }

    // Die Zeile des Jahres und den Merkwert so, wie sie vor dem Abschluss in
    // der Datenbank standen; gibt an, ob das gelang.
    Future<bool> zurueckstellen() async {
      try {
        await _db.transaction(() async {
          final alt = bisher;
          if (alt == null) {
            await loescheJahr(jahr);
          } else {
            await _db.into(_db.jahre).insert(alt, mode: InsertMode.insertOrReplace);
          }
          await _db.setzeEinstellung(Einstellung.abschlussVorher, merkwertBisher);
        });
        return true;
      } catch (_) {
        return false;
      }
    }

    final String? archivdatei;
    try {
      archivdatei = await (_archivkopieErsatz ?? _archivkopie)(jahr);
    } catch (fehler, stapel) {
      // Ohne Archiv kein Jahreswechsel.
      if (await zurueckstellen()) rethrow;
      Error.throwWithStackTrace(AbschlussGescheitert(fehler, zurueckgestellt: false), stapel);
    }

    try {
      await _wechsleJahr(jahr, anfangssaldo);
    } catch (fehler, stapel) {
      Error.throwWithStackTrace(
        AbschlussGescheitert(fehler, zurueckgestellt: await zurueckstellen()),
        stapel,
      );
    }
    return Abschlussergebnis(jahr: jahr, neuesPlanjahr: jahr + 1, archivdatei: archivdatei);
  }

  static Bescheidmerkwert? _merkwert(Bescheidstand stand) =>
      stand.summe == null && !stand.erklaertLeeresErgebnis
          ? null
          : (
              summe: stand.summe,
              alleOhneErklaerung: stand.alleOhneErklaerung,
              vollstaendig: stand.vollstaendig,
              erwartet: stand.erwartet,
              sicher: stand.sicher,
            );

  /// Ob [heute] ein anderer Stand ist als der [gemerkt]e. Dass alle drei Angaben
  /// zum Ergebnis gleich sind, genügt nicht: War das Jahr schon beim Abschluss
  /// unvollständig, zeigt eine neue Abgabe sich nur daran, wer erwartet wird.
  static bool _andererStand(Bescheidmerkwert? gemerkt, Bescheidstand heute) {
    final neu = _merkwert(heute);
    if (neu == null || gemerkt == null) return neu != gemerkt;
    return neu.summe != gemerkt.summe ||
        neu.alleOhneErklaerung != gemerkt.alleOhneErklaerung ||
        neu.vollstaendig != gemerkt.vollstaendig ||
        neu.erwartet != (gemerkt.erwartet ?? neu.erwartet) ||
        neu.sicher != (gemerkt.sicher ?? neu.sicher);
  }

  /// Der gemerkte Stand der Bescheide, soweit er sagt, ob ein Steuerergebnis aus
  /// ihnen stammte. Wie viele es waren, ist dafür ohne Belang.
  static Bescheidstand _standAus(Bescheidmerkwert? gemerkt) => gemerkt == null
      ? Bescheidstand.leer
      : Bescheidstand(
          eingetragen: gemerkt.summe == null ? 0 : 1,
          ohneErklaerung: gemerkt.summe == null ? 1 : 0,
          erwartet: gemerkt.erwartet ?? 1,
          summe: gemerkt.summe,
          vollstaendig: gemerkt.vollstaendig,
          alleOhneErklaerung: gemerkt.alleOhneErklaerung,
          sicher: gemerkt.sicher ?? true,
        );

  /// Der zweite Schritt des Abschlusses: Checkliste, Planjahr, Anfangssaldo
  /// und Steuerjahr – in einem Zug.
  Future<void> _wechsleJahr(int jahr, double anfangssaldo) => _db.transaction(() async {
        // Eine Liste, die noch von einem früheren Jahreswechsel stammt, beginnt neu.
        final listenjahr = await _db.einstellung(Einstellung.checklisteJahr);
        if (listenjahr.isNotEmpty && listenjahr != '$jahr') {
          await _db.delete(_db.erledigteAufgaben).go();
        }
        await _db.setzeEinstellung(Einstellung.checklisteJahr, '$jahr');
        await _db.setzeEinstellung(Einstellung.planjahr, '${jahr + 1}');
        await _db.setzeEinstellung(Einstellung.anfangssaldo, '$anfangssaldo');
        // Die Steuerschätzung bleibt beim abgeschlossenen Jahr, bis dessen
        // Erklärung abgegeben ist – weitergeblättert wird im Modul Steuer.
        if ((await _db.einstellung(Einstellung.steuerjahr)).isEmpty) {
          await _db.setzeEinstellung(Einstellung.steuerjahr, '$jahr');
        }
      });

  /// Der gemerkte Stand vor dem letzten Abschluss; `null`, wenn nichts
  /// gemerkt oder der Wert nicht zu lesen ist.
  Future<Abschlussvorher?> abschlussVorher() async =>
      Abschlussvorher.ausJson(await _db.einstellung(Einstellung.abschlussVorher));

  /// Nimmt den letzten Abschluss zurück: Planjahr und Anfangssaldo wie davor,
  /// die Zeile des Jahres verschwindet – oder bekommt ihre Werte von vor dem
  /// Abschluss zurück, wenn es sie da schon gab. Das Steuerjahr kommt nur
  /// zurück, wenn der Abschluss es gesetzt hat und es noch dort steht; die
  /// Checkliste gehört wieder zu ihrem Jahr, ihre Haken bleiben. Archivkopie,
  /// Buchungen und Stände bleiben, wie sie sind, ebenso die Steuererklärungen
  /// mit Abgabe und Bescheid.
  ///
  /// Kommt eine frühere Zeile zurück, folgt ihr Steuerergebnis den heutigen
  /// Erklärungen, wenn sich deren Stand seit dem Abschluss geändert hat – die
  /// Summe der Bescheide, ob es für alle „keine Erklärung“ gibt, ob noch eine
  /// fehlt oder auf wie viele das Jahr wartet und ob das feststeht. Sind alle da,
  /// gilt ihre Summe; fehlt eine oder steht das nicht fest, wird ein Ergebnis aus
  /// den Bescheiden von damals zurückgestellt – auch dann, wenn sich nur das Jahr
  /// nicht mehr rechnen lässt. Ein Betrag von Hand bleibt. Ohne Änderung kommt
  /// die Zeile unverändert zurück; nur ein vorläufiges oder fehlendes Ergebnis
  /// weicht auch dann, wenn alle Bescheide da sind.
  ///
  /// Solange die Erwartung gleich bleibt, steht ein endgültiges Ergebnis danach
  /// so da wie ohne den Abschluss. Was dazwischen wieder rückgängig gemacht
  /// wurde, ist nicht gemerkt: Eine vorläufige Schätzung bleibt dann stehen, die
  /// ohne den Abschluss einem Bescheid gewichen und mit ihm verschwunden wäre.
  ///
  /// Ob das geht, entscheidet die Datenbank in derselben Transaktion – nicht,
  /// was gerade angezeigt wird. Sonst gibt es [KeineRuecknahme], und nichts
  /// ändert sich. Liefert den Stand, der zurückgestellt wurde.
  Future<Abschlussvorher> abschlussZuruecknehmen({
    required Steuererwartung steuerErwartung,
  }) =>
      _db.transaction(() async {
        final vorher =
            Abschlussvorher.ausJson(await _db.einstellung(Einstellung.abschlussVorher));
        if (vorher == null) throw const KeineRuecknahme();
        final jahr = vorher.jahr;
        final zeilen = await _db.select(_db.jahre).get();
        final moeglich = ruecknehmbar(
          jahr: jahr,
          abgeschlossenAm: vorher.abgeschlossenAm,
          planjahr: int.tryParse(await _db.einstellung(Einstellung.planjahr)),
          archivjahre: {for (final z in zeilen) z.jahr: z.abgeschlossenAm},
        );
        if (!moeglich) throw const KeineRuecknahme();

        final zeileBisher = vorher.zeileBisher;
        if (zeileBisher == null) {
          await loescheJahr(jahr);
        } else {
          await _db.into(_db.jahre).insert(zeileBisher, mode: InsertMode.insertOrReplace);
          final heute = await liesBescheidstand(_db, jahr, erwartung: steuerErwartung);
          final geaendert = _andererStand(vorher.steuerBescheide, heute);
          final ohneEndgueltiges = zeileBisher.steuerErgebnis == null
              ? zeileBisher.steuerVorlaeufig != false
              : zeileBisher.steuerVorlaeufig == true;
          if (geaendert || ohneEndgueltiges) {
            await fuehreSteuerNach(
              _db,
              jahr,
              vorher:
                  geaendert ? _standAus(vorher.steuerBescheide) : Bescheidstand.leer,
              nachher: heute,
              wahl: Archivwahl.behalten,
            );
          }
        }
        await _db.setzeEinstellung(Einstellung.planjahr, vorher.planjahr);
        await _db.setzeEinstellung(Einstellung.anfangssaldo, vorher.anfangssaldo);
        // Hat der Nutzer im Modul Steuer weitergeblättert, bleibt es dabei.
        if (vorher.steuerjahr.isEmpty &&
            await _db.einstellung(Einstellung.steuerjahr) == '$jahr') {
          await _db.setzeEinstellung(Einstellung.steuerjahr, vorher.steuerjahr);
        }
        // Eine Liste eines anderen Wechsels war schon beim Abschluss zu Ende.
        final listenjahr = vorher.checklisteJahr;
        await _db.setzeEinstellung(
          Einstellung.checklisteJahr,
          listenjahr.isEmpty || listenjahr == '$jahr' ? listenjahr : '',
        );
        await _db.setzeEinstellung(Einstellung.abschlussVorher, '');
        return vorher;
      });

  /// Rechnet Einnahmen und Ausgaben des archivierten Jahres [jahr] aus dem
  /// Ist [ist] neu; die Quelle ist danach das Ist. Mit [stand] – dem Stand zum
  /// 31.12. des Jahres – kommen auch Vermögen, Schulden, liquide Mittel und
  /// Sparziele von dort, der Kontostand laut Auszug nur, wenn er fehlt. Alles
  /// Übrige bleibt. Steht das Jahr nicht in der Mehrjahresübersicht, gibt es
  /// einen [StateError].
  ///
  /// Wie [ausIstNeuBerechnenMitKonten] ohne die Summe der Konten.
  Future<void> ausIstNeuBerechnen(int jahr, {required Istjahr ist, VermoegensstandZeile? stand}) =>
      ausIstNeuBerechnenMitKonten(jahr, ist: ist, stand: stand, kontostand: null);

  /// Wie [ausIstNeuBerechnen], dazu mit [kontostand], der Vorbelegung des
  /// Kontostands laut Auszug zum 31.12. des Jahres aus den Konten
  /// (`kontostandVorbelegung`). Gerechnet wird hier nichts; es zählt nur, was
  /// die Vorbelegung sagt.
  ///
  /// Ein fehlender Kontostand laut Auszug wird so gefüllt: Gehört zum 31.12.
  /// mindestens ein Konto zur Summe, nur mit der Summe der Konten ganz laut
  /// Bank – dann mit der Quelle „Konten“ und auch ohne [stand], denn der Wert
  /// kommt nicht aus dem Vermögen. Steht die Summe nicht ganz laut Bank fest,
  /// bleibt er leer: Der Stand im Vermögen ist dann nicht die Summe der Konten,
  /// und ein rechnerischer Stand ist kein Kontoauszug. Gehört kein Konto zur
  /// Summe oder fehlt [kontostand], kommt er wie bisher aus dem [stand] – ohne
  /// Quelle, auch wenn an der Zeile noch „Konten“ stand. Ein vorhandener
  /// Kontostand bleibt samt seiner Quelle.
  Future<void> ausIstNeuBerechnenMitKonten(
    int jahr, {
    required Istjahr ist,
    VermoegensstandZeile? stand,
    required Kontostandvorbelegung? kontostand,
  }) =>
      _db.transaction(() async {
        final zeile = await _zeile(jahr);
        if (zeile == null) {
          throw StateError('Das Jahr $jahr steht nicht in der Mehrjahresübersicht.');
        }
        final leer = zeile.kontostandIst == null;
        final kontenZaehlen = kontostand?.zaehlt ?? false;
        var werte = JahreCompanion(
          einnahmen: Value(ist.einnahmen),
          ausgaben: Value(ist.ausgaben),
          istEinnahmen: Value(ist.einnahmen),
          istAusgaben: Value(ist.ausgaben),
          istMonate: Value(ist.istMonate),
          quelle: Value(Archivquelle.ist.schluessel),
          // Alle zwölf Monate kommen aus dem Ist.
          istMaske: const Value(4095),
          werteVonHand: const Value(false),
        );
        if (stand != null) {
          werte = werte.copyWith(
            gesamtvermoegen: Value(stand.vermoegen),
            schulden: Value(stand.schulden),
            liquide: Value(stand.liquide),
            sparzieleAngespart: Value(stand.sparziele),
            standZum: Value(jahresende(jahr)),
            kontostandIst: leer && !kontenZaehlen ? Value(stand.kontostand) : null,
            // Der Wert aus dem Vermögen ist nicht die Summe der Konten: Eine
            // stehen gebliebene Quelle „Konten“ fällt mit ihm weg.
            kontostandQuelle: leer && !kontenZaehlen ? const Value(null) : null,
          );
        }
        final ausKonten =
            kontostandNachtrag(bisher: zeile.kontostandIst, vorbelegung: kontostand);
        if (ausKonten != null) {
          werte = werte.copyWith(
            kontostandIst: Value(ausKonten),
            kontostandQuelle: const Value(kontostandQuelleKonten),
          );
        }
        await (_db.update(_db.jahre)..where((j) => j.jahr.equals(jahr))).write(werte);
      });

  /// Legt neben der Datenbankdatei eine vollständige Kopie ab und gibt ihren
  /// Pfad zurück – `null` bei einer Datenbank im Arbeitsspeicher.
  Future<String?> _archivkopie(int jahr) async {
    final pfad = await _db.dateipfad();
    if (pfad == null) return null;

    final quelle = File(pfad);
    final name = quelle.uri.pathSegments.last.replaceFirst(RegExp(r'\.[^.]+$'), '');
    final stamm = '${quelle.parent.path}${Platform.pathSeparator}$name-archiv-$jahr';
    // Ein früherer Abschluss desselben Jahres bleibt erhalten.
    String frei() {
      var ziel = '$stamm.sqlite';
      for (var nr = 2; FileSystemEntity.typeSync(ziel) != FileSystemEntityType.notFound; nr++) {
        ziel = '$stamm-$nr.sqlite';
      }
      return ziel;
    }

    return _db.schreibeKopie(frei);
  }
}
