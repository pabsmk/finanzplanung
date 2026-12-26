import 'package:finanzplanung/data/seed/listen.dart';
import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:finanzplanung/domain/baufinanzierung/baufinanzierung.dart';
import 'package:finanzplanung/domain/jahresplan/jahresplan.dart';
import 'package:finanzplanung/domain/kontoimport/kontoimport.dart';
import 'package:finanzplanung/domain/kredite/kreditrechner.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:finanzplanung/domain/posten/monatswert.dart';
import 'package:finanzplanung/domain/rente/rente.dart';
import 'package:finanzplanung/domain/rente/rentenplanung.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/domain/steuer/steuerschaetzung.dart';
import 'package:finanzplanung/domain/szenarien/szenarien.dart';
import 'package:finanzplanung/domain/versicherungen/versicherungscheck.dart';
import 'package:finanzplanung/domain/zuschuesse/zuschuesse.dart';

import 'finanzmappe.dart';

double _zahl(Object? wert) => (wert as num).toDouble();

/// Monatswert einer Zeile von tblEinnahmen, tblAusgaben oder tblVertraege.
double monatlichAus(Map<String, dynamic> zeile) =>
    monatswert(_zahl(zeile['Betrag']), intervalle[zeile['Intervall']]);

/// Ein Kredit der Mappe mit dem Stand, den die App aus den Eingaben und den
/// erfassten Zahlungen rechnet.
typedef Kreditrechnung = ({Map<String, dynamic> zeile, Kredit kredit, KreditStand stand});

List<Kreditrechnung> kreditrechnungenAus(Finanzmappe mappe) => [
      // Die Tabelle endet mit einer Summenzeile ohne Datum der ersten Rate.
      for (final z in mappe.zeilen('tblKredite').where((z) => z['Erste Rate'] != null))
        () {
          final kredit = Kredit(
            name: z['Kredit'] as String,
            kreditsumme: _zahl(z['Kreditsumme']),
            zinssatz: _zahl(z['Zinssatz']),
            laufzeitMonate: (z['Laufzeit Monate'] as num).toInt(),
            ersteRate: datumAus(z['Erste Rate'])!,
            erfasstAb: datumAus(z['Erfasst ab']),
          );
          final stand = berechneKredit(
            kredit,
            stichtag: mappe.stichtag,
            planjahr: mappe.planjahr,
            zahlungen: [
              for (final p in mappe.zeilen('tblZahlungen'))
                if (p['Zuordnung'] == z['Kredit'] && p['Zahlungsart'] != 'Vertragszahlung')
                  Kreditzahlung(
                    datum: datumAus(p['Datum'])!,
                    betrag: _zahl(p['Betrag']),
                    sondertilgung: p['Zahlungsart'] == 'Sondertilgung',
                    gezahltVon: switch (p['Gezahlt von']) {
                      'Person 1' => Zahler.person1,
                      'Person 2' => Zahler.person2,
                      _ => Zahler.gemeinsam,
                    },
                  ),
            ],
          );
          return (zeile: z, kredit: kredit, stand: stand);
        }(),
    ];

