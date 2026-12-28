import 'db/datenbank.dart';
import 'db/umstellungsbericht.dart';

/// Sieht nach einer Umstellung nach, ob die Datei der Datenbank in Ordnung ist
/// und ob von den Einträgen von vorher keiner fehlt. Verglichen wird mit der
/// Kopie, die vor der Umstellung entstanden ist – nur lesend.
class Umstellungspruefung {
  /// [ausnahmen] ersetzt in Tests die Liste [absichtlich].
  Umstellungspruefung(this._db, {Map<int, Set<String>> ausnahmen = absichtlich})
      : _ausnahmeliste = ausnahmen;

  final AppDatenbank _db;
  final Map<int, Set<String>> _ausnahmeliste;

  /// Tabellen mit Grunddaten: Sie dürfen bei einer Umstellung und beim
  /// Nachtragen wachsen.
  static const wachsend = {
    'einstellungen',
    'listenwerte',
    'intervalle',
    'parameterwerte',
    'versicherungen',
    'stichworte',
  };

  /// Tabellen, deren Zeilenzahl ein Schritt mit Absicht ändert oder die er
  /// entfernt: Stand des Schritts → Tabellen. Wer einen solchen Schritt
  /// schreibt, trägt ihn hier ein.
  static const absichtlich = <int, Set<String>>{};

  /// Wie die Tabellen in einem Befund heißen – so, wie die App die Dinge
  /// nennt. Jede Tabelle des Schemas steht hier; eine, die es nicht mehr gibt,
  /// erscheint mit ihrem Namen in der Datenbank.
  static const bezeichnungen = {
    'einnahmen': 'Einnahmen',
    'ausgaben': 'Ausgaben',
    'vertraege': 'Verträge',
    'einnahmenstaende': 'Betragsänderungen der Einnahmen',
    'ausgabenstaende': 'Betragsänderungen der Ausgaben',
    'beitragsaenderungen': 'Beitragsänderungen der Verträge',
    'kredite': 'Kredite',
    'zahlungen': 'Zahlungen',
    'buchungen': 'Haushaltsbuch',
    'termine': 'Termine',
    'abrechnungen': 'Einmalige Posten',
    'budgets': 'Budgets',
    'budgetstaende': 'Budgetänderungen',
    'vermoegenspositionen': 'Vermögen',
    'sparziele': 'Sparziele',
    'vermoegensstaende': 'Vermögensverlauf',
    'zaehler': 'Zähler',
    'zaehlerstaende': 'Ablesungen',
    'preisstaende': 'Preisstände',
    'preisbestandteile': 'Preisbestandteile',
    'zaehlergutschriften': 'Gutschriften der Zähler',
    'lieferungen': 'Lieferungen',
    'zaehlerabrechnungen': 'Jahresabrechnungen der Zähler',
    'nebenkosteneckdaten': 'Abrechnungen der Nebenkosten',
    'nebenkostenpositionen': 'Kostenpositionen der Nebenkosten',
    'baufinanzierungen': 'Baufinanzierung',
    'jahre': 'Mehrjahresübersicht',
    'erledigte_aufgaben': 'Checkliste zum Jahreswechsel',
    'steuerbelege': 'Steuerbelege',
    'steuerangaben': 'Lohnangaben der Steuer',
    'steuerjahre': 'Steuerjahre',
    'rentenangaben': 'Angaben zur Rente',
    'rentenanpassungen': 'Rentenanpassungen',
    'zuschussangaben': 'Angaben zu den Zuschüssen',
    'szenarioangaben': 'Angaben zu den Szenarien',
    'versicherungen': 'Versicherungscheck',
    'stichworte': 'Stichwörter des Kontoimports',
    'importzeilen': 'Kontoimport',
    'personen': 'Personen',
    'intervalle': 'Zahlungsintervalle',
    'listenwerte': 'Auswahllisten',
    'einstellungen': 'Einstellungen',
    'parameterwerte': 'Steuerparameter',
    'konten': 'Konten',
    'kontoabgleiche': 'Kontoabgleiche',
    'importlaeufe': 'Einlesevorgänge des Kontoimports',
    'importverlauf': 'Importverlauf des Kontoimports',
    'erledigte_termine': 'Erledigte Termine',
    'steuererklaerungen': 'Steuererklärungen',
    'steuerhaushalte': 'Angaben des Haushalts je Steuerjahr',
    'steuerpersonen': 'Steuerangaben je Person',
    'steuervorauszahlungen': 'Vorauszahlungen ans Finanzamt',
    'bewilligungen': 'Bewilligungen',
    'objekte': 'Wohnungen und Häuser',
  };

