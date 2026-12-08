import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as raster;
import 'package:twake_chat/modules/support/support_api.dart';
import 'package:twake_chat/modules/support/support_attachment_editor.dart';
import 'package:twake_chat/modules/support/support_user_form.dart';

raster.Image _coloredImage() =>
    raster.Image(width: 8, height: 6, numChannels: 4)
      ..clear(raster.ColorRgba8(230, 35, 40, 255));

class _Picker extends FilePicker {
  _Picker(this.bytes);

  final Uint8List bytes;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async => FilePickerResult([
    PlatformFile(
      name: 'capture-fictive.png',
      size: bytes.length,
      readStream: Stream.value(bytes),
    ),
  ]);
}

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json'},
);

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 30; attempt++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  fail('Could not find $finder');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Le recadrage retire les pixels et le masque est noir opaque', () async {
    final source = await decodeSupportAttachment(
      raster.encodePng(_coloredImage()),
    );
    addTearDown(source.dispose);
    final bytes = await flattenSupportAttachment(
      source,
      crop: const Rect.fromLTRB(2, 1, 7, 5),
      masks: const [Rect.fromLTRB(2.2, 1.1, 4.1, 2.2)],
    );
    final prepared = raster.decodePng(bytes)!;
    expect((prepared.width, prepared.height), (5, 4));
    for (final (x, y) in [(0, 0), (1, 0), (2, 1)]) {
      final pixel = prepared.getPixel(x, y);
      expect([pixel.r, pixel.g, pixel.b, pixel.a], [0, 0, 0, 255]);
    }
    final outside = prepared.getPixel(3, 0);
    expect([outside.r, outside.g, outside.b, outside.a], [230, 35, 40, 255]);
  });

  test(
    'JPEG et WebP valides sont lus et un PNG surdimensionné est refusé',
    () async {
      final input = _coloredImage();
      for (final bytes in [raster.encodeJpg(input), raster.encodeWebP(input)]) {
        final decoded = await decodeSupportAttachment(bytes);
        expect((decoded.width, decoded.height), (8, 6));
        decoded.dispose();
      }
      final png = raster.encodePng(input);
      ByteData.sublistView(png).setUint32(16, 20000);
      await expectLater(
        decodeSupportAttachment(png),
        throwsA(
          isA<SupportAttachmentFailure>().having(
            (failure) => failure.message,
            'message',
            contains('4 096'),
          ),
        ),
      );
    },
  );

  testWidgets('Un refus de dépôt permet l’envoi explicite sans image', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(560, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final original = raster.encodePng(_coloredImage());
    FilePicker.platform = _Picker(original);
    final uploads = <Map<String, dynamic>>[];
    final submissions = <Map<String, dynamic>>[];
    final api = SupportApi(
      null,
      client: MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (request.url.path.endsWith('/attachments/stage')) {
          uploads.add(body);
          return _json({'error': 'Échec du dépôt.'}, 503);
        }
        submissions.add(body);
        return _json({
          'ticket': {'id': '1', 'reference': 'SUP-0001'},
        });
      }),
    );
    addTearDown(api.close);

    await tester.pumpWidget(
      MaterialApp(
        home: SupportUserForm(
          api: api,
          guest: true,
          initialArea: 'login',
          initialKind: 'help',
        ),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Titre'),
      'Ticket fictif',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Description'),
      'Description fictive.',
    );
    await tester.tap(find.text('Ajouter des images'));
    final canvas = find.byKey(const ValueKey('support-image-editor-canvas'));
    await _waitFor(tester, canvas);
    await tester.pumpAndSettle();
    final rect = tester.getRect(canvas);
    await tester.dragFrom(
      rect.topLeft + const Offset(10, 10),
      const Offset(100, 100),
    );
    await tester.tap(find.text('Valider l’image'));
    final preview = find.bySemanticsLabel('Aperçu de l’image 1');
    await _waitFor(tester, preview);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Envoyer le ticket'));
    await tester.tap(find.text('Envoyer le ticket'));
    await tester.pumpAndSettle();
    expect(find.text('Échec du dépôt.'), findsOneWidget);
    final retry = find.text('Réessayer l’envoi des images');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(uploads, hasLength(2));
    expect(uploads.first, uploads.last);
    expect(submissions, isEmpty);
    final prepared = raster.decodePng(
      base64Decode(uploads.first['image'] as String),
    )!;
    final masked = prepared.getPixel(0, 0);
    expect([masked.r, masked.g, masked.b, masked.a], [0, 0, 0, 255]);

    final withoutImages = find.text('Envoyer sans image');
    await tester.ensureVisible(withoutImages);
    await tester.tap(withoutImages);
    await tester.pumpAndSettle();
    expect(submissions.single.containsKey('attachment_ids'), isFalse);
    expect(submissions.single.containsKey('staging_key'), isFalse);
  });
}
