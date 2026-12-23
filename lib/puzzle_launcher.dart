// The shared "tap a painting → play" flow: normally tap → size sheet →
// game, used by the home screen's daily card and grid, and by My Puzzles.
// The home continue card enters with [startPuzzleFlow]'s `resumeSize` and
// skips the sheet — the one sheet-less launch path.

import 'package:flutter/material.dart';

import 'analytics.dart';
import 'app_settings.dart';
import 'daily_puzzle.dart';
import 'daily_run.dart';
import 'daily_streak.dart';
import 'game_screen.dart';
import 'puzzle_catalog.dart';
import 'puzzle_completion.dart';
import 'puzzle_save.dart';
import 'studio_surfaces.dart';
import 'studio_theme.dart';

const _saveStore = SharedPreferencesSaveStore();
const _completionStore = SharedPreferencesCompletionStore();
const _settingsStore = SharedPreferencesAppSettingsStore();

/// The intact save of [image] at [size], or null for a missing or corrupt
/// one — "intact" is the size sheet's bar for an "In progress" row.
Future<PuzzleSaveState?> _intactSaveFor(
  PuzzleImage image,
  PuzzleSize size,
) async {
  final save = await _saveStore.load(
    puzzleSaveKey(imageId: image.id, columns: size.columns, rows: size.rows),
  );
  return (save?.isConsistentFor(size.pieceCount) ?? false) ? save : null;
}

/// Whether one tap may reopen [image]'s run at [size] WITHOUT the sheet.
/// Stricter than the sheet's bar: the save must also be stamped against the
/// current catalog resolution, because the game's scale guard starts any
/// other width fresh — and a button that said Resume must never do that.
/// Width-mismatched (or pre-stamp) saves fall back to the sheet instead.
Future<bool> _canResumeDirectly(PuzzleImage image, PuzzleSize size) async {
  final save = await _intactSaveFor(image, size);
  return save?.resumableAtCurrentResolution ?? false;
}

/// The daily card's Continue bar: today's slot run of the launched
/// painting at the size the card promised. Anything else (slot gone,
/// stale, another painting after a catalog reshuffle, resized, other size)
/// falls back to the sheet, where the only button is an honest fresh
/// Start.
Future<bool> _canResumeDailyDirectly(
  PuzzleImage image,
  PuzzleSize size,
  DateTime now,
) async {
  final slot = await loadDailyRun(_saveStore);
  return slot != null &&
      dailyRunResumable(slot, now, image.id) &&
      slot.size == size;
}

/// Sizes of [image] that have a saved game to resume.
Future<Set<PuzzleSize>> _savedSizesFor(PuzzleImage image) async {
  final savedSizes = <PuzzleSize>{};
  for (final size in puzzleSizes) {
    if (await _intactSaveFor(image, size) != null) {
      savedSizes.add(size);
    }
  }
  return savedSizes;
}

/// Sizes of [image] that were finished at least once.
Future<Set<PuzzleSize>> _completedSizesFor(PuzzleImage image) async {
  final completedSizes = <PuzzleSize>{};
  for (final size in puzzleSizes) {
    final completed = await _completionStore.isCompletedForGrid(
      imageId: image.id,
      columns: size.columns,
      rows: size.rows,
    );
    if (completed) {
      completedSizes.add(size);
    }
  }
  return completedSizes;
}

/// True while a launch is between its first tap and its blocking route
/// being up — the size sheet, or the game route itself on a direct resume.
/// The store reads before either yield to the event loop, so a double-tap
/// (or a two-finger tap on two cards) would otherwise pass that gap twice
/// and stack a second sheet or game. Each path clears the flag in the same
/// synchronous step that pushes its route (no await can come between), so
/// the hand-over from flag to route barrier has no gap; it is NOT held for
/// the whole flow — a flow abandoned mid-route (tests tear screens down
/// constantly) must not jam the guard for every later launch.
var _launchInFlight = false;

