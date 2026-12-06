import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

final FlutterLocalNotificationsPlugin _notifications =
    FlutterLocalNotificationsPlugin();
const MethodChannel _nativeChannel = MethodChannel('manicure_app/dialer');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();
  try {
    tz.setLocalLocation(tz.getLocation('Europe/Kyiv'));
  } catch (_) {}
  const initSettings = InitializationSettings(
    android: AndroidInitializationSettings('@mipmap/ic_launcher'),
  );
  await _notifications.initialize(initSettings);
  await NotificationService.requestAlarmPermissions();
  runApp(const ManicureApp());
}

enum AlarmMode {
  exactTime('Ко времени записи', 0),
  before20Min('За 20 минут', 20),
  before10Min('За 10 минут', 10),
  customTime('Своё время', null);

  final String label;
  final int? minutesBefore;
  const AlarmMode(this.label, this.minutesBefore);
}

enum ArchiveStatus {
  completed('Выполнено'),
  deletedManual('Удалена вручную'),
  noShow('Клиент не пришёл');

  final String label;
  const ArchiveStatus(this.label);
}

class WalletPoint {
  final DateTime time;
  final double balance;
  final String note;

  const WalletPoint({
    required this.time,
    required this.balance,
    this.note = '',
  });

  Map<String, dynamic> toJson() => {
        'time': time.toIso8601String(),
        'balance': balance,
        'note': note,
      };

  factory WalletPoint.fromJson(Map<String, dynamic> json) => WalletPoint(
        time: DateTime.tryParse(json['time'] as String? ?? '') ?? DateTime.now(),
        balance: (json['balance'] as num?)?.toDouble() ?? 0.0,
        note: json['note'] as String? ?? '',
      );
}

class AppSettings {
  final double salonPercent;
  final bool darkMode;

  const AppSettings({this.salonPercent = 40.0, this.darkMode = false});

  double get masterFactor => (100.0 - salonPercent).clamp(0.0, 100.0) / 100.0;

  AppSettings copyWith({double? salonPercent, bool? darkMode}) => AppSettings(
        salonPercent: salonPercent ?? this.salonPercent,
        darkMode: darkMode ?? this.darkMode,
      );

  Map<String, dynamic> toJson() => {
        'salonPercent': salonPercent,
        'darkMode': darkMode,
      };

  factory AppSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const AppSettings();
    return AppSettings(
      salonPercent: (json['salonPercent'] as num?)?.toDouble() ?? 40.0,
      darkMode: json['darkMode'] as bool? ?? false,
    );
  }
}

class BookingItem {
  final String id;
  final DateTime dateTime;
  final String clientName;
  final String phone;
  final String treatmentNote;
  final double fullPrice;
  final double masterAmount;
  final bool alarmEnabled;
  final AlarmMode alarmMode;
  final DateTime? customAlarmTime;
  final bool paidToBalance;
  final bool isArchived;
  final ArchiveStatus archiveStatus;
  final bool alarmFired;

  BookingItem({
    required this.id,
    required this.dateTime,
    required this.clientName,
    required this.phone,
    this.treatmentNote = '',
    required this.fullPrice,
    required this.masterAmount,
    required this.alarmEnabled,
    this.alarmMode = AlarmMode.before20Min,
    this.customAlarmTime,
    this.paidToBalance = false,
    this.isArchived = false,
    this.archiveStatus = ArchiveStatus.completed,
    this.alarmFired = false,
  });

  DateTime? get effectiveAlarmTime {
    if (!alarmEnabled || isArchived) return null;
    if (alarmMode == AlarmMode.customTime) return customAlarmTime;
    return dateTime.subtract(Duration(minutes: alarmMode.minutesBefore ?? 0));
  }

