// The words on the AI screens, in one place.

import '../model/ai_model.dart';
import '../model/ai_provider.dart';
import '../model/saved_ai.dart';
import '../net/ai_problem.dart';

class AiCopy {
  const AiCopy._();

  static const title = 'AI for reading';
  static const covered = 'Name, MR number, phone and CNIC are covered on this device before a page is sent.';
  static const keyLocked = 'The key is locked on this device and never shown again.';
  static const sampleNote = 'The sample is one short made-up page. Real pages can be harder, so you still check every value.';
  static const listNote = 'The list also updates by itself, at most once a day. Models that can’t read photos are left out.';
  static const onlyConsultant = 'Only a consultant with full access can add or change an AI.';

  static String badKey(AiProvider p) =>
      '${p.name} didn’t accept this key. Copy the whole key again${p.keyPlace.isEmpty ? '' : ' from ${p.keyPlace}'} and paste it here.';

  static const notAnAi = 'Nothing at this address answers like an AI. Check the address and the connection type.';

  /// Why the test stopped: a title for the screen, one line for the step, and what to do.
  static ({String title, String step, String advice}) stopped(AiProblem problem, String ai, String model, int score, String place) => switch (problem) {
        AiProblem.offline => (
            title: 'Couldn’t connect',
            step: 'No answer. The internet may be off.',
            advice: 'Your key is still here. Check the internet and try again, or save it now and test it later.',
          ),
        AiProblem.noCredit => (
            title: 'No credit left',
            step: '$ai says the account has no credit.',
            advice: 'The key is right. Add credit at $place and try again, or choose a free model.',
          ),
        AiProblem.cannotRead => (
            title: 'This model can’t read pages',
            step: score > 0 ? '$model got only $score of 12 values right' : '$model couldn’t read the photo',
            advice: 'The key works. Choose another $ai model, or add a different AI.',
          ),
        AiProblem.modelUnavailable => (
            title: 'This model isn’t available',
            step: 'Your key can’t use $model',
            advice: 'The key works. Choose another $ai model, or add a different AI.',
          ),
        AiProblem.busy => (
            title: '$ai is busy',
            step: 'It didn’t answer in time',
            advice: 'Your key is still here. Try again in a minute, or save it now and test it later.',
          ),
        _ => (
            title: 'The test didn’t finish',
            step: '$ai gave an answer CardioReg doesn’t understand',
            advice: 'Your key is still here. Try again, or add a different AI.',
          ),
      };

  static String refreshProblem(AiProblem p, String ai) => switch (p) {
        AiProblem.offline => 'No internet. The list was not updated.',
        AiProblem.badKey => '$ai no longer accepts this key.',
        AiProblem.limit || AiProblem.busy => '$ai is busy. Try again in a minute.',
        _ => 'The list could not be updated. Try again later.',
      };

  /// [unknown]: the list also has models that may be free or paid.
  static String plan(ModelPlan p, AiProvider provider, {bool unknown = false}) => switch (p) {
        ModelPlan.free => unknown ? 'Free models, and new ones not yet known to be free.' : 'Only free models are shown and used.',
        ModelPlan.paid => '${unknown ? 'Paid models, and new ones not yet known to be paid.' : 'Only paid models are shown and used.'} ${company(provider)} charges you.',
        ModelPlan.both => 'All models are shown. Automatic still uses a free one first.',
      };

  static String company(AiProvider p) => p.origin == AiOrigin.own || p.freeRule == FreeRule.price ? p.name : p.company.split(',').first;

  static String cost(AiModel m) => [
        if (m.retiring) 'Being switched off soon',
        if (m.photos == null) 'Not known if it can read photos',
        if (m.free == true) 'Free',
        if (m.free == false)
          m.priceIn == null || m.priceOut == null ? 'Paid' : 'Paid, \$${_money(m.priceIn!)} in and \$${_money(m.priceOut!)} out per million tokens',
        if (m.free == null && m.photos != null) 'Not known if it is free',
      ].join('. ');

  static String _money(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(v < 0.1 ? 3 : 2).replaceFirst(RegExp(r'0+$'), '');

  /// "Gemini Helium", but "OpenRouter, Particle-1".
  static String modelOf(SavedAi ai, AiModel? m) => m == null
      ? 'No model to use'
      : m.name.toLowerCase().contains(ai.name.toLowerCase())
          ? m.name
          : '${ai.name}, ${m.name}';

  static const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  static String day(DateTime d) => '${d.toLocal().day} ${_months[d.toLocal().month - 1]}';

  static String updated(DateTime? at, DateTime now) {
    if (at == null) return 'Not updated yet';
    final t = at.toLocal();
    if (now.difference(t).inMinutes < 2) return 'Updated just now';
    final time = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return t.year == now.year && t.month == now.month && t.day == now.day ? 'Updated today, $time' : 'Updated ${day(t)}, $time';
  }
}
