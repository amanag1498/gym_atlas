import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_flutter_core/gym_flutter_core.dart';

void main() {
  testWidgets('startup loader uses the Atlas mark and shared launch headline', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: BrandedStartupLoader(audience: 'Trainer', animateEntrance: true),
      ),
    );

    expect(
      find.byKey(const ValueKey('startup-loader-animation')),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName ==
                'assets/branding/gym_atlas_mark.png',
      ),
      findsOneWidget,
    );
    expect(find.text('Start your'), findsOneWidget);
    expect(find.text('fitness'), findsOneWidget);
    expect(find.text('Atlas'), findsOneWidget);
    expect(find.text('journey'), findsOneWidget);
    final fitness = tester.getCenter(find.text('fitness'));
    expect(tester.getCenter(find.text('Start your')).dy, fitness.dy);
    expect(tester.getCenter(find.text('journey')).dy, fitness.dy);
    final atlas = tester.getCenter(find.text('Atlas'));
    final logo = tester.getCenter(find.byType(Image));
    expect(logo.dy, lessThan(atlas.dy));
    expect(atlas.dy, lessThan(fitness.dy));
    expect(atlas.dx, closeTo(fitness.dx, 0.01));
    expect(logo.dx, closeTo(atlas.dx, 0.01));
    expect(logo.dx, closeTo(tester.getCenter(find.byType(Scaffold)).dx, 0.01));
    final fitnessBounds = tester.getRect(find.text('fitness'));
    final leadingGap =
        fitnessBounds.left - tester.getRect(find.text('Start your')).right;
    final trailingGap =
        tester.getRect(find.text('journey')).left - fitnessBounds.right;
    expect(leadingGap, greaterThan(0));
    expect(leadingGap, closeTo(trailingGap, 0.01));
    expect(
      find.bySemanticsLabel(
        'Gym Atlas Coach is getting ready. Start your Atlas journey.',
      ),
      findsOneWidget,
    );

    final strike = find.descendant(
      of: find.byType(BrandedStartupLoader),
      matching: find.byType(FractionallySizedBox),
    );
    String typedText(String text) {
      final heading = tester.widget<Text>(find.text(text));
      return (heading.textSpan! as TextSpan).children!.first.toPlainText();
    }

    final mark = find.descendant(
      of: find.byType(BrandedStartupLoader),
      matching: find.byType(Opacity),
    );
    expect(typedText('Start your'), isEmpty);
    expect(tester.widget<FractionallySizedBox>(strike).widthFactor, 0);
    await tester.pump(const Duration(milliseconds: 150));
    expect(typedText('Start your'), 'Start');
    expect(tester.getCenter(find.text('fitness')), fitness);
    await tester.pump(const Duration(milliseconds: 600));
    expect(typedText('Start your'), 'Start your');
    expect(typedText('fitness'), 'fitness');
    expect(typedText('journey'), 'journey');
    expect(typedText('Atlas'), isEmpty);
    expect(tester.widget<FractionallySizedBox>(strike).widthFactor, 0);
    expect(tester.widget<Opacity>(mark).opacity, 0);

    await tester.pump(const Duration(milliseconds: 125));
    expect(
      tester.widget<FractionallySizedBox>(strike).widthFactor,
      inExclusiveRange(0, 1),
    );
    expect(typedText('Atlas'), isEmpty);
    expect(tester.widget<Opacity>(mark).opacity, 0);

    await tester.pump(const Duration(milliseconds: 285));
    expect(tester.widget<FractionallySizedBox>(strike).widthFactor, 1);
    expect(typedText('Atlas'), 'At');
    expect(tester.widget<Opacity>(mark).opacity, 1);
  });

  testWidgets('startup loader respects reduced motion', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(320, 568),
            padding: EdgeInsets.only(left: 18),
            textScaler: TextScaler.linear(1.8),
            disableAnimations: true,
          ),
          child: BrandedStartupLoader(animateEntrance: true),
        ),
      ),
    );

    expect(
      find.byKey(const ValueKey<String>('startup-loader-animation')),
      findsNothing,
    );
    expect(find.text('Atlas'), findsOneWidget);
    expect(tester.getCenter(find.byType(Image)).dx, closeTo(160, 0.01));
    expect(tester.getCenter(find.text('fitness')).dx, closeTo(160, 0.01));
    final opening = find.descendant(
      of: find.text('Start your'),
      matching: find.byType(RichText),
    );
    final paragraph = tester.renderObject<RenderParagraph>(opening);
    final your = paragraph.getBoxesForSelection(
      const TextSelection(baseOffset: 6, extentOffset: 10),
    );
    expect(your, isNotEmpty);
    expect(your.last.right, lessThanOrEqualTo(paragraph.size.width + .01));
  });

  testWidgets('splash appears at launch and then reveals the app', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: BrandedStartupSplash(
          audience: 'Member',
          child: Scaffold(body: Text('Member home')),
        ),
      ),
    );

    expect(find.text('Atlas'), findsOneWidget);
    expect(find.text('Member home'), findsNothing);

    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.text('Atlas'), findsOneWidget);
    expect(find.text('Member home'), findsNothing);

    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Member home'), findsOneWidget);
    expect(find.text('Atlas'), findsNothing);
  });
}