  BookingItem copyWith({
    String? id,
    DateTime? dateTime,
    String? clientName,
    String? phone,
    String? treatmentNote,
    double? fullPrice,
    double? masterAmount,
    bool? alarmEnabled,
    AlarmMode? alarmMode,
    DateTime? customAlarmTime,
    bool? paidToBalance,
    bool? isArchived,
    ArchiveStatus? archiveStatus,
    bool? alarmFired,
  }) {
    return BookingItem(
      id: id ?? this.id,
      dateTime: dateTime ?? this.dateTime,
      clientName: clientName ?? this.clientName,
      phone: phone ?? this.phone,
      treatmentNote: treatmentNote ?? this.treatmentNote,
      fullPrice: fullPrice ?? this.fullPrice,
      masterAmount: masterAmount ?? this.masterAmount,
      alarmEnabled: alarmEnabled ?? this.alarmEnabled,
      alarmMode: alarmMode ?? this.alarmMode,
      customAlarmTime: customAlarmTime ?? this.customAlarmTime,
      paidToBalance: paidToBalance ?? this.paidToBalance,
      isArchived: isArchived ?? this.isArchived,
      archiveStatus: archiveStatus ?? this.archiveStatus,
      alarmFired: alarmFired ?? this.alarmFired,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'dateTime': dateTime.toIso8601String(),
        'clientName': clientName,
        'phone': phone,
        'treatmentNote': treatmentNote,
        'fullPrice': fullPrice,
        'masterAmount': masterAmount,
        'alarmEnabled': alarmEnabled,
        'alarmMode': alarmMode.name,
        'customAlarmTime': customAlarmTime?.toIso8601String(),
        'paidToBalance': paidToBalance,
        'isArchived': isArchived,
        'archiveStatus': archiveStatus.name,
        'alarmFired': alarmFired,
      };

  factory BookingItem.fromJson(Map<String, dynamic> json) => BookingItem(
        id: json['id'] as String,
        dateTime: DateTime.parse(json['dateTime'] as String),
        clientName: json['clientName'] as String,
        phone: json['phone'] as String? ?? '',
        treatmentNote: json['treatmentNote'] as String? ?? '',
        fullPrice: (json['fullPrice'] as num).toDouble(),
        masterAmount: (json['masterAmount'] as num).toDouble(),
        alarmEnabled: json['alarmEnabled'] as bool? ?? false,
        alarmMode: AlarmMode.values.firstWhere(
          (m) => m.name == json['alarmMode'],
          orElse: () => AlarmMode.before20Min,
        ),
        customAlarmTime: json['customAlarmTime'] != null
            ? DateTime.parse(json['customAlarmTime'] as String)
            : null,
        paidToBalance: json['paidToBalance'] as bool? ?? false,
        isArchived: json['isArchived'] as bool? ?? false,
        archiveStatus: ArchiveStatus.values.firstWhere(
          (s) => s.name == json['archiveStatus'],
          orElse: () => ArchiveStatus.completed,
        ),
        alarmFired: json['alarmFired'] as bool? ?? false,
      );
}

class ClientProfile {
  final String phoneKey;
  final String displayName;
  final String phone;
  final int visitsCount;
  final double totalEarned;
  final DateTime lastVisit;
  final String lastNote;
  final bool isBlocked;

  const ClientProfile({
    required this.phoneKey,
    required this.displayName,
    required this.phone,
    required this.visitsCount,
    required this.totalEarned,
    required this.lastVisit,
    required this.lastNote,
    this.isBlocked = false,
  });
}

String normalizePhoneKey(String phone) =>
    phone.trim().replaceAll(RegExp(r'[^0-9+]'), '');

class AppStorage {
  static const _bookingsKey = 'manicure_bookings_v6';
  static const _walletKey = 'manicure_wallet_balance_v6';
  static const _walletHistoryKey = 'manicure_wallet_history_v6';
  static const _blockedKey = 'manicure_blocked_phones_v6';
  static const _settingsKey = 'manicure_settings_v6';

