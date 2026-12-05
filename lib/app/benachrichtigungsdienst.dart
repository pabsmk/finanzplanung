import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/termine/erinnerungen.dart';

/// Zeigt Benachrichtigungen des Betriebssystems und merkt Erinnerungen vor,
/// die auch bei geschlossener App erscheinen.
abstract class Benachrichtigungsdienst {
  /// Ob das Gerät Benachrichtigungen zeigen kann; erst nach [starten] bekannt.
  bool get verfuegbar;

  /// Meldet die App beim Betriebssystem an. [onGeoeffnet] wird gerufen, wenn
  /// jemand eine Benachrichtigung anklickt.
  Future<void> starten({required void Function() onGeoeffnet});

  /// Ersetzt alles bisher Vorgemerkte durch [plan].
  Future<void> vormerken(List<Erinnerung> plan);

  /// Zeigt sofort eine Benachrichtigung.
  Future<void> zeigen({required String titel, required String text});
}

/// Für Geräte ohne Benachrichtigungen – und für Tests.
class KeineBenachrichtigungen implements Benachrichtigungsdienst {
  const KeineBenachrichtigungen();

  @override
  bool get verfuegbar => false;

  @override
  Future<void> starten({required void Function() onGeoeffnet}) async {}

  @override
  Future<void> vormerken(List<Erinnerung> plan) async {}

  @override
  Future<void> zeigen({required String titel, required String text}) async {}
}

/// Der Dienst für Benachrichtigungen; `main` setzt unter Windows den echten ein.
final benachrichtigungsdienstProvider =
    Provider<Benachrichtigungsdienst>((ref) => const KeineBenachrichtigungen());

/// Die Uhr der App (Ortszeit) – in Tests auf einen festen Zeitpunkt gestellt.
final uhrProvider = Provider<DateTime Function()>((ref) => DateTime.now);
