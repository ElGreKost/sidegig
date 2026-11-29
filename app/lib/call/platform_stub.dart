// Browser helpers, stub for tests and phone builds (no browser here).

/// Whether the page may use the microphone. Browsers allow it only on https (and localhost).
bool get isSecureContext => true;

/// Opens [url] in a new tab, without handing the new page a way back to this one.
void openInNewTab(String url) {}
