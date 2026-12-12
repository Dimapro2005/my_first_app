import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:intl/intl.dart';
import '../main.dart';
import '../models/models.dart';
import '../services/services.dart';

class AnimatedEntry extends StatelessWidget {
  final int index; final Widget child;
  const AnimatedEntry({super.key, required this.index, required this.child});
  @override Widget build(BuildContext context) {
    final d = (index * 40).clamp(0, 300);
    return TweenAnimationBuilder<double>(tween: Tween(begin: 0, end: 1), duration: Duration(milliseconds: 280 + d), curve: Curves.easeOutCubic,
      builder: (_, v, __) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, (1 - v) * 12), child: Transform.scale(scale: 0.96 + v * 0.04, child: child))));
  }
}

class ReliabilityDot extends StatelessWidget {
  final ReliabilityLevel level;
  const ReliabilityDot(this.level, {super.key});
  @override Widget build(BuildContext context) => Tooltip(message: level.label,
    child: Container(width: 12, height: 12, decoration: BoxDecoration(color: level.color, shape: BoxShape.circle, boxShadow: [BoxShadow(color: level.color.withValues(alpha: 0.5), blurRadius: 6)])));
}

class SectionTitle extends StatelessWidget {
  final String title, subtitle;
  const SectionTitle({super.key, required this.title, required this.subtitle});
  @override Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
    const SizedBox(height: 3), Text(subtitle, style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6))),
  ]);
}

class EmptyCard extends StatelessWidget {
  final String text;
  const EmptyCard({super.key, required this.text});
  @override Widget build(BuildContext context) => Container(padding: const EdgeInsets.all(24), decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(18)),
    child: Text(text, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.5, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6))));
}

class ScheduleTile extends StatelessWidget {
  final BookingItem item; final bool isArchive; final VoidCallback onTap, onPhoneTap;
  const ScheduleTile({super.key, required this.item, this.isArchive = false, required this.onTap, required this.onPhoneTap});
  @override Widget build(BuildContext context) {
    final ts = isArchive ? DateFormat('dd.MM.yyyy • HH:mm').format(item.dateTime) : DateFormat('dd.MM • HH:mm').format(item.dateTime);
    final al = item.effectiveAlarmTime != null ? 'Сигнал ${DateFormat('HH:mm').format(item.effectiveAlarmTime!)}' : 'Без сигнала';
    final ns = item.archiveStatus == ArchiveStatus.noShow;
    return Container(margin: const EdgeInsets.only(bottom: 8), decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(16)),
      child: ListTile(contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)), onTap: onTap,
        leading: Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(gradient: LinearGradient(colors: isArchive ? [const Color(0xFF8E8E93).withValues(alpha: 0.15), const Color(0xFF8E8E93).withValues(alpha: 0.08)] : [const Color(0xFFFFE5EC), const Color(0xFFFFC0CB)]), borderRadius: BorderRadius.circular(10)),
          child: Text(isArchive ? DateFormat('dd.MM').format(item.dateTime) : ts, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: isArchive ? const Color(0xFF8E8E93) : const Color(0xFFFF2D55)))),
        title: Text(item.clientName, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SizedBox(height: 2),
          if (item.phone.trim().isNotEmpty) InkWell(onTap: onPhoneTap, child: Text(item.phone, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF007AFF)))),
          if (item.treatmentNote.isNotEmpty) ...[const SizedBox(height: 2), Text(item.treatmentNote, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))],
          const SizedBox(height: 3),
          Text(isArchive ? ns ? '${item.archiveStatus.label} • Не учитывается' : '${item.archiveStatus.label} • ${item.masterAmount.toStringAsFixed(0)}' : '${item.masterAmount.toStringAsFixed(0)} • $al',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: ns ? const Color(0xFFFF2D55) : const Color(0xFF8E8E93)))]),
        trailing: const Icon(Icons.chevron_right, color: Color(0xFF8E8E93), size: 20)));
  }
}

