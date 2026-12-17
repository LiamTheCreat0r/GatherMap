import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/updates/data/ota_update_installer.dart';
import 'package:gathermap/features/updates/domain/update_exception.dart';
import 'package:gathermap/features/updates/domain/update_installer.dart';
import 'package:ota_update/ota_update.dart';

void main() {
  InstallProgress? progress(OtaStatus status, [String? value]) =>
      OtaUpdateInstaller.progressFor(status, value);

  Matcher failsWith(String message) => throwsA(
    isA<UpdateException>().having((e) => e.message, 'message', message),
  );

  test('download progress carries the percentage when known', () {
    expect(progress(OtaStatus.DOWNLOADING, '42'), const InstallDownloading(42));
    expect(progress(OtaStatus.DOWNLOADING, ''), const InstallDownloading());
    expect(progress(OtaStatus.DOWNLOADING), const InstallDownloading());
    expect(
      progress(OtaStatus.DOWNLOADING, '140'),
      const InstallDownloading(100),
    );
  });

  test("the installer opening hands off to Android, then it's over", () {
    expect(progress(OtaStatus.INSTALLING), const InstallHandedOff());
    expect(progress(OtaStatus.INSTALLATION_DONE), isNull);
  });

  test('each error status gets its French message', () {
    expect(
      () => progress(OtaStatus.DOWNLOAD_ERROR, 'timeout'),
      failsWith(UpdateException.downloadFailed),
    );
    expect(
      () => progress(OtaStatus.CANCELED),
      failsWith(UpdateException.downloadFailed),
    );
    expect(
      () => progress(OtaStatus.CHECKSUM_ERROR),
      failsWith(UpdateException.checksumFailed),
    );
    expect(
      () => progress(OtaStatus.PERMISSION_NOT_GRANTED_ERROR),
      failsWith(UpdateException.permissionDenied),
    );
    expect(
      () => progress(OtaStatus.INSTALLATION_ERROR),
      failsWith(UpdateException.installFailed),
    );
    expect(
      () => progress(OtaStatus.INTERNAL_ERROR),
      failsWith(UpdateException.unknown),
    );
    expect(
      () => progress(OtaStatus.ALREADY_RUNNING_ERROR),
      failsWith(UpdateException.unknown),
    );
  });
}
