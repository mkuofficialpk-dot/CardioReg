// State of one patient's capture session, shared by the Pages list and the section screens.
//
// Screens call these methods and rebuild on notifyListeners(). Storage, the vault and image processing are
// passed in, so each can be replaced or faked in tests. A failure in one page never stops the others: it is
// recorded on that page ("Not checked") and the rest carry on.

import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../model/capture_page.dart';
import '../model/capture_section.dart';
import '../model/capture_session.dart';
import '../model/capture_settings.dart';
import '../model/case_facts.dart';
import '../model/look.dart';
import '../model/page_cover.dart';
import '../model/page_ops.dart';
import '../model/quality.dart';
import '../model/section_read.dart';
import '../model/writing.dart';
import '../../data/import_parser.dart';
import '../../fields.dart';
import '../handoff.dart';
import '../processing/measure.dart';
import '../processing/page_processor.dart';
import '../processing/identity_finder.dart';
import '../processing/text_finder.dart';
import '../reading/read_queue.dart';
import '../reading/read_result.dart';
import '../reading/route_policy.dart';
import '../../data/icu.dart' show mergeIcu;
import '../sources/sources.dart';
import '../store/capture_repository.dart';
import '../store/page_vault.dart';

class CaptureController extends ChangeNotifier {
  CaptureController({
    required this.caseId,
    required CaptureRepository repository,
    required PageVault vault,
    PageProcessor processor = const PageProcessor(),
    ReadQueue? queue,
    TextFinder? finder,
    this.facts = CaseFacts.none,
    DateTime Function()? clock,
  })  : _repo = repository,
        _vault = vault,
        _processor = processor,
        _readQueue = queue,
        _finder = finder,
        _now = clock ?? DateTime.now {
    _readQueue?.addListener(_onQueue);
  }

  final String caseId;

  /// Whose file this is, to cover it. Kept in memory only.
  final CaseFacts facts;
  final CaptureRepository _repo;
  final PageVault _vault;
  final PageProcessor _processor;
  final ReadQueue? _readQueue;
  final TextFinder? _finder;
  final DateTime Function() _now;
  static const _uuid = Uuid();

  CaptureSession? _session;
  List<CapturePage> _pages = [];
  CaptureSettings settings = CaptureSettings.defaults;
  bool loading = true;
  bool _disposed = false;

  /// A message for the user when something failed; cleared when shown.
  String? message;

  /// When the session was last changed before this visit, if that was a while ago (the "You left …" note).
  DateTime? leftAt;

  CaptureSession? get session => _session;
  List<CapturePage> get pages => List.unmodifiable(_pages);
  int get total => _pages.length;
  List<CapturePage> pagesIn(CaptureSection s) => PageOps.inSection(_pages, s);
  CapturePage? page(String id) => _pages.where((p) => p.id == id).firstOrNull;
  Look defaultLook(CaptureSection s) => _session?.defaultLookFor(s) ?? Look.standard;

  /// The page should be retaken (lab "reject" level, or blurry).
  static bool needsRetake(CapturePage p) =>
      p.quality.retakeSuggested || p.quality.issues.contains(QualityIssue.blurry);

  int get retakeCount => _pages.where(needsRetake).length;
  int get unreadCount => _pages.where((p) => !isRead(p)).length;

  // ------------------------------------------------------------------ loading

  Future<void> load() async {
    await _guard(() async {
      settings = await _repo.settings();
      _session = await _repo.openSessionFor(caseId);
      if (_session != null) {
        _pages = await _repo.pages(_session!.id);
        final away = _now().toUtc().difference(_session!.updatedAt);
        if (away > const Duration(minutes: 30) && unreadCount > 0) leftAt = _session!.updatedAt;
        // Pages added just before the app closed may still need their check.
        for (final p in _pages) {
          if (p.quality.isPending) _enqueue(p.id);
        }
        await _loadReads();
        if (_session!.dates != facts.dates && !facts.dates.isEmpty) await _ensureSession(touch: false);
        // Pages added before the app could tell print from handwriting, or cover names.
        if (_finder != null) {
          for (final p in _pages) {
            if ((p.printedLetters == null || p.cover == null) && !isRead(p)) _enqueue(p.id);
          }
        }
      }
    }, 'Your pages could not be loaded.');
    loading = false;
    _notify();
  }