  static Future<List<BookingItem>> loadBookings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_bookingsKey);
    if (raw == null || raw.isEmpty) return [];
    final cutoff = DateTime.now().subtract(const Duration(days: 30));
    final list = (jsonDecode(raw) as List<dynamic>)
        .map((e) => BookingItem.fromJson(e as Map<String, dynamic>))
        .where((item) => item.dateTime.isAfter(cutoff))
        .toList();
    await saveBookings(list);
    return list;
  }

  static Future<void> saveBookings(List<BookingItem> bookings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _bookingsKey,
      jsonEncode(bookings.map((e) => e.toJson()).toList()),
    );
  }

  static Future<double> loadWalletBalance() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble(_walletKey) ?? 0.0;
  }

  static Future<void> saveWalletBalance(double amount) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_walletKey, amount);
  }

  static Future<List<WalletPoint>> loadWalletHistory(double currentBalance) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_walletHistoryKey);
    if (raw == null || raw.isEmpty) {
      return [
        WalletPoint(time: DateTime.now(), balance: currentBalance, note: 'Старт'),
      ];
    }
    try {
      final list = (jsonDecode(raw) as List<dynamic>)
          .map((e) => WalletPoint.fromJson(e as Map<String, dynamic>))
          .toList();
      return list.isEmpty
          ? [WalletPoint(time: DateTime.now(), balance: currentBalance)]
          : list;
    } catch (_) {
      return [WalletPoint(time: DateTime.now(), balance: currentBalance)];
    }
  }

  static Future<void> saveWalletHistory(List<WalletPoint> points) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed =
        points.length > 40 ? points.sublist(points.length - 40) : points;
    await prefs.setString(
      _walletHistoryKey,
      jsonEncode(trimmed.map((e) => e.toJson()).toList()),
    );
  }

  static Future<Set<String>> loadBlockedPhones() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_blockedKey) ?? []).toSet();
  }

  static Future<void> saveBlockedPhones(Set<String> phones) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_blockedKey, phones.toList());
  }

  static Future<AppSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_settingsKey);
    if (raw == null || raw.isEmpty) return const AppSettings();
    try {
      return AppSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const AppSettings();
    }
  }

  static Future<void> saveSettings(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_settingsKey, jsonEncode(settings.toJson()));
  }
}

class PhoneHelper {
  static Future<void> copyAndCall(BuildContext context, String phone) async {
    final cleanPhone = phone.trim();
    if (cleanPhone.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: cleanPhone));
    bool openedDialer = false;
    try {
      final res = await _nativeChannel.invokeMethod<bool>(
        'openDialer',
        {'phone': cleanPhone},
      );
      openedDialer = res ?? false;
    } catch (_) {}
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          openedDialer
              ? 'Номер $cleanPhone скопирован, открываю звонок'
              : 'Номер $cleanPhone скопирован',
        ),
      ),
    );
  }
}

class NotificationService {
  static int _idFor(String id, int offset) =>
      (id.hashCode & 0x7fffffff) % 100000 + offset;

  static Future<void> requestAlarmPermissions() async {
    try {
      final androidImpl = _notifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      await androidImpl?.requestNotificationsPermission();
      await androidImpl?.requestExactAlarmsPermission();
    } catch (_) {}
  }

  static Future<void> playAlarmSound() async {
    try {
      await _nativeChannel.invokeMethod<bool>('playAlarm');
    } catch (_) {}
  }

  static Future<void> stopAlarmSound() async {
    try {
      await _nativeChannel.invokeMethod<bool>('stopAlarm');
    } catch (_) {}
  }

