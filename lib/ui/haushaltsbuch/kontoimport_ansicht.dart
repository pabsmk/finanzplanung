import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart' show StichwortZeile;
import '../../data/kontoimport_repository.dart' show ImportzeileFehlt;
import '../../data/kredite_repository.dart';
import '../../data/vertraege_repository.dart';
import '../../data/zahlungsziel.dart';
import '../../domain/kontoimport/kontoauszug.dart';
import '../../domain/kontoimport/kontoimport.dart';
import '../design/tokens.dart';
import '../widgets/datentabelle.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/modulkopf.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import '../widgets/tabellenkopf.dart';
import 'dateiwahl.dart';
import 'importbuchung_dialog.dart';
import 'importregel.dart';
import 'kontoauszug_dialog.dart';
import 'kontoimport_anbieter.dart';
import 'stichwort_dialog.dart';

String _anzahl(int n, String einzahl, String mehrzahl) => n == 1 ? '1 $einzahl' : '$n $mehrzahl';

String _buchungen(int n) => _anzahl(n, 'Buchung', 'Buchungen');

/// Der Status einer eingelesenen Buchung, wie ihn der Status-Chip zeigt.
(StatusTyp, String) importstatus(ImportierteBuchung b) {
  if (b.zuordnungFehlt) return (StatusTyp.warnung, 'Zuordnung fehlt');
  return switch (b.regel.status) {
    Importstatus.bereitsErfasst => (StatusTyp.neutral, 'bereits erfasst'),
    Importstatus.kategorieFehlt => (StatusTyp.warnung, 'Kategorie fehlt'),
    Importstatus.neuHaushaltsbuch || Importstatus.neuZahlungen => (StatusTyp.info, 'neu'),
  };
}

/// Wohin eine Zahlung gebucht wird – die zweite Zeile der Spalte „Ziel“.
String _zuordnungKurz(Zahlungszuordnung z) => switch (z.zahlungsart) {
      zahlungsartVertrag => 'Vertrag „${z.name}“',
      zahlungsartSondertilgung => 'Sondertilgung „${z.name}“',
      _ => 'Kredit „${z.name}“',
    };

/// Der Satz über der Importliste.
(StatusTyp, String) _hinweis(Kontoimportuebersicht u) {
  final ohneKategorie = [
    for (final z in u.zeilen)
      if (z.regel.status == Importstatus.kategorieFehlt) z,
  ];
  if (ohneKategorie.length == 1) {
    final text = ohneKategorie.single.pruefung.umsatz.text;
    return (
      StatusTyp.warnung,
      'Eine Buchung hat noch keine Kategorie${text.isEmpty ? '' : ': $text'}.',
    );
  }
  if (ohneKategorie.isNotEmpty) {
    return (StatusTyp.warnung, '${ohneKategorie.length} Buchungen haben noch keine Kategorie.');
  }
  final ohneZuordnung = [
    for (final z in u.zeilen)
      if (z.zuordnungFehlt) z,
  ];
  if (ohneZuordnung.length == 1) {
    final text = ohneZuordnung.single.pruefung.umsatz.text;
    return (
      StatusTyp.warnung,
      'Bei einer Zahlung fehlt noch der Vertrag oder Kredit${text.isEmpty ? '' : ': $text'}.',
    );
  }
  if (ohneZuordnung.isNotEmpty) {
    return (
      StatusTyp.warnung,
      'Bei ${ohneZuordnung.length} Zahlungen fehlt noch der Vertrag oder Kredit.',
    );
  }
  if (u.neu > 0) {
    return (
      StatusTyp.positiv,
      'Alle neuen Buchungen sind zugeordnet und können übernommen werden.',
    );
  }
  return (
    StatusTyp.neutral,
    'Alle eingelesenen Buchungen sind bereits erfasst – es gibt nichts zu übernehmen.',
  );
}

/// Kontoimport im Haushaltsbuch (Figma: „Haushaltsbuch · Kontoimport“): CSV
/// der Bank einlesen, per Stichwort zuordnen und ins Haushaltsbuch oder zu
/// den Zahlungen übernehmen.
class KontoimportAnsicht extends ConsumerStatefulWidget {
  const KontoimportAnsicht({super.key, required this.onZurueck});

  /// Zurück zur Liste der Buchungen.
  final VoidCallback onZurueck;

  @override
  ConsumerState<KontoimportAnsicht> createState() => _KontoimportAnsichtState();
}

class _KontoimportAnsichtState extends ConsumerState<KontoimportAnsicht> {
  bool _beschaeftigt = false;