  Future<CaptureSession> _ensureSession({bool touch = true}) async {
    final now = _now().toUtc();
    final s = _session ?? CaptureSession(id: _uuid.v4(), caseId: caseId, createdAt: now, updatedAt: now);
    _session = s.copyWith(updatedAt: touch ? now : null, dates: facts.dates.isEmpty ? null : facts.dates);
    await _repo.saveSession(_session!);
    return _session!;
  }

  Future<void> _touch() async {
    if (_session == null) return;
    _session = _session!.copyWith(updatedAt: _now().toUtc());
    await _repo.saveSession(_session!);
  }

  // ------------------------------------------------------------------ adding

  /// Pages added in the last batch, shown with their checks on the "new pages" view.
  final Set<String> justAdded = {};
  CaptureSection? justAddedTo;

  /// Set while a file is being split into pages ("Page 5 of 8").
  AddProgress? progress;

  /// Adds pages to the end of [section]. Each page is encrypted and saved first, then checked in the background.
  /// [label] and [total] show progress while a PDF is split.
  Future<int> addPages(CaptureSection section, Stream<IncomingPage> incoming, {String? label, int? total}) async {
    var added = 0;
    if (justAddedTo != section) justAdded.clear();
    justAddedTo = section;
    if (label != null) progress = AddProgress(label, 0, total);
    _notify();
    await _guard(() async {
      final s = await _ensureSession();
      await for (final inc in incoming) {
        final now = _now().toUtc();
        final page = CapturePage(
          id: _uuid.v4(),
          sessionId: s.id,
          section: section,
          position: pagesIn(section).length,
          source: inc.source,
          look: s.defaultLookFor(section),
          quality: QualityReport.pending,
          state: PageState.added,
          createdAt: now,
          sourceName: inc.sourceName,
        );
        await _vault.put(page.originalFile, inc.bytes);
        await _repo.savePages([page]);
        _pages = [..._pages, page];
        justAdded.add(page.id);
        added++;
        if (progress != null) progress = AddProgress(progress!.label, added, progress!.total);
        _enqueue(page.id);
        _notify();
      }
      await _touch();
    }, 'Some pages could not be added. The ones shown were saved.');
    progress = null;
    _notify();
    return added;
  }


  /// Replaces a page's photo (Retake), keeping its place.
  Future<void> replacePage(String id, IncomingPage inc) async {
    final p = page(id);
    if (p == null) return;
    await _guard(() async {
      await _vault.put(p.originalFile, inc.bytes);
      await _vault.delete([p.lookFile]);
      _thumbs.remove(id);
      await _save([p.copyWith(quality: QualityReport.pending, hash: '', quarterTurns: 0, printedLetters: () => null, writingChoice: () => null, cover: () => null)]);
      _enqueue(id);
      await _touch();
    }, 'The new photo could not be saved. The old one is kept.');
    _notify();
  }

  void clearJustAdded() {
    justAdded.clear();
    justAddedTo = null;
    _notify();
  }

  /// "Keep it" / "Keep both": the user decided; the warning is not shown again for this page.
  Future<void> keepAsIs(String id, QualityIssue issue) async {
    final p = page(id);
    if (p == null) return;
    final q = p.quality;
    final issues = {...q.issues}..remove(issue);
    await _guard(
        () => _save([
              p.copyWith(
                  quality: QualityReport(
                      sharpness: q.sharpness,
                      brightness: q.brightness,
                      contrast: q.contrast,
                      glare: q.glare,
                      longSidePx: q.longSidePx,
                      issues: issues,
                      retakeSuggested: issue == QualityIssue.blurry ? false : q.retakeSuggested))
            ]),
        'This choice could not be saved.');
    _notify();
  }

