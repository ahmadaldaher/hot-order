// الإجراءات المتاحة لكل دور على الطلب (تطابق قواعد قاعدة البيانات)
const Map<String, List<(String, String)>> driverNextSteps = {
  'assigned': [('picked_up', 'تم الاستلام'), ('cancelled', 'إلغاء')],
  'picked_up': [
    ('in_transit', 'قيد التوصيل'),
    ('returned', 'مرتجع'),
    ('cancelled', 'إلغاء')
  ],
  'in_transit': [
    ('delivered', 'تم التسليم'),
    ('returned', 'مرتجع'),
    ('cancelled', 'إلغاء')
  ],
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
