/// Paare von Umbuchungen: Welche Buchung auf einem Konto die Gegenbuchung
/// einer anderen ist, oder welche Zahlung auf einen Vertrag das Gegenstück
/// eines Zugangs.
///
/// Die Datei hängt weder von drift noch von der Datenbank ab; wer mit
/// Datenbankzeilen rechnet, übergibt ihre Merkmale als [Paarbuchung] und
/// [Paarzahlung].
library;

import '../../core/excel/datum.dart';
import 'konten.dart';

/// Größter Abstand in Tagen, in dem zwei Seiten ein enges Paar sind. Bei einer
/// Kreditkarte gilt [kartenfensterTage], weil sie den Ausgleich oft erst
/// Tage nach der Abbuchung vom Girokonto bucht; im zweiten Durchgang gilt
/// [weitesFensterTage]. Alle Grenzen gelten einschließlich.
const gegenseitenfensterTage = 5, kartenfensterTage = 10, weitesFensterTage = 31;

/// Der Typ eines Zugangs; die Datei liest bewusst nichts aus lib/data.
const _umbuchungZugang = 'Umbuchung (Zugang)';

/// Eine Buchung, wie die Paarregel sie braucht: [kontoId] ist das Konto der
/// Buchung (eine leere Kontospalte schon übersetzt), [gegenkontoId] ihr
/// Gegenkonto (0 als null), [vorzeichen] +1 oder −1 auf ihrem Konto und [cent]
/// der Betrag ohne Vorzeichen in ganzen Cent.
typedef Paarbuchung = ({int id, int kontoId, int? gegenkontoId, String typ, int vorzeichen,
    DateTime datum, int cent});

/// Eine Zahlung auf einen Vertrag oder Kredit; [zielkontoId] ist das Zielkonto
/// ihres Vertrags, [kreditrate] wahr für jede Zahlung, die an keines der
/// eigenen Konten geht.
typedef Paarzahlung = ({int id, int kontoId, DateTime datum, int cent, bool? zufluss,
    int? zielkontoId, bool kreditrate});

/// Ein Paar: bei zwei Buchungen ist [buchungId] die kleinere id. [weit] ist
/// wahr für ein Paar aus dem zweiten Durchgang.
typedef Umbuchungspaar = ({int buchungId, int andereId, bool andereIstZahlung, bool weit});

