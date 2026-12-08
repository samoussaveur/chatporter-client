import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

const supportAttachmentMaxBytes = 8 * 1024 * 1024;
const supportAttachmentMaxCount = 3;
const _maximumSide = 4096;
const _maximumPixels = 16 * 1024 * 1024;

class SupportAttachmentFailure implements Exception {
  const SupportAttachmentFailure(this.message);

  final String message;
}

const _pngSignature = [137, 80, 78, 71, 13, 10, 26, 10];

(int, int)? _imageDimensions(Uint8List bytes) {
  if (bytes.length < 12) return null;
  final data = ByteData.sublistView(bytes);
  if (_pngSignature.indexed.every((entry) => bytes[entry.$1] == entry.$2)) {
    if (bytes.length < 33 ||
        data.getUint32(8) != 13 ||
        data.getUint32(12) != 0x49484452) {
      return null;
    }
    return (data.getUint32(16), data.getUint32(20));
  }
  if (data.getUint16(0) == 0xffd8) return _jpegDimensions(bytes, data);
  if (data.getUint32(0) == 0x52494646 && data.getUint32(8) == 0x57454250) {
    return _webpDimensions(bytes, data);
  }
  return null;
}

(int, int)? _jpegDimensions(Uint8List bytes, ByteData data) {
  const sizeMarkers = {
    0xc0,
    0xc1,
    0xc2,
    0xc3,
    0xc5,
    0xc6,
    0xc7,
    0xc9,
    0xca,
    0xcb,
    0xcd,
    0xce,
    0xcf,
  };
  (int, int)? dimensions;
  var offset = 2;
  while (offset + 2 <= bytes.length && bytes[offset] == 0xff) {
    while (offset < bytes.length && bytes[offset] == 0xff) {
      offset++;
    }
    if (offset >= bytes.length) break;
    final marker = bytes[offset++];
    if (marker == 0xda) return dimensions;
    if (marker == 0x01) continue;
    if (marker == 0 ||
        marker == 0xd8 ||
        marker == 0xd9 ||
        offset + 2 > bytes.length) {
      return null;
    }
    final length = data.getUint16(offset);
    if (length < 2 || offset + length > bytes.length) return null;
    if (sizeMarkers.contains(marker)) {
      if (length < 8 || dimensions != null) return null;
      dimensions = (data.getUint16(offset + 5), data.getUint16(offset + 3));
    }
    offset += length;
  }
  return null;
}

(int, int)? _webpDimensions(Uint8List bytes, ByteData data) {
  if (data.getUint32(4, Endian.little) + 8 != bytes.length) return null;
  (int, int)? canvas;
  (int, int)? picture;
  int uint24(int index) =>
      bytes[index] | (bytes[index + 1] << 8) | (bytes[index + 2] << 16);
  var offset = 12;
  while (offset + 8 <= bytes.length) {
    final tag = data.getUint32(offset);
    final length = data.getUint32(offset + 4, Endian.little);
    final start = offset + 8;
    if (start + length > bytes.length) return null;
    switch (tag) {
      case 0x56503858: // VP8X
        if (length != 10 || canvas != null) return null;
        if ((bytes[start] & 2) != 0) {
          throw const SupportAttachmentFailure('Choisissez une image fixe.');
        }
        canvas = (1 + uint24(start + 4), 1 + uint24(start + 7));
      case 0x56503820: // VP8
        if (length < 10 ||
            picture != null ||
            bytes[start + 3] != 0x9d ||
            data.getUint16(start + 4) != 0x012a) {
          return null;
        }
        picture = (
          data.getUint16(start + 6, Endian.little) & 0x3fff,
          data.getUint16(start + 8, Endian.little) & 0x3fff,
        );
      case 0x5650384c: // VP8L
        if (length < 5 || bytes[start] != 0x2f || picture != null) return null;
        final bits = data.getUint32(start + 1, Endian.little);
        picture = (1 + (bits & 0x3fff), 1 + ((bits >> 14) & 0x3fff));
      case 0x414e494d || 0x414e4d46: // ANIM, ANMF
        throw const SupportAttachmentFailure('Choisissez une image fixe.');
    }
    offset = start + length + (length & 1);
  }
  return offset == bytes.length && (canvas == null || canvas == picture)
      ? picture
      : null;
}

