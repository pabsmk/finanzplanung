import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../app/datenbankstart.dart';
import '../../app/sicherungslauf.dart';
import '../../core/excel/datum.dart' show plusTage;
import '../../core/format.dart';
import '../../data/buchungen_repository.dart'
    show buchungstypAusgabe, buchungstypEinnahme, buchungstypErstattung;
import '../../data/datenpruefung_repository.dart';
import '../../data/db/datenbank.dart';
import '../../data/kredite_repository.dart';
import '../../data/nebenkosten_repository.dart' show AbrechnungFehlt;
import '../../data/posten_repository.dart';
import '../../data/vertraege_repository.dart';
import '../../data/wohnungen_repository.dart' show WohnungFehlt;
import '../../data/zahlungsziel.dart';
import '../../domain/datenpruefung/datenpruefung.dart';
import '../../domain/konten/konten.dart' show bestandskontoName;
import '../design/tokens.dart';
import '../haushaltsbuch/buchungshinweise.dart' show Kontoseite, abgleichtext;
import '../haushaltsbuch/gegenbuchungstexte.dart'
    show festeAusgabeImAbgleich, umstellwirkung, zurUmbuchungText;
import '../haushaltsbuch/importbuchung_dialog.dart' show zuordnungText;
import '../haushaltsbuch/konten_anbieter.dart'
    show kontenRepositoryProvider, kontostaendeLadenProvider, kontostaendeProvider;
import '../kredite/kredite_anbieter.dart';
import '../posten/posten_anbieter.dart';
import '../steuer/beleg_aus_zahlung.dart' show belegBleibtText, belegGeloestText;
import '../steuer/steuer_anbieter.dart' show Belegquellen, belegquellenProvider;
import '../vertraege/vertraege_anbieter.dart';
import '../widgets/aufzaehlung.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import '../zaehler/zaehler_anbieter.dart' show zaehlerRepositoryProvider;
import '../zaehler/zaehler_hilfen.dart' show Dialogfusstext, auswahlpfeil, mengeText;
import '../zahlungen/zahlungen_anbieter.dart' show festgehaltenProvider;
import '../zahlungen/zahlungshinweise.dart' show festhaltetext;
import 'datenpruefung_anbieter.dart';
import 'einstellung_dialoge.dart' show anzahlText;
import 'einstellungen_anbieter.dart';

const _einleitung = 'Die App sucht nach Einträgen, die ins Leere zeigen oder nicht '
    'zusammenpassen: Zahlungen ohne Vertrag oder Kredit, Einträge mit einer Kategorie, die es '
    'nicht mehr gibt, Zähler und Abrechnungen ohne Wohnung und Zeilen ohne ihren Haupteintrag.';

const _einleitungNachUpdate = 'Nach dem Update hat die App deine Daten geprüft und dabei etwas '
    'gefunden, das ins Leere zeigt oder nicht zusammenpasst.';

/// Öffnet den Dialog „Daten prüfen“ und endet, wenn er wieder zu ist.
///
/// Ohne [befunde] prüft der Dialog selbst. Mit [befunde] zeigt er sofort, was
/// eine Prüfung schon gefunden hat – so öffnet ihn die App nach einem Update
/// von selbst; [nachUpdate] gibt ihm dann die Einleitung dazu.
Future<void> zeigeDatenpruefung(
  BuildContext context, {
  List<Befund>? befunde,
  bool nachUpdate = false,
}) =>
    showDialog<void>(
      context: context,
      // Was sich von selbst geöffnet hat, soll kein Klick daneben wegwischen:
      // Einen dauerhaften Hinweis auf offene Befunde gibt es nicht.
      barrierDismissible: !nachUpdate,
      builder: (_) => DatenpruefungDialog(befunde: befunde, nachUpdate: nachUpdate),
    );

/// Meldung nach dem Start: Ist die Datenbank seit dem letzten Lauf auf einen
/// neuen Stand gebracht worden, prüft die App die Daten einmal von selbst.
/// Ohne Befund bleibt sie still; mit Befund öffnet sich „Daten prüfen“. Ob der
/// Nutzer dort etwas behebt oder nicht – die Prüfung gilt als erledigt, die
/// Befunde bleiben über die Einstellungen erreichbar.
Future<void> meldeDatenpruefung(
  BuildContext context,
  WidgetRef ref,
  Startergebnis start,
) async {
  if (!ref.read(datenpruefungBeimStartProvider) || !startGilt(ref, start)) return;
  final repo = ref.read(datenpruefungRepositoryProvider);
  List<Befund> befunde;
  try {
    if (!await repo.faellig()) return;
    befunde = await repo.pruefe();
    // Wurde unterdessen ein anderer Stand zurückgeholt, gehört das Ergebnis
    // zu einer Datenbank, die schon geschlossen ist.
    if (!startGilt(ref, start)) return;
    await repo.merkeGeprueft();
  } catch (_) {
    // Auch [DatenNichtLesbar]: Die Prüfung ist nicht gelaufen. Dann bleibt die
    // Marke stehen, und der nächste Start versucht es noch einmal – am Start
    // scheitert die App an ihr nie.
    return;
  }
  while (true) {
    // Eine Handwahl oder ein Stichwort ohne Ziel ist harmlos: Beim Übernehmen
    // schlägt die App selbst etwas vor. Früher geteilte Einträge und Einnahmen
    // unter Ausgaben-Kategorien rechnen wie bisher; Zusammenführen und „Als
    // Erstattung führen“ sind nur Angebote. Dafür öffnet sich nichts von selbst.
    if (befunde.every((b) => _oeffnetNichtVonSelbst.contains(b.art))) return;
    // Hat der Nutzer unterdessen selbst einen Dialog geöffnet, wartet die
    // Prüfung, bis er wieder zu ist – nie zwei Dialoge übereinander. Wird die
    // App abgebaut oder gilt ein anderer Start, endet das Warten.
    var gewartet = false;
    while (context.mounted &&
        startGilt(ref, start) &&
        !(ModalRoute.isCurrentOf(context) ?? true)) {
      gewartet = true;
      await Future<void>.delayed(datenpruefungWartetakt);
    }
    // Auch während des Merkens kann ein anderer Stand gekommen sein: Die
    // Abhilfen des Dialogs träfen sonst Zeilen der neuen Datenbank.
    if (!context.mounted || !startGilt(ref, start)) return;
    if (!gewartet) {
      await zeigeDatenpruefung(context, befunde: befunde, nachUpdate: true);
      return;
    }
    // In der Wartezeit kann der Nutzer selbst etwas behoben oder geändert
    // haben. Befunde von vorher böten dann Abhilfen an, die nicht mehr
    // stimmen – also noch einmal prüfen und danach wieder nachsehen, ob
    // unterdessen ein Dialog aufgegangen ist.
    try {
      befunde = await repo.pruefe();
    } catch (_) {
      // Wie oben: Am Start scheitert die App an der Prüfung nie.
      return;
    }
    if (!context.mounted || !startGilt(ref, start)) return;
  }
}

/// Befunde, für die sich „Daten prüfen“ nach einem Update nicht von selbst öffnet.
const _oeffnetNichtVonSelbst = {
  Befundart.handwahlOhneZiel,
  Befundart.stichwortOhneZiel,
  Befundart.einnahmeUnterAusgaben,
  Befundart.postenGeteilt,
  Befundart.kontoverweisUnbekannt,
  // Eine doppelte Verknüpfung entsteht nicht durch das Update; sie zeigt der
  // Dialog, wenn der Nutzer ihn öffnet.
  Befundart.kontoAnMehrerenPositionen,
  Befundart.kontozeileOhneKonto,
  Befundart.anfangsstandHalb,
  Befundart.bewegungAnEigenesKonto,
};

/// In diesem Abstand sieht die Datenprüfung nach einem Update nach, ob der
/// Dialog, den der Nutzer inzwischen geöffnet hat, wieder zu ist.
const datenpruefungWartetakt = Duration(milliseconds: 200);

/// Wie die Einträge einer Tabelle heißen, die eine Kategorie tragen – im
/// Dativ, wie er nach „von“ und „bei“ steht.
const _traegerworte = {
  Prueftabelle.einnahmen: ('Einnahme', 'Einnahmen'),
  Prueftabelle.ausgaben: ('Ausgabe', 'Ausgaben'),
  Prueftabelle.vertraege: ('Vertrag', 'Verträgen'),
  Prueftabelle.buchungen: ('Buchung', 'Buchungen'),
  Prueftabelle.buchungenVorher: ('Buchung vor dem Umstellen', 'Buchungen vor dem Umstellen'),
  Prueftabelle.budgets: ('Budget', 'Budgets'),
  Prueftabelle.budgetstaende: ('Budgetänderung', 'Budgetänderungen'),
  Prueftabelle.stichworte: ('Stichwort', 'Stichwörtern'),
  Prueftabelle.importzeilen: ('Zeile der Importliste', 'Zeilen der Importliste'),
};

typedef _Unterzeilenworte = ({
  String einzahl,
  String mehrzahl,
  String haupt,
  String hauptMitArtikel,
});

/// Wie die Zeilen heißen, die an einem Haupteintrag hängen, und wie ihr
/// Haupteintrag heißt.
const Map<String, _Unterzeilenworte> _unterzeilenworte = {
  Prueftabelle.zaehlerstaende: (
    einzahl: 'Zählerstand',
    mehrzahl: 'Zählerstände',
    haupt: 'Zähler',
    hauptMitArtikel: 'Der Zähler',
  ),
  Prueftabelle.preisstaende: (
    einzahl: 'Preisstand',
    mehrzahl: 'Preisstände',
    haupt: 'Zähler',
    hauptMitArtikel: 'Der Zähler',
  ),
  Prueftabelle.zaehlergutschriften: (
    einzahl: 'Gutschrift',
    mehrzahl: 'Gutschriften',
    haupt: 'Zähler',
    hauptMitArtikel: 'Der Zähler',
  ),
  Prueftabelle.lieferungen: (
    einzahl: 'Lieferung',
    mehrzahl: 'Lieferungen',
    haupt: 'Zähler',
    hauptMitArtikel: 'Der Zähler',
  ),
  Prueftabelle.zaehlerabrechnungen: (
    einzahl: 'Abrechnung',
    mehrzahl: 'Abrechnungen',
    haupt: 'Zähler',
    hauptMitArtikel: 'Der Zähler',
  ),
  Prueftabelle.preisbestandteile: (
    einzahl: 'Preisbestandteil',
    mehrzahl: 'Preisbestandteile',
    haupt: 'Preisstand',
    hauptMitArtikel: 'Der Preisstand',
  ),
  Prueftabelle.einnahmenstaende: (
    einzahl: 'Betragsänderung',
    mehrzahl: 'Betragsänderungen',
    haupt: 'Einnahme',
    hauptMitArtikel: 'Die Einnahme',
  ),
  Prueftabelle.ausgabenstaende: (
    einzahl: 'Betragsänderung',
    mehrzahl: 'Betragsänderungen',
    haupt: 'Ausgabe',
    hauptMitArtikel: 'Die Ausgabe',
  ),
  Prueftabelle.beitragsaenderungen: (
    einzahl: 'Beitragsänderung',
    mehrzahl: 'Beitragsänderungen',
    haupt: 'Vertrag',
    hauptMitArtikel: 'Der Vertrag',
  ),
};

/// Kopf des Abschnitts mit den früher geteilten Einträgen.
const _geteiltTitel = 'Geteilte Einträge';
const _geteiltErklaerung = '„Betrag ändern ab …“ hat diese Einträge früher geteilt. '
    'Zusammengeführt wird jeder ein Eintrag mit Betragsverlauf; Jahresplan, Budget und Steuer '
    'bleiben gleich.';

/// Kopf des Abschnitts mit den Einnahmen unter Kategorien, die nur die
/// Ausgaben führen.
const _erstattungTitel = 'Einnahmen unter Ausgaben-Kategorien';
const _erstattungErklaerung = 'Diese Buchungen sind als Einnahme unter einer Kategorie '
    'gebucht, die nur in der Liste der Ausgaben steht – oft Erstattungen aus dem Kontoimport. '
    'Als Erstattung geführt, mindern sie die Ausgaben der Kategorie, statt als Einnahme zu '
    'zählen; die Einnahmen im Haushaltsbuch und im Jahresplan sinken entsprechend.';

/// Kopf des Abschnitts mit den Buchungen, die ein eigenes Konto als
/// Gegenkonto nennen, ohne Umbuchung zu sein.
const _eigenesKontoTitel = 'Buchungen mit eigenem Konto als Gegenkonto';
const _eigenesKontoErklaerung = 'Diese Buchungen nennen ein eigenes Konto als Gegenkonto – '
    'als Einnahme, als Erstattung oder als Ausgabe an ein Konto, das kein Sparkonto ist. Geld '
    'zwischen deinen Konten ist eine Umbuchung.';

/// Wie die Zeilen einer Tabelle heißen, die auf ein Konto verweisen.
const _verweisworte = {
  Prueftabelle.buchungen: ('Buchung', 'Buchungen'),
  Prueftabelle.stichworte: ('Stichwort', 'Stichwörter'),
  Prueftabelle.importzeilen: ('offene Importzeile', 'offene Importzeilen'),
  Prueftabelle.ausgaben: ('Ausgabe', 'Ausgaben'),
  Prueftabelle.vertraege: ('Vertrag', 'Verträge'),
  Prueftabelle.vermoegenspositionen: ('Vermögensposition', 'Vermögenspositionen'),
};

