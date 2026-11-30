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
  int get _days =>
      DateTime.utc(_dates.end.year, _dates.end.month, _dates.end.day)
          .difference(
            DateTime.utc(
              _dates.start.year,
              _dates.start.month,
              _dates.start.day,
            ),
          )
          .inDays +
      1;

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

  Future<_Report> _load() async {
    final dates = _dates;
    final previousEnd = DateTime(
      dates.start.year,
      dates.start.month,
      dates.start.day - 1,
    );
    final previousStart = DateTime(
      dates.start.year,
      dates.start.month,
      dates.start.day - _days,
    );
    final query = _query(dates);
    final previousQuery = _query(
      DateTimeRange(start: previousStart, end: previousEnd),
    );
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
    if (mounted && picked != null) _change(() => _dates = picked);
  }

  Future<void> _csv(_Report report) async {
    setState(() => _exporting = true);
    try {
      final response = await http
          .get(
            Uri.parse(
              '${BrancardageApi.base}/api/activity/export.csv?${report.query}',
            ),
            headers: {'Authorization': 'Bearer ${widget.token}'},
          )
          .timeout(const Duration(seconds: 20));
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
<p>Les résultats portent sur les demandes créées pendant la période. Charge ouverte mesurée à la génération. Les valeurs non publiables sont masquées par le serveur.</p>
<script>
window.addEventListener('afterprint', () => window.frameElement?.remove(), { once: true });
window.addEventListener('load', () => window.print(), { once: true });
</script></html>''';
    html.document.body?.append(frame);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Activité de brancardage')),
    body: SafeArea(
      child: FutureBuilder<_Report>(
        future: _report,
        builder: (context, snapshot) {
          final ready =
              snapshot.connectionState == ConnectionState.done &&
              snapshot.hasData;
          final report = ready ? snapshot.data : null;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1440),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _filters(report),
                      const SizedBox(height: 16),
                      if (!ready && !snapshot.hasError)
                        const LinearProgressIndicator()
                      else if (snapshot.hasError)
                        Card(
                          child: ListTile(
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
                          ),
                        )
                      else
                        ..._results(report!),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );

  Widget _filters(_Report? report) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Filtres', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in {
                1: 'Aujourd’hui',
                7: '7 derniers jours',
                30: '30 derniers jours',
              }.entries)
                OutlinedButton(
                  onPressed: () => _change(() => _dates = _recent(preset.key)),
                  child: Text(preset.value),
                ),
              OutlinedButton.icon(
                onPressed: _chooseDates,
                icon: const Icon(Icons.date_range_outlined),
                label: Text(
                  '${DateFormat('dd/MM/yyyy').format(_dates.start)} – ${DateFormat('dd/MM/yyyy').format(_dates.end)}',
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _select('Origine', _origin, _locations, (v) => _origin = v),
              _select(
                'Destination',
                _destination,
                _locations,
                (v) => _destination = v,
              ),
              _select('Type', _type, _types, (v) => _type = v),
              _select(
                'Échelle',
                _scale,
                _scales,
                (v) => _scale = v ?? 'day',
                allowAll: false,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilterChip(
                label: const Text('Comparer à la période précédente'),
                selected: _compare,
                onSelected: (value) => _change(() => _compare = value),
              ),
              TextButton.icon(
                onPressed: () => _change(() {}),
                icon: const Icon(Icons.refresh),
                label: const Text('Actualiser'),
              ),
              TextButton(
                onPressed: () => _change(() {
                  _dates = _recent(7);
                  _origin = _destination = _type = null;
                  _scale = 'day';
                  _compare = false;
                }),
                child: const Text('Réinitialiser'),
              ),
              PopupMenuButton<String>(
                enabled: report != null && !_exporting,
                tooltip: 'Exporter',
                onSelected: (format) {
                  if (format == 'csv') _csv(report!);
                  if (format == 'pdf') _print(report!);
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'csv',
                    child: Text('Télécharger le CSV'),
                  ),
                  if (kIsWeb)
                    const PopupMenuItem(
                      value: 'pdf',
                      child: Text('Imprimer ou enregistrer en PDF'),
                    ),
                ],
                child: const Padding(
                  padding: EdgeInsets.all(10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.file_download_outlined),
                      SizedBox(width: 6),
                      Text('Exporter'),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Map<String, String> get _locations => {
    for (final place in widget.places)
      place['id'] as String: place['label'] as String,
  };

  Widget _select(
    String label,
    String? value,
    Map<String, String> options,
    ValueChanged<String?> update, {
    bool allowAll = true,
  }) => SizedBox(
    width: 245,
    child: DropdownButtonFormField<String>(
      key: ValueKey((label, value)),
      initialValue: value ?? '',
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      items: [
        if (allowAll) const DropdownMenuItem(value: '', child: Text('Tous')),
        for (final option in options.entries)
          DropdownMenuItem(
            value: option.key,
            child: Text(option.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) => _change(() => update(v == '' ? null : v)),
    ),
  );

  List<Widget> _results(_Report report) {
    final s = report.summary;
    final received = s['received'] as num?;
    final completed = s['completed'] as num?;
    final rate = _rate(s);
    final previous = report.previous?['summary'] as Map<String, dynamic>?;
    final currentValue = s['received'] as num?;
    final previousValue = previous?['received'] as num?;
    final trend = currentValue == null || previousValue == null
        ? null
        : currentValue - previousValue;
    return [
      if (s.isEmpty)
        const Card(
          child: ListTile(title: Text('Aucune demande sur cette période.')),
        )
      else ...[
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _metric(
              'Demandes reçues',
              _value(received),
              detail: trend == null
                  ? null
                  : 'Période précédente : $previousValue',
            ),
            _metric('Demandes accomplies', _value(completed)),
            _metric(
              'Charge ouverte',
              _value(s['open']),
              detail: 'Mesurée à la génération',
            ),
            _metric(
              'Taux de traitement',
              rate,
              detail: 'Cohorte de demandes créées',
            ),
            _metric('Affectation moyenne', _duration(s['assignment_minutes'])),
            _metric('Traitement moyen', _duration(s['average_minutes'])),
            _metric('Traitement médian', _duration(s['median_minutes'])),
            _metric('90ᵉ percentile', _duration(s['p90_minutes'])),
            _metric('Délai total moyen', _duration(s['total_minutes'])),
            _metric(
              'Attente d’instruction moyenne',
              _duration(s['instruction_minutes']),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _chart('Activité par période', _rows(report.data, 'series'), 'period'),
        _chart('Répartition par type', _rows(report.data, 'types'), 'kind'),
      ],
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Text(
          'Les demandes accomplies sont comptées parmi celles créées dans la période sélectionnée. Les valeurs non publiables sont masquées pour protéger la confidentialité.',
        ),
      ),
    ];
  }

  Widget _metric(String title, String value, {String? detail}) => SizedBox(
    width: 235,
    child: Card(
      child: ListTile(
        title: Text(title),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, style: Theme.of(context).textTheme.titleLarge),
            if (detail != null) Text(detail),
          ],
        ),
      ),
    ),
  );

  Widget _chart(String title, List<Map<String, dynamic>> rows, String field) {
    if (rows.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final max = rows.fold<num>(1, (max, row) {
      final value = row['received'] as num? ?? 0;
      return value > max ? value : max;
    });
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: theme.textTheme.titleLarge),
            const Text('Demandes reçues et accomplies'),
            const SizedBox(height: 10),
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _types[row[field]] ?? row[field].toString(),
                      style: theme.textTheme.titleSmall,
                    ),
                    _bar(
                      'Reçues',
                      row['received'],
                      max,
                      theme.colorScheme.primary,
                    ),
                    _bar(
                      'Accomplies',
                      row['completed'],
                      max,
                      theme.colorScheme.tertiary,
                    ),
                    if (field == 'kind')
                      Text(
                        'Taux : ${_rate(row)} · Moyenne : ${_duration(row['average_minutes'])} · Médiane : ${_duration(row['median_minutes'])} · P90 : ${_duration(row['p90_minutes'])}',
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _bar(String label, Object? amount, num maximum, Color color) =>
      Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(
          children: [
            SizedBox(width: 86, child: Text(label)),
            Expanded(
              child: amount is num
                  ? LinearProgressIndicator(
                      value: (amount / maximum).clamp(0.0, 1.0),
                      color: color,
                      minHeight: 7,
                    )
                  : const SizedBox.shrink(),
            ),
            const SizedBox(width: 8),
            Text(_value(amount)),
          ],
        ),
      );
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
String _value(Object? value) => value?.toString() ?? 'Non publiable';
String _duration(Object? value) =>
    value is num ? '${value.round()} min' : 'Non publiable';

String _rate(Map<String, dynamic> row) {
  final received = row['received'] as num?;
  final completed = row['completed'] as num?;
  return received != null && completed != null && received > 0
      ? '${(100 * completed / received).toStringAsFixed(1)} % ($completed / $received)'
      : 'Non publiable';
}
