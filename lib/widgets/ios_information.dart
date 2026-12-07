import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../theme/app_style.dart';

class IosStatusPill extends StatelessWidget {
  const IosStatusPill(
      {super.key, required this.label, this.icon, this.emphasized = false});
  final String label;
  final IconData? icon;
  final bool emphasized;
  @override
  Widget build(BuildContext context) {
    final color = emphasized
        ? Theme.of(context).colorScheme.primary
        : AppStyle.mutedOf(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
          color: color.withValues(
              alpha: MediaQuery.highContrastOf(context) ? .16 : .08),
          borderRadius: BorderRadius.circular(12)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[
          ExcludeSemantics(child: Icon(icon, color: color, size: 16)),
          const SizedBox(width: 6)
        ],
        Flexible(
            child: Text(label,
                style: TextStyle(
                    fontSize: 13,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: color))),
      ]),
    );
  }
}

class IosSectionHeading extends StatelessWidget {
  const IosSectionHeading({super.key, required this.title, this.subtitle});
  final String title;
  final String? subtitle;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Semantics(
              header: true,
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.4))),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(subtitle!,
                style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: AppStyle.mutedOf(context)))
          ],
        ]),
      );
}

class IosTimeRange extends StatelessWidget {
  const IosTimeRange({super.key, required this.start, required this.end});
  final String start, end;
  Widget tile(
          BuildContext context, String label, String value, IconData icon) =>
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color:
                Theme.of(context).colorScheme.primary.withValues(alpha: .055),
            borderRadius: BorderRadius.circular(18),
            border: MediaQuery.highContrastOf(context)
                ? Border.all(color: AppStyle.lineOf(context))
                : null),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            ExcludeSemantics(
                child: Icon(icon, size: 16, color: AppStyle.mutedOf(context))),
            const SizedBox(width: 6),
            Expanded(
                child: Text(label,
                    style: TextStyle(
                        fontSize: 13, color: AppStyle.mutedOf(context))))
          ]),
          const SizedBox(height: 10),
          Text(value,
              style: TextStyle(
                  fontSize: 23,
                  height: 1.3,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.5,
                  color: AppStyle.inkOf(context))),
        ]),
      );
  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, constraints) {
        final first = tile(context, '근무 시작', start, CupertinoIcons.sunrise);
        final last = tile(context, '근무 종료', end, CupertinoIcons.sunset);
        if (constraints.maxWidth < 280 ||
            MediaQuery.textScalerOf(context).scale(16) > 22) {
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [first, const SizedBox(height: 10), last]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: first),
          const SizedBox(width: 10),
          Expanded(child: last)
        ]);
      });
}