/// Der Jahresplan der Mappe, mit der Logik der App aus ihren Eingaben gerechnet.
Jahresplan jahresplanAus(Finanzmappe mappe) {
  List<PlanPosten> posten(String tabelle) => [
        for (final z in mappe.zeilen(tabelle))
          (monatlich: monatlichAus(z), beginn: datumAus(z['Beginn']), ende: datumAus(z['Ende'])),
      ];

  return berechneJahresplan(
    planjahr: mappe.planjahr,
    anfangssaldo: _zahl(mappe.name('Anfangssaldo')),
    einnahmen: posten('tblEinnahmen'),
    ausgaben: posten('tblAusgaben'),
    vertraege: [
      for (final z in mappe.zeilen('tblVertraege'))
        (
          monatlich: z['Status'] == 'Aktiv' ? monatlichAus(z) : 0.0,
          beginn: datumAus(z['Beginn']),
          ende: null,
        ),
    ],
    kredite: [
      for (final k in kreditrechnungenAus(mappe))
        (
          monatsrate: k.stand.monatsrate,
          ersteRate: k.kredit.ersteRate,
          letzteRate: k.stand.letzteRate,
        ),
    ],
    abrechnungen: [
      for (final z in mappe.zeilen('tblAbrechnungen'))
        (
          faelligAm: datumAus(z['Fällig am']),
          betrag: _zahl(z['Betrag']),
          beruecksichtigen: z['Berücksichtigen'] == 'Ja',
        ),
    ],
    buchungen: [
      for (final z in mappe.zeilen('tblBuchungen'))
        (
          datum: datumAus(z['Datum'])!,
          einnahme: z['Typ'] == 'Einnahme',
          betrag: _zahl(z['Betrag']),
        ),
    ],
    zahlungen: [
      for (final z in mappe.zeilen('tblZahlungen'))
        (datum: datumAus(z['Datum'])!, betrag: _zahl(z['Betrag'])),
    ],
  );
}

/// Die Belege der Mappe (tblSteuerbelege) – einschließlich der beiden Zeilen,
/// die das Blatt aus der Nebenkostenabrechnung übernimmt.
List<Steuerbeleg> steuerbelegeAus(Finanzmappe mappe) => [
      for (final z in mappe.zeilen('tblSteuerbelege'))
        Steuerbeleg(
          datum: datumAus(z['Datum'])!,
          beschreibung: z['Beschreibung'] as String,
          kategorie: z['Steuerkategorie'] as String,
          person: Belegperson.von(z['Person'] as String),
          betrag: _zahl(z['Betrag']),
          erstattung: _zahl(z['Erstattung'] ?? 0),
          belegVorhanden: z['Beleg vorhanden'] == 'Ja',
          notiz: z['Notiz'] as String? ?? '',
        ),
    ];

/// Kapitalerträge im Jahr, wie das Blatt Steuer sie aus den Einnahmen liest
/// (Steuer!E49).
double kapitalertraegeAus(Finanzmappe mappe) =>
    mappe
        .zeilen('tblEinnahmen')
        .where((z) => z['Kategorie'] == 'Kapitalerträge')
        .fold<double>(0, (summe, z) => summe + monatlichAus(z)) *
    12;

/// Die Angaben einer Person aus den Eingabezellen der Blätter Steuer und
/// Rente; [spalte] ist `person1` oder `person2`. Rentenbeginn und
/// Regelaltersrente rechnet die App aus dem Geburtsdatum.
Personenangaben personenangabenAus(Finanzmappe mappe, String spalte) {
  final steuer =
      (mappe.bereich('steuer') as Map<String, dynamic>)['zeilen'] as Map<String, dynamic>;
  final rente = (mappe.bereich('rente') as Map<String, dynamic>)['zeilen'] as Map<String, dynamic>;
  Object? s(String zeile) => (steuer[zeile] as Map<String, dynamic>)[spalte];
  Object? r(String zeile) => (rente[zeile] as Map<String, dynamic>)[spalte];
  final geburtsdatum = datumAus(r('geburtsdatum'));
  final regelaltersrente = geburtsdatum == null ? null : regelaltersrenteAb(geburtsdatum);
  return Personenangaben(
    status: s('status') as String,
    kirchenmitglied: s('kirchenmitglied') == 'Ja',
    regelaltersrenteAb: regelaltersrente,
    rentenbeginn: datumAus(r('abweichenderRentenbeginn')) ?? regelaltersrente,
    bruttolohn: _zahl(s('bruttolohn')),
    lohnsteuer: _zahl(s('lohnsteuer')),
    solidaritaetszuschlag: _zahl(s('soli')),
    kirchensteuer: _zahl(s('kirchensteuer')),
    rvArbeitnehmer: _zahl(s('rvArbeitnehmer')),
    rvArbeitgeber: _zahl(s('rvArbeitgeber')),
    krankenversicherung: _zahl(s('kv')),
    pflegeversicherung: _zahl(s('pv')),
    arbeitslosenversicherung: _zahl(s('av')),
    entfernungKm: _zahl(s('entfernungKm')),
    arbeitstage: (s('arbeitstage') as num).toInt(),
    homeofficeTage: (s('homeofficeTage') as num).toInt(),
    gesetzlicheRente: _zahl(r('gesetzlicheRente')),
    betriebsrente: _zahl(r('betriebsrente')),
    privateRente: _zahl(r('privateRente')),
    rentenfreibetragBescheid: (s('rentenfreibetragBescheid') as num?)?.toDouble(),
    ertragsanteil: _zahl(s('ertragsanteil')),
  );
}

