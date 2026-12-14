import 'package:flutter/material.dart';

import '../brancardage/brancardage_api.dart';
import '../directory/professional_filters.dart';

class ProfessionalFields extends StatefulWidget {
  const ProfessionalFields({
    super.key,
    required this.catalog,
    required this.job,
    required this.service,
    required this.onJob,
    required this.onService,
  });

  final Future<Map<String, dynamic>> catalog;
  final String job, service;
  final ValueChanged<String> onJob, onService;

  @override
  State<ProfessionalFields> createState() => _ProfessionalFieldsState();
}

class _ProfessionalFieldsState extends State<ProfessionalFields> {
  late String _job = widget.job, _service = widget.service;

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: widget.catalog,
    builder: (context, snapshot) {
      if (snapshot.hasError) return const Text('Catalogue indisponible.');
      if (!snapshot.hasData) return const LinearProgressIndicator();
      final data = snapshot.requireData;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ProfessionalChoice(
            label: 'Poste',
            emptyLabel: 'Non renseigné',
            options: catalogJobs(data),
            value: _job.isEmpty ? null : _job,
            onChanged: (value) {
              setState(() => _job = value ?? '');
              widget.onJob(_job);
            },
          ),
          ProfessionalChoice(
            label: 'Service',
            emptyLabel: 'Non renseigné',
            options: catalogServices(data),
            value: _service.isEmpty ? null : _service,
            onChanged: (value) {
              setState(() => _service = value ?? '');
              widget.onService(_service);
            },
          ),
        ],
      );
    },
  );
}

class ProfessionalManagementPage extends StatefulWidget {
  const ProfessionalManagementPage({super.key, required this.token});
  final String token;

  @override
  State<ProfessionalManagementPage> createState() =>
      _ProfessionalManagementPageState();
}

