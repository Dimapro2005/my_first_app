import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

final FlutterLocalNotificationsPlugin _notifications =
    FlutterLocalNotificationsPlugin();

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

class ManicureApp extends StatelessWidget {
  const ManicureApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Студия • Блокнот',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF000000),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFFF375F),
          secondary: Color(0xFFBF5AF2),
          surface: Color(0xFF1C1C1E),
        ),
        fontFamily: 'SF Pro Display',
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
    required this.fullPrice,
    required this.masterAmount,
    required this.alarmEnabled,
    this.alarmMode = AlarmMode.before20Min,
    this.customAlarmTime,
    this.paidToBalance = false,
  });

  DateTime? get effectiveAlarmTime {
    if (!alarmEnabled) return null;
    if (alarmMode == AlarmMode.customTime) {
      return customAlarmTime;
    }
    final mins = alarmMode.minutesBefore ?? 0;
    return dateTime.subtract(Duration(minutes: mins));
  }

  BookingItem copyWith({
    String? id,
    DateTime? dateTime,
    String? clientName,
    String? phone,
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

class AppStorage {
  static const _bookingsKey = 'manicure_bookings_v2';
  static const _balanceKey = 'manicure_earned_balance_v2';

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
}

class NotificationService {
  static bool _permissionsRequested = false;

  static int _idFor(String id, int offset) =>
      (id.hashCode & 0x7fffffff) % 100000 + offset;

  static Future<void> ensurePermissions() async {
    if (_permissionsRequested) return;
    _permissionsRequested = true;
    try {
      final androidImpl = _notifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      await androidImpl?.requestNotificationsPermission();
      await androidImpl?.requestExactAlarmsPermission();
    } catch (_) {}
  }

  static Future<void> syncBooking(BookingItem item) async {
    await cancel(item.id);
    final now = DateTime.now();

    final autoRemind = item.dateTime.subtract(const Duration(minutes: 20));
    if (autoRemind.isAfter(now)) {
      await ensurePermissions();
      try {
        await _notifications.zonedSchedule(
          _idFor(item.id, 1),
          'Через 20 минут • ${item.clientName}',
          'Запись на ${DateFormat('HH:mm').format(item.dateTime)} • Тебе: ${item.masterAmount.toStringAsFixed(0)}',
          tz.TZDateTime.from(autoRemind, tz.local),
          const NotificationDetails(
            android: AndroidNotificationDetails(
              'reminder_20m',
              'Напоминание за 20 минут',
              importance: Importance.high,
              priority: Priority.high,
            ),
          ),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
        );
      } catch (_) {}
    }

    final ringAt = item.effectiveAlarmTime;
    if (item.alarmEnabled && ringAt != null && ringAt.isAfter(now)) {
      await ensurePermissions();
      try {
        await _notifications.zonedSchedule(
          _idFor(item.id, 2),
          'БУДИЛЬНИК • ${item.clientName}',
          'Время ${DateFormat('HH:mm').format(ringAt)} (запись ${DateFormat('HH:mm').format(item.dateTime)}) • ${item.phone}',
          tz.TZDateTime.from(ringAt, tz.local),
          const NotificationDetails(
            android: AndroidNotificationDetails(
              'custom_alarm_channel',
              'Будильник мастера',
              importance: Importance.max,
              priority: Priority.max,
              playSound: true,
              enableVibration: true,
            ),
          ),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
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
  int _tabIndex = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    var list = await AppStorage.loadBookings();
    var bal = await AppStorage.loadBalance();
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
      _loading = false;
    });
  }

  Future<void> _createBooking() async {
    final created = await showModalBottomSheet<BookingItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF161618),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const _CreateBookingSheet(),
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
      _tabIndex = passed ? 2 : 0;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: const Color(0xFF2C2C2E),
        behavior: SnackBarBehavior.floating,
        content: Text(
          passed
              ? 'Добавлено в архив (+${savedItem.masterAmount.toStringAsFixed(0)} на баланс)'
              : 'Запись создана: ${savedItem.clientName} на ${DateFormat('HH:mm').format(savedItem.dateTime)}',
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
      ),
    );
  }

  Future<void> _clearBalance() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1C1C1E),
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
              style: TextStyle(color: Color(0xFFFF375F)),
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
      @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final upcoming = _bookings.where((b) => b.dateTime.isAfter(now)).toList()
      ..sort((a, b) => a.dateTime.compareTo(b.dateTime));
    final archive = _bookings.where((b) => !b.dateTime.isAfter(now)).toList()
      ..sort((a, b) => b.dateTime.compareTo(a.dateTime));

    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      floatingActionButton: _tabIndex == 0
          ? FloatingActionButton.extended(
              onPressed: _createBooking,
              backgroundColor: const Color(0xFFFF375F),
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
        backgroundColor: const Color(0xFF121214),
        indicatorColor: const Color(0xFF2C2C2E),
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.event_note_outlined),
            selectedIcon: const Icon(Icons.event_note, color: Color(0xFFFF375F)),
            label: 'Записи (${upcoming.length})',
          ),
          const NavigationDestination(
            icon: Icon(Icons.alarm_outlined),
            selectedIcon: Icon(Icons.alarm, color: Color(0xFFFF375F)),
            label: 'Будильник',
          ),
          NavigationDestination(
            icon: const Icon(Icons.history_outlined),
            selectedIcon: const Icon(Icons.history, color: Color(0xFFFF375F)),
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
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 96),
                  children: [
                    _BalanceCard(
                      balance: _balance,
                      onClear: _balance > 0 ? _clearBalance : null,
                    ),
                    const SizedBox(height: 18),
                    if (_tabIndex == 0) ...[
                      const _SectionTitle(
                        title: 'Предстоящие записи',
                        subtitle: 'Напоминание за 20 минут приходит автоматически',
                      ),
                      const SizedBox(height: 10),
                      if (upcoming.isEmpty)
                        const _EmptyCard(
                          text:
                              'Пока нет предстоящих записей.\nНажми «+ Запись», чтобы добавить клиента.',
                        )
                      else
                        ...upcoming.map((b) => _ScheduleTile(item: b)),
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
                    ] else ...[
                      const _SectionTitle(
                        title: 'Архив за 30 дней',
                        subtitle:
                            'Прошедшие визиты и начисления (−40% уже вычтены)',
                      ),
                      const SizedBox(height: 10),
                      if (archive.isEmpty)
                        const _EmptyCard(
                          text: 'Архив пуст. Завершённые записи появятся здесь.',
                        )
                      else
                        ...archive.map(
                          (b) => _ScheduleTile(item: b, isArchive: true),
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
  final VoidCallback? onClear;

  const _BalanceCard({required this.balance, required this.onClear});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'ЗАРАБОТОК (−40% САЛОНУ)',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.7,
                    color: Color(0xFF98989F),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  balance.toStringAsFixed(0),
                  style: const TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.6,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          FilledButton.tonal(
            onPressed: onClear,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF2C2C2E),
              foregroundColor: const Color(0xFFFF375F),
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
            fontSize: 21,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: const TextStyle(fontSize: 13, color: Color(0xFF98989F)),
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
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 14,
          height: 1.4,
          color: Color(0xFF98989F),
        ),
      ),
    );
  }
}

