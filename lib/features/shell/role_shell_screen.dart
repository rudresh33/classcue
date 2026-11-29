import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_motion.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/widgets/widgets.dart';
import '../admin/admin_tools_tab.dart';
import '../auth/auth_provider.dart';
import '../auth/profile_sheet.dart';
import '../coverage/open_slots_tab.dart';
import '../notifications/alerts_log_tab.dart';
import '../notifications/notifications_provider.dart';
import '../polls/polls_tab.dart';
import '../timetable/timetable_provider.dart';
import '../timetable/timetable_tab.dart';

class _TabSpec {
  const _TabSpec({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.page,
    this.badgeCount = 0,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Widget page;
  final int badgeCount;
}

/// Role-aware application shell with airy editorial AppBar, scroll-reactive
/// hairline, live tab crossfade/rise transitions, and a floating capsule dock
/// engineered for 360px phones and Android 3-button / gesture navigation.
class RoleShellScreen extends StatefulWidget {
  const RoleShellScreen({super.key, required this.roleKey});

  final String roleKey;

  @override
  State<RoleShellScreen> createState() => _RoleShellScreenState();
}

class _RoleShellScreenState extends State<RoleShellScreen>
    with WidgetsBindingObserver {
  int _selectedIndex = 0;
  int _openChangeLogTick = 0;
  bool _isScrolledUnder = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      context.read<AuthProvider>().refreshProfile();
      context.read<TimetableProvider>().onAppResumed();
    }
  }

