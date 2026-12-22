import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'aead.dart';
import 'store_location.dart';

/// Encrypted files in the same directory and with the same key as the cabin store.
class LocalFileStore {
  LocalFileStore({Directory? dir})
      : dir = dir ?? aeroverseStoreDirectory();

  final Directory dir;

  File _file(String name) => File('${dir.path}${Platform.pathSeparator}$name');

  Uint8List? _key() {
    final file = _file('store.key');
    if (!file.existsSync()) {
      return null;
    }
    final bytes = file.readAsBytesSync();
    return bytes.length == 32 ? Uint8List.fromList(bytes) : null;
  }

  Uint8List _keyOrCreate() {
    final existing = _key();
    if (existing != null) {
      return existing;
    }
    dir.createSync(recursive: true);
    final random = Random.secure();
    final created = Uint8List.fromList(List<int>.generate(32, (_) => random.nextInt(256)));
    _file('store.key').writeAsBytesSync(created, flush: true);
    return created;
  }

  /// Returns the decoded JSON, or null if the file is missing.
  /// Throws if the file exists but cannot be authenticated.
  Object? read(String name, String aad) {
    final file = _file(name);
    if (!file.existsSync()) {
      return null;
    }
    final key = _key();
    if (key == null) {
      throw StateError('store key missing');
    }
    final bytes = file.readAsBytesSync();
    if (bytes.length < 12 + 16) {
      throw StateError('file too short');
    }
    final plain = open(
      key,
      Uint8List.fromList(bytes.sublist(0, 12)),
      Uint8List.fromList(utf8.encode(aad)),
      Uint8List.fromList(bytes.sublist(12)),
    );
    return jsonDecode(utf8.decode(plain));
  }

  void write(String name, String aad, Object value) {
    dir.createSync(recursive: true);
    final key = _keyOrCreate();
    final random = Random.secure();
    final nonce = Uint8List.fromList(List<int>.generate(12, (_) => random.nextInt(256)));
    final sealed = seal(
      key,
      nonce,
      Uint8List.fromList(utf8.encode(aad)),
      Uint8List.fromList(utf8.encode(jsonEncode(value))),
    );
    final file = _file(name);
    final tmp = File('${file.path}.tmp');
    final out = BytesBuilder(copy: false)
      ..add(nonce)
      ..add(sealed);
    tmp.writeAsBytesSync(out.takeBytes(), flush: true);
    if (file.existsSync()) {
      file.deleteSync();
    }
    tmp.renameSync(file.path);
  }

  void delete(String name) {
    final file = _file(name);
    if (file.existsSync()) {
      file.deleteSync();
    }
  }
}
