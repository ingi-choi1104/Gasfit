import 'dart:math';
import '../models/gas_station.dart';
import '../models/card_discount.dart';
import '../models/fuel_type.dart';
import '../models/user_settings.dart';

class OptimizationResult {
  final GasStation station;
  final double pricePerLiter;
  final double discountPerLiter;
  final double effectivePricePerLiter;
  final double liters;
  final double fuelCostWon;
  final double travelDistanceKm; // 편도 거리
  final int? detourMinutes;     // 우회 소요 시간 (분, 경로 모드 전용)
  final double roundTripCostWon; // 왕복 이동 기름값
  final double totalCostWon;
  final double? savingsWon;   // 리터 모드: 원 절약액
  final double? extraLiters;  // 금액 모드: 최하위 대비 추가 리터
  final CardDiscount? appliedDiscount;
  final bool isBestValue;
  final bool isAmountMode; // 금액 기준 계산 여부

  const OptimizationResult({
    required this.station,
    required this.pricePerLiter,
    required this.discountPerLiter,
    required this.effectivePricePerLiter,
    required this.liters,
    required this.fuelCostWon,
    required this.travelDistanceKm,
    this.detourMinutes,
    required this.roundTripCostWon,
    required this.totalCostWon,
    this.savingsWon,
    this.extraLiters,
    this.appliedDiscount,
    this.isBestValue = false,
    this.isAmountMode = false,
  });

  Map<String, dynamic> toJson() => {
        'station': station.toCacheJson(),
        'pricePerLiter': pricePerLiter,
        'discountPerLiter': discountPerLiter,
        'effectivePricePerLiter': effectivePricePerLiter,
        'liters': liters,
        'fuelCostWon': fuelCostWon,
        'travelDistanceKm': travelDistanceKm,
        'detourMinutes': detourMinutes,
        'roundTripCostWon': roundTripCostWon,
        'totalCostWon': totalCostWon,
        'savingsWon': savingsWon,
        'extraLiters': extraLiters,
        'appliedDiscount': appliedDiscount?.toJson(),
        'isBestValue': isBestValue,
        'isAmountMode': isAmountMode,
      };

  factory OptimizationResult.fromJson(Map<String, dynamic> json) {
    final station = GasStation.fromCacheJson(json['station'] as Map<String, dynamic>);
    // 캐시된 계산 필드 복원
    station.distanceKm = (json['travelDistanceKm'] as num).toDouble();
    station.effectivePricePerLiter = (json['effectivePricePerLiter'] as num).toDouble();
    station.travelCostWon = (json['roundTripCostWon'] as num).toDouble();
    station.totalCostWon = (json['totalCostWon'] as num).toDouble();
    station.appliedDiscount = json['appliedDiscount'] != null
        ? CardDiscount.fromJson(json['appliedDiscount'] as Map<String, dynamic>)
        : null;

    return OptimizationResult(
      station: station,
      pricePerLiter: (json['pricePerLiter'] as num).toDouble(),
      discountPerLiter: (json['discountPerLiter'] as num).toDouble(),
      effectivePricePerLiter: (json['effectivePricePerLiter'] as num).toDouble(),
      liters: (json['liters'] as num).toDouble(),
      fuelCostWon: (json['fuelCostWon'] as num).toDouble(),
      travelDistanceKm: (json['travelDistanceKm'] as num).toDouble(),
      detourMinutes: json['detourMinutes'] as int?,
      roundTripCostWon: (json['roundTripCostWon'] as num).toDouble(),
      totalCostWon: (json['totalCostWon'] as num).toDouble(),
      savingsWon: (json['savingsWon'] as num?)?.toDouble(),
      extraLiters: (json['extraLiters'] as num?)?.toDouble(),
      appliedDiscount: json['appliedDiscount'] != null
          ? CardDiscount.fromJson(json['appliedDiscount'] as Map<String, dynamic>)
          : null,
      isBestValue: json['isBestValue'] as bool? ?? false,
      isAmountMode: json['isAmountMode'] as bool? ?? false,
    );
  }
}

class Calculator {
  /// 두 좌표 간 거리 계산 (Haversine formula, km)
  static double distanceKm(
    double lat1, double lng1, double lat2, double lng2,
  ) {
    const R = 6371.0;
    final dLat = _toRad(lat2 - lat1);
    final dLng = _toRad(lng2 - lng1);
    final a = sin(dLat / 2) * sin(dLat / 2) +
        cos(_toRad(lat1)) * cos(_toRad(lat2)) * sin(dLng / 2) * sin(dLng / 2);
    return R * 2 * atan2(sqrt(a), sqrt(1 - a));
  }