/// Die Paare unter [buchungen] und [zahlungen]; [kontoarten] nennt die Art je
/// Konto-id (ein Konto ohne Eintrag ist keine Kreditkarte).
///
/// Der erste Durchgang sucht enge Paare: erst zwei Buchungen auf verschiedenen
/// Konten, deren Gegenkonten einander nennen, mit entgegengesetztem Vorzeichen
/// und gleichem Betrag; dann einen noch freien Zugang mit Gegenkonto G und
/// eine Zahlung auf G, die kein Eingang und keine Kreditrate ist. Der zweite
/// Durchgang sucht dasselbe unter den danach freien Buchungen und Zahlungen
/// mit dem weiten Fenster; eine Zahlung zählt dort nur, wenn ihr Vertrag das
/// Konto des Zugangs als Zielkonto nennt. Weil er erst danach rechnet, steht
/// eine Seite mit engem Gegenstück nie in einem weiten Paar.
///
/// Vergeben wird gierig nach dem kleinsten Abstand, dann nach den ids; keine
/// Buchung und keine Zahlung steht in zwei Paaren. Die Liste ist nach
/// Durchgang, dann nach dieser Reihenfolge geordnet. Buchungs- und
/// Zahlungs-ids dürfen gleich sein; die ids der Buchungen untereinander sind
/// verschieden, ebenso die der Zahlungen.
List<Umbuchungspaar> umbuchungspaare({
  required List<Paarbuchung> buchungen,
  required List<Paarzahlung> zahlungen,
  required Map<int, String> kontoarten,
}) {
  final ergebnis = <Umbuchungspaar>[];
  final vergebeneBuchungen = <int>{};
  final vergebeneZahlungen = <int>{};

  // Buchungen mit Gegenkonto nach (Konto, Gegenkonto, Cent), Zahlungen nach
  // (Konto, Cent): So bleibt die Suche auch bei vielen Buchungen schnell.
  final buchungenNachSchluessel = <(int, int, int), List<Paarbuchung>>{};
  for (final b in buchungen) {
    final gegenkonto = b.gegenkontoId;
    if (gegenkonto == null || gegenkonto == b.kontoId) continue;
    buchungenNachSchluessel.putIfAbsent((b.kontoId, gegenkonto, b.cent), () => []).add(b);
  }
  final zahlungenNachSchluessel = <(int, int), List<Paarzahlung>>{};
  for (final z in zahlungen) {
    zahlungenNachSchluessel.putIfAbsent((z.kontoId, z.cent), () => []).add(z);
  }

  bool kreditkarte(int kontoId) => kontoarten[kontoId] == kontoartKreditkarte;
  int fenster(int kontoA, int kontoB, {required bool weit}) {
    if (weit) return weitesFensterTage;
    return kreditkarte(kontoA) || kreditkarte(kontoB) ? kartenfensterTage : gegenseitenfensterTage;
  }

  int abstand(DateTime a, DateTime b) => tageZwischen(a, b).abs();

  for (final weit in [false, true]) {
    // Zwei Buchungen.
    final paare = <({int abstand, Paarbuchung a, Paarbuchung b})>[];
    for (final a in buchungen) {
      final gegenkonto = a.gegenkontoId;
      if (gegenkonto == null || vergebeneBuchungen.contains(a.id)) continue;
      for (final b in buchungenNachSchluessel[(gegenkonto, a.kontoId, a.cent)] ?? const []) {
        if (b.id <= a.id || vergebeneBuchungen.contains(b.id)) continue;
        if (a.vorzeichen != -b.vorzeichen) continue;
        final tage = abstand(a.datum, b.datum);
        if (tage > fenster(a.kontoId, b.kontoId, weit: weit)) continue;
        paare.add((abstand: tage, a: a, b: b));
      }
    }
    paare.sort((x, y) {
      final t = x.abstand.compareTo(y.abstand);
      if (t != 0) return t;
      final kleiner = x.a.id.compareTo(y.a.id);
      return kleiner != 0 ? kleiner : x.b.id.compareTo(y.b.id);
    });
    for (final p in paare) {
      if (vergebeneBuchungen.contains(p.a.id) || vergebeneBuchungen.contains(p.b.id)) continue;
      vergebeneBuchungen
        ..add(p.a.id)
        ..add(p.b.id);
      ergebnis.add((buchungId: p.a.id, andereId: p.b.id, andereIstZahlung: false, weit: weit));
    }

    // Ein Zugang und eine Zahlung auf sein Gegenkonto.
    final mitZahlung = <({int abstand, Paarbuchung b, Paarzahlung z})>[];
    for (final b in buchungen) {
      final gegenkonto = b.gegenkontoId;
      if (b.typ != _umbuchungZugang || gegenkonto == null || gegenkonto == b.kontoId) continue;
      if (vergebeneBuchungen.contains(b.id)) continue;
      for (final z in zahlungenNachSchluessel[(gegenkonto, b.cent)] ?? const []) {
        if (vergebeneZahlungen.contains(z.id)) continue;
        if (z.zufluss == true || z.kreditrate) continue;
        if (weit && z.zielkontoId != b.kontoId) continue;
        final tage = abstand(b.datum, z.datum);
        if (tage > fenster(b.kontoId, gegenkonto, weit: weit)) continue;
        mitZahlung.add((abstand: tage, b: b, z: z));
      }
    }
    mitZahlung.sort((x, y) {
      final t = x.abstand.compareTo(y.abstand);
      if (t != 0) return t;
      final buchung = x.b.id.compareTo(y.b.id);
      return buchung != 0 ? buchung : x.z.id.compareTo(y.z.id);
    });
    for (final p in mitZahlung) {
      if (vergebeneBuchungen.contains(p.b.id) || vergebeneZahlungen.contains(p.z.id)) continue;
      vergebeneBuchungen.add(p.b.id);
      vergebeneZahlungen.add(p.z.id);
      ergebnis.add((buchungId: p.b.id, andereId: p.z.id, andereIstZahlung: true, weit: weit));
    }
  }
  return ergebnis;
}

