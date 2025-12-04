class Group {
  final String id;
  final String name;
  final String? description;
  final String? imageUrl;
  final String createdBy;
  final int workoutsPerWeek;
  final double fineAmount;
  final String paymentPeriod;
  final String weekStartDay;
  final String inviteCode;
  final DateTime createdAt;

  Group({
    required this.id,
    required this.name,
    this.description,
    this.imageUrl,
    required this.createdBy,
    required this.workoutsPerWeek,
    required this.fineAmount,
    required this.paymentPeriod,
    required this.weekStartDay,
    required this.inviteCode,
    required this.createdAt,
  });

  factory Group.fromJson(Map<String, dynamic> json) {
    return Group(
      id: json['id'],
      name: json['name'],
      description: json['description'],
      imageUrl: json['image_url'],
      createdBy: json['created_by'],
      workoutsPerWeek: json['workouts_per_week'],
      fineAmount: (json['fine_amount'] as num).toDouble(),
      paymentPeriod: json['payment_period'],
      weekStartDay: json['week_start_day'] ?? 'Monday',
      inviteCode: json['invite_code'],
      createdAt: DateTime.parse(json['created_at']),
    );
  }
}
