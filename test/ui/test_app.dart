import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:finanzplanung/app/aktualisierungsdienst.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/app.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart';
import 'package:finanzplanung/app/datendateien.dart';
import 'package:finanzplanung/app/sicherung.dart';
import 'package:finanzplanung/app/sicherungslauf.dart';
import 'package:finanzplanung/app/speicherort.dart';
import 'package:finanzplanung/app/updatepruefung.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/aktualisierung/aktualisierung.dart';
import 'package:finanzplanung/ui/einstellungen/datenpruefung_anbieter.dart';
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Stichtag der Oberflächentests – derselbe wie in der Finanzmappe.
final testStichtag = DateTime.utc(2026, 12, 3);

/// Uhrzeit der Oberflächentests: morgens am Stichtag, vor den Erinnerungen.
final testUhrzeit = DateTime(2026, 12, 3, 8);

/// Datenordner der Oberflächentests – der Standardordner aus dem Figma-Entwurf.
/// Es gibt ihn nicht; die Datenbank liegt im Arbeitsspeicher.
const testDatenordner = r'C:\Users\Markus\AppData\Roaming\de.finanzplanung\finanzplanung';

/// Update-Dienst der Oberflächentests: kein Netz, liefert [angebot].
class TestAktualisierung extends Aktualisierungsdienst {
  TestAktualisierung({this.angebot, this.fehler, this.inhalt});

  /// Was GitHub als neueste Veröffentlichung nennt.
  Veroeffentlichung? angebot;

  /// Damit scheitern Suche und Herunterladen.
  Aktualisierungsfehler? fehler;

  /// Wird statt des Herunterladens geliefert; `null` lässt es hängen, bis der
  /// Test [freigeben] ruft.
  File? inhalt;

  int suchen = 0;
  final gestartet = <({String datei, bool still})>[];
  Completer<void>? _wartend;

  /// Lässt ein hängendes Herunterladen enden.
  void freigeben() => _wartend?.complete();

  @override
  Future<Veroeffentlichung?> neueste() async {
    suchen++;
    if (fehler != null) throw fehler!;
    return angebot;
  }

  @override
  Future<File> lade(
    Installerdatei datei, {
    void Function(int geladen, int gesamt)? fortschritt,
    Abbruch? abbruch,
  }) async {
    fortschritt?.call(datei.groesse ~/ 2, datei.groesse);
    if (fehler != null) throw fehler!;
    if (inhalt == null) {
      await (_wartend = Completer<void>()).future;
      if (abbruch?.gewuenscht ?? false) throw const Aktualisierungsabbruch();
    }
    fortschritt?.call(datei.groesse, datei.groesse);
    return inhalt ?? File(datei.name);
  }

  @override
  Future<void> starte(File installer, {required bool still}) async =>
      gestartet.add((datei: installer.path, still: still));
}

/// Sicherungsdienst der Oberflächentests: fasst keine Datei an. Ohne [datei]
/// gibt es nichts zu sichern, und der tägliche Lauf endet sofort. Mit [datei]
/// tut der Dienst so, als läge die Datenbank dort: Er führt [vorhanden] wie
/// den Datenordner und schreibt in [aufrufe] mit, was verlangt war. Ohne
/// eigene [uhr] gilt die Uhr der App aus [starteApp] – sonst sähe der Dienst
/// einen anderen Tag als der Stichtag.
class TestSicherung extends Sicherungsdienst {
  TestSicherung({String? datei, List<Sicherung>? vorhanden, DateTime Function()? uhr})
      : this._(datei, vorhanden, _Testuhr(uhr));

  TestSicherung._(this.datei, List<Sicherung>? vorhanden, this._uhr)
      : vorhanden = [...?vorhanden],
        super(uhr: _uhr.jetzt);

  final _Testuhr _uhr;

  /// Pfad, unter dem die Datenbank der App angeblich liegt.
  String? datei;

  /// Was im Datenordner liegt, das Neueste zuerst.
  final List<Sicherung> vorhanden;