  // ------------------------------------------------------------------ checking (background, one page at a time)

  final _queue = Queue<String>();
  bool _working = false;

  /// True when no page is being checked or remade, so tests can wait for the real end of the work.
  @visibleForTesting
  bool get isIdle => !_working && _queue.isEmpty;

  final Map<String, int> _lookVersion = {};

  bool isChecking(String id) => page(id)?.quality.isPending ?? false;

  /// Changes when a page's look file is rewritten, so thumbnails refresh.
  int lookVersion(String id) => _lookVersion[id] ?? 0;

  void _enqueue(String id) {
    if (!_queue.contains(id)) _queue.add(id);
    if (!_working) unawaited(_work());
  }

  Future<void> _work() async {
    _working = true;
    while (_queue.isNotEmpty && !_disposed) {
      final id = _queue.removeFirst();
      final p = page(id);
      if (p == null) continue;
      final watch = Stopwatch()..start();
      try {
        final bytes = await _vault.get(p.originalFile);
        if (bytes == null) continue;
        final decoded = await _processor.turn(await _processor.decode(bytes), p.quarterTurns);
        if (p.quality.isPending) {
          final m = await _processor.measure(decoded);
          var q = m.report;
          final others = pagesIn(p.section).where((o) => o.id != id && (o.hash ?? '').isNotEmpty);
          if (others.any((o) => Measure.isRepeat(o.hash!, m.hash))) q = q.withRepeat();
          final current = page(id);
          if (current == null) continue;
          await _save([current.copyWith(quality: q, hash: m.hash)]);
          _notify();
        }
        final current = page(id);
        if (current == null) continue;
        final look = await _processor.look(decoded, current.look);
        await _vault.put(current.lookFile, look);
        _thumbs[id] = look;
        _lookVersion[id] = lookVersion(id) + 1;
        await _lookThrough(id, look, current.look, current.quarterTurns);
        debugPrint('Capture: page checked in ${watch.elapsedMilliseconds} ms');
      } catch (e) {
        debugPrint('Capture: page check failed: $e');
        final current = page(id);
        if (current != null && current.quality.isPending) {
          await _guard(() => _save([current.copyWith(quality: QualityReport.failed)]), null);
        }
        final left = page(id);
        if (_finder != null && left != null && left.cover == null) {
          await _guard(() => _save([left.copyWith(cover: () => const PageCover([]))]), null);
        }
      }
      _notify();
    }
    _working = false;
  }

  /// Counts the printed letters and finds what has to be covered. Nothing leaves the tablet.
  Future<void> _lookThrough(String id, Uint8List look, Look ofLook, int turns) async {
    final finder = _finder;
    if (finder == null || (page(id)?.printedLetters != null && page(id)?.cover != null)) return;
    final text = await finder.words(look);
    final now = page(id);
    // Turned or given another look meanwhile: the places would be wrong, and the page is in line again.
    if (now == null || now.look != ofLook || now.quarterTurns != turns) return;
    await _save([
      now.copyWith(
        printedLetters: text == null ? null : () => text.letters,
        // Without its words the page is still shown, uncovered, for the user to cover by hand.
        cover: now.cover != null ? null : () => text == null ? const PageCover([]) : IdentityFinder.find(text, facts),
      ),
    ]);
  }

  // ------------------------------------------------------------------ what is covered

  /// The pages of [sections] someone has to look at before they can be sent. [again]: also those read before.
  List<CapturePage> pagesToCover(Iterable<CaptureSection> sections, {bool again = false}) => [
        for (final s in sections)
          for (final p in pagesIn(s))
            if ((again || !isRead(p)) && !(p.cover?.mayLeave(alone: !settings.checkCovers) ?? false)) p,
      ];

  /// Looks through pages that have not been yet.
  void findCovers(Iterable<CapturePage> pages) {
    for (final p in pages) {
      if (p.cover == null) _enqueue(p.id);
    }
  }

