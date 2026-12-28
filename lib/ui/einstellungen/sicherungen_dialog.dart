import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../app/benachrichtigungsdienst.dart';
import '../../app/datenbankstart.dart';
import '../../app/datendateien.dart';
import '../../app/sicherung.dart';
import '../../app/sicherungslauf.dart';
import '../../app/system.dart';
import '../../app/version.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/konten/konten.dart' show bestandskontoName;
import '../../domain/sicherung/sicherungshinweis.dart';
import '../design/tokens.dart';
import '../widgets/hinweisband.dart';
import '../widgets/pfadfeld.dart';
import '../widgets/status_chip.dart';
import 'ordnerwahl.dart';

/// Was zurückgeholt wurde: der Stand aus [stand] und – wenn es eine gab – die
/// bisherige Datenbank, die dafür beiseitegelegt wurde.
typedef Wiederherstellung = ({Sicherung stand, Sicherung? vorher});

/// Die Dateien im Datenordner, aus denen sich ein Stand zurückholen lässt,
/// die neueste zuerst. Lädt neu, sobald der Sicherungslauf etwas an ihnen
/// geändert hat.
final sicherungslisteProvider = FutureProvider.autoDispose<List<Sicherung>>((ref) async {
  ref.watch(sicherungslaufProvider.select((stand) => stand.lauf));
  final dienst = ref.watch(sicherungsdienstProvider);
  final ort = await ref.watch(speicherortProvider.future);
  return dienst.liste(ort.ordner);
});

/// Öffnet den Dialog „Sicherungen“ und meldet danach, welcher Stand
/// zurückgeholt wurde. [ohneDatenbank] gilt für die Startbildschirme: Dort ist
/// keine Datenbank offen, und es geht nur ums Zurückholen.
Future<Wiederherstellung?> zeigeSicherungenDialog(
  BuildContext context, {
  bool ohneDatenbank = false,
}) async {
  final melder = ScaffoldMessenger.of(context);
  final ergebnis = await showDialog<Wiederherstellung>(
    context: context,
    builder: (_) => SicherungenDialog(ohneDatenbank: ohneDatenbank),
  );
  if (ergebnis == null) return null;
  final (:stand, :vorher) = ergebnis;
  melder.showSnackBar(SnackBar(
    duration: const Duration(seconds: 8),
    content: Text([
      'Stand vom ${_zeitpunkt(stand)} wiederhergestellt.',
      if (vorher != null)
        'Der Stand von eben steht unter „Sicherungen“ als „Vor Wiederherstellung“.',
    ].join(' ')),
  ));
  return ergebnis;
}

/// Zeitpunkt einer Sicherung – mit Uhrzeit, wenn ihr Name sie nennt.
String _zeitpunkt(Sicherung s) =>
    s.mitUhrzeit ? zeitpunktText(s.zeitpunkt) : datumText(s.zeitpunkt);

/// Art, abweichender Stand und Größe einer Sicherung, z. B. „Vor Update ·
/// Stand 14 · 220 KB“. Den Stand nennt sie nur, wenn er nicht der dieser
/// Version ist.
String sicherungsbeschreibung(Sicherung s) {
  final lesbar = s.eignung != Eignung.unlesbar;
  return [
    s.bezeichnung,
    if (lesbar && s.stand != AppDatenbank.schema) 'Stand ${s.stand}',
    dateigroesse(s.groesse),
    if (!lesbar) 'nicht lesbar',
  ].join(' · ');
}

