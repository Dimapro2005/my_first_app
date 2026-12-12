import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:url_launcher/url_launcher.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.init();
  runApp(const ManicureNotebookApp());
}

// ===================== CONSTANTS =====================

const String kGeminiApiKey = 'AQ.Ab8RN6LJnSwcrCTdbMPSKbgnWMw4FK3gOTeUmUHQHxES30BJVA';

// ===================== ENUMS =====================

enum AlarmMode {
  before20Min('За 20 мин'),
  before30Min('За 30 мин'),
  before1Hour('За 1 час'),
  atStartTime('В момент записи'),
  customTime('Своё время');
  final String label;
  const AlarmMode(this.label);
  static AlarmMode fromName(String? raw) => AlarmMode.values.firstWhere(
        (e) => e.name == raw, orElse: () => AlarmMode.before20Min);
}

enum ArchiveStatus {
  completed('Выполнено'),
  deletedManual('Удалено в архив'),
  noShow('Клиент не пришёл');
  final String label;
  const ArchiveStatus(this.label);
  static ArchiveStatus fromName(String? raw) => ArchiveStatus.values.firstWhere(
        (e) => e.name == raw, orElse: () => ArchiveStatus.completed);
}

enum ReliabilityLevel {
  green('Ходит чётко'),
  yellow('Бывало, отменяла'),
  red('Рискованная — бери предоплату');
  final String label;
  const ReliabilityLevel(this.label);
  Color get color => switch (this) {
        ReliabilityLevel.green => const Color(0xFF34C759),
        ReliabilityLevel.yellow => const Color(0xFFFFCC00),
        ReliabilityLevel.red => const Color(0xFFFF2D55),
      };
}

// ===================== MODELS =====================

class BookingItem {
  final String id;
  final DateTime dateTime;
  final String clientName;
  final String phone;
  final String clientInfo;
  final String treatmentNote;
  final double fullPrice;
  final double masterAmount;
  final bool alarmEnabled;
  final AlarmMode alarmMode;
  final DateTime? customAlarmTime;
  final bool alarmFired;
  final bool isArchived;
  final ArchiveStatus archiveStatus;
  final bool paidToBalance;

  const BookingItem({
    required this.id, required this.dateTime, required this.clientName,
    this.phone = '', this.clientInfo = '', this.treatmentNote = '',
    required this.fullPrice, required this.masterAmount,
    this.alarmEnabled = false, this.alarmMode = AlarmMode.before20Min,
    this.customAlarmTime, this.alarmFired = false, this.isArchived = false,
    this.archiveStatus = ArchiveStatus.completed, this.paidToBalance = false,
  });

  DateTime? get effectiveAlarmTime {
    if (!alarmEnabled) return null;
    switch (alarmMode) {
      case AlarmMode.before20Min: return dateTime.subtract(const Duration(minutes: 20));
      case AlarmMode.before30Min: return dateTime.subtract(const Duration(minutes: 30));
      case AlarmMode.before1Hour: return dateTime.subtract(const Duration(hours: 1));
      case AlarmMode.atStartTime: return dateTime;
      case AlarmMode.customTime: return customAlarmTime ?? dateTime.subtract(const Duration(minutes: 20));
    }
  }

  BookingItem copyWith({
    String? id, DateTime? dateTime, String? clientName, String? phone,
    String? clientInfo, String? treatmentNote, double? fullPrice,
    double? masterAmount, bool? alarmEnabled, AlarmMode? alarmMode,
    DateTime? customAlarmTime, bool? alarmFired, bool? isArchived,
    ArchiveStatus? archiveStatus, bool? paidToBalance,
  }) {
    return BookingItem(
      id: id ?? this.id, dateTime: dateTime ?? this.dateTime,
      clientName: clientName ?? this.clientName, phone: phone ?? this.phone,
      clientInfo: clientInfo ?? this.clientInfo, treatmentNote: treatmentNote ?? this.treatmentNote,
      fullPrice: fullPrice ?? this.fullPrice, masterAmount: masterAmount ?? this.masterAmount,
      alarmEnabled: alarmEnabled ?? this.alarmEnabled, alarmMode: alarmMode ?? this.alarmMode,
      customAlarmTime: customAlarmTime ?? this.customAlarmTime,
      alarmFired: alarmFired ?? this.alarmFired, isArchived: isArchived ?? this.isArchived,
      archiveStatus: archiveStatus ?? this.archiveStatus, paidToBalance: paidToBalance ?? this.paidToBalance,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id, 'dateTime': dateTime.toIso8601String(), 'clientName': clientName,
    'phone': phone, 'clientInfo': clientInfo, 'treatmentNote': treatmentNote,
    'fullPrice': fullPrice, 'masterAmount': masterAmount, 'alarmEnabled': alarmEnabled,
    'alarmMode': alarmMode.name, 'customAlarmTime': customAlarmTime?.toIso8601String(),
    'alarmFired': alarmFired, 'isArchived': isArchived,
    'archiveStatus': archiveStatus.name, 'paidToBalance': paidToBalance,
  };

  factory BookingItem.fromJson(Map<String, dynamic> json) {
    final full = (json['fullPrice'] as num?)?.toDouble() ?? 0.0;
    final master = (json['masterAmount'] as num?)?.toDouble() ?? (full * 0.6);
    return BookingItem(
      id: (json['id'] as String?) ?? DateTime.now().microsecondsSinceEpoch.toString(),
      dateTime: DateTime.tryParse((json['dateTime'] as String?) ?? '') ?? DateTime.now(),
      clientName: (json['clientName'] as String?) ?? 'Клиент',
      phone: (json['phone'] as String?) ?? '',
      clientInfo: (json['clientInfo'] as String?) ?? '',
      treatmentNote: (json['treatmentNote'] as String?) ?? '',
      fullPrice: full, masterAmount: master,
      alarmEnabled: (json['alarmEnabled'] as bool?) ?? false,
      alarmMode: AlarmMode.fromName(json['alarmMode'] as String?),
      customAlarmTime: json['customAlarmTime'] != null
          ? DateTime.tryParse(json['customAlarmTime'].toString()) : null,
      alarmFired: (json['alarmFired'] as bool?) ?? false,
      isArchived: (json['isArchived'] as bool?) ?? false,
      archiveStatus: ArchiveStatus.fromName(json['archiveStatus'] as String?),
      paidToBalance: (json['paidToBalance'] as bool?) ?? false,
    );
  }
}

class ClientProfile {
  final String phoneKey;
  final String displayName;
  final String phone;
  final String clientInfo;
  final int visitsCount;
  final double totalEarned;
  final DateTime lastVisit;
  final String lastNote;
  final bool isBlocked;
  final ReliabilityLevel reliability;
  final bool hasDossier;
  const ClientProfile({
    required this.phoneKey, required this.displayName, required this.phone,
    this.clientInfo = '', required this.visitsCount, required this.totalEarned,
    required this.lastVisit, required this.lastNote, required this.isBlocked,
    this.reliability = ReliabilityLevel.green, this.hasDossier = false,
  });
}

class ClientDossier {
  final String phoneKey;
  final String name;
  final String phone;
  final String formula;
  final String notes;
  final String preferences;
  final List<String> tags;
  const ClientDossier({
    required this.phoneKey, this.name = '', this.phone = '',
    this.formula = '', this.notes = '', this.preferences = '', this.tags = const [],
  });
  ClientDossier copyWith({String? name, String? phone, String? formula, String? notes, String? preferences, List<String>? tags}) {
    return ClientDossier(phoneKey: phoneKey, name: name ?? this.name, phone: phone ?? this.phone,
      formula: formula ?? this.formula, notes: notes ?? this.notes,
      preferences: preferences ?? this.preferences, tags: tags ?? this.tags);
  }
  Map<String, dynamic> toJson() => {'phoneKey': phoneKey, 'name': name, 'phone': phone, 'formula': formula, 'notes': notes, 'preferences': preferences, 'tags': tags};
  factory ClientDossier.fromJson(Map<String, dynamic> json) => ClientDossier(
    phoneKey: (json['phoneKey'] as String?) ?? '', name: (json['name'] as String?) ?? '',
    phone: (json['phone'] as String?) ?? '', formula: (json['formula'] as String?) ?? '',
    notes: (json['notes'] as String?) ?? '', preferences: (json['preferences'] as String?) ?? '',
    tags: (json['tags'] as List?)?.map((e) => e.toString()).toList() ?? []);
}

class WalletPoint {
  final DateTime time;
  final double balance;
  final String label;
  const WalletPoint({required this.time, required this.balance, this.label = ''});
  Map<String, dynamic> toJson() => {'time': time.toIso8601String(), 'balance': balance, 'label': label};
  factory WalletPoint.fromJson(Map<String, dynamic> json) => WalletPoint(
    time: DateTime.tryParse((json['time'] as String?) ?? '') ?? DateTime.now(),
    balance: (json['balance'] as num?)?.toDouble() ?? 0.0, label: (json['label'] as String?) ?? '');
}

class AppSettings {
  final double salonPercent;
  final bool darkMode;
  const AppSettings({this.salonPercent = 40.0, this.darkMode = false});
  double get masterFactor => ((100.0 - salonPercent).clamp(0.0, 100.0)) / 100.0;
  AppSettings copyWith({double? salonPercent, bool? darkMode}) => AppSettings(salonPercent: salonPercent ?? this.salonPercent, darkMode: darkMode ?? this.darkMode);
  Map<String, dynamic> toJson() => {'salonPercent': salonPercent, 'darkMode': darkMode};
  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
    salonPercent: ((json['salonPercent'] as num?)?.toDouble() ?? 40.0).clamp(0.0, 90.0),
    darkMode: (json['darkMode'] as bool?) ?? false);
}

// ===================== HELPERS =====================

String normalizePhoneKey(String raw) => raw.replaceAll(RegExp(r'[^0-9]'), '');

class PhoneHelper {
  static Future<void> dial(BuildContext context, String phone) async {
    final clean = phone.trim();
    if (clean.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: clean));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating, duration: const Duration(seconds: 2),
        content: Text('Номер $clean скопирован • открываю набор…')));
    }
    try { await launchUrl(Uri.parse('tel:${clean.replaceAll(RegExp(r'[^0-9+]'), '')}')); } catch (_) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(behavior: SnackBarBehavior.floating, content: Text('Телефон не открылся — номер в буфере обмена')));
    }
  }
}

// ===================== GEMINI AI SERVICE =====================

