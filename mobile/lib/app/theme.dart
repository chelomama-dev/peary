import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

/// Peary's Material 3 theme: the category standard, done well.
///
/// Pear greens on green-tinted neutrals, one warm russet tertiary reserved for
/// "today" and reminders, tonal surfaces instead of outlines, and tabular
/// figures so times and dates line up. The schemes are tuned by hand (not
/// generated from a seed) so the brand greens and the contrast ratios hold in
/// both themes. See DESIGN.md.
class PearyTheme {
  const PearyTheme._();

  static ThemeData light() => _buildTheme(_lightScheme, PearyPalette.light);

  static ThemeData dark() => _buildTheme(_darkScheme, PearyPalette.dark);

  static const ColorScheme _lightScheme = ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF3B6B26),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFCDEBB0),
    onPrimaryContainer: Color(0xFF0F2004),
    secondary: Color(0xFF5D6300),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFE6EC9A),
    onSecondaryContainer: Color(0xFF1C1F00),
    tertiary: Color(0xFF9A4A2B),
    onTertiary: Color(0xFFFFFFFF),
    tertiaryContainer: Color(0xFFFFDBCC),
    onTertiaryContainer: Color(0xFF3A0D00),
    error: Color(0xFFBA1A1A),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFFFDAD6),
    onErrorContainer: Color(0xFF410002),
    surface: Color(0xFFF8FAF0),
    onSurface: Color(0xFF1A1C16),
    onSurfaceVariant: Color(0xFF44483D),
    surfaceDim: Color(0xFFD9DBD0),
    surfaceBright: Color(0xFFF8FAF0),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFF2F5EA),
    surfaceContainer: Color(0xFFECEFE4),
    surfaceContainerHigh: Color(0xFFE7E9DE),
    surfaceContainerHighest: Color(0xFFE1E4D9),
    outline: Color(0xFF75796C),
    outlineVariant: Color(0xFFC5C8BA),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFF2F312A),
    onInverseSurface: Color(0xFFF1F2E7),
    inversePrimary: Color(0xFFA2D68A),
    surfaceTint: Color(0xFF3B6B26),
  );

  static const ColorScheme _darkScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFFA2D68A),
    onPrimary: Color(0xFF133800),
    primaryContainer: Color(0xFF245113),
    onPrimaryContainer: Color(0xFFBEF2A4),
    secondary: Color(0xFFC9CF80),
    onSecondary: Color(0xFF2F3300),
    secondaryContainer: Color(0xFF3F4D16),
    onSecondaryContainer: Color(0xFFE6EC9A),
    tertiary: Color(0xFFFFB77A),
    onTertiary: Color(0xFF4E2600),
    tertiaryContainer: Color(0xFF70370B),
    onTertiaryContainer: Color(0xFFFFDCC4),
    error: Color(0xFFFFB4AB),
    onError: Color(0xFF690005),
    errorContainer: Color(0xFF93000A),
    onErrorContainer: Color(0xFFFFDAD6),
    surface: Color(0xFF11140E),
    onSurface: Color(0xFFE1E4D9),
    onSurfaceVariant: Color(0xFFC5C8BA),
    surfaceDim: Color(0xFF11140E),
    surfaceBright: Color(0xFF373A33),
    surfaceContainerLowest: Color(0xFF0C0F09),
    surfaceContainerLow: Color(0xFF1A1C16),
    surfaceContainer: Color(0xFF1E201A),
    surfaceContainerHigh: Color(0xFF282B24),
    surfaceContainerHighest: Color(0xFF33362E),
    outline: Color(0xFF8F9285),
    outlineVariant: Color(0xFF44483D),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFFE1E4D9),
    onInverseSurface: Color(0xFF2F312A),
    inversePrimary: Color(0xFF3B6B26),
    surfaceTint: Color(0xFFA2D68A),
  );

  static const _tabular = [FontFeature.tabularFigures()];

  static TextTheme _textTheme(ColorScheme scheme) {
    // Geometry (englishLike) first, then colour and family (black/white):
    // merging the other way round drops the font family.
    final typography = Typography.material2021();
    final base = typography.englishLike.merge(
      scheme.brightness == Brightness.light
          ? typography.black
          : typography.white,
    );

    TextStyle? tune(TextStyle? style, {FontWeight? weight}) => style?.copyWith(
      fontWeight: weight ?? style.fontWeight,
      fontFeatures: _tabular,
    );

    return base
        .copyWith(
          displayLarge: tune(base.displayLarge),
          displayMedium: tune(base.displayMedium),
          displaySmall: tune(base.displaySmall),
          headlineLarge: tune(base.headlineLarge, weight: FontWeight.w600),
          headlineMedium: tune(base.headlineMedium, weight: FontWeight.w600),
          headlineSmall: tune(base.headlineSmall, weight: FontWeight.w600),
          titleLarge: tune(base.titleLarge, weight: FontWeight.w600),
          titleMedium: tune(base.titleMedium, weight: FontWeight.w600),
          titleSmall: tune(base.titleSmall, weight: FontWeight.w600),
          bodyLarge: tune(base.bodyLarge),
          bodyMedium: tune(base.bodyMedium),
          bodySmall: tune(base.bodySmall),
          labelLarge: tune(base.labelLarge, weight: FontWeight.w600),
          labelMedium: tune(base.labelMedium, weight: FontWeight.w600),
          labelSmall: tune(base.labelSmall, weight: FontWeight.w500),
        )
        .apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface);
  }

  static ThemeData _buildTheme(ColorScheme scheme, PearyPalette palette) {
    final text = _textTheme(scheme);
    const cardRadius = BorderRadius.all(Radius.circular(16));
    const fieldRadius = BorderRadius.all(Radius.circular(12));
    const buttonSize = Size(64, 48);

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      textTheme: text,
      scaffoldBackgroundColor: scheme.surface,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      extensions: [palette],
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: scheme.surfaceTint,
        scrolledUnderElevation: 3,
        titleTextStyle: text.titleLarge,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        backgroundColor: scheme.surfaceContainer,
        indicatorColor: scheme.secondaryContainer,
        surfaceTintColor: Colors.transparent,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => text.labelMedium?.copyWith(
            color: states.contains(WidgetState.selected)
                ? scheme.onSurface
                : scheme.onSurfaceVariant,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? scheme.onSecondaryContainer
                : scheme.onSurfaceVariant,
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scheme.surfaceContainer,
        indicatorColor: scheme.secondaryContainer,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primaryContainer,
        foregroundColor: scheme.onPrimaryContainer,
        elevation: 2,
        highlightElevation: 4,
        extendedTextStyle: text.labelLarge,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        margin: const EdgeInsets.symmetric(vertical: 6),
        shape: const RoundedRectangleBorder(borderRadius: cardRadius),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        minVerticalPadding: 10,
        iconColor: scheme.onSurfaceVariant,
        titleTextStyle: text.bodyLarge,
        subtitleTextStyle: text.bodyMedium?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
        shape: const RoundedRectangleBorder(borderRadius: fieldRadius),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLowest,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: const OutlineInputBorder(borderRadius: fieldRadius),
        enabledBorder: OutlineInputBorder(
          borderRadius: fieldRadius,
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: fieldRadius,
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: fieldRadius,
          borderSide: BorderSide(color: scheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: fieldRadius,
          borderSide: BorderSide(color: scheme.error, width: 2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: buttonSize,
          textStyle: text.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: buttonSize,
          textStyle: text.labelLarge,
          side: BorderSide(color: scheme.outline),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          textStyle: text.labelLarge,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: scheme.secondaryContainer,
          selectedForegroundColor: scheme.onSecondaryContainer,
          textStyle: text.labelLarge,
        ),
      ),
      chipTheme: ChipThemeData(
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(8)),
        ),
        side: BorderSide(color: scheme.outlineVariant),
        selectedColor: scheme.secondaryContainer,
        labelStyle: text.labelLarge,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: text.bodyMedium?.copyWith(
          color: scheme.onInverseSurface,
        ),
        actionTextColor: scheme.inversePrimary,
        shape: const RoundedRectangleBorder(borderRadius: fieldRadius),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        showDragHandle: true,
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: scheme.surfaceContainerLow,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: text.headlineSmall,
        contentTextStyle: text.bodyMedium?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.secondaryContainer,
        circularTrackColor: Colors.transparent,
      ),
      badgeTheme: BadgeThemeData(
        backgroundColor: scheme.error,
        textColor: scheme.onError,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: scheme.inverseSurface,
          borderRadius: const BorderRadius.all(Radius.circular(8)),
        ),
        textStyle: text.bodySmall?.copyWith(color: scheme.onInverseSurface),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: scheme.primary,
        selectionColor: scheme.primary.withValues(alpha: 0.3),
        selectionHandleColor: scheme.primary,
      ),
    );
  }
}

