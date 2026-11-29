/// Aile Panosu: ortak alışveriş listesi ve görevler. Varsayılan olarak yalnız
/// bu cihazdadır; kullanıcı açıkça onaylarsa davet koduyla Firestore'da
/// paylaşılır (yalnız madde metni, işaret ve isteğe bağlı takma ad).
/// Firebase yapılandırılmamış derlemelerde paylaşım temizce kapalıdır.
library;

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:studio_core/apps/apps.dart';
import 'package:studio_core/online/online_service.dart' show OnlineConfig;

import '../common.dart';
import '../logic/family_logic.dart';

/// Paylaşım arka ucu (testte sahte verilebilir).
abstract class FamilySync {
  Future<bool> create(String code, String name, List<FamilyItem> items);
  Future<bool> join(String code);
  Stream<List<FamilyItem>> watch(String code);
  Future<void> put(String code, FamilyItem item);
  Future<void> remove(String code, String id);
  Future<void> leave(String code);
  Future<void> destroy(String code);
}

/// Firestore: family_boards/{kod} {owner, members, created, name} ve
/// family_boards/{kod}/items/{id}. Kurallar: studio-core firebase/firestore.rules.
class FirestoreFamilySync implements FamilySync {
  static bool get configured => OnlineConfig.configured;

  Future<String> _uid() async {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp(options: OnlineConfig.options);
    final a = FirebaseAuth.instance;
    final u = a.currentUser ?? (await a.signInAnonymously()).user;
    return u!.uid;
  }

  DocumentReference<Map<String, dynamic>> _board(String code) =>
      FirebaseFirestore.instance.collection('family_boards').doc(code);

  @override
  Future<bool> create(String code, String name, List<FamilyItem> items) async {
    final uid = await _uid();
    await _board(code).set({
      'owner': uid,
      'members': [uid],
      'created': FieldValue.serverTimestamp(),
      'name': clip(name, 40),
    });
    final b = FirebaseFirestore.instance.batch();
    for (final i in items.take(400)) {
      b.set(_board(code).collection('items').doc(i.id), i.toJson());
    }
    await b.commit();
    return true;
  }

  @override
  Future<bool> join(String code) async {
    final uid = await _uid();
    try {
      await _board(code).update({'members': FieldValue.arrayUnion([uid])});
      return true;
    } on FirebaseException {
      return false;
    }
  }

  @override
  Stream<List<FamilyItem>> watch(String code) => _board(code).collection('items').snapshots().map(
        (s) => [for (final d in s.docs) FamilyItem.fromJson({...d.data(), 'id': d.id})],
      );

  @override
  Future<void> put(String code, FamilyItem item) => _board(code).collection('items').doc(item.id).set(item.toJson());

  @override
  Future<void> remove(String code, String id) => _board(code).collection('items').doc(id).delete();

  @override
  Future<void> leave(String code) async {
    final uid = await _uid();
    await _board(code).update({'members': FieldValue.arrayRemove([uid])});
  }

  @override
  Future<void> destroy(String code) async {
    final items = await _board(code).collection('items').get();
    final b = FirebaseFirestore.instance.batch();
    for (final d in items.docs) {
      b.delete(d.reference);
    }
    b.delete(_board(code));
    await b.commit();
  }
}

class FamilyBoardTool extends StatefulWidget {
  final ToolContext t;

  /// Testler için: null ise Firebase yapılandırıldıysa Firestore kullanılır.
  final FamilySync? sync;
  const FamilyBoardTool(this.t, {super.key, this.sync});

  @override
  State<FamilyBoardTool> createState() => _FamilyBoardToolState();
}

class _FamilyBoardToolState extends State<FamilyBoardTool> {
  List<FamilyItem> _items = [];
  String _kind = 'shop';
  String? _code;
  bool _owner = false;
  String _nick = '';
  bool _loaded = false;
  bool _busy = false;
  StreamSubscription<List<FamilyItem>>? _sub;
  final _input = TextEditingController();
  final _who = TextEditingController();
  ToolContext get t => widget.t;

