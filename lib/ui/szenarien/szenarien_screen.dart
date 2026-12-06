import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/excel/runden.dart';
import '../../core/format.dart';
import '../../domain/szenarien/szenarien.dart';
import '../design/tokens.dart';
import '../widgets/datentabelle.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/kennzahlkarte.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import '../widgets/tabellenkopf.dart';
import 'szenarien_anbieter.dart';
import 'szenarien_dialoge.dart';

const _strich = '–';

/// Anteil als Prozentwert ohne überflüssige Nachkommastellen, z. B. `14,4 %`.
String _anteil(double anteil) => '${zahlKurz(round(anteil * 100, 4))} %';

/// Vollständiger Name eines Szenarios, z. B. `Jobverlust Markus`.
String szenariotitel(Szenarioart art, Szenarienuebersicht u) {
  final (name1, name2) = u.namen;
  final alter = u.rechnung.eingaben.annahmen.fruehesterRentenbeginn;
  return switch (art) {
    Szenarioart.basis => 'Basis (heute)',
    Szenarioart.jobverlust1 => 'Jobverlust $name1',
    Szenarioart.jobverlust2 => 'Jobverlust $name2',
    Szenarioart.rente63 => 'Rente mit $alter ($name1)',
    Szenarioart.zinsanstieg => 'Zinsanstieg Baufinanzierung',
    Szenarioart.eigenes => 'Eigenes Szenario',
  };
}

/// Der Name in zwei Zeilen für den Kopf der Tabelle.
(String, String) _spaltentitel(Szenarioart art, Szenarienuebersicht u) {
  final (name1, name2) = u.namen;
  final alter = u.rechnung.eingaben.annahmen.fruehesterRentenbeginn;
  return switch (art) {
    Szenarioart.basis => ('Basis', 'heute'),
    Szenarioart.jobverlust1 => ('Jobverlust', name1),
    Szenarioart.jobverlust2 => ('Jobverlust', name2),
    Szenarioart.rente63 => ('Rente mit $alter', name1),
    Szenarioart.zinsanstieg => ('Zinsanstieg', 'Baufinanzierung'),
    Szenarioart.eigenes => ('Eigenes', 'Szenario'),
  };
}

/// Die Annahme eines Szenarios in Kurzform (Szenarien!C5:H5).
String szenarioannahme(Szenarioart art, Szenarienuebersicht u) {
  final r = u.rechnung;
  final stressZins = r.grundlagen.stressZins;
  return switch (art) {
    Szenarioart.basis => 'Ø Plan ${u.planjahr}',
    Szenarioart.jobverlust1 || Szenarioart.jobverlust2 => '${_anteil(r.algSatz)} ALG I',
    Szenarioart.rente63 => 'Abschlag ${_anteil(r.abschlagPerson1)}',
    Szenarioart.zinsanstieg =>
      stressZins == null
          ? 'nicht aktiv'
          : 'Anschluss zu ${prozent(stressZins, nachkommastellen: 1)}',
    Szenarioart.eigenes => 'frei wählbar',
  };
}

/// Wie lange die Reserven reichen (Szenarien!C21).
String reichweiteText(Szenario s) {
  final monate = s.reichweite;
  if (monate == null) return 'dauerhaft';
  return s.aufgebraucht == null ? 'über 100 Jahre' : '${zahlEineStelle(monate)} Monate';
}

/// Kurzform der Bewertung für den Status-Chip (Szenarien!C23).
String bewertungText(Szenariobewertung bewertung) => switch (bewertung) {
      Szenariobewertung.tragbar => 'tragbar',
      Szenariobewertung.knapp => 'knapp',
      Szenariobewertung.defizitGedeckt => 'Defizit',
      Szenariobewertung.reserveKnapp => 'kritisch',
    };

StatusTyp _bewertungTyp(Szenariobewertung bewertung) => switch (bewertung) {
      Szenariobewertung.tragbar => StatusTyp.positiv,
      Szenariobewertung.knapp || Szenariobewertung.defizitGedeckt => StatusTyp.warnung,
      Szenariobewertung.reserveKnapp => StatusTyp.kritisch,
    };

/// Ein Betrag, der nur im Szenario vorkommt: 0 erscheint als Strich.
String _betrag(double wert, {bool vorzeichen = false}) {
  if (round(wert, 2) == 0) return _strich;
  return vorzeichen ? euroMitVorzeichen(wert) : euro(wert);
}

