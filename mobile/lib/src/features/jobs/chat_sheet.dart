import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';

/// The conversation between a customer and the worker on their job.
///
/// The API has carried these messages from the start and no screen ever showed
/// them, so the Chat button did nothing. Someone is coming to your house:
/// "the gate is locked, ring the bell" has to be sayable.
Future<void> showJobChat(
  BuildContext context, {
  required String jobId,
  required String withName,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _ChatSheet(jobId: jobId, withName: withName),
  );
}

class _ChatSheet extends ConsumerStatefulWidget {
  const _ChatSheet({required this.jobId, required this.withName});
  final String jobId;
  final String withName;

  @override
  ConsumerState<_ChatSheet> createState() => _ChatSheetState();
}

class _ChatSheetState extends ConsumerState<_ChatSheet> {
  final _body = TextEditingController();
  final _scroll = ScrollController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _body.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _body.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ref.read(apiProvider).sendJobMessage(widget.jobId, text);
      _body.clear();
      ref.invalidate(jobMessagesProvider(widget.jobId));
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final me = ref.watch(sessionProvider).user?.id;
    final messages =
        ref.watch(jobMessagesProvider(widget.jobId)).valueOrNull ?? const <JobMessage>[];

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.withName,
                      style: display(19, weight: 700, color: c.ink),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: c.line),

            Expanded(
              child: messages.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(
                          const TP(
                            'No messages yet. Anything they need to know before '
                                'they arrive?',
                            'Hakuna ujumbe bado. Kuna kitu anapaswa kujua kabla '
                                'hajafika?',
                          )(lang),
                          textAlign: TextAlign.center,
                          style: sans(13.5, color: c.ink3, height: 1.5),
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      itemCount: messages.length,
                      itemBuilder: (_, i) {
                        final m = messages[i];
                        final mine = m.senderId == me;
                        return Align(
                          alignment:
                              mine ? Alignment.centerRight : Alignment.centerLeft,
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            constraints: BoxConstraints(
                              maxWidth: MediaQuery.of(context).size.width * 0.72,
                            ),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 10),
                            decoration: BoxDecoration(
                              color: mine ? c.brand : c.surface2,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Text(
                              m.body,
                              style: sans(14,
                                  color: mine ? c.brandInk : c.ink, height: 1.4),
                            ),
                          ),
                        );
                      },
                    ),
            ),

            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: ErrorNote(_error!),
              ),

            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _body,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 2000,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      style: sans(14.5, color: c.ink),
                      decoration: InputDecoration(
                        counterText: '',
                        hintText: const TP('Write a message', 'Andika ujumbe')(lang),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 52,
                    height: 52,
                    child: FilledButton(
                      onPressed: _sending ? null : _send,
                      style: FilledButton.styleFrom(
                        padding: EdgeInsets.zero,
                        shape: const CircleBorder(),
                      ),
                      child: const Icon(Icons.arrow_upward_rounded, size: 20),
                    ),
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
