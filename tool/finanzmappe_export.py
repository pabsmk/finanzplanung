"""Liest die Original-Finanzmappe und erzeugt daraus

  * test/fixtures/finanzmappe.json   – alle Excel-Tabellen mit Eingaben UND den von Excel
                                       berechneten Spalten (Sollwerte für die Tests)
  * lib/data/seed/steuerparameter_2026.dart – Steuer-/Sozialparameter (Stand der Mappe)
  * lib/data/seed/listen.dart        – Auswahllisten aus dem Blatt Einstellungen
  * lib/data/seed/steuerlisten.dart  – Steuerkategorien und Besteuerungsanteile der Rente
  * lib/data/seed/wohngeldtabellen.dart – Höchstbeträge und Rechenwerte des Wohngelds
  * lib/data/seed/versicherungen.dart – Bedarfsliste des Versicherungschecks
  * lib/data/seed/stichworte.dart    – Startliste der Stichwörter des Kontoimports

Aufruf (im Projektordner):  python tool/finanzmappe_export.py "Finanzplaner 2026.xlsx"

Die berechneten Werte gelten für den Stichtag, zu dem die Mappe zuletzt in Excel
gespeichert wurde (Einstellungen!C4 = HEUTE()); er steht als "stichtag" in der JSON-Datei.
"""
import datetime
import json
import re
import sys
import warnings
from pathlib import Path

from openpyxl import load_workbook
from openpyxl.utils import range_boundaries

warnings.simplefilter("ignore")
ROOT = Path(__file__).resolve().parent.parent
src = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "Finanzplaner 2026.xlsx"

wb = load_workbook(src)
wv = load_workbook(src, data_only=True)


def conv(v):
    if isinstance(v, datetime.datetime):
        return v.date().isoformat() if v.time() == datetime.time(0) else v.isoformat()
    if isinstance(v, (datetime.date, datetime.time)):
        return v.isoformat()
    return v


def formeltext(v):
    return v if isinstance(v, str) else getattr(v, "text", str(v))


tabellen = {}
for ws in wb.worksheets:
    wsv = wv[ws.title]
    for name in ws.tables.keys():
        ref = ws.tables[name].ref
        c0, r0, c1, r1 = range_boundaries(ref)
        kopf = [ws.cell(r0, c).value for c in range(c0, c1 + 1)]
        zeilen, formeln = [], {}
        for r in range(r0 + 1, r1 + 1):
            zeile = {}
            for i, c in enumerate(range(c0, c1 + 1)):
                zelle = ws.cell(r, c)
                zeile[kopf[i]] = conv(wsv.cell(r, c).value)
                if zelle.data_type == "f" and kopf[i] not in formeln:
                    formeln[kopf[i]] = formeltext(zelle.value)
            if any(v is not None for v in zeile.values()):
                zeilen.append(zeile)
        tabellen[name] = {"blatt": ws.title, "spalten": kopf, "formeln": formeln, "zeilen": zeilen}

namen = {}
for n, d in wb.defined_names.items():
    wert = None
    try:
        ziele = list(d.destinations)
        if len(ziele) == 1:
            blatt, bezug = ziele[0]
            bezug = bezug.replace("$", "")
            if ":" not in bezug:
                wert = conv(wv[blatt][bezug].value)
    except Exception:
        pass
    namen[n] = {"bezug": d.attr_text, "wert": wert}

def zellen(blatt, zeile, von, bis):
    return [conv(wv[blatt].cell(zeile, c).value) for c in range(von, bis + 1)]


def gefuellt(blatt, zeile, spalte=2):
    return wv[blatt].cell(zeile, spalte).value not in (None, "")


# Bereiche, die in der Mappe keine Excel-Tabelle sind.
tp = wv["Tilgungsplan"]
spalten_tp = ["nr", "faelligkeit", "anfangssaldo", "zinsen", "planRate", "istRate", "sondertilgung",
              "angesetzteRate", "tilgung", "restschuld", "status"]
tilgungsplan = {
    "kredit": tp["C4"].value,  # der im Blatt gewählte Kredit
    "zeilen": [dict(zip(spalten_tp, zellen("Tilgungsplan", r, 2, 12)))
               for r in range(15, 135) if gefuellt("Tilgungsplan", r)],
    "restschuldHeute": tp["G6"].value,
    "letzteRate": conv(tp["G7"].value),
    "zinsenGesamt": tp["G8"].value,
    "zinsenUrsprungsplan": tp["G9"].value,
    "zinsersparnis": tp["G10"].value,
    "fehlendeRaten": tp["G11"].value,
    # Diagrammdaten: Restschuld laut Ursprungsplan je Monat
    "ursprungsplan": [v for v in (tp.cell(r, 27).value for r in range(15, 135))
                      if isinstance(v, (int, float))],
}
spalten_auf = ["kredit", "anteil1", "anteil2", "rate1", "rate2", "raten1", "raten2", "sonder1",
               "sonder2", "getilgt1", "getilgt2", "ausgleich1", "ausgleich2", "intern1", "intern2",
               "hinweis"]
kreditaufteilung = [dict(zip(spalten_auf, zellen("Kredite", r, 2, 17)))
                    for r in range(15, 20) if gefuellt("Kredite", r)]

