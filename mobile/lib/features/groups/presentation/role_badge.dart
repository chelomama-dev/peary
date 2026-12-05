import 'package:material_ui/material_ui.dart';

import '../data/group_dtos.dart';

/// A small label with a member's role in a group, light enough to sit next
/// to a name without taking its room.
class RoleBadge extends StatelessWidget {
  const RoleBadge({super.key, required this.role});

  final GroupRole role;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isAdmin = role == GroupRole.admin;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isAdmin
            ? scheme.primaryContainer
            : scheme.surfaceContainerHighest,
        borderRadius: const BorderRadius.all(Radius.circular(6)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          role.labelEs,
          maxLines: 1,
          style: theme.textTheme.labelSmall?.copyWith(
            color: isAdmin
                ? scheme.onPrimaryContainer
                : scheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
