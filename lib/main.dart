import 'package:flutter/material.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'dart:async';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Настройка уведомлений
  tz.initializeTimeZones();
  final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();
  const AndroidInitializationSettings initializationSettingsAndroid = AndroidInitializationSettings('@mipmap/ic_launcher');
  const InitializationSettings initializationSettings = InitializationSettings(android: initializationSettingsAndroid);
  await flutterLocalNotificationsPlugin.initialize(initializationSettings);

  runApp(const ManicureApp());
}

class Appointment {
  String id;
  String date;
  String time;
  String name;
  String phone;
  int totalClient;
  int totalMaster;
  bool isArchived;
  int archiveDate; // Дата архивации (для удаления через 30 дней)
  
  Appointment({
    required this.id,
    required this.date,
    required this.time,
    required this.name,
    required this.phone,
    required this.totalClient,
    required this.totalMaster,
    this.isArchived = false,
    this.archiveDate = 0,
  });

  Map<String, dynamic> toJson() => {
    'id': id, 'date': date, 'time': time, 'name': name, 'phone': phone,
    'totalClient': totalClient, 'totalMaster': totalMaster, 
    'isArchived': isArchived, 'archiveDate': archiveDate
  };

  factory Appointment.fromJson(Map<String, dynamic> json) => Appointment(
    id: json['id'], date: json['date'], time: json['time'], 
    name: json['name'], phone: json['phone'],
    totalClient: json['totalClient'], totalMaster: json['totalMaster'],
    isArchived: json['isArchived'] ?? false, 
    archiveDate: json['archiveDate'] ?? 0,
  );
}

