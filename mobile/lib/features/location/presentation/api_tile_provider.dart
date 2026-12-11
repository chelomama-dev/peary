import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';

import '../data/location_repository.dart';

/// Map tiles from our API (ADR 0012). The bytes come through [MapsRepository]
/// and so through `ApiClient`, the single place that adds the token: there is
/// no second way of authenticating requests.
class ApiTileProvider extends TileProvider {
  ApiTileProvider(this._maps);

  final MapsRepository _maps;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      ApiTileImage(_maps, coordinates.z, coordinates.x, coordinates.y);
}

@immutable
class ApiTileImage extends ImageProvider<ApiTileImage> {
  const ApiTileImage(this._maps, this.z, this.x, this.y);

  final MapsRepository _maps;
  final int z;
  final int x;
  final int y;

  @override
  Future<ApiTileImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(ApiTileImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(_load(key, decode));

  Future<ImageInfo> _load(ApiTileImage key, ImageDecoderCallback decode) async {
    final bytes = await _maps.getTile(key.z, key.x, key.y);
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final codec = await decode(buffer);
    final frame = await codec.getNextFrame();
    return ImageInfo(image: frame.image);
  }

  // One image per tile in Flutter's memory cache, whoever asks.
  @override
  bool operator ==(Object other) =>
      other is ApiTileImage && other.z == z && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(z, x, y);
}
