import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/saved_route.dart';
import '../utils/calculator.dart';

class SavedRoutesProvider extends ChangeNotifier {
  static const String _key = 'saved_routes_v1';
  static const int maxRoutes = 20;

  List<SavedRoute> _routes = [];
  List<SavedRoute> get routes => List.unmodifiable(_routes);

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw != null) {
      try {
        final list = jsonDecode(raw) as List;
        _routes = list
            .map((e) => SavedRoute.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (e) {
        debugPrint('[SavedRoutes] 로드 오류: $e');
        _routes = [];
      }
    }
    notifyListeners();
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode(_routes.map((r) => r.toJson()).toList()),
    );
  }

  Future<void> addRoute(SavedRoute route) async {
    // 동일한 출발지+도착지가 이미 있으면 기존 것 제거 후 맨 앞에 추가
    _routes.removeWhere((r) =>
        r.originName == route.originName && r.destName == route.destName);
    _routes.insert(0, route);
    if (_routes.length > maxRoutes) {
      _routes = _routes.sublist(0, maxRoutes);
    }
    await _save();
    notifyListeners();
  }

  Future<void> removeRoute(String id) async {
    _routes.removeWhere((r) => r.id == id);
    await _save();
    notifyListeners();
  }

  /// 검색 결과를 해당 경로의 캐시에 저장
  Future<void> updateCache(String routeId, List<OptimizationResult> results) async {
    final idx = _routes.indexWhere((r) => r.id == routeId);
    if (idx < 0) return;

    final now = DateTime.now();
    final today =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    _routes[idx].cachedResults = results;
    _routes[idx].cachedDate = today;
    await _save();
    notifyListeners();
  }
}