  static Future<void> triggerAlarmNow(
    BuildContext context, {
    String title = 'БУДИЛЬНИК • Маникюр',
    String body = 'Пора готовиться к записи клиента!',
  }) async {
    await requestAlarmPermissions();
    await playAlarmSound();
    try {
      await _notifications.show(
        999001,
        title,
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'manicure_alarm_sound_v2',
            'Будильник записей',
            importance: Importance.max,
            priority: Priority.max,
            playSound: true,
            enableVibration: true,
            fullScreenIntent: true,
            category: AndroidNotificationCategory.alarm,
            audioAttributesUsage: AudioAttributesUsage.alarm,
          ),
        ),
      );
    } catch (_) {}
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 8),
        content: const Text('Сигнал будильника запущен!'),
        action: SnackBarAction(label: 'Стоп', onPressed: stopAlarmSound),
      ),
    );
  }

  static Future<void> syncBooking(BookingItem item) async {
    await cancel(item.id);
    if (item.isArchived) return;
    await requestAlarmPermissions();
    final now = DateTime.now();

    final autoRemind = item.dateTime.subtract(const Duration(minutes: 20));
    if (autoRemind.isAfter(now)) {
      try {
        await _notifications.zonedSchedule(
          _idFor(item.id, 1),
          'Через 20 минут • ${item.clientName}',
          'Запись на ${DateFormat('HH:mm').format(item.dateTime)}',
          tz.TZDateTime.from(autoRemind, tz.local),
          const NotificationDetails(
            android: AndroidNotificationDetails(
              'manicure_remind_20m_v2',
              'Напоминание за 20 минут',
              importance: Importance.high,
              priority: Priority.high,
              playSound: true,
              enableVibration: true,
            ),
          ),
          androidScheduleMode: AndroidScheduleMode.alarmClock,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
        );
      } catch (_) {}
    }

    final ringAt = item.effectiveAlarmTime;
    if (item.alarmEnabled && ringAt != null && ringAt.isAfter(now)) {
      try {
        await _notifications.zonedSchedule(
          _idFor(item.id, 2),
          'БУДИЛЬНИК • ${item.clientName}',
          'Запись в ${DateFormat('HH:mm').format(item.dateTime)}',
          tz.TZDateTime.from(ringAt, tz.local),
          const NotificationDetails(
            android: AndroidNotificationDetails(
              'manicure_alarm_sound_v2',
              'Будильник записей',
              importance: Importance.max,
              priority: Priority.max,
              playSound: true,
              enableVibration: true,
              fullScreenIntent: true,
              category: AndroidNotificationCategory.alarm,
              audioAttributesUsage: AudioAttributesUsage.alarm,
            ),
          ),
          androidScheduleMode: AndroidScheduleMode.alarmClock,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
        );
      } catch (_) {}
    }
  }

  static Future<void> cancel(String id) async {
    try {
      await _notifications.cancel(_idFor(id, 1));
      await _notifications.cancel(_idFor(id, 2));
    } catch (_) {}
  }
}

class ManicureApp extends StatefulWidget {
  const ManicureApp({super.key});

  static _ManicureAppState? of(BuildContext context) =>
      context.findAncestorStateOfType<_ManicureAppState>();

  @override
  State<ManicureApp> createState() => _ManicureAppState();
}

class _ManicureAppState extends State<ManicureApp> {
  bool _darkMode = false;

