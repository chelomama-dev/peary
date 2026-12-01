import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class PdfOpenException implements Exception {
  const PdfOpenException(this.message);

  /// Spanish message for the user.
  final String message;
}

/// Hands a PDF in the app's cache to the phone's PDF app.
abstract interface class PdfOpener {
  Future<void> open(String path);
}

/// The other end is in `MainActivity` (Android). It lends the one file to the
/// app that opens it, without any permission.
class ChannelPdfOpener implements PdfOpener {
  const ChannelPdfOpener();

  static const _channel = MethodChannel('dev.chelomama.peary/files');
  static const _failed = PdfOpenException('No se ha podido abrir el PDF.');

  @override
  Future<void> open(String path) async {
    try {
      await _channel.invokeMethod<void>('openPdf', {'path': path});
    } on PlatformException catch (error) {
      if (error.code != 'no_app') throw _failed;
      throw const PdfOpenException(
        'No hay ninguna app para abrir PDF en este móvil.',
      );
    } on MissingPluginException {
      throw _failed;
    }
  }
}

final pdfOpenerProvider = Provider<PdfOpener>((ref) => const ChannelPdfOpener());
