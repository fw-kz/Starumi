import 'package:kazumi/utils/constants.dart';
import 'package:kazumi/utils/platform.dart';

/// How much work goes into a sharper picture. Every level but [off] redraws the
/// video at the size of the screen and sharpens the outlines.
enum SuperResolutionMode {
  off(
    storageValue: 1,
    label: 'Off',
  ),
  sharpen(
    storageValue: 4,
    label: 'Sharpen',
    description: 'Crisper outlines',
    shaders: mpvShadersSharpen,
  ),
  efficiency(
    storageValue: 2,
    label: 'Efficient',
    description: 'Sharper and larger',
    shaders: mpvShadersEfficient,
  ),
  quality(
    storageValue: 3,
    label: 'Quality',
    description: 'Smooth and razor sharp',
    shaders: mpvShadersQuality,
  ),
  ultra(
    storageValue: 5,
    label: 'Ultra',
    description: 'In 4K, for a strong PC',
    shaders: mpvShadersUltra,
  );

  const SuperResolutionMode({
    required this.storageValue,
    required this.label,
    this.description,
    this.shaders = const [],
  });

  final int storageValue;
  final String label;
  final String? description;

  /// The files that draw this level, in the order they run.
  final List<String> shaders;

  bool get isOn => this != off;

  /// There is a stronger one to choose, which draws in 4K.
  bool get offersMore => isDesktop && this != ultra;

  /// The levels this device can choose from. The last one is far too much for a
  /// phone.
  static List<SuperResolutionMode> get offered => [
        for (final mode in values)
          if (mode != ultra || isDesktop) mode,
      ];

  static SuperResolutionMode fromStorageValue(int value) {
    final mode = SuperResolutionMode.values.firstWhere(
      (mode) => mode.storageValue == value,
      orElse: () => SuperResolutionMode.off,
    );
    // From the settings of a computer.
    return mode == ultra && !isDesktop ? quality : mode;
  }
}
