import 'fuel_type.dart';
import 'gas_station.dart';

class FavoriteStation {
  final String id;
  final String name;
  final String brandCode;
  final double latitude;
  final double longitude;
  final String address;
  Map<FuelType, double> prices;

  FavoriteStation({
    required this.id,
    required this.name,
    required this.brandCode,
    required this.latitude,
    required this.longitude,
    required this.address,
    required this.prices,
  });

  factory FavoriteStation.fromGasStation(GasStation s) => FavoriteStation(
        id: s.id,
        name: s.name,
        brandCode: s.brandCode,
        latitude: s.latitude,
        longitude: s.longitude,
        address: s.address,
        prices: Map.from(s.prices),
      );

  String get brandName => brandNames[brandCode] ?? brandCode;

  double? priceFor(FuelType fuelType) => prices[fuelType];

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'brandCode': brandCode,
        'lat': latitude,
        'lng': longitude,
        'address': address,
        'prices': prices.map((k, v) => MapEntry(k.index.toString(), v)),
      };

  factory FavoriteStation.fromJson(Map<String, dynamic> json) => FavoriteStation(
        id: json['id'] as String,
        name: json['name'] as String,
        brandCode: json['brandCode'] as String,
        latitude: (json['lat'] as num).toDouble(),
        longitude: (json['lng'] as num).toDouble(),
        address: json['address']?.toString() ?? '',
        prices: ((json['prices'] as Map<String, dynamic>?) ?? {}).map(
          (k, v) => MapEntry(FuelType.values[int.parse(k)], (v as num).toDouble()),
        ),
      );
}
