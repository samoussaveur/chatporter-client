import 'dart:async';

import 'package:flutter/material.dart';

import 'professional_filters.dart';
import '../brancardage/brancardage_api.dart';

class StaffDirectoryPage extends StatefulWidget {
  const StaffDirectoryPage({super.key, required this.token, this.session});

  final StaffDirectorySession? session;

  final String token;

  @override
  State<StaffDirectoryPage> createState() => _StaffDirectoryPageState();
}

/// Retains the list context while the user visits a discussion or profile.
class StaffDirectorySession {
  String? _token;
  String _query = '';
  String? _job, _service;
  int _offset = 0;
  double _scrollOffset = 0;
  final _history = <int>[];

  void _useAccount(String token) {
    if (_token == token) return;
    _token = token;
    _query = '';
    _job = _service = null;
    _offset = 0;
    _scrollOffset = 0;
    _history.clear();
  }
}

class _StaffDirectoryPageState extends State<StaffDirectoryPage> {
  late final _api = BrancardageApi(widget.token);
  late Future<Map<String, dynamic>> _page = _fetch();
  late final _session = (widget.session ?? StaffDirectorySession())
    .._useAccount(widget.token);
  late final _search = TextEditingController(text: _session._query);
  late final ScrollController _scroll = ScrollController(
    initialScrollOffset: _session._scrollOffset,
    keepScrollOffset: false,
    onAttach: (position) {
      final offset = _session._scrollOffset;
      if (position.pixels != offset) position.correctPixels(offset);
    },
  )..addListener(() => _session._scrollOffset = _scroll.offset);
  late final _catalog = _api.call('professional-catalog');
  Timer? _searchDelay;

  void _resetPage() {
    _session._offset = 0;
    _session._history.clear();
    _loadPage();
  }

  void _loadPage() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _session._scrollOffset = 0;
    _page = _fetch();
  }

  void _searchFor(String value) {
    _searchDelay?.cancel();
    final query = value.trim();
    if (query == _session._query) return;
    setState(() {
      _session._query = query;
      _resetPage();
    });
  }

  Future<Map<String, dynamic>> _fetch() {
    final session = _session;
    final query = Uri(
      queryParameters: {
        'q': session._query,
        'offset': '${session._offset}',
        if (session._job case final job?) 'job': job,
        if (session._service case final service?) 'service': service,
      },
    ).query;
    return _api.call('staff?$query');
  }

  @override
  void dispose() {
    _searchDelay?.cancel();
    _search.dispose();
    _scroll.dispose();
    _api.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Annuaire de l’établissement')),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: 'Rechercher un nom ou un prénom',
              ),
              onChanged: (value) {
                _searchDelay?.cancel();
                _searchDelay = Timer(
                  const Duration(milliseconds: 300),
                  () => _searchFor(value),
                );
              },
              onSubmitted: _searchFor,
            ),
          ),
          FutureBuilder<Map<String, dynamic>>(
            future: _catalog,
            builder: (context, snapshot) => snapshot.hasData
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: ProfessionalFilters(
                      catalog: snapshot.requireData,
                      job: _session._job,
                      service: _session._service,
                      onJob: (value) => setState(() {
                        _session._job = value;
                        _resetPage();
                      }),
                      onService: (value) => setState(() {
                        _session._service = value;
                        _resetPage();
                      }),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          Expanded(
            child: FutureBuilder<Map<String, dynamic>>(
              future: _page,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  final error = snapshot.error;
                  return Center(
                    child: Text(
                      error is BrancardageFailure
                          ? error.message
                          : 'Annuaire indisponible.',
                    ),
                  );
                }
                final data = snapshot.requireData;
                final entries = (data['users'] as List)
                    .cast<Map<String, dynamic>>();
                final next = data['next_offset'] as int?;
                return Column(
                  children: [
                    Expanded(
                      child: ListView(
                        controller: _scroll,
                        children: [
                          if (entries.isEmpty)
                            const ListTile(
                              title: Text('Aucun compte sur cette page'),
                            ),
                          for (final entry in entries)
                            ListTile(
                              leading: const Icon(Icons.person_outline),
                              title: Text(
                                entry['name'] as String,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                professionalLine(
                                      entry['professional_profile'],
                                    ) ??
                                    entry['id'] as String,
                              ),
                              trailing: const Icon(Icons.chat_bubble_outline),
                              onTap: () => Navigator.pop(context, entry),
                            ),
                        ],
                      ),
                    ),
                    OverflowBar(
                      children: [
                        TextButton(
                          onPressed: _session._history.isEmpty
                              ? null
                              : () => setState(() {
                                  _session._offset = _session._history
                                      .removeLast();
                                  _loadPage();
                                }),
                          child: const Text('Précédent'),
                        ),
                        TextButton(
                          onPressed: next == null
                              ? null
                              : () => setState(() {
                                  _session._history.add(_session._offset);
                                  _session._offset = next;
                                  _loadPage();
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
  );
}
