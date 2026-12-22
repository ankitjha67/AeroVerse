import 'package:flutter/services.dart';

const MethodChannel filePickerChannel = MethodChannel('in.aeroverse.aeroverse/files');

class PickedFile {
  const PickedFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

/// Opens the Android save dialog. Returns the saved file name, or null when the user cancels.
Future<String?> saveDeviceTextFile({
  required String name,
  required String text,
  MethodChannel channel = filePickerChannel,
}) async {
  final response = await channel.invokeMethod<Object?>('saveTextFile', <String, Object>{'name': name, 'text': text});
  if (response is! Map || response['saved'] != true) {
    return null;
  }
  return response['name'] is String ? response['name'] as String : name;
}

/// Asks Android to decode, orient, shrink, and re-encode a chosen image as a JPEG profile photo.
Future<Uint8List> prepareProfilePhoto(Uint8List bytes, {MethodChannel channel = filePickerChannel}) async {
  final response = await channel.invokeMethod<Object?>('prepareProfilePhoto', <String, Object>{'bytes': bytes});
  if (response is! Uint8List) {
    throw const FormatException('The selected file is not a readable image.');
  }
  return response;
}

class PickedFileTooLarge implements Exception {
  const PickedFileTooLarge(this.name, this.limit);

  final String name;
  final int limit;
}

/// Opens the Android document picker. Returns null when the user cancels.
Future<PickedFile?> pickDeviceFile({
  required int maxBytes,
  bool imagesOnly = false,
  MethodChannel channel = filePickerChannel,
}) async {
  final response = await channel.invokeMethod<Object?>('pickFile', <String, Object>{
    'maxBytes': maxBytes,
    'imagesOnly': imagesOnly,
  });
  if (response is! Map || response['cancelled'] == true) {
    return null;
  }
  final name = response['name'] is String ? response['name'] as String : 'selected file';
  if (response['tooLarge'] == true) {
    throw PickedFileTooLarge(name, maxBytes);
  }
  final bytes = response['bytes'];
  if (bytes is! Uint8List) {
    throw const FormatException('The selected file could not be read.');
  }
  return PickedFile(name: name, bytes: bytes);
}
