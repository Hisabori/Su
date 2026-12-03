import 'ios_controls.dart';
import 'dart:ui';
import 'package:flutter/material.dart';

/// App guidance, visually distinct from browser/OS permission prompts.
class GlassNoticeDialog extends StatelessWidget {
  const GlassNoticeDialog({super.key, required this.message});
  final String message;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final contrast = MediaQuery.highContrastOf(context);
    final ink = dark ? Colors.white : const Color(0xFF161619);
    final content = Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
            color: (dark ? const Color(0xFF27272C) : const Color(0xFFF3F4F7))
                .withValues(alpha: contrast ? 1 : .87),
            borderRadius: BorderRadius.circular(32),
            border:
                Border.all(color: ink.withValues(alpha: contrast ? .6 : .12))),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('수호천사 안내',
                  style: TextStyle(
                      fontSize: 13, color: ink.withValues(alpha: .7))),
              const SizedBox(height: 10),
              Text('체크리스트를 먼저 완료해 주세요',
                  style: TextStyle(
                      fontSize: 20,
                      height: 1.4,
                      fontWeight: FontWeight.w700,
                      color: ink)),
              const SizedBox(height: 12),
              Text(message,
                  style: TextStyle(
                      fontSize: 16,
                      height: 1.5,
                      color: ink.withValues(alpha: .8))),
              const SizedBox(height: 24),
              AppButton.filled(
                  style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 52),
                      backgroundColor: ink.withValues(alpha: dark ? .18 : .1),
                      foregroundColor: ink,
                      shape: const StadiumBorder()),
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('확인')),
            ]));
    return Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: ClipRRect(
                borderRadius: BorderRadius.circular(32),
                child: contrast
                    ? SingleChildScrollView(child: content)
                    : BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                        child: SingleChildScrollView(child: content)))));
  }
}
