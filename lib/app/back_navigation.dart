/// Coordinates system-back handling between the go_router stack and the
/// HomePage's internal tab navigation.
///
/// The HomePage (the `/` route) owns the in-page navigation that go_router
/// knows nothing about: fullscreen display mode and the tab history of the
/// bottom/side navigation. It registers a handler here while it is mounted;
/// the root-route GoRoute.onExit consults this coordinator before deciding
/// that a back press must leave the app.
class AppBackCoordinator {
  Future<bool> Function()? _rootBackHandler;

  /// Registers (or clears, with `null`) the handler the HomePage uses to
  /// consume back presses while it is the root route.
  void setRootBackHandler(Future<bool> Function()? handler) {
    _rootBackHandler = handler;
  }

  /// Asks the current root page to handle a system back press.
  ///
  /// Returns `true` when the root page consumed the back press (e.g. it
  /// backed out of fullscreen or walked one tab back). Returns `false` when
  /// there is nothing left at the root level to navigate back to.
  Future<bool> handleRootBack() async {
    final handler = _rootBackHandler;
    if (handler == null) return false;
    return handler();
  }
}
