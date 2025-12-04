import '../../core/services/supabase_service.dart';

class FinesService {
  static Future<double> calculateFine(String userId, String groupId) async {
    // TODO: Implement fine calculation logic based on missed workouts
    // For now, return a dummy value or calculate based on simple count
    return 0.0;
  }

  static Future<bool> isEligibleForDoubleOrNothing(
    String userId,
    String groupId,
  ) async {
    // Check previous week's workouts
    // If missed <= 2, return true
    return true; // Placeholder
  }

  static Future<void> optInDoubleOrNothing(
    String userId,
    String challengeId,
  ) async {
    await SupabaseService.client.from('opt_ins').insert({
      'user_id': userId,
      'challenge_id': challengeId,
    });
  }
}