/// Resolves both status sets, then opens the size sheet. Returns the chosen
/// size, or null when the sheet was dismissed or the host screen removed.
Future<PuzzleSize?> _pickSizeFromSheet(
  BuildContext context,
  PuzzleImage image, {
  required bool daily,
}) async {
  // Resolve each size's state BEFORE opening the sheet, so the sheet
  // itself stays plain synchronous UI (an async lookup inside its build
  // would re-trigger itself on every rebuild). The daily challenge is its
  // own world: its sheet shows no library statuses — every size is a
  // plain fresh Start (a resumable slot never reaches the sheet; the card
  // offers Continue and resumes it directly).
  final inProgressSizes = daily
      ? const <PuzzleSize>{}
      : await _savedSizesFor(image);
  final completedSizes = daily
      ? const <PuzzleSize>{}
      : await _completedSizesFor(image);
  if (!context.mounted) {
    return null;
  }

  final choice = showModalBottomSheet<PuzzleSize>(
    context: context,
    // The sheet paints its own floating card (v8 `.sheetcard`); the route
    // contributes nothing but the scrim.
    backgroundColor: Colors.transparent,
    elevation: 0,
    // The v8 dim: the ink scrim at 35%, not Material's cold black.
    barrierColor: StudioColors.scrim.withValues(alpha: 0.35),
    // The default half-screen cap would crowd out the framed preview. The
    // height cap moves inside the sheet (a LayoutBuilder), so it tracks
    // rotation and window resizes while the sheet is open — a constraint
    // passed here is frozen at open time.
    isScrollControlled: true,
    // Passing constraints at all discards Material 3's defaults, so the
    // 640 width cap must come along explicitly or wide screens get an
    // edge-to-edge sheet.
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => _PuzzleSizePicker(
      image: image,
      inProgressSizes: inProgressSizes,
      completedSizes: completedSizes,
    ),
  );
  // The sheet's route is pushed; its barrier now owns re-entry blocking.
  _launchInFlight = false;
  return choice;
}

/// A follow-up the finished flow asks of its host screen. Null is the
/// usual plain exit.
enum PuzzleFlowRequest {
  /// The journey-unlock card's "See the collection": the host should ask
  /// the shell to open My Puzzles → Collection.
  openCollection,
}

