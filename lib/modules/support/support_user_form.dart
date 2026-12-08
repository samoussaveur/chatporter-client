import 'dart:convert';
import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../utils/extension/web_url_creation_extension.dart';
import 'support_api.dart';
import 'support_attachment_editor.dart';

const supportAreas = {
  'login': 'Connexion',
  'messaging': 'Messagerie',
  'transport': 'Brancardage',
  'contacts': 'Contacts',
  'activity': 'Activité de brancardage',
  'settings': 'Réglages',
  'admin': 'Administration',
  'other': 'Autre / Je ne sais pas',
};

const supportKinds = {
  'help': 'Demande d’aide',
  'issue': 'Signalement d’un dysfonctionnement',
};

class SupportSubmission {
  const SupportSubmission(this.ticket, this.code);

  final Map<String, dynamic> ticket;
  final String? code;
}

class SupportUserForm extends StatefulWidget {
  const SupportUserForm({
    super.key,
    required this.api,
    required this.guest,
    this.initialArea,
    this.initialKind,
  });
  final String? initialArea;
  final String? initialKind;

  final SupportApi api;
  final bool guest;

  @override
  State<SupportUserForm> createState() => _SupportUserFormState();
}

class _SupportImage {
  _SupportImage(this.bytes) : id = const Uuid().v4();

  final String id;
  final Uint8List bytes;
}

