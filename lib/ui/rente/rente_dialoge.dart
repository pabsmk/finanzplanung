import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/rente/rentenplanung.dart';
import '../steuer/steuer_anbieter.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';

/// Längste Rentendauer und höchste Rendite, die der Dialog annimmt.
const _maxRentendauer = 60;
const _maxRendite = 20.0;

/// Prüft einen Betrag, der nicht negativ sein darf; leer zählt als 0.
String? _betragPruefen(String? text) {
  if ((text ?? '').trim().isEmpty) return null;
  final zahl = zahlAusText(text ?? '');
  if (zahl == null) return 'Bitte eine Zahl angeben';
  return zahl < 0 ? 'Der Wert darf nicht negativ sein' : null;
}

/// Dialog für die Annahmen zur Versorgungslücke einer Person
/// (Figma: „Dialog · Versorgungslücke bearbeiten“).
class VersorgungslueckeDialog extends ConsumerStatefulWidget {
  const VersorgungslueckeDialog({
    super.key,
    required this.person,
    required this.name,
    required this.eingaben,
  });

  /// Rolle der Person: `Person 1` oder `Person 2`.
  final String person;

  /// Anzeigename der Person.
  final String name;

  /// Die bisherigen Eingaben; ohne gespeicherte Angaben die Vorgaben.
  final Renteneingaben eingaben;

  @override
  ConsumerState<VersorgungslueckeDialog> createState() => _VersorgungslueckeDialogState();
}

class _VersorgungslueckeDialogState extends ConsumerState<VersorgungslueckeDialog> {
  final _formular = GlobalKey<FormState>();
  late final _wunsch = _betrag(widget.eingaben.wunscheinkommen);
  late final _angespart = _betrag(widget.eingaben.angespart);
  late final _dauer = TextEditingController(text: '${widget.eingaben.rentendauerJahre}');
  late final _rendite = TextEditingController(text: zahlKurz(widget.eingaben.rendite * 100));
  bool _speichert = false;

  /// Ein Betrag als Feldinhalt; 0 bleibt leer.
  static TextEditingController _betrag(double wert) =>
      TextEditingController(text: wert == 0 ? '' : zahlText(wert));

  @override
  void dispose() {
    for (final c in [_wunsch, _angespart, _dauer, _rendite]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    // Nur die Annahmen: Die Renten derselben Zeile bleiben, wie sie sind.
    await ref.read(steuerRepositoryProvider).speichereRentenangaben(RentenangabenCompanion(
          person: Value(widget.person),
          wunscheinkommen: Value(zahlAusText(_wunsch.text) ?? 0),
          rentendauerJahre: Value(int.parse(_dauer.text.trim())),
          rendite: Value(zahlAusText(_rendite.text)! / 100),
          angespart: Value(zahlAusText(_angespart.text) ?? 0),
        ));
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    const dezimal = TextInputType.numberWithOptions(decimal: true);
    return Dialograhmen(
      titel: 'Versorgungslücke ${widget.name}',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichert ? null : _speichern,
      kinder: [
        const Dialoghinweis(
          'Annahmen zur Versorgungslücke – gemessen an der Rente netto vor Steuern.',
        ),
        Formularzeile(felder: [
          TextFormField(
            controller: _wunsch,
            autofocus: true,
            keyboardType: dezimal,
            decoration: const InputDecoration(
              labelText: 'Wunscheinkommen im Alter',
              suffixText: '€',
              helperText: 'im Monat, etwa 70–80 % vom Netto',
            ),
            validator: _betragPruefen,
          ),
          TextFormField(
            controller: _angespart,
            keyboardType: dezimal,
            decoration: const InputDecoration(
              labelText: 'Bereits angespart',
              suffixText: '€',
              helperText: 'Wert heute, z. B. Depot oder Riester',
            ),
            validator: _betragPruefen,
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _dauer,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Rentendauer',
              suffixText: 'Jahre',
              helperText: 'Planungshorizont',
            ),
            validator: (text) {
              final jahre = int.tryParse((text ?? '').trim());
              return jahre == null || jahre < 1 || jahre > _maxRentendauer
                  ? 'Ganze Zahl von 1 bis $_maxRentendauer'
                  : null;
            },
          ),
          TextFormField(
            controller: _rendite,
            keyboardType: dezimal,
            decoration: const InputDecoration(
              labelText: 'Rendite pro Jahr',
              suffixText: '%',
              helperText: 'Anspar- und Entnahmephase',
            ),
            validator: (text) {
              final rendite = zahlAusText(text ?? '');
              return rendite == null || rendite < 0 || rendite > _maxRendite
                  ? 'Zahl von 0 bis ${zahlKurz(_maxRendite)}'
                  : null;
            },
          ),
        ]),
      ],
    );
  }
}