/// Die Steuerschätzung, wie die App sie aus den Eingaben der Mappe rechnet.
Steuerschaetzung steuerschaetzungAus(Finanzmappe mappe) {
  final soll = mappe.bereich('steuer') as Map<String, dynamic>;
  final zeilen = soll['zeilen'] as Map<String, dynamic>;
  final steuerjahr = (soll['steuerjahr'] as num).toInt();
  return Steuerschaetzung.berechne(
    haushalt: Haushaltsangaben(
      steuerjahr: steuerjahr,
      zusammenveranlagung: soll['zusammenveranlagung'] as bool,
      kinder: (soll['kinder'] as num).toInt(),
      kapitalertraege: kapitalertraegeAus(mappe),
      einbehalteneKapitalertragsteuer:
          _zahl((zeilen['einbehalteneKapitalertragsteuer'] as Map<String, dynamic>)['haushalt']),
    ),
    person1: personenangabenAus(mappe, 'person1'),
    person2: personenangabenAus(mappe, 'person2'),
    belege: steuerbelegeAus(mappe),
    parameter: Parametersatz.ausSeed(steuerjahr, steuerparameter2026),
  );
}

/// Die Rentenplanung, wie die App sie aus den Eingaben des Blatts Rente zum
/// Stichtag der Mappe rechnet.
Rentenplanung rentenplanungAus(Finanzmappe mappe) {
  final zeilen = (mappe.bereich('rente') as Map<String, dynamic>)['zeilen'] as Map<String, dynamic>;
  Object? r(String zeile, String spalte) => (zeilen[zeile] as Map<String, dynamic>)[spalte];
  Renteneingaben angaben(String spalte) => Renteneingaben(
        geburtsdatum: datumAus(r('geburtsdatum', spalte)),
        status: r('status', spalte) as String,
        abweichenderRentenbeginn: datumAus(r('abweichenderRentenbeginn', spalte)),
        gesetzlicheRente: _zahl(r('gesetzlicheRente', spalte)),
        betriebsrente: _zahl(r('betriebsrente', spalte)),
        privateRente: _zahl(r('privateRente', spalte)),
        wunscheinkommen: _zahl(r('wunscheinkommen', spalte)),
        rentendauerJahre: (r('rentendauerJahre', spalte) as num).toInt(),
        rendite: _zahl(r('rendite', spalte)),
        angespart: _zahl(r('angespart', spalte)),
      );
  return Rentenplanung.berechne(
    person1: angaben('person1'),
    person2: angaben('person2'),
    stichtag: mappe.stichtag,
    kinder: ((mappe.bereich('steuer') as Map<String, dynamic>)['kinder'] as num).toInt(),
    parameter: Parametersatz.ausSeed(mappe.planjahr, steuerparameter2026),
  );
}

