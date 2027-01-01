import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:seven_stars/services/location_service.dart';

class FakeGeolocatorPlatform extends GeolocatorPlatform {
  bool serviceEnabled = true;
  LocationPermission permission = LocationPermission.whileInUse;
  LocationPermission requestedPermission = LocationPermission.whileInUse;
  Position position = Position(
    longitude: 96.1951,
    latitude: 16.8661,
    timestamp: DateTime.utc(2026, 12, 31),
    accuracy: 10,
    altitude: 0,
    altitudeAccuracy: 1,
    heading: 0,
    headingAccuracy: 1,
    speed: 0,
    speedAccuracy: 1,
  );

  Object? positionError;
  int checkCalls = 0;
  int requestCalls = 0;
  int positionCalls = 0;
  int openAppSettingsCalls = 0;
  int openLocationSettingsCalls = 0;
  bool settingsOpened = true;
  LocationSettings? receivedSettings;

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;

  @override
  Future<LocationPermission> checkPermission() async {
    checkCalls++;
    return permission;
  }

  @override
  Future<LocationPermission> requestPermission() async {
    requestCalls++;
    return requestedPermission;
  }

  @override
  Future<bool> openAppSettings() async {
    openAppSettingsCalls++;
    return settingsOpened;
  }

  @override
  Future<bool> openLocationSettings() async {
    openLocationSettingsCalls++;
    return settingsOpened;
  }

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    positionCalls++;
    receivedSettings = locationSettings;
    if (positionError != null) throw positionError!;
    return position;
  }
}

void main() {
  late GeolocatorPlatform originalPlatform;
  late FakeGeolocatorPlatform fake;

  setUp(() {
    originalPlatform = GeolocatorPlatform.instance;
    fake = FakeGeolocatorPlatform();
    GeolocatorPlatform.instance = fake;
  });

  tearDown(() {
    GeolocatorPlatform.instance = originalPlatform;
  });

  group('LocationService', () {
    test('throws when GPS is disabled', () async {
      fake.serviceEnabled = false;

      await expectLater(
        LocationService.instance.getCurrentCoordinates(),
        throwsA(isA<LocationServiceException>()),
      );
      expect(fake.checkCalls, 0);
      expect(fake.positionCalls, 0);
    });

    test('requests permission when initially denied', () async {
      fake.permission = LocationPermission.denied;
      fake.requestedPermission = LocationPermission.denied;

      await expectLater(
        LocationService.instance.getCurrentCoordinates(),
        throwsA(isA<LocationServiceException>()),
      );

      expect(fake.requestCalls, 1);
      expect(fake.positionCalls, 0);
    });

    test("handles permission becoming denied forever after request", () async {
      fake.permission = LocationPermission.denied;
      fake.requestedPermission = LocationPermission.deniedForever;

      await expectLater(
        LocationService.instance.getCurrentCoordinates(),
        throwsA(
          isA<LocationServiceException>().having(
            (error) => error.message,
            "message",
            contains("App Settings"),
          ),
        ),
      );

      expect(fake.requestCalls, 1);
      expect(fake.positionCalls, 0);
    });

    test(
      'throws a settings guidance error when permission is denied forever',
      () async {
        fake.permission = LocationPermission.deniedForever;

        await expectLater(
          LocationService.instance.getCurrentCoordinates(),
          throwsA(
            isA<LocationServiceException>().having(
              (error) => error.message,
              'message',
              contains('App Settings'),
            ),
          ),
        );

        expect(fake.requestCalls, 0);
        expect(fake.positionCalls, 0);
      },
    );

    test('opens location settings for GPS recovery', () async {
      final opened = await LocationService.instance.openRecoverySettings(
        LocationRecoveryAction.openLocationSettings,
      );

      expect(opened, isTrue);
      expect(fake.openLocationSettingsCalls, 1);
      expect(fake.openAppSettingsCalls, 0);
    });

    test('opens app settings for permission recovery', () async {
      final opened = await LocationService.instance.openRecoverySettings(
        LocationRecoveryAction.openAppSettings,
      );

      expect(opened, isTrue);
      expect(fake.openAppSettingsCalls, 1);
      expect(fake.openLocationSettingsCalls, 0);
    });

    test('returns coordinates after permission is granted', () async {
      fake.permission = LocationPermission.denied;
      fake.requestedPermission = LocationPermission.whileInUse;

      final result = await LocationService.instance.getCurrentCoordinates();

      expect(result.latitude, 16.8661);
      expect(result.longitude, 96.1951);
      expect(fake.requestCalls, 1);
      expect(fake.positionCalls, 1);
      expect(fake.receivedSettings?.accuracy, LocationAccuracy.high);
      expect(fake.receivedSettings?.timeLimit, const Duration(seconds: 20));
    });

    test('does not request permission when already granted', () async {
      fake.permission = LocationPermission.always;

      final result = await LocationService.instance.getCurrentCoordinates();

      expect(result.latitude, 16.8661);
      expect(result.longitude, 96.1951);
      expect(fake.requestCalls, 0);
      expect(fake.positionCalls, 1);
    });

    test('rejects latitude outside valid range', () async {
      fake.position = Position(
        longitude: 96.1951,
        latitude: 91,
        timestamp: DateTime.utc(2026, 12, 31),
        accuracy: 10,
        altitude: 0,
        altitudeAccuracy: 1,
        heading: 0,
        headingAccuracy: 1,
        speed: 0,
        speedAccuracy: 1,
      );

      await expectLater(
        LocationService.instance.getCurrentCoordinates(),
        throwsA(isA<LocationServiceException>()),
      );
    });

    test('rejects longitude outside valid range', () async {
      fake.position = Position(
        longitude: 181,
        latitude: 16.8661,
        timestamp: DateTime.utc(2026, 12, 31),
        accuracy: 10,
        altitude: 0,
        altitudeAccuracy: 1,
        heading: 0,
        headingAccuracy: 1,
        speed: 0,
        speedAccuracy: 1,
      );

      await expectLater(
        LocationService.instance.getCurrentCoordinates(),
        throwsA(isA<LocationServiceException>()),
      );
    });

    test('converts location timeout into a helpful service error', () async {
      fake.positionError = TimeoutException('Location timed out');

      await expectLater(
        LocationService.instance.getCurrentCoordinates(),
        throwsA(
          isA<LocationServiceException>().having(
            (error) => error.message,
            'message',
            contains('ပြန်ကြိုးစားပါ'),
          ),
        ),
      );
    });
  });
}
