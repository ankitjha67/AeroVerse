import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'sha256.dart';

const String pinnedKeyId = 'local-root-v1';

List<int> pinnedPackRoot() => utf8.encode('aeroverse-local-pack-root-v1');

class PackAsset {
  PackAsset({
    required this.assetId,
    required this.sha256,
    required this.sizeBytes,
    required this.required,
    this.expiry = '',
  });

  final String assetId;
  final String sha256;
  final int sizeBytes;
  final bool required;
  final String expiry;
}

class PackManifest {
  PackManifest({
    required this.packId,
    required this.version,
    required this.schemaVersion,
    required this.signatureKeyId,
    required this.assets,
    this.signature = '',
  });

  final String packId;
  final String version;
  final int schemaVersion;
  final String signatureKeyId;
  final List<PackAsset> assets;
  String signature;
}

String canonicalManifest(PackManifest manifest) {
  final parts = <String>[
    manifest.packId,
    manifest.version,
    manifest.schemaVersion.toString(),
    manifest.signatureKeyId,
  ];
  final assets = List<PackAsset>.from(manifest.assets)
    ..sort((a, b) => a.assetId.compareTo(b.assetId));
  for (final asset in assets) {
    parts.add(
      <String>[
        asset.assetId,
        asset.sha256,
        asset.sizeBytes.toString(),
        asset.expiry,
        asset.required ? '1' : '0',
      ].join('|'),
    );
  }
  return parts.join('\n');
}

String signManifest(PackManifest manifest) {
  return hmacSha256Hex(pinnedPackRoot(), utf8.encode(canonicalManifest(manifest)));
}

class OfflinePack {
  OfflinePack(this.manifest);

  final PackManifest manifest;
  final Map<String, bool> ready = <String, bool>{};
  final Map<String, Uint8List> downloaded = <String, Uint8List>{};
  final Map<String, Uint8List> lastValid = <String, Uint8List>{};
  bool signatureOk = false;

  bool verifySignature() {
    if (manifest.signatureKeyId != pinnedKeyId) {
      signatureOk = false;
      return false;
    }
    signatureOk = constantTimeEquals(signManifest(manifest), manifest.signature);
    return signatureOk;
  }

  bool ingest(String assetId, Uint8List data) {
    if (!signatureOk) {
      return false;
    }
    PackAsset? asset;
    for (final candidate in manifest.assets) {
      if (candidate.assetId == assetId) {
        asset = candidate;
      }
    }
    if (asset == null || data.length != asset.sizeBytes) {
      return false;
    }
    final digest = sha256Hex(data);
    if (digest != asset.sha256) {
      return false;
    }
    downloaded[assetId] = data;
    ready[assetId] = true;
    lastValid[assetId] = data;
    return true;
  }

  bool get isReady {
    if (!signatureOk) {
      return false;
    }
    for (final asset in manifest.assets) {
      if (asset.required && ready[asset.assetId] != true) {
        return false;
      }
    }
    return true;
  }
}

PackManifest sampleManifest(Uint8List payload, {String version = '1'}) {
  final digest = sha256Hex(payload);
  final manifest = PackManifest(
    packId: 'del-bom',
    version: version,
    schemaVersion: 1,
    signatureKeyId: pinnedKeyId,
    assets: <PackAsset>[
      PackAsset(assetId: 'map.bin', sha256: digest, sizeBytes: payload.length, required: true),
    ],
  );
  manifest.signature = signManifest(manifest);
  return manifest;
}

const int maxPackFileBytes = 16 * 1024 * 1024;
const int maxPackAssetBytes = 8 * 1024 * 1024;
const int maxPackAssets = 32;

class PackFileException implements Exception {
  PackFileException(this.reason);
  final String reason;
  @override
  String toString() => reason;
}

class DecodedPack {
  DecodedPack(this.manifest, this.assets);
  final PackManifest manifest;
  final Map<String, Uint8List> assets;
}

bool safeAssetName(String name) {
  if (name.isEmpty || name.length > 64 || name.contains('..')) {
    return false;
  }
  return RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(name);
}

bool assetExpired(String expiry, DateTime now) {
  if (expiry.isEmpty) {
    return false;
  }
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(expiry)) {
    return true;
  }
  final today = now.toUtc().toIso8601String().substring(0, 10);
  return expiry.compareTo(today) < 0;
}

int? packVersionNumber(String version) {
  if (!RegExp(r'^[0-9]{1,9}$').hasMatch(version)) {
    return null;
  }
  return int.parse(version);
}

void _writeU32(BytesBuilder out, int value) {
  out.add(<int>[
    value & 0xff,
    (value >> 8) & 0xff,
    (value >> 16) & 0xff,
    (value >> 24) & 0xff,
  ]);
}

void _writeU16(BytesBuilder out, int value) {
  out.add(<int>[value & 0xff, (value >> 8) & 0xff]);
}

