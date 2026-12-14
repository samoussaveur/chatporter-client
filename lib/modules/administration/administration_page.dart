import 'package:twake_chat/modules/support/support_menu.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../brancardage/brancardage_api.dart';
import 'professional_management.dart';

const _roles = {
  'standard': 'Standard',
  'brancardier': 'Brancardier',
  'regulateur': 'Régulateur',
  'admin': 'Admin',
};

const _states = {
  'active': 'Actif',
  'disabled': 'Désactivé',
  'locked': 'Verrouillé',
  'unknown': 'État Matrix non vérifié',
};
const _actions = {
  'role': 'Modification du rôle',
  'professional_profile': 'Modification du profil professionnel',
  'create': 'Création',
  'rename': 'Modification du nom',
  'deactivate': 'Désactivation',
  'reactivate': 'Réactivation',
  'reset_password': 'Réinitialisation du mot de passe',
  'logout': 'Révocation des sessions',
};
const _outcomes = {
  'completed': 'Confirmée',
  'unconfirmed': 'À vérifier',
  'started': 'En attente',
};
const _requestStates = {
  'waiting': 'En attente d’affectation',
  'in_progress': 'En cours de traitement',
  'instruction': 'En attente d’instruction',
  'archived': 'Archivées',
};

class AdministrationEntry extends StatefulWidget {
  const AdministrationEntry({super.key, required this.token});

  final String? token;

  @override
  State<AdministrationEntry> createState() => _AdministrationEntryState();
}

class _AdministrationEntryState extends State<AdministrationEntry> {
  late final Future<bool> _allowed = _check();

  Future<bool> _check() async {
    final token = widget.token;
    if (token == null || token.isEmpty) return false;
    final api = BrancardageApi(token);
    try {
      await api.call('admin/access');
      return true;
    } catch (_) {
      return false;
    } finally {
      api.close();
    }
  }

  late final Future<bool> _professionalAllowed = _checkProfessional();

