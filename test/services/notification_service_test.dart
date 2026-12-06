import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/services/notification_service.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  late bool isGranted;
  late int requests;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    isGranted = false;
    requests = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'areNotificationsEnabled':
          return isGranted;
        case 'requestNotificationsPermission':
          requests++;
          return isGranted = true;
        default:
          return true;
      }
    });
  });

  test('is off until Android grants the permission', () async {
    final service = await NotificationService().init();
    expect(service.isNotificationEnabled.value, isFalse);

    await service.requestAndroidPermission();

    expect(requests, 1);
    expect(service.isNotificationEnabled.value, isTrue);
  });

  test('does not ask for a permission that Android granted', () async {
    isGranted = true;
    final service = await NotificationService().init();

    await service.requestAndroidPermission();

    expect(requests, 0);
    expect(service.isNotificationEnabled.value, isTrue);
  });

  test('does not ask once the user turned the notifications off', () async {
    FlutterSecureStorage.setMockInitialValues({
      'notifications_enabled': 'false',
    });
    final service = await NotificationService().init();

    await service.requestAndroidPermission();

    expect(requests, 0);
    expect(service.isNotificationEnabled.value, isFalse);
  });
}
