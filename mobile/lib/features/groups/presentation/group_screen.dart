import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_exception.dart';
import '../../../core/formatting/date_formatting.dart';
import '../../../core/widgets/empty_view.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/loading_view.dart';
import '../../auth/presentation/sign_out_action.dart';
import '../../calendar/data/calendar_providers.dart';
import '../../invitations/data/invitation_dtos.dart';
import '../../invitations/data/invitations_repository.dart';
import '../../invitations/presentation/pending_invitation_card.dart';
import '../../me/data/me_dtos.dart';
import '../../me/data/me_repository.dart';
import '../../me/presentation/delete_account_action.dart';
import '../../location/presentation/location_sharing.dart';
import '../data/group_dtos.dart';
import '../data/groups_repository.dart';
import 'group_switcher.dart';
import 'role_badge.dart';
import 'share_shifts_dialog.dart';

enum _MemberAction {
  toggleRole,
  remove,
}

enum _GroupMenuAction {
  signOut,
  deleteAccount,
}

class GroupScreen extends ConsumerStatefulWidget {
  const GroupScreen({super.key});

  @override
  ConsumerState<GroupScreen> createState() => _GroupScreenState();
}

class _GroupScreenState extends ConsumerState<GroupScreen> {
  String? _busyInvitationId;
  String? _busyMemberUserId;
  String? _busyGroupInvitationId;
  bool _leaving = false;
  bool _savingSharing = false;

  Future<void> _setSharesShifts(GroupDetail group, bool value) async {
    if (value) {
      final share = await confirmShareShifts(context, groupName: group.name);
      if (!share || !mounted) return;
      // Only the group the user was asked about.
      if (ref.read(currentGroupIdProvider) != group.groupId) return;
    }
    setState(() => _savingSharing = true);
    try {
      await ref.read(currentGroupProvider.notifier).setSharesShifts(value);
      ref.invalidate(calendarMonthProvider);
      if (!mounted) return;
      _showSnackBar(
        value
            ? 'Ahora «${group.name}» ve tus turnos.'
            : 'Has dejado de compartir tus turnos con «${group.name}».',
      );
    } catch (error) {
      if (!mounted) return;
      _showSnackBar(userErrorMessage(error));
    } finally {
      if (mounted) setState(() => _savingSharing = false);
    }
  }

  Future<void> _refresh() async {
    final previousGroupId = ref.read(currentGroupIdProvider);
    final meError = await ref.read(meProvider.notifier).refresh();
    final nextGroupId = ref.read(currentGroupIdProvider);
    Object? groupError;
    Object? invitationsError;
    if (nextGroupId != null && nextGroupId == previousGroupId) {
      groupError = await ref.read(currentGroupProvider.notifier).refresh();
      final group = ref.read(currentGroupProvider).value;
      if (group != null &&
          group.groupId == ref.read(currentGroupIdProvider) &&
          group.isAdmin) {
        invitationsError =
            await ref.read(groupInvitationsProvider.notifier).refresh();
      }
    }
    if (!mounted) return;
    final error = meError ?? groupError ?? invitationsError;
    if (error != null) {
      _showSnackBar(userErrorMessage(error));
    }
  }

