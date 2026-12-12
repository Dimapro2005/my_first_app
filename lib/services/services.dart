import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:url_launcher/url_launcher.dart';
import '../models/models.dart';

String normalizePhoneKey(String raw) => raw.replaceAll(RegExp(r'[^0-9]'), '');

class PhoneHelper {
  static Future<void> dial(BuildContext context, String phone) async {
    final clean = phone.trim();
    if (clean.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: clean));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating, duration: const Duration(seconds: 2),
        content: Text('Номер $clean скопирован • открываю набор…')));
    }
    try {
      await launchUrl(Uri.parse('tel:${clean.replaceAll(RegExp(r'[^0-9+]'), '')}'));
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Телефон не открылся — номер в буфере обмена')));
      }
    }
  }
}

class NotificationService {
  static final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  static bool _initialized = false;

  static Future<void> init() async {
    if (_initialized) return;
    tz.initializeTimeZones();
    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: true, requestBadgePermission: true, requestSoundPermission: true);
    await _plugin.initialize(const InitializationSettings(android: androidSettings, iOS: darwinSettings));
    final iosImpl = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    await iosImpl?.requestPermissions(alert: true, badge: true, sound: true);
    _initialized = true;
  }

  static int _idFor(String bookingId) => bookingId.hashCode.abs() % 2000000000 + 100;

  static Future<void> cancel(String bookingId) async {
    try { await _plugin.cancel(_idFor(bookingId)); } catch (_) {}
  }

  static Future<void> syncBooking(BookingItem item) async {
    final notifId = _idFor(item.id);
    try { await _plugin.cancel(notifId); } catch (_) {}
    if (item.isArchived || !item.alarmEnabled) return;
    final ringAt = item.effectiveAlarmTime;
    if (ringAt == null || !ringAt.isAfter(DateTime.now())) return;
    try {
      final scheduled = tz.TZDateTime.from(ringAt, tz.local);
      await _plugin.zonedSchedule(notifId,
        'Будильник • ${item.clientName}',
        item.treatmentNote.isNotEmpty
            ? '${item.treatmentNote} • Запись ${DateFormat('HH:mm').format(item.dateTime)}'
            : 'Запись в ${DateFormat('HH:mm').format(item.dateTime)}',
        scheduled,
        const NotificationDetails(
          android: AndroidNotificationDetails('manicure_alarm_channel', 'Будильники записей',
            channelDescription: 'Сигналы о предстоящих клиентах',
            importance: Importance.max, priority: Priority.high),
          iOS: DarwinNotificationDetails(presentAlert: true, presentBadge: true, presentSound: true)),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime);
    } catch (_) {}
  }

  static Future<void> triggerAlarmNow(BuildContext context, {String title = 'Будильник', String body = 'Проверка сигнала'}) async {
    if (!context.mounted) return;
    await showGeneralDialog<void>(context: context, barrierDismissible: true, barrierLabel: 'alarm',
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (ctx, _, __) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(title), content: Text(body),
        actions: [FilledButton(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF2D55), foregroundColor: Colors.white),
          onPressed: () => Navigator.pop(ctx), child: const Text('Понятно'))]),
      transitionBuilder: (ctx, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(opacity: curved,
          child: ScaleTransition(scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved), child: child));
      });
  }
}

class AppStorage {
  static const _kBookings = 'manicure_bookings_v6';
  static const _kWallet = 'manicure_wallet_v6';
  static const _kHistory = 'manicure_wallet_history_v6';
  static const _kSettings = 'manicure_settings_v6';
  static const _kBlocked = 'manicure_blocked_phones_v6';
  static const _kDossiers = 'manicure_dossiers_v3';
  static const _kFavorites = 'manicure_favorite_contacts_v3';
  static const _kPin = 'manicure_wallet_pin_v3';

  static Future<SharedPreferences> get _p => SharedPreferences.getInstance();

  static Future<List<BookingItem>> loadBookings() async {
    final raw = (await _p).getString(_kBookings);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded.whereType<Map>().map((e) => BookingItem.fromJson(Map<String, dynamic>.from(e))).toList();
    } catch (_) { return []; }
  }

  static Future<void> saveBookings(List<BookingItem> items) async =>
      (await _p).setString(_kBookings, jsonEncode(items.map((e) => e.toJson()).toList()));

  static Future<double> loadWalletBalance() async => (await _p).getDouble(_kWallet) ?? 0.0;
  static Future<void> saveWalletBalance(double v) async => (await _p).setDouble(_kWallet, v);

  static Future<List<WalletPoint>> loadWalletHistory() async {
    final raw = (await _p).getString(_kHistory);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded.whereType<Map>().map((e) => WalletPoint.fromJson(Map<String, dynamic>.from(e))).toList();
    } catch (_) { return []; }
  }

  static Future<void> saveWalletHistory(List<WalletPoint> pts) async =>
      (await _p).setString(_kHistory, jsonEncode(pts.map((e) => e.toJson()).toList()));

  static Future<AppSettings> loadSettings() async {
    final raw = (await _p).getString(_kSettings);
    if (raw == null || raw.isEmpty) return const AppSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const AppSettings();
      return AppSettings.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) { return const AppSettings(); }
  }

  static Future<void> saveSettings(AppSettings s) async => (await _p).setString(_kSettings, jsonEncode(s.toJson()));

  static Future<Set<String>> loadBlockedPhones() async => ((await _p).getStringList(_kBlocked) ?? []).toSet();
  static Future<void> saveBlockedPhones(Set<String> b) async => (await _p).setStringList(_kBlocked, b.toList());

  static Future<Map<String, ClientDossier>> loadDossiers() async {
    final raw = (await _p).getString(_kDossiers);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return decoded.map((k, v) => MapEntry(k.toString(), ClientDossier.fromJson(Map<String, dynamic>.from(v as Map))));
    } catch (_) { return {}; }
  }

  static Future<void> saveDossiers(Map<String, ClientDossier> map) async =>
      (await _p).setString(_kDossiers, jsonEncode(map.map((k, v) => MapEntry(k, v.toJson()))));

  static Future<Set<String>> loadFavoriteContacts() async => ((await _p).getStringList(_kFavorites) ?? []).toSet();
  static Future<void> saveFavoriteContacts(Set<String> ids) async => (await _p).setStringList(_kFavorites, ids.toList());

  static Future<String?> loadWalletPin() async => (await _p).getString(_kPin);
  static Future<void> saveWalletPin(String pin) async => (await _p).setString(_kPin, pin);
}
