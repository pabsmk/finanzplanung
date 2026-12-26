import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/seed/wohngeldtabellen.dart' show mietenstufen;
import '../../domain/zuschuesse/wohngeld.dart';
import '../../domain/zuschuesse/wohngeldregeln.dart';
import '../../domain/zuschuesse/zuschuesse.dart';
import '../design/tokens.dart';
import '../termine/titelhinweis.dart';
import '../widgets/betragsfeld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularpruefung.dart';
import '../widgets/formularzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/status_chip.dart';
import '../zaehler/nebenkosten_dialoge.dart' show nichtGespeichert;
import 'zuschuesse_anbieter.dart';

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Größter Haushalt, den ein Feld annimmt.
const _maxPersonen = 20;

/// Prüft einen Betrag, der nicht negativ sein darf; leer zählt als 0.
String? _betragPruefen(String? text) {
  if ((text ?? '').trim().isEmpty) return null;
  final zahl = zahlAusText(text ?? '');
  if (zahl == null) return 'Bitte eine Zahl angeben';
  return zahl < 0 ? 'Der Wert darf nicht negativ sein' : null;
}

/// Prüft eine ganze Zahl von [mindestens] bis [_maxPersonen]; leer zählt als 0.
String? _anzahlPruefen(String? text, {int mindestens = 0}) {
  final t = (text ?? '').trim();
  final zahl = t.isEmpty ? 0 : int.tryParse(t);
  return zahl == null || zahl < mindestens || zahl > _maxPersonen
      ? 'Ganze Zahl von $mindestens bis $_maxPersonen'
      : null;
}

Widget _betragsfeld(
  TextEditingController controller,
  String bezeichnung, {
  String? hilfe,
  String einheit = '€',
  bool autofocus = false,
}) =>
    TextFormField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      // Die Bezeichnungen sind lang: Sie stehen immer über dem Feld (wie in Figma).
      decoration: InputDecoration(
        labelText: bezeichnung,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        suffixText: einheit,
        helperText: hilfe,
      ),
      validator: _betragPruefen,
    );

/// Ein Betragsfeld mit Umschalter „pro Monat“ / „pro Jahr“; leer zählt als 0.
Widget _umschaltfeld(BetragController controller, String bezeichnung, {String? hilfe}) =>
    Betragsfeld(
      controller: controller,
      bezeichnung: bezeichnung,
      hilfe: hilfe,
      leerErlaubt: true,
      // Die Bezeichnungen sind lang: Sie stehen immer über dem Feld (wie in Figma).
      bezeichnungOben: true,
    );

/// Ein [_umschaltfeld], dessen [bezeichnung] einen Namen enthält: Endet sie mit
/// „…“, steht sie ganz im Tooltip.
class _Namensfeld extends StatelessWidget {
  const _Namensfeld(this.controller, this.bezeichnung, {this.hilfe});

  final BetragController controller;
  final String bezeichnung;
  final String? hilfe;

  @override
  Widget build(BuildContext context) => Titelhinweis(
        titel: bezeichnung,
        stil: Theme.of(context).textTheme.bodyLarge,
        platz: platzUeberDemFeld,
        child: _umschaltfeld(controller, bezeichnung, hilfe: hilfe),
      );
}

Widget _anzahlfeld(
  TextEditingController controller,
  String bezeichnung, {
  int mindestens = 0,
  String? hilfe,
  int? hilfeZeilen,
  bool autofocus = false,
}) =>
    TextFormField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: bezeichnung,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        helperText: hilfe,
        helperMaxLines: hilfeZeilen,
      ),
      validator: (t) => _anzahlPruefen(t, mindestens: mindestens),
    );

Widget _auswahl<T>(
  String bezeichnung,
  T wert,
  List<(T, String)> werte,
  ValueChanged<T> onChanged, {
  String? hilfe,
  int? hilfeZeilen,
}) =>
    DropdownButtonFormField<T>(
      isExpanded: true,
      icon: _pfeil,
      initialValue: wert,
      decoration: InputDecoration(
        labelText: bezeichnung,
        helperText: hilfe,
        helperMaxLines: hilfeZeilen,
      ),
      items: [
        for (final (w, text) in werte) DropdownMenuItem(value: w, child: Text(text)),
      ],
      onChanged: (w) => onChanged(w ?? wert),
    );

/// Ein Betrag als Feldinhalt; 0 und `null` bleiben leer.
TextEditingController _betrag(double? wert) =>
    TextEditingController(text: wert == null || wert == 0 ? '' : zahlText(wert));

