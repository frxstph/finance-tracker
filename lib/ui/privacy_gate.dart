import 'package:flutter/material.dart';

import '../state/lock_controller.dart';
import 'pin_pages.dart';

/// Before showing hidden amounts (or copying them): fingerprint or face,
/// else the PIN, when the app lock is on. True straight away without a lock.
Future<bool> confirmShowAmounts(BuildContext context) async {
  final lock = LockScope.read(context);
  if (!lock.enabled) return true;
  if (lock.biometrics && await lock.confirmBiometrics('Show your amounts')) {
    return true;
  }
  if (!context.mounted) return false;
  return askCurrentPin(context, title: 'Enter your PIN to show amounts');
}