  void _melde(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _fehler(String titel, String text) => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(titel),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Schließen'),
            ),
          ],
        ),
      );

  /// Lässt eine CSV-Datei wählen und zeigt, was darin erkannt wurde.
  Future<void> _dateiWaehlen(Kontoimportuebersicht u) async {
    final Datei? datei;
    try {
      datei = await ref.read(dateiwahlProvider)();
    } on Exception catch (fehler) {
      if (mounted) await _fehler('Datei nicht lesbar', 'Die Datei ließ sich nicht öffnen: $fehler');
      return;
    }
    if (datei == null || !mounted) return;

    final Kontoauszug auszug;
    try {
      auszug = Kontoauszug.lesen(textAusBytes(datei.bytes));
    } on FormatException catch (fehler) {
      await _fehler('Kein Kontoauszug erkannt', '„${datei.name}“: ${fehler.message}');
      return;
    }
    if (!mounted) return;
    final dateiname = datei.name;
    final eingelesen = await showDialog<int>(
      context: context,
      builder: (_) => KontoauszugDialog(
        dateiname: dateiname,
        auszug: auszug,
        vorhanden: [for (final z in u.zeilen) z.pruefung.umsatz],
      ),
    );
    if (eingelesen != null && mounted) {
      _melde('${_anzahl(eingelesen, 'Umsatz', 'Umsätze')} eingelesen.');
    }
  }

  /// Schreibt alles, was zugeordnet ist, ins Haushaltsbuch und zu den Zahlungen.
  Future<void> _uebernehmen(Kontoimportuebersicht u) async {
    // Ein zweiter Klick kann den Button treffen, bevor er sich sperrt – und
    // meldete sonst, die eben übernommenen Zeilen fehlten.
    if (_beschaeftigt) return;
    final zeilen = u.uebernehmbar;
    final zahlungen = zeilen.where((z) => z.regel.status == Importstatus.neuZahlungen).length;
    final buchungen = zeilen.length - zahlungen;
    setState(() => _beschaeftigt = true);
    String? fehler;
    try {
      await ref
          .read(kontoimportRepositoryProvider)
          .uebernehmen([for (final z in zeilen) z.uebernahme]);
    } on ZahlungszielFehlt catch (ohneZiel) {
      // Der Vertrag oder Kredit ist verschwunden, seit die Liste ihn zugeordnet hat.
      fehler = '$ohneZiel Es wurde nichts übernommen. Ordne die Buchung neu zu.';
    } on ImportzeileFehlt {
      // Eine Zeile ist schon übernommen oder entfernt; die Liste zeigt gleich
      // wieder, was noch offen ist.
      fehler = 'Eine der Buchungen steht nicht mehr in der Importliste. Es wurde nichts '
          'übernommen – sieh dir die Liste noch einmal an.';
    } finally {
      if (mounted) setState(() => _beschaeftigt = false);
    }
    if (!mounted) return;
    if (fehler != null) {
      await _fehler('Übernahme nicht möglich', fehler);
      return;
    }
    _melde('${[
      if (buchungen > 0) '${_buchungen(buchungen)} ins Haushaltsbuch übernommen',
      if (zahlungen > 0) '${_anzahl(zahlungen, 'Zahlung', 'Zahlungen')} gebucht',
    ].join(' und ')}.');
  }

  Future<void> _listeLeeren(int anzahl) async {
    final was = anzahl == 1
        ? 'Die eingelesene Buchung wird'
        : 'Alle $anzahl eingelesenen Buchungen werden';
    final bestaetigt = await rueckfrage(
      context,
      titel: 'Importliste leeren?',
      text: '$was aus der Importliste entfernt. Haushaltsbuch und Zahlungen bleiben unverändert.',
      bestaetigen: 'Leeren',
      kritisch: true,
    );
    if (!bestaetigt) return;
    await ref.read(kontoimportRepositoryProvider).listeLeeren();
  }

  void _oeffne(Widget dialog) => showDialog<void>(context: context, builder: (_) => dialog);

  /// Öffnet den Dialog einer eingelesenen Buchung. Er schließt nur dann mit
  /// einem Ergebnis, wenn dort „Trotzdem übernehmen“ gebucht hat.
  Future<void> _oeffneBuchung(ImportierteBuchung b, Kontoimportuebersicht u) async {
    final ergebnis = await showDialog<Importdialogergebnis>(
      context: context,
      builder: (_) => ImportbuchungDialog(
        buchung: b,
        ziele: u.ziele,
        einnahmen: u.einnahmen,
        ausgaben: u.ausgaben,
      ),
    );
    if (ergebnis == null || !mounted) return;
    final gebucht = ergebnis.ziel == Importziel.zahlungen
        ? '1 Zahlung gebucht'
        : '1 Buchung ins Haushaltsbuch übernommen';
    final stichwort = ergebnis.stichwortFehlt;
    _melde(
      stichwort == null
          ? '$gebucht.'
          : '$gebucht – das Stichwort „$stichwort“ konnte nicht angelegt werden.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final uebersicht = ref.watch(kontoimportProvider);
    if (uebersicht.hasError) {
      return Center(
        child: Text('Der Kontoimport konnte nicht berechnet werden: ${uebersicht.error}'),
      );
    }
    if (!uebersicht.hasValue) return const Center(child: CircularProgressIndicator());

    final u = uebersicht.requireValue;
    final uebernehmbar = u.uebernehmbar.length;
    final (hinweisTyp, hinweisText) = _hinweis(u);
    const abstand = SizedBox(height: Mass.abstand24);

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.only(right: Mass.abstand12),
                minimumSize: const Size(0, 36),
              ),
              onPressed: widget.onZurueck,
              icon: const Icon(Icons.chevron_left, size: 20),
              label: const Text('Haushaltsbuch'),
            ),
          ),
          const SizedBox(height: Mass.abstand8),
          Modulkopf(
            titel: 'Kontoimport',
            untertitel: 'CSV der Bank einlesen, per Stichwort zuordnen und ins Haushaltsbuch oder '
                'zu den Zahlungen übernehmen.',
            aktionen: [
              FilledButton.icon(
                onPressed: () => _dateiWaehlen(u),
                icon: const Icon(Icons.file_upload_outlined, size: 20),
                label: const Text('CSV-Datei wählen'),
              ),
            ],
          ),
          abstand,
          Row(
            children: [
              for (final (i, (bezeichnung, wert, zusatz)) in [
                (
                  'Neue Buchungen',
                  '${u.neu}',
                  u.neu == 0
                      ? 'nichts zu übernehmen'
                      : '${u.insHaushaltsbuch} ins Haushaltsbuch · ${u.zuZahlungen} zu den '
                          'Zahlungen',
                ),
                (
                  'Ohne Kategorie',
                  '${u.ohneKategorie}',
                  u.zeilen.isEmpty
                      ? 'noch nichts eingelesen'
                      : u.ohneKategorie == 0
                          ? 'alle Buchungen sind zugeordnet'
                          : 'Zeile anklicken und Kategorie wählen',
                ),
                (
                  'Bereits erfasst',
                  '${u.bereitsErfasst}',
                  'gleicher Tag und gleicher Betrag',
                ),
              ].indexed) ...[
                if (i > 0) const SizedBox(width: Mass.abstand16),
                Expanded(child: KpiKarte(bezeichnung: bezeichnung, wert: wert, zusatz: zusatz)),
              ],
            ],
          ),
          abstand,
          if (u.zeilen.isEmpty)
            Align(
              alignment: Alignment.topCenter,
              child: Leerzustand(
                icon: Icons.file_upload_outlined,
                aktionIcon: Icons.file_upload_outlined,
                titel: 'Noch nichts eingelesen',
                erklaerung: 'Lade im Online-Banking die Umsätze als CSV-Datei herunter und wähle '
                    'sie hier aus. Die Datei wird nur auf diesem Rechner gelesen.',
                aktion: 'CSV-Datei wählen',
                onAktion: () => _dateiWaehlen(u),
              ),
            )
          else ...[
            // Auf schmaler Seite fehlt dem Satz neben dem Zusatz der Platz.
            LayoutBuilder(
              builder: (context, grenzen) => Hinweisband(
                typ: hinweisTyp,
                text: hinweisText,
                zusatz: grenzen.maxWidth < Hinweisband.knopfDaneben
                    ? null
                    : uebernehmbar == 0
                        ? 'nichts zu übernehmen'
                        : uebernehmbar == 1
                            ? '1 Buchung kann übernommen werden'
                            : '$uebernehmbar Buchungen können übernommen werden',
              ),
            ),
            abstand,
            _Importliste(
              uebersicht: u,
              onTap: (b) => _oeffneBuchung(b, u),
              aktion: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    onPressed: _beschaeftigt ? null : () => _listeLeeren(u.zeilen.length),
                    child: const Text('Liste leeren'),
                  ),
                  const SizedBox(width: Mass.abstand8),
                  FilledButton(
                    onPressed: _beschaeftigt || uebernehmbar == 0 ? null : () => _uebernehmen(u),
                    child: Text(uebernehmbar == 0 ? 'Übernehmen' : '$uebernehmbar übernehmen'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Mass.abstand16),
            Text(
              'Die Datei wird nur auf diesem Rechner gelesen. Als „bereits erfasst“ gilt eine '
              'Buchung, wenn im Haushaltsbuch oder bei den Zahlungen schon ein Eintrag mit '
              'gleichem Datum und gleichem Betrag steht. Ist es doch eine andere Buchung, öffne '
              'die Zeile und wähle „Trotzdem übernehmen“.',
              style:
                  Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer),
            ),
          ],
          abstand,
          _Stichwortliste(
            uebersicht: u,
            stichtag: ref.watch(stichtagProvider),
            onNeu: () => _oeffne(StichwortDialog(anzahl: u.stichworte.length, ziele: u.ziele)),
            onTap: (i) => _oeffne(
              StichwortDialog(
                bisher: u.stichworte[i],
                anzahl: u.stichworte.length,
                ziele: u.ziele,
              ),
            ),
            onStandardliste: () => ref.read(kontoimportRepositoryProvider).standardlisteAnlegen(),
          ),
        ],
      ),
    );
  }
}

