import 'package:twake_chat/modules/support/support_menu.dart';
import 'dart:convert';

import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:universal_html/html.dart' as html;

import '../brancardage/brancardage_api.dart';

const _types = {
  'patient_transfer': 'Transfert inter-service',
  'specimen': 'Transport de prélèvement',
  'equipment': 'Transport de matériel médical',
  'transfer_assistance': 'Aide au transfert',
  'legacy': 'Type non renseigné',
};
const _flowLabels = {
  'origins': 'Départs',
  'destinations': 'Destinations',
  'routes': 'Trajets',
};
const _scales = {
  'hour': 'Heure',
  'day': 'Jour',
  'week': 'Semaine',
  'month': 'Mois',
  'year': 'Année',
};

class ActivityEntry extends StatefulWidget {
  const ActivityEntry({super.key, required this.token});

  final String? token;

  @override
  State<ActivityEntry> createState() => _ActivityEntryState();
}

class _ActivityEntryState extends State<ActivityEntry> {
  late final Future<List<dynamic>?> _options = _check();

  Future<List<dynamic>?> _check() async {
    final token = widget.token;
    if (token == null || token.isEmpty) return null;
    final api = BrancardageApi(token);
    try {
      return (await api.call('activity/options'))['places'] as List;
    } catch (_) {
      return null;
    } finally {
      api.close();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<dynamic>?>(
    future: _options,
    builder: (context, snapshot) {
      final places = snapshot.data;
      if (places == null) return const SizedBox.shrink();
      return ListTile(
        leading: const Icon(Icons.insights_outlined),
        title: const Text('Activité de brancardage'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context, rootNavigator: true).push<void>(
          MaterialPageRoute(
            builder: (_) => _ActivityPage(
              token: widget.token!,
              places: places.cast<Map<String, dynamic>>(),
            ),
          ),
        ),
      );
    },
  );
}

class _ActivityPage extends StatefulWidget {
  const _ActivityPage({required this.token, required this.places});
  final String token;
  final List<Map<String, dynamic>> places;

  @override
  State<_ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<_ActivityPage> {
  late final _api = BrancardageApi(widget.token);
  late DateTimeRange _dates = _recent(7);
  String _scale = 'day';
  String _flowAxis = 'origins';
  String? _origin, _destination, _type;
  bool _compare = false;
  bool _exporting = false;
  late Future<_Report> _report = _load();

  DateTimeRange _recent(int days) {
    final today = DateUtils.dateOnly(DateTime.now());
    return DateTimeRange(
      start: DateTime(today.year, today.month, today.day - days + 1),
      end: today,
    );
  }

  String _iso(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
  DateTime _civilDay(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day);
  int get _days =>
      _civilDay(_dates.end).difference(_civilDay(_dates.start)).inDays + 1;

  String _query(DateTimeRange dates) => Uri(
    queryParameters: {
      'from': _iso(dates.start),
      'to': _iso(dates.end),
      'scale': _scale,
      if (_origin != null) 'origin': _origin!,
      if (_destination != null) 'destination': _destination!,
      if (_type != null) 'kind': _type!,
    },
  ).query;

  DateTimeRange get _previousDates => DateTimeRange(
    start: DateTime(
      _dates.start.year,
      _dates.start.month,
      _dates.start.day - _days,
    ),
    end: DateTime(_dates.start.year, _dates.start.month, _dates.start.day - 1),
  );

  Future<_Report> _load() async {
    final query = _query(_dates);
    final previousQuery = _query(_previousDates);
    final results = await Future.wait([
      _api.call('activity?$query'),
      if (_compare) _api.call('activity?$previousQuery'),
    ]);
    return _Report(
      query,
      results.first,
      results.length == 2 ? results.last : null,
    );
  }

  void _change(VoidCallback update) => setState(() {
    update();
    if (_scale == 'hour' && _days > 7) _scale = 'day';
    if (_scale == 'day' && _days > 93) _scale = 'week';
    _report = _load();
  });

  @override
  void dispose() {
    _api.close();
    super.dispose();
  }

  Future<void> _chooseDates() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(today.year - 5),
      lastDate: today,
      initialDateRange: _dates,
    );
    if (!mounted || picked == null) return;
    if (_civilDay(picked.end).difference(_civilDay(picked.start)).inDays >
        731) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Choisissez une période de deux ans maximum.'),
        ),
      );
      return;
    }
    _change(() => _dates = picked);
  }

  Future<void> _csv(_Report report) async {
    setState(() => _exporting = true);
    try {
      final response = await http
          .get(
            Uri.parse(
              '${BrancardageApi.base}/api/activity/export.csv?${report.query}${report.previous != null ? '&compare=true' : ''}',
            ),
            headers: {'Authorization': 'Bearer ${widget.token}'},
          )
          .timeout(const Duration(seconds: 40));
      if (response.statusCode != 200) throw StateError('Export indisponible');
      await FileSaver.instance.saveFile(
        name: 'activite-brancardage_${_iso(_dates.start)}_${_iso(_dates.end)}',
        bytes: response.bodyBytes,
        ext: 'csv',
        mimeType: MimeType.custom,
        customMimeType: 'text/csv',
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Impossible de télécharger le CSV.')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  String _location(String? id) =>
      widget.places.where((p) => p['id'] == id).firstOrNull?['label']
          as String? ??
      'Toutes';

  void _print(_Report report) {
    final frame = html.IFrameElement()..title = 'Rapport d’activité';
    final style = frame.style;
    style.width = '0';
    style.height = '0';
    style.border = '0';
    final rows = _rows(report.data, 'series');
    final summary = report.summary;
    const escape = HtmlEscape();
    String x(String text) => escape.convert(text);
    final maxVolume = rows.fold<num>(1, (max, r) {
      final value = r['received'] as num? ?? 0;
      return value > max ? value : max;
    });
    final generated = DateTime.tryParse(
      report.data['generated_at'] as String? ?? '',
    );
    frame.srcdoc =
        '''
<!doctype html><html lang="fr"><meta charset="utf-8"><title>Activité de brancardage</title>
<style>
body{font:14px system-ui;margin:28px;color:#18304a}h1{font-size:26px}
table{width:100%;border-collapse:collapse}th,td{border-bottom:1px solid #ccd5de;padding:6px;text-align:left}
thead{display:table-header-group}tr{break-inside:avoid}.bar{background:#244d73;height:5px;print-color-adjust:exact}
</style>
<h1>Activité de brancardage</h1>
<p>Du ${x(_iso(_dates.start))} au ${x(_iso(_dates.end))} · Échelle : ${x(_scales[_scale]!)}</p>
<p>Origine : ${x(_location(_origin))} · Destination : ${x(_location(_destination))} · Type : ${x(_types[_type] ?? 'Tous')}</p>
<p>Rapport généré le ${x(generated?.toUtc().toIso8601String() ?? '—')} (UTC)</p>
<p>Reçues : ${x(_value(summary['received']))} · Accomplies : ${x(_value(summary['completed']))} · Ouvertes : ${x(_value(summary['open']))}</p>
<table><thead><tr><th>Période</th><th>Reçues</th><th>Accomplies</th><th>Médiane traitement</th></tr></thead><tbody>
${rows.map((row) {
          final value = row['received'] as num?;
          final width = value == null ? 0 : (100 * value / maxVolume).round();
          return '<tr><td>${x(row['period'] as String)}</td><td>${x(_value(value))}<div class="bar" style="width:$width%"></div></td><td>${x(_value(row['completed']))}</td><td>${x(_duration(row['median_minutes']))}</td></tr>';
        }).join()}
</tbody></table>
<h2>Flux par service</h2>
<p>Une demande à plusieurs destinations peut apparaître sur plusieurs lignes.</p>
<table><thead><tr><th>Vue</th><th>Service ou trajet</th><th>Reçues</th></tr></thead><tbody>
${_rows(report.data, 'flows').map((row) => '<tr><td>${x(_flowLabels[row['axis']] ?? '')}</td><td>${x(_flowLabel(row))}</td><td>${x(_value(row['received']))}</td></tr>').join()}
</tbody></table>
<h2>Par type de demande</h2>
<table><thead><tr><th>Type</th><th>Reçues</th><th>Accomplissement</th><th>Traitement moyen</th></tr></thead><tbody>
${_rows(report.data, 'types').map((row) => '<tr><td>${x(_types[row['kind']] ?? 'Type non renseigné')}</td><td>${x(_value(row['received']))}</td><td>${x(_rate(row))}</td><td>${x(_duration(row['average_minutes']))}</td></tr>').join()}
</tbody></table>
<p>Traitement moyen : ${x(_duration(summary['average_minutes']))} · Affectation : ${x(_duration(summary['assignment_minutes']))} · Médiane : ${x(_duration(summary['median_minutes']))} · P90 : ${x(_duration(summary['p90_minutes']))} · Délai total : ${x(_duration(summary['total_minutes']))} · Instruction : ${x(_duration(summary['instruction_minutes']))}</p>
${report.previous == null ? '' : '<h2>Période précédente</h2><p>${x(_dateLabel(_previousDates))} · Reçues : ${x(_value(report.previous!['summary']?['received']))} · Accomplies : ${x(_value(report.previous!['summary']?['completed']))}</p>'}
<p>Les résultats portent sur les demandes créées pendant la période. Charge ouverte mesurée à la génération. Les valeurs non publiables sont masquées par le serveur.</p>
<script>
window.addEventListener('afterprint', () => window.frameElement?.remove(), { once: true });
window.addEventListener('load', () => window.print(), { once: true });
</script></html>''';
    html.document.body?.append(frame);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_Report>(
    future: _report,
    builder: (context, snapshot) {
      final ready = snapshot.connectionState == ConnectionState.done;
      final report = ready ? snapshot.data : null;
      return Scaffold(
        appBar: AppBar(
          title: const Text('Activité de brancardage'),
          actions: [
            _export(report),
            SupportMenu(
              token: widget.token,
              area: 'activity',
              overflow: MediaQuery.sizeOf(context).width < 520,
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => ListView(
              padding: EdgeInsets.all(constraints.maxWidth < 720 ? 12 : 24),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1440),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _toolbar(constraints.maxWidth < 850),
                        const SizedBox(height: 16),
                        if (!ready)
                          const LinearProgressIndicator(
                            semanticsLabel: 'Chargement du rapport',
                          )
                        else if (snapshot.hasError)
                          ListTile(
                            leading: const Icon(Icons.info_outline),
                            title: Text(
                              snapshot.error is BrancardageFailure
                                  ? (snapshot.error! as BrancardageFailure)
                                        .message
                                  : 'Impossible de charger le rapport.',
                            ),
                            trailing: TextButton(
                              onPressed: () => _change(() {}),
                              child: const Text('Réessayer'),
                            ),
                          )
                        else if (report != null)
                          ..._results(report),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _export(_Report? report) => PopupMenuButton<String>(
    enabled: report != null && !_exporting,
    tooltip: 'Exporter',
    icon: const Icon(Icons.file_download_outlined),
    onSelected: (format) {
      if (report == null) return;
      if (format == 'csv') _csv(report);
      if (format == 'pdf') _print(report);
    },
    itemBuilder: (_) => [
      const PopupMenuItem(value: 'csv', child: Text('Télécharger le CSV')),
      if (kIsWeb)
        const PopupMenuItem(
          value: 'pdf',
          child: Text('Imprimer ou enregistrer en PDF'),
        ),
    ],
  );

  String _dateLabel(DateTimeRange range) {
    final date = DateFormat('dd/MM/yyyy');
    return '${date.format(range.start)} – ${date.format(range.end)}';
  }

  Widget _toolbar(bool compact) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Période · ${_dateLabel(_dates)}',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (compact)
            OutlinedButton.icon(
              onPressed: _chooseDates,
              icon: const Icon(Icons.date_range_outlined),
              label: const Text('Période'),
            )
          else ...[
            for (final preset in {
              1: 'Aujourd’hui',
              7: '7 derniers jours',
              30: '30 derniers jours',
            }.entries)
              ChoiceChip(
                label: Text(preset.value),
                selected: _dates == _recent(preset.key),
                onSelected: (_) => _change(() => _dates = _recent(preset.key)),
              ),
            TextButton(
              onPressed: _chooseDates,
              child: const Text('Dates personnalisées'),
            ),
          ],
          if (compact)
            OutlinedButton.icon(
              onPressed: _editFilters,
              icon: const Icon(Icons.tune),
              label: const Text('Filtres'),
            ),
          IconButton(
            tooltip: 'Actualiser',
            onPressed: () => _change(() {}),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      if (!compact) ...[
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            _select(
              'Départ',
              _origin,
              _locations,
              (v) => _change(() => _origin = v),
            ),
            _select(
              'Destination',
              _destination,
              _locations,
              (v) => _change(() => _destination = v),
            ),
            _select(
              'Type de demande',
              _type,
              _types,
              (v) => _change(() => _type = v),
            ),
          ],
        ),
      ],
      if (_origin != null || _destination != null || _type != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              if (_origin != null)
                InputChip(
                  label: Text('Départ · ${_location(_origin)}'),
                  onDeleted: () => _change(() => _origin = null),
                ),
              if (_destination != null)
                InputChip(
                  label: Text('Destination · ${_location(_destination)}'),
                  onDeleted: () => _change(() => _destination = null),
                ),
              if (_type != null)
                InputChip(
                  label: Text(_types[_type]!),
                  onDeleted: () => _change(() => _type = null),
                ),
              if (!compact)
                TextButton(
                  onPressed: () =>
                      _change(() => _origin = _destination = _type = null),
                  child: const Text('Réinitialiser les filtres'),
                ),
            ],
          ),
        ),
    ],
  );

  Future<void> _editFilters() async {
    var origin = _origin;
    var destination = _destination;
    var type = _type;
    final applied = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (context, update) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Filtres', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 16),
                _select(
                  'Départ',
                  origin,
                  _locations,
                  (v) => update(() => origin = v),
                ),
                const SizedBox(height: 12),
                _select(
                  'Destination',
                  destination,
                  _locations,
                  (v) => update(() => destination = v),
                ),
                const SizedBox(height: 12),
                _select(
                  'Type de demande',
                  type,
                  _types,
                  (v) => update(() => type = v),
                ),
                const SizedBox(height: 16),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: () =>
                          update(() => origin = destination = type = null),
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
    _change(() {
      _origin = origin;
      _destination = destination;
      _type = type;
    });
  }

  Map<String, String> get _locations => {
    for (final place in widget.places)
      place['id'] as String: place['label'] as String,
  };

  Widget _select(
    String label,
    String? value,
    Map<String, String> options,
    ValueChanged<String?> update,
  ) => SizedBox(
    width: 220,
    child: DropdownButtonFormField<String>(
      key: ValueKey((label, value)),
      initialValue: value ?? '',
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      items: [
        const DropdownMenuItem(value: '', child: Text('Tous')),
        for (final option in options.entries)
          DropdownMenuItem(
            value: option.key,
            child: Text(option.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) => update(v == '' ? null : v),
    ),
  );

  List<Widget> _results(_Report report) {
    final summary = report.summary;
    final previous = report.previous?['summary'] as Map<String, dynamic>?;
    return [
      if (summary.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Text('Aucune demande créée sur cette période.'),
        )
      else
        _metrics([
          (
            'Demandes reçues',
            _value(summary['received']),
            _difference(summary, previous, 'received'),
          ),
          ('Demandes accomplies', _value(summary['completed']), _rate(summary)),
          (
            'Encore ouvertes',
            _value(summary['open']),
            'À la génération du rapport',
          ),
          (
            'Traitement moyen',
            _duration(summary['average_minutes']),
            'De l’affectation à la clôture',
          ),
        ]),
      const SizedBox(height: 16),
      _section('Évolution de l’activité', [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final scale in _scales.entries)
              ChoiceChip(
                label: Text(scale.value),
                selected: _scale == scale.key,
                onSelected:
                    scale.key == 'hour' && _days > 7 ||
                        scale.key == 'day' && _days > 93
                    ? null
                    : (_) => _change(() => _scale = scale.key),
              ),
          ],
        ),
        const SizedBox(height: 8),
        FilterChip(
          label: const Text('Comparer à la période précédente'),
          selected: _compare,
          onSelected: (v) => _change(() => _compare = v),
        ),
        if (previous != null) ...[
          const SizedBox(height: 6),
          Text('Période précédente · ${_dateLabel(_previousDates)}'),
          Text(
            'Reçues : ${_value(previous['received'])} · Accomplies : ${_value(previous['completed'])}',
          ),
        ],
        const SizedBox(height: 12),
        _ActivityChart(
          key: ValueKey(report.query),
          rows: _chartRows(report),
          scale: _scale,
        ),
      ]),
      const SizedBox(height: 16),
      LayoutBuilder(
        builder: (context, size) {
          final flows = _flows(report);
          final types = _typesSection(report);
          return size.maxWidth >= 940
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: flows),
                    const SizedBox(width: 16),
                    Expanded(child: types),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [flows, const SizedBox(height: 16), types],
                );
        },
      ),
      if (summary.isNotEmpty) ...[
        const SizedBox(height: 16),
        _section('Délais détaillés', [
          _metrics([
            (
              'Affectation moyenne',
              _duration(summary['assignment_minutes']),
              'De la création à la première affectation',
            ),
            (
              'Traitement médian',
              _duration(summary['median_minutes']),
              'La moitié des demandes accomplies sont traitées dans ce délai',
            ),
            (
              'Délai de traitement à 90 %',
              _duration(summary['p90_minutes']),
              'Neuf demandes accomplies sur dix sont traitées dans ce délai',
            ),
            (
              'Délai total moyen',
              _duration(summary['total_minutes']),
              'De la création à la clôture',
            ),
            (
              'Attente d’instruction moyenne',
              _duration(summary['instruction_minutes']),
              'Temps cumulé dans cet état',
            ),
          ]),
        ]),
      ],
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Text(
          'Le rapport suit les demandes créées pendant la période. Les valeurs masquées restent confidentielles dans les graphiques et les exports.',
        ),
      ),
    ];
  }

  String? _difference(
    Map<String, dynamic> current,
    Map<String, dynamic>? previous,
    String key,
  ) {
    final a = current[key];
    final b = previous?[key];
    if (a is! num || b is! num) return null;
    final delta = a - b;
    return '${delta > 0 ? '+' : ''}$delta vs période précédente';
  }

  Widget _metrics(List<(String, String, String?)> metrics) => LayoutBuilder(
    builder: (context, size) {
      final columns = size.maxWidth >= 920
          ? 4
          : size.maxWidth >= 345
          ? 2
          : 1;
      final width = (size.maxWidth - 10 * (columns - 1)) / columns;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final (label, value, detail) in metrics)
            SizedBox(
              width: width,
              child: _section(label, [
                Text(value, style: Theme.of(context).textTheme.headlineSmall),
                if (detail != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(detail),
                  ),
              ]),
            ),
        ],
      );
    },
  );

  Widget _section(String title, List<Widget> children) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }

  (String?, String?) _flowPlaces(Map<String, dynamic> row) =>
      (row['departure'] as String?, row['arrival'] as String?);

  String _flowLabel(Map<String, dynamic> row) {
    final (departure, arrival) = _flowPlaces(row);
    return switch (row['axis']) {
      'origins' => _serviceLabel(departure),
      'destinations' => _serviceLabel(arrival),
      _ => '${_serviceLabel(departure)} → ${_serviceLabel(arrival)}',
    };
  }

  String _serviceLabel(String? id) => _locations[id] ?? 'Service non renseigné';

  Widget _flows(_Report report) {
    final rows = _rows(
      report.data,
      'flows',
    ).where((r) => r['axis'] == _flowAxis);
    return _section('Flux par service', [
      Wrap(
        spacing: 8,
        children: [
          for (final entry in _flowLabels.entries)
            ChoiceChip(
              label: Text(entry.value),
              selected: _flowAxis == entry.key,
              onSelected: (_) => setState(() => _flowAxis = entry.key),
            ),
        ],
      ),
      if (_flowAxis != 'origins')
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'Une demande à plusieurs destinations peut figurer sur plusieurs lignes. Elle compte une fois dans le total.',
          ),
        ),
      if (rows.isEmpty) const Text('Aucun flux pour ces critères.'),
      for (final row in rows)
        Builder(
          builder: (context) {
            final (departure, arrival) = _flowPlaces(row);
            final canFilter =
                (departure == null || _locations.containsKey(departure)) &&
                (arrival == null || _locations.containsKey(arrival));
            return ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(_flowLabel(row)),
              trailing: Text(_value(row['received'])),
              onTap: canFilter
                  ? () => _change(() {
                      if (departure != null) _origin = departure;
                      if (arrival != null) _destination = arrival;
                    })
                  : null,
            );
          },
        ),
    ]);
  }

  Widget _typesSection(_Report report) {
    final rows = _rows(report.data, 'types');
    return _section('Par type de demande', [
      if (rows.isEmpty) const Text('Aucune demande pour ces critères.'),
      for (final row in rows)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(_types[row['kind']] ?? 'Type non renseigné'),
          subtitle: Text(
            'Accomplissement : ${_rate(row)} · Traitement : ${_duration(row['average_minutes'])}',
          ),
          trailing: Text(_value(row['received'])),
          onTap: _types.containsKey(row['kind'])
              ? () => _change(() => _type = row['kind'] as String)
              : null,
        ),
    ]);
  }

  List<Map<String, dynamic>> _chartRows(_Report report) {
    final existing = {
      for (final row in _rows(report.data, 'series')) row['period']: row,
    };
    final periods = <Map<String, dynamic>>[];
    final start = _dates.start;
    final end = DateTime.utc(
      _dates.end.year,
      _dates.end.month,
      _dates.end.day,
      23,
    );
    var cursor = switch (_scale) {
      'year' => DateTime.utc(start.year),
      'month' => DateTime.utc(start.year, start.month),
      'week' => DateTime.utc(
        start.year,
        start.month,
        start.day - start.weekday + 1,
      ),
      _ => DateTime.utc(start.year, start.month, start.day),
    };
    final format = DateFormat('yyyy-MM-dd HH:mm');
    while (!cursor.isAfter(end)) {
      final key = format.format(cursor);
      periods.add(
        existing[key] ?? {'period': key, 'received': 0, 'completed': 0},
      );
      cursor = switch (_scale) {
        'year' => DateTime.utc(cursor.year + 1),
        'month' => DateTime.utc(cursor.year, cursor.month + 1),
        'week' => cursor.add(const Duration(days: 7)),
        'hour' => cursor.add(const Duration(hours: 1)),
        _ => cursor.add(const Duration(days: 1)),
      };
    }
    return periods;
  }
}