/// Wie die Zeilen einer Tabelle heißen, die nur mit ihrem Konto etwas
/// bedeuten – lang für Titel und Meldungen, kurz für den Titel der Rückfrage.
const _kontozeilenworte = {
  Prueftabelle.kontoabgleiche: (
    einzahl: 'Abgleich',
    mehrzahl: 'Abgleiche',
    kurzEinzahl: 'Abgleich',
    kurzMehrzahl: 'Abgleiche',
  ),
  Prueftabelle.importlaeufe: (
    einzahl: 'Einlesevorgang',
    mehrzahl: 'Einlesevorgänge',
    kurzEinzahl: 'Einlesevorgang',
    kurzMehrzahl: 'Einlesevorgänge',
  ),
  Prueftabelle.importverlauf: (
    einzahl: 'Eintrag im Importverlauf',
    mehrzahl: 'Einträge im Importverlauf',
    kurzEinzahl: 'Eintrag',
    kurzMehrzahl: 'Einträge',
  ),
};

/// Die Worte zu den Zeilen ohne Konto aus [tabelle].
({String einzahl, String mehrzahl, String kurzEinzahl, String kurzMehrzahl}) _kontozeilen(
  String tabelle,
) =>
    _kontozeilenworte[tabelle] ??
    (einzahl: 'Eintrag', mehrzahl: 'Einträge', kurzEinzahl: 'Eintrag', kurzMehrzahl: 'Einträge');

/// „1 Abgleich“, „1.874 Buchungen“ – neue Texte schreiben Anzahlen mit
/// Tausenderpunkt.
String _anzahl(int n, String einzahl, String mehrzahl) =>
    n == 1 ? '1 $einzahl' : '${ganzzahlText(n)} $mehrzahl';

/// Ein Konto, wie die Auswahl der Unterdialoge es nennt.
String _kontoname(Pruefkonto k) => switch (k.geschlossenAm) {
      null => k.name,
      final am => '${k.name} (geschlossen am ${datumText(am)})',
    };

/// Die Sicherung vor einer Abhilfe, die sich nicht rückgängig machen lässt,
/// ließ sich nicht anlegen.
class _SicherungFehlt implements Exception {
  const _SicherungFehlt(this.was);

  /// „zusammengeführt“ oder „umgestellt“.
  final String was;

  @override
  String toString() => 'Die Sicherung ließ sich nicht anlegen – es wurde nichts $was.';
}

/// Das gewählte Hauptkonto ist seit der Wahl geschlossen oder gelöscht worden.
class _HauptkontoGehtNicht implements Exception {
  const _HauptkontoGehtNicht();

  @override
  String toString() => 'Das Konto ist geschlossen oder gelöscht – es wurde nichts geändert.';
}

/// „2 Betragsänderungen“ – so viele hat ein geteilter Eintrag nach dem Zusammenführen.
String _betragsaenderungen(Befund b) =>
    anzahlText(b.staende!, 'Betragsänderung', 'Betragsänderungen');

/// So viele Meldungen von SQLite zeigt der Dialog höchstens, jede höchstens
/// so lang – sie dienen der Fehlermeldung, nicht der Lektüre.
const _meldungenHoechstens = 3;
const _meldungslaenge = 240;

double _summe(Befund b) => b.zeilen.fold(0, (summe, z) => summe + (z.betrag ?? 0));

/// Die Kennungen der Zeilen eines Befunds, dessen Zeilen eine `id` haben.
List<int> _ids(Befund b) => [for (final z in b.zeilen) int.parse(z.kennung)];

/// Betrag und Zeitraum der Zahlungen eines Befunds: „Zusammen 147,00 €,
/// 15.01.2026 bis 15.03.2026.“
String _betragUndZeitraum(Befund b) {
  final summe = euro(_summe(b));
  final tage = [for (final z in b.zeilen) ?z.datum]..sort();
  if (tage.isEmpty) return b.zeilen.length == 1 ? '$summe.' : 'Zusammen $summe.';
  final von = datumText(tage.first);
  final bis = datumText(tage.last);
  if (b.zeilen.length == 1) return '$summe am $von.';
  return von == bis ? 'Zusammen $summe, alle am $von.' : 'Zusammen $summe, $von bis $bis.';
}

/// „2 Ausgaben, 1 Vertrag und 14 Buchungen“ – wer die Kategorie eines Befunds trägt.
String _traeger(Befund b) {
  final anzahl = <String, int>{};
  for (final z in b.zeilen) {
    anzahl[z.tabelle] = (anzahl[z.tabelle] ?? 0) + 1;
  }
  String teil(String tabelle) {
    final (einzahl, mehrzahl) = _traegerworte[tabelle] ?? ('Eintrag', 'Einträgen');
    return anzahlText(anzahl[tabelle]!, einzahl, mehrzahl);
  }

  return aufzaehlung([
    for (final tabelle in _traegerworte.keys)
      if (anzahl.containsKey(tabelle)) teil(tabelle),
    for (final tabelle in anzahl.keys)
      if (!_traegerworte.containsKey(tabelle)) teil(tabelle),
  ]);
}

String _listenname(Befund b) => (b.einnahmen ?? false) ? 'Einnahmen' : 'Ausgaben';

String _liste(Befund b) =>
    (b.einnahmen ?? false) ? Listen.kategorienEinnahmen : Listen.kategorienAusgaben;

/// Einträge, denen die Kategorie ganz fehlt, meldet die Prüfung wie eine
/// Kategorie mit leerem Namen. Anlegen lässt sich die nicht – nur ersetzen.
bool _ohneName(Befund b) => b.bezug.trim().isEmpty;

/// So viele Namen nennt eine Karte höchstens; danach steht nur noch die Zahl.
const _namenHoechstens = 3;

/// Die Namen der Zeilen: „„Strom“, „Gas“ und „Wasser““, ab vier die ersten drei
/// „und 2 weitere“. Mit [gebuendelt] steht ein mehrfacher Name nur einmal mit
/// der Anzahl („Zweimal „Betriebskosten 2025““). `einer`: Der Satz danach steht
/// in der Einzahl.
({String text, bool einer}) _namen(Befund b, {bool gebuendelt = false}) {
  final teile = <({String name, int anzahl})>[];
  for (final z in b.zeilen) {
    final i = gebuendelt ? teile.indexWhere((t) => t.name == z.bezeichnung) : -1;
    if (i < 0) {
      teile.add((name: z.bezeichnung, anzahl: 1));
    } else {
      teile[i] = (name: z.bezeichnung, anzahl: teile[i].anzahl + 1);
    }
  }
  String teil(int i, ({String name, int anzahl}) t) {
    final mal = switch (t.anzahl) {
      1 => '',
      2 => 'zweimal ',
      3 => 'dreimal ',
      4 => 'viermal ',
      final n => '$n-mal ',
    };
    // Der erste Name beginnt den Satz.
    final wort = i == 0 && mal.isNotEmpty ? '${mal[0].toUpperCase()}${mal.substring(1)}' : mal;
    return '$wort„${t.name}“';
  }

  final weitere = teile.skip(_namenHoechstens).fold(0, (summe, t) => summe + t.anzahl);
  return (
    text: aufzaehlung([
      for (final (i, t) in teile.take(_namenHoechstens).indexed) teil(i, t),
      if (weitere > 0) '${ganzzahlText(weitere)} weitere',
    ]),
    einer: teile.length == 1,
  );
}

/// Eine Berichtigung, die auf nichts, auf sich selbst oder im Kreis zeigt, oder
/// mehrere zu derselben Abrechnung.
({String titel, String erklaerung}) _berichtigungstext(Befund b) {
  final n = ganzzahlText(b.zeilen.length);
  final namen = _namen(b, gebuendelt: true).text;
  const wahl = 'welche zählt, ist deshalb nicht sicher. Leg fest, welche die ursprüngliche ist.';
  return switch (b.bezug) {
    Berichtigungslage.mehrfach => (
        titel: '$n Abrechnungen berichtigen dieselbe',
        erklaerung: 'Zu „${b.urspruengliche ?? ''}“ gibt es mehrere Berichtigungen, und jede '
            'davon zählt. Leg fest, welche gilt.',
      ),
    Berichtigungslage.ohneZiel => (
        titel: 'Berichtigte Abrechnung fehlt',
        erklaerung: '$namen berichtigt eine Abrechnung, die es nicht mehr gibt. Sie zählt '
            'weiter; nur der Verweis geht ins Leere.',
      ),
    _ when b.zeilen.length == 1 => (
        titel: 'Eine Abrechnung berichtigt sich selbst',
        erklaerung: '$namen: Der Verweis auf sich selbst hat keine Bedeutung.',
      ),
    _ when b.zeilen.length == 2 => (
        titel: '2 Abrechnungen berichtigen sich gegenseitig',
        erklaerung: '$namen: Jede nennt die andere als ursprüngliche; $wahl',
      ),
    _ => (
        titel: '$n Abrechnungen berichtigen sich im Kreis',
        erklaerung: '$namen: Jede nennt eine andere als ursprüngliche; $wahl',
      ),
  };
}

/// Wie das Feld heißt, das nach einem Zählertausch noch den alten Stand trägt –
/// so wie im Dialog des Zählers bzw. der Zählerabrechnung.
String _tauschfeld(Tauschstand t) =>
    t.befund.abrechnungId == null ? 'Stand bei Beginn' : 'Stand zu Beginn';