/// Opens the size sheet for [image] and, if a size is chosen, runs the game —
/// chaining straight into each "Next puzzle" pick at the same size until the
/// player exits. Returns once the player is truly back, so callers can
/// refresh their state — plus the [PuzzleFlowRequest] the exit asked for,
/// if any.
///
/// [resumeSize] (the home continue card) skips the sheet and reopens that
/// size's run in one tap — but only while its save is intact AND written at
/// the current photo resolution; anything else falls back to the sheet, so
/// the tap can never silently restart.
Future<PuzzleFlowRequest?> startPuzzleFlow(
  BuildContext context,
  PuzzleImage image, {
  required LaunchSource source,
  DateTime Function()? clock,
  // One bundle so fixture-driven flows stay fixtures across every chained
  // hop, not just the first screen.
  PuzzleCatalogs catalogs = const PuzzleCatalogs(),
  PuzzleSize? resumeSize,
}) async {
  if (_launchInFlight) {
    return null;
  }
  _launchInFlight = true;
  try {
    // The run belongs to the day the player tapped, even if the size sheet
    // below stays open across midnight.
    var startedDay = dayKey((clock ?? DateTime.now)());
    // Read once here so GameScreen stays synchronous; mid-game settings
    // changes apply from the next puzzle on.
    var settings = await _settingsStore.load();
    if (!context.mounted) {
      return null;
    }
    // The daily challenge plays in its own private slot; only its FIRST
    // screen is the challenge — "Next puzzle" hops below are plain
    // library runs.
    final isDaily = source == LaunchSource.daily;
    final PuzzleSize? pickedSize;
    final canResume =
        resumeSize != null &&
        (isDaily
            ? await _canResumeDailyDirectly(
                image,
                resumeSize,
                (clock ?? DateTime.now)(),
              )
            : await _canResumeDirectly(image, resumeSize));
    if (canResume) {
      pickedSize = resumeSize;
    } else {
      if (!context.mounted) {
        return null;
      }
      pickedSize = await _pickSizeFromSheet(context, image, daily: isDaily);
    }
    // The sheet can be dismissed, or the host screen removed while it is
    // open.
    if (pickedSize == null || !context.mounted) {
      return null;
    }
    if (isDaily && !canResume) {
      // The player committed to a FRESH challenge: whatever sits in the
      // slot (yesterday's spared run, a reshuffled painting's leftovers)
      // must not be resurrected by the game's load — a "Start" button that
      // silently resumes is the exact bug the slot model was built
      // against, and a size-matching leftover would otherwise restore.
      //
      // But a FINISHED leftover is the retry vehicle for a wedged credit
      // write (its only one — the slot has no Resume row). Settle it before
      // clearing, or this delete would burn the owed streak day. Settle
      // retries the record writes and deletes the slot itself on success;
      // the unconditional delete below still clears an unfinished leftover,
      // or a finish whose credit grace has already passed.
      final leftover = await loadDailyRun(_saveStore);
      if (leftover != null && leftover.isFinished) {
        await settleFinishedDailyRun(
          _saveStore,
          leftover,
          (clock ?? DateTime.now)(),
        );
      }
      await _saveStore.delete(dailyRunSaveKey);
      // Second chance for the day's pin (best-effort at resolve time): the
      // pin is what keeps the day's pick — and so this run's Continue —
      // stable across refreshes; without it the resolver must lean on its
      // active-run rescue. Never overwrites an existing pin: a stale
      // pre-midnight card must not rebrand a day whose pick is already
      // settled.
      const streakStore = SharedPreferencesDailyStreakStore();
      if (!(await streakStore.pinnedPicks()).containsKey(startedDay)) {
        await streakStore.pinPick(startedDay, image.id);
      }
      if (!context.mounted) {
        return null;
      }
    }
    // Rebound: [pickedSize]'s promotion does not carry into the route
    // builder closure below (it is assigned inside this try), but an
    // initialized final local's does.
    final selectedSize = pickedSize;

    var current = image;
    var launchSource = source;
    while (true) {
      Analytics.instance.puzzleStarted(
        puzzleId: current.id,
        pieceCount: selectedSize.pieceCount,
        source: launchSource,
      );
      // The game screen pops with the painting the player chose via the
      // completion card's "Next puzzle" button, an [OpenCollectionRequest]
      // from the journey card, or null on a plain exit.
      final pushed = Navigator.push<Object>(
        context,
        MaterialPageRoute<Object>(
          builder: (_) => GameScreen(
            image: current,
            size: selectedSize,
            clock: clock,
            startedDay: startedDay,
            isDailyChallenge: launchSource == LaunchSource.daily,
            settings: settings,
            catalogs: catalogs,
          ),
        ),
      );
      // push inserted the route synchronously; the game screen now owns
      // re-entry blocking. A no-op after the sheet path (already cleared
      // when its sheet went up), load-bearing for the direct-resume path.
      _launchInFlight = false;
      final next = await pushed;
      if (next is OpenCollectionRequest) {
        // Ends the chain; the host forwards this to the shell (and checks
        // its own mounted state, so no context guard here).
        return PuzzleFlowRequest.openCollection;
      }
      if (next is! PuzzleImage || !context.mounted) {
        return null;
      }
      Analytics.instance.nextPuzzleAccepted(puzzleId: next.id);
      current = next;
      launchSource = LaunchSource.nextChain;
      // The player commits to the new run now, not when the chain began.
      startedDay = dayKey((clock ?? DateTime.now)());
      settings = await _settingsStore.load();
      if (!context.mounted) {
        return null;
      }
    }
  } finally {
    _launchInFlight = false;
  }
}

/// The size the sheet opens on: a resumable run first (resuming is the
/// likeliest next action), else the smallest size not finished yet, else
/// the smallest size.
@visibleForTesting
PuzzleSize initialSheetSize({
  required Set<PuzzleSize> inProgress,
  required Set<PuzzleSize> completed,
}) {
  for (final size in puzzleSizes) {
    if (inProgress.contains(size)) {
      return size;
    }
  }
  for (final size in puzzleSizes) {
    if (!completed.contains(size)) {
      return size;
    }
  }
  return puzzleSizes.first;
}

/// What launching a size will do. Derived once per size so the row's
/// status word and its action verb can never disagree.
enum _SizeStatus {
  resume('Resume'),
  replay('Play again'),
  fresh('Start');

  const _SizeStatus(this.action);

  /// The verb on the row: tapping the row does exactly this.
  final String action;
}

/// The size sheet: the painting in its cream-mat frame and one row per
/// size. Each row names its own action (Resume / Play again / Start) and a
/// single tap launches it — players expected a row tap to start the game
/// (owner, 2026-12-22). Safe because no row can lose progress: Resume only
/// continues a save, and Play again only appears where nothing is saved.
class _PuzzleSizePicker extends StatefulWidget {
  const _PuzzleSizePicker({
    required this.image,
    required this.inProgressSizes,
    required this.completedSizes,
  });

