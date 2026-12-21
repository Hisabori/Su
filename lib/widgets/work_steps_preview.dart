import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models/work_info.dart';
import '../theme/app_style.dart';
import 'ios_controls.dart';

/// Collapsible, read-only preview of server-assigned [WorkStep]s before a shift
/// begins. Uses only server-supplied fields and never mutates session state.
class WorkStepsPreview extends StatefulWidget {
  const WorkStepsPreview({super.key, required this.steps});

  final List<WorkStep> steps;

  @override
  State<WorkStepsPreview> createState() => _WorkStepsPreviewState();
}

class _WorkStepsPreviewState extends State<WorkStepsPreview> {
  bool _expanded = false;

  String _durationLabel(int seconds) {
    if (seconds >= 60) {
      final mins = seconds ~/ 60;
      final rem = seconds % 60;
      return rem > 0 ? '$mins분 $rem초' : '$mins분';
    }
    return '$seconds초';
  }

  @override
  Widget build(BuildContext context) {
    if (widget.steps.isEmpty) return const SizedBox.shrink();
    final muted = AppStyle.mutedOf(context);
    final accent = AppStyle.blueOf(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: AppButton.plainIcon(
            onPressed: () => setState(() => _expanded = !_expanded),
            icon: AppSymbol(
              _expanded
                  ? CupertinoIcons.chevron_up
                  : CupertinoIcons.list_bullet,
              size: 16,
            ),
            label: Text(
              _expanded
                  ? '단계 미리보기 접기'
                  : '단계 미리보기 (${widget.steps.length}개)',
            ),
          ),
        ),
        if (_expanded)
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppStyle.isDark(context)
                  ? const Color(0xFF25262B)
                  : const Color(0xFFF4F6FA),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < widget.steps.length; i++) ...[
                  if (i > 0) const Divider(height: 16),
                  _buildStepRow(context, i + 1, widget.steps[i], accent, muted),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildStepRow(
    BuildContext context,
    int orderLabel,
    WorkStep step,
    Color accent,
    Color muted,
  ) {
    final questionCount = step.questions.isEmpty ? 1 : step.questions.length;
    final hasVideo =
        step.videoPath != null && step.videoPath!.trim().isNotEmpty;
    final hasStartTime =
        step.startTime != null && step.startTime!.trim().isNotEmpty;
    final tags = <String>[
      '질문 $questionCount개',
      if (step.workSeconds > 0) '작업 ${_durationLabel(step.workSeconds)}',
      if (hasStartTime) '예정 ${step.startTime!.trim()}',
      if (hasVideo) '영상 안내',
    ];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: .14),
            shape: BoxShape.circle,
          ),
          child: Text(
            '$orderLabel',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: accent,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                step.name,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppStyle.inkOf(context),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                tags.join(' · '),
                style: TextStyle(fontSize: 12, color: muted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
