import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/features/attachments/data/pdf_opener.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dev.chelomama.peary/files');
  const opener = ChannelPdfOpener();

  void answer(Future<Object?> Function(MethodCall)? handler) {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, handler);
  }

  tearDown(() => answer(null));

  Matcher failsWith(String message) => throwsA(
        isA<PdfOpenException>().having((e) => e.message, 'message', message),
      );

  test('asks the phone to open the file', () async {
    final calls = <MethodCall>[];
    answer((call) async {
      calls.add(call);
      return null;
    });

    await opener.open('/cache/attachments/a/volante.pdf');

    expect(calls.single.method, 'openPdf');
    expect(calls.single.arguments, {
      'path': '/cache/attachments/a/volante.pdf',
    });
  });

  test('says there is no app for PDFs', () async {
    answer((_) => throw PlatformException(code: 'no_app'));

    await expectLater(
      opener.open('/x.pdf'),
      failsWith('No hay ninguna app para abrir PDF en este móvil.'),
    );
  });

  test('any other failure, also a platform without it, is a message',
      () async {
    answer((_) => throw PlatformException(code: 'boom'));
    await expectLater(
      opener.open('/x.pdf'),
      failsWith('No se ha podido abrir el PDF.'),
    );

    answer(null);
    await expectLater(
      opener.open('/x.pdf'),
      failsWith('No se ha podido abrir el PDF.'),
    );
  });
}