/// Colours outside the Material roles: one per group member, the "today"
/// mark and the shift-type swatches. Each comes as a pair (fill, text on it)
/// tuned per theme so the text keeps 4.5:1 or better.
@immutable
class PearyPalette extends ThemeExtension<PearyPalette> {
  const PearyPalette({
    required this.members,
    required this.onMembers,
    required this.today,
    required this.onToday,
    required this.shiftSwatches,
    required this.onShiftSwatches,
  });

  /// The colours a user can pick for a shift type, as stored in the API
  /// (`#RRGGBB`, upper case). They stay clear of the brand green, russet
  /// (today) and error. The fill shown on screen is [shiftSwatches] at the
  /// same index, tuned per theme.
  static const List<String> shiftSwatchValues = [
    '#F4A261', // arena
    '#F2CC4E', // sol
    '#8FD9B6', // menta
    '#9CCBF0', // cielo
    '#264653', // noche
    '#C9B6F2', // lavanda
    '#F4AFC8', // rosa
    '#5EC4C0', // turquesa
    '#CBCDD3', // gris
  ];

  /// Member colours, kept apart from the brand roles (primary, tertiary,
  /// error). Pick a member's slot with [assignMemberSlots].
  final List<Color> members;
  final List<Color> onMembers;

  /// The "today" mark in calendars and date headers.
  final Color today;
  final Color onToday;

