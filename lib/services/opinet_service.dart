import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/gas_station.dart';
import '../models/fuel_type.dart';
import '../utils/coord_converter.dart';
import '../utils/calculator.dart';

class OpinetService {
  static const String apiKey = 'F260321532';

  // HTTP와 HTTPS 둘 다 시도 (오피넷은 주로 HTTP 사용)
  static const List<String> _baseUrls = [
    'https://www.opinet.co.kr/api',
    'http://www.opinet.co.kr/api',
  ];

  final Dio _dio;

  OpinetService()
      : _dio = Dio(BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 20),
          // 응답을 항상 문자열로 받아 직접 JSON 파싱
          responseType: ResponseType.plain,
        ));

  static const _cachePrefix = 'opinet_cache_';

  /// 현재 위치 기준 5km 반경 내 주유소 조회
  /// - DB(캐시)가 오늘 날짜이고 현재 위치와 500m 이내면 캐시 반환
  /// - 그 외에는 API를 호출해 DB 갱신 후 반환
  Future<List<GasStation>> fetchNearbyStations({
    required double latitude,
    required double longitude,
    required FuelType fuelType,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final cacheKey = '$_cachePrefix${fuelType.code}';

    final cached = _loadCache(prefs, cacheKey, latitude, longitude);
    if (cached != null) {
      debugPrint('[Opinet] DB 사용 (${cached.length}개)');
      return cached;
    }

    debugPrint('[Opinet] DB 갱신 — API 호출');
    final stations = await _fetchAround(
      lat: latitude,
      lng: longitude,
      radiusM: 5000,
      fuelType: fuelType,
    );

    await _saveCache(prefs, cacheKey, latitude, longitude, stations);
    return stations;
  }

  List<GasStation>? _loadCache(
    SharedPreferences prefs,
    String key,
    double lat,
    double lng,
  ) {
    final jsonStr = prefs.getString(key);
    if (jsonStr == null) return null;
    try {
      final data = jsonDecode(jsonStr) as Map<String, dynamic>;

      // 오늘 날짜인지 확인
      final today = DateTime.now();
      final todayStr =
          '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
      if (data['date'] != todayStr) {
        debugPrint('[Opinet] 캐시 만료 (날짜 다름)');
        return null;
      }

      // 500m 이내인지 확인
      final cacheLat = (data['lat'] as num).toDouble();
      final cacheLng = (data['lng'] as num).toDouble();
      final distKm = Calculator.distanceKm(lat, lng, cacheLat, cacheLng);
      if (distKm > 0.5) {
        debugPrint('[Opinet] 캐시 무효 (이동 거리 ${(distKm * 1000).round()}m)');
        return null;
      }

      final list = data['stations'] as List<dynamic>;
      return list
          .map((j) => GasStation.fromCacheJson(j as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('[Opinet] 캐시 파싱 오류: $e');
      return null;
    }
  }

  Future<void> _saveCache(
    SharedPreferences prefs,
    String key,
    double lat,
    double lng,
    List<GasStation> stations,
  ) async {
    final today = DateTime.now();
    final todayStr =
        '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    final data = {
      'date': todayStr,
      'lat': lat,
      'lng': lng,
      'stations': stations.map((s) => s.toCacheJson()).toList(),
    };
    await prefs.setString(key, jsonEncode(data));
    debugPrint('[Opinet] 캐시 저장: ${stations.length}개');
  }

  Future<List<GasStation>> _fetchAround({
    required double lat,
    required double lng,
    required int radiusM,
    required FuelType fuelType,
  }) async {
    // WGS84 → KATEC 변환 (오피넷 API는 KATEC 좌표 필요)
    final katec = CoordConverter.wgs84ToKatec(lat, lng);

    final params = {
      'code': apiKey,
      'x': katec.x.toStringAsFixed(2),
      'y': katec.y.toStringAsFixed(2),
      'radius': radiusM.toString(),
      'sort': '1',   // 1: 가격순
      'prodcd': fuelType.code,
      'out': 'json',
    };

    // HTTPS → HTTP 순서로 시도
    Object? lastException;
    for (final base in _baseUrls) {
      try {
        final url = '$base/aroundAll.do';
        debugPrint('[Opinet] 요청: $url | lat=$lat lng=$lng radius=$radiusM fuel=${fuelType.code}');

        final response = await _dio.get(url, queryParameters: params);
        final raw = response.data as String?;

        debugPrint('[Opinet] 응답 (${raw?.length ?? 0}자): ${raw?.substring(0, raw.length.clamp(0, 300))}');

        if (raw == null || raw.trim().isEmpty) {
          debugPrint('[Opinet] 빈 응답 수신, 다음 URL 시도');
          continue;
        }

        return _parseResponse(raw, fuelType);
      } catch (e) {
        debugPrint('[Opinet] 오류 ($base): $e');
        lastException = e;
      }
    }

    throw lastException ?? Exception('API 연결 실패');
  }

  List<GasStation> _parseResponse(String raw, FuelType fuelType) {
    late Map<String, dynamic> data;
    try {
      data = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      throw Exception('JSON 파싱 실패. 서버 응답:\n${raw.length > 300 ? raw.substring(0, 300) : raw}');
    }

    debugPrint('[Opinet] 파싱된 키: ${data.keys.toList()}');

    // 오피넷은 RESULT.OIL 구조
    final result = data['RESULT'];
    if (result == null) {
      final errMsg = data['error'] ?? data['message'] ?? data.toString();
      throw Exception('오피넷 응답 오류: $errMsg');
    }

    final resultMap = result as Map<String, dynamic>;
    debugPrint('[Opinet] RESULT 키: ${resultMap.keys.toList()}');

    final oilList = resultMap['OIL'];
    debugPrint('[Opinet] OIL: ${oilList?.runtimeType} / 개수: ${oilList is List ? oilList.length : "null"}');

    if (oilList == null || oilList is! List) return [];

    return oilList
        .map((json) => GasStation.fromJson(json as Map<String, dynamic>, fuelType))
        .where((s) => s.id.isNotEmpty && s.latitude != 0 && s.longitude != 0)
        .toList();
  }

  // ─── 주유소 상세 정보 영구 캐시 (최대 100개, LRU) ────────────
  static const String _detailCacheKey = 'opinet_detail_cache';
  static const int _detailCacheLimit = 100;

  // 메모리 캐시 (앱 실행 중 빠른 접근)
  static Map<String, Map<String, dynamic>>? _detailMemCache;

  /// SharedPreferences에서 상세 캐시 로드 (최초 1회)
  static Future<Map<String, Map<String, dynamic>>> _loadDetailCache() async {
    if (_detailMemCache != null) return _detailMemCache!;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_detailCacheKey);
    if (raw != null) {
      try {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        _detailMemCache = map.map((k, v) => MapEntry(k, v as Map<String, dynamic>));
      } catch (_) {
        _detailMemCache = {};
      }
    } else {
      _detailMemCache = {};
    }
    debugPrint('[Opinet] 상세 캐시 로드: ${_detailMemCache!.length}개');
    return _detailMemCache!;
  }

  /// 상세 캐시 저장 (SharedPreferences)
  static Future<void> _saveDetailCache() async {
    if (_detailMemCache == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_detailCacheKey, jsonEncode(_detailMemCache));
  }

  /// 캐시에 상세 정보 추가 (LRU, 100개 초과 시 가장 오래된 항목 삭제)
  static Future<void> _putDetailCache(String id, Map<String, dynamic> entry) async {
    final cache = await _loadDetailCache();

    // 이미 있으면 날짜만 갱신
    if (cache.containsKey(id)) {
      cache[id] = entry;
      await _saveDetailCache();
      return;
    }

    // 100개 초과 시 가장 오래된 조회일 삭제
    if (cache.length >= _detailCacheLimit) {
      String? oldestId;
      String? oldestDate;
      for (final e in cache.entries) {
        final d = e.value['lastAccess'] as String? ?? '0000-00-00';
        if (oldestDate == null || d.compareTo(oldestDate) < 0) {
          oldestDate = d;
          oldestId = e.key;
        }
      }
      if (oldestId != null) {
        cache.remove(oldestId);
        debugPrint('[Opinet] 캐시 만료 삭제: $oldestId ($oldestDate)');
      }
    }

    cache[id] = entry;
    await _saveDetailCache();
  }

  static String _todayStr() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  /// 캐시 항목이 3개월 이상 경과했는지 확인
  static bool _isExpired(String? dateStr) {
    if (dateStr == null) return true;
    final cached = DateTime.tryParse(dateStr);
    if (cached == null) return true;
    return DateTime.now().difference(cached).inDays > 90;
  }

  /// 주유소 ID로 상세 정보 조회 (주소, 전화번호, 세차 여부) — 영구 캐시 우선
  Future<({String address, String tel, bool carWash})?> fetchStationDetail(String stationId) async {
    final cache = await _loadDetailCache();

    // 캐시 히트 + 3개월 이내 → 캐시 반환
    if (cache.containsKey(stationId)) {
      final entry = cache[stationId]!;
      final fetchedAt = entry['fetchedAt'] as String?;
      if (!_isExpired(fetchedAt)) {
        entry['lastAccess'] = _todayStr();
        _saveDetailCache();
        debugPrint('[Opinet] 상세 캐시 히트: $stationId');
        return (
          address: entry['address'] as String? ?? '',
          tel: entry['tel'] as String? ?? '',
          carWash: entry['carWash'] as bool? ?? false,
        );
      }
      debugPrint('[Opinet] 상세 캐시 만료 (3개월 경과): $stationId');
    }

    // API 호출
    final params = {
      'code': apiKey,
      'id': stationId,
      'out': 'json',
    };

    for (final base in _baseUrls) {
      try {
        final url = '$base/detailById.do';
        final response = await _dio.get(url, queryParameters: params);
        final raw = response.data as String?;
        if (raw == null || raw.trim().isEmpty) continue;

        final data = jsonDecode(raw) as Map<String, dynamic>;
        final result = data['RESULT'] as Map<String, dynamic>?;
        final oilList = result?['OIL'] as List?;
        if (oilList == null || oilList.isEmpty) continue;

        final oil = oilList.first as Map<String, dynamic>;
        final newAddr = oil['NEW_ADR']?.toString() ?? '';
        final vanAddr = oil['VAN_ADR']?.toString() ?? '';
        final addr = newAddr.isNotEmpty ? newAddr : vanAddr;
        final tel = oil['TEL']?.toString() ?? '';
        final carWash = oil['CAR_WASH_YN']?.toString() == 'Y';

        // 영구 캐시에 저장
        final today = _todayStr();
        await _putDetailCache(stationId, {
          'address': addr,
          'tel': tel,
          'carWash': carWash,
          'fetchedAt': today,
          'lastAccess': today,
        });

        debugPrint('[Opinet] 상세 API: $addr / $tel / 세차=$carWash');
        return (address: addr, tel: tel, carWash: carWash);
      } catch (e) {
        debugPrint('[Opinet] 상세 조회 오류 ($base): $e');
      }
    }
    return null;
  }

  /// 캐시 없이 직접 API 호출 (즐겨찾기 가격 갱신용)
  Future<List<GasStation>> fetchAroundDirect({
    required double latitude,
    required double longitude,
    required int radiusM,
    required FuelType fuelType,
  }) =>
      _fetchAround(lat: latitude, lng: longitude, radiusM: radiusM, fuelType: fuelType);

  /// 경로 상 주유소 조회
  Future<List<GasStation>> fetchStationsAlongRoute({
    required List<({double lat, double lng})> routePoints,
    required int corridorKm,
    required FuelType fuelType,
  }) async {
    final allStations = <String, GasStation>{};
    final sampled = _sampleRoutePoints(routePoints, intervalKm: 5.0);

    for (final point in sampled) {
      try {
        final stations = await _fetchAround(
          lat: point.lat,
          lng: point.lng,
          radiusM: 2500,
          fuelType: fuelType,
        );
        for (final s in stations) {
          allStations[s.id] = s;
        }
      } catch (_) {}
    }

    return allStations.values.toList();
  }

  List<({double lat, double lng})> _sampleRoutePoints(
    List<({double lat, double lng})> points, {
    required double intervalKm,
  }) {
    if (points.isEmpty) return [];
    final sampled = <({double lat, double lng})>[points.first];
    double accumulated = 0;

    for (int i = 1; i < points.length; i++) {
      final d = Calculator.distanceKm(
        points[i - 1].lat, points[i - 1].lng,
        points[i].lat, points[i].lng,
      );
      accumulated += d;
      if (accumulated >= intervalKm) {
        sampled.add(points[i]);
        accumulated = 0;
      }
    }

    if (sampled.last != points.last) sampled.add(points.last);
    return sampled;
  }
}
