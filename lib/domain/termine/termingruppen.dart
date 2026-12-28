import 'termine.dart';

/// Gruppen von Terminen, für die sich der Vorlauf der Erinnerungen wählen
/// lässt. Die Reihenfolge gilt im Dialog und beim Speichern der Wahl.
enum Termingruppe {
  kuendigungen('kuendigungen', 'Kündigungen', 'Fristen und Sonderkündigungen'),
  vertraege('vertraege', 'Vertragsende und Beiträge', 'Vertrag endet, Beitrag fällig'),
  preise('preise', 'Preise', 'Preisgarantie, Preiswechsel'),
  ablesungen('ablesungen', 'Ablesungen und Vorräte', 'Zählerstände, Nachbestellen'),
  kredite('kredite', 'Kredite und Baufinanzierung', 'Letzte Rate, Zinsbindung'),
  steuer('steuer', 'Steuer und Nebenkosten', 'Erklärung, Vorauszahlung, Bescheid'),
  einnahmenAusgaben(
    'einnahmen_ausgaben',
    'Einnahmen und Ausgaben',
    'Zahltage, Sparziele, Weiteranträge',
  ),
  eigene('eigene', 'Eigene Termine', 'Alles, was du selbst einträgst');

  const Termingruppe(this.schluessel, this.titel, this.inhalt);

  /// Name im gespeicherten Einstellungswert; unabhängig vom Namen im Code,
  /// damit sich dieser umbenennen lässt.
  final String schluessel;

  /// Feldname im Dialog.
  final String titel;

  /// Hilfszeile unter dem Feld, einzeilig.
  final String inhalt;
}

/// Zu welcher Gruppe eine Terminart gehört. Ohne Platzhalterzweig: Eine neue
/// Art übersetzt erst, wenn sie hier steht.
Termingruppe gruppeVon(Terminart art) => switch (art) {
      Terminart.kuendigungsfrist ||
      Terminart.sonderkuendigungVertrag ||
      Terminart.sonderkuendigungZaehler =>
        Termingruppe.kuendigungen,
      Terminart.vertragsende || Terminart.beitragFaellig => Termingruppe.vertraege,
      // Die Ablesung am Preiswechsel gehört zum Preis: Wer die regelmäßigen
      // Ablesungen stumm schaltet, soll diese einmalige nicht verpassen.
      Terminart.preisgarantie || Terminart.ablesungZumPreiswechsel => Termingruppe.preise,
      Terminart.zaehlerablesung ||
      Terminart.bestandsablesung ||
      Terminart.nachbestellen ||
      Terminart.vorratAufgebraucht ||
      Terminart.abrechnungsjahrEndet ||
      Terminart.jahresrechnungErwartet =>
        Termingruppe.ablesungen,
      Terminart.letzteRate ||
      Terminart.endeZinsbindung ||
      Terminart.forwardDarlehen =>
        Termingruppe.kredite,
      Terminart.steuererklaerung ||
      Terminart.bescheidPruefen ||
      Terminart.steuernachzahlung ||
      Terminart.steuervorauszahlung ||
      Terminart.einwendungsfrist ||
      Terminart.abrechnungszugang ||
      Terminart.beschlussPruefen =>
        Termingruppe.steuer,
      Terminart.einnahmeFaellig ||
      Terminart.ausgabeFaellig ||
      Terminart.einnahmeEndet ||
      Terminart.ausgabeEndet ||
      Terminart.abrechnung ||
      Terminart.sparziel ||
      Terminart.weiterantrag =>
        Termingruppe.einnahmenAusgaben,
      Terminart.eigener => Termingruppe.eigene,
    };

extension TermineintragGruppe on Termineintrag {
  /// `null` bei Einträgen ohne Art: Für sie gilt immer der Vorlauf für alle.
  Termingruppe? get gruppe => switch (art) {
        null => null,
        final a => gruppeVon(a),
      };
}

/// Längster Vorlauf in Tagen, für alle wie je Gruppe; länger gilt beim Lesen
/// als kaputt.
const hoechsterVorlauf = 365;

/// Eigene Wahl einer Gruppe: ein Vorlauf in Tagen oder „nicht erinnern“.
final class Gruppenwahl {
  const Gruppenwahl.vorlauf(int this.tage)
      : assert(tage >= 0 && tage <= hoechsterVorlauf);

  const Gruppenwahl.nichtErinnern() : tage = null;

  /// Tage vor dem Termin, 0: nur am Tag selbst; `null`: weder vorab noch am
  /// Tag selbst erinnern.
  final int? tage;

  bool get nichtErinnern => tage == null;

  // Die Auswahlfelder des Dialogs vergleichen ihre Werte.
  @override
  bool operator ==(Object other) => other is Gruppenwahl && other.tage == tage;

  @override
  int get hashCode => tage.hashCode;

  @override
  String toString() =>
      nichtErinnern ? 'Gruppenwahl.nichtErinnern()' : 'Gruppenwahl.vorlauf($tage)';
}

/// Wert einer Gruppe, die nicht erinnert werden soll.
const _aus = 'aus';

/// Nur reine Dezimalzahlen: kein Vorzeichen, kein Komma, keine Hexschreibweise.
final _tageMuster = RegExp(r'^[0-9]{1,3}$');

/// Liest den Einstellungswert, z. B. „kuendigungen=30;eigene=aus“. Unbekannte
/// Gruppen und kaputte Angaben werden übergangen – die Gruppe gilt dann als
/// ohne eigene Wahl; bei doppelter Gruppe gilt die letzte gültige Angabe.
/// Wirft nie: Der Wert kann aus einer bearbeiteten Datei oder einer neueren
/// Version stammen.
Map<Termingruppe, Gruppenwahl> lieseGruppenwahl(String text) {
  final gruppen = {for (final g in Termingruppe.values) g.schluessel: g};
  final wahl = <Termingruppe, Gruppenwahl>{};
  for (final stueck in text.split(';')) {
    final trenner = stueck.indexOf('=');
    if (trenner < 0) continue;
    final gruppe = gruppen[stueck.substring(0, trenner).trim().toLowerCase()];
    if (gruppe == null) continue;
    final angabe = stueck.substring(trenner + 1).trim().toLowerCase();
    if (angabe == _aus) {
      wahl[gruppe] = const Gruppenwahl.nichtErinnern();
    } else if (_tageMuster.hasMatch(angabe)) {
      final tage = int.parse(angabe);
      if (tage <= hoechsterVorlauf) wahl[gruppe] = Gruppenwahl.vorlauf(tage);
    }
  }
  return wahl;
}

/// Schreibt nur die Gruppen mit eigener Wahl, in der Reihenfolge der Gruppen
/// und ohne Leerzeichen; ohne eigene Wahl ''.
String schreibeGruppenwahl(Map<Termingruppe, Gruppenwahl> wahl) => [
      for (final g in Termingruppe.values)
        if (wahl[g] case final w?) '${g.schluessel}=${w.tage ?? _aus}',
    ].join(';');