  /// Shift-type fills for this theme, by index of [shiftSwatchValues].
  final List<Color> shiftSwatches;
  final List<Color> onShiftSwatches;

  static const light = PearyPalette(
    members: [
      Color(0xFF1F6A8A), // lake
      Color(0xFF9C2F8F), // orchid
      Color(0xFF5B4CB0), // violet
      Color(0xFF00696A), // teal
      Color(0xFFB0265A), // raspberry
      Color(0xFF4C5C92), // slate blue
      Color(0xFF7B4F9E), // plum
      Color(0xFF5B5F66), // graphite
    ],
    onMembers: [
      Color(0xFFFFFFFF),
      Color(0xFFFFFFFF),
      Color(0xFFFFFFFF),
      Color(0xFFFFFFFF),
      Color(0xFFFFFFFF),
      Color(0xFFFFFFFF),
      Color(0xFFFFFFFF),
      Color(0xFFFFFFFF),
    ],
    today: Color(0xFF9A4A2B),
    onToday: Color(0xFFFFFFFF),
    shiftSwatches: [
      Color(0xFFF4A261),
      Color(0xFFF2CC4E),
      Color(0xFF8FD9B6),
      Color(0xFF9CCBF0),
      Color(0xFF264653),
      Color(0xFFC9B6F2),
      Color(0xFFF4AFC8),
      Color(0xFF5EC4C0),
      Color(0xFFCBCDD3),
    ],
    onShiftSwatches: [
      Color(0xFF3A1D00),
      Color(0xFF3A2F00),
      Color(0xFF00382A),
      Color(0xFF0B3150),
      Color(0xFFFFFFFF),
      Color(0xFF2E1A5C),
      Color(0xFF4F0F2B),
      Color(0xFF00302E),
      Color(0xFF22262C),
    ],
  );

  static const dark = PearyPalette(
    members: [
      Color(0xFF85CFF2),
      Color(0xFFFFA8EE),
      Color(0xFFC8BFFF),
      Color(0xFF6FD7D7),
      Color(0xFFFF7FAE),
      Color(0xFFB7C4FF),
      Color(0xFFDDB8FF),
      Color(0xFFC4C7CF),
    ],
    onMembers: [
      Color(0xFF003549),
      Color(0xFF5B0057),
      Color(0xFF2C1E72),
      Color(0xFF003737),
      Color(0xFF4A0021),
      Color(0xFF1D2D61),
      Color(0xFF47216A),
      Color(0xFF2D3138),
    ],
    today: Color(0xFFFFB77A),
    onToday: Color(0xFF4E2600),
    shiftSwatches: [
      Color(0xFF6B5547),
      Color(0xFF5C4A00),
      Color(0xFF00513C),
      Color(0xFF1E4A6E),
      Color(0xFF2F5B6B),
      Color(0xFF4A3A7A),
      Color(0xFF6E2846),
      Color(0xFF005452),
      Color(0xFF464A52),
    ],
    onShiftSwatches: [
      Color(0xFFFFDCBF),
      Color(0xFFFFE38A),
      Color(0xFFA8F2CE),
      Color(0xFFCFE5FF),
      Color(0xFFD6F1FF),
      Color(0xFFE8DDFF),
      Color(0xFFFFD9E5),
      Color(0xFFA6F0EC),
      Color(0xFFE1E3EA),
    ],
  );

