import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'create_transport_request.dart';
import 'transport_locations.dart';

final _services = {
  for (final place in transportLocations)
    if (place['parent_id'] == null || place['parent_id']!.isEmpty)
      place['id']!: place['name']!,
};

enum RequestOrder {
  newest('Plus récentes'),
  oldest('Plus anciennes'),
  appointment('Par rendez-vous');

  const RequestOrder(this.label);
  final String label;
}

final _imagingServices = {
  for (final id in [
    'SVC-URG-RAD',
    'SVC-RAD',
    'SVC-SCAN',
    'SVC-MAMMO',
    'SVC-IRM',
    'SVC-ECHO',
    'SVC-ECHO-DOP',
  ])
    if (_services.containsKey(id)) id,
};

String _serviceLabel(Set<String> ids) {
  if (ids.isEmpty) return 'Tous les services';
  if (_imagingServices.isNotEmpty &&
      ids.length == _imagingServices.length &&
      ids.containsAll(_imagingServices)) {
    return 'Imagerie';
  }
  return ids.map((id) => _services[id] ?? id).join(', ');
}

class RequestFilters {
  const RequestFilters({
    this.origin = const {},
    this.destination = const {},
    this.kinds = const {},
    this.timing,
    this.period,
  });

  final Set<String> origin, destination, kinds;
  final String? timing;
  final DateTimeRange? period;

  Map<String, String> parameters() => {
    if (origin.isNotEmpty) 'origin': origin.join(','),
    if (destination.isNotEmpty) 'destination': destination.join(','),
    if (kinds.isNotEmpty) 'kinds': kinds.join(','),
    if (timing != null) 'timing': timing!,
    if (period case final range?) ...{
      'from': DateFormat('yyyy-MM-dd').format(range.start),
      'to': DateFormat('yyyy-MM-dd').format(range.end),
    },
  };

  Map<String, String> get labels => {
    if (origin.isNotEmpty) 'origin': 'Départ : ${_serviceLabel(origin)}',
    if (destination.isNotEmpty)
      'destination': 'Destination : ${_serviceLabel(destination)}',
    if (kinds.isNotEmpty)
      'kinds': kinds.length == 1
          ? TransportRequestType.values
                .firstWhere((type) => type.code == kinds.single)
                .label
          : '${kinds.length} types',
    if (timing != null)
      'timing': timing == 'scheduled' ? 'Rendez-vous programmé' : 'Immédiat',
    if (period case final range?) 'period': _periodLabel(range),
  };

  RequestFilters without(String key) => RequestFilters(
    origin: key == 'origin' ? const {} : origin,
    destination: key == 'destination' ? const {} : destination,
    kinds: key == 'kinds' ? const {} : kinds,
    timing: key == 'timing' ? null : timing,
    period: key == 'period' ? null : period,
  );
}

String _periodLabel(DateTimeRange range) {
  final format = DateFormat('dd/MM/yyyy');
  return DateUtils.isSameDay(range.start, range.end)
      ? format.format(range.start)
      : '${format.format(range.start)} – ${format.format(range.end)}';
}

Future<RequestFilters?> chooseRequestFilters(
  BuildContext context,
  RequestFilters filters, {
  required bool archived,
}) {
  Widget editor(BuildContext context) =>
      _FilterEditor(filters: filters, archived: archived);
  if (MediaQuery.sizeOf(context).width < 720) {
    return showModalBottomSheet<RequestFilters>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) =>
          FractionallySizedBox(heightFactor: .9, child: editor(context)),
    );
  }
  return showDialog<RequestFilters>(
    context: context,
    builder: (context) => Dialog(
      alignment: AlignmentDirectional.centerStart,
      child: SizedBox(width: 440, height: 680, child: editor(context)),
    ),
  );
}

class _FilterEditor extends StatefulWidget {
  const _FilterEditor({required this.filters, required this.archived});
  final RequestFilters filters;
  final bool archived;

  @override
  State<_FilterEditor> createState() => _FilterEditorState();
}

class _FilterEditorState extends State<_FilterEditor> {
  late Set<String> _origin = widget.filters.origin;
  late Set<String> _destination = widget.filters.destination;
  late String? _timing = widget.filters.timing;
  late final _kinds = {...widget.filters.kinds};
  late DateTimeRange? _period = widget.filters.period;

