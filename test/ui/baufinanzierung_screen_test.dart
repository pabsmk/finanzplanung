import 'dart:async';

import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/baufinanzierung_repository.dart';
import 'package:finanzplanung/ui/baufinanzierung/baufinanzierung_anbieter.dart';
import 'package:finanzplanung/ui/baufinanzierung/verlauf_diagramm.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fixtures/finanzmappe.dart';
import 'mappe_daten.dart';
import 'test_app.dart';

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _oeffne(WidgetTester tester) => _tippe(tester, find.text('Baufinanzierung'));

List<(String, String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte)))
        (k.bezeichnung, k.wert, k.zusatz),
    ];

/// Die Zeilen der Karten „Darlehen“ und „Anschlussfinanzierung“.
Map<String, String> _zeilen(WidgetTester tester) => {
      for (final z in tester.widgetList<Kennzahlzeile>(find.byType(Kennzahlzeile)))
        z.bezeichnung: z.wert,
    };

int _chips(WidgetTester tester, String text) => tester
    .widgetList<StatusChip>(find.byType(StatusChip))
    .where((c) => c.text == text)
    .length;

Hinweisband _hinweis(WidgetTester tester) => tester.widget(find.byType(Hinweisband));

/// Hält das Löschen an, bis [frei] fertig ist.
class _LangsamesLoeschen extends BaufinanzierungRepository {
  _LangsamesLoeschen(super.db, this.frei);

  final Completer<void> frei;

  @override
  Future<void> loesche() async {
    await frei.future;
    await super.loesche();
  }
}

/// Zinssatz, wie ihn die Oberfläche schreibt (mit geschütztem Leerzeichen).
String _zins(double anteil) => prozent(anteil, nachkommastellen: 2);

