import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/favorite_station.dart';
import '../providers/favorites_provider.dart';
import '../providers/settings_provider.dart';
import '../widgets/banner_ad_widget.dart';

final _won = NumberFormat('#,###', 'ko_KR');

class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key});

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  @override
  void initState() {
    super.initState();
    // 화면 진입 시 가격 갱신 (하루 1회만 실제 API 호출)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final favProv = context.read<FavoritesProvider>();
      final fuelType = context.read<SettingsProvider>().settings.preferredFuel;
      favProv.fetchPricesIfNeeded(fuelType);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Consumer2<FavoritesProvider, SettingsProvider>(
      builder: (context, favProv, settingsProv, _) {
        final favorites = favProv.favorites;
        final fuelType = settingsProv.settings.preferredFuel;

        return Scaffold(
          appBar: AppBar(
            title: Text(
              '즐겨찾기 (${favorites.length}/${FavoritesProvider.maxFavorites})',
            ),
            actions: [
              if (favProv.loadingPrices)
                const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: favorites.isEmpty
                    ? _EmptyFavorites()
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        itemCount: favorites.length,
                        itemBuilder: (_, i) => _FavoriteTile(
                          station: favorites[i],
                          fuelType: fuelType,
                          onRemove: () => favProv.removeFavorite(favorites[i].id),
                        ),
                      ),
              ),
              const BannerAdWidget(),
            ],
          ),
        );
      },
    );
  }
}

class _FavoriteTile extends StatelessWidget {
  final FavoriteStation station;
  final dynamic fuelType;
  final VoidCallback onRemove;

  const _FavoriteTile({
    required this.station,
    required this.fuelType,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final price = station.priceFor(fuelType);

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            // 브랜드 컬러 인디케이터
            Container(
              width: 4,
              height: 48,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 12),
            // 정보
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          station.name,
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (price != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.orange.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${_won.format(price)}원/L',
                            style: const TextStyle(
                              color: Colors.orange,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                        )
                      else
                        Text(
                          '가격 정보 없음',
                          style: TextStyle(
                              color: Colors.grey[400], fontSize: 12),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    station.brandName,
                    style:
                        TextStyle(color: Colors.grey[600], fontSize: 12),
                  ),
                  if (station.address.isNotEmpty)
                    Text(
                      station.address,
                      style:
                          TextStyle(color: Colors.grey[500], fontSize: 11),
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            // 삭제 버튼
            IconButton(
              icon: const Icon(Icons.star, color: Colors.amber),
              tooltip: '즐겨찾기 해제',
              onPressed: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (_) => AlertDialog(
                    title: const Text('즐겨찾기 해제'),
                    content:
                        Text('${station.name}을(를) 즐겨찾기에서 제거할까요?'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('취소'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('제거'),
                      ),
                    ],
                  ),
                );
                if (confirmed == true) onRemove();
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyFavorites extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.star_border, size: 64, color: Colors.grey[400]),
            const SizedBox(height: 16),
            Text(
              '즐겨찾기한 주유소가 없습니다.\n주유소 목록에서 ★를 눌러 추가하세요.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey[600], fontSize: 15),
            ),
          ],
        ),
      );
}
