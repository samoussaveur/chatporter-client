import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import 'support_api.dart';
import 'support_attachment_gallery.dart';

part 'support_admin_dialogs.dart';
part 'support_admin_incidents.dart';

typedef _Record = Map<String, dynamic>;

const _statuses = {
  'waiting': 'En attente d’affectation',
  'in_progress': 'En cours de traitement',
  'instruction': 'En attente d’instruction',
  'archived': 'Archivé',
};
const _areas = {
  'login': 'Connexion',
  'messaging': 'Messagerie',
  'transport': 'Brancardage',
  'contacts': 'Contacts',
  'activity': 'Activité de brancardage',
  'settings': 'Réglages',
  'admin': 'Administration',
  'other': 'Autre',
};
const _impacts = {
  'continue': 'Peut continuer',
  'blocked': 'Une personne bloquée',
  'multiple': 'Plusieurs personnes bloquées',
};
const _priorities = {
  'normal': 'Normale',
  'high': 'Élevée',
  'critical': 'Critique',
};
const _actionLabels = {
  'assign': 'Affectation',
  'unassign': 'Retour à la file',
  'wait': 'Mise en attente',
  'resume': 'Reprise du traitement',
  'archive': 'Clôture',
  'reopen': 'Réouverture',
  'request_reopen': 'Demande de réouverture',
  'priority': 'Priorité modifiée',
  'link_incident': 'Rattaché à un incident',
  'unlink_incident': 'Rattachement retiré',
  'create': 'Création',
  'created': 'Création',
  'update': 'Point d’avancement',
  'notify': 'Informations diffusées',
  'remove_attachment': 'Image retirée',
};

List<_Record> _rows(Object? values) =>
    (values as List<dynamic>? ?? []).cast<_Record>();

String _date(Object? value) {
  final date = DateTime.tryParse(value?.toString() ?? '');
  return date == null
      ? '—'
      : DateFormat('dd/MM/yyyy à HH:mm').format(date.toLocal());
}

class SupportAdminPage extends StatefulWidget {
  const SupportAdminPage({super.key, required this.token});
  final String token;

  @override
  State<SupportAdminPage> createState() => _SupportAdminPageState();
}

class _SupportAdminPageState extends State<SupportAdminPage> {
  late final _api = SupportApi(widget.token);
  final _search = TextEditingController();
  final _reply = TextEditingController();
  final _scroll = ScrollController();
  final _writes = _WriteOperations();
  final _drafts = <String, (String, bool)>{};
  Timer? _searchTimer;
  _Record? _queueData, _detailData;
  String? _ticketId, _actorId, _queueError, _detailError, _mutationError;
  var _state = '';
  var _filters = const _QueueFilters();
  var _offset = 0;
  var _queueGeneration = 0;
  var _detailGeneration = 0;
  var _loading = true;
  var _detailLoading = false;
  var _busy = false;
  var _internal = false;
  var _accessDenied = false;
  var _showDetail = false;
  static const _pageSize = 50;

  @override
  void initState() {
    super.initState();
    unawaited(_openQueue());
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _search.dispose();
    _reply.dispose();
    _scroll.dispose();
    _api.close();
    super.dispose();
  }

