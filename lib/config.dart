/// Build-time environment selection.
///
/// The environment is chosen when the app is built or run, never by editing
/// code:
///
///   flutter run                          -> Test (default)
///   flutter run --dart-define=ENV=live   -> Live
///   flutter build apk --release --dart-define=ENV=test
///
/// or use `scripts/build_apk.ps1 -Env test|live`, which names the APK
/// ourland_<env>_v<version>_build<number>.apk from pubspec.yaml.
///
/// Everything here is a compile-time constant, so a Test build contains only
/// the Test domain as its API base URL.
enum AppEnvironment { test, live }

class AppConfig {
  AppConfig._();

  static const String testDomain = 'ourland-mis.in';
  static const String liveDomain = 'ourlander.in';

  /// Raw value of `--dart-define=ENV=...`. Anything other than `live`
  /// (including a typo) falls back to Test, so a build can never reach the
  /// Live server by accident.
  static const String _envName = String.fromEnvironment(
    'ENV',
    defaultValue: 'live',//live,test
  );

  static const bool isLive = _envName == 'live';
  static const bool isTest = !isLive;

  static const AppEnvironment environment = isLive
      ? AppEnvironment.live
      : AppEnvironment.test;

  /// Base URL used by every API call in the app.
  static const String apiUrl = isLive
      ? 'https://$liveDomain'
      : 'https://$testDomain';

  /// Short label for logs / about screens, e.g. "TEST".
  static const String environmentLabel = isLive ? 'LIVE' : 'TEST';
}
