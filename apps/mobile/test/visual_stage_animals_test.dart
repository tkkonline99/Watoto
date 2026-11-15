import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watoto_mobile/core/widgets/stages/stage_scenes.dart';
import 'package:watoto_mobile/features/library/library_models.dart';
import 'package:watoto_mobile/features/library/visual_stage.dart';

void main() {
  testWidgets('bar comparison question renders animal glyphs and bar values',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            height: 220,
            child: VisualStage(
              visual: SceneVisual(
                ref: 'counting.array',
                alt: 'The dog bar reaches 9 and the cat bar reaches 5',
              ),
              fallbackEmoji: '❓',
              data: SceneData(
                count: 4,
                text:
                    'The dog bar reaches 9 and the cat bar reaches 5. How many more dogs?',
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('🐶'), findsOneWidget);
    expect(find.text('🐱'), findsOneWidget);
    expect(find.text('9'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
  });

  testWidgets('counting array for animals renders animal glyphs',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            height: 220,
            child: VisualStage(
              visual: SceneVisual(
                ref: 'counting.array',
                alt: 'How many ducks?',
              ),
              fallbackEmoji: '❓',
              data: SceneData(count: 3, text: 'How many ducks?'),
            ),
          ),
        ),
      ),
    );

    expect(find.text('🦆'), findsNWidgets(3));
  });

  testWidgets('counting array for stones renders stone glyphs', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            height: 220,
            child: VisualStage(
              visual: SceneVisual(
                ref: 'counting.array',
                alt: 'Count the stones. How many?',
              ),
              fallbackEmoji: '❓',
              data: SceneData(count: 4, text: 'Count the stones. How many?'),
            ),
          ),
        ),
      ),
    );

    expect(find.text('🪨'), findsNWidgets(4));
  });
}
