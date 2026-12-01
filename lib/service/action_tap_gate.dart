class ActionTapGate {
  ActionTapGate({DateTime Function()? now}) : _now = now ?? DateTime.now;
  final DateTime Function() _now;
  String? _key;
  DateTime? _until;
  bool confirm(String key) {
    final now = _now();
    if (_key == key && _until != null && now.isBefore(_until!)) {
      clear();
      return true;
    }
    _key = key;
    _until = now.add(const Duration(seconds: 3));
    return false;
  }

  void clear() {
    _key = null;
    _until = null;
  }
}
