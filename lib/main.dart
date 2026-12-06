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
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF000000), // Глубокий черный
        fontFamily: 'Roboto',
        colorScheme: const ColorScheme.dark(
          primary: Colors.blueAccent,
          secondary: Colors.blueAccent,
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
  // Временный список для теста (потом заменим на реальную базу)
  List<Map<String, dynamic>> appointments = [];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Мои записи', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: appointments.isEmpty
          ? const Center(
              child: Text(
                'Пока нет записей',
                style: TextStyle(color: Colors.grey, fontSize: 16),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: appointments.length,
              itemBuilder: (context, index) {
                final item = appointments[index];
                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1A1A1A),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${item['date']} | ${item['time']}',
                            style: const TextStyle(color: Colors.blueAccent, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 4),
                          Text(item['service'], style: const TextStyle(color: Colors.white)),
                          const SizedBox(height: 4),
                          Text(
                            'Клиент: ${item['total']} грн | Вам: ${item['master']} грн',
                            style: const TextStyle(color: Colors.grey, fontSize: 12),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete, color: Colors.redAccent),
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
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddDialog(context),
        backgroundColor: Colors.blueAccent,
        icon: const Icon(Icons.add),
        label: const Text('Новая запись'),
      ),
    );
  }

  void _showAddDialog(BuildContext context) {
    final dateController = TextEditingController(text: '12.05.2024');
    final timeController = TextEditingController(text: '14:00');
    final serviceController = TextEditingController(text: 'Маникюр + Гель-лак');
    final priceController = TextEditingController(text: '1000');

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A1A),
        title: const Text('Новая запись'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: dateController, decoration: const InputDecoration(labelText: 'Дата')),
            TextField(controller: timeController, decoration: const InputDecoration(labelText: 'Время')),
            TextField(controller: serviceController, decoration: const InputDecoration(labelText: 'Услуга')),
            TextField(controller: priceController, decoration: const InputDecoration(labelText: 'Сумма'), keyboardType: TextInputType.number),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            onPressed: () {
              setState(() {
                int total = int.tryParse(priceController.text) ?? 0;
                int master = (total * 0.7).toInt(); // 30% магазину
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
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
  }
}
