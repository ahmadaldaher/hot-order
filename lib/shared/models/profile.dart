class Profile {
  const Profile(
      {required this.id,
      required this.fullName,
      required this.role,
      required this.isActive});

  final String id;
  final String fullName;
  final String role;
  final bool isActive;

  factory Profile.fromMap(Map<String, dynamic> m) => Profile(
        id: m['id'] as String,
        fullName: m['full_name'] as String? ?? '',
        role: m['role'] as String,
        isActive: m['is_active'] as bool? ?? false,
      );
}
