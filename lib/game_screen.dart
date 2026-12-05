// Game screen overview:
// 1. Receives the selected puzzle image and grid size.
// 2. Holds the running game for as long as this puzzle screen is open.
// 3. Displays the puzzle using Flame's GameWidget.
// 4. Keeps a back button to return to puzzle selection.
// 5. When the game reports completion, records it permanently and blurs
//    the finished board behind the completion card, timed to appear as the
//    in-game glow fades. The card offers the category's next unfinished
//    painting as one-tap "Next puzzle" (the screen pops with that painting
//    as its result and the launcher chains into it), with "Back to
//    gallery" as the exit.
// JigsawGame handles the puzzle gameplay.

import 'dart:async';

import 'package:flame/game.dart';
import 'package:flutter/material.dart';

import 'analytics.dart';
import 'app_settings.dart';
import 'bonus_track.dart';
import 'completion_card.dart';
import 'daily_puzzle.dart';
import 'daily_run.dart';
import 'daily_streak.dart';
import 'game_haptics.dart';
import 'game_sounds.dart';
import 'jigsaw_game.dart';
import 'puzzle_catalog.dart';
import 'puzzle_completion.dart';
import 'puzzle_logic.dart';
import 'puzzle_save.dart';
import 'riso_icons.dart';
import 'story_track.dart';
import 'studio_surfaces.dart';
import 'studio_theme.dart';
import 'whimsy_plan.dart';

/// The game route's pop result when the player taps "See the collection"
/// on the journey-unlock card: the launcher ends its chain and reports it,
/// and the host screen asks the shell to open My Puzzles → Collection.
/// Lives here (not in the launcher) so importing it never cycles — the
/// launcher already imports this file.
class OpenCollectionRequest {
  const OpenCollectionRequest();
}

/// Hosts one running puzzle.
class GameScreen extends StatefulWidget {
  const GameScreen({
    super.key,
    required this.image,
    required this.size,
    this.soundsFactory,
    this.haptics,
    this.clock,
    this.startedDay,
    this.isDailyChallenge = false,
    this.settings = const AppSettings(),
    this.catalogs = const PuzzleCatalogs(),
    this.trayColumns = trayVisibleColumns,
    this.trayMaxThumbnailHeight = trayThumbnailHeightCap,
  });

  final PuzzleImage image;
  final PuzzleSize size;

  /// Where "Next puzzle" looks for what to offer — the gallery track for
  /// the category walk, the story track for scene order — and where the
  /// bonus compare finds its gift list. Tests supply fixture tracks; see
  /// [PuzzleCatalogs] for why the tracks must stay separate.
  final PuzzleCatalogs catalogs;

  /// Player preferences, read by the caller before this screen opens.
  final AppSettings settings;

  /// Each game owns its audio, so restarts need a fresh instance.
  /// When omitted the screen uses the real app sounds; tests supply fakes.
  final GameSounds Function()? soundsFactory;

  /// When omitted the screen uses the real device haptics; tests supply a
  /// recording fake. The vibration setting gates its use.
  final GameHaptics? haptics;

  /// Returns "now"; tests fix the date to make the daily puzzle
  /// deterministic. Defaults to [DateTime.now].
  final DateTime Function()? clock;

  /// Tray piece density, forwarded to the game; the preview harness renders
  /// candidate densities with it.
  final int trayColumns;

  /// Optional tray piece height ceiling, forwarded to the game; the preview
  /// harness renders the large-screen candidates with it.
  final double? trayMaxThumbnailHeight;

  /// Day key stamped on a FRESH board's save — the day the player committed
  /// to this run. The select screen passes the day its card was tapped, so
  /// a size sheet left open across midnight cannot shift the credited day.
  /// Defaults to the day this screen opens.
  final String? startedDay;

  /// Whether this run IS the daily challenge: it plays in the private
  /// daily slot instead of a library save, and its finish is the ONLY
  /// thing that credits the streak — library runs of the same painting
  /// are plain play (owner ruling, 2026-12-02).
  final bool isDailyChallenge;

  /// Delay between the last piece locking and the completion card's
  /// reveal — the in-game glow (0.9s) plays out first. Tests pump this
  /// exact duration, so keep them on this constant.
  static const completionRevealDelay = Duration(milliseconds: 950);

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  static const _saveStore = SharedPreferencesSaveStore();
  static const _settingsStore = SharedPreferencesAppSettingsStore();

  bool _showCompletionCard = false;
  bool _restarting = false;

  /// Drives the Options menu so the screen can close it on system back
  /// and when the completion card reveals (the menu is an overlay, not a
  /// route — nothing else would).
  final MenuController _optionsController = MenuController();
  bool _optionsMenuOpen = false;

  /// The "Next puzzle" offer; null until completion resolves it (and stays
  /// null when the rest of the category is already done at this size).
  PuzzleImage? _nextImage;