/// Wie der Dialog einen Befund nennt und erklärt.
({String titel, String erklaerung}) befundText(Befund b) {
  final n = b.zeilen.length;
  final einer = n == 1;
  final zahlungen = anzahlText(n, 'Zahlung', 'Zahlungen');
  switch (b.art) {
    case Befundart.dateiBeschaedigt:
      final meldungen = [
        for (final z in b.zeilen.take(_meldungenHoechstens))
          z.bezeichnung.length > _meldungslaenge
              ? '${z.bezeichnung.substring(0, _meldungslaenge)} …'
              : z.bezeichnung,
        if (n > _meldungenHoechstens) '… und ${n - _meldungenHoechstens} weitere',
      ];
      return (
        titel: 'Die Prüfung der Datei meldet ${anzahlText(n, 'Fehler', 'Fehler')}',
        erklaerung: meldungen.join('\n'),
      );
    case Befundart.zahlungOhneVertrag:
      return (
        titel: '$zahlungen auf den Vertrag „${b.bezug}“',
        erklaerung: 'Den Vertrag gibt es nicht – im Budget '
            '${einer ? 'fehlt diese Zahlung' : 'fehlen diese Zahlungen'}. '
            '${_betragUndZeitraum(b)}',
      );
    case Befundart.zahlungOhneKredit:
      return (
        titel: '$zahlungen auf den Kredit „${b.bezug}“',
        erklaerung: 'Den Kredit gibt es nicht – beim Budget '
            '${einer ? 'zählt sie' : 'zählen sie'} weiter unter „Kreditraten“, bei den Krediten '
            '${einer ? 'fehlt sie' : 'fehlen sie'}. ${_betragUndZeitraum(b)}',
      );
    case Befundart.zahlungsartUnbekannt:
      return (
        titel: '$zahlungen mit der unbekannten Zahlungsart „${b.bezug}“',
        erklaerung: '${einer ? 'Sie gehört' : 'Sie gehören'} weder zu einem Vertrag noch zu '
            'einem Kredit. ${_betragUndZeitraum(b)}',
      );
    case Befundart.kategorieFehlt:
      if (_ohneName(b)) {
        return (
          titel: 'Einträge ohne Kategorie bei den ${_listenname(b)}',
          erklaerung: 'Bei ${_traeger(b)} fehlt die Kategorie.',
        );
      }
      return (
        titel: 'Kategorie „${b.bezug}“ steht nicht in der Liste der ${_listenname(b)}',
        erklaerung: 'Verwendet von ${_traeger(b)}. '
            '${einer ? 'Der Eintrag behält' : 'Die Einträge behalten'} den Namen, auswählen '
            'lässt er sich nicht mehr.',
      );
    case Befundart.handwahlOhneZiel:
      return (
        titel: einer
            ? '1 Buchung der Importliste zeigt auf „${b.bezug}“'
            : '$n Buchungen der Importliste zeigen auf „${b.bezug}“',
        erklaerung: '${(b.kredit ?? false) ? 'Den Kredit' : 'Den Vertrag'} gibt es nicht; beim '
            'Übernehmen schlägt die App selbst etwas vor.',
      );
    case Befundart.unterzeileOhneHaupteintrag:
      final worte = _unterzeilenworte[b.bezug];
      final zeilen = einer ? 'ist die Zeile' : 'sind die Zeilen';
      if (worte == null) {
        return (
          titel: '${anzahlText(n, 'Zeile', 'Zeilen')} in „${b.bezug}“ ohne Haupteintrag',
          erklaerung: 'Der Haupteintrag wurde gelöscht; in der App $zeilen nicht mehr zu sehen.',
        );
      }
      return (
        titel: '${anzahlText(n, worte.einzahl, worte.mehrzahl)} ohne ${worte.haupt}',
        erklaerung:
            '${worte.hauptMitArtikel} wurde gelöscht; in der App $zeilen nicht mehr zu sehen.',
      );
    case Befundart.nameDoppelt:
      final wer = (b.kredit ?? false) ? 'Kredite' : 'Verträge';
      return (
        titel: '${n == 2 ? 'Zwei' : '$n'} $wer heißen „${b.bezug}“',
        erklaerung: 'Ihre Zahlungen lassen sich nicht auseinanderhalten. Beim Umbenennen oder '
            'Löschen ${n == 2 ? 'eines der beiden' : 'eines von ihnen'} gehen alle Zahlungen mit.',
      );
    case Befundart.festeKategorieFehlt:
      return (
        titel: 'Kategorie „${b.bezug}“ fehlt in der Liste der ${_listenname(b)}',
        erklaerung: (b.einnahmen ?? false)
            ? 'Szenarien, Zuschüsse und Steuer erkennen sie am Namen.'
            : 'Der Versicherungscheck erkennt sie am Namen.',
      );
    case Befundart.buchungstypUnbekannt:
      return (
        titel: einer
            ? '1 Buchung mit dem unbekannten Typ „${b.bezug}“'
            : '$n Buchungen mit dem unbekannten Typ „${b.bezug}“',
        erklaerung: einer
            ? 'Sie zählt als Ausgabe. Öffne sie im Haushaltsbuch und wähle einen bekannten '
                'Typ. ${_betragUndZeitraum(b)}'
            : 'Sie zählen als Ausgaben. Öffne sie im Haushaltsbuch und wähle je einen '
                'bekannten Typ. ${_betragUndZeitraum(b)}',
      );
    case Befundart.stichwortOhneZiel:
      final stichworte = aufzaehlung([for (final z in b.zeilen) '„${z.bezeichnung}“']);
      final ziel = switch (b.kredit) {
        false => 'Den Vertrag gibt es nicht',
        true => 'Den Kredit gibt es nicht',
        null => 'Ob ein Vertrag oder ein Kredit gemeint ist, hat die App nicht gespeichert',
      };
      return (
        titel: einer
            ? '1 Stichwort zeigt auf „${b.bezug}“'
            : '$n Stichwörter zeigen auf „${b.bezug}“',
        erklaerung: '$ziel; für Abbuchungen mit $stichworte schlägt die App selbst etwas vor.',
      );
    case Befundart.kategorieUmbuchungInListe:
      return (
        titel: 'Kategorie „${b.bezug}“ in der Liste der ${_listenname(b)}',
        erklaerung: 'Der Name ist jetzt für Umbuchungen zwischen eigenen Konten vergeben; im '
            'Kontoimport und am Stichwort bedeutet „Umbuchung“ immer eine Umbuchung. Benenne '
            'die Kategorie unter „Einstellungen › Auswahllisten“ um. Ihre Einnahmen, Ausgaben '
            'und Buchungen zählen bis dahin wie bisher.',
      );
    case Befundart.einnahmeUnterAusgaben:
      return (
        titel: einer
            ? '1 Buchung vom Typ „Einnahme“ unter „${b.bezug}“'
            : '$n Buchungen vom Typ „Einnahme“ unter „${b.bezug}“',
        erklaerung: _betragUndZeitraum(b),
      );
    case Befundart.postenGeteilt:
      // Je Glied der Betrag bis zum Tag vor dem Beginn des nächsten.
      final z = b.zeilen;
      final bis = [
        for (var i = 0; i < n - 1; i++)
          '${euro(z[i].betrag!)} bis ${datumText(plusTage(z[i + 1].datum!, -1))}',
      ];
      return (
        titel: '„${b.bezug}“ steht als $n Einträge da',
        erklaerung: '${_listenname(b)} · ${bis.join(', ')}, danach ${euro(z.last.betrag!)}. '
            'Zusammengeführt: 1 Eintrag mit ${_betragsaenderungen(b)}.',
      );
    case Befundart.bestandskontoUngueltig:
      // Ein einzelnes Konto mit Zeile meldet die Prüfung nie; es kann nur aus
      // einem veralteten Befund kommen und heißt dann wie „keines“.
      if (n < 2) {
        return (
          titel: 'Kein Konto ist Konto aus der Umstellung',
          erklaerung: 'Es gibt kein oder mehr als ein Konto mit den Buchungen aus der Zeit vor '
              'den Konten.',
        );
      }
      return (
        titel: '${ganzzahlText(n)} Konten gelten als Konto aus der Umstellung',
        erklaerung: 'Nur ein Konto kann das sein, bei dem die Buchungen aus der Zeit vor den '
            'Konten stehen: ${aufzaehlung([for (final z in b.zeilen) '„${z.bezeichnung}“'])}.',
      );
    case Befundart.hauptkontoUngueltig:
      return (
        titel: switch (b.zeilen) {
          [] => 'Kein offenes Konto ist Hauptkonto',
          [final erste, ...] when erste.datum != null =>
            'Das Hauptkonto „${erste.bezeichnung}“ ist geschlossen',
          _ => 'Mehrere offene Konten sind Hauptkonto',
        },
        erklaerung: 'Neue Buchungen und Zahlungen brauchen ein Hauptkonto als Vorgabe.',
      );
    case Befundart.bewegungOhneKonto:
      int zahl(String tabelle) => b.zeilen.where((z) => z.tabelle == tabelle).length;
      final buchungen = zahl(Prueftabelle.buchungen);
      final zahlungenOhne = zahl(Prueftabelle.zahlungen);
      final importzeilen = zahl(Prueftabelle.importzeilen);
      final teile = aufzaehlung([
        if (buchungen > 0) _anzahl(buchungen, 'Buchung', 'Buchungen'),
        if (zahlungenOhne > 0) _anzahl(zahlungenOhne, 'Zahlung', 'Zahlungen'),
        if (importzeilen > 0) _anzahl(importzeilen, 'Importzeile', 'Importzeilen'),
      ]);
      return (
        titel: '$teile ${einer ? 'gehört' : 'gehören'} zu einem Konto, das es nicht gibt',
        erklaerung: einer
            ? 'Sie verweist auf ein Konto, das es nicht mehr gibt.'
            : 'Diese Buchungen, Zahlungen und Importzeilen verweisen auf ein Konto, das es '
                'nicht mehr gibt.',
      );
    case Befundart.kontoverweisUnbekannt:
      final tabelle = b.zeilen.isEmpty ? '' : b.zeilen.first.tabelle;
      if (tabelle == Prueftabelle.stichworte) {
        final stichworte = aufzaehlung([for (final z in b.zeilen) '„${z.bezeichnung}“']);
        return (
          titel: einer
              ? '1 Stichwort nennt ein Gegenkonto, das es nicht gibt'
              : '${ganzzahlText(n)} Stichwörter nennen ein Gegenkonto, das es nicht gibt',
          erklaerung: einer
              ? 'Stichwort $stichworte. Solange der Verweis besteht, schlägt der Kontoimport '
                  'dafür kein Gegenkonto vor.'
              : 'Stichwörter $stichworte. Solange die Verweise bestehen, schlägt der '
                  'Kontoimport dafür kein Gegenkonto vor.',
        );
      }
      final (einzahl, mehrzahl) = _verweisworte[tabelle] ?? ('Eintrag', 'Einträge');
      return (
        titel: einer
            ? '1 $einzahl nennt ein Konto, das es nicht gibt'
            : '${ganzzahlText(n)} $mehrzahl nennen ein Konto, das es nicht gibt',
        erklaerung: 'Hier ist ein Gegenkonto, ein Zielkonto oder ein verknüpftes Konto '
            'eingetragen, das es nicht mehr gibt.',
      );
    case Befundart.kontoAnMehrerenPositionen:
      final erste = b.zeilen.isEmpty ? '' : b.zeilen.first.bezeichnung;
      return (
        titel: 'Konto „${b.bezug}“ an ${ganzzahlText(n)} Vermögenspositionen',
        erklaerung:
            'Verknüpft mit ${aufzaehlung([for (final z in b.zeilen) '„${z.bezeichnung}“'])}. '
            'Ein Konto gehört zu genau einer Position. „Verknüpfung entfernen“ lässt es an '
            '„$erste“; Stände und Arten der Positionen bleiben.',
      );
    case Befundart.kontozeileOhneKonto:
      final worte = _kontozeilen(b.bezug);
      return (
        titel: einer
            ? '1 ${worte.einzahl} gehört zu keinem Konto'
            : '${ganzzahlText(n)} ${worte.mehrzahl} gehören zu keinem Konto',
        erklaerung: 'Abgleiche, Einlesevorgänge oder Einträge im Importverlauf gehören zu keinem '
            'Konto mehr.',
      );
    case Befundart.anfangsstandHalb:
      const folge = 'Erst mit Betrag und Datum rechnet das Konto einen Stand.';
      final z = b.zeilen.isEmpty ? null : b.zeilen.first;
      return (
        titel: 'Anfangsstand von „${b.bezug}“ nur halb eingetragen',
        erklaerung: switch ((z?.betrag, z?.datum)) {
          (final betrag?, _) =>
            'Eingetragen ist der Anfangsstand ${euro(betrag)}, aber kein Anfangsdatum. $folge',
          (null, final am?) =>
            'Eingetragen ist das Anfangsdatum ${datumText(am)}, aber kein Betrag. $folge',
          _ => folge,
        },
      );
    case Befundart.bewegungAnEigenesKonto:
      final (einzahl, mehrzahl) = switch (b.buchungstyp) {
        buchungstypAusgabe => ('Ausgabe', 'Ausgaben'),
        buchungstypEinnahme => ('Einnahme', 'Einnahmen'),
        buchungstypErstattung => ('Erstattung', 'Erstattungen'),
        _ => ('Buchung', 'Buchungen'),
      };
      final z = b.zeilen.isEmpty ? null : b.zeilen.first;
      return (
        titel: '${_anzahl(n, einzahl, mehrzahl)} mit dem Gegenkonto „${b.bezug}“',
        erklaerung: switch (z) {
          final z? when einer && z.betrag != null && z.datum != null =>
            '${euro(z.betrag!)} am ${datumText(z.datum!)} · ${z.bezeichnung}.',
          _ => _betragUndZeitraum(b),
        },
      );
    case Befundart.wohnungUngueltig:
      if (b.zeilen.isEmpty) {
        return (
          titel: 'Keine Wohnung vorhanden',
          erklaerung: 'Zähler und Abrechnungen gehören zu einer Wohnung oder einem Haus. Die App '
              'legt eine an; Name und Angaben änderst du danach unter „Zähler & Nebenkosten“.',
        );
      }
      return (
        titel: '${ganzzahlText(n)} Wohnungen gelten als hauptsächlich bewohnt',
        erklaerung: '${_namen(b).text}. Das kann nur eine sein; ohne deine Wahl ist offen, '
            'welche gemeint ist.',
      );
    case Befundart.wohnungFehlt:
      final zaehler = b.bezug == Prueftabelle.zaehler;
      final namen = _namen(b, gebuendelt: !zaehler);
      return (
        titel: zaehler
            ? '${_anzahl(n, 'Zähler', 'Zähler')} ohne Wohnung'
            : '${_anzahl(n, 'Abrechnung', 'Abrechnungen')} ohne Wohnung',
        erklaerung: '${namen.text} ${namen.einer ? 'gehört' : 'gehören'} zu keiner Wohnung und '
            '${namen.einer ? 'fehlt' : 'fehlen'}, sobald du eine Wohnung auswählst.',
      );
    case Befundart.positionOhneAbrechnung:
      return (
        titel: '${_anzahl(n, 'Kostenart', 'Kostenarten')} ohne Abrechnung',
        erklaerung: '${_namen(b).text} ${einer ? 'zählt' : 'zählen'} in keinem Ergebnis, weil die '
            'Abrechnung dazu fehlt.',
      );
    case Befundart.steuernummerDoppelt:
      final namen = _namen(b, gebuendelt: true);
      final anfang = '${namen.text} ${namen.einer ? 'ist' : 'sind'} für die §\u00a035a-Belege '
          'nicht zu unterscheiden';
      return (
        titel: '${ganzzahlText(n)} Abrechnungen teilen sich ihre Steuerbelege',
        erklaerung: b.abhilfen.contains(Abhilfe.trennen)
            ? '$anfang. Beträge können fehlen oder doppelt zählen. Nach dem Trennen hat jede ihre '
                'eigenen; die Belege selbst bleiben, wie sie sind.'
            : '$anfang, und die App kann die Belege nicht sicher zuordnen. Beträge können fehlen '
                'oder doppelt zählen. Löse das Festhalten an diesen Abrechnungen, prüf hier noch '
                'einmal und halte sie danach neu fest.',
      );
    case Befundart.berichtigungUngueltig:
      return _berichtigungstext(b);
    case Befundart.standNachTausch:
      final t = b.tausch!;
      final tausch = 'Am ${datumText(t.befund.tauschtag)} wurde der Zähler getauscht.';
      final ab = 'ab ${datumText(t.beginn)} beginnt aber mit dem Stand des alten Zählers';
      return t.befund.abrechnungId == null
          ? (
              titel: '${b.bezug}: alter Stand nach dem Zählertausch',
              erklaerung: '$tausch Das Abrechnungsjahr $ab; Verbrauch und Kosten stimmen deshalb '
                  'nicht.',
            )
          : (
              titel: '${b.bezug}: alter Anfangsstand nach dem Zählertausch',
              erklaerung: '$tausch Die Abrechnung $ab; Verbrauch und nachgerechneter Betrag '
                  'stimmen deshalb nicht. Eingetragene Beträge bleiben.',
            );
  }
}

/// Dialog nach den Figma-Dialogen „Daten prüfen“: sucht nach Einträgen, die
/// ins Leere zeigen, und bietet zu jedem Befund an, was sich dagegen tun lässt.
class DatenpruefungDialog extends ConsumerStatefulWidget {
  const DatenpruefungDialog({super.key, this.befunde, this.nachUpdate = false});

  /// Was eine Prüfung schon gefunden hat; ohne sie prüft der Dialog selbst.
  final List<Befund>? befunde;

  /// Die App hat den Dialog nach einem Update von selbst geöffnet.
  final bool nachUpdate;

  @override
  ConsumerState<DatenpruefungDialog> createState() => _DatenpruefungDialogState();
}

class _DatenpruefungDialogState extends ConsumerState<DatenpruefungDialog> {
  /// `null`, solange die Prüfung läuft.
  late List<Befund>? _befunde = widget.befunde;

  /// Was die letzte Prüfung am Lesen gehindert hat; `null`, wenn sie lief.
  String? _nichtLesbar;

  /// Warum die letzte Abhilfe gescheitert ist. Steht, bis eine Abhilfe
  /// gelingt oder der Nutzer neu prüfen lässt.
  String? _abhilfeFehler;