class ClientCard extends StatelessWidget {
  final ClientProfile client; final VoidCallback onOpen, onCall;
  const ClientCard({super.key, required this.client, required this.onOpen, required this.onCall});
  @override Widget build(BuildContext context) => Container(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(16)),
    child: InkWell(onTap: onOpen, borderRadius: BorderRadius.circular(16), child: Row(children: [
      Stack(children: [Container(width: 42, height: 42, decoration: BoxDecoration(gradient: LinearGradient(colors: client.isBlocked ? [const Color(0xFF8E8E93).withValues(alpha: 0.18), const Color(0xFF8E8E93).withValues(alpha: 0.08)] : [const Color(0xFFFFE5EC), const Color(0xFFFFC0CB)]), borderRadius: BorderRadius.circular(12)),
        child: Center(child: Text(client.displayName.isNotEmpty ? client.displayName[0].toUpperCase() : 'К', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: client.isBlocked ? const Color(0xFF8E8E93) : const Color(0xFFFF2D55))))),
        Positioned(right: -2, bottom: -2, child: ReliabilityDot(client.reliability))]),
      const SizedBox(width: 10),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Flexible(child: Text(client.displayName, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))), if (client.hasDossier) ...[const SizedBox(width: 4), const Icon(Icons.book_rounded, size: 14, color: Color(0xFF5E5CE6))]]),
        const SizedBox(height: 2), InkWell(onTap: onCall, child: Text(client.phone, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF007AFF)))),
        const SizedBox(height: 2), Text('Визитов: ${client.visitsCount} • ${client.totalEarned.toStringAsFixed(0)}', style: const TextStyle(fontSize: 11, color: Color(0xFF8E8E93)))])),
      IconButton(onPressed: onCall, icon: const Icon(Icons.call, size: 20, color: Color(0xFF007AFF)))])));
}

class ContactCard extends StatelessWidget {
  final Contact contact; final bool isFavorite; final VoidCallback onToggleFavorite, onCall, onAddBooking;
  const ContactCard({super.key, required this.contact, required this.isFavorite, required this.onToggleFavorite, required this.onCall, required this.onAddBooking});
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

class DossierCard extends StatelessWidget {
  final ClientDossier dossier; final List<BookingItem> visits; final VoidCallback onTap;
  const DossierCard({super.key, required this.dossier, required this.visits, required this.onTap});
  @override Widget build(BuildContext context) {
    final e = visits.where((v) => v.archiveStatus != ArchiveStatus.noShow).fold<double>(0.0, (s, v) => s + v.masterAmount);
    return Container(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(16)),
      child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: Text(dossier.name.isEmpty ? 'Без имени' : dossier.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))), const Icon(Icons.chevron_right, color: Color(0xFF8E8E93), size: 20)]),
        if (dossier.formula.isNotEmpty) ...[const SizedBox(height: 3), Text('Формула: ${dossier.formula}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))],
        if (dossier.tags.isNotEmpty) ...[const SizedBox(height: 4), Wrap(spacing: 4, runSpacing: 4, children: dossier.tags.take(4).map((t) => Chip(label: Text(t, style: const TextStyle(fontSize: 10)), visualDensity: VisualDensity.compact, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap)).toList())],
        const SizedBox(height: 4), Text('Визитов: ${visits.length} • ${e.toStringAsFixed(0)}', style: const TextStyle(fontSize: 11, color: Color(0xFF8E8E93)))])));
  }
}

class AlarmCard extends StatelessWidget {
  final BookingItem item; final ValueChanged<bool> onToggle; final ValueChanged<AlarmMode> onSelect; final VoidCallback onPick;
  const AlarmCard({super.key, required this.item, required this.onToggle, required this.onSelect, required this.onPick});
  @override Widget build(BuildContext context) {
    final r = item.effectiveAlarmTime;
    return Container(margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${item.clientName} • ${DateFormat('HH:mm').format(item.dateTime)}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2), Text(r != null ? 'Сигнал в ${DateFormat('HH:mm').format(r)}' : 'Отключён', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: item.alarmEnabled ? const Color(0xFFFF2D55) : const Color(0xFF8E8E93)))])),
          Switch.adaptive(value: item.alarmEnabled, activeTrackColor: const Color(0xFFFF2D55), onChanged: onToggle)]),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: AlarmMode.values.map((m) {
          final s = item.alarmMode == m;
          return ChoiceChip(label: Text(m == AlarmMode.customTime && item.customAlarmTime != null ? 'Своё (${DateFormat('HH:mm').format(item.customAlarmTime!)})' : m.label),
            selected: s, selectedColor: const Color(0xFFFF2D55), labelStyle: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: s ? Colors.white : null), onSelected: (_) => onSelect(m));
        }).toList()),
        if (item.alarmMode == AlarmMode.customTime) ...[const SizedBox(height: 6), TextButton.icon(onPressed: onPick, icon: const Icon(Icons.schedule, size: 14), label: const Text('Изменить время', style: TextStyle(fontSize: 12)))],
      ]));
  }
}

