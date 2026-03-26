import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../models/user_settings.dart';
import '../models/card_discount.dart';
import '../models/fuel_type.dart';

class SettingsProvider extends ChangeNotifier {
  static const _key = 'user_settings';

  UserSettings _settings = const UserSettings();
  bool _loaded = false;

  UserSettings get settings => _settings;
  bool get loaded => _loaded;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final json = prefs.getString(_key);
    if (json != null) {
      try {
        _settings = UserSettings.fromJson(jsonDecode(json) as Map<String, dynamic>);
      } catch (_) {
        _settings = const UserSettings();
      }
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(_settings.toJson()));
  }

  Future<void> updateFuelEfficiency(double value) async {
    _settings = _settings.copyWith(fuelEfficiency: value);
    notifyListeners();
    await _save();
  }

  Future<void> updatePreferredFuel(FuelType fuel) async {
    _settings = _settings.copyWith(preferredFuel: fuel);
    notifyListeners();
    await _save();
  }

  Future<void> updateSearchRadius(int km) async {
    _settings = _settings.copyWith(searchRadiusKm: km);
    notifyListeners();
    await _save();
  }


  Future<void> updatePlannedAmount({
    bool? fillByLiters,
    double? liters,
    double? amountWon,
  }) async {
    _settings = _settings.copyWith(
      fillByLiters: fillByLiters,
      plannedLiters: liters,
      plannedAmountWon: amountWon,
    );
    notifyListeners();
    await _save();
  }

  Future<void> updatePreferredNavi(NaviApp navi) async {
    _settings = _settings.copyWith(preferredNavi: navi);
    notifyListeners();
    await _save();
  }

  Future<void> addDiscount(CardDiscount discount) async {
    final newList = [..._settings.discounts, discount];
    _settings = _settings.copyWith(discounts: newList);
    notifyListeners();
    await _save();
  }

  Future<void> updateDiscount(CardDiscount discount) async {
    final newList = _settings.discounts
        .map((d) => d.id == discount.id ? discount : d)
        .toList();
    _settings = _settings.copyWith(discounts: newList);
    notifyListeners();
    await _save();
  }

  Future<void> removeDiscount(String id) async {
    final newList = _settings.discounts.where((d) => d.id != id).toList();
    _settings = _settings.copyWith(discounts: newList);
    notifyListeners();
    await _save();
  }

  Future<void> updateSelectedBrands(Set<String> brands) async {
    _settings = _settings.copyWith(selectedBrands: brands);
    notifyListeners();
    await _save();
  }

  String generateId() => const Uuid().v4();
}
