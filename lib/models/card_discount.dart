class CardDiscount {
  final String id;
  final String cardName; // 카드 이름 (예: "신한카드 Deep Dream")
  final String stationBrand; // 적용 주유소 브랜드 코드, 'ALL' = 전체
  final double? perLiterDiscount; // 리터당 할인 (원)
  final double? percentDiscount; // 퍼센트 할인 (%)
  final double? monthlyLimitWon; // 월 최대 할인 한도 (원), null = 무제한
  final double? minFuelAmountWon; // 최소 주유 금액 조건 (원), null = 조건 없음

  const CardDiscount({
    required this.id,
    required this.cardName,
    this.stationBrand = 'ALL',
    this.perLiterDiscount,
    this.percentDiscount,
    this.monthlyLimitWon,
    this.minFuelAmountWon,
  }) : assert(
          perLiterDiscount != null || percentDiscount != null,
          '리터당 할인 또는 퍼센트 할인 중 하나는 입력해야 합니다.',
        );

  bool get isAllBrands => stationBrand == 'ALL';

  Map<String, dynamic> toJson() => {
        'id': id,
        'cardName': cardName,
        'stationBrand': stationBrand,
        'perLiterDiscount': perLiterDiscount,
        'percentDiscount': percentDiscount,
        'monthlyLimitWon': monthlyLimitWon,
        'minFuelAmountWon': minFuelAmountWon,
      };

  factory CardDiscount.fromJson(Map<String, dynamic> json) => CardDiscount(
        id: json['id'] as String,
        cardName: json['cardName'] as String,
        stationBrand: json['stationBrand'] as String? ?? 'ALL',
        perLiterDiscount: (json['perLiterDiscount'] as num?)?.toDouble(),
        percentDiscount: (json['percentDiscount'] as num?)?.toDouble(),
        monthlyLimitWon: (json['monthlyLimitWon'] as num?)?.toDouble(),
        minFuelAmountWon: (json['minFuelAmountWon'] as num?)?.toDouble(),
      );

  CardDiscount copyWith({
    String? id,
    String? cardName,
    String? stationBrand,
    double? perLiterDiscount,
    double? percentDiscount,
    double? monthlyLimitWon,
    double? minFuelAmountWon,
    bool clearPerLiter = false,
    bool clearPercent = false,
    bool clearMonthlyLimit = false,
    bool clearMinAmount = false,
  }) =>
      CardDiscount(
        id: id ?? this.id,
        cardName: cardName ?? this.cardName,
        stationBrand: stationBrand ?? this.stationBrand,
        perLiterDiscount: clearPerLiter ? null : (perLiterDiscount ?? this.perLiterDiscount),
        percentDiscount: clearPercent ? null : (percentDiscount ?? this.percentDiscount),
        monthlyLimitWon: clearMonthlyLimit ? null : (monthlyLimitWon ?? this.monthlyLimitWon),
        minFuelAmountWon: clearMinAmount ? null : (minFuelAmountWon ?? this.minFuelAmountWon),
      );
}
