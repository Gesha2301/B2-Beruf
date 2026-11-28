import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Color(0xFF0F172A),
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Color(0xFF020617),
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const B2BerufApp());
}

class B2BerufApp extends StatelessWidget {
  const B2BerufApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DTB B2 Beruf',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF020617),
      ),
      home: const WebAppShell(),
    );
  }
}

class _LocalDocsServer {
  HttpServer? _server;
  int port = 41739;

  Future<void> start() async {
    try {
      _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 41739);
    } catch (_) {
      _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    }
    port = _server!.port;
    _server!.listen((HttpRequest request) async {
      try {
        var path = request.uri.path;
        if (path.isEmpty || path == '/') {
          path = '/index.html';
        }
        if (path.startsWith('/')) {
          path = path.substring(1);
        }
        if (path.contains('..')) {
          request.response.statusCode = HttpStatus.forbidden;
          await request.response.close();
          return;
        }
        final data = await rootBundle.load('docs/$path');
        request.response.headers.contentType = _mimeTypeFor(path);
        request.response.add(data.buffer.asUint8List());
        await request.response.close();
      } catch (_) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      }
    });
  }

  ContentType _mimeTypeFor(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.html')) {
      return ContentType('text', 'html', charset: 'utf-8');
    }
    if (lower.endsWith('.js') || lower.endsWith('.mjs')) {
      return ContentType('application', 'javascript', charset: 'utf-8');
    }
    if (lower.endsWith('.css')) {
      return ContentType('text', 'css', charset: 'utf-8');
    }
    if (lower.endsWith('.json') || lower.endsWith('.webmanifest')) {
      return ContentType('application', 'json', charset: 'utf-8');
    }
    if (lower.endsWith('.png')) {
      return ContentType('image', 'png');
    }
    if (lower.endsWith('.svg')) {
      return ContentType('image', 'svg+xml');
    }
    if (lower.endsWith('.wav')) {
      return ContentType('audio', 'wav');
    }
    if (lower.endsWith('.mp3')) {
      return ContentType('audio', 'mpeg');
    }
    return ContentType.binary;
  }

  Future<void> stop() async {
    await _server?.close(force: true);
  }
}

class WebAppShell extends StatefulWidget {
  const WebAppShell({super.key});

  @override
  State<WebAppShell> createState() => _WebAppShellState();
}

class _WebAppShellState extends State<WebAppShell> {
  final _LocalDocsServer _server = _LocalDocsServer();
  final FlutterTts _tts = FlutterTts();
  WebViewController? _controller;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _initAll();
  }

  Future<void> _initAll() async {
    await _server.start();

    _tts.setCompletionHandler(() {
      _controller?.runJavaScript('window.__onAndroidTTSEnd?.();');
    });
    _tts.setErrorHandler((_) {
      _controller?.runJavaScript('window.__onAndroidTTSError?.();');
    });

    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF020617))
      ..addJavaScriptChannel(
        'AndroidTTS',
        onMessageReceived: (JavaScriptMessage msg) async {
          try {
            final Map<String, dynamic> data =
                jsonDecode(msg.message) as Map<String, dynamic>;
            final action = data['action']?.toString();
            if (action == 'stop') {
              await _tts.stop();
              return;
            }
            if (action == 'speak') {
              final text = data['text']?.toString() ?? '';
              final rawRate =
                  (data['rate'] is num) ? (data['rate'] as num).toDouble() : 0.95;
              final androidRate = (rawRate * 0.5).clamp(0.3, 0.75);
              await _tts.stop();
              await _tts.setLanguage('de-DE');
              await _tts.setSpeechRate(androidRate);
              await _tts.setPitch(1.0);
              await _tts.speak(text);
            }
          } catch (_) {}
        },
      )
      ..addJavaScriptChannel(
        'AndroidLink',
        onMessageReceived: (JavaScriptMessage msg) async {
          final uri = Uri.tryParse(msg.message);
          if (uri != null) {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          }
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) async {
            await _controller?.runJavaScript('''
              if (!window.__b2LinkHooked) {
                window.__b2LinkHooked = true;
                document.addEventListener('click', function(e) {
                  var a = e.target && e.target.closest ? e.target.closest('a[target="_blank"]') : null;
                  if (a && a.href && !a.href.startsWith('http://127.0.0.1')) {
                    e.preventDefault();
                    window.AndroidLink?.postMessage(a.href);
                  }
                }, true);
              }
            ''');
          },
          onNavigationRequest: (NavigationRequest request) async {
            if (!request.isMainFrame) {
              return NavigationDecision.navigate;
            }
            if (request.url.startsWith('http://127.0.0.1') ||
                request.url.startsWith('about:')) {
              return NavigationDecision.navigate;
            }
            final uri = Uri.tryParse(request.url);
            if (uri != null) {
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            }
            return NavigationDecision.prevent;
          },
        ),
      );

    if (controller.platform is AndroidWebViewController) {
      await (controller.platform as AndroidWebViewController)
          .setMediaPlaybackRequiresUserGesture(false);
    }

    await controller.loadRequest(
      Uri.parse('http://127.0.0.1:${_server.port}/index.html'),
    );

    if (mounted) {
      setState(() {
        _controller = controller;
        _ready = true;
      });
    }
  }

  @override
  void dispose() {
    _tts.stop();
    _server.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? _) async {
        if (didPop) return;
        final controller = _controller;
        if (controller != null) {
          if (await controller.canGoBack()) {
            await controller.goBack();
            return;
          }
          try {
            final res = await controller.runJavaScriptReturningResult(
              'window.__b2HandleAndroidBack ? window.__b2HandleAndroidBack() : false',
            );
            if (res == true || res.toString() == 'true') {
              return;
            }
          } catch (_) {}
        }
        await SystemNavigator.pop();
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF020617),
        body: SafeArea(
          child: _ready && _controller != null
              ? WebViewWidget(controller: _controller!)
              : const Center(
                  child: CircularProgressIndicator(),
                ),
        ),
      ),
    );
  }
}
