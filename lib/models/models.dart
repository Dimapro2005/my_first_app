import 'package:flutter/material.dart';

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
  }) => BookingItem(
    id: id ?? this.id, dateTime: dateTime ?? this.dateTime,
    clientName: clientName ?? this.clientName, phone: phone ?? this.phone,
    clientInfo: clientInfo ?? this.clientInfo, treatmentNote: treatmentNote ?? this.treatmentNote,
    fullPrice: fullPrice ?? this.fullPrice, masterAmount: masterAmount ?? this.masterAmount,
    alarmEnabled: alarmEnabled ?? this.alarmEnabled, alarmMode: alarmMode ?? this.alarmMode,
    customAlarmTime: customAlarmTime ?? this.customAlarmTime,
    alarmFired: alarmFired ?? this.alarmFired, isArchived: isArchived ?? this.isArchived,
    archiveStatus: archiveStatus ?? this.archiveStatus, paidToBalance: paidToBalance ?? this.paidToBalance,
  );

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
  Map<String, dynamic> toJson() => {
    'phoneKey': phoneKey, 'name': name, 'phone': phone,
    'formula': formula, 'notes': notes, 'preferences': preferences, 'tags': tags,
  };
  factory ClientDossier.fromJson(Map<String, dynamic> json) => ClientDossier(
    phoneKey: (json['phoneKey'] as String?) ?? '',
    name: (json['name'] as String?) ?? '',
    phone: (json['phone'] as String?) ?? '',
    formula: (json['formula'] as String?) ?? '',
    notes: (json['notes'] as String?) ?? '',
    preferences: (json['preferences'] as String?) ?? '',
    tags: (json['tags'] as List?)?.map((e) => e.toString()).toList() ?? [],
  );
}

class WalletPoint {
  final DateTime time;
  final double balance;
  final String label;
  const WalletPoint({required this.time, required this.balance, this.label = ''});
  Map<String, dynamic> toJson() => {'time': time.toIso8601String(), 'balance': balance, 'label': label};
  factory WalletPoint.fromJson(Map<String, dynamic> json) => WalletPoint(
    time: DateTime.tryParse((json['time'] as String?) ?? '') ?? DateTime.now(),
    balance: (json['balance'] as num?)?.toDouble() ?? 0.0,
    label: (json['label'] as String?) ?? '',
  );
}

class AppSettings {
  final double salonPercent;
  final bool darkMode;
  const AppSettings({this.salonPercent = 40.0, this.darkMode = false});
  double get masterFactor => ((100.0 - salonPercent).clamp(0.0, 100.0)) / 100.0;
  AppSettings copyWith({double? salonPercent, bool? darkMode}) => AppSettings(
    salonPercent: salonPercent ?? this.salonPercent, darkMode: darkMode ?? this.darkMode);
  Map<String, dynamic> toJson() => {'salonPercent': salonPercent, 'darkMode': darkMode};
  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
    salonPercent: ((json['salonPercent'] as num?)?.toDouble() ?? 40.0).clamp(0.0, 90.0),
    darkMode: (json['darkMode'] as bool?) ?? false,
  );
}
