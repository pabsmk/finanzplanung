import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../domain/zuschuesse/bewilligung.dart';
import '../../domain/zuschuesse/wohngeld.dart';
import '../../domain/zuschuesse/wohngeldregeln.dart';
import '../../domain/zuschuesse/wohngeldstand.dart';
import '../../domain/zuschuesse/zuschuesse.dart';
import '../design/tokens.dart';
import '../einstellungen/einstellungen_anbieter.dart';
import '../widgets/datentabelle.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/kennzahlkarte.dart';
import '../widgets/modulkopf.dart';
import '../widgets/personentabelle.dart';
import '../widgets/planjahrfehler.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import '../widgets/tabellenkopf.dart';
import '../widgets/wertetabelle.dart';
import '../zaehler/nebenkosten_dialoge.dart' show nichtGespeichert;
import 'bewilligungen_anbieter.dart';
import 'bewilligungskarte.dart';
import 'zuschuesse_anbieter.dart';
import 'zuschuesse_dialoge.dart';

enum _Bereich {
  check('Check'),
  wohngeld('Wohngeld'),
  einkommen('Einkommen');

  const _Bereich(this.bezeichnung);
  final String bezeichnung;
}

/// Kurzer Name einer Leistung für die Oberfläche.
String leistungText(Leistung leistung) => switch (leistung) {
      Leistung.bildungTeilhabe => 'Bildung & Teilhabe',
      Leistung.entlastungsbetrag => 'Entlastungsbetrag Alleinerziehende',
      Leistung.heizungstausch => 'Heizungstausch (KfW, BAFA)',
      Leistung.sanierung => 'Steuerbonus Sanierung (§ 35c EStG)',
      Leistung.sozialtarife => 'Sozialtarife',
      _ => leistung.bezeichnung,
    };

/// Status einer Leistung in Worten; „entfällt“, wo sie den Haushalt nicht betrifft.
String zuschussstatusText(Zuschusszeile zeile) =>
    zeile.status == Zuschussstatus.entfaellt && zeile.text == '–' ? 'entfällt' : zeile.text;

/// Farbe des Status; `null` für Leistungen, die entfallen.
StatusTyp? _statusTyp(Zuschussstatus status) => switch (status) {
      Zuschussstatus.anspruch || Zuschussstatus.bezogen => StatusTyp.positiv,
      Zuschussstatus.moeglich => StatusTyp.info,
      Zuschussstatus.nein || Zuschussstatus.automatisch => StatusTyp.neutral,
      Zuschussstatus.entfaellt => null,
    };

String _jaNein(bool wert) => wert ? 'Ja' : 'Nein';

/// Ein Abzug mit Minuszeichen; 0 bleibt ohne.
String _abzug(double betrag) => euro(betrag == 0 ? 0 : -betrag);

/// „1 Kind“, „2 Kinder“.
String _anzahl(int anzahl, String einzahl, String mehrzahl) =>
    '$anzahl ${anzahl == 1 ? einzahl : mehrzahl}';

/// „A“, „A und B“, „A, B und C“.
String _aufzaehlung(List<String> teile) => teile.length < 2
    ? teile.join()
    : '${teile.sublist(0, teile.length - 1).join(', ')} und ${teile.last}';

/// Baut die Texte und Zeilen des Moduls aus der Prüfung.
class _Zeilen {
  const _Zeilen(this.u);

  final Zuschussuebersicht u;

  Zuschusspruefung get p => u.pruefung;

  double _p(String schluessel) => p.parameter.wert(schluessel);

  /// Was unter dem Namen der Leistung steht: zuerst, was zu ihr oder zu einer
  /// anderen bewilligt ist, sonst wo es sie gibt und was für sie gilt.
  String voraussetzung(Zuschusszeile zeile) =>
      _ausBescheid(zeile) ??
      _nebenAnderer(zeile) ??
      _ausLage(zeile) ??
      _leistungstext(zeile.leistung);

  /// Zum laufenden oder künftigen Bescheid der Leistung selbst.
  String? _ausBescheid(Zuschusszeile zeile) {
    final bescheid = zeile.bescheid;
    if (bescheid == null || !bescheid.bewilligt) return null;
    final eingetragen = bescheid.monat != null;
    final schaetzung = zeile.schaetzung;
    final geschaetzt =
        schaetzung == null || !schaetzung.status.zusaetzlich ? 0.0 : schaetzung.monat ?? 0;
    if (zeile.leistung == Leistung.wohngeld &&
        bescheid.stand == Bescheidstand.laeuft &&
        bescheid.vor2027 &&
        p.regeln.neu) {
      final betrag = !eingetragen
          ? 'Kein Betrag eingetragen'
          : geschaetzt > 0
              ? 'Betrag laut Bescheid, geschätzt ${euro(geschaetzt)}'
              : 'Betrag laut Bescheid';
      return '$betrag. Ein Bescheid von vor 2027 gilt grundsätzlich weiter.';
    }
    final betrag = eingetragen ? 'Betrag laut Bescheid' : 'Kein Betrag eingetragen';
    if (geschaetzt > 0) return '$betrag; die App schätzt ${euro(geschaetzt)} im Monat.';
    return '$betrag; die App schätzt derzeit ${eingetragen ? 'keinen Betrag' : 'auch keinen'}.';
  }

  /// Zu einer anderen Leistung, neben der es diese in der Regel nicht gibt.
  static String? _nebenAnderer(Zuschusszeile zeile) {
    String bewilligt(String name) {
      final ab = zeile.hinweisAb;
      return '$name ist ${ab == null ? '' : 'ab ${datumText(ab)} '}bewilligt. '
          'Beides zusammen gibt es in der Regel nicht.';
    }

    const nurEine = 'In der Regel nur eine der beiden Leistungen; ';
    return switch (zeile.hinweis) {
      null => null,
      Zeilenhinweis.grundsicherungsgeldLaeuft ||
      Zeilenhinweis.grundsicherungsgeldKuenftig =>
        bewilligt('Grundsicherungsgeld'),
      Zeilenhinweis.grundsicherungLaeuft ||
      Zeilenhinweis.grundsicherungKuenftig =>
        bewilligt('Grundsicherung'),
      Zeilenhinweis.wohngeldLaeuft || Zeilenhinweis.wohngeldKuenftig => bewilligt('Wohngeld'),
      Zeilenhinweis.entwederOderGezaehlt => '${nurEine}gezählt ist diese, weil sie höher ist.',
      Zeilenhinweis.entwederOderNichtGezaehlt =>
        '${nurEine}gezählt ist die andere, weil sie höher ist.',
      Zeilenhinweis.entwederOderGleich =>
        '${nurEine}beide sind gleich hoch, gezählt ist eine davon.',
    };
  }

