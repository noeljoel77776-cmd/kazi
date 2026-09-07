import 'package:intl/intl.dart';

final _grouped = NumberFormat('#,##0', 'en_US');

/// Tanzanian Shillings, always grouped and never with decimals.
String tsh(num amount) => 'TSh ${_grouped.format(amount.round())}';

String amountOnly(num amount) => _grouped.format(amount.round());

String shortDate(DateTime d) => DateFormat('d MMM').format(d);

String timeOfDay(DateTime d) => DateFormat('HH:mm').format(d);

/// The platform's commission on a completed job.
const platformFeeRate = 0.08;

int platformFee(int amount) => (amount * platformFeeRate).round();
