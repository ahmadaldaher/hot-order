class Env {
  static const url = String.fromEnvironment('SUPABASE_URL');
  static const anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  // عنوان الموقع المنشور، يُستخدم داخل رمز QR (يُضبط تلقائياً عند النشر)
  static const appUrl = String.fromEnvironment('APP_URL');
}