  /// Zu einem Antrag oder Bescheid, nach dem im Planjahr noch nichts bewilligt
  /// ist: was die App schätzt, denn der Status nennt nur den Antrag.
  String? _ausLage(Zuschusszeile zeile) {
    final bescheid = zeile.bescheid;
    if (bescheid == null) return null;
    if (bescheid.stand == Bescheidstand.endetVorher) {
      return 'Für ${u.jahr} ist kein Bescheid eingetragen; gezeigt ist die Schätzung.';
    }
    final schaetzung = zeile.schaetzung ?? zeile;
    final (stelle, ohneSchaetzung) = switch (zeile.leistung) {
      Leistung.wohngeld => (
          'Wohngeldstelle der Gemeinde',
          'Für die Schätzung fehlen die Wohnkosten',
        ),
      Leistung.kinderzuschlag => ('Familienkasse', 'Die App schätzt dafür keinen Betrag'),
      _ => ('Sozialamt', 'Die App schätzt dafür keinen Betrag'),
    };
    return switch (schaetzung.status) {
      Zuschussstatus.entfaellt => '$ohneSchaetzung. $stelle',
      Zuschussstatus.moeglich when zeile.leistung != Leistung.wohngeld =>
        'Schätzung der App: möglich. $stelle',
      _ => 'Schätzung der App: ${schaetzung.text}. $stelle',
    };
  }

  /// Zum Kindergeld: woran die App es erkennt und, solange der Betrag des
  /// Planjahres noch nicht beschlossen ist, beide Beträge.
  String get _kindergeld {
    final erfasst = p.kinder == 0 || p.grundlagen.kindergeldErfasst;
    final geltend = p.kinder == 0 ? null : u.geltendesKindergeld;
    if (geltend == null) {
      return erfasst
          ? 'Familienkasse; bis 18 Jahre, in Ausbildung bis 25 Jahre'
          : 'Familienkasse; erkannt am Wort „Kindergeld“ in der Bezeichnung der Einnahme';
    }
    final geplant = euroGanz(_p('P_KiG'));
    return erfasst
        ? 'Familienkasse; gerechnet mit geplanten $geplant, beschlossen sind '
            '${euroGanz(geltend)}'
        : 'Familienkasse; gesucht ist „Kindergeld“ in der Einnahme; $geplant geplant, '
            '${euroGanz(geltend)} beschlossen';
  }

  /// Wo es die Leistung gibt und was für sie gilt.
  String _leistungstext(Leistung leistung) => switch (leistung) {
        Leistung.wohngeld => p.eigenheim
            ? 'Lastenzuschuss für selbst genutztes Eigentum – Wohngeldstelle der Gemeinde'
            : 'Wohngeldstelle der Gemeinde; in der Regel nicht neben Grundsicherung oder '
                'Grundsicherungsgeld',
        Leistung.kindergeld => _kindergeld,
        Leistung.kinderzuschlag =>
          'Familienkasse; Antrag für 6 Monate, grundsätzlich keine Rückwirkung',
        Leistung.bildungTeilhabe => 'Schulbedarf, Mittagessen, Ausflüge, Nachhilfe, '
            'Kita-Gebühren – Kommune oder Jobcenter',
        Leistung.riester when p.parameter.jahr >= riesterNeuAb && p.grundlagen.arbeitnehmer > 0 =>
          _riesterAb2027,
        Leistung.riester => '${euroGanz(_p('P_RiesterGrund'))} je Förderberechtigtem und '
            '${euroGanz(_p('P_RiesterKind'))} je Kind; Eigenbeitrag 4 % vom Vorjahresbrutto',
        Leistung.sparzulage => 'VL über den Arbeitgeber: '
            'Fonds ${prozent(_p('P_VLFonds'))} von ${euroGanz(p.fondsHoechstbetrag)}, '
            'Bausparen ${prozent(_p('P_VLBau'))} von ${euroGanz(_p('P_VLMax'))}; '
            'Antrag beim Finanzamt',
        Leistung.wohnungsbaupraemie =>
          '${prozent(_p('P_WoPSatz'))} auf bis zu ${euroGanz(_p('P_WoPMax'))} '
              'eigene Bauspareinzahlung je Person; Antrag über die Bausparkasse',
        Leistung.entlastungsbetrag =>
          'Freibetrag, kein Zuschuss – mindert das zu versteuernde Einkommen',
        Leistung.grundsicherung =>
          'Sozialamt; in der Regel nicht neben Wohngeld, Vermögen wird angerechnet',
        Leistung.grundrentenzuschlag =>
          'prüft die Rentenversicherung von sich aus (ab 33 Beitragsjahren)',
        Leistung.rundfunkbeitrag =>
          'Beitragsservice; nicht bei reinem Wohngeld (dort gegebenenfalls Härtefall)',
        Leistung.heizungstausch =>
          'Förderprogramme für Eigentümer; Konditionen ändern sich häufig',
        Leistung.sanierung =>
          '20 % der Kosten über 3 Jahre, höchstens 40.000 €; nicht zusammen mit KfW-Förderung',
        Leistung.sozialtarife =>
          'Sozialticket, Stromspar-Check, Kultur – oft mit Wohngeld- oder KiZ-Bescheid',
      };

