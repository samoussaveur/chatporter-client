import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import 'support_api.dart';
import 'support_attachment_gallery.dart';
import 'support_user_form.dart';

const _statuses = {
  'waiting': ('En attente d’affectation', Icons.schedule_outlined),
  'in_progress': ('En cours de traitement', Icons.play_circle_outline),
  'instruction': ('En attente d’instruction', Icons.pending_outlined),
  'archived': ('Archivé', Icons.inventory_2_outlined),
};

const _historyLabels = {
  'create': 'Ticket enregistré',
  'created': 'Ticket enregistré',
  'assign': 'Prise en charge',
  'wait': 'Mis en attente d’instruction',
  'resume': 'Traitement repris',
  'unassign': 'En attente d’affectation',
  'archive': 'Ticket archivé',
  'reopen': 'Ticket rouvert',
  'request_reopen': 'Réouverture demandée',
};

class SupportStatusLabel extends StatelessWidget {
  const SupportStatusLabel({super.key, required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (label, icon) = _statuses[status] ?? ('Statut inconnu', Icons.help);
    final theme = Theme.of(context);
    final color = switch (status) {
      'waiting' => theme.colorScheme.primary,
      'in_progress' =>
        theme.brightness == Brightness.dark
            ? Colors.green.shade200
            : Colors.green.shade800,
      'instruction' =>
        theme.brightness == Brightness.dark
            ? Colors.orange.shade200
            : Colors.orange.shade900,
      _ => theme.colorScheme.onSurfaceVariant,
    };
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 5,
      children: [
        ExcludeSemantics(child: Icon(icon, size: 15, color: color)),
        Text(label, style: TextStyle(color: color)),
      ],
    );
  }
}

class SupportUserDetail extends StatefulWidget {
  const SupportUserDetail({
    super.key,
    required this.api,
    this.id,
    this.reference,
    this.code,
    this.initial,
    this.onChanged,
  }) : assert(id != null || (reference != null && code != null));

  final SupportApi api;
  final String? id;
  final String? reference;
  final String? code;
  final Map<String, dynamic>? initial;
  final VoidCallback? onChanged;

  @override
  State<SupportUserDetail> createState() => _SupportUserDetailState();
}

class _SupportUserDetailState extends State<SupportUserDetail> {
  late Future<Map<String, dynamic>> _future = widget.initial == null
      ? _load()
      : Future.value(widget.initial);
  final _message = TextEditingController();
  String? _operationId;
  String? _attemptedText;
  String? _attemptedAction;
  String? _error;
  bool _sending = false;
  bool get _guest => widget.id == null;

  Map<String, dynamic> get _credentials => {
    'reference': widget.reference,
    'code': widget.code,
  };

  Future<Map<String, dynamic>> _load() async {
    if (_guest) return widget.api.call('support/guest', body: _credentials);
    final path = 'support/tickets/${widget.id}';
    final detail = await widget.api.call(path, query: const {'scope': 'mine'});
    final ticket = detail['ticket'] as Map<String, dynamic>;
    final update = ticket['requester_update_at'];
    if (ticket['unread_update'] == true && update is String) {
      try {
        await widget.api.call('$path/seen', body: {'update_at': update});
        if (mounted) widget.onChanged?.call();
      } on SupportFailure {
        // Keep the readable detail available if acknowledging the alert fails.
      }
    }
    return detail;
  }

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  void _reload() => setState(() {
    _error = null;
    _future = _load();
  });

