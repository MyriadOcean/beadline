import 'package:flutter/material.dart';

/// Safe wrapper around ScaffoldMessenger that returns null if no Scaffold exists.
ScaffoldMessengerState? _safeMessenger(BuildContext context) =>
    ScaffoldMessenger.maybeOf(context);

/// Show a SnackBar safely — no-op if no Scaffold ancestor exists.
void safeSnackBar(BuildContext context, SnackBar snackBar) {
  _safeMessenger(context)?.showSnackBar(snackBar);
}

/// Show a success SnackBar safely.
void safeSuccessSnackBar(BuildContext context, String message) {
  safeSnackBar(
    context,
    SnackBar(
      content: Text(message),
      duration: const Duration(milliseconds: 2000),
      behavior: SnackBarBehavior.floating,
    ),
  );
}

/// Helper class for showing minimal, non-intrusive notifications
/// Most success/info messages should be removed - only show critical errors
class SnackBarHelper {
  SnackBarHelper._();

  /// Show a critical error message only (2 seconds, top-right corner)
  /// Use sparingly - only for errors that require user attention
  static void showError(BuildContext context, String message) {
    final messenger = _safeMessenger(context);
    if (messenger == null) return;

    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(milliseconds: 2000),
        behavior: SnackBarBehavior.floating,
        showCloseIcon: true,
        backgroundColor: Colors.red.shade700,
        margin: const EdgeInsets.only(
          bottom: 80,
          right: 20,
          left: 20,
        ),
      ),
    );
  }
}
