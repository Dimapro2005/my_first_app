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

  final androidImpl = _notifications
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  await androidImpl?.requestNotificationsPermission();
  await androidImpl?.requestExactAlarmsPermission();

  runApp(const ManicureApp());
}

class ManicureApp extends StatelessWidget {
  const ManicureApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Блокнот мастера',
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
  static int _idFor(String id, int offset) =>
      (id.hashCode & 0x7fffffff) % 100000 + offset;

  static Future<void> schedule(BookingItem item) async {
    await cancel(item.id);
    final now = DateTime.now();

    final remindAt = item.dateTime.subtract(const Duration(minutes: 20));
    if (remindAt.isAfter(now)) {
      await _notifications.zonedSchedule(
        _idFor(item.id, 1),
        'Через 20 минут: ${item.clientName}',
        'Запись на ${DateFormat('HH:mm').format(item.dateTime)} • Тебе: ${item.masterAmount.toStringAsFixed(0)}',
        tz.TZDateTime.from(remindAt, tz.local),
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'reminder_20m',
            'Напоминание за 20 минут',
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    }

    if (item.alarmEnabled && item.dateTime.isAfter(now)) {
      await _notifications.zonedSchedule(
        _idFor(item.id, 2),
        'БУДИЛЬНИК: ${item.clientName}',
        'Запись сейчас (${DateFormat('HH:mm').format(item.dateTime)}) • ${item.phone}',
        tz.TZDateTime.from(item.dateTime, tz.local),
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'alarm_channel',
            'Будильник записи',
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

  static Future<void> cancel(String id) async {
    await _notifications.cancel(_idFor(id, 1));
    await _notifications.cancel(_idFor(id, 2));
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
  bool _showArchive = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refreshData();
  }

  Future<void> _refreshData() async {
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
      backgroundColor: const Color(0xFF131522),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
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
    await NotificationService.schedule(savedItem);

    if (!mounted) return;
    setState(() {
      _bookings = nextList;
      _balance = nextBalance;
    });
  }

  Future<void> _toggleAlarm(BookingItem item) async {
    final toggled = item.copyWith(alarmEnabled: !item.alarmEnabled);
    final nextList =
        _bookings.map((b) => b.id == item.id ? toggled : b).toList();

    await AppStorage.saveBookings(nextList);
    await NotificationService.schedule(toggled);

    if (!mounted) return;
    setState(() => _bookings = nextList);
  }

  Future<void> _clearBalance() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF161928),
        title: const Text('Убрать деньги?'),
        content: Text(
          'На счету ${_balance.toStringAsFixed(0)}. Обнулить счётчик?',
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

    final currentList = _showArchive ? archive : upcoming;

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF090A0F),
            Color(0xFF17132B),
            Color(0xFF0D1524),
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
                color: const Color(0xFF9C7CF4).withOpacity(0.45),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: FloatingActionButton(
            onPressed: _createBooking,
            backgroundColor: Colors.transparent,
            elevation: 0,
            child: const Icon(Icons.add, color: Colors.white, size: 30),
          ),
        ),
        body: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _refreshData,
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
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(22),
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Color(0xFF261C40),
                              Color(0xFF19243B),
                            ],
                          ),
                          border: Border.all(
                            color: Colors.white.withOpacity(0.14),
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
                                  _balance.toStringAsFixed(0),
                                  style: const TextStyle(
                                    fontSize: 32,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                            TextButton.icon(
                              onPressed: _balance > 0 ? _clearBalance : null,
                              icon: const Icon(
                                Icons.cleaning_services_outlined,
                                size: 18,
                              ),
                              label: const Text('Убрать'),
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFFE5B8C8),
                                backgroundColor:
                                    Colors.white.withOpacity(0.08),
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
                      Row(
                        children: [
                          Expanded(
                            child: _TabButton(
                              text: 'Записи (${upcoming.length})',
                              active: !_showArchive,
                              onTap: () => setState(() => _showArchive = false),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _TabButton(
                              text: 'Архив 30д (${archive.length})',
                              active: _showArchive,
                              onTap: () => setState(() => _showArchive = true),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (currentList.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.04),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: Colors.white.withOpacity(0.09),
                            ),
                          ),
                          child: Text(
                            _showArchive
                                ? 'Архив пуст. Прошедшие записи хранятся 30 дней.'
                                : 'Записей нет. Нажми + внизу, чтобы создать.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white60),
                          ),
                        )
                      else
                        ...currentList.map(
                          (item) => _BookingCard(
                            item: item,
                            isArchive: _showArchive,
                            onToggleAlarm: () => _toggleAlarm(item),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  final String text;
  final bool active;
  final VoidCallback onTap;

  const _TabButton({
    required this.text,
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
          color: active ? null : Colors.white.withOpacity(0.05),
          border: Border.all(
            color: active
                ? Colors.white.withOpacity(0.35)
                : Colors.white.withOpacity(0.1),
          ),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: active ? Colors.white : Colors.white60,
          ),
        ),
      ),
    );
  }
}

class _BookingCard extends StatelessWidget {
  final BookingItem item;
  final bool isArchive;
  final VoidCallback onToggleAlarm;

  const _BookingCard({
    required this.item,
    required this.isArchive,
    required this.onToggleAlarm,
  });

  @override
  Widget build(BuildContext context) {
    final dateStr = DateFormat('dd.MM.yyyy • HH:mm').format(item.dateTime);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withOpacity(0.08),
            Colors.white.withOpacity(0.03),
             ],
        ),
        border: Border.all(color: Colors.white.withOpacity(0.12)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dateStr,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFFE5B8C8),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  item.clientName,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  item.phone,
                  style: const TextStyle(fontSize: 13, color: Colors.white70),
                ),
                const SizedBox(height: 8),
                Text(
                  'Полная: ${item.fullPrice.toStringAsFixed(0)}  →  Твои (−40%): ${item.masterAmount.toStringAsFixed(0)}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          if (!isArchive)
            IconButton(
              onPressed: onToggleAlarm,
              tooltip: 'Будильник на запись',
              icon: Icon(
                item.alarmEnabled ? Icons.alarm_on : Icons.alarm_off,
                color: item.alarmEnabled
                    ? const Color(0xFFE5B8C8)
                    : Colors.white38,
                size: 28,
              ),
            ),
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
  DateTime _date = DateTime.now();
  TimeOfDay _time = const TimeOfDay(hour: 12, minute: 0);
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  bool _alarmEnabled = false;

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

  void _submit() {
    final name = _nameCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    final price = _fullPrice;

    if (name.isEmpty || phone.isEmpty || price <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Заполни имя, номер телефона и цену')),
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, bottomInset + 22),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Новая запись',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.calendar_today, size: 16),
                    label: Text(DateFormat('dd.MM.yyyy').format(_date)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickTime,
                    icon: const Icon(Icons.access_time, size: 16),
                    label: Text(_time.format(context)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Имя',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Номер телефона',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _priceCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Цена (полная сумма)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.06),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                'Результат (−40% салон): ${_masterResult.toStringAsFixed(0)}',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFE5B8C8),
                ),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Будильник на запись (по желанию)'),
              subtitle:
                  const Text('Уведомление за 20 минут придёт автоматически'),
              value: _alarmEnabled,
              onChanged: (val) => setState(() => _alarmEnabled = val),
            ),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: _submit,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                backgroundColor: const Color(0xFF9C7CF4),
                foregroundColor: Colors.white,
              ),
              child: const Text(
                'Создать запись',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