  Future<void> _submit({required bool reopen, required int version}) async {
    final text = _message.text.trim();
    if (_sending || text.isEmpty) return;
    final action = reopen ? 'request_reopen' : 'message';
    if (_attemptedText != text || _attemptedAction != action) {
      _operationId = const Uuid().v4();
      _attemptedText = text;
      _attemptedAction = action;
    }
    setState(() {
      _error = null;
      _sending = true;
    });

    try {
      final result = _guest
          ? await widget.api.call(
              reopen ? 'support/guest/reopen' : 'support/guest/message',
              body: {
                ..._credentials,
                'operation_id': _operationId,
                'text': text,
              },
            )
          : await widget.api.call(
              'support/tickets/${widget.id}/${reopen ? 'action' : 'message'}',
              query: const {'scope': 'mine'},
              body: {
                'operation_id': _operationId,
                'text': text,
                if (reopen) ...{'action': action, 'version': version},
              },
            );
      if (!mounted) return;
      _message.clear();
      _attemptedText = _attemptedAction = _operationId = null;
      setState(() {
        _future = Future.value(result);
      });
      widget.onChanged?.call();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            reopen ? 'Demande de réouverture transmise.' : 'Message envoyé.',
          ),
        ),
      );
    } on SupportFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _error = failure.message;
        if (failure.status == 409) _future = _load();
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _verifyEmail() async {
    final verified = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _VerifyEmailDialog(api: widget.api, credentials: _credentials),
    );
    if (mounted && verified == true) _reload();
  }

  String _date(dynamic value) {
    final date = value is String ? DateTime.tryParse(value)?.toLocal() : null;
    return date == null ? '' : DateFormat('dd/MM/yyyy · HH:mm').format(date);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting &&
          !snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError || !snapshot.hasData) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SupportUserError(
                  snapshot.error?.toString() ?? 'Ticket indisponible.',
                ),
                TextButton(onPressed: _reload, child: const Text('Réessayer')),
              ],
            ),
          ),
        );
      }
      return _content(context, snapshot.data!);
    },
  );

  Widget _content(BuildContext context, Map<String, dynamic> result) {
    final theme = Theme.of(context);
    final ticket = result['ticket'] as Map<String, dynamic>;
    final status = ticket['status'] as String;
    final archived = status == 'archived';
    final waitForRequester = ticket['wait_reason'] == 'requester';
    final reopenPending = ticket['requested_reopen'] == true;
    final nextAction = switch (status) {
      'waiting' => 'Le support va prendre en charge votre ticket.',
      'in_progress' => 'Le support traite votre ticket.',
      'instruction' when waitForRequester => 'Votre réponse est attendue.',
      'instruction' => 'Le support attend un retour.',
      'archived' when reopenPending => 'Réouverture demandée au support.',
      'archived' => 'Le traitement de ce ticket est terminé.',
      _ => '',
    };
    final messages = (result['messages'] as List? ?? const [])
        .cast<Map<String, dynamic>>()
        .where((message) => message['internal'] != true);
    final attachments = (result['attachments'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    final history = (result['history'] as List? ?? const [])
        .cast<Map<String, dynamic>>()
        .where((event) => _historyLabels.containsKey(event['action']));
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 850),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                Text(ticket['reference'] as String),
                SupportStatusLabel(status: status),
                IconButton(
                  tooltip: 'Actualiser le ticket',
                  onPressed: _sending ? null : _reload,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            Text(
              ticket['title'] as String,
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              [
                supportKinds[ticket['kind']] ?? 'Ticket',
                supportAreas[ticket['area']] ?? 'Autre',
                _date(ticket['created_at']),
              ].where((part) => part.isNotEmpty).join(' · '),
            ),
            const SizedBox(height: 12),
            Card(
              color: theme.colorScheme.secondaryContainer,
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  nextAction,
                  style: TextStyle(
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                ),
              ),
            ),
            if (_guest &&
                ticket['email_notifications'] == true &&
                ticket['email_verified'] != true)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: _verifyEmail,
                  icon: const Icon(Icons.mark_email_unread_outlined),
                  label: const Text('Vérifier mon adresse e-mail'),
                ),
              ),
            const SizedBox(height: 24),
            Text('Description', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            SelectableText(ticket['description'] as String? ?? ''),
            if ((ticket['steps'] as String?)?.isNotEmpty == true) ...[
              const SizedBox(height: 16),
              Text(
                'Étapes pour reproduire',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              SelectableText(ticket['steps'] as String),
            ],
            if (attachments.isNotEmpty) ...[
              const SizedBox(height: 24),
              Semantics(
                header: true,
                child: Text(
                  'Images jointes',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              const SizedBox(height: 8),
              SupportAttachmentGallery(
                attachments: attachments,
                load: (id) => _guest
                    ? widget.api.image(
                        'support/guest/attachment',
                        body: {..._credentials, 'id': id},
                      )
                    : widget.api.image(
                        'support/tickets/${widget.id}/attachments/$id',
                      ),
              ),
            ],
            const SizedBox(height: 24),
            Text('Échanges', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            if (messages.isEmpty) const Text('Aucun échange pour le moment.'),
            for (final message in messages)
              Card(
                margin: const EdgeInsets.symmetric(vertical: 4),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 10,
                        children: [
                          Text(
                            message['author'] as String? ?? 'Support',
                            style: theme.textTheme.titleSmall,
                          ),
                          Text(_date(message['created_at'])),
                        ],
                      ),
                      const SizedBox(height: 6),
                      SelectableText(message['text'] as String? ?? ''),
                    ],
                  ),
                ),
              ),
            if (!archived || !reopenPending) ...[
              const SizedBox(height: 16),
              TextField(
                controller: _message,
                readOnly: _sending,
                textCapitalization: TextCapitalization.sentences,
                minLines: 2,
                maxLines: 6,
                maxLength: 4000,
                decoration: InputDecoration(
                  labelText: archived
                      ? 'Motif de réouverture'
                      : 'Votre réponse',
                ),
              ),
              if (_error != null) SupportUserError(_error!),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _message,
                  builder: (context, draft, _) => FilledButton(
                    onPressed: _sending || draft.text.trim().isEmpty
                        ? null
                        : () => _submit(
                            reopen: archived,
                            version: ticket['version'] as int,
                          ),
                    child: Text(
                      _sending
                          ? 'Envoi en cours…'
                          : archived
                          ? 'Demander une réouverture'
                          : 'Envoyer la réponse',
                    ),
                  ),
                ),
              ),
            ],
            if (history.isNotEmpty) ...[
              const SizedBox(height: 20),
              ExpansionTile(
                title: const Text('Historique du ticket'),
                children: [
                  for (final event in history)
                    ListTile(
                      title: Text(_historyLabels[event['action']]!),
                      subtitle: Text(_date(event['created_at'])),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _VerifyEmailDialog extends StatefulWidget {
  const _VerifyEmailDialog({required this.api, required this.credentials});

  final SupportApi api;
  final Map<String, dynamic> credentials;

  @override
  State<_VerifyEmailDialog> createState() => _VerifyEmailDialogState();
}

class _VerifyEmailDialogState extends State<_VerifyEmailDialog> {
  final _code = TextEditingController();
  String? _error;
  bool _requested = false;
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _send({bool resend = false}) async {
    final verify = _requested && !resend;
    if (_busy || (verify && _code.text.trim().isEmpty)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.api.call(
        verify ? 'support/guest/email/verify' : 'support/guest/email/request',
        body: {
          ...widget.credentials,
          if (verify) 'verification_code': _code.text.trim(),
        },
      );
      if (!mounted) return;
      if (result['verified'] == true) {
        Navigator.of(context).pop(true);
      } else {
        setState(() => _requested = true);
      }
    } on SupportFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Vérifier mon adresse e-mail'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _requested
              ? 'Saisissez le code reçu par e-mail.'
              : 'Activez les alertes pour ce ticket. Votre code privé '
                    'reste utilisable dans tous les cas.',
        ),
        if (_requested) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _code,
            keyboardType: TextInputType.text,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'Code de vérification',
            ),
            onSubmitted: (_) => _send(),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          SupportUserError(_error!),
        ],
      ],
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('Fermer'),
      ),
      if (_requested)
        TextButton(
          onPressed: _busy ? null : () => _send(resend: true),
          child: const Text('Renvoyer le code'),
        ),
      FilledButton(
        onPressed: _busy ? null : _send,
        child: Text(_requested ? 'Valider le code' : 'Recevoir un code'),
      ),
    ],
  );
}
