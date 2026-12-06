import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ManicureNotebookApp());
}

class ManicureNotebookApp extends StatelessWidget {
  const ManicureNotebookApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Маникюр — Заметки',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0A0A0A),
        colorScheme: const ColorScheme.dark(
          primary: Colors.white,
          onPrimary: Colors.black,
          surface: Color(0xFF111111),
          onSurface: Colors.white,
        ),
        fontFamily: 'sans-serif',
      ),
      home: const ScheduleScreen(),
    );
  }
}

class ManicureNote {
  final String id;
  final String clientName;
  final String phone;
  final DateTime dateTime;
  final String service;
  final String notes;
  final bool isDone;

  ManicureNote({
    required this.id,
    required this.clientName,
    required this.phone,
    required this.dateTime,
    required this.service,
    required this.notes,
    this.isDone = false,
  });

  ManicureNote copyWith({
    String? id,
    String? clientName,
    String? phone,
    DateTime? dateTime,
    String? service,
    String? notes,
    bool? isDone,
  }) {
    return ManicureNote(
      id: id ?? this.id,
      clientName: clientName ?? this.clientName,
      phone: phone ?? this.phone,
      dateTime: dateTime ?? this.dateTime,
      service: service ?? this.service,
      notes: notes ?? this.notes,
      isDone: isDone ?? this.isDone,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'clientName': clientName,
        'phone': phone,
        'dateTime': dateTime.toIso8601String(),
        'service': service,
        'notes': notes,
        'isDone': isDone,
      };

  factory ManicureNote.fromJson(Map<String, dynamic> json) => ManicureNote(
        id: json['id'] as String,
        clientName: json['clientName'] as String,
        phone: json['phone'] as String? ?? '',
        dateTime: DateTime.parse(json['dateTime'] as String),
        service: json['service'] as String? ?? 'Маникюр',
        notes: json['notes'] as String? ?? '',
        isDone: json['isDone'] as bool? ?? false,
      );
}

class NoteStorage {
  static const _storageKey = 'manicure_notes_v1';

  static Future<List<ManicureNote>> loadNotes() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) {
      final now = DateTime.now();
      return [
        ManicureNote(
          id: 'demo-1',
          clientName: 'Анна',
          phone: '+380',
          dateTime: DateTime(now.year, now.month, now.day, 10, 0),
          service: 'Наращивание, френч',
          notes: 'Квадрат, молочная база, тонкий белый френч.',
        ),
        ManicureNote(
          id: 'demo-2',
          clientName: 'Ольга',
          phone: '+380',
          dateTime: DateTime(now.year, now.month, now.day, 13, 0),
          service: 'Снятие, гель-лак',
          notes: 'Миндаль, бордовый глянец, укрепление гелем.',
        ),
        ManicureNote(
          id: 'demo-3',
          clientName: 'Мария',
          phone: '+380',
          dateTime: DateTime(now.year, now.month, now.day, 16, 30),
          service: 'Маникюр, укрепление',
          notes: 'Овал, нюд + втирка, аккуратно с боковыми валиками.',
        ),
      ];
    }

    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded
        .map((e) => ManicureNote.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  static Future<void> saveNotes(List<ManicureNote> notes) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(notes.map((e) => e.toJson()).toList());
    await prefs.setString(_storageKey, encoded);
  }
}

