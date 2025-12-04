import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/services/supabase_service.dart';
import '../../core/constants.dart';

class AuthService {
  final SupabaseClient _supabase = SupabaseService.client;

  Stream<AuthState> get authStateChanges => _supabase.auth.onAuthStateChange;

  User? get currentUser => _supabase.auth.currentUser;

  Future<AuthResponse> signInWithEmailAndPassword(
    String email,
    String password,
  ) async {
    return await _supabase.auth.signInWithPassword(
      email: email,
      password: password,
    );
  }

  Future<AuthResponse> signUp({
    required String email,
    required String password,
    required String fullName,
    XFile? profileImage,
  }) async {
    try {
      final response = await _supabase.auth.signUp(
        email: email,
        password: password,
        data: {'full_name': fullName},
      );

      if (response.user != null && profileImage != null) {
        await _uploadProfileImage(response.user!.id, profileImage);
      }

      return response;
    } catch (e) {
      rethrow;
    }
  }

  Future<void> _uploadProfileImage(String userId, XFile imageFile) async {
    try {
      final fileExt = imageFile.path.split('.').last;
      final fileName = '$userId.$fileExt';
      final filePath = fileName;

      final bytes = await imageFile.readAsBytes();
      await _supabase.storage
          .from(AppConstants.profileImagesBucket)
          .uploadBinary(
            filePath,
            bytes,
            fileOptions: const FileOptions(upsert: true),
          );

      final imageUrl = _supabase.storage
          .from(AppConstants.profileImagesBucket)
          .getPublicUrl(filePath);

      await _supabase
          .from('profiles')
          .update({'avatar_url': imageUrl})
          .eq('id', userId);
    } catch (e) {
      // Log error but don't fail signup?
      print('Error uploading profile image: $e');
    }
  }

  Future<void> signOut() async {
    await _supabase.auth.signOut();
  }
}
