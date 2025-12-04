import 'package:flutter/material.dart';
import '../../core/models/group.dart';
import '../../core/services/supabase_service.dart';
import 'settings_screen.dart';
import '../workouts/upload_workout_screen.dart';
import '../fines/fines_screen.dart';

class GroupDetailScreen extends StatefulWidget {
  final Group group;

  const GroupDetailScreen({super.key, required this.group});

  @override
  State<GroupDetailScreen> createState() => _GroupDetailScreenState();
}

class _GroupDetailScreenState extends State<GroupDetailScreen> {
  bool _isLoading = true;
  List<Map<String, dynamic>> _members = [];
  Map<String, dynamic>? _currentChallenge;

  List<Map<String, dynamic>> _workouts = [];
  List<Map<String, dynamic>> _fines = [];
  int? _userPersonalGoal;

  @override
  void initState() {
    super.initState();
    _fetchGroupDetails();
  }

  Future<void> _fetchGroupDetails() async {
    try {
      // Fetch members
      final membersResponse = await SupabaseService.client
          .from('group_members')
          .select('*, profiles(*)')
          .eq('group_id', widget.group.id);

      // 2. Fetch Current Challenge via RPC (handles auto-start/reset)
      final challengeResponse = await SupabaseService.client.rpc(
        'process_group_challenges',
        params: {'_group_id': widget.group.id},
      );

      List<Map<String, dynamic>> workoutsResponse = [];
      List<Map<String, dynamic>> finesResponse = [];

      if (challengeResponse != null) {
        final response = await SupabaseService.client
            .from('workouts')
            .select('*, profiles(*)')
            .eq('challenge_id', challengeResponse['id'])
            .order('created_at', ascending: false);
        workoutsResponse = List<Map<String, dynamic>>.from(response);

        // Fetch User's Personal Goal (Opt-in)
        final userId = SupabaseService.client.auth.currentUser!.id;
        final optInRes = await SupabaseService.client
            .from('opt_ins')
            .select('required_workouts')
            .eq('user_id', userId)
            .eq('challenge_id', challengeResponse['id'])
            .maybeSingle();

        if (optInRes != null) {
          _userPersonalGoal = optInRes['required_workouts'];
        } else {
          _userPersonalGoal = widget.group.workoutsPerWeek;
        }
      }

      // Fetch ALL fines for this group to calculate totals
      final finesRes = await SupabaseService.client
          .from('fines')
          .select('*, challenges(*)')
          .eq('group_id', widget.group.id);
      finesResponse = List<Map<String, dynamic>>.from(finesRes);

      setState(() {
        _members = List<Map<String, dynamic>>.from(membersResponse);
        _currentChallenge = challengeResponse;
        _workouts = workoutsResponse;
        _fines = finesResponse;
        _isLoading = false;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error loading details: $e')));
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _startChallenge() async {
    setState(() => _isLoading = true);
    try {
      final now = DateTime.now();
      // Start next Monday if today is not Monday? Or just start today?
      // For simplicity, start today, end in 7 days.
      final startDate = now;
      final endDate = now.add(const Duration(days: 7));

      await SupabaseService.client.from('challenges').insert({
        'group_id': widget.group.id,
        'start_date': startDate.toIso8601String(),
        'end_date': endDate.toIso8601String(),
        'required_workouts': widget.group.workoutsPerWeek,
        'fine_amount': widget.group.fineAmount,
      });

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Challenge started!')));
        _fetchGroupDetails();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error starting challenge: $e')));
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Row(
            children: [
              if (widget.group.imageUrl != null)
                Padding(
                  padding: const EdgeInsets.only(right: 8.0),
                  child: CircleAvatar(
                    backgroundImage: NetworkImage(widget.group.imageUrl!),
                    radius: 16,
                  ),
                ),
              Text(widget.group.name),
            ],
          ),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Leaderboard'),
              Tab(text: 'Feed'),
            ],
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.attach_money),
              onPressed: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => FinesScreen(group: widget.group),
                  ),
                );
                _fetchGroupDetails();
              },
            ),
            IconButton(
              icon: const Icon(Icons.settings),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => GroupSettingsScreen(group: widget.group),
                  ),
                );
              },
            ),
          ],
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                children: [
                  // Leaderboard Tab
                  ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      // Group Stats Card
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceAround,
                                children: [
                                  Builder(
                                    builder: (context) {
                                      final userId = SupabaseService
                                          .client
                                          .auth
                                          .currentUser!
                                          .id;
                                      final userWorkoutsCount = _workouts
                                          .where((w) => w['user_id'] == userId)
                                          .length;
                                      final goal =
                                          _userPersonalGoal ??
                                          widget.group.workoutsPerWeek;

                                      return _buildStat(
                                        'Your Progress',
                                        '$userWorkoutsCount / $goal',
                                      );
                                    },
                                  ),
                                  _buildStat(
                                    'Fine',
                                    '\$${widget.group.fineAmount}',
                                  ),
                                ],
                              ),
                              const Divider(),
                              if (_currentChallenge != null)
                                Text(
                                  'Active Challenge Ends: ${_currentChallenge!['end_date']}',
                                  style: const TextStyle(color: Colors.green),
                                )
                              else
                                ElevatedButton(
                                  onPressed: _startChallenge,
                                  child: const Text('Start New Challenge'),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      const Text(
                        'Leaderboard',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: DataTable(
                          columnSpacing: 24,
                          headingRowHeight: 56,
                          dataRowMinHeight: 48,
                          dataRowMaxHeight: 64,
                          columns: const [
                            DataColumn(label: Expanded(child: Text('Member'))),
                            DataColumn(label: Text('Workouts'), numeric: true),
                            DataColumn(
                              label: Text('Owed\n(Period)'),
                              numeric: true,
                            ),
                            DataColumn(
                              label: Text('Total\nOwed'),
                              numeric: true,
                            ),
                          ],
                          rows: _members.map((member) {
                            final profile = member['profiles'];
                            final userId = member['user_id'];

                            // Calculate Workouts for this user in current challenge
                            final userWorkouts = _workouts
                                .where((w) => w['user_id'] == userId)
                                .length;

                            // Calculate Total Owed (Grand Total of all unpaid fines)
                            final totalOwed = _fines
                                .where(
                                  (f) =>
                                      f['user_id'] == userId &&
                                      f['paid'] == false,
                                )
                                .fold(
                                  0.0,
                                  (sum, f) =>
                                      sum + (f['amount'] as num).toDouble(),
                                );

                            // Calculate Owed This Period based on Payment Period settings
                            double owedPeriod = 0.0;
                            if (_currentChallenge != null) {
                              final now = DateTime.now();
                              DateTime periodStart;

                              // Determine the start of the "Current Period"
                              switch (widget.group.paymentPeriod) {
                                case 'monthly':
                                  periodStart = now.subtract(
                                    const Duration(days: 28),
                                  );
                                  break;
                                case 'quarterly':
                                  periodStart = now.subtract(
                                    const Duration(days: 84),
                                  );
                                  break;
                                case 'weekly':
                                default:
                                  // For weekly, only include the current active challenge
                                  // We use start_date - 1 second to ensure we include it
                                  periodStart = DateTime.parse(
                                    _currentChallenge!['start_date'],
                                  ).subtract(const Duration(seconds: 1));
                                  break;
                              }

                              owedPeriod = _fines
                                  .where((f) {
                                    if (f['user_id'] != userId) return false;
                                    if (f['paid'] == true) return false;

                                    final challenge = f['challenges'];
                                    if (challenge == null) return false;

                                    // Check if the challenge ended AFTER the period start
                                    // This includes current active challenge and recent closed ones within the window
                                    final challengeEnd = DateTime.parse(
                                      challenge['end_date'],
                                    );
                                    return challengeEnd.isAfter(periodStart);
                                  })
                                  .fold(
                                    0.0,
                                    (sum, f) =>
                                        sum + (f['amount'] as num).toDouble(),
                                  );
                            }

                            return DataRow(
                              cells: [
                                DataCell(
                                  Row(
                                    children: [
                                      CircleAvatar(
                                        radius: 16,
                                        backgroundImage:
                                            profile['avatar_url'] != null
                                            ? NetworkImage(
                                                profile['avatar_url'],
                                              )
                                            : null,
                                        child: profile['avatar_url'] == null
                                            ? const Icon(Icons.person, size: 16)
                                            : null,
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          profile['full_name'] ?? 'Unknown',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                DataCell(Text(userWorkouts.toString())),
                                DataCell(
                                  Text('\$${owedPeriod.toStringAsFixed(2)}'),
                                ),
                                DataCell(
                                  Text('\$${totalOwed.toStringAsFixed(2)}'),
                                ),
                              ],
                            );
                          }).toList(),
                        ),
                      ),
                    ],
                  ),
                  // Feed Tab
                  _workouts.isEmpty
                      ? const Center(child: Text('No workouts yet.'))
                      : ListView.builder(
                          padding: const EdgeInsets.all(16),
                          itemCount: _workouts.length,
                          itemBuilder: (context, index) {
                            final workout = _workouts[index];
                            final profile = workout['profiles'];
                            return Card(
                              margin: const EdgeInsets.only(bottom: 16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  ListTile(
                                    leading: CircleAvatar(
                                      backgroundImage:
                                          profile['avatar_url'] != null
                                          ? NetworkImage(profile['avatar_url'])
                                          : null,
                                      child: profile['avatar_url'] == null
                                          ? const Icon(Icons.person)
                                          : null,
                                    ),
                                    title: Text(
                                      profile['full_name'] ?? 'Unknown',
                                    ),
                                    subtitle: Text(
                                      workout['created_at']
                                          .toString()
                                          .substring(0, 10),
                                    ),
                                    trailing:
                                        workout['user_id'] ==
                                            SupabaseService
                                                .client
                                                .auth
                                                .currentUser
                                                ?.id
                                        ? PopupMenuButton<String>(
                                            onSelected: (value) async {
                                              if (value == 'edit') {
                                                final result = await Navigator.push(
                                                  context,
                                                  MaterialPageRoute(
                                                    builder: (_) =>
                                                        UploadWorkoutScreen(
                                                          groupId:
                                                              widget.group.id,
                                                          challengeId:
                                                              workout['challenge_id'],
                                                          workout: workout,
                                                        ),
                                                  ),
                                                );
                                                if (result == true)
                                                  _fetchGroupDetails();
                                              } else if (value == 'delete') {
                                                final confirm = await showDialog<bool>(
                                                  context: context,
                                                  builder: (context) =>
                                                      AlertDialog(
                                                        title: const Text(
                                                          'Delete Workout?',
                                                        ),
                                                        content: const Text(
                                                          'This cannot be undone.',
                                                        ),
                                                        actions: [
                                                          TextButton(
                                                            onPressed: () =>
                                                                Navigator.pop(
                                                                  context,
                                                                  false,
                                                                ),
                                                            child: const Text(
                                                              'Cancel',
                                                            ),
                                                          ),
                                                          TextButton(
                                                            onPressed: () =>
                                                                Navigator.pop(
                                                                  context,
                                                                  true,
                                                                ),
                                                            child: const Text(
                                                              'Delete',
                                                              style: TextStyle(
                                                                color:
                                                                    Colors.red,
                                                              ),
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                );

                                                if (confirm == true) {
                                                  await SupabaseService.client
                                                      .from('workouts')
                                                      .delete()
                                                      .eq('id', workout['id']);
                                                  _fetchGroupDetails();
                                                }
                                              }
                                            },
                                            itemBuilder: (context) => [
                                              const PopupMenuItem(
                                                value: 'edit',
                                                child: Text('Edit'),
                                              ),
                                              const PopupMenuItem(
                                                value: 'delete',
                                                child: Text(
                                                  'Delete',
                                                  style: TextStyle(
                                                    color: Colors.red,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          )
                                        : null,
                                  ),
                                  if (workout['image_url'] != null)
                                    Image.network(
                                      workout['image_url'],
                                      height: 300,
                                      width: double.infinity,
                                      fit: BoxFit.cover,
                                    ),
                                  if (workout['description'] != null &&
                                      workout['description'].isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Text(workout['description']),
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                ],
              ),
        floatingActionButton: _currentChallenge != null
            ? FloatingActionButton.extended(
                onPressed: () async {
                  final result = await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => UploadWorkoutScreen(
                        groupId: widget.group.id,
                        challengeId: _currentChallenge!['id'],
                      ),
                    ),
                  );
                  if (result == true) _fetchGroupDetails();
                },
                label: const Text('Log Workout'),
                icon: const Icon(Icons.camera_alt),
              )
            : null,
      ),
    );
  }

  Widget _buildStat(String label, String value) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
        ),
        Text(label, style: const TextStyle(color: Colors.grey)),
      ],
    );
  }
}