/// Text des Info-Bands für eine ältere Sicherung mit dem Stand [stand];
/// null, wenn die Sicherung nicht älter ist. Eine Sicherung aus der Zeit vor
/// den Konten nennt das Konto, das die Umstellung anlegt, bei dem Namen, den
/// sie ihm gibt – nicht beim heutigen Namen dieses Kontos – und sagt, dass mit
/// den Konten auch die Zielkonten der Sparraten und die Konten an den
/// Vermögenspositionen verloren gehen. Eine Sicherung aus der Zeit vor den
/// erledigten Terminen sagt, dass Haken an Terminen, Wiederholungen, Notizen
/// eigener Termine und die Erinnerungen je Gruppe danach fehlen. Eine Sicherung
/// aus der Zeit vor den Steuererklärungen sagt, dass Abgaben, Fristen, Bescheide
/// und die Angaben je Steuerjahr fehlen, ebenso Vorauszahlungen, bewilligte
/// Leistungen, die Verknüpfungen der Belege und die Angabe zu Kindern, und
/// bittet, die Form der Erklärung zu prüfen. Eine Sicherung aus der Zeit vor
/// den Wohnungen sagt, dass weitere Wohnungen und Abrechnungen fehlen.
@visibleForTesting
String? umstellungsband(int stand, {int schema = AppDatenbank.schema}) {
  if (stand <= 0 || stand >= schema) return null;
  bool ohne(int erster) => stand < erster && schema >= erster;
  final termine = ohne(ersterStandMitErledigtenTerminen);
  final erklaerungen = ohne(ersterStandMitSteuererklaerungen) ? ' $_erklaerungenFehlen' : '';
  final wohnungen = ohne(ersterStandMitWohnungen) ? ' $_wohnungenFehlen' : '';
  if (stand < ersterStandMitKonten) {
    return '$_ohneKonten${termine ? ' $_termineFehlen' : ''}$erklaerungen$wohnungen';
  }
  if (termine) return '$_vorTerminen$erklaerungen$wohnungen';
  if (erklaerungen.isNotEmpty) return '$_vorErklaerungen$wohnungen';
  return wohnungen.isEmpty ? _allgemein : _vorWohnungen;
}

const _ohneKonten = 'Die Sicherung stammt aus einer Version vor 1.7.0 und kennt keine Konten. '
    'Nach dem Wiederherstellen stellt die App sie auf den heutigen Stand um: Alle Buchungen '
    'und Zahlungen stehen dann bei einem einzigen Konto „$bestandskontoName“. Deine '
    'Konten, Anfangsstände, Abgleiche, gemerkten Spalten und der Importverlauf sind '
    'nicht mehr da – schon Übernommenes erscheint beim nächsten Einlesen wieder als '
    '„bereits erfasst“. Zielkonten von Sparraten und Verknüpfungen von '
    'Vermögenspositionen fehlen danach.';

const _termineFehlen = 'Haken an Terminen, Wiederholungen und Notizen eigener Termine sind '
    'nicht mehr da, und die Erinnerungen gelten wieder für alle Gruppen gleich.';

const _vorTerminen = 'Die Sicherung stammt aus einer Version vor 1.8.0. Nach dem '
    'Wiederherstellen stellt die App sie auf den heutigen Stand um. $_termineFehlen';

const _erklaerungenFehlen = 'Eingetragene Abgaben, Fristen und Bescheide deiner '
    'Steuererklärungen, die je Steuerjahr festgehaltenen Angaben zu Haushalt und Personen '
    'und das Festhalten der § 35a-Beträge sind nicht mehr da. Auch Vorauszahlungen, '
    'bewilligte Leistungen, die Verknüpfung von Belegen mit Zahlungen und Buchungen und die '
    'Angabe, ob jemand Kinder hat oder hatte, fehlen dann. Prüfe danach im Modul Steuer, ob '
    'die Angabe zu gemeinsamer oder eigener Erklärung noch stimmt.';

/// Der Satz zum Haken steht nur hier: Noch ältere Sicherungen haben keine
/// Haken an Terminen.
const _vorErklaerungen = 'Die Sicherung stammt aus einer Version vor 1.9.0. Nach dem '
    'Wiederherstellen stellt die App sie auf den heutigen Stand um. $_erklaerungenFehlen Ein '
    'Haken am Termin „Steuererklärung“ aus der Zeit davor gilt weiter als abgegeben.';

const _wohnungenFehlen = 'Weitere Wohnungen und Abrechnungen, Beträge laut Abrechnung, der '
    'Stand deiner Prüfung und abgeschlossene Zähler sind nicht mehr da.';

const _vorWohnungen = 'Die Sicherung stammt aus einer Version vor 1.10.0. Nach dem '
    'Wiederherstellen stellt die App sie auf den heutigen Stand um. $_wohnungenFehlen';

/// Für den Fall, dass ein späterer Stand noch keinen eigenen Text hat.
const _allgemein = 'Die Sicherung stammt aus einer älteren Version der App. Nach dem '
    'Wiederherstellen stellt die App sie auf den heutigen Stand um.';

String _gross(String text) => text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

