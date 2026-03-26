import 'fuel_type.dart';
import 'card_discount.dart';

enum NaviApp {
  tmap('T맵'),
  kakao('카카오내비'),
  naver('네이버지도');

  final String label;
  const NaviApp(this.label);
}

class UserSettings {
  final double fuelEfficiency; // 연비 (km/L)
  final FuelType preferredFuel; // 선호 연료 종류
  final List<CardDiscount> discounts; // 카드 할인 목록
  final int searchRadiusKm;
  final double plannedLiters; // 주유 예정량 (리터)
  final bool fillByLiters; // true = 리터, false = 금액
  final double plannedAmountWon; // 주유 예정 금액 (원)
  final NaviApp preferredNavi; // 선호 네비
  final Set<String> selectedBrands; // 선택된 브랜드 코드 (빈 Set = 전체)

  const UserSettings({
    this.fuelEfficiency = 12.0,
    this.preferredFuel = FuelType.gasoline,
    this.discounts = const [],
    this.searchRadiusKm = 10,
    this.plannedLiters = 30.0,
    this.fillByLiters = true,
    this.plannedAmountWon = 50000.0,
    this.preferredNavi = NaviApp.tmap,
    this.selectedBrands = const {},
  });

  double litersFor(double pricePerLiter) {
    if (fillByLiters) return plannedLiters;
    if (pricePerLiter <= 0) return 0;
    return plannedAmountWon / pricePerLiter;
  }

  UserSettings copyWith({
    double? fuelEfficiency,
    FuelType? preferredFuel,
    List<CardDiscount>? discounts,
    int? searchRadiusKm,
    double? plannedLiters,
    bool? fillByLiters,
    double? plannedAmountWon,
    NaviApp? preferredNavi,
    Set<String>? selectedBrands,
  }) =>
      UserSettings(
        fuelEfficiency: fuelEfficiency ?? this.fuelEfficiency,
        preferredFuel: preferredFuel ?? this.preferredFuel,
        discounts: discounts ?? this.discounts,
        searchRadiusKm: searchRadiusKm ?? this.searchRadiusKm,
        plannedLiters: plannedLiters ?? this.plannedLiters,
        fillByLiters: fillByLiters ?? this.fillByLiters,
        plannedAmountWon: plannedAmountWon ?? this.plannedAmountWon,
        preferredNavi: preferredNavi ?? this.preferredNavi,
        selectedBrands: selectedBrands ?? this.selectedBrands,
      );

  Map<String, dynamic> toJson() => {
        'fuelEfficiency': fuelEfficiency,
        'preferredFuel': preferredFuel.index,
        'discounts': discounts.map((d) => d.toJson()).toList(),
        'searchRadiusKm': searchRadiusKm,
        'plannedLiters': plannedLiters,
        'fillByLiters': fillByLiters,
        'plannedAmountWon': plannedAmountWon,
        'preferredNavi': preferredNavi.index,
        'selectedBrands': selectedBrands.toList(),
      };

  factory UserSettings.fromJson(Map<String, dynamic> json) => UserSettings(
        fuelEfficiency: (json['fuelEfficiency'] as num?)?.toDouble() ?? 12.0,
        preferredFuel: FuelType.values[(json['preferredFuel'] as int?) ?? 0],
        discounts: ((json['discounts'] as List<dynamic>?) ?? [])
            .map((d) => CardDiscount.fromJson(d as Map<String, dynamic>))
            .toList(),
        searchRadiusKm: (json['searchRadiusKm'] as int?) ?? 10,
        plannedLiters: (json['plannedLiters'] as num?)?.toDouble() ?? 30.0,
        fillByLiters: (json['fillByLiters'] as bool?) ?? true,
        plannedAmountWon: (json['plannedAmountWon'] as num?)?.toDouble() ?? 50000.0,
        preferredNavi: NaviApp.values[
            ((json['preferredNavi'] as int?) ?? 0).clamp(0, NaviApp.values.length - 1)],
        selectedBrands: ((json['selectedBrands'] as List<dynamic>?) ?? [])
            .map((e) => e as String)
            .toSet(),
      );
}