  /// The user looked at the page and agreed with [boxes].
  Future<void> setCover(String id, List<CoverBox> boxes) async {
    final p = page(id);
    if (p == null) return;
    await _guard(() => _save([p.copyWith(cover: () => PageCover(boxes, nameFound: p.cover?.nameFound ?? false, checked: true))]),
        'What you covered could not be saved.');
    _notify();
  }

  // ------------------------------------------------------------------ printed or handwritten

  RoutePolicy get _policy => _readQueue?.policy ?? RoutePolicy.builtIn;

  /// How a page will be read. Null while it is still being measured.
  Writing? writingOf(CapturePage p) =>
      p.writingChoice == null && p.printedLetters == null && !_policy.isFixed(p.section) ? null : _policy.writingOf(p);

  /// False where every page is read the same way (ICU sheets), and once the page is read.
  bool canSetWriting(CapturePage p) => !_policy.isFixed(p.section) && !isRead(p);

  /// The user says how a page is written; null goes back to what was measured. Returns the choice it had, for Undo.
  Future<Writing?> setWriting(String id, Writing? writing) async {
    final p = page(id);
    if (p == null) return null;
    await _guard(() async {
      await _save([p.copyWith(writingChoice: () => writing)]);
      await _readQueue?.reroute(id);
    }, 'This could not be changed.');
    _notify();
    return p.writingChoice;
  }

  // ------------------------------------------------------------------ looks and thumbnails

  final _thumbs = _Lru<String, Uint8List>(48);

  /// The page as the reader will see it (chosen look), or the original while the look is being made.
  Future<Uint8List?> lookBytes(String id) async {
    final cached = _thumbs[id];
    if (cached != null) return cached;
    final p = page(id);
    if (p == null) return null;
    try {
      final bytes = await _vault.get(p.lookFile) ?? await _vault.get(p.originalFile);
      if (bytes != null) _thumbs[id] = bytes;
      return bytes;
    } catch (e) {
      debugPrint('Capture: page could not be opened: $e');
      return null;
    }
  }

  /// Sets the default look of a section; pages that follow the default are remade in the new look.
  Future<void> setDefaultLook(CaptureSection s, Look look) async {
    await _guard(() async {
      final session = await _ensureSession();
      _session = session.copyWith(defaultLooks: {...session.defaultLooks, s: look});
      await _repo.saveSession(_session!);
      final changed = [
        for (final p in pagesIn(s))
          if (!p.lookSet && p.look != look) p.copyWith(look: look, cover: () => null),
      ];
      await _save(changed);
      for (final p in changed) {
        _enqueue(p.id);
      }
    }, 'The look could not be changed.');
    _notify();
  }

  /// Sets one page's look (the user chose it, so it no longer follows the section default).
  /// Returns the look it had, for Undo.
  Future<({Look look, bool lookSet})?> setPageLook(String id, Look look) async {
    final p = page(id);
    if (p == null || (p.look == look && p.lookSet)) return null;
    final before = (look: p.look, lookSet: p.lookSet);
    await _guard(() async {
      await _save([p.copyWith(look: look, lookSet: true, cover: () => p.look == look ? p.cover : null)]);
      _enqueue(id);
    }, 'The look could not be changed.');
    _notify();
    return before;
  }

  /// Puts a page's look back (Undo).
  Future<void> restorePageLook(String id, ({Look look, bool lookSet}) before) async {
    final p = page(id);
    if (p == null) return;
    await _guard(() async {
      await _save([p.copyWith(look: before.look, lookSet: before.lookSet, cover: () => null)]);
      _enqueue(id);
    }, 'The look could not be changed back.');
    _notify();
  }

  /// Turns a page a quarter clockwise. Only the copy the reader reads is remade; the photo is kept as taken.
  Future<void> rotatePage(String id) async {
    final p = page(id);
    if (p == null) return;
    await _guard(() async {
      await _save([p.copyWith(quarterTurns: p.quarterTurns + 1, printedLetters: () => null, cover: () => null)]);
      _enqueue(id);
      await _touch();
    }, 'The page could not be turned.');
    _notify();
  }