class GeminiService {
  static final GenerativeModel _model = GenerativeModel(
    model: 'gemini-2.0-flash',
    apiKey: kGeminiApiKey,
    generationConfig: GenerationConfig(
      temperature: 0.1,
      maxOutputTokens: 1024,
    ),
  );

  static const String _systemPrompt = '''Ты — помощник мастера маникюра. Тебе дают текст переписки с клиентом (из Instagram, Telegram, WhatsApp или SMS).

Твоя задача — вытащить из текста данные для записи и ответить ТОЛЬКО валидным JSON без markdown-обёртки.

Формат ответа:
{
  "name": "имя клиента или null",
  "phone": "номер телефона или null",
  "date": "дата в формате YYYY-MM-DD или null",
  "time": "время в формате HH:mm или null",
  "procedure": "описание процедуры или null",
  "price": число или null,
  "client_info": "дополнительная информация о клиенте или null"
}

Правила:
- Если поле не найдено в тексте — ставь null
- Дату вычисляй относительно сегодняшнего дня: сегодня = ${DateFormat('yyyy-MM-dd').format(DateTime.now())}
- "завтра" = +1 день, "послезавтра" = +2 дня
- Дни недели вычисляй относительно сегодня
- "вечер" = 18:00, "утро" = 10:00, "днём" = 14:00
- Цену ищи как число от 100 до 99999
- Телефон ищи как последовательность цифр (7+ цифр)
- Имя — первое слово с большой буквы или после "зовут"/"меня зовут"
- НЕ добавляй ничего кроме JSON''';

  static Future<Map<String, dynamic>?> parseBooking(String text) async {
    if (text.trim().isEmpty) return null;
    try {
      final content = [Content.text('$_systemPrompt\n\nТекст переписки:\n$text')];
      final response = await _model.generateContent(content);
      final raw = response.text?.trim() ?? '';
      // Убираем markdown обёртку если есть
      var cleaned = raw;
      if (cleaned.startsWith('```')) {
        cleaned = cleaned.replaceAll(RegExp(r'^```\w*\n?'), '').replaceAll(RegExp(r'\n?```$'), '');
      }
      cleaned = cleaned.trim();
      final parsed = jsonDecode(cleaned) as Map<String, dynamic>;
      return parsed;
    } catch (e) {
      return null;
    }
  }

  static BookingItem? jsonToBooking(Map<String, dynamic> json, double masterFactor) {
    try {
      final name = (json['name'] as String?)?.trim() ?? '';
      final phone = (json['phone'] as String?)?.trim() ?? '';
      final procedure = (json['procedure'] as String?)?.trim() ?? '';
      final clientInfo = (json['client_info'] as String?)?.trim() ?? '';
      final priceRaw = json['price'];
      final price = priceRaw is num ? priceRaw.toDouble() : double.tryParse(priceRaw?.toString() ?? '') ?? 0.0;

      DateTime? dt;
      final dateStr = json['date'] as String?;
      final timeStr = json['time'] as String?;
      if (dateStr != null && dateStr.isNotEmpty) {
        final date = DateTime.tryParse(dateStr);
        if (date != null) {
          int hour = 15, minute = 0;
          if (timeStr != null && timeStr.isNotEmpty) {
            final parts = timeStr.split(':');
            if (parts.length >= 2) {
              hour = int.tryParse(parts[0]) ?? 15;
              minute = int.tryParse(parts[1]) ?? 0;
            }
          }
          dt = DateTime(date.year, date.month, date.day, hour, minute);
        }
      }
      if (dt == null) {
        // Fallback: завтра в 15:00
        final tomorrow = DateTime.now().add(const Duration(days: 1));
        dt = DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 15, 0);
      }

      if (name.isEmpty && phone.isEmpty && procedure.isEmpty) return null;

      return BookingItem(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        dateTime: dt,
        clientName: name.isEmpty ? 'Клиент' : name,
        phone: phone,
        clientInfo: clientInfo,
        treatmentNote: procedure,
        fullPrice: price,
        masterAmount: price * masterFactor,
      );
    } catch (_) {
      return null;
    }
  }
}

// ===================== NOTIFICATION SERVICE =====================

class NotificationService {
  static final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  static bool _initialized = false;

  static Future<void> init() async {
    if (_initialized) return;
    tz.initializeTimeZones();
    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: true, requestBadgePermission: true, requestSoundPermission: true);
    await _plugin.initialize(const InitializationSettings(android: androidSettings, iOS: darwinSettings));
    final iosImpl = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    await iosImpl?.requestPermissions(alert: true, badge: true, sound: true);
    _initialized = true;
  }

  static int _idFor(String bookingId) => bookingId.hashCode.abs() % 2000000000 + 100;

  static Future<void> cancel(String bookingId) async {
    try { await _plugin.cancel(_idFor(bookingId)); } catch (_) {}
  }

  static Future<void> syncBooking(BookingItem item) async {
    final notifId = _idFor(item.id);
    try { await _plugin.cancel(notifId); } catch (_) {}
    if (item.isArchived || !item.alarmEnabled) return;
    final ringAt = item.effectiveAlarmTime;
    if (ringAt == null || !ringAt.isAfter(DateTime.now())) return;
    try {
      final scheduled = tz.TZDateTime.from(ringAt, tz.local);
      await _plugin.zonedSchedule(notifId,
        'Будильник • ${item.clientName}',
        item.treatmentNote.isNotEmpty
            ? '${item.treatmentNote} • Запись ${DateFormat('HH:mm').format(item.dateTime)}'
            : 'Запись в ${DateFormat('HH:mm').format(item.dateTime)}',
        scheduled,
        const NotificationDetails(
          android: AndroidNotificationDetails('manicure_alarm_channel', 'Будильники записей',
            channelDescription: 'Сигналы о предстоящих клиентах', importance: Importance.max, priority: Priority.high),
          iOS: DarwinNotificationDetails(presentAlert: true, presentBadge: true, presentSound: true)),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime);
    } catch (_) {}
  }

  static Future<void> triggerAlarmNow(BuildContext context, {String title = 'Будильник', String body = ''}) async {
    if (!context.mounted) return;
    await showGeneralDialog<void>(context: context, barrierDismissible: true, barrierLabel: 'alarm',
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (ctx, _, __) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(title), content: Text(body),
        actions: [FilledButton(style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF2D55), foregroundColor: Colors.white),
          onPressed: () => Navigator.pop(ctx), child: const Text('Понятно'))]),
      transitionBuilder: (ctx, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(opacity: curved, child: ScaleTransition(scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved), child: child));
      });
  }
}

// ===================== APP STORAGE =====================

class AppStorage {
  static const _kBookings = 'manicure_bookings_v5';
  static const _kWallet = 'manicure_wallet_v5';
  static const _kHistory = 'manicure_wallet_history_v5';
  static const _kSettings = 'manicure_settings_v5';
  static const _kBlocked = 'manicure_blocked_phones_v5';
  static const _kDossiers = 'manicure_dossiers_v2';
  static const _kFavorites = 'manicure_favorite_contacts_v2';
  static const _kPin = 'manicure_wallet_pin_v2';

  static Future<List<BookingItem>> loadBookings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kBookings);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded.whereType<Map>().map((e) => BookingItem.fromJson(Map<String, dynamic>.from(e))).toList();
    } catch (_) { return []; }
  }

  static Future<void> saveBookings(List<BookingItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kBookings, jsonEncode(items.map((e) => e.toJson()).toList()));
  }

  static Future<double> loadWalletBalance() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble(_kWallet) ?? 0.0;
  }

  static Future<void> saveWalletBalance(double value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kWallet, value);
  }

  static Future<List<WalletPoint>> loadWalletHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kHistory);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded.whereType<Map>().map((e) => WalletPoint.fromJson(Map<String, dynamic>.from(e))).toList();
    } catch (_) { return []; }
  }

  static Future<void> saveWalletHistory(List<WalletPoint> points) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kHistory, jsonEncode(points.map((e) => e.toJson()).toList()));
  }

  static Future<AppSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kSettings);
    if (raw == null || raw.isEmpty) return const AppSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const AppSettings();
      return AppSettings.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) { return const AppSettings(); }
  }

  static Future<void> saveSettings(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSettings, jsonEncode(settings.toJson()));
  }

  static Future<Set<String>> loadBlockedPhones() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_kBlocked) ?? []).toSet();
  }

  static Future<void> saveBlockedPhones(Set<String> blocked) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kBlocked, blocked.toList());
  }

  static Future<Map<String, ClientDossier>> loadDossiers() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kDossiers);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return decoded.map((k, v) => MapEntry(k.toString(), ClientDossier.fromJson(Map<String, dynamic>.from(v as Map))));
    } catch (_) { return {}; }
  }

  static Future<void> saveDossiers(Map<String, ClientDossier> map) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kDossiers, jsonEncode(map.map((k, v) => MapEntry(k, v.toJson()))));
  }

  static Future<Set<String>> loadFavoriteContacts() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_kFavorites) ?? []).toSet();
  }

  static Future<void> saveFavoriteContacts(Set<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kFavorites, ids.toList());
  }

  static Future<String?> loadWalletPin() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kPin);
  }

  static Future<void> saveWalletPin(String pin) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kPin, pin);
  }
}

// ===================== APP ROOT =====================

class ManicureNotebookApp extends StatefulWidget {
  const ManicureNotebookApp({super.key});
  static _ManicureNotebookAppState? of(BuildContext context) =>
      context.findAncestorStateOfType<_ManicureNotebookAppState>();
  @override
  State<ManicureNotebookApp> createState() => _ManicureNotebookAppState();
}

class _ManicureNotebookAppState extends State<ManicureNotebookApp> {
  ThemeMode _themeMode = ThemeMode.light;
  void setDarkMode(bool dark) => setState(() => _themeMode = dark ? ThemeMode.dark : ThemeMode.light);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Блокнот мастера',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: ThemeData(useMaterial3: true, brightness: Brightness.light,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFFF2D55), brightness: Brightness.light, surface: const Color(0xFFFFFFFF)),
        scaffoldBackgroundColor: const Color(0xFFF5F5F7)),
      darkTheme: ThemeData(useMaterial3: true, brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFFF2D55), brightness: Brightness.dark, surface: const Color(0xFF1C1C1E)),
        scaffoldBackgroundColor: const Color(0xFF000000)),
      home: const MasterHomeScreen(),
    );
  }
}

// ===================== HOME SCREEN =====================

