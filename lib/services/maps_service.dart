import 'dart:math';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

class TmapQuotaException implements Exception {
  const TmapQuotaException();
}

class PlaceSuggestion {
  final String name;
  final String address;
  final double lat;
  final double lng;

  const PlaceSuggestion({
    required this.name,
    required this.address,
    required this.lat,
    required this.lng,
  });
}

class RouteInfo {
  final List<LatLng> polylinePoints;
  final double distanceKm;
  final int durationMinutes;

  const RouteInfo({
    required this.polylinePoints,
    required this.distanceKm,
    required this.durationMinutes,
  });
}

class MapsService {
  static const String _appKey = '3DVMbMyv9P2C2UgqJtn0N5zOGYtgGdC63meKSNbY';
  static const String _poiUrl = 'https://apis.openapi.sk.com/tmap/pois';
  static const String _geoUrl = 'https://apis.openapi.sk.com/tmap/geo/fullAddrGeo';
  static const String _routesUrl = 'https://apis.openapi.sk.com/tmap/routes';

  // Kakao Mobility
  static const String _kakaoKey = 'c27d2e0a2589dd613ce69d37cce91336';
  static const String _kakaoDirectionsUrl = 'https://apis-navi.kakaomobility.com/v1/directions';

  // Naver Cloud Platform Directions 5
  static const String _naverClientId = '7sywo2vf80';
  static const String _naverClientSecret = 'SPGmFT7CeHnTbXoYLD7sGBfk75QCNw2xCvfUamp8';
  static const String _naverDirectionsUrl = 'https://naveropenapi.apigw.ntruss.com/map-direction/v1/driving';

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 15),
    sendTimeout: const Duration(seconds: 10),
  ));

  // 역지오코딩 캐시 (좌표 키 → 주소)
  static final Map<String, String> _reverseGeocodeCache = {};

  /// 좌표 → 주소 변환 (Tmap reverse geocoding) — 캐시 우선
  Future<String> reverseGeocode(double lat, double lng) async {
    final cacheKey = '${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)}';
    if (_reverseGeocodeCache.containsKey(cacheKey)) {
      return _reverseGeocodeCache[cacheKey]!;
    }

    try {
      final r = await _dio.get(
        'https://apis.openapi.sk.com/tmap/geo/reversegeocoding',
        queryParameters: {
          'version': '1',
          'lat': lat.toString(),
          'lon': lng.toString(),
          'coordType': 'WGS84GEO',
          'addressType': 'A04',
          'appKey': _appKey,
        },
      );
      final full = r.data?['addressInfo']?['fullAddress']?.toString() ?? '';
      debugPrint('[Tmap] reverseGeocode: $full');
      if (full.isNotEmpty) _reverseGeocodeCache[cacheKey] = full;
      return full;
    } catch (e) {
      debugPrint('[Tmap] reverseGeocode 오류: $e');
      return '';
    }
  }

  /// 장소명 자동완성 검색 (Tmap POI)
  Future<List<PlaceSuggestion>> searchPlaces(String query, {int count = 10}) async {
    if (query.trim().isEmpty) return [];
    debugPrint('[Tmap] POI 자동완성: "$query"');
    try {
      final r = await _dio.get(
        _poiUrl,
        queryParameters: {
          'version': '1',
          'searchKeyword': query,
          'count': count.toString(),
          'resCoordType': 'WGS84GEO',
          'appKey': _appKey,
        },
      );
      debugPrint('[Tmap] POI 자동완성 응답: ${r.statusCode}');
      final poisRaw = r.data['searchPoiInfo']?['pois']?['poi'];
      final List pois;
      if (poisRaw is List) {
        pois = poisRaw;
      } else if (poisRaw is Map) {
        pois = [poisRaw];
      } else {
        debugPrint('[Tmap] POI 자동완성: 결과 없음');
        return [];
      }
      final results = pois.map((poi) {
        final name = poi['name']?.toString() ?? '';
        final parts = <String>[
          poi['upperAddrName']?.toString() ?? '',
          poi['middleAddrName']?.toString() ?? '',
          poi['lowerAddrName']?.toString() ?? '',
          poi['detailAddrName']?.toString() ?? '',
        ].where((s) => s.isNotEmpty).toList();
        final address = parts.join(' ');
        final lat = double.tryParse(poi['frontLat']?.toString() ?? '') ?? 0.0;
        final lng = double.tryParse(poi['frontLon']?.toString() ?? '') ?? 0.0;
        return PlaceSuggestion(name: name, address: address, lat: lat, lng: lng);
      }).where((p) => p.name.isNotEmpty && p.lat != 0.0 && p.lng != 0.0).toList();
      debugPrint('[Tmap] POI 자동완성: ${results.length}개 반환');
      return results;
    } catch (e) {
      debugPrint('[Tmap] 장소 검색 오류: $e');
      return [];
    }
  }

  /// 장소명 또는 주소 → 좌표 변환
  Future<LatLng?> geocode(String query) async {
    // 1. POI(장소명) 검색
    try {
      debugPrint('[Tmap] POI 검색: $query');
      final r = await _dio.get(
        _poiUrl,
        queryParameters: {
          'version': '1',
          'searchKeyword': query,
          'count': '1',
          'resCoordType': 'WGS84GEO',
          'appKey': _appKey,
        },
      );
      debugPrint('[Tmap] POI 응답: ${r.statusCode}');
      final poisRaw = r.data['searchPoiInfo']?['pois']?['poi'];
      final List? pois;
      if (poisRaw is List) {
        pois = poisRaw;
      } else if (poisRaw is Map) {
        pois = [poisRaw];
      } else {
        pois = null;
      }
      if (pois != null && pois.isNotEmpty) {
        final poi = pois.first;
        final lat = double.tryParse(poi['frontLat']?.toString() ?? '');
        final lng = double.tryParse(poi['frontLon']?.toString() ?? '');
        if (lat != null && lng != null && lat != 0 && lng != 0) {
          return LatLng(lat, lng);
        }
      }
    } on DioException catch (e) {
      debugPrint('[Tmap] POI 검색 오류: ${e.response?.statusCode} / ${e.response?.data}');
    } catch (e) {
      debugPrint('[Tmap] POI 검색 오류: $e');
    }

    // 2. 주소 검색 폴백
    try {
      debugPrint('[Tmap] 주소 검색: $query');
      final r = await _dio.get(
        _geoUrl,
        queryParameters: {
          'version': '1',
          'fullAddr': query,
          'appKey': _appKey,
        },
      );
      debugPrint('[Tmap] 주소 응답: ${r.statusCode}');
      final coords = r.data['coordinateInfo']?['coordinate'] as List?;
      if (coords != null && coords.isNotEmpty) {
        final c = coords.first;
        final lat = double.tryParse(c['lat']?.toString() ?? '');
        final lng = double.tryParse(c['lon']?.toString() ?? '');
        if (lat != null && lng != null && lat != 0 && lng != 0) {
          return LatLng(lat, lng);
        }
      }
    } on DioException catch (e) {
      debugPrint('[Tmap] 주소 검색 오류: ${e.response?.statusCode} / ${e.response?.data}');
    } catch (e) {
      debugPrint('[Tmap] 주소 검색 오류: $e');
    }

    debugPrint('[Tmap] geocode 실패: 결과 없음');
    return null;
  }

  // ─── Tmap 경로 ───────────────────────────────────────

  Future<RouteInfo?> _getRouteTmap({
    required LatLng origin,
    required LatLng destination,
  }) async {
    final r = await _dio.post(
      _routesUrl,
      options: Options(headers: {
        'appKey': _appKey,
        'Content-Type': 'application/x-www-form-urlencoded',
      }),
      data: {
        'version': '1',
        'startX': origin.longitude.toString(),
        'startY': origin.latitude.toString(),
        'endX': destination.longitude.toString(),
        'endY': destination.latitude.toString(),
        'reqCoordType': 'WGS84GEO',
        'resCoordType': 'WGS84GEO',
        'startName': '출발지',
        'endName': '목적지',
      },
    );

    final features = r.data['features'] as List?;
    if (features == null || features.isEmpty) return null;

    int totalDistance = 0;
    int totalTime = 0;
    final firstProps = features.first['properties'] as Map<String, dynamic>?;
    if (firstProps != null) {
      totalDistance = (firstProps['totalDistance'] as num?)?.toInt() ?? 0;
      totalTime = (firstProps['totalTime'] as num?)?.toInt() ?? 0;
    }

    final points = <LatLng>[];
    for (final feature in features) {
      final geom = feature['geometry'] as Map<String, dynamic>?;
      if (geom == null || geom['type'] != 'LineString') continue;
      final coords = geom['coordinates'] as List?;
      if (coords == null) continue;
      for (final coord in coords) {
        final c = coord as List;
        points.add(LatLng(
          (c[1] as num).toDouble(),
          (c[0] as num).toDouble(),
        ));
      }
    }

    return RouteInfo(
      polylinePoints: points,
      distanceKm: totalDistance / 1000.0,
      durationMinutes: totalTime ~/ 60,
    );
  }

  Future<({double km, int minutes})?> _viaDistanceTmap({
    required LatLng origin,
    required LatLng destination,
    required double stationLat,
    required double stationLng,
  }) async {
    final r = await _dio.post(
      _routesUrl,
      options: Options(headers: {
        'appKey': _appKey,
        'Content-Type': 'application/x-www-form-urlencoded',
      }),
      data: {
        'version': '1',
        'startX': origin.longitude.toString(),
        'startY': origin.latitude.toString(),
        'endX': destination.longitude.toString(),
        'endY': destination.latitude.toString(),
        'passList': '$stationLng,$stationLat',
        'reqCoordType': 'WGS84GEO',
        'resCoordType': 'WGS84GEO',
        'startName': '출발지',
        'endName': '목적지',
      },
    );
    final features = r.data['features'] as List?;
    if (features == null || features.isEmpty) return null;
    final props = features.first['properties'] as Map<String, dynamic>?;
    final distM = (props?['totalDistance'] as num?)?.toInt() ?? 0;
    final timeS = (props?['totalTime'] as num?)?.toInt() ?? 0;
    return (km: distM / 1000.0, minutes: timeS ~/ 60);
  }

  // ─── 카카오 경로 ──────────────────────────────────────

  Future<RouteInfo?> _getRouteKakao({
    required LatLng origin,
    required LatLng destination,
  }) async {
    final r = await _dio.get(
      _kakaoDirectionsUrl,
      queryParameters: {
        'origin': '${origin.longitude},${origin.latitude}',
        'destination': '${destination.longitude},${destination.latitude}',
        'priority': 'RECOMMEND',
      },
      options: Options(headers: {
        'Authorization': 'KakaoAK $_kakaoKey',
      }),
    );

    final routes = r.data['routes'] as List?;
    if (routes == null || routes.isEmpty) return null;
    final route = routes.first as Map<String, dynamic>;
    if (route['result_code'] != 0) return null;

    final summary = route['summary'] as Map<String, dynamic>;
    final distanceM = (summary['distance'] as num?)?.toInt() ?? 0;
    final durationS = (summary['duration'] as num?)?.toInt() ?? 0;

    final points = <LatLng>[];
    final sections = route['sections'] as List? ?? [];
    for (final section in sections) {
      final roads = (section as Map<String, dynamic>)['roads'] as List? ?? [];
      for (final road in roads) {
        final vertexes = (road as Map<String, dynamic>)['vertexes'] as List? ?? [];
        for (int i = 0; i < vertexes.length - 1; i += 2) {
          points.add(LatLng(
            (vertexes[i + 1] as num).toDouble(), // lat
            (vertexes[i] as num).toDouble(),     // lng
          ));
        }
      }
    }

    return RouteInfo(
      polylinePoints: points,
      distanceKm: distanceM / 1000.0,
      durationMinutes: durationS ~/ 60,
    );
  }

  Future<({double km, int minutes})?> _viaDistanceKakao({
    required LatLng origin,
    required LatLng destination,
    required double stationLat,
    required double stationLng,
  }) async {
    final r = await _dio.get(
      _kakaoDirectionsUrl,
      queryParameters: {
        'origin': '${origin.longitude},${origin.latitude}',
        'destination': '${destination.longitude},${destination.latitude}',
        'waypoints': '$stationLng,$stationLat',
        'priority': 'RECOMMEND',
      },
      options: Options(headers: {
        'Authorization': 'KakaoAK $_kakaoKey',
      }),
    );

    final routes = r.data['routes'] as List?;
    if (routes == null || routes.isEmpty) return null;
    final route = routes.first as Map<String, dynamic>;
    if (route['result_code'] != 0) return null;
    final summary = route['summary'] as Map<String, dynamic>;
    final distanceM = (summary['distance'] as num?)?.toInt() ?? 0;
    final durationS = (summary['duration'] as num?)?.toInt() ?? 0;
    return (km: distanceM / 1000.0, minutes: durationS ~/ 60);
  }

  // ─── 네이버 경로 ─────────────────────────────────────

  Future<RouteInfo?> _getRouteNaver({
    required LatLng origin,
    required LatLng destination,
  }) async {
    final r = await _dio.get(
      _naverDirectionsUrl,
      queryParameters: {
        'start': '${origin.longitude},${origin.latitude}',
        'goal': '${destination.longitude},${destination.latitude}',
      },
      options: Options(headers: {
        'X-NCP-APIGW-API-KEY-ID': _naverClientId,
        'X-NCP-APIGW-API-KEY': _naverClientSecret,
      }),
    );

    final route = r.data['route'] as Map<String, dynamic>?;
    if (route == null) return null;
    final traoptimal = route['traoptimal'] as List?;
    if (traoptimal == null || traoptimal.isEmpty) return null;
    final optimal = traoptimal.first as Map<String, dynamic>;

    final summary = optimal['summary'] as Map<String, dynamic>;
    final distanceM = (summary['distance'] as num?)?.toInt() ?? 0;
    final durationMs = (summary['duration'] as num?)?.toInt() ?? 0;

    final points = <LatLng>[];
    final path = optimal['path'] as List? ?? [];
    for (final coord in path) {
      final c = coord as List;
      points.add(LatLng(
        (c[1] as num).toDouble(),
        (c[0] as num).toDouble(),
      ));
    }

    return RouteInfo(
      polylinePoints: points,
      distanceKm: distanceM / 1000.0,
      durationMinutes: durationMs ~/ 60000,
    );
  }

  Future<({double km, int minutes})?> _viaDistanceNaver({
    required LatLng origin,
    required LatLng destination,
    required double stationLat,
    required double stationLng,
  }) async {
    final r = await _dio.get(
      _naverDirectionsUrl,
      queryParameters: {
        'start': '${origin.longitude},${origin.latitude}',
        'goal': '${destination.longitude},${destination.latitude}',
        'waypoints': '$stationLng,$stationLat',
      },
      options: Options(headers: {
        'X-NCP-APIGW-API-KEY-ID': _naverClientId,
        'X-NCP-APIGW-API-KEY': _naverClientSecret,
      }),
    );

    final route = r.data['route'] as Map<String, dynamic>?;
    if (route == null) return null;
    final traoptimal = route['traoptimal'] as List?;
    if (traoptimal == null || traoptimal.isEmpty) return null;
    final summary = (traoptimal.first as Map<String, dynamic>)['summary'] as Map<String, dynamic>;
    final distanceM = (summary['distance'] as num?)?.toInt() ?? 0;
    final durationMs = (summary['duration'] as num?)?.toInt() ?? 0;
    return (km: distanceM / 1000.0, minutes: durationMs ~/ 60000);
  }

  // ─── 공개 API: Tmap → Kakao → Naver 폴백 ──────────────

  /// 자동차 경로 탐색 (Tmap → Kakao → Naver 폴백)
  Future<RouteInfo?> getRoute({
    required LatLng origin,
    required LatLng destination,
  }) async {
    // 1차: Tmap
    try {
      debugPrint('[Route] Tmap 경로 요청');
      final result = await _getRouteTmap(origin: origin, destination: destination);
      if (result != null) {
        debugPrint('[Route] Tmap 성공 (${result.distanceKm.toStringAsFixed(1)}km)');
        return result;
      }
    } catch (e) {
      debugPrint('[Route] Tmap 실패: $e');
    }

    // 2차: Kakao
    try {
      debugPrint('[Route] Kakao 경로 폴백');
      final result = await _getRouteKakao(origin: origin, destination: destination);
      if (result != null) {
        debugPrint('[Route] Kakao 성공 (${result.distanceKm.toStringAsFixed(1)}km)');
        return result;
      }
    } catch (e) {
      debugPrint('[Route] Kakao 실패: $e');
    }

    // 3차: Naver
    try {
      debugPrint('[Route] Naver 경로 폴백');
      final result = await _getRouteNaver(origin: origin, destination: destination);
      if (result != null) {
        debugPrint('[Route] Naver 성공 (${result.distanceKm.toStringAsFixed(1)}km)');
        return result;
      }
    } catch (e) {
      debugPrint('[Route] Naver 실패: $e');
    }

    debugPrint('[Route] 모든 경로 API 실패');
    return null;
  }

  /// 주유소를 경유지로 넣었을 때의 전체 경로 거리·시간
  /// Tmap → Kakao → Naver 폴백
  Future<({double km, int minutes})?> routeDistanceKmViaStation({
    required LatLng origin,
    required LatLng destination,
    required double stationLat,
    required double stationLng,
  }) async {
    // 1차: Tmap
    try {
      final d = await _viaDistanceTmap(
        origin: origin, destination: destination,
        stationLat: stationLat, stationLng: stationLng,
      );
      if (d != null) return d;
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 429 || status == 403) {
        debugPrint('[Route] Tmap 할당량 초과, 폴백 전환');
      } else {
        debugPrint('[Route] Tmap 경유 오류: $e');
      }
    } catch (e) {
      debugPrint('[Route] Tmap 경유 오류: $e');
    }

    // 2차: Kakao
    try {
      final d = await _viaDistanceKakao(
        origin: origin, destination: destination,
        stationLat: stationLat, stationLng: stationLng,
      );
      if (d != null) return d;
    } catch (e) {
      debugPrint('[Route] Kakao 경유 오류: $e');
    }

    // 3차: Naver
    try {
      final d = await _viaDistanceNaver(
        origin: origin, destination: destination,
        stationLat: stationLat, stationLng: stationLng,
      );
      if (d != null) return d;
    } catch (e) {
      debugPrint('[Route] Naver 경유 오류: $e');
    }

    return null;
  }

  /// 경로 폴리라인과 주유소 간 직선 최소 거리 (1차 필터용)
  double geometricDetourKm({
    required List<LatLng> routePoints,
    required double stationLat,
    required double stationLng,
  }) {
    if (routePoints.isEmpty) return double.infinity;
    double minDist = double.infinity;
    for (int i = 0; i < routePoints.length - 1; i++) {
      final d = _distToSegmentKm(
        stationLat, stationLng,
        routePoints[i].latitude, routePoints[i].longitude,
        routePoints[i + 1].latitude, routePoints[i + 1].longitude,
      );
      if (d < minDist) minDist = d;
    }
    return minDist == double.infinity ? 0 : minDist;
  }

  double _distToSegmentKm(
    double px, double py,
    double ax, double ay,
    double bx, double by,
  ) {
    final dx = bx - ax;
    final dy = by - ay;
    if (dx == 0 && dy == 0) return _haversineKm(px, py, ax, ay);

    final t = ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy);
    final tc = t.clamp(0.0, 1.0);
    return _haversineKm(px, py, ax + tc * dx, ay + tc * dy);
  }

  double _haversineKm(double lat1, double lng1, double lat2, double lng2) {
    const R = 6371.0;
    final dLat = (lat2 - lat1) * pi / 180;
    final dLng = (lng2 - lng1) * pi / 180;
    final a = sin(dLat / 2) * sin(dLat / 2) +
        cos(lat1 * pi / 180) * cos(lat2 * pi / 180) *
            sin(dLng / 2) * sin(dLng / 2);
    return R * 2 * atan2(sqrt(a), sqrt(1 - a));
  }
}
