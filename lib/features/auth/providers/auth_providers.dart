import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../shared/models/profile.dart';

final _authChanges = StreamProvider<AuthState>(
    (ref) => Supabase.instance.client.auth.onAuthStateChange);

final userIdProvider = Provider<String?>((ref) {
  ref.watch(_authChanges);
  return Supabase.instance.client.auth.currentUser?.id;
});

final profileProvider = FutureProvider<Profile?>((ref) async {
  final id = ref.watch(userIdProvider);
  if (id == null) return null;
  final row = await Supabase.instance.client
      .from('profiles')
      .select()
      .eq('id', id)
      .single();
  return Profile.fromMap(row);
});
