import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// AeroVerse design tokens: Cabin night.
// Neutral charcoal surfaces for a dim cabin, with one warm sand accent.

class AeroColors {
  AeroColors._();

  // Charcoal steps. Older navy names remain as aliases so every screen follows the same ramp.
  static const Color navy900 = Color(0xFF141516);
  static const Color navy800 = Color(0xFF1C1D1F);
  static const Color navy700 = Color(0xFF242527);
  static const Color navy600 = Color(0xFF2E2F31);
  static const Color navy500 = Color(0xFF3A3B3D);

  // Warm sand accent. Older sky names map to the accent and its quiet surfaces.
  static const Color accent = Color(0xFFD8C7A1);
  static const Color accentInk = Color(0xFF1A1812);
  static const Color sky500 = accent;
  static const Color sky400 = accent;
  static const Color sky300 = Color(0xFFC9BC9C);
  static const Color sky200 = Color(0xFF4A4436);
  static const Color sky100 = Color(0xFF2A2B2D);
  static const Color sky50 = Color(0xFF242527);

  static const Color surface = Color(0xFF141516);
  static const Color surfaceCard = Color(0xFF1C1D1F);
  static const Color surfaceCardHover = Color(0xFF242527);
  static const Color surfaceDim = Color(0xFF1C1D1F);
  static const Color surfaceRaised = Color(0xFF242527);
  static const Color border = Color(0x17FFFFFF);
  static const Color borderLight = Color(0x12FFFFFF);
  static const Color borderGlow = Color(0xFF3A3B3D);

  static const Color textPrimary = Color(0xFFF2F2F0);
  static const Color textSecondary = Color(0xFFB4B4B0);
  static const Color textTertiary = Color(0xFF8A8A84);
  static const Color textOnDark = Color(0xFFF2F2F0);
  static const Color textOnAccent = accentInk;

  static const Color success = Color(0xFF9FD3AD);
  static const Color successSoft = Color(0xFF26352C);
  static const Color warning = Color(0xFFE0C27A);
  static const Color warningSoft = Color(0xFF332C1C);
  static const Color error = Color(0xFFE58A84);
  static const Color errorSoft = Color(0xFF3A2322);

  static const Color outgoingBubble = Color(0xFF3A352B);
  static const Color incomingBubble = Color(0xFF242527);
  static const Color threadBackground = Color(0xFF141516);

  static const Color observed = Color(0xFF9FD3AD);
  static const Color estimated = accent;
  static const Color unknown = Color(0xFF8A8A84);

  static const Color earthDark = Color(0xFF141516);
  static const Color earthMid = Color(0xFF1C1D1F);
  static const Color earthSurface = Color(0xFF1C1D1F);
  static const Color earthCard = Color(0xFF242527);
  static const Color earthBorder = Color(0xFF343638);
  static const Color earthTextPrimary = Color(0xFFF2F2F0);
  static const Color earthTextSecondary = Color(0xFFB4B4B0);
  static const Color earthTextDim = Color(0xFF8A8A84);
  static const Color earthAccentCyan = accent;
  static const Color earthAccentGreen = Color(0xFF9FD3AD);
  static const Color earthAccentAmber = Color(0xFFE0C27A);
  static const Color earthGlow = accent;

  // Solid fills kept under the earlier gradient names used across screens.
  static const LinearGradient appBarGradient = LinearGradient(
    colors: [surface, surface],
  );

  static const LinearGradient cardGradient = LinearGradient(
    colors: [surfaceCard, surfaceCard],
  );

  static const LinearGradient accentGradient = LinearGradient(
    colors: [accent, accent],
  );

  static const LinearGradient surfaceGradient = LinearGradient(
    colors: [surface, surface],
  );
}

class AeroTheme {
  AeroTheme._();

  static const String fontFamily = 'Figtree';