  /// Ab 2027 hängt die Förderung am Alter des Vertrags, siehe
  /// [Zuschussgrundlagen.riesterjahre].
  String get _riesterAb2027 {
    final grund = euroGanz(_p('P_RiesterGrund'));
    final kind = euroGanz(_p('P_RiesterKind'));
    final neu = euroGanz(riesterNeuGrundzulage);
    final neuKind = euroGanz(riesterNeuKinderzulage);
    final jahre = p.grundlagen.riesterjahre;
    if (jahre.isEmpty) {
      return 'Bis zu $neu und $neuKind je Kind, abhängig vom Eigenbeitrag; '
          'ab 120 € Eigenbeitrag im Jahr';
    }
    return jahre.any((jahr) => jahr < riesterNeuAb)
        ? 'Höchstens $grund, je Kind $kind (geboren vor 2008: 185 €); '
            'voll ab 4 % Eigenbeitrag abzüglich Zulagen'
        : 'Höchstens $grund (Vertrag von vor 2027) oder $neu (Vertrag ab 2027), '
            'je Kind höchstens $neuKind';
  }

  /// Leistungen, die im Monat zusätzlich möglich sind.
  List<Zuschusszeile> get zusaetzliche => [
        for (final z in p.zeilen)
          if (z.zusaetzlich > 0) z,
      ];