# Jahresplan: je Zeile die zwölf Monatswerte (Spalten C..N) und die Jahressumme (O).
jp = wv["Jahresplan"]
zeilen_jp = {6: "einnahmen", 7: "laufendeAusgaben", 8: "vertraege", 9: "kreditraten",
             10: "abrechnungen", 11: "ausgabenGesamt", 12: "saldo", 13: "kontostand",
             16: "istEinnahmen", 17: "istAusgaben", 18: "istSaldo", 19: "abweichungAusgaben"}
jahresplan = {name: {"monate": zellen("Jahresplan", r, 3, 14), "jahr": conv(jp.cell(r, 15).value)}
              for r, name in zeilen_jp.items()}

# Dashboard: monatliche Ausgaben je Kategorie zum Stichtag (Zeilen 16..26) und Summen.
db = wv["Dashboard"]
dashboard_kategorien = {
    "zeilen": [{"kategorie": db.cell(r, 2).value, "ausgaben": db.cell(r, 4).value,
                "vertraege": db.cell(r, 5).value, "gesamt": db.cell(r, 6).value}
               for r in range(16, 27) if db.cell(r, 2).value],
    "kreditraten": db.cell(27, 6).value,
    "summeAusgaben": db.cell(28, 4).value,
    "summeVertraege": db.cell(28, 5).value,
    "summeGesamt": db.cell(28, 6).value,
}

# Dashboard: Kennzahlen (Zeilen 7..12) und Hinweiszähler (Zeilen 77..84).
dashboard = {
    "einnahmenMonat": db["B7"].value,
    "ausgabenMonat": db["E7"].value,
    "kreditratenMonat": db["H7"].value,
    "freiMonat": db["K7"].value,
    "sparzielHinweis": db["K8"].value,
    "sparquote": db["B11"].value,
    "restschuld": db["E11"].value,
    "getilgtHinweis": db["E12"].value,
    "kontostandJahresende": db["H11"].value,
    "vertraegeHandlungsbedarf": db["K11"].value,
    "zahlungshinweise": db["G77"].value,
    "kreditAusgleich": db["G82"].value,
    "termineDringend": db["G84"].value,
}

# Budget: Soll/Ist-Vergleich des Auswertungsmonats (Zeilen 7..19) und Ist je Monat (Zeilen 24..36).
bu = wv["Budget"]
spalten_bu = ["kategorie", "plan", "budget", "ist", "rest", "ausgeschoepft", "status"]
budget = {
    "monat": conv(bu["C4"].value),
    "zeilen": [dict(zip(spalten_bu, zellen("Budget", r, 2, 8))) for r in range(7, 19)],
    "summe": dict(zip(spalten_bu, zellen("Budget", 19, 2, 8))),
    "matrix": [{"kategorie": bu.cell(r, 2).value, "monate": zellen("Budget", r, 3, 14),
                "summe": bu.cell(r, 15).value, "durchschnitt": bu.cell(r, 16).value}
               for r in range(24, 37)],
    # So zeigt das Dashboard das Budget (Zeilen 75 und 76).
    "genutzt": db["G75"].value,
    "ueberBudget": db["G76"].value,
}

# Vermögen: Übersicht (K5..K12), Vermögen nach Art (J15..K22) und Sparplan-Check (Sparziele!Q5..Q10).
vm = wv["Vermögen"]
sz = wv["Sparziele"]
vermoegen = {
    "gesamt": vm["K5"].value,
    "liquide": vm["K6"].value,
    "verbindlichkeiten": vm["K7"].value,
    "netto": vm["K8"].value,
    "notgroschen": vm["K10"].value,
    "notgroschenZiel": vm["K11"].value,
    "reichweite": vm["K12"].value,
    "nachArt": [{"art": vm.cell(r, 10).value, "stand": vm.cell(r, 11).value}
                for r in range(15, 23) if vm.cell(r, 10).value],
    "sparplan": {
        "frei": sz["Q5"].value,
        "geplant": sz["Q6"].value,
        "benoetigt": sz["Q7"].value,
        "verbleibt": sz["Q8"].value,
        "fortschritt": sz["Q10"].value,
    },
}

# Verbrauchsanalyse: Verbrauch (Zeilen 5..10) und Verbrauchskosten (13..18) je Zähler und Monat.
va = wv["Verbrauchsanalyse"]


def va_zeilen(von, bis):
    return [{"zaehler": va.cell(r, 2).value, "monate": zellen("Verbrauchsanalyse", r, 4, 15),
             "summe": va.cell(r, 16).value}
            for r in range(von, bis + 1) if va.cell(r, 2).value]


verbrauchsanalyse = {
    "verbrauch": va_zeilen(5, 10),
    "kosten": va_zeilen(13, 18),
    "summeKosten": {"monate": zellen("Verbrauchsanalyse", 19, 4, 15), "summe": va["P19"].value},
}

# Nebenkosten: Eckdaten (C5..C19) und Ergebnis (C43..C56) der Abrechnung.
nk = wv["Nebenkosten"]
nebenkosten = {
    "eckdaten": {
        "wohnform": nk["C5"].value, "von": conv(nk["C6"].value), "bis": conv(nk["C7"].value),
        "monate": nk["C8"].value, "erhaltenAm": conv(nk["C9"].value),
        "zugangBis": conv(nk["C10"].value), "frist": nk["C11"].value,
        "einwendungenBis": conv(nk["C12"].value), "wohnflaeche": nk["C13"].value,
        "wohnflaecheHaus": nk["C14"].value, "personen": nk["C15"].value,
        "personenHaus": nk["C16"].value, "einheiten": nk["C17"].value,
        "vorauszahlungMonat": nk["C18"].value, "vorauszahlungen": nk["C19"].value,
    },
    "ergebnis": {
        "kostenGesamt": nk["C43"].value, "nichtUmlagefaehig": nk["C44"].value,
        "abrechenbar": nk["C45"].value, "vorauszahlungen": nk["C46"].value,
        "ergebnis": nk["C47"].value, "lautVermieter": nk["C48"].value,
        "proQmMonat": nk["C49"].value, "vergleichswert": nk["C50"].value,
        "bewertung": nk["C51"].value, "empfohleneVorauszahlung": nk["C52"].value,
        "anpassung": nk["C53"].value, "haushaltsnah": nk["C54"].value,
        "handwerker": nk["C55"].value, "steuerermaessigung": nk["C56"].value,
    },
}

