// Phone navigation: a floating bar above the content that shrinks to the current tab while scrolling down,
// like iPhone apps (design: main navigation, style B; decided 18 Dec 2026).
//
// Built on Flutter's own NavigationBar; only the small "current tab" button is drawn here.

import 'package:flutter/material.dart';

import '../data/prefs.dart';
import '../theme.dart';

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
    required this.items,
    required this.selectedIcons,
    required this.index,
    required this.onSelect,
    required this.mini,
    required this.onExpand,
    this.badge = 0,
  });

  /// Icon and label of each tab; [selectedIcons] are their filled versions.
  final List<(IconData, String)> items;
  final List<IconData> selectedIcons;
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

  Widget _icon(int i, bool selected) {
    final icon = Icon(selected ? selectedIcons[i] : items[i].$1);
    if (i != 0 || badge <= 0) return icon;
    return Badge(
      label: Text(badge > 99 ? '99+' : '$badge'),
      backgroundColor: C.warn,
      textColor: Colors.white,
      child: icon,
    );
  }

  String get _badgeText => badge > 0 ? ', $badge ${badge == 1 ? 'record needs' : 'records need'} checking' : '';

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
            for (var i = 0; i < items.length; i++)
              NavigationDestination(
                icon: _icon(i, false),
                selectedIcon: _icon(i, true),
                label: items[i].$2,
                tooltip: i == 0 && badge > 0 ? '${items[i].$2}$_badgeText' : null,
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
        label: 'Show tabs. Now on ${items[index].$2}${index == 0 ? _badgeText : ''}',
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
