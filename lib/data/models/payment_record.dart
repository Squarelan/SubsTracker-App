class PaymentRecord {
  const PaymentRecord({
    required this.id,
    required this.date,
    required this.amount,
    required this.currency,
    this.type = 'manual',
    this.note = '',
    this.periodStart,
    this.periodEnd,
  });

  final String id;
  final String date;
  final double amount;
  final String currency;
  final String type;
  final String note;
  final String? periodStart;
  final String? periodEnd;

  factory PaymentRecord.fromJson(Map<String, dynamic> json) {
    return PaymentRecord(
      id: json['id'] as String? ?? '',
      date: json['date'] as String? ?? '',
      amount: (json['amount'] as num?)?.toDouble() ?? 0,
      currency: (json['currency'] as String? ?? 'CNY').toUpperCase(),
      type: json['type'] as String? ?? 'manual',
      note: json['note'] as String? ?? '',
      periodStart: json['periodStart'] as String?,
      periodEnd: json['periodEnd'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'amount': amount,
        'currency': currency,
        'type': type,
        'note': note,
        if (periodStart != null) 'periodStart': periodStart,
        if (periodEnd != null) 'periodEnd': periodEnd,
      };
}
