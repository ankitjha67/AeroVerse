import 'dart:typed_data';

/// Largest image file the user can choose for a profile photo.
const int profilePhotoSourceMaxBytes = 15 * 1024 * 1024;

/// Largest prepared JPEG stored as the profile photo.
const int profilePhotoMaxBytes = 150 * 1024;

bool isJpeg(List<int> bytes) =>
    bytes.length > 4 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF && bytes[bytes.length - 2] == 0xFF && bytes[bytes.length - 1] == 0xD9;

/// Returns a reason the prepared photo cannot be saved, or null when it can.
String? profilePhotoProblem(Uint8List bytes) {
  if (!isJpeg(bytes)) {
    return 'The selected file is not a readable image.';
  }
  if (bytes.length > profilePhotoMaxBytes) {
    return 'The selected image is too large to use as a profile photo.';
  }
  return null;
}
