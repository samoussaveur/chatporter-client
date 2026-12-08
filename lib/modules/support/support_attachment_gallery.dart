import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class SupportAttachmentGallery extends StatelessWidget {
  const SupportAttachmentGallery({
    super.key,
    required this.attachments,
    required this.load,
    this.remove,
  });

  final List<Map<String, dynamic>> attachments;
  final Future<Uint8List> Function(String id) load;
  final Future<void> Function(String id)? remove;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final tileWidth = constraints.maxWidth < 220
          ? constraints.maxWidth
          : 164.0;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final (index, attachment) in attachments.indexed)
            SizedBox(
              width: tileWidth,
              child: _AttachmentTile(
                key: ValueKey(attachment['id']),
                label: 'Image ${index + 1}',
                load: () => load(attachment['id'] as String),
                remove: remove == null
                    ? null
                    : () => remove!(attachment['id'] as String),
              ),
            ),
        ],
      );
    },
  );
}

class _AttachmentTile extends StatefulWidget {
  const _AttachmentTile({
    super.key,
    required this.label,
    required this.load,
    this.remove,
  });

  final String label;
  final Future<Uint8List> Function() load;
  final Future<void> Function()? remove;

  @override
  State<_AttachmentTile> createState() => _AttachmentTileState();
}

class _AttachmentTileState extends State<_AttachmentTile> {
  late Future<ImageProvider> _image = _load();
  ImageProvider? _thumbnail;
  Uint8List? _bytes;
  String? _error;
  bool _confirming = false;
  bool _removed = false;

  Future<ImageProvider> _load() async {
    final bytes = await widget.load();
    final provider = ResizeImage.resizeIfNeeded(360, null, MemoryImage(bytes));
    if (mounted) {
      _bytes = bytes;
      _thumbnail = provider;
    }
    return provider;
  }

  void _release() {
    final thumbnail = _thumbnail;
    if (thumbnail != null) unawaited(thumbnail.evict());
    _thumbnail = null;
    _bytes = null;
  }

  void _retry() {
    _release();
    setState(() => _image = _load());
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  void _open() {
    final bytes = _bytes;
    if (bytes == null || _confirming) return;
    unawaited(
      Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => _ImagePreview(label: widget.label, bytes: bytes),
        ),
      ),
    );
  }

  Future<void> _remove() async {
    if (_confirming || _removed) return;
    setState(() {
      _confirming = true;
      _error = null;
    });
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: Text('Retirer ${widget.label.toLowerCase()} ?'),
          content: const Text(
            'L’image sera retirée du ticket pour le demandeur et le support.',
          ),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Retirer l’image'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      await widget.remove!();
      if (!mounted) return;
      _release();
      setState(() => _removed = true);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _confirming = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_removed) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FutureBuilder<ImageProvider>(
            future: _image,
            builder: (context, snapshot) => AspectRatio(
              aspectRatio: 4 / 3,
              child: ColoredBox(
                color: colors.surfaceContainerHigh,
                child: snapshot.hasError
                    ? _unavailable()
                    : snapshot.connectionState != ConnectionState.done ||
                          !snapshot.hasData
                    ? const Center(
                        child: CircularProgressIndicator(
                          semanticsLabel: 'Chargement de l’image',
                        ),
                      )
                    : Semantics(
                        button: true,
                        label: 'Ouvrir ${widget.label.toLowerCase()}',
                        child: InkWell(
                          onTap: _confirming ? null : _open,
                          child: Image(
                            image: snapshot.data!,
                            fit: BoxFit.contain,
                            excludeFromSemantics: true,
                            errorBuilder: (context, error, stackTrace) =>
                                _unavailable(),
                          ),
                        ),
                      ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(10, 4, 4, 4),
            child: Row(
              children: [
                Expanded(child: Text(widget.label)),
                if (widget.remove != null)
                  IconButton(
                    tooltip: 'Retirer ${widget.label.toLowerCase()}',
                    onPressed: _confirming ? null : _remove,
                    icon: const Icon(Icons.delete_outline),
                  ),
              ],
            ),
          ),
          if (_error case final String error)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
              child: Semantics(
                liveRegion: true,
                child: Text(error, style: TextStyle(color: colors.error)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _unavailable() => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('Image indisponible', textAlign: TextAlign.center),
        TextButton(
          onPressed: _confirming ? null : _retry,
          child: const Text('Réessayer'),
        ),
      ],
    ),
  );
}

class _ImagePreview extends StatefulWidget {
  const _ImagePreview({required this.label, required this.bytes});

  final String label;
  final Uint8List bytes;

  @override
  State<_ImagePreview> createState() => _ImagePreviewState();
}

class _ImagePreviewState extends State<_ImagePreview> {
  final _transform = TransformationController();
  late final _image = MemoryImage(widget.bytes);

  @override
  void dispose() {
    _transform.dispose();
    unawaited(_image.evict());
    super.dispose();
  }

  void _zoom(double factor, Size size) {
    final current = _transform.value;
    final scale = current.getMaxScaleOnAxis();
    final next = (scale * factor).clamp(1.0, 5.0).toDouble();
    if (next == 1) {
      _transform.value = Matrix4.identity();
      return;
    }
    final ratio = next / scale;
    final offset = current.getTranslation();
    _transform.value = Matrix4.diagonal3Values(next, next, next)
      ..setTranslationRaw(
        (offset.x - size.width / 2) * ratio + size.width / 2,
        (offset.y - size.height / 2) * ratio + size.height / 2,
        0,
      );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.label), leading: const CloseButton()),
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          return CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  Navigator.maybePop(context),
            },
            child: Focus(
              autofocus: true,
              child: Column(
                children: [
                  Expanded(
                    child: InteractiveViewer(
                      transformationController: _transform,
                      maxScale: 5,
                      child: Center(
                        child: Image(
                          image: _image,
                          fit: BoxFit.contain,
                          semanticLabel: widget.label,
                          errorBuilder: (context, error, stackTrace) =>
                              const Text('Image indisponible'),
                        ),
                      ),
                    ),
                  ),
                  Wrap(
                    alignment: WrapAlignment.center,
                    children: [
                      IconButton(
                        tooltip: 'Réduire le zoom',
                        onPressed: () => _zoom(1 / 1.4, size),
                        icon: const Icon(Icons.zoom_out),
                      ),
                      IconButton(
                        tooltip: 'Agrandir l’image',
                        onPressed: () => _zoom(1.4, size),
                        icon: const Icon(Icons.zoom_in),
                      ),
                      IconButton(
                        tooltip: 'Réinitialiser le zoom',
                        onPressed: () => _transform.value = Matrix4.identity(),
                        icon: const Icon(Icons.fit_screen),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}