/// Reads bounded dimensions before asking Flutter to decompress the image.
/// The web engine does not expose width/height on encoded ImageDescriptors.
Future<ui.Image> decodeSupportAttachment(Uint8List bytes) async {
  if (bytes.length > supportAttachmentMaxBytes) {
    throw const SupportAttachmentFailure('L’image dépasse 8 Mio.');
  }
  final dimensions = _imageDimensions(bytes);
  if (dimensions == null) {
    throw const SupportAttachmentFailure(
      'Sélectionnez une image PNG, JPEG ou WebP valide.',
    );
  }
  final (width, height) = dimensions;
  if (width <= 0 ||
      height <= 0 ||
      width > _maximumSide ||
      height > _maximumSide ||
      width * height > _maximumPixels) {
    throw const SupportAttachmentFailure(
      'L’image dépasse les dimensions autorisées. Réduisez-la à 4 096 pixels par côté.',
    );
  }
  ui.Codec? codec;
  try {
    codec = await ui.instantiateImageCodec(bytes);
    if (codec.frameCount != 1) {
      throw const SupportAttachmentFailure('Choisissez une image fixe.');
    }
    return (await codec.getNextFrame()).image;
  } on SupportAttachmentFailure {
    rethrow;
  } catch (_) {
    throw const SupportAttachmentFailure(
      'L’image est illisible ou endommagée.',
    );
  } finally {
    codec?.dispose();
  }
}

Rect _pixelBounds(Rect rect, Rect image) => Rect.fromLTRB(
  rect.left.floorToDouble(),
  rect.top.floorToDouble(),
  rect.right.ceilToDouble(),
  rect.bottom.ceilToDouble(),
).intersect(image);

/// Permanently writes opaque masks into the cropped raster, without metadata.
Future<Uint8List> flattenSupportAttachment(
  ui.Image source, {
  Rect? crop,
  Iterable<Rect> masks = const [],
}) async {
  final bounds = Rect.fromLTWH(
    0,
    0,
    source.width.toDouble(),
    source.height.toDouble(),
  );
  final pixels = crop == null ? bounds : _pixelBounds(crop, bounds);
  if (pixels.isEmpty) {
    throw const SupportAttachmentFailure(
      'Le recadrage doit contenir une image.',
    );
  }
  final size = pixels.size;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawImageRect(source, pixels, Offset.zero & size, Paint());
  final maskPaint = Paint()
    ..color = Colors.black
    ..isAntiAlias = false;
  for (final bounds in masks) {
    final clippedMask = _pixelBounds(bounds, pixels);
    if (!clippedMask.isEmpty) {
      canvas.drawRect(clippedMask.shift(-pixels.topLeft), maskPaint);
    }
  }
  final picture = recorder.endRecording();
  ui.Image? output;
  try {
    output = await picture.toImage(size.width.toInt(), size.height.toInt());
    final png = await output.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) {
      throw const SupportAttachmentFailure('L’image n’a pas pu être préparée.');
    }
    if (png.lengthInBytes > supportAttachmentMaxBytes) {
      throw const SupportAttachmentFailure(
        'L’image préparée dépasse 8 Mio. Recadrez-la davantage.',
      );
    }
    return png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
  } finally {
    output?.dispose();
    picture.dispose();
  }
}

enum _Tool { crop, mask }

class SupportAttachmentEditor extends StatefulWidget {
  const SupportAttachmentEditor({
    super.key,
    required this.image,
    required this.name,
  });

  final ui.Image image;
  final String name;

  @override
  State<SupportAttachmentEditor> createState() =>
      _SupportAttachmentEditorState();
}

class _SupportAttachmentEditorState extends State<SupportAttachmentEditor> {
  _Tool _tool = _Tool.mask;
  final _masks = <Rect>[];
  Rect? _crop;
  Offset? _start;
  Offset? _end;
  bool _saving = false;
  String? _error;

  Size get _imageSize =>
      Size(widget.image.width.toDouble(), widget.image.height.toDouble());

  Rect? get _draft {
    final start = _start;
    final end = _end;
    return start == null || end == null ? null : Rect.fromPoints(start, end);
  }

  Offset _imagePoint(Offset point, Size viewport) => Offset(
    (point.dx / viewport.width).clamp(0, 1) * _imageSize.width,
    (point.dy / viewport.height).clamp(0, 1) * _imageSize.height,
  );

