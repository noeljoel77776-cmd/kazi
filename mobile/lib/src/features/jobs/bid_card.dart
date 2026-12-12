import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';

/// Cap enforced by the API. Shown here so the customer can see the room left
/// rather than discovering the limit by being refused.
const maxNegotiationRounds = 6;

/// A bid, with the negotiation behind it.
///
/// The headline number is whatever the last side put on the table, not the
/// worker's opening price — accepting settles on that. The whole exchange is
/// kept visible so it stays obvious who offered what.
class BidCard extends ConsumerStatefulWidget {
  const BidCard({
    super.key,
    required this.bid,
    required this.busy,
    required this.onAccept,
    required this.onCounter,
    required this.onDecline,
  });

  final Bid bid;
  final bool busy;
  final VoidCallback onAccept;
  final void Function(int amount, String? note) onCounter;
  final VoidCallback onDecline;

  @override
  ConsumerState<BidCard> createState() => _BidCardState();
}

class _BidCardState extends ConsumerState<BidCard> {
  bool _countering = false;
  late final TextEditingController _amount = TextEditingController();
  final _note = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _openCounter() {
    _amount.text = widget.bid.currentAmount.toString();
    _note.clear();
    setState(() => _countering = true);
  }

  void _send() {
    final amount = int.tryParse(_amount.text.trim()) ?? 0;
    if (amount <= 0) return;
    widget.onCounter(
      amount,
      _note.text.trim().isEmpty ? null : _note.text.trim(),
    );
    setState(() => _countering = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final bid = widget.bid;
    final yourMove = bid.awaiting == 'customer';

    return KaziCard(
      active: bid.bestMatch,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (bid.bestMatch) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: c.brand,
                borderRadius: BorderRadius.circular(KaziRadius.pill),
              ),
              child: Text(
                S.bestMatch(lang).toUpperCase(),
                style: sans(
                  9.5,
                  weight: 800,
                  color: c.brandInk,
                ).copyWith(letterSpacing: 0.8),
              ),
            ),
            const SizedBox(height: 11),
          ],

          _Header(bid: bid, lang: lang),

          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.surface2,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '"${bid.message}"',
              style: sans(13, color: c.ink2, height: 1.55),
            ),
          ),

          if (bid.turns.length > 1) ...[
            const SizedBox(height: 14),
            _Thread(turns: bid.turns),
          ],

          if (bid.rounds > 0) ...[
            const SizedBox(height: 10),
            Text(
              yourMove
                  ? const TP('Your move', 'Zamu yako')(lang)
                  : bid.settled
                  ? const TP('Closed', 'Imefungwa')(lang)
                  : const TP('Waiting for their reply', 'Inasubiri jibu lao')(
                      lang,
                    ),
              style: sans(11.5, weight: 700, color: c.ink3),
            ),
          ],

          if (_countering)
            _CounterForm(
              amount: _amount,
              note: _note,
              lang: lang,
              busy: widget.busy,
              roundsLeft: maxNegotiationRounds - bid.rounds,
              onCancel: () => setState(() => _countering = false),
              onSend: _send,
            )
          else if (yourMove) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: widget.busy ? null : widget.onAccept,
              icon: const Icon(Icons.check_rounded, size: 18),
              label: Text(
                TP(
                  'Accept ${tsh(bid.currentAmount)}',
                  'Kubali ${tsh(bid.currentAmount)}',
                )(lang),
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: widget.busy || bid.rounds >= maxNegotiationRounds
                        ? null
                        : _openCounter,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                    ),
                    child: Text(const TP('Negotiate', 'Jadili bei')(lang)),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: widget.busy ? null : widget.onDecline,
                  style: TextButton.styleFrom(
                    foregroundColor: c.ink3,
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  child: Text(const TP('Decline', 'Kataa')(lang)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.bid, required this.lang});
  final Bid bid;
  final Lang lang;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Avatar(bid.workerInitials, tone: bid.bestMatch),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  // Two lines before cutting: a full name is how the customer
                  // recognises someone, and "Amina Mwakalin…" was not it.
                  Flexible(
                    child: Text(
                      bid.workerName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: sans(15, weight: 700, color: c.ink, height: 1.25),
                    ),
                  ),
                  if (bid.workerVerification != null) ...[
                    const SizedBox(width: 6),
                    const VerifiedBadge(),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  StarRow(bid.workerRating),
                  Text(' · ', style: sans(12, color: c.ink3)),
                  Text(
                    S.jobCount(bid.workerCompletedJobs)(lang),
                    style: sans(12, weight: 600, color: c.ink2),
                  ),
                ],
              ),
            ],
          ),
        ),
        // Room between the name and the number, so the badge never touches it.
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            KaziAnimatedAmount(
              amount: bid.currentAmount,
              style: sans(18, weight: 800, color: c.brand),
            ),
            const SizedBox(height: 4),
            // The opening price stays visible once it has moved, so the
            // headline number cannot be mistaken for what was first asked.
            if (bid.currentAmount != bid.amount)
              Text(
                TP('was ${tsh(bid.amount)}', 'ilikuwa ${tsh(bid.amount)}')(
                  lang,
                ),
                style: sans(11, weight: 600, color: c.ink3),
              )
            else
              Text(
                bid.estimatedDuration,
                style: sans(11, weight: 600, color: c.ink3),
              ),
          ],
        ),
      ],
    );
  }
}

