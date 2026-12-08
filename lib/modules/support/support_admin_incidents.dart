part of 'support_admin_page.dart';

class _IncidentsPage extends StatefulWidget {
  const _IncidentsPage({required this.token, this.startingId});
  final String token;
  final String? startingId;

  @override
  State<_IncidentsPage> createState() => _IncidentsPageState();
}

class _IncidentsPageState extends State<_IncidentsPage> {
  late final _api = SupportApi(widget.token);
  final _writes = _WriteOperations();
  late String? _id = widget.startingId;
  _Record? _data;
  String? _error;
  var _busy = false;
  var _generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _api.close();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final id = _id;
    setState(() {
      _data = null;
      _error = null;
    });
    try {
      final result = await _api.call(
        id == null ? 'support/incidents' : 'support/incidents/$id',
      );
      if (mounted && generation == _generation) setState(() => _data = result);
    } catch (error) {
      if (mounted && generation == _generation) {
        setState(() => _error = '$error');
      }
    }
  }

  void _select(String? id) {
    _id = id;
    unawaited(_load());
  }

  Future<void> _write(String path, _Record body, {bool created = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _writes.send(_api, path, body);
      if (!mounted) return;
      if (created) {
        _select((result['incident'] as _Record)['id'] as String);
      } else {
        setState(() => _data = result);
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _create() async {
    final input = await _editIncident(context);
    if (mounted && input != null) {
      await _write('support/incidents', input, created: true);
    }
  }

  Future<void> _update(_Record incident) async {
    try {
      final options = await _api.call('support/options');
      if (!mounted) return;
      final data = await _editIncident(
        context,
        incident: incident,
        admins: _rows(options['admins']),
      );
      if (mounted && data != null) {
        await _write('support/incidents/$_id/action', {
          'action': 'update',
          ...data,
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _bulk({required bool archive}) async {
    final data = await showDialog<_Record>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _BulkDialog(
        archive: archive,
        tickets: _rows(
          _data?['tickets'],
        ).where((ticket) => ticket['status'] != 'archived').toList(),
      ),
    );
    if (!mounted || data == null) return;
    await _write('support/incidents/$_id/action', {
      'action': archive ? 'archive' : 'notify',
      ...data,
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _id == null && !_busy,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && _id != null && !_busy) _select(null);
    },
    child: Scaffold(
      appBar: AppBar(
        title: Text(_id == null ? 'Incidents' : 'Détail de l’incident'),
        leading: _id == null
            ? null
            : BackButton(
                onPressed: () {
                  if (!_busy) _select(null);
                },
              ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1050),
            child: _data == null
                ? (_error == null
                      ? const Center(child: CircularProgressIndicator())
                      : _LoadError(text: _error!, retry: _load))
                : ListView(
                    key: ValueKey(_id),
                    padding: const EdgeInsets.all(20),
                    children: [
                      if (_busy) const LinearProgressIndicator(),
                      if (_error != null) _InlineError(text: _error!),
                      if (_id == null) ..._list() else ..._detail(),
                    ],
                  ),
          ),
        ),
      ),
    ),
  );

  List<Widget> _list() {
    final items = _rows(_data?['items']);
    return [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilledButton.icon(
          onPressed: _busy ? null : _create,
          icon: const Icon(Icons.add),
          label: const Text('Nouvel incident'),
        ),
      ),
      const SizedBox(height: 12),
      if (items.isEmpty) const Text('Aucun incident enregistré.'),
      for (final item in items)
        Card(
          child: ListTile(
            title: Text('${item['title']}'),
            subtitle: Text(
              '${item['status'] == 'archived' ? 'Archivé' : 'Ouvert'} · ${item['ticket_count'] ?? 0} ticket(s)',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: _busy ? null : () => _select(item['id'] as String),
          ),
        ),
    ];
  }

  List<Widget> _detail() {
    final incident = _data!['incident'] as _Record;
    final tickets = _rows(_data!['tickets']);
    final open = incident['status'] != 'archived';
    return [
      Text(
        '${incident['title']}',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: 8),
      Text(open ? 'Ouvert' : 'Archivé'),
      Text('Responsable · ${incident['owner_name'] ?? 'Non affecté'}'),
      if (_impacts.containsKey(incident['impact']))
        Text('Impact · ${_impacts[incident['impact']]}'),
      if (open) ...[
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonal(
              onPressed: _busy ? null : () => _update(incident),
              child: const Text('Mettre à jour'),
            ),
            OutlinedButton(
              onPressed:
                  _busy ||
                      tickets.every((ticket) => ticket['status'] == 'archived')
                  ? null
                  : () => _bulk(archive: false),
              child: const Text('Informer des demandeurs'),
            ),
            OutlinedButton(
              onPressed: _busy ? null : () => _bulk(archive: true),
              child: const Text('Clôturer l’incident'),
            ),
          ],
        ),
      ],
      const SizedBox(height: 16),
      _SupportSection(
        title: 'Description',
        children: [SelectableText('${incident['description'] ?? ''}')],
      ),
      _SupportSection(
        title: 'Tickets liés (${tickets.length})',
        children: [
          if (tickets.isEmpty) const Text('Aucun ticket rattaché.'),
          for (final ticket in tickets)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${ticket['reference']} · ${ticket['title']}'),
              subtitle: Text(_statuses[ticket['status']] ?? 'Ticket'),
            ),
        ],
      ),
      _History(items: _rows(_data!['history'])),
    ];
  }
}

Future<_Record?> _editIncident(
  BuildContext context, {
  _Record? ticket,
  _Record? incident,
  List<_Record> admins = const [],
}) => showDialog<_Record>(
  context: context,
  builder: (context) =>
      _IncidentDialog(ticket: ticket, incident: incident, admins: admins),
);

class _IncidentDialog extends StatefulWidget {
  const _IncidentDialog({this.ticket, this.incident, required this.admins});
  final _Record? ticket, incident;
  final List<_Record> admins;

  @override
  State<_IncidentDialog> createState() => _IncidentDialogState();
}

class _IncidentDialogState extends State<_IncidentDialog> {
  final _form = GlobalKey<FormState>();
  late var _title =
      (widget.incident?['title'] ?? widget.ticket?['title'] ?? '') as String;
  late var _description = (widget.incident?['description'] ?? '') as String;
  late var _owner = widget.incident?['owner'] as String?;
  late var _impact = widget.incident?['impact'] as String?;
  var _text = '';

  @override
  Widget build(BuildContext context) {
    final editing = widget.incident != null;
    return AlertDialog(
      title: Text(editing ? 'Mettre à jour l’incident' : 'Créer un incident'),
      scrollable: true,
      content: SizedBox(
        width: 540,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                autofocus: true,
                initialValue: _title,
                maxLength: 120,
                decoration: const InputDecoration(
                  labelText: 'Titre',
                  border: OutlineInputBorder(),
                ),
                validator: _requiredText,
                onSaved: (value) => _title = value!.trim(),
              ),
              const SizedBox(height: 8),
              TextFormField(
                initialValue: _description,
                minLines: 2,
                maxLines: 4,
                maxLength: 3000,
                decoration: const InputDecoration(
                  labelText: 'Description interne',
                  border: OutlineInputBorder(),
                ),
                validator: _requiredText,
                onSaved: (value) => _description = value!.trim(),
              ),
              if (editing) ...[
                const SizedBox(height: 8),
                _Select(
                  label: 'Responsable',
                  value: widget.admins.any((admin) => admin['id'] == _owner)
                      ? _owner
                      : null,
                  choices: {
                    for (final admin in widget.admins)
                      admin['id'] as String: '${admin['name']}',
                  },
                  onChanged: (value) => setState(() => _owner = value),
                ),
                const SizedBox(height: 8),
                _Select(
                  label: 'Impact',
                  value: _impacts.containsKey(_impact) ? _impact : null,
                  choices: _impacts,
                  onChanged: (value) => setState(() => _impact = value),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 2000,
                  decoration: const InputDecoration(
                    labelText: 'Point d’avancement interne',
                    border: OutlineInputBorder(),
                  ),
                  validator: _requiredText,
                  onSaved: (value) => _text = value!.trim(),
                ),
              ],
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
            if (!_form.currentState!.validate()) return;
            _form.currentState!.save();
            Navigator.pop(context, {
              'title': _title,
              'description': _description,
              if (editing) 'text': _text,
              if (editing && _owner != null) 'owner': _owner,
              if (editing && _impact != null) 'impact': _impact,
            });
          },
          child: Text(editing ? 'Enregistrer' : 'Créer l’incident'),
        ),
      ],
    );
  }
}