class ManicureApp extends StatelessWidget {
  const ManicureApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Мои записи',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.transparent,
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF6B4CFF),
          secondary: Color(0xFFFF4C7D),
        ),
        fontFamily: 'Roboto',
      ),
      home: const MainScreen(),
    );
  }
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  List<Appointment> appointments = [];
  int walletBalance = 0; // Твой личный кошелек
  bool isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final prefs = await SharedPreferences.getInstance();
    
    String? apptsJson = prefs.getString('appointments_v2');
    if (apptsJson != null) {
      List<dynamic> decoded = jsonDecode(apptsJson);
      appointments = decoded.map((e) => Appointment.fromJson(e)).toList();
      
      // Удаляем старые записи из архива (старше 30 дней)
      int now = DateTime.now().millisecondsSinceEpoch;
      int thirtyDays = 30 * 24 * 60 * 60 * 1000;
      appointments.removeWhere((a) => a.isArchived && (now - a.archiveDate > thirtyDays));
    }
    
    walletBalance = prefs.getInt('walletBalance') ?? 0;
    setState(() => isLoading = false);
  }

  Future<void> _saveData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('appointments_v2', jsonEncode(appointments.map((e) => e.toJson()).toList()));
    await prefs.setInt('walletBalance', walletBalance);
  }

  // Установка уведомления за 20 минут
  Future<void> _scheduleNotification(Appointment appt) async {
    try {
      // Парсим дату и время
      List<String> dateParts = appt.date.split('.');
      List<String> timeParts = appt.time.split(':');
      if (dateParts.length != 3 || timeParts.length != 2) return;

      int day = int.parse(dateParts[0]);
      int month = int.parse(dateParts[1]);
      int year = int.parse(dateParts[2]);
      int hour = int.parse(timeParts[0]);
      int minute = int.parse(timeParts[1]);

      // Вычитаем 20 минут
      DateTime now = DateTime.now();
      DateTime scheduledDate = DateTime(year, month, day, hour, minute).subtract(const Duration(minutes: 20));
      
      // Если время уже прошло, не ставим
      if (scheduledDate.isBefore(now)) return;

      final FlutterLocalNotificationsPlugin fln = FlutterLocalNotificationsPlugin();
      await fln.zonedSchedule(
        appt.id.hashCode,
        'Скоро запись! ✨',
        'Клиент: ${appt.name}\nВремя: ${appt.time}',
        tz.TZDateTime.from(scheduledDate, tz.local),
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'manicure_channel', 'Записи',
            importance: Importance.max,
            priority: Priority.high,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
      );
    } catch (e) {
      print('Ошибка уведомления: $e');
    }
  }

  void _markAsDone(Appointment appt) {
    setState(() {
      appt.isArchived = true;
      appt.archiveDate = DateTime.now().millisecondsSinceEpoch;
      walletBalance += appt.totalMaster; // Деньги идут в кошелек
      _saveData();
    });
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Запись завершена! Деньги в кошельке.')));
  }

  @override
  Widget build(BuildContext context) {
    List<Appointment> activeAppts = appointments.where((a) => !a.isArchived).toList();
    List<Appointment> archivedAppts = appointments.where((a) => a.isArchived).toList();

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [Color(0xFF0F0C29), Color(0xFF302B63), Color(0xFF24243E)],
          ),
        ),
        child: SafeArea(
          child: isLoading ? const Center(child: CircularProgressIndicator()) : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Шапка с балансом
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Мои записи', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Colors.white)),
                        const SizedBox(height: 4),
                        Text('В кошельке: $walletBalance грн', style: const TextStyle(fontSize: 16, color: Color(0xFF00E676), fontWeight: FontWeight.w600)),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: Colors.white.withOpacity(0.1), borderRadius: BorderRadius.circular(12)),
                      child: const Icon(Icons.account_balance_wallet, color: Colors.white70),
                    )
                  ],
                ),
              ),
              
              Expanded(
                child: DefaultTabController(
                  length: 2,
                  child: Column(
                    children: [
                      const TabBar(
                        indicatorColor: Color(0xFF6B4CFF),
                        labelColor: Colors.white,
                        unselectedLabelColor: Colors.white54,
                        tabs: [Tab(text: 'Активные'), Tab(text: 'Архив (30 дней)')],
                      ),
                      Expanded(
                        child: TabBarView(
                          children: [
                            _buildList(activeAppts, false),
                            _buildList(archivedAppts, true),
                          ],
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
      floatingActionButton: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: const LinearGradient(colors: [Color(0xFF6B4CFF), Color(0xFF9B4CFF)]),
          boxShadow: [BoxShadow(color: const Color(0xFF6B4CFF).withOpacity(0.5), blurRadius: 15, offset: const Offset(0, 5))],
        ),
        child: FloatingActionButton.extended(
          onPressed: () => _showAddDialog(context),
          backgroundColor: Colors.transparent,
          elevation: 0,
          icon: const Icon(Icons.add, color: Colors.white),
          label: const Text('Новая запись', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        ),
      ),
    );
  }

  Widget _buildList(List<Appointment> list, bool isArchiveTab) {
    if (list.isEmpty) {
      return Center(child: Text(isArchiveTab ? 'Архив пуст' : 'Пока нет записей', style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 18)));
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      itemCount: list.length,
      itemBuilder: (context, index) {
        final item = list[index];
        return Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.08),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white.withOpacity(0.1)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.person, color: Color(0xFF6B4CFF), size: 18),
                      const SizedBox(width: 8),
                      Text(item.name, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                    ],
                  ),
                  Row(
                    children: [
                      if (!isArchiveTab) ...[
                        IconButton(
                          icon: const Icon(Icons.alarm, color: Colors.orangeAccent),
                          tooltip: 'Установить будильник',
                          onPressed: () {
                            // Здесь в будущем можно вызывать будильник телефона
                            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Функция будильника добавится в следующем обновлении!')));
                          },
                        ),
                        IconButton(
                          icon: const Icon(Icons.check_circle_outline, color: Color(0xFF00E676)),
                          tooltip: 'Завершить (в архив)',
                          onPressed: () => _markAsDone(item),
                        ),
                      ],
                      IconButton(
                        icon: const Icon(Icons.delete_outline, color: Color(0xFFFF4C7D)),
                        onPressed: () {
                          setState(() {
                            appointments.remove(item);
                            _saveData();
                          });
                        },
                      ),
                    ],
                  )
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(Icons.phone, color: Colors.white54, size: 16),
                  const SizedBox(width: 6),
                  Text(item.phone, style: const TextStyle(color: Colors.white70, fontSize: 14)),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(Icons.access_time, color: Color(0xFFB39DDB), size: 16),
                  const SizedBox(width: 6),
                  Text('${item.date} | ${item.time}', style: const TextStyle(color: Color(0xFFB39DDB), fontWeight: FontWeight.bold, fontSize: 14)),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Клиент: ${item.totalClient} грн', style: const TextStyle(color: Colors.white54, fontSize: 13)),
                  Text('Вам (-40%): ${item.totalMaster} грн', style: const TextStyle(color: Color(0xFF00E676), fontWeight: FontWeight.bold, fontSize: 14)),
                ],
              )
            ],
          ),
        );
      },
    );
  }

  void _showAddDialog(BuildContext context) {
    final dateController = TextEditingController(text: '12.05.2024');
    final timeController = TextEditingController(text: '14:00');
    final nameController = TextEditingController();
    final phoneController = TextEditingController();
    final priceController = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E2C),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('Новая запись', style: TextStyle(color: Colors.white)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildField(dateController, 'Дата (ДД.ММ.ГГГГ)'),
              const SizedBox(height: 10),
              _buildField(timeController, 'Время (ЧЧ:ММ)'),
              const SizedBox(height: 10),
              _buildField(nameController, 'Имя клиента'),
              const SizedBox(height: 10),
              _buildField(phoneController, 'Номер телефона', isPhone: true),
              const SizedBox(height: 10),
              _buildField(priceController, 'Общая сумма (грн)', isNumber: true),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена', style: TextStyle(color: Colors.white54))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF6B4CFF), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            onPressed: () {
              int total = int.tryParse(priceController.text) ?? 0;
              int master = (total * 0.6).toInt(); // Вычитаем 40% салона (остается 60%)

              if (nameController.text.isEmpty || total == 0) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Заполните имя и сумму')));
                return;
              }

              Appointment newAppt = Appointment(
                id: DateTime.now().millisecondsSinceEpoch.toString(),
                date: dateController.text,
                time: timeController.text,
                name: nameController.text,
                phone: phoneController.text,
                totalClient: total,
                totalMaster: master,
              );

              setState(() {
                appointments.add(newAppt);
                _saveData();
                _scheduleNotification(newAppt); // Ставим уведомление
              });
              Navigator.pop(context);
            },
            child: const Text('Сохранить', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Widget _buildField(TextEditingController controller, String label, {bool isNumber = false, bool isPhone = false}) {
    return TextField(
      controller: controller,
      keyboardType: isNumber ? TextInputType.number : (isPhone ? TextInputType.phone : TextInputType.text),
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white54),
        filled: true,
        fillColor: Colors.white.withOpacity(0.05),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFF6B4CFF))),
      ),
    );
  }
}