double _zahl(TextEditingController c) => zahlAusText(c.text) ?? 0;

/// Ein Betrag mit Umschalter als Feldinhalt; 0 und `null` bleiben leer.
BetragController _umschaltbar(double? wert, Betragseinheit gespeichert) =>
    BetragController(wert: wert, gespeichert: gespeichert, leerBeiNull: true);

int _anzahl(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;

/// Die Mietenstufe, mit der die App rechnet: Eine unbekannte zählt als die erste.
String geltendeMietenstufe(String stufe) =>
    mietenstufen.contains(stufe) ? stufe : mietenstufen.first;

/// Was gerade in der Datenbank steht: die Angaben zu den Zuschüssen und das
/// Planjahr, `null`, wenn es nicht lesbar ist. Die Anbieter zeigen beim Neuladen
/// noch den vorigen Stand; wer festhält, dass das Wohngeld geprüft ist, darf sich
/// nicht auf ihn stützen.
Future<({ZuschussangabenZeile? angaben, int? planjahr})> gespeicherterWohngeldstand(
  WidgetRef ref,
) async {
  final db = ref.read(datenbankProvider);
  final angaben = await db.select(db.zuschussangaben).getSingleOrNull();
  final planjahr = await db.einstellung(Einstellung.planjahr);
  return (angaben: angaben, planjahr: int.tryParse(planjahr));
}

/// Speichern und Fehlerweg der drei Dialoge: Scheitert das Schreiben, bleibt der
/// Dialog mit allen Eingaben offen und nennt den Grund über den Knöpfen.
mixin _Speichern<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  final _formular = GlobalKey<FormState>();
  final _fehlerstelle = GlobalKey();
  String? _fehler;

  Future<void> _speichernMit(Future<void> Function() schreiben) async {
    setState(() => _fehler = null);
    if (!formularGueltig(_formular)) return;
    try {
      await schreiben();
    } catch (fehler) {
      if (!mounted) return;
      setState(() => _fehler = nichtGespeichert(fehler));
      _zumFehler();
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// Rollt nach dem nächsten Bild ans Ende des Dialogs: Dort stehen der Fehler und
  /// darunter die Knöpfe für den nächsten Versuch.
  void _zumFehler() => WidgetsBinding.instance.addPostFrameCallback((_) {
        final ziel = _fehlerstelle.currentContext;
        if (ziel == null) return;
        final position = Scrollable.of(ziel).position;
        position.jumpTo(position.maxScrollExtent);
      });

  /// Der Fehler des letzten Versuchs, als letztes Element über den Knöpfen.
  List<Widget> get _fehlerband => [
        if (_fehler case final fehler?)
          Padding(
            key: _fehlerstelle,
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Hinweisband(typ: StatusTyp.kritisch, text: fehler),
          ),
      ];
}

/// Dialog für den Haushalt und die Abzüge vom Einkommen
/// (Figma: „Dialog · Zuschüsse: Haushalt“).
class ZuschussHaushaltDialog extends ConsumerStatefulWidget {
  const ZuschussHaushaltDialog({
    super.key,
    required this.jahr,
    required this.eingaben,
    required this.namen,
  });

  /// Das Planjahr; danach richtet sich, was als Einkommen und Freibetrag zählt.
  final int jahr;

  /// Die bisherigen Eingaben; ohne gespeicherte Angaben die Vorgaben.
  final Zuschusseingaben eingaben;

  /// Anzeigenamen von Person 1 und Person 2.
  final (String, String) namen;

  @override
  ConsumerState<ZuschussHaushaltDialog> createState() => _ZuschussHaushaltDialogState();
}

class _ZuschussHaushaltDialogState extends ConsumerState<ZuschussHaushaltDialog>
    with _Speichern {
  late final _erwachsene = TextEditingController(text: '${widget.eingaben.erwachsene}');
  late final _schwerbehinderte = TextEditingController(
    text: widget.eingaben.schwerbehinderte == 0 ? '' : '${widget.eingaben.schwerbehinderte}',
  );
  late final _unterhalt = _betrag(widget.eingaben.unterhalt);
  late final _grundrente = _betrag(widget.eingaben.freibetragGrundrente);
  late final _sonstige1 = _umschaltbar(widget.eingaben.sonstigeEinkuenfte1, Betragseinheit.jahr);
  late final _sonstige2 = _umschaltbar(widget.eingaben.sonstigeEinkuenfte2, Betragseinheit.jahr);
  late bool _alleinerziehend = widget.eingaben.alleinerziehend;

  @override
  void dispose() {
    for (final c in [
      _erwachsene,
      _schwerbehinderte,
      _unterhalt,
      _grundrente,
      _sonstige1,
      _sonstige2,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() => _speichernMit(
        () => ref.read(zuschuesseRepositoryProvider).speichereAngaben(
              ZuschussangabenCompanion(
                erwachsene: Value(_anzahl(_erwachsene)),
                alleinerziehend: Value(_alleinerziehend),
                schwerbehinderte: Value(_anzahl(_schwerbehinderte)),
                unterhalt: Value(_zahl(_unterhalt)),
                freibetragGrundrente: Value(_zahl(_grundrente)),
                sonstigeEinkuenfte1: Value(Betragsfeld.wert(_sonstige1) ?? 0),
                sonstigeEinkuenfte2: Value(Betragsfeld.wert(_sonstige2) ?? 0),
              ),
            ),
      );

  /// Was unter den sonstigen Einkünften von Kapitalerträgen zählt.
  String get _kapitalertraege => switch (widget.jahr) {
        < wohngeldNeuregelungAb =>
          'Zinsen und Dividenden zählen, soweit sie ${euroGanz(100)} im Jahr übersteigen.',
        wohngeldNeuregelungAb =>
          'Zinsen und Dividenden zählen ab 2027 erst oberhalb des Sparer-Pauschbetrags. Der neue '
              'Mütterrenten-Zuschlag zählt 2027 nicht; die App kann ihn nicht aus der Rente '
              'herausrechnen.',
        _ => 'Zinsen und Dividenden zählen erst oberhalb des Sparer-Pauschbetrags.',
      };

  @override
  Widget build(BuildContext context) {
    return Dialograhmen(
      titel: 'Haushalt',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichern,
      kinder: [
        const Dialoghinweis(
          'Wer im Haushalt lebt und was beim Wohngeld vom Einkommen abgeht. Die Zahl der '
          'Kinder kommt aus der Steuer.',
        ),
        Formularzeile(felder: [
          _anzahlfeld(_erwachsene, 'Erwachsene im Haushalt', mindestens: 1, autofocus: true),
          _auswahl(
            'Alleinerziehend',
            _alleinerziehend,
            const [(true, 'Ja'), (false, 'Nein')],
            (w) => _alleinerziehend = w,
          ),
        ]),
        Formularzeile(felder: [
          _anzahlfeld(
            _schwerbehinderte,
            'Schwerbehinderte Haushaltsmitglieder',
            hilfe: widget.jahr < wohngeldNeuregelungAb
                ? 'GdB 100, oder schwerbehindert und zugleich pflegebedürftig mit häuslicher, '
                    'teilstationärer oder Kurzzeitpflege'
                : 'GdB 100 oder mindestens Pflegegrad 3',
            hilfeZeilen: 4,
          ),
          _betragsfeld(
            _unterhalt,
            'Gezahlter Unterhalt im Jahr',
            hilfe: 'an Personen außerhalb des Haushalts',
          ),
        ]),
        Formularzeile(felder: [
          _betragsfeld(
            _grundrente,
            'Freibetrag Grundrentenzeiten im Jahr',
            hilfe: '§ 17a WoGG, ab 33 Jahren',
          ),
          const SizedBox(),
        ]),
        Formularzeile(felder: [
          _Namensfeld(
            _sonstige1,
            'Sonstige Einkünfte ${widget.namen.$1} im Jahr',
            hilfe: 'z. B. erhaltener Unterhalt, Elterngeld',
          ),
          _Namensfeld(
            _sonstige2,
            'Sonstige Einkünfte ${widget.namen.$2} im Jahr',
            hilfe: 'soweit nicht Lohn oder Rente',
          ),
        ]),
        Padding(
          padding: const EdgeInsets.only(bottom: Mass.abstand20),
          child: Text(
            _kapitalertraege,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer),
          ),
        ),
        ..._fehlerband,
      ],
    );
  }
}

/// Dialog für Wohnort, Miete und Eigenheim
/// (Figma: „Dialog · Zuschüsse: Wohnung“).
class ZuschussWohnungDialog extends ConsumerStatefulWidget {
  const ZuschussWohnungDialog({super.key, required this.jahr, required this.eingaben});

  /// Das Planjahr. Ab 2027 gilt das Wohngeld mit dem Speichern als geprüft, solange
  /// kein Freibetrag für schwerbehinderte Haushaltsmitglieder eingetragen ist.
  final int jahr;

  /// Die bisherigen Eingaben; ohne gespeicherte Angaben die Vorgaben.
  final Zuschusseingaben eingaben;

  @override
  ConsumerState<ZuschussWohnungDialog> createState() => _ZuschussWohnungDialogState();
}

class _ZuschussWohnungDialogState extends ConsumerState<ZuschussWohnungDialog>
    with _Speichern {
  late String _mietenstufe = geltendeMietenstufe(widget.eingaben.mietenstufe);
  late String _wohnform =
      wohnformen.contains(widget.eingaben.wohnform) ? widget.eingaben.wohnform : wohnformMiete;
  late final _miete = _umschaltbar(widget.eingaben.bruttokaltmiete, Betragseinheit.monat);
  late final _heizkosten = _umschaltbar(widget.eingaben.heizkosten, Betragseinheit.monat);
  late final _wohnflaeche = _betrag(widget.eingaben.wohnflaeche);
  late final _grundsteuer = _umschaltbar(widget.eingaben.grundsteuer, Betragseinheit.jahr);
  late final _zinsen = _umschaltbar(widget.eingaben.zinsen, Betragseinheit.monat);
  late final _tilgung = _umschaltbar(widget.eingaben.tilgung, Betragseinheit.monat);
  late final _verwaltung = _betrag(widget.eingaben.verwaltungskosten);
  late final _nebenkosten = _betrag(widget.eingaben.kalteNebenkosten);

  @override
  void dispose() {
    for (final c in [
      _miete,
      _heizkosten,
      _wohnflaeche,
      _grundsteuer,
      _zinsen,
      _tilgung,
      _verwaltung,
      _nebenkosten,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() => _speichernMit(() async {
        final repository = ref.read(zuschuesseRepositoryProvider);
        final daten = ZuschussangabenCompanion(
          mietenstufe: Value(_mietenstufe),
          wohnform: Value(_wohnform),
          bruttokaltmiete: Value(Betragsfeld.wert(_miete) ?? 0),
          heizkosten: Value(Betragsfeld.wert(_heizkosten) ?? 0),
          wohnflaeche: Value(_zahl(_wohnflaeche)),
          grundsteuer: Value(Betragsfeld.wert(_grundsteuer) ?? 0),
          zinsen: Value(Betragsfeld.wert(_zinsen) ?? 0),
          tilgung: Value(Betragsfeld.wert(_tilgung) ?? 0),
          verwaltungskosten: Value(_zahl(_verwaltung)),
          kalteNebenkosten: Value(_zahl(_nebenkosten)),
        );
        // Mit einem Freibetrag für schwerbehinderte Haushaltsmitglieder ist mehr zu
        // prüfen als die Mietenstufe; das bestätigt nur das Band im Bildschirm.
        final stand = await gespeicherterWohngeldstand(ref);
        final geprueft = widget.jahr >= wohngeldNeuregelungAb &&
            stand.planjahr == widget.jahr &&
            (stand.angaben?.schwerbehinderte ?? 0) == 0;
        await repository.speichereAngaben(daten, geprueftAb: geprueft ? widget.jahr : null);
      });

  @override
  Widget build(BuildContext context) {
    return Dialograhmen(
      titel: 'Wohnung',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichern,
      kinder: [
        const Dialoghinweis(
          'Wohnkosten für Wohngeld und Lastenzuschuss. Läuft ein Kredit für das Eigenheim, '
          'kommen Zinsen und Tilgung von dort.',
        ),
        Formularzeile(felder: [
          _auswahl(
            'Mietenstufe des Wohnorts',
            _mietenstufe,
            [for (final stufe in mietenstufen) (stufe, stufe)],
            (w) => _mietenstufe = w,
            hilfe: widget.jahr < wohngeldNeuregelungAb
                ? 'I bis VII, je Gemeinde'
                : 'I bis VII, je Gemeinde; ab 2027 neu festgelegt – bitte prüfen',
            hilfeZeilen: 2,
          ),
          _auswahl(
            'Wohnsituation',
            _wohnform,
            [for (final form in wohnformen) (form, form)],
            (w) => _wohnform = w,
            hilfe: 'Eigenheim: Lastenzuschuss',
          ),
        ]),
        Formularzeile(felder: [
          _umschaltfeld(
            _miete,
            'Bruttokaltmiete im Monat',
            hilfe: 'ohne Heizung und Warmwasser',
          ),
          _umschaltfeld(
            _heizkosten,
            'Heiz- und Warmwasserkosten im Monat',
            hilfe: 'nur für die Bedarfsprüfungen',
          ),
        ]),
        Padding(
          padding: const EdgeInsets.only(bottom: Mass.abstand16),
          child: Text(
            'Eigenheim',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(color: AppFarben.textPrimaer),
          ),
        ),
        Formularzeile(felder: [
          _betragsfeld(
            _wohnflaeche,
            'Wohnfläche',
            einheit: 'm²',
            hilfe: 'des selbst genutzten Eigenheims',
          ),
          _umschaltfeld(_grundsteuer, 'Grundsteuer im Jahr', hilfe: 'laut Grundsteuerbescheid'),
        ]),
        Formularzeile(felder: [
          _umschaltfeld(
            _zinsen,
            'Zinsen Baufinanzierung im Monat',
            hilfe: 'gilt ohne laufenden Kredit',
          ),
          _umschaltfeld(
            _tilgung,
            'Tilgung Baufinanzierung im Monat',
            hilfe: 'gilt ohne laufenden Kredit',
          ),
        ]),
        Formularzeile(felder: [
          _betragsfeld(_verwaltung, 'Verwaltungskosten im Monat', hilfe: 'z. B. WEG-Verwalter'),
          _betragsfeld(
            _nebenkosten,
            'Kalte Nebenkosten im Monat',
            hilfe: 'Wasser, Müll, Versicherung',
          ),
        ]),
        ..._fehlerband,
      ],
    );
  }
}

/// Dialog für das Wohngeld-Szenario (Figma: „Dialog · Zuschüsse: Szenario“).
class WohngeldSzenarioDialog extends ConsumerStatefulWidget {
  const WohngeldSzenarioDialog({
    super.key,
    required this.eingaben,
    required this.einkommenAusRenten,
  });

  /// Die bisherigen Eingaben; ohne gespeicherte Angaben die Vorgaben.
  final Zuschusseingaben eingaben;

  /// Monatliches Gesamteinkommen, das ohne eigene Angabe aus den Renten gilt.
  final double einkommenAusRenten;

  @override
  ConsumerState<WohngeldSzenarioDialog> createState() => _WohngeldSzenarioDialogState();
}

class _WohngeldSzenarioDialogState extends ConsumerState<WohngeldSzenarioDialog>
    with _Speichern {
  late final _mitglieder = TextEditingController(text: '${widget.eingaben.szenarioMitglieder}');
  late final _einkommen = TextEditingController(
    text: widget.eingaben.szenarioEinkommen == null
        ? ''
        : zahlText(widget.eingaben.szenarioEinkommen!),
  );
  late String _wohnform = wohnformen.contains(widget.eingaben.szenarioWohnform)
      ? widget.eingaben.szenarioWohnform
      : wohnformMiete;

  @override
  void dispose() {
    _mitglieder.dispose();
    _einkommen.dispose();
    super.dispose();
  }

  Future<void> _speichern() => _speichernMit(
        () => ref.read(zuschuesseRepositoryProvider).speichereAngaben(
              ZuschussangabenCompanion(
                szenarioMitglieder: Value(_anzahl(_mitglieder)),
                szenarioWohnform: Value(_wohnform),
                // Leer heißt: aus den Renten rechnen.
                szenarioEinkommen: Value(zahlAusText(_einkommen.text)),
              ),
            ),
      );

  @override
  Widget build(BuildContext context) {
    return Dialograhmen(
      titel: 'Wohngeld-Szenario',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichern,
      kinder: [
        const Dialoghinweis(
          'Eigene Annahmen, zum Beispiel für den Ruhestand: Kind ausgezogen, beide in Rente.',
        ),
        Formularzeile(felder: [
          _anzahlfeld(_mitglieder, 'Haushaltsmitglieder', mindestens: 1, autofocus: true),
          _auswahl(
            'Wohnsituation',
            _wohnform,
            [for (final form in wohnformen) (form, form)],
            (w) => _wohnform = w,
          ),
        ]),
        Formularzeile(felder: [
          _betragsfeld(
            _einkommen,
            'Monatliches Gesamteinkommen',
            hilfe: 'leer: aus den Renten gerechnet (${euro(widget.einkommenAusRenten)})',
          ),
        ]),
        ..._fehlerband,
      ],
    );
  }
}
