import 'package:flutter/material.dart';

/// Maps the catalogue slug to a Material icon so the mobile client stays
/// independent of the SVG paths the web app uses.
IconData serviceIcon(String slug) => switch (slug) {
  'gardening' => Icons.grass_rounded,
  'cleaning' => Icons.cleaning_services_rounded,
  'carpentry' => Icons.handyman_rounded,
  'plumbing' => Icons.plumbing_rounded,
  'electrical' => Icons.electrical_services_rounded,
  'painting' => Icons.format_paint_rounded,
  'moving' => Icons.local_shipping_rounded,
  'furniture-assembly' => Icons.chair_rounded,
  'landscaping' => Icons.park_rounded,
  'construction-assistance' => Icons.construction_rounded,
  'appliance-repair' => Icons.kitchen_rounded,
  'car-washing' => Icons.local_car_wash_rounded,
  'handyman' => Icons.build_rounded,
  'general-labor' => Icons.groups_rounded,
  _ => Icons.more_horiz_rounded,
};