// ---------------------------------------------------------------------------
// „Gegenbuchung fehlt“ und die Wege des Dialogs
// ---------------------------------------------------------------------------

const _umbuchungAbgang = 'Umbuchung (Abgang)';
const _ausgabe = 'Ausgabe';
const _einnahme = 'Einnahme';
const _erstattung = 'Erstattung';
const _kategorieUmbuchung = 'Umbuchung';
const _kategorieKreditraten = 'Kreditraten';

/// Eine Buchung, wie „Gegenbuchung fehlt“ und die Wege sie brauchen: wie
/// [Paarbuchung], dazu Kategorie und Beschreibung.
typedef Fehlbuchung = ({int id, int kontoId, int? gegenkontoId, String typ, int vorzeichen,
    DateTime datum, int cent, String kategorie, String text});

/// Eine Zahlung auf einen Vertrag oder Kredit; [zielkontoId] ist das Zielkonto
/// ihres Vertrags (null ohne).
typedef Fehlzahlung = ({int id, int kontoId, DateTime datum, int cent, bool? zufluss,
    String vertrag, int? zielkontoId, bool kreditrate, String text});

/// Ein Konto; [zielkontoWaehlbar] ist wahr für ein offenes Sparkonto mit
/// Anfangsstand, das ein Vertrag als Zielkonto nennen darf.
typedef Fehlkonto = ({int id, String art, DateTime? anfangsstandAm, DateTime? geschlossenAm,
    bool zielkontoWaehlbar});

bool _sparkonto(Map<int, Fehlkonto> konten, int konto) =>
    istSparkonto(konten[konto]?.art ?? '');

/// Das Fenster der Paarregel zwischen zwei Konten; ein unbekanntes Konto ist
/// keine Kreditkarte.
int _fenster(Map<int, Fehlkonto> konten, int kontoA, int kontoB) =>
    konten[kontoA]?.art == kontoartKreditkarte || konten[kontoB]?.art == kontoartKreditkarte
        ? kartenfensterTage
        : gegenseitenfensterTage;

/// Die Buchungen und Zahlungen, die in einem Paar stehen (eng oder weit).
({Set<int> buchungen, Set<int> zahlungen}) _gepaart(List<Umbuchungspaar> paare) {
  final buchungen = <int>{}, zahlungen = <int>{};
  for (final p in paare) {
    buchungen.add(p.buchungId);
    (p.andereIstZahlung ? zahlungen : buchungen).add(p.andereId);
  }
  return (buchungen: buchungen, zahlungen: zahlungen);
}

