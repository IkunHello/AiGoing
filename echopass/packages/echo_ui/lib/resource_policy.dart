// Reported RAM can exclude hardware reservations. Always favor the lower tier
// when the current headroom is small, even on high-memory devices.
Duration idleRetention(int totalMiB, int availableMiB) {
  if (totalMiB < 6656 || availableMiB < 2048)
    return const Duration(seconds: 30);
  if (totalMiB >= 10240 && availableMiB >= 4096)
    return const Duration(seconds: 180);
  return const Duration(seconds: 90);
}