/// Betrag mit Vorzeichen; Rundungsreste zählen als null.
String _aenderung(double wert) => round(wert, 2) == 0 ? euro(0) : euroMitVorzeichen(wert);

String _szenarien(int anzahl) => anzahl == 1 ? '1 Szenario' : '$anzahl Szenarien';

/// Die Zeilen der Vergleichstabelle und der Karten.
class _Zeilen {
  _Zeilen(this.u);

  final Szenarienuebersicht u;

  Szenariorechnung get r => u.rechnung;

  /// Der Satz über der Tabelle.
  (StatusTyp, String) get hinweis {
    if (u.ohnePlan) {
      return (
        StatusTyp.info,
        'Noch kein Plan: Erst mit Einnahmen und Ausgaben zeigen die Szenarien, was sich ändert.',
      );
    }
    final alle = r.szenarien.length;
    final defizite = r.szenarien.where((s) => !s.tragbar).length;
    final kuerzeste = r.kuerzesteReichweite;
    if (kuerzeste != null) {
      final fuehrt = defizite == 1 ? 'führt' : 'führen';
      final kritisch = kuerzeste.bewertung == Szenariobewertung.reserveKnapp;
      return (
        kritisch ? StatusTyp.kritisch : StatusTyp.warnung,
        '$defizite von ${_szenarien(alle)} $fuehrt ins Defizit – die Reserven reichen '
            '${kritisch ? 'im schwächsten Fall nur' : 'mindestens'} ${reichweiteText(kuerzeste)}.',
      );
    }
    final knapp = r.szenarien.where((s) => s.bewertung == Szenariobewertung.knapp).length;
    if (knapp > 0) {
      return (
        StatusTyp.warnung,
        '$knapp von ${_szenarien(alle)} ${knapp == 1 ? 'ist' : 'sind'} knapp: '
            'Der Saldo liegt unter ${euroGanz(saldoKnapp)} im Monat.',
      );
    }
    return (
      StatusTyp.positiv,
      'Alle ${_szenarien(alle)} sind tragbar – der Saldo bleibt in jedem Fall positiv.',
    );
  }

  /// Zusatz der Kennzahl „Schwächstes Szenario“.
  String get schwaechstesZusatz {
    final s = r.schwaechstes;
    return s.art == Szenarioart.basis
        ? 'keines schwächer als heute'
        : '${szenariotitel(s.art, u)} · ${_aenderung(r.veraenderung(s))}';
  }

  /// Zusatz der Kennzahl „Kürzeste Reichweite“.
  String get reichweiteZusatz {
    final s = r.kuerzesteReichweite;
    if (s == null) return 'alle Szenarien tragbar';
    final titel = szenariotitel(s.art, u);
    final bis = s.aufgebraucht;
    return bis == null ? titel : '$titel · bis ${monatText(bis)}';
  }

  /// Bezeichnung und Werte je Szenario; `betont` hebt Summen hervor.
  late final List<({String position, List<String> werte, bool betont})> tabelle = [
    _zeile('Ø Einnahmen heute', (s) => euro(s.einnahmenHeute)),
    _zeile('– wegfallendes Einkommen', (s) => _betrag(s.wegfall)),
    _zeile('+ Ersatzeinkommen', (s) => _betrag(s.ersatz)),
    _zeile('Einnahmen im Szenario', (s) => euro(s.einnahmen), betont: true),
    _zeile('Ø Ausgaben heute', (s) => euro(s.ausgabenHeute)),
    _zeile('+ Mehr- / – Minderausgaben', (s) => _betrag(s.mehrausgaben, vorzeichen: true)),
    _zeile('Ausgaben im Szenario', (s) => euro(s.ausgaben), betont: true),
    _zeile('Saldo pro Monat', (s) => euro(s.saldo), betont: true),
    _zeile(
      'Veränderung ggü. heute',
      (s) => s.art == Szenarioart.basis ? _strich : _aenderung(r.veraenderung(s)),
    ),
    _zeile('Liquide Reserven', (s) => euro(s.reserven)),
    _zeile('Reserve reicht für', reichweiteText),
    _zeile('Reserve aufgebraucht ca.', (s) {
      final bis = s.aufgebraucht;
      return bis == null ? _strich : monatText(bis);
    }),
  ];

  ({String position, List<String> werte, bool betont}) _zeile(
    String position,
    String Function(Szenario s) wert, {
    bool betont = false,
  }) =>
      (position: position, werte: [for (final s in r.szenarien) wert(s)], betont: betont);

