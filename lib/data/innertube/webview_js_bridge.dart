import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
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

  /// Returns canonical player signatureTimestamp (STS) if known for [playerUrl].
  Future<int?> resolvePlayerSts(String playerUrl) async => null;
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
  static const String _zemerConfigsUrl =
      'https://raw.githubusercontent.com/ZemerTeam/zemer-cipher/master/library/src/main/assets/player_configs.json';
  static const String _ejsLib09Url =
      'https://github.com/yt-dlp/ejs/releases/download/0.9.0/yt.solver.lib.min.js';
  static const String _ejsLib09Sha256 =
      'e6fe4b2737342acc9d89fa5f92d396327f70e4eb440502559dd10698db4eeb92';
  static const String _ejsCore09Url =
      'https://github.com/yt-dlp/ejs/releases/download/0.9.0/yt.solver.core.min.js';
  static const String _ejsCore09Sha256 =
      '0d53402acfb7633a0cef0f7721a4c6afcaf535e69b9929b3735cd91d86b4d304';
  static final RegExp _hashRegex = RegExp(r'/player/([a-f0-9]{8})/');
  static final RegExp _sigExprRegex =
      RegExp(r'^[A-Za-z0-9$_]{1,8}\(\d+,\d+,INPUT\)$');
  static final RegExp _nClassRegex = RegExp(r'^[A-Za-z0-9$_]{1,8}$');

  WebViewController? _controller;
  Completer<void> _pageReady = Completer<void>();
  bool _pageLoaded = false;
  bool _disposed = false;

  int _nextReqId = 0;
  final Map<int, Completer<dynamic>> _pending = {};

  String? _cachedUserAgent;
  Future<void>? _botGuardInitLock;
  DateTime? _minterExpiresAt;
  DateTime? _minterBlockedUntil;
  String? _cachedSessionId;
  String? _cachedSessionPoToken;
  Future<void>? _ejsLoadLock;
  bool _ejsLoaded = false;
  Timer? _warmupTimer;

  bool get isBotGuardBlocked =>
      _minterBlockedUntil != null &&
      DateTime.now().isBefore(_minterBlockedUntil!);

  bool get isBotGuardReady =>
      isSupported &&
      _pageLoaded &&
      !isBotGuardBlocked &&
      _minterExpiresAt != null &&
      DateTime.now().isBefore(_minterExpiresAt!) &&
      _botGuardInitLock == null;

  Map<String, dynamic>? _zemerConfigs;
  DateTime? _zemerConfigsFetchedAt;
  String? _loadedZemerHash;
  Future<bool>? _zemerLoadLock;
  bool _preferBundledEjs = false;

  bool get isCipherReady => _loadedZemerHash != null;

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
          onNavigationRequest: (request) {
            if (_isAllowedBridgeUrl(request.url)) {
              return NavigationDecision.navigate;
            }
            return NavigationDecision.prevent;
          },
          onPageFinished: (url) {
            final uri = Uri.tryParse(url);
            if (uri != null &&
                uri.scheme == 'https' &&
                uri.host == 'www.youtube.com') {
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
      await _pageReady.future.timeout(const Duration(seconds: 6));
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
    if (isBotGuardBlocked) {
      throw StateError('BotGuard minter in cooldown');
    }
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
''', timeout: const Duration(seconds: 8));

      final ttlSecs = (res is Map ? res['ttlSecs'] as num? : null)?.toInt() ?? 21600;
      final refreshAfter = (ttlSecs - 600).clamp(300, 39600);
      _minterExpiresAt = DateTime.now().add(Duration(seconds: refreshAfter));
      _minterBlockedUntil = null;
      debugPrint('WebViewJsBridge: BotGuard minter ready (ttl=${ttlSecs}s)');
    }();

    _botGuardInitLock = future;
    try {
      await future;
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('Trusted Type') ||
          msg.contains('TrustedScript') ||
          msg.contains('EvalError')) {
        _minterBlockedUntil = DateTime.now().add(const Duration(minutes: 15));
      } else {
        _minterBlockedUntil = DateTime.now().add(const Duration(minutes: 2));
      }
      rethrow;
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
    _warmupTimer = Timer(const Duration(milliseconds: 250), () {
      if (_disposed) return;
      unawaited(warmUp());
    });
  }

  /// Warms BotGuard minter, User-Agent, and player cipher table off the hot playback path.
  Future<void> warmUp() async {
    if (!isSupported || isBotGuardBlocked) return;
    try {
      await Future.wait([
        getUserAgent(),
        _getZemerConfigForHash(''),
        _ensureBotGuardMinter(),
      ]);
    } catch (e) {
      debugPrint('WebViewJsBridge warmUp skipped: $e');
    }
  }

  @override
  Future<String?> mintPoToken(String videoId) async {
    if (!isSupported || isBotGuardBlocked) return null;
    try {
      await _ensureBotGuardMinter();
      final bindingJson = jsonEncode(videoId);
      final token = await _evalAsync(
        '''
if (typeof window.__lumenMintPo !== 'function') {
  throw new Error('Minter missing');
}
return await window.__lumenMintPo($bindingJson);
''',
        timeout: const Duration(seconds: 6),
      );
      return token is String && token.isNotEmpty ? token : null;
    } catch (e) {
      debugPrint('WebViewJsBridge mintPoToken failed ($e)');
      if (isBotGuardBlocked || e.toString().contains('Trusted Type')) {
        return null;
      }
      _minterExpiresAt = null;
      _cachedSessionId = null;
      _cachedSessionPoToken = null;
      try {
        await _ensureBotGuardMinter();
        final bindingJson = jsonEncode(videoId);
        final retry = await _evalAsync(
          'return await window.__lumenMintPo($bindingJson);',
          timeout: const Duration(seconds: 6),
        );
        return retry is String && retry.isNotEmpty ? retry : null;
      } catch (e2) {
        debugPrint('WebViewJsBridge mintPoToken retry failed: $e2');
        return null;
      }
    }
  }

  Future<String> _fetchEjsModules() async {
    if (!_preferBundledEjs) {
      try {
        final responses = await Future.wait([
          http.get(Uri.parse(_ejsLib09Url)).timeout(const Duration(seconds: 6)),
          http.get(Uri.parse(_ejsCore09Url)).timeout(const Duration(seconds: 6)),
        ]);
        if (responses[0].statusCode == 200 && responses[1].statusCode == 200) {
          final libSha = sha256.convert(responses[0].bodyBytes).toString();
          final coreSha = sha256.convert(responses[1].bodyBytes).toString();
          if (libSha == _ejsLib09Sha256 && coreSha == _ejsCore09Sha256) {
            return '''
${responses[0].body}
Object.assign(globalThis, lib);
const __lumenRequire = (id) => {
  if (id === 'meriyah') return globalThis.meriyah || (typeof lib !== 'undefined' && lib.meriyah);
  if (id === 'astring') return globalThis.astring || (typeof lib !== 'undefined' && lib.astring);
  throw new Error('Unsupported module: ' + id);
};
if (typeof globalThis.require !== 'function') globalThis.require = __lumenRequire;
var require = __lumenRequire;
${responses[1].body}
''';
          }
          debugPrint('WebViewJsBridge EJS 0.9.0 SHA-256 mismatch; using bundled EJS');
        }
      } catch (e) {
        debugPrint('WebViewJsBridge EJS 0.9.0 fetch skipped ($e); using bundled EJS');
      }
    }
    return EJSBuilder.getJSModules();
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
      final modules = await _fetchEjsModules();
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
    const errMsg = ev && ev.message ? ev.message : 'EJS worker crashed';
    for (const entry of inflight.values()) {
      entry.reject(new Error(errMsg));
    }
    inflight.clear();
    try { worker.terminate(); } catch (_) {}
    if (window.__lumenEjsWorker === worker) {
      window.__lumenEjsWorker = null;
      window.__lumenSolveInWorker = null;
    }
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

  static bool _isAllowedBridgeUrl(String rawUrl) {
    if (rawUrl == 'about:blank') return true;
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || uri.scheme != 'https') return false;
    final host = uri.host.toLowerCase();
    return host == 'youtube.com' ||
        host.endsWith('.youtube.com') ||
        host.endsWith('.googlevideo.com') ||
        host.endsWith('.gstatic.com') ||
        host.endsWith('.google.com');
  }

  static bool _isValidPlayerUri(Uri? uri) {
    if (uri == null || uri.scheme != 'https') return false;
    final host = uri.host.toLowerCase();
    return (host == 'www.youtube.com' || host == 'youtube.com') &&
        uri.path.startsWith('/s/player/');
  }

  String? _extractHash(String playerUrl) =>
      _hashRegex.firstMatch(playerUrl)?.group(1);

  String _canonicalIasUrl(String playerUrl) {
    final hash = _extractHash(playerUrl);
    if (hash == null) return playerUrl;
    return 'https://www.youtube.com/s/player/$hash/player_ias.vflset/en_GB/base.js';
  }

  Future<Map<String, dynamic>?> _getZemerConfigForHash(
    String hash, {
    bool forceRefresh = false,
  }) async {
    final stale = _zemerConfigsFetchedAt == null ||
        DateTime.now().difference(_zemerConfigsFetchedAt!) >
            const Duration(hours: 6);
    if (forceRefresh || _zemerConfigs == null || stale) {
      try {
        final resp = await http
            .get(Uri.parse(_zemerConfigsUrl))
            .timeout(const Duration(seconds: 4));
        if (resp.statusCode == 200) {
          final decoded = jsonDecode(resp.body);
          if (decoded is Map<String, dynamic> && decoded['players'] is Map) {
            _zemerConfigs =
                Map<String, dynamic>.from(decoded['players'] as Map);
            _zemerConfigsFetchedAt = DateTime.now();
          }
        }
      } catch (e) {
        debugPrint('WebViewJsBridge zemer-cipher config fetch error: $e');
      }
    }
    final players = _zemerConfigs;
    if (players == null) return null;
    final entry = players[hash];
    if (entry is Map) {
      return Map<String, dynamic>.from(entry);
    }
    return null;
  }

  @override
  Future<int?> resolvePlayerSts(String playerUrl) async {
    final hash = _extractHash(playerUrl);
    if (hash == null) return null;
    final cfg = await _getZemerConfigForHash(hash);
    final sts = cfg?['sts'];
    return sts is num ? sts.toInt() : int.tryParse(sts?.toString() ?? '');
  }

  /// Pre-warms ZemerCipher iframe for [playerUrl] off the hot playback path.
  Future<void> warmPlayerCipher(String playerUrl) async {
    if (!isSupported) return;
    try {
      await _ensureZemerCipherLoaded(playerUrl);
    } catch (_) {}
  }

  Future<bool> _ensureZemerCipherLoaded(String playerUrl) async {
    final hash = _extractHash(playerUrl);
    if (hash == null) return false;
    if (_loadedZemerHash == hash) return true;

    final existingLock = _zemerLoadLock;
    if (existingLock != null) {
      await existingLock;
      return _loadedZemerHash == hash;
    }

    final future = () async {
      final cfg = await _getZemerConfigForHash(hash);
      if (cfg == null) return false;

      final sigExprRaw = cfg['sig']?.toString() ?? '';
      final nClassRaw = cfg['nClass']?.toString() ?? '';
      if (!_sigExprRegex.hasMatch(sigExprRaw) ||
          !_nClassRegex.hasMatch(nClassRaw)) {
        return false;
      }

      final canonicalUrl = _canonicalIasUrl(playerUrl);
      final iasUri = Uri.tryParse(canonicalUrl);
      if (!_isValidPlayerUri(iasUri)) return false;

      final sigExpr = sigExprRaw.replaceAll('INPUT', 'sig');
      final exportCode =
          '; window._lumenSig = function(sig){ try { return $sigExpr; } catch(e) { return null; } }; '
          'window._lumenN = function(n){ try { var u=new g.$nClassRaw("https://x.googlevideo.com/videoplayback?n="+n,true); '
          'var t=u.get("n"); return (t&&t!==n)?t:n; } catch(e) { return n; } }; ';

      final iasUrlJson = jsonEncode(canonicalUrl);
      final exportCodeJson = jsonEncode(exportCode);

      // Fetch player_ias directly inside the same-origin WebView so Chromium uses
      // Brotli compression (~450 KB vs 2.3 MB), native HTTP disk caching, and
      // avoids serializing a 2.3 MB JS string over the Flutter PlatformChannel.
      final ok = await _evalAsync(
        '''
const resp = await fetch($iasUrlJson);
if (!resp.ok) throw new Error('HTTP ' + resp.status + ' loading player_ias');
const playerJs = await resp.text();
const tail = '})(_yt_player);';
const idx = playerJs.indexOf(tail);
if (idx === -1) throw new Error('Player IIFE tail not found');
const modified = playerJs.slice(0, idx) + $exportCodeJson + playerJs.slice(idx);
let frame = document.getElementById('__lumenCipherFrame');
if (frame) frame.remove();
frame = document.createElement('iframe');
frame.id = '__lumenCipherFrame';
frame.style.display = 'none';
(document.body || document.documentElement).appendChild(frame);
const iw = frame.contentWindow;
if (!iw) throw new Error('Cipher iframe missing contentWindow');
iw.eval(modified);
return typeof iw._lumenSig === 'function' && typeof iw._lumenN === 'function';
''',
        timeout: const Duration(seconds: 15),
      );
      if (ok == true) {
        _loadedZemerHash = hash;
        debugPrint('WebViewJsBridge: ZemerCipher ready for player $hash');
        return true;
      }
      return false;
    }();

    _zemerLoadLock = future;
    try {
      return await future;
    } catch (e) {
      debugPrint('WebViewJsBridge ZemerCipher load failed: $e');
      return false;
    } finally {
      _zemerLoadLock = null;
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

    // 1. ZemerCipher + canonical player_ias inside isolated same-origin iframe
    // (BitChord's fast path; avoids EJS AST & player_es6_tcl DOM issues).
    try {
      final zemerReady = await _ensureZemerCipherLoaded(playerUrl);
      if (zemerReady) {
        final sigJson = jsonEncode(encryptedSig);
        final nJson = jsonEncode(nParam);
        final res = await _evalAsync(
          '''
const frame = document.getElementById('__lumenCipherFrame');
const iw = frame && frame.contentWindow;
if (!iw) throw new Error('Cipher iframe disposed');
const sIn = $sigJson;
const nIn = $nJson;
return {
  sig: sIn ? (iw._lumenSig ? iw._lumenSig(sIn) : null) : null,
  n: nIn ? (iw._lumenN ? iw._lumenN(nIn) : null) : null
};
''',
          timeout: const Duration(seconds: 8),
        );
        if (res is Map) {
          final sig = res['sig'] as String?;
          final n = res['n'] as String?;
          final sigOk =
              encryptedSig == null || encryptedSig.isEmpty || (sig != null && sig.isNotEmpty);
          final nOk = nParam == null || nParam.isEmpty || (n != null && n.isNotEmpty);
          if (sigOk && nOk) {
            return (sig: sig, n: n);
          }
        }
      }
    } catch (e) {
      debugPrint('WebViewJsBridge ZemerCipher solve fallback to EJS: $e');
      _loadedZemerHash = null;
    }

    // 2. Fallback: EJS solver using canonical player_ias.
    final canonicalPlayerUrl = _canonicalIasUrl(playerUrl);
    if (!_isValidPlayerUri(Uri.tryParse(canonicalPlayerUrl))) {
      return (sig: null, n: null);
    }

    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        await _ensureEjsLoaded();

        final playerUrlJson = jsonEncode(canonicalPlayerUrl);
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
          timeout: const Duration(seconds: 12),
        );

        if (res is Map) {
          return (
            sig: res['sig'] as String?,
            n: res['n'] as String?,
          );
        }
        return (sig: null, n: null);
      } catch (e) {
        debugPrint('WebViewJsBridge EJS solve attempt ${attempt + 1} failed: $e');
        _ejsLoaded = false;
        if (attempt == 0 && !_preferBundledEjs) {
          _preferBundledEjs = true;
          continue;
        }
        rethrow;
      }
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
