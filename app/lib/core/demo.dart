import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../l10n/app_localizations.dart';
import 'widgets.dart';

/// Browser edition: the public web link (GitHub Pages), built with
/// `--dart-define=BROWSER_EDITION=true`. No Firebase and no account: the
/// evidence log, letters and reports are created and stored in the visitor's
/// own browser. The AI assistant goes through a small proxy
/// (`--dart-define=ASSISTANT_URL=...`) that keeps the Gemini key on the
/// server; the app never sees it.
const browserEdition = bool.fromEnvironment('BROWSER_EDITION') || bool.fromEnvironment('DEMO');

/// Kept for older call sites: the browser edition runs as a guest.
const demoMode = browserEdition;

/// Proxy endpoint for the AI assistant in the browser edition (empty = off).
const assistantUrl = String.fromEnvironment('ASSISTANT_URL');

/// Shown where a feature needs an account (full app only).
class AccountRequiredView extends StatelessWidget {
  const AccountRequiredView({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    if (browserEdition) return UnavailableView(message: l.demoFeatureOff, icon: Icons.cloud_off_rounded);
    return UnavailableView(message: l.signInRequired, actionLabel: l.signIn, action: () => context.push('/sign-in'));
  }
}
