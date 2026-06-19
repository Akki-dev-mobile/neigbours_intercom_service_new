class JitsiJoinResult {
  final bool ok;
  final String? error;

  const JitsiJoinResult._({required this.ok, this.error});

  factory JitsiJoinResult.success() => const JitsiJoinResult._(ok: true);

  factory JitsiJoinResult.failure(String error) =>
      JitsiJoinResult._(ok: false, error: error);
}
