import 'package:flutter/material.dart';

class C {
  static const bg = Color(0xFF000000);
  static const surface = Color(0xFF101012);
  static const surface2 = Color(0xFF17171A);
  static const surface3 = Color(0xFF242428);
  static const accent = Color(0xFFC6F135); // lime
  static const accent2 = Color(0xFFFF5468); // record / destructive
  static const text = Color(0xFFF4F4F5);
  static const dim = Color(0xFF8C8C93);
  static const hairline = Color(0x1AFFFFFF);
  static const videoClip = Color(0xFF26282B);
  static const audioClip = Color(0xFF1A1A1D);
  static const textClip = Color(0xFF1A1A1D);
}

ThemeData buildTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: C.bg,
    colorScheme: const ColorScheme.dark(
      primary: C.accent,
      secondary: C.accent2,
      surface: C.surface,
      onPrimary: Colors.black,
    ),
    textTheme: base.textTheme.apply(
      fontFamily: 'Poppins',
      bodyColor: C.text,
      displayColor: C.text,
    ),
    splashFactory: NoSplash.splashFactory,
    sliderTheme: const SliderThemeData(
      trackHeight: 2.5,
      activeTrackColor: C.accent,
      inactiveTrackColor: C.surface3,
      thumbColor: Colors.white,
      overlayShape: RoundSliderOverlayShape(overlayRadius: 14),
      thumbShape: RoundSliderThumbShape(
        enabledThumbRadius: 7,
        elevation: 0,
        pressedElevation: 0,
      ),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder()},
    ),
  );
}

String fmtTime(int ms, {bool frac = false}) {
  final s = ms / 1000;
  final m = s ~/ 60;
  final sec = (s % 60);
  final base =
      '${m.toString().padLeft(2, '0')}:${sec.floor().toString().padLeft(2, '0')}';
  return frac ? '$base.${((sec - sec.floor()) * 10).floor()}' : base;
}