# Baufinanzierung: Darlehen (C5..C20), Anschlussfinanzierung (C23..C26, Zeilen 29..36)
# und der jährliche Tilgungsverlauf (Zeilen 39..78, solange ein Jahr eingetragen ist).
bf = wv["Baufinanzierung"]
spalten_an = ["zins", "rate", "differenz", "rateGleicheTilgung", "laufzeitJahre", "zinskosten"]
spalten_tv = ["nr", "jahr", "zins", "rate", "zinsen", "tilgung", "restschuld"]
baufinanzierung = {
    "eingaben": {
        "aktiv": bf["C5"].value, "darlehen": bf["C6"].value, "zins": bf["C7"].value,
        "tilgung": bf["C8"].value, "ersteRate": conv(bf["C9"].value),
        "bindungJahre": bf["C10"].value, "sondertilgung": bf["C11"].value,
        "restlaufzeitJahre": bf["C23"].value, "stressZins": bf["C24"].value,
        "anschlussZins": bf["C25"].value,
    },
    "darlehen": {
        "rate": bf["C12"].value, "endeZinsbindung": conv(bf["C13"].value),
        "gezahlteRaten": bf["C14"].value, "restschuldHeute": bf["C15"].value,
        "monateBisEnde": bf["C16"].value, "restschuldEnde": bf["C17"].value,
        "getilgt": bf["C18"].value, "zinsenBindung": bf["C19"].value, "hinweis": bf["C20"].value,
        "stressRate": bf["C26"].value,
    },
    "anschluss": [dict(zip(spalten_an, zellen("Baufinanzierung", r, 2, 7))) for r in range(29, 37)],
    "verlauf": [dict(zip(spalten_tv, zellen("Baufinanzierung", r, 2, 8)))
                for r in range(39, 79) if gefuellt("Baufinanzierung", r, 3)],
}

# Jahresabschluss: Plan/Ist (Zeilen 5..11), Vermögen (F14..F17), weitere Jahreswerte
# (F20..F25) und der Fortschritt der Checkliste; dazu die Kennzahlen der
# Mehrjahresübersicht (R5..R16). Leere Formelergebnisse ("") werden zu null.
ja = wv["Jahresabschluss"]
mj = wv["Mehrjahresübersicht"]


def wert_oder_null(v):
    return None if v == "" else conv(v)


jahresabschluss = {
    "istMonate": ja["C5"].value,
    "planIst": {
        name: dict(zip(["plan", "ist", "abweichung", "fuerArchiv"],
                       [wert_oder_null(ja.cell(zeile, c).value) for c in range(3, 7)]))
        for name, zeile in [("einnahmen", 6), ("ausgaben", 7), ("abrechnungen", 8), ("saldo", 9),
                            ("sparquote", 10), ("kontostand", 11)]
    },
    "vermoegen": {"gesamt": ja["F14"].value, "liquide": ja["F15"].value,
                  "schulden": ja["F16"].value, "netto": ja["F17"].value},
    "weitere": {"zinskosten": ja["F20"].value, "tilgung": ja["F21"].value,
                "steuer": ja["F22"].value, "nebenkosten": ja["F23"].value,
                "versicherungen": ja["F24"].value, "sparziele": ja["F25"].value},
    "fortschritt": ja["C41"].value,
    "mehrjahre": {
        "zeitraum": mj["R5"].value, "sparquote": mj["R6"].value,
        "einkommenswachstum": mj["R7"].value, "ausgabenwachstum": mj["R8"].value,
        "inflation": mj["R9"].value, "realesEinkommenswachstum": mj["R10"].value,
        "nettoZuwachs": mj["R11"].value, "nettoWachstum": mj["R12"].value,
        "bestesJahr": mj["R13"].value, "summeSteuer": mj["R14"].value,
        "summeZinskosten": mj["R15"].value, "ausgabenSchneller": mj["R16"].value,
    },
}

