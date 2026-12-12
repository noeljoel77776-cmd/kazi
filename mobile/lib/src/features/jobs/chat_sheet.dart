import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../state/realtime.dart';
import 'job_card.dart';

/// The conversation between a customer and the worker on their job.
///
/// Built like a ride-hailing chat, because it is used the same way — short
/// messages while someone is on their way to your door: it updates live, the
/// sender sees "Seen", each side sees the other typing, and the things people
/// actually say ("I'm at the gate") are one tap away.
Future<void> showJobChat(
  BuildContext context, {
  required String jobId,
  required String withName,
  String? phone,
  String? status,
  String? task,
  bool asWorker = false,
}) {
  return showModalBottomSheet<void>(
    // Over the whole app, so the tab bar never covers it.
    useRootNavigator: true,
    showDragHandle: true,
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _ChatSheet(
      jobId: jobId,
      withName: withName,
      phone: phone,
      status: status,
      task: task,
      asWorker: asWorker,
    ),
  );
}

/// One-tap replies for this moment of the job, from this side of it.
List<TP> _suggestions({required bool asWorker, String? status}) {
  if (asWorker) {
    return switch (status) {
      'worker_en_route' => const [
        TP("I'm on my way", 'Niko njiani'),
        TP("I'll be there in 5 minutes", 'Nitafika baada ya dakika 5'),
        TP(
          'Stuck in traffic — a little late',
          'Nimekwama kwenye foleni — nitachelewa kidogo',
        ),
        TP("I've arrived", 'Nimefika'),
      ],
      'arrived' => const [
        TP("I'm at the gate", 'Niko getini'),
        TP('Please open the gate', 'Tafadhali fungua geti'),
        TP(
          "I can't find the house — can you guide me?",
          'Sioni nyumba — unaweza kunielekeza?',
        ),
      ],
      'in_progress' => const [
        TP('Almost done', 'Karibu kumaliza'),
        TP("I've finished — please check", 'Nimemaliza — tafadhali kagua'),
        TP('I need a few more minutes', 'Nahitaji dakika chache zaidi'),
      ],
      _ => const [
        TP("I'll set off shortly", 'Nitaondoka hivi punde'),
        TP('Where exactly is the place?', 'Ni wapi hasa?'),
        TP('Is there parking nearby?', 'Kuna maegesho karibu?'),
        TP('Okay, thank you', 'Sawa, asante'),
      ],
    };
  }
  return switch (status) {
    'arrived' => const [
      TP('Coming out now', 'Natoka sasa hivi'),
      TP('The gate is open', 'Geti liko wazi'),
      TP('Please wait a moment', 'Tafadhali subiri kidogo'),
    ],
    'in_progress' => const [
      TP('How is it going?', 'Inaendeleaje?'),
      TP('Thank you!', 'Asante!'),
    ],
    _ => const [
      TP('Where are you now?', 'Uko wapi sasa?'),
      TP('Please call when you arrive', 'Tafadhali piga simu ukifika'),
      TP('The gate is open', 'Geti liko wazi'),
      TP('Okay, thank you', 'Sawa, asante'),
    ],
  };
}

/// A message on its way: shown at once, confirmed when the server has it.
class _Pending {
  _Pending(this.body);
  final String body;
  final DateTime at = DateTime.now();
  bool failed = false;
}

class _ChatSheet extends ConsumerStatefulWidget {
  const _ChatSheet({
    required this.jobId,
    required this.withName,
    this.phone,
    this.status,
    this.task,
    this.asWorker = false,
  });
  final String jobId;
  final String withName;
  final String? phone;
  final String? status;
  final String? task;
  final bool asWorker;

  @override
  ConsumerState<_ChatSheet> createState() => _ChatSheetState();
}

