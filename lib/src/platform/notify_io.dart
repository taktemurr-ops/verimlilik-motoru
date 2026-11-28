/// Mobil bildirimler. Zamanlar UTC olarak verilir; böylece yaz saati
/// geçişleri yanlış saate kaymaz (her alarm ayrı ayrı planlanır).
library;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class Notify {
  static final FlutterLocalNotificationsPlugin _p = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static bool get supported => true;

  static Future<void> init() async {
    if (_ready) return;
    try {
      tzdata.initializeTimeZones();
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      );
      await _p.initialize(settings);
      _ready = true;
    } catch (_) {/* bildirim olmadan da çalışır */}
  }

  static Future<bool> requestPermission() async {
    await init();
    try {
      final a = _p.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      if (a != null) return await a.requestNotificationsPermission() ?? false;
      final i = _p.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
      if (i != null) return await i.requestPermissions(alert: true, sound: true) ?? false;
    } catch (_) {}
    return false;
  }

  static Future<void> schedule(int id, String title, String body, DateTime when) async {
    await init();
    if (!_ready) return;
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'ver_reminder',
        'Reminders',
        importance: Importance.max,
        priority: Priority.high,
        category: AndroidNotificationCategory.alarm,
      ),
      iOS: DarwinNotificationDetails(presentSound: true, presentAlert: true),
    );
    final at = tz.TZDateTime.from(when.toUtc(), tz.UTC);
    try {
      await _p.zonedSchedule(id, title, body, at, details, androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle);
    } catch (_) {
      try {
        await _p.zonedSchedule(id, title, body, at, details,
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle);
      } catch (_) {}
    }
  }

  /// Cihazın yaz saati kuralına uyan saat dilimi (tz veritabanından,
  /// önümüzdeki 400 günün öğle saatlerindeki UTC farkları eşleşerek bulunur).
  static tz.Location? _local;
  static bool _localTried = false;

  static tz.Location? localZone() {
    if (_localTried) return _local;
    _localTried = true;
    tzdata.initializeTimeZones();
    final now = DateTime.now();
    final probes = [for (var d = 0; d < 400; d++) DateTime(now.year, now.month, now.day + d, 12)];
    final want = [for (final p in probes) p.timeZoneOffset.inMinutes];
    for (final loc in tz.timeZoneDatabase.locations.values) {
      var ok = true;
      for (var i = 0; i < probes.length && ok; i++) {
        ok = tz.TZDateTime.from(probes[i], loc).timeZoneOffset.inMinutes == want[i];
      }
      if (ok) return _local = loc;
    }
    return null;
  }

  /// [first] (yerel) anından başlayıp her gün ([weekly] ise her hafta aynı
  /// gün) aynı yerel saatte tekrarlayan bildirim; uygulama açılmasa da sürer.
  /// Yerel saat dilimi bulunamazsa false döner (çağıran tek tek planlar).
  static Future<bool> scheduleRepeating(int id, String title, String body, DateTime first, {bool weekly = false}) async {
    await init();
    if (!_ready) return false;
    final loc = localZone();
    if (loc == null) return false;
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'ver_reminder',
        'Reminders',
        importance: Importance.max,
        priority: Priority.high,
        category: AndroidNotificationCategory.alarm,
      ),
      iOS: DarwinNotificationDetails(presentSound: true, presentAlert: true),
    );
    final at = tz.TZDateTime(loc, first.year, first.month, first.day, first.hour, first.minute);
    for (final mode in [AndroidScheduleMode.exactAllowWhileIdle, AndroidScheduleMode.inexactAllowWhileIdle]) {
      try {
        await _p.zonedSchedule(id, title, body, at, details,
            androidScheduleMode: mode,
            matchDateTimeComponents: weekly ? DateTimeComponents.dayOfWeekAndTime : DateTimeComponents.time);
        return true;
      } catch (_) {/* sıradaki kip */}
    }
    return false;
  }

  static Future<void> cancel(int id) async {
    try {
      await _p.cancel(id);
    } catch (_) {}
  }
}