  /// Was die letzte Abhilfe gemeldet hat, die ihre Meldung im Dialog zeigt.
  /// Steht, bis die nächste Abhilfe beginnt oder der Nutzer neu prüfen lässt.
  String? _meldung;

  /// Eine Abhilfe läuft; so lange lässt sich keine zweite anstoßen.
  bool _beschaeftigt = false;

  /// Ein Knopf ist gedrückt und seine Abhilfe – samt Unterdialog oder
  /// Rückfrage – noch nicht zu Ende.
  bool _angestossen = false;

  /// Was die letzte Prüfung gelesen hat – für die Abhilfen, die Konten zur
  /// Wahl stellen. `null`, solange nichts gelesen ist oder das Lesen
  /// scheiterte; dann fehlen diese Knöpfe.
  Datenbestand? _bestand;

  @override
  void initState() {
    super.initState();
    if (_befunde == null) {
      _pruefen();
    } else {
      _bestandLaden();
    }
  }

  /// Mit mitgegebenen Befunden prüft der Dialog nicht selbst. Die Konten zur
  /// Wahl braucht er trotzdem – gerade die Befunde, die ihn nach einem Update
  /// öffnen, bieten sonst nichts an.
  Future<void> _bestandLaden() async {
    final Datenbestand bestand;
    try {
      bestand = await ref.read(datenpruefungRepositoryProvider).ladeBestand();
    } catch (_) {
      // Ohne Bestand fehlen nur die Knöpfe, die ihn brauchen; die Befunde
      // stehen trotzdem da.
      return;
    }
    if (!mounted) return;
    setState(() => _bestand = bestand);
  }

  /// Führt [aktion] nur aus, wenn gerade keine andere läuft. Die Knöpfe sperrt
  /// erst das nächste Bild; ein Doppelklick davor stieße die Abhilfe sonst
  /// zweimal an.
  Future<void> _einmal(Future<void> Function() aktion) async {
    if (_angestossen) return;
    _angestossen = true;
    try {
      await aktion();
    } finally {
      _angestossen = false;
    }
  }

  Future<void> _pruefen() async {
    var befunde = const <Befund>[];
    String? nichtLesbar;
    Datenbestand? bestand;
    DatenpruefungRepository? repo;
    try {
      final gelesen = ref.read(datenpruefungRepositoryProvider);
      repo = gelesen;
      befunde = await gelesen.pruefe();
    } catch (fehler) {
      // Die Prüfung ist nicht gelaufen. Das sagt nichts über die Daten – aber
      // der Dialog soll es sagen, statt für immer „wird geprüft“ zu zeigen.
      nichtLesbar = fehler is DatenNichtLesbar ? fehler.meldung : '$fehler';
    }
    if (repo != null && nichtLesbar == null) {
      // Erst nach der Prüfung: Fällt sie aus, braucht es keinen Bestand.
      try {
        bestand = await repo.ladeBestand();
      } catch (_) {
        // Ohne Bestand fehlen nur die Knöpfe, die Konten zur Wahl stellen.
      }
    }
    if (!mounted) return;
    setState(() {
      _befunde = befunde;
      _nichtLesbar = nichtLesbar;
      _bestand = bestand;
      _beschaeftigt = false;
    });
  }

  void _erneutPruefen() {
    // Läuft schon eine Prüfung, braucht es keine zweite daneben.
    if (_befunde == null) return;
    setState(() {
      _befunde = null;
      _abhilfeFehler = null;
      _meldung = null;
    });
    _pruefen();
  }

