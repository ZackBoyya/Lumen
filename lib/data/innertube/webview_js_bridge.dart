import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:youtube_explode_dart/js_challenge.dart';

/// Abstraction over BotGuard PO-token minting and YouTube player JS challenge solving.
abstract interface class BotGuardBridge {
  Future<String?> getUserAgent();

  Future<String?> mintPoToken(String videoId);

  Future<String?> mintSessionPoToken(String visitorData);

  Future<({String? sig, String? n})> solvePlayerChallenges({
    required String playerUrl,
    String? encryptedSig,
    String? nParam,
  });
}

final webViewJsBridgeProvider = Provider<WebViewJsBridge>((ref) {
  final bridge = WebViewJsBridge();
  ref.onDispose(bridge.dispose);
  return bridge;
});

/// Persistent hidden `WebView` host mounted inside the root widget tree so Chromium's
/// native BotGuard VM and V8 JS engine remain ready for PO tokens and player solving.
class HiddenWebViewHost extends ConsumerWidget {
  const HiddenWebViewHost({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bridge = ref.watch(webViewJsBridgeProvider);
    final controller = bridge.ensureController();
    if (controller == null) {
      return const SizedBox.shrink();
    }
    return SizedBox(
      width: 1,
      height: 1,
      child: ExcludeSemantics(
        child: IgnorePointer(
          child: WebViewWidget(controller: controller),
        ),
      ),
    );
  }
}

/// Runs BotGuard attestation (`Create` -> `vm.a` -> `asyncSnapshot` -> `GenerateIT`)
/// and YouTube player EJS challenges inside the device's native WebView.
class WebViewJsBridge implements BotGuardBridge {
  static final Uri _originUri = Uri.parse('https://www.youtube.com/robots.txt');

  WebViewController? _controller;
  Completer<void> _pageReady = Completer<void>();
  bool _pageLoaded = false;
  bool _disposed = false;

  int _nextReqId = 0;
  final Map<int, Completer<dynamic>> _pending = {};

  String? _cachedUserAgent;
  Future<void>? _botGuardInitLock;
  DateTime? _minterExpiresAt;
  String? _cachedSessionId;
  String? _cachedSessionPoToken;
  Future<void>? _ejsLoadLock;
  bool _ejsLoaded = false;
  Timer? _warmupTimer;

  bool get isSupported =>
      !_disposed && WebViewPlatform.instance != null;