  Future<void> saveSettings(CaptureSettings s) async {
    settings = s;
    await _guard(() => _repo.saveSettings(s), 'The setting could not be saved.');
    _notify();
  }

  // ------------------------------------------------------------------ organising

  Future<void> reorder(CaptureSection s, int from, int to) async {
    await _guard(() async {
      await _save(PageOps.reorder(_pages, s, from, to));
      await _touch();
    }, 'The new order could not be saved.');
    _notify();
  }

  /// Moves pages to the end of [target]. Returns the pages as they were, for [undoMove].
  Future<List<CapturePage>> move(Set<String> ids, CaptureSection target) async {
    final before = _pages.where((p) => ids.contains(p.id)).toList();
    await _guard(() async {
      await _save(PageOps.move(_pages, ids, target));
      await _touch();
    }, 'The pages could not be moved.');
    _notify();
    return before;
  }

  /// Puts moved pages back exactly where they were.
  Future<void> undoMove(List<CapturePage> before) async {
    await _guard(() async {
      await _save(PageOps.restore(_pages, before));
      await _touch();
    }, 'The pages could not be moved back.');
    _notify();
  }

  /// Removes pages. Their photos are kept until [commitRemove], so [undoRemove] can bring them back.
  Future<List<CapturePage>> remove(Set<String> ids) async {
    var removed = <CapturePage>[];
    await _guard(() async {
      final r = PageOps.remove(_pages, ids);
      removed = r.removed;
      await _repo.deletePages(ids);
      _pages = _pages.where((p) => !ids.contains(p.id)).toList();
      await _save(r.changed);
      justAdded.removeAll(ids);
      await _touch();
    }, 'The pages could not be deleted.');
    _notify();
    return removed;
  }

  Future<void> undoRemove(List<CapturePage> removed) async {
    await _guard(() async {
      _pages = [..._pages, ...removed.where((r) => page(r.id) == null)];
      await _save(PageOps.restore(_pages, removed));
      await _touch();
    }, 'The pages could not be brought back.');
    _notify();
  }

  /// Deletes the photos of removed pages for good (the Undo time is over).
  Future<void> commitRemove(List<CapturePage> removed) async {
    for (final p in removed) {
      _thumbs.remove(p.id);
    }
    await _guard(() => _vault.delete([for (final p in removed) ...[p.originalFile, p.lookFile]]), null);
  }

  /// Deletes every page and photo of this session. Values already in the record are not touched.
  Future<void> deleteAll() async {
    final s = _session;
    if (s == null) return;
    await _guard(() async {
      await _vault.delete([for (final p in _pages) ...[p.originalFile, p.lookFile]]);
      await _repo.deleteSession(s.id);
      _queue.clear();
      _thumbs.clear();
      _pages = [];
      _session = null;
      leftAt = null;
      justAdded.clear();
    }, 'The pages could not be deleted.');
    _notify();
  }

  Future<void> markIcuTipsSeen() async {
    settings = settings.copyWith(icuTipsSeen: true);
    await _guard(() => _repo.saveSettings(settings), null);
  }

  // ------------------------------------------------------------------ reading (design v4 screens 33-39)

  Map<CaptureSection, SectionRead> _reads = {};
  final Map<CaptureSection, ReadResult> _results = {};
  int _seenRevision = -1;

  void _onQueue() {
    final q = _readQueue;
    if (q == null) return;
    if (q.revision != _seenRevision) {
      _seenRevision = q.revision;
      unawaited(_loadReads());
    } else {
      _notify(); // page progress only
    }
  }

  Future<void> _loadReads() async {
    final s = _session;
    if (s == null) return;
    try {
      _reads = {for (final r in await _repo.sectionReads(s.id)) r.section: r};
      _results.clear();
    } catch (e) {
      debugPrint('Capture: reading state could not be loaded: $e');
    }
    _notify();
  }

  bool get canRead => _readQueue != null;

