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
  deletedManual('Удалена вручную');

  final String label;
  const ArchiveStatus(this.label);
}

class AppSettings {
  final double salonPercent;

  const AppSettings({this.salonPercent = 40.0});

  double get masterFactor => (100.0 - salonPercent).clamp(0.0, 100.0) / 100.0;

  Map<String, dynamic> toJson() => {'salonPercent': salonPercent};

  factory AppSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const AppSettings();
    return AppSettings(
      salonPercent: (json['salonPercent'] as num?)?.toDouble() ?? 40.0,
    );
  }
}

class ManicureApp extends StatelessWidget {
  const ManicureApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Блокнот мастера',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: const Color(0xFFF2F2F7),
        colorScheme: const ColorScheme.light(
          primary: Color(0xFFFF2D55),
          secondary: Color(0xFFAF52DE),
          surface: Color(0xFFFFFFFF),
        ),
      ),
      home: const HomeScreen(),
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
    final mins = alarmMode.minutesBefore ?? 0;
    return dateTime.subtract(Duration(minutes: mins));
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

  factory BookingItem.fromJson(Map<String, dynamic> json) {
    final modeName = json['alarmMode'] as String?;
    final mode = AlarmMode.values.firstWhere(
      (m) => m.name == modeName,
      orElse: () => AlarmMode.before20Min,
    );
    final statusName = json['archiveStatus'] as String?;
    final status = ArchiveStatus.values.firstWhere(
      (s) => s.name == statusName,
      orElse: () => ArchiveStatus.completed,
    );
    return BookingItem(
      id: json['id'] as String,
      dateTime: DateTime.parse(json['dateTime'] as String),
      clientName: json['clientName'] as String,
      phone: json['phone'] as String? ?? '',
      treatmentNote: json['treatmentNote'] as String? ?? '',
      fullPrice: (json['fullPrice'] as num).toDouble(),
      masterAmount: (json['masterAmount'] as num).toDouble(),
      alarmEnabled: json['alarmEnabled'] as bool? ?? false,
      alarmMode: mode,
      customAlarmTime: json['customAlarmTime'] != null
          ? DateTime.parse(json['customAlarmTime'] as String)
          : null,
      paidToBalance: json['paidToBalance'] as bool? ?? false,
      isArchived: json['isArchived'] as bool? ?? false,
      archiveStatus: status,
      alarmFired: json['alarmFired'] as bool? ?? false,
    );
  }
}

class ClientProfile {
  final String phoneKey;
  final String displayName;
  final String phone;
  final int visitsCount;
  final double totalEarned;
  final DateTime lastVisit;
  final String lastNote;

  const ClientProfile({
    required this.phoneKey,
    required this.displayName,
    required this.phone,
    required this.visitsCount,
    required this.totalEarned,
    required this.lastVisit,
    required this.lastNote,
  });
}

