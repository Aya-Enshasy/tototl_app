import 'package:flutter/material.dart';

/// Lightweight animated placeholder for GET requests that are still being
/// recovered after transient 429/5xx responses. No network logic lives here.
/// The loading state ends only when the calling screen receives data or a
/// terminal error after the bounded retry policy has been exhausted.
class NetworkShimmer extends StatefulWidget {
  const NetworkShimmer({
    super.key,
    required this.height,
    this.width = double.infinity,
    this.radius = 14,
  });

  final double height;
  final double width;
  final double radius;

  @override
  State<NetworkShimmer> createState() => _NetworkShimmerState();
}

class _NetworkShimmerState extends State<NetworkShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (_, __) {
        final offset = -2.2 + _controller.value * 4.4;
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            gradient: LinearGradient(
              begin: Alignment(offset - 1, 0),
              end: Alignment(offset + 1, 0),
              stops: const [0.0, 0.48, 1.0],
              colors: const [
                Color(0xFFE9EFF2),
                Color(0xFFF9FCFD),
                Color(0xFFE9EFF2),
              ],
            ),
          ),
        );
      },
    );
  }
}
