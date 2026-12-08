part of 'support_admin_page.dart';

class _QueueFilters {
  const _QueueFilters({
    this.assignment = '',
    this.impact = '',
    this.area = '',
    this.attention = false,
    this.period,
  });

  final String assignment, impact, area;
  final bool attention;
  final DateTimeRange? period;

  Map<String, String> get query => {
    if (assignment.isNotEmpty) 'assignment': assignment,
    if (impact.isNotEmpty) 'impact': impact,
    if (area.isNotEmpty) 'area': area,
    if (attention) 'attention': 'true',
    if (period != null) ...{
      'from': DateFormat('yyyy-MM-dd').format(period!.start),
      'to': DateFormat('yyyy-MM-dd').format(period!.end),
    },
  };

  int get count => query.length - (period == null ? 0 : 1);

  _QueueFilters withAssignment(String value) => _QueueFilters(
    assignment: value,
    impact: impact,
    area: area,
    attention: attention,
    period: period,
  );

  _QueueFilters withoutAttentionAndDates() =>
      _QueueFilters(assignment: assignment, impact: impact, area: area);
}

class _FilterDialog extends StatefulWidget {
  const _FilterDialog({required this.filters, required this.archived});
  final _QueueFilters filters;
  final bool archived;

  @override
  State<_FilterDialog> createState() => _FilterDialogState();
}

class _FilterDialogState extends State<_FilterDialog> {
  late var _assignment = widget.filters.assignment;
  late var _impact = widget.filters.impact;
  late var _area = widget.filters.area;
  late var _attention = widget.filters.attention;
  late var _period = widget.filters.period;

  Future<void> _pickPeriod() async {
    final today = DateTime.now();
    final period = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: today,
      initialDateRange: _period,
      helpText: 'Période de clôture',
    );
    if (mounted && period != null) setState(() => _period = period);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Filtres de la file'),
    scrollable: true,
    content: SizedBox(
      width: 440,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Select(
            label: 'Affectation',
            value: _assignment,
            choices: const {
              '': 'Toutes',
              'mine': 'Mes tickets affectés',
              'unassigned': 'Sans responsable',
            },
            onChanged: (value) => setState(() => _assignment = value),
          ),
          const SizedBox(height: 12),
          _Select(
            label: 'Impact déclaré',
            value: _impact,
            choices: const {'': 'Tous', ..._impacts},
            onChanged: (value) => setState(() => _impact = value),
          ),
          const SizedBox(height: 12),
          _Select(
            label: 'Fonction concernée',
            value: _area,
            choices: const {'': 'Toutes', ..._areas},
            onChanged: (value) => setState(() => _area = value),
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _attention,
            title: const Text(
              'Avec une nouvelle réponse ou une réouverture demandée',
            ),
            onChanged: (value) => setState(() => _attention = value ?? false),
          ),
          if (widget.archived)
            Wrap(
              spacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: _pickPeriod,
                  icon: const Icon(Icons.date_range_outlined),
                  label: Text(
                    _period == null
                        ? 'Période de clôture'
                        : '${DateFormat('dd/MM/yyyy').format(_period!.start)} – ${DateFormat('dd/MM/yyyy').format(_period!.end)}',
                  ),
                ),
                if (_period != null)
                  IconButton(
                    tooltip: 'Effacer la période',
                    onPressed: () => setState(() => _period = null),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, const _QueueFilters()),
        child: const Text('Réinitialiser'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(
          context,
          _QueueFilters(
            assignment: _assignment,
            impact: _impact,
            area: _area,
            attention: _attention,
            period: _period,
          ),
        ),
        child: const Text('Appliquer'),
      ),
    ],
  );
}

class _Select extends StatelessWidget {
  const _Select({
    required this.label,
    required this.value,
    required this.choices,
    required this.onChanged,
  });

  final String label;
  final String? value;
  final Map<String, String> choices;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
    ),
    items: [
      for (final entry in choices.entries)
        DropdownMenuItem(
          value: entry.key,
          child: Text(entry.value, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (value) {
      if (value != null) onChanged(value);
    },
  );
}

Future<String?> _choose(
  BuildContext context,
  String title,
  String label,
  Map<String, String> choices, {
  String? current,
}) {
  if (choices.isEmpty) return Future.value();
  var choice = choices.containsKey(current) ? current : null;
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(title),
        scrollable: true,
        content: SizedBox(
          width: 450,
          child: _Select(
            label: label,
            value: choice,
            choices: choices,
            onChanged: (value) => setState(() => choice = value),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: choice == null
                ? null
                : () => Navigator.pop(context, choice),
            child: const Text('Valider'),
          ),
        ],
      ),
    ),
  );
}

Future<_Record?> _askForText(
  BuildContext context, {
  required String title,
  required String label,
  required String confirm,
  bool waiting = false,
}) => showDialog<_Record>(
  context: context,
  builder: (context) => _TextDialog(
    title: title,
    label: label,
    confirm: confirm,
    waiting: waiting,
  ),
);

class _TextDialog extends StatefulWidget {
  const _TextDialog({
    required this.title,
    required this.label,
    required this.confirm,
    required this.waiting,
  });

  final String title, label, confirm;
  final bool waiting;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  final _form = GlobalKey<FormState>();
  var _reason = 'requester';
  var _text = '';

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    scrollable: true,
    content: SizedBox(
      width: 450,
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.waiting) ...[
              _Select(
                label: 'Qui doit répondre ?',
                value: _reason,
                choices: const {
                  'requester': 'Le demandeur',
                  'internal': 'Le support ou un service interne',
                },
                onChanged: (value) => setState(() => _reason = value),
              ),
              const SizedBox(height: 12),
            ],
            TextFormField(
              autofocus: widget.waiting,
              minLines: 3,
              maxLines: 5,
              maxLength: 2000,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: widget.waiting && _reason == 'internal'
                    ? 'Motif de l’attente (note interne)'
                    : widget.label,
              ),
              onSaved: (value) => _text = value!.trim(),
              validator: _requiredText,
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        autofocus: !widget.waiting,
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: () {
          if (!_form.currentState!.validate()) return;
          _form.currentState!.save();
          Navigator.pop(context, {
            'text': _text,
            if (widget.waiting) 'reason': _reason,
          });
        },
        child: Text(widget.confirm),
      ),
    ],
  );
}

String? _requiredText(String? value) =>
    (value?.trim().isEmpty ?? true) ? 'Champ obligatoire' : null;
