class Order {
  const Order(this.data);
  final Map<String, dynamic> data;

  String get id => data['id'] as String;
  String get status => data['status'] as String;
  String text(String key) => data[key]?.toString() ?? '';
  num money(String key) => num.tryParse(text(key)) ?? 0;
}
