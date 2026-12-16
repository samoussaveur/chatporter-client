import 'package:flutter/material.dart';
import 'create_transport_request.dart';

List<String> _requestDestinations(Map<String, dynamic> data) => [
  if (data['destination'] is String &&
      (data['destination'] as String).isNotEmpty)
    data['destination'] as String,
  if (data['additional_destinations'] case final List<dynamic> destinations)
    for (final destination in destinations)
      if (destination case {'name': final String name} when name.isNotEmpty)
        name,
];

String _value(dynamic value) => value?.toString().trim() ?? '';
String _place(dynamic value) =>
    _value(value).isEmpty ? 'À préciser' : _value(value);

Color _accent(BuildContext context, {bool attention = false}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return attention
      ? (dark ? Colors.amber.shade200 : const Color(0xff925500))
      : (dark ? Colors.blue.shade200 : const Color(0xff124ea5));
}

String _timing(
  Map<String, dynamic> data, {
  bool compact = false,
}) => switch (data['timing']) {
  'immediate' => compact ? 'Immédiat' : 'Transport immédiat',
  'scheduled' =>
    'Arrivée le ${_place(data['appointment_date'])} à ${_place(data['appointment_time'])}',
  _ => '',
};

class _RouteLine extends StatelessWidget {
  const _RouteLine(this.label, this.value, {this.compact = false, this.color});
  final String label, value;
  final bool compact;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scale = MediaQuery.textScalerOf(context);
    final caption = Text(
      label,
      style: theme.textTheme.bodyMedium?.copyWith(
        fontSize: compact ? 13 : 15,
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
    final text = Text(
      value,
      style: theme.textTheme.titleMedium?.copyWith(
        fontSize: compact ? 15 : 20,
        fontWeight: FontWeight.w600,
        color: color,
      ),
    );
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth < scale.scale(compact ? 205 : 260)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [caption, text],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            SizedBox(width: scale.scale(compact ? 64 : 94), child: caption),
            Expanded(child: text),
          ],
        );
      },
    );
  }
}

class MissionTile extends StatelessWidget {
  const MissionTile({
    super.key,
    required this.data,
    required this.reference,
    required this.type,
    required this.iconColor,
    required this.selected,
    required this.onTap,
    this.status,
    this.assignee,
  });
  final Map<String, dynamic> data;
  final String reference;
  final TransportRequestType? type;
  final Color? iconColor;

  Widget get _icon => switch (type) {
    TransportRequestType.transferAssistance => ImageIcon(
      const AssetImage('assets/icons/transfer_assistance.png'),
      size: 24,
      color: iconColor,
    ),
    TransportRequestType.patientTransfer => Icon(
      Icons.bed_outlined,
      color: iconColor,
    ),
    TransportRequestType.specimen => Icon(
      Icons.science_outlined,
      color: iconColor,
    ),
    TransportRequestType.equipment => Icon(
      Icons.medical_services_outlined,
      color: iconColor,
    ),
    null => Icon(Icons.assignment_outlined, color: iconColor),
  };

