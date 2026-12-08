/// Environment configuration controlled via `--dart-define=APP_ENV=uat`.
class AppConfig {
  AppConfig._();

  static const String _rawEnv = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'prod',
  );

  static bool isUatEnv(String env) => env.trim().toLowerCase() == 'uat';

  static bool get isUat => isUatEnv(_rawEnv);

  static String appNameForEnv(String env) =>
      isUatEnv(env) ? 'Lumen UAT' : 'Lumen';

  static String brandHeaderForEnv(String env) =>
      isUatEnv(env) ? 'LUMEN UAT' : 'LUMEN';

  static String notificationChannelIdForEnv(String env) => isUatEnv(env)
      ? 'com.lumen.lumen.uat.channel.audio'
      : 'com.lumen.lumen.channel.audio';

  static String notificationChannelNameForEnv(String env) =>
      isUatEnv(env) ? 'Lumen UAT Playback' : 'Lumen Playback';

  static String versionTagForEnv(String env) =>
      isUatEnv(env) ? 'v1.0.0-uat' : 'v1.0.0';

  static String get appName => appNameForEnv(_rawEnv);
  static String get brandHeader => brandHeaderForEnv(_rawEnv);
  static String get notificationChannelId =>
      notificationChannelIdForEnv(_rawEnv);
  static String get notificationChannelName =>
      notificationChannelNameForEnv(_rawEnv);
  static String get versionTag => versionTagForEnv(_rawEnv);
}