/// Die Prüfung der Zuschüsse, wie die App sie aus den Eingaben des Blatts
/// Zuschüsse und den übrigen Tabellen der Mappe rechnet.
Zuschusspruefung zuschusspruefungAus(Finanzmappe mappe) {
  final soll = mappe.bereich('zuschuesse') as Map<String, dynamic>;
  final e = soll['eingaben'] as Map<String, dynamic>;
  final sonstige = (soll['einkommen'] as Map<String, dynamic>)['sonstige'] as Map<String, dynamic>;
  final wohngeld = soll['wohngeld'] as Map<String, dynamic>;
  Object? szenario(String zeile) => (wohngeld[zeile] as Map<String, dynamic>)['szenario'];
  return Zuschusspruefung.berechne(
    eingaben: Zuschusseingaben(
      mietenstufe: e['mietenstufe'] as String,
      erwachsene: (e['erwachsene'] as num).toInt(),
      bruttokaltmiete: _zahl(e['bruttokaltmiete']),
      heizkosten: _zahl(e['heizkosten']),
      alleinerziehend: e['alleinerziehend'] as bool,
      schwerbehinderte: (e['schwerbehinderte'] as num).toInt(),
      unterhalt: _zahl(e['unterhalt']),
      freibetragGrundrente: _zahl(e['freibetragGrundrente']),
      wohnform: e['wohnform'] as String,
      wohnflaeche: _zahl(e['wohnflaeche']),
      zinsen: _zahl(e['zinsenManuell']),
      tilgung: _zahl(e['tilgungManuell']),
      grundsteuer: _zahl(e['grundsteuer']),
      verwaltungskosten: _zahl(e['verwaltungskosten']),
      kalteNebenkosten: _zahl(e['kalteNebenkosten']),
      sonstigeEinkuenfte1: _zahl(sonstige['person1']),
      sonstigeEinkuenfte2: _zahl(sonstige['person2']),
      szenarioMitglieder: (szenario('haushaltsmitglieder') as num).toInt(),
      szenarioWohnform: szenario('wohnform') as String,
    ),
    grundlagen: Zuschussgrundlagen.aus(
      steuer: steuerschaetzungAus(mappe),
      rente: rentenplanungAus(mappe),
      personenstatus: switch (mappe.zeilen('tblPersonen')) {
        [final p1, final p2] => (p1['Status'] as String, p2['Status'] as String),
        final zeilen => throw StateError('Zwei Personen erwartet, nicht ${zeilen.length}'),
      },
      einnahmen: [
        for (final z in mappe.zeilen('tblEinnahmen'))
          (
            kategorie: z['Kategorie'] as String,
            bezeichnung: z['Bezeichnung'] as String,
            monatlich: monatlichAus(z),
          ),
      ],
      riesterjahre: {
        for (final b in steuerbelegeAus(mappe))
          if (b.kategorie == kategorieRiester) b.datum.year,
      },
      kredite: [
        for (final k in kreditrechnungenAus(mappe))
          (
            verwendung: k.zeile['Verwendung'] as String,
            laeuft: k.stand.status == KreditStatus.laeuft,
            zinsen: k.stand.zinsenNaechsteRate,
            tilgung: k.stand.tilgungNaechsteRate,
          ),
      ],
    ),
    parameter: Parametersatz.ausSeed(mappe.planjahr, steuerparameter2026),
  );
}

/// Das Baudarlehen der Mappe mit allem, was das Blatt Baufinanzierung rechnet.
Baufinanzierung baufinanzierungAus(Finanzmappe mappe, {bool? aktiv}) {
  final e = (mappe.bereich('baufinanzierung') as Map<String, dynamic>)['eingaben']
      as Map<String, dynamic>;
  return berechneBaufinanzierung(
    darlehen: Baudarlehen(
      aktiv: aktiv ?? e['aktiv'] == 'Ja',
      darlehen: _zahl(e['darlehen']),
      sollzins: _zahl(e['zins']),
      tilgung: _zahl(e['tilgung']),
      ersteRate: datumAus(e['ersteRate'])!,
      bindungJahre: (e['bindungJahre'] as num).toInt(),
      sondertilgung: _zahl(e['sondertilgung']),
      restlaufzeitJahre: (e['restlaufzeitJahre'] as num).toInt(),
      stressZins: _zahl(e['stressZins']),
      anschlussZins: _zahl(e['anschlussZins']),
    ),
    stichtag: mappe.stichtag,
  );
}