  final bool selected;
  final VoidCallback onTap;
  final String? status, assignee;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final destinations = _requestDestinations(data);
    final extra = destinations.length - 1;
    final patient = [
      _value(data['last_name']),
      _value(data['first_name']),
    ].where((s) => s.isNotEmpty).join(' ');
    final mode = _value(data['mode']);
    final meta = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontSize: 13,
    );
    final state = [
      _value(status),
      _value(assignee),
    ].where((s) => s.isNotEmpty).join(' · ');
    final time = _timing(data, compact: true);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected
            ? _accent(context).withValues(alpha: 0.1)
            : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  width: 3,
                  color: selected ? _accent(context) : Colors.transparent,
                ),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(13, 10, 12, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _icon,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: 8,
                          children: [
                            Text(
                              type?.label ?? 'Type non renseigné',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (type?.involvesPatient ?? mode.isNotEmpty)
                              Text(
                                transportModeLabels[mode] ?? _place(mode),
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: _accent(
                                    context,
                                    attention:
                                        mode == 'a_determiner' || mode.isEmpty,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 3),
                      _RouteLine(
                        'Départ',
                        _place(data['origin']),
                        compact: true,
                      ),
                      _RouteLine(
                        'Arrivée',
                        [
                          _place(destinations.firstOrNull),
                          if (extra > 0)
                            '(+$extra destination${extra == 1 ? '' : 's'})',
                        ].join(' '),
                        compact: true,
                      ),
                      if (patient.isNotEmpty)
                        Text(patient, style: theme.textTheme.bodyMedium),
                      if (state.isNotEmpty)
                        Text(state, style: theme.textTheme.bodyMedium),
                      const SizedBox(height: 3),
                      Wrap(
                        spacing: 10,
                        children: [
                          Text(reference, style: meta),
                          if (time.isNotEmpty)
                            Text(
                              time,
                              style: meta?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.chevron_right, size: 22),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class MissionDetails extends StatelessWidget {
  const MissionDetails({super.key, required this.data, required this.type});
  final Map<String, dynamic> data;
  final TransportRequestType? type;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final destinations = _requestDestinations(data);
    final mode = _value(data['mode']);
    final patient = type?.involvesPatient ?? true;
    final warning = theme.textTheme.bodyMedium?.copyWith(
      color: _accent(context, attention: true),
      fontWeight: FontWeight.w600,
    );
    final route = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        _RouteLine('Départ', _place(data['origin'])),
        if (destinations.length < 2)
          _RouteLine('Arrivée', _place(destinations.firstOrNull))
        else
          for (final (i, name) in destinations.indexed)
            _RouteLine('Arrivée ${i + 1}', name),
        if (patient)
          _RouteLine(
            'Mode',
            transportModeLabels[mode] ?? _place(mode),
            color: _accent(
              context,
              attention: mode == 'a_determiner' || mode.isEmpty,
            ),
          ),
      ],
    );
    final time = _timing(data);
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 5,
      children: [
        if (time.isNotEmpty)
          Text(
            time,
            style: theme.textTheme.titleMedium?.copyWith(
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
        if (patient)
          Wrap(
            spacing: 18,
            children: [
              for (final field in const {
                'oxygen': 'Oxygène',
                'perfused': 'Perfusé',
              }.entries)
                Text(
                  '${field.value} : ${switch (data[field.key]) {
                    true => 'Oui',
                    false => 'Non',
                    _ => 'Non renseigné',
                  }}${field.key == 'oxygen' && data['oxygen'] == true ? ' — ${_place(data['oxygen_setting'])}' : ''}',
                  style: data[field.key] == true
                      ? warning
                      : theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                ),
            ],
          ),
        Wrap(
          spacing: 18,
          children: [
            for (final field in const {
              'sex': 'Sexe',
              'birth_date': 'Naissance',
              'used_name': 'Nom d’usage',
              'ipp': 'IPP',
              'ins': 'INS',
            }.entries)
              if (_value(data[field.key]).isNotEmpty)
                Text('${field.value} : ${data[field.key]}'),
          ],
        ),
        for (final field in const {
          'protocol': 'Protocole',
          'practitioner': 'Praticien responsable',
          'equipment': 'Équipement',
          'notes': 'Informations',
        }.entries)
          if (_value(data[field.key]).isNotEmpty)
            Text(
              '${field.value} : ${data[field.key]}',
              style: field.key == 'protocol' ? warning : null,
            ),
      ],
    );
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth < MediaQuery.textScalerOf(context).scale(680)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [route, info],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 46, child: route),
            const SizedBox(width: 24),
            Expanded(
              flex: 54,
              child: Container(
                decoration: BoxDecoration(
                  border: Border(left: BorderSide(color: theme.dividerColor)),
                ),
                padding: const EdgeInsets.only(left: 20),
                child: info,
              ),
            ),
          ],
        );
      },
    );
  }
}