  /// Was hinter dem Namen einer Leistung steht, die nur einen Betrag im Jahr
  /// nennt. Sie ist keine laufende Einnahme und fehlt unter [zusaetzliche].
  String _jahresbetrag(Zuschusszeile zeile) => 'höchstens ${euro(zeile.jahr!)} im Jahr, '
      '${zeile.leistung == Leistung.riester ? 'abhängig vom Eigenbeitrag' : 'meist erst nach der '
          'Sperrfrist ausgezahlt'}';

  /// Der Zusatz zur Kennzahl, wenn im Monat nichts zusätzlich möglich ist.
  String get ohneMonatsbetrag {
    final namen = [
      for (final z in p.jahresleistungen)
        z.leistung == Leistung.riester ? 'Riester' : 'Sparzulage',
    ];
    return namen.isEmpty
        ? 'derzeit keine weitere Leistung'
        : '${_aufzaehlung(namen)} nur als Jahresbetrag';
  }

  /// Der Zusatz zur Kennzahl von Wohngeld oder Kinderzuschlag. Die Zahl darüber
  /// ist immer die Schätzung, auch wenn die Leistung schon bewilligt ist.
  String kennzahlzusatz(Leistung leistung) {
    final zeile = p.zeile(leistung);
    final bescheid = zeile.bescheid;
    if (bescheid != null && bescheid.bewilligt) {
      final tag = datumText(bescheid.datum!);
      return switch (bescheid) {
        Zeilenbescheid(stand: Bescheidstand.kuenftig) => 'Schätzung; bewilligt ab $tag',
        Zeilenbescheid(monat: final monat?) => 'Schätzung; bewilligt sind ${euro(monat)}',
        _ => 'Schätzung; bewilligt bis $tag',
      };
    }
    if (zeile.hinweis
        case Zeilenhinweis.grundsicherungsgeldLaeuft || Zeilenhinweis.grundsicherungLaeuft) {
      return 'in der Regel nicht neben Grundsicherung';
    }
    if (leistung == Leistung.wohngeld && p.entwederOder) {
      return 'entweder – oder mit Grundsicherung';
    }
    final schaetzung = zeile.schaetzung ?? zeile;
    final status = leistung == Leistung.kinderzuschlag &&
            schaetzung.status == Zuschussstatus.entfaellt
        ? 'kein Kind mit Kindergeld'
        : schaetzung.text;
    return bescheid?.stand == Bescheidstand.beantragt ? '$status · beantragt' : status;
  }

  /// „Bewilligt: Wohngeld, 180,00 € im Monat. “ – leer, wenn kein Bescheid läuft.
  /// Fehlt ein Betrag, steht keine Summe da.
  String get _bewilligt {
    final laufende = p.laufende;
    if (laufende.isEmpty) return '';
    final namen = _aufzaehlung([
      for (final (art, _) in laufende)
        art == Bewilligungsart.wohngeld && p.eigenheim ? 'Lastenzuschuss' : art.kurz,
    ]);
    final betraege = [for (final (_, bescheid) in laufende) ?bescheid.monat];
    if (betraege.length < laufende.length) return 'Bewilligt: $namen. ';
    final summe = euro(betraege.fold(0, (summe, betrag) => summe + betrag));
    return 'Bewilligt: $namen, ${betraege.length > 1 ? 'zusammen ' : ''}$summe im Monat. ';
  }

  /// Der Hinweis unter den Kennzahlen: was bewilligt ist, was fehlt oder was die
  /// Prüfung ergibt.
  (StatusTyp, String) get hinweis {
    final laeuft = p.laufende.isNotEmpty;
    final vorweg = u.bewilligungenUnlesbar
        ? 'Die Bewilligungen ließen sich nicht lesen; gezeigt ist nur die Schätzung. '
        : _bewilligt;
    (StatusTyp, String) mit(StatusTyp typ, String text) =>
        (u.bewilligungenUnlesbar ? StatusTyp.warnung : typ, '$vorweg$text');

    if (!p.hatEinkommen) {
      return laeuft
          ? mit(
              StatusTyp.info,
              'Für die Schätzung fehlt das Einkommen – Lohn und Renten im Modul Steuer eintragen.',
            )
          : mit(
              StatusTyp.warnung,
              'Noch kein Einkommen erfasst – Lohn und Renten im Modul Steuer eintragen.',
            );
    }
    if (p.wohngeld.status == Wohngeldstatus.ohneWohnkosten) {
      return mit(
        StatusTyp.info,
        'Für das Wohngeld fehlen die Wohnkosten – im Bereich Wohngeld unter '
        '„Wohnung ändern“ eintragen.',
      );
    }
    final positiv = laeuft || p.zeile(Leistung.wohngeld).zusaetzlich > 0;
    return mit(positiv ? StatusTyp.positiv : StatusTyp.info, _ergebnis);
  }

  /// Was zusätzlich möglich ist, im Monat und im Jahr.
  String get _ergebnis {
    final moeglich = zusaetzliche;
    String imJahr(String trenner) => [
          for (final z in p.jahresleistungen)
            '${leistungText(z.leistung)}$trenner ${_jahresbetrag(z)}',
        ].join('; ');
    if (moeglich.isEmpty) {
      return p.jahresleistungen.isEmpty
          ? 'Derzeit ist keine weitere Leistung möglich.'
          : 'Zusätzlich möglich: ${imJahr(',')}.';
    }
    final namen = _aufzaehlung([for (final z in moeglich) leistungText(z.leistung)]);
    return 'Zusätzlich möglich: $namen – zusammen ${euro(p.zusaetzlichMoeglich)} im Monat.'
        '${p.jahresleistungen.isEmpty ? '' : ' Dazu ${imJahr(':')}.'}'
        '${p.entwederOder ? ' Wohngeld und Grundsicherung schließen sich in der Regel aus; '
            'gezählt ist nur eine der beiden.' : ''}';
  }

  /// Was nach den neuen Regeln einmal zu prüfen ist.
  static String pruefbandText(Wohngeldpruefung pruefung) =>
      'Die Mietenstufen wurden zum 01.01.2027 neu festgelegt. Eingetragen ist Stufe '
      '${pruefung.mietenstufe}. '
      '${pruefung.freibetrag ? 'Der Freibetrag für schwerbehinderte Haushaltsmitglieder gilt '
          'jetzt bei einem Grad der Behinderung von 100 oder ab Pflegegrad 3. Bitte prüfe beide '
          'Angaben.' : 'Bitte prüfe die Stufe deiner Gemeinde.'} '
      'Ändern kannst du sie im Bereich „Wohngeld“.';

  /// Die Fußnote der Check-Liste.
  String get fussnote {
    final neu = p.regeln.neu;
    return 'Orientierung – ${neu ? 'beim Wohngeld nach den Regeln ab 2027; ' : ''}verbindlich '
        'entscheidet die zuständige Stelle. Wohngeld und Grundsicherung schließen sich in der '
        'Regel aus, Wohngeld und Kinderzuschlag nicht. Vermögen prüft die App nicht'
        '${neu ? '; bei mehr als ${euroGanz(60000)} (erste Person, ${euroGanz(30000)} je weitere) '
            'entfällt Wohngeld meist' : ''}. '
        '${p.zeile(Leistung.kinderzuschlag).zusaetzlich > 0 ? 'Der Kinderzuschlag setzt '
            'grundsätzlich voraus, dass die Familie damit und mit Wohngeld ohne '
            'Grundsicherungsgeld auskommt; das prüft die App nicht. ' : ''}'
        'Offizielle Rechner: Wohngeldrechner des Bundesbauministeriums, KiZ-Lotse der '
        'Familienkasse.';
  }

  /// Das Wohngeld mit dem geplanten Pauschbetrag, solange der nicht beschlossen
  /// ist und etwas anderes ergibt. Es steht nur in diesem Satz: Gerechnet wird
  /// überall mit dem geltenden.
  String? get wohngeldVorlaeufigText {
    final vorlaeufig = p.vorlaeufigesWohngeld;
    if (vorlaeufig == null) return null;
    return 'Die App rechnet mit dem geltenden Pauschbetrag für Werbungskosten, '
        '${euroGanz(p.regeln.pauschbetrag)}. Mit den geplanten '
        '${euroGanz(vorlaeufig.pauschbetrag)} läge die Schätzung unter „Aktuell“ bei rund '
        '${euroGanz(vorlaeufig.betrag)} statt ${euroGanz(p.wohngeld.betrag)} im Monat – '
        'vorläufig, das Gesetz ist noch nicht beschlossen.';
  }

  /// Unter der Einkommenstabelle: warum die Werbungskosten ab 2027 andere sind
  /// als in der Steuerschätzung.
  String? get werbungskostenText {
    if (!p.regeln.neu) return null;
    return 'Beim Wohngeld zählt ab 2027 nur noch der Pauschbetrag, auch wenn deine '
        'Werbungskosten höher sind.'
        '${p.pauschbetragWeichtAb ? ' Die Steuerschätzung rechnet schon mit dem geplanten '
            'Pauschbetrag von ${euroGanz(p.regeln.vorlaeufigerPauschbetrag!)} oder mit deinen '
            'höheren Werbungskosten.' : ''}';
  }

  /// Unter der Hilfsrechnung, solange der Höchstbetrag 2027 noch offen ist.
  String? get kinderzuschlagText => u.jahr == 2027 &&
          p.kinder > 0 &&
          u.parameter.zuletztBeschlossen.containsKey('P_KiZMax')
      ? 'Der Höchstbetrag 2027 beim Kinderzuschlag ist noch nicht bekannt gegeben. Die App '
          'rechnet mit ${euroGanz(_p('P_KiZMax'))}, weniger wird es nach geltendem Recht nicht.'
      : null;

  Wertezeile _beide(
    String position,
    String Function(Wohngeld wohngeld) wert, {
    String hinweis = '',
    bool summe = false,
  }) =>
      Wertezeile(position, [wert(p.wohngeld), wert(p.szenario)], hinweis: hinweis, summe: summe);

  List<Wertezeile> get wohngeld => [
        _beide(
          'Haushaltsmitglieder',
          (w) => '${w.haushaltsmitglieder}',
          hinweis: 'heute: ${_anzahl(p.eingaben.erwachsene, 'Erwachsener', 'Erwachsene')} und '
              '${_anzahl(p.kinder, 'Kind', 'Kinder')}',
        ),
        _beide(
          'Mietenstufe',
          (w) => w.mietenstufe,
          hinweis: 'des Wohnorts – gilt auch für das Szenario',
        ),
        _beide('Wohnsituation', (w) => w.wohnform, hinweis: 'Eigenheim: Lastenzuschuss'),
        _beide(
          'Miete bzw. Belastung',
          (w) => euro(w.miete),
          hinweis: 'Bruttokaltmiete · Eigenheim: Belastung',
        ),
        _beide(
          'Monatliches Gesamteinkommen (Y)',
          (w) => euro(w.einkommen),
          hinweis: p.szenarioAusRenten
              ? 'Szenario: nur die Renten, ${prozent(_p('P_WoGAbzug'))} Abzug'
              : 'Szenario: eigene Annahme',
        ),
        _beide(
          'Höchstbetrag (Anlage 1 WoGG)',
          (w) => euro(w.hoechstbetrag),
          hinweis: 'nach Haushaltsgröße und Mietenstufe',
        ),
        _beide(
          '+ Klimakomponente',
          (w) => euro(w.klimakomponente),
          hinweis: p.regeln.neu ? 'Anlage 1 zu § 12 Abs. 1 WoGG' : '§ 12 Abs. 7 WoGG',
        ),
        _beide(
          '+ Entlastung Heizkosten',
          (w) => euro(w.heizkosten),
          hinweis: '§ 12 Abs. 6 WoGG – wird immer addiert',
        ),
        _beide(
          'Zu berücksichtigende Miete (M)',
          (w) => euro(w.m),
          hinweis: 'Miete bis Höchstbetrag und Klima, plus Heizkosten',
        ),
        _beide(
          'Angesetztes Einkommen (Y)',
          (w) => euro(w.y),
          hinweis: 'mindestens der Wert nach Anlage 3 WoGG',
        ),
        _beide(
          'Wohngeld pro Monat',
          (w) => euro(w.betrag),
          hinweis: '${zahlKurz(_p('P_WoGFaktor'))} × (M − (a + b·M + c·Y) · Y), '
              'ab ${euroGanz(_p('P_WoGMin'))}'
              '${p.regeln.neu ? ', höchstens Miete plus Entlastungen' : ''}',
          summe: true,
        ),
        _beide(
          'Einkommensgrenze',
          (w) => euro(w.einkommensgrenze),
          hinweis: 'bis dahin gibt es mindestens ${euroGanz(_p('P_WoGMin'))} Wohngeld',
        ),
        _beide(
          'Status',
          (w) => w.status.bezeichnung,
          hinweis: 'Antrag bei der Wohngeldstelle – gilt ab Antragsmonat',
          summe: true,
        ),
      ];

  List<(String, String)> get haushalt => [
        ('Erwachsene im Haushalt', '${p.eingaben.erwachsene}'),
        ('Kinder mit Kindergeld', '${p.kinder} · aus der Steuer'),
        ('Haushaltsmitglieder', '${p.haushaltsmitglieder}'),
        ('Alleinerziehend', _jaNein(p.eingaben.alleinerziehend)),
        ('Schwerbehinderte Haushaltsmitglieder', '${p.eingaben.schwerbehinderte}'),
        ('Gezahlter Unterhalt im Jahr', euro(p.eingaben.unterhalt)),
        ('Freibetrag Grundrentenzeiten im Jahr', euro(p.eingaben.freibetragGrundrente)),
        ('Sonstige Einkünfte ${u.namen.$1} im Jahr', euro(p.eingaben.sonstigeEinkuenfte1)),
        ('Sonstige Einkünfte ${u.namen.$2} im Jahr', euro(p.eingaben.sonstigeEinkuenfte2)),
      ];

  List<(String, String)> get wohnung {
    final herkunft = p.kapitaldienstAusKrediten ? 'aus den Krediten' : 'von Hand';
    return [
      ('Mietenstufe des Wohnorts', p.wohngeld.mietenstufe),
      ('Wohnsituation', p.eingaben.wohnform),
      ('Bruttokaltmiete im Monat', euro(p.eingaben.bruttokaltmiete)),
      ('Heiz- und Warmwasserkosten im Monat', euro(p.eingaben.heizkosten)),
      ('Wohnfläche Eigenheim', '${zahlKurz(p.eingaben.wohnflaeche)} m²'),
      ('Zinsen Baufinanzierung im Monat', '${euro(p.zinsen)} · $herkunft'),
      ('Tilgung Baufinanzierung im Monat', '${euro(p.tilgung)} · $herkunft'),
      ('Grundsteuer im Jahr', euro(p.eingaben.grundsteuer)),
      ('Verwaltungskosten im Monat', euro(p.eingaben.verwaltungskosten)),
      ('Kalte Nebenkosten im Monat', euro(p.eingaben.kalteNebenkosten)),
      ('Pauschale Instandhaltung im Monat', euro(p.pauschale)),
      ('Belastung im Monat (Lastenzuschuss)', euro(p.belastung)),
    ];
  }

  /// Beträge beider Personen und ihre Summe.
  Personenzeile _betraege(
    String position,
    double Function(Wohngeldeinkommen person) wert, {
    String hinweis = '',
    bool summe = false,
    bool abzug = false,
  }) {
    String text(double betrag) => abzug ? _abzug(betrag) : euro(betrag);
    return Personenzeile(
      position,
      person1: text(wert(p.person1)),
      person2: text(wert(p.person2)),
      haushalt: text(p.summe(wert)),
      hinweis: hinweis,
      summe: summe,
    );
  }

  /// Angaben je Person ohne Summe.
  Personenzeile _jePerson(
    String position,
    String Function(Wohngeldeinkommen person) wert, {
    String hinweis = '',
  }) =>
      Personenzeile(position, person1: wert(p.person1), person2: wert(p.person2), hinweis: hinweis);

  List<Personenzeile> get einkommen => [
        _betraege(
          'Bruttoarbeitslohn',
          (e) => e.bruttolohn,
          hinweis: 'einschließlich steuerfreier Aktivrente',
        ),
        _betraege(
          '– Werbungskosten',
          (e) => e.werbungskosten,
          hinweis: p.regeln.neu
              ? 'je Person höchstens der '
                  '${p.regeln.vorlaeufigerPauschbetrag == null ? '' : 'geltende '}Pauschbetrag '
                  'von ${euroGanz(p.regeln.pauschbetrag)}'
              : 'mindestens der Arbeitnehmer-Pauschbetrag',
          abzug: true,
        ),
        _betraege(
          'Renten brutto',
          (e) => e.renten,
          hinweis: 'volle Rente, nicht nur der Besteuerungsanteil',
        ),
        _betraege(
          '– Werbungskosten Rente',
          (e) => e.werbungskostenRente,
          hinweis: 'Pauschbetrag',
          abzug: true,
        ),
        _betraege(
          'Sonstige Einkünfte',
          (e) => e.sonstige,
          hinweis: 'z. B. erhaltener Unterhalt, Elterngeld',
        ),
        _betraege('Summe', (e) => e.summe, summe: true),
        _jePerson(
          'Steuern vom Einkommen',
          (e) => _jaNein(e.zahltSteuern),
          hinweis: 'je „Ja“ ${prozent(_p('P_WoGAbzug'))} Abzug (§ 16 WoGG)',
        ),
        _jePerson('Kranken- und Pflegeversicherung', (e) => _jaNein(e.zahltKrankenversicherung)),
        _jePerson(
          'Rentenversicherung',
          (e) => _jaNein(e.zahltRentenversicherung),
          hinweis: 'Rentner in der Regel „Nein“',
        ),
        _jePerson('Pauschalabzug', (e) => prozent(e.pauschalabzug)),
        _betraege(
          'Jahreseinkommen',
          (e) => e.jahreseinkommen,
          hinweis: 'Summe abzüglich Pauschalabzug',
        ),
        Personenzeile(
          '– Freibeträge und gezahlter Unterhalt',
          haushalt: _abzug(p.freibetraege),
          hinweis: '§§ 17, 17a, 18 WoGG',
        ),
        Personenzeile(
          'Monatliches Gesamteinkommen (Y)',
          haushalt: euro(p.gesamteinkommen),
          hinweis: 'ein Zwölftel des Jahreseinkommens',
          summe: true,
        ),
      ];

  List<Wertezeile> get hilfsrechnung => [
        Wertezeile(
          'Unterkunftskosten kalt',
          [euro(p.unterkunftskosten)],
          hinweis: 'Miete; beim Eigenheim Zinsen, Grundsteuer und Nebenkosten',
        ),
        Wertezeile(
          'Erwerbseinkommen der Eltern, brutto',
          [euro(p.erwerbseinkommen)],
          hinweis: 'Bruttoarbeitslohn beider Personen, ein Zwölftel',
        ),
        Wertezeile(
          'Nettoeinkommen der Eltern',
          [euro(p.grundlagen.nettoeinkommen)],
          hinweis:
              'aktive Einnahmen zum Stichtag: Gehalt, Nebeneinkommen, Rente und Kapitalerträge',
        ),
        Wertezeile(
          'Elternbedarf',
          [euro(p.elternbedarf)],
          hinweis: 'Regelbedarf und Anteil an den Wohnkosten nach Köpfen',
        ),
        Wertezeile(
          'Kinderzuschlag geschätzt',
          [euro(p.kinderzuschlag)],
          hinweis: 'höchstens ${euroGanz(_p('P_KiZMax'))} je Kind; '
              '${prozent(_p('P_KiZAnr'))} des Einkommens über dem Bedarf zählen',
          summe: true,
        ),
        Wertezeile(
          'Mindesteinkommen erreicht',
          [_jaNein(p.mindesteinkommenErreicht)],
          hinweis: 'Paare ${euroGanz(_p('P_KiZMinPaar'))}, Alleinerziehende '
              '${euroGanz(_p('P_KiZMinAllein'))} brutto im Monat',
        ),
        Wertezeile(
          'Bedarf Grundsicherung im Alter',
          [euro(p.bedarfGrundsicherung)],
          hinweis: 'Regelbedarf, Unterkunft und Heizung',
        ),
        Wertezeile(
          'Renten netto Haushalt',
          [euro(p.grundlagen.rentenNetto)],
          hinweis: 'aus dem Modul Rente, vor Steuern',
        ),
      ];
}

