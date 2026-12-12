import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/models.dart';
import '../ai/engine.dart';
import '../ai/ocr.dart';

class _Msg {
  final String text;
  final bool user;
  _Msg(this.text, {this.user = false});
}

class AiChatScreen extends StatefulWidget {
  final Future<bool> Function(BookingItem) onSave;
  final double masterFactor;
  const AiChatScreen({super.key, required this.onSave, required this.masterFactor});
  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends State<AiChatScreen> {
  final _engine = DisneyEngine();
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  final List<_Msg> _msgs = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _msgs.add(_Msg('Привет! Я офлайн-помощник. Кинь переписку с клиентом или скриншот — соберу запись. Нажми «Как это работает?» если что.'));
  }

  @override
  void dispose() { _ctrl.dispose(); _scroll.dispose(); super.dispose(); }

  void _add(_Msg m) {
    setState(() => _msgs.add(m));
    Future.delayed(const Duration(milliseconds: 60), () {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Future<void> _send([String? forced]) async {
    final text = (forced ?? _ctrl.text).trim();
    if (text.isEmpty || _busy) return;
    _ctrl.clear();
    _add(_Msg(text, user: true));
    setState(() => _busy = true);
    await Future.delayed(const Duration(milliseconds: 250));
    final reply = _engine.feed(text);
    _add(_Msg(reply.text));
    if (reply.save) {
      final draft = _engine.draft(widget.masterFactor);
      final saved = await widget.onSave(draft);
      if (!mounted) return;
      _engine.reset();
      setState(() => _msgs.clear());
      _add(_Msg(saved ? '✅ Запись создана! Чат очищен, как ты и хотел. Кидай следующую переписку.' : 'Окно закрылось без сохранения. Данные остались — скажи «сохранить» ещё раз или «отмена».'));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _photo() async {
    if (_busy) return;
    final files = await ScreenshotReader.pick();
    if (files.isEmpty) return;
    setState(() => _busy = true);
    _add(_Msg('📷 Читаю ${files.length} скриншот(ов)…', user: true));
    final text = await ScreenshotReader.read(files, (d, t) {
      if (mounted) setState(() {});
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (text.isEmpty) {
      _add(_Msg('Не нашёл текста на скриншотах. Попробуй более чёткие фото или вставь текст вручную.'));
      return;
    }
    _add(_Msg('📷 Текст со скриншота:\n$text', user: true));
    final reply = _engine.feed(text);
    _add(_Msg(reply.text));
    if (reply.save) {
      final saved = await widget.onSave(_engine.draft(widget.masterFactor));
      if (!mounted) return;
      _engine.reset();
      setState(() => _msgs.clear());
      _add(_Msg(saved ? '✅ Запись создана! Чат очищен.' : 'Не сохранено. Скажи «сохранить» или «отмена».'));
    }
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    if (d?.text != null && mounted) setState(() => _ctrl.text = d!.text!);
  }

  @override
  Widget build(BuildContext context) {
    return Column(key: const ValueKey('tab_ai'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const _ChatTitle(),
      const SizedBox(height: 8),
      Container(
        height: 340,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(18)),
        child: ListView.builder(
          controller: _scroll,
          itemCount: _msgs.length,
          itemBuilder: (_, i) {
            final m = _msgs[i];
            return TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1), duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic,
              builder: (_, v, child) => Opacity(opacity: v,
                child: Transform.translate(offset: Offset(0, (1 - v) * 10), child: child)),
              child: Align(
                alignment: m.user ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  constraints: const BoxConstraints(maxWidth: 280),
                  decoration: BoxDecoration(
                    color: m.user ? const Color(0xFFFF2D55) : const Color(0xFF5E5CE6).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(m.text, style: TextStyle(fontSize: 13, height: 1.4, color: m.user ? Colors.white : null)),
                ),
              ),
            );
          },
        ),
      ),
      const SizedBox(height: 10),
      Wrap(spacing: 6, runSpacing: 6, children: [
        ActionChip(label: const Text('Записать клиента', style: TextStyle(fontSize: 12)), onPressed: () => _send('записать клиента')),
        ActionChip(label: const Text('Как это работает?', style: TextStyle(fontSize: 12)), onPressed: () => _send('как это работает')),
        ActionChip(label: const Text('Сохранить', style: TextStyle(fontSize: 12)), onPressed: () => _send('сохранить')),
        ActionChip(label: const Text('Отмена', style: TextStyle(fontSize: 12)), onPressed: () => _send('отмена')),
      ]),
      const SizedBox(height: 10),
      TextField(controller: _ctrl, maxLines: 4, minLines: 1,
        decoration: InputDecoration(hintText: 'Вставь переписку с клиентом…',
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          filled: true, fillColor: Theme.of(context).colorScheme.surface)),
      const SizedBox(height: 10),
      Row(children: [
        IconButton(onPressed: _photo, tooltip: 'Скриншоты (до 10)', icon: const Icon(Icons.photo_library_outlined, color: Color(0xFF5E5CE6))),
        IconButton(onPressed: _paste, tooltip: 'Вставить', icon: const Icon(Icons.content_paste, color: Color(0xFF5E5CE6))),
        Expanded(child: FilledButton.icon(
          onPressed: _busy ? null : () => _send(),
          icon: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.send_rounded, size: 18),
          label: Text(_busy ? 'Думаю…' : 'Отправить'),
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF5E5CE6), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 13), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))))),
      ]),
    ]);
  }
}

class _ChatTitle extends StatelessWidget {
  const _ChatTitle();
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    const Text('ИИ-помощник (офлайн)', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
    const SizedBox(height: 3),
    Text('Disney-система: триггеры + состояния + правила. Без интернета и API.',
      style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6))),
  ]);
}
