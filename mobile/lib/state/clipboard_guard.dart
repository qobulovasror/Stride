import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Eksport nusxasini 60 soniyadan keyin tozalaydi. Android 10+ fondagi ilovaga clipboard'ni
/// o'qishga ruxsat bermaydi, shuning uchun ilova oldinga qaytganda ham tekshiriladi.
class ClipboardGuard with WidgetsBindingObserver {
  ClipboardGuard._();
  static final instance = ClipboardGuard._();
  static const ttl = Duration(seconds: 60);

  String? _text;
  DateTime? _at;
  Timer? _timer;

  void install() => WidgetsBinding.instance.addObserver(this);

  void arm(String text) {
    _text = text;
    _at = DateTime.now();
    _timer?.cancel();
    _timer = Timer(ttl, _clearIfDue);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _clearIfDue();
  }

  Future<void> _clearIfDue() async {
    final text = _text, at = _at;
    if (text == null || at == null || DateTime.now().difference(at) < ttl) return;
    try {
      final cur = await Clipboard.getData(Clipboard.kTextPlain);
      if (cur == null) return; // fonda o'qib bo'lmadi — oldinga qaytganda qayta urinamiz
      if (cur.text == text) await Clipboard.setData(const ClipboardData(text: ''));
      _text = null;
      _at = null;
    } catch (_) {}
  }
}
