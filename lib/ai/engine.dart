import 'dart:math';
import 'package:intl/intl.dart';
import '../models/models.dart';

enum BotState { idle, greeting, collecting, help }

class Slots {
  String? name, phone, procedure, clientInfo;
  DateTime? date;
  int? hour, minute;
  double? price;
  bool get hasAny => name != null || phone != null || procedure != null || date != null || hour != null || price != null;
  bool get ready => (name != null || phone != null) && date != null && hour != null;
  void reset() { name = phone = procedure = clientInfo = null; date = null; hour = minute = null; price = null; }
  List<String> missing() {
    final m = <String>[];
    if (name == null && phone == null) m.add('имя или телефон');
    if (date == null) m.add('дата');
    if (hour == null) m.add('время');
    return m;
  }
}

class EngineReply {
  final String text;
  final bool save;
  final bool clear;
  const EngineReply(this.text, {this.save = false, this.clear = false});
}

class DisneyEngine {
  BotState state = BotState.idle;
  final Slots slots = Slots();
  final _rnd = Random();
  String _pick(List<String> v) => v[_rnd.nextInt(v.length)];

  static const _names = <String>{
    'аня','анна','нюра','настя','анастасия','даша','дарья','маша','мария','оля','ольга','катя','екатерина','катерина',
    'юля','юлия','алина','полина','вика','виктория','саша','александра','женя','евгения','таня','татьяна','лена','елена',
    'наташа','наталья','ира','ирина','света','светлана','кристина','ксюша','оксана','лера','валерия','диана','яна','лиза',
    'елизавета','софа','софия','софья','милана','мила','вероника','арина','маргарита','рита','геля','ангелина','карина',
    'лилия','люда','людмила','галя','галина','нина','надежда','люба','любовь','валя','валентина','зоя','тамара','алла',
    'инна','жанна','лариса','марина','регина','снежана','стася','таисия','тая','ульяна','уля','эля','эльвира','эмма',
    'андрей','дима','дмитрий','серёжа','сергей','макс','максим','иван','ваня','олег','игорь','коля','николай','паша',
    'павел','александр','евгений','влад','владислав','денис','артём','тема','никита','миша','михаил','рома','роман',
    'стас','станислав','тимур','глеб','егор','илья','кирилл','костя','константин','лёша','алексей','матвей','петя','пётр',
    'семён','семен','федя','фёдор','юра','юрий','ян','богдан','марк','лев','давид','руслан','рустам','артур','армен',
  };
  static const _stop = <String>{
    'привет','здравствуйте','добрый','день','вечер','утро','можно','хочу','надо','нужно','запись','запиши','спасибо',
    'пожалуйста','это','меня','зовут','цена','грн','рублей','маникюр','педикюр','снятие','френч','покрытие','дизайн',
    'наращивание','укрепление','коррекция','гель','лак','ноги','руки','ногти','свободная','окошко','время','дата',
    'сегодня','завтра','послезавтра','понедельник','вторник','среда','четверг','пятница','суббота','воскресенье',
  };
  static const _months = ['января','февраля','марта','апреля','мая','июня','июля','августа','сентября','октября','ноября','декабря'];
  static const _week = {'понедельник':1,'вторник':2,'среда':3,'среду':3,'четверг':4,'пятница':5,'пятницу':5,'суббота':6,'субботу':6,'воскресенье':7};
  static const _proc = ['маникюр','педикюр','снятие','френч','покрытие','гель-лак','наращивание','дизайн','укрепление','подпилить','коррекция'];

  void reset() { state = BotState.idle; slots.reset(); }

