// The root shell: the approved mockup's bottom nav, grown to four tabs —
// Gallery · Story · My Puzzles · Settings. Category and game screens are
// pushed on the root navigator, so they cover the bar while playing. The
// shell also owns the ambient music loop, which therefore outlives every
// pushed screen.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'app_settings.dart';
import 'background_music.dart';
import 'my_puzzles_screen.dart';
import 'puzzle_select_screen.dart';
import 'settings_screen.dart';
import 'story_screen.dart';
import 'studio_surfaces.dart';
import 'studio_theme.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    this.clock,
    this.settingsStore = const SharedPreferencesAppSettingsStore(),
    this.musicFactory,
  });

  /// Returns "now"; forwarded to the tabs so tests can fix the date.
  /// Defaults to [DateTime.now].
  final DateTime Function()? clock;

  /// Read once at boot for the music volume, then handed to the Settings
  /// tab. Tests pass an in-memory store.
  final AppSettingsStore settingsStore;

  /// Tests pass a recording fake; null plays the real ambient loop.
  final BackgroundMusic Function()? musicFactory;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  var _index = 0;

  /// Bumped with each journey-card "See the collection" exit; My Puzzles
  /// watches the number and switches its inner tab to Collection.
  var _collectionRequests = 0;
  late final BackgroundMusic _music;

  /// One nudge per session: it exists only to satisfy browser autoplay
  /// rules, which unblock audio after the first user gesture.
  var _musicNudged = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _music = widget.musicFactory?.call() ?? FlameAudioMusic();
    unawaited(_startMusic());
  }

  Future<void> _startMusic() async {
    final settings = await widget.settingsStore.load();
    await _music.start(volume: settings.musicVolume);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_music.dispose());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // `inactive` is left alone — a control-center pull or permission dialog
    // should not stop the music. `hidden` covers a web tab switch and also
    // fires on the way to `paused`; the duplicate pause is a no-op.
    switch (state) {
      case AppLifecycleState.hidden || AppLifecycleState.paused:
        _music.pause();
      case AppLifecycleState.resumed:
        _music.resume();
      case AppLifecycleState.inactive || AppLifecycleState.detached:
        break;
    }
  }

  void _nudgeMusic(PointerDownEvent _) {
    if (_musicNudged) return;
    _musicNudged = true;
    // Browsers block the boot-time play until the first gesture, so the
    // first tap anywhere retries it. Where boot already succeeded this
    // resumes an already-playing loop — a no-op. Don't simplify it away.
    _music.resume();
  }

  /// The journey card's "See the collection": jump to My Puzzles with
  /// its Collection tab selected, whichever tab hosted the game.
  void _openCollection() => setState(() {
    _index = _myPuzzlesIndex;
    _collectionRequests++;
  });

  /// My Puzzles' position in [_tabs] — kept beside the list it indexes.
  static const _myPuzzlesIndex = 2;

  /// One record per tab: the nav entry and the screen come from the same
  /// list, so the IndexedStack child, the destination, and the isActive
  /// wire can never fall out of step when a tab is added or moved.
  List<_Tab> _tabs() => [
    _Tab(
      label: 'Gallery',
      tooltip: 'Gallery tab',
      builder: (isActive) => PuzzleSelectScreen(
        clock: widget.clock,
        isActive: isActive,
        onOpenCollection: _openCollection,
      ),
    ),
    _Tab(
      label: 'Story',
      tooltip: 'Story tab',
      builder: (isActive) => StoryScreen(
        clock: widget.clock,
        isActive: isActive,
        onOpenCollection: _openCollection,
      ),
    ),
    _Tab(
      label: 'My Puzzles',
      tooltip: 'My Puzzles tab',
      builder: (isActive) => MyPuzzlesScreen(
        clock: widget.clock,
        isActive: isActive,
        onOpenCollection: _openCollection,
        collectionRequests: _collectionRequests,
      ),
    ),
    _Tab(
      label: 'Settings',
      tooltip: 'Settings tab',
      builder: (_) =>
          SettingsScreen(store: widget.settingsStore, music: _music),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final tabs = _tabs();
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _nudgeMusic,
      child: Scaffold(
        // IndexedStack keeps all four tabs alive, so scroll positions, the
        // My Puzzles tab selection, and mid-gesture state survive switches.
        // Freshness comes from the isActive flags: a tab reloads its stores
        // when it becomes the visible one (TabActivationAware), not by
        // being torn down and rebuilt.
        body: IndexedStack(
          index: _index,
          children: [
            for (final (i, tab) in tabs.indexed) tab.builder(_index == i),
          ],
        ),
        bottomNavigationBar: VintageTabBar(
          selectedIndex: _index,
          onSelected: (index) => setState(() => _index = index),
          items: [
            for (final tab in tabs)
              VintageTabItem(label: tab.label, tooltip: tab.tooltip),
          ],
        ),
      ),
    );
  }
}

