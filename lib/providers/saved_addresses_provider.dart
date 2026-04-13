import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../models/saved_address.dart';

class SavedAddressesProvider extends ChangeNotifier {
  static const _key = 'saved_addresses_v1';
  static const _uuid = Uuid();

  List<SavedAddress> _addresses = [];
  List<SavedAddress> get addresses => List.unmodifiable(_addresses);

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw != null) {
      try {
        final list = jsonDecode(raw) as List;
        _addresses = list
            .map((e) => SavedAddress.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (e) {
        debugPrint('[SavedAddresses] 로드 오류: $e');
        _addresses = [];
      }
    }
    _ensureDefaults();
    notifyListeners();
  }

  void _ensureDefaults() {
    if (!_addresses.any((a) => a.id == SavedAddress.homeId)) {
      _addresses.insert(0, SavedAddress.defaultHome);
    }
    if (!_addresses.any((a) => a.id == SavedAddress.workId)) {
      final homeIdx =
          _addresses.indexWhere((a) => a.id == SavedAddress.homeId);
      _addresses.insert(homeIdx + 1, SavedAddress.defaultWork);
    }
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode(_addresses.map((a) => a.toJson()).toList()),
    );
  }

  Future<void> saveAddress(SavedAddress address) async {
    final idx = _addresses.indexWhere((a) => a.id == address.id);
    if (idx >= 0) {
      _addresses[idx] = address;
    } else {
      _addresses.add(address);
    }
    await _save();
    notifyListeners();
  }

  Future<void> addNew({
    required String name,
    required String address,
    required double lat,
    required double lng,
  }) async {
    final newAddr = SavedAddress(
      id: _uuid.v4(),
      name: name,
      address: address,
      lat: lat,
      lng: lng,
    );
    _addresses.add(newAddr);
    await _save();
    notifyListeners();
  }

  Future<void> removeAddress(String id) async {
    final idx = _addresses.indexWhere((a) => a.id == id);
    if (idx < 0) return;
    if (_addresses[idx].isDefault) return; // defaults cannot be removed
    _addresses.removeAt(idx);
    await _save();
    notifyListeners();
  }
}