class _ScheduleTile extends StatelessWidget {
  final BookingItem item;
  final bool isArchive;

  const _ScheduleTile({required this.item, this.isArchive = false});

  @override
  Widget build(BuildContext context) {
    final dateStr = DateFormat('dd.MM • HH:mm').format(item.dateTime);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF2C2C2E),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              dateStr,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFFFF375F),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.clientName,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  item.phone,
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF98989F),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Чек ${item.fullPrice.toStringAsFixed(0)} → Твои ${item.masterAmount.toStringAsFixed(0)}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          if (!isArchive && item.alarmEnabled)
            const Icon(Icons.alarm, color: Color(0xFFFF375F), size: 20),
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
        color: const Color(0xFF1C1C1E),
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
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      ringLabel,
                      style: TextStyle(
                        fontSize: 13,
                        color: item.alarmEnabled
                            ? const Color(0xFFFF375F)
                            : const Color(0xFF98989F),
                      ),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: item.alarmEnabled,
                activeColor: const Color(0xFFFF375F),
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
                selectedColor: const Color(0xFFFF375F),
                backgroundColor: const Color(0xFF2C2C2E),
                labelStyle: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: selected ? Colors.white : const Color(0xFFE5E5EA),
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

class _CreateBookingSheet extends StatefulWidget {
  const _CreateBookingSheet();

  @override
  State<_CreateBookingSheet> createState() => _CreateBookingSheetState();
}

class _CreateBookingSheetState extends State<_CreateBookingSheet> {
  late DateTime _date;
  late TimeOfDay _time;
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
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
    _priceCtrl.dispose();
    super.dispose();
  }

  double get _fullPrice {
    final cleaned = _priceCtrl.text.replaceAll(',', '.').trim();
    return double.tryParse(cleaned) ?? 0.0;
  }

  double get _masterResult => _fullPrice * 0.6;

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
        fullPrice: price,
        masterAmount: price * 0.6,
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
                filled: true,
                fillColor: const Color(0xFF2C2C2E),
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
                fillColor: const Color(0xFF2C2C2E),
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
                fillColor: const Color(0xFF2C2C2E),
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
                color: const Color(0xFF2C2C2E),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                'Твои (−40% салон): ${_masterResult.toStringAsFixed(0)}',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFFFF375F),
                ),
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              activeColor: const Color(0xFFFF375F),
              title: const Text('Включить будильник'),
              subtitle: const Text('Настроить точное время можно и во вкладке «Будильник»'),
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
                    selectedColor: const Color(0xFFFF375F),
                    backgroundColor: const Color(0xFF2C2C2E),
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
                backgroundColor: const Color(0xFFFF375F),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Text(
                'Сохранить запись',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
