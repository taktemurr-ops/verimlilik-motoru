/// Fiş okuyucu: cihazda tanınan (ML Kit) fiş metninden mağaza, tarih, toplam,
/// KDV ve kategori tahmini. Saf Dart; ağ yok. Sonuç her zaman kullanıcıya
/// düzenlenebilir form olarak gösterilir (tahmin, kesin kayıt değildir).
library;

/// Fiş tahmini. Bulunamayan alanlar null.
class ReceiptGuess {
  final String? shop;
  final DateTime? date;
  final double? total;
  final double? vat;
  final int? vatRate;

  /// kReceiptSpec 'rcat_opts' sırası: 0 market, 1 ulaşım, 2 faturalar,
  /// 3 alışveriş, 4 sağlık, 5 yemek, 6 diğer.
  final int category;
  const ReceiptGuess({this.shop, this.date, this.total, this.vat, this.vatRate, this.category = 6});

  bool get isEmpty => shop == null && date == null && total == null;
}

String _fold(String s) {
  const from = 'çğıöşüâîûéèêëáàäãåíìïóòôõúùñßÇĞİIÖŞÜÂÎÛÉÈÊËÁÀÄÃÅÍÌÏÓÒÔÕÚÙÑ';
  const to = 'cgiosuaiueeeeaaaaaiiiooooouunsCGIIOSUAIUEEEEAAAAAIIIOOOOOUUN';
  final b = StringBuffer();
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    final i = from.indexOf(ch);
    b.write(i >= 0 ? to[i] : ch);
  }
  return b.toString().toLowerCase();
}

// Toplam satırı anahtar sözcükleri (katlanmış, küçük harf). 33 dilin fişlerinde
// sık görülen biçimler.
const _totalKw = [
  'genel toplam', 'toplam', 'tutar', 'odenecek', 'total', 'grand total', 'amount due', 'balance due',
  'summe', 'gesamt', 'zu zahlen', 'betrag', 'montant', 'a payer', 'importe', 'totale', 'итого', 'всего',
  'к оплате', 'разом', 'сума', 'razem', 'suma', 'do zaplaty', 'celkem', 'k uhrade', 'osszesen', 'fizetendo',
  'συνολο', 'totaal', 'te betalen', 'totalt', 'att betala', 'i alt', 'yhteensa', 'maksettava', '合計', '合计',
  '总计', '총액', '합계', '결제금액', 'कुल', 'মোট', 'jumlah', 'jumlah bayar', 'รวม', 'ยอดรวม', 'tong cong',
  'tổng', 'kabuuan', 'المجموع', 'الإجمالي', 'الاجمالي', 'جمع کل', 'مبلغ قابل پرداخت', 'סה"כ', 'סהכ', 'کل رقم',
];
const _subtotalKw = [
  'ara toplam', 'ara top', 'subtotal', 'sub total', 'zwischensumme', 'sous-total', 'sous total', 'subtotale',
  'промежуточный', 'tussentotaal', 'delsumma', 'välisumma', 'valisumma', '小計', '小计', 'المجموع الفرعي',
];
const _vatKw = [
  'kdv', 'topkdv', 'vat', 'mwst', 'ust', 'tva', 'iva', 'ндс', 'пдв', 'ptu', 'vat', 'dph', 'afa', 'φπα', 'fpa',
  'btw', 'moms', 'mva', 'alv', '消費税', '税', '부가세', '부가가치세', 'gst', 'ppn', 'sst', 'ภาษี', 'thue', 'thuế',
  'ضريبة', 'مالیات', 'מע"מ', 'מעמ', 'tax',
];
const _changeKw = ['para ustu', 'nakit', 'change', 'wechselgeld', 'rendu', 'cambio', 'resto', 'сдача', 'kart', 'card'];

final _amountRe = RegExp(r'(?<![\d.,])(\d{1,3}(?:[.,\s ]\d{3})+|\d+)[.,](\d{2})(?![\d])');
final _rateRe = RegExp(r'(?:%\s?(\d{1,2})(?![\d.,]))|(?:(?<![\d.,])(\d{1,2})\s?%)');

