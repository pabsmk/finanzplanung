import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../app/datenbankstart.dart';
import '../../app/sicherungslauf.dart';
import '../../core/excel/datum.dart' show plusTage;
import '../../core/format.dart';
import '../../data/datenpruefung_repository.dart';
import '../../data/db/datenbank.dart';
import '../../data/kredite_repository.dart';
import '../../data/posten_repository.dart';
import '../../data/vertraege_repository.dart';
import '../../data/zahlungsziel.dart';
import '../../domain/datenpruefung/datenpruefung.dart';
import '../design/tokens.dart';
import '../haushaltsbuch/importbuchung_dialog.dart' show zuordnungText;
import '../kredite/kredite_anbieter.dart';
import '../posten/posten_anbieter.dart';
import '../vertraege/vertraege_anbieter.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import '../zaehler/zaehler_hilfen.dart' show Dialogfusstext, auswahlpfeil;
import '../zahlungen/zahlungen_anbieter.dart' show festgehaltenProvider;
import '../zahlungen/zahlungshinweise.dart' show festhaltetext;
import 'datenpruefung_anbieter.dart';
import 'einstellung_dialoge.dart' show anzahlText, aufzaehlung;
import 'einstellungen_anbieter.dart';

const _einleitung = 'Die App sucht nach Einträgen, die ins Leere zeigen: Zahlungen ohne Vertrag '
    'oder Kredit, Einträge mit einer Kategorie, die es nicht mehr gibt, und Zeilen ohne ihren '
    'Haupteintrag.';

const _einleitungNachUpdate = 'Nach dem Update hat die App deine Daten geprüft und dabei etwas '
    'gefunden, das ins Leere zeigt.';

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

/// Die Sicherung vor einer Abhilfe, die sich nicht rückgängig machen lässt,
/// ließ sich nicht anlegen.
class _SicherungFehlt implements Exception {
  const _SicherungFehlt(this.was);

  /// „zusammengeführt“ oder „umgestellt“.
  final String was;

  @override
  String toString() => 'Die Sicherung ließ sich nicht anlegen – es wurde nichts $was.';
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

  /// Eine Abhilfe läuft; so lange lässt sich keine zweite anstoßen.
  bool _beschaeftigt = false;

  /// Ein Knopf ist gedrückt und seine Abhilfe – samt Unterdialog oder
  /// Rückfrage – noch nicht zu Ende.
  bool _angestossen = false;

  @override
  void initState() {
    super.initState();
    if (_befunde == null) _pruefen();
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
    try {
      befunde = await ref.read(datenpruefungRepositoryProvider).pruefe();
    } catch (fehler) {
      // Die Prüfung ist nicht gelaufen. Das sagt nichts über die Daten – aber
      // der Dialog soll es sagen, statt für immer „wird geprüft“ zu zeigen.
      nichtLesbar = fehler is DatenNichtLesbar ? fehler.meldung : '$fehler';
    }
    if (!mounted) return;
    setState(() {
      _befunde = befunde;
      _nichtLesbar = nichtLesbar;
      _beschaeftigt = false;
    });
  }

  void _erneutPruefen() {
    // Läuft schon eine Prüfung, braucht es keine zweite daneben.
    if (_befunde == null) return;
    setState(() {
      _befunde = null;
      _abhilfeFehler = null;
    });
    _pruefen();
  }

  /// Führt eine Abhilfe aus, meldet ihr Ergebnis und prüft neu. Die Liste
  /// bleibt währenddessen stehen – sonst spränge der Dialog zwischen Ladekreis
  /// und Liste. Ein Erfolg erscheint als SnackBar, ein Fehlschlag im Dialog:
  /// Die SnackBar läge unter dem abgedunkelten Hintergrund.
  Future<void> _abhelfen(Future<String> Function() abhilfe) async {
    final melder = ScaffoldMessenger.of(context);
    setState(() => _beschaeftigt = true);
    String? fehlschlag;
    try {
      final meldung = await abhilfe();
      melder
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(meldung)));
    } on ZahlungszielFehlt catch (fehler) {
      // Der Vertrag oder Kredit ist verschwunden, seit er zur Wahl stand.
      fehlschlag = '$fehler Es wurde nichts zugeordnet.';
    } catch (fehler) {
      fehlschlag = '$fehler';
    }
    if (!mounted) {
      // Ist der Dialog inzwischen zu, bleibt nur die SnackBar.
      if (fehlschlag != null) {
        melder
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('Das hat nicht geklappt: $fehlschlag')));
      }
      return;
    }
    setState(() => _abhilfeFehler = fehlschlag);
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

  Future<void> _zahlungenLoeschen(Befund b) async {
    final n = b.zeilen.length;
    final worauf = b.art == Befundart.zahlungsartUnbekannt
        ? 'mit der Zahlungsart „${b.bezug}“'
        : 'auf „${b.bezug}“';
    final was = n == 1
        ? '1 Zahlung $worauf über ${euro(_summe(b))} wird'
        : '$n Zahlungen $worauf über zusammen ${euro(_summe(b))} werden';
    final bestaetigt = await loeschenBestaetigen(
      context,
      n == 1 ? 'Zahlung löschen?' : 'Zahlungen löschen?',
      '$was gelöscht. Das lässt sich nicht rückgängig machen.',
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
      text: '$was\n\nVorher legt die App eine Sicherung an.',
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

  Future<void> _stichwortzuordnungVerwerfen(Befund b) => _abhelfen(() async {
        final n =
            await ref.read(datenpruefungRepositoryProvider).stichwortzuordnungVerwerfen(_ids(b));
        return switch (n) {
          0 => 'Nichts verworfen – der Vertrag oder Kredit ist wieder da.',
          1 => 'Zuordnung am Stichwort verworfen.',
          _ => 'Zuordnung bei $n Stichwörtern verworfen.',
        };
      });

  /// Die Textknöpfe eines Befunds – was die Prüfung als Abhilfe nennt, in der
  /// Reihenfolge anlegen, zuordnen, löschen.
  List<Widget> _knoepfe(Befund b) {
    Widget knopf(String text, Future<void> Function() aktion, {bool rot = false}) => TextButton(
          style: rot ? TextButton.styleFrom(foregroundColor: AppFarben.statusKritisch) : null,
          onPressed: _beschaeftigt ? null : () => _einmal(aktion),
          child: Text(text),
        );
    bool mit(Abhilfe abhilfe) => b.abhilfen.contains(abhilfe);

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
    };
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final befunde = _befunde;
    final nichtLesbar = _nichtLesbar;
    final abhilfeFehler = _abhilfeFehler;
    // Die Rückfrage „Als Erstattung führen?“ liest die archivierten Jahre; so
    // stehen sie bereit, wenn der Nutzer den Knopf drückt.
    ref.watch(festgehaltenProvider);
    // Einnahmen unter Ausgaben-Kategorien und früher geteilte Einträge sind
    // keine Auffälligkeit, nur ein Angebot: Sie stehen in eigenen Abschnitten
    // unter den übrigen Befunden.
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
        if (b.art != Befundart.postenGeteilt && b.art != Befundart.einnahmeUnterAusgaben) b,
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
                          if (erstattung.isNotEmpty) ...[
                            if (andere.isNotEmpty) const SizedBox(height: Mass.abstand20),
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
                            if (andere.isNotEmpty || erstattung.isNotEmpty)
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