class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key});

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  List<ManicureNote> _notes = [];
  DateTime _selectedDate = DateTime.now();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _initData();
  }

  Future<void> _initData() async {
    final loaded = await NoteStorage.loadNotes();
    if (!mounted) return;
    setState(() {
      _notes = loaded;
      _loading = false;
    });
  }

  List<ManicureNote> get _notesForSelectedDay {
    final list = _notes.where((n) {
      return n.dateTime.year == _selectedDate.year &&
          n.dateTime.month == _selectedDate.month &&
          n.dateTime.day == _selectedDate.day;
    }).toList();
    list.sort((a, b) => a.dateTime.compareTo(b.dateTime));
    return list;
  }

  Future<void> _toggleDone(ManicureNote item) async {
    final updated = _notes
        .map((n) => n.id == item.id ? n.copyWith(isDone: !n.isDone) : n)
        .toList();
    setState(() => _notes = updated);
    await NoteStorage.saveNotes(updated);
  }

  Future<void> _deleteNote(ManicureNote item) async {
    final updated = _notes.where((n) => n.id != item.id).toList();
    setState(() => _notes = updated);
    await NoteStorage.saveNotes(updated);
  }

  Future<void> _openCreateNote({ManicureNote? editing}) async {
    final result = await Navigator.of(context).push<ManicureNote>(
      MaterialPageRoute(
        builder: (_) => NewNoteScreen(
          initialDate: _selectedDate,
          existingNote: editing,
        ),
      ),
    );

    if (result == null) return;

    final List<ManicureNote> updated;
    if (editing != null) {
      updated = _notes.map((n) => n.id == result.id ? result : n).toList();
    } else {
      updated = [..._notes, result];
    }

    setState(() {
      _notes = updated;
      _selectedDate = DateTime(
        result.dateTime.year,
        result.dateTime.month,
        result.dateTime.day,
      );
    });
    await NoteStorage.saveNotes(updated);
  }

  List<DateTime> _buildWeekDays(DateTime anchor) {
    final weekdayIndex = anchor.weekday; // 1 = Mon .. 7 = Sun
    final monday = anchor.subtract(Duration(days: weekdayIndex - 1));
    return List.generate(7, (i) => monday.add(Duration(days: i)));
  }

  @override
  Widget build(BuildContext context) {
    final weekDays = _buildWeekDays(_selectedDate);
    final dayNotes = _notesForSelectedDay;
    const weekLabels = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      body: SafeArea(
        child: Stack(
          children: [
            // Декоративные скетч-элементы по углам
            Positioned(
              top: 12,
              left: 12,
              child: CustomPaint(
                size: const Size(68, 56),
                painter: _BranchHeartSketchPainter(flipX: false),
              ),
            ),
            Positioned(
              top: 12,
              right: 12,
              child: CustomPaint(
                size: const Size(68, 56),
                painter: _BranchHeartSketchPainter(flipX: true),
              ),
            ),
            Positioned(
              bottom: 18,
              left: 16,
              child: CustomPaint(
                size: const Size(74, 62),
                painter: _BottomTwigSketchPainter(flipX: false),
              ),
            ),
            Positioned(
              bottom: 18,
              right: 16,
              child: CustomPaint(
                size: const Size(74, 62),
                painter: _BottomTwigSketchPainter(flipX: true),
              ),
            ),

            // Основной контент
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      CustomPaint(
                        size: const Size(24, 34),
                        painter: _NailSketchPainter(),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'МАНИКЮР',
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.5,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 8),
                      CustomPaint(
                        size: const Size(24, 34),
                        painter: _NailSketchPainter(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'ЗАМЕТКИ И РАСПИСАНИЕ',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.8,
                      color: Colors.white70,
                    ),
                  ),
                  const SizedBox(height: 18),

                  // Неделя и выбор даты
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: List.generate(7, (idx) {
                      final day = weekDays[idx];
                      final isSelected = day.year == _selectedDate.year &&
                          day.month == _selectedDate.month &&
                          day.day == _selectedDate.day;
                      final hasNotes = _notes.any((n) =>
                          n.dateTime.year == day.year &&
                          n.dateTime.month == day.month &&
                          n.dateTime.day == day.day);

                      return GestureDetector(
                        onTap: () => setState(() => _selectedDate = day),
                        child: Column(
                          children: [
                            Text(
                              weekLabels[idx],
                              style: const TextStyle(
                                fontSize: 13,
                                color: Colors.white70,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Container(
                              width: 34,
                              height: 34,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: isSelected
                                      ? Colors.white
                                      : Colors.white24,
                                  width: isSelected ? 1.8 : 1.0,
                                ),
                              ),
                              child: Text(
                                '${day.day}',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: isSelected
                                      ? FontWeight.w700
                                      : FontWeight.w400,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              width: 5,
                              height: 5,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: hasNotes
                                    ? Colors.white
                                    : Colors.transparent,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ),

                  const SizedBox(height: 18),
                  Text(
                    'ЗАПИСИ НА ${DateFormat('d MMMM').format(_selectedDate).toUpperCase()}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Список записей
                  Expanded(
                    child: _loading
                        ? const Center(
                            child: CircularProgressIndicator(
                              color: Colors.white,
                            ),
                          )
                        : dayNotes.isEmpty
                            ? Center(
                                child: Container(
                                  padding: const EdgeInsets.all(20),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF101010),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: Colors.white38),
                                  ),
                                  child: const Text(
                                    'На этот день записей пока нет.\nНажми "+" внизу, чтобы добавить.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Colors.white70,
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                              )
                            : ListView.separated(
                                padding: const EdgeInsets.only(bottom: 76),
                                itemCount: dayNotes.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 10),
                                itemBuilder: (context, index) {
                                  final item = dayNotes[index];
                                  final timeStr =
                                      DateFormat('HH:mm').format(item.dateTime);

                                  return GestureDetector(
                                    onTap: () => _openCreateNote(editing: item),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 12,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF0E0E0E),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: item.isDone
                                              ? Colors.white30
                                              : Colors.white70,
                                        ),
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  '$timeStr - ${item.clientName}',
                                                  style: TextStyle(
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.w700,
                                                    color: item.isDone
                                                        ? Colors.white54
                                                        : Colors.white,
                                                    decoration: item.isDone
                                                        ? TextDecoration
                                                            .lineThrough
                                                        : null,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  '(${item.service})',
                                                  style: const TextStyle(
                                                    fontSize: 13,
                                                    color: Colors.white70,
                                                  ),
                                                ),
                                                if (item.notes.trim().isNotEmpty) ...[
                                                  const SizedBox(height: 6),
                                                  Text(
                                                    item.notes.trim(),
                                                    style: const TextStyle(
                                                      fontSize: 12,
                                                      color: Colors.white60,
                                                      height: 1.35,
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Column(
                                            children: [
                                              InkWell(
                                                onTap: () => _toggleDone(item),
                                                child: Icon(
                                                  item.isDone
                                                      ? Icons.check_circle
                                                      : Icons
                                                          .radio_button_unchecked,
                                                  size: 20,
                                                  color: Colors.white70,
                                                ),
                                              ),
                                              const SizedBox(height: 8),
                                              InkWell(
                                                onTap: () => _deleteNote(item),
                                                child: const Icon(
                                                  Icons.delete_outline,
                                                  size: 19,
                                                  color: Colors.white38,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                  ),
                ],
              ),
            ),

            // Кнопка "+" по центру внизу
            Positioned(
              bottom: 14,
              left: 0,
              right: 0,
              child: Center(
                child: GestureDetector(
                  onTap: () => _openCreateNote(),
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: const Color(0xFF0A0A0A),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.6),
                    ),
                    child: const Icon(
                      Icons.add,
                      color: Colors.white,
                      size: 28,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class NewNoteScreen extends StatefulWidget {
  final DateTime initialDate;
  final ManicureNote? existingNote;

  const NewNoteScreen({
    super.key,
    required this.initialDate,
    this.existingNote,
  });

  @override
  State<NewNoteScreen> createState() => _NewNoteScreenState();
}

class _NewNoteScreenState extends State<NewNoteScreen> {
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _serviceController;
  late final TextEditingController _notesController;
  late DateTime _selectedDateTime;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingNote;
    _nameController = TextEditingController(text: existing?.clientName ?? '');
    _phoneController = TextEditingController(text: existing?.phone ?? '');
    _serviceController = TextEditingController(
      text: existing?.service ?? 'Маникюр, гель-лак',
    );
    _notesController = TextEditingController(text: existing?.notes ?? '');
    _selectedDateTime = existing?.dateTime ??
        DateTime(
          widget.initialDate.year,
          widget.initialDate.month,
          widget.initialDate.day,
          15,
          0,
        );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _serviceController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _pickDateAndTime() async {
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: _selectedDateTime,
      firstDate: DateTime(2023),
      lastDate: DateTime(2035),
      builder: (context, child) {
        return Theme(
          data: ThemeData.dark().copyWith(
            colorScheme: const ColorScheme.dark(
              primary: Colors.white,
              onPrimary: Colors.black,
              surface: Color(0xFF141414),
              onSurface: Colors.white,
            ),
          ),
          child: child!,
        );
      },
    );

    if (pickedDate == null || !mounted) return;

    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_selectedDateTime),
      builder: (context, child) {
        return Theme(
          data: ThemeData.dark().copyWith(
            colorScheme: const ColorScheme.dark(
              primary: Colors.white,
              onPrimary: Colors.black,
              surface: Color(0xFF141414),
              onSurface: Colors.white,
            ),
          ),
          child: child!,
        );
      },
    );

    if (pickedTime == null) return;

    setState(() {
      _selectedDateTime = DateTime(
        pickedDate.year,
        pickedDate.month,
        pickedDate.day,
        pickedTime.hour,
        pickedTime.minute,
      );
    });
  }

  void _save() {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Введи имя клиента')),
      );
      return;
    }

    final note = ManicureNote(
      id: widget.existingNote?.id ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      clientName: name,
      phone: _phoneController.text.trim(),
      dateTime: _selectedDateTime,
      service: _serviceController.text.trim().isEmpty
          ? 'Маникюр'
          : _serviceController.text.trim(),
      notes: _notesController.text.trim(),
      isDone: widget.existingNote?.isDone ?? false,
    );

    Navigator.of(context).pop(note);
  }

  InputDecoration _sketchDecoration({String? hint}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
      filled: true,
      fillColor: const Color(0xFF0E0E0E),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.white70, width: 1.1),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.white, width: 1.8),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final formattedDateTime =
        DateFormat('d MMMM, HH:mm').format(_selectedDateTime);

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      body: SafeArea(
        child: Stack(
          children: [
            Positioned(
              top: 12,
              right: 12,
              child: CustomPaint(
                size: const Size(26, 48),
                painter: _NailPolishSketchPainter(),
              ),
            ),
            Positioned(
              top: 145,
              left: 10,
              child: CustomPaint(
                size: const Size(22, 130),
                painter: _SideLeavesSketchPainter(),
              ),
            ),
            Positioned(
              bottom: 72,
              right: 12,
              child: CustomPaint(
                size: const Size(38, 52),
                painter: _NailSketchPainter(),
              ),
            ),
            SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                      ),
                      Expanded(
                        child: Text(
                          widget.existingNote == null
                              ? 'НОВАЯ ЗАМЕТКА'
                              : 'РЕДАКТИРОВАТЬ',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.4,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 48),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Имя клиента',
                    style: TextStyle(fontSize: 14, color: Colors.white),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _nameController,
                    style: const TextStyle(color: Colors.white),
                    decoration: _sketchDecoration(hint: 'Например, Екатерина'),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Телефон',
                    style: TextStyle(fontSize: 14, color: Colors.white),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _phoneController,
                    keyboardType: TextInputType.phone,
                    style: const TextStyle(color: Colors.white),
                    decoration: _sketchDecoration(hint: '+380 ...'),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Дата и время',
                    style: TextStyle(fontSize: 14, color: Colors.white),
                  ),
                  const SizedBox(height: 6),
                  InkWell(
                    onTap: _pickDateAndTime,
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 13,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0E0E0E),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white70, width: 1.1),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            formattedDateTime,
                            style: const TextStyle(
                              fontSize: 14,
                              color: Colors.white,
                            ),
                          ),
                          const Icon(
                            Icons.keyboard_arrow_down,
                            color: Colors.white70,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Услуга',
                    style: TextStyle(fontSize: 14, color: Colors.white),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _serviceController,
                    style: const TextStyle(color: Colors.white),
                    decoration:
                        _sketchDecoration(hint: 'Маникюр, укрепление, дизайн'),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Заметки / Дизайн',
                    style: TextStyle(fontSize: 14, color: Colors.white),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _notesController,
                    maxLines: 4,
                    style: const TextStyle(color: Colors.white),
                    decoration: _sketchDecoration(
                      hint: 'Форма миндаль, матовый топ, блёстки, номер базы...',
                    ),
                  ),
                  const SizedBox(height: 22),
                  Center(
                    child: SizedBox(
                      width: 220,
                      height: 46,
                      child: OutlinedButton(
                        onPressed: _save,
                        style: OutlinedButton.styleFrom(
                          backgroundColor: const Color(0xFF0E0E0E),
                          side: const BorderSide(
                            color: Colors.white,
                            width: 1.4,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(24),
                          ),
                        ),
                        child: const Text(
                          'СОХРАНИТЬ',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.4,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BranchHeartSketchPainter extends CustomPainter {
  final bool flipX;
  _BranchHeartSketchPainter({required this.flipX});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    if (flipX) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }

    final paint = Paint()
      ..color = Colors.white70
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;

    // Сердечко
    final heart = Path()
      ..moveTo(14, 18)
      ..cubicTo(8, 10, 18, 4, 22, 10)
      ..cubicTo(26, 4, 36, 10, 30, 18)
      ..lineTo(22, 26)
      ..close();
    canvas.drawPath(heart, paint);

    // Веточка с листиками
    final stem = Path()
      ..moveTo(28, 48)
      ..quadraticBezierTo(38, 32, 58, 22);
    canvas.drawPath(stem, paint);

    for (final t in [0.25, 0.5, 0.75]) {
      final x = 28 + (58 - 28) * t;
      final y = 48 + (22 - 48) * t;
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, y - 5), width: 10, height: 5),
        paint,
      );
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x + 4, y + 4), width: 10, height: 5),
        paint,
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _BottomTwigSketchPainter extends CustomPainter {
  final bool flipX;
  _BottomTwigSketchPainter({required this.flipX});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    if (flipX) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }

    final paint = Paint()
      ..color = Colors.white70
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;

    final path = Path()
      ..moveTo(8, 54)
      ..quadraticBezierTo(20, 30, 44, 14);
    canvas.drawPath(path, paint);

    for (int i = 1; i <= 4; i++) {
      final dx = 8.0 + i * 7.5;
      final dy = 54.0 - i * 8.5;
      canvas.drawOval(
        Rect.fromCenter(center: Offset(dx - 5, dy - 2), width: 11, height: 5),
        paint,
      );
      canvas.drawOval(
        Rect.fromCenter(center: Offset(dx + 5, dy + 2), width: 11, height: 5),
        paint,
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _NailSketchPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white70
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;

    final rrect = RRect.fromRectAndCorners(
      Rect.fromLTWH(2, 2, size.width - 4, size.height - 4),
      topLeft: Radius.circular(size.width / 2),
      topRight: Radius.circular(size.width / 2),
      bottomLeft: const Radius.circular(6),
      bottomRight: const Radius.circular(6),
    );
    canvas.drawRRect(rrect, paint);

    // Лунка / блик
    canvas.drawArc(
      Rect.fromLTWH(6, size.height - 13, size.width - 12, 10),
      math.pi,
      math.pi,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _NailPolishSketchPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white70
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;

    // Колпачок
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(size.width * 0.3, 2, size.width * 0.4, 14),
        const Radius.circular(3),
      ),
      paint,
    );
    // Флакон
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(3, 16, size.width - 6, size.height - 18),
        const Radius.circular(6),
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _SideLeavesSketchPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white54
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    canvas.drawLine(
      Offset(size.width * 0.5, 4),
      Offset(size.width * 0.5, size.height - 4),
      paint,
    );

    for (double y = 18; y <= size.height - 18; y += 22) {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(size.width * 0.75, y), width: 11, height: 5),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
