import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/aktualisierung/aktualisierung.dart';
import 'aktualisierungsdienst.dart';
import 'anbieter.dart';
import 'benachrichtigungsdienst.dart';
import 'version.dart';

/// Was sich die App zur Suche nach Updates merkt – je Rechner, nicht je
/// Datenbank: Die Datenbank kann auf einem anderen Gerät weiterverwendet werden.
class Updatemerker {
  const Updatemerker({this.automatisch = true, this.geprueft, this.gefunden});

  /// Beim Start von selbst suchen.
  final bool automatisch;

  /// Zeitpunkt der letzten gelungenen Suche.
  final DateTime? geprueft;

  /// Die dabei gefundene neueste Veröffentlichung.
  final Veroeffentlichung? gefunden;

  Map<String, Object?> alsJson() => {
        'automatisch': automatisch,
        'geprueft': geprueft?.toIso8601String(),
        'gefunden': gefunden?.alsJson(),
      };

  static Updatemerker ausJson(Object? json) {
    if (json is! Map) return const Updatemerker();
    return Updatemerker(
      automatisch: json['automatisch'] != false,
      geprueft: DateTime.tryParse('${json['geprueft'] ?? ''}'),
      gefunden: Veroeffentlichung.ausJson(json['gefunden']),
    );
  }
}

/// Bewahrt den [Updatemerker] auf.
abstract class Updateablage {
  Future<Updatemerker> lies();
  Future<void> schreibe(Updatemerker merker);
}

/// Der Merker als Datei `aktualisierung.json` im Standardordner der App.
class Dateiablage implements Updateablage {
  Dateiablage(this._ordner);

  static const dateiname = 'aktualisierung.json';

  final Future<String> Function() _ordner;

  Future<File> _datei() async => File('${await _ordner()}${Platform.pathSeparator}$dateiname');

  @override
  Future<Updatemerker> lies() async {
    try {
      final datei = await _datei();
      if (!await datei.exists()) return const Updatemerker();
      return Updatemerker.ausJson(jsonDecode(await datei.readAsString()));
    } on Exception {
      // Eine unlesbare Datei ist kein Grund, die App aufzuhalten.
      return const Updatemerker();
    }
  }

  @override
  Future<void> schreibe(Updatemerker merker) async {
    try {
      final datei = await _datei();
      await datei.parent.create(recursive: true);
      await datei.writeAsString(jsonEncode(merker.alsJson()), flush: true);
    } on Exception {
      // Dann fragt die App beim nächsten Start eben noch einmal.
    }
  }
}

/// Merker im Arbeitsspeicher – für Tests.
class Speicherablage implements Updateablage {
  Speicherablage([this.merker = const Updatemerker()]);

  Updatemerker merker;

  @override
  Future<Updatemerker> lies() async => merker;

  @override
  Future<void> schreibe(Updatemerker merker) async => this.merker = merker;
}

enum Updatelage {
  /// Noch nie gesucht.
  unbekannt,

  /// Die Suche läuft.
  suche,

  /// Die installierte Version ist die neueste.
  aktuell,

  /// Es gibt eine neuere Version.
  verfuegbar,

  /// Die letzte Suche von Hand ist gescheitert.
  fehler,
}

/// Stand der Suche nach Updates, wie ihn die Hilfe zeigt.
class Updatestand {
  const Updatestand({
    this.lage = Updatelage.unbekannt,
    this.automatisch = true,
    this.geprueft,
    this.neu,
    this.fehler,
  });

  final Updatelage lage;
  final bool automatisch;
  final DateTime? geprueft;

  /// Die neuere Version, wenn es eine gibt.
  final Veroeffentlichung? neu;

  /// Meldung zur gescheiterten Suche.
  final String? fehler;

  bool get verfuegbar => neu != null;
}

/// Sucht nach neuen Versionen: beim Start höchstens einmal am Tag, sonst auf
/// Wunsch. Was gefunden wurde, bleibt bis zur nächsten Suche gemerkt.
class Updatepruefung extends Notifier<Updatestand> {
  Future<Updatemerker>? _merker;

  @override
  Updatestand build() => const Updatestand();

  Versionsnummer get _installiert => ref.read(installierteVersionProvider);

  Updatestand _aus(Updatemerker merker, {Updatelage? lage, String? fehler}) {
    final gefunden = merker.gefunden;
    final neu = gefunden != null && gefunden.version > _installiert ? gefunden : null;
    return Updatestand(
      lage: lage ??
          (neu != null
              ? Updatelage.verfuegbar
              : merker.geprueft == null
                  ? Updatelage.unbekannt
                  : Updatelage.aktuell),
      automatisch: merker.automatisch,
      geprueft: merker.geprueft,
      neu: neu,
      fehler: fehler,
    );
  }

  /// Der gemerkte Stand; beim ersten Aufruf aus der Ablage gelesen.
  Future<Updatemerker> _lies() => _merker ??= ref.read(updateablageProvider).lies();

  Future<void> _merke(Updatemerker merker) {
    _merker = Future.value(merker);
    return ref.read(updateablageProvider).schreibe(merker);
  }

  /// Beim Start der App: sucht, wenn es gewünscht ist und heute noch nicht
  /// geschehen. Scheitert die Suche, bleibt der gemerkte Stand stehen.
  Future<void> beimStart() async {
    final merker = await _lies();
    state = _aus(merker);
    if (!merker.automatisch) return;
    final jetzt = ref.read(uhrProvider)();
    final zuletzt = merker.geprueft;
    final heuteGeprueft = zuletzt != null &&
        zuletzt.year == jetzt.year &&
        zuletzt.month == jetzt.month &&
        zuletzt.day == jetzt.day;
    if (!heuteGeprueft) await suche(still: true);
  }

  /// Fragt bei GitHub nach der neuesten Version. [still]: ein Fehler wird
  /// nicht gezeigt.
  Future<void> suche({bool still = false}) async {
    if (state.lage == Updatelage.suche) return;
    final merker = await _lies();
    final vorher = _aus(merker);
    state = _aus(merker, lage: Updatelage.suche);
    try {
      final neueste = await ref.read(aktualisierungsdienstProvider).neueste();
      final neu = Updatemerker(
        automatisch: (await _lies()).automatisch,
        geprueft: ref.read(uhrProvider)(),
        gefunden: neueste,
      );
      await _merke(neu);
      state = _aus(neu);
    } on Aktualisierungsfehler catch (fehler) {
      state = still ? vorher : _aus(merker, lage: Updatelage.fehler, fehler: fehler.meldung);
    }
  }

  /// Schaltet die Suche beim Start ein oder aus.
  Future<void> setzeAutomatisch(bool automatisch) async {
    final merker = await _lies();
    final neu = Updatemerker(
      automatisch: automatisch,
      geprueft: merker.geprueft,
      gefunden: merker.gefunden,
    );
    await _merke(neu);
    final gescheitert = state.lage == Updatelage.fehler;
    state = _aus(neu, lage: gescheitert ? Updatelage.fehler : null, fehler: state.fehler);
  }
}

/// Die Version, die gerade läuft.
final installierteVersionProvider =
    Provider<Versionsnummer>((ref) => Versionsnummer.lies(appVersion)!);

/// Wo sich die App den Stand der Suche merkt.
final updateablageProvider = Provider<Updateablage>(
  (ref) => Dateiablage(ref.watch(speicherortdienstProvider).standardordner),
);

final updatepruefungProvider = NotifierProvider<Updatepruefung, Updatestand>(Updatepruefung.new);
