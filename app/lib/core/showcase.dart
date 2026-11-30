import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import 'demo.dart';
import 'theme.dart';

const publicUrl = 'https://mausertheking.github.io/homesafe-baku/';
const sourceUrl = 'https://github.com/Mausertheking/homesafe-baku';

/// On a wide browser window the browser version presents itself: the project
/// story on the left and the live app in a phone frame on the right. Phones
/// and narrow windows get the plain full-screen app.
class ShowcaseFrame extends StatelessWidget {
  const ShowcaseFrame({super.key, required this.child});
  final Widget child;

  static const phoneWidth = 400.0;
  static const phoneHeight = 840.0;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    if (!kIsWeb || !browserEdition || size.width < 1080 || size.height < 640) return child;

    final phoneH = math.min(phoneHeight, size.height - 48);
    final mq = MediaQuery.of(context);
    return Material(
      color: const Color(0xFFEFF4F4),
      child: Row(children: [
        const Expanded(flex: 11, child: _Story()),
        Expanded(
          flex: 9,
          child: Center(
            child: Container(
              width: phoneWidth + 24,
              height: phoneH + 24,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF101618),
                borderRadius: BorderRadius.circular(56),
                boxShadow: const [
                  BoxShadow(color: Color(0x33000000), blurRadius: 60, offset: Offset(0, 30)),
                  BoxShadow(color: Color(0x1A0E6E7E), blurRadius: 120, spreadRadius: 10),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(44),
                child: MediaQuery(
                  data: mq.copyWith(
                    size: Size(phoneWidth, phoneH),
                    padding: EdgeInsets.zero,
                    viewPadding: EdgeInsets.zero,
                  ),
                  child: SizedBox(width: phoneWidth, height: phoneH, child: child),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class _Story extends StatelessWidget {
  const _Story();

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    const white = Colors.white;
    final soft = Colors.white.withValues(alpha: 0.82);
    final features = [
      (Icons.fact_check_rounded, l.showcaseF1, l.showcaseF1Body),
      (Icons.warning_rounded, l.showcaseF2, l.showcaseF2Body),
      (Icons.verified_rounded, l.showcaseF3, l.showcaseF3Body),
      (Icons.forum_rounded, l.showcaseF4, l.showcaseF4Body),
    ];
    const tech = ['Flutter', 'Dart', 'Firebase', 'Cloud Functions', 'Gemini API', 'SHA-256', 'IndexedDB', '250+ automated tests'];

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF073B45), Color(0xFF0E6E7E), Color(0xFF138A8F)],
        ),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(64, 56, 48, 48),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(color: white, borderRadius: BorderRadius.circular(16)),
                child: const Icon(Icons.shield_rounded, color: brandTeal, size: 30),
              ),
              const SizedBox(width: 14),
              const Text('HomeSafe', style: TextStyle(color: white, fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white.withValues(alpha: 0.5)),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text('Baku · ${l.showcaseLanguages}', style: TextStyle(color: soft, fontSize: 12.5, fontWeight: FontWeight.w600)),
              ),
            ]),
            const SizedBox(height: 36),
            Text(l.showcaseTagline,
                style: const TextStyle(color: white, fontSize: 38, height: 1.15, fontWeight: FontWeight.w800, letterSpacing: -0.8)),
            const SizedBox(height: 18),
            Text(l.showcaseWhy, style: TextStyle(color: soft, fontSize: 17, height: 1.55)),
            const SizedBox(height: 32),
            LayoutBuilder(builder: (context, c) {
              final w = (c.maxWidth - 14) / 2;
              return Wrap(spacing: 14, runSpacing: 14, children: [
                for (final (icon, title, body) in features)
                  Container(
                    width: w,
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(icon, color: const Color(0xFFFFD27A), size: 26),
                      const SizedBox(height: 10),
                      Text(title, style: const TextStyle(color: white, fontSize: 16.5, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text(body, style: TextStyle(color: soft, fontSize: 14, height: 1.45)),
                    ]),
                  ),
              ]);
            }),
            const SizedBox(height: 32),
            Text(l.showcaseBuilt.toUpperCase(),
                style: TextStyle(color: soft, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final t in tech)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(t, style: const TextStyle(color: white, fontSize: 13, fontWeight: FontWeight.w600)),
                ),
            ]),
            const SizedBox(height: 36),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: white, borderRadius: BorderRadius.circular(20)),
              child: Row(children: [
                QrImageView(data: publicUrl, size: 104, padding: EdgeInsets.zero, semanticsLabel: publicUrl),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(l.showcaseTry, style: const TextStyle(fontSize: 15, height: 1.45, fontWeight: FontWeight.w600, color: Color(0xFF14262A))),
                    const SizedBox(height: 6),
                    Row(children: [
                      const Icon(Icons.lock_outline_rounded, size: 16, color: brandTeal),
                      const SizedBox(width: 6),
                      Expanded(child: Text(l.showcasePrivacy, style: const TextStyle(fontSize: 13.5, color: Color(0xFF4A5A5D)))),
                    ]),
                    const SizedBox(height: 4),
                    TextButton.icon(
                      style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 36), foregroundColor: brandTeal),
                      onPressed: () => launchUrl(Uri.parse(sourceUrl)),
                      icon: const Icon(Icons.code_rounded, size: 18),
                      label: Text(l.showcaseSource),
                    ),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