/// Modul Zuschüsse nach den Figma-Screens „Zuschüsse · …“: Check-Liste der
/// Leistungen, Wohngeld für heute und ein Szenario, Einkommen nach WoGG.
class ZuschuesseScreen extends ConsumerStatefulWidget {
  const ZuschuesseScreen({super.key, this.zurKarte = false});

  /// Rollt nach dem Öffnen einmal zur Karte „Bewilligte Leistungen“ – für den Weg
  /// aus einem Termin. Mit allen Hinweisen läge sie in einem kleinen Fenster sonst
  /// unter dem Rand.
  final bool zurKarte;

  @override
  ConsumerState<ZuschuesseScreen> createState() => _ZuschuesseScreenState();
}

class _ZuschuesseScreenState extends ConsumerState<ZuschuesseScreen> {
  _Bereich _bereich = _Bereich.check;
  final _karte = GlobalKey();

  /// Ob noch zur Karte zu rollen ist.
  late bool _hinrollen = widget.zurKarte;

  /// „Stimmt so“ schreibt gerade.
  bool _bestaetigt = false;

  void _haushaltBearbeiten(Zuschussuebersicht u) => showDialog<void>(
        context: context,
        builder: (_) => ZuschussHaushaltDialog(
          jahr: u.jahr,
          eingaben: u.pruefung.eingaben,
          namen: u.namen,
        ),
      );

