import 'dart:async';

import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/speicherort.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/sicherung/sicherungshinweis.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Stand der Sicherung im zweiten Ordner', () {
    late AppDatenbank db;
    late ProviderContainer c;

    /// Der Dienst, der den Datenordner kennt – mit [umgebung] wie mit gesetzter
    /// Umgebungsvariable.
    Speicherortdienst dienst({Map<String, String> umgebung = const {}}) =>
        Speicherortdienst(standardordner: () async => r'C:\Daten', umgebung: umgebung);

    setUp(() {
      db = AppDatenbank(NativeDatabase.memory());
      c = ProviderContainer(overrides: [
        datenbankProvider.overrideWithValue(db),
        speicherortdienstProvider.overrideWithValue(dienst()),
        // Stichtag der Finanzmappe.
        stichtagProvider.overrideWithValue(DateTime.utc(2026, 12, 3)),
      ]);
    });
    tearDown(() async {
      c.dispose();
      await db.close();
    });

    /// Der Wert von [anbieter], sobald er [passt] – die Einstellungen kommen
    /// als Strom aus der Datenbank und damit erst nach dem Schreiben an.
    Future<T> sobald<T>(ProviderListenable<T> anbieter, bool Function(T wert) passt) {
      final fertig = Completer<T>();
      final abo = c.listen<T>(anbieter, (_, neu) {
        if (passt(neu) && !fertig.isCompleted) fertig.complete(neu);
      }, fireImmediately: true);
      return fertig.future.timeout(const Duration(seconds: 10)).whenComplete(abo.close);
    }

    Future<Zweitordnerstand?> stand(bool Function(Zweitordnerstand? stand) passt) =>
        sobald(zweitordnerstandProvider, passt);

    Future<void> setze(Einstellung einstellung, String wert) =>
        db.setzeEinstellung(einstellung, wert);

    test('solange die Einstellungen laden und ohne zweiten Ordner gibt es keinen', () async {
      final abo = c.listen(zweitordnerstandProvider, (_, _) {});
      addTearDown(abo.close);
      expect(c.read(einstellungenProvider).hasValue, isFalse);
      expect(abo.read(), isNull);

      // Ein Zeitpunkt ohne Ordner – der Ordner wurde abgewählt – zählt nicht.
      const zuletzt = Einstellung.sicherungZweitordnerZuletzt;
      await setze(zuletzt, '2026-12-01T08:12:00.000');
      final werte = await sobald(
        einstellungenProvider,
        (w) => (w.value?[zuletzt.schluessel] ?? '').isNotEmpty,
      );
      expect(werte.value![Einstellung.sicherungZweitordner.schluessel], '');
      expect(abo.read(), isNull);
    });

    test('mit zweitem Ordner folgt er den Einstellungen und dem Stichtag', () async {
      await setze(Einstellung.sicherungZweitordner, r'E:\Sicherung');
      final nie = (await stand((s) => s != null))!;
      expect(nie.ordner, r'E:\Sicherung');
      expect(nie.zuletzt, isNull);
      expect(nie.tage, isNull);
      expect(nie.ueberfaellig, isTrue);

      // So schreibt die App den Zeitpunkt: in Ortszeit.
      final vorWochen = DateTime(2026, 11, 18, 19, 40);
      await setze(Einstellung.sicherungZweitordnerZuletzt, vorWochen.toIso8601String());
      final alt = (await stand((s) => s?.tage != null))!;
      expect(alt.zuletzt, vorWochen);
      expect(alt.tage, 15);
      expect(alt.ueberfaellig, isTrue);

      final morgens = DateTime(2026, 12, 3, 8, 12);
      await setze(Einstellung.sicherungZweitordnerZuletzt, morgens.toIso8601String());
      final frisch = (await stand((s) => s?.tage == 0))!;
      expect(frisch.zuletzt, morgens);
      expect(frisch.ueberfaellig, isFalse);

      await setze(Einstellung.sicherungZweitordner, '');
      expect(await stand((s) => s == null), isNull);
    });

    test('ist der Datenordner fest vorgegeben, gibt es keinen – auch wenn einer gewählt ist',
        () async {
      await setze(Einstellung.sicherungZweitordner, r'E:\Sicherung');
      expect(await stand((s) => s != null), isNotNull);

      final fest = ProviderContainer(overrides: [
        datenbankProvider.overrideWithValue(db),
        speicherortdienstProvider.overrideWithValue(
          dienst(umgebung: const {datenordnerVariable: r'D:\Probe'}),
        ),
        stichtagProvider.overrideWithValue(DateTime.utc(2026, 12, 3)),
      ]);
      addTearDown(fest.dispose);
      final abo = fest.listen(zweitordnerstandProvider, (_, _) {});
      addTearDown(abo.close);
      final werte = Completer<void>();
      final einstellungen = fest.listen(einstellungenProvider, (_, neu) {
        if (neu.hasValue && !werte.isCompleted) werte.complete();
      }, fireImmediately: true);
      addTearDown(einstellungen.close);
      await werte.future.timeout(const Duration(seconds: 10));
      expect(
        fest.read(einstellungenProvider).value![Einstellung.sicherungZweitordner.schluessel],
        r'E:\Sicherung',
      );
      expect(abo.read(), isNull);
    });
  });
}
