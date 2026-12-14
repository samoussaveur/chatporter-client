import 'package:flutter/material.dart';

String? professionalLine(Object? profile) {
  if (profile is! Map) return null;
  final parts = [
    profile['job_title'],
    profile['service_name'],
  ].whereType<String>().where((text) => text.trim().isNotEmpty);
  return parts.isEmpty ? null : parts.join(' · ');
}

List<String> catalogJobs(Map<String, dynamic> data) =>
    (data['jobs'] as List? ?? const [])
        .map((item) => item['name'] as String)
        .toList();

List<String> catalogServices(Map<String, dynamic> data) =>
    (data['services'] as List? ?? const []).cast<String>();

class ProfessionalChoice extends StatelessWidget {
  const ProfessionalChoice({
    super.key,
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
    this.emptyLabel = 'Tous',
  });

  final String label, emptyLabel;
  final List<String> options;
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: () async {
      final result = await showSearch<String>(
        context: context,
        delegate: _ProfessionalSearch(label, emptyLabel, options),
      );
      if (result != null && context.mounted) {
        onChanged(result.isEmpty ? null : result);
      }
    },
    child: Text(value == null ? '$label : $emptyLabel' : '$label : $value'),
  );
}

class _ProfessionalSearch extends SearchDelegate<String> {
  _ProfessionalSearch(this.label, this.emptyLabel, this.options)
    : super(searchFieldLabel: 'Rechercher · $label');

  final String label, emptyLabel;
  final List<String> options;

  @override
  List<Widget> buildActions(BuildContext context) => [
    IconButton(
      tooltip: 'Effacer la recherche',
      onPressed: () => query = '',
      icon: const Icon(Icons.clear),
    ),
  ];

  @override
  Widget buildLeading(BuildContext context) =>
      BackButton(onPressed: () => Navigator.pop(context));

  @override
  Widget buildResults(BuildContext context) => buildSuggestions(context);

  @override
  Widget buildSuggestions(BuildContext context) {
    final term = query.trim().toLowerCase();
    final matches = options.where((name) => name.toLowerCase().contains(term));
    return ListView(
      children: [
        if (term.isEmpty)
          ListTile(title: Text(emptyLabel), onTap: () => close(context, '')),
        for (final name in matches)
          ListTile(title: Text(name), onTap: () => close(context, name)),
        if (term.isNotEmpty && matches.isEmpty)
          const ListTile(title: Text('Aucun résultat')),
      ],
    );
  }
}

class ProfessionalFilters extends StatelessWidget {
  const ProfessionalFilters({
    super.key,
    required this.catalog,
    required this.job,
    required this.service,
    required this.onJob,
    required this.onService,
  });

  final Map<String, dynamic> catalog;
  final String? job, service;
  final ValueChanged<String?> onJob, onService;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      ProfessionalChoice(
        label: 'Poste',
        options: catalogJobs(catalog),
        value: job,
        onChanged: onJob,
      ),
      ProfessionalChoice(
        label: 'Service',
        options: catalogServices(catalog),
        value: service,
        onChanged: onService,
      ),
      if (job != null || service != null)
        TextButton(
          onPressed: () {
            if (job != null) onJob(null);
            if (service != null) onService(null);
          },
          child: const Text('Effacer les filtres'),
        ),
    ],
  );
}
