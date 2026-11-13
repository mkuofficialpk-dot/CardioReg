/// Filled in at build time by GitHub Actions (--dart-define), from the repository secrets.
const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
bool get isConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
