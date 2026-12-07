import 'dart:async';

/// Serializes refreshes of the request list and selected request.
class RequestRefresh {
  RequestRefresh({required this.load, required this.canPoll});

  final Future<void> Function(bool Function() isCurrent) load;
  final bool Function() canPoll;
  Timer? _timer;
  Completer<void>? _pending;
  var _running = false;
  var _visible = false;
  var _disposed = false;
  var _revision = 0;

  void setVisible(bool visible) {
    if (_disposed || _visible == visible) return;
    _visible = visible;
    _timer?.cancel();
    _timer = visible
        ? Timer.periodic(const Duration(seconds: 5), (_) {
            if (!_running && canPoll()) unawaited(_run(automatic: true));
          })
        : null;
  }

  void invalidate() => _revision++;

  Future<void> refresh() {
    if (_disposed) return Future.value();
    invalidate();
    if (!_running) return _run();
    return (_pending ??= Completer<void>()).future;
  }

  Future<void> _run({bool automatic = false}) async {
    _running = true;
    final revision = _revision;
    try {
      await load(
        () => !_disposed && revision == _revision && (!automatic || _visible),
      );
    } finally {
      _running = false;
      final pending = _pending;
      _pending = null;
      if (pending != null) {
        pending.complete(_disposed ? null : _run());
      }
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
  }
}
