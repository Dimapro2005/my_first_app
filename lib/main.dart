import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:url_launcher/url_launcher.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.init();
  runApp(const ManicureNotebookApp());
}

// ===================== ENUMS =====================

enum AlarmMode {
  before20Min('За 20 мин'),
  before30Min('За 30 мин'),
  before1Hour('За 1 час'),
  atStartTime('В момент записи'),
  customTime('Своё время');

  final String label;
  const AlarmMode(this.label);

  static AlarmMode fromName(String? raw) => AlarmMode.values.firstWhere(
        (e) => e.name == raw,
        orElse: () => AlarmMode.before20Min,
      );
}

enum ArchiveStatus {
  completed('Выполнено'),
  deletedManual('Удалено в архив'),
  noShow('Клиент не пришёл');

  final String label;
  const ArchiveStatus(this.label);

  static ArchiveStatus fromName(String? raw) => ArchiveStatus.values.firstWhere(
        (e) => e.name == raw,
        orElse: () => ArchiveStatus.completed,
      );
}

enum ReliabilityLevel {
  green('Ходит чётко'),
  yellow('Бывало, отменяла'),
  red('Рискованная — бери предоплату');

  final String label;
  const ReliabilityLevel(this.label);

  Color get color => switch (this) {
        ReliabilityLevel.green => const Color(0xFF34C759),
        ReliabilityLevel.yellow => const Color(0xFFFFCC00),
        ReliabilityLevel.red => const Color(0xFFFF2D55),
      };
}

// ===================== MODELS =====================

class BookingItem {
  final String id;
  final DateTime dateTime;
  final String clientName;
  final String phone;
  final String clientInfo;
  final String treatmentNote;
  final double fullPrice;
  final double masterAmount;
  final bool alarmEnabled;
  final AlarmMode alarmMode;
  final DateTime? customAlarmTime;
  final bool alarmFired;
  final bool isArchived;
  final ArchiveStatus archiveStatus;
  final bool paidToBalance;

  const BookingItem({
    required this.id,
    required this.dateTime,
    required this.clientName,
    this.phone = '',
    this.clientInfo = '',
    this.treatmentNote = '',
    required this.fullPrice,
    required this.masterAmount,
    this.alarmEnabled = false,
    this.alarmMode = AlarmMode.before20Min,
    this.customAlarmTime,
    this.alarmFired = false,
    this.isArchived = false,
    this.archiveStatus = ArchiveStatus.completed,
    this.paidToBalance = false,
  });

  DateTime? get effectiveAlarmTime {
    if (!alarmEnabled) return null;
    switch (alarmMode) {
      case AlarmMode.before20Min:
        return dateTime.subtract(const Duration(minutes: 20));
      case AlarmMode.before30Min:
        return dateTime.subtract(const Duration(minutes: 30));
      case AlarmMode.before1Hour:
        return dateTime.subtract(const Duration(hours: 1));
      case AlarmMode.atStartTime:
        return dateTime;
      case AlarmMode.customTime:
        return customAlarmTime ?? dateTime.subtract(const Duration(minutes: 20));
    }
  }

  BookingItem copyWith({
    String? id,
    DateTime? dateTime,
    String? clientName,
    String? phone,
    String? clientInfo,
    String? treatmentNote,
    double? fullPrice,
    double? masterAmount,
    bool? alarmEnabled,
    AlarmMode? alarmMode,
    DateTime? customAlarmTime,
    bool? alarmFired,
    bool? isArchived,
    ArchiveStatus? archiveStatus,
    bool? paidToBalance,
  }) {
    return BookingItem(
      id: id ?? this.id,
      dateTime: dateTime ?? this.dateTime,
      clientName: clientName ?? this.clientName,
      phone: phone ?? this.phone,
      clientInfo: clientInfo ?? this.clientInfo,
      treatmentNote: treatmentNote ?? this.treatmentNote,
      fullPrice: fullPrice ?? this.fullPrice,
      masterAmount: masterAmount ?? this.masterAmount,
      alarmEnabled: alarmEnabled ?? this.alarmEnabled,
      alarmMode: alarmMode ?? this.alarmMode,
      customAlarmTime: customAlarmTime ?? this.customAlarmTime,
      alarmFired: alarmFired ?? this.alarmFired,
      isArchived: isArchived ?? this.isArchived,
      archiveStatus: archiveStatus ?? this.archiveStatus,
      paidToBalance: paidToBalance ?? this.paidToBalance,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'dateTime': dateTime.toIso8601String(),
        'clientName': clientName,
        'phone': phone,
        'clientInfo': clientInfo,
        'treatmentNote': treatmentNote,
        'fullPrice': fullPrice,
        'masterAmount': masterAmount,
        'alarmEnabled': alarmEnabled,
        'alarmMode': alarmMode.name,
        'customAlarmTime': customAlarmTime?.toIso8601String(),
        'alarmFired': alarmFired,
        'isArchived': isArchived,
        'archiveStatus': archiveStatus.name,
        'paidToBalance': paidToBalance,
      };

  factory BookingItem.fromJson(Map<String, dynamic> json) {
    final full = (json['fullPrice'] as num?)?.toDouble() ?? 0.0;
    final master = (json['masterAmount'] as num?)?.toDouble() ?? (full * 0.6);
    return BookingItem(
      id: (json['id'] as String?) ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      dateTime: DateTime.tryParse((json['dateTime'] as String?) ?? '') ??
          DateTime.now(),
      clientName: (json['clientName'] as String?) ?? 'Клиент',
      phone: (json['phone'] as String?) ?? '',
      clientInfo: (json['clientInfo'] as String?) ?? '',
      treatmentNote: (json['treatmentNote'] as String?) ?? '',
      fullPrice: full,
      masterAmount: master,
      alarmEnabled: (json['alarmEnabled'] as bool?) ?? false,
      alarmMode: AlarmMode.fromName(json['alarmMode'] as String?),
      customAlarmTime: json['customAlarmTime'] != null
          ? DateTime.tryParse(json['customAlarmTime'].toString())
          : null,
      alarmFired: (json['alarmFired'] as bool?) ?? false,
      isArchived: (json['isArchived'] as bool?) ?? false,
      archiveStatus: ArchiveStatus.fromName(json['archiveStatus'] as String?),
      paidToBalance: (json['paidToBalance'] as bool?) ?? false,
    );
  }
}

class ClientProfile {
  final String phoneKey;
  final String displayName;
  final String phone;
  final String clientInfo;
  final int visitsCount;
  final double totalEarned;
  final DateTime lastVisit;
  final String lastNote;
  final bool isBlocked;
  final ReliabilityLevel reliability;
  final bool hasDossier;

  const ClientProfile({
    required this.phoneKey,
    required this.displayName,
    required this.phone,
    this.clientInfo = '',
    required this.visitsCount,
    required this.totalEarned,
    required this.lastVisit,
    required this.lastNote,
    required this.isBlocked,
    this.reliability = ReliabilityLevel.green,
    this.hasDossier = false,
  });
}

class ClientDossier {
  final String phoneKey;
  final String name;
  final String phone;
  final String formula; // состав: база, укрепление, материалы
  final String notes; // трещины, аллергии, привычки
  final String preferences; // напитки, цвета, референсы
  final List<String> tags; // для поиска: "нюд", "весна", "розовый"
  final List<String> photoPaths; // До/После

  const ClientDossier({
    required this.phoneKey,
    this.name = '',
    this.phone = '',
    this.formula = '',
    this.notes = '',
    this.preferences = '',
    this.tags = const [],
    this.photoPaths = const [],
  });

  ClientDossier copyWith({
    String? name,
    String? phone,
    String? formula,
    String? notes,
    String? preferences,
    List<String>? tags,
    List<String>? photoPaths,
  }) {
    return ClientDossier(
      phoneKey: phoneKey,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      formula: formula ?? this.formula,
      notes: notes ?? this.notes,
      preferences: preferences ?? this.preferences,
      tags: tags ?? this.tags,
      photoPaths: photoPaths ?? this.photoPaths,
    );
  }

  Map<String, dynamic> toJson() => {
        'phoneKey': phoneKey,
        'name': name,
        'phone': phone,
        'formula': formula,
        'notes': notes,
        'preferences': preferences,
        'tags': tags,
        'photoPaths': photoPaths,
      };

  factory ClientDossier.fromJson(Map<String, dynamic> json) => ClientDossier(
        phoneKey: (json['phoneKey'] as String?) ?? '',
        name: (json['name'] as String?) ?? '',
        phone: (json['phone'] as String?) ?? '',
        formula: (json['formula'] as String?) ?? '',
        notes: (json['notes'] as String?) ?? '',
        preferences: (json['preferences'] as String?) ?? '',
        tags: (json['tags'] as List?)?.map((e) => e.toString()).toList() ?? [],
        photoPaths: (json['photoPaths'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            [],
      );
}

class WalletPoint {
  final DateTime time;
  final double balance;
  final String label;

  const WalletPoint({required this.time, required this.balance, this.label = ''});

  Map<String, dynamic> toJson() =>
      {'time': time.toIso8601String(), 'balance': balance, 'label': label};

  factory WalletPoint.fromJson(Map<String, dynamic> json) => WalletPoint(
        time: DateTime.tryParse((json['time'] as String?) ?? '') ??
            DateTime.now(),
        balance: (json['balance'] as num?)?.toDouble() ?? 0.0,
        label: (json['label'] as String?) ?? '',
      );
}

class AppSettings {
  final double salonPercent;
  final bool darkMode;

  const AppSettings({this.salonPercent = 40.0, this.darkMode = false});

  double get masterFactor =>
      ((100.0 - salonPercent).clamp(0.0, 100.0)) / 100.0;

  AppSettings copyWith({double? salonPercent, bool? darkMode}) => AppSettings(
        salonPercent: salonPercent ?? this.salonPercent,
        darkMode: darkMode ?? this.darkMode,
      );

  Map<String, dynamic> toJson() =>
      {'salonPercent': salonPercent, 'darkMode': darkMode};

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
        salonPercent:
            ((json['salonPercent'] as num?)?.toDouble() ?? 40.0).clamp(0.0, 90.0),
        darkMode: (json['darkMode'] as bool?) ?? false,
      );
}

// ===================== SMART PARSER (текст → запись) =====================

class ParsedBooking {
  DateTime? dateTime;
  String name = '';
  String procedure = '';
  String phone = '';
  double? price;
}

class BookingParser {
  static const _procWords = [
    'снятие', 'френч', 'покрытие', 'гель-лак', 'гель', 'наращивание',
    'дизайн', 'педикюр', 'маникюр', 'ремонт', 'укрепление', 'акригель',
    'акрил', 'нюд', 'стемпинг', 'втирка', 'омбре', 'лунный', 'кошачий',
  ];

