import 'package:material_ui/material_ui.dart';

/// Gruppen der Seitenleiste in der Reihenfolge des Figma-Entwurfs: nach Thema,
/// nicht nach der Reihenfolge, in der die Module entstanden sind.
enum Modulgruppe {
  uebersicht('Übersicht'),
  haushalt('Haushalt'),
  vermoegenWohnen('Vermögen & Wohnen'),
  steuerVorsorge('Steuer & Vorsorge'),

  /// Steht ohne Überschrift am unteren Rand der Seitenleiste.
  system('');

  const Modulgruppe(this.titel);
  final String titel;
}

/// Die Module der App in der Reihenfolge der Seitenleiste. Zweck, Eingaben und
/// Ergebnisse stammen aus dem Blatt „Module & Screens“ der Spezifikation.
enum Modul {
  dashboard(
    'Dashboard',
    Icons.dashboard_outlined,
    Modulgruppe.uebersicht,
    zweck: 'Kennzahlen, Diagramme und Warnungen auf einen Blick',
    eingaben: 'Keine eigenen Eingaben – wertet alle Module aus',
    ergebnisse: 'Ø Einnahmen und Ausgaben, Sparquote, Restschuld, Kontostand, Hinweiszähler',
    excelBlaetter: 'Dashboard',
  ),
  jahresplan(
    'Jahresplan',
    Icons.calendar_month_outlined,
    Modulgruppe.uebersicht,
    zweck: '12-Monats-Cashflow Plan und Ist inklusive einmaliger Posten',
    eingaben: 'Alle Planungstabellen, Buchungen, einmalige Posten',
    ergebnisse: 'Saldo, Kontostand kumuliert, Abweichung',
    excelBlaetter: 'Jahresplan',
  ),
  jahresabschluss(
    'Jahresabschluss',
    Icons.task_alt,
    Modulgruppe.uebersicht,
    zweck: 'Plan/Ist-Abschluss, Archiv, neues Jahr anlegen',
    eingaben: 'Alle Module',
    ergebnisse: 'Jahreswerte einfrieren, neues Planjahr, Daten archivieren',
    excelBlaetter: 'Jahresabschluss, Jahreswechsel, Mehrjahresübersicht',
  ),
  termine(
    'Termine & Fristen',
    Icons.notifications_outlined,
    Modulgruppe.uebersicht,
    zweck: 'Alle Fristen gesammelt, mit Erinnerungen',
    eingaben: 'Fristen aus allen Modulen und eigene Termine',
    ergebnisse: 'Sortierte Liste mit Dringlichkeit',
    excelBlaetter: 'Termine & Fristen',
  ),
  posten(
    'Einnahmen & Ausgaben',
    Icons.swap_vert,
    Modulgruppe.haushalt,
    zweck: 'Wiederkehrende Posten mit Intervall und Laufzeit',
    eingaben: 'Einnahmen, Ausgaben',
    ergebnisse: 'Monatswert = Betrag × Zahlungen pro Jahr / 12',
    excelBlaetter: 'Einnahmen, Ausgaben',
  ),
  vertraege(
    'Verträge',
    Icons.description_outlined,
    Modulgruppe.haushalt,
    zweck: 'Vertragsverwaltung mit Kündigungsfristen und Zahlungscheck',
    eingaben: 'Verträge, Zahlungen',
    ergebnisse: 'Nächstes kündbares Ende, Kündigen bis, Tage bis Frist, Abweichungen',
    excelBlaetter: 'Verträge',
  ),
  kredite(
    'Kredite & Tilgungsplan',
    Icons.credit_card_outlined,
    Modulgruppe.haushalt,
    zweck: 'Ratenkredite mit Soll/Ist, Sondertilgung, Zinsen und Aufteilung nach Personen',
    eingaben: 'Kredite, Zahlungen',
    ergebnisse: 'Rate, Restschuld (Plan und Ist), Zinsanteile, Tilgungsplan je Monat',
    excelBlaetter: 'Kredite, Tilgungsplan',
  ),
  haushaltsbuch(
    'Haushaltsbuch',
    Icons.list_alt_outlined,
    Modulgruppe.haushalt,
    zweck: 'Ist-Buchungen von Hand oder aus dem Kontoimport per CSV',
    eingaben: 'Buchungen, Kontoauszüge, Stichwörter',
    ergebnisse: 'Kategoriezuordnung, Dubletten-Erkennung',
    excelBlaetter: 'Haushaltsbuch, Kontoimport',
  ),
  budget(
    'Budget',
    Icons.pie_chart_outline,
    Modulgruppe.haushalt,
    zweck: 'Monatsbudget je Kategorie, Soll und Ist',
    eingaben: 'Budgets, Buchungen',
    ergebnisse: 'Rest, Verbrauch in Prozent, Status',
    excelBlaetter: 'Budget',
  ),
  vermoegen(
    'Vermögen & Sparziele',
    Icons.bar_chart_outlined,
    Modulgruppe.vermoegenWohnen,
    zweck: 'Konten und Depot, Notgroschen, Sparziele',
    eingaben: 'Vermögenspositionen, Sparziele',
    ergebnisse: 'Nettovermögen, Reichweite des Notgroschens, nötige Sparrate',
    excelBlaetter: 'Vermögen, Sparziele',
  ),
  baufinanzierung(
    'Baufinanzierung',
    Icons.home_outlined,
    Modulgruppe.vermoegenWohnen,
    zweck: 'Zinsbindung, Anschlussfinanzierung, Stresstest',
    eingaben: 'Darlehen, Zins, Tilgung, Zinsbindung, Sondertilgung',
    ergebnisse: 'Restschuld am Ende der Zinsbindung, Anschlussrate je Zinssatz',
    excelBlaetter: 'Baufinanzierung',
  ),
  zaehler(
    'Zähler & Nebenkosten',
    Icons.speed_outlined,
    Modulgruppe.vermoegenWohnen,
    zweck: 'Wohnungen, Zählerstände, Prognose der Jahresabrechnung, Nebenkosten und Hausgeld',
    eingaben: 'Wohnungen, Zähler, Zählerstände, Abrechnungen',
    ergebnisse: 'Verbrauch, Prognose Guthaben oder Nachzahlung, Ergebnis je Abrechnung, § 35a',
    excelBlaetter: 'Zähler & Tarife, Zählerstände, Verbrauchsanalyse, Nebenkosten',
  ),
  steuer(
    'Steuer',
    Icons.percent,
    Modulgruppe.steuerVorsorge,
    zweck: 'Steuerschätzung je Anlage und Belegsammlung',
    eingaben: 'Steuerbelege, Personen, Parameter',
    ergebnisse: 'Zu versteuerndes Einkommen, Einkommensteuer, Soli, Kirchensteuer, Erstattung',
    excelBlaetter: 'Steuer, Steuerbelege',
  ),
  rente(
    'Rente',
    Icons.hourglass_empty,
    Modulgruppe.steuerVorsorge,
    zweck: 'Rentenbeginn, Besteuerungsanteil, Netto-Rente, Lücke, Aktivrente',
    eingaben: 'Personen, Renten-Eingaben',
    ergebnisse: 'Regelaltersgrenze, Besteuerungsanteil, Kapitalbedarf, Sparrate',
    excelBlaetter: 'Rente',
  ),
  zuschuesse(
    'Zuschüsse',
    Icons.add_circle_outline,
    Modulgruppe.steuerVorsorge,
    zweck: 'Wohngeld und Lastenzuschuss, Kinderzuschlag, weitere Leistungen',
    eingaben: 'Haushalt, Einkommen, Wohnkosten',
    ergebnisse: 'Wohngeld nach § 19 WoGG, Anspruchsprüfung',
    excelBlaetter: 'Zuschüsse',
  ),
  versicherungscheck(
    'Versicherungscheck',
    Icons.shield_outlined,
    Modulgruppe.steuerVorsorge,
    zweck: 'Bedarf im Vergleich zu vorhandenen Versicherungen',
    eingaben: 'Versicherungen, Verträge',
    ergebnisse: 'Status fehlt, doppelt oder in Ordnung',
    excelBlaetter: 'Versicherungscheck',
  ),
  szenarien(
    'Szenarien',
    Icons.account_tree_outlined,
    Modulgruppe.steuerVorsorge,
    zweck: 'Jobverlust, Rente mit 63, Zinsanstieg',
    eingaben: 'Basiswerte aus dem Plan',
    ergebnisse: 'Saldo je Szenario, Reichweite der Reserven',
    excelBlaetter: 'Szenarien',
  ),
  einstellungen(
    'Einstellungen',
    Icons.tune,
    Modulgruppe.system,
    zweck: 'Personen, Listen und Parameter je Jahr',
    eingaben: 'Personen, Auswahllisten, Steuer- und Sozialparameter',
    ergebnisse: 'Parameter versioniert je Jahr',
    excelBlaetter: 'Einstellungen',
  ),
  hilfe(
    'Hilfe',
    Icons.help_outline,
    Modulgruppe.system,
    zweck: 'Version und Updates, Kurzanleitung, Lizenz',
    eingaben: 'Keine – fragt auf Wunsch bei GitHub nach der neuesten Version',
    ergebnisse: 'Hinweis auf eine neue Version, Update per Installationsprogramm',
    excelBlaetter: '',
  );

  const Modul(
    this.titel,
    this.icon,
    this.gruppe, {
    required this.zweck,
    required this.eingaben,
    required this.ergebnisse,
    required this.excelBlaetter,
  });

  final String titel;
  final IconData icon;
  final Modulgruppe gruppe;

  final String zweck;
  final String eingaben;
  final String ergebnisse;

  /// Blätter der Excel-Finanzmappe, die dieses Modul ablöst; leer, wenn es in
  /// der Mappe nichts Entsprechendes gab.
  final String excelBlaetter;
}