class _ChatSheetState extends ConsumerState<_ChatSheet> {
  final _body = TextEditingController();
  final _pending = <_Pending>[];
  DateTime _lastTypingPing = DateTime(2000);
  int _seenCount = -1;

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  void _typed(String _) {
    setState(() {}); // the send button follows the text
    // Tell the other side at most every three seconds, not on every key.
    final now = DateTime.now();
    if (_body.text.trim().isNotEmpty &&
        now.difference(_lastTypingPing) > const Duration(seconds: 3)) {
      _lastTypingPing = now;
      unawaited(ref.read(apiProvider).typing(widget.jobId).catchError((_) {}));
    }
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _body.text).trim();
    if (text.isEmpty) return;
    final item = _Pending(text);
    setState(() {
      _pending.add(item);
      if (preset == null) _body.clear();
    });
    HapticFeedback.selectionClick();
    try {
      await ref.read(apiProvider).sendJobMessage(widget.jobId, text);
      ref.invalidate(chatProvider(widget.jobId));
      ref.invalidate(unreadMessagesProvider(widget.jobId));
      // Drop it once the poll has it, so it never shows twice.
      await ref.read(chatProvider(widget.jobId).future);
      if (mounted) setState(() => _pending.remove(item));
    } on ApiException {
      if (mounted) setState(() => item.failed = true);
    }
  }

  Future<void> _retry(_Pending item) async {
    setState(() => _pending.remove(item));
    await _send(item.body);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final me = ref.watch(sessionProvider).user?.id;
    final chat =
        ref.watch(chatProvider(widget.jobId)).valueOrNull ?? const ChatState();
    final messages = chat.messages;
    // Pushed the moment they press a key, or the slower poll's answer.
    final typing = ref.watch(liveTypingProvider(widget.jobId)) || chat.typing;

    // A tap under the thumb when something new arrives from the other side.
    final incoming = messages.where((m) => m.senderId != me).length;
    if (_seenCount >= 0 && incoming > _seenCount) HapticFeedback.lightImpact();
    _seenCount = incoming;

    // Newest first, for a reversed list: it starts at the bottom and stays
    // there as messages arrive, the way every messenger behaves.
    final items = <_Row>[
      for (final p in _pending.reversed) _Row.pending(p),
      for (final m in messages.reversed) _Row.message(m),
    ];
    final suggestions = _suggestions(
      asWorker: widget.asWorker,
      status: widget.status,
    );

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.8,
        child: Column(
          children: [
            _Header(
              name: widget.withName,
              typing: typing,
              role: widget.asWorker
                  ? const TP('Customer', 'Mteja')(lang)
                  : const TP('Your worker', 'Mfanyakazi wako')(lang),
              phone: widget.phone,
            ),
            // What the conversation is about, so it never needs saying.
            if (widget.task != null)
              Container(
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: c.surface2,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Icon(Icons.work_outline_rounded, size: 16, color: c.ink3),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.task!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: sans(13, weight: 700, color: c.ink),
                      ),
                    ),
                    if (widget.status != null)
                      Text(
                        statusDisplay(
                          widget.status!,
                          lang,
                          asWorker: widget.asWorker,
                        ).label,
                        style: sans(12, weight: 800, color: c.brand),
                      ),
                  ],
                ),
              ),
            Divider(height: 1, color: c.line),
            Expanded(
              child: items.isEmpty
                  ? _Empty(name: widget.withName.split(' ').first)
                  : ColoredBox(
                      color: c.bg,
                      child: ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                        itemCount: items.length,
                        itemBuilder: (context, i) {
                          final row = items[i];
                          final mine =
                              row.pending != null ||
                              row.message!.senderId == me;
                          // Grouping: same sender as the message after this one
                          // (visually below) within two minutes sits close.
                          final below = i > 0 ? items[i - 1] : null;
                          final above = i + 1 < items.length
                              ? items[i + 1]
                              : null;
                          bool sameAs(_Row? o) =>
                              o != null &&
                              (o.pending != null ||
                                      o.message!.senderId == me) ==
                                  mine &&
                              o.at.difference(row.at).abs() <
                                  const Duration(minutes: 2);
                          final lastOfGroup = !sameAs(below);
                          final showDay =
                              above == null || !_sameDay(above.at, row.at);
                          // Stretch, so each bubble can sit hard left or right;
                          // a centred column floated them into the middle.
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (showDay) Center(child: _DayLabel(row.at)),
                              _Bubble(
                                row: row,
                                mine: mine,
                                lastOfGroup: lastOfGroup,
                                onRetry:
                                    row.pending != null && row.pending!.failed
                                    ? () => _retry(row.pending!)
                                    : null,
                              ),
                            ],
                          );
                        },
                      ),
                    ),
            ),
            if (typing)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _TypingDots(color: c.ink3),
                ),
              ),
            // The things people say at this point in a job, one tap each.
            SizedBox(
              height: 46,
              child: ListView.separated(
                key: const Key('chat-suggestions'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
                itemCount: suggestions.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final text = suggestions[i](lang);
                  return ActionChip(
                    avatar: Icon(Icons.bolt_rounded, size: 16, color: c.brand),
                    label: Text(
                      text,
                      style: sans(13, weight: 700, color: c.brand),
                    ),
                    backgroundColor: c.brandSoft,
                    side: BorderSide.none,
                    shape: const StadiumBorder(),
                    onPressed: () => _send(text),
                  );
                },
              ),
            ),
            _Composer(controller: _body, onChanged: _typed, onSend: _send),
          ],
        ),
      ),
    );
  }
}