  static ThemeData light() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AeroColors.accent,
      brightness: Brightness.dark,
      primary: AeroColors.accent,
      onPrimary: AeroColors.accentInk,
      primaryContainer: AeroColors.surfaceRaised,
      onPrimaryContainer: AeroColors.textPrimary,
      secondary: AeroColors.textSecondary,
      onSecondary: AeroColors.surface,
      secondaryContainer: AeroColors.surfaceRaised,
      onSecondaryContainer: AeroColors.textPrimary,
      tertiary: AeroColors.warning,
      surface: AeroColors.surface,
      onSurface: AeroColors.textPrimary,
      onSurfaceVariant: AeroColors.textSecondary,
      outline: AeroColors.border,
      outlineVariant: AeroColors.borderLight,
      error: AeroColors.error,
      surfaceContainerHighest: AeroColors.surfaceRaised,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: fontFamily,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AeroColors.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: AeroColors.surface,
        foregroundColor: AeroColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: SystemUiOverlayStyle.light.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: AeroColors.surface,
        ),
        titleTextStyle: const TextStyle(
          fontFamily: fontFamily,
          fontSize: 22,
          fontWeight: FontWeight.w500,
          letterSpacing: -0.3,
          color: AeroColors.textPrimary,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: AeroColors.surfaceCard,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        margin: const EdgeInsets.symmetric(horizontal: 0, vertical: 6),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: Colors.transparent,
        selectedColor: Colors.transparent,
        labelStyle: const TextStyle(fontFamily: fontFamily, fontSize: 14, fontWeight: FontWeight.w400, color: AeroColors.textTertiary),
        secondaryLabelStyle: const TextStyle(fontFamily: fontFamily, fontSize: 14, fontWeight: FontWeight.w500, color: AeroColors.textPrimary),
        showCheckmark: false,
        shape: const RoundedRectangleBorder(),
        side: BorderSide.none,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AeroColors.accent,
          foregroundColor: AeroColors.accentInk,
          disabledBackgroundColor: AeroColors.surfaceRaised,
          disabledForegroundColor: AeroColors.textTertiary,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          elevation: 0,
          textStyle: const TextStyle(fontFamily: fontFamily, fontSize: 15, fontWeight: FontWeight.w500),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AeroColors.textPrimary,
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          side: const BorderSide(color: Color(0x33FFFFFF)),
          textStyle: const TextStyle(fontFamily: fontFamily, fontSize: 14, fontWeight: FontWeight.w500),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AeroColors.accent,
          minimumSize: const Size(0, 44),
          textStyle: const TextStyle(fontFamily: fontFamily, fontSize: 14, fontWeight: FontWeight.w500),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AeroColors.surfaceCard,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AeroColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AeroColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AeroColors.accent, width: 1.5),
        ),
        labelStyle: const TextStyle(color: AeroColors.textSecondary, fontSize: 14),
        hintStyle: const TextStyle(color: AeroColors.textTertiary, fontSize: 14),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return AeroColors.accentInk;
          }
          return AeroColors.textTertiary;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return AeroColors.accent;
          }
          return AeroColors.surfaceRaised;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return Colors.transparent;
          }
          return const Color(0x33FFFFFF);
        }),
      ),
      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        minVerticalPadding: 8,
        textColor: AeroColors.textPrimary,
        iconColor: AeroColors.textSecondary,
      ),
      dividerTheme: const DividerThemeData(
        color: AeroColors.borderLight,
        thickness: 1,
        space: 1,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: AeroColors.accent,
        foregroundColor: AeroColors.accentInk,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AeroColors.surfaceCard,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AeroColors.surfaceCard,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: AeroColors.textPrimary,
        unselectedLabelColor: AeroColors.textTertiary,
        indicatorColor: AeroColors.accent,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: AeroColors.border,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AeroColors.surfaceCard,
        surfaceTintColor: Colors.transparent,
        indicatorColor: Colors.transparent,
        elevation: 0,
        height: 72,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: fontFamily,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
            color: selected ? AeroColors.textPrimary : AeroColors.textTertiary,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 22,
            color: selected ? AeroColors.accent : AeroColors.textTertiary,
          );
        }),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        textStyle: const TextStyle(color: AeroColors.textPrimary, fontSize: 14),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: AeroColors.surfaceCard,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: AeroColors.border),
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: AeroColors.surfaceRaised,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AeroColors.surfaceRaised,
        contentTextStyle: const TextStyle(color: AeroColors.textPrimary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        behavior: SnackBarBehavior.floating,
      ),
      iconTheme: const IconThemeData(color: AeroColors.textSecondary, size: 22),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: AeroColors.accent),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing, this.icon});

  final String title;
  final Widget? trailing;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16, color: AeroColors.textTertiary),
            const SizedBox(width: 8),
          ],
          Text(
            title,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: AeroColors.textSecondary,
            ),
          ),
          if (trailing != null) ...[const Spacer(), trailing!],
        ],
      ),
    );
  }
}

