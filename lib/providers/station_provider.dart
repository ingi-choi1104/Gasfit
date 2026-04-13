import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import '../models/user_settings.dart';
import '../services/opinet_service.dart';
import '../services/maps_service.dart';
import '../services/location_service.dart';
import '../utils/calculator.dart';

enum LoadState { idle, loading, success, error }
enum NearbySortMode { optimal, lowestPrice }

class StationProvider extends ChangeNotifier {
  final OpinetService _opinet = OpinetService();
  final MapsService _maps = MapsService();

  // 현재 위치
  Position? _currentPosition;
  Position? get currentPosition => _currentPosition;

  // 정렬 모드
  NearbySortMode _nearbySortMode = NearbySortMode.optimal;
  NearbySortMode get nearbySortMode => _nearbySortMode;
  // 정렬 전 원본 결과 (재정렬용)
  List<OptimizationResult> _nearbyRawResults = [];

  // 마지막으로 데이터를 가져온 위치 (500m 이동 감지용)
  Position? _lastFetchPosition;

  /// 현재 위치에서 마지막 데이터 수집 위치까지 500m 이상이면 true
  bool needsRefetch(Position current) {
    if (_lastFetchPosition == null || _nearbyResults.isEmpty) return false;
    final dist = Geolocator.distanceBetween(
      _lastFetchPosition!.latitude,
      _lastFetchPosition!.longitude,
      current.latitude,
      current.longitude,
    );
    return dist >= 500;
  }

  /// 위치만 업데이트 (검색 트리거 없이)
  void updateCurrentPosition(Position pos) {
    _currentPosition = pos;
  }

  // 주변 주유소 탐색
  LoadState _nearbyState = LoadState.idle;
  List<OptimizationResult> _nearbyResults = [];
  String? _nearbyError;

  LoadState get nearbyState => _nearbyState;
  List<OptimizationResult> get nearbyResults => _nearbyResults;
  String? get nearbyError => _nearbyError;

  // 경로 탐색
  LoadState _routeState = LoadState.idle;
  List<OptimizationResult> _routeResults = [];
  RouteInfo? _routeInfo;
  LatLng? _destination;
  String? _routeError;
  int _detourLimitKm = 10;
  int _searchGeneration = 0;

  LoadState get routeState => _routeState;
  List<OptimizationResult> get routeResults => _routeResults;
  RouteInfo? get routeInfo => _routeInfo;
  LatLng? get destination => _destination;
  String? get routeError => _routeError;
  int get detourLimitKm => _detourLimitKm;

  /// 현재 위치 갱신
  Future<bool> refreshLocation() async {
    final pos = await LocationService.getCurrentPosition();
    if (pos == null) return false;
    _currentPosition = pos;
    notifyListeners();
    return true;
  }

  /// 주변 주유소 검색 및 최적화 (DB 기반, API 갱신은 자동)
  Future<void> searchNearby(UserSettings settings) async {
    if (_currentPosition == null) {
      final ok = await refreshLocation();
      if (!ok) {
        _nearbyState = LoadState.error;
        _nearbyError = '위치 정보를 가져올 수 없습니다.\n앱 설정에서 위치 권한을 허용해주세요.';
        notifyListeners();
        return;
      }
    }

    _nearbyState = LoadState.loading;
    _nearbyError = null;
    notifyListeners();

    try {
      final stations = await _opinet.fetchNearbyStations(
        latitude: _currentPosition!.latitude,
        longitude: _currentPosition!.longitude,
        fuelType: settings.preferredFuel,
      );

      // 브랜드 필터 적용
      if (settings.selectedBrands.isNotEmpty) {
        stations.removeWhere((s) => !settings.selectedBrands.contains(s.brandCode));
      }

      if (stations.isEmpty) {
        _nearbyState = LoadState.success;
        _nearbyResults = [];
        notifyListeners();
        return;
      }

      // 평균 유가 (이동 비용 계산용)
      final prices = stations
          .map((s) => s.priceFor(settings.preferredFuel) ?? 0.0)
          .where((p) => p > 0);
      final avgPrice =
          prices.isEmpty ? 1700.0 : prices.reduce((a, b) => a + b) / prices.length;

      _nearbyRawResults = Calculator.optimize(
        stations: stations,
        currentLat: _currentPosition!.latitude,
        currentLng: _currentPosition!.longitude,
        fuelType: settings.preferredFuel,
        settings: settings,
        avgFuelPrice: avgPrice,
      );
      _nearbyResults = _applySortMode(_nearbyRawResults);

      _lastFetchPosition = _currentPosition;
      _nearbyState = LoadState.success;
    } catch (e) {
      _nearbyState = LoadState.error;
      _nearbyError = e.toString().replaceFirst('Exception: ', '');
    }

    notifyListeners();
  }

