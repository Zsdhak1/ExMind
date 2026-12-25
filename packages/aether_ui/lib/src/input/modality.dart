enum AetherInputModality {
  mouse,
  pen,
  touch;

  bool get hoverSuppressed => this == touch;
  double get dragThreshold => hoverSuppressed ? 12 : 6;
}

enum AetherHapticStyle { light, selection, impact, success, warning, error }