  /// False while no AI has been added in Settings.
  Future<bool> get readerSetUp async => await _readQueue?.readerSetUp ?? false;
  SectionRead? readOf(CaptureSection s) => _reads[s];
  ReadState stateOf(CaptureSection s) => _reads[s]?.state ?? ReadState.notRead;
  (int, int)? progressOf(CaptureSection s) => _session == null ? null : _readQueue?.progress(_session!.id, s);

  /// The reader's result for a section, parsed once.
  ReadResult? resultOf(CaptureSection s) {
    final raw = _reads[s]?.result;
    if (raw == null) return null;
    return _results[s] ??= ReadResult.from(raw);
  }

  bool isRead(CapturePage p) => _reads[p.section]?.readPageIds.contains(p.id) ?? false;

  /// Pages added to a section after it was read.
  List<CapturePage> newPagesIn(CaptureSection s) =>
      resultOf(s) == null ? const [] : pagesIn(s).where((p) => !isRead(p)).toList();

  /// Sections that have pages but are not fully read.
  List<CaptureSection> get unreadSections => [
        for (final s in CaptureSection.values)
          if (pagesIn(s).isNotEmpty && (stateOf(s) != ReadState.read || newPagesIn(s).isNotEmpty)) s,
      ];

  /// Every section with pages has been read (Review all values becomes available).
  bool get allRead => total > 0 && unreadSections.isEmpty;

  Future<void> read(CaptureSection s) async {
    final q = _readQueue;
    if (q == null) return;
    await _guard(() async {
      final session = await _ensureSession();
      await q.enqueue(session.id, s);
    }, 'This section could not be put in line for reading.');
  }

  Future<void> readAll() async {
    for (final s in unreadSections) {
      if (stateOf(s) != ReadState.waiting && stateOf(s) != ReadState.reading) await read(s);
    }
  }

  Future<void> cancelRead(CaptureSection s) async {
    final session = _session;
    if (session == null) return;
    await _guard(() async => _readQueue?.cancel(session.id, s), null);
  }

  /// Reads the whole section again from the start; values and checks in this section are cleared.
  Future<void> readAgain(CaptureSection s) async {
    final session = _session;
    if (session == null) return;
    await _guard(() async {
      await _repo.saveSectionRead(SectionRead.initial(session.id, s, _now().toUtc()));
      await _loadReads();
      await _readQueue?.enqueue(session.id, s, fresh: true);
    }, 'This section could not be read again.');
  }

  // -- the doctor's check of a section

  /// Values as they stand: the reader's, with the doctor's changes (a removed value is gone).
  Map<String, Object?> valuesOf(CaptureSection s) {
    final out = {...?resultOf(s)?.values};
    for (final e in (_reads[s]?.edits ?? const <String, Object?>{}).entries) {
      if (e.key.startsWith('_')) continue;
      if (e.value == null) {
        out.remove(e.key);
      } else {
        out[e.key] = e.value;
      }
    }
    return out;
  }

  /// The ICU stay as it stands: the doctor's checked rows, with any newer reading of unchecked rows.
  Map<String, Object?>? icuOf(CaptureSection s) {
    final edited = _reads[s]?.edits['_icu'];
    final read = _withoutRemoved(resultOf(s)?.icu, _removedIcu(s));
    if (edited is! Map) return read;
    final mine = edited.cast<String, Object?>();
    return read == null ? mine : mergeIcu(mine, read, const {}).icu;
  }

  Set<String> confirmedOf(CaptureSection s) => _reads[s]?.confirmed ?? const {};

  /// Values not yet confirmed (red and amber).
  int toCheckCount(CaptureSection s) {
    final confirmed = confirmedOf(s);
    var n = valuesOf(s).keys.where((k) => !confirmed.contains(k)).length;
    final icu = icuOf(s);
    if (icu != null) {
      if (icu['arrival_ok'] == false) n++;
      for (final list in const ['readings', 'events', 'labs', 'fluids']) {
        n += [for (final r in (icu[list] as List? ?? const [])) if (r is Map && r['ok'] == false) r].length;
      }
    }
    return n;
  }

