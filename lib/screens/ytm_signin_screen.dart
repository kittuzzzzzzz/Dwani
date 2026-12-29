import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../providers/dwani_provider.dart';
import '../services/auth_host_allowlist.dart';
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

  static const String _androidChromeUserAgent =
      'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';
  static const String _iosSafariUserAgent =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) '
      'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1';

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
    final ua = defaultTargetPlatform == TargetPlatform.iOS
        ? _iosSafariUserAgent
        : _androidChromeUserAgent;
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(ua)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (mounted) {
              setState(() => _progress = progress / 100.0);
            }
          },
          // Keep credential entry on Google/YouTube auth hosts only;
          // lookalike hosts (music.youtube.com.evil.example) are blocked.
          onNavigationRequest: (request) {
            return ytmAuthAllowlist.allowsNavigation(
                  request.url,
                  isMainFrame: request.isMainFrame,
                )
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
          onUrlChange: (change) async {
            // Exact https host match, never a substring check: a URL that
            // merely mentions music.youtube.com must not trigger capture.
            if (isExactHttpsHost(change.url, 'music.youtube.com') &&
                !_completed &&
                !_verifying) {
              await _tryCaptureCookies(autoTrigger: true);
            }
          },
          onPageFinished: (url) async {
            if (isExactHttpsHost(url, 'music.youtube.com') &&
                !_completed &&
                !_verifying) {
              await _tryCaptureCookies(autoTrigger: true);
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(_loginUrl));
    _webController = controller;
  }

  Future<void> _openInExternalBrowser() async {
    try {
      if (Platform.isWindows) {
        await Process.start(
          'cmd',
          ['/c', 'start', '', _loginUrl],
          mode: ProcessStartMode.detached,
        );
      } else if (Platform.isMacOS) {
        await Process.start(
          'open',
          [_loginUrl],
          mode: ProcessStartMode.detached,
        );
      } else if (Platform.isLinux) {
        await Process.start(
          'xdg-open',
          [_loginUrl],
          mode: ProcessStartMode.detached,
        );
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Opened Google Sign-In in your browser. Copy your music.youtube.com cookie or cURL after signing in.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not open browser automatically.'),
          ),
        );
      }
    }
  }

  Future<void> _tryCaptureCookies({bool autoTrigger = false}) async {
    if (_verifying || _completed) return;
    setState(() => _verifying = true);
    try {
      String? cookies;
      if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS)) {
        cookies = await _cookieChannel.invokeMethod<String>(
          'getCookies',
          {'url': 'https://music.youtube.com'},
        );
      }
      // document.cookie belongs to whatever page is currently loaded, so
      // only read it while the WebView is exactly on https://music.youtube.com.
      // (The native channel above is queried for that fixed origin, so its
      // result is origin-scoped by the platform cookie store.)
      final currentUrl = await _webController?.currentUrl();
      if ((cookies == null || YtMusicService.extractSapisid(cookies) == null) &&
          _webController != null &&
          isExactHttpsHost(currentUrl, 'music.youtube.com')) {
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
            const SnackBar(
              content: Text('Signed in with Google for personalized content!'),
            ),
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
    final cookie = await showDialog<String>(
      context: context,
      builder: (_) => const _ManualCookieDialog(),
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
        const SnackBar(
          content: Text('Signed in with Google for personalized content!'),
        ),
      );
      Navigator.of(context).pop(true);
    } else {
      final err = context.read<DwaniAuthProvider>().error ?? 'Invalid cookie.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text('Sign in with Google'),
        actions: [
          IconButton(
            tooltip: 'Paste Cookie or cURL',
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
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: (constraints.maxHeight - 40).clamp(0.0, 9999.0),
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: AuroraGlassCard(
                          padding: const EdgeInsets.all(20),
                          accentBorderColor:
                              glass.accentPrimary.withValues(alpha: 0.30),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 58,
                                height: 58,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: LinearGradient(
                                    colors: glass.activePillGradient,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: glass.accentPrimary
                                          .withValues(alpha: 0.28),
                                      blurRadius: 16,
                                    ),
                                  ],
                                ),
                                child: Center(
                                  child: Container(
                                    width: 52,
                                    height: 52,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: isDark
                                          ? glass.sheetBackground
                                          : theme.scaffoldBackgroundColor,
                                    ),
                                    child: Center(
                                      child: Text(
                                        'G',
                                        style: TextStyle(
                                          fontSize: 26,
                                          fontWeight: FontWeight.w800,
                                          color: glass.accentPrimary,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Google Account',
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: isDark ? Colors.white : null,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Sign in with your Google account for personalized content.',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: glass.subtleText,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  color: (isDark ? Colors.white : Colors.black)
                                      .withValues(alpha: 0.05),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _BenefitLine(
                                      icon: Icons.auto_awesome_rounded,
                                      color: glass.accentPrimary,
                                      text:
                                          'Personalized mixes & Listen Again picks',
                                    ),
                                    const SizedBox(height: 8),
                                    _BenefitLine(
                                      icon: Icons.favorite_rounded,
                                      color: glass.accentSecondary,
                                      text:
                                          'Sync liked songs, playlists & subscribed artists',
                                    ),
                                    const SizedBox(height: 8),
                                    _BenefitLine(
                                      icon: Icons.public_rounded,
                                      color: glass.accentTertiary,
                                      text:
                                          'Sign in on music.youtube.com, then paste Cookie or Copy as cURL',
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                              Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                alignment: WrapAlignment.center,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: _openInExternalBrowser,
                                    icon:
                                        const Icon(Icons.open_in_browser_rounded),
                                    label: const Text('Open in Browser'),
                                  ),
                                  FilledButton.icon(
                                    onPressed: _showManualCookieDialog,
                                    icon: const Icon(Icons.key_rounded),
                                    label: const Text('Paste Cookie / cURL'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

class _BenefitLine extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;

  const _BenefitLine({
    required this.icon,
    required this.color,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 17, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

class _ManualCookieDialog extends StatefulWidget {
  const _ManualCookieDialog();

  @override
  State<_ManualCookieDialog> createState() => _ManualCookieDialogState();
}

class _ManualCookieDialogState extends State<_ManualCookieDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Sign in with Google Cookie'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Paste your music.youtube.com Cookie header, DevTools "Copy as cURL", JSON cookie export, or cookies.txt (must include SAPISID):',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              maxLines: 3,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'SAPISID=...; SID=...; or curl ...',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: const Text('Sign In'),
        ),
      ],
    );
  }
}
