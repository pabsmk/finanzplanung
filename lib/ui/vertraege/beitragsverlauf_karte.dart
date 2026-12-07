import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/excel/datum.dart';
import '../../data/db/datenbank.dart';
import '../../domain/verlauf/verlauf.dart';
import '../jahresabschluss/jahresabschluss_anbieter.dart' show archivjahreProvider;
import '../widgets/verlaufskarte.dart';
import '../widgets/verlaufsstand_dialog.dart';
import '../widgets/verlaufstexte.dart';
import 'vertraege_anbieter.dart';

const _kennzeichenText = 'Erhöhung durch den Anbieter';

/// Der Beitragsverlauf eines Vertrags in der Vertragsansicht: der Beitrag ab
/// Beginn und jede Beitragsänderung, mit Anlegen, Ändern und Löschen einer
/// Änderung. Die Karte rechnet mit den gespeicherten Werten des Vertrags und
/// bekommt sie fertig; Änderungen speichert sie sofort.
class BeitragsverlaufKarte extends ConsumerWidget {
  const BeitragsverlaufKarte({super.key, required this.vertrag, this.onAusgangswert});

  final VertragMitStand vertrag;

  /// Antippen der Zeile „ab Beginn“: Der Beitrag ab Beginn ändert sich im
  /// Vertragsdialog.
  final VoidCallback? onAusgangswert;

  /// Öffnet den Dialog für eine Beitragsänderung: ohne [stand] zum Anlegen,
  /// sonst zum Ändern oder Löschen dieser Änderung.
  Future<void> _standOeffnen(BuildContext context, WidgetRef ref, [Stand<double>? stand]) async {
    final repo = ref.read(vertraegeRepositoryProvider);
    final v = vertrag;
    final id = v.vertrag.id;
    final name = v.vertrag.name;
    var fehlt = false;
    await showDialog<bool>(
      context: context,
      builder: (_) => VerlaufsstandDialog(
        zerlegung: v.lauf.zerlegung,
        bisher: stand,
        wort: 'Beitrag',
        hinweis: '„$name“ bekommt ab dem Monat des Datums einen neuen Beitrag. Die Monate '
            'davor zählen weiter mit dem bisherigen Beitrag.',
        bisherZusatz: v.vertrag.intervall,
        archivjahre: [
          for (final j in ref.read(archivjahreProvider).value ?? const <JahrZeile>[]) j.jahr,
        ],
        kennzeichenText: _kennzeichenText,
        kennzeichenHilfe: 'Dann erinnert dich die App an das Sonderkündigungsrecht.',
        kennzeichenVorgabe: stand != null &&
            v.beitraege.any((b) =>
                nurDatum(b.gueltigAb) == nurDatum(stand.gueltigAb) && b.erhoehungDurchAnbieter),
        onSpeichern: (e) async {
          try {
            await repo.beitragSpeichern(
              id,
              gueltigAb: e.gueltigAb,
              betrag: e.betrag,
              erhoehungDurchAnbieter: e.kennzeichen,
              bisherAb: e.bisherAb,
            );
          } on StateError {
            // Der Vertrag wurde unterdessen gelöscht; der Dialog schließt, und
            // die Karte sagt es danach.
            fehlt = true;
          }
        },
        onLoeschen: stand == null ? null : () => repo.beitragLoeschen(id, stand.gueltigAb),
      ),
    );
    if (fehlt && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Den Vertrag „$name“ gibt es nicht mehr.')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Hält die abgeschlossenen Jahre bereit, damit der Dialog sie beim Öffnen
    // schon kennt.
    ref.watch(archivjahreProvider);
    final v = vertrag;
    return Verlaufskarte(
      titel: 'Beitragsverlauf',
      zerlegung: v.lauf.zerlegung,
      aktionText: aenderungAktion('Beitrag'),
      gekennzeichnet: {
        for (final b in v.beitraege)
          if (b.erhoehungDurchAnbieter) nurDatum(b.gueltigAb),
      },
      kennzeichenText: _kennzeichenText,
      hinweisbreite: 320,
      onNeu: () => _standOeffnen(context, ref),
      onStand: (stand) => _standOeffnen(context, ref, stand),
      onAusgangswert: onAusgangswert,
    );
  }
}