  int valueCount(CaptureSection s) {
    var n = valuesOf(s).length;
    final icu = icuOf(s);
    if (icu != null) {
      for (final list in const ['readings', 'events', 'labs', 'fluids']) {
        n += (icu[list] as List? ?? const []).length;
      }
    }
    return n;
  }

  Future<void> _change(CaptureSection s, SectionRead Function(SectionRead r) change, String failure) async {
    final session = _session;
    if (session == null) return;
    await _guard(() async {
      final latest = (await _repo.sectionReads(session.id)).where((r) => r.section == s).firstOrNull;
      if (latest == null) return;
      await _repo.saveSectionRead(change(latest).copyWith(updatedAt: _now().toUtc()));
      await _touch();
      await _loadReads();
    }, failure);
  }

  /// The doctor typed or changed a value; [confirm] marks it checked at the same time ("Save and confirm").
  Future<void> setValue(CaptureSection s, String key, Object? value, {bool confirm = true}) => _change(
      s,
      (r) => r.copyWith(
            edits: {...r.edits, key: value},
            confirmed: confirm ? {...r.confirmed, key} : ({...r.confirmed}..remove(key)),
          ),
      'The value could not be saved.');

  Future<void> removeValue(CaptureSection s, String key) => _change(
      s,
      (r) => r.copyWith(edits: {...r.edits, key: null}, confirmed: {...r.confirmed}..remove(key)),
      'The value could not be removed.');

  Future<void> confirm(CaptureSection s, Iterable<String> keys) =>
      _change(s, (r) => r.copyWith(confirmed: {...r.confirmed, ...keys}), 'The values could not be confirmed.');

  Future<void> unconfirm(CaptureSection s, String key) =>
      _change(s, (r) => r.copyWith(confirmed: {...r.confirmed}..remove(key)), 'This could not be changed.');

  static const _icuLists = ['readings', 'events', 'labs', 'fluids'];

  static Iterable<String> _icuIds(Map<String, Object?>? icu) sync* {
    for (final list in _icuLists) {
      for (final r in (icu?[list] as List? ?? const [])) {
        if (r is Map) yield IcuFlag.idOf(list, r.cast<String, Object?>());
      }
    }
  }

  /// Rows the doctor deleted or moved to another time; the reading must not bring them back.
  Set<String> _removedIcu(CaptureSection s) => {for (final id in (_reads[s]?.edits['_icu_removed'] as List? ?? const [])) '$id'};

  static Map<String, Object?>? _withoutRemoved(Map<String, Object?>? icu, Set<String> removed) => icu == null || removed.isEmpty
      ? icu
      : {
          ...icu,
          for (final list in _icuLists)
            if (icu[list] is List)
              list: [
                for (final r in icu[list] as List)
                  if (r is! Map || !removed.contains(IcuFlag.idOf(list, r.cast<String, Object?>()))) r,
              ],
        };

  /// The ICU stay after the doctor's changes in the grid (rows they checked carry ok: true).
  Future<void> setIcu(CaptureSection s, Map<String, Object?>? icu) {
    final now = _icuIds(icu).toSet();
    final removed = {..._removedIcu(s), ..._icuIds(icuOf(s))}.difference(now);
    return _change(s, (r) => r.copyWith(edits: {...r.edits, '_icu': icu, '_icu_removed': [...removed]}), 'The ICU change could not be saved.');
  }

  // ------------------------------------------------------------------ hand-off (design v4 screens 40-41)

