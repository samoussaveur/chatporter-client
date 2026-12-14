import 'package:twake_chat/modules/directory/staff_directory_page.dart';
import 'package:twake_chat/presentation/model/contact/presentation_contact.dart';
import 'package:twake_chat/pages/contacts_tab/contacts_appbar.dart';
import 'package:twake_chat/pages/contacts_tab/contacts_tab.dart';
import 'package:twake_chat/pages/contacts_tab/contacts_tab_body_view.dart';
import 'package:twake_chat/pages/contacts_tab/contacts_tab_view_style.dart';
import 'package:flutter/material.dart';
import 'package:linagora_design_flutter/linagora_design_flutter.dart';

class ContactsTabView extends StatelessWidget {
  final ContactsTabController contactsController;
  final Widget? bottomNavigationBar;

  const ContactsTabView({
    super.key,
    required this.contactsController,
    this.bottomNavigationBar,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: PreferredSize(
        preferredSize: ContactsTabViewStyle.preferredSizeAppBar,
        child: ContactsAppBar(
          isSearchModeNotifier: contactsController.isSearchModeNotifier,
          searchFocusNode: contactsController.searchFocusNode,
          clearSearchBar: contactsController.closeSearchBar,
          textEditingController: contactsController.textEditingController,
        ),
      ),
      backgroundColor: LinagoraSysColors.material().onPrimary,
      bottomNavigationBar: bottomNavigationBar,
      body: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.groups_outlined),
            title: const Text('Annuaire de l’établissement'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final token = contactsController.client.accessToken;
              if (token == null) return;
              final person = await Navigator.of(context)
                  .push<Map<String, dynamic>>(
                    MaterialPageRoute(
                      builder: (_) => StaffDirectoryPage(
                        token: token,
                        session: contactsController.staffDirectorySession,
                      ),
                    ),
                  );
              if (!context.mounted ||
                  person == null ||
                  contactsController.client.accessToken != token) {
                return;
              }
              contactsController.onContactTap(
                context: context,
                path: 'rooms',
                contact: PresentationContact(
                  matrixId: person['id'] as String,
                  displayName: person['name'] as String,
                ),
              );
            },
          ),
          Expanded(child: ContactsTabBodyView(contactsController)),
        ],
      ),
    );
  }
}
