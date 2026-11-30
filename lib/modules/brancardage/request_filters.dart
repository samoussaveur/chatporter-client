import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'create_transport_request.dart';
import 'transport_locations.dart';

final _services = {
  for (final place in transportLocations)
    if (place['parent_id'] == null || place['parent_id']!.isEmpty)
      place['id']!: place['name']!,
};

class RequestFilters {
  const RequestFilters({
    this.origin,
    this.destination,
    this.kinds = const {},
    this.timing,
    this.period,
    this.byAppointment = false,
  });

  final String? origin, destination, timing;
  final Set<String> kinds;
  final DateTimeRange? period;
  final bool byAppointment;

  Map<String, String> parameters({bool archived = false}) => {
    if (origin != null) 'origin': origin!,
    if (destination != null) 'destination': destination!,
    if (kinds.isNotEmpty) 'kinds': kinds.join(','),
    if (timing != null) 'timing': timing!,
    if (period case final range?) ...{
      'from': DateFormat('yyyy-MM-dd').format(range.start),
      'to': DateFormat('yyyy-MM-dd').format(range.end),
    },
    if (byAppointment && !archived) 'sort': 'appointment',
  };

  Map<String, String> labels({required bool archived}) => {
    if (origin != null) 'origin': 'Origine : ${_services[origin]}',
    if (destination != null)
      'destination': 'Destination : ${_services[destination]}',
    if (kinds.isNotEmpty)
      'kinds': kinds.length == 1
          ? TransportRequestType.values
                .firstWhere((type) => type.code == kinds.single)
                .label
          : '${kinds.length} types',
    if (timing != null)
      'timing': timing == 'scheduled' ? 'Programmé' : 'Immédiat',
    if (period case final range?) 'period': _periodLabel(range),
    if (byAppointment && !archived) 'sort': 'Heure de rendez-vous',
  };

  RequestFilters without(String key) => RequestFilters(
    origin: key == 'origin' ? null : origin,
    destination: key == 'destination' ? null : destination,
    kinds: key == 'kinds' ? const {} : kinds,
    timing: key == 'timing' ? null : timing,
    period: key == 'period' ? null : period,
    byAppointment: key != 'sort' && key != 'timing' && byAppointment,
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
  late String? _origin = widget.filters.origin;
  late String? _destination = widget.filters.destination;
  late String? _timing = widget.filters.timing;
  late final _kinds = {...widget.filters.kinds};
  late DateTimeRange? _period = widget.filters.period;
  late bool _byAppointment = widget.filters.byAppointment;

  Widget _service(
    String label,
    String? selected,
    ValueChanged<String?> change,
  ) => LayoutBuilder(
    builder: (context, constraints) => DropdownMenu<String>(
      width: constraints.maxWidth,
      initialSelection: selected ?? '',
      label: Text(label),
      requestFocusOnTap: true,
      enableFilter: true,
      dropdownMenuEntries: [
        const DropdownMenuEntry(value: '', label: 'Tous les services'),
        for (final service in _services.entries)
          DropdownMenuEntry(value: service.key, label: service.value),
      ],
      onSelected: (id) => change(id == '' ? null : id),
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
            _service('Origine', _origin, (id) => _origin = id),
            const SizedBox(height: 12),
            _service('Destination', _destination, (id) => _destination = id),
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
                labelText: 'Délai',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: '', child: Text('Tous les délais')),
                DropdownMenuItem(value: 'immediate', child: Text('Immédiat')),
                DropdownMenuItem(value: 'scheduled', child: Text('Programmé')),
              ],
              onChanged: (value) => setState(() {
                _timing = value == '' ? null : value;
                if (_timing != 'scheduled') _byAppointment = false;
              }),
            ),
            if (_timing == 'scheduled' && !widget.archived)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Trier par heure de rendez-vous'),
                value: _byAppointment,
                onChanged: (value) =>
                    setState(() => _byAppointment = value == true),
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
                    byAppointment: _byAppointment,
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