class _BulkDialog extends StatefulWidget {
  const _BulkDialog({required this.archive, required this.tickets});
  final bool archive;
  final List<_Record> tickets;

  @override
  State<_BulkDialog> createState() => _BulkDialogState();
}

class _BulkDialogState extends State<_BulkDialog> {
  final _form = GlobalKey<FormState>();
  final _selected = <String>{};
  final _text = TextEditingController();
  var _preview = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final archive = widget.archive;
    final selected = widget.tickets
        .where((ticket) => _selected.contains(ticket['id']))
        .toList();
    return AlertDialog(
      title: Text(
        _preview
            ? 'Vérifier l’action'
            : (archive ? 'Clôturer l’incident' : 'Informer les demandeurs'),
      ),
      scrollable: true,
      content: SizedBox(
        width: 540,
        child: _preview
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    selected.isEmpty
                        ? 'L’incident sera clôturé. Les tickets liés resteront dans leur état actuel.'
                        : archive
                        ? '${selected.length} ticket(s) seront clôturés avec le message suivant.'
                        : '${selected.length} ticket(s) recevront le message suivant.',
                  ),
                  const SizedBox(height: 12),
                  for (final ticket in selected)
                    Text('${ticket['reference']} · ${ticket['title']}'),
                  const SizedBox(height: 12),
                  SelectableText(_text.text.trim()),
                ],
              )
            : Form(
                key: _form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      archive
                          ? 'Sélectionnez les tickets à clôturer avec l’incident. Les autres restent ouverts.'
                          : 'Sélectionnez les tickets qui recevront votre message.',
                    ),
                    for (final ticket in widget.tickets)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _selected.contains(ticket['id']),
                        title: Text(
                          '${ticket['reference']} · ${ticket['title']}',
                        ),
                        onChanged: (value) {
                          setState(() {
                            final id = ticket['id'] as String;
                            if (value == true) {
                              _selected.add(id);
                            } else {
                              _selected.remove(id);
                            }
                          });
                        },
                      ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _text,
                      minLines: 2,
                      maxLines: 4,
                      maxLength: 2000,
                      decoration: InputDecoration(
                        labelText: archive && selected.isEmpty
                            ? 'Résolution interne'
                            : 'Message destiné aux demandeurs',
                        border: const OutlineInputBorder(),
                      ),
                      validator: _requiredText,
                    ),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: _preview
              ? () => setState(() => _preview = false)
              : () => Navigator.pop(context),
          child: Text(_preview ? 'Modifier' : 'Annuler'),
        ),
        FilledButton(
          onPressed: !archive && selected.isEmpty
              ? null
              : () {
                  if (_preview) {
                    Navigator.pop(context, {
                      'text': _text.text.trim(),
                      'ticket_ids': _selected.toList(),
                    });
                  } else if (_form.currentState!.validate()) {
                    setState(() => _preview = true);
                  }
                },
          child: Text(_preview ? 'Confirmer' : 'Prévisualiser'),
        ),
      ],
    );
  }
}
