import 'package:flutter_test/flutter_test.dart';
import 'package:my_yaris/services/navitime_guide_service.dart';

void main() {
  test('formatNaturalLaneGuidance avoids 第几车道 phrasing', () {
    expect(
      NavitimeGuideService.formatNaturalLaneGuidance(3, [1]),
      '请走最左侧车道',
    );
    expect(
      NavitimeGuideService.formatNaturalLaneGuidance(3, [3]),
      '请走最右侧车道',
    );
    expect(
      NavitimeGuideService.formatNaturalLaneGuidance(3, [2]),
      '请走中间车道',
    );
    expect(
      NavitimeGuideService.formatNaturalLaneGuidance(3, [1, 2]),
      '请走左侧两车道',
    );
    expect(
      NavitimeGuideService.formatNaturalLaneGuidance(3, [2, 3]),
      '请走右侧两车道',
    );
    expect(
      NavitimeGuideService.formatNaturalLaneGuidance(3, [1, 2, 3]),
      '各车道均可通行',
    );
    expect(
      NavitimeGuideService.formatNaturalLaneGuidance(
        null,
        null,
        fallbackSummary: '共3条车道，请走最右侧第3车道',
      ),
      '请走最右侧车道',
    );
  });

  test('buildNextManeuverPrompt focuses on next and two-ahead turns with natural lane info', () {
    final text = NavitimeGuideService.buildNextManeuverPrompt(
      nextDestName: '新倉',
      nextDestMeters: 650,
      nextTurnDir: '右转',
      laneText: '请走最右侧车道',
      twoAheadMeters: 200,
      twoAheadDir: '左转',
      traffic: 'smooth',
      isPassedNewIntersection: true,
    );
    expect(text, '下一路口，前方650米在新倉右转，请走最右侧车道，之后200米后左转。');
    expect(text.contains('第'), isFalse);
  });

  test('isOver150PercentSpeedLimit triggers strictly above 150% of limit', () {
    expect(NavitimeGuideService.isOver150PercentSpeedLimit(60.0, 40), isFalse);
    expect(NavitimeGuideService.isOver150PercentSpeedLimit(60.5, 40), isTrue);
    expect(NavitimeGuideService.isOver150PercentSpeedLimit(90.0, 60), isFalse);
    expect(NavitimeGuideService.isOver150PercentSpeedLimit(91.0, 60), isTrue);
    expect(NavitimeGuideService.isOver150PercentSpeedLimit(120.0, 80), isFalse);
    expect(NavitimeGuideService.isOver150PercentSpeedLimit(121.0, 80), isTrue);
  });
}
