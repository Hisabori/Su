import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'appearance_scope.dart';

abstract final class IosStyle {
  static ThemeData build(ThemeData base, {required bool dark}) {
    final background = dark ? const Color(0xFF000000) : const Color(0xFFF2F2F7);
    final surface = dark ? const Color(0xFF1C1C1E) : Colors.white;
    final ink = dark ? const Color(0xFFF2F2F7) : const Color(0xFF1C1C1E);
    final secondary = dark ? const Color(0xFFAEAEB2) : const Color(0xFF636366);
    final blue = dark ? const Color(0xFF8EC1FF) : const Color(0xFF0066CC);
    final onBlue = dark ? const Color(0xFF001B38) : Colors.white;
    final line = dark ? const Color(0xFF38383A) : const Color(0xFFE5E5EA);
    final colors = base.colorScheme.copyWith(
        primary: blue,
        onPrimary: onBlue,
        secondary: blue,
        surface: surface,
        onSurface: ink,
        onSurfaceVariant: secondary,
        outlineVariant: line);
    return base.copyWith(
      extensions: const [BetaTheme(), IosTheme()],
      platform: TargetPlatform.iOS,
      pageTransitionsTheme: PageTransitionsTheme(builders: {
        for (final platform in TargetPlatform.values)
          platform: const CupertinoPageTransitionsBuilder(),
      }),
      textSelectionTheme: TextSelectionThemeData(
          cursorColor: blue,
          selectionColor: blue.withValues(alpha: .2),
          selectionHandleColor: blue),
      textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
              minimumSize: const Size(44, 44),
              foregroundColor: blue,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              textStyle:
                  const TextStyle(fontSize: 17, fontWeight: FontWeight.w600))),
      elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
              elevation: 0,
              minimumSize: const Size(44, 50),
              backgroundColor: blue,
              foregroundColor: onBlue,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)))),
      colorScheme: colors,
      splashFactory: NoSplash.splashFactory,
      highlightColor: blue.withValues(alpha: .08),
      progressIndicatorTheme:
          ProgressIndicatorThemeData(color: blue, linearTrackColor: line),
      popupMenuTheme: PopupMenuThemeData(
          color: surface,
          surfaceTintColor: Colors.transparent,
          elevation: 8,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle:
              TextStyle(fontFamily: 'NanumGothic', fontSize: 17, color: ink)),
      scaffoldBackgroundColor: background,
      cupertinoOverrideTheme: CupertinoThemeData(
          brightness: dark ? Brightness.dark : Brightness.light,
          primaryColor: blue),
      textTheme: base.textTheme
          .apply(bodyColor: ink, displayColor: ink)
          .copyWith(
              headlineLarge: TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                  letterSpacing: -.6,
                  color: ink),
              titleLarge: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  height: 1.3,
                  color: ink),
              bodyLarge: TextStyle(fontSize: 17, height: 1.45, color: ink),
              bodyMedium: TextStyle(fontSize: 15, height: 1.45, color: ink),
              labelLarge:
                  const TextStyle(fontSize: 17, fontWeight: FontWeight.w600))
          .apply(fontFamily: 'NanumGothic'),
      appBarTheme: base.appBarTheme.copyWith(
          backgroundColor: background,
          foregroundColor: ink,
          toolbarHeight: 52,
          titleTextStyle: TextStyle(
              fontFamily: 'NanumGothic',
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: ink)),
      iconTheme: IconThemeData(color: blue, size: 24),
      iconButtonTheme: IconButtonThemeData(
          style: IconButton.styleFrom(
              foregroundColor: blue,
              backgroundColor: Colors.transparent,
              minimumSize: const Size(44, 44),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)))),
      cardTheme: CardThemeData(
          color: surface,
          elevation: 0,
          margin: EdgeInsets.zero,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
      filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
              minimumSize: const Size(44, 52),
              backgroundColor: blue,
              foregroundColor: onBlue,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
              textStyle: const TextStyle(
                  fontFamily: 'NanumGothic',
                  fontSize: 17,
                  fontWeight: FontWeight.w600))),
      outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
              minimumSize: const Size(44, 50),
              foregroundColor: blue,
              side: BorderSide(color: line),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)))),
      listTileTheme: base.listTileTheme.copyWith(
          minTileHeight: 52,
          titleTextStyle:
              TextStyle(fontFamily: 'NanumGothic', fontSize: 17, color: ink),
          subtitleTextStyle: TextStyle(
              fontFamily: 'NanumGothic',
              fontSize: 13,
              height: 1.4,
              color: secondary)),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
          filled: true,
          fillColor: dark ? const Color(0xFF2C2C2E) : const Color(0xFFEFEFF4),
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: blue, width: 2))),
      dividerTheme: DividerThemeData(color: line, thickness: .5, space: 1),
      snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xFF1C1C1E),
          contentTextStyle: const TextStyle(
              fontFamily: 'NanumGothic',
              fontSize: 15,
              height: 1.4,
              color: Color(0xFFF2F2F7)),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
      bottomSheetTheme: base.bottomSheetTheme.copyWith(
          showDragHandle: true,
          backgroundColor: surface,
          shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)))),
      dialogTheme: base.dialogTheme.copyWith(
          backgroundColor: surface,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
    );
  }
}
