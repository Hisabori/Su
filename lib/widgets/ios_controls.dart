import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../theme/app_style.dart';

class AppNavigationBar extends StatelessWidget implements PreferredSizeWidget {
  const AppNavigationBar(
      {super.key,
      this.title,
      this.actions,
      this.leading,
      this.backgroundColor,
      this.automaticallyImplyLeading = true,
      this.centerTitle});
  final Widget? title, leading;
  final List<Widget>? actions;
  final Color? backgroundColor;
  final bool automaticallyImplyLeading;
  final bool? centerTitle;
  @override
  Size get preferredSize => const Size.fromHeight(52);
  @override
  Widget build(BuildContext context) => AppStyle.isIos(context)
      ? CupertinoNavigationBar(
          transitionBetweenRoutes: false,
          middle: title,
          leading: leading,
          automaticallyImplyLeading: automaticallyImplyLeading,
          backgroundColor: CupertinoColors.systemGroupedBackground
              .resolveFrom(context)
              .withValues(alpha: MediaQuery.highContrastOf(context) ? 1 : .94),
          trailing: actions == null
              ? null
              : Row(mainAxisSize: MainAxisSize.min, children: actions!))
      : AppBar(
          title: title,
          leading: leading,
          actions: actions,
          backgroundColor: backgroundColor,
          automaticallyImplyLeading: automaticallyImplyLeading,
          centerTitle: centerTitle);
}

class AppProgressIndicator extends StatelessWidget {
  const AppProgressIndicator(
      {super.key,
      this.value,
      this.color,
      this.backgroundColor,
      this.semanticsLabel,
      this.semanticsValue,
      this.minHeight});
  final double? value, minHeight;
  final String? semanticsLabel, semanticsValue;
  final Color? color, backgroundColor;
  @override
  Widget build(BuildContext context) {
    if (!AppStyle.isIos(context)) {
      return LinearProgressIndicator(
          value: value,
          color: color,
          backgroundColor: backgroundColor,
          minHeight: minHeight);
    }
    if (value == null) {
      return const Center(
          child: Padding(
              padding: EdgeInsets.all(6), child: CupertinoActivityIndicator()));
    }
    final progress = value!.isFinite ? value!.clamp(0.0, 1.0) : 0.0;
    return Semantics(
        label: semanticsLabel ?? '진행률',
        value: semanticsValue ?? '${(progress * 100).round()}%',
        child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Container(
                height: minHeight ?? 5,
                color: backgroundColor ??
                    CupertinoColors.tertiarySystemFill.resolveFrom(context),
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                    widthFactor: progress,
                    child: ColoredBox(
                        color: color ??
                            CupertinoTheme.of(context).primaryColor)))));
  }
}

/// Real Cupertino controls in the default appearance; preserves legacy rendering.
class AppButton extends StatelessWidget {
  const AppButton.filled(
      {super.key, required this.onPressed, required this.child, this.style})
      : kind = 0,
        icon = null;
  const AppButton.plain(
      {super.key, required this.onPressed, required this.child, this.style})
      : kind = 1,
        icon = null;
  const AppButton.outlined(
      {super.key, required this.onPressed, required this.child, this.style})
      : kind = 2,
        icon = null;
  const AppButton.filledIcon(
      {super.key,
      required this.onPressed,
      required Widget label,
      required this.icon,
      this.style})
      : kind = 0,
        child = label;
  const AppButton.plainIcon(
      {super.key,
      required this.onPressed,
      required Widget label,
      required this.icon,
      this.style})
      : kind = 1,
        child = label;
  const AppButton.outlinedIcon(
      {super.key,
      required this.onPressed,
      required Widget label,
      required this.icon,
      this.style})
      : kind = 2,
        child = label;
  final VoidCallback? onPressed;
  final Widget child;
  final Widget? icon;
  final ButtonStyle? style;
  final int kind;
  Widget get content => icon == null
      ? child
      : Row(
          mainAxisSize: MainAxisSize.min,
          children: [icon!, const SizedBox(width: 8), Flexible(child: child)]);
  @override
  Widget build(BuildContext context) {
    if (!AppStyle.isIos(context)) {
      return switch (kind) {
        0 => FilledButton(onPressed: onPressed, style: style, child: content),
        2 => OutlinedButton(onPressed: onPressed, style: style, child: content),
        _ => TextButton(onPressed: onPressed, style: style, child: content),
      };
    }
    final states = onPressed == null ? {WidgetState.disabled} : <WidgetState>{};
    final scheme = Theme.of(context).colorScheme;
    final foreground = style?.foregroundColor?.resolve(states) ??
        (onPressed == null
            ? AppStyle.mutedOf(context)
            : kind == 0
                ? scheme.onPrimary
                : scheme.primary);
    final background = style?.backgroundColor?.resolve(states) ??
        (kind == 0
            ? scheme.primary
            : kind == 2
                ? scheme.primary.withValues(alpha: .06)
                : null);
    Widget button = CupertinoButton(
      onPressed: onPressed,
      color: background,
      foregroundColor: foreground,
      disabledColor: CupertinoColors.quaternarySystemFill.resolveFrom(context),
      minimumSize:
          style?.minimumSize?.resolve(states) ?? Size(44, kind == 1 ? 44 : 52),
      padding: style?.padding?.resolve(states) ??
          const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      borderRadius: BorderRadius.circular(kind == 1 ? 12 : 26),
      child: DefaultTextStyle.merge(
          style: (style?.textStyle?.resolve(states) ??
                  const TextStyle(fontSize: 17, fontWeight: FontWeight.w600))
              .copyWith(color: foreground),
          child: content),
    );
    if (kind == 2) {
      button = DecoratedBox(
          decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(kind == 1 ? 12 : 26),
              border: Border.all(color: scheme.outlineVariant)),
          child: button);
    }
    return Semantics(
        container: true, enabled: onPressed != null, child: button);
  }
}