  final PuzzleImage image;

  /// Sizes of this image that have a saved game to resume.
  final Set<PuzzleSize> inProgressSizes;

  /// Sizes of this image that were finished at least once.
  final Set<PuzzleSize> completedSizes;

  @override
  State<_PuzzleSizePicker> createState() => _PuzzleSizePickerState();
}

class _PuzzleSizePickerState extends State<_PuzzleSizePicker> {
  /// The likely next pick, ringed in flame as a hint.
  late final PuzzleSize _suggested = initialSheetSize(
    inProgress: widget.inProgressSizes,
    completed: widget.completedSizes,
  );

  /// Marks the suggested row so it can be revealed on open.
  final _suggestedRowKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    // The list always opens at the top, but the suggested size can sit
    // below the fold in a short window — reveal it. showOnScreen scrolls
    // minimally and is a no-op when the row is already visible.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _suggestedRowKey.currentContext?.findRenderObject()?.showOnScreen();
    });
  }

  _SizeStatus _statusFor(PuzzleSize size) {
    // "In progress" wins over "Completed" (owner's call): resuming is the
    // next action, and a resume can never silently restart anything.
    if (widget.inProgressSizes.contains(size)) {
      return _SizeStatus.resume;
    }
    if (widget.completedSizes.contains(size)) {
      return _SizeStatus.replay;
    }
    return _SizeStatus.fresh;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      // Measured here, not at showModalBottomSheet time, so the cap tracks
      // rotation and window resizes while the sheet is open.
      child: LayoutBuilder(
        builder: (context, viewport) {
          final maxSheetHeight = viewport.maxHeight * 0.75;
          return ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxSheetHeight),
            // The v8 sheet is a floating sticker card, not an edge-to-edge
            // sheet: breathing room on all sides, the full border, and the
            // deepest card shadow in the app (it covers the board).
            child: Container(
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              decoration: const BoxDecoration(
                color: StudioColors.card,
                borderRadius: BorderRadius.all(Radius.circular(20)),
                border: Border.fromBorderSide(
                  BorderSide(
                    color: StudioColors.structureInk,
                    width: PaintedCard.borderWidth,
                  ),
                ),
                boxShadow: [PaintedCard.floatShadow],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // The grab handle (v8 `.grab`) — pure decoration.
                  ExcludeSemantics(
                    child: Center(
                      child: Container(
                        width: 44,
                        height: 5,
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: StudioColors.structureInk.withValues(
                            alpha: 0.35,
                          ),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
                  // Title, preview, and rows all share one scroll view, so
                  // even enormous accessibility text can only push content
                  // behind the fold — never out of existence.
                  Flexible(
                    // Not a lazy ListView: offscreen rows must exist up
                    // front for the open-time reveal and screen readers
                    // (a shrink-wrapped list ignores cacheExtent and
                    // builds only visible rows), and the list is tiny.
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            widget.image.title,
                            style: theme.textTheme.titleLarge,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                          // A glance at the photo is enough (owner's call);
                          // on short screens it cedes space to the rows.
                          Center(
                            child: _framedPreview(
                              theme,
                              side: (maxSheetHeight * 0.25).clamp(0.0, 120.0),
                            ),
                          ),
                          const SizedBox(height: 14),
                          // One row per size (owner's pick over chips) —
                          // extra catalog sizes later just mean more rows.
                          for (final (index, size) in puzzleSizes.indexed) ...[
                            if (index > 0) const SizedBox(height: 8),
                            _SizeOption(
                              key: size == _suggested ? _suggestedRowKey : null,
                              image: widget.image,
                              size: size,
                              suggested: size == _suggested,
                              status: _statusFor(size),
                              onTap: () => Navigator.pop(context, size),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _framedPreview(ThemeData theme, {required double side}) {
    // A fixed square, not a Flexible slot: flex shares would leave the
    // frame below its cap on phones and strand blank space around it on
    // tablets. Square matches the catalog; anything else is cover-cropped.
    return SizedBox.square(
      dimension: side,
      child: FramedArt(
        child: ColoredBox(
          color: StudioColors.card,
          child: Image.asset(
            widget.image.assetPath,
            fit: BoxFit.cover,
            cacheWidth: TiltedPhotoCard.thumbnailCacheWidth,
            // Same fallback as the photo grids: a failed decode shows the
            // title instead of an anonymous blank frame.
            errorBuilder: (context, _, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  widget.image.title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One size row: piece count on the left, then the status in a plain word
/// (owner's call — icon marks read as vague), then the action the tap
/// takes. The whole row is the launch button.
class _SizeOption extends StatelessWidget {
  const _SizeOption({
    super.key,
    required this.image,
    required this.size,
    required this.suggested,
    required this.status,
    required this.onTap,
  });

  final PuzzleImage image;
  final PuzzleSize size;

  /// The likely next pick: ringed in flame, its action word in flame.
  final bool suggested;
  final _SizeStatus status;
  final VoidCallback onTap;

  static const _radius = BorderRadius.all(Radius.circular(12));

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: _radius,
      side: suggested
          // The suggested row rings in flame (v8 `.srow.sel`).
          ? const BorderSide(color: StudioColors.tomato, width: 2.5)
          : const BorderSide(color: StudioColors.structureInk, width: 2),
    );
    return DecoratedBox(
      // Side-less shape: this box exists only to carry the hard offset
      // shadow — the Material below paints the border, and giving both
      // the sided shape would stroke it twice.
      decoration: ShapeDecoration(
        shape: const RoundedRectangleBorder(borderRadius: _radius),
        // The suggested lift is flame too — ring and shadow speak as one
        // (v8 `.srow.sel`: 3,3 flame).
        shadows: suggested
            ? const [
                BoxShadow(color: StudioColors.tomato, offset: Offset(3, 3)),
              ]
            : const [],
      ),
      child: Material(
        color: StudioColors.card,
        shape: shape,
        child: InkWell(
          onTap: onTap,
          borderRadius: _radius,
          // The labeled node below owns the activation; without this the
          // InkWell adds a second, unlabeled tap stop per row for screen
          // readers and switch access.
          excludeFromSemantics: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: LayoutBuilder(
              builder: (context, constraints) {
                // Half the row at most for the action word.
                final actionMaxWidth = constraints.maxWidth / 2;
                return Row(
                  children: [
                    // Count and status stack, so a narrow phone or big text
                    // never squeezes three words onto one line.
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            // The stable e2e hook. The labeled node must own the
                            // activation too — screen readers send their tap
                            // here.
                            identifier:
                                'puzzle-size-${image.id}-'
                                '${size.columns}x${size.rows}',
                            // The action rides in the label: a screen reader
                            // must hear what the tap does, as a sighted player
                            // reads it.
                            label:
                                '${size.pieceCount} pieces, ${status.action}',
                            // The flame ring is visual only; say it too.
                            hint: suggested ? 'Suggested' : null,
                            button: true,
                            onTap: onTap,
                            child: ExcludeSemantics(
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: '${size.pieceCount}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const TextSpan(text: ' pieces'),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          // The Maestro e2e flow (resume_after_restart.yaml)
                          // asserts these exact status texts — change them
                          // together.
                          if (status == _SizeStatus.resume)
                            Semantics(
                              // Identify this size's status independently of the
                              // daily card's status text.
                              identifier:
                                  'puzzle-in-progress-${image.id}-'
                                  '${size.columns}x${size.rows}',
                              child: const Text(
                                statusInProgressLabel,
                                // Live state speaks flame (v8 status grammar) …
                                style: TextStyle(
                                  color: StudioColors.tomato,
                                  fontSize: 13,
                                ),
                              ),
                            )
                          else if (status == _SizeStatus.replay)
                            const Text(
                              statusCompletedLabel,
                              // … while a resting Completed sits muted.
                              style: TextStyle(
                                color: StudioColors.mutedInk,
                                fontSize: 13,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    // Natural width, capped so huge accessibility text wraps
                    // the verb instead of overflowing. A Flexible here would
                    // claim half the row even for a short "Start ›".
                    // Already spoken in the row's label.
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: actionMaxWidth),
                      child: ExcludeSemantics(
                        child: Text(
                          '${status.action} ›',
                          textAlign: TextAlign.end,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: suggested
                                ? StudioColors.tomato
                                : StudioColors.structureInk,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