  static ParsedBooking parse(String text) {
    final p = ParsedBooking();
    final low = text.toLowerCase();
    final now = DateTime.now();

    final ph = RegExp(r'(\+?3?8?0?\d[\d\s\-()]{7,}\d)').firstMatch(text);
    if (ph != null) p.phone = ph.group(0)!.trim();

    DateTime? base;
    if (low.contains('сегодня')) {
      base = now;
    } else if (low.contains('послезавтра')) {
      base = now.add(const Duration(days: 2));
    } else if (low.contains('завтра')) {
      base = now.add(const Duration(days: 1));
    } else {
      const wd = {
        'понедельник': 1, 'вторник': 2, 'среда': 3, 'четверг': 4,
        'пятница': 5, 'суббота': 6, 'воскресенье': 7, 'вск': 7,
        'пн': 1, 'вт': 2, 'ср': 3, 'чт': 4, 'пт': 5, 'сб': 6, 'вс': 7,
      };
      for (final e in wd.entries) {
        if (low.contains(e.key)) {
          final delta = (e.value - now.weekday + 7) % 7;
          base = now.add(Duration(days: delta == 0 ? 7 : delta));
          break;
        }
      }
    }

    final dm = RegExp(r'\b(\d{1,2})[./](\d{1,2})\b').firstMatch(text);
    if (base == null && dm != null) {
      final day = int.parse(dm.group(1)!), mon = int.parse(dm.group(2)!);
      if (day >= 1 && day <= 31 && mon >= 1 && mon <= 12) {
        var d = DateTime(now.year, mon, day);
        if (d.isBefore(now.subtract(const Duration(days: 1)))) {
          d = DateTime(now.year + 1, mon, day);
        }
        base = d;
      }
    }

    int hour = -1, minute = 0;
    final hm = RegExp(r'\b(\d{1,2})[:.](\d{2})\b').firstMatch(text);
    final hOnly = RegExp(r'(?:в|после|около|с)\s*(\d{1,2})\b').firstMatch(low);
    if (hm != null) {
      hour = int.parse(hm.group(1)!);
      minute = int.parse(hm.group(2)!);
    } else if (hOnly != null) {
      hour = int.parse(hOnly.group(1)!);
    }
    if (hour < 0 && low.contains('вечер')) hour = 18;
    if (hour < 0 && (low.contains('утр') || low.contains('днём'))) hour = 14;
    if (hour > 23) hour = hour % 24;

    if (base != null) {
      p.dateTime = DateTime(base.year, base.month, base.day, hour < 0 ? 15 : hour, minute);
    } else if (hour >= 0) {
      var d = DateTime(now.year, now.month, now.day, hour, minute);
      if (!d.isAfter(now)) d = d.add(const Duration(days: 1));
      p.dateTime = d;
    }

    final hits = <String>[];
    for (final w in _procWords) {
      if (low.contains(w) && !hits.contains(w)) hits.add(w);
    }
    p.procedure = hits.take(3).join(', ');

    final pr = RegExp(r'\b(\d{3,5})\b')
        .allMatches(text)
        .map((m) => int.parse(m.group(1)!))
        .where((v) => v >= 100 && v <= 99999)
        .toList();
    if (pr.isNotEmpty) p.price = pr.first.toDouble();

    final nm = RegExp(r'(?:меня зовут|зовут|это)\s+([А-ЯЁA-Z][\w-]{1,20})')
            .firstMatch(text) ??
        RegExp(r'^\s*([А-ЯЁ][\w-]{1,20})\s*[,.!]').firstMatch(text);
    if (nm != null) p.name = nm.group(1)!;

    return p;
  }
}

// ===================== HELPERS =====================

String normalizePhoneKey(String raw) => raw.replaceAll(RegExp(r'[^0-9]'), '');

class PhoneHelper {
  /// Открывает стандартный набор с подставленным номером.
  static Future<void> dial(BuildContext context, String phone) async {
    final clean = phone.trim();
    if (clean.isEmpty) return;

    await Clipboard.setData(ClipboardData(text: clean));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
          content: Text('Номер $clean скопирован • открываю набор…'),
        ),
      );
    }

    final uri = Uri.parse('tel:${clean.replaceAll(RegExp(r'[^0-9+]'), '')}');
    try {
      await launchUrl(uri);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text('Телефон не открылся — номер в буфере обмена'),
          ),
        );
      }
    }
  }
}

class NotificationService {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _initialized = false;

  static Future<void> init() async {
    if (_initialized) return;
    tz.initializeTimeZones();

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    await _plugin.initialize(
      const InitializationSettings(
        android: androidSettings,
        iOS: darwinSettings,
      ),
    );

    final iosImpl = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    await iosImpl?.requestPermissions(
      alert: true,
      badge: true,
      sound: true,
    );

    _initialized = true;
  }

  static int _notificationIdFor(String bookingId) =>
      bookingId.hashCode.abs() % 2000000000 + 100;

  static Future<void> cancel(String bookingId) async {
    try {
      await _plugin.cancel(_notificationIdFor(bookingId));
    } catch (_) {}
  }

  static Future<void> syncBooking(BookingItem item) async {
    final notifId = _notificationIdFor(item.id);
    try {
      await _plugin.cancel(notifId);
    } catch (_) {}

    if (item.isArchived || !item.alarmEnabled) return;
    final ringAt = item.effectiveAlarmTime;
    if (ringAt == null || !ringAt.isAfter(DateTime.now())) return;

    try {
      final scheduled = tz.TZDateTime.from(ringAt, tz.local);
      await _plugin.zonedSchedule(
        notifId,
        'Будильник • ${item.clientName}',
        item.treatmentNote.isNotEmpty
            ? '${item.treatmentNote} • Запись ${DateFormat('HH:mm').format(item.dateTime)}'
            : 'Запись в ${DateFormat('HH:mm').format(item.dateTime)}',
        scheduled,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'manicure_alarm_channel',
            'Будильники записей',
            channelDescription: 'Сигналы о предстоящих клиентах',
            importance: Importance.max,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    } catch (_) {}
  }

  static Future<void> triggerAlarmNow(
    BuildContext context, {
    String title = 'Будильник записи',
    String body = 'Проверка сигнала будильника',
  }) async {
    if (!context.mounted) return;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'alarm',
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (ctx, _, __) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(title),
        content: Text(body),
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFF2D55),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Понятно'),
          ),
        ],
      ),
      transitionBuilder: (ctx, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }
}

class AppStorage {
  static const _kBookings = 'manicure_bookings_v4';
  static const _kWallet = 'manicure_wallet_v4';
  static const _kHistory = 'manicure_wallet_history_v4';
  static const _kSettings = 'manicure_settings_v4';
  static const _kBlocked = 'manicure_blocked_phones_v4';
  static const _kDossiers = 'manicure_dossiers_v1';

  static Future<List<BookingItem>> loadBookings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kBookings);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((e) => BookingItem.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveBookings(List<BookingItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _kBookings, jsonEncode(items.map((e) => e.toJson()).toList()));
  }

  static Future<double> loadWalletBalance() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble(_kWallet) ?? 0.0;
  }

  static Future<void> saveWalletBalance(double value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kWallet, value);
  }

  static Future<List<WalletPoint>> loadWalletHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kHistory);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((e) => WalletPoint.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveWalletHistory(List<WalletPoint> points) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _kHistory, jsonEncode(points.map((e) => e.toJson()).toList()));
  }

  static Future<AppSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kSettings);
    if (raw == null || raw.isEmpty) return const AppSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const AppSettings();
      return AppSettings.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return const AppSettings();
    }
  }

  static Future<void> saveSettings(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSettings, jsonEncode(settings.toJson()));
  }

  static Future<Set<String>> loadBlockedPhones() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_kBlocked) ?? []).toSet();
  }

  static Future<void> saveBlockedPhones(Set<String> blocked) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kBlocked, blocked.toList());
  }

  static Future<Map<String, ClientDossier>> loadDossiers() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kDossiers);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return decoded.map((k, v) => MapEntry(
            k.toString(),
            ClientDossier.fromJson(Map<String, dynamic>.from(v as Map)),
          ));
    } catch (_) {
      return {};
    }
  }

  static Future<void> saveDossiers(Map<String, ClientDossier> map) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kDossiers,
      jsonEncode(map.map((k, v) => MapEntry(k, v.toJson()))),
    );
  }
}

// ===================== APP ROOT =====================

class ManicureNotebookApp extends StatefulWidget {
  const ManicureNotebookApp({super.key});

  static _ManicureNotebookAppState? of(BuildContext context) =>
      context.findAncestorStateOfType<_ManicureNotebookAppState>();

  @override
  State<ManicureNotebookApp> createState() => _ManicureNotebookAppState();
}

class _ManicureNotebookAppState extends State<ManicureNotebookApp> {
  ThemeMode _themeMode = ThemeMode.light;

  void setDarkMode(bool dark) {
    setState(() {
      _themeMode = dark ? ThemeMode.dark : ThemeMode.light;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Блокнот мастера',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      // Пункт 2: всё приложение крупнее на 20%
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(
          textScaler: TextScaler.linear(
              1.2 * MediaQuery.textScalerOf(ctx).scaleFactor),
        ),
        child: child ?? const SizedBox.shrink(),
      ),
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFFF2D55),
          brightness: Brightness.light,
          surface: const Color(0xFFFFFFFF),
        ),
        scaffoldBackgroundColor: const Color(0xFFF2F2F7),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFFF2D55),
          brightness: Brightness.dark,
          surface: const Color(0xFF1C1C1E),
        ),
        scaffoldBackgroundColor: const Color(0xFF000000),
      ),
      home: const MasterHomeScreen(),
    );
  }
}

// ===================== HOME =====================

class MasterHomeScreen extends StatefulWidget {
  const MasterHomeScreen({super.key});