  /// Führt eine Abhilfe aus, meldet ihr Ergebnis und prüft neu. Die Liste
  /// bleibt währenddessen stehen – sonst spränge der Dialog zwischen Ladekreis
  /// und Liste. Ein Erfolg erscheint als SnackBar, mit [imDialog] als
  /// positives Band im Dialog; ein Fehlschlag immer im Dialog: Die SnackBar
  /// läge unter dem abgedunkelten Hintergrund. Liefert die Abhilfe `null`, gibt
  /// es nichts zu melden, und nur die neue Prüfung zeigt den Stand.
  Future<void> _abhelfen(Future<String?> Function() abhilfe, {bool imDialog = false}) async {
    final melder = ScaffoldMessenger.of(context);
    setState(() {
      _beschaeftigt = true;
      _meldung = null;
    });
    String? fehlschlag;
    String? imBand;
    try {
      final meldung = await abhilfe();
      if (meldung == null) {
        // Nichts zu melden.
      } else if (imDialog) {
        imBand = meldung;
      } else {
        melder
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(meldung)));
      }
    } on ZahlungszielFehlt catch (fehler) {
      // Der Vertrag oder Kredit ist verschwunden, seit er zur Wahl stand.
      fehlschlag = '$fehler Es wurde nichts zugeordnet.';
    } on KontoFehlt catch (fehler) {
      // Ebenso das Konto, seit es zur Wahl stand.
      fehlschlag = '$fehler Es wurde nichts zugeordnet.';
    } on WohnungFehlt catch (fehler) {
      fehlschlag = '$fehler Es wurde nichts zugeordnet.';
    } on AbrechnungFehlt catch (fehler) {
      fehlschlag = '$fehler Es wurde nichts zugeordnet.';
    } catch (fehler) {
      fehlschlag = fehlerKurz(fehler);
    }
    if (!mounted) {
      // Ist der Dialog inzwischen zu, bleibt nur die SnackBar.
      final spaet = fehlschlag == null ? imBand : 'Das hat nicht geklappt: $fehlschlag';
      if (spaet != null) {
        melder
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(spaet)));
      }
      return;
    }
    setState(() {
      _abhilfeFehler = fehlschlag;
      _meldung = imBand;
    });
    await _pruefen();
  }

  Future<void> _zahlungenZuordnen(Befund b) async {
    final ziel = await showDialog<_Ziel>(
      context: context,
      builder: (_) => _ZahlungenZuordnenDialog(befund: b),
    );
    if (ziel == null || !mounted) return;
    await _abhelfen(() async {
      final n = await ref
          .read(datenpruefungRepositoryProvider)
          .zahlungenZuordnen(_ids(b), kredit: ziel.kredit, name: ziel.name);
      if (n == 0) return 'Nichts zugeordnet – die Zahlungen zeigen nicht mehr ins Leere.';
      return '${anzahlText(n, 'Zahlung', 'Zahlungen')} dem '
          '${ziel.kredit ? 'Kredit' : 'Vertrag'} „${ziel.name}“ zugeordnet.';
    });
  }

  /// Die Steuerbelege zu Buchungen und Zahlungen für eine Rückfrage; `null`,
  /// solange sie laden oder wenn sie nicht lesbar sind. Dann fragt sie wie ohne
  /// Belege – die Verbindung löst sich trotzdem.
  Belegquellen? _belegquellen() => switch (ref.read(belegquellenProvider)) {
        AsyncData(:final value) => value,
        _ => null,
      };

  Future<void> _zahlungenLoeschen(Befund b) async {
    final n = b.zeilen.length;
    final belegsatz = belegBleibtText(_belegquellen()?.zahlZuZahlungen(_ids(b)) ?? 0);
    final worauf = b.art == Befundart.zahlungsartUnbekannt
        ? 'mit der Zahlungsart „${b.bezug}“'
        : 'auf „${b.bezug}“';
    final was = n == 1
        ? '1 Zahlung $worauf über ${euro(_summe(b))} wird'
        : '$n Zahlungen $worauf über zusammen ${euro(_summe(b))} werden';
    final bestaetigt = await loeschenBestaetigen(
      context,
      n == 1 ? 'Zahlung löschen?' : 'Zahlungen löschen?',
      '$was gelöscht. ${belegsatz.isEmpty ? '' : '$belegsatz '}'
          'Das lässt sich nicht rückgängig machen.',
    );
    if (!bestaetigt || !mounted) return;
    await _abhelfen(() async {
      final geloescht = await ref.read(datenpruefungRepositoryProvider).zahlungenLoeschen(_ids(b));
      if (geloescht == 0) return 'Nichts gelöscht – die Zahlungen zeigen nicht mehr ins Leere.';
      return '${anzahlText(geloescht, 'Zahlung', 'Zahlungen')} gelöscht.';
    });
  }

  Future<void> _unterzeilenLoeschen(Befund b) async {
    final n = b.zeilen.length;
    // Mit einem Preisstand gehen auch die Preise, die an ihm hängen.
    final samt = b.bezug == Prueftabelle.preisstaende ? ' samt den zugehörigen Preisen' : '';
    final bestaetigt = await loeschenBestaetigen(
      context,
      n == 1 ? 'Zeile löschen?' : 'Zeilen löschen?',
      '${befundText(b).titel} ${n == 1 ? 'wird' : 'werden'}$samt gelöscht. '
          'Das lässt sich nicht rückgängig machen.',
    );
    if (!bestaetigt || !mounted) return;
    await _abhelfen(() async {
      final geloescht =
          await ref.read(datenpruefungRepositoryProvider).unterzeilenLoeschen(b.bezug, _ids(b));
      if (geloescht == 0) return 'Nichts gelöscht – die Zeilen haben wieder ihren Haupteintrag.';
      return '${anzahlText(geloescht, 'Zeile', 'Zeilen')} gelöscht.';
    });
  }

  Future<void> _handwahlVerwerfen(Befund b) => _abhelfen(() async {
        final n = await ref.read(datenpruefungRepositoryProvider).handwahlVerwerfen(_ids(b));
        return switch (n) {
          0 => 'Nichts verworfen – der Vertrag oder Kredit der Handwahl ist wieder da.',
          1 => 'Handwahl verworfen.',
          _ => 'Handwahl bei $n Buchungen der Importliste verworfen.',
        };
      });

  Future<void> _wiederAnlegen(Befund b) => _abhelfen(() async {
        await ref.read(einstellungenRepositoryProvider).listenwertAnlegen(_liste(b), b.bezug);
        return 'Kategorie „${b.bezug}“ wieder angelegt.';
      });

  Future<void> _kategorieErsetzen(Befund b) async {
    final neu = await showDialog<String>(
      context: context,
      builder: (_) => _KategorieErsetzenDialog(befund: b),
    );
    if (neu == null || !mounted) return;
    await _abhelfen(() async {
      await ref.read(einstellungenRepositoryProvider).kategorieErsetzen(_liste(b), b.bezug, neu);
      return _ohneName(b) ? 'Kategorie „$neu“ eingetragen.' : '„${b.bezug}“ durch „$neu“ ersetzt.';
    });
  }

  Future<void> _zusammenfuehren(Befund b) async {
    final bestaetigt = await rueckfrage(
      context,
      titel: 'Einträge zusammenführen?',
      text: 'Aus den ${b.zeilen.length} Einträgen „${b.bezug}“ wird ein Eintrag mit '
          '${_betragsaenderungen(b)}. Jahresplan, Budget und Steuer bleiben gleich.\n\n'
          'Vorher legt die App eine Sicherung an.',
      bestaetigen: 'Zusammenführen',
    );
    if (!bestaetigt || !mounted) return;
    await _abhelfen(() async {
      // Ohne Sicherung wird nichts geändert: Zusammenführen lässt sich nicht
      // rückgängig machen.
      if (await ref.read(sicherungslaufProvider.notifier).jetzt() == null) {
        throw const _SicherungFehlt('zusammengeführt');
      }
      await ref.read(postenRepositoryProvider).zusammenfuehren(
            (b.einnahmen ?? false) ? Postenart.einnahme : Postenart.ausgabe,
            _ids(b),
          );
      return '„${b.bezug}“ ist jetzt ein Eintrag mit Betragsverlauf.';
    });
  }

  Future<void> _alsErstattungFuehren(Befund b) async {
    final n = b.zeilen.length;
    final summe = euro(_summe(b));
    final was = n == 1
        ? 'Die Buchung vom Typ „Einnahme“ unter „${b.bezug}“ über $summe wird eine '
            'Erstattung. Sie zählt dann nicht mehr als Einnahme, sondern mindert die Ausgaben '
            'von „${b.bezug}“.'
        : 'Die $n Buchungen vom Typ „Einnahme“ unter „${b.bezug}“ über zusammen $summe '
            'werden Erstattungen. Sie zählen dann nicht mehr als Einnahmen, sondern mindern die '
            'Ausgaben von „${b.bezug}“.';
    final bestaetigt = await rueckfrage(
      context,
      titel: 'Als Erstattung führen?',
      text: '$was\n\nKommt das Geld von einem eigenen Konto, ist es eine Umbuchung – lies dessen '
          'Auszug ein, die App bietet das Umstellen dann an.\n\nVorher legt die App eine '
          'Sicherung an.',
      bestaetigen: 'Als Erstattung führen',
      // Archivierte Jahre rechnet die App nicht neu; das soll der Nutzer vorher wissen.
      hinweis: festhaltetext(
        daten: [for (final z in b.zeilen) ?z.datum],
        restschuld: false,
        festgehalten: ref.read(festgehaltenProvider),
      ),
      hinweisTyp: StatusTyp.warnung,
    );
    if (!bestaetigt || !mounted) return;
    await _abhelfen(() async {
      // Ohne Sicherung wird nichts geändert: Den alten Typ merkt sich die App nicht.
      if (await ref.read(sicherungslaufProvider.notifier).jetzt() == null) {
        throw const _SicherungFehlt('umgestellt');
      }
      final umgestellt =
          await ref.read(datenpruefungRepositoryProvider).alsErstattungFuehren(b.bezug, _ids(b));
      return switch (umgestellt) {
        0 => 'Nichts umgestellt – unter „${b.bezug}“ steht keine Einnahme mehr.',
        1 => '1 Buchung unter „${b.bezug}“ als Erstattung geführt.',
        _ => '$umgestellt Buchungen unter „${b.bezug}“ als Erstattung geführt.',
      };
    });
  }

  /// Macht die älteste Buchung der Karte zur Umbuchung auf bzw. von dem
  /// eigenen Konto, das sie als Gegenkonto nennt.
  Future<void> _zurUmbuchung(Befund b) async {
    final bestand = _bestand;
    if (bestand == null || b.zeilen.isEmpty) return;
    final id = int.tryParse(b.zeilen.first.kennung);
    final buchung = bestand.buchungen.where((x) => x.id == id).firstOrNull;
    final verweis = bestand.kontoverweise
        .where((v) => !v.eigenes && v.tabelle == Prueftabelle.buchungen && v.id == id)
        .firstOrNull;
    if (id == null || buchung == null || verweis == null) return;
    String? festeAusgabe;
    final posten = ref.read(postenuebersichtProvider(Postenart.ausgabe));
    if (buchung.typ == buchungstypAusgabe && !posten.isLoading && !posten.hasError) {
      festeAusgabe = festeAusgabeImAbgleich(
        kategorie: buchung.kategorie,
        betrag: buchung.betrag,
        feste: [
          for (final p in posten.value ?? const <PostenMitStand>[])
            if (p.posten.kostenart == kostenartFix && p.verlauf.zahlungenProJahr == 12)
              if (p.abschnittAmStichtag case final a?)
                (name: p.posten.bezeichnung, kategorie: p.posten.kategorie, betrag: a.betrag),
        ],
      );
    }
    final mitBeleg = _belegquellen()?.belegZuBuchung.containsKey(id) ?? false;
    final eigenes = verweis.eigenesKonto;
    final bestaetigt = await rueckfrage(
      context,
      titel: 'Zur Umbuchung machen?',
      text: zurUmbuchungText(
        beschreibung: buchung.beschreibung,
        datum: buchung.datum,
        betrag: buchung.betrag,
        typ: buchung.typ,
        gegenkonto: b.bezug,
        wirkung: umstellwirkung(
          vorherTyp: buchung.typ,
          kategorie: buchung.kategorie,
          datum: buchung.datum,
          betrag: buchung.betrag,
          konto: eigenes == null ? '' : _nameVon(bestand, eigenes),
          festeAusgabe: festeAusgabe,
        ),
      ),
      bestaetigen: 'Umstellen',
      // Archivierte Jahre rechnet die App nicht neu; das soll der Nutzer vorher wissen.
      hinweis: festhaltetext(
        daten: [buchung.datum],
        restschuld: false,
        festgehalten: ref.read(festgehaltenProvider),
      ),
      hinweisTyp: StatusTyp.warnung,
      hinweise: [
        if (mitBeleg) Rueckfragehinweis(StatusTyp.info, belegGeloestText(1, zahlung: false)),
      ],
    );
    if (!bestaetigt || !mounted) return;
    await _abhelfen(() async {
      // Ohne Sicherung wird nichts geändert, wie bei „Als Erstattung führen“.
      if (await ref.read(sicherungslaufProvider.notifier).jetzt() == null) {
        throw const _SicherungFehlt('umgestellt');
      }
      final umgestellt = await ref
          .read(datenpruefungRepositoryProvider)
          .zurUmbuchungMachen(id, typ: buchung.typ, gegenkontoId: verweis.konto);
      return umgestellt
          ? '„${buchung.beschreibung}“ ist jetzt eine Umbuchung.'
          : 'Nichts umgestellt – die Buchung ist inzwischen anders.';
    });
  }

  Future<void> _stichwortzuordnungVerwerfen(Befund b) => _abhelfen(() async {
        final n =
            await ref.read(datenpruefungRepositoryProvider).stichwortzuordnungVerwerfen(_ids(b));
        return switch (n) {
          0 => 'Nichts verworfen – der Vertrag oder Kredit ist wieder da.',
          1 => 'Zuordnung am Stichwort verworfen.',
          _ => 'Zuordnung bei $n Stichwörtern verworfen.',
        };
      });

  /// Der Name eines Kontos aus dem gelesenen Bestand.
  static String _nameVon(Datenbestand bestand, int id) => [
        for (final k in bestand.konten)
          if (k.id == id) k.name,
      ].firstOrNull ?? '';

  Future<void> _bestandskontoFestlegen(Befund b) async {
    final bestand = _bestand;
    if (bestand == null) return;
    final id = await showDialog<int>(
      context: context,
      builder: (_) => _KontoFestlegenDialog(hauptkonto: false, befund: b, bestand: bestand),
    );
    if (id == null || !mounted) return;
    final name = _nameVon(bestand, id);
    await _abhelfen(() async {
      final n = await ref.read(datenpruefungRepositoryProvider).bestandskontoFestlegen(id);
      if (n == 0) return 'Nichts festgelegt – das Konto gibt es nicht mehr.';
      return '„$name“ ist jetzt das Konto für die Buchungen aus der Zeit vor den Konten.';
    });
  }

  Future<void> _bestandskontoAnlegen() => _abhelfen(() async {
        final angelegt = await ref.read(datenpruefungRepositoryProvider).bestandskontoAnlegen();
        return angelegt
            ? 'Konto „$bestandskontoName“ angelegt.'
            : 'Nichts angelegt – es gibt inzwischen ein Konto.';
      });

  Future<void> _hauptkontoFestlegen(Befund b) async {
    final bestand = _bestand;
    if (bestand == null) return;
    final id = await showDialog<int>(
      context: context,
      builder: (_) => _KontoFestlegenDialog(hauptkonto: true, befund: b, bestand: bestand),
    );
    if (id == null || !mounted) return;
    final name = _nameVon(bestand, id);
    await _abhelfen(() async {
      try {
        await ref.read(kontenRepositoryProvider).hauptkontoSetzen(id);
      } on StateError {
        // Das Konto ist seit der Wahl geschlossen oder gelöscht worden; der
        // Satz dazu soll deutsch dastehen, nicht als „Bad state“.
        throw const _HauptkontoGehtNicht();
      }
      return '„$name“ ist jetzt das Hauptkonto.';
    });
  }

  Future<void> _bewegungenZuordnen(Befund b) async {
    final bestand = _bestand;
    if (bestand == null) return;
    final id = await showDialog<int>(
      context: context,
      builder: (_) => _KontoZuordnenDialog(befund: b, bestand: bestand),
    );
    if (id == null || !mounted) return;
    final name = _nameVon(bestand, id);
    List<int> aus(String tabelle) => [
          for (final z in b.zeilen)
            if (z.tabelle == tabelle) int.parse(z.kennung),
        ];
    await _abhelfen(() async {
      final n = await ref.read(datenpruefungRepositoryProvider).bewegungenZuordnen(
            buchungen: aus(Prueftabelle.buchungen),
            zahlungen: aus(Prueftabelle.zahlungen),
            importzeilen: aus(Prueftabelle.importzeilen),
            kontoId: id,
          );
      if (n == 0) return 'Nichts zugeordnet – die Einträge gehören wieder zu einem Konto.';
      return '${_anzahl(n, 'Eintrag', 'Einträge')} dem Konto „$name“ zugeordnet.';
    });
  }

  /// Die Tabelle, aus der die Zeilen eines Kontoverweis-Befunds stammen.
  static String _verweistabelle(Befund b) => b.zeilen.isEmpty ? '' : b.zeilen.first.tabelle;

  Future<void> _kontoverweiseZuordnen(Befund b) async {
    final bestand = _bestand;
    if (bestand == null) return;
    final id = await showDialog<int>(
      context: context,
      builder: (_) => _KontoZuordnenDialog(befund: b, bestand: bestand),
    );
    if (id == null || !mounted) return;
    final name = _nameVon(bestand, id);
    await _abhelfen(() async {
      final n = await ref
          .read(datenpruefungRepositoryProvider)
          .kontoverweiseZuordnen(_verweistabelle(b), _ids(b), id);
      if (n == 0) return 'Nichts geändert – die Verweise zeigen nicht mehr ins Leere.';
      return '${_anzahl(n, 'Verweis', 'Verweise')} auf „$name“ gesetzt.';
    });
  }

  // Wie „Handwahl verwerfen“ ohne Rückfrage: Es geht nur ein Verweis ins
  // Leere verloren.
  Future<void> _kontoverweiseEntfernen(Befund b) => _abhelfen(() async {
        final n = await ref
            .read(datenpruefungRepositoryProvider)
            .kontoverweiseEntfernen(_verweistabelle(b), _ids(b));
        if (n == 0) return 'Nichts geändert – die Verweise zeigen nicht mehr ins Leere.';
        return '${_anzahl(n, 'Verweis', 'Verweise')} entfernt.';
      });

  // Ohne Rückfrage wie „Verweis entfernen“: Die Verknüpfung lässt sich im
  // Positionsdialog jederzeit neu setzen. Die erste Position behält das Konto.
  Future<void> _verknuepfungenEntfernen(Befund b) async {
    final konto = b.kontoId;
    if (konto == null || b.zeilen.length < 2) return;
    final erste = b.zeilen.first.bezeichnung;
    await _abhelfen(imDialog: true, () async {
      final n = await ref
          .read(datenpruefungRepositoryProvider)
          .verknuepfungenEntfernen(_ids(b), konto);
      // Ist die Karte veraltet, ist nichts gelungen, das ein positives Band
      // melden könnte; die neue Prüfung zeigt, wie es jetzt steht.
      if (n == 0) return null;
      return '${_anzahl(n, 'Verknüpfung', 'Verknüpfungen')} entfernt – „${b.bezug}“ bleibt an '
          '„$erste“.';
    });
  }

  Future<void> _kontozeilenLoeschen(Befund b) async {
    final n = b.zeilen.length;
    final worte = _kontozeilen(b.bezug);
    final bestaetigt = await loeschenBestaetigen(
      context,
      n == 1 ? '${worte.kurzEinzahl} löschen?' : '${worte.kurzMehrzahl} löschen?',
      n == 1
          ? '1 ${worte.einzahl} ohne Konto wird gelöscht. Das lässt sich nicht rückgängig machen.'
          : '${ganzzahlText(n)} ${worte.mehrzahl} ohne Konto werden gelöscht. Das lässt sich '
              'nicht rückgängig machen.',
    );
    if (!bestaetigt || !mounted) return;
    await _abhelfen(() async {
      final geloescht =
          await ref.read(datenpruefungRepositoryProvider).kontozeilenLoeschen(b.bezug, _ids(b));
      if (geloescht == 0) return 'Nichts gelöscht – die Einträge gehören wieder zu einem Konto.';
      return '${_anzahl(geloescht, worte.einzahl, worte.mehrzahl)} gelöscht.';
    });
  }

  Future<void> _anfangsstandEntfernen(Befund b) async {
    if (b.zeilen.isEmpty) return;
    final z = b.zeilen.first;
    final name = b.bezug;
    final was = switch ((z.betrag, z.datum)) {
      (final betrag?, _) => 'der Anfangsstand ${euro(betrag)}',
      (null, final am?) => 'das Anfangsdatum ${datumText(am)}',
      _ => 'der Anfangsstand',
    };
    final bestaetigt = await rueckfrage(
      context,
      titel: 'Anfangsstand entfernen?',
      text: 'Beim Konto „$name“ wird $was entfernt. Trag danach im Konto Anfangsstand und '
          'Anfangsdatum zusammen ein.',
      bestaetigen: 'Anfangsstand entfernen',
    );
    if (!bestaetigt || !mounted) return;
    await _abhelfen(() async {
      final n = await ref
          .read(datenpruefungRepositoryProvider)
          .anfangsstandEntfernen(int.parse(z.kennung));
      if (n == 0) return 'Nichts entfernt – der Anfangsstand ist inzwischen vollständig oder leer.';
      return 'Anfangsstand bei „$name“ entfernt.';
    });
  }

  Future<void> _wohnungAnlegen() => _abhelfen(imDialog: true, () async {
        final neu = await ref.read(datenpruefungRepositoryProvider).ersteWohnungAnlegen();
        return neu ? 'Wohnung angelegt.' : 'Nichts angelegt – es gibt schon eine Wohnung.';
      });

  /// Öffnet den [dialog] und liefert den gewählten Eintrag; `null` bei Abbruch.
  Future<_Eintrag?> _waehle(_AuswahlDialog dialog) async {
    final id = await showDialog<int>(context: context, builder: (_) => dialog);
    if (id == null || !mounted) return null;
    return dialog.eintraege.where((e) => e.id == id).firstOrNull;
  }

  /// Die Abrechnungen des Befunds für die Auswahl.
  List<_Eintrag> _abrechnungenAus(Befund b, Datenbestand bestand) {
    final ids = _ids(b).toSet();
    return abrechnungsauswahl(bestand, [
      for (final a in bestand.abrechnungen)
        if (ids.contains(a.id)) a,
    ]);
  }

  Future<void> _hauptwohnungFestlegen(Befund b, Datenbestand bestand) async {
    final ids = _ids(b).toSet();
    final genannte = [
      for (final w in bestand.wohnungen)
        if (ids.contains(w.id)) w,
    ];
    final wahl = await _waehle(_AuswahlDialog(
      titel: 'Hauptsächlich bewohnte Wohnung',
      hinweis: 'Bei den übrigen fällt die Angabe weg. Sonst ändert sich an ihnen nichts.',
      eintraege: [
        for (final w in genannte)
          (
            id: w.id,
            name: w.name,
            zusatz: w.beendet ? 'beendet' : (w.selbstBewohnt ? '' : 'nicht selbst bewohnt'),
          ),
      ],
      knopf: 'Festlegen',
      // Die, die heute gilt: Beendete und nicht selbst bewohnte zählen nicht.
      vorwahl: genannte.where((w) => w.selbstBewohnt && !w.beendet).firstOrNull?.id,
    ));
    if (wahl == null) return;
    await _abhelfen(imDialog: true, () async {
      final n = await ref
          .read(datenpruefungRepositoryProvider)
          .hauptsaechlicheWohnungFestlegen(wahl.id);
      return n == 0
          ? 'Nichts festgelegt – es gilt nur noch eine Wohnung als hauptsächlich bewohnt.'
          : '„${wahl.name}“ gilt jetzt als hauptsächlich bewohnt.';
    });
  }

  Future<void> _wohnungZuordnen(Befund b, Datenbestand bestand) async {
    final wahl = await _waehle(_AuswahlDialog(
      titel: 'Wohnung zuordnen',
      hinweis: 'Alle hier genannten Einträge gehören danach zu der gewählten Wohnung.',
      eintraege: [
        for (final w in bestand.wohnungen)
          (id: w.id, name: w.name, zusatz: w.beendet ? 'beendet' : ''),
      ],
      knopf: 'Zuordnen',
      vorwahl: bestand.wohnungen.length == 1 ? bestand.wohnungen.single.id : null,
    ));
    if (wahl == null) return;
    await _abhelfen(imDialog: true, () async {
      final n = await ref
          .read(datenpruefungRepositoryProvider)
          .wohnungZuordnen(b.bezug, _ids(b), wohnung: wahl.id);
      if (n == 0) return 'Nichts zugeordnet – die Einträge haben wieder eine Wohnung.';
      final was = b.bezug == Prueftabelle.zaehler
          ? _anzahl(n, 'Zähler', 'Zähler')
          : _anzahl(n, 'Abrechnung', 'Abrechnungen');
      return '$was „${wahl.name}“ zugeordnet.';
    });
  }

  Future<void> _positionenZuordnen(Befund b, Datenbestand bestand) async {
    // Das jüngste Ende zuerst; ohne Ende zuletzt.
    final abrechnungen = [...bestand.abrechnungen]..sort((x, y) {
        final nachEnde = switch ((x.bis, y.bis)) {
          (null, null) => 0,
          (null, _) => 1,
          (_, null) => -1,
          (final bx?, final by?) => by.compareTo(bx),
        };
        return nachEnde != 0 ? nachEnde : x.id.compareTo(y.id);
      });
    final wahl = await _waehle(_AuswahlDialog(
      titel: 'Abrechnung zuordnen',
      hinweis: 'Die Kostenarten zählen danach im Ergebnis dieser Abrechnung mit.',
      eintraege: abrechnungsauswahl(bestand, abrechnungen),
      knopf: 'Zuordnen',
    ));
    if (wahl == null) return;
    await _abhelfen(imDialog: true, () async {
      final n = await ref
          .read(datenpruefungRepositoryProvider)
          .positionenZuordnen(_ids(b), abrechnung: wahl.id);
      if (n == 0) return 'Nichts zugeordnet – die Kostenarten haben wieder eine Abrechnung.';
      return '${_anzahl(n, 'Kostenart', 'Kostenarten')} „${wahl.name}“ zugeordnet.';
    });
  }

  Future<void> _positionenLoeschen(Befund b) async {
    final n = b.zeilen.length;
    final bestaetigt = await loeschenBestaetigen(
      context,
      n == 1 ? 'Kostenart löschen?' : 'Kostenarten löschen?',
      '${_anzahl(n, 'Kostenart', 'Kostenarten')} ohne Abrechnung ${n == 1 ? 'wird' : 'werden'} '
          'gelöscht. Das lässt sich nicht rückgängig machen.',
    );
    if (!bestaetigt || !mounted) return;
    await _abhelfen(imDialog: true, () async {
      final geloescht =
          await ref.read(datenpruefungRepositoryProvider).positionenLoeschen(_ids(b));
      if (geloescht == 0) return 'Nichts gelöscht – die Kostenarten haben wieder eine Abrechnung.';
      return '${_anzahl(geloescht, 'Kostenart', 'Kostenarten')} gelöscht.';
    });
  }

  // Ohne Rückfrage: Es ändert sich kein eingetragener Wert.
  Future<void> _steuerbelegeTrennen(Befund b) => _abhelfen(imDialog: true, () async {
        final n =
            await ref.read(datenpruefungRepositoryProvider).steuernummernTrennen(_ids(b));
        return n == 0
            ? 'Nichts getrennt – die Angaben haben sich inzwischen geändert.'
            : 'Steuerbelege getrennt.';
      });

  // Ohne Rückfrage wie bei den Konten: Es geht nur ein Verweis ohne Bedeutung
  // verloren.
  Future<void> _berichtigungLoesen(Befund b) => _abhelfen(imDialog: true, () async {
        final n =
            await ref.read(datenpruefungRepositoryProvider).berichtigungLoesen(_ids(b).single);
        return n == 0
            ? 'Nichts entfernt – den Verweis gibt es nicht mehr.'
            : 'Verweis entfernt.';
      });

  Future<void> _berichtigungFestlegen(Befund b, Datenbestand bestand) async {
    final ring = b.bezug == Berichtigungslage.ring;
    final wahl = await _waehle(_AuswahlDialog(
      titel: ring ? 'Welche ist die ursprüngliche?' : 'Welche Abrechnung gilt?',
      hinweis: ring
          ? 'Die gewählte gilt danach nicht mehr als Berichtigung.'
          : 'Nur die gewählte zählt danach. Die übrigen bleiben als ersetzte Abrechnungen stehen.',
      eintraege: _abrechnungenAus(b, bestand),
      knopf: 'Festlegen',
    ));
    if (wahl == null) return;
    await _abhelfen(imDialog: true, () async {
      final repo = ref.read(datenpruefungRepositoryProvider);
      final n = ring
          ? await repo.urspruenglicheFestlegen(_ids(b), urspruenglich: wahl.id)
          : await repo.geltendeBerichtigungFestlegen(_ids(b), gilt: wahl.id);
      return n == 0
          ? 'Nichts festgelegt – die Angaben haben sich inzwischen geändert.'
          : 'Festgelegt: „${wahl.name}“.';
    });
  }

  // Ohne Rückfrage: Der Knopf nennt den alten und den neuen Wert selbst.
  Future<void> _standBerichtigen(Befund b) => _abhelfen(imDialog: true, () async {
        final t = b.tausch!;
        final geaendert = await ref.read(zaehlerRepositoryProvider).stelleTauschRichtig(t.befund);
        return geaendert
            ? 'Stand bei „${b.bezug}“ geändert: ${mengeText(t.befund.richtig, t.einheit)}.'
            : 'Nichts geändert – der Stand passt inzwischen.';
      });

  /// Die Textknöpfe eines Befunds – was die Prüfung als Abhilfe nennt, in der
  /// Reihenfolge anlegen, zuordnen, löschen.
  List<Widget> _knoepfe(Befund b) {
    Widget knopf(String text, Future<void> Function() aktion,
            {bool rot = false, bool gesperrt = false}) =>
        TextButton(
          style: rot ? TextButton.styleFrom(foregroundColor: AppFarben.statusKritisch) : null,
          onPressed: _beschaeftigt || gesperrt ? null : () => _einmal(aktion),
          child: Text(text),
        );
    bool mit(Abhilfe abhilfe) => b.abhilfen.contains(abhilfe);
    // Ohne gelesenen Bestand gibt es keine Konten zur Wahl.
    final bestand = _bestand;
    final zuordenbar =
        bestand != null && mit(Abhilfe.zuordnen) && zuordenbareKonten(b, bestand).isNotEmpty;

    return switch (b.art) {
      Befundart.zahlungOhneVertrag ||
      Befundart.zahlungOhneKredit ||
      Befundart.zahlungsartUnbekannt =>
        [
          if (mit(Abhilfe.zuordnen)) knopf('Zuordnen …', () => _zahlungenZuordnen(b)),
          if (mit(Abhilfe.loeschen)) knopf('Löschen', () => _zahlungenLoeschen(b), rot: true),
        ],
      Befundart.kategorieFehlt || Befundart.festeKategorieFehlt => [
          if (mit(Abhilfe.wiederAnlegen) && !_ohneName(b))
            knopf('Wieder anlegen', () => _wiederAnlegen(b)),
          if (mit(Abhilfe.zuordnen)) knopf('Ersetzen …', () => _kategorieErsetzen(b)),
        ],
      Befundart.handwahlOhneZiel => [
          if (mit(Abhilfe.loeschen)) knopf('Handwahl verwerfen', () => _handwahlVerwerfen(b)),
        ],
      Befundart.stichwortOhneZiel => [
          if (mit(Abhilfe.loeschen))
            knopf('Zuordnung verwerfen', () => _stichwortzuordnungVerwerfen(b)),
        ],
      Befundart.einnahmeUnterAusgaben => [
          if (mit(Abhilfe.alsErstattung))
            knopf('Als Erstattung führen …', () => _alsErstattungFuehren(b)),
        ],
      Befundart.unterzeileOhneHaupteintrag => [
          if (mit(Abhilfe.loeschen)) knopf('Löschen', () => _unterzeilenLoeschen(b), rot: true),
        ],
      Befundart.postenGeteilt => [
          if (mit(Abhilfe.zusammenfuehren))
            knopf('Zusammenführen …', () => _zusammenfuehren(b)),
        ],
      Befundart.dateiBeschaedigt ||
      Befundart.nameDoppelt ||
      Befundart.buchungstypUnbekannt ||
      Befundart.kategorieUmbuchungInListe =>
        const [],
      Befundart.bestandskontoUngueltig => [
          if (bestand != null && mit(Abhilfe.festlegen))
            bestand.konten.isEmpty
                ? knopf('Konto anlegen', _bestandskontoAnlegen)
                : knopf('Festlegen …', () => _bestandskontoFestlegen(b)),
        ],
      Befundart.hauptkontoUngueltig => [
          if (bestand != null && mit(Abhilfe.festlegen))
            knopf('Festlegen …', () => _hauptkontoFestlegen(b)),
        ],
      Befundart.bewegungOhneKonto => [
          if (zuordenbar) knopf('Zuordnen …', () => _bewegungenZuordnen(b)),
        ],
      Befundart.kontoverweisUnbekannt => [
          if (zuordenbar) knopf('Zuordnen …', () => _kontoverweiseZuordnen(b)),
          if (mit(Abhilfe.loeschen))
            knopf('Verweis entfernen', () => _kontoverweiseEntfernen(b)),
        ],
      Befundart.kontoAnMehrerenPositionen => [
          if (mit(Abhilfe.loeschen) && b.kontoId != null && b.zeilen.length > 1)
            knopf('Verknüpfung entfernen', () => _verknuepfungenEntfernen(b)),
        ],
      Befundart.kontozeileOhneKonto => [
          if (mit(Abhilfe.loeschen)) knopf('Löschen', () => _kontozeilenLoeschen(b), rot: true),
        ],
      Befundart.anfangsstandHalb => [
          if (mit(Abhilfe.loeschen))
            knopf('Anfangsstand entfernen', () => _anfangsstandEntfernen(b)),
        ],
      Befundart.bewegungAnEigenesKonto => [
          if (bestand != null && mit(Abhilfe.zuordnen))
            // Gesperrt wie „Festlegen …“ und „Zuordnen …“, solange die
            // Kontostände laden.
            knopf('Zur Umbuchung machen …', () => _zurUmbuchung(b),
                gesperrt: ref.watch(kontostaendeLadenProvider)),
        ],
      Befundart.wohnungUngueltig => [
          if (mit(Abhilfe.festlegen))
            if (b.zeilen.isEmpty)
              knopf('Wohnung anlegen', _wohnungAnlegen)
            else if (bestand != null)
              knopf('Festlegen …', () => _hauptwohnungFestlegen(b, bestand)),
        ],
      Befundart.wohnungFehlt => [
          // Ohne jede Wohnung gibt es nichts zu wählen; die legt eine andere
          // Karte an.
          if (bestand != null && bestand.wohnungen.isNotEmpty && mit(Abhilfe.zuordnen))
            knopf('Zuordnen …', () => _wohnungZuordnen(b, bestand)),
        ],
      Befundart.positionOhneAbrechnung => [
          if (bestand != null && bestand.abrechnungen.isNotEmpty && mit(Abhilfe.zuordnen))
            knopf('Zuordnen …', () => _positionenZuordnen(b, bestand)),
          if (mit(Abhilfe.loeschen)) knopf('Löschen', () => _positionenLoeschen(b), rot: true),
        ],
      Befundart.steuernummerDoppelt => [
          if (mit(Abhilfe.trennen)) knopf('Trennen', () => _steuerbelegeTrennen(b)),
        ],
      Befundart.berichtigungUngueltig => [
          if (bestand != null && mit(Abhilfe.festlegen))
            knopf('Festlegen …', () => _berichtigungFestlegen(b, bestand)),
          if (mit(Abhilfe.loeschen)) knopf('Verweis entfernen', () => _berichtigungLoesen(b)),
        ],
      Befundart.standNachTausch => [
          if (b.tausch case final t? when mit(Abhilfe.standBerichtigen))
            knopf(
              '${_tauschfeld(t)} ${mengeText(t.befund.richtig, '')} statt '
              '${mengeText(t.befund.bisher, t.einheit)}',
              () => _standBerichtigen(b),
            ),
        ],
    };
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final befunde = _befunde;
    final nichtLesbar = _nichtLesbar;
    final abhilfeFehler = _abhilfeFehler;
    final meldung = _meldung;
    // Die Rückfrage „Als Erstattung führen?“ liest die archivierten Jahre; so
    // stehen sie bereit, wenn der Nutzer den Knopf drückt.
    ref.watch(festgehaltenProvider);
    // Ebenso die Steuerbelege, die beim Löschen von Zahlungen und beim Umstellen
    // einer Buchung bleiben.
    ref.watch(belegquellenProvider);
    // Buchungen mit eigenem Konto als Gegenkonto, Einnahmen unter
    // Ausgaben-Kategorien und früher geteilte Einträge sind keine
    // Auffälligkeit, nur ein Hinweis oder Angebot: Sie stehen in eigenen
    // Abschnitten unter den übrigen Befunden.
    final eigenesKonto = [
      for (final b in befunde ?? const <Befund>[])
        if (b.art == Befundart.bewegungAnEigenesKonto) b,
    ];
    // Die Rückfrage „Zur Umbuchung machen?“ nennt bei einer Ausgabe die feste
    // Ausgabe, deren Abgleich sie danach nicht mehr findet.
    if (eigenesKonto.any((b) => b.buchungstyp == buchungstypAusgabe)) {
      ref.watch(postenuebersichtProvider(Postenart.ausgabe));
    }
    final erstattung = [
      for (final b in befunde ?? const <Befund>[])
        if (b.art == Befundart.einnahmeUnterAusgaben) b,
    ];
    final geteilt = [
      for (final b in befunde ?? const <Befund>[])
        if (b.art == Befundart.postenGeteilt) b,
    ];
    final andere = [
      for (final b in befunde ?? const <Befund>[])
        if (b.art != Befundart.postenGeteilt &&
            b.art != Befundart.einnahmeUnterAusgaben &&
            b.art != Befundart.bewegungAnEigenesKonto)
          b,
    ];
    final beschaedigt = andere.any((b) => b.art == Befundart.dateiBeschaedigt);
    // Die beschädigte Datei hat ihr eigenes Band und zählt nicht zu den Auffälligkeiten.
    final auffaellig = andere.length - (beschaedigt ? 1 : 0);
    // „Etwas gefunden“ stimmt nur, solange etwas gefunden ist.
    final einleitung = widget.nachUpdate && (befunde == null || andere.isNotEmpty)
        ? _einleitungNachUpdate
        : _einleitung;

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 608),
        child: Padding(
          padding: const EdgeInsets.all(Mass.abstand24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Daten prüfen',
                style: text.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
              ),
              const SizedBox(height: Mass.abstand24),
              Text(einleitung, style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer)),
              const SizedBox(height: Mass.abstand20),
              if (befunde == null)
                const _Laeuft()
              else if (nichtLesbar != null)
                _Ergebnisband(
                  typ: StatusTyp.warnung,
                  titel: 'Die Daten ließen sich gerade nicht lesen',
                  zusatz: 'Die Prüfung ist nicht gelaufen – über den Zustand der Daten sagt das '
                      'nichts. Versuch es gleich noch einmal.',
                  meldung: 'Meldung: $nichtLesbar',
                )
              else ...[
                if (andere.isEmpty)
                  const _Ergebnisband(
                    typ: StatusTyp.positiv,
                    titel: 'Alles in Ordnung',
                    zusatz: 'Nichts zeigt ins Leere.',
                  ),
                if (beschaedigt)
                  const _Ergebnisband(
                    typ: StatusTyp.kritisch,
                    titel: 'Die Datenbankdatei ist beschädigt',
                    zusatz: 'Arbeite nicht weiter und hol eine ältere Kopie zurück – unter '
                        '„Einstellungen › Sicherungen“.',
                  ),
                if (beschaedigt && auffaellig > 0) const SizedBox(height: Mass.abstand12),
                if (auffaellig > 0)
                  _Ergebnisband(
                    typ: StatusTyp.warnung,
                    titel: '${anzahlText(auffaellig, 'Auffälligkeit', 'Auffälligkeiten')} gefunden',
                    zusatz: 'Solange sie bestehen, fehlen Beträge in Auswertungen oder stehen an '
                        'der falschen Stelle.',
                  ),
                if (abhilfeFehler != null) ...[
                  const SizedBox(height: Mass.abstand12),
                  _Ergebnisband(
                    typ: StatusTyp.kritisch,
                    titel: 'Das hat nicht geklappt',
                    zusatz: abhilfeFehler,
                  ),
                ],
                if (meldung != null) ...[
                  const SizedBox(height: Mass.abstand12),
                  Hinweisband(typ: StatusTyp.positiv, text: meldung),
                ],
                if (befunde.isNotEmpty) ...[
                  const SizedBox(height: Mass.abstand20),
                  // Nur die Liste rollt; Ergebnis und Knöpfe bleiben stehen.
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (i, b) in andere.indexed) ...[
                            if (i > 0) const SizedBox(height: Mass.abstand12),
                            _Befundkarte(text: befundText(b), knoepfe: _knoepfe(b)),
                          ],
                          if (eigenesKonto.isNotEmpty) ...[
                            if (andere.isNotEmpty) const SizedBox(height: Mass.abstand20),
                            Text(
                              _eigenesKontoTitel,
                              style: text.titleSmall?.copyWith(color: AppFarben.textPrimaer),
                            ),
                            const SizedBox(height: Mass.abstand4),
                            Text(
                              _eigenesKontoErklaerung,
                              style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                            ),
                            for (final b in eigenesKonto) ...[
                              const SizedBox(height: Mass.abstand12),
                              _Befundkarte(text: befundText(b), knoepfe: _knoepfe(b)),
                            ],
                          ],
                          if (erstattung.isNotEmpty) ...[
                            if (andere.isNotEmpty || eigenesKonto.isNotEmpty)
                              const SizedBox(height: Mass.abstand20),
                            Text(
                              _erstattungTitel,
                              style: text.titleSmall?.copyWith(color: AppFarben.textPrimaer),
                            ),
                            const SizedBox(height: Mass.abstand4),
                            Text(
                              _erstattungErklaerung,
                              style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                            ),
                            for (final b in erstattung) ...[
                              const SizedBox(height: Mass.abstand12),
                              _Befundkarte(text: befundText(b), knoepfe: _knoepfe(b)),
                            ],
                          ],
                          if (geteilt.isNotEmpty) ...[
                            if (andere.isNotEmpty ||
                                eigenesKonto.isNotEmpty ||
                                erstattung.isNotEmpty)
                              const SizedBox(height: Mass.abstand20),
                            Text(
                              _geteiltTitel,
                              style: text.titleSmall?.copyWith(color: AppFarben.textPrimaer),
                            ),
                            const SizedBox(height: Mass.abstand4),
                            Text(
                              _geteiltErklaerung,
                              style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                            ),
                            for (final b in geteilt) ...[
                              const SizedBox(height: Mass.abstand12),
                              _Befundkarte(text: befundText(b), knoepfe: _knoepfe(b)),
                            ],
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ],
              const SizedBox(height: Mass.abstand24),
              Row(
                children: [
                  TextButton(
                    onPressed: befunde == null || _beschaeftigt ? null : _erneutPruefen,
                    child: const Text('Erneut prüfen'),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Schließen'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Zustand „Prüfung läuft“.
class _Laeuft extends StatelessWidget {
  const _Laeuft();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: Mass.abstand12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: Mass.abstand12),
            Text(
              'Daten werden geprüft …',
              style:
                  Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
            ),
          ],
        ),
      );
}