class MasterHomeScreen extends StatefulWidget {
  const MasterHomeScreen({super.key});
  @override
  State<MasterHomeScreen> createState() => _MasterHomeScreenState();
}

class _MasterHomeScreenState extends State<MasterHomeScreen> with WidgetsBindingObserver {
  int _tabIndex = 0;
  int _prevTabIndex = 0;
  int _clientSubTab = 0;
  String _dossierSearch = '';
  String _contactSearch = '';
  bool _loading = true;
  List<BookingItem> _bookings = [];
  double _walletBalance = 0.0;
  List<WalletPoint> _walletHistory = [];
  AppSettings _settings = const AppSettings();
  Set<String> _blockedPhones = {};
  Map<String, ClientDossier> _dossiers = {};
  List<Contact> _phoneContacts = [];
  Set<String> _favoriteContactIds = {};
  bool _contactsLoaded = false;
  bool _contactsPermissionDenied = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadAndSync(initial: true);
  }

  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); super.dispose(); }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadAndSync(initial: false);
      if (_contactsPermissionDenied || !_contactsLoaded) _loadContacts();
    }
  }

  Future<void> _loadContacts() async {
    if (_contactsLoaded) return;
    try {
      final permission = await FlutterContacts.requestPermission();
      if (!permission) {
        if (mounted) setState(() { _contactsPermissionDenied = true; _contactsLoaded = false; });
        return;
      }
      final contacts = await FlutterContacts.getContacts(withProperties: true, withPhoto: false);
      final favorites = await AppStorage.loadFavoriteContacts();
      if (mounted) setState(() { _phoneContacts = contacts; _favoriteContactIds = favorites; _contactsLoaded = true; _contactsPermissionDenied = false; });
    } catch (_) {
      if (mounted) setState(() { _contactsPermissionDenied = true; _contactsLoaded = false; });
    }
  }

  Future<void> _toggleFavorite(String contactId) async {
    final next = Set<String>.from(_favoriteContactIds);
    if (next.contains(contactId)) next.remove(contactId); else next.add(contactId);
    await AppStorage.saveFavoriteContacts(next);
    if (mounted) setState(() => _favoriteContactIds = next);
  }

  Future<void> _recordWalletPoint(double newBalance, String label) async {
    final next = [..._walletHistory, WalletPoint(time: DateTime.now(), balance: newBalance, label: label)];
    final trimmed = next.length > 60 ? next.sublist(next.length - 60) : next;
    await AppStorage.saveWalletHistory(trimmed);
    if (mounted) setState(() => _walletHistory = trimmed);
  }

  Future<void> _loadAndSync({required bool initial}) async {
    final list = await AppStorage.loadBookings();
    var wallet = await AppStorage.loadWalletBalance();
    final history = await AppStorage.loadWalletHistory();
    final sett = await AppStorage.loadSettings();
    final blocked = await AppStorage.loadBlockedPhones();
    final dossiers = await AppStorage.loadDossiers();
    if (initial && mounted) {
      ManicureNotebookApp.of(context)?.setDarkMode(sett.darkMode);
      _walletHistory = history.isEmpty ? [WalletPoint(time: DateTime.now(), balance: wallet, label: 'Старт')] : history;
    }
    final now = DateTime.now();
    bool changed = false, walletChanged = false;
    final nextList = <BookingItem>[];
    final dueAlarms = <BookingItem>[];
    for (final item in list) {
      var current = item;
      final alarmAt = current.effectiveAlarmTime;
      if (!current.isArchived && current.alarmEnabled && !current.alarmFired && alarmAt != null && !alarmAt.isAfter(now) && now.difference(alarmAt) <= const Duration(minutes: 15)) {
        current = current.copyWith(alarmFired: true); changed = true; dueAlarms.add(current);
      }
      if (!current.isArchived && !current.dateTime.isAfter(now)) {
        await NotificationService.cancel(current.id);
        if (!current.paidToBalance) { wallet += current.masterAmount; walletChanged = true; }
        current = current.copyWith(isArchived: true, archiveStatus: ArchiveStatus.completed, paidToBalance: true, alarmEnabled: false);
        changed = true;
      }
      nextList.add(current);
    }
    if (changed || initial) { await AppStorage.saveBookings(nextList); await AppStorage.saveWalletBalance(wallet); }
    if (walletChanged) await _recordWalletPoint(wallet, 'Автозавершение записи');
    if (!mounted) return;
    setState(() { _bookings = nextList; _walletBalance = wallet; _settings = sett; _blockedPhones = blocked; _dossiers = dossiers; _loading = false; });
    for (final a in dueAlarms) {
      if (!mounted) break;
      await NotificationService.triggerAlarmNow(context, title: 'Будильник • ${a.clientName}',
        body: a.treatmentNote.isNotEmpty ? '${a.treatmentNote} • ${DateFormat('HH:mm').format(a.dateTime)}' : 'Запись в ${DateFormat('HH:mm').format(a.dateTime)}');
    }
  }

  ReliabilityLevel _reliability(List<BookingItem> items) {
    final noShow = items.where((i) => i.archiveStatus == ArchiveStatus.noShow).length;
    final cancels = items.where((i) => i.archiveStatus == ArchiveStatus.deletedManual).length;
    if (noShow >= 2 || noShow + cancels >= 3) return ReliabilityLevel.red;
    if (noShow == 1 || cancels >= 2) return ReliabilityLevel.yellow;
    return ReliabilityLevel.green;
  }

  List<ClientProfile> _buildClients(List<BookingItem> all, {required bool blockedOnly}) {
    final map = <String, List<BookingItem>>{};
    for (final b in all) {
      final key = normalizePhoneKey(b.phone.trim());
      if (key.isEmpty) continue;
      map.putIfAbsent(key, () => []).add(b);
    }
    final clients = map.entries.where((e) => _blockedPhones.contains(e.key) == blockedOnly).map((entry) {
      final items = entry.value..sort((a, b) => b.dateTime.compareTo(a.dateTime));
      final latest = items.first;
      final infoList = items.map((i) => i.clientInfo.trim()).where((s) => s.isNotEmpty).toList();
      final counted = items.where((i) => i.archiveStatus != ArchiveStatus.noShow).toList();
      return ClientProfile(phoneKey: entry.key, displayName: latest.clientName, phone: latest.phone.trim(),
        clientInfo: infoList.isNotEmpty ? infoList.first : '', visitsCount: counted.length,
        totalEarned: counted.fold<double>(0.0, (s, i) => s + i.masterAmount),
        lastVisit: latest.dateTime, lastNote: latest.treatmentNote, isBlocked: blockedOnly,
        reliability: _reliability(items), hasDossier: _dossiers.containsKey(entry.key));
    }).toList();
    clients.sort((a, b) => b.lastVisit.compareTo(a.lastVisit));
    return clients;
  }

  List<BookingItem> _visitsOf(ClientProfile c) => _bookings.where((b) => normalizePhoneKey(b.phone) == c.phoneKey).toList()..sort((a, b) => b.dateTime.compareTo(a.dateTime));

  Future<void> _toggleBlockClient(ClientProfile client) async {
    final next = Set<String>.from(_blockedPhones);
    final now = !next.contains(client.phoneKey);
    if (now) next.add(client.phoneKey); else next.remove(client.phoneKey);
    await AppStorage.saveBlockedPhones(next);
    if (!mounted) return;
    setState(() => _blockedPhones = next);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(behavior: SnackBarBehavior.floating,
      content: Text(now ? '${client.displayName} в чёрном списке' : '${client.displayName} убран из чёрного списка')));
  }

  Future<void> createBooking({BookingItem? preset}) async {
    final created = await showModalBottomSheet<BookingItem>(context: context, isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _CreateBookingSheet(settings: _settings, preset: preset));
    if (created == null) return;
    final now = DateTime.now();
    final passed = !created.dateTime.isAfter(now);
    final saved = created.copyWith(isArchived: passed, archiveStatus: ArchiveStatus.completed, paidToBalance: passed);
    final nextList = [..._bookings, saved]..sort((a, b) => a.dateTime.compareTo(b.dateTime));
    final nextWallet = passed ? _walletBalance + saved.masterAmount : _walletBalance;
    await AppStorage.saveBookings(nextList);
    await AppStorage.saveWalletBalance(nextWallet);
    if (passed) await _recordWalletPoint(nextWallet, 'Запись: ${saved.clientName}');
    else await NotificationService.syncBooking(saved);
    if (!mounted) return;
    setState(() { _bookings = nextList; _walletBalance = nextWallet; _tabIndex = passed ? 5 : 0; });
  }

  Future<void> _openBookingDetails(BookingItem item) async {
    final action = await showModalBottomSheet<String>(context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => _BookingDetailsSheet(item: item, onCall: () => PhoneHelper.dial(context, item.phone)));
    if (action == null) return;
    if (action == 'archive_manual' || action == 'no_show') {
      final isNoShow = action == 'no_show';
      await NotificationService.cancel(item.id);
      var nextWallet = _walletBalance; bool refunded = false;
      final nextList = _bookings.map((b) {
        if (b.id != item.id) return b;
        if (b.paidToBalance) { nextWallet -= b.masterAmount; refunded = true; }
        return b.copyWith(isArchived: true, archiveStatus: isNoShow ? ArchiveStatus.noShow : ArchiveStatus.deletedManual, alarmEnabled: false, paidToBalance: false);
      }).toList();
      await AppStorage.saveBookings(nextList); await AppStorage.saveWalletBalance(nextWallet);
      if (refunded) await _recordWalletPoint(nextWallet, isNoShow ? 'Не пришёл: ${item.clientName}' : 'Снятие за удалённую');
      if (!mounted) return;
      setState(() { _bookings = nextList; _walletBalance = nextWallet; });
    }
  }

  Future<void> _updateBooking(BookingItem updated) async {
    final nextList = _bookings.map((b) => b.id == updated.id ? updated : b).toList();
    await AppStorage.saveBookings(nextList); await NotificationService.syncBooking(updated);
    if (!mounted) return; setState(() => _bookings = nextList);
  }

  Future<void> _pickCustomAlarmTime(BookingItem item) async {
    final base = item.customAlarmTime ?? item.dateTime.subtract(const Duration(minutes: 20));
    final picked = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(base));
    if (picked == null) return;
    final chosen = DateTime(item.dateTime.year, item.dateTime.month, item.dateTime.day, picked.hour, picked.minute);
    await _updateBooking(item.copyWith(alarmEnabled: true, alarmMode: AlarmMode.customTime, customAlarmTime: chosen, alarmFired: false));
  }

  Future<void> _openClientMenu(ClientProfile client) async {
    final action = await showModalBottomSheet<String>(context: context, isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _ClientMenuSheet(client: client, visits: _visitsOf(client), dossier: _dossiers[client.phoneKey]));
    if (action == null) return;
    if (action == 'block') await _toggleBlockClient(client);
    else if (action == 'dossier') await _openDossierEditor(client);
  }

  Future<void> _openDossierEditor(ClientProfile client, {ClientDossier? existing}) async {
    final saved = await showModalBottomSheet<ClientDossier>(context: context, isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _DossierEditorSheet(phoneKey: client.phoneKey, name: client.displayName, phone: client.phone, initial: existing ?? _dossiers[client.phoneKey]));
    if (saved == null) return;
    final next = Map<String, ClientDossier>.from(_dossiers); next[saved.phoneKey] = saved;
    await AppStorage.saveDossiers(next);
    if (!mounted) return; setState(() => _dossiers = next);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text('Досье «${saved.name}» сохранено')));
  }

  Future<void> _editWalletWithPin() async {
    final savedPin = await AppStorage.loadWalletPin();
    final pinCtrl = TextEditingController();
    final amountCtrl = TextEditingController(text: _walletBalance.toStringAsFixed(0));
    final newPinCtrl = TextEditingController();
    final result = await showDialog<double>(context: context, builder: (ctx) {
      String? errorText;
      return StatefulBuilder(builder: (ctx, setDialogState) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Редактировать кошелёк'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (savedPin != null && savedPin.isNotEmpty) ...[
            TextField(controller: pinCtrl, keyboardType: TextInputType.number, obscureText: true,
              decoration: InputDecoration(labelText: 'Введи свой пароль', errorText: errorText, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)))),
            const SizedBox(height: 12)],
          TextField(controller: amountCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Новая сумма чистой прибыли', border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)))),
          const SizedBox(height: 12),
          TextField(controller: newPinCtrl, keyboardType: TextInputType.number, obscureText: true,
            decoration: InputDecoration(labelText: savedPin == null || savedPin.isEmpty ? 'Придумай пароль (4 цифры)' : 'Новый пароль (оставь пустым)',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)))),
          const SizedBox(height: 8),
          const Text('Пароль защищает кошелёк. Запомни его — восстановить нельзя.', style: TextStyle(fontSize: 11, color: Color(0xFF8E8E93))),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(onPressed: () {
            if (savedPin != null && savedPin.isNotEmpty && pinCtrl.text.trim() != savedPin) { setDialogState(() => errorText = 'Неверный пароль'); return; }
            final parsed = double.tryParse(amountCtrl.text.replaceAll(',', '.').trim());
            if (parsed == null || parsed < 0) { setDialogState(() => errorText = 'Введи корректную сумму'); return; }
            final np = newPinCtrl.text.trim(); if (np.isNotEmpty) AppStorage.saveWalletPin(np);
            Navigator.pop(ctx, parsed);
          }, style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF2D55), foregroundColor: Colors.white), child: const Text('Сохранить')),
        ]));
    });
    if (result == null) return;
    await AppStorage.saveWalletBalance(result); await _recordWalletPoint(result, 'Ручная правка');
    if (!mounted) return; setState(() => _walletBalance = result);
  }

  Future<void> openSettings() async {
    final updated = await showModalBottomSheet<AppSettings>(context: context, isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _SettingsSheet(settings: _settings));
    if (updated == null) return;
    await AppStorage.saveSettings(updated);
    ManicureNotebookApp.of(context)?.setDarkMode(updated.darkMode);
    if (!mounted) return; setState(() => _settings = updated);
  }

  // ===================== TAB BUILDERS =====================

  List<Contact> _getSortedContacts() {
    var filtered = _phoneContacts.where((c) {
      if (_contactSearch.trim().isEmpty) return true;
      final q = _contactSearch.toLowerCase();
      return (c.displayName ?? '').toLowerCase().contains(q) || c.phones.any((p) => p.number.contains(q));
    }).toList();
    filtered.sort((a, b) {
      final aF = _favoriteContactIds.contains(a.id); final bF = _favoriteContactIds.contains(b.id);
      if (aF && !bF) return -1; if (!aF && bF) return 1;
      return (a.displayName ?? '').compareTo(b.displayName ?? '');
    });
    return filtered;
  }

  Widget _contactsTab() {
    if (!_contactsLoaded && !_contactsPermissionDenied) WidgetsBinding.instance.addPostFrameCallback((_) => _loadContacts());
    return Column(key: const ValueKey('tab_contacts'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const _SectionTitle(title: 'Контакты', subtitle: 'Синхронизация с телефонной книгой'),
      const SizedBox(height: 10),
      if (_contactsPermissionDenied) ...[
        const _EmptyCard(text: 'Доступ к контактам запрещён.\nРазреши в настройках телефона.'),
        const SizedBox(height: 12),
        Center(child: FilledButton.icon(onPressed: () async {
          setState(() { _contactsPermissionDenied = false; _contactsLoaded = false; });
          if (Platform.isAndroid) await launchUrl(Uri.parse('package:manicure_app'), mode: LaunchMode.externalApplication);
          else if (Platform.isIOS) await launchUrl(Uri.parse('app-settings:'), mode: LaunchMode.externalApplication);
        }, icon: const Icon(Icons.settings), label: const Text('Открыть настройки'))),
      ] else if (!_contactsLoaded) ...[
        const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator())),
      ] else if (_phoneContacts.isEmpty) ...[
        const _EmptyCard(text: 'Телефонная книга пуста.'),
      ] else ...[
        TextField(onChanged: (v) => setState(() => _contactSearch = v),
          decoration: InputDecoration(hintText: 'Поиск по имени или номеру…', prefixIcon: const Icon(Icons.search), filled: true,
            fillColor: Theme.of(context).colorScheme.surface, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none))),
        const SizedBox(height: 12),
        ..._getSortedContacts().take(200).map((c) => _ContactCard(contact: c, isFavorite: _favoriteContactIds.contains(c.id),
          onToggleFavorite: () => _toggleFavorite(c.id),
          onCall: () => PhoneHelper.dial(context, c.phones.isNotEmpty ? c.phones.first.number : ''),
          onAddBooking: () => createBooking(preset: BookingItem(id: '', dateTime: DateTime.now().add(const Duration(hours: 1)),
            clientName: c.displayName ?? 'Клиент', phone: c.phones.isNotEmpty ? c.phones.first.number : '', fullPrice: 0, masterAmount: 0)))),
      ],
    ]);
  }

  Widget _clientsTab(List<ClientProfile> activeClients) {
    final dossiers = _dossiers.values.toList()..sort((a, b) => b.name.compareTo(a.name));
    final filtered = _dossierSearch.trim().isEmpty ? dossiers : dossiers.where((d) {
      final q = _dossierSearch.toLowerCase();
      final visits = _bookings.where((b) => normalizePhoneKey(b.phone) == d.phoneKey).map((b) => '${b.treatmentNote} ${b.clientName}').join(' ').toLowerCase();
      return '${d.name} ${d.formula} ${d.notes} ${d.preferences} ${d.tags.join(' ')} $visits'.toLowerCase().contains(q);
    }).toList();
    return Column(key: const ValueKey('tab_2'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const _SectionTitle(title: 'Клиенты', subtitle: 'История, досье и контакты'),
      const SizedBox(height: 10),
      SegmentedButton<int>(segments: const [
        ButtonSegment(value: 0, icon: Icon(Icons.history), label: Text('История')),
        ButtonSegment(value: 1, icon: Icon(Icons.book_outlined), label: Text('Досье')),
        ButtonSegment(value: 2, icon: Icon(Icons.contacts), label: Text('Контакты')),
      ], selected: {_clientSubTab}, onSelectionChanged: (s) { setState(() { _clientSubTab = s.first; _dossierSearch = ''; _contactSearch = ''; }); if (_clientSubTab == 2) _loadContacts(); }),
      const SizedBox(height: 12),
      if (_clientSubTab == 0) ...[
        if (activeClients.isEmpty) const _EmptyCard(text: 'Нет клиентов с номером.\nУкажи номер при записи.')
        else ...activeClients.asMap().entries.map((e) => _AnimatedEntry(index: e.key, child: _ClientCard(client: e.value, onOpen: () => _openClientMenu(e.value), onCall: () => PhoneHelper.dial(context, e.value.phone)))),
      ] else if (_clientSubTab == 1) ...[
        TextField(onChanged: (v) => setState(() => _dossierSearch = v),
          decoration: InputDecoration(hintText: 'Поиск по досье…', prefixIcon: const Icon(Icons.search), filled: true,
            fillColor: Theme.of(context).colorScheme.surface, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none))),
        const SizedBox(height: 12),
        if (filtered.isEmpty) const _EmptyCard(text: 'Досье пока нет.')
        else ...filtered.asMap().entries.map((e) => _AnimatedEntry(index: e.key, child: _DossierCard(dossier: e.value,
          visits: _bookings.where((b) => normalizePhoneKey(b.phone) == e.value.phoneKey).toList(),
          onTap: () => _openDossierEditor(ClientProfile(phoneKey: e.value.phoneKey, displayName: e.value.name, phone: e.value.phone, visitsCount: 0, totalEarned: 0, lastVisit: DateTime.now(), lastNote: '', isBlocked: false), existing: e.value)))),
      ] else _contactsTab(),
    ]);
  }

  Widget _buildTabContent({required List<BookingItem> upcoming, required List<BookingItem> archive, required List<ClientProfile> activeClients, required List<ClientProfile> blockedClients, required int completedCount}) {
    switch (_tabIndex) {
      case 0: return Column(key: const ValueKey('tab_0'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const _SectionTitle(title: 'Предстоящие записи', subtitle: 'Нажми для подробностей'),
        const SizedBox(height: 10),
        if (upcoming.isEmpty) const _EmptyCard(text: 'Нет предстоящих записей.\nНажми «+ Запись» или используй ИИ-помощник.')
        else ...upcoming.asMap().entries.map((e) => _AnimatedEntry(index: e.key, child: _ScheduleTile(item: e.value, onTap: () => _openBookingDetails(e.value), onPhoneTap: () => PhoneHelper.dial(context, e.value.phone)))),
      ]);
      case 1: return Column(key: const ValueKey('tab_1'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const _SectionTitle(title: 'Будильник', subtitle: 'Включи сигнал для записи'),
        const SizedBox(height: 10),
        if (upcoming.isEmpty) const _EmptyCard(text: 'Нет записей для будильника.')
        else ...upcoming.asMap().entries.map((e) { final b = e.value; return _AnimatedEntry(index: e.key, child: _AlarmControlCard(item: b,
          onToggle: (v) => _updateBooking(b.copyWith(alarmEnabled: v, alarmFired: false)),
          onSelectMode: (m) { if (m == AlarmMode.customTime) _pickCustomAlarmTime(b); else _updateBooking(b.copyWith(alarmEnabled: true, alarmMode: m, alarmFired: false)); },
          onPickCustomTime: () => _pickCustomAlarmTime(b))); }),
      ]);
      case 2: return _clientsTab(activeClients);
      case 3: return const _AiChatScreen();
      case 4: return Column(key: const ValueKey('tab_4'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const _SectionTitle(title: 'Чёрный список', subtitle: 'Заблокированные клиенты'),
        const SizedBox(height: 10),
        if (blockedClients.isEmpty) const _EmptyCard(text: 'Чёрный список пуст.')
        else ...blockedClients.asMap().entries.map((e) => _AnimatedEntry(index: e.key, child: _ClientCard(client: e.value, onOpen: () => _openClientMenu(e.value), onCall: () => PhoneHelper.dial(context, e.value.phone)))),
      ]);
      case 5: return Column(key: const ValueKey('tab_5'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const _SectionTitle(title: 'Кошелёк', subtitle: 'Чистая прибыль мастера'),
        const SizedBox(height: 10),
        _AnimatedEntry(index: 0, child: _WalletCard(balance: _walletBalance, salonPercent: _settings.salonPercent, completedVisits: completedCount, history: _walletHistory, onEdit: _editWalletWithPin)),
      ]);
      default: return Column(key: const ValueKey('tab_6'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const _SectionTitle(title: 'Архив', subtitle: 'Выполненные и удалённые записи'),
        const SizedBox(height: 10),
        if (archive.isEmpty) const _EmptyCard(text: 'Архив пуст.')
        else ...archive.asMap().entries.map((e) => _AnimatedEntry(index: e.key, child: _ScheduleTile(item: e.value, isArchive: true, onTap: () => _openBookingDetails(e.value), onPhoneTap: () => PhoneHelper.dial(context, e.value.phone)))),
      ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final upcoming = _bookings.where((b) => !b.isArchived).toList()..sort((a, b) => a.dateTime.compareTo(b.dateTime));
    final archive = _bookings.where((b) => b.isArchived).toList()..sort((a, b) => b.dateTime.compareTo(a.dateTime));
    final activeClients = _buildClients(_bookings, blockedOnly: false);
    final blockedClients = _buildClients(_bookings, blockedOnly: true);
    final completedCount = archive.where((b) => b.archiveStatus == ArchiveStatus.completed).length;
    final dir = _tabIndex >= _prevTabIndex ? 1.0 : -1.0;
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.transparent, surfaceTintColor: Colors.transparent, elevation: 0,
        title: const Text('Блокнот мастера', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(tooltip: _settings.darkMode ? 'Светлая' : 'Тёмная', onPressed: () async {
            final next = _settings.copyWith(darkMode: !_settings.darkMode);
            await AppStorage.saveSettings(next); ManicureNotebookApp.of(context)?.setDarkMode(next.darkMode);
            if (mounted) setState(() => _settings = next);
          }, icon: AnimatedSwitcher(duration: const Duration(milliseconds: 400), transitionBuilder: (c, a) => RotationTransition(turns: a, child: c),
            child: Icon(_settings.darkMode ? Icons.light_mode_outlined : Icons.dark_mode_outlined, key: ValueKey(_settings.darkMode)))),
          IconButton(tooltip: 'Настройки', onPressed: openSettings, icon: const Icon(Icons.settings_outlined)),
        ]),
      floatingActionButton: _tabIndex == 0 ? FloatingActionButton.extended(heroTag: 'add', onPressed: () => createBooking(),
        backgroundColor: const Color(0xFFFF2D55), foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded), label: const Text('Запись', style: TextStyle(fontWeight: FontWeight.w600))) : null,
      bottomNavigationBar: NavigationBar(selectedIndex: _tabIndex, indicatorColor: const Color(0xFFFFE5EC),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        onDestinationSelected: (i) => setState(() { _prevTabIndex = _tabIndex; _tabIndex = i; }),
        destinations: [
          NavigationDestination(icon: const Icon(Icons.event_note_outlined), selectedIcon: const Icon(Icons.event_note, color: Color(0xFFFF2D55)), label: 'Записи (${upcoming.length})'),
          const NavigationDestination(icon: Icon(Icons.alarm_outlined), selectedIcon: Icon(Icons.alarm, color: Color(0xFFFF2D55)), label: 'Будильник'),
          NavigationDestination(icon: const Icon(Icons.contacts_outlined), selectedIcon: const Icon(Icons.contacts, color: Color(0xFFFF2D55)), label: 'Клиенты (${activeClients.length})'),
          const NavigationDestination(icon: Icon(Icons.smart_toy_outlined), selectedIcon: Icon(Icons.smart_toy, color: Color(0xFFFF2D55)), label: 'ИИ'),
          NavigationDestination(icon: const Icon(Icons.block_outlined), selectedIcon: const Icon(Icons.block, color: Color(0xFFFF2D55)), label: 'Блок (${blockedClients.length})'),
          const NavigationDestination(icon: Icon(Icons.account_balance_wallet_outlined), selectedIcon: Icon(Icons.account_balance_wallet, color: Color(0xFFFF2D55)), label: 'Кошелёк'),
          NavigationDestination(icon: const Icon(Icons.history_outlined), selectedIcon: const Icon(Icons.history, color: Color(0xFFFF2D55)), label: 'Архив (${archive.length})'),
        ]),
      body: SafeArea(child: _loading ? const Center(child: CircularProgressIndicator()) : RefreshIndicator(onRefresh: () => _loadAndSync(initial: true),
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 120), children: [
          AnimatedSwitcher(duration: const Duration(milliseconds: 350), switchInCurve: Curves.easeOutCubic,
            transitionBuilder: (child, anim) => FadeTransition(opacity: anim, child: SlideTransition(position: Tween<Offset>(begin: Offset(dir * 0.12, 0.03), end: Offset.zero).animate(anim), child: child)),
            child: _buildTabContent(upcoming: upcoming, archive: archive, activeClients: activeClients, blockedClients: blockedClients, completedCount: completedCount)),
        ]))),
    );
  }
}