  /// Einzelne Dateien für [beschreibe], etwa eine von Hand gewählte: Pfad →
  /// Beschreibung.
  final einzeln = <String, Sicherung>{};

  /// Ob die Prüfung der Datenbank ohne Befund bleibt.
  bool heil = true;

  /// Damit scheitert [sichere].
  Sicherungsfehler? fehler;

  /// Was aus der Kopie in einen gewählten zweiten Ordner wird.
  Zweitkopie zweitkopie = Zweitkopie.kopiert;

  /// Damit lehnt [pruefeZweitordner] jeden Ordner ab.
  String? ablehnung;

  /// Damit endet jedes Wiederherstellen, bevor die Datenbank geschlossen ist:
  /// Getauscht wird eine Datei, und die Datenbank der Tests hat keine. Wer das
  /// Gelingen zeigen will, stellt den Sicherungslauf.
  Sicherungsfehler wiederherstellfehler =
      const Sicherungsfehler('Im Test wird nichts wiederhergestellt.');

  /// Was [legeJahresendeAn] liefert; ohne gibt es keinen Stand zum Jahresende.
  ({Sicherung stand, bool neu})? jahresende;

  /// Was verlangt war, in der Reihenfolge der Aufrufe.
  final aufrufe = <String>[];

  @override
  Future<String?> hauptdatei(AppDatenbank db) async => datei;

  @override
  Future<bool> unbeschaedigt(AppDatenbank db, {bool gruendlich = false}) async {
    aufrufe.add(gruendlich ? 'prüfe gründlich' : 'prüfe');
    return heil;
  }

  @override
  Future<List<Sicherung>> liste(String ordner) async => [...vorhanden];

  @override
  Sicherung? beschreibe(String pfad) =>
      einzeln[pfad] ?? vorhanden.where((s) => s.pfad == pfad).firstOrNull;

  @override
  Future<Sicherung?> sichere(AppDatenbank db) async {
    final datei = this.datei;
    if (datei == null) return null;
    aufrufe.add('sichere');
    if (fehler != null) throw fehler!;
    final zeit = _uhr.jetzt();
    final ordner = File(datei).parent.path;
    for (var nummer = 1;; nummer++) {
      final name = Datendateien.zeitname(Dateiart.sicherung, zeit, nummer: nummer);
      final pfad = Speicherortdienst.pfad(ordner, name);
      if (vorhanden.any((s) => s.pfad == pfad)) continue;
      final neu = Sicherung(
        pfad: pfad,
        art: Dateiart.sicherung,
        zeitpunkt: zeit,
        groesse: 409600,
        stand: AppDatenbank.schema,
      );
      vorhanden.insert(0, neu);
      return neu;
    }
  }

  /// Der echte Dienst läse hier Dateien; im Test liegt keine.
  @override
  Future<({Sicherung stand, bool neu})?> legeJahresendeAn(String ordner) async => jahresende;

  @override
  Future<Zweitkopie> kopiere(
    Sicherung s,
    String zweitordner,
    String datenordner, {
    bool ersetzen = true,
  }) async {
    final ordner = zweitordner.trim();
    if (ordner.isEmpty) return Zweitkopie.keinOrdner;
    aufrufe.add('kopiere ${s.name} nach $ordner');
    return zweitkopie;
  }

  @override
  Future<void> raeumeAuf(
    String ordner, {
    required int anzahl,
    bool nurSicherungen = false,
    Set<String> behalte = const {},
  }) async {
    aufrufe.add('räume $ordner auf, $anzahl bleiben');
    if (nurSicherungen) return;
    var gezaehlt = 0;
    vorhanden.removeWhere(
      (s) => s.art == Dateiart.sicherung && ++gezaehlt > anzahl && !behalte.contains(s.name),
    );
  }

  @override
  String? pruefeZweitordner(String ordner, String datenordner) =>
      Speicherortdienst.normal(ordner) == Speicherortdienst.normal(datenordner)
          ? Sicherungsdienst.istDatenordner
          : ablehnung;

