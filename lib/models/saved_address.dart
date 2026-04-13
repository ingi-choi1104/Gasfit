class SavedAddress {
  static const String homeId = 'home';
  static const String workId = 'work';

  final String id;
  final String name;
  final String address;
  final double? lat;
  final double? lng;

  const SavedAddress({
    required this.id,
    required this.name,
    this.address = '',
    this.lat,
    this.lng,
  });

  bool get isDefault => id == homeId || id == workId;
  bool get hasAddress => address.isNotEmpty && lat != null && lng != null;

  SavedAddress copyWith({
    String? name,
    String? address,
    double? lat,
    double? lng,
    bool clearLatLng = false,
  }) {
    return SavedAddress(
      id: id,
      name: name ?? this.name,
      address: address ?? this.address,
      lat: clearLatLng ? null : (lat ?? this.lat),
      lng: clearLatLng ? null : (lng ?? this.lng),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'address': address,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
      };

  factory SavedAddress.fromJson(Map<String, dynamic> json) {
    return SavedAddress(
      id: json['id'] as String,
      name: json['name'] as String,
      address: (json['address'] as String?) ?? '',
      lat: (json['lat'] as num?)?.toDouble(),
      lng: (json['lng'] as num?)?.toDouble(),
    );
  }

  static const SavedAddress defaultHome =
      SavedAddress(id: homeId, name: '집');
  static const SavedAddress defaultWork =
      SavedAddress(id: workId, name: '회사');
}