Uint8List encodePackFile(PackManifest manifest, Map<String, Uint8List> assets) {
  final lines = <String>[
    manifest.packId,
    manifest.version,
    manifest.schemaVersion.toString(),
    manifest.signatureKeyId,
    manifest.signature,
    manifest.assets.length.toString(),
  ];
  for (final asset in manifest.assets) {
    lines.addAll(<String>[
      asset.assetId,
      asset.sha256,
      asset.sizeBytes.toString(),
      asset.expiry,
      asset.required ? '1' : '0',
    ]);
  }
  final manifestBytes = utf8.encode('${lines.join('\n')}\n');
  final names = assets.keys.toList()..sort();
  final out = BytesBuilder(copy: false);
  out.add(utf8.encode('AVPACK1\n'));
  _writeU32(out, manifestBytes.length);
  out.add(manifestBytes);
  _writeU32(out, names.length);
  for (final name in names) {
    final nameBytes = utf8.encode(name);
    final data = assets[name]!;
    _writeU16(out, nameBytes.length);
    out.add(nameBytes);
    _writeU32(out, data.length);
    out.add(data);
  }
  return out.takeBytes();
}

class _Reader {
  _Reader(this.bytes);
  final Uint8List bytes;
  int offset = 0;

  int remaining() => bytes.length - offset;

  Uint8List take(int count) {
    if (count < 0 || offset + count > bytes.length) {
      throw PackFileException('incomplete');
    }
    final slice = Uint8List.fromList(bytes.sublist(offset, offset + count));
    offset += count;
    return slice;
  }

  int u32() {
    final raw = take(4);
    return raw[0] | (raw[1] << 8) | (raw[2] << 16) | (raw[3] << 24);
  }

  int u16() {
    final raw = take(2);
    return raw[0] | (raw[1] << 8);
  }
}

DecodedPack decodePackFile(Uint8List bytes) {
  if (bytes.length > maxPackFileBytes) {
    throw PackFileException('too-large');
  }
  final reader = _Reader(bytes);
  final magic = reader.take(8);
  if (utf8.decode(magic, allowMalformed: true) != 'AVPACK1\n') {
    throw PackFileException('malformed');
  }
  final manifestLength = reader.u32();
  if (manifestLength <= 0 || manifestLength > 64 * 1024) {
    throw PackFileException('malformed');
  }
  final manifestText = utf8.decode(reader.take(manifestLength));
  final lines = manifestText.split('\n');
  if (lines.isNotEmpty && lines.last.isEmpty) {
    lines.removeLast();
  }
  if (lines.length < 6) {
    throw PackFileException('malformed');
  }
  final packId = lines[0];
  final version = lines[1];
  final schemaVersion = int.tryParse(lines[2]);
  final keyId = lines[3];
  final signature = lines[4];
  final assetCount = int.tryParse(lines[5]);
  if (packId.isEmpty ||
      packId.length > 64 ||
      schemaVersion == null ||
      assetCount == null ||
      assetCount < 1 ||
      assetCount > maxPackAssets ||
      lines.length != 6 + assetCount * 5) {
    throw PackFileException('malformed');
  }
  final assetsMeta = <PackAsset>[];
  final seen = <String>{};
  for (var i = 0; i < assetCount; i++) {
    final base = 6 + i * 5;
    final assetId = lines[base];
    final digest = lines[base + 1];
    final size = int.tryParse(lines[base + 2]);
    final expiry = lines[base + 3];
    final requiredFlag = lines[base + 4];
    if (!safeAssetName(assetId) ||
        !seen.add(assetId) ||
        digest.length != 64 ||
        size == null ||
        size < 0 ||
        size > maxPackAssetBytes ||
        (requiredFlag != '0' && requiredFlag != '1')) {
      throw PackFileException('malformed');
    }
    assetsMeta.add(
      PackAsset(
        assetId: assetId,
        sha256: digest,
        sizeBytes: size,
        expiry: expiry,
        required: requiredFlag == '1',
      ),
    );
  }
  final fileCount = reader.u32();
  if (fileCount != assetCount) {
    throw PackFileException('incomplete');
  }
  final payload = <String, Uint8List>{};
  for (var i = 0; i < fileCount; i++) {
    final nameLength = reader.u16();
    if (nameLength <= 0 || nameLength > 64) {
      throw PackFileException('malformed');
    }
    final name = utf8.decode(reader.take(nameLength));
    final dataLength = reader.u32();
    if (!safeAssetName(name) || dataLength > maxPackAssetBytes || payload.containsKey(name)) {
      throw PackFileException('malformed');
    }
    if (reader.remaining() < dataLength) {
      throw PackFileException('incomplete');
    }
    payload[name] = reader.take(dataLength);
  }
  if (reader.remaining() != 0) {
    throw PackFileException('malformed');
  }
  return DecodedPack(
    PackManifest(
      packId: packId,
      version: version,
      schemaVersion: schemaVersion,
      signatureKeyId: keyId,
      assets: assetsMeta,
      signature: signature,
    ),
    payload,
  );
}

void writePackAtomic(Directory dir, String name, Uint8List bytes) {
  if (!safeAssetName(name)) {
    throw PackFileException('malformed');
  }
  dir.createSync(recursive: true);
  final target = File('${dir.path}${Platform.pathSeparator}$name');
  final tmp = File('${target.path}.tmp');
  final bak = File('${target.path}.bak');
  tmp.writeAsBytesSync(bytes, flush: true);
  if (bak.existsSync()) {
    bak.deleteSync();
  }
  if (target.existsSync()) {
    target.renameSync(bak.path);
  }
  try {
    tmp.renameSync(target.path);
  } catch (_) {
    if (bak.existsSync() && !target.existsSync()) {
      bak.renameSync(target.path);
    }
    rethrow;
  }
  if (bak.existsSync()) {
    bak.deleteSync();
  }
}
