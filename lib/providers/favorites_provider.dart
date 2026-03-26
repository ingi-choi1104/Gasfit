import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/favorite_station.dart';
import '../models/fuel_type.dart';
import '../models/gas_station.dart';
import '../services/opinet_service.dart';

class FavoritesProvider extends ChangeNotifier {
  static const _prefKey = 'favorites_v1';
  static const _priceDateKey = 'favorites_price_date';
  static const maxFavorites = 10;

  final OpinetService _opinet = OpinetService();

  List<FavoriteStation> _favorites = [];
  bool _loadingPrices = false;

  List<FavoriteStation> get favorites => _favorites;
  bool get loadingPrices => _loadingPrices;

  bool isFavorite(String id) => _favorites.any((f) => f.id == id);

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = prefs.getString(_prefKey);
    if (jsonStr != null) {
      try {
        final list = jsonDecode(jsonStr) as List;
        _favorites = list
            .map((j) => FavoriteStation.fromJson(j as Map<String, dynamic>))
            .toList();
      } catch (e) {
        debugPrint('[Favorites] 로드 오류: $e');
      }
    }
    notifyListeners();
  }

  /// 즐겨찾기 토글. 10개 초과 시 false 반환
  Future<bool> toggleFavorite(GasStation station) async {
    final idx = _favorites.indexWhere((f) => f.id == station.id);
    if (idx >= 0) {
      _favorites.removeAt(idx);
    } else {
      if (_favorites.length >= maxFavorites) return false;
      _favorites.add(FavoriteStation.fromGasStation(station));
    }
    await _save();
    notifyListeners();
    return true;
  }

  Future<bool> removeFavorite(String id) async {
    final idx = _favorites.indexWhere((f) => f.id == id);
    if (idx < 0) return false;
    _favorites.removeAt(idx);
    await _save();
    notifyListeners();
    return true;
  }

  /// 즐겨찾기 가격 갱신 — 하루에 한 번만 실제 API 호출
  Future<void> fetchPricesIfNeeded(FuelType fuelType) async {
    if (_favorites.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    final today = _todayStr();
    if (prefs.getString(_priceDateKey) == today) {
      debugPrint('[Favorites] 오늘 이미 가격 갱신됨, 스킵');
      return;
    }

    _loadingPrices = true;
    notifyListeners();

    for (final fav in _favorites) {
      try {
        final nearby = await _opinet.fetchAroundDirect(
          latitude: fav.latitude,
          longitude: fav.longitude,
          radiusM: 500,
          fuelType: fuelType,
        );
        final match = nearby.where((s) => s.id == fav.id).firstOrNull;
        if (match != null) {
          fav.prices = Map.from(match.prices);
          debugPrint('[Favorites] 가격 갱신: ${fav.name} ${match.priceFor(fuelType)}원/L');
        }
      } catch (e) {
        debugPrint('[Favorites] 가격 갱신 오류 (${fav.name}): $e');
      }
    }

    await prefs.setString(_priceDateKey, today);
    await _save();

    _loadingPrices = false;
    notifyListeners();
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    final json = jsonEncode(_favorites.map((f) => f.toJson()).toList());
    await prefs.setString(_prefKey, json);
  }

  String _todayStr() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }
}