class AeroCard extends StatelessWidget {
  const AeroCard({super.key, required this.child, this.gradient, this.glowColor});

  final Widget child;
  final Gradient? gradient;
  final Color? glowColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Material(
        color: AeroColors.surfaceCard,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}

class SourceBadge extends StatelessWidget {
  const SourceBadge({super.key, required this.source, required this.label});

  final String source;
  final String label;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color fg;
    switch (source) {
      case 'observed':
        bg = AeroColors.successSoft;
        fg = AeroColors.success;
      case 'estimated':
        bg = AeroColors.warningSoft;
        fg = AeroColors.accent;
      default:
        bg = AeroColors.surfaceRaised;
        fg = AeroColors.textTertiary;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(label, style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w500)),
    );
  }
}

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});

  final String status;

  @override
  Widget build(BuildContext context) {
    final Color fg;
    switch (status) {
      case 'authorized':
      case 'relayed':
      case 'received':
        fg = AeroColors.textSecondary;
      case 'retained':
      case 'frozen':
        fg = AeroColors.warning;
      default:
        fg = AeroColors.textTertiary;
    }
    return Text(
      switch (status) {
        'relayed' => 'Sent to relay',
        'received' => 'Received',
        _ => status.isEmpty ? status : status[0].toUpperCase() + status.substring(1),
      },
      style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w500),
    );
  }
}

class AeroPageRoute<T> extends PageRouteBuilder<T> {
  AeroPageRoute({required WidgetBuilder builder})
      : super(
          pageBuilder: (context, animation, secondaryAnimation) => builder(context),
          transitionDuration: const Duration(milliseconds: 220),
          reverseTransitionDuration: const Duration(milliseconds: 180),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
              return child;
            }
            final curve = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
            return FadeTransition(opacity: curve, child: child);
          },
        );
}

/// Thin line drawing of devices passing a message along a relay path.
class RelayLineFigure extends StatelessWidget {
  const RelayLineFigure({super.key, this.width = 120, this.height = 80});

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Three devices passing a message',
      image: true,
      child: CustomPaint(
        size: Size(width, height),
        painter: _RelayLinePainter(),
      ),
    );
  }
}

class _RelayLinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 120;
    final sy = size.height / 80;
    canvas.scale(sx, sy);
    final line = Paint()
      ..color = AeroColors.textSecondary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final fill = Paint()..color = AeroColors.surfaceCard;
    final link = Paint()
      ..color = AeroColors.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    Path plate(double cx, double top, double w, double h) {
      return Path()
        ..moveTo(cx - w / 2, top + h / 2)
        ..lineTo(cx, top)
        ..lineTo(cx + w / 2, top + h / 2)
        ..lineTo(cx, top + h)
        ..close();
    }

    void device(double cx, double top) {
      final topFace = plate(cx, top, 40, 24);
      canvas.drawPath(topFace, fill);
      canvas.drawPath(topFace, line);
      final side = Path()
        ..moveTo(cx - 20, top + 12)
        ..lineTo(cx - 20, top + 20)
        ..lineTo(cx, top + 32)
        ..lineTo(cx + 20, top + 20)
        ..lineTo(cx + 20, top + 12);
      canvas.drawPath(side, line);
    }

    void dashed(Offset a, Offset b) {
      final distance = (b - a).distance;
      const dash = 3.0;
      const gap = 3.0;
      var covered = 0.0;
      while (covered < distance) {
        final start = Offset.lerp(a, b, covered / distance)!;
        final end = Offset.lerp(a, b, ((covered + dash) / distance).clamp(0, 1))!;
        canvas.drawLine(start, end, link);
        covered += dash + gap;
      }
    }

    dashed(const Offset(40, 46), const Offset(52, 40));
    dashed(const Offset(80, 40), const Offset(90, 46));
    device(28, 40);
    device(66, 22);
    device(100, 40);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
