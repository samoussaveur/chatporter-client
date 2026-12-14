import 'package:twake_chat/modules/support/support_menu.dart';
import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart' show Profile;
import 'package:twake_chat/modules/brancardage/delete_confirmation.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:twake_chat/pages/contacts_tab/widgets/add_contact/add_contact_dialog.dart';
import 'package:twake_chat/presentation/mixins/go_to_direct_chat_mixin.dart';
import 'package:twake_chat/presentation/model/search/presentation_search.dart';
import 'package:twake_chat/utils/adaptive_bottom_sheet.dart';
import 'package:twake_chat/widgets/matrix.dart';
import 'package:twake_chat/widgets/profile_bottom_sheet.dart';
import 'package:uuid/uuid.dart';
import 'package:universal_html/html.dart' as html;
import 'request_filters.dart';
import 'request_refresh.dart';
import 'archive_list.dart';
import 'brancardage_api.dart';
import 'create_transport_request.dart';

const _states = {
  'waiting': 'En attente d’affectation',
  'in_progress': 'En cours de traitement',
  'instruction': 'En attente d’instruction',
  'archived': 'Archivé',
};
const _colors = {
  'waiting': Colors.blue,
  'in_progress': Colors.green,
  'instruction': Colors.orange,
  'archived': Colors.grey,
};
const _actions = {
  'assign': 'S’affecter',
  'resume': 'Reprendre le traitement',
  'unassign': 'Se désaffecter',
  'instruction': 'Attendre une instruction',
  'close': 'Clôturer',
  'reopen': 'Désarchiver',
};
const _reasons = {
  'accompli': 'Transport accompli',
  'annulation': 'Annulation',
  'doublon': 'Doublon',
  'impossibilite': 'Impossibilité',
};

TransportRequestType? _requestType(Map<String, dynamic> data) =>
    TransportRequestType.values
        .where((type) => type.code == data['request_type'])
        .firstOrNull;

IconData _requestIcon(TransportRequestType? type) => switch (type) {
  TransportRequestType.patientTransfer => Icons.bed_outlined,
  TransportRequestType.specimen => Icons.science_outlined,
  TransportRequestType.equipment => Icons.medical_services_outlined,
  TransportRequestType.transferAssistance => Icons.volunteer_activism_outlined,
  null => Icons.assignment_outlined,
};

List<String> _requestDestinations(Map<String, dynamic> data) => [
  if (data['destination'] is String &&
      (data['destination'] as String).isNotEmpty)
    data['destination'] as String,
  if (data['additional_destinations'] case final List<dynamic> destinations)
    for (final destination in destinations)
      if (destination case {'name': final String name} when name.isNotEmpty)
        name,
];

String _requestTitle(Map<String, dynamic> data) {
  final patient = "${data['last_name'] ?? ''} ${data['first_name'] ?? ''}"
      .trim();
  final type = _requestType(data);
  return [
    type?.label ?? 'Type non renseigné',
    if (patient.isNotEmpty) patient,
  ].join(' · ');
}

class BrancardagePage extends StatefulWidget {
  const BrancardagePage({super.key, required this.onReturnToMessaging});
  final VoidCallback onReturnToMessaging;
  @override
  State<BrancardagePage> createState() => _BrancardagePageState();
}

class _BrancardagePageState extends State<BrancardagePage> {
  BrancardageApi? _api;
  String? _account;
  Map<String, dynamic>? _me, _detail;
  List<dynamic> _items = [];
  Map<String, dynamic> _counts = {};
  String _status = 'waiting';
  bool _personal = false;
  RequestFilters _filters = const RequestFilters();
  RequestOrder _order = RequestOrder.newest;
  int? _resultCount;
  int _listRevision = 0;
  bool get _scheduledOnly => !_personal && _filters.timing == 'scheduled';
  RequestOrder get _effectiveOrder =>
      !_scheduledOnly && _order == RequestOrder.appointment
      ? RequestOrder.newest
      : _order;
  Set<String>? _personalStates;
  Map<String, dynamic> _personalCounts = {};

  bool get _manager => _me?['manage'] == true;
  static const _defaultStates = {'waiting', 'in_progress', 'instruction'};
  static const _availableStates = {..._defaultStates, 'archived'};
  Set<String> get _chosenStates => _personalStates ?? _defaultStates;
  bool get _showsArchives =>
      _personal ? _chosenStates.contains('archived') : _status == 'archived';
  bool get _showsActive =>
      !_showsArchives ||
      _personal && _chosenStates.any((state) => state != 'archived');