/// Die Eingaben des Blatts Szenarien: Annahmen, Mehr- oder Minderausgaben und
/// das eigene Szenario.
Szenarioeingaben szenarioeingabenAus(Finanzmappe mappe) {
  final soll = mappe.bereich('szenarien') as Map<String, dynamic>;
  final a = soll['annahmen'] as Map<String, dynamic>;
  final spalten = soll['spalten'] as Map<String, dynamic>;
  double zelle(String spalte, String zeile) =>
      _zahl((spalten[spalte] as Map<String, dynamic>)[zeile]);
  return Szenarioeingaben(
    annahmen: Szenarioannahmen(
      algOhneKind: _zahl(a['algOhneKind']),
      algMitKind: _zahl(a['algMitKind']),
      abschlagJeMonat: _zahl(a['abschlagJeMonat']),
      fruehesterRentenbeginn: (a['fruehesterRentenbeginn'] as num).toInt(),
    ),
    mehrausgabenJobverlust1: zelle('jobverlust1', 'mehrausgaben'),
    mehrausgabenJobverlust2: zelle('jobverlust2', 'mehrausgaben'),
    mehrausgabenRente63: zelle('rente63', 'mehrausgaben'),
    eigenesWegfall: zelle('eigenes', 'wegfall'),
    eigenesErsatz: zelle('eigenes', 'ersatz'),
    eigenesMehrausgaben: zelle('eigenes', 'mehrausgaben'),
  );
}

/// Die Grundlagen der Szenarien aus Jahresplan, Einnahmen, Rente,
/// Baufinanzierung und Vermögen der Mappe.
Szenariogrundlagen szenariogrundlagenAus(Finanzmappe mappe, {bool? baufinanzierungAktiv}) {
  final personen = mappe.zeilen('tblPersonen');
  return Szenariogrundlagen.aus(
    plan: jahresplanAus(mappe),
    einnahmen: [
      for (final z in mappe.zeilen('tblEinnahmen'))
        (
          bezeichnung: z['Bezeichnung'] as String,
          kategorie: z['Kategorie'] as String,
          monatlich: monatlichAus(z),
        ),
    ],
    namen: (personen[0]['Name'] as String?, personen[1]['Name'] as String?),
    kinder: (mappe.name('AnzahlKinder') as num).toInt(),
    rente: rentenplanungAus(mappe),
    baufinanzierung: baufinanzierungAus(mappe, aktiv: baufinanzierungAktiv),
    reserven: mappe
        .zeilen('tblVermoegen')
        .where((z) => z['Liquide'] == 'Ja')
        .fold(0, (summe, z) => summe + _zahl(z['Stand'])),
    stichtag: mappe.stichtag,
  );
}

/// Die Bedarfsliste der Mappe (tblVersicherungen) mit der Regel, nach der die
/// Mappe „Relevant“ bestimmt.
List<Versicherung> versicherungenAus(Finanzmappe mappe) {
  final regeln = (mappe.bereich('versicherungscheck')['regeln'] as List).cast<String>();
  return [
    for (final (i, z) in mappe.zeilen('tblVersicherungen').indexed)
      Versicherung(
        bezeichnung: z['Versicherung'] as String,
        prioritaet: Versicherungsprioritaet.von(z['Priorität'] as String),
        suchbegriff: z['Suchbegriff'] as String? ?? '',
        relevanz: Relevanzregel.von(regeln[i]),
        manuellVorhanden: z['Manuell vorhanden'] == 'Ja',
        empfehlung: z['Empfehlung / Richtwert'] as String? ?? '',
      ),
  ];
}

/// Die Verträge der Mappe, wie der Versicherungscheck sie braucht.
List<Versicherungsvertrag> versicherungsvertraegeAus(Finanzmappe mappe) => [
      for (final z in mappe.zeilen('tblVertraege'))
        (
          vertrag: z['Vertrag'] as String,
          kategorie: z['Kategorie'] as String,
          aktiv: z['Status'] == 'Aktiv',
          monatlich: z['Status'] == 'Aktiv' ? monatlichAus(z) : 0.0,
        ),
    ];