class AppStorage {
  static const _bookingsKey = 'manicure_bookings_v4';
  static const _walletKey = 'manicure_wallet_balance_v4';
  static const _settingsKey = 'manicure_settings_v4';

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
    } catch (_) {
      openedDialer = false;
    }

    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          openedDialer
              ? 'Номер $cleanPhone скопирован, открываю звонок'
              : 'Номер $cleanPhone скопирован в буфер обмена',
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
            channelDescription: 'Громкий сигнал будильника для записей клиентов',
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
        action: SnackBarAction(
          label: 'Стоп',
          onPressed: () {
            stopAlarmSound();
          },
        ),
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
          item.treatmentNote.isNotEmpty
              ? '${item.treatmentNote} • ${DateFormat('HH:mm').format(item.dateTime)}'
              : 'Запись на ${DateFormat('HH:mm').format(item.dateTime)} • Чистая прибыль: ${item.masterAmount.toStringAsFixed(0)}',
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
          item.treatmentNote.isNotEmpty
              ? '${item.treatmentNote} • Запись ${DateFormat('HH:mm').format(item.dateTime)}'
              : 'Запись в ${DateFormat('HH:mm').format(item.dateTime)}',
          tz.TZDateTime.from(ringAt, tz.local),
          const NotificationDetails(
            android: AndroidNotificationDetails(
              'manicure_alarm_sound_v2',
              'Будильник записей',
              channelDescription: 'Громкий сигнал будильника для записей клиентов',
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
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<BookingItem> _bookings = [];
  double _walletBalance = 0.0;
  AppSettings _settings = const AppSettings();
  int _tabIndex = 0; // 0: Записи, 1: Будильник, 2: Клиенты, 3: Кошелёк, 4: Архив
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

  Future<void> _loadAndSync({required bool initial}) async {
    var list = initial
        ? await AppStorage.loadBookings()
        : List<BookingItem>.from(_bookings);
    var wallet = initial
        ? await AppStorage.loadWalletBalance()
        : _walletBalance;
    final sett = initial
        ? await AppStorage.loadSettings()
        : _settings;
    final now = DateTime.now();

    bool changed = false;
    final nextList = <BookingItem>[];

    for (final item in list) {
      var current = item;

      // Проверяем срабатывание будильника, если приложение открыто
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

      // Автоматический перевод выполненной записи в архив и начисление в кошелёк
      if (!current.isArchived && !current.dateTime.isAfter(now)) {
        await NotificationService.cancel(current.id);
        if (!current.paidToBalance) {
          wallet += current.masterAmount;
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

    if (!mounted) return;
    setState(() {
      _bookings = nextList;
      _walletBalance = wallet;
      _settings = sett;
      _loading = false;
    });
  }

  List<ClientProfile> _buildClients(List<BookingItem> all) {
    final map = <String, List<BookingItem>>{};
    for (final b in all) {
      final cleanPhone = b.phone.trim();
      if (cleanPhone.isEmpty) continue;
      final key = cleanPhone.replaceAll(RegExp(r'[^0-9+]'), '');
      if (key.isEmpty) continue;
      map.putIfAbsent(key, () => []).add(b);
    }

    final clients = map.entries.map((entry) {
      final items = entry.value
        ..sort((a, b) => b.dateTime.compareTo(a.dateTime));
      final latest = items.first;
      final earned = items.fold<double>(0.0, (sum, i) => sum + i.masterAmount);
      return ClientProfile(
        phoneKey: entry.key,
        displayName: latest.clientName,
        phone: latest.phone.trim(),
        visitsCount: items.length,
        totalEarned: earned,
        lastVisit: latest.dateTime,
        lastNote: latest.treatmentNote,
      );
    }).toList();

    clients.sort((a, b) => b.lastVisit.compareTo(a.lastVisit));
    return clients;
  }

  Future<void> _createBooking() async {
    final created = await showModalBottomSheet<BookingItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFFFFFFF),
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
    if (!alreadyPassed) {
      await NotificationService.syncBooking(savedItem);
    }

    if (!mounted) return;
    setState(() {
      _bookings = nextList;
      _walletBalance = nextWallet;
      _tabIndex = alreadyPassed ? 4 : 0;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          alreadyPassed
              ? 'Запись сразу в архиве (+${savedItem.masterAmount.toStringAsFixed(0)} в кошелёк)'
              : 'Запись создана: ${savedItem.clientName} на ${DateFormat('HH:mm').format(savedItem.dateTime)}',
        ),
      ),
    );
  }

  Future<void> _openBookingDetails(BookingItem item) async {
    final moveToArchiveManual = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: const Color(0xFFFFFFFF),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _BookingDetailsSheet(
        item: item,
        onCall: () => PhoneHelper.copyAndCall(context, item.phone),
      ),
    );

    if (moveToArchiveManual != true) return;

    await NotificationService.cancel(item.id);
    final nextList = _bookings.map((b) {
      if (b.id != item.id) return b;
      return b.copyWith(
        isArchived: true,
        archiveStatus: ArchiveStatus.deletedManual,
        alarmEnabled: false,
        paidToBalance: false,
      );
    }).toList();

    await AppStorage.saveBookings(nextList);

    if (!mounted) return;
    setState(() => _bookings = nextList);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          'Запись «${item.clientName}» перемещена в архив (без начисления в кошелёк)',
        ),
      ),
    );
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
            backgroundColor: const Color(0xFFFFFFFF),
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
                    filled: true,
                    fillColor: const Color(0xFFF2F2F7),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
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
                    filled: true,
                    fillColor: const Color(0xFFF2F2F7),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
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
    if (!mounted) return;
    setState(() => _walletBalance = result);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('Кошелёк обновлён: ${result.toStringAsFixed(0)}'),
      ),
    );
  }

  Future<void> _openSettings() async {
    final updated = await showModalBottomSheet<AppSettings>(
      context: context,
      backgroundColor: const Color(0xFFFFFFFF),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _SettingsSheet(settings: _settings),
    );
    if (updated == null) return;
    await AppStorage.saveSettings(updated);
    if (!mounted) return;
    setState(() => _settings = updated);
  }

  @override
  Widget build(BuildContext context) {
    final upcoming = _bookings.where((b) => !b.isArchived).toList()
      ..sort((a, b) => a.dateTime.compareTo(b.dateTime));
    final archive = _bookings.where((b) => b.isArchived).toList()
      ..sort((a, b) => b.dateTime.compareTo(a.dateTime));
    final clients = _buildClients(_bookings);
    final completedCount = archive
        .where((b) => b.archiveStatus == ArchiveStatus.completed)
        .length;

    return Scaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF2F2F7),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Блокнот мастера',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: Color(0xFF111111),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Остановить звук будильника',
            onPressed: () => NotificationService.stopAlarmSound(),
            icon: const Icon(Icons.volume_off_outlined, color: Color(0xFF111111)),
          ),
          IconButton(
            tooltip: 'Настройки',
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined, color: Color(0xFF111111)),
          ),
        ],
      ),
      floatingActionButton: _tabIndex == 0
          ? FloatingActionButton.extended(
              onPressed: _createBooking,
              backgroundColor: const Color(0xFFFF2D55),
              foregroundColor: Colors.white,
              elevation: 2,
              icon: const Icon(Icons.add_rounded),
              label: const Text(
                'Запись',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        backgroundColor: const Color(0xFFFFFFFF),
        indicatorColor: const Color(0xFFFFE5EC),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.event_note_outlined),
            selectedIcon: const Icon(Icons.event_note, color: Color(0xFFFF2D55)),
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
            label: 'Клиенты (${clients.length})',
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
                        subtitle:
                            'Включи нужную запись и выбери время сигнала',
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
                            'Добавляются только записи с указанным номером телефона',
                      ),
                      const SizedBox(height: 10),
                      if (clients.isEmpty)
                        const _EmptyCard(
                          text:
                              'Клиентов с номером телефона пока нет.\nУкажи номер при создании записи — клиент появится здесь.',
                        )
                      else
                        ...clients.map(
                          (c) => _ClientCard(
                            client: c,
                            onCall: () => PhoneHelper.copyAndCall(context, c.phone),
                          ),
                        ),
                    ] else if (_tabIndex == 3) ...[
                      const _SectionTitle(
                        title: 'Кошелёк',
                        subtitle:
                            'Чистая прибыль мастера после удержания процента салона',
                      ),
                      const SizedBox(height: 10),
                      _WalletCard(
                        balance: _walletBalance,
                        salonPercent: _settings.salonPercent,
                        completedVisits: completedCount,
                        onEdit: _editWalletWithPin,
                      ),
                    ] else ...[
                      const _SectionTitle(
                        title: 'Архив записей',
                        subtitle:
                            'Выполненные и удалённые вручную записи за 30 дней',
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
  final VoidCallback onEdit;

  const _WalletCard({
    required this.balance,
    required this.salonPercent,
    required this.completedVisits,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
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
              color: Color(0xFF6E6E73),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            balance.toStringAsFixed(0),
            style: const TextStyle(
              fontSize: 36,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
              color: Color(0xFF111111),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Выполнено записей: $completedVisits',
            style: const TextStyle(fontSize: 13, color: Color(0xFF6E6E73)),
          ),
          const SizedBox(height: 16),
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
        ],
      ),
    );
  }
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
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: Color(0xFF111111),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: const TextStyle(fontSize: 13, color: Color(0xFF6E6E73)),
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
        color: const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 14,
          height: 1.4,
          color: Color(0xFF6E6E73),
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
    final timeStr = DateFormat('dd.MM • HH:mm').format(item.dateTime);
    final alarmText = item.effectiveAlarmTime != null
        ? 'Сигнал ${DateFormat('HH:mm').format(item.effectiveAlarmTime!)}'
        : 'Без сигнала';
    final statusLabel = item.archiveStatus.label;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(18),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        onTap: onTap,
        leading: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: isArchive
                ? const Color(0xFFF2F2F7)
                : const Color(0xFFFFE5EC),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            timeStr,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: isArchive
                  ? const Color(0xFF6E6E73)
                  : const Color(0xFFFF2D55),
            ),
          ),
        ),
        title: Text(
          item.clientName,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: Color(0xFF111111),
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 3),
            if (item.phone.trim().isNotEmpty)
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
            if (item.treatmentNote.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(
                item.treatmentNote,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  color: Color(0xFF48484A),
                ),
              ),
            ],
            const SizedBox(height: 4),
            Text(
              isArchive
                  ? '$statusLabel • Чистая: ${item.masterAmount.toStringAsFixed(0)}'
                  : 'Чистая: ${item.masterAmount.toStringAsFixed(0)} • $alarmText',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF6E6E73),
              ),
            ),
          ],
        ),
        trailing: const Icon(Icons.chevron_right, color: Color(0xFF6E6E73)),
      ),
    );
  }
}

