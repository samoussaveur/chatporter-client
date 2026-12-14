import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'support_api.dart';
import 'support_user_detail.dart';
import 'support_user_form.dart';

class SupportUserPage extends StatefulWidget {
  const SupportUserPage({
    super.key,
    this.token,
    this.administrationAction,
    this.api,
  });

  final String? token;
  final Widget? administrationAction;
  final SupportApi? api;

  @override
  State<SupportUserPage> createState() => _SupportUserPageState();
}

class _SupportUserPageState extends State<SupportUserPage> {
  late final _api = widget.api ?? SupportApi(widget.token);
  bool get _guest => widget.token?.isNotEmpty != true;
  Future<Map<String, dynamic>>? _tickets;
  bool _archives = false;
  String? _selected;
  int _offset = 0;

  @override
  void initState() {
    super.initState();
    if (!_guest) _tickets = _loadTickets();
  }

  @override
  void dispose() {
    if (widget.api == null) _api.close();
    super.dispose();
  }

  Future<Map<String, dynamic>> _loadTickets() => _api.call(
    'support/tickets',
    query: {
      'scope': 'mine',
      'state': _archives ? 'archived' : 'active',
      'offset': '$_offset',
    },
  );

  void _reload() => setState(() {
    _tickets = _loadTickets();
  });

  Future<void> _create() async {
    final submission = await Navigator.of(context).push<SupportSubmission>(
      MaterialPageRoute(
        builder: (_) => SupportUserForm(api: _api, guest: _guest),
      ),
    );
    if (!mounted || submission == null) return;

    final reference = submission.ticket['reference'] as String;
    final code = submission.code;
    if (code != null) {
      final follow = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _GuestReceipt(reference: reference, code: code),
      );
      if (!mounted || follow != true) return;
      await _openGuestDetail(reference, code);
      return;
    }

    setState(() {
      _archives = false;
      _offset = 0;
      _tickets = _loadTickets();
    });
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Ticket $reference enregistré.')));
      _openTicket(submission.ticket['id'] as String);
    }
  }

  Future<void> _follow() async {
    final access = await Navigator.of(context).push<_GuestAccess>(
      MaterialPageRoute(builder: (_) => _FollowTicketPage(api: _api)),
    );
    if (!mounted || access == null) return;
    await _openGuestDetail(
      access.reference,
      access.code,
      initial: access.detail,
    );
  }

  Future<void> _openGuestDetail(
    String reference,
    String code, {
    Map<String, dynamic>? initial,
  }) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text('Ticket $reference')),
        body: SupportUserDetail(
          api: _api,
          reference: reference,
          code: code,
          initial: initial,
        ),
      ),
    ),
  );

  void _openTicket(String id) {
    if (MediaQuery.sizeOf(context).width >= 920) {
      setState(() => _selected = id);
      return;
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Détail du ticket')),
          body: SupportUserDetail(api: _api, id: id, onChanged: _reload),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Centre de support et de signalement'),
      actions: _guest
          ? const []
          : [
              if (widget.administrationAction != null)
                widget.administrationAction!,
              IconButton(
                tooltip: 'Actualiser les tickets',
                onPressed: _reload,
                icon: const Icon(Icons.refresh),
              ),
            ],
    ),
    body: SafeArea(
      child: _guest
          ? _GuestLanding(onCreate: _create, onFollow: _follow)
          : LayoutBuilder(
              builder: (context, constraints) {
                final list = _ticketList(context);
                if (constraints.maxWidth < 920) return list;

                final selected = _selected;
                return Row(
                  children: [
                    SizedBox(width: 350, child: list),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: selected == null
                          ? const Center(
                              child: Text(
                                'Sélectionnez un ticket pour consulter les échanges.',
                                textAlign: TextAlign.center,
                              ),
                            )
                          : Column(
                              children: [
                                Align(
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: IconButton(
                                    tooltip: 'Fermer le détail du ticket',
                                    onPressed: () =>
                                        setState(() => _selected = null),
                                    icon: const Icon(Icons.close),
                                  ),
                                ),
                                Expanded(
                                  child: SupportUserDetail(
                                    key: ValueKey(selected),
                                    api: _api,
                                    id: selected,
                                    onChanged: _reload,
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ],
                );
              },
            ),
    ),
  );

  Widget _ticketList(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Text('Mes tickets', style: Theme.of(context).textTheme.titleLarge),
            FilledButton.icon(
              onPressed: _create,
              icon: const Icon(Icons.add),
              label: const Text('Nouveau ticket'),
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: Wrap(
          spacing: 8,
          children: [
            for (final (label, archived) in [
              ('Actifs', false),
              ('Archivés', true),
            ])
              ChoiceChip(
                label: Text(label),
                selected: _archives == archived,
                onSelected: (selected) {
                  if (!selected || _archives == archived) return;
                  setState(() {
                    _archives = archived;
                    _selected = null;
                    _offset = 0;
                    _tickets = _loadTickets();
                  });
                },
              ),
          ],
        ),
      ),
      const Divider(height: 1),
      Expanded(
        child: FutureBuilder<Map<String, dynamic>>(
          future: _tickets,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SupportUserError(snapshot.error.toString()),
                      TextButton(
                        onPressed: _reload,
                        child: const Text('Réessayer'),
                      ),
                    ],
                  ),
                ),
              );
            }

            final items = (snapshot.data?['items'] as List? ?? const [])
                .cast<Map<String, dynamic>>();
            final more = snapshot.data?['more'] == true;
            if (items.isEmpty && _offset == 0) {
              return Center(
                child: Text(
                  _archives ? 'Aucun ticket archivé.' : 'Aucun ticket actif.',
                ),
              );
            }

            return ListView(
              key: PageStorageKey(('tickets', _archives, _offset)),
              children: [
                for (final ticket in items)
                  ListTile(
                    selected: _selected == ticket['id'],
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                    title: Text(ticket['title'] as String),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${ticket['reference']} · '
                          '${supportAreas[ticket['area']] ?? 'Autre'}',
                        ),
                        SupportStatusLabel(status: ticket['status'] as String),
                        if (ticket['requester_attention'] == true)
                          const Text('Votre réponse est attendue')
                        else if (ticket['unread_update'] == true)
                          const Text('Nouvelle mise à jour du support'),
                      ],
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openTicket(ticket['id'] as String),
                  ),
                if (_offset > 0 || more)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 12,
                      children: [
                        if (_offset > 0)
                          TextButton(
                            onPressed: () => _paginate(-50),
                            child: const Text('Précédents'),
                          ),
                        if (more)
                          TextButton(
                            onPressed: () => _paginate(50),
                            child: const Text('Suivants'),
                          ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    ],
  );

  void _paginate(int step) => setState(() {
    _offset += step;
    _selected = null;
    _tickets = _loadTickets();
  });
}

class _GuestLanding extends StatelessWidget {
  const _GuestLanding({required this.onCreate, required this.onFollow});

  final VoidCallback onCreate;
  final VoidCallback onFollow;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 620),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(24),
        children: [
          Icon(
            Icons.support_agent,
            size: 40,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: 16),
          Text(
            'Besoin d’aide avec ChatPorter ?',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 12),
          const Text(
            'Déposez un ticket ou reprenez vos échanges avec le support '
            'à l’aide de votre référence et de votre code privé.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: onCreate,
            icon: const Icon(Icons.add),
            label: const Text('Créer un ticket'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: onFollow,
            icon: const Icon(Icons.find_in_page_outlined),
            label: const Text('Suivre un ticket'),
          ),
        ],
      ),
    ),
  );
}

