/// Exact-host allowlists for the in-app sign-in WebViews.
///
/// The sign-in screens used to decide "we are on the provider's site" with
/// substring checks such as `url.contains('music.youtube.com')`, which a
/// lookalike page satisfies trivially (e.g.
/// `https://music.youtube.com.evil.example/` or
/// `https://evil.example/?next=music.youtube.com`). That could trigger
/// cookie capture from, or credential entry on, an attacker page.
///
/// These allowlists instead require:
///  * scheme exactly `https`,
///  * host exactly equal to a listed host (case-insensitive, one optional
///    trailing dot), or — only where a provider is known to bounce between
///    its own subdomains — a true subdomain of a listed registrable domain
///    (`auth.jiosaavn.com` passes, `eviljiosaavn.com` and
///    `jiosaavn.com.evil.example` do not),
///  * no user-info, and no explicit non-443 port.
///
/// Host lists are explicit rather than `*.google.com`-style wildcards:
/// Google/YouTube sign-in only needs the handful of hosts below, and a
/// wildcard would also bless unrelated Google properties (and any future
/// user-content subdomain) inside a credential-entry WebView.
library;

/// An https host allowlist for one sign-in flow.
class AuthHostAllowlist {
  const AuthHostAllowlist({
    required this.exactHosts,
    this.subdomainOf = const <String>{},
    this.hostPatterns = const <RegExp>[],
  });

  /// Hosts allowed verbatim, e.g. `accounts.google.com`.
  final Set<String> exactHosts;

  /// Registrable domains whose true subdomains (and the apex itself) are
  /// allowed. Use only for single-provider domains with no user-content
  /// subdomains.
  final Set<String> subdomainOf;

  /// Additional anchored patterns for hosts that cannot be enumerated,
  /// e.g. Google's per-country accounts hosts. Patterns must match the
  /// whole host.
  final List<RegExp> hostPatterns;

  static String _normalizeHost(String host) {
    var normalized = host.trim().toLowerCase();
    if (normalized.endsWith('.')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return normalized;
  }

  bool allowsHost(String host) {
    final normalized = _normalizeHost(host);
    if (normalized.isEmpty) return false;
    if (exactHosts.contains(normalized)) return true;
    for (final domain in subdomainOf) {
      if (normalized == domain || normalized.endsWith('.$domain')) {
        return true;
      }
    }
    for (final pattern in hostPatterns) {
      if (pattern.hasMatch(normalized)) return true;
    }
    return false;
  }

  /// True only for an https URI on an allowlisted host, with no user-info
  /// and no explicit non-standard port.
  bool allowsUri(Uri? uri) {
    if (uri == null) return false;
    if (uri.scheme.toLowerCase() != 'https') return false;
    if (uri.userInfo.isNotEmpty) return false;
    if (uri.hasPort && uri.port != 443) return false;
    return allowsHost(uri.host);
  }

  bool allowsUrl(String? url) {
    if (url == null || url.isEmpty) return false;
    return allowsUri(Uri.tryParse(url));
  }

  /// Whether a WebView navigation may proceed.
  ///
  /// Only main-frame navigations are gated: sign-in pages legitimately
  /// embed subframe resources (reCAPTCHA, consent widgets, payment/identity
  /// frames) from hosts that are not part of the redirect chain, and
  /// blocking those breaks login. The credential-entry surface and the
  /// redirect chain are the main frame, which is what an attacker would
  /// need to phish or to trigger cookie capture.
  ///
  /// `about:blank` is allowed as a transient main-frame document some
  /// providers pass through during redirects; it has no origin and cookie
  /// capture is separately gated on an exact https host.
  bool allowsNavigation(String url, {required bool isMainFrame}) {
    if (!isMainFrame) return true;
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    if (uri.scheme.toLowerCase() == 'about' &&
        uri.path.toLowerCase() == 'blank') {
      return true;
    }
    return allowsUri(uri);
  }
}

/// True only for `https://<host>/...` with the host matching exactly.
///
/// Used to gate cookie capture: session cookies may only be read while the
/// WebView is actually on the provider origin they belong to.
bool isExactHttpsHost(String? url, String host) {
  if (url == null || url.isEmpty) return false;
  final uri = Uri.tryParse(url);
  if (uri == null) return false;
  if (uri.scheme.toLowerCase() != 'https') return false;
  if (uri.userInfo.isNotEmpty) return false;
  if (uri.hasPort && uri.port != 443) return false;
  return AuthHostAllowlist._normalizeHost(uri.host) ==
      AuthHostAllowlist._normalizeHost(host);
}

/// Google / YouTube Music sign-in.
///
/// Flow in code: `accounts.google.com/ServiceLogin?...continue=
/// www.youtube.com/signin?...next=music.youtube.com/`. The extra hosts are
/// the known main-frame hops of that flow: regional Google accounts hosts
/// (`accounts.google.co.in`, `consent.google.co.in`, ...), the EU consent
/// interstitials, the YouTube account/consent hosts, `m.youtube.com`
/// (the screens send a mobile user-agent, so www may bounce there), and
/// `myaccount.google.com` / `www.google.com` for the security-checkup and
/// account-chooser prompts Google can interpose mid-login. All are exact
/// Google-operated hosts; cookie capture stays gated to
/// `music.youtube.com` only.
final AuthHostAllowlist ytmAuthAllowlist = AuthHostAllowlist(
  exactHosts: const <String>{
    'accounts.google.com',
    'consent.google.com',
    'myaccount.google.com',
    'www.google.com',
    'accounts.youtube.com',
    'consent.youtube.com',
    'youtube.com',
    'www.youtube.com',
    'm.youtube.com',
    'music.youtube.com',
  },
  hostPatterns: <RegExp>[
    // accounts.google.<ccTLD> / consent.google.<ccTLD>, e.g.
    // accounts.google.co.in, accounts.google.de. Anchored, so
    // accounts.google.com.evil.example and accounts.google.evil.example
    // do not match (the suffix is 2-3 letters, optionally .xx).
    RegExp(r'^(accounts|consent)\.google\.[a-z]{2,3}(\.[a-z]{2})?$'),
  ],
);

/// JioSaavn sign-in. Code only references `www.jiosaavn.com`
/// (`JioSaavnService.webOrigin` / `loginUrl`). True subdomains of
/// `jiosaavn.com` are allowed so an auth/SSO subdomain hop does not break
/// login; lookalikes (`eviljiosaavn.com`, `jiosaavn.com.evil.example`)
/// are not. Cookie capture stays gated to the apex/www hosts.
const AuthHostAllowlist jioSaavnAuthAllowlist = AuthHostAllowlist(
  exactHosts: <String>{},
  subdomainOf: <String>{'jiosaavn.com'},
);

/// Hosts session cookies may be captured from for JioSaavn.
const Set<String> jioSaavnCookieCaptureHosts = <String>{
  'jiosaavn.com',
  'www.jiosaavn.com',
};

/// Spotify OAuth sign-in. Authorize URL is on `accounts.spotify.com`
/// (`SpotifyService._accountsBase`); sign-up/help links go to
/// `www.spotify.com`, a completed web login can land on
/// `open.spotify.com`, and `api.spotify.com` is the API host. The
/// `dwani-spotify://callback` redirect is intercepted separately before
/// this allowlist is consulted.
const AuthHostAllowlist spotifyAuthAllowlist = AuthHostAllowlist(
  exactHosts: <String>{
    'accounts.spotify.com',
    'open.spotify.com',
    'api.spotify.com',
    'spotify.com',
    'www.spotify.com',
  },
);
