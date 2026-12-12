import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/formatting.dart';
import '../core/i18n.dart';
import '../state/providers.dart';
import '../core/theme.dart';

/// Rounded surface card used for every list row and panel.
class KaziCard extends StatelessWidget {
  const KaziCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.active = false,
    this.onTap,
  });

  final Widget child;
  final EdgeInsets padding;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => onTap == null
      ? _surface(context)
      // Only a tappable card takes press feedback; a static one dipping under
      // a finger would promise something it does not do.
      : _PressDim(onTap: onTap!, child: _surface(context));

  Widget _surface(BuildContext context) {
    final c = context.kazi;
    final radius = BorderRadius.circular(KaziRadius.card);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: active ? const [] : context.kaziShadow,
      ),
      child: Material(
        color: c.surface,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(
                color: active ? c.brand : (context.isDark ? c.line : c.line),
                width: active ? 1.5 : 1,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Square-ish avatar carrying the person's initials.
/// Someone's picture when they have set one, their initials when they have not.
///
/// Initials rather than a silhouette: they are always available and they tell
/// two people in a list apart, which a generic outline does not. They are also
/// what a picture falls back to — [Image.network]'s error builder returns them
/// rather than a broken frame, which matters because the link a picture
/// arrives on expires.
class Avatar extends StatelessWidget {
  const Avatar(
    this.initials, {
    super.key,
    this.imageUrl,
    this.tone = false,
    this.size = 46,
  });

  final String initials;

  /// Absolute, signed URL. Build it with `ApiClient.mediaUrl`.
  final String? imageUrl;
  final bool tone;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final radius = BorderRadius.circular(size * 0.32);
    final letters = Text(
      initials,
      style: display(size * 0.33, weight: 800, color: tone ? c.brand : c.ink2),
    );

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tone ? c.brandSoft : c.surface2,
        borderRadius: radius,
      ),
      clipBehavior: Clip.antiAlias,
      child: imageUrl == null
          ? letters
          : Image.network(
              imageUrl!,
              width: size,
              height: size,
              fit: BoxFit.cover,
              // Nothing flashes into place: the letters are already the right
              // size and colour, so they simply stay until the picture lands.
              loadingBuilder: (_, child, progress) =>
                  progress == null ? child : letters,
              errorBuilder: (_, __, ___) => letters,
            ),
    );
  }
}

/// Verification rosette. Shown only for workers who cleared identity checks.
class VerifiedBadge extends StatelessWidget {
  const VerifiedBadge({super.key, this.size = 14});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Icon(
      Icons.verified_rounded,
      size: size + 2,
      color: context.kazi.brand,
    );
  }
}

class StarRow extends StatelessWidget {
  const StarRow(this.rating, {super.key, this.size = 13});
  final double rating;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.star_rounded, size: size + 3, color: c.accent),
        const SizedBox(width: 3),
        Text(
          rating.toStringAsFixed(2),
          style: sans(12, weight: 600, color: c.ink2),
        ),
      ],
    );
  }
}

/// Pill used for statuses and short labels.
class KaziPill extends StatelessWidget {
  const KaziPill(
    this.label, {
    super.key,
    this.tone = PillTone.brand,
    this.icon,
  });

  final String label;
  final PillTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final (bg, fg) = switch (tone) {
      PillTone.brand => (c.brandSoft, c.brand),
      PillTone.accent => (c.accentSoft, c.accentInk),
      PillTone.success => (c.successSoft, c.success),
      PillTone.danger => (c.dangerSoft, c.danger),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: fg),
            const SizedBox(width: 5),
          ],
          Text(label, style: sans(11.5, weight: 700, color: fg)),
        ],
      ),
    );
  }
}

enum PillTone { brand, accent, success, danger }