  /// Bonus pieces THIS finish earned toward the Collection board; zero for
  /// replays and gift finishes. Shown as one quiet line on the completion
  /// card — placing the pieces happens in Collection (owner ruling,
  /// 2026-11-26).
  int _piecesEarned = 0;

  /// Pieces already on the bonus board when THIS finish opened the journey
  /// (the 5th first finish); null hides the journey section — the usual
  /// case. Set at most once per install by nature of the boundary.
  int? _journeyPieces;

  /// Weekday whose daily piece is still empty when a NON-daily puzzle
  /// finishes; null hides the reminder. Players expect any finish to fill
  /// today's piece, so the completion card says plainly that only the
  /// daily challenge does (owner ruling, 2026-12-04).
  String? _dailyWaitingDay;

  Timer? _completionTimer;
  Timer? _revealFallbackTimer;
  bool _edgesOnly = false;
  late bool _showGhostPreview = widget.settings.ghostPreviewDefault;
  late BoardColorOption _boardColor = boardColorOptionFor(
    widget.settings.boardColorId,
  );

  /// Null until the game finishes loading, then whether it resumed a save.
  bool? _resumed;

  late JigsawGame _game = _createGame();

  /// Toggles the tray's edges-only filter from the app bar's tools pill.
  void _setEdgesOnly(bool edgesOnly) {
    // A finished frame makes the filter pointless — it would show an
    // empty tray with the interior pieces hidden, and no further lock
    // could trigger the auto-off below. Same rule, applied up front.
    if (edgesOnly && _game.frameComplete) {
      return;
    }
    Analytics.instance.edgesOnlyToggled(enabled: edgesOnly);
    setState(() => _edgesOnly = edgesOnly);
    _game.setEdgesOnlyFilter(edgesOnly);
  }

  /// The filter dismisses itself the moment the frame is complete — an
  /// edges-only tray with nothing left in it helps nobody (the genre
  /// leaders do the same). Deliberately no analytics event: the player
  /// didn't act.
  void _onPlacedCountChanged() {
    if (_edgesOnly && _game.frameComplete) {
      setState(() => _edgesOnly = false);
      _game.setEdgesOnlyFilter(false);
    }
  }

  DateTime get _now => (widget.clock ?? DateTime.now)();

  String get _saveKey => widget.isDailyChallenge
      ? dailyRunSaveKey
      : puzzleSaveKey(
          imageId: widget.image.id,
          columns: widget.size.columns,
          rows: widget.size.rows,
        );

  JigsawGame _createGame() {
    late final JigsawGame game;
    game = JigsawGame(
      imageAsset: widget.image.fileName,
      columns: widget.size.columns,
      rows: widget.size.rows,
      // The game owns and disposes its sounds, so a restart needs a fresh
      // instance — hence created here, not stored on the state.
      sounds:
          widget.soundsFactory?.call() ??
          FlameAudioSounds(volumeScale: widget.settings.effectsVolume),
      haptics: widget.settings.hapticsEnabled
          ? (widget.haptics ?? const SystemGameHaptics())
          : null,
      saveStore: _saveStore,
      saveKey: _saveKey,
      startedDay: widget.startedDay ?? dayKey(_now),
      imageId: widget.image.id,
      // The slot's shared save key would deal every daily the identical
      // piece cut; seeding from the painting's library key instead keeps
      // the daily's cut per-painting (and equal to its library cut), while
      // staying re-derivable on resume. Library runs: same value as their
      // save key, so passing it unconditionally changes nothing for them.
      cutKey: puzzleSaveKey(
        imageId: widget.image.id,
        columns: widget.size.columns,
        rows: widget.size.rows,
      ),
      clock: widget.clock,
      trayColumns: widget.trayColumns,
      trayMaxThumbnailHeight: widget.trayMaxThumbnailHeight,
      // The hidden figures this image can carry, matched to its scene.
      whimsyPool: whimsyPoolFor(widget.image),
      onCompleted: () => _onPuzzleCompleted(game),
      onBoardLoaded: (resumed) {
        if (mounted && !_restarting && identical(_game, game)) {
          setState(() => _resumed = resumed);
        }
      },
    );
    // All three setters are safe before the game loads: they store the
    // value, and loading applies it. Setting the color here is what keeps
    // it across restarts and "Next puzzle" chains (each builds a new game).
    game.setEdgesOnlyFilter(_edgesOnly);
    game.setGhostPreview(_showGhostPreview);
    game.setBoardColor(_boardColor);
    // Every new game gets the auto-off watcher here, so no construction
    // path can forget it; the matching removeListener lives in
    // _confirmRestart (old instance) and dispose.
    game.placedCount.addListener(_onPlacedCountChanged);
    return game;
  }

