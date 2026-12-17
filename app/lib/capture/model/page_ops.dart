// Page list operations: reorder, move between sections, remove and undo.
//
// Pure functions on immutable pages. The store only saves what these return, so the rules (positions stay dense,
// order is kept, undo puts a page back exactly where it was) are tested once, here, with no database.

import 'dart:math' as math;

import 'capture_page.dart';
import 'capture_section.dart';

class PageOps {
  const PageOps._();

  /// Pages of one section, in order.
  static List<CapturePage> inSection(Iterable<CapturePage> pages, CaptureSection s) =>
      pages.where((p) => p.section == s).toList()..sort((a, b) => a.position.compareTo(b.position));

  /// Gives every section dense positions 0, 1, 2 … in its current order. Returns only pages whose position changed.
  static List<CapturePage> renumber(Iterable<CapturePage> pages) {
    final changed = <CapturePage>[];
    for (final s in CaptureSection.values) {
      final list = inSection(pages, s);
      for (var i = 0; i < list.length; i++) {
        if (list[i].position != i) changed.add(list[i].copyWith(position: i));
      }
    }
    return changed;
  }

  /// Moves the page at [from] to [to] inside [section] (drag to reorder). Returns the pages whose position changed.
  static List<CapturePage> reorder(Iterable<CapturePage> pages, CaptureSection section, int from, int to) {
    final list = inSection(pages, section);
    if (from < 0 || from >= list.length || to < 0 || to >= list.length || from == to) return const [];
    final p = list.removeAt(from);
    list.insert(to, p);
    return [
      for (var i = 0; i < list.length; i++)
        if (list[i].position != i) list[i].copyWith(position: i),
    ];
  }

  /// Moves [ids] to the end of [target], keeping their order (section order first, then position).
  /// Pages already in [target] stay where they are. Returns every page whose section or position changed.
  static List<CapturePage> move(Iterable<CapturePage> pages, Set<String> ids, CaptureSection target) {
    final all = pages.toList();
    final moving = all.where((p) => ids.contains(p.id) && p.section != target).toList()
      ..sort((a, b) {
        final s = a.section.index.compareTo(b.section.index);
        return s != 0 ? s : a.position.compareTo(b.position);
      });
    if (moving.isEmpty) return const [];
    var next = inSection(all, target).length;
    final moved = {for (final p in moving) p.id: p.copyWith(section: target, position: next++)};
    final after = [for (final p in all) moved[p.id] ?? p];
    final renumbered = {for (final p in renumber(after)) p.id: p};
    return [
      for (final p in after)
        if (moved.containsKey(p.id) || renumbered.containsKey(p.id)) renumbered[p.id] ?? p,
    ];
  }

  /// Removes [ids]. Returns the pages to keep whose position changed, and the removed pages as they were
  /// (for [restore]).
  static ({List<CapturePage> changed, List<CapturePage> removed}) remove(Iterable<CapturePage> pages, Set<String> ids) {
    final all = pages.toList();
    final removed = all.where((p) => ids.contains(p.id)).toList();
    final kept = all.where((p) => !ids.contains(p.id)).toList();
    return (changed: renumber(kept), removed: removed);
  }

  /// Puts removed pages back at their old positions (Undo). Returns every page whose position changed plus the
  /// restored pages.
  static List<CapturePage> restore(Iterable<CapturePage> pages, List<CapturePage> removed) {
    final out = <String, CapturePage>{};
    final all = pages.where((p) => !removed.any((r) => r.id == p.id)).toList();
    for (final s in CaptureSection.values) {
      final list = inSection(all, s);
      final back = removed.where((r) => r.section == s).toList()..sort((a, b) => a.position.compareTo(b.position));
      for (final r in back) {
        list.insert(math.min(math.max(r.position, 0), list.length), r);
      }
      for (var i = 0; i < list.length; i++) {
        final p = list[i];
        final isBack = back.any((r) => r.id == p.id);
        if (isBack || p.position != i) out[p.id] = p.copyWith(position: i);
      }
    }
    return out.values.toList();
  }
}