/// Die ids der Buchungen, denen die Gegenbuchung fehlt, aufsteigend: Ihr
/// Gegenkonto G hat einen Anfangsstand, sie liegen an oder nach dessen Tag,
/// stehen in keinem Paar (eng oder weit), und seit ihrem Tag ist bis
/// [stichtag] mehr Zeit vergangen als das Fenster der Paarregel – so lange
/// darf die Gegenbuchung noch kommen. Das gilt auch für eine Ausgabe mit
/// Gegenkonto (eine Sparrate). Eine Buchung mit ihrem eigenen Konto als
/// Gegenkonto übergeht es wie die Paarregel: Sie hat keine Gegenseite.
List<int> gegenbuchungFehlt({
  required List<Fehlbuchung> buchungen,
  required List<Umbuchungspaar> paare,
  required Map<int, Fehlkonto> konten,
  required DateTime stichtag,
}) {
  final gepaart = _gepaart(paare).buchungen;
  final ergebnis = <int>[];
  for (final b in buchungen) {
    if (b.gegenkontoId == b.kontoId) continue;
    final g = b.gegenkontoId == null ? null : konten[b.gegenkontoId];
    final ab = g?.anfangsstandAm;
    if (g == null || ab == null) continue;
    if (tageZwischen(ab, b.datum) < 0 || gepaart.contains(b.id)) continue;
    if (tageZwischen(b.datum, stichtag) > _fenster(konten, b.kontoId, g.id)) ergebnis.add(b.id);
  }
  return ergebnis..sort();
}

/// Die vier Wege des Dialogs „Gegenbuchung fehlt“, in der Reihenfolge des
/// Dialogs: die Gegenbuchung anlegen, sie vor dem Anfangsstand des
/// Gegenkontos anlegen, das Gegenkonto leeren, mit einer vorhandenen Bewegung
/// verbinden.
enum Gegenbuchungsweg { anlegen, vorAnfangsstand, gegenkontoLeeren, verbinden }

/// Was der Dialog an einer Buchung anbietet. [anlegenAngeboten] ist falsch,
/// wenn das Gegenkonto mehr als [weitesFensterTage] Tage vor der Buchung
/// geschlossen wurde – dort bildete keine Gegenbuchung mehr ein Paar mit ihr.
/// [anlegenDatum] ist das
/// vorbelegte Datum der Gegenbuchung, bei [anlegenAmSchliesstag] der
/// Schließtag des Gegenkontos; [anlegenFragtSparrate]: beim Anlegen ist
/// Sparrate oder Umschichten zu wählen, [anlegenKategorieVorbelegt] ist dann
/// die vorbelegte Kategorie der Sparrate. [vorAnfangsstandDatum] ist der Tag
/// vor dem Anfangsstand des Gegenkontos, [anzahlWeitere] die Zahl der übrigen
/// Buchungen ohne Gegenbuchung, die das Kästchen beim Anlegen miterfasst.
typedef Wegangebot = ({
  bool verbindenAngeboten,
  bool anlegenAngeboten,
  bool vorAnfangsstandAngeboten,
  bool anlegenFragtSparrate,
  String? anlegenKategorieVorbelegt,
  DateTime anlegenDatum,
  bool anlegenAmSchliesstag,
  DateTime? vorAnfangsstandDatum,
  int anzahlWeitere,
});

/// Ob das Anlegen der Gegenbuchung an [b] fragt, ob es eine Sparrate oder ein
/// Umschichten war: [b] ist ein Zugang auf einem Sparkonto, und sein
/// Gegenkonto ist ein bekanntes Konto, aber kein Sparkonto.
bool _anlegenFragtSparrate(Fehlbuchung b, Map<int, Fehlkonto> konten) {
  final g = b.gegenkontoId;
  return b.vorzeichen > 0 &&
      _sparkonto(konten, b.kontoId) &&
      g != null &&
      konten.containsKey(g) &&
      !_sparkonto(konten, g);
}