# Steuer: je Zeile des Blatts die Werte für Person 1, Person 2 und den Haushalt (Spalten C..E).
st = wv["Steuer"]
zeilen_st = {
    9: "status", 10: "regelaltersgrenzeErreicht", 11: "kirchenmitglied",
    13: "bruttolohn", 14: "aktivrente", 15: "steuerpflichtigerLohn", 16: "lohnsteuer",
    17: "soli", 18: "kirchensteuer", 19: "rvArbeitnehmer", 20: "rvArbeitgeber", 21: "kv",
    22: "pv", 23: "av", 25: "entfernungKm", 26: "arbeitstage", 27: "homeofficeTage",
    28: "entfernungspauschale", 29: "homeofficePauschale", 30: "weitereWerbungskosten",
    31: "werbungskostenTatsaechlich", 32: "werbungskostenAngesetzt", 33: "gewerkschaft",
    34: "einkuenfteLohn", 36: "rentenmonate", 37: "gesetzlicheRente", 38: "besteuerungsanteil",
    39: "rentenfreibetragBescheid", 40: "rentenfreibetrag", 41: "steuerpflichtigeRente",
    42: "betriebsrente", 43: "privateRente", 44: "ertragsanteil",
    45: "steuerpflichtigePrivateRente", 46: "werbungskostenRente", 47: "einkuenfteRente",
    49: "kapitalertraege", 50: "sparerPauschbetrag", 51: "steuerpflichtigeKapitalertraege",
    52: "abgeltungsteuer", 53: "einbehalteneKapitalertragsteuer", 55: "summeEinkuenfte",
    57: "altersvorsorge", 58: "altersvorsorgeAbziehbar", 59: "basisKvPv",
    60: "sonstigeVorsorge", 61: "vorsorgeAbziehbar", 63: "kirchensteuerGezahlt", 64: "spenden",
    65: "kinderbetreuung", 66: "schulgeld", 67: "uebrigeSonderausgaben", 68: "sonderausgaben",
    70: "aussergewoehnlicheBelastungen", 71: "zumutbareBelastung", 72: "abziehbareBelastungen",
    74: "zuVersteuerndesEinkommen", 75: "einkommensteuer", 76: "ermaessigung35a",
    77: "festzusetzendeSteuer", 78: "solidaritaetszuschlag", 79: "kirchensteuerFestgesetzt",
    80: "steuerGesamt", 81: "bereitsGezahlt", 82: "ergebnisEinkommensteuer",
    83: "ergebnisKapital", 84: "erstattung", 85: "durchschnittssteuersatz", 86: "abgabepflicht",
}


def drei(blatt, zeile):
    return dict(zip(["person1", "person2", "haushalt"],
                    [wert_oder_null(v) for v in zellen(blatt, zeile, 3, 5)]))


sb = wv["Steuerbelege"]
steuer = {
    "steuerjahr": st["C4"].value,
    "kinder": st["E4"].value,
    "zusammenveranlagung": st["C5"].value == "Ja",
    "zeilen": {name: drei("Steuer", zeile) for zeile, name in zeilen_st.items()},
    # Summen je Bereich neben der Belegtabelle (Steuerbelege!O5:Q17) und fehlende Belege.
    "belegsummen": [dict(zip(["bereich", "belege", "absetzbar"], zellen("Steuerbelege", r, 15, 17)))
                    for r in range(5, 22) if gefuellt("Steuerbelege", r, 15)],
    "fehlendeBelege": sb["Q22"].value,
}

# Rente: wie Steuer je Zeile die Werte für Person 1, Person 2 und den Haushalt.
zeilen_re = {
    8: "geburtsdatum", 9: "status", 10: "regelaltersgrenzeMonate", 11: "regelaltersgrenze",
    12: "regelaltersrenteAb", 13: "abweichenderRentenbeginn", 14: "rentenbeginn", 15: "stand",
    16: "monateBisRentenbeginn", 18: "gesetzlicheRente", 19: "betriebsrente", 20: "privateRente",
    21: "krankenversicherung", 22: "pflegeversicherung", 23: "renteNetto",
    25: "jahrRentenbeginn", 26: "besteuerungsanteil", 27: "steuerpflichtigerTeil",
    28: "rentenfreibetrag", 30: "wunscheinkommen", 31: "luecke", 32: "rentendauerJahre",
    33: "rendite", 34: "kapitalbedarf", 35: "angespart", 36: "sparrate",
    38: "regelaltersgrenzeErreicht", 39: "aktivrente",
}
rente = {"zeilen": {name: drei("Rente", zeile) for zeile, name in zeilen_re.items()}}

# Zuschüsse: Eingaben (C5..C24), Einkommen nach WoGG je Person (Zeilen 27..39), Wohngeld für
# „Aktuell“ und „Szenario“ (Zeilen 43..59), die Check-Liste (62..75) und die Hilfsrechnung.
zu = wv["Zuschüsse"]
zeilen_zu_einkommen = {
    27: "bruttolohn", 28: "werbungskosten", 29: "renten", 30: "werbungskostenRente",
    31: "sonstige", 32: "summe", 33: "steuern", 34: "kvPv", 35: "rv", 36: "pauschalabzug",
    37: "jahreseinkommen", 38: "freibetraege", 39: "gesamteinkommen",
}
zeilen_zu_wohngeld = {
    43: "haushaltsmitglieder", 44: "mietenstufe", 45: "wohnform", 46: "miete", 47: "einkommen",
    48: "hoechstbetrag", 49: "klima", 50: "heizkosten", 51: "m", 52: "yAngesetzt", 53: "a",
    54: "b", 55: "c", 56: "ungerundet", 57: "wohngeld", 58: "einkommensgrenze", 59: "status",
}
zuschuesse = {
    "eingaben": {
        "mietenstufe": zu["C5"].value, "erwachsene": zu["C6"].value, "kinder": zu["C7"].value,
        "haushaltsmitglieder": zu["C8"].value, "bruttokaltmiete": zu["C9"].value,
        "heizkosten": zu["C10"].value, "alleinerziehend": zu["C11"].value == "Ja",
        "schwerbehinderte": zu["C12"].value, "unterhalt": zu["C13"].value,
        "freibetragGrundrente": zu["C14"].value, "wohnform": zu["C16"].value,
        "wohnflaeche": zu["C17"].value, "zinsen": zu["C18"].value,
        "zinsenManuell": zu["D18"].value, "tilgung": zu["C19"].value,
        "tilgungManuell": zu["D19"].value, "grundsteuer": zu["C20"].value,
        "verwaltungskosten": zu["C21"].value, "kalteNebenkosten": zu["C22"].value,
        "pauschale": zu["C23"].value, "belastung": zu["C24"].value,
    },
    "einkommen": {name: drei("Zuschüsse", zeile) for zeile, name in zeilen_zu_einkommen.items()},
    "wohngeld": {name: dict(zip(["aktuell", "szenario"], zellen("Zuschüsse", zeile, 3, 4)))
                 for zeile, name in zeilen_zu_wohngeld.items()},
    "check": [dict(zip(["leistung", "status", "monat", "jahr", "voraussetzung", "zusaetzlich"],
                       zellen("Zuschüsse", r, 2, 7))) for r in range(62, 76)],
    "zusaetzlichMoeglich": zu["G76"].value,
    "hilfsrechnung": {
        "unterkunftskosten": zu["C80"].value, "erwerbseinkommen": zu["C81"].value,
        "nettoeinkommen": zu["C82"].value, "elternbedarf": zu["C83"].value,
        "kinderzuschlag": zu["C84"].value, "mindesteinkommen": zu["C85"].value == "Ja",
        "bedarfGrundsicherung": zu["C86"].value, "rentenNetto": zu["C87"].value,
    },
    # So zeigt das Dashboard die Zuschüsse (Zeile 81).
    "dashboard": db["G81"].value,
}

