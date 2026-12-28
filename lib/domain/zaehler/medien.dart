import 'preise.dart';

/// Was für ein Medium üblich ist – der Vorschlag für neue Zähler und Vorräte.
/// Alles lässt sich danach ändern.
class Mediumvorgabe {
  const Mediumvorgabe({
    this.einheit = '',
    this.abrechnungseinheit = '',
    this.preisInCent = false,
    this.istVorrat = false,
    this.faktor = 1,
    this.bestandteile = _arbeitUndGrund,
  });

  /// Einheit des Zählerstands oder des Bestands.
  final String einheit;

  /// Einheit, in der abgerechnet wird, wenn sie von [einheit] abweicht.
  final String abrechnungseinheit;

  /// Ob der Preis je Einheit üblicherweise in Cent genannt wird.
  final bool preisInCent;

  /// Brennstoff, der geliefert und gelagert wird.
  final bool istVorrat;

  /// Übliche Abrechnungseinheiten je Zählereinheit – nur ein Anhaltswert,
  /// der genaue steht auf der Abrechnung.
  final double faktor;

  /// Bezeichnung und Berechnung der üblichen Preisbestandteile.
  final List<(String, Preisart)> bestandteile;
}

const _arbeitUndGrund = [('Arbeitspreis', Preisart.jeEinheit), ('Grundpreis', Preisart.jeMonat)];

/// Fern- und Nahwärme: neben Arbeits- und Grundpreis meist ein Leistungs-
/// und ein Messpreis, alle im Jahr.
const _waerme = [
  ('Arbeitspreis', Preisart.jeEinheit),
  ('Grundpreis', Preisart.jeJahr),
  ('Leistungspreis', Preisart.jeJahr),
  ('Messpreis', Preisart.jeJahr),
];

/// Die Medien zur Auswahl mit ihren Vorgaben, in der Reihenfolge der Liste.
const medienvorgaben = <String, Mediumvorgabe>{
  'Strom': Mediumvorgabe(einheit: 'kWh', preisInCent: true),
  'Wasser': Mediumvorgabe(
    einheit: 'm³',
    bestandteile: [
      ('Trinkwasser', Preisart.jeEinheit),
      ('Abwasser', Preisart.jeEinheit),
      ('Grundpreis', Preisart.jeJahr),
    ],
  ),
  'Gas': Mediumvorgabe(
    einheit: 'm³',
    abrechnungseinheit: 'kWh',
    preisInCent: true,
    faktor: 10,
  ),
  'Fernwärme': Mediumvorgabe(einheit: 'kWh', preisInCent: true, bestandteile: _waerme),
  'Nahwärme': Mediumvorgabe(einheit: 'kWh', preisInCent: true, bestandteile: _waerme),
  'Heizung / Wärme': Mediumvorgabe(einheit: 'kWh'),
  'Heizöl': Mediumvorgabe(einheit: 'l', istVorrat: true, bestandteile: []),
  'Flüssiggas': Mediumvorgabe(einheit: 'l', istVorrat: true, bestandteile: []),
  'Pellets': Mediumvorgabe(einheit: 'kg', istVorrat: true, bestandteile: []),
  'Brennholz': Mediumvorgabe(einheit: 'rm', istVorrat: true, bestandteile: []),
  'Kohle / Briketts': Mediumvorgabe(einheit: 'kg', istVorrat: true, bestandteile: []),
  'Sonstiges': Mediumvorgabe(),
};

/// Die Vorgabe eines Mediums; ein unbekanntes gilt als gewöhnlicher Zähler.
Mediumvorgabe vorgabeFuer(String medium) => medienvorgaben[medium] ?? const Mediumvorgabe();

/// Ob für [medium] die Rechnungsfrist für Strom und Gas gilt. „Flüssiggas“ ist
/// ein eigenes Medium und gehört nicht dazu.
bool istStromOderGas(String medium) => medium == 'Strom' || medium == 'Gas';