bool _sameDay(DateTime a, DateTime b) =>
    a.toLocal().year == b.toLocal().year &&
    a.toLocal().month == b.toLocal().month &&
    a.toLocal().day == b.toLocal().day;

/// A sent message or one still on its way, behind one shape.
class _Row {
  _Row.message(JobMessage this.message) : pending = null;
  _Row.pending(_Pending this.pending) : message = null;
  final JobMessage? message;
  final _Pending? pending;

  String get body => message?.body ?? pending!.body;
  DateTime get at => message?.createdAt ?? pending!.at;
}

class _Header extends ConsumerWidget {
  const _Header({
    required this.name,
    required this.typing,
    required this.role,
    this.phone,
  });
  final String name;
  final bool typing;
  final String role;
  final String? phone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final initials = name
        .split(' ')
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p[0].toUpperCase())
        .join();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 8, 10),
      child: Row(
        children: [
          CircleAvatar(
            radius: 21,
            backgroundColor: c.brandSoft,
            child: Text(
              initials.isEmpty ? '?' : initials,
              style: sans(14, weight: 800, color: c.brand),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: sans(16, weight: 800, color: c.ink),
                ),
                const SizedBox(height: 1),
                // "typing…" replaces the role while it lasts, where the eye
                // already is — as in every messenger.
                AnimatedSwitcher(
                  duration: context.motion(KaziMotion.fast),
                  child: Text(
                    typing ? const TP('typing…', 'anaandika…')(lang) : role,
                    key: ValueKey(typing),
                    style: sans(
                      12.5,
                      weight: 700,
                      color: typing ? c.brand : c.ink3,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (phone != null)
            IconButton.filledTonal(
              tooltip: const TP('Call', 'Piga simu')(lang),
              onPressed: () => launchUrl(Uri(scheme: 'tel', path: phone)),
              icon: const Icon(Icons.call_rounded),
            ),
          IconButton(
            tooltip: const TP('Close', 'Funga')(lang),
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends ConsumerWidget {
  const _Bubble({
    required this.row,
    required this.mine,
    required this.lastOfGroup,
    this.onRetry,
  });
  final _Row row;
  final bool mine;
  final bool lastOfGroup;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    const big = Radius.circular(20);
    const small = Radius.circular(6);
    final pending = row.pending;
    final failed = pending?.failed ?? false;
    final seen = row.message?.readAt != null;

    // The tail corner sits on the sender's side, on the last of a run only.
    final radius = BorderRadius.only(
      topLeft: big,
      topRight: big,
      bottomLeft: mine || !lastOfGroup ? big : small,
      bottomRight: !mine || !lastOfGroup ? big : small,
    );

    return Padding(
      padding: EdgeInsets.only(bottom: lastOfGroup ? 10 : 3),
      child: Column(
        crossAxisAlignment: mine
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: onRetry,
            child: Container(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.74,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: failed ? c.dangerSoft : (mine ? null : c.surface),
                // Your own words in the brand colour, with a little depth;
                // theirs on a raised card, as in any messenger.
                gradient: failed || !mine
                    ? null
                    : LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          context.brandFill.withValues(
                            alpha: pending != null ? 0.7 : 1,
                          ),
                          context.brandFillDeep.withValues(
                            alpha: pending != null ? 0.7 : 1,
                          ),
                        ],
                      ),
                border: mine || failed ? null : Border.all(color: c.line),
                boxShadow: mine
                    ? [
                        BoxShadow(
                          color: c.brand.withValues(alpha: 0.18),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : null,
                borderRadius: radius,
              ),
              child: Text(
                row.body,
                style: sans(
                  15,
                  color: failed ? c.danger : (mine ? Colors.white : c.ink),
                  height: 1.4,
                ),
              ),
            ),
          ),
          if (lastOfGroup)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 4, right: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    failed
                        ? const TP(
                            'Not sent — tap to retry',
                            'Haijatumwa — gusa kujaribu tena',
                          )(lang)
                        : pending != null
                        ? const TP('Sending…', 'Inatuma…')(lang)
                        : timeOfDay(row.at.toLocal()),
                    style: sans(
                      11,
                      weight: 600,
                      color: failed ? c.danger : c.ink3,
                    ),
                  ),
                  if (mine && pending == null) ...[
                    const SizedBox(width: 4),
                    Icon(
                      seen ? Icons.done_all_rounded : Icons.done_rounded,
                      size: 14,
                      color: seen ? c.brand : c.ink3,
                    ),
                    if (seen) ...[
                      const SizedBox(width: 2),
                      Text(
                        const TP('Seen', 'Imeonekana')(lang),
                        style: sans(11, weight: 700, color: c.brand),
                      ),
                    ],
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _DayLabel extends ConsumerWidget {
  const _DayLabel(this.at);
  final DateTime at;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final now = DateTime.now();
    final label = _sameDay(at, now)
        ? const TP('Today', 'Leo')(lang)
        : _sameDay(at, now.subtract(const Duration(days: 1)))
        ? const TP('Yesterday', 'Jana')(lang)
        : shortDate(at.toLocal());
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Text(label, style: sans(11.5, weight: 700, color: c.ink3)),
    );
  }
}

class _Empty extends ConsumerWidget {
  const _Empty({required this.name});
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.chat_bubble_outline_rounded, size: 34, color: c.ink3),
            const SizedBox(height: 10),
            Text(
              TP('Say hello to $name', 'Msalimie $name')(lang),
              style: sans(15, weight: 800, color: c.ink),
            ),
            const SizedBox(height: 4),
            Text(
              const TP(
                'Tap a suggestion below or write your own.',
                'Gusa pendekezo hapa chini au andika lako.',
              )(lang),
              textAlign: TextAlign.center,
              style: sans(13, color: c.ink3, height: 1.45),
            ),
          ],
        ),
      ),
    );
  }
}