void main() {
  final mappe = Finanzmappe.laden();
  final bereich = mappe.bereich('baufinanzierung') as Map<String, dynamic>;
  final soll = bereich['darlehen'] as Map<String, dynamic>;
  final anschluss = (bereich['anschluss'] as List).cast<Map<String, dynamic>>();
  final verlauf = (bereich['verlauf'] as List).cast<Map<String, dynamic>>();
  double zahl(String name) => (soll[name] as num).toDouble();

  // Die vier Kennzahlen der Mappe zum Stichtag 03.12.2026.
  final kennzahlenDerMappe = [
    ('Restschuld heute', euro(zahl('restschuldHeute')), '116 von 120 Raten fällig'),
    ('Ende der Zinsbindung', '30.04.2027', 'in 4 Monaten'),
    ('Restschuld am Ende', euro(zahl('restschuldEnde')), '${prozent(zahl('getilgt'), nachkommastellen: 1)} des Darlehens getilgt'),
    (
      'Rate im Stressfall',
      euro(zahl('stressRate')),
      '${euroMitVorzeichen(zahl('stressRate') - zahl('rate'))} bei ${_zins(0.05)} Zins',
    ),
  ];

  testWidgets('zeigt Darlehen und Anschlussfinanzierung der Mappe', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    expect(_kennzahlen(tester), kennzahlenDerMappe);
    // Testfall 16: 280.000 € zu 3,4 % und 2 % Tilgung, 2.000 € Sondertilgung pro Jahr.
    expect(euro(zahl('restschuldEnde')), startsWith('190.001,56'));

    final hinweis = _hinweis(tester);
    expect(hinweis.typ, StatusTyp.warnung);
    expect(
      hinweis.text,
      'Die Zinsbindung endet in 4 Monaten – Forward-Darlehen und Anschlussangebote jetzt '
      'vergleichen.',
    );

    final rateAnschluss = (anschluss[3]['rate'] as num).toDouble();
    expect((anschluss[3]['zins'], anschluss[5]['zins']), (0.04, 0.05));
    expect(_zeilen(tester), {
      'In der Planung berücksichtigen': 'Nein',
      'Darlehensbetrag': euro(280000),
      'Sollzins · anfängliche Tilgung': '${_zins(0.034)} · ${_zins(0.02)}',
      'Erste Rate': '01.05.2017',
      'Zinsbindung': '10 Jahre bis 30.04.2027',
      'Sondertilgung pro Jahr': euro(2000),
      'Monatsrate': euro(zahl('rate')),
      'Zinsen während der Zinsbindung': euro(zahl('zinsenBindung')),
      'Restschuld am Ende der Zinsbindung': euro(zahl('restschuldEnde')),
      'Gewünschte Restlaufzeit': '15 Jahre',
      'Anschlusszins für den Tilgungsverlauf': _zins(0.04),
      'Anschlussrate':
          '${euro(rateAnschluss)} · ${euroMitVorzeichen(rateAnschluss - zahl('rate'))}',
      'Stress-Zins für Szenarien': _zins(0.05),
      'Rate im Stressfall':
          '${euro(zahl('stressRate'))} · ${euroMitVorzeichen(zahl('stressRate') - zahl('rate'))}',
      'Voraussichtlich schuldenfrei': monatText(DateTime.utc(2042, 4)),
    });

    // Acht Zinssätze: der heutige und sieben Annahmen von 3 % bis 7 %.
    expect(find.text('Anschlussrate je Zinssatz'), findsOneWidget);
    expect(anschluss, hasLength(8));
    for (final z in anschluss) {
      final zins = _zins((z['zins'] as num).toDouble());
      expect(find.text(euro((z['rate'] as num).toDouble())), findsAtLeastNWidgets(1), reason: zins);
      expect(
        find.text(euroMitVorzeichen((z['differenz'] as num).toDouble())),
        findsOneWidget,
        reason: zins,
      );
      expect(find.text(euro((z['zinskosten'] as num).toDouble())), findsOneWidget, reason: zins);
    }
    expect(find.text('16,4 Jahre'), findsOneWidget);
    expect(_chips(tester, 'Heutiger Zins'), 1);
    expect(_chips(tester, 'Anschlusszins'), 1);
    expect(_chips(tester, 'Stress-Zins'), 1);
    expect(find.text('Gut zu wissen'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('der Tilgungsverlauf zeigt jedes Darlehensjahr bis zur letzten Rate', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);
    await _tippe(tester, find.widgetWithText(AuswahlChip, 'Tilgungsverlauf'));

    expect(find.text('Anschlussrate je Zinssatz'), findsNothing);
    expect(find.byType(VerlaufDiagramm), findsOneWidget);
    expect(find.text('Zinsbindung ${_zins(0.034)}'), findsOneWidget);
    expect(find.text('Anschluss ${_zins(0.04)}'), findsOneWidget);

    final zinsenGesamt = verlauf.fold<double>(0, (s, j) => s + (j['zinsen'] as num).toDouble());
    expect(verlauf, hasLength(25));
    expect(
      find.text(
        '25 Jahre · Zinsen gesamt ${euro(zinsenGesamt)} · '
        'letzte Rate ${monatText(DateTime.utc(2042, 4))}',
      ),
      findsOneWidget,
    );
    // Zehn Jahre Zinsbindung, danach fünfzehn Jahre Anschluss.
    expect(_chips(tester, 'Zinsbindung'), 10);
    expect(_chips(tester, 'Anschluss'), 15);
    for (final j in verlauf) {
      expect(
        find.text(euro((j['restschuld'] as num).toDouble())),
        findsAtLeastNWidgets(1),
        reason: 'Jahr ${j['nr']}',
      );
    }
    // Das erste Darlehensjahr mit Anschlusszins; die alte Rate gilt zehn Jahre.
    expect(find.text('2027'), findsAtLeastNWidgets(1));
    expect(find.text(euro(zahl('rate'))), findsNWidgets(10));

    await _tippe(tester, find.widgetWithText(AuswahlChip, 'Anschluss'));
    expect(find.text('Anschlussrate je Zinssatz'), findsOneWidget);
    expect(find.byType(VerlaufDiagramm), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('ein Darlehen erfassen, ändern und löschen', (tester) async {
    await starteApp(tester);
    await _oeffne(tester);
    expect(find.text('Noch keine Baufinanzierung erfasst'), findsOneWidget);
    expect(find.text('Darlehen bearbeiten'), findsNothing);

    await _tippe(tester, find.text('Darlehen erfassen'));
    expect(find.text('Baufinanzierung erfassen'), findsOneWidget);
    // Restlaufzeit, Anschlusszins und Stress-Zins sind vorbelegt.
    await tester.enterText(_feld('Zinsbindung'), '0');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Bitte eine Zahl angeben'), findsNWidgets(3));
    expect(find.text('Bitte ein Datum angeben'), findsOneWidget);
    expect(find.text('Ganze Zahl von 1 bis 40'), findsOneWidget);

    await tester.enterText(_feld('Darlehensbetrag'), '280000');
    await tester.enterText(_feld('Erste Rate'), '01.05.2017');
    await tester.enterText(_feld('Sollzins pro Jahr'), '30');
    await tester.enterText(_feld('Anfängliche Tilgung'), '2');
    await tester.enterText(_feld('Zinsbindung'), '10');
    await tester.enterText(_feld('Sondertilgung pro Jahr'), '2000');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Höchstens 25 %'), findsOneWidget);
    await tester.enterText(_feld('Sollzins pro Jahr'), '3,4');
    await _tippe(tester, find.text('Speichern'));

    // Dieselben Eingaben wie in der Mappe ergeben dieselben Kennzahlen.
    expect(find.text('Noch keine Baufinanzierung erfasst'), findsNothing);
    expect(_kennzahlen(tester), kennzahlenDerMappe);
    expect(_zeilen(tester)['In der Planung berücksichtigen'], 'Ja');

    // Ohne Sondertilgung bleibt am Ende der Zinsbindung mehr Restschuld; ein
    // Stress-Zins von 6 % erscheint als eigene Zeile nur einmal.
    await _tippe(tester, find.text('Darlehen bearbeiten'));
    expect(find.text('Baufinanzierung bearbeiten'), findsOneWidget);
    await tester.enterText(_feld('Sondertilgung pro Jahr'), '');
    await tester.enterText(_feld('Stress-Zins'), '6');
    await tester.enterText(_feld('Anschlusszins'), '3,8');
    await _tippe(tester, find.text('Speichern'));
    expect(_zeilen(tester)['Sondertilgung pro Jahr'], euro(0));
    expect(_zeilen(tester)['Stress-Zins für Szenarien'], _zins(0.06));
    expect(_kennzahlen(tester)[2].$2, isNot(euro(zahl('restschuldEnde'))));
    expect(_kennzahlen(tester)[3].$3, endsWith('bei ${_zins(0.06)} Zins'));
    expect(_chips(tester, 'Stress-Zins'), 1);
    expect(_chips(tester, 'Anschlusszins'), 1);
    // Zu den acht Zeilen kommt der eigene Anschlusszins von 3,8 %.
    expect(find.text(_zins(0.038)), findsNWidgets(2));
    expect(find.text(_zins(0.06)), findsNWidgets(2));

    await _tippe(tester, find.text('Darlehen bearbeiten'));
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Baufinanzierung löschen?'), findsOneWidget);
    await _tippe(tester, find.text('Löschen').last);
    expect(find.text('Noch keine Baufinanzierung erfasst'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('eine beim Löschen geöffnete Auswahl hält „Baufinanzierung bearbeiten“ nicht offen',
      (tester) async {
    final frei = Completer<void>();
    final db = await starteApp(tester, vorbereiten: ladeMappe, ueberschreiben: [
      baufinanzierungRepositoryProvider
          .overrideWith((ref) => _LangsamesLoeschen(ref.watch(datenbankProvider), frei)),
    ]);
    await _oeffne(tester);
    await _tippe(tester, find.text('Darlehen bearbeiten'));
    await _tippe(tester, find.text('Löschen'));
    await _tippe(tester, find.text('Löschen').last);
    await _tippe(
      tester,
      find.widgetWithText(DropdownButtonFormField<bool>, 'In der Planung berücksichtigen'),
    );
    expect(ModalRoute.of(tester.element(find.byType(Dialog)))!.isCurrent, isFalse);

    frei.complete();
    await tester.pumpAndSettle();
    // Offen legte „Speichern“ das gelöschte Darlehen wieder an.
    expect(tester.takeException(), isNull);
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Noch keine Baufinanzierung erfasst'), findsOneWidget);
    expect(await tester.runAsync(() => db.select(db.baufinanzierungen).get()), isEmpty);
    await beendeApp(tester);
  });

  testWidgets('aktiv erscheint die Zinsbindung bei Terminen und im Dashboard', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);

    // In der Mappe ist die Baufinanzierung nicht aktiv.
    expect(find.text('Baufinanzierung: Ende der Zinsbindung'), findsNothing);
    await _tippe(tester, find.text('Termine & Fristen'));
    expect(find.text('Ende Zinsbindung Baufinanzierung'), findsNothing);

    await _oeffne(tester);
    await _tippe(tester, find.text('Darlehen bearbeiten'));
    await _tippe(
      tester,
      find.widgetWithText(DropdownButtonFormField<bool>, 'In der Planung berücksichtigen'),
    );
    await _tippe(tester, find.text('Ja').last);
    await _tippe(tester, find.text('Speichern'));
    expect(_zeilen(tester)['In der Planung berücksichtigen'], 'Ja');

    // Das Ende der Zinsbindung liegt in der Vorschau; der Vergleich von
    // Forward-Darlehen war schon drei Jahre vorher fällig.
    await _tippe(tester, find.text('Termine & Fristen'));
    await tester.enterText(find.byType(TextField).first, 'Baufinanzierung');
    await tester.pumpAndSettle();
    expect(find.text('30.04.2027'), findsOneWidget);
    expect(find.text('Forward-Darlehen vergleichen'), findsNothing);
    await _tippe(tester, find.text('Ende Zinsbindung Baufinanzierung'));
    expect(find.text('Darlehen bearbeiten'), findsOneWidget);

    await _tippe(tester, find.text('Dashboard'));
    expect(find.text('in 4 Monaten'), findsOneWidget);
    await _tippe(tester, find.text('Baufinanzierung: Ende der Zinsbindung'));
    expect(find.text('Darlehen bearbeiten'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('abgelaufene und ferne Zinsbindung ändern den Hinweis', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    // Erste Rate 2010: Die zehn Jahre sind längst vorbei.
    await _tippe(tester, find.text('Darlehen bearbeiten'));
    await tester.enterText(_feld('Erste Rate'), '01.05.2010');
    await _tippe(tester, find.text('Speichern'));
    expect(_hinweis(tester).typ, StatusTyp.kritisch);
    expect(_hinweis(tester).text, 'Die Zinsbindung ist abgelaufen – Konditionen prüfen.');
    expect(_kennzahlen(tester)[1], ('Ende der Zinsbindung', '30.04.2020', 'abgelaufen'));

    // Erste Rate 2025: Bis 2035 bleibt Zeit.
    await _tippe(tester, find.text('Darlehen bearbeiten'));
    await tester.enterText(_feld('Erste Rate'), '01.05.2025');
    await _tippe(tester, find.text('Speichern'));
    expect(_hinweis(tester).typ, StatusTyp.positiv);
    expect(_hinweis(tester).text, startsWith('Noch 8,3 Jahre Zinsbindung'));
    expect(_kennzahlen(tester)[1], ('Ende der Zinsbindung', '30.04.2035', 'in 8,3 Jahren'));
    await beendeApp(tester);
  });
}