  FamilySync? get _sync => widget.sync ?? (FirestoreFamilySync.configured ? FirestoreFamilySync() : null);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _input.dispose();
    _who.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final l = await t.store.readList('items');
    final code = await t.store.read('board');
    final owner = await t.store.readBool('owner', false);
    final nick = await t.store.read('nick') ?? '';
    if (!mounted) return;
    setState(() {
      _items = [for (final r in l) FamilyItem.fromJson(r)];
      _code = (code == null || code.isEmpty) ? null : code;
      _owner = owner;
      _nick = nick;
      _loaded = true;
    });
    if (_code != null) _listen();
  }

  void _listen() {
    final s = _sync, code = _code;
    if (s == null || code == null) return;
    _sub?.cancel();
    _sub = s.watch(code).listen((l) {
      if (!mounted) return;
      setState(() => _items = l);
      _saveLocal();
    }, onError: (_) {});
  }

  Future<void> _saveLocal() => t.store.writeList('items', [for (final i in _items) i.toJson()]);

  Future<void> _put(FamilyItem i) async {
    setState(() {
      final k = _items.indexWhere((x) => x.id == i.id);
      if (k >= 0) {
        _items[k] = i;
      } else {
        _items.add(i);
      }
    });
    await _saveLocal();
    final s = _sync, code = _code;
    if (s != null && code != null) unawaited(s.put(code, i).catchError((_) {}));
  }

  Future<void> _remove(FamilyItem i) async {
    setState(() => _items.removeWhere((x) => x.id == i.id));
    await _saveLocal();
    final s = _sync, code = _code;
    if (s != null && code != null) unawaited(s.remove(code, i.id).catchError((_) {}));
  }

  Future<void> _add() async {
    final text = clip(_input.text, 200);
    if (text.isEmpty) return;
    _input.clear();
    final who = _kind == 'task' ? clip(_who.text, 24) : '';
    _who.clear();
    await _put(FamilyItem(
      id: newId(),
      text: text,
      kind: _kind,
      by: _nick,
      who: who,
      ts: DateTime.now().millisecondsSinceEpoch,
    ));
  }

  Future<void> _clearDone() async {
    for (final i in _items.where((x) => x.kind == _kind && x.done).toList()) {
      await _remove(i);
    }
  }

  /// Açık onay: neyin nereye gittiği söylenir; ad isteğe bağlıdır.
  Future<String?> _consent({required bool join}) async {
    final nick = TextEditingController(text: _nick);
    final code = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(L(t, join ? 'fb_join' : 'fb_create')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(L(t, 'fb_consent'), style: const TextStyle(fontSize: 14)),
            const SizedBox(height: 12),
            if (join)
              TextField(
                controller: code,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(labelText: L(t, 'fb_code'), hintText: 'ABCDE-FGHJK'),
              ),
            TextField(
              controller: nick,
              maxLength: 24,
              decoration: InputDecoration(labelText: L(t, 'fb_name')),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L(t, 'cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(L(t, 'fb_agree'))),
        ],
      ),
    );
    if (ok != true) return null;
    _nick = clip(nick.text, 24);
    await t.store.write('nick', _nick);
    return join ? (normalizeInvite(code.text) ?? '') : newInviteCode();
  }

  Future<void> _start({required bool join}) async {
    final s = _sync;
    if (s == null) return;
    final code = await _consent(join: join);
    if (code == null || !mounted) return;
    if (code.isEmpty) {
      toast(context, L(t, 'fb_bad_code'));
      return;
    }
    setState(() => _busy = true);
    var ok = false;
    try {
      ok = join ? await s.join(code) : await s.create(code, _nick, _items);
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) {
      toast(context, L(t, join ? 'fb_bad_code' : 'fb_error'));
      return;
    }
    setState(() {
      _code = code;
      _owner = !join;
    });
    await t.store.write('board', code);
    await t.store.writeBool('owner', !join);
    _listen();
  }

  Future<void> _stop({required bool destroy}) async {
    final s = _sync, code = _code;
    if (code == null) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(L(t, destroy ? 'fb_destroy_q' : 'fb_leave_q')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L(t, 'cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(L(t, destroy ? 'fb_destroy' : 'fb_leave'))),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _busy = true);
    try {
      if (s != null) await (destroy ? s.destroy(code) : s.leave(code));
    } catch (_) {}
    await _sub?.cancel();
    _sub = null;
    await t.store.write('board', '');
    await t.store.writeBool('owner', false);
    if (!mounted) return;
    // Ayrılınca son liste bu cihazda yerel kopya olarak kalır.
    setState(() {
      _busy = false;
      _code = null;
      _owner = false;
    });
  }

  Widget _shareCard() {
    final code = _code;
    if (_sync == null) {
      return AppInfoCard(L(t, 'fb_unavailable'), icon: Icons.cloud_off_rounded);
    }
    if (code == null) {
      return Card(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.phone_android_rounded, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(L(t, 'fb_local'))),
            ]),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(
                onPressed: _busy ? null : () => _start(join: false),
                icon: const Icon(Icons.group_add_rounded),
                label: Text(L(t, 'fb_create')),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _start(join: true),
                icon: const Icon(Icons.key_rounded),
                label: Text(L(t, 'fb_join')),
              ),
            ]),
          ]),
        ),
      );
    }
    final pretty = prettyInvite(code);
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(L(t, 'fb_shared'), style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(
              child: SelectableText(pretty,
                  style: const TextStyle(fontSize: 22, letterSpacing: 2, fontFeatures: [FontFeature.tabularFigures()])),
            ),
            IconButton(
              tooltip: L(t, 'fb_copy'),
              icon: const Icon(Icons.copy_rounded),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: pretty));
                toast(context, t.tx('copied'));
              },
            ),
            IconButton(
              tooltip: L(t, 'fb_invite'),
              icon: const Icon(Icons.share_rounded),
              onPressed: () => shareText(L(t, 'fb_invite_text').replaceAll('{code}', pretty)),
            ),
          ]),
          Wrap(spacing: 8, children: [
            TextButton.icon(
              onPressed: _busy ? null : () => _stop(destroy: false),
              icon: const Icon(Icons.logout_rounded),
              label: Text(L(t, 'fb_leave')),
            ),
            if (_owner)
              TextButton.icon(
                onPressed: _busy ? null : () => _stop(destroy: true),
                icon: const Icon(Icons.delete_forever_rounded),
                label: Text(L(t, 'fb_destroy')),
              ),
          ]),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const Center(child: CircularProgressIndicator());
    final vis = sortFamily(_items.where((i) => i.kind == _kind));
    final doneCount = vis.where((i) => i.done).length;
    return ToolList(children: [
      _shareCard(),
      if (_busy) const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: LinearProgressIndicator()),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Choice<String>(
          values: const ['shop', 'task'],
          labels: [L(t, 'fb_shop'), L(t, 'fb_tasks')],
          selected: _kind,
          onChanged: (v) => setState(() => _kind = v),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          Expanded(
            child: TextField(
              key: const ValueKey('fb_input'),
              controller: _input,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _add(),
              decoration: InputDecoration(hintText: L(t, _kind == 'shop' ? 'fb_add_shop' : 'fb_add_task')),
            ),
          ),
          if (_kind == 'task') ...[
            const SizedBox(width: 8),
            SizedBox(
              width: 110,
              child: TextField(controller: _who, decoration: InputDecoration(hintText: L(t, 'fb_who'))),
            ),
          ],
          IconButton.filled(
            key: const ValueKey('fb_add'),
            tooltip: L(t, 'cv_add'),
            onPressed: _add,
            icon: const Icon(Icons.add_rounded),
          ),
        ]),
      ),
      if (vis.isEmpty) EmptyHint(L(t, 'empty_list'), icon: Icons.family_restroom_rounded),
      for (final i in vis)
        Dismissible(
          key: ValueKey(i.id),
          onDismissed: (_) => _remove(i),
          background: Container(color: Colors.red.withValues(alpha: 0.3)),
          child: CheckboxListTile(
            value: i.done,
            controlAffinity: ListTileControlAffinity.leading,
            onChanged: (v) => _put(i.copyWith(done: v == true)),
            title: Text(
              i.text,
              style: TextStyle(decoration: i.done ? TextDecoration.lineThrough : null),
            ),
            subtitle: (i.who.isEmpty && i.by.isEmpty)
                ? null
                : Text([if (i.who.isNotEmpty) '→ ${i.who}', if (i.by.isNotEmpty) i.by].join(' · '),
                    style: const TextStyle(fontSize: 12)),
          ),
        ),
      if (doneCount > 0)
        Center(
          child: TextButton.icon(
            onPressed: _clearDone,
            icon: const Icon(Icons.cleaning_services_rounded),
            label: Text('${L(t, 'fb_clear_done')} ($doneCount)'),
          ),
        ),
    ]);
  }
}
