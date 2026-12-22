import 'dart:io';

/// Directory for the encrypted AeroVerse store.
///
/// On Android, `Directory.systemTemp` is the app's code cache, which Android can clear when the app is
/// updated. The store is kept in the app's `no_backup` directory instead, so saved chats, safety reports,
/// and the store key survive updates and stay out of device backups. Files left in the earlier cache
/// location are copied once, together with their key, and removed after the copy is checked.
///
/// On iOS, `Directory.systemTemp` is the app's temporary directory, which iOS can clear.
/// The store is kept in `Library/Application Support` instead, which stays until the app is removed.
Directory aeroverseStoreDirectory({Directory? temp, bool? android, bool? ios}) {
  final cache = temp ?? Directory.systemTemp;
  final isAndroid = android ?? Platform.isAndroid;
  final isIOS = ios ?? Platform.isIOS;
  final legacy = Directory('${cache.path}${Platform.pathSeparator}aeroverse-store');
  if (isIOS && !isAndroid) {
    final support = Directory(
      '${cache.parent.path}${Platform.pathSeparator}Library${Platform.pathSeparator}Application Support${Platform.pathSeparator}aeroverse-store',
    );
    migrateStore(legacy, support);
    return support;
  }
  if (!isAndroid) {
    return legacy;
  }
  final target = Directory(
    '${cache.parent.path}${Platform.pathSeparator}no_backup${Platform.pathSeparator}aeroverse-store',
  );
  migrateStore(legacy, target);
  return target;
}

void migrateStore(Directory legacy, Directory target) {
  try {
    if (!legacy.existsSync()) {
      return;
    }
    final targetKey = File('${target.path}${Platform.pathSeparator}store.key');
    final legacyKey = File('${legacy.path}${Platform.pathSeparator}store.key');
    if (targetKey.existsSync() || !legacyKey.existsSync()) {
      return;
    }
    target.createSync(recursive: true);
    final files = legacy.listSync().whereType<File>().toList();
    for (final file in files) {
      final name = file.uri.pathSegments.last;
      if (name == 'store.key') {
        continue;
      }
      file.copySync('${target.path}${Platform.pathSeparator}$name');
    }
    legacyKey.copySync(targetKey.path);
    for (final file in files) {
      final name = file.uri.pathSegments.last;
      final copied = File('${target.path}${Platform.pathSeparator}$name');
      if (!copied.existsSync() || copied.lengthSync() != file.lengthSync()) {
        throw const FileSystemException('Store copy could not be checked.');
      }
    }
    for (final file in files) {
      file.deleteSync();
    }
  } catch (_) {
    // The earlier files stay where they are if the copy fails.
  }
}