  void setDarkMode(bool value) {
    setState(() => _darkMode = value);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Блокнот мастера',
      debugShowCheckedModeBanner: false,
      themeMode: _darkMode ? ThemeMode.dark : ThemeMode.light,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: const Color(0xFFF2F2F7),
        colorScheme: const ColorScheme.light(
          primary: Color(0xFFFF2D55),
          surface: Color(0xFFFFFFFF),
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0E0E12),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFFF2D55),
          surface: Color(0xFF1C1C22),
        ),
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<BookingItem> _bookings = [];
  double _walletBalance = 0.0;
  List<WalletPoint> _walletHistory = [];
  Set<String> _blockedPhones = {};
  AppSettings _settings = const AppSettings();

  // 0: Записи, 1: Будильник, 2: Клиенты, 3: Чёрный список, 4: Кошелёк, 5: Архив
  int _tabIndex = 0;
  bool _loading = true;
  Timer? _tickTimer;

  @override
  void initState() {
    super.initState();
    _loadAndSync(initial: true);
    _tickTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      _loadAndSync(initial: false);
    });
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    super.dispose();
  }

  Future<void> _recordWalletPoint(double newBalance, String note) async {
    final next = [
      ..._walletHistory,
      WalletPoint(time: DateTime.now(), balance: newBalance, note: note),
    ];
    _walletHistory = next.length > 40 ? next.sublist(next.length - 40) : next;
    await AppStorage.saveWalletHistory(_walletHistory);
  }

  Future<void> _loadAndSync({required bool initial}) async {
    var list = initial
        ? await AppStorage.loadBookings()
        : List<BookingItem>.from(_bookings);
    var wallet =
        initial ? await AppStorage.loadWalletBalance() : _walletBalance;
    final sett = initial ? await AppStorage.loadSettings() : _settings;
    final blocked =
        initial ? await AppStorage.loadBlockedPhones() : _blockedPhones;

    if (initial) {
      _walletHistory = await AppStorage.loadWalletHistory(wallet);
      ManicureApp.of(context)?.setDarkMode(sett.darkMode);
    }

    final now = DateTime.now();
    bool changed = false;
    bool walletChanged = false;
    final nextList = <BookingItem>[];

    for (final item in list) {
      var current = item;

      final alarmAt = current.effectiveAlarmTime;
      if (!current.isArchived &&
          current.alarmEnabled &&
          !current.alarmFired &&
          alarmAt != null &&
          !alarmAt.isAfter(now) &&
          now.difference(alarmAt) <= const Duration(minutes: 5)) {
        current = current.copyWith(alarmFired: true);
        changed = true;
        if (mounted) {
          NotificationService.triggerAlarmNow(
            context,
            title: 'БУДИЛЬНИК • ${current.clientName}',
            body: current.treatmentNote.isNotEmpty
                ? '${current.treatmentNote} • Запись ${DateFormat('HH:mm').format(current.dateTime)}'
                : 'Запись в ${DateFormat('HH:mm').format(current.dateTime)}',
          );
        }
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
      _loading = false;
    });
  }

  List<ClientProfile> _buildClients(
    List<BookingItem> all, {
    required bool blockedOnly,
  }) {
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

      final countedItems =
          items.where((i) => i.archiveStatus != ArchiveStatus.noShow).toList();
      final earned =
          countedItems.fold<double>(0.0, (sum, i) => sum + i.masterAmount);

      return ClientProfile(
        phoneKey: entry.key,
        displayName: latest.clientName,
        phone: latest.phone.trim(),
        visitsCount: countedItems.length,
        totalEarned: earned,
        lastVisit: latest.dateTime,
        lastNote: latest.treatmentNote,
        isBlocked: blockedOnly,
      );
    }).toList();

    clients.sort((a, b) => b.lastVisit.compareTo(a.lastVisit));
    return clients;
  }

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
        content: Text(
          nowBlocked
              ? '${client.displayName} добавлен в чёрный список'
              : '${client.displayName} убран из чёрного списка',
        ),
      ),
    );
  }

  Future<void> _createBooking() async {
    final created = await showModalBottomSheet<BookingItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _CreateBookingSheet(settings: _settings),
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

  Future<void> _openBookingDetails(BookingItem item) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _BookingDetailsSheet(
        item: item,
        onCall: () => PhoneHelper.copyAndCall(context, item.phone),
      ),
    );

    if (action == null) return;

    if (action == 'archive_manual') {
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
          archiveStatus: ArchiveStatus.deletedManual,
          alarmEnabled: false,
          paidToBalance: false,
        );
      }).toList();

      await AppStorage.saveBookings(nextList);
      await AppStorage.saveWalletBalance(nextWallet);
      if (refunded) {
        await _recordWalletPoint(nextWallet, 'Снятие за удалённую запись');
      }
      if (!mounted) return;
      setState(() {
        _bookings = nextList;
        _walletBalance = nextWallet;
      });
    } else if (action == 'no_show') {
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
          archiveStatus: ArchiveStatus.noShow,
          alarmEnabled: false,
          paidToBalance: false,
        );
      }).toList();

      await AppStorage.saveBookings(nextList);
      await AppStorage.saveWalletBalance(nextWallet);
      if (refunded) {
        await _recordWalletPoint(
          nextWallet,
          'Клиент не пришёл: ${item.clientName}',
        );
      }
      if (!mounted) return;
      setState(() {
        _bookings = nextList;
        _walletBalance = nextWallet;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            'Отмечено: клиент не пришёл (деньги и визит не считаются)',
          ),
        ),
      );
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
    final chosen = DateTime(
      item.dateTime.year,
      item.dateTime.month,
      item.dateTime.day,
      picked.hour,
      picked.minute,
    );
    await _updateBooking(
      item.copyWith(
        alarmEnabled: true,
        alarmMode: AlarmMode.customTime,
        customAlarmTime: chosen,
        alarmFired: false,
      ),
    );
  }

  Future<void> _editWalletWithPin() async {
    final pinCtrl = TextEditingController();
    final amountCtrl = TextEditingController(
      text: _walletBalance.toStringAsFixed(0),
    );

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
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Новая сумма чистой прибыли',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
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
                    amountCtrl.text.replaceAll(',', '.').trim(),
                  );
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

  Future<void> _openSettings() async {
    final updated = await showModalBottomSheet<AppSettings>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _SettingsSheet(settings: _settings),
    );
    if (updated == null) return;
    await AppStorage.saveSettings(updated);
    ManicureApp.of(context)?.setDarkMode(updated.darkMode);
    if (!mounted) return;
    setState(() => _settings = updated);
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
              ManicureApp.of(context)?.setDarkMode(next.darkMode);
              if (mounted) setState(() => _settings = next);
            },
            icon: Icon(
              _settings.darkMode
                  ? Icons.light_mode_outlined
                  : Icons.dark_mode_outlined,
            ),
          ),
          IconButton(
            tooltip: 'Остановить звук будильника',
            onPressed: () => NotificationService.stopAlarmSound(),
            icon: const Icon(Icons.volume_off_outlined),
          ),
          IconButton(
            tooltip: 'Настройки',
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      floatingActionButton: _tabIndex == 0
          ? FloatingActionButton.extended(
              onPressed: _createBooking,
              backgroundColor: const Color(0xFFFF2D55),
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: const Text(
                'Запись',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        indicatorColor: const Color(0xFFFFE5EC),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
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
            selectedIcon: const Icon(Icons.contacts, color: Color(0xFFFF2D55)),
            label: 'Клиенты (${activeClients.length})',
          ),
          NavigationDestination(
            icon: const Icon(Icons.block_outlined),
            selectedIcon: const Icon(Icons.block, color: Color(0xFFFF2D55)),
            label: 'Блок (${blockedClients.length})',
          ),
          const NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(
              Icons.account_balance_wallet,
              color: Color(0xFFFF2D55),
            ),
            label: 'Кошелёк',
          ),
          NavigationDestination(
            icon: const Icon(Icons.history_outlined),
            selectedIcon: const Icon(Icons.history, color: Color(0xFFFF2D55)),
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
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 96),
                  children: [
                    if (_tabIndex == 0) ...[
                      const _SectionTitle(
                        title: 'Предстоящие записи',
                        subtitle:
                            'Нажми на запись, чтобы открыть описание или отправить в архив',
                      ),
                      const SizedBox(height: 10),
                      if (upcoming.isEmpty)
                        const _EmptyCard(
                          text:
                              'Пока нет предстоящих записей.\nНажми «+ Запись», чтобы добавить клиента.',
                        )
                      else
                        ...upcoming.map(
                          (b) => _ScheduleTile(
                            item: b,
                            onTap: () => _openBookingDetails(b),
                            onPhoneTap: () =>
                                PhoneHelper.copyAndCall(context, b.phone),
                          ),
                        ),
                    ] else if (_tabIndex == 1) ...[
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
                        ...upcoming.map(
                          (b) => _AlarmControlCard(
                            item: b,
                            onToggle: (val) => _updateBooking(
                              b.copyWith(alarmEnabled: val, alarmFired: false),
                            ),
                            onSelectMode: (mode) {
                              if (mode == AlarmMode.customTime) {
                                _pickCustomAlarmTime(b);
                              } else {
                                _updateBooking(
                                  b.copyWith(
                                    alarmEnabled: true,
                                    alarmMode: mode,
                                    alarmFired: false,
                                  ),
                                );
                              }
                            },
                            onPickCustomTime: () => _pickCustomAlarmTime(b),
                          ),
                        ),
                    ] else if (_tabIndex == 2) ...[
                      const _SectionTitle(
                        title: 'База клиентов',
                        subtitle:
                            'Добавляются только записи с номером телефона',
                      ),
                      const SizedBox(height: 10),
                      if (activeClients.isEmpty)
                        const _EmptyCard(
                          text:
                              'Активных клиентов с номером пока нет.\nУкажи номер при записи — клиент появится здесь.',
                        )
                      else
                        ...activeClients.map(
                          (c) => _ClientCard(
                                                        client: c,
                            onCall: () =>
                                PhoneHelper.copyAndCall(context, c.phone),
                            onToggleBlock: () => _toggleBlockClient(c),
                          ),
                        ),
                    ] else if (_tabIndex == 4) ...[
                      const _SectionTitle(
                        title: 'Кошелёк',
                        subtitle:
                            'Чистая прибыль мастера и график изменения баланса',
                      ),
                      const SizedBox(height: 10),
                      _WalletCard(
                        balance: _walletBalance,
                        salonPercent: _settings.salonPercent,
                        completedVisits: completedCount,
                        history: _walletHistory,
                        onEdit: _editWalletWithPin,
                      ),
                    ] else ...[
                      const _SectionTitle(
                        title: 'Архив записей',
                        subtitle:
                            'Дата визита, статус и отметка «Клиент не пришёл»',
                      ),
                      const SizedBox(height: 10),
                      if (archive.isEmpty)
                        const _EmptyCard(
                          text:
                              'Архив пуст.\nВыполненные и удалённые записи появятся здесь.',
                        )
                      else
                        ...archive.map(
                          (b) => _ScheduleTile(
                            item: b,
                            isArchive: true,
                            onTap: () => _openBookingDetails(b),
                            onPhoneTap: () =>
                                PhoneHelper.copyAndCall(context, b.phone),
                          ),
                        ),
                    ],
                  ],
                ),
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
          Text(
            balance.toStringAsFixed(0),
            style: const TextStyle(
              fontSize: 36,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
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
            label: const Text(
              'Редактировать баланс',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Динамика баланса',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 130,
            width: double.infinity,
            child: CustomPaint(
              painter: _WalletChartPainter(points: points),
            ),
          ),
        ],
      ),
    );
  }
}

