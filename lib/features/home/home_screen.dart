import 'package:flutter/material.dart';
import '../../core/services/supabase_service.dart';
import '../auth/auth_service.dart';
import '../groups/create_group_screen.dart';
import '../profile/edit_profile_screen.dart';
import '../../core/models/group.dart';
import '../groups/group_detail_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _isLoading = true;
  List<Group> _groups = [];

  @override
  void initState() {
    super.initState();
    _fetchGroups();
  }

  Future<void> _fetchGroups() async {
    try {
      final userId = SupabaseService.client.auth.currentUser!.id;

      // Fetch groups where the user is a member
      final response = await SupabaseService.client
          .from('groups')
          .select('*, group_members!inner(*)')
          .eq('group_members.user_id', userId);

      final data = response as List<dynamic>;
      setState(() {
        _groups = data.map((json) => Group.fromJson(json)).toList();
        _isLoading = false;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error fetching groups: $e')));
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Groups'),
        actions: [
          IconButton(
            icon: const Icon(Icons.account_circle),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const EditProfileScreen(),
                ),
              );
            },
          ),
          IconButton(icon: const Icon(Icons.logout), onPressed: _signOut),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _groups.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text('You are not in any groups yet.'),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () async {
                      final result = await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const CreateGroupScreen(),
                        ),
                      );
                      if (result == true) _fetchGroups();
                    },
                    child: const Text('Create a Group'),
                  ),
                ],
              ),
            )
          : ListView.builder(
              itemCount: _groups.length,
              itemBuilder: (context, index) {
                final group = _groups[index];
                return Card(
                  margin: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: ListTile(
                    title: Text(group.name),
                    subtitle: Text('${group.workoutsPerWeek} workouts/week'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => GroupDetailScreen(group: group),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FloatingActionButton.extended(
            heroTag: 'join',
            onPressed: _showJoinGroupDialog,
            label: const Text('Join Group'),
            icon: const Icon(Icons.group_add),
          ),
          const SizedBox(height: 16),
          if (_groups.isNotEmpty)
            FloatingActionButton.extended(
              heroTag: 'create',
              onPressed: () async {
                final result = await Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const CreateGroupScreen()),
                );
                if (result == true) _fetchGroups();
              },
              label: const Text('Create Group'),
              icon: const Icon(Icons.add),
            ),
        ],
      ),
    );
  }

  Future<void> _showJoinGroupDialog() async {
    final codeController = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Join Group'),
        content: TextField(
          controller: codeController,
          decoration: const InputDecoration(
            labelText: 'Invite Code',
            hintText: 'Enter 8-character code',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () async {
              if (codeController.text.isEmpty) return;
              Navigator.pop(context, true);
            },
            child: const Text('Join'),
          ),
        ],
      ),
    );

    if (result == true) {
      _joinGroup(codeController.text);
    }
  }

  Future<void> _joinGroup(String inviteCode) async {
    setState(() => _isLoading = true);
    try {
      final userId = SupabaseService.client.auth.currentUser!.id;

      // 1. Find group by invite code
      final groupResponse = await SupabaseService.client
          .from('groups')
          .select('id')
          .eq('invite_code', inviteCode)
          .maybeSingle();

      if (groupResponse == null) {
        throw 'Invalid invite code';
      }

      final groupId = groupResponse['id'];

      // 2. Add user to group_members
      await SupabaseService.client.from('group_members').insert({
        'group_id': groupId,
        'user_id': userId,
        'role': 'member',
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Joined group successfully!')),
        );
        _fetchGroups();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error joining group: $e')));
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _signOut() async {
    await AuthService().signOut();
  }
}
