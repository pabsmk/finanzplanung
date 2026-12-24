/// „a“, „a und b“, „a, b und c“.
String aufzaehlung(List<String> teile) => switch (teile) {
      [] => '',
      [final einziger] => einziger,
      [...final vordere, final letzter] => '${vordere.join(', ')} und $letzter',
    };
