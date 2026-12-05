import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Eine vom Nutzer gewählte Datei.
typedef Datei = ({String name, List<int> bytes});

/// Öffnet den Datei-Dialog von Windows für einen Kontoauszug im CSV-Format.
/// `null`, wenn der Nutzer abbricht. Die Datei wird nur gelesen.
Future<Datei?> waehleCsvDatei() async {
  final datei = await FilePicker.pickFile(
    dialogTitle: 'Kontoauszug wählen',
    type: FileType.custom,
    allowedExtensions: const ['csv', 'txt'],
  );
  if (datei == null) return null;
  return (name: datei.name, bytes: await datei.readAsBytes());
}

/// Die Dateiauswahl des Kontoimports. Tests ersetzen den Dialog des
/// Betriebssystems durch eine feste Datei.
final dateiwahlProvider = Provider<Future<Datei?> Function()>((ref) => waehleCsvDatei);