/// Figma: Dialog „Sicherungen“ – listet auf, was sich zurückholen lässt,
/// sichert von Hand, legt die Zahl der Sicherungen und einen zweiten Ordner
/// fest. Schließt mit der [Wiederherstellung], wenn ein Stand zurückgeholt
/// wurde.
class SicherungenDialog extends ConsumerStatefulWidget {
  const SicherungenDialog({super.key, this.ohneDatenbank = false});

  /// Keine Datenbank ist offen: Es gibt nur die Liste und „Aus Datei
  /// wiederherstellen …“ – kein Sichern, keine Einstellungen.
  final bool ohneDatenbank;

  /// So viele Sicherungen lassen sich im Auswahlfeld „Aufheben“ wählen.
  static const anzahlen = [7, 14, 30, 60];

  @override
  ConsumerState<SicherungenDialog> createState() => _SicherungenDialogState();
}

class _SicherungenDialogState extends ConsumerState<SicherungenDialog> {
  /// Was „Jetzt sichern“ ergeben hat; bis zur nächsten Aktion.
  String? _rueckmeldung;
  bool _rueckmeldungFehler = false;

  /// Warum der gewählte zweite Ordner nicht taugt.
  String? _ablehnung;

  void _vergiss() => setState(() {
        _rueckmeldung = null;
        _rueckmeldungFehler = false;
        _ablehnung = null;
      });

  Future<void> _jetzt() async {
    // Ein zweiter Klick vor dem nächsten Bild legte sonst eine zweite an.
    if (ref.read(sicherungslaufProvider).laeuft) return;
    _vergiss();
    final neu = await ref.read(sicherungslaufProvider.notifier).jetzt();
    if (!mounted) return;
    final stand = ref.read(sicherungslaufProvider);
    setState(() {
      if (neu != null) {
        final zweit = stand.zweit == Zweitkopie.kopiert || stand.zweit == Zweitkopie.schonDa;
        _rueckmeldung = 'Gesichert um ${uhrzeitVon(neu.zeitpunkt)}'
            '${zweit ? ' – auch im zweiten Ordner.' : '.'}';
        _rueckmeldungFehler = false;
      } else if (!stand.beschaedigt) {
        // Bei Schäden sagt es das Band.
        _rueckmeldung = stand.fehler ??
            'Die Datenbank liegt nicht in einer Datei – es gibt nichts zu sichern.';
        _rueckmeldungFehler = true;
      }
    });
  }

  Future<void> _ordnerWaehlen() async {
    _vergiss();
    final ordner = await ref.read(sicherungsordnerwahlProvider)();
    if (ordner == null || !mounted) return;
    final grund = await ref.read(sicherungslaufProvider.notifier).setzeZweitordner(ordner);
    if (mounted) setState(() => _ablehnung = grund);
  }

  Future<void> _nichtMehrVerwenden() async {
    _vergiss();
    await ref.read(sicherungslaufProvider.notifier).setzeZweitordner(null);
  }

  Future<void> _anzahl(int? anzahl) async {
    if (anzahl == null) return;
    _vergiss();
    await ref.read(sicherungslaufProvider.notifier).setzeAnzahl(anzahl);
  }

  /// Fragt nach und holt [s] zurück; gelingt es, schließt auch dieser Dialog.
  Future<void> _wiederherstellen(Sicherung s, {bool ausDatei = false}) async {
    _vergiss();
    final ergebnis = await showDialog<Wiederherstellung>(
      context: context,
      barrierDismissible: false,
      builder: (_) => WiederherstellenDialog(sicherung: s, ausDatei: ausDatei),
    );
    if (ergebnis != null && mounted) Navigator.of(context).pop(ergebnis);
  }

