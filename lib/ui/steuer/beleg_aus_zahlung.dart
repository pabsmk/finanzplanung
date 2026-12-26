import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/runden.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/steuer_repository.dart' show BelegFehlt;
import '../../domain/konten/kontostand.dart' show istGueltigerBetrag;
import '../../domain/steuer/steuerbelege.dart';
import '../design/tokens.dart';
import '../haushaltsbuch/konten_anbieter.dart';
import 'steuer_anbieter.dart';
import 'steuer_dialoge.dart';

/// Womit ein Beleg aus einer Buchung oder Zahlung vorbelegt ist. Der [betrag]
/// ist `null`, wenn an der Quelle keiner über 0 steht; [quellsatz] steht als
/// Herkunft über den Feldern.
typedef Belegvorlage = ({
  DateTime datum,
  String beschreibung,
  double? betrag,
  Belegperson person,
  Belegquelle quelle,
  String quellsatz,
});

/// Womit der Dialog schließt: der Beleg und ob er angelegt oder nur verbunden
/// wurde.
typedef Belegergebnis = ({int belegId, bool verbunden, int steuerjahr});

/// Die Vorlage zu einer [quelle]. [inhaber] ist der heutige Inhaber ihres
/// Kontos – ohne ihn oder mit einem unbekannten gehört der Beleg beiden. Mit
/// [ohnePerson2] steht Person 2 im Steuerjahr nicht zur Wahl.
Belegvorlage belegvorlage({
  required Belegquelle quelle,
  required String? inhaber,
  required bool ohnePerson2,
}) {
  final betrag = istGueltigerBetrag(quelle.betrag) ? round(quelle.betrag, 2) : 0.0;
  final person = inhaber == null ? Belegperson.gemeinsam : Belegperson.von(inhaber);
  final wann = 'vom ${datumText(quelle.datum)} über ${euro(quelle.betrag)}';
  final (beschreibung, quellsatz) = switch (quelle) {
    Buchungsquelle(:final buchung) => (
        buchung.beschreibung.trim(),
        'Übernommen aus der Buchung „${buchung.beschreibung.trim()}“ $wann.',
      ),
    Zahlungsquelle(:final zahlung) => (
        [zahlung.zuordnung.trim(), zahlung.notiz.trim()].where((t) => t.isNotEmpty).join(' – '),
        'Übernommen aus der Zahlung für „${zahlung.zuordnung.trim()}“ $wann.',
      ),
  };
  return (
    datum: quelle.datum,
    beschreibung: beschreibung,
    betrag: betrag > 0 ? betrag : null,
    person: person == Belegperson.person2 && ohnePerson2 ? Belegperson.gemeinsam : person,
    quelle: quelle,
    quellsatz: quellsatz,
  );
}

/// „vom 12.03.2027 über 480,00 €“.
String belegSatz(Steuerbeleg b) => 'vom ${datumText(b.datum)} über ${euro(b.betrag)}';

/// Der Satz zu einem Steuerbeleg, der zu einer Buchung oder Zahlung gehört.
String belegVorhandenText(Steuerbeleg b) => 'Dazu gibt es einen Steuerbeleg ${belegSatz(b)}.';

/// Sagt, dass der Beleg für ein anderes Jahr zählt als das der Zahlung vom
/// [quelldatum]; `null` bei gleichem Jahr.
String? belegjahrSatz(Steuerbeleg b, DateTime quelldatum) => b.steuerjahr == quelldatum.year
    ? null
    : 'Er zählt für ${b.steuerjahr}, bezahlt hast du ${quelldatum.year}.';

/// Was in einer Löschrückfrage über verbundene Belege steht; leer bei 0.
String belegBleibtText(int anzahl) => switch (anzahl) {
      <= 0 => '',
      1 => '1 Steuerbeleg dazu bleibt und zählt weiter.',
      _ => '${ganzzahlText(anzahl)} Steuerbelege dazu bleiben und zählen weiter.',
    };

/// Dasselbe, wenn zugleich die Verbindung zur Buchung oder, mit [zahlung], zur
/// Zahlung endet; leer bei 0.
String belegGeloestText(int anzahl, {required bool zahlung}) => switch (anzahl) {
      <= 0 => '',
      1 when zahlung => 'Der Steuerbeleg zu dieser Zahlung bleibt und zählt weiter, ist aber '
          'nicht mehr mit ihr verbunden.',
      1 => 'Der Steuerbeleg zu dieser Buchung bleibt und zählt weiter, ist aber nicht mehr mit '
          'ihr verbunden.',
      _ => 'Die ${ganzzahlText(anzahl)} Steuerbelege dazu bleiben und zählen weiter, sind aber '
          'nicht mehr verbunden.',
    };

/// Kleine Zeile „Steuerbeleg“ unter einer Buchung im Haushaltsbuch; der
/// Tooltip nennt den Beleg.
class Belegkennzeichen extends StatelessWidget {
  const Belegkennzeichen(this.beleg, {super.key});

