import 'package:flutter/material.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const ManicureApp());
}

// --- МОДЕЛИ ДАННЫХ ---
class Service {
  String name;
  int price;
  bool selected;
  Service({required this.name, required this.price, this.selected = false});

  Map<String, dynamic> toJson() => {'name': name, 'price': price};
  factory Service.fromJson(Map<String, dynamic> json) => Service(name: json['name'], price: json['price']);
}

class Appointment {
  String date;
  String time;
  String servicesString;
  int totalClient;
  int totalMaster;
  Appointment({required this.date, required this.time, required this.servicesString, required this.totalClient, required this.totalMaster});

  Map<String, dynamic> toJson() => {
    'date': date, 'time': time, 'servicesString': servicesString, 'totalClient': totalClient, 'totalMaster': totalMaster
  };
  factory Appointment.fromJson(Map<String, dynamic> json) => Appointment(
    date: json['date'], time: json['time'], servicesString: json['servicesString'], 
    totalClient: json['totalClient'], totalMaster: json['totalMaster']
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
  List<Service> services = [
    Service(name: 'Маникюр базовый', price: 500),
    Service(name: 'Покрытие гель-лак', price: 400),
    Service(name: 'Дизайн', price: 200),
  ];
  int shopPercent = 30;
  bool isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final prefs = await SharedPreferences.getInstance();
    
    // Загружаем записи
    String? apptsJson = prefs.getString('appointments');
    if (apptsJson != null) {
      List<dynamic> decoded = jsonDecode(apptsJson);
      appointments = decoded.map((e) => Appointment.fromJson(e)).toList();
    }

    // Загружаем услуги
    String? servicesJson = prefs.getString('services');
    if (servicesJson != null) {
      List<dynamic> decoded = jsonDecode(servicesJson);
      services = decoded.map((e) => Service.fromJson(e)).toList();
    }

    // Загружаем процент
    shopPercent = prefs.getInt('shopPercent') ?? 30;

    setState(() {
      isLoading = false;
    });
  }

