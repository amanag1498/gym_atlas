import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Keeps the branded animation visible briefly on every cold app launch.
class BrandedStartupSplash extends StatefulWidget {
  const BrandedStartupSplash({
    super.key,
    required this.audience,
    required this.child,
    this.minimumDuration = const Duration(milliseconds: 1700),
  });

  final String audience;
  final Widget child;
  final Duration minimumDuration;

  @override
  State<BrandedStartupSplash> createState() => _BrandedStartupSplashState();
}

class _BrandedStartupSplashState extends State<BrandedStartupSplash> {
  Timer? _timer;
  bool _showSplash = true;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.minimumDuration, () {
      if (mounted) setState(() => _showSplash = false);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 280),
      child: _showSplash
          ? BrandedStartupLoader(
              key: const ValueKey<String>('startup-splash'),
              audience: widget.audience,
              animateEntrance: true,
            )
          : KeyedSubtree(
              key: const ValueKey<String>('startup-content'),
              child: widget.child,
            ),
    );
  }
}

/// The launch artwork shared by Member, Coach, and Admin.
class BrandedStartupLoader extends StatefulWidget {
  const BrandedStartupLoader({
    super.key,
    this.audience = 'Member',
    this.animateEntrance = false,
  });

  final String audience;
  final bool animateEntrance;

  @override
  State<BrandedStartupLoader> createState() => _BrandedStartupLoaderState();
}