class _Composer extends ConsumerWidget {
  const _Composer({
    required this.controller,
    required this.onChanged,
    required this.onSend,
  });
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final Future<void> Function([String?]) onSend;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final ready = controller.text.trim().isNotEmpty;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                key: const Key('chat-input'),
                controller: controller,
                minLines: 1,
                maxLines: 5,
                maxLength: 2000,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.send,
                onChanged: onChanged,
                onSubmitted: (_) => onSend(),
                style: sans(15, color: c.ink),
                decoration: InputDecoration(
                  counterText: '',
                  hintText: const TP('Message', 'Ujumbe')(lang),
                  filled: true,
                  fillColor: c.surface2,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide(color: c.brand, width: 1.4),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            AnimatedScale(
              scale: ready ? 1 : 0.86,
              duration: context.motion(KaziMotion.fast),
              child: SizedBox(
                width: 46,
                height: 46,
                child: IconButton.filled(
                  key: const Key('chat-send'),
                  tooltip: const TP('Send', 'Tuma')(lang),
                  onPressed: ready ? () => onSend() : null,
                  icon: const Icon(Icons.arrow_upward_rounded),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Three dots rising in turn: someone is writing.
class _TypingDots extends StatefulWidget {
  const _TypingDots({required this.color});
  final Color color;

  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = context.kazi;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: k.surface2,
        borderRadius: BorderRadius.circular(18),
      ),
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Padding(
                padding: EdgeInsets.only(left: i == 0 ? 0 : 4),
                child: Transform.translate(
                  offset: Offset(
                    0,
                    context.reduceMotion
                        ? 0
                        : -3 *
                              (((_c.value * 3 - i) % 3) < 1
                                  ? (1 -
                                        ((_c.value * 3 - i) % 3 - 0.5).abs() *
                                            2)
                                  : 0),
                  ),
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: widget.color,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