  @override
  State<MasterHomeScreen> createState() => _MasterHomeScreenState();
}

class _MasterHomeScreenState extends State<MasterHomeScreen>
    with WidgetsBindingObserver {
  int _tabIndex = 0;
  int _prevTabIndex = 0;
  int _clientSubTab = 0; // 0 = История, 1 = Досье
  String _dossierSearch = '';
  bool _loading = true;
  List<BookingItem> _bookings = [];
  double _walletBalance = 0.0;
  List<WalletPoint> _walletHistory = [];
  AppSettings _settings = const AppSettings();
  Set<String> _blockedPhones = {};
  Map<String, ClientDossier> _dossiers = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadAndSync(initial: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadAndSync(initial: false);
    }
  }

  Future<void> _recordWalletPoint(double newBalance, String label) async {
    final next = [
      ..._walletHistory,
      WalletPoint(time: DateTime.now(), balance: newBalance, label: label),
    ];
    final trimmed =
        next.length > 60 ? next.sublist(next.length - 60) : next;
    await AppStorage.saveWalletHistory(trimmed);
    if (mounted) setState(() => _walletHistory = trimmed);
  }

  Future<void> _loadAndSync({required bool initial}) async {
    final list = await AppStorage.loadBookings();
    var wallet = await AppStorage.loadWalletBalance();
    final history = await AppStorage.loadWalletHistory();
    final sett = await AppStorage.loadSettings();
    final blocked = await AppStorage.loadBlockedPhones();
    final dossiers = await AppStorage.loadDossiers();

    if (initial && mounted) {
      ManicureNotebookApp.of(context)?.setDarkMode(sett.darkMode);
      _walletHistory = history.isEmpty
          ? [WalletPoint(time: DateTime.now(), balance: wallet, label: 'Старт')]
          : history;
    }

    final now = DateTime.now();
    bool changed = false;
    bool walletChanged = false;
    final nextList = <BookingItem>[];
    final dueAlarms = <BookingItem>[];

    for (final item in list) {
      var current = item;
      final alarmAt = current.effectiveAlarmTime;

      if (!current.isArchived &&
          current.alarmEnabled &&
          !current.alarmFired &&
          alarmAt != null &&
          !alarmAt.isAfter(now) &&
          now.difference(alarmAt) <= const Duration(minutes: 15)) {
        current = current.copyWith(alarmFired: true);
        changed = true;
        dueAlarms.add(current);
      }

      if (!current.isArchived && !current.dateTime.isAfter(now)) {
        await NotificationService.cancel(current.id);
        if (!current.paidToBalance) {
          wallet += current.masterAmount;
          walletChanged = true;
        }
        current = current.copyWith(
          isArchived: true,
          archiveStatus: ArchiveStatus.completed,
          paidToBalance: true,
          alarmEnabled: false,
        );
        changed = true;
      }

      nextList.add(current);
    }

    if (changed || initial) {
      await AppStorage.saveBookings(nextList);
      await AppStorage.saveWalletBalance(wallet);
    }
    if (walletChanged) {
      await _recordWalletPoint(wallet, 'Автозавершение записи');
    }

    if (!mounted) return;
    setState(() {
      _bookings = nextList;
      _walletBalance = wallet;
      _settings = sett;
      _blockedPhones = blocked;
      _dossiers = dossiers;
      _loading = false;
    });

    for (final alarmItem in dueAlarms) {
      if (!mounted) break;
      await NotificationService.triggerAlarmNow(
        context,
        title: 'Будильник • ${alarmItem.clientName}',
        body: alarmItem.treatmentNote.isNotEmpty
            ? '${alarmItem.treatmentNote} • Запись в ${DateFormat('HH:mm').format(alarmItem.dateTime)}'
            : 'Запись в ${DateFormat('HH:mm').format(alarmItem.dateTime)}',
      );
    }
  }

  ReliabilityLevel _reliability(List<BookingItem> items) {
    final noShow =
        items.where((i) => i.archiveStatus == ArchiveStatus.noShow).length;
    final cancels =
        items.where((i) => i.archiveStatus == ArchiveStatus.deletedManual)
            .length;
    if (noShow >= 2 || noShow + cancels >= 3) return ReliabilityLevel.red;
    if (noShow == 1 || cancels >= 2) return ReliabilityLevel.yellow;
    return ReliabilityLevel.green;
  }

  List<ClientProfile> _buildClients(List<BookingItem> all,
      {required bool blockedOnly}) {
    final map = <String, List<BookingItem>>{};
    for (final b in all) {
      final cleanPhone = b.phone.trim();
      if (cleanPhone.isEmpty) continue;
      final key = normalizePhoneKey(cleanPhone);
      if (key.isEmpty) continue;
      map.putIfAbsent(key, () => []).add(b);
    }

    final clients = map.entries
        .where((entry) => _blockedPhones.contains(entry.key) == blockedOnly)
        .map((entry) {
      final items = entry.value
        ..sort((a, b) => b.dateTime.compareTo(a.dateTime));
      final latest = items.first;

      final infoList = items
          .map((i) => i.clientInfo.trim())
          .where((s) => s.isNotEmpty)
          .toList();

      final countedItems =
          items.where((i) => i.archiveStatus != ArchiveStatus.noShow).toList();
      final earned =
          countedItems.fold<double>(0.0, (sum, i) => sum + i.masterAmount);

      return ClientProfile(
        phoneKey: entry.key,
        displayName: latest.clientName,
        phone: latest.phone.trim(),
        clientInfo: infoList.isNotEmpty ? infoList.first : '',
        visitsCount: countedItems.length,
        totalEarned: earned,
        lastVisit: latest.dateTime,
        lastNote: latest.treatmentNote,
        isBlocked: blockedOnly,
        reliability: _reliability(items),
        hasDossier: _dossiers.containsKey(entry.key),
      );
    }).toList();

    clients.sort((a, b) => b.lastVisit.compareTo(a.lastVisit));
    return clients;
  }

  List<BookingItem> _visitsOf(ClientProfile c) => _bookings
      .where((b) => normalizePhoneKey(b.phone).isNotEmpty &&
          normalizePhoneKey(b.phone) == c.phoneKey)
      .toList()
    ..sort((a, b) => b.dateTime.compareTo(a.dateTime));

  Future<void> _toggleBlockClient(ClientProfile client) async {
    final nextBlocked = Set<String>.from(_blockedPhones);
    final nowBlocked = !nextBlocked.contains(client.phoneKey);
    if (nowBlocked) {
      nextBlocked.add(client.phoneKey);
    } else {
      nextBlocked.remove(client.phoneKey);
    }
    await AppStorage.saveBlockedPhones(nextBlocked);
    if (!mounted) return;
    setState(() => _blockedPhones = nextBlocked);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(nowBlocked
            ? '${client.displayName} добавлен в чёрный список'
            : '${client.displayName} убран из чёрного списка'),
      ),
    );
  }

  Future<void> createBooking({BookingItem? preset}) async {
    final created = await showModalBottomSheet<BookingItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) =>
          _CreateBookingSheet(settings: _settings, preset: preset),
    );

    if (created == null) return;

    final now = DateTime.now();
    final alreadyPassed = !created.dateTime.isAfter(now);
    final savedItem = created.copyWith(
      isArchived: alreadyPassed,
      archiveStatus: ArchiveStatus.completed,
      paidToBalance: alreadyPassed,
    );

    final nextList = [..._bookings, savedItem]
      ..sort((a, b) => a.dateTime.compareTo(b.dateTime));
    final nextWallet = alreadyPassed
        ? _walletBalance + savedItem.masterAmount
        : _walletBalance;

    await AppStorage.saveBookings(nextList);
    await AppStorage.saveWalletBalance(nextWallet);
    if (alreadyPassed) {
      await _recordWalletPoint(nextWallet, 'Запись: ${savedItem.clientName}');
    } else {
      await NotificationService.syncBooking(savedItem);
    }

    if (!mounted) return;
    setState(() {
      _bookings = nextList;
      _walletBalance = nextWallet;
      _tabIndex = alreadyPassed ? 5 : 0;
    });
  }

  Future<void> _openSmartBooking() async {
    final draft = await showModalBottomSheet<BookingItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _SmartBookingSheet(settings: _settings),
    );
    if (draft == null) return;
    await createBooking(preset: draft);
  }

  Future<void> _openBookingDetails(BookingItem item) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _BookingDetailsSheet(
        item: item,
        onCall: () => PhoneHelper.dial(context, item.phone),
      ),
    );

    if (action == null) return;

    if (action == 'archive_manual' || action == 'no_show') {
      final isNoShow = action == 'no_show';
      await NotificationService.cancel(item.id);
      var nextWallet = _walletBalance;
      bool refunded = false;

      final nextList = _bookings.map((b) {
        if (b.id != item.id) return b;
        if (b.paidToBalance) {
          nextWallet -= b.masterAmount;
          refunded = true;
        }
        return b.copyWith(
          isArchived: true,
          archiveStatus:
              isNoShow ? ArchiveStatus.noShow : ArchiveStatus.deletedManual,
          alarmEnabled: false,
          paidToBalance: false,
        );
      }).toList();

      await AppStorage.saveBookings(nextList);
      await AppStorage.saveWalletBalance(nextWallet);
      if (refunded) {
        await _recordWalletPoint(
          nextWallet,
          isNoShow
              ? 'Клиент не пришёл: ${item.clientName}'
              : 'Снятие за удалённую запись',
        );
      }
      if (!mounted) return;
      setState(() {
        _bookings = nextList;
        _walletBalance = nextWallet;
      });
      if (isNoShow) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.floating,
            content:
                Text('Отмечено: клиент не пришёл (деньги и визит не считаются)'),
          ),
        );
      }
    }
  }

  Future<void> _updateBooking(BookingItem updated) async {
    final nextList =
        _bookings.map((b) => b.id == updated.id ? updated : b).toList();
    await AppStorage.saveBookings(nextList);
    await NotificationService.syncBooking(updated);
    if (!mounted) return;
    setState(() => _bookings = nextList);
  }

  Future<void> _pickCustomAlarmTime(BookingItem item) async {
    final base = item.customAlarmTime ??
        item.dateTime.subtract(const Duration(minutes: 20));
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (picked == null) return;
    final chosen = DateTime(item.dateTime.year, item.dateTime.month,
        item.dateTime.day, picked.hour, picked.minute);
    await _updateBooking(item.copyWith(
      alarmEnabled: true,
      alarmMode: AlarmMode.customTime,
      customAlarmTime: chosen,
      alarmFired: false,
    ));
  }

  Future<void> _openClientMenu(ClientProfile client) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _ClientMenuSheet(
        client: client,
        visits: _visitsOf(client),
        dossier: _dossiers[client.phoneKey],
      ),
    );

    if (action == null) return;
    if (action == 'block') {
      await _toggleBlockClient(client);
    } else if (action == 'dossier') {
      await _openDossierEditor(client);
    }
  }

  Future<void> _openDossierEditor(ClientProfile client,
      {ClientDossier? existing}) async {
    final saved = await showModalBottomSheet<ClientDossier>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _DossierEditorSheet(
        phoneKey: client.phoneKey,
        name: client.displayName,
        phone: client.phone,
        initial: existing ?? _dossiers[client.phoneKey],
      ),
    );
    if (saved == null) return;
    final next = Map<String, ClientDossier>.from(_dossiers);
    next[saved.phoneKey] = saved;
    await AppStorage.saveDossiers(next);
    if (!mounted) return;
    setState(() => _dossiers = next);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('Досье «${saved.name}» сохранено'),
      ),
    );
  }

  Future<void> _editWalletWithPin() async {
    final pinCtrl = TextEditingController();
    final amountCtrl =
        TextEditingController(text: _walletBalance.toStringAsFixed(0));

    final result = await showDialog<double>(
      context: context,
      builder: (ctx) {
        String? errorText;
        return StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            backgroundColor: Theme.of(context).colorScheme.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: const Text('Редактировать кошелёк'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: pinCtrl,
                  keyboardType: TextInputType.number,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: 'Пароль доступа',
                    errorText: errorText,
                    border:
                        OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Новая сумма чистой прибыли',
                    border:
                        OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Отмена'),
              ),
              FilledButton(
                onPressed: () {
                  if (pinCtrl.text.trim() != '2005') {
                    setDialogState(() => errorText = 'Неверный пароль');
                    return;
                  }
                  final parsed = double.tryParse(
                      amountCtrl.text.replaceAll(',', '.').trim());
                  if (parsed == null || parsed < 0) {
                    setDialogState(() => errorText = 'Введи корректную сумму');
                    return;
                  }
                  Navigator.pop(ctx, parsed);
                },
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFFF2D55),
                  foregroundColor: Colors.white,
                ),
                child: const Text('Сохранить'),
              ),
            ],
          ),
        );
      },
    );

    if (result == null) return;
    await AppStorage.saveWalletBalance(result);
    await _recordWalletPoint(result, 'Ручная правка');
    if (!mounted) return;
    setState(() => _walletBalance = result);
  }

  Future<void> openSettings() async {
    final updated = await showModalBottomSheet<AppSettings>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _SettingsSheet(settings: _settings),
    );
    if (updated == null) return;
    await AppStorage.saveSettings(updated);
    ManicureNotebookApp.of(context)?.setDarkMode(updated.darkMode);
    if (!mounted) return;
    setState(() => _settings = updated);
  }

  // ---------- TAB CONTENT ----------

  Widget _clientsTab(List<ClientProfile> activeClients) {
    final dossiers = _dossiers.values.toList()
      ..sort((a, b) => b.name.compareTo(a.name));

    final filteredDossiers = _dossierSearch.trim().isEmpty
        ? dossiers
        : dossiers.where((d) {
            final q = _dossierSearch.toLowerCase();
            final visits = _bookings
                .where((b) => normalizePhoneKey(b.phone) == d.phoneKey)
                .map((b) => '${b.treatmentNote} ${b.clientName}')
                .join(' ')
                .toLowerCase();
            return '${d.name} ${d.formula} ${d.notes} ${d.preferences} ${d.tags.join(' ')} $visits'
                .toLowerCase()
                .contains(q);
          }).toList();

    return Column(
      key: const ValueKey('tab_2'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionTitle(
          title: 'Клиенты',
          subtitle: 'История визитов и досье с формулой ногтей',
        ),
        const SizedBox(height: 10),
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(
                value: 0,
                icon: Icon(Icons.history),
                label: Text('История клиентов')),
            ButtonSegment(
                value: 1,
                icon: Icon(Icons.book_outlined),
                label: Text('Досье')),
          ],
          selected: {_clientSubTab},
          onSelectionChanged: (s) =>
              setState(() => _clientSubTab = s.first),
        ),
        const SizedBox(height: 12),
        if (_clientSubTab == 0) ...[
          if (activeClients.isEmpty)
            const _EmptyCard(
                text:
                    'Активных клиентов с номером пока нет.\nУкажи номер при записи — клиент появится здесь.')
          else
            ...activeClients.asMap().entries.map(
                  (entry) => _AnimatedEntry(
                    index: entry.key,
                    child: _ClientCard(
                      client: entry.value,
                      onOpen: () => _openClientMenu(entry.value),
                      onCall: () =>
                          PhoneHelper.dial(context, entry.value.phone),
                    ),
                  ),
                ),
        ] else ...[
          TextField(
            onChanged: (v) => setState(() => _dossierSearch = v),
            decoration: InputDecoration(
              hintText: 'Поиск: «Аня весна», «розовый с блестками»…',
              prefixIcon: const Icon(Icons.search),
              filled: true,
              fillColor:
                  Theme.of(context).colorScheme.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (filteredDossiers.isEmpty)
            const _EmptyCard(
                text:
                    'Досье пока нет.\nОткрой клиента во вкладке «История клиентов»\nи нажми «Перевести в досье».')
          else
            ...filteredDossiers.asMap().entries.map(
                  (entry) => _AnimatedEntry(
                    index: entry.key,
                    child: _DossierCard(
                      dossier: entry.value,
                      visits: _bookings
                          .where((b) =>
                              normalizePhoneKey(b.phone) ==
                              entry.value.phoneKey)
                          .toList(),
                      onTap: () => _openDossierEditor(
                        ClientProfile(
                          phoneKey: entry.value.phoneKey,
                          displayName: entry.value.name,
                          phone: entry.value.phone,
                          visitsCount: 0,
                          totalEarned: 0,
                          lastVisit: DateTime.now(),
                          lastNote: '',
                          isBlocked: false,
                        ),
                        existing: entry.value,
                      ),
                    ),
                  ),
                ),
        ],
      ],
    );
  }

  Widget _buildTabContent({
    required List<BookingItem> upcoming,
    required List<BookingItem> archive,
    required List<ClientProfile> activeClients,
    required List<ClientProfile> blockedClients,
    required int completedCount,
  }) {
    switch (_tabIndex) {
      case 0:
        return Column(
          key: const ValueKey('tab_0'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _SectionTitle(
              title: 'Предстоящие записи',
              subtitle:
                  'Нажми на запись, чтобы открыть описание или отправить в архив',
            ),
            const SizedBox(height: 10),
            if (upcoming.isEmpty)
              const _EmptyCard(
                text:
                    'Пока нет предстоящих записей.\nНажми «+ Запись» или «Запись по ГС», чтобы добавить клиента.',
              )
            else
              ...upcoming.asMap().entries.map(
                    (entry) => _AnimatedEntry(
                      index: entry.key,
                      child: _ScheduleTile(
                        item: entry.value,
                        onTap: () => _openBookingDetails(entry.value),
                        onPhoneTap: () =>
                            PhoneHelper.dial(context, entry.value.phone),
                      ),
                    ),
                  ),
          ],
        );
      case 1:
        return Column(
          key: const ValueKey('tab_1'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _SectionTitle(
              title: 'Режим будильника',
              subtitle: 'Включи нужную запись и выбери время сигнала',
            ),
            const SizedBox(height: 10),
            if (upcoming.isEmpty)
              const _EmptyCard(
                text:
                    'Нет активных записей для будильника.\nСоздай запись во вкладке «Записи».',
              )
            else
              ...upcoming.asMap().entries.map(
                    (entry) {
                      final b = entry.value;
                      return _AnimatedEntry(
                        index: entry.key,
                        child: _AlarmControlCard(
                          item: b,
                          onToggle: (val) => _updateBooking(
                              b.copyWith(alarmEnabled: val, alarmFired: false)),
                          onSelectMode: (mode) {
                            if (mode == AlarmMode.customTime) {
                              _pickCustomAlarmTime(b);
                            } else {
                              _updateBooking(b.copyWith(
                                alarmEnabled: true,
                                alarmMode: mode,
                                alarmFired: false,
                              ));
                            }
                          },
                          onPickCustomTime: () => _pickCustomAlarmTime(b),
                        ),
                      );
                    },
                  ),
          ],
        );
      case 2:
        return _clientsTab(activeClients);
      case 3:
        return Column(
          key: const ValueKey('tab_3'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _SectionTitle(
              title: 'Чёрный список',
              subtitle: 'Заблокированные контакты клиентов',
            ),
            const SizedBox(height: 10),
            if (blockedClients.isEmpty)
              const _EmptyCard(
                text:
                    'Чёрный список пуст.\nКнопка блокировки — в меню клиента.',
              )
            else
              ...blockedClients.asMap().entries.map(
                    (entry) => _AnimatedEntry(
                      index: entry.key,
                      child: _ClientCard(
                        client: entry.value,
                        onOpen: () => _openClientMenu(entry.value),
                        onCall: () =>
                            PhoneHelper.dial(context, entry.value.phone),
                      ),
                    ),
                  ),
          ],
        );
      case 4:
        return Column(
          key: const ValueKey('tab_4'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _SectionTitle(
              title: 'Кошелёк',
              subtitle: 'Чистая прибыль мастера и график изменения баланса',
            ),
            const SizedBox(height: 10),
            _AnimatedEntry(
              index: 0,
              child: _WalletCard(
                balance: _walletBalance,
                salonPercent: _settings.salonPercent,
                completedVisits: completedCount,
                history: _walletHistory,
                onEdit: _editWalletWithPin,
              ),
            ),
          ],
        );
      default:
        return Column(
          key: const ValueKey('tab_5'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _SectionTitle(
              title: 'Архив записей',
              subtitle: 'Дата визита, статус и отметка «Клиент не пришёл»',
            ),
            const SizedBox(height: 10),
            if (archive.isEmpty)
              const _EmptyCard(
                text:
                    'Архив пуст.\nВыполненные и удалённые записи появятся здесь.',
              )
            else
              ...archive.asMap().entries.map(
                    (entry) => _AnimatedEntry(
                      index: entry.key,
                      child: _ScheduleTile(
                        item: entry.value,
                        isArchive: true,
                        onTap: () => _openBookingDetails(entry.value),
                        onPhoneTap: () =>
                            PhoneHelper.dial(context, entry.value.phone),
                      ),
                    ),
                  ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final upcoming = _bookings.where((b) => !b.isArchived).toList()
      ..sort((a, b) => a.dateTime.compareTo(b.dateTime));
    final archive = _bookings.where((b) => b.isArchived).toList()
      ..sort((a, b) => b.dateTime.compareTo(a.dateTime));
    final activeClients = _buildClients(_bookings, blockedOnly: false);
    final blockedClients = _buildClients(_bookings, blockedOnly: true);
    final completedCount = archive
        .where((b) => b.archiveStatus == ArchiveStatus.completed)
        .length;

    // Пункт 3: направление анимации вкл/выкл
    final dir = _tabIndex >= _prevTabIndex ? 1.0 : -1.0;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Блокнот мастера',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: _settings.darkMode ? 'Светлая тема' : 'Тёмная тема',
            onPressed: () async {
              final next = _settings.copyWith(darkMode: !_settings.darkMode);
              await AppStorage.saveSettings(next);
              ManicureNotebookApp.of(context)?.setDarkMode(next.darkMode);
              if (mounted) setState(() => _settings = next);
            },
            icon: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              transitionBuilder: (child, anim) =>
                  RotationTransition(turns: anim, child: child),
              child: Icon(
                _settings.darkMode
                    ? Icons.light_mode_outlined
                    : Icons.dark_mode_outlined,
                key: ValueKey(_settings.darkMode),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Настройки',
            onPressed: openSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      floatingActionButton: _tabIndex == 0
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FloatingActionButton.small(
                  heroTag: 'gs',
                  tooltip: 'Запись по голосовому / тексту',
                  onPressed: _openSmartBooking,
                  backgroundColor: const Color(0xFF5E5CE6),
                  foregroundColor: Colors.white,
                  child: const Icon(Icons.mic_rounded),
                ),
                const SizedBox(height: 12),
                FloatingActionButton.extended(
                  heroTag: 'add',
                  onPressed: () => createBooking(),
                  backgroundColor: const Color(0xFFFF2D55),
                  foregroundColor: Colors.white,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text(
                    'Запись',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        indicatorColor: const Color(0xFFFFE5EC),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        onDestinationSelected: (idx) => setState(() {
          _prevTabIndex = _tabIndex;
          _tabIndex = idx;
        }),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.event_note_outlined),
            selectedIcon:
                const Icon(Icons.event_note, color: Color(0xFFFF2D55)),
            label: 'Записи (${upcoming.length})',
          ),
          const NavigationDestination(
            icon: Icon(Icons.alarm_outlined),
            selectedIcon: Icon(Icons.alarm, color: Color(0xFFFF2D55)),
            label: 'Будильник',
          ),
          NavigationDestination(
            icon: const Icon(Icons.contacts_outlined),
            selectedIcon:
                const Icon(Icons.contacts, color: Color(0xFFFF2D55)),
            label: 'Клиенты (${activeClients.length})',
          ),
          NavigationDestination(
            icon: const Icon(Icons.block_outlined),
            selectedIcon: const Icon(Icons.block, color: Color(0xFFFF2D55)),
            label: 'Блок (${blockedClients.length})',
          ),
          const NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon:
                Icon(Icons.account_balance_wallet, color: Color(0xFFFF2D55)),
            label: 'Кошелёк',
          ),
          NavigationDestination(
            icon: const Icon(Icons.history_outlined),
            selectedIcon:
                const Icon(Icons.history, color: Color(0xFFFF2D55)),
            label: 'Архив (${archive.length})',
          ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: () => _loadAndSync(initial: true),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 120),
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 340),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: Offset(dir * 0.12, 0.03),
                            end: Offset.zero,
                          ).animate(anim),
                          child: ScaleTransition(
                            scale: Tween<double>(begin: 0.96, end: 1.0)
                                .animate(anim),
                            child: child,
                          ),
                        ),
                      ),
                      child: _buildTabContent(
                        upcoming: upcoming,
                        archive: archive,
                        activeClients: activeClients,
                        blockedClients: blockedClients,
                        completedCount: completedCount,
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

// ===================== WIDGETS =====================

class _AnimatedEntry extends StatelessWidget {
  final int index;
  final Widget child;

  const _AnimatedEntry({required this.index, required this.child});

  @override
  Widget build(BuildContext context) {
    final delayMs = (index * 35).clamp(0, 240);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: 240 + delayMs),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, (1.0 - value) * 10),
            child: child,
          ),
        );
      },
    );
  }
}

