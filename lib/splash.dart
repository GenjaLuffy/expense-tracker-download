import 'package:flutter/material.dart';

import 'main.dart';

/// How long the opening animation stays before the app appears.
const splashDuration = Duration(milliseconds: 1800);

/// The logo pops in, rings spread out from it and the name slides up.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  late final logo = CurvedAnimation(parent: controller, curve: const Interval(0, .55, curve: Curves.easeOutBack));
  late final rings = CurvedAnimation(parent: controller, curve: const Interval(.2, 1, curve: Curves.easeOut));
  late final title = CurvedAnimation(parent: controller, curve: const Interval(.4, .8, curve: Curves.easeOutCubic));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Respect the phone's "remove animations" setting.
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.value = 1;
    } else if (!controller.isAnimating && !controller.isCompleted) {
      controller.forward();
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Widget ring(double progress) => Opacity(
    opacity: (1 - progress) * .5,
    child: Container(
      width: 120 + 180 * progress,
      height: 120 + 180 * progress,
      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: brandGradient),
      ),
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) => Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 300,
              height: 300,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  ring(rings.value),
                  ring((rings.value - .25).clamp(0, 1) / .75),
                  Transform.scale(
                    scale: logo.value,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(32),
                      child: Image.asset('assets/app_icon.png', width: 120, height: 120, fit: BoxFit.cover),
                    ),
                  ),
                ],
              ),
            ),
            Opacity(
              opacity: title.value,
              child: Transform.translate(
                offset: Offset(0, 24 * (1 - title.value)),
                child: const Column(
                  children: [
                    Text('Expenses Tracker', style: TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800)),
                    SizedBox(height: 6),
                    Text('Track money, fuel and rides', style: TextStyle(color: Colors.white70)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