  static double _toRad(double deg) => deg * pi / 180;

  /// 카드 할인 리터당 금액 계산
  static double getDiscountPerLiter({
    required CardDiscount discount,
    required GasStation station,
    required double pricePerLiter,
    required double liters,
  }) {
    // 브랜드 확인
    if (!discount.isAllBrands && discount.stationBrand != station.brandCode) {
      return 0;
    }

    // 최소 주유 금액 조건
    if (discount.minFuelAmountWon != null &&
        pricePerLiter * liters < discount.minFuelAmountWon!) {
      return 0;
    }

    double discountPerLiter = 0;
    if (discount.perLiterDiscount != null) {
      discountPerLiter = discount.perLiterDiscount!;
    } else if (discount.percentDiscount != null) {
      discountPerLiter = pricePerLiter * discount.percentDiscount! / 100;
    }

    // 월 한도 적용
    if (discount.monthlyLimitWon != null && liters > 0) {
      final maxPerLiter = discount.monthlyLimitWon! / liters;
      discountPerLiter = min(discountPerLiter, maxPerLiter);
    }

    return discountPerLiter;
  }

  /// 최적 카드 할인 찾기 (여러 카드 중 가장 할인 큰 것)
  static ({CardDiscount? discount, double perLiter}) bestDiscount({
    required List<CardDiscount> discounts,
    required GasStation station,
    required double pricePerLiter,
    required double liters,
  }) {
    CardDiscount? bestCard;
    double bestPerLiter = 0;

    for (final d in discounts) {
      final perLiter = getDiscountPerLiter(
        discount: d,
        station: station,
        pricePerLiter: pricePerLiter,
        liters: liters,
      );
      if (perLiter > bestPerLiter) {
        bestPerLiter = perLiter;
        bestCard = d;
      }
    }

    return (discount: bestCard, perLiter: bestPerLiter);
  }

  /// 주유소 목록 최적화 계산
  /// [currentLat], [currentLng]: 현재 위치
  /// [avgFuelPrice]: 이동 비용 계산에 쓸 연료 단가 (보통 시내 평균가)
  static List<OptimizationResult> optimize({
    required List<GasStation> stations,
    required double currentLat,
    required double currentLng,
    required FuelType fuelType,
    required UserSettings settings,
    double? avgFuelPrice,
  }) {
    final results = <OptimizationResult>[];

    final amountMode = !settings.fillByLiters;

    for (final station in stations) {
      final price = station.priceFor(fuelType);
      if (price == null || price <= 0) continue;

      final distance = distanceKm(
        currentLat, currentLng,
        station.latitude, station.longitude,
      );

      // 왕복 이동 비용
      final travelPrice = avgFuelPrice ?? price;
      final roundTripCost =
          (distance * 2 / settings.fuelEfficiency) * travelPrice;

      // 할인 계산 (1차 리터 추정: 금액 모드는 예산/가격으로 추정)
      final roughLiters = amountMode
          ? max(0.0, settings.plannedAmountWon - roundTripCost) / price
          : settings.plannedLiters;
      if (roughLiters <= 0) continue;

      final best = bestDiscount(
        discounts: settings.discounts,
        station: station,
        pricePerLiter: price,
        liters: roughLiters,
      );
      final effectivePrice = max(0.0, price - best.perLiter);

      double liters;
      double fuelCost;
      double totalCost;

      if (amountMode) {
        // 금액 모드: 예산 - 이동비 = 연료 구매 가능 금액 → 리터 계산
        final availableForFuel = settings.plannedAmountWon - roundTripCost;
        if (availableForFuel <= 0) continue;
        liters = availableForFuel / effectivePrice;
        fuelCost = availableForFuel;
        totalCost = settings.plannedAmountWon; // 항상 동일한 지출
      } else {
        liters = settings.plannedLiters;
        fuelCost = effectivePrice * liters;
        totalCost = fuelCost + roundTripCost;
      }

      station.distanceKm = distance;
      station.effectivePricePerLiter = effectivePrice;
      station.travelCostWon = roundTripCost;
      station.totalCostWon = totalCost;
      station.appliedDiscount = best.discount;

      results.add(OptimizationResult(
        station: station,
        pricePerLiter: price,
        discountPerLiter: best.perLiter,
        effectivePricePerLiter: effectivePrice,
        liters: liters,
        fuelCostWon: fuelCost,
        travelDistanceKm: distance,
        roundTripCostWon: roundTripCost,
        totalCostWon: totalCost,
        appliedDiscount: best.discount,
        isAmountMode: amountMode,
      ));
    }

    // 정렬: 리터 모드 → 총비용 오름차순 / 금액 모드 → 리터 내림차순
    if (amountMode) {
      results.sort((a, b) => b.liters.compareTo(a.liters));
    } else {
      results.sort((a, b) => a.totalCostWon.compareTo(b.totalCostWon));
    }

    if (results.isNotEmpty) {
      if (amountMode) {
        // 금액 모드: 최하위(가장 적은 리터) 대비 추가 리터
        final baselineLiters = results.last.liters;
        return results.asMap().entries.map((e) {
          final r = e.value;
          return OptimizationResult(
            station: r.station,
            pricePerLiter: r.pricePerLiter,
            discountPerLiter: r.discountPerLiter,
            effectivePricePerLiter: r.effectivePricePerLiter,
            liters: r.liters,
            fuelCostWon: r.fuelCostWon,
            travelDistanceKm: r.travelDistanceKm,
            roundTripCostWon: r.roundTripCostWon,
            totalCostWon: r.totalCostWon,
            extraLiters: r.liters - baselineLiters,
            appliedDiscount: r.appliedDiscount,
            isBestValue: e.key == 0,
            isAmountMode: true,
          );
        }).toList();
      } else {
        // 리터 모드: 최하위(가장 비싼 곳) 대비 절감액
        final baseline = results.last.totalCostWon;
        return results.asMap().entries.map((e) {
          final r = e.value;
          return OptimizationResult(
            station: r.station,
            pricePerLiter: r.pricePerLiter,
            discountPerLiter: r.discountPerLiter,
            effectivePricePerLiter: r.effectivePricePerLiter,
            liters: r.liters,
            fuelCostWon: r.fuelCostWon,
            travelDistanceKm: r.travelDistanceKm,
            roundTripCostWon: r.roundTripCostWon,
            totalCostWon: r.totalCostWon,
            savingsWon: baseline - r.totalCostWon,
            appliedDiscount: r.appliedDiscount,
            isBestValue: e.key == 0,
          );
        }).toList();
      }
    }

    return results;
  }