// ===================== AI CHAT SCREEN =====================

class _AiChatScreen extends StatefulWidget {
  const _AiChatScreen();
  @override State<_AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends State<_AiChatScreen> {
  final _ctrl = TextEditingController();
  bool _busy = false;
  String? _result;
  bool _success = false;

  @override void dispose() { _ctrl.dispose(); super.dispose(); }

  Future<void> _send() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() { _busy = true; _result = null; _success = false; });
    final parsed = await GeminiService.parseBooking(text);
    if (parsed == null) {
      if (mounted) setState(() { _busy = false; _result = 'Не удалось разобрать текст. Попробуй вставить переписку целиком.'; });
      return;
    }
    final homeState = context.findAncestorStateOfType<_MasterHomeScreenState>();
    final booking = GeminiService.jsonToBooking(parsed, homeState?._settings.masterFactor ?? 0.6);
    if (booking == null) {
      if (mounted) setState(() { _busy = false; _result = 'Не найдено данных для записи в этом тексте.'; });
      return;
    }
    await homeState?.createBooking(preset: booking);
    if (mounted) setState(() { _busy = false; _success = true; _result = '✅ Запись создана!\n\n👤 ${booking.clientName}\n📞 ${booking.phone.isNotEmpty ? booking.phone : "не указан"}\n📅 ${DateFormat("dd.MM.yyyy HH:mm").format(booking.dateTime)}\n💅 ${booking.treatmentNote.isNotEmpty ? booking.treatmentNote : "не указана"}\n💰 ${booking.fullPrice > 0 ? booking.fullPrice.toStringAsFixed(0) : "не указана"} ₽'; _ctrl.clear(); });
  }

  @override Widget build(BuildContext context) {
    return Column(key: const ValueKey('tab_ai'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const _SectionTitle(title: 'ИИ-помощник', subtitle: 'Вставь переписку с клиентом — ИИ создаст запись'),
      const SizedBox(height: 10),
      Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(18)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Как это работает:', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          const Text('1. Скопируй переписку с клиентом (Instagram, Telegram, WhatsApp)\n2. Вставь в поле ниже\n3. Нажми «Создать запись»\n4. ИИ вытащит имя, дату, время, процедуру и цену', style: TextStyle(fontSize: 13, height: 1.5)),
        ])),
      const SizedBox(height: 12),
      TextField(controller: _ctrl, maxLines: 6, minLines: 3,
        decoration: InputDecoration(hintText: 'Привет, можно на пятницу после 16 на снятие + френч? 800 грн',
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)), filled: true, fillColor: Theme.of(context).colorScheme.surface)),
      const SizedBox(height: 12),
      SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: _busy ? null : _send,
        icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.auto_awesome),
        label: Text(_busy ? 'ИИ думает...' : 'Создать запись'),
        style: FilledButton.styleFrom(backgroundColor: const Color(0xFF5E5CE6), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)))),
      if (_result != null) ...[const SizedBox(height: 12),
        Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(
          color: _success ? const Color(0xFF34C759).withValues(alpha: 0.1) : const Color(0xFFFF2D55).withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(14), border: Border.all(color: _success ? const Color(0xFF34C759) : const Color(0xFFFF2D55), width: 1.5)),
          child: Text(_result!, style: TextStyle(fontSize: 14, height: 1.5, color: _success ? const Color(0xFF34C759) : const Color(0xFFFF2D55)))),
      ],
    ]);
  }
}

