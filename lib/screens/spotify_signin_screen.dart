import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../providers/dwani_provider.dart';
import '../services/auth_host_allowlist.dart';
import '../services/spotify_service.dart';
import '../theme/dwani_theme.dart';
import '../widgets/aurora_glass.dart';

const Color _kSpotifyGreen = Color(0xFF1DB954);

class SpotifySignInScreen extends StatefulWidget {
  const SpotifySignInScreen({super.key});

  @override
  State<SpotifySignInScreen> createState() => _SpotifySignInScreenState();
}

class _SpotifySignInScreenState extends State<SpotifySignInScreen> {
  WebViewController? _webController;
  late String _codeVerifier;
  late String _state;
  late Uri _authorizeUri;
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
    _prepareAuthSession();
    if (_supportsWebView) {
      _initWebView();
    }
  }

  void _prepareAuthSession() {
    final spotify = context.read<DwaniSpotifyProvider>();
    _codeVerifier = SpotifyService.generateCodeVerifier();
    _state = SpotifyService.generateState();
    final challenge = SpotifyService.computeCodeChallenge(_codeVerifier);
    _authorizeUri = SpotifyService.buildAuthorizeUri(
      clientId: spotify.clientId,
      redirectUri: spotify.redirectUri,
      codeChallenge: challenge,
      state: _state,
    );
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
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri != null &&
                SpotifyService.isRedirectCallbackUri(
                  uri,
                  redirectUri: context.read<DwaniSpotifyProvider>().redirectUri,
                )) {
              if (!_completed && !_verifying) {
                _handleCallbackInput(request.url);
              }
              return NavigationDecision.prevent;
            }
            // Keep credential entry on Spotify auth hosts only; lookalike
            // hosts (accounts.spotify.com.evil.example) are blocked.
            return spotifyAuthAllowlist.allowsNavigation(
                  request.url,
                  isMainFrame: request.isMainFrame,
                )
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
          onUrlChange: (change) {
            final url = change.url ?? '';
            final uri = Uri.tryParse(url);
            if (uri != null &&
                SpotifyService.isRedirectCallbackUri(
                  uri,
                  redirectUri: context.read<DwaniSpotifyProvider>().redirectUri,
                ) &&
                !_completed &&
                !_verifying) {
              _handleCallbackInput(url);
            }
          },
        ),
      )
      ..loadRequest(_authorizeUri);
    _webController = controller;
  }

  Future<void> _openInExternalBrowser() async {
    final url = _authorizeUri.toString();
    try {
      if (Platform.isWindows) {
        await Process.start(
          'cmd',
          ['/c', 'start', '', url],
          mode: ProcessStartMode.detached,
        );
      } else if (Platform.isMacOS) {
        await Process.start(
          'open',
          [url],
          mode: ProcessStartMode.detached,
        );
      } else if (Platform.isLinux) {
        await Process.start(
          'xdg-open',
          [url],
          mode: ProcessStartMode.detached,
        );
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Opened Spotify Sign-In in your browser. After approving, copy the redirected dwani-spotify://callback URL and paste it here.',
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

  Future<void> _handleCallbackInput(
    String rawInput, {
    bool asAccessToken = false,
  }) async {
    if (_verifying || _completed) return;
    final spotify = context.read<DwaniSpotifyProvider>();
    final messenger = ScaffoldMessenger.of(context);

    setState(() => _verifying = true);
    try {
      if (asAccessToken) {
        final ok = await spotify.signInWithAccessToken(rawInput);
        if (!mounted) return;
        if (ok) {
          _completed = true;
          messenger.showSnackBar(
            const SnackBar(
              content: Text(
                'Signed in to Spotify! Syncing your playlists and Liked Songs.',
              ),
            ),
          );
          Navigator.of(context).pop(true);
        } else {
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                spotify.errorMessage ?? 'Invalid Spotify OAuth access token.',
              ),
            ),
          );
        }
        return;
      }

      final params = SpotifyService.extractCallbackParams(
        rawInput,
        redirectUri: spotify.redirectUri,
      );
      if (params.error != null && params.error!.isNotEmpty) {
        messenger.showSnackBar(
          SnackBar(
            content: Text('Spotify sign-in cancelled: ${params.error}'),
          ),
        );
        return;
      }
      // Require an exact state match: a missing/empty state is rejected
      // too, so a callback this sign-in attempt never initiated cannot
      // complete the flow (login CSRF).
      if (!SpotifyService.isValidCallbackState(params.state, _state)) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Spotify callback state mismatch. Please retry sign-in.',
            ),
          ),
        );
        return;
      }
      final code = params.code;
      if (code == null || code.isEmpty) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Could not find an authorization code in that URL.',
            ),
          ),
        );
        return;
      }

      final ok = await spotify.completeOAuthLogin(
        code: code,
        codeVerifier: _codeVerifier,
        clientId: spotify.clientId,
        redirectUri: spotify.redirectUri,
      );
      if (!mounted) return;
      if (ok) {
        _completed = true;
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Signed in to Spotify! Syncing your playlists and Liked Songs.',
            ),
          ),
        );
        Navigator.of(context).pop(true);
      } else {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              spotify.errorMessage ?? 'Could not complete Spotify sign-in.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  Future<void> _showManualAuthDialog() async {
    final result = await showDialog<({String value, bool isToken})>(
      context: context,
      builder: (_) => const _ManualSpotifyAuthDialog(),
    );
    if (result == null || result.value.isEmpty || !mounted) return;
    await _handleCallbackInput(
      result.value,
      asAccessToken: result.isToken,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    final spotify = context.watch<DwaniSpotifyProvider>();

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text('Sign in to Spotify'),
        actions: [
          IconButton(
            tooltip: 'Paste Callback URL or Token',
            icon: const Icon(Icons.key_rounded),
            onPressed: _verifying ? null : _showManualAuthDialog,
          ),
          if (_supportsWebView && _webController != null)
            IconButton(
              tooltip: 'Reload Spotify Login',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _verifying
                  ? null
                  : () {
                      _prepareAuthSession();
                      _webController!.loadRequest(_authorizeUri);
                    },
            ),
        ],
        bottom: _supportsWebView && _progress < 1.0
            ? PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: LinearProgressIndicator(
                  value: _progress,
                  color: _kSpotifyGreen,
                ),
              )
            : null,
      ),
      body: _supportsWebView && _webController != null
          ? Stack(
              children: [
                WebViewWidget(controller: _webController!),
                if (_verifying)
                  Container(
                    color: Colors.black.withValues(alpha: 0.45),
                    child: const Center(
                      child: CircularProgressIndicator(color: _kSpotifyGreen),
                    ),
                  ),
              ],
            )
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
                              _kSpotifyGreen.withValues(alpha: 0.35),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 58,
                                height: 58,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: _kSpotifyGreen.withValues(alpha: 0.16),
                                  border: Border.all(
                                    color:
                                        _kSpotifyGreen.withValues(alpha: 0.45),
                                  ),
                                ),
                                child: const Icon(
                                  Icons.graphic_eq_rounded,
                                  color: _kSpotifyGreen,
                                  size: 30,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Spotify Account (OAuth PKCE)',
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: isDark ? Colors.white : null,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Authorize Spotune with your Spotify account to sync playlists, Liked Songs, and search tracks.',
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
                                    const _SpotifyBenefitLine(
                                      icon: Icons.queue_music_rounded,
                                      color: _kSpotifyGreen,
                                      text:
                                          'Import & play your personal Spotify playlists',
                                    ),
                                    const SizedBox(height: 8),
                                    _SpotifyBenefitLine(
                                      icon: Icons.favorite_rounded,
                                      color: glass.accentSecondary,
                                      text:
                                          'Access & shuffle your Spotify Liked Songs',
                                    ),
                                    const SizedBox(height: 8),
                                    _SpotifyBenefitLine(
                                      icon: Icons.lock_outline_rounded,
                                      color: glass.accentPrimary,
                                      text:
                                          'Client ID: ${spotify.clientId} • Redirect: ${spotify.redirectUri}',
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
                                    onPressed: _verifying
                                        ? null
                                        : _openInExternalBrowser,
                                    icon: const Icon(
                                      Icons.open_in_browser_rounded,
                                    ),
                                    label: const Text('Open in Browser'),
                                  ),
                                  FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: _kSpotifyGreen,
                                    ),
                                    onPressed: _verifying
                                        ? null
                                        : _showManualAuthDialog,
                                    icon: _verifying
                                        ? const SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Colors.white,
                                            ),
                                          )
                                        : const Icon(Icons.key_rounded),
                                    label:
                                        const Text('Paste Callback / Token'),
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

