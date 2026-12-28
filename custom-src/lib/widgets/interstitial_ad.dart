import 'package:flutter/material.dart';

import '../services/admob_service.dart';

/// Full-screen Google AdMob test interstitial shown before a free connection.
/// If the test ad cannot load, the user is not permanently blocked from VPN.
Future<bool> showConnectAdGate(BuildContext context) async {
  final shown = await AdMobService.showInterstitial();
  return shown || context.mounted;
}
