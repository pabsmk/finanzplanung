import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/kontoimport/kontoauszug.dart';
import '../../domain/kontoimport/kontoimport.dart';
import '../design/tokens.dart';
import '../widgets/datentabelle.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import 'kontoimport_anbieter.dart';

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// So viele Buchungen zeigt die Vorschau.
const _vorschauzeilen = 3;

String _umsaetze(int n) => n == 1 ? '1 Umsatz' : '$n Umsätze';

/// Dialog nach der Wahl einer CSV-Datei: zeigt, was erkannt wurde, lässt die
/// Spalten zuordnen und nimmt die Buchungen in die Importliste auf
/// (Figma: „Dialog · Kontoauszug einlesen“).
class KontoauszugDialog extends ConsumerStatefulWidget {
  const KontoauszugDialog({
    super.key,
    required this.dateiname,
    required this.auszug,
    required this.vorhanden,
  });

  final String dateiname;
  final Kontoauszug auszug;

  /// Was schon in der Importliste steht – es wird nicht doppelt aufgenommen.
  final List<Umsatz> vorhanden;

  @override
  ConsumerState<KontoauszugDialog> createState() => _KontoauszugDialogState();
}

class _KontoauszugDialogState extends ConsumerState<KontoauszugDialog> {
  final _formular = GlobalKey<FormState>();
  late Spaltenzuordnung _zuordnung = widget.auszug.vorschlag;
  bool _speichert = false;

  Future<void> _einlesen(List<Umsatz> neu) async {
    setState(() => _speichert = true);
    await ref.read(kontoimportRepositoryProvider).einlesen([
      for (final u in neu)
        ImportzeilenCompanion.insert(
          buchungstag: u.buchungstag,
          verwendungszweck: u.text,
          betrag: u.betrag,
        ),
    ]);
    // Die Ansicht meldet, wie viele Umsätze dazugekommen sind.
    if (mounted) Navigator.of(context).pop(neu.length);
  }

  /// Auswahl einer Spalte der Datei; [leer] erlaubt „keine Spalte“ (Wert -1).
  Widget _spalte(String bezeichnung, int? wert, ValueChanged<int> onChanged,
      {bool leer = false, String? hilfe}) {
    return DropdownButtonFormField<int>(
      isExpanded: true,
      icon: _pfeil,
      initialValue: wert ?? -1,
      decoration: InputDecoration(labelText: bezeichnung, helperText: hilfe),
      items: [
        if (leer) const DropdownMenuItem(value: -1, child: Text('–')),
        for (final (i, name) in widget.auszug.spalten.indexed)
          DropdownMenuItem(
            value: i,
            child: Text(name.isEmpty ? 'Spalte ${i + 1}' : name, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (i) {
        if (i != null) setState(() => onChanged(i));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final ergebnis = widget.auszug.umsaetze(_zuordnung);
    final gelesen = ergebnis.umsaetze;
    final neu = neueUmsaetze(gelesen, widget.vorhanden);
    final schonDa = gelesen.length - neu.length;

    final tage = [for (final u in gelesen) u.buchungstag]..sort();
    final ueberblick = gelesen.isEmpty
        ? 'Mit dieser Zuordnung ist keine Buchung lesbar.'
        : '${_umsaetze(gelesen.length)} vom ${datumText(tage.first)} bis '
            '${datumText(tage.last)}. Stimmt die Zuordnung der Spalten?';
    final hinweise = [
      if (ergebnis.uebersprungen > 0)
        ergebnis.uebersprungen == 1
            ? 'Eine Zeile ohne Datum oder Betrag wird übersprungen.'
            : '${ergebnis.uebersprungen} Zeilen ohne Datum oder Betrag werden übersprungen.',
      if (schonDa > 0)
        schonDa == 1
            ? 'Ein Umsatz steht schon in der Importliste und kommt nicht doppelt hinein.'
            : '$schonDa Umsätze stehen schon in der Importliste und kommen nicht doppelt hinein.',
    ];

    return Dialograhmen(
      titel: 'Kontoauszug einlesen',
      formular: _formular,
      breite: 608,
      speichernText: '${_umsaetze(neu.length)} einlesen',
      onSpeichern: _speichert || neu.isEmpty ? null : () => _einlesen(neu),
      // Einlesen schreibt alle Umsätze der Datei auf einmal in die Importliste.
      enterSpeichert: false,
      kinder: [
        Dialoghinweis('„${widget.dateiname}“: $ueberblick'),
        Formularzeile(felder: [
          _spalte(
            'Buchungstag',
            _zuordnung.datum,
            (i) => _zuordnung = _zuordnung.mit(datum: i),
          ),
          _spalte(
            'Betrag',
            _zuordnung.betrag,
            (i) => _zuordnung = _zuordnung.mit(betrag: i),
          ),
        ]),
        Formularzeile(felder: [
          _spalte(
            'Empfänger',
            _zuordnung.empfaenger,
            (i) => _zuordnung = _zuordnung.mit(empfaenger: i),
            leer: true,
            hilfe: 'Name des Gegenübers',
          ),
          _spalte(
            'Verwendungszweck',
            _zuordnung.zweck,
            (i) => _zuordnung = _zuordnung.mit(zweck: i),
            leer: true,
            hilfe: 'zusammen der Text der Buchung',
          ),
        ]),
        if (gelesen.isNotEmpty)
          Datentabelle(
            rollend: false,
            zeilenhoehe: 44,
            mindestbreite: 480,
            spalten: const [
              Tabellenspalte('Buchungstag', breite: 92),
              Tabellenspalte('Verwendungszweck / Empfänger'),
              Tabellenspalte('Betrag', breite: 110, rechts: true),
            ],
            zeilen: gelesen.length < _vorschauzeilen ? gelesen.length : _vorschauzeilen,
            zellen: (context, i) {
              final u = gelesen[i];
              return [
                Text(
                  datumText(u.buchungstag),
                  style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                ),
                Text(
                  u.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer),
                ),
                Text(
                  euroMitVorzeichen(u.betrag),
                  style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
                ),
              ];
            },
          ),
        const SizedBox(height: Mass.abstand20),
        Dialoghinweis(
          hinweise.isEmpty
              ? 'Zeilen ohne Datum oder Betrag werden übersprungen. Was schon in der Importliste '
                  'steht, kommt nicht doppelt hinein.'
              : hinweise.join(' '),
        ),
      ],
    );
  }
}