/// Selectable choice chip used for filters.
class KaziChip extends StatelessWidget {
  const KaziChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  /// Optional leading glyph, for a chip that toggles a quality rather than
  /// picking from a list.
  final IconData? icon;

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Keeps a short label from collapsing into a circle. At a pill radius a
  /// four-letter word like "Zote" is as wide as the chip is tall, which reads
  /// as a blob among its wider neighbours rather than as one of a set.
  static const _minWidth = 78.0;
  static const _height = 40.0;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Semantics(
      // Colour alone carried the selected state, which a screen reader cannot
      // see. `selected` makes it announced, and testable.
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        // Opaque so the padding that lifts the tap target to 46px is tappable
        // too, not just the pill itself.
        behavior: HitTestBehavior.opaque,
        onTap: () {
          // The tick of a selection changing: felt on the same frame the
          // chip fills, so the cause is never in doubt.
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.only(right: 8, top: 3, bottom: 3),
          child: Container(
            height: _height,
            constraints: const BoxConstraints(minWidth: _minWidth),
            // Centred by the Row below rather than by `alignment`: a Container
            // with an alignment expands to fill whatever it is offered, which
            // is unbounded in a horizontal rail but the full screen width
            // inside a Wrap — so every chip became its own full-width row.
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              // `surface`, not `surface2`: against the page background the
              // latter is within a couple of values of it, so an unselected
              // chip read as a ghost outline instead of a control.
              color: selected ? c.ink : c.surface,
              borderRadius: BorderRadius.circular(KaziRadius.pill),
              border: Border.all(
                color: selected ? c.ink : c.line,
                width: selected ? 1 : 1.5,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 15, color: selected ? c.bg : c.ink3),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: sans(
                    13.5,
                    weight: 700,
                    color: selected ? c.bg : c.ink2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.action});
  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Text(
              title,
              style: display(19, weight: 700, color: context.kazi.ink),
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

class ErrorNote extends ConsumerWidget {
  const ErrorNote(this.message, {super.key, this.onRetry, this.retryLabel});

  final String message;
  final VoidCallback? onRetry;
  final String? retryLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    // Aligned to the top and sized to its content: dropped straight into an
    // Expanded it would otherwise stretch to fill the screen.
    return Align(
      alignment: Alignment.topCenter,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: c.dangerSoft,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: c.danger),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.error_outline_rounded, size: 18, color: c.danger),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    message,
                    style: sans(
                      13.5,
                      weight: 600,
                      color: c.danger,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: onRetry,
                  child: Text(
                    retryLabel ?? const TP('Try again', 'Jaribu tena')(lang),
                    style: sans(13, weight: 700, color: c.danger),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState(this.message, {super.key, this.action});
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    // A quiet note, not a card. At 48px of vertical padding inside an outlined
    // box this took more room than the content it stood in for, and an empty
    // outline reads as a hole in the page rather than an explanation.
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        vertical: action == null ? 20 : 24,
        horizontal: 18,
      ),
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: BorderRadius.circular(KaziRadius.field),
      ),
      child: Column(
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: sans(13.5, weight: 500, color: c.ink2, height: 1.45),
          ),
          if (action != null) ...[const SizedBox(height: 14), action!],
        ],
      ),
    );
  }
}

/// Progress bar used for the reputation metrics on a worker profile.
class MeterRow extends StatelessWidget {
  const MeterRow({
    super.key,
    required this.label,
    required this.value,
    this.accent = false,
  });

  final String label;
  final double value;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final pct = (value.clamp(0, 1) * 100).round();
    return Padding(
      padding: const EdgeInsets.only(bottom: 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: sans(12.5, weight: 600, color: c.ink2),
                ),
              ),
              Text('$pct%', style: sans(12.5, weight: 800, color: c.ink)),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: value.clamp(0, 1).toDouble(),
              minHeight: 6,
              backgroundColor: c.surface2,
              valueColor: AlwaysStoppedAnimation(accent ? c.accent : c.brand),
            ),
          ),
        ],
      ),
    );
  }
}

class LoadingBlock extends StatefulWidget {
  const LoadingBlock({super.key, this.height = 120});
  final double height;

  @override
  State<LoadingBlock> createState() => _LoadingBlockState();
}

/// A block the shape of the content that is coming, with a highlight sweeping
/// across it.
///
/// It replaced a spinner in a box. A spinner says "something is happening
/// somewhere"; a shimmer the size of the card says "a card goes here", which
/// makes the wait feel shorter without being any shorter. Falls back to a
/// still block when the person has asked for reduced motion.
class _LoadingBlockState extends State<LoadingBlock>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final radius = BorderRadius.circular(18);

    if (context.reduceMotion) {
      return Container(
        height: widget.height,
        decoration: BoxDecoration(color: c.surface2, borderRadius: radius),
      );
    }

    return ClipRRect(
      borderRadius: radius,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Container(
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(
              // Sweep left to right, twice the width so the band travels
              // across rather than fading in place.
              begin: Alignment(-1 + 2 * _c.value * 2 - 1, 0),
              end: Alignment(2 * _c.value * 2, 0),
              colors: [c.surface2, c.surface3, c.surface2],
              stops: const [0.35, 0.5, 0.65],
            ),
          ),
        ),
      ),
    );
  }
}

/// Scales its child down a touch while a finger is on it.
///
/// The InkWell ripple inside the card is a Material idiom that reads oddly on
/// iOS; this adds the tactile part people expect on a phone, and it works the
/// same on both platforms. Kept separate from [KaziCard] so any surface can
/// take the same feedback.
class _PressDim extends StatefulWidget {
  const _PressDim({required this.child, required this.onTap});
  final Widget child;
  final VoidCallback onTap;

  @override
  State<_PressDim> createState() => _PressDimState();
}

class _PressDimState extends State<_PressDim> {
  bool _down = false;
  Offset? _origin;

  /// How far a finger may wander before the press is abandoned. A card in a
  /// list is pressed on the way to a scroll as often as on the way to a tap;
  /// past this it is a scroll, and the card should let go rather than stay
  /// sunk under a moving list.
  static const _slop = 10.0;