class _ProfessionalManagementPageState
    extends State<ProfessionalManagementPage> {
  late final _api = BrancardageApi(widget.token);
  late var _catalog = _api.call('professional-catalog');
  late var _profiles = _loadProfiles();
  int _offset = 0;
  String _query = '';
  bool _jobs = false, _saving = false;

  Future<Map<String, dynamic>> _loadProfiles() => _api.call(
    'professional-management/profiles?${Uri(queryParameters: {'q': _query, 'offset': '$_offset'}).query}',
  );

  void _reload() => setState(() {
    _catalog = _api.call('professional-catalog');
    if (!_jobs) _profiles = _loadProfiles();
  });

  Future<void> _save(String path, Map<String, dynamic> body) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await _api.call(path, body: body);
      if (!mounted) return;
      _reload();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Modification enregistrée.')),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is BrancardageFailure
                  ? error.message
                  : 'Enregistrement impossible.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editProfile(Map user) async {
    final profile = user['professional_profile'] as Map;
    var job = profile['job_title'] as String? ?? '';
    var service = profile['service_name'] as String? ?? '';
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Profil de ${user['name']}'),
        content: SingleChildScrollView(
          child: ProfessionalFields(
            catalog: _catalog,
            job: job,
            service: service,
            onJob: (value) => job = value,
            onService: (value) => service = value,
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
    if (mounted && accepted == true) {
      await _save(
        'admin/users/${Uri.encodeComponent(user['id'] as String)}/professional-profile',
        {'job_title': job, 'service_name': service},
      );
    }
  }

  Future<void> _editJob(
    String action,
    Map<String, dynamic> catalog, [
    Map? row,
  ]) async {
    final name = row?['name'] as String? ?? '';
    final count = row?['accounts'] as int? ?? 0;
    var input = action == 'rename' ? name : '';
    String? replacement;
    final titles = catalogJobs(catalog).where((job) => job != name).toList();
    final title = switch (action) {
      'rename' => 'Renommer le poste',
      'delete' => 'Supprimer le poste',
      _ => 'Ajouter un poste',
    };
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: action == 'delete'
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        count == 0
                            ? 'Supprimer « $name » ?'
                            : '« $name » est utilisé par $count compte(s).',
                      ),
                      if (count > 0 && titles.isNotEmpty)
                        ProfessionalChoice(
                          label: 'Remplacement',
                          options: titles,
                          value: replacement,
                          emptyLabel: 'Choisir un poste',
                          onChanged: (value) =>
                              update(() => replacement = value),
                        ),
                      if (count > 0 && titles.isEmpty)
                        const Text(
                          'Ajoutez un autre poste avant de supprimer celui-ci.',
                        ),
                    ],
                  )
                : TextFormField(
                    autofocus: true,
                    maxLength: 100,
                    initialValue: input,
                    decoration: const InputDecoration(
                      labelText: 'Intitulé du poste',
                    ),
                    onChanged: (value) => update(() => input = value),
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed:
                  (action == 'delete'
                      ? count == 0 || replacement != null
                      : input.trim().isNotEmpty && input.trim() != name)
                  ? () => Navigator.pop(dialog, true)
                  : null,
              child: Text(action == 'delete' ? 'Supprimer' : 'Enregistrer'),
            ),
          ],
        ),
      ),
    );
    if (mounted && accepted == true) {
      await _save('professional-management/jobs', {
        'action': action,
        'name': action == 'create' ? input.trim() : name,
        if (action == 'rename') 'replacement': input.trim(),
        if (replacement != null) 'replacement': replacement,
      });
    }
  }

  @override
  void dispose() {
    _api.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Profils professionnels et postes')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 850),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Profils')),
                    ButtonSegment(value: true, label: Text('Postes')),
                  ],
                  selected: {_jobs},
                  onSelectionChanged: (values) {
                    setState(() => _jobs = values.single);
                    _reload();
                  },
                ),
              ),
              if (!_jobs)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextFormField(
                    initialValue: _query,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      labelText: 'Rechercher un nom ou un prénom',
                    ),
                    textInputAction: TextInputAction.search,
                    onFieldSubmitted: (value) => setState(() {
                      _query = value.trim();
                      _offset = 0;
                      _profiles = _loadProfiles();
                    }),
                  ),
                ),
              if (_saving) const LinearProgressIndicator(),
              Expanded(
                child: FutureBuilder<Map<String, dynamic>>(
                  future: _jobs ? _catalog : _profiles,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) {
                      return Center(
                        child: TextButton(
                          onPressed: _reload,
                          child: const Text(
                            'Chargement impossible · Réessayer',
                          ),
                        ),
                      );
                    }
                    final data = snapshot.requireData;
                    final rows = (data[_jobs ? 'jobs' : 'users'] as List)
                        .cast<Map>();
                    final next = data['next_offset'] as int?;
                    return ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        if (_jobs)
                          Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton.icon(
                              onPressed: _saving
                                  ? null
                                  : () => _editJob('create', data),
                              icon: const Icon(Icons.add),
                              label: const Text('Ajouter un poste'),
                            ),
                          ),
                        if (rows.isEmpty)
                          ListTile(
                            title: Text(
                              _jobs
                                  ? 'Aucun poste enregistré'
                                  : 'Aucun compte trouvé',
                            ),
                          ),
                        for (final row in rows)
                          ListTile(
                            title: Text(
                              row['name'] as String,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              _jobs
                                  ? '${row['accounts']} compte(s)'
                                  : professionalLine(
                                          row['professional_profile'],
                                        ) ??
                                        'Poste et service non renseignés',
                            ),
                            onTap: _jobs || _saving
                                ? null
                                : () => _editProfile(row),
                            trailing: _jobs
                                ? PopupMenuButton<String>(
                                    enabled: !_saving,
                                    tooltip: 'Actions sur le poste',
                                    onSelected: (action) =>
                                        _editJob(action, data, row),
                                    itemBuilder: (_) => const [
                                      PopupMenuItem(
                                        value: 'rename',
                                        child: Text('Renommer'),
                                      ),
                                      PopupMenuItem(
                                        value: 'delete',
                                        child: Text('Supprimer'),
                                      ),
                                    ],
                                  )
                                : const Icon(Icons.edit_outlined),
                          ),
                        if (!_jobs)
                          OverflowBar(
                            children: [
                              TextButton(
                                onPressed: _offset == 0
                                    ? null
                                    : () => setState(() {
                                        _offset -= 50;
                                        _profiles = _loadProfiles();
                                      }),
                                child: const Text('Précédent'),
                              ),
                              TextButton(
                                onPressed: next == null
                                    ? null
                                    : () => setState(() {
                                        _offset = next;
                                        _profiles = _loadProfiles();
                                      }),
                                child: const Text('Suivant'),
                              ),
                            ],
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
