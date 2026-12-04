import 'package:core_bloc/ui_control/core_ui_mode.dart';
import 'package:core_bloc/ui_control/liquid_glass_role.dart';
import 'package:core_bloc/ui_control/performance_role.dart';
import 'package:core_bloc/ui_control/platform_role.dart';
import 'package:core_bloc/ui_control/thoroughbred_role.dart';

enum CoreUi {
  platform(PlatformRole()),
  performance(PerformanceRole()),
  thoroughbred(ThoroughbredRole()),
  liquidGlass(LiquidGlassRole());

  const CoreUi(this.defaultRole);

  final CoreUiRole defaultRole;
}