class _SpotifyBenefitLine extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;

  const _SpotifyBenefitLine({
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

class _ManualSpotifyAuthDialog extends StatefulWidget {
  const _ManualSpotifyAuthDialog();

  @override
  State<_ManualSpotifyAuthDialog> createState() =>
      _ManualSpotifyAuthDialogState();
}

class _ManualSpotifyAuthDialogState extends State<_ManualSpotifyAuthDialog> {
  final TextEditingController _controller = TextEditingController();
  bool _isToken = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Complete Spotify Sign-In'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Callback URL / Code')),
                ButtonSegment(value: true, label: Text('Access Token')),
              ],
              selected: {_isToken},
              onSelectionChanged: (s) => setState(() => _isToken = s.first),
            ),
            const SizedBox(height: 12),
            Text(
              _isToken
                  ? 'Paste a valid Spotify Web API OAuth access token:'
                  : 'Paste the full redirected ${SpotifyService.defaultRedirectUri}?code=...&state=... URL from your browser (the state value is required):',
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              maxLines: 3,
              autofocus: true,
              decoration: InputDecoration(
                hintText: _isToken
                    ? 'BQ...'
                    : '${SpotifyService.defaultRedirectUri}?code=...&state=...',
                border: const OutlineInputBorder(),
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
          style: FilledButton.styleFrom(backgroundColor: _kSpotifyGreen),
          onPressed: () => Navigator.pop(
            context,
            (value: _controller.text.trim(), isToken: _isToken),
          ),
          child: const Text('Sign In'),
        ),
      ],
    );
  }
}
