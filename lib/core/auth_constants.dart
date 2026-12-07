/// Deep link used after email confirmation / auth redirects (PKCE).
///
/// Must match exactly:
/// - AndroidManifest intent-filter (`scheme` + `host`)
/// - Supabase Dashboard → Authentication → URL Configuration → **Redirect URLs**
/// - `emailRedirectTo` passed to `signUp`
///
/// Notes:
/// - Do NOT put this value in **Site URL** (dashboard requires http/https there).
/// - Scheme must not contain underscores (`_`). Go URL parsing / Supabase Auth
///   reject schemes like `com.example.lyrify_app://...` and fall back to Site URL.
/// Matches Flutter tutorial style: scheme://host/
const String kAuthCallbackUrl = 'io.lyrify.app://login-callback/';
