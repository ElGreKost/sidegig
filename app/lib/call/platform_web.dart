// Browser helpers for the web build.

import 'dart:js_interop';

@JS('isSecureContext')
external bool? get _isSecureContext;

@JS('open')
external JSAny? _open(String url, String target, String features);

/// Whether the page may use the microphone. Browsers allow it only on https (and localhost).
bool get isSecureContext => _isSecureContext ?? false;

/// Opens [url] in a new tab, without handing the new page a way back to this one.
void openInNewTab(String url) {
  _open(url, '_blank', 'noopener,noreferrer');
}
