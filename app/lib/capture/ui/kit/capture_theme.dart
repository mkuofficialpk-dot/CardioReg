// The module's look is the app's shared one (widgets/kit.dart), which was taken from this module's design. Wrap module
// screens in CaptureTheme; the parts are exported here so a screen needs one import.

import 'package:flutter/material.dart';

import '../../../widgets/kit.dart';

export '../../../widgets/kit.dart';

class CaptureTheme extends StatelessWidget {
  const CaptureTheme({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => KitTheme(child: child);
}
