import 'dart:js_interop';

List<String> browserFileNames(String prefix) => <String>[
  for (var i = 0; i < _storage.length; i++) ?_storage.key(i),
].where((name) => name.startsWith(prefix)).toList();

String? readBrowserFile(String name) => _storage.getItem(name);
void writeBrowserFile(String name, String text) => _storage.setItem(name, text);
void deleteBrowserFile(String name) => _storage.removeItem(name);

@JS('localStorage')
external _Storage get _storage;

extension type _Storage._(JSObject _) implements JSObject {
  external int get length;
  external String? key(int index);
  external String? getItem(String name);
  external void setItem(String name, String text);
  external void removeItem(String name);
}
