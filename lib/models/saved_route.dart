import 'package:uuid/uuid.dart';
import '../utils/calculator.dart';

class SavedRoute {
  final String id;
  final String originName;
  final double originLat;
  final double originLng;
  final String destName;
  final double destLat;
  final double destLng;
  final DateTime createdAt;

  /// 캐시된 검색 결과
  List<OptimizationResult>? cachedResults;

  /// 캐시 날짜 (같은 날이면 재검색 없이 캐시 사용)
  String? cachedDate; // 'yyyy-MM-dd' 형식

  SavedRoute({
    String? id,
    required this.originName,
    required this.originLat,
    required this.originLng,
    required this.destName,
    required this.destLat,
    required this.destLng,
    DateTime? createdAt,
    this.cachedResults,
    this.cachedDate,
  })  : id = id ?? const Uuid().v4(),
        createdAt = createdAt ?? DateTime.now();

  /// 출발지가 "현재 위치"인지 여부
  bool get isOriginCurrentLocation => originName == '현재 위치';

  /// 캐시가 오늘 날짜인지 확인
  bool get isCacheToday {
    if (cachedDate == null || cachedResults == null || cachedResults!.isEmpty) {
      return false;
    }
    final now = DateTime.now();
    final today =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    return cachedDate == today;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'originName': originName,
        'originLat': originLat,
        'originLng': originLng,
        'destName': destName,
        'destLat': destLat,
        'destLng': destLng,
        'createdAt': createdAt.toIso8601String(),
        'cachedDate': cachedDate,
        'cachedResults':
            cachedResults?.map((r) => r.toJson()).toList(),
      };

  factory SavedRoute.fromJson(Map<String, dynamic> json) {
    List<OptimizationResult>? results;
    if (json['cachedResults'] != null) {
      try {
        results = (json['cachedResults'] as List)
            .map((e) =>
                OptimizationResult.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {
        results = null;
      }
    }

    return SavedRoute(
      id: json['id'] as String,
      originName: json['originName'] as String,
      originLat: (json['originLat'] as num).toDouble(),
      originLng: (json['originLng'] as num).toDouble(),
      destName: json['destName'] as String,
      destLat: (json['destLat'] as num).toDouble(),
      destLng: (json['destLng'] as num).toDouble(),
      createdAt: DateTime.parse(json['createdAt'] as String),
      cachedDate: json['cachedDate'] as String?,
      cachedResults: results,
    );
  }
}
