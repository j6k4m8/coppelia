import 'package:android_no_cast/android_no_cast.dart';
import 'package:flutter_chrome_cast/flutter_chrome_cast.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Android without Play services reports Cast unavailable', () async {
    final original = GoogleCastContext.instance;
    addTearDown(() => GoogleCastContext.instance = original);
    AndroidNoCast.registerWith();

    final available =
        await GoogleCastContext.instance.setSharedInstanceWithOptions(
      GoogleCastOptionsAndroid(
        appId: GoogleCastDiscoveryCriteria.kDefaultApplicationId,
      ),
    );

    expect(available, isFalse);
  });
}