  Future<void> _openQueue() async {
    setState(() {
      _accessDenied = false;
      _loading = true;
      _queueError = null;
    });
    try {
      final access = await _api.call('support/access');
      if (!mounted) return;
      if (access['admin'] != true) {
        setState(() {
          _accessDenied = true;
          _loading = false;
        });
        return;
      }
      _actorId = access['id'] as String?;
      await _loadQueue();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _queueError = '$error';
        _loading = false;
      });
    }
  }

  Future<void> _loadQueue({bool showProgress = true}) async {
    final generation = ++_queueGeneration;
    setState(() {
      _loading = showProgress;
      _queueError = null;
    });
    try {
      final query = _search.text.trim();
      final data = await _api.call(
        'support/tickets',
        query: {
          'scope': 'all',
          if (_state.isNotEmpty) 'state': _state else 'triage': 'true',
          if (query.isNotEmpty) 'q': query,
          if (_offset > 0) 'offset': '$_offset',
          ..._filters.query,
        },
      );
      if (!mounted || generation != _queueGeneration) return;
      setState(() {
        _queueData = data;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || generation != _queueGeneration) return;
      setState(() {
        _queueError = '$error';
        _loading = false;
      });
    }
  }

  void _reloadQueue() {
    _searchTimer?.cancel();
    _offset = 0;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(_loadQueue());
  }

  Future<void> _openTicket(String id) async {
    if (_busy) return;
    if (_ticketId != id) {
      final previous = _ticketId;
      if (previous != null) {
        if (_reply.text.trim().isEmpty) {
          _drafts.remove(previous);
        } else {
          _drafts[previous] = (_reply.text, _internal);
        }
      }
      _reply.text = _drafts[id]?.$1 ?? '';
      _internal = _drafts[id]?.$2 ?? false;
      _detailData = null;
      _mutationError = null;
    }
    final generation = ++_detailGeneration;
    setState(() {
      _ticketId = id;
      _showDetail = true;
      _detailLoading = true;
      _detailError = null;
    });
    try {
      final detail = await _api.call('support/tickets/$id');
      if (!mounted || generation != _detailGeneration) return;
      setState(() {
        _detailData = detail;
        _detailLoading = false;
      });
    } catch (error) {
      if (!mounted || generation != _detailGeneration) return;
      setState(() {
        _detailError = '$error';
        _detailLoading = false;
      });
    }
  }

  Future<bool> _write(String suffix, _Record body) async {
    final id = _ticketId;
    if (id == null || _busy) return false;
    setState(() {
      _busy = true;
      _mutationError = null;
    });
    try {
      ++_detailGeneration;
      final data = await _writes.send(
        _api,
        'support/tickets/$id/$suffix',
        body,
      );
      if (!mounted) return false;
      setState(() {
        _detailData = data;
        _detailLoading = false;
      });
      unawaited(_loadQueue(showProgress: false));
      return true;
    } catch (error) {
      if (!mounted) return false;
      setState(() {
        _detailLoading = false;
        _mutationError = '$error';
      });
      if (error is SupportFailure && error.status == 409) {
        _busy = false;
        await _openTicket(id);
        if (mounted) unawaited(_loadQueue(showProgress: false));
      }
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _action(_Record ticket, String action, [_Record? extra]) {
    if (_ticketId != ticket['id']) return Future.value(false);
    return _write('action', {
      'version': ticket['version'],
      'action': action,
      ...?extra,
    });
  }

  Future<void> _removeAttachment(String ticketId, String id) async {
    if (_busy || _ticketId != ticketId) {
      throw const SupportFailure('Actualisez le ticket puis réessayez.');
    }
    setState(() {
      ++_detailGeneration;
      _detailLoading = false;
      _busy = true;
    });
    try {
      final result = await _api.call(
        'support/tickets/$ticketId/attachments/$id/remove',
        body: {},
      );
      if (result['removed'] != true) {
        throw const SupportFailure(
          'Le retrait de l’image n’a pas été confirmé.',
        );
      }
      if (!mounted || _ticketId != ticketId) return;
      if (_detailData case final detail?) {
        setState(() {
          _detailData = {
            ...detail,
            'attachments': [
              for (final image in _rows(detail['attachments']))
                if (image['id'] != id) image,
            ],
          };
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && _showDetail && _ticketId == ticketId) {
      await _openTicket(ticketId);
    }
  }

  Future<void> _sendReply() async {
    final text = _reply.text.trim();
    if (text.isEmpty || text.length > 2000) return;
    final sent = await _write('message', {'text': text, 'internal': _internal});
    if (mounted && sent) {
      _drafts.remove(_ticketId);
      _reply.clear();
    }
  }

  void _notification(Object value) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('$value')));
  }

  Future<void> _changeFilters() async {
    final result = await showDialog<_QueueFilters>(
      context: context,
      builder: (context) =>
          _FilterDialog(filters: _filters, archived: _state == 'archived'),
    );
    if (!mounted || result == null) return;
    setState(() => _filters = result);
    _reloadQueue();
  }

  Future<void> _openIncidents({String? id}) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) =>
            _IncidentsPage(token: widget.token, startingId: id),
      ),
    );
    if (!mounted) return;
    final selected = _ticketId;
    if (selected != null && _showDetail) unawaited(_openTicket(selected));
    unawaited(_loadQueue(showProgress: false));
  }

  Future<void> _runAction(String value, _Record ticket) async {
    try {
      switch (value) {
        case 'assign_other':
          final options = await _api.call('support/options');
          if (!mounted) return;
          final assignee = await _choose(
            context,
            'Affecter le ticket',
            'Administrateur',
            {
              for (final admin in _rows(options['admins']))
                admin['id'] as String: '${admin['name']}',
            },
            current: ticket['assignee'] as String?,
          );
          if (assignee != null && mounted) {
            await _action(ticket, 'assign', {'assignee': assignee});
          }
        case 'wait':
          final result = await _askForText(
            context,
            title: 'Mettre en attente d’instruction',
            confirm: 'Mettre en attente',
            waiting: true,
            label: 'Précision à demander',
          );
          if (mounted && result != null) await _action(ticket, value, result);
        case 'archive':
          final result = await _askForText(
            context,
            title: 'Clôturer ${ticket['reference']}',
            label: 'Réponse de résolution au demandeur',
            confirm: 'Clôturer le ticket',
          );
          if (mounted && result != null) await _action(ticket, value, result);
        case 'priority':
          final choice = await _choose(
            context,
            'Priorité de traitement',
            'Priorité',
            _priorities,
            current: ticket['priority'] as String?,
          );
          if (mounted && choice != null) {
            await _action(ticket, value, {'priority': choice});
          }
        case 'similar':
          final data = await _api.call(
            'support/tickets/${ticket['id']}/similar',
          );
          if (!mounted) return;
          final choices = {
            for (final item in _rows(data['items']))
              item['id'] as String: '${item['reference']} · ${item['title']}',
          };
          if (choices.isEmpty) {
            _notification('Aucun ticket récent similaire.');
            return;
          }
          final choice = await _choose(
            context,
            'Tickets similaires',
            'Ticket à comparer',
            choices,
          );
          if (mounted && choice != null) await _openTicket(choice);
        case 'link_incident':
          final options = await _api.call('support/options');
          if (!mounted) return;
          final choice =
              await _choose(context, 'Rattacher à un incident', 'Incident', {
                'new': 'Créer un nouvel incident',
                for (final incident in _rows(options['incidents']))
                  if (incident['status'] != 'archived')
                    incident['id'] as String: '${incident['title']}',
              });
          if (!mounted || choice == null) return;
          if (choice != 'new') {
            await _action(ticket, value, {'incident_id': choice});
            return;
          }
          final input = await _editIncident(context, ticket: ticket);
          if (!mounted || input == null) return;
          final data = await _writes.send(_api, 'support/incidents', input);
          if (mounted) {
            await _action(ticket, value, {
              'incident_id': (data['incident'] as _Record)['id'],
            });
          }
        default:
          await _action(ticket, value);
      }
    } catch (error) {
      _notification(error);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 960;
      final showQueue = wide || !_showDetail;
      return PopScope(
        canPop: showQueue,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !showQueue) setState(() => _showDetail = false);
        },
        child: Scaffold(
          appBar: AppBar(
            leading: !showQueue
                ? BackButton(
                    onPressed: () => setState(() => _showDetail = false),
                  )
                : null,
            title: Text(
              showQueue ? 'Traitement des tickets' : 'Détail du ticket',
            ),
            actions: [
              if (showQueue && _queueData != null)
                IconButton(
                  onPressed: _openIncidents,
                  icon: const Icon(Icons.hub_outlined),
                  tooltip: 'Incidents',
                ),
              if (wide && _showDetail)
                IconButton(
                  onPressed: () => setState(() => _showDetail = false),
                  tooltip: 'Fermer le détail du ticket',
                  icon: const Icon(Icons.close),
                ),
              if (!_accessDenied)
                IconButton(
                  onPressed: _busy
                      ? null
                      : () {
                          unawaited(
                            _queueData == null ? _openQueue() : _loadQueue(),
                          );
                          if (_showDetail && _ticketId != null) {
                            unawaited(_openTicket(_ticketId!));
                          }
                        },
                  icon: const Icon(Icons.refresh),
                  tooltip: 'Actualiser',
                ),
            ],
          ),
          body: SafeArea(
            child: wide
                ? Row(
                    children: [
                      SizedBox(width: 420, child: _queue()),
                      const VerticalDivider(width: 1),
                      Expanded(child: _detail()),
                    ],
                  )
                : IndexedStack(
                    index: showQueue ? 0 : 1,
                    children: [
                      SizedBox.expand(child: _queue()),
                      SizedBox.expand(child: _detail()),
                    ],
                  ),
          ),
        ),
      );
    },
  );

  Widget _queue() {
    if (_accessDenied) {
      return const Center(
        child: Text('Cette console est réservée aux administrateurs.'),
      );
    }
    final queue = _queueData;
    if (queue == null && _queueError != null) {
      return _LoadError(text: _queueError!, retry: _openQueue);
    }
    if (queue == null) return const Center(child: CircularProgressIndicator());
    final counts = (queue['counts'] as _Record?) ?? const {};
    final items = _rows(queue['items']);
    final theme = Theme.of(context);
    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _search,
                maxLength: 120,
                decoration: const InputDecoration(
                  labelText: 'Rechercher un ticket',
                  hintText: 'Référence ou titre',
                  prefixIcon: Icon(Icons.search),
                  counterText: '',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (_) {
                  ++_queueGeneration;
                  _searchTimer?.cancel();
                  _searchTimer = Timer(
                    const Duration(milliseconds: 350),
                    _reloadQueue,
                  );
                },
                onSubmitted: (_) => _reloadQueue(),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: 'Filtres (${_filters.count})',
              onPressed: _changeFilters,
              icon: Badge.count(
                count: _filters.count,
                isLabelVisible: _filters.count > 0,
                child: const Icon(Icons.tune),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            ChoiceChip(
              selected: _state.isEmpty,
              label: const Text('À traiter'),
              onSelected: (active) {
                setState(() {
                  _state = active ? '' : 'waiting';
                  _filters = const _QueueFilters();
                });
                _reloadQueue();
              },
            ),
            FilterChip(
              selected: _filters.assignment == 'mine',
              label: const Text('Mes tickets affectés'),
              onSelected: (enabled) {
                setState(() {
                  if (enabled && _state.isEmpty) _state = 'active';
                  if (!enabled && _state == 'active') _state = '';
                  _filters = _filters.withAssignment(enabled ? 'mine' : '');
                });
                _reloadQueue();
              },
            ),
          ],
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final entry in _statuses.entries)
              ChoiceChip(
                selected: _state == entry.key,
                avatar: _StatusDot(status: entry.key),
                label: Text('${entry.value} (${counts[entry.key] ?? 0})'),
                onSelected: (_) {
                  setState(() {
                    _state = entry.key;
                    _filters = _filters.withoutAttentionAndDates();
                  });
                  _reloadQueue();
                },
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (_loading) const LinearProgressIndicator(),
        if (_queueError != null)
          _LoadError(text: _queueError!, retry: _loadQueue),
        if (!_loading && _queueError == null && items.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Text('Aucun ticket ne correspond à ces critères.'),
          ),
        if (_queueError == null)
          for (final ticket in items)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              clipBehavior: Clip.antiAlias,
              color: ticket['id'] == _ticketId
                  ? theme.colorScheme.secondaryContainer
                  : null,
              child: ListTile(
                selected: ticket['id'] == _ticketId,
                enabled: !_busy,
                title: Text('${ticket['title']}'),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${ticket['reference']} · ${_areas[ticket['area']] ?? 'Autre'}',
                      ),
                      Text(
                        '${_statuses[ticket['status']] ?? 'Ticket'} · ${ticket['assignee_name'] ?? 'Non affecté'}',
                      ),
                      Text(_date(ticket['updated_at'])),
                      if (_impacts.containsKey(ticket['impact']))
                        Text(_impacts[ticket['impact']]!),
                      if (ticket['priority'] == 'high' ||
                          ticket['priority'] == 'critical')
                        Text(
                          'Priorité ${_priorities[ticket['priority']]!.toLowerCase()}',
                        ),
                      if (ticket['attention'] == true ||
                          ticket['requested_reopen'] == true)
                        Text(
                          ticket['requested_reopen'] == true
                              ? 'Réouverture demandée'
                              : 'Nouvelle réponse',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                    ],
                  ),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _openTicket(ticket['id'] as String),
              ),
            ),
        if (_offset > 0 || queue['more'] == true)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              TextButton(
                onPressed: _loading || _offset == 0
                    ? null
                    : () => _changePage(-_pageSize),
                child: const Text('Page précédente'),
              ),
              TextButton(
                onPressed: _loading || queue['more'] != true
                    ? null
                    : () => _changePage(_pageSize),
                child: const Text('Page suivante'),
              ),
            ],
          ),
      ],
    );
  }

  void _changePage(int change) {
    _offset += change;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(_loadQueue());
  }

  Widget _detail() {
    if (!_showDetail || _ticketId == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('Sélectionnez un ticket pour consulter les échanges.'),
        ),
      );
    }
    if (_detailError != null) {
      return _LoadError(
        text: _detailError!,
        retry: () => _openTicket(_ticketId!),
      );
    }
    final data = _detailData;
    if (data == null) return const Center(child: CircularProgressIndicator());
    final ticket = data['ticket'] as _Record;
    final attachments = _rows(data['attachments']);
    final ticketId = ticket['id'] as String;
    final state = ticket['status'] as String;
    final active = state != 'archived';
    final assignee = ticket['assignee'];
    final owns = _actorId == null || assignee == _actorId;
    final more = <String, String>{
      if (active) ...{
        'assign_other': assignee == null ? 'Affecter à un admin' : 'Réaffecter',
        if (assignee != null && owns) 'unassign': 'Rendre à la file',
        'priority': 'Modifier la priorité',
        if (assignee == null || owns) 'archive': 'Clôturer',
      },
      if (ticket['kind'] == 'issue') 'similar': 'Voir les tickets similaires',
      if (active && ticket['kind'] == 'issue' && ticket['incident_id'] == null)
        'link_incident': 'Rattacher à un incident',
      if (active && ticket['incident_id'] != null)
        'unlink_incident': 'Retirer le rattachement',
    };
    final theme = Theme.of(context);
    return ListView(
      key: ValueKey(_ticketId),
      padding: const EdgeInsets.all(20),
      children: [
        if (_detailLoading || _busy) const LinearProgressIndicator(),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${ticket['reference']}',
                    style: theme.textTheme.labelLarge,
                  ),
                  Text(
                    '${ticket['title']}',
                    style: theme.textTheme.headlineSmall,
                  ),
                ],
              ),
            ),
            if (more.isNotEmpty)
              PopupMenuButton<String>(
                tooltip: 'Actions du ticket',
                enabled: !_busy,
                onSelected: (value) => _runAction(value, ticket),
                itemBuilder: (context) => [
                  for (final entry in more.entries)
                    PopupMenuItem(value: entry.key, child: Text(entry.value)),
                ],
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Chip(
              avatar: _StatusDot(status: state),
              label: Text(_statuses[state] ?? state),
            ),
            Text(_areas[ticket['area']] ?? 'Autre'),
            Text(
              ticket['kind'] == 'issue'
                  ? 'Dysfonctionnement'
                  : 'Demande d’aide',
            ),
            Text(
              'Priorité ${(_priorities[ticket['priority']] ?? 'Normale').toLowerCase()}',
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text('Demandeur · ${ticket['owner_name'] ?? 'Invité'}'),
        if (ticket['email'] case final String email when email.isNotEmpty)
          SelectableText('Contact facultatif · $email'),
        if (ticket['email_delivery_failed'] == true)
          const _InlineError(
            text: 'La dernière notification e-mail n’a pas pu être envoyée.',
          ),
        Text('Affectation · ${ticket['assignee_name'] ?? 'Non affecté'}'),
        Text('Reçu le ${_date(ticket['created_at'])}'),
        if (ticket['archived_at'] != null)
          Text('Clôturé le ${_date(ticket['archived_at'])}'),
        if (ticket['wait_reason'] == 'requester')
          const Text('Réponse du demandeur attendue'),
        if (ticket['wait_reason'] == 'internal')
          const Text('Retour interne attendu'),
        if (ticket['requested_reopen'] == true)
          const Text('Réouverture demandée'),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (state == 'waiting')
              FilledButton.icon(
                onPressed: _busy ? null : () => _runAction('assign', ticket),
                icon: const Icon(Icons.assignment_ind_outlined),
                label: const Text('Prendre en charge'),
              ),
            if (state == 'in_progress' && owns)
              FilledButton.icon(
                onPressed: _busy ? null : () => _runAction('wait', ticket),
                icon: const Icon(Icons.pause_circle_outline),
                label: const Text('Mettre en attente'),
              ),
            if (state == 'instruction' && owns)
              FilledButton.icon(
                onPressed: _busy ? null : () => _runAction('resume', ticket),
                icon: const Icon(Icons.play_arrow),
                label: const Text('Reprendre le traitement'),
              ),
            if (!active)
              FilledButton.icon(
                onPressed: _busy ? null : () => _runAction('reopen', ticket),
                icon: const Icon(Icons.unarchive_outlined),
                label: const Text('Rouvrir le ticket'),
              ),
            if (ticket['incident_id'] case final String id)
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _openIncidents(id: id),
                icon: const Icon(Icons.hub_outlined),
                label: const Text('Voir l’incident lié'),
              ),
          ],
        ),
        if (_mutationError != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _InlineError(text: _mutationError!),
          ),
        const SizedBox(height: 16),
        _SupportSection(
          title: 'Demande',
          children: [
            SelectableText('${ticket['description'] ?? ''}'),
            if (ticket['steps'] case final String steps
                when steps.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('Étapes pour reproduire', style: theme.textTheme.labelLarge),
              SelectableText(steps),
            ],
          ],
        ),
        if (attachments.isNotEmpty)
          _SupportSection(
            title: 'Images jointes',
            children: [
              SupportAttachmentGallery(
                attachments: attachments,
                load: (id) =>
                    _api.image('support/tickets/$ticketId/attachments/$id'),
                remove: (id) => _removeAttachment(ticketId, id),
              ),
            ],
          ),
        _SupportSection(
          title: 'Échanges',
          children: [
            if (_rows(data['messages']).isEmpty)
              const Text('Aucun échange pour le moment.'),
            for (final message in _rows(data['messages']))
              _MessageCard(message: message),
            if (active) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final mode in [false, true])
                    ChoiceChip(
                      selected: _internal == mode,
                      onSelected: _busy
                          ? null
                          : (_) => setState(() => _internal = mode),
                      label: Text(
                        mode
                            ? 'Ajouter une note interne'
                            : 'Répondre au demandeur',
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _reply,
                enabled: !_busy,
                minLines: 2,
                maxLines: 5,
                maxLength: 2000,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  labelText: _internal
                      ? 'Note visible par les admins'
                      : 'Message au demandeur',
                ),
              ),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FilledButton.icon(
                  onPressed: _busy || _reply.text.trim().isEmpty
                      ? null
                      : _sendReply,
                  icon: Icon(
                    _internal ? Icons.lock_outline : Icons.send_outlined,
                  ),
                  label: Text(
                    _internal ? 'Enregistrer la note' : 'Envoyer la réponse',
                  ),
                ),
              ),
            ],
          ],
        ),
        _History(items: _rows(data['history'])),
      ],
    );
  }
}

