import 'fuel_type.dart';
import 'card_discount.dart';
import '../utils/coord_converter.dart';

const Map<String, String> brandNames = {
  'SKE': 'SK에너지',
  'GSC': 'GS칼텍스',
  'HDO': '현대오일뱅크',
  'SOL': 'S-OIL',
  'RTO': 'E1',
  'RTX': 'SK가스',
  'NHO': '농협',
  'ALT': '알뜰주유소',
  'ETC': '기타',
};

class GasStation {
  final String id;
  final String name;
  final String brandCode;
  final double latitude;
  final double longitude;
  String address;
  String? tel;
  bool? carWashYn;
  final Map<FuelType, double> prices;

  // 상세 정보 로드 여부
  bool detailLoaded = false;

  // 계산 후 채워지는 필드
  double? distanceKm;
  double? effectivePricePerLiter;
  double? travelCostWon;
  double? totalCostWon;
  double? savingsVsBaseline;
  CardDiscount? appliedDiscount;

  GasStation({
    required this.id,
    required this.name,
    required this.brandCode,
    required this.latitude,
    required this.longitude,
    required this.address,
    required this.prices,
  });

  String get brandName => brandNames[brandCode] ?? brandCode;

  double? priceFor(FuelType fuelType) => prices[fuelType];

  Map<String, dynamic> toCacheJson() => {
        'id': id,
        'name': name,
        'brandCode': brandCode,
        'lat': latitude,
        'lng': longitude,
        'address': address,
        'prices': prices.map((k, v) => MapEntry(k.index.toString(), v)),
      };

  factory GasStation.fromCacheJson(Map<String, dynamic> json) => GasStation(
        id: json['id'] as String,
        name: json['name'] as String,
        brandCode: json['brandCode'] as String,
        latitude: (json['lat'] as num).toDouble(),
        longitude: (json['lng'] as num).toDouble(),
        address: json['address'] as String,
        prices: (json['prices'] as Map<String, dynamic>).map(
          (k, v) => MapEntry(FuelType.values[int.parse(k)], (v as num).toDouble()),
        ),
      );

  factory GasStation.fromJson(Map<String, dynamic> json, FuelType fuelType) {
    final price = double.tryParse(json['PRICE']?.toString() ?? '0') ?? 0;
    final kx = double.tryParse(json['GIS_X_COOR']?.toString() ?? '0') ?? 0;
    final ky = double.tryParse(json['GIS_Y_COOR']?.toString() ?? '0') ?? 0;
    final wgs = (kx > 0 && ky > 0) ? CoordConverter.katecToWgs84(kx, ky) : null;
    return GasStation(
      id: json['UNI_ID']?.toString() ?? '',
      name: json['OS_NM']?.toString() ?? '알 수 없음',
      brandCode: json['POLL_DIV_CD']?.toString() ?? 'ETC',
      latitude: wgs?.lat ?? 0,
      longitude: wgs?.lon ?? 0,
      address: json['NEW_ADR']?.toString() ?? json['VAN_ADR']?.toString() ?? '',
      prices: {if (price > 0) fuelType: price},
    );
  }
}
