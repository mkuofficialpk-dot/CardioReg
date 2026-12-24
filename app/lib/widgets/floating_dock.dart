// Phone navigation: a floating bar above the content that shrinks to the current tab while scrolling down,
// like iPhone apps (design: main navigation, style B; decided 18 Dec 2026).
//
// Built on Flutter's own NavigationBar; only the small "current tab" button is drawn here.

import 'package:flutter/material.dart';

import '../data/prefs.dart';
import '../domain/domain.dart';
import '../theme.dart';

/// The four places of the app: icon, filled icon when chosen, name.
const mainTabs = [
  (Icons.people_alt_outlined, Icons.people_alt, 'Patients'),
  (Icons.manage_search_outlined, Icons.manage_search, 'Explore'),
  (Icons.calculate_outlined, Icons.calculate, 'Scores'),
  (Icons.settings_outlined, Icons.settings, 'Settings'),
];

String _checkingText(int badge) => badge > 0 ? ', $badge ${badge == 1 ? 'record needs' : 'records need'} checking' : '';

/// The icon of tab [i]; the first one carries the number of records to check.
Widget _tabIcon(int i, {required bool selected, required int badge}) {
  final icon = Icon(selected ? mainTabs[i].$2 : mainTabs[i].$1);
  if (i != 0 || badge <= 0) return icon;
  return Badge(
    label: Text(badge > 99 ? '99+' : '$badge'),
    backgroundColor: C.warn,
    textColor: Colors.white,
    child: icon,
  );
}

/// "Keep the bottom bar open" (Settings › Display). Kept per device.
class DockPrefs {
  static final keepOpen = ValueNotifier<bool>(false);
  static const _key = 'dock_keep_open';

  static Future<void> load() async => keepOpen.value = await Prefs.get(_key) == '1';

  static Future<void> setKeepOpen(bool v) async {
    keepOpen.value = v;
    await Prefs.set(_key, v ? '1' : null);
  }
}

class FloatingDock extends StatelessWidget {
  const FloatingDock({
    super.key,
    required this.index,
    required this.onSelect,
    required this.mini,
    required this.onExpand,
    this.badge = 0,
  });

  final int index;
  final ValueChanged<int> onSelect;

  /// Shrunk to the current tab.
  final bool mini;
  final VoidCallback onExpand;

  /// Records that need checking, shown on the first tab (hidden at 0).
  final int badge;

  static const height = 72.0;
  static const miniWidth = 72.0;
  static const miniHeight = 56.0;

  /// Space between the bar and the screen edges.
  static const gap = 14.0;

  /// Scrolling past this many pixels in one step shrinks or opens the bar.
  static const _step = 6.0;

  /// The bar opens near the top and the end of a list.
  static const _nearTop = 40.0, _nearEnd = 8.0;

  /// What a vertical scroll does to the bar: true = shrink, false = open, null = leave it.
  static bool? miniAfter(ScrollMetrics m, double delta) {
    if (m.axis != Axis.vertical) return null;
    if (m.extentBefore < _nearTop || m.extentAfter < _nearEnd) return false;
    if (delta > _step) return true;
    if (delta < -_step) return false;
    return null;
  }

