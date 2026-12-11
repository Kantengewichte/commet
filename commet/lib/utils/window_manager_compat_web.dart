class WindowListener {
  void onWindowClose() {}
}

class _NoopWindowManager {
  dynamic noSuchMethod(Invocation invocation) => null;
}

final dynamic windowManager = _NoopWindowManager();