  /// The top bar's Options (…) drop-down: board color swatches, step zoom,
  /// and restart. Scrim-free, so the board keeps its true colors while the
  /// player compares swatches against it — the reason color taps and zoom
  /// taps keep the menu open.
  Widget _optionsMenu() {
    final theme = Theme.of(context);
    return MenuAnchor(
      controller: _optionsController,
      onOpen: () => setState(() => _optionsMenuOpen = true),
      onClose: () => setState(() => _optionsMenuOpen = false),
      // The closing tap must not also hit what's beneath it — the back
      // button or a puzzle piece.
      consumeOutsideTap: true,
      // Dressed like the app's sticker cards: the structure-ink border
      // carries the edge. Elevation stays low — higher values wrap the
      // shadow around the panel and it reads as a thick border (owner's
      // 11-17 menu-shadow ruling).
      style: const MenuStyle(
        backgroundColor: WidgetStatePropertyAll(StudioColors.card),
        surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
        shadowColor: WidgetStatePropertyAll(StudioColors.warmShadow),
        elevation: WidgetStatePropertyAll(3),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(16)),
            side: BorderSide(color: StudioColors.structureInk, width: 2.5),
          ),
        ),
      ),
      menuChildren: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Board color',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2,
                  // A resting section label, not live state — muted, so
                  // flame stays the menu's action voice.
                  color: StudioColors.mutedInk,
                ),
              ),
              const SizedBox(height: 10),
              // Three swatches per row; an open menu rebuilds on setState,
              // so the check mark follows the selection live.
              ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 3 * _swatchCell + 2 * _swatchGap,
                ),
                child: Wrap(
                  spacing: _swatchGap,
                  runSpacing: _swatchGap,
                  children: [
                    for (final option in boardColorOptions)
                      _BoardColorSwatch(
                        option: option,
                        selected: option.id == _boardColor.id,
                        onTap: () => _selectBoardColor(option),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 16),
        MenuItemButton(
          // Stays open: zoom is one step per tap, and the board visibly
          // zooming behind the menu is the feedback.
          closeOnActivate: false,
          leadingIcon: const RisoIcon(RisoGlyph.zoomIn, size: 22),
          onPressed: () => _game.zoomInStep(),
          child: const Text('Zoom in'),
        ),
        MenuItemButton(
          leadingIcon: const RisoIcon(RisoGlyph.startOver, size: 22),
          onPressed: _restarting ? null : _confirmRestart,
          child: const Text('Start over'),
        ),
      ],
      builder: (context, controller, child) => IconButton(
        tooltip: 'Options',
        visualDensity: VisualDensity.compact,
        icon: const RisoIcon(RisoGlyph.options),
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }

  void _selectBoardColor(BoardColorOption option) {
    // Re-picking the active swatch changes nothing and is not an event.
    if (option.id != _boardColor.id) {
      Analytics.instance.boardColorChanged(colorId: option.id);
    }
    // setState so the GameWidget rebuilds — Flame only re-reads
    // backgroundColor() during the widget build (see setBoardColor).
    setState(() {
      _boardColor = option;
      _game.setBoardColor(option);
    });
    unawaited(_persistBoardColor(option.id));
  }

  Future<void> _persistBoardColor(String id) async {
    // Fresh read before writing: the blob also carries volume/ghost prefs,
    // and widget.settings may be stale against SettingsScreen edits.
    final current = await _settingsStore.load();
    await _settingsStore.save(current.copyWith(boardColorId: id));
  }

  /// Confirms, forgets the stored progress, and boots a fresh board.
  Future<void> _confirmRestart() async {
    if (_restarting) return;
    final restart = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Start over?'),
        content: const Text("This puzzle's progress will be cleared."),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep going'),
          ),
          ButtonShadow(
            child: FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Start over'),
            ),
          ),
        ],
      ),
    );
    if (restart != true || !mounted || _restarting) {
      return;
    }
    _completionTimer?.cancel();
    _revealFallbackTimer?.cancel();
    setState(() {
      _restarting = true;
      _showCompletionCard = false;
      _nextImage = null;
      _piecesEarned = 0;
      _journeyPieces = null;
      _dailyWaitingDay = null;
    });
    // Stop new writes before awaiting any old ones. An already-held finger
    // can still deliver a release after the dialog closes.
    await _game.discardProgress();
    if (!mounted) {
      return;
    }
    // The auto-off watcher must not outlive its game: unhook the old
    // notifier before _createGame hooks the new one.
    _game.placedCount.removeListener(_onPlacedCountChanged);
    setState(() {
      _resumed = null;
      _restarting = false;
      // The GameWidget's ObjectKey ensures the old widget is disposed too.
      _game = _createGame();
    });
    // A restart is a new run the launcher never sees — without this, the
    // start/complete funnel would show completions with no matching start.
    Analytics.instance.puzzleStarted(
      puzzleId: widget.image.id,
      pieceCount: widget.size.pieceCount,
      source: LaunchSource.restart,
    );
  }

  /// "resumed" vs "new puzzle" lets the Maestro flow verify that reopening
  /// actually restored the save instead of silently starting over.
  String get _boardSemanticsLabel => switch (_resumed) {
    null => 'Puzzle board',
    true => 'Puzzle board, resumed',
    false => 'Puzzle board, new puzzle',
  };

  Future<bool> _onPuzzleCompleted(JigsawGame game) async {
    if (!mounted || _restarting || !identical(_game, game)) return false;
    // Logged synchronously, BEFORE the awaits below and before the game
    // persists the finished board (which happens after this callback's
    // first suspension) — so a finished save can never exist whose event
    // didn't fire, and an exit mid-flow can't lose the count. The gate:
    // a board that loaded already finished is a replay of a recorded
    // finish (its celebration re-runs only so the record writes get their
    // retry) — counting it again would inflate completions for exactly
    // the players whose first write failed.
    if (!game.completedOnLoad) {
      Analytics.instance.puzzleCompleted(
        puzzleId: widget.image.id,
        pieceCount: widget.size.pieceCount,
      );
    }
    // The card reveals when BOTH the glow delay and its data (the
    // next-puzzle offer) are ready: the delay is armed first so storage
    // latency hides inside the 0.9s glow instead of stacking after it, and
    // the card still never appears with an unresolved hero button (the old
    // button-swap race).
    var delayElapsed = false;
    var dataReady = false;
    _completionTimer?.cancel();
    _revealFallbackTimer?.cancel();
    _completionTimer = Timer(GameScreen.completionRevealDelay, () {
      delayElapsed = true;
      if (dataReady) {
        _revealCompletionCard(game);
      } else {
        // Storage answers in microseconds normally; if it wedges, still
        // give the player the card (and its exit) instead of a dead end.
        _revealFallbackTimer = Timer(
          const Duration(seconds: 2),
          () => _revealCompletionCard(game),
        );
      }
    });

    // The persisted ids BEFORE this completion's writes, read ONCE per
    // finish: the story offer derives from them, and the bonus unlock is
    // "did these writes cross a board boundary", so both sides of that
    // compare must come from storage, not memory. Reading ahead of the
    // writes below keeps it from interleaving with them in the preferences
    // cache; the parse hides inside the glow delay armed above.
    const completionStore = SharedPreferencesCompletionStore();
    final idsBefore = await completedImageIds(completionStore);

    // Read before the writes for the same reason as idsBefore. It also
    // feeds the daily reminder, which must be settled before the reveal so
    // the card never grows a line after it is on screen.
    final daysBefore = await const SharedPreferencesDailyStreakStore()
        .completedDays();

    final next = await _findNextPuzzle(idsBefore);
    // The reveal depends only on the next-puzzle offer — it must not wait
    // on the record writes below, or a wedged write would hold the card
    // (and reassign _nextImage late, resurrecting the button-swap race on
    // the fallback path).
    if (!_restarting && identical(_game, game)) {
      _nextImage = next;
      final today = _now;
      // Same guard as _noteEarnedPieces: on wedged storage the fallback
      // timer may already show the card, and a late line would shove its
      // buttons mid-tap. Skipping the reminder costs nothing lasting.
      if (!_showCompletionCard &&
          !widget.isDailyChallenge &&
          !daysBefore.contains(dayKey(today))) {
        _dailyWaitingDay = weekdayNames[today.weekday - 1];
      }
    }
    dataReady = true;
    if (delayElapsed) {
      _revealFallbackTimer?.cancel();
      _revealCompletionCard(game);
    }

    // The record writes run UNCONDITIONALLY from here: a completion the
    // player saw must be stored even if a restart or a chained replacement
    // lands while the read above was in flight — only the UI fields are
    // guarded. The streak write stays sequenced ahead of the completion
    // write so their reads cannot interleave in the preferences cache.
    final dailyRecorded = await _recordDailyCompletion(game.runStartedDay);

    // The daily challenge leaves NO library trace (owner ruling,
    // 2026-12-02): no completion record, so the painting shows in no
    // Finished tab, keeps no "Completed" size row, funds no first-finish
    // piece — and stays replayable from the gallery as a brand-new
    // puzzle. The streak day (and its streak pieces) is the challenge's
    // whole reward.
    //
    // The game keeps its progress save until BOTH records are stored, so a
    // failed daily credit gets the same retry as a failed completion write:
    // resuming the finished save retries it. A day-late retry still credits via
    // the resumed-save grace, and re-marking an already-stored day is a
    // no-op success.
    final completionRecorded =
        widget.isDailyChallenge ||
        await completionStore.markCompleted(
          puzzleCompletionKey(
            imageId: widget.image.id,
            columns: widget.size.columns,
            rows: widget.size.rows,
          ),
        );
    if (completionRecorded && dailyRecorded) {
      await _noteEarnedPieces(
        game,
        idsBefore: idsBefore,
        daysBefore: daysBefore,
      );
    }
    return dailyRecorded && completionRecorded;
  }

  /// Notes what the writes that just landed earned toward the Collection
  /// board: the quiet "piece waiting" line, or the journey section when
  /// THIS finish crossed the 5-finish line. Pieces come from first finishes
  /// (gift paintings filtered out — owner ruling) plus streak pieces, so a
  /// replay's set union is a no-op and nothing is announced. If the
  /// completion write failed, the caller skips this entirely: the retained
  /// save retries the write (and this note) on resume. A write that LANDS
  /// but whose card is never seen (exit before the reveal, or the
  /// late-write guard below) says nothing — the pieces wait loose in
  /// Collection either way, so nothing is lost.
  Future<void> _noteEarnedPieces(
    JigsawGame game, {
    required Set<String> idsBefore,
    required Set<String> daysBefore,
  }) async {
    final firstFinishesBefore = galleryFirstFinishCount(
      idsBefore,
      bonusCatalog: widget.catalogs.gifts,
    );
    // A daily finish wrote no completion record, so its painting must not
    // count as a first finish here either — only the streak side of the
    // pot can have moved.
    final idsAfter = widget.isDailyChallenge
        ? idsBefore
        : {...idsBefore, widget.image.id};
    final firstFinishesAfter = galleryFirstFinishCount(
      idsAfter,
      bonusCatalog: widget.catalogs.gifts,
    );
    // The streak write sequenced just before the completion write may have
    // added a day, so the after-side day set is re-read from storage.
    final daysAfter = await const SharedPreferencesDailyStreakStore()
        .completedDays();
    final piecesBefore = firstFinishesBefore + streakPieces(daysBefore);
    final piecesAfter = firstFinishesAfter + streakPieces(daysAfter);
    // THIS finish crossing the 5-finish line is the journey's one unlock
    // moment; it outranks the quiet line (the section already sends the
    // player to Collection, pieces and all). Pieces earned past the last
    // board fund nothing, so they get no line either.
    final journeyOpened =
        firstFinishesBefore < journeyUnlockFinishes &&
        firstFinishesAfter >= journeyUnlockFinishes;
    final trackFull =
        piecesBefore >= widget.catalogs.gifts.length * bonusBoardPieces;
    final earned = journeyOpened || trackFull ? 0 : piecesAfter - piecesBefore;
    // The !_showCompletionCard guard: on wedged storage the card can reveal
    // (via its fallback timer) before the writes land — inserting new
    // content into an already-interactive card would shove the action
    // buttons mid-tap. The late note stays silent; the pieces wait in
    // Collection; the reveal itself must never wait on writes (UI-4 rule).
    if ((earned > 0 || journeyOpened) &&
        mounted &&
        !_restarting &&
        !_showCompletionCard &&
        identical(_game, game)) {
      setState(() {
        _piecesEarned = earned;
        if (journeyOpened) {
          // The count the Collection board will actually show — banked
          // streak pieces surface here as a head start.
          _journeyPieces = bonusTrackStateFor(
            firstFinishes: firstFinishesAfter,
            streakPieces: streakPieces(daysAfter),
            bonusCatalog: widget.catalogs.gifts,
          ).piecesOnCurrentBoard;
        }
      });
    }
  }

  /// Reveals the completion card (idempotent: a fallback reveal followed by
  /// late-arriving data just rebuilds the card with the data filled in).
  void _revealCompletionCard(JigsawGame game) {
    if (mounted && !_restarting && identical(_game, game)) {
      // A menu left open would float above the card (it lives in the app
      // overlay, which paints over this screen's whole stack).
      _optionsController.close();
      // The board is static by now (the glow self-removed at 0.9s), but a
      // running Flame loop repaints every frame, forcing the card's
      // backdrop blur to re-blur the whole screen each vsync. No resume
      // needed: every exit pops the route, and restart boots a fresh game.
      game.pauseEngine();
      setState(() => _showCompletionCard = true);
    }
  }

  /// Finishing the daily challenge blooms the pot of the day the run
  /// began — the slot save's stamp (see [dailyRunCreditDay]). A library
  /// run records no day and is simply done here (owner ruling, 2026-12-02:
  /// only the challenge's own slot earns the streak). Returns false when a
  /// credit was due but could not be stored. The bloom itself is only shown
  /// on the home windowsill — the completion card stays celebration-free
  /// (owner's UI-4 ruling).
  Future<bool> _recordDailyCompletion(String? startedDay) async {
    if (!widget.isDailyChallenge) {
      return true;
    }
    // The one shared credit recipe (daily_run.dart) — the home-refresh
    // retry runs the same function, so the two paths cannot drift.
    return recordDailyFinish(
      imageId: widget.image.id,
      startedDay: startedDay,
      now: _now,
    );
  }

  /// The category's next painting not yet completed at this grid size.
  /// Candidates are probed lazily in [nextPuzzleAfter]'s own order —
  /// typically one read — instead of prefetching the whole category, which
  /// also keeps the candidate-ordering rule in a single place.
  ///
  /// After a GIFT puzzle this is null by design: the bonus category is not
  /// in the gallery catalog, so the run ends on the exit button — never
  /// chain here with [fullPuzzleCatalog], or a finished gift would offer
  /// still-locked gifts as the next puzzle.
  ///
  /// After a STORY scene the offer IS the Story page's gate:
  /// [nextSceneToRead]'s longest-finished-prefix walk, with the just-solved
  /// scene counted as read ([completedBefore] predates this finish's
  /// write). One shared rule means the chain can never offer a scene the
  /// page still shows locked — a skip-completed walk would leap past the
  /// open scene on gapped records (a failed write mid-chain). A fully read
  /// story returns null and the run ends on the exit button.
  Future<PuzzleImage?> _findNextPuzzle(Set<String> completedBefore) async {
    if (widget.image.isStory) {
      return nextSceneToRead({
        ...completedBefore,
        widget.image.id,
      }, widget.catalogs.story);
    }
    const store = SharedPreferencesCompletionStore();
    final completed = <String>{};
    while (true) {
      final candidate = nextPuzzleAfter(
        widget.image,
        completed,
        catalog: widget.catalogs.gallery,
      );
      if (candidate == null) {
        return null;
      }
      final done = await store.isCompletedForGrid(
        imageId: candidate.id,
        columns: widget.size.columns,
        rows: widget.size.rows,
      );
      if (!done) {
        return candidate;
      }
      completed.add(candidate.id);
    }
  }

  @override
  void dispose() {
    _game.placedCount.removeListener(_onPlacedCountChanged);
    _completionTimer?.cancel();
    _revealFallbackTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // System back with the menu open must close the menu, not leave
        // the puzzle — the menu is an overlay, not a route, so no route
        // pop would dismiss it.
        PopScope(
          canPop: !_optionsMenuOpen,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) {
              _optionsController.close();
            }
          },
          // The card's ModalBarrier blocks taps and semantics beneath it,
          // but not keyboard traversal — focus is excluded here so Tab on
          // web/desktop cannot reach the blurred-out controls either.
          child: ExcludeFocus(
            excluding: _showCompletionCard,
            child: Scaffold(
              // Constant tooltips and button texts double as semantics
              // labels for e2e tests.
              // Two-row bar (owner's 12-03 layout-A pick): the counter
              // alone and centered on the title row, the tools pill on its
              // own row below — one row crowded the two against each other.
              // Default toolbar height holds the counter even at the 2x
              // text-scale clamp (~43px line inside the 56px default).
              appBar: AppBar(
                centerTitle: true,
                // The tools row already spends the bar's height budget;
                // default title spacing would only shrink the counter on
                // narrow screens.
                titleSpacing: 0,
                title: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: _titleMaxTextScale,
                  // Last-resort shrink: at 320-width and large scale even
                  // the solo counter can outgrow the slot between the
                  // back-button insets.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: ValueListenableBuilder<int>(
                      valueListenable: _game.placedCount,
                      builder: (context, placed, _) => _PaletteCounter(
                        placed: placed,
                        total: widget.size.pieceCount,
                        // The load sets the saved count in one jump;
                        // only snaps after it may pop.
                        popEnabled: _resumed != null,
                      ),
                    ),
                  ),
                ),
                bottom: PreferredSize(
                  preferredSize: const Size.fromHeight(_toolsRowHeight),
                  child: Container(
                    height: _toolsRowHeight,
                    // Directional: the pill sits opposite the back button
                    // in right-to-left languages too.
                    alignment: AlignmentDirectional.centerEnd,
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: _ToolsPill(
                      edgesOnly: _edgesOnly,
                      onEdgesOnlyChanged: _setEdgesOnly,
                      onReturnToTray: _game.returnLoosePiecesToTray,
                      ghostPreview: _showGhostPreview,
                      onGhostPreviewChanged: (enabled) {
                        setState(() => _showGhostPreview = enabled);
                        _game.setGhostPreview(enabled);
                      },
                      optionsMenu: _optionsMenu(),
                    ),
                  ),
                ),
              ),
              // Labeled so e2e tests (and screen readers) can identify
              // the game screen — Flame's canvas exposes no semantics of
              // its own. No overlays: every play tool lives in the app
              // bar, so nothing can sit under a carried piece.
              body: IgnorePointer(
                ignoring: _restarting,
                child: Semantics(
                  label: _boardSemanticsLabel,
                  child: GameWidget(key: ObjectKey(_game), game: _game),
                ),
              ),
            ),
          ),
        ),
        // Above the Scaffold, not inside its body: the card's backdrop
        // blur must cover the app bar and its tools too.
        if (_showCompletionCard)
          CompletionCard(
            image: widget.image,
            pieceCount: widget.size.pieceCount,
            // A scene pops back to the Story tab, so the exit says so
            // instead of promising a gallery it won't show.
            exitLabel: widget.image.isStory
                ? 'Back to the story'
                : 'Back to gallery',
            onBackToGallery: () => Navigator.pop(context),
            // Popping with the painting hands the chain to the launcher's
            // flow loop, which pushes the next game at the same size.
            onNextPuzzle: switch (_nextImage) {
              null => null,
              final next => () => Navigator.pop(context, next),
            },
            piecesEarned: _piecesEarned,
            dailyWaitingDay: _dailyWaitingDay,
            // The journey's one unlock moment: popping with the request
            // ends the launcher's chain, and the host screen asks the
            // shell for My Puzzles → Collection.
            journeyPieces: _journeyPieces,
            onSeeCollection: () =>
                Navigator.pop(context, const OpenCollectionRequest()),
          ),
      ],
    );
  }
}

