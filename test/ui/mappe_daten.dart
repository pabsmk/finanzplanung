import 'package:drift/drift.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/jahresabschluss/checkliste.dart';

import '../data/erste_wohnung.dart';
import '../fixtures/finanzmappe.dart';

/// Füllt die Datenbank mit den Beispieldaten der Finanzmappe: Personen,
/// Anfangssaldo, Sparziel, Budgets, Vermögen, Sparziele, Zähler mit Ablesungen,
/// Nebenkostenabrechnung, Baufinanzierung, archivierte Jahre, Checkliste, Abrechnungen, eigene
/// Termine, Einnahmen, Ausgaben, Verträge, Kredite, Buchungen, alle Zahlungen,
/// Steuerbelege, Lohnsteuerbescheinigungen, Renten, die Annahmen zur Versorgungslücke,
/// die Angaben zu den Zuschüssen sowie Stichwörter und Importliste des Kontoimports.
/// Zusammen mit dem Stichtag der Mappe muss die Oberfläche dann dieselben
/// Werte zeigen wie Excel. Zähler und Abrechnung gehören danach zur einzigen
/// Wohnung, die Kostenpositionen zur Abrechnung 1 – wie nach einer Umstellung.
/// Ohne Wohnung oder mit mehreren scheitert das Laden.
Future<void> ladeMappe(AppDatenbank db) async {
  final mappe = Finanzmappe.laden();

  for (final p in mappe.zeilen('tblPersonen')) {
    await (db.update(db.personen)..where((x) => x.person.equals(p['Person'] as String)))
        .write(PersonenCompanion(
      name: Value(p['Name'] as String),
      geburtsdatum: Value(datumAus(p['Geburtsdatum'])),
      status: Value(p['Status'] as String),
      kirchensteuer: Value(p['Kirchensteuer'] == 'Ja'),
    ));
  }

  final steuer = mappe.bereich('steuer') as Map<String, dynamic>;
  final steuerzeilen = steuer['zeilen'] as Map<String, dynamic>;
  final rentenzeilen =
      (mappe.bereich('rente') as Map<String, dynamic>)['zeilen'] as Map<String, dynamic>;
  final steuerjahr = (steuer['steuerjahr'] as num).toInt();
  // Wert einer Eingabezelle der Blätter Steuer und Rente; leer zählt als 0.
  double eingabe(Map<String, dynamic> zeilen, String zeile, String spalte) =>
      ((zeilen[zeile] as Map<String, dynamic>)[spalte] as num?)?.toDouble() ?? 0;

  await db.setzeEinstellung(Einstellung.anfangssaldo, '${mappe.name('Anfangssaldo')}');
  await db.setzeEinstellung(Einstellung.sparzielMonat, '${mappe.name('Sparziel')}');
  await db.setzeEinstellung(Einstellung.anzahlKinder, '${(steuer['kinder'] as num).toInt()}');
  await db.setzeEinstellung(
    Einstellung.zusammenveranlagung,
    steuer['zusammenveranlagung'] == true ? 'ja' : 'nein',
  );
  // Wie eine App, mit der das ganze Planjahr schon abgehakt werden konnte:
  // Was 2026 fällig war und nicht abgehakt ist, ist überfällig – so wie die
  // Mappe die Nachzahlung vom 14.11. führt. Fest gesetzt, auch wenn das Öffnen
  // den Wert schon angelegt hat, damit kein Test vom Tag abhängt, an dem er
  // läuft.
  await db.setzeEinstellung(Einstellung.einmaligOffenAb, '2026-01-01');

  // Zähler bekommen feste Schlüssel, damit die Ablesungen sie zuordnen können.
  final zaehlerIds = {
    for (final (i, z) in mappe.zeilen('tblZaehler').indexed) z['Zähler'] as String: i + 1,
  };

  final nebenkosten = mappe.bereich('nebenkosten') as Map<String, dynamic>;
  final eck = nebenkosten['eckdaten'] as Map<String, dynamic>;
  final bau = mappe.bereich('baufinanzierung')['eingaben'] as Map<String, dynamic>;

  // Fläche und Personen stehen auch an der Wohnung, wie nach einer Umstellung.
  final wohnung = await ersteWohnung(db);
  await (db.update(db.objekte)..where((o) => o.id.equals(wohnung))).write(ObjekteCompanion(
    wohnflaeche: Value((eck['wohnflaeche'] as num).toDouble()),
    personen: Value((eck['personen'] as num).toInt()),
  ));

  await db.batch((b) {
    b.insertAll(db.abrechnungen, [
      for (final z in mappe.zeilen('tblAbrechnungen'))
        AbrechnungenCompanion.insert(
          name: z['Abrechnung'] as String,
          faelligAm: Value(datumAus(z['Fällig am'])),
          betrag: (z['Betrag'] as num).toDouble(),
          quelle: Value(z['Quelle'] as String? ?? ''),
          beruecksichtigen: Value(z['Berücksichtigen'] == 'Ja'),
        ),
    ]);
    b.insertAll(db.budgets, [
      for (final z in (mappe.bereich('budget')['zeilen'] as List).cast<Map<String, dynamic>>())
        BudgetsCompanion.insert(
          kategorie: z['kategorie'] as String,
          betrag: (z['budget'] as num).toDouble(),
        ),
    ]);
    b.insertAll(db.vermoegenspositionen, [
      for (final z in mappe.zeilen('tblVermoegen'))
        VermoegenspositionenCompanion.insert(
          bezeichnung: z['Position'] as String,
          art: z['Art'] as String,
          institut: Value(z['Institut'] as String? ?? ''),
          stand: (z['Stand'] as num).toDouble(),
          standPer: Value(datumAus(z['Stand per'])),
          liquide: Value(z['Liquide'] == 'Ja'),
          notiz: Value(z['Notiz'] as String? ?? ''),
        ),
    ]);
    b.insertAll(db.sparziele, [
      for (final z in mappe.zeilen('tblSparziele'))
        SparzieleCompanion.insert(
          name: z['Sparziel'] as String,
          prioritaet: Value(z['Priorität'] as String),
          zielbetrag: (z['Zielbetrag'] as num).toDouble(),
          zieldatum: Value(datumAus(z['Zieldatum'])),
          bereitsGespart: Value((z['Bereits gespart'] as num).toDouble()),
          geplanteRate: Value((z['Geplante Rate'] as num).toDouble()),
        ),
    ]);
    b.insertAll(db.vermoegensstaende, [
      for (final z in mappe.zeilen('tblVermoegensverlauf'))
        VermoegensstaendeCompanion.insert(
          monat: datumAus(z['Monat'])!,
          vermoegen: (z['Vermögen'] as num).toDouble(),
          schulden: (z['Schulden'] as num).toDouble(),
        ),
    ]);
    b.insertAll(db.zaehler, [
      for (final z in mappe.zeilen('tblZaehler'))
        ZaehlerCompanion.insert(
          id: Value(zaehlerIds[z['Zähler']]!),
          name: z['Zähler'] as String,
          medium: z['Medium'] as String,
          zaehlernummer: Value(z['Zählernummer'] as String? ?? ''),
          einheit: Value(z['Einheit'] as String? ?? ''),
          abrechnungsbeginn: Value(datumAus(z['Abrechnungsbeginn'])),
          standBeiBeginn: Value((z['Stand bei Beginn'] as num).toDouble()),
          objektId: Value(wohnung),
        ),
    ]);
    // Der Tarif der Mappe ist der erste und einzige Preisstand jedes Zählers.
    b.insertAll(db.preisstaende, [
      for (final z in mappe.zeilen('tblZaehler'))
        PreisstaendeCompanion.insert(
          id: Value(zaehlerIds[z['Zähler']]!),
          zaehlerId: zaehlerIds[z['Zähler']]!,
          gueltigAb: datumAus(z['Abrechnungsbeginn'])!,
          anbieter: Value(z['Anbieter'] as String? ?? ''),
          abschlagMonat: Value((z['Abschlag Monat'] as num).toDouble()),
        ),
    ]);
    b.insertAll(db.preisbestandteile, [
      for (final z in mappe.zeilen('tblZaehler')) ...[
        PreisbestandteileCompanion.insert(
          preisstandId: zaehlerIds[z['Zähler']]!,
          position: 0,
          bezeichnung: 'Arbeitspreis',
          art: 'einheit',
          betrag: (z['Arbeitspreis'] as num).toDouble(),
        ),
        PreisbestandteileCompanion.insert(
          preisstandId: zaehlerIds[z['Zähler']]!,
          position: 1,
          bezeichnung: 'Grundpreis',
          art: 'monat',
          betrag: (z['Grundpreis Monat'] as num).toDouble(),
        ),
      ],
    ]);
    b.insertAll(db.zaehlerstaende, [
      for (final z in mappe.zeilen('tblZaehlerstaende'))
        ZaehlerstaendeCompanion.insert(
          zaehlerId: zaehlerIds[z['Zähler']]!,
          datum: datumAus(z['Datum'])!,
          stand: (z['Zählerstand'] as num).toDouble(),
          notiz: Value(z['Notiz'] as String? ?? ''),
        ),
    ]);
    b.insert(
      db.nebenkosteneckdaten,
      NebenkosteneckdatenCompanion.insert(
        id: const Value(1),
        wohnform: Value(eck['wohnform'] as String),
        von: Value(datumAus(eck['von'])),
        bis: Value(datumAus(eck['bis'])),
        erhaltenAm: Value(datumAus(eck['erhaltenAm'])),
        wohnflaeche: Value((eck['wohnflaeche'] as num).toDouble()),
        wohnflaecheHaus: Value((eck['wohnflaecheHaus'] as num).toDouble()),
        personen: Value((eck['personen'] as num).toInt()),
        personenHaus: Value((eck['personenHaus'] as num).toInt()),
        einheiten: Value((eck['einheiten'] as num).toInt()),
        vorauszahlungMonat: Value((eck['vorauszahlungMonat'] as num).toDouble()),
        vergleichswert: Value((nebenkosten['ergebnis']['vergleichswert'] as num).toDouble()),
        objektId: Value(wohnung),
      ),
    );
    b.insertAll(db.nebenkostenpositionen, [
      // Die Tabelle endet mit einer Summenzeile ohne Schlüssel.
      for (final z in mappe.zeilen('tblNebenkosten').where((z) => z['Schlüssel'] != null))
        NebenkostenpositionenCompanion.insert(
          kostenart: z['Kostenart'] as String,
          betrkv: Value(z['BetrKV'] == '–' ? '' : z['BetrKV'] as String),
          umlagefaehig: Value(z['Umlagefähig'] == 'Ja'),
          schluessel: z['Schlüssel'] as String,
          kostenHaus: Value((z['Kosten Haus'] as num).toDouble()),
          vorjahrAnteil: Value((z['Vorjahr Anteil'] as num).toDouble()),
          art35a: Value(z['§35a'] as String),
          anteil35a: Value((z['§35a Anteil'] as num).toDouble()),
          eckdatenId: const Value(1),
        ),
    ]);
    // In der Mappe ist die Baufinanzierung erfasst, aber nicht aktiv.
    b.insert(
      db.baufinanzierungen,
      BaufinanzierungenCompanion.insert(
        id: const Value(1),
        aktiv: Value(bau['aktiv'] == 'Ja'),
        darlehen: (bau['darlehen'] as num).toDouble(),
        sollzins: (bau['zins'] as num).toDouble(),
        tilgung: (bau['tilgung'] as num).toDouble(),
        ersteRate: datumAus(bau['ersteRate'])!,
        bindungJahre: (bau['bindungJahre'] as num).toInt(),
        sondertilgung: Value((bau['sondertilgung'] as num).toDouble()),
        restlaufzeitJahre: Value((bau['restlaufzeitJahre'] as num).toInt()),
        stressZins: Value((bau['stressZins'] as num).toDouble()),
        anschlussZins: Value((bau['anschlussZins'] as num).toDouble()),
      ),
    );
    // Das laufende Jahr der Mappe rechnet die App selbst.
    b.insertAll(db.jahre, [
      for (final z in mappe.zeilen('tblJahre').where((z) => z['Status'] == 'archiviert'))
        JahreCompanion.insert(
          jahr: Value((z['Jahr'] as num).toInt()),
          einnahmen: (z['Einnahmen'] as num).toDouble(),
          ausgaben: (z['Ausgaben'] as num).toDouble(),
          gesamtvermoegen: (z['Gesamtvermögen'] as num).toDouble(),
          schulden: (z['Schulden'] as num).toDouble(),
          steuerErgebnis: Value((z['Steuer-Ergebnis'] as num?)?.toDouble()),
          nebenkostenErgebnis: Value((z['Nebenkosten-Ergebnis'] as num?)?.toDouble()),
          zinskosten: Value((z['Zinskosten'] as num).toDouble()),
          notiz: Value(z['Notiz'] as String? ?? ''),
        ),
    ]);
    // Die App hat eine eigene Checkliste; erledigt ist, was in der Mappe
    // erledigt ist und in beiden Listen steht.
    b.insertAll(db.erledigteAufgaben, [
      for (final z in mappe.zeilen('tblCheckliste').where((z) => z['Erledigt'] == 'Ja'))
        for (final a in checkliste.where((a) => a.aufgabe == z['Aufgabe']))
          ErledigteAufgabenCompanion.insert(schluessel: a.schluessel),
    ]);
    b.insertAll(db.termine, [
      for (final z in mappe.zeilen('tblTermine'))
        TermineCompanion.insert(
          datum: datumAus(z['Datum'])!,
          termin: z['Termin'] as String,
          bereich: Value(z['Bereich'] as String),
        ),
    ]);
    b.insertAll(db.einnahmen, [
      for (final z in mappe.zeilen('tblEinnahmen'))
        EinnahmenCompanion.insert(
          bezeichnung: z['Bezeichnung'] as String,
          kategorie: z['Kategorie'] as String,
          betrag: (z['Betrag'] as num).toDouble(),
          intervall: z['Intervall'] as String,
          beginn: Value(datumAus(z['Beginn'])),
          ende: Value(datumAus(z['Ende'])),
          notiz: Value(z['Notiz'] as String? ?? ''),
        ),
    ]);
    b.insertAll(db.ausgaben, [
      for (final z in mappe.zeilen('tblAusgaben'))
        AusgabenCompanion.insert(
          bezeichnung: z['Bezeichnung'] as String,
          kategorie: z['Kategorie'] as String,
          art: z['Art'] as String,
          betrag: (z['Betrag'] as num).toDouble(),
          intervall: z['Intervall'] as String,
          beginn: Value(datumAus(z['Beginn'])),
          ende: Value(datumAus(z['Ende'])),
          notiz: Value(z['Notiz'] as String? ?? ''),
        ),
    ]);
    b.insertAll(db.vertraege, [
      for (final z in mappe.zeilen('tblVertraege'))
        VertraegeCompanion.insert(
          name: z['Vertrag'] as String,
          anbieter: Value(z['Anbieter'] as String? ?? ''),
          kategorie: z['Kategorie'] as String,
          betrag: (z['Betrag'] as num).toDouble(),
          intervall: z['Intervall'] as String,
          status: Value(z['Status'] as String),
          beginn: Value(datumAus(z['Beginn'])),
          mindestlaufzeitMonate: Value((z['MLZ Monate'] as num).toInt()),
          verlaengerungMonate: Value((z['Verlängerung Monate'] as num).toInt()),
          kuendigungsfristMonate: Value((z['Kündigungsfrist Monate'] as num).toInt()),
        ),
    ]);
    b.insertAll(db.kredite, [
      // Die Tabelle endet mit einer Summenzeile ohne Datum der ersten Rate.
      for (final z in mappe.zeilen('tblKredite').where((z) => z['Erste Rate'] != null))
        KrediteCompanion.insert(
          name: z['Kredit'] as String,
          bank: Value(z['Bank'] as String? ?? ''),
          kreditsumme: (z['Kreditsumme'] as num).toDouble(),
          zinssatz: (z['Zinssatz'] as num).toDouble(),
          laufzeitMonate: (z['Laufzeit Monate'] as num).toInt(),
          ersteRate: datumAus(z['Erste Rate'])!,
          erfasstAb: Value(datumAus(z['Erfasst ab'])),
          anteilPerson1: Value((z['Anteil Person 1'] as num).toDouble()),
          verwendung: Value(z['Verwendung'] as String? ?? 'Konsum'),
        ),
    ]);
    b.insertAll(db.buchungen, [
      for (final z in mappe.zeilen('tblBuchungen'))
        BuchungenCompanion.insert(
          datum: datumAus(z['Datum'])!,
          beschreibung: z['Beschreibung'] as String,
          kategorie: z['Kategorie'] as String,
          typ: z['Typ'] as String,
          betrag: (z['Betrag'] as num).toDouble(),
        ),
    ]);
    b.insertAll(db.zahlungen, [
      for (final z in mappe.zeilen('tblZahlungen'))
        ZahlungenCompanion.insert(
          datum: datumAus(z['Datum'])!,
          zahlungsart: z['Zahlungsart'] as String,
          zuordnung: z['Zuordnung'] as String,
          betrag: (z['Betrag'] as num).toDouble(),
          notiz: Value(z['Notiz'] as String? ?? ''),
          gezahltVon: Value(z['Gezahlt von'] as String? ?? 'Gemeinsam'),
        ),
    ]);
    // Die beiden letzten Zeilen der Mappe übernimmt die App selbst aus der
    // Nebenkostenabrechnung.
    b.insertAll(db.steuerbelege, [
      for (final z in mappe.zeilen('tblSteuerbelege'))
        if (!(z['Notiz'] as String? ?? '').startsWith('automatisch'))
          SteuerbelegeCompanion.insert(
            datum: datumAus(z['Datum'])!,
            beschreibung: z['Beschreibung'] as String,
            steuerkategorie: z['Steuerkategorie'] as String,
            person: Value(z['Person'] as String),
            betrag: (z['Betrag'] as num).toDouble(),
            erstattung: Value((z['Erstattung'] as num? ?? 0).toDouble()),
            belegVorhanden: Value(z['Beleg vorhanden'] == 'Ja'),
            notiz: Value(z['Notiz'] as String? ?? ''),
          ),
    ]);
    for (final (person, spalte) in const [('Person 1', 'person1'), ('Person 2', 'person2')]) {
      b.insert(
        db.steuerangaben,
        SteuerangabenCompanion.insert(
          steuerjahr: steuerjahr,
          person: person,
          bruttolohn: Value(eingabe(steuerzeilen, 'bruttolohn', spalte)),
          lohnsteuer: Value(eingabe(steuerzeilen, 'lohnsteuer', spalte)),
          solidaritaetszuschlag: Value(eingabe(steuerzeilen, 'soli', spalte)),
          kirchensteuer: Value(eingabe(steuerzeilen, 'kirchensteuer', spalte)),
          rvArbeitnehmer: Value(eingabe(steuerzeilen, 'rvArbeitnehmer', spalte)),
          rvArbeitgeber: Value(eingabe(steuerzeilen, 'rvArbeitgeber', spalte)),
          krankenversicherung: Value(eingabe(steuerzeilen, 'kv', spalte)),
          pflegeversicherung: Value(eingabe(steuerzeilen, 'pv', spalte)),
          arbeitslosenversicherung: Value(eingabe(steuerzeilen, 'av', spalte)),
          entfernungKm: Value(eingabe(steuerzeilen, 'entfernungKm', spalte)),
          arbeitstage: Value(eingabe(steuerzeilen, 'arbeitstage', spalte).toInt()),
          homeofficeTage: Value(eingabe(steuerzeilen, 'homeofficeTage', spalte).toInt()),
        ),
      );
      b.insert(
        db.rentenangaben,
        RentenangabenCompanion.insert(
          person: person,
          rentenbeginn: Value(
            datumAus((rentenzeilen['abweichenderRentenbeginn'] as Map<String, dynamic>)[spalte]),
          ),
          gesetzlicheRente: Value(eingabe(rentenzeilen, 'gesetzlicheRente', spalte)),
          betriebsrente: Value(eingabe(rentenzeilen, 'betriebsrente', spalte)),
          privateRente: Value(eingabe(rentenzeilen, 'privateRente', spalte)),
          ertragsanteil: Value(eingabe(steuerzeilen, 'ertragsanteil', spalte)),
          wunscheinkommen: Value(eingabe(rentenzeilen, 'wunscheinkommen', spalte)),
          rentendauerJahre: Value(eingabe(rentenzeilen, 'rentendauerJahre', spalte).toInt()),
          rendite: Value(eingabe(rentenzeilen, 'rendite', spalte)),
          angespart: Value(eingabe(rentenzeilen, 'angespart', spalte)),
        ),
      );
    }
  });

  // Blatt Zuschüsse: Haushalt, Wohnung und das Szenario „beide in Rente“.
  final zuschuesse = mappe.bereich('zuschuesse') as Map<String, dynamic>;
  final angaben = zuschuesse['eingaben'] as Map<String, dynamic>;
  final sonstige =
      (zuschuesse['einkommen'] as Map<String, dynamic>)['sonstige'] as Map<String, dynamic>;
  final wohngeld = zuschuesse['wohngeld'] as Map<String, dynamic>;
  Object? szenario(String zeile) => (wohngeld[zeile] as Map<String, dynamic>)['szenario'];
  double betrag(Object? wert) => (wert as num?)?.toDouble() ?? 0;
  await db.into(db.zuschussangaben).insert(
        ZuschussangabenCompanion.insert(
          id: const Value(1),
          mietenstufe: Value(angaben['mietenstufe'] as String),
          erwachsene: Value((angaben['erwachsene'] as num).toInt()),
          bruttokaltmiete: Value(betrag(angaben['bruttokaltmiete'])),
          heizkosten: Value(betrag(angaben['heizkosten'])),
          alleinerziehend: Value(angaben['alleinerziehend'] as bool),
          schwerbehinderte: Value((angaben['schwerbehinderte'] as num).toInt()),
          unterhalt: Value(betrag(angaben['unterhalt'])),
          freibetragGrundrente: Value(betrag(angaben['freibetragGrundrente'])),
          wohnform: Value(angaben['wohnform'] as String),
          wohnflaeche: Value(betrag(angaben['wohnflaeche'])),
          zinsen: Value(betrag(angaben['zinsenManuell'])),
          tilgung: Value(betrag(angaben['tilgungManuell'])),
          grundsteuer: Value(betrag(angaben['grundsteuer'])),
          verwaltungskosten: Value(betrag(angaben['verwaltungskosten'])),
          kalteNebenkosten: Value(betrag(angaben['kalteNebenkosten'])),
          sonstigeEinkuenfte1: Value(betrag(sonstige['person1'])),
          sonstigeEinkuenfte2: Value(betrag(sonstige['person2'])),
          szenarioMitglieder: Value((szenario('haushaltsmitglieder') as num).toInt()),
          szenarioWohnform: Value(szenario('wohnform') as String),
        ),
      );

  // Blatt Szenarien: Annahmen, Mehr- und Minderausgaben und das eigene Szenario.
  final szenarien = mappe.bereich('szenarien') as Map<String, dynamic>;
  final annahmen = szenarien['annahmen'] as Map<String, dynamic>;
  final spalten = szenarien['spalten'] as Map<String, dynamic>;
  double zelle(String spalte, String zeile) =>
      betrag((spalten[spalte] as Map<String, dynamic>)[zeile]);
  await db.into(db.szenarioangaben).insert(
        SzenarioangabenCompanion.insert(
          id: const Value(1),
          algOhneKind: Value(betrag(annahmen['algOhneKind'])),
          algMitKind: Value(betrag(annahmen['algMitKind'])),
          abschlagJeMonat: Value(betrag(annahmen['abschlagJeMonat'])),
          fruehesterRentenbeginn: Value((annahmen['fruehesterRentenbeginn'] as num).toInt()),
          mehrausgabenJobverlust1: Value(zelle('jobverlust1', 'mehrausgaben')),
          mehrausgabenJobverlust2: Value(zelle('jobverlust2', 'mehrausgaben')),
          mehrausgabenRente63: Value(zelle('rente63', 'mehrausgaben')),
          eigenesWegfall: Value(zelle('eigenes', 'wegfall')),
          eigenesErsatz: Value(zelle('eigenes', 'ersatz')),
          eigenesMehrausgaben: Value(zelle('eigenes', 'mehrausgaben')),
        ),
      );

  // Blatt Kontoimport: Die Stichwörter der Mappe – samt ihrer Beispiel-Anbieter –
  // ersetzen die Startliste; dazu kommen die eingelesenen Buchungen.
  await db.delete(db.stichworte).go();
  await db.batch((b) {
    b.insertAll(db.stichworte, [
      for (final (i, z) in mappe.zeilen('tblStichworte').indexed)
        StichworteCompanion.insert(
          position: i + 1,
          stichwort: z['Stichwort'] as String,
          kategorie: z['Kategorie'] as String,
          ziel: Value(z['Ziel'] as String),
        ),
    ]);
    b.insertAll(db.importzeilen, [
      for (final z in mappe.zeilen('tblImport'))
        ImportzeilenCompanion.insert(
          buchungstag: datumAus(z['Buchungstag'])!,
          verwendungszweck: z['Verwendungszweck / Empfänger'] as String,
          betrag: (z['Betrag'] as num).toDouble(),
          kategorieManuell: Value((z['Kategorie manuell'] as String?) ?? ''),
        ),
    ]);
  });
}
