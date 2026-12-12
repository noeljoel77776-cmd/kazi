import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/i18n.dart';
import '../core/theme.dart';
import '../data/api_client.dart';
import '../data/models.dart';
import '../state/providers.dart';
import 'common.dart';

/// The networks people in Tanzania pay with, by the name on their SIM.
const mobileNetworks = ['M-Pesa', 'Mixx by Yas', 'Airtel Money', 'HaloPesa'];

/// Asks for a mobile-money number and saves it. Returns true once saved.
///
/// Save stays disabled until the number is a real Tanzanian mobile number and
/// says why, instead of closing and silently saving nothing — which is what
/// made it look as if there were no way to save one at all.
Future<bool> showAddMobileMoney(BuildContext context) async {
  final saved = await showModalBottomSheet<bool>(
    // Over the whole app, so the tab bar never covers it.
    useRootNavigator: true,
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _AddSheet(),
  );
  return saved ?? false;
}

class _AddSheet extends ConsumerStatefulWidget {
  const _AddSheet();

  @override
  ConsumerState<_AddSheet> createState() => _AddSheetState();
}

class _AddSheetState extends ConsumerState<_AddSheet> {
  final _number = TextEditingController();
  String _network = mobileNetworks.first;
  bool _makeDefault = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  /// Nine digits after the country code, starting 6 or 7 — any of the forms
  /// people type: 0712…, 712…, +255712…, 255712….
  String? get _digits {
    var d = _number.text.replaceAll(RegExp(r'\D'), '');
    if (d.startsWith('255')) d = d.substring(3);
    if (d.startsWith('0')) d = d.substring(1);
    return RegExp(r'^[67]\d{8}$').hasMatch(d) ? d : null;
  }

  Future<void> _save() async {
    final digits = _digits;
    if (digits == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(apiProvider)
          .addPaymentMethod(digits, network: _network, isDefault: _makeDefault);
      ref.invalidate(paymentMethodsProvider);
      HapticFeedback.mediumImpact();
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final typed = _number.text.replaceAll(RegExp(r'\D'), '').isNotEmpty;
    final valid = _digits != null;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            const TP('Add mobile money', 'Ongeza pesa ya simu')(lang),
            style: display(22, weight: 700, color: c.ink),
          ),
          const SizedBox(height: 4),
          Text(
            const TP(
              'You confirm every payment on your phone with your PIN.',
              'Unathibitisha kila malipo kwenye simu yako kwa PIN.',
            )(lang),
            style: sans(13, color: c.ink2, height: 1.45),
          ),
          const SizedBox(height: 18),
          Text(
            const TP('Network', 'Mtandao')(lang),
            style: sans(13, weight: 700, color: c.ink),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final n in mobileNetworks)
                KaziChip(
                  label: n,
                  selected: _network == n,
                  onTap: () => setState(() => _network = n),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            const TP('Phone number', 'Namba ya simu')(lang),
            style: sans(13, weight: 700, color: c.ink),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('momo-number'),
            controller: _number,
            autofocus: true,
            keyboardType: TextInputType.phone,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[\d +]')),
              LengthLimitingTextInputFormatter(16),
            ],
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(),
            style: sans(16, weight: 700, color: c.ink),
            decoration: InputDecoration(
              prefixText: '+255  ',
              prefixStyle: sans(16, weight: 700, color: c.ink3),
              hintText: '712 345 678',
              errorText: typed && !valid
                  ? const TP(
                      'Enter a 9-digit mobile number, like 712 345 678',
                      'Weka namba ya simu yenye tarakimu 9, mfano 712 345 678',
                    )(lang)
                  : null,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            const TP(
              'Only the last three digits are kept on KAZI.',
              'Tarakimu tatu za mwisho pekee ndizo huhifadhiwa KAZI.',
            )(lang),
            style: sans(12, color: c.ink3),
          ),
          const SizedBox(height: 8),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _makeDefault,
            onChanged: (v) => setState(() => _makeDefault = v),
            title: Text(
              const TP('Use this by default', 'Tumia hii kwa kawaida')(lang),
              style: sans(14.5, weight: 700, color: c.ink),
            ),
          ),
          if (_error != null) ErrorNote(_error!),
          const SizedBox(height: 8),
          FilledButton(
            key: const Key('momo-save'),
            onPressed: valid && !_busy ? _save : null,
            child: _busy
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: Colors.white,
                    ),
                  )
                : Text(const TP('Save', 'Hifadhi')(lang)),
          ),
        ],
      ),
    );
  }
}

/// Make default or remove, for a saved method.
Future<void> showMobileMoneyActions(
  BuildContext context,
  WidgetRef ref,
  PaymentMethod m,
) async {
  final lang = ref.read(langProvider);
  final api = ref.read(apiProvider);
  final choice = await showModalBottomSheet<String>(
    // Over the whole app, so the tab bar never covers it.
    useRootNavigator: true,
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(
              '${m.label} ${m.maskedRef}',
              style: sans(16, weight: 800),
            ),
            subtitle: m.isDefault
                ? Text(const TP('Your default', 'Ya kawaida')(lang))
                : null,
          ),
          if (!m.isDefault)
            ListTile(
              leading: const Icon(Icons.check_circle_outline_rounded),
              title: Text(
                const TP('Use by default', 'Tumia kwa kawaida')(lang),
                style: sans(15, weight: 700),
              ),
              onTap: () => Navigator.pop(sheet, 'default'),
            ),
          ListTile(
            leading: Icon(
              Icons.delete_outline_rounded,
              color: sheet.kazi.danger,
            ),
            title: Text(
              const TP('Remove', 'Ondoa')(lang),
              style: sans(15, weight: 700, color: sheet.kazi.danger),
            ),
            onTap: () => Navigator.pop(sheet, 'remove'),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  try {
    if (choice == 'default') await api.makeDefaultPaymentMethod(m.id);
    if (choice == 'remove') await api.deletePaymentMethod(m.id);
    if (choice != null) ref.invalidate(paymentMethodsProvider);
  } on ApiException catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }
}