class WalletCard extends StatelessWidget {
  final double balance, salonPercent; final int completedVisits; final List<WalletPoint> history; final VoidCallback onEdit;
  const WalletCard({super.key, required this.balance, required this.salonPercent, required this.completedVisits, required this.history, required this.onEdit});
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
          builder: (_, p, __) => CustomPaint(painter: _Chart(points: pts, progress: p)))),
      ]));
  }
}

class _Chart extends CustomPainter {
  final List<WalletPoint> points; final double progress;
  _Chart({required this.points, this.progress = 1.0});
  @override void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final v = points.map((p) => p.balance).toList();
    double mn = v.reduce(math.min), mx = v.reduce(math.max);
    if ((mx - mn).abs() < 1) { mn -= 100; mx += 100; }
    Offset pt(int i) { final x = points.length == 1 ? size.width / 2 : (i / (points.length - 1)) * size.width; final n = ((points[i].balance - mn) / (mx - mn)).clamp(0.0, 1.0); return Offset(x, 10 + (1 - n) * (size.height - 20) * progress + (1 - progress) * (size.height - 20)); }
    final l = Path(); final f = Path();
    for (int i = 0; i < points.length; i++) { final p = pt(i); if (i == 0) { l.moveTo(p.dx, p.dy); f.moveTo(p.dx, size.height); f.lineTo(p.dx, p.dy); } else { l.lineTo(p.dx, p.dy); f.lineTo(p.dx, p.dy); } }
    f.lineTo(pt(points.length - 1).dx, size.height); f.close();
    canvas.drawPath(f, Paint()..style = PaintingStyle.fill..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [const Color(0xFFFF2D55).withValues(alpha: 0.25), const Color(0xFFFF2D55).withValues(alpha: 0.0)]).createShader(Rect.fromLTWH(0, 0, size.width, size.height)));
    canvas.drawPath(l, Paint()..color = const Color(0xFFFF2D55)..strokeWidth = 2.5..style = PaintingStyle.stroke..strokeCap = StrokeCap.round);
    for (int i = 0; i < points.length; i++) canvas.drawCircle(pt(i), i == points.length - 1 ? 4 : 2.5, Paint()..color = const Color(0xFFFF2D55));
  }
  @override bool shouldRepaint(covariant _Chart o) => o.points != points || o.progress != progress;
}

