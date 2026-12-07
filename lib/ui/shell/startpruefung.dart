import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../app/datenbankstart.dart';
import '../../app/speicherort.dart';
import '../../app/system.dart';
import '../../app/version.dart';
import '../design/tokens.dart';
import '../einstellungen/datenpruefung_dialog.dart';
import '../einstellungen/parameteruebersicht_dialog.dart';
import '../widgets/hinweisband.dart';
import '../widgets/pfadfeld.dart';
import '../widgets/status_chip.dart';
import 'speicherortpruefung.dart';
import 'startkarte.dart';
import 'umstellung_dialog.dart';

/// Eine Meldung nach dem Start: Sie zeigt, was zu zeigen ist, und endet, wenn
/// der Nutzer sie geschlossen hat – oder gleich, wenn es nichts zu melden gibt.
typedef Startmeldung = Future<void> Function(
  BuildContext context,
  WidgetRef ref,
  Startergebnis start,
);

/// Ob die App gerade meldet, was beim Start geschehen ist. Solange hält sich
/// zurück, was sonst von selbst einen Hinweis zeigte – er ginge unter dem
/// Dialog unter.
class Startmeldungen extends Notifier<bool> {
  @override
  bool build() => false;

  void setze(bool laufen) {
    if (ref.mounted) state = laufen;
  }
}

final startmeldungenProvider = NotifierProvider<Startmeldungen, bool>(Startmeldungen.new);

/// Öffnet die Datenbank, bevor die App ihren Inhalt zeigt. Solange steht ein
/// Wartebild da; scheitert das Öffnen oder die Umstellung, ein Startbildschirm
/// mit dem Fehler. Ist die Datenbank offen, meldet die App der Reihe nach, was
/// beim Start geschehen ist.
class Startpruefung extends ConsumerStatefulWidget {
  const Startpruefung({super.key, required this.child, this.meldungen = alleMeldungen});

  final Widget child;

  /// Was die App nach dem Start meldet – eins nach dem anderen, nie zwei
  /// Dialoge übereinander.
  final List<Startmeldung> meldungen;

  /// Die Meldungen der App in ihrer Reihenfolge. Eine weitere kommt ans Ende
  /// dieser Liste. Die Datenprüfung kommt nach dem Dialog zur Umstellung: Erst
  /// wenn der Nutzer weiß, dass umgestellt wurde, ergibt ihr Befund Sinn. Die
  /// Übersicht neuer Parameter kommt zuletzt – sie meldet keine Gefahr,
  /// sondern zeigt Inhalt.
  static const alleMeldungen = <Startmeldung>[
    meldeUmstellung,
    meldeDatenpruefung,
    meldeParameterlieferung,
  ];

  @override
  ConsumerState<Startpruefung> createState() => _StartpruefungState();
}

class _StartpruefungState extends ConsumerState<Startpruefung> {
  bool _meldet = false;