/// A bottom-nav tab: its bar entry and the screen it shows. The builder
/// receives whether this tab is the visible one.
class _Tab {
  const _Tab({
    required this.label,
    required this.tooltip,
    required this.builder,
  });

  final String label;
  final String tooltip;
  final Widget Function(bool isActive) builder;
}

/// One entry of the [VintageTabBar]: the painted word and its constant
/// tooltip. Tooltips double as unique e2e hooks: the labels alone repeat
/// the open tab's AppBar title ('Settings' twice on screen).
@immutable
class VintageTabItem {
  const VintageTabItem({required this.label, required this.tooltip});

  final String label;
  final String tooltip;
}

/// The v8 bottom bar: one white sticker card holding the four tab words;
/// the live tab is a flame pill with its own ink border. Replaces the
/// Material NavigationBar (icons retired with the vintage lock).
class VintageTabBar extends StatelessWidget {
  const VintageTabBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.items,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final List<VintageTabItem> items;

  static const _shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(16)),
    side: BorderSide(
      color: StudioColors.structureInk,
      width: PaintedCard.borderWidth,
    ),
  );

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
        child: DecoratedBox(
          decoration: const ShapeDecoration(
            shape: _shape,
            shadows: [PaintedCard.softShadow],
          ),
          // A real Material under the pills, not a painted Container: the
          // pills' ink ripples render on this surface — an opaque
          // decoration above it would hide every tap's feedback.
          child: Material(
            color: StudioColors.card,
            shape: _shape,
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: Row(
                children: [
                  for (final (i, item) in items.indexed)
                    Expanded(
                      child: _TabPill(
                        item: item,
                        index: i,
                        count: items.length,
                        selected: i == selectedIndex,
                        onTap: () => onSelected(i),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    required this.item,
    required this.index,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final VintageTabItem item;
  final int index;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  static const _selectedPill = BoxDecoration(
    color: StudioColors.tomato,
    borderRadius: BorderRadius.all(Radius.circular(11)),
    border: Border.fromBorderSide(
      BorderSide(color: StudioColors.structureInk, width: 2),
    ),
  );

  static const _selectedLabel = TextStyle(
    fontFamily: displayFontFamily,
    fontWeight: displayFontWeight,
    fontSize: 12,
    color: StudioColors.onTomato,
  );

  static const _restingLabel = TextStyle(
    fontFamily: displayFontFamily,
    fontWeight: displayFontWeight,
    fontSize: 12,
    color: StudioColors.ink,
  );

  @override
  Widget build(BuildContext context) {
    // Labels honor the user's text scale (clamped like the play counter's
    // title); the pill grows with the line, and the FittedBox stays a
    // WIDTH-only valve for 'My Puzzles' on narrow bars.
    final scaler = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: 2.0);
    final pillHeight = scaler.scale(12) * 1.5 + 18;
    // The tap target never drops below the 48dp guideline the replaced
    // NavigationBar guaranteed, however small the pill paints. Explicit
    // heights, not Center-in-loose-constraints: an unbounded Center here
    // would balloon the bar to fill the Scaffold's slot.
    final tapHeight = math.max(48.0, pillHeight + 12);
    return Tooltip(
      message: item.tooltip,
      child: Semantics(
        // The tab role/position context the NavigationBar used to announce
        // ('Tab 2 of 4') — the visible word and tooltip join it on the
        // same node.
        label: MaterialLocalizations.of(
          context,
        ).tabLabel(tabIndex: index + 1, tabCount: count),
        selected: selected,
        button: true,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: tapHeight,
            child: Center(
              // Ink, not Container: the flame fill must sit on the bar's
              // Material, UNDER the ripple, or taps give no feedback.
              child: Ink(
                height: pillHeight,
                decoration: selected ? _selectedPill : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        item.label,
                        maxLines: 1,
                        style: selected ? _selectedLabel : _restingLabel,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
