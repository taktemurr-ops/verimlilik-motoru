/// Aile Panosu: davet kodu ve madde modeli (saf Dart, test edilebilir).
library;

import 'dart:math' as math;

/// Karışmayan harf ve rakamlar (0/O, 1/I/L yok): 31 simge, 10 hane ≈ 49 bit.
const kInviteAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
const kInviteLength = 10;

/// Güvenli rastgele davet kodu.
String newInviteCode([math.Random? rnd]) {
  final r = rnd ?? math.Random.secure();
  return String.fromCharCodes([
    for (var i = 0; i < kInviteLength; i++) kInviteAlphabet.codeUnitAt(r.nextInt(kInviteAlphabet.length)),
  ]);
}

/// Kullanıcının yazdığı kodu düzeltir (boşluk/tire atılır, büyük harf, O→0
/// değil: 0 alfabede yok, O'ya benzeyen harf yok sayılır). Geçersizse null.
String? normalizeInvite(String raw) {
  final s = raw.toUpperCase().replaceAll(RegExp(r'[\s\-_.]'), '');
  if (s.length != kInviteLength) return null;
  for (final c in s.split('')) {
    if (!kInviteAlphabet.contains(c)) return null;
  }
  return s;
}

/// Okunur biçim: "ABCDE-FGHJK".
String prettyInvite(String code) =>
    code.length == kInviteLength ? '${code.substring(0, 5)}-${code.substring(5)}' : code;

/// Pano maddesi. [kind]: 'shop' ya da 'task'.
class FamilyItem {
  final String id;
  final String text;
  final String kind;
  final bool done;
  final String by;
  final String who;
  final int ts;
  const FamilyItem({
    required this.id,
    required this.text,
    required this.kind,
    this.done = false,
    this.by = '',
    this.who = '',
    this.ts = 0,
  });

  FamilyItem copyWith({bool? done, String? text, String? who}) => FamilyItem(
        id: id,
        text: text ?? this.text,
        kind: kind,
        done: done ?? this.done,
        by: by,
        who: who ?? this.who,
        ts: ts,
      );

  /// Sunucuya giden alanlar (kurallarla aynı adlar ve sınırlar).
  Map<String, Object?> toJson() => {
        'id': id,
        't': clip(text, 200),
        'k': kind == 'task' ? 'task' : 'shop',
        'd': done,
        'by': clip(by, 24),
        'who': clip(who, 24),
        'ts': ts,
      };

  static FamilyItem fromJson(Map<String, Object?> j) => FamilyItem(
        id: j['id'] as String? ?? '',
        text: j['t'] as String? ?? '',
        kind: j['k'] == 'task' ? 'task' : 'shop',
        done: j['d'] == true,
        by: j['by'] as String? ?? '',
        who: j['who'] as String? ?? '',
        ts: (j['ts'] as num?)?.toInt() ?? 0,
      );
}

String clip(String s, int n) {
  final t = s.trim();
  return t.length <= n ? t : t.substring(0, n);
}

/// Görünüm sırası: yapılmamışlar önce, sonra en yeni.
List<FamilyItem> sortFamily(Iterable<FamilyItem> items) {
  final l = [...items];
  l.sort((a, b) {
    if (a.done != b.done) return a.done ? 1 : -1;
    return b.ts.compareTo(a.ts);
  });
  return l;
}
