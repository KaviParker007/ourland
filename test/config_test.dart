import 'package:flutter_test/flutter_test.dart';
import 'package:ourlandnew/config.dart';

void main() {
  // `flutter test` runs without --dart-define, i.e. the default environment.
  test('defaults to the Test environment and Test domain', () {
    expect(AppConfig.environment, AppEnvironment.test);
    expect(AppConfig.isTest, isTrue);
    expect(AppConfig.isLive, isFalse);
    expect(AppConfig.apiUrl, 'https://ourland-mis.in');
    expect(AppConfig.environmentLabel, 'TEST');
  });

  test('Live domain is kept ready for ENV=live builds', () {
    expect(AppConfig.liveDomain, 'ourlander.in');
  });
}
