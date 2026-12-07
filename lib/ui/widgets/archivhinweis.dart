import '../einstellungen/einstellung_dialoge.dart' show aufzaehlung;

/// Die Jahre aus [archivjahre], die nicht vor dem Jahr von [ab] liegen –
/// aufsteigend, ohne Doppelte.
List<int> archivjahreAb(Iterable<int> archivjahre, DateTime ab) =>
    {for (final jahr in archivjahre) if (jahr >= ab.year) jahr}.toList()..sort();

/// Der Hinweis, dass eine Änderung abgeschlossene Jahre berührt, deren
/// archivierte Werte die App nicht neu rechnet; `null` bei leerer Liste.
String? archivsatz(List<int> jahre) => switch (jahre) {
      [] => null,
      [final jahr] =>
        'Das Jahr $jahr ist schon abgeschlossen; seine archivierten Werte rechnet die App '
            'nicht neu.',
      _ => 'Die Jahre ${aufzaehlung([for (final j in jahre) '$j'])} sind schon abgeschlossen; '
          'ihre archivierten Werte rechnet die App nicht neu.',
    };