  Widget _icon(int i, bool selected) => _tabIcon(i, selected: selected, badge: badge);

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(gap, 0, gap, gap + bottom),
      child: SizedBox(
        height: height,
        child: LayoutBuilder(builder: (context, box) {
          final full = box.maxWidth;
          return Align(
            alignment: Alignment.bottomLeft,
            child: AnimatedContainer(
              duration: still ? Duration.zero : const Duration(milliseconds: 380),
              curve: Curves.easeOutCubic,
              width: mini ? miniWidth : full,
              height: mini ? miniHeight : height,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: C.surface,
                borderRadius: BorderRadius.circular(height / 2),
                border: Border.all(color: const Color(0x12101828)),
                boxShadow: const [
                  BoxShadow(color: Color(0x290F1B2D), blurRadius: 32, offset: Offset(0, 12)),
                  BoxShadow(color: Color(0x0F0F1B2D), blurRadius: 6, offset: Offset(0, 2)),
                ],
              ),
              child: Material(
                type: MaterialType.transparency,
                child: AnimatedSwitcher(
                  duration: still ? Duration.zero : const Duration(milliseconds: 180),
                  child: mini
                      ? _miniButton()
                      : OverflowBox(
                          key: const ValueKey('full'),
                          alignment: Alignment.centerLeft,
                          minWidth: full,
                          maxWidth: full,
                          child: _bar(context),
                        ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _bar(BuildContext context) {
    Color ink(Set<WidgetState> s) => s.contains(WidgetState.selected) ? C.nav : C.ink3;
    return MediaQuery.removePadding(
      context: context,
      removeBottom: true,
      removeTop: true,
      child: NavigationBarTheme(
        data: NavigationBarThemeData(
          height: height,
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          indicatorColor: C.nav,
          indicatorShape: const StadiumBorder(),
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          iconTheme: WidgetStateProperty.resolveWith((s) =>
              IconThemeData(size: 24, color: s.contains(WidgetState.selected) ? Colors.white : C.ink3)),
          labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
                fontSize: 12,
                letterSpacing: 0.1,
                fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
                color: ink(s),
              )),
        ),
        child: NavigationBar(
          selectedIndex: index,
          onDestinationSelected: onSelect,
          destinations: [
            for (var i = 0; i < mainTabs.length; i++)
              NavigationDestination(
                icon: _icon(i, false),
                selectedIcon: _icon(i, true),
                label: mainTabs[i].$3,
                tooltip: i == 0 && badge > 0 ? '${mainTabs[i].$3}${_checkingText(badge)}' : null,
              ),
          ],
        ),
      ),
    );
  }

  Widget _miniButton() => Semantics(
        key: const ValueKey('mini'),
        button: true,
        excludeSemantics: true,
        label: 'Show tabs. Now on ${mainTabs[index].$3}${index == 0 ? _checkingText(badge) : ''}',
        child: InkWell(
          onTap: onExpand,
          child: Center(
            child: Container(
              width: 56,
              height: 32,
              alignment: Alignment.center,
              decoration: const ShapeDecoration(color: C.nav, shape: StadiumBorder()),
              child: IconTheme(
                data: const IconThemeData(color: Colors.white, size: 24),
                child: _icon(index, true),
              ),
            ),
          ),
        ),
      );
}

/// Tablet navigation: the same dock standing at the left, at mid-height where the thumbs rest, with the app's sign above
/// it and the signed-in person below.
class SideDock extends StatelessWidget {
  const SideDock({super.key, required this.index, required this.onSelect, this.badge = 0, required this.person, required this.onLock});
  final int index;
  final ValueChanged<int> onSelect;
  final int badge;
  final Person person;
  final VoidCallback onLock;

  static const width = 92.0;

  /// In a lower window the app's sign makes room for the tabs.
  static const _short = 520.0;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        child: SafeArea(
          right: false,
          child: Padding(
            padding: const EdgeInsets.only(left: 16),
            child: LayoutBuilder(
              builder: (context, box) => Column(children: [
                if (box.maxHeight >= _short)
                  Container(
                    width: 42,
                    height: 42,
                    margin: const EdgeInsets.only(top: 28),
                    decoration: BoxDecoration(color: C.blue, borderRadius: BorderRadius.circular(12)),
                    child: const Icon(Icons.monitor_heart_outlined, color: Colors.white, size: 24, semanticLabel: 'CardioReg'),
                  ),
                Expanded(child: Center(child: SingleChildScrollView(clipBehavior: Clip.none, child: _dock(context)))),
                _me(),
                SizedBox(height: box.maxHeight >= _short ? 20 : 4),
              ]),
            ),
          ),
        ),
      );

  Widget _dock(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: C.surface,
          borderRadius: BorderRadius.circular(38),
          border: Border.all(color: const Color(0x12101828)),
          boxShadow: const [
            BoxShadow(color: Color(0x290F1B2D), blurRadius: 32, offset: Offset(0, 12)),
            BoxShadow(color: Color(0x0F0F1B2D), blurRadius: 6, offset: Offset(0, 2)),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            // Larger than this the longest name no longer fits.
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: Column(mainAxisSize: MainAxisSize.min, children: [for (var i = 0; i < mainTabs.length; i++) _tab(context, i)]),
            ),
          ),
        ),
      );

  Widget _tab(BuildContext context, int i) {
    final on = i == index;
    return Semantics(
      button: true,
      selected: on,
      label: '${mainTabs[i].$3}, tab ${i + 1} of ${mainTabs.length}${i == 0 ? _checkingText(badge) : ''}',
      excludeSemantics: true,
      onTap: () => onSelect(i),
      child: InkWell(
        onTap: () => onSelect(i),
        borderRadius: BorderRadius.circular(24),
        child: SizedBox(
          width: 76,
          height: 68,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, spacing: 4, children: [
            AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 200),
              width: 56,
              height: 32,
              alignment: Alignment.center,
              decoration: ShapeDecoration(color: on ? C.nav : C.nav.withAlpha(0), shape: const StadiumBorder()),
              child: IconTheme(
                data: IconThemeData(size: 24, color: on ? Colors.white : C.ink3),
                child: _tabIcon(i, selected: on, badge: badge),
              ),
            ),
            Text(mainTabs[i].$3,
                maxLines: 1, style: TextStyle(fontSize: 12, height: 1.2, fontWeight: on ? FontWeight.w700 : FontWeight.w500, color: on ? C.nav : C.ink3)),
          ]),
        ),
      ),
    );
  }

  Widget _me() => PopupMenuButton<void>(
        tooltip: 'Signed in as ${person.name}. Account menu',
        color: C.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        position: PopupMenuPosition.over,
        itemBuilder: (_) => [
          PopupMenuItem(
            enabled: false,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(person.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.ink)),
              Text(person.role, style: const TextStyle(fontSize: 13.5, color: C.ink4)),
            ]),
          ),
          PopupMenuItem(
            height: 52,
            onTap: onLock,
            child: const Row(spacing: 14, children: [Icon(Icons.lock_outline, size: 22, color: C.ink3), Text('Lock now')]),
          ),
        ],
        child: Container(
          width: 48,
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: C.surface, shape: BoxShape.circle, border: Border.all(color: C.borderStrong)),
          child: Text(person.initials, textScaler: TextScaler.noScaling, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink2)),
        ),
      );
}