/// Das Angebot des Dialogs „Gegenbuchung fehlt“ für die Buchung [b]. Der
/// Aufrufer übergibt in [stichworte] nur die Stichwörter mit Ziel
/// Haushaltsbuch; [ausgaben] sind die Ausgabenkategorien.
Wegangebot wege(
  Fehlbuchung b, {
  required List<Fehlbuchung> buchungen,
  required List<Fehlzahlung> zahlungen,
  required List<Umbuchungspaar> paare,
  required Map<int, Fehlkonto> konten,
  required DateTime stichtag,
  required Set<int> abgeschlosseneJahre,
  required List<({int? gegenkontoId, String kategorie})> stichworte,
  required List<String> ausgaben,
}) {
  final g = b.gegenkontoId == null ? null : konten[b.gegenkontoId];
  final anfang = g?.anfangsstandAm;
  final schliesstag = g?.geschlossenAm;
  final amSchliesstag = schliesstag != null && tageZwischen(schliesstag, b.datum) > 0;
  final fragt = _anlegenFragtSparrate(b, konten);
  String? kategorie;
  if (fragt) {
    // Vorbelegt ist die Kategorie nur, wenn die Stichwörter mit dem Sparkonto
    // als Gegenkonto genau eine Ausgabenkategorie nennen.
    final kategorien = {
      for (final s in stichworte)
        if (s.gegenkontoId == b.kontoId &&
            s.kategorie != _kategorieUmbuchung &&
            ausgaben.contains(s.kategorie))
          s.kategorie,
    };
    if (kategorien.length == 1) kategorie = kategorien.single;
  }
  final fehlend =
      gegenbuchungFehlt(buchungen: buchungen, paare: paare, konten: konten, stichtag: stichtag);
  return (
    verbindenAngeboten: verbindbareBewegungen(b,
            buchungen: buchungen,
            zahlungen: zahlungen,
            paare: paare,
            abgeschlosseneJahre: abgeschlosseneJahre)
        .isNotEmpty,
    // Eine Gegenbuchung am Schließtag bildete mehr als 31 Tage vor der
    // Buchung kein Paar mehr; ein späterer Tag geht auf dem Konto nicht.
    anlegenAngeboten: !amSchliesstag || tageZwischen(schliesstag, b.datum) <= weitesFensterTage,
    // Bis 31 Tage nach dem Tag vor dem Anfangsstand kann das Geld schon im
    // Anfangsstand des Gegenkontos stecken.
    vorAnfangsstandAngeboten:
        anfang != null && tageZwischen(plusTage(anfang, -1), b.datum) <= weitesFensterTage,
    anlegenFragtSparrate: fragt,
    anlegenKategorieVorbelegt: kategorie,
    anlegenDatum: amSchliesstag ? nurDatum(schliesstag) : nurDatum(b.datum),
    anlegenAmSchliesstag: amSchliesstag,
    vorAnfangsstandDatum: anfang == null ? null : plusTage(anfang, -1),
    anzahlWeitere: weitereOhneGegenbuchung(b,
            fehlend: fehlend, buchungen: buchungen, konten: konten, sparrate: fragt ? true : null)
        .length,
  );
}

/// Warum ein Datum für die Gegenbuchung auf dem Gegenkonto nicht geht.
enum Datumsfehler { vorAnfangsdatum, nachSchliesstag, zuWeitVonBuchung }

/// Der erste Fehler des Datums [datum] für die Gegenbuchung von [b] auf
/// [gegenkonto]: vor dessen Anfangsstand, nach dessen Schließtag, mehr als 31
/// Tage von der Buchung entfernt; null, wenn das Datum geht.
Datumsfehler? anlegenDatumsfehler(Fehlbuchung b, Fehlkonto gegenkonto, DateTime datum) {
  final anfang = gegenkonto.anfangsstandAm;
  if (anfang != null && tageZwischen(anfang, datum) < 0) return Datumsfehler.vorAnfangsdatum;
  final schliesstag = gegenkonto.geschlossenAm;
  if (schliesstag != null && tageZwischen(schliesstag, datum) > 0) {
    return Datumsfehler.nachSchliesstag;
  }
  if (tageZwischen(b.datum, datum).abs() > weitesFensterTage) return Datumsfehler.zuWeitVonBuchung;
  return null;
}

