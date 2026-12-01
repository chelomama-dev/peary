import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;

const int kPhotoMaxSide = 2560;
const int kPhotoJpegQuality = 85;

class UnreadablePhotoException implements Exception {
  const UnreadablePhotoException();
}

/// Makes a photo ready to upload: upright, its longest side at most
/// [kPhotoMaxSide] and saved again as a JPEG **with no metadata**.
///
/// Only the pixels cross over: the result is encoded from them alone, so
/// nothing of the original file (EXIF, GPS, XMP, comments) can end up in it.
/// The engine decodes it, which applies the EXIF orientation and also reads
/// HEIC where the phone can.
Future<Uint8List> preparePhoto(Uint8List original) async {
  final int width;
  final int height;
  final Uint8List pixels;
  try {
    final codec = await ui.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(original),
      getTargetSize: (width, height) {
        if (max(width, height) <= kPhotoMaxSide) {
          return const ui.TargetImageSize();
        }
        return width >= height
            ? const ui.TargetImageSize(width: kPhotoMaxSide)
            : const ui.TargetImageSize(height: kPhotoMaxSide);
      },
    );
    try {
      final image = (await codec.getNextFrame()).image;
      try {
        width = image.width;
        height = image.height;
        final data = await image.toByteData();
        if (data == null) throw const UnreadablePhotoException();
        pixels = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  } on Exception {
    throw const UnreadablePhotoException();
  }
  // Encoding takes a moment: away from the UI.
  return compute(_encodeJpeg, (width: width, height: height, rgba: pixels));
}

Uint8List _encodeJpeg(({int width, int height, Uint8List rgba}) photo) {
  final rgb = Uint8List(photo.width * photo.height * 3);
  for (var from = 0, to = 0; to < rgb.length; from += 4, to += 3) {
    // The colours come multiplied by their alpha: what is left of it is the
    // white behind a transparent picture.
    final white = 255 - photo.rgba[from + 3];
    rgb[to] = photo.rgba[from] + white;
    rgb[to + 1] = photo.rgba[from + 1] + white;
    rgb[to + 2] = photo.rgba[from + 2] + white;
  }
  return img.encodeJpg(
    img.Image.fromBytes(
      width: photo.width,
      height: photo.height,
      bytes: rgb.buffer,
      numChannels: 3,
    ),
    quality: kPhotoJpegQuality,
  );
}

final photoProcessorProvider =
    Provider<Future<Uint8List> Function(Uint8List original)>(
  (ref) => preparePhoto,
);
