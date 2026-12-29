import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../providers/dwani_provider.dart';
import '../services/auth_host_allowlist.dart';
import '../services/jiosaavn_service.dart';
import '../theme/dwani_theme.dart';
import '../widgets/aurora_glass.dart';

const Color _kJioSaavnTeal = Color(0xFF2BC5B4);

class JioSaavnSignInScreen extends StatefulWidget {
  const JioSaavnSignInScreen({super.key});

  @override
  State<JioSaavnSignInScreen> createState() => _JioSaavnSignInScreenState();
}

class _JioSaavnSignInScreenState extends State<JioSaavnSignInScreen> {
  static const String _loginUrl = JioSaavnService.loginUrl;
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

  bool _isPostLoginJioSaavnUrl(String url) {
    // Exact https host (apex/www only, where session cookies are captured),
    // never a substring check: jiosaavn.com.evil.example must not trigger
    // cookie capture.
    if (!jioSaavnCookieCaptureHosts
        .any((host) => isExactHttpsHost(url, host))) {
      return false;
    }
    final path = Uri.parse(url).path.toLowerCase();
    return !path.startsWith('/login') &&
        !path.startsWith('/signup') &&
        !path.startsWith('/forgot');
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
          // Keep credential entry on jiosaavn.com (or a true subdomain);
          // lookalike hosts are blocked.
          onNavigationRequest: (request) {
            return jioSaavnAuthAllowlist.allowsNavigation(
                  request.url,
                  isMainFrame: request.isMainFrame,
                )
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
          onUrlChange: (change) async {
            final url = change.url ?? '';
            if (_isPostLoginJioSaavnUrl(url) && !_completed && !_verifying) {
              await _tryCaptureCookies(autoTrigger: true);
            }
          },
          onPageFinished: (url) async {
            if (_isPostLoginJioSaavnUrl(url) && !_completed && !_verifying) {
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
              'Opened JioSaavn Sign-In in your browser. Copy your jiosaavn.com cookie or cURL after signing in.',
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
          {'url': JioSaavnService.webOrigin},
        );
      }
      // document.cookie belongs to whatever page is currently loaded, so
      // only read it while the WebView is exactly on an https JioSaavn
      // capture host. (The native channel above is queried for the fixed
      // JioSaavnService.webOrigin, so its result is origin-scoped by the
      // platform cookie store.)
      final currentUrl = await _webController?.currentUrl();
      if ((cookies == null || !JioSaavnService.hasSessionCookie(cookies)) &&
          _webController != null &&
          jioSaavnCookieCaptureHosts
              .any((host) => isExactHttpsHost(currentUrl, host))) {
        final jsCookies = await _webController!
            .runJavaScriptReturningResult('document.cookie');
        final raw = jsCookies.toString();
        final cleanedJs = raw.startsWith('"') && raw.endsWith('"')
            ? raw.substring(1, raw.length - 1)
            : raw;
        if (cleanedJs.trim().isNotEmpty) {
          cookies = (cookies != null && cookies.trim().isNotEmpty)
              ? '$cookies; $cleanedJs'
              : cleanedJs;
        }
      }

      final hasCookie = cookies != null && cookies.trim().isNotEmpty;
      final looksAuthenticated =
          hasCookie && JioSaavnService.hasSessionCookie(cookies);

      if (looksAuthenticated || (!autoTrigger && hasCookie)) {
        if (!mounted) return;
        final jioSaavn = context.read<DwaniJioSaavnProvider>();
        final ok = await jioSaavn.signInWithCookie(cookies);
        if (!mounted) return;
        if (ok) {
          _completed = true;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Signed in to JioSaavn! Syncing your playlists and Liked Songs.',
              ),
            ),
          );
          Navigator.of(context).pop(true);
          return;
        } else if (!autoTrigger) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                jioSaavn.errorMessage ??
                    'Sign-in not detected yet. Complete JioSaavn login first.',
              ),
            ),
          );
        }
      } else if (!autoTrigger && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Sign-in not detected yet. Complete JioSaavn login first or paste your cookie.',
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
      builder: (_) => const _ManualJioSaavnCookieDialog(),
    );
    if (cookie == null || cookie.isEmpty || !mounted) return;
    final jioSaavn = context.read<DwaniJioSaavnProvider>();
    final ok = await jioSaavn.signInWithCookie(cookie);
    if (!mounted) return;
    if (ok) {
      _completed = true;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Signed in to JioSaavn!'),
        ),
      );
      Navigator.of(context).pop(true);
    } else {
      final err = jioSaavn.errorMessage ?? 'Invalid JioSaavn cookie.';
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
        title: const Text('Sign in to JioSaavn'),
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
                  color: _kJioSaavnTeal,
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
                              _kJioSaavnTeal.withValues(alpha: 0.35),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 58,
                                height: 58,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: _kJioSaavnTeal.withValues(alpha: 0.16),
                                  border: Border.all(
                                    color: _kJioSaavnTeal.withValues(alpha: 0.45),
                                  ),
                                ),
                                child: const Icon(
                                  Icons.music_note_rounded,
                                  color: _kJioSaavnTeal,
                                  size: 30,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'JioSaavn Account',
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: isDark ? Colors.white : null,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Sign in to your JioSaavn account to sync and play your playlists and Liked Songs in Spotune.',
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
                                    _JioSaavnBenefitLine(
                                      icon: Icons.queue_music_rounded,
                                      color: _kJioSaavnTeal,
                                      text: 'Import your personal JioSaavn playlists',
                                    ),
                                    const SizedBox(height: 8),
                                    _JioSaavnBenefitLine(
                                      icon: Icons.favorite_rounded,
                                      color: glass.accentSecondary,
                                      text: 'Access & shuffle your JioSaavn Liked Songs',
                                    ),
                                    const SizedBox(height: 8),
                                    _JioSaavnBenefitLine(
                                      icon: Icons.public_rounded,
                                      color: glass.accentPrimary,
                                      text:
                                          'Sign in on jiosaavn.com, then paste Cookie or Copy as cURL',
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
                                    icon: const Icon(
                                      Icons.open_in_browser_rounded,
                                    ),
                                    label: const Text('Open in Browser'),
                                  ),
                                  FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: _kJioSaavnTeal,
                                    ),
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

class _JioSaavnBenefitLine extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;

  const _JioSaavnBenefitLine({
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

class _ManualJioSaavnCookieDialog extends StatefulWidget {
  const _ManualJioSaavnCookieDialog();

  @override
  State<_ManualJioSaavnCookieDialog> createState() =>
      _ManualJioSaavnCookieDialogState();
}

class _ManualJioSaavnCookieDialogState
    extends State<_ManualJioSaavnCookieDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Sign in with JioSaavn Cookie'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Paste your www.jiosaavn.com Cookie header, DevTools "Copy as cURL", JSON cookie export, or cookies.txt:',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              maxLines: 3,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'L=...; I=...; user_id=...; or curl ...',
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
          style: FilledButton.styleFrom(backgroundColor: _kJioSaavnTeal),
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: const Text('Sign In'),
        ),
      ],
    );
  }
}
