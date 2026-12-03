// Daily-streak storage overview:
// 1. Persists the set of day keys ("2026-11-02") on which the daily puzzle
//    was completed — the permanent input for the streak math in
//    daily_puzzle.dart.
// 2. Also persists the challenge's never-redo state (owner ruling,
//    2026-12-02): the paintings already won as dailies, and the day's
//    pinned pick (kept for the credit grace window only — today and
//    yesterday).
// 3. One shared_preferences entry per concern holds a small JSON value; a
//    few bytes per played day or painting, so only the picks need pruning.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'daily_puzzle.dart';

/// Reads and records which days the daily puzzle was completed on, which
/// paintings the challenge has already served, and the day's pinned pick.
abstract class DailyStreakStore {
  Future<Set<String>> completedDays();

  /// Returns true only when storage holds the day afterwards. Marking an
  /// already-stored day is a successful no-op.
  Future<bool> markCompleted(String dayKey);

  /// Paintings already won as daily challenges — the pick's never-redo
  /// input. Order is not kept; the set only excludes.
  Future<Set<String>> playedImageIds();

  /// Returns true only when storage holds the painting afterwards.
  /// Best-effort for callers: a lost write risks one far-future repeat,
  /// never a broken streak.
  Future<bool> markImagePlayed(String imageId);

  /// The pinned day→painting picks. At most two entries (today and
  /// yesterday — the credit grace window); [pinPick] prunes the rest.
  Future<Map<String, String>> pinnedPicks();

  /// Pins [imageId] as [day]'s pick and prunes every entry older than the
  /// day before it. Returns true when the pin is stored.
  Future<bool> pinPick(String day, String imageId);
}

/// Device-local storage. Failures are logged in debug builds and handled
/// without throwing — a streak is decoration and must never break gameplay.
class SharedPreferencesDailyStreakStore implements DailyStreakStore {
  const SharedPreferencesDailyStreakStore();

  static const _key = 'daily.days';
  static const _playedKey = 'daily.playedImages';
  static const _pickKey = 'daily.pick';