  /// 경로 기반 최적화: 경유지 포함 비용 계산
  /// [detourKm]: 경로에서 주유소까지 추가 이동 거리 (편도)
  static OptimizationResult optimizeForRoute({
    required GasStation station,
    required double fuelType,
    required double detourKm,
    required UserSettings settings,
    double? avgFuelPrice,
  }) {
    final price = fuelType;
    final amountMode = !settings.fillByLiters;

    final travelPrice = avgFuelPrice ?? price;
    final detourCost = (detourKm * 2 / settings.fuelEfficiency) * travelPrice;

    // 할인 계산 (1차 리터 추정)
    final roughLiters = amountMode
        ? max(0.0, settings.plannedAmountWon - detourCost) / price
        : settings.plannedLiters;

    final best = bestDiscount(
      discounts: settings.discounts,
      station: station,
      pricePerLiter: price,
      liters: roughLiters,
    );
    final effectivePrice = max(0.0, price - best.perLiter);

    double liters;
    double fuelCost;
    double totalCost;

    if (amountMode) {
      // 금액 모드: 예산 - 이동비 = 연료 구매 가능 금액 → 리터
      final availableForFuel = settings.plannedAmountWon - detourCost;
      if (availableForFuel <= 0) {
        liters = 0;
        fuelCost = 0;
      } else {
        liters = availableForFuel / effectivePrice;
        fuelCost = availableForFuel;
      }
      totalCost = settings.plannedAmountWon;
    } else {
      liters = settings.plannedLiters;
      fuelCost = effectivePrice * liters;
      totalCost = fuelCost + detourCost;
    }

    return OptimizationResult(
      station: station,
      pricePerLiter: price,
      discountPerLiter: best.perLiter,
      effectivePricePerLiter: effectivePrice,
      liters: liters,
      fuelCostWon: fuelCost,
      travelDistanceKm: detourKm,
      roundTripCostWon: detourCost,
      totalCostWon: totalCost,
      appliedDiscount: best.discount,
      isAmountMode: amountMode,
    );
  }

  /// 경로 상의 한 점과 주유소 간의 최소 거리 계산 (경로 이탈 거리)
  static double detourFromRoute({
    required List<({double lat, double lng})> routePoints,
    required double stationLat,
    required double stationLng,
  }) {
    double minDist = double.infinity;
    for (final p in routePoints) {
      final d = distanceKm(p.lat, p.lng, stationLat, stationLng);
      if (d < minDist) minDist = d;
    }
    return minDist;
  }
}
