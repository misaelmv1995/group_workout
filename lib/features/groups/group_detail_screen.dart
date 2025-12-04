import 'package:flutter/material.dart';
import '../../core/models/group.dart';
import '../../core/services/supabase_service.dart';
import 'settings_screen.dart';
import '../workouts/upload_workout_screen.dart';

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

      // Fetch active challenge
      final challengeResponse = await SupabaseService.client
          .from('challenges')
          .select()
          .eq('group_id', widget.group.id)
          .gte('end_date', DateTime.now().toIso8601String())
          .lte('start_date', DateTime.now().toIso8601String())
          .maybeSingle();

      // Fetch workouts if challenge exists
      List<Map<String, dynamic>> workoutsResponse = [];
      if (challengeResponse != null) {
        final response = await SupabaseService.client
            .from('workouts')
            .select('*, profiles(*)')
            .eq('challenge_id', challengeResponse['id'])
            .order('created_at', ascending: false);
        workoutsResponse = List<Map<String, dynamic>>.from(response);
      }

      setState(() {
        _members = List<Map<String, dynamic>>.from(membersResponse);
        _currentChallenge = challengeResponse;
        _workouts = workoutsResponse;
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
              icon: const Icon(Icons.settings),
              onPressed: () async {
                final result = await Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => GroupSettingsScreen(group: widget.group),
                  ),
                );
                if (result == true) _fetchGroupDetails();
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
                                  _buildStat(
                                    'Workouts/Week',
                                    '${widget.group.workoutsPerWeek}',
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
                      ListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _members.length,
                        itemBuilder: (context, index) {
                          final member = _members[index];
                          final profile = member['profiles'];
                          // Calculate workouts count for this member
                          final memberWorkouts = _workouts
                              .where((w) => w['user_id'] == member['user_id'])
                              .length;

                          return ListTile(
                            leading: CircleAvatar(
                              backgroundImage: profile['avatar_url'] != null
                                  ? NetworkImage(profile['avatar_url'])
                                  : null,
                              child: profile['avatar_url'] == null
                                  ? Text((profile['full_name'] ?? '?')[0])
                                  : null,
                            ),
                            title: Text(profile['full_name'] ?? 'Unknown'),
                            trailing: Text('$memberWorkouts workouts'),
                          );
                        },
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
                                          ? Text(
                                              (profile['full_name'] ?? '?')[0],
                                            )
                                          : null,
                                    ),
                                    title: Text(
                                      profile['full_name'] ?? 'Unknown',
                                    ),
                                    subtitle: Text(workout['created_at']),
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
