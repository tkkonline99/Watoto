import 'package:flutter_test/flutter_test.dart';
import 'package:watoto_mobile/features/library/step_play.dart';

void main() {
  group('resolveDragMode', () {
    test('routes essay/positioning prompts to order sequence rail instead of basket', () {
      expect(
        resolveDragMode(
          action: 'drag',
          interaction: 'drag',
          narration:
              'The introduction tells the main idea and grabs attention. Drag it to the top.',
        ),
        'order',
      );
      expect(
        resolveDragMode(
          action: 'drag',
          interaction: 'drag',
          narration: 'Line up the bears: small, medium, big.',
        ),
        'order',
      );
    });

    test('routes trace prompts to trace canvas and general drag to target', () {
      expect(
        resolveDragMode(
          action: 'drag',
          interaction: 'drag',
          narration: 'Trace the letter A with your finger.',
        ),
        'trace',
      );
      expect(
        resolveDragMode(
          action: 'drag',
          interaction: 'drag',
          narration: 'A baby dog is a puppy. Drag the puppy to the dog.',
        ),
        'basket',
      );
    });
  });
}
