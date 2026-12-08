import 'package:flutter/material.dart';

import 'support_admin_page.dart';
import 'support_api.dart';
import 'support_user_page.dart';

Future<void> openSupportCenter(BuildContext context, String? token) =>
    Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
        builder: (_) => SupportUserPage(
          token: token,
          administrationAction: token == null || token.isEmpty
              ? null
              : _SupportAdministrationAction(token: token),
        ),
      ),
    );

class SupportEntry extends StatelessWidget {
  const SupportEntry({super.key, required this.token});

  final String? token;

  @override
  Widget build(BuildContext context) {
    final session = token;
    if (session == null || session.isEmpty) return const SizedBox.shrink();
    return ListTile(
      leading: const Icon(Icons.support_agent_outlined),
      title: const Text('Centre de support et de signalement'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => openSupportCenter(context, session),
    );
  }
}

class _SupportAdministrationAction extends StatefulWidget {
  const _SupportAdministrationAction({required this.token});

  final String token;

  @override
  State<_SupportAdministrationAction> createState() =>
      _SupportAdministrationActionState();
}

class _SupportAdministrationActionState
    extends State<_SupportAdministrationAction> {
  late final _api = SupportApi(widget.token);
  late final _access = _api.call('support/access');

  @override
  void dispose() {
    _api.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _access,
    builder: (context, snapshot) {
      if (snapshot.data?['admin'] != true) return const SizedBox.shrink();
      void openConsole() {
        Navigator.of(context, rootNavigator: true).push<void>(
          MaterialPageRoute(
            builder: (_) => SupportAdminPage(token: widget.token),
          ),
        );
      }

      if (MediaQuery.sizeOf(context).width < 700) {
        return IconButton(
          onPressed: openConsole,
          tooltip: 'Traitement des tickets',
          icon: const Icon(Icons.assignment_outlined),
        );
      }
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: 12),
        child: TextButton.icon(
          onPressed: openConsole,
          icon: const Icon(Icons.assignment_outlined),
          label: const Text('Traitement des tickets'),
        ),
      );
    },
  );
}

class GuestSupportAction extends StatelessWidget {
  const GuestSupportAction({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(end: 8),
    child: TextButton(
      onPressed: () => Navigator.of(
        context,
        rootNavigator: true,
      ).push<void>(MaterialPageRoute(builder: (_) => const SupportUserPage())),
      child: const Text('Besoin d’aide ?'),
    ),
  );
}
