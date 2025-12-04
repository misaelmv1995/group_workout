import 'package:flutter/material.dart';
import '../../core/services/supabase_service.dart';
import '../../core/models/group.dart';

class FinesScreen extends StatefulWidget {
  final Group group;

  const FinesScreen({super.key, required this.group});

  @override
  State<FinesScreen> createState() => _FinesScreenState();
}

class _FinesScreenState extends State<FinesScreen> {
  List<Map<String, dynamic>> _fines = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _fetchFines();
  }

  Future<void> _fetchFines() async {
    try {
      final response = await SupabaseService.client
          .from('fines')
          .select('*, profiles(*), challenges(*)')
          .eq('group_id', widget.group.id)
          .order('created_at', ascending: false);

      setState(() {
        _fines = List<Map<String, dynamic>>.from(response);
        _isLoading = false;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error loading fines: $e')));
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _togglePaidStatus(String fineId, bool currentStatus) async {
    try {
      await SupabaseService.client
          .from('fines')
          .update({'paid': !currentStatus})
          .eq('id', fineId);

      _fetchFines(); // Refresh the list

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              currentStatus ? 'Marked as unpaid' : 'Marked as paid',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error updating fine: $e')));
      }
    }
  }

  Future<void> _optInDoubleOrNothing(Map<String, dynamic> fine) async {
    try {
      // 1. Calculate New Goal
      final missed = fine['missed_workouts'] ?? 0;
      final baseGoal = widget.group.workoutsPerWeek;
      final additional = (missed as int) * 2;
      final newGoal = baseGoal + additional;

      if (newGoal > 7) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Cannot opt-in: New goal ($newGoal) exceeds 7 days/week!',
              ),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }

      // 2. Get Current Active Challenge
      final challengeRes = await SupabaseService.client
          .from('challenges')
          .select()
          .eq('group_id', widget.group.id)
          .order('end_date', ascending: false)
          .limit(1)
          .single();

      // 3. Call RPC to Opt-In
      await SupabaseService.client.rpc(
        'opt_in_double_or_nothing',
        params: {
          '_fine_id': fine['id'],
          '_user_id': SupabaseService.client.auth.currentUser!.id,
          '_group_id': widget.group.id,
          '_challenge_id': challengeRes['id'],
          '_required_workouts': newGoal,
        },
      );

      _fetchFines(); // Refresh the list

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Opted in! Your goal for next week is $newGoal workouts.',
            ),
            backgroundColor: Colors.orange,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error opting in: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Fines & Payments')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _fines.isEmpty
          ? const Center(child: Text('No fines yet. Keep up the good work!'))
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _fines.length,
              itemBuilder: (context, index) {
                final fine = _fines[index];
                final profile = fine['profiles'];
                final challenge = fine['challenges'];
                final isPaid = fine['paid'] ?? false;
                final amount = (fine['amount'] as num).toDouble();

                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundImage: profile['avatar_url'] != null
                          ? NetworkImage(profile['avatar_url'])
                          : null,
                      child: profile['avatar_url'] == null
                          ? const Icon(Icons.person)
                          : null,
                    ),
                    title: Text(profile['full_name'] ?? 'Unknown'),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(fine['reason'] ?? 'No reason provided'),
                        const SizedBox(height: 4),
                        Text(
                          'Period: ${challenge['start_date']} to ${challenge['end_date']}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '\$${amount.toStringAsFixed(2)}',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        _buildStatusBadge(isPaid, fine['status']),
                      ],
                    ),
                    onTap: () {
                      showDialog(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const Text('Update Fine Status'),
                          content: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Mark this fine as ${isPaid ? "unpaid" : "paid"}?',
                              ),
                              if (!isPaid && fine['status'] == 'pending') ...[
                                const SizedBox(height: 16),
                                const Divider(),
                                const SizedBox(height: 16),
                                const Text(
                                  'Double or Nothing?',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                const Text(
                                  'Bet this fine on next week\'s challenge. If you meet your goal next week, this fine is forgiven. If you miss it, you still owe the original amount.',
                                  style: TextStyle(fontSize: 12),
                                ),
                                const SizedBox(height: 8),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.orange,
                                    foregroundColor: Colors.white,
                                  ),
                                  onPressed: () {
                                    Navigator.pop(context);
                                    _optInDoubleOrNothing(fine);
                                  },
                                  child: const Text(
                                    'Opt-in to Double or Nothing',
                                  ),
                                ),
                              ],
                            ],
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('Cancel'),
                            ),
                            TextButton(
                              onPressed: () {
                                Navigator.pop(context);
                                _togglePaidStatus(fine['id'], isPaid);
                              },
                              child: const Text('Confirm Payment Status'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                );
              },
            ),
    );
  }

  Widget _buildStatusBadge(bool isPaid, String? status) {
    Color color;
    String text;

    if (isPaid) {
      color = Colors.green;
      text = 'PAID';
    } else if (status == 'forgiven') {
      color = Colors.blue;
      text = 'FORGIVEN';
    } else if (status == 'doubled') {
      color = Colors.purple;
      text = 'DOUBLED';
    } else if (status == 'pending_double_or_nothing') {
      color = Colors.orange;
      text = 'DOUBLE OR NOTHING';
    } else {
      color = Colors.red;
      text = 'UNPAID';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold),
      ),
    );
  }
}