  void _wohnungBearbeiten(Zuschussuebersicht u) => showDialog<void>(
        context: context,
        builder: (_) => ZuschussWohnungDialog(jahr: u.jahr, eingaben: u.pruefung.eingaben),
      );

  void _szenarioBearbeiten(Zuschussuebersicht u) => showDialog<void>(
        context: context,
        builder: (_) => WohngeldSzenarioDialog(
          eingaben: u.pruefung.eingaben,
          einkommenAusRenten: u.pruefung.szenarioEinkommenAusRenten,
        ),
      );

  /// Merkt sich, dass die Angaben zum Wohngeld geprüft sind.
  Future<void> _bestaetigen(Wohngeldpruefung gezeigt) async {
    if (_bestaetigt) return;
    setState(() => _bestaetigt = true);
    final melder = ScaffoldMessenger.of(context);
    try {
      final repository = ref.read(zuschuesseRepositoryProvider);
      final (:angaben, :planjahr) = await gespeicherterWohngeldstand(ref);
      // Bestätigt ist nur, was im Band stand; haben sich die Angaben inzwischen
      // geändert, nennt es gleich die neuen.
      if (planjahr != null &&
          planjahr >= wohngeldNeuregelungAb &&
          angaben != null &&
          geltendeMietenstufe(angaben.mietenstufe) == gezeigt.mietenstufe &&
          angaben.schwerbehinderte > 0 == gezeigt.freibetrag) {
        await repository.bestaetigeWohngeldangaben(planjahr);
      }
    } catch (fehler) {
      melder
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(nichtGespeichert(fehler))));
    } finally {
      if (mounted) setState(() => _bestaetigt = false);
    }
  }

  void _rolleZurKarte() {
    if (!_hinrollen) return;
    // Solange die Karte lädt, ist sie niedrig: Ohne Tabelle darunter käme sie nicht
    // bis nach oben.
    final inhalt = ref.watch(bewilligungsuebersichtProvider);
    if (!inhalt.hasValue && !inhalt.hasError) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ziel = _karte.currentContext;
      if (ziel == null || !_hinrollen) return;
      _hinrollen = false;
      Scrollable.ensureVisible(ziel);
    });
  }

  @override
  Widget build(BuildContext context) {
    final uebersicht = ref.watch(zuschussuebersichtProvider);
    if (uebersicht.error case final fehler?) {
      return _seite([
        _kopf(ref.watch(stichtagProvider)),
        const SizedBox(height: Mass.abstand24),
        if (fehler is PlanjahrUnlesbar)
          Planjahrfehler(fehler: fehler)
        else
          Text(
            'Die Zuschüsse konnten nicht geprüft werden: $fehler',
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: AppFarben.textPrimaer),
          ),
        const SizedBox(height: Mass.abstand24),
        // Die Karte braucht weder das Planjahr noch die Prüfung.
        Bewilligungskarte(key: _karte),
      ]);
    }
    if (!uebersicht.hasValue) return const Center(child: CircularProgressIndicator());
    return _seite(_inhalt(uebersicht.requireValue));
  }

  Widget _seite(List<Widget> kinder) {
    _rolleZurKarte();
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: kinder),
    );
  }

  /// Eine Fußzeile unter einer Tabelle.
  List<Widget> _fusszeile(String? text) => [
        if (text != null) ...[
          const SizedBox(height: Mass.abstand16),
          Text(
            text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer),
          ),
        ],
      ];

  Widget _kopf(DateTime stichtag) => Modulkopf(
        titel: 'Zuschüsse',
        untertitel: 'Wohngeld, Kinderzuschlag und weitere Leistungen – was für den Haushalt '
            'möglich ist. Stand ${datumText(stichtag)}.',
      );

  List<Widget> _inhalt(Zuschussuebersicht u) {
    final p = u.pruefung;
    final zeilen = _Zeilen(u);
    final (hinweisTyp, hinweisText) = zeilen.hinweis;
    final zusaetzliche = zeilen.zusaetzliche.length;
    const abstand = SizedBox(height: Mass.abstand24);

    return [
      _kopf(u.stichtag),
      abstand,
      // Bricht in einer Karte etwas um, bleiben alle gleich hoch.
      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, (bezeichnung, wert, zusatz)) in [
              (
                'Zusätzlich möglich im Monat',
                euro(p.zusaetzlichMoeglich),
                zusaetzliche > 0
                    ? '${euro(p.zusaetzlichMoeglich * 12)} im Jahr · '
                        '${_anzahl(zusaetzliche, 'Leistung', 'Leistungen')}'
                    : zeilen.ohneMonatsbetrag,
              ),
              (
                p.eigenheim ? 'Lastenzuschuss im Monat' : 'Wohngeld im Monat',
                euro(p.wohngeld.betrag),
                zeilen.kennzahlzusatz(Leistung.wohngeld),
              ),
              (
                'Gesamteinkommen nach WoGG',
                euro(p.gesamteinkommen),
                p.wohngeld.status == Wohngeldstatus.ohneWohnkosten
                    ? 'pro Monat, Haushalt'
                    : 'Wohngeld bis ${euro(p.wohngeld.einkommensgrenze)} im Monat',
              ),
              (
                'Kinderzuschlag im Monat',
                euro(p.kinderzuschlag),
                zeilen.kennzahlzusatz(Leistung.kinderzuschlag),
              ),
            ].indexed) ...[
              if (i > 0) const SizedBox(width: Mass.abstand16),
              Expanded(
                child: KpiKarte(
                  bezeichnung: bezeichnung,
                  wert: wert,
                  zusatz: zusatz,
                  umbrechen: true,
                ),
              ),
            ],
          ],
        ),
      ),
      abstand,
      Hinweisband(
        typ: hinweisTyp,
        text: hinweisText,
        // Der Stand der Wohngeldtabellen nur, wenn die Parameter selbst passen.
        zusatz: parameterZusatz(u.jahr, u.parameter) +
            (u.parameter.ohneStand == 0 ? ' · Wohngeld $wohngeldtabellenText' : ''),
      ),
      abstand,
      if (_bereich != _Bereich.einkommen && !wohngeldtabellenGelten(u.jahr)) ...[
        Hinweisband(
          typ: StatusTyp.info,
          text: 'Die Wohngeldtabellen der App haben den Stand $wohngeldtabellenText. Für '
              '${u.jahr} rechnet sie damit weiter – das Wohngeld ist hier nur eine grobe '
              'Orientierung. Genau rechnet der Wohngeldrechner des Bundesbauministeriums.',
        ),
        abstand,
      ],
      if (u.wohngeldpruefung case final pruefung? when _bereich != _Bereich.einkommen) ...[
        Hinweisband(
          typ: StatusTyp.info,
          text: _Zeilen.pruefbandText(pruefung),
          aktion: 'Stimmt so',
          onAktion: _bestaetigt ? null : () => _bestaetigen(pruefung),
        ),
        abstand,
      ],
      Wrap(
        spacing: Mass.abstand8,
        runSpacing: Mass.abstand8,
        children: [
          for (final bereich in _Bereich.values)
            AuswahlChip(
              text: bereich.bezeichnung,
              ausgewaehlt: bereich == _bereich,
              onTap: () => setState(() => _bereich = bereich),
            ),
        ],
      ),
      abstand,
      ...switch (_bereich) {
        _Bereich.check => [
            Bewilligungskarte(key: _karte),
            abstand,
            _Checktabelle(zeilen: zeilen),
            ..._fusszeile(zeilen.fussnote),
          ],
        _Bereich.wohngeld => [
            Wertetabelle(
              titel: 'Wohngeld nach § 19 WoGG',
              zusammenfassung: 'heute und nach eigenen Annahmen',
              hinweisbreite: 330,
              // „Monatliches Gesamteinkommen (Y)“ steht damit immer ganz da.
              mindestbreite: 1040,
              spalten: const [
                Wertespalte('Aktuell', breite: 180),
                Wertespalte('Szenario', breite: 180),
              ],
              zeilen: zeilen.wohngeld,
              aktionen: [('Szenario ändern', () => _szenarioBearbeiten(u))],
            ),
            ..._fusszeile(zeilen.wohngeldVorlaeufigText),
            abstand,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Kennzahlkarte(
                    titel: 'Haushalt',
                    zeilen: zeilen.haushalt,
                    umbrechen: true,
                    aktion: TextButton(
                      onPressed: () => _haushaltBearbeiten(u),
                      child: const Text('Haushalt ändern'),
                    ),
                  ),
                ),
                const SizedBox(width: Mass.abstand16),
                Expanded(
                  child: Kennzahlkarte(
                    titel: 'Wohnung',
                    zeilen: zeilen.wohnung,
                    umbrechen: true,
                    aktion: TextButton(
                      onPressed: () => _wohnungBearbeiten(u),
                      child: const Text('Wohnung ändern'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        _Bereich.einkommen => [
            if (u.person2NurImHaushalt) ...[
              Hinweisband(
                typ: StatusTyp.info,
                text: 'Für ${u.namen.$2} sind Lohn oder Renten erfasst. Wohngeld und '
                    'Kinderzuschlag rechnen sie mit, weil dort der Haushalt zählt. Riester, '
                    'Sparzulage und Wohnungsbauprämie rechnen nur mit ${u.namen.$1}.',
              ),
              abstand,
            ],
            Personentabelle(
              titel: 'Einkommen nach Wohngeldgesetz',
              zusammenfassung: 'pro Jahr · aus der Steuerschätzung ${u.jahr}',
              namen: u.namen,
              zeilen: zeilen.einkommen,
              aktionen: [('Haushalt ändern', () => _haushaltBearbeiten(u))],
            ),
            ..._fusszeile(zeilen.werbungskostenText),
            abstand,
            Wertetabelle(
              titel: 'Kinderzuschlag & Grundsicherung',
              zusammenfassung: 'grobe Hilfsrechnung · pro Monat',
              hinweisbreite: 440,
              spalten: const [Wertespalte('Wert', breite: 150)],
              zeilen: zeilen.hilfsrechnung,
            ),
            ..._fusszeile(zeilen.kinderzuschlagText),
          ],
      },
    ];
  }
}

/// Figma: „Tabelle · Zuschüsse & Leistungen – Check“ – je Leistung Status,
/// Betrag und was davon zusätzlich möglich ist.
class _Checktabelle extends StatelessWidget {
  const _Checktabelle({required this.zeilen});

  final _Zeilen zeilen;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final klein = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final pruefung = zeilen.p;
    final leistungen = pruefung.zeilen;
    final nurImJahr = pruefung.jahresleistungen.length;

    String betrag(Zuschusszeile z, double? wert) =>
        wert == null || z.status == Zuschussstatus.entfaellt ? '–' : euro(wert);

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 60,
      mindestbreite: 1030,
      hervorgehoben: (i) => i == leistungen.length,
      kopf: Tabellenkopf(
        'Zuschüsse & Leistungen – Check',
        '${_anzahl(leistungen.length, 'Leistung', 'Leistungen')} · '
            '${zeilen.zusaetzliche.length} zusätzlich möglich'
            '${nurImJahr == 0 ? '' : ', $nurImJahr nur als Jahresbetrag'}',
      ),
      spalten: const [
        Tabellenspalte('Leistung'),
        Tabellenspalte('Status', breite: 290),
        Tabellenspalte('pro Monat', breite: 100, rechts: true),
        Tabellenspalte('pro Jahr', breite: 110, rechts: true),
        Tabellenspalte('Zusätzlich im Monat', breite: 130, rechts: true),
      ],
      // Unter den Leistungen steht die Summe.
      zeilen: leistungen.length + 1,
      zellen: (context, i) {
        if (i == leistungen.length) {
          return [
            Text('Zusätzlich möglich pro Monat', style: betont),
            const SizedBox(),
            const SizedBox(),
            const SizedBox(),
            Text(euro(pruefung.zusaetzlichMoeglich), style: betont),
          ];
        }
        final z = leistungen[i];
        final typ = _statusTyp(z.status);
        return [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                leistungText(z.leistung),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: betont,
              ),
              Text(
                zeilen.voraussetzung(z),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: klein,
              ),
            ],
          ),
          if (typ == null)
            Text(zuschussstatusText(z), style: sekundaer)
          else
            StatusChip(typ: typ, text: zuschussstatusText(z)),
          Text(betrag(z, z.monat), style: normal),
          Text(betrag(z, z.jahr), style: normal),
          Text(z.zusaetzlich > 0 ? euro(z.zusaetzlich) : '–', style: betont),
        ];
      },
    );
  }
}
