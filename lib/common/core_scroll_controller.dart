import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

class CoreScrollController extends ScrollController {
  final _hasMore = ValueNotifier(true);
  ValueListenable<bool> get hasMore => _hasMore;

  bool get isMoreEnable => _hasMore.value;
  set isMoreEnable(bool value) => _hasMore.value = value;

  bool isLoadMore = false;

  CoreScrollController({
    super.initialScrollOffset,
    super.keepScrollOffset,
    super.debugLabel,
  });

  @override
  void dispose() {
    _hasMore.dispose();
    super.dispose();
  }
}