/// Die übrigen Buchungen aus [fehlend] mit demselben Gegenkonto wie [b], für
/// die das Kästchen beim Anlegen die Gegenbuchung gleich mit anlegt. Ohne
/// [sparrate] (das Anlegen fragt nicht) ohne die, an denen das Anlegen nach
/// der Sparrate fragen würde; mit ihr nur Zugänge auf dem Sparkonto von [b],
/// an denen es ebenso fragt – sie übernehmen dieselbe Antwort.
List<int> weitereOhneGegenbuchung(
  Fehlbuchung b, {
  required List<int> fehlend,
  required List<Fehlbuchung> buchungen,
  required Map<int, Fehlkonto> konten,
  bool? sparrate,
}) {
  final nachId = {for (final x in buchungen) x.id: x};
  return [
    for (final id in fehlend)
      if (id != b.id && nachId[id] != null && nachId[id]!.gegenkontoId == b.gegenkontoId)
        if (sparrate == null
            ? !_anlegenFragtSparrate(nachId[id]!, konten)
            : nachId[id]!.kontoId == b.kontoId && _anlegenFragtSparrate(nachId[id]!, konten))
          id,
  ];
}

/// Eine vorhandene Bewegung auf dem Gegenkonto, mit der eine Buchung ohne
/// Gegenbuchung verbunden werden kann; [abstand] in Tagen.
typedef VerbindbareBewegung = ({bool zahlung, int id, int abstand});

/// Die Bewegungen auf dem Gegenkonto G von [b], die ihre Gegenseite sein
/// können, die nächste zuerst (bei gleichem Abstand Buchungen vor Zahlungen,
/// dann nach id): gleicher Betrag, Gegenrichtung, in keinem Paar, nicht in
/// einem abgeschlossenen Jahr, höchstens 31 Tage entfernt; eine Buchung ohne
/// Gegenkonto, die eine Umbuchung, Ausgabe, Einnahme oder Erstattung ist und
/// keine Kreditrate; eine Zahlung nur, wenn [b] ein Zugang ist, und nur, wenn
/// sie weder ein Eingang noch eine Kreditrate ist.
List<VerbindbareBewegung> verbindbareBewegungen(
  Fehlbuchung b, {
  required List<Fehlbuchung> buchungen,
  required List<Fehlzahlung> zahlungen,
  required List<Umbuchungspaar> paare,
  required Set<int> abgeschlosseneJahre,
}) {
  final g = b.gegenkontoId;
  if (g == null) return const [];
  final gepaart = _gepaart(paare);
  bool passt(int konto, int cent, DateTime datum) =>
      konto == g &&
      cent == b.cent &&
      !abgeschlosseneJahre.contains(datum.year) &&
      tageZwischen(b.datum, datum).abs() <= weitesFensterTage;

  const typen = {_umbuchungAbgang, _umbuchungZugang, _ausgabe, _einnahme, _erstattung};
  final ergebnis = <VerbindbareBewegung>[
    for (final n in buchungen)
      if (n.id != b.id &&
          !gepaart.buchungen.contains(n.id) &&
          passt(n.kontoId, n.cent, n.datum) &&
          n.vorzeichen == -b.vorzeichen &&
          n.gegenkontoId == null &&
          typen.contains(n.typ) &&
          n.kategorie != _kategorieKreditraten)
        (zahlung: false, id: n.id, abstand: tageZwischen(b.datum, n.datum).abs()),
    if (b.vorzeichen > 0)
      for (final p in zahlungen)
        if (!gepaart.zahlungen.contains(p.id) &&
            passt(p.kontoId, p.cent, p.datum) &&
            p.zufluss != true &&
            !p.kreditrate)
          (zahlung: true, id: p.id, abstand: tageZwischen(b.datum, p.datum).abs()),
  ];
  return ergebnis
    ..sort((x, y) {
      final a = x.abstand.compareTo(y.abstand);
      if (a != 0) return a;
      if (x.zahlung != y.zahlung) return x.zahlung ? 1 : -1;
      return x.id.compareTo(y.id);
    });
}