/// Below this width the counter drops its PIECES word so the numbers keep
/// their size between the back-button insets (the 320-width legibility
/// matrix: without the drop, three-digit puzzles at the 2x scale clamp
/// shrink visibly to fit). Shared with palette_counter_test.
const compactCounterWidth = 360.0;

/// The tools row under the counter row — tall enough for the pill's
/// bordered icon buttons, no taller: every pixel here comes out of the
/// board viewport.
const _toolsRowHeight = 48.0;

/// The counter's one shared face. The number differs only in its tomato
/// tint — same metrics keep the two Texts' baselines level.
const _counterTextStyle = TextStyle(
  fontFamily: displayFontFamily,
  fontSize: 18,
  fontWeight: displayFontWeight,
  letterSpacing: 1.1,
  height: 1.2,
  color: StudioColors.ink,
);
const _counterNumberStyle = TextStyle(
  fontFamily: displayFontFamily,
  fontSize: 18,
  fontWeight: displayFontWeight,
  letterSpacing: 1.1,
  height: 1.2,
  color: StudioColors.tomato,
);

/// The placed-piece counter, unboxed (owner's 12-03 A2 pick): plain
/// display-face text — the card chrome retired so boxes stay on tappable
/// things only — with the number popping on every snap.
class _PaletteCounter extends StatelessWidget {
  const _PaletteCounter({
    required this.placed,
    required this.total,
    required this.popEnabled,
  });

