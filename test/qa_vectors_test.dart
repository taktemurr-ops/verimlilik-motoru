// Bağımsız QA test vektörleri (28.11.2026).
import 'package:flutter_test/flutter_test.dart';
import 'package:verimlilik_motoru/src/logic/plan_logic.dart';
import 'package:verimlilik_motoru/src/logic/text_logic.dart';

void main() {
  test('satır sıralama Türkçe alfabeyle', () {
    expect(sortLines('Zeynep\nÇağrı\nİlker\nIşık\nÖmer\nCem\nŞule\nSelin', lang: 'tr'),
        'Cem\nÇağrı\nIşık\nİlker\nÖmer\nSelin\nŞule\nZeynep');
    expect(sortLines('b\nA\nc'), 'A\nb\nc');
    expect(sortLines('Émile\nEva\nZoé\nAdam', lang: 'fr'), 'Adam\nÉmile\nEva\nZoé');
  });

  test('Türkçe büyük/küçük harf', () {
    expect(upperFor('istanbul ılık', 'tr'), 'İSTANBUL ILIK');
    expect(lowerFor('İSTANBUL ILIK', 'tr'), 'istanbul ılık');
    expect(titleCase('izmir ırmak', 'tr'), 'İzmir Irmak');
    expect(slugify('Çok Güzel Şiir!'), 'cok-guzel-siir');
  });

  test('aylık tekrar ay sonuna kırpılır, yaz saatinde saat kaymaz', () {
    final s = DateTime(2026, 1, 31, 9, 0);
    expect(addRepeat(s, 3, 1), DateTime(2026, 2, 28, 9, 0));
    expect(addRepeat(s, 3, 2), DateTime(2026, 3, 31, 9, 0));
    expect(addRepeat(DateTime(2024, 1, 31, 9), 3, 1), DateTime(2024, 2, 29, 9));
    final d = addRepeat(DateTime(2026, 3, 28, 9, 0), 1, 1);
    expect(d.hour, 9);
    final w = nextOccurrences(DateTime(2026, 10, 20, 8), 2, DateTime(2026, 10, 21), 2);
    expect(w.map((x) => x.hour), [8, 8]);
  });

  test('seri hesabı', () {
    expect(currentStreak({'2026-11-26', '2026-11-27', '2026-11-28'}, DateTime(2026, 11, 28)), 3);
    expect(currentStreak({'2026-11-26', '2026-11-27'}, DateTime(2026, 11, 28)), 2);
    expect(bestStreak({'2026-03-28', '2026-03-29', '2026-03-30', '2026-04-02'}), 3);
  });
}
