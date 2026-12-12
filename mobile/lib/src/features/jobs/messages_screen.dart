import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';
import 'chat_sheet.dart';
import 'job_card.dart';

/// Every conversation in one place, behind the chat icon.
///
/// A chat used to be reachable only from inside its job, so a message on a job
/// you were not looking at had nowhere to show up. Here: who, which job, the
/// last thing said, and how many are unread — newest first, like any inbox.
class MessagesScreen extends ConsumerWidget {
  const MessagesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final inbox = ref.watch(conversationsProvider);

    return Scaffold(
      appBar: AppBar(title: Text(const TP('Messages', 'Ujumbe')(lang))),
      body: inbox.when(
        loading: () =>
            const Padding(padding: EdgeInsets.all(20), child: LoadingBlock()),
        error: (e, _) =>
            Padding(padding: const EdgeInsets.all(20), child: ErrorNote('$e')),
        data: (rows) => rows.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(20),
                child: EmptyState(
                  const TP(
                    'No conversations yet. Once a job has a worker, you can message each other here.',
                    'Bado hakuna mazungumzo. Kazi ikipata mfanyakazi, mtaweza kutumiana ujumbe hapa.',
                  )(lang),
                ),
              )
            : ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: rows.length,
                separatorBuilder: (_, __) =>
                    Divider(height: 1, indent: 80, color: c.line),
                itemBuilder: (context, i) => _Row(rows[i]),
              ),
      ),
    );
  }
}

class _Row extends ConsumerWidget {
  const _Row(this.conv);
  final Conversation conv;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final unread = conv.unread > 0;
    final initials = conv.withName
        .split(' ')
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p[0].toUpperCase())
        .join();
    final now = DateTime.now();
    final at = conv.lastAt.toLocal();
    final when =
        now.difference(at) < const Duration(hours: 20) && now.day == at.day
        ? timeOfDay(at)
        : shortDate(at);
    final preview = conv.lastMessage == null
        ? const TP(
            'No messages yet — say hello',
            'Bado hakuna ujumbe — msalimie',
          )(lang)
        : '${conv.lastFromMe ? const TP('You: ', 'Wewe: ')(lang) : ''}${conv.lastMessage}';

    return InkWell(
      onTap: () {
        showJobChat(
          context,
          jobId: conv.jobId,
          withName: conv.withName,
          phone: conv.withPhone,
          status: conv.status,
          task: conv.task,
          asWorker: conv.asWorker,
        ).then((_) => ref.invalidate(conversationsProvider));
      },
      // Unread conversations sit on a light wash, so they are found before
      // a single name is read.
      child: Container(
        color: unread ? c.brandSoft.withValues(alpha: 0.45) : null,
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
        child: Row(
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: c.brandSoft,
              child: Text(
                initials.isEmpty ? '?' : initials,
                style: sans(15, weight: 800, color: c.brand),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          conv.withName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: sans(
                            15.5,
                            weight: unread ? 800 : 700,
                            color: c.ink,
                          ),
                        ),
                      ),
                      Text(
                        when,
                        style: sans(
                          12,
                          weight: unread ? 800 : 600,
                          color: unread ? c.brand : c.ink3,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${conv.task} · ${statusDisplay(conv.status, lang, asWorker: conv.asWorker).label}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: sans(12, weight: 600, color: c.ink3),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: sans(
                            13.5,
                            weight: unread ? 700 : 500,
                            color: unread ? c.ink : c.ink2,
                          ),
                        ),
                      ),
                      if (unread)
                        Container(
                          margin: const EdgeInsets.only(left: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: c.brand,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${conv.unread}',
                            style: sans(11.5, weight: 800, color: c.brandInk),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The chat icon with the unread count, for the top of a screen.
class ChatIconButton extends ConsumerWidget {
  const ChatIconButton({super.key, required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(langProvider);
    final unread = ref.watch(unreadTotalProvider);
    return IconButton(
      key: const Key('chat-icon'),
      tooltip: const TP('Messages', 'Ujumbe')(lang),
      onPressed: onPressed,
      icon: Badge(
        isLabelVisible: unread > 0,
        label: Text(unread > 9 ? '9+' : '$unread'),
        child: const Icon(Icons.chat_bubble_outline_rounded, size: 26),
      ),
    );
  }
}