class _SupportUserFormState extends State<SupportUserForm> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _steps = TextEditingController();
  final _email = TextEditingController();
  late final String? _code = widget.guest ? const Uuid().v4() : null;
  final _operationId = const Uuid().v4();
  String _stagingKey = const Uuid().v4();
  bool _stagingStarted = false;
  final _images = <_SupportImage>[];
  final _stagedImages = <String>{};
  late String? _kind = supportKinds.containsKey(widget.initialKind)
      ? widget.initialKind
      : null;
  late String? _area = supportAreas.containsKey(widget.initialArea)
      ? widget.initialArea
      : null;
  String? _impact;
  String? _error;
  bool _sending = false;
  bool _editing = false;
  String? _imageError;
  bool _imageUploadFailed = false;
  Map<String, dynamic>? _pending;

  bool get _canEdit => !_sending && !_editing && _pending == null;
  bool get _canAddImage =>
      _canEdit && _images.length < supportAttachmentMaxCount;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _steps.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit({bool withoutImages = false}) async {
    if (_sending || _editing || !(_form.currentState?.validate() ?? false)) {
      return;
    }
    if (withoutImages && (!_imageUploadFailed || _pending != null)) return;

    setState(() {
      _error = null;
      _imageError = null;
      _imageUploadFailed = false;
      _sending = true;
    });

    final images = withoutImages ? const <_SupportImage>[] : _images;
    try {
      if (_pending == null) {
        for (final image in images) {
          if (_stagedImages.contains(image.id)) continue;
          _stagingStarted = true;
          await widget.api.call(
            'support/attachments/stage',
            body: {
              'id': image.id,
              'staging_key': _stagingKey,
              'image': base64Encode(image.bytes),
            },
          );
          if (!mounted) return;
          _stagedImages.add(image.id);
        }
      }
    } on SupportFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _imageError = failure.message;
        _imageUploadFailed = true;
        _sending = false;
      });
      return;
    }

    final email = _email.text.trim();
    final steps = _steps.text.trim();
    final payload = _pending ??= {
      'operation_id': _operationId,
      'kind': _kind,
      'area': _area,
      'title': _title.text.trim(),
      'description': _description.text.trim(),
      if (_kind == 'issue') 'impact': _impact,
      if (_kind == 'issue' && steps.isNotEmpty) 'steps': steps,
      if (widget.guest && email.isNotEmpty) 'email': email,
      if (_code != null) 'code': _code,
      if (images.isNotEmpty) ...{
        'attachment_ids': images.map((image) => image.id).toList(),
        'staging_key': _stagingKey,
      },
    };

    try {
      final result = await widget.api.call('support/tickets', body: payload);
      if (!mounted) return;
      final ticket = result['ticket'] as Map<String, dynamic>;
      setState(() => _sending = false);
      Navigator.of(context).pop(SupportSubmission(ticket, _code));
    } on SupportFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _error = failure.message;
        _sending = false;
        // A validation refusal confirms the server did not create the ticket.
        if ({400, 413, 422}.contains(failure.status)) {
          _pending = null;
          _stagedImages.clear();
        }
      });
    }
  }

  Future<void> _pickImages() async {
    if (!_canAddImage) return;
    setState(() {
      _imageError = null;
      _editing = true;
    });
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
        allowMultiple: true,
        withData: false,
        withReadStream: true,
      );
      if (!mounted || picked == null) return;
      if (picked.files.length > supportAttachmentMaxCount - _images.length) {
        setState(() => _imageError = 'Trois images maximum par ticket.');
      }
      for (final file in picked.files) {
        if (!mounted || _images.length >= supportAttachmentMaxCount) break;
        await _prepareIncoming(
          name: file.name,
          size: file.size,
          stream: () => file.readStream ?? file.xFile.openRead(),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _imageError = 'Impossible d’ouvrir les images.');
      }
    } finally {
      if (mounted) setState(() => _editing = false);
    }
  }

  Future<void> _dropImages(DropDoneDetails details) async {
    final accept = _canAddImage && ModalRoute.of(context)?.isCurrent == true;
    if (accept) {
      setState(() {
        _imageError = null;
        _editing = true;
      });
    }
    try {
      if (!accept) return;
      if (details.files.length > supportAttachmentMaxCount - _images.length) {
        setState(() => _imageError = 'Trois images maximum par ticket.');
      }
      for (final file in details.files) {
        if (!mounted || _images.length >= supportAttachmentMaxCount) break;
        try {
          final size = await file.length();
          if (!mounted) break;
          await _prepareIncoming(
            name: file.name,
            size: size,
            stream: file.openRead,
          );
        } catch (_) {
          if (mounted) {
            setState(() => _imageError = 'Cette image est illisible.');
          }
        }
      }
    } finally {
      for (final file in details.files) {
        if (file.path.startsWith('blob:')) file.path.revokeWebUrl();
      }
      if (accept && mounted) setState(() => _editing = false);
    }
  }

  Future<void> _prepareIncoming({
    required String name,
    required int size,
    required Stream<List<int>> Function() stream,
  }) async {
    try {
      if (size > supportAttachmentMaxBytes) {
        throw const SupportAttachmentFailure('L’image dépasse 8 Mio.');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in stream()) {
        if (!mounted) return;
        if (bytes.length + chunk.length > supportAttachmentMaxBytes) {
          throw const SupportAttachmentFailure('L’image dépasse 8 Mio.');
        }
        bytes.add(chunk);
      }
      if (!mounted) return;
      final prepared = await _openEditor(bytes.takeBytes(), name);
      if (mounted && prepared != null) {
        setState(() {
          _images.add(_SupportImage(prepared));
          _restartStagingIfNeeded();
        });
      }
    } on SupportAttachmentFailure catch (failure) {
      if (mounted) setState(() => _imageError = failure.message);
    } catch (_) {
      if (mounted) setState(() => _imageError = 'Cette image est illisible.');
    }
  }

  Future<Uint8List?> _openEditor(Uint8List bytes, String name) async {
    final source = await decodeSupportAttachment(bytes);
    try {
      if (!mounted) return null;
      final route = MaterialPageRoute<Uint8List>(
        builder: (_) => SupportAttachmentEditor(image: source, name: name),
      );
      final prepared = await Navigator.of(context).push(route);
      await route.completed;
      return prepared;
    } finally {
      source.dispose();
    }
  }

  Future<void> _editImage(int index) async {
    if (!_canEdit) return;
    setState(() {
      _imageError = null;
      _editing = true;
    });
    try {
      final prepared = await _openEditor(
        _images[index].bytes,
        'Image ${index + 1}',
      );
      if (mounted && prepared != null) {
        setState(() {
          _images[index] = _SupportImage(prepared);
          _restartStagingIfNeeded();
        });
      }
    } on SupportAttachmentFailure catch (failure) {
      if (mounted) setState(() => _imageError = failure.message);
    } finally {
      if (mounted) setState(() => _editing = false);
    }
  }

  void _restartStagingIfNeeded() {
    if (!_stagingStarted) return;
    _stagingKey = const Uuid().v4();
    _stagingStarted = false;
    _stagedImages.clear();
    for (var index = 0; index < _images.length; index++) {
      _images[index] = _SupportImage(_images[index].bytes);
    }
  }

  Widget _attachments(BuildContext context) {
    final theme = Theme.of(context);
    final pane = Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Images (facultatives)', style: theme.textTheme.titleMedium),
              Text('${_images.length}/$supportAttachmentMaxCount'),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'PNG, JPEG ou WebP · 8 Mio par image. Recadrez et masquez les informations sensibles avant l’envoi.',
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _canAddImage ? _pickImages : null,
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: Text(_editing ? 'Préparation…' : 'Ajouter des images'),
          ),
          if (kIsWeb && _canAddImage)
            Text(
              'Vous pouvez aussi déposer des images ici.',
              style: theme.textTheme.bodySmall,
            ),
          for (final (index, image) in _images.indexed)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.memory(
                      image.bytes,
                      width: 52,
                      height: 52,
                      cacheWidth: 104,
                      fit: BoxFit.cover,
                      semanticLabel: 'Aperçu de l’image ${index + 1}',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Image ${index + 1}')),
                  IconButton(
                    tooltip: 'Modifier l’image ${index + 1}',
                    onPressed: _canEdit ? () => _editImage(index) : null,
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  IconButton(
                    tooltip: 'Retirer l’image ${index + 1}',
                    onPressed: _canEdit
                        ? () => setState(() {
                            _images.removeAt(index);
                            _restartStagingIfNeeded();
                            _imageError = null;
                            if (_images.isEmpty) _imageUploadFailed = false;
                          })
                        : null,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
          if (_imageError != null) ...[
            const SizedBox(height: 8),
            SupportUserError(_imageError!),
          ],
          if (_imageUploadFailed && _pending == null)
            TextButton(
              onPressed: _canEdit ? () => _submit(withoutImages: true) : null,
              child: const Text('Envoyer sans image'),
            ),
        ],
      ),
    );
    return kIsWeb
        ? DropTarget(
            enable: _canAddImage && ModalRoute.of(context)?.isCurrent == true,
            onDragDone: _dropImages,
            child: pane,
          )
        : pane;
  }

  String? _required(String? text) =>
      text == null || text.trim().isEmpty ? 'Renseignez ce champ.' : null;

  Widget _choice({
    required String label,
    required Map<String, String> options,
    required String? selected,
    required ValueChanged<String?> onChanged,
  }) {
    return DropdownButtonFormField<String>(
      initialValue: selected,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final option in options.entries)
          DropdownMenuItem(
            value: option.key,
            child: Text(option.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      validator: (value) => value == null ? 'Sélectionnez une option.' : null,
      onChanged: _canEdit ? onChanged : null,
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_sending && !_editing,
    child: Scaffold(
      appBar: AppBar(title: const Text('Nouveau ticket')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700),
            child: Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  Text(
                    'Décrivez le problème rencontré dans ChatPorter. '
                    'Évitez les mots de passe et les informations patient.',
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 24),
                  _choice(
                    label: 'Type de ticket',
                    options: supportKinds,
                    selected: _kind,
                    onChanged: (value) => setState(() => _kind = value),
                  ),
                  const SizedBox(height: 16),
                  _choice(
                    label: 'Fonction concernée',
                    options: supportAreas,
                    selected: _area,
                    onChanged: (value) => setState(() => _area = value),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _title,
                    readOnly: !_canEdit,
                    textCapitalization: TextCapitalization.sentences,
                    maxLength: 120,
                    decoration: const InputDecoration(labelText: 'Titre'),
                    validator: _required,
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _description,
                    readOnly: !_canEdit,
                    textCapitalization: TextCapitalization.sentences,
                    minLines: 3,
                    maxLines: 6,
                    maxLength: 4000,
                    decoration: const InputDecoration(labelText: 'Description'),
                    validator: _required,
                  ),
                  if (_kind == 'issue') ...[
                    const SizedBox(height: 8),
                    _choice(
                      label: 'Impact',
                      options: const {
                        'continue': 'Je peux continuer',
                        'blocked': 'Je suis bloqué',
                        'multiple': 'Plusieurs personnes sont bloquées',
                      },
                      selected: _impact,
                      onChanged: (value) => setState(() => _impact = value),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _steps,
                      readOnly: !_canEdit,
                      textCapitalization: TextCapitalization.sentences,
                      minLines: 2,
                      maxLines: 5,
                      maxLength: 2500,
                      decoration: const InputDecoration(
                        labelText: 'Étapes pour reproduire (facultatif)',
                      ),
                    ),
                  ],
                  if (widget.guest) ...[
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _email,
                      readOnly: !_canEdit,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(
                        labelText: 'Adresse e-mail (facultative)',
                      ),
                      validator: (text) {
                        final email = text?.trim() ?? '';
                        return email.isEmpty ||
                                (email.length <= 254 &&
                                    RegExp(
                                      r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                                    ).hasMatch(email))
                            ? null
                            : 'Vérifiez le format de l’adresse e-mail.';
                      },
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Vous recevrez une référence et un code privé à '
                      'conserver pour suivre ce ticket.',
                    ),
                  ],
                  const SizedBox(height: 20),
                  _attachments(context),
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    SupportUserError(_error!),
                  ],
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _sending || _editing ? null : _submit,
                    child: Text(
                      _sending
                          ? 'Envoi en cours…'
                          : _pending != null
                          ? 'Réessayer le même envoi'
                          : _imageUploadFailed
                          ? 'Réessayer l’envoi des images'
                          : 'Envoyer le ticket',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class SupportUserError extends StatelessWidget {
  const SupportUserError(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}
