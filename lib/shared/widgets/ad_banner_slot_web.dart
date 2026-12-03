// Web 专属：页内嵌 Adsterra 原生横幅（zone 30760823）。
//
// 通过 HtmlElementView 将 Adsterra 的 DOM 广告容器嵌入 Flutter 页面。
// 插槽高度自适应广告实际渲染高度：广告填充后经 MutationObserver 把真实
// 高度发布到 window，Flutter 侧轮询读取并调整插槽高度，宽度始终填满父级。
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui_web' as ui_web;

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import 'ad_slot_scope.dart';

const String _adBannerViewType = 'adsterra-banner-slot';

// Adsterra 原生横幅（zone 30760823）的注入脚本与容器 id。
const String _nativeBannerScript =
    'https://pl30861322.effectivecpmnetwork.com/2cbc3e5f4588b232019879b4813fbe28/invoke.js';
const String _nativeBannerContainerId = 'container-2cbc3e5f4588b232019879b4813fbe28';

// 广告实际渲染高度存于全局（window），供 Flutter 侧轮询读取以自适应插槽高度。
const String _adHeightKey = '__zgAdH';
// 未填充前不占位（1px 保住 platform view 挂载），避免出现大块空黑框；填充后自适应撑开。
const double _defaultHeight = 1;

/// 广告被拦截 / 匿名代理（VPN）时 Adsterra 只会返回拦截页，直接折叠插槽。
bool _adUnavailable() {
  try {
    final fn = globalContext['__zgAdUnavailable'] as JSFunction?;
    if (fn == null) return false;
    return (fn.callAsFunction(globalContext) as JSBoolean?)?.toDart ?? false;
  } catch (_) {
    return false;
  }
}

bool _registered = false;

void _ensureRegistered() {
  if (_registered) return;
  _registered = true;
  // 每次创建视图时返回一个新的 div，并把 Adsterra 原生横幅脚本注入其中。
  ui_web.platformViewRegistry.registerViewFactory(
    _adBannerViewType,
    (int viewId) {
      final wrapper = web.HTMLDivElement()
        ..style.width = '100%'
        ..style.height = '100%'
        ..style.display = 'flex'
        ..style.alignItems = 'center'
        ..style.justifyContent = 'center'
        ..style.background = 'transparent'
        ..style.overflow = 'hidden';
      final container = web.HTMLDivElement()
        ..id = _nativeBannerContainerId
        ..style.width = '100%'
        // 高度不写死：由 Adsterra 横幅素材自然决定，Flutter 侧据此自适应。
        ..style.height = 'auto'
        ..style.margin = '0 auto';
      // 让横幅素材尽量拉伸填充容器宽度（响应式横幅会据此填满整行）。
      final styleEl = web.HTMLStyleElement()
        ..textContent = '#$_nativeBannerContainerId iframe{'
            'display:block;margin:0 auto;max-width:100%!important}';
      wrapper.append(styleEl);
      wrapper.append(container);
      // 注入 Adsterra 原生横幅脚本（每次新视图都会重新拉取并渲染）。
      final script = web.HTMLScriptElement()
        ..async = true
        ..type = 'text/javascript'
        ..src = _nativeBannerScript;
      wrapper.append(script);
      // 广告渲染后测量真实高度并写入 window，驱动 Flutter 自适应插槽高度。
      final observer = web.MutationObserver(
        ((JSArray<web.MutationRecord> records, web.MutationObserver obs) {
          _publishAdHeight();
        }).toJS,
      );
      observer.observe(
        container,
        web.MutationObserverInit(
          childList: true,
          subtree: true,
        ),
      );
      // 脚本 onload 后也可能有延迟布局，测一次。
      script.onload = ((web.Event _) {
        web.window.setTimeout((() => _publishAdHeight()).toJS, null, 400);
      }).toJS;
      return wrapper;
    },
  );
}

/// 把容器当前实际高度发布到全局，供 Dart 侧轮询读取。
void _publishAdHeight() {
  if (web.document.body == null) return;
  final c = web.document.getElementById(_nativeBannerContainerId);
  if (c == null) return;
  var h = (c as web.HTMLElement).clientHeight;
  // 若容器高度为 0（广告尚未撑开），尝试取首个 iframe 的高度。
  if (h <= 0) {
    final ifr = c.querySelector('iframe') as web.HTMLElement?;
    if (ifr != null) h = ifr.clientHeight;
  }
  if (h > 0) {
    globalContext.setProperty(_adHeightKey.toJS, h.toJS);
  }
}

/// 页内嵌横幅插槽（Web 版，真实广告）。
class AdBannerSlot extends StatefulWidget {
  const AdBannerSlot({super.key});

  @override
  State<AdBannerSlot> createState() => _AdBannerSlotState();
}

class _AdBannerSlotState extends State<AdBannerSlot> {
  double _height = _defaultHeight;
  Timer? _timer;
  int? _seq;

  // 全局：当前正处于「可见」的插槽序号集合；下标最小的拥有真实广告 DOM。
  // 解决同页多插槽（或跨 Tab 同时可见）仍只有一个容器 id 的问题。
  static final List<int> _visibleSeq = [];
  static int _nextSeq = 0;

  bool _ownsAd() => switch (_visibleSeq) {
        [] => false,
        [final s, ...] => s == _seq,
      };

  @override
  void initState() {
    super.initState();
    _seq = _nextSeq++;
    _ensureRegistered();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = adSlotVisible(context);
    final has = _visibleSeq.contains(_seq!);
    if (visible && !has) {
      _visibleSeq.add(_seq!);
      _visibleSeq.sort();
    } else if (!visible && has) {
      _visibleSeq.remove(_seq!);
    }
    // 仅当本插槽可见且拥有广告时才轮询高度。
    if (visible && _ownsAd() && _timer == null) {
      _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
        if (_adUnavailable()) {
          _timer?.cancel();
          _timer = null;
          if (mounted && _height != 0) setState(() => _height = 0);
          return;
        }
        final v =
            globalContext.getProperty<JSNumber?>(_adHeightKey.toJS)?.toDartDouble;
        if (v != null && v > 0) {
          final h = v.toDouble();
          if ((h - _height).abs() > 1) {
            setState(() => _height = h);
          }
        }
      });
    } else if (!(visible && _ownsAd()) && _timer != null) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _visibleSeq.remove(_seq!);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 同一时刻只让一个插槽挂载真实广告 DOM：IndexedStack 同时挂载 4 个 Tab，
    // 每页都创建同一 Adsterra 容器 id 会互抢同 zone，导致只有首页能加载出广告。
    // 其余插槽渲染等尺寸占位，切换页面时下标最小的可见插槽获得广告 DOM。
    if (!adSlotVisible(context) || !_ownsAd() || _height == 0) {
      return const SizedBox(width: double.infinity, height: _defaultHeight);
    }
    return SizedBox(
      width: double.infinity,
      height: _height,
      child: const HtmlElementView(viewType: _adBannerViewType),
    );
  }
}