// ===================== UI WIDGETS =====================

class _AnimatedEntry extends StatelessWidget {
  final int index; final Widget child;
  const _AnimatedEntry({required this.index, required this.child});
  @override Widget build(BuildContext context) {
    final delay = (index * 40).clamp(0, 300);
    return TweenAnimationBuilder<double>(tween: Tween(begin: 0.0, end: 1.0), duration: Duration(milliseconds: 280 + delay), curve: Curves.easeOutCubic,
      builder: (_, v, __) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, (1 - v) * 12), child: Transform.scale(scale: 0.96 + v * 0.04, child: child))));
  }
}

class _ReliabilityDot extends StatelessWidget {
  final ReliabilityLevel level;
  const _ReliabilityDot(this.level);
  @override Widget build(BuildContext context) => Tooltip(message: level.label,
    child: Container(width: 12, height: 12, decoration: BoxDecoration(color: level.color, shape: BoxShape.circle, boxShadow: [BoxShadow(color: level.color.withValues(alpha: 0.5), blurRadius: 6)])));
}

class _SectionTitle extends StatelessWidget {
  final String title; final String subtitle;
  const _SectionTitle({required this.title, required this.subtitle});
  @override Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
    const SizedBox(height: 3), Text(subtitle, style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6)))]);
}

class _EmptyCard extends StatelessWidget {
  final String text;
  const _EmptyCard({required this.text});
  @override Widget build(BuildContext context) => Container(padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(18)),
    child: Text(text, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.5, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6))));
}

