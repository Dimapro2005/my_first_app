import 'package:flutter/material.dart';

void main() {
  runApp(const ManicureApp());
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
        scaffoldBackgroundColor: Colors.transparent, // Фон зададим вручную
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF6B4CFF), // Красивый фиолетово-синий
          secondary: Color(0xFFFF4C7D), // Розовый акцент
        ),
        fontFamily: 'Roboto',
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
  List<Map<String, dynamic>> appointments = [];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Красивый градиентный фон
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF0F0C29), // Глубокий космос
              Color(0xFF302B63), // Темно-фиолетовый
              Color(0xFF24243E), // Темно-синий
            ],
          ),
        ),
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Красивый заголовок
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Мои записи',
                      style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                        letterSpacing: 0.5,
                      ),
                    ),
                    // Иконка настроек (пока не активна)
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.settings, color: Colors.white70),
                    )
                  ],
                ),
              ),
              
              // Список записей
              Expanded(
                child: appointments.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.calendar_today, size: 80, color: Colors.white.withOpacity(0.1)),
                            const SizedBox(height: 16),
                            Text(
                              'Пока нет записей',
                              style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 18),
                            ),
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
                              // Эффект стекла
                              color: Colors.white.withOpacity(0.08),
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(color: Colors.white.withOpacity(0.1)),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.2),
                                  blurRadius: 10,
                                  offset: const Offset(0, 5),
                                )
                              ],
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
                                          Text(
                                            '${item['date']} | ${item['time']}',
                                            style: const TextStyle(
                                              color: Color(0xFFB39DDB),
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        item['service'],
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 18,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Row(
                                        children: [
                                          Text(
                                            'Клиент: ${item['total']} грн',
                                            style: const TextStyle(color: Colors.white54, fontSize: 13),
                                          ),
                                          const SizedBox(width: 12),
                                          const Icon(Icons.arrow_forward, size: 12, color: Colors.white38),
                                          const SizedBox(width: 12),
                                          Text(
                                            'Вам: ${item['master']} грн',
                                            style: const TextStyle(
                                              color: Color(0xFF00E676), // Ярко-зеленый для прибыли
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline, color: Color(0xFFFF4C7D)),
                                  onPressed: () {
                                    setState(() {
                                      appointments.removeAt(index);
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
      
      // Красивая плавающая кнопка с градиентом
      floatingActionButton: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: const LinearGradient(
            colors: [Color(0xFF6B4CFF), Color(0xFF9B4CFF)],
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF6B4CFF).withOpacity(0.5),
              blurRadius: 15,
              offset: const Offset(0, 5),
            )
          ],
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

  // Модальное окно (сделал его тоже стильным)
  void _showAddDialog(BuildContext context) {
    final dateController = TextEditingController(text: '12.05.2024');
    final timeController = TextEditingController(text: '14:00');
    final serviceController = TextEditingController(text: 'Маникюр + Гель-лак');
    final priceController = TextEditingController(text: '1000');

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
              _buildTextField(dateController, 'Дата (ДД.ММ.ГГГГ)'),
              const SizedBox(height: 12),
              _buildTextField(timeController, 'Время (ЧЧ:ММ)'),
              const SizedBox(height: 12),
              _buildTextField(serviceController, 'Услуга'),
              const SizedBox(height: 12),
              _buildTextField(priceController, 'Сумма (грн)', isNumber: true),
            ],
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
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            ),
            onPressed: () {
              setState(() {
                int total = int.tryParse(priceController.text) ?? 0;
                int master = (total * 0.7).toInt(); 
                appointments.add({
                  'date': dateController.text,
                  'time': timeController.text,
                  'service': serviceController.text,
                  'total': total,
                  'master': master,
                });
              });
              Navigator.pop(context);
            },
            child: const Text('Сохранить', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Widget _buildTextField(TextEditingController controller, String label, {bool isNumber = false}) {
    return TextField(
      controller: controller,
      keyboardType: isNumber ? TextInputType.number : TextInputType.text,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white54),
        filled: true,
        fillColor: Colors.white.withOpacity(0.05),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF6B4CFF)),
        ),
      ),
    );
  }
}