/// Satırdaki para tutarları (ondalık iki hane zorunlu: "12,50", "1.234,56",
/// "1,234.56"). Yüzdeler ve saatler dışarıda kalır.
List<double> amountsIn(String line) {
  final out = <double>[];
  for (final m in _amountRe.allMatches(line)) {
    final intPart = m.group(1)!.replaceAll(RegExp(r'[.,\s ]'), '');
    final v = double.tryParse('$intPart.${m.group(2)}');
    if (v == null) continue;
    // "%18,00" gibi oran yazımlarını atla.
    final before = m.start > 0 ? line.substring(0, m.start).trimRight() : '';
    if (before.endsWith('%')) continue;
    final after = line.substring(m.end).trimLeft();
    if (after.startsWith('%')) continue;
    out.add(v);
  }
  return out;
}

bool _has(String folded, List<String> kws) {
  for (final k in kws) {
    final kk = _fold(k);
    final i = folded.indexOf(kk);
    if (i < 0) continue;
    // Latin sözcüklerde sözcük sınırı ara (ör. "ust" → "ustasi" değil).
    final latin = RegExp(r'^[a-z ]+$').hasMatch(kk);
    if (!latin) return true;
    final okL = i == 0 || !RegExp(r'[a-z]').hasMatch(folded[i - 1]);
    final end = i + kk.length;
    final okR = end >= folded.length || !RegExp(r'[a-z]').hasMatch(folded[end]);
    if (okL && okR) return true;
  }
  return false;
}

DateTime? _valid(int y, int m, int d) {
  if (y < 100) y += 2000;
  if (y < 2000 || y > 2100 || m < 1 || m > 12 || d < 1 || d > 31) return null;
  final dt = DateTime(y, m, d);
  return dt.month == m ? dt : null;
}

