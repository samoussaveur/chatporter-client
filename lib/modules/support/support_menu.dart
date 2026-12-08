import 'package:flutter/material.dart';
import 'package:twake_chat/config/app_config.dart';
import 'package:twake_chat/utils/platform_infos.dart';
import 'package:twake_chat/utils/responsive/responsive_utils.dart';

import 'support_api.dart';
import 'support_user_form.dart';
import 'support_entry.dart';

class SupportSectionChanged extends Notification {
  const SupportSectionChanged(this.area);
  final String area;
}

class SupportMenu extends StatelessWidget {
  const SupportMenu({
    super.key,
    required this.token,
    required this.area,
    this.overflow = false,
    this.localFallback = false,
    this.onRefresh,
  });

  final String? token;
  final String area;
  final bool overflow;
  final bool localFallback;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final session = token;
    if (session == null || session.isEmpty) return const SizedBox.shrink();
    final globalHelpVisible =
        PlatformInfos.isWeb &&
        AppConfig.appGridDashboardAvailable &&
        MediaQuery.sizeOf(context).width >= ResponsiveUtils.minDesktopWidth;
    if (localFallback && globalHelpVisible) return const SizedBox.shrink();

    return PopupMenuButton<String>(
      tooltip: 'Aide et signalement',
      icon: Icon(overflow ? Icons.more_vert : Icons.help_outline),
      itemBuilder: (_) => [
        if (onRefresh != null)
          const PopupMenuItem(value: 'refresh', child: Text('Actualiser')),
        const PopupMenuItem(
          value: 'issue',
          child: Text('Signaler un dysfonctionnement'),
        ),
        const PopupMenuItem(value: 'help', child: Text('Demander de l’aide')),
        const PopupMenuItem(value: 'follow', child: Text('Suivre mes tickets')),
      ],
      onSelected: (choice) async {
        if (choice == 'refresh') {
          onRefresh?.call();
          return;
        }
        final navigator = Navigator.of(context, rootNavigator: true);
        if (choice == 'follow') {
          await openSupportCenter(context, session);
          return;
        }
        final api = SupportApi(session);
        Widget form(BuildContext context) => SupportUserForm(
          api: api,
          guest: false,
          initialArea: area,
          initialKind: choice,
        );
        try {
          final result = MediaQuery.sizeOf(context).width >= 760
              ? await showDialog<SupportSubmission>(
                  context: context,
                  barrierDismissible: false,
                  builder: (context) => Dialog(
                    clipBehavior: Clip.antiAlias,
                    child: SizedBox(
                      width: 660,
                      height: MediaQuery.sizeOf(context).height * .85,
                      child: Builder(builder: form),
                    ),
                  ),
                )
              : await navigator.push<SupportSubmission>(
                  MaterialPageRoute(builder: form, fullscreenDialog: true),
                );
          if (context.mounted && result != null) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Ticket ${result.ticket['reference']} enregistré.',
                ),
              ),
            );
          }
        } finally {
          api.close();
        }
      },
    );
  }
}
