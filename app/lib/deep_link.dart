// Links into the app: `#/gig/<id>` opens a conversation, `#/gig/<id>/call` opens it with the call
// screen ready (the call itself starts only on a tap: browsers want a tap before the microphone).

class DeepLink {
  const DeepLink({required this.gigId, this.call = false});

  final String gigId;
  final bool call;

  @override
  bool operator ==(Object other) => other is DeepLink && other.gigId == gigId && other.call == call;

  @override
  int get hashCode => Object.hash(gigId, call);

  @override
  String toString() => '#/gig/$gigId${call ? '/call' : ''}';
}

final _linkRe = RegExp(r'^/?gig/([A-Za-z0-9][A-Za-z0-9._-]{0,119})(/call)?/?(?:\?.*)?$');

/// Reads a URL fragment ("#/gig/abc/call", "/gig/abc" or "gig/abc"). Anything else gives null.
DeepLink? parseDeepLink(String? fragment) {
  if (fragment == null) return null;
  var f = fragment.trim();
  if (f.startsWith('#')) f = f.substring(1);
  final m = _linkRe.firstMatch(f);
  if (m == null) return null;
  return DeepLink(gigId: m.group(1)!, call: m.group(2) != null);
}

DeepLink? _launch;

/// Remembers the link the page was opened with, until the board is ready to follow it.
void setLaunchLink(DeepLink? link) => _launch = link;

/// The launch link, once: the first screen that can follow it takes it.
DeepLink? takeLaunchLink() {
  final l = _launch;
  _launch = null;
  return l;
}
