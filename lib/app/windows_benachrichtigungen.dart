import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../domain/termine/erinnerungen.dart';
import 'benachrichtigungsdienst.dart';

/// Unter diesem Namen führt Windows die Benachrichtigungen der App.
const _appName = 'Finanzplanung';
const _appKennung = 'de.finanzplanung.Finanzplanung';

/// Kennung der Stelle, die Windows beim Klick auf eine Benachrichtigung ruft.
const _klickKennung = '6f1d2c4e-8a3b-4d57-9c21-5e7fa0b4d913';

/// Kennung der Probe; die Erinnerungen liegen bei 1000 und darüber.
const _probeId = 1;

const _details = NotificationDetails(windows: WindowsNotificationDetails());

/// Benachrichtigungen über das Info-Center von Windows. Vorgemerkte
/// Erinnerungen zeigt Windows auch, wenn die App nicht läuft – der Rechner
/// muss zu der Zeit aber eingeschaltet sein.
class WindowsBenachrichtigungen implements Benachrichtigungsdienst {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _bereit = false;

  @override
  bool get verfuegbar => _bereit;

  @override
  Future<void> starten({required void Function() onGeoeffnet}) async {
    if (_bereit || !Platform.isWindows) return;
    try {
      final symbol = File(
        '${File(Platform.resolvedExecutable).parent.path}'
        r'\data\flutter_assets\assets\symbol.png',
      );
      final bereit = await _plugin.initialize(
        settings: InitializationSettings(
          windows: WindowsInitializationSettings(
            appName: _appName,
            appUserModelId: _appKennung,
            guid: _klickKennung,
            iconPath: symbol.existsSync() ? symbol.path : null,
          ),
        ),
        onDidReceiveNotificationResponse: (_) {
          _fensterNachVorn();
          onGeoeffnet();
        },
      );
      _bereit = bereit ?? false;
      if (_bereit) _startPerKlickAnmelden();
    } catch (_) {
      // Ohne Benachrichtigungen läuft die App weiter; der Dialog sagt es.
      _bereit = false;
    }
  }

  /// Nimmt alles zurück, was bei Windows vorgemerkt oder im Info-Center
  /// gezeigt ist – vor dem Deinstallieren, sonst erschienen die Erinnerungen
  /// noch bis zu ein Jahr lang.
  Future<void> abmelden() async {
    await starten(onGeoeffnet: () {});
    if (_bereit) await _plugin.cancelAll();
  }

  /// Der zuletzt begonnene Abgleich; der nächste wartet auf ihn.
  Future<void> _abgleich = Future.value();

  @override
  Future<void> vormerken(List<Erinnerung> plan) {
    // Nacheinander: Zwei Abgleiche zugleich könnten Erinnerungen doppelt vormerken.
    final lauf = _abgleich.then((_) => _vormerken(plan));
    _abgleich = lauf.catchError((_) {});
    return lauf;
  }

  Future<void> _vormerken(List<Erinnerung> plan) async {
    if (!_bereit) return;
    // Nur Vorgemerktes entfernen – was schon im Info-Center steht, bleibt.
    for (final offen in await _plugin.pendingNotificationRequests()) {
      await _plugin.cancel(id: offen.id);
    }
    for (final erinnerung in plan) {
      final zeilen = erinnerung.zeilen;
      await _plugin.zonedSchedule(
        id: erinnerung.id,
        title: erinnerung.titel,
        body: zeilen.first,
        // Derselbe Augenblick in Weltzeit; eine Zeitzonen-Datenbank braucht es dafür nicht.
        scheduledDate: tz.TZDateTime.from(erinnerung.zeitpunkt, tz.UTC),
        // Die zweite Zeile als eigenes Textfeld: Umbrüche in einem Feld gehen verloren.
        notificationDetails: NotificationDetails(
          windows: WindowsNotificationDetails(subtitle: zeilen.elementAtOrNull(1)),
        ),
        androidScheduleMode: AndroidScheduleMode.inexact,
        payload: 'termine',
      );
    }
  }

  @override
  Future<void> zeigen({required String titel, required String text}) async {
    if (!_bereit) return;
    await _plugin.show(
      id: _probeId,
      title: titel,
      body: text,
      notificationDetails: _details,
      payload: 'termine',
    );
  }
}

// Windows-Schnittstellen, die das Paket nicht abdeckt.

const _hkeyCurrentUser = -2147483647; // 0x80000001
const _regSz = 1;
const _swRestore = 9;

/// Trägt ein, welches Programm Windows startet, wenn jemand eine
/// Benachrichtigung anklickt, während die App geschlossen ist.
void _startPerKlickAnmelden() {
  final schluessel =
      'Software\\Classes\\CLSID\\{$_klickKennung}\\LocalServer32'.toNativeUtf16();
  final befehl = '"${Platform.resolvedExecutable}"';
  final wert = befehl.toNativeUtf16();
  try {
    final setzen = DynamicLibrary.open('advapi32.dll').lookupFunction<
        Int32 Function(IntPtr, Pointer<Utf16>, Pointer<Utf16>, Uint32, Pointer<Utf16>, Uint32),
        int Function(int, Pointer<Utf16>, Pointer<Utf16>, int, Pointer<Utf16>, int)>(
      'RegSetKeyValueW',
    );
    // Der Vorgabewert des Schlüssels; die Länge zählt in Bytes samt Abschlusszeichen.
    setzen(_hkeyCurrentUser, schluessel, nullptr, _regSz, wert, (befehl.length + 1) * 2);
  } catch (_) {
    // Dann öffnet ein Klick die App nur, solange sie läuft.
  } finally {
    malloc
      ..free(schluessel)
      ..free(wert);
  }
}

/// Holt das Fenster der App nach vorn, auch wenn es minimiert ist.
void _fensterNachVorn() {
  final klasse = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16();
  final prozess = malloc<Uint32>();
  try {
    final user32 = DynamicLibrary.open('user32.dll');
    final naechstesFenster = user32.lookupFunction<
        IntPtr Function(IntPtr, IntPtr, Pointer<Utf16>, Pointer<Utf16>),
        int Function(int, int, Pointer<Utf16>, Pointer<Utf16>)>('FindWindowExW');
    final prozessVon = user32.lookupFunction<Uint32 Function(IntPtr, Pointer<Uint32>),
        int Function(int, Pointer<Uint32>)>('GetWindowThreadProcessId');
    final minimiert =
        user32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('IsIconic');
    final zeigen = user32
        .lookupFunction<Int32 Function(IntPtr, Int32), int Function(int, int)>('ShowWindow');
    final nachVorn = user32
        .lookupFunction<Int32 Function(IntPtr), int Function(int)>('SetForegroundWindow');

    // Andere Flutter-Programme haben Fenster derselben Klasse – nur das eigene zählt.
    var fenster = 0;
    do {
      fenster = naechstesFenster(0, fenster, klasse, nullptr);
      if (fenster == 0) return;
      prozessVon(fenster, prozess);
    } while (prozess.value != pid);

    if (minimiert(fenster) != 0) zeigen(fenster, _swRestore);
    nachVorn(fenster);
  } catch (_) {
    // Das Modul wechselt trotzdem; nur das Fenster bleibt, wo es ist.
  } finally {
    malloc
      ..free(klasse)
      ..free(prozess);
  }
}