  Future<void> _retry() async {
    final previousGroupId = ref.read(currentGroupIdProvider);
    final meError = await ref.read(meProvider.notifier).refresh();
    final nextGroupId = ref.read(currentGroupIdProvider);
    if (nextGroupId != null && nextGroupId == previousGroupId) {
      await ref.read(currentGroupProvider.notifier).refresh();
    }
    if (!mounted) return;
    if (meError != null && ref.read(meProvider).hasValue) {
      _showSnackBar(userErrorMessage(meError));
    }
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showRenameDialog(GroupDetail group) async {
    final newName = await showDialog<String>(
      context: context,
      builder: (_) => _RenameGroupDialog(initialName: group.name),
    );

    if (newName == null || newName == group.name || !mounted) return;
    try {
      await ref.read(currentGroupProvider.notifier).renameGroup(newName);
      if (!mounted) return;
      _showSnackBar('Grupo renombrado a "$newName".');
    } catch (error) {
      if (!mounted) return;
      _showSnackBar(userErrorMessage(error));
    }
  }

  Future<void> _toggleMemberRole(GroupMember member) async {
    final nextRole = member.role == GroupRole.admin
        ? GroupRole.member
        : GroupRole.admin;
    setState(() => _busyMemberUserId = member.userId);
    try {
      await ref
          .read(currentGroupProvider.notifier)
          .changeMemberRole(member.userId, nextRole);
      if (!mounted) return;
      _showSnackBar(
        '${member.displayName} ahora es ${nextRole.labelEs.toLowerCase()}.',
      );
    } catch (error) {
      if (!mounted) return;
      _showSnackBar(userErrorMessage(error));
    } finally {
      if (mounted) {
        setState(() => _busyMemberUserId = null);
      }
    }
  }

  Future<void> _confirmRemoveMember(
    GroupDetail group,
    GroupMember member,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colorScheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: const Text('Quitar miembro'),
          content: Text(
            '¿Seguro que quieres quitar a ${member.displayName} de "${group.name}"? Sus recados pasarán a ser para todos.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colorScheme.error,
                foregroundColor: colorScheme.onError,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Quitar'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;
    setState(() => _busyMemberUserId = member.userId);
    try {
      await ref.read(currentGroupProvider.notifier).removeMember(member.userId);
      if (!mounted) return;
      _showSnackBar('Has quitado a ${member.displayName} del grupo.');
    } catch (error) {
      if (!mounted) return;
      _showSnackBar(userErrorMessage(error));
    } finally {
      if (mounted) {
        setState(() => _busyMemberUserId = null);
      }
    }
  }

  Future<void> _confirmLeaveGroup(GroupDetail group) async {
    final isLastMember = group.members.length <= 1;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colorScheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: const Text('Salir del grupo'),
          content: Text(
            isLastMember
                ? 'Eres el último miembro de "${group.name}". Si sales, el grupo y todos sus datos se eliminarán de forma permanente.'
                : '¿Seguro que quieres salir de "${group.name}"? Tus recados pasarán a ser para todos.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colorScheme.error,
                foregroundColor: colorScheme.onError,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Salir'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;
    setState(() => _leaving = true);
    try {
      await ref.read(currentGroupProvider.notifier).leaveGroup();
      if (!mounted) return;
      _showSnackBar('Has salido de "${group.name}".');
    } catch (error) {
      if (!mounted) return;
      _showSnackBar(userErrorMessage(error));
    } finally {
      if (mounted) {
        setState(() => _leaving = false);
      }
    }
  }

  Future<void> _showInviteDialog() async {
    final email = await showDialog<String>(
      context: context,
      builder: (_) => const _InviteMemberDialog(),
    );

    if (email == null || !mounted) return;
    try {
      final result =
          await ref.read(groupInvitationsProvider.notifier).invite(email);
      if (!mounted) return;
      final message = result.isRenewed
          ? 'Invitación renovada para ${result.invitation.email}.'
          : 'Invitación enviada a ${result.invitation.email}.';
      _showSnackBar(message);
    } catch (error) {
      if (!mounted) return;
      _showSnackBar(userErrorMessage(error));
    }
  }

  Future<void> _confirmCancelGroupInvitation(GroupInvitation invitation) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colorScheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: const Text('Cancelar invitación'),
          content: Text(
            '¿Seguro que quieres cancelar la invitación para ${invitation.email}?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Mantener'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colorScheme.error,
                foregroundColor: colorScheme.onError,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Cancelar invitación'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;
    setState(() => _busyGroupInvitationId = invitation.invitationId);
    try {
      await ref
          .read(groupInvitationsProvider.notifier)
          .cancel(invitation.invitationId);
      if (!mounted) return;
      _showSnackBar('Invitación para ${invitation.email} cancelada.');
    } catch (error) {
      if (!mounted) return;
      _showSnackBar(userErrorMessage(error));
    } finally {
      if (mounted) {
        setState(() => _busyGroupInvitationId = null);
      }
    }
  }

  Future<void> _acceptInvitation(PendingInvitation invitation) async {
    setState(() => _busyInvitationId = invitation.invitationId);
    try {
      await ref
          .read(meProvider.notifier)
          .acceptInvitation(invitation.invitationId);
      if (!mounted) return;
      _showSnackBar('Te has unido a "${invitation.group.name}".');
    } catch (error) {
      if (!mounted) return;
      _showSnackBar(invitationActionErrorMessage(error));
    } finally {
      if (mounted) {
        setState(() => _busyInvitationId = null);
      }
    }
  }

  Future<void> _declineInvitation(PendingInvitation invitation) async {
    setState(() => _busyInvitationId = invitation.invitationId);
    try {
      await ref
          .read(meProvider.notifier)
          .declineInvitation(invitation.invitationId);
      if (!mounted) return;
      _showSnackBar('Invitación a "${invitation.group.name}" rechazada.');
    } catch (error) {
      if (!mounted) return;
      _showSnackBar(invitationActionErrorMessage(error));
    } finally {
      if (mounted) {
        setState(() => _busyInvitationId = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final groupAsync = ref.watch(currentGroupProvider);
    final currentGroupId = ref.watch(currentGroupIdProvider);
    final me = ref.watch(meProvider).value;
    final invitations = me?.invitations ?? const <PendingInvitation>[];
    final theme = Theme.of(context);
    final canKeepPreviousGroup =
        groupAsync.value != null && groupAsync.value!.groupId == currentGroupId;

    return Scaffold(
      appBar: AppBar(
        title: const GroupSwitcherTitle(),
        actions: [
          IconButton(
            tooltip: 'Invitaciones pendientes',
            icon: Badge.count(
              count: invitations.length,
              isLabelVisible: invitations.isNotEmpty,
              child: const Icon(Icons.mail_outlined),
            ),
            onPressed: () => context.push('/invitations'),
          ),
          IconButton(
            tooltip: 'Crear nuevo grupo',
            icon: const Icon(Icons.group_add_outlined),
            onPressed: () => showCreateGroupDialog(context, ref),
          ),
          PopupMenuButton<_GroupMenuAction>(
            tooltip: 'Más opciones',
            onSelected: (action) {
              switch (action) {
                case _GroupMenuAction.signOut:
                  confirmAndSignOut(context, ref);
                case _GroupMenuAction.deleteAccount:
                  confirmAndDeleteAccount(context);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: _GroupMenuAction.signOut,
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.logout),
                  title: Text('Cerrar sesión'),
                ),
              ),
              PopupMenuItem(
                value: _GroupMenuAction.deleteAccount,
                child: DeleteAccountMenuLabel(),
              ),
            ],
          ),
        ],
      ),
      body: groupAsync.when(
        skipError: canKeepPreviousGroup,
        loading: () => const LoadingView(message: 'Cargando grupo…'),
        error: (error, _) => ErrorView(
          error: error,
          onRetry: _retry,
        ),
        data: (group) {
          if (group == null) {
            return RefreshIndicator(
              onRefresh: _refresh,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      child: const EmptyView(
                        icon: Icons.group_outlined,
                        title: 'Aún no hay ningún grupo abierto',
                        message:
                            'Crea un grupo o acepta una invitación para empezar.',
                      ),
                    ),
                  );
                },
              ),
            );
          }

          final memberSlots = PearyPalette.assignMemberSlots(
            [for (final member in group.members) member.userId],
          );

          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                _GroupHeaderCard(
                  group: group,
                  onRename:
                      group.isAdmin ? () => _showRenameDialog(group) : null,
                ),
                const SizedBox(height: 20),
                Text(
                  'Miembros (${group.members.length})',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (group.members.isEmpty)
                  const EmptyView(
                    icon: Icons.person_outline,
                    title: 'Aquí no hay nadie todavía',
                  )
                else
                  Card(
                    child: Column(
                      children: [
                        for (var i = 0; i < group.members.length; i++) ...[
                          // Same slots as every other screen of this group.
                          if (i > 0) const Divider(height: 1),
                          _MemberTile(
                            member: group.members[i],
                            colorSlot: memberSlots[group.members[i].userId] ?? 0,
                            isCurrentUser:
                                me?.userId == group.members[i].userId,
                            canManage: group.isAdmin,
                            busy: _busyMemberUserId == group.members[i].userId,
                            onAction: (action) {
                              final member = group.members[i];
                              switch (action) {
                                case _MemberAction.toggleRole:
                                  _toggleMemberRole(member);
                                case _MemberAction.remove:
                                  _confirmRemoveMember(group, member);
                              }
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                if (group.isAdmin) ...[
                  const SizedBox(height: 24),
                  _GroupOpenInvitationsSection(
                    busyInvitationId: _busyGroupInvitationId,
                    onInvite: _showInviteDialog,
                    onCancel: _confirmCancelGroupInvitation,
                  ),
                ],
                if (invitations.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  Text(
                    'Invitaciones pendientes',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  for (final invitation in invitations)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: PendingInvitationCard(
                        invitation: invitation,
                        busy: _busyInvitationId == invitation.invitationId,
                        onAccept: () => _acceptInvitation(invitation),
                        onDecline: () => _declineInvitation(invitation),
                      ),
                    ),
                ],
                const SizedBox(height: 24),
                _ShiftSharingCard(
                  group: group,
                  meUserId: me?.userId,
                  busy: _savingSharing,
                  onChanged: (value) => _setSharesShifts(group, value),
                ),
                const SizedBox(height: 24),
                LocationSharingCard(group: group, meUserId: me?.userId),
                const SizedBox(height: 24),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: theme.colorScheme.error,
                    side: BorderSide(color: theme.colorScheme.error),
                  ),
                  onPressed: _leaving ? null : () => _confirmLeaveGroup(group),
                  icon: _leaving
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.logout),
                  label: const Text('Salir del grupo'),
                ),
                const SizedBox(height: 16),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// My choice to share my work shifts with this group, and who already does.
class _ShiftSharingCard extends StatelessWidget {
  const _ShiftSharingCard({
    required this.group,
    required this.meUserId,
    required this.busy,
    required this.onChanged,
  });

  final GroupDetail group;
  final String? meUserId;
  final bool busy;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    GroupMember? me;
    for (final member in group.members) {
      if (member.userId == meUserId) me = member;
    }
    final sharing = [
      for (final member in group.members)
        if (member.sharesShifts)
          member.userId == meUserId ? 'tú' : member.displayName,
    ];
    final who = sharing.isEmpty
        ? 'Nadie comparte sus turnos todavía.'
        : 'Comparten sus turnos: ${sharing.join(', ')}.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Turnos', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              SwitchListTile(
                key: const ValueKey('share-shifts-switch'),
                secondary: busy
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: Padding(
                          padding: EdgeInsets.all(2),
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : const Icon(Icons.work_outline),
                title: const Text('Compartir mis turnos con este grupo'),
                subtitle: const Text(
                  'Si lo activas, verán en el calendario qué días trabajas.',
                ),
                value: me?.sharesShifts ?? false,
                onChanged: (me == null || busy) ? null : onChanged,
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.people_outline),
                title: Text(who),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _GroupHeaderCard extends StatelessWidget {
  const _GroupHeaderCard({
    required this.group,
    this.onRename,
  });

  final GroupDetail group;
  final VoidCallback? onRename;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    group.name,
                    style: theme.textTheme.headlineSmall,
                  ),
                ),
                if (onRename != null)
                  IconButton(
                    tooltip: 'Renombrar grupo',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: onRename,
                  ),
              ],
            ),
            const SizedBox(height: 6),
            RoleBadge(role: group.myRole),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(
                  Icons.schedule_outlined,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Zona horaria: ${group.timeZone}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(
                  Icons.event_outlined,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Creado el ${formatUtcDateLocal(group.createdAt)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MemberTile extends StatelessWidget {
  const _MemberTile({
    required this.member,
    required this.colorSlot,
    required this.isCurrentUser,
    required this.canManage,
    required this.busy,
    required this.onAction,
  });

  final GroupMember member;
  final int colorSlot;
  final bool isCurrentUser;
  final bool canManage;
  final bool busy;
  final ValueChanged<_MemberAction> onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final initial = member.displayName.characters.first.toUpperCase();
    final title =
        isCurrentUser ? '${member.displayName} (tú)' : member.displayName;
    final trimmedEmail = member.email?.trim();
    final hasSeparateEmail =
        member.name != null &&
        member.name!.trim().isNotEmpty &&
        trimmedEmail != null &&
        trimmedEmail.isNotEmpty;
    // Non-breaking spaces keep the date ("30 oct 2026") in one piece.
    final joinedDate = formatUtcDateLocal(member.joinedAt);
    final joinedText = 'Desde el ${joinedDate.replaceAll(' ', '\u00A0')}';
    final palette = PearyPalette.of(context);
    final subtitleStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return ListTile(
      leading: CircleAvatar(
        backgroundColor: palette.memberColorAt(colorSlot),
        foregroundColor: palette.onMemberColorAt(colorSlot),
        child: Text(initial),
      ),
      title: Wrap(
        spacing: 8,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(title, style: theme.textTheme.titleMedium),
          RoleBadge(role: member.role),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasSeparateEmail)
            Text(
              trimmedEmail,
              style: subtitleStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          Text(joinedText, style: subtitleStyle),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (canManage) ...[
            if (busy)
              const SizedBox(
                width: 24,
                height: 24,
                child: Padding(
                  padding: EdgeInsets.all(2),
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              PopupMenuButton<_MemberAction>(
                tooltip: 'Opciones del miembro',
                onSelected: onAction,
                itemBuilder: (menuContext) => [
                  PopupMenuItem(
                    value: _MemberAction.toggleRole,
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        member.role == GroupRole.admin
                            ? Icons.person_outline
                            : Icons.admin_panel_settings_outlined,
                      ),
                      title: Text(
                        member.role == GroupRole.admin
                            ? 'Cambiar a miembro'
                            : 'Hacer administrador',
                      ),
                    ),
                  ),
                  if (!isCurrentUser)
                    PopupMenuItem(
                      value: _MemberAction.remove,
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.person_remove_outlined,
                          color: Theme.of(menuContext).colorScheme.error,
                        ),
                        title: Text(
                          'Quitar del grupo',
                          style: TextStyle(
                            color: Theme.of(menuContext).colorScheme.error,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}

class _GroupOpenInvitationsSection extends ConsumerWidget {
  const _GroupOpenInvitationsSection({
    required this.busyInvitationId,
    required this.onInvite,
    required this.onCancel,
  });

  final String? busyInvitationId;
  final VoidCallback onInvite;
  final ValueChanged<GroupInvitation> onCancel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final invitationsAsync = ref.watch(groupInvitationsProvider);
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Invitaciones del grupo',
                style: theme.textTheme.titleMedium,
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: onInvite,
              icon: const Icon(Icons.person_add_outlined),
              label: const Text('Invitar'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        invitationsAsync.when(
          loading: () => const Card(
            child: LoadingView(message: 'Cargando invitaciones…'),
          ),
          error: (error, _) => Card(
            child: ErrorView(
              title: 'No se pudieron cargar las invitaciones',
              error: error,
              onRetry: () async {
                final previousGroupId = ref.read(currentGroupIdProvider);
                await ref.read(meProvider.notifier).refresh();
                if (ref.read(currentGroupIdProvider) == previousGroupId) {
                  await ref.read(groupInvitationsProvider.notifier).refresh();
                }
              },
            ),
          ),
          data: (items) {
            if (items.isEmpty) {
              return const Card(
                child: EmptyView(
                  icon: Icons.mark_email_read_outlined,
                  title: 'No hay invitaciones pendientes',
                  message:
                      'Pulsa "Invitar" para añadir a alguien por correo electrónico.',
                ),
              );
            }

            return Card(
              child: Column(
                children: [
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    _GroupInvitationTile(
                      invitation: items[i],
                      busy: busyInvitationId == items[i].invitationId,
                      onCancel: () => onCancel(items[i]),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

class _GroupInvitationTile extends StatelessWidget {
  const _GroupInvitationTile({
    required this.invitation,
    required this.busy,
    required this.onCancel,
  });

  final GroupInvitation invitation;
  final bool busy;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.mail_outline),
      title: Text(invitation.email),
      subtitle: Text(
        'Invitado por ${invitation.inviterDisplayName}\nCaduca el ${formatUtcDateLocal(invitation.expiresAt)}',
      ),
      isThreeLine: true,
      trailing: busy
          ? const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : IconButton(
              tooltip: 'Cancelar invitación',
              icon: const Icon(Icons.close),
              onPressed: onCancel,
            ),
    );
  }
}

class _RenameGroupDialog extends StatefulWidget {
  const _RenameGroupDialog({required this.initialName});

  final String initialName;

  @override
  State<_RenameGroupDialog> createState() => _RenameGroupDialogState();
}

class _RenameGroupDialogState extends State<_RenameGroupDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialName);
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState?.validate() ?? false) {
      Navigator.of(context).pop(_controller.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Renombrar grupo'),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _controller,
          autofocus: true,
          maxLength: 60,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Nombre del grupo',
            hintText: 'Ej. Casa',
          ),
          validator: (value) {
            final trimmed = value?.trim() ?? '';
            if (trimmed.isEmpty) {
              return 'Escribe un nombre para el grupo.';
            }
            if (trimmed.length > 60) {
              return 'Máximo 60 caracteres.';
            }
            return null;
          },
          onFieldSubmitted: (_) => _submit(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}

class _InviteMemberDialog extends StatefulWidget {
  const _InviteMemberDialog();

  @override
  State<_InviteMemberDialog> createState() => _InviteMemberDialogState();
}

class _InviteMemberDialogState extends State<_InviteMemberDialog> {
  final _controller = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState?.validate() ?? false) {
      Navigator.of(context).pop(_controller.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Invitar al grupo'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Introduce el correo con el que se registrará en Peary. No se enviará ningún correo automáticamente.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _controller,
              autofocus: true,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Correo electrónico',
                hintText: 'Ej. lucia@example.com',
              ),
              validator: validateInvitationEmail,
              onFieldSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Invitar'),
        ),
      ],
    );
  }
}
