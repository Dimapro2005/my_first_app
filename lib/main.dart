import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

final FlutterLocalNotificationsPlugin _notificationsPlugin =
    FlutterLocalNotificationsPlugin();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  tz.initializeTimeZones();
  try {
    tz.setLocalLocation(tz.getLocation('Europe/Kyiv'));
  } catch (_) {}

  const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
  const initSettings = InitializationSettings(android: androidInit);
  await _notificationsPlugin.initialize(initSettings);

  final androidPlugin = _notificationsPlugin
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  await androidPlugin?.requestNotificationsPermission();
  await androidPlugin?.requestExactAlarmsPermission();

  runApp(const ManicureApp());
}

class ManicureApp extends StatelessWidget {
  const ManicureApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Маникюр — Блокнот',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF090A0F),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFE5B8C8),
          secondary: Color(0xFF9C7CF4),
          surface: Color(0xFF141622),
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
  final double fullPrice;
  final double masterAmount;
  final bool alarmEnabled;
  final bool paidToBalance;

  BookingItem({
    required this.id,
    required this.dateTime,
    required this.clientName,
    required this.phone,
    required this.fullPrice,
    required this.masterAmount,
    required this.alarmEnabled,
    this.paidToBalance = false,
  });

  BookingItem copyWith({
    String? id,
    DateTime? dateTime,
    String? clientName,
    String? phone,
    double? fullPrice,
    double? masterAmount,
    bool? alarmEnabled,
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
        'paidToBalance': paidToBalance,
      };

  factory BookingItem.fromJson(Map<String, dynamic> json) => BookingItem(
        id: json['id'] as String,
        dateTime: DateTime.parse(json['dateTime'] as String),
        clientName: json['clientName'] as String,
        phone: json['phone'] as String,
        fullPrice: (json['fullPrice'] as num).toDouble(),
        masterAmount: (json['masterAmount'] as num).toDouble(),
        alarmEnabled: json['alarmEnabled'] as bool? ?? false,
        paidToBalance: json['paidToBalance'] as bool? ?? false,
      );
}

class AppStorage {
  static const _bookingsKey = 'manicure_bookings_v1';
  static const _balanceKey = 'manicure_earned_balance_v1';

  static Future<List<BookingItem>> loadBookings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_bookingsKey);
    if (raw == null || raw.isEmpty) return [];

    final cutoff = DateTime.now().subtract(const Duration(days: 30));
    final list = (jsonDecode(raw) as List<dynamic>)
        .map((e) => BookingItem.fromJson(e as Map<String, dynamic>))
        // Прошедшие записи храним в архиве только 30 дней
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
  static int _notifIdFor(String id, int offset) =>
      (id.hashCode & 0x7fffffff) % 100000 + offset;

  static Future<void> scheduleForBooking(BookingItem item) async {
    await cancelForBooking(item.id);
    final now = DateTime.now();

    // Напоминание за 20 минут до записи
    final remindTime = item.dateTime.subtract(const Duration(minutes: 20));
    if (remindTime.isAfter(now)) {
      await _notificationsPlugin.zonedSchedule(
        _notifIdFor(item.id, 1),
        'Скоро запись: ${item.clientName}',
        'Через 20 минут (${DateFormat('HH:mm').format(item.dateTime)}) • Тебе: ${item.masterAmount.toStringAsFixed(0)}',
        tz.TZDateTime.from(remindTime, tz.local),
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'booking_reminder_20m',
            'Напоминание за 20 минут',
            channelDescription: 'Уведомление за 20 минут до начала записи',
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    }

    // Будильник по желанию в точное время записи
    if (item.alarmEnabled && item.dateTime.isAfter(now)) {
      await _notificationsPlugin.zonedSchedule(
        _notifIdFor(item.id, 2),
        'БУДИЛЬНИК: ${item.clientName}',
        'Время записи ${DateFormat('HH:mm').format(item.dateTime)} • ${item.phone}',
        tz.TZDateTime.from(item.dateTime, tz.local),
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'booking_alarm_channel',
            'Будильник записи',
            channelDescription: 'Сигнал будильника для записи клиента',
            importance: Importance.max,
            priority: Priority.max,
            playSound: true,
            enableVibration: true,
            fullScreenIntent: true,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    }
  }

  static Future<void> cancelForBooking(String id) async {
    await _notificationsPlugin.cancel(_notifIdFor(id, 1));
    await _notificationsPlugin.cancel(_notifIdFor(id, 2));
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<BookingItem> _bookings = [];
  double _earnedBalance = 0.0;
  bool _showArchive = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _syncState();
  }

  Future<void> _syncState() async {
    var list = await AppStorage.loadBookings();
    var balance = await AppStorage.loadBalance();
    final now = DateTime.now();

    // Автоматически начисляем деньги мастера за наступившие записи
    bool changed = false;
    final updated = list.map((item) {
      if (!item.paidToBalance && !item.dateTime.isAfter(now)) {
        balance += item.masterAmount;
        changed = true;
        return item.copyWith(paidToBalance: true);
      }
      return item;
    }).toList();

    if (changed) {
      list = updated;
      await AppStorage.saveBookings(list);
      await AppStorage.saveBalance(balance);
    }

    if (!mounted) return;
    setState(() {
      _bookings = list;
      _earnedBalance = balance;
      _loading = false;
    });
  }

  Future<void> _openCreateDialog() async {
    final created = await showModalBottomSheet<BookingItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF121420),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (_) => const _CreateBookingSheet(),
    );

    if (created == null) return;

    final now = DateTime.now();
    final alreadyPassed = !created.dateTime.isAfter(now);
    final itemToSave = created.copyWith(paidToBalance: alreadyPassed);

    final nextList = [..._bookings, itemToSave]
      ..sort((a, b) => a.dateTime.compareTo(b.dateTime));
    var nextBalance = _earnedBalance;
    if (alreadyPassed) {
      nextBalance += itemToSave.masterAmount;
    }

    await AppStorage.saveBookings(nextList);
    await AppStorage.saveBalance(nextBalance);
    await NotificationService.scheduleForBooking(itemToSave);

    if (!mounted) return;
    setState(() {
      _bookings = nextList;
      _earnedBalance = nextBalance;
    });
  }

