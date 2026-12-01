import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:peary/features/attachments/data/photo_processor.dart';

/// A made-up position: 12° 34' 56" N, 65° 43' 21" W.
const _latitude = [12, 34, 56];
const _longitude = [65, 43, 21];
const longitudeEnd = 162;

/// A TIFF block with a camera name, the orientation and a GPS position, laid
/// out by hand so that the test does not rely on any library to write it.
Uint8List _exifTiff(int orientation) {
  final data = ByteData(longitudeEnd);
  var at = 0;
  void u16(int value) {
    data.setUint16(at, value, Endian.little);
    at += 2;
  }

  void u32(int value) {
    data.setUint32(at, value, Endian.little);
    at += 4;
  }

  void entry(int tag, int type, int count, int value) {
    u16(tag);
    u16(type);
    u32(count);
    u32(value);
  }

  const makeAt = 8 + 2 + 3 * 12 + 4; // 50
  const gpsAt = makeAt + 10; // 60
  const latitudeAt = gpsAt + 2 + 4 * 12 + 4; // 114
  const longitudeAt = latitudeAt + 24; // 138
  assert(longitudeAt + 24 == longitudeEnd);

  data.setUint8(0, 0x49);
  data.setUint8(1, 0x49);
  at = 2;
  u16(42);
  u32(8);
  u16(3);
  entry(0x010F, 2, 9, makeAt);
  entry(0x0112, 3, 1, orientation);
  entry(0x8825, 4, 1, gpsAt);
  u32(0);
  final bytes = data.buffer.asUint8List();
  bytes.setAll(makeAt, ascii.encode('PearyCam'));
  at = gpsAt;
  u16(4);
  entry(1, 2, 2, 'N'.codeUnitAt(0));
  entry(2, 5, 3, latitudeAt);
  entry(3, 2, 2, 'W'.codeUnitAt(0));
  entry(4, 5, 3, longitudeAt);
  u32(0);
  at = latitudeAt;
  for (final value in [..._latitude, ..._longitude]) {
    u32(value);
    u32(1);
  }
  return bytes;
}

List<int> _segment(int marker, List<int> payload) => [
      0xFF,
      marker,
      (payload.length + 2) >> 8,
      (payload.length + 2) & 0xFF,
      ...payload,
    ];

/// Adds EXIF (with GPS), XMP and a comment after the start of [jpeg].
Uint8List _withMetadata(Uint8List jpeg, {int orientation = 1}) =>
    Uint8List.fromList([
      0xFF,
      0xD8,
      ..._segment(0xE1, [
        ...ascii.encode('Exif'),
        0,
        0,
        ..._exifTiff(orientation),
      ]),
      ..._segment(0xE1, [
        ...ascii.encode('http://ns.adobe.com/xap/1.0/'),
        0,
        ...ascii.encode('<x:xmpmeta>exif:GPSLatitude</x:xmpmeta>'),
      ]),
      ..._segment(0xFE, ascii.encode('made-up comment')),
      ...jpeg.sublist(2),
    ]);

/// Four plain quadrants: red, green / blue, white.
img.Image _quadrants(int width, int height) {
  final picture = img.Image(width: width, height: height);
  for (final pixel in picture) {
    final right = pixel.x >= width / 2;
    final bottom = pixel.y >= height / 2;
    final (r, g, b) = switch ((right, bottom)) {
      (false, false) => (255, 0, 0),
      (true, false) => (0, 255, 0),
      (false, true) => (0, 0, 255),
      (true, true) => (255, 255, 255),
    };
    pixel.setRgb(r, g, b);
  }
  return picture;
}

String _colourAt(img.Image picture, double x, double y) {
  final pixel = picture.getPixel(
    (picture.width * x).floor(),
    (picture.height * y).floor(),
  );
  final high = [pixel.r, pixel.g, pixel.b].map((c) => c > 180).toList();
  return switch ((high[0], high[1], high[2])) {
    (true, false, false) => 'red',
    (false, true, false) => 'green',
    (false, false, true) => 'blue',
    (true, true, true) => 'white',
    _ => '${pixel.r},${pixel.g},${pixel.b}',
  };
}

/// Top left, top right, bottom left, bottom right.
List<String> _corners(img.Image picture) => [
      _colourAt(picture, 0.25, 0.25),
      _colourAt(picture, 0.75, 0.25),
      _colourAt(picture, 0.25, 0.75),
      _colourAt(picture, 0.75, 0.75),
    ];

/// Every marker of a JPEG file, with its payload.
List<(int, Uint8List)> _markers(Uint8List jpeg) {
  final markers = <(int, Uint8List)>[];
  var i = 0;
  while (i < jpeg.length - 1) {
    final marker = jpeg[i + 1];
    // Inside the picture data 0xFF is followed by 0x00 or a restart marker.
    if (jpeg[i] != 0xFF || marker == 0x00 || marker == 0xFF) {
      i++;
      continue;
    }
    final standalone = marker == 0xD8 ||
        marker == 0xD9 ||
        (marker >= 0xD0 && marker <= 0xD7);
    final length = standalone ? 0 : (jpeg[i + 2] << 8) | jpeg[i + 3];
    markers.add((
      marker,
      Uint8List.sublistView(jpeg, i + 2, i + 2 + length),
    ));
    i += 2 + length;
  }
  return markers;
}