  String? _selected, _error;
  bool _busy = false, _loading = true, _more = false;
  int _generation = 0, _offset = 0;
  int _archiveRevision = 0;
  static const _metricsInterval = Duration(seconds: 30);
  DateTime? _lastMetricsAt;
  bool _metricsPending = true;
  String _archiveQuery = '';
  Timer? _debounce;
  late final _refreshCoordinator = RequestRefresh(
    load: _loadRequests,
    canPoll: () => !_busy && _debounce?.isActive != true,
  );
  bool get _isVisible => !kIsWeb || html.document.hidden != true;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      html.document.addEventListener('visibilitychange', _onVisibilityChange);
    }
  }

  void _onVisibilityChange(html.Event event) {
    final visible = _isVisible;
    _refreshCoordinator.setVisible(visible);
    if (visible && _api != null) unawaited(_refresh());
  }

  final _search = TextEditingController();
  final _message = TextEditingController();
  String? _messageOperation;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final client = Matrix.of(context).client;
    final key = '${client.homeserver}|${client.userID}';
    if (_account == key) return;
    _generation++;
    _account = key;
    _api?.close();
    _api = BrancardageApi(client.accessToken ?? '');
    _me = _detail = null;
    _items = [];
    _counts = {};
    _lastMetricsAt = null;
    _metricsPending = true;
    _personal = false;
    _personalStates = null;
    _filters = const RequestFilters();
    _order = RequestOrder.newest;
    _resultCount = null;
    _listRevision++;
    _personalCounts = {};
    _status = 'waiting';
    _offset = 0;
    _loading = true;
    _selected = null;
    _message.clear();
    _messageOperation = null;
    _debounce?.cancel();
    _refreshCoordinator.setVisible(_isVisible);
    _refresh();
  }

  @override
  void dispose() {
    if (kIsWeb) {
      html.document.removeEventListener(
        'visibilitychange',
        _onVisibilityChange,
      );
    }
    _refreshCoordinator.dispose();
    _debounce?.cancel();
    _api?.close();
    _search.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _refresh({bool metrics = true}) {
    if (metrics) _metricsPending = true;
    if (_showsArchives && mounted) {
      setState(() => _archiveQuery = _search.text.trim());
    }
    return _refreshCoordinator.refresh();
  }

  Future<void> _loadRequests(bool Function() isCurrent) async {
    final api = _api;
    if (api == null) return;
    final selected = _selected;
    final status = _status;
    final personal = _personal;
    final showActive = _showsActive;
    final lastMetrics = _lastMetricsAt;
    final includeMetrics =
        _metricsPending ||
        lastMetrics == null ||
        DateTime.now().difference(lastMetrics) >= _metricsInterval;
    final query = Uri(
      queryParameters: {
        'status': personal ? 'mine' : status,
        'q': _search.text,
        'offset': '$_offset',
        if (!includeMetrics) 'include_metrics': 'false',
        if (!showActive) 'summary_only': 'true',
        if (personal)
          'states': _chosenStates
              .where((state) => state != 'archived')
              .join(',')
        else
          ..._filters.parameters(),
        if (status != 'archived' && _effectiveOrder != RequestOrder.newest)
          'sort': _effectiveOrder.name,
      },
    ).query;
    try {
      final me = await api.call('me');
      if (!isCurrent()) return;
      final list = showActive || includeMetrics
          ? await api.call('requests?$query')
          : null;
      if (!isCurrent()) return;
      final detail = selected == null
          ? null
          : await api.call('requests/$selected');
      if (!isCurrent()) return;
      setState(() {
        _me = me;
        if (list != null && showActive) {
          _items = list['items'] as List;
          _more = list['more'] == true;
        }
        // Older servers can return counters on every read. New servers omit
        // them during the lightweight cycle.
        if (list?['counts'] case final Map<String, dynamic> counts) {
          _counts = counts;
          _personalCounts =
              (list?['personal_counts'] as Map<String, dynamic>?) ?? {};
          if (showActive) _resultCount = (list?['total'] as num?)?.toInt();
          _lastMetricsAt = DateTime.now();
          _metricsPending = false;
        }
        _detail = detail;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!isCurrent()) return;
      setState(() {
        _loading = false;
        _error = e is BrancardageFailure
            ? e.message
            : 'Connexion au brancardage indisponible. Vos saisies sont conservées ; réessayez.';
      });
    }
  }

  Future<void> _select(String? id) async {
    if (_busy || id == _selected) return;
    if (_message.text.isNotEmpty && id != _selected) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Message non envoyé'),
          content: const Text('Abandonner le message en cours de rédaction ?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Conserver'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Abandonner'),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    setState(() {
      _selected = id;
      _detail = null;
      _message.clear();
      _messageOperation = null;
    });
    await _refresh(metrics: false);
  }

  Future<void> _mutate(Map<String, dynamic> action) async {
    final id = _selected;
    final version = _detail?['version'];
    if (_busy || id == null || version == null) return;
    setState(() => _busy = true);
    try {
      final result = await _api!.call(
        'requests/$id/actions',
        body: {
          'operation_id': const Uuid().v4(),
          'expected_version': version,
          'action': action,
        },
      );
      if (!mounted) return;
      setState(() {
        _detail = result;
        if (_showsArchives) _archiveRevision++;
        _error = null;
      });
      await _refresh();
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is BrancardageFailure
              ? e.message
              : 'Envoi non confirmé. Actualisez la demande avant de réessayer.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _instruction() async {
    final text = await _ask(
      'Attente d’instruction',
      'Précisez l’instruction attendue (message obligatoire).',
    );
    if (text != null && text.trim().isNotEmpty) {
      await _mutate({'type': 'instruction', 'message': text.trim()});
    }
  }

  Future<String?> _ask(String title, String label) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(title),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLines: 4,
            maxLength: 4000,
            decoration: InputDecoration(labelText: label),
            onChanged: (_) => update(() {}),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: controller.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, controller.text),
              child: const Text('Confirmer'),
            ),
          ],
        ),
      ),
    );
    // Dialog widgets finish their exit animation before controllers are disposed.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    controller.dispose();
    return result;
  }

  Future<void> _close() async {
    String? reason;
    final explanation = TextEditingController();
    final required = _detail!['assignment']['assignee'] == null;
    final action = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Clôturer la demande'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  decoration: const InputDecoration(
                    labelText: 'Motif obligatoire',
                  ),
                  items: _reasons.entries
                      .map(
                        (e) => DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => update(() => reason = value),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: explanation,
                  maxLines: 3,
                  maxLength: 4000,
                  decoration: InputDecoration(
                    labelText: required
                        ? 'Explication obligatoire'
                        : 'Explication',
                  ),
                  onChanged: (_) => update(() {}),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed:
                  reason == null || required && explanation.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, {
                      'type': 'close',
                      'reason': reason,
                      'explanation': explanation.text.trim(),
                    }),
              child: const Text('Clôturer'),
            ),
          ],
        ),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    explanation.dispose();
    if (action != null) await _mutate(action);
  }

  Future<void> _send() async {
    if (_busy || _message.text.trim().isEmpty || _selected == null) return;
    _messageOperation ??= const Uuid().v4();
    final text = _message.text.trim();
    setState(() => _busy = true);
    try {
      final result = await _api!.call(
        'requests/$_selected/messages',
        body: {'operation_id': _messageOperation, 'text': text},
      );
      if (mounted) {
        setState(() {
          _detail = result;
          _message.clear();
          _messageOperation = null;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is BrancardageFailure
              ? e.message
              : 'Message non confirmé. Réessayez : le même envoi ne sera pas dupliqué.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _create() async {
    final type = await showDialog<TransportRequestType>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Type de demande'),
        children: [
          for (final type in TransportRequestType.values)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, type),
              child: Text(type.label),
            ),
        ],
      ),
    );
    if (!mounted || type == null || _api == null) return;
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => CreateTransportRequest(api: _api!, requestType: type),
      ),
    );
    if (result != null && mounted) {
      setState(() {
        _status = 'waiting';
        _offset = 0;
        _selected = result['id'] as String;
        _detail = result;
      });
      await _refresh();
    }
  }

  Widget _badge(String status) => Chip(
    avatar: Icon(Icons.circle, color: _colors[status], size: 14),
    label: Text(_states[status] ?? status),
  );
  Widget _requestTile(Map<String, dynamic> r) {
    final d = r['data'] as Map<String, dynamic>;
    final destinations = _requestDestinations(d);
    final status = r['assignment']['status'];
    final destination = destinations.firstOrNull ?? 'Destination à préciser';
    final extra = destinations.length - 1;
    final assignee = r['assignee_name'] as String?;
    final stateLabel = [
      _states[status] ?? status,
      if (!_personal && assignee != null) assignee,
    ].join(' · ');
    final destinationsLabel = extra > 0
        ? '$destination +$extra destination${extra == 1 ? '' : 's'}'
        : destination;
    return ListTile(
      selected: r['id'] == _selected,
      leading: Icon(
        _requestIcon(_requestType(d)),
        color: _colors[r['assignment']['status']],
      ),
      title: Text('${r['reference'] ?? r['id']} · ${_requestTitle(d)}'),
      subtitle: Text('${d['origin']} → $destinationsLabel\n$stateLabel'),
      isThreeLine: true,
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _select(r['id'] as String),
    );
  }

  void _changeList(VoidCallback change) {
    _debounce?.cancel();
    setState(() {
      change();
      _offset = 0;
      _items = [];
      _resultCount = null;
      _listRevision++;
      _more = false;
      _loading = true;
    });
    _refresh();
  }

  Widget _statusFilter(String status, String label) => ChoiceChip(
    label: Text('$label (${_counts[status] ?? 0})'),
    selected: _status == status,
    avatar: Icon(Icons.circle, size: 12, color: _colors[status]),
    onSelected: _busy
        ? null
        : (_) {
            if (_status != status) _changeList(() => _status = status);
          },
  );

  String get _personalFilterLabel {
    final states = _chosenStates;
    if (setEquals(states, _defaultStates)) return 'Actives';
    if (states.length == 1) return _states[states.single]!;
    return '${states.length} états';
  }

  Future<void> _filterPersonal() async {
    final states = {..._chosenStates};
    final selected = await showDialog<Set<String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('États des demandes'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final state in _availableStates)
                  CheckboxListTile(
                    title: Text(_states[state]!),
                    value: states.contains(state),
                    onChanged: (selected) => update(() {
                      if (selected == true) {
                        states.add(state);
                      } else {
                        states.remove(state);
                      }
                    }),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, _defaultStates),
              child: const Text('Réinitialiser'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, states),
              child: const Text('Appliquer'),
            ),
          ],
        ),
      ),
    );
    if (mounted && selected != null) {
      _changeList(() => _personalStates = selected);
    }
  }

  Widget _scopeControls({required bool compact}) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            PopupMenuButton<bool>(
              tooltip: 'Choisir les demandes à afficher',
              initialValue: _personal,
              enabled: !_busy && _me != null,
              onSelected: (personal) {
                if (_personal != personal) {
                  _changeList(() => _personal = personal);
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: false,
                  child: Text('Toutes les demandes'),
                ),
                PopupMenuItem(
                  value: true,
                  child: Text('Mes demandes (${_counts['mine'] ?? 0})'),
                ),
              ],
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              child: _menuFace(
                icon: Icons.view_list_outlined,
                label: _personal ? 'Mes demandes' : 'Toutes les demandes',
                selected: _personal,
              ),
            ),
            if (_personal)
              OutlinedButton.icon(
                onPressed: _busy ? null : _filterPersonal,
                icon: const Icon(Icons.filter_list),
                label: Text(_personalFilterLabel),
              )
            else if (compact)
              PopupMenuButton<String>(
                tooltip: 'Choisir un état',
                initialValue: _status,
                enabled: !_busy,
                onSelected: (state) {
                  if (_status != state) _changeList(() => _status = state);
                },
                itemBuilder: (_) => [
                  for (final entry in _states.entries)
                    PopupMenuItem(
                      value: entry.key,
                      child: Text(
                        '${entry.value} (${_counts[entry.key] ?? 0})',
                      ),
                    ),
                ],
                child: _menuFace(
                  icon: Icons.circle,
                  iconColor: _colors[_status],
                  label: '${_states[_status]} (${_counts[_status] ?? 0})',
                ),
              )
            else if (!_personal)
              for (final state in _states.entries)
                _statusFilter(state.key, state.value),
          ],
        ),
        if (_personal)
          Text(
            _manager ? 'Créées par moi ou affectées à moi' : 'Créées par moi',
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    ),
  );

  Widget _menuFace({
    IconData? icon,
    Color? iconColor,
    required String label,
    bool selected = false,
    bool outlined = true,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      constraints: const BoxConstraints(minHeight: 40),
      decoration: BoxDecoration(
        color: selected ? colors.secondaryContainer : colors.surface,
        border: outlined ? Border.all(color: colors.outlineVariant) : null,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: iconColor == null ? 16 : 10, color: iconColor),
            const SizedBox(width: 6),
          ],
          Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 4),
          const Icon(Icons.expand_more, size: 16),
        ],
      ),
    );
  }

  Widget _emptyList() {
    if (!_personal) {
      final filtered = _filters.parameters().isNotEmpty;
      return Center(
        child: filtered
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Aucune demande ne correspond à ces filtres.'),
                  TextButton(
                    onPressed: () =>
                        _changeList(() => _filters = const RequestFilters()),
                    child: const Text('Réinitialiser les filtres'),
                  ),
                ],
              )
            : const Text('Aucune demande dans cet état.'),
      );
    }
    final hasFilters =
        _search.text.trim().isNotEmpty ||
        !setEquals(_chosenStates, _defaultStates);
    final noPersonalRequests = _personalCounts.values.every(
      (count) => count == 0,
    );
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              noPersonalRequests
                  ? _manager
                        ? 'Vous n’avez créé aucune demande et aucune ne vous est affectée.'
                        : 'Vous n’avez créé aucune demande.'
                  : hasFilters
                  ? 'Aucune demande ne correspond à ces filtres.'
                  : 'Vous n’avez aucune demande active.',
              textAlign: TextAlign.center,
            ),
            if (hasFilters)
              TextButton(
                onPressed: () => _changeList(() {
                  _search.clear();
                  _personalStates = null;
                }),
                child: const Text('Réinitialiser les filtres'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _activeList({bool nested = false}) => _loading
      ? const Center(child: CircularProgressIndicator())
      : _items.isEmpty
      ? nested
            ? const SizedBox.shrink()
            : _emptyList()
      : ListView.separated(
          key: nested
              ? null
              : PageStorageKey((_account, _listRevision, _offset)),
          shrinkWrap: nested,
          physics: nested ? const NeverScrollableScrollPhysics() : null,
          itemCount: _items.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, index) =>
              _requestTile(_items[index] as Map<String, dynamic>),
        );

  Widget _pagination() => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      TextButton(
        onPressed: _offset == 0
            ? null
            : () {
                _offset -= 100;
                _refresh(metrics: false);
              },
        child: const Text('Précédentes'),
      ),
      TextButton(
        onPressed: !_more
            ? null
            : () {
                _offset += 100;
                _refresh(metrics: false);
              },
        child: const Text('Suivantes'),
      ),
    ],
  );

  Future<void> _openFilters() async {
    final result = await chooseRequestFilters(
      context,
      _filters,
      archived: _showsArchives,
    );
    if (mounted && result != null) {
      _changeList(() => _filters = result);
    }
  }

  Widget _list({required bool compact}) {
    final labels = _personal ? const <String, String>{} : _filters.labels;
    final search = TextField(
      controller: _search,
      decoration: const InputDecoration(
        labelText: 'Rechercher',
        hintText: 'Patient, lieu ou demande',
        prefixIcon: Icon(Icons.search),
        border: OutlineInputBorder(),
        isDense: true,
      ),
      onChanged: (_) {
        _refreshCoordinator.invalidate();
        _debounce?.cancel();
        _debounce = Timer(const Duration(milliseconds: 350), () {
          _changeList(() {});
        });
      },
    );
    final filters = OutlinedButton.icon(
      onPressed: _busy ? null : _openFilters,
      icon: const Icon(Icons.tune, size: 18),
      label: Text(labels.isEmpty ? 'Filtres' : 'Filtres (${labels.length})'),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 40),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: compact || _personal
              ? search
              : Row(
                  children: [
                    Expanded(child: search),
                    const SizedBox(width: 8),
                    filters,
                  ],
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Actualiser les demandes',
                  onPressed: _busy ? null : _refresh,
                  icon: const Icon(Icons.refresh),
                ),
                if (!_showsArchives && !_loading && _resultCount != null)
                  Text(
                    '$_resultCount demande${_resultCount == 1 ? '' : 's'}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                if (compact && !_personal) filters,
                if (!_showsArchives)
                  PopupMenuButton<RequestOrder>(
                    tooltip: 'Trier par',
                    initialValue: _effectiveOrder,
                    enabled: !_busy,
                    onSelected: (order) => _changeList(() => _order = order),
                    itemBuilder: (_) => [
                      for (final order in RequestOrder.values)
                        if (order != RequestOrder.appointment || _scheduledOnly)
                          PopupMenuItem(value: order, child: Text(order.label)),
                    ],
                    child: _menuFace(
                      icon: Icons.sort,
                      label: _effectiveOrder.label,
                      outlined: false,
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (labels.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final entry in labels.entries)
                    InputChip(
                      label: Text(
                        entry.value,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onDeleted: _busy
                          ? null
                          : () => _changeList(
                              () => _filters = _filters.without(entry.key),
                            ),
                    ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _changeList(
                            () => _filters = const RequestFilters(),
                          ),
                    child: const Text('Réinitialiser'),
                  ),
                ],
              ),
            ),
          ),
        if (_showsArchives && _api != null)
          Expanded(
            child: ArchiveList(
              key: ValueKey((_generation, _archiveRevision, _personal)),
              scrollKey: PageStorageKey((
                _account,
                _personal,
                _listRevision,
                'archives',
              )),
              api: _api!,
              query: _archiveQuery,
              personal: _personal,
              filters: _personal ? const {} : _filters.parameters(),
              beforeArchives: [
                if (_personal && _showsActive) _activeList(nested: true),
                if (_personal && _showsActive && (_more || _offset > 0))
                  _pagination(),
              ],
              requestTile: _requestTile,
            ),
          )
        else ...[
          Expanded(child: _activeList()),
          if (_more || _offset > 0) _pagination(),
        ],
      ],
    );
  }

  Future<void> _deleteRequest() async {
    final id = _selected;
    final request = _detail;
    if (_busy ||
        id == null ||
        request == null ||
        !const ['admin', 'regulateur'].contains(_me?['role'])) {
      return;
    }
    final generation = _generation;
    final api = _api!;
    setState(() => _busy = true);
    try {
      final deleted = await confirmRequestDeletion(
        context,
        reference: request['reference'].toString(),
        stillCurrent: () =>
            mounted && generation == _generation && _selected == id,
        prepare: () async {
          final result = await api.call(
            'requests/$id/delete-prepare',
            body: {},
          );
          return result['challenge'] as String;
        },
        commit: (challenge) async {
          await api.call(
            'requests/$id/delete-confirm',
            body: {'challenge': challenge, 'confirmed': true},
          );
        },
      );
      if (!mounted || generation != _generation) return;
      if (deleted) {
        setState(() {
          _archiveRevision++;
          _selected = null;
          _detail = null;
        });
        await _refresh();
      }
    } catch (error) {
      if (mounted && generation == _generation) {
        setState(() => _error = error.toString());
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  Widget _request() {
    final r = _detail;
    if (r == null) {
      return Center(
        child: _selected == null
            ? const Text(
                'Sélectionnez une demande pour consulter sa fiche et ses échanges.',
              )
            : const CircularProgressIndicator(),
      );
    }
    final creator = r['creator'] as String?;
    final creatorName = (r['creator_name'] as String?)?.trim();
    final d = r['data'] as Map<String, dynamic>;
    final a = r['assignment'];
    final status = a['status'] as String;
    final destinations = _requestDestinations(d);
    final own = a['assignee'] == _me?['id'];
    final manage = _me?['manage'] == true;
    final regulate = _me?['regulate'] == true;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                r['reference']?.toString() ?? r['id'].toString(),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: 'Fermer la demande',
              onPressed: _busy ? null : () => _select(null),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          _requestTitle(d),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _badge(status),
            Text(
              r['assignee_name'] == null
                  ? 'Sans affectation'
                  : 'Affecté à ${r['assignee_name']}',
            ),
          ],
        ),
        if (creator != null && creator.isNotEmpty)
          _RequestCreator(
            key: ValueKey((creator, creatorName)),
            userId: creator,
            knownName: creatorName,
          ),
        const SizedBox(height: 16),
        Text('Départ : ${d['origin']}'),
        if (destinations.length < 2)
          Text('Destination : ${destinations.firstOrNull ?? 'À préciser'}')
        else
          for (final (index, name) in destinations.indexed)
            Text('Destination ${index + 1} : $name'),
        if (d['request_type'] != 'specimen' && d['request_type'] != 'equipment')
          Text(
            'Sexe : ${d['sex']} • Mode : ${d['mode'] == 'a_determiner' ? 'À déterminer' : d['mode']}\nOxygène : ${d['oxygen'] == true ? 'Oui — ${d['oxygen_setting']}' : 'Non'}\nPerfusé : ${d['perfused'] == true ? 'Oui' : 'Non'}',
          )
        else if (d['sex']?.toString().isNotEmpty == true)
          Text('Sexe : ${d['sex']}'),
        for (final entry in {
          'birth_date': 'Naissance',
          'used_name': 'Nom d’usage',
          'ipp': 'IPP',
          'ins': 'INS',
          'protocol': 'Protocole',
          'practitioner': 'Praticien responsable',
        }.entries)
          if (d[entry.key] != null && d[entry.key].toString().isNotEmpty)
            Text('${entry.value} : ${d[entry.key]}'),
        if (d['timing'] == 'immediate') const Text('Transport immédiat'),
        if (d['timing'] == 'scheduled')
          Text(
            'Rendez-vous : ${d['appointment_date']} à ${d['appointment_time']} (à destination)',
          ),
        if (d['equipment'].toString().isNotEmpty)
          Text('Équipement : ${d['equipment']}'),
        if (d['notes'].toString().isNotEmpty)
          Text('Informations : ${d['notes']}'),
        if (a['reason'] != null)
          Text('Motif de clôture : ${_reasons[a['reason']] ?? a['reason']}'),
        const SizedBox(height: 16),
        if (manage)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (status == 'waiting')
                FilledButton(
                  onPressed: _busy ? null : () => _mutate({'type': 'assign'}),
                  child: const Text('S’affecter'),
                ),
              if (status == 'instruction' && own)
                FilledButton(
                  onPressed: _busy ? null : () => _mutate({'type': 'resume'}),
                  child: const Text('Reprendre le traitement'),
                ),
              if (status == 'in_progress')
                FilledButton.tonal(
                  onPressed: _busy ? null : _instruction,
                  child: const Text('Attendre une instruction'),
                ),
              if (a['assignee'] != null &&
                  status != 'archived' &&
                  (own || regulate))
                OutlinedButton(
                  onPressed: _busy ? null : () => _mutate({'type': 'unassign'}),
                  child: Text(own ? 'Se désaffecter' : 'Désaffecter'),
                ),
              if (status != 'archived' && (own || a['assignee'] == null))
                OutlinedButton(
                  onPressed: _busy ? null : _close,
                  child: const Text('Clôturer'),
                ),
              if (status == 'archived')
                FilledButton(
                  onPressed: _busy ? null : () => _mutate({'type': 'reopen'}),
                  child: const Text('Désarchiver'),
                ),
            ],
          ),
        if (const ['admin', 'regulateur'].contains(_me?['role']))
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _deleteRequest,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
                icon: const Icon(Icons.delete_forever_outlined),
                label: const Text('Supprimer définitivement'),
              ),
            ),
          ),
        const Divider(height: 40),
        Text(
          'Échanges et historique',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        ...((r['events'] as List).map((event) {
          final c = event['content'];
          final kind = event['kind'];
          final timestamp = DateTime.tryParse(
            event['created_at'].toString(),
          )?.toLocal();
          final text = kind == 'message'
              ? c['text']
              : kind == 'created'
              ? 'Demande enregistrée'
              : '${_actions[c['action']['type']] ?? c['action']['type']} — ${_states[c['after']['status']]}${c['action']['message'] == null ? '' : '\n${c['action']['message']}'}${c['action']['explanation'] == null || c['action']['explanation'] == '' ? '' : '\n${c['action']['explanation']}'}';
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${event['actor_name']} • ${timestamp ?? ''}',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(text.toString()),
                ],
              ),
            ),
          );
        })),
        if (status == 'archived')
          const Padding(
            padding: EdgeInsets.only(top: 16),
            child: Text(
              'Archive en lecture seule. Désarchivez pour reprendre le traitement.',
            ),
          )
        else ...[
          const SizedBox(height: 16),
          TextField(
            controller: _message,
            maxLines: 3,
            maxLength: 8000,
            enabled: !_busy,
            decoration: const InputDecoration(
              labelText: 'Écrire dans les échanges',
              border: OutlineInputBorder(),
            ),
            onChanged: (_) {
              if (_messageOperation != null) _messageOperation = null;
            },
          ),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: _busy ? null : _send,
              icon: const Icon(Icons.send_outlined),
              label: const Text('Envoyer'),
            ),
          ),
        ],
        if (_busy) const LinearProgressIndicator(),
      ],
    );
  }

  Widget _compactDetail(BuildContext context) {
    final detail = _request();
    if (MediaQuery.disableAnimationsOf(context)) return detail;
    return TweenAnimationBuilder<double>(
      key: ValueKey(_selected),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      child: detail,
      builder: (context, opacity, child) =>
          Opacity(opacity: opacity, child: child),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 900;
      final showDetail = !wide && _selected != null;
      return PopScope(
        canPop: !showDetail,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && showDetail) _select(null);
        },
        child: Scaffold(
          appBar: AppBar(
            title: Text(showDetail ? 'Détail de la demande' : 'Brancardage'),
            leading: BackButton(
              onPressed: () {
                if (!wide && _selected != null) {
                  _select(null);
                } else {
                  if (Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  } else {
                    widget.onReturnToMessaging();
                  }
                }
              },
            ),
            actions: [
              SupportMenu(
                token: _api?.token,
                area: 'transport',
                overflow: constraints.maxWidth < 420,
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: constraints.maxWidth < 420
                    ? IconButton.filled(
                        tooltip: 'Nouvelle demande',
                        onPressed: _busy || _me == null ? null : _create,
                        icon: const Icon(Icons.add),
                      )
                    : FilledButton.icon(
                        onPressed: _busy || _me == null ? null : _create,
                        icon: const Icon(Icons.add),
                        label: const Text('Nouvelle demande'),
                      ),
              ),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                if (_error != null)
                  MaterialBanner(
                    content: Text(_error!),
                    actions: [
                      TextButton(
                        onPressed: () => _refresh(),
                        child: const Text('Réessayer'),
                      ),
                    ],
                  ),
                if (wide || _selected == null)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _scopeControls(compact: !wide),
                  ),
                Expanded(
                  child: wide
                      ? Row(
                          children: [
                            SizedBox(width: 380, child: _list(compact: false)),
                            const VerticalDivider(width: 1),
                            Expanded(child: _request()),
                          ],
                        )
                      : _selected == null
                      ? _list(compact: true)
                      : _compactDetail(context),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _RequestCreator extends StatefulWidget {
  const _RequestCreator({super.key, required this.userId, this.knownName});

  final String userId;
  final String? knownName;

  @override
  State<_RequestCreator> createState() => _RequestCreatorState();
}

enum _CreatorProfileAction { addContact, sendMessage }

class _RequestCreatorState extends State<_RequestCreator>
    with GoToDraftChatMixin {
  late final Future<Profile?> _profile = _findProfile();

  Future<Profile?> _findProfile() async {
    try {
      return await Matrix.of(
        context,
      ).client.getProfileFromUserId(widget.userId);
    } catch (_) {
      return null;
    }
  }

  Future<void> _openProfile(String label, String fallbackName) async {
    final isSelf = Matrix.of(context).client.userID == widget.userId;
    final action = await showAdaptiveBottomSheet<_CreatorProfileAction>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => ProfileBottomSheet(
        userId: widget.userId,
        outerContext: context,
        compact: true,
        fallbackName: fallbackName,
        profileFuture: _profile,
        onAddContact: isSelf
            ? null
            : () =>
                  Navigator.pop(sheetContext, _CreatorProfileAction.addContact),
        onSendMessage: isSelf
            ? null
            : () => Navigator.pop(
                sheetContext,
                _CreatorProfileAction.sendMessage,
              ),
      ),
    );
    if (!mounted || action == null) return;

    if (action == _CreatorProfileAction.addContact) {
      final result = await showAddContactDialog(
        context,
        matrixId: widget.userId,
        displayName: label,
        stayOnPage: true,
      );
      if (!mounted || result == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result == AddContactResult.added
                ? 'Ajouté aux contacts'
                : 'Ce contact figure déjà dans vos contacts',
          ),
        ),
      );
    } else {
      onContactTap(
        context: context,
        path: 'rooms',
        contactPresentationSearch: ContactPresentationSearch(
          matrixId: widget.userId,
          displayName: label,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Profile?>(
    future: _profile,
    builder: (context, snapshot) {
      final knownName = widget.knownName?.trim();
      final fallbackName = knownName == null || knownName.isEmpty
          ? widget.userId
          : knownName;
      final name = snapshot.data?.displayName?.trim();
      final label = name == null || name.isEmpty ? fallbackName : name;
      return Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Text('Créée par'),
          TextButton(
            onPressed: () => _openProfile(label, fallbackName),
            child: Text(label),
          ),
        ],
      );
    },
  );
}