/// Das Ergebnis der Prüfung als farbiges Band: oben, was herauskam, darunter,
/// was das heißt. Farben und Maße wie beim `Hinweisband`, das nur eine Zeile kennt.
class _Ergebnisband extends StatelessWidget {
  const _Ergebnisband({
    required this.typ,
    required this.titel,
    required this.zusatz,
    this.meldung,
  });

  final StatusTyp typ;
  final String titel;
  final String zusatz;

  /// Eine technische Meldung, klein darunter und zum Kopieren auswählbar.
  final String? meldung;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand16, vertical: Mass.abstand12),
      decoration: BoxDecoration(
        color: typ.hintergrund,
        borderRadius: BorderRadius.circular(Mass.radiusKarte),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: typ.farbe, shape: BoxShape.circle),
          ),
          const SizedBox(width: Mass.abstand12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titel, style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer)),
                const SizedBox(height: 2),
                Text(zusatz, style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer)),
                if (meldung case final meldung?) ...[
                  const SizedBox(height: Mass.abstand4),
                  SelectableText(
                    meldung,
                    style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Ein Befund als umrandete Karte: Titel, Erklärung und rechts darunter die
/// Abhilfen.
class _Befundkarte extends StatelessWidget {
  const _Befundkarte({required this.text, required this.knoepfe});

  final ({String titel, String erklaerung}) text;
  final List<Widget> knoepfe;

  @override
  Widget build(BuildContext context) {
    final stil = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: AppFarben.rahmenStandard),
        borderRadius: BorderRadius.circular(Mass.radiusKarte),
      ),
      child: Padding(
        // Die Knöpfe bringen ihren Innenrand mit und rücken deshalb näher an den Rahmen.
        padding: EdgeInsets.fromLTRB(
          Mass.abstand16,
          Mass.abstand16,
          Mass.abstand8,
          knoepfe.isEmpty ? Mass.abstand16 : Mass.abstand8,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: Mass.abstand8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(text.titel, style: stil.labelLarge?.copyWith(color: AppFarben.textPrimaer)),
                  const SizedBox(height: Mass.abstand4),
                  Text(
                    text.erklaerung,
                    style: stil.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                  ),
                ],
              ),
            ),
            if (knoepfe.isNotEmpty) ...[
              const SizedBox(height: Mass.abstand8),
              Wrap(alignment: WrapAlignment.end, children: knoepfe),
            ],
          ],
        ),
      ),
    );
  }
}

