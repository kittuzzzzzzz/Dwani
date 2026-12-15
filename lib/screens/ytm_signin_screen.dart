import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../providers/dwani_provider.dart';
import '../services/ytmusic_service.dart';
import '../theme/dwani_theme.dart';
import '../widgets/aurora_glass.dart';

class YtmSignInScreen extends StatefulWidget {
  const YtmSignInScreen({super.key});

  @override
  State<YtmSignInScreen> createState() => _YtmSignInScreenState();
}

class _YtmSignInScreenState extends State<YtmSignInScreen> {
  static const String _loginUrl =
      'https://accounts.google.com/ServiceLogin?service=youtube&uilel=3&passive=true&continue=https%3A%2F%2Fwww.youtube.com%2Fsignin%3Faction_handle_signin%3Dtrue%26app%3Ddesktop%26hl%3Den%26next%3Dhttps%253A%252F%252Fmusic.youtube.com%252F';
  static const MethodChannel _cookieChannel =
      MethodChannel('com.music.dwani.dwani_music/ytm_cookies');

  WebViewController? _webController;
  double _progress = 0;
  bool _verifying = false;
  bool _completed = false;

  bool get _supportsWebView =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    if (_supportsWebView) {
      _initWebView();
    }
  }

  void _initWebView() {
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (mounted) {
              setState(() => _progress = progress / 100.0);
            }
          },
          onPageFinished: (url) async {
            if (url.contains('music.youtube.com') && !_completed && !_verifying) {
              await _tryCaptureCookies(autoTrigger: true);
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(_loginUrl));
    _webController = controller;
  }

  Future<void> _tryCaptureCookies({bool autoTrigger = false}) async {
    if (_verifying || _completed) return;
    setState(() => _verifying = true);
    try {
      String? cookies;
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        cookies = await _cookieChannel.invokeMethod<String>(
          'getCookies',
          {'url': 'https://music.youtube.com'},
        );
      }
      if ((cookies == null || YtMusicService.extractSapisid(cookies) == null) &&
          _webController != null) {
        final jsCookies = await _webController!
            .runJavaScriptReturningResult('document.cookie');
        final raw = jsCookies.toString();
        cookies = raw.startsWith('"') && raw.endsWith('"')
            ? raw.substring(1, raw.length - 1)
            : raw;
      }

      if (cookies != null && YtMusicService.extractSapisid(cookies) != null) {
        if (!mounted) return;
        final country = context.read<DwaniSettingsProvider>().countryCode;
        final ok = await context.read<DwaniAuthProvider>().signInWithCookie(
              cookies,
              countryCode: country,
            );
        if (!mounted) return;
        if (ok) {
          _completed = true;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Signed in to YouTube Music!')),
          );
          Navigator.of(context).pop(true);
          return;
        }
      } else if (!autoTrigger && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Sign-in not detected yet. Complete Google sign-in first or paste your cookie.',
            ),
          ),
        );
      }
    } catch (_) {
      if (!autoTrigger && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not read session cookies yet.')),
        );
      }
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  Future<void> _showManualCookieDialog() async {
    final controller = TextEditingController();
    try {
      final cookie = await showDialog<String>(
        context: context,
        builder: (dCtx) => AlertDialog(
          title: const Text('Sign in with Cookie'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Paste the Cookie header from a signed-in music.youtube.com session (must include SAPISID):',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                maxLines: 3,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'SAPISID=...; SID=...; ...',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dCtx, controller.text.trim()),
              child: const Text('Sign In'),
            ),
          ],
        ),
      );
      if (cookie == null || cookie.isEmpty || !mounted) return;
      final country = context.read<DwaniSettingsProvider>().countryCode;
      final ok = await context.read<DwaniAuthProvider>().signInWithCookie(
            cookie,
            countryCode: country,
          );
      if (!mounted) return;
      if (ok) {
        _completed = true;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Signed in to YouTube Music!')),
        );
        Navigator.of(context).pop(true);
      } else {
        final err = context.read<DwaniAuthProvider>().error ?? 'Invalid cookie.';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
      }
    } finally {
      controller.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text('YouTube Music Sign In'),
        actions: [
          IconButton(
            tooltip: 'Paste Cookie',
            icon: const Icon(Icons.key_rounded),
            onPressed: _showManualCookieDialog,
          ),
          if (_supportsWebView)
            TextButton(
              onPressed: _verifying
                  ? null
                  : () => _tryCaptureCookies(autoTrigger: false),
              child: _verifying
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Verify'),
            ),
        ],
        bottom: _supportsWebView && _progress < 1.0
            ? PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: LinearProgressIndicator(
                  value: _progress,
                  color: glass.accentPrimary,
                ),
              )
            : null,
      ),
      body: _supportsWebView && _webController != null
          ? WebViewWidget(controller: _webController!)
          : AuroraBackground(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: AuroraGlassCard(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: glass.accentPrimary.withValues(alpha: 0.14),
                            border: Border.all(
                              color: glass.accentPrimary.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Icon(
                            Icons.account_circle_outlined,
                            size: 36,
                            color: glass.accentPrimary,
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Embedded WebView sign-in is available on Android & iOS.\nOn desktop, you can sign in by pasting your YouTube Music cookie.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          onPressed: _showManualCookieDialog,
                          icon: const Icon(Icons.key_rounded),
                          label: const Text('Paste Cookie'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