/// The exchange, worker on the left and customer on the right.
class _Thread extends StatelessWidget {
  const _Thread({required this.turns});
  final List<BidTurn> turns;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final t in turns)
          Align(
            alignment: t.fromWorker
                ? Alignment.centerLeft
                : Alignment.centerRight,
            child: Container(
              margin: const EdgeInsets.only(bottom: 8),
              constraints: const BoxConstraints(maxWidth: 260),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: t.fromWorker ? c.surface2 : c.brandSoft,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tsh(t.amount),
                    style: sans(
                      13,
                      weight: 800,
                      color: t.fromWorker ? c.ink : c.brand,
                    ),
                  ),
                  if (t.note != null && t.note!.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      t.note!,
                      style: sans(12.5, color: c.ink2, height: 1.5),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _CounterForm extends StatelessWidget {
  const _CounterForm({
    required this.amount,
    required this.note,
    required this.lang,
    required this.busy,
    required this.roundsLeft,
    required this.onCancel,
    required this.onSend,
  });

  final TextEditingController amount;
  final TextEditingController note;
  final Lang lang;
  final bool busy;
  final int roundsLeft;
  final VoidCallback onCancel;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: BorderRadius.circular(KaziRadius.field),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            const TP('Your offer (TSh)', 'Bei yako (TSh)')(lang),
            style: sans(13, weight: 700, color: c.ink),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: amount,
            keyboardType: TextInputType.number,
            style: sans(16, weight: 700, color: c.ink),
            decoration: const InputDecoration(),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: note,
            maxLength: 500,
            style: sans(14, color: c.ink),
            decoration: InputDecoration(
              counterText: '',
              hintText: const TP(
                'Why? e.g. the lawn is small',
                'Kwa nini? mfano nyasi ni chache',
              )(lang),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            TP(
              '$roundsLeft ${roundsLeft == 1 ? 'round' : 'rounds'} left before you '
                  'have to accept or decline.',
              'Zamu $roundsLeft zimebaki kabla ya kukubali au kukataa.',
            )(lang),
            style: sans(11.5, weight: 600, color: c.ink3, height: 1.4),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: onCancel,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                  ),
                  child: Text(S.back(lang)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: busy ? null : onSend,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                  ),
                  child: Text(const TP('Send offer', 'Tuma bei')(lang)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The worker's half of a negotiation.
///
/// They see the number currently on the table, who moved last, and — when it
/// is their turn — a way to come back with a different price. Before this the
/// API let them answer a counter-offer they were never shown.
class WorkerBidStatus extends ConsumerStatefulWidget {
  const WorkerBidStatus({
    super.key,
    required this.bid,
    required this.busy,
    required this.onRevise,
    required this.onWithdraw,
    required this.onAccept,
  });

  final Bid bid;
  final bool busy;
  final void Function(int amount, String? note) onRevise;
  final VoidCallback onWithdraw;

  /// Takes the customer's counter: the job is booked at that price.
  final VoidCallback onAccept;

  @override
  ConsumerState<WorkerBidStatus> createState() => _WorkerBidStatusState();
}

class _WorkerBidStatusState extends ConsumerState<WorkerBidStatus> {
  bool _revising = false;
  final _amount = TextEditingController();
  final _note = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _open() {
    _amount.text = widget.bid.currentAmount.toString();
    _note.clear();
    setState(() => _revising = true);
  }

  /// Accepting books the worker for the job, so it is confirmed once — an
  /// accidental tap should not commit someone to a day's work.
  Future<void> _confirmAccept(Lang lang) async {
    final amount = tsh(widget.bid.currentAmount);
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog.adaptive(
        title: Text(
          TP('Take this job for $amount?', 'Chukua kazi hii kwa $amount?')(
            lang,
          ),
        ),
        content: Text(
          const TP(
            'You are booked as soon as you accept. The customer is told right away.',
            'Unapangiwa kazi mara unapokubali. Mteja ataarifiwa papo hapo.',
          )(lang),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(const TP('Not yet', 'Bado')(lang)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(const TP('Accept', 'Kubali')(lang)),
          ),
        ],
      ),
    );
    if (yes == true) {
      HapticFeedback.mediumImpact();
      widget.onAccept();
    }
  }

  void _send() {
    final amount = int.tryParse(_amount.text.trim()) ?? 0;
    if (amount <= 0) return;
    widget.onRevise(
      amount,
      _note.text.trim().isEmpty ? null : _note.text.trim(),
    );
    setState(() => _revising = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final bid = widget.bid;
    final yourMove = bid.awaiting == 'worker';

    return KaziCard(
      active: yourMove,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            yourMove
                ? const TP('The customer countered', 'Mteja ametoa bei yake')(
                    lang,
                  )
                : const TP('Your bid is in', 'Bei yako imewekwa')(lang),
            style: display(17, weight: 700, color: c.ink),
          ),
          const SizedBox(height: 4),
          Text(
            yourMove
                ? const TP(
                    'Take it, come back with another price, or walk away.',
                    'Ikubali, toa bei nyingine, au jitoe.',
                  )(lang)
                : const TP(
                    'You will be told as soon as the customer answers.',
                    'Utaambiwa mara mteja atakapojibu.',
                  )(lang),
            style: sans(13, color: c.ink2, height: 1.45),
          ),

          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      const TP('On the table', 'Bei iliyopo')(lang),
                      style: sans(11.5, weight: 700, color: c.ink3),
                    ),
                    const SizedBox(height: 2),
                    KaziAnimatedAmount(
                      amount: bid.currentAmount,
                      style: display(24, weight: 700, color: c.brand),
                    ),
                  ],
                ),
              ),
              if (bid.currentAmount != bid.amount)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      const TP('You asked', 'Uliomba')(lang),
                      style: sans(11.5, weight: 700, color: c.ink3),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tsh(bid.amount),
                      style: sans(15, weight: 700, color: c.ink2),
                    ),
                  ],
                ),
            ],
          ),

          if (bid.turns.length > 1) ...[
            const SizedBox(height: 14),
            _Thread(turns: bid.turns),
          ],

          if (_revising)
            _CounterForm(
              amount: _amount,
              note: _note,
              lang: lang,
              busy: widget.busy,
              roundsLeft: maxNegotiationRounds - bid.rounds,
              onCancel: () => setState(() => _revising = false),
              onSend: _send,
            )
          else if (yourMove) ...[
            const SizedBox(height: 16),
            // Taking the customer's number is the usual answer, so it leads.
            FilledButton.icon(
              key: const Key('bid-accept-counter'),
              onPressed: widget.busy ? null : () => _confirmAccept(lang),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              icon: const Icon(Icons.check_rounded, size: 20),
              label: Text(
                TP(
                  'Accept ${tsh(bid.currentAmount)}',
                  'Kubali ${tsh(bid.currentAmount)}',
                )(lang),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: widget.busy || bid.rounds >= maxNegotiationRounds
                        ? null
                        : _open,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    child: Text(const TP('Counter', 'Toa bei nyingine')(lang)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextButton(
                    onPressed: widget.busy ? null : widget.onWithdraw,
                    style: TextButton.styleFrom(
                      foregroundColor: c.danger,
                      minimumSize: const Size.fromHeight(48),
                    ),
                    child: Text(const TP('Withdraw', 'Jitoe')(lang)),
                  ),
                ),
              ],
            ),
            if (bid.rounds >= maxNegotiationRounds) ...[
              const SizedBox(height: 8),
              Text(
                const TP(
                  'No more counters on this job — accept or withdraw.',
                  'Hakuna kubadili bei tena — kubali au jitoe.',
                )(lang),
                style: sans(11.5, weight: 600, color: c.ink3, height: 1.4),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// The worker's live bids on their home screen, the ones awaiting them first.
///
/// A countered bid used to be reachable only by finding the job again among
/// every other open job on the board, with nothing to say it was waiting on
/// them. This is the bidding counterpart of the offer inbox.
class BidInbox extends ConsumerWidget {
  const BidInbox({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bids = ref.watch(myBidsProvider).valueOrNull ?? const <MyBid>[];
    if (bids.isEmpty) return const SizedBox.shrink();

    final lang = ref.watch(langProvider);
    final sorted = [...bids]
      ..sort((a, b) {
        if (a.yourMove == b.yourMove) return 0;
        return a.yourMove ? -1 : 1;
      });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(const TP('Your prices', 'Bei zako')(lang)),
        for (final bid in sorted)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _MyBidRow(bid: bid, lang: lang),
          ),
        const SizedBox(height: 12),
      ],
    );
  }
}

class _MyBidRow extends StatelessWidget {
  const _MyBidRow({required this.bid, required this.lang});
  final MyBid bid;
  final Lang lang;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final service = lang == Lang.sw ? bid.serviceNameSw : bid.serviceNameEn;

    return KaziCard(
      active: bid.yourMove,
      onTap: () => context.push('/jobs/${bid.jobId}'),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(bid.jobTask, style: sans(14.5, weight: 700, color: c.ink)),
                const SizedBox(height: 3),
                Text(
                  '$service · ${bid.jobReference}',
                  style: sans(12, weight: 600, color: c.ink3),
                ),
                const SizedBox(height: 7),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: bid.yourMove ? c.accentSoft : c.surface2,
                    borderRadius: BorderRadius.circular(KaziRadius.pill),
                  ),
                  child: Text(
                    bid.yourMove
                        ? const TP('Waiting on you', 'Inakusubiri')(lang)
                        : const TP('With the customer', 'Kwa mteja')(lang),
                    style: sans(
                      11,
                      weight: 800,
                      color: bid.yourMove ? c.accentInk : c.ink3,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                tsh(bid.currentAmount),
                style: sans(16, weight: 800, color: c.brand),
              ),
              if (bid.currentAmount != bid.amount) ...[
                const SizedBox(height: 2),
                Text(
                  TP(
                    'you asked ${tsh(bid.amount)}',
                    'uliomba ${tsh(bid.amount)}',
                  )(lang),
                  style: sans(10.5, weight: 600, color: c.ink3),
                ),
              ],
            ],
          ),
          const SizedBox(width: 4),
          Icon(Icons.chevron_right_rounded, size: 20, color: c.ink3),
        ],
      ),
    );
  }
}