class AppAlertDialog extends StatelessWidget {
  const AppAlertDialog(
      {super.key,
      this.title,
      this.content,
      this.actions,
      this.backgroundColor,
      this.scrollable = false});
  final Widget? title, content;
  final Color? backgroundColor;
  final List<Widget>? actions;
  final bool scrollable;
  @override
  Widget build(BuildContext context) {
    if (!AppStyle.isIos(context)) {
      return AlertDialog(
          backgroundColor: backgroundColor,
          title: title,
          content: content,
          actions: actions,
          scrollable: scrollable);
    }
    return CupertinoAlertDialog(
        title: title,
        content: content == null
            ? null
            : Padding(
                padding: const EdgeInsets.only(top: 8),
                child:
                    Material(type: MaterialType.transparency, child: content)),
        actions: [
          for (final action in actions ?? <Widget>[])
            if (action is AppButton)
              CupertinoDialogAction(
                  onPressed: action.onPressed, child: action.child)
            else if (action is TextButton)
              CupertinoDialogAction(
                  onPressed: action.onPressed, child: action.child!)
            else if (action is FilledButton)
              CupertinoDialogAction(
                  onPressed: action.onPressed, child: action.child!)
            else
              action,
        ]);
  }
}

class AppChoiceChip extends StatelessWidget {
  const AppChoiceChip(
      {super.key,
      required this.label,
      required this.selected,
      this.onSelected});
  final Widget label;
  final bool selected;
  final ValueChanged<bool>? onSelected;
  @override
  Widget build(BuildContext context) => AppStyle.isIos(context)
      ? Semantics(
          selected: selected,
          child: CupertinoButton(
              onPressed:
                  onSelected == null ? null : () => onSelected!(!selected),
              minimumSize: const Size(44, 44),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              color: selected
                  ? Theme.of(context).colorScheme.primary
                  : CupertinoColors.tertiarySystemFill.resolveFrom(context),
              foregroundColor: selected
                  ? Theme.of(context).colorScheme.onPrimary
                  : Theme.of(context).colorScheme.onSurface,
              borderRadius: BorderRadius.circular(12),
              child: label))
      : ChoiceChip(label: label, selected: selected, onSelected: onSelected);
}