  final int placed;
  final int total;
  final bool popEnabled;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < compactCounterWidth;
    return Semantics(
      label: '$placed of $total pieces placed',
      excludeSemantics: true,
      // Two Texts, not one rich span: the pop scales only the number's
      // render object. Same style on both keeps their baselines level
      // under the Row's center alignment.
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Own layer: each pop frame repaints just the number, not the
          // whole app bar and route around it.
          RepaintBoundary(
            child: CounterNumberPop(
              placed: placed,
              popEnabled: popEnabled,
              style: _counterNumberStyle,
            ),
          ),
          Text(
            ' / $total${compact ? '' : ' PIECES'}',
            maxLines: 1,
            style: _counterTextStyle,
          ),
        ],
      ),
    );
  }
}

/// The counter number with its snap pop: overshoot, dip, settle (the v2
/// mock's A2 curve). Scaling is paint-only, so the line never reflows
/// mid-pop. Visible only so tests can drive the animation — not part of
/// the screen's real API.
@visibleForTesting
class CounterNumberPop extends StatefulWidget {
  const CounterNumberPop({
    super.key,
    required this.placed,
    required this.style,
    this.popEnabled = true,
  });

  final int placed;
  final TextStyle style;

  /// False until the board has loaded. A resume sets the saved count in
  /// one jump (0 → N), which is not a snap and must not pop.
  final bool popEnabled;

