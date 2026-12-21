import 'package:flutter/gestures.dart';

/// Helper class to determine whether a pointer event is potentially a double tap
class DoubleTapDetector {
  static const _durationThreshold = kDoubleTapTimeout;
  static const _distanceThreshold = kDoubleTapSlop;

  Duration? _firstTapTimestamp;
  Duration? _secondTapTimestamp;
  Offset? _firstTapPosition;
  bool _isDoubleTapActive = false;

  void registerTap(Duration timestamp, Offset position) {
    if (_firstTapTimestamp != null) {
      // Second tap
      final timeDiff = timestamp - _firstTapTimestamp!;
      final distance = (position - _firstTapPosition!).distance;

      final validDoubleTap =
          timeDiff <= _durationThreshold && distance <= _distanceThreshold;

      if (validDoubleTap) {
        _isDoubleTapActive = true;
        _secondTapTimestamp = timestamp;
      } else {
        _isDoubleTapActive = false;
        _secondTapTimestamp = null;
        // Too long to be a double tap. Consider this the new first tap.
        _firstTapTimestamp = timestamp;
        _firstTapPosition = position;
      }
    } else {
      // First tap
      _isDoubleTapActive = false;
      _secondTapTimestamp = null;
      _firstTapTimestamp = timestamp;
      _firstTapPosition = position;
    }
  }

  bool isActive(Duration timestamp) {
    if (!_isDoubleTapActive || _secondTapTimestamp == null) return false;
    return timestamp - _secondTapTimestamp! <= _durationThreshold;
  }

  void reset() {
    _firstTapTimestamp = null;
    _secondTapTimestamp = null;
    _firstTapPosition = null;
    _isDoubleTapActive = false;
  }

  /// Returns true if a second tap is expected within the threshold.
  bool isAwaitingSecondTap(Duration timestamp, Offset position) {
    return _firstTapTimestamp != null &&
        timestamp - _firstTapTimestamp! <= _durationThreshold &&
        (position - _firstTapPosition!).distance <= _distanceThreshold;
  }
}