/// Die Bewegung, die der Dialog unter „verbinden“ vorwählt. Steht unter den
/// verbindbaren Bewegungen [bewegungen] genau eine Buchung vom Typ Umbuchung
/// (Abgang oder Zugang), ist sie es: Dann ist das Gegenstück schon als
/// Umbuchung gebucht, nur ohne Gegenkonto, und eine neu angelegte
/// Gegenbuchung stünde doppelt auf dem Konto. Ausgaben, Einnahmen,
/// Erstattungen und Zahlungen zählen dabei nicht mit und verhindern die
/// Vorwahl nicht. Ohne Umbuchung oder mit mehreren ist das Ergebnis null –
/// dann wählt der Nutzer selbst. Den Typ einer Buchung nennt [buchungen].
VerbindbareBewegung? verbindenVorwahl(
  List<VerbindbareBewegung> bewegungen, {
  required List<Fehlbuchung> buchungen,
}) {
  final typen = {for (final x in buchungen) x.id: x.typ};
  final umbuchungen = [
    for (final v in bewegungen)
      if (!v.zahlung && (typen[v.id] == _umbuchungAbgang || typen[v.id] == _umbuchungZugang)) v,
  ];
  return umbuchungen.length == 1 ? umbuchungen.single : null;
}

/// Was beim Verbinden mit einer Bewegung gefragt und angeboten wird:
/// [fragtSparrate], ob Sparrate oder Umschichten zu wählen ist,
/// [sparrateWaehlbar], ob Sparrate geht, [bietetZielkontoKaestchen], ob der
/// Vertrag einer Zahlung sich das Konto als Zielkonto merken kann.
typedef Verbindungsangebot = ({bool fragtSparrate, bool sparrateWaehlbar,
    bool bietetZielkontoKaestchen});

/// Das Angebot beim Verbinden von [b] mit der Bewegung [bewegung]. Gefragt
/// wird an einem Zugang auf einem Sparkonto, wenn die Bewegung eine Ausgabe
/// oder Zahlung ist. Sparrate an einer Zahlung geht nur, wenn danach ein Paar
/// entsteht: [b] ist eine Umbuchung (Zugang), und die Zahlung liegt im
/// Fenster der Paarregel, oder ihr Vertrag nennt das Konto von [b] schon oder
/// kann es sich über das Kästchen merken.
Verbindungsangebot verbindungsangebot(
  Fehlbuchung b,
  VerbindbareBewegung bewegung, {
  required List<Fehlbuchung> buchungen,
  required List<Fehlzahlung> zahlungen,
  required Map<int, Fehlkonto> konten,
}) {
  final kb = b.kontoId;
  final zugangAufSparkonto = b.vorzeichen > 0 && _sparkonto(konten, kb);
  if (!bewegung.zahlung) {
    final n = buchungen.where((x) => x.id == bewegung.id).firstOrNull;
    final fragt = zugangAufSparkonto && n?.typ == _ausgabe;
    return (fragtSparrate: fragt, sparrateWaehlbar: fragt, bietetZielkontoKaestchen: false);
  }
  final p = zahlungen.where((x) => x.id == bewegung.id).firstOrNull;
  // Ein Kredit hat kein Zielkonto; nur ein Vertrag kann es sich merken.
  final kaestchen = p != null &&
      !p.kreditrate &&
      p.vertrag.isNotEmpty &&
      p.zielkontoId == null &&
      (konten[kb]?.zielkontoWaehlbar ?? false);
  // Ein Paar mit einer Zahlung bildet nur ein Zugang als Umbuchung.
  final waehlbar = zugangAufSparkonto &&
      b.typ == _umbuchungZugang &&
      p != null &&
      (tageZwischen(p.datum, b.datum).abs() <= _fenster(konten, p.kontoId, kb) ||
          p.zielkontoId == kb ||
          kaestchen);
  return (
    fragtSparrate: zugangAufSparkonto,
    sparrateWaehlbar: waehlbar,
    bietetZielkontoKaestchen: kaestchen,
  );
}