  @override
  State<CounterNumberPop> createState() => _CounterNumberPopState();
}

class _CounterNumberPopState extends State<CounterNumberPop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );
  late final Animation<double> _scale = _pop.drive(
    TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(
          begin: 1.0,
          end: 1.5,
        ).chain(CurveTween(curve: Curves.easeOut)),
        weight: 35,
      ),
      TweenSequenceItem(
        tween: Tween(
          begin: 1.5,
          end: 0.88,
        ).chain(CurveTween(curve: Curves.easeInOut)),
        weight: 30,
      ),
      TweenSequenceItem(
        tween: Tween(
          begin: 0.88,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeOut)),
        weight: 35,
      ),
    ]),
  );

  @override
  void didUpdateWidget(CounterNumberPop oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Pop only when a piece lands. Both widgets must be enabled: the load
    // frame flips popEnabled on in the same rebuild that carries the
    // restored count. A drop to zero (Start over) never pops.
    if (oldWidget.popEnabled &&
        widget.popEnabled &&
        widget.placed > oldWidget.placed &&
        !MediaQuery.disableAnimationsOf(context)) {
      _pop.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: _scale,
      child: Text('${widget.placed}', maxLines: 1, style: widget.style),
    );
  }
}

/// One white pill holds every play tool (the genre leaders' layout,
/// owner's pick over buttons by the tray): piece tools left of the
/// divider, view/menu right. Since the counter went unboxed it is the
/// bar's only card — the caller places it, right of its own row.
class _ToolsPill extends StatelessWidget {
  const _ToolsPill({
    required this.edgesOnly,
    required this.onEdgesOnlyChanged,
    required this.onReturnToTray,
    required this.ghostPreview,
    required this.onGhostPreviewChanged,
    required this.optionsMenu,
  });

