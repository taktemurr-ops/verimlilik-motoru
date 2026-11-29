import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:studio_core/app/services/ads.dart';
import 'package:studio_core/app/services/purchases.dart';
import 'package:studio_core/apps/apps.dart';
import 'package:studio_core/core/save_store.dart';
import 'package:verimlilik_motoru/verimlilik_motoru.dart';

class _FakeSync implements FamilySync {
  final boards = <String, List<FamilyItem>>{};
  final _ctl = StreamController<List<FamilyItem>>.broadcast();
  @override
  Future<bool> create(String code, String name, List<FamilyItem> items) async {
    boards[code] = [...items];
    return true;
  }

  @override
  Future<bool> join(String code) async => boards.containsKey(code);
  @override
  Stream<List<FamilyItem>> watch(String code) => _ctl.stream;
  @override
  Future<void> put(String code, FamilyItem item) async {
    boards[code]!.removeWhere((x) => x.id == item.id);
    boards[code]!.add(item);
  }

  @override
  Future<void> remove(String code, String id) async => boards[code]!.removeWhere((x) => x.id == id);
  @override
  Future<void> leave(String code) async {}
  @override
  Future<void> destroy(String code) async => boards.remove(code);
}

Future<ToolContext> _pump(WidgetTester tester, Widget Function(ToolContext) build, {String lang = 'tr', Size size = const Size(1080, 2400)}) async {
  final s = AppServices(hubId: 'm', backend: MemoryBackend(), ads: NoAdsService(), purchases: NoPurchaseService());
  final ctx = ToolContext(toolId: 'uyg-aile-panosu', lang: lang, store: s.storeFor('uyg-aile-panosu'), services: s);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Directionality(
      textDirection: lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
      child: AppLook(style: verHubStyle, child: Scaffold(body: build(ctx))),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 200));
  return ctx;
}