class _ReliabilityDot extends StatelessWidget {
  final ReliabilityLevel level;
  const _ReliabilityDot(this.level);

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: level.label,
      child: Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: level.color,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: level.color.withValues(alpha: 0.5),
              blurRadius: 6,
            ),
          ],
        ),
      ),
    );
  }
}

class _WalletCard extends StatelessWidget {
  final double balance;
  final double salonPercent;
  final int completedVisits;
  final List<WalletPoint> history;
  final VoidCallback onEdit;

  const _WalletCard({
    required this.balance,
    required this.salonPercent,
    required this.completedVisits,
    required this.history,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final points = history.isEmpty
        ? [WalletPoint(time: DateTime.now(), balance: balance)]
        : history;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'ЧИСТАЯ ПРИБЫЛЬ (−${salonPercent.toStringAsFixed(0)}% САЛОНУ)',
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: Color(0xFF8E8E93),
            ),
          ),
          const SizedBox(height: 8),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: balance, end: balance),
            duration: const Duration(milliseconds: 350),
            builder: (context, animatedBalance, _) => Text(
              animatedBalance.toStringAsFixed(0),
              style: const TextStyle(
                fontSize: 36,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.6,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Выполнено записей: $completedVisits',
            style: const TextStyle(fontSize: 13, color: Color(0xFF8E8E93)),
          ),
          const SizedBox(height: 14),
          FilledButton.tonalIcon(
            onPressed: onEdit,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFFE5EC),
              foregroundColor: const Color(0xFFFF2D55),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: const Icon(Icons.lock_outline, size: 18),
            label: const Text('Редактировать баланс',
                style: TextStyle(fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 20),
          const Text('Динамика баланса',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          SizedBox(
            height: 130,
            width: double.infinity,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.0, end: 1.0),
              duration: const Duration(milliseconds: 500),
              curve: Curves.easeOutCubic,
              builder: (context, progress, _) => CustomPaint(
                painter: _WalletChartPainter(points: points, progress: progress),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WalletChartPainter extends CustomPainter {
  final List<WalletPoint> points;
  final double progress;

  _WalletChartPainter({required this.points, this.progress = 1.0});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final values = points.map((p) => p.balance).toList();
    double minVal = values.reduce(math.min);
    double maxVal = values.reduce(math.max);
    if ((maxVal - minVal).abs() < 1e-6) {
      minVal -= 100;
      maxVal += 100;
    }

    const padTop = 10.0;
    const padBottom = 10.0;
    final usableH = (size.height - padTop - padBottom).clamp(1.0, size.height);

    Offset pointAt(int index) {
      final x = points.length == 1
          ? size.width / 2
          : (index / (points.length - 1)) * size.width;
      final norm = ((points[index].balance - minVal) / (maxVal - minVal))
          .clamp(0.0, 1.0);
      final targetY = padTop + (1.0 - norm) * usableH;
      final baselineY = padTop + usableH;
      final y = baselineY + (targetY - baselineY) * progress;
      return Offset(x, y);
    }

    final linePath = Path();
    final fillPath = Path();

    for (int i = 0; i < points.length; i++) {
      final pt = pointAt(i);
      if (i == 0) {
        linePath.moveTo(pt.dx, pt.dy);
        fillPath.moveTo(pt.dx, size.height);
        fillPath.lineTo(pt.dx, pt.dy);
      } else {
        linePath.lineTo(pt.dx, pt.dy);
        fillPath.lineTo(pt.dx, pt.dy);
      }
    }

    fillPath.lineTo(pointAt(points.length - 1).dx, size.height);
    fillPath.close();

    final fillPaint = Paint()
      ..style = PaintingStyle.fill
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          const Color(0xFFFF2D55).withValues(alpha: 0.28),
          const Color(0xFFFF2D55).withValues(alpha: 0.02),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    canvas.drawPath(fillPath, fillPaint);

    final linePaint = Paint()
      ..color = const Color(0xFFFF2D55)
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(linePath, linePaint);

    final dotPaint = Paint()..color = const Color(0xFFFF2D55);
    for (int i = 0; i < points.length; i++) {
      canvas.drawCircle(
          pointAt(i), i == points.length - 1 ? 4.2 : 2.5, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _WalletChartPainter oldDelegate) =>
      oldDelegate.points != points || oldDelegate.progress != progress;
}

class _SectionTitle extends StatelessWidget {
  final String title;
  final String subtitle;

  const _SectionTitle({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 2),
        Text(subtitle,
            style: const TextStyle(fontSize: 13, color: Color(0xFF8E8E93))),
      ],
    );
  }
}

class _EmptyCard extends StatelessWidget {
  final String text;
  const _EmptyCard({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(
            fontSize: 14, height: 1.4, color: Color(0xFF8E8E93)),
      ),
    );
  }
}

class _ScheduleTile extends StatelessWidget {
  final BookingItem item;
  final bool isArchive;
  final VoidCallback onTap;
  final VoidCallback onPhoneTap;

  const _ScheduleTile({
    required this.item,
    this.isArchive = false,
    required this.onTap,
    required this.onPhoneTap,
  });

  @override
  Widget build(BuildContext context) {
    final timeStr = isArchive
        ? DateFormat('dd.MM.yyyy • HH:mm').format(item.dateTime)
        : DateFormat('dd.MM • HH:mm').format(item.dateTime);
    final alarmText = item.effectiveAlarmTime != null
        ? 'Сигнал ${DateFormat('HH:mm').format(item.effectiveAlarmTime!)}'
        : 'Без сигнала';
    final isNoShow = item.archiveStatus == ArchiveStatus.noShow;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: ListTile(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        onTap: onTap,
        leading: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: isArchive
                ? const Color(0xFF8E8E93).withValues(alpha: 0.15)
                : const Color(0xFFFFE5EC),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            isArchive ? DateFormat('dd.MM').format(item.dateTime) : timeStr,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: isArchive
                  ? const Color(0xFF8E8E93)
                  : const Color(0xFFFF2D55),
            ),
          ),
        ),
        title: Text(
          item.clientName,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 3),
            if (isArchive)
              Text(
                'Приходил(а): ${DateFormat('dd.MM.yyyy в HH:mm').format(item.dateTime)}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF8E8E93),
                ),
              ),
            if (item.phone.trim().isNotEmpty) ...[
              const SizedBox(height: 2),
              InkWell(
                onTap: onPhoneTap,
                child: Text(
                  item.phone,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF007AFF),
                  ),
                ),
              ),
            ],
            if (item.clientInfo.trim().isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                'О клиенте: ${item.clientInfo}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 12, color: Color(0xFF8E8E93)),
              ),
            ],
            if (item.treatmentNote.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                item.treatmentNote,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13),
              ),
            ],
            const SizedBox(height: 4),
            Text(
              isArchive
                  ? isNoShow
                      ? '${item.archiveStatus.label} • Не учитывается'
                      : '${item.archiveStatus.label} • Чистая: ${item.masterAmount.toStringAsFixed(0)}'
                  : 'Чистая: ${item.masterAmount.toStringAsFixed(0)} • $alarmText',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isNoShow
                    ? const Color(0xFFFF2D55)
                    : const Color(0xFF8E8E93),
              ),
            ),
          ],
        ),
        trailing: const Icon(Icons.chevron_right, color: Color(0xFF8E8E93)),
      ),
    );
  }
}

