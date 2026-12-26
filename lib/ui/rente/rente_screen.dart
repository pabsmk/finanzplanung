import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart' show PersonZeile;
import '../../data/steuer_repository.dart';
import '../../domain/rente/rentenplanung.dart';
import '../design/tokens.dart';
import '../einstellungen/einstellung_dialoge.dart' show PersonDialog, anzahlText;
import '../einstellungen/einstellungen_anbieter.dart';
import '../steuer/steuer_dialoge.dart';
import '../termine/titelhinweis.dart';
import '../widgets/aufzaehlung.dart';
import '../widgets/fortschrittsbalken.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/modulkopf.dart';
import '../widgets/personentabelle.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import 'rente_anbieter.dart';
import 'rente_dialoge.dart';

const _hinweisRentenDialog = 'Monatsrenten laut Renteninformation oder Bescheid. Die Angaben '
    'gelten auch für die Steuerschätzung.';

enum _Bereich {
  rentenbeginn('Rentenbeginn'),
  rentenhoehe('Rentenhöhe'),
  luecke('Versorgungslücke');

  const _Bereich(this.bezeichnung);
  final String bezeichnung;
}

/// Anteil ohne überflüssige Nachkommastellen, z. B. „3 %“, „90,5 %“ oder „8,75 %“.
String rentenanteil(double anteil) => '${zahlKurz(anteil * 100)} %';

/// Regelaltersgrenze wie in der Mappe, z. B. „66 J. 2 Mon.“.
String regelaltersgrenzeText(int monate) => '${monate ~/ 12} J. ${monate % 12} Mon.';

/// Stand zum Rentenbeginn: „in Rente“ oder „noch 12,7 Jahre“; „–“ ohne Geburtsdatum.
String rentenstandText(Rentenperson person) {
  if (person.inRente) return 'in Rente';
  final jahre = person.jahreBisRentenbeginn;
  return jahre == null ? '–' : 'noch ${zahlKurz(jahre)} Jahre';
}

/// Was die Aktivrente für die Person bedeutet: „genutzt“, „möglich“ oder der
/// Monat, ab dem sie möglich wird.
String aktivrenteText(Rentenperson person) => switch (person.aktivrente) {
      null => '–',
      Aktivrentenstand.genutzt => 'genutzt',
      Aktivrentenstand.moeglich => 'möglich',
      Aktivrentenstand.spaeter => 'ab ${monatText(person.regelaltersrente!)}',
    };

/// Was Rentner zur Pflegeversicherung zahlen: ein Satz, solange er für alle
/// gleich ist, sonst jeder mit dem Namen davor. Es zählen die Personen mit
/// gesetzlicher Rente; hat keine eine, zählt Person 1.
String pflegesatzText(Rentenplanung plan, (String, String) namen) {
  final personen = [(plan.person1, namen.$1), (plan.person2, namen.$2)];
  final mitRente = [
    for (final eintrag in personen)
      if (eintrag.$1.angaben.gesetzlicheRente > 0) eintrag,
  ];
  final saetze = [
    for (final (person, name) in mitRente.isEmpty ? personen.take(1) : mitRente)
      (name, person.pflegebeitragssatz),
  ];
  final ersterSatz = saetze.first.$2;
  final text = saetze.every((s) => s.$2 == ersterSatz)
      ? rentenanteil(ersterSatz)
      : [for (final (name, satz) in saetze) '$name ${rentenanteil(satz)}'].join(', ');
  return 'Rentner zahlen voll: $text';
}

String _datum(DateTime? datum) => datum == null ? '–' : datumText(datum);

String _jaNein(bool? wert) => wert == null ? '–' : (wert ? 'Ja' : 'Nein');

/// Baut die Zeilen der Rententabellen aus der Planung.
class _Zeilen {
  const _Zeilen(this.plan, this.namen);

  final Rentenplanung plan;

  /// Anzeigenamen von Person 1 und Person 2.
  final (String, String) namen;

  double _p(String schluessel) => plan.parameter.wert(schluessel);

  /// Beträge beider Personen und ihre Summe.
  Personenzeile _betraege(
    String position,
    double Function(Rentenperson person) wert, {
    String hinweis = '',
    bool summe = false,
  }) =>
      Personenzeile(
        position,
        person1: euro(wert(plan.person1)),
        person2: euro(wert(plan.person2)),
        haushalt: euro(plan.summe(wert)),
        hinweis: hinweis,
        summe: summe,
      );

