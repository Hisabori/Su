import 'ios_controls.dart';
import 'package:flutter/material.dart';
import '../theme/app_style.dart';
import '../theme/glass_surface.dart';
import 'app_icon.dart';

/// Route shortcuts, rather than tabs that imply a selected destination.
class GlassActionBar extends StatelessWidget {
  const GlassActionBar({super.key, required this.actions});
  final List<({String label, AppIconKind icon, VoidCallback? onPressed})>
      actions;
  @override
  Widget build(BuildContext context) => DecoratedBox(
      decoration: BoxDecoration(
          color: AppStyle.isIos(context) ? AppStyle.surfaceOf(context) : null,
          border: AppStyle.isIos(context)
              ? Border(
                  top: BorderSide(color: AppStyle.lineOf(context), width: .5))
              : null),
      child: SafeArea(
          top: false,
          minimum: AppStyle.isIos(context)
              ? const EdgeInsets.fromLTRB(0, 0, 0, 4)
              : const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    maxWidth: AppStyle.isIos(context) ? 720 : 480),
                child: GlassSurface(
                    radius: AppStyle.isIos(context) ? 0 : 34,
                    padding: const EdgeInsets.all(5),
                    child: Row(children: [
                      for (final action in actions)
                        Expanded(
                            child: Semantics(
                          button: true,
                          enabled: action.onPressed != null,
                          label: action.label,
                          onTap: action.onPressed,
                          excludeSemantics: true,
                          child: AppButton.plain(
                              onPressed: action.onPressed,
                              style: TextButton.styleFrom(
                                  minimumSize: const Size(48, 58),
                                  foregroundColor: AppStyle.inkOf(context),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 8),
                                  shape: const StadiumBorder()),
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AppIcon(action.icon, size: 24),
                                    const SizedBox(height: 5),
                                    Text(action.label,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                            fontSize: 11,
                                            height: 1.2,
                                            fontWeight: FontWeight.w700)),
                                  ])),
                        )),
                    ])),
              ))));
}