  @override
  Future<Tausch> bereiteVor(
    Sicherung s, {
    required String hauptdatei,
    Map<Einstellung, String> einstellungen = const {},
  }) async {
    aufrufe.add('stelle ${s.name} wieder her');
    throw wiederherstellfehler;
  }
}

/// Die Uhr eines [TestSicherung]: die eigene, sonst die der App, in der er
/// steckt, sonst [testUhrzeit].
class _Testuhr {
  _Testuhr(this.eigene);

  final DateTime Function()? eigene;
  DateTime Function()? app;

  DateTime jetzt() => (eigene ?? app ?? () => testUhrzeit)();
}

/// Startet die App in der Fenstergröße des Figma-Entwurfs mit einer
/// Datenbank im Arbeitsspeicher. Kein Test fragt bei GitHub nach oder
/// schreibt in den Datenordner.
///
/// - [vorbereiten] legt vorab Testdaten an; ohne beginnt die App mit den
///   Vorgaben einer neuen Datenbank.
/// - [uhr] stellt die Uhr der App: Stichtag, Planjahr beim Start,
///   Benachrichtigungen, Updatesuche, Sicherungsdienst und Datenordner folgen
///   ihr wie in der echten App, der Stichtag samt Zeitgeber bis Mitternacht.
///   Ohne steht alles fest auf [testUhrzeit] bzw. [testStichtag], und es läuft
///   kein Zeitgeber für den Tageswechsel.
/// - [ueberschreiben] ersetzt weitere Anbieter, z. B. die Dateiauswahl; ohne
///   gelten die der App.
/// - [speicherort] ersetzt den Dienst, der den Datenordner kennt; ohne nennt
///   er [testDatenordner] als Standardordner, den es nicht gibt, und keine
///   Umgebungsvariable gilt.
/// - [aktualisierung] ersetzt den Update-Dienst; ohne bietet
///   [TestAktualisierung] nichts an.
/// - [updateablage] ersetzt den Merker der Updatesuche; ohne sucht die App
///   nicht von selbst nach Updates.
/// - [sicherung] ersetzt den Sicherungsdienst; ohne – und mit einem
///   [TestSicherung] ohne Datei – sichert die App nichts. Ein [TestSicherung]
///   ohne eigene Uhr bekommt die Uhr der App.
/// - [datenpruefung] lässt die App nach dem Start prüfen, ob die Daten nach
///   einem Update noch zu prüfen sind, und das dann tun; ohne prüft sie
///   nichts von selbst und lässt die Marke dafür unberührt.
Future<AppDatenbank> starteApp(
  WidgetTester tester, {
  Future<void> Function(AppDatenbank db)? vorbereiten,
  DateTime Function()? uhr,
  List<Override> ueberschreiben = const [],
  Speicherortdienst? speicherort,
  Aktualisierungsdienst? aktualisierung,
  Updateablage? updateablage,
  Sicherungsdienst? sicherung,
  bool datenpruefung = false,
}) async {
  tester.view.physicalSize = const Size(1440, 960);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final appUhr = uhr ?? () => testUhrzeit;
  final sicherungsdienst = sicherung ?? TestSicherung();
  if (sicherungsdienst is TestSicherung) sicherungsdienst._uhr.app = appUhr;

  // Der Tag „offen ab“ der einmaligen Posten entsteht beim Öffnen – mit der
  // Uhr des Tests, nicht mit dem Tag, an dem der Test läuft.
  final db = AppDatenbank(NativeDatabase.memory(), uhr: appUhr);
  // Scheitert ein Test, bevor er [beendeApp] erreicht, steht die App beim
  // Abräumen noch. Hört dann ein Modul auf die Datenbank, wartet close()
  // darauf, und die Testdatei hinge, bis der Lauf von außen abbricht.
  // Deshalb erst die App abbauen; nach einem gelungenen Test hat flutter_test
  // das schon getan, und hier geschieht nichts weiter.
  addTearDown(() async {
    if (find.byType(FinanzplanungApp, skipOffstage: false).evaluate().isNotEmpty) {
      await beendeApp(tester);
    }
    await db.close();
  });
  await tester.runAsync(() async {
    // Das Planjahr ist das Jahr der Uhr des Tests. Eine neue Datenbank nimmt
    // es schon beim Öffnen aus dieser Uhr; hier steht es noch einmal
    // ausdrücklich, bevor die Testdaten entstehen.
    await (db.update(db.einstellungen)
          ..where((e) => e.schluessel.equals(Einstellung.planjahr.schluessel)))
        .write(EinstellungenCompanion(wert: Value('${appUhr().year}')));
    await vorbereiten?.call(db);
  });

  await tester.pumpWidget(ProviderScope(
    overrides: [
      datenbankProvider.overrideWithValue(db),
      speicherortdienstProvider.overrideWithValue(
        speicherort ??
            Speicherortdienst(
              standardordner: () async => testDatenordner,
              umgebung: const {},
              uhr: appUhr,
            ),
      ),
      if (uhr == null) stichtagProvider.overrideWithValue(testStichtag),
      uhrProvider.overrideWithValue(appUhr),
      aktualisierungsdienstProvider.overrideWithValue(aktualisierung ?? TestAktualisierung()),
      updateablageProvider.overrideWithValue(
        updateablage ?? Speicherablage(const Updatemerker(automatisch: false)),
      ),
      sicherungsdienstProvider.overrideWithValue(sicherungsdienst),
      datenpruefungBeimStartProvider.overrideWithValue(datenpruefung),
      ...ueberschreiben,
    ],
    child: const FinanzplanungApp(),
  ));
  await tester.pumpAndSettle();
  return db;
}

