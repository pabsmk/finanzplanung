import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/db/datenbank.dart';
import '../../data/wohnungen_repository.dart';
import '../../domain/nebenkosten/wohnung.dart';

final wohnungenRepositoryProvider = Provider<WohnungenRepository>(
  (ref) => WohnungenRepository(ref.watch(datenbankProvider)),
);

/// Alle Wohnungen, auch beendete, nach Position.
final wohnungenProvider = StreamProvider<List<Wohnung>>(
  (ref) => ref.watch(wohnungenRepositoryProvider).beobachte(),
);

/// Was an den Wohnungen hängt, je id.
final wohnungsverweiseProvider = StreamProvider<Map<int, Wohnungsverweise>>(
  (ref) => ref.watch(wohnungenRepositoryProvider).beobachteVerweise(),
);

/// Steht in [Einstellung.zaehlerObjekt] für „Alle“.
const _alle = 'alle';

/// Die Auswahl seit dem Start, in der Form der Einstellung: `alle` oder eine
/// id; `null`: Es gilt die gemerkte.
class Wohnungsspeicher extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(datenbankProvider); // Eine andere Datenbank vergisst sie.
    return null;
  }

  /// `null`: „Alle“. Merkt die Wahl in den Einstellungen.
  ///
  /// Die Wahl gilt sofort, nicht erst nach dem Schreiben; scheitert es, gilt
  /// sie bis zum Schließen der App, und der Aufrufer meldet den Fehler.
  Future<void> waehle(int? id) {
    zeige(id);
    return ref.read(datenbankProvider).setzeEinstellung(Einstellung.zaehlerObjekt, _text(id));
  }

  /// Für Sprünge, „Anzeigen“ und eben Angelegtes; `null`: „Alle“. Schreibt
  /// nichts.
  void zeige(int? id) => state = _text(id);

  /// Danach gilt wieder die gemerkte Auswahl.
  void vergiss() => state = null;

  static String _text(int? id) => id == null ? _alle : '$id';
}

/// Zum Setzen. Wer lesen will, nimmt [wohnungswahlProvider].
final wohnungsspeicherProvider =
    NotifierProvider<Wohnungsspeicher, String?>(Wohnungsspeicher.new);

/// Was ohne eine Wahl gilt: die hauptsächlich bewohnte, sonst die erste
/// laufende Wohnung.
Wohnung? _vorauswahl(List<Wohnung> geordnet) =>
    hauptsaechlicheWohnung(geordnet) ?? geordnet.where((w) => !w.istBeendet).firstOrNull;

/// Die Wohnung, die das Modul zeigt; `null`: „Alle“.
///
/// Bei nur einer Wohnung wird nie gefiltert; so bleibt auch ein Zähler zu
/// sehen, dessen Verweis ins Leere geht. [gemerkt] ist der Text der
/// Einstellung und nennt nur laufende Wohnungen, sonst gilt die Vorauswahl.
/// [jetzt] ist die Auswahl seit dem Start: Sie darf auch eine beendete nennen
/// und zeigt bei einer gelöschten „Alle“.
Wohnung? gewaehlteWohnung(List<Wohnung> alle, {required String gemerkt, String? jetzt}) {
  if (alle.length <= 1) return null;
  final geordnet = wohnungenGeordnet(alle);
  Wohnung? mit(String text) => geordnet.where((w) => '${w.id}' == text).firstOrNull;
  if (jetzt != null) return mit(jetzt);
  if (gemerkt == _alle) return null;
  final treffer = mit(gemerkt);
  return treffer != null && !treffer.istBeendet ? treffer : _vorauswahl(geordnet);
}

/// Welche Wohnung das Modul zeigt.
class Wohnungswahl {
  const Wohnungswahl({this.alle = const [], this.gewaehlt, this.fehler});

  /// Alle Wohnungen nach Position, auch beendete.
  final List<Wohnung> alle;

  /// `null`: „Alle“, auch bei nur einer Wohnung und nach einem Lesefehler.
  final Wohnung? gewaehlt;

  /// Warum sich die Wohnungen nicht lesen ließen.
  final Object? fehler;

  List<Wohnung> get laufende => [for (final w in alle) if (!w.istBeendet) w];

  /// Ab der zweiten Wohnung wird gewählt; beendete zählen mit.
  bool get mehrere => alle.length > 1;

  /// Wozu ein neuer Zähler oder eine neue Abrechnung gehört: die gewählte
  /// Wohnung, wenn sie läuft, sonst die Vorauswahl, sonst die erste. `null`
  /// ohne Wohnung und nach einem Lesefehler.
  int? get vorgabeId {
    final g = gewaehlt;
    if (fehler != null) return null;
    if (g != null && !g.istBeendet) return g.id;
    return (_vorauswahl(alle) ?? alle.firstOrNull)?.id;
  }

  /// Ob sich etwas anlegen lässt, das eine Wohnung braucht.
  bool get kannZuordnen => fehler == null;

  /// Ob eine Zeile mit diesem Verweis zu sehen ist.
  bool zeigt(int? wohnungId) => gewaehlt == null || gewaehlt!.id == wohnungId;

  /// Der Name für andere Module, auch der einer beendeten; `null` bei nur einer
  /// Wohnung und bei einem Verweis ins Leere.
  String? nameFuer(int? wohnungId) =>
      mehrere ? alle.where((w) => w.id == wohnungId).firstOrNull?.name : null;
}

/// Die Auswahl des Moduls. Lassen sich die Wohnungen nicht lesen, ist sie kein
/// Fehler, sondern nennt ihn: Alles andere bleibt dann ungefiltert zu sehen.
/// Solange die Wohnungen neu laden, gibt es keinen Wert – die alten ids gehören
/// womöglich zur vorigen Datenbank. Aus demselben Grund zählt die gemerkte
/// Auswahl erst, wenn die Einstellungen frisch gelesen sind; bis dahin und wenn
/// sie nicht lesbar sind, gilt die Vorauswahl.
final wohnungswahlProvider = Provider<AsyncValue<Wohnungswahl>>((ref) {
  final wohnungen = ref.watch(wohnungenProvider);
  final einstellungen = ref.watch(einstellungenProvider);
  final jetzt = ref.watch(wohnungsspeicherProvider);
  if (wohnungen.hasError) return AsyncData(Wohnungswahl(fehler: wohnungen.error));
  final wartet = nochNichtFrisch<Wohnungswahl>([wohnungen]);
  if (wartet != null) return wartet;
  final alle = wohnungenGeordnet(wohnungen.requireValue);
  final gemerkt = einstellungen.isLoading || einstellungen.hasError
      ? null
      : einstellungen.value?[Einstellung.zaehlerObjekt.schluessel];
  return AsyncData(Wohnungswahl(
    alle: alle,
    gewaehlt: gewaehlteWohnung(alle, gemerkt: gemerkt ?? '', jetzt: jetzt),
  ));
});

const wohnungenUnlesbarText = 'Die Wohnungen ließen sich nicht lesen.';