  /// 정렬 모드 변경 → 기존 결과 재정렬
  void setNearbySortMode(NearbySortMode mode) {
    if (_nearbySortMode == mode) return;
    _nearbySortMode = mode;
    if (_nearbyRawResults.isNotEmpty) {
      _nearbyResults = _applySortMode(_nearbyRawResults);
    }
    notifyListeners();
  }

  /// 정렬 모드에 따라 결과 재정렬 + isBestValue/savings 재계산
  List<OptimizationResult> _applySortMode(List<OptimizationResult> raw) {
    if (raw.isEmpty) return raw;
    final sorted = List<OptimizationResult>.from(raw);
    final amountMode = sorted.first.isAmountMode;

    if (_nearbySortMode == NearbySortMode.lowestPrice) {
      // 최저가 정렬: 실질 단가 오름차순 (이동비 무시)
      sorted.sort((a, b) => a.effectivePricePerLiter.compareTo(b.effectivePricePerLiter));
    } else {
      // 최적화 정렬: 기존 로직
      if (amountMode) {
        sorted.sort((a, b) => b.liters.compareTo(a.liters));
      } else {
        sorted.sort((a, b) => a.totalCostWon.compareTo(b.totalCostWon));
      }
    }

    // isBestValue / savings / extraLiters 재계산
    if (amountMode) {
      final baselineLiters = sorted.last.liters;
      return sorted.asMap().entries.map((e) {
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
      final baseline = sorted.last.totalCostWon;
      return sorted.asMap().entries.map((e) {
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

  /// 경로 기반 주유소 검색
  /// [onRouteObtained]: Step 2(경로 조회) 성공 직후 호출되는 콜백 — 광고 표시 등에 활용
  /// [originLatLng]: 출발지 좌표 (null이면 현재 위치 사용)
  /// [destLatLng]: 도착지 좌표 (null이면 destinationAddress를 geocode)
  Future<void> searchAlongRoute({
    required String destinationAddress,
    required UserSettings settings,
    required int detourLimitKm,
    LatLng? originLatLng,
    LatLng? destLatLng,
    Future<void> Function()? onRouteObtained,
  }) async {
    if (originLatLng == null && _currentPosition == null) {
      final ok = await refreshLocation();
      if (!ok) {
        _routeState = LoadState.error;
        _routeError = '위치 정보를 가져올 수 없습니다.';
        notifyListeners();
        return;
      }
    }

    final gen = ++_searchGeneration;
    _routeState = LoadState.loading;
    _routeError = null;
    _detourLimitKm = detourLimitKm;
    notifyListeners();

    try {
      // 목적지 주소 → 좌표
      if (destLatLng == null) {
        destLatLng = await _maps.geocode(destinationAddress);
      }
      if (destLatLng == null) {
        _routeState = LoadState.error;
        _routeError = '목적지 주소를 찾을 수 없습니다.';
        notifyListeners();
        return;
      }
      _destination = destLatLng;

      if (gen != _searchGeneration) return;

      // 경로 조회 (30초 타임아웃)
      final origin = originLatLng ??
          LatLng(_currentPosition!.latitude, _currentPosition!.longitude);
      debugPrint('[Route] 출발지: ${origin.latitude}, ${origin.longitude} (${originLatLng != null ? "지정" : "현재위치"})');
      final routeInfo = await _maps.getRoute(
          origin: origin, destination: destLatLng)
          .timeout(const Duration(seconds: 30),
              onTimeout: () => throw TimeoutException('경로 조회 타임아웃'));

      if (routeInfo == null) {
        _routeState = LoadState.error;
        _routeError = '오늘은 저희 어플이 제공할 수 있는 서비스가 끝났습니다. 죄송합니다.';
        notifyListeners();
        return;
      }
      _routeInfo = routeInfo;

      // Step 2 완료 — 광고 등 콜백 실행 후 이어서 진행
      if (onRouteObtained != null) await onRouteObtained();

      if (gen != _searchGeneration) return;

      // 경로 상 주유소 조회
      final routePts = routeInfo.polylinePoints
          .map((p) => (lat: p.latitude, lng: p.longitude))
          .toList();

      final stations = await _opinet.fetchStationsAlongRoute(
        routePoints: routePts,
        corridorKm: detourLimitKm,
        fuelType: settings.preferredFuel,
      );

      // 브랜드 필터 적용
      if (settings.selectedBrands.isNotEmpty) {
        stations.removeWhere((s) => !settings.selectedBrands.contains(s.brandCode));
      }

      // 평균 유가
      final prices = stations
          .map((s) => s.priceFor(settings.preferredFuel) ?? 0.0)
          .where((p) => p > 0);
      final avgPrice =
          prices.isEmpty ? 1700.0 : prices.reduce((a, b) => a + b) / prices.length;

      // 1단계: 직선 거리 2.5km 이내 + 유효 가격 필터
      final nearbyStations = stations.where((s) {
        if ((s.priceFor(settings.preferredFuel) ?? 0) <= 0) return false;
        return _maps.geometricDetourKm(
              routePoints: routeInfo.polylinePoints,
              stationLat: s.latitude,
              stationLng: s.longitude,
            ) <= 5.0;
      }).toList();

      // 2단계: 할인 적용 실질 가격 + 우회 이동 비용 기준으로 총비용 추정 → 최저 10개만 Tmap 호출
      nearbyStations.sort((a, b) {
        final pa = a.priceFor(settings.preferredFuel) ?? double.infinity;
        final pb = b.priceFor(settings.preferredFuel) ?? double.infinity;

        final litersA = settings.litersFor(pa);
        final litersB = settings.litersFor(pb);
        final discA = Calculator.bestDiscount(
          discounts: settings.discounts,
          station: a,
          pricePerLiter: pa,
          liters: litersA,
        );
        final discB = Calculator.bestDiscount(
          discounts: settings.discounts,
          station: b,
          pricePerLiter: pb,
          liters: litersB,
        );
        final effectiveA = pa - discA.perLiter;
        final effectiveB = pb - discB.perLiter;

        // 기하학적 우회 거리로 왕복 이동 비용 추정
        final detourA = _maps.geometricDetourKm(
          routePoints: routeInfo.polylinePoints,
          stationLat: a.latitude,
          stationLng: a.longitude,
        );
        final detourB = _maps.geometricDetourKm(
          routePoints: routeInfo.polylinePoints,
          stationLat: b.latitude,
          stationLng: b.longitude,
        );
        final travelCostA = (detourA * 2 / settings.fuelEfficiency) * avgPrice;
        final travelCostB = (detourB * 2 / settings.fuelEfficiency) * avgPrice;

        final totalA = effectiveA * litersA + travelCostA;
        final totalB = effectiveB * litersB + travelCostB;
        return totalA.compareTo(totalB);
      });
      final top = nearbyStations.length > 30 ? nearbyStations.sublist(0, 30) : nearbyStations;

      debugPrint('[Route] 전체 ${stations.length}개 → 2.5km이내 ${nearbyStations.length}개 → Tmap호출 ${top.length}개');

      if (gen != _searchGeneration) return;

      // Tmap 값 못 받으면 할당량 초과로 처리 (개별 15초 타임아웃)
      final viaResults = <({double km, int minutes})>[];
      for (final s in top) {
        if (gen != _searchGeneration) return;
        final d = await _maps.routeDistanceKmViaStation(
          origin: origin,
          destination: destLatLng,
          stationLat: s.latitude,
          stationLng: s.longitude,
        ).timeout(const Duration(seconds: 30),
            onTimeout: () => throw TimeoutException('경유 거리 조회 타임아웃'));
        if (d == null) {
          _routeState = LoadState.error;
          _routeError = '오늘은 저희 어플이 제공할 수 있는 서비스가 끝났습니다. 죄송합니다.';
          notifyListeners();
          return;
        }
        viaResults.add(d);
      }

      final results = <OptimizationResult>[];
      for (int i = 0; i < top.length; i++) {
        final station = top[i];
        final price = station.priceFor(settings.preferredFuel)!;

        final detourKm = (viaResults[i].km - routeInfo.distanceKm).clamp(0.0, double.infinity);
        if (detourKm > detourLimitKm) continue;

        // 우회 소요 시간 = 경유 경로 시간 - 기본 경로 시간
        final detourMin = (viaResults[i].minutes - routeInfo.durationMinutes).clamp(0, 9999);

        final r = Calculator.optimizeForRoute(
          station: station,
          fuelType: price,
          detourKm: detourKm,
          settings: settings,
          avgFuelPrice: avgPrice,
        );

        station.distanceKm = detourKm;
        station.effectivePricePerLiter = r.effectivePricePerLiter;
        station.travelCostWon = r.roundTripCostWon;
        station.totalCostWon = r.totalCostWon;
        station.appliedDiscount = r.appliedDiscount;

        results.add(OptimizationResult(
          station: r.station,
          pricePerLiter: r.pricePerLiter,
          discountPerLiter: r.discountPerLiter,
          effectivePricePerLiter: r.effectivePricePerLiter,
          liters: r.liters,
          fuelCostWon: r.fuelCostWon,
          travelDistanceKm: r.travelDistanceKm,
          detourMinutes: detourMin,
          roundTripCostWon: r.roundTripCostWon,
          totalCostWon: r.totalCostWon,
          appliedDiscount: r.appliedDiscount,
          isAmountMode: r.isAmountMode,
        ));
      }

      final amountMode = !settings.fillByLiters;

      // 정렬: 리터 모드 → 총비용 오름차순 / 금액 모드 → 리터 내림차순
      if (amountMode) {
        results.sort((a, b) => b.liters.compareTo(a.liters));
      } else {
        results.sort((a, b) => a.totalCostWon.compareTo(b.totalCostWon));
      }

      // 절감액 / 추가 리터 계산
      if (results.isNotEmpty) {
        if (amountMode) {
          final baselineLiters = results.last.liters;
          _routeResults = results.asMap().entries.map((e) {
            final r = e.value;
            return OptimizationResult(
              station: r.station,
              pricePerLiter: r.pricePerLiter,
              discountPerLiter: r.discountPerLiter,
              effectivePricePerLiter: r.effectivePricePerLiter,
              liters: r.liters,
              fuelCostWon: r.fuelCostWon,
              travelDistanceKm: r.travelDistanceKm,
              detourMinutes: r.detourMinutes,
              roundTripCostWon: r.roundTripCostWon,
              totalCostWon: r.totalCostWon,
              extraLiters: r.liters - baselineLiters,
              appliedDiscount: r.appliedDiscount,
              isBestValue: e.key == 0,
              isAmountMode: true,
            );
          }).toList();
        } else {
          final baseline = results.last.totalCostWon;
          _routeResults = results.asMap().entries.map((e) {
            final r = e.value;
            return OptimizationResult(
              station: r.station,
              pricePerLiter: r.pricePerLiter,
              discountPerLiter: r.discountPerLiter,
              effectivePricePerLiter: r.effectivePricePerLiter,
              liters: r.liters,
              fuelCostWon: r.fuelCostWon,
              travelDistanceKm: r.travelDistanceKm,
              detourMinutes: r.detourMinutes,
              roundTripCostWon: r.roundTripCostWon,
              totalCostWon: r.totalCostWon,
              savingsWon: baseline - r.totalCostWon,
              appliedDiscount: r.appliedDiscount,
              isBestValue: e.key == 0,
            );
          }).toList();
        }
      } else {
        _routeResults = [];
      }

      if (gen != _searchGeneration) return;
      _routeState = LoadState.success;
    } on TimeoutException {
      if (gen != _searchGeneration) return;
      _routeState = LoadState.error;
      _routeError = '응답 시간이 초과되었습니다.\n잠시 후 다시 검색해 주세요.';
    } catch (e) {
      if (gen != _searchGeneration) return;
      _routeState = LoadState.error;
      _routeError = '경로 검색 중 오류가 발생했습니다.\nAPI 키를 확인해주세요.';
    }

    notifyListeners();
  }

  /// 캐시된 결과를 직접 설정 (저장된 경로에서 당일 캐시 복원용)
  void setRouteResultsFromCache(List<OptimizationResult> results, LatLng dest) {
    _routeState = LoadState.success;
    _routeResults = results;
    _destination = dest;
    _routeInfo = null;
    _routeError = null;
    notifyListeners();
  }

  void clearRoute() {
    _searchGeneration++;
    _routeState = LoadState.idle;
    _routeResults = [];
    _routeInfo = null;
    _destination = null;
    _routeError = null;
    notifyListeners();
  }
}