  Future<void> _saveData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('appointments', jsonEncode(appointments.map((e) => e.toJson()).toList()));
    await prefs.setString('services', jsonEncode(services.map((e) => e.toJson()).toList()));
    await prefs.setInt('shopPercent', shopPercent);
  }

  void _openSettings() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => SettingsScreen(
        services: services, 
        shopPercent: shopPercent,
        onSave: (newServices, newPercent) {
          setState(() {
            services = newServices;
            shopPercent = newPercent;
          });
          _saveData();
        }
      )),
    );
  }

  @override
  Widget build(BuildContext context) {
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
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Мои записи', style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: Colors.white)),
                    GestureDetector(
                      onTap: _openSettings,
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: Colors.white.withOpacity(0.1), borderRadius: BorderRadius.circular(12)),
                        child: const Icon(Icons.settings, color: Colors.white70),
                      ),
                    )
                  ],
                ),
              ),
              
              Expanded(
                child: appointments.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.calendar_today, size: 80, color: Colors.white.withOpacity(0.1)),
                            const SizedBox(height: 16),
                            Text('Пока нет записей', style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 18)),
                          ],
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                        itemCount: appointments.length,
                        itemBuilder: (context, index) {
                          final item = appointments[index];
                          return Container(
                            margin: const EdgeInsets.only(bottom: 16),
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.08),
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(color: Colors.white.withOpacity(0.1)),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          const Icon(Icons.access_time, color: Color(0xFF6B4CFF), size: 16),
                                          const SizedBox(width: 8),
                                          Text('${item.date} | ${item.time}', style: const TextStyle(color: Color(0xFFB39DDB), fontWeight: FontWeight.bold, fontSize: 14)),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      Text(item.servicesString, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
                                      const SizedBox(height: 8),
                                      Text(
                                        'Клиент: ${item.totalClient} грн | Вам: ${item.totalMaster} грн',
                                        style: const TextStyle(color: Color(0xFF00E676), fontWeight: FontWeight.bold, fontSize: 13),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline, color: Color(0xFFFF4C7D)),
                                  onPressed: () {
                                    setState(() {
                                      appointments.removeAt(index);
                                      _saveData();
                                    });
                                  },
                                )
                              ],
                            ),
                          );
                        },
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

  void _showAddDialog(BuildContext context) {
    final dateController = TextEditingController(text: '12.05.2024');
    final timeController = TextEditingController(text: '14:00');

    // Копируем услуги, чтобы не менять их в основном списке, пока не нажали "Сохранить"
    List<Service> tempServices = services.map((s) => Service(name: s.name, price: s.price, selected: false)).toList();

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            backgroundColor: const Color(0xFF1E1E2C),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            title: const Text('Новая запись', style: TextStyle(color: Colors.white)),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildTextField(dateController, 'Дата (ДД.ММ.ГГГГ)'),
                    const SizedBox(height: 12),
                    _buildTextField(timeController, 'Время (ЧЧ:ММ)'),
                    const SizedBox(height: 20),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text('Выберите услуги:', style: TextStyle(color: Colors.white70, fontSize: 14)),
                    ),
                    const SizedBox(height: 10),
                    ...tempServices.map((service) => CheckboxListTile(
                      title: Text('${service.name} - ${service.price} грн', style: const TextStyle(color: Colors.white, fontSize: 14)),
                      value: service.selected,
                      activeColor: const Color(0xFF6B4CFF),
                      checkColor: Colors.white,
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      onChanged: (val) {
                        setDialogState(() { service.selected = val!; });
                      },
                    )).toList(),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Отмена', style: TextStyle(color: Colors.white54)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF6B4CFF),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () {
                  int totalClient = 0;
                  List<String> selectedNames = [];
                  
                  for (var s in tempServices) {
                    if (s.selected) {
                      totalClient += s.price;
                      selectedNames.add(s.name);
                    }
                  }

                  if (selectedNames.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Выберите хотя бы одну услугу')));
                    return;
                  }

                  int shopCut = (totalClient * (shopPercent / 100)).toInt();
                  int totalMaster = totalClient - shopCut;

                  setState(() {
                    appointments.add(Appointment(
                      date: dateController.text,
                      time: timeController.text,
                      servicesString: selectedNames.join(', '),
                      totalClient: totalClient,
                      totalMaster: totalMaster,
                    ));
                    _saveData();
                  });
                  Navigator.pop(context);
                },
                child: const Text('Сохранить', style: TextStyle(color: Colors.white)),
              ),
            ],
          );
        }
      ),
    );
  }

  Widget _buildTextField(TextEditingController controller, String label) {
    return TextField(
      controller: controller,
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

// --- ЭКРАН НАСТРОЕК ---
class SettingsScreen extends StatefulWidget {
  final List<Service> services;
  final int shopPercent;
  final Function(List<Service>, int) onSave;

  const SettingsScreen({super.key, required this.services, required this.shopPercent, required this.onSave});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late List<Service> tempServices;
  late TextEditingController percentController;

  @override
  void initState() {
    super.initState();
    tempServices = widget.services.map((s) => Service(name: s.name, price: s.price)).toList();
    percentController = TextEditingController(text: widget.shopPercent.toString());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Настройки', style: TextStyle(color: Colors.white)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter, end: Alignment.bottomCenter,
            colors: [Color(0xFF0F0C29), Color(0xFF24243E)],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(20),
                child: TextField(
                  controller: percentController,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white, fontSize: 18),
                  decoration: InputDecoration(
                    labelText: 'Процент магазину (%)',
                    labelStyle: const TextStyle(color: Colors.white54),
                    filled: true,
                    fillColor: Colors.white.withOpacity(0.05),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: Align(alignment: Alignment.centerLeft, child: Text('Мои услуги:', style: TextStyle(color: Colors.white70, fontSize: 16))),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.all(20),
                  itemCount: tempServices.length,
                  itemBuilder: (context, index) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextField(
                              controller: TextEditingController(text: tempServices[index].name),
                              style: const TextStyle(color: Colors.white),
                              decoration: InputDecoration(
                                hintText: 'Название',
                                hintStyle: const TextStyle(color: Colors.white38),
                                filled: true,
                                fillColor: Colors.white.withOpacity(0.05),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                              ),
                              onChanged: (val) => tempServices[index].name = val,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: TextEditingController(text: tempServices[index].price.toString()),
                              keyboardType: TextInputType.number,
                              style: const TextStyle(color: Colors.white),
                              decoration: InputDecoration(
                                hintText: 'Цена',
                                hintStyle: const TextStyle(color: Colors.white38),
                                filled: true,
                                fillColor: Colors.white.withOpacity(0.05),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                              ),
                              onChanged: (val) => tempServices[index].price = int.tryParse(val) ?? 0,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline, color: Color(0xFFFF4C7D)),
                            onPressed: () {
                              setState(() {
                                tempServices.removeAt(index);
                              });
                            },
                          )
                        ],
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white.withOpacity(0.1),
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(borderRadius: BorderRa
