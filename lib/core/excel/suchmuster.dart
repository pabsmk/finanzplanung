/// Ein Suchmuster, wie es Excels `ZÄHLENWENNS` und `SUMMEWENNS` verstehen:
/// Groß- und Kleinschreibung spielen keine Rolle, `*` steht für beliebig
/// viele Zeichen, `?` für genau eines; `~` davor nimmt beiden die Sonderrolle.
/// Das Muster muss den ganzen Text treffen – „enthält“ heißt also `*Text*`.
///
/// Mit `ganzerText: false` genügt ein Treffer irgendwo im Text (siehe
/// [enthaeltMuster]).
RegExp suchmuster(String muster, {bool ganzerText = true}) {
  final ausdruck = StringBuffer(ganzerText ? '^' : '');
  for (var i = 0; i < muster.length; i++) {
    final zeichen = muster[i];
    if (zeichen == '~' && i + 1 < muster.length && '*?~'.contains(muster[i + 1])) {
      ausdruck.write(RegExp.escape(muster[++i]));
    } else if (zeichen == '*') {
      ausdruck.write('.*');
    } else if (zeichen == '?') {
      ausdruck.write('.');
    } else {
      ausdruck.write(RegExp.escape(zeichen));
    }
  }
  if (ganzerText) ausdruck.write(r'$');
  return RegExp(ausdruck.toString(), caseSensitive: false, dotAll: true);
}

/// Ob [muster] irgendwo in [text] vorkommt – Excels `ISTZAHL(SUCHEN(muster; text))`:
/// ohne Rücksicht auf Groß- und Kleinschreibung und mit denselben Platzhaltern
/// wie [suchmuster]. Ein leeres Muster kommt wie in Excel in jedem Text vor.
bool enthaeltMuster(String text, String muster) =>
    suchmuster(muster, ganzerText: false).hasMatch(text);