/// Die eingelesenen Buchungen (Figma: „Tabelle · Importierte Buchungen“).
class _Importliste extends StatelessWidget {
  const _Importliste({required this.uebersicht, required this.onTap, required this.aktion});

  final Kontoimportuebersicht uebersicht;
  final ValueChanged<ImportierteBuchung> onTap;
  final Widget aktion;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final klein = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final zeilen = uebersicht.zeilen;

    final warnung = text.bodySmall?.copyWith(color: AppFarben.statusWarnung);

    Widget zweizeilig(String oben, TextStyle? stil, String? unten, {TextStyle? stilUnten}) =>
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(oben, maxLines: 1, overflow: TextOverflow.ellipsis, style: stil),
            if (unten != null)
              Text(unten, maxLines: 1, overflow: TextOverflow.ellipsis, style: stilUnten ?? klein),
          ],
        );

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 56,
      onTap: (i) => onTap(zeilen[i]),
      kopf: Tabellenkopf(
        'Importierte Buchungen',
        '${_buchungen(zeilen.length)} · ${datumText(zeilen.first.zeile.buchungstag)} bis '
            '${datumText(zeilen.last.zeile.buchungstag)}',
        aktion: aktion,
      ),
      spalten: const [
        Tabellenspalte('Buchungstag', breite: 92),
        Tabellenspalte('Verwendungszweck / Empfänger'),
        Tabellenspalte('Kategorie', breite: 180),
        Tabellenspalte('Ziel', breite: 170),
        Tabellenspalte('Betrag', breite: 110, rechts: true),
        Tabellenspalte('Status', breite: 150),
      ],
      zeilen: zeilen.length,
      zellen: (context, i) {
        final b = zeilen[i];
        final u = b.pruefung.umsatz;
        final regel = b.regel;
        final (typ, status) = importstatus(b);
        final kategorie = regel.kategorie;
        final woher = switch (regel.grund) {
          Kategoriegrund.kreditratenStichwort ||
          Kategoriegrund.kreditratenHandwahl =>
            'Eingang, keine Kreditrate',
          Kategoriegrund.sonstigesFehlt => '„Sonstiges“ fehlt',
          Kategoriegrund.keiner => u.kategorieManuell.isNotEmpty
              ? 'von Hand gewählt'
              : b.stichwort == null
                  ? 'kein Stichwort passt'
                  : 'Stichwort „${b.stichwort!.stichwort.trim()}“',
        };
        return [
          Text(datumText(u.buchungstag), style: sekundaer),
          Text(
            u.text.isEmpty ? '–' : u.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: betont,
          ),
          zweizeilig(
            kategorie ?? 'zuordnen',
            kategorie == null ? betont?.copyWith(color: AppFarben.statusWarnung) : normal,
            woher,
          ),
          _zielzelle(b, zweizeilig, normal, warnung),
          Text(euroMitVorzeichen(u.betrag), style: normal),
          StatusChip(typ: typ, text: status),
        ];
      },
    );
  }
}