  @override
  Future<Set<String>> completedDays() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return _decode(prefs.getString(_key));
    } on Object catch (error) {
      _logFailure('read', error);
      return {};
    }
  }

  @override
  Future<bool> markCompleted(String dayKey) async {
    SharedPreferences? prefs;
    String? previous;
    // The revert below must only undo THIS call's cache update: a failure
    // before the setString (read error, wrong-typed stored value) must not
    // delete or rewrite data this call never touched.
    var wroteCache = false;
    try {
      prefs = await SharedPreferences.getInstance();
      // Re-read storage first: this method read-modify-writes the WHOLE day
      // list, and a stale cache (e.g. a second tab on web) would persist a
      // list missing days stored through another cache.
      await prefs.reload();
      previous = prefs.getString(_key);
      final days = _decode(previous);
      if (days.contains(dayKey)) {
        return true;
      }
      days.add(dayKey);
      wroteCache = true;
      final saved = await prefs.setString(_key, _encode(days));
      if (saved) {
        return true;
      }
      _logFailure('write', 'Storage returned false.');
    } on Object catch (error) {
      _logFailure('write', error);
    }

    // A failed setString still updates the in-memory preferences cache; put
    // the old value back so the streak display never shows a day that was
    // not persisted. These calls fix the cache before touching the platform,
    // so the repair holds even while storage stays unavailable.
    if (wroteCache) {
      try {
        if (previous == null) {
          await prefs?.remove(_key);
        } else {
          await prefs?.setString(_key, previous);
        }
      } on Object catch (error) {
        _logFailure('revert', error);
      }
    }
    return false;
  }

  @override
  Future<Set<String>> playedImageIds() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return _decode(prefs.getString(_playedKey));
    } on Object catch (error) {
      _logFailure('read played', error);
      return {};
    }
  }

  // The played list skips markCompleted's cache-revert dance: a phantom
  // cache entry only steers one pick, it can never show a streak day that
  // was not stored. The pick map CANNOT skip it — see pinPick.
  @override
  Future<bool> markImagePlayed(String imageId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Re-read first: read-modify-write of the whole list, same stale-
      // cache concern as markCompleted.
      await prefs.reload();
      final played = _decode(prefs.getString(_playedKey));
      if (played.contains(imageId)) {
        return true;
      }
      played.add(imageId);
      return await prefs.setString(_playedKey, _encode(played));
    } on Object catch (error) {
      _logFailure('write played', error);
      return false;
    }
  }

  @override
  Future<Map<String, String>> pinnedPicks() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return _decodePicks(prefs.getString(_pickKey));
    } on Object catch (error) {
      _logFailure('read pick', error);
      return {};
    }
  }

  @override
  Future<bool> pinPick(String day, String imageId) async {
    SharedPreferences? prefs;
    String? previous;
    var wroteCache = false;
    try {
      prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      previous = prefs.getString(_pickKey);
      final earliestKept = previousDayKey(day);
      final picks = {
        for (final entry in _decodePicks(previous).entries)
          // String compare works: day keys sort chronologically.
          if (entry.key.compareTo(earliestKept) >= 0) entry.key: entry.value,
        day: imageId,
      };
      wroteCache = true;
      final saved = await prefs.setString(_pickKey, jsonEncode(picks));
      if (saved) {
        return true;
      }
      _logFailure('write pick', 'Storage returned false.');
    } on Object catch (error) {
      _logFailure('write pick', error);
    }
    // A failed setString still updates the in-memory cache; put the old
    // value back, or a later "is today pinned?" probe (the Begin flow's
    // second-chance write) would see a pin storage never kept and skip
    // the rescue.
    if (wroteCache) {
      try {
        if (previous == null) {
          await prefs?.remove(_pickKey);
        } else {
          await prefs?.setString(_pickKey, previous);
        }
      } on Object catch (error) {
        _logFailure('revert pick', error);
      }
    }
    return false;
  }

  /// Malformed data reads as "no picks yet" instead of crashing.
  Map<String, String> _decodePicks(String? raw) {
    if (raw == null) {
      return {};
    }
    try {
      final data = jsonDecode(raw);
      if (data is! Map) {
        return {};
      }
      return {
        for (final entry in data.entries)
          if (entry.key is String && entry.value is String)
            entry.key as String: entry.value as String,
      };
    } on Object {
      return {};
    }
  }

  String _encode(Set<String> days) => jsonEncode(days.toList()..sort());

  /// Malformed data reads as "no days yet" instead of crashing.
  Set<String> _decode(String? raw) {
    if (raw == null) {
      return {};
    }
    try {
      final data = jsonDecode(raw);
      if (data is! List) {
        return {};
      }
      return data.whereType<String>().toSet();
    } on Object {
      return {};
    }
  }

  void _logFailure(String operation, Object error) {
    if (kDebugMode) {
      debugPrint('Daily streak storage: $operation failed: $error');
    }
  }
}

/// Keeps everything in plain collections; used by tests.
class InMemoryDailyStreakStore implements DailyStreakStore {
  final Set<String> _days = {};
  final Set<String> _played = {};
  final Map<String, String> _picks = {};

  @override
  Future<Set<String>> completedDays() async => Set.of(_days);

  @override
  Future<bool> markCompleted(String dayKey) async {
    _days.add(dayKey);
    return true;
  }

  @override
  Future<Set<String>> playedImageIds() async => Set.of(_played);

  @override
  Future<bool> markImagePlayed(String imageId) async {
    _played.add(imageId);
    return true;
  }

  @override
  Future<Map<String, String>> pinnedPicks() async => Map.of(_picks);

  @override
  Future<bool> pinPick(String day, String imageId) async {
    final earliestKept = previousDayKey(day);
    _picks
      ..removeWhere((key, _) => key.compareTo(earliestKept) < 0)
      ..[day] = imageId;
    return true;
  }
}