# Szenarien: je Szenario (Spalten C..H) die Zeilen 4..23, dazu die Annahmen (C26..C30).
sz = wv["Szenarien"]
zeilen_sz = {
    4: "titel", 5: "annahme", 7: "einnahmenHeute", 8: "wegfall", 9: "ersatz", 10: "einnahmen",
    12: "ausgabenHeute", 13: "mehrausgaben", 14: "ausgaben", 16: "saldo", 17: "veraenderung",
    20: "reserven", 21: "reichweite", 22: "aufgebraucht", 23: "bewertung",
}
spalten_sz = ["basis", "jobverlust1", "jobverlust2", "rente63", "zinsanstieg", "eigenes"]
szenarien = {
    "spalten": {name: dict(zip(zeilen_sz.values(),
                               [conv(sz.cell(zeile, 3 + i).value) for zeile in zeilen_sz]))
                for i, name in enumerate(spalten_sz)},
    "annahmen": {
        "algOhneKind": sz["C26"].value, "algMitKind": sz["C27"].value,
        "abschlagJeMonat": sz["C28"].value, "fruehesterRentenbeginn": sz["C29"].value,
        "abschlagPerson1": sz["C30"].value,
    },
    # So zeigt das Dashboard das schwächste Szenario (Zeile 86).
    "dashboard": db["G86"].value,
}

# Versicherungscheck: Kennzahlen (C21..C24) und je Zeile die Regel hinter der Spalte „Relevant“.
vc = wv["Versicherungscheck"]


def relevanzregel(zelle):
    """Fester Wert oder eine der Formeln, mit denen die Mappe „Relevant“ bestimmt."""
    inhalt = str(zelle.value)
    for merkmal, regel in (("tblAusgaben", "kfz"), ("Wohnform", "eigenheim"),
                           ("tblPersonen", "arbeitnehmer"), ("AnzahlKinder", "absicherung")):
        if merkmal in inhalt:
            return regel
    return "ja" if inhalt == "Ja" else "nein"


c0, r0, c1, r1 = range_boundaries(wb["Versicherungscheck"].tables["tblVersicherungen"].ref)
versicherungscheck = {
    "regeln": [relevanzregel(wb["Versicherungscheck"].cell(r, c0 + 3))
               for r in range(r0 + 1, r1 + 1)],
    "beitraegeJahr": vc["C21"].value,
    "anteilAmEinkommen": vc["C22"].value,
    "fehlend": vc["C23"].value,
    "pruefhinweise": vc["C24"].value,
    # So zeigt das Dashboard den Versicherungscheck (Zeile 85).
    "dashboard": db["G85"].value,
}

# Kontoimport: Import-Übersicht (M30:M32), die beiden Übernahme-Bereiche und der Dashboard-Hinweis.
ki = wv["Kontoimport"]
kontoimport = {
    "neu": ki["M30"].value,
    "ohneKategorie": ki["M31"].value,
    "bereitsErfasst": ki["M32"].value,
    # Übernahme → Haushaltsbuch (P5:T…): Zeilen mit Status „neu → Haushaltsbuch“.
    "haushaltsbuch": [
        {"datum": conv(ki.cell(r, 16).value), "beschreibung": ki.cell(r, 17).value,
         "kategorie": ki.cell(r, 18).value, "typ": ki.cell(r, 19).value, "betrag": ki.cell(r, 20).value}
        for r in range(5, ki.max_row + 1) if ki.cell(r, 16).value not in (None, "")
    ],
    # Übernahme → Blatt Zahlungen (V5:X…): Zeilen mit Status „neu → Zahlungen“.
    "zahlungen": [
        {"datum": conv(ki.cell(r, 22).value), "verwendungszweck": ki.cell(r, 23).value,
         "betrag": ki.cell(r, 24).value}
        for r in range(5, ki.max_row + 1) if ki.cell(r, 22).value not in (None, "")
    ],
    # So zeigt das Dashboard die Buchungen ohne Kategorie (Zeile 87).
    "dashboard": db["G87"].value,
}