/// Fişteki ilk geçerli tarih (gg.aa.yyyy, gg/aa/yy, yyyy-aa-gg).
DateTime? dateIn(String text) {
  for (final m in RegExp(r'(?<!\d)(\d{4})[./-](\d{1,2})[./-](\d{1,2})(?!\d)').allMatches(text)) {
    final d = _valid(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
    if (d != null) return d;
  }
  for (final m in RegExp(r'(?<!\d)(\d{1,2})[./-](\d{1,2})[./-](\d{4}|\d{2})(?!\d)').allMatches(text)) {
    final a = int.parse(m.group(1)!), b = int.parse(m.group(2)!), y = int.parse(m.group(3)!);
    // Önce gün.ay (Avrupa/Türkiye), olmazsa ay/gün (ABD).
    final d = _valid(y, b, a) ?? _valid(y, a, b);
    if (d != null) return d;
  }
  return null;
}

const _catKw = <int, List<String>>{
  0: ['market', 'supermarket', 'süpermarket', 'grocery', 'groceries', 'lebensmittel', 'supermarche', 'supermercado',
      'gida', 'migros', 'carrefoursa', 'bim', 'a101', 'sok market', 'lidl', 'aldi', 'rewe', 'edeka', 'tesco', 'bakkal', 'manav', 'kasap', 'firin', 'bakery', 'супермаркет', 'продукты', 'スーパー', '超市', '마트'],
  1: ['akaryakit', 'benzin', 'motorin', 'dizel', 'diesel', 'fuel', 'petrol', 'gasoline', 'tankstelle', 'carburant',
      'taksi', 'taxi', 'otopark', 'parking', 'bilet', 'ticket', 'metro', 'otobus', 'bus', 'tren', 'train', 'азс', 'бензин'],
  2: ['elektrik', 'dogalgaz', 'dogal gaz', 'su idaresi', 'internet', 'fatura', 'telekom', 'gsm', 'electricity',
      'utility', 'strom', 'facture', 'factura', 'счет', 'электроэнергия'],
  4: ['eczane', 'pharmacy', 'apotheke', 'pharmacie', 'farmacia', 'drugstore', 'hastane', 'hospital', 'klinik',
      'clinic', 'аптека', '薬局', '药店', '약국'],
  5: ['restoran', 'restaurant', 'lokanta', 'cafe', 'kafe', 'kahve', 'coffee', 'burger', 'pizza', 'kebap', 'kebab',
      'doner', 'pide', 'pastane', 'bistro', 'trattoria', 'ristorante', 'ресторан', 'кафе', 'レストラン', '餐厅', '식당'],
  3: ['magaza', 'store', 'giyim', 'clothing', 'boutique', 'elektronik', 'electronics', 'kitap', 'books', 'mobilya',
      'kozmetik', 'cosmetics', 'oyuncak', 'toys', 'магазин'],
};

/// Fiş metninin kategorisi (rcat_opts sırası); bulunamazsa 6 (diğer).
int categoryOf(String text) {
  final f = _fold(text);
  for (final e in _catKw.entries) {
    if (_has(f, e.value)) return e.key;
  }
  return 6;
}

const _headerNoise = ['fis', 'fiş', 'receipt', 'tarih', 'date', 'saat', 'time', 'vkn', 'vergi', 'tel', 'www', 'http', 'no:', 'beleg', 'ticket', 'facture', 'кассовый', 'чек'];

/// ML Kit'in verdiği düz metinden fiş tahmini.
ReceiptGuess parseReceipt(String text) {
  final lines = [for (final l in text.split(RegExp(r'\r?\n'))) l.trim()]..removeWhere((l) => l.isEmpty);
  if (lines.isEmpty) return const ReceiptGuess();

  // Mağaza: ilk birkaç satırda en az 3 harf içeren, rakamı az ve gürültü olmayan satır.
  String? shop;
  for (final l in lines.take(5)) {
    final letters = RegExp(r'\p{L}', unicode: true).allMatches(l).length;
    final digits = RegExp(r'\d').allMatches(l).length;
    final f = _fold(l);
    if (letters >= 3 && digits * 2 < letters && !_headerNoise.any((n) => f.startsWith(_fold(n)))) {
      shop = l.length > 48 ? l.substring(0, 48).trim() : l;
      break;
    }
  }

  // Toplam: alt toplam/KDV/para üstü olmayan son "toplam" satırı.
  double? total;
  for (var i = lines.length - 1; i >= 0 && total == null; i--) {
    final f = _fold(lines[i]);
    if (!_has(f, _totalKw) || _has(f, _subtotalKw) || _has(f, _vatKw) || _has(f, _changeKw)) continue;
    var a = amountsIn(lines[i]);
    if (a.isEmpty && i + 1 < lines.length) a = amountsIn(lines[i + 1]);
    if (a.isNotEmpty) total = a.reduce((x, y) => x > y ? x : y);
  }
  final all = [for (final l in lines) ...amountsIn(l)];
  total ??= all.isEmpty ? null : all.reduce((x, y) => x > y ? x : y);

  // KDV: "toplam KDV" satırı varsa o; yoksa KDV satırlarındaki tutarların toplamı.
  double? vat;
  int? rate;
  double vatSum = 0;
  var vatLines = 0;
  for (var i = 0; i < lines.length; i++) {
    final f = _fold(lines[i]);
    if (!_has(f, _vatKw)) continue;
    final rm = _rateRe.firstMatch(lines[i]);
    if (rm != null) rate ??= int.tryParse(rm.group(1) ?? rm.group(2) ?? '');
    var a = amountsIn(lines[i]);
    if (a.isEmpty && i + 1 < lines.length && !_has(_fold(lines[i + 1]), _totalKw)) a = amountsIn(lines[i + 1]);
    if (a.isEmpty) continue;
    // Satırda hem matrah hem vergi varsa küçüğü vergidir.
    final v = a.reduce((x, y) => x < y ? x : y);
    if (total != null && v >= total) continue;
    if (_has(f, _totalKw) || f.contains('topkdv')) {
      vat = v;
      break;
    }
    vatSum += v;
    vatLines++;
  }
  if (vat == null && vatLines > 0) vat = double.parse(vatSum.toStringAsFixed(2));

  return ReceiptGuess(
    shop: shop,
    date: dateIn(text),
    total: total,
    vat: vat,
    vatRate: rate,
    category: categoryOf(text),
  );
}