/// Der Vertrag oder Kredit, dem Zahlungen zugeordnet werden.
typedef _Ziel = ({bool kredit, String name});

/// Unterdialog „Zahlungen zuordnen“: wählt den Vertrag oder Kredit, zu dem
/// die Zahlungen eines Befunds wandern. Schließt mit der Wahl, bei Abbruch
/// mit `null`.
class _ZahlungenZuordnenDialog extends ConsumerStatefulWidget {
  const _ZahlungenZuordnenDialog({required this.befund});

  final Befund befund;

  @override
  ConsumerState<_ZahlungenZuordnenDialog> createState() => _ZahlungenZuordnenDialogState();
}

class _ZahlungenZuordnenDialogState extends ConsumerState<_ZahlungenZuordnenDialog> {
  final _formular = GlobalKey<FormState>();
  _Ziel? _ziel;

  void _zuordnen() {
    if (!_formular.currentState!.validate()) return;
    Navigator.of(context).pop(_ziel);
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.befund;
    final n = b.zeilen.length;
    final einer = n == 1;
    // Als Menge: Ein doppelt vergebener Name steht nur einmal zur Wahl.
    final ziele = <_Ziel>{
      for (final v in ref.watch(vertragsuebersichtProvider).value ?? const <VertragMitStand>[])
        (kredit: false, name: v.vertrag.name),
      for (final k in ref.watch(kredituebersichtProvider).value ?? const <KreditMitStand>[])
        (kredit: true, name: k.zeile.name),
    };
    final betrag = '${einer ? '1 Zahlung über' : '$n Zahlungen über zusammen'} ${euro(_summe(b))}';

    return Dialograhmen(
      titel: einer ? 'Zahlung zuordnen' : 'Zahlungen zuordnen',
      formular: _formular,
      speichernText: 'Zuordnen',
      // Eine Abhilfe der Datenprüfung ändert viele Einträge auf einmal: nur per Knopf.
      enterSpeichert: false,
      onSpeichern: _zuordnen,
      kinder: [
        Dialoghinweis(
          b.art == Befundart.zahlungsartUnbekannt
              ? '$betrag ${einer ? 'trägt' : 'tragen'} die unbekannte Zahlungsart „${b.bezug}“.'
              : '$betrag ${einer ? 'zeigt' : 'zeigen'} auf „${b.bezug}“.',
        ),
        Formularzeile(felder: [
          DropdownButtonFormField<_Ziel>(
            isExpanded: true,
            icon: auswahlpfeil,
            initialValue: _ziel,
            decoration: InputDecoration(
              labelText: 'Zuordnung',
              helperText: ziele.isEmpty ? 'Noch kein Vertrag oder Kredit angelegt' : null,
            ),
            items: [
              for (final z in ziele)
                DropdownMenuItem(
                  value: z,
                  child: Text(
                    zuordnungText((
                      zahlungsart: z.kredit ? zahlungsartKreditrate : zahlungsartVertrag,
                      name: z.name,
                    )),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (z) => _ziel = z,
            validator: (z) => z == null ? 'Pflichtfeld' : null,
          ),
        ]),
        Dialogfusstext(
          einer
              ? 'Die Zahlung wandert zu dem gewählten Vertrag oder Kredit.'
              : 'Alle $n Zahlungen wandern zu dem gewählten Vertrag oder Kredit.',
        ),
      ],
    );
  }
}

/// Der Satz zum Abgleich, wenn Bewegungen von [vorher] nach [nachher]
/// wandern; `null`, solange die Kontostände nicht frisch gelesen sind.
String? _abgleichband(
  WidgetRef ref, {
  required List<Kontoseite> vorher,
  required List<Kontoseite> nachher,
}) {
  final staende = ref.watch(kontostaendeProvider);
  if (ref.watch(kontostaendeLadenProvider) || staende.hasError || !staende.hasValue) {
    return null;
  }
  return abgleichtext(vorher: vorher, nachher: nachher, staende: staende.requireValue);
}

/// Unterdialog „Konto für die Buchungen aus der Zeit vor den Konten“ bzw.
/// „Hauptkonto festlegen“. Liefert die id des gewählten Kontos.
class _KontoFestlegenDialog extends ConsumerStatefulWidget {
  const _KontoFestlegenDialog({
    required this.hauptkonto,
    required this.befund,
    required this.bestand,
  });

  final bool hauptkonto;
  final Befund befund;
  final Datenbestand bestand;

  @override
  ConsumerState<_KontoFestlegenDialog> createState() => _KontoFestlegenDialogState();
}

class _KontoFestlegenDialogState extends ConsumerState<_KontoFestlegenDialog> {
  final _formular = GlobalKey<FormState>();

  /// Die Konten zur Wahl, in der Reihenfolge der Auswahl.
  late final List<Pruefkonto> _konten = _zurWahl();

  /// Das Konto, mit dem die App bisher die Buchungen aus der Zeit vor den
  /// Konten rechnet: das kleinste mit dem Merkmal.
  late final int? _bisher = _kleinste([
    for (final k in widget.bestand.konten)
      if (k.bestand) k,
  ]);

  late int? _wahl = _vorwahl();

  static int? _kleinste(Iterable<Pruefkonto> konten) => konten.isEmpty
      ? null
      : konten.map((k) => k.id).reduce((a, c) => a < c ? a : c);

  List<Pruefkonto> _zurWahl() {
    final alle = widget.bestand.konten;
    if (widget.hauptkonto) {
      return [
        for (final k in alle)
          if (k.geschlossenAm == null) k,
      ];
    }
    final ids = [for (final z in widget.befund.zeilen) int.tryParse(z.kennung)];
    final genannt = [
      for (final id in ids)
        for (final k in alle)
          if (k.id == id) k,
    ];
    // Ohne Zeilen – oder sind die genannten Konten inzwischen fort – stehen
    // alle zur Wahl.
    return genannt.isEmpty ? alle : genannt;
  }

  int? _vorwahl() {
    if (widget.hauptkonto) {
      return [
        for (final k in _konten)
          if (k.hauptkonto) k.id,
      ].firstOrNull ?? _konten.firstOrNull?.id;
    }
    return _kleinste(_konten.where((k) => k.bestand)) ?? _kleinste(_konten);
  }

  void _festlegen() {
    final wahl = _wahl;
    if (wahl == null) return;
    Navigator.of(context).pop(wahl);
  }

  /// Das Band, wenn die Wahl Buchungen und Zahlungen ohne Konto in ein
  /// anderes Konto verschiebt und dort ein Abgleich danach nicht mehr stimmt.
  String? _band() {
    final wahl = _wahl;
    if (wahl == null || wahl == _bisher) return null;
    final bisher = _bisher;
    final bewegungen = widget.bestand.ohneKontoId;
    return _abgleichband(
      ref,
      vorher: [
        if (bisher != null)
          for (final x in bewegungen) (kontoId: bisher, datum: x.datum, betrag: x.wirkung),
      ],
      nachher: [for (final x in bewegungen) (kontoId: wahl, datum: x.datum, betrag: x.wirkung)],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.hauptkonto && _konten.isEmpty) {
      // Nichts zur Wahl: kein Festlegen, nur der Satz und „OK“.
      return AlertDialog(
        title: const Text('Hauptkonto festlegen'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: rueckfrageTextbreite),
          child: const Text('Es gibt kein offenes Konto. Öffne zuerst ein Konto wieder.'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('OK')),
        ],
      );
    }
    final zeilen = widget.befund.zeilen;
    final laedt = !widget.hauptkonto && ref.watch(kontostaendeLadenProvider);
    // Die Wahl des Hauptkontos verschiebt keine Bewegung.
    final band = widget.hauptkonto ? null : _band();

    return Dialograhmen(
      titel: widget.hauptkonto
          ? 'Hauptkonto festlegen'
          : 'Konto für die Buchungen aus der Zeit vor den Konten',
      formular: _formular,
      speichernText: 'Festlegen',
      // Wie jede Abhilfe der Datenprüfung: nur per Knopf.
      enterSpeichert: false,
      // Gegen halb gelesene Kontostände ließe sich kein Abgleich prüfen.
      onSpeichern: laedt ? null : _festlegen,
      kinder: [
        Dialoghinweis(
          widget.hauptkonto
              ? 'Das Hauptkonto ist die Vorgabe in neuen Buchungen und Zahlungen.'
              : zeilen.isEmpty
                  ? 'Die Buchungen aus der Zeit vor den Konten stehen danach bei dem Konto, das '
                      'du hier festlegst.'
                  : 'Bisher rechnet die App mit „${zeilen.first.bezeichnung}“ (dem ältesten). '
                      'Die anderen gelten danach nicht mehr als Konto aus der Umstellung; ihre '
                      'eigenen Buchungen bleiben bei ihnen.',
        ),
        RadioGroup<int>(
          groupValue: _wahl,
          onChanged: (v) => setState(() => _wahl = v),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final k in _konten)
                RadioListTile<int>(value: k.id, title: Text(_kontoname(k))),
            ],
          ),
        ),
        if (band != null) ...[
          const SizedBox(height: Mass.abstand16),
          Hinweisband(typ: StatusTyp.warnung, text: band),
        ],
      ],
    );
  }
}

