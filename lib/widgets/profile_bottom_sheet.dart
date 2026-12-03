import 'package:twake_chat/widgets/professional_profile_line.dart';
import 'package:twake_chat/utils/dialog/twake_dialog.dart';
import 'package:twake_chat/widgets/avatar/avatar_style.dart';
import 'package:flutter/material.dart';

import 'package:twake_chat/generated/l10n/app_localizations.dart';
import 'package:twake_chat/config/go_routes/app_routes.dart';
import 'package:matrix/matrix.dart';

import 'package:twake_chat/widgets/avatar/avatar.dart';
import 'package:twake_chat/widgets/matrix.dart';

class ProfileBottomSheet extends StatelessWidget {
  final String userId;
  final BuildContext outerContext;
  final bool readOnly;
  final bool compact;
  final VoidCallback? onAddContact;
  final VoidCallback? onSendMessage;
  final String? fallbackName;
  final Future<Profile?>? profileFuture;

  const ProfileBottomSheet({
    required this.userId,
    required this.outerContext,
    this.readOnly = false,
    this.compact = false,
    this.onAddContact,
    this.onSendMessage,
    this.fallbackName,
    this.profileFuture,
    super.key,
  });

  void _startDirectChat(BuildContext context) async {
    final client = Matrix.of(context).client;
    final result = await TwakeDialog.showFutureLoadingDialogFullScreen<String>(
      future: () => client.startDirectChat(userId),
    );
    if (result.error == null) {
      RoomRoute(roomid: result.result!).go(context);
      Navigator.of(context, rootNavigator: false).pop();
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final compactLayout = compact || readOnly;
    return SafeArea(
      child: FutureBuilder<Profile?>(
        future:
            profileFuture ??
            Matrix.of(context).client.getProfileFromUserId(userId),
        builder: (context, snapshot) {
          final profile = snapshot.data;
          final displayName = profile?.displayName?.trim();
          final name = displayName == null || displayName.isEmpty
              ? fallbackName
              : displayName;
          final appBar = AppBar(
            primary: !compactLayout,
            leading: CloseButton(
              onPressed: Navigator.of(context, rootNavigator: false).pop,
            ),
            title: ListTile(
              contentPadding: const EdgeInsets.only(right: 16.0),
              title: Text(
                name ?? userId.localpart ?? userId,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 18),
              ),
              subtitle: Text(userId, style: const TextStyle(fontSize: 12)),
            ),
            actions: [
              if (!compactLayout)
                Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: OutlinedButton.icon(
                    onPressed: () => _startDirectChat(context),
                    icon: Icon(Icons.adaptive.share_outlined),
                    label: Text(L10n.of(context)!.share),
                  ),
                ),
            ],
          );
          final body = ListView(
            shrinkWrap: compactLayout,
            children: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Avatar(
                    mxContent: profile?.avatarUrl,
                    name: name ?? userId,
                    size: AvatarStyle.defaultSize * 3,
                    fontSize: 36,
                  ),
                ),
              ),
              ProfessionalProfileLine(userId: userId),
              if (!compactLayout)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  child: FloatingActionButton.extended(
                    onPressed: () => _startDirectChat(context),
                    label: Text(L10n.of(context)!.newChat),
                    icon: const Icon(Icons.send_outlined),
                  ),
                ),
              if (!readOnly && (onAddContact != null || onSendMessage != null))
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (onAddContact != null)
                        OutlinedButton.icon(
                          onPressed: onAddContact,
                          icon: const Icon(Icons.person_add_outlined),
                          label: Text(L10n.of(context)!.addToContacts),
                        ),
                      if (onSendMessage != null)
                        FilledButton.icon(
                          onPressed: onSendMessage,
                          icon: const Icon(Icons.send_outlined),
                          label: Text(L10n.of(context)!.sendAMessage),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
            ],
          );
          if (compactLayout) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(height: appBar.preferredSize.height, child: appBar),
                Flexible(child: body),
              ],
            );
          }
          return Scaffold(appBar: appBar, body: body);
        },
      ),
    );
  }
}
