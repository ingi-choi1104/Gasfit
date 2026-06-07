import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import '../services/ad_helper.dart';

class NativeAdListItem extends StatefulWidget {
  const NativeAdListItem({super.key});

  @override
  State<NativeAdListItem> createState() => _NativeAdListItemState();
}

class _NativeAdListItemState extends State<NativeAdListItem>
    with AutomaticKeepAliveClientMixin {
  NativeAd? _ad;
  bool _loaded = false;
  bool _failed = false;   // 로드 실패 여부를 별도 추적

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _ad = NativeAd(
      adUnitId: AdHelper.nativeAdUnitId,
      listener: NativeAdListener(
        onAdLoaded: (_) {
          if (mounted) setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, error) {
          debugPrint('[NativeAd] 로드 실패: $error');
          ad.dispose();
          if (mounted) setState(() { _ad = null; _failed = true; });
        },
      ),
      request: const AdRequest(),
      nativeTemplateStyle: NativeTemplateStyle(
        templateType: TemplateType.small,
        mainBackgroundColor: Colors.white,
        cornerRadius: 12.0,
        callToActionTextStyle: NativeTemplateTextStyle(
          textColor: Colors.white,
          backgroundColor: const Color(0xFF2E7D32),
          style: NativeTemplateFontStyle.bold,
          size: 13.0,
        ),
        primaryTextStyle: NativeTemplateTextStyle(
          textColor: Colors.black87,
          backgroundColor: Colors.transparent,
          style: NativeTemplateFontStyle.bold,
          size: 14.0,
        ),
        secondaryTextStyle: NativeTemplateTextStyle(
          textColor: const Color(0xFF757575),
          backgroundColor: Colors.transparent,
          style: NativeTemplateFontStyle.normal,
          size: 12.0,
        ),
      ),
    )..load();
  }

  @override
  void dispose() {
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    // 로드 실패 → 슬롯 자체를 숨김 (플레이스홀더 잔류 방지)
    if (_failed) return const SizedBox.shrink();

    // 아직 로딩 중 → 동일 높이 플레이스홀더
    if (!_loaded) return _AdPlaceholder();

    // ClipRRect + AdWidget(PlatformView) 조합은 렌더링 왜곡(블러)을 일으킴.
    // Card의 clipBehavior로 대체해 플랫폼 뷰 위에 별도 clip 레이어를 얹지 않음.
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.antiAlias,
      elevation: 1,
      child: SizedBox(height: 90, child: AdWidget(ad: _ad!)),
    );
  }
}

/// 광고 로딩 중 보여줄 플레이스홀더 — 주유소 카드와 높이를 맞춤
class _AdPlaceholder extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      elevation: 1,
      child: SizedBox(
        height: 90,
        child: Row(
          children: [
            const SizedBox(width: 12),
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: Colors.grey[200],
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    height: 14,
                    width: 120,
                    decoration: BoxDecoration(
                      color: Colors.grey[200],
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    height: 11,
                    width: 80,
                    decoration: BoxDecoration(
                      color: Colors.grey[200],
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              margin: const EdgeInsets.only(right: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.grey[200],
                borderRadius: BorderRadius.circular(6),
              ),
              child: const SizedBox(width: 40, height: 13),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── 광고 삽입 헬퍼 ────────────────────────────────────────────
//
// 패턴: 주유소 4개 → 5번째 슬롯이 광고 → 주유소 4개 → 광고 → ...
//
// 인덱스 예시 (주유소 8개):
//   0→주유소0, 1→주유소1, 2→주유소2, 3→주유소3,
//   4→광고,
//   5→주유소4, 6→주유소5, 7→주유소6, 8→주유소7,
//   9→광고

/// [index]가 광고 슬롯인지 반환. (5, 10, 15, …번째 = index 4, 9, 14…)
bool isAdSlot(int index) => (index + 1) % 5 == 0;

/// 인터리브 인덱스 → 실제 주유소 인덱스.
int stationIndexOf(int index) => index - index ~/ 5;

/// 주유소 4개마다 광고 1개 삽입 시 총 아이템 수.
int adInterleavedCount(int stationCount) => stationCount + stationCount ~/ 4;