  void _applyGesture() => setState(() {
    final rect = _draft;
    if (rect != null && rect.width >= 1 && rect.height >= 1) {
      switch (_tool) {
        case _Tool.crop:
          _crop = rect;
        case _Tool.mask:
          _masks.add(rect);
      }
    }
    _start = _end = null;
  });

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final image = await flattenSupportAttachment(
        widget.image,
        crop: _crop,
        masks: _masks,
      );
      if (mounted) Navigator.of(context).pop(image);
    } on SupportAttachmentFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'L’image n’a pas pu être préparée.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: AppBar(title: const Text('Préparer la capture')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  ChoiceChip(
                    avatar: const Icon(Icons.crop),
                    label: const Text('Recadrer'),
                    selected: _tool == _Tool.crop,
                    onSelected: _saving
                        ? null
                        : (_) => setState(() => _tool = _Tool.crop),
                  ),
                  ChoiceChip(
                    avatar: const Icon(Icons.rectangle_outlined),
                    label: const Text('Masquer'),
                    selected: _tool == _Tool.mask,
                    onSelected: _saving
                        ? null
                        : (_) => setState(() => _tool = _Tool.mask),
                  ),
                  if (_masks.isNotEmpty)
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => setState(_masks.removeLast),
                      child: const Text('Annuler le dernier masque'),
                    ),
                  if (_crop != null)
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => setState(() => _crop = null),
                      child: const Text('Réinitialiser le recadrage'),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _tool == _Tool.mask
                    ? 'Tracez un rectangle pour couvrir une zone sensible.'
                    : 'Tracez un rectangle autour de la zone à conserver.',
              ),
              const SizedBox(height: 12),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final viewport = applyBoxFit(
                      BoxFit.contain,
                      _imageSize,
                      constraints.biggest,
                    ).destination;
                    return Center(
                      child: Semantics(
                        label: 'Aperçu de la capture',
                        child: GestureDetector(
                          key: const ValueKey('support-image-editor-canvas'),
                          behavior: HitTestBehavior.opaque,
                          dragStartBehavior: DragStartBehavior.down,
                          onPanStart: _saving
                              ? null
                              : (details) => setState(() {
                                  _start = _end = _imagePoint(
                                    details.localPosition,
                                    viewport,
                                  );
                                }),
                          onPanUpdate: _saving
                              ? null
                              : (details) => setState(() {
                                  _end = _imagePoint(
                                    details.localPosition,
                                    viewport,
                                  );
                                }),
                          onPanEnd: _saving ? null : (_) => _applyGesture(),
                          onPanCancel: _saving
                              ? null
                              : () => setState(() {
                                  _start = _end = null;
                                }),
                          child: CustomPaint(
                            size: viewport,
                            painter: _AttachmentPreview(
                              image: widget.image,
                              masks: [
                                ..._masks,
                                if (_tool == _Tool.mask && _draft != null)
                                  _draft!,
                              ],
                              crop:
                                  (_tool == _Tool.crop ? _draft : null) ??
                                  _crop,
                              accent: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Après validation, les zones masquées seront irrécupérables.',
              ),
              if (_error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'Préparation…' : 'Valider l’image'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _AttachmentPreview extends CustomPainter {
  const _AttachmentPreview({
    required this.image,
    required this.masks,
    required this.crop,
    required this.accent,
  });

  final ui.Image image;
  final List<Rect> masks;
  final Rect? crop;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final imageRect = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    final view = Offset.zero & size;
    Rect viewportRect(Rect rect) => Rect.fromLTRB(
      rect.left * size.width / imageRect.width,
      rect.top * size.height / imageRect.height,
      rect.right * size.width / imageRect.width,
      rect.bottom * size.height / imageRect.height,
    );

    canvas.drawImageRect(image, imageRect, view, Paint());
    final maskPaint = Paint()..color = Colors.black;
    for (final mask in masks) {
      canvas.drawRect(viewportRect(_pixelBounds(mask, imageRect)), maskPaint);
    }
    final crop = this.crop;
    if (crop == null || crop.isEmpty) return;
    final selection = viewportRect(crop);
    final shade = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(view)
      ..addRect(selection);
    canvas.drawPath(shade, Paint()..color = Colors.black54);
    canvas.drawRect(
      selection,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_AttachmentPreview oldDelegate) =>
      image != oldDelegate.image ||
      masks != oldDelegate.masks ||
      crop != oldDelegate.crop ||
      accent != oldDelegate.accent;
}
