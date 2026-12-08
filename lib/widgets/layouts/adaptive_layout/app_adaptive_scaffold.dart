import 'package:twake_chat/modules/support/support_menu.dart';
import 'package:twake_chat/presentation/widget_keys/widget_keys.dart';
import 'package:twake_chat/utils/responsive/responsive_utils.dart';
import 'package:twake_chat/widgets/layouts/adaptive_layout/adaptive_scaffold_appbar.dart';
import 'package:twake_chat/widgets/layouts/adaptive_layout/adaptive_scaffold_route_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter_adaptive_scaffold/flutter_adaptive_scaffold.dart';
import 'package:flutter_portal/flutter_portal.dart';
import 'package:linagora_design_flutter/linagora_design_flutter.dart';

class AppAdaptiveScaffold extends StatefulWidget {
  final Widget body;
  final Widget? secondaryBody;
  final bool? displayAppBar;

  const AppAdaptiveScaffold({
    super.key,
    required this.body,
    this.secondaryBody,
    this.displayAppBar = true,
  });

  @override
  State<AppAdaptiveScaffold> createState() => _AppAdaptiveScaffoldState();
}

class _AppAdaptiveScaffoldState extends State<AppAdaptiveScaffold> {
  String _supportArea = 'messaging';

  static final _responsiveUtils = ResponsiveUtils();

  @override
  Widget build(BuildContext context) {
    return NotificationListener<SupportSectionChanged>(
      onNotification: (notification) {
        if (_supportArea != notification.area) {
          setState(() => _supportArea = notification.area);
        }
        return true;
      },
      child: Portal(
        child: Stack(
          children: [
            Scaffold(
              backgroundColor: Theme.of(context).colorScheme.surface,
              body: Column(
                children: [
                  AdaptiveScaffoldAppBar(supportArea: _supportArea),
                  Expanded(
                    child: AdaptiveLayout(
                      internalAnimations: false,
                      body: SlotLayout(
                        config: <Breakpoint, SlotLayoutConfig>{
                          const WidthPlatformBreakpoint(
                            end: ResponsiveUtils.maxMobileWidth,
                          ): SlotLayout.from(
                            key: NavigationKeys.breakpointMobile.key,
                            builder: (_) => widget.secondaryBody != null
                                ? _secondaryBodyWidget(
                                    context,
                                    isWebAndDesktop: false,
                                  )
                                : _bodyWidget(context, isWebAndDesktop: false),
                          ),
                          const WidthPlatformBreakpoint(
                            begin: ResponsiveUtils.minTabletWidth,
                          ): SlotLayout.from(
                            key: NavigationKeys.breakpointWebAndDesktop.key,
                            builder: (_) => _bodyWidget(context),
                          ),
                        },
                      ),
                      bodyRatio: _responsiveUtils.getChatBodyRatio(context),
                      secondaryBody: SlotLayout(
                        config: <Breakpoint, SlotLayoutConfig>{
                          const WidthPlatformBreakpoint(
                            end: ResponsiveUtils.maxMobileWidth,
                          ): SlotLayout.from(
                            key: NavigationKeys.breakpointMobile.key,
                            builder: null,
                          ),
                          const WidthPlatformBreakpoint(
                            begin: ResponsiveUtils.minTabletWidth,
                          ): SlotLayout.from(
                            key: NavigationKeys.breakpointWebAndDesktop.key,
                            builder: widget.secondaryBody != null
                                ? (_) => _secondaryBodyWidget(context)
                                : AdaptiveScaffold.emptyBuilder,
                          ),
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _secondaryBodyWidget(
    BuildContext context, {
    bool isWebAndDesktop = true,
  }) {
    return Padding(
      padding: AdaptiveScaffoldRouteStyle.secondaryBodyWidgetPadding(
        context,
        isWebAndDesktop,
      ),
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              color: LinagoraSysColors.material().surface,
              width: 1.0,
            ),
          ),
        ),
        child: widget.secondaryBody,
      ),
    );
  }

  Widget _bodyWidget(BuildContext context, {bool isWebAndDesktop = true}) {
    return Padding(
      padding: AdaptiveScaffoldRouteStyle.bodyWidgetPadding(
        context,
        isWebAndDesktop,
      ),
      child: widget.body,
    );
  }
}