  final bool edgesOnly;
  final ValueChanged<bool> onEdgesOnlyChanged;
  final VoidCallback onReturnToTray;
  final bool ghostPreview;
  final ValueChanged<bool> onGhostPreviewChanged;
  final Widget optionsMenu;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      // The v8 `.tools` card recipe (the counter's retired card shared it;
      // the groundShadow lift stays the bar's one card surface).
      decoration: const BoxDecoration(
        color: StudioColors.card,
        borderRadius: BorderRadius.all(Radius.circular(12)),
        border: Border.fromBorderSide(
          BorderSide(color: StudioColors.structureInk, width: 2),
        ),
        boxShadow: [PaintedCard.groundShadow],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          EdgesOnlyToggle(selected: edgesOnly, onChanged: onEdgesOnlyChanged),
          IconButton(
            tooltip: 'Return to tray',
            visualDensity: VisualDensity.compact,
            icon: const RisoIcon(RisoGlyph.broom),
            onPressed: onReturnToTray,
          ),
          Container(
            width: 1,
            height: 22,
            margin: const EdgeInsets.symmetric(horizontal: 1),
            color: StudioColors.boardOutline,
          ),
          IconButton(
            tooltip: 'Image preview',
            visualDensity: VisualDensity.compact,
            isSelected: ghostPreview,
            icon: const RisoIcon(RisoGlyph.imagePreview),
            selectedIcon: const RisoIcon(
              RisoGlyph.imagePreview,
              color: StudioColors.tomato,
            ),
            onPressed: () => onGhostPreviewChanged(!ghostPreview),
          ),
          optionsMenu,
        ],
      ),
    );
  }
}