  Future<void> _ausDatei(String? startordner) async {
    _vergiss();
    final pfad = await ref.read(sicherungsdateiwahlProvider)(startordner);
    if (pfad == null || !mounted) return;
    final s = ref.read(sicherungsdienstProvider).beschreibe(pfad);
    if (s == null) {
      setState(() {
        _rueckmeldung = 'Die Datei $pfad ließ sich nicht lesen.';
        _rueckmeldungFehler = true;
      });
      return;
    }
    await _wiederherstellen(s, ausDatei: true);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.ohneDatenbank) {
      // Das Wiederherstellen wartet auf den Start der Datenbank. Auf einem
      // Startbildschirm hört ihm sonst niemand zu, und er ruhte.
      ref.listen(datenbankstartProvider, (_, _) {});
    }
    final stil = Theme.of(context).textTheme;
    final sekundaer = stil.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final klein = stil.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final lauf = ref.watch(sicherungslaufProvider);
    final liste = ref.watch(sicherungslisteProvider);
    final ordner = ref.watch(speicherortProvider).value?.ordner;
    final jetzt = ref.watch(uhrProvider)();
    final einstellungen = widget.ohneDatenbank ? null : ref.watch(einstellungenProvider).value;
    // Bei fest vorgegebenem Datenordner benutzt die App den zweiten Ordner
    // nicht. Gewählt bleibt er trotzdem, und hier steht, welcher es ist.
    final ausgesetzt = !widget.ohneDatenbank && ref.watch(speicherortdienstProvider).festVorgegeben;
    final zweit = widget.ohneDatenbank
        ? null
        : ausgesetzt
            ? zweitordnerstand(
                ordner: einstellungen?[Einstellung.sicherungZweitordner.schluessel] ?? '',
                zuletzt: einstellungen?[Einstellung.sicherungZweitordnerZuletzt.schluessel] ?? '',
                stichtag: ref.watch(stichtagProvider),
              )
            : ref.watch(zweitordnerstandProvider);
    final anzahl = int.tryParse(einstellungen?[Einstellung.sicherungenAnzahl.schluessel] ?? '') ??
        int.parse(Einstellung.sicherungenAnzahl.vorgabe!);
    final laeuft = lauf.laeuft;
    // Was beim letzten Lauf schiefging – auch beim täglichen, der selbst
    // nichts meldet –, steht da, bis eine Aktion etwas Neues sagt.
    final fehler = _rueckmeldung == null ? lauf.fehler : null;
    final rot = _rueckmeldungFehler || fehler != null;
    const abstand = SizedBox(height: Mass.abstand20);