/// Die Spalte „Ziel“: ohne Kategorie nur das Ziel; im Haushaltsbuch darunter
/// der Typ; bei einer Zahlung der Vertrag oder Kredit und woher er kommt.
Widget _zielzelle(
  ImportierteBuchung b,
  Widget Function(String oben, TextStyle? stil, String? unten, {TextStyle? stilUnten}) zweizeilig,
  TextStyle? normal,
  TextStyle? warnung,
) {
  final regel = b.regel;
  if (regel.kategorie == null) return zweizeilig(regel.ziel.bezeichnung, normal, null);
  if (regel.ziel == Importziel.haushaltsbuch) {
    // Der Typ steht, wie er gespeichert wird.
    return zweizeilig(regel.ziel.bezeichnung, normal, regel.typ);
  }
  final zuordnung = b.zuordnung;
  if (zuordnung == null) {
    return zweizeilig(regel.ziel.bezeichnung, normal, 'Vertrag oder Kredit wählen');
  }
  final herkunft = switch (b.herkunft) {
    Zuordnungsherkunft.handwahl => 'von Hand gewählt',
    Zuordnungsherkunft.stichwort => 'vom Stichwort',
    Zuordnungsherkunft.vorschlag || null => 'vorgeschlagen',
  };
  return switch (b.mangel) {
    Stichwortmangel.beendet => zweizeilig(_zuordnungKurz(zuordnung), normal,
        'Stichwort-Vertrag beendet', stilUnten: warnung),
    Stichwortmangel.fehlt => zweizeilig(_zuordnungKurz(zuordnung), normal,
        'Stichwort zeigt ins Leere', stilUnten: warnung),
    null => zweizeilig(_zuordnungKurz(zuordnung), normal, herkunft),
  };
}