class _ContactCard extends StatelessWidget {
  final Contact contact; final bool isFavorite; final VoidCallback onToggleFavorite; final VoidCallback onCall; final VoidCallback onAddBooking;
  const _ContactCard({required this.contact, required this.isFavorite, required this.onToggleFavorite, required this.onCall, required this.onAddBooking});
  @override Widget build(BuildContext context) {
    final name = contact.displayName ?? 'Без имени';
    final phone = contact.phones.isNotEmpty ? contact.phones.first.number : '';
    return Container(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(16),
        border: isFavorite ? Border.all(color: const Color(0xFFFF2D55), width: 1.5) : null),
      child: Row(children: [
        Container(width: 42, height: 42, decoration: BoxDecoration(gradient: LinearGradient(colors: isFavorite ? [const Color(0xFFFFE5EC), const Color(0xFFFFC0CB)] : [const Color(0xFFF2F2F7), const Color(0xFFE5E5EA)]), shape: BoxShape.circle),
          child: Center(child: Text(name.isNotEmpty ? name[0].toUpperCase() : '?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: isFavorite ? const Color(0xFFFF2D55) : const Color(0xFF8E8E93))))),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: isFavorite ? const Color(0xFFFF2D55) : null)),
          if (phone.isNotEmpty) Text(phone, style: const TextStyle(fontSize: 12, color: Color(0xFF8E8E93)))])),
        IconButton(onPressed: onCall, icon: const Icon(Icons.call, size: 20, color: Color(0xFF007AFF))),
        IconButton(onPressed: onToggleFavorite, icon: Icon(isFavorite ? Icons.favorite : Icons.favorite_border, color: isFavorite ? const Color(0xFFFF2D55) : const Color(0xFF8E8E93), size: 22)),
      ]));
  }
}

class _ScheduleTile extends StatelessWidget {
  final BookingItem item; final bool isArchive; final VoidCallback onTap; final VoidCallback onPhoneTap;
  const _ScheduleTile({required this.item, this.isArchive = false, required this.onTap, required this.onPhoneTap});
  @override Widget build(BuildContext context) {
    final timeStr = isArchive ? DateFormat('dd.MM.yyyy • HH:mm').format(item.dateTime) : DateFormat('dd.MM • HH:mm').format(item.dateTime);
    final alarm = item.effectiveAlarmTime != null ? 'Сигнал ${DateFormat('HH:mm').format(item.effectiveAlarmTime!)}' : 'Без сигнала';
    final noShow = item.archiveStatus == ArchiveStatus.noShow;
    return Container(margin: const EdgeInsets.only(bottom: 8), decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(16)),
      child: ListTile(contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)), onTap: onTap,
        leading: Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(gradient: LinearGradient(colors: isArchive ? [const Color(0xFF8E8E93).withValues(alpha: 0.15), const Color(0xFF8E8E93).withValues(alpha: 0.08)] : [const Color(0xFFFFE5EC), const Color(0xFFFFC0CB)]), borderRadius: BorderRadius.circular(10)),
          child: Text(isArchive ? DateFormat('dd.MM').format(item.dateTime) : timeStr, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: isArchive ? const Color(0xFF8E8E93) : const Color(0xFFFF2D55)))),
        title: Text(item.clientName, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SizedBox(height: 2),
          if (item.phone.trim().isNotEmpty) InkWell(onTap: onPhoneTap, child: Text(item.phone, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF007AFF)))),
          if (item.treatmentNote.isNotEmpty) ...[const SizedBox(height: 2), Text(item.treatmentNote, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))],
          const SizedBox(height: 3),
          Text(isArchive ? noShow ? '${item.archiveStatus.label} • Не учитывается' : '${item.archiveStatus.label} • ${item.masterAmount.toStringAsFixed(0)}' : '${item.masterAmount.toStringAsFixed(0)} • $alarm',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: noShow ? const Color(0xFFFF2D55) : const Color(0xFF8E8E93)))]),
        trailing: const Icon(Icons.chevron_right, color: Color(0xFF8E8E93), size: 20)));
  }
}

class _ClientCard extends StatelessWidget {
  final ClientProfile client; final VoidCallback onOpen; final VoidCallback onCall;
  const _ClientCard({required this.client, required this.onOpen, required this.onCall});
  @override Widget build(BuildContext context) => Container(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(16)),
    child: InkWell(onTap: onOpen, borderRadius: BorderRadius.circular(16), child: Row(children: [
      Stack(children: [Container(width: 42, height: 42, decoration: BoxDecoration(gradient: LinearGradient(colors: client.isBlocked ? [const Color(0xFF8E8E93).withValues(alpha: 0.18), const Color(0xFF8E8E93).withValues(alpha: 0.08)] : [const Color(0xFFFFE5EC), const Color(0xFFFFC0CB)]), borderRadius: BorderRadius.circular(12)),
        child: Center(child: Text(client.displayName.isNotEmpty ? client.displayName[0].toUpperCase() : 'К', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: client.isBlocked ? const Color(0xFF8E8E93) : const Color(0xFFFF2D55))))),
        Positioned(right: -2, bottom: -2, child: _ReliabilityDot(client.reliability))]),
      const SizedBox(width: 10),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Flexible(child: Text(client.displayName, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))), if (client.hasDossier) ...[const SizedBox(width: 4), const Icon(Icons.book_rounded, size: 14, color: Color(0xFF5E5CE6))]]),
        const SizedBox(height: 2), InkWell(onTap: onCall, child: Text(client.phone, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF007AFF)))),
        const SizedBox(height: 2), Text('Визитов: ${client.visitsCount} • ${client.totalEarned.toStringAsFixed(0)}', style: const TextStyle(fontSize: 11, color: Color(0xFF8E8E93)))])),
      IconButton(onPressed: onCall, icon: const Icon(Icons.call, size: 20, color: Color(0xFF007AFF)))])));
}

class _DossierCard extends StatelessWidget {
  final ClientDossier dossier; final List<BookingItem> visits; final VoidCallback onTap;
  const _DossierCard({required this.dossier, required this.visits, required this.onTap});
  @override Widget build(BuildContext context) {
    final earned = visits.where((v) => v.archiveStatus != ArchiveStatus.noShow).fold<double>(0.0, (s, v) => s + v.masterAmount);
    return Container(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(16)),
      child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: Text(dossier.name.isEmpty ? 'Без имени' : dossier.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))), const Icon(Icons.chevron_right, color: Color(0xFF8E8E93), size: 20)]),
        if (dossier.formula.isNotEmpty) ...[const SizedBox(height: 3), Text('Формула: ${dossier.formula}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))],
        if (dossier.tags.isNotEmpty) ...[const SizedBox(height: 4), Wrap(spacing: 4, runSpacing: 4, children: dossier.tags.take(4).map((t) => Chip(label: Text(t, style: const TextStyle(fontSize: 10)), visualDensity: VisualDensity.compact, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap)).toList())],
        const SizedBox(height: 4), Text('Визитов: ${visits.length} • ${earned.toStringAsFixed(0)}', style: const TextStyle(fontSize: 11, color: Color(0xFF8E8E93)))])));
  }
}

class _AlarmControlCard extends StatelessWidget {
  final BookingItem item; final ValueChanged<bool> onToggle; final ValueChanged<AlarmMode> onSelectMode; final VoidCallback onPickCustomTime;
  const _AlarmControlCard({required this.item, required this.onToggle, required this.onSelectMode, required this.onPickCustomTime});
  @override Widget build(BuildContext context) {
    final ring = item.effectiveAlarmTime;
    return Container(margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${item.clientName} • ${DateFormat('HH:mm').format(item.dateTime)}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2), Text(ring != null ? 'Сигнал в ${DateFormat('HH:mm').format(ring)}' : 'Отключён', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: item.alarmEnabled ? const Color(0xFFFF2D55) : const Color(0xFF8E8E93)))])),
          Switch.adaptive(value: item.alarmEnabled, activeTrackColor: const Color(0xFFFF2D55), onChanged: onToggle)]),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: AlarmMode.values.map((m) {
          final sel = item.alarmMode == m;
          return ChoiceChip(label: Text(m == AlarmMode.customTime && item.customAlarmTime != null ? 'Своё (${DateFormat('HH:mm').format(item.customAlarmTime!)})' : m.label),
            selected: sel, selectedColor: const Color(0xFFFF2D55), labelStyle: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: sel ? Colors.white : null), onSelected: (_) => onSelectMode(m));
        }).toList()),
        if (item.alarmMode == AlarmMode.customTime) ...[const SizedBox(height: 6), TextButton.icon(onPressed: onPickCustomTime, icon: const Icon(Icons.schedule, size: 14), label: const Text('Изменить время', style: TextStyle(fontSize: 12)))],
      ]));
  }
}