/// Der Tooltip mit dem Text [text]. Anders als `find.byTooltip` findet das auch
/// einen, der sich vor Vorlesehilfen verbirgt.
Finder tooltipMit(String text) =>
    find.byWidgetPredicate((w) => w is Tooltip && w.message == text);

/// Alles, was Vorlesehilfen als Tooltip bekommen.
List<String> vorgeleseneTooltips(WidgetTester tester) {
  final gefunden = <String>[];
  bool sammle(SemanticsNode knoten) {
    if (knoten.tooltip.isNotEmpty) gefunden.add(knoten.tooltip);
    knoten.visitChildren(sammle);
    return true;
  }

  sammle(tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
  return gefunden;
}

/// Drückt den Knopf [text] und sammelt, was danach unbehandelt scheitert.
List<Object> druecke(WidgetTester tester, String text) {
  final fehler = <Object>[];
  final knopf = tester.widget<ButtonStyleButton>(
    find.ancestor(of: find.text(text), matching: find.bySubtype<ButtonStyleButton>()),
  );
  runZonedGuarded(() => knopf.onPressed!(), (f, _) => fehler.add(f));
  return fehler;
}

/// Legt über alles eine durchsichtige Seite, deren Schließen mit einem Fehler
/// endet. Schließt ein Dialog darunter nach dem Schreiben auch sie, scheitert
/// genau das Schließen – und nicht das Schreiben.
Future<void> legeStoerendeSeiteDarueber(WidgetTester tester) async {
  final angaben = _Stoerangaben();
  unawaited(tester.state<NavigatorState>(find.byType(Navigator).first).push(
        PageRouteBuilder<void>(
          opaque: false,
          settings: RouteSettings(arguments: angaben),
          pageBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ));
  await tester.pumpAndSettle();
  angaben.stoert = true;
}

/// Angaben einer Seite, die der Navigator nach jedem Öffnen und Schließen als
/// Text liest; das scheitert, sobald [stoert] gilt.
class _Stoerangaben {
  bool stoert = false;

  @override
  String toString() => stoert ? throw StateError('Schließen') : 'Angaben';
}

/// Baut die App ab und lässt die Aufräum-Timer der Datenbank-Abfragen ablaufen.
Future<void> beendeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}