class AppTextField extends StatelessWidget {
  const AppTextField(
      {super.key,
      this.controller,
      this.decoration = const InputDecoration(),
      this.obscureText = false,
      this.enabled,
      this.readOnly = false,
      this.autofocus = false,
      this.maxLines = 1,
      this.minLines,
      this.maxLength,
      this.onChanged,
      this.onSubmitted,
      this.keyboardType,
      this.textInputAction,
      this.autofillHints,
      this.focusNode,
      this.style,
      this.onTapOutside,
      this.autocorrect = true,
      this.enableSuggestions = true});
  final TextEditingController? controller;
  final InputDecoration decoration;
  final bool obscureText, readOnly, autofocus, autocorrect, enableSuggestions;
  final bool? enabled;
  final int? maxLines, minLines, maxLength;
  final ValueChanged<String>? onChanged, onSubmitted;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final FocusNode? focusNode;
  final TextStyle? style;
  final void Function(PointerDownEvent)? onTapOutside;
  @override
  Widget build(BuildContext context) {
    if (!AppStyle.isIos(context)) {
      return TextField(
          onTapOutside: onTapOutside,
          style: style,
          controller: controller,
          decoration: decoration,
          obscureText: obscureText,
          enabled: enabled,
          readOnly: readOnly,
          autofocus: autofocus,
          maxLines: maxLines,
          minLines: minLines,
          maxLength: maxLength,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          autofillHints: autofillHints,
          focusNode: focusNode,
          autocorrect: autocorrect,
          enableSuggestions: enableSuggestions);
    }
    final field = CupertinoTextField(
      onTapOutside: onTapOutside,
      style: style,
      controller: controller,
      obscureText: obscureText,
      enabled: enabled ?? true,
      readOnly: readOnly,
      autofocus: autofocus,
      maxLines: maxLines,
      minLines: minLines,
      maxLength: maxLength,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      autofillHints: autofillHints,
      focusNode: focusNode,
      autocorrect: autocorrect,
      enableSuggestions: enableSuggestions,
      placeholder: decoration.hintText ?? decoration.labelText,
      prefix: decoration.prefixIcon == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(left: 12),
              child: decoration.prefixIcon),
      suffix: decoration.suffixIcon,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      decoration: BoxDecoration(
          color: CupertinoColors.tertiarySystemFill.resolveFrom(context),
          borderRadius: BorderRadius.circular(12)),
    );
    return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (decoration.labelText != null)
            Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(decoration.labelText!,
                    style: const TextStyle(fontSize: 13))),
          field,
          if (decoration.helperText != null)
            Text(decoration.helperText!, style: const TextStyle(fontSize: 12)),
        ]);
  }
}

class AppSymbol extends StatelessWidget {
  const AppSymbol(this.icon,
      {super.key, this.size, this.color, this.semanticLabel});
  final IconData? icon;
  final double? size;
  final Color? color;
  final String? semanticLabel;
  static final icons = <IconData, IconData>{
    Icons.add_photo_alternate_outlined: CupertinoIcons.photo_on_rectangle,
    Icons.admin_panel_settings_outlined: CupertinoIcons.person_2,
    Icons.arrow_downward: CupertinoIcons.arrow_down,
    Icons.arrow_forward_rounded: CupertinoIcons.arrow_right,
    Icons.chat_bubble_outline: CupertinoIcons.chat_bubble,
    Icons.check_circle_outline: CupertinoIcons.checkmark_circle,
    Icons.close: CupertinoIcons.xmark,
    Icons.cloud_outlined: CupertinoIcons.cloud,
    Icons.cloud_upload: CupertinoIcons.cloud_upload,
    Icons.cloud_upload_outlined: CupertinoIcons.cloud_upload,
    Icons.delete_outline: CupertinoIcons.trash,
    Icons.devices: CupertinoIcons.device_phone_portrait,
    Icons.favorite: CupertinoIcons.heart_fill,
    Icons.favorite_border: CupertinoIcons.heart,
    Icons.health_and_safety_outlined: CupertinoIcons.shield,
    Icons.history: CupertinoIcons.clock,
    Icons.info_outline: CupertinoIcons.info_circle,
    Icons.location_on_outlined: CupertinoIcons.location,
    Icons.lock_outline: CupertinoIcons.lock,
    Icons.logout: CupertinoIcons.square_arrow_right,
    Icons.mic: CupertinoIcons.mic,
    Icons.mic_none: CupertinoIcons.mic,
    Icons.more_horiz: CupertinoIcons.ellipsis,
    Icons.motion_photos_off: CupertinoIcons.pause_circle,
    Icons.motion_photos_on: CupertinoIcons.play_circle,
    Icons.ondemand_video: CupertinoIcons.tv,
    Icons.pause: CupertinoIcons.pause,
    Icons.person_outline: CupertinoIcons.person,
    Icons.play_arrow: CupertinoIcons.play_fill,
    Icons.play_circle_outline: CupertinoIcons.play_circle,
    Icons.recycling_outlined: CupertinoIcons.arrow_3_trianglepath,
    Icons.refresh: CupertinoIcons.arrow_clockwise,
    Icons.replay: CupertinoIcons.arrow_counterclockwise,
    Icons.schedule: CupertinoIcons.clock,
    Icons.search: CupertinoIcons.search,
    Icons.settings_outlined: CupertinoIcons.gear,
    Icons.spa_outlined: CupertinoIcons.circle,
    Icons.toggle_off: CupertinoIcons.circle,
    Icons.toggle_on: CupertinoIcons.checkmark_circle_fill,
    Icons.tune: CupertinoIcons.slider_horizontal_3,
    Icons.view_agenda_outlined: CupertinoIcons.rectangle_grid_1x2,
    Icons.view_list_outlined: CupertinoIcons.list_bullet,
    Icons.visibility_off_outlined: CupertinoIcons.eye_slash,
    Icons.visibility_outlined: CupertinoIcons.eye,
    Icons.volume_up: CupertinoIcons.speaker_2_fill
  };
  @override
  Widget build(BuildContext context) =>
      Icon(AppStyle.isIos(context) ? icons[icon] ?? icon : icon,
          size: size, color: color, semanticLabel: semanticLabel);
}