  List<(String, String)> get annahmen {
    final a = r.eingaben.annahmen;
    return [
      ('Arbeitslosengeld I ohne Kind', _anteil(a.algOhneKind)),
      ('Arbeitslosengeld I mit Kind', _anteil(a.algMitKind)),
      ('Rentenabschlag je Monat vorzeitig', _anteil(a.abschlagJeMonat)),
      ('Frühester Rentenbeginn', '${a.fruehesterRentenbeginn} Jahre'),
      (
        'Abschlag ${u.namen.$1} bei Rente mit ${a.fruehesterRentenbeginn}',
        _anteil(r.abschlagPerson1),
      ),
    ];
  }

  List<(String, String)> get jobverlustUndRente {
    final g = r.grundlagen;
    final e = r.eingaben;
    final (name1, name2) = u.namen;
    String gehalt(double wert) => wert == 0 ? 'nicht zugeordnet' : euro(wert);
    return [
      ('Gehalt $name1', gehalt(g.gehalt1)),
      ('Gehalt $name2', gehalt(g.gehalt2)),
      ('Netto-Rente $name1 vor Steuern', euro(g.renteNetto1)),
      ('Ausgaben bei Jobverlust $name1', _aenderung(e.mehrausgabenJobverlust1)),
      ('Ausgaben bei Jobverlust $name2', _aenderung(e.mehrausgabenJobverlust2)),
      (
        'Ausgaben bei Rente mit ${e.annahmen.fruehesterRentenbeginn}',
        _aenderung(e.mehrausgabenRente63),
      ),
    ];
  }

  List<(String, String)> get eigenes {
    final e = r.eingaben;
    return [
      ('Wegfallendes Einkommen', euro(e.eigenesWegfall)),
      ('Ersatzeinkommen', euro(e.eigenesErsatz)),
      ('Mehr- / Minderausgaben', _aenderung(e.eigenesMehrausgaben)),
    ];
  }

  String get fussnote {
    final (name1, name2) = u.namen;
    final alter = r.eingaben.annahmen.fruehesterRentenbeginn;
    // Heißt eine Person noch wie ihre Rolle, genügt die Rolle.
    final merkmal = name1 == 'Person 1' && name2 == 'Person 2'
        ? '„Person 1“ bzw. „Person 2“'
        : '„Person 1“ bzw. „Person 2“ oder den Namen der Person';
    return 'Gehalt: am Stichtag aktive Einnahmen der Kategorie „$kategorieGehalt“, deren '
        'Bezeichnung $merkmal enthält – beendete und künftige zählen nicht. '
        'Arbeitslosengeld I vereinfacht vom Netto gerechnet (tatsächlich vom pauschalierten '
        'Leistungsentgelt). Rente mit $alter: Netto-Rente vor Steuern abzüglich '
        'Abschlag – dauerhaft, auch nach der Regelaltersgrenze. Bewertung: knapp = Saldo unter '
        '${euroGanz(saldoKnapp)} · Defizit = Reserven reichen länger als ein Jahr · kritisch = '
        'Reserven reichen kein Jahr. Orientierung, keine Beratung.';
  }
}

/// Modul „Szenarien“: Was passiert mit dem monatlichen Saldo bei Jobverlust,
/// früher Rente oder steigenden Zinsen – und wie lange reichen die Reserven?
class SzenarienScreen extends ConsumerWidget {
  const SzenarienScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uebersicht = ref.watch(szenarienuebersichtProvider);
    if (uebersicht.hasError) {
      return Center(
        child: Text('Die Szenarien konnten nicht berechnet werden: ${uebersicht.error}'),
      );
    }
    if (!uebersicht.hasValue) return const Center(child: CircularProgressIndicator());

    final u = uebersicht.requireValue;
    final r = u.rechnung;
    final zeilen = _Zeilen(u);
    final (hinweisTyp, hinweisText) = zeilen.hinweis;
    final kuerzeste = r.kuerzesteReichweite;
    const abstand = SizedBox(height: Mass.abstand24);