class _WalletChartPainter extends CustomPainter {
  final List<WalletPoint> points;

  _WalletChartPainter({required this.points});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final values = points.map((p) => p.balance).toList();
    double minVal = values.reduce((a, b) => a < b ? a : b);
    double maxVal = values.reduce((a, b) => a > b ? a : b);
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
      final y = padTop + (1.0 - norm) * usableH;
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
          const Color(0xFFFF2D55).withOpacity(0.28),
          const Color(0xFFFF2D55).withOpacity(0.02),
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
        pointAt(i),
        i == points.length - 1 ? 4.2 : 2.5,
        dotPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WalletChartPainter oldDelegate) =>
      oldDelegate.points != points;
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
        Text(
          title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: const TextStyle(fontSize: 13, color: Color(0xFF8E8E93)),
        ),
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
          fontSize: 14,
          height: 1.4,
          color: Color(0xFF8E8E93),
        ),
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
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        onTap: onTap,
        leading: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: isArchive
                ? const Color(0xFF8E8E93).withOpacity(0.15)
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
  final VoidCallback onCall;
  final VoidCallback onToggleBlock;

  const _ClientCard({
    required this.client,
    required this.onCall,
    required this.onToggleBlock,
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
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: client.isBlocked
                  ? const Color(0xFF8E8E93).withOpacity(0.18)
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
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  client.displayName,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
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
                const SizedBox(height: 4),
                Text(
                  'Визитов: ${client.visitsCount} • Всего: ${client.totalEarned.toStringAsFixed(0)}',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF8E8E93)),
                ),
                if (client.lastNote.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Последнее: ${client.lastNote}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            onPressed: onCall,
            tooltip: 'Скопировать номер и позвонить',
            icon: const Icon(Icons.call, color: Color(0xFF007AFF)),
          ),
          IconButton(
            onPressed: onToggleBlock,
            tooltip: client.isBlocked ? 'Разблокировать' : 'Заблокировать',
            icon: Icon(
              client.isBlocked ? Icons.lock_open : Icons.block,
              color: const Color(0xFFFF2D55),
            ),
          ),
        ],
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
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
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
                activeColor: const Color(0xFFFF2D55),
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
              final chipText =
                  mode == AlarmMode.customTime && item.customAlarmTime != null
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
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ],
          const SizedBox(height: 10),
          if (hasPhone)
            InkWell(
              onTap: onCall,
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF8E8E93).withOpacity(0.12),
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
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF8E8E93).withOpacity(0.12),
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
              label: const Text(
                'Клиент не пришёл',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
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
              label: const Text(
                'Удалить в архив',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ],
      ),
    );
  }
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

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Настройки',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            activeColor: const Color(0xFFFF2D55),
            title: const Text('Тёмная тема'),
            value: _darkMode,
            onChanged: (v) {
              setState(() => _darkMode = v);
              ManicureApp.of(context)?.setDarkMode(v);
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
          OutlinedButton.icon(
            onPressed: () => NotificationService.triggerAlarmNow(context),
            icon: const Icon(Icons.notifications_active_outlined),
            label: const Text('Проверить сигнал будильника сейчас'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => NotificationService.stopAlarmSound(),
            icon: const Icon(Icons.volume_off_outlined),
            label: const Text('Остановить звук'),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => Navigator.pop(
              context,
              AppSettings(salonPercent: _percent, darkMode: _darkMode),
            ),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
              backgroundColor: const Color(0xFFFF2D55),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: const Text(
              'Сохранить настройки',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _CreateBookingSheet extends StatefulWidget {
  final AppSettings settings;

  const _CreateBookingSheet({required this.settings});

  @override
  State<_CreateBookingSheet> createState() => _CreateBookingSheetState();
}

class _CreateBookingSheetState extends State<_CreateBookingSheet> {
  late DateTime _date;
  late TimeOfDay _time;
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  bool _alarmEnabled = false;
  AlarmMode _alarmMode = AlarmMode.before20Min;
  TimeOfDay _customTime = const TimeOfDay(hour: 10, minute: 0);

  @override
  void initState() {
    super.initState();
    final plusHour = DateTime.now().add(const Duration(hours: 1));
    _date = DateTime(plusHour.year, plusHour.month, plusHour.day);
    _time = TimeOfDay(hour: plusHour.hour, minute: plusHour.minute);
    _customTime = TimeOfDay(hour: plusHour.hour, minute: plusHour.minute);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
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
    final note = _noteCtrl.text.trim();
    final price = _fullPrice;

    if (name.isEmpty || price <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Укажи имя и цену')),
      );
      return;
    }

    final dt = DateTime(
      _date.year,
      _date.month,
      _date.day,
      _time.hour,
      _time.minute,
    );

    final customDt = DateTime(
      _date.year,
      _date.month,
      _date.day,
      _customTime.hour,
      _customTime.minute,
    );

    Navigator.pop(
      context,
      BookingItem(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        dateTime: dt,
        clientName: name,
        phone: phone,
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
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: 'Телефон (необязательно; с ним попадёт в базу)',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _noteCtrl,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: 'Что делаем (маникюр, покрытие, дизайн)',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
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
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFFF2D55).withOpacity(0.1),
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
              activeColor: const Color(0xFFFF2D55),
              title: const Text('Включить будильник'),
              value: _alarmEnabled,
              onChanged: (v) => setState(() => _alarmEnabled = v),
            ),
            if (_alarmEnabled) ...[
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
            FilledButton(
              onPressed: _submit,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                backgroundColor: const Color(0xFFFF2D55),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Text(
                'Сохранить запись',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