class _ClientCard extends StatelessWidget {
  final ClientProfile client;
  final VoidCallback onOpen;
  final VoidCallback onCall;

  const _ClientCard({
    required this.client,
    required this.onOpen,
    required this.onCall,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(18),
        child: Row(
          children: [
            Stack(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: client.isBlocked
                        ? const Color(0xFF8E8E93).withValues(alpha: 0.18)
                        : const Color(0xFFFFE5EC),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Center(
                    child: Text(
                      client.displayName.isNotEmpty
                          ? client.displayName[0].toUpperCase()
                          : 'К',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: client.isBlocked
                            ? const Color(0xFF8E8E93)
                            : const Color(0xFFFF2D55),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: _ReliabilityDot(client.reliability),
                ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          client.displayName,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (client.hasDossier) ...[
                        const SizedBox(width: 6),
                        const Icon(Icons.book_rounded,
                            size: 15, color: Color(0xFF5E5CE6)),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  InkWell(
                    onTap: onCall,
                    child: Text(
                      client.phone,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF007AFF),
                      ),
                    ),
                  ),
                  if (client.clientInfo.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'О клиенте: ${client.clientInfo}',
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFF8E8E93)),
                    ),
                  ],
                  const SizedBox(height: 4),
                  Text(
                    'Визитов: ${client.visitsCount} • Всего: ${client.totalEarned.toStringAsFixed(0)}',
                    style: const TextStyle(
                        fontSize: 12, color: Color(0xFF8E8E93)),
                  ),
                  if (client.lastNote.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text('Последнее: ${client.lastNote}',
                        style: const TextStyle(fontSize: 12)),
                  ],
                ],
              ),
            ),
            IconButton(
              onPressed: onCall,
              tooltip: 'Позвонить',
              icon: const Icon(Icons.call, color: Color(0xFF007AFF)),
            ),
          ],
        ),
      ),
    );
  }
}

