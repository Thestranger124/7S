import 'package:geolocator/geolocator.dart';

class LocationServiceException implements Exception {
  const LocationServiceException(this.message);

  final String message;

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

  Future<UserCoordinates> getCurrentCoordinates() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) {
      throw const LocationServiceException(
        'ဖုန်း၏ Location / GPS ကို ဖွင့်ပေးပါ။',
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
      );
    }

    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 20),
      ),
    );

    return UserCoordinates(
      latitude: position.latitude,
      longitude: position.longitude,
    );
  }
}