class _WalletCard extends StatelessWidget {
  final double balance; final double salonPercent; final int completedVisits; final List<WalletPoint> history; final VoidCallback onEdit;
  const _WalletCard({required this.balance, required this.salonPercent, required this.completedVisits, required this.history, required this.onEdit});
  @override Widget build(BuildContext context) {
    final pts = history.isEmpty ? [WalletPoint(time: DateTime.now(), balance: balance)] : history;
    return Container(padding: const EdgeInsets.all(20), decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(20), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 16, offset: const Offset(0, 8))]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('ЧИСТАЯ ПРИБЫЛЬ (−${salonPercent.toStringAsFixed(0)}% САЛОНУ)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.8, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6))),
        const SizedBox(height: 8),
        TweenAnimationBuilder<double>(tween: Tween(begin: 0, end: balance), duration: const Duration(milliseconds: 700), curve: Curves.easeOutCubic,
          builder: (_, v, __) => Text(v.toStringAsFixed(0), style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w800, letterSpacing: -0.5))),
        const SizedBox(height: 4), Text('Выполнено: $completedVisits', style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6))),
        const SizedBox(height: 14),
        FilledButton.tonalIcon(onPressed: onEdit, style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFFE5EC), foregroundColor: const Color(0xFFFF2D55), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          icon: const Icon(Icons.lock_outline, size: 16), label: const Text('Редактировать', style: TextStyle(fontWeight: FontWeight.w700))),
        const SizedBox(height: 16), const Text('Динамика', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)), const SizedBox(height: 8),
        SizedBox(height: 120, width: double.infinity, child: TweenAnimationBuilder<double>(tween: Tween(begin: 0, end: 1), duration: const Duration(milliseconds: 600),
          builder: (_, p, __) => CustomPaint(painter: _ChartPainter(points: pts, progress: p)))),
      ]));
  }
}

class _ChartPainter extends CustomPainter {
  final List<WalletPoint> points; final double progress;
  _ChartPainter({required this.points, this.progress = 1.0});
  @override void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final vals = points.map((p) => p.balance).toList();
    double mn = vals.reduce(math.min), mx = vals.reduce(math.max);
    if ((mx - mn).abs() < 1) { mn -= 100; mx += 100; }
    Offset pt(int i) { final x = points.length == 1 ? size.width / 2 : (i / (points.length - 1)) * size.width; final n = ((points[i].balance - mn) / (mx - mn)).clamp(0.0, 1.0); return Offset(x, 10 + (1 - n) * (size.height - 20) * progress + (1 - progress) * (size.height - 20)); }
    final lp = Path(); final fp = Path();
    for (int i = 0; i < points.length; i++) { final p = pt(i); if (i == 0) { lp.moveTo(p.dx, p.dy); fp.moveTo(p.dx, size.height); fp.lineTo(p.dx, p.dy); } else { lp.lineTo(p.dx, p.dy); fp.lineTo(p.dx, p.dy); } }
    fp.lineTo(pt(points.length - 1).dx, size.height); fp.close();
    canvas.drawPath(fp, Paint()..style = PaintingStyle.fill..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [const Color(0xFFFF2D55).withValues(alpha: 0.25), const Color(0xFFFF2D55).withValues(alpha: 0.0)]).createShader(Rect.fromLTWH(0, 0, size.width, size.height)));
    canvas.drawPath(lp, Paint()..color = const Color(0xFFFF2D55)..strokeWidth = 2.5..style = PaintingStyle.stroke..strokeCap = StrokeCap.round);
    for (int i = 0; i < points.length; i++) canvas.drawCircle(pt(i), i == points.length - 1 ? 4 : 2.5, Paint()..color = const Color(0xFFFF2D55));
  }
  @override bool shouldRepaint(covariant _ChartPainter o) => o.points != points || o.progress != progress;
}

      // ===================== BOTTOM SHEETS =====================

class _BookingDetailsSheet extends StatelessWidget {
  final BookingItem item; final VoidCallback onCall;
  const _BookingDetailsSheet({required this.item, required this.onCall});
  @override Widget build(BuildContext context) {
    final hasPhone = item.phone.trim().isNotEmpty;
    final noShow = item.archiveStatus == ArchiveStatus.noShow;
    return Padding(padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(item.clientName, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text('Дата: ${DateFormat('dd.MM.yyyy • HH:mm').format(item.dateTime)}', style: const TextStyle(fontSize: 13, color: Color(0xFF8E8E93))),
        if (item.isArchived) ...[const SizedBox(height: 3), Text('Статус: ${item.archiveStatus.label}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))],
        const SizedBox(height: 10),
        if (hasPhone) InkWell(onTap: onCall, child: Container(padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFF8E8E93).withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
          child: Row(children: [const Icon(Icons.call, color: Color(0xFF007AFF), size: 18), const SizedBox(width: 8),
            Expanded(child: Text('${item.phone} • Нажми для звонка', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF007AFF))))]))),
        if (item.clientInfo.trim().isNotEmpty) ...[const SizedBox(height: 10),
          Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: const Color(0xFF8E8E93).withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('О клиенте:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF8E8E93))),
              const SizedBox(height: 3), Text(item.clientInfo, style: const TextStyle(fontSize: 13))]))],
        const SizedBox(height: 10),
        Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: const Color(0xFF8E8E93).withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Процедура:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF8E8E93))),
            const SizedBox(height: 3), Text(item.treatmentNote.isNotEmpty ? item.treatmentNote : 'Не указана', style: const TextStyle(fontSize: 14))])),
        const SizedBox(height: 10),
        Text('Полная: ${item.fullPrice.toStringAsFixed(0)}  •  Чистая: ${item.masterAmount.toStringAsFixed(0)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
        const SizedBox(height: 14),
        if (!noShow) OutlinedButton.icon(onPressed: () => Navigator.pop(context, 'no_show'),
          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12), foregroundColor: const Color(0xFFFF2D55), side: const BorderSide(color: Color(0xFFFF2D55)), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
          icon: const Icon(Icons.person_off_outlined, size: 18), label: const Text('Клиент не пришёл', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
        if (!item.isArchived) ...[const SizedBox(height: 8),
          FilledButton.icon(onPressed: () => Navigator.pop(context, 'archive_manual'),
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13), backgroundColor: const Color(0xFFFF2D55), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            icon: const Icon(Icons.archive_outlined, size: 18), label: const Text('Удалить в архив', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)))],
      ]));
  }
}

class _ClientMenuSheet extends StatelessWidget {
  final ClientProfile client; final List<BookingItem> visits; final ClientDossier? dossier;
  const _ClientMenuSheet({required this.client, required this.visits, this.dossier});
  @override Widget build(BuildContext context) => Padding(padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [_ReliabilityDot(client.reliability), const SizedBox(width: 8), Expanded(child: Text(client.displayName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)))]),
      const SizedBox(height: 3), Text(client.reliability.label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: client.reliability.color)),
      const SizedBox(height: 10),
      InkWell(onTap: () => PhoneHelper.dial(context, client.phone), child: Container(padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: const Color(0xFF8E8E93).withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
        child: Row(children: [const Icon(Icons.call, color: Color(0xFF007AFF), size: 18), const SizedBox(width: 8), Text(client.phone, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF007AFF)))]))),
      const SizedBox(height: 10),
      Flexible(child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('История визитов', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)), const SizedBox(height: 4),
        if (visits.isEmpty) const Text('Нет визитов', style: TextStyle(fontSize: 12, color: Color(0xFF8E8E93)))
        else ...visits.map((v) => Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [
          Text(DateFormat('dd.MM.yy • HH:mm').format(v.dateTime), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(width: 8), Expanded(child: Text(v.treatmentNote.isEmpty ? '—' : v.treatmentNote, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
          Text(v.archiveStatus == ArchiveStatus.noShow ? '—' : v.masterAmount.toStringAsFixed(0), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: v.archiveStatus == ArchiveStatus.noShow ? const Color(0xFFFF2D55) : const Color(0xFF34C759)))]))),
      ]))),
      const SizedBox(height: 12),
      FilledButton.icon(onPressed: () => Navigator.pop(context, 'dossier'),
        style: FilledButton.styleFrom(backgroundColor: const Color(0xFF5E5CE6), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        icon: Icon(dossier == null ? Icons.auto_awesome : Icons.edit_document, size: 18), label: Text(dossier == null ? 'Перевести в досье' : 'Открыть досье')),
      const SizedBox(height: 6),
      OutlinedButton.icon(onPressed: () => Navigator.pop(context, 'block'),
        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 11), foregroundColor: const Color(0xFFFF2D55), side: const BorderSide(color: Color(0xFFFF2D55)), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        icon: Icon(client.isBlocked ? Icons.lock_open : Icons.block, size: 18), label: Text(client.isBlocked ? 'Убрать из чёрного списка' : 'В чёрный список')),
    ]));
}

class _DossierEditorSheet extends StatefulWidget {
  final String phoneKey; final String name; final String phone; final ClientDossier? initial;
  const _DossierEditorSheet({required this.phoneKey, required this.name, required this.phone, this.initial});
  @override State<_DossierEditorSheet> createState() => _DossierEditorSheetState();
}

class _DossierEditorSheetState extends State<_DossierEditorSheet> {
  late final TextEditingController _nameCtrl; late final TextEditingController _formulaCtrl;
  late final TextEditingController _notesCtrl; late final TextEditingController _prefsCtrl; late final TextEditingController _tagsCtrl;
  @override void initState() { super.initState(); final d = widget.initial;
    _nameCtrl = TextEditingController(text: d?.name ?? widget.name); _formulaCtrl = TextEditingController(text: d?.formula ?? '');
    _notesCtrl = TextEditingController(text: d?.notes ?? ''); _prefsCtrl = TextEditingController(text: d?.preferences ?? '');
    _tagsCtrl = TextEditingController(text: d?.tags.join(', ') ?? ''); }
  @override void dispose() { _nameCtrl.dispose(); _formulaCtrl.dispose(); _notesCtrl.dispose(); _prefsCtrl.dispose(); _tagsCtrl.dispose(); super.dispose(); }
  InputDecoration _dec(String l) => InputDecoration(labelText: l, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)));
  @override Widget build(BuildContext context) => Padding(padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
    child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Досье клиента', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)), const SizedBox(height: 10),
      TextField(controller: _nameCtrl, decoration: _dec('Имя')), const SizedBox(height: 8),
      TextField(controller: _formulaCtrl, maxLines: 3, decoration: _dec('Формула ногтей')), const SizedBox(height: 8),
      TextField(controller: _notesCtrl, maxLines: 3, decoration: _dec('Заметки')), const SizedBox(height: 8),
      TextField(controller: _prefsCtrl, maxLines: 2, decoration: _dec('Предпочтения')), const SizedBox(height: 8),
      TextField(controller: _tagsCtrl, decoration: _dec('Теги через запятую')), const SizedBox(height: 12),
      FilledButton(onPressed: () { final tags = _tagsCtrl.text.split(',').map((t) => t.trim()).where((t) => t.isNotEmpty).toList();
        Navigator.pop(context, ClientDossier(phoneKey: widget.phoneKey, name: _nameCtrl.text.trim(), phone: widget.phone, formula: _formulaCtrl.text.trim(), notes: _notesCtrl.text.trim(), preferences: _prefsCtrl.text.trim(), tags: tags));
      }, style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13), backgroundColor: const Color(0xFFFF2D55), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        child: const Text('Сохранить досье', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
    ])));
}