# Termine & Fristen: die von Excel gesammelte, gefilterte und sortierte Liste (B6:F120).
tf = wv["Termine & Fristen"]
steuerjahr = namen["Steuerjahr"]["wert"]
pflichtabgabe = str(wv["Steuer"]["E86"].value or "").startswith("⚠")
termine = {
    "horizontMonate": tf["C3"].value,
    "zeilen": [dict(zip(["datum", "termin", "bereich", "tage", "status"],
                        zellen("Termine & Fristen", r, 2, 6)))
               for r in range(6, 121) if gefuellt("Termine & Fristen", r)],
    "dringend": tf["I14"].value,
    "bald": tf["I15"].value,
    # Fristen aus Blättern ohne Excel-Tabelle, so wie die Formel in B6 sie bildet.
    "steuererklaerung": {
        "datum": f"{steuerjahr + 1}-07-31" if pflichtabgabe else f"{steuerjahr + 4}-12-31",
        "termin": f"Steuererklärung {steuerjahr}"
                  + (" (Pflichtabgabe)" if pflichtabgabe else " (freiwillig, 4 Jahre Zeit)"),
    },
    "einwendungsfristNebenkosten": conv(wv["Nebenkosten"]["C12"].value),
}

fixture = {
    "quelle": src.name,
    "stichtag": namen["Stichtag"]["wert"],
    "planjahr": namen["Planjahr"]["wert"],
    "namen": namen,
    "tabellen": tabellen,
    "bereiche": {
        "tilgungsplan": tilgungsplan,
        "kreditaufteilung": kreditaufteilung,
        "jahresplan": jahresplan,
        "dashboardKategorien": dashboard_kategorien,
        "dashboard": dashboard,
        "budget": budget,
        "vermoegen": vermoegen,
        "verbrauchsanalyse": verbrauchsanalyse,
        "nebenkosten": nebenkosten,
        "baufinanzierung": baufinanzierung,
        "jahresabschluss": jahresabschluss,
        "steuer": steuer,
        "rente": rente,
        "zuschuesse": zuschuesse,
        "szenarien": szenarien,
        "versicherungscheck": versicherungscheck,
        "kontoimport": kontoimport,
        "termine": termine,
    },
}
ziel = ROOT / "test" / "fixtures" / "finanzmappe.json"
ziel.parent.mkdir(parents=True, exist_ok=True)
ziel.write_text(json.dumps(fixture, ensure_ascii=False, indent=1), encoding="utf-8")


# ---------- Dart-Seeds ----------
def dart_str(s):
    return "'" + str(s).replace("\\", "\\\\").replace("'", "\\'").replace("$", "\\$") + "'"


def dart_num(v):
    return repr(float(v)) if not float(v).is_integer() else str(int(v)) + ".0"


# P_-Namen zeigen auf Einstellungen!$AL$<zeile>; Zeile -> Eintrag in tblSteuerParameter
ws_e = wb["Einstellungen"]
c0, r0, c1, r1 = range_boundaries(ws_e.tables["tblSteuerParameter"].ref)
zeilen_param = {}
for r in range(r0 + 1, r1 + 1):
    zahlenformat = ws_e.cell(r, c0 + 1).number_format
    zeilen_param[r] = (
        ws_e.cell(r, c0).value,
        wv["Einstellungen"].cell(r, c0 + 1).value,
        ws_e.cell(r, c0 + 2).value or "",
        "euro" if "€" in zahlenformat else "prozent" if "%" in zahlenformat else "zahl",
    )
eintraege = []
for n, d in sorted(namen.items()):
    m = re.fullmatch(r"Einstellungen!\$AL\$(\d+)", d["bezug"])
    if n.startswith("P_") and m:
        bez, wert, hinweis, einheit = zeilen_param[int(m.group(1))]
        eintraege.append((n, bez, wert, hinweis, einheit))

kopf = "// GENERIERT von tool/finanzmappe_export.py aus „%s“ – nicht von Hand ändern.\n" % src.name
out = [kopf, "import 'parameter_seed.dart';\n", "/// Steuer- und Sozialparameter, gültig ab 2026 (Blatt Einstellungen › Steuerparameter).",
       "const steuerparameter2026 = <ParameterSeed>["]
for n, bez, wert, hinweis, einheit in eintraege:
    out.append(f"  ParameterSeed({dart_str(n)}, {dart_num(wert)}, {dart_str(bez)}, {dart_str(hinweis)}, "
               f"Parametereinheit.{einheit}),")
out.append("];\n")
(ROOT / "lib" / "data" / "seed").mkdir(parents=True, exist_ok=True)
(ROOT / "lib" / "data" / "seed" / "steuerparameter_2026.dart").write_text("\n".join(out), encoding="utf-8")