  final Steuerbeleg beleg;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: belegVorhandenText(beleg),
        child: Text(
          'Steuerbeleg',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer),
        ),
      );
}

/// Ob [wert] noch lädt. Ein Fehler zählt vor dem Laden: Riverpod versucht es
/// nach einer Ausnahme von selbst wieder und meldet so lange beides.
bool _laedt(AsyncValue<Object?> wert) => !wert.hasError && (wert.isLoading || !wert.hasValue);

/// Liest beim Öffnen Namen und Art der Erklärung neu. Beides lässt sich ändern,
/// während im Modul Steuer niemand zuhört; die Übersicht käme dann zuerst mit
/// dem alten Stand, und der Dialog behielte eine Person, die es nicht mehr zu
/// wählen gibt.
///
/// Das geht erst nach dem ersten Bild: Die App hinter dem Dialog hört auf
/// dieselben Anbieter, und beim Aufbau darf sich dort nichts ändern. Bis
/// dahin ist [_frisch] falsch, und der Dialog lädt. Was er braucht, beobachtet
/// er trotzdem schon im ersten Bild: Alles andere holt seinen Rückstand dann
/// vor diesen beiden nach.
mixin _FrischGelesen<W extends ConsumerStatefulWidget> on ConsumerState<W> {
  bool _frisch = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.invalidate(personenProvider);
      ref.invalidate(einstellungenProvider);
      setState(() => _frisch = true);
    });
  }
}

/// Dialog „Beleg erfassen“ mit den Angaben einer Buchung oder Vertragszahlung
/// (Figma: „Dialog · Beleg erfassen, aus einer Buchung“). Geöffnet mit
/// `showDialog<Belegergebnis>`; schließt mit `null`, wenn nichts geschrieben
/// ist.
///
/// Person und Namen gelten für das Jahr der Quelle, nicht für das im Modul
/// Steuer gewählte. Die Vorlage entsteht einmal, sobald alles geladen ist;
/// spätere Änderungen an Konto oder Haushalt überschreiben keine Eingaben.
class BelegAusZahlungDialog extends ConsumerStatefulWidget {
  const BelegAusZahlungDialog.buchung(BuchungZeile buchung, {super.key})
      : _buchung = buchung,
        _zahlung = null;

  const BelegAusZahlungDialog.zahlung(ZahlungZeile zahlung, {super.key})
      : _buchung = null,
        _zahlung = zahlung;

  final BuchungZeile? _buchung;
  final ZahlungZeile? _zahlung;

  @override
  ConsumerState<BelegAusZahlungDialog> createState() => _BelegAusZahlungDialogState();
}

class _BelegAusZahlungDialogState extends ConsumerState<BelegAusZahlungDialog>
    with _FrischGelesen {
  late final Belegquelle _quelle = switch (widget._buchung) {
    final b? => Buchungsquelle(b),
    null => Zahlungsquelle(widget._zahlung!),
  };
  late final int? _kontoId = widget._buchung?.kontoId ?? widget._zahlung?.kontoId;

  /// Beides steht fest, sobald der Beleg-Dialog einmal offen ist.
  Belegvorlage? _vorlage;
  Steueruebersicht? _uebersicht;

  /// Der Inhaber des Kontos der Quelle; `null`, wenn es kein solches Konto gibt
  /// oder die Konten nicht lesbar sind.
  String? _inhaber(AsyncValue<List<KontoZeile>> konten, AsyncValue<KontoZeile?> bestand) {
    if (konten.hasError || bestand.hasError) return null;
    final id = eigenesKonto(_kontoId, bestand.value?.id);
    return konten.value?.where((k) => k.id == id).firstOrNull?.inhaber;
  }

  @override
  Widget build(BuildContext context) {
    final jahr = _quelle.datum.year;
    if (_vorlage == null) {
      final uebersicht = ref.watch(steueruebersichtFuerProvider(jahr));
      final konten = ref.watch(kontenProvider);
      final bestand = ref.watch(bestandskontoProvider);
      // Die Übersicht zeigt beim Neuladen weiter ihren alten Stand; erst ihre
      // Quellen sagen, wann sie zur heutigen Datenbank gehört.
      final wartet = [
        uebersicht,
        ref.watch(steuerquellenProvider(jahr)),
        konten,
        bestand,
        ref.watch(belegquellenProvider),
        ref.watch(automatischeBelegeProvider),
      ].any(_laedt);
      if (!_frisch) return const _Ladedialog();
      if (uebersicht.hasError) {
        return _Hinweisdialog(
          titel: 'Beleg erfassen',
          satz: 'Die Angaben zum Steuerjahr $jahr ließen sich nicht lesen. Der Beleg wurde '
              'nicht angelegt. (${fehlerKurz(uebersicht.error!)})',
        );
      }
      if (wartet) return const _Ladedialog();
      _vorlage = belegvorlage(
        quelle: _quelle,
        inhaber: _inhaber(konten, bestand),
        ohnePerson2: uebersicht.requireValue.ohnePerson2,
      );
      _uebersicht = uebersicht.requireValue;
    }
    final u = _uebersicht!;
    return BelegDialog(
      vorlage: _vorlage,
      vorgabeDatum: _quelle.datum,
      namen: u.namen,
      zweiErklaerungen: u.zweiErklaerungen,
      mitPerson2: !u.ohnePerson2,
    );
  }
}

