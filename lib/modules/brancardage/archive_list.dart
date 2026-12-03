import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'brancardage_api.dart';

class ArchiveList extends StatefulWidget {
  const ArchiveList({
    super.key,
    required this.api,
    required this.query,
    required this.requestTile,
    this.personal = false,
    this.filters = const {},
    this.scrollKey,
    this.beforeArchives = const [],
  });

  final BrancardageApi api;
  final String query;
  final bool personal;
  final Map<String, String> filters;
  final Key? scrollKey;
  final List<Widget> beforeArchives;
  final Widget Function(Map<String, dynamic>) requestTile;

  @override
  State<ArchiveList> createState() => _ArchiveListState();
}

class _ArchiveListState extends State<ArchiveList> {
  static const _preference = 'chatporter.archiveGrouping';
  static const _modes = {
    'day': 'Jour',
    'week': 'Semaine',
    'month': 'Mois',
    'year': 'Année',
    'flat': 'Liste simple',
  };

  String? _mode;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    String? value;
    try {
      value = await SharedPreferencesAsync().getString(_preference);
    } catch (_) {
      // The list remains usable if browser storage is unavailable.
    }
    if (mounted) {
      setState(() => _mode = _modes.containsKey(value) ? value : 'day');
    }
  }

  Future<void> _change(String mode) async {
    setState(() => _mode = mode);
    try {
      await SharedPreferencesAsync().setString(_preference, mode);
    } catch (_) {
      // The current view still applies for this session.
    }
  }

  Future<Map<String, dynamic>> _load(
    String mode,
    int offset, [
    String? period,
  ]) {
    final query = Uri(
      queryParameters: {
        ...widget.filters,
        'group': mode,
        'q': widget.query,
        'offset': offset.toString(),
        if (widget.personal) 'mine': 'true',
        if (period != null) 'period': period,
      },
    ).query;
    return widget.api.call('archives?$query');
  }

  String _label(String mode, String period) {
    final date = DateTime.parse(period);
    final locale = Localizations.localeOf(context).toLanguageTag();
    return switch (mode) {
      'week' =>
        '${DateFormat.yMMMd(locale).format(date)} – '
            '${DateFormat.yMMMd(locale).format(DateTime(date.year, date.month, date.day + 6))}',
      'month' => DateFormat.yMMMM(locale).format(date),
      'year' => DateFormat.y(locale).format(date),
      _ => DateFormat.yMMMMEEEEd(locale).format(date),
    };
  }

  @override
  Widget build(BuildContext context) {
    final mode = _mode;
    if (mode == null) return const Center(child: CircularProgressIndicator());
    final grouping = Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Row(
        children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: mode,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Regrouper par',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final entry in _modes.entries)
                  DropdownMenuItem(value: entry.key, child: Text(entry.value)),
              ],
              onChanged: (value) {
                if (value != null) _change(value);
              },
            ),
          ),
          IconButton(
            tooltip: 'Actualiser les archives',
            onPressed: () => setState(() => _revision++),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
    );
    final results = _ArchivePage(
      key: ValueKey((
        mode,
        widget.query,
        _revision,
        Uri(queryParameters: widget.filters).query,
      )),
      field: mode == 'flat' ? 'items' : 'groups',
      showTotal: true,
      load: (offset) => _load(mode, offset),
      itemBuilder: (context, item, index) {
        if (mode == 'flat') return widget.requestTile(item);
        final period = item['period'] as String;
        return ExpansionTile(
          key: ValueKey(period),
          title: Text(_label(mode, period)),
          subtitle: Text("${item['count']} demande(s)"),
          initiallyExpanded: index == 0,
          children: [
            _ArchivePage(
              field: 'items',
              load: (offset) => _load(mode, offset, period),
              itemBuilder: (_, request, _) => widget.requestTile(request),
            ),
          ],
        );
      },
    );
    if (widget.beforeArchives.isEmpty) {
      return Column(
        children: [
          grouping,
          Expanded(
            child: ListView(key: widget.scrollKey, children: [results]),
          ),
        ],
      );
    }
    return ListView(
      key: widget.scrollKey,
      children: [
        ...widget.beforeArchives,
        const ListTile(title: Text('Archives')),
        grouping,
        results,
      ],
    );
  }
}

class _ArchivePage extends StatefulWidget {
  const _ArchivePage({
    super.key,
    required this.field,
    required this.load,
    required this.itemBuilder,
    this.showTotal = false,
  });

  final String field;
  final bool showTotal;
  final Future<Map<String, dynamic>> Function(int offset) load;
  final Widget Function(BuildContext, Map<String, dynamic>, int) itemBuilder;

  @override
  State<_ArchivePage> createState() => _ArchivePageState();
}

class _ArchivePageState extends State<_ArchivePage> {
  final _items = <Map<String, dynamic>>[];
  bool _more = true, _loading = false;
  String? _error;
  int? _total;

  @override
  void initState() {
    super.initState();
    _next();
  }

  Future<void> _next() async {
    if (_loading || !_more) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await widget.load(_items.length);
      if (!mounted) return;
      setState(() {
        _items.addAll(
          (page[widget.field] as List).cast<Map<String, dynamic>>(),
        );
        _more = page['more'] == true;
        _total ??= (page['total'] as num?)?.toInt();
      });
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is BrancardageFailure
              ? error.message
              : 'Archives indisponibles.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (widget.showTotal && _total != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text('$_total archive${_total == 1 ? '' : 's'}'),
        ),
      for (var i = 0; i < _items.length; i++)
        widget.itemBuilder(context, _items[i], i),
      if (_loading)
        const Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: CircularProgressIndicator()),
        ),
      if (_error != null) ...[
        Padding(padding: const EdgeInsets.all(16), child: Text(_error!)),
        TextButton(onPressed: _next, child: const Text('Réessayer')),
      ] else if (!_loading && _more)
        TextButton(onPressed: _next, child: const Text('Afficher la suite'))
      else if (!_loading && _items.isEmpty)
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('Aucune demande archivée pour cette recherche.'),
        ),
    ],
  );
}