class _GuestReceipt extends StatefulWidget {
  const _GuestReceipt({required this.reference, required this.code});

  final String reference;
  final String code;

  @override
  State<_GuestReceipt> createState() => _GuestReceiptState();
}

class _GuestReceiptState extends State<_GuestReceipt> {
  String? _feedback;
  bool _copied = false;

  Future<void> _copy() async {
    try {
      await Clipboard.setData(
        ClipboardData(
          text: 'Référence : ${widget.reference}\nCode privé : ${widget.code}',
        ),
      );
      if (!mounted) return;
      setState(() {
        _copied = true;
        _feedback = 'Référence et code copiés.';
      });
    } on PlatformException {
      if (!mounted) return;
      setState(() {
        _copied = false;
        _feedback = 'Sélectionnez la référence et le code pour les copier.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Ticket enregistré'),
    content: SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Conservez ces deux informations dans un endroit privé. '
            'Elles vous permettent de retrouver ce ticket, même sans compte.',
          ),
          const SizedBox(height: 16),
          const Text('Référence'),
          SelectableText(widget.reference),
          const SizedBox(height: 12),
          const Text('Code privé'),
          SelectableText(widget.code),
          if (_feedback != null) ...[
            const SizedBox(height: 12),
            Semantics(liveRegion: true, child: Text(_feedback!)),
          ],
        ],
      ),
    ),
    actions: [
      TextButton.icon(
        onPressed: _copy,
        icon: Icon(_copied ? Icons.check : Icons.copy),
        label: const Text('Copier les identifiants'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, true),
        child: const Text('Consulter le ticket'),
      ),
    ],
  );
}

class _GuestAccess {
  const _GuestAccess(this.reference, this.code, this.detail);

  final String reference;
  final String code;
  final Map<String, dynamic> detail;
}

class _FollowTicketPage extends StatefulWidget {
  const _FollowTicketPage({required this.api});

  final SupportApi api;

  @override
  State<_FollowTicketPage> createState() => _FollowTicketPageState();
}

class _FollowTicketPageState extends State<_FollowTicketPage> {
  final _form = GlobalKey<FormState>();
  final _reference = TextEditingController();
  final _code = TextEditingController();
  bool _hidden = true;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _reference.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (_loading || !(_form.currentState?.validate() ?? false)) return;
    final reference = _reference.text.trim().toUpperCase();
    final code = _code.text.trim();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await widget.api.call(
        'support/guest',
        body: {'reference': reference, 'code': code},
      );
      if (!mounted) return;
      Navigator.of(context).pop(_GuestAccess(reference, code, detail));
    } on SupportFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _error = failure.message;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Suivre un ticket')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Form(
            key: _form,
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                TextFormField(
                  controller: _reference,
                  textCapitalization: TextCapitalization.characters,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Référence'),
                  validator: (value) => value?.trim().isNotEmpty == true
                      ? null
                      : 'Saisissez la référence.',
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _code,
                  obscureText: _hidden,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.go,
                  decoration: InputDecoration(
                    labelText: 'Code privé',
                    suffixIcon: IconButton(
                      tooltip: _hidden ? 'Afficher le code' : 'Masquer le code',
                      onPressed: () => setState(() => _hidden = !_hidden),
                      icon: Icon(
                        _hidden ? Icons.visibility : Icons.visibility_off,
                      ),
                    ),
                  ),
                  validator: (value) => value?.trim().isNotEmpty == true
                      ? null
                      : 'Saisissez le code privé.',
                  onFieldSubmitted: (_) => _open(),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  SupportUserError(_error!),
                ],
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _loading ? null : _open,
                  child: Text(_loading ? 'Recherche…' : 'Ouvrir le ticket'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
