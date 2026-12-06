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

const MethodChannel _dialerChannel = MethodChannel('manicure_app/dialer');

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
  });

  DateTime? get effectiveAlarmTime {
    if (!alarmEnabled) return null;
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
      };

  factory BookingItem.fromJson(Map<String, dynamic> json) {
    final modeName = json['alarmMode'] as String?;
    final mode = AlarmMode.values.firstWhere(
      (m) => m.name == modeName,
      orElse: () => AlarmMode.before20Min,
    );
    return BookingItem(
      id: json['id'] as String,
      dateTime: DateTime.parse(json['dateTime'] as String),
      clientName: json['clientName'] as String,
      phone: json['phone'] as String,
      treatmentNote: json['treatmentNote'] as String? ?? '',
      fullPrice: (json['fullPrice'] as num).toDouble(),
      masterAmount: (json['masterAmount'] as num).toDouble(),
      alarmEnabled: json['alarmEnabled'] as bool? ?? false,
      alarmMode: mode,
      customAlarmTime: json['customAlarmTime'] != null
          ? DateTime.parse(json['customAlarmTime'] as String)
          : null,
      paidToBalance: json['paidToBalance'] as bool? ?? false,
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
  static const _bookingsKey = 'manicure_bookings_v3';
  static const _balanceKey = 'manicure_earned_balance_v3';
  static const _settingsKey = 'manicure_settings_v3';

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

  static Future<double> loadBalance() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble(_balanceKey) ?? 0.0;
  }

  static Future<void> saveBalance(double amount) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_balanceKey, amount);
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
      final res = await _dialerChannel.invokeMethod<bool>(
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

  static Future<void> testAlarmNow(BuildContext context) async {
    await requestAlarmPermissions();
    try {
      await _notifications.show(
        999001,
        'Тест будильника • Маникюр',
        'Звук и уведомление работают.',
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'manicure_alarm_v1',
            'Будильник записей',
            channelDescription: 'Сигнал будильника для записей клиентов',
            importance: Importance.max,
            priority: Priority.max,
            playSound: true,
            enableVibration: true,
            category: AndroidNotificationCategory.alarm,
          ),
        ),
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Тестовый сигнал отправлен'),
        ),
      );
    } catch (_) {}
  }

  static Future<void> syncBooking(BookingItem item) async {
    await cancel(item.id);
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
              : 'Запись на ${DateFormat('HH:mm').format(item.dateTime)} • Тебе: ${item.masterAmount.toStringAsFixed(0)}',
          tz.TZDateTime.from(autoRemind, tz.local),
          const NotificationDetails(
            android: AndroidNotificationDetails(
              'manicure_remind_20m',
              'Напоминание за 20 минут',
              importance: Importance.high,
              priority: Priority.high,
            ),
          ),
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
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
              ? '${item.treatmentNote} • Запись ${DateFormat('HH:mm').format(item.dateTime)} • ${item.phone}'
              : 'Запись в ${DateFormat('HH:mm').format(item.dateTime)} • ${item.phone}',
          tz.TZDateTime.from(ringAt, tz.local),
          const NotificationDetails(
            android: AndroidNotificationDetails(
              'manicure_alarm_v1',
              'Будильник записей',
              channelDescription: 'Сигнал будильника для записей клиентов',
              importance: Importance.max,
              priority: Priority.max,
              playSound: true,
              enableVibration: true,
              category: AndroidNotificationCategory.alarm,
            ),
          ),
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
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
  double _balance = 0.0;
  AppSettings _settings = const AppSettings();
  int _tabIndex = 0; // 0: Записи, 1: Будильник, 2: Клиенты, 3: Архив
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    var list = await AppStorage.loadBookings();
    var bal = await AppStorage.loadBalance();
    final sett = await AppStorage.loadSettings();
    final now = DateTime.now();

    bool changed = false;
    final updated = list.map((item) {
      if (!item.paidToBalance && !item.dateTime.isAfter(now)) {
        bal += item.masterAmount;
        changed = true;
        return item.copyWith(paidToBalance: true);
      }
      return item;
    }).toList();

    if (changed) {
      list = updated;
      await AppStorage.saveBookings(list);
      await AppStorage.saveBalance(bal);
    }

    if (!mounted) return;
    setState(() {
      _bookings = list;
      _balance = bal;
      _settings = sett;
      _loading = false;
    });
  }

  List<ClientProfile> _buildClients(List<BookingItem> all) {
    final map = <String, List<BookingItem>>{};
    for (final b in all) {
      final digits = b.phone.replaceAll(RegExp(r'[^0-9+]'), '');
      if (digits.isEmpty) continue;
      map.putIfAbsent(digits, () => []).add(b);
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
    final passed = !created.dateTime.isAfter(now);
    final savedItem = created.copyWith(paidToBalance: passed);

    final nextList = [..._bookings, savedItem]
      ..sort((a, b) => a.dateTime.compareTo(b.dateTime));
    final nextBalance = passed ? _balance + savedItem.masterAmount : _balance;

    await AppStorage.saveBookings(nextList);
    await AppStorage.saveBalance(nextBalance);
    await NotificationService.syncBooking(savedItem);

    if (!mounted) return;
    setState(() {
      _bookings = nextList;
      _balance = nextBalance;
      _tabIndex = passed ? 3 : 0;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          passed
              ? 'Добавлено в архив (+${savedItem.masterAmount.toStringAsFixed(0)} на баланс)'
              : 'Запись создана: ${savedItem.clientName} на ${DateFormat('HH:mm').format(savedItem.dateTime)}',
        ),
      ),
    );
  }

  Future<void> _openBookingDetails(BookingItem item) async {
    final deleted = await showModalBottomSheet<bool>(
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

    if (deleted != true) return;

    await NotificationService.cancel(item.id);
    final nextList = _bookings.where((b) => b.id != item.id).toList();
    await AppStorage.saveBookings(nextList);

    if (!mounted) return;
    setState(() => _bookings = nextList);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('Запись «${item.clientName}» удалена'),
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
      ),
    );
  }

  Future<void> _clearBalance() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFFFFFFF),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Обнулить заработок?'),
        content: Text(
          'Текущий баланс: ${_balance.toStringAsFixed(0)}. Сбросить в 0?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Убрать',
              style: TextStyle(color: Color(0xFFFF2D55)),
            ),
          ),
        ],
      ),
    );

    if (ok != true) return;
    await AppStorage.saveBalance(0.0);
    if (!mounted) return;
    setState(() => _balance = 0.0);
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
    final now = DateTime.now();
    final upcoming = _bookings.where((b) => b.dateTime.isAfter(now)).toList()
      ..sort((a, b) => a.dateTime.compareTo(b.dateTime));
    final archive = _bookings.where((b) => !b.dateTime.isAfter(now)).toList()
      ..sort((a, b) => b.dateTime.compareTo(a.dateTime));
    final clients = _buildClients(_bookings);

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
                onRefresh: _loadData,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 96),
                  children: [
                    _BalanceCard(
                      balance: _balance,
                      salonPercent: _settings.salonPercent,
                      onClear: _balance > 0 ? _clearBalance : null,
                    ),
                    const SizedBox(height: 18),
                    if (_tabIndex == 0) ...[
                      const _SectionTitle(
                        title: 'Предстоящие записи',
                        subtitle:
                            'Нажми на клиента, чтобы открыть описание маникюра или удалить запись',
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
                            'Включи нужную запись и выбери, во сколько сработает сигнал',
                      ),
                      const SizedBox(height: 10),
                      if (upcoming.isEmpty)
                        const _EmptyCard(
                          text:
                              'Нет активных записей для настройки будильника.\nСоздай запись во вкладке «Записи».',
                        )
                      else
                        ...upcoming.map(
                          (b) => _AlarmControlCard(
                            item: b,
                            onToggle: (val) =>
                                _updateBooking(b.copyWith(alarmEnabled: val)),
                            onSelectMode: (mode) {
                              if (mode == AlarmMode.customTime) {
                                _pickCustomAlarmTime(b);
                              } else {
                                _updateBooking(
                                  b.copyWith(
                                    alarmEnabled: true,
                                    alarmMode: mode,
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
                            'Нажми на номер — он скопируется и откроется звонок',
                      ),
                      const SizedBox(height: 10),
                      if (clients.isEmpty)
                        const _EmptyCard(
                          text:
                              'База клиентов пока пуста.\nДобавь запись с номером телефона — клиент появится здесь автоматически.',
                        )
                      else
                        ...clients.map(
                          (c) => _ClientCard(
                            client: c,
                            onCall: () => PhoneHelper.copyAndCall(context, c.phone),
                          ),
                        ),
                    ] else ...[
                      const _SectionTitle(
                        title: 'Архив за 30 дней',
                        subtitle:
                            'Нажми на запись для просмотра описания или удаления',
                      ),
                      const SizedBox(height: 10),
                      if (archive.isEmpty)
                        const _EmptyCard(
                          text: 'Архив пуст. Завершённые записи появятся здесь.',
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

class _BalanceCard extends StatelessWidget {
  final double balance;
  final double salonPercent;
  final VoidCallback? onClear;

  const _BalanceCard({
    required this.balance,
    required this.salonPercent,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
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
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ЗАРАБОТОК (−${salonPercent.toStringAsFixed(0)}% САЛОНУ)',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: Color(0xFF6E6E73),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  balance.toStringAsFixed(0),
                  style: const TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                    color: Color(0xFF111111),
                  ),
                ),
              ],
            ),
          ),
          FilledButton.tonal(
            onPressed: onClear,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFFE5EC),
              foregroundColor: const Color(0xFFFF2D55),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text('Убрать'),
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
                  ? 'Твои: ${item.masterAmount.toStringAsFixed(0)} (из ${item.fullPrice.toStringAsFixed(0)})'
                  : 'Твои: ${item.masterAmount.toStringAsFixed(0)} • $alarmText',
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
            'Полная цена: ${item.fullPrice.toStringAsFixed(0)}  •  Твои: ${item.masterAmount.toStringAsFixed(0)}',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Color(0xFF111111),
            ),
          ),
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
            icon: const Icon(Icons.delete_outline),
            label: const Text(
              'Удалить запись',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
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
            onPressed: () => NotificationService.testAlarmNow(context),
            icon: const Icon(Icons.notifications_active_outlined),
            label: const Text('Проверить сигнал будильника сейчас'),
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

    if (name.isEmpty || phone.isEmpty || price <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Укажи имя, телефон и цену')),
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
                labelText: 'Телефон',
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
                'Твои (−${widget.settings.salonPercent.toStringAsFixed(0)}% салон): ${_masterResult.toStringAsFixed(0)}',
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
