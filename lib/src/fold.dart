/// Arama için metin katlama: büyük/küçük harf ve Türkçe i/ı/İ/I farkı yok
/// sayılır ("istanbul" → "İstanbul", "kirmizi" → "Kırmızı" bulunur).
library;

extension SearchFold on String {
  String get folded => replaceAll(RegExp('[İIı]'), 'i').toLowerCase().replaceAll('\u0307', '');
}

/// Alfabetik sıralama anahtarı. Kod noktası sıralaması Türkçede "Çin",
/// "İran", "Özbekistan" gibi adları Z'den sonraya atar; burada dilin
/// alfabesi kullanılır (tr: a b c ç d … g ğ h ı i … o ö … s ş … u ü …),
/// diğer Latin dillerde aksanlı harf temel harfin yanında sıralanır
/// (é → e), İsveççe/Fince å ä ö ve Danca/Norveççe æ ø å sondadır.
String sortKey(String s, [String lang = '']) {
  final tr = lang == 'tr' || lang == 'az';
  final alpha = tr
      ? 'abcçdefgğhıijklmnoöprsştuüvwxyz'
      : switch (lang) {
          'sv' || 'fi' => 'abcdefghijklmnopqrstuvwxyzåäö',
          'da' || 'nb' => 'abcdefghijklmnopqrstuvwxyzæøå',
          'es' => 'abcdefghijklmnñopqrstuvwxyz',
          _ => 'abcdefghijklmnopqrstuvwxyz',
        };
  final low = (tr ? s.replaceAll('I', 'ı').replaceAll('İ', 'i') : s).toLowerCase().replaceAll('̇', '');
  final b = StringBuffer();
  for (final r in low.runes) {
    final ch = String.fromCharCode(r);
    final base = alpha.contains(ch) ? ch : (_accentBase[ch] ?? ch);
    for (final c in base.runes) {
      final i = alpha.indexOf(String.fromCharCode(c));
      b.writeCharCode(i >= 0 ? 0x2000 + i : (c < 0x80 ? c : c + 0x3000));
    }
  }
  return b.toString();
}

/// Dile duyarlı alfabetik karşılaştırma (eşitlikte asıl metin).
int compareText(String a, String b, [String lang = '']) {
  final c = sortKey(a, lang).compareTo(sortKey(b, lang));
  return c != 0 ? c : a.compareTo(b);
}

const Map<String, String> _accentBase = {
  'ç': 'c', 'ğ': 'g', 'ı': 'i', 'ö': 'o', 'ş': 's', 'ü': 'u', 'â': 'a', 'î': 'i', 'û': 'u',
  'á': 'a', 'à': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', 'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
  'í': 'i', 'ì': 'i', 'ï': 'i', 'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o', 'ø': 'o', 'ú': 'u',
  'ù': 'u', 'ñ': 'n', 'ß': 'ss', 'æ': 'ae', 'œ': 'oe', 'ł': 'l', 'ś': 's', 'ź': 'z', 'ż': 'z',
  'ń': 'n', 'ć': 'c', 'ę': 'e', 'ą': 'a', 'č': 'c', 'ř': 'r', 'š': 's', 'ž': 'z', 'ý': 'y',
  'ů': 'u', 'ě': 'e', 'ď': 'd', 'ť': 't', 'ň': 'n', 'ő': 'o', 'ű': 'u', 'ă': 'a', 'ș': 's',
  'ț': 't', 'đ': 'd', 'ơ': 'o', 'ư': 'u', 'ạ': 'a', 'ả': 'a', 'ấ': 'a', 'ầ': 'a', 'ậ': 'a',
  'ắ': 'a', 'ằ': 'a', 'ặ': 'a', 'ẹ': 'e', 'ế': 'e', 'ề': 'e', 'ệ': 'e', 'ị': 'i', 'ọ': 'o',
  'ố': 'o', 'ồ': 'o', 'ộ': 'o', 'ớ': 'o', 'ờ': 'o', 'ợ': 'o', 'ụ': 'u', 'ứ': 'u', 'ừ': 'u', 'ự': 'u',
};
