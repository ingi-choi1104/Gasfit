import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../providers/favorites_provider.dart';
import '../utils/calculator.dart';
import '../theme/app_theme.dart';

final _won = NumberFormat('#,###', 'ko_KR');
final _dec = NumberFormat('#,###.##', 'ko_KR');

class StationListTile extends StatelessWidget {
  final OptimizationResult result;
  final int rank;
  final bool isRouteMode; // 경로 모드 여부
  final VoidCallback? onTap;

  const StationListTile({
    super.key,
    required this.result,
    required this.rank,
    this.isRouteMode = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final s = result.station;
    final amountMode = result.isAmountMode;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: result.isBestValue
            ? const BorderSide(color: AppTheme.bestValue, width: 2)
            : BorderSide.none,
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 헤더: 순위 + 로고 + 이름 + 브랜드
              Row(
                children: [
                  _RankBadge(rank: rank, isBest: result.isBestValue),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          s.brandName,
                          style: TextStyle(
                            color: Colors.grey[600],
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // 금액 모드: 리터 수 / 리터 모드: 총 비용
                  if (amountMode)
                    _AmountModeScore(result: result)
                  else
                    _LiterModeScore(result: result),
                  // 즐겨찾기 버튼
                  Consumer<FavoritesProvider>(
                    builder: (ctx, favProv, _) {
                      final isFav = favProv.isFavorite(s.id);
                      return IconButton(
                        icon: Icon(
                          isFav ? Icons.star : Icons.star_border,
                          color: isFav ? Colors.amber : Colors.grey[400],
                          size: 22,
                        ),
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        tooltip: isFav ? '즐겨찾기 해제' : '즐겨찾기 추가',
                        onPressed: () async {
                          final ok = await favProv.toggleFavorite(s);
                          if (!ok && ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(
                                content: Text('즐겨찾기는 최대 10개까지 저장 가능합니다.'),
                                duration: Duration(seconds: 2),
                              ),
                            );
                          }
                        },
                      );
                    },
                  ),
                ],
              ),

              const SizedBox(height: 8),
              const Divider(height: 1),
              const SizedBox(height: 8),

              // 상세 정보
              Row(
                children: [
                  _InfoChip(
                    icon: Icons.local_gas_station,
                    label: '${_won.format(result.pricePerLiter)}원/L',
                    subLabel: result.discountPerLiter > 0
                        ? '할인 후 ${_won.format(result.effectivePricePerLiter)}원/L'
                        : null,
                    color: Colors.orange,
                  ),
                  const SizedBox(width: 8),
                  _InfoChip(
                    icon: isRouteMode ? Icons.alt_route : Icons.directions_car,
                    label: isRouteMode
                        ? '우회 ${_dec.format(result.travelDistanceKm)}km'
                        : '${_dec.format(result.travelDistanceKm)}km',
                    subLabel: isRouteMode && result.detourMinutes != null
                        ? '+${result.detourMinutes}분 · ${_won.format(result.roundTripCostWon)}원'
                        : '이동비 ${_won.format(result.roundTripCostWon)}원',
                    color: Colors.blue,
                  ),
                  const SizedBox(width: 8),
                  if (result.appliedDiscount != null)
                    Expanded(
                      child: _InfoChip(
                        icon: Icons.credit_card,
                        label: result.appliedDiscount!.cardName,
                        subLabel:
                            '-${_won.format(result.discountPerLiter)}원/L',
                        color: Colors.purple,
                      ),
                    ),
                ],
              ),

              // 주유비 상세
              const SizedBox(height: 6),
              Text(
                '${_dec.format(result.liters)}L × ${_won.format(result.effectivePricePerLiter)}원 = ${_won.format(result.fuelCostWon)}원',
                style: TextStyle(color: Colors.grey[600], fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiterModeScore extends StatelessWidget {
  final OptimizationResult result;
  const _LiterModeScore({required this.result});

  @override
  Widget build(BuildContext context) {
    final savings = result.savingsWon;
    final hasSavings = savings != null && savings > 0;
    final isLoss = savings != null && savings < 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          '${_won.format(result.totalCostWon)}원',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        if (hasSavings)
          Text(
            '${_won.format(savings)}원 절약',
            style: const TextStyle(
                color: AppTheme.saving, fontSize: 12, fontWeight: FontWeight.w500),
          )
        else if (isLoss)
          Text(
            '${_won.format(-savings!)}원 손해',
            style: const TextStyle(color: AppTheme.losing, fontSize: 12),
          ),
      ],
    );
  }
}

class _AmountModeScore extends StatelessWidget {
  final OptimizationResult result;
  const _AmountModeScore({required this.result});

  @override
  Widget build(BuildContext context) {
    final extra = result.extraLiters ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          '${_dec.format(result.liters)}L',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        if (extra > 0.01)
          Text(
            '+${_dec.format(extra)}L 더',
            style: const TextStyle(
                color: AppTheme.saving, fontSize: 12, fontWeight: FontWeight.w500),
          ),
      ],
    );
  }
}


class _RankBadge extends StatelessWidget {
  final int rank;
  final bool isBest;

  const _RankBadge({required this.rank, required this.isBest});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: isBest ? AppTheme.bestValue : Colors.grey[300],
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Text(
        '$rank',
        style: TextStyle(
          color: isBest ? Colors.white : Colors.grey[700],
          fontWeight: FontWeight.bold,
          fontSize: 14,
        ),
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? subLabel;
  final Color color;

  const _InfoChip({
    required this.icon,
    required this.label,
    this.subLabel,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: color,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (subLabel != null)
                    Text(
                      subLabel!,
                      style: TextStyle(fontSize: 10, color: color.withValues(alpha: 0.8)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
