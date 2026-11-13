import 'package:flutter/material.dart';

import '../data.dart';
import '../theme.dart';
import 'case_form.dart';
import 'scan.dart';

/// One patient with all their surgeries.
class PatientScreen extends StatefulWidget {
  final String patientId;
  final String myName;
  const PatientScreen({super.key, required this.patientId, required this.myName});
  @override
  State<PatientScreen> createState() => _PatientScreenState();
}

class _PatientScreenState extends State<PatientScreen> {
  Map<String, dynamic>? _patient;
  List<Map<String, dynamic>> _ops = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final p = await Repo.patient(widget.patientId);
      final ops = await Repo.operationsOf(widget.patientId);
      if (!mounted) return;
      setState(() {
        _patient = p;
        _ops = ops;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMessage(context, 'Could not load this patient.', error: true);
    }
  }

  Future<void> _openOp(String opId) async {
    try {
      final c = await Repo.loadCase(opId);
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute(builder: (_) => CaseFormScreen(data: c)));
      _load();
    } catch (e) {
      showMessage(context, 'Could not open this surgery.', error: true);
    }
  }

  Future<void> _addOp({required bool photo}) async {
    final p = _patient;
    if (p == null) return;
    if (photo) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => ScanScreen(myName: widget.myName, existingPatient: p)));
    } else {
      await Navigator.push(context,
          MaterialPageRoute(builder: (_) => CaseFormScreen(data: CaseData.blank(existingPatient: p, myName: widget.myName))));
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = _patient;
    return Scaffold(
      appBar: AppBar(title: Text((p?['name'] as String?) ?? 'Patient')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text((p?['name'] as String?) ?? 'Unnamed', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text([
                        'MR# ${p?['mrn'] ?? ''}',
                        if (p?['sex'] != null) p!['sex'],
                        if (p?['city'] != null) p!['city'],
                        if (p?['phone'] != null) p!['phone'],
                      ].join('  ·  '), style: const TextStyle(color: Colors.black54)),
                    ]),
                  ),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _addOp(photo: true),
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: const Text('Add surgery by photo'),
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _addOp(photo: false),
                      icon: const Icon(Icons.add),
                      label: const Text('Add surgery (type in)'),
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                    ),
                  ),
                ]),
                const SizedBox(height: 16),
                Text('Surgeries (${_ops.length})', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(height: 8),
                if (_ops.isEmpty) const Text('No surgeries recorded yet.', style: TextStyle(color: Colors.black54)),
                ..._ops.map((o) => Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        title: Text('${o['procedure_category'] ?? 'Surgery'}${o['surgery_date'] != null ? ' — ${niceDate(o['surgery_date'])}' : ''}',
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text([
                          if (o['urgency'] != null) o['urgency'],
                          if (o['euroscore2'] != null) 'EuroSCORE II ${o['euroscore2']}%',
                          if (o['syntax_score'] != null) 'SYNTAX ${o['syntax_score']}',
                          if (o['discharge_status'] != null) o['discharge_status'],
                          if (((o['ai_unverified'] as List?) ?? []).isNotEmpty) '${(o['ai_unverified'] as List).length} to verify',
                        ].join('  ·  ')),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _openOp(o['id'] as String),
                      ),
                    )),
              ],
            ),
    );
  }
}