class _SettingsSheet extends StatefulWidget {
  final AppSettings settings;
  const _SettingsSheet({required this.settings});
  @override State<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<_SettingsSheet> {
  late double _percent; late bool _darkMode;
  @override void initState() { super.initState(); _percent = widget.settings.salonPercent; _darkMode = widget.settings.darkMode; }
  @override Widget build(BuildContext context) => Padding(padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Настройки', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)), const SizedBox(height: 8),
      SwitchListTile.adaptive(contentPadding: EdgeInsets.zero, activeTrackColor: const Color(0xFFFF2D55), title: const Text('Тёмная тема'), value: _darkMode, onChanged: (v) { setState(() => _darkMode = v); ManicureNotebookApp.of(context)?.setDarkMode(v); }),
      const SizedBox(height: 4), Text('Процент салона: ${_percent.toStringAsFixed(0)}% (тебе ${(100 - _percent).toStringAsFixed(0)}%)', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      Slider(value: _percent, min: 0, max: 70, divisions: 14, activeColor: const Color(0xFFFF2D55), onChanged: (v) => setState(() => _percent = v)),
      const SizedBox(height: 4),
      OutlinedButton.icon(onPressed: () => NotificationService.triggerAlarmNow(context), icon: const Icon(Icons.notifications_active_outlined, size: 18), label: const Text('Проверить будильник')),
      const SizedBox(height: 6),
      OutlinedButton.icon(onPressed: () async { await showModalBottomSheet<void>(context: context, isScrollControlled: true, backgroundColor: Theme.of(context).colorScheme.surface, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))), builder: (_) => const _InstructionsSheet()); },
        icon: const Icon(Icons.help_outline, size: 18), label: const Text('Инструкция')),
      const SizedBox(height: 10),
      FilledButton(onPressed: () => Navigator.pop(context, AppSettings(salonPercent: _percent, darkMode: _darkMode)),
        style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13), backgroundColor: const Color(0xFFFF2D55), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        child: const Text('Сохранить', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
    ]));
}

class _InstructionsSheet extends StatelessWidget {
  const _InstructionsSheet();
  Widget _b(String t, String d) => Padding(padding: const EdgeInsets.only(bottom: 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)), const SizedBox(height: 3), Text(d, style: const TextStyle(fontSize: 12, height: 1.45))]));
  @override Widget build(BuildContext context) => Padding(padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Инструкция', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)), const SizedBox(height: 10),
      Flexible(child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _b('📅 Записи', 'Кнопка «+ Запись» — ручное создание. Нажатие на запись открывает подробности.'),
        _b('🤖 ИИ-помощник', 'Вставь переписку с клиентом из любого мессенджера. ИИ сам вытащит имя, дату, время, процедуру и цену — и создаст запись. Работает через Google Gemini (бесплатно).'),
        _b('👥 Клиенты', 'Три вкладки: «История» — клиенты из записей, «Досье» — карточки с формулой ногтей, «Контакты» — синхронизация с телефонной книгой. Сердечко = избранное (вверху списка).'),
        _b('⏰ Будильник', 'Включи тумблер у записи. Сигнал сработает даже если приложение свёрнуто.'),
        _b('💰 Кошелёк', 'Чистая прибыль считается автоматически. Ручная правка защищена личным паролем — придумай его при первом редактировании.'),
        _b('🚫 Блок', 'Чёрный список. Клиент остаётся в истории, но отдельно.'),
        _b('🗄 Архив', 'Выполненные и удалённые записи. «Не пришёл» не учитывается в деньгах.'),
        _b('⚙️ Тема', 'Солнышко/луна в шапке — переключение темы.'),
      ]))),
      const SizedBox(height: 8),
      FilledButton(onPressed: () => Navigator.pop(context), style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13), backgroundColor: const Color(0xFFFF2D55), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        child: const Text('Понятно', style: TextStyle(fontWeight: FontWeight.w700))),
    ]));
}

class _CreateBookingSheet extends StatefulWidget {
  final AppSettings settings; final BookingItem? preset;
  const _CreateBookingSheet({required this.settings, this.preset});
  @override State<_CreateBookingSheet> createState() => _CreateBookingSheetState();
}

class _CreateBookingSheetState extends State<_CreateBookingSheet> {
  late DateTime _date; late TimeOfDay _time;
  late final TextEditingController _nameCtrl; late final TextEditingController _phoneCtrl;
  late final TextEditingController _infoCtrl; late final TextEditingController _noteCtrl; late final TextEditingController _priceCtrl;
  bool _alarm = false; AlarmMode _alarmMode = AlarmMode.before20Min; late TimeOfDay _customTime;

  @override void initState() { super.initState(); final p = widget.preset;
    if (p != null) { _date = DateTime(p.dateTime.year, p.dateTime.month, p.dateTime.day); _time = TimeOfDay(hour: p.dateTime.hour, minute: p.dateTime.minute);
      _nameCtrl = TextEditingController(text: p.clientName); _phoneCtrl = TextEditingController(text: p.phone);
      _infoCtrl = TextEditingController(text: p.clientInfo); _noteCtrl = TextEditingController(text: p.treatmentNote);
      _priceCtrl = TextEditingController(text: p.fullPrice > 0 ? p.fullPrice.toStringAsFixed(0) : '');
    } else { final h = DateTime.now().add(const Duration(hours: 1)); _date = DateTime(h.year, h.month, h.day); _time = TimeOfDay(hour: h.hour, minute: h.minute);
      _nameCtrl = TextEditingController(); _phoneCtrl = TextEditingController(); _infoCtrl = TextEditingController(); _noteCtrl = TextEditingController(); _priceCtrl = TextEditingController(); }
    _customTime = TimeOfDay(hour: _time.hour, minute: _time.minute); }
  @override void dispose() { _nameCtrl.dispose(); _phoneCtrl.dispose(); _infoCtrl.dispose(); _noteCtrl.dispose(); _priceCtrl.dispose(); super.dispose(); }
  double get _price { final c = _priceCtrl.text.replaceAll(',', '.').trim(); return double.tryParse(c) ?? 0.0; }

  @override Widget build(BuildContext context) {
    final bi = MediaQuery.of(context).viewInsets.bottom;
    return Padding(padding: EdgeInsets.fromLTRB(20, 18, 20, bi + 20),
      child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Новая запись', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)), const SizedBox(height: 12),
        Row(children: [Expanded(child: OutlinedButton.icon(onPressed: () async { final p = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime.now().subtract(const Duration(days: 1)), lastDate: DateTime.now().add(const Duration(days: 365))); if (p != null) setState(() => _date = p); },
          icon: const Icon(Icons.calendar_today, size: 14), label: Text(DateFormat('dd.MM.yyyy').format(_date), style: const TextStyle(fontSize: 12)))),
          const SizedBox(width: 8),
          Expanded(child: OutlinedButton.icon(onPressed: () async { final p = await showTimePicker(context: context, initialTime: _time); if (p != null) setState(() => _time = p); },
            icon: const Icon(Icons.access_time, size: 14), label: Text(_time.format(context), style: const TextStyle(fontSize: 12))))]),
        const SizedBox(height: 8),
        TextField(controller: _nameCtrl, decoration: InputDecoration(labelText: 'Имя клиента', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))), const SizedBox(height: 8),
        TextField(controller: _phoneCtrl, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: 'Телефон', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))), const SizedBox(height: 8),
        TextField(controller: _infoCtrl, maxLines: 2, decoration: InputDecoration(labelText: 'О клиенте', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))), const SizedBox(height: 8),
        TextField(controller: _noteCtrl, maxLines: 2, decoration: InputDecoration(labelText: 'Что делаем', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))), const SizedBox(height: 8),
        TextField(controller: _priceCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: 'Полная цена', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))), const SizedBox(height: 8),
        AnimatedContainer(duration: const Duration(milliseconds: 200), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: const Color(0xFFFF2D55).withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
          child: Text('Чистая (−${widget.settings.salonPercent.toStringAsFixed(0)}%): ${(_price * widget.settings.masterFactor).toStringAsFixed(0)}',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFFFF2D55)))),
        const SizedBox(height: 6),
        SwitchListTile.adaptive(contentPadding: EdgeInsets.zero, activeTrackColor: const Color(0xFFFF2D55), title: const Text('Будильник', style: TextStyle(fontSize: 14)), value: _alarm, onChanged: (v) => setState(() => _alarm = v)),
        if (_alarm) Wrap(spacing: 6, runSpacing: 6, children: AlarmMode.values.map((m) {
          final sel = _alarmMode == m;
          return ChoiceChip(label: Text(m == AlarmMode.customTime ? 'Своё (${_customTime.format(context)})' : m.label, style: const TextStyle(fontSize: 11)),
            selected: sel, selectedColor: const Color(0xFFFF2D55), labelStyle: TextStyle(color: sel ? Colors.white : null, fontSize: 11),
            onSelected: (_) async { if (m == AlarmMode.customTime) { final p = await showTimePicker(context: context, initialTime: _customTime); if (p != null) setState(() { _customTime = p; _alarmMode = m; }); } else setState(() => _alarmMode = m); });
        }).toList()),
        const SizedBox(height: 10),
        FilledButton(onPressed: () {
          final name = _nameCtrl.text.trim(); if (name.isEmpty || _price <= 0) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Укажи имя и цену'))); return; }
          final dt = DateTime(_date.year, _date.month, _date.day, _time.hour, _time.minute);
          final cd = DateTime(_date.year, _date.month, _date.day, _customTime.hour, _customTime.minute);
          Navigator.pop(context, BookingItem(id: DateTime.now().microsecondsSinceEpoch.toString(), dateTime: dt, clientName: name, phone: _phoneCtrl.text.trim(),
            clientInfo: _infoCtrl.text.trim(), treatmentNote: _noteCtrl.text.trim(), fullPrice: _price, masterAmount: _price * widget.settings.masterFactor,
            alarmEnabled: _alarm, alarmMode: _alarmMode, customAlarmTime: cd));
        }, style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13), backgroundColor: const Color(0xFFFF2D55), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
          child: const Text('Сохранить запись', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
      ])));
  }
}