  Widget _service(
    String label,
    Set<String> selected,
    ValueChanged<Set<String>> change,
  ) => OutlinedButton(
    onPressed: () async {
      final result = await showDialog<Set<String>>(
        context: context,
        builder: (_) => _ServicesDialog(label: label, initial: selected),
      );
      if (mounted && result != null) setState(() => change(result));
    },
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label),
                Text(
                  _serviceLabel(selected),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const Icon(Icons.arrow_drop_down),
        ],
      ),
    ),
  );

  void _recent(int days) {
    final now = DateTime.now();
    final today = DateUtils.dateOnly(now);
    setState(() {
      _period = DateTimeRange(
        start: DateTime(today.year, today.month, today.day - days + 1),
        end: today,
      );
    });
  }

  Future<void> _choosePeriod() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: today,
      initialDateRange: _period,
    );
    if (mounted && selected != null) setState(() => _period = selected);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListTile(
        title: const Text('Filtres des demandes'),
        trailing: IconButton(
          tooltip: 'Fermer',
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.close),
        ),
      ),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          children: [
            const Text('Trajet'),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) {
                final departure = _service(
                  'Lieu de départ',
                  _origin,
                  (ids) => _origin = ids,
                );
                final destination = _service(
                  'Destination',
                  _destination,
                  (ids) => _destination = ids,
                );
                if (MediaQuery.sizeOf(context).width < 720) {
                  return Column(
                    children: [
                      departure,
                      const SizedBox(height: 8),
                      destination,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: departure),
                    const SizedBox(width: 8),
                    Expanded(child: destination),
                  ],
                );
              },
            ),
            const SizedBox(height: 16),
            const Text('Type de demande'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final type in TransportRequestType.values)
                  FilterChip(
                    label: Text(type.label),
                    selected: _kinds.contains(type.code),
                    onSelected: (selected) => setState(() {
                      if (selected) {
                        _kinds.add(type.code);
                      } else {
                        _kinds.remove(type.code);
                      }
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _timing ?? '',
              decoration: const InputDecoration(
                labelText: 'Horaire de transport',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: '', child: Text('Tous les délais')),
                DropdownMenuItem(value: 'immediate', child: Text('Immédiat')),
                DropdownMenuItem(
                  value: 'scheduled',
                  child: Text('Rendez-vous programmé'),
                ),
              ],
              onChanged: (value) => setState(() {
                _timing = value == '' ? null : value;
              }),
            ),
            const SizedBox(height: 16),
            Text(
              widget.archived ? 'Période de clôture' : 'Période de création',
            ),
            if (_period case final range?) Text(_periodLabel(range)),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () => _recent(1),
                  child: const Text('Aujourd’hui'),
                ),
                TextButton(
                  onPressed: () => _recent(7),
                  child: const Text('7 derniers jours'),
                ),
                TextButton(
                  onPressed: _choosePeriod,
                  child: const Text('Dates personnalisées'),
                ),
                if (_period != null)
                  TextButton(
                    onPressed: () => setState(() => _period = null),
                    child: const Text('Toute période'),
                  ),
              ],
            ),
          ],
        ),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: OverflowBar(
            spacing: 8,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context, const RequestFilters()),
                child: const Text('Réinitialiser'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(
                  context,
                  RequestFilters(
                    origin: _origin,
                    destination: _destination,
                    kinds: Set.unmodifiable(_kinds),
                    timing: _timing,
                    period: _period,
                  ),
                ),
                child: const Text('Appliquer'),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

class _ServicesDialog extends StatefulWidget {
  const _ServicesDialog({required this.label, required this.initial});

  final String label;
  final Set<String> initial;

  @override
  State<_ServicesDialog> createState() => _ServicesDialogState();
}

class _ServicesDialogState extends State<_ServicesDialog> {
  late final _selection = {...widget.initial};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final results =
        _services.entries
            .where(
              (service) => normalizeLocation(service.value).contains(_query),
            )
            .toList()
          ..sort(
            (a, b) => normalizeLocation(
              a.value,
            ).compareTo(normalizeLocation(b.value)),
          );
    final imagingCount = _selection.intersection(_imagingServices).length;
    return AlertDialog(
      title: Text(widget.label),
      content: SizedBox(
        width: 420,
        height: 410,
        child: Column(
          children: [
            TextField(
              decoration: const InputDecoration(
                labelText: 'Rechercher un service',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (value) =>
                  setState(() => _query = normalizeLocation(value.trim())),
            ),
            Expanded(
              child: ListView(
                children: [
                  if (_imagingServices.isNotEmpty &&
                      'imagerie'.contains(_query))
                    CheckboxListTile(
                      title: const Text('Imagerie'),
                      subtitle: Text(_serviceLabelForGroup()),
                      tristate: true,
                      value: imagingCount == 0
                          ? false
                          : imagingCount == _imagingServices.length
                          ? true
                          : null,
                      onChanged: (_) => setState(() {
                        if (imagingCount == _imagingServices.length) {
                          _selection.removeAll(_imagingServices);
                        } else {
                          _selection.addAll(_imagingServices);
                        }
                      }),
                    ),
                  for (final service in results)
                    CheckboxListTile(
                      title: Text(service.value),
                      value: _selection.contains(service.key),
                      onChanged: (checked) => setState(() {
                        if (checked == true) {
                          _selection.add(service.key);
                        } else {
                          _selection.remove(service.key);
                        }
                      }),
                    ),
                  if (results.isEmpty &&
                      (_imagingServices.isEmpty ||
                          !'imagerie'.contains(_query)))
                    const ListTile(title: Text('Aucun service correspondant.')),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _selection.isEmpty
              ? null
              : () => setState(_selection.clear),
          child: const Text('Tout effacer'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.pop(context, Set<String>.unmodifiable(_selection)),
          child: Text(
            _selection.isEmpty
                ? 'Tous les services'
                : 'Valider (${_selection.length})',
          ),
        ),
      ],
    );
  }

  String _serviceLabelForGroup() =>
      _imagingServices.map((id) => _services[id]!).join(', ');
}
