import 'dart:typed_data';

Uint8List seal(Uint8List key, Uint8List nonce, Uint8List aad, Uint8List plaintext) {
  final block0 = _chachaBlock(key, 0, nonce);
  final polyKey = Uint8List.fromList(block0.sublist(0, 32));
  final ciphertext = _xor(key, nonce, 1, plaintext);
  final tag = _poly1305(_macData(aad, ciphertext), polyKey);
  final out = Uint8List(ciphertext.length + 16);
  out.setAll(0, ciphertext);
  out.setAll(ciphertext.length, tag);
  return out;
}

Uint8List open(Uint8List key, Uint8List nonce, Uint8List aad, Uint8List sealed) {
  if (sealed.length < 16) {
    throw StateError('ciphertext too short');
  }
  final ciphertext = sealed.sublist(0, sealed.length - 16);
  final tag = sealed.sublist(sealed.length - 16);
  final block0 = _chachaBlock(key, 0, nonce);
  final polyKey = Uint8List.fromList(block0.sublist(0, 32));
  final expect = _poly1305(_macData(aad, ciphertext), polyKey);
  if (!_eq(expect, tag)) {
    throw StateError('authentication failed');
  }
  return _xor(key, nonce, 1, ciphertext);
}

int _rotl(int value, int bits) {
  final v = value & 0xffffffff;
  return ((v << bits) | (v >> (32 - bits))) & 0xffffffff;
}

void _quarter(List<int> s, int a, int b, int c, int d) {
  s[a] = (s[a] + s[b]) & 0xffffffff;
  s[d] = _rotl(s[d] ^ s[a], 16);
  s[c] = (s[c] + s[d]) & 0xffffffff;
  s[b] = _rotl(s[b] ^ s[c], 12);
  s[a] = (s[a] + s[b]) & 0xffffffff;
  s[d] = _rotl(s[d] ^ s[a], 8);
  s[c] = (s[c] + s[d]) & 0xffffffff;
  s[b] = _rotl(s[b] ^ s[c], 7);
}

int _le32(Uint8List bytes, int offset) {
  return bytes[offset] |
      (bytes[offset + 1] << 8) |
      (bytes[offset + 2] << 16) |
      (bytes[offset + 3] << 24);
}

Uint8List _chachaBlock(Uint8List key, int counter, Uint8List nonce) {
  final state = List<int>.filled(16, 0);
  state[0] = 0x61707865;
  state[1] = 0x3320646e;
  state[2] = 0x79622d32;
  state[3] = 0x6b206574;
  for (var i = 0; i < 8; i++) {
    state[4 + i] = _le32(key, i * 4);
  }
  state[12] = counter & 0xffffffff;
  state[13] = _le32(nonce, 0);
  state[14] = _le32(nonce, 4);
  state[15] = _le32(nonce, 8);
  final working = List<int>.from(state);
  for (var i = 0; i < 10; i++) {
    _quarter(working, 0, 4, 8, 12);
    _quarter(working, 1, 5, 9, 13);
    _quarter(working, 2, 6, 10, 14);
    _quarter(working, 3, 7, 11, 15);
    _quarter(working, 0, 5, 10, 15);
    _quarter(working, 1, 6, 11, 12);
    _quarter(working, 2, 7, 8, 13);
    _quarter(working, 3, 4, 9, 14);
  }
  final out = Uint8List(64);
  for (var i = 0; i < 16; i++) {
    final word = (working[i] + state[i]) & 0xffffffff;
    out[i * 4] = word & 0xff;
    out[i * 4 + 1] = (word >> 8) & 0xff;
    out[i * 4 + 2] = (word >> 16) & 0xff;
    out[i * 4 + 3] = (word >> 24) & 0xff;
  }
  return out;
}

Uint8List _xor(Uint8List key, Uint8List nonce, int counter, Uint8List data) {
  final out = Uint8List(data.length);
  var blockCounter = counter;
  for (var offset = 0; offset < data.length; offset += 64) {
    final block = _chachaBlock(key, blockCounter, nonce);
    blockCounter = (blockCounter + 1) & 0xffffffff;
    final end = (offset + 64 < data.length) ? offset + 64 : data.length;
    for (var i = offset; i < end; i++) {
      out[i] = data[i] ^ block[i - offset];
    }
  }
  return out;
}

BigInt _fromLe(List<int> bytes) {
  var value = BigInt.zero;
  for (var i = bytes.length - 1; i >= 0; i--) {
    value = (value << 8) | BigInt.from(bytes[i]);
  }
  return value;
}

Uint8List _toLe(BigInt value, int length) {
  final out = Uint8List(length);
  var rest = value;
  for (var i = 0; i < length; i++) {
    out[i] = (rest & BigInt.from(0xff)).toInt();
    rest = rest >> 8;
  }
  return out;
}

Uint8List _poly1305(Uint8List msg, Uint8List key) {
  var rBytes = Uint8List.fromList(key.sublist(0, 16));
  var r = _fromLe(rBytes);
  r = r & BigInt.parse('0ffffffc0ffffffc0ffffffc0fffffff', radix: 16);
  final s = _fromLe(key.sublist(16, 32));
  final p = (BigInt.one << 130) - BigInt.from(5);
  var acc = BigInt.zero;
  var offset = 0;
  while (offset < msg.length) {
    final end = (offset + 16 < msg.length) ? offset + 16 : msg.length;
    final block = msg.sublist(offset, end);
    final n = _fromLe(block) + (BigInt.one << (8 * block.length));
    acc = ((acc + n) * r) % p;
    offset += 16;
  }
  acc = (acc + s) & ((BigInt.one << 128) - BigInt.one);
  return _toLe(acc, 16);
}

int _pad16(int length) => (16 - (length % 16)) % 16;

Uint8List _macData(Uint8List aad, Uint8List ciphertext) {
  final out = BytesBuilderCopy();
  out.add(aad);
  out.add(Uint8List(_pad16(aad.length)));
  out.add(ciphertext);
  out.add(Uint8List(_pad16(ciphertext.length)));
  out.add(_lenBytes(aad.length));
  out.add(_lenBytes(ciphertext.length));
  return out.bytes;
}

Uint8List _lenBytes(int length) {
  final out = Uint8List(8);
  var rest = length;
  for (var i = 0; i < 8; i++) {
    out[i] = rest & 0xff;
    rest >>= 8;
  }
  return out;
}

bool _eq(Uint8List a, Uint8List b) {
  if (a.length != b.length) {
    return false;
  }
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

class BytesBuilderCopy {
  final List<int> _data = <int>[];
  void add(List<int> chunk) => _data.addAll(chunk);
  Uint8List get bytes => Uint8List.fromList(_data);
}