class BookingDetailsSheet extends StatelessWidget {
  final BookingItem item; final VoidCallback onCall;
  const BookingDetailsSheet({super.key, required this.item, required this.onCall});
  @override Widget build(BuildContext context) {
    final hp = item.phone.trim().isNotEmpty; final ns = item.archiveStatus == ArchiveStatus.noShow;
    return Padding(padding: const EdgeInsets.fromLTRB(20, 18, 20, 24), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(item.clientName, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
      const SizedBox(height: 4), Text('Дата: ${DateFormat('dd.MM.yyyy • HH:mm').format(item.dateTime)}', style: const TextStyle(fontSize: 13, color: Color(0xFF8E8E93))),
      if (item.isArchived) ...[const SizedBox(height: 3), Text('Статус: ${item.archiveStatus.label}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))],
      const SizedBox(height: 10),
      if (hp) InkWell(onTap: onCall, child: Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: const Color(0xFF8E8E93).withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
        child: Row(children: [const Icon(Icons.call, color: Color(0xFF007AFF), size: 18), const SizedBox(width: 8), Expanded(child: Text('${item.phone} • Нажми для звонка', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF007AFF))))]))),
      if (item.clientInfo.trim().isNotEmpty) ...[const SizedBox(height: 10), Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: const Color(0xFF8E8E93).withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('О клиенте:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF8E8E93))), const SizedBox(height: 3), Text(item.clientInfo, style: const TextStyle(fontSize: 13))]))],
      const SizedBox(height: 10), Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: const Color(0xFF8E8E93).withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('Процедура:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF8E8E93))), const SizedBox(height: 3), Text(item.treatmentNote.isNotEmpty ? item.treatmentNote : 'Не указана', style: const TextStyle(fontSize: 14))])),
      const SizedBox(height: 10), Text('Полная: ${item.fullPrice.toStringAsFixed(0)}  •  Чистая: ${item.masterAmount.toStringAsFixed(0)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
      const SizedBox(height: 14),
      if (!ns) OutlinedButton.icon(onPressed: () => Navigator.pop(context, 'no_show'), style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12), foregroundColor: const Color(0xFFFF2D55), side: const BorderSide(color: Color(0xFFFF2D55)), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        icon: const Icon(Icons.person_off_outlined, size: 18), label: const Text('Клиент не пришёл', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
      if (!item.isArchived) ...[const SizedBox(height: 8), FilledButton.icon(onPressed: () => Navigator.pop(context, 'archive_manual'), style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13), backgroundColor: const Color(0xFFFF2D55), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        icon: const Icon(Icons.archive_outlined, size: 18), label: const Text('Удалить в архив', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)))],
    ]));
  }
}

class ClientMenuSheet extends StatelessWidget {
  final ClientProfile client; final List<BookingItem> visits; final ClientDossier? dossier;
  const ClientMenuSheet({super.key, required this.client, required this.visits, this.dossier});
  @override Widget build(BuildContext context) => Padding(padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [ReliabilityDot(client.reliability), const SizedBox(width: 8), Expanded(child: Text(client.displayName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)))]),
      const SizedBox(height: 3), Text(client.reliability.label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: client.reliability.color)),
      const SizedBox(height: 10),
      InkWell(onTap: () => PhoneHelper.dial(context, client.phone), child: Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: const Color(0xFF8E8E93).withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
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
      FilledButton.icon(onPressed: () => Navigator.pop(context, 'dossier'), style: FilledButton.styleFrom(backgroundColor: const Color(0xFF5E5CE6), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        icon: Icon(dossier == null ? Icons.auto_awesome : Icons.edit_document, size: 18), label: Text(dossier == null ? 'Перевести в досье' : 'Открыть досье')),
      const SizedBox(height: 6),
      OutlinedButton.icon(onPressed: () => Navigator.pop(context, 'block'), style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 11), foregroundColor: const Color(0xFFFF2D55), side: const BorderSide(color: Color(0xFFFF2D55)), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        icon: Icon(client.isBlocked ? Icons.lock_open : Icons.block, size: 18), label: Text(client.isBlocked ? 'Убрать из чёрного списка' : 'В чёрный список')),
    ]));
}

class DossierEditorSheet extends StatefulWidget {
  final String phoneKey, name, phone; final ClientDossier? initial;
  const DossierEditorSheet({super.key, required this.phoneKey, required this.name, required this.phone, this.initial});
  @override State<DossierEditorSheet> createState() => _DossierEditorSheetState();
}

class _DossierEditorSheetState extends State<DossierEditorSheet> {
  late final TextEditingController _n, _f, _o, _p, _t;
  @override void initState() { super.initState(); final d = widget.initial;
    _n = TextEditingController(text: d?.name ?? widget.name); _f = TextEditingController(text: d?.formula ?? '');
    _o = TextEditingController(text: d?.notes ?? ''); _p = TextEditingController(text: d?.preferences ?? '');
    _t = TextEditingController(text: d?.tags.join(', ') ?? ''); }
  @override void dispose() { _n.dispose(); _f.dispose(); _o.dispose(); _p.dispose(); _t.dispose(); super.dispose(); }
  InputDecoration _d(String l) => InputDecoration(labelText: l, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)));
  @override Widget build(BuildContext context) => Padding(padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
    child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Досье клиента', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)), const SizedBox(height: 10),
      TextField(controller: _n, decoration: _d('Имя')), const SizedBox(height: 8),
      TextField(controller: _f, maxLines: 3, decoration: _d('Формула ногтей')), const SizedBox(height: 8),
      TextField(controller: _o, maxLines: 3, decoration: _d('Заметки')), const SizedBox(height: 8),
      TextField(controller: _p, maxLines: 2, decoration: _d('Предпочтения')), const SizedBox(height: 8),
      TextField(controller: _t, decoration: _d('Теги через запятую')), const SizedBox(height: 12),
      FilledButton(onPressed: () {
        final tags = _t.text.split(',').map((t) => t.trim()).where((t) => t.isNotEmpty).toList();
        Navigator.pop(context, ClientDossier(phoneKey: widget.phoneKey, name: _n.text.trim(), phone: widget.phone, formula: _f.text.trim(), notes: _o.text.trim(), preferences: _p.text.trim(), tags: tags));
      }, style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13), backgroundColor: const Color(0xFFFF2D55), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        child: const Text('Сохранить досье', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
    ])));
}

