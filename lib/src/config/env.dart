/// Build-time configuration, passed with
/// `flutter run --dart-define-from-file=env/dev.json`.
///
/// Only public values belong here: the Supabase publishable key is designed
/// to ship in clients (row-level security protects the data). Server secrets
/// such as the Gemini API key live in Supabase Edge Function secrets instead.
abstract final class Env {
  static const appEnv = String.fromEnvironment('APP_ENV', defaultValue: 'dev');
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabasePublishableKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  /// False for builds made without an env file: the app then runs fully
  /// offline and hides account/sync features.
  static bool get supabaseConfigured =>
      supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;

  static bool get isProd => appEnv == 'prod';
}