  /// Angaben je Person ohne Summe.
  Personenzeile _jePerson(
    String position,
    String Function(Rentenperson person) wert, {
    String hinweis = '',
    bool summe = false,
  }) =>
      Personenzeile(
        position,
        person1: wert(plan.person1),
        person2: wert(plan.person2),
        hinweis: hinweis,
        summe: summe,
      );

  List<Personenzeile> get rentenbeginn => [
        _jePerson(
          'Geburtsdatum',
          (p) => _datum(p.angaben.geburtsdatum),
          hinweis: 'Einstellungen › Personen',
        ),
        _jePerson('Status', (p) => p.angaben.status, hinweis: 'Einstellungen › Personen'),
        _jePerson(
          'Regelaltersgrenze',
          (p) => p.regelaltersgrenze == null ? '–' : regelaltersgrenzeText(p.regelaltersgrenze!),
          hinweis: 'ab Jahrgang 1964: 67 Jahre',
        ),
        _jePerson(
          'Regelaltersrente ab',
          (p) => _datum(p.regelaltersrente),
          hinweis: 'Monat nach Erreichen der Grenze',
        ),
        _jePerson(
          'Abweichender Rentenbeginn',
          (p) => _datum(p.angaben.abweichenderRentenbeginn),
          hinweis: 'z. B. Rente mit 63 (mit Abschlägen)',
        ),
        _jePerson('Rentenbeginn (angesetzt)', (p) => _datum(p.rentenbeginn), summe: true),
        _jePerson('Stand', rentenstandText, hinweis: 'zum ${datumText(plan.stichtag)}'),
        _jePerson(
          'Monate bis Rentenbeginn',
          (p) => p.rentenbeginn == null ? '–' : '${p.monateBisRentenbeginn}',
          hinweis: 'Zeit zum Ansparen',
        ),
      ];

  List<Personenzeile> get aktivrente => [
        _jePerson(
          'Regelaltersgrenze erreicht',
          (p) => _jaNein(p.regelaltersgrenzeErreicht),
          hinweis: 'zum ${datumText(plan.stichtag)}',
        ),
        _jePerson(
          'Aktivrente',
          aktivrenteText,
          hinweis: 'bis ${euroGanz(plan.aktivrenteMonat)} Lohn im Monat steuerfrei',
        ),
      ];

  List<Personenzeile> get rentenhoehe => [
        _betraege(
          'Gesetzliche Rente',
          (p) => p.angaben.gesetzlicheRente,
          hinweis: 'Renteninformation oder Rentenbescheid',
        ),
        _betraege(
          'Betriebsrente',
          (p) => p.angaben.betriebsrente,
          hinweis: 'Mitteilung des Versorgungsträgers',
        ),
        _betraege(
          'Private Rente',
          (p) => p.angaben.privateRente,
          hinweis: 'nur der Ertragsanteil ist steuerpflichtig',
        ),
        _betraege(
          'Krankenversicherung (Rentneranteil)',
          (p) => p.krankenversicherung,
          hinweis: 'halber Satz und halber Zusatzbeitrag: '
              '${rentenanteil((_p('P_KV') + _p('P_KVZusatz')) / 2)}',
        ),
        _betraege(
          'Pflegeversicherung',
          (p) => p.pflegeversicherung,
          hinweis: pflegesatzText(plan, namen),
        ),
        _betraege(
          'Rente netto vor Steuern',
          (p) => p.renteNetto,
          hinweis: 'ohne Beiträge auf die Betriebsrente',
          summe: true,
        ),
      ];

  List<Personenzeile> get besteuerung => [
        _jePerson(
          'Jahr des Rentenbeginns',
          (p) => p.jahrRentenbeginn == null ? '–' : '${p.jahrRentenbeginn}',
        ),
        _jePerson(
          'Besteuerungsanteil',
          (p) => p.besteuerungsanteil == null ? '–' : rentenanteil(p.besteuerungsanteil!),
          hinweis: 'gilt lebenslang ab dem Rentenbeginn',
        ),
        _betraege(
          'Steuerpflichtiger Teil im Jahr',
          (p) => p.steuerpflichtigerTeil,
          hinweis: 'gesetzliche Rente × 12 × Anteil',
        ),
        _betraege(
          'Rentenfreibetrag im Jahr',
          (p) => p.rentenfreibetrag,
          hinweis: 'bleibt fest, auch bei Rentenerhöhungen',
        ),
      ];