  Future<void> _melde(Startergebnis start) async {
    if (_meldet) return;
    _meldet = true;
    final laufen = ref.read(startmeldungenProvider.notifier)..setze(true);
    try {
      // Erst wenn der Inhalt der App steht: Die Dialoge liegen über ihm.
      await WidgetsBinding.instance.endOfFrame;
      for (final meldung in widget.meldungen) {
        if (!mounted) return;
        await meldung(context, ref, start);
      }
    } finally {
      _meldet = false;
      laufen.setze(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(datenbankstartProvider, (_, start) {
      final ergebnis = start.value;
      if (ergebnis != null && !start.isLoading && !start.hasError) _melde(ergebnis);
    });
    final start = ref.watch(datenbankstartProvider);
    final ort = ref.watch(speicherortProvider).value;
    // Der Fehler geht dem Wert vor: Nach einem Wechsel des Datenordners kann
    // die neue Datenbank scheitern, obwohl die alte offen war.
    if (start.hasError && !start.isLoading) {
      final fehler = switch (start.error) {
        final Startfehler bekannt => bekannt,
        final anderer => Startfehler(
            ursache: anderer ?? 'Unbekannter Fehler',
            ort: ort ?? const Speicherort(ordner: '', quelle: Speicherortquelle.standard),
          ),
      };
      // Zwischen Prüfung und Öffnen kann der Ordner verschwunden sein.
      if (fehler.ort.fehlt) return DatenbankFehltScreen(ort: fehler.ort);
      if (fehler.zuNeu) return DatenbankZuNeuScreen(ort: fehler.ort);
      return DatenbankFehlerScreen(fehler: fehler);
    }
    // Lädt der Anbieter nach einem Wechsel des Datenordners neu, bleibt der
    // Inhalt so lange stehen. Nach einem Fehler nicht: Der Wert von vorher
    // gehört zu einer Datenbank, die längst geschlossen ist, und ob der neue
    // Anlauf gelingt, steht noch aus.
    if (!start.hasValue || start.hasError) {
      return _Wartebild(umstellung: ort?.wirdUmgestellt ?? false);
    }
    return widget.child;
  }
}

/// Figma: „Start · Datenbank wird umgestellt“. Ohne Umstellung bleibt die
/// Fläche für den Augenblick des Öffnens leer.
class _Wartebild extends StatelessWidget {
  const _Wartebild({required this.umstellung});

  final bool umstellung;

  @override
  Widget build(BuildContext context) {
    if (!umstellung) return const Scaffold(body: SizedBox.expand());
    final stil = Theme.of(context).textTheme;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(Mass.abstand24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: Mass.abstand20),
                Text(
                  'Die Datenbank wird auf den Stand dieser Version gebracht …',
                  textAlign: TextAlign.center,
                  style: stil.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                ),
                const SizedBox(height: Mass.abstand20),
                Text(
                  'Vorher legt die App eine Kopie an, danach prüft sie das Ergebnis. Bitte '
                  'lass das Fenster so lange offen.',
                  textAlign: TextAlign.center,
                  style: stil.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Figma: „Start · Datenbank lässt sich nicht öffnen“ und „Start · Umstellung
/// fehlgeschlagen“. Die Datenbank ist zu; weiter geht es mit einem neuen
/// Versuch.
class DatenbankFehlerScreen extends ConsumerStatefulWidget {
  const DatenbankFehlerScreen({super.key, required this.fehler});

  final Startfehler fehler;

  @override
  ConsumerState<DatenbankFehlerScreen> createState() => _DatenbankFehlerScreenState();
}

class _DatenbankFehlerScreenState extends ConsumerState<DatenbankFehlerScreen>
    with Ordnerwechsel<DatenbankFehlerScreen> {
  /// [text] als ganzer Satz – technische Meldungen enden oft ohne Punkt.
  static String _satz(String text) {
    final satz = text.trim();
    return RegExp(r'[.!?…]$').hasMatch(satz) ? satz : '$satz.';
  }

  /// Die Meldung samt dem, was jemand zum Nachvollziehen braucht.
  Future<void> _kopieren() async {
    final fehler = widget.fehler;
    final umstellung = fehler.umstellung;
    final melder = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(
      text: [
        '$appName $appVersion',
        if (umstellung != null)
          'Umstellung der Datenbank von Stand ${umstellung.von} auf Stand ${umstellung.nach}',
        fehler.meldung,
      ].join('\n'),
    ));
    melder.showSnackBar(
      const SnackBar(content: Text('Die Meldung liegt in der Zwischenablage.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fehler = widget.fehler;
    final umstellung = fehler.umstellung;
    final kopie = fehler.kopie;
    // Auswählbar: Wer den Fehler meldet, braucht den genauen Wortlaut.
    final meldungsfeld = SelectionArea(
      child: Pfadfeld(bezeichnung: 'Meldung', ordner: fehler.meldung),
    );
    final erneut = FilledButton(
      onPressed: () {
        setState(() => meldung = null);
        neuLaden();
      },
      child: const Text('Erneut versuchen'),
    );
    final zurueckholen = OutlinedButton(
      onPressed: sicherungWiederherstellen,
      child: const Text('Sicherung wiederherstellen …'),
    );
    // Mit einem falsch gewählten Ordner säße man sonst hier fest.
    final fest = fehler.ort.quelle == Speicherortquelle.umgebung;
    final ordnerreihe = ordnerknoepfe(fehler.ort);
    final hinweise = [
      if (fest) festVorgegebenText(context),
      if (meldung != null) Hinweisband(typ: StatusTyp.warnung, text: meldung!),
    ];
    final kopieren = OutlinedButton(onPressed: _kopieren, child: const Text('Meldung kopieren'));
    final ordner = TextButton(
      onPressed: () => ref.read(ordnerOeffnenProvider)(fehler.ort.ordner),
      child: const Text('Ordner öffnen'),
    );

    // Wo die Kopie von vorher liegt – oder dass und warum es keine gibt.
    Widget kopiefeld({required String schluss}) {
      if (kopie != null) return Pfadfeld(bezeichnung: 'Kopie vor dem Update', ordner: kopie);
      final grund = umstellung?.ohneKopie;
      return Hinweisband(
        typ: StatusTyp.warnung,
        text: [
          'Vor der Umstellung ist keine Kopie entstanden.',
          if (grund != null) _satz(grund),
          if (schluss.isNotEmpty) schluss,
        ].join(' '),
      );
    }

    if (umstellung != null && fehler.unveraendert) {
      return Startkarte(
        titel: 'Die Datenbank ließ sich nicht umstellen',
        text: 'Diese Version braucht einen neuen Aufbau der Datenbank. Die Umstellung ist '
            'abgebrochen und wurde zurückgenommen – die Datenbank ist, wie sie vorher war.',
        felder: [kopiefeld(schluss: 'Deine Datenbank selbst ist unverändert.'), meldungsfeld],
        klein: 'Die vorige Version der App öffnet die Datenbank weiterhin. Hilft ein erneuter '
            'Versuch nicht, melde den Fehler bitte mit dieser Meldung.',
        hinweise: hinweise,
        aktionen: [erneut, kopieren, ordner],
        ordneraktionen: ordnerreihe,
      );
    }
    return Startkarte(
      titel: 'Die Datenbank ließ sich nicht öffnen',
      text: umstellung == null
          ? 'Beim Öffnen ist ein Fehler aufgetreten. An der Datei hat die App nichts verändert.'
          : 'Die Datenbank wurde auf den Stand dieser Version gebracht, danach ist das Öffnen '
              'gescheitert.',
      felder: [
        Pfadfeld(bezeichnung: 'Datenbank', ordner: fehler.datei),
        if (umstellung != null) kopiefeld(schluss: ''),
        meldungsfeld,
      ],
      klein: 'Hilft ein erneuter Versuch nicht, hol eine Sicherung zurück. Die jetzige Datei '
          'bleibt dabei unter anderem Namen liegen.',
      hinweise: hinweise,
      // Scheitert es nach einer Umstellung, liegt es an der App: Wer den
      // Fehler meldet, braucht die Meldung auch hier.
      aktionen: [erneut, zurueckholen, if (umstellung != null) kopieren, ordner],
      ordneraktionen: ordnerreihe,
    );
  }
}
