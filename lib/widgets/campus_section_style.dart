import 'package:flutter/material.dart';

/// Scoped to Repository/Pustaka only. Account header and global tabs unchanged.
ThemeData campusSectionTheme(BuildContext context) {
  final base = Theme.of(context);
  const navy = Color(0xFF143259);
  const ink = Color(0xFF172536);
  const muted = Color(0xFF637083);
  const line = Color(0xFFDCE2E9);
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  OutlineInputBorder border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: BorderSide(color: color),
  );
  return base.copyWith(
    scaffoldBackgroundColor: const Color(0xFFF5F6F8),
    colorScheme: base.colorScheme.copyWith(
      primary: navy,
      surface: Colors.white,
      onSurface: ink,
    ),
    textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink),
    cardTheme: CardThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: line),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      border: border(line),
      enabledBorder: border(line),
      focusedBorder: border(navy),
      labelStyle: const TextStyle(fontSize: 14, color: muted),
      hintStyle: const TextStyle(fontSize: 14, color: muted),
      prefixIconColor: muted,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: navy,
        foregroundColor: Colors.white,
        elevation: 0,
        minimumSize: const Size(48, 48),
        shape: shape,
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: navy,
        side: const BorderSide(color: line),
        shape: shape,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: Colors.white,
      selectedColor: const Color(0xFFE9EFF7),
      side: const BorderSide(color: line),
      showCheckmark: false,
      labelStyle: const TextStyle(
        color: navy,
        fontSize: 13,
        fontWeight: FontWeight.w500,
      ),
      secondaryLabelStyle: const TextStyle(
        color: navy,
        fontSize: 13,
        fontWeight: FontWeight.w700,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
    ),
    dividerTheme: const DividerThemeData(color: line, thickness: 1, space: 24),
  );
}

class CampusSectionTitle extends StatelessWidget {
  const CampusSectionTitle(this.title, {super.key, this.subtitle, this.action});
  final String title;
  final String? subtitle;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4, bottom: 22),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 25,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF172536),
                ),
              ),
            ),
            if (action != null) action!,
          ],
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 7),
          Text(
            subtitle!,
            style: const TextStyle(
              fontSize: 14,
              height: 1.5,
              color: Color(0xFF637083),
            ),
          ),
        ],
      ],
    ),
  );
}
