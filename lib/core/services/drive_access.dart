import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/googleapis_auth.dart'
    show AccessDeniedException;

/// Signed in, but Google Drive was left unticked on the permission screen.
class DriveAccessDenied implements Exception {
  @override
  String toString() =>
      'Google Drive was not allowed. Connect again and tick the Google Drive '
      'box.';
}

/// Whether [error] means the account has not allowed the app to use Drive, as
/// opposed to a network problem or a busy server.
bool isMissingDriveAccess(Object error) {
  if (error is AccessDeniedException) return true;
  if (error is! drive.DetailedApiRequestError) return false;
  if (error.status == 401) return true;
  if (error.status != 403) return false;
  final reasons = [for (final e in error.errors) e.reason, error.message];
  return reasons.any((r) => (r ?? '').toLowerCase().contains('insufficient'));
}

/// True once Drive can be used, asking for the permission once if it is
/// missing.
Future<bool> ensureDriveAccess({
  required Future<bool> Function() canUse,
  required Future<bool> Function() request,
}) async {
  if (await canUse()) return true;
  try {
    if (!await request()) return false;
  } catch (_) {
    // A browser can block the second window; connecting again asks afresh.
    return false;
  }
  return canUse();
}
