import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:khatabook/core/services/drive_access.dart';

void main() {
  drive.DetailedApiRequestError error(int status, [String? message]) =>
      drive.DetailedApiRequestError(status, message);

  test('only a refusal counts as missing access', () {
    expect(
      isMissingDriveAccess(
        error(403, 'Request had insufficient authentication scopes.'),
      ),
      isTrue,
    );
    expect(isMissingDriveAccess(error(403, 'Insufficient Permission')), isTrue);
    expect(isMissingDriveAccess(error(401)), isTrue);
    expect(isMissingDriveAccess(error(403, 'Rate limit exceeded')), isFalse);
    expect(isMissingDriveAccess(error(500)), isFalse);
    expect(isMissingDriveAccess(Exception('no network')), isFalse);
  });

  test('asks only when access is missing, and only once', () async {
    var asked = 0;
    Future<bool> run(List<bool> canUse, {bool grant = true}) =>
        ensureDriveAccess(
          canUse: () async => canUse.removeAt(0),
          request: () async {
            asked++;
            return grant;
          },
        );

    expect(await run([true]), isTrue);
    expect(asked, 0);
    expect(await run([false, true]), isTrue);
    expect(await run([false], grant: false), isFalse);
    expect(await run([false, false]), isFalse);
    expect(asked, 3);
  });

  test('a blocked permission window is a refusal', () async {
    expect(
      await ensureDriveAccess(
        canUse: () async => false,
        request: () async => throw Exception('popup_blocked'),
      ),
      isFalse,
    );
  });
}