class SettingsSheet extends StatefulWidget {
  final AppSettings settings;
  const SettingsSheet({super.key, required this.settings});
  @override State<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<SettingsSheet> {
  late double _p; late bool _d;
  @override void initState() { super.initState(); _p = widget.settings.salonPercent; _d = widget.settings.darkMode; }
  Widget _b(String t, String d) => Padding(padding: const EdgeInsets.only(bottom: 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)), const SizedBox(height: 3), Text(d, style: const TextStyle(fontSize: 12, height: 1.45))]));
  @override Widget build(BuildContext context) => Padding(padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Настройки', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)), const SizedBox(height: 8),
      SwitchListTile.adaptive(contentPadding: EdgeInsets.zero, activeTrackColor: const Color(0xFFFF2D55), title: const Text('Тёмная тема'), value: _d, onChanged: (v) { setState(() => _d = v); ManicureNotebookApp.of(context)?.setDarkMode(v); }),
      const SizedBox(height: 4), Text('Процент салона: ${_p.toStringAsFixed(0)}% (тебе ${(100 - _p).toStringAsFixed(0)}%)', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      Slider(value: _p, min: 0, max: 70, divisions: 14, activeColor: const Color(0xFFFF2D55), onChanged: (v) => setState(() => _p = v)),
      const SizedBox(height: 4),
      OutlinedButton.icon(onPressed: () => NotificationService.triggerAlarmNow(context), icon: const Icon(Icons.notifications_active_outlined, size: 18), label: const Text('Проверить будильник')),
      const SizedBox(height: 6),
      OutlinedButton.icon(onPressed: () async { await showModalBottomSheet<void>(context: context, isScrollControlled: true, backgroundColor: Theme.of(context).colorScheme.surface, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))), builder: (_) => Padding(padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Инструкция', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)), const SizedBox(height: 10),
          Flexible(child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _b('📅 Записи', 'Кнопка «+ Запись» — ручное создание. Нажатие на запись открывает подробности.'),
            _b('👥 Клиенты', 'История из записей, досье и контакты из телефонной книги.'),
            _b('⏰ Будильник', 'Включи тумблер у записи. Сигнал сработает даже если приложение свёрнуто.'),
            _b('💰 Кошелёк', 'Чистая прибыль считается автоматически. Ручная правка защищена личным паролем.'),
            _b('🚫 Блок', 'Чёрный список. Клиент остаётся в истории, но отдельно.'),
            _b('🗄 Архив', 'Выполненные и удалённые записи. «Не пришёл» не учитывается в деньгах.'),
          ]))),
          const SizedBox(height: 8),
          FilledButton(onPressed: () => Navigator.pop(context), style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13), backgroundColor: const Color(0xFFFF2D55), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            child: const Text('Понятно', style: TextStyle(fontWeight: FontWeight.w700))),
        ]))); },
        icon: const Icon(Icons.help_outline, size: 18), label: const Text('Инструкция')),
      const SizedBox(height: 10),
      FilledButton(onPressed: () => Navigator.pop(context, AppSettings(salonPercent: _p, darkMode: _d)),
        style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13), backgroundColor: const Color(0xFFFF2D55), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        child: const Text('Сохранить', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
    ]));
}

class CreateBookingSheet extends StatefulWidget {
  final AppSettings settings; final BookingItem? preset;
  const CreateBookingSheet({super.key, required this.settings, this.preset});
  @override State<CreateBookingSheet> createState() => _CreateBookingSheetState();
}

class _CreateBookingSheetState extends State<CreateBookingSheet> {
  late DateTime _date; late TimeOfDay _time;
  late final TextEditingController _n, _ph, _i, _no, _pr;
  bool _al = false; AlarmMode _am = AlarmMode.before20Min; late TimeOfDay _ct;