  Future<void> _toggleAlarm(BookingItem item) async {
    final toggled = item.copyWith(alarmEnabled: !item.alarmEnabled);
    final nextList =
        _bookings.map((b) => b.id == item.id ? toggled : b).toList();
    await AppStorage.saveBookings(nextList);
    await NotificationService.scheduleForBooking(toggled);

    if (!mounted) return;
    setState(() => _bookings = nextList);
  }

  Future<void> _resetBalance() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF151826),
        title: const Text('Сбросить деньги?'),
        content: Text(
          'Текущая сумма мастера: ${_earnedBalance.toStringAsFixed(0)}. Обнулить счётчик после получения денег?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Убрать'),
          ),
        ],
      ),
    );

    if (confirm != true) return;
    await AppStorage.saveBalance(0.0);
    if (!mounted) return;
    setState(() => _earnedBalance = 0.0);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final upcoming = _bookings
        .where((b) => b.dateTime.isAfter(now))
        .toList()
      ..sort((a, b) => a.dateTime.compareTo(b.dateTime));

    final archive = _bookings
        .where((b) => !b.dateTime.isAfter(now))
        .toList()
      ..sort((a, b) => b.dateTime.compareTo(a.dateTime));

    final visibleList = _showArchive ? archive : upcoming;

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF0A0B10),
            Color(0xFF151226),
            Color(0xFF0C1422),
          ],
        ),
      ),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        floatingActionButton: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              colors: [Color(0xFF9C7CF4), Color(0xFFE58BA8)],
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF9C7CF4).withValues(alpha: 0.45),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: FloatingActionButton(
            onPressed: _openCreateDialog,
            backgroundColor: Colors.transparent,
            elevation: 0,
            child: const Icon(Icons.add, color: Colors.white, size: 30),
          ),
        ),
        body: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _syncState,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 18, 18, 96),
                    children: [
                      const Text(
                        'МОЙ БЛОКНОТ',
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Записи • Уведомление за 20 мин • Твои −40%',
                        style: TextStyle(color: Colors.white60, fontSize: 13),
                      ),
                      const SizedBox(height: 18),

                      // Карточка заработка мастера (не пропадает с архивом записей)
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(22),
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Color(0xFF241B3D),
                              Color(0xFF182238),
                            ],
                          ),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'ТВОИ ДЕНЬГИ (−40% САЛОНУ)',
                                  style: TextStyle(
                                    fontSize: 12,
                                    letterSpacing: 0.8,
                                    color: Colors.white70,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _earnedBalance.toStringAsFixed(0),
                                  style: const TextStyle(
                                    fontSize: 32,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                            TextButton.icon(
                              onPressed: _earnedBalance > 0 ? _resetBalance : null,
                              icon: const Icon(Icons.cleaning_services_outlined,
                                  size: 18),
                              label: const Text('Убрать'),
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFFE5B8C8),
                                backgroundColor:
                                    Colors.white.withValues(alpha: 0.08),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 16),

                      // Переключатель: Предстоящие / Архив (30 дней)
                      Row(
                        children: [
                          Expanded(
                            child: _ModeButton(
                              label: 'Записи (${upcoming.length})',
                              active: !_showArchive,
                              onTap: () => setState(() => _showArchive = false),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _ModeButton(
                              label: 'Архив 30д (${archive.length})',
                              active: _showArchive,
                              onTap: () => setState(() => _showArchive = true),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 16),

                      if (visibleList.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.04),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.09),
                            ),
                          ),
                          child: Text(
                            _showArchive
                                ? 'Архив пуст. Прошедшие записи лежат здесь до 30 дней.'
                                : 'Записей пока нет. Нажми + внизу, чтобы добавить.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white60),
                          ),
                        )
                      else
                        ...visibleList.map((item) => _BookingCard(
                              item: item,
                              isArchive: _showArchive,
                              onToggleAlarm: () => _toggleAlarm(item),
                            )),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

class _ModeButton extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _ModeButton({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: active
              ? const LinearGradient(
                  colors: [Color(0xFF6A4C93), Color(0xFF9C4668)],
                )
              : null,
          color: active ? null : Colors.white.withValues(alpha: 0.05),
          border: Border.all(
            color: active
                ? Colors.white.withValues(alpha: 0.35)
                : Colors.white.withValues(alpha: 0.1),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: active ? Colors.whi