class _BrandedStartupLoaderState extends State<BrandedStartupLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.animateEntrance && !MediaQuery.disableAnimationsOf(context)) {
      if (_entrance.isDismissed) _entrance.forward();
    } else {
      _entrance.value = 1;
    }
  }

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appName = switch (widget.audience.toLowerCase()) {
      'trainer' => 'Gym Atlas Coach',
      'admin' => 'Gym Atlas Admin',
      _ => 'Gym Atlas',
    };
    final padding = MediaQuery.paddingOf(context);
    final sideInset = math.max(padding.left, padding.right);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: const Color(0xFF090E18),
        body: Semantics(
          label: '$appName is getting ready. Start your Atlas journey.',
          liveRegion: true,
          child: ExcludeSemantics(
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(0, -0.08),
                  radius: 0.68,
                  colors: [
                    Color(0xFF1A2942),
                    Color(0xFF111C2D),
                    Color(0xFF090E18),
                  ],
                  stops: [0, 0.48, 1],
                ),
              ),
              child: SizedBox.expand(
                child: SafeArea(
                  left: false,
                  right: false,
                  child: Center(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.symmetric(
                        horizontal: 24 + sideInset,
                        vertical: 24,
                      ),
                      child: _LaunchArtwork(
                        entrance:
                            widget.animateEntrance &&
                                !MediaQuery.disableAnimationsOf(context)
                            ? _entrance
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LaunchArtwork extends StatelessWidget {
  const _LaunchArtwork({this.entrance});

  final Animation<double>? entrance;

  static const _opening = 'Start your';
  static const _fitness = 'fitness';
  static const _closing = 'journey';
  static const _atlas = 'Atlas';
  static const _accent = Color(0xFFBBD0FA);
  static const _headline = TextStyle(
    color: Color(0xFFF4F6FB),
    fontSize: 25,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.35,
    height: 1.15,
  );
  static const _atlasSize = 31.0;

  @override
  Widget build(BuildContext context) {
    final textScaler = MediaQuery.textScalerOf(context);
    final locale = Localizations.maybeLocaleOf(context);
    final headlineStyle = DefaultTextStyle.of(context).style.merge(_headline);
    double wordWidth(String text) => TextPainter.computeWidth(
      text: TextSpan(text: text, style: headlineStyle),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      locale: locale,
      maxLines: 1,
    );

    final sideWidth = math
        .max(wordWidth(_opening), wordWidth(_closing))
        .ceilToDouble();
    final animation = entrance;
    if (animation == null) return _frame(1, textScaler, sideWidth);

    return AnimatedBuilder(
      key: const ValueKey('startup-loader-animation'),
      animation: animation,
      builder: (context, child) =>
          _frame(animation.value, textScaler, sideWidth),
    );
  }

  Widget _frame(double progress, TextScaler textScaler, double sideWidth) {
    final wordGap = textScaler.scale(9);
    final markSize = textScaler.scale(98);
    final logoGap = textScaler.scale(4);
    final lockupHeight = markSize + logoGap + textScaler.scale(_atlasSize + 6);
    final sentenceLength =
        _opening.length + _fitness.length + _closing.length + 2;
    final sentenceProgress = const Interval(0, 0.49).transform(progress);
    final typedLength = (sentenceProgress * sentenceLength).floor();
    final strike = const Interval(
      0.51,
      0.65,
      curve: Curves.easeInOut,
    ).transform(progress);
    final atlasProgress = const Interval(0.65, 0.91).transform(progress);
    final markOpacity = const Interval(
      0.65,
      0.76,
      curve: Curves.easeOut,
    ).transform(progress);
    final markPop = const Interval(
      0.65,
      0.90,
      curve: Curves.easeOutBack,
    ).transform(progress);
    final reflection = const Interval(
      0.76,
      0.98,
      curve: Curves.easeInOut,
    ).transform(progress);
    final reflectionX = -1.8 + 3.6 * reflection;

    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Padding(
        padding: EdgeInsets.only(top: lockupHeight),
        child: DefaultTextStyle.merge(
          style: _headline,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            textDirection: TextDirection.ltr,
            children: [
              SizedBox(
                width: sideWidth,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: _typedText(_opening, typedLength),
                ),
              ),
              SizedBox(width: wordGap),
              Stack(
                clipBehavior: Clip.none,
                children: [
                  _typedText(
                    _fitness,
                    typedLength - _opening.length - 1,
                    style: TextStyle(
                      color: Color.lerp(
                        _headline.color,
                        const Color(0xFF94A1B8),
                        strike,
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: strike,
                      child: const Center(
                        child: Divider(
                          color: _accent,
                          thickness: 1.5,
                          height: 2,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: -markSize / 2,
                    right: -markSize / 2,
                    top: -lockupHeight,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Opacity(
                          opacity: markOpacity,
                          child: Transform.scale(
                            scale: 0.82 + 0.18 * markPop,
                            child: ShaderMask(
                              blendMode: BlendMode.srcATop,
                              shaderCallback: (bounds) => LinearGradient(
                                begin: Alignment(reflectionX - 0.38, 0.22),
                                end: Alignment(reflectionX + 0.38, -0.22),
                                colors: const [
                                  Colors.transparent,
                                  Color(0x56FCF8EF),
                                  Colors.transparent,
                                ],
                              ).createShader(bounds),
                              child: Image.asset(
                                'assets/branding/gym_atlas_mark.png',
                                package: 'gym_flutter_core',
                                width: markSize,
                                height: markSize,
                                fit: BoxFit.contain,
                                filterQuality: FilterQuality.high,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(height: logoGap),
                        _typedText(
                          _atlas,
                          (atlasProgress * _atlas.length).floor(),
                          style: const TextStyle(
                            color: Color(0xFFE2EDFF),
                            fontSize: _atlasSize,
                            fontStyle: FontStyle.italic,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.75,
                            height: 1,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(width: wordGap),
              SizedBox(
                width: sideWidth,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _typedText(
                    _closing,
                    typedLength - _opening.length - _fitness.length - 2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Text _typedText(String text, int typedLength, {TextStyle? style}) {
    final visibleLength = typedLength.clamp(0, text.length);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: text.substring(0, visibleLength)),
          // Reserve the final width so the words stay aligned as they type.
          TextSpan(
            text: text.substring(visibleLength),
            style: const TextStyle(color: Colors.transparent),
          ),
        ],
      ),
      style: style,
      textDirection: TextDirection.ltr,
      maxLines: 1,
    );
  }
}