class _DossierCard extends StatelessWidget {
  final ClientDossier dossier;
  final List<BookingItem> visits;
  final VoidCallback onTap;

  const _DossierCard(
      {required this.dossier, required this.visits, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final earned = visits
        .where((v) => v.archiveStatus != ArchiveStatus.noShow)
        .fold<double>(0.0, (s, v) => s + v.masterAmount);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    dossier.name.isEmpty ? 'Без имени' : dossier.name,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
                if (dossier.photoPaths.isNotEmpty)
                  const Icon(Icons.photo_library_outlined,
                      size: 18, color: Color(0xFF8E8E93)),
                const SizedBox(width: 6),
                const Icon(Icons.chevron_right, color: Color(0xFF8E8E93)),
              ],
            ),
            if (dossier.formula.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Формула: ${dossier.formula}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13)),
            ],
            if (dossier.tags.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: dossier.tags
                    .take(5)
                    .map((t) => Chip(
                          label: Text(t),
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                        ))
                    .toList(),
              ),
            ],
            const SizedBox(height: 6),
            Text(
              'Визитов: ${visits.length} • Всего: ${earned.toStringAsFixed(0)}',
              style:
                  const TextStyle(fontSize: 12, color: Color(0xFF8E8E93)),
            ),
          ],
        ),
      ),
    );
  }
}

class _AlarmControlCard extends StatelessWidget {
  final BookingItem item;
  final ValueChanged<bool> onToggle;
  final ValueChanged<AlarmMode> onSelectMode;
  final VoidCallback onPickCustomTime;

  const _AlarmControlCard({
    required this.item,
    required this.onToggle,
    required this.onSelectMode,
    required this.onPickCustomTime,
  });

  @override
  Widget build(BuildContext context) {
    final ringTime = item.effectiveAlarmTime;
    final ringLabel = ringTime != null
        ? 'Сигнал в ${DateFormat('HH:mm').format(ringTime)}'
        : 'Отключён';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${item.clientName} • ${DateFormat('HH:mm').format(item.dateTime)}',
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      ringLabel,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: item.alarmEnabled
                            ? const Color(0xFFFF2D55)
                            : const Color(0xFF8E8E93),
                      ),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: item.alarmEnabled,
                activeTrackColor: const Color(0xFFFF2D55),
                onChanged: onToggle,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: AlarmMode.values.map((mode) {
              final selected = item.alarmMode == mode;
              final chipText = mode == AlarmMode.customTime &&
                      item.customAlarmTime != null
                  ? 'Своё (${DateFormat('HH:mm').format(item.customAlarmTime!)})'
                  : mode.label;

              return ChoiceChip(
                label: Text(chipText),
                selected: selected,
                selectedColor: const Color(0xFFFF2D55),
                labelStyle: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : null,
                ),
                onSelected: (_) => onSelectMode(mode),
              );
            }).toList(),
          ),
          if (item.alarmMode == AlarmMode.customTime) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: onPickCustomTime,
              icon: const Icon(Icons.schedule, size: 16),
              label: const Text('Выбрать другое время будильника'),
            ),
          ],
        ],
      ),
    );
  }
}

class _BookingDetailsSheet extends StatelessWidget {
  final BookingItem item;
  final VoidCallback onCall;

  const _BookingDetailsSheet({required this.item, required this.onCall});

  @override
  Widget build(BuildContext context) {
    final hasPhone = item.phone.trim().isNotEmpty;
    final isNoShow = item.archiveStatus == ArchiveStatus.noShow;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            item.clientName,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            'Дата и время: ${DateFormat('dd.MM.yyyy • HH:mm').format(item.dateTime)}',
            style: const TextStyle(fontSize: 14, color: Color(0xFF8E8E93)),
          ),
          if (item.isArchived) ...[
            const SizedBox(height: 4),
            Text(
              'Статус: ${item.archiveStatus.label}',
              style: const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ],
          const SizedBox(height: 10),
          if (hasPhone)
            InkWell(
              onTap: onCall,
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF8E8E93).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.call, color: Color(0xFF007AFF), size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${item.phone} • Нажми, чтобы скопировать и позвонить',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF007AFF),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (item.clientInfo.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF8E8E93).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Информация о клиенте:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF8E8E93),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(item.clientInfo, style: const TextStyle(fontSize: 14)),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF8E8E93).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Что делаем / описание маникюра:',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF8E8E93),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  item.treatmentNote.isNotEmpty
                      ? item.treatmentNote
                      : 'Описание не указано',
                  style: const TextStyle(fontSize: 15),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Полная цена: ${item.fullPrice.toStringAsFixed(0)}  •  Чистая: ${item.masterAmount.toStringAsFixed(0)}',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 16),
          if (!isNoShow)
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(context, 'no_show'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 13),
                foregroundColor: const Color(0xFFFF2D55),
                side: const BorderSide(color: Color(0xFFFF2D55)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.person_off_outlined),
              label: const Text('Клиент не пришёл',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            ),
          if (!item.isArchived) ...[
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: () => Navigator.pop(context, 'archive_manual'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                backgroundColor: const Color(0xFFFF2D55),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.archive_outlined),
              label: const Text('Удалить в архив',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ],
        ],
      ),
    );
  }
}

class _ClientMenuSheet extends StatelessWidget {
  final ClientProfile client;
  final List<BookingItem> visits;
  final ClientDossier? dossier;

  const _ClientMenuSheet(
      {required this.client, required this.visits, this.dossier});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _ReliabilityDot(client.reliability),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  client.displayName,
                  style: const TextStyle(
                      fontSize: 22, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            client.reliability.label,
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.w600,
                color: client.reliability.color),
          ),
          const SizedBox(height: 12),
          InkWell(
            onTap: () => PhoneHelper.dial(context, client.phone),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF8E8E93).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  const Icon(Icons.call, color: Color(0xFF007AFF), size: 20),
                  const SizedBox(width: 10),
                  Text(
                    client.phone,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600,
                        color: Color(0xFF007AFF)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('История визитов',
                      style: TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  if (visits.isEmpty)
                    const Text('Визитов пока нет',
                        style: TextStyle(color: Color(0xFF8E8E93)))
                  else
                    ...visits.map(
                      (v) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Text(
                              DateFormat('dd.MM.yyyy • HH:mm')
                                  .format(v.dateTime),
                              style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                v.treatmentNote.isEmpty
                                    ? '—'
                                    : v.treatmentNote,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                            Text(
                              v.archiveStatus == ArchiveStatus.noShow
                                  ? 'не пришла'
                                  : v.masterAmount.toStringAsFixed(0),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: v.archiveStatus == ArchiveStatus.noShow
                                    ? const Color(0xFFFF2D55)
                                    : const Color(0xFF34C759),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, 'dossier'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF5E5CE6),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: Icon(dossier == null
                ? Icons.book_add_outlined
                : Icons.edit_document),
            label: Text(dossier == null
                ? 'Перевести в досье'
                : 'Открыть досье'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => Navigator.pop(context, 'block'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 13),
              foregroundColor: const Color(0xFFFF2D55),
              side: const BorderSide(color: Color(0xFFFF2D55)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: Icon(client.isBlocked
                ? Icons.lock_open
                : Icons.block),
            label: Text(client.isBlocked
                ? 'Убрать из чёрного списка'
                : 'В чёрный список'),
          ),
        ],
      ),
    );
  }
}

