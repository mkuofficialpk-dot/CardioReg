/// The module's own settings (screen 43). Stored by the store layer; plain values here.
class CaptureSettings {
  const CaptureSettings({
    this.deleteAfterDays = 7,
    this.remindDayBefore = true,
    this.keepPhotosAfterConfirming = false,
    this.icuTipsSeen = false,
  });

  /// Unread pages are deleted this many days after the session was last changed (decision of 17 Dec 2026: 7).
  final int deleteAfterDays;

  /// Show a note in the record a day before unread pages are deleted.
  final bool remindDayBefore;

  /// Off: photos are deleted once their values are added to the record.
  final bool keepPhotosAfterConfirming;

  /// "Don't show again" was ticked on the ICU photo tips.
  final bool icuTipsSeen;

  static const defaults = CaptureSettings();

  /// Allowed choices for [deleteAfterDays].
  static const dayChoices = [3, 7, 14, 30];

  CaptureSettings copyWith(
          {int? deleteAfterDays, bool? remindDayBefore, bool? keepPhotosAfterConfirming, bool? icuTipsSeen}) =>
      CaptureSettings(
        deleteAfterDays: deleteAfterDays ?? this.deleteAfterDays,
        remindDayBefore: remindDayBefore ?? this.remindDayBefore,
        keepPhotosAfterConfirming: keepPhotosAfterConfirming ?? this.keepPhotosAfterConfirming,
        icuTipsSeen: icuTipsSeen ?? this.icuTipsSeen,
      );

  Map<String, Object?> toJson() =>
      {
        'delete_after_days': deleteAfterDays,
        'remind': remindDayBefore,
        'keep_photos': keepPhotosAfterConfirming,
        'icu_tips_seen': icuTipsSeen,
      };

  static CaptureSettings fromJson(Map<String, Object?>? j) {
    if (j == null) return defaults;
    final days = (j['delete_after_days'] as num?)?.toInt();
    return CaptureSettings(
      deleteAfterDays: dayChoices.contains(days) ? days! : defaults.deleteAfterDays,
      remindDayBefore: j['remind'] is bool ? j['remind'] as bool : defaults.remindDayBefore,
      keepPhotosAfterConfirming: j['keep_photos'] == true,
      icuTipsSeen: j['icu_tips_seen'] == true,
    );
  }
}
