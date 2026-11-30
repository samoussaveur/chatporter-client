import 'package:flutter/material.dart';

import '../brancardage/brancardage_api.dart';

const _roles = {
  'standard': 'Standard',
  'brancardier': 'Brancardier',
  'regulateur': 'Régulateur',
  'admin': 'Admin',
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
      await api.call('admin/users');
      return true;
    } catch (_) {
      return false;
    } finally {
      api.close();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _allowed,
    builder: (context, snapshot) => snapshot.data == true
        ? ListTile(
            leading: const Icon(Icons.admin_panel_settings_outlined),
            title: const Text('Administration'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context, rootNavigator: true).push<void>(
              MaterialPageRoute(
                builder: (_) => AdministrationPage(token: widget.token!),
              ),
            ),
          )
        : const SizedBox.shrink(),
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
  bool _saving = false;

  Future<Map<String, dynamic>> _load() => _api.call(
    _section == 0
        ? 'admin/users?q=${Uri.encodeQueryComponent(_query)}&offset=$_offset'
        : _section == 1
        ? 'admin/audit'
        : 'admin/overview',
  );

  void _refresh() => setState(() => _result = _load());

  @override
  void dispose() {
    _api.close();
    _search.dispose();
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
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: current,
                decoration: const InputDecoration(labelText: 'Rôle'),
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
      await _api.call(
        'admin/roles',
        body: {'id': user['id'], 'role': role, 'expected_role': current},
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Rôle mis à jour')));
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
    final needsName = action == 'create' || action == 'rename';
    final needsPassword = const [
      'create',
      'reactivate',
      'reset_password',
    ].contains(action);
    final payload = await showDialog<Map<String, dynamic>>(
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
                if (needsName) 'name': name.text.trim(),
                if (needsPassword) 'password': password.text,
              });
            },
            child: Text(title),
          ),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      id.dispose();
      name.dispose();
      password.dispose();
    });
    if (!mounted || payload == null) return;
    setState(() => _saving = true);
    try {
      await _api.call('admin/accounts', body: payload);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Action confirmée par Synapse')),
        );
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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Administration'),
      actions: [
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
          constraints: const BoxConstraints(maxWidth: 1200),
          child: FutureBuilder<Map<String, dynamic>>(
            future: _result,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError || !snapshot.hasData) {
                final error = snapshot.error;
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      error is BrancardageFailure
                          ? error.message
                          : 'Administration indisponible.',
                    ),
                  ),
                );
              }
              final data = snapshot.data!;
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(value: 0, label: Text('Utilisateurs')),
                        ButtonSegment(value: 1, label: Text('Journal')),
                        ButtonSegment(value: 2, label: Text('État')),
                      ],
                      selected: {_section},
                      onSelectionChanged: _saving
                          ? null
                          : (values) {
                              _section = values.single;
                              _refresh();
                            },
                    ),
                  ),
                  if (_section == 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: TextField(
                        controller: _search,
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          labelText: 'Nom ou identifiant Matrix',
                          suffixIcon: IconButton(
                            tooltip: 'Rechercher',
                            icon: const Icon(Icons.search),
                            onPressed: () => _find(_search.text),
                          ),
                        ),
                        onSubmitted: _find,
                      ),
                    ),
                  if (_section == 0 && data['identity_ready'] == true)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: FilledButton.icon(
                        onPressed: _saving ? null : () => _account('create'),
                        icon: const Icon(Icons.person_add_outlined),
                        label: const Text('Créer un compte'),
                      ),
                    ),
                  if (_saving) const LinearProgressIndicator(),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: _section == 0
                          ? _users(data)
                          : _section == 1
                          ? _events(data)
                          : _overview(data),
                    ),
                  ),
                  if (_section == 0)
                    OverflowBar(
                      children: [
                        TextButton(
                          onPressed: _offset == 0
                              ? null
                              : () {
                                  _offset = _previousOffsets.removeLast();
                                  _refresh();
                                },
                          child: const Text('Précédent'),
                        ),
                        TextButton(
                          onPressed: data['has_more'] != true
                              ? null
                              : () {
                                  _previousOffsets.add(_offset);
                                  _offset =
                                      data['next_offset'] as int? ??
                                      _offset + 50;
                                  _refresh();
                                },
                          child: const Text('Suivant'),
                        ),
                      ],
                    ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );

  void _find(String query) {
    _previousOffsets.clear();
    _query = query.trim();
    _offset = 0;
    _refresh();
  }

  List<Widget> _users(Map<String, dynamic> data) {
    final users = (data['users'] as List).cast<Map<String, dynamic>>();
    return [
      if (data['identity_ready'] != true)
        const ListTile(
          title: Text('Comptes connus de ChatPorter'),
          subtitle: Text('Gestion Synapse non configurée.'),
        ),
      if (users.isEmpty) const ListTile(title: Text('Aucun compte trouvé')),
      for (final user in users)
        Card(
          child: ListTile(
            leading: const Icon(Icons.person_outline),
            title: Text(user['name'] as String),
            subtitle: Text(
              "${user['id']}\n${_roles[user['role']]}${user['deactivated'] == true ? ' · Désactivé' : ''}",
            ),
            isThreeLine: true,
            trailing: user['id'] == data['actor']
                ? const Text('Votre compte')
                : user['technical'] == true
                ? const Text('Compte technique')
                : PopupMenuButton<String>(
                    tooltip: 'Actions du compte',
                    enabled: !_saving,
                    onSelected: (action) =>
                        action == 'role' ? _edit(user) : _account(action, user),
                    itemBuilder: (_) => [
                      if (user['managed_role'] != false)
                        const PopupMenuItem(
                          value: 'role',
                          child: Text('Modifier le rôle'),
                        ),
                      if (data['identity_ready'] == true) ...[
                        const PopupMenuItem(
                          value: 'rename',
                          child: Text('Modifier le nom'),
                        ),
                        if (user['deactivated'] == true)
                          const PopupMenuItem(
                            value: 'reactivate',
                            child: Text('Réactiver'),
                          )
                        else ...[
                          const PopupMenuItem(
                            value: 'deactivate',
                            child: Text('Désactiver'),
                          ),
                          const PopupMenuItem(
                            value: 'logout',
                            child: Text('Révoquer les sessions'),
                          ),
                          const PopupMenuItem(
                            value: 'reset_password',
                            child: Text('Réinitialiser le mot de passe'),
                          ),
                        ],
                      ],
                    ],
                  ),
          ),
        ),
    ];
  }

  List<Widget> _overview(Map<String, dynamic> data) {
    final requests = data['requests'] as Map<String, dynamic>;
    const states = {
      'waiting': 'En attente d’affectation',
      'processing': 'En cours de traitement',
      'instruction': 'En attente d’instruction',
      'archived': 'Archivées',
    };
    return [
      ListTile(
        title: const Text('Version du service'),
        trailing: Text("${data['version']}"),
      ),
      ListTile(
        title: const Text('Matrix'),
        trailing: Text(
          data['matrix_ready'] == true ? 'Disponible' : 'Indisponible',
        ),
      ),
      const ListTile(title: Text('Base métier'), trailing: Text('Disponible')),
      const ListTile(title: Text('SIH'), trailing: Text('Non raccordé')),
      const Divider(),
      for (final entry in states.entries)
        ListTile(
          title: Text(entry.value),
          trailing: Text("${requests[entry.key] ?? 0}"),
        ),
    ];
  }

  List<Widget> _events(Map<String, dynamic> data) {
    final events = (data['events'] as List).cast<Map<String, dynamic>>();
    final accountEvents = (data['account_events'] as List? ?? [])
        .cast<Map<String, dynamic>>();
    const actions = {
      'create': 'Création',
      'rename': 'Nom modifié',
      'deactivate': 'Désactivation',
      'reactivate': 'Réactivation',
      'reset_password': 'Réinitialisation',
      'logout': 'Révocation des sessions',
    };
    return [
      for (final event in accountEvents)
        ListTile(
          leading: const Icon(Icons.manage_accounts_outlined),
          title: Text("${actions[event['action']]} · ${event['target']}"),
          subtitle: Text(
            "${event['actor']} · ${event['outcome'] == 'completed' ? 'Confirmée' : 'À vérifier'}",
          ),
        ),
      if (accountEvents.isEmpty && events.isEmpty)
        const ListTile(title: Text('Aucun changement de rôle')),
      for (final event in events)
        ListTile(
          leading: const Icon(Icons.history),
          title: Text(event['target'] as String),
          subtitle: Text(
            "${_roles[event['previous_role']]} → ${_roles[event['new_role']]}\n"
            "${event['actor']} · ${DateTime.parse(event['created_at'] as String).toLocal()}",
          ),
          isThreeLine: true,
        ),
    ];
  }
}