/// The "Edges only" toggle in the app bar's tools pill: the edge-piece
/// glyph alone, wearing a tomato circle while the filter is live (the
/// pill's strongest signal — the filter hides pieces, so its on-state
/// must not be missable). Visible only so tests can read [selected] where
/// they used to read the FilterChip's — not part of the screen's real API.
@visibleForTesting
class EdgesOnlyToggle extends StatelessWidget {
  const EdgesOnlyToggle({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final bool selected;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    // MergeSemantics folds the button's own node into this one — without
    // it the toggled flag sits on a label-less ancestor and screen readers
    // announce the button with no on/off state.
    return MergeSemantics(
      child: Semantics(
        toggled: selected,
        child: IconButton(
          tooltip: 'Edges only',
          visualDensity: VisualDensity.compact,
          isSelected: selected,
          style: IconButton.styleFrom(
            backgroundColor: selected
                ? StudioColors.tomato
                : Colors.transparent,
            foregroundColor: selected
                ? StudioColors.onTomato
                : StudioColors.ink,
          ),
          icon: const RisoIcon(RisoGlyph.edgePiece),
          onPressed: () => onChanged(!selected),
        ),
      ),
    );
  }
}

/// Swatch cell edge and gap — the menu's "three per row" band width
/// derives from these, so resizing a swatch cannot break the wrap.
const _swatchCell = 48.0;
const _swatchGap = 12.0;

/// The title counter's text-scale cap — it limits the title text only;
/// the bar's heights are fixed (default toolbar + the tools row). Past 2x
/// the back-button insets leave the counter no more width to grow into.
const _titleMaxTextScale = 2.0;

class _BoardColorSwatch extends StatelessWidget {
  const _BoardColorSwatch({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final BoardColorOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // The check must read on any fill, so pick ink or cream by luminance.
    final checkColor = option.background.computeLuminance() < 0.35
        ? StudioColors.onTomato
        : StudioColors.ink;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Board color: ${option.label}',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          width: _swatchCell,
          height: _swatchCell,
          child: Center(
            child: Stack(
              alignment: Alignment.center,
              children: [
                PaintedSwatch(color: option.background, size: 40),
                if (selected) Icon(Icons.check, size: 22, color: checkColor),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