  /// Every read section's values together, for the app's Import review.
  CaptureHandoff handoff() {
    final values = <String, Object?>{};
    final from = <String, CaptureSection>{};
    final confirmed = <String>{};
    final uncertain = <String>{};
    final sources = <String, String>{};
    final problems = <String>[];
    var sections = 0;
    for (final s in CaptureSection.values) {
      final r = resultOf(s);
      if (r == null) continue;
      sections++;
      final conf = confirmedOf(s);
      final read = _reads[s];
      for (final e in valuesOf(s).entries) {
        final k = e.key;
        final label = Fields.byKey[k]?.label ?? k;
        final mine = conf.contains(k);
        if (values.containsKey(k) && '${values[k]}' != '${e.value}') {
          final other = from[k]!;
          final otherConfirmed = confirmed.contains(k);
          final takeThis = mine && !otherConfirmed;
          problems.add('$label: ${other.title} says ${values[k]}, ${s.title} says ${e.value}. '
              '${takeThis ? s.title : other.title} was kept; check it.');
          if (!takeThis) {
            if (mine && otherConfirmed) confirmed.remove(k);
            continue;
          }
        } else if (values.containsKey(k)) {
          if (mine) confirmed.add(k);
          continue;
        }
        values[k] = e.value;
        from[k] = s;
        if (mine) {
          confirmed.add(k);
          uncertain.remove(k);
        } else {
          confirmed.remove(k);
          if (r.evidenceFor(k).status == Evidence.red) uncertain.add(k);
        }
        final src = r.evidenceFor(k).sources.firstOrNull;
        if (src != null && read != null) {
          sources[k] = '${s.title}, photo ${src.page}${src.asWritten == null ? '' : ': “${src.asWritten}”'}';
        } else if (read != null) {
          sources[k] = s.title;
        }
      }
      problems.addAll(r.problems);
    }
    final icu = icuOf(CaptureSection.icu);
    return CaptureHandoff(
      result: ImportResult(values, problems, uncertain, null, icu: icu),
      sources: sources,
      confirmed: confirmed,
      intro: 'Values from ${sections == 1 ? '1 section' : '$sections sections'}, put together from all their pages.',
      photos: total,
    );
  }

  /// After the values were added to the record: photos are deleted (unless the doctor keeps them) and the session
  /// ends. Returns how many photos were deleted.
  Future<int> finishAfterReview() async {
    final s = _session;
    if (s == null) return 0;
    var deleted = 0;
    await _guard(() async {
      if (settings.keepPhotosAfterConfirming) {
        _session = s.copyWith(state: SessionState.done, updatedAt: _now().toUtc());
        await _repo.saveSession(_session!);
        return;
      }
      deleted = _pages.length;
      await _vault.delete([for (final p in _pages) ...[p.originalFile, p.lookFile]]);
      await _repo.deleteSession(s.id);
      _queue.clear();
      _thumbs.clear();
      _pages = [];
      _reads = {};
      _results.clear();
      _session = null;
    }, 'The photos could not all be deleted now; they will be removed automatically.');
    _notify();
    return deleted;
  }

  // ------------------------------------------------------------------ helpers

  /// Saves pages and updates the list in memory.
  Future<void> _save(List<CapturePage> changed) async {
    if (changed.isEmpty) return;
    await _repo.savePages(changed);
    final byId = {for (final c in changed) c.id: c};
    _pages = [for (final p in _pages) byId[p.id] ?? p];
  }

  Future<void> _guard(Future<void> Function() action, String? failure) async {
    try {
      await action();
    } catch (e, st) {
      debugPrint('Capture: $e\n$st');
      if (failure != null) message = failure;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _readQueue?.removeListener(_onQueue);
    super.dispose();
  }
}

/// Progress of splitting a file into pages.
class AddProgress {
  const AddProgress(this.label, this.done, this.total);
  final String label;
  final int done;
  final int? total;
}

/// A small least-recently-used cache.
class _Lru<K, V> {
  _Lru(this.capacity);
  final int capacity;
  final _map = <K, V>{}; // keeps insertion order

  V? operator [](K key) {
    final v = _map.remove(key);
    if (v != null) _map[key] = v;
    return v;
  }

  void operator []=(K key, V value) {
    _map.remove(key);
    _map[key] = value;
    while (_map.length > capacity) {
      _map.remove(_map.keys.first);
    }
  }

  void remove(K key) => _map.remove(key);
  void clear() => _map.clear();
}
