import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/services/supabase_service.dart';
import '../../core/constants.dart';

class UploadWorkoutScreen extends StatefulWidget {
  final String groupId;
  final String challengeId;
  final Map<String, dynamic>? workout; // Optional: If provided, we are editing

  const UploadWorkoutScreen({
    super.key,
    required this.groupId,
    required this.challengeId,
    this.workout,
  });

  @override
  State<UploadWorkoutScreen> createState() => _UploadWorkoutScreenState();
}

class _UploadWorkoutScreenState extends State<UploadWorkoutScreen> {
  final _descriptionController = TextEditingController();
  XFile? _imageFile;
  bool _isLoading = false;
  String? _existingImageUrl;

  @override
  void initState() {
    super.initState();
    if (widget.workout != null) {
      _descriptionController.text = widget.workout!['description'] ?? '';
      _existingImageUrl = widget.workout!['image_url'];
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(source: source);

    if (pickedFile != null) {
      setState(() => _imageFile = pickedFile);
    }
  }

  Future<void> _uploadWorkout() async {
    if (_imageFile == null && _existingImageUrl == null) return;

    setState(() => _isLoading = true);

    try {
      final userId = SupabaseService.client.auth.currentUser!.id;
      String imageUrl = _existingImageUrl ?? '';

      // 1. Upload New Image if selected
      if (_imageFile != null) {
        final fileExt = _imageFile!.path.split('.').last;
        final fileName = '${DateTime.now().toIso8601String()}_$userId.$fileExt';
        final filePath = '$fileName';

        final bytes = await _imageFile!.readAsBytes();
        await SupabaseService.client.storage
            .from(AppConstants.workoutsBucket)
            .uploadBinary(
              filePath,
              bytes,
              fileOptions: const FileOptions(upsert: true),
            );

        imageUrl = SupabaseService.client.storage
            .from(AppConstants.workoutsBucket)
            .getPublicUrl(filePath);
      }

      // 2. Create or Update Workout Record
      if (widget.workout != null) {
        // Update
        await SupabaseService.client
            .from('workouts')
            .update({
              'image_url': imageUrl,
              'description': _descriptionController.text,
            })
            .eq('id', widget.workout!['id']);
      } else {
        // Create
        await SupabaseService.client.from('workouts').insert({
          'user_id': userId,
          'group_id': widget.groupId,
          'challenge_id': widget.challengeId,
          'image_url': imageUrl,
          'description': _descriptionController.text,
        });
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.workout != null
                  ? 'Workout updated!'
                  : 'Workout uploaded successfully!',
            ),
          ),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error saving workout: $e')));
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.workout != null;
    return Scaffold(
      appBar: AppBar(title: Text(isEditing ? 'Edit Workout' : 'Log Workout')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_imageFile != null)
            kIsWeb
                ? Image.network(
                    _imageFile!.path,
                    height: 300,
                    fit: BoxFit.cover,
                  )
                : Image.file(
                    File(_imageFile!.path),
                    height: 300,
                    fit: BoxFit.cover,
                  )
          else if (_existingImageUrl != null)
            Image.network(_existingImageUrl!, height: 300, fit: BoxFit.cover)
          else
            Container(
              height: 200,
              color: Colors.grey[800],
              child: const Center(child: Icon(Icons.image, size: 50)),
            ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              ElevatedButton.icon(
                onPressed: () => _pickImage(ImageSource.camera),
                icon: const Icon(Icons.camera_alt),
                label: const Text('Camera'),
              ),
              ElevatedButton.icon(
                onPressed: () => _pickImage(ImageSource.gallery),
                icon: const Icon(Icons.photo_library),
                label: const Text('Gallery'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _descriptionController,
            decoration: const InputDecoration(
              labelText: 'Description (Optional)',
              hintText: 'How was it?',
            ),
            maxLines: 2,
          ),
          const SizedBox(height: 32),
          ElevatedButton(
            onPressed:
                (_imageFile != null || _existingImageUrl != null) && !_isLoading
                ? _uploadWorkout
                : null,
            child: _isLoading
                ? const CircularProgressIndicator()
                : Text(isEditing ? 'Update Workout' : 'Submit Workout'),
          ),
        ],
      ),
    );
  }
}