  /// Colour slots for the members of one group, keyed by user ID.
  ///
  /// Each member starts at the slot their user ID hashes to; when it is taken
  /// by someone who joined earlier, they take the next free one. Pass the user
  /// IDs in `joinedAt` order (the order of the group object). A member keeps
  /// their colour while the group changes, except in the rare case that the
  /// person they collided with leaves. Use the same map on every screen.
  static Map<String, int> assignMemberSlots(
    List<String> userIdsInJoinOrder, {
    int slots = 8,
  }) {
    final taken = <int>{};
    final result = <String, int>{};
    for (final id in userIdsInJoinOrder) {
      var slot = _hash(id) % slots;
      for (var i = 0; i < slots && taken.contains(slot); i++) {
        slot = (slot + 1) % slots;
      }
      taken.add(slot);
      result[id] = slot;
    }
    return result;
  }

  static int _hash(String value) {
    var hash = 0;
    for (final unit in value.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return hash;
  }

  Color memberColorAt(int slot) => members[slot % members.length];

  Color onMemberColorAt(int slot) => onMembers[slot % onMembers.length];

  /// Index of [hex] in [shiftSwatchValues] (ignoring case), or `null`.
  static int? shiftSwatchIndexOf(String hex) {
    final upper = hex.trim().toUpperCase();
    final index = shiftSwatchValues.indexOf(upper);
    return index == -1 ? null : index;
  }

  /// The fill and text colours for a shift type's `color` in this theme.
  ///
  /// A swatch from [shiftSwatchValues] uses its tuned pair. Any other colour
  /// (made by another client) is shown as is, with black or white text,
  /// whichever reads better: one of them always reaches 4.5:1.
  (Color fill, Color onFill) shiftColorsFor(String hex) {
    final index = shiftSwatchIndexOf(hex);
    if (index != null) {
      return (shiftSwatches[index], onShiftSwatches[index]);
    }
    final fill = parseHexColor(hex) ?? shiftSwatches.last;
    const dark = Color(0xFF000000);
    const light = Color(0xFFFFFFFF);
    final onFill =
        contrastRatio(dark, fill) >= contrastRatio(light, fill) ? dark : light;
    return (fill, onFill);
  }

  /// Parses `#RRGGBB` into an opaque [Color], or `null` if malformed.
  static Color? parseHexColor(String hex) {
    final match = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch(hex.trim());
    if (match == null) return null;
    return Color(0xFF000000 | int.parse(match.group(1)!, radix: 16));
  }

  /// WCAG contrast ratio between two colours.
  static double contrastRatio(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    final hi = la > lb ? la : lb;
    final lo = la > lb ? lb : la;
    return (hi + 0.05) / (lo + 0.05);
  }

  static PearyPalette of(BuildContext context) =>
      Theme.of(context).extension<PearyPalette>() ?? light;

  @override
  PearyPalette copyWith({
    List<Color>? members,
    List<Color>? onMembers,
    Color? today,
    Color? onToday,
    List<Color>? shiftSwatches,
    List<Color>? onShiftSwatches,
  }) => PearyPalette(
    members: members ?? this.members,
    onMembers: onMembers ?? this.onMembers,
    today: today ?? this.today,
    onToday: onToday ?? this.onToday,
    shiftSwatches: shiftSwatches ?? this.shiftSwatches,
    onShiftSwatches: onShiftSwatches ?? this.onShiftSwatches,
  );

  @override
  PearyPalette lerp(PearyPalette? other, double t) {
    if (other == null) return this;
    return PearyPalette(
      members: [
        for (var i = 0; i < members.length; i++)
          Color.lerp(members[i], other.members[i], t)!,
      ],
      onMembers: [
        for (var i = 0; i < onMembers.length; i++)
          Color.lerp(onMembers[i], other.onMembers[i], t)!,
      ],
      today: Color.lerp(today, other.today, t)!,
      onToday: Color.lerp(onToday, other.onToday, t)!,
      shiftSwatches: [
        for (var i = 0; i < shiftSwatches.length; i++)
          Color.lerp(shiftSwatches[i], other.shiftSwatches[i], t)!,
      ],
      onShiftSwatches: [
        for (var i = 0; i < onShiftSwatches.length; i++)
          Color.lerp(onShiftSwatches[i], other.onShiftSwatches[i], t)!,
      ],
    );
  }
}