  List<Personenzeile> get luecke => [
        _betraege(
          'Gewünschtes Einkommen im Alter',
          (p) => p.angaben.wunscheinkommen,
          hinweis: 'Faustregel: 70–80 % des heutigen Nettos',
        ),
        _betraege(
          'Rente netto vor Steuern',
          (p) => p.renteNetto,
          hinweis: 'aus dem Bereich Rentenhöhe',
        ),
        _betraege(
          'Lücke pro Monat',
          (p) => p.luecke,
          hinweis: 'jede Person für sich',
          summe: true,
        ),
        _jePerson(
          'Rentendauer',
          (p) => '${p.angaben.rentendauerJahre} Jahre',
          hinweis: 'Planungshorizont',
        ),
        _jePerson(
          'Rendite pro Jahr',
          (p) => rentenanteil(p.angaben.rendite),
          hinweis: 'Anspar- und Entnahmephase',
        ),
        _betraege(
          'Kapitalbedarf zum Rentenbeginn',
          (p) => p.kapitalbedarf,
          hinweis: 'Barwert der Lücke über die Rentendauer',
        ),
        _betraege(
          'Bereits angespart',
          (p) => p.angaben.angespart,
          hinweis: 'Wert heute, z. B. Depot, Rürup, Riester',
        ),
        Personenzeile(
          'Nötige Sparrate pro Monat',
          person1: plan.person1.sparrate == null ? '–' : euro(plan.person1.sparrate!),
          person2: plan.person2.sparrate == null ? '–' : euro(plan.person2.sparrate!),
          haushalt: euro(plan.sparrate),
          hinweis: 'bis zum Rentenbeginn; „–“: Rente läuft bereits',
          summe: true,
        ),
      ];
}

/// Modul Rente nach den Figma-Screens „Rente · …“: Rentenbeginn, Rentenhöhe
/// und Versorgungslücke je Person zum Stichtag.
class RenteScreen extends ConsumerStatefulWidget {
  const RenteScreen({super.key});

  @override
  ConsumerState<RenteScreen> createState() => _RenteScreenState();
}

class _RenteScreenState extends ConsumerState<RenteScreen> {
  _Bereich _bereich = _Bereich.rentenbeginn;

  void _rentenBearbeiten(Rentenuebersicht u, {required bool erste}) => showDialog<void>(
        context: context,
        builder: (_) => RentenDialog(
          person: erste ? steuerPerson1 : steuerPerson2,
          name: erste ? u.namen.$1 : u.namen.$2,
          regelaltersrente: (erste ? u.planung.person1 : u.planung.person2).regelaltersrente,
          kalenderStart: u.planung.stichtag,
          bisher: erste ? u.gespeichert.$1 : u.gespeichert.$2,
          hinweis: _hinweisRentenDialog,
        ),
      );

  void _lueckeBearbeiten(Rentenuebersicht u, {required bool erste}) => showDialog<void>(
        context: context,
        builder: (_) => VersorgungslueckeDialog(
          person: erste ? steuerPerson1 : steuerPerson2,
          name: erste ? u.namen.$1 : u.namen.$2,
          eingaben: (erste ? u.planung.person1 : u.planung.person2).angaben,
        ),
      );

  /// Öffnet den Dialog zu [person] mit ihrem jetzigen Stand: Die Übersicht
  /// behält beim Neuladen der Personen die alte Zeile, und der Dialog schriebe
  /// daraus eine inzwischen geänderte Angabe zurück. Solange die Personen
  /// laden oder wenn es die Zeile nicht mehr gibt, geschieht nichts.
  void _personBearbeiten(PersonZeile person) {
    final personen = ref.read(personenProvider);
    if (nochNichtFrisch<void>([personen]) != null) return;
    final jetzt = personen.requireValue.where((p) => p.id == person.id).firstOrNull;
    if (jetzt == null) return;
    showDialog<void>(context: context, builder: (_) => PersonDialog(person: jetzt));
  }

