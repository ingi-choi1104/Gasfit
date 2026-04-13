import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:showcaseview/showcaseview.dart';

// ─── 튜토리얼 공통 스타일 ────────────────────────────────────
const _kTooltipBg = Color(0xFF1A2332);         // 다크 네이비
const _kTitleColor = Color(0xFF80DEEA);         // 밝은 시안
const _kDescColor = Color(0xFFB0BEC5);          // 소프트 블루그레이

/// 통일된 다크 스타일이 적용된 Showcase 헬퍼.
/// 모든 화면에서 이 함수를 사용해 일관된 튜토리얼 외형을 유지합니다.
Showcase tutorialCard({
  required GlobalKey key,
  required String title,
  required String description,
  bool disableDefaultTargetGestures = false,
  required Widget child,
}) =>
    Showcase(
      key: key,
      title: title,
      description: description,
      disableDefaultTargetGestures: disableDefaultTargetGestures,
      tooltipBackgroundColor: _kTooltipBg,
      textColor: _kDescColor,
      titleTextStyle: GoogleFonts.jua(
        color: _kTitleColor,
        fontWeight: FontWeight.bold,
        fontSize: 15,
        letterSpacing: 0.4,
      ),
      descTextStyle: GoogleFonts.jua(
        color: _kDescColor,
        fontSize: 13,
        height: 1.65,
      ),
      overlayColor: Colors.black,
      overlayOpacity: 0.82,
      tooltipBorderRadius: BorderRadius.circular(16),
      child: child,
    );

/// 튜토리얼 진행 중 화면 하단에 항상 표시되는 컨트롤 바
/// - 다시 보지 않기 체크박스
/// - 현재 단계 표시 (예: 1 / 6)
/// - 건너뛰기 버튼
class TutorialSkipBar extends StatefulWidget {
  /// SharedPreferences에 저장될 키 (화면별로 다르게 지정)
  final String prefKey;

  /// 전체 단계 수
  final int totalSteps;

  /// 현재 단계를 추적하는 ValueNotifier (ShowCaseWidget.onStart 에서 업데이트)
  final ValueNotifier<int> currentStepNotifier;

  const TutorialSkipBar({
    super.key,
    required this.prefKey,
    required this.totalSteps,
    required this.currentStepNotifier,
  });

  @override
  State<TutorialSkipBar> createState() => _TutorialSkipBarState();
}

class _TutorialSkipBarState extends State<TutorialSkipBar> {
  bool _dontShowAgain = false;
  bool _skipping = false;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: widget.currentStepNotifier,
      builder: (context, step, _) {
        return Card(
          elevation: 8,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.max,
              children: [
                // 다시 보지 않기 체크박스
                Checkbox(
                  value: _dontShowAgain,
                  onChanged: (v) =>
                      setState(() => _dontShowAgain = v ?? false),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
                GestureDetector(
                  onTap: () =>
                      setState(() => _dontShowAgain = !_dontShowAgain),
                  child: const Text(
                    '다시 보지 않기',
                    style: TextStyle(fontSize: 13),
                  ),
                ),

                const Spacer(),

                // 단계 표시
                Text(
                  '$step / ${widget.totalSteps}',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey[600],
                    fontWeight: FontWeight.w500,
                  ),
                ),

                const SizedBox(width: 12),

                // 건너뛰기 버튼
                FilledButton.tonal(
                  onPressed: _skipping ? null : _skip,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 6),
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    '건너뛰기',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _skip() async {
    if (_skipping) return;
    setState(() => _skipping = true);

    if (_dontShowAgain) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(widget.prefKey, true);
    }

    ShowcaseView.get().dismiss();
  }
}