    void oeffne(Widget dialog) => showDialog<void>(context: context, builder: (_) => dialog);
    Widget karte(String titel, List<(String, String)> werte, String aktion, Widget dialog) =>
        Expanded(
          child: Kennzahlkarte(
            titel: titel,
            zeilen: werte,
            aktion: TextButton(onPressed: () => oeffne(dialog), child: Text(aktion)),
          ),
        );

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Modulkopf(
            titel: 'Szenarien',
            untertitel: 'Was passiert mit dem monatlichen Saldo, wenn sich etwas ändert – '
                'und wie lange reichen die liquiden Reserven?',
          ),
          abstand,
          Row(
            children: [
              for (final (i, (bezeichnung, wert, zusatz)) in [
                ('Saldo heute', euro(r.basis.saldo), 'pro Monat · Ø Plan ${u.planjahr}'),
                ('Schwächstes Szenario', euro(r.schwaechstes.saldo), zeilen.schwaechstesZusatz),
                (
                  'Liquide Reserven',
                  euro(r.grundlagen.reserven),
                  'kurzfristig verfügbares Vermögen',
                ),
                (
                  'Kürzeste Reichweite',
                  kuerzeste == null ? 'dauerhaft' : reichweiteText(kuerzeste),
                  zeilen.reichweiteZusatz,
                ),
              ].indexed) ...[
                if (i > 0) const SizedBox(width: Mass.abstand16),
                Expanded(child: KpiKarte(bezeichnung: bezeichnung, wert: wert, zusatz: zusatz)),
              ],
            ],
          ),
          abstand,
          Hinweisband(
            typ: hinweisTyp,
            text: hinweisText,
            zusatz: 'Stand ${datumText(u.stichtag)}',
          ),
          abstand,
          _Vergleichstabelle(zeilen: zeilen),
          abstand,
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              karte(
                'Annahmen',
                zeilen.annahmen,
                'Annahmen ändern',
                SzenarioAnnahmenDialog(annahmen: r.eingaben.annahmen),
              ),
              const SizedBox(width: Mass.abstand16),
              karte(
                'Jobverlust & Rente',
                zeilen.jobverlustUndRente,
                'Ausgaben ändern',
                SzenarioAusgabenDialog(eingaben: r.eingaben, namen: u.namen),
              ),
              const SizedBox(width: Mass.abstand16),
              karte(
                'Eigenes Szenario',
                zeilen.eigenes,
                'Szenario ändern',
                EigenesSzenarioDialog(eingaben: r.eingaben),
              ),
            ],
          ),
          const SizedBox(height: Mass.abstand16),
          Text(
            zeilen.fussnote,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer),
          ),
        ],
      ),
    );
  }
}

/// Die Szenarien nebeneinander (Figma: „Tabelle · Szenarien im Vergleich“).
class _Vergleichstabelle extends StatelessWidget {
  const _Vergleichstabelle({required this.zeilen});

  final _Zeilen zeilen;

  /// Breite einer Szenario-Spalte.
  static const _breite = 136.0;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final klein = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final u = zeilen.u;
    final szenarien = u.rechnung.szenarien;
    final werte = zeilen.tabelle;
    // Über den Beträgen steht die Annahme, darunter die Bewertung.
    final bewertung = werte.length + 1;

    Widget wert(String zeichen, TextStyle? stil) =>
        Text(zeichen, maxLines: 1, overflow: TextOverflow.ellipsis, style: stil);

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 44,
      kopfhoehe: 56,
      mindestbreite: 1080,
      spaltenabstand: Mass.abstand12,
      hervorgehoben: (i) => i > 0 && i < bewertung && werte[i - 1].position == 'Saldo pro Monat',
      kopf: Tabellenkopf('Szenarien im Vergleich', 'pro Monat · Ø Plan ${u.planjahr}'),
      spalten: [
        const Tabellenspalte('Position'),
        for (final s in szenarien)
          Tabellenspalte(
            _spaltentitel(s.art, u).$1,
            untertitel: _spaltentitel(s.art, u).$2,
            breite: _breite,
            rechts: true,
          ),
      ],
      zeilen: werte.length + 2,
      zellen: (context, i) {
        if (i == 0) {
          return [
            Text('Annahme', style: normal),
            for (final s in szenarien) wert(szenarioannahme(s.art, u), klein),
          ];
        }
        if (i == bewertung) {
          return [
            Text('Bewertung', style: normal),
            for (final s in szenarien)
              StatusChip(typ: _bewertungTyp(s.bewertung), text: bewertungText(s.bewertung)),
          ];
        }
        final zeile = werte[i - 1];
        final stil = zeile.betont ? betont : normal;
        return [
          wert(zeile.position, stil),
          for (final w in zeile.werte) wert(w, stil),
        ];
      },
    );
  }
}
