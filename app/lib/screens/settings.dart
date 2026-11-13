import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data.dart';
import '../theme.dart';

const roles = ['Consultant surgeon', 'Associate / Assistant professor', 'Registrar / Senior resident', 'Resident / Trainee',
  'Anaesthetist', 'Perfusionist', 'Data entry'];

class SettingsScreen extends StatefulWidget {
  final Map<String, dynamic>? profile;
  const SettingsScreen({super.key, this.profile});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  List<Map<String, dynamic>> _team = [];
  final _name = TextEditingController();
  String _role = roles.first;

  @override
  void initState() {
    super.initState();
    _loadTeam();
  }

  Future<void> _loadTeam() async {
    try {
      final t = await Repo.surgeons();
      if (mounted) setState(() => _team = t);
    } catch (_) {}
  }

  Future<void> _add() async {
    final n = _name.text.trim();
    if (n.isEmpty) return;
    try {
      await Repo.addSurgeon(n, _role);
      _name.clear();
      _loadTeam();
    } catch (e) {
      showMessage(context, 'Could not add: that name may already be in the list.', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = Supabase.instance.client.auth.currentUser;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text((widget.profile?['full_name'] as String?)?.isNotEmpty == true ? widget.profile!['full_name'] as String : (user?.email ?? '')),
              subtitle: Text('${user?.email ?? ''}  ·  role: ${widget.profile?['role'] ?? '—'}'),
              trailing: TextButton(
                onPressed: () => Supabase.instance.client.auth.signOut().then((_) {
                  if (mounted) Navigator.popUntil(context, (r) => r.isFirst);
                }),
                child: const Text('Sign out'),
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text('Surgeons & team', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          const Text('These names appear in the operating surgeon, assistant and “data entered by” fields.',
              style: TextStyle(color: Colors.black54)),
          const SizedBox(height: 8),
          Card(
            child: Column(children: [
              ..._team.map((s) => ListTile(
                    title: Text(s['name'] as String),
                    subtitle: Text((s['role_title'] as String?) ?? ''),
                    trailing: IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: 'Remove',
                      onPressed: () async {
                        await Repo.removeSurgeon(s['id'] as String);
                        _loadTeam();
                      },
                    ),
                  )),
              if (_team.isEmpty) const ListTile(title: Text('No team members yet.')),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  Expanded(child: TextField(controller: _name, decoration: const InputDecoration(labelText: 'Dr name'))),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _role,
                      isExpanded: true,
                      items: roles.map((r) => DropdownMenuItem(value: r, child: Text(r, overflow: TextOverflow.ellipsis))).toList(),
                      onChanged: (v) => setState(() => _role = v ?? roles.first),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(onPressed: _add, child: const Text('Add')),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 24),
          const Text('Photos are read by Claude on the server to fill fields and are never stored. '
              'Always check purple (AI-filled) fields before saving. Use with patient consent and your hospital’s ethics approval.',
              style: TextStyle(color: Colors.black54, fontSize: 12)),
        ],
      ),
    );
  }
}
