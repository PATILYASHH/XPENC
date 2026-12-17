import 'browser_files_io.dart'
    if (dart.library.js_interop) 'browser_files_web.dart'
    as impl;

/// Small text files for XPENC web, which has no folder of its own: kept in
/// the browser's localStorage by name. Throws off the web, and when the
/// browser refuses (storage full or blocked).
List<String> browserFileNames(String prefix) => impl.browserFileNames(prefix);
String? readBrowserFile(String name) => impl.readBrowserFile(name);
void writeBrowserFile(String name, String text) =>
    impl.writeBrowserFile(name, text);
void deleteBrowserFile(String name) => impl.deleteBrowserFile(name);
