import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/services/supabase_service.dart';
import '../../core/constants.dart';

class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _nameController = TextEditingController();
  String? _currentAvatarUrl;
  XFile? _newImageFile;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _fetchProfile();
  }

  Future<void> _fetchProfile() async {
    try {
      final userId = SupabaseService.client.auth.currentUser!.id;
      final data = await SupabaseService.client
          .from('profiles')
          .select()
          .eq('id', userId)
          .single();

      setState(() {
        _nameController.text = data['full_name'] ?? '';
        _currentAvatarUrl = data['avatar_url'];
        _isLoading = false;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error loading profile: $e')));
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(source: ImageSource.gallery);
    if (pickedFile != null) {
      setState(() => _newImageFile = pickedFile);
    }
  }

  Future<void> _updateProfile() async {
    setState(() => _isLoading = true);
    try {
      final userId = SupabaseService.client.auth.currentUser!.id;
      String? imageUrl = _currentAvatarUrl;

      if (_newImageFile != null) {
        final fileExt = _newImageFile!.path.split('.').last;
        final fileName = '$userId.$fileExt';
        final filePath = fileName;

        final bytes = await _newImageFile!.readAsBytes();
        await SupabaseService.client.storage
            .from(AppConstants.profileImagesBucket)
            .uploadBinary(
              filePath,
              bytes,
              fileOptions: const FileOptions(upsert: true),
            );

        imageUrl = SupabaseService.client.storage
            .from(AppConstants.profileImagesBucket)
            .getPublicUrl(filePath);
      }

      await SupabaseService.client
          .from('profiles')
          .update({'full_name': _nameController.text, 'avatar_url': imageUrl})
          .eq('id', userId);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profile updated successfully!')),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error updating profile: $e')));
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Edit Profile')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Center(
                  child: GestureDetector(
                    onTap: _pickImage,
                    child: CircleAvatar(
                      radius: 50,
                      backgroundColor: Colors.grey[800],
                      backgroundImage: _newImageFile != null
                          ? (kIsWeb
                                ? NetworkImage(_newImageFile!.path)
                                : FileImage(File(_newImageFile!.path))
                                      as ImageProvider)
                          : (_currentAvatarUrl != null
                                ? NetworkImage(_currentAvatarUrl!)
                                : null),
                      child:
                          (_newImageFile == null && _currentAvatarUrl == null)
                          ? const Icon(Icons.person, size: 50)
                          : null,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                const Center(child: Text('Tap to change photo')),
                const SizedBox(height: 24),
                TextField(
                  controller: _nameController,
                  decoration: const InputDecoration(labelText: 'Full Name'),
                ),
                const SizedBox(height: 32),
                ElevatedButton(
                  onPressed: _isLoading ? null : _updateProfile,
                  child: const Text('Save Changes'),
                ),
              ],
            ),
    );
  }
}