  Future<bool> _checkProfessional() async {
    final token = widget.token;
    if (token == null || token.isEmpty) return false;
    final api = BrancardageApi(token);
    try {
      return (await api.call('professional-catalog'))['can_manage'] == true;
    } catch (_) {
      return false;
    } finally {
      api.close();
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      FutureBuilder<bool>(
        future: _allowed,
        builder: (context, snapshot) => snapshot.data == true
            ? ListTile(
                leading: const Icon(Icons.admin_panel_settings_outlined),
                title: const Text('Administration'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () =>
                    Navigator.of(context, rootNavigator: true).push<void>(
                      MaterialPageRoute(
                        builder: (_) =>
                            AdministrationPage(token: widget.token!),
                      ),
                    ),
              )
            : const SizedBox.shrink(),
      ),
      FutureBuilder<bool>(
        future: _professionalAllowed,
        builder: (context, snapshot) => snapshot.data == true
            ? ListTile(
                leading: const Icon(Icons.badge_outlined),
                title: const Text('Profils professionnels et postes'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () =>
                    Navigator.of(context, rootNavigator: true).push<void>(
                      MaterialPageRoute(
                        builder: (_) =>
                            ProfessionalManagementPage(token: widget.token!),
                      ),
                    ),
              )
            : const SizedBox.shrink(),
      ),
    ],
  );
}

class AdministrationPage extends StatefulWidget {
  const AdministrationPage({super.key, required this.token});

  final String token;

  @override
  State<AdministrationPage> createState() => _AdministrationPageState();
}

class _AdministrationPageState extends State<AdministrationPage> {
  late final _api = BrancardageApi(widget.token);
  late Future<Map<String, dynamic>> _result = _load();
  final _search = TextEditingController();
  int _section = 0;
  int _offset = 0;
  final _previousOffsets = <int>[];
  String _query = '';
  String? _selectedId, _roleFilter, _stateFilter;
  final _auditSearch = TextEditingController();
  String _auditTarget = '';
  String? _auditAction, _auditOutcome, _auditEvent;
  DateTimeRange? _auditDates;
  int _auditOffset = 0;
  bool _saving = false;

  Future<Map<String, dynamic>> _load() {
    if (_section == 0) {
      final query = Uri(
        queryParameters: {
          'q': _query,
          'offset': '$_offset',
          if (_roleFilter != null) 'role': _roleFilter!,
          if (_stateFilter != null) 'state': _stateFilter!,
        },
      ).query;
      return _api.call('admin/users?$query');
    }
    if (_section == 1) {
      final dates = _auditDates;
      final query = Uri(
        queryParameters: {
          if (_auditEvent != null)
            'event': _auditEvent!
          else ...{
            'offset': '$_auditOffset',
            if (dates != null) 'from': _iso(dates.start),
            if (dates != null) 'to': _iso(dates.end),
            if (_auditAction != null) 'action': _auditAction!,
            if (_auditOutcome != null) 'outcome': _auditOutcome!,
            if (_auditTarget.isNotEmpty) 'target': _auditTarget,
          },
        },
      ).query;
      return _api.call('admin/audit?$query');
    }
    return _api.call('admin/overview');
  }

  void _refresh() => setState(() => _result = _load());

  @override
  void dispose() {
    _api.close();
    _search.dispose();
    _auditSearch.dispose();
    super.dispose();
  }

  Future<void> _edit(Map<String, dynamic> user) async {
    if (_saving) return;
    final current = user['role'] as String;
    var selected = current;
    final role = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Modifier le rôle'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(user['name'] as String),
              Text(user['id'] as String),
              Text('Rôle actuel · ${_roles[current]}'),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: current,
                decoration: const InputDecoration(labelText: 'Nouveau rôle'),
                items: [
                  for (final entry in _roles.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                ],
                onChanged: (value) => update(() => selected = value ?? current),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: selected == current
                  ? null
                  : () => Navigator.pop(context, selected),
              child: const Text('Appliquer le rôle'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || role == null || _saving) return;
    setState(() => _saving = true);
    try {
      final result = await _api.call(
        'admin/roles',
        body: {'id': user['id'], 'role': role, 'expected_role': current},
      );
      if (mounted) {
        _showResult('Rôle mis à jour', result['event'] as String?);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is BrancardageFailure
                  ? error.message
                  : 'Impossible de confirmer la modification.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        _saving = false;
        _refresh();
      }
    }
  }

  Future<void> _account(String action, [Map<String, dynamic>? user]) async {
    if (_saving) return;
    final labels = {
      'create': 'Créer un compte',
      'rename': 'Modifier le nom',
      'deactivate': 'Désactiver le compte',
      'reactivate': 'Réactiver le compte',
      'reset_password': 'Réinitialiser le mot de passe',
      'logout': 'Révoquer les sessions',
    };
    final title = labels[action]!;
    final form = GlobalKey<FormState>();
    final id = TextEditingController(text: user?['id'] as String?);
    final name = TextEditingController(text: user?['name'] as String?);
    final password = TextEditingController();
    var job = '';
    var service = '';
    final catalog = action == 'create'
        ? _api.call('professional-catalog')
        : null;
    final needsName = action == 'create' || action == 'rename';
    final needsPassword = const [
      'create',
      'reactivate',
      'reset_password',
    ].contains(action);
    final route = DialogRoute<Map<String, dynamic>>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (user == null)
                  TextFormField(
                    controller: id,
                    decoration: const InputDecoration(
                      labelText: 'Identifiant Matrix complet',
                    ),
                    validator: (value) =>
                        value == null ||
                            !value.startsWith('@') ||
                            !value.contains(':')
                        ? 'Utilisez @identifiant:domaine'
                        : null,
                  )
                else
                  Text(user['id'] as String),
                if (needsName)
                  TextFormField(
                    controller: name,
                    maxLength: 100,
                    decoration: const InputDecoration(labelText: 'Nom affiché'),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Indiquez un nom'
                        : null,
                  ),
                if (action == 'create')
                  ..._professionalFields(
                    job,
                    service,
                    (value) => job = value,
                    (value) => service = value,
                    catalog!,
                  ),
                if (needsPassword)
                  TextFormField(
                    controller: password,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      labelText: 'Mot de passe provisoire',
                    ),
                    validator: (value) =>
                        value == null ||
                            value.runes.length < 12 ||
                            value.runes.length > 256
                        ? '12 à 256 caractères'
                        : null,
                  ),
                if (action == 'deactivate')
                  const Text(
                    'Le compte ne pourra plus se connecter. Les demandes existantes restent dans leur historique.',
                  ),
                if (action == 'logout' || action == 'reset_password')
                  const Text(
                    'L’utilisateur devra se reconnecter sur ses appareils.',
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () {
              if (!form.currentState!.validate()) return;
              Navigator.pop(context, <String, dynamic>{
                'action': action,
                'id': id.text.trim(),
                if (action == 'create') ...{
                  'job_title': job,
                  'service_name': service,
                },
                if (needsName) 'name': name.text.trim(),
                if (needsPassword) 'password': password.text,
              });
            },
            child: Text(title),
          ),
        ],
      ),
    );
    final payload = await Navigator.of(
      context,
      rootNavigator: true,
    ).push(route);
    await route.completed;
    id.dispose();
    name.dispose();
    password.dispose();
    if (!mounted || payload == null) return;
    setState(() => _saving = true);
    try {
      final result = await _api.call('admin/accounts', body: payload);
      if (mounted) {
        _showResult('Action confirmée par Synapse', result['event'] as String?);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is BrancardageFailure
                  ? error.message
                  : 'Action de compte non confirmée.',
            ),
          ),
        );
      }
    } finally {
      payload.remove('password');
      if (mounted) {
        _saving = false;
        _refresh();
      }
    }
  }

  List<Widget> _professionalFields(
    String job,
    String service,
    ValueChanged<String> onJob,
    ValueChanged<String> onService,
    Future<Map<String, dynamic>> catalog,
  ) => [
    ProfessionalFields(
      catalog: catalog,
      job: job,
      service: service,
      onJob: onJob,
      onService: onService,
    ),
  ];

  Future<void> _editProfessionalProfile(Map<String, dynamic> user) async {
    if (_saving) return;
    final profile =
        user['professional_profile'] as Map<String, dynamic>? ?? const {};
    var job = profile['job_title'] as String? ?? '';
    var service = profile['service_name'] as String? ?? '';
    final catalog = _api.call('professional-catalog');
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Modifier le profil professionnel'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: _professionalFields(
              job,
              service,
              (value) => job = value,
              (value) => service = value,
              catalog,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    if (!mounted || accepted != true || _saving) return;
    setState(() => _saving = true);
    try {
      final result = await _api.call(
        'admin/users/${Uri.encodeComponent(user['id'] as String)}/professional-profile',
        body: {'job_title': job, 'service_name': service},
      );
      if (mounted) {
        _showResult(
          'Profil professionnel mis à jour',
          result['event'] as String?,
        );
      }
    } catch (error) {
      if (mounted) {
        _showResult(
          error is BrancardageFailure
              ? error.message
              : 'Mise à jour impossible.',
          null,
        );
      }
    } finally {
      if (mounted) {
        _saving = false;
        _refresh();
      }
    }
  }

  void _showResult(String message, String? event) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        action: event == null
            ? null
            : SnackBarAction(
                label: 'Voir dans le journal',
                onPressed: () => _showAuditEvent(event),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop:
        _section != 0 ||
        _selectedId == null ||
        MediaQuery.sizeOf(context).width >= 760,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && _selectedId != null) setState(() => _selectedId = null);
    },
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Administration'),
        actions: [
          SupportMenu(
            token: widget.token,
            area: 'admin',
            overflow: MediaQuery.sizeOf(context).width < 520,
          ),
          IconButton(
            tooltip: 'Actualiser',
            onPressed: _saving ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1440),
            child: LayoutBuilder(
              builder: (context, size) {
                final compact = size.maxWidth < 760;
                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: SegmentedButton<int>(
                          segments: [
                            ButtonSegment(
                              value: 0,
                              label: Text(compact ? 'Comptes' : 'Utilisateurs'),
                            ),
                            const ButtonSegment(
                              value: 1,
                              label: Text('Journal'),
                            ),
                            ButtonSegment(
                              value: 2,
                              label: Text(
                                compact ? 'État' : 'État des services',
                              ),
                            ),
                          ],
                          selected: {_section},
                          onSelectionChanged: _saving
                              ? null
                              : (selection) => _openSection(selection.single),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        child: FutureBuilder<Map<String, dynamic>>(
                          key: ValueKey(_section),
                          future: _result,
                          builder: (context, snapshot) {
                            final busy =
                                snapshot.connectionState !=
                                ConnectionState.done;
                            final data = snapshot.data;
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (_section == 0 &&
                                    !(compact &&
                                        _rows(data ?? const {}, 'users').any(
                                          (user) => user['id'] == _selectedId,
                                        )))
                                  _accountToolbar(data, compact),
                                if (_section == 1) _journalToolbar(compact),
                                if (_saving || busy)
                                  const LinearProgressIndicator(),
                                Expanded(
                                  child: snapshot.hasError
                                      ? _loadError(snapshot.error)
                                      : data == null
                                      ? const Center(child: Text('Chargement…'))
                                      : IgnorePointer(
                                          ignoring: busy,
                                          child: switch (_section) {
                                            0 => _accounts(data, compact),
                                            1 => _journal(data),
                                            _ => _overview(data),
                                          },
                                        ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    ),
  );

  Widget _loadError(Object? error) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          error is BrancardageFailure
              ? error.message
              : 'Administration indisponible.',
        ),
        TextButton(onPressed: _refresh, child: const Text('Réessayer')),
      ],
    ),
  );

  void _openSection(int section) {
    if (_section == section) return;
    _section = section;
    _refresh();
  }

  void _resetAccounts() {
    _previousOffsets.clear();
    _offset = 0;
    _selectedId = null;
    _refresh();
  }

  Widget _accountToolbar(Map<String, dynamic>? data, bool compact) {
    final search = TextField(
      controller: _search,
      textInputAction: TextInputAction.search,
      maxLength: 100,
      decoration: InputDecoration(
        labelText: 'Nom ou identifiant Matrix',
        border: const OutlineInputBorder(),
        isDense: true,
        counterText: '',
        suffixIcon: IconButton(
          tooltip: 'Rechercher',
          icon: const Icon(Icons.search),
          onPressed: () => _find(_search.text),
        ),
      ),
      onSubmitted: _find,
    );
    final create = data?['identity_ready'] == true
        ? FilledButton.icon(
            onPressed: _saving ? null : () => _account('create'),
            icon: const Icon(Icons.person_add_outlined),
            label: const Text('Créer un compte'),
          )
        : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (data != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                data['identity_ready'] == true
                    ? 'Comptes de l’établissement'
                    : 'Comptes connus de ChatPorter · Gestion Matrix non configurée',
              ),
            ),
          if (compact) ...[
            search,
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _saving ? null : _accountFilters,
                  icon: const Icon(Icons.tune),
                  label: const Text('Filtres'),
                ),
                if (create != null) create,
              ],
            ),
          ] else
            Row(
              children: [
                Expanded(child: search),
                const SizedBox(width: 8),
                _dropdown('Rôle', _roleFilter, _roles, (v) {
                  _roleFilter = v;
                  _resetAccounts();
                }),
                const SizedBox(width: 8),
                _dropdown('État', _stateFilter, _states, (v) {
                  _stateFilter = v;
                  _resetAccounts();
                }),
                if (create != null) ...[const Spacer(), create],
              ],
            ),
          if (compact && (_roleFilter != null || _stateFilter != null))
            Wrap(
              spacing: 8,
              children: [
                if (_roleFilter != null)
                  InputChip(
                    label: Text(_roles[_roleFilter]!),
                    onDeleted: () {
                      _roleFilter = null;
                      _resetAccounts();
                    },
                  ),
                if (_stateFilter != null)
                  InputChip(
                    label: Text(_states[_stateFilter]!),
                    onDeleted: () {
                      _stateFilter = null;
                      _resetAccounts();
                    },
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _dropdown(
    String label,
    String? value,
    Map<String, String> options,
    ValueChanged<String?> changed,
  ) => SizedBox(
    width: 178,
    child: DropdownButtonFormField<String>(
      key: ValueKey((label, value)),
      initialValue: value ?? '',
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        border: const OutlineInputBorder(),
      ),
      items: [
        const DropdownMenuItem(value: '', child: Text('Tous')),
        for (final option in options.entries)
          DropdownMenuItem(
            value: option.key,
            child: Text(option.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: _saving ? null : (v) => changed(v == '' ? null : v),
    ),
  );

  Future<void> _accountFilters() async {
    var role = _roleFilter;
    var state = _stateFilter;
    final applied = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (context, refresh) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Filtres des comptes',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                _dropdown('Rôle', role, _roles, (v) => refresh(() => role = v)),
                const SizedBox(height: 12),
                _dropdown(
                  'État',
                  state,
                  _states,
                  (v) => refresh(() => state = v),
                ),
                const SizedBox(height: 12),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => refresh(() => role = state = null),
                      child: const Text('Réinitialiser'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(sheet, true),
                      child: const Text('Appliquer'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || applied != true) return;
    _roleFilter = role;
    _stateFilter = state;
    _resetAccounts();
  }

  void _find(String query) {
    _query = query.trim();
    _resetAccounts();
  }

  Widget _accounts(Map<String, dynamic> data, bool compact) {
    final users = _rows(data, 'users');
    final selected = users.where((u) => u['id'] == _selectedId).firstOrNull;
    final list = Column(
      children: [
        if (!compact && users.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: _accountColumns(
              const Text('Compte'),
              const Text('Rôle'),
              const Text('État'),
              const Text('Actions'),
            ),
          ),
        Expanded(
          child: ListView.separated(
            key: const PageStorageKey('administration-accounts'),
            itemCount: users.isEmpty ? 1 : users.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              if (users.isEmpty) {
                return const ListTile(
                  title: Text('Aucun compte pour ces critères.'),
                );
              }
              return _accountRow(data, users[index], compact);
            },
          ),
        ),
        _pagination(
          canGoBack: _previousOffsets.isNotEmpty,
          hasMore: data['has_more'] == true,
          page: _previousOffsets.length + 1,
          previous: () {
            _offset = _previousOffsets.removeLast();
            _selectedId = null;
            _refresh();
          },
          next: () {
            _previousOffsets.add(_offset);
            _offset = data['next_offset'] as int? ?? _offset + 50;
            _selectedId = null;
            _refresh();
          },
        ),
      ],
    );
    if (selected == null) return list;
    final detail = _accountDetail(data, selected);
    if (compact) {
      return Stack(
        children: [
          Offstage(offstage: true, child: list),
          Positioned.fill(child: detail),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: list),
        const VerticalDivider(width: 24),
        SizedBox(width: 336, child: detail),
      ],
    );
  }

  Widget _accountColumns(
    Widget identity,
    Widget role,
    Widget state,
    Widget action,
  ) => Row(
    children: [
      Expanded(flex: 4, child: identity),
      const SizedBox(width: 8),
      Expanded(flex: 2, child: role),
      const SizedBox(width: 8),
      Expanded(flex: 2, child: state),
      const SizedBox(width: 8),
      SizedBox(width: 64, child: action),
    ],
  );

  String _name(Map<String, dynamic> user) =>
      user['name'] as String? ?? user['id'] as String;

  Widget _accountRow(
    Map<String, dynamic> data,
    Map<String, dynamic> user,
    bool compact,
  ) {
    final id = user['id'] as String;
    final name = _name(user);
    final role = _roles[user['role']] ?? 'Non renseigné';
    final state = _states[user['state']] ?? _states['unknown']!;
    final selected = _selectedId == id;
    void open() => setState(() => _selectedId = id);
    if (compact) {
      return ListTile(
        dense: true,
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text('$role · $state'),
        trailing: const Icon(Icons.chevron_right),
        onTap: open,
      );
    }
    return Material(
      color: selected
          ? Theme.of(context).colorScheme.secondaryContainer
          : Colors.transparent,
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: _accountColumns(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                if (name != id)
                  Text(
                    id,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
            Text(role),
            Text(state),
            IconButton(
              tooltip: 'Ouvrir la fiche de $name',
              onPressed: open,
              icon: const Icon(Icons.chevron_right),
            ),
          ),
        ),
      ),
    );
  }

  Widget _accountDetail(Map<String, dynamic> data, Map<String, dynamic> user) {
    final profile = user['professional_profile'] as Map<String, dynamic>?;
    final professionalLine = [
      profile?['job_title'],
      profile?['service_name'],
    ].whereType<String>().where((text) => text.isNotEmpty).join(' · ');
    final id = user['id'] as String;
    final own = id == data['actor'];
    final technical = user['technical'] == true;
    final admin = user['role'] == 'admin';
    final disabled = user['state'] == 'disabled';
    final locked = user['state'] == 'locked';
    final ready = data['identity_ready'] == true;
    final active = user['active_requests'] as int? ?? 0;
    final protection = own
        ? 'Votre compte'
        : technical
        ? 'Compte technique protégé'
        : null;
    final roleBlock =
        protection ??
        (user['managed_role'] == false
            ? 'Rôle géré après la première connexion à ChatPorter.'
            : null);
    final matrixBlock =
        protection ?? (ready ? null : 'Gestion Matrix non configurée.');
    final accessBlock =
        matrixBlock ?? (admin ? 'Rôle Admin à retirer au préalable.' : null);
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _name(user),
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            IconButton(
              tooltip: 'Fermer la fiche',
              onPressed: () => setState(() => _selectedId = null),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        if (professionalLine.isNotEmpty) Text(professionalLine),
        SelectableText(id),
        const SizedBox(height: 8),
        Text('Rôle · ${_roles[user['role']] ?? 'Non renseigné'}'),
        Text('État · ${_states[user['state']] ?? _states['unknown']}'),
        if (protection != null) Text(protection),
        const Divider(height: 24),
        _actionTile(
          'Modifier le rôle',
          Icons.badge_outlined,
          roleBlock,
          () => _edit(user),
        ),
        _actionTile(
          'Modifier le profil professionnel',
          Icons.work_outline,
          technical
              ? protection
              : user['managed_role'] == false
              ? 'Compte ChatPorter non encore initialisé.'
              : null,
          () => _editProfessionalProfile(user),
        ),
        _actionTile(
          'Modifier le nom',
          Icons.edit_outlined,
          matrixBlock,
          () => _account('rename', user),
        ),
        if (locked)
          const Text('Ce compte est verrouillé dans Matrix.')
        else if (disabled)
          _actionTile(
            'Réactiver le compte',
            Icons.person_add_outlined,
            matrixBlock,
            () => _account('reactivate', user),
          )
        else ...[
          _actionTile(
            'Révoquer les sessions',
            Icons.logout,
            accessBlock,
            () => _account('logout', user),
          ),
          _actionTile(
            'Réinitialiser le mot de passe',
            Icons.key_outlined,
            accessBlock,
            () => _account('reset_password', user),
          ),
          _actionTile(
            'Désactiver le compte',
            Icons.person_off_outlined,
            accessBlock ??
                (active > 0 ? 'Demandes actives à réaffecter.' : null),
            () => _account('deactivate', user),
          ),
        ],
        if (active > 0)
          TextButton.icon(
            onPressed: () => _showMissions(id, _name(user)),
            icon: const Icon(Icons.local_shipping_outlined),
            label: Text('Voir les demandes affectées ($active)'),
          ),
      ],
    );
  }

  Widget _actionTile(
    String title,
    IconData icon,
    String? reason,
    VoidCallback run,
  ) => ListTile(
    dense: true,
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    subtitle: reason == null ? null : Text(reason),
    leading: Icon(icon),
    trailing: reason == null ? const Icon(Icons.chevron_right) : null,
    onTap: reason == null && !_saving ? run : null,
  );

  Future<void> _showMissions(String id, String name) async {
    final requests = _api.call(
      'admin/users/${Uri.encodeComponent(id)}/missions',
    );
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Demandes affectées à $name'),
        content: SizedBox(
          width: 400,
          child: FutureBuilder<Map<String, dynamic>>(
            future: requests,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Text('Impossible de charger les demandes.');
              }
              if (!snapshot.hasData) return const LinearProgressIndicator();
              final rows = _rows(snapshot.data!, 'requests');
              if (rows.isEmpty) {
                return const Text('Aucune demande active affectée.');
              }
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final row in rows)
                      ListTile(
                        title: SelectableText(row['reference'] as String),
                        subtitle: Text(
                          _requestStates[row['status']] ?? 'État inconnu',
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
  }

  Widget _pagination({
    required bool canGoBack,
    required bool hasMore,
    required int page,
    required VoidCallback previous,
    required VoidCallback next,
  }) => Wrap(
    alignment: WrapAlignment.end,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      TextButton(
        onPressed: canGoBack ? previous : null,
        child: const Text('Précédent'),
      ),
      Text('Page $page'),
      TextButton(
        onPressed: hasMore ? next : null,
        child: const Text('Suivant'),
      ),
    ],
  );

  void _auditChange(VoidCallback update) {
    update();
    _auditEvent = null;
    _auditOffset = 0;
    _refresh();
  }

  void _showAuditEvent(String event) {
    _auditEvent = event;
    _auditOffset = 0;
    _section = 1;
    _refresh();
  }

  Future<void> _auditPeriod() async {
    final today = DateTime.now();
    final period = await showDateRangePicker(
      context: context,
      firstDate: DateTime(today.year - 10),
      lastDate: DateTime(today.year, today.month, today.day),
      initialDateRange: _auditDates,
    );
    if (mounted && period != null) _auditChange(() => _auditDates = period);
  }

  Widget _journalToolbar(bool compact) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_auditEvent != null)
          Align(
            alignment: Alignment.centerLeft,
            child: InputChip(
              label: const Text('Opération sélectionnée'),
              onDeleted: () => _auditChange(() {}),
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: _auditPeriod,
                icon: const Icon(Icons.date_range_outlined),
                label: Text(
                  _auditDates == null
                      ? 'Période'
                      : '${_date(_auditDates!.start)} – ${_date(_auditDates!.end)}',
                ),
              ),
              _dropdown(
                'Action',
                _auditAction,
                _actions,
                (v) => _auditChange(() => _auditAction = v),
              ),
              _dropdown(
                'Résultat',
                _auditOutcome,
                _outcomes,
                (v) => _auditChange(() => _auditOutcome = v),
              ),
              SizedBox(
                width: compact ? double.infinity : 230,
                child: TextField(
                  controller: _auditSearch,
                  decoration: InputDecoration(
                    labelText: 'Compte concerné',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: IconButton(
                      tooltip: 'Rechercher dans le journal',
                      icon: const Icon(Icons.search),
                      onPressed: () => _auditChange(
                        () => _auditTarget = _auditSearch.text.trim(),
                      ),
                    ),
                  ),
                  onSubmitted: (value) =>
                      _auditChange(() => _auditTarget = value.trim()),
                ),
              ),
              if (_auditDates != null ||
                  _auditAction != null ||
                  _auditOutcome != null ||
                  _auditTarget.isNotEmpty)
                TextButton(
                  onPressed: () => _auditChange(() {
                    _auditDates = null;
                    _auditAction = _auditOutcome = null;
                    _auditTarget = '';
                    _auditSearch.clear();
                  }),
                  child: const Text('Réinitialiser'),
                ),
            ],
          ),
      ],
    ),
  );

  Widget _journal(Map<String, dynamic> data) {
    final entries = _rows(data, 'entries');
    return Column(
      children: [
        Expanded(
          child: ListView.separated(
            key: const PageStorageKey('administration-journal'),
            itemCount: entries.isEmpty ? 1 : entries.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              if (entries.isEmpty) {
                return const ListTile(
                  title: Text('Aucun événement pour ces critères.'),
                );
              }
              final entry = entries[index];
              final action = _actions[entry['action']] ?? 'Action de compte';
              final outcome = _outcomes[entry['outcome']] ?? 'À vérifier';
              return ExpansionTile(
                key: ValueKey(entry['event']),
                initiallyExpanded: _auditEvent == entry['event'],
                title: Text(action),
                subtitle: Text(
                  "${entry['target']} · ${_datetime(entry['created_at'])} · $outcome",
                ),
                children: [
                  ListTile(
                    title: const Text('Auteur'),
                    subtitle: SelectableText(entry['actor'] as String),
                  ),
                  if (entry['action'] == 'role')
                    ListTile(
                      title: const Text('Rôle'),
                      subtitle: Text(
                        "${_roles[entry['previous_role']]} → ${_roles[entry['new_role']]}",
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        if (_auditEvent == null)
          _pagination(
            canGoBack: _auditOffset > 0,
            hasMore: data['has_more'] == true,
            page: _auditOffset ~/ 50 + 1,
            previous: () {
              _auditOffset -= 50;
              _refresh();
            },
            next: () {
              _auditOffset += 50;
              _refresh();
            },
          ),
      ],
    );
  }

  Widget _overview(Map<String, dynamic> data) {
    final requests = data['requests'] as Map<String, dynamic>? ?? const {};
    final checked = _datetime(data['checked_at']);
    final databaseReady = data['database_ready'] == true;
    String health(String key) => switch (data[key]) {
      true => 'Disponible',
      false => 'Indisponible',
      _ => 'Non vérifié',
    };
    return ListView(
      children: [
        Text('Dernier contrôle · $checked'),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, size) {
            final columns = size.maxWidth >= 820
                ? 4
                : size.maxWidth >= 520
                ? 2
                : 1;
            final width = (size.maxWidth - 8 * (columns - 1)) / columns;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (label, state, detail) in [
                  (
                    'Service ChatPorter',
                    'Disponible',
                    "Version ${data['version'] ?? 'inconnue'}",
                  ),
                  (
                    'Matrix',
                    health('matrix_ready'),
                    data['identity_ready'] == true
                        ? 'Gestion des comptes configurée'
                        : 'Gestion des comptes non configurée',
                  ),
                  (
                    'Base métier',
                    health('database_ready'),
                    'Lecture des compteurs',
                  ),
                  (
                    'SIH',
                    data['sih_connected'] == false
                        ? 'Non configuré'
                        : 'Non vérifié',
                    'Raccordement hospitalier',
                  ),
                ])
                  SizedBox(
                    width: width,
                    child: Card(
                      margin: EdgeInsets.zero,
                      child: ListTile(
                        title: Text(label),
                        subtitle: Text('$state\n$detail'),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 24),
        Text(
          'Demandes de brancardage',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        for (final entry in _requestStates.entries)
          ListTile(
            dense: true,
            title: Text(entry.value),
            trailing: Text(
              databaseReady ? '${requests[entry.key] ?? 0}' : 'Non vérifié',
            ),
          ),
      ],
    );
  }

  List<Map<String, dynamic>> _rows(Map<String, dynamic> data, String key) =>
      (data[key] as List? ?? const []).cast<Map<String, dynamic>>();

  String _date(DateTime date) => DateFormat('dd/MM/yyyy').format(date);
  String _iso(DateTime date) => DateFormat('yyyy-MM-dd').format(date);
  String _datetime(Object? raw) {
    final date = raw is String ? DateTime.tryParse(raw)?.toLocal() : null;
    return date == null
        ? 'Non vérifié'
        : DateFormat('dd/MM/yyyy · HH:mm').format(date);
  }
}
