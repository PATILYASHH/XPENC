Never _unsupported() => throw UnsupportedError('Only on XPENC web');

List<String> browserFileNames(String prefix) => _unsupported();
String? readBrowserFile(String name) => _unsupported();
void writeBrowserFile(String name, String text) => _unsupported();
void deleteBrowserFile(String name) => _unsupported();
