import 'package:flutter_chrome_cast/flutter_chrome_cast.dart';

/// A Dart-only Android implementation so Flutter does not link the Cast SDK.
/// iOS continues to use the upstream plugin.
class AndroidNoCast extends GoogleCastContextPlatformInterface {
  static void registerWith() {
    GoogleCastContext.instance = AndroidNoCast();
  }

  @override
  Future<bool> setSharedInstanceWithOptions(
    GoogleCastOptions castOptions,
  ) async => false;
}
