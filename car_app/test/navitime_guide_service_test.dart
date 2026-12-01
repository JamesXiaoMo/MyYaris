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

  test('detectArrivalKind and buildNextManeuverPrompt never say 到目的地直行', () {
    expect(NavitimeGuideService.parseDistanceMeters('残り 350m'), 350);
    expect(NavitimeGuideService.parseDistanceMeters('残り 1.2km'), 1200);

    final byName = NavitimeGuideService.detectArrivalKind(
      nextDestName: '目的地付近',
      nextDestMeters: 400,
      remainingMeters: 420,
      twoAheadDistText: '',
      twoAheadDir: '',
    );
    expect(byName, 'destination');

    final byDist = NavitimeGuideService.detectArrivalKind(
      nextDestName: '',
      nextDestMeters: 350,
      remainingMeters: 380,
      twoAheadDistText: '',
      twoAheadDir: '',
    );
    expect(byDist, 'destination');

    final farPrompt = NavitimeGuideService.buildNextManeuverPrompt(
      nextDestName: '目的地',
      nextDestMeters: 400,
      nextTurnDir: '直行',
      laneText: '请走最左侧车道',
      twoAheadMeters: null,
      twoAheadDir: '',
      traffic: 'smooth',
      isPassedNewIntersection: false,
      arrivalKind: 'destination',
      isCloseApproach: false,
    );
    expect(farPrompt, '前方400米到达目的地。');
    expect(farPrompt.contains('直行'), isFalse);

    final nearPrompt = NavitimeGuideService.buildNextManeuverPrompt(
      nextDestName: '目的地',
      nextDestMeters: 150,
      nextTurnDir: '直行',
      laneText: '',
      twoAheadMeters: null,
      twoAheadDir: '',
      traffic: 'smooth',
      isPassedNewIntersection: false,
      arrivalKind: 'destination',
      isCloseApproach: true,
    );
    expect(nearPrompt, '即将到达目的地，请注意靠边。');
    expect(nearPrompt.contains('直行'), isFalse);

    // Empty turn direction should say 继续前行 rather than hallucinating 直行
    final unknownTurn = NavitimeGuideService.buildNextManeuverPrompt(
      nextDestName: '白子',
      nextDestMeters: 300,
      nextTurnDir: '',
      laneText: '',
      twoAheadMeters: null,
      twoAheadDir: '',
      traffic: 'smooth',
      isPassedNewIntersection: false,
    );
    expect(unknownTurn, '前方300米在白子继续前行。');
  });
}