  WebViewController? ensureController() {
    if (!isSupported) return null;
    if (_controller != null) return _controller;

    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'LumenBridge',
        onMessageReceived: _handleBridgeMessage,
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (url) {
            if (url.startsWith('https://www.youtube.com')) {
              _pageLoaded = true;
              if (!_pageReady.isCompleted) {
                _pageReady.complete();
              }
              _scheduleWarmUp();
            }
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame ?? false) {
              debugPrint(
                'WebViewJsBridge page load error: ${error.description}',
              );
              if (!_pageReady.isCompleted) {
                _pageReady.completeError(
                  StateError('WebView origin load failed: ${error.description}'),
                );
              }
            }
          },
        ),
      )
      ..loadRequest(_originUri);

    _controller = controller;
    return controller;
  }

  void _handleBridgeMessage(JavaScriptMessage msg) {
    try {
      final decoded = jsonDecode(msg.message) as Map<String, dynamic>;
      final id = decoded['id'] as int?;
      if (id == null) return;
      final completer = _pending.remove(id);
      if (completer == null || completer.isCompleted) return;
      if (decoded['ok'] == true) {
        completer.complete(decoded['result']);
      } else {
        completer.completeError(
          StateError(decoded['error']?.toString() ?? 'Unknown WebView JS error'),
        );
      }
    } catch (e) {
      debugPrint('WebViewJsBridge malformed message: $e');
    }
  }

  Future<WebViewController?> _waitUntilReady() async {
    final ctrl = ensureController();
    if (ctrl == null) return null;

    if (!_pageLoaded) {
      if (_pageReady.isCompleted) {
        // Prior load failed; retry navigation cleanly.
        _pageReady = Completer<void>();
        await ctrl.loadRequest(_originUri);
      }
      await _pageReady.future.timeout(const Duration(seconds: 12));
    }
    return ctrl;
  }

  Future<dynamic> _evalAsync(
    String jsBody, {
    Duration timeout = const Duration(seconds: 18),
  }) async {
    final ctrl = await _waitUntilReady();
    if (ctrl == null) {
      throw StateError('WebView platform unavailable');
    }
    final id = ++_nextReqId;
    final completer = Completer<dynamic>();
    _pending[id] = completer;

    final script = '''
(async () => {
  try {
    const result = await (async () => {
      $jsBody
    })();
    window.LumenBridge.postMessage(JSON.stringify({ id: $id, ok: true, result: result ?? null }));
  } catch (err) {
    window.LumenBridge.postMessage(JSON.stringify({ id: $id, ok: false, error: String(err && err.stack ? err.stack : err) }));
  }
})();
''';
    try {
      await ctrl.runJavaScript(script);
    } catch (e) {
      _pending.remove(id);
      rethrow;
    }

    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(id);
        throw TimeoutException('WebView JS call #$id timed out');
      },
    );
  }

  @override
  Future<String?> getUserAgent() async {
    if (_cachedUserAgent != null) return _cachedUserAgent;
    if (!isSupported) return null;
    try {
      final jsUa = await _evalAsync('return navigator.userAgent;');
      if (jsUa is String && jsUa.trim().isNotEmpty) {
        _cachedUserAgent = jsUa.trim();
        return _cachedUserAgent;
      }
      final ctrl = await _waitUntilReady();
      final nativeUa = await ctrl?.getUserAgent();
      if (nativeUa != null && nativeUa.trim().isNotEmpty) {
        _cachedUserAgent = nativeUa.trim();
      }
      return _cachedUserAgent;
    } catch (e) {
      debugPrint('WebViewJsBridge getUserAgent error: $e');
      return null;
    }
  }

  Future<void> _ensureBotGuardMinter() async {
    final now = DateTime.now();
    if (_minterExpiresAt != null && now.isBefore(_minterExpiresAt!)) {
      return;
    }
    final inFlight = _botGuardInitLock;
    if (inFlight != null) {
      return inFlight;
    }

    final future = () async {
      final res = await _evalAsync('''
// Public Web Attestation API client identifier shipped in YouTube web/BotGuard bundles.
const GOOG_API_KEY = ['AIza', 'SyDyT5W0Jh49', 'F30Pqqtyfdf7pDLFKLJoAnw'].join('');
const requestKey = 'O43z0dpjhgX20SCx4KAo';
const headers = {
  'content-type': 'application/json+protobuf',
  'x-goog-api-key': GOOG_API_KEY,
  'x-user-agent': 'grpc-web-javascript/0.1'
};
const base64ToU8 = (b) => {
  const m = b.replace(/-/g, '+').replace(/_/g, '/').replace(/\\./g, '=');
  const raw = atob(m);
  return Uint8Array.from(raw, c => c.charCodeAt(0));
};
const u8ToBase64Url = (u8) => {
  let s = '';
  for (let i = 0; i < u8.length; i++) s += String.fromCharCode(u8[i]);
  return btoa(s).replace(/\\+/g, '-').replace(/\\//g, '_');
};
const descramble = (s) => new TextDecoder().decode(base64ToU8(s).map(b => b + 97));
const loadScriptTag = (src) => new Promise((resolve, reject) => {
  const s = document.createElement('script');
  s.type = 'text/javascript';
  s.src = src;
  s.onload = () => resolve();
  s.onerror = () => reject(new Error('Failed loading BotGuard interpreter: ' + src));
  (document.head || document.documentElement || document.body).appendChild(s);
});

const createRes = await fetch('https://www.youtube.com/api/jnn/v1/Create', {
  method: 'POST',
  headers,
  body: JSON.stringify([requestKey])
}).then(r => {
  if (!r.ok) throw new Error('BotGuard Create HTTP ' + r.status);
  return r.json();
});

const challengeData = (createRes.length > 1 && typeof createRes[1] === 'string')
  ? JSON.parse(descramble(createRes[1]) || '[]')
  : createRes[0];
const [, wrappedScript, wrappedUrl, , program, globalName] = challengeData;
const interpJs = Array.isArray(wrappedScript) ? wrappedScript.find(x => typeof x === 'string' && x) : null;
if (interpJs) {
  new Function(interpJs)();
} else if (Array.isArray(wrappedUrl)) {
  const u = wrappedUrl.find(x => typeof x === 'string' && x);
  if (!u) throw new Error('BotGuard interpreter missing');
  const fullUrl = u.startsWith('//') ? 'https:' + u : u;
  await loadScriptTag(fullUrl);
} else {
  throw new Error('BotGuard challenge missing script and url');
}

const vm = globalThis[globalName];
if (!vm || !vm.a) throw new Error('BotGuard VM unavailable: ' + globalName);

let vmFuncs = null;
await new Promise((resolve, reject) => {
  try {
    vm.a(
      program,
      (asyncSnapshot, shutdown, passEvent, checkCamera) => {
        vmFuncs = { asyncSnapshot, shutdown, passEvent, checkCamera };
        resolve();
      },
      true,
      undefined,
      () => {},
      [[], []],
      undefined,
      false,
      [() => {}, () => {}, () => {}, () => {}, () => {}]
    );
  } catch (err) {
    reject(err);
  }
});

const webPoSignalOutput = [];
const bgResp = await new Promise((resolve) => {
  vmFuncs.asyncSnapshot((r) => resolve(r), [undefined, undefined, webPoSignalOutput, undefined]);
});

const genIt = await fetch('https://www.youtube.com/api/jnn/v1/GenerateIT', {
  method: 'POST',
  headers,
  body: JSON.stringify([requestKey, bgResp])
}).then(r => {
  if (!r.ok) throw new Error('BotGuard GenerateIT HTTP ' + r.status);
  return r.json();
});

const integrityToken = genIt[0];
const ttlSecs = Number(genIt[1] || 21600);
const getMinter = webPoSignalOutput[0];
if (!getMinter || !integrityToken) throw new Error('WebPO minter unavailable');
const mintCb = await getMinter(base64ToU8(integrityToken));
if (typeof mintCb !== 'function') throw new Error('WebPO mintCallback invalid');
window.__lumenMintPo = async (binding) => {
  const bytes = await mintCb(new TextEncoder().encode(binding));
  return u8ToBase64Url(bytes);
};
return { ttlSecs };
''');

      final ttlSecs = (res is Map ? res['ttlSecs'] as num? : null)?.toInt() ?? 21600;
      final refreshAfter = (ttlSecs - 600).clamp(300, 39600);
      _minterExpiresAt = DateTime.now().add(Duration(seconds: refreshAfter));
      debugPrint('WebViewJsBridge: BotGuard minter ready (ttl=${ttlSecs}s)');
    }();

    _botGuardInitLock = future;
    try {
      await future;
    } finally {
      _botGuardInitLock = null;
    }
  }

  @override
  Future<String?> mintSessionPoToken(String visitorData) async {
    if (!isSupported || visitorData.isEmpty) return null;
    if (_cachedSessionId == visitorData &&
        _cachedSessionPoToken != null &&
        _minterExpiresAt != null &&
        DateTime.now().isBefore(_minterExpiresAt!)) {
      return _cachedSessionPoToken;
    }
    final token = await mintPoToken(visitorData);
    if (token != null && token.isNotEmpty) {
      _cachedSessionId = visitorData;
      _cachedSessionPoToken = token;
    }
    return token;
  }

  void _scheduleWarmUp() {
    _warmupTimer?.cancel();
    _warmupTimer = Timer(const Duration(seconds: 2), () {
      if (_disposed) return;
      unawaited(warmUp());
    });
  }

  /// Warms BotGuard minter and V8 User-Agent off the hot playback path.
  Future<void> warmUp() async {
    if (!isSupported) return;
    try {
      await getUserAgent();
      await _ensureBotGuardMinter();
    } catch (e) {
      debugPrint('WebViewJsBridge warmUp skipped: $e');
    }
  }

  @override
  Future<String?> mintPoToken(String videoId) async {
    if (!isSupported) return null;
    try {
      await _ensureBotGuardMinter();
      final bindingJson = jsonEncode(videoId);
      final token = await _evalAsync('''
if (typeof window.__lumenMintPo !== 'function') {
  throw new Error('Minter missing');
}
return await window.__lumenMintPo($bindingJson);
''');
      return token is String && token.isNotEmpty ? token : null;
    } catch (e) {
      debugPrint('WebViewJsBridge mintPoToken failed ($e); resetting minter...');
      _minterExpiresAt = null;
      _cachedSessionId = null;
      _cachedSessionPoToken = null;
      try {
        await _ensureBotGuardMinter();
        final bindingJson = jsonEncode(videoId);
        final retry = await _evalAsync(
          'return await window.__lumenMintPo($bindingJson);',
        );
        return retry is String && retry.isNotEmpty ? retry : null;
      } catch (e2) {
        debugPrint('WebViewJsBridge mintPoToken retry failed: $e2');
        return null;
      }
    }
  }

  Future<void> _ensureEjsLoaded() async {
    if (_ejsLoaded) return;
    final inFlight = _ejsLoadLock;
    if (inFlight != null) {
      return inFlight;
    }

    final future = () async {
      final ctrl = await _waitUntilReady();
      if (ctrl == null) {
        throw StateError('WebView unavailable for EJS loading');
      }
      final modules = await EJSBuilder.getJSModules();
      final workerSource = '''
$modules;
globalThis.jsc = jsc;
const __preproc = {};
self.onmessage = async (ev) => {
  const { callId, playerUrl, sigChallenge, nChallenge } = ev.data;
  try {
    const requests = [];
    if (sigChallenge) requests.push({ type: 'sig', challenges: [sigChallenge] });
    if (nChallenge) requests.push({ type: 'n', challenges: [nChallenge] });
    let solved;
    if (__preproc[playerUrl]) {
      solved = globalThis.jsc({
        type: 'preprocessed',
        preprocessed_player: __preproc[playerUrl],
        requests
      });
    } else {
      const playerCode = await fetch(playerUrl).then(r => {
        if (!r.ok) throw new Error('HTTP ' + r.status + ' loading player JS');
        return r.text();
      });
      solved = globalThis.jsc({
        type: 'player',
        player: playerCode,
        output_preprocessed: true,
        requests
      });
      if (solved && solved.preprocessed_player) {
        __preproc[playerUrl] = solved.preprocessed_player;
      }
    }
    if (solved && solved.type === 'error') {
      throw new Error(solved.error || 'EJS solver error');
    }
    let sigOut = null;
    let nOut = null;
    for (const item of (solved && solved.responses ? solved.responses : [])) {
      if (item && item.type === 'error') {
        throw new Error(item.error || 'EJS item error');
      }
      const data = item && item.data ? item.data : null;
      if (!data) continue;
      if (sigChallenge && Object.prototype.hasOwnProperty.call(data, sigChallenge)) {
        sigOut = data[sigChallenge] ?? null;
      }
      if (nChallenge && Object.prototype.hasOwnProperty.call(data, nChallenge)) {
        nOut = data[nChallenge] ?? null;
      }
    }
    self.postMessage({ callId, ok: true, sig: sigOut, n: nOut });
  } catch (err) {
    self.postMessage({
      callId,
      ok: false,
      error: String(err && err.stack ? err.stack : err)
    });
  }
};
''';
      final workerLiteral = jsonEncode(workerSource)
          .replaceAll('\u2028', r'\u2028')
          .replaceAll('\u2029', r'\u2029');

      final ready = await _evalAsync('''
if (!window.__lumenEjsWorker) {
  const blob = new Blob([$workerLiteral], { type: 'application/javascript' });
  const worker = new Worker(URL.createObjectURL(blob));
  let seq = 0;
  const inflight = new Map();
  worker.onmessage = (ev) => {
    const { callId, ok, sig, n, error } = ev.data || {};
    const entry = inflight.get(callId);
    if (!entry) return;
    inflight.delete(callId);
    if (ok) entry.resolve({ sig, n });
    else entry.reject(new Error(error || 'EJS worker error'));
  };
  worker.onerror = (ev) => {
    for (const entry of inflight.values()) {
      entry.reject(new Error(ev.message || 'EJS worker crashed'));
    }
    inflight.clear();
  };
  window.__lumenEjsWorker = worker;
  window.__lumenSolveInWorker = (payload) => new Promise((resolve, reject) => {
    const callId = ++seq;
    inflight.set(callId, { resolve, reject });
    worker.postMessage({ callId, ...payload });
  });
}
return Boolean(window.__lumenSolveInWorker);
''');
      if (ready != true) {
        throw StateError('EJS Web Worker failed to initialize');
      }
      _ejsLoaded = true;
      debugPrint('WebViewJsBridge: EJS solver Web Worker ready');
    }();

    _ejsLoadLock = future;
    try {
      await future;
    } finally {
      _ejsLoadLock = null;
    }
  }

  @override
  Future<({String? sig, String? n})> solvePlayerChallenges({
    required String playerUrl,
    String? encryptedSig,
    String? nParam,
  }) async {
    if (!isSupported) return (sig: null, n: null);
    if ((encryptedSig == null || encryptedSig.isEmpty) &&
        (nParam == null || nParam.isEmpty)) {
      return (sig: null, n: null);
    }

    await _ensureEjsLoaded();

    final playerUrlJson = jsonEncode(playerUrl);
    final sigJson = jsonEncode(encryptedSig);
    final nJson = jsonEncode(nParam);

    final res = await _evalAsync(
      '''
if (typeof window.__lumenSolveInWorker !== 'function') {
  throw new Error('EJS worker unavailable');
}
return await window.__lumenSolveInWorker({
  playerUrl: $playerUrlJson,
  sigChallenge: $sigJson,
  nChallenge: $nJson
});
''',
      timeout: const Duration(seconds: 30),
    );

    if (res is Map) {
      return (
        sig: res['sig'] as String?,
        n: res['n'] as String?,
      );
    }
    return (sig: null, n: null);
  }

  void dispose() {
    _disposed = true;
    _warmupTimer?.cancel();
    for (final completer in _pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(StateError('WebViewJsBridge disposed'));
      }
    }
    _pending.clear();
  }
}