  @override void initState() { super.initState(); final p = widget.preset;
    if (p != null) { _date = DateTime(p.dateTime.year, p.dateTime.month, p.dateTime.day); _time = TimeOfDay(hour: p.dateTime.hour, minute: p.dateTime.minute);
      _n = TextEditingController(text: p.clientName); _ph = TextEditingController(text: p.phone);
      _i = TextEditingController(text: p.clientInfo); _no = TextEditingController(text: p.treatmentNote);
      _pr = TextEditingController(text: p.fullPrice > 0 ? p.fullPrice.toStringAsFixed(0) : '');
    } else { final h = DateTime.now().add(const Duration(hours: 1)); _date = DateTime(h.year, h.month, h.day); _time = TimeOfDay(hour: h.hour, minute: h.minute);
      _n = TextEditingController(); _ph = TextEditingController(); _i = TextEditingController(); _no = TextEditingController(); _pr = TextEditingController(); }
    _ct = TimeOfDay(hour: _time.hour, minute: _time.minute); }
  @override void dispose() { _n.dispose(); _ph.dispose(); _i.dispose(); _no.dispose(); _pr.dispose(); super.dispose(); }
  double get _price { final c = _pr.text.replaceAll(',', '.').trim(); return double.tryParse(c) ?? 0.0; }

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
        TextField(controller: _n, decoration: InputDecoration(labelText: 'Имя клиента', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))), const SizedBox(height: 8),
        TextField(controller: _ph, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: 'Телефон', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))), const SizedBox(height: 8),
        TextField(controller: _i, maxLines: 2, decoration: InputDecoration(labelText: 'О клиенте', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))), const SizedBox(height: 8),
        TextField(controller: _no, maxLines: 2, decoration: InputDecoration(labelText: 'Что делаем', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))), const SizedBox(height: 8),
        TextField(controller: _pr, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: 'Полная цена', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))), const SizedBox(height: 8),
        AnimatedContainer(duration: const Duration(milliseconds: 200), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: const Color(0xFFFF2D55).withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
          child: Text('Чистая (−${widget.settings.salonPercent.toStringAsFixed(0)}%): ${(_price * widget.settings.masterFactor).toStringAsFixed(0)}',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFFFF2D55)))),
        const SizedBox(height: 6),
        SwitchListTile.adaptive(contentPadding: EdgeInsets.zero, activeTrackColor: const Color(0xFFFF2D55), title: const Text('Будильник', style: TextStyle(fontSize: 14)), value: _al, onChanged: (v) => setState(() => _al = v)),
        if (_al) Wrap(spacing: 6, runSpacing: 6, children: AlarmMode.values.map((m) {
          final s = _am == m;
          return ChoiceChip(label: Text(m == AlarmMode.customTime ? 'Своё (${_ct.format(context)})' : m.label, style: const TextStyle(fontSize: 11)),
            selected: s, selectedColor: const Color(0xFFFF2D55), labelStyle: TextStyle(color: s ? Colors.white : null, fontSize: 11),
            onSelected: (_) async { if (m == AlarmMode.customTime) { final p = await showTimePicker(context: context, initialTime: _ct); if (p != null) setState(() { _ct = p; _am = m; }); } else setState(() => _am = m); });
        }).toList()),
        const SizedBox(height: 10),
        FilledButton(onPressed: () {
          final name = _n.text.trim(); if (name.isEmpty || _price <= 0) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Укажи имя и цену'))); return; }
          final dt = DateTime(_date.year, _date.month, _date.day, _time.hour, _time.minute);
          final cd = DateTime(_date.year, _date.month, _date.day, _ct.hour, _ct.minute);
          Navigator.pop(context, BookingItem(id: DateTime.now().microsecondsSinceEpoch.toString(), dateTime: dt, clientName: name, phone: _ph.text.trim(),
            clientInfo: _i.text.trim(), treatmentNote: _no.text.trim(), fullPrice: _price, masterAmount: _price * widget.settings.masterFactor,
            alarmEnabled: _al, alarmMode: _am, customAlarmTime: cd));
        }, style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13), backgroundColor: const Color(0xFFFF2D55), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
          child: const Text('Сохранить запись', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
      ])));
  }
}
