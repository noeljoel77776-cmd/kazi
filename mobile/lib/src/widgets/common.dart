import 'package:flutter/material.dart';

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
  Widget build(BuildContext context) {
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
class Avatar extends StatelessWidget {
  const Avatar(this.initials, {super.key, this.tone = false, this.size = 46});

  final String initials;
  final bool tone;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tone ? c.brandSoft : c.surface2,
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Text(
        initials,
        style: display(size * 0.33, weight: 800, color: tone ? c.brand : c.ink2),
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
    return Icon(Icons.verified_rounded, size: size + 2, color: context.kazi.brand);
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
        Text(rating.toStringAsFixed(2), style: sans(12, weight: 600, color: c.ink2)),
      ],
    );
  }
}

/// Pill used for statuses and short labels.
class KaziPill extends StatelessWidget {
  const KaziPill(this.label, {super.key, this.tone = PillTone.brand, this.icon});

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
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 12, color: fg), const SizedBox(width: 5)],
          Text(label, style: sans(11.5, weight: 700, color: fg)),
        ],
      ),
    );
  }
}

enum PillTone { brand, accent, success, danger }

/// Selectable choice chip used for filters.
class KaziChip extends StatelessWidget {
  const KaziChip({super.key, required this.label, required this.selected, required this.onTap});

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
    return GestureDetector(
      // Opaque so the padding that lifts the tap target to 46px is tappable
      // too, not just the pill itself.
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(right: 8, top: 3, bottom: 3),
        child: Container(
          height: _height,
          constraints: const BoxConstraints(minWidth: _minWidth),
          alignment: Alignment.center,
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
          child: Text(
            label,
            style: sans(13.5, weight: 700, color: selected ? c.bg : c.ink2),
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
            child: Text(title, style: display(19, weight: 700, color: context.kazi.ink)),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

class ErrorNote extends StatelessWidget {
  const ErrorNote(this.message, {super.key, this.onRetry, this.retryLabel});

  final String message;
  final VoidCallback? onRetry;
  final String? retryLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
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
                    style: sans(13.5, weight: 600, color: c.danger, height: 1.4),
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
                    retryLabel ?? 'Try again',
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
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.line, style: BorderStyle.solid),
      ),
      child: Column(
        children: [
          Text(message, textAlign: TextAlign.center, style: sans(14, weight: 600, color: c.ink2)),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    );
  }
}

/// Progress bar used for the reputation metrics on a worker profile.
class MeterRow extends StatelessWidget {
  const MeterRow({super.key, required this.label, required this.value, this.accent = false});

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
              Expanded(child: Text(label, style: sans(12.5, weight: 600, color: c.ink2))),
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

class LoadingBlock extends StatelessWidget {
  const LoadingBlock({super.key, this.height = 120});
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: context.kazi.surface2,
        borderRadius: BorderRadius.circular(18),
      ),
      child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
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
              style: sans(11.5, weight: 800, color: c.ink3).copyWith(letterSpacing: 0.9),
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
