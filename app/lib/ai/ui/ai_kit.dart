// What only the AI screens need on top of the shared building blocks (widgets/kit.dart).

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../model/ai_model.dart';
import '../model/ai_provider.dart';
import '../model/saved_ai.dart';

export '../../widgets/kit.dart';

const _good = Color(0xFF067647);

/// A choice in a list where one is taken.
class AiOption extends StatelessWidget {
  const AiOption({super.key, required this.title, required this.detail, required this.selected, required this.onTap, this.isNew = false});
  final String title, detail;
  final bool selected, isNew;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Semantics(
          inMutuallyExclusiveGroup: true,
          checked: selected,
          child: Material(
            color: selected ? C.blueSoft : C.surface,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16), side: BorderSide(color: selected ? C.blue : C.border, width: selected ? 2 : 1)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 60),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text.rich(
                          TextSpan(text: title, children: [
                            if (isNew) const TextSpan(text: '  New', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _good)),
                          ]),
                          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
                        ),
                        Text(detail, style: const TextStyle(fontSize: 13.5, color: C.ink4, height: 1.4)),
                      ]),
                    ),
                    const SizedBox(width: 12),
                    Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: selected ? C.blue : C.ink4),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
}

class AiStatusLabel extends StatelessWidget {
  const AiStatusLabel(this.status, {super.key});
  final AiStatus status;
  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      AiStatus.working => _good,
      AiStatus.limit => C.warn,
      AiStatus.noCredit || AiStatus.badKey => C.red,
      AiStatus.untested => C.ink4,
    };
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      const SizedBox(width: 6),
      Text(status.label, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: color)),
    ]);
  }
}

/// The company's own mark in one colour, or the first letter of its name.
class AiLogo extends StatelessWidget {
  const AiLogo(this.provider, {super.key, this.size = 24});
  final AiProvider provider;
  final double size;
  static const _drawn = {
    'gemini', 'groq', 'openrouter', 'mistral', 'claude', 'openai', 'grok', 'deepseek', 'qwen', 'kimi', 'zai', 'minimax', 'nvidia', //
  };

  @override
  Widget build(BuildContext context) {
    final id = provider.origin == AiOrigin.builtIn ? provider.id : provider.logo;
    if (_drawn.contains(id)) {
      return ExcludeSemantics(child: Image.asset('assets/ai/logos/$id.png', width: size, height: size, color: C.ink));
    }
    return ExcludeSemantics(
      child: CircleAvatar(
        radius: size / 2,
        backgroundColor: C.ink2,
        child: Text(provider.name.isEmpty ? '?' : provider.name.characters.first.toUpperCase(),
            style: TextStyle(fontSize: size * .5, fontWeight: FontWeight.w700, color: Colors.white)),
      ),
    );
  }
}

/// Logo, name and one line, at the top of an AI's own screens.
class AiTop extends StatelessWidget {
  const AiTop(this.provider, {super.key, required this.title, required this.detail});
  final AiProvider provider;
  final Widget title;
  final String detail;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 16),
        child: Row(children: [
          AiLogo(provider, size: 34),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [title, Text(detail, style: const TextStyle(fontSize: 14, color: C.ink4))]),
          ),
        ]),
      );
}

const planChoices = {ModelPlan.free: 'Free', ModelPlan.paid: 'Paid', ModelPlan.both: 'Both'};
