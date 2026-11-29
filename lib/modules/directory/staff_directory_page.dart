import 'package:flutter/material.dart';

import '../brancardage/brancardage_api.dart';

class StaffDirectoryPage extends StatefulWidget {
  const StaffDirectoryPage({super.key, required this.token});

  final String token;

  @override
  State<StaffDirectoryPage> createState() => _StaffDirectoryPageState();
}

class _StaffDirectoryPageState extends State<StaffDirectoryPage> {
  late final _api = BrancardageApi(widget.token);
  late Future<Map<String, dynamic>> _page = _fetch();
  final _history = <int>[];
  int _offset = 0;
  String _query = '';

  Future<Map<String, dynamic>> _fetch() =>
      _api.call('staff?q=${Uri.encodeQueryComponent(_query)}&offset=$_offset');

  @override
  void dispose() {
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
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: 'Rechercher par nom ou identifiant',
              ),
              onSubmitted: (value) => setState(() {
                _query = value.trim();
                _offset = 0;
                _history.clear();
                _page = _fetch();
              }),
            ),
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
                        children: [
                          if (entries.isEmpty)
                            const ListTile(
                              title: Text('Aucun compte sur cette page'),
                            ),
                          for (final entry in entries)
                            ListTile(
                              leading: const Icon(Icons.person_outline),
                              title: Text(entry['name'] as String),
                              subtitle: Text(entry['id'] as String),
                              trailing: const Icon(Icons.chat_bubble_outline),
                              onTap: () => Navigator.pop(context, entry),
                            ),
                        ],
                      ),
                    ),
                    OverflowBar(
                      children: [
                        TextButton(
                          onPressed: _history.isEmpty
                              ? null
                              : () => setState(() {
                                  _offset = _history.removeLast();
                                  _page = _fetch();
                                }),
                          child: const Text('Précédent'),
                        ),
                        TextButton(
                          onPressed: next == null
                              ? null
                              : () => setState(() {
                                  _history.add(_offset);
                                  _offset = next;
                                  _page = _fetch();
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