class _DossierEditorSheet extends StatefulWidget {
  final String phoneKey;
  final String name;
  final String phone;
  final ClientDossier? initial;

  const _DossierEditorSheet({
    required this.phoneKey,
    required this.name,
    required this.phone,
    this.initial,
  });

  @override
  State<_DossierEditorSheet> createState() => _DossierEditorSheetState();
}

class _DossierEditorSheetState extends State<_DossierEditorSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _formulaCtrl;
  late final TextEditingController _notesCtrl;
  late final TextEditingController _prefsCtrl;
  late final TextEditingController _tagsCtrl;
  late List<String> _photoPaths;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final d = widget.initial;
    _nameCtrl = TextEditingController(text: d?.name ?? widget.name);
    _formulaCtrl = TextEditingController(text: d?.formula ?? '');
    _notesCtrl = TextEditingController(text: d?.notes ?? '');
    _prefsCtrl = TextEditingController(text: d?.preferences ?? '');
    _tagsCtrl = TextEditingController(text: d?.tags.join(', ') ?? '');
    _photoPaths = List<String>.from(d?.photoPaths ?? []);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _formulaCtrl.dispose();
    _notesCtrl.dispose();
    _prefsCtrl.dispose();
    _tagsCtrl.dispose();
    super.dispose();
  }

  Future<void> _addPhoto() async {
    setState(() => _busy = true);
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1200,
      );
      if (picked != null) {
        final docs = await getApplicationDocumentsDirectory();
        final dir = Directory('${docs.path}/dossier');
        if (!await dir.exists()) await dir.create(recursive: true);
        final dest =
            '${dir.path}/${widget.phoneKey}_${DateTime.now().millisecondsSinceEpoch}.jpg';
        await File(picked.path).copy(dest);
        if (mounted) setState(() => _photoPaths.add(dest));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              behavior: SnackBarBehavior.floating,
              content: Text('Не удалось добавить фото')),
        );
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  InputDecoration _dec(String label) => InputDecoration(
        labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 18, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Досье клиента',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            TextField(
                controller: _nameCtrl,
                decoration: _dec('Имя (например: Аня, рыжая)')),
            const SizedBox(height: 10),
            TextField(
                controller: _formulaCtrl,
                maxLines: 3,
                decoration: _dec(
                    'Формула ногтей (база Luxio Coy, укрепление акригелем…)')),
            const SizedBox(height: 10),
            TextField(
                controller: _notesCtrl,
                maxLines: 3,
                decoration: _dec(
                    'Заметки (трещина на безымянном, аллергия…)')),
            const SizedBox(height: 10),
            TextField(
                controller: _prefsCtrl,
                maxLines: 2,
                decoration: _dec('Предпочтения (зелёный чай без сахара, Бобик)')),
            const SizedBox(height: 10),
            TextField(
                controller: _tagsCtrl,
                decoration: _dec('Теги через запятую (нюд, весна, розовый)')),
            const SizedBox(height: 14),
            Row(
              children: [
                const Text('Фото До/После',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                const Spacer(),
                TextButton.icon(
                  onPressed: _busy ? null : _addPhoto,
                  icon: const Icon(Icons.add_photo_alternate_outlined,
                      size: 18),
                  label: const Text('Добавить'),
                ),
              ],
            ),
            if (_photoPaths.isNotEmpty)
              SizedBox(
                height: 90,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: _photoPaths.map((p) {
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Stack(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.file(
                              File(p),
                              height: 90,
                              width: 90,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                height: 90,
                                width: 90,
                                color: const Color(0xFF8E8E93),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 2,
                            right: 2,
                            child: InkWell(
                              onTap: () =>
                                  setState(() => _photoPaths.remove(p)),
                              child: const CircleAvatar(
                                radius: 11,
                                backgroundColor: Color(0xFFFF2D55),
                                child: Icon(Icons.close,
                                    size: 14, color: Colors.white),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: () {
                final tags = _tagsCtrl.text
                    .split(',')
                    .map((t) => t.trim())
                    .where((t) => t.isNotEmpty)
                    .toList();
                Navigator.pop(
                  context,
                  ClientDossier(
                    phoneKey: widget.phoneKey,
                    name: _nameCtrl.text.trim(),
                    phone: widget.phone,
                    formula: _formulaCtrl.text.trim(),
                    notes: _notesCtrl.text.trim(),
                    preferences: _prefsCtrl.text.trim(),
                    tags: tags,
                    photoPaths: _photoPaths,
                  ),
                );
              },
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                backgroundColor: const Color(0xFFFF2D55),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
              child: const Text('Сохранить досье',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }
}

class _SmartBookingSheet extends StatefulWidget {
  final AppSettings settings;
  const _SmartBookingSheet({required this.settings});

  @override
  State<_SmartBookingSheet> createState() => _SmartBookingSheetState();
}

class _SmartBookingSheetState extends State<_SmartBookingSheet> {
  final _ctrl = TextEditingController();
  final _stt = SpeechToText();
  bool _listening = false;
  bool _busy = false;
  ParsedBooking? _parsed;

  @override
  void dispose() {
    _ctrl.dispose();
    _stt.cancel();
    super.dispose();
  }

  void _parse() {
    final text = _ctrl.text.trim();
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text('Вставь текст или надиктуй')),
      );
      return;
    }
    setState(() => _parsed = BookingParser.parse(text));
  }

  Future<void> _dictate() async {
    setState(() => _busy = true);
    try {
      final ok = await _stt.initialize();
      if (!ok) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                behavior: SnackBarBehavior.floating,
                content: Text('Распознавание речи недоступно')),
          );
        }
        return;
      }
      final perm = await _stt.hasPermission();
      if (!perm) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                behavior: SnackBarBehavior.floating,
                content: Text('Дай разрешение на микрофон')),
          );
        }
        return;
      }
      await _stt.listen(
        onResult: (r) => setState(() {
          _ctrl.text = r.recognizedWords;
          _listening = r.finalResult;
        }),
        listenFor: const Duration(seconds: 20),
        listenOptions: SpeechListenOptions(
          localeId: 'ru_RU',
          listenMode: ListenMode.dictation,
        ),
        onDone: () => setState(() => _listening = false),
        onError: (e) => setState(() {
          _listening = false;
          _busy = false;
        }),
      );
      if (mounted) setState(() => _listening = true);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              behavior: SnackBarBehavior.floating,
              content: Text('Микрофон не запустился')),
        );
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _ocrFromClipboard() async {
    setState(() => _busy = true);
    try {
      final data = await Clipboard.getData(ClipboardDataTypes.image);
      final bytes = data?.imageBytes;
      if (bytes == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                behavior: SnackBarBehavior.floating,
                content: Text('В буфере нет картинки')),
          );
        }
        return;
      }
      final tmp = await getTemporaryDirectory();
      final file = File('${tmp.path}/paste_${DateTime.now().millisecondsSinceEpoch}.png');
      await file.writeAsBytes(bytes);
      final recognizer =
          TextRecognizer(script: TextRecognitionScript.cyrillic);
      final result =
          await recognizer.processImage(InputImage.fromFilePath(file.path));
      await recognizer.close();
      if (mounted) {
        setState(() {
          _ctrl.text = (_ctrl.text.isEmpty ? '' : '${_ctrl.text}\n') + result.text;
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              behavior: SnackBarBehavior.floating,
              content: Text('OCR не сработал — вставь текст вручную')),
        );
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = _parsed;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 18, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Запись по ГС',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            const Text(
                'Вставь текст сообщения, надиктуй голосовое или скопируй скрин — разберём дату, время и процедуру.',
                style: TextStyle(fontSize: 13, color: Color(0xFF8E8E93))),
            const SizedBox(height: 12),
            TextField(
              controller: _ctrl,
              maxLines: 5,
              onChanged: (_) => setState(() => _parsed = null),
              decoration: InputDecoration(
                hintText: 'Привет, можно на пятницу после 16 на снятие + френч?',
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _dictate,
                    icon: Icon(_listening
                        ? Icons.stop_circle_outlined
                        : Icons.mic_none),
                    label: Text(_listening ? 'Слушаю…' : 'Голос'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _ocrFromClipboard,
                    icon: const Icon(Icons.image_search),
                    label: const Text('Скрин'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            FilledButton.tonalIcon(
              onPressed: _parse,
              icon: const Icon(Icons.auto_awesome),
              label: const Text('Разобрать текст'),
            ),
            if (p != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF5E5CE6).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Что распознано:',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    _kv('Дата/время',
                        p.dateTime == null
                            ? 'не найдено — укажешь вручную'
                            : DateFormat('dd.MM.yyyy • HH:mm')
                                .format(p.dateTime!)),
                    _kv('Имя', p.name.isEmpty ? 'не найдено' : p.name),
                    _kv('Процедура',
                        p.procedure.isEmpty ? 'не найдено' : p.procedure),
                    _kv('Телефон', p.phone.isEmpty ? 'не найдено' : p.phone),
                    _kv('Цена',
                        p.price == null ? 'не найдено' : p.price!.toStringAsFixed(0)),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () {
                  final dt = p.dateTime ??
                      DateTime.now().add(const Duration(hours: 1));
                  Navigator.pop(
                    context,
                    BookingItem(
                      id: '',
                      dateTime: dt,
                      clientName: p.name.isEmpty ? 'Клиент' : p.name,
                      phone: p.phone,
                      treatmentNote: p.procedure,
                      fullPrice: p.price ?? 0.0,
                      masterAmount:
                          (p.price ?? 0.0) * widget.settings.masterFactor,
                    ),
                  );
                },
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  backgroundColor: const Color(0xFFFF2D55),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.check),
                label: const Text('Создать запись',
                    style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: RichText(
          text: TextSpan(
            style: const TextStyle(fontSize: 13, color: Colors.white70),
            children: [
              TextSpan(
                text: '$k: ',
                style: const TextStyle(
                    fontWeight: FontWeight.w700, color: Color(0xFF8E8E93)),
              ),
              TextSpan(text: v),
            ],
          ),
        ),
      );
}

class _SettingsSheet extends StatefulWidget {
  final AppSettings settings;
  const _SettingsSheet({required this.settings});

  @override
  State<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<_SettingsSheet> {
  late double _percent;
  late bool _darkMode;

  @override
  void initState() {
    super.initState();
    _percent = widget.settings.salonPercent;
    _darkMode = widget.settings.darkMode;
  }

  Future<void> _openInstructions() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const _InstructionsSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Настройки',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            activeTrackColor: const Color(0xFFFF2D55),
            title: const Text('Тёмная тема'),
            value: _darkMode,
            onChanged: (v) {
              setState(() => _darkMode = v);
              ManicureNotebookApp.of(context)?.setDarkMode(v);
            },
          ),
          const SizedBox(height: 6),
          Text(
            'Процент салона: ${_percent.toStringAsFixed(0)}% (тебе ${(100 - _percent).toStringAsFixed(0)}%)',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
          Slider(
            value: _percent,
            min: 0,
            max: 70,
            divisions: 14,
            activeColor: const Color(0xFFFF2D55),
            onChanged: (v) => setState(() => _percent = v),
          ),
          const SizedBox(height: 4),
          OutlinedButton.icon(
            onPressed: () => NotificationService.triggerAlarmNow(context),
            icon: const Icon(Icons.notifications_active_outlined),
            label: const Text('Проверить сигнал будильника сейчас'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _openInstructions,
            icon: const Icon(Icons.help_outline),
            label: const Text('Инструкция'),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => Navigator.pop(
                context,
                AppSettings(salonPercent: _percent, darkMode: _darkMode)),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
              backgroundColor: const Color(0xFFFF2D55),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
            child: const Text('Сохранить настройки',
                style:
                    TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

class _InstructionsSheet extends StatelessWidget {
  const _InstructionsSheet();

  Widget _block(String title, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(text,
                style: const TextStyle(fontSize: 13, height: 1.45)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Инструкция',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _block(
                    '📅 Записи',
                    'Кнопка «+ Запись» — ручное создание. Нажатие на запись открывает меню: описание, «Клиент не пришёл», «Удалить в архив». Тап по синему номеру копирует его и открывает стандартный набор.',
                  ),
                  _block(
                    '🎤 Запись по ГС',
                    'Синяя кнопка с микрофоном. Три способа: вставить текст из директа, надиктовать голосом или скопировать скриншот и нажать «Скрин». Кнопка «Разобрать текст» найдёт дату, время, имя, процедуру, телефон и цену. Это эвристика, а не ИИ: если что-то не распознал — допишешь руками на следующем экране.',
                  ),
                  _block(
                    '⏰ Будильник',
                    'Включи тумблер у записи и выбери: за 20/30 минут, за час, в момент или своё время. Сигнал сработает, даже если приложение свёрнуто.',
                  ),
                  _block(
                    '👥 Клиенты',
                    'Вкладка делится на «История клиентов» и «Досье». В истории у каждого клиента цветная точка надёжности: 🟢 ходит чётко, 🟡 бывало отменяла, 🔴 рискованная — бери предоплату. Метка считается по no-show и отменам. Тап по карточке — меню с визитами и кнопкой «Перевести в досье».',
                  ),
                  _block(
                    '📖 Досье',
                    'Формула ногтей, заметки (трещины, аллергии), предпочтения, теги и фото «До/После». Поиск сверху ищет по имени, формуле, тегам и процедурам прошлых визитов — «розовый с блестками» найдёт тот самый нюд со spring-визита.',
                  ),
                  _block(
                    '🚫 Блок',
                    'Чёрный список. Клиент остаётся в истории, но попадает отдельным списком. Убрать/добавить — в меню клиента.',
                  ),
                  _block(
                    '💰 Кошелёк',
                    'Чистая прибыль считается автоматически: при автозавершении записи (дата прошла) мастер-сумма падает в кошелёк. Ручная правка — по паролю. График показывает динамику.',
                  ),
                  _block(
                    '🗄 Архив',
                    'Все выполненные и удалённые записи. «Клиент не пришёл» не учитывается в визитах и деньгах.',
                  ),
                  _block(
                    '⚙️ Тема',
                    'Солнышко/луна в шапке переключают тему мгновенно и сохраняются.',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
              backgroundColor: const Color(0xFFFF2D55),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
            child: const Text('Понятно',
                style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

class _CreateBookingSheet extends StatefulWidget {
  final AppSettings settings;
  final BookingItem? preset;

  const _CreateBookingSheet({required this.settings, this.preset});

  @override
  State<_CreateBookingSheet> createState() => _CreateBookingSheetState();
}

class _CreateBookingSheetState extends State<_CreateBookingSheet> {
  late DateTime _date;
  late TimeOfDay _time;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _clientInfoCtrl;
  late final TextEditingController _noteCtrl;
  late final TextEditingController _priceCtrl;
  bool _alarmEnabled = false;
  AlarmMode _alarmMode = AlarmMode.before20Min;
  late TimeOfDay _customTime;

  @override
  void initState() {
    super.initState();
    final preset = widget.preset;
    if (preset != null) {
      _date = DateTime(
          preset.dateTime.year, preset.dateTime.month, preset.dateTime.day);
      _time = TimeOfDay(hour: preset.dateTime.hour, minute: preset.dateTime.minute);
      _nameCtrl = TextEditingController(text: preset.clientName);
      _phoneCtrl = TextEditingController(text: preset.phone);
      _clientInfoCtrl = TextEditingController(text: preset.clientInfo);
      _noteCtrl = TextEditingController(text: preset.treatmentNote);
      _priceCtrl = TextEditingController(
          text: preset.fullPrice > 0 ? preset.fullPrice.toStringAsFixed(0) : '');
    } else {
      final plusHour = DateTime.now().add(const Duration(hours: 1));
      _date = DateTime(plusHour.year, plusHour.month, plusHour.day);
      _time = TimeOfDay(hour: plusHour.hour, minute: plusHour.minute);
      _nameCtrl = TextEditingController();
      _phoneCtrl = TextEditingController();
      _clientInfoCtrl = TextEditingController();
      _noteCtrl = TextEditingController();
      _priceCtrl = TextEditingController();
    }
    _customTime = TimeOfDay(hour: _time.hour, minute: _time.minute);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _clientInfoCtrl.dispose();
    _noteCtrl.dispose();
    _priceCtrl.dispose();
    super.dispose();
  }

  double get _fullPrice {
    final cleaned = _priceCtrl.text.replaceAll(',', '.').trim();
    return double.tryParse(cleaned) ?? 0.0;
  }

  double get _masterResult => _fullPrice * widget.settings.masterFactor;

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked != null) setState(() => _time = picked);
  }

  Future<void> _pickCustomAlarm() async {
    final picked =
        await showTimePicker(context: context, initialTime: _customTime);
    if (picked != null) {
      setState(() {
        _customTime = picked;
        _alarmMode = AlarmMode.customTime;
        _alarmEnabled = true;
      });
    }
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    final info = _clientInfoCtrl.text.trim();
    final note = _noteCtrl.text.trim();
    final price = _fullPrice;

    if (name.isEmpty || price <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Укажи имя и цену')),
      );
      return;
    }

    final dt = DateTime(
        _date.year, _date.month, _date.day, _time.hour, _time.minute);
    final customDt = DateTime(
        _date.year, _date.month, _date.day, _customTime.hour, _customTime.minute);

    Navigator.pop(
      context,
      BookingItem(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        dateTime: dt,
        clientName: name,
        phone: phone,
        clientInfo: info,
        treatmentNote: note,
        fullPrice: price,
        masterAmount: price * widget.settings.masterFactor,
        alarmEnabled: _alarmEnabled,
        alarmMode: _alarmMode,
        customAlarmTime: customDt,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 18, 20, bottomInset + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Новая запись',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.calendar_today, size: 15),
                    label: Text(DateFormat('dd.MM.yyyy').format(_date)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickTime,
                    icon: const Icon(Icons.access_time, size: 15),
                    label: Text(_time.format(context)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _nameCtrl,
              decoration: InputDecoration(
                labelText: 'Имя клиента',
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: 'Телефон (необязательно; с ним попадёт в базу)',
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _clientInfoCtrl,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: 'Информация о клиенте (аллергии, ногти, заметки)',
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _noteCtrl,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: 'Что делаем (маникюр, покрытие, дизайн)',
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _priceCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Полная цена',
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(height: 10),
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFFF2D55).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                'Чистая прибыль (−${widget.settings.salonPercent.toStringAsFixed(0)}% салон): ${_masterResult.toStringAsFixed(0)}',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFFF2D55),
                ),
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              activeTrackColor: const Color(0xFFFF2D55),
              title: const Text('Включить будильник'),
              value: _alarmEnabled,
              onChanged: (v) => setState(() => _alarmEnabled = v),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: _alarmEnabled
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: AlarmMode.values.map((m) {
                            final selected = _alarmMode == m;
                            final text = m == AlarmMode.customTime
                                ? 'Своё (${_customTime.format(context)})'
                                : m.label;
                            return ChoiceChip(
                              label: Text(text),
                              selected: selected,
                              selectedColor: const Color(0xFFFF2D55),
                              labelStyle: TextStyle(
                                color: selected ? Colors.white : null,
                                fontWeight: FontWeight.w600,
                              ),
                              onSelected: (_) {
                                if (m == AlarmMode.customTime) {
                                  _pickCustomAlarm();
                                } else {
                                  setState(() => _alarmMode = m);
                                }
                              },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 10),
                      ],
                    )
                  : const SizedBox.shrink(),
            ),
            FilledButton(
              onPressed: _submit,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                backgroundColor: const Color(0xFFFF2D55),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
              child: const Text('Сохранить запись',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }
}
