// الإجراءات المتاحة لكل دور على الطلب (الخادم يتحقق منها مرة أخرى)
const Map<String, List<(String, String)>> driverNextSteps = {
  'assigned': [('picked_up', 'تم الاستلام')],
  'picked_up': [('in_transit', 'قيد التوصيل'), ('returned', 'مرتجع')],
  'in_transit': [('delivered', 'تم التسليم'), ('returned', 'مرتجع')],
};

const _adminSteps = [
  ('picked_up', 'تم الاستلام'),
  ('in_transit', 'قيد التوصيل'),
  ('delivered', 'تم التسليم'),
  ('returned', 'مرتجع'),
  ('cancelled', 'إلغاء'),
];

List<(String, String)> stepsFor(String role, String status) {
  switch (role) {
    case 'driver':
      return driverNextSteps[status] ?? const [];
    case 'admin':
      return [
        for (final s in _adminSteps)
          if (s.$1 != status) s
      ];
    case 'merchant':
      return const ['pending', 'assigned'].contains(status)
          ? const [('cancelled', 'إلغاء الطلب')]
          : const [];
    default:
      return const [];
  }
}