void main() {
  group('fiş okuyucu', () {
    test('Türkçe yazarkasa fişi', () {
      const text = '''MIGROS TICARET A.S.
ATATURK CAD. NO:12 ISTANBUL
TARIH: 12.03.2026 SAAT: 14:22
FIS NO: 0042
EKMEK %1 *12,50
SUT %1 *34,90
DETERJAN %20 *120,00
ARA TOPLAM *167,40
TOPKDV *20,47
TOPLAM *167,40
NAKIT *200,00
PARA USTU *32,60''';
      final g = parseReceipt(text);
      expect(g.shop, 'MIGROS TICARET A.S.');
      expect(g.date, DateTime(2026, 3, 12));
      expect(g.total, 167.40);
      expect(g.vat, 20.47);
      expect(g.category, 0);
    });

    test('İngilizce restoran fişi, binlik ayırıcı', () {
      const text = '''The Green Bistro
123 Main Street
2026-01-05 19:40
2x Burger 25.00
Wine 1,040.00
Subtotal 1,065.00
VAT 20% 177.50
TOTAL 1,242.50
Card 1,242.50''';
      final g = parseReceipt(text);
      expect(g.shop, 'The Green Bistro');
      expect(g.date, DateTime(2026, 1, 5));
      expect(g.total, 1242.50);
      expect(g.vat, 177.50);
      expect(g.vatRate, 20);
      expect(g.category, 5);
    });

    test('Almanca tankstelle, toplam sonraki satırda', () {
      const text = '''Tankstelle Nord
Diesel 45,20 l
Summe EUR
78,34
MwSt 19% 12,51
05.11.25''';
      final g = parseReceipt(text);
      expect(g.total, 78.34);
      expect(g.vat, 12.51);
      expect(g.date, DateTime(2025, 11, 5));
      expect(g.category, 1);
    });

    test('anahtar sözcük yoksa en büyük tutar; boş metin', () {
      expect(parseReceipt('Kiosk\n3,50\n12,00\n').total, 12.0);
      expect(parseReceipt('').isEmpty, isTrue);
      expect(amountsIn('%18,00 KDV 4,50'), [4.5]);
      expect(dateIn('31.02.2026 01.03.2026'), DateTime(2026, 3, 1));
    });

    test('kayıt alanları', () {
      final r = receiptRecord(parseReceipt('ECZANE DEVA\n01.02.2026\nTOPLAM 55,00\nKDV 4,07'));
      expect(r['shop'], 'ECZANE DEVA');
      expect(r['date'], '2026-02-01');
      expect(r['amount'], 55.0);
      expect(r['vat'], 4.07);
      expect(r['cat'], 4);
    });
  });

  group('belge kenarı algılama', () {
    img.Image scene(List<math.Point<int>> quad, {int w = 600, int h = 800}) {
      final im = img.Image(width: w, height: h);
      img.fill(im, color: img.ColorRgb8(40, 38, 50));
      img.fillPolygon(im, vertices: [for (final p in quad) img.Point(p.x, p.y)], color: img.ColorRgb8(245, 245, 240));
      return im;
    }

    test('eğik sayfanın dört köşesi', () {
      final quad = [const math.Point(90, 70), const math.Point(520, 110), const math.Point(560, 720), const math.Point(60, 690)];
      final c = detectPageCorners(scene(quad))!;
      expect(c.length, 8);
      for (var i = 0; i < 4; i++) {
        expect((c[i * 2] - quad[i].x).abs(), lessThan(18), reason: 'x$i ${c[i * 2]}');
        expect((c[i * 2 + 1] - quad[i].y).abs(), lessThan(18), reason: 'y$i ${c[i * 2 + 1]}');
      }
    });

    test('sayfa yoksa null (düz görüntü)', () {
      final im = img.Image(width: 300, height: 400);
      img.fill(im, color: img.ColorRgb8(120, 120, 120));
      expect(detectPageCorners(im), isNull);
    });
  });

  group('aile panosu', () {
    test('davet kodu', () {
      final r = math.Random(7);
      final seen = <String>{};
      for (var i = 0; i < 200; i++) {
        final c = newInviteCode(r);
        expect(c.length, kInviteLength);
        expect(normalizeInvite(prettyInvite(c).toLowerCase()), c);
        seen.add(c);
      }
      expect(seen.length, 200);
      expect(normalizeInvite('ABCDE-FGHJ0'), isNull, reason: '0 alfabede yok');
      expect(normalizeInvite('ABC'), isNull);
    });

    test('madde sınırları ve sıralama', () {
      final long = FamilyItem(id: 'a', text: 'x' * 500, kind: 'other', by: 'y' * 50).toJson();
      expect((long['t'] as String).length, 200);
      expect((long['by'] as String).length, 24);
      expect(long['k'], 'shop');
      final l = sortFamily([
        const FamilyItem(id: '1', text: 'a', kind: 'shop', done: true, ts: 5),
        const FamilyItem(id: '2', text: 'b', kind: 'shop', ts: 1),
        const FamilyItem(id: '3', text: 'c', kind: 'shop', ts: 3),
      ]);
      expect(l.map((e) => e.id), ['3', '2', '1']);
    });

    testWidgets('yerel: madde ekle, işaretle; paylaşım kapalı bilgisi', (tester) async {
      await _pump(tester, (c) => FamilyBoardTool(c));
      expect(find.byIcon(Icons.cloud_off_rounded), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('fb_input')), 'Süt');
      await tester.tap(find.byKey(const ValueKey('fb_add')));
      await tester.pump();
      expect(find.text('Süt'), findsOneWidget);
      await tester.tap(find.byType(Checkbox).first);
      await tester.pump();
      expect(find.byIcon(Icons.cleaning_services_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('paylaşım: onaydan sonra kod oluşur, maddeler sunucuya gider', (tester) async {
      final sync = _FakeSync();
      await _pump(tester, (c) => FamilyBoardTool(c, sync: sync));
      await tester.enterText(find.byKey(const ValueKey('fb_input')), 'Ekmek');
      await tester.tap(find.byKey(const ValueKey('fb_add')));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.group_add_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FilledButton).last);
      await tester.pumpAndSettle();
      expect(sync.boards.length, 1);
      expect(sync.boards.values.first.single.text, 'Ekmek');
      expect(find.byIcon(Icons.share_rounded), findsOneWidget);
      expect(find.byIcon(Icons.delete_forever_rounded), findsOneWidget);
    });

    for (final (lang, size) in [('ar', const Size(1080, 2400)), ('ja', const Size(2560, 1600)), ('de', const Size(640, 1136))]) {
      testWidgets('ekran: $lang ${size.width.toInt()}', (tester) async {
        await _pump(tester, (c) => FamilyBoardTool(c, sync: _FakeSync()), lang: lang, size: size);
        await tester.tap(find.text(lang == 'ar' ? 'المهام' : (lang == 'ja' ? '家事' : 'Aufgaben')));
        await tester.pump();
        expect(tester.takeException(), isNull);
      });
    }
  });
}
