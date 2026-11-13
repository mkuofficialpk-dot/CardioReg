import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../data.dart';
import '../theme.dart';
import 'case_form.dart';

/// Photograph file pages, send them to Claude, then open the filled form.
/// With [returnResult] the values go back to the form that opened this screen instead.
class ScanScreen extends StatefulWidget {
  final String myName;
  final Map<String, dynamic>? existingPatient;
  final bool returnResult;
  const ScanScreen({super.key, required this.myName, this.existingPatient, this.returnResult = false});
  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final _picker = ImagePicker();
  final List<Uint8List> _photos = [];
  bool _busy = false;
  String _progress = '';

  Future<void> _camera() async {
    final x = await _picker.pickImage(source: ImageSource.camera, imageQuality: 82, maxWidth: 1800, maxHeight: 1800);
    if (x == null) return;
    final b = await x.readAsBytes();
    setState(() => _photos.add(b));
  }

  Future<void> _gallery() async {
    final xs = await _picker.pickMultiImage(imageQuality: 82, maxWidth: 1800, maxHeight: 1800);
    for (final x in xs) {
      _photos.add(await x.readAsBytes());
    }
    setState(() {});
  }

  Future<void> _read() async {
    setState(() {
      _busy = true;
      _progress = 'Reading pages…';
    });
    try {
      final r = await Repo.readPhotos(_photos, (done, total) {
        if (mounted) setState(() => _progress = total > 1 ? 'Reading batch ${done < total ? done + 1 : total} of $total…' : 'Reading pages…');
      });
      if (!mounted) return;
      if (widget.returnResult) {
        Navigator.pop(context, r);
        return;
      }
      var existing = widget.existingPatient;
      final mrn = r.fields['mrn']?.toString();
      if (existing == null && mrn != null && mrn.isNotEmpty) {
        final match = await Repo.patientByMrn(mrn);
        if (match != null && mounted) {
          final use = await showDialog<bool>(
            context: context,
            builder: (_) => AlertDialog(
              title: const Text('Existing patient found'),
              content: Text('MR# $mrn belongs to ${match['name'] ?? 'a saved patient'}.\nAdd this surgery to that patient?'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('No, new patient')),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Yes, same patient')),
              ],
            ),
          );
          if (use == true) existing = match;
        }
      }
      final data = CaseData.blank(existingPatient: existing, myName: widget.myName);
      if (!mounted) return;
      await Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => CaseFormScreen(data: data, scan: r)));
    } on SaveException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    } catch (e) {
      if (mounted) showMessage(context, 'Photo reading failed. Check the internet and try again.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.existingPatient != null ? 'Scan pages — ${widget.existingPatient!['name'] ?? ''}' : 'Scan file pages')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Photograph every page: admission sheet, labs, echo / angio report, OT notes, perfusion & anaesthesia charts, ICU chart, INR booklet, discharge card. Page flat, good light, whole page in frame.',
            style: TextStyle(color: Colors.black54),
          ),
          const SizedBox(height: 14),
          if (!_busy)
            Row(children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _camera,
                  icon: const Icon(Icons.photo_camera),
                  label: const Text('Take photo'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _gallery,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Choose photos'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                ),
              ),
            ]),
          const SizedBox(height: 14),
          if (_photos.isEmpty)
            Container(
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(border: Border.all(color: const Color(0xFFDDE3E8), width: 2), borderRadius: BorderRadius.circular(14)),
              child: const Text('No pages yet.', textAlign: TextAlign.center, style: TextStyle(color: Colors.black54)),
            )
          else
            GridView.count(
              crossAxisCount: MediaQuery.of(context).size.width > 700 ? 5 : 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 0.75,
              children: _photos.asMap().entries.map((e) => Stack(fit: StackFit.expand, children: [
                    ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.memory(e.value, fit: BoxFit.cover)),
                    Positioned(
                      left: 6,
                      top: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                        child: Text('${e.key + 1}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      ),
                    ),
                    if (!_busy)
                      Positioned(
                        right: 2,
                        top: 2,
                        child: IconButton.filledTonal(
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => setState(() => _photos.removeAt(e.key)),
                        ),
                      ),
                  ])).toList(),
            ),
          const SizedBox(height: 20),
          if (_busy)
            Card(
              color: aiFill,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(children: [
                  const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 3, color: aiPurple)),
                  const SizedBox(width: 14),
                  Expanded(child: Text('$_progress\nHandwriting takes a little longer — usually under a minute.')),
                ]),
              ),
            )
          else
            FilledButton.icon(
              onPressed: _photos.isEmpty ? null : _read,
              icon: const Icon(Icons.auto_awesome),
              label: Text('Read ${_photos.length} page${_photos.length == 1 ? '' : 's'} & fill the form'),
              style: FilledButton.styleFrom(backgroundColor: aiPurple, minimumSize: const Size.fromHeight(56)),
            ),
        ],
      ),
    );
  }
}