class AppSelectionField<T> extends StatelessWidget {
  const AppSelectionField(
      {super.key,
      required this.initialValue,
      required this.items,
      required this.onChanged,
      this.decoration = const InputDecoration()});
  final T? initialValue;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final InputDecoration decoration;
  @override
  Widget build(BuildContext context) {
    if (!AppStyle.isIos(context)) {
      return DropdownButtonFormField<T>(
          initialValue: initialValue,
          items: items,
          onChanged: onChanged,
          decoration: decoration);
    }
    final chosen = items.where((item) => item.value == initialValue);
    return CupertinoButton(
        onPressed: onChanged == null
            ? null
            : () async {
                final next = await showCupertinoModalPopup<T>(
                    context: context,
                    builder: (sheet) => CupertinoActionSheet(
                        title: Text(decoration.labelText ?? '선택'),
                        actions: [
                          for (final item in items)
                            CupertinoActionSheetAction(
                                onPressed: () =>
                                    Navigator.pop(sheet, item.value),
                                child: item.child)
                        ],
                        cancelButton: CupertinoActionSheetAction(
                            onPressed: () => Navigator.pop(sheet),
                            child: const Text('취소'))));
                if (next != null && context.mounted) onChanged?.call(next);
              },
        child: Row(children: [
          Text(decoration.labelText ?? '선택'),
          const Spacer(),
          if (chosen.isNotEmpty) chosen.first.child,
          const SizedBox(width: 8),
          const Icon(CupertinoIcons.chevron_down, size: 16)
        ]));
  }
}

class AppNotice {
  AppNotice._(this.context);
  final BuildContext context;
  static AppNotice of(BuildContext context) => AppNotice._(context);
  static OverlayEntry? _entry;
  static OverlayState? _owner;
  static void _clear() {
    final entry = _entry, owner = _owner;
    _entry = null;
    _owner = null;
    if (entry != null && owner?.mounted == true) {
      entry.remove();
      entry.dispose();
    }
  }

  void showSnackBar(SnackBar notice) {
    if (!context.mounted) return;
    if (!AppStyle.isIos(context)) {
      ScaffoldMessenger.of(context).showSnackBar(notice);
      return;
    }
    _clear();
    _owner = Overlay.of(context, rootOverlay: true);
    _entry = OverlayEntry(
        builder: (context) => _NoticeLifetime(
            duration: notice.duration,
            onTimeout: _clear,
            child: Positioned(
                top: MediaQuery.paddingOf(context).top + 12,
                left: 16,
                right: 16,
                child: Semantics(
                    liveRegion: true,
                    child: CupertinoPopupSurface(
                        child: Padding(
                            padding: const EdgeInsets.fromLTRB(18, 8, 8, 8),
                            child: Row(children: [
                              Expanded(
                                  child: DefaultTextStyle(
                                      style: CupertinoTheme.of(context)
                                          .textTheme
                                          .textStyle,
                                      child: notice.content)),
                              CupertinoButton(
                                  onPressed: _clear,
                                  child: Semantics(
                                      label: '알림 닫기',
                                      child: Icon(CupertinoIcons.xmark,
                                          size: 18))),
                            ])))))));
    _owner!.insert(_entry!);
  }
}

class _NoticeLifetime extends StatefulWidget {
  const _NoticeLifetime(
      {required this.duration, required this.onTimeout, required this.child});
  final Duration duration;
  final VoidCallback onTimeout;
  final Widget child;
  @override
  State<_NoticeLifetime> createState() => _NoticeLifetimeState();
}

class _NoticeLifetimeState extends State<_NoticeLifetime> {
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    timer = Timer(widget.duration, widget.onTimeout);
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
