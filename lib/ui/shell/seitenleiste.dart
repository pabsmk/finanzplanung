import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import 'modul.dart';

/// Hauptnavigation nach dem Figma-Baustein „Seitenleiste“: Module nach Thema
/// gruppiert, Einstellungen am unteren Rand.
class Seitenleiste extends StatelessWidget {
  const Seitenleiste({super.key, required this.aktiv, required this.onAuswahl});

  final Modul aktiv;
  final ValueChanged<Modul> onAuswahl;

  @override
  Widget build(BuildContext context) {
    final gruppen = Modulgruppe.values.where((g) => g != Modulgruppe.system);
    return Container(
      width: Mass.seitenleisteBreite,
      color: AppFarben.seitenleisteHintergrund,
      padding: const EdgeInsets.all(Mass.abstand16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Marke(),
          Expanded(
            child: ListView(
              children: [
                for (final gruppe in gruppen) ...[
                  _Gruppentitel(gruppe.titel),
                  for (final modul in Modul.values.where((m) => m.gruppe == gruppe))
                    _NavEintrag(
                      modul: modul,
                      aktiv: modul == aktiv,
                      onTap: () => onAuswahl(modul),
                    ),
                ],
              ],
            ),
          ),
          for (final modul in Modul.values.where((m) => m.gruppe == Modulgruppe.system))
            _NavEintrag(modul: modul, aktiv: modul == aktiv, onTap: () => onAuswahl(modul)),
        ],
      ),
    );
  }
}

class _Marke extends StatelessWidget {
  const _Marke();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: Mass.abstand8, top: Mass.abstand4, bottom: Mass.abstand12),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: AppFarben.primaerContainer,
              borderRadius: BorderRadius.circular(Mass.radiusKlein),
            ),
            child: const Icon(Icons.bar_chart, size: 20, color: AppFarben.aufPrimaerContainer),
          ),
          const SizedBox(width: Mass.abstand12),
          Expanded(
            child: Text(
              'Finanzplanung',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(color: AppFarben.seitenleisteText),
            ),
          ),
        ],
      ),
    );
  }
}

class _Gruppentitel extends StatelessWidget {
  const _Gruppentitel(this.titel);

  final String titel;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: Mass.abstand12, top: Mass.abstand12, bottom: Mass.abstand4),
      child: Text(
        titel.toUpperCase(),
        style: Theme.of(context)
            .textTheme
            .labelSmall
            ?.copyWith(color: AppFarben.seitenleisteTextGedaempft),
      ),
    );
  }
}

/// Figma-Baustein „Nav-Eintrag“ mit den Zuständen Standard und Aktiv.
class _NavEintrag extends StatelessWidget {
  const _NavEintrag({required this.modul, required this.aktiv, required this.onTap});

  final Modul modul;
  final bool aktiv;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textfarbe = aktiv ? AppFarben.seitenleisteAktivText : AppFarben.seitenleisteText;
    final iconDeckkraft = aktiv ? 1.0 : 0.85;
    final form = RoundedRectangleBorder(borderRadius: BorderRadius.circular(Mass.radiusKlein));

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: aktiv ? AppFarben.seitenleisteAktiv : Colors.transparent,
        shape: form,
        child: InkWell(
          onTap: onTap,
          customBorder: form,
          hoverColor: AppFarben.seitenleisteText.withValues(alpha: 0.06),
          child: SizedBox(
            height: 36,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Mass.abstand12),
              child: Row(
                children: [
                  Icon(
                    modul.icon,
                    size: 20,
                    color: (aktiv ? AppFarben.seitenleisteAktivText : AppFarben.seitenleisteText)
                        .withValues(alpha: iconDeckkraft),
                  ),
                  const SizedBox(width: Mass.abstand12),
                  Expanded(
                    child: Text(
                      modul.titel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(color: textfarbe),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