class _ActivityChart extends StatefulWidget {
  const _ActivityChart({super.key, required this.rows, required this.scale});
  final List<Map<String, dynamic>> rows;
  final String scale;

  @override
  State<_ActivityChart> createState() => _ActivityChartState();
}

class _ActivityChartState extends State<_ActivityChart> {
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final max = widget.rows.fold<num>(1, (m, r) {
      final received = r['received'] as num? ?? 0;
      final completed = r['completed'] as num? ?? 0;
      return [m, received, completed].reduce((a, b) => a > b ? a : b);
    });
    String label(Map<String, dynamic> row) {
      final date = DateTime.parse(row['period'] as String);
      return DateFormat(switch (widget.scale) {
        'year' => 'yyyy',
        'month' => 'MM/yyyy',
        'hour' => 'dd/MM HH:mm',
        _ => 'dd/MM',
      }).format(date);
    }

    String detail(Map<String, dynamic> row) =>
        '${row['period']} · Reçues : ${_value(row['received'])} · Accomplies : ${_value(row['completed'])}';
    Widget legend(Color color, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.square, color: color, size: 12),
        const SizedBox(width: 4),
        Text(text),
      ],
    );
    Widget bar(Object? value, Color color) {
      return value is num
          ? Container(
              width: 10,
              height: value == 0
                  ? 1
                  : (130 * value / max).clamp(2, 130).toDouble(),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(2),
              ),
            )
          : Text('–', style: TextStyle(color: colors.onSurfaceVariant));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 16,
          children: [
            legend(colors.primary, 'Reçues'),
            legend(colors.tertiary, 'Accomplies'),
            const Text('– Valeur masquée'),
          ],
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, size) {
            final width = (size.maxWidth / widget.rows.length)
                .clamp(54, 140)
                .toDouble();
            return SizedBox(
              height: 170,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemExtent: width,
                itemCount: widget.rows.length,
                itemBuilder: (context, index) {
                  final row = widget.rows[index];
                  return Tooltip(
                    message: detail(row),
                    excludeFromSemantics: true,
                    child: Semantics(
                      button: true,
                      label: detail(row),
                      selected: _selected == index,
                      child: InkWell(
                        onTap: () => setState(() => _selected = index),
                        onFocusChange: (focused) {
                          if (focused) setState(() => _selected = index);
                        },
                        child: ExcludeSemantics(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  bar(row['received'], colors.primary),
                                  const SizedBox(width: 4),
                                  bar(row['completed'], colors.tertiary),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                label(row),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
        if (_selected != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(detail(widget.rows[_selected!])),
          ),
      ],
    );
  }
}

class _Report {
  const _Report(this.query, this.data, this.previous);
  final String query;
  final Map<String, dynamic> data;
  final Map<String, dynamic>? previous;

  Map<String, dynamic> get summary =>
      data['summary'] as Map<String, dynamic>? ?? const {};
}

List<Map<String, dynamic>> _rows(Map<String, dynamic> data, String key) =>
    (data[key] as List? ?? const []).cast<Map<String, dynamic>>();
String _value(Object? value) => value?.toString() ?? 'Masquée';
String _duration(Object? value) =>
    value is num ? '${value.round()} min' : 'Masquée';

String _rate(Map<String, dynamic> row) {
  final received = row['received'] as num?;
  final completed = row['completed'] as num?;
  return received != null && completed != null && received > 0
      ? '${(100 * completed / received).toStringAsFixed(1)} % des $received reçues'
      : 'Masquée';
}