  @override
  Widget build(BuildContext context) {
    final uebersicht = ref.watch(rentenuebersichtProvider);
    if (uebersicht.hasError) {
      return Center(
        child: Text('Die Rentenplanung konnte nicht berechnet werden: ${uebersicht.error}'),
      );
    }
    if (!uebersicht.hasValue) return const Center(child: CircularProgressIndicator());

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _inhalt(uebersicht.requireValue),
      ),
    );
  }

  /// Der Hinweis unter den Kennzahlen: was als Nächstes fehlt oder was die
  /// Planung ergibt.
  (StatusTyp, String) _hinweis(Rentenuebersicht u) {
    final plan = u.planung;
    if (!plan.hatAngaben) {
      return (
        StatusTyp.info,
        'Noch keine Angaben – Renten und Wunscheinkommen je Person eintragen.',
      );
    }
    for (final (person, name) in [(plan.person1, u.namen.$1), (plan.person2, u.namen.$2)]) {
      if (person.angaben.hatAngaben && person.angaben.geburtsdatum == null) {
        return (
          StatusTyp.warnung,
          'Geburtsdatum von $name fehlt – ohne es gibt es weder Rentenbeginn noch Sparrate '
              '(Einstellungen › Personen).',
        );
      }
    }
    if (plan.wunscheinkommen == 0) {
      return (
        StatusTyp.info,
        'Noch kein Wunscheinkommen – im Bereich Versorgungslücke je Person eintragen.',
      );
    }
    if (plan.luecke == 0) {
      return (
        StatusTyp.positiv,
        'Keine Versorgungslücke: Die Renten decken das gewünschte Einkommen.',
      );
    }
    return (
      StatusTyp.warnung,
      'Versorgungslücke: Im Alter fehlen ${euro(plan.luecke)} im Monat.'
          '${plan.sparrate > 0 ? ' Nötige Sparrate bis zum Rentenbeginn: '
              '${euro(plan.sparrate)} im Monat.' : ''}',
    );
  }

  /// Das Band zur Angabe „Hat oder hatte Kinder“, wenn sie jemandem mit
  /// gesetzlicher Rente fehlt oder nicht zu den Kindern im Haushalt passt;
  /// beides zugleich gibt es nicht. Ohne Personenzeile gibt es keinen Dialog
  /// und darum keinen Knopf.
  Widget? _kinderband(Rentenuebersicht u) {
    final fehlt = u.kinderangabeFehlt;
    final rollen = fehlt.isNotEmpty ? fehlt : u.kinderangabePruefen;
    if (rollen.isEmpty) return null;
    final namen = aufzaehlung([
      for (final rolle in rollen) rolle == steuerPerson1 ? u.namen.$1 : u.namen.$2,
    ]);
    final kinder = u.planung.person1.kinder;
    final (typ, text, aktion) = fehlt.isNotEmpty
        ? (
            StatusTyp.info,
            'Bitte angeben, ob $namen Kinder '
                '${rollen.length == 1 ? 'hat oder hatte' : 'haben oder hatten'}. Bis dahin '
                'rechnet die App mit dem höheren Beitrag für Kinderlose.',
            'Angabe ergänzen',
          )
        : (
            StatusTyp.neutral,
            'Für $namen steht bei „Hat oder hatte Kinder“ „Nein“, im Haushalt '
                '${kinder == 1 ? 'ist' : 'sind'} aber ${anzahlText(kinder, 'Kind', 'Kinder')} '
                'eingetragen. Bitte prüfen – stimmt beides, ist nichts zu tun.',
            'Angabe prüfen',
          );
    final person = u.personFuer(rollen);
    return Hinweisband(
      typ: typ,
      text: text,
      aktion: person == null ? null : aktion,
      onAktion: person == null ? null : () => _personBearbeiten(person),
    );
  }

  List<Widget> _inhalt(Rentenuebersicht u) {
    final plan = u.planung;
    final zeilen = _Zeilen(plan, u.namen);
    final (hinweisTyp, hinweisText) = _hinweis(u);
    const abstand = SizedBox(height: Mass.abstand24);

    Widget tabelle(
      String titel,
      String zusammenfassung,
      List<Personenzeile> inhalt, {
      void Function(bool erste)? bearbeiten,
    }) =>
        Personentabelle(
          titel: titel,
          zusammenfassung: zusammenfassung,
          namen: u.namen,
          zeilen: inhalt,
          aktionen: [
            if (bearbeiten != null) ...[
              ('${u.namen.$1} ändern', () => bearbeiten(true)),
              ('${u.namen.$2} ändern', () => bearbeiten(false)),
            ],
          ],
          // In den Knöpfen stehen Namen, und die können lang sein.
          kopfUmbrechend: bearbeiten != null,
        );

    return [
      Modulkopf(
        titel: 'Rente',
        untertitel: 'Rentenbeginn, Rentenhöhe und Versorgungslücke je Person – '
            'Stand ${datumText(plan.stichtag)}.',
      ),
      abstand,
      Row(
        children: [
          for (final (i, (bezeichnung, wert, zusatz)) in [
            ('Rente netto im Monat', euro(plan.renteNetto), 'Haushalt, vor Steuern'),
            (
              'Versorgungslücke im Monat',
              euro(plan.luecke),
              plan.wunscheinkommen > 0
                  ? 'Wunscheinkommen ${euro(plan.wunscheinkommen)}'
                  : 'noch ohne Wunscheinkommen',
            ),
            ('Kapitalbedarf', euro(plan.kapitalbedarf), 'angespart ${euro(plan.angespart)}'),
            ('Nötige Sparrate', euro(plan.sparrate), 'pro Monat bis zum Rentenbeginn'),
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
        zusatz: parameterZusatz(u.parameterjahr, u.parameter),
      ),
      if (_kinderband(u) case final band?) ...[
        const SizedBox(height: Mass.abstand8),
        band,
      ],
      abstand,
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
        _Bereich.rentenbeginn => [
            tabelle(
              'Rentenbeginn',
              'Geburtsdatum und Status aus Einstellungen › Personen',
              zeilen.rentenbeginn,
              bearbeiten: (erste) => _rentenBearbeiten(u, erste: erste),
            ),
            abstand,
            tabelle(
              'Aktivrente',
              'seit 2026: Arbeitslohn nach der Regelaltersgrenze',
              zeilen.aktivrente,
            ),
          ],
        _Bereich.rentenhoehe => [
            tabelle(
              'Rentenhöhe',
              'pro Monat, brutto',
              zeilen.rentenhoehe,
              bearbeiten: (erste) => _rentenBearbeiten(u, erste: erste),
            ),
            abstand,
            tabelle('Besteuerung', 'gesetzliche Rente, § 22 EStG', zeilen.besteuerung),
          ],
        _Bereich.luecke => [
            tabelle(
              'Versorgungslücke',
              'vor Einkommensteuer',
              zeilen.luecke,
              bearbeiten: (erste) => _lueckeBearbeiten(u, erste: erste),
            ),
            abstand,
            _Deckungskarte(
              zeilen: [
                (u.namen.$1, plan.person1.gedeckt, plan.person1.angaben.wunscheinkommen),
                (u.namen.$2, plan.person2.gedeckt, plan.person2.angaben.wunscheinkommen),
                ('Haushalt', plan.gedeckt, plan.wunscheinkommen),
              ],
            ),
          ],
      },
    ];
  }
}

/// Figma: „Karte · Deckung des Wunscheinkommens“ – je Person und für den
/// Haushalt, welchen Teil des gewünschten Einkommens die Netto-Rente deckt.
class _Deckungskarte extends StatelessWidget {
  const _Deckungskarte({required this.zeilen});

  /// Bezeichnung, gedeckter Betrag und Wunscheinkommen pro Monat.
  final List<(String, double, double)> zeilen;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Mass.abstand20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  'Deckung des Wunscheinkommens',
                  style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                ),
                const SizedBox(width: Mass.abstand16),
                Expanded(
                  child: Text(
                    'Rente netto vor Steuern im Verhältnis zum gewünschten Einkommen',
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Mass.abstand4),
            for (final (bezeichnung, gedeckt, wunsch) in zeilen)
              Padding(
                padding: const EdgeInsets.only(top: Mass.abstand12),
                child: Row(
                  children: [
                    SizedBox(
                      width: 170,
                      child: Titelhinweis(
                        titel: bezeichnung,
                        stil: normal,
                        child: Text(
                          bezeichnung,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: normal,
                        ),
                      ),
                    ),
                    const SizedBox(width: Mass.abstand12),
                    Expanded(
                      child: Fortschrittsbalken(
                        anteil: wunsch > 0 ? gedeckt / wunsch : 0,
                        farbe: AppFarben.diagrammEinnahmen,
                      ),
                    ),
                    const SizedBox(width: Mass.abstand12),
                    SizedBox(
                      width: 220,
                      child: Text(
                        wunsch > 0
                            ? '${euro(gedeckt)} von ${euro(wunsch)}'
                            : 'kein Wunscheinkommen',
                        textAlign: TextAlign.right,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: wunsch > 0 ? betont : sekundaer,
                      ),
                    ),
                    const SizedBox(width: Mass.abstand12),
                    SizedBox(
                      width: 44,
                      child: Text(
                        wunsch > 0 ? prozent(gedeckt / wunsch) : '–',
                        textAlign: TextAlign.right,
                        style: sekundaer,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