/// Die Lage des Haushalts aus Ausgaben, Personen, Krediten und den Angaben
/// zu Wohnform, Kindern und Baufinanzierung.
Haushaltslage haushaltslageAus(Finanzmappe mappe) => Haushaltslage(
      ausgaben: [for (final z in mappe.zeilen('tblAusgaben')) z['Bezeichnung'] as String],
      eigenheim: mappe.name('Wohnform') == 'Eigenheim',
      arbeitnehmer:
          mappe.zeilen('tblPersonen').where((z) => z['Status'] == 'Arbeitnehmer').length,
      kinder: (mappe.name('AnzahlKinder') as num).toInt(),
      restschuldKredite:
          kreditrechnungenAus(mappe).fold(0, (summe, k) => summe + k.stand.restschuldIst),
      baufinanzierungAktiv: mappe.name('BF_Aktiv') == 'Ja',
    );

/// Der Versicherungscheck, wie die App ihn aus den Daten der Mappe rechnet.
Versicherungscheck versicherungscheckAus(Finanzmappe mappe) => Versicherungscheck.berechne(
      versicherungen: versicherungenAus(mappe),
      vertraege: versicherungsvertraegeAus(mappe),
      lage: haushaltslageAus(mappe),
      einnahmenJahr: jahresplanAus(mappe).summe((m) => m.einnahmen),
    );

/// Die Stichwörter der Mappe (tblStichworte) in der Reihenfolge der Prüfung.
List<Stichwort> stichworteAus(Finanzmappe mappe) => [
      for (final z in mappe.zeilen('tblStichworte'))
        Stichwort(
          stichwort: z['Stichwort'] as String,
          kategorie: z['Kategorie'] as String,
          ziel: Importziel.von(z['Ziel'] as String)!,
        ),
    ];

/// Die eingelesenen Buchungen der Mappe (tblImport) – nur die Eingabespalten.
List<Umsatz> umsaetzeAus(Finanzmappe mappe) => [
      for (final z in mappe.zeilen('tblImport'))
        Umsatz(
          buchungstag: datumAus(z['Buchungstag'])!,
          text: z['Verwendungszweck / Empfänger'] as String,
          betrag: _zahl(z['Betrag']),
          kategorieManuell: (z['Kategorie manuell'] as String?) ?? '',
        ),
    ];

/// Was im Haushaltsbuch (`tblBuchungen`) oder bei den Zahlungen
/// (`tblZahlungen`) der Mappe schon steht.
List<Erfasst> erfassteAus(Finanzmappe mappe, String tabelle) => [
      for (final z in mappe.zeilen(tabelle))
        (datum: datumAus(z['Datum'])!, betrag: _zahl(z['Betrag'])),
    ];

/// Die Verträge und Kredite der Mappe als Ziele einer Zahlung.
List<Zahlungsziel> zahlungszieleAus(Finanzmappe mappe) => [
      for (final z in mappe.zeilen('tblVertraege'))
        Zahlungsziel(
          name: z['Vertrag'] as String,
          anbieter: (z['Anbieter'] as String?) ?? '',
          kredit: false,
          nummer: (z['Vertragsnummer'] as String?) ?? '',
        ),
      for (final k in kreditrechnungenAus(mappe))
        Zahlungsziel(
          name: k.kredit.name,
          anbieter: (k.zeile['Bank'] as String?) ?? '',
          kredit: true,
        ),
    ];

/// Der Kontoimport, wie die App ihn aus den Daten der Mappe rechnet.
Kontoimport kontoimportAus(Finanzmappe mappe) => Kontoimport.berechne(
      umsaetze: umsaetzeAus(mappe),
      stichworte: stichworteAus(mappe),
      buchungen: erfassteAus(mappe, 'tblBuchungen'),
      zahlungen: erfassteAus(mappe, 'tblZahlungen'),
    );
