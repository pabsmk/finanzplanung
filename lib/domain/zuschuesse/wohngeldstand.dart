import 'dart:math' as math;

import '../../data/seed/wohngeldtabellen.dart' show wohngeldtabellenStand;

/// Das letzte Jahr, für das die Tabellen gelten. Von Hand gepflegt: 2027 gelten
/// sie unverändert weiter (§ 43 WoGG), der Stand der erzeugten Tabellen nennt das
/// Jahr noch nicht.
const wohngeldtabellenBis = 2027;

/// Der Stand der Tabellen für die Oberfläche.
const wohngeldtabellenText = '2025 bis 2027';

/// Die Jahre, für die die Wohngeldtabellen gelten – aus dem Stand der
/// generierten Tabellen ('2025/2026' → 2025 bis 2026).
({int von, int bis})? get wohngeldtabellenJahre => _jahre(wohngeldtabellenStand);

/// Ob die Wohngeldtabellen für [jahr] gelten: vom ersten Jahr ihres Stands bis
/// [wohngeldtabellenBis]. Mit einem eigenen [stand] zählen nur dessen Jahre.
/// Nennt der Stand kein Jahr, gilt jedes als abgedeckt – lieber kein Hinweis als
/// ein falscher.
bool wohngeldtabellenGelten(int jahr, {String? stand}) {
  final jahre = _jahre(stand ?? wohngeldtabellenStand);
  if (jahre == null) return true;
  final bis = stand == null ? math.max(jahre.bis, wohngeldtabellenBis) : jahre.bis;
  return jahr >= jahre.von && jahr <= bis;
}

({int von, int bis})? _jahre(String stand) {
  final jahre = [for (final m in RegExp(r'\d{4}').allMatches(stand)) int.parse(m.group(0)!)];
  if (jahre.isEmpty) return null;
  jahre.sort();
  return (von: jahre.first, bis: jahre.last);
}