/// Die Stichwörter in ihrer Prüfreihenfolge (Figma: „Tabelle · Stichwörter“).
class _Stichwortliste extends StatelessWidget {
  const _Stichwortliste({
    required this.uebersicht,
    required this.stichtag,
    required this.onNeu,
    required this.onTap,
    required this.onStandardliste,
  });

  final Kontoimportuebersicht uebersicht;

  /// Bis zu diesem Tag zeigt die Liste einen gemerkten Vertrag als laufend.
  final DateTime stichtag;
  final VoidCallback onNeu;
  final ValueChanged<int> onTap;
  final VoidCallback onStandardliste;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final klein = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final warnung = text.bodySmall?.copyWith(color: AppFarben.statusWarnung);
    final stichworte = uebersicht.stichworte;

    // Worauf eine Zahlung zu diesem Stichwort geht, und ob das noch stimmt.
    (String, TextStyle?) gemerkt(StichwortZeile s) {
      final name = s.zuordnung;
      if (name == null || name.isEmpty) return ('automatisch', klein);
      for (final z in uebersicht.ziele) {
        if (z.name != name) continue;
        if (s.zahlungsart == zahlungsartKreditrate && z.kredit) return ('Kredit „$name“', klein);
        if (s.zahlungsart == zahlungsartVertrag && !z.kredit) {
          return (z.endetAm?.isBefore(stichtag) ?? false)
              ? ('beendet: $name', warnung)
              : ('Vertrag „$name“', klein);
        }
      }
      return ('fehlt: $name', warnung);
    }

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 56,
      mindestbreite: 880,
      leerText: 'Noch keine Stichwörter – ohne sie bekommt keine Buchung von selbst eine '
          'Kategorie.',
      onTap: onTap,
      kopf: Tabellenkopf(
        'Stichwörter',
        '${_anzahl(stichworte.length, 'Stichwort', 'Stichwörter')} · das erste passende zählt',
        aktion: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (stichworte.isEmpty) ...[
              TextButton(onPressed: onStandardliste, child: const Text('Standardliste laden')),
              const SizedBox(width: Mass.abstand8),
            ],
            OutlinedButton.icon(
              onPressed: onNeu,
              icon: const Icon(Icons.add, size: 20),
              label: const Text('Neues Stichwort'),
            ),
          ],
        ),
      ),
      spalten: const [
        Tabellenspalte('Nr.', breite: 48),
        Tabellenspalte('Stichwort'),
        Tabellenspalte('Kategorie', breite: 320),
        Tabellenspalte('Ziel', breite: 200),
      ],
      zeilen: stichworte.length,
      zellen: (context, i) {
        final s = stichworte[i];
        final (unten, stilUnten) = gemerkt(s);
        return [
          Text('${s.position}', style: sekundaer),
          Text(s.stichwort, maxLines: 1, overflow: TextOverflow.ellipsis, style: betont),
          Text(s.kategorie, maxLines: 1, overflow: TextOverflow.ellipsis, style: normal),
          if (Importziel.von(s.ziel) == Importziel.zahlungen)
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.ziel, maxLines: 1, overflow: TextOverflow.ellipsis, style: normal),
                Text(unten, maxLines: 1, overflow: TextOverflow.ellipsis, style: stilUnten),
              ],
            )
          else
            Text(s.ziel, style: normal),
        ];
      },
    );
  }
}
