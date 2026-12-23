/// The time of day on this phone, as Thai shops write it: `09:05 น.`
String clockText(DateTime time) {
  final local = time.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.hour)}:${two(local.minute)} น.';
}
