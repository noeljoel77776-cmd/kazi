import 'package:intl/intl.dart';

import 'i18n.dart';

final _grouped = NumberFormat('#,##0', 'en_US');

/// Tanzanian Shillings, always grouped and never with decimals.
String tsh(num amount) => 'TSh ${_grouped.format(amount.round())}';

String amountOnly(num amount) => _grouped.format(amount.round());

String shortDate(DateTime d) => DateFormat('d MMM').format(d);

String timeOfDay(DateTime d) => DateFormat('HH:mm').format(d);

const _monthsSw = [
  'Jan',
  'Feb',
  'Mac',
  'Apr',
  'Mei',
  'Jun',
  'Jul',
  'Ago',
  'Sep',
  'Okt',
  'Nov',
  'Des',
];

/// "Sep 2026" / "Sep 2026" in Swahili month names — for "member since".
String monthYear(DateTime d, Lang lang) => lang == Lang.sw
    ? '${_monthsSw[d.month - 1]} ${d.year}'
    : DateFormat('MMM y').format(d);

/// The platform's commission on a completed job.
const platformFeeRate = 0.08;

int platformFee(int amount) => (amount * platformFeeRate).round();