  EngineReply feed(String raw) {
    final low = raw.toLowerCase();
    if (RegExp(r'помощ|как работ|инструкц|что ты умеешь|help').hasMatch(low)) {
      state = BotState.help;
      return EngineReply(_pick([
        'Я работаю офлайн, без интернета. Кинь мне переписку с клиентом или скриншот — я сам вытащу имя, дату, время, процедуру и цену. Потом скажи «сохранить».',
        'Вставь текст переписки или фото скриншота. Я разберу его на поля записи и покажу, что нашёл. Не хватает чего-то — допиши. Готово — скажи «сохранить».',
        'Моя схема простая: читаю текст → нахожу данные → собираю запись → ты подтверждаешь. Никаких облаков и ключей. Жми «Записать клиента» или кидай переписку.',
      ]));
    }
    if (RegExp(r'отмен|сброс|не надо|забудь|очист').hasMatch(low)) {
      reset();
      return EngineReply(_pick([
        'Окей, сбросил. Кидай новую переписку, когда будready.',
        'Отменил. Начинаем с чистого листа — вставь текст или скриншот.',
        'Сброс готов. Жду новую запись.',
      ]).replaceAll('будready', 'будешь готов'), clear: true);
    }
    final got = _extract(raw, low);
    if (got) {
      state = BotState.collecting;
      return EngineReply(_summary());
    }
    if (RegExp(r'\bда\b|\bага\b|верно|подтверж|сохран|записывай').hasMatch(low)) {
      if (slots.ready) {
        final reply = EngineReply(_pick([
          'Готово! Собираю запись и открываю окно — проверь поля и сохрани.',
          'Принято! Открываю запись, глянь всё ли верно и жми сохранить.',
          'Отлично, сохраняю. Проверь детали в окне записи.',
        ]), save: true, clear: true);
        return reply;
      }
      return EngineReply('Пока не хватает: ${slots.missing().join(', ')}. Допиши это в текст и я соберу запись.');
    }
    if (RegExp(r'привет|здравств|добрый|хай|\bку\b').hasMatch(low)) {
      state = BotState.greeting;
      return EngineReply(_pick([
        'Привет! Я помощник мастера. Кинь переписку с клиентом или скриншот — сделаю запись.',
        'Здравствуй! Готова разобрать переписку на запись. Вставляй текст или фото.',
        'Приветствую! Жду текст переписки или скриншот — соберу запись сама.',
      ]));
    }
    if (RegExp(r'запис|можно|свободн|окошк').hasMatch(low)) {
      state = BotState.collecting;
      return EngineReply(_pick([
        'Понял, нужна запись. Вставь переписку целиком или допиши: имя, дату, время, процедуру, цену.',
        'Давай соберём запись. Кидай текст переписки — я вытащу всё сам.',
        'Окей. Мне нужны имя/телефон, дата и время. Остальное по желанию. Вставляй переписку.',
      ]));
    }
    return EngineReply(_pick([
      'Я не совсем понял. Вставь переписку с клиентом или скриншот, либо нажми «Как это работает?».',
      'Хм, не вижу данных для записи. Кинь текст переписки или фото — разберу.',
      'Не распознал. Попробуй вставить переписку целиком или нажми «Записать клиента».',
    ]));
  }

  bool _extract(String raw, String low) {
    bool got = false;
    final nm = _name(raw, low);
    if (nm != null && nm != slots.name) { slots.name = nm; got = true; }
    final ph = _phone(raw);
    if (ph != null && ph != slots.phone) { slots.phone = ph; got = true; }
    final d = _date(low);
    if (d != null) { slots.date = d; got = true; }
    final t = _time(low);
    if (t != null) { slots.hour = t.$1; slots.minute = t.$2; got = true; }
    final pr = _price(low);
    if (pr != null && pr != slots.price) { slots.price = pr; got = true; }
    final pc = _procedure(raw, low);
    if (pc != null && pc != slots.procedure) { slots.procedure = pc; got = true; }
    return got;
  }

  String? _name(String raw, String low) {
    for (final n in _names) {
      if (RegExp(r'\b' + n + r'\b', caseSensitive: false).hasMatch(low)) {
        return n[0].toUpperCase() + n.substring(1);
      }
    }
    final m = RegExp(r'(?:это|зовут|меня зовут|я)\s+([А-ЯЁа-яё][а-яё]{1,20})', caseSensitive: false).firstMatch(raw);
    if (m != null) {
      final w = m.group(1)!.toLowerCase();
      if (!_stop.contains(w)) return w[0].toUpperCase() + w.substring(1);
    }
    for (final m2 in RegExp(r'\b([А-ЯЁ][а-яё]{2,20})\b').allMatches(raw)) {
      final w = m2.group(1)!.toLowerCase();
      if (!_stop.contains(w) && !_names.contains(w)) return m2.group(1)!;
    }
    return null;
  }

  String? _phone(String raw) {
    final m = RegExp(r'(\+?\d[\d\s\-()]{6,}\d)').firstMatch(raw);
    if (m == null) return null;
    final d = m.group(1)!.replaceAll(RegExp(r'\D'), '');
    return (d.length >= 7 && d.length <= 15) ? d : null;
  }

