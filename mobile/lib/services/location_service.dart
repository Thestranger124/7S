import 'dart:async';

import 'package:geolocator/geolocator.dart';

enum LocationRecoveryAction {
  openLocationSettings,
  openAppSettings,
}

class LocationServiceException implements Exception {
  const LocationServiceException(this.message, {this.recoveryAction});

  final String message;
  final LocationRecoveryAction? recoveryAction;

  @override
  String toString() => message;
}

class UserCoordinates {
  const UserCoordinates({
    required this.latitude,
    required this.longitude,
  });

  final double latitude;
  final double longitude;
}

class LocationService {
  LocationService._();

  static final instance = LocationService._();

  Future<bool> openRecoverySettings(LocationRecoveryAction action) {
    return switch (action) {
      LocationRecoveryAction.openLocationSettings =>
        Geolocator.openLocationSettings(),
      LocationRecoveryAction.openAppSettings => Geolocator.openAppSettings(),
    };
  }

  Future<UserCoordinates> getCurrentCoordinates() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) {
      throw const LocationServiceException(
        'ဖုန်း၏ Location / GPS ကို ဖွင့်ပေးပါ။',
        recoveryAction: LocationRecoveryAction.openLocationSettings,
      );
    }

    var permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied) {
      throw const LocationServiceException(
        'တည်နေရာအသုံးပြုခွင့် မရရှိပါ။ Permission ကို ခွင့်ပြုပေးပါ။',
      );
    }

    if (permission == LocationPermission.deniedForever) {
      throw const LocationServiceException(
        'တည်နေရာ Permission ကို ပိတ်ထားသည်။ App Settings မှ ခွင့်ပြုပေးပါ။',
        recoveryAction: LocationRecoveryAction.openAppSettings,
      );
    }

    late final Position position;
    try {
      position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
    } on TimeoutException {
      throw const LocationServiceException(
        'တည်နေရာရယူရန် အချိန်ကြာနေပါသည်။ GPS နှင့် အင်တာနက်ချိတ်ဆက်မှုကို စစ်ဆေးပြီး ပြန်ကြိုးစားပါ။',
      );
    }

    final latitude = position.latitude;
    final longitude = position.longitude;

    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      throw const LocationServiceException(
        'GPS မှ ရရှိသော တည်နေရာအချက်အလက် မမှန်ကန်ပါ။ ပြန်ကြိုးစားပါ။',
      );
    }

    return UserCoordinates(
      latitude: latitude,
      longitude: longitude,
    );
  }
}
