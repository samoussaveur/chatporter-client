import 'package:twake_chat/modules/support/support_menu.dart';
import 'package:twake_chat/widgets/matrix.dart';
import 'package:twake_chat/pages/app_grid/app_grid_dashboard_controller.dart';
import 'package:twake_chat/pages/app_grid/app_grid_dashboard_overlay.dart';
import 'package:twake_chat/pages/app_grid/app_grid_dashboard_view_style.dart';
import 'package:twake_chat/generated/assets.gen.dart';
import 'package:twake_chat/utils/extension/value_notifier_extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter_portal/flutter_portal.dart';
import 'package:flutter_svg/flutter_svg.dart';

class AppGridDashboardView extends StatelessWidget {
  final AppGridDashboardController controller;

  const AppGridDashboardView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SupportMenu(
            token: Matrix.of(context).client.accessToken,
            area: controller.widget.supportArea,
          ),
          ValueListenableBuilder(
            valueListenable: controller.isOpenAppGridDashboardNotifier,
            builder: (context, isOpenAppGridDashboard, _) {
              return TapRegion(
                behavior: HitTestBehavior.opaque,
                onTapInside: (_) {
                  controller.isOpenAppGridDashboardNotifier.toggle();
                },
                onTapOutside: (_) {
                  controller.hideAppGridDashboard();
                  controller.hoverColorAppGrid.value = Colors.transparent;
                },
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  onEnter: (_) => controller.hoverColorAppGrid.value =
                      AppGridDashboardViewStyle.hoverColor,
                  onExit: (_) {
                    if (!isOpenAppGridDashboard) {
                      controller.hoverColorAppGrid.value = Colors.transparent;
                    }
                  },
                  child: ValueListenableBuilder(
                    valueListenable: controller.hoverColorAppGrid,
                    builder: (context, color, child) {
                      return PortalTarget(
                        portalFollower: const SizedBox(
                          width: AppGridDashboardViewStyle.sizIcAppGrid,
                        ),
                        visible: isOpenAppGridDashboard,
                        child: PortalTarget(
                          anchor: const Aligned(
                            follower: Alignment.topRight,
                            target: Alignment.bottomRight,
                          ),
                          portalFollower: ValueListenableBuilder(
                            valueListenable: controller.linagoraApplications,
                            builder: (context, linagoraApplications, child) {
                              if (linagoraApplications == null) return child!;
                              return AppGridDashboardOverlay(
                                linagoraApplications,
                              );
                            },
                            child: const SizedBox.shrink(),
                          ),
                          visible: isOpenAppGridDashboard,
                          child: Container(
                            decoration: BoxDecoration(
                              color: color,
                              borderRadius: AppGridDashboardViewStyle
                                  .appGridIconBorderRadius,
                            ),
                            padding:
                                AppGridDashboardViewStyle.appGridIconPadding,
                            child: SvgPicture.asset(
                              Assets.images.icApplicationGrid.path,
                              width: AppGridDashboardViewStyle.sizIcAppGrid,
                              height: AppGridDashboardViewStyle.sizIcAppGrid,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