class _ClientCard extends StatelessWidget {
  final ClientProfile client;
  final VoidCallback onCall;

  const _ClientCard({required this.client, required this.onCall});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: const Color(0xFFFFE5EC),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Center(
              child: Text(
                client.displayName.isNotEmpty
                    ? client.displayName[0].toUpperCase()
                    : 'К',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFFFF2D55),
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
                    color: Color(0xFF111111),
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
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF6E6E73),
                  ),
                ),
                if (client.lastNote.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Последнее: ${client.lastNote}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF48484A),
                    ),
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
        color: const Color(0xFFFFFFFF),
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
                        color: Color(0xFF111111),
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
                            : const Color(0xFF6E6E73),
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
              final chipText = mode == AlarmMode.customTime &&
                      item.customAlarmTime != null
                  ? 'Своё (${DateFormat('HH:mm').format(item.customAlarmTime!)})'
                  : mode.label;

              return ChoiceChip(
                label: Text(chipText),
                selected: selected,
                selectedColor: const Color(0xFFFF2D55),
                backgroundColor: const Color(0xFFF2F2F7),
                labelStyle: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : const Color(0xFF111111),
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            item.clientName,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: Color(0xFF111111),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Дата и время: ${DateFormat('dd.MM.yyyy • HH:mm').format(item.dateTime)}',
            style: const TextStyle(fontSize: 14, color: Color(0xFF6E6E73)),
          ),
          const SizedBox(height: 10),
          if (hasPhone)
            InkWell(
              onTap: onCall,
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF2F2F7),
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
              color: const Color(0xFFF2F2F7),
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
                    color: Color(0xFF6E6E73),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  item.treatmentNote.isNotEmpty
                      ? item.treatmentNote
                      : 'Описание не указано',
                  style: const TextStyle(
                    fontSize: 15,
                    color: Color(0xFF111111),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Полная цена: ${item.fullPrice.toStringAsFixed(0)}  •  Чистая: ${item.masterAmount.toStringAsFixed(0)}',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Color(0xFF111111),
            ),
          ),
          if (!item.isArchived) ...[
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: () => Navigator.pop(context, true),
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

  @override
  void initState() {
    super.initState();
    _percent = widget.settings.salonPercent;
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
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: Color(0xFF111111),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Процент салона: ${_percent.toStringAsFixed(0)}% (тебе ${(100 - _percent).toStringAsFixed(0)}%)',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Color(0xFF111111),
            ),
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
            onPressed: () =>
                Navigator.pop(context, AppSettings(salonPercent: _percent)),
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
    final picked = await showTimePicker(
      context: context,
      initialTime: _time,
    );
    if (picked != null) setState(() => _time = picked);
  }

  Future<void> _pickCustomAlarm() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _customTime,
    );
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
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: Color(0xFF111111),
              ),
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
                filled: true,
                fillColor: const Color(0xFFF2F2F7),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: 'Телефон (необязательно; с ним попадёт в базу)',
                filled: true,
                fillColor: const Color(0xFFF2F2F7),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _noteCtrl,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: 'Что делаем (маникюр, покрытие, дизайн)',
                filled: true,
                fillColor: const Color(0xFFF2F2F7),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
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
                filled: true,
                fillColor: const Color(0xFFF2F2F7),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFF2F2F7),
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
              subtitle: const Text(
                'Настроить точное время можно и во вкладке «Будильник»',
              ),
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
                    backgroundColor: const Color(0xFFF2F2F7),
                    labelStyle: TextStyle(
                      color: selected ? Colors.white : const Color(0xFF111111),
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
