import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/page_scaffold.dart';
import '../../../app/theme.dart';
import '../../../core/ui/fk_card.dart';
import '../../../core/ui/formatters.dart';
import '../../../core/ui/state_views.dart';
import '../../../core/ui/status_badge.dart';
import '../../farms/presentation/farm_providers.dart';
import '../../organization/presentation/organization_providers.dart';
import '../../tasks/presentation/task_report_drafts_providers.dart';
import '../data/notifications_repository.dart';
import '../domain/app_notification.dart';
import '../domain/notification_read_filter.dart';
import 'notifications_providers.dart';

/// Notifications autorisées reçues du provider, avec un filtre local Toutes / Non lues / Lues.
/// Le filtre n'existe qu'en mémoire dans l'écran (aucun stockage) : « Toutes » à chaque démarrage.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  NotificationReadFilter _filter = NotificationReadFilter.all;

  bool _canOpenTaskAlert(AppNotification notification) {
    if (!notification.isTaskIssueAlert) return false;
    final orgAsync = ref.read(currentOrganizationProvider);
    final orgId = orgAsync.isLoading || orgAsync.hasError ? null : orgAsync.value?.organization.id;
    if (orgId == null || orgId != notification.organizationId) return false;
    final directoryAsync = ref.read(myFarmsProvider);
    final directory = directoryAsync.isLoading || directoryAsync.hasError ? null : directoryAsync.value;
    if (directory == null) return false;
    return directory.farms.any((f) => f.farm.id == notification.farmId && f.isManager);
  }

  Future<void> _openTaskAlert(AppNotification notification) async {
    if (!_canOpenTaskAlert(notification)) return;
    final initialUserId = ref.read(taskCurrentUserIdProvider);
    final initialOrgId = ref.read(currentOrganizationProvider).value?.organization.id;
    if (initialUserId == null || initialOrgId == null || initialOrgId != notification.organizationId) return;
    final farmId = notification.farmId!;
    final taskId = notification.taskId!;
    if (!notification.read) {
      try {
        await ref
            .read(notificationsRepositoryProvider)
            .markAsRead(organizationId: notification.organizationId, notificationId: notification.id);
        ref.invalidate(notificationsProvider);
      } catch (_) {
        // Ne bloque pas l'ouverture de la tâche si le marquage lu échoue.
      }
    }
    if (!mounted) return;
    final latestUserId = ref.read(taskCurrentUserIdProvider);
    final latestOrgAsync = ref.read(currentOrganizationProvider);
    final latestOrgId = latestOrgAsync.isLoading || latestOrgAsync.hasError
        ? null
        : latestOrgAsync.value?.organization.id;
    if (latestUserId != initialUserId || latestOrgId != initialOrgId || !_canOpenTaskAlert(notification)) {
      return;
    }
    ref.read(farmSelectionProvider.notifier).select(farmId);
    ref.read(pendingTaskIssueNavigationProvider.notifier).set((
      organizationId: notification.organizationId,
      farmId: farmId,
      taskId: taskId,
    ));
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go('/tasks');
    }
  }

  @override
  Widget build(BuildContext context) {
    final managedFarmIds =
        ref.watch(myFarmsProvider).value?.farms.where((f) => f.isManager).map((f) => f.farm.id).toSet() ??
        const <String>{};

    return PageScaffold(
      title: 'Notifications',
      subtitle: 'Tâches attribuées, échéances et rappels saisis',
      body: AsyncValueView(
        value: ref.watch(notificationsProvider),
        onRetry: () => retryFromOrganization(ref, notificationsProvider),
        isEmpty: (list) => list.isEmpty,
        empty: const EmptyView(title: 'Aucune notification', icon: Icons.notifications_none),
        data: (notifications) {
          final visible = _filter.apply(notifications);
          return PageListView(
            children: [
              SegmentedButton<NotificationReadFilter>(
                key: const Key('notifications-read-filter'),
                showSelectedIcon: false,
                segments: [
                  for (final filter in NotificationReadFilter.values)
                    ButtonSegment(
                      value: filter,
                      label: Text(filter.label, key: Key('notifications-filter-${filter.name}')),
                    ),
                ],
                selected: {_filter},
                onSelectionChanged: (selection) => setState(() => _filter = selection.first),
              ),
              const SizedBox(height: FkSpacing.md),
              if (visible.isEmpty)
                _NoResultView(filter: _filter, onReset: () => setState(() => _filter = NotificationReadFilter.all))
              else
                FkCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (final (index, notification) in visible.indexed) ...[
                        if (index > 0) const Divider(),
                        ListTile(
                          key: Key('notification-item-${notification.id}'),
                          onTap: notification.isTaskIssueAlert && managedFarmIds.contains(notification.farmId)
                              ? () => _openTaskAlert(notification)
                              : null,
                          leading: FkIconBadge(
                            icon: notification.isTaskIssueAlert
                                ? Icons.report_problem_outlined
                                : (notification.read ? Icons.notifications_none : Icons.notifications_active),
                            color: notification.read
                                ? FkColors.neutral
                                : (notification.isTaskIssueAlert ? FkColors.danger : FkColors.forest),
                          ),
                          title: Text(
                            notification.title,
                            style: notification.read ? null : const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            notification.isTaskIssueAlert && managedFarmIds.contains(notification.farmId)
                                ? '${formatTimestampUtc(notification.createdAt)} · Ouvrir la tâche'
                                : formatTimestampUtc(notification.createdAt),
                          ),
                          trailing: FkStatusBadge(
                            label: notification.read ? 'Lue' : 'Non lue',
                            tone: notification.read ? FkTone.neutral : FkTone.info,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Filtre actif sans résultat alors que des notifications existent : distinct de « Aucune notification ».
class _NoResultView extends StatelessWidget {
  const _NoResultView({required this.filter, required this.onReset});
  final NotificationReadFilter filter;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final title = switch (filter) {
      NotificationReadFilter.unread => 'Aucune notification non lue',
      NotificationReadFilter.read => 'Aucune notification lue',
      NotificationReadFilter.all => 'Aucune notification',
    };
    return Column(
      key: const Key('notifications-filter-empty'),
      children: [
        EmptyView(title: title, message: 'Aucune notification ne correspond à ce filtre.', icon: Icons.filter_list_off),
        TextButton(
          key: const Key('notifications-filter-reset'),
          onPressed: onReset,
          child: const Text('Afficher toutes les notifications'),
        ),
      ],
    );
  }
}