  DateTime? _date(String low) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dm = RegExp(r'\b(\d{1,2})[./](\d{1,2})(?:[./](\d{2,4}))?\b').firstMatch(low);
    if (dm != null) {
      final day = int.parse(dm.group(1)!), mo = int.parse(dm.group(2)!);
      var yr = dm.group(3) != null ? int.parse(dm.group(3)!) : now.year;
      if (yr < 100) yr += 2000;
      if (mo >= 1 && mo <= 12 && day >= 1 && day <= 31) {
        var d = DateTime(yr, mo, day);
        if (dm.group(3) == null && d.isBefore(today)) d = DateTime(yr + 1, mo, day);
        return d;
      }
    }
    final mm = RegExp(r'\b(\d{1,2})\s+(' + _months.join('|') + r')\b').firstMatch(low);
    if (mm != null) {
      final day = int.parse(mm.group(1)!), mo = _months.indexOf(mm.group(2)!) + 1;
      var d = DateTime(now.year, mo, day);
      if (d.isBefore(today)) d = DateTime(now.year + 1, mo, day);
      return d;
    }
    if (low.contains('послезавтра')) return today.add(const Duration(days: 2));
    if (low.contains('завтра')) return today.add(const Duration(days: 1));
    if (low.contains('сегодня')) return today;
    final cd = RegExp(r'через\s+(\d{1,2})\s*(?:день|дня|дней|дн)').firstMatch(low);
    if (cd != null) return today.add(Duration(days: int.parse(cd.group(1)!)));
    if (low.contains('на следующей неделе')) return today.add(const Duration(days: 7));
    for (final e in _week.entries) {
      if (RegExp(r'\b' + e.key + r'\b').hasMatch(low)) {
        var ahead = (e.value - now.weekday + 7) % 7;
        if (ahead == 0) ahead = 7;
        return today.add(Duration(days: ahead));
      }
    }
    return null;
  }

  (int, int)? _time(String low) {
    final tm = RegExp(r'\b(\d{1,2})[:.](\d{2})\b').firstMatch(low);
    if (tm != null) {
      final h = int.parse(tm.group(1)!), m = int.parse(tm.group(2)!);
      if (h <= 23 && m <= 59) return (h, m);
    }
    var work = low
        .replaceAll(RegExp(r'\b\d{1,2}[./]\d{1,2}(?:[./]\d{2,4})?\b'), ' ')
        .replaceAll(RegExp(r'\b\d{1,2}\s+(' + _months.join('|') + r')\b'), ' ');
    final hm = RegExp(r'(?:в|после|к)\s+(\d{1,2})(?:\s*(?:часов|часа|ч\.?))?(?=\s|$|[,.!?])').firstMatch(work);
    if (hm != null) {
      var h = int.parse(hm.group(1)!);
      if (h <= 23) {
        if (h < 12 && RegExp(r'вечер').hasMatch(work)) h += 12;
        if (h == 12 && RegExp(r'утр').hasMatch(work)) h = 0;
        return (h, 0);
      }
    }
    if (low.contains('полдень')) return (12, 0);
    if (low.contains('полночь')) return (0, 0);
    if (RegExp(r'вечер').hasMatch(low)) return (18, 0);
    if (RegExp(r'\bднём\b|\bдня\b').hasMatch(low)) return (14, 0);
    if (RegExp(r'утр').hasMatch(low)) return (10, 0);
    return null;
  }

  double? _price(String low) {
    var work = low
        .replaceAll(RegExp(r'\b\d{1,2}[./]\d{1,2}(?:[./]\d{2,4})?\b'), ' ')
        .replaceAll(RegExp(r'\b\d{1,2}[:.]\d{2}\b'), ' ')
        .replaceAll(RegExp(r'\b\d{1,2}\s+(' + _months.join('|') + r')\b'), ' ')
        .replaceAll(RegExp(r'\+?\d[\d\s\-()]{6,}\d'), ' ');
    final m = RegExp(r'\b(\d{3,6})\b').firstMatch(work);
    return m != null ? double.tryParse(m.group(1)!) : null;
  }

  String? _procedure(String raw, String low) {
    final want = RegExp(r'(?:хочу|нужно|надо)\s+([^.!?\n]{3,60})', caseSensitive: false).firstMatch(raw);
    final found = _proc.where((k) => low.contains(k)).toList();
    if (want != null) {
      final phrase = want.group(1)!.trim();
      if (found.any((k) => phrase.contains(k))) return phrase;
    }
    if (found.isNotEmpty) return found.join(', ');
    return want?.group(1)!.trim();
  }

  String _summary() {
    final b = StringBuffer();
    b.write(_pick(['Понял! Собираю запись:', 'Вот что нашёл:', 'Разобрал переписку:']));
    b.write('\n');
    if (slots.name != null) b.write('👤 ${slots.name}\n');
    if (slots.phone != null) b.write('📞 ${slots.phone}\n');
    if (slots.date != null) b.write('📅 ${DateFormat('dd.MM.yyyy').format(slots.date!)}\n');
    if (slots.hour != null) b.write('🕕 ${slots.hour.toString().padLeft(2, '0')}:${(slots.minute ?? 0).toString().padLeft(2, '0')}\n');
    if (slots.procedure != null) b.write('💅 ${slots.procedure}\n');
    if (slots.price != null) b.write('💰 ${slots.price!.toStringAsFixed(0)}\n');
    final miss = slots.missing();
    if (miss.isEmpty) {
      b.write(_pick(['Всё на месте. Скажи «сохранить» — открою окно записи.', 'Готово к сохранению. Жми «сохранить» или кнопку ниже.', 'Данных хватает. Подтверди — и запись твоя.']));
    } else {
      b.write('Не хватает: ${miss.join(', ')}. Допиши или скажи «сохранить» — остальное заполнишь в окне.');
    }
    return b.toString();
  }

  BookingItem draft(double masterFactor) {
    final now = DateTime.now();
    final d = slots.date ?? now.add(const Duration(days: 1));
    final dt = DateTime(d.year, d.month, d.day, slots.hour ?? 15, slots.minute ?? 0);
    final price = slots.price ?? 0.0;
    return BookingItem(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      dateTime: dt,
      clientName: slots.name ?? 'Клиент',
      phone: slots.phone ?? '',
      clientInfo: slots.clientInfo ?? '',
      treatmentNote: slots.procedure ?? '',
      fullPrice: price,
      masterAmount: price * masterFactor,
    );
  }
}