class _WriteOperations {
  final _pending = <String, String>{};

  Future<_Record> send(SupportApi api, String path, _Record body) async {
    final key = jsonEncode([path, body]);
    final operation = _pending.putIfAbsent(key, () => const Uuid().v4());
    try {
      final result = await api.call(
        path,
        body: {'operation_id': operation, ...body},
      );
      _pending.remove(key);
      return result;
    } on SupportFailure catch (error) {
      if (error.status == 409) _pending.remove(key);
      rethrow;
    }
  }
}

class _StatusDot extends StatelessWidget {
  const _StatusDot({required this.status});
  final String status;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Icon(
      Icons.circle,
      size: 12,
      color: switch (status) {
        'waiting' => Colors.blue.shade700,
        'in_progress' => Colors.green.shade700,
        'instruction' => Colors.orange.shade800,
        _ => Colors.grey.shade700,
      },
    ),
  );
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      text,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.text, required this.retry});
  final String text;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _InlineError(text: text),
          TextButton(onPressed: retry, child: const Text('Réessayer')),
        ],
      ),
    ),
  );
}

class _SupportSection extends StatelessWidget {
  const _SupportSection({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 14),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    ),
  );
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({required this.message});
  final _Record message;

  @override
  Widget build(BuildContext context) {
    final internal = message['internal'] == true;
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      color: internal
          ? theme.colorScheme.tertiaryContainer
          : theme.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${internal ? 'Note interne · ' : ''}${message['author'] ?? 'Support'}',
              style: theme.textTheme.labelLarge,
            ),
            Text(
              _date(message['created_at']),
              style: theme.textTheme.labelSmall,
            ),
            const SizedBox(height: 4),
            SelectableText('${message['text']}'),
          ],
        ),
      ),
    );
  }
}

class _History extends StatelessWidget {
  const _History({required this.items});
  final List<_Record> items;

  @override
  Widget build(BuildContext context) => Card(
    child: ExpansionTile(
      title: const Text('Historique'),
      subtitle: Text('${items.length} événement(s)'),
      children: [
        if (items.isEmpty)
          const ListTile(title: Text('Aucun événement enregistré.')),
        for (final item in items)
          ListTile(
            title: Text(_actionLabels[item['action']] ?? '${item['action']}'),
            subtitle: Text(
              [
                '${item['author'] ?? 'Support'} · ${_date(item['created_at'])}',
                if (item['text'] case final String text when text.isNotEmpty)
                  text,
              ].join('\n'),
            ),
          ),
      ],
    ),
  );
}