  void _set(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    if (context.reduceMotion) return widget.child;

    return Listener(
      // Listener rather than GestureDetector: the card's own InkWell owns the
      // tap, and a competing recogniser here would win the arena and swallow
      // it. This only watches the pointer.
      onPointerDown: (e) {
        _origin = e.position;
        _set(true); // on touch-down, never on release
      },
      onPointerMove: (e) {
        final origin = _origin;
        if (origin != null && (e.position - origin).distance > _slop) {
          _set(false);
        }
      },
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down ? 0.98 : 1,
        // In fast, out a touch slower: the press lands at once, the release
        // settles back without a bounce (nothing was thrown).
        duration: _down ? KaziMotion.fast : KaziMotion.base,
        curve: _down ? Curves.easeOut : KaziMotion.settle,
        child: widget.child,
      ),
    );
  }
}

/// Fades and lifts its child into place, offset by [index] so a list arrives
/// as a sequence rather than all at once.
///
/// The point is to show order — nearest worker first, newest job first — in the
/// moment the list appears. The stagger is capped because a long list would
/// otherwise leave the last rows arriving after the person has started reading.
class KaziReveal extends StatefulWidget {
  const KaziReveal({super.key, required this.child, this.index = 0});

  final Widget child;
  final int index;

  /// Beyond this the delay stops growing.
  static const maxStaggered = 6;

  @override
  State<KaziReveal> createState() => _KaziRevealState();
}

class _KaziRevealState extends State<KaziReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: KaziMotion.base,
  );
  Timer? _start;

  @override
  void initState() {
    super.initState();
    final steps = widget.index.clamp(0, KaziReveal.maxStaggered);
    if (steps == 0) {
      // The first item has nothing to wait for. Going through a zero-duration
      // timer would still cost it a frame before the controller starts.
      _c.forward();
      return;
    }
    _start = Timer(KaziMotion.stagger * steps, () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _start?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (context.reduceMotion) return widget.child;

    final eased = CurvedAnimation(parent: _c, curve: KaziMotion.enter);
    return FadeTransition(
      opacity: eased,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.06),
          end: Offset.zero,
        ).animate(eased),
        child: widget.child,
      ),
    );
  }
}

/// A money figure that counts to its new value instead of snapping to it.
///
/// Used for the number under negotiation. When the other side counters, the
/// figure is the whole point of the screen — watching it travel from the old
/// price to the new one says who moved and by how much, which a number that
/// simply changes between two frames does not.
class KaziAnimatedAmount extends StatelessWidget {
  const KaziAnimatedAmount({
    super.key,
    required this.amount,
    required this.style,
  });

  final int amount;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    if (context.reduceMotion) return Text(tsh(amount), style: style);

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: amount.toDouble(), end: amount.toDouble()),
      duration: KaziMotion.slow,
      curve: KaziMotion.standard,
      builder: (_, value, __) => Text(tsh(value), style: style),
    );
  }
}

/// A settings row: leading icon, label, optional value, trailing chevron.
///
/// Grouped rows read faster than a stack of separate cards, and give the screen
/// a single alignment to follow.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.icon,
    required this.label,
    this.value,
    this.trailing,
    this.onTap,
    this.last = false,
    this.tone,
  });

  final IconData icon;
  final String label;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool last;
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          border: last ? null : Border(bottom: BorderSide(color: c.line)),
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: (tone ?? c.brand).withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, size: 18, color: tone ?? c.brand),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: sans(14.5, weight: 600, color: c.ink)),
                  if (value != null) ...[
                    const SizedBox(height: 2),
                    Text(value!, style: sans(12.5, weight: 500, color: c.ink3)),
                  ],
                ],
              ),
            ),
            if (trailing != null)
              trailing!
            else if (onTap != null)
              Icon(Icons.chevron_right_rounded, size: 20, color: c.ink3),
          ],
        ),
      ),
    );
  }
}

/// Rounded container for a run of [SettingsRow]s.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, this.title, required this.children});

  final List<Widget> children;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 10),
            child: Text(
              title!.toUpperCase(),
              style: sans(
                11.5,
                weight: 800,
                color: c.ink3,
              ).copyWith(letterSpacing: 0.9),
            ),
          ),
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(KaziRadius.card),
            boxShadow: context.kaziShadow,
          ),
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(KaziRadius.card),
              border: Border.all(color: c.line),
            ),
            child: Column(children: children),
          ),
        ),
      ],
    );
  }
}

/// Compact pill segmented control. The Material default reads as a form widget;
/// this matches the rest of the product.
class KaziSegmented<T> extends StatelessWidget {
  const KaziSegmented({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.line),
      ),
      child: Row(
        children: [
          for (final (value, label) in options)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(value),
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: value == selected ? c.surface : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: value == selected
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.06),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: Text(
                    label,
                    style: sans(
                      13,
                      weight: 700,
                      color: value == selected ? c.ink : c.ink3,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
