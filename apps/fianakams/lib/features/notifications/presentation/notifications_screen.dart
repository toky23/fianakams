import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/page_scaffold.dart';
import '../../../app/theme.dart';
import '../../../core/ui/fk_card.dart';
import '../../../core/ui/formatters.dart';
import '../../../core/ui/state_views.dart';
import '../../../core/ui/status_badge.dart';
import '../../organization/presentation/organization_providers.dart';
import 'notifications_providers.dart';

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PageScaffold(
      title: 'Notifications',
      subtitle: 'Tâches attribuées, échéances et rappels saisis',
      body: AsyncValueView(
        value: ref.watch(notificationsProvider),
        onRetry: () => retryFromOrganization(ref, notificationsProvider),
        isEmpty: (list) => list.isEmpty,
        empty: const EmptyView(title: 'Aucune notification', icon: Icons.notifications_none),
        data: (notifications) => PageListView(
          children: [
            FkCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final (index, notification) in notifications.indexed) ...[
                    if (index > 0) const Divider(),
                    ListTile(
                      leading: FkIconBadge(
                        icon: notification.read ? Icons.notifications_none : Icons.notifications_active,
                        color: notification.read ? FkColors.neutral : FkColors.forest,
                      ),
                      title: Text(
                        notification.title,
                        style: notification.read ? null : const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(formatTimestampUtc(notification.createdAt)),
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
        ),
      ),
    );
  }
}