/// Ein Eintrag im [_AuswahlDialog].
typedef _Eintrag = ({int id, String name, String zusatz});

/// Unterdialog mit einer Auswahl aus Wohnungen oder Abrechnungen. Schließt mit
/// der gewählten id, bei Abbruch mit `null`.
class _AuswahlDialog extends StatefulWidget {
  const _AuswahlDialog({
    required this.titel,
    required this.hinweis,
    required this.eintraege,
    required this.knopf,
    this.vorwahl,
  });

  final String titel;
  final String hinweis;

  /// `zusatz` steht als zweite Zeile unter dem Namen, wenn er nicht leer ist.
  final List<_Eintrag> eintraege;
  final String knopf;
  final int? vorwahl;

  @override
  State<_AuswahlDialog> createState() => _AuswahlDialogState();
}

class _AuswahlDialogState extends State<_AuswahlDialog> {
  final _formular = GlobalKey<FormState>();
  late int? _wahl = widget.vorwahl;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final wahl = _wahl;
    return Dialograhmen(
      titel: widget.titel,
      formular: _formular,
      speichernText: widget.knopf,
      // Wie jede Abhilfe der Datenprüfung: nur per Knopf.
      enterSpeichert: false,
      onSpeichern: wahl == null ? null : () => Navigator.of(context).pop(wahl),
      kinder: [
        Dialoghinweis(widget.hinweis),
        RadioGroup<int>(
          groupValue: wahl,
          onChanged: (v) => setState(() => _wahl = v),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final e in widget.eintraege)
                RadioListTile<int>(
                  value: e.id,
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    e.name,
                    style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
                  ),
                  subtitle: e.zusatz.isEmpty
                      ? null
                      : Text(
                          e.zusatz,
                          style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                        ),
                ),
            ],
          ),
        ),
        const SizedBox(height: Mass.abstand16),
      ],
    );
  }
}

/// Unterdialog „Konto zuordnen“ (Bewegungen und Kontoverweise, die auf ein
/// Konto zeigen, das es nicht gibt). Liefert die id des gewählten Kontos.
class _KontoZuordnenDialog extends ConsumerStatefulWidget {
  const _KontoZuordnenDialog({required this.befund, required this.bestand});

  final Befund befund;
  final Datenbestand bestand;

  @override
  ConsumerState<_KontoZuordnenDialog> createState() => _KontoZuordnenDialogState();
}

class _KontoZuordnenDialogState extends ConsumerState<_KontoZuordnenDialog> {
  final _formular = GlobalKey<FormState>();
  int? _wahl;

  late final List<Pruefkonto> _konten = zuordenbareKonten(widget.befund, widget.bestand);

  bool get _bewegungen => widget.befund.art == Befundart.bewegungOhneKonto;

  void _zuordnen() {
    if (!_formular.currentState!.validate()) return;
    Navigator.of(context).pop(_wahl);
  }

  /// Das Band, wenn die Buchungen und Zahlungen des Befunds im gewählten
  /// Konto einen Abgleich verschieben. Die fehlende Kennung hat keinen Stand,
  /// Importzeilen zählen zu keinem.
  String? _band() {
    final wahl = _wahl;
    if (wahl == null) return null;
    final eigene = {
      for (final v in widget.bestand.kontoverweise)
        if (v.eigenes) (v.tabelle, '${v.id}'): v,
    };
    return _abgleichband(
      ref,
      vorher: const [],
      nachher: [
        for (final z in widget.befund.zeilen)
          if (z.tabelle == Prueftabelle.buchungen || z.tabelle == Prueftabelle.zahlungen)
            if (eigene[(z.tabelle, z.kennung)] case final v?)
              if ((v.wirkung, v.datum ?? z.datum) case (final wirkung?, final datum?))
                (kontoId: wahl, datum: datum, betrag: wirkung),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.befund;
    final n = b.zeilen.length;
    final einer = n == 1;
    final laedt = _bewegungen && ref.watch(kontostaendeLadenProvider);
    final band = _bewegungen ? _band() : null;

    return Dialograhmen(
      titel: 'Konto zuordnen',
      formular: _formular,
      speichernText: 'Zuordnen',
      // Eine Abhilfe der Datenprüfung ändert viele Einträge auf einmal: nur per Knopf.
      enterSpeichert: false,
      // Gegen halb gelesene Kontostände ließe sich kein Abgleich prüfen.
      onSpeichern: laedt ? null : _zuordnen,
      kinder: [
        Dialoghinweis('${befundText(b).titel}.'),
        Formularzeile(felder: [
          DropdownButtonFormField<int>(
            isExpanded: true,
            icon: auswahlpfeil,
            initialValue: _wahl,
            decoration: const InputDecoration(labelText: 'Konto'),
            items: [
              for (final k in _konten)
                DropdownMenuItem(
                  value: k.id,
                  child: Text(_kontoname(k), overflow: TextOverflow.ellipsis),
                ),
            ],
            // Das Band hängt an der Wahl.
            onChanged: (id) => setState(() => _wahl = id),
            validator: (id) => id == null ? 'Pflichtfeld' : null,
          ),
        ]),
        if (band != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Hinweisband(typ: StatusTyp.warnung, text: band),
          ),
        Dialogfusstext(
          _bewegungen
              ? (einer
                  ? 'Der Eintrag wandert zu dem gewählten Konto.'
                  : 'Alle ${ganzzahlText(n)} Einträge wandern zu dem gewählten Konto.')
              : (einer
                  ? 'Der Verweis zeigt danach auf das gewählte Konto.'
                  : 'Alle ${ganzzahlText(n)} Verweise zeigen danach auf das gewählte Konto.'),
        ),
      ],
    );
  }
}

/// Unterdialog „Kategorie ersetzen“: wählt aus der Liste die Kategorie, die
/// alle Einträge eines Befunds bekommen. Schließt mit der Wahl, bei Abbruch
/// mit `null`.
class _KategorieErsetzenDialog extends ConsumerStatefulWidget {
  const _KategorieErsetzenDialog({required this.befund});

  final Befund befund;

  @override
  ConsumerState<_KategorieErsetzenDialog> createState() => _KategorieErsetzenDialogState();
}

class _KategorieErsetzenDialogState extends ConsumerState<_KategorieErsetzenDialog> {
  final _formular = GlobalKey<FormState>();
  String? _neu;

  void _ersetzen() {
    if (!_formular.currentState!.validate()) return;
    Navigator.of(context).pop(_neu);
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.befund;
    final n = b.zeilen.length;
    final einer = n == 1;
    final kategorien = ref.watch(listenwerteProvider(_liste(b))).value ?? const <String>[];
    // So geht das Ersetzen mit Budget und Budgetänderungen um; ohne beides
    // steht der Satz nicht da.
    final mitBudget = b.zeilen.any((z) => z.tabelle == Prueftabelle.budgets);
    final aenderungen = b.zeilen.where((z) => z.tabelle == Prueftabelle.budgetstaende).length;
    final budget = switch ((mitBudget, aenderungen)) {
      _ when _ohneName(b) => '',
      (true, 0) =>
        ' Das Budget für „${b.bezug}“ geht auf sie über; hat sie schon eines, entfällt es.',
      (true, 1) => ' Das Budget für „${b.bezug}“ und seine Budgetänderung gehen auf sie über; '
          'hat sie schon ein Budget, entfallen sie.',
      (true, _) => ' Das Budget für „${b.bezug}“ und seine $aenderungen Budgetänderungen gehen '
          'auf sie über; hat sie schon ein Budget, entfallen sie.',
      (false, 0) => '',
      (false, 1) => ' Die Budgetänderung von „${b.bezug}“ geht auf sie über; hat sie schon ein '
          'Budget, entfällt sie.',
      (false, _) => ' Die $aenderungen Budgetänderungen von „${b.bezug}“ gehen auf sie über; '
          'hat sie schon ein Budget, entfallen sie.',
    };

    return Dialograhmen(
      titel: 'Kategorie ersetzen',
      formular: _formular,
      speichernText: 'Ersetzen',
      // Wie beim Zuordnen: nur per Knopf.
      enterSpeichert: false,
      onSpeichern: _ersetzen,
      kinder: [
        Dialoghinweis(
          _ohneName(b)
              ? '${einer ? '1 Eintrag' : '$n Einträge'} der ${_listenname(b)} '
                  '${einer ? 'hat' : 'haben'} keine Kategorie.'
              : '„${b.bezug}“ steht nicht in der Liste der ${_listenname(b)}. '
                  '${einer ? '1 Eintrag trägt' : '$n Einträge tragen'} sie noch.',
        ),
        Formularzeile(felder: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: auswahlpfeil,
            initialValue: _neu,
            decoration: const InputDecoration(labelText: 'Neue Kategorie'),
            items: [
              // „Umbuchung“ ist fest vergeben und nie eine neue Kategorie.
              for (final k in kategorien)
                if (k != b.bezug && k != kategorieUmbuchung)
                  DropdownMenuItem(value: k, child: Text(k, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (k) => _neu = k,
            validator: (k) => k == null ? 'Pflichtfeld' : null,
          ),
        ]),
        Dialogfusstext(
          '${einer ? 'Der Eintrag bekommt' : 'Alle Einträge bekommen'} die neue Kategorie.$budget',
        ),
      ],
    );
  }
}