bool _contains(Uint8List bytes, List<int> part) {
  outer:
  for (var i = 0; i <= bytes.length - part.length; i++) {
    for (var j = 0; j < part.length; j++) {
      if (bytes[i + j] != part[j]) continue outer;
    }
    return true;
  }
  return false;
}

void _expectNoMetadata(Uint8List jpeg) {
  final markers = _markers(jpeg);
  expect(markers.first.$1, 0xD8);
  expect(markers.last.$1, 0xD9);
  // Only what is needed to draw it: JFIF header, tables, frame and scan.
  const allowed = {0xD8, 0xE0, 0xDB, 0xC0, 0xC4, 0xDD, 0xDA, 0xD9};
  for (final (marker, payload) in markers) {
    final isRestart = marker >= 0xD0 && marker <= 0xD7;
    expect(
      allowed.contains(marker) || isRestart,
      isTrue,
      reason: 'unexpected marker 0x${marker.toRadixString(16)}',
    );
    if (marker == 0xE0) {
      expect(ascii.decode(payload.sublist(2, 6)), 'JFIF');
    }
  }
  for (final trace in ['Exif', 'xmpmeta', 'GPS', 'PearyCam', 'made-up']) {
    expect(_contains(jpeg, ascii.encode(trace)), isFalse, reason: trace);
  }
  expect(img.decodeJpgExif(jpeg)?.gpsIfd.isEmpty ?? true, isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the sample photo really carries EXIF with a GPS position', () {
    final source =
        _withMetadata(img.encodeJpg(_quadrants(400, 200)), orientation: 6);

    final exif = img.decodeJpgExif(source)!;
    expect(exif.imageIfd.orientation, 6);
    expect(exif.gpsIfd.isEmpty, isFalse);
    expect(_contains(source, ascii.encode('Exif')), isTrue);
    expect(_contains(source, ascii.encode('PearyCam')), isTrue);
    expect(_contains(source, _exifTiff(6).sublist(114)), isTrue);
  });

  test('a JPEG with EXIF and GPS comes out with no metadata at all', () async {
    final source = _withMetadata(img.encodeJpg(_quadrants(400, 200)));

    final result = await preparePhoto(source);

    _expectNoMetadata(result);
    // Nor the coordinates themselves, wherever they could have ended up.
    expect(_contains(result, _exifTiff(1).sublist(114)), isFalse);
  });

  test('the orientation is applied to the pixels (rotated 90°)', () async {
    final source = _withMetadata(
      img.encodeJpg(_quadrants(400, 200), quality: 100),
      orientation: 6,
    );

    final result = img.decodeJpg(await preparePhoto(source))!;

    expect((result.width, result.height), (200, 400));
    expect(_corners(result), ['blue', 'red', 'white', 'green']);
  });

  test('the orientation is applied to the pixels (upside down)', () async {
    final source = _withMetadata(
      img.encodeJpg(_quadrants(400, 200), quality: 100),
      orientation: 3,
    );

    final result = img.decodeJpg(await preparePhoto(source))!;

    expect((result.width, result.height), (400, 200));
    expect(_corners(result), ['white', 'blue', 'green', 'red']);
  });

  test('the longest side is shrunk to 2560', () async {
    final landscape = await preparePhoto(
      img.encodeJpg(_quadrants(3200, 2400)),
    );
    final portrait = await preparePhoto(
      img.encodeJpg(_quadrants(1600, 3200)),
    );

    final wide = img.decodeJpg(landscape)!;
    final tall = img.decodeJpg(portrait)!;
    expect((wide.width, wide.height), (2560, 1920));
    expect((tall.width, tall.height), (1280, 2560));
    expect(_corners(wide), ['red', 'green', 'blue', 'white']);
  });

  test('a rotated photo is shrunk by the side that is longest once upright',
      () async {
    final source = _withMetadata(
      img.encodeJpg(_quadrants(3200, 2400), quality: 100),
      orientation: 6,
    );

    final result = img.decodeJpg(await preparePhoto(source))!;

    expect((result.width, result.height), (1920, 2560));
    expect(_corners(result), ['blue', 'red', 'white', 'green']);
    _expectNoMetadata(await preparePhoto(source));
  });

  test('a small photo is not enlarged', () async {
    final result = img.decodeJpg(
      await preparePhoto(img.encodeJpg(_quadrants(320, 240))),
    )!;

    expect((result.width, result.height), (320, 240));
  });

  test('it is saved at JPEG quality 85', () async {
    final picture = _quadrants(320, 240);

    final result = await preparePhoto(img.encodeJpg(picture, quality: 100));

    // The first quantisation table tells the quality it was saved with.
    Uint8List table(Uint8List jpeg) =>
        _markers(jpeg).firstWhere((m) => m.$1 == 0xDB).$2.sublist(3, 67);
    expect(table(result), table(img.encodeJpg(picture, quality: 85)));
  });

  test('a PNG with transparency comes out as a JPEG on white', () async {
    final picture = img.Image(width: 100, height: 100, numChannels: 4);
    img.fill(picture, color: img.ColorRgba8(0, 0, 0, 0));

    final result = await preparePhoto(img.encodePng(picture));

    _expectNoMetadata(result);
    expect(_colourAt(img.decodeJpg(result)!, 0.5, 0.5), 'white');
  });

  test('something that is not a picture is rejected', () async {
    await expectLater(
      preparePhoto(Uint8List.fromList([1, 2, 3, 4, 5])),
      throwsA(isA<UnreadablePhotoException>()),
    );
  });
}
