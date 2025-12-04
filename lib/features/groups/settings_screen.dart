import 'package:flutter/material.dart';
import '../../core/models/group.dart';
import '../../core/services/supabase_service.dart';

class GroupSettingsScreen extends StatefulWidget {
  final Group group;

  const GroupSettingsScreen({super.key, required this.group});

  @override
  State<GroupSettingsScreen> createState() => _GroupSettingsScreenState();
}

class _GroupSettingsScreenState extends State<GroupSettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  late TextEditingController _fineAmountController;
  late int _workoutsPerWeek;
  late double _fineAmount;
  late String _paymentPeriod;
  late String _weekStartDay;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.group.name);
    _fineAmountController = TextEditingController(
      text: widget.group.fineAmount.toString(),
    );
    _workoutsPerWeek = widget.group.workoutsPerWeek;
    _fineAmount = widget.group.fineAmount;
    _paymentPeriod = widget.group.paymentPeriod;
    _weekStartDay = widget.group.weekStartDay;
  }

  Future<void> _updateSettings() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      await SupabaseService.client
          .from('groups')
          .update({
            'name': _nameController.text,
            'workouts_per_week': _workoutsPerWeek,
            'fine_amount': _fineAmount,
            'payment_period': _paymentPeriod,
            'week_start_day': _weekStartDay,
          })
          .eq('id', widget.group.id);

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Settings updated')));
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error updating settings: $e')));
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
      appBar: AppBar(title: const Text('Group Settings')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(labelText: 'Group Name'),
              validator: (val) =>
                  val == null || val.isEmpty ? 'Required' : null,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<int>(
                    value: _workoutsPerWeek,
                    decoration: const InputDecoration(
                      labelText: 'Workouts / Week',
                    ),
                    items: [1, 2, 3, 4, 5, 6, 7]
                        .map(
                          (e) => DropdownMenuItem(value: e, child: Text('$e')),
                        )
                        .toList(),
                    onChanged: (val) => setState(() => _workoutsPerWeek = val!),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: TextFormField(
                    controller: _fineAmountController,
                    decoration: const InputDecoration(
                      labelText: 'Fine Amount (\$)',
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    validator: (val) {
                      if (val == null || val.isEmpty) return 'Required';
                      if (double.tryParse(val) == null) return 'Invalid';
                      return null;
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              value: _paymentPeriod,
              decoration: const InputDecoration(labelText: 'Payment Period'),
              items: const [
                DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
                DropdownMenuItem(value: 'monthly', child: Text('Monthly')),
                DropdownMenuItem(value: 'quarterly', child: Text('Quarterly')),
                DropdownMenuItem(value: 'custom', child: Text('Custom')),
              ],
              onChanged: (val) => setState(() => _paymentPeriod = val!),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              value: _weekStartDay,
              decoration: const InputDecoration(labelText: 'Week Starts On'),
              items: const [
                DropdownMenuItem(value: 'Monday', child: Text('Monday')),
                DropdownMenuItem(value: 'Tuesday', child: Text('Tuesday')),
                DropdownMenuItem(value: 'Wednesday', child: Text('Wednesday')),
                DropdownMenuItem(value: 'Thursday', child: Text('Thursday')),
                DropdownMenuItem(value: 'Friday', child: Text('Friday')),
                DropdownMenuItem(value: 'Saturday', child: Text('Saturday')),
                DropdownMenuItem(value: 'Sunday', child: Text('Sunday')),
              ],
              onChanged: (val) => setState(() => _weekStartDay = val!),
            ),
            const SizedBox(height: 32),
            ListTile(
              title: const Text('Invite Code'),
              subtitle: Text(
                widget.group.inviteCode,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 2,
                ),
              ),
              trailing: IconButton(
                icon: const Icon(Icons.copy),
                onPressed: () {
                  // TODO: Copy to clipboard
                },
              ),
            ),
            const SizedBox(height: 32),
            ElevatedButton(
              onPressed: _isLoading ? null : _updateSettings,
              child: _isLoading
                  ? const CircularProgressIndicator()
                  : const Text('Save Changes'),
            ),
          ],
        ),
      ),
    );
  }
}
