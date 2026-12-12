import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import '../main.dart';
import '../models/models.dart';
import '../services/services.dart';
import '../widgets/widgets.dart';

class MasterHomeScreen extends StatefulWidget {
  const MasterHomeScreen({super.key});
  @override
  State<MasterHomeScreen> createState() => _MasterHomeScreenState();
}

class _MasterHomeScreenState extends State<MasterHomeScreen> with WidgetsBindingObserver {
  int _tab = 0;
  int _sub = 0;
  String _dq = '';
  String _cq = '';
  bool _loading = true;
  List<BookingItem> _bookings = [];
  double _wallet = 0.0;
  List<WalletPoint> _wHist = [];
  AppSettings _settings = const AppSettings();
  Set<String> _blocked = {};
  Map<String, ClientDossier> _dossiers = {};
  List<Contact> _phoneContacts = [];
  Set<String> _favorites = {};
  bool _contactsLoaded = false;
  bool _contactsDenied = false;
  String? _contactsError;

  @override
  void initState() { super.initState(); WidgetsBinding.instance.addObserver(this); _sync(initial: true); }
  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); super.dispose(); }
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _sync(initial: false);
      if (_contactsDenied || !_contactsLoaded) _loadContacts();
    }
  }

  Future<void> _loadContacts() async {
    if (_contactsLoaded) return;
    if (mounted) setState(() { _contactsError = null; });
    try {
      final status = await Permission.contacts.request();
      if (!status.isGranted) {
        if (mounted) setState(() { _contactsDenied = true; _contactsLoaded = false; });
        return;
      }
      final contacts = await FlutterContacts.getContacts(withProperties: true, withPhoto: false);
      final favorites = await AppStorage.loadFavoriteContacts();
      if (mounted) setState(() {
        _phoneContacts = contacts; _favorites = favorites;
        _contactsLoaded = true; _contactsDenied = false; _contactsError = null;
      });
    } catch (e) {
      if (mounted) setState(() { _contactsError = e.toString(); _contactsLoaded = false; });
    }
  }

  Future<void> _toggleFavorite(String id) async {
    final next = Set<String>.from(_favorites);
    if (next.contains(id)) next.remove(id); else next.add(id);
    await AppStorage.saveFavoriteContacts(next);
    if (mounted) setState(() => _favorites = next);
  }

  Future<void> _openSettings() async {
    await openAppSettings();
  }

  Future<void> _sync({required bool initial}) async {
    final list = await AppStorage.loadBookings();
    var wallet = await AppStorage.loadWalletBalance();
    final hist = await AppStorage.loadWalletHistory();
    final sett = await AppStorage.loadSettings();
    final blocked = await AppStorage.loadBlockedPhones();
    final doss = await AppStorage.loadDossiers();
    if (initial && mounted) {
      ManicureNotebookApp.of(context)?.setDarkMode(sett.darkMode);
      _wHist = hist.isEmpty ? [WalletPoint(time: DateTime.now(), balance: wallet, label: 'Старт')] : hist;
    }
    final now = DateTime.now();
    bool changed = false, wChanged = false;
    final next = <BookingItem>[];
    final alarms = <BookingItem>[];
    for (final item in list) {
      var c = item;
      final a = c.effectiveAlarmTime;
      if (!c.isArchived && c.alarmEnabled && !c.alarmFired && a != null && !a.isAfter(now) && now.difference(a) <= const Duration(minutes: 15)) {
        c = c.copyWith(alarmFired: true); changed = true; alarms.add(c);
      }
      if (!c.isArchived && !c.dateTime.isAfter(now)) {
        await NotificationService.cancel(c.id);
        if (!c.paidToBalance) { wallet += c.masterAmount; wChanged = true; }
        c = c.copyWith(isArchived: true, archiveStatus: ArchiveStatus.completed, paidToBalance: true, alarmEnabled: false);
        changed = true;
      }
      next.add(c);
    }
    if (changed || initial) { await AppStorage.saveBookings(next); await AppStorage.saveWalletBalance(wallet); }
    if (wChanged) {
      final np = [..._wHist, WalletPoint(time: DateTime.now(), balance: wallet, label: 'Автозавершение')];
      final t = np.length > 60 ? np.sublist(np.length - 60) : np;
      await AppStorage.saveWalletHistory(t);
      if (mounted) setState(() => _wHist = t);
    }
    if (!mounted) return;
    setState(() { _bookings = next; _wallet = wallet; _settings = sett; _blocked = blocked; _dossiers = doss; _loading = false; });
    for (final al in alarms) {
      if (!mounted) break;
      await NotificationService.triggerAlarmNow(context, title: 'Будильник • ${al.clientName}',
        body: al.treatmentNote.isNotEmpty ? '${al.treatmentNote} • ${_fmt(al.dateTime)}' : 'Запись в ${_fmt(al.dateTime)}');
    }
  }

  String _fmt(DateTime d) { final h = d.hour.toString().padLeft(2, '0'), m = d.minute.toString().padLeft(2, '0'); return '$h:$m'; }

  ReliabilityLevel _rel(List<BookingItem> items) {
    final ns = items.where((i) => i.archiveStatus == ArchiveStatus.noShow).length;
    final cn = items.where((i) => i.archiveStatus == ArchiveStatus.deletedManual).length;
    if (ns >= 2 || ns + cn >= 3) return ReliabilityLevel.red;
    if (ns == 1 || cn >= 2) return ReliabilityLevel.yellow;
    return ReliabilityLevel.green;
  }

  List<ClientProfile> _clients(List<BookingItem> all, {required bool blocked}) {
    final map = <String, List<BookingItem>>{};
    for (final b in all) { final k = normalizePhoneKey(b.phone.trim()); if (k.isEmpty) continue; map.putIfAbsent(k, () => []).add(b); }
    final r = map.entries.where((e) => _blocked.contains(e.key) == blocked).map((e) {
      final items = e.value..sort((a, b) => b.dateTime.compareTo(a.dateTime));
      final last = items.first;
      final info = items.map((i) => i.clientInfo.trim()).where((s) => s.isNotEmpty).toList();
      final counted = items.where((i) => i.archiveStatus != ArchiveStatus.noShow).toList();
      return ClientProfile(phoneKey: e.key, displayName: last.clientName, phone: last.phone.trim(),
        clientInfo: info.isNotEmpty ? info.first : '', visitsCount: counted.length,
        totalEarned: counted.fold<double>(0.0, (s, i) => s + i.masterAmount),
        lastVisit: last.dateTime, lastNote: last.treatmentNote, isBlocked: blocked,
        reliability: _rel(items), hasDossier: _dossiers.containsKey(e.key));
    }).toList();
    r.sort((a, b) => b.lastVisit.compareTo(a.lastVisit));
    return r;
  }

  List<BookingItem> _visits(ClientProfile c) => _bookings.where((b) => normalizePhoneKey(b.phone) == c.phoneKey).toList()..sort((a, b) => b.dateTime.compareTo(a.dateTime));

  Future<void> _toggleBlock(ClientProfile c) async {
    final n = Set<String>.from(_blocked);
    final add = !n.contains(c.phoneKey);
    if (add) n.add(c.phoneKey); else n.remove(c.phoneKey);
    await AppStorage.saveBlockedPhones(n);
    if (!mounted) return;
    setState(() => _blocked = n);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text(add ? '${c.displayName} в чёрном списке' : '${c.displayName} убран')));
  }

  Future<bool> createBooking({BookingItem? preset}) async {
    final c = await showModalBottomSheet<BookingItem>(context: context, isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => CreateBookingSheet(settings: _settings, preset: preset));
    if (c == null) return false;
    final now = DateTime.now();
    final passed = !c.dateTime.isAfter(now);
    final saved = c.copyWith(isArchived: passed, archiveStatus: ArchiveStatus.completed, paidToBalance: passed);
    final nl = [..._bookings, saved]..sort((a, b) => a.dateTime.compareTo(b.dateTime));
    final nw = passed ? _wallet + saved.masterAmount : _wallet;
    await AppStorage.saveBookings(nl); await AppStorage.saveWalletBalance(nw);
    if (passed) {
      final np = [..._wHist, WalletPoint(time: DateTime.now(), balance: nw, label: 'Запись: ${saved.clientName}')];
      final t = np.length > 60 ? np.sublist(np.length - 60) : np;
      await AppStorage.saveWalletHistory(t);
      if (mounted) setState(() => _wHist = t);
    } else { await NotificationService.syncBooking(saved); }
    if (!mounted) return false;
    setState(() { _bookings = nl; _wallet = nw; _tab = passed ? 6 : 0; });
    return true;
  }

  Future<void> _openDetails(BookingItem item) async {
    final a = await showModalBottomSheet<String>(context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => BookingDetailsSheet(item: item, onCall: () => PhoneHelper.dial(context, item.phone)));
    if (a == null) return;
    if (a == 'archive_manual' || a == 'no_show') {
      final ns = a == 'no_show';
      await NotificationService.cancel(item.id);
      var nw = _wallet; bool ref = false;
      final nl = _bookings.map((b) {
        if (b.id != item.id) return b;
        if (b.paidToBalance) { nw -= b.masterAmount; ref = true; }
        return b.copyWith(isArchived: true, archiveStatus: ns ? ArchiveStatus.noShow : ArchiveStatus.deletedManual, alarmEnabled: false, paidToBalance: false);
      }).toList();
      await AppStorage.saveBookings(nl); await AppStorage.saveWalletBalance(nw);
      if (ref) {
        final np = [..._wHist, WalletPoint(time: DateTime.now(), balance: nw, label: ns ? 'Не пришёл: ${item.clientName}' : 'Снятие за удалённую')];
        final t = np.length > 60 ? np.sublist(np.length - 60) : np;
        await AppStorage.saveWalletHistory(t);
        if (mounted) setState(() => _wHist = t);
      }
      if (!mounted) return; setState(() { _bookings = nl; _wallet = nw; });
    }
  }

  Future<void> _update(BookingItem u) async {
    final nl = _bookings.map((b) => b.id == u.id ? u : b).toList();
    await AppStorage.saveBookings(nl); await NotificationService.syncBooking(u);
    if (!mounted) return; setState(() => _bookings = nl);
  }

  Future<void> _pickCustom(BookingItem item) async {
    final base = item.customAlarmTime ?? item.dateTime.subtract(const Duration(minutes: 20));
    final p = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(base));
    if (p == null) return;
    final c = DateTime(item.dateTime.year, item.dateTime.month, item.dateTime.day, p.hour, p.minute);
    await _update(item.copyWith(alarmEnabled: true, alarmMode: AlarmMode.customTime, customAlarmTime: c, alarmFired: false));
  }

  Future<void> _openMenu(ClientProfile c) async {
    final a = await showModalBottomSheet<String>(context: context, isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => ClientMenuSheet(client: c, visits: _visits(c), dossier: _dossiers[c.phoneKey]));
    if (a == null) return;
    if (a == 'block') await _toggleBlock(c);
    else if (a == 'dossier') await _openDossier(c);
  }

  Future<void> _openDossier(ClientProfile c, {ClientDossier? existing}) async {
    final s = await showModalBottomSheet<ClientDossier>(context: context, isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => DossierEditorSheet(phoneKey: c.phoneKey, name: c.displayName, phone: c.phone, initial: existing ?? _dossiers[c.phoneKey]));
    if (s == null) return;
    final n = Map<String, ClientDossier>.from(_dossiers); n[s.phoneKey] = s;
    await AppStorage.saveDossiers(n);
    if (!mounted) return; setState(() => _dossiers = n);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text('Досье «${s.name}» сохранено')));
  }

  Future<void> _editWallet() async {
    final pin = await AppStorage.loadWalletPin();
    final pc = TextEditingController(), ac = TextEditingController(text: _wallet.toStringAsFixed(0)), nc = TextEditingController();
    final r = await showDialog<double>(context: context, builder: (ctx) {
      String? err;
      return StatefulBuilder(builder: (ctx, ss) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Редактировать кошелёк'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (pin != null && pin.isNotEmpty) ...[
            TextField(controller: pc, keyboardType: TextInputType.number, obscureText: true,
              decoration: InputDecoration(labelText: 'Введи пароль', errorText: err, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)))),
            const SizedBox(height: 12)],
          TextField(controller: ac, keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Новая сумма', border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)))),
          const SizedBox(height: 12),
          TextField(controller: nc, keyboardType: TextInputType.number, obscureText: true,
            decoration: InputDecoration(labelText: pin == null || pin.isEmpty ? 'Придумай пароль (4 цифры)' : 'Новый пароль (пусто = без изменений)', border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)))),
          const SizedBox(height: 8),
          const Text('Пароль защищает кошелёк. Запомни его — восстановить нельзя.', style: TextStyle(fontSize: 11, color: Color(0xFF8E8E93))),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(onPressed: () {
            if (pin != null && pin.isNotEmpty && pc.text.trim() != pin) { ss(() => err = 'Неверный пароль'); return; }
            final v = double.tryParse(ac.text.replaceAll(',', '.').trim());
            if (v == null || v < 0) { ss(() => err = 'Введи корректную сумму'); return; }
            final np = nc.text.trim(); if (np.isNotEmpty) AppStorage.saveWalletPin(np);
            Navigator.pop(ctx, v);
          }, style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF2D55), foregroundColor: Colors.white), child: const Text('Сохранить')),
        ]));
    });
    if (r == null) return;
    await AppStorage.saveWalletBalance(r);
    final np = [..._wHist, WalletPoint(time: DateTime.now(), balance: r, label: 'Ручная правка')];
    final t = np.length > 60 ? np.sublist(np.length - 60) : np;
    await AppStorage.saveWalletHistory(t);
    if (!mounted) return; setState(() => _wallet = r; _wHist = t);
  }

  Future<void> _settings() async {
    final u = await showModalBottomSheet<AppSettings>(context: context, isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => SettingsSheet(settings: _settings));
    if (u == null) return;
    await AppStorage.saveSettings(u);
    ManicureNotebookApp.of(context)?.setDarkMode(u.darkMode);
    if (!mounted) return; setState(() => _settings = u);
  }

  List<Contact> _sortedContacts() {
    var f = _phoneContacts.where((c) {
      if (_cq.trim().isEmpty) return true;
      final q = _cq.toLowerCase();
      return (c.displayName ?? '').toLowerCase().contains(q) || c.phones.any((p) => p.number.contains(q));
    }).toList();
    f.sort((a, b) {
      final af = _favorites.contains(a.id), bf = _favorites.contains(b.id);
      if (af && !bf) return -1; if (!af && bf) return 1;
      return (a.displayName ?? '').compareTo(b.displayName ?? '');
    });
    return f;
  }

  Widget _contactsTab() {
    if (!_contactsLoaded && !_contactsDenied && _contactsError == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadContacts());
    }
    return Column(key: const ValueKey('tab_contacts'), children: [
      const SectionTitle(title: 'Контакты', subtitle: 'Синхронизация с телефонной книгой'),
      const SizedBox(height: 10),
      if (_contactsDenied) ...[
        const EmptyCard(text: 'Доступ к контактам не получен.\nНажми «Открыть настройки» и включи разрешение вручную.'),
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          FilledButton.icon(onPressed: () => _loadContacts(), icon: const Icon(Icons.refresh, size: 18), label: const Text('Запросить снова'),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF2D55), foregroundColor: Colors.white)),
          const SizedBox(width: 8),
          OutlinedButton.icon(onPressed: _openSettings, icon: const Icon(Icons.settings, size: 18), label: const Text('Настройки')),
        ]),
      ] else if (_contactsError != null) ...[
        EmptyCard(text: 'Ошибка загрузки:\n$_contactsError'),
        const SizedBox(height: 12),
        Center(child: FilledButton.icon(onPressed: () => _loadContacts(), icon: const Icon(Icons.refresh, size: 18), label: const Text('Повторить'),
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF2D55), foregroundColor: Colors.white))),
      ] else if (!_contactsLoaded) ...[
        const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator())),
      ] else if (_phoneContacts.isEmpty) ...[
        const EmptyCard(text: 'Телефонная книга пуста.'),
        const SizedBox(height: 12),
        Center(child: OutlinedButton.icon(onPressed: () => _loadContacts(), icon: const Icon(Icons.refresh, size: 18), label: const Text('Обновить'))),
      ] else ...[
        Row(children: [
          Expanded(child: TextField(onChanged: (v) => setState(() => _cq = v),
            decoration: InputDecoration(hintText: 'Поиск…', prefixIcon: const Icon(Icons.search), filled: true,
              fillColor: Theme.of(context).colorScheme.surface, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none)))),
          const SizedBox(width: 8),
          IconButton(onPressed: () => _loadContacts(), icon: const Icon(Icons.refresh, color: Color(0xFFFF2D55))),
        ]),
        const SizedBox(height: 12),
        ..._sortedContacts().take(200).map((c) => ContactCard(contact: c, isFavorite: _favorites.contains(c.id),
          onToggleFavorite: () => _toggleFavorite(c.id),
          onCall: () => PhoneHelper.dial(context, c.phones.isNotEmpty ? c.phones.first.number : ''),
          onAddBooking: () => createBooking(preset: BookingItem(id: '', dateTime: DateTime.now().add(const Duration(hours: 1)),
            clientName: c.displayName ?? 'Клиент', phone: c.phones.isNotEmpty ? c.phones.first.number : '', fullPrice: 0, masterAmount: 0)))),
      ],
    ]);
  }

  Widget _clientsTab(List<ClientProfile> ac) {
    final dossiers = _dossiers.values.toList()..sort((a, b) => b.name.compareTo(a.name));
    final fd = _dq.trim().isEmpty ? dossiers : dossiers.where((d) {
      final q = _dq.toLowerCase();
      final v = _bookings.where((b) => normalizePhoneKey(b.phone) == d.phoneKey).map((b) => '${b.treatmentNote} ${b.clientName}').join(' ').toLowerCase();
      return '${d.name} ${d.formula} ${d.notes} ${d.preferences} ${d.tags.join(' ')} $v'.toLowerCase().contains(q);
    }).toList();
    return Column(key: const ValueKey('t2'), children: [
      const SectionTitle(title: 'Клиенты', subtitle: 'История, досье и контакты'),
      const SizedBox(height: 10),
      SegmentedButton<int>(segments: const [
        ButtonSegment(value: 0, label: Text('История', style: TextStyle(fontSize: 12))),
        ButtonSegment(value: 1, label: Text('Досье', style: TextStyle(fontSize: 12))),
        ButtonSegment(value: 2, label: Text('Контакты', style: TextStyle(fontSize: 12))),
      ], selected: {_sub}, onSelectionChanged: (s) => setState(() { _sub = s.first; _dq = ''; _cq = ''; })),
      const SizedBox(height: 12),
      if (_sub == 0) ...[
        if (ac.isEmpty) const EmptyCard(text: 'Нет клиентов с номером.')
        else ...ac.asMap().entries.map((e) => AnimatedEntry(index: e.key, child: ClientCard(client: e.value, onOpen: () => _openMenu(e.value), onCall: () => PhoneHelper.dial(context, e.value.phone)))),
      ] else if (_sub == 1) ...[
        TextField(onChanged: (v) => setState(() => _dq = v),
          decoration: InputDecoration(hintText: 'Поиск по досье…', prefixIcon: const Icon(Icons.search), filled: true, fillColor: Theme.of(context).colorScheme.surface, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none))),
        const SizedBox(height: 12),
        if (fd.isEmpty) const EmptyCard(text: 'Досье пока нет.')
        else ...fd.asMap().entries.map((e) => AnimatedEntry(index: e.key, child: DossierCard(dossier: e.value,
          visits: _bookings.where((b) => normalizePhoneKey(b.phone) == e.value.phoneKey).toList(),
          onTap: () => _openDossier(ClientProfile(phoneKey: e.value.phoneKey, displayName: e.value.name, phone: e.value.phone, visitsCount: 0, totalEarned: 0, lastVisit: DateTime.now(), lastNote: '', isBlocked: false), existing: e.value)))),
      ] else _contactsTab(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final up = _bookings.where((b) => !b.isArchived).toList()..sort((a, b) => a.dateTime.compareTo(b.dateTime));
    final ar = _bookings.where((b) => b.isArchived).toList()..sort((a, b) => b.dateTime.compareTo(a.dateTime));
    final ac = _clients(_bookings, blocked: false);
    final bl = _clients(_bookings, blocked: true);
    final cc = ar.where((b) => b.archiveStatus == ArchiveStatus.completed).length;
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.transparent, surfaceTintColor: Colors.transparent, elevation: 0,
        title: const Text('Блокнот мастера', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(tooltip: _settings.darkMode ? 'Светлая' : 'Тёмная', onPressed: () async {
            final n = _settings.copyWith(darkMode: !_settings.darkMode);
            await AppStorage.saveSettings(n); ManicureNotebookApp.of(context)?.setDarkMode(n.darkMode);
            if (mounted) setState(() => _settings = n);
          }, icon: Icon(_settings.darkMode ? Icons.light_mode_outlined : Icons.dark_mode_outlined)),
          IconButton(tooltip: 'Настройки', onPressed: _openSettings, icon: const Icon(Icons.settings_outlined)),
        ]),
      floatingActionButton: _tab == 0 ? FloatingActionButton.extended(heroTag: 'add', onPressed: () => createBooking(),
        backgroundColor: const Color(0xFFFF2D55), foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded), label: const Text('Запись', style: TextStyle(fontWeight: FontWeight.w600))) : null,
      bottomNavigationBar: NavigationBar(selectedIndex: _tab, indicatorColor: const Color(0xFFFFE5EC),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          NavigationDestination(icon: const Icon(Icons.event_note_outlined), selectedIcon: const Icon(Icons.event_note, color: Color(0xFFFF2D55)), label: 'Записи (${up.length})'),
          const NavigationDestination(icon: Icon(Icons.alarm_outlined), selectedIcon: Icon(Icons.alarm, color: Color(0xFFFF2D55)), label: 'Будильник'),
          NavigationDestination(icon: const Icon(Icons.contacts_outlined), selectedIcon: const Icon(Icons.contacts, color: Color(0xFFFF2D55)), label: 'Клиенты (${ac.length})'),
          NavigationDestination(icon: const Icon(Icons.block_outlined), selectedIcon: const Icon(Icons.block, color: Color(0xFFFF2D55)), label: 'Блок (${bl.length})'),
          const NavigationDestination(icon: Icon(Icons.account_balance_wallet_outlined), selectedIcon: Icon(Icons.account_balance_wallet, color: Color(0xFFFF2D55)), label: 'Кошелёк'),
          NavigationDestination(icon: const Icon(Icons.history_outlined), selectedIcon: const Icon(Icons.history, color: Color(0xFFFF2D55)), label: 'Архив (${ar.length})'),
        ]),
      body: SafeArea(child: _loading ? const Center(child: CircularProgressIndicator()) : RefreshIndicator(onRefresh: () => _sync(initial: true),
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 120), children: [
          AnimatedSwitcher(duration: const Duration(milliseconds: 350), switchInCurve: Curves.easeOutCubic,
            transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween<Offset>(begin: const Offset(0.1, 0), end: Offset.zero).animate(a), child: c)),
            child: _build(up, ar, ac, bl, cc)),
        ]))),
    );
  }

  Widget _build(List<BookingItem> up, List<BookingItem> ar, List<ClientProfile> ac, List<ClientProfile> bl, int cc) {
    switch (_tab) {
      case 0: return Column(key: const ValueKey('t0'), children: [
        const SectionTitle(title: 'Предстоящие записи', subtitle: 'Нажми для подробностей'),
        const SizedBox(height: 10),
        if (up.isEmpty) const EmptyCard(text: 'Нет предстоящих записей.\nНажми «+ Запись».')
        else ...up.asMap().entries.map((e) => AnimatedEntry(index: e.key, child: ScheduleTile(item: e.value, onTap: () => _openDetails(e.value), onPhoneTap: () => PhoneHelper.dial(context, e.value.phone)))),
      ]);
      case 1: return Column(key: const ValueKey('t1'), children: [
        const SectionTitle(title: 'Будильник', subtitle: 'Включи сигнал для записи'),
        const SizedBox(height: 10),
        if (up.isEmpty) const EmptyCard(text: 'Нет записей для будильника.')
        else ...up.asMap().entries.map((e) { final b = e.value; return AnimatedEntry(index: e.key, child: AlarmCard(item: b,
          onToggle: (v) => _update(b.copyWith(alarmEnabled: v, alarmFired: false)),
          onSelect: (m) { if (m == AlarmMode.customTime) _pickCustom(b); else _update(b.copyWith(alarmEnabled: true, alarmMode: m, alarmFired: false)); },
          onPick: () => _pickCustom(b))); }),
      ]);
      case 2: return _clientsTab(ac);
      case 3: return Column(key: const ValueKey('t3'), children: [
        const SectionTitle(title: 'Чёрный список', subtitle: 'Заблокированные клиенты'),
        const SizedBox(height: 10),
        if (bl.isEmpty) const EmptyCard(text: 'Чёрный список пуст.')
        else ...bl.asMap().entries.map((e) => AnimatedEntry(index: e.key, child: ClientCard(client: e.value, onOpen: () => _openMenu(e.value), onCall: () => PhoneHelper.dial(context, e.value.phone)))),
      ]);
      case 4: return Column(key: const ValueKey('t4'), children: [
        const SectionTitle(title: 'Кошелёк', subtitle: 'Чистая прибыль мастера'),
        const SizedBox(height: 10),
        AnimatedEntry(index: 0, child: WalletCard(balance: _wallet, salonPercent: _settings.salonPercent, completedVisits: cc, history: _wHist, onEdit: _editWallet)),
      ]);
      default: return Column(key: const ValueKey('t5'), children: [
        const SectionTitle(title: 'Архив', subtitle: 'Выполненные и удалённые записи'),
        const SizedBox(height: 10),
        if (ar.isEmpty) const EmptyCard(text: 'Архив пуст.')
        else ...ar.asMap().entries.map((e) => AnimatedEntry(index: e.key, child: ScheduleTile(item: e.value, isArchive: true, onTap: () => _openDetails(e.value), onPhoneTap: () => PhoneHelper.dial(context, e.value.phone)))),
      ]);
    }
  }
}