    final dateien = liste.value ?? const <Sicherung>[];
    final groesse = dateien.fold<int>(0, (summe, s) => summe + s.groesse);
    final zusammen = dateien.isEmpty
        ? ''
        : '${dateien.length == 1 ? '1 Kopie' : '${dateien.length} Kopien'}, zusammen '
            '${dateigroesse(groesse)} – die neuesten zuerst';

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 608),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Mass.abstand24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Sicherungen',
                style: stil.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
              ),
              const SizedBox(height: Mass.abstand24),
              Text(
                widget.ohneDatenbank
                    ? 'Diese Stände liegen im Datenordner. Hol einen davon zurück – die jetzige '
                        'Datei legt die App vorher beiseite.'
                    : 'Die App sichert deine Daten täglich beim ersten Start und hebt die '
                        'letzten $anzahl Sicherungen auf. Beim ersten Start im neuen Jahr legt sie '
                        'zusätzlich den Stand zum Jahresende ab. Hier sicherst du von Hand, legst '
                        'einen zweiten Ordner fest und holst einen früheren Stand zurück.',
                style: sekundaer,
              ),
              abstand,
              _Liste(
                liste: liste,
                jetzt: jetzt,
                gesperrt: laeuft,
                onWiederherstellen: _wiederherstellen,
              ),
              const SizedBox(height: Mass.abstand12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _rueckmeldung ?? fehler ?? zusammen,
                      style: rot ? klein?.copyWith(color: AppFarben.statusKritisch) : klein,
                    ),
                  ),
                  const SizedBox(width: Mass.abstand12),
                  TextButton(
                    onPressed:
                        ordner == null ? null : () => ref.read(ordnerOeffnenProvider)(ordner),
                    child: const Text('Ordner öffnen'),
                  ),
                ],
              ),
              if (!widget.ohneDatenbank) ...[
                abstand,
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        key: ValueKey(anzahl),
                        isExpanded: true,
                        icon: const Icon(Icons.keyboard_arrow_down, size: 20),
                        initialValue: anzahl,
                        decoration: const InputDecoration(labelText: 'Aufheben'),
                        items: [
                          for (final n in {...SicherungenDialog.anzahlen, anzahl}.toList()..sort())
                            DropdownMenuItem(
                              value: n,
                              child: Text(n == 1 ? '1 Sicherung' : '$n Sicherungen'),
                            ),
                        ],
                        onChanged: laeuft || einstellungen == null ? null : _anzahl,
                      ),
                    ),
                    const SizedBox(width: Mass.abstand16),
                    Expanded(
                      child: Text(
                        'Ältere löscht die App. Jahresarchive und Stände zum Jahresende bleiben '
                        'liegen, von den Kopien vor Updates die letzten drei.',
                        style: klein,
                      ),
                    ),
                  ],
                ),
                abstand,
                ..._zweiterOrdner(zweit, lauf, jetzt, klein, ausgesetzt: ausgesetzt),
              ],
              const SizedBox(height: Mass.abstand24),
              Row(
                children: [
                  // Der ganze freie Platz gehört diesem Knopf – mit einem
                  // Spacer daneben bräche er schon bei halber Breite um.
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed: laeuft ? null : () => _ausDatei(zweit?.ordner ?? ordner),
                        child: const Text('Aus Datei wiederherstellen …'),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Schließen'),
                  ),
                  if (!widget.ohneDatenbank) ...[
                    const SizedBox(width: Mass.abstand8),
                    FilledButton(
                      onPressed: laeuft ? null : _jetzt,
                      child: Text(laeuft ? 'Sicherung läuft …' : 'Jetzt sichern'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Der Abschnitt zum zweiten Ordner: wo er liegt, wie aktuell die Kopie dort
  /// ist und was nicht stimmt. Mit [ausgesetzt] benutzt die App ihn nicht –
  /// wie aktuell er ist, sagt dann nichts.
  List<Widget> _zweiterOrdner(
    Zweitordnerstand? zweit,
    Sicherungsstand lauf,
    DateTime jetzt,
    TextStyle? klein, {
    required bool ausgesetzt,
  }) {
    final zuletzt = zweit?.zuletzt;
    final wann = switch ((zweit, zuletzt)) {
      (null, _) => null,
      _ when ausgesetzt => null,
      (_, null) => 'noch nie',
      (_, final zuletzt?) => switch (zeitpunktNah(zuletzt, jetzt)) {
          final nah when nah.startsWith('heute') || nah.startsWith('gestern') => nah,
          _ => 'am ${datumText(zuletzt)}',
        },
    };
    final tage = zweit?.tage;
    // Höchstens ein Band – das dringendste.
    final Hinweisband? band = switch (zweit) {
      _ when lauf.beschaedigt => const Hinweisband(
          typ: StatusTyp.kritisch,
          text: 'Die Prüfung der Datenbank hat Schäden gefunden. Es wurde keine neue Sicherung '
              'angelegt, die vorhandenen bleiben erhalten. Stelle am besten den letzten Stand '
              'von vor dem Schaden wieder her.',
        ),
      null => null,
      _ when ausgesetzt => const Hinweisband(
          typ: StatusTyp.neutral,
          text: 'Der Datenordner ist fest vorgegeben. Der zweite Ordner wird dabei nicht '
              'benutzt.',
        ),
      _ when lauf.zweit == Zweitkopie.nichtErreichbar => const Hinweisband(
          typ: StatusTyp.warnung,
          text: 'Der zweite Ordner ist gerade nicht erreichbar. Die Sicherung liegt im '
              'Datenordner.',
        ),
      _ when lauf.zweit == Zweitkopie.gescheitert => const Hinweisband(
          typ: StatusTyp.warnung,
          text: 'Die Kopie in den zweiten Ordner ist gescheitert. Die Sicherung liegt im '
              'Datenordner.',
        ),
      _ when lauf.zweit == Zweitkopie.gleicherOrdner => const Hinweisband(
          typ: StatusTyp.warnung,
          text: 'Der zweite Ordner ist derselbe wie der Datenordner. Wähle einen anderen.',
        ),
      _ when tage == null => const Hinweisband(
          typ: StatusTyp.warnung,
          text: 'Im zweiten Ordner liegt noch keine Sicherung.',
        ),
      _ when tage > zweitordnerWarnfristTage => Hinweisband(
          typ: StatusTyp.warnung,
          text: 'Die letzte Sicherung im zweiten Ordner ist $tage Tage alt. Ist das Laufwerk '
              'angeschlossen? „Jetzt sichern“ holt die Kopie nach.',
        ),
      _ => null,
    };
    final ablehnung = _ablehnung;
    const abstand = SizedBox(height: Mass.abstand20);
    return [
      Pfadfeld(
        bezeichnung: wann == null ? 'Zweiter Ordner' : 'Zweiter Ordner · zuletzt gesichert $wann',
        ordner: zweit?.ordner ?? 'Noch keiner gewählt',
      ),
      if (zweit == null) ...[
        abstand,
        Text(
          'Am besten ein anderes Laufwerk, ein USB-Stick oder ein Cloud-Ordner – so übersteht '
          'die Sicherung auch einen Schaden am Rechner.',
          style: klein,
        ),
      ],
      if (band != null) ...[abstand, band],
      abstand,
      Row(
        children: [
          OutlinedButton(
            onPressed: lauf.laeuft ? null : _ordnerWaehlen,
            child: const Text('Ordner wählen …'),
          ),
          if (zweit != null) ...[
            const SizedBox(width: Mass.abstand8),
            TextButton(
              onPressed: lauf.laeuft ? null : _nichtMehrVerwenden,
              child: const Text('Nicht mehr verwenden'),
            ),
          ],
        ],
      ),
      if (ablehnung != null) ...[
        const SizedBox(height: Mass.abstand12),
        Text(ablehnung, style: klein?.copyWith(color: AppFarben.statusKritisch)),
      ],
    ];
  }
}

/// Die Liste der Sicherungen in einer umrandeten Karte; ab etwa fünf Zeilen
/// rollt sie in sich.
class _Liste extends StatelessWidget {
  const _Liste({
    required this.liste,
    required this.jetzt,
    required this.gesperrt,
    required this.onWiederherstellen,
  });

  final AsyncValue<List<Sicherung>> liste;
  final DateTime jetzt;
  final bool gesperrt;
  final void Function(Sicherung s) onWiederherstellen;

  static const _zeilenhoehe = 56.0;

  @override
  Widget build(BuildContext context) {
    final stil = Theme.of(context).textTheme;
    final sekundaer = stil.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final dateien = liste.value;
    final Widget inhalt;
    if (dateien == null) {
      inhalt = Padding(
        padding: const EdgeInsets.all(Mass.abstand16),
        child: liste.hasError
            ? Text('Die Sicherungen ließen sich nicht auflisten: ${liste.error}', style: sekundaer)
            : const Center(
                heightFactor: 1,
                child: SizedBox.square(dimension: 24, child: CircularProgressIndicator()),
              ),
      );
    } else if (dateien.isEmpty) {
      inhalt = Padding(
        padding: const EdgeInsets.all(Mass.abstand16),
        child: Text('Noch keine Sicherung vorhanden.', style: sekundaer),
      );
    } else {
      inhalt = ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: _zeilenhoehe * 5),
        child: SingleChildScrollView(
          child: Column(
            children: [
              for (final (i, s) in dateien.indexed)
                Container(
                  height: _zeilenhoehe,
                  padding: const EdgeInsets.only(left: Mass.abstand16, right: Mass.abstand4),
                  decoration: BoxDecoration(
                    border: i == dateien.length - 1
                        ? null
                        : const Border(bottom: BorderSide(color: AppFarben.rahmenStandard)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _gross(zeitpunktNah(s.zeitpunkt, jetzt, mitUhrzeit: s.mitUhrzeit)),
                              style: stil.labelLarge?.copyWith(color: AppFarben.textPrimaer),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              sicherungsbeschreibung(s),
                              overflow: TextOverflow.ellipsis,
                              style: stil.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: gesperrt || s.eignung == Eignung.unlesbar
                            ? null
                            : () => onWiederherstellen(s),
                        child: const Text('Wiederherstellen …'),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: AppFarben.rahmenStandard),
        borderRadius: BorderRadius.circular(Mass.radiusKarte),
      ),
      child: ClipRRect(borderRadius: BorderRadius.circular(Mass.radiusKarte), child: inhalt),
    );
  }
}

/// Figma: Rückfrage „Sicherung wiederherstellen?“. Sie holt [sicherung]
/// zurück und schließt dann mit der [Wiederherstellung]; scheitert es, bleibt
/// sie mit der Meldung stehen. Solange es läuft, lässt sie sich nicht
/// schließen – zwischen dem Schließen der Datenbank und dem Tausch darf
/// niemand weiterarbeiten.
class WiederherstellenDialog extends ConsumerStatefulWidget {
  const WiederherstellenDialog({super.key, required this.sicherung, this.ausDatei = false});

  final Sicherung sicherung;

  /// Von Hand gewählte Datei: Dann steht ihr Pfad da statt des Zeitpunkts.
  final bool ausDatei;

  @override
  ConsumerState<WiederherstellenDialog> createState() => _WiederherstellenDialogState();
}

class _WiederherstellenDialogState extends ConsumerState<WiederherstellenDialog> {
  bool _laeuft = false;
  String? _fehler;

  Future<void> _wiederherstellen() async {
    if (_laeuft) return;
    setState(() {
      _laeuft = true;
      _fehler = null;
    });
    final s = widget.sicherung;
    try {
      final vorher = await ref.read(sicherungslaufProvider.notifier).stelleWiederHer(s);
      if (mounted) Navigator.of(context).pop<Wiederherstellung>((stand: s, vorher: vorher));
    } on Sicherungsfehler catch (fehler) {
      if (!mounted) return;
      setState(() {
        _laeuft = false;
        _fehler = fehler.meldung;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final stil = Theme.of(context).textTheme;
    final s = widget.sicherung;
    final eignung = s.eignung;
    final moeglich = eignung == Eignung.passend || eignung == Eignung.aelter;
    final seit = switch (s.art) {
      Dateiart.jahresarchiv => 'seit dem Abschluss des Jahres ${s.jahr}',
      // Der Stand ist der vom ersten Start im neuen Jahr.
      Dateiart.jahresende => 'seit dem Jahresende ${s.zeitpunkt.year}',
      _ => 'seit dem ${datumText(s.zeitpunkt)}',
    };
    final baender = <Widget>[
      if (eignung == Eignung.zuNeu)
        const Hinweisband(
          typ: StatusTyp.kritisch,
          text: 'Die Sicherung stammt aus einer neueren Version der App und lässt sich mit '
              'Version $appVersion nicht wiederherstellen. Aktualisiere zuerst die App.',
        ),
      if (eignung == Eignung.unlesbar)
        const Hinweisband(
          typ: StatusTyp.kritisch,
          text: 'Die Datei lässt sich nicht als Datenbank der App lesen.',
        ),
      if (moeglich)
        Hinweisband(
          typ: StatusTyp.warnung,
          text: 'Alles, was du $seit eingetragen hast, steht danach nicht mehr in der App.',
        ),
      // Bei einer älteren Sicherung ist der Stand nie leer und liegt unter dem
      // heutigen, also gibt es immer einen Text.
      if (eignung == Eignung.aelter)
        Hinweisband(typ: StatusTyp.info, text: umstellungsband(s.stand!)!),
      if (_fehler != null) Hinweisband(typ: StatusTyp.kritisch, text: _fehler!),
    ];
    return PopScope(
      canPop: !_laeuft,
      child: Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Mass.abstand24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Sicherung wiederherstellen?',
                  style: stil.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
                ),
                const SizedBox(height: Mass.abstand24),
                Text(
                  'Die App ersetzt die jetzigen Daten durch diesen Stand. Den jetzigen Stand '
                  'legt sie vorher beiseite – du findest ihn danach in der Liste als „Vor '
                  'Wiederherstellung“.',
                  style: stil.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                ),
                const SizedBox(height: Mass.abstand20),
                Pfadfeld(
                  bezeichnung: widget.ausDatei
                      ? 'Datei · ${sicherungsbeschreibung(s)}'
                      : sicherungsbeschreibung(s),
                  ordner: widget.ausDatei ? s.pfad : _zeitpunkt(s),
                ),
                for (final band in baender) ...[const SizedBox(height: Mass.abstand20), band],
                const SizedBox(height: Mass.abstand24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: _laeuft ? null : () => Navigator.of(context).pop(),
                      child: const Text('Abbrechen'),
                    ),
                    const SizedBox(width: Mass.abstand8),
                    FilledButton(
                      onPressed: _laeuft || !moeglich ? null : _wiederherstellen,
                      child: Text(_laeuft ? 'Wird wiederhergestellt …' : 'Wiederherstellen'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