listen = {
    "intervalle": ("tblIntervalle", None),
    "kategorienEinnahmen": ("tblKatEinnahmen", "Kategorie Einnahmen"),
    "kategorienAusgaben": ("tblKatAusgaben", "Kategorie Ausgaben"),
    "vertragsstatus": ("tblStatus", "Vertragsstatus"),
    "kostenarten": ("tblArt", "Kostenart"),
    "buchungstypen": ("tblTyp", "Buchungstyp"),
    "zahlungsarten": ("tblZahlungsart", "Zahlungsart"),
    "personenstatus": ("tblPersonStatus", "Personenstatus"),
    "kreditverwendungen": ("tblKreditVerwendung", "Kreditverwendung"),
    "vermoegensarten": ("tblArtVermoegen", "Vermögensart"),
    "prioritaeten": ("tblPrioritaet", "Priorität"),
    "medien": ("tblMedium", "Medium"),
}
out = [kopf, "/// Auswahllisten aus dem Blatt Einstellungen der Finanzmappe.", "library;"]
for dart_name, (tbl, spalte) in listen.items():
    zeilen = tabellen[tbl]["zeilen"]
    if spalte is None:
        out.append(f"\n/// Intervall → Zahlungen pro Jahr ({tbl}).\nconst {dart_name} = <String, int>{{")
        for z in zeilen:
            out.append(f"  {dart_str(z['Intervall'])}: {int(z['Zahlungen pro Jahr'])},")
        out.append("};")
    else:
        out.append(f"\n/// {tbl}.\nconst {dart_name} = <String>[")
        for z in zeilen:
            out.append(f"  {dart_str(z[spalte])},")
        out.append("];")
(ROOT / "lib" / "data" / "seed" / "listen.dart").write_text("\n".join(out) + "\n", encoding="utf-8")

print(f"{ziel.relative_to(ROOT)}: {len(tabellen)} Tabellen, {len(namen)} Namen, Stichtag {fixture['stichtag']}")
print(f"steuerparameter_2026.dart: {len(eintraege)} Parameter; listen.dart: {len(listen)} Listen")

# Übliche Kostenarten der Nebenkostenabrechnung als Vorlage – ohne Beträge.
out = [kopf, "/// Eine übliche Kostenart der Nebenkostenabrechnung mit ihren Vorgaben.",
       "class NebenkostenartSeed {",
       "  const NebenkostenartSeed(this.kostenart, this.betrkv, this.umlagefaehig, this.schluessel,",
       "      this.art35a, this.anteil35a);",
       "",
       "  final String kostenart;",
       "",
       "  /// Fundstelle in der Betriebskostenverordnung, z. B. `§ 2 Nr. 1`.",
       "  final String betrkv;",
       "  final bool umlagefaehig;",
       "  final String schluessel;",
       "  final String art35a;",
       "  final double anteil35a;",
       "}",
       "",
       "/// Die Kostenarten aus dem Blatt Nebenkosten der Finanzmappe.",
       "const nebenkostenarten = <NebenkostenartSeed>["]
anzahl = 0
for z in tabellen["tblNebenkosten"]["zeilen"]:
    if z["Kostenart"] == "Summe" or z.get("Schlüssel") is None:
        continue
    anzahl += 1
    out.append(f"  NebenkostenartSeed({dart_str(z['Kostenart'])}, {dart_str(z['BetrKV'])}, "
               f"{'true' if z['Umlagefähig'] == 'Ja' else 'false'}, {dart_str(z['Schlüssel'])}, "
               f"{dart_str(z['§35a'])}, {dart_num(z['§35a Anteil'])}),")
out.append("];" + chr(10))
(ROOT / "lib" / "data" / "seed" / "nebenkostenarten.dart").write_text(chr(10).join(out), encoding="utf-8")
print(f"nebenkostenarten.dart: {anzahl} Kostenarten")

# Steuerkategorien der Belege mit Bereich und Anlage sowie die Besteuerungsanteile der Rente.
out = [kopf, "/// Eine Steuerkategorie mit dem Bereich, in den das Blatt Steuer sie rechnet, und der",
       "/// Anlage der Steuererklärung (tblSteuerKat).",
       "typedef SteuerkategorieSeed = ({String kategorie, String bereich, String anlage});",
       "",
       "const steuerkategorien = <SteuerkategorieSeed>["]
for z in tabellen["tblSteuerKat"]["zeilen"]:
    out.append(f"  (kategorie: {dart_str(z['Steuerkategorie'])}, bereich: {dart_str(z['Bereich'])}, "
               f"anlage: {dart_str(z['Anlage'])}),")
out.append("];")
out.append("")
out.append("/// Besteuerungsanteil der gesetzlichen Rente nach dem Jahr des Rentenbeginns")
out.append("/// (tblBestAnteil, § 22 EStG).")
out.append("const besteuerungsanteile = <int, double>{")
for z in tabellen["tblBestAnteil"]["zeilen"]:
    out.append(f"  {int(z['Rentenbeginn'])}: {float(z['Anteil'])!r},")
out.append("};" + chr(10))
(ROOT / "lib" / "data" / "seed" / "steuerlisten.dart").write_text(chr(10).join(out), encoding="utf-8")
print(f"steuerlisten.dart: {len(tabellen['tblSteuerKat']['zeilen'])} Steuerkategorien, "
      f"{len(tabellen['tblBestAnteil']['zeilen'])} Besteuerungsanteile")

# Wohngeldtabellen: Höchstbeträge (Anlage 1 WoGG) und Rechenwerte (Anlagen 2 und 3).
stufen = [z["Mietenstufe"] for z in tabellen["tblMietenstufe"]["zeilen"]]
stand = re.search(r"Stand (\d{4}/\d{4})", wv["Zuschüsse"]["B2"].value).group(1)


def dart_zahl(v):
    return "null" if v is None else repr(float(v))