/// Dialog „Beleg bearbeiten“ für den Beleg [belegId], geöffnet über „Steuerbeleg
/// öffnen“ an einer Buchung oder Zahlung (Figma: „Dialog · Beleg bearbeiten, aus
/// einer Buchung“). Geöffnet mit `showDialog<void>`: Womit er schließt, wertet
/// niemand aus.
class VerbundenerBelegDialog extends ConsumerStatefulWidget {
  const VerbundenerBelegDialog({super.key, required this.belegId});

  final int belegId;

  @override
  ConsumerState<VerbundenerBelegDialog> createState() => _VerbundenerBelegDialogState();
}

class _VerbundenerBelegDialogState extends ConsumerState<VerbundenerBelegDialog>
    with _FrischGelesen {
  /// Beides steht fest, sobald der Beleg-Dialog einmal offen ist – auch wenn
  /// der Beleg danach verschwindet.
  Steuerbeleg? _beleg;
  Steueruebersicht? _uebersicht;

  /// Die Quelle, solange sie zu dem Beleg gehört.
  Belegquelle? _quelle;

  @override
  Widget build(BuildContext context) {
    const titel = 'Beleg bearbeiten';
    final quellen = ref.watch(belegquellenProvider);
    if (quellen.value case final q? when !_laedt(quellen)) {
      _quelle = q.quelleZuBeleg[widget.belegId];
    }
    if (_beleg == null) {
      final beleg = quellen.value?.alle.where((b) => b.id == widget.belegId).firstOrNull;
      // Auch ohne Beleg: Im ersten Bild sollen schon alle Quellen nachlesen.
      final jahr = beleg?.steuerjahr ?? ref.watch(stichtagProvider).year;
      final uebersicht = ref.watch(steueruebersichtFuerProvider(jahr));
      final steuerquellen = ref.watch(steuerquellenProvider(jahr));
      if (!_frisch) return const _Ladedialog();
      if (quellen.hasError) {
        return _Hinweisdialog(
          titel: titel,
          satz: 'Der Beleg ließ sich nicht lesen. (${fehlerKurz(quellen.error!)})',
        );
      }
      if (_laedt(quellen)) return const _Ladedialog();
      if (beleg == null) return _Hinweisdialog(titel: titel, satz: '${const BelegFehlt()}');
      if (uebersicht.hasError) {
        return _Hinweisdialog(
          titel: titel,
          satz: 'Die Angaben zum Steuerjahr $jahr ließen sich nicht lesen. '
              '(${fehlerKurz(uebersicht.error!)})',
        );
      }
      if (_laedt(uebersicht) || _laedt(steuerquellen)) return const _Ladedialog();
      _beleg = beleg;
      _uebersicht = uebersicht.requireValue;
    }
    final u = _uebersicht!;
    return BelegDialog(
      bisher: _beleg,
      quelle: _quelle,
      vorgabeDatum: _beleg!.datum,
      namen: u.namen,
      zweiErklaerungen: u.zweiErklaerungen,
      mitPerson2: !u.ohnePerson2,
    );
  }
}

/// Der Rahmen vor dem Beleg-Dialog, in dessen Breite.
class _Vordialog extends StatelessWidget {
  const _Vordialog({required this.abstand, required this.child});

  final double abstand;
  final Widget child;

  @override
  Widget build(BuildContext context) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(padding: EdgeInsets.all(abstand), child: child),
        ),
      );
}

class _Ladedialog extends StatelessWidget {
  const _Ladedialog();

  @override
  Widget build(BuildContext context) => const _Vordialog(
        abstand: Mass.abstand32,
        child: Center(heightFactor: 1, child: CircularProgressIndicator()),
      );
}

/// Nur ein Satz und „Schließen“.
class _Hinweisdialog extends StatelessWidget {
  const _Hinweisdialog({required this.titel, required this.satz});

  final String titel;
  final String satz;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return _Vordialog(
      abstand: Mass.abstand24,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(titel, style: text.headlineSmall?.copyWith(color: AppFarben.textPrimaer)),
          const SizedBox(height: Mass.abstand24),
          Text(satz, style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer)),
          const SizedBox(height: Mass.abstand24),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Schließen'),
            ),
          ),
        ],
      ),
    );
  }
}
