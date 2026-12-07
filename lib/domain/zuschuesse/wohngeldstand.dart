import '../../data/seed/wohngeldtabellen.dart' show wohngeldtabellenStand;

/// Die Jahre, für die die Wohngeldtabellen gelten – aus dem Stand der
/// generierten Tabellen ('2025/2026' → 2025 bis 2026).
({int von, int bis})? get wohngeldtabellenJahre => _jahre(wohngeldtabellenStand);

/// Ob die Wohngeldtabellen mit dem Stand [stand] für [jahr] gelten. Nennt der
/// Stand kein Jahr, gilt jedes als abgedeckt – lieber kein Hinweis als ein
/// falscher.
bool wohngeldtabellenGelten(int jahr, {String stand = wohngeldtabellenStand}) {
  final jahre = _jahre(stand);
  return jahre == null || (jahr >= jahre.von && jahr <= jahre.bis);
}

({int von, int bis})? _jahre(String stand) {
  final jahre = [for (final m in RegExp(r'\d{4}').allMatches(stand)) int.parse(m.group(0)!)];
  if (jahre.isEmpty) return null;
  jahre.sort();
  return (von: jahre.first, bis: jahre.last);
}