out = [kopf, "/// Wohngeldtabellen der Finanzmappe (Blatt Einstellungen), Stand " + stand + ".",
       "library;",
       "",
       "/// Rechtsstand der Tabellen, wie ihn das Blatt Zuschüsse nennt.",
       f"const wohngeldtabellenStand = {dart_str(stand)};",
       "",
       "/// Mietenstufen der Gemeinden (tblMietenstufe).",
       "const mietenstufen = <String>[" + ", ".join(dart_str(s) for s in stufen) + "];",
       "",
       "/// Höchstbeträge für Miete und Belastung je Mietenstufe (tblWoGHoechst, Anlage 1 WoGG):",
       "/// Zeilen für 1 bis 5 Haushaltsmitglieder, die letzte Zeile gilt je weiteres Mitglied.",
       "const wohngeldHoechstbetraege = <List<double>>["]
for z in tabellen["tblWoGHoechst"]["zeilen"]:
    out.append("  [" + ", ".join(dart_zahl(z[s]) for s in stufen) + "],")
out += ["];",
        "",
        "/// Rechenwerte einer Haushaltsgröße (tblWoGKoeff): `a`, `b`, `c` nach Anlage 2 WoGG,",
        "/// Mindestwerte für Miete und Einkommen nach Anlage 3, dazu Heizkostenentlastung und",
        "/// Klimakomponente (§ 12 Abs. 6 und 7 WoGG; nur bis 5 Haushaltsmitglieder).",
        "typedef WohngeldwerteSeed = ({",
        "  double a,",
        "  double b,",
        "  double c,",
        "  double mMin,",
        "  double yMin,",
        "  double? heizkosten,",
        "  double? klima,",
        "});",
        "",
        "/// Die Rechenwerte für 1 bis 12 Haushaltsmitglieder.",
        "const wohngeldwerte = <WohngeldwerteSeed>["]
for z in tabellen["tblWoGKoeff"]["zeilen"]:
    out.append(f"  (a: {dart_zahl(z['a'])}, b: {dart_zahl(z['b'])}, c: {dart_zahl(z['c'])}, "
               f"mMin: {dart_zahl(z['M min'])}, yMin: {dart_zahl(z['Y min'])}, "
               f"heizkosten: {dart_zahl(z['Heizkosten'])}, klima: {dart_zahl(z['Klima'])}),")
out.append("];" + chr(10))
(ROOT / "lib" / "data" / "seed" / "wohngeldtabellen.dart").write_text(chr(10).join(out), encoding="utf-8")
print(f"wohngeldtabellen.dart: {len(tabellen['tblWoGHoechst']['zeilen'])} Zeilen Höchstbeträge, "
      f"{len(tabellen['tblWoGKoeff']['zeilen'])} Haushaltsgrößen, Stand {stand}")

# Bedarfsliste des Versicherungschecks – ohne die berechneten Spalten.
out = [kopf, "/// Eine Versicherung der Bedarfsliste mit ihren Vorgaben. `relevanz` nennt die Regel,",
       "/// nach der die Versicherung als relevant gilt (`Relevanzregel`).",
       "typedef VersicherungSeed = ({",
       "  String bezeichnung,",
       "  String prioritaet,",
       "  String suchbegriff,",
       "  String relevanz,",
       "  bool manuellVorhanden,",
       "  String empfehlung,",
       "});",
       "",
       "/// Die Bedarfsliste aus dem Blatt Versicherungscheck der Finanzmappe.",
       "const bedarfsliste = <VersicherungSeed>["]
for z, regel in zip(tabellen["tblVersicherungen"]["zeilen"], versicherungscheck["regeln"]):
    out += ["  (",
            f"    bezeichnung: {dart_str(z['Versicherung'])},",
            f"    prioritaet: {dart_str(z['Priorität'])},",
            f"    suchbegriff: {dart_str(z['Suchbegriff'])},",
            f"    relevanz: {dart_str(regel)},",
            f"    manuellVorhanden: {'true' if z.get('Manuell vorhanden') == 'Ja' else 'false'},",
            f"    empfehlung: {dart_str(z['Empfehlung / Richtwert'])},",
            "  ),"]
out.append("];" + chr(10))
(ROOT / "lib" / "data" / "seed" / "versicherungen.dart").write_text(chr(10).join(out), encoding="utf-8")
print(f"versicherungen.dart: {len(versicherungscheck['regeln'])} Versicherungen")

# Startliste der Stichwörter des Kontoimports. Die Stichwörter für die Anbieter der
# Beispielverträge gehören zu den Beispieldaten der Mappe und nicht in die Startliste.
BEISPIELANBIETER = {"StreamFlix", "FitPoint"}
stichworte = [z for z in tabellen["tblStichworte"]["zeilen"] if z["Stichwort"] not in BEISPIELANBIETER]
out = [kopf, "/// Ein Stichwort des Kontoimports: Steht es im Text einer Buchung, gilt seine Kategorie.",
       "typedef StichwortSeed = ({String stichwort, String kategorie, String ziel});",
       "",
       "/// Die Stichwörter aus dem Blatt Kontoimport der Finanzmappe in der Reihenfolge, in der",
       "/// sie geprüft werden – ohne die Anbieter der Beispielverträge.",
       "const stichwortliste = <StichwortSeed>["]
for z in stichworte:
    out.append(f"  (stichwort: {dart_str(z['Stichwort'])}, kategorie: {dart_str(z['Kategorie'])}, "
               f"ziel: {dart_str(z['Ziel'])}),")
out.append("];" + chr(10))
(ROOT / "lib" / "data" / "seed" / "stichworte.dart").write_text(chr(10).join(out), encoding="utf-8")
print(f"stichworte.dart: {len(stichworte)} Stichwörter")