  /// Befund, wenn SQLite an der Datei etwas auszusetzen hat.
  static const dateiBeschaedigt = 'Die Datei der Datenbank ist beschädigt.';

  /// Befund, wenn sich die Datei gar nicht prüfen ließ – etwa weil ein anderes
  /// Programm sie gerade sperrt. Beschädigt ist sie damit nicht.
  static const dateiNichtPruefbar = 'Die Datei der Datenbank ließ sich nicht prüfen.';

  static String _bezeichnung(String tabelle) => bezeichnungen[tabelle] ?? '„$tabelle“';

  static String _eintraege(int anzahl) => anzahl == 1 ? '1 Eintrag' : '$anzahl Einträge';

  /// Prüft die Datenbank nach der Umstellung aus [bericht]. [kopie] ist der
  /// volle Pfad der Kopie von vorher oder `null`; ohne lesbare Kopie wird nur
  /// die Datei geprüft. Nicht innerhalb einer Transaktion aufrufen.
  ///
  /// Verglichen wird jede Tabelle, die es vorher gab: Grunddaten ([wachsend])
  /// dürfen mehr Einträge haben, alle anderen müssen gleich viele haben –
  /// außer ein Schritt der Umstellung ändert das mit Absicht ([absichtlich]).
  ///
  /// Wirft nie: Sie läuft beim Start, und an ihr darf er nicht scheitern.
  /// Lässt sich die Datei nicht prüfen, ist sie nicht als in Ordnung erwiesen
  /// – das Ergebnis nennt dann [dateiNichtPruefbar] statt [dateiBeschaedigt].
  Future<Pruefergebnis> pruefe(Umstellungsbericht bericht, {required String? kopie}) async {
    bool heil;
    String? schadenstext;
    try {
      heil = await _db.unbeschaedigt();
      if (!heil) schadenstext = dateiBeschaedigt;
    } catch (_) {
      heil = false;
      schadenstext = dateiNichtPruefbar;
    }
    final schaden = [?schadenstext];
    if (kopie != null) {
      try {
        final abweichungen =
            await _db.mitAngehaengter(kopie, (vorher) => _vergleiche(bericht, vorher));
        return Pruefergebnis(
          dateiInOrdnung: heil,
          verglichen: true,
          abweichungen: [...schaden, ...abweichungen],
        );
      } catch (_) {
        // Eine Kopie, die fehlt oder sich nicht lesen lässt, ist kein Schaden
        // an den Daten.
      }
    }
    return Pruefergebnis(dateiInOrdnung: heil, verglichen: false, abweichungen: schaden);
  }

  /// Was sich gegenüber der angehängten Kopie [vorher] geändert hat, ohne
  /// dass ein Schritt der Umstellung aus [bericht] es so will.
  Future<List<String>> _vergleiche(Umstellungsbericht bericht, String vorher) async {
    final ausgenommen = {
      for (final schritt in _ausnahmeliste.entries)
        if (bericht.von < schritt.key && schritt.key <= bericht.nach) ...schritt.value,
    };
    final jetzt = (await _tabellen('main')).toSet();
    final abweichungen = <String>[];
    for (final tabelle in await _tabellen(vorher)) {
      if (ausgenommen.contains(tabelle)) continue;
      if (!jetzt.contains(tabelle)) {
        abweichungen.add('${_bezeichnung(tabelle)}: Tabelle fehlt');
        continue;
      }
      final davor = await _anzahl(vorher, tabelle);
      final danach = await _anzahl('main', tabelle);
      if (wachsend.contains(tabelle) ? danach < davor : danach != davor) {
        abweichungen.add('${_bezeichnung(tabelle)}: ${_eintraege(danach)} statt $davor');
      }
    }
    return abweichungen;
  }

  /// Die Tabellen der Datenbank [schema] in der Reihenfolge, in der sie
  /// angelegt wurden – ohne die von SQLite.
  Future<List<String>> _tabellen(String schema) async {
    final zeilen = await _db
        .customSelect("SELECT name FROM $schema.sqlite_master WHERE type = 'table' "
            "AND name NOT LIKE 'sqlite_%' ORDER BY rowid")
        .get();
    return [for (final zeile in zeilen) zeile.read<String>('name')];
  }

  Future<int> _anzahl(String schema, String tabelle) async {
    final name = tabelle.replaceAll('"', '""');
    final zeile =
        await _db.customSelect('SELECT COUNT(*) AS anzahl FROM $schema."$name"').getSingle();
    return zeile.read<int>('anzahl');
  }
}