  @override
  void didUpdateWidget(covariant RoleShellScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.roleKey != widget.roleKey) {
      _selectedIndex = 0;
      _isScrolledUnder = false;
    }
  }

  void _openChangeLogTab(String role) {
    final alertsTabIndex = role == 'faculty' ? 3 : 2;
    setState(() {
      _selectedIndex = alertsTabIndex;
      _openChangeLogTick++;
      _isScrolledUnder = false;
    });
  }

  void _selectTab(int idx) {
    if (_selectedIndex == idx) return;
    HapticFeedback.selectionClick();
    setState(() {
      _selectedIndex = idx;
      _isScrolledUnder = false;
    });
  }

  bool _handleScroll(ScrollNotification notification) {
    if (notification.depth == 0 && notification.metrics.axis == Axis.vertical) {
      final next = notification.metrics.pixels > 2;
      if (next != _isScrolledUnder) {
        setState(() => _isScrolledUnder = next);
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final timetable = context.watch<TimetableProvider>();
    final notifications = context.watch<NotificationsProvider>();
    final profile = auth.profile;

    if (profile == null) {
      return const MobileShellFrame(
        child: Scaffold(
          backgroundColor: AppTokens.canvas,
          body: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    final unreadCount = notifications.unreadCount;
    final openCoverageCount = timetable.openCoverageSlots.length;

    final tabs = _buildTabs(
      role: profile.role,
      unreadCount: unreadCount,
      openCoverageCount: openCoverageCount,
    );

    final safeIndex = _selectedIndex.clamp(0, tabs.length - 1);
    final media = MediaQuery.of(context);
    final keyboardOpen = media.viewInsets.bottom > 0;
    final safeBottom = media.viewPadding.bottom;
    final dockBottomSpace =
        AppTokens.dockHeight +
        AppTokens.dockMarginBottom +
        safeBottom +
        AppTokens.s16;

    final badgeMaxWidth = (media.size.width * 0.5).clamp(124.0, 204.0);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.systemUiOverlayStyle,
      child: MobileShellFrame(
        child: Scaffold(
          backgroundColor: AppTokens.canvas,
          appBar: AppBar(
            backgroundColor: AppTokens.canvas,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            titleSpacing: AppTokens.screenPadding,
            title: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                BrandMark.emblem(AppTokens.appBarEmblemSize),
                SizedBox(width: AppTokens.s8 + 2),
                Flexible(
                  child: Text(
                    'ClassCue',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTokens.brandWordmark,
                  ),
                ),
              ],
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: AppTokens.s16),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: badgeMaxWidth),
                  child: RoleBadge(
                    profile: profile,
                    cohort: auth.userCohort,
                    onTap: () => ProfileSheet.show(context),
                  ),
                ),
              ),
            ],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(AppTokens.hairlineWidth),
              child: AnimatedContainer(
                duration: AppMotion.duration(context, AppMotion.fast),
                curve: AppMotion.fastCurve,
                height: AppTokens.hairlineWidth,
                color: _isScrolledUnder
                    ? AppTokens.hairline
                    : Colors.transparent,
              ),
            ),
          ),
          body: Stack(
            children: [
              // Override MediaQuery bottom padding so tab bodies and inner
              // SafeAreas always clear the floating capsule dock cleanly.
              NotificationListener<ScrollNotification>(
                onNotification: _handleScroll,
                child: MediaQuery(
                  data: media.copyWith(
                    padding: media.padding.copyWith(
                      bottom: keyboardOpen
                          ? media.padding.bottom
                          : dockBottomSpace,
                    ),
                  ),
                  child: IndexedStack(
                    index: safeIndex,
                    children: [
                      for (var i = 0; i < tabs.length; i++)
                        _TabPageMotion(
                          active: i == safeIndex,
                          child: tabs[i].page,
                        ),
                    ],
                  ),
                ),
              ),

              // Floating capsule dock + 28px warm ivory gradient scrim
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _FloatingCapsuleDock(
                  tabs: tabs,
                  selectedIndex: safeIndex,
                  keyboardOpen: keyboardOpen,
                  safeBottom: safeBottom,
                  onSelect: _selectTab,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<_TabSpec> _buildTabs({
    required String role,
    required int unreadCount,
    required int openCoverageCount,
  }) {
    final timetablePage = TimetableTab(
      onOpenChangeLog: () => _openChangeLogTab(role),
    );
    final alertsPage = AlertsLogTab(openChangeLogTick: _openChangeLogTick);

    if (role == 'faculty') {
      return [
        _TabSpec(
          label: 'My Lectures',
          icon: Icons.calendar_today_outlined,
          selectedIcon: Icons.calendar_today_rounded,
          page: timetablePage,
        ),
        _TabSpec(
          label: 'Open Slots',
          icon: Icons.volunteer_activism_outlined,
          selectedIcon: Icons.volunteer_activism_rounded,
          page: const OpenSlotsTab(),
          badgeCount: openCoverageCount,
        ),
        const _TabSpec(
          label: 'Polls',
          icon: Icons.how_to_vote_outlined,
          selectedIcon: Icons.how_to_vote_rounded,
          page: PollsTab(),
        ),
        _TabSpec(
          label: 'Alerts & Log',
          icon: Icons.notifications_outlined,
          selectedIcon: Icons.notifications_rounded,
          page: alertsPage,
          badgeCount: unreadCount,
        ),
      ];
    }

    if (role == 'admin') {
      return [
        _TabSpec(
          label: 'Timetable',
          icon: Icons.calendar_today_outlined,
          selectedIcon: Icons.calendar_today_rounded,
          page: timetablePage,
        ),
        const _TabSpec(
          label: 'Polls',
          icon: Icons.how_to_vote_outlined,
          selectedIcon: Icons.how_to_vote_rounded,
          page: PollsTab(),
        ),
        _TabSpec(
          label: 'Alerts & Log',
          icon: Icons.notifications_outlined,
          selectedIcon: Icons.notifications_rounded,
          page: alertsPage,
          badgeCount: unreadCount,
        ),
        const _TabSpec(
          label: 'Admin Tools',
          icon: Icons.admin_panel_settings_outlined,
          selectedIcon: Icons.admin_panel_settings_rounded,
          page: AdminToolsTab(),
        ),
      ];
    }

    // Student & CR
    return [
      _TabSpec(
        label: 'Timetable',
        icon: Icons.calendar_today_outlined,
        selectedIcon: Icons.calendar_today_rounded,
        page: timetablePage,
      ),
      const _TabSpec(
        label: 'Polls',
        icon: Icons.how_to_vote_outlined,
        selectedIcon: Icons.how_to_vote_rounded,
        page: PollsTab(),
      ),
      _TabSpec(
        label: 'Alerts & Log',
        icon: Icons.notifications_outlined,
        selectedIcon: Icons.notifications_rounded,
        page: alertsPage,
        badgeCount: unreadCount,
      ),
    ];
  }
}

/// Crossfades and rises the newly selected tab by 12px while preserving every
/// tab's scroll position and state inside `IndexedStack`.
class _TabPageMotion extends StatefulWidget {
  const _TabPageMotion({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<_TabPageMotion> createState() => _TabPageMotionState();
}

class _TabPageMotionState extends State<_TabPageMotion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _progress;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotion.base,
      reverseDuration: AppMotion.exit,
      value: widget.active ? 1 : 0,
    );
    _progress = CurvedAnimation(
      parent: _controller,
      curve: AppMotion.baseCurve,
      reverseCurve: AppMotion.exitCurve,
    );
  }

  @override
  void didUpdateWidget(covariant _TabPageMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) {
      if (AppMotion.isReduced(context)) {
        _controller.value = widget.active ? 1 : 0;
      } else if (widget.active) {
        _controller.forward(from: 0);
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (AppMotion.isReduced(context)) {
      return widget.child;
    }
    return FadeTransition(
      opacity: _progress,
      child: AnimatedBuilder(
        animation: _progress,
        builder: (context, child) {
          return Transform.translate(
            offset: Offset(0, AppMotion.enterRisePx * (1 - _progress.value)),
            child: child,
          );
        },
        child: widget.child,
      ),
    );
  }
}

/// Floating capsule bottom navigation bar with morphing ink active pill,
/// 28px canvas scrim, and automatic slide-down hiding when the keyboard opens.
class _FloatingCapsuleDock extends StatefulWidget {
  const _FloatingCapsuleDock({
    required this.tabs,
    required this.selectedIndex,
    required this.keyboardOpen,
    required this.safeBottom,
    required this.onSelect,
  });

  final List<_TabSpec> tabs;
  final int selectedIndex;
  final bool keyboardOpen;
  final double safeBottom;
  final ValueChanged<int> onSelect;

  @override
  State<_FloatingCapsuleDock> createState() => _FloatingCapsuleDockState();
}

class _FloatingCapsuleDockState extends State<_FloatingCapsuleDock>
    with SingleTickerProviderStateMixin {
  late final AnimationController _visibilityController;
  late final Animation<Offset> _slide;
  late final Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _visibilityController = AnimationController(
      vsync: this,
      duration: AppMotion.fast,
      value: widget.keyboardOpen ? 0 : 1,
    );
    final curved = CurvedAnimation(
      parent: _visibilityController,
      curve: AppMotion.fastCurve,
      reverseCurve: AppMotion.exitCurve,
    );
    _slide = Tween<Offset>(
      begin: const Offset(0, 1.25),
      end: Offset.zero,
    ).animate(curved);
    _fade = Tween<double>(begin: 0, end: 1).animate(curved);
  }

  @override
  void didUpdateWidget(covariant _FloatingCapsuleDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.keyboardOpen != oldWidget.keyboardOpen) {
      if (AppMotion.isReduced(context)) {
        _visibilityController.value = widget.keyboardOpen ? 0 : 1;
      } else if (widget.keyboardOpen) {
        _visibilityController.reverse();
      } else {
        _visibilityController.forward();
      }
    }
  }

  @override
  void dispose() {
    _visibilityController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomMargin = math.max(
      AppTokens.dockMarginBottom,
      widget.safeBottom,
    );

    return IgnorePointer(
      ignoring: widget.keyboardOpen,
      child: SlideTransition(
        position: _slide,
        child: FadeTransition(
          opacity: _fade,
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              // 28px canvas -> transparent gradient scrim behind the dock
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0, 0.35, 1],
                        colors: [
                          AppTokens.canvas.withValues(alpha: 0),
                          AppTokens.canvas.withValues(alpha: 0.92),
                          AppTokens.canvas,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  AppTokens.dockMarginHorizontal,
                  AppTokens.dockScrimHeight - AppTokens.s24 + AppTokens.s4,
                  AppTokens.dockMarginHorizontal,
                  bottomMargin,
                ),
                child: Container(
                  height: AppTokens.dockHeight,
                  padding: const EdgeInsets.symmetric(horizontal: AppTokens.s8),
                  decoration: BoxDecoration(
                    color: AppTokens.surface,
                    borderRadius: BorderRadius.circular(AppTokens.rDock),
                    boxShadow: AppTokens.elev2,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (var i = 0; i < widget.tabs.length; i++)
                        _DockItem(
                          spec: widget.tabs[i],
                          selected: i == widget.selectedIndex,
                          onTap: () => widget.onSelect(i),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DockItem extends StatelessWidget {
  const _DockItem({
    required this.spec,
    required this.selected,
    required this.onTap,
  });

  final _TabSpec spec;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final iconWidget = _DockBadgedIcon(
      icon: selected ? spec.selectedIcon : spec.icon,
      count: spec.badgeCount,
      selected: selected,
    );

    final item = Semantics(
      button: true,
      selected: selected,
      label: spec.badgeCount > 0
          ? '${spec.label}, ${spec.badgeCount} unread'
          : spec.label,
      child: Material(
        type: MaterialType.transparency,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: const StadiumBorder(),
          splashColor: AppTokens.splashGold,
          highlightColor: Colors.transparent,
          child: AnimatedContainer(
            duration: AppMotion.duration(context, AppMotion.emphasized),
            curve: AppMotion.emphasizedCurve,
            constraints: const BoxConstraints(
              minWidth: AppTokens.touchMin,
              minHeight: AppTokens.touchMin,
            ),
            padding: EdgeInsets.symmetric(
              horizontal: selected ? AppTokens.s16 : AppTokens.s12,
              vertical: AppTokens.s12 - 2,
            ),
            decoration: ShapeDecoration(
              color: selected ? AppTokens.ink : Colors.transparent,
              shape: const StadiumBorder(),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                iconWidget,
                AnimatedSize(
                  duration: AppMotion.duration(context, AppMotion.emphasized),
                  curve: AppMotion.emphasizedCurve,
                  child: selected
                      ? Padding(
                          padding: const EdgeInsets.only(left: AppTokens.s8),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 112),
                            child: Text(
                              spec.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTokens.label.copyWith(
                                color: AppTokens.canvas,
                              ),
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return selected ? Flexible(child: item) : item;
  }
}

class _DockBadgedIcon extends StatelessWidget {
  const _DockBadgedIcon({
    required this.icon,
    required this.count,
    required this.selected,
  });

  final IconData icon;
  final int count;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final iconWidget = Icon(
      icon,
      size: selected ? 22 : 24,
      color: selected ? AppTokens.gold : AppTokens.inkSoft,
    );
    if (count <= 0) return iconWidget;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        iconWidget,
        Positioned(
          top: -3,
          right: -5,
          child: Container(
            width: AppTokens.s8 + 1,
            height: AppTokens.s8 + 1,
            decoration: BoxDecoration(
              color: AppTokens.danger,
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? AppTokens.ink : AppTokens.surface,
                width: 1.5,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
