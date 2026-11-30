import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/app/theme.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// How far apart two colours are, by RGB channel (0 to 441).
double _distance(Color a, Color b) =>
    255 *
    math.sqrt(
      math.pow(a.r - b.r, 2) + math.pow(a.g - b.g, 2) + math.pow(a.b - b.b, 2),
    );

void main() {
  for (final (name, theme) in [
    ('light', PearyTheme.light()),
    ('dark', PearyTheme.dark()),
  ]) {
    group('$name theme', () {
      final s = theme.colorScheme;

      test('text roles keep 4.5:1 on their backgrounds', () {
        final pairs = {
          'primary': (s.onPrimary, s.primary),
          'primaryContainer': (s.onPrimaryContainer, s.primaryContainer),
          'secondaryContainer':
              (s.onSecondaryContainer, s.secondaryContainer),
          'tertiary': (s.onTertiary, s.tertiary),
          'tertiaryContainer': (s.onTertiaryContainer, s.tertiaryContainer),
          'error': (s.onError, s.error),
          'surface': (s.onSurface, s.surface),
          'surfaceVariantText': (s.onSurfaceVariant, s.surfaceContainerHighest),
          'primaryOnSurface': (s.primary, s.surface),
          'inverse': (s.onInverseSurface, s.inverseSurface),
        };
        pairs.forEach((role, pair) {
          expect(_contrast(pair.$1, pair.$2), greaterThanOrEqualTo(4.5),
              reason: role);
        });
      });

      test('member colours keep 4.5:1 with their text', () {
        final palette = theme.extension<PearyPalette>()!;
        expect(palette.members.length, palette.onMembers.length);
        for (var i = 0; i < palette.members.length; i++) {
          expect(
            _contrast(palette.onMembers[i], palette.members[i]),
            greaterThanOrEqualTo(4.5),
            reason: 'member $i',
          );
        }
        expect(_contrast(palette.onToday, palette.today),
            greaterThanOrEqualTo(4.5));
      });

      test('shift swatches keep 4.5:1 with their text', () {
        final palette = theme.extension<PearyPalette>()!;
        expect(palette.shiftSwatches.length,
            PearyPalette.shiftSwatchValues.length);
        expect(palette.onShiftSwatches.length,
            PearyPalette.shiftSwatchValues.length);
        for (var i = 0; i < palette.shiftSwatches.length; i++) {
          expect(
            _contrast(palette.onShiftSwatches[i], palette.shiftSwatches[i]),
            greaterThanOrEqualTo(4.5),
            reason: 'swatch ${PearyPalette.shiftSwatchValues[i]}',
          );
        }
      });

      test('shift swatches stay clear of today, error and the brand green', () {
        final palette = theme.extension<PearyPalette>()!;
        final reserved = [
          s.primary,
          s.tertiary,
          s.error,
          palette.today,
          const Color(0xFF3B6B26),
          const Color(0xFF9A4A2B),
          const Color(0xFFBA1A1A),
        ];
        for (final swatch in palette.shiftSwatches) {
          for (final colour in reserved) {
            expect(swatch, isNot(colour));
          }
          expect(
            _distance(swatch, s.tertiaryContainer),
            greaterThan(25),
            reason: '$swatch looks like the russet container',
          );
        }
      });

      test('any shift colour gets readable text', () {
        final palette = theme.extension<PearyPalette>()!;
        for (final hex in ['#F4A261', '#264653', '#ffffff', '#000000',
            '#777777', '#E76F51']) {
          final (fill, onFill) = palette.shiftColorsFor(hex);
          expect(_contrast(onFill, fill), greaterThanOrEqualTo(4.5),
              reason: hex);
        }
      });
    });
  }

  group('shift swatches', () {
    test('stored values are upper-case #RRGGBB and unique', () {
      final values = PearyPalette.shiftSwatchValues;
      expect(values.toSet().length, values.length);
      for (final value in values) {
        expect(value, matches(RegExp(r'^#[0-9A-F]{6}$')));
      }
    });

    test('lookup ignores case and rejects unknown colours', () {
      expect(PearyPalette.shiftSwatchIndexOf('#f4a261'), 0);
      expect(PearyPalette.shiftSwatchIndexOf('#123456'), isNull);
      expect(PearyPalette.parseHexColor('#264653'), const Color(0xFF264653));
      expect(PearyPalette.parseHexColor('264653'), isNull);
    });
  });

  group('member slots', () {
    const a = '6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c';
    const b = '7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d';
    const c = '8d3f4e0a-7b2c-4e3a-9c9d-4f5a6b7c8d9e';

    test('up to eight members never share a colour', () {
      final ids = [for (var i = 0; i < 8; i++) 'user-$i'];
      final slots = PearyPalette.assignMemberSlots(ids);
      expect(slots.values.toSet().length, 8);
    });

    test('a member keeps their colour when someone else joins', () {
      final before = PearyPalette.assignMemberSlots([a, b]);
      final after = PearyPalette.assignMemberSlots([a, b, c]);
      expect(after[a], before[a]);
      expect(after[b], before[b]);
    });

    test('member colours stay apart from the brand roles', () {
      for (final theme in [PearyTheme.light(), PearyTheme.dark()]) {
        final palette = theme.extension<PearyPalette>()!;
        final s = theme.colorScheme;
        for (final m in palette.members) {
          expect(m, isNot(s.primary));
          expect(m, isNot(s.tertiary));
          expect(m, isNot(s.error));
        }
      }
    });
  });
}
