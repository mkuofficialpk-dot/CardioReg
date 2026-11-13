import 'dart:async';

import 'package:flutter/material.dart';

import '../data.dart';
import '../theme.dart';
import 'case_form.dart';
import 'patient.dart';
import 'scan.dart';
import 'settings.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _patients = [];
  Map<String, dynamic> _stats = {};
  Map<String, dynamic>? _profile;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([Repo.listPatients(_search.text), Repo.stats(), Repo.myProfile()]);
      if (!mounted) return;
      setState(() {
        _patients = results[0] as List<Map<String, dynamic>>;
        _stats = results[1] as Map<String, dynamic>;
        _profile = results[2] as Map<String, dynamic>?;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load patients. Check the internet and pull down to retry.';
      });
    }
  }

  void _onSearch(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), _load);
  }

  String get _myName => (_profile?['full_name'] as String?) ?? '';

  Future<void> _newByPhoto() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ScanScreen(myName: _myName)));
    _load();
  }

  Future<void> _newManual() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => CaseFormScreen(data: CaseData.blank(myName: _myName))));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final role = _profile?['role'] as String?;
    final wide = MediaQuery.of(context).size.width > 700;
    return Scaffold(
      appBar: AppBar(
        title: const Text('CardioReg', style: TextStyle(fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => SettingsScreen(profile: _profile)));
              _load();
            },
          ),
        ],
      ),
      body: role == 'researcher'
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text('Your login has research access only.\nUse the Excel link or the Claude agent for de-identified data.',
                    textAlign: TextAlign.center),
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
                children: [
                  _statsRow(),
                  const SizedBox(height: 12),
                  Flex(
                    direction: wide ? Axis.horizontal : Axis.vertical,
                    children: [
                      Expanded(
                        flex: wide ? 1 : 0,
                        child: FilledButton.icon(
                          onPressed: _newByPhoto,
                          icon: const Icon(Icons.photo_camera_outlined),
                          label: const Text('New patient by photo'),
                          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(58), textStyle: const TextStyle(fontSize: 16)),
                        ),
                      ),
                      SizedBox(width: wide ? 12 : 0, height: wide ? 0 : 10),
                      Expanded(
                        flex: wide ? 1 : 0,
                        child: OutlinedButton.icon(
                          onPressed: _newManual,
                          icon: const Icon(Icons.edit_note),
                          label: const Text('New patient (type in)'),
                          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(58), textStyle: const TextStyle(fontSize: 16)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _search,
                    onChanged: _onSearch,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Find old patient — MR no., name, phone, city',
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_loading) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
                  if (_error != null) Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)),
                  if (!_loading && _error == null && _patients.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(40),
                      child: Text(
                        _search.text.isEmpty
                            ? 'No patients yet.\nTap “New patient by photo” and photograph the file pages.'
                            : 'No patient matches “${_search.text}”.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.black54),
                      ),
                    ),
                  if (!_loading) ..._patients.map(_patientCard),
                ],
              ),
            ),
    );
  }

  Widget _statsRow() {
    Widget tile(String label, Object? value) => Expanded(
          child: Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: const TextStyle(fontSize: 12, color: Colors.black54, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text('${value ?? '—'}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
        );
    return Row(children: [
      tile('Patients', _stats['patients']),
      tile('Surgeries', _stats['operations']),
      tile('To verify', _stats['unverified']),
    ]);
  }

  Widget _patientCard(Map<String, dynamic> p) {
    final ops = ((p['operations'] as List?) ?? []).cast<Map<String, dynamic>>().where((o) => o['deleted_at'] == null).toList()
      ..sort((a, b) => (b['surgery_date'] ?? '').toString().compareTo((a['surgery_date'] ?? '').toString()));
    final last = ops.isEmpty ? null : ops.first;
    final toVerify = ops.where((o) => ((o['ai_unverified'] as List?) ?? []).isNotEmpty).length +
        (((p['ai_unverified'] as List?) ?? []).isNotEmpty ? 1 : 0);
    final died = ops.any((o) => o['discharge_status'] == 'Died' || o['mortality_30d'] == 'Yes');
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        title: Text((p['name'] as String?) ?? 'Unnamed patient', style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text([
          'MR# ${p['mrn'] ?? ''}',
          if (p['sex'] != null) p['sex'],
          if (last != null && last['procedure_category'] != null) last['procedure_category'],
          if (last != null && last['surgery_date'] != null) niceDate(last['surgery_date']),
          if (ops.length > 1) '${ops.length} surgeries',
        ].join('  ·  ')),
        trailing: Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (toVerify > 0) const Chip(label: Text('to verify'), backgroundColor: aiFill, visualDensity: VisualDensity.compact),
          if (died) const Chip(label: Text('died'), backgroundColor: Color(0xFFFBE9EC), visualDensity: VisualDensity.compact),
          const Icon(Icons.chevron_right),
        ]),
        onTap: () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => PatientScreen(patientId: p['id'] as String, myName: _myName)));
          _load();
        },
      ),
    );
  }
}